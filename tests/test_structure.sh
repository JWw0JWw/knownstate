#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Structural Test Suite
# File: tests/test_structure.sh
# Version: 0.9.0
# ============================================================

set -o nounset
set -o pipefail

ROOT="$(
    cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd
)"

PASS=0
FAIL=0

# True only when ROOT is itself the work-tree top level. A source extract
# nested inside an unrelated repository answers `--is-inside-work-tree` but is
# not that repository, and its empty `git ls-files` would prune every mirror.
is_work_tree() {
    local toplevel

    toplevel=$(git -C "$ROOT" rev-parse --show-toplevel 2>/dev/null) || return 1
    [[ -n "$toplevel" ]] || return 1
    [[ "$toplevel" == "$(cd -- "$ROOT" && pwd -P)" ]]
}

pass() {
    printf '[PASS] %s\n' "$1"
    ((PASS += 1))
}

fail() {
    printf '[FAIL] %s\n' "$1"
    ((FAIL += 1))
}

check_file() {
    if [[ -f "$1" ]]; then
        pass "File exists: ${1#"$ROOT"/}"
    else
        fail "Missing file: ${1#"$ROOT"/}"
    fi
}

check_executable() {
    if [[ -x "$1" ]]; then
        pass "Executable: ${1#"$ROOT"/}"
    else
        fail "Not executable: ${1#"$ROOT"/}"
    fi
}

check_syntax() {
    if bash -n "$1" 2>/dev/null; then
        pass "Bash syntax: ${1#"$ROOT"/}"
    else
        fail "Bash syntax error: ${1#"$ROOT"/}"
    fi
}

check_py_syntax() {
    if python3 -m py_compile "$1" 2>/dev/null; then
        pass "Python syntax: ${1#"$ROOT"/}"
    else
        fail "Python syntax error: ${1#"$ROOT"/}"
    fi
}

check_command() {
    local command="$1"

    if grep -qE "^[[:space:]]*${command}\\)" "$ROOT/knownstate"; then
        pass "Main command registered: $command"
    else
        fail "Main command missing: $command"
    fi
}

check_action() {
    local action="$1"

    if grep -qE "^[[:space:]]*${action}\\)" \
        "$ROOT/modules/maintenance/maintenance_actions.sh"
    then
        pass "Maintenance action registered: $action"
    else
        fail "Maintenance action missing: $action"
    fi
}

printf '\nKNOWNSTATE STRUCTURAL TESTS v0.9.0\n'
printf '%s\n' "============================================================"

# Required files.
check_file "$ROOT/knownstate"
check_file "$ROOT/lib/common.sh"
check_file "$ROOT/lib/findings_engine.py"
check_file "$ROOT/lib/bundle_engine.py"
check_file "$ROOT/lib/baseline_engine.py"
check_file "$ROOT/lib/drift_engine.py"
check_file "$ROOT/config/settings.conf"
check_file "$ROOT/config/diagnostic_catalog.json"
check_file "$ROOT/modules/health/health_check.sh"
check_file "$ROOT/modules/boot/boot_audit.sh"
check_file "$ROOT/modules/network/network_audit.sh"
check_file "$ROOT/modules/storage/storage_audit.sh"
check_file "$ROOT/modules/storage/duplicate_scan.py"
check_file "$ROOT/modules/diagnostics/diagnostics.sh"
check_file "$ROOT/modules/doctor/doctor.sh"
check_syntax "$ROOT/modules/doctor/doctor.sh"
check_file "$ROOT/modules/tour/tour.sh"
check_executable "$ROOT/modules/tour/tour.sh"
check_syntax "$ROOT/modules/tour/tour.sh"
check_file "$ROOT/CHANGELOG.md"
check_file "$ROOT/modules/whats_new/whats_new.sh"
check_executable "$ROOT/modules/whats_new/whats_new.sh"
check_syntax "$ROOT/modules/whats_new/whats_new.sh"
check_file "$ROOT/modules/packages/package_audit.sh"
check_file "$ROOT/modules/security/security_audit.sh"
check_file "$ROOT/modules/hardware/hardware_audit.sh"
check_file "$ROOT/modules/backup/backup.sh"
check_file "$ROOT/modules/backup/auto_backup.sh"
check_file "$ROOT/modules/maintenance/maintenance_audit.sh"
check_file "$ROOT/modules/maintenance/maintenance_actions.sh"
check_file "$ROOT/modules/investigate/investigate.sh"
check_file "$ROOT/modules/resolve/resolve.sh"
check_executable "$ROOT/modules/resolve/resolve.sh"
check_syntax "$ROOT/modules/resolve/resolve.sh"
check_file "$ROOT/modules/bundle/bundle.sh"
check_executable "$ROOT/modules/bundle/bundle.sh"
check_syntax "$ROOT/modules/bundle/bundle.sh"
check_file "$ROOT/modules/overview/overview.sh"
check_file "$ROOT/modules/selftest/selftest.sh"
check_file "$ROOT/tests/test_structure.sh"
check_file "$ROOT/tests/test_engines.py"

# Executable permissions.
check_executable "$ROOT/knownstate"
check_executable "$ROOT/tests/test_structure.sh"
check_executable "$ROOT/tests/test_engines.py"

# Bash syntax across all scripts.
while IFS= read -r sh_file; do
    check_syntax "$sh_file"
done < <(find "$ROOT" -maxdepth 3 \( -name '*.sh' -o -name 'knownstate' \) -type f | sort)

# Python syntax across all Python modules.
while IFS= read -r py_file; do
    check_py_syntax "$py_file"
done < <(find "$ROOT" -maxdepth 3 -name '*.py' -type f | sort)

# Fast Python engine unit tests (stdlib unittest; finishes in under 2s).
if engine_test_output=$(python3 "$ROOT/tests/test_engines.py" 2>&1); then
    pass "Fast Python engine unit tests pass (tests/test_engines.py)"
else
    fail "Fast Python engine unit tests failed (tests/test_engines.py)"
    printf '%s\n' "$engine_test_output" | tail -n 20
fi

# Main command registration.
for command in test selftest health boot network storage hardware duplicates backup security packages diagnostics maintenance overview trends investigate changes log resolve bundle; do
    check_command "$command"
done

# knownstate test must be a thin alias for selftest.
if awk '/^[[:space:]]*test\)/,/;;/' "$ROOT/knownstate" | grep -q 'modules/selftest/selftest.sh'; then
    pass "knownstate test aliases selftest"
else
    fail "knownstate test does not alias selftest"
fi

# Version output must match the current release.
version_output=$(bash "$ROOT/knownstate" --version 2>/dev/null || true)

if [[ "$version_output" == "Knownstate version 0.9.0" ]]; then
    pass "knownstate --version reports 0.9.0"
else
    fail "knownstate --version does not report 0.9.0"
fi

# Maintenance action registration.
for action in clean-cache autoremove journal-clean temp-clean clean-reports update-index upgrade; do
    check_action "$action"
done

# Unified findings engine investigation rendering.
if python3 "$ROOT/lib/findings_engine.py" render-investigate KNOWNSTATE_APT_CACHE_LARGE >/dev/null 2>&1; then
    pass "Findings engine render-investigate supports catalog lookups"
else
    fail "Findings engine render-investigate catalog lookup"
fi

if python3 "$ROOT/lib/findings_engine.py" render-investigate KNOWNSTATE_NOT_A_REAL_ID >/dev/null 2>&1; then
    fail "Findings engine render-investigate accepts unknown Finding ID"
else
    pass "Findings engine render-investigate rejects unknown Finding ID"
fi

# Diagnostic catalog validation.
if python3 "$ROOT/lib/findings_engine.py" validate-catalog "$ROOT/config/diagnostic_catalog.json" >/dev/null 2>&1; then
    pass "Diagnostic catalog validated"
else
    fail "Diagnostic catalog validation failed"
fi

# Plain-English catalog field rendering and validation.
investigate_plain=$(python3 "$ROOT/lib/findings_engine.py" render-investigate KNOWNSTATE_APT_CACHE_LARGE 2>/dev/null || true)
if printf '%s\n' "$investigate_plain" | awk '
    /^Significance : / { sig = NR }
    /^In Plain English : / { plain = NR }
    END { exit !(sig && plain && plain == sig + 1) }
' && [[ "$investigate_plain" == *"In Plain English : Downloaded package installer files are taking up space in the package cache."* ]]; then
    pass "Findings engine prints In Plain English right after Significance"
else
    fail "Findings engine In Plain English line missing or misplaced"
fi

investigate_plain_unit=$(python3 "$ROOT/lib/findings_engine.py" render-investigate KNOWNSTATE_SERVICE_FAILURE UNIT=demo.service 2>/dev/null || true)
if [[ "$investigate_plain_unit" == *"In Plain English : "*"demo.service"* \
    && "$investigate_plain_unit" != *"{UNIT}"* ]]; then
    pass "Findings engine substitutes {KEY} placeholders in plain_english"
else
    fail "Findings engine plain_english placeholder substitution failed"
fi

investigate_fix=$(python3 "$ROOT/lib/findings_engine.py" render-investigate KNOWNSTATE_APT_CACHE_LARGE 2>/dev/null || true)
if [[ "$investigate_fix" == *"How to Fix / Next Steps:"* \
    && "$investigate_fix" == *"What it does :"* \
    && "$investigate_fix" == *"Why it's safe:"* ]]; then
    pass "Findings engine renders fix playbooks and remediation safety explanations"
else
    fail "Findings engine fix playbook or safety explanation output is missing"
fi

investigate_optional=$(python3 "$ROOT/lib/findings_engine.py" render-investigate KNOWNSTATE_FIRMWARE_BIOS 2>/dev/null || true)
if [[ "$investigate_optional" == *"What You Can Do (Optional):"* ]]; then
    pass "Findings engine uses the optional playbook heading for INFO findings"
else
    fail "Findings engine optional INFO playbook heading missing"
fi

investigate_tip=$(python3 "$ROOT/lib/findings_engine.py" render-investigate KNOWNSTATE_SERVICE_FAILURE 2>/dev/null || true)
if [[ "$investigate_tip" == *"Tip: pass context like UNIT=apport.service or MOUNT=/home"* ]]; then
    pass "Findings engine shows the unresolved placeholder tip"
else
    fail "Findings engine unresolved placeholder tip missing"
fi

plain_catalog_dir=$(mktemp -d "/tmp/knownstate_plain_catalog.XXXXXX")
python3 - "$ROOT/config/diagnostic_catalog.json" "$plain_catalog_dir" <<'PY'
import json, sys
from pathlib import Path

source = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
out = Path(sys.argv[2])
first_id = next(iter(source["findings"]))

def write(name, value):
    data = json.loads(json.dumps(source))
    data["findings"][first_id]["plain_english"] = value
    (out / name).write_text(json.dumps(data), encoding="utf-8")

write("valid.json", "A clear explanation about {UNIT}.")
write("empty.json", "   ")
write("nonstring.json", 42)
write("unknown.json", "A clear explanation about {NOT_ALLOWED}.")
PY

plain_valid_status=0
python3 "$ROOT/lib/findings_engine.py" validate-catalog "$plain_catalog_dir/valid.json" >/dev/null 2>&1 || plain_valid_status=$?
plain_empty_status=0
python3 "$ROOT/lib/findings_engine.py" validate-catalog "$plain_catalog_dir/empty.json" >/dev/null 2>&1 || plain_empty_status=$?
plain_nonstring_status=0
python3 "$ROOT/lib/findings_engine.py" validate-catalog "$plain_catalog_dir/nonstring.json" >/dev/null 2>&1 || plain_nonstring_status=$?
plain_unknown_status=0
python3 "$ROOT/lib/findings_engine.py" validate-catalog "$plain_catalog_dir/unknown.json" >/dev/null 2>&1 || plain_unknown_status=$?

if (( plain_valid_status == 0 )); then
    pass "Catalog validation accepts a valid plain_english field with allowed placeholders"
else
    fail "Catalog validation rejected valid plain_english"
fi
if (( plain_empty_status != 0 )); then
    pass "Catalog validation rejects empty plain_english"
else
    fail "Catalog validation accepted empty plain_english"
fi
if (( plain_nonstring_status != 0 )); then
    pass "Catalog validation rejects non-string plain_english"
else
    fail "Catalog validation accepted non-string plain_english"
fi
if (( plain_unknown_status != 0 )); then
    pass "Catalog validation rejects unknown placeholders in plain_english"
else
    fail "Catalog validation accepted an undeclared placeholder in plain_english"
fi

if python3 - "$ROOT/config/diagnostic_catalog.json" <<'PY'
import json, sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
missing = [
    fid
    for fid, entry in data["findings"].items()
    if entry.get("default_severity") != "PASS"
    and not (isinstance(entry.get("plain_english"), str) and entry["plain_english"].strip())
]
raise SystemExit(1 if missing else 0)
PY
then
    pass "Every non-PASS catalog finding includes plain_english"
else
    fail "One or more non-PASS findings lack plain_english"
fi
rm -rf -- "$plain_catalog_dir"

if grep -qF 'In Plain English' "$ROOT/README.md" \
    && grep -qF 'In Plain English' "$ROOT/GETTING_STARTED.md" \
    && grep -qF '"plain_english"' "$ROOT/AGENTS.md"; then
    pass "Docs describe the plain-English investigate explanation"
else
    fail "Docs do not mention the plain_english catalog field or In Plain English output"
fi

if grep -qF 'next_steps' "$ROOT/README.md" \
    && grep -qF 'what_it_does' "$ROOT/README.md" \
    && grep -qF 'why_safe' "$ROOT/README.md" \
    && grep -qF 'next_steps' "$ROOT/GETTING_STARTED.md" \
    && grep -qF 'what_it_does' "$ROOT/AGENTS.md" \
    && grep -qF 'why_safe' "$ROOT/AGENTS.md"; then
    pass "Docs describe fix playbooks and remediation safety explanations"
else
    fail "Docs do not mention next_steps, what_it_does, or why_safe"
fi

# Verify non-destructive help and argument rejection guards.
if bash "$ROOT/modules/maintenance/maintenance_actions.sh" clean-cache --help >/dev/null 2>&1; then
    fail "Extra action arguments rejected safely"
else
    pass "Extra action arguments rejected safely"
fi

if bash "$ROOT/modules/maintenance/maintenance_actions.sh" clean-reports --bogus >/dev/null 2>&1; then
    fail "Unknown clean-reports option rejected"
else
    pass "Unknown clean-reports option rejected"
fi

# Opt-in Level 1 automation must stay disabled by default.
if grep -q '^AUTO_CLEAN_EXPIRED_REPORTS=false$' "$ROOT/config/settings.conf"; then
    pass "AUTO_CLEAN_EXPIRED_REPORTS defaults to false"
else
    fail "AUTO_CLEAN_EXPIRED_REPORTS default is not false"
fi

# Maintenance actions must read tier/verify metadata from the catalog engine.
if python3 "$ROOT/lib/findings_engine.py" get-remediation KNOWNSTATE_EXPIRED_REPORTS >/dev/null 2>&1; then
    pass "Findings engine exposes catalog remediation metadata"
else
    fail "Findings engine get-remediation unavailable"
fi

# Boot audit categorization guards.
if grep -q '^set -o pipefail$' "$ROOT/modules/boot/boot_audit.sh"; then
    pass "Boot audit enables pipefail"
else
    fail "Boot audit does not enable pipefail"
