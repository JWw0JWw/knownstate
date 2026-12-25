#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - System Health Audit Module
# File: modules/health/health_check.sh
# Version: 0.8.1
# Read-only system health and baseline diagnostics
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

DISK_WARN_PERCENT="${DISK_WARN_PERCENT:-80}"
DISK_CRIT_PERCENT="${DISK_CRIT_PERCENT:-90}"
INODE_WARN_PERCENT="${INODE_WARN_PERCENT:-80}"
INODE_CRIT_PERCENT="${INODE_CRIT_PERCENT:-90}"
MEM_WARN_PERCENT="${MEM_WARN_PERCENT:-85}"
MEM_CRIT_PERCENT="${MEM_CRIT_PERCENT:-95}"
SWAP_WARN_PERCENT="${SWAP_WARN_PERCENT:-50}"
MOUNT_IGNORE_PATTERNS="${MOUNT_IGNORE_PATTERNS:-/snap/*}"
PSI_CPU_WARN_AVG10="${PSI_CPU_WARN_AVG10:-20}"
PSI_CPU_WARN_AVG60="${PSI_CPU_WARN_AVG60:-10}"
PSI_MEMORY_WARN_AVG10="${PSI_MEMORY_WARN_AVG10:-10}"
PSI_MEMORY_WARN_AVG60="${PSI_MEMORY_WARN_AVG60:-5}"
PSI_IO_WARN_AVG10="${PSI_IO_WARN_AVG10:-20}"
PSI_IO_WARN_AVG60="${PSI_IO_WARN_AVG60:-10}"
REBOOT_REQUIRED_FILE="${KNOWNSTATE_REBOOT_REQUIRED_FILE:-/var/run/reboot-required}"
REBOOT_PKGS_FILE="${KNOWNSTATE_REBOOT_PKGS_FILE:-/var/run/reboot-required.pkgs}"

# ------------------------------------------------------------
# System identity & uptime
# ------------------------------------------------------------

check_system_info() {
    section "System Overview"

    info "Hostname : $(hostname)"
    info "Kernel   : $(uname -r)"
    info "Uptime   : $(uptime -p 2>/dev/null || uptime)"
    info "Load Avg : $(cut -d ' ' -f 1-3 /proc/loadavg 2>/dev/null || echo 'unavailable')"
}

# ------------------------------------------------------------
# Local filesystem capacity helpers & all-mount checks
# ------------------------------------------------------------

is_pseudo_fstype() {
    local fstype="$1" source="$2"
    if [[ -z "$fstype" ]]; then
        case "$source" in
            tmpfs|devtmpfs|squashfs|iso9660|overlay|proc|sysfs|none|udev|devpts)
                return 0
                ;;
        esac
        return 1
    fi
    case "$fstype" in
        tmpfs|devtmpfs|squashfs|iso9660|overlay|proc|sysfs|devpts|cgroup|cgroup2|\
        pstore|securityfs|debugfs|tracefs|configfs|fusectl|autofs|mqueue|\
        hugetlbfs|binfmt_misc|efivarfs|rpc_pipefs|nsfs|ramfs|nfs|nfs4|cifs|\
        smb3|smbfs|sshfs|fuse.sshfs|fuse.gvfsd-fuse|fuse.portal)
            return 0
            ;;
    esac
    return 1
}

mount_is_ignored() {
    local mountpoint="$1" pattern
    local -a patterns=()
    read -r -a patterns <<< "${MOUNT_IGNORE_PATTERNS//:/ }"
    for pattern in "${patterns[@]}"; do
        [[ -n "$pattern" ]] || continue
        case "$mountpoint" in
            $pattern) return 0 ;;
        esac
    done
    return 1
}

