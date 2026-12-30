/*
 * xuanpai_waked.c — Minimal root power daemon for METAPHYUNI MetawiseBook
 * (Xuanpai Xuanzhixing, Ryzen 7 7840H / Radeon 780M)
 *
 * Shallow Deep Idle + CC6 sleep/wake with GPIO 0 Power Button Full-Wake promotion.
 * SPDX-License-Identifier: LicenseRef-MITNC-1.1
 * Rights-Reserved: TDM reserved under EU 2019/790 Art. 4(3), subject to LICENSE
 *
 * Responsibilities:
 *   1. After /var/db/phxboot.pending clears, debug.phxs0ix_ready == 1,
 *      debug.phx_deep_idle_resume >= 0, and debug.nvaccel_iop_ok > 0, apply
 *      Xuanpai-specific shallow Deep Idle sysctls (H_EC GPE 0x05 | LID0 0x16,
 *      GPIO0 Edge ActiveLow + IOAPIC IRQ7 Level ActiveLow wake [gpio_wake=15],
 *      ec_mods=0, lps0=0, oshint=0, dcn_s0i3=0, vcn_s0i3=0) and allow sleep.
 *   2. Detect DarkWake caused by GPIO 0 Power Button (w0 & 1) or PM1 PWRBTN
 *      (0x100) while lid is open (IOPMrootDomain AppleClamshellState == false)
 *      and promote to Full User Wake via IODisplayWrangler IORequestIdle=false
 *      + IOPMAssertionDeclareUserActivity.
 *   3. On kIOMessageSystemHasPoweredOn AND on bl_dark (1->0) transitions,
 *      ensure NVAccel display scanout is unlocked via debug.nvaccelfb=9
 *      (NVAccel::resumeDisplay).
 *
 * Kill switch: sudo touch /Users/Shared/gpu/xuanpai-wake/off
 *              (Note: touching 'off' keeps this daemon passive; to re-lock
 *               macOS sleep immediately, also run:
 *               sudo pmset -a disablesleep 1 sleep 0)
 * Overrides:   /Users/Shared/gpu/xuanpai-wake/{gpe_mask,gpio_wake}
 * Log:         /var/log/xuanpai-waked.log
 *
 * Build (macOS x86_64):
 *   clang -O2 -Wall -Wextra -arch x86_64 -o xuanpai_waked xuanpai_waked.c \
 *     -framework CoreFoundation -framework IOKit
 */

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOMessage.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

#define BASE_DIR       "/Users/Shared/gpu/xuanpai-wake"
#define OFF_FILE       "/Users/Shared/gpu/xuanpai-wake/off"
#define GPE_OVERRIDE   "/Users/Shared/gpu/xuanpai-wake/gpe_mask"
#define GPIO_OVERRIDE  "/Users/Shared/gpu/xuanpai-wake/gpio_wake"
#define CANARY_FILE    "/var/db/phxboot.pending"
#define LOG_FILE       "/var/log/xuanpai-waked.log"

/* Xuanpai MetawiseBook verified DSDT: H_EC._GPE = 0x05 (bit 5) | LID0 RHRW = 0x16 (bit 22) */
#define DEFAULT_GPE_MASK   ((1 << 5) | (1 << 22)) /* 0x400020 = 4194336 */
/* bit0=arm GPIO0, bit1=Edge ActiveLow, bit2=unmask IRQ7, bit3=IOAPIC IRQ7 Level+ActiveLow */
#define DEFAULT_GPIO_WAKE  15

static io_connect_t gRootPort = 0;
static int gSigPipe[2] = { -1, -1 };
static volatile sig_atomic_t gStop = 0;
static volatile int gArmed = 0;

static volatile int gInSleep = 0;
static int gPrevSleeps = 0;
static int gPrevGpuWakes = 0;
static int gLastBlDark = -1;
static int gNeedVerifyAfterBright = 0;
static int gStallCheckPending = 0;
static int64_t gIopAtBright = 0;
static int gResumesSinceWake = 0;

static IOPMAssertionID gPromoteAid = 0;
static int gPromoteTicks = 0;

