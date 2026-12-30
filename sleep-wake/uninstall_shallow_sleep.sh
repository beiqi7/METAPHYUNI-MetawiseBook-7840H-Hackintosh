#!/bin/bash
# uninstall_shallow_sleep.sh — Clean lossless rollback script for METAPHYUNI
# MetawiseBook (Xuanpai Xuanzhixing) shallow Deep Idle + dual-wake stack.
#
# Stops & removes local.xuanpai-waked, removes /Users/Shared/gpu/xuanpai-wake,
# IMMEDIATELY restores safe pmset sleep lock (disablesleep 1, sleep 0), and
# cleanly removes PhxS0ix.kext, SSDT-DEEPIDLE.aml, and -phxs0ix_no_rsmu from
# the OpenCore ESP (with timestamped backup, invariant checks, and plutil -lint).
#
# Compatible with macOS built-in /bin/bash (3.2).
# SPDX-License-Identifier: LicenseRef-MITNC-1.1
# Rights-Reserved: TDM reserved under EU 2019/790 Art. 4(3), subject to LICENSE

set -euo pipefail

PLISTBUDDY="/usr/libexec/PlistBuddy"
PLUTIL="/usr/bin/plutil"

NVRAM_GUID="7C436110-AB2A-4BBB-A880-FE41995C9F82"
CANARY_FILE="/var/db/phxboot.pending"
DAEMON_DIR="/Users/Shared/gpu/xuanpai-wake"
DAEMON_PLIST="/Library/LaunchDaemons/local.xuanpai-waked.plist"
DAEMON_LABEL="local.xuanpai-waked"
LOG_FILE="/var/log/xuanpai-waked.log"

ESP_ARG=""
DRY_RUN=0
ASSUME_YES=0
SKIP_ESP=0
FORCE=0

TMP_CFG=""
TEMP_SCAN_MOUNT=""
SCRIPT_MOUNTED_ESP=""

usage() {
    cat <<'EOF'
Usage:
  sudo ./uninstall_shallow_sleep.sh [options]

Options:
  --esp /dev/diskXsY   Explicitly specify the OpenCore EFI System Partition (ESP).
                       If omitted, the script dynamically scans EFI partitions
                       containing EFI/OC/config.plist and asks for confirmation.
  --skip-esp           Only remove macOS daemon/runtime and restore pmset sleep
                       lock; do not touch any EFI partition.
  --dry-run            Preview all rollback steps and ESP detection without
                       modifying any file, LaunchDaemon, pmset, or ESP.
  --yes                Skip the interactive [y/N] confirmation prompt (when
                       target ESP is unambiguous or --skip-esp is set).
  --force              Allow running even while /var/db/phxboot.pending exists
                       (still DO NOT reboot until /var/db/phxboot.pending clears).
  -h, --help           Show this help message.
EOF
}

log_info()  { printf '[INFO] %s\n' "$*"; }
log_warn()  { printf '[WARN] %s\n' "$*" >&2; }
log_error() { printf '[ERROR] %s\n' "$*" >&2; }