# Both df modes share the same columns: fs, type, three counters, use%, mount.
collect_capacity_rows() {
    local mode="${1:-disk}" output fs fstype num1 num2 num3 capacity mountpoint

    if [[ "$mode" == "inode" ]]; then
        output=$(df -P -T -i 2>/dev/null) || output=""
    else
        output=$(df -P -T 2>/dev/null) || output=""
    fi
    [[ -n "$output" ]] || return 1

    while read -r fs fstype num1 num2 num3 capacity mountpoint; do
        [[ "$fs" == "Filesystem" || -z "$fs" || -z "$mountpoint" ]] && continue
        capacity="${capacity%\%}"
        [[ "$capacity" =~ ^[0-9]+$ ]] || continue
        printf '%s\t%s\t%s\t%s\n' "$fstype" "$mountpoint" "$capacity" "$fs"
    done <<< "$output"
}

# ------------------------------------------------------------
# Root & all-mount disk space
# ------------------------------------------------------------

check_disk_space() {
    section "Filesystem Capacity"

    local rows="" root_usage="" root_ok=1
    rows=$(collect_capacity_rows disk) || rows=""

    local fstype mountpoint capacity source
    while IFS=$'\t' read -r fstype mountpoint capacity source; do
        if [[ "$mountpoint" == "/" ]]; then
            root_usage="$capacity"
            break
        fi
    done <<< "$rows"

    if [[ -z "$root_usage" || ! "$root_usage" =~ ^[0-9]+$ ]]; then
        error "Unable to determine root filesystem usage."
        record_finding "CRITICAL" "KNOWNSTATE_DISK_SPACE_UNKNOWN" \
            "Unable to determine root filesystem usage" "" ""
        root_ok=0
    else
        info "Root (/) disk usage: ${root_usage}% (Warn: ${DISK_WARN_PERCENT}%, Crit: ${DISK_CRIT_PERCENT}%)"

        if (( root_usage >= DISK_CRIT_PERCENT )); then
            error "Root filesystem usage is critical (${root_usage}%)."
            record_finding "CRITICAL" "KNOWNSTATE_DISK_SPACE_CRITICAL" \
                "Root filesystem usage is ${root_usage}% (threshold ${DISK_CRIT_PERCENT}%)" \
                "df -P -T reported / at ${root_usage}%" ""
            root_ok=0
        elif (( root_usage >= DISK_WARN_PERCENT )); then
            warning "Root filesystem usage is elevated (${root_usage}%)."
            record_finding "WARN" "KNOWNSTATE_DISK_SPACE_HIGH" \
                "Root filesystem usage is ${root_usage}% (threshold ${DISK_WARN_PERCENT}%)" \
                "df -P -T reported / at ${root_usage}%" ""
            root_ok=0
        else
            success "Root filesystem capacity is healthy (${root_usage}% used)."
            record_finding "PASS" "KNOWNSTATE_DISK_SPACE_OK" \
                "Root filesystem usage is ${root_usage}%" "" ""
        fi
    fi

    local checked_mounts=0 mount_issues=0
    while IFS=$'\t' read -r fstype mountpoint capacity source; do
        [[ -z "$mountpoint" || "$mountpoint" == "/" ]] && continue
        if is_pseudo_fstype "$fstype" "$source" || mount_is_ignored "$mountpoint"; then
            continue
        fi
        (( checked_mounts += 1 ))
        info "Filesystem ${mountpoint} disk usage: ${capacity}% (Warn: ${DISK_WARN_PERCENT}%, Crit: ${DISK_CRIT_PERCENT}%)"
        if (( capacity >= DISK_CRIT_PERCENT )); then
            error "Filesystem ${mountpoint} usage is critical (${capacity}%)."
            record_finding "CRITICAL" "KNOWNSTATE_DISK_MOUNT_CRITICAL" \
                "Filesystem ${mountpoint} usage is ${capacity}% (threshold ${DISK_CRIT_PERCENT}%)" \
                "df -P -T reported ${mountpoint} at ${capacity}%" "MOUNT=${mountpoint}"
            mount_issues=1
        elif (( capacity >= DISK_WARN_PERCENT )); then
            warning "Filesystem ${mountpoint} usage is elevated (${capacity}%)."
            record_finding "WARN" "KNOWNSTATE_DISK_MOUNT_WARN" \
                "Filesystem ${mountpoint} usage is ${capacity}% (threshold ${DISK_WARN_PERCENT}%)" \
                "df -P -T reported ${mountpoint} at ${capacity}%" "MOUNT=${mountpoint}"
            mount_issues=1
        fi
    done <<< "$rows"

    if (( root_ok == 1 && mount_issues == 0 )); then
        success "All real local filesystems are within disk capacity thresholds."
        record_finding "PASS" "KNOWNSTATE_DISK_MOUNTS_OK" \
            "All real local filesystems are within disk capacity thresholds" \
            "df -P -T checked $((checked_mounts + 1)) local mount(s)" ""
    fi
}