fi

if grep -q "grep -v '\^-- '" "$ROOT/modules/boot/boot_audit.sh"; then
    pass "Boot audit ignores journalctl -- No entries -- hints"
else
    fail "Boot audit does not filter journalctl hint lines"
fi

if grep -q 'KNOWNSTATE_JOURNAL_ERRORS' "$ROOT/modules/health/health_check.sh"; then
    fail "Health module duplicates boot journal categorization"
else
    pass "Health module leaves journal categorization to boot audit"
fi

if grep -q 'DUPLICATE_SCAN_DIR' "$ROOT/knownstate" \
    && grep -q 'DUPLICATE_MIN_SIZE_MIB' "$ROOT/knownstate"; then
    pass "Duplicate scan CLI honors DUPLICATE_* settings"
else
    fail "Duplicate scan CLI ignores DUPLICATE_* settings"
fi

if grep -q '^JOURNAL_WARN_DISTINCT_SIGNATURES=8$' "$ROOT/config/settings.conf" \
    && grep -q 'JOURNAL_WARN_DISTINCT_SIGNATURES' "$ROOT/modules/boot/boot_audit.sh"; then
    pass "Journal WARN threshold is configurable and used by boot audit"
else
    fail "Journal WARN threshold is not wired through settings"
fi

if grep -q '^IGNORED_BOOT_UNITS=' "$ROOT/config/settings.conf" \
    && grep -q 'IGNORED_BOOT_UNITS' "$ROOT/modules/boot/boot_audit.sh"; then
    pass "Ignored boot units are configurable and applied by boot audit"
else
    fail "Ignored boot units are not wired through settings"
fi

if grep -q '^IGNORED_JOURNAL_REGEX=' "$ROOT/config/settings.conf" \
    && grep -q 'IGNORED_JOURNAL_REGEX' "$ROOT/modules/boot/boot_audit.sh"; then
    pass "Ignored journal noise is configurable and applied by boot audit"
else
    fail "Ignored journal noise is not wired through settings"
fi

if grep -q 'LC_ALL=C sort -u' "$ROOT/modules/boot/boot_audit.sh"; then
    pass "Boot journal signatures sort under LC_ALL=C for comm"
else
    fail "Boot journal signatures do not force LC_ALL=C sorting"
fi

if grep -q 'IGNORED_JOURNAL_REGEX' "$ROOT/modules/investigate/investigate.sh" \
    && grep -q -- '-o cat' "$ROOT/modules/investigate/investigate.sh"; then
    pass "Investigate filters journal noise and groups message signatures"
else
    fail "Investigate ignores the journal noise filter"
fi

updates_severity=$(python3 - "$ROOT/config/diagnostic_catalog.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    catalog = json.load(handle)

print(
    catalog.get("findings", {})
    .get("KNOWNSTATE_UPDATES_AVAILABLE", {})
    .get("default_severity", "")
)
PY
)

if grep -q 'record_finding "INFO" "KNOWNSTATE_UPDATES_AVAILABLE"' \
    "$ROOT/modules/maintenance/maintenance_audit.sh" \
    && [[ "$updates_severity" == "INFO" ]]; then
    pass "Pending package upgrades are INFO, not a priority finding"
else
    fail "Pending package upgrades are not wired as INFO"
fi

if grep -q '^LARGE_FILE_EXCLUDE_PATHS=' "$ROOT/config/settings.conf" \
    && grep -q 'LARGE_FILE_EXCLUDE_PATHS' "$ROOT/modules/storage/storage_audit.sh"; then
    pass "Large-file exclusions are configurable and applied by storage audit"
else
    fail "Large-file exclusions are not wired through settings"
fi

if grep -q 'init_findings "diagnostics"' "$ROOT/modules/diagnostics/diagnostics.sh" \
    && grep -q '^finalize_findings$' "$ROOT/modules/diagnostics/diagnostics.sh"; then
    pass "Diagnostics module participates in the unified findings engine"
else
    fail "Diagnostics module is not wired into the findings engine"
fi

for module in diagnostics health boot network storage security packages maintenance; do
    script="$ROOT/modules/$module"
    if [[ "$module" == "maintenance" ]]; then
        script="$script/maintenance_audit.sh"
    elif [[ "$module" == "storage" ]]; then
        script="$script/storage_audit.sh"
    elif [[ "$module" == "packages" ]]; then
        script="$script/package_audit.sh"
    elif [[ "$module" != "diagnostics" ]]; then
        script="$script/${module}_audit.sh"
        if [[ "$module" == "health" ]]; then
            script="$ROOT/modules/health/health_check.sh"
        fi
    else
        script="$script/diagnostics.sh"
    fi

    if grep -q '^set -o pipefail$' "$script"; then
        pass "$module audit enables pipefail"
    else
        fail "$module audit does not enable pipefail"
    fi
done

if grep -q '^ALLOWED_EXTERNAL_PORTS=' "$ROOT/config/settings.conf" \
    && grep -q 'check_listening_exposure' "$ROOT/modules/network/network_audit.sh"; then
    pass "Network audit uses the external-port allowlist"
else
    fail "Network audit does not use the external-port allowlist"
fi

if grep -q 'check_security_updates' "$ROOT/modules/security/security_audit.sh" \
    && grep -q 'security-drift' "$ROOT/lib/drift_engine.py"; then
    pass "Security audit is wired to updates and drift checks"
else
    fail "Security audit is not wired to Phase 7 checks"
fi

if grep -q 'check_world_writable_paths' "$ROOT/modules/security/security_audit.sh" \
    && grep -q -- '-xdev' "$ROOT/modules/security/security_audit.sh" \
    && grep -q -- '-maxdepth' "$ROOT/modules/security/security_audit.sh"; then
    pass "Security audit scans world-writable paths with bounded find"
else
    fail "Security audit misses the bounded world-writable scan"
fi

if grep -q -- '! -type l' "$ROOT/modules/security/security_audit.sh" \
    && grep -q -- '-perm -1000' "$ROOT/modules/security/security_audit.sh"; then
    pass "World-writable scan skips symlinks and sticky directories"
else
    fail "World-writable scan misses symlink or sticky-directory exclusions"
fi

for finding in KNOWNSTATE_KERNEL_MEMORY_PRESSURE KNOWNSTATE_KERNEL_STORAGE_ERRORS \
    KNOWNSTATE_KERNEL_HARDWARE_ERRORS KNOWNSTATE_BOOT_MOUNT_ERRORS \
    KNOWNSTATE_BOOT_UNIT_FAILURES KNOWNSTATE_JOURNAL_RECURRING_ERRORS \
    KNOWNSTATE_NET_EXPOSED_PORT KNOWNSTATE_NET_NO_EXPOSED_PORTS \
    KNOWNSTATE_SECURITY_UPDATES_PENDING KNOWNSTATE_SECURITY_UPDATES_NONE \
    KNOWNSTATE_SECURITY_GROUPS_BASELINE KNOWNSTATE_SECURITY_GROUPS_OK \
    KNOWNSTATE_SECURITY_GROUP_DRIFT     KNOWNSTATE_SECURITY_CONFIG_BASELINE \
    KNOWNSTATE_SECURITY_CONFIG_OK KNOWNSTATE_SECURITY_CONFIG_DRIFT \
    KNOWNSTATE_SECURITY_WORLD_WRITABLE_OK KNOWNSTATE_SECURITY_WORLD_WRITABLE \
    KNOWNSTATE_THERMAL_OK KNOWNSTATE_THERMAL_HIGH KNOWNSTATE_THERMAL_CRITICAL \
    KNOWNSTATE_THERMAL_UNAVAILABLE KNOWNSTATE_THERMAL_THROTTLE_NONE \
    KNOWNSTATE_THERMAL_THROTTLE KNOWNSTATE_SMART_HEALTH_OK \
    KNOWNSTATE_SMART_HEALTH_FAIL KNOWNSTATE_SMART_UNAVAILABLE \
    KNOWNSTATE_OVERVIEW_MODULE_FAILED; do
    if grep -q "\"$finding\"" "$ROOT/config/diagnostic_catalog.json"; then
        pass "Catalog registers $finding"
    else
        fail "Catalog missing $finding"
    fi
done

if bash "$ROOT/modules/diagnostics/diagnostics.sh" --help >/dev/null 2>&1; then
    pass "Diagnostics help executes"
else
    fail "Diagnostics help execution"
fi

if bash "$ROOT/modules/investigate/investigate.sh" --help >/dev/null 2>&1; then
    pass "Investigate help executes"
else
    fail "Investigate help execution"
fi

if bash "$ROOT/modules/backup/backup.sh" verify "$ROOT/nonexistent-backup.tar.gz" >/dev/null 2>&1; then
    fail "Backup verification rejects missing archive"
else
    pass "Backup verification rejects missing archive"
fi

if grep -q 'test-restore' "$ROOT/modules/backup/backup.sh" \
    && grep -q 'mktemp -d' "$ROOT/modules/backup/backup.sh" \
    && grep -q 'STAGING_DIR' "$ROOT/modules/backup/backup.sh"; then
    pass "Backup test-restore stages extraction and cleans up"
else
    fail "Backup test-restore staging or cleanup missing"
fi

if bash "$ROOT/modules/backup/backup.sh" test-restore "$ROOT/nonexistent-backup.tar.gz" >/dev/null 2>&1; then
    fail "Backup test-restore accepts a missing archive"
else
    pass "Backup test-restore rejects a missing archive"
fi

if grep -q 'test-restore ARCHIVE' "$ROOT/knownstate" \
    && grep -q 'test-restore ARCHIVE' "$ROOT/modules/backup/backup.sh"; then
    pass "CLI help documents backup test-restore"
else
    fail "CLI help does not document backup test-restore"
fi

if grep -q 'classify_tier' "$ROOT/modules/storage/duplicate_scan.py" \
    && grep -q 'deletion_plan' "$ROOT/modules/storage/duplicate_scan.py" \
    && grep -q -- '--clean' "$ROOT/modules/storage/duplicate_scan.py"; then
    pass "Duplicate scanner classifies tiers with a last-copy cleanup guard"
else
    fail "Duplicate scanner lacks tier classification or cleanup guard"
fi

if grep -q 'Tier 3' "$ROOT/modules/storage/storage_audit.sh"; then
    pass "Storage audit summarizes the duplicate tier breakdown"
else
    fail "Storage audit misses the duplicate tier breakdown"
fi

if grep -q '^TEMP_WARN_C=80$' "$ROOT/config/settings.conf" \
    && grep -q '^TEMP_CRIT_C=95$' "$ROOT/config/settings.conf" \
    && grep -q 'TEMP_WARN_C' "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q 'TEMP_CRIT_C' "$ROOT/modules/hardware/hardware_audit.sh"; then
    pass "Thermal thresholds are configurable and used by hardware audit"
else
    fail "Thermal thresholds are not wired through settings"
fi

if grep -q 'command_exists sensors' "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q 'thermal_zone_readings' "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q '/sys/class/thermal' "$ROOT/modules/hardware/hardware_audit.sh"; then
    pass "Hardware audit reads sensors with a sysfs thermal fallback"
else
    fail "Hardware audit misses the sensors or sysfs fallback"
fi

if grep -q 'journalctl -k -b' "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q 'cpu clock throttled' "$ROOT/modules/hardware/hardware_audit.sh"; then
    pass "Hardware audit scans the current boot for thermal throttling"
else
    fail "Hardware audit misses the current-boot throttling scan"
fi

if grep -q 'smartctl -H' "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q -- 'sudo -n smartctl' "$ROOT/modules/hardware/hardware_audit.sh" \
    && ! grep -qE '^[[:space:]]*sudo smartctl' "$ROOT/modules/hardware/hardware_audit.sh"; then
    pass "SMART health check only escalates non-interactively"
else
    fail "SMART health check may prompt for a sudo password"
fi

if grep -q 'KNOWNSTATE_SMART_UNAVAILABLE' "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q 'Permission denied' "$ROOT/modules/hardware/hardware_audit.sh"; then
    pass "SMART permission failures are reported as unavailable"
else
    fail "SMART permission failures are not handled"
fi

if grep -q 'journal_has_entries' "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q 'KNOWNSTATE_THERMAL_UNAVAILABLE' \
        "$ROOT/modules/hardware/hardware_audit.sh"; then
    pass "Failed or empty kernel logs are INFO, not a false no-throttling PASS"
else
    fail "Failed kernel logs can still report a false PASS"
fi

if grep -q 'lsblk -dn' "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q 'disk_device_paths' "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q 'zram' "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q '/sys/block/' "$ROOT/modules/hardware/hardware_audit.sh"; then
    pass "Hardware audit enumerates only whole physical disks"
else
    fail "Hardware audit disk enumeration is incomplete or too broad"
fi

if grep -q 'record_finding "PASS" "KNOWNSTATE_SMART_HEALTH_OK"' \
        "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q 'record_finding "INFO" "KNOWNSTATE_SMART_UNAVAILABLE"' \
        "$ROOT/modules/hardware/hardware_audit.sh"; then
    pass "Each drive records its own SMART PASS/INFO finding"
else
    fail "Mixed SMART states can hide one drive behind another"
fi

if grep -q 'KNOWNSTATE_OVERVIEW_MODULE_ROOT/hardware/hardware_audit.sh' \
    "$ROOT/modules/overview/overview.sh"; then
    pass "Overview runs the hardware and thermal audit"
else
    fail "Overview does not run the hardware audit"
fi

if grep -q '^init_findings "hardware"$' "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -q 'knownstate_finish_report_module "hardware"' \
        "$ROOT/modules/hardware/hardware_audit.sh" \
    && grep -qE '^[[:space:]]*finalize_findings$' "$ROOT/lib/common.sh"; then
    pass "Hardware audit uses the unified findings lifecycle"
else
    fail "Hardware audit lacks the findings lifecycle"
fi

# Agent-readable Markdown mirror and repository tree synchronization.
check_file "$ROOT/scripts/sync_md_mirror.sh"
check_executable "$ROOT/scripts/sync_md_mirror.sh"
check_file "$ROOT/Knownstate_md/01_project_docs.md"
check_file "$ROOT/Knownstate_md/10_tests_and_ci.md"
check_file "$ROOT/Knownstate_md/11_other_sources.md"

if [[ ! -e "$ROOT/Knownstate_in_txt" && ! -e "$ROOT/scripts/sync_txt_mirror.sh" ]]; then
    pass "Obsolete Knownstate_in_txt mirror and sync_txt_mirror.sh are removed"
else
    fail "Obsolete Knownstate_in_txt mirror or sync_txt_mirror.sh still exists"
fi

# A GitHub source tarball or zip extract has no .git directory, so there is no
# tracked set to compare against; drift stays strictly enforced when Git
# metadata is present. An extract nested inside an unrelated repository
# answers `--is-inside-work-tree` but is not itself a work tree, so compare
# against the top level.
if is_work_tree; then
    if bash "$ROOT/scripts/sync_md_mirror.sh" --check >/dev/null 2>&1; then
        pass "Markdown mirror and repository tree are in sync"
    else
        fail "Markdown mirror or repository tree is stale (run scripts/sync_md_mirror.sh)"
    fi
else
    pass "Skipped git mirror drift check (not a Git work tree)"
fi

