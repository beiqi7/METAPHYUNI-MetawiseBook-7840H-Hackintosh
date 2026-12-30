#!/bin/bash
# install_shallow_sleep.sh — Safe opt-in installer for METAPHYUNI MetawiseBook
# (Xuanpai Xuanzhixing, Ryzen 7 7840H / Radeon 780M) shallow Deep Idle +
# Lid / Power-Button dual-wake stack.
#
# Verified ONLY on: macOS Tahoe 26.7.5 (Build 25G450, XNU 25.6.0)
# Compatible with macOS built-in /bin/bash (3.2).
# SPDX-License-Identifier: LicenseRef-MITNC-1.1
# Rights-Reserved: TDM reserved under EU 2019/790 Art. 4(3), subject to LICENSE

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLISTBUDDY="/usr/libexec/PlistBuddy"
PLUTIL="/usr/bin/plutil"

EXPECTED_MACOS="26.7.5"
EXPECTED_BUILD="25G450"
EXPECTED_XNU="25.6.0"
MIN_KERNEL="25.6.0"
MAX_KERNEL="25.6.99"

NVRAM_GUID="7C436110-AB2A-4BBB-A880-FE41995C9F82"
CANARY_FILE="/var/db/phxboot.pending"
DAEMON_DIR="/Users/Shared/gpu/xuanpai-wake"
DAEMON_BIN="${DAEMON_DIR}/xuanpai_waked"
DAEMON_PLIST="/Library/LaunchDaemons/local.xuanpai-waked.plist"
DAEMON_LABEL="local.xuanpai-waked"

SRC_WAKED_C="${SCRIPT_DIR}/xuanpai_waked.c"
SRC_LAUNCHD_PLIST="${SCRIPT_DIR}/local.xuanpai-waked.plist"
SRC_SSDT_AML="${SCRIPT_DIR}/EFI/ACPI/SSDT-DEEPIDLE.aml"
SRC_KEXT_DIR="${SCRIPT_DIR}/EFI/Kexts/PhxS0ix.kext"

ESP_ARG=""
DRY_RUN=0
ASSUME_YES=0
FORCE=0

TMP_CFG=""
TMP_BIN=""
TEMP_SCAN_MOUNT=""
SCRIPT_MOUNTED_ESP=""

usage() {
    cat <<'EOF'
Usage:
  sudo ./install_shallow_sleep.sh [options]

Options:
  --esp /dev/diskXsY   Explicitly specify the OpenCore EFI System Partition (ESP).
                       If omitted, the script dynamically scans EFI partitions
                       containing EFI/OC/config.plist and asks for confirmation.
  --dry-run            Run all preflight checks and ESP detection without modifying
                       any file, ESP partition, LaunchDaemon, or pmset setting.
  --yes                Skip the interactive [y/N] confirmation prompt (only after
                       all safety guards pass and a single target ESP is resolved).
  --force              Override macOS 26.7.5 (25G450) / XNU 25.6.0 version guard
                       and GPU readiness warnings (DANGEROUS: cross-version PhxS0ix
                       ABI mismatch can cause immediate Kernel Panic). Does NOT
                       bypass the 90-second /var/db/phxboot.pending protection lock.
  -h, --help           Show this help message.

Recommended workflow:
  1. Ensure you have a working emergency OpenCore USB drive before proceeding.
  2. Preview first:  sudo ./install_shallow_sleep.sh --dry-run
  3. Install:        sudo ./install_shallow_sleep.sh
  4. Reboot, wait ~90s until /var/db/phxboot.pending clears, then inspect
     /var/log/xuanpai-waked.log before testing lid/power-button sleep.
EOF
}

log_info()  { printf '[INFO] %s\n' "$*"; }
log_warn()  { printf '[WARN] %s\n' "$*" >&2; }
log_error() { printf '[ERROR] %s\n' "$*" >&2; }

cleanup() {
    if [ -n "$TMP_CFG" ] && [ -f "$TMP_CFG" ]; then
        rm -f "$TMP_CFG" 2>/dev/null || true
    fi
    if [ -n "$TMP_BIN" ] && [ -f "$TMP_BIN" ]; then
        rm -f "$TMP_BIN" 2>/dev/null || true
    fi
    if [ -n "$TEMP_SCAN_MOUNT" ]; then
        diskutil unmount "$TEMP_SCAN_MOUNT" >/dev/null 2>&1 || true
        TEMP_SCAN_MOUNT=""
    fi
    if [ -n "$SCRIPT_MOUNTED_ESP" ]; then
        log_info "Unmounting ESP ${SCRIPT_MOUNTED_ESP}..."
        diskutil unmount "$SCRIPT_MOUNTED_ESP" >/dev/null 2>&1 || \
            log_warn "Could not unmount ${SCRIPT_MOUNTED_ESP}; please run: diskutil unmount ${SCRIPT_MOUNTED_ESP}"
        SCRIPT_MOUNTED_ESP=""
    fi
}
trap cleanup EXIT