# ------------------------------------------------------------
# Root & all-mount inode usage
# ------------------------------------------------------------

check_inodes() {
    section "Filesystem Inode Usage"

    local rows="" inode_raw="" root_ok=1
    rows=$(collect_capacity_rows inode) || rows=""

    local fstype mountpoint capacity source
    while IFS=$'\t' read -r fstype mountpoint capacity source; do
        if [[ "$mountpoint" == "/" ]]; then
            inode_raw="$capacity"
            break
        fi
    done <<< "$rows"

    if [[ -z "$inode_raw" || ! "$inode_raw" =~ ^[0-9]+$ ]]; then
        info "Inode percentage unavailable for root filesystem."
        root_ok=0
    else
        info "Root (/) inode usage: ${inode_raw}%"

        if (( inode_raw >= INODE_CRIT_PERCENT )); then
            error "Root inode usage is critical (${inode_raw}%)."
            record_finding "CRITICAL" "KNOWNSTATE_INODE_CRITICAL" \
                "Root inode usage is ${inode_raw}% (threshold ${INODE_CRIT_PERCENT}%)" \
                "df -P -T -i reported / at ${inode_raw}%" ""
            root_ok=0
        elif (( inode_raw >= INODE_WARN_PERCENT )); then
            warning "Root inode usage is elevated (${inode_raw}%)."
            record_finding "WARN" "KNOWNSTATE_INODE_HIGH" \
                "Root inode usage is ${inode_raw}% (threshold ${INODE_WARN_PERCENT}%)" \
                "df -P -T -i reported / at ${inode_raw}%" ""
            root_ok=0
        else
            success "Filesystem inode usage is healthy (${inode_raw}% used)."
            record_finding "PASS" "KNOWNSTATE_INODE_OK" \
                "Root inode usage is ${inode_raw}%" "" ""
        fi
    fi

    local checked_mounts=0 mount_issues=0
    while IFS=$'\t' read -r fstype mountpoint capacity source; do
        [[ -z "$mountpoint" || "$mountpoint" == "/" ]] && continue
        if is_pseudo_fstype "$fstype" "$source" || mount_is_ignored "$mountpoint"; then
            continue
        fi
        (( checked_mounts += 1 ))
        info "Filesystem ${mountpoint} inode usage: ${capacity}% (Warn: ${INODE_WARN_PERCENT}%, Crit: ${INODE_CRIT_PERCENT}%)"
        if (( capacity >= INODE_CRIT_PERCENT )); then
            error "Filesystem ${mountpoint} inode usage is critical (${capacity}%)."
            record_finding "CRITICAL" "KNOWNSTATE_INODE_MOUNT_CRITICAL" \
                "Filesystem ${mountpoint} inode usage is ${capacity}% (threshold ${INODE_CRIT_PERCENT}%)" \
                "df -P -T -i reported ${mountpoint} at ${capacity}%" "MOUNT=${mountpoint}"
            mount_issues=1
        elif (( capacity >= INODE_WARN_PERCENT )); then
            warning "Filesystem ${mountpoint} inode usage is elevated (${capacity}%)."
            record_finding "WARN" "KNOWNSTATE_INODE_MOUNT_WARN" \
                "Filesystem ${mountpoint} inode usage is ${capacity}% (threshold ${INODE_WARN_PERCENT}%)" \
                "df -P -T -i reported ${mountpoint} at ${capacity}%" "MOUNT=${mountpoint}"
            mount_issues=1
        fi
    done <<< "$rows"

    if (( root_ok == 1 && mount_issues == 0 )); then
        success "All real local filesystems are within inode thresholds."
        record_finding "PASS" "KNOWNSTATE_INODE_MOUNTS_OK" \
            "All real local filesystems are within inode thresholds" \
            "df -P -T -i checked $((checked_mounts + 1)) local mount(s)" ""
    fi
}