if grep -qE '^[├└]── scripts/$' "$ROOT/docs/Knownstate_Tree.txt" \
    && grep -q 'sync_md_mirror.sh' "$ROOT/docs/Knownstate_Tree.txt" \
    && grep -q 'Knownstate_Tree.txt' "$ROOT/docs/Knownstate_Tree.txt" \
    && grep -q 'Knownstate_md/' "$ROOT/docs/Knownstate_Tree.txt" \
    && grep -q '01_project_docs.md' "$ROOT/docs/Knownstate_Tree.txt" \
    && grep -q '10_tests_and_ci.md' "$ROOT/docs/Knownstate_Tree.txt"; then
    pass "Repository tree lists the mirror sync helper, tree, and Markdown bundles"
else
    fail "Repository tree omits the mirror sync helper, tree, or Markdown bundles"
fi

if grep -qF -- '- **Knownstate Version:** `0.9.0`' \
        "$ROOT/Knownstate_md/01_project_docs.md" \
    && grep -qF '## Table of Contents' "$ROOT/Knownstate_md/01_project_docs.md" \
    && grep -qF -- '- **Included Files:** 6' \
        "$ROOT/Knownstate_md/01_project_docs.md" \
    && grep -qF -- '- **Summary:**' "$ROOT/Knownstate_md/01_project_docs.md" \
    && grep -qF '````markdown' "$ROOT/Knownstate_md/01_project_docs.md" \
    && grep -qF '```bash' "$ROOT/Knownstate_md/02_cli_and_core_lib.md" \
    && grep -qF '```json' "$ROOT/Knownstate_md/03_config_and_catalog.md" \
    && grep -qF '```ini' "$ROOT/Knownstate_md/03_config_and_catalog.md" \
    && grep -qF '```python' "$ROOT/Knownstate_md/04_python_engines.md"; then
    pass "Markdown bundles carry version headers, TOCs, summaries, and syntax-tagged fences"
else
    fail "Markdown bundle header, TOC, summary, or fence formatting is incomplete"
fi

# Both suites must tolerate a GitHub source tarball/zip extract while keeping
# --check strict, and the sync helper must fall back to a filesystem scan that
# honours the ignore rules (never publishing config/local.conf).
if grep -q 'rev-parse --show-toplevel' "$ROOT/modules/selftest/selftest.sh" \
    && grep -q 'rev-parse --show-toplevel' "$ROOT/tests/test_structure.sh" \
    && grep -q 'Skipped git mirror drift check (not a Git work tree)' \
        "$ROOT/modules/selftest/selftest.sh" \
    && grep -q 'Skipped git mirror drift check (not a Git work tree)' \
        "$ROOT/tests/test_structure.sh" \
    && [[ "$(type -t is_work_tree)" == "function" ]]; then
    pass "Both suites skip the git mirror check only outside a work tree"
else
    fail "A suite still fails the mirror check outside a Git work tree"
fi

if grep -q 'is_git_work_tree' "$ROOT/scripts/sync_md_mirror.sh" \
    && grep -q 'list_repository_files' "$ROOT/scripts/sync_md_mirror.sh" \
    && grep -q 'is_mirror_source' "$ROOT/scripts/sync_md_mirror.sh" \
    && grep -q 'config/local\\.conf' "$ROOT/scripts/sync_md_mirror.sh" \
    && grep -q 'Knownstate_md' "$ROOT/scripts/sync_md_mirror.sh" \
    && grep -q "MIRROR_SUFFIXES=(sh bash py json conf md)" \
        "$ROOT/scripts/sync_md_mirror.sh"; then
    pass "Mirror sync falls back to a filtered filesystem scan without Git"
else
    fail "Mirror sync cannot enumerate a non-Git source extract"
fi

# GitHub Actions must run the same release gates on every push and pull
# request, including both suites inside a relocated non-Git source export.
check_file "$ROOT/.github/workflows/ci.yml"
if [[ -f "$ROOT/.github/workflows/ci.yml" ]] \
    && grep -qE '^on:$' "$ROOT/.github/workflows/ci.yml" \
    && grep -qE '^  push:$' "$ROOT/.github/workflows/ci.yml" \
    && grep -qE '^  pull_request:$' "$ROOT/.github/workflows/ci.yml" \
    && grep -qF 'runs-on: ubuntu-latest' "$ROOT/.github/workflows/ci.yml" \
    && grep -qF 'uses: actions/checkout@v5' "$ROOT/.github/workflows/ci.yml" \
    && grep -qF 'validate-catalog config/diagnostic_catalog.json' \
        "$ROOT/.github/workflows/ci.yml" \
    && grep -qF 'bash scripts/sync_md_mirror.sh --check' \
        "$ROOT/.github/workflows/ci.yml" \
    && grep -qF './knownstate selftest' "$ROOT/.github/workflows/ci.yml" \
    && grep -qF 'bash tests/test_structure.sh' \
        "$ROOT/.github/workflows/ci.yml" \
    && grep -qF 'git archive HEAD' "$ROOT/.github/workflows/ci.yml" \
    && grep -qF '/tmp/Knownstate-ci-export' \
        "$ROOT/.github/workflows/ci.yml" \
    && grep -qF 'bash "$EXPORT_DIR/knownstate" selftest' \
        "$ROOT/.github/workflows/ci.yml" \
    && grep -qF 'python3 tests/test_engines.py' \
        "$ROOT/.github/workflows/ci.yml" \
    && grep -qF 'bash "$EXPORT_DIR/tests/test_structure.sh"' \
        "$ROOT/.github/workflows/ci.yml" \
    && grep -qF 'python3 "$EXPORT_DIR/tests/test_engines.py"' \
        "$ROOT/.github/workflows/ci.yml"; then
    pass "CI workflow runs the catalog, mirror, engine, suite, and non-Git archive gates"
else
    fail "CI workflow is missing a core release gate or the non-Git archive run"
fi

# A plain (non-Git) copy of this checkout must sync to the same tree and mirror
# set as the checkout itself, and must never publish the host override file.
archive_sandbox=$(mktemp -d "/tmp/knownstate_archive.XXXXXX")
# Name the extract the way GitHub actually names its release tarballs, to prove
# the tree header does not depend on the checkout directory name.
archive_repo="$archive_sandbox/Knownstate-0.9.0"
mkdir -p "$archive_repo"
# A runtime-only value proves config/local.conf is excluded without matching
# the test source text that is itself embedded in the mirror bundles.
host_override_marker="knownstate_local_override_$$"
# Only .git and live runtime state are stripped: the host override must be
# filtered by the helper itself, otherwise the host marker assertion proves
# nothing.
if tar -C "$ROOT" --exclude=.git \
    --exclude=reports --exclude=snapshots --exclude=logs --exclude=backups \
    --exclude=__pycache__ \
    -cf - . 2>/dev/null | tar -C "$archive_repo" -xf - 2>/dev/null \
    && printf 'BACKUP_MOUNT_DIR="/run/media/%s"\n' "$host_override_marker" \
        > "$archive_repo/config/local.conf" \
    && bash "$archive_repo/scripts/sync_md_mirror.sh" >/dev/null 2>&1 \
    && bash "$archive_repo/scripts/sync_md_mirror.sh" --check >/dev/null 2>&1 \
    && cmp -s "$archive_repo/Knownstate_md/10_tests_and_ci.md" \
        "$ROOT/Knownstate_md/10_tests_and_ci.md" \
    && cmp -s "$archive_repo/Knownstate_md/01_project_docs.md" \
        "$ROOT/Knownstate_md/01_project_docs.md" \
    && cmp -s "$archive_repo/docs/Knownstate_Tree.txt" \
        "$ROOT/docs/Knownstate_Tree.txt" \
    && ! grep -Rq "$host_override_marker" "$archive_repo/Knownstate_md"; then
    pass "Non-Git extract syncs identical Markdown bundles and tree"
else
    fail "Non-Git extract Markdown bundle/tree sync diverged from the checkout"
fi
rm -rf -- "$archive_sandbox"

# A source extract nested inside an unrelated repository must not be mistaken
# for that repository: `git ls-files` there is empty and would prune every
# mirror while reporting success.
nested_sandbox=$(mktemp -d "/tmp/knownstate_nested.XXXXXX")
nested_root="$nested_sandbox/parent/knownstate-0.9.0"
mkdir -p "$nested_root"
git -C "$nested_sandbox/parent" init -q . 2>/dev/null
if tar -C "$ROOT" --exclude=.git \
    --exclude=reports --exclude=snapshots --exclude=logs --exclude=backups \
    --exclude=__pycache__ \
    -cf - . 2>/dev/null \
    | tar -C "$nested_root" -xf - 2>/dev/null \
    && bash "$nested_root/scripts/sync_md_mirror.sh" >/dev/null 2>&1; then
    nested_mirrors=$(find "$nested_root/Knownstate_md" \
        -maxdepth 1 -name '*.md' | wc -l)
    if (( nested_mirrors >= 11 )) \
        && [[ -f "$nested_root/Knownstate_md/10_tests_and_ci.md" ]] \
        && [[ -f "$nested_root/Knownstate_md/11_other_sources.md" ]]; then
        pass "Extract nested in another repository keeps its Markdown bundles"
    else
        fail "Nested extract pruned its Markdown bundles (${nested_mirrors} left)"
    fi
else
    fail "Nested extract sync failed"
fi
rm -rf -- "$nested_sandbox"

if grep -qF '## modules/doctor/doctor.sh' \
    "$ROOT/Knownstate_md/11_other_sources.md"; then
    pass "Files outside buckets 01–10 are collected in 11_other_sources.md"
else
    fail "Other-source bundle does not contain the doctor module"
fi

# CLI argument contract: unexpected arguments are usage errors (exit 2).
for script in "$ROOT/modules/health/health_check.sh" \
              "$ROOT/modules/network/network_audit.sh" \
              "$ROOT/modules/packages/package_audit.sh" \
              "$ROOT/modules/security/security_audit.sh" \
              "$ROOT/modules/storage/storage_audit.sh" \
              "$ROOT/modules/boot/boot_audit.sh" \
              "$ROOT/modules/hardware/hardware_audit.sh" \
              "$ROOT/modules/maintenance/maintenance_audit.sh"; do
    if bash "$script" --unexpected >/dev/null 2>&1; then
        fail "$(basename "$script") accepted an unexpected argument"
    else
        pass "$(basename "$script") rejects unexpected arguments"
    fi
done

if bash "$ROOT/modules/maintenance/maintenance_audit.sh" help >/dev/null 2>&1; then
    pass "Maintenance audit help exits 0 without auditing"
else
    fail "Maintenance audit help failed"
fi

if bash "$ROOT/modules/overview/overview.sh" --help >/dev/null 2>&1; then
    pass "Overview help exits 0"
else
    fail "Overview help failed"
fi

if bash "$ROOT/modules/investigate/investigate.sh" KNOWNSTATE_NOT_A_REGISTERED_ID >/dev/null 2>&1; then
    fail "Investigate accepted an unknown Finding ID"
else
    pass "Investigate rejects unknown Finding IDs"
fi

# pipefail parity for the remaining scripts.
for script in "$ROOT/modules/investigate/investigate.sh" \
              "$ROOT/modules/overview/overview.sh" \
              "$ROOT/modules/doctor/doctor.sh" \
              "$ROOT/modules/tour/tour.sh" \
              "$ROOT/modules/hardware/hardware_audit.sh" \
              "$ROOT/modules/backup/backup.sh" \
              "$ROOT/modules/maintenance/maintenance_actions.sh" \
              "$ROOT/modules/backup/auto_backup.sh" \
              "$ROOT/scripts/sync_md_mirror.sh" \
              "$ROOT/tests/test_structure.sh" \
              "$ROOT/knownstate"; do
    if grep -q '^set -o pipefail$' "$script"; then
        pass "$(basename "$script") enables pipefail"
    else
        fail "$(basename "$script") does not enable pipefail"
    fi
done

# Report capture: full report on disk, compact terminal digest.
if grep -q 'knownstate_report_module' "$ROOT/lib/common.sh" \
    && grep -q 'render-digest' "$ROOT/lib/findings_engine.py"; then
    pass "Report capture and digest rendering are wired"
else
    fail "Report capture or digest rendering is missing"
fi

if grep -q 'KNOWNSTATE_TERMINAL_DETAIL' "$ROOT/modules/overview/overview.sh" \
    && grep -q -- '--full' "$ROOT/modules/overview/overview.sh" \
    && grep -q -- '--quiet' "$ROOT/modules/overview/overview.sh"; then
    pass "Overview accepts --full and --quiet in any position"
else
    fail "Overview flag handling is missing"
fi

if grep -q 'knownstate_finish_report_module "security"' \
    "$ROOT/modules/security/security_audit.sh" \
    && grep -q 'knownstate_finish_report_module "maintenance"' \
    "$ROOT/modules/maintenance/maintenance_audit.sh"; then
    pass "Security and maintenance write full reports with compact digests"
else
    fail "Security or maintenance report capture is missing"
fi

if grep -q 'KNOWNSTATE_OVERVIEW_MODE' "$ROOT/lib/common.sh" \
    && grep -q 'knownstate_finish_report_module' "$ROOT/lib/common.sh"; then
    pass "Security and maintenance honour the overview-mode guard"
else
    fail "Overview-mode guard is missing"
fi

if grep -q -- '--full' "$ROOT/modules/storage/duplicate_scan.py" \
    && grep -q -- '--quiet' "$ROOT/modules/storage/duplicate_scan.py" \
    && grep -q -- '--progress' "$ROOT/modules/storage/duplicate_scan.py"; then
    pass "Duplicate scan folds phases and accepts --full/--quiet/--progress"
else
    fail "Duplicate scan output flags are missing"
fi

if grep -q -- '--full|--quiet' "$ROOT/knownstate"; then
    pass "knownstate maintenance routes --full/--quiet to the audit"
else
    fail "knownstate maintenance flag routing is missing"
fi

# Report capture parity for the five terminal-only audits.
for entry in \
    "health|$ROOT/modules/health/health_check.sh" \
    "boot|$ROOT/modules/boot/boot_audit.sh" \
    "network|$ROOT/modules/network/network_audit.sh" \
    "storage|$ROOT/modules/storage/storage_audit.sh" \
    "packages|$ROOT/modules/packages/package_audit.sh"; do
    module="${entry%%|*}"
    module_script="${entry#*|}"

    if grep -q "knownstate_finish_report_module \"$module\"" "$module_script" \
        && grep -q 'knownstate_parse_report_args' "$module_script" \
        && grep -q -- '--full|--quiet|--json' "$ROOT/lib/common.sh" \
        && grep -q 'KNOWNSTATE_OVERVIEW_MODE' "$ROOT/lib/common.sh"; then
        pass "Report capture wired: $module"
    else
        fail "Report capture missing: $module"
    fi
done

# Scheduled report timers.
check_file "$ROOT/lib/timer_engine.py"
check_file "$ROOT/modules/timers/report_timers.sh"
check_syntax "$ROOT/modules/timers/report_timers.sh"
check_py_syntax "$ROOT/lib/timer_engine.py"

if grep -q "Version: 0.9.0" "$ROOT/lib/timer_engine.py" \
    && grep -q "Version: 0.9.0" "$ROOT/modules/timers/report_timers.sh" \
    && grep -q '^set -o pipefail$' "$ROOT/modules/timers/report_timers.sh"; then
    pass "Timer files carry v0.9.0 headers and pipefail"
else
    fail "Timer files are missing version headers or pipefail"
fi

