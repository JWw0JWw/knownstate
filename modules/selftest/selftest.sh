#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Toolkit Self-Test & Integrity Verification
# File: modules/selftest/selftest.sh
# Version: 0.9.0
# Verifies syntax, catalog integrity, and findings engine logic
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

# Keep every report/notification artifact in a sandbox. Automatic retention
# runs during module tests and must never prune the user's live reports.
KNOWNSTATE_REPORTS_DIR=$(mktemp -d "/tmp/knownstate_selftest_reports.XXXXXX")
KNOWNSTATE_NOTIFY_STATE_DIR=$(mktemp -d "/tmp/knownstate_selftest_notify.XXXXXX")
KNOWNSTATE_LOG_FILE="$KNOWNSTATE_NOTIFY_STATE_DIR/knownstate.log"
export KNOWNSTATE_REPORTS_DIR KNOWNSTATE_NOTIFY_STATE_DIR
# Tests reassign these variables while exercising sandboxes, so the cleanup
# trap must hold its own copies or it deletes the wrong (or no) directories.
SELFTEST_SANDBOX_REPORTS="$KNOWNSTATE_REPORTS_DIR"
SELFTEST_SANDBOX_NOTIFY="$KNOWNSTATE_NOTIFY_STATE_DIR"
trap 'rm -rf -- "$SELFTEST_SANDBOX_REPORTS" "$SELFTEST_SANDBOX_NOTIFY"' EXIT

PASS_COUNT=0
FAIL_COUNT=0

record_pass() {
    success "$1"
    ((PASS_COUNT += 1))
}

record_fail() {
    error "$1"
    ((FAIL_COUNT += 1))
}

# True only when KNOWNSTATE_ROOT is itself the work-tree top level. A source
# extract nested inside an unrelated repository answers `--is-inside-work-tree`
# but is not that repository, and its empty `git ls-files` would prune every
# mirror.
is_work_tree() {
    local toplevel

    toplevel=$(git -C "$KNOWNSTATE_ROOT" rev-parse --show-toplevel 2>/dev/null) || return 1
    [[ -n "$toplevel" ]] || return 1
    [[ "$toplevel" == "$(cd -- "$KNOWNSTATE_ROOT" && pwd -P)" ]]
}

# ------------------------------------------------------------
# 1. Core file and executable checks
# ------------------------------------------------------------

test_core_files() {
    section "1. Core Files & Executables"

    local -a required_files=(
        "$KNOWNSTATE_ROOT/knownstate"
        "$KNOWNSTATE_ROOT/lib/common.sh"
        "$KNOWNSTATE_ROOT/lib/findings_engine.py"
        "$KNOWNSTATE_ROOT/lib/bundle_engine.py"
        "$KNOWNSTATE_ROOT/modules/resolve/resolve.sh"
        "$KNOWNSTATE_ROOT/modules/bundle/bundle.sh"
        "$KNOWNSTATE_ROOT/config/settings.conf"
        "$KNOWNSTATE_ROOT/config/diagnostic_catalog.json"
        "$KNOWNSTATE_ROOT/CHANGELOG.md"
        "$KNOWNSTATE_ROOT/modules/whats_new/whats_new.sh"
        "$KNOWNSTATE_ROOT/scripts/sync_md_mirror.sh"
    )

    local f
    for f in "${required_files[@]}"; do
        if [[ -f "$f" ]]; then
            record_pass "Found: ${f#$KNOWNSTATE_ROOT/}"
        else
            record_fail "Missing required file: ${f#$KNOWNSTATE_ROOT/}"
        fi
    done

    if [[ -x "$KNOWNSTATE_ROOT/knownstate" ]]; then
        record_pass "knownstate entrypoint is executable"
    else
        record_fail "knownstate entrypoint is not executable"
    fi
}

# ------------------------------------------------------------
# 2. Shell and Python syntax checks
# ------------------------------------------------------------

test_code_syntax() {
    section "2. Shell & Python Syntax Verification"

    local sh_file
    while IFS= read -r sh_file; do
        if bash -n "$sh_file" 2>/dev/null; then
            record_pass "Bash syntax OK: ${sh_file#$KNOWNSTATE_ROOT/}"
        else
            record_fail "Bash syntax ERROR: ${sh_file#$KNOWNSTATE_ROOT/}"
        fi
    done < <(find "$KNOWNSTATE_ROOT" -maxdepth 3 \( -name '*.sh' -o -name 'knownstate' \) -type f | sort)

    local py_file
    while IFS= read -r py_file; do
        if python3 -m py_compile "$py_file" 2>/dev/null; then
            record_pass "Python syntax OK: ${py_file#$KNOWNSTATE_ROOT/}"
        else
            record_fail "Python syntax ERROR: ${py_file#$KNOWNSTATE_ROOT/}"
        fi
    done < <(find "$KNOWNSTATE_ROOT" -maxdepth 3 -name '*.py' -type f | sort)
}

# ------------------------------------------------------------
# 3. Diagnostic catalog and cross-reference verification
# ------------------------------------------------------------

test_catalog_integrity() {
    section "3. Diagnostic Catalog & ID Cross-Reference"

    if python3 "$KNOWNSTATE_FINDINGS_ENGINE" validate-catalog "$KNOWNSTATE_CATALOG_FILE" >/dev/null 2>&1; then
        record_pass "Diagnostic catalog JSON schema is valid"
    else
        record_fail "Diagnostic catalog JSON validation failed"
        return
    fi

    local missing_ids
    missing_ids=$(python3 - "$KNOWNSTATE_ROOT" "$KNOWNSTATE_CATALOG_FILE" <<'PY'
import json, re, sys
from pathlib import Path

root = Path(sys.argv[1])
catalog = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8")).get("findings", {})
pattern = re.compile(r'"(KNOWNSTATE_[A-Z0-9_]+)"')
missing = set()

for path in root.rglob("*.sh"):
    if "selftest" in path.parts:
        continue
    for match in pattern.findall(path.read_text(encoding="utf-8")):
        if match != "KNOWNSTATE_UNCLASSIFIED" and match not in catalog:
            missing.add(f"{match} ({path.relative_to(root)})")

for item in sorted(missing):
    print(item)
PY
)


    if [[ -z "$missing_ids" ]]; then
        record_pass "All module finding IDs are registered in diagnostic_catalog.json"
    else
        record_fail "Unregistered finding IDs found in modules:"
        printf '%s\n' "$missing_ids"
    fi

    local declared_placeholders
    declared_placeholders=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" \
        list-placeholders "$KNOWNSTATE_CATALOG_FILE" 2>/dev/null | tr '\n' ' ' || true)
    if [[ -n "$declared_placeholders" ]]; then
        record_pass "Catalog placeholder schema declares: ${declared_placeholders% }"
    else
        record_fail "Catalog placeholder schema is missing or empty"
    fi

    local tmp_catalog
    tmp_catalog=$(mktemp "/tmp/knownstate_catalog.XXXXXX")
    python3 - "$KNOWNSTATE_CATALOG_FILE" "$tmp_catalog" <<'PY'
import json, sys
from pathlib import Path

source = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
first_id = next(iter(source["findings"]))
source["findings"][first_id].setdefault("diagnostics", []).append(
    "echo {UNDECLARED_PLACEHOLDER_CHECK}"
)
Path(sys.argv[2]).write_text(json.dumps(source), encoding="utf-8")
PY

    if python3 "$KNOWNSTATE_FINDINGS_ENGINE" validate-catalog "$tmp_catalog" >/dev/null 2>&1; then
        record_fail "Catalog validation accepted an undeclared {PLACEHOLDER}"
    else
        record_pass "Catalog validation rejects undeclared {PLACEHOLDER}"
    fi
    rm -f -- "$tmp_catalog"

    local plain_dir plain_valid_status=0 plain_empty_status=0
    local plain_nonstring_status=0 plain_unknown_status=0 missing_plain
    plain_dir=$(mktemp -d "/tmp/knownstate_plain_catalog.XXXXXX")
    python3 - "$KNOWNSTATE_CATALOG_FILE" "$plain_dir" <<'PY'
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
    python3 "$KNOWNSTATE_FINDINGS_ENGINE" validate-catalog "$plain_dir/valid.json" >/dev/null 2>&1 || plain_valid_status=$?
    python3 "$KNOWNSTATE_FINDINGS_ENGINE" validate-catalog "$plain_dir/empty.json" >/dev/null 2>&1 || plain_empty_status=$?
    python3 "$KNOWNSTATE_FINDINGS_ENGINE" validate-catalog "$plain_dir/nonstring.json" >/dev/null 2>&1 || plain_nonstring_status=$?
    python3 "$KNOWNSTATE_FINDINGS_ENGINE" validate-catalog "$plain_dir/unknown.json" >/dev/null 2>&1 || plain_unknown_status=$?

    if (( plain_valid_status == 0 )); then
        record_pass "Catalog validation accepts a valid plain_english field with allowed placeholders"
    else
        record_fail "Catalog validation rejected valid plain_english (exit $plain_valid_status)"
    fi
    if (( plain_empty_status != 0 )); then
        record_pass "Catalog validation rejects empty plain_english"
    else
        record_fail "Catalog validation accepted empty plain_english"
    fi
    if (( plain_nonstring_status != 0 )); then
        record_pass "Catalog validation rejects non-string plain_english"
    else
        record_fail "Catalog validation accepted non-string plain_english"
    fi
    if (( plain_unknown_status != 0 )); then
        record_pass "Catalog validation rejects unknown placeholders in plain_english"
    else
        record_fail "Catalog validation accepted an undeclared placeholder in plain_english"
    fi

    missing_plain=$(python3 - "$KNOWNSTATE_CATALOG_FILE" <<'PY'
import json, sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
missing = [
    fid
    for fid, entry in data["findings"].items()
    if entry.get("default_severity") != "PASS"
    and not (isinstance(entry.get("plain_english"), str) and entry["plain_english"].strip())
]
print(",".join(sorted(missing)))
PY
)
    if [[ -z "$missing_plain" ]]; then
        record_pass "Every non-PASS catalog finding includes plain_english"
    else
        record_fail "Non-PASS findings missing plain_english: $missing_plain"
    fi
    rm -rf -- "$plain_dir"
}

# ------------------------------------------------------------
# 5. record_finding runtime contract
# ------------------------------------------------------------

test_record_finding_contract() {
    section "5. record_finding Runtime Contract"

    local probe_file
    probe_file=$(mktemp "/tmp/knownstate_contract.XXXXXX")

    if ( export KNOWNSTATE_SHARED_FINDINGS_FILE="$probe_file"
         source "$KNOWNSTATE_ROOT/lib/common.sh"
         init_findings probe
         record_finding "BOGUS" "KNOWNSTATE_DISK_SPACE_OK" "invalid severity"
    ) >/dev/null 2>&1; then
        record_fail "Invalid severity was accepted by record_finding"
    else
        record_pass "Invalid severity rejected by record_finding"
    fi

    if ( export KNOWNSTATE_SHARED_FINDINGS_FILE="$probe_file"
         source "$KNOWNSTATE_ROOT/lib/common.sh"
         init_findings probe
         record_finding "PASS" "KNOWNSTATE_NOT_IN_CATALOG" "unregistered ID"
    ) >/dev/null 2>&1; then
        record_fail "Unregistered Finding ID was accepted by record_finding"
    else
        record_pass "Unregistered Finding ID rejected by record_finding"
    fi

    if ( export KNOWNSTATE_SHARED_FINDINGS_FILE="$probe_file"
         source "$KNOWNSTATE_ROOT/lib/common.sh"
         init_findings probe
         record_finding "PASS" "KNOWNSTATE_DISK_SPACE_OK" "valid finding"
    ) >/dev/null 2>&1; then
        record_pass "Registered Finding ID with valid severity accepted"
    else
        record_fail "Valid finding was rejected by record_finding"
    fi

    rm -f -- "$probe_file"
}

# ------------------------------------------------------------
# 4. Synthetic findings engine end-to-end test
# ------------------------------------------------------------

test_findings_engine_pipeline() {
    section "4. Findings Engine Pipeline & Placeholder Test"

    local tmp_findings
    tmp_findings=$(mktemp "/tmp/knownstate_selftest.XXXXXX")

    cat > "$tmp_findings" <<'EOF'
2026-01-01 00:00:00	selftest	PASS	KNOWNSTATE_DISK_SPACE_OK	Synthetic pass check
2026-01-01 00:00:00	selftest	NOTICE	KNOWNSTATE_APT_CACHE_LARGE	Synthetic actionable notice
2026-01-01 00:00:00	selftest	WARN	KNOWNSTATE_SERVICE_FAILURE	Synthetic unit failure	unit=demo.service	UNIT=demo.service
2026-01-01 00:00:00	selftest	CRITICAL	KNOWNSTATE_SECURITY_UID0_EXTRA	Synthetic critical finding	uid0=root,fake
2026-01-01 00:00:00	selftest	CRITICAL	KNOWNSTATE_RO_MOUNT_DETECTED	Synthetic read-only mount
EOF

    local counts_out diag_out priority_out actionable_count rendered_actionable
    counts_out=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-overview counts "$tmp_findings" "$KNOWNSTATE_CATALOG_FILE" 2>/dev/null || true)
    diag_out=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-overview diagnostics "$tmp_findings" "$KNOWNSTATE_CATALOG_FILE" 2>/dev/null || true)
    priority_out=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-overview priority "$tmp_findings" "$KNOWNSTATE_CATALOG_FILE" 2>/dev/null || true)
    rm -f -- "$tmp_findings"

    if [[ "$counts_out" == "CRITICAL (Immediate Investigation Required)"$'\t'"1"$'\t'"0"$'\t'"1"$'\t'"1"$'\t'"2"$'\t'"2" ]]; then
        record_pass "Severity ranking, counts, and [ACTIONABLE] detection verified"
    else
        record_fail "Unexpected findings engine counts output: $counts_out"
    fi

    if [[ "$diag_out" == *"systemctl status demo.service --no-pager -l"* ]]; then
        record_pass "Context placeholder substitution ({UNIT} -> demo.service) verified"
    else
        record_fail "Context placeholder substitution failed in diagnostic output"
    fi

    actionable_count="${counts_out##*$'\t'}"
    rendered_actionable=$(printf '%s\n' "$diag_out" | grep -cE '^\[(CRITICAL|WARN|NOTICE)\] KNOWNSTATE_[A-Z0-9_]+ \[ACTIONABLE\]' || true)
    if [[ "$actionable_count" == "$rendered_actionable" ]]; then
        record_pass "ACTIONABLE count ($actionable_count) matches rendered actionable diagnostics"
    else
        record_fail "ACTIONABLE count ($actionable_count) != rendered actionable diagnostics ($rendered_actionable)"
    fi

    if [[ "$diag_out" == *"[NOTICE] KNOWNSTATE_APT_CACHE_LARGE"*"[ACTIONABLE]"* ]]; then
        record_pass "ACTIONABLE NOTICE rendered in the optional/maintenance section"
    else
        record_fail "ACTIONABLE NOTICE missing from diagnostic actions"
    fi

    if [[ "$priority_out" == *"MANUAL / HIGH-RISK GUIDANCE (LEVEL 4, NOT AUTO-EXECUTED)"* \
        && "$priority_out" == *"Manual filesystem repair and remount"* \
        && "$priority_out" == *"Guidance:"* ]]; then
        record_pass "Level 4 remediation renders as manual guidance"
    else
        record_fail "Level 4 manual guidance missing from priority render"
    fi

    if [[ "$diag_out" != *"KNOWNSTATE_RO_MOUNT_DETECTED [ACTIONABLE]"* ]]; then
        record_pass "Level 4 finding is not tagged ACTIONABLE"
    else
        record_fail "Level 4 finding was tagged ACTIONABLE"
    fi

    local investigate_out investigate_ctx_out investigate_no_ctx investigate_info
    investigate_out=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-investigate KNOWNSTATE_APT_CACHE_LARGE 2>&1 || true)
    if [[ "$investigate_out" == *"du -sh /var/cache/apt/archives"* && "$investigate_out" == *"Guided Remediation (Level 2, requires confirmation)"* ]]; then
        record_pass "render-investigate renders catalog diagnostics and remediation"
    else
        record_fail "render-investigate output incomplete: $investigate_out"
    fi

    if [[ "$investigate_out" == *"How to Fix / Next Steps:"* \
        && "$investigate_out" == *"What it does :"* \
        && "$investigate_out" == *"Why it's safe:"* ]]; then
        record_pass "render-investigate renders the fix playbook and safety explanation"
    else
        record_fail "render-investigate fix playbook or safety explanation is missing"
    fi

    investigate_no_ctx=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-investigate KNOWNSTATE_SERVICE_FAILURE 2>&1 || true)
    if [[ "$investigate_no_ctx" == *"Tip: pass context like UNIT=apport.service or MOUNT=/home"* ]]; then
        record_pass "render-investigate prints the unresolved placeholder tip"
    else
        record_fail "render-investigate did not print the unresolved placeholder tip"
    fi

    investigate_info=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-investigate KNOWNSTATE_FIRMWARE_BIOS 2>&1 || true)
    if [[ "$investigate_info" == *"What You Can Do (Optional):"* ]]; then
        record_pass "render-investigate uses the optional heading for INFO playbooks"
    else
        record_fail "render-investigate missing optional INFO playbook heading"
    fi

    local investigate_sig_line investigate_plain_line
    investigate_sig_line=$(printf '%s\n' "$investigate_out" | grep -n '^Significance : ' | cut -d: -f1 || true)
    investigate_plain_line=$(printf '%s\n' "$investigate_out" | grep -n '^In Plain English : ' | cut -d: -f1 || true)
    if [[ -n "$investigate_sig_line" && -n "$investigate_plain_line" ]] \
        && (( investigate_plain_line == investigate_sig_line + 1 )) \
        && [[ "$investigate_out" == *"In Plain English : Downloaded package installer files are taking up space in the package cache."* ]]; then
        record_pass "render-investigate prints In Plain English right after Significance"
    else
        record_fail "render-investigate is missing the In Plain English line or its position"
    fi

    investigate_ctx_out=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-investigate KNOWNSTATE_SERVICE_FAILURE UNIT=demo.service 2>&1 || true)
    if [[ "$investigate_ctx_out" == *"systemctl status demo.service --no-pager -l"* ]]; then
        record_pass "render-investigate applies {KEY} context substitution"
    else
        record_fail "render-investigate context substitution failed"
    fi

    if [[ "$investigate_ctx_out" == *"In Plain English : "*"demo.service"* ]] \
        && [[ "$investigate_ctx_out" != *"{UNIT}"* ]]; then
        record_pass "render-investigate substitutes {KEY} placeholders in plain_english"
    else
        record_fail "render-investigate did not substitute plain_english placeholders"
    fi

    if python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-investigate KNOWNSTATE_NOT_A_REAL_ID >/dev/null 2>&1; then
        record_fail "render-investigate accepted an unknown Finding ID"
    else
        record_pass "render-investigate rejects unknown Finding IDs"
    fi
}

# ------------------------------------------------------------
# 6. Remediation tiers (Level 1-4)
# ------------------------------------------------------------

test_remediation_tiers() {
    section "6. Remediation Tiers (Levels 1-4)"

    local manual_out level3_out
    manual_out=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-investigate KNOWNSTATE_RO_MOUNT_DETECTED 2>&1 || true)
    local no_fix_out
    if [[ "$manual_out" == *"Guided Remediation (Level 4"* \
        && "$manual_out" == *"MANUAL ONLY"* \
        && "$manual_out" == *"What to do   :"* \
        && "$manual_out" == *"Why to be careful:"* \
        && "$manual_out" != *"Command  :"* ]]; then
        record_pass "Level 4 renders manual guidance without an executable command"
    else
        record_fail "Level 4 rendered an executable command or missed guidance"
    fi

    level3_out=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-investigate KNOWNSTATE_SERVICE_FAILURE UNIT=demo.service 2>&1 || true)
    if [[ "$level3_out" == *"Guided Remediation (Level 3, requires confirmation)"* \
        && "$level3_out" == *"What it does :"* \
        && "$level3_out" == *"Why it's safe:"* \
        && "$level3_out" == *"systemctl restart demo.service"* \
        && "$level3_out" == *"Dry-run  :"* \
        && "$level3_out" == *"Verify   :"* ]]; then
        record_pass "Level 3 renders confirmation, dry-run, and verify fields"
    else
        record_fail "Level 3 rendering incomplete: $level3_out"
    fi

    no_fix_out=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-investigate KNOWNSTATE_CRASH_DUMPS_FOUND 2>&1 || true)
    if [[ "$no_fix_out" == *"How to Fix / Next Steps:"* \
        && "$no_fix_out" != *"Guided Remediation"* ]]; then
        record_pass "Findings without remediation render next_steps without a guided action"
    else
        record_fail "No-remediation next_steps rendering is incomplete"
    fi

    local tier_file tier_counts tier_actionable
    tier_file=$(mktemp "/tmp/knownstate_tiers.XXXXXX")
    printf '2026-01-01 00:00:00\tselftest\tCRITICAL\tKNOWNSTATE_RO_MOUNT_DETECTED\tSynthetic L4 finding\t\t\n' > "$tier_file"
    tier_counts=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-overview counts "$tier_file" "$KNOWNSTATE_CATALOG_FILE" 2>/dev/null || true)
    rm -f -- "$tier_file"
    tier_actionable="${tier_counts##*$'\t'}"

    if [[ "$tier_actionable" == "0" ]]; then
        record_pass "Level 4 finding excluded from ACTIONABLE count"
    else
        record_fail "Level 4 finding incremented ACTIONABLE count: $tier_counts"
    fi

    local bad_level bad_l4_catalog
    bad_level=$(mktemp "/tmp/knownstate_badlevel.XXXXXX")
    bad_l4_catalog=$(mktemp "/tmp/knownstate_badl4.XXXXXX")
    python3 - "$KNOWNSTATE_CATALOG_FILE" "$bad_level" "$bad_l4_catalog" <<'PY'
import json, sys
from pathlib import Path

source = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
first_id = next(iter(source["findings"]))

bad_level = json.loads(json.dumps(source))
bad_level["findings"][first_id]["remediation"] = {
    "level": 5,
    "command": "true",
    "description": "invalid level",
    "requires_confirm": False,
    "dry_run": None,
    "verify": None,
}
Path(sys.argv[2]).write_text(json.dumps(bad_level), encoding="utf-8")

bad_l4 = json.loads(json.dumps(source))
bad_l4["findings"][first_id]["remediation"] = {
    "level": 4,
    "command": "true",
    "guidance": "manual only",
    "description": "level 4 must not carry a command",
    "requires_confirm": True,
    "dry_run": None,
    "verify": None,
}
Path(sys.argv[3]).write_text(json.dumps(bad_l4), encoding="utf-8")
PY

    if python3 "$KNOWNSTATE_FINDINGS_ENGINE" validate-catalog "$bad_level" >/dev/null 2>&1; then
        record_fail "Invalid remediation level 5 accepted"
    else
        record_pass "Invalid remediation level 5 rejected"
    fi

    if python3 "$KNOWNSTATE_FINDINGS_ENGINE" validate-catalog "$bad_l4_catalog" >/dev/null 2>&1; then
        record_fail "Level 4 executable command accepted"
    else
        record_pass "Level 4 executable command rejected"
    fi

    rm -f -- "$bad_level" "$bad_l4_catalog"
}

test_module_wiring() {
    section "8. Module Wiring & Config Hygiene"

    local diagnostics_script="$KNOWNSTATE_ROOT/modules/diagnostics/diagnostics.sh"

    if grep -q 'init_findings "diagnostics"' "$diagnostics_script" \
        && grep -q '^finalize_findings$' "$diagnostics_script"; then
        record_pass "Diagnostics module uses init/finalize findings lifecycle"
    else
        record_fail "Diagnostics module lacks findings lifecycle wiring"
    fi

    local settings_config="$KNOWNSTATE_ROOT/config/settings.conf"

    if grep -qE '^BOOT_WARN_SECONDS=[0-9]+$' "$settings_config"; then
        record_pass "BOOT_WARN_SECONDS is defined in settings.conf"
    else
        record_fail "BOOT_WARN_SECONDS missing from settings.conf"
    fi

    if grep -q '^DUPLICATE_MIN_SIZE_MIB=1$' "$settings_config" \
        && grep -q 'DUPLICATE_MIN_SIZE_MIB' \
            "$KNOWNSTATE_ROOT/modules/storage/duplicate_scan.py"; then
        record_pass "Duplicate scan settings use matching MiB units"
    else
        record_fail "Duplicate scan settings are not wired consistently"
    fi

    if grep -q 'DUPLICATE_SCAN_DIR' "$KNOWNSTATE_ROOT/knownstate" \
        && grep -q 'DUPLICATE_MIN_SIZE_MIB' "$KNOWNSTATE_ROOT/knownstate"; then
        record_pass "Duplicate scan CLI honors DUPLICATE_* settings"
    else
        record_fail "Duplicate scan CLI ignores DUPLICATE_* settings"
    fi

    local module script
    for module in diagnostics health boot network security packages maintenance hardware \
        overview investigate maintenance_actions backup auto_backup sync_md_mirror \
        entrypoint selftest; do
        case "$module" in
            diagnostics) script="$KNOWNSTATE_ROOT/modules/diagnostics/diagnostics.sh" ;;
            health) script="$KNOWNSTATE_ROOT/modules/health/health_check.sh" ;;
            boot) script="$KNOWNSTATE_ROOT/modules/boot/boot_audit.sh" ;;
            network) script="$KNOWNSTATE_ROOT/modules/network/network_audit.sh" ;;
            security) script="$KNOWNSTATE_ROOT/modules/security/security_audit.sh" ;;
            packages) script="$KNOWNSTATE_ROOT/modules/packages/package_audit.sh" ;;
            maintenance) script="$KNOWNSTATE_ROOT/modules/maintenance/maintenance_audit.sh" ;;
            hardware) script="$KNOWNSTATE_ROOT/modules/hardware/hardware_audit.sh" ;;
            investigate) script="$KNOWNSTATE_ROOT/modules/investigate/investigate.sh" ;;
            maintenance_actions) script="$KNOWNSTATE_ROOT/modules/maintenance/maintenance_actions.sh" ;;
            backup) script="$KNOWNSTATE_ROOT/modules/backup/backup.sh" ;;
            auto_backup) script="$KNOWNSTATE_ROOT/modules/backup/auto_backup.sh" ;;
            sync_md_mirror) script="$KNOWNSTATE_ROOT/scripts/sync_md_mirror.sh" ;;
            entrypoint) script="$KNOWNSTATE_ROOT/knownstate" ;;
            overview) script="$KNOWNSTATE_ROOT/modules/overview/overview.sh" ;;
            selftest) script="$KNOWNSTATE_ROOT/modules/selftest/selftest.sh" ;;
        esac

        if grep -q '^set -o pipefail$' "$script"; then
            record_pass "$(basename "$script") enables pipefail"
        else
            record_fail "$(basename "$script") does not enable pipefail"
        fi
    done
}

