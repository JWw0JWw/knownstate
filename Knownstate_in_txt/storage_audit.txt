#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Storage Audit Module
# File: modules/storage/storage_audit.sh
# Version: 0.8.1
# Read-only disk usage, large files, and duplicate summary
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

LARGE_FILE_SIZE="${LARGE_FILE_SIZE:-+500M}"
OLD_DOWNLOAD_DAYS="${OLD_DOWNLOAD_DAYS:-180}"
# Additional colon-separated glob patterns excluded from the large-file scan.
LARGE_FILE_EXCLUDE_PATHS="${LARGE_FILE_EXCLUDE_PATHS:-}"

# ------------------------------------------------------------
# Mounted filesystems overview
# ------------------------------------------------------------

check_filesystems() {
    section "Mounted Filesystem Overview"
    df -hT -x tmpfs -x devtmpfs -x squashfs 2>/dev/null || df -h
}

# ------------------------------------------------------------
# Shared $HOME scan
# ------------------------------------------------------------

HOME_SCAN_LOADED=0
HOME_SCAN_DATA=""

# Walk $HOME once into a temporary cache file and reuse the size/mtime/path
# records for top-directory, large-file, and old-Downloads checks.
load_home_scan() {
    if (( HOME_SCAN_LOADED == 1 )); then
        return 0
    fi
    HOME_SCAN_LOADED=1
    HOME_SCAN_DATA=$(mktemp "${TMPDIR:-/tmp}/knownstate_home_scan.XXXXXX" 2>/dev/null) || {
        HOME_SCAN_DATA=""
        return 0
    }
    if [[ ! -d "$HOME" ]]; then
        return 0
    fi
    find "$HOME" -xdev -type f -printf '%s\t%T@\t%p\n' \
        > "$HOME_SCAN_DATA" 2>/dev/null || true
}

cleanup_home_scan() {
    if [[ -n "$HOME_SCAN_DATA" && -f "$HOME_SCAN_DATA" ]]; then
        rm -f -- "$HOME_SCAN_DATA"
    fi
    HOME_SCAN_DATA=""
    HOME_SCAN_LOADED=0
}