if grep -q 'modules/timers/report_timers.sh' "$ROOT/knownstate"; then
    pass "knownstate registers the timer command"
else
    fail "knownstate does not route the timer command"
fi

if grep -q 'knownstate timer status' "$ROOT/knownstate" \
    && grep -q 'Manage scheduled systemd user report timers' "$ROOT/knownstate"; then
    pass "knownstate help documents the timer command"
else
    fail "knownstate help does not document the timer command"
fi

if grep -q 'systemctl --user' "$ROOT/modules/timers/report_timers.sh" \
    && ! grep -qE '^[[:space:]]*sudo([[:space:]]|$)' \
        "$ROOT/modules/timers/report_timers.sh" \
    && grep -q '%h/Knownstate/knownstate' "$ROOT/lib/timer_engine.py"; then
    pass "Timers use only unprivileged systemctl --user and portable paths"
else
    fail "Timer management is not unprivileged or is host-specific"
fi

missing_timer_keys=""
for report in overview health boot network storage security packages maintenance hardware duplicates; do
    key="TIMER_INTERVAL_${report^^}"
    grep -q "^${key}=" "$ROOT/config/settings.conf" || missing_timer_keys+="$key "
done
if [[ -z "$missing_timer_keys" ]]; then
    pass "settings.conf defines all ten timer intervals"
else
    fail "settings.conf is missing: $missing_timer_keys"
fi

timer_help_status=0
bash "$ROOT/modules/timers/report_timers.sh" help >/dev/null 2>&1 || timer_help_status=$?
timer_usage_status=0
bash "$ROOT/modules/timers/report_timers.sh" --bogus >/dev/null 2>&1 || timer_usage_status=$?
timer_sandbox=$(mktemp -d)
timer_report_status=0
KNOWNSTATE_TIMER_UNIT_DIR="$timer_sandbox" bash "$ROOT/modules/timers/report_timers.sh" \
    enable no-such-report >/dev/null 2>&1 || timer_report_status=$?
rm -rf -- "$timer_sandbox"

if (( timer_help_status == 0 )) && (( timer_usage_status == 2 )) \
    && (( timer_report_status == 2 )); then
    pass "timer help exits 0 and invalid input exits 2"
else
    fail "timer CLI exit-code contract is broken"
fi

doctor_help_status=0
bash "$ROOT/knownstate" doctor --help >/dev/null 2>&1 || doctor_help_status=$?
doctor_bad_status=0
bash "$ROOT/knownstate" doctor --bogus >/dev/null 2>&1 || doctor_bad_status=$?
doctor_run_status=0
bash "$ROOT/knownstate" doctor >/dev/null 2>&1 || doctor_run_status=$?
if (( doctor_help_status == 0 )) && (( doctor_bad_status == 2 )) \
    && (( doctor_run_status == 0 )) \
    && grep -q 'modules/doctor/doctor.sh' "$ROOT/knownstate" \
    && grep -q 'doctor' "$ROOT/scripts/knownstate-completion.bash" \
    && grep -q 'doctor/doctor.sh' "$ROOT/AGENTS.md" \
    && grep -q '^## Setup check' "$ROOT/README.md"; then
    pass "Doctor is registered, completed, documented, and follows the exit-code contract"
else
    fail "Doctor routing, completion, documentation, or exit codes are missing"
fi

if grep -q 'check_configuration_values' "$ROOT/modules/doctor/doctor.sh" \
    && grep -q 'DISK_WARN_PERCENT' "$ROOT/modules/doctor/doctor.sh" \
    && grep -q 'MAX_REPORTS_' "$ROOT/modules/doctor/doctor.sh" \
    && grep -q 'TIMER_INTERVAL_' "$ROOT/modules/doctor/doctor.sh" \
    && grep -q 'to-oncalendar' "$ROOT/modules/doctor/doctor.sh" \
    && grep -q 'must be less than' "$ROOT/modules/doctor/doctor.sh"; then
    pass "doctor validates active threshold, retention, and timer settings read-only"
else
    fail "doctor configuration value validation is incomplete"
fi

tour_help_status=0
bash "$ROOT/knownstate" tour --help >/dev/null 2>&1 || tour_help_status=$?
tour_bad_status=0
bash "$ROOT/knownstate" tour --bogus >/dev/null 2>&1 || tour_bad_status=$?
tour_step_status=0
bash "$ROOT/knownstate" tour --step 4 --non-interactive >/dev/null 2>&1 \
    || tour_step_status=$?
if (( tour_help_status == 0 )) && (( tour_bad_status == 2 )) \
    && (( tour_step_status == 2 )) \
    && grep -q 'modules/tour/tour.sh' "$ROOT/knownstate" \
    && grep -q 'tour' "$ROOT/scripts/knownstate-completion.bash" \
    && grep -q 'tour/tour.sh' "$ROOT/AGENTS.md" \
    && grep -q 'knownstate tour' "$ROOT/README.md" \
    && grep -q 'knownstate tour' "$ROOT/GETTING_STARTED.md" \
    && grep -q -- '--non-interactive' "$ROOT/modules/tour/tour.sh" \
    && grep -q -- '--step' "$ROOT/modules/tour/tour.sh" \
    && grep -q 'KNOWNSTATE_REPORTS_DIR' "$ROOT/modules/tour/tour.sh" \
    && grep -q 'mktemp -d' "$ROOT/modules/tour/tour.sh" \
    && grep -q 'trap cleanup_tour EXIT' "$ROOT/modules/tour/tour.sh" \
    && ! grep -qE '^[[:space:]]*sudo([[:space:]]|$)' "$ROOT/modules/tour/tour.sh"; then
    pass "Tour is registered, completed, documented, sandboxed, and follows the exit-code contract"
else
    fail "Tour routing, completion, documentation, safety, or exit codes are missing"
fi

whats_tmp=$(mktemp -d "/tmp/knownstate_whats_new.XXXXXX")
whats_state="$whats_tmp/.last_seen_version"
whats_help_status=0
bash "$ROOT/knownstate" whats-new --help >/dev/null 2>&1 || whats_help_status=$?
whats_bad_status=0
bash "$ROOT/knownstate" whats-new --bogus >/dev/null 2>&1 || whats_bad_status=$?
whats_default_status=0
whats_default_out=$(KNOWNSTATE_LAST_SEEN_FILE="$whats_state" \
    KNOWNSTATE_RELEASE_API_URL="http://127.0.0.1:1/unreachable" \
    KNOWNSTATE_WHATS_NEW_MOCK_JSON="$whats_tmp/missing.json" \
    bash "$ROOT/knownstate" whats-new 2>&1) || whats_default_status=$?
whats_all_status=0
whats_all_out=$(KNOWNSTATE_LAST_SEEN_FILE="$whats_state" \
    KNOWNSTATE_RELEASE_API_URL="http://127.0.0.1:1/unreachable" \
    KNOWNSTATE_WHATS_NEW_MOCK_JSON="$whats_tmp/missing.json" \
    bash "$ROOT/knownstate" whats-new --all 2>&1) || whats_all_status=$?
printf '{"tag_name":"v9.9.9","html_url":"https://github.com/JWw0JWw/knownstate/releases/tag/v9.9.9"}\n' > "$whats_tmp/newer.json"
whats_check_status=0
whats_check_out=$(KNOWNSTATE_LAST_SEEN_FILE="$whats_state" \
    KNOWNSTATE_WHATS_NEW_MOCK_JSON="$whats_tmp/newer.json" \
    bash "$ROOT/knownstate" whats-new --check 2>&1) || whats_check_status=$?
rm -rf -- "$whats_tmp"
if (( whats_help_status == 0 )) && (( whats_bad_status == 2 )) \
    && (( whats_default_status == 0 )) && (( whats_all_status == 0 )) \
    && (( whats_check_status == 0 )) \
    && [[ "$whats_default_out" == *"## v0.9.0"* ]] \
    && [[ "$whats_default_out" == *"&& git pull"* ]] \
    && [[ "$whats_default_out" != *"## v0.8.1"* ]] \
    && [[ "$whats_all_out" == *"## v0.9.0"* ]] \
    && [[ "$whats_all_out" == *"## v0.8.1"* ]] \
    && [[ "$whats_all_out" == *"## v0.8.0"* ]] \
    && [[ "$whats_all_out" == *"## v0.7.0"* ]] \
    && [[ "$whats_check_out" == *"A newer release is available: v9.9.9"* ]] \
    && grep -q 'modules/whats_new/whats_new.sh' "$ROOT/knownstate" \
    && grep -q 'whats-new' "$ROOT/scripts/knownstate-completion.bash" \
    && grep -q 'whats_new/whats_new.sh' "$ROOT/AGENTS.md" \
    && grep -q 'CHANGELOG.md' "$ROOT/AGENTS.md" \
    && grep -q 'knownstate whats-new' "$ROOT/README.md" \
    && grep -q 'knownstate whats-new' "$ROOT/GETTING_STARTED.md" \
    && grep -q 'git pull' "$ROOT/README.md" \
    && grep -q 'git pull' "$ROOT/GETTING_STARTED.md" \
    && grep -q 'Releases' "$ROOT/README.md" \
    && grep -q 'Releases' "$ROOT/GETTING_STARTED.md" \
    && grep -q -- '--all' "$ROOT/modules/whats_new/whats_new.sh" \
    && grep -q -- '--check' "$ROOT/modules/whats_new/whats_new.sh" \
    && grep -q 'KNOWNSTATE_RELEASE_API_URL' "$ROOT/modules/whats_new/whats_new.sh" \
    && grep -q 'KNOWNSTATE_WHATS_NEW_MOCK_JSON' "$ROOT/modules/whats_new/whats_new.sh" \
    && grep -q 'urllib.request' "$ROOT/modules/whats_new/whats_new.sh" \
    && grep -q 'timeout=3' "$ROOT/modules/whats_new/whats_new.sh" \
    && ! grep -qE '^[[:space:]]*sudo([[:space:]]|$)' "$ROOT/modules/whats_new/whats_new.sh"; then
    pass "whats-new is registered, offline by default, documented, checkable, and follows the exit-code contract"
else
    fail "whats-new routing, offline behavior, mock check, docs, or exit codes are missing"
fi

if grep -q 'knownstate_maybe_show_upgrade_notice' "$ROOT/lib/common.sh" \
    && grep -q 'knownstate_maybe_show_upgrade_notice' "$ROOT/knownstate" \
    && grep -q '.last_seen_version' "$ROOT/lib/common.sh" \
    && grep -q 'KNOWNSTATE_LAST_SEEN_FILE' "$ROOT/lib/common.sh"; then
    pass "One-time offline upgrade notice helper is wired into the CLI"
else
    fail "Upgrade notice helper or CLI wiring is missing"
fi

if grep -qF '`Knownstate v0.9.0` is the current public release' "$ROOT/AGENTS.md" \
    && grep -qF '`JWw0JWw/knownstate`' "$ROOT/AGENTS.md" \
    && ! grep -qiE 'staged|not yet tagged' "$ROOT/AGENTS.md" \
    && grep -qF 'The v0.8.1 milestone was a patch and onboarding release' "$ROOT/AGENTS.md" \
    && grep -qF '`GETTING_STARTED.md`' "$ROOT/AGENTS.md" \
    && grep -qF 'knownstate tour' "$ROOT/AGENTS.md" \
    && grep -qF 'In Plain English' "$ROOT/AGENTS.md" \
    && grep -qF 'knownstate whats-new' "$ROOT/AGENTS.md" \
    && grep -qF 'post-update notice' "$ROOT/AGENTS.md" \
    && grep -qF 'help/support footer' "$ROOT/AGENTS.md" \
    && grep -qF 'Version **0.9.0**' "$ROOT/README.md" \
    && grep -qF 'Current public release: **v0.9.0**' "$ROOT/README.md" \
    && ! grep -qF 'Current public release: **v0.8.1**' "$ROOT/README.md" \
    && ! grep -qiE 'staged|not yet tagged' "$ROOT/README.md" \
    && grep -qF '## v0.9.0 — 2026-12-25' "$ROOT/CHANGELOG.md" \
    && grep -qF 'Knownstate v0.9.0 is the current public release.' "$ROOT/CHANGELOG.md" \
    && ! grep -qF 'Knownstate v0.8.1` is the current public release' "$ROOT/CHANGELOG.md" \
    && ! grep -qiE 'staged|not yet tagged' "$ROOT/CHANGELOG.md" \
    && ! grep -qE '^## v0\.8\.1 .*\(upcoming\)' "$ROOT/CHANGELOG.md" \
    && grep -qF '**Current Version:** `0.9.0`' "$ROOT/PROGRESS.md" \
    && grep -qF '**Public Release:** `0.9.0`' "$ROOT/PROGRESS.md" \
    && grep -qF '`Knownstate v0.9.0` is the current public release at `JWw0JWw/knownstate` (tagged `v0.9.0`)' "$ROOT/PROGRESS.md" \
    && ! grep -qF 'is not yet tagged' "$ROOT/PROGRESS.md" \
    && ! sed -n '1,8p' "$ROOT/PROGRESS.md" | grep -qiE 'staged|not yet tagged' \
    && ! sed -n '/^### Exact Next Step$/,/^---$/p' "$ROOT/PROGRESS.md" | grep -qiE 'staged|not yet tagged' \
    && grep -qF -- '- **Contract hardening and atomic snapshots:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **Fast engine tests and setup validation:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **Context-preserving commands:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **Guided resolution:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **Sanitized support bundles:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **Faster scans:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **All-mount health, pressure, and reboot details:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **Network and startup drift:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **Backup and update checks:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **Beginner walkthrough:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **Interactive onboarding tour:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **Plain-English explanations:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- "- **What's new command:**" "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **One-time upgrade notice:**' "$ROOT/CHANGELOG.md" \
    && grep -qF -- '- **Help and support footer:**' "$ROOT/CHANGELOG.md"; then
    pass "Release docs agree that v0.9.0 is the current public release, stale staged wording is gone, and both changelog milestones are complete"
else
    fail "Release docs disagree on v0.9.0 as the current public release, stale staged wording, or changelog milestones"
fi

check_file "$ROOT/lib/report_retention.py"
check_file "$ROOT/lib/notify_engine.py"

missing_retention_keys=""
for report in overview health boot network storage security packages hardware diagnostics maintenance duplicates; do
    key="MAX_REPORTS_${report^^}"
    grep -q "^${key}=" "$ROOT/config/settings.conf" || missing_retention_keys+="$key "
done
if [[ -z "$missing_retention_keys" ]] \
    && grep -q '^REPORT_RETENTION_DAYS=' "$ROOT/config/settings.conf" \
    && grep -q '^TIMER_NOTIFY_ENABLED=false' "$ROOT/config/settings.conf"; then
    pass "settings.conf defines age retention, eleven report caps, and notify default off"
else
    fail "settings.conf is missing retention or notification keys: $missing_retention_keys"
fi

if grep -q 'knownstate_prune_reports' "$ROOT/lib/common.sh" \
    && grep -q 'knownstate_prune_reports' "$ROOT/modules/overview/overview.sh" \
    && grep -q 'knownstate_prune_reports' "$ROOT/modules/diagnostics/diagnostics.sh" \
    && grep -q 'prune_type' "$ROOT/modules/storage/duplicate_scan.py" \
    && grep -q 'KNOWNSTATE_RETENTION_ENGINE' "$ROOT/modules/maintenance/maintenance_actions.sh" \
    && grep -q 'KNOWNSTATE_RETENTION_ENGINE' "$ROOT/modules/maintenance/maintenance_audit.sh"; then
    pass "Dual retention is wired into all report writers, audit, and clean-reports"