cleanup() {
    if [ -n "$TMP_CFG" ] && [ -f "$TMP_CFG" ]; then
        rm -f "$TMP_CFG" 2>/dev/null || true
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

remove_boot_arg() {
    local current="$1"
    local target="$2"
    (
        set -f
        out=""
        for tok in $current; do
            if [ "$tok" != "$target" ]; then
                if [ -z "$out" ]; then
                    out="$tok"
                else
                    out="${out} ${tok}"
                fi
            fi
        done
        printf '%s' "$out"
    )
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
        --skip-esp)
            SKIP_ESP=1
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
    log_error "This uninstaller must be run on macOS (detected: $(uname -s))."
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

# 2. Boot canary check (/var/db/phxboot.pending)
if [ -e "$CANARY_FILE" ]; then
    log_warn "Detected ${CANARY_FILE} (90-second phxboot safety window is active)."
    if [ "$FORCE" -ne 1 ] && [ "$DRY_RUN" -ne 1 ]; then
        log_error "Wait until ${CANARY_FILE} disappears (~90s after boot), or pass --force (and do NOT reboot until it clears)."
        exit 1
    fi
fi

# 3. Dynamic OpenCore ESP discovery (unless --skip-esp)
SELECTED_ESP=""
SELECTED_MNT=""
SELECTED_WAS_MOUNTED=0
SELECTED_WAS_RO=0

if [ "$SKIP_ESP" -eq 0 ]; then
    for req_bin in "$PLISTBUDDY" "$PLUTIL" /usr/sbin/diskutil; do
        if [ ! -x "$req_bin" ]; then
            log_error "Required macOS tool missing: $req_bin"
            exit 1
        fi
    done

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
            log_error "${ESP_NORM} does not contain EFI/OC/config.plist."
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
            log_warn "No EFI partition containing EFI/OC/config.plist was found."
            log_warn "Re-run with --esp /dev/diskXsY or --skip-esp to clean macOS side only."
            exit 1
        elif [ "$cand_count" -eq 1 ]; then
            SELECTED_ESP="${CANDIDATES[0]}"
            log_info "Found OpenCore ESP: ${CAND_DESC[0]}"
        else
            log_warn "Multiple OpenCore EFI partitions detected:"
            idx=0
            while [ "$idx" -lt "$cand_count" ]; do
                printf '  [%d] %s\n' "$((idx + 1))" "${CAND_DESC[$idx]}"
                idx=$((idx + 1))
            done
            if [ "$DRY_RUN" -eq 1 ] || [ "$ASSUME_YES" -eq 1 ]; then
                log_error "Ambiguous ESP in non-interactive mode. Re-run with --esp /dev/diskXsY or --skip-esp."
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
fi

# Print planned rollback actions
printf '\n========================================================================\n'
printf 'Xuanpai MetawiseBook Shallow Deep Idle Uninstaller / Rollback\n'
printf '========================================================================\n'
printf 'macOS rollback:\n'
printf '  - Stop & delete  : %s\n' "$DAEMON_PLIST"
printf '  - Remove dir     : %s\n' "$DAEMON_DIR"
printf '  - Restore pmset  : pmset -a disablesleep 1 sleep 0 hibernatemode 0 standby 0\n'
printf '                     autopoweroff 0 powernap 0 proximitywake 0 tcpkeepalive 0 womp 0\n'
if [ "$SKIP_ESP" -eq 0 ]; then
    printf 'ESP rollback (%s):\n' "$SELECTED_ESP"
    printf '  - Backup         : EFI/OC/config.plist -> EFI/OC/config.plist.uninstall-bak.<timestamp>\n'
    printf '  - config.plist   : Remove SSDT-DEEPIDLE.aml, PhxS0ix.kext, and -phxs0ix_no_rsmu\n'
    printf '  - Delete files   : EFI/OC/ACPI/SSDT-DEEPIDLE.aml and EFI/OC/Kexts/PhxS0ix.kext\n'
    printf '  - Validate       : Invariant checks + plutil -lint before and after writing config.plist\n'
else
    printf 'ESP rollback       : SKIPPED (--skip-esp)\n'
fi
printf '========================================================================\n\n'

if [ "$DRY_RUN" -eq 1 ]; then
    log_info "[DRY-RUN] Preview complete. No files or settings were modified."
    exit 0
fi

if [ "$ASSUME_YES" -ne 1 ]; then
    printf 'Proceed with rollback? [y/N]: '
    read -r ans || ans=""
    case "$ans" in
        y|Y|yes|YES) ;;
        *)
            log_info "Aborted by user. No changes were made."
            exit 0
            ;;
    esac
fi

# 4. Stop and remove LaunchDaemon + daemon directory
log_info "Stopping and removing ${DAEMON_LABEL}..."
launchctl bootout system "$DAEMON_PLIST" >/dev/null 2>&1 || true
launchctl bootout "system/${DAEMON_LABEL}" >/dev/null 2>&1 || true
rm -f "$DAEMON_PLIST"
rm -rf "$DAEMON_DIR"

# 5. IMMEDIATELY re-lock macOS sleep policy (note: touching 'off' alone does NOT restore disablesleep 1)
log_info "Restoring safe no-sleep pmset policy (disablesleep 1, sleep 0)..."
/usr/bin/pmset -a \
    disablesleep 1 \
    sleep 0 \
    hibernatemode 0 \
    standby 0 \
    autopoweroff 0 \
    powernap 0 \
    proximitywake 0 \
    tcpkeepalive 0 \
    womp 0

