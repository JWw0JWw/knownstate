# Knownstate Agent Mirror — Reporting and User Experience Modules

- **Bundle:** `09_reporting_and_ux.md`
- **Knownstate Version:** `0.9.0`
- **Included Files:** 8

## Table of Contents

- [modules/bundle/bundle.sh](#modulesbundlebundlesh)
- [modules/diagnostics/diagnostics.sh](#modulesdiagnosticsdiagnosticssh)
- [modules/investigate/investigate.sh](#modulesinvestigateinvestigatesh)
- [modules/overview/overview.sh](#modulesoverviewoverviewsh)
- [modules/resolve/resolve.sh](#modulesresolveresolvesh)
- [modules/timers/report_timers.sh](#modulestimersreport_timerssh)
- [modules/tour/tour.sh](#modulestourtoursh)
- [modules/whats_new/whats_new.sh](#moduleswhats_newwhats_newsh)
---

## modules/bundle/bundle.sh

- **Path:** `modules/bundle/bundle.sh` | **Language:** bash | **Lines:** 261
- **Summary:** Sanitized Support Bundle — Collects read-only diagnostics, redacts personal identifiers, and writes a reviewable support archive. Never prompts for sudo.

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Sanitized Support Bundle
# File: modules/bundle/bundle.sh
# Version: 0.9.0
# Collects read-only diagnostics, redacts personal identifiers,
# and writes a reviewable support archive. Never prompts for sudo.
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

BUNDLE_ENGINE="$KNOWNSTATE_ROOT/lib/bundle_engine.py"
BUNDLE_TMP=""

cleanup_bundle() {
    if [[ -n "$BUNDLE_TMP" ]]; then
        rm -rf -- "$BUNDLE_TMP" || true
    fi
}
trap cleanup_bundle EXIT

show_help() {
    cat <<'HELP'
KNOWNSTATE SUPPORT BUNDLE

Usage:
    knownstate bundle
    knownstate bundle --output PATH
    knownstate bundle help

Collects read-only diagnostics into a compressed archive that you can
inspect before attaching to a GitHub issue or discussion:
    knownstate --version
    knownstate doctor
    knownstate timer status
    knownstate overview --json and its full saved report
    whitelisted settings from config/settings.conf and config/local.conf

Personal and host identifiers are replaced with stable tokens, and
MANIFEST.txt lists every included file and redaction rule.

Options:
    --output PATH       Write the archive to PATH (refuses to overwrite)
    help, -h, --help    Show this help and exit

Without --output, the archive is written to:
    reports/knownstate_bundle_<YYYYmmdd_HHMMSS>.tar.gz

The command is read-only for the system: it never prompts for sudo and
never edits configuration files.

Exit codes:
    0  Bundle created or help shown
    1  Collection or archive failure, including an existing output file
    2  Invalid usage
HELP
}

collect_command() {
    local name="$1"
    shift
    local status=0

    KNOWNSTATE_LAST_SEEN_FILE="$BUNDLE_TMP/.last_seen" \
        "$@" > "$collect/$name" 2>&1 || status=$?
    if (( status != 0 )); then
        printf '\n[command exited with status %s]\n' "$status" >> "$collect/$name"
    fi
}

bundle_usage_error() {
    error "$1"
    info "Usage: knownstate bundle [--output PATH]"
    exit 2
}

output_path=""
while (( $# > 0 )); do
    case "$1" in
        --output)
            if (( $# < 2 )) || [[ -z "${2:-}" ]]; then
                bundle_usage_error "--output requires a path."
            fi
            output_path="$2"
            shift 2
            ;;
        --output=*)
            output_path="${1#--output=}"
            if [[ -z "$output_path" ]]; then
                bundle_usage_error "--output requires a path."
            fi
            shift
            ;;
        help|-h|--help)
            show_help
            exit 0
            ;;
        *)
            bundle_usage_error "Unexpected bundle arguments: $*"
            ;;
    esac
done

if ! command_exists python3; then
    error "Python 3 is required to redact and package the support bundle."
    exit 1
fi

if [[ -n "$output_path" ]]; then
    if [[ -e "$output_path" || -L "$output_path" ]]; then
        error "Refusing to overwrite existing file: $output_path"
        exit 1
    fi
    output_dir=$(dirname -- "$output_path")
    if [[ ! -d "$output_dir" ]]; then
        mkdir -p -- "$output_dir" || {
            error "Could not create output directory: $output_dir"
            exit 1
        }
    fi
else
    reports_dir="${KNOWNSTATE_REPORTS_DIR:-$KNOWNSTATE_ROOT/reports}"
    mkdir -p -- "$reports_dir" || {
        error "Could not create reports directory: $reports_dir"
        exit 1
    }
    output_path="$reports_dir/knownstate_bundle_$(date '+%Y%m%d_%H%M%S').tar.gz"
    if [[ -e "$output_path" || -L "$output_path" ]]; then
        error "Refusing to overwrite existing file: $output_path"
        exit 1
    fi
fi

if ! BUNDLE_TMP=$(mktemp -d "${TMPDIR:-/tmp}/knownstate_bundle.XXXXXX"); then
    BUNDLE_TMP=""
    error "Could not create a temporary directory for the bundle."
    exit 1
fi

collect="$BUNDLE_TMP/collect"
if ! mkdir -p -- "$collect"; then
    error "Could not prepare the bundle workspace."
    exit 1
fi

collect_command "version.txt" \
    bash "$KNOWNSTATE_ROOT/knownstate" --version
collect_command "doctor.txt" \
    bash "$KNOWNSTATE_ROOT/knownstate" doctor
collect_command "timer_status.txt" \
    bash "$KNOWNSTATE_ROOT/knownstate" timer status

overview_status=0
KNOWNSTATE_LAST_SEEN_FILE="$BUNDLE_TMP/.last_seen" \
    bash "$KNOWNSTATE_ROOT/knownstate" overview --json \
    > "$collect/overview.json" 2> "$BUNDLE_TMP/overview.stderr" || overview_status=$?
if [[ ! -s "$collect/overview.json" ]]; then
    printf '{"error": "knownstate overview --json produced no output (exit %s)"}\n' \
        "$overview_status" > "$collect/overview.json"
fi

report_path=""
report_path=$(python3 - "$collect/overview.json" <<'PY' 2>/dev/null || true
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as handle:
        data = json.load(handle)
    print(data.get("report_path", ""))
except (OSError, ValueError):
    pass
PY
)
if [[ -n "$report_path" && -f "$report_path" ]]; then
    cp -- "$report_path" "$collect/overview_report.txt" 2>/dev/null || true
else
    latest_overview=$(ls -1t "${KNOWNSTATE_REPORTS_DIR:-$KNOWNSTATE_ROOT/reports}"/overview_*.txt 2>/dev/null | head -n 1 || true)
    if [[ -n "$latest_overview" && -f "$latest_overview" ]]; then
        cp -- "$latest_overview" "$collect/overview_report.txt" 2>/dev/null || true
    fi
fi
if [[ ! -f "$collect/overview_report.txt" ]]; then
    printf 'No full overview report was available.\n' > "$collect/overview_report.txt"
fi

settings_status=0
python3 "$BUNDLE_ENGINE" settings-whitelist "$KNOWNSTATE_CONFIG" \
    > "$collect/settings.txt" 2> "$BUNDLE_TMP/settings.stderr" || settings_status=$?
if (( settings_status != 0 )); then
    printf '(Could not read whitelisted settings from %s)\n' "$KNOWNSTATE_CONFIG" \
        > "$collect/settings.txt"
fi

if ! python3 "$BUNDLE_ENGINE" redact-dir "$collect"; then
    error "Could not redact the collected files; no bundle was written."
    exit 1
fi

files=(version.txt doctor.txt timer_status.txt overview.json overview_report.txt settings.txt)
bundle_version=$(sed -n 's/^Knownstate version //p' "$collect/version.txt" | head -n 1 || true)

{
    printf 'KNOWNSTATE SUPPORT BUNDLE MANIFEST\n'
    printf '==================================\n\n'
    printf 'Tool      : Knownstate %s\n' "${bundle_version:-unknown}"
    printf 'Generated : %s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
    printf 'Archive   : %s\n\n' "$(basename -- "$output_path")"
    printf 'Included files (inspect every file before sharing):\n'
    printf '  %-20s %s\n' "MANIFEST.txt" "(this file)"
    for file in "${files[@]}"; do
        if [[ -f "$collect/$file" ]]; then
            size=$(wc -c < "$collect/$file" | tr -d ' ')
            printf '  %-20s %s bytes\n' "$file" "$size"
        fi
    done
    cat <<'RULES'

Redaction applied to every collected file:
  $USER                              -> <USER>
  $HOME                              -> <HOME>
  hostname and FQDN                  -> <HOST>
  non-loopback IPv4/IPv6 addresses   -> <IP_N>
  MAC addresses                      -> <MAC_N>
  /dev/disk/by-uuid/* and UUIDs      -> <UUID_N>

Loopback addresses (127.0.0.0/8 and ::1) are kept. Numbered tokens are
stable within this bundle: the same value maps to the same token in every
file. No telemetry is sent; nothing is uploaded unless you attach this file.
RULES
} > "$collect/MANIFEST.txt"

if ! tar -czf "$BUNDLE_TMP/bundle.tar.gz" -C "$collect" \
    MANIFEST.txt "${files[@]}"; then
    error "Could not create the bundle archive."
    exit 1
fi

if [[ -e "$output_path" || -L "$output_path" ]]; then
    error "Refusing to overwrite existing file: $output_path"
    exit 1
fi

if ! mv -- "$BUNDLE_TMP/bundle.tar.gz" "$output_path"; then
    error "Could not write the bundle archive: $output_path"
    exit 1
fi

success "Support bundle written: $output_path"
info "Inspect it with: tar -xzf \"$output_path\" -O MANIFEST.txt"
info "Review every file before attaching it to an issue or discussion."
```

---

## modules/diagnostics/diagnostics.sh

- **Path:** `modules/diagnostics/diagnostics.sh` | **Language:** bash | **Lines:** 233
- **Summary:** System Diagnostics

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - System Diagnostics
# File: modules/diagnostics/diagnostics.sh
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"
KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

# ------------------------------------------------------------
# Help
# ------------------------------------------------------------

show_help() {
    cat <<'HELP'
KNOWNSTATE DIAGNOSTICS

Usage:
    knownstate diagnostics
    knownstate diagnostics help

Purpose:
    Generate a read-only inventory of system hardware and
    operating-system information.

Collected information:
    - Operating system and kernel
    - CPU information
    - Memory and swap
    - Storage devices and filesystems
    - PCI hardware and drivers
    - USB hardware
    - Network interface link state
    - Firmware boot mode

A timestamped report is saved in the reports directory.

No system settings or files are modified.
HELP
}

# Validate arguments before initializing or creating a report.
if (( $# > 1 )); then
    error "Unexpected diagnostics arguments: ${*:2}"
    show_help
    exit 2
fi

if (( $# == 1 )); then
    case "$1" in
        help|-h|--help)
            show_help
            exit 0
            ;;
        *)
            error "Unknown diagnostics option: $1"
            show_help
            exit 2
            ;;
    esac
fi

# ------------------------------------------------------------
# Report setup
# ------------------------------------------------------------

init_findings "diagnostics"

knownstate_init

if [[ "${KNOWNSTATE_OVERVIEW_MODE:-0}" != "1" ]]; then
    REPORT_FILE="$KNOWNSTATE_REPORTS_DIR/diagnostics_$(date +%Y%m%d_%H%M%S).txt"
    # Show diagnostic output in the terminal and save a report.
    exec > >(tee "$REPORT_FILE") 2>&1
else
    REPORT_FILE="(included in overview report)"
fi

# ------------------------------------------------------------
# Optional command runner
# ------------------------------------------------------------

run_optional() {
    local title="$1"
    shift

    local executable="$1"

    section "$title"

    if command_exists "$executable"; then
        "$@"
    else
        info "Skipped: optional command '$executable' is unavailable."
    fi
}

# ------------------------------------------------------------
# Operating system and kernel
# ------------------------------------------------------------

show_system_information() {
    section "Operating System and Kernel"

    if [[ -r /etc/os-release ]]; then
        # This file provides the distribution's identification fields.
        source /etc/os-release
        printf 'Distribution: %s\n' "${PRETTY_NAME:-Unknown}"
    else
        warning "Operating-system identification file is unavailable."
    fi

    printf 'Hostname: %s\n' "$(hostname)"
    printf 'Kernel: %s\n' "$(uname -r)"
    printf 'Architecture: %s\n' "$(uname -m)"

    if command_exists uptime; then
        printf 'Uptime: %s\n' "$(uptime -p 2>/dev/null || uptime)"
    fi
}

# ------------------------------------------------------------
# Firmware boot mode
# ------------------------------------------------------------

check_firmware_mode() {
    section "System Firmware"

    if [[ -d /sys/firmware/efi ]]; then
        info "UEFI firmware interface detected."
        record_finding "INFO" "KNOWNSTATE_FIRMWARE_UEFI" \
            "System booted using UEFI firmware" \
            "/sys/firmware/efi is present" ""
    else
        info "UEFI runtime directory not present; system may have booted using legacy BIOS."
        record_finding "INFO" "KNOWNSTATE_FIRMWARE_BIOS" \
            "System appears to boot using legacy BIOS firmware" \
            "/sys/firmware/efi is absent" ""
    fi
}

# ------------------------------------------------------------
# Virtualization / container host detection
# ------------------------------------------------------------

check_virtualization() {
    section "Virtualization / Container Environment"

    local virt=""

    if command_exists systemd-detect-virt; then
        virt=$(systemd-detect-virt 2>/dev/null || true)
    fi

    if [[ -z "$virt" || "$virt" == "none" ]]; then
        if [[ -f /.dockerenv ]] ||
            grep -qE 'docker|lxc|kubepods' /proc/1/cgroup 2>/dev/null
        then
            virt="container"
        fi
    fi

    if [[ -n "$virt" && "$virt" != "none" ]]; then
        notice "Virtualization detected: $virt"
        record_finding "INFO" "KNOWNSTATE_DIAG_VIRTUALIZED" \
            "System is running virtualized ($virt)" \
            "systemd-detect-virt reported $virt" ""
    else
        info "No virtualization detected (bare metal)."
    fi
}

# ------------------------------------------------------------
# Main diagnostic run
# ------------------------------------------------------------

banner

info "Starting read-only system diagnostics"
info "Date: $(date '+%Y-%m-%d %H:%M:%S')"
info "Hostname: $(hostname)"

show_system_information

run_optional "CPU Information" lscpu

run_optional "Memory Information" free -h

run_optional "Swap Information" swapon --show

run_optional "Storage Devices" \
    lsblk -e 7 -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINT,MODEL

run_optional "PCI Hardware and Drivers" lspci -nnk

run_optional "USB Hardware" lsusb

run_optional "Network Interface Link State" ip -brief link

check_firmware_mode
check_virtualization

# ------------------------------------------------------------
# Completion
# ------------------------------------------------------------

section "Diagnostics Complete"

success "Hardware and OS inventory collected."
record_finding "PASS" "KNOWNSTATE_DIAG_INVENTORY_OK" \
    "Hardware and OS inventory collected" "" ""

if [[ "${KNOWNSTATE_OVERVIEW_MODE:-0}" == "1" ]]; then
    info "Output included in the overview report."
else
    info "Report saved to: $REPORT_FILE"
fi

info "Diagnostics are read-only. No system settings or files were modified."

finalize_findings

if [[ "${KNOWNSTATE_OVERVIEW_MODE:-0}" != "1" ]]; then
    knownstate_prune_reports "diagnostics"
fi
```

---

## modules/investigate/investigate.sh

- **Path:** `modules/investigate/investigate.sh` | **Language:** bash | **Lines:** 284
- **Summary:** Targeted Problem Investigation Engine — Deep, read-only multi-stage diagnostics by topic or Finding ID

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Targeted Problem Investigation Engine
# File: modules/investigate/investigate.sh
# Version: 0.9.0
# Deep, read-only multi-stage diagnostics by topic or Finding ID
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="$KNOWNSTATE_ROOT/config/settings.conf"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

# Reject unexpected arguments before running any diagnostics.
if (( $# > 2 )); then
    error "Unexpected investigate arguments: ${*:3}"
    info "Usage: knownstate investigate <topic | KNOWNSTATE_FINDING_ID> [KEY=VALUE | unit]"
    exit 2
fi

show_help() {
    cat <<'HELP'
KNOWNSTATE TARGETED INVESTIGATION ENGINE

Usage:
    knownstate investigate <topic | KNOWNSTATE_FINDING_ID> [KEY=VALUE | unit]

Context substitution:
    Diagnostic and remediation commands use {KEY} placeholders. Pass
    KEY=VALUE pairs to substitute them, or a bare value to set UNIT.
    Catalog findings show next steps, remediation safety details, and a
    tip when a placeholder still needs context.

Topics:
    storage     Filesystem capacity, inode hotspots, mounts, and large directories
    services    Failed system/user units, recent unit logs, and boot journal errors
    boot        Boot critical chain, slowest startup units, kernel faults, and crash files
    network     Interface addresses, routes, DNS status, and listening sockets
    resources   Top CPU/memory processes, swap breakdown, and zombie process trees
    security    UID 0 accounts, UFW status, AppArmor profiles, and temp permissions

Examples:
    knownstate investigate storage
    knownstate investigate services
    knownstate investigate KNOWNSTATE_ZOMBIE_PROCESSES_FOUND
    knownstate investigate KNOWNSTATE_SERVICE_FAILURE UNIT=apport-autoreport.service
    knownstate investigate KNOWNSTATE_SERVICE_FAILURE apport-autoreport.service
HELP
}

# ------------------------------------------------------------
# Lookup Finding ID metadata from diagnostic_catalog.json
# ------------------------------------------------------------

investigate_finding_id() {
    local fid="$1"
    local target="${2:-}"

    section "Catalog Lookup: $fid"

    # Delegate catalog lookup, {KEY} substitution, and formatting to the
    # unified findings engine. A bare value preserves the historical
    # behavior of being treated as the UNIT placeholder.
    if [[ -z "$target" ]]; then
        python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-investigate \
            "$fid" --catalog "$KNOWNSTATE_CATALOG_FILE"
    elif [[ "$target" == *=* ]]; then
        python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-investigate \
            "$fid" "$target" --catalog "$KNOWNSTATE_CATALOG_FILE"
    else
        python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-investigate \
            "$fid" "UNIT=$target" --catalog "$KNOWNSTATE_CATALOG_FILE"
    fi
}

# ------------------------------------------------------------
# Domain-specific multi-stage read-only investigations
# ------------------------------------------------------------

investigate_storage() {
    section "Stage 1: Filesystem Capacity & Inodes"
    df -hT -x tmpfs -x devtmpfs -x squashfs 2>/dev/null || df -h
    printf '\n'
    df -ih -x tmpfs -x devtmpfs -x squashfs 2>/dev/null || df -i

    section "Stage 2: Active Block Mounts & Options"
    findmnt --real --output TARGET,SOURCE,FSTYPE,OPTIONS 2>/dev/null || mount

    section "Stage 3: Largest Directories in $HOME"
    du -xhd 2 "$HOME" 2>/dev/null | sort -hr | head -n 15
}

investigate_services() {
    section "Stage 1: Failed System & User Units"
    systemctl --failed --no-pager 2>/dev/null || true
    printf '\n'
    systemctl --user --failed --no-pager 2>/dev/null || true

    section "Stage 2: Current Boot Error-Priority Journal (Grouped)"
    if command_exists journalctl; then
        local journal_errors
        journal_errors=$(journalctl -p 3 -b --no-pager -o cat 2>/dev/null |
            grep -v '^-- ' || true)

        # Match boot_audit.sh: configured benign desktop/Bluetooth noise never
        # reaches the investigation output. An empty setting keeps every line.
        if [[ -n "${IGNORED_JOURNAL_REGEX:-}" && -n "$journal_errors" ]]; then
            journal_errors=$(printf '%s\n' "$journal_errors" |
                grep -viE "$IGNORED_JOURNAL_REGEX" || true)
        fi

        # Ignored transient boot units (e.g. apport-autoreport.service) are
        # stripped literally, so no regex metacharacters in unit names matter.
        if [[ -n "${IGNORED_BOOT_UNITS:-}" && -n "$journal_errors" ]]; then
            local ignored_unit
            while IFS= read -r ignored_unit; do
                if [[ -z "$ignored_unit" ]]; then
                    continue
                fi
                journal_errors=$(printf '%s\n' "$journal_errors" |
                    grep -vF -- "$ignored_unit" || true)
            done < <(printf '%s\n' "$IGNORED_BOOT_UNITS" |
                tr ', \t' '\n\n\n' | sed '/^$/d')
        fi

        # -o cat emits the message only, so grouping reflects the actual
        # message signature instead of the hostname field.
        if [[ -n "$journal_errors" ]]; then
            printf '%s\n' "$journal_errors" |
                sed -E 's/[0-9]+/N/g' | sort | uniq -c | sort -nr | head -n 15
        else
            info "No error-priority journal entries remain after noise filtering."
        fi

        printf '\n--- Recent Error Lines ---\n'
        if [[ -n "$journal_errors" ]]; then
            printf '%s\n' "$journal_errors" | head -n 20
        fi
    fi
}

investigate_boot() {
    section "Stage 1: Boot Duration & Critical Chain"
    if command_exists systemd-analyze; then
        systemd-analyze 2>/dev/null || true
        printf '\n'
        systemd-analyze critical-chain 2>/dev/null | head -n 20 || true
    fi

    section "Stage 2: Top 10 Slowest Startup Units"
    if command_exists systemd-analyze; then
        systemd-analyze blame 2>/dev/null | head -n 10 || true
    else
        info "systemd-analyze is unavailable."
    fi

    section "Stage 3: Kernel Faults & /var/crash Contents"
    journalctl -k -b -p err --no-pager -n 20 2>/dev/null || true
    ls -lh /var/crash 2>/dev/null || info "/var/crash not present."
}

investigate_network() {
    section "Stage 1: Interfaces & Routing Table"
    if command_exists ip; then
        ip -brief addr 2>/dev/null || true
        printf '\n'
        ip route show 2>/dev/null || true
    else
        info "ip (iproute2) is unavailable."
    fi

    section "Stage 2: DNS Resolver Status"
    if command_exists resolvectl; then
        resolvectl status 2>/dev/null | head -n 25 || true
    else
        cat /etc/resolv.conf 2>/dev/null || true
    fi

    section "Stage 3: Listening Sockets"
    if command_exists ss; then
        ss -tulnp 2>/dev/null | head -n 25 || ss -tuln 2>/dev/null
    else
        info "ss (iproute2) is unavailable."
    fi
}

investigate_resources() {
    section "Stage 1: Memory, Swap & Load Snapshot"
    free -h 2>/dev/null || true
    printf '\n'
    uptime 2>/dev/null || true

    section "Stage 2: Top 10 Memory-Consuming Processes"
    ps -eo pid,ppid,user,%mem,%cpu,rss,comm --sort=-%mem 2>/dev/null | head -n 11

    section "Stage 3: Top 10 CPU-Consuming Processes"
    ps -eo pid,ppid,user,%cpu,%mem,state,comm --sort=-%cpu 2>/dev/null | head -n 11

    section "Stage 4: Defunct (Zombie) Processes & Parents"
    local zombies
    zombies=$(ps -eo pid,ppid,user,state,comm 2>/dev/null | awk '$4 ~ /^Z/ {print $0}')
    if [[ -n "$zombies" ]]; then
        printf '%s\n' "$zombies"
    else
        success "No zombie processes currently active."
    fi
}

investigate_security() {
    section "Stage 1: Privileged Accounts & Sudo Group"
    awk -F: '$3 == 0 {print $0}' /etc/passwd 2>/dev/null
    getent group sudo 2>/dev/null || true

    section "Stage 2: Firewall & Mandatory Access Control"
    grep -E '^(ENABLED|DEFAULT_)' /etc/ufw/ufw.conf /etc/default/ufw 2>/dev/null || true
    cat /sys/kernel/security/lsm 2>/dev/null || true
    printf '\n'

    section "Stage 3: External-Facing Listening Sockets"
    if command_exists ss; then
        ss -tuln 2>/dev/null | grep -Ev '127\.0\.0\.|\[::1\]' || true
    else
        info "ss (iproute2) is unavailable."
    fi
}

# ------------------------------------------------------------
# Entrypoint
# ------------------------------------------------------------

target="${1:-help}"
extra_arg="${2:-}"

case "$target" in
    help|-h|--help)
        show_help
        ;;
    KNOWNSTATE_*)
        banner
        # Propagate catalog lookup failures (missing catalog or unknown ID)
        # instead of silently continuing with a zero exit status.
        if ! investigate_finding_id "$target" "$extra_arg"; then
            exit 1
        fi
        case "$target" in
            KNOWNSTATE_DISK_*|KNOWNSTATE_INODE_*|KNOWNSTATE_LARGE_*|KNOWNSTATE_OLD_DOWNLOADS*|KNOWNSTATE_MOUNTS_*|KNOWNSTATE_RO_MOUNT*|KNOWNSTATE_FSTAB_*|KNOWNSTATE_TREND_DISK*)
                investigate_storage
                ;;
            KNOWNSTATE_SERVICE_*|KNOWNSTATE_JOURNAL_*|KNOWNSTATE_TREND_NEW_FAILURES|KNOWNSTATE_TREND_JOURNAL*)
                investigate_services
                ;;
            KNOWNSTATE_BOOT_*|KNOWNSTATE_KERNEL_*|KNOWNSTATE_CRASH_*)
                investigate_boot
                ;;
            KNOWNSTATE_NET_*)
                investigate_network
                ;;
            KNOWNSTATE_MEMORY_*|KNOWNSTATE_SWAP_*|KNOWNSTATE_CPU_*|KNOWNSTATE_ZOMBIE_*)
                investigate_resources
                ;;
            KNOWNSTATE_SECURITY_*|KNOWNSTATE_FIREWALL_*|KNOWNSTATE_APPARMOR_*|KNOWNSTATE_TMP_*)
                investigate_security
                ;;
        esac
        ;;
    storage)   banner; investigate_storage ;;
    services)  banner; investigate_services ;;
    boot)      banner; investigate_boot ;;
    network)   banner; investigate_network ;;
    resources) banner; investigate_resources ;;
    security)  banner; investigate_security ;;
    *)
        error "Unknown investigation target: $target"
        show_help
        exit 2
        ;;
esac
```

---

## modules/overview/overview.sh

- **Path:** `modules/overview/overview.sh` | **Language:** bash | **Lines:** 269
- **Summary:** Master System Overview Report — Runs all read-only audits and builds a unified findings report

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Master System Overview Report
# File: modules/overview/overview.sh
# Version: 0.9.0
# Runs all read-only audits and builds a unified findings report
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="$KNOWNSTATE_ROOT/config/settings.conf"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

# Sandbox/relocation hook for tests; defaults to the tracked modules tree.
KNOWNSTATE_OVERVIEW_MODULE_ROOT="${KNOWNSTATE_OVERVIEW_MODULE_ROOT:-$KNOWNSTATE_ROOT/modules}"

REPORT_DIR="$KNOWNSTATE_REPORTS_DIR"
mkdir -p "$REPORT_DIR"

# ------------------------------------------------------------
# Compare latest two overview reports
# ------------------------------------------------------------

compare_reports() {
    banner
    section "Overview Report Comparison"

    local -a reports=()
    mapfile -t reports < <(ls -1t "$REPORT_DIR"/overview_*.txt 2>/dev/null)

    if (( ${#reports[@]} < 2 )); then
        warning "At least two overview reports are required for comparison."
        info "Found ${#reports[@]} report(s) in $REPORT_DIR."
        return 1
    fi

    local latest="${reports[0]}"
    local previous="${reports[1]}"

    info "Previous : $(basename "$previous")"
    info "Latest   : $(basename "$latest")"
    printf '\n'

    diff -u "$previous" "$latest" || true
}

# ------------------------------------------------------------
# Run a single module and capture its body cleanly
# ------------------------------------------------------------

run_module_section() {
    local title="$1"
    local script_path="$2"
    local status=0

    printf '\n============================================================\n'
    printf '  MODULE: %s\n' "$title"
    printf '============================================================\n'

    if [[ -f "$script_path" ]]; then
        bash "$script_path" | sed '/^============================================================$/,/^============================================================$/d'
        status=${PIPESTATUS[0]}
        if (( status != 0 )); then
            warning "Audit module exited with status ${status}: ${title}"
            record_finding "WARN" "KNOWNSTATE_OVERVIEW_MODULE_FAILED" \
                "Overview audit module '${title}' exited with status ${status}" \
                "Module: ${script_path} (exit ${status})" ""
        fi
    else
        warning "Module not found: $script_path"
        record_finding "WARN" "KNOWNSTATE_OVERVIEW_MODULE_FAILED" \
            "Overview audit module '${title}' was not found" \
            "Missing module script: ${script_path}" ""
    fi
}

# ------------------------------------------------------------
# Compose the master overview report
# ------------------------------------------------------------

compose_overview_report() {
    local report_file="$1"
    local body_file="$2"
    local overall_status="$3"
    local summary_counts="$4"
    local priority_block="$5"
    local diagnostics_block="$6"

    banner
    printf 'Generated      : %s\n' "$(timestamp)"
    printf 'Hostname       : %s\n' "$(hostname)"
    printf 'Kernel         : %s\n' "$(uname -r)"
    printf 'Overall Status : %s\n' "$overall_status"
    printf 'Summary Counts : %s\n' "$summary_counts"

    if [[ -n "$priority_block" ]]; then
        printf '\n%s\n' "$priority_block"
    fi

    cat "$body_file"

    printf '\n%s\n' "$diagnostics_block"
    printf '\nReport saved to: %s\n' "$report_file"
}

# ------------------------------------------------------------
# Generate master overview report
# ------------------------------------------------------------

generate_overview() {
    local stamp
    stamp=$(date '+%Y%m%d_%H%M%S_%N')
    local report_file="$REPORT_DIR/overview_${stamp}.txt"

    local shared_findings
    shared_findings=$(mktemp "/tmp/knownstate_overview_findings.XXXXXX")
    export KNOWNSTATE_SHARED_FINDINGS_FILE="$shared_findings"

    # Modules must not create their own timestamped reports when they
    # are executed as part of the master overview report.
    export KNOWNSTATE_OVERVIEW_MODE=1

    # Record overview-level failures into the same shared findings file.
    init_findings "overview"

    local body_file
    body_file=$(mktemp "/tmp/knownstate_overview_body.XXXXXX")

    {
        run_module_section "SYSTEM HEALTH" "$KNOWNSTATE_OVERVIEW_MODULE_ROOT/health/health_check.sh"
        run_module_section "BOOT & KERNEL ANALYSIS" "$KNOWNSTATE_OVERVIEW_MODULE_ROOT/boot/boot_audit.sh"
        run_module_section "NETWORK HEALTH" "$KNOWNSTATE_OVERVIEW_MODULE_ROOT/network/network_audit.sh"
        run_module_section "STORAGE AUDIT" "$KNOWNSTATE_OVERVIEW_MODULE_ROOT/storage/storage_audit.sh"
        run_module_section "SECURITY BASELINE" "$KNOWNSTATE_OVERVIEW_MODULE_ROOT/security/security_audit.sh"
        run_module_section "PACKAGE AUDIT" "$KNOWNSTATE_OVERVIEW_MODULE_ROOT/packages/package_audit.sh"
        run_module_section "MAINTENANCE AUDIT" "$KNOWNSTATE_OVERVIEW_MODULE_ROOT/maintenance/maintenance_audit.sh"
        run_module_section "HARDWARE & THERMAL" "$KNOWNSTATE_OVERVIEW_MODULE_ROOT/hardware/hardware_audit.sh"
        printf '\n============================================================\n'
        printf '  MODULE: BASELINE & TREND ANALYSIS\n'
        printf '============================================================\n'
        python3 "$KNOWNSTATE_ROOT/lib/baseline_engine.py" record "$shared_findings"

        printf '\n============================================================\n'
        printf '  MODULE: SOFTWARE & PERSISTENCE DRIFT\n'
        printf '============================================================\n'
        python3 "$KNOWNSTATE_ROOT/lib/drift_engine.py" record "$shared_findings"

        if [[ -f "$KNOWNSTATE_OVERVIEW_MODULE_ROOT/diagnostics/diagnostics.sh" ]]; then
            run_module_section "ENVIRONMENT & DIAGNOSTICS" "$KNOWNSTATE_OVERVIEW_MODULE_ROOT/diagnostics/diagnostics.sh"
        fi
    } > "$body_file"

    local counts_line overall_status c_pass c_info c_notice c_warn c_crit c_act
    counts_line=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-overview counts "$shared_findings" "$KNOWNSTATE_CATALOG_FILE")
    IFS=$'\t' read -r overall_status c_pass c_info c_notice c_warn c_crit c_act <<< "$counts_line"

    local summary_counts
    summary_counts="$c_pass Passed | $c_info Info | $c_notice Notice | $c_warn Warnings | $c_crit Critical | $c_act Actionable"

    local priority_block diagnostics_block
    priority_block=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-overview priority "$shared_findings" "$KNOWNSTATE_CATALOG_FILE")
    diagnostics_block=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-overview diagnostics "$shared_findings" "$KNOWNSTATE_CATALOG_FILE")

    if [[ "$KNOWNSTATE_TERMINAL_DETAIL" == "full" ]]; then
        compose_overview_report "$report_file" "$body_file" "$overall_status" \
            "$summary_counts" "$priority_block" "$diagnostics_block" \
            | tee "$report_file"
    else
        compose_overview_report "$report_file" "$body_file" "$overall_status" \
            "$summary_counts" "$priority_block" "$diagnostics_block" \
            > "$report_file"

        if [[ "$KNOWNSTATE_TERMINAL_DETAIL" != "json" ]]; then
            knownstate_render_digest "$KNOWNSTATE_TERMINAL_DETAIL" \
                "$shared_findings" "$report_file" "KNOWNSTATE OVERVIEW" \
                "knownstate overview --full"
        fi
    fi

    knownstate_notify_report "overview" "$shared_findings" "$report_file"

    # Opt-in Level 1 automation: never modify disk unless explicitly enabled.
    if [[ "${AUTO_CLEAN_EXPIRED_REPORTS:-false}" == "true" ]]; then
        if [[ "$KNOWNSTATE_TERMINAL_DETAIL" == "json" ]]; then
            {
                section "Automatic Level 1 Report Retention Cleanup"
                bash "$KNOWNSTATE_ROOT/modules/maintenance/maintenance_actions.sh" \
                    clean-reports --auto \
                    || warning "Automatic report retention cleanup failed."
            } >> "$report_file"
        else
            section "Automatic Level 1 Report Retention Cleanup"
            if ! bash "$KNOWNSTATE_ROOT/modules/maintenance/maintenance_actions.sh" \
                clean-reports --auto; then
                warning "Automatic report retention cleanup failed."
            fi
        fi
    fi

    # stdout carries exactly one JSON document in json mode.
    if [[ "$KNOWNSTATE_TERMINAL_DETAIL" == "json" ]]; then
        local json_document=""
        json_document=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-json \
            "$shared_findings" "$KNOWNSTATE_CATALOG_FILE" "$report_file" \
            "knownstate overview" --multi-module 2>/dev/null || true)
        if [[ -n "$json_document" ]]; then
            printf '%s\n' "$json_document"
        else
            printf '[FAIL] JSON output unavailable; see %s\n' "$report_file" >&2
        fi
    fi

    rm -f -- "$shared_findings" "$body_file"
    unset KNOWNSTATE_SHARED_FINDINGS_FILE
    log_write "INFO" "Generated overview report: $report_file"

    if [[ "$KNOWNSTATE_TERMINAL_DETAIL" == "json" ]]; then
        knownstate_prune_reports "overview" >&2
    else
        knownstate_prune_reports "overview"
    fi
}

# ------------------------------------------------------------
# Entrypoint
# ------------------------------------------------------------

overview_subcommand=""

for argument in "$@"; do
    case "$argument" in
        --full|--quiet|--json)
            knownstate_resolve_terminal_detail "${argument#--}" || exit 2
            ;;
        --notify)
            KNOWNSTATE_NOTIFY_REQUESTED=1
            ;;
        run|diff)
            overview_subcommand="$argument"
            ;;
        help|-h|--help)
            overview_subcommand="help"
            ;;
        *)
            error "Unknown overview subcommand: $argument"
            info "Usage: knownstate overview [run|diff] [--json|--full|--quiet] [--notify]"
            exit 2
            ;;
    esac
done

case "${overview_subcommand:-run}" in
    run)
        generate_overview
        ;;
    diff)
        compare_reports
        ;;
    help)
        info "Usage: knownstate overview [run|diff] [--json|--full|--quiet] [--notify]"
        ;;
esac
```

---

## modules/resolve/resolve.sh

- **Path:** `modules/resolve/resolve.sh` | **Language:** bash | **Lines:** 333
- **Summary:** Interactive Guided Resolution — Lists active findings and enforces the 4-tier safety model during guided remediation. Never prompts for sudo.

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Interactive Guided Resolution
# File: modules/resolve/resolve.sh
# Version: 0.9.0
# Lists active findings and enforces the 4-tier safety model
# during guided remediation. Never prompts for sudo.
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

show_help() {
    cat <<'HELP'
KNOWNSTATE RESOLVE

Usage:
    knownstate resolve
    knownstate resolve <FINDING_ID> [KEY=VALUE ...]
    knownstate resolve help

Guided, tier-aware resolution for Knownstate findings:

    No arguments   Read the latest overview report and list active
                   NOTICE/WARN/CRITICAL findings with their safety tier
                   and exact resolve command.
    FINDING_ID     Show the title, In Plain English summary, safety
                   level, next steps, and safety details, then follow
                   that level's rules.

Safety levels:
    Level 1  Run the dry-run preview, ask [y/N], run, and verify.
    Level 2  Run the preview, ask [y/N], run, and verify.
    Level 3  Run the read-only preview and print repair + verify commands
             for manual confirmation. Nothing is changed automatically.
    Level 4  Print manual guidance only. Nothing is executed.

Context placeholders:
    Pass KEY=VALUE pairs to substitute placeholders such as UNIT.

Exit codes:
    0  Completed, cancelled, or help shown
    1  Unknown Finding ID or runtime failure
    2  Invalid usage
HELP
}

resolve_tier_label() {
    case "$1" in
        1) printf '[Level 1]' ;;
        2) printf '[Level 2 — preview & confirm]' ;;
        3) printf '[Level 3 — review & manual confirm]' ;;
        4) printf '[Level 4 — manual guidance only]' ;;
        *) printf '[Manual review]' ;;
    esac
}

resolve_usage_error() {
    error "$1"
    info "Usage: knownstate resolve [FINDING_ID [KEY=VALUE ...]]"
    exit 2
}

resolve_run_preview() {
    local dry_run="$1"

    printf '\nDry-run preview:\n'
    if [[ -z "$dry_run" ]]; then
        printf '  (no preview command defined)\n'
        return 0
    fi
    printf '  %s\n' "$dry_run"
    printf -- '--- preview output ---\n'
    bash -c "$dry_run" 2>&1 || true
    printf -- '--- end preview ---\n'
}

resolve_confirm_and_run() {
    local level="$1"
    local command="$2"
    local verify="$3"
    local reply="" action_status=0 verify_status=0

    if [[ ! -t 0 ]]; then
        info "Standard input is not a terminal. No Level ${level} action was run."
        return 0
    fi

    printf '\nRun this Level %s action now? [y/N]: ' "$level"
    IFS= read -r reply || reply=""

    case "$reply" in
        y|Y|yes|YES|Yes)
            ;;
        *)
            info "Cancelled. No changes were made."
            return 0
            ;;
    esac

    if [[ -z "$command" ]]; then
        error "No command is defined for this Level ${level} action."
        return 1
    fi

    printf '\nRunning: %s\n' "$command"
    bash -c "$command" || action_status=$?
    if (( action_status != 0 )); then
        warning "Action command exited with status ${action_status}."
    fi

    if [[ -n "$verify" ]]; then
        printf '\nVerifying: %s\n' "$verify"
        bash -c "$verify" || verify_status=$?
        if (( verify_status == 0 )); then
            success "Verification passed."
        else
            warning "Verification reported exit status ${verify_status}."
        fi
    fi

    if (( action_status != 0 || verify_status != 0 )); then
        return 1
    fi
    success "Level ${level} action completed and verified."
    return 0
}

resolve_list_overview() {
    local report_dir="${KNOWNSTATE_REPORTS_DIR:-$KNOWNSTATE_ROOT/reports}"
    local latest="" output="" status=0

    latest=$(ls -1t "$report_dir"/overview_*.txt 2>/dev/null | head -n 1 || true)
    if [[ -z "$latest" ]]; then
        info "No overview report found in $report_dir."
        info "Quick start: run 'knownstate overview' (read-only), then run 'knownstate resolve' again."
        return 0
    fi

    printf 'Active findings from %s:\n\n' "$latest"
    output=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" resolve-list \
        "$latest" --catalog "$KNOWNSTATE_CATALOG_FILE" 2>&1) || status=$?
    printf '%s\n' "$output"

    if (( status != 0 )); then
        return "$status"
    fi

    printf '\nRun a listed command to resolve one finding (Level 1 and 2 ask before changing anything).\n'
    return 0
}

resolve_maybe_print_context_tip() {
    local text="$1"

    if [[ -n "$text" ]] \
        && printf '%s\n' "$text" |
            sed -E 's/\$\{[^}]*\}//g' |
            grep -Eq '\{[A-Z0-9_]+\}'; then
        printf '\nTip: pass context like UNIT=apport.service or MOUNT=/home to fill in placeholders.\n'
    fi
}

resolve_finding() {
    local finding_id="$1"
    shift
    local -a context_args=("$@")

    local info_output="" info_status=0 key value
    info_output=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" resolve-info \
        "$finding_id" "${context_args[@]}" \
        --catalog "$KNOWNSTATE_CATALOG_FILE" 2>&1) || info_status=$?

    if (( info_status != 0 )); then
        printf '%s\n' "$info_output" >&2
        return "$info_status"
    fi

    local -A info=()
    while IFS=$'\t' read -r key value; do
        if [[ -n "$key" ]]; then
            info["$key"]="$value"
        fi
    done <<< "$info_output"

    local level="${info[level]:-}"
    local severity="${info[severity]:-INFO}"
    local what_it_does="${info[what_it_does]:-}"
    local why_safe="${info[why_safe]:-}"
    local step_count="${info[next_step_count]:-0}"
    local scan_text="" field_name
    for field_name in title plain_english description guidance dry_run command verify what_it_does why_safe; do
        scan_text+="${info[$field_name]:-}"$'\n'
    done

    if [[ ! "$step_count" =~ ^[0-9]+$ ]]; then
        step_count=0
    fi
    local step_index step_key
    for ((step_index=1; step_index<=step_count; step_index++)); do
        step_key="next_step_${step_index}"
        scan_text+="${info[$step_key]:-}"$'\n'
    done

    printf 'KNOWNSTATE RESOLVE\n'
    printf '=================\n\n'
    printf 'Finding          : %s\n' "$finding_id"
    printf 'Title            : %s\n' "${info[title]:-}"
    printf 'In Plain English : %s\n' "${info[plain_english]:-}"
    printf 'Safety Level     : %s\n' "$(resolve_tier_label "$level")"

    if (( step_count > 0 )); then
        printf '\n'
        if [[ "$severity" == "INFO" ]]; then
            printf 'What You Can Do (Optional):\n'
        else
            printf 'How to Fix / Next Steps:\n'
        fi
        for ((step_index=1; step_index<=step_count; step_index++)); do
            step_key="next_step_${step_index}"
            if [[ -n "${info[$step_key]:-}" ]]; then
                printf '  %d. %s\n' "$step_index" "${info[$step_key]}"
            fi
        done
    fi

    if [[ -z "$level" ]]; then
        printf '\nNo automated remediation is defined for this finding.\n'
        printf 'Run: knownstate investigate %s' "$finding_id"
        if (( ${#context_args[@]} > 0 )); then
            printf ' %s' "${context_args[@]}"
        fi
        printf '\n'
        resolve_maybe_print_context_tip "$scan_text"
        return 0
    fi

    case "$level" in
        1|2)
            if [[ -n "$what_it_does" ]]; then
                printf '\nWhat it does : %s\n' "$what_it_does"
            fi
            if [[ -n "$why_safe" ]]; then
                printf "Why it's safe: %s\n" "$why_safe"
            fi
            resolve_run_preview "${info[dry_run]:-}"
            local confirm_status=0
            resolve_confirm_and_run "$level" "${info[command]:-}" "${info[verify]:-}" || confirm_status=$?
            resolve_maybe_print_context_tip "$scan_text"
            return "$confirm_status"
            ;;
        3)
            if [[ -n "$what_it_does" ]]; then
                printf '\nWhat it does : %s\n' "$what_it_does"
            fi
            if [[ -n "$why_safe" ]]; then
                printf "Why it's safe: %s\n" "$why_safe"
            fi
            resolve_run_preview "${info[dry_run]:-}"
            printf '\n[Level 3 — Manual Confirmation Required]\n'
            printf 'This action is not run automatically. Review the preview and run the commands yourself:\n'
            printf '  Repair : %s\n' "${info[command]:-}"
            printf '  Verify : %s\n' "${info[verify]:-}"
            resolve_maybe_print_context_tip "$scan_text"
            return 0
            ;;
        4)
            printf '\n[Level 4 — Manual Intervention Only]\n'
            if [[ -n "$what_it_does" ]]; then
                printf 'What to do   : %s\n' "$what_it_does"
            fi
            if [[ -n "$why_safe" ]]; then
                printf 'Why to be careful: %s\n' "$why_safe"
            fi
            printf 'Guidance : %s\n' "${info[guidance]:-}"
            if [[ -n "${info[verify]:-}" ]]; then
                printf 'Verify   : %s\n' "${info[verify]}"
            fi
            printf 'No command is executed automatically for this finding.\n'
            resolve_maybe_print_context_tip "$scan_text"
            return 0
            ;;
        *)
            error "Unsupported remediation level from catalog: $level"
            return 1
            ;;
    esac
}

if (( $# == 0 )); then
    resolve_list_overview
    exit $?
fi

case "$1" in
    help|-h|--help)
        show_help
        exit 0
        ;;
    -*)
        resolve_usage_error "Unknown resolve option: $1"
        ;;
esac

finding_id="$1"
shift

if [[ -z "$finding_id" ]]; then
    resolve_usage_error "Finding ID cannot be empty."
fi

context_args=()
for arg in "$@"; do
    if [[ "$arg" == -* && "$arg" != *=* ]]; then
        resolve_usage_error "Unknown resolve option: $arg"
    fi
    if [[ ! "$arg" =~ ^[A-Z][A-Z0-9_]*= ]]; then
        resolve_usage_error "Invalid context argument: $arg (expected KEY=VALUE)"
    fi
    context_args+=("$arg")
done

resolve_finding "$finding_id" "${context_args[@]}"
exit $?
```

---

## modules/timers/report_timers.sh

- **Path:** `modules/timers/report_timers.sh` | **Language:** bash | **Lines:** 621
- **Summary:** Scheduled Report Timers — Manage unprivileged systemd user timers that run audit commands with --quiet, so scheduled reports are saved under reports/ in the same format as manual runs.

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Scheduled Report Timers
# File: modules/timers/report_timers.sh
# Version: 0.9.0
# Manage unprivileged systemd user timers that run audit
# commands with --quiet, so scheduled reports are saved under
# reports/ in the same format as manual runs.
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

TIMER_ENGINE="$KNOWNSTATE_ROOT/lib/timer_engine.py"
TIMER_UNIT_DIR="${KNOWNSTATE_TIMER_UNIT_DIR:-$HOME/.config/systemd/user}"
TIMER_REPORTS=(
    overview health boot network storage security
    packages maintenance hardware duplicates
)

# ------------------------------------------------------------
# Help
# ------------------------------------------------------------

show_help() {
    cat <<'HELP'
KNOWNSTATE SCHEDULED REPORT TIMERS

Usage:
    knownstate timer status
    knownstate timer enable <report>
    knownstate timer disable <report>
    knownstate timer interval <report> <interval|default>
    knownstate timer reset <report>
    knownstate timer notify <on|off|status>
    knownstate timer help

Reports:
    overview health boot network storage security
    packages maintenance hardware duplicates

Timers are unprivileged systemd user units in
~/.config/systemd/user/knownstate-report-<report>.{service,timer}.
Scheduled runs execute with --quiet and save their full report
    under reports/ exactly like a manual run.

Notifications:
    `timer notify on|off` saves TIMER_NOTIFY_ENABLED in the
    gitignored config/local.conf (the tracked settings.conf keeps
    its portable default) and writes or removes a systemd drop-in
    for existing timer services, so notifications can be toggled
    without regenerating units.
    Scheduled runs notify only while enabled; a manual run can
    request one notification with --notify.

Intervals:
    hourly, daily, weekly, monthly, or a systemd OnCalendar
    expression (for example "Mon..Fri *-*-* 07:00:00").
    Defaults come from TIMER_INTERVAL_* in config/settings.conf;
    `default` re-renders a timer with its configured default.

Notes:
    Run this as your desktop user, never through sudo/root.
    A user timer runs while your systemd user manager is active.
    `loginctl enable-linger` can keep schedules running while
    logged out (manual step; Knownstate never asks for root).
    Persistent timers may run a catch-up report on first enable.
HELP
}

# ------------------------------------------------------------
# Validation & unit rendering
# ------------------------------------------------------------

usage_error() {
    error "$1"
    info "Usage: knownstate timer (status|enable|disable|interval|reset|notify|help) [report]"
    exit 2
}

# Unit/drop-in writes require a reachable systemd user manager. The probe
# runs before mutation so a broken D-Bus session cannot leave partial units.
require_user_manager() {
    [[ "${KNOWNSTATE_TIMER_DRY_RUN:-0}" == "1" ]] && return 0

    if ! command_exists systemctl; then
        error "systemctl is unavailable; scheduled report timers cannot be managed."
        info "Install systemd, or use KNOWNSTATE_TIMER_DRY_RUN=1 only for sandboxed tests."
        return 1
    fi

    if ! systemctl --user show-environment >/dev/null 2>&1; then
        error "The systemd user manager is unreachable in this session."
        info "Run 'knownstate timer' from a graphical login with a working user D-Bus session."
        info "For headless systems, enable linger after logging in normally."
        return 1
    fi
}

report_is_valid() {
    local report="$1" known

    for known in "${TIMER_REPORTS[@]}"; do
        [[ "$report" == "$known" ]] && return 0
    done

    return 1
}

require_report() {
    local report="$1"

    if ! report_is_valid "$report"; then
        error "Unknown report type: $report"
        info "Valid reports: ${TIMER_REPORTS[*]}"
        exit 2
    fi
}

service_unit_path() {
    printf '%s/knownstate-report-%s.service\n' "$TIMER_UNIT_DIR" "$1"
}

timer_unit_path() {
    printf '%s/knownstate-report-%s.timer\n' "$TIMER_UNIT_DIR" "$1"
}

notify_dropin_dir() {
    printf '%s.d\n' "$(service_unit_path "$1")"
}

notify_dropin_path() {
    printf '%s/notify.conf\n' "$(notify_dropin_dir "$1")"
}

write_notify_dropin() {
    local report="$1" directory

    directory=$(notify_dropin_dir "$report")
    mkdir -p "$directory" || {
        error "Unable to create notification drop-in directory: $directory"
        return 1
    }

    if ! printf '[Service]\nEnvironment=KNOWNSTATE_TIMER_NOTIFY=1\n' \
        > "$directory/notify.conf"; then
        error "Unable to write notification drop-in: $directory/notify.conf"
        return 1
    fi
}

remove_notify_dropin() {
    local report="$1" directory

    directory=$(notify_dropin_dir "$report")
    rm -f -- "$directory/notify.conf"
    rmdir -- "$directory" 2>/dev/null || true
}

notify_dropin_count() {
    local service report count=0

    for service in "$TIMER_UNIT_DIR"/knownstate-report-*.service; do
        [[ -e "$service" ]] || continue
        report=$(basename "$service" .service)
        report=${report#knownstate-report-}
        if [[ -f "$(notify_dropin_path "$report")" ]]; then
            ((count += 1))
        fi
    done

    printf '%s\n' "$count"
}

reconcile_notify_dropins() {
    local enabled="$1" service report changed=0

    for service in "$TIMER_UNIT_DIR"/knownstate-report-*.service; do
        [[ -e "$service" ]] || continue
        report=$(basename "$service" .service)
        report=${report#knownstate-report-}

        if [[ "$enabled" == "true" ]]; then
            write_notify_dropin "$report" || return 1
        else
            remove_notify_dropin "$report"
        fi
        changed=1
    done

    if (( changed == 1 )); then
        run_systemctl daemon-reload
    fi

    return 0
}

configured_interval() {
    local report="$1"
    local key="TIMER_INTERVAL_${report^^}"
    local value=""

    if [[ -v "$key" ]]; then
        value="${!key}"
    fi

    if [[ -z "$value" ]]; then
        if ! value=$(python3 "$TIMER_ENGINE" default-interval "$report"); then
            return 1
        fi
    fi

    printf '%s\n' "$value"
}

oncalendar_value() {
    local value="$1" calendar

    if ! calendar=$(python3 "$TIMER_ENGINE" to-oncalendar "$value" 2>/dev/null); then
        error "Invalid report interval: $value"
        info "Use hourly, daily, weekly, monthly, or a systemd OnCalendar expression."
        return 2
    fi

    printf '%s\n' "$calendar"
}

run_systemctl() {
    if [[ "${KNOWNSTATE_TIMER_DRY_RUN:-0}" == "1" ]]; then
        printf 'systemctl --user %s\n' "$*"
        return 0
    fi

    if ! command_exists systemctl; then
        error "systemctl is unavailable; scheduled report timers cannot be managed."
        exit 1
    fi

    if ! systemctl --user "$@"; then
        error "systemctl --user $* failed."
        exit 1
    fi
}

timer_state_path() {
    printf '%s/.knownstate-report-%s.enabled\n' "$TIMER_UNIT_DIR" "$1"
}

# Sandboxed tests track the enabled state explicitly so disable/enable
# sequences behave like the live user manager without touching it.
mark_timer_enabled() {
    [[ "${KNOWNSTATE_TIMER_DRY_RUN:-0}" == "1" ]] || return 0
    mkdir -p "$TIMER_UNIT_DIR" 2>/dev/null || true
    : > "$(timer_state_path "$1")"
}

mark_timer_disabled() {
    [[ "${KNOWNSTATE_TIMER_DRY_RUN:-0}" == "1" ]] || return 0
    rm -f -- "$(timer_state_path "$1")"
}

timer_is_enabled() {
    local report="$1"

    if [[ ! -f "$(timer_unit_path "$report")" ]]; then
        return 1
    fi

    # Sandboxed tests never consult the live user manager.
    if [[ "${KNOWNSTATE_TIMER_DRY_RUN:-0}" == "1" ]]; then
        [[ -f "$(timer_state_path "$report")" ]]
        return
    fi

    systemctl --user is-enabled "knownstate-report-${report}.timer" >/dev/null 2>&1
}

# Print the timer unit's existing calendar, when it defines one.
existing_oncalendar() {
    local report="$1" target calendar=""

    target=$(timer_unit_path "$report")
    [[ -f "$target" ]] || return 1

    calendar=$(grep -m 1 '^OnCalendar=' "$target" 2>/dev/null | cut -d= -f2-)
    [[ -n "$calendar" ]] || return 1

    printf '%s\n' "$calendar"
}

write_service_unit() {
    local report="$1" target

    target=$(service_unit_path "$report")
    mkdir -p "$TIMER_UNIT_DIR" || {
        error "Unable to create timer unit directory: $TIMER_UNIT_DIR"
        exit 1
    }

    if ! python3 "$TIMER_ENGINE" render-service "$report" "$KNOWNSTATE_ROOT" "$HOME" > "$target"; then
        error "Unable to render $target"
        exit 1
    fi
}

write_timer_unit() {
    local report="$1" interval="$2" calendar target

    if ! calendar=$(oncalendar_value "$interval"); then
        exit 2
    fi

    target=$(timer_unit_path "$report")
    mkdir -p "$TIMER_UNIT_DIR" || {
        error "Unable to create timer unit directory: $TIMER_UNIT_DIR"
        exit 1
    }

    if ! python3 "$TIMER_ENGINE" render-timer "$report" "$calendar" > "$target"; then
        error "Unable to render $target"
        exit 1
    fi
}

# ------------------------------------------------------------
# Actions
# ------------------------------------------------------------

enable_report_timer() {
    local report="$1" interval calendar

    require_user_manager || exit 1

    if timer_is_enabled "$report"; then
        # Keep an already-enabled timer in sync with the current preference.
        if [[ "${TIMER_NOTIFY_ENABLED:-false}" == "true" ]]; then
            if [[ ! -f "$(notify_dropin_path "$report")" ]]; then
                write_notify_dropin "$report" || exit 1
                run_systemctl daemon-reload
            fi
        elif [[ -f "$(notify_dropin_path "$report")" ]]; then
            remove_notify_dropin "$report"
            run_systemctl daemon-reload
        fi
        notice "Timer already enabled: knownstate-report-${report}.timer"
        return 0
    fi

    # Preserve an OnCalendar= already written by `timer interval`; only a
    # new timer unit falls back to the configured settings default.
    if ! calendar=$(existing_oncalendar "$report"); then
        if ! interval=$(configured_interval "$report"); then
            error "Unable to resolve the configured interval for $report"
            exit 1
        fi
        if ! calendar=$(oncalendar_value "$interval"); then
            exit 2
        fi
    fi

    write_service_unit "$report"
    write_timer_unit "$report" "$calendar"

    if [[ "${TIMER_NOTIFY_ENABLED:-false}" == "true" ]]; then
        write_notify_dropin "$report" || exit 1
    else
        remove_notify_dropin "$report"
    fi

    run_systemctl daemon-reload
    run_systemctl enable --now "knownstate-report-${report}.timer"
    mark_timer_enabled "$report"

    success "Enabled scheduled ${report} report (OnCalendar: $calendar)"
}

disable_report_timer() {
    local report="$1"

    if ! timer_is_enabled "$report"; then
        notice "Timer already disabled: knownstate-report-${report}.timer"
        return 0
    fi

    run_systemctl disable --now "knownstate-report-${report}.timer"
    mark_timer_disabled "$report"
    success "Disabled scheduled ${report} report timer"
}

set_report_interval() {
    local report="$1" value="$2" interval calendar

    require_user_manager || exit 1

    if [[ "$value" == "default" ]]; then
        if ! interval=$(configured_interval "$report"); then
            error "Unable to resolve the default interval for $report"
            exit 1
        fi
    else
        interval="$value"
    fi

    if ! calendar=$(oncalendar_value "$interval"); then
        exit 2
    fi

    write_service_unit "$report"
    write_timer_unit "$report" "$calendar"
    run_systemctl daemon-reload

    if timer_is_enabled "$report"; then
        run_systemctl restart "knownstate-report-${report}.timer"
    fi

    success "Updated ${report} timer (OnCalendar: $calendar)"
}

reset_report_timer() {
    local report="$1" target removed=0

    if timer_is_enabled "$report"; then
        run_systemctl disable --now "knownstate-report-${report}.timer"
    fi
    mark_timer_disabled "$report"

    for target in "$(service_unit_path "$report")" "$(timer_unit_path "$report")"; do
        if [[ -f "$target" ]]; then
            rm -f -- "$target"
            removed=1
        fi
    done

    if [[ -f "$(notify_dropin_path "$report")" ]]; then
        remove_notify_dropin "$report"
        removed=1
    else
        remove_notify_dropin "$report"
    fi

    if (( removed == 1 )); then
        run_systemctl daemon-reload
        success "Removed timer units for ${report} reports"
    else
        notice "No timer units to reset for ${report} reports"
    fi
}

notify_status() {
    local enabled="${TIMER_NOTIFY_ENABLED:-false}"
    local count local_config

    count=$(notify_dropin_count)
    local_config="$(dirname -- "$KNOWNSTATE_CONFIG")/local.conf"

    section "KNOWNSTATE SCHEDULED REPORT NOTIFICATIONS"
    info "Setting      : $enabled"
    info "Persisted in : $local_config"
    if command_exists notify-send; then
        info "notify-send  : $(command -v notify-send)"
    else
        info "notify-send  : unavailable"
    fi
    if [[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" || -n "${DISPLAY:-}" || -n "${WAYLAND_DISPLAY:-}" ]]; then
        info "Session      : available"
    else
        info "Session      : unavailable (headless/SSH; notifications are skipped)"
    fi
    info "Timer drop-ins: $count"

    if [[ "$enabled" != "true" ]] && (( count > 0 )); then
        warning "Notification drop-ins remain while the setting is off; run 'knownstate timer notify off'."
    fi
}

notify_timer_toggle() {
    local value="$1" enabled

    case "$value" in
        on)
            enabled="true"
            ;;
        off)
            enabled="false"
            ;;
        status)
            notify_status
            return 0
            ;;
        *)
            usage_error "Usage: knownstate timer notify <on|off|status>"
            ;;
    esac

    require_user_manager || exit 1

    if ! python3 "$TIMER_ENGINE" set-notify \
        --settings "$KNOWNSTATE_CONFIG" "$value" >/dev/null; then
        error "Unable to save TIMER_NOTIFY_ENABLED beside $KNOWNSTATE_CONFIG"
        exit 1
    fi
    TIMER_NOTIFY_ENABLED="$enabled"

    reconcile_notify_dropins "$enabled" || exit 1

    success "Desktop notifications for scheduled reports: $enabled"
}

report_status() {
    local timers="" report state calendar next unit_path

    if command_exists systemctl; then
        timers=$(systemctl --user list-timers --all --no-legend --no-pager 2>/dev/null || true)
    fi

    section "KNOWNSTATE SCHEDULED REPORT TIMERS"
    printf '  %-12s %-9s %-26s %s\n' "Report" "State" "OnCalendar" "Next run"

    for report in "${TIMER_REPORTS[@]}"; do
        unit_path=$(timer_unit_path "$report")

        state="disabled"
        if timer_is_enabled "$report"; then
            state="enabled"
        fi

        calendar=""
        if [[ -f "$unit_path" ]]; then
            calendar=$(grep -m 1 '^OnCalendar=' "$unit_path" 2>/dev/null | cut -d= -f2-)
        fi

        if [[ -z "$calendar" ]]; then
            if ! calendar=$(configured_interval "$report"); then
                error "Unable to resolve the configured interval for $report"
                exit 1
            fi
            if ! calendar=$(oncalendar_value "$calendar"); then
                exit 2
            fi
        fi

        next=$(printf '%s\n' "$timers" |
            awk -v unit="knownstate-report-${report}.timer" \
                'index($0, unit) {print substr($0, 1, 23); exit}')
        next=$(printf '%s' "$next" | sed 's/[[:space:]]*$//')

        printf '  %-12s %-9s %-26s %s\n' \
            "$report" "$state" "$calendar" "${next:--}"
    done

    info "Unit directory: $TIMER_UNIT_DIR"
    info "Use 'knownstate timer enable <report>' to schedule a report."
}

# ------------------------------------------------------------
# Main execution
# ------------------------------------------------------------

if (( $# == 0 )); then
    show_help
    exit 0
fi

action="$1"
shift

if [[ "$action" != "help" && "$action" != "-h" && "$action" != "--help" ]]; then
    if (( EUID == 0 )); then
        error "KNOWNSTATE report timers are unprivileged systemd user units."
        info "Do not run 'knownstate timer' with sudo/root; run it as your desktop user."
        exit 2
    fi
fi

case "$action" in
    status)
        if (( $# > 0 )); then
            usage_error "Unexpected timer status arguments: $*"
        fi
        report_status
        ;;
    enable)
        (( $# == 1 )) || usage_error "Usage: knownstate timer enable <report>"
        require_report "$1"
        enable_report_timer "$1"
        ;;
    disable)
        (( $# == 1 )) || usage_error "Usage: knownstate timer disable <report>"
        require_report "$1"
        disable_report_timer "$1"
        ;;
    interval)
        (( $# == 2 )) || usage_error "Usage: knownstate timer interval <report> <interval|default>"
        require_report "$1"
        set_report_interval "$1" "$2"
        ;;
    reset)
        (( $# == 1 )) || usage_error "Usage: knownstate timer reset <report>"
        require_report "$1"
        reset_report_timer "$1"
        ;;
    notify)
        (( $# == 1 )) || usage_error "Usage: knownstate timer notify <on|off|status>"
        notify_timer_toggle "$1"
        ;;
    help|-h|--help)
        show_help
        ;;
    *)
        usage_error "Unknown timer action: $action"
        ;;
esac
```

---

## modules/tour/tour.sh

- **Path:** `modules/tour/tour.sh` | **Language:** bash | **Lines:** 262
- **Summary:** Read-Only Onboarding Tour — Interactive, strictly read-only onboarding walkthrough. Never modifies system state, never prompts for sudo, and keeps demo report/notification output in a temporary directory.

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Read-Only Onboarding Tour
# File: modules/tour/tour.sh
# Version: 0.9.0
# Interactive, strictly read-only onboarding walkthrough.
# Never modifies system state, never prompts for sudo, and keeps
# demo report/notification output in a temporary directory.
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

TOUR_INTERACTIVE=1
TOUR_SELECTED_STEP=""
TOUR_ARG_COUNT=$#
TOUR_TMP=""
TOUR_NORMAL_REPORTS_DIR="$KNOWNSTATE_REPORTS_DIR"

cleanup_tour() {
    [[ -n "$TOUR_TMP" ]] || return 0
    rm -rf -- "$TOUR_TMP" || true
}
trap cleanup_tour EXIT

show_help() {
    cat <<'HELP'
KNOWNSTATE TOUR

Usage:
    knownstate tour
    knownstate tour --non-interactive
    knownstate tour --step <1|2|3> [--non-interactive]
    knownstate tour help

Interactive, strictly read-only onboarding walkthrough in three steps:
    1  Read-only safety and architecture guarantee
    2  Live read-only demo (knownstate doctor + knownstate health)
    3  How the four core commands chain together

Options:
    --non-interactive   Run all selected steps without waiting on read
    --step <1|2|3>      Run only the selected step
    help, -h, --help    Show this help and exit

The tour never changes system settings, never deletes files, and never
prompts for sudo. Demo reports use a temporary folder that is removed
when the tour ends, so the normal reports/ history is not touched.

Exit codes:
    0  Tour completed (or help shown)
    2  Invalid usage or step number
HELP
}

tour_header() {
    printf '\n============================================================\n'
    printf '  %s\n' "$1"
    printf '============================================================\n\n'
}

tour_is_interactive_terminal() {
    (( TOUR_INTERACTIVE == 1 )) && [[ -t 0 && -t 1 ]]
}

pause_between_steps() {
    tour_is_interactive_terminal || return 0
    printf '\nPress Enter to continue (Ctrl+C to exit the tour)... '
    IFS= read -r _ || true
    printf '\n'
}

step_safety() {
    tour_header "Step 1 — Read-Only Safety & Architecture Guarantee"

    cat <<'STEP'
Knownstate is built to look, not to change.

  * It runs as your regular user. Routine audits never ask for sudo,
    and they never prompt for an administrator password.
  * It reads standard Linux status files and read-only tools such as
    /proc, /sys, df, systemctl status, journalctl, dpkg-query, and apt
    simulation output. It does not edit those files or restart units.
  * Audits do not change settings, install packages, or delete files.
    Any fix lives in a separate, explicit action command that previews
    its impact and asks for confirmation first.
  * Nothing runs in the background unless you later enable an optional
    systemd user timer with: knownstate timer enable <report>
  * This tour keeps its demo output in a temporary folder, so your
    reports/ history stays clean.

Where to inspect the rules yourself:

  * config/diagnostic_catalog.json lists every finding ID, what it means,
    its diagnostics, and its remediation safety level.
  * modules/ contains the audit code. The main loop reads status and
    prints findings; it does not write system configuration.
  * README.md and AGENTS.md describe the full safety model.
STEP
}

step_demo() {
    tour_header "Step 2 — Live Read-Only Demo (doctor + health)"

    if ! TOUR_TMP=$(mktemp -d "${TMPDIR:-/tmp}/knownstate-tour.XXXXXX"); then
        TOUR_TMP=""
        error "Could not create a temporary folder for the live demo."
        return 1
    fi
    if ! mkdir -p "$TOUR_TMP/reports" "$TOUR_TMP/notifications"; then
        error "Could not prepare the temporary demo folders."
        return 1
    fi

    printf 'This step runs two read-only commands on your system:\n'
    printf '  1. knownstate doctor  - checks that the toolkit is ready\n'
    printf '  2. knownstate health  - checks disk, memory, load, units, reboot\n\n'
    printf 'Demo reports are written to a temporary folder and deleted when\n'
    printf 'the tour ends. Normal runs save complete reports under:\n'
    printf '  %s/\n\n' "$TOUR_NORMAL_REPORTS_DIR"

    printf -- '--- Running: knownstate doctor ---\n\n'
    local doctor_status=0
    KNOWNSTATE_REPORTS_DIR="$TOUR_TMP/reports" \
        bash "$KNOWNSTATE_ROOT/knownstate" doctor || doctor_status=$?
    if (( doctor_status != 0 )); then
        printf '\nDoctor reported items that need attention. The read-only demo continues.\n'
    fi

    printf '\n--- Running: knownstate health ---\n\n'
    local health_status=0
    KNOWNSTATE_REPORTS_DIR="$TOUR_TMP/reports" \
        KNOWNSTATE_NOTIFY_STATE_DIR="$TOUR_TMP/notifications" \
        bash "$KNOWNSTATE_ROOT/knownstate" health || health_status=$?
    if (( health_status != 0 )); then
        printf '\nThe health check could not complete on this host. You can run it again later.\n'
    fi

    printf '\nHow to read the labels you will see in reports:\n'
    printf '  [PASS]      This check ran and looks good.\n'
    printf '  [INFO]      Helpful detail; no action is needed.\n'
    printf '  [NOTICE]    Worth knowing; often an optional cleanup.\n'
    printf '  [WARN]      Needs attention soon.\n'
    printf '  [CRITICAL]  Urgent; check it first.\n'
    printf '  →           The next command to run for a finding ID.\n'
}

step_chain() {
    tour_header "Step 3 — How the 4 Core Commands Chain Together"

    cat <<'STEP'
The everyday loop is:

  1. knownstate overview
     Run all read-only checks and print a short summary of the system.

  2. knownstate investigate <ID>
     Copy a finding ID from the summary, such as
     KNOWNSTATE_APT_CACHE_LARGE, to read why it matters and see safe
     diagnostic commands. This step is read-only too.

  3. knownstate overview diff   (or: knownstate trends)
     See what changed since your last saved snapshot, so new problems
     stand out from old ones.

  4. knownstate timer enable overview
     Optionally schedule automatic weekly checks with your own user
     account (no sudo). Scheduled reports can send desktop notifications;
     turn them on with: knownstate timer notify on
     Check or stop schedules with: knownstate timer status
                                  knownstate timer disable overview

Start with `knownstate tour` any time to see this loop again.
STEP
}

run_tour() {
    local -a steps=()
    local step first=1

    banner
    printf '  KNOWNSTATE TOUR - a plain-English, read-only walkthrough\n'
    printf '  This tour never changes system settings and never asks for sudo.\n'
    if (( TOUR_INTERACTIVE == 1 )) && ! tour_is_interactive_terminal; then
        printf '\nNo terminal detected; running the tour without pauses.\n'
    fi

    if [[ -n "$TOUR_SELECTED_STEP" ]]; then
        steps=("$TOUR_SELECTED_STEP")
    else
        steps=(1 2 3)
    fi

    for step in "${steps[@]}"; do
        if (( first == 0 )); then
            pause_between_steps
        fi
        first=0

        case "$step" in
            1) step_safety ;;
            2) step_demo ;;
            3) step_chain ;;
        esac
    done

    printf '\nTour complete. Next stop: knownstate overview\n'
}

tour_usage_error() {
    error "$1"
    info "Usage: knownstate tour [--non-interactive] [--step <1|2|3>] [help]"
    exit 2
}

select_tour_step() {
    local value="$1"

    case "$value" in
        1|2|3) ;;
        *) tour_usage_error "Invalid tour step: ${value:-<empty>} (expected 1, 2, or 3)." ;;
    esac
    if [[ -n "$TOUR_SELECTED_STEP" ]]; then
        tour_usage_error "Only one --step value can be selected."
    fi
    TOUR_SELECTED_STEP="$value"
}

while (( $# > 0 )); do
    case "$1" in
        --non-interactive)
            TOUR_INTERACTIVE=0
            ;;
        --step)
            if (( $# < 2 )); then
                tour_usage_error "Missing value for --step (expected 1, 2, or 3)."
            fi
            select_tour_step "$2"
            shift
            ;;
        help|-h|--help)
            if (( TOUR_ARG_COUNT > 1 )); then
                tour_usage_error "Unexpected tour arguments with help."
            fi
            show_help
            exit 0
            ;;
        *)
            tour_usage_error "Unknown tour argument: $1"
            ;;
    esac
    shift
done

run_tour
exit 0
```

---

## modules/whats_new/whats_new.sh

- **Path:** `modules/whats_new/whats_new.sh` | **Language:** bash | **Lines:** 186
- **Summary:** Release Notes & Opt-In Release Check — Offline release notes by default; --check contacts GitHub once.

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Release Notes & Opt-In Release Check
# File: modules/whats_new/whats_new.sh
# Version: 0.9.0
# Offline release notes by default; --check contacts GitHub once.
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

CHANGELOG_FILE="$KNOWNSTATE_ROOT/CHANGELOG.md"
KNOWNSTATE_VERSION="${KNOWNSTATE_VERSION:-0.9.0}"
WHATS_NEW_DEFAULT_URL="https://api.github.com/repos/JWw0JWw/knownstate/releases/latest"

show_help() {
    cat <<'HELP'
KNOWNSTATE WHAT'S NEW

Usage:
    knownstate whats-new
    knownstate whats-new --all
    knownstate whats-new --check
    knownstate whats-new help

Options:
    (none)            Show the latest release notes from CHANGELOG.md (offline)
    --all             Show the full CHANGELOG.md (offline)
    --check           Ask GitHub once for the latest release (3-second timeout)
    help, -h, --help  Show this help and exit

The default command never uses the network. --check contacts the GitHub
Releases API only when you explicitly ask for it. Offline tests can set
KNOWNSTATE_RELEASE_API_URL or KNOWNSTATE_WHATS_NEW_MOCK_JSON.

Exit codes:
    0  Notes shown, check completed, or help shown
    1  Missing changelog or failed release check
    2  Invalid usage
HELP
}

usage_error() {
    error "$1"
    info "Usage: knownstate whats-new [--all | --check | help]"
    exit 2
}

show_latest() {
    if [[ ! -f "$CHANGELOG_FILE" ]]; then
        error "CHANGELOG.md not found at: $CHANGELOG_FILE"
        return 1
    fi

    awk '
        /^## / { section += 1 }
        section == 1 { lines[++n] = $0 }
        section == 2 {
            while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--
            for (i = 1; i <= n; i++) print lines[i]
            exit
        }
        END {
            if (section == 1) {
                while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--
                for (i = 1; i <= n; i++) print lines[i]
            }
        }
    ' "$CHANGELOG_FILE"

    printf '\nUpdate an existing checkout: cd "%s" && git pull\n' "$KNOWNSTATE_ROOT"
}

show_all() {
    if [[ ! -f "$CHANGELOG_FILE" ]]; then
        error "CHANGELOG.md not found at: $CHANGELOG_FILE"
        return 1
    fi

    cat "$CHANGELOG_FILE"
}

check_release() {
    if ! command_exists python3; then
        error "Python 3 is required for knownstate whats-new --check."
        return 1
    fi

    python3 - "$KNOWNSTATE_VERSION" "$WHATS_NEW_DEFAULT_URL" <<'PY'
import json
import os
import re
import sys
import urllib.error
import urllib.request

local_raw = str(sys.argv[1]).strip()
default_url = sys.argv[2]
local = local_raw[1:] if local_raw[:1] in ("v", "V") else local_raw

mock_path = os.environ.get('KNOWNSTATE_WHATS_NEW_MOCK_JSON', '').strip()
api_url = os.environ.get('KNOWNSTATE_RELEASE_API_URL', '').strip() or default_url

if mock_path:
    try:
        with open(mock_path, "r", encoding="utf-8") as handle:
            payload = json.load(handle)
    except (OSError, ValueError) as exc:
        print(f"[FAIL] Could not read release mock JSON: {exc}", file=sys.stderr)
        sys.exit(1)
else:
    request = urllib.request.Request(
        api_url,
        headers={
            "Accept": "application/vnd.github+json",
            "User-Agent": "knownstate",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=3) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
        print(f"[WARN] Could not check for releases: {exc}", file=sys.stderr)
        sys.exit(1)

if not isinstance(payload, dict):
    print("[WARN] Release check returned an unexpected response.", file=sys.stderr)
    sys.exit(1)

tag = str(payload.get("tag_name") or payload.get("version") or "").strip()
latest = tag[1:] if tag[:1] in ("v", "V") else tag


def version_key(value):
    parts = [int(part) for part in re.findall(r"\d+", value)]
    if not parts:
        return None
    while len(parts) < 3:
        parts.append(0)
    return tuple(parts[:3])


local_key = version_key(local)
latest_key = version_key(latest)
if local_key is None or latest_key is None or not latest:
    print("[WARN] Release check returned no valid version.", file=sys.stderr)
    sys.exit(1)

if latest_key > local_key:
    print(f"[NOTICE] A newer release is available: v{latest} (you have v{local}).")
    release_url = str(payload.get("html_url") or "").strip()
    if release_url:
        print(f"[INFO] Release page: {release_url}")
else:
    print(f"[PASS] Knownstate is up to date (v{local}).")
PY
}

if (( $# > 1 )); then
    usage_error "Too many whats-new arguments."
fi

case "${1:-}" in
    "")
        show_latest
        ;;
    --all)
        show_all
        ;;
    --check)
        check_release
        ;;
    help|-h|--help)
        show_help
        ;;
    *)
        usage_error "Unknown whats-new argument: $1"
        ;;
esac
exit $?
```