else
    fail "Dual retention is not wired into every required report path"
fi

if grep -q 'txt|csv' "$ROOT/lib/report_retention.py" \
    && grep -q 'would-remove' "$ROOT/lib/report_retention.py" \
    && ! grep -q 'find .* -delete' "$ROOT/modules/maintenance/maintenance_actions.sh"; then
    pass "Retention uses strict paired names and has no unsafe find -delete"
else
    fail "Retention selection or deletion safety is broken"
fi

if grep -q 'knownstate_prune_reports' "$ROOT/lib/common.sh" \
    && grep -q 'KNOWNSTATE_REPORTS_DIR' "$ROOT/lib/common.sh" \
    && grep -q 'KNOWNSTATE_REPORTS_DIR' "$ROOT/modules/overview/overview.sh" \
    && grep -q 'KNOWNSTATE_REPORTS_DIR' "$ROOT/modules/diagnostics/diagnostics.sh" \
    && grep -q 'KNOWNSTATE_REPORTS_DIR' "$ROOT/modules/storage/duplicate_scan.py"; then
    pass "All report writers honor the sandboxable report directory"
else
    fail "A report writer ignores KNOWNSTATE_REPORTS_DIR"
fi

if grep -q 'knownstate_notify_report' "$ROOT/lib/common.sh" \
    && grep -q 'knownstate_notify_report' "$ROOT/modules/overview/overview.sh" \
    && grep -q 'notify_duplicates' "$ROOT/modules/storage/duplicate_scan.py" \
    && grep -q 'KNOWNSTATE_OVERVIEW_MODE' "$ROOT/lib/common.sh"; then
    pass "Notifications are wired with overview-mode suppression"
else
    fail "Notification wiring or overview suppression is incomplete"
fi

if grep -q 'notify)' "$ROOT/modules/timers/report_timers.sh" \
    && grep -q 'set-notify' "$ROOT/lib/timer_engine.py" \
    && grep -q 'with_name("local.conf")' "$ROOT/lib/timer_engine.py" \
    && grep -q 'Environment=KNOWNSTATE_TIMER_NOTIFY=1' "$ROOT/modules/timers/report_timers.sh" \
    && grep -q 'notify_dropin' "$ROOT/modules/timers/report_timers.sh"; then
    pass "Timer notify persists local.conf and reconciles systemd drop-ins"
else
    fail "Timer notification toggle or drop-in handling is missing"
fi

if grep -q 'command_exists "$notify_bin"' "$ROOT/lib/common.sh" \
    && grep -q 'shutil.which' "$ROOT/lib/notify_engine.py" \
    && grep -q 'DBUS_SESSION_BUS_ADDRESS' "$ROOT/lib/common.sh"; then
    pass "notify-send and session checks are guarded"
else
    fail "notify-send is not guarded by command and session checks"
fi

missing_notify_flags=""
for module in health/health_check.sh boot/boot_audit.sh network/network_audit.sh storage/storage_audit.sh hardware/hardware_audit.sh security/security_audit.sh packages/package_audit.sh maintenance/maintenance_audit.sh; do
    grep -q 'knownstate_parse_report_args' "$ROOT/modules/$module" || missing_notify_flags+="$module "
done
if [[ -z "$missing_notify_flags" ]] \
    && grep -q -- '--notify)' "$ROOT/lib/common.sh" \
    && grep -q -- '--notify' "$ROOT/modules/overview/overview.sh" \
    && grep -q -- '--notify' "$ROOT/modules/storage/duplicate_scan.py" \
    && grep -q -- '--json|--full|--quiet' "$ROOT/knownstate"; then
    pass "All timed report commands accept --notify"
else
    fail "Missing --notify support: $missing_notify_flags"
fi

json_modules=""
for module in health/health_check.sh boot/boot_audit.sh network/network_audit.sh \
    storage/storage_audit.sh hardware/hardware_audit.sh security/security_audit.sh \
    packages/package_audit.sh maintenance/maintenance_audit.sh; do
    grep -q 'knownstate_parse_report_args' "$ROOT/modules/$module" || json_modules+="$module "
done
if [[ -z "$json_modules" ]] \
    && grep -q -- '--json' "$ROOT/modules/overview/overview.sh" \
    && grep -q -- '--json' "$ROOT/lib/common.sh" \
    && grep -q 'render-json' "$ROOT/lib/findings_engine.py" \
    && grep -q 'knownstate_resolve_terminal_detail' "$ROOT/lib/common.sh" \
    && grep -q -- '--multi-module' "$ROOT/modules/overview/overview.sh" \
    && grep -q -- '--json' "$ROOT/scripts/knownstate-completion.bash" \
    && grep -q -- '--json' "$ROOT/knownstate" \
    && grep -q -- '--json' "$ROOT/README.md" \
    && grep -q -- '--json' "$ROOT/AGENTS.md"; then
    pass "--json is wired through the engine, every report writer, CLI, completion, and docs"
else
    fail "--json support is missing: $json_modules"
fi

json_quiet_status=0
bash "$ROOT/knownstate" health --json --quiet >/dev/null 2>&1 || json_quiet_status=$?
json_full_status=0
bash "$ROOT/knownstate" overview --json --full >/dev/null 2>&1 || json_full_status=$?
json_output_status=0
bash "$ROOT/knownstate" health --json 2>/dev/null | python3 -m json.tool >/dev/null 2>&1 \
    || json_output_status=$?
if (( json_quiet_status == 2 )) && (( json_full_status == 2 )) \
    && (( json_output_status == 0 )); then
    pass "--json emits parseable JSON and rejects --quiet/--full with exit 2"
else
    fail "--json output or conflicting-flag exit codes are broken"
fi

# Real --json integration across the remaining report writers. A temporary
# HOME and runtime directories keep live reports untouched.
json_sandbox=$(mktemp -d "/tmp/knownstate_json_modules.XXXXXX")
mkdir -p "$json_sandbox/home"
json_module_failures=""
for report in boot network storage hardware packages; do
    json_status=0
    json_output=$(HOME="$json_sandbox/home" \
        KNOWNSTATE_REPORTS_DIR="$json_sandbox/reports" \
        KNOWNSTATE_NOTIFY_STATE_DIR="$json_sandbox/notify" \
        KNOWNSTATE_SNAPSHOT_DIR="$json_sandbox/snapshots" \
        KNOWNSTATE_LOG_DIR="$json_sandbox/logs" \
        KNOWNSTATE_LOG_FILE="$json_sandbox/logs/knownstate.log" \
        KNOWNSTATE_LAST_SEEN_FILE="$json_sandbox/last_seen" \
        bash "$ROOT/knownstate" "$report" --json 2>/dev/null) || json_status=$?
    if (( json_status != 0 )); then
        json_module_failures+="$report(exit:$json_status) "
        continue
    fi
    printf '%s' "$json_output" > "$json_sandbox/$report.json"
    if ! python3 - "$json_sandbox/$report.json" "knownstate $report" \
        "$json_sandbox/reports" <<'PY'
import json, sys
from pathlib import Path

data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
expected_counts = {"passed", "info", "notice", "warn", "critical", "actionable"}
counts = data.get("counts")
report = Path(data.get("report_path", "")).resolve()
reports_dir = Path(sys.argv[3]).resolve()
valid = (
    data.get("schema_version") == "1.0"
    and data.get("tool") == "knownstate"
    and data.get("command") == sys.argv[2]
    and isinstance(counts, dict)
    and set(counts) == expected_counts
    and all(isinstance(value, int) for value in counts.values())
    and isinstance(data.get("findings"), list)
    and report.is_file()
    and reports_dir in report.parents
)
raise SystemExit(0 if valid else 1)
PY
    then
        json_module_failures+="$report(schema) "
    fi
done
rm -rf -- "$json_sandbox"
if [[ -z "$json_module_failures" ]]; then
    pass "boot, network, storage, hardware, and packages --json emit schema 1.0 JSON in isolated dirs"
else
    fail "Real --json coverage failed for: $json_module_failures"
fi

if grep -q '^knownstate_parse_report_args()' "$ROOT/lib/common.sh" \
    && grep -q '^knownstate_finish_report_module()' "$ROOT/lib/common.sh" \
    && ! grep -q 'KNOWNSTATE_DECLARED_PLACEHOLDERS' "$ROOT/lib/common.sh" \
    && ! grep -q 'list-placeholders' "$ROOT/lib/common.sh"; then
    pass "Shared report helpers are extracted and the dead placeholder call is gone"
else
    fail "Shared report helpers are missing or the dead placeholder call remains"
fi

if ! grep -q '^mkdir -p ' "$ROOT/lib/common.sh" \
    && grep -q 'dirname -- "$KNOWNSTATE_LOG_FILE"' "$ROOT/lib/common.sh" \
    && grep -q '^knownstate_init()' "$ROOT/lib/common.sh"; then
    pass "Common library no longer creates directories at source time"
else
    fail "lib/common.sh still creates directories when sourced"
fi

if grep -q 'KNOWNSTATE_SNAPSHOT_DIR' "$ROOT/lib/baseline_engine.py" \
    && grep -q 'os.replace' "$ROOT/lib/baseline_engine.py" \
    && grep -q 'KNOWNSTATE_SNAPSHOT_DIR' "$ROOT/lib/drift_engine.py" \
    && grep -q 'os.replace' "$ROOT/lib/drift_engine.py"; then
    pass "Snapshot engines honor KNOWNSTATE_SNAPSHOT_DIR and write atomically"
else
    fail "Snapshot path override or atomic writes are missing"
fi

if grep -q 'PIPESTATUS\[0\]' "$ROOT/modules/overview/overview.sh" \
    && grep -q 'KNOWNSTATE_OVERVIEW_MODULE_FAILED' "$ROOT/modules/overview/overview.sh" \
    && grep -q 'KNOWNSTATE_OVERVIEW_MODULE_FAILED' "$ROOT/config/diagnostic_catalog.json" \
    && grep -q 'KNOWNSTATE_OVERVIEW_MODULE_ROOT' "$ROOT/modules/overview/overview.sh"; then
    pass "Overview reports failed or missing audit modules as findings"
else
    fail "Overview failure detection or catalog entry is missing"
fi

if grep -q 'decode_fstab_path' "$ROOT/modules/storage/storage_audit.sh" \
    && grep -qF '\040' "$ROOT/modules/storage/storage_audit.sh" \
    && grep -q 'findmnt -rn --target "$mount_target"' \
        "$ROOT/modules/storage/storage_audit.sh" \
    && grep -q 'strip_inline_comment' "$ROOT/lib/report_retention.py"; then
    pass "fstab octal escapes and retention inline comments are decoded"
else
    fail "fstab escape decoding or retention comment stripping is missing"
fi

if [[ "$(grep -cE '^[[:space:]]*maintenance\)' "$ROOT/scripts/knownstate-completion.bash")" -eq 1 ]] \
    && ! grep -qE -- '--clean.*--json|--json.*--clean' \
        "$ROOT/scripts/knownstate-completion.bash"; then
    pass "Completion has one maintenance branch and no unsupported duplicates --json"
else
    fail "Completion still duplicates maintenance or offers duplicates --json"
fi

if grep -q 'Path(__file__).resolve()' "$ROOT/lib/report_retention.py" \
    "$ROOT/lib/notify_engine.py"; then
    pass "New retention and notification fallbacks derive from the repository"
else
    fail "New retention or notification fallback still assumes a host path"
fi

# Public release portability and ergonomics.
if grep -q 'readlink -f' "$ROOT/knownstate" \
    && grep -q 'readlink -f' "$ROOT/tests/test_structure.sh" \
    && grep -q 'knownstate_source_settings' "$ROOT/lib/common.sh"; then
    pass "CLI and tests resolve their root dynamically and share settings loading"
else
    fail "CLI or tests still assume a fixed checkout location"
fi

missing_settings_helper=""
for module in overview/overview.sh health/health_check.sh boot/boot_audit.sh \
    network/network_audit.sh storage/storage_audit.sh security/security_audit.sh \
    packages/package_audit.sh hardware/hardware_audit.sh \
    investigate/investigate.sh maintenance/maintenance_audit.sh \
    maintenance/maintenance_actions.sh backup/backup.sh \
    backup/auto_backup.sh diagnostics/diagnostics.sh \
    timers/report_timers.sh; do
    grep -q 'knownstate_source_settings' "$ROOT/modules/$module" \
        || missing_settings_helper+="$module "
done
if [[ -z "$missing_settings_helper" ]] \
    && grep -q 'knownstate_source_settings' "$ROOT/knownstate"; then
    pass "Every settings consumer loads config/local.conf after settings.conf"
else
    fail "Settings consumers skipping the local override: $missing_settings_helper"
fi

if grep -qx 'config/local.conf' "$ROOT/.gitignore" \
    && grep -qx 'ALLOWED_EXTERNAL_PORTS=""' "$ROOT/config/settings.conf" \
    && grep -qx 'BACKUP_MOUNT_DIR=""' "$ROOT/config/settings.conf" \
    && grep -Fqx 'LARGE_FILE_EXCLUDE_PATHS="$HOME/snap/*"' "$ROOT/config/settings.conf" \
    && ! grep -q 'Desktop/Xubuntu' "$ROOT/config/settings.conf" \
    && ! grep -q '/run/media' "$ROOT/modules/backup/auto_backup.sh"; then
    pass "Tracked defaults are portable and host overrides are gitignored"
else
    fail "Tracked settings still contain host-specific values or local.conf is tracked"
fi

local_tmp=$(mktemp -d)
cat > "$local_tmp/settings.conf" <<'EOF'
REPORT_RETENTION_DAYS=30
TIMER_NOTIFY_ENABLED=false
EOF
cat > "$local_tmp/local.conf" <<'EOF'
REPORT_RETENTION_DAYS=0
TIMER_NOTIFY_ENABLED=true
EOF
local_values=$(env -u KNOWNSTATE_ROOT python3 - "$ROOT" "$local_tmp/settings.conf" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, str(Path(sys.argv[1]) / "lib"))
import report_retention

values, _warnings = report_retention.load_settings(sys.argv[2])
print(values.get("REPORT_RETENTION_DAYS"))
PY
)
local_hash=$(sha256sum "$local_tmp/settings.conf" | cut -d' ' -f1)
notify_status=0
python3 "$ROOT/lib/timer_engine.py" set-notify \
    --settings "$local_tmp/settings.conf" off >/dev/null 2>&1 || notify_status=$?
if [[ "$local_values" == "0" ]] && (( notify_status == 0 )) \
    && grep -qx 'REPORT_RETENTION_DAYS=0' "$local_tmp/local.conf" \
    && grep -qx 'TIMER_NOTIFY_ENABLED=false' "$local_tmp/local.conf" \
    && grep -qx 'REPORT_RETENTION_DAYS=30' "$local_tmp/settings.conf" \
    && grep -qx 'TIMER_NOTIFY_ENABLED=false' "$local_tmp/settings.conf" \
    && [[ "$(sha256sum "$local_tmp/settings.conf" | cut -d' ' -f1)" == "$local_hash" ]]; then
    pass "local.conf overrides settings.conf for Python readers and timer notify"
else
    fail "local.conf is not the highest-precedence override layer"