test_phase7_posture() {
    section "9. Network Exposure & Security Posture"

    if grep -q 'check_listening_exposure' "$KNOWNSTATE_ROOT/modules/network/network_audit.sh" \
        && grep -q 'ALLOWED_EXTERNAL_PORTS' "$KNOWNSTATE_ROOT/modules/network/network_audit.sh"; then
        record_pass "Network audit classifies listeners with the external-port allowlist"
    else
        record_fail "Network audit misses listener exposure classification"
    fi

    if grep -q 'check_security_updates' "$KNOWNSTATE_ROOT/modules/security/security_audit.sh" \
        && grep -q 'apt-get -s upgrade' "$KNOWNSTATE_ROOT/modules/security/security_audit.sh"; then
        record_pass "Security audit checks pending security updates read-only"
    else
        record_fail "Security audit misses pending security updates"
    fi

    if grep -q 'check_security_drift' "$KNOWNSTATE_ROOT/modules/security/security_audit.sh" \
        && grep -q 'security-drift' "$KNOWNSTATE_ROOT/lib/drift_engine.py"; then
        record_pass "Security audit reads group/config drift from the baseline engine"
    else
        record_fail "Security audit is not wired to the security drift engine"
    fi

    if grep -q '^ALLOWED_EXTERNAL_PORTS=' "$KNOWNSTATE_ROOT/config/settings.conf"; then
        record_pass "ALLOWED_EXTERNAL_PORTS is defined in settings.conf"
    else
        record_fail "ALLOWED_EXTERNAL_PORTS missing from settings.conf"
    fi
}

test_maintenance_remediation_loop() {
    section "7. Maintenance Detect -> Resolve -> Verify Loop"

    local actions="$KNOWNSTATE_ROOT/modules/maintenance/maintenance_actions.sh"
    local engine_out

    engine_out=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" get-remediation \
        KNOWNSTATE_EXPIRED_REPORTS --catalog "$KNOWNSTATE_CATALOG_FILE" 2>&1 || true)
    if [[ "$engine_out" == *$'level\t1'* \
        && "$engine_out" == *$'verify\t'* \
        && "$engine_out" == *$'requires_confirm\tfalse'* \
        && "$engine_out" == *$'what_it_does\t'* \
        && "$engine_out" == *$'why_safe\t'* \
        && "$engine_out" == *$'next_step_count\t2'* \
        && "$engine_out" == *$'next_step_1\t'* ]]; then
        record_pass "get-remediation exposes catalog level, confirmation, verify, and playbook fields"
    else
        record_fail "get-remediation output incomplete: $engine_out"
    fi

    local verify_cmd
    verify_cmd=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" get-remediation \
        KNOWNSTATE_EXPIRED_REPORTS --catalog "$KNOWNSTATE_CATALOG_FILE" |
        awk -F'\t' '$1 == "verify" {print $2}')
    if [[ "$verify_cmd" == *"report_retention.py"* \
        && "$verify_cmd" == *" count "* \
        && "$verify_cmd" == *"--all"* \
        && "$verify_cmd" == *'${REPORT_RETENTION_DAYS:-30}'* \
        && "$verify_cmd" == *'${KNOWNSTATE_SETTINGS_FILE:-'* ]]; then
        record_pass "Expired-report verify uses the dual-retention engine"
    else
        record_fail "Expired-report verify does not match deletion semantics: $verify_cmd"
    fi

    if (source "$actions"; remediation_gate KNOWNSTATE_RO_MOUNT_DETECTED false 0) \
        >/dev/null 2>&1; then
        record_fail "Level 4 action was not refused"
    else
        record_pass "Level 4 action refused (manual guidance only)"
    fi

    if (source "$actions"; remediation_gate KNOWNSTATE_SERVICE_FAILURE true 0) \
        >/dev/null 2>&1; then
        record_fail "--auto accepted for Level 3 remediation"
    else
        record_pass "--auto refused for Level 3 remediation"
    fi

    if (source "$actions"; remediation_gate KNOWNSTATE_EXPIRED_REPORTS true 0) \
        >/dev/null 2>&1; then
        record_pass "Level 1 remediation permits non-interactive --auto"
    else
        record_fail "Level 1 remediation rejected --auto"
    fi

    if (source "$actions"; load_remediation KNOWNSTATE_JOURNAL_SIZE_LARGE \
        && [[ -n "${REMEDIATION[verify]}" ]]); then
        record_pass "maintenance_actions reads catalog verification steps"
    else
        record_fail "maintenance_actions could not read catalog verification steps"
    fi

    local gate_out
    gate_out=$( (source "$actions"; remediation_gate KNOWNSTATE_APT_CACHE_LARGE false 0 < /dev/null) 2>&1 || true )
    if [[ "$gate_out" == *"What it does :"* \
        && "$gate_out" == *"Why it's safe:"* ]]; then
        record_pass "maintenance remediation_gate shows safety explanations"
    else
        record_fail "maintenance remediation_gate missing safety explanations"
    fi

    if (source "$actions"; [[ "$AUTO_CLEAN_EXPIRED_REPORTS" == "false" ]]); then
        record_pass "AUTO_CLEAN_EXPIRED_REPORTS defaults to false"
    else
        record_fail "AUTO_CLEAN_EXPIRED_REPORTS default is not false"
    fi
}

test_phase8_backup_test_restore() {
    section "10. Backup Test-Restore Verification"

    local backup_module="$KNOWNSTATE_ROOT/modules/backup/backup.sh"
    local workdir archive corrupt output status
    local staging_before staging_after

    workdir=$(mktemp -d "/tmp/knownstate_testrestore.XXXXXX")
    archive="$workdir/knownstate-selftest.tar.gz"
    corrupt="$workdir/knownstate-selftest-corrupt.tar.gz"

    printf 'alpha content\n' > "$workdir/one.txt"
    mkdir -p "$workdir/nested"
    printf 'beta content\n' > "$workdir/nested/two.txt"

    tar -czf "$archive" --directory="$workdir" one.txt nested
    (
        cd -- "$workdir" &&
        sha256sum "$(basename "$archive")" > "$(basename "$archive").sha256"
    )

    staging_before=$(
        find "${TMPDIR:-/tmp}" -maxdepth 1 -type d \
            -name 'knownstate-restore.*' 2>/dev/null | wc -l || true
    )

    output=$(bash "$backup_module" test-restore "$archive" 2>&1)
    status=$?

    staging_after=$(
        find "${TMPDIR:-/tmp}" -maxdepth 1 -type d \
            -name 'knownstate-restore.*' 2>/dev/null | wc -l || true
    )

    if (( status == 0 )) \
        && [[ "$output" == *"SHA-256 checksum verified"* ]] \
        && [[ "$output" == *"Test-Restore Complete"* ]] \
        && [[ "$output" == *"readable and non-empty"* ]]; then
        record_pass "Test-restore verifies checksum and extracts a readable archive"
    else
        record_fail "Test-restore failed on a valid archive: $output"
    fi

    if (( staging_after == staging_before )); then
        record_pass "Test-restore removes its isolated staging directory"
    else
        record_fail "Test-restore left staging directories behind"
    fi

    printf 'this is not a gzip stream\n' > "$corrupt"

    if output=$(bash "$backup_module" test-restore "$corrupt" 2>&1); then
        record_fail "Test-restore accepted a corrupted archive"
    else
        record_pass "Test-restore rejects a corrupted archive"
    fi

    rm -rf -- "$workdir"
}