get_diskutil_field() {
    local dev="$1"
    local field="$2"
    diskutil info "$dev" 2>/dev/null | awk -v pat="^[[:space:]]*${field}:" '
        !found && $0 ~ pat {
            sub(/^[^:]*:[[:space:]]*/, "", $0)
            print $0
            found = 1
        }
    '
}

normalize_dev() {
    local d="$1"
    case "$d" in
        /dev/*) printf '%s' "$d" ;;
        *)      printf '/dev/%s' "$d" ;;
    esac
}

validate_dev_syntax() {
    local d="$1"
    printf '%s\n' "$d" | grep -Eq '^/dev/disk[0-9]+s[0-9]+$'
}

boot_arg_contains() {
    local current="$1"
    local target="$2"
    (
        set -f
        for tok in $current; do
            if [ "$tok" = "$target" ]; then
                exit 0
            fi
        done
        exit 1
    )
}

add_boot_arg() {
    local current="$1"
    local token="$2"
    if boot_arg_contains "$current" "$token"; then
        printf '%s' "$current"
    elif [ -z "$current" ]; then
        printf '%s' "$token"
    else
        printf '%s %s' "$current" "$token"
    fi
}

xml_escape() {
    printf '%s' "$1" | sed \
        -e 's/&/\&amp;/g' \
        -e 's/</\&lt;/g' \
        -e 's/>/\&gt;/g' \
        -e 's/"/\&quot;/g' \
        -e "s/'/\&apos;/g"
}

plist_array_count() {
    local cfg="$1"
    local arr_path="$2"
    local n=0
    while "$PLISTBUDDY" -c "Print :${arr_path}:${n}" "$cfg" >/dev/null 2>&1; do
        n=$((n + 1))
    done
    printf '%d' "$n"
}

# Parse CLI arguments
while [ "$#" -gt 0 ]; do
    case "$1" in
        --esp)
            if [ "$#" -lt 2 ]; then
                log_error "--esp requires a device argument (e.g. --esp /dev/diskXsY)"
                exit 2
            fi
            ESP_ARG="$2"
            shift 2
            ;;
        --esp=*)
            ESP_ARG="${1#--esp=}"
            shift
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        --yes|-y)
            ASSUME_YES=1
            shift
            ;;
        --force)
            FORCE=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            usage
            exit 2
            ;;
    esac
done

# 1. OS & privilege checks
if [ "$(uname -s)" != "Darwin" ]; then
    log_error "This installer must be run on macOS (detected: $(uname -s))."
    exit 1
fi

if [ "$(id -u)" -ne 0 ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
        log_warn "Running --dry-run without root; mounting unmounted EFI partitions may fail without sudo."
    else
        log_error "Please run as root: sudo $0"
        exit 1
    fi
fi

# 2. Required macOS tools & source payload verification
for req_bin in "$PLISTBUDDY" "$PLUTIL" /usr/sbin/diskutil /usr/sbin/sysctl /usr/bin/sw_vers; do
    if [ ! -x "$req_bin" ]; then
        log_error "Required macOS tool missing: $req_bin"
        exit 1
    fi
done

for req_file in \
    "$SRC_WAKED_C" \
    "$SRC_LAUNCHD_PLIST" \
    "$SRC_SSDT_AML" \
    "${SRC_KEXT_DIR}/Contents/Info.plist" \
    "${SRC_KEXT_DIR}/Contents/MacOS/PhxS0ix"; do
    if [ ! -f "$req_file" ]; then
        log_error "Missing required payload file: $req_file"
        exit 1
    fi
done

if ! "$PLUTIL" -lint "$SRC_LAUNCHD_PLIST" >/dev/null 2>&1; then
    log_error "Source LaunchDaemon plist failed plutil -lint: $SRC_LAUNCHD_PLIST"
    exit 1
fi

# 3. Check compiler (Xcode Command Line Tools) BEFORE touching anything
if ! command -v clang >/dev/null 2>&1 || ! xcode-select -p >/dev/null 2>&1 || ! clang --version >/dev/null 2>&1; then
    log_error "clang / Xcode Command Line Tools not installed."
    log_error "Please run: xcode-select --install  (then re-run this script)."
    exit 1
fi

# 4. 90-second boot canary guard (/var/db/phxboot.pending) — NEVER bypassed
if [ -e "$CANARY_FILE" ]; then
    log_error "Detected ${CANARY_FILE} (90-second phxboot safety window is still active)!"
    log_error "Modifying EFI, rebooting, or testing sleep during this window may cause"
    log_error "phxboot.sh to assume a boot crash and write phxboot-off (disabling 780M M2)."
    log_error "Please wait until 'ls ${CANARY_FILE}' reports 'No such file or directory', then retry."
    exit 1
fi
log_info "Boot canary check passed (${CANARY_FILE} not present)."

# 5. macOS / Build / XNU ABI version guard
CUR_MACOS="$(sw_vers -productVersion 2>/dev/null || printf 'unknown')"
CUR_BUILD="$(sw_vers -buildVersion 2>/dev/null || printf 'unknown')"
CUR_XNU="$(uname -r 2>/dev/null || printf 'unknown')"
log_info "Detected OS: macOS ${CUR_MACOS} (Build ${CUR_BUILD}, XNU ${CUR_XNU})"

if [ "$CUR_XNU" != "$EXPECTED_XNU" ] || [ "$CUR_MACOS" != "$EXPECTED_MACOS" ] || [ "$CUR_BUILD" != "$EXPECTED_BUILD" ]; then
    log_warn "Target mismatch! Prebuilt PhxS0ix.kext is ONLY verified on macOS ${EXPECTED_MACOS} (${EXPECTED_BUILD}) / XNU ${EXPECTED_XNU}."
    log_warn "PhxS0ix hardcodes private XNU PM_DISPATCH_VERSION=102 and x86_lcpu_t offsets;"
    log_warn "loading it on another macOS version/build risks immediate Kernel Panic!"
    if [ "$FORCE" -ne 1 ]; then
        log_error "Aborting for safety. Pass --force ONLY if you have verified XNU ABI compatibility and have a rescue USB."
        exit 1
    fi
    log_warn "--force specified: continuing despite OS/Build/XNU mismatch!"
fi

# 6. PhxBringup Build 75+ & PhxAccel readiness guard
BR_VAL="$(sysctl -n debug.phx_deep_idle_resume 2>/dev/null || true)"
IOP_VAL="$(sysctl -n debug.nvaccel_iop_ok 2>/dev/null || true)"

GPU_READY=1
if [ -z "$BR_VAL" ]; then
    log_warn "sysctl debug.phx_deep_idle_resume is missing (PhxBringup Build 75+ not loaded?)."
    GPU_READY=0
fi
if [ -z "$IOP_VAL" ] || ! printf '%s\n' "$IOP_VAL" | grep -Eq '^[0-9]+$' || [ "$IOP_VAL" -le 0 ]; then
    log_warn "sysctl debug.nvaccel_iop_ok is not > 0 (got: '${IOP_VAL:-missing}')."
    log_warn "Shallow Deep Idle requires PhxAccel display acceleration active (xuanpai_waked uses debug.nvaccelfb=9)."
    GPU_READY=0
fi

if [ "$GPU_READY" -ne 1 ]; then
    if [ "$FORCE" -ne 1 ]; then
        log_error "GPU acceleration stack (PhxBringup Build 75+ + PhxAccel) is not ready. Aborting."
        log_error "Complete docs/POST_INSTALL.md Section 4 first, or pass --force if you know what you are doing."
        exit 1
    fi
    log_warn "--force specified: continuing despite GPU stack readiness warning!"
else
    log_info "GPU stack check passed (debug.phx_deep_idle_resume=${BR_VAL}, debug.nvaccel_iop_ok=${IOP_VAL})."
fi

# 7. Dynamic OpenCore ESP discovery (NEVER hardcode any disk slice)
SELECTED_ESP=""
SELECTED_MNT=""
SELECTED_WAS_MOUNTED=0
SELECTED_WAS_RO=0

if [ -n "$ESP_ARG" ]; then
    ESP_NORM="$(normalize_dev "$ESP_ARG")"
    if ! validate_dev_syntax "$ESP_NORM"; then
        log_error "Invalid --esp device format: ${ESP_ARG} (expected /dev/diskXsY)"
        exit 2
    fi
    if ! diskutil info "$ESP_NORM" >/dev/null 2>&1; then
        log_error "Device does not exist: ${ESP_NORM}"
        exit 1
    fi
    mnt="$(get_diskutil_field "$ESP_NORM" "Mount Point")"
    ro="$(get_diskutil_field "$ESP_NORM" "Read-Only Volume")"
    if [ -n "$mnt" ]; then
        SELECTED_WAS_MOUNTED=1
        if [ "$ro" = "Yes" ]; then
            SELECTED_WAS_RO=1
        fi
    else
        if ! diskutil mount readOnly "$ESP_NORM" >/dev/null 2>&1; then
            log_error "Failed to mount ${ESP_NORM} read-only for inspection."
            exit 1
        fi
        TEMP_SCAN_MOUNT="$ESP_NORM"
        mnt="$(get_diskutil_field "$ESP_NORM" "Mount Point")"
    fi
    if [ -z "$mnt" ] || [ ! -f "${mnt}/EFI/OC/config.plist" ]; then
        log_error "${ESP_NORM} does not contain EFI/OC/config.plist (mount point: ${mnt:-none})."
        exit 1
    fi
    SELECTED_ESP="$ESP_NORM"
    SELECTED_MNT="$mnt"
    if [ -n "$TEMP_SCAN_MOUNT" ]; then
        diskutil unmount "$TEMP_SCAN_MOUNT" >/dev/null 2>&1 || true
        TEMP_SCAN_MOUNT=""
    fi
else
    log_info "Scanning EFI partitions dynamically via diskutil..."
    cand_count=0

    raw_efis="$(diskutil list | awk '/^[[:space:]]*[0-9]+:[[:space:]]+EFI([[:space:]]|$)/ { print $NF }' | grep -E '^disk[0-9]+s[0-9]+$' || true)"
    for short_dev in $raw_efis; do
        dev="/dev/${short_dev}"
        mnt="$(get_diskutil_field "$dev" "Mount Point")"
        mounted_here=0
        if [ -z "$mnt" ]; then
            if diskutil mount readOnly "$dev" >/dev/null 2>&1; then
                TEMP_SCAN_MOUNT="$dev"
                mounted_here=1
                mnt="$(get_diskutil_field "$dev" "Mount Point")"
            else
                continue
            fi
        fi
        if [ -n "$mnt" ] && [ -f "${mnt}/EFI/OC/config.plist" ]; then
            vname="$(get_diskutil_field "$dev" "Volume Name")"
            dsize="$(get_diskutil_field "$dev" "Disk Size")"
            proto="$(get_diskutil_field "$dev" "Protocol")"
            CANDIDATES[$cand_count]="$dev"
            CAND_DESC[$cand_count]="${dev}  [Volume: ${vname:-Unnamed} | Size: ${dsize:-unknown} | Bus: ${proto:-unknown}]"
            cand_count=$((cand_count + 1))
        fi
        if [ "$mounted_here" -eq 1 ]; then
            diskutil unmount "$dev" >/dev/null 2>&1 || true
            TEMP_SCAN_MOUNT=""
        fi
    done

    if [ "$cand_count" -eq 0 ]; then
        log_error "No EFI partition containing EFI/OC/config.plist was found."
        log_error "Run 'diskutil list' to locate your OpenCore ESP and re-run with --esp /dev/diskXsY."
        exit 1
    elif [ "$cand_count" -eq 1 ]; then
        SELECTED_ESP="${CANDIDATES[0]}"
        log_info "Found OpenCore ESP: ${CAND_DESC[0]}"
    else
        log_warn "Multiple OpenCore EFI partitions detected (e.g. internal SSD + rescue USB):"
        idx=0
        while [ "$idx" -lt "$cand_count" ]; do
            printf '  [%d] %s\n' "$((idx + 1))" "${CAND_DESC[$idx]}"
            idx=$((idx + 1))
        done
        if [ "$DRY_RUN" -eq 1 ] || [ "$ASSUME_YES" -eq 1 ]; then
            log_error "Ambiguous ESP in non-interactive mode. Please re-run with --esp /dev/diskXsY."
            exit 1
        fi
        printf 'Select target ESP number [1-%d] (or q to abort): ' "$cand_count"
        read -r choice || choice=""
        if ! printf '%s\n' "$choice" | grep -Eq '^[0-9]+$' || [ "$choice" -lt 1 ] || [ "$choice" -gt "$cand_count" ]; then
            log_error "Aborted by user."
            exit 1
        fi
        SELECTED_ESP="${CANDIDATES[$((choice - 1))]}"
    fi

    # Refresh current mount state of selected ESP
    cur_mnt="$(get_diskutil_field "$SELECTED_ESP" "Mount Point")"
    cur_ro="$(get_diskutil_field "$SELECTED_ESP" "Read-Only Volume")"
    if [ -n "$cur_mnt" ]; then
        SELECTED_WAS_MOUNTED=1
        SELECTED_MNT="$cur_mnt"
        if [ "$cur_ro" = "Yes" ]; then
            SELECTED_WAS_RO=1
        fi
    fi
fi

# Print summary of target ESP and planned actions
ESP_VNAME="$(get_diskutil_field "$SELECTED_ESP" "Volume Name")"
ESP_SIZE="$(get_diskutil_field "$SELECTED_ESP" "Disk Size")"
ESP_PROTO="$(get_diskutil_field "$SELECTED_ESP" "Protocol")"

printf '\n========================================================================\n'
printf 'Xuanpai MetawiseBook Shallow Deep Idle + Dual-Wake Installer\n'
printf '========================================================================\n'
printf 'Target ESP         : %s (Volume: %s | Size: %s | Bus: %s)\n' \
    "$SELECTED_ESP" "${ESP_VNAME:-Unnamed}" "${ESP_SIZE:-unknown}" "${ESP_PROTO:-unknown}"
printf 'Target OS / XNU    : macOS %s (%s) / XNU %s\n' "$CUR_MACOS" "$CUR_BUILD" "$CUR_XNU"
printf 'Planned ESP edits  :\n'
printf '  - Backup         : EFI/OC/config.plist -> EFI/OC/config.plist.bak.<timestamp>\n'
printf '  - ACPI           : Copy SSDT-DEEPIDLE.aml + enable in ACPI -> Add (via plutil -xml)\n'
printf '  - Kext           : Copy PhxS0ix.kext (v21.5.0 IRQ7 patch) + enable in Kernel -> Add\n'
printf '                     with MinKernel=%s, MaxKernel=%s (via plutil -xml)\n' "$MIN_KERNEL" "$MAX_KERNEL"
printf '  - boot-args      : Ensure -phxs0ix_no_rsmu is present (XML-escaped via plutil -xml)\n'
printf '  - Validate       : Invariant checks + plutil -lint before and after writing config.plist\n'
printf 'Planned macOS edits:\n'
printf '  - Build & install: %s (from xuanpai_waked.c)\n' "$DAEMON_BIN"
printf '  - LaunchDaemon   : %s (arms after %s clears)\n' "$DAEMON_PLIST" "$CANARY_FILE"
printf '========================================================================\n\n'

if [ "$DRY_RUN" -eq 1 ]; then
    log_info "[DRY-RUN] All preflight checks passed. No files or settings were modified."
    exit 0
fi

if [ "$ASSUME_YES" -ne 1 ]; then
    printf 'Proceed with installation on %s? [y/N]: ' "$SELECTED_ESP"
    read -r ans || ans=""
    case "$ans" in
        y|Y|yes|YES) ;;
        *)
            log_info "Aborted by user. No changes were made."
            exit 0
            ;;
    esac
fi

# 8. Compile xuanpai_waked.c into temp binary BEFORE touching ESP
TMP_BIN="$(mktemp /tmp/xuanpai_waked.XXXXXX)"
log_info "Compiling xuanpai_waked.c (x86_64)..."
clang -O2 -Wall -Wextra -arch x86_64 \
    -o "$TMP_BIN" "$SRC_WAKED_C" \
    -framework CoreFoundation -framework IOKit
if command -v codesign >/dev/null 2>&1; then
    codesign --force --sign - "$TMP_BIN" >/dev/null 2>&1 || true
fi
log_info "Compiled xuanpai_waked cleanly."

# 9. Mount target ESP read-write (if unmounted or read-only)
if [ "$SELECTED_WAS_MOUNTED" -eq 1 ] && [ "$SELECTED_WAS_RO" -eq 0 ]; then
    ESP_MNT="$SELECTED_MNT"
    log_info "Using already mounted read-write ESP at ${ESP_MNT}."
else
    if [ "$SELECTED_WAS_MOUNTED" -eq 1 ] && [ "$SELECTED_WAS_RO" -eq 1 ]; then
        log_info "Remounting read-only ESP ${SELECTED_ESP} as read-write..."
        diskutil unmount "$SELECTED_ESP" >/dev/null
    fi
    diskutil mount "$SELECTED_ESP" >/dev/null
    SCRIPT_MOUNTED_ESP="$SELECTED_ESP"
    ESP_MNT="$(get_diskutil_field "$SELECTED_ESP" "Mount Point")"
fi

if [ -z "$ESP_MNT" ] || [ ! -d "${ESP_MNT}/EFI/OC" ]; then
    log_error "Expected OpenCore directory not found at ${ESP_MNT:-<none>}/EFI/OC"
    exit 1
fi

CFG_PATH="${ESP_MNT}/EFI/OC/config.plist"
if [ ! -f "$CFG_PATH" ]; then
    log_error "config.plist not found at ${CFG_PATH}"
    exit 1
fi
if ! "$PLUTIL" -lint "$CFG_PATH" >/dev/null 2>&1; then
    log_error "Existing ${CFG_PATH} failed plutil -lint! Refusing to modify a broken plist."
    exit 1
fi

# 10. Timestamped backup of config.plist (avoid AppleDouble ._* on FAT32)
TIMESTAMP="$(date "+%Y%m%d-%H%M%S")"
BACKUP_CFG="${CFG_PATH}.bak.${TIMESTAMP}"
COPYFILE_DISABLE=1 cp -X "$CFG_PATH" "$BACKUP_CFG"
if [ ! -f "$BACKUP_CFG" ]; then
    log_error "Failed to create backup at ${BACKUP_CFG}"
    exit 1
fi
log_info "Backed up config.plist to ${BACKUP_CFG}"

# 11. Stage and validate config.plist edits in temp file using atomic plutil -xml
TMP_CFG="$(mktemp /tmp/xuanpai-sleep-cfg.XXXXXX)"
cp "$CFG_PATH" "$TMP_CFG"

# Verify expected top-level containers exist
for req_container in ":ACPI:Add" ":Kernel:Add" ":NVRAM:Add:${NVRAM_GUID}"; do
    if ! "$PLISTBUDDY" -c "Print ${req_container}" "$TMP_CFG" >/dev/null 2>&1; then
        log_error "config.plist is missing required section ${req_container}."
        exit 1
    fi
done

# Snapshot original invariants before mutating
orig_acpi_count="$(plist_array_count "$TMP_CFG" "ACPI:Add")"
orig_kext_count="$(plist_array_count "$TMP_CFG" "Kernel:Add")"
orig_k0="$("$PLISTBUDDY" -c "Print :Kernel:Add:0:BundlePath" "$TMP_CFG" 2>/dev/null || true)"

# 11a. Add or update ACPI -> Add -> SSDT-DEEPIDLE.aml via plutil -xml (avoids PlistBuddy index-0 trap)
acpi_idx=0
acpi_found=-1
while [ "$acpi_idx" -lt "$orig_acpi_count" ]; do
    p="$("$PLISTBUDDY" -c "Print :ACPI:Add:${acpi_idx}:Path" "$TMP_CFG" 2>/dev/null || true)"
    if [ "$p" = "SSDT-DEEPIDLE.aml" ]; then
        acpi_found="$acpi_idx"
        break
    fi
    acpi_idx=$((acpi_idx + 1))
done

ACPI_XML='<dict><key>Comment</key><string>Enable Darwin Deep Idle (LPS0/LXEN) for PhxS0ix</string><key>Enabled</key><true/><key>Path</key><string>SSDT-DEEPIDLE.aml</string></dict>'
if [ "$acpi_found" -lt 0 ]; then
    "$PLUTIL" -insert ACPI.Add -xml "$ACPI_XML" -append "$TMP_CFG"
    target_acpi_idx="$orig_acpi_count"
    expected_acpi_count=$((orig_acpi_count + 1))
else
    "$PLUTIL" -replace "ACPI.Add.${acpi_found}" -xml "$ACPI_XML" "$TMP_CFG"
    target_acpi_idx="$acpi_found"
    expected_acpi_count="$orig_acpi_count"
fi

# 11b. Add or update Kernel -> Add -> PhxS0ix.kext via plutil -xml (strictly bounded to XNU 25.6.x)
kext_idx=0
kext_found=-1
while [ "$kext_idx" -lt "$orig_kext_count" ]; do
    bp="$("$PLISTBUDDY" -c "Print :Kernel:Add:${kext_idx}:BundlePath" "$TMP_CFG" 2>/dev/null || true)"
    if [ "$bp" = "PhxS0ix.kext" ]; then
        kext_found="$kext_idx"
        break
    fi
    kext_idx=$((kext_idx + 1))
done

KEXT_XML="<dict><key>Arch</key><string>x86_64</string><key>BundlePath</key><string>PhxS0ix.kext</string><key>Comment</key><string>AMD Phoenix S0ix Deep Idle PM kext v21.5.0 (Xuanpai IRQ7 patch, macOS 26.7.5 / XNU 25.6.0 only)</string><key>Enabled</key><true/><key>ExecutablePath</key><string>Contents/MacOS/PhxS0ix</string><key>MaxKernel</key><string>${MAX_KERNEL}</string><key>MinKernel</key><string>${MIN_KERNEL}</string><key>PlistPath</key><string>Contents/Info.plist</string></dict>"
if [ "$kext_found" -lt 0 ]; then
    "$PLUTIL" -insert Kernel.Add -xml "$KEXT_XML" -append "$TMP_CFG"
    target_kext_idx="$orig_kext_count"
    expected_kext_count=$((orig_kext_count + 1))
else
    "$PLUTIL" -replace "Kernel.Add.${kext_found}" -xml "$KEXT_XML" "$TMP_CFG"
    target_kext_idx="$kext_found"
    expected_kext_count="$orig_kext_count"
fi

# 11c. Ensure -phxs0ix_no_rsmu in NVRAM boot-args using XML-escaped -xml (immune to leading '-v')
has_boot_args=0
cur_boot_args=""
if "$PLISTBUDDY" -c "Print :NVRAM:Add:${NVRAM_GUID}:boot-args" "$TMP_CFG" >/dev/null 2>&1; then
    has_boot_args=1
    cur_boot_args="$("$PLISTBUDDY" -c "Print :NVRAM:Add:${NVRAM_GUID}:boot-args" "$TMP_CFG" 2>/dev/null || true)"
fi
if boot_arg_contains "$cur_boot_args" "-phxs0ixoff"; then
    log_warn "Existing boot-args contains -phxs0ixoff (PhxS0ix kill switch). Remove it manually when ready to enable sleep."
fi
new_boot_args="$(add_boot_arg "$cur_boot_args" "-phxs0ix_no_rsmu")"
escaped_boot_args="$(xml_escape "$new_boot_args")"
if [ "$has_boot_args" -eq 1 ]; then
    "$PLUTIL" -replace "NVRAM.Add.${NVRAM_GUID}.boot-args" -xml "<string>${escaped_boot_args}</string>" "$TMP_CFG"
else
    "$PLUTIL" -insert "NVRAM.Add.${NVRAM_GUID}.boot-args" -xml "<string>${escaped_boot_args}</string>" "$TMP_CFG"
fi

# Normalize XML formatting and run plutil -lint
"$PLUTIL" -convert xml1 "$TMP_CFG"
if ! "$PLUTIL" -lint "$TMP_CFG" >/dev/null 2>&1; then
    log_error "Modified temp config.plist failed plutil -lint! ESP was NOT modified."
    exit 1
fi

# 11d. Strict pre-write invariant checks on staged config.plist
new_acpi_count="$(plist_array_count "$TMP_CFG" "ACPI:Add")"
new_kext_count="$(plist_array_count "$TMP_CFG" "Kernel:Add")"
new_k0="$("$PLISTBUDDY" -c "Print :Kernel:Add:0:BundlePath" "$TMP_CFG" 2>/dev/null || true)"

chk_acpi_path="$("$PLISTBUDDY" -c "Print :ACPI:Add:${target_acpi_idx}:Path" "$TMP_CFG" 2>/dev/null || true)"
chk_acpi_en="$("$PLISTBUDDY" -c "Print :ACPI:Add:${target_acpi_idx}:Enabled" "$TMP_CFG" 2>/dev/null || true)"

chk_kext_bp="$("$PLISTBUDDY" -c "Print :Kernel:Add:${target_kext_idx}:BundlePath" "$TMP_CFG" 2>/dev/null || true)"
chk_kext_en="$("$PLISTBUDDY" -c "Print :Kernel:Add:${target_kext_idx}:Enabled" "$TMP_CFG" 2>/dev/null || true)"
chk_kext_arch="$("$PLISTBUDDY" -c "Print :Kernel:Add:${target_kext_idx}:Arch" "$TMP_CFG" 2>/dev/null || true)"
chk_kext_exe="$("$PLISTBUDDY" -c "Print :Kernel:Add:${target_kext_idx}:ExecutablePath" "$TMP_CFG" 2>/dev/null || true)"
chk_kext_plist="$("$PLISTBUDDY" -c "Print :Kernel:Add:${target_kext_idx}:PlistPath" "$TMP_CFG" 2>/dev/null || true)"
chk_min="$("$PLISTBUDDY" -c "Print :Kernel:Add:${target_kext_idx}:MinKernel" "$TMP_CFG" 2>/dev/null || true)"
chk_max="$("$PLISTBUDDY" -c "Print :Kernel:Add:${target_kext_idx}:MaxKernel" "$TMP_CFG" 2>/dev/null || true)"
chk_args="$("$PLISTBUDDY" -c "Print :NVRAM:Add:${NVRAM_GUID}:boot-args" "$TMP_CFG" 2>/dev/null || true)"

if [ "$orig_kext_count" -gt 0 ] && [ "$new_k0" != "$orig_k0" ]; then
    log_error "Invariant failure: Kernel:Add:0 shifted (${orig_k0} -> ${new_k0})! ESP was NOT modified."
    exit 1
fi
if [ "$new_acpi_count" -ne "$expected_acpi_count" ] || [ "$new_kext_count" -ne "$expected_kext_count" ]; then
    log_error "Invariant failure: array counts mismatch (ACPI ${new_acpi_count}/${expected_acpi_count}, Kernel ${new_kext_count}/${expected_kext_count})! ESP was NOT modified."
    exit 1
fi
if [ "$chk_acpi_path" != "SSDT-DEEPIDLE.aml" ] || [ "$chk_acpi_en" != "true" ]; then
    log_error "Invariant failure: ACPI slot ${target_acpi_idx} check failed (${chk_acpi_path}, enabled=${chk_acpi_en})! ESP was NOT modified."
    exit 1
fi
if [ "$chk_kext_bp" != "PhxS0ix.kext" ] || [ "$chk_kext_en" != "true" ] || \
   [ "$chk_kext_arch" != "x86_64" ] || [ "$chk_kext_exe" != "Contents/MacOS/PhxS0ix" ] || \
   [ "$chk_kext_plist" != "Contents/Info.plist" ] || \
   [ "$chk_min" != "$MIN_KERNEL" ] || [ "$chk_max" != "$MAX_KERNEL" ] || \
   ! boot_arg_contains "$chk_args" "-phxs0ix_no_rsmu"; then
    log_error "Post-edit verification failed on staged config.plist! ESP was NOT modified."
    exit 1
fi

# 12. Deploy EFI files and validated config.plist (COPYFILE_DISABLE=1 + cp -X avoids ._* on FAT32)
mkdir -p "${ESP_MNT}/EFI/OC/ACPI" "${ESP_MNT}/EFI/OC/Kexts"
COPYFILE_DISABLE=1 cp -X "$SRC_SSDT_AML" "${ESP_MNT}/EFI/OC/ACPI/SSDT-DEEPIDLE.aml"
rm -rf "${ESP_MNT}/EFI/OC/Kexts/PhxS0ix.kext"
COPYFILE_DISABLE=1 cp -XR "$SRC_KEXT_DIR" "${ESP_MNT}/EFI/OC/Kexts/PhxS0ix.kext"
chmod 755 "${ESP_MNT}/EFI/OC/Kexts/PhxS0ix.kext/Contents/MacOS/PhxS0ix" 2>/dev/null || true

if ! COPYFILE_DISABLE=1 cp -X "$TMP_CFG" "$CFG_PATH" || ! "$PLUTIL" -lint "$CFG_PATH" >/dev/null 2>&1; then
    log_error "Writing or linting ${CFG_PATH} failed! Restoring backup ${BACKUP_CFG}..."
    COPYFILE_DISABLE=1 cp -X "$BACKUP_CFG" "$CFG_PATH" || true
    exit 1
fi
log_info "Updated ESP files and verified ${CFG_PATH} with plutil -lint."

# 13. Install xuanpai_waked binary and LaunchDaemon
mkdir -p "$DAEMON_DIR"
chown root:wheel "$DAEMON_DIR"
chmod 755 "$DAEMON_DIR"
cp "$TMP_BIN" "${DAEMON_BIN}.new"
chown root:wheel "${DAEMON_BIN}.new"
chmod 755 "${DAEMON_BIN}.new"
mv -f "${DAEMON_BIN}.new" "$DAEMON_BIN"

if [ -e "${DAEMON_DIR}/off" ]; then
    log_warn "Kill switch ${DAEMON_DIR}/off exists; xuanpai_waked will remain passive until you remove it."
fi

cp "$SRC_LAUNCHD_PLIST" "$DAEMON_PLIST"
chown root:wheel "$DAEMON_PLIST"
chmod 644 "$DAEMON_PLIST"
if ! "$PLUTIL" -lint "$DAEMON_PLIST" >/dev/null 2>&1; then
    log_error "Installed LaunchDaemon plist failed plutil -lint: ${DAEMON_PLIST}"
    exit 1
fi

launchctl bootout system "$DAEMON_PLIST" >/dev/null 2>&1 || true
launchctl bootout "system/${DAEMON_LABEL}" >/dev/null 2>&1 || true
wait_sec=0
while [ "$wait_sec" -lt 3 ]; do
    if ! launchctl print "system/${DAEMON_LABEL}" >/dev/null 2>&1; then
        break
    fi
    sleep 1
    wait_sec=$((wait_sec + 1))
done
launchctl enable "system/${DAEMON_LABEL}" >/dev/null 2>&1 || true

s0ix_ready="$(sysctl -n debug.phxs0ix_ready 2>/dev/null || printf '0')"
if [ "$s0ix_ready" = "1" ]; then
    log_info "PhxS0ix is already active in this boot; starting ${DAEMON_LABEL} immediately..."
    if ! launchctl bootstrap system "$DAEMON_PLIST" >/dev/null 2>&1; then
        log_warn "Initial launchctl bootstrap returned non-zero; retrying once after 1s..."
        sleep 1
        launchctl bootstrap system "$DAEMON_PLIST"
    fi
else
    log_info "Installed ${DAEMON_PLIST}. It will start and arm automatically after reboot."
fi

printf '\n========================================================================\n'
printf 'Installation complete!\n'
printf '========================================================================\n'
printf 'Backup config.plist : %s\n' "$BACKUP_CFG"
printf 'Daemon binary       : %s\n' "$DAEMON_BIN"
printf 'LaunchDaemon        : %s\n' "$DAEMON_PLIST"
printf '\nNext steps:\n'
printf '  1. Reboot macOS (ensure your emergency OpenCore USB is handy).\n'
printf '  2. After reaching desktop, WAIT ~90 seconds until %s disappears.\n' "$CANARY_FILE"
printf '  3. Verify arming in /var/log/xuanpai-waked.log:\n'
printf '       tail -n 20 /var/log/xuanpai-waked.log\n'
printf '     Look for: armed Xuanpai shallow Deep Idle: gpe_mask=0x400020 gpio_wake=15 ... fails=0 pmset_rc=0\n'
printf '  4. Emergency kill switches:\n'
printf '     - Boot-time disable : add -phxs0ixoff to boot-args\n'
printf '     - Runtime pause     : sudo touch %s/off && sudo pmset -a disablesleep 1 sleep 0\n' "$DAEMON_DIR"
printf '     - Full clean revert : sudo %s/uninstall_shallow_sleep.sh\n' "$SCRIPT_DIR"
printf '========================================================================\n'