fi
rm -rf -- "$local_tmp"

# The notify toggle is host-specific: it must create or extend local.conf and
# leave the tracked settings.conf byte-for-byte at TIMER_NOTIFY_ENABLED=false.
create_dir=$(mktemp -d)
printf 'REPORT_RETENTION_DAYS=30\nTIMER_NOTIFY_ENABLED=false\n' > "$create_dir/settings.conf"
create_hash=$(sha256sum "$create_dir/settings.conf" | cut -d' ' -f1)
create_status=0
python3 "$ROOT/lib/timer_engine.py" set-notify \
    --settings "$create_dir/settings.conf" on >/dev/null 2>&1 || create_status=$?
created_ok=1
(( create_status == 0 )) || created_ok=0
grep -qx 'TIMER_NOTIFY_ENABLED=true' "$create_dir/local.conf" || created_ok=0
grep -q '^# Local host overrides' "$create_dir/local.conf" || created_ok=0
[[ "$(sha256sum "$create_dir/settings.conf" | cut -d' ' -f1)" == "$create_hash" ]] || created_ok=0

append_dir=$(mktemp -d)
printf 'TIMER_NOTIFY_ENABLED=false\n' > "$append_dir/settings.conf"
append_hash=$(sha256sum "$append_dir/settings.conf" | cut -d' ' -f1)
printf 'ALLOWED_EXTERNAL_PORTS="5353"\n' > "$append_dir/local.conf"
append_status=0
python3 "$ROOT/lib/timer_engine.py" set-notify \
    --settings "$append_dir/settings.conf" on >/dev/null 2>&1 || append_status=$?
appended_ok=1
(( append_status == 0 )) || appended_ok=0
grep -qx 'TIMER_NOTIFY_ENABLED=true' "$append_dir/local.conf" || appended_ok=0
grep -qx 'ALLOWED_EXTERNAL_PORTS="5353"' "$append_dir/local.conf" || appended_ok=0
[[ "$(sha256sum "$append_dir/settings.conf" | cut -d' ' -f1)" == "$append_hash" ]] || appended_ok=0

if (( created_ok == 1 )) && (( appended_ok == 1 )); then
    pass "timer notify writes local.conf only and never edits settings.conf"
else
    fail "timer notify rewrote settings.conf or failed to create/append local.conf"
fi
rm -rf -- "$create_dir" "$append_dir"

if grep -q 'EUID == 0' "$ROOT/modules/timers/report_timers.sh" \
    && grep -q 'require_user_manager' "$ROOT/modules/timers/report_timers.sh" \
    && grep -q 'systemctl --user show-environment' \
        "$ROOT/modules/timers/report_timers.sh"; then
    pass "Timer commands reject root and preflight the user manager before writes"
else
    fail "Timer commands lack a root guard or user-manager preflight"
fi

check_file "$ROOT/scripts/install.sh"
check_executable "$ROOT/scripts/install.sh"
check_syntax "$ROOT/scripts/install.sh"
check_file "$ROOT/scripts/knownstate-completion.bash"
check_syntax "$ROOT/scripts/knownstate-completion.bash"
check_file "$ROOT/README.md"
check_file "$ROOT/LICENSE"
check_file "$ROOT/GETTING_STARTED.md"

beginner_help=$(bash "$ROOT/knownstate" help 2>/dev/null || true)
if [[ -f "$ROOT/GETTING_STARTED.md" ]] \
    && grep -qF '[GETTING_STARTED.md](GETTING_STARTED.md)' "$ROOT/README.md" \
    && grep -qF 'New to Linux, Ubuntu/Debian, or GitHub?' "$ROOT/README.md" \
    && grep -qF 'https://github.com/JWw0JWw/knownstate/discussions' "$ROOT/README.md" \
    && grep -qF 'New to Knownstate? Read GETTING_STARTED.md for a plain-English walkthrough.' <<< "$beginner_help" \
    && grep -qF 'Open a Discussion or Issue at:' <<< "$beginner_help" \
    && grep -qF 'https://github.com/JWw0JWw/knownstate' <<< "$beginner_help"; then
    pass "Beginner guide exists, README links to it, and CLI help prints the support footer"
else
    fail "Beginner guide, README link, or CLI help footer is missing"
fi

install_help_status=0
bash "$ROOT/scripts/install.sh" --help >/dev/null 2>&1 || install_help_status=$?
install_bad_status=0
bash "$ROOT/scripts/install.sh" --bogus >/dev/null 2>&1 || install_bad_status=$?
if (( install_help_status == 0 )) && (( install_bad_status == 2 )) \
    && grep -q 'complete -F _knownstate knownstate' \
        "$ROOT/scripts/knownstate-completion.bash" \
    && grep -q 'complete -F _knownstate sysmaint' \
        "$ROOT/scripts/knownstate-completion.bash" \
    && grep -q '~/.local/bin/knownstate' "$ROOT/scripts/install.sh" \
    && ! grep -q '/usr/local/bin' "$ROOT/scripts/install.sh" \
    && grep -q '^## Installation' "$ROOT/README.md" \
    && grep -q '^## 4-tier remediation model' "$ROOT/README.md" \
    && grep -q '^MIT License$' "$ROOT/LICENSE"; then
    pass "Installer, completion, README, and MIT license follow the public contract"
else
    fail "Installer, completion, README, or license contract is incomplete"
fi

public_link_dir=$(mktemp -d)
ln -s "$ROOT/knownstate" "$public_link_dir/knownstate"
public_version=$(cd /tmp && HOME="$public_link_dir/home" \
    bash "$public_link_dir/knownstate" --version 2>/dev/null || true)
if [[ "$public_version" == "Knownstate version 0.9.0" ]]; then
    pass "Symlinked CLI resolves the real KNOWNSTATE_ROOT from any directory"
else
    fail "Symlinked CLI did not resolve the real checkout"
fi
rm -rf -- "$public_link_dir"

personal_home="/home/j""w"
personal_mount="/run/media/j""w"
personal_host="jacob""PC"
if is_work_tree; then
    personal_hits=$(git -C "$ROOT" grep -I -l -F \
        -e "$personal_home" -e "$personal_mount" -e "$personal_host" -- . 2>/dev/null || true)
else
    # Tarball/zip extracts have no index, so scan the extracted tree instead
    # and skip runtime state plus the gitignored host override file.
    personal_hits=$(grep -rIl -F \
        --exclude-dir=.git --exclude-dir=.agents \
        --exclude-dir=reports --exclude-dir=snapshots \
        --exclude-dir=logs --exclude-dir=backups --exclude-dir=__pycache__ \
        --exclude=local.conf \
        -e "$personal_home" -e "$personal_mount" -e "$personal_host" \
        "$ROOT" 2>/dev/null || true)
    personal_hits="${personal_hits//"$ROOT/"}"
fi
if [[ -z "$personal_hits" ]]; then
    pass "Tracked files contain no personal home, mount, or host-name literals"
else
    fail "Tracked files still contain personal host literals: $personal_hits"
fi

# Repository paths must resolve from the checkout, never from a fixed
# home-directory layout: CI clones into a directory named knownstate (or any
# custom name), where that path does not exist. The literals are split so this
# guard cannot match itself.
home_default='$HOME/'"Knownstate"
python_default='Path.home() / '"\"Knownstate\""
approved_fallback='${KNOWNSTATE_ROOT:-$HOME/'"Knownstate}"
if is_work_tree; then
    path_hits=$(git -C "$ROOT" grep -I -n -F \
        -e "$home_default" -e "$python_default" \
        -- lib modules config tests 2>/dev/null || true)
else
    path_hits=$(grep -rnF \
        --exclude-dir=__pycache__ --exclude=local.conf \
        -e "$home_default" -e "$python_default" \
        "$ROOT/lib" "$ROOT/modules" "$ROOT/config" "$ROOT/tests" 2>/dev/null || true)
    path_hits="${path_hits//"$ROOT/"/}"
fi
# An explicit ${KNOWNSTATE_ROOT:-$HOME/Knownstate} fallback is the
# approved portable form; only occurrences outside it are hardcoded.
hardcoded_hits=""
while IFS= read -r path_line; do
    [[ -n "$path_line" ]] || continue
    remaining="${path_line//"$approved_fallback"/}"
    if [[ "$remaining" == *"$home_default"* || "$remaining" == *"$python_default"* ]]; then
        hardcoded_hits+="$path_line"$'\n'
    fi
done <<< "$path_hits"
hardcoded_hits="${hardcoded_hits%$'\n'}"
if [[ -z "$hardcoded_hits" ]]; then
    pass "No hardcoded home-directory repository defaults remain"
else
    fail "Hardcoded home-directory repository defaults remain: $hardcoded_hits"
fi

# v0.9.0 Milestone 3: guided resolve, sanitized bundle, and docs.
help_output=$(bash "$ROOT/knownstate" help 2>/dev/null || true)
if grep -qF 'resolve' <<< "$help_output" \
    && grep -qF 'bundle' <<< "$help_output" \
    && grep -q 'resolve bundle' "$ROOT/scripts/knownstate-completion.bash" \
    && grep -q 'bundle)' "$ROOT/scripts/knownstate-completion.bash" \
    && grep -q 'resolve)' "$ROOT/scripts/knownstate-completion.bash"; then
    pass "resolve and bundle are registered in CLI help and completion"
else
    fail "resolve or bundle is missing from CLI help or completion"
fi

if grep -q 'resolve-info' "$ROOT/modules/resolve/resolve.sh" \
    && grep -q 'resolve-list' "$ROOT/modules/resolve/resolve.sh" \
    && grep -q 'knownstate_source_settings' "$ROOT/modules/resolve/resolve.sh" \
    && grep -qF '[Level 3 — Manual Confirmation Required]' "$ROOT/modules/resolve/resolve.sh" \
    && grep -qF '[Level 4 — Manual Intervention Only]' "$ROOT/modules/resolve/resolve.sh" \
    && grep -qF 'Run this Level %s action now? [y/N]: ' "$ROOT/modules/resolve/resolve.sh" \
    && grep -q '\[ ! -t 0 \]' "$ROOT/modules/resolve/resolve.sh"; then
    pass "resolve enforces the 4-tier boundary, confirmation prompt, and non-interactive refusal"
else
    fail "resolve safety gates or catalog helpers are incomplete"
fi

if grep -q 'bundle_engine.py' "$ROOT/modules/bundle/bundle.sh" \
    && grep -q 'redact-dir' "$ROOT/modules/bundle/bundle.sh" \
    && grep -q 'settings-whitelist' "$ROOT/modules/bundle/bundle.sh" \
    && grep -q 'MANIFEST.txt' "$ROOT/modules/bundle/bundle.sh" \
    && grep -q 'Refusing to overwrite existing file' "$ROOT/modules/bundle/bundle.sh" \
    && ! grep -qE '^[[:space:]]*sudo([[:space:]]|$)' "$ROOT/modules/bundle/bundle.sh" \
    && ! grep -qE '^[[:space:]]*sudo([[:space:]]|$)' "$ROOT/modules/resolve/resolve.sh"; then
    pass "bundle is read-only, sanitizes via the engine, and refuses overwrites"
else
    fail "bundle redaction, manifest, overwrite guard, or no-sudo rule is missing"
fi

if grep -q 'class Redactor' "$ROOT/lib/bundle_engine.py" \
    && grep -q 'SETTINGS_WHITELIST' "$ROOT/lib/bundle_engine.py" \
    && grep -qF '<USER>' "$ROOT/lib/bundle_engine.py" \
    && grep -qF '<HOME>' "$ROOT/lib/bundle_engine.py" \
    && grep -qF '<HOST>' "$ROOT/lib/bundle_engine.py" \
    && grep -qF '<IP_' "$ROOT/lib/bundle_engine.py" \
    && grep -qF '<MAC_' "$ROOT/lib/bundle_engine.py" \
    && grep -qF '<UUID_' "$ROOT/lib/bundle_engine.py"; then
    pass "bundle engine implements deterministic identifier tokens and settings whitelist"
else
    fail "bundle engine redaction tokens or whitelist are missing"
fi

if grep -q 'investigate_command(finding)' "$ROOT/lib/findings_engine.py" \
    && grep -q 'def investigate_command' "$ROOT/lib/findings_engine.py" \
    && grep -q 'TIER_LABELS' "$ROOT/lib/findings_engine.py" \
    && grep -q 'Resolve      :' "$ROOT/lib/findings_engine.py"; then
    pass "findings engine preserves context in commands and labels digest tiers"
else
    fail "context-preserving commands or digest tier labels are missing"
fi

if grep -qF 'knownstate resolve' "$ROOT/README.md" \
    && grep -qF 'knownstate resolve' "$ROOT/GETTING_STARTED.md" \
    && grep -qF 'knownstate bundle' "$ROOT/README.md" \
    && grep -qF 'knownstate bundle' "$ROOT/GETTING_STARTED.md" \
    && grep -qF 'knownstate bundle' "$ROOT/.github/ISSUE_TEMPLATE/bug_report.md" \
    && grep -qF 'modules/resolve/resolve.sh' "$ROOT/AGENTS.md" \
    && grep -qF 'modules/bundle/bundle.sh' "$ROOT/AGENTS.md" \
    && grep -qF 'lib/bundle_engine.py' "$ROOT/AGENTS.md"; then
    pass "Docs cover resolve, bundle, and sanitized issue reporting"
else
    fail "README, GETTING_STARTED, bug report template, or AGENTS.md lacks resolve/bundle docs"
fi

# Sandbox integration: resolve Levels 1-4, non-interactive refusal, exit codes.
resolve_sandbox=$(mktemp -d "/tmp/knownstate_resolve_struct.XXXXXX")
resolve_catalog="$resolve_sandbox/catalog.json"
resolve_marker="$resolve_sandbox/marker.txt"
python3 - "$resolve_catalog" <<'PY'
import json, sys
from pathlib import Path

def finding(fid, severity, title, plain, remediation=None, next_steps=None):
    entry = {
        "category": "test",
        "default_severity": severity,
        "title": title,
        "significance": "Structural suite synthetic finding.",
        "plain_english": plain,
        "diagnostics": ["echo diagnostic"],
    }
    if remediation is not None:
        entry["remediation"] = remediation
    if next_steps is not None:
        entry["next_steps"] = next_steps
    return entry