test_phase8_duplicate_tiers() {
    section "11. Duplicate Tiers & Cleanup Safety"

    local engine="$KNOWNSTATE_ROOT/modules/storage/duplicate_scan.py"

    if python3 - "$engine" <<'PY'
import importlib.util
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("duplicate_scan", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

assert module.classify_tier([
    Path("/home/user/Downloads/photo.jpg"),
    Path("/home/user/Pictures/photo.jpg"),
]) == 1, "same filename must be tier 1"

assert module.classify_tier([
    Path("/home/user/Downloads/photo.jpg"),
    Path("/home/user/Pictures/other.jpg"),
]) == 1, "download copies must be tier 1"

assert module.classify_tier([
    Path("/home/user/Documents/photo.jpg"),
    Path("/home/user/Pictures/other.jpg"),
]) == 2, "cross-directory duplicates must be tier 2"

assert module.classify_tier([
    Path("/home/user/.config/photo.jpg"),
    Path("/home/user/Documents/photo.jpg"),
]) == 3, "hidden paths must be tier 3"

keeper, deletions = module.deletion_plan([
    Path("/home/user/a/photo.jpg"),
    Path("/home/user/b/photo.jpg"),
])
assert keeper == Path("/home/user/a/photo.jpg")
assert deletions == [Path("/home/user/b/photo.jpg")]
assert keeper not in deletions, "keeper must never be deleted"
assert module.deletion_plan([Path("/home/user/only.jpg")]) == (None, [])
PY
    then
        record_pass "Duplicate tiers classify and the last-copy guard keeps one file"
    else
        record_fail "Duplicate tier classification or last-copy guard failed"
    fi

    local workdir reports output status csv

    workdir=$(mktemp -d "/tmp/knownstate_tiers.XXXXXX")
    reports="$workdir/.knownstate-root"

    mkdir -p \
        "$workdir/Downloads" "$workdir/Pictures" "$workdir/Documents" \
        "$workdir/Archive" "$workdir/.hidden"

    printf 'same-name duplicates\n' > "$workdir/Downloads/photo.txt"
    printf 'same-name duplicates\n' > "$workdir/Pictures/photo.txt"

    printf 'cross-directory duplicates\n' > "$workdir/Documents/report.txt"
    printf 'cross-directory duplicates\n' > "$workdir/Archive/old-report.txt"

    printf 'hidden duplicates\n' > "$workdir/.hidden/secret.txt"
    printf 'hidden duplicates\n' > "$workdir/Documents/secret.txt"

    output=$(
        KNOWNSTATE_ROOT="$reports" KNOWNSTATE_REPORTS_DIR="$reports/reports" \
            python3 "$engine" \
            --scan-dir "$workdir" --min-size-mib 0 2>&1
    )
    status=$?
    csv=$(ls -1t "$reports"/reports/duplicates_*.csv 2>/dev/null | head -n 1 || true)

    if (( status == 0 )) && [[ -n "$csv" && -f "$csv" ]] \
        && grep -q ',1,/' "$csv" \
        && grep -q ',2,/' "$csv" \
        && grep -q ',3,/' "$csv"; then
        record_pass "Duplicate scan reports tier 1, tier 2, and tier 3 groups"
    else
        record_fail "Duplicate scan missed a tier: ${output}"
    fi

    local before after clean_output clean_status

    before=$(
        find "$workdir" -type f -not -path "$reports/*" | wc -l || true
    )
    clean_output=$(
        KNOWNSTATE_ROOT="$reports" KNOWNSTATE_REPORTS_DIR="$reports/reports" \
            python3 "$engine" \
            --scan-dir "$workdir" --min-size-mib 0 --clean \
            < /dev/null 2>&1
    )
    clean_status=$?
    after=$(
        find "$workdir" -type f -not -path "$reports/*" | wc -l || true
    )

    if (( clean_status != 0 )) && (( before == after )) \
        && [[ "$clean_output" == *"requires an interactive terminal"* ]]; then
        record_pass "Cleanup refuses non-interactive deletion and keeps every copy"
    else
        record_fail "Cleanup deleted files without interactive confirmation"
    fi

    rm -rf -- "$workdir"
}

test_security_world_writable() {
    section "12. World-Writable Sensitive-Path Scan"

    local security_module="$KNOWNSTATE_ROOT/modules/security/security_audit.sh"

    if grep -q 'check_world_writable_paths' "$security_module" \
        && grep -q 'world_writable_entries' "$security_module"; then
        record_pass "Security audit defines a world-writable sensitive-path scan"
    else
        record_fail "Security audit misses the world-writable sensitive-path scan"
    fi

    if grep -q -- '-xdev' "$security_module" \
        && grep -q -- '-maxdepth' "$security_module" \
        && grep -q -- '! -type l' "$security_module" \
        && grep -q -- '-perm -1000' "$security_module"; then
        record_pass "World-writable scan is bounded and skips symlinks/sticky dirs"
    else
        record_fail "World-writable scan bounds or exclusions are missing"
    fi

    if grep -q 'KNOWNSTATE_SECURITY_WORLD_WRITABLE_OK' "$security_module" \
        && grep -q 'KNOWNSTATE_SECURITY_WORLD_WRITABLE"' "$security_module"; then
        record_pass "World-writable findings emit registered catalog IDs"
    else
        record_fail "World-writable findings are not registered with the catalog"
    fi

    local workdir shared output
    workdir=$(mktemp -d "/tmp/knownstate_worldwritable.XXXXXX")
    shared=$(mktemp "/tmp/knownstate_secfindings.XXXXXX")

    printf 'world-writable\n' > "$workdir/world.txt"
    chmod 666 "$workdir/world.txt"
    printf 'owner-only\n' > "$workdir/private.txt"
    chmod 644 "$workdir/private.txt"
    mkdir -p "$workdir/shared" "$workdir/drop"
    chmod 0777 "$workdir/shared"
    chmod 1777 "$workdir/drop"
    ln -sfn "$workdir/world.txt" "$workdir/link.txt"

    output=$(KNOWNSTATE_SECURITY_NO_AUTORUN=1 \
        KNOWNSTATE_SHARED_FINDINGS_FILE="$shared" \
        bash -c 'source "$1"; world_writable_entries "$2"' \
        _ "$security_module" "$workdir" 2>/dev/null || true)

    if [[ "$output" == *"$workdir/world.txt"* ]] \
        && [[ "$output" == *"$workdir/shared"* ]] \
        && [[ "$output" != *"$workdir/private.txt"* ]] \
        && [[ "$output" != *"$workdir/drop"* ]] \
        && [[ "$output" != *"$workdir/link.txt"* ]]; then
        record_pass "World-writable helper flags unsafe entries and ignores safe ones"
    else
        record_fail "World-writable helper misclassified fixtures: $output"
    fi

    chmod -R u+rwX "$workdir" 2>/dev/null || true
    rm -rf -- "$workdir" "$shared"
}

# ------------------------------------------------------------
# 13. Benign-noise filters & stable journal sorting
# ------------------------------------------------------------

test_noise_filters() {
    section "13. Noise Filters & Stable Sorting"

    local settings_config="$KNOWNSTATE_ROOT/config/settings.conf"
    local boot_script="$KNOWNSTATE_ROOT/modules/boot/boot_audit.sh"
    local storage_script="$KNOWNSTATE_ROOT/modules/storage/storage_audit.sh"

    local setting
    for setting in IGNORED_BOOT_UNITS IGNORED_JOURNAL_REGEX LARGE_FILE_EXCLUDE_PATHS; do
        if grep -q "^${setting}=" "$settings_config"; then
            record_pass "${setting} is defined in settings.conf"
        else
            record_fail "${setting} missing from settings.conf"
        fi
    done

    if grep -q 'LC_ALL=C sort -u' "$boot_script"; then
        record_pass "Journal signatures sort under LC_ALL=C for comm"
    else
        record_fail "Journal signatures do not force LC_ALL=C sorting"
    fi

    local investigate_script="$KNOWNSTATE_ROOT/modules/investigate/investigate.sh"

    if grep -q 'IGNORED_JOURNAL_REGEX' "$investigate_script" \
        && grep -q -- '-o cat' "$investigate_script"; then
        record_pass "Investigate filters journal noise and groups message signatures"
    else
        record_fail "Investigate ignores the journal noise filter"
    fi

    local maintenance_script="$KNOWNSTATE_ROOT/modules/maintenance/maintenance_audit.sh"
    local updates_severity

    updates_severity=$(python3 - "$KNOWNSTATE_ROOT/config/diagnostic_catalog.json" <<'PY'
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

    if grep -q 'record_finding "INFO" "KNOWNSTATE_UPDATES_AVAILABLE"' "$maintenance_script" \
        && [[ "$updates_severity" == "INFO" ]]; then
        record_pass "Pending package upgrades are INFO, not a priority finding"
    else
        record_fail "Pending package upgrades are not wired as INFO"
    fi

    if (
        KNOWNSTATE_BOOT_AUDIT_NO_AUTORUN=1
        KNOWNSTATE_STORAGE_AUDIT_NO_AUTORUN=1
        source "$boot_script"
        source "$storage_script"

        sample_log=$'Bluetooth: hci0: SDP record\nGtkStyleContext: theme warning\nstorage: real error line'

        IGNORED_JOURNAL_REGEX=""
        [[ "$(printf '%s\n' "$sample_log" | strip_ignored_journal_noise)" == "$sample_log" ]] || exit 1

        IGNORED_JOURNAL_REGEX='Bluetooth: hci[0-9]+:|GtkStyleContext'
        [[ "$(printf '%s\n' "$sample_log" | strip_ignored_journal_noise)" == "storage: real error line" ]] || exit 2

        IGNORED_BOOT_UNITS=""
        unit_is_ignored "apport-autoreport.service" && exit 3

        IGNORED_BOOT_UNITS="foo.service, apport-autoreport.service"
        unit_is_ignored "apport-autoreport.service" || exit 4
        unit_is_ignored "bar.service" && exit 5

        LARGE_FILE_EXCLUDE_PATHS=""
        mapfile -t exclusion_probe < <(large_file_exclusions)
        [[ ${#exclusion_probe[@]} -eq 1 && "${exclusion_probe[0]}" == "$HOME/.cache/*" ]] || exit 6

        LARGE_FILE_EXCLUDE_PATHS="$HOME/snap/*:$HOME/Desktop/backup.img"
        mapfile -t exclusion_probe < <(large_file_exclusions)
        [[ ${#exclusion_probe[@]} -eq 3 && "${exclusion_probe[2]}" == "$HOME/Desktop/backup.img" ]] || exit 7
    ) >/dev/null 2>&1; then
        record_pass "Noise filters are inert when empty and strip noise when configured"
    else
        record_fail "Noise filters mishandle empty or configured settings"
    fi
}

# ------------------------------------------------------------
# 14. Agent-readable Markdown mirror & repository tree sync
# ------------------------------------------------------------

test_md_mirror_sync() {
    section "14. Agent-Readable Markdown Mirror & Tree Sync"

    local sync_script="$KNOWNSTATE_ROOT/scripts/sync_md_mirror.sh"

    if [[ -x "$sync_script" ]]; then
        record_pass "Mirror sync helper is executable"
    else
        record_fail "Mirror sync helper is not executable"
    fi

    if bash "$sync_script" --bogus >/dev/null 2>&1; then
        record_fail "Mirror sync helper accepted an unknown option"
    else
        record_pass "Mirror sync helper rejects unknown options"
    fi

    if [[ -f "$KNOWNSTATE_ROOT/Knownstate_md/01_project_docs.md" \
        && -f "$KNOWNSTATE_ROOT/Knownstate_md/10_tests_and_ci.md" ]]; then
        record_pass "Agent-readable Markdown bundles exist in Knownstate_md/"
    else
        record_fail "Agent-readable Markdown bundles are missing from Knownstate_md/"
    fi

    # A GitHub source tarball or zip extract has no .git directory, so there
    # is no tracked set to compare against; drift stays strictly enforced
    # whenever the repository metadata is present.
    if is_work_tree; then
        if bash "$sync_script" --check >/dev/null 2>&1; then
            record_pass "Markdown mirror and repository tree are in sync"
        else
            record_fail "Markdown mirror or repository tree is stale (run scripts/sync_md_mirror.sh)"
        fi
    else
        record_pass "Skipped git mirror drift check (not a Git work tree)"
    fi
}

# ------------------------------------------------------------
# 15. CLI argument validation & exit-code contract
# ------------------------------------------------------------

test_cli_argument_contract() {
    section "15. CLI Argument Validation & Exit Codes"

    local module script
    local actions="$KNOWNSTATE_ROOT/modules/maintenance/maintenance_actions.sh"
    local overview="$KNOWNSTATE_ROOT/modules/overview/overview.sh"
    local investigate="$KNOWNSTATE_ROOT/modules/investigate/investigate.sh"
    local maintenance_audit="$KNOWNSTATE_ROOT/modules/maintenance/maintenance_audit.sh"

    # Return the command's exit status so every expectation stays explicit.
    probe() {
        local status=0
        "$@" >/dev/null 2>&1 || status=$?
        printf '%s' "$status"
    }

    for module in health network packages security storage boot maintenance_audit; do
        case "$module" in
            health) script="$KNOWNSTATE_ROOT/modules/health/health_check.sh" ;;
            network) script="$KNOWNSTATE_ROOT/modules/network/network_audit.sh" ;;
            packages) script="$KNOWNSTATE_ROOT/modules/packages/package_audit.sh" ;;
            security) script="$KNOWNSTATE_ROOT/modules/security/security_audit.sh" ;;
            storage) script="$KNOWNSTATE_ROOT/modules/storage/storage_audit.sh" ;;
            boot) script="$KNOWNSTATE_ROOT/modules/boot/boot_audit.sh" ;;
            maintenance_audit) script="$maintenance_audit" ;;
        esac

        if [[ "$(probe bash "$script" --unexpected)" == "2" ]]; then
            record_pass "$(basename "$script") rejects unexpected arguments with exit 2"
        else
            record_fail "$(basename "$script") did not reject unexpected arguments"
        fi
    done

    if [[ "$(probe bash "$actions" no-such-action)" == "2" ]]; then
        record_pass "maintenance_actions rejects unknown actions with exit 2"
    else
        record_fail "maintenance_actions did not reject unknown actions"
    fi

    if [[ "$(probe bash "$overview" --unexpected)" == "2" ]]; then
        record_pass "overview rejects unknown subcommands with exit 2"
    else
        record_fail "overview did not reject unknown subcommands"
    fi

    if [[ "$(probe bash "$overview" --help)" == "0" ]]; then
        record_pass "overview --help exits 0"
    else
        record_fail "overview --help did not exit 0"
    fi

    if [[ "$(probe bash "$investigate" no-such-topic)" == "2" ]]; then
        record_pass "investigate rejects unknown topics with exit 2"
    else
        record_fail "investigate did not reject unknown topics"
    fi

    if [[ "$(probe bash "$investigate" KNOWNSTATE_NOT_A_REGISTERED_ID)" == "1" ]]; then
        record_pass "investigate keeps exit 1 for unknown Finding IDs"
    else
        record_fail "investigate unknown Finding ID did not exit 1"
    fi

    if [[ "$(probe bash "$KNOWNSTATE_ROOT/knownstate" no-such-command)" == "2" ]]; then
        record_pass "knownstate rejects unknown commands with exit 2"
    else
        record_fail "knownstate did not reject unknown commands"
    fi

    local help_output
    help_output=$(bash "$maintenance_audit" help 2>&1)
    if [[ "$help_output" == *"KNOWNSTATE MAINTENANCE AUDIT"* ]]; then
        record_pass "maintenance audit help prints usage without auditing"
    else
        record_fail "maintenance audit help did not print its usage"
    fi
}

# ------------------------------------------------------------
# 16. Report capture & compact terminal digest
# ------------------------------------------------------------

test_report_terminal_digest() {
    section "16. Report Capture & Compact Terminal Digest"

    local reports_dir="$KNOWNSTATE_REPORTS_DIR"
    local security_script="$KNOWNSTATE_ROOT/modules/security/security_audit.sh"
    local maintenance_script="$KNOWNSTATE_ROOT/modules/maintenance/maintenance_audit.sh"
    local engine="$KNOWNSTATE_FINDINGS_ENGINE"
    local catalog="$KNOWNSTATE_CATALOG_FILE"

    local before after report_file output status line_count

    expect_status() {
        local expected="$1" label="$2"
        shift 2
        local actual=0
        "$@" >/dev/null 2>&1 || actual=$?
        if (( actual == expected )); then
            record_pass "$label"
        else
            record_fail "$label (exit $actual, expected $expected)"
        fi
    }

    expect_lines() {
        local expected="$1" label="$2"
        shift 2
        local actual=0 text=""
        text=$("$@" 2>&1) || actual=$?
        local lines
        lines=$(printf '%s\n' "$text" | wc -l)
        if (( actual == 0 )) && (( lines == expected )); then
            record_pass "$label"
        else
            record_fail "$label (exit $actual, $lines line(s))"
        fi
    }

    before=$(find "$reports_dir" -maxdepth 1 -name 'security_*.txt' | wc -l)
    output=$(bash "$security_script" 2>&1)
    status=$?
    after=$(find "$reports_dir" -maxdepth 1 -name 'security_*.txt' | wc -l)
    report_file=$(ls -1t "$reports_dir"/security_*.txt 2>/dev/null | head -n 1 || true)

    if (( status == 0 )) && (( after == before + 1 )) && [[ -n "$report_file" ]]; then
        record_pass "security default run saves reports/security_<stamp>.txt"
    else
        record_fail "security default run did not save its report (exit $status)"
    fi

    if [[ -n "$report_file" ]] && [[ -s "$report_file" ]] \
        && grep -q 'Superuser (UID 0) Accounts' "$report_file" \
        && grep -q 'Report saved to:' "$report_file"; then
        record_pass "saved security report keeps the complete audit body"
    else
        record_fail "saved security report is incomplete"
    fi

    if [[ "$output" == *"KNOWNSTATE SECURITY AUDIT"* ]] \
        && [[ "$output" == *"CONCERNS ("* ]] \
        && [[ "$output" == *"Full detail: knownstate security --full"* ]] \
        && [[ "$output" != *"Superuser (UID 0) Accounts"* ]]; then
        record_pass "security terminal shows the compact digest only"
    else
        record_fail "security terminal output is not compact"
    fi

    output=$(bash "$security_script" --quiet 2>&1)
    status=$?
    line_count=$(printf '%s\n' "$output" | wc -l)
    if (( status == 0 )) && (( line_count == 2 )) \
        && [[ "$output" == "KNOWNSTATE SECURITY AUDIT: "* ]] \
        && [[ "$output" == *"Report: "* ]]; then
        record_pass "security --quiet prints counts and the report path only"
    else
        record_fail "security --quiet printed $line_count line(s): $output"
    fi

    output=$(bash "$security_script" --full 2>&1)
    status=$?
    if (( status == 0 )) && [[ "$output" == *"Superuser (UID 0) Accounts"* ]] \
        && [[ "$output" == *"Report saved to:"* ]]; then
        record_pass "security --full streams the complete saved report"
    else
        record_fail "security --full did not stream the full report"
    fi

    expect_status 2 "security rejects unknown flags with exit 2" \
        bash "$security_script" --bogus
    expect_status 0 "security --help exits 0" \
        bash "$security_script" --help

    local guard_findings guard_before guard_after guard_output
    guard_before=$(find "$reports_dir" -maxdepth 1 -name 'security_*.txt' | wc -l)
    guard_findings=$(mktemp "/tmp/knownstate_overview_guard.XXXXXX")
    guard_output=$(KNOWNSTATE_OVERVIEW_MODE=1 \
        KNOWNSTATE_SHARED_FINDINGS_FILE="$guard_findings" \
        bash "$security_script" 2>&1)
    guard_after=$(find "$reports_dir" -maxdepth 1 -name 'security_*.txt' | wc -l)

    if (( guard_after == guard_before )) \
        && [[ "$guard_output" == *"Superuser (UID 0) Accounts"* ]] \
        && [[ "$guard_output" == *"World-Writable Files in Sensitive Paths"* ]]; then
        record_pass "overview mode writes no standalone security report"
    else
        record_fail "overview mode changed the security report contract"
    fi
    rm -f -- "$guard_findings"

    before=$(find "$reports_dir" -maxdepth 1 -name 'maintenance_*.txt' | wc -l)
    output=$(bash "$maintenance_script" 2>&1)
    status=$?
    after=$(find "$reports_dir" -maxdepth 1 -name 'maintenance_*.txt' | wc -l)
    report_file=$(ls -1t "$reports_dir"/maintenance_*.txt 2>/dev/null | head -n 1 || true)

    if (( status == 0 )) && (( after == before + 1 )) \
        && [[ -s "$report_file" ]] \
        && grep -q 'APT Package Cache Size' "$report_file"; then
        record_pass "maintenance default run saves its complete report"
    else
        record_fail "maintenance default run did not save its report"
    fi

    output=$(bash "$maintenance_script" --quiet 2>&1)
    status=$?
    line_count=$(printf '%s\n' "$output" | wc -l)
    if (( status == 0 )) && (( line_count == 2 )) \
        && [[ "$output" == "KNOWNSTATE MAINTENANCE AUDIT: "* ]]; then
        record_pass "maintenance --quiet prints two lines"
    else
        record_fail "maintenance --quiet printed $line_count line(s)"
    fi

    expect_status 2 "maintenance rejects unknown flags with exit 2" \
        bash "$maintenance_script" --bogus

    expect_lines 2 "knownstate maintenance --quiet routes to the audit" \
        bash "$KNOWNSTATE_ROOT/knownstate" maintenance --quiet
    expect_lines 2 "knownstate overview run --quiet prints two lines" \
        bash "$KNOWNSTATE_ROOT/knownstate" overview run --quiet

    local synthetic compact_digest quiet_digest
    synthetic=$(mktemp "/tmp/knownstate_digest.XXXXXX")
    cat > "$synthetic" <<'EOF'
2026-01-01 00:00:00	selftest	PASS	KNOWNSTATE_DISK_SPACE_OK	Synthetic pass
2026-01-01 00:00:00	selftest	WARN	KNOWNSTATE_SERVICE_FAILURE	Synthetic unit failure	unit=demo.service	UNIT=demo.service
2026-01-01 00:00:00	selftest	NOTICE	KNOWNSTATE_APT_CACHE_LARGE	Synthetic cache notice
EOF

    compact_digest=$(python3 "$engine" render-digest compact "$synthetic" \
        "$catalog" "/tmp/knownstate_digest_report.txt" "KNOWNSTATE TEST" \
        "knownstate test --full" 2>&1 || true)

    if [[ "$compact_digest" == *"CONCERNS (2)"* ]] \
        && [[ "$compact_digest" == *"[WARN] KNOWNSTATE_SERVICE_FAILURE (selftest)"* ]] \
        && [[ "$compact_digest" == *"→ [Level 3 — review & manual confirm] systemctl restart demo.service"* ]] \
        && [[ "$compact_digest" == *"Full detail: knownstate test --full"* ]]; then
        record_pass "compact digest lists concerns with fix hints"
    else
        record_fail "compact digest output incomplete: $compact_digest"
    fi

    quiet_digest=$(python3 "$engine" render-digest quiet "$synthetic" \
        "$catalog" "/tmp/knownstate_digest_report.txt" "KNOWNSTATE TEST" "" 2>&1 || true)
    line_count=$(printf '%s\n' "$quiet_digest" | wc -l)

    if (( line_count == 2 )) \
        && [[ "$quiet_digest" == "KNOWNSTATE TEST: REVIEW"* ]] \
        && [[ "$quiet_digest" == *"Report: /tmp/knownstate_digest_report.txt"* ]]; then
        record_pass "quiet digest prints counts and the report path only"
    else
        record_fail "quiet digest output unexpected: $quiet_digest"
    fi

    rm -f -- "$synthetic"
}

# ------------------------------------------------------------
# 17. Hardware health & thermal audits
# ------------------------------------------------------------

test_phase9_hardware_thermal() {
    section "17. Hardware Health & Thermal Audits"

    local hardware_script="$KNOWNSTATE_ROOT/modules/hardware/hardware_audit.sh"
    local settings_config="$KNOWNSTATE_ROOT/config/settings.conf"
    local overview_script="$KNOWNSTATE_ROOT/modules/overview/overview.sh"

    if grep -q '^TEMP_WARN_C=80$' "$settings_config" \
        && grep -q '^TEMP_CRIT_C=95$' "$settings_config" \
        && grep -q 'TEMP_WARN_C' "$hardware_script" \
        && grep -q 'TEMP_CRIT_C' "$hardware_script"; then
        record_pass "Thermal thresholds are configurable and used by hardware audit"
    else
        record_fail "Thermal thresholds are not wired through settings"
    fi

    if grep -q '^init_findings "hardware"$' "$hardware_script" \
        && grep -q 'knownstate_finish_report_module "hardware"' "$hardware_script" \
        && grep -qE '^[[:space:]]*finalize_findings$' "$KNOWNSTATE_ROOT/lib/common.sh"; then
        record_pass "Hardware audit uses the unified findings lifecycle"
    else
        record_fail "Hardware audit lacks the findings lifecycle"
    fi

    if grep -q 'hardware/hardware_audit.sh' "$overview_script"; then
        record_pass "Overview runs the hardware audit automatically"
    else
        record_fail "Overview does not run the hardware audit"
    fi

    if ( KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"

         mapfile -t synthetic_readings < <(thermal_sensor_readings \
             $'coretemp-isa-0000\nPackage id 0:  +63.0°C  (high = +100.0°C, crit = +100.0°C)\nCore 0:        +61.0°C  (high = +100.0°C, crit = +100.0°C)\ntemp1: N/A  (high = +100.0°C, crit = +100.0°C)\ntemp2: N/A(high = +100.0°C, crit = +100.0°C)\ntemp3:        +45.0°C')
         [[ ${#synthetic_readings[@]} -eq 3 ]] || exit 1
         [[ "${synthetic_readings[0]}" == "63" ]] || exit 2
         [[ "${synthetic_readings[1]}" == "61" ]] || exit 3
         peak=$(printf '%s\n' "${synthetic_readings[@]}" | thermal_peak)
         [[ "$peak" == "63" ]] || exit 4
    ) >/dev/null 2>&1; then
        record_pass "sensors parsing keeps live readings, not the high/crit columns"
    else
        record_fail "sensors parsing took a threshold or missed a reading"
    fi

    if ( KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"

         [[ "$(thermal_severity 62)" == $'PASS\tKNOWNSTATE_THERMAL_OK\tPeak temperature 62°C is below 80°C' ]] || exit 13
         [[ "$(thermal_severity "$TEMP_WARN_C")" == $'WARN\tKNOWNSTATE_THERMAL_HIGH\tPeak temperature is 80°C (warning threshold 80°C)' ]] || exit 14
         [[ "$(thermal_severity "$TEMP_CRIT_C")" == $'CRITICAL\tKNOWNSTATE_THERMAL_CRITICAL\tPeak temperature is 95°C (critical threshold 95°C)' ]] || exit 15
    ) >/dev/null 2>&1; then
        record_pass "Thermal thresholds map to PASS/WARN/CRITICAL at the boundaries"
    else
        record_fail "Thermal threshold severity mapping is wrong"
    fi

    if ( KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"

         command_exists() { [[ "$1" == "sensors" ]]; }
         sensors() { printf 'Adapter: ISA adapter\n'; }
         thermal_zone_readings() { printf '58\n'; }
         mapfile -t fallback_readings < <(thermal_readings)
         [[ ${#fallback_readings[@]} -eq 1 ]] || exit 23
         [[ "${fallback_readings[0]}" == "58" ]] || exit 24
    ) >/dev/null 2>&1; then
        record_pass "thermal_readings falls back to sysfs when sensors is silent"
    else
        record_fail "thermal_readings does not fall back to sysfs"
    fi

    if ( KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"

         mapfile -t decimal_readings < <(thermal_sensor_readings \
             $'Package id 0: +62.5°C  (high = +100.0°C, crit = +100.0°C)\ntemp1 (CPU): +70.0°C\ntemp2: +95.5°C')
         [[ ${#decimal_readings[@]} -eq 3 ]] || exit 26
         [[ "${decimal_readings[0]}" == "62" ]] || exit 27
         [[ "${decimal_readings[1]}" == "70" ]] || exit 28
         [[ "${decimal_readings[2]}" == "95" ]] || exit 29
    ) >/dev/null 2>&1; then
        record_pass "Decimal readings normalize to whole degrees and keep labels"
    else
        record_fail "Decimal readings are dropped or misparsed"
    fi

    local severity_findings
    severity_findings=$(mktemp "/tmp/knownstate_hardware_severity.XXXXXX")

    if ( KNOWNSTATE_SHARED_FINDINGS_FILE="$severity_findings"
         KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"
         init_findings hardware
         thermal_readings() { printf '90\n'; }
         check_thermal_sensors
         thermal_readings() { printf '96\n'; }
         check_thermal_sensors
         finalize_findings
    ) >/dev/null 2>&1 \
        && grep -q 'KNOWNSTATE_THERMAL_HIGH' "$severity_findings" \
        && grep -q 'KNOWNSTATE_THERMAL_CRITICAL' "$severity_findings"; then
        record_pass "WARN and CRITICAL peaks record their own findings end-to-end"
    else
        record_fail "WARN/CRITICAL branch does not record its finding"
    fi
    rm -f -- "$severity_findings"

    if ( KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"

         zone_root=$(mktemp -d "/tmp/knownstate_thermal.XXXXXX")
         mkdir -p "$zone_root/thermal_zone0" "$zone_root/thermal_zone1"
         printf '64000\n' > "$zone_root/thermal_zone0/temp"
         printf '71000\n' > "$zone_root/thermal_zone1/temp"
         mapfile -t zone_readings < <(thermal_zone_readings "$zone_root")
         rm -rf -- "$zone_root"

         [[ ${#zone_readings[@]} -eq 2 ]] || exit 5
         peak=$(printf '%s\n' "${zone_readings[@]}" | thermal_peak)
         [[ "$peak" == "71" ]] || exit 6
    ) >/dev/null 2>&1; then
        record_pass "sysfs thermal fallback converts millidegrees to degrees"
    else
        record_fail "sysfs thermal fallback is broken"
    fi

    if ( KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"

         journal_has_entries $'-- No entries --\n' && exit 16
         journal_has_entries $'-- Journal begins at Mon 2026-12-05\n' && exit 17
         journal_has_entries '' && exit 18
         journal_has_entries 'kernel: real line' || exit 22
    ) >/dev/null 2>&1; then
        record_pass "journal_has_entries rejects hint-only logs and accepts real lines"
    else
        record_fail "journal_has_entries misjudges empty or hint-only logs"
    fi

    local failed_journal_findings
    failed_journal_findings=$(mktemp "/tmp/knownstate_hardware_journal.XXXXXX")

    if ( KNOWNSTATE_SHARED_FINDINGS_FILE="$failed_journal_findings"
         KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"
         init_findings hardware
         command_exists() { [[ "$1" == "journalctl" ]]; }
         journalctl() { return 1; }
         check_thermal_throttling
         finalize_findings
    ) >/dev/null 2>&1 \
        && grep -q 'KNOWNSTATE_THERMAL_UNAVAILABLE' "$failed_journal_findings" \
        && ! grep -q 'KNOWNSTATE_THERMAL_THROTTLE_NONE' "$failed_journal_findings"; then
        record_pass "A failed kernel-log read is INFO, not a false no-throttling PASS"
    else
        record_fail "A failed kernel-log read reports a false PASS or nothing"
    fi
    rm -f -- "$failed_journal_findings"

    if ( KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"

         match_count=$(printf '%s\n' \
             'CPU0: Package temperature above threshold, cpu clock throttled' \
             'thermal thermal_zone0: throttling' \
             'usb 1-1: new high-speed USB device' \
             | thermal_throttle_signatures | wc -l)
         [[ "$match_count" == "2" ]] || exit 7
         no_match=$(printf '%s\n' 'usb 1-1: new high-speed USB device' \
             | thermal_throttle_signatures | wc -l)
         [[ "$no_match" == "0" ]] || exit 8
    ) >/dev/null 2>&1; then
        record_pass "Kernel throttling filter matches only real throttling lines"
    else
        record_fail "Kernel throttling filter is too broad or too narrow"
    fi

    if ( KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"

         passed='SMART overall-health self-assessment test result: PASSED'
         failed='SMART overall-health self-assessment test result: FAILED!'
         denied='Smartctl open device: /dev/sda failed: Permission denied'
         scsi='SMART Health Status: OK'

         [[ "$(smart_health_state "$passed")" == "ok" ]] || exit 9
         [[ "$(smart_health_state "$failed")" == "fail" ]] || exit 10
         [[ "$(smart_health_state "$denied")" == "unavailable" ]] || exit 11
         [[ "$(smart_health_state "$scsi")" == "ok" ]] || exit 12
    ) >/dev/null 2>&1; then
        record_pass "SMART health parses pass, fail, and permission-denied output"
    else
        record_fail "SMART health parsing misclassifies smartctl output"
    fi

    local smart_findings
    smart_findings=$(mktemp "/tmp/knownstate_hardware_smart.XXXXXX")

    if ( KNOWNSTATE_SHARED_FINDINGS_FILE="$smart_findings"
         KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"
         init_findings hardware
         command_exists() { [[ "$1" == "smartctl" ]]; }
         physical_block_devices() { printf '/dev/sda\n/dev/sdb\n'; }
         smartctl_health_output() {
             case "$1" in
                 /dev/sda) printf 'SMART overall-health self-assessment test result: PASSED\n' ;;
                 *) printf 'Smartctl open device: %s failed: Permission denied\n' "$1" ;;
             esac
         }
         check_drive_smart
         finalize_findings
    ) >/dev/null 2>&1 \
        && grep -q 'KNOWNSTATE_SMART_HEALTH_OK' "$smart_findings" \
        && grep -q 'KNOWNSTATE_SMART_UNAVAILABLE' "$smart_findings" \
        && ! grep -q 'KNOWNSTATE_SMART_HEALTH_FAIL' "$smart_findings"; then
        record_pass "Mixed SMART states emit both PASS and INFO findings"
    else
        record_fail "An unreadable drive is hidden behind a passing or failing one"
    fi
    rm -f -- "$smart_findings"

    if ( KNOWNSTATE_HARDWARE_NO_AUTORUN=1
         source "$hardware_script"

         mapfile -t disk_paths < <(printf '%s\n' 'sda disk' 'sda1 part' \
             'nvme10n1 disk' 'sr0 rom' 'zram0 disk' 'nbd0 disk' \
             'mmcblk0 disk' 'mmcblk0boot0 disk' 'mmcblk0rpmb disk' \
             | disk_device_paths)
         [[ ${#disk_paths[@]} -eq 3 ]] || exit 19
         [[ "${disk_paths[0]}" == "/dev/sda" ]] || exit 20
         [[ "${disk_paths[1]}" == "/dev/nvme10n1" ]] || exit 21
         [[ "${disk_paths[2]}" == "/dev/mmcblk0" ]] || exit 25
    ) >/dev/null 2>&1; then
        record_pass "lsblk device mapping keeps whole disks and skips partitions"
    else
        record_fail "lsblk device mapping includes partitions or misses disks"
    fi

    if grep -q -- 'sudo -n smartctl' "$hardware_script" \
        && ! grep -qE '^[[:space:]]*sudo smartctl' "$hardware_script" \
        && grep -q 'Permission denied' "$hardware_script"; then
        record_pass "SMART check only escalates non-interactively"
    else
        record_fail "SMART check may prompt for a sudo password"
    fi

    local reports_dir="$KNOWNSTATE_REPORTS_DIR"
    local guard_before guard_after guard_findings guard_output

    guard_before=$(find "$reports_dir" -maxdepth 1 -name 'hardware_*.txt' | wc -l)
    guard_findings=$(mktemp "/tmp/knownstate_hardware_guard.XXXXXX")
    guard_output=$(KNOWNSTATE_OVERVIEW_MODE=1 \
        KNOWNSTATE_SHARED_FINDINGS_FILE="$guard_findings" \
        bash "$hardware_script" 2>&1)
    guard_after=$(find "$reports_dir" -maxdepth 1 -name 'hardware_*.txt' | wc -l)

    if (( guard_after == guard_before )) \
        && [[ "$guard_output" == *"Thermal Sensors"* ]] \
        && [[ "$guard_output" == *"Drive SMART Health"* ]]; then
        record_pass "Overview mode writes no standalone hardware report"
    else
        record_fail "Overview mode changed the hardware report contract"
    fi
    rm -f -- "$guard_findings"

    local probe_status
    probe_status() {
        local status=0
        "$@" >/dev/null 2>&1 || status=$?
        printf '%s' "$status"
    }

    if [[ "$(probe_status bash "$hardware_script" --bogus)" == "2" ]] \
        && [[ "$(probe_status bash "$hardware_script" --help)" == "0" ]]; then
        record_pass "hardware rejects unknown flags (2) and help exits 0"
    else
        record_fail "hardware CLI argument contract is broken"
    fi

    local report_dir="$KNOWNSTATE_REPORTS_DIR"
    local quiet_output quiet_lines report_file

    quiet_output=$(bash "$hardware_script" --quiet 2>&1)
    quiet_lines=$(printf '%s\n' "$quiet_output" | wc -l)
    report_file=$(ls -1t "$report_dir"/hardware_*.txt 2>/dev/null | head -n 1 || true)

    if [[ "$quiet_lines" == "2" ]] \
        && [[ -s "$report_file" ]] \
        && [[ "$quiet_output" == "KNOWNSTATE HARDWARE & THERMAL AUDIT: "* ]]; then
        record_pass "hardware --quiet prints two lines and saves the report"
    else
        record_fail "hardware --quiet printed $quiet_lines line(s)"
    fi
}

# ------------------------------------------------------------
# 18. Report capture parity for every standalone audit
# ------------------------------------------------------------

test_report_capture_parity() {
    section "18. Standalone Report Capture Parity"

    local reports_dir="$KNOWNSTATE_REPORTS_DIR"
    local entry name script marker title
    local before after status output report_file line_count
    local sandbox_home=""

    local -a modules=(
        "health|$KNOWNSTATE_ROOT/modules/health/health_check.sh|System Overview|KNOWNSTATE SYSTEM HEALTH AUDIT"
        "boot|$KNOWNSTATE_ROOT/modules/boot/boot_audit.sh|System Boot Timing|KNOWNSTATE BOOT & KERNEL AUDIT"
        "network|$KNOWNSTATE_ROOT/modules/network/network_audit.sh|Network Interfaces & Default Gateway|KNOWNSTATE NETWORK AUDIT"
        "storage|$KNOWNSTATE_ROOT/modules/storage/storage_audit.sh|Mounted Filesystem Overview|KNOWNSTATE STORAGE AUDIT"
        "packages|$KNOWNSTATE_ROOT/modules/packages/package_audit.sh|Package Database Integrity|KNOWNSTATE PACKAGES AUDIT"
    )

    sandbox_home=$(mktemp -d "/tmp/knownstate_capture_home.XXXXXX")

    for entry in "${modules[@]}"; do
        IFS='|' read -r name script marker title <<< "$entry"

        local -a run_env=()
        [[ "$name" == "storage" ]] && run_env=(HOME="$sandbox_home")

        before=$(find "$reports_dir" -maxdepth 1 -name "${name}_*.txt" | wc -l)
        output=$(env "${run_env[@]}" bash "$script" 2>&1)
        status=$?
        after=$(find "$reports_dir" -maxdepth 1 -name "${name}_*.txt" | wc -l)
        report_file=$(ls -1t "$reports_dir"/"${name}"_*.txt 2>/dev/null | head -n 1 || true)

        if (( status == 0 )) && (( after == before + 1 )) \
            && [[ -s "$report_file" ]] \
            && grep -qF "$marker" "$report_file" \
            && grep -q 'Report saved to:' "$report_file"; then
            record_pass "$name default run saves reports/${name}_<stamp>.txt"
        else
            record_fail "$name default run did not save its report (exit $status)"
        fi

        if [[ "$output" == *"$title"* ]] \
            && [[ "$output" == *"CONCERNS ("* ]] \
            && [[ "$output" == *"Full detail: knownstate $name --full"* ]] \
            && [[ "$output" != *"$marker"* ]]; then
            record_pass "$name terminal shows the compact digest only"
        else
            record_fail "$name terminal output is not compact"
        fi

        output=$(env "${run_env[@]}" bash "$script" --quiet 2>&1)
        status=$?
        line_count=$(printf '%s\n' "$output" | wc -l)
        if (( status == 0 )) && (( line_count == 2 )) \
            && [[ "$output" == "$title: "* ]] \
            && [[ "$output" == *"Report: "* ]]; then
            record_pass "$name --quiet prints counts and the report path only"
        else
            record_fail "$name --quiet printed $line_count line(s): $output"
        fi

        output=$(env "${run_env[@]}" bash "$script" --full 2>&1)
        status=$?
        if (( status == 0 )) \
            && [[ "$output" == *"$marker"* ]] \
            && [[ "$output" == *"Report saved to:"* ]]; then
            record_pass "$name --full streams the complete saved report"
        else
            record_fail "$name --full did not stream the full report"
        fi

        local probe_status=0
        env "${run_env[@]}" bash "$script" --bogus >/dev/null 2>&1 || probe_status=$?
        local help_status=0
        env "${run_env[@]}" bash "$script" --help >/dev/null 2>&1 || help_status=$?
        if (( probe_status == 2 )) && (( help_status == 0 )); then
            record_pass "$name rejects unknown flags (2) and help exits 0"
        else
            record_fail "$name CLI argument contract is broken"
        fi

        before=$(find "$reports_dir" -maxdepth 1 -name "${name}_*.txt" | wc -l)
        local guard_findings
        guard_findings=$(mktemp "/tmp/knownstate_${name}_guard.XXXXXX")
        output=$(KNOWNSTATE_OVERVIEW_MODE=1 KNOWNSTATE_SHARED_FINDINGS_FILE="$guard_findings" \
            env "${run_env[@]}" bash "$script" 2>&1)
        status=$?
        after=$(find "$reports_dir" -maxdepth 1 -name "${name}_*.txt" | wc -l)

        if (( status == 0 )) && (( after == before )) \
            && [[ "$output" == *"$marker"* ]]; then
            record_pass "$name overview mode writes no standalone report"
        else
            record_fail "$name overview-mode guard changed the report contract"
        fi
        rm -f -- "$guard_findings"
    done

    rm -rf -- "$sandbox_home"
}

# ------------------------------------------------------------
# 19. Scheduled report timers
# ------------------------------------------------------------

test_report_timers() {
    section "19. Scheduled Report Timers"

    local engine="$KNOWNSTATE_ROOT/lib/timer_engine.py"
    local timers_script="$KNOWNSTATE_ROOT/modules/timers/report_timers.sh"
    local pair keyword expected actual
    local output status sandbox
    local service_unit timer_unit first_systemctl

    for pair in \
        "hourly|*-*-* *:00:00" \
        "daily|*-*-* 06:00:00" \
        "weekly|Mon *-*-* 06:00:00" \
        "monthly|*-*-01 06:00:00"; do
        keyword="${pair%%|*}"
        expected="${pair#*|}"
        actual=$(python3 "$engine" to-oncalendar "$keyword" 2>/dev/null || true)
        if [[ "$actual" != "$expected" ]]; then
            record_fail "interval '$keyword' mapped to '$actual', expected '$expected'"
            return
        fi
    done
    record_pass "timer intervals map hourly/daily/weekly/monthly"

    actual=$(python3 "$engine" to-oncalendar "Mon..Fri *-*-* 07:00:00" 2>/dev/null || true)
    if [[ "$actual" == "Mon..Fri *-*-* 07:00:00" ]]; then
        record_pass "custom OnCalendar expressions are preserved"
    else
        record_fail "custom OnCalendar expression changed to '$actual'"
    fi

    local bad_status=0
    python3 "$engine" to-oncalendar "not-a-schedule" >/dev/null 2>&1 || bad_status=$?
    local empty_status=0
    python3 "$engine" to-oncalendar "" >/dev/null 2>&1 || empty_status=$?
    if (( bad_status == 2 )) && (( empty_status == 2 )); then
        record_pass "invalid report intervals are rejected with exit 2"
    else
        record_fail "invalid report interval validation is broken"
    fi

    for pair in "overview|weekly" "health|daily" "duplicates|monthly"; do
        keyword="${pair%%|*}"
        expected="${pair#*|}"
        actual=$(python3 "$engine" default-interval "$keyword" 2>/dev/null || true)
        if [[ "$actual" != "$expected" ]]; then
            record_fail "default interval for '$keyword' is '$actual', expected '$expected'"
            return
        fi
    done
    record_pass "built-in default intervals match the documented schedule"

    # `%h` is only valid for the documented default install location; any
    # other checkout (relocated clone, tarball extract) must render the
    # resolved absolute root instead. Neither form may carry a personal path.
    local personal_home="/home/j""w"
    local expected_exec
    # render_service compares Path objects, which normalize a trailing slash;
    # normalize HOME the same way so the expectation matches the engine.
    if [[ "$KNOWNSTATE_ROOT" == "${HOME%/}/Knownstate" ]]; then
        expected_exec='ExecStart="%h/Knownstate/knownstate"'
    else
        expected_exec="ExecStart=\"$KNOWNSTATE_ROOT/knownstate\""
    fi

    service_unit=$(python3 "$engine" render-service overview \
        "$KNOWNSTATE_ROOT" "$HOME" 2>/dev/null || true)
    # A relocated checkout may itself live under the personal home; normalize
    # the resolved root before scanning so only an extra hardcoded home path
    # fails this guard.
    local service_public="${service_unit//$KNOWNSTATE_ROOT/<KNOWNSTATE_ROOT>}"
    if [[ "$service_unit" == *"Type=oneshot"* ]] \
        && [[ "$service_unit" == *"overview --quiet"* ]] \
        && [[ "$service_unit" == *"$expected_exec"* ]] \
        && [[ "$service_public" != *"$personal_home"* ]]; then
        record_pass "service units run the audit with --quiet and a portable path"
    else
        record_fail "service unit rendering is missing --quiet, uses the wrong root form, or hardcodes a home path"
    fi

    service_unit=$(python3 "$engine" render-service overview \
        "/opt/Knownstate" "$HOME" 2>/dev/null || true)
    if [[ "$service_unit" == *'ExecStart="/opt/Knownstate/knownstate"'* ]] \
        && [[ "$service_unit" != *'%h/Knownstate/knownstate'* ]]; then
        record_pass "service units point at a relocated KNOWNSTATE_ROOT"
    else
        record_fail "relocated service unit path is missing or still uses %h"
    fi

    timer_unit=$(python3 "$engine" render-timer overview weekly 2>/dev/null || true)
    if [[ "$timer_unit" == *"OnCalendar=Mon *-*-* 06:00:00"* ]] \
        && [[ "$timer_unit" == *"Persistent=true"* ]] \
        && [[ "$timer_unit" == *"Unit=knownstate-report-overview.service"* ]] \
        && [[ "$timer_unit" == *"WantedBy=timers.target"* ]]; then
        record_pass "timer units carry the calendar, unit, and persistence contract"
    else
        record_fail "timer unit rendering is incomplete"
    fi

    local report missing=()
    for report in overview health boot network storage security \
        packages maintenance hardware duplicates; do
        grep -q "^TIMER_INTERVAL_${report^^}=" \
            "$KNOWNSTATE_ROOT/config/settings.conf" || missing+=("$report")
    done
    if (( ${#missing[@]} == 0 )); then
        record_pass "settings.conf documents all ten timer interval keys"
    else
        record_fail "settings.conf is missing timer keys: ${missing[*]}"
    fi

    sandbox=$(mktemp -d "/tmp/knownstate_timers.XXXXXX")
    service_unit="$sandbox/knownstate-report-overview.service"
    timer_unit="$sandbox/knownstate-report-overview.timer"

    output=$(KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" enable overview 2>&1)
    status=$?
    first_systemctl=$(printf '%s\n' "$output" | grep '^systemctl --user ' | head -n 1)

    if (( status == 0 )) && [[ -f "$service_unit" ]] && [[ -f "$timer_unit" ]] \
        && grep -q 'overview --quiet' "$service_unit" \
        && grep -q 'OnCalendar=Mon \*-\*-\* 06:00:00' "$timer_unit" \
        && [[ "$first_systemctl" == "systemctl --user daemon-reload" ]]; then
        record_pass "timer enable renders both units and reloads before enabling"
    else
        record_fail "timer enable did not render or order its units correctly"
    fi

    output=$(KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" interval overview hourly 2>&1)
    status=$?
    if (( status == 0 )) && grep -q 'OnCalendar=\*-\*-\* \*:00:00' "$timer_unit"; then
        record_pass "timer interval rewrites the calendar expression"
    else
        record_fail "timer interval did not update the calendar"
    fi

    local invalid_status=0
    KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" interval overview not-a-schedule >/dev/null 2>&1 \
        || invalid_status=$?
    if (( invalid_status == 2 )); then
        record_pass "timer interval rejects invalid values with exit 2"
    else
        record_fail "timer interval accepted an invalid value (exit $invalid_status)"
    fi

    output=$(KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" interval overview default 2>&1)
    status=$?
    if (( status == 0 )) \
        && grep -q 'OnCalendar=Mon \*-\*-\* 06:00:00' "$timer_unit"; then
        record_pass "timer interval default restores the configured schedule"
    else
        record_fail "timer interval default did not restore the schedule"
    fi

    output=$(KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" interval overview "Mon..Fri *-*-* 07:00:00" 2>&1)
    status=$?
    if (( status == 0 )) \
        && grep -q 'OnCalendar=Mon..Fri \*-\*-\* 07:00:00' "$timer_unit"; then
        record_pass "timer interval stores a custom calendar expression"
    else
        record_fail "timer interval did not store the custom calendar"
    fi

    output=$(KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" enable overview 2>&1)
    status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"Timer already enabled"* ]] \
        && grep -q 'OnCalendar=Mon..Fri \*-\*-\* 07:00:00' "$timer_unit"; then
        record_pass "timer enable keeps a custom calendar while already enabled"
    else
        record_fail "timer enable rewrote a custom calendar while already enabled"
    fi

    KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" disable overview >/dev/null 2>&1

    output=$(KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" interval overview monthly 2>&1)
    status=$?
    if (( status == 0 )) && grep -q 'OnCalendar=\*-\*-01 06:00:00' "$timer_unit"; then
        record_pass "timer interval stores a custom calendar while disabled"
    else
        record_fail "timer interval did not store the custom calendar while disabled"
    fi

    output=$(KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" enable overview 2>&1)
    status=$?
    if (( status == 0 )) \
        && grep -q 'OnCalendar=\*-\*-01 06:00:00' "$timer_unit" \
        && [[ "$output" == *"Enabled scheduled overview report (OnCalendar: *-*-01 06:00:00)"* ]]; then
        record_pass "timer enable preserves a custom calendar over the settings default"
    else
        record_fail "timer enable overwrote a custom calendar with the settings default"
    fi

    output=$(KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" status 2>&1)
    status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"KNOWNSTATE SCHEDULED REPORT TIMERS"* ]] \
        && [[ "$output" == *"overview"* ]] \
        && [[ "$output" == *"duplicates"* ]]; then
        record_pass "timer status lists every report type"
    else
        record_fail "timer status did not list the report types"
    fi

    output=$(KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" disable overview 2>&1)
    status=$?
    if (( status == 0 )) && [[ -f "$timer_unit" ]] \
        && [[ "$output" == *"disable --now knownstate-report-overview.timer"* ]]; then
        record_pass "timer disable stops the timer and keeps its units"
    else
        record_fail "timer disable did not keep its units"
    fi

    output=$(KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" reset overview 2>&1)
    status=$?
    if (( status == 0 )) && [[ ! -f "$service_unit" ]] && [[ ! -f "$timer_unit" ]]; then
        record_pass "timer reset removes both unit files"
    else
        record_fail "timer reset left unit files behind"
    fi

    local second_reset_status=0
    KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" reset overview >/dev/null 2>&1 || second_reset_status=$?
    local unknown_status=0
    KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" enable no-such-report >/dev/null 2>&1 || unknown_status=$?
    local bogus_status=0
    KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" --bogus >/dev/null 2>&1 || bogus_status=$?
    local help_status=0
    KNOWNSTATE_TIMER_UNIT_DIR="$sandbox" KNOWNSTATE_TIMER_DRY_RUN=1 \
        bash "$timers_script" help >/dev/null 2>&1 || help_status=$?
    if (( second_reset_status == 0 )) && (( unknown_status == 2 )) \
        && (( bogus_status == 2 )) && (( help_status == 0 )); then
        record_pass "timer CLI is idempotent and rejects invalid input with exit 2"
    else
        record_fail "timer CLI argument contract is broken"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 20. Dual report retention
# ------------------------------------------------------------

test_report_retention() {
    section "20. Dual Report Retention"

    local engine="$KNOWNSTATE_ROOT/lib/report_retention.py"
    local sandbox reports settings output status count
    local before_count after_count auto clean clean_status
    local saved_reports saved_settings

    sandbox=$(mktemp -d "/tmp/knownstate_retention.XXXXXX")
    reports="$sandbox/reports"
    settings="$sandbox/settings.conf"
    mkdir -p "$reports"

    cat > "$settings" <<'EOF'
REPORT_RETENTION_DAYS=30
MAX_REPORTS_OVERVIEW=2
MAX_REPORTS_HEALTH=1
MAX_REPORTS_DUPLICATES=1
EOF

    touch "$reports/overview_20260101_000000_000000000.txt"
    touch "$reports/overview_20260101_000000_000000000.csv"
    touch "$reports/overview_20260102_000000_000000000.txt"
    touch "$reports/overview_20260103_000000_000000000.txt"
    touch "$reports/overview_20260104_000000_000000000.txt"
    touch "$reports/overview_notes.txt"
    touch "$reports/health_20260101_000000.txt"
    touch "$reports/health_20260102_000000.txt"
    touch "$reports/duplicates_20260101_000000_000000.txt"
    touch "$reports/duplicates_20260101_000000_000000.csv"
    touch "$reports/duplicates_20260102_000000_000000.txt"
    touch "$reports/diagnostics_20260101_000000.txt"

    output=$(python3 "$engine" select --reports-dir "$reports" --all \
        --settings "$settings" 2>&1)
    status=$?
    count=$(printf '%s\n' "$output" | grep -c . || true)

    if (( status == 0 )) && (( count == 6 )) \
        && grep -q 'overview_20260101_.*\.csv' <<< "$output" \
        && grep -q 'overview_20260101_.*\.txt' <<< "$output" \
        && grep -q 'overview_20260102_' <<< "$output" \
        && ! grep -q 'overview_20260103_' <<< "$output" \
        && ! grep -q 'overview_notes.txt' <<< "$output" \
        && grep -q 'health_20260101_' <<< "$output" \
        && ! grep -q 'health_20260102_' <<< "$output" \
        && grep -q 'duplicates_20260101_.*\.csv' <<< "$output" \
        && ! grep -q 'duplicates_20260102_' <<< "$output" \
        && ! grep -q 'diagnostics_' <<< "$output"; then
        record_pass "retention caps remove only the oldest paired reports per type"
    else
        record_fail "retention selection is incorrect: $output"
    fi

    output=$(python3 "$engine" select --reports-dir "$reports" \
        --type overview --max overview=0 --days 30 --settings "$settings" 2>&1)
    if [[ -z "$output" ]]; then
        record_pass "MAX_REPORTS_* = 0 disables count pruning"
    else
        record_fail "MAX_REPORTS_* = 0 still selected reports: $output"
    fi

    touch -d '40 days ago' "$reports/overview_20260103_000000_000000000.txt"
    touch "$reports/overview_20260103_000000_000000000.csv"
    touch -d '40 days ago' "$reports/overview_20260103_000000_000000000.csv"
    output=$(python3 "$engine" select --reports-dir "$reports" \
        --type overview --max overview=99 --days 30 --settings "$settings" 2>&1)
    if [[ "$output" == *"overview_20260103_000000_000000000.txt"* \
        && "$output" == *"overview_20260103_000000_000000000.csv"* ]]; then
        record_pass "age retention pairs .txt and .csv together"
    else
        record_fail "age retention did not select the paired files: $output"
    fi

    before_count=$(find "$reports" -type f | wc -l)
    output=$(python3 "$engine" prune --reports-dir "$reports" \
        --type duplicates --settings "$settings" --dry-run 2>&1)
    after_count=$(find "$reports" -type f | wc -l)
    if (( before_count == after_count )) && [[ "$output" == *"would-remove"* ]]; then
        record_pass "retention dry-run previews without deleting"
    else
        record_fail "retention dry-run changed files or printed no preview"
    fi

    python3 "$engine" prune --reports-dir "$reports" \
        --type duplicates --settings "$settings" >/dev/null 2>&1
    output=$(python3 "$engine" prune --reports-dir "$reports" \
        --type duplicates --settings "$settings" 2>&1)
    if [[ ! -e "$reports/duplicates_20260101_000000_000000.txt" ]] \
        && [[ ! -e "$reports/duplicates_20260101_000000_000000.csv" ]] \
        && [[ "$output" != *$'removed '* ]]; then
        record_pass "retention prune is paired and idempotent"
    else
        record_fail "retention prune left paired files or was not idempotent: $output"
    fi

    auto="$sandbox/auto"
    mkdir -p "$auto/reports"
    cp "$settings" "$auto/settings.conf"
    touch "$auto/reports/health_20260101_000000.txt"
    touch "$auto/reports/health_20260102_000000.txt"
    touch "$auto/reports/boot_20260101_000000.txt"

    saved_reports="$KNOWNSTATE_REPORTS_DIR"
    saved_settings="$KNOWNSTATE_SETTINGS_FILE"
    KNOWNSTATE_REPORTS_DIR="$auto/reports"
    KNOWNSTATE_SETTINGS_FILE="$auto/settings.conf"
    knownstate_prune_reports health >/dev/null 2>&1
    KNOWNSTATE_REPORTS_DIR="$saved_reports"
    KNOWNSTATE_SETTINGS_FILE="$saved_settings"

    if [[ ! -e "$auto/reports/health_20260101_000000.txt" ]] \
        && [[ -e "$auto/reports/health_20260102_000000.txt" ]] \
        && [[ -e "$auto/reports/boot_20260101_000000.txt" ]]; then
        record_pass "automatic pruning honors report dir and settings overrides"
    else
        record_fail "automatic pruning used the wrong report dir or settings"
    fi

    zero="$sandbox/zero"
    zero_current="health_$(date '+%Y%m%d_%H%M%S').txt"
    mkdir -p "$zero/reports"
    cat > "$zero/settings.conf" <<'EOF'
REPORT_RETENTION_DAYS=0
MAX_REPORTS_HEALTH=30
EOF

    touch -d '40 days ago' "$zero/reports/health_20250101_000000.txt"
    touch "$zero/reports/$zero_current"

    saved_reports="$KNOWNSTATE_REPORTS_DIR"
    saved_settings="$KNOWNSTATE_SETTINGS_FILE"
    KNOWNSTATE_REPORTS_DIR="$zero/reports"
    KNOWNSTATE_SETTINGS_FILE="$zero/settings.conf"
    knownstate_prune_reports health >/dev/null 2>&1
    KNOWNSTATE_REPORTS_DIR="$saved_reports"
    KNOWNSTATE_SETTINGS_FILE="$saved_settings"

    if [[ ! -e "$zero/reports/health_20250101_000000.txt" ]] \
        && [[ -e "$zero/reports/$zero_current" ]]; then
        record_pass "zero-day retention prunes older days but keeps today's report"
    else
        record_fail "zero-day retention removed the current report or kept an old one"
    fi

    clean="$sandbox/clean"
    mkdir -p "$clean/reports"
    cat > "$clean/settings.conf" <<'EOF'
REPORT_RETENTION_DAYS=30
MAX_REPORTS_OVERVIEW=12
MAX_REPORTS_HEALTH=1
MAX_REPORTS_DUPLICATES=1
EOF

    touch "$clean/reports/overview_20251201_000000.txt"
    touch "$clean/reports/overview_20251201_000000.csv"
    touch -d '40 days ago' "$clean/reports/overview_20251201_000000.txt"
    touch -d '40 days ago' "$clean/reports/overview_20251201_000000.csv"
    touch "$clean/reports/health_20251201_000000.txt"
    touch "$clean/reports/health_20251202_000000.txt"
    touch "$clean/reports/duplicates_20251201_000000_000000.txt"
    touch "$clean/reports/duplicates_20251201_000000_000000.csv"
    touch "$clean/reports/duplicates_20251202_000000_000000.txt"
    touch "$clean/reports/notes.txt"

    clean_status=0
    KNOWNSTATE_REPORTS_DIR="$clean/reports" \
        KNOWNSTATE_SETTINGS_FILE="$clean/settings.conf" \
        bash "$KNOWNSTATE_ROOT/modules/maintenance/maintenance_actions.sh" \
        clean-reports --auto > "$sandbox/clean.out" 2>&1 || clean_status=$?

    if (( clean_status == 0 )) \
        && [[ ! -e "$clean/reports/overview_20251201_000000.txt" ]] \
        && [[ ! -e "$clean/reports/overview_20251201_000000.csv" ]] \
        && [[ ! -e "$clean/reports/health_20251201_000000.txt" ]] \
        && [[ ! -e "$clean/reports/duplicates_20251201_000000_000000.txt" ]] \
        && [[ ! -e "$clean/reports/duplicates_20251201_000000_000000.csv" ]] \
        && [[ -e "$clean/reports/health_20251202_000000.txt" ]] \
        && [[ -e "$clean/reports/duplicates_20251202_000000_000000.txt" ]] \
        && [[ -e "$clean/reports/notes.txt" ]]; then
        record_pass "clean-reports applies age and count caps without touching non-reports"
    else
        record_fail "clean-reports sandbox failed (exit $clean_status): $(tail -n 4 "$sandbox/clean.out")"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 21. Desktop notifications
# ------------------------------------------------------------

test_report_notifications() {
    section "21. Desktop Notifications"

    local engine="$KNOWNSTATE_ROOT/lib/notify_engine.py"
    local timers="$KNOWNSTATE_ROOT/modules/timers/report_timers.sh"
    local sandbox findings out status state_dir units settings
    local before_hash after_hash saved_display saved_wayland saved_dbus
    local saved_log="${KNOWNSTATE_LOG_FILE}"

    sandbox=$(mktemp -d "/tmp/knownstate_notify.XXXXXX")
    state_dir="$sandbox/state"
    findings="$sandbox/findings.tsv"

    add_finding() {
        local file="$1" severity="$2" finding_id="$3" message="$4"
        printf '2026-12-06 12:00:00\thealth\t%s\t%s\t%s\t\tUNIT=test.service\n' \
            "$severity" "$finding_id" "$message" >> "$file"
    }

    : > "$findings"
    add_finding "$findings" WARN KNOWNSTATE_TEST_WARN "Root filesystem is nearly full"

    out=$(python3 "$engine" report --type health --findings "$findings" \
        --report "$sandbox/reports/health_1.txt" \
        --catalog "$KNOWNSTATE_CATALOG_FILE" --state-dir "$state_dir" \
        --deliver yes --dry-run 2>&1)
    if [[ "$out" == *"TITLE=Knownstate Health — REVIEW"* \
        && "$out" == *"URGENCY=normal"* \
        && "$out" == *"First report — baseline established."* \
        && "$out" == *"New concerns (1)"* ]]; then
        record_pass "first notification establishes a baseline with new concerns"
    else
        record_fail "first notification payload is incorrect: $out"
    fi

    out=$(python3 "$engine" report --type health --findings "$findings" \
        --report "$sandbox/reports/health_2.txt" \
        --catalog "$KNOWNSTATE_CATALOG_FILE" --state-dir "$state_dir" \
        --deliver yes --dry-run 2>&1)
    if [[ "$out" == *"No new concerns."* ]]; then
        record_pass "recurring findings do not notify twice"
    else
        record_fail "recurring finding was reported as new: $out"
    fi

    add_finding "$findings" CRITICAL KNOWNSTATE_TEST_CRITICAL "Root filesystem is critically full"
    out=$(python3 "$engine" report --type health --findings "$findings" \
        --report "$sandbox/reports/health_3.txt" \
        --catalog "$KNOWNSTATE_CATALOG_FILE" --state-dir "$state_dir" \
        --deliver yes --dry-run 2>&1)
    if [[ "$out" == *"TITLE=Knownstate Health — CRITICAL"* \
        && "$out" == *"URGENCY=critical"* \
        && "$out" == *"[CRITICAL] (health) Root filesystem is critically full"* ]]; then
        record_pass "new critical finding maps to critical urgency"
    else
        record_fail "new critical notification payload is incorrect: $out"
    fi

    : > "$findings"
    add_finding "$findings" NOTICE KNOWNSTATE_TEST_NOTICE "A recurring notice"
    rm -rf -- "$sandbox/state_no"
    out=$(python3 "$engine" report --type health --findings "$findings" \
        --report "$sandbox/reports/health_4.txt" \
        --catalog "$KNOWNSTATE_CATALOG_FILE" --state-dir "$sandbox/state_no" \
        --deliver no 2>&1)
    if [[ -f "$sandbox/state_no/health.json" ]] && [[ -z "$out" ]]; then
        record_pass "notification state records without delivery"
    else
        record_fail "notification state was not recorded with delivery off"
    fi

    local helper_findings helper_report helper_state helper_log
    helper_findings="$sandbox/helper_findings.tsv"
    helper_report="$sandbox/reports/helper.txt"
    helper_state="$sandbox/helper_state"
    helper_log="$sandbox/helper.log"
    : > "$helper_findings"
    add_finding "$helper_findings" WARN KNOWNSTATE_TEST_HELPER "A helper warning"
    : > "$helper_log"

    KNOWNSTATE_NOTIFY_STATE_DIR="$helper_state"
    KNOWNSTATE_LOG_FILE="$helper_log"
    KNOWNSTATE_NOTIFY_DRY_RUN=1
    KNOWNSTATE_NOTIFY_REQUESTED=0
    KNOWNSTATE_TIMER_NOTIFY=0
    knownstate_notify_report health "$helper_findings" "$helper_report"
    if [[ -f "$helper_state/health.json" ]] && [[ ! -s "$helper_log" ]]; then
        record_pass "manual runs record state without notifying when disabled"
    else
        record_fail "disabled notifications still delivered or recorded nothing"
    fi

    KNOWNSTATE_NOTIFY_REQUESTED=1
    knownstate_notify_report health "$helper_findings" "$helper_report"
    if grep -q 'TITLE=Knownstate Health' "$helper_log"; then
        record_pass "--notify requests a notification even when disabled"
    else
        record_fail "--notify did not produce a notification payload"
    fi

    KNOWNSTATE_NOTIFY_REQUESTED=0
    KNOWNSTATE_TIMER_NOTIFY=1
    knownstate_notify_report health "$helper_findings" "$helper_report"
    if grep -q 'TITLE=Knownstate Health' "$helper_log"; then
        record_pass "scheduled drop-in notifications are delivered when enabled"
    else
        record_fail "scheduled notification gating failed"
    fi

    saved_display="${DISPLAY:-}"
    saved_wayland="${WAYLAND_DISPLAY:-}"
    saved_dbus="${DBUS_SESSION_BUS_ADDRESS:-}"
    unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
    KNOWNSTATE_NOTIFY_DRY_RUN=0
    KNOWNSTATE_NOTIFY_REQUESTED=1
    KNOWNSTATE_TIMER_NOTIFY=0
    KNOWNSTATE_NOTIFY_SEND="$(command -v true)"
    KNOWNSTATE_LOG_FILE="$sandbox/session.log"
    : > "$KNOWNSTATE_LOG_FILE"
    status=0
    knownstate_notify_report health "$helper_findings" "$helper_report" || status=$?
    if (( status == 0 )) && grep -q 'no graphical/D-Bus session' "$KNOWNSTATE_LOG_FILE"; then
        record_pass "headless notification degrades to INFO and exits 0"
    else
        record_fail "headless notification did not degrade cleanly"
    fi
    export DISPLAY="$saved_display"
    export WAYLAND_DISPLAY="$saved_wayland"
    export DBUS_SESSION_BUS_ADDRESS="$saved_dbus"

    KNOWNSTATE_OVERVIEW_MODE=1
    KNOWNSTATE_NOTIFY_DRY_RUN=1
    KNOWNSTATE_NOTIFY_REQUESTED=1
    KNOWNSTATE_TIMER_NOTIFY=0
    KNOWNSTATE_NOTIFY_STATE_DIR="$sandbox/overview_state"
    knownstate_notify_report health "$helper_findings" "$helper_report"
    if [[ ! -e "$sandbox/overview_state/health.json" ]]; then
        record_pass "overview mode suppresses per-module notifications"
    else
        record_fail "overview mode recorded a per-module notification"
    fi
    unset KNOWNSTATE_OVERVIEW_MODE
    KNOWNSTATE_NOTIFY_REQUESTED=0

    units="$sandbox/units"
    settings="$sandbox/settings.conf"
    mkdir -p "$units"
    cp "$KNOWNSTATE_ROOT/config/settings.conf" "$settings"
    settings_before=$(sha256sum "$settings" | cut -d' ' -f1)
    printf '[Service]\nExecStart=/usr/bin/true\n' \
        > "$units/knownstate-report-health.service"
    before_hash=$(sha256sum "$units/knownstate-report-health.service" | cut -d' ' -f1)

    status=0
    KNOWNSTATE_TIMER_UNIT_DIR="$units" KNOWNSTATE_TIMER_DRY_RUN=1 \
        KNOWNSTATE_SETTINGS_FILE="$settings" \
        bash "$timers" notify on >/dev/null 2>&1 || status=$?
    after_hash=$(sha256sum "$units/knownstate-report-health.service" | cut -d' ' -f1)
    if (( status == 0 )) \
        && grep -q '^TIMER_NOTIFY_ENABLED=true' "$sandbox/local.conf" \
        && [[ "$(sha256sum "$settings" | cut -d' ' -f1)" == "$settings_before" ]] \
        && [[ -f "$units/knownstate-report-health.service.d/notify.conf" ]] \
        && [[ "$before_hash" == "$after_hash" ]]; then
        record_pass "timer notify on persists local.conf and adds a drop-in"
    else
        record_fail "timer notify on did not reconcile the drop-in safely"
    fi

    status=0
    out=$(KNOWNSTATE_TIMER_UNIT_DIR="$units" KNOWNSTATE_TIMER_DRY_RUN=1 \
        KNOWNSTATE_SETTINGS_FILE="$settings" \
        bash "$timers" notify status 2>&1) || status=$?
    if (( status == 0 )) && [[ "$out" == *"Timer drop-ins: 1"* ]]; then
        record_pass "timer notify status reports setting and drop-in coverage"
    else
        record_fail "timer notify status is incomplete: $out"
    fi

    status=0
    KNOWNSTATE_TIMER_UNIT_DIR="$units" KNOWNSTATE_TIMER_DRY_RUN=1 \
        KNOWNSTATE_SETTINGS_FILE="$settings" \
        bash "$timers" notify off >/dev/null 2>&1 || status=$?
    if (( status == 0 )) \
        && grep -q '^TIMER_NOTIFY_ENABLED=false' "$sandbox/local.conf" \
        && [[ "$(sha256sum "$settings" | cut -d' ' -f1)" == "$settings_before" ]] \
        && [[ ! -e "$units/knownstate-report-health.service.d/notify.conf" ]]; then
        record_pass "timer notify off removes the drop-in and keeps settings.conf intact"
    else
        record_fail "timer notify off did not remove the drop-in"
    fi

    status=0
    KNOWNSTATE_TIMER_UNIT_DIR="$units" KNOWNSTATE_TIMER_DRY_RUN=1 \
        KNOWNSTATE_SETTINGS_FILE="$settings" \
        bash "$timers" notify maybe >/dev/null 2>&1 || status=$?
    if (( status == 2 )); then
        record_pass "timer notify rejects invalid values with exit 2"
    else
        record_fail "timer notify invalid value exited $status"
    fi

    KNOWNSTATE_TIMER_UNIT_DIR="$units" KNOWNSTATE_TIMER_DRY_RUN=1 \
        KNOWNSTATE_SETTINGS_FILE="$settings" \
        bash "$timers" notify on >/dev/null 2>&1
    KNOWNSTATE_TIMER_UNIT_DIR="$units" KNOWNSTATE_TIMER_DRY_RUN=1 \
        KNOWNSTATE_SETTINGS_FILE="$settings" \
        bash "$timers" enable health >/dev/null 2>&1
    KNOWNSTATE_TIMER_UNIT_DIR="$units" KNOWNSTATE_TIMER_DRY_RUN=1 \
        KNOWNSTATE_SETTINGS_FILE="$settings" \
        bash "$timers" reset health >/dev/null 2>&1
    if [[ ! -e "$units/knownstate-report-health.service.d/notify.conf" ]]; then
        record_pass "timer enable/reset reconcile the notification drop-in"
    else
        record_fail "timer reset left the notification drop-in behind"
    fi

    rm -rf -- "$sandbox/state_dup"
    out=$(python3 "$engine" duplicates --report "$sandbox/reports/duplicates_1.txt" \
        --groups 2 --files 5 --recoverable 1024 \
        --signature "abc:1024" --signature "def:2048" \
        --state-dir "$sandbox/state_dup" --deliver yes --dry-run 2>&1)
    if [[ "$out" == *"TITLE=Knownstate Duplicate Scan — REVIEW"* \
        && "$out" == *"Groups 2"* \
        && "$out" == *"New duplicate groups: 2"* \
        && "$out" == *"URGENCY=normal"* ]]; then
        record_pass "duplicate notifications summarize new groups"
    else
        record_fail "duplicate notification payload is incorrect: $out"
    fi

    out=$(python3 "$engine" duplicates --report "$sandbox/reports/duplicates_2.txt" \
        --groups 2 --files 5 --recoverable 1024 \
        --signature "abc:1024" --signature "def:2048" \
        --state-dir "$sandbox/state_dup" --deliver yes --dry-run 2>&1)
    if [[ "$out" == *"No new duplicate groups."* ]]; then
        record_pass "recurring duplicate groups do not notify twice"
    else
        record_fail "duplicate notification repeated old groups: $out"
    fi

    rm -rf -- "$sandbox"
    KNOWNSTATE_LOG_FILE="$saved_log"
}

test_public_release_portability() {
    section "22. Public Release Portability & Ergonomics"

    local sandbox home settings base local fake status output version completion
    local completion_dir

    sandbox=$(mktemp -d "/tmp/knownstate_public.XXXXXX")
    home="$sandbox/home"
    mkdir -p "$home" "$sandbox/bin" "$sandbox/config"

    ln -s "$KNOWNSTATE_ROOT/knownstate" "$sandbox/bin/knownstate"
    output=$(cd /tmp && HOME="$home" bash "$sandbox/bin/knownstate" --version 2>&1)
    if [[ "$output" == "Knownstate version 0.9.0" ]]; then
        record_pass "symlinked CLI resolves the real checkout from any directory"
    else
        record_fail "symlinked CLI did not resolve the real checkout: $output"
    fi

    output=$(env -u KNOWNSTATE_ROOT python3 - "$KNOWNSTATE_ROOT" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, str(Path(sys.argv[1]) / "lib"))
import notify_engine
import report_retention

print(report_retention.default_root().resolve())
print(notify_engine.default_root().resolve())
PY
)
    expected_root=$(readlink -f -- "$KNOWNSTATE_ROOT")
    if [[ "$output" == "$expected_root"$'\n'"$expected_root" ]]; then
        record_pass "Python fallback roots derive from their own repository location"
    else
        record_fail "Python fallback roots still assume a host path: $output"
    fi

    settings="$sandbox/config/settings.conf"
    printf 'APT_CACHE_WARN_MB=111\nREPORT_RETENTION_DAYS=30\nTIMER_NOTIFY_ENABLED=false\n' \
        > "$settings"
    printf 'APT_CACHE_WARN_MB=222\nREPORT_RETENTION_DAYS=0\nTIMER_NOTIFY_ENABLED=true\n' \
        > "$sandbox/config/local.conf"

    output=$(KNOWNSTATE_ROOT="$KNOWNSTATE_ROOT" KNOWNSTATE_SETTINGS_FILE="$settings" bash -c \
        'source "$KNOWNSTATE_ROOT/lib/common.sh"; knownstate_source_settings; printf "%s" "$APT_CACHE_WARN_MB"' \
        2>/dev/null || true)
    local_python=$(python3 - "$KNOWNSTATE_ROOT" "$settings" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, str(Path(sys.argv[1]) / "lib"))
import report_retention

values, _warnings = report_retention.load_settings(sys.argv[2])
print(values.get("REPORT_RETENTION_DAYS"))
PY
)

    status=0
    python3 "$KNOWNSTATE_ROOT/lib/timer_engine.py" set-notify \
        --settings "$settings" off >/dev/null 2>&1 || status=$?

    if [[ "$output" == "222" ]] && [[ "$local_python" == "0" ]] \
        && (( status == 0 )) \
        && grep -qx 'REPORT_RETENTION_DAYS=0' "$sandbox/config/local.conf" \
        && grep -qx 'TIMER_NOTIFY_ENABLED=false' "$sandbox/config/local.conf" \
        && grep -qx 'REPORT_RETENTION_DAYS=30' "$settings" \
        && grep -qx 'TIMER_NOTIFY_ENABLED=false' "$settings"; then
        record_pass "shell, Python, and timer readers all honor local.conf precedence"
    else
        record_fail "local.conf did not override settings.conf for one or more readers"
    fi

    # The notify preference is host-specific: it creates, appends to, or
    # rewrites local.conf only, and never edits the tracked settings.conf.
    notify_dir="$sandbox/notify"
    mkdir -p "$notify_dir"
    printf 'APT_CACHE_WARN_MB=111\nTIMER_NOTIFY_ENABLED=false\n' \
        > "$notify_dir/settings.conf"
    notify_hash=$(sha256sum "$notify_dir/settings.conf" | cut -d' ' -f1)

    status=0
    python3 "$KNOWNSTATE_ROOT/lib/timer_engine.py" set-notify \
        --settings "$notify_dir/settings.conf" on >/dev/null 2>&1 || status=$?
    created=1
    (( status == 0 )) || created=0
    grep -qx 'TIMER_NOTIFY_ENABLED=true' "$notify_dir/local.conf" || created=0
    grep -q '^# Local host overrides' "$notify_dir/local.conf" || created=0
    [[ "$(sha256sum "$notify_dir/settings.conf" | cut -d' ' -f1)" == "$notify_hash" ]] \
        || created=0

    printf 'ALLOWED_EXTERNAL_PORTS="5353"\n' > "$notify_dir/local.conf"
    status=0
    python3 "$KNOWNSTATE_ROOT/lib/timer_engine.py" set-notify \
        --settings "$notify_dir/settings.conf" off >/dev/null 2>&1 || status=$?
    appended=1
    (( status == 0 )) || appended=0
    grep -qx 'TIMER_NOTIFY_ENABLED=false' "$notify_dir/local.conf" || appended=0
    grep -qx 'ALLOWED_EXTERNAL_PORTS="5353"' "$notify_dir/local.conf" || appended=0
    [[ "$(sha256sum "$notify_dir/settings.conf" | cut -d' ' -f1)" == "$notify_hash" ]] \
        || appended=0

    if (( created == 1 )) && (( appended == 1 )); then
        record_pass "timer notify creates or appends local.conf and never rewrites settings.conf"
    else
        record_fail "timer notify touched settings.conf or skipped the local override"
    fi

    fake="$sandbox/fakebin"
    mkdir -p "$fake"
    printf '#!/bin/sh\nexit 1\n' > "$fake/systemctl"
    chmod +x "$fake/systemctl"

    status=0
    PATH="$fake:$PATH" KNOWNSTATE_TIMER_DRY_RUN=0 \
        KNOWNSTATE_TIMER_UNIT_DIR="$sandbox/units" \
        bash "$KNOWNSTATE_ROOT/modules/timers/report_timers.sh" \
        enable overview >/dev/null 2>&1 || status=$?

    if (( status != 0 )) && [[ ! -e "$sandbox/units/knownstate-report-overview.service" ]] \
        && [[ ! -e "$sandbox/units/knownstate-report-overview.timer" ]]; then
        record_pass "broken systemd user manager fails before writing any units"
    else
        record_fail "broken user manager left partial units or exited successfully"
    fi

    completion_dir="$home/.local/share/bash-completion/completions"
    mkdir -p "$home/.local/bin" "$completion_dir"
    ln -s "$KNOWNSTATE_ROOT/sysmaint" "$home/.local/bin/sysmaint"
    ln -s "$KNOWNSTATE_ROOT/scripts/sysmaint-completion.bash" \
        "$completion_dir/sysmaint"
    status=0
    XDG_DATA_HOME="$home/.local/share" HOME="$home" \
        bash "$KNOWNSTATE_ROOT/scripts/install.sh" >/dev/null 2>&1 || status=$?
    completion=0
    version=$(HOME="$home" "$home/.local/bin/knownstate" --version 2>/dev/null || true)
    [[ "$version" == "Knownstate version 0.9.0" ]] || completion=1
    [[ -L "$home/.local/bin/knownstate" ]] || completion=1
    [[ -L "$home/.local/bin/sysmaint" ]] || completion=1
    [[ "$(readlink -- "$home/.local/bin/sysmaint")" == "$KNOWNSTATE_ROOT/knownstate" ]] || completion=1
    [[ -L "$completion_dir/knownstate" ]] || completion=1
    [[ -L "$completion_dir/sysmaint" ]] || completion=1
    [[ "$(readlink -- "$completion_dir/sysmaint")" \
        == "$KNOWNSTATE_ROOT/scripts/knownstate-completion.bash" ]] || completion=1
    XDG_DATA_HOME="$home/.local/share" HOME="$home" \
        bash "$KNOWNSTATE_ROOT/scripts/install.sh" \
        --uninstall >/dev/null 2>&1 || status=$?
    if (( status == 0 )) && (( completion == 0 )) \
        && [[ ! -e "$home/.local/bin/knownstate" ]] \
        && [[ ! -L "$home/.local/bin/sysmaint" ]] \
        && [[ ! -L "$completion_dir/knownstate" ]] \
        && [[ ! -L "$completion_dir/sysmaint" ]]; then
        record_pass "installer repairs old alias links and uninstalls under a temporary HOME"
    else
        record_fail "installer temp-HOME lifecycle failed"
    fi

    status=0
    KNOWNSTATE_SETTINGS_FILE="$settings" \
        bash "$KNOWNSTATE_ROOT/modules/backup/auto_backup.sh" >/dev/null 2>&1 || status=$?
    if (( status == 0 )); then
        record_pass "auto-backup exits cleanly when BACKUP_MOUNT_DIR is unset"
    else
        record_fail "auto-backup failed without a configured mount"
    fi

    source "$KNOWNSTATE_ROOT/scripts/knownstate-completion.bash"
    COMP_WORDS=(knownstate timer "")
    COMP_CWORD=2
    _knownstate
    if [[ " ${COMPREPLY[*]} " == *" enable "* ]]; then
        record_pass "tab completion lists timer actions without side effects"
    else
        record_fail "tab completion did not list timer actions"
    fi

    # A GitHub source tarball or zip download carries no .git directory; the
    # mirror helper must still produce an identical mirror and tree from the
    # extracted files, and must never publish the host override file.
    # Name the extract the way GitHub actually names its release tarballs, to
    # prove the tree header does not depend on the checkout directory name.
    local archive="$sandbox/Knownstate-0.9.0"
    local host_marker="knownstate_local_override_$$"
    mkdir -p "$archive"
    # Only .git and live runtime state are stripped: the host override must be
    # filtered by the helper itself, otherwise this assertion proves nothing.
    if tar -C "$KNOWNSTATE_ROOT" --exclude=.git \
        --exclude=reports --exclude=snapshots --exclude=logs --exclude=backups \
        --exclude=__pycache__ \
        -cf - . 2>/dev/null | tar -C "$archive" -xf - 2>/dev/null \
        && [[ ! -d "$archive/.git" ]]; then
        printf 'BACKUP_MOUNT_DIR="/run/media/%s"\n' "$host_marker" > "$archive/config/local.conf"
        status=0
        bash "$archive/scripts/sync_md_mirror.sh" >/dev/null 2>&1 || status=$?
        bash "$archive/scripts/sync_md_mirror.sh" --check >/dev/null 2>&1 || status=$?
        if (( status == 0 )) \
            && cmp -s "$archive/docs/Knownstate_Tree.txt" \
                "$KNOWNSTATE_ROOT/docs/Knownstate_Tree.txt" \
            && cmp -s "$archive/Knownstate_md/10_tests_and_ci.md" \
                "$KNOWNSTATE_ROOT/Knownstate_md/10_tests_and_ci.md" \
            && ! grep -Rq "$host_marker" "$archive/Knownstate_md"; then
            record_pass "non-Git source extract syncs identical Markdown bundles and tree"
        else
            record_fail "non-Git source extract produced divergent Markdown bundles or tree"
        fi
    else
        record_fail "unable to build a non-Git source extract fixture"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 23. Doctor environment & readiness check
# ------------------------------------------------------------

test_doctor_command() {
    section "23. Doctor Environment & Readiness Check"

    local script="$KNOWNSTATE_ROOT/modules/doctor/doctor.sh"
    local cli="$KNOWNSTATE_ROOT/knownstate"
    local output status sandbox fakebin tool target reports_dir

    status=0
    output=$(bash "$script" 2>&1) || status=$?
    if (( status == 0 )) && [[ "$output" == *"DOCTOR SUMMARY"* ]] \
        && [[ "$output" == *"Ready"* ]] && [[ "$output" == *"Action needed"* ]]; then
        record_pass "doctor reports this host and exits 0 when core requirements pass"
    else
        record_fail "doctor failed on a healthy host (exit $status)"
    fi

    status=0
    output=$(bash "$cli" doctor --help 2>&1) || status=$?
    if (( status == 0 )) && [[ "$output" == *"KNOWNSTATE DOCTOR"* ]]; then
        record_pass "doctor --help prints usage and exits 0"
    else
        record_fail "doctor --help did not exit 0 with usage"
    fi

    status=0
    bash "$cli" doctor --bogus >/dev/null 2>&1 || status=$?
    if (( status == 2 )); then
        record_pass "doctor rejects unknown arguments with exit 2"
    else
        record_fail "doctor invalid argument exited $status instead of 2"
    fi

    sandbox=$(mktemp -d "/tmp/knownstate_doctor.XXXXXX")
    fakebin="$sandbox/bin"
    mkdir -p "$fakebin"
    for tool in bash dirname readlink date mkdir python3 id cat; do
        target=$(command -v "$tool" 2>/dev/null || true)
        [[ -n "$target" ]] && ln -s "$target" "$fakebin/$tool"
    done

    status=0
    output=$(PATH="$fakebin" bash "$script" 2>&1) || status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"Optional utility missing: sensors"* ]] \
        && [[ "$output" == *"hardware thermal readings"* ]] \
        && [[ "$output" == *"Optional utility missing: smartctl"* ]] \
        && [[ "$output" == *"Optional utility missing: ufw"* ]] \
        && [[ "$output" == *"Optional utility missing: aa-status"* ]] \
        && [[ "$output" == *"Optional utility missing: notify-send"* ]]; then
        record_pass "doctor degrades cleanly when optional utilities are absent"
    else
        record_fail "doctor missing-optional handling is incomplete (exit $status)"
    fi

    printf '{ broken json\n' > "$sandbox/broken.json"
    status=0
    output=$(KNOWNSTATE_DOCTOR_CATALOG="$sandbox/broken.json" bash "$script" 2>&1) || status=$?
    if (( status == 1 )) && [[ "$output" == *"Diagnostic catalog validation failed"* ]]; then
        record_pass "doctor exits 1 when catalog validation fails"
    else
        record_fail "doctor did not fail on a broken catalog (exit $status)"
    fi

    if (( EUID != 0 )); then
        reports_dir="$sandbox/readonly-reports"
        mkdir -p "$reports_dir"
        chmod 500 "$reports_dir"
        status=0
        output=$(KNOWNSTATE_REPORTS_DIR="$reports_dir" bash "$script" 2>&1) || status=$?
        chmod 700 "$reports_dir"
        if (( status == 1 )) \
            && [[ "$output" == *"Runtime directory not writable: reports"* ]]; then
            record_pass "doctor exits 1 when a runtime directory is not writable"
        else
            record_fail "doctor did not fail on an unwritable runtime directory (exit $status)"
        fi
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 24. Machine-readable --json output
# ------------------------------------------------------------

test_json_output() {
    section "24. Machine-Readable --json Output"

    local engine="$KNOWNSTATE_FINDINGS_ENGINE"
    local catalog="$KNOWNSTATE_CATALOG_FILE"
    local cli="$KNOWNSTATE_ROOT/knownstate"
    local sandbox synthetic report output status parsed overview_ok

    sandbox=$(mktemp -d "/tmp/knownstate_json.XXXXXX")
    synthetic="$sandbox/findings.tsv"
    report="$sandbox/report.txt"
    printf 'Complete human report\n' > "$report"

    cat > "$synthetic" <<'EOF'
2026-01-01 00:00:01	selftest	PASS	KNOWNSTATE_DISK_SPACE_OK	Disk looks fine
2026-01-01 00:00:02	selftest	NOTICE	KNOWNSTATE_APT_CACHE_LARGE	Cache is large	size=900MB
2026-01-01 00:00:03	selftest	WARN	KNOWNSTATE_SERVICE_FAILURE	Unit failed	unit=demo.service	UNIT=demo.service
EOF

    status=0
    output=$(python3 "$engine" render-json "$synthetic" "$catalog" \
        "$report" "knownstate health" --multi-module 2>&1) || status=$?
    printf '%s' "$output" > "$sandbox/synthetic.json"

    parsed=$(python3 - "$sandbox/synthetic.json" "$report" <<'PY'
import json, sys

data = json.load(open(sys.argv[1]))
rank = {"CRITICAL": 4, "WARN": 3, "NOTICE": 2, "INFO": 1, "PASS": 0}
order = [rank[f["severity"]] for f in data["findings"]]
warn = next(f for f in data["findings"] if f["severity"] == "WARN")

checks = [
    data["schema_version"] == "1.0",
    data["tool"] == "knownstate",
    data["version"] == "0.9.0",
    data["command"] == "knownstate health",
    data["overall_status"] == "REVIEW (Warnings Detected)",
    data["counts"] == {
        "passed": 1,
        "info": 0,
        "notice": 1,
        "warn": 1,
        "critical": 0,
        "actionable": 2,
    },
    data["report_path"] == sys.argv[2],
    len(data["modules"]) == 1,
    data["modules"][0]["module"] == "selftest",
    data["modules"][0]["actionable"] == 2,
    order == sorted(order, reverse=True),
    warn["actionable"] is True,
    warn["remediation_level"] == 3,
    warn["remediation_command"] == "systemctl restart demo.service",
    warn["investigate_command"] == "knownstate investigate KNOWNSTATE_SERVICE_FAILURE UNIT=demo.service",
    warn["context"].get("UNIT") == "demo.service",
    bool(warn["title"]) and bool(warn["category"]),
]
print("ok" if all(checks) else "bad")
PY
)

    if (( status == 0 )) && [[ "$parsed" == "ok" ]]; then
        record_pass "render-json emits the documented schema, counts, and severity order"
    else
        record_fail "render-json output does not match the documented schema"
    fi

    check_json() {
        local label="$1"
        shift
        local out probe_status valid

        probe_status=0
        out=$(bash "$cli" "$@" 2>/dev/null) || probe_status=$?
        printf '%s' "$out" > "$sandbox/live.json"

        valid=0
        if (( probe_status == 0 )); then
            valid=$(python3 - "$sandbox/live.json" <<'PY'
import json, sys

data = json.load(open(sys.argv[1]))
print(
    "1"
    if data["tool"] == "knownstate"
    and data["schema_version"] == "1.0"
    and data["command"].startswith("knownstate ")
    and isinstance(data["counts"]["passed"], int)
    else "0"
)
PY
)
        fi

        if [[ "$valid" == "1" ]]; then
            record_pass "$label --json prints one valid JSON document"
        else
            record_fail "$label --json output is not valid JSON (exit $probe_status)"
        fi
    }

    check_json "health" health --json
    check_json "security" security --json
    check_json "maintenance" maintenance --json
    check_json "maintenance audit" maintenance audit --json

    status=0
    bash "$cli" overview --json > "$sandbox/overview.json" 2>/dev/null || status=$?
    overview_ok=0
    if (( status == 0 )); then
        overview_ok=$(python3 - "$sandbox/overview.json" <<'PY'
import json, os, sys

data = json.load(open(sys.argv[1]))
keys = {"module", "passed", "info", "notice", "warn", "critical", "actionable"}
ok = (
    data["command"] == "knownstate overview"
    and len(data["modules"]) >= 2
    and all(set(module) == keys for module in data["modules"])
    and os.path.isfile(data["report_path"])
)
print("1" if ok else "0")
PY
)
    fi

    if [[ "$overview_ok" == "1" ]] \
        && ! grep -q '^\[INFO\]' "$sandbox/overview.json"; then
        record_pass "overview --json prints only JSON with a roll-up and saved report"
    else
        record_fail "overview --json is incomplete, noisy, or saved no report"
    fi

    status=0
    output=$(KNOWNSTATE_NOTIFY_DRY_RUN=1 bash "$cli" security --json --notify \
        2>/dev/null) || status=$?
    printf '%s' "$output" > "$sandbox/notify.json"
    parsed=$(python3 - "$sandbox/notify.json" <<'PY'
import json, sys

data = json.load(open(sys.argv[1]))
print("ok" if data["command"] == "knownstate security" else "bad")
PY
)
    if (( status == 0 )) && [[ "$parsed" == "ok" ]]; then
        record_pass "--json works together with --notify"
    else
        record_fail "--json --notify did not produce one JSON document"
    fi

    probe() {
        local probe_status=0
        "$@" >/dev/null 2>&1 || probe_status=$?
        printf '%s' "$probe_status"
    }

    if [[ "$(probe bash "$cli" health --json --quiet)" == "2" ]] \
        && [[ "$(probe bash "$cli" health --full --json)" == "2" ]] \
        && [[ "$(probe bash "$cli" overview --json --full)" == "2" ]]; then
        record_pass "--json conflicts with --full/--quiet and exits 2"
    else
        record_fail "conflicting --json detail flags did not exit 2"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 25. Interactive read-only onboarding tour
# ------------------------------------------------------------

test_tour_command() {
    section "25. Interactive Read-Only Tour"

    local cli="$KNOWNSTATE_ROOT/knownstate"
    local sandbox live_reports before_reports after_reports left_over
    local output status bogus_status invalid_step_status missing_step_status

    sandbox=$(mktemp -d "/tmp/knownstate_tour_selftest.XXXXXX")
    live_reports="$KNOWNSTATE_ROOT/reports"
    before_reports=$(find "$live_reports" -type f 2>/dev/null | wc -l)

    status=0
    output=$(TMPDIR="$sandbox" bash "$cli" tour --non-interactive 2>&1) || status=$?
    after_reports=$(find "$live_reports" -type f 2>/dev/null | wc -l)
    left_over=$(find "$sandbox" -maxdepth 1 -name 'knownstate-tour.*' | wc -l)

    if (( status == 0 )) \
        && [[ "$output" == *"Step 1"* ]] \
        && [[ "$output" == *"Read-Only Safety"* ]] \
        && [[ "$output" == *"Step 2"* ]] \
        && [[ "$output" == *"Live Read-Only Demo"* ]] \
        && [[ "$output" == *"Step 3"* ]] \
        && [[ "$output" == *"Core Commands Chain Together"* ]] \
        && (( before_reports == after_reports )) \
        && (( left_over == 0 )); then
        record_pass "tour --non-interactive prints all three steps and leaves live reports untouched"
    else
        record_fail "tour --non-interactive failed or left report/temp artifacts (exit $status)"
    fi

    if [[ "$output" == *"[PASS]"* ]] && [[ "$output" == *"[INFO]"* ]] \
        && [[ "$output" == *"[NOTICE]"* ]] && [[ "$output" == *"[WARN]"* ]] \
        && [[ "$output" == *"[CRITICAL]"* ]] && [[ "$output" == *"→"* ]]; then
        record_pass "tour explains the PASS/INFO/NOTICE/WARN/CRITICAL labels and next-step arrow"
    else
        record_fail "tour legend is incomplete"
    fi

    status=0
    output=$(TMPDIR="$sandbox" bash "$cli" tour --step 2 --non-interactive 2>&1) || status=$?
    left_over=$(find "$sandbox" -maxdepth 1 -name 'knownstate-tour.*' | wc -l)
    if (( status == 0 )) && [[ "$output" == *"Step 2"* ]] \
        && [[ "$output" == *"Live Read-Only Demo"* ]] \
        && [[ "$output" != *"Step 1 —"* ]] \
        && [[ "$output" != *"Step 3 —"* ]] \
        && (( left_over == 0 )); then
        record_pass "tour --step 2 --non-interactive runs only step 2 and cleans its temp folder"
    else
        record_fail "tour --step 2 did not run only step 2 or left a temp folder (exit $status)"
    fi

    status=0
    output=$(bash "$cli" tour --help 2>&1) || status=$?
    if (( status == 0 )) && [[ "$output" == *"KNOWNSTATE TOUR"* ]]; then
        record_pass "tour --help prints usage and exits 0"
    else
        record_fail "tour --help did not exit 0 with usage"
    fi

    bogus_status=0
    bash "$cli" tour --bogus >/dev/null 2>&1 || bogus_status=$?
    invalid_step_status=0
    bash "$cli" tour --step 4 --non-interactive >/dev/null 2>&1 || invalid_step_status=$?
    missing_step_status=0
    bash "$cli" tour --step >/dev/null 2>&1 || missing_step_status=$?
    if (( bogus_status == 2 )) && (( invalid_step_status == 2 )) \
        && (( missing_step_status == 2 )); then
        record_pass "tour rejects unknown flags and invalid step numbers with exit 2"
    else
        record_fail "tour invalid usage did not exit 2"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 26. Offline what's-new, opt-in release check & upgrade notice
# ------------------------------------------------------------

test_whats_new_and_upgrade_notice() {
    section "26. What's New & Upgrade Notice"

    local cli="$KNOWNSTATE_ROOT/knownstate"
    local sandbox state_file mock_old mock_new output status all_status help_status
    local bad_status extra_status quiet_status json_status doctor_status tour_status
    local current_version expected_notice json_valid helper_out doctor_out tour_out

    sandbox=$(mktemp -d "/tmp/knownstate_whats_new.XXXXXX")
    state_file="$sandbox/.last_seen_version"

    current_version=$(bash "$cli" --version 2>/dev/null | awk '{print $3}')
    if [[ -z "$current_version" ]]; then
        current_version="0.9.0"
    fi

    status=0
    output=$(KNOWNSTATE_LAST_SEEN_FILE="$state_file" \
        KNOWNSTATE_RELEASE_API_URL="http://127.0.0.1:1/unreachable" \
        KNOWNSTATE_WHATS_NEW_MOCK_JSON="$sandbox/missing.json" \
        bash "$cli" whats-new 2>&1) || status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"## v0.9.0"* ]] \
        && [[ "$output" == *"Contract hardening and atomic snapshots"* ]] \
        && [[ "$output" == *"Fast engine tests and setup validation"* ]] \
        && [[ "$output" == *"Context-preserving commands"* ]] \
        && [[ "$output" == *"Guided resolution"* ]] \
        && [[ "$output" == *"Sanitized support bundles"* ]] \
        && [[ "$output" == *"Faster scans"* ]] \
        && [[ "$output" == *"All-mount health, pressure, and reboot details"* ]] \
        && [[ "$output" == *"Network and startup drift"* ]] \
        && [[ "$output" == *"Backup and update checks"* ]] \
        && [[ "$output" == *"Update an existing checkout"* ]] \
        && [[ "$output" == *"&& git pull"* ]] \
        && [[ "$output" != *"## v0.8.1"* ]] \
        && [[ "$output" != *"Updated to Knownstate"* ]] \
        && [[ -f "$state_file" ]] \
        && [[ "$(cat "$state_file")" == "$current_version" ]]; then
        record_pass "whats-new default prints the latest release notes offline and silences first-run state"
    else
        record_fail "whats-new default output, offline behavior, or first-run state failed (exit $status)"
    fi

    all_status=0
    output=$(KNOWNSTATE_LAST_SEEN_FILE="$state_file" \
        KNOWNSTATE_RELEASE_API_URL="http://127.0.0.1:1/unreachable" \
        KNOWNSTATE_WHATS_NEW_MOCK_JSON="$sandbox/missing.json" \
        bash "$cli" whats-new --all 2>&1) || all_status=$?
    if (( all_status == 0 )) \
        && [[ "$output" == *"## v0.9.0"* ]] \
        && [[ "$output" == *"## v0.8.1"* ]] \
        && [[ "$output" == *"Beginner walkthrough"* ]] \
        && [[ "$output" == *"Interactive onboarding tour"* ]] \
        && [[ "$output" == *"Plain-English explanations"* ]] \
        && [[ "$output" == *"What's new command"* ]] \
        && [[ "$output" == *"One-time upgrade notice"* ]] \
        && [[ "$output" == *"Help and support footer"* ]] \
        && [[ "$output" == *"## v0.8.0"* ]] \
        && [[ "$output" == *"## v0.7.0"* ]]; then
        record_pass "whats-new --all prints the full changelog offline"
    else
        record_fail "whats-new --all output is incomplete or used the network (exit $all_status)"
    fi

    help_status=0
    output=$(KNOWNSTATE_LAST_SEEN_FILE="$state_file" bash "$cli" whats-new --help 2>&1) || help_status=$?
    if (( help_status == 0 )) && [[ "$output" == *"KNOWNSTATE WHAT'S NEW"* ]]; then
        record_pass "whats-new --help prints usage and exits 0"
    else
        record_fail "whats-new --help did not exit 0 with usage"
    fi

    bad_status=0
    bash "$cli" whats-new --bogus >/dev/null 2>&1 || bad_status=$?
    extra_status=0
    bash "$cli" whats-new --all --check >/dev/null 2>&1 || extra_status=$?
    if (( bad_status == 2 )) && (( extra_status == 2 )); then
        record_pass "whats-new rejects unknown flags and extra arguments with exit 2"
    else
        record_fail "whats-new invalid usage did not exit 2 (bogus=$bad_status extra=$extra_status)"
    fi

    mock_old="$sandbox/uptodate.json"
    mock_new="$sandbox/newer.json"
    printf '{"tag_name":"v%s"}\n' "$current_version" > "$mock_old"
    printf '{"tag_name":"v9.9.9","html_url":"https://github.com/JWw0JWw/knownstate/releases/tag/v9.9.9"}\n' > "$mock_new"

    status=0
    output=$(KNOWNSTATE_LAST_SEEN_FILE="$state_file" \
        KNOWNSTATE_WHATS_NEW_MOCK_JSON="$mock_old" \
        bash "$cli" whats-new --check 2>&1) || status=$?
    if (( status == 0 )) && [[ "$output" == *"Knownstate is up to date (v${current_version})"* ]]; then
        record_pass "whats-new --check reports up to date from mock release JSON"
    else
        record_fail "whats-new --check up-to-date result failed (exit $status)"
    fi

    status=0
    output=$(KNOWNSTATE_LAST_SEEN_FILE="$state_file" \
        KNOWNSTATE_WHATS_NEW_MOCK_JSON="$mock_new" \
        bash "$cli" whats-new --check 2>&1) || status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"A newer release is available: v9.9.9 (you have v${current_version})"* ]] \
        && [[ "$output" == *"https://github.com/JWw0JWw/knownstate/releases/tag/v9.9.9"* ]]; then
        record_pass "whats-new --check reports a newer release from mock release JSON"
    else
        record_fail "whats-new --check newer-release result failed (exit $status)"
    fi

    source "$KNOWNSTATE_ROOT/scripts/knownstate-completion.bash"
    COMP_WORDS=(knownstate whats-new "")
    COMP_CWORD=2
    _knownstate
    if [[ " ${COMPREPLY[*]} " == *" --all "* ]] \
        && [[ " ${COMPREPLY[*]} " == *" --check "* ]] \
        && [[ " ${COMPREPLY[*]} " == *" help "* ]]; then
        record_pass "tab completion lists whats-new options without side effects"
    else
        record_fail "tab completion did not list whats-new options"
    fi

    printf '0.7.0\n' > "$state_file"
    status=0
    output=$(KNOWNSTATE_LAST_SEEN_FILE="$state_file" bash "$cli" whats-new --all 2>&1) || status=$?
    expected_notice="[INFO] Updated to Knownstate v${current_version} — run 'knownstate whats-new' to see what was added."
    if (( status == 0 )) && [[ "$output" == *"$expected_notice"* ]] \
        && [[ "$(cat "$state_file")" == "$current_version" ]]; then
        record_pass "upgrade notice prints once after a version change and updates the state file"
    else
        record_fail "upgrade notice or state update failed (exit $status)"
    fi

    status=0
    output=$(KNOWNSTATE_LAST_SEEN_FILE="$state_file" bash "$cli" whats-new --all 2>&1) || status=$?
    if (( status == 0 )) && [[ "$output" != *"Updated to Knownstate"* ]]; then
        record_pass "upgrade notice stays silent on later runs"
    else
        record_fail "upgrade notice repeated after the state file was updated"
    fi

    printf '0.7.0\n' > "$state_file"
    json_status=0
    output=$(KNOWNSTATE_LAST_SEEN_FILE="$state_file" \
        KNOWNSTATE_REPORTS_DIR="$sandbox/reports" \
        KNOWNSTATE_NOTIFY_STATE_DIR="$sandbox/notify" \
        bash "$cli" health --json 2>/dev/null) || json_status=$?
    json_valid=0
    if [[ "$output" == *"Updated to Knownstate"* ]]; then
        json_valid=2
    elif printf '%s' "$output" | python3 -m json.tool >/dev/null 2>&1; then
        json_valid=1
    fi
    if (( json_status == 0 )) && (( json_valid == 1 )) \
        && [[ "$(cat "$state_file")" == "0.7.0" ]]; then
        record_pass "upgrade notice never pollutes --json output or updates its state"
    else
        record_fail "upgrade notice polluted --json output or state (exit $json_status)"
    fi

    printf '0.7.0\n' > "$state_file"
    quiet_status=0
    output=$(KNOWNSTATE_LAST_SEEN_FILE="$state_file" \
        KNOWNSTATE_REPORTS_DIR="$sandbox/reports" \
        KNOWNSTATE_NOTIFY_STATE_DIR="$sandbox/notify" \
        bash "$cli" health --quiet 2>&1) || quiet_status=$?
    if (( quiet_status == 0 )) \
        && [[ "$output" != *"Updated to Knownstate"* ]] \
        && [[ "$(cat "$state_file")" == "0.7.0" ]]; then
        record_pass "upgrade notice never pollutes --quiet output or updates its state"
    else
        record_fail "upgrade notice polluted --quiet output or state (exit $quiet_status)"
    fi

    helper_out=$(
        KNOWNSTATE_VERSION="$current_version" \
        KNOWNSTATE_LAST_SEEN_FILE="$state_file" \
            bash -c 'source "$1/lib/common.sh"; knownstate_maybe_show_upgrade_notice selftest' \
            _ "$KNOWNSTATE_ROOT" 2>&1
    )
    doctor_status=0
    doctor_out=$(KNOWNSTATE_LAST_SEEN_FILE="$state_file" bash "$cli" doctor 2>&1) || doctor_status=$?
    tour_status=0
    tour_out=$(KNOWNSTATE_LAST_SEEN_FILE="$state_file" bash "$cli" tour --step 1 2>&1) || tour_status=$?
    if [[ -z "$helper_out" ]] \
        && [[ "$doctor_out" != *"Updated to Knownstate"* ]] \
        && [[ "$tour_out" != *"Updated to Knownstate"* ]] \
        && [[ "$(cat "$state_file")" == "0.7.0" ]]; then
        record_pass "upgrade notice skips doctor, tour, and selftest"
    else
        record_fail "upgrade notice appeared during doctor/tour/selftest (doctor=$doctor_status tour=$tour_status)"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 27. User-unit diagnostic commands
# ------------------------------------------------------------

test_user_unit_diagnostics() {
    section "27. User-Unit Diagnostic Commands"

    local engine="$KNOWNSTATE_FINDINGS_ENGINE"
    local catalog="$KNOWNSTATE_CATALOG_FILE"
    local health="$KNOWNSTATE_ROOT/modules/health/health_check.sh"
    local sandbox fakebin findings sys_out usr_out rendered status
    local sys_line usr_line sys_ok usr_ok

    sys_out=$(python3 "$engine" render-investigate KNOWNSTATE_SERVICE_FAILURE \
        UNIT=demo.service 2>&1 || true)
    sys_ok=1
    printf '%s\n' "$sys_out" | grep -qxF "  1. systemctl --failed --no-pager" || sys_ok=0
    printf '%s\n' "$sys_out" | grep -qxF "  2. systemctl --user --failed --no-pager" || sys_ok=0
    printf '%s\n' "$sys_out" | grep -qxF "  3. systemctl status demo.service --no-pager -l" || sys_ok=0
    printf '%s\n' "$sys_out" | grep -qxF "  4. journalctl -u demo.service -n 50 --no-pager" || sys_ok=0
    [[ "$sys_out" == *"  Command  : systemctl restart demo.service"* ]] || sys_ok=0
    [[ "$sys_out" == *"  Dry-run  : systemctl status demo.service --no-pager -l"* ]] || sys_ok=0
    [[ "$sys_out" == *"  Verify   : systemctl is-active demo.service"* ]] || sys_ok=0
    [[ "$sys_out" != *"journalctl -u --user"* ]] || sys_ok=0
    [[ "$sys_out" != *"{SCOPE_FLAG}"* ]] || sys_ok=0

    if (( sys_ok == 1 )); then
        record_pass "system-unit diagnostics render valid systemctl, journalctl, and restart commands"
    else
        record_fail "system-unit diagnostics rendered invalid or incomplete commands"
    fi

    usr_out=$(python3 "$engine" render-investigate KNOWNSTATE_SERVICE_FAILURE \
        UNIT=demo.service SCOPE_FLAG=--user 2>&1 || true)
    usr_ok=1
    printf '%s\n' "$usr_out" | grep -qxF "  1. systemctl --failed --no-pager" || usr_ok=0
    printf '%s\n' "$usr_out" | grep -qxF "  2. systemctl --user --failed --no-pager" || usr_ok=0
    printf '%s\n' "$usr_out" | grep -qxF "  3. systemctl --user status demo.service --no-pager -l" || usr_ok=0
    printf '%s\n' "$usr_out" | grep -qxF "  4. journalctl --user -u demo.service -n 50 --no-pager" || usr_ok=0
    [[ "$usr_out" == *"  Command  : systemctl --user restart demo.service"* ]] || usr_ok=0
    [[ "$usr_out" == *"  Dry-run  : systemctl --user status demo.service --no-pager -l"* ]] || usr_ok=0
    [[ "$usr_out" == *"  Verify   : systemctl --user is-active demo.service"* ]] || usr_ok=0
    [[ "$usr_out" != *"journalctl -u --user"* ]] || usr_ok=0
    [[ "$usr_out" != *"{SCOPE_FLAG}"* ]] || usr_ok=0

    if (( usr_ok == 1 )); then
        record_pass "user-unit diagnostics render valid --user systemctl, journalctl, and restart commands"
    else
        record_fail "user-unit diagnostics rendered invalid or incomplete commands"
    fi

    sandbox=$(mktemp -d "/tmp/knownstate_user_units.XXXXXX")
    fakebin="$sandbox/bin"
    findings="$sandbox/findings.tsv"
    mkdir -p "$fakebin"
    cat > "$fakebin/systemctl" <<'EOF'
#!/usr/bin/env bash
if [[ " $* " == *" --failed "* && " $* " == *" --user "* ]]; then
    printf 'user-demo.service loaded failed failed User demo\n'
elif [[ " $* " == *" --failed "* ]]; then
    printf 'sys-demo.service loaded failed failed System demo\n'
fi
EOF
    chmod +x "$fakebin/systemctl"
    : > "$findings"

    status=0
    PATH="$fakebin:$PATH" \
    KNOWNSTATE_OVERVIEW_MODE=1 \
    KNOWNSTATE_SHARED_FINDINGS_FILE="$findings" \
        bash "$health" >"$sandbox/health.out" 2>&1 || status=$?

    sys_line=$(grep -F $'\tKNOWNSTATE_SERVICE_FAILURE\t' "$findings" \
        | grep -F 'Systemd unit failed: sys-demo.service' || true)
    usr_line=$(grep -F $'\tKNOWNSTATE_SERVICE_FAILURE\t' "$findings" \
        | grep -F 'User systemd unit failed: user-demo.service' || true)

    if (( status == 0 )) \
        && [[ -n "$sys_line" && "$sys_line" == *$'\tUNIT=sys-demo.service'* ]] \
        && [[ "$sys_line" != *"SCOPE_FLAG"* ]] \
        && [[ -n "$usr_line" && "$usr_line" == *$'\tUNIT=user-demo.service;SCOPE_FLAG=--user'* ]]; then
        record_pass "health records bare system units and --user scope for user units"
    else
        record_fail "health recorded wrong service-failure context (exit $status)"
    fi

    rendered=$(python3 "$engine" render-module "$findings" "$catalog" 2>&1 || true)
    if [[ "$rendered" == *"systemctl status sys-demo.service --no-pager -l"* ]] \
        && [[ "$rendered" == *"journalctl -u sys-demo.service -n 50 --no-pager"* ]] \
        && [[ "$rendered" == *"systemctl restart sys-demo.service"* ]] \
        && [[ "$rendered" == *"systemctl --user status user-demo.service --no-pager -l"* ]] \
        && [[ "$rendered" == *"journalctl --user -u user-demo.service -n 50 --no-pager"* ]] \
        && [[ "$rendered" == *"systemctl --user restart user-demo.service"* ]] \
        && [[ "$rendered" == *"systemctl --failed --no-pager"* ]] \
        && [[ "$rendered" == *"systemctl --user --failed --no-pager"* ]] \
        && [[ "$rendered" != *"journalctl -u --user"* ]] \
        && [[ "$rendered" != *"{SCOPE_FLAG}"* ]]; then
        record_pass "health service failures render valid commands for system and user units"
    else
        record_fail "health service failures rendered invalid or incomplete diagnostic commands"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 28. v0.9.0 Core Hygiene Regressions
# ------------------------------------------------------------

test_v090_core_hygiene() {
    section "28. v0.9.0 Core Hygiene Regressions"

    local sandbox status output
    sandbox=$(mktemp -d "/tmp/knownstate_hygiene.XXXXXX")

    # Snapshot engines honor KNOWNSTATE_SNAPSHOT_DIR and write atomically.
    local snapshot_dir="$sandbox/snapshots"
    status=0
    KNOWNSTATE_SNAPSHOT_DIR="$snapshot_dir" \
        python3 "$KNOWNSTATE_ROOT/lib/baseline_engine.py" record \
        "$sandbox/baseline_findings.tsv" >/dev/null 2>&1 || status=$?
    local history_file="$snapshot_dir/baseline_history.json"
    local history_ok=0
    if (( status == 0 )) && [[ -s "$history_file" ]]; then
        history_ok=$(python3 - "$history_file" "$snapshot_dir" <<'PY'
import json, sys
from pathlib import Path

history = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
snapshot_dir = Path(sys.argv[2])
leftovers = [p.name for p in snapshot_dir.iterdir() if p.name != "baseline_history.json"]
print("ok" if isinstance(history, list) and len(history) == 1 and not leftovers else "bad")
PY
)
    fi
    if [[ "$history_ok" == "ok" ]]; then
        record_pass "baseline engine honors KNOWNSTATE_SNAPSHOT_DIR and leaves no temp files"
    else
        record_fail "baseline engine ignored KNOWNSTATE_SNAPSHOT_DIR or leaked a temp file"
    fi

    status=0
    : > "$sandbox/drift_findings.tsv"
    KNOWNSTATE_SNAPSHOT_DIR="$snapshot_dir" \
        python3 "$KNOWNSTATE_ROOT/lib/drift_engine.py" record \
        "$sandbox/drift_findings.tsv" >/dev/null 2>&1 || status=$?
    local drift_ok=0
    if (( status == 0 )) && [[ -s "$snapshot_dir/software_baseline.json" ]]; then
        drift_ok=$(python3 - "$snapshot_dir" <<'PY'
import json, sys
from pathlib import Path

base = Path(sys.argv[1])
software = json.loads((base / "software_baseline.json").read_text(encoding="utf-8"))
leftovers = [
    p.name for p in base.iterdir()
    if p.name not in {"baseline_history.json", "software_baseline.json", "security_baseline.json"}
]
print("ok" if isinstance(software, dict) and not leftovers else "bad")
PY
)
    fi
    if [[ "$drift_ok" == "ok" ]]; then
        record_pass "drift engine honors KNOWNSTATE_SNAPSHOT_DIR without temp leftovers"
    else
        record_fail "drift engine ignored KNOWNSTATE_SNAPSHOT_DIR or leaked a temp file"
    fi

    status=0
    KNOWNSTATE_SNAPSHOT_DIR="$snapshot_dir" \
        python3 "$KNOWNSTATE_ROOT/lib/drift_engine.py" security-drift \
        >/dev/null 2>&1 || status=$?
    local security_baseline_ok=0
    if (( status == 0 )) && [[ -s "$snapshot_dir/security_baseline.json" ]]; then
        security_baseline_ok=$(python3 - "$snapshot_dir/security_baseline.json" <<'PY'
import json, sys
from pathlib import Path

data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
print("ok" if isinstance(data, dict) else "bad")
PY
)
    fi
    if [[ "$security_baseline_ok" == "ok" ]]; then
        record_pass "security baseline honors KNOWNSTATE_SNAPSHOT_DIR"
    else
        record_fail "security baseline ignored KNOWNSTATE_SNAPSHOT_DIR"
    fi

    local atomic_ok
    atomic_ok=$(python3 - "$KNOWNSTATE_ROOT" "$sandbox/atomic" <<'PY'
import json, os, sys
from pathlib import Path

root = Path(sys.argv[1])
target_dir = Path(sys.argv[2])
os.environ["KNOWNSTATE_SNAPSHOT_DIR"] = str(target_dir)
sys.path.insert(0, str(root / "lib"))
import baseline_engine
import drift_engine

target_dir.mkdir(parents=True, exist_ok=True)
snap = baseline_engine.snapshot_file()
snap.write_text('[{"sentinel": true}]', encoding="utf-8")

real_replace = os.replace


def broken_replace(source, destination):
    raise OSError("simulated replace failure")


os.replace = broken_replace
try:
    baseline_engine.save_snapshot({"timestamp": "now"})
except OSError:
    pass
finally:
    os.replace = real_replace

baseline_intact = json.loads(snap.read_text(encoding="utf-8")) == [{"sentinel": True}]
leftovers = [p.name for p in target_dir.iterdir() if p.name != snap.name]

drift_target = drift_engine.baseline_file()
drift_target.write_text('{"sentinel": true}', encoding="utf-8")
os.replace = broken_replace
try:
    drift_engine.write_json_atomic(drift_target, {"timestamp": "now"})
except OSError:
    pass
finally:
    os.replace = real_replace
drift_intact = json.loads(drift_target.read_text(encoding="utf-8")) == {"sentinel": True}
leftovers += [
    p.name for p in target_dir.iterdir()
    if p.name not in {snap.name, drift_target.name}
]
print("ok" if baseline_intact and drift_intact and not leftovers else "bad")
PY
)
    if [[ "$atomic_ok" == "ok" ]]; then
        record_pass "failed snapshot replace keeps the old file and removes the temp file"
    else
        record_fail "snapshot write is not atomic on failure"
    fi

    # fstab(5) octal escape decoding before findmnt --target.
    local decoded
    decoded=$(KNOWNSTATE_ROOT="$KNOWNSTATE_ROOT" \
        KNOWNSTATE_STORAGE_AUDIT_NO_AUTORUN=1 \
        bash -c 'source "$KNOWNSTATE_ROOT/lib/common.sh"; source "$KNOWNSTATE_ROOT/modules/storage/storage_audit.sh"; printf "%s|%s|%s" "$(decode_fstab_path "/mnt/My\040Drive")" "$(decode_fstab_path "/mnt/Tab\011Name")" "$(decode_fstab_path "/mnt/Back\134slash")"' \
        2>/dev/null)
    if [[ "$decoded" == $'/mnt/My Drive|/mnt/Tab\tName|/mnt/Back\\slash' ]]; then
        record_pass "storage audit decodes octal fstab mount-target escapes"
    else
        record_fail "storage audit decoded fstab mount targets incorrectly: $decoded"
    fi

    # Inline # comments are stripped outside quotes; quoted # characters stay.
    local retention_dir="$sandbox/retention_reports" retention_count comment_ok i
    mkdir -p "$retention_dir"
    for i in $(seq 1 12); do
        : > "$retention_dir/health_202601$(printf '%02d' "$i")_000000.txt"
    done
    cat > "$sandbox/retention-settings.conf" <<'EOF'
MAX_REPORTS_HEALTH=10 # keep ten health reports
REPORT_RETENTION_DAYS=30 # keep a month
EOF
    retention_count=$(python3 "$KNOWNSTATE_ROOT/lib/report_retention.py" count \
        --reports-dir "$retention_dir" --type health \
        --settings "$sandbox/retention-settings.conf" \
        2>"$sandbox/retention.err")
    comment_ok=$(python3 - "$KNOWNSTATE_ROOT" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, str(Path(sys.argv[1]) / "lib"))
import report_retention

cases = {
    "10 # keep ten": "10",
    '"10" # keep ten': '"10"',
    "'10' # keep ten": "'10'",
    "'10 # keep' # drop": "'10 # keep'",
    '"10 # keep" # drop': '"10 # keep"',
}
result = all(
    report_retention.strip_inline_comment(raw) == want
    for raw, want in cases.items()
)
print("ok" if result else "bad")
PY
)
    if [[ "$retention_count" == "2" ]] \
        && [[ "$comment_ok" == "ok" ]] \
        && ! grep -q 'ignoring non-numeric' "$sandbox/retention.err"; then
        record_pass "retention load_settings strips inline # comments outside quotes"
    else
        record_fail "retention inline comment parsing returned: $retention_count/$comment_ok"
    fi

    # A failing overview sub-module emits a warning and a WARN finding.
    local fake_modules="$sandbox/fake-modules" module
    for module in health/health_check.sh network/network_audit.sh \
        storage/storage_audit.sh security/security_audit.sh \
        packages/package_audit.sh maintenance/maintenance_audit.sh \
        hardware/hardware_audit.sh diagnostics/diagnostics.sh; do
        mkdir -p "$fake_modules/$(dirname "$module")"
        cat > "$fake_modules/$module" <<'SH'
#!/usr/bin/env bash
printf '[PASS] fake module ok\n'
SH
    done
    mkdir -p "$fake_modules/boot"
    cat > "$fake_modules/boot/boot_audit.sh" <<'SH'
#!/usr/bin/env bash
printf 'simulated module crash\n'
exit 3
SH

    local overview_dir="$sandbox/overview"
    mkdir -p "$overview_dir/config"
    cp "$KNOWNSTATE_ROOT/config/settings.conf" "$overview_dir/config/settings.conf"
    status=0
    KNOWNSTATE_SETTINGS_FILE="$overview_dir/config/settings.conf" \
        KNOWNSTATE_OVERVIEW_MODULE_ROOT="$fake_modules" \
        KNOWNSTATE_REPORTS_DIR="$overview_dir/reports" \
        KNOWNSTATE_NOTIFY_STATE_DIR="$overview_dir/notify" \
        KNOWNSTATE_SNAPSHOT_DIR="$overview_dir/snapshots" \
        KNOWNSTATE_LOG_DIR="$overview_dir/logs" \
        KNOWNSTATE_LOG_FILE="$overview_dir/logs/knownstate.log" \
        bash "$KNOWNSTATE_ROOT/knownstate" overview --json \
        > "$overview_dir/overview.json" 2>"$overview_dir/overview.err" || status=$?
    local overview_ok=0
    if (( status == 0 )); then
        overview_ok=$(python3 - "$overview_dir/overview.json" "$overview_dir/reports" <<'PY'
import json, sys
from pathlib import Path

data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
failed = [
    f for f in data.get("findings", [])
    if f.get("id") == "KNOWNSTATE_OVERVIEW_MODULE_FAILED"
]
reports = sorted(Path(sys.argv[2]).glob("overview_*.txt"))
report_ok = bool(reports) and (
    "Audit module exited with status 3: BOOT & KERNEL ANALYSIS"
    in reports[-1].read_text(encoding="utf-8")
)
module_ok = any(
    f.get("severity") == "WARN" and f.get("module") == "overview"
    for f in failed
)
print("ok" if len(failed) == 1 and module_ok and report_ok else "bad")
PY
)
    fi
    if [[ "$overview_ok" == "ok" ]] \
        && [[ -s "$overview_dir/snapshots/baseline_history.json" ]] \
        && [[ -s "$overview_dir/snapshots/software_baseline.json" ]]; then
        record_pass "overview reports a non-zero sub-module as a WARN finding and warning"
    else
        record_fail "overview did not surface the failing sub-module (exit $status)"
    fi

    # --version and --help must never create runtime directories.
    local no_logs="$sandbox/version-logs"
    status=0
    output=$(KNOWNSTATE_REPORTS_DIR="$sandbox/version-reports" \
        KNOWNSTATE_NOTIFY_STATE_DIR="$sandbox/version-notify" \
        KNOWNSTATE_LOG_DIR="$no_logs" \
        KNOWNSTATE_LOG_FILE="$no_logs/knownstate.log" \
        KNOWNSTATE_SNAPSHOT_DIR="$sandbox/version-snapshots" \
        KNOWNSTATE_LAST_SEEN_FILE="$sandbox/version-last-seen" \
        bash "$KNOWNSTATE_ROOT/knownstate" --version 2>&1) || status=$?
    if (( status == 0 )) && [[ "$output" == "Knownstate version 0.9.0" ]] \
        && [[ ! -e "$no_logs" ]] \
        && [[ ! -e "$sandbox/version-snapshots" ]] \
        && [[ ! -e "$sandbox/version-last-seen" ]] \
        && [[ ! -e "$sandbox/version-reports" ]]; then
        record_pass "knownstate --version creates no logs, snapshots, or reports directories"
    else
        record_fail "knownstate --version created runtime directories or failed: $output"
    fi

    status=0
    output=$(KNOWNSTATE_REPORTS_DIR="$sandbox/help-reports" \
        KNOWNSTATE_NOTIFY_STATE_DIR="$sandbox/help-notify" \
        KNOWNSTATE_LOG_DIR="$sandbox/help-logs" \
        KNOWNSTATE_LOG_FILE="$sandbox/help-logs/knownstate.log" \
        KNOWNSTATE_SNAPSHOT_DIR="$sandbox/help-snapshots" \
        KNOWNSTATE_LAST_SEEN_FILE="$sandbox/help-last-seen" \
        bash "$KNOWNSTATE_ROOT/knownstate" --help 2>&1) || status=$?
    if (( status == 0 )) && [[ -n "$output" ]] \
        && [[ ! -e "$sandbox/help-logs" ]] \
        && [[ ! -e "$sandbox/help-snapshots" ]] \
        && [[ ! -e "$sandbox/help-reports" ]]; then
        record_pass "knownstate --help creates no runtime directories"
    else
        record_fail "knownstate --help created runtime directories or failed"
    fi

    status=0
    KNOWNSTATE_ROOT="$KNOWNSTATE_ROOT" \
        KNOWNSTATE_LOG_FILE="$sandbox/lazy-log/knownstate.log" \
        bash -c 'source "$KNOWNSTATE_ROOT/lib/common.sh"; info "lazy log check"' \
        >/dev/null 2>&1 || status=$?
    if (( status == 0 )) \
        && grep -q 'lazy log check' "$sandbox/lazy-log/knownstate.log" 2>/dev/null; then
        record_pass "log_write creates the log directory on demand"
    else
        record_fail "log_write did not create its log directory on demand"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 29. v0.9.0 Milestone 2 — Doctor Configuration Validation
# ------------------------------------------------------------

test_v090_configuration_validation() {
    section "29. v0.9.0 Doctor Configuration Validation"

    local script="$KNOWNSTATE_ROOT/modules/doctor/doctor.sh"
    local sandbox config_dir settings local_conf
    local valid_status valid_output hash_before hash_after
    local invalid_status invalid_output invalid_hash_before invalid_hash_after
    local missing_keys="" key

    sandbox=$(mktemp -d "/tmp/knownstate_config_values.XXXXXX")
    config_dir="$sandbox/config"
    mkdir -p "$config_dir"
    cp "$KNOWNSTATE_ROOT/config/settings.conf" "$config_dir/settings.conf"
    settings="$config_dir/settings.conf"
    local_conf="$config_dir/local.conf"

    # Valid local.conf overrides must pass without touching either file.
    cat > "$local_conf" <<'EOF'
DISK_WARN_PERCENT=70
DISK_CRIT_PERCENT=85
INODE_WARN_PERCENT=70
INODE_CRIT_PERCENT=85
MEM_WARN_PERCENT=75
MEM_CRIT_PERCENT=90
SWAP_WARN_PERCENT=40
TEMP_WARN_C=70
TEMP_CRIT_C=85
BOOT_WARN_SECONDS=90
REPORT_RETENTION_DAYS=14
MAX_REPORTS_HEALTH=10
TIMER_INTERVAL_HEALTH="hourly"
EOF
    hash_before=$(sha256sum "$settings" "$local_conf")
    valid_status=0
    valid_output=$(KNOWNSTATE_SETTINGS_FILE="$settings" \
        bash "$script" 2>&1) || valid_status=$?
    hash_after=$(sha256sum "$settings" "$local_conf")
    if (( valid_status == 0 )) \
        && [[ "$valid_output" == *"Configuration values valid"* ]] \
        && [[ "$valid_output" != *"Invalid setting"* ]] \
        && [[ "$hash_before" == "$hash_after" ]]; then
        record_pass "doctor accepts valid settings/local.conf overrides without rewriting files"
    else
        record_fail "doctor rejected valid settings or modified config files (exit $valid_status)"
    fi

    # Every invalid value must warn with its key name.
    cat > "$local_conf" <<'EOF'
DISK_WARN_PERCENT=90
DISK_CRIT_PERCENT=80
INODE_WARN_PERCENT=120
INODE_CRIT_PERCENT=130
MEM_WARN_PERCENT=abc
SWAP_WARN_PERCENT=101
TEMP_WARN_C=90
TEMP_CRIT_C=80
BOOT_WARN_SECONDS=fast
REPORT_RETENTION_DAYS=-5
MAX_REPORTS_HEALTH=-1
TIMER_INTERVAL_HEALTH="every-blue-moon"
EOF
    invalid_hash_before=$(sha256sum "$settings" "$local_conf")
    invalid_status=0
    invalid_output=$(KNOWNSTATE_SETTINGS_FILE="$settings" \
        bash "$script" 2>&1) || invalid_status=$?
    invalid_hash_after=$(sha256sum "$settings" "$local_conf")

    for key in DISK_WARN_PERCENT INODE_WARN_PERCENT MEM_WARN_PERCENT \
        SWAP_WARN_PERCENT TEMP_WARN_C BOOT_WARN_SECONDS \
        REPORT_RETENTION_DAYS MAX_REPORTS_HEALTH TIMER_INTERVAL_HEALTH; do
        grep -q "\[WARN\] Invalid setting.*${key}" <<< "$invalid_output" \
            || missing_keys+="$key "
    done

    if (( invalid_status == 0 )) && [[ -z "$missing_keys" ]] \
        && [[ "$invalid_output" == *"Action needed"* ]] \
        && [[ "$invalid_hash_before" == "$invalid_hash_after" ]]; then
        record_pass "doctor warns with the offending key for invalid local.conf values read-only"
    else
        record_fail "doctor missed invalid setting diagnostics: ${missing_keys:-none} (exit $invalid_status)"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 30. v0.9.0 Milestone 3 — Interactive Guided Resolution
# ------------------------------------------------------------

test_v090_resolve() {
    section "30. v0.9.0 Interactive Guided Resolution"

    local cli="$KNOWNSTATE_ROOT/knownstate"
    local sandbox catalog reports_dir empty_reports marker preview
    local status=0 output="" bad_option=0 bad_arg=0 help_status=0

    sandbox=$(mktemp -d "/tmp/knownstate_resolve_test.XXXXXX")
    catalog="$sandbox/catalog.json"
    reports_dir="$sandbox/reports"
    empty_reports="$sandbox/empty_reports"
    marker="$sandbox/resolve_marker.txt"
    preview="$sandbox/resolve_preview.txt"
    mkdir -p "$reports_dir" "$empty_reports"

    python3 - "$catalog" <<'PY'
import json, sys
from pathlib import Path

def finding(fid, severity, title, plain, remediation=None, next_steps=None):
    entry = {
        "category": "test",
        "default_severity": severity,
        "title": title,
        "significance": "Synthetic finding used by the self-test.",
        "plain_english": plain,
        "diagnostics": ["echo diagnostic"],
    }
    if remediation is not None:
        entry["remediation"] = remediation
    if next_steps is not None:
        entry["next_steps"] = next_steps
    return entry

findings = {
    "KNOWNSTATE_TEST_L1": finding(
        "KNOWNSTATE_TEST_L1",
        "NOTICE",
        "Synthetic level 1 finding",
        "Safe cleanup for {UNIT}.",
        {
            "level": 1,
            "description": "Synthetic level 1 cleanup",
            "command": 'printf "L1 action\\n" >> "$KNOWNSTATE_RESOLVE_TEST_MARKER"; echo l1-action',
            "requires_confirm": False,
            "dry_run": None,
            "verify": 'grep -q "L1 action" "$KNOWNSTATE_RESOLVE_TEST_MARKER" && echo l1-verified',
            "what_it_does": "Runs the synthetic level 1 test cleanup.",
            "why_safe": "It only writes to the sandbox marker file.",
        },
        ["Check {UNIT} before cleanup.", "Remove only the sandbox test marker."],
    ),
    "KNOWNSTATE_TEST_L2": finding(
        "KNOWNSTATE_TEST_L2",
        "NOTICE",
        "Synthetic level 2 for {UNIT}",
        "Previewed cleanup for {UNIT}.",
        {
            "level": 2,
            "description": "Synthetic level 2 cleanup",
            "command": 'printf "L2 action %s\\n" "{UNIT}" >> "$KNOWNSTATE_RESOLVE_TEST_MARKER"; echo l2-action',
            "requires_confirm": True,
            "dry_run": 'printf "L2 preview %s\\n" "{UNIT}" >> "$KNOWNSTATE_RESOLVE_TEST_PREVIEW"; echo l2-preview',
            "verify": 'grep -q "L2 action demo.service" "$KNOWNSTATE_RESOLVE_TEST_MARKER" && echo l2-verified',
            "what_it_does": "Runs the synthetic level 2 test cleanup.",
            "why_safe": "It only writes inside the test sandbox.",
        },
        ["Preview the cleanup for {UNIT}.", "Confirm only after reading the preview."],
    ),
    "KNOWNSTATE_TEST_L3": finding(
        "KNOWNSTATE_TEST_L3",
        "WARN",
        "Synthetic level 3 for {UNIT}",
        "Manual repair is required for {UNIT}.",
        {
            "level": 3,
            "description": "Synthetic level 3 repair",
            "command": 'printf "%s\\n" "L3 repair {UNIT}"',
            "requires_confirm": True,
            "dry_run": 'printf "L3 preview %s\\n" "{UNIT}" >> "$KNOWNSTATE_RESOLVE_TEST_PREVIEW"; echo l3-preview',
            "verify": "echo l3-verify",
            "what_it_does": "Prints the synthetic manual repair command.",
            "why_safe": "Nothing runs until you copy and run the command yourself.",
        },
        ["Inspect {UNIT} logs first.", "Copy the repair command only when ready."],
    ),
    "KNOWNSTATE_TEST_L4": finding(
        "KNOWNSTATE_TEST_L4",
        "CRITICAL",
        "Synthetic level 4 manual finding",
        "Manual guidance only for {UNIT}.",
        {
            "level": 4,
            "description": "Synthetic level 4 manual step",
            "guidance": "Inspect {UNIT} by hand; never automate a repair.",
            "requires_confirm": True,
            "dry_run": None,
            "verify": "echo l4-verify",
            "what_it_does": "Explains the manual review for the synthetic finding.",
            "why_safe": "It changes nothing automatically and keeps manual control.",
        },
        ["Back up data before touching {UNIT}.", "Do not automate the manual repair."],
    ),
    "KNOWNSTATE_TEST_NO_FIX": finding(
        "KNOWNSTATE_TEST_NO_FIX",
        "NOTICE",
        "Synthetic no-fix finding",
        "No automated fix exists.",
        None,
        ["Open the report details.", "Ask an administrator if unsure."],
    ),
    "KNOWNSTATE_TEST_INFO": finding(
        "KNOWNSTATE_TEST_INFO",
        "INFO",
        "Synthetic info finding",
        "Optional information for {UNIT}.",
        None,
        ["Run the optional check for {UNIT}.", "Read the output when convenient."],
    ),
}
payload = {
    "schema_version": "1.2",
    "placeholder_schema": {"allowed": ["UNIT", "SCOPE_FLAG"]},
    "findings": findings,
}
Path(sys.argv[1]).write_text(json.dumps(payload, indent=2), encoding="utf-8")
PY

    if python3 "$KNOWNSTATE_FINDINGS_ENGINE" validate-catalog "$catalog" >/dev/null 2>&1; then
        record_pass "resolve sandbox catalog validates cleanly"
    else
        record_fail "resolve sandbox catalog is invalid"
    fi

    resolve_with_pty() {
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

    local -a resolve_env=(
        "KNOWNSTATE_CATALOG_FILE=$catalog"
        "KNOWNSTATE_REPORTS_DIR=$reports_dir"
        "KNOWNSTATE_LOG_FILE=$sandbox/logs/knownstate.log"
        "KNOWNSTATE_LAST_SEEN_FILE=$sandbox/last_seen"
        "KNOWNSTATE_RESOLVE_TEST_MARKER=$marker"
        "KNOWNSTATE_RESOLVE_TEST_PREVIEW=$preview"
    )

    status=0
    output=$(env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_TEST_L1 UNIT=demo.service < /dev/null 2>&1) || status=$?
    if (( status == 0 )) && [[ "$output" == *"Synthetic level 1 finding"* ]] \
        && [[ "$output" == *"In Plain English : Safe cleanup for demo.service."* ]] \
        && [[ "$output" == *"Safety Level     : [Level 1]"* ]] \
        && [[ "$output" == *"How to Fix / Next Steps:"* ]] \
        && [[ "$output" == *"What it does :"* ]] \
        && [[ "$output" == *"Why it's safe:"* ]] \
        && [[ "$output" == *"not a terminal"* ]] && [[ ! -e "$marker" ]]; then
        record_pass "resolve Level 1 shows details and refuses non-interactive stdin"
    else
        record_fail "resolve Level 1 non-interactive refusal failed (exit $status)"
    fi

    rm -f -- "$marker" "$preview"
    status=0
    output=$(env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_TEST_L2 UNIT=demo.service < /dev/null 2>&1) || status=$?
    if (( status == 0 )) && [[ "$output" == *"l2-preview"* ]] \
        && [[ "$output" == *"What it does :"*"Dry-run preview:"* ]] \
        && [[ "$output" == *"Why it's safe:"*"Dry-run preview:"* ]] \
        && [[ "$output" == *"not a terminal"* ]] \
        && [[ ! -e "$marker" ]] && grep -q 'L2 preview demo.service' "$preview" 2>/dev/null; then
        record_pass "resolve Level 2 runs the preview and stops on non-interactive stdin"
    else
        record_fail "resolve Level 2 preview or non-interactive refusal failed (exit $status)"
    fi

    rm -f -- "$marker" "$preview"
    status=0
    output=$(resolve_with_pty "n" env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_TEST_L2 UNIT=demo.service 2>&1) || status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"Run this Level 2 action now? [y/N]: "* ]] \
        && [[ "$output" == *"Cancelled. No changes were made."* ]] \
        && [[ ! -e "$marker" ]] && grep -q 'L2 preview demo.service' "$preview" 2>/dev/null; then
        record_pass "resolve Level 2 cancels cleanly on N without running the action"
    else
        record_fail "resolve Level 2 cancel on N failed (exit $status)"
    fi

    rm -f -- "$marker" "$preview"
    status=0
    output=$(resolve_with_pty "y" env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_TEST_L1 UNIT=demo.service 2>&1) || status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"Run this Level 1 action now? [y/N]: "* ]] \
        && [[ "$output" == *"l1-action"* ]] \
        && [[ "$output" == *"Verification passed."* ]] \
        && grep -q 'L1 action' "$marker" 2>/dev/null; then
        record_pass "resolve Level 1 runs the action and verify after y"
    else
        record_fail "resolve Level 1 action execution failed (exit $status)"
    fi

    rm -f -- "$marker" "$preview"
    status=0
    output=$(resolve_with_pty "y" env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_TEST_L2 UNIT=demo.service 2>&1) || status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"Run this Level 2 action now? [y/N]: "* ]] \
        && [[ "$output" == *"Verification passed."* ]] \
        && grep -q 'L2 action demo.service' "$marker" 2>/dev/null \
        && grep -q 'L2 preview demo.service' "$preview" 2>/dev/null; then
        record_pass "resolve Level 2 runs preview, action, and verify after y"
    else
        record_fail "resolve Level 2 action execution failed (exit $status)"
    fi

    rm -f -- "$marker" "$preview"
    status=0
    output=$(env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_TEST_L3 UNIT=manual.service < /dev/null 2>&1) || status=$?
    if (( status == 0 )) && [[ "$output" == *"l3-preview"* ]] \
        && grep -q 'L3 preview manual.service' "$preview" 2>/dev/null \
        && [[ "$output" == *"How to Fix / Next Steps:"* ]] \
        && [[ "$output" == *"What it does :"*"[Level 3 — Manual Confirmation Required]"* ]] \
        && [[ "$output" == *"Why it's safe:"*"[Level 3 — Manual Confirmation Required]"* ]] \
        && [[ "$output" == *"[Level 3 — Manual Confirmation Required]"* ]] \
        && [[ "$output" == *'Repair : printf "%s\n" "L3 repair manual.service"'* ]] \
        && [[ "$output" == *"Verify : echo l3-verify"* ]] \
        && [[ "$output" != *"Verification passed"* ]] && [[ ! -e "$marker" ]]; then
        record_pass "resolve Level 3 previews and prints manual repair and verify commands"
    else
        record_fail "resolve Level 3 behavior failed (exit $status)"
    fi

    status=0
    output=$(env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_TEST_L3 < /dev/null 2>&1) || status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"Tip: pass context like UNIT=apport.service or MOUNT=/home"* ]]; then
        record_pass "resolve prints the unresolved placeholder tip"
    else
        record_fail "resolve did not print the unresolved placeholder tip (exit $status)"
    fi

    status=0
    output=$(env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_TEST_L4 UNIT=critical.service < /dev/null 2>&1) || status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"[Level 4 — Manual Intervention Only]"* ]] \
        && [[ "$output" == *"How to Fix / Next Steps:"* ]] \
        && [[ "$output" == *"What to do   :"* ]] \
        && [[ "$output" == *"Why to be careful:"* ]] \
        && [[ "$output" == *"Guidance : Inspect critical.service by hand; never automate a repair."* ]] \
        && [[ "$output" == *"No command is executed automatically"* ]] && [[ ! -e "$marker" ]]; then
        record_pass "resolve Level 4 prints manual guidance only and exits 0"
    else
        record_fail "resolve Level 4 behavior failed (exit $status)"
    fi

    status=0
    output=$(env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_TEST_NO_FIX < /dev/null 2>&1) || status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"No automated remediation is defined"* ]] \
        && [[ "$output" == *"How to Fix / Next Steps:"* ]] \
        && [[ "$output" == *"Open the report details."* ]]; then
        record_pass "resolve handles a catalog finding without remediation"
    else
        record_fail "resolve no-remediation finding failed (exit $status)"
    fi

    status=0
    output=$(env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_TEST_INFO UNIT=demo.service < /dev/null 2>&1) || status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"What You Can Do (Optional):"* ]] \
        && [[ "$output" == *"Run the optional check for demo.service."* ]]; then
        record_pass "resolve shows the optional playbook heading for INFO findings"
    else
        record_fail "resolve INFO optional playbook failed (exit $status)"
    fi

    status=0
    output=$(env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_NOT_IN_CATALOG < /dev/null 2>&1) || status=$?
    if (( status == 1 )) && [[ "$output" == *"Unknown Finding ID"* ]]; then
        record_pass "resolve exits 1 for an unknown Finding ID"
    else
        record_fail "resolve unknown Finding ID did not exit 1 (exit $status)"
    fi

    env "${resolve_env[@]}" bash "$cli" resolve --bogus \
        < /dev/null >/dev/null 2>&1 || bad_option=$?
    env "${resolve_env[@]}" bash "$cli" resolve \
        KNOWNSTATE_TEST_L1 badarg < /dev/null >/dev/null 2>&1 || bad_arg=$?
    env "${resolve_env[@]}" bash "$cli" resolve --help \
        < /dev/null >/dev/null 2>&1 || help_status=$?
    if (( bad_option == 2 && bad_arg == 2 && help_status == 0 )); then
        record_pass "resolve rejects invalid usage with exit 2 and help exits 0"
    else
        record_fail "resolve usage exit codes wrong (option=$bad_option arg=$bad_arg help=$help_status)"
    fi

    status=0
    output=$(env "${resolve_env[@]}" bash "$cli" resolve \
        < /dev/null 2>&1) || status=$?
    if (( status == 0 )) && [[ "$output" == *"No overview report found"* ]] \
        && [[ "$output" == *"knownstate overview"* ]]; then
        record_pass "resolve with no report prints a quick overview prompt"
    else
        record_fail "resolve no-report prompt failed (exit $status)"
    fi

    cat > "$reports_dir/overview_20260101_000000.txt" <<'REPORT'
KNOWNSTATE OVERVIEW
PRIORITY FINDINGS
  - [WARN] KNOWNSTATE_TEST_L3 [ACTIONABLE] (test) Synthetic level 3
  - [CRITICAL] KNOWNSTATE_TEST_L4 [ACTIONABLE] (test) Synthetic level 4
  - [NOTICE] KNOWNSTATE_TEST_L1 [ACTIONABLE] (test) Synthetic level 1
  - [NOTICE] KNOWNSTATE_TEST_NO_FIX (test) Synthetic no fix
DIAGNOSTIC ACTIONS
[WARN] KNOWNSTATE_TEST_L3 [ACTIONABLE] (test)
  Resolve      : knownstate resolve KNOWNSTATE_TEST_L3 UNIT=manual.service
REPORT

    status=0
    output=$(env "${resolve_env[@]}" bash "$cli" resolve \
        < /dev/null 2>&1) || status=$?
    if (( status == 0 )) && [[ "$output" == *"KNOWNSTATE_TEST_L3"* ]] \
        && [[ "$output" == *"knownstate resolve KNOWNSTATE_TEST_L3 UNIT=manual.service"* ]] \
        && [[ "$output" == *"[Level 4 — manual guidance only]"* ]] \
        && [[ "$output" == *"[Level 3 — review & manual confirm]"* ]] \
        && [[ "$output" == *"[Level 1]"* ]] \
        && [[ "$output" == *"[Manual review] KNOWNSTATE_TEST_NO_FIX"* ]]; then
        record_pass "resolve lists active findings with tiers and exact commands"
    else
        record_fail "resolve active-finding listing incomplete (exit $status)"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 31. v0.9.0 Milestone 3 — Sanitized Support Bundle
# ------------------------------------------------------------

test_v090_bundle() {
    section "31. v0.9.0 Sanitized Support Bundle"

    local cli="$KNOWNSTATE_ROOT/knownstate"
    local sandbox home config_dir fake_modules bundle_file extract_dir
    local status=0 output="" listing="" missing_members="" probe=""
    local overwrite_status=0 overwrite_output="" before_hash after_hash
    local bad_option=0 missing_output=0 help_status=0

    sandbox=$(mktemp -d "/tmp/knownstate_bundle_suite.XXXXXX")
    home="$sandbox/home"
    config_dir="$sandbox/config"
    fake_modules="$sandbox/modules"
    extract_dir="$sandbox/extract"
    bundle_file="$sandbox/out/knownstate-support.tar.gz"
    mkdir -p "$home" "$config_dir" "$sandbox/reports" "$sandbox/notify" \
        "$sandbox/snapshots" "$sandbox/logs" "$extract_dir"

    cp "$KNOWNSTATE_ROOT/config/settings.conf" "$config_dir/settings.conf"
    cat > "$config_dir/local.conf" <<'EOF'
DISK_WARN_PERCENT=70
TIMER_INTERVAL_HEALTH="hourly"
BUNDLE_API_KEY=do-not-leak
BUNDLE_RAW_SECRET=do-not-leak-raw
EOF

    local module other
    for module in health/health_check.sh boot/boot_audit.sh \
        network/network_audit.sh storage/storage_audit.sh \
        security/security_audit.sh packages/package_audit.sh \
        maintenance/maintenance_audit.sh hardware/hardware_audit.sh \
        diagnostics/diagnostics.sh; do
        mkdir -p -- "$fake_modules/$(dirname -- "$module")"
    done
    cat > "$fake_modules/health/health_check.sh" <<'SH'
#!/usr/bin/env bash
printf '[PASS] Synthetic bundle health check\n'
printf 'user=%s\n' "${USER:-}"
printf 'home=%s\n' "${HOME:-}"
printf 'host=%s\n' "$(hostname)"
printf 'ipv4=203.0.113.42 other=198.51.100.7 loop=127.0.0.1\n'
printf 'ipv6=2001:db8::5 loop6=::1\n'
printf 'mac=AA:BB:CC:DD:EE:FF\n'
printf 'uuid=12345678-1234-5678-1234-567812345678\n'
printf 'disk=/dev/disk/by-uuid/12345678-1234-5678-1234-567812345678\n'
SH
    for other in boot/boot_audit.sh network/network_audit.sh \
        storage/storage_audit.sh security/security_audit.sh \
        packages/package_audit.sh maintenance/maintenance_audit.sh \
        hardware/hardware_audit.sh diagnostics/diagnostics.sh; do
        cat > "$fake_modules/$other" <<'SH'
#!/usr/bin/env bash
printf '[PASS] Synthetic module ok\n'
SH
    done

    local -a bundle_env=(
        "USER=bundleuser"
        "LOGNAME=bundleuser"
        "HOME=$home"
        "KNOWNSTATE_SETTINGS_FILE=$config_dir/settings.conf"
        "KNOWNSTATE_OVERVIEW_MODULE_ROOT=$fake_modules"
        "KNOWNSTATE_REPORTS_DIR=$sandbox/reports"
        "KNOWNSTATE_NOTIFY_STATE_DIR=$sandbox/notify"
        "KNOWNSTATE_SNAPSHOT_DIR=$sandbox/snapshots"
        "KNOWNSTATE_LOG_DIR=$sandbox/logs"
        "KNOWNSTATE_LOG_FILE=$sandbox/logs/knownstate.log"
        "KNOWNSTATE_LAST_SEEN_FILE=$sandbox/last_seen"
    )

    status=0
    output=$(env "${bundle_env[@]}" bash "$cli" bundle \
        --output "$bundle_file" < /dev/null 2>&1) || status=$?
    if (( status == 0 )) && [[ -s "$bundle_file" ]]; then
        listing=$(tar -tzf "$bundle_file" 2>/dev/null || true)
        for module in MANIFEST.txt version.txt doctor.txt timer_status.txt \
            overview.json overview_report.txt settings.txt; do
            grep -qx "$module" <<< "$listing" || missing_members+="$module "
        done
        tar -xzf "$bundle_file" -C "$extract_dir" 2>/dev/null || true
    fi

    probe=$(python3 - "$extract_dir" "$home" "$(hostname)" \
        "$(hostname -f 2>/dev/null || hostname)" <<'PY'
import json, sys
from pathlib import Path

root = Path(sys.argv[1])
home = sys.argv[2]
hosts = [
    h for h in sys.argv[3:5]
    if h and h.lower() not in ("localhost", "localhost.localdomain")
]
if not root.is_dir():
    print("bad:no-extract")
    raise SystemExit(0)

texts = {}
for path in sorted(root.iterdir()):
    if path.is_file():
        texts[path.name] = path.read_text(encoding="utf-8", errors="replace")
manifest = texts.get("MANIFEST.txt", "")
collected = "\n".join(
    text for name, text in texts.items() if name != "MANIFEST.txt"
)
settings = texts.get("settings.txt", "")
try:
    overview = json.loads(texts.get("overview.json", ""))
    json_ok = isinstance(overview, dict) and overview.get("schema_version") == "1.0"
except ValueError:
    json_ok = False

forbidden = [
    "bundleuser",
    home,
    *hosts,
    "203.0.113.42",
    "198.51.100.7",
    "2001:db8::5",
    "AA:BB:CC:DD:EE:FF",
    "aa:bb:cc:dd:ee:ff",
    "12345678-1234-5678-1234-567812345678",
    "do-not-leak",
    "BUNDLE_API_KEY",
    "BUNDLE_RAW_SECRET",
]
checks = [
    json_ok,
    all(
        name in manifest
        for name in (
            "version.txt",
            "doctor.txt",
            "timer_status.txt",
            "overview.json",
            "overview_report.txt",
            "settings.txt",
            "MANIFEST.txt",
        )
    ),
    all(
        rule in manifest
        for rule in (
            "$USER",
            "<USER>",
            "$HOME",
            "<HOME>",
            "hostname and FQDN",
            "<HOST>",
            "<IP_N>",
            "<MAC_N>",
            "<UUID_N>",
        )
    ),
    all(secret not in collected for secret in forbidden),
    "<USER>" in collected,
    "<HOME>" in collected,
    "<HOST>" in collected,
    "<IP_1>" in collected,
    "<IP_2>" in collected,
    "<MAC_1>" in collected,
    "<UUID_1>" in collected,
    "127.0.0.1" in collected,
    "::1" in collected,
    "DISK_WARN_PERCENT=70" in settings,
    "TIMER_INTERVAL_HEALTH=hourly" in settings,
]
print("ok" if all(checks) else "bad:" + ",".join(
    str(index) for index, value in enumerate(checks) if not value
))
PY
)

    if (( status == 0 )) && [[ -z "$missing_members" ]] \
        && [[ "$probe" == "ok" ]]; then
        record_pass "bundle creates an inspectable archive with redacted identifiers"
    else
        record_fail "bundle archive or redaction check failed (exit $status, members: ${missing_members:-none}, probe: $probe)"
    fi

    printf 'keep-me\n' > "$sandbox/existing.tar.gz"
    before_hash=$(sha256sum "$sandbox/existing.tar.gz" | cut -d' ' -f1)
    overwrite_status=0
    overwrite_output=$(env "${bundle_env[@]}" bash "$cli" bundle \
        --output "$sandbox/existing.tar.gz" < /dev/null 2>&1) || overwrite_status=$?
    after_hash=$(sha256sum "$sandbox/existing.tar.gz" | cut -d' ' -f1)
    if (( overwrite_status == 1 )) \
        && [[ "$overwrite_output" == *"Refusing to overwrite existing file"* ]] \
        && [[ "$before_hash" == "$after_hash" ]]; then
        record_pass "bundle refuses to overwrite an existing output file"
    else
        record_fail "bundle overwrite refusal failed (exit $overwrite_status)"
    fi

    env "${bundle_env[@]}" bash "$cli" bundle --bogus \
        < /dev/null >/dev/null 2>&1 || bad_option=$?
    env "${bundle_env[@]}" bash "$cli" bundle --output \
        < /dev/null >/dev/null 2>&1 || missing_output=$?
    env "${bundle_env[@]}" bash "$cli" bundle --help \
        < /dev/null >/dev/null 2>&1 || help_status=$?
    if (( bad_option == 2 && missing_output == 2 && help_status == 0 )); then
        record_pass "bundle rejects invalid usage with exit 2 and help exits 0"
    else
        record_fail "bundle usage exit codes wrong (option=$bad_option missing=$missing_output help=$help_status)"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# 32. v0.9.0 Milestone 4 — Speedups, All-Mount Health & Audits
# ------------------------------------------------------------

test_v090_speed_and_audits() {
    section "32. v0.9.0 Speedups, All-Mount Health & Audits"

    local sandbox status output probe
    sandbox=$(mktemp -d "/tmp/knownstate_speed_audits.XXXXXX")
    mkdir -p "$sandbox/settings" "$sandbox/dfbin" "$sandbox/netbin" \
        "$sandbox/pkgbin" "$sandbox/sysbin" "$sandbox/dupbin"

    # All new settings are tracked, and doctor validates the new keys.
    local missing_keys="" key
    for key in MOUNT_IGNORE_PATTERNS PSI_CPU_WARN_AVG10 PSI_CPU_WARN_AVG60 \
        PSI_MEMORY_WARN_AVG10 PSI_MEMORY_WARN_AVG60 PSI_IO_WARN_AVG10 \
        PSI_IO_WARN_AVG60 BACKUP_EXPECT_DIR BACKUP_MAX_AGE_DAYS; do
        grep -q "^${key}=" "$KNOWNSTATE_ROOT/config/settings.conf" \
            || missing_keys+="$key "
    done
    if [[ -z "$missing_keys" ]]; then
        record_pass "settings.conf defines MOUNT, PSI, and BACKUP settings"
    else
        record_fail "settings.conf is missing: $missing_keys"
    fi

    cp "$KNOWNSTATE_ROOT/config/settings.conf" "$sandbox/settings/settings.conf"
    cat > "$sandbox/settings/local.conf" <<'EOF'
PSI_CPU_WARN_AVG10=150
PSI_IO_WARN_AVG60=abc
BACKUP_MAX_AGE_DAYS=-1
EOF
    status=0
    output=$(KNOWNSTATE_SETTINGS_FILE="$sandbox/settings/settings.conf" \
        bash "$KNOWNSTATE_ROOT/modules/doctor/doctor.sh" 2>&1) || status=$?
    local doctor_missing=""
    for key in PSI_CPU_WARN_AVG10 PSI_IO_WARN_AVG60 BACKUP_MAX_AGE_DAYS; do
        grep -q "\[WARN\] Invalid setting.*${key}" <<< "$output" \
            || doctor_missing+="$key "
    done
    if (( status == 0 )) && [[ -z "$doctor_missing" ]] \
        && [[ "$output" == *"Action needed"* ]]; then
        record_pass "doctor validates PSI thresholds and backup max age read-only"
    else
        record_fail "doctor missed new setting validation: ${doctor_missing:-none} (exit $status)"
    fi

    # All-mount disk/inode checks filter pseudo/ignored mounts and emit
    # per-mount WARN/CRITICAL or the new all-healthy PASS findings.
    cat > "$sandbox/dfbin/df" <<'SH'
#!/usr/bin/env bash
if [[ "${FAKE_DF_MODE:-bad}" == "bad" ]]; then
    if [[ "$*" == *"-i"* ]]; then
        cat <<'EOF'
Filesystem Type Inodes IUsed IFree IUse% Mounted on
/dev/sda2 ext4 100 4 96 4% /
/dev/sdb1 ext4 100 85 15 85% /data
/dev/sdc1 ext4 100 95 5 95% /backup
/dev/loop0 squashfs 0 0 0 - /snap/foo/1
tmpfs tmpfs 100 0 100 0% /run
/dev/sdd1 ext4 100 99 1 99% /ignored
EOF
    else
        cat <<'EOF'
Filesystem Type 1024-blocks Used Available Capacity Mounted on
/dev/sda2 ext4 100 20 80 20% /
/dev/sdb1 ext4 100 82 18 82% /data
/dev/sdc1 ext4 100 92 8 92% /backup
/dev/loop0 squashfs 100 100 0 100% /snap/foo/1
tmpfs tmpfs 100 0 100 0% /run
/dev/sdd1 ext4 100 99 1 99% /ignored
EOF
    fi
else
    if [[ "$*" == *"-i"* ]]; then
        cat <<'EOF'
Filesystem Type Inodes IUsed IFree IUse% Mounted on
/dev/sda2 ext4 100 10 90 10% /
/dev/sdb1 ext4 100 20 80 20% /data
/dev/sdc1 ext4 100 30 70 30% /backup
/dev/loop0 squashfs 0 0 0 - /snap/foo/1
tmpfs tmpfs 100 0 100 0% /run
/dev/sdd1 ext4 100 99 1 99% /ignored
EOF
    else
        cat <<'EOF'
Filesystem Type 1024-blocks Used Available Capacity Mounted on
/dev/sda2 ext4 100 20 80 20% /
/dev/sdb1 ext4 100 30 70 30% /data
/dev/sdc1 ext4 100 40 60 40% /backup
/dev/loop0 squashfs 100 100 0 100% /snap/foo/1
tmpfs tmpfs 100 0 100 0% /run
/dev/sdd1 ext4 100 99 1 99% /ignored
EOF
    fi
fi
SH
    chmod +x "$sandbox/dfbin/df"

    cat > "$sandbox/health_mounts.sh" <<'SH'
set -o nounset
set -o pipefail
export KNOWNSTATE_ROOT="$1"
export KNOWNSTATE_SETTINGS_FILE="$KNOWNSTATE_ROOT/config/settings.conf"
source "$KNOWNSTATE_ROOT/lib/common.sh"
export KNOWNSTATE_HEALTH_NO_AUTORUN=1
export KNOWNSTATE_SHARED_FINDINGS_FILE="$2"
source "$KNOWNSTATE_ROOT/modules/health/health_check.sh"
init_findings health
MOUNT_IGNORE_PATTERNS="/snap/* /ignored*"
PATH="$3:$PATH"
check_disk_space
check_inodes
SH

    local health_bad="$sandbox/health_bad.tsv"
    status=0
    FAKE_DF_MODE=bad bash "$sandbox/health_mounts.sh" "$KNOWNSTATE_ROOT" \
        "$health_bad" "$sandbox/dfbin" >/dev/null 2>&1 || status=$?
    if (( status == 0 )) \
        && grep -q 'KNOWNSTATE_DISK_MOUNT_WARN.*MOUNT=/data' "$health_bad" \
        && grep -q 'KNOWNSTATE_DISK_MOUNT_CRITICAL.*MOUNT=/backup' "$health_bad" \
        && grep -q 'KNOWNSTATE_INODE_MOUNT_WARN.*MOUNT=/data' "$health_bad" \
        && grep -q 'KNOWNSTATE_INODE_MOUNT_CRITICAL.*MOUNT=/backup' "$health_bad" \
        && ! grep -q 'MOUNT=/ignored' "$health_bad" \
        && ! grep -q '/snap/foo' "$health_bad" \
        && ! grep -q 'KNOWNSTATE_DISK_MOUNTS_OK' "$health_bad" \
        && ! grep -q 'KNOWNSTATE_INODE_MOUNTS_OK' "$health_bad";
    then
        record_pass "all-mount disk/inode checks emit per-mount WARN/CRITICAL and skip pseudo/ignored mounts"
    else
        record_fail "all-mount disk/inode per-mount findings or filtering failed"
    fi

    local health_good="$sandbox/health_good.tsv"
    status=0
    FAKE_DF_MODE=good bash "$sandbox/health_mounts.sh" "$KNOWNSTATE_ROOT" \
        "$health_good" "$sandbox/dfbin" >/dev/null 2>&1 || status=$?
    if (( status == 0 )) \
        && grep -q 'PASS.*KNOWNSTATE_DISK_MOUNTS_OK' "$health_good" \
        && grep -q 'PASS.*KNOWNSTATE_INODE_MOUNTS_OK' "$health_good" \
        && ! grep -q 'KNOWNSTATE_DISK_MOUNT_' "$health_good" \
        && ! grep -q 'KNOWNSTATE_INODE_MOUNT_' "$health_good" \
        && ! grep -q 'MOUNT=/ignored' "$health_good"; then
        record_pass "all-mount checks emit PASS when every real local mount is healthy"
    else
        record_fail "all-mount healthy PASS findings or ignore filtering failed"
    fi

    # PSI thresholds, unavailable-kernel INFO, and reboot-required packages.
    cat > "$sandbox/health_psi.sh" <<'SH'
set -o nounset
set -o pipefail
export KNOWNSTATE_ROOT="$1"
export KNOWNSTATE_SETTINGS_FILE="$KNOWNSTATE_ROOT/config/settings.conf"
source "$KNOWNSTATE_ROOT/lib/common.sh"
export KNOWNSTATE_HEALTH_NO_AUTORUN=1
export KNOWNSTATE_SHARED_FINDINGS_FILE="$2"
source "$KNOWNSTATE_ROOT/modules/health/health_check.sh"
init_findings health
KNOWNSTATE_PROC_PRESSURE_DIR="$3" check_psi_pressure
KNOWNSTATE_REBOOT_REQUIRED_FILE="$4" KNOWNSTATE_REBOOT_PKGS_FILE="$5" check_reboot_status
SH
    mkdir -p "$sandbox/pressure"
    cat > "$sandbox/pressure/cpu" <<'EOF'
some avg10=25.00 avg60=1.00 avg300=0.00 total=1000
full avg10=5.00 avg60=1.00 avg300=0.00 total=500
EOF
    for key in memory io; do
        printf 'some avg10=1.00 avg60=1.00 avg300=1.00 total=10\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=0\n' \
            > "$sandbox/pressure/$key"
    done
    : > "$sandbox/reboot-required"
    printf 'linux-image-6.8.0\nlibc6\nlibc6\n' > "$sandbox/reboot.pkgs"
    local psi_reboot="$sandbox/psi_reboot.tsv"
    status=0
    bash "$sandbox/health_psi.sh" "$KNOWNSTATE_ROOT" "$psi_reboot" \
        "$sandbox/pressure" "$sandbox/reboot-required" "$sandbox/reboot.pkgs" \
        >/dev/null 2>&1 || status=$?
    if (( status == 0 )) \
        && grep -q 'WARN.*KNOWNSTATE_PSI_PRESSURE.*PSI cpu' "$psi_reboot" \
        && grep -q 'NOTICE.*KNOWNSTATE_REBOOT_REQUIRED.*linux-image-6.8.0, libc6' "$psi_reboot"; then
        record_pass "PSI thresholds warn on elevated pressure and reboot notice includes triggering packages"
    else
        record_fail "PSI warning or reboot package message failed"
    fi

    local psi_missing="$sandbox/psi_missing.tsv"
    status=0
    bash "$sandbox/health_psi.sh" "$KNOWNSTATE_ROOT" "$psi_missing" \
        "$sandbox/no-such-pressure" "$sandbox/no-such-reboot" "$sandbox/no-such-pkgs" \
        >/dev/null 2>&1 || status=$?
    if (( status == 0 )) \
        && grep -q 'INFO.*KNOWNSTATE_PSI_UNAVAILABLE' "$psi_missing" \
        && grep -q 'PASS.*KNOWNSTATE_REBOOT_NOT_REQUIRED' "$psi_missing"; then
        record_pass "PSI unavailable on older kernels reports INFO cleanly"
    else
        record_fail "PSI unavailable INFO or clean reboot state failed"
    fi

    # Auto-upgrades and backup freshness checks (read-only config, temp archives).
    cat > "$sandbox/security_checks.sh" <<'SH'
set -o nounset
set -o pipefail
export KNOWNSTATE_ROOT="$1"
export KNOWNSTATE_SETTINGS_FILE="$KNOWNSTATE_ROOT/config/settings.conf"
source "$KNOWNSTATE_ROOT/lib/common.sh"
export KNOWNSTATE_SECURITY_NO_AUTORUN=1
export KNOWNSTATE_SHARED_FINDINGS_FILE="$2"
source "$KNOWNSTATE_ROOT/modules/security/security_audit.sh"
init_findings security
KNOWNSTATE_AUTO_UPGRADES_FILE="$3" check_auto_upgrades
KNOWNSTATE_AUTO_UPGRADES_FILE="$4" check_auto_upgrades
BACKUP_EXPECT_DIR="" check_backup_freshness
BACKUP_EXPECT_DIR="$5" BACKUP_MAX_AGE_DAYS=7 check_backup_freshness
BACKUP_EXPECT_DIR="$5/empty" BACKUP_MAX_AGE_DAYS=7 check_backup_freshness
touch "$5/new.tar.gz"
BACKUP_EXPECT_DIR="$5" BACKUP_MAX_AGE_DAYS=7 check_backup_freshness
SH
    printf 'APT::Periodic::Unattended-Upgrade "1";\n' > "$sandbox/auto-on"
    printf 'APT::Periodic::Unattended-Upgrade "0";\n' > "$sandbox/auto-off"
    mkdir -p "$sandbox/backup/empty"
    touch -d '7 days ago 1 hour ago' "$sandbox/backup/old-backup.tar.gz"
    local security_findings="$sandbox/security.tsv"
    status=0
    bash "$sandbox/security_checks.sh" "$KNOWNSTATE_ROOT" "$security_findings" \
        "$sandbox/auto-on" "$sandbox/auto-off" "$sandbox/backup" \
        >/dev/null 2>&1 || status=$?
    if (( status == 0 )) \
        && grep -q 'PASS.*KNOWNSTATE_SECURITY_AUTO_UPGRADES_OK' "$security_findings" \
        && grep -q 'NOTICE.*KNOWNSTATE_SECURITY_AUTO_UPGRADES_DISABLED' "$security_findings" \
        && grep -q 'INFO.*KNOWNSTATE_SECURITY_BACKUP_NOT_CONFIGURED' "$security_findings" \
        && grep -q 'NOTICE.*KNOWNSTATE_SECURITY_BACKUP_STALE' "$security_findings" \
        && grep -q 'NOTICE.*KNOWNSTATE_SECURITY_BACKUP_MISSING' "$security_findings" \
        && grep -q 'PASS.*KNOWNSTATE_SECURITY_BACKUP_FRESH' "$security_findings"; then
        record_pass "security audit checks auto-upgrades and backup freshness in all states"
    else
        record_fail "security auto-upgrade or backup freshness checks failed"
    fi

    # Bounded DNS lookup (timeout 5) and external listener drift baseline.
    cat > "$sandbox/netbin/timeout" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${FAKE_TIMEOUT_LOG:-/dev/null}"
exit 124
SH
    cat > "$sandbox/netbin/getent" <<'SH'
#!/usr/bin/env bash
exit 0
SH
    chmod +x "$sandbox/netbin/timeout" "$sandbox/netbin/getent"
    cat > "$sandbox/network_checks.sh" <<'SH'
set -o nounset
set -o pipefail
export KNOWNSTATE_ROOT="$1"
export KNOWNSTATE_SETTINGS_FILE="$KNOWNSTATE_ROOT/config/settings.conf"
source "$KNOWNSTATE_ROOT/lib/common.sh"
export KNOWNSTATE_NETWORK_NO_AUTORUN=1
export KNOWNSTATE_SHARED_FINDINGS_FILE="$2"
source "$KNOWNSTATE_ROOT/modules/network/network_audit.sh"
init_findings network
KNOWNSTATE_RESOLV_CONF="$3" check_dns_resolution
KNOWNSTATE_SNAPSHOT_DIR="$4" check_listener_drift "$5"
KNOWNSTATE_SNAPSHOT_DIR="$4" check_listener_drift "$6"
KNOWNSTATE_SNAPSHOT_DIR="$4" check_listener_drift "$6"
SH
    printf 'nameserver 127.0.0.53\n' > "$sandbox/resolv.conf"
    local sockets_one sockets_two net_findings="$sandbox/network.tsv"
    sockets_one='tcp LISTEN 0 4096 0.0.0.0:22 0.0.0.0:* users:(("sshd",pid=1,fd=3))'$'\n'
    sockets_one+='udp UNCONN 0 0 127.0.0.53%lo:53 0.0.0.0:* users:(("resolved",pid=2,fd=4))'
    sockets_two="$sockets_one"$'\n'
    sockets_two+='tcp LISTEN 0 4096 0.0.0.0:9999 0.0.0.0:* users:(("nc",pid=7,fd=8))'
    status=0
    PATH="$sandbox/netbin:$PATH" FAKE_TIMEOUT_LOG="$sandbox/timeout.log" \
        bash "$sandbox/network_checks.sh" "$KNOWNSTATE_ROOT" "$net_findings" \
        "$sandbox/resolv.conf" "$sandbox/net-snap" "$sockets_one" "$sockets_two" \
        >/dev/null 2>&1 || status=$?
    if (( status == 0 )) \
        && grep -qx '5 getent hosts ubuntu.com' "$sandbox/timeout.log" 2>/dev/null \
        && grep -q 'WARN.*KNOWNSTATE_NET_DNS_FAILED' "$net_findings" \
        && grep -q 'INFO.*KNOWNSTATE_NET_LISTENERS_BASELINE' "$net_findings" \
        && grep -q 'NOTICE.*KNOWNSTATE_NET_NEW_LISTENER.*tcp/9999' "$net_findings" \
        && grep -q 'PASS.*KNOWNSTATE_NET_LISTENERS_OK' "$net_findings" \
        && python3 - "$sandbox/net-snap/network_baseline.json" <<'PY'
import json, sys
from pathlib import Path

data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
listeners = data.get("listeners", [])
ok = (
    any(item.startswith("tcp/22 0.0.0.0 [sshd]") for item in listeners)
    and any(item.startswith("tcp/9999 0.0.0.0 [nc]") for item in listeners)
    and not any("udp/53" in item for item in listeners)
)
raise SystemExit(0 if ok else 1)
PY
    then
        record_pass "network audit bounds DNS lookup with timeout 5 and tracks listener drift"
    else
        record_fail "DNS timeout finding or external listener drift baseline failed"
    fi

    # One dpkg-query invocation feeds both database checks and package counting.
    cat > "$sandbox/pkgbin/dpkg-query" <<'SH'
#!/usr/bin/env bash
printf 'call\n' >> "${FAKE_DPKG_LOG:-/dev/null}"
printf 'install ok installed\tpkg-one\ninstall ok installed\tpkg-two\ndeinstall ok config-files\told-pkg\ninstall reinstreq half-installed\tbroken-pkg\n'
SH
    chmod +x "$sandbox/pkgbin/dpkg-query"
    cat > "$sandbox/package_cache.sh" <<'SH'
set -o nounset
set -o pipefail
export KNOWNSTATE_ROOT="$1"
export KNOWNSTATE_SETTINGS_FILE="$KNOWNSTATE_ROOT/config/settings.conf"
source "$KNOWNSTATE_ROOT/lib/common.sh"
export KNOWNSTATE_PACKAGES_NO_AUTORUN=1
source "$KNOWNSTATE_ROOT/modules/packages/package_audit.sh"
count_installed_deb_packages
printf '\n--\n'
broken_dpkg_records
SH
    probe=""
    status=0
    probe=$(PATH="$sandbox/pkgbin:$PATH" FAKE_DPKG_LOG="$sandbox/dpkg.log" \
        bash "$sandbox/package_cache.sh" "$KNOWNSTATE_ROOT" 2>/dev/null) || status=$?
    if (( status == 0 )) \
        && [[ "${probe%%$'\n'*}" == "2" ]] \
        && [[ "$probe" == *"broken-pkg"* ]] \
        && [[ "$(wc -l < "$sandbox/dpkg.log")" -eq 1 ]]; then
        record_pass "package audit reuses one dpkg-query output for counting and database checks"
    else
        record_fail "package audit invoked dpkg-query more than once or misread records"
    fi

    # Duplicate scan preserves exact results while proving the 4 KiB filter.
    mkdir -p "$sandbox/dup_scan" "$sandbox/dup_reports"
    python3 - "$sandbox/dup_scan" <<'PY'
import sys
from pathlib import Path

directory = Path(sys.argv[1])
size = 4096
(directory / "same-a.bin").write_bytes(b"A" * size + b"tail-one")
(directory / "same-b.bin").write_bytes(b"A" * size + b"tail-one")
(directory / "prefix-a.bin").write_bytes(b"B" * size + b"tail-one")
(directory / "prefix-b.bin").write_bytes(b"C" * size + b"tail-two")
(directory / "tail-a.bin").write_bytes(b"D" * size + b"tail-one")
(directory / "tail-b.bin").write_bytes(b"D" * size + b"tail-two")
PY
    status=0
    output=$(KNOWNSTATE_REPORTS_DIR="$sandbox/dup_reports" \
        KNOWNSTATE_NOTIFY_STATE_DIR="$sandbox/dup_notify" \
        KNOWNSTATE_SNAPSHOT_DIR="$sandbox/dup_snap" \
        KNOWNSTATE_LOG_FILE="$sandbox/dup.log" \
        python3 "$KNOWNSTATE_ROOT/modules/storage/duplicate_scan.py" \
        --scan-dir "$sandbox/dup_scan" --min-size-mib 0 --full 2>&1) || status=$?
    if (( status == 0 )) \
        && [[ "$output" == *"Files hashed: 4"* ]] \
        && [[ "$output" == *"Duplicate groups confirmed: 1"* ]] \
        && python3 - "$sandbox/dup_reports" <<'PY'
import csv, sys
from pathlib import Path

reports = list(Path(sys.argv[1]).glob("duplicates_*.csv"))
if len(reports) != 1:
    raise SystemExit(1)
with reports[0].open(newline="", encoding="utf-8") as handle:
    rows = list(csv.DictReader(handle))
names = sorted(Path(row["File Path"]).name for row in rows)
raise SystemExit(0 if names == ["same-a.bin", "same-b.bin"] else 1)
PY
    then
        record_pass "duplicate scan prefix filter reports only full-hash exact duplicates"
    else
        record_fail "duplicate scan prefix filtering or exact output failed (exit $status)"
    fi

    # Shared $HOME scan feeds large-file and stale-Downloads checks.
    mkdir -p "$sandbox/storage_home/Downloads"
    printf 'x%.0s' {1..5000} > "$sandbox/storage_home/large.txt"
    cp "$sandbox/storage_home/large.txt" "$sandbox/storage_home/Downloads/old.txt"
    touch -d '30 days ago' "$sandbox/storage_home/Downloads/old.txt"
    printf 'LARGE_FILE_SIZE="+1k"\nOLD_DOWNLOAD_DAYS=10\n' \
        > "$sandbox/storage-settings.conf"
    status=0
    output=$(HOME="$sandbox/storage_home" \
        KNOWNSTATE_SETTINGS_FILE="$sandbox/storage-settings.conf" \
        KNOWNSTATE_REPORTS_DIR="$sandbox/storage_reports" \
        KNOWNSTATE_NOTIFY_STATE_DIR="$sandbox/storage_notify" \
        KNOWNSTATE_SNAPSHOT_DIR="$sandbox/storage_snap" \
        KNOWNSTATE_LOG_FILE="$sandbox/storage.log" \
        bash "$KNOWNSTATE_ROOT/knownstate" storage --json 2>/dev/null) || status=$?
    printf '%s' "$output" > "$sandbox/storage.json"
    if (( status == 0 )) && python3 - "$sandbox/storage.json" <<'PY'
import json, sys
from pathlib import Path

data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
ids = {finding.get("id"): finding.get("severity") for finding in data.get("findings", [])}
ok = (
    ids.get("KNOWNSTATE_LARGE_FILES_FOUND") == "NOTICE"
    and ids.get("KNOWNSTATE_OLD_DOWNLOADS_FOUND") == "NOTICE"
)
raise SystemExit(0 if ok else 1)
PY
    then
        record_pass "storage audit reuses the shared HOME scan for large files and stale Downloads"
    else
        record_fail "storage shared HOME scan results are missing (exit $status)"
    fi

    # Baseline du fast path (safe fallback is covered by engine unit tests).
    cat > "$sandbox/dupbin/du" <<'SH'
#!/usr/bin/env bash
printf '7\t%s\n' "${@: -1}"
SH
    chmod +x "$sandbox/dupbin/du"
    mkdir -p "$sandbox/journal_dir"
    status=0
    probe=$(PATH="$sandbox/dupbin:$PATH" KNOWNSTATE_ROOT="$KNOWNSTATE_ROOT" \
        python3 - "$KNOWNSTATE_ROOT" "$sandbox/journal_dir" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]) / "lib"))
import baseline_engine
print(baseline_engine.get_dir_mb(sys.argv[2]))
PY
) || status=$?
    if (( status == 0 )) && [[ "$probe" == "7" ]]; then
        record_pass "baseline engine uses du -sm for journal directory size"
    else
        record_fail "baseline engine du fast path returned: ${probe:-empty}"
    fi

    # Autostart desktop entries and user timers enter software drift.
    mkdir -p "$sandbox/drift_home/.config/autostart" \
        "$sandbox/drift_home/.config/systemd/user"
    printf '[Desktop Entry]\nExec=helper\n' \
        > "$sandbox/drift_home/.config/autostart/helper.desktop"
    printf '[Unit]\n' \
        > "$sandbox/drift_home/.config/systemd/user/demo.timer"
    cat > "$sandbox/sysbin/systemctl" <<'SH'
#!/usr/bin/env bash
exit 0
SH
    chmod +x "$sandbox/sysbin/systemctl"
    : > "$sandbox/drift_findings.tsv"
    status=0
    HOME="$sandbox/drift_home" KNOWNSTATE_SNAPSHOT_DIR="$sandbox/drift_snap" \
        PATH="$sandbox/sysbin:$PATH" \
        python3 "$KNOWNSTATE_ROOT/lib/drift_engine.py" record \
        "$sandbox/drift_findings.tsv" >/dev/null 2>&1 || status=$?
    printf '[Desktop Entry]\nExec=changed\n' \
        > "$sandbox/drift_home/.config/autostart/helper.desktop"
    printf '[Desktop Entry]\nExec=new\n' \
        > "$sandbox/drift_home/.config/autostart/new.desktop"
    printf '[Unit]\n' \
        > "$sandbox/drift_home/.config/systemd/user/new.timer"
    output=""
    if (( status == 0 )); then
        output=$(HOME="$sandbox/drift_home" KNOWNSTATE_SNAPSHOT_DIR="$sandbox/drift_snap" \
            PATH="$sandbox/sysbin:$PATH" \
            python3 "$KNOWNSTATE_ROOT/lib/drift_engine.py" record \
            "$sandbox/drift_findings.tsv" 2>&1) || status=$?
    fi
    if (( status == 0 )) \
        && [[ "$output" == *"[Autostart Updated] helper.desktop:"* ]] \
        && [[ "$output" == *"[Autostart Added] new.desktop"* ]] \
        && [[ "$output" == *"[User Timers Added] new.timer"* ]] \
        && python3 - "$sandbox/drift_snap/software_baseline.json" <<'PY'
import json, sys
from pathlib import Path

data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
ok = (
    "helper.desktop" in data.get("autostart", {})
    and "new.desktop" in data.get("autostart", {})
    and "demo.timer" in data.get("user_timers", [])
    and "new.timer" in data.get("user_timers", [])
)
raise SystemExit(0 if ok else 1)
PY
    then
        record_pass "drift engine tracks autostart entries and user timers"
    else
        record_fail "autostart or user-timer drift tracking failed (exit $status)"
    fi

    rm -rf -- "$sandbox"
}

# ------------------------------------------------------------
# Main execution
# ------------------------------------------------------------

banner
test_core_files
test_code_syntax
test_catalog_integrity
test_findings_engine_pipeline
test_record_finding_contract
test_remediation_tiers
test_maintenance_remediation_loop
test_module_wiring
test_phase7_posture
test_phase8_backup_test_restore
test_phase8_duplicate_tiers
test_security_world_writable
test_noise_filters
test_md_mirror_sync
test_cli_argument_contract
test_report_terminal_digest
test_phase9_hardware_thermal
test_report_capture_parity
test_report_timers
test_report_retention
test_report_notifications
test_public_release_portability
test_doctor_command
test_json_output
test_tour_command
test_whats_new_and_upgrade_notice
test_user_unit_diagnostics
test_v090_core_hygiene
test_v090_configuration_validation
test_v090_resolve
test_v090_bundle
test_v090_speed_and_audits

section "Self-Test Summary"
info "Checks Passed : $PASS_COUNT"
info "Checks Failed : $FAIL_COUNT"

if (( FAIL_COUNT > 0 )); then
    error "Self-test completed with ${FAIL_COUNT} failure(s)."
    exit 1
fi

success "All ${PASS_COUNT} self-test checks passed."