# ------------------------------------------------------------
# Memory and swap pressure
# ------------------------------------------------------------

check_memory() {
    section "Memory & Swap Pressure"

    local mem_total mem_avail mem_used_pct
    mem_total=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null)
    mem_avail=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null)

    if [[ -n "$mem_total" && -n "$mem_avail" && "$mem_total" -gt 0 ]]; then
        mem_used_pct=$(( (mem_total - mem_avail) * 100 / mem_total ))
        info "Physical RAM used: ${mem_used_pct}% (Warn: ${MEM_WARN_PERCENT}%, Crit: ${MEM_CRIT_PERCENT}%)"

        if (( mem_used_pct >= MEM_CRIT_PERCENT )); then
            error "Physical memory usage is critical (${mem_used_pct}%)."
            record_finding "CRITICAL" "KNOWNSTATE_MEMORY_CRITICAL" \
                "Physical memory usage is ${mem_used_pct}%" \
                "MemAvailable=${mem_avail}kB / MemTotal=${mem_total}kB" ""
        elif (( mem_used_pct >= MEM_WARN_PERCENT )); then
            warning "Physical memory usage is high (${mem_used_pct}%)."
            record_finding "WARN" "KNOWNSTATE_MEMORY_HIGH" \
                "Physical memory usage is ${mem_used_pct}%" \
                "MemAvailable=${mem_avail}kB / MemTotal=${mem_total}kB" ""
        else
            success "Physical memory usage is normal (${mem_used_pct}%)."
            record_finding "PASS" "KNOWNSTATE_MEMORY_OK" \
                "Physical memory usage is ${mem_used_pct}%" "" ""
        fi
    fi

    local swap_total swap_free swap_used_pct
    swap_total=$(awk '/^SwapTotal:/ {print $2}' /proc/meminfo 2>/dev/null)
    swap_free=$(awk '/^SwapFree:/ {print $2}' /proc/meminfo 2>/dev/null)

    if [[ -n "$swap_total" && "$swap_total" -gt 0 && -n "$swap_free" ]]; then
        swap_used_pct=$(( (swap_total - swap_free) * 100 / swap_total ))
        info "Swap space used: ${swap_used_pct}% (Warn: ${SWAP_WARN_PERCENT}%)"

        if (( swap_used_pct >= SWAP_WARN_PERCENT )); then
            warning "Swap utilization is elevated (${swap_used_pct}%)."
            record_finding "WARN" "KNOWNSTATE_SWAP_HIGH" \
                "Swap space utilization is ${swap_used_pct}%" \
                "SwapFree=${swap_free}kB / SwapTotal=${swap_total}kB" ""
        else
            success "Swap utilization is normal (${swap_used_pct}%)."
            record_finding "PASS" "KNOWNSTATE_SWAP_OK" \
                "Swap space utilization is ${swap_used_pct}%" "" ""
        fi
    else
        info "No active swap space configured."
    fi
}

# ------------------------------------------------------------
# Pressure Stall Information (PSI)
# ------------------------------------------------------------