findings = {
    "KNOWNSTATE_EXPIRED_REPORTS": finding(
        "KNOWNSTATE_EXPIRED_REPORTS", "NOTICE", "Structural level 1",
        "Safe cleanup for {UNIT}.",
        {
            "level": 1,
            "description": "Structural level 1 cleanup",
            "command": 'printf "L1 done\\n" >> "$KNOWNSTATE_STRUCT_MARKER"; echo l1-action',
            "requires_confirm": False,
            "dry_run": None,
            "verify": 'grep -q "L1 done" "$KNOWNSTATE_STRUCT_MARKER" && echo l1-verified',
            "what_it_does": "Runs the structural level 1 test cleanup.",
            "why_safe": "It only writes inside the structural test sandbox.",
        },
        ["Check {UNIT} first.", "Run only the sandbox cleanup."],
    ),
    "KNOWNSTATE_APT_CACHE_LARGE": finding(
        "KNOWNSTATE_APT_CACHE_LARGE", "NOTICE", "Structural level 2",
        "Previewed cleanup for {UNIT}.",
        {
            "level": 2,
            "description": "Structural level 2 cleanup",
            "command": 'printf "L2 done\\n" >> "$KNOWNSTATE_STRUCT_MARKER"; echo l2-action',
            "requires_confirm": True,
            "dry_run": "echo l2-preview",
            "verify": 'grep -q "L2 done" "$KNOWNSTATE_STRUCT_MARKER" && echo l2-verified',
            "what_it_does": "Runs the structural level 2 test cleanup.",
            "why_safe": "It only writes inside the structural test sandbox.",
        },
        ["Preview the cleanup for {UNIT}.", "Confirm after reading the preview."],
    ),
    "KNOWNSTATE_SERVICE_FAILURE": finding(
        "KNOWNSTATE_SERVICE_FAILURE", "WARN", "Structural level 3",
        "Manual repair for {UNIT}.",
        {
            "level": 3,
            "description": "Structural level 3 repair",
            "command": "echo l3-repair {UNIT}",
            "requires_confirm": True,
            "dry_run": "echo l3-preview",
            "verify": "echo l3-verify",
            "what_it_does": "Prints the structural manual repair command.",
            "why_safe": "Nothing runs until you copy the command yourself.",
        },
        ["Read the logs for {UNIT}.", "Copy the repair command when ready."],
    ),
    "KNOWNSTATE_RO_MOUNT_DETECTED": finding(
        "KNOWNSTATE_RO_MOUNT_DETECTED", "CRITICAL", "Structural level 4",
        "Manual guidance only for {UNIT}.",
        {
            "level": 4,
            "description": "Structural level 4 manual step",
            "guidance": "Review {UNIT} by hand.",
            "requires_confirm": True,
            "dry_run": None,
            "verify": "echo l4-verify",
            "what_it_does": "Explains the manual review for the read-only mount.",
            "why_safe": "It changes nothing automatically and keeps manual control.",
        },
        ["Back up data for {UNIT}.", "Do not automate the manual repair."],
    ),
    "KNOWNSTATE_CRASH_DUMPS_FOUND": finding(
        "KNOWNSTATE_CRASH_DUMPS_FOUND", "NOTICE", "Structural no-fix finding",
        "No automated fix exists.",
        None,
        ["Structural no-fix step one.", "Structural no-fix step two."],
    ),
    "KNOWNSTATE_FIRMWARE_BIOS": finding(
        "KNOWNSTATE_FIRMWARE_BIOS", "INFO", "Structural info finding",
        "Optional information for {UNIT}.",
        None,
        ["Structural optional step for {UNIT}.", "Read it when convenient."],
    ),
}
payload = {
    "schema_version": "1.2",
    "placeholder_schema": {"allowed": ["UNIT", "SCOPE_FLAG"]},
    "findings": findings,
}
Path(sys.argv[1]).write_text(json.dumps(payload, indent=2), encoding="utf-8")
PY

structure_pty() {
    local answer="$1"
    shift
    python3 - "$answer" "$@" <<'PY'
import os, pty, subprocess, sys

answer = sys.argv[1]
command = sys.argv[2:]
master, slave = pty.openpty()
process = subprocess.Popen(
    command,
    stdin=slave,
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    text=True,
)
os.close(slave)
try:
    os.write(master, (answer + "\n").encode())
except OSError:
    pass
output, _ = process.communicate(timeout=30)
os.close(master)
sys.stdout.write(output)
sys.exit(process.returncode)
PY
}

local_resolve_env=(
    "KNOWNSTATE_CATALOG_FILE=$resolve_catalog"
    "KNOWNSTATE_REPORTS_DIR=$resolve_sandbox/reports"
    "KNOWNSTATE_LOG_FILE=$resolve_sandbox/logs/knownstate.log"
    "KNOWNSTATE_LAST_SEEN_FILE=$resolve_sandbox/last_seen"
    "KNOWNSTATE_STRUCT_MARKER=$resolve_marker"
)
resolve_status=0
resolve_out=$(env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve \
    KNOWNSTATE_EXPIRED_REPORTS UNIT=demo.service < /dev/null 2>&1) || resolve_status=$?
resolve_out2=$(env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve \
    KNOWNSTATE_APT_CACHE_LARGE UNIT=demo.service < /dev/null 2>&1) || true
if (( resolve_status == 0 )) && [[ ! -e "$resolve_marker" ]] \
    && [[ "$resolve_out" == *"How to Fix / Next Steps:"* ]] \
    && [[ "$resolve_out" == *"What it does :"* ]] \
    && [[ "$resolve_out" == *"Why it's safe:"* ]] \
    && [[ "$resolve_out" == *"not a terminal"* ]] \
    && [[ "$resolve_out2" == *"l2-preview"* ]] \
    && [[ "$resolve_out2" == *"What it does :"*"Dry-run preview:"* ]] \
    && [[ "$resolve_out2" == *"Why it's safe:"*"Dry-run preview:"* ]] \
    && [[ "$resolve_out2" == *"not a terminal"* ]]; then
    pass "resolve Levels 1-2 preview and refuse non-interactive stdin without acting"
else
    fail "resolve non-interactive refusal failed (exit $resolve_status)"
fi

resolve_n_status=0
resolve_n=$(structure_pty "n" env "${local_resolve_env[@]}" \
    bash "$ROOT/knownstate" resolve KNOWNSTATE_APT_CACHE_LARGE UNIT=demo.service 2>&1) || resolve_n_status=$?
resolve_y1_status=0
resolve_y1=$(structure_pty "y" env "${local_resolve_env[@]}" \
    bash "$ROOT/knownstate" resolve KNOWNSTATE_EXPIRED_REPORTS UNIT=demo.service 2>&1) || resolve_y1_status=$?
resolve_y2_status=0
resolve_y2=$(structure_pty "y" env "${local_resolve_env[@]}" \
    bash "$ROOT/knownstate" resolve KNOWNSTATE_APT_CACHE_LARGE UNIT=demo.service 2>&1) || resolve_y2_status=$?
if (( resolve_n_status == 0 && resolve_y1_status == 0 && resolve_y2_status == 0 )) \
    && [[ "$resolve_n" == *"Run this Level 2 action now? [y/N]: "* ]] \
    && [[ "$resolve_n" == *"Cancelled"* ]] \
    && [[ "$resolve_y1" == *"Verification passed."* ]] \
    && [[ "$resolve_y2" == *"Verification passed."* ]] \
    && grep -q 'L1 done' "$resolve_marker" 2>/dev/null \
    && grep -q 'L2 done' "$resolve_marker" 2>/dev/null; then
    pass "resolve Levels 1-2 prompt, cancel on N, and execute plus verify on y"
else
    fail "resolve interactive Level 1-2 behavior failed"
fi

rm -f -- "$resolve_marker"
resolve_l3_status=0
resolve_l3=$(env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve \
    KNOWNSTATE_SERVICE_FAILURE UNIT=manual.service < /dev/null 2>&1) || resolve_l3_status=$?
resolve_l4_status=0
resolve_l4=$(env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve \
    KNOWNSTATE_RO_MOUNT_DETECTED UNIT=manual.service < /dev/null 2>&1) || resolve_l4_status=$?
if (( resolve_l3_status == 0 && resolve_l4_status == 0 )) \
    && [[ "$resolve_l3" == *"How to Fix / Next Steps:"* ]] \
    && [[ "$resolve_l3" == *"What it does :"*"[Level 3 — Manual Confirmation Required]"* ]] \
    && [[ "$resolve_l3" == *"Why it's safe:"*"[Level 3 — Manual Confirmation Required]"* ]] \
    && [[ "$resolve_l3" == *"l3-preview"* ]] \
    && [[ "$resolve_l3" == *"[Level 3 — Manual Confirmation Required]"* ]] \
    && [[ "$resolve_l3" == *"Repair : echo l3-repair manual.service"* ]] \
    && [[ "$resolve_l3" == *"Verify : echo l3-verify"* ]] \
    && [[ "$resolve_l4" == *"How to Fix / Next Steps:"* ]] \
    && [[ "$resolve_l4" == *"[Level 4 — Manual Intervention Only]"* ]] \
    && [[ "$resolve_l4" == *"What to do   :"* ]] \
    && [[ "$resolve_l4" == *"Why to be careful:"* ]] \
    && [[ "$resolve_l4" == *"Review manual.service by hand."* ]] \
    && [[ ! -e "$resolve_marker" ]]; then
    pass "resolve Level 3 previews manual commands and Level 4 prints guidance only"
else
    fail "resolve Level 3 or Level 4 behavior failed"
fi

resolve_nofix_status=0
resolve_nofix=$(env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve \
    KNOWNSTATE_CRASH_DUMPS_FOUND < /dev/null 2>&1) || resolve_nofix_status=$?
resolve_info_status=0
resolve_info=$(env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve \
    KNOWNSTATE_FIRMWARE_BIOS UNIT=demo.service < /dev/null 2>&1) || resolve_info_status=$?
resolve_tip_status=0
resolve_tip=$(env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve \
    KNOWNSTATE_SERVICE_FAILURE < /dev/null 2>&1) || resolve_tip_status=$?
if (( resolve_nofix_status == 0 && resolve_info_status == 0 && resolve_tip_status == 0 )) \
    && [[ "$resolve_nofix" == *"No automated remediation is defined"* ]] \
    && [[ "$resolve_nofix" == *"How to Fix / Next Steps:"* ]] \
    && [[ "$resolve_nofix" == *"Structural no-fix step one."* ]] \
    && [[ "$resolve_info" == *"What You Can Do (Optional):"* ]] \
    && [[ "$resolve_info" == *"Structural optional step for demo.service."* ]] \
    && [[ "$resolve_tip" == *"Tip: pass context like UNIT=apport.service or MOUNT=/home"* ]]; then
    pass "resolve shows no-remediation and optional INFO playbooks plus placeholder tips"
else
    fail "resolve playbook rendering or placeholder tip failed"
fi

resolve_unknown=0
env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve \
    KNOWNSTATE_NOT_IN_CATALOG < /dev/null >/dev/null 2>&1 || resolve_unknown=$?
resolve_bad_option=0
env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve --bogus \
    < /dev/null >/dev/null 2>&1 || resolve_bad_option=$?
resolve_bad_arg=0
env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve \
    KNOWNSTATE_EXPIRED_REPORTS badarg < /dev/null >/dev/null 2>&1 || resolve_bad_arg=$?
resolve_help=0
env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve --help \
    < /dev/null >/dev/null 2>&1 || resolve_help=$?
if (( resolve_unknown == 1 && resolve_bad_option == 2 \
    && resolve_bad_arg == 2 && resolve_help == 0 )); then
    pass "resolve exits 1 for unknown IDs, 2 for invalid usage, and 0 for help"
else
    fail "resolve exit-code contract is broken"
fi

mkdir -p "$resolve_sandbox/reports"
cat > "$resolve_sandbox/reports/overview_20260101_000000.txt" <<'REPORT'
KNOWNSTATE OVERVIEW
PRIORITY FINDINGS
  - [WARN] KNOWNSTATE_SERVICE_FAILURE [ACTIONABLE] (test) Synthetic level 3
  - [CRITICAL] KNOWNSTATE_RO_MOUNT_DETECTED [ACTIONABLE] (test) Synthetic level 4
  - [NOTICE] KNOWNSTATE_EXPIRED_REPORTS [ACTIONABLE] (test) Synthetic level 1
DIAGNOSTIC ACTIONS
[WARN] KNOWNSTATE_SERVICE_FAILURE [ACTIONABLE] (test)
  Resolve      : knownstate resolve KNOWNSTATE_SERVICE_FAILURE UNIT=manual.service
REPORT
resolve_list_status=0
resolve_list_out=$(env "${local_resolve_env[@]}" bash "$ROOT/knownstate" resolve \
    < /dev/null 2>&1) || resolve_list_status=$?
if (( resolve_list_status == 0 )) \
    && [[ "$resolve_list_out" == *"knownstate resolve KNOWNSTATE_SERVICE_FAILURE UNIT=manual.service"* ]] \
    && [[ "$resolve_list_out" == *"[Level 4 — manual guidance only]"* ]] \
    && [[ "$resolve_list_out" == *"[Level 3 — review & manual confirm]"* ]] \
    && [[ "$resolve_list_out" == *"[Level 1]"* ]]; then
    pass "resolve lists active findings with tiers and exact commands"
else
    fail "resolve active-finding listing failed (exit $resolve_list_status)"
fi
rm -rf -- "$resolve_sandbox"

# Sandbox integration: bundle archive creation and redaction via the default path.
bundle_sandbox=$(mktemp -d "/tmp/knownstate_bundle_struct.XXXXXX")
bundle_home="$bundle_sandbox/home"
bundle_config="$bundle_sandbox/config"
bundle_modules="$bundle_sandbox/modules"
bundle_extract="$bundle_sandbox/extract"
mkdir -p "$bundle_home" "$bundle_config" "$bundle_sandbox/reports" \
    "$bundle_sandbox/notify" "$bundle_sandbox/snapshots" \
    "$bundle_sandbox/logs" "$bundle_extract"
cp "$ROOT/config/settings.conf" "$bundle_config/settings.conf"
cat > "$bundle_config/local.conf" <<'EOF'
DISK_WARN_PERCENT=70
TIMER_INTERVAL_HEALTH="hourly"
BUNDLE_STRUCT_SECRET=do-not-leak
EOF

for module in health/health_check.sh boot/boot_audit.sh \
    network/network_audit.sh storage/storage_audit.sh \
    security/security_audit.sh packages/package_audit.sh \
    maintenance/maintenance_audit.sh hardware/hardware_audit.sh \
    diagnostics/diagnostics.sh; do
    mkdir -p -- "$bundle_modules/$(dirname -- "$module")"
    cat > "$bundle_modules/$module" <<'SH'
#!/usr/bin/env bash
printf '[PASS] Structural bundle module ok\n'
SH
done
cat > "$bundle_modules/health/health_check.sh" <<'SH'
#!/usr/bin/env bash
printf '[PASS] Structural bundle health check\n'
printf 'user=%s home=%s host=%s\n' "${USER:-}" "${HOME:-}" "$(hostname)"
printf 'ip=203.0.113.42 ipv6=2001:db8::5 loop=127.0.0.1 loop6=::1\n'
printf 'mac=AA:BB:CC:DD:EE:FF\n'
printf 'uuid=12345678-1234-5678-1234-567812345678\n'
printf 'disk=/dev/disk/by-uuid/12345678-1234-5678-1234-567812345678\n'
SH

local_bundle_env=(
    "USER=structuraluser"
    "LOGNAME=structuraluser"
    "HOME=$bundle_home"
    "KNOWNSTATE_SETTINGS_FILE=$bundle_config/settings.conf"
    "KNOWNSTATE_OVERVIEW_MODULE_ROOT=$bundle_modules"
    "KNOWNSTATE_REPORTS_DIR=$bundle_sandbox/reports"
    "KNOWNSTATE_NOTIFY_STATE_DIR=$bundle_sandbox/notify"
    "KNOWNSTATE_SNAPSHOT_DIR=$bundle_sandbox/snapshots"
    "KNOWNSTATE_LOG_DIR=$bundle_sandbox/logs"
    "KNOWNSTATE_LOG_FILE=$bundle_sandbox/logs/knownstate.log"
    "KNOWNSTATE_LAST_SEEN_FILE=$bundle_sandbox/last_seen"
)
bundle_status=0
bundle_out=$(env "${local_bundle_env[@]}" bash "$ROOT/knownstate" bundle \
    < /dev/null 2>&1) || bundle_status=$?