# 6. Clean ESP config.plist and files (unless --skip-esp)
BACKUP_CFG=""
if [ "$SKIP_ESP" -eq 0 ]; then
    if [ "$SELECTED_WAS_MOUNTED" -eq 1 ] && [ "$SELECTED_WAS_RO" -eq 0 ]; then
        ESP_MNT="$SELECTED_MNT"
        log_info "Using already mounted read-write ESP at ${ESP_MNT}."
    else
        if [ "$SELECTED_WAS_MOUNTED" -eq 1 ] && [ "$SELECTED_WAS_RO" -eq 1 ]; then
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

    TIMESTAMP="$(date "+%Y%m%d-%H%M%S")"
    BACKUP_CFG="${CFG_PATH}.uninstall-bak.${TIMESTAMP}"
    COPYFILE_DISABLE=1 cp -X "$CFG_PATH" "$BACKUP_CFG"
    log_info "Backed up config.plist to ${BACKUP_CFG}"

    TMP_CFG="$(mktemp /tmp/xuanpai-sleep-uninst.XXXXXX)"
    cp "$CFG_PATH" "$TMP_CFG"

    # Snapshot original invariants before mutating
    orig_acpi_count="$(plist_array_count "$TMP_CFG" "ACPI:Add")"
    orig_kext_count="$(plist_array_count "$TMP_CFG" "Kernel:Add")"
    orig_k0="$("$PLISTBUDDY" -c "Print :Kernel:Add:0:BundlePath" "$TMP_CFG" 2>/dev/null || true)"

    # Remove all SSDT-DEEPIDLE.aml entries from ACPI -> Add using plutil -remove
    removed_acpi=0
    idx=0
    while "$PLISTBUDDY" -c "Print :ACPI:Add:${idx}" "$TMP_CFG" >/dev/null 2>&1; do
        p="$("$PLISTBUDDY" -c "Print :ACPI:Add:${idx}:Path" "$TMP_CFG" 2>/dev/null || true)"
        if [ "$p" = "SSDT-DEEPIDLE.aml" ]; then
            "$PLUTIL" -remove "ACPI.Add.${idx}" "$TMP_CFG"
            removed_acpi=$((removed_acpi + 1))
        else
            idx=$((idx + 1))
        fi
    done

    # Remove all PhxS0ix.kext entries from Kernel -> Add using plutil -remove
    removed_kext=0
    idx=0
    while "$PLISTBUDDY" -c "Print :Kernel:Add:${idx}" "$TMP_CFG" >/dev/null 2>&1; do
        bp="$("$PLISTBUDDY" -c "Print :Kernel:Add:${idx}:BundlePath" "$TMP_CFG" 2>/dev/null || true)"
        if [ "$bp" = "PhxS0ix.kext" ]; then
            "$PLUTIL" -remove "Kernel.Add.${idx}" "$TMP_CFG"
            removed_kext=$((removed_kext + 1))
        else
            idx=$((idx + 1))
        fi
    done

    # Remove -phxs0ix_no_rsmu from NVRAM boot-args using XML-escaped -xml (immune to leading '-v')
    if "$PLISTBUDDY" -c "Print :NVRAM:Add:${NVRAM_GUID}:boot-args" "$TMP_CFG" >/dev/null 2>&1; then
        cur_boot_args="$("$PLISTBUDDY" -c "Print :NVRAM:Add:${NVRAM_GUID}:boot-args" "$TMP_CFG" 2>/dev/null || true)"
        new_boot_args="$(remove_boot_arg "$cur_boot_args" "-phxs0ix_no_rsmu")"
        if [ "$new_boot_args" != "$cur_boot_args" ]; then
            escaped_boot_args="$(xml_escape "$new_boot_args")"
            "$PLUTIL" -replace "NVRAM.Add.${NVRAM_GUID}.boot-args" -xml "<string>${escaped_boot_args}</string>" "$TMP_CFG"
        fi
    fi

    "$PLUTIL" -convert xml1 "$TMP_CFG"
    if ! "$PLUTIL" -lint "$TMP_CFG" >/dev/null 2>&1; then
        log_error "Modified temp config.plist failed plutil -lint! ESP was NOT modified."
        exit 1
    fi

    # Strict pre-write invariant checks on staged config.plist
    new_acpi_count="$(plist_array_count "$TMP_CFG" "ACPI:Add")"
    new_kext_count="$(plist_array_count "$TMP_CFG" "Kernel:Add")"
    new_k0="$("$PLISTBUDDY" -c "Print :Kernel:Add:0:BundlePath" "$TMP_CFG" 2>/dev/null || true)"

    if [ "$orig_kext_count" -gt 0 ] && [ "$orig_k0" != "PhxS0ix.kext" ] && [ "$new_k0" != "$orig_k0" ]; then
        log_error "Invariant failure: Kernel:Add:0 shifted (${orig_k0} -> ${new_k0})! ESP was NOT modified."
        exit 1
    fi
    if [ "$new_acpi_count" -ne $((orig_acpi_count - removed_acpi)) ] || \
       [ "$new_kext_count" -ne $((orig_kext_count - removed_kext)) ]; then
        log_error "Invariant failure: post-removal array counts mismatch! ESP was NOT modified."
        exit 1
    fi

    chk_i=0
    while [ "$chk_i" -lt "$new_acpi_count" ]; do
        p="$("$PLISTBUDDY" -c "Print :ACPI:Add:${chk_i}:Path" "$TMP_CFG" 2>/dev/null || true)"
        if [ "$p" = "SSDT-DEEPIDLE.aml" ]; then
            log_error "Invariant failure: SSDT-DEEPIDLE.aml still present in ACPI:Add! ESP was NOT modified."
            exit 1
        fi
        chk_i=$((chk_i + 1))
    done

    chk_i=0
    while [ "$chk_i" -lt "$new_kext_count" ]; do
        bp="$("$PLISTBUDDY" -c "Print :Kernel:Add:${chk_i}:BundlePath" "$TMP_CFG" 2>/dev/null || true)"
        if [ "$bp" = "PhxS0ix.kext" ]; then
            log_error "Invariant failure: PhxS0ix.kext still present in Kernel:Add! ESP was NOT modified."
            exit 1
        fi
        chk_i=$((chk_i + 1))
    done

    if "$PLISTBUDDY" -c "Print :NVRAM:Add:${NVRAM_GUID}:boot-args" "$TMP_CFG" >/dev/null 2>&1; then
        chk_args="$("$PLISTBUDDY" -c "Print :NVRAM:Add:${NVRAM_GUID}:boot-args" "$TMP_CFG" 2>/dev/null || true)"
        if boot_arg_contains "$chk_args" "-phxs0ix_no_rsmu"; then
            log_error "Invariant failure: -phxs0ix_no_rsmu still present in boot-args! ESP was NOT modified."
            exit 1
        fi
    fi

    if ! COPYFILE_DISABLE=1 cp -X "$TMP_CFG" "$CFG_PATH" || ! "$PLUTIL" -lint "$CFG_PATH" >/dev/null 2>&1; then
        log_error "Writing or linting ${CFG_PATH} failed! Restoring backup ${BACKUP_CFG}..."
        COPYFILE_DISABLE=1 cp -X "$BACKUP_CFG" "$CFG_PATH" || true
        exit 1
    fi

    rm -f "${ESP_MNT}/EFI/OC/ACPI/SSDT-DEEPIDLE.aml"
    rm -rf "${ESP_MNT}/EFI/OC/Kexts/PhxS0ix.kext"

    log_info "Cleaned ESP config.plist (removed ACPI=${removed_acpi}, Kernel=${removed_kext}) and verified with plutil -lint."
fi

printf '\n========================================================================\n'
printf 'Rollback complete!\n'
printf '========================================================================\n'
printf 'Sleep policy        : LOCKED (pmset disablesleep=1, sleep=0)\n'
if [ -n "$BACKUP_CFG" ]; then
    printf 'Backup config.plist : %s\n' "$BACKUP_CFG"
fi
printf 'Log file retained   : %s (delete manually if no longer needed)\n' "$LOG_FILE"
printf '\nReboot macOS (once %s is absent) to unload PhxS0ix.kext completely.\n' "$CANARY_FILE"
printf '========================================================================\n'