check_psi_pressure() {
    section "Pressure Stall Information (PSI)"

    local psi_dir="${KNOWNSTATE_PROC_PRESSURE_DIR:-/proc/pressure}"
    local -a resources=(cpu memory io)
    local resource file avg10 avg60 warn10 warn60 readable=0 issues=0

    for resource in "${resources[@]}"; do
        file="$psi_dir/$resource"
        [[ -r "$file" ]] || continue
        avg10=$(awk '$1 == "some" { for (i = 1; i <= NF; i++) if ($i ~ /^avg10=/) { sub(/^avg10=/, "", $i); print $i; exit } }' "$file" 2>/dev/null || true)
        avg60=$(awk '$1 == "some" { for (i = 1; i <= NF; i++) if ($i ~ /^avg60=/) { sub(/^avg60=/, "", $i); print $i; exit } }' "$file" 2>/dev/null || true)
        [[ -n "$avg10" && -n "$avg60" ]] || continue
        readable=1

        case "$resource" in
            cpu) warn10="$PSI_CPU_WARN_AVG10"; warn60="$PSI_CPU_WARN_AVG60" ;;
            memory) warn10="$PSI_MEMORY_WARN_AVG10"; warn60="$PSI_MEMORY_WARN_AVG60" ;;
            io) warn10="$PSI_IO_WARN_AVG10"; warn60="$PSI_IO_WARN_AVG60" ;;
            *) warn10=100; warn60=100 ;;
        esac

        info "PSI ${resource}: avg10=${avg10}%, avg60=${avg60}% (Warn: avg10>=${warn10}%, avg60>=${warn60}%)"
        if awk -v a10="$avg10" -v a60="$avg60" -v t10="$warn10" -v t60="$warn60" \
            'BEGIN { exit !((a10 + 0) >= (t10 + 0) || (a60 + 0) >= (t60 + 0)) }'; then
            warning "PSI ${resource} pressure is elevated (avg10=${avg10}%, avg60=${avg60}%)."
            record_finding "WARN" "KNOWNSTATE_PSI_PRESSURE" \
                "PSI ${resource} pressure is elevated (avg10=${avg10}%, avg60=${avg60}%)" \
                "${file}: avg10 threshold ${warn10}%, avg60 threshold ${warn60}%" ""
            issues=1
        fi
    done

    if (( readable == 0 )); then
        info "Pressure Stall Information is unavailable on this kernel."
        record_finding "INFO" "KNOWNSTATE_PSI_UNAVAILABLE" \
            "Pressure Stall Information is unavailable on this kernel" \
            "Checked ${psi_dir}/{cpu,memory,io}" ""
    elif (( issues == 0 )); then
        success "CPU, memory, and I/O pressure are within configured thresholds."
        record_finding "PASS" "KNOWNSTATE_PSI_OK" \
            "CPU, memory, and I/O pressure are within configured thresholds" \
            "Checked ${psi_dir}/{cpu,memory,io}" ""
    fi
}

# ------------------------------------------------------------
# Failed systemd services (system & user)
# ------------------------------------------------------------