bundle_file=$(ls -1t "$bundle_sandbox/reports"/knownstate_bundle_*.tar.gz 2>/dev/null | head -n 1 || true)
bundle_probe="missing"
if (( bundle_status == 0 )) && [[ -n "$bundle_file" ]] \
    && [[ "$(basename -- "$bundle_file")" =~ ^knownstate_bundle_[0-9]{8}_[0-9]{6}\.tar\.gz$ ]]; then
    tar -xzf "$bundle_file" -C "$bundle_extract" 2>/dev/null || true
    bundle_probe=$(python3 - "$bundle_extract" "$bundle_home" "$(hostname)" \
        "$(hostname -f 2>/dev/null || hostname)" <<'PY'
import json, sys
from pathlib import Path

root = Path(sys.argv[1])
home = sys.argv[2]
hosts = [
    h for h in sys.argv[3:5]
    if h and h.lower() not in ("localhost", "localhost.localdomain")
]
texts = {
    path.name: path.read_text(encoding="utf-8", errors="replace")
    for path in sorted(root.iterdir()) if path.is_file()
}
manifest = texts.get("MANIFEST.txt", "")
collected = "\n".join(
    value for name, value in texts.items() if name != "MANIFEST.txt"
)
try:
    json.loads(texts.get("overview.json", ""))
    json_ok = True
except ValueError:
    json_ok = False
forbidden = [
    "structuraluser",
    home,
    *hosts,
    "203.0.113.42",
    "2001:db8::5",
    "AA:BB:CC:DD:EE:FF",
    "12345678-1234-5678-1234-567812345678",
    "do-not-leak",
    "BUNDLE_STRUCT_SECRET",
]
checks = [
    json_ok,
    all(
        name in manifest
        for name in (
            "version.txt", "doctor.txt", "timer_status.txt",
            "overview.json", "overview_report.txt", "settings.txt",
            "MANIFEST.txt",
        )
    ),
    all(rule in manifest for rule in ("<USER>", "<HOME>", "<HOST>", "<IP_N>", "<MAC_N>", "<UUID_N>")),
    all(secret not in collected for secret in forbidden),
    "<USER>" in collected and "<HOME>" in collected and "<HOST>" in collected,
    "<IP_1>" in collected and "<MAC_1>" in collected and "<UUID_1>" in collected,
    "127.0.0.1" in collected and "::1" in collected,
    "DISK_WARN_PERCENT=70" in texts.get("settings.txt", ""),
    "TIMER_INTERVAL_HEALTH=hourly" in texts.get("settings.txt", ""),
]
print("ok" if all(checks) else "bad:" + ",".join(
    str(i) for i, value in enumerate(checks) if not value
))
PY
)
fi
if (( bundle_status == 0 )) && [[ "$bundle_probe" == "ok" ]]; then
    pass "bundle writes the default reports archive with redacted identifiers and manifest"
else
    fail "bundle archive creation or redaction failed (exit $bundle_status, probe: $bundle_probe)"
fi
bundle_bad=0
env "${local_bundle_env[@]}" bash "$ROOT/knownstate" bundle --bogus \
    < /dev/null >/dev/null 2>&1 || bundle_bad=$?
bundle_help=0
env "${local_bundle_env[@]}" bash "$ROOT/knownstate" bundle --help \
    < /dev/null >/dev/null 2>&1 || bundle_help=$?
if (( bundle_bad == 2 && bundle_help == 0 )); then
    pass "bundle rejects invalid usage with exit 2 and help exits 0"
else
    fail "bundle usage exit codes are wrong (bad=$bundle_bad help=$bundle_help)"
fi
rm -rf -- "$bundle_sandbox"

# v0.9.0 Milestone 4 — speedups, all-mount health, PSI/reboot packages,
# listener/autostart drift, auto-upgrades, and backup freshness.
if grep -q '^MOUNT_IGNORE_PATTERNS="/snap/\*"$' "$ROOT/config/settings.conf" \
    && grep -q '^PSI_CPU_WARN_AVG10=20$' "$ROOT/config/settings.conf" \
    && grep -q '^PSI_CPU_WARN_AVG60=10$' "$ROOT/config/settings.conf" \
    && grep -q '^PSI_MEMORY_WARN_AVG10=10$' "$ROOT/config/settings.conf" \
    && grep -q '^PSI_MEMORY_WARN_AVG60=5$' "$ROOT/config/settings.conf" \
    && grep -q '^PSI_IO_WARN_AVG10=20$' "$ROOT/config/settings.conf" \
    && grep -q '^PSI_IO_WARN_AVG60=10$' "$ROOT/config/settings.conf" \
    && grep -q '^BACKUP_EXPECT_DIR=""$' "$ROOT/config/settings.conf" \
    && grep -q '^BACKUP_MAX_AGE_DAYS=7$' "$ROOT/config/settings.conf"; then
    pass "settings.conf defines the MOUNT_IGNORE_PATTERNS, PSI, and BACKUP defaults"
else
    fail "settings.conf is missing one or more Milestone 4 settings"
fi

if grep -q 'MOUNT_IGNORE_PATTERNS' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'is_pseudo_fstype' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'squashfs|iso9660' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'df -P -T -i' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'KNOWNSTATE_DISK_MOUNT_WARN' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'KNOWNSTATE_DISK_MOUNT_CRITICAL' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'KNOWNSTATE_INODE_MOUNT_WARN' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'KNOWNSTATE_INODE_MOUNT_CRITICAL' "$ROOT/modules/health/health_check.sh"; then
    pass "health checks all real local mounts and skips pseudo/read-only filesystems"
else
    fail "health all-mount disk/inode checks or mount filters are missing"
fi

if grep -q 'KNOWNSTATE_PROC_PRESSURE_DIR' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'PSI_CPU_WARN_AVG10' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'PSI_MEMORY_WARN_AVG60' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'PSI_IO_WARN_AVG60' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'KNOWNSTATE_PSI_UNAVAILABLE' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'KNOWNSTATE_REBOOT_PKGS_FILE' "$ROOT/modules/health/health_check.sh" \
    && grep -q 'reboot-required.pkgs' "$ROOT/modules/health/health_check.sh"; then
    pass "health reads PSI thresholds with an INFO fallback and reboot package names"
else
    fail "PSI or reboot-required package handling is missing"
fi

if grep -q 'PSI_CPU_WARN_AVG10' "$ROOT/modules/doctor/doctor.sh" \
    && grep -q 'BACKUP_MAX_AGE_DAYS' "$ROOT/modules/doctor/doctor.sh" \
    && grep -q 'PSI_CPU_WARN_AVG60' "$ROOT/config/settings.conf" \
    && grep -q 'BACKUP_EXPECT_DIR' "$ROOT/lib/bundle_engine.py"; then
    pass "doctor validates the new PSI/BACKUP settings and bundle whitelist includes them"
else
    fail "doctor or bundle whitelist does not cover the new settings"
fi

if python3 - "$ROOT/config/diagnostic_catalog.json" <<'PY'
import json, sys

catalog = json.load(open(sys.argv[1], encoding="utf-8"))["findings"]
required = [
    "KNOWNSTATE_DISK_MOUNTS_OK",
    "KNOWNSTATE_DISK_MOUNT_WARN",
    "KNOWNSTATE_DISK_MOUNT_CRITICAL",
    "KNOWNSTATE_INODE_MOUNTS_OK",
    "KNOWNSTATE_INODE_MOUNT_WARN",
    "KNOWNSTATE_INODE_MOUNT_CRITICAL",
    "KNOWNSTATE_PSI_PRESSURE",
    "KNOWNSTATE_PSI_OK",
    "KNOWNSTATE_PSI_UNAVAILABLE",
    "KNOWNSTATE_NET_LISTENERS_BASELINE",
    "KNOWNSTATE_NET_NEW_LISTENER",
    "KNOWNSTATE_NET_LISTENERS_OK",
    "KNOWNSTATE_SECURITY_AUTO_UPGRADES_OK",
    "KNOWNSTATE_SECURITY_AUTO_UPGRADES_DISABLED",
    "KNOWNSTATE_SECURITY_BACKUP_NOT_CONFIGURED",
    "KNOWNSTATE_SECURITY_BACKUP_FRESH",
    "KNOWNSTATE_SECURITY_BACKUP_STALE",
    "KNOWNSTATE_SECURITY_BACKUP_MISSING",
]
missing = [
    fid for fid in required
    if fid not in catalog
    or not (isinstance(catalog[fid].get("plain_english"), str) and catalog[fid]["plain_english"].strip())
]
raise SystemExit(1 if missing else 0)
PY
then
    pass "All 18 new mount/PSI/listener/security findings are registered with plain_english"
else
    fail "One or more new findings are missing from the catalog or lack plain_english"
fi

if grep -q '^PREFIX_HASH_SIZE = 4 \* 1024' "$ROOT/modules/storage/duplicate_scan.py" \
    && grep -q 'def calculate_prefix_sha256' "$ROOT/modules/storage/duplicate_scan.py" \
    && grep -q 'prefix_groups' "$ROOT/modules/storage/duplicate_scan.py" \
    && grep -q 'calculate_sha256(filepath)' "$ROOT/modules/storage/duplicate_scan.py"; then
    pass "duplicate scan uses a 4 KiB prefix hash filter before full SHA-256"
else
    fail "duplicate scan prefix-hash fast path is missing"
fi

if [[ "$(grep -c 'dpkg-query -f' "$ROOT/modules/packages/package_audit.sh")" -eq 1 ]] \
    && grep -q 'load_dpkg_status' "$ROOT/modules/packages/package_audit.sh" \
    && grep -q 'DPKG_QUERY_LOADED' "$ROOT/modules/packages/package_audit.sh" \
    && grep -q 'broken_dpkg_records' "$ROOT/modules/packages/package_audit.sh" \
    && grep -q 'count_installed_deb_packages' "$ROOT/modules/packages/package_audit.sh"; then
    pass "package audit shares one dpkg-query -W output across checks and counting"
else
    fail "package audit still invokes dpkg-query more than once or lacks the cache"
fi

if [[ "$(grep -c 'find "$HOME" -xdev' "$ROOT/modules/storage/storage_audit.sh")" -eq 1 ]] \
    && [[ "$(grep -c 'load_home_scan' "$ROOT/modules/storage/storage_audit.sh")" -ge 4 ]] \
    && grep -q 'HOME_SCAN_DATA' "$ROOT/modules/storage/storage_audit.sh" \
    && grep -q 'KNOWNSTATE_REPORTS_DIR' "$ROOT/modules/storage/storage_audit.sh"; then
    pass "storage audit walks HOME once and reuses the shared scan data"
else
    fail "storage audit still performs redundant HOME scans"
fi

if grep -q '"du", "-sm"' "$ROOT/lib/baseline_engine.py" \
    && grep -q 'shutil.which("du")' "$ROOT/lib/baseline_engine.py" \
    && grep -q 'def parse_failed_units' "$ROOT/lib/baseline_engine.py" \
    && grep -q 'def collect_failed_units' "$ROOT/lib/baseline_engine.py"; then
    pass "baseline engine uses du -sm with fallback and shares failed-unit parsing"
else
    fail "baseline engine du fast path or shared failed-unit helper is missing"
fi

if grep -q 'timeout 5 getent hosts ubuntu.com' "$ROOT/modules/network/network_audit.sh" \
    && grep -q 'dns_lookup_ok' "$ROOT/modules/network/network_audit.sh" \
    && grep -q 'KNOWNSTATE_NET_DNS_FAILED' "$ROOT/modules/network/network_audit.sh" \
    && grep -q 'check_listener_drift' "$ROOT/modules/network/network_audit.sh" \
    && grep -q 'network-drift --stdin' "$ROOT/modules/network/network_audit.sh"; then
    pass "network audit bounds DNS lookups with timeout 5 and checks listener drift"
else
    fail "network DNS timeout or listener drift wiring is missing"
fi

if grep -q 'network_baseline.json' "$ROOT/lib/drift_engine.py" \
    && grep -q 'def collect_autostart' "$ROOT/lib/drift_engine.py" \
    && grep -q 'def collect_user_timers' "$ROOT/lib/drift_engine.py" \
    && grep -q 'def parse_external_listeners' "$ROOT/lib/drift_engine.py" \
    && grep -q 'def analyze_network_listeners' "$ROOT/lib/drift_engine.py" \
    && grep -q 'Autostart Added' "$ROOT/lib/drift_engine.py" \
    && grep -q 'User Timers Added' "$ROOT/lib/drift_engine.py"; then
    pass "drift engine tracks external listeners, autostart entries, and user timers"
else
    fail "network/autostart/user-timer drift support is missing"
fi

if grep -q 'check_auto_upgrades' "$ROOT/modules/security/security_audit.sh" \
    && grep -q '20auto-upgrades' "$ROOT/modules/security/security_audit.sh" \
    && grep -q 'KNOWNSTATE_AUTO_UPGRADES_FILE' "$ROOT/modules/security/security_audit.sh" \
    && grep -q 'check_backup_freshness' "$ROOT/modules/security/security_audit.sh" \
    && grep -q 'BACKUP_EXPECT_DIR' "$ROOT/modules/security/security_audit.sh" \
    && grep -q 'BACKUP_MAX_AGE_DAYS' "$ROOT/modules/security/security_audit.sh"; then
    pass "security audit checks auto-upgrades and backup freshness read-only"
else
    fail "security auto-upgrades or backup freshness checks are missing"
fi

if grep -q 'test_prefix_hash_filters_before_full_sha256' "$ROOT/tests/test_engines.py" \
    && grep -q 'test_network_listener_drift_baseline_and_new_listener' "$ROOT/tests/test_engines.py" \
    && grep -q 'test_autostart_and_user_timers_are_collected_and_drifted' "$ROOT/tests/test_engines.py" \
    && grep -q 'test_get_dir_mb_uses_du_and_falls_back' "$ROOT/tests/test_engines.py" \
    && grep -q 'test_failed_units_share_system_and_user_parsing' "$ROOT/tests/test_engines.py" \
    && grep -q 'test_v090_speed_and_audits' "$ROOT/modules/selftest/selftest.sh"; then
    pass "engine unit tests and selftest section 32 cover the Milestone 4 changes"
else
    fail "Milestone 4 unit or sandbox test coverage is missing"
fi

if grep -q 'v0.9.0 Milestone 4' "$ROOT/PROGRESS.md" \
    && grep -q 'MOUNT_IGNORE_PATTERNS' "$ROOT/README.md" \
    && grep -q 'PSI' "$ROOT/README.md" \
    && grep -q 'BACKUP_EXPECT_DIR' "$ROOT/GETTING_STARTED.md" \
    && grep -q 'v0.9.0 Milestone 4' "$ROOT/AGENTS.md"; then
    pass "Milestone 4 docs cover the new checks, settings, and progress checkpoint"
else
    fail "Milestone 4 documentation updates are incomplete"
fi

# Final results.
printf '\n%s\n' "============================================================"
printf 'PASSED: %d\n' "$PASS"
printf 'FAILED: %d\n' "$FAIL"

if (( FAIL == 0 )); then
    printf '\nALL STRUCTURAL TESTS PASSED.\n'
    exit 0
else
    printf '\nSTRUCTURAL TESTS FAILED.\n'
    exit 1
fi