# Convert find-style -size values such as +1G or +500M to bytes.
large_file_threshold_bytes() {
    local raw="${1:-+1G}" number unit multiplier
    raw="${raw#[+-]}"
    if [[ ! "$raw" =~ ^([0-9]+)([cwbkKMGTP]?)$ ]]; then
        printf '%s\n' $(( 1024 * 1024 * 1024 ))
        return 0
    fi
    number="${BASH_REMATCH[1]}"
    unit="${BASH_REMATCH[2]}"
    case "$unit" in
        c) multiplier=1 ;;
        w) multiplier=2 ;;
        b|"") multiplier=512 ;;
        k|K) multiplier=1024 ;;
        M) multiplier=$(( 1024 * 1024 )) ;;
        G) multiplier=$(( 1024 * 1024 * 1024 )) ;;
        T) multiplier=$(( 1024 * 1024 * 1024 * 1024 )) ;;
        P) multiplier=$(( 1024 * 1024 * 1024 * 1024 * 1024 )) ;;
    esac
    printf '%s\n' $(( 10#$number * multiplier ))
}

# Built-in $HOME/.cache/* plus the configured LARGE_FILE_EXCLUDE_PATHS.
large_file_exclusions() {
    printf '%s\n' "$HOME/.cache/*"

    if [[ -z "$LARGE_FILE_EXCLUDE_PATHS" ]]; then
        return 0
    fi

    printf '%s\n' "$LARGE_FILE_EXCLUDE_PATHS" | tr ':' '\n' | sed '/^$/d'
}

# ------------------------------------------------------------
# Top space consumers in $HOME
# ------------------------------------------------------------

check_home_top_dirs() {
    section "Top Directories in $HOME"

    load_home_scan
    if [[ -z "$HOME_SCAN_DATA" || ! -s "$HOME_SCAN_DATA" ]]; then
        info "No files found under $HOME."
        return 0
    fi

    local home_prefix="${HOME%/}/"
    awk -F'\t' -v prefix="$home_prefix" -v home="${HOME%/}" '
        function human(bytes) {
            if (bytes >= 1073741824) return sprintf("%.1fG", bytes / 1073741824)
            if (bytes >= 1048576) return sprintf("%.1fM", bytes / 1048576)
            if (bytes >= 1024) return sprintf("%.1fK", bytes / 1024)
            return sprintf("%dB", bytes)
        }
        index($3, prefix) == 1 {
            rest = substr($3, length(prefix) + 1)
            if (rest !~ /\//) next
            split(rest, parts, "/")
            totals[parts[1]] += $1
        }
        END {
            for (name in totals) {
                printf "%s\t%s/%s\n", human(totals[name]), home, name
            }
        }
    ' "$HOME_SCAN_DATA" | sort -hr | head -n 15 || true
}

# ------------------------------------------------------------
# Large files in $HOME
# ------------------------------------------------------------

check_large_files() {
    section "Large Files in $HOME (${LARGE_FILE_SIZE})"

    load_home_scan
    local threshold
    threshold=$(large_file_threshold_bytes "$LARGE_FILE_SIZE")

    local -a exclusions=()
    mapfile -t exclusions < <(large_file_exclusions)

    local -a large_files=()
    local size_bytes file_path pattern excluded
    while IFS=$'\t' read -r size_bytes _ file_path; do
        excluded=0
        for pattern in "${exclusions[@]}"; do
            if [[ -n "$pattern" && "$file_path" == $pattern ]]; then
                excluded=1
                break
            fi
        done
        (( excluded == 1 )) && continue
        large_files+=("${size_bytes}"$'\t'"$file_path")
    done < <(
        awk -F'\t' -v limit="$threshold" \
            '$1 ~ /^[0-9]+$/ && ($1 + 0) > (limit + 0) { print $0 }' \
            "${HOME_SCAN_DATA:-/dev/null}"
    )

    if (( ${#large_files[@]} == 0 )); then
        success "No files larger than ${LARGE_FILE_SIZE} found in $HOME."
        record_finding "PASS" "KNOWNSTATE_LARGE_FILES_NONE" \
            "No files larger than ${LARGE_FILE_SIZE} found in $HOME" "" ""
        return
    fi

    mapfile -t large_files < <(
        printf '%s\n' "${large_files[@]}" | sort -nr -t $'\t' -k1,1 | head -n 20
    )

    notice "Found ${#large_files[@]} file(s) larger than ${LARGE_FILE_SIZE}:"
    local entry size_hr
    for entry in "${large_files[@]}"; do
        size_bytes="${entry%%$'\t'*}"
        file_path="${entry#*$'\t'}"
        size_hr=$(numfmt --to=iec-i --suffix=B "$size_bytes" 2>/dev/null || printf '%s B' "$size_bytes")
        printf '  %-10s  %s\n' "$size_hr" "$file_path"
    done

    record_finding "NOTICE" "KNOWNSTATE_LARGE_FILES_FOUND" \
        "Found ${#large_files[@]} large file(s) exceeding ${LARGE_FILE_SIZE} in $HOME" \
        "Top consumer: ${large_files[0]#*$'\t'}" ""
}

# ------------------------------------------------------------
# Stale files in ~/Downloads
# ------------------------------------------------------------

check_old_downloads() {
    section "Old Files in Downloads (> ${OLD_DOWNLOAD_DAYS} days)"

    local downloads="${HOME%/}/Downloads"
    if [[ ! -d "$downloads" ]]; then
        info "$downloads does not exist."
        return
    fi

    load_home_scan
    local now cutoff_seconds age_seconds mtime file_path
    now=$(date '+%s')
    cutoff_seconds=$(( OLD_DOWNLOAD_DAYS * 86400 ))
    local -a old_entries=()

    while IFS=$'\t' read -r _ mtime file_path; do
        mtime="${mtime%%.*}"
        [[ "$mtime" =~ ^[0-9]+$ ]] || continue
        age_seconds=$(( now - mtime ))
        if (( age_seconds > cutoff_seconds )); then
            old_entries+=("${mtime}"$'\t'"$file_path")
        fi
    done < <(
        awk -F'\t' -v prefix="${downloads}/" \
            'index($3, prefix) == 1 { print $0 }' \
            "${HOME_SCAN_DATA:-/dev/null}"
    )

    local old_count=${#old_entries[@]}
    if (( old_count == 0 )); then
        success "No files older than ${OLD_DOWNLOAD_DAYS} days in Downloads."
        record_finding "PASS" "KNOWNSTATE_OLD_DOWNLOADS_NONE" \
            "No stale files older than ${OLD_DOWNLOAD_DAYS} days in Downloads" "" ""
    else
        notice "Found ${old_count} file(s) in Downloads older than ${OLD_DOWNLOAD_DAYS} days."
        local old_mtime
        while IFS=$'\t' read -r old_mtime file_path; do
            printf '  %s  %s\n' \
                "$(date -d "@${old_mtime}" '+%Y-%m-%d' 2>/dev/null || printf 'unknown')" \
                "$file_path"
        done < <(printf '%s\n' "${old_entries[@]}" | sort -n -t $'\t' -k1,1) |
            head -n 15 || true
        record_finding "NOTICE" "KNOWNSTATE_OLD_DOWNLOADS_FOUND" \
            "Found ${old_count} file(s) in Downloads older than ${OLD_DOWNLOAD_DAYS} days" \
            "Directory: $downloads" ""
    fi
}

# ------------------------------------------------------------
# Latest duplicate scan summary
# ------------------------------------------------------------

check_duplicate_summary() {
    section "Duplicate File Scan Summary"

    local report_dir="${KNOWNSTATE_REPORTS_DIR:-$KNOWNSTATE_ROOT/reports}"
    local latest_dup=""

    if [[ -d "$report_dir" ]]; then
        latest_dup=$(ls -1t "$report_dir"/duplicates_*.csv 2>/dev/null | head -n 1 || true)
    fi

    if [[ -z "$latest_dup" || ! -f "$latest_dup" ]]; then
        info "No duplicate scan report found yet. Run 'knownstate duplicates' to scan."
        record_finding "INFO" "KNOWNSTATE_DUPLICATE_NO_SCAN" \
            "No prior duplicate file scan report exists" "" ""
        return
    fi

    local dup_rows
    dup_rows=$(tail -n +2 "$latest_dup" 2>/dev/null | wc -l)
    info "Latest duplicate report: $(basename "$latest_dup")"

    local tier1=0 tier2=0 tier3=0
    local tier_counts=""

    if command_exists python3; then
        tier_counts=$(python3 - "$latest_dup" 2>/dev/null <<'PY'
import csv
import sys

counts = {1: 0, 2: 0, 3: 0}

with open(sys.argv[1], newline="", encoding="utf-8") as handle:
    reader = csv.DictReader(handle)

    # Older reports predate tier classification.
    if "Tier" not in (reader.fieldnames or []):
        raise SystemExit(2)

    for row in reader:
        try:
            tier = int(row.get("Tier", ""))
        except (TypeError, ValueError):
            continue

        if tier in counts:
            counts[tier] += 1

print(counts[1], counts[2], counts[3])
PY
) || true
        read -r tier1 tier2 tier3 <<< "${tier_counts:-0 0 0}"
    fi

    if (( dup_rows == 0 )); then
        success "Zero duplicate files recorded in latest scan."
        record_finding "PASS" "KNOWNSTATE_DUPLICATE_NONE" \
            "Latest duplicate scan found zero duplicate files" "" ""
    elif [[ -n "$tier_counts" ]]; then
        notice "Latest scan lists ${dup_rows} duplicate file entries (Tier 1: ${tier1}, Tier 2: ${tier2}, Tier 3: ${tier3})."
        record_finding "NOTICE" "KNOWNSTATE_DUPLICATE_FILES" \
            "Latest duplicate scan lists ${dup_rows} duplicate file entries" \
            "Report: $(basename "$latest_dup"); Tier 1: ${tier1}; Tier 2: ${tier2}; Tier 3 (hidden/sensitive): ${tier3}" ""

        if (( tier3 > 0 )); then
            notice "Tier 3 duplicates touch hidden or system paths; review them manually before cleanup."
        fi
    else
        notice "Latest scan lists ${dup_rows} duplicate file entries."
        record_finding "NOTICE" "KNOWNSTATE_DUPLICATE_FILES" \
            "Latest duplicate scan lists ${dup_rows} duplicate file entries" \
            "Report: $(basename "$latest_dup") (pre-tier format; rescan for tiers)" ""
    fi
}

# ------------------------------------------------------------
# Filesystem integrity & mount analysis (read-only)
# ------------------------------------------------------------

# Decode the octal escapes used by fstab(5) for spaces, tabs, newlines,
# and backslashes in mount paths (\040, \011, \012, \134).
decode_fstab_path() {
    printf '%b' "$1"
}

check_mount_integrity() {
    section "Filesystem Mount Integrity"

    local ro_mounts=""
    if command_exists findmnt; then
        ro_mounts=$(findmnt -rn -t ext4,ext3,ext2,xfs,btrfs,vfat,ntfs3 \
            -o SOURCE,TARGET,FSTYPE,OPTIONS 2>/dev/null \
            | awk '$4 ~ /(^|,)ro(,|$)/ {print $0}')
    fi

    local missing_mounts="" mount_target
    if [[ -r /etc/fstab ]] && command_exists findmnt; then
        while read -r fs_spec fs_file fs_vfstype fs_mntops _ _; do
            [[ -z "$fs_spec" || "$fs_spec" == \#* ]] && continue
            [[ "$fs_vfstype" == "swap" || "$fs_file" == "none" ]] && continue
            [[ ",${fs_mntops}," == *",noauto,"* ]] && continue

            mount_target=$(decode_fstab_path "$fs_file")
            if ! findmnt -rn --target "$mount_target" >/dev/null 2>&1; then
                missing_mounts+="${mount_target} (${fs_spec})"$'\n'
            fi
        done < /etc/fstab
    fi

    local mount_issues=0

    if [[ -n "$ro_mounts" ]]; then
        critical "Read-only block filesystem mount(s) detected:"
        printf '  %s\n' "$ro_mounts"
        record_finding "CRITICAL" "KNOWNSTATE_RO_MOUNT_DETECTED" \
            "One or more block filesystems are mounted read-only" \
            "$ro_mounts" ""
        mount_issues=1
    fi

    if [[ -n "$missing_mounts" ]]; then
        warning "Configured /etc/fstab mount(s) are not currently mounted:"
        printf '%s' "$missing_mounts" | sed 's/^/  /'
        record_finding "WARN" "KNOWNSTATE_FSTAB_MISSING_MOUNT" \
            "One or more /etc/fstab entries are not mounted" \
            "$(printf '%s' "$missing_mounts" | tr '\n' '; ')" ""
        mount_issues=1
    fi

    if (( mount_issues == 0 )); then
        success "All /etc/fstab block filesystems are mounted read-write cleanly."
        record_finding "PASS" "KNOWNSTATE_MOUNTS_OK" \
            "All configured filesystems are mounted read-write cleanly" "" ""
    fi
}

# ------------------------------------------------------------
# Main execution
# ------------------------------------------------------------

# Tests source this module to exercise helpers without a full audit run.
if [[ -n "${KNOWNSTATE_STORAGE_AUDIT_NO_AUTORUN:-}" ]]; then
    return 0 2>/dev/null || exit 0
fi

knownstate_parse_report_args "storage" \
    "knownstate storage [--json|--full|--quiet] [--notify]" "" "$@"

# Start findings only after flags validate so invalid usage leaks nothing.
init_findings "storage"

run_storage_audit() {
    banner
    check_filesystems
    check_mount_integrity
    check_home_top_dirs
    check_large_files
    check_old_downloads
    check_duplicate_summary
    cleanup_home_scan
}

knownstate_finish_report_module "storage" "KNOWNSTATE STORAGE AUDIT" \
    run_storage_audit "knownstate storage --full"
