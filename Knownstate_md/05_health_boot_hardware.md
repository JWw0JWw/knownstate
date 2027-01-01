# Knownstate Agent Mirror — Health, Boot, and Hardware Modules

- **Bundle:** `05_health_boot_hardware.md`
- **Knownstate Version:** `0.9.0`
- **Included Files:** 3

## Table of Contents

- [modules/boot/boot_audit.sh](#modulesbootboot_auditsh)
- [modules/hardware/hardware_audit.sh](#moduleshardwarehardware_auditsh)
- [modules/health/health_check.sh](#moduleshealthhealth_checksh)
---

## modules/boot/boot_audit.sh

- **Path:** `modules/boot/boot_audit.sh` | **Language:** bash | **Lines:** 474
- **Summary:** Boot, Kernel & System Failure Audit Module — Read-only analysis of boot timing, categorized kernel faults, categorized boot-journal errors, and crashes.

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Boot, Kernel & System Failure Audit Module
# File: modules/boot/boot_audit.sh
# Version: 0.9.0
# Read-only analysis of boot timing, categorized kernel faults,
# categorized boot-journal errors, and crashes.
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="$KNOWNSTATE_ROOT/config/settings.conf"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

BOOT_WARN_SECONDS="${BOOT_WARN_SECONDS:-60}"
JOURNAL_WARN_DISTINCT_SIGNATURES="${JOURNAL_WARN_DISTINCT_SIGNATURES:-8}"
if ! [[ "$JOURNAL_WARN_DISTINCT_SIGNATURES" =~ ^[0-9]+$ ]]; then
    JOURNAL_WARN_DISTINCT_SIGNATURES=8
fi

# Optional benign-noise filters. Empty values keep the historical behaviour.
IGNORED_BOOT_UNITS="${IGNORED_BOOT_UNITS:-}"
IGNORED_JOURNAL_REGEX="${IGNORED_JOURNAL_REGEX:-}"

# Kernel fault signatures (broad match) and their categories.
KERNEL_FAULT_RE='oom-kill|out of memory|oom_reaper|killed process|segfault|bug:|call trace|hardware error|mce:|machine check|i/o error|ext4-fs error|xfs.*(error|corrupt)|blk_update_request|buffer i/o error|failed to load firmware|acpi.*error|kernel panic|general protection|gpu hang|drm.*error'
KERNEL_MEMORY_RE='oom-kill|out of memory|oom_reaper|killed process'
KERNEL_STORAGE_RE='i/o error|ext4-fs error|xfs.*(error|corrupt)|blk_update_request|buffer i/o error|medium error|nvme.*(error|timeout)|ata[0-9]+.*(error|failed)'
KERNEL_HARDWARE_RE='hardware error|mce:|machine check|acpi.*error|failed to load firmware|thermal.*(critical|throttl)|gpu hang|drm.*error|i915.*(error|failed|timeout)|amdgpu.*(error|failed|timeout)|nvrm.*(error|failed)'

# ------------------------------------------------------------
# Helpers
# ------------------------------------------------------------

select_lines() {
    local lines="$1"
    local regex="$2"

    if [[ -z "$lines" ]]; then
        return 0
    fi

    printf '%s\n' "$lines" | grep -iE "$regex" || true
}

count_lines() {
    local lines="$1"

    if [[ -z "$lines" ]]; then
        printf '0'
        return
    fi

    printf '%s\n' "$lines" | wc -l
}

print_samples() {
    local lines="$1"
    local limit="${2:-5}"

    if [[ -z "$lines" ]]; then
        return 0
    fi

    printf '%s\n' "$lines" | head -n "$limit" | sed 's/^/  /' || true
}

# Split a space-, tab- or comma-separated list into one entry per line.
split_list() {
    printf '%s\n' "$1" | tr ', \t' '\n\n\n' | sed '/^$/d'
}

unit_is_ignored() {
    local unit="$1"

    if [[ -z "$IGNORED_BOOT_UNITS" ]]; then
        return 1
    fi

    split_list "$IGNORED_BOOT_UNITS" | grep -qxF -- "$unit"
}

# Strip configured harmless desktop/Bluetooth noise. An empty filter keeps
# every line, so the historical behaviour is unchanged when unset.
strip_ignored_journal_noise() {
    local lines

    if (( $# > 0 )); then
        lines="$1"
    else
        lines=$(cat)
    fi

    if [[ -z "$lines" ]]; then
        return 0
    fi

    if [[ -z "$IGNORED_JOURNAL_REGEX" ]]; then
        printf '%s\n' "$lines"
        return 0
    fi

    printf '%s\n' "$lines" | grep -viE "$IGNORED_JOURNAL_REGEX" || true
}

journal_signatures() {
    local boot_offset="$1"
    local raw

    raw=$(journalctl -b "$boot_offset" -p 3 -q --no-pager -o cat 2>/dev/null |
        grep -v '^-- ' || true)
    raw=$(strip_ignored_journal_noise "$raw")

    if [[ -z "$raw" ]]; then
        return 0
    fi

    # Force a single collation order: comm -12 warns (and misbehaves) when
    # its inputs are not byte-order sorted.
    printf '%s\n' "$raw" | sed -E 's/[0-9]+/N/g' | LC_ALL=C sort -u || true
}

# ------------------------------------------------------------
# Boot duration & slow startup units
# ------------------------------------------------------------

check_boot_timing() {
    section "System Boot Timing"

    if ! command_exists systemd-analyze; then
        info "systemd-analyze unavailable; skipping boot timing check."
        return
    fi

    local analyze_line
    analyze_line=$(systemd-analyze 2>/dev/null | head -n 1 || true)

    if [[ -z "$analyze_line" ]]; then
        info "Boot timing not yet finished (userspace still initializing)."
        return
    fi

    info "$analyze_line"

    local total_sec
    total_sec=$(python3 - "$analyze_line" <<'PY'
import re, sys
text = sys.argv[1]
m = re.search(r'=\s*(?:(\d+)min\s*)?([\d.]+)s', text)
if m:
    mins = float(m.group(1) or 0)
    secs = float(m.group(2))
    print(f"{mins * 60 + secs:.1f}")
PY
)

    if [[ -n "$total_sec" ]]; then
        if awk -v t="$total_sec" -v w="$BOOT_WARN_SECONDS" 'BEGIN { exit !(t > w) }'; then
            notice "Total boot duration (${total_sec}s) exceeded ${BOOT_WARN_SECONDS}s threshold."
            systemd-analyze blame 2>/dev/null | head -n 5 | sed 's/^/  /' || true
            record_finding "NOTICE" "KNOWNSTATE_BOOT_TIME_SLOW" \
                "Total system boot duration (${total_sec}s) exceeded ${BOOT_WARN_SECONDS}s" \
                "$analyze_line" ""
        else
            success "Total boot duration (${total_sec}s) is within ${BOOT_WARN_SECONDS}s threshold."
            record_finding "PASS" "KNOWNSTATE_BOOT_TIME_OK" \
                "System boot duration (${total_sec}s) is within expected threshold" "" ""
        fi
    fi
}

# ------------------------------------------------------------
# Kernel fault, OOM, storage & hardware error categorization
# ------------------------------------------------------------

check_kernel_health() {
    section "Kernel Ring Buffer & Fault Categorization"

    if ! command_exists journalctl; then
        info "journalctl unavailable; skipping kernel log check."
        return
    fi

    local kernel_all
    kernel_all=$(journalctl -k -b --no-pager -q 2>/dev/null |
        grep -iE "$KERNEL_FAULT_RE" || true)

    local mem_lines storage_lines hardware_lines other_lines
    mem_lines=$(select_lines "$kernel_all" "$KERNEL_MEMORY_RE")
    storage_lines=$(select_lines "$kernel_all" "$KERNEL_STORAGE_RE")
    hardware_lines=$(select_lines "$kernel_all" "$KERNEL_HARDWARE_RE")
    other_lines=$(printf '%s\n' "$kernel_all" |
        grep -viE "$KERNEL_MEMORY_RE|$KERNEL_STORAGE_RE|$KERNEL_HARDWARE_RE" || true)

    local category_count=0

    if [[ -n "$mem_lines" ]]; then
        local mem_count
        mem_count=$(count_lines "$mem_lines")
        warning "Kernel memory-pressure / OOM events: ${mem_count}"
        print_samples "$mem_lines"
        record_finding "WARN" "KNOWNSTATE_KERNEL_MEMORY_PRESSURE" \
            "Kernel logged ${mem_count} OOM or memory-pressure line(s) during this boot" \
            "journalctl -k -b matched ${mem_count} memory-pressure line(s)" ""
        ((category_count += 1))
    fi

    if [[ -n "$storage_lines" ]]; then
        local storage_count storage_severity="WARN"
        storage_count=$(count_lines "$storage_lines")
        if printf '%s\n' "$storage_lines" |
            grep -qiE 'ext4-fs error|xfs.*corrupt|filesystem.*corrupt'
        then
            storage_severity="CRITICAL"
        fi
        warning "Kernel storage / filesystem errors: ${storage_count}"
        print_samples "$storage_lines"
        record_finding "$storage_severity" "KNOWNSTATE_KERNEL_STORAGE_ERRORS" \
            "Kernel logged ${storage_count} storage or filesystem error line(s)" \
            "journalctl -k -b matched ${storage_count} storage line(s)" ""
        ((category_count += 1))
    fi

    if [[ -n "$hardware_lines" ]]; then
        local hardware_count
        hardware_count=$(count_lines "$hardware_lines")
        warning "Kernel hardware / firmware / driver errors: ${hardware_count}"
        print_samples "$hardware_lines"
        record_finding "WARN" "KNOWNSTATE_KERNEL_HARDWARE_ERRORS" \
            "Kernel logged ${hardware_count} hardware, firmware, or driver error line(s)" \
            "journalctl -k -b matched ${hardware_count} hardware/driver line(s)" ""
        ((category_count += 1))
    fi

    if [[ -n "$other_lines" ]]; then
        local other_count
        other_count=$(count_lines "$other_lines")
        warning "Other kernel fault signatures (oops/panic/segfault): ${other_count}"
        print_samples "$other_lines"
        record_finding "WARN" "KNOWNSTATE_KERNEL_ERRORS" \
            "Kernel logged ${other_count} uncategorized fault line(s)" \
            "journalctl -k -b matched ${other_count} other fault line(s)" ""
        ((category_count += 1))
    fi

    if (( category_count == 0 )); then
        success "No kernel oops, OOM, storage, or hardware error signatures in current boot."
        record_finding "PASS" "KNOWNSTATE_KERNEL_HEALTH_OK" \
            "No kernel oops, panic, or OOM events detected in current boot" "" ""
    fi
}

# ------------------------------------------------------------
# Categorized boot-journal error analysis
# ------------------------------------------------------------

check_boot_journal() {
    section "Boot Journal Error Categories"

    if ! command_exists journalctl; then
        info "journalctl unavailable; skipping boot journal check."
        return
    fi

    local journal_all nonkernel
    # journalctl emits "-- No entries --" (and similar hints) on empty
    # selections; never count those as errors.
    journal_all=$(journalctl -p 3 -b --no-pager -q 2>/dev/null |
        grep -v '^-- ' || true)

    # Kernel messages are classified by check_kernel_health().
    nonkernel=$(printf '%s\n' "$journal_all" | grep -v ' kernel: ' || true)

    local mount_lines unit_lines generic_lines
    mount_lines=$(select_lines "$nonkernel" \
        'failed to mount|mounting .* failed|dependency failed for .*\.mount|fstab|emergency mode|dracut.*(error|failed)|fsck.*(error|failed)')
    unit_lines=$(printf '%s\n' "$nonkernel" |
        grep -iE 'failed to start|start request repeated too quickly|entered failed state|dependency failed for' |
        grep -viE '\.mount' || true)
    generic_lines=$(printf '%s\n' "$nonkernel" |
        grep -viE 'failed to mount|mounting .* failed|dependency failed for|fstab|emergency mode|dracut.*(error|failed)|fsck.*(error|failed)|failed to start|start request repeated too quickly|entered failed state' || true)
    generic_lines=$(strip_ignored_journal_noise "$generic_lines")

    local category_count=0

    if [[ -n "$mount_lines" ]]; then
        local mount_count
        mount_count=$(count_lines "$mount_lines")
        warning "Boot-time mount / filesystem-check errors: ${mount_count}"
        print_samples "$mount_lines"
        record_finding "WARN" "KNOWNSTATE_BOOT_MOUNT_ERRORS" \
            "Boot journal logged ${mount_count} mount or filesystem-check error line(s)" \
            "journalctl -p 3 -b matched ${mount_count} mount line(s)" ""
        ((category_count += 1))
    fi

    if [[ -n "$unit_lines" ]]; then
        local -a failed_units=()
        local -a mentioned_units=()
        local -a transient_units=()
        local -a ignored_units=()

        mapfile -t failed_units < <(
            systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}'
        )
        mapfile -t mentioned_units < <(
            printf '%s\n' "$unit_lines" |
                grep -oE '[A-Za-z0-9_.@-]+\.(service|socket|timer|target|path|mount)' |
                sort -u || true
        )

        local unit
        for unit in "${mentioned_units[@]}"; do
            if printf '%s\n' "${failed_units[@]}" | grep -qxF "$unit"; then
                continue
            fi

            if unit_is_ignored "$unit"; then
                ignored_units+=("$unit")
            else
                transient_units+=("$unit")
            fi
        done

        if (( ${#ignored_units[@]} > 0 )); then
            info "Ignoring configured transient boot unit(s): ${ignored_units[*]}"
        fi

        if (( ${#transient_units[@]} > 0 )); then
            warning "Boot-time unit start failures not currently failed: ${#transient_units[@]}"
            printf '  %s\n' "${transient_units[@]}"
            record_finding "WARN" "KNOWNSTATE_BOOT_UNIT_FAILURES" \
                "Systemd units failed to start during boot: ${transient_units[*]}" \
                "journalctl -p 3 -b recorded start failures for ${transient_units[*]}" ""
            ((category_count += 1))
        elif (( ${#mentioned_units[@]} > 0 )); then
            info "Boot-time unit failures (${mentioned_units[*]}) are already reported by the failed-unit check or ignored via IGNORED_BOOT_UNITS; not duplicating."
        else
            local unit_count
            unit_count=$(count_lines "$unit_lines")
            warning "Boot journal contains ${unit_count} unit start/dependency failure line(s)."
            print_samples "$unit_lines"
            record_finding "WARN" "KNOWNSTATE_BOOT_UNIT_FAILURES" \
                "Boot journal logged ${unit_count} unit start or dependency failure line(s)" \
                "journalctl -p 3 -b matched ${unit_count} unit-failure line(s)" ""
            ((category_count += 1))
        fi
    fi

    if [[ -n "$generic_lines" ]]; then
        local generic_count generic_distinct generic_severity="NOTICE"
        generic_count=$(count_lines "$generic_lines")
        generic_distinct=$(printf '%s\n' "$generic_lines" |
            sed -E 's/[0-9]+/N/g' | sort -u | wc -l)

        # A few repeated benign messages are informational; WARN is reserved
        # for a broad set of distinct error signatures.
        if (( generic_distinct >= JOURNAL_WARN_DISTINCT_SIGNATURES )); then
            generic_severity="WARN"
        fi

        if [[ "$generic_severity" == "WARN" ]]; then
            warning "Other error-priority journal entries: ${generic_count} line(s), ${generic_distinct} distinct signature(s) (threshold ${JOURNAL_WARN_DISTINCT_SIGNATURES})"
        else
            notice "Other error-priority journal entries: ${generic_count} line(s), ${generic_distinct} distinct signature(s) (below WARN threshold ${JOURNAL_WARN_DISTINCT_SIGNATURES})"
        fi
        printf '%s\n' "$generic_lines" |
            sed -E 's/^[A-Z][a-z]{2} [ 0-9]{2} [0-9:]+ [^ ]+ [^:]*: //' |
            sed -E 's/[0-9]+/N/g' |
            sort | uniq -c | sort -rn | head -n 3 |
            sed 's/^/  /' || true
        record_finding "$generic_severity" "KNOWNSTATE_JOURNAL_ERRORS" \
            "Boot journal has ${generic_count} uncategorized error-priority line(s) across ${generic_distinct} signature(s)" \
            "journalctl -p 3 -b after category filtering" ""
        ((category_count += 1))
    fi

    # Recurrence across boots: normalized messages present in both the
    # current and the previous boot. Informational (NOTICE), not duplicated
    # into the categories above.
    if journalctl -b -1 -q --no-pager -o cat >/dev/null 2>&1; then
        local current_sigs previous_sigs recurring recurring_count
        current_sigs=$(journal_signatures 0)
        previous_sigs=$(journal_signatures -1)

        if [[ -n "$current_sigs" && -n "$previous_sigs" ]]; then
            recurring=$(comm -12 \
                <(printf '%s\n' "$current_sigs") \
                <(printf '%s\n' "$previous_sigs") |
                grep -v '^$' || true)
            recurring_count=$(count_lines "$recurring")

            if (( recurring_count > 0 )); then
                notice "${recurring_count} error signature(s) recurred from the previous boot:"
                printf '%s\n' "$recurring" | head -n 3 | cut -c1-120 | sed 's/^/  /' || true
                record_finding "NOTICE" "KNOWNSTATE_JOURNAL_RECURRING_ERRORS" \
                    "${recurring_count} error signature(s) recurred from the previous boot" \
                    "journalctl -b -1 -p 3 comparison matched ${recurring_count} signature(s)" ""
            fi
        fi
    fi

    if (( category_count == 0 )); then
        success "No categorized error-priority journal entries in current boot."
        record_finding "PASS" "KNOWNSTATE_JOURNAL_ERRORS_NONE" \
            "No categorized error-priority journal entries in current boot" "" ""
    fi
}

# ------------------------------------------------------------
# Crash dump artifacts in /var/crash
# ------------------------------------------------------------

check_crash_dumps() {
    section "System & Application Crash Artifacts (/var/crash)"

    if [[ ! -d /var/crash ]]; then
        success "/var/crash directory does not exist (0 crash reports)."
        record_finding "PASS" "KNOWNSTATE_CRASH_DUMPS_NONE" \
            "No crash reports found in /var/crash" "" ""
        return
    fi

    local -a crashes=()
    mapfile -t crashes < <(find /var/crash -maxdepth 1 -type f 2>/dev/null | sort)

    if (( ${#crashes[@]} == 0 )); then
        success "No crash report files found in /var/crash."
        record_finding "PASS" "KNOWNSTATE_CRASH_DUMPS_NONE" \
            "No crash reports found in /var/crash" "" ""
    else
        notice "Found ${#crashes[@]} crash artifact(s) in /var/crash:"
        local c
        for c in "${crashes[@]}"; do
            printf '  %s\n' "$(basename "$c")"
        done
        record_finding "NOTICE" "KNOWNSTATE_CRASH_DUMPS_FOUND" \
            "Found ${#crashes[@]} crash report file(s) in /var/crash" \
            "Files: $(basename -a "${crashes[@]}" | tr '\n' ' ')" ""
    fi
}

# ------------------------------------------------------------
# Main execution
# ------------------------------------------------------------

# Tests source this module to exercise helpers without a full audit run.
if [[ -n "${KNOWNSTATE_BOOT_AUDIT_NO_AUTORUN:-}" ]]; then
    return 0 2>/dev/null || exit 0
fi

knownstate_parse_report_args "boot" \
    "knownstate boot [--json|--full|--quiet] [--notify]" "" "$@"

# Start findings only after flags validate so invalid usage leaks nothing.
init_findings "boot"

run_boot_audit() {
    banner
    check_boot_timing
    check_kernel_health
    check_boot_journal
    check_crash_dumps
}

knownstate_finish_report_module "boot" "KNOWNSTATE BOOT & KERNEL AUDIT" \
    run_boot_audit "knownstate boot --full"
```

---

## modules/hardware/hardware_audit.sh

- **Path:** `modules/hardware/hardware_audit.sh` | **Language:** bash | **Lines:** 365
- **Summary:** Hardware Health & Thermal Audit Module — Read-only thermal, throttling, and drive-health checks The only privilege use is a non-interactive `sudo -n` SMART retry, which can never prompt for a password.

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Hardware Health & Thermal Audit Module
# File: modules/hardware/hardware_audit.sh
# Version: 0.9.0
# Read-only thermal, throttling, and drive-health checks
# The only privilege use is a non-interactive `sudo -n` SMART retry,
# which can never prompt for a password.
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="$KNOWNSTATE_ROOT/config/settings.conf"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

TEMP_WARN_C="${TEMP_WARN_C:-80}"
TEMP_CRIT_C="${TEMP_CRIT_C:-95}"

# ------------------------------------------------------------
# Thermal readings (sensors with a sysfs fallback)
# ------------------------------------------------------------

# Take only the value column on each `sensors` line. Dropping the
# parenthesised threshold suffix first keeps an N/A line (spaced or
# not) from being mistaken for a live reading, and the remaining
# match is the only temperature on the line.
thermal_sensor_readings() {
    local sensor_output="$1"

    printf '%s\n' "$sensor_output" | awk '
        {
            # N/A is never a live reading, whatever the threshold suffix.
            if ($0 ~ /[Nn]\/[Aa]/) {
                next
            }

            # Drop a "(high = …, crit = …)" threshold suffix but keep a
            # plain label such as "temp1 (CPU): +63.0°C".
            sub(/\([^)]*=.*/, "")

            if (match($0, /[+-][0-9]+(\.[0-9]+)?°C/)) {
                value = substr($0, RSTART, RLENGTH)
                sub(/°C$/, "", value)
                # Whole degrees keep the integer-threshold comparison exact.
                printf "%d\n", value + 0
            }
        }'
}

# Intel/ACPI thermal zones expose millidegrees Celsius.
thermal_zone_readings() {
    local thermal_root="${1:-/sys/class/thermal}"
    local zone temp_millidegrees

    for zone in "$thermal_root"/thermal_zone*/temp; do
        [[ -r "$zone" ]] || continue
        temp_millidegrees=$(cat "$zone" 2>/dev/null) || continue
        [[ "$temp_millidegrees" =~ ^-?[0-9]+$ ]] || continue
        printf '%s\n' "$(( temp_millidegrees / 1000 ))"
    done
}

# Print live readings from sensors, falling back to the thermal zones.
thermal_readings() {
    local sensor_output=""
    local -a readings=()

    if command_exists sensors; then
        sensor_output=$(sensors 2>/dev/null || true)
    fi

    if [[ -n "$sensor_output" ]]; then
        mapfile -t readings < <(thermal_sensor_readings "$sensor_output")
    fi

    if (( ${#readings[@]} == 0 )); then
        mapfile -t readings < <(thermal_zone_readings)
    fi

    if (( ${#readings[@]} > 0 )); then
        printf '%s\n' "${readings[@]}"
    fi
}

# Print the highest reading from stdin; fail when there is nothing to read.
thermal_peak() {
    local reading peak=""

    while IFS= read -r reading; do
        [[ "$reading" =~ ^-?[0-9]+$ ]] || continue
        if [[ -z "$peak" ]] || (( reading > peak )); then
            peak="$reading"
        fi
    done

    [[ -n "$peak" ]] || return 1
    printf '%s\n' "$peak"
}

# Print severity, finding ID, and report message as tab-separated fields.
thermal_severity() {
    local peak="$1"

    if (( peak >= TEMP_CRIT_C )); then
        printf 'CRITICAL\tKNOWNSTATE_THERMAL_CRITICAL\tPeak temperature is %s°C (critical threshold %s°C)\n' \
            "$peak" "$TEMP_CRIT_C"
    elif (( peak >= TEMP_WARN_C )); then
        printf 'WARN\tKNOWNSTATE_THERMAL_HIGH\tPeak temperature is %s°C (warning threshold %s°C)\n' \
            "$peak" "$TEMP_WARN_C"
    else
        printf 'PASS\tKNOWNSTATE_THERMAL_OK\tPeak temperature %s°C is below %s°C\n' \
            "$peak" "$TEMP_WARN_C"
    fi
}

check_thermal_sensors() {
    section "Thermal Sensors"

    local -a readings=()
    local peak="" severity="" finding_id="" message=""

    mapfile -t readings < <(thermal_readings)

    if (( ${#readings[@]} == 0 )); then
        info "No readable temperature sensors (install lm-sensors for readings)."
        record_finding "INFO" "KNOWNSTATE_THERMAL_UNAVAILABLE" \
            "No readable CPU/package temperature source is available" \
            "Checked sensors output and /sys/class/thermal/thermal_zone*/temp" ""
        return
    fi

    peak=$(printf '%s\n' "${readings[@]}" | thermal_peak) || peak=""

    if [[ -z "$peak" ]]; then
        info "Temperature readings were unparseable."
        record_finding "INFO" "KNOWNSTATE_THERMAL_UNAVAILABLE" \
            "Temperature sensors returned no parseable reading" \
            "Readings: ${readings[*]}" ""
        return
    fi

    info "Peak temperature: ${peak}°C across ${#readings[@]} sensor(s) (warn ${TEMP_WARN_C}°C, crit ${TEMP_CRIT_C}°C)"

    IFS=$'\t' read -r severity finding_id message <<< "$(thermal_severity "$peak")"

    case "$severity" in
        CRITICAL)
            critical "Peak temperature ${peak}°C reaches the ${TEMP_CRIT_C}°C critical threshold."
            ;;
        WARN)
            warning "Peak temperature ${peak}°C reaches the ${TEMP_WARN_C}°C warning threshold."
            ;;
        *)
            success "Peak temperature ${peak}°C is below the ${TEMP_WARN_C}°C warning threshold."
            ;;
    esac

    record_finding "$severity" "$finding_id" "$message" \
        "Readings: ${readings[*]}" ""
}

# ------------------------------------------------------------
# Kernel thermal throttling (current boot)
# ------------------------------------------------------------

thermal_throttle_signatures() {
    grep -Ei 'thermal.*throttl|package temperature above threshold|cpu clock throttled' || true
}

# Ignore an empty log and journalctl's "-- …" hint lines (including
# "-- No entries --"): neither proves the CPU did not throttle.
journal_has_entries() {
    grep -qvE '^(-- |[[:space:]]*$)' <<< "$1"
}

check_thermal_throttling() {
    section "Kernel Thermal Throttling"

    local kernel_log="" journal_status=0
    local -a matches=()

    if command_exists journalctl; then
        kernel_log=$(journalctl -k -b -q --no-pager 2>/dev/null) \
            || journal_status=$?
    else
        journal_status=127
    fi

    if (( journal_status != 0 )) || ! journal_has_entries "$kernel_log"; then
        info "Current-boot kernel log is unavailable; throttling cannot be ruled out."
        record_finding "INFO" "KNOWNSTATE_THERMAL_UNAVAILABLE" \
            "Current-boot kernel log is unavailable for a throttling scan" \
            "journalctl -k -b exit ${journal_status}" ""
        return
    fi

    mapfile -t matches < <(printf '%s\n' "$kernel_log" | thermal_throttle_signatures)

    if (( ${#matches[@]} > 0 )); then
        warning "${#matches[@]} thermal-throttling message(s) in the current boot."
        printf '  %s\n' "${matches[0]}"
        record_finding "WARN" "KNOWNSTATE_THERMAL_THROTTLE" \
            "${#matches[@]} CPU/package thermal-throttling event(s) in the current boot" \
            "${matches[0]}" ""
    else
        success "No CPU/package thermal throttling in the current boot log."
        record_finding "PASS" "KNOWNSTATE_THERMAL_THROTTLE_NONE" \
            "No thermal throttling signatures in the current boot kernel log" "" ""
    fi
}

# ------------------------------------------------------------
# Drive SMART health (non-interactive only)
# ------------------------------------------------------------

# Map `lsblk -dn -o NAME,TYPE` rows to whole physical disks. Pseudo
# disks (zram, nbd, rbd), partitions and the mmcblk boot/RPMB
# partitions are not drives to probe.
disk_device_paths() {
    local name type

    while read -r name type; do
        [[ "$type" == "disk" ]] || continue

        case "$name" in
            sd*|nvme*n*|vd*|hd*|mmcblk[0-9]|mmcblk[0-9][0-9]) ;;
            *) continue ;;
        esac

        printf '/dev/%s\n' "$name"
    done
}

physical_block_devices() {
    local device

    if command_exists lsblk; then
        lsblk -dn -o NAME,TYPE 2>/dev/null | disk_device_paths | sort -u
        return
    fi

    for device in /dev/sd* /dev/nvme*n* /dev/vd* /dev/hd* /dev/mmcblk*; do
        [[ -b "$device" ]] || continue
        # /sys/block only exists for whole disks, never partitions.
        [[ -d "/sys/block/${device##*/}" ]] || continue
        printf '%s\n' "$device"
    done | sort -u
}

# smartctl can exit 0 while printing "Permission denied", so the output is
# authoritative. Only the non-interactive `sudo -n` retry may escalate.
smartctl_health_output() {
    local device="$1"
    local output

    output=$(smartctl -H "$device" 2>&1 || true)

    if [[ "$output" == *"Permission denied"* ]] \
        || [[ "$output" == *"Operation not permitted"* ]]; then
        if command_exists sudo; then
            output=$(sudo -n smartctl -H "$device" 2>&1 || true)
        fi
    fi

    printf '%s\n' "$output"
}

smart_health_state() {
    local output="$1"

    if grep -qiE 'permission denied|operation not permitted|requires root|must be root' \
        <<< "$output"; then
        printf 'unavailable\n'
    elif grep -qiE 'SMART overall-health self-assessment test result: *FAILED|SMART Health Status: *FAIL' \
        <<< "$output"; then
        printf 'fail\n'
    elif grep -qiE 'SMART overall-health self-assessment test result: *PASSED|SMART Health Status: *(OK|GOOD)' \
        <<< "$output"; then
        printf 'ok\n'
    else
        printf 'unavailable\n'
    fi
}

check_drive_smart() {
    section "Drive SMART Health"

    local -a devices=()
    mapfile -t devices < <(physical_block_devices)

    if (( ${#devices[@]} == 0 )); then
        info "No physical block devices detected."
        record_finding "INFO" "KNOWNSTATE_SMART_UNAVAILABLE" \
            "No physical block device is available for a SMART health check" "" ""
        return
    fi

    if ! command_exists smartctl; then
        info "smartmontools is not installed; drive health cannot be checked."
        record_finding "INFO" "KNOWNSTATE_SMART_UNAVAILABLE" \
            "smartmontools is not installed for ${#devices[@]} device(s)" \
            "Devices: ${devices[*]}" ""
        return
    fi

    local device output state

    # One finding per device so an unreadable drive is never hidden
    # behind a passing or failing one.
    for device in "${devices[@]}"; do
        output=$(smartctl_health_output "$device")
        state=$(smart_health_state "$output")

        case "$state" in
            ok)
                info "$device: SMART health PASSED."
                record_finding "PASS" "KNOWNSTATE_SMART_HEALTH_OK" \
                    "$device reports passing SMART health" "" ""
                ;;
            fail)
                critical "$device: SMART health FAILED."
                record_finding "CRITICAL" "KNOWNSTATE_SMART_HEALTH_FAIL" \
                    "$device reports failing SMART health" \
                    "smartctl -H $device" ""
                ;;
            *)
                info "$device: SMART health unavailable without root privileges."
                record_finding "INFO" "KNOWNSTATE_SMART_UNAVAILABLE" \
                    "$device SMART health is unreadable without root or support" "" ""
                ;;
        esac
    done
}

# ------------------------------------------------------------
# Main execution
# ------------------------------------------------------------

# Tests source this module to exercise helpers without a full audit run.
if [[ -n "${KNOWNSTATE_HARDWARE_NO_AUTORUN:-}" ]]; then
    return 0 2>/dev/null || exit 0
fi

knownstate_parse_report_args "hardware" \
    "knownstate hardware [--json|--full|--quiet] [--notify]" "" "$@"

# Start findings only after flags validate so invalid usage leaks nothing.
init_findings "hardware"

run_hardware_audit() {
    banner
    check_thermal_sensors
    check_thermal_throttling
    check_drive_smart
}

knownstate_finish_report_module "hardware" "KNOWNSTATE HARDWARE & THERMAL AUDIT" \
    run_hardware_audit "knownstate hardware --full"
```

---

## modules/health/health_check.sh

- **Path:** `modules/health/health_check.sh` | **Language:** bash | **Lines:** 515
- **Summary:** System Health Audit Module — Read-only system health and baseline diagnostics

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - System Health Audit Module
# File: modules/health/health_check.sh
# Version: 0.9.0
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
```