static void log_msg(const char *fmt, ...) {
    struct stat st;
    if (lstat(LOG_FILE, &st) == 0 && S_ISREG(st.st_mode) && st.st_size > 512 * 1024) {
        char bak[256];
        snprintf(bak, sizeof(bak), "%s.1", LOG_FILE);
        rename(LOG_FILE, bak);
    }
    FILE *fp = fopen(LOG_FILE, "a");
    if (!fp) return;
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    struct tm tm;
    localtime_r(&ts.tv_sec, &tm);
    char tbuf[32];
    strftime(tbuf, sizeof(tbuf), "%Y-%m-%d %H:%M:%S", &tm);
    fprintf(fp, "%s.%03ld [xuanpai_waked] ", tbuf, ts.tv_nsec / 1000000L);
    va_list ap;
    va_start(ap, fmt);
    vfprintf(fp, fmt, ap);
    va_end(ap);
    fputc('\n', fp);
    fclose(fp);
}

static int is_disabled(void) {
    struct stat st;
    return (stat(OFF_FILE, &st) == 0);
}

static int sysctl_get_i64(const char *name, int64_t *out) {
    int64_t v64 = 0;
    size_t sz = sizeof(v64);
    if (sysctlbyname(name, &v64, &sz, NULL, 0) != 0) return -1;
    if (sz == sizeof(int32_t)) {
        int32_t v32 = 0;
        memcpy(&v32, &v64, sizeof(v32));
        *out = (int64_t)v32;
    } else if (sz == sizeof(int64_t)) {
        *out = v64;
    } else {
        return -1;
    }
    return 0;
}

static int sysctl_get_int(const char *name, int fallback) {
    int64_t v = fallback;
    if (sysctl_get_i64(name, &v) != 0) return fallback;
    return (int)v;
}

static int sysctl_set_int(const char *name, int val) {
    return sysctlbyname(name, NULL, NULL, &val, sizeof(val));
}

static int sysctl_get_str(const char *name, char *buf, size_t sz) {
    size_t len = sz - 1;
    if (sysctlbyname(name, buf, &len, NULL, 0) != 0) {
        buf[0] = '\0';
        return -1;
    }
    buf[len < sz ? len : sz - 1] = '\0';
    return 0;
}

static int read_int_file(const char *path, int defval) {
    FILE *fp = fopen(path, "r");
    if (!fp) return defval;
    char buf[64];
    int val = defval;
    if (fgets(buf, sizeof(buf), fp)) {
        char *end = NULL;
        errno = 0;
        long parsed = strtol(buf, &end, 0);
        if (errno == 0 && end && end != buf && parsed >= 0 && parsed <= INT_MAX)
            val = (int)parsed;
    }
    fclose(fp);
    return val;
}

/* Returns 1 if AppleClamshellState is true (lid closed), 0 if open or absent. */
static int is_lid_closed(void) {
    io_service_t rd = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
    if (rd == IO_OBJECT_NULL) return 0;
    int closed = 0;
    CFTypeRef prop = IORegistryEntryCreateCFProperty(rd, CFSTR("AppleClamshellState"), kCFAllocatorDefault, 0);
    if (prop) {
        if (CFGetTypeID(prop) == CFBooleanGetTypeID()) {
            closed = CFBooleanGetValue((CFBooleanRef)prop) ? 1 : 0;
        }
        CFRelease(prop);
    }
    IOObjectRelease(rd);
    return closed;
}

static void release_promote_assertion(void) {
    if (gPromoteAid != 0) {
        IOPMAssertionRelease(gPromoteAid);
        gPromoteAid = 0;
    }
    gPromoteTicks = 0;
}