check_services() {
    section "Systemd Service Status"

    if ! command_exists systemctl; then
        info "systemctl not available; skipping service check."
        return
    fi

    local -a sys_failed=()
    local -a usr_failed=()

    mapfile -t sys_failed < <(
        systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}'
    )
    mapfile -t usr_failed < <(
        systemctl --user --failed --no-legend --plain 2>/dev/null | awk '{print $1}'
    )

    local total_failed=$(( ${#sys_failed[@]} + ${#usr_failed[@]} ))

    if (( total_failed == 0 )); then
        success "All system and user systemd units are healthy (0 failed)."
        record_finding "PASS" "KNOWNSTATE_SERVICE_OK" \
            "All system and user systemd units are healthy" "" ""
        return
    fi

    warning "Failed systemd units detected: ${total_failed}"
    local unit
    for unit in "${sys_failed[@]}"; do
        [[ -z "$unit" ]] && continue
        warning "  Failed system unit: $unit"
        record_finding "WARN" "KNOWNSTATE_SERVICE_FAILURE" \
            "Systemd unit failed: $unit" \
            "systemctl --failed listed $unit" \
            "UNIT=$unit"
    done

    for unit in "${usr_failed[@]}"; do
        [[ -z "$unit" ]] && continue
        warning "  Failed user unit: $unit"
        record_finding "WARN" "KNOWNSTATE_SERVICE_FAILURE" \
            "User systemd unit failed: $unit" \
            "systemctl --user --failed listed $unit" \
            "UNIT=$unit;SCOPE_FLAG=--user"
    done
}

# ------------------------------------------------------------
# Pending reboot
# ------------------------------------------------------------
# Boot-journal error categorization lives in boot_audit.sh so the
# same journal lines are not reported twice during an overview.

check_reboot_status() {
    section "Reboot Status"

    local reboot_required_file="${KNOWNSTATE_REBOOT_REQUIRED_FILE:-$REBOOT_REQUIRED_FILE}"
    local reboot_pkgs_file="${KNOWNSTATE_REBOOT_PKGS_FILE:-$REBOOT_PKGS_FILE}"
    if [[ -f "$reboot_required_file" ]]; then
        local pkg_list="" message="System reboot required to apply updates"
        local evidence="${reboot_required_file} exists"
        if [[ -r "$reboot_pkgs_file" ]]; then
            pkg_list=$(awk 'NF { gsub(/^[ \t]+|[ \t]+$/, ""); if (!seen[$0]++) { out = out ? out ", " $0 : $0 } } END { print out }' "$reboot_pkgs_file" 2>/dev/null || true)
        fi
        if [[ -n "$pkg_list" ]]; then
            message="${message} (packages: ${pkg_list})"
            evidence="${evidence}; ${reboot_pkgs_file}: ${pkg_list}"
        fi
        notice "${message}."
        record_finding "NOTICE" "KNOWNSTATE_REBOOT_REQUIRED" \
            "$message" "$evidence" ""
    else
        success "No pending system reboot required."
        record_finding "PASS" "KNOWNSTATE_REBOOT_NOT_REQUIRED" \
            "No pending system reboot required" "" ""
    fi
}

# ------------------------------------------------------------
# CPU load & zombie process analysis
# ------------------------------------------------------------

check_resource_pressure() {
    section "Resource Pressure & Process Health"

    local cores load_5m
    cores=$(nproc 2>/dev/null || echo 1)
    load_5m=$(awk '{print $2}' /proc/loadavg 2>/dev/null || echo "0")

    info "Logical CPU cores: ${cores} | 5-min load average: ${load_5m}"

    if awk -v l="$load_5m" -v c="$cores" 'BEGIN { exit !(l > c) }'; then
        warning "5-minute load average (${load_5m}) exceeds logical CPU cores (${cores})."
        ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu 2>/dev/null | head -n 6
        record_finding "WARN" "KNOWNSTATE_CPU_LOAD_HIGH" \
            "5-minute load average (${load_5m}) exceeds logical CPU count (${cores})" \
            "load_5m=${load_5m}, cores=${cores}" ""
    else
        success "CPU load average is within normal core capacity (${load_5m} / ${cores} cores)."
        record_finding "PASS" "KNOWNSTATE_CPU_LOAD_OK" \
            "CPU load average (${load_5m}) is within ${cores}-core capacity" "" ""
    fi

    local zombie_count
    zombie_count=$(ps -eo state= 2>/dev/null | grep -c '^Z' || true)

    if (( zombie_count > 0 )); then
        warning "Detected ${zombie_count} defunct (zombie) process(es)."
        ps -eo pid,ppid,user,state,comm 2>/dev/null | awk '$4 ~ /^Z/ {print "  " $0}'
        record_finding "WARN" "KNOWNSTATE_ZOMBIE_PROCESSES_FOUND" \
            "Detected ${zombie_count} defunct zombie process(es)" \
            "ps reported ${zombie_count} processes in Z state" ""
    else
        success "No defunct zombie processes detected."
        record_finding "PASS" "KNOWNSTATE_ZOMBIE_PROCESSES_NONE" \
            "No defunct zombie processes detected" "" ""
    fi
}

# ------------------------------------------------------------
# Main execution
# ------------------------------------------------------------

run_health_audit() {
    banner
    check_system_info
    check_disk_space
    check_inodes
    check_memory
    check_psi_pressure
    check_resource_pressure
    check_services
    check_reboot_status
}

# Tests source this module to exercise helpers without a full audit run.
if [[ -n "${KNOWNSTATE_HEALTH_NO_AUTORUN:-}" ]]; then
    return 0 2>/dev/null || exit 0
fi

knownstate_parse_report_args "health" \
    "knownstate health [--json|--full|--quiet] [--notify]" "" "$@"

# Start findings only after flags validate so invalid usage leaks nothing.
init_findings "health"

knownstate_finish_report_module "health" "KNOWNSTATE SYSTEM HEALTH AUDIT" \
    run_health_audit "knownstate health --full"