static int run_pmset_allow_sleep(void) {
    char *const argv[] = {
        "/usr/bin/pmset", "-a",
        "disablesleep", "0",
        "hibernatemode", "0",
        "standby", "0",
        "autopoweroff", "0",
        "tcpkeepalive", "0",
        "proximitywake", "0",
        "womp", "0",
        NULL
    };
    pid_t pid = -1;
    int rc = posix_spawn(&pid, argv[0], NULL, NULL, argv, environ);
    if (rc != 0) return rc;
    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

static void apply_xuanpai_shallow_profile(void) {
    if (is_disabled()) {
        log_msg("kill switch present (%s): skipping arming", OFF_FILE);
        return;
    }
    int gpe_mask = read_int_file(GPE_OVERRIDE, DEFAULT_GPE_MASK);
    int gpio_wake = read_int_file(GPIO_OVERRIDE, DEFAULT_GPIO_WAKE);
    struct { const char *k; int v; } kv[] = {
        { "debug.phx_deep_idle_resume", 1 },
        { "debug.phxs0ix_cstate",       2 },
        { "debug.phxs0ix_oshint",       0 },
        { "debug.phxs0ix_hpetfix",      1 },
        { "debug.phxs0ix_gpe_only",     1 },
        { "debug.phxs0ix_gpe_mask",     gpe_mask },
        { "debug.phxs0ix_gpe_clear",    1 },
        { "debug.phxs0ix_ec_drain",     1 },
        { "debug.phxs0ix_gpio_wake",    gpio_wake },
        { "debug.phxs0ix_gpio_pin",     0 },
        { "debug.phxs0ix_pwrbtn",       1 },
        { "debug.phxs0ix_ec_mods",      0 },
        { "debug.phxs0ix_lps0",         0 },
        { "debug.phxs0ix_d3hot",        0 },
        { "debug.phxs0ix_pc6_en",       0 },
        { "debug.phxs0ix_aspm_l12",     0 },
        { "debug.phxs0ix_acpi_ps3",     0 },
        { "debug.phx_pm_dcn_s0i3",      0 },
        { "debug.phx_pm_vcn_s0i3",      0 },
        { "debug.phxs0ix_trace_awake",  0 },
        { "debug.phx_wake_cmos",        0 },
        { "debug.phxs0ix_test_ms",      0 },
    };
    int fails = 0;
    for (size_t i = 0; i < sizeof(kv)/sizeof(kv[0]); i++) {
        if (sysctl_set_int(kv[i].k, kv[i].v) != 0) {
            log_msg("WARN: sysctl %s=%d failed (errno=%d)", kv[i].k, kv[i].v, errno);
            fails++;
        }
    }
    int pm_rc = run_pmset_allow_sleep();
    __atomic_store_n(&gArmed, 1, __ATOMIC_RELEASE);
    log_msg("armed Xuanpai shallow Deep Idle: gpe_mask=0x%x gpio_wake=%d oshint=0 dcn_s0i3=0 fails=%d pmset_rc=%d",
            gpe_mask, gpio_wake, fails, pm_rc);
}

static void *arm_thread_fn(void *arg) {
    (void)arg;
    for (int i = 0; i < 120 && !gStop; i++) {
        if (is_disabled()) {
            log_msg("off file present at startup: staying passive");
            return NULL;
        }
        struct stat st;
        int canary = (stat(CANARY_FILE, &st) == 0);
        int ready = sysctl_get_int("debug.phxs0ix_ready", 0);
        int br_ready = (sysctl_get_int("debug.phx_deep_idle_resume", -1) >= 0);
        int iop_ready = (sysctl_get_int("debug.nvaccel_iop_ok", 0) > 0);
        if (!canary && ready == 1 && br_ready && iop_ready) {
            apply_xuanpai_shallow_profile();
            return NULL;
        }
        if (i == 0) {
            log_msg("waiting for boot canary/GPU/PhxS0ix (canary=%d ready=%d br=%d iop=%d)", canary, ready, br_ready, iop_ready);
        }
        sleep(2);
    }
    if (!gStop)
        log_msg("WARN: timed out waiting for canary/PhxS0ix ready; staying passive");
    return NULL;
}

static void trigger_resume_display(const char *reason) {
    int64_t before = 0, after = 0;
    sysctl_get_i64("debug.nvaccel_iop_ok", &before);
    int rc = sysctl_set_int("debug.nvaccelfb", 9);
    usleep(120000);
    sysctl_get_i64("debug.nvaccel_iop_ok", &after);
    log_msg("resumeDisplay(%s): nvaccelfb=9 rc=%d iop_ok=%lld->%lld bl_dark=%d",
            reason, rc, (long long)before, (long long)after, sysctl_get_int("debug.phxfb_bl_dark", -1));
}

static void promote_full_wake(const char *reason, unsigned long w0, unsigned long pm1, unsigned long gpe0) {
    io_registry_entry_t wr = IORegistryEntryFromPath(kIOMainPortDefault, "IOService:/IOResources/IODisplayWrangler");
    kern_return_t wkr = KERN_FAILURE;
    if (wr != MACH_PORT_NULL) {
        wkr = IORegistryEntrySetCFProperty(wr, CFSTR("IORequestIdle"), kCFBooleanFalse);
        IOObjectRelease(wr);
    }
    release_promote_assertion();
    IOReturn kr = IOPMAssertionDeclareUserActivity(CFSTR("XuanpaiPwrBtnFullWake"), kIOPMUserActiveLocal, &gPromoteAid);
    if (kr == kIOReturnSuccess)
        gPromoteTicks = 16; /* ~4s at 250ms tick */
    log_msg("promoteFullWake(%s): w0=0x%08lx pm1=0x%04lx gpe0=0x%08lx wr=0x%x ua=0x%x",
            reason, w0, pm1, gpe0, (unsigned int)wkr, (unsigned int)kr);
}

static unsigned long parse_gpio_w0(void) {
    char gbuf[2048];
    if (sysctl_get_str("debug.phxs0ix_gpio_diag", gbuf, sizeof(gbuf)) != 0) return 0;
    const char *pw0 = strstr(gbuf, " w0=0x");
    return pw0 ? strtoul(pw0 + 6, NULL, 16) : 0;
}

static void power_cb(void *refcon, io_service_t service, natural_t msgType, void *msgArg) {
    (void)refcon;
    (void)service;

    switch (msgType) {
    case kIOMessageCanSystemSleep:
        IOAllowPowerChange(gRootPort, (long)msgArg);
        break;

    case kIOMessageSystemWillSleep: {
        gPrevSleeps = sysctl_get_int("debug.phxs0ix_sleeps", 0);
        gPrevGpuWakes = sysctl_get_int("debug.phx_deep_idle_wakes", 0);
        __atomic_store_n(&gInSleep, 1, __ATOMIC_RELEASE);
        int64_t iop = 0;
        sysctl_get_i64("debug.nvaccel_iop_ok", &iop);
        log_msg("willSleep: sleeps=%d gpu_wakes=%d iop_ok=%lld bl_dark=%d lid_closed=%d",
                gPrevSleeps, gPrevGpuWakes, (long long)iop, sysctl_get_int("debug.phxfb_bl_dark", -1), is_lid_closed());
        IOAllowPowerChange(gRootPort, (long)msgArg);
        break;
    }

    case kIOMessageSystemHasPoweredOn: {
        __atomic_store_n(&gInSleep, 0, __ATOMIC_RELEASE);
        if (is_disabled()) {
            log_msg("poweredOn: off file present, skipping");
            break;
        }
        int waited_ms = 0;
        int cur_wakes = gPrevGpuWakes;
        int cur_sleeps = gPrevSleeps;
        while (waited_ms < 1500) {
            cur_wakes = sysctl_get_int("debug.phx_deep_idle_wakes", gPrevGpuWakes);
            cur_sleeps = sysctl_get_int("debug.phxs0ix_sleeps", gPrevSleeps);
            if (cur_wakes > gPrevGpuWakes) break;
            if (waited_ms >= 400 && cur_sleeps == gPrevSleeps) break;
            usleep(50000);
            waited_ms += 50;
        }

        char sbuf[512];
        sysctl_get_str("debug.phxs0ix_stat", sbuf, sizeof(sbuf));
        unsigned long pm1 = (unsigned long)(unsigned int)sysctl_get_int("debug.phxs0ix_pm1_sts_wake", 0);
        unsigned long gpe0 = (unsigned long)(unsigned int)sysctl_get_int("debug.phxs0ix_gpe0_sts_wake", 0);
        unsigned long w0 = parse_gpio_w0();
        int bl = sysctl_get_int("debug.phxfb_bl_dark", -1);
        int lid_closed = is_lid_closed();

        log_msg("poweredOn: sleeps=%d->%d gpu_wakes=%d->%d waited=%dms bl_dark=%d lid_closed=%d w0=0x%08lx pm1=0x%lx gpe0=0x%lx | %s",
                gPrevSleeps, cur_sleeps, gPrevGpuWakes, cur_wakes, waited_ms, bl, lid_closed, w0, pm1, gpe0, sbuf);

        gPrevSleeps = cur_sleeps;
        gResumesSinceWake = 0;
        gNeedVerifyAfterBright = 1;
        gStallCheckPending = 0;

        /* If woken by GPIO 0 power button or PM1 power button while lid is open and still dark, promote to Full Wake */
        if (bl == 1 && !lid_closed && (((w0 & 1ul) != 0) || ((pm1 & 0x100ul) != 0))) {
            promote_full_wake("poweredOn", w0, pm1, gpe0);
        }

        trigger_resume_display("poweredOn");
        gResumesSinceWake++;
        break;
    }

    default:
        break;
    }
}

/* Pure-RAM 250ms timer:
 *  (1) Promotes GPIO0 power-button DarkWakes to Full User Wake while lid is open.
 *  (2) Catches DarkWake -> display brightening (bl_dark 1->0) scanout stalls with nvaccelfb=9. */
static void display_guard_timer_cb(CFRunLoopTimerRef timer, void *info) {
    (void)timer;
    (void)info;

    if (gPromoteAid != 0) {
        if (--gPromoteTicks <= 0)
            release_promote_assertion();
    }

    if (is_disabled()) return;

    /* (1) DarkWake promotion check when CPU woke from halt before kIOMessageSystemHasPoweredOn */
    if (__atomic_load_n(&gInSleep, __ATOMIC_ACQUIRE)) {
        int cur_sleeps = sysctl_get_int("debug.phxs0ix_sleeps", gPrevSleeps);
        if (cur_sleeps > gPrevSleeps) {
            int prev = gPrevSleeps;
            gPrevSleeps = cur_sleeps;
            unsigned long w0 = parse_gpio_w0();
            unsigned long pm1 = (unsigned long)(unsigned int)sysctl_get_int("debug.phxs0ix_pm1_sts_wake", 0);
            unsigned long gpe0 = (unsigned long)(unsigned int)sysctl_get_int("debug.phxs0ix_gpe0_sts_wake", 0);
            int lid_closed = is_lid_closed();
            int user_wake = ((w0 & 1ul) != 0) || ((pm1 & 0x100ul) != 0);
            if (user_wake && !lid_closed) {
                log_msg("darkWakeDetect: sleeps=%d->%d w0=0x%08lx pm1=0x%04lx gpe0=0x%08lx lid_closed=0 -> promoting",
                        prev, cur_sleeps, w0, pm1, gpe0);
                gNeedVerifyAfterBright = 1;
                gResumesSinceWake = 0;
                promote_full_wake("darkWakeTimer", w0, pm1, gpe0);
            } else {
                log_msg("darkWakeDetect: sleeps=%d->%d w0=0x%08lx pm1=0x%04lx gpe0=0x%08lx lid_closed=%d (staying dark)",
                        prev, cur_sleeps, w0, pm1, gpe0, lid_closed);
            }
        }
    }

    /* (2) Display brighten scanout unlock guard */
    int bl = sysctl_get_int("debug.phxfb_bl_dark", -1);
    if (bl < 0) return;

    if (gLastBlDark == 1 && bl == 0) {
        sysctl_get_i64("debug.nvaccel_iop_ok", &gIopAtBright);
        gStallCheckPending = 1;
        log_msg("displayGuard: bl_dark 1->0 detected (iop_ok=%lld needVerify=%d)",
                (long long)gIopAtBright, gNeedVerifyAfterBright);
    } else if (gStallCheckPending && bl == 0) {
        int64_t cur_iop = 0;
        sysctl_get_i64("debug.nvaccel_iop_ok", &cur_iop);
        gStallCheckPending = 0;
        if (cur_iop == gIopAtBright) {
            trigger_resume_display("bl_dark_1to0_stall");
            gResumesSinceWake++;
        } else {
            log_msg("displayGuard: scanout healthy after bright (iop_ok=%lld->%lld)",
                    (long long)gIopAtBright, (long long)cur_iop);
        }
        gNeedVerifyAfterBright = 0;
    } else if (gNeedVerifyAfterBright && bl == 0 && gResumesSinceWake < 3) {
        if (!gStallCheckPending) {
            sysctl_get_i64("debug.nvaccel_iop_ok", &gIopAtBright);
            gStallCheckPending = 1;
        }
    }

    gLastBlDark = bl;
}

static void on_sig(int sig) {
    (void)sig;
    gStop = 1;
    if (gSigPipe[1] >= 0) {
        char b = 1;
        (void)write(gSigPipe[1], &b, 1);
    }
}

static void sig_cb(CFFileDescriptorRef f, CFOptionFlags flags, void *info) {
    (void)f; (void)flags; (void)info;
    char buf[16];
    while (gSigPipe[0] >= 0 && read(gSigPipe[0], buf, sizeof(buf)) > 0) {}
    CFRunLoopStop(CFRunLoopGetMain());
}

int main(void) {
    log_msg("starting xuanpai_waked v2 (pid=%d, lid_closed=%d)", (int)getpid(), is_lid_closed());
    if (pipe(gSigPipe) == 0) {
        fcntl(gSigPipe[0], F_SETFL, O_NONBLOCK);
        fcntl(gSigPipe[1], F_SETFL, O_NONBLOCK);
    }
    signal(SIGTERM, on_sig);
    signal(SIGINT, on_sig);
    signal(SIGPIPE, SIG_IGN);

    gLastBlDark = sysctl_get_int("debug.phxfb_bl_dark", -1);

    pthread_t arm_tid;
    if (pthread_create(&arm_tid, NULL, arm_thread_fn, NULL) == 0) {
        pthread_detach(arm_tid);
    }

    IONotificationPortRef notifyPort = NULL;
    io_object_t notifier = 0;
    gRootPort = IORegisterForSystemPower(NULL, &notifyPort, power_cb, &notifier);
    if (!gRootPort) {
        log_msg("ERROR: IORegisterForSystemPower failed");
        if (gSigPipe[0] >= 0) close(gSigPipe[0]);
        if (gSigPipe[1] >= 0) close(gSigPipe[1]);
        return 1;
    }
    CFRunLoopAddSource(CFRunLoopGetMain(),
                       IONotificationPortGetRunLoopSource(notifyPort),
                       kCFRunLoopDefaultMode);

    CFFileDescriptorRef fdRef = NULL;
    if (gSigPipe[0] >= 0) {
        fdRef = CFFileDescriptorCreate(kCFAllocatorDefault, gSigPipe[0], false, sig_cb, NULL);
        if (fdRef) {
            CFFileDescriptorEnableCallBacks(fdRef, kCFFileDescriptorReadCallBack);
            CFRunLoopSourceRef s = CFFileDescriptorCreateRunLoopSource(kCFAllocatorDefault, fdRef, 0);
            if (s) {
                CFRunLoopAddSource(CFRunLoopGetMain(), s, kCFRunLoopDefaultMode);
                CFRelease(s);
            }
        }
    }

    CFRunLoopTimerRef guardTimer = CFRunLoopTimerCreate(
        kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + 0.5, 0.25, 0, 0, display_guard_timer_cb, NULL);
    CFRunLoopAddTimer(CFRunLoopGetMain(), guardTimer, kCFRunLoopDefaultMode);

    CFRunLoopRun();

    release_promote_assertion();
    CFRunLoopTimerInvalidate(guardTimer);
    CFRelease(guardTimer);
    if (fdRef) {
        CFFileDescriptorInvalidate(fdRef);
        CFRelease(fdRef);
    }
    if (gSigPipe[0] >= 0) close(gSigPipe[0]);
    if (gSigPipe[1] >= 0) close(gSigPipe[1]);
    IODeregisterForSystemPower(&notifier);
    IONotificationPortDestroy(notifyPort);
    IOServiceClose(gRootPort);
    log_msg("exiting xuanpai_waked v2 cleanly (armed=%d)", __atomic_load_n(&gArmed, __ATOMIC_ACQUIRE));
    return 0;
}
