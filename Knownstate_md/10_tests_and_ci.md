# Knownstate Agent Mirror — Tests and CI

- **Bundle:** `10_tests_and_ci.md`
- **Knownstate Version:** `0.9.0`
- **Included Files:** 5

## Table of Contents

- [.github/ISSUE_TEMPLATE/bug_report.md](#githubissue_templatebug_reportmd)
- [.github/ISSUE_TEMPLATE/feature_request.md](#githubissue_templatefeature_requestmd)
- [modules/selftest/selftest.sh](#modulesselftestselftestsh)
- [tests/test_engines.py](#teststest_enginespy)
- [tests/test_structure.sh](#teststest_structuresh)
---

## .github/ISSUE_TEMPLATE/bug_report.md

- **Path:** `.github/ISSUE_TEMPLATE/bug_report.md` | **Language:** markdown | **Lines:** 69

````markdown
---
name: Bug report
about: Report a reproducible problem with a Knownstate command
title: "[Bug] "
labels: bug
---

## Summary

<!-- One or two sentences: what you expected, and what happened instead. -->

## Environment

- Ubuntu or Debian version: <!-- e.g. Ubuntu 24.04 LTS (output of `lsb_release -ds`) -->
- Kernel version: <!-- output of `uname -r` -->
- Shell: <!-- output of `echo "$SHELL"` -->
- How Knownstate is installed: <!-- ./scripts/install.sh, direct checkout, or source archive -->

## Version

```text
$ knownstate --version
<!-- paste the output here -->
```

## Command run

```bash
<!-- paste the exact command, with all flags -->
```

## Output

```text
<!-- paste the terminal output, including the compact digest or the --full report -->
```

## Report or log (sanitized)

<!--
Create a support bundle, inspect it, and attach it here:

    knownstate bundle
    tar -xzf reports/knownstate_bundle_*.tar.gz -O MANIFEST.txt

The bundle is read-only and replaces usernames, home paths, hostnames,
non-loopback IP addresses, MAC addresses, and UUIDs with stable tokens. Read
MANIFEST.txt and every file before attaching the archive to a public issue.
You can also pass --output PATH to choose a different file name.

If you paste output by hand instead, paste the saved report from `reports/`
and the relevant lines from `logs/knownstate.log`, and remove or replace:
- usernames and home directory paths
- hostnames and IP addresses
- mount UUIDs and disk serial numbers
- file names you do not want public

Knownstate has no telemetry. Nothing is sent unless you paste it here.
-->

## Steps to reproduce

1.
2.
3.

## Additional context

<!-- Timer, notification, or headless/SSH session involved? Anything else that helps. -->
````

---

## .github/ISSUE_TEMPLATE/feature_request.md

- **Path:** `.github/ISSUE_TEMPLATE/feature_request.md` | **Language:** markdown | **Lines:** 48

````markdown
---
name: Feature request
about: Suggest an improvement for Knownstate
title: "[Feature] "
labels: enhancement
---

## Problem

<!-- What is hard, slow, or missing today? Name the command or report if it exists. -->

## Proposed change

<!--
Describe the smallest change that solves the problem. Keep the project
constraints in mind: Bash plus the Python 3 standard library only, no new
runtime dependencies, and read-only audits by default.
-->

## Area

<!-- Tick the parts this touches. -->

- [ ] CLI command or flag
- [ ] Report module (overview, health, boot, network, storage, hardware, security, packages, diagnostics, maintenance, investigate)
- [ ] Finding catalog entry (`KNOWNSTATE_*` ID)
- [ ] Scheduled report timer or desktop notification
- [ ] Report retention or configuration setting
- [ ] Backup or duplicate scan
- [ ] Documentation
- [ ] Other:

## Safety impact

<!--
Does the request change system state, need root, or write outside the checkout?
If yes, say which remediation tier (Level 1 safe automatic, Level 2 interactive
cleanup, Level 3 guided, Level 4 manual only) it should belong to.
Routine audits must stay read-only with no `sudo` prompt.
-->

## Alternatives considered

<!-- Any other approach, workaround, or tool you already tried. -->

## Additional context

<!-- Sample output, related finding IDs, or links. Remove personal data first. -->
````

---

## modules/selftest/selftest.sh

- **Path:** `modules/selftest/selftest.sh` | **Language:** bash | **Lines:** 4815
- **Summary:** Toolkit Self-Test & Integrity Verification — Verifies syntax, catalog integrity, and findings engine logic

```bash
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
```

---

## tests/test_engines.py

- **Path:** `tests/test_engines.py` | **Language:** python | **Lines:** 2288
- **Summary:** Fast Python Engine Unit Tests — Standard-library unittest coverage for lib/ engines. Runs in under two seconds and never writes live runtime state.

```python
#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Fast Python Engine Unit Tests
# File: tests/test_engines.py
# Version: 0.9.0
# Standard-library unittest coverage for lib/ engines.
# Runs in under two seconds and never writes live runtime state.
# ============================================================

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import shlex
import stat
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
LIB_DIR = ROOT / "lib"
if str(LIB_DIR) not in sys.path:
    sys.path.insert(0, str(LIB_DIR))

import baseline_engine  # noqa: E402
import bundle_engine  # noqa: E402
import drift_engine  # noqa: E402
import findings_engine  # noqa: E402
import notify_engine  # noqa: E402
import report_retention  # noqa: E402
import timer_engine  # noqa: E402

CATALOG = ROOT / "config" / "diagnostic_catalog.json"


def capture(function, *args, **kwargs):
    """Call function while capturing stdout and stderr."""
    stdout = io.StringIO()
    stderr = io.StringIO()
    with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
        result = function(*args, **kwargs)
    return result, stdout.getvalue(), stderr.getvalue()


class EngineTestCase(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory(prefix="knownstate_engines_")
        self.addCleanup(self._tmp.cleanup)
        self.tmp = Path(self._tmp.name)

        env = {
            "KNOWNSTATE_LOG_FILE": str(self.tmp / "knownstate.log"),
            "KNOWNSTATE_SNAPSHOT_DIR": str(self.tmp / "snapshots"),
            "KNOWNSTATE_NOTIFY_STATE_DIR": str(self.tmp / "notifications"),
            "KNOWNSTATE_REPORTS_DIR": str(self.tmp / "reports"),
            "KNOWNSTATE_SETTINGS_FILE": str(ROOT / "config" / "settings.conf"),
        }
        env_patch = mock.patch.dict(os.environ, env)
        env_patch.start()
        self.addCleanup(env_patch.stop)

    def write_findings(self, name, rows):
        path = self.tmp / name
        lines = []
        for severity, finding_id, module, message, context in rows:
            lines.append(
                "\t".join(
                    [
                        "2026-01-01 00:00:00",
                        module,
                        severity,
                        finding_id,
                        message,
                        "",
                        context,
                    ]
                )
            )
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        return path


class FindingsEngineTests(EngineTestCase):
    def write_catalog(
        self, name, findings, allowed=("UNIT", "SCOPE_FLAG"), schema="1.2"
    ):
        path = self.tmp / name
        payload = {
            "schema_version": schema,
            "placeholder_schema": {"allowed": list(allowed)},
            "findings": findings,
        }
        path.write_text(json.dumps(payload), encoding="utf-8")
        return path

    def minimal_finding(self, **overrides):
        entry = {
            "category": "test",
            "default_severity": "PASS",
            "title": "Test finding",
            "significance": "Used by the unit test suite.",
            "diagnostics": ["echo ok"],
        }
        entry.update(overrides)
        return entry

    def assert_catalog_error(
        self, name, findings, message, allowed=("UNIT", "SCOPE_FLAG"), schema="1.2"
    ):
        path = self.write_catalog(name, findings, allowed, schema)
        status, _stdout, stderr = capture(findings_engine.validate_catalog, path)
        self.assertEqual(status, 1)
        self.assertIn(message, stderr)

    def test_catalog_validation_valid_and_invalid(self):
        status, stdout, _stderr = capture(
            findings_engine.validate_catalog, CATALOG
        )
        self.assertEqual(status, 0)
        self.assertIn("Catalog valid:", stdout)

        valid = self.write_catalog(
            "valid.json", {"KNOWNSTATE_TEST_OK": self.minimal_finding()}
        )
        status, stdout, _stderr = capture(findings_engine.validate_catalog, valid)
        self.assertEqual(status, 0)
        self.assertIn("Catalog valid: 1 finding definitions verified.", stdout)

        self.assert_catalog_error(
            "bad-severity.json",
            {"KNOWNSTATE_TEST_OK": self.minimal_finding(default_severity="LOUD")},
            "invalid severity",
        )
        self.assert_catalog_error(
            "missing-keys.json",
            {
                "KNOWNSTATE_TEST_OK": {
                    "category": "test",
                    "default_severity": "PASS",
                    "title": "Test",
                }
            },
            "missing keys",
        )
        self.assert_catalog_error(
            "undeclared.json",
            {
                "KNOWNSTATE_TEST_OK": self.minimal_finding(
                    diagnostics=["echo {NOT_DECLARED}"]
                )
            },
            "Undeclared placeholders",
        )
        self.assert_catalog_error(
            "no-schema.json",
            {"KNOWNSTATE_TEST_OK": self.minimal_finding()},
            "placeholder_schema.allowed",
            allowed=(),
        )
        self.assert_catalog_error(
            "old-version.json",
            {"KNOWNSTATE_TEST_OK": self.minimal_finding()},
            "schema_version",
            schema="1.1",
        )

        malformed = self.tmp / "malformed.json"
        malformed.write_text("{ not json", encoding="utf-8")
        status, _stdout, stderr = capture(
            findings_engine.validate_catalog, malformed
        )
        self.assertEqual(status, 1)
        self.assertIn("Invalid JSON", stderr)

        status, _stdout, stderr = capture(
            findings_engine.validate_catalog, self.tmp / "missing.json"
        )
        self.assertEqual(status, 1)
        self.assertIn("Catalog not found", stderr)

    def playbook_finding(self, severity="WARN", **overrides):
        entry = self.minimal_finding(
            default_severity=severity,
            next_steps=[
                "Check the service with {UNIT}.",
                "Read the log in ${HOME} before changing anything.",
            ],
            remediation={
                "level": 2,
                "description": "Test action",
                "command": "echo {UNIT}",
                "requires_confirm": True,
                "dry_run": "echo {UNIT}",
                "verify": "echo ok",
                "what_it_does": "Runs a harmless test command.",
                "why_safe": "The test command only prints text.",
            },
        )
        entry.update(overrides)
        return entry

    def test_fix_playbook_catalog_validation(self):
        valid = self.write_catalog(
            "playbook-valid.json",
            {"KNOWNSTATE_TEST_WARN": self.playbook_finding()},
        )
        status, _stdout, stderr = capture(
            findings_engine.validate_catalog, valid
        )
        self.assertEqual(status, 0, stderr)

        info_only = self.write_catalog(
            "playbook-info.json",
            {
                "KNOWNSTATE_TEST_INFO": self.minimal_finding(
                    default_severity="INFO"
                )
            },
        )
        status, _stdout, stderr = capture(
            findings_engine.validate_catalog, info_only
        )
        self.assertEqual(status, 0, stderr)

        missing_steps = self.playbook_finding()
        missing_steps.pop("next_steps")
        self.assert_catalog_error(
            "playbook-missing-steps.json",
            {"KNOWNSTATE_TEST_WARN": missing_steps},
            "missing next_steps",
        )
        self.assert_catalog_error(
            "playbook-empty-steps.json",
            {"KNOWNSTATE_TEST_WARN": self.playbook_finding(next_steps=[])},
            "non-empty list",
        )
        self.assert_catalog_error(
            "playbook-short-steps.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Only one step."]
                )
            },
            "2-4 steps",
        )
        self.assert_catalog_error(
            "playbook-long-steps.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", "Step two.", "Step three.", "Step four.", "Step five."]
                )
            },
            "2-4 steps",
        )
        self.assert_catalog_error(
            "playbook-nonstring-step.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", 42]
                )
            },
            "must be a non-empty string",
        )
        self.assert_catalog_error(
            "playbook-blank-step.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", "   "]
                )
            },
            "must be a non-empty string",
        )
        self.assert_catalog_error(
            "playbook-multiline-step.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", "Line one\nLine two"]
                )
            },
            "single-line",
        )
        self.assert_catalog_error(
            "playbook-tab-step.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", "Col one\tCol two"]
                )
            },
            "single-line",
        )
        self.assert_catalog_error(
            "playbook-scalar-steps.json",
            {"KNOWNSTATE_TEST_WARN": self.playbook_finding(next_steps=7)},
            "next_steps must be a non-empty list",
        )
        scalar_remediation = self.playbook_finding()
        scalar_remediation["remediation"] = "not an object"
        self.assert_catalog_error(
            "playbook-scalar-remediation.json",
            {"KNOWNSTATE_TEST_WARN": scalar_remediation},
            "remediation must be an object",
        )
        self.assert_catalog_error(
            "playbook-scalar-finding.json",
            {"KNOWNSTATE_TEST_WARN": "not an object"},
            "must be a JSON object",
        )
        self.assert_catalog_error(
            "playbook-unknown-placeholder.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", "Inspect {MOUNT}."]
                )
            },
            "Undeclared placeholders",
        )

        for field_name in ("what_it_does", "why_safe"):
            entry = self.playbook_finding()
            del entry["remediation"][field_name]
            self.assert_catalog_error(
                f"playbook-missing-{field_name}.json",
                {"KNOWNSTATE_TEST_WARN": entry},
                f"remediation.{field_name} must be a non-empty string",
            )

        for field_name, value, message in (
            ("what_it_does", "   ", "remediation.what_it_does"),
            ("why_safe", 42, "remediation.why_safe"),
            ("why_safe", "Line one\nLine two", "remediation.why_safe"),
            ("what_it_does", "Touches {UNIT}", "must not use {KEY} placeholders"),
        ):
            entry = self.playbook_finding()
            entry["remediation"][field_name] = value
            self.assert_catalog_error(
                f"playbook-bad-{field_name}.json",
                {"KNOWNSTATE_TEST_WARN": entry},
                message,
            )

        catalog = json.loads(CATALOG.read_text(encoding="utf-8"))["findings"]
        backup_steps = " ".join(
            step
            for finding_id in (
                "KNOWNSTATE_SECURITY_BACKUP_STALE",
                "KNOWNSTATE_SECURITY_BACKUP_MISSING",
            )
            for step in catalog[finding_id]["next_steps"]
        )
        self.assertIn("knownstate backup create <backup-dir> home --yes", backup_steps)
        self.assertNotIn("<label>", backup_steps)
        log_steps = " ".join(
            catalog["KNOWNSTATE_OVERVIEW_MODULE_FAILED"]["next_steps"]
        )
        self.assertIn("knownstate log", log_steps)
        self.assertNotIn("$KNOWNSTATE_LOG_FILE", log_steps)
        for finding_id, entry in catalog.items():
            remediation = entry.get("remediation") or {}
            if remediation.get("level") != 3:
                continue
            why_safe = remediation.get("why_safe", "").lower()
            self.assertNotIn("asks before", why_safe, finding_id)
            self.assertNotIn("confirm", why_safe, finding_id)

    def test_fix_playbook_rendering_and_flat_metadata(self):
        status, output, _stderr = capture(
            findings_engine.resolve_info,
            ["KNOWNSTATE_SERVICE_FAILURE", "UNIT=demo.service"],
        )
        self.assertEqual(status, 0)
        fields = dict(
            line.split("\t", 1)
            for line in output.splitlines()
            if "\t" in line
        )
        self.assertEqual(fields["severity"], "WARN")
        self.assertEqual(fields["next_step_count"], "4")
        self.assertIn("next_step_1", fields)
        self.assertIn("demo.service", fields["next_step_1"])
        self.assertNotIn("{UNIT}", fields["next_step_1"])
        self.assertNotIn("\n", fields["what_it_does"])
        self.assertNotIn("\n", fields["why_safe"])
        self.assertTrue(fields["what_it_does"])
        self.assertTrue(fields["why_safe"])

        status, output, _stderr = capture(
            findings_engine.resolve_info, ["KNOWNSTATE_CRASH_DUMPS_FOUND"]
        )
        self.assertEqual(status, 0)
        no_fix = dict(
            line.split("\t", 1)
            for line in output.splitlines()
            if "\t" in line
        )
        self.assertEqual(no_fix["level"], "")
        self.assertGreater(int(no_fix["next_step_count"]), 0)
        self.assertIn("next_step_1", no_fix)

        status, output, _stderr = capture(
            findings_engine.resolve_info,
            ["KNOWNSTATE_DISK_MOUNT_WARN", "MOUNT=/home"],
        )
        self.assertEqual(status, 0)
        mount_fields = dict(
            line.split("\t", 1)
            for line in output.splitlines()
            if "\t" in line
        )
        self.assertIn("/home", mount_fields["title"])
        self.assertNotIn("{MOUNT}", mount_fields["title"])
        self.assertIn("/home", mount_fields["next_step_1"])
        self.assertNotIn("{MOUNT}", mount_fields["next_step_1"])

        status, output, _stderr = capture(
            findings_engine.get_remediation, ["KNOWNSTATE_APT_CACHE_LARGE"]
        )
        self.assertEqual(status, 0)
        remediation_fields = dict(
            line.split("\t", 1)
            for line in output.splitlines()
            if "\t" in line
        )
        self.assertIn("what_it_does", remediation_fields)
        self.assertIn("why_safe", remediation_fields)
        self.assertIn("next_step_count", remediation_fields)
        self.assertIn("next_step_1", remediation_fields)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_APT_CACHE_LARGE"]
        )
        self.assertEqual(status, 0)
        self.assertIn("How to Fix / Next Steps:", output)
        self.assertIn("What it does :", output)
        self.assertIn("Why it's safe:", output)
        self.assertNotIn("Tip: pass context", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_SERVICE_FAILURE"]
        )
        self.assertEqual(status, 0)
        self.assertIn("Tip: pass context like UNIT=apport.service or MOUNT=/home", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate,
            ["KNOWNSTATE_DISK_MOUNT_WARN", "MOUNT=/home"],
        )
        self.assertEqual(status, 0)
        self.assertIn("Filesystem /home usage exceeds warning threshold", output)
        self.assertIn("df -hT /home", output)
        self.assertNotIn("{MOUNT}", output)
        self.assertNotIn("Tip: pass context", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_DISK_MOUNT_WARN"]
        )
        self.assertEqual(status, 0)
        self.assertIn("{MOUNT}", output)
        self.assertIn("Tip: pass context", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_RO_MOUNT_DETECTED"]
        )
        self.assertEqual(status, 0)
        self.assertIn("What to do   :", output)
        self.assertIn("Why to be careful:", output)
        self.assertNotIn("Command  :", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_FIRMWARE_BIOS"]
        )
        self.assertEqual(status, 0)
        self.assertIn("What You Can Do (Optional):", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_FIRMWARE_UEFI"]
        )
        self.assertEqual(status, 0)
        self.assertNotIn("How to Fix / Next Steps:", output)
        self.assertNotIn("What You Can Do (Optional):", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_CRASH_DUMPS_FOUND"]
        )
        self.assertEqual(status, 0)
        self.assertIn("How to Fix / Next Steps:", output)
        self.assertNotIn("Guided Remediation", output)

    def test_severity_ranking(self):
        expected = {
            "CRITICAL": 4,
            "WARN": 3,
            "NOTICE": 2,
            "INFO": 1,
            "PASS": 0,
        }
        for severity, rank in expected.items():
            finding = findings_engine.Finding(
                "2026-01-01 00:00:00",
                "health",
                severity,
                "KNOWNSTATE_TEST_OK",
                "message",
            )
            self.assertEqual(finding.rank, rank, severity)

        unknown = findings_engine.Finding(
            "2026-01-01 00:00:00",
            "health",
            "OTHER",
            "KNOWNSTATE_TEST_OK",
            "message",
        )
        self.assertEqual(unknown.rank, 1)

        self.assertTrue(
            findings_engine.determine_overall_status(
                {"CRITICAL": 1, "WARN": 2, "NOTICE": 3}
            ).startswith("CRITICAL")
        )
        self.assertTrue(
            findings_engine.determine_overall_status(
                {"CRITICAL": 0, "WARN": 1, "NOTICE": 3}
            ).startswith("REVIEW")
        )
        self.assertTrue(
            findings_engine.determine_overall_status(
                {"CRITICAL": 0, "WARN": 0, "NOTICE": 1}
            ).startswith("HEALTHY (Notices")
        )
        self.assertEqual(
            findings_engine.determine_overall_status(
                {"CRITICAL": 0, "WARN": 0, "NOTICE": 0}
            ),
            "HEALTHY",
        )

    def test_placeholder_substitution_unit_and_scope(self):
        self.assertEqual(
            findings_engine.extract_placeholders("echo ${HOME} {UNIT}"), ["UNIT"]
        )
        system = findings_engine.substitute_placeholders(
            "systemctl {SCOPE_FLAG} status {UNIT} --no-pager -l",
            {"UNIT": "demo.service"},
        )
        self.assertEqual(system, "systemctl status demo.service --no-pager -l")

        user = findings_engine.substitute_placeholders(
            "journalctl {SCOPE_FLAG} -u {UNIT} -n 50 --no-pager",
            {"UNIT": "demo.service", "SCOPE_FLAG": "--user"},
        )
        self.assertEqual(
            user, "journalctl --user -u demo.service -n 50 --no-pager"
        )

        # A UNIT-only fallback leaves SCOPE_FLAG empty; double spaces collapse.
        trailing = findings_engine.substitute_placeholders(
            "journalctl -u {UNIT} {SCOPE_FLAG}", {"UNIT": "demo.service"}
        )
        self.assertEqual(trailing, "journalctl -u demo.service")
        self.assertNotIn("  ", trailing)

    def test_render_digest_compact_and_quiet(self):
        findings_path = self.write_findings(
            "digest.tsv",
            [
                (
                    "PASS",
                    "KNOWNSTATE_DISK_SPACE_OK",
                    "health",
                    "Root disk usage is healthy",
                    "",
                ),
                (
                    "NOTICE",
                    "KNOWNSTATE_APT_CACHE_LARGE",
                    "health",
                    "APT cache is large",
                    "",
                ),
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                ),
            ],
        )

        compact = findings_engine.render_digest(
            "compact",
            findings_path,
            CATALOG,
            "/tmp/report.txt",
            "KNOWNSTATE HEALTH",
            "knownstate health --full",
        )
        self.assertIn("Overall Status : REVIEW (Warnings Detected)", compact)
        self.assertIn("Summary Counts : 1 Passed | 0 Info | 1 Notice", compact)
        self.assertIn("1 Warnings | 0 Critical | 2 Actionable", compact)
        self.assertIn("Report         : /tmp/report.txt", compact)
        self.assertIn("CONCERNS (2)", compact)
        self.assertIn(
            "[WARN] KNOWNSTATE_SERVICE_FAILURE (health) Unit failed", compact
        )
        self.assertIn(
            "\u2192 [Level 3 \u2014 review & manual confirm] "
            "systemctl restart demo.service",
            compact,
        )
        self.assertIn(
            "\u2192 knownstate investigate KNOWNSTATE_SERVICE_FAILURE "
            "UNIT=demo.service",
            compact,
        )
        self.assertIn("Full detail: knownstate health --full", compact)

        quiet = findings_engine.render_digest(
            "quiet",
            findings_path,
            CATALOG,
            "/tmp/report.txt",
            "KNOWNSTATE HEALTH",
        )
        lines = quiet.splitlines()
        self.assertEqual(len(lines), 2)
        self.assertEqual(
            lines[0],
            "KNOWNSTATE HEALTH: REVIEW \u00b7 1 warnings, 0 critical, 2 actionable",
        )
        self.assertEqual(lines[1], "Report: /tmp/report.txt")

    def test_render_investigate_plain_english_and_placeholders(self):
        status, system, _stderr = capture(
            findings_engine.render_investigate,
            ["KNOWNSTATE_SERVICE_FAILURE", "UNIT=demo.service"],
        )
        self.assertEqual(status, 0)
        self.assertIn("Significance :", system)
        self.assertIn("In Plain English :", system)
        self.assertLess(
            system.index("Significance :"), system.index("In Plain English :")
        )
        self.assertIn("demo.service", system.split("In Plain English :", 1)[1])
        self.assertIn("systemctl status demo.service --no-pager -l", system)
        self.assertIn("journalctl -u demo.service -n 50 --no-pager", system)
        self.assertNotIn("journalctl -u --user", system)
        self.assertNotIn("{UNIT}", system)
        self.assertNotIn("{SCOPE_FLAG}", system)

        status, user, _stderr = capture(
            findings_engine.render_investigate,
            [
                "KNOWNSTATE_SERVICE_FAILURE",
                "UNIT=demo.service",
                "SCOPE_FLAG=--user",
            ],
        )
        self.assertEqual(status, 0)
        self.assertIn("systemctl --user status demo.service --no-pager -l", user)
        self.assertIn(
            "journalctl --user -u demo.service -n 50 --no-pager", user
        )
        self.assertNotIn("journalctl -u --user", user)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_NOT_A_REAL_ID"]
        )
        self.assertEqual(status, 1)
        self.assertIn("Unknown Finding ID", output)

        status, _output, stderr = capture(
            findings_engine.render_investigate, []
        )
        self.assertEqual(status, 2)
        self.assertIn("Usage:", stderr)

    def test_render_json_schema(self):
        findings_path = self.write_findings(
            "json.tsv",
            [
                (
                    "PASS",
                    "KNOWNSTATE_DISK_SPACE_OK",
                    "health",
                    "Disk looks fine",
                    "",
                ),
                (
                    "NOTICE",
                    "KNOWNSTATE_APT_CACHE_LARGE",
                    "health",
                    "Cache is large",
                    "",
                ),
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                ),
            ],
        )

        document = json.loads(
            findings_engine.render_json(
                findings_path,
                CATALOG,
                "/tmp/report.txt",
                "knownstate health",
                multi_module=True,
            )
        )

        self.assertEqual(document["schema_version"], "1.0")
        self.assertEqual(
            set(document),
            {
                "schema_version",
                "tool",
                "version",
                "command",
                "overall_status",
                "counts",
                "report_path",
                "modules",
                "findings",
            },
        )
        self.assertEqual(document["tool"], "knownstate")
        self.assertEqual(document["version"], findings_engine.TOOL_VERSION)
        self.assertEqual(document["command"], "knownstate health")
        self.assertEqual(
            document["overall_status"], "REVIEW (Warnings Detected)"
        )
        self.assertEqual(document["report_path"], "/tmp/report.txt")
        self.assertEqual(
            document["counts"],
            {
                "passed": 1,
                "info": 0,
                "notice": 1,
                "warn": 1,
                "critical": 0,
                "actionable": 2,
            },
        )
        self.assertEqual(
            document["modules"],
            [
                {
                    "module": "health",
                    "passed": 1,
                    "info": 0,
                    "notice": 1,
                    "warn": 1,
                    "critical": 0,
                    "actionable": 2,
                }
            ],
        )

        ranks = [
            findings_engine.SEVERITY_ORDER[item["severity"]]
            for item in document["findings"]
        ]
        self.assertEqual(ranks, sorted(ranks, reverse=True))
        self.assertEqual(
            [item["id"] for item in document["findings"]],
            [
                "KNOWNSTATE_SERVICE_FAILURE",
                "KNOWNSTATE_APT_CACHE_LARGE",
                "KNOWNSTATE_DISK_SPACE_OK",
            ],
        )

        warn = document["findings"][0]
        self.assertEqual(
            set(warn),
            {
                "timestamp",
                "module",
                "severity",
                "id",
                "title",
                "category",
                "message",
                "evidence",
                "context",
                "actionable",
                "remediation_level",
                "remediation_command",
                "investigate_command",
            },
        )
        self.assertEqual(warn["severity"], "WARN")
        self.assertEqual(warn["module"], "health")
        self.assertEqual(warn["context"], {"UNIT": "demo.service"})
        self.assertTrue(warn["actionable"])
        self.assertEqual(warn["remediation_level"], 3)
        self.assertEqual(
            warn["remediation_command"], "systemctl restart demo.service"
        )
        self.assertEqual(
            warn["investigate_command"],
            "knownstate investigate KNOWNSTATE_SERVICE_FAILURE "
            "UNIT=demo.service",
        )
        self.assertTrue(warn["title"])
        self.assertTrue(warn["category"])

        single = json.loads(
            findings_engine.render_json(
                findings_path,
                CATALOG,
                "/tmp/report.txt",
                "knownstate health",
            )
        )
        self.assertEqual(single["modules"], [])


    def test_context_preserving_investigate_commands(self):
        findings_path = self.write_findings(
            "context.tsv",
            [
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "User unit failed",
                    "UNIT=foo.service;SCOPE_FLAG=--user",
                )
            ],
        )

        document = json.loads(
            findings_engine.render_json(
                findings_path,
                CATALOG,
                "/tmp/report.txt",
                "knownstate health",
            )
        )
        expected = (
            "knownstate investigate KNOWNSTATE_SERVICE_FAILURE "
            "UNIT=foo.service SCOPE_FLAG=--user"
        )
        self.assertEqual(document["findings"][0]["investigate_command"], expected)

        digest = findings_engine.render_digest(
            "compact",
            findings_path,
            CATALOG,
            "/tmp/report.txt",
            "KNOWNSTATE HEALTH",
        )
        self.assertIn(f"\u2192 {expected}", digest)
        self.assertNotIn("{UNIT}", digest)
        self.assertNotIn("{SCOPE_FLAG}", digest)

        # Values with spaces stay a single shell-quoted argument.
        quoted = findings_engine.Finding(
            "2026-01-01 00:00:00",
            "health",
            "WARN",
            "KNOWNSTATE_SERVICE_FAILURE",
            "Unit failed",
            context={"UNIT": "my unit.service", "SCOPE_FLAG": "--user"},
        )
        command = findings_engine.investigate_command(quoted)
        self.assertEqual(
            shlex.split(command),
            [
                "knownstate",
                "investigate",
                "KNOWNSTATE_SERVICE_FAILURE",
                "UNIT=my unit.service",
                "SCOPE_FLAG=--user",
            ],
        )

    def test_digest_tier_labels_and_manual_level4(self):
        findings_path = self.write_findings(
            "tiers.tsv",
            [
                (
                    "NOTICE",
                    "KNOWNSTATE_EXPIRED_REPORTS",
                    "maintenance",
                    "Old reports",
                    "",
                ),
                (
                    "NOTICE",
                    "KNOWNSTATE_APT_CACHE_LARGE",
                    "maintenance",
                    "Cache is large",
                    "",
                ),
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=foo.service;SCOPE_FLAG=--user",
                ),
                (
                    "CRITICAL",
                    "KNOWNSTATE_RO_MOUNT_DETECTED",
                    "storage",
                    "Read-only mount",
                    "",
                ),
            ],
        )

        digest = findings_engine.render_digest(
            "compact",
            findings_path,
            CATALOG,
            "/tmp/report.txt",
            "KNOWNSTATE TEST",
        )
        self.assertIn(
            "\u2192 [Level 1] knownstate maintenance clean-reports", digest
        )
        self.assertIn(
            "\u2192 [Level 2 \u2014 preview & confirm] "
            "knownstate maintenance clean-cache",
            digest,
        )
        self.assertIn(
            "\u2192 [Level 3 \u2014 review & manual confirm] "
            "systemctl --user restart foo.service",
            digest,
        )
        self.assertIn(
            "\u2192 knownstate investigate KNOWNSTATE_SERVICE_FAILURE "
            "UNIT=foo.service SCOPE_FLAG=--user",
            digest,
        )
        self.assertIn("[Level 4 \u2014 manual guidance only]", digest)
        self.assertIn(
            "\u2192 knownstate investigate KNOWNSTATE_RO_MOUNT_DETECTED", digest
        )

    def test_resolve_info_and_list(self):
        status, output, _stderr = capture(
            findings_engine.resolve_info,
            ["KNOWNSTATE_SERVICE_FAILURE", "UNIT=foo.service", "SCOPE_FLAG=--user"],
        )
        self.assertEqual(status, 0)
        fields = dict(
            line.split("\t", 1)
            for line in output.splitlines()
            if "\t" in line
        )
        self.assertEqual(fields["finding_id"], "KNOWNSTATE_SERVICE_FAILURE")
        self.assertEqual(fields["level"], "3")
        self.assertIn("foo.service", fields["plain_english"])
        self.assertEqual(
            fields["command"], "systemctl --user restart foo.service"
        )
        self.assertEqual(
            fields["dry_run"],
            "systemctl --user status foo.service --no-pager -l",
        )
        self.assertEqual(
            fields["verify"], "systemctl --user is-active foo.service"
        )

        status, _output, stderr = capture(
            findings_engine.resolve_info, ["KNOWNSTATE_NOT_A_REAL_ID"]
        )
        self.assertEqual(status, 1)
        self.assertIn("Unknown Finding ID", stderr)
        status, _output, stderr = capture(findings_engine.resolve_info, [])
        self.assertEqual(status, 2)
        self.assertIn("Usage:", stderr)

        report = self.tmp / "overview_20260101_000000.txt"
        report.write_text(
            "\n".join(
                [
                    "PRIORITY FINDINGS",
                    "  - [WARN] KNOWNSTATE_SERVICE_FAILURE [ACTIONABLE] (health) Unit failed",
                    "  - [NOTICE] KNOWNSTATE_APT_CACHE_LARGE [ACTIONABLE] (maintenance) Cache is large",
                    "  - [CRITICAL] KNOWNSTATE_RO_MOUNT_DETECTED (storage) Read-only mount",
                    "  - [NOTICE] KNOWNSTATE_REBOOT_REQUIRED (health) Reboot required",
                    "[WARN] KNOWNSTATE_SERVICE_FAILURE [ACTIONABLE] (health)",
                    "  Resolve      : knownstate resolve KNOWNSTATE_SERVICE_FAILURE UNIT=foo.service SCOPE_FLAG=--user",
                    "",
                ]
            ),
            encoding="utf-8",
        )
        status, listing, _stderr = capture(
            findings_engine.resolve_list, [str(report), "--catalog", str(CATALOG)]
        )
        self.assertEqual(status, 0)
        self.assertIn(
            "[CRITICAL] [Level 4 \u2014 manual guidance only] "
            "KNOWNSTATE_RO_MOUNT_DETECTED",
            listing,
        )
        self.assertIn(
            "[WARN] [Level 3 \u2014 review & manual confirm] "
            "KNOWNSTATE_SERVICE_FAILURE",
            listing,
        )
        self.assertIn(
            "    knownstate resolve KNOWNSTATE_SERVICE_FAILURE "
            "UNIT=foo.service SCOPE_FLAG=--user",
            listing,
        )
        self.assertIn(
            "[NOTICE] [Level 2 \u2014 preview & confirm] "
            "KNOWNSTATE_APT_CACHE_LARGE",
            listing,
        )
        self.assertIn(
            "[NOTICE] [Manual review] KNOWNSTATE_REBOOT_REQUIRED", listing
        )
        self.assertLess(
            listing.index("KNOWNSTATE_RO_MOUNT_DETECTED"),
            listing.index("KNOWNSTATE_SERVICE_FAILURE"),
        )
        self.assertLess(
            listing.index("KNOWNSTATE_SERVICE_FAILURE"),
            listing.index("KNOWNSTATE_APT_CACHE_LARGE"),
        )
        status, _output, stderr = capture(
            findings_engine.resolve_list, [str(self.tmp / "missing.txt")]
        )
        self.assertEqual(status, 1)
        self.assertIn("Overview report not found", stderr)


class ReportRetentionTests(EngineTestCase):
    def write_report(self, directory, name, mtime=None):
        path = Path(directory) / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("report\n", encoding="utf-8")
        if mtime is not None:
            os.utime(path, (mtime, mtime))
        return path

    def today_start(self):
        now = time.localtime()
        return time.mktime(
            (now.tm_year, now.tm_mon, now.tm_mday, 0, 0, 0, 0, 0, -1)
        )

    def test_age_cutoff_and_zero_day(self):
        reports = self.tmp / "age-reports"
        midnight = self.today_start()
        old = self.write_report(
            reports, "health_20251101_000000.txt", midnight - (40 * 86400)
        )
        self.write_report(reports, "health_20260101_000000.txt", midnight - 3600)
        self.write_report(reports, "health_20260102_000000.txt", midnight + 60)

        eligible = report_retention.collect_eligible(
            reports, ("health",), 30, {}, {}
        )
        self.assertEqual(eligible, [old])

        # REPORT_RETENTION_DAYS=0 comes from settings and keeps today's report.
        zero_dir = self.tmp / "zero-reports"
        zero_old = self.write_report(
            zero_dir, "health_20251101_000000.txt", midnight - 86400
        )
        zero_today = self.write_report(
            zero_dir, "health_20260102_000000.txt", midnight + 60
        )
        settings = self.tmp / "zero-settings.conf"
        settings.write_text("REPORT_RETENTION_DAYS=0\n", encoding="utf-8")
        values, warnings = report_retention.load_settings(settings)
        self.assertEqual(values, {"REPORT_RETENTION_DAYS": 0})
        self.assertEqual(warnings, [])
        removed, failed = report_retention.prune_type(
            zero_dir, "health", settings_path=settings, quiet=True
        )
        self.assertEqual((removed, failed), (1, 0))
        self.assertFalse(zero_old.exists())
        self.assertTrue(zero_today.exists())

    def test_per_type_count_cap_and_zero_disables(self):
        reports = self.tmp / "count-reports"
        for index in range(5):
            self.write_report(
                reports, f"health_2026010{index + 1}_000000.txt"
            )
        for index in range(3):
            self.write_report(reports, f"boot_2026010{index + 1}_000000.txt")

        settings = self.tmp / "count-settings.conf"
        settings.write_text(
            "MAX_REPORTS_HEALTH=2\nREPORT_RETENTION_DAYS=30\n",
            encoding="utf-8",
        )
        values, warnings = report_retention.load_settings(settings)
        self.assertEqual(warnings, [])
        self.assertEqual(values["MAX_REPORTS_HEALTH"], 2)

        eligible = report_retention.collect_eligible(
            reports, ("health", "boot"), 30, {}, values
        )
        self.assertEqual(
            [path.name for path in eligible],
            [
                "health_20260101_000000.txt",
                "health_20260102_000000.txt",
                "health_20260103_000000.txt",
            ],
        )

        values["MAX_REPORTS_HEALTH"] = 0
        disabled = report_retention.collect_eligible(
            reports, ("health", "boot"), 30, {}, values
        )
        self.assertEqual(disabled, [])

        # A per-type override passed to the engine wins over settings.
        override = report_retention.collect_eligible(
            reports, ("health",), 30, {"health": 1}, values
        )
        self.assertEqual(len(override), 4)

    def test_paired_txt_csv_stem_deletion(self):
        reports = self.tmp / "paired-reports"
        old_txt = self.write_report(reports, "health_20260101_000000.txt")
        old_csv = self.write_report(reports, "health_20260101_000000.csv")
        new_txt = self.write_report(reports, "health_20260102_000000.txt")
        new_csv = self.write_report(reports, "health_20260102_000000.csv")
        other = self.write_report(reports, "overview_notes.txt")

        eligible = report_retention.collect_eligible(
            reports, ("health",), 30, {"health": 1}, {}
        )
        self.assertEqual(
            eligible,
            sorted([old_txt, old_csv], key=lambda path: path.name),
        )
        removed, failed = report_retention.remove_files(eligible, quiet=True)
        self.assertEqual((removed, failed), (2, 0))
        self.assertFalse(old_txt.exists())
        self.assertFalse(old_csv.exists())
        self.assertTrue(new_txt.exists())
        self.assertTrue(new_csv.exists())
        self.assertTrue(other.exists())

        # Age eligibility requires every file in the paired stem to be old.
        midnight = self.today_start()
        age_dir = self.tmp / "paired-age"
        old_part = self.write_report(
            age_dir, "health_20251101_000000.txt", midnight - (40 * 86400)
        )
        fresh_part = self.write_report(
            age_dir, "health_20251101_000000.csv", midnight + 60
        )
        self.assertEqual(
            report_retention.collect_eligible(age_dir, ("health",), 30, {}, {}),
            [],
        )
        os.utime(fresh_part, (midnight - (40 * 86400), midnight - (40 * 86400)))
        both_old = report_retention.collect_eligible(
            age_dir, ("health",), 30, {}, {}
        )
        self.assertEqual(
            both_old, sorted([old_part, fresh_part], key=lambda path: path.name)
        )

    def test_inline_comment_stripping(self):
        cases = {
            "10 # keep ten": "10",
            '"10" # keep ten': '"10"',
            "'10' # keep ten": "'10'",
            "'10 # keep' # drop": "'10 # keep'",
            '"10 # keep" # drop': '"10 # keep"',
            "  # full comment": "",
            "10": "10",
        }
        for raw, expected in cases.items():
            self.assertEqual(
                report_retention.strip_inline_comment(raw), expected, raw
            )

        settings = self.tmp / "comment-settings.conf"
        settings.write_text(
            "\n".join(
                [
                    "# leading comment",
                    "MAX_REPORTS_HEALTH=10 # keep ten",
                    'REPORT_RETENTION_DAYS="7" # one week',
                    "MAX_REPORTS_BOOT=3 # three boots",
                    "MAX_REPORTS_NETWORK=not-a-number # invalid",
                    "",
                ]
            ),
            encoding="utf-8",
        )
        values, warnings = report_retention.load_settings(settings)
        self.assertEqual(
            values,
            {
                "MAX_REPORTS_HEALTH": 10,
                "REPORT_RETENTION_DAYS": 7,
                "MAX_REPORTS_BOOT": 3,
            },
        )
        self.assertEqual(len(warnings), 1)
        self.assertIn("MAX_REPORTS_NETWORK", warnings[0])

    def test_local_conf_overrides_settings(self):
        config_dir = self.tmp / "retention-config"
        config_dir.mkdir()
        settings = config_dir / "settings.conf"
        settings.write_text(
            "MAX_REPORTS_HEALTH=10\nREPORT_RETENTION_DAYS=30\n",
            encoding="utf-8",
        )
        local = config_dir / "local.conf"
        local.write_text(
            "MAX_REPORTS_HEALTH=2 # host preference\nREPORT_RETENTION_DAYS=0\n",
            encoding="utf-8",
        )
        values, warnings = report_retention.load_settings(settings)
        self.assertEqual(warnings, [])
        self.assertEqual(
            values, {"MAX_REPORTS_HEALTH": 2, "REPORT_RETENTION_DAYS": 0}
        )


class NotifyEngineTests(EngineTestCase):
    def test_first_run_baseline_and_recurring_suppression(self):
        findings = self.write_findings(
            "notify.tsv",
            [
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                )
            ],
        )
        state_dir = self.tmp / "notify-state"

        status, first, _stderr = capture(
            notify_engine.notify_report,
            "health",
            findings,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=state_dir,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn("TITLE=Knownstate Health \u2014 REVIEW", first)
        self.assertIn("URGENCY=normal", first)
        self.assertIn("First report \u2014 baseline established.", first)
        self.assertIn("New concerns (1):", first)
        self.assertIn("[WARN] (health) Unit failed", first)
        self.assertIn("Report: /tmp/health_report.txt", first)

        state_file = state_dir / "health.json"
        self.assertTrue(state_file.is_file())
        state = json.loads(state_file.read_text(encoding="utf-8"))
        self.assertEqual(len(state["signatures"]), 1)

        status, second, _stderr = capture(
            notify_engine.notify_report,
            "health",
            findings,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=state_dir,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn("No new concerns.", second)
        self.assertNotIn("New concerns (", second)
        self.assertNotIn("First report", second)
        self.assertIn("URGENCY=normal", second)

    def test_new_finding_reporting_and_urgency(self):
        self.assertEqual(
            notify_engine.notification_urgency({"CRITICAL": 1, "WARN": 4}),
            "critical",
        )
        self.assertEqual(
            notify_engine.notification_urgency({"CRITICAL": 0, "WARN": 1}),
            "normal",
        )
        self.assertEqual(
            notify_engine.notification_urgency(
                {"CRITICAL": 0, "WARN": 0, "NOTICE": 2}
            ),
            "low",
        )
        self.assertEqual(notify_engine.notification_urgency({}), "low")

        state_dir = self.tmp / "notify-new"
        baseline = self.write_findings(
            "baseline.tsv",
            [
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                )
            ],
        )
        status, first, _stderr = capture(
            notify_engine.notify_report,
            "health",
            baseline,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=state_dir,
            deliver=False,
        )
        self.assertEqual(status, 0)
        self.assertEqual(first, "")
        self.assertTrue((state_dir / "health.json").is_file())

        with_new = self.write_findings(
            "with-new.tsv",
            [
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                ),
                (
                    "CRITICAL",
                    "KNOWNSTATE_DISK_SPACE_CRITICAL",
                    "health",
                    "Root disk is full",
                    "use=98%",
                ),
            ],
        )
        status, second, _stderr = capture(
            notify_engine.notify_report,
            "health",
            with_new,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=state_dir,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn("URGENCY=critical", second)
        self.assertIn("TITLE=Knownstate Health \u2014 CRITICAL", second)
        self.assertIn("New concerns (1):", second)
        self.assertIn(
            "[CRITICAL] (health) Root disk is full", second
        )
        self.assertNotIn("[WARN] (health) Unit failed", second)

        # An empty baseline followed by a WARN-only report maps to normal.
        warn_state = self.tmp / "notify-warn"
        empty = self.write_findings("empty.tsv", [])
        capture(
            notify_engine.notify_report,
            "health",
            empty,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=warn_state,
            deliver=False,
        )
        warn_findings = self.write_findings(
            "warn-only.tsv",
            [
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                )
            ],
        )
        status, warn_output, _stderr = capture(
            notify_engine.notify_report,
            "health",
            warn_findings,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=warn_state,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn("URGENCY=normal", warn_output)
        self.assertIn("New concerns (1):", warn_output)

    def test_duplicate_payload_summary(self):
        state_dir = self.tmp / "notify-duplicates"
        groups = [
            {"sha256": "a" * 64, "size": 1024},
            {"sha256": "b" * 64, "size": 2048},
        ]
        status, first, _stderr = capture(
            notify_engine.notify_duplicates,
            groups,
            "/tmp/duplicates.csv",
            total_files=4,
            recoverable_bytes=3072,
            state_dir=state_dir,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn(
            "TITLE=Knownstate Duplicate Scan \u2014 REVIEW", first
        )
        self.assertIn("URGENCY=normal", first)
        self.assertIn(
            "Groups 2 \u00b7 Files 4 \u00b7 Recoverable 3.00 KiB", first
        )
        self.assertIn("First report \u2014 baseline established.", first)
        self.assertIn("New duplicate groups: 2", first)
        self.assertIn("Report: /tmp/duplicates.csv", first)

        state_file = state_dir / "duplicates.json"
        state = json.loads(state_file.read_text(encoding="utf-8"))
        self.assertEqual(len(state["signatures"]), 2)

        status, second, _stderr = capture(
            notify_engine.notify_duplicates,
            groups,
            "/tmp/duplicates.csv",
            total_files=4,
            recoverable_bytes=3072,
            state_dir=state_dir,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn("No new duplicate groups.", second)
        self.assertNotIn("First report", second)
        self.assertIn("URGENCY=low", second)


class TimerEngineTests(EngineTestCase):
    def test_interval_mapping_and_invalid_rejection(self):
        with mock.patch.object(timer_engine.shutil, "which", return_value=None):
            expected = {
                "hourly": "*-*-* *:00:00",
                "daily": "*-*-* 06:00:00",
                "weekly": "Mon *-*-* 06:00:00",
                "monthly": "*-*-01 06:00:00",
                "OnCalendar=daily": "*-*-* 06:00:00",
                "OnCalendar=*-*-* 03:30:00": "*-*-* 03:30:00",
                "Mon *-*-* 04:15:00": "Mon *-*-* 04:15:00",
            }
            for raw, mapped in expected.items():
                self.assertEqual(
                    timer_engine.normalize_interval(raw), mapped, raw
                )

            for raw in ("", "   ", "every-week", "OnCalendar=", "daily\nweekly"):
                with self.assertRaises(timer_engine.IntervalError, msg=raw):
                    timer_engine.normalize_interval(raw)

            self.assertEqual(timer_engine.validate_report("health"), "health")
            with self.assertRaises(timer_engine.IntervalError):
                timer_engine.validate_report("not-a-report")

            with mock.patch.object(
                sys,
                "argv",
                ["timer_engine.py", "to-oncalendar", "every-week"],
            ):
                status, _stdout, stderr = capture(timer_engine.main)
        self.assertEqual(status, 2)
        self.assertIn("ERROR:", stderr)

    def test_unit_rendering_home_and_relocated_root(self):
        home = "/home/tester"
        service = timer_engine.render_service(
            "health", f"{home}/Knownstate", home
        )
        self.assertIn(
            'ExecStart="%h/Knownstate/knownstate" health --quiet', service
        )
        self.assertNotIn(home, service)
        self.assertIn("Description=Knownstate scheduled health report", service)
        self.assertIn("Type=oneshot", service)

        relocated = timer_engine.render_service(
            "overview", "/opt/KustomKnownstate", home
        )
        self.assertIn(
            'ExecStart="/opt/KustomKnownstate/knownstate" overview --quiet',
            relocated,
        )
        self.assertNotIn("%h", relocated)

        maintenance = timer_engine.render_service(
            "maintenance", f"{home}/Knownstate", home
        )
        self.assertIn("maintenance audit --quiet", maintenance)

        timer = timer_engine.render_timer(
            "health", timer_engine.normalize_interval("daily")
        )
        self.assertIn("OnCalendar=*-*-* 06:00:00", timer)
        self.assertIn("Persistent=true", timer)
        self.assertIn("Unit=knownstate-report-health.service", timer)
        self.assertIn("WantedBy=timers.target", timer)

    def test_set_notify_updates_local_conf_atomically(self):
        config_dir = self.tmp / "timer-config"
        config_dir.mkdir()
        settings = config_dir / "settings.conf"
        original_settings = (
            "TIMER_NOTIFY_ENABLED=false\nREPORT_RETENTION_DAYS=30\n"
        )
        settings.write_text(original_settings, encoding="utf-8")

        status, stdout, stderr = capture(
            timer_engine.set_notify, str(settings), "on"
        )
        self.assertEqual(status, 0, stderr)
        self.assertEqual(stdout, "true\n")
        self.assertEqual(settings.read_text(encoding="utf-8"), original_settings)

        local = config_dir / "local.conf"
        self.assertTrue(local.is_file())
        local_text = local.read_text(encoding="utf-8")
        self.assertIn("# Local host overrides", local_text)
        self.assertIn("TIMER_NOTIFY_ENABLED=true\n", local_text)
        self.assertEqual(
            sorted(path.name for path in config_dir.iterdir()),
            ["local.conf", "settings.conf"],
        )

        status, stdout, _stderr = capture(
            timer_engine.set_notify, str(settings), "off"
        )
        self.assertEqual(status, 0)
        self.assertEqual(stdout, "false\n")
        local_text = local.read_text(encoding="utf-8")
        self.assertEqual(local_text.count("TIMER_NOTIFY_ENABLED="), 1)
        self.assertIn("TIMER_NOTIFY_ENABLED=false\n", local_text)
        self.assertEqual(settings.read_text(encoding="utf-8"), original_settings)

        # Existing local.conf content is preserved while the key is replaced.
        local.write_text(
            'ALLOWED_EXTERNAL_PORTS="5353"\nTIMER_NOTIFY_ENABLED=false\n',
            encoding="utf-8",
        )
        os.chmod(local, 0o600)
        status, _stdout, _stderr = capture(
            timer_engine.set_notify, str(settings), "on"
        )
        self.assertEqual(status, 0)
        local_text = local.read_text(encoding="utf-8")
        self.assertIn('ALLOWED_EXTERNAL_PORTS="5353"\n', local_text)
        self.assertIn("TIMER_NOTIFY_ENABLED=true\n", local_text)
        self.assertEqual(local_text.count("TIMER_NOTIFY_ENABLED="), 1)
        self.assertEqual(stat.S_IMODE(local.stat().st_mode), 0o600)
        self.assertEqual(settings.read_text(encoding="utf-8"), original_settings)

        status, _stdout, stderr = capture(
            timer_engine.set_notify, str(settings), "maybe"
        )
        self.assertEqual(status, 2)
        self.assertIn("notify value must be 'on' or 'off'", stderr)
        self.assertEqual(local.read_text(encoding="utf-8"), local_text)

        # A failed atomic replace keeps the old file and removes the temp file.
        with mock.patch.object(
            timer_engine.os, "replace", side_effect=OSError("simulated")
        ):
            status, _stdout, stderr = capture(
                timer_engine.set_notify, str(settings), "off"
            )
        self.assertEqual(status, 1)
        self.assertIn("unable to update", stderr)
        self.assertEqual(local.read_text(encoding="utf-8"), local_text)
        self.assertEqual(
            sorted(path.name for path in config_dir.iterdir()),
            ["local.conf", "settings.conf"],
        )
        self.assertEqual(settings.read_text(encoding="utf-8"), original_settings)


class BaselineDriftTests(EngineTestCase):
    def snapshot(
        self,
        timestamp,
        disk=50,
        journal=100,
        failed=(),
        kernel="6.0.0",
        deb_count=100,
    ):
        return {
            "timestamp": timestamp,
            "kernel": kernel,
            "disk_pct": disk,
            "inode_pct": 10,
            "mem_pct": 20,
            "swap_pct": 0,
            "journal_mb": journal,
            "deb_count": deb_count,
            "failed_units": list(failed),
        }

    def read_findings(self, path):
        rows = []
        if not path.is_file():
            return rows
        for line in path.read_text(encoding="utf-8").splitlines():
            if not line:
                continue
            parts = line.split("\t")
            while len(parts) < 7:
                parts.append("")
            rows.append(parts[:7])
        return rows

    def test_snapshot_history_cap(self):
        path = self.tmp / "history" / "baseline_history.json"
        for index in range(baseline_engine.MAX_HISTORY + 5):
            baseline_engine.save_snapshot({"timestamp": str(index)}, path)

        history = baseline_engine.load_history(path)
        self.assertEqual(len(history), baseline_engine.MAX_HISTORY)
        self.assertEqual(history[0]["timestamp"], "5")
        self.assertEqual(history[-1]["timestamp"], "54")
        self.assertEqual(
            [item.name for item in path.parent.iterdir()],
            ["baseline_history.json"],
        )

    def test_delta_alerts_disk_journal_failed_units(self):
        findings_path = self.tmp / "trend_findings.tsv"
        findings_path.write_text("", encoding="utf-8")
        base = self.snapshot("2026-01-01 00:00:00")
        grown = self.snapshot(
            "2026-01-02 00:00:00",
            disk=58,
            journal=260,
            failed=["user:demo.service"],
        )

        with mock.patch.object(
            baseline_engine,
            "collect_metrics",
            side_effect=[base, grown, grown],
        ):
            first_output, _stdout, _stderr = capture(
                baseline_engine.analyze_and_record,
                findings_path,
                persist=True,
            )
            self.assertIn("Initial baseline snapshot recorded", first_output)
            history_path = (
                self.tmp / "snapshots" / "baseline_history.json"
            )
            self.assertTrue(history_path.is_file())

            second_output, _stdout, _stderr = capture(
                baseline_engine.analyze_and_record,
                findings_path,
                persist=True,
            )
            self.assertIn(
                "Root disk usage jumped by +8% since last baseline.",
                second_output,
            )
            self.assertIn(
                "Systemd journal grew by +160 MB since last baseline.",
                second_output,
            )
            self.assertIn(
                "New failed unit(s) since last baseline: user:demo.service",
                second_output,
            )

            third_output, _stdout, _stderr = capture(
                baseline_engine.analyze_and_record,
                findings_path,
                persist=True,
            )
            self.assertIn(
                "System metrics are stable compared to previous baseline.",
                third_output,
            )

        rows = self.read_findings(findings_path)
        finding_ids = [row[3] for row in rows]
        self.assertIn("KNOWNSTATE_TREND_STABLE", finding_ids)
        self.assertIn("KNOWNSTATE_TREND_DISK_SPIKE", finding_ids)
        self.assertIn("KNOWNSTATE_TREND_JOURNAL_SPIKE", finding_ids)
        self.assertIn("KNOWNSTATE_TREND_NEW_FAILURES", finding_ids)
        severities = {row[3]: row[2] for row in rows}
        self.assertEqual(severities["KNOWNSTATE_TREND_DISK_SPIKE"], "WARN")
        self.assertEqual(severities["KNOWNSTATE_TREND_JOURNAL_SPIKE"], "NOTICE")
        self.assertEqual(severities["KNOWNSTATE_TREND_NEW_FAILURES"], "WARN")
        self.assertEqual(severities["KNOWNSTATE_TREND_STABLE"], "PASS")
        self.assertEqual(len(baseline_engine.load_history()), 3)

    def test_drift_detection_deb_snap_unit_cron(self):
        findings_path = self.tmp / "drift_findings.tsv"
        findings_path.write_text("", encoding="utf-8")
        first = {
            "timestamp": "2026-01-01 00:00:00",
            "deb": {"pkg-a": "1.0", "pkg-b": "2.0"},
            "snap": {"firefox": "1 (rev 1)", "old": "1 (rev 1)"},
            "enabled_units": ["ssh.service"],
            "cron": {"user_crontab": "aaa"},
        }
        second = {
            "timestamp": "2026-01-02 00:00:00",
            "deb": {"pkg-a": "1.1", "pkg-c": "3.0"},
            "snap": {"firefox": "2 (rev 2)", "code": "3 (rev 3)"},
            "enabled_units": [
                "ssh.service",
                "user:knownstate-report-health.timer",
            ],
            "cron": {"user_crontab": "bbb"},
        }
        third = dict(second)

        with mock.patch.object(
            drift_engine, "collect_state", side_effect=[first, second, third]
        ):
            baseline_output, _stdout, _stderr = capture(
                drift_engine.analyze_drift, findings_path, update_baseline=True
            )
            self.assertIn(
                "Initial software & persistence baseline recorded",
                baseline_output,
            )
            baseline_path = (
                self.tmp / "snapshots" / "software_baseline.json"
            )
            self.assertTrue(baseline_path.is_file())

            changed_output, _stdout, _stderr = capture(
                drift_engine.analyze_drift, findings_path, update_baseline=True
            )
            self.assertIn("[DEB Updated] pkg-a: 1.0 -> 1.1", changed_output)
            self.assertIn("[DEB Added] pkg-c (3.0)", changed_output)
            self.assertIn("[DEB Removed] pkg-b (2.0)", changed_output)
            self.assertIn(
                "[Snap Updated] firefox: 1 (rev 1) -> 2 (rev 2)",
                changed_output,
            )
            self.assertIn("[Snap Added] code (3 (rev 3))", changed_output)
            self.assertIn("[Snap Removed] old (1 (rev 1))", changed_output)
            self.assertIn(
                "[Enabled Units Added] user:knownstate-report-health.timer",
                changed_output,
            )
            self.assertIn("[Cron] Scheduled cron configuration changed", changed_output)
            self.assertEqual(
                json.loads(baseline_path.read_text(encoding="utf-8"))[
                    "timestamp"
                ],
                "2026-01-02 00:00:00",
            )

            stable_output, _stdout, _stderr = capture(
                drift_engine.analyze_drift, findings_path, update_baseline=True
            )
            self.assertIn(
                "No package, service, or cron changes detected", stable_output
            )

        rows = self.read_findings(findings_path)
        finding_ids = [row[3] for row in rows]
        self.assertEqual(rows[0][3], "KNOWNSTATE_DRIFT_NONE")
        self.assertIn("KNOWNSTATE_DRIFT_DETECTED", finding_ids)
        detected = next(
            row for row in rows if row[3] == "KNOWNSTATE_DRIFT_DETECTED"
        )
        self.assertEqual(detected[2], "NOTICE")
        self.assertEqual(finding_ids[-1], "KNOWNSTATE_DRIFT_NONE")

    def test_security_group_and_config_drift(self):
        base = {
            "timestamp": "2026-01-01 00:00:00",
            "groups": {"sudo": ["alice"]},
            "configs": {"/etc/fstab": "hash-one"},
        }
        changed = {
            "timestamp": "2026-01-02 00:00:00",
            "groups": {"sudo": ["alice", "bob"]},
            "configs": {"/etc/fstab": "hash-two"},
        }

        with mock.patch.object(
            drift_engine,
            "collect_security_state",
            side_effect=[base, changed, base],
        ):
            output = drift_engine.analyze_security_state()
            self.assertIn("KNOWNSTATE_SECURITY_GROUPS_BASELINE", output)
            self.assertIn("KNOWNSTATE_SECURITY_CONFIG_BASELINE", output)
            baseline_path = (
                self.tmp / "snapshots" / "security_baseline.json"
            )
            self.assertTrue(baseline_path.is_file())

            drift_output = drift_engine.analyze_security_state()
            self.assertIn(
                "WARN\tKNOWNSTATE_SECURITY_GROUP_DRIFT\t"
                "Privileged group membership changed since baseline\t"
                "sudo added: bob",
                drift_output,
            )
            self.assertIn(
                "WARN\tKNOWNSTATE_SECURITY_CONFIG_DRIFT\t"
                "Critical configuration checksums changed since baseline\t"
                "changed or unreadable: /etc/fstab",
                drift_output,
            )

            restored_output = drift_engine.analyze_security_state()
            self.assertIn(
                "PASS\tKNOWNSTATE_SECURITY_GROUPS_OK", restored_output
            )
            self.assertIn(
                "PASS\tKNOWNSTATE_SECURITY_CONFIG_OK", restored_output
            )

    def test_get_dir_mb_uses_du_and_falls_back(self):
        journal = self.tmp / "journal"
        journal.mkdir()
        (journal / "big.log").write_bytes(b"x" * (2 * 1024 * 1024))

        with mock.patch.object(
            baseline_engine.shutil, "which", return_value="/usr/bin/du"
        ), mock.patch.object(
            baseline_engine, "run_cmd", return_value="42\t/var/log/journal"
        ) as run_cmd:
            self.assertEqual(baseline_engine.get_dir_mb(str(journal)), 42)
            run_cmd.assert_called_once_with(["du", "-sm", str(journal)])

        with mock.patch.object(
            baseline_engine.shutil, "which", return_value=None
        ):
            self.assertEqual(baseline_engine.get_dir_mb(str(journal)), 2)
        self.assertEqual(baseline_engine.get_dir_mb(str(self.tmp / "missing")), 0)

    def test_failed_units_share_system_and_user_parsing(self):
        with mock.patch.object(
            baseline_engine.shutil, "which", return_value="/bin/systemctl"
        ), mock.patch.object(
            baseline_engine,
            "run_cmd",
            side_effect=[
                "foo.service loaded failed\nbar.service loaded failed\n",
                "user-job.service loaded failed\n",
            ],
        ) as run_cmd:
            self.assertEqual(
                baseline_engine.collect_failed_units(),
                ["bar.service", "foo.service", "user:user-job.service"],
            )
            self.assertEqual(
                run_cmd.call_args_list[0].args[0],
                ["systemctl", "--failed", "--no-legend", "--plain"],
            )
            self.assertEqual(
                run_cmd.call_args_list[1].args[0],
                [
                    "systemctl",
                    "--user",
                    "--failed",
                    "--no-legend",
                    "--plain",
                ],
            )

    def test_network_listener_drift_baseline_and_new_listener(self):
        base = "\n".join(
            [
                'tcp LISTEN 0 4096 0.0.0.0:22 0.0.0.0:* users:(("sshd",pid=1,fd=3))',
                'udp UNCONN 0 0 127.0.0.53%lo:53 0.0.0.0:* users:(("resolved",pid=2,fd=4))',
                'tcp LISTEN 0 4096 [::]:8080 [::]:* users:(("nginx",pid=3,fd=5))',
                'tcp LISTEN 0 4096 [fe80::1%eth0]:5353 [::]:* users:(("avahi",pid=4,fd=6))',
                'tcp LISTEN 0 4096 [::ffff:127.0.0.1]:2222 [::]:* users:(("local",pid=5,fd=7))',
            ]
        )
        first = drift_engine.analyze_network_listeners(base)
        self.assertIn("KNOWNSTATE_NET_LISTENERS_BASELINE", first)
        baseline = self.tmp / "snapshots" / "network_baseline.json"
        payload = json.loads(baseline.read_text(encoding="utf-8"))
        self.assertIn("tcp/22 0.0.0.0 [sshd]", payload["listeners"])
        self.assertIn("tcp/8080 :: [nginx]", payload["listeners"])
        self.assertIn("tcp/5353 fe80::1 [avahi]", payload["listeners"])
        self.assertNotIn("udp/53", first)
        self.assertNotIn("tcp/2222", first)

        added = base + '\ntcp LISTEN 0 4096 0.0.0.0:9999 0.0.0.0:* users:(("nc",pid=7,fd=8))'
        second = drift_engine.analyze_network_listeners(added)
        self.assertIn("NOTICE\tKNOWNSTATE_NET_NEW_LISTENER", second)
        self.assertIn("tcp/9999 0.0.0.0 [nc]", second)

        third = drift_engine.analyze_network_listeners(added)
        self.assertIn("PASS\tKNOWNSTATE_NET_LISTENERS_OK", third)
        self.assertNotIn("KNOWNSTATE_NET_NEW_LISTENER", third)

    def test_autostart_and_user_timers_are_collected_and_drifted(self):
        home = self.tmp / "home"
        autostart = home / ".config" / "autostart"
        user_units = home / ".config" / "systemd" / "user"
        autostart.mkdir(parents=True)
        user_units.mkdir(parents=True)
        desktop = autostart / "helper.desktop"
        desktop.write_text("[Desktop Entry]\nExec=helper\n", encoding="utf-8")
        (user_units / "demo.timer").write_text("[Unit]\n", encoding="utf-8")

        with mock.patch.dict(os.environ, {"HOME": str(home)}), mock.patch.object(
            drift_engine.shutil, "which", return_value=None
        ):
            self.assertEqual(
                drift_engine.collect_autostart(),
                {
                    "helper.desktop": hashlib.sha256(
                        desktop.read_bytes()
                    ).hexdigest()[:16]
                },
            )
            self.assertEqual(drift_engine.collect_user_timers(), ["demo.timer"])

        with mock.patch.dict(os.environ, {"HOME": str(home)}), mock.patch.object(
            drift_engine.shutil, "which", return_value="/bin/systemctl"
        ), mock.patch.object(
            drift_engine,
            "run_cmd",
            return_value="0 0 0 0 list-timer.timer list-timer.service",
        ):
            self.assertEqual(
                drift_engine.collect_user_timers(),
                ["demo.timer", "list-timer.timer"],
            )

        first = {
            "timestamp": "2026-01-01 00:00:00",
            "deb": {},
            "snap": {},
            "enabled_units": [],
            "cron": {},
            "autostart": {"helper.desktop": "oldhash"},
            "user_timers": ["demo.timer"],
        }
        second = {
            "timestamp": "2026-01-02 00:00:00",
            "deb": {},
            "snap": {},
            "enabled_units": [],
            "cron": {},
            "autostart": {"helper.desktop": "newhash", "new.desktop": "hash"},
            "user_timers": ["demo.timer", "new.timer"],
        }
        with mock.patch.object(
            drift_engine, "collect_state", side_effect=[first, second]
        ):
            capture(drift_engine.analyze_drift, None, update_baseline=True)
            changed_output, _stdout, _stderr = capture(
                drift_engine.analyze_drift, None, update_baseline=True
            )
        self.assertIn(
            "[Autostart Updated] helper.desktop: oldhash -> newhash",
            changed_output,
        )
        self.assertIn("[Autostart Added] new.desktop (hash)", changed_output)
        self.assertIn("[User Timers Added] new.timer", changed_output)

    def test_atomic_writes_under_snapshot_dir(self):
        snapshot_dir = self.tmp / "snapshots"
        self.assertEqual(
            baseline_engine.snapshot_file(),
            snapshot_dir / "baseline_history.json",
        )
        self.assertEqual(
            drift_engine.baseline_file(),
            snapshot_dir / "software_baseline.json",
        )
        self.assertEqual(
            drift_engine.security_baseline_file(),
            snapshot_dir / "security_baseline.json",
        )

        baseline_path = baseline_engine.snapshot_file()
        baseline_path.parent.mkdir(parents=True, exist_ok=True)
        baseline_path.write_text('[{"sentinel": true}]', encoding="utf-8")

        with mock.patch.object(
            baseline_engine.os, "replace", side_effect=OSError("simulated")
        ):
            with self.assertRaises(OSError):
                baseline_engine.save_snapshot({"timestamp": "now"})
        self.assertEqual(
            json.loads(baseline_path.read_text(encoding="utf-8")),
            [{"sentinel": True}],
        )
        self.assertEqual(
            [path.name for path in baseline_path.parent.iterdir()],
            ["baseline_history.json"],
        )

        drift_path = drift_engine.baseline_file()
        drift_path.write_text('{"sentinel": true}', encoding="utf-8")
        with mock.patch.object(
            drift_engine.os, "replace", side_effect=OSError("simulated")
        ):
            with self.assertRaises(OSError):
                drift_engine.write_json_atomic(drift_path, {"timestamp": "now"})
        self.assertEqual(
            json.loads(drift_path.read_text(encoding="utf-8")),
            {"sentinel": True},
        )
        self.assertEqual(
            sorted(path.name for path in drift_path.parent.iterdir()),
            ["baseline_history.json", "software_baseline.json"],
        )

        drift_engine.write_json_atomic(drift_path, {"timestamp": "updated"})
        self.assertEqual(
            json.loads(drift_path.read_text(encoding="utf-8")),
            {"timestamp": "updated"},
        )
        self.assertEqual(
            sorted(path.name for path in drift_path.parent.iterdir()),
            ["baseline_history.json", "software_baseline.json"],
        )


class DuplicateScanTests(EngineTestCase):
    def load_scanner(self):
        path = ROOT / "modules" / "storage" / "duplicate_scan.py"
        spec = importlib.util.spec_from_file_location("duplicate_scan", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def test_prefix_hash_filters_before_full_sha256(self):
        scanner = self.load_scanner()
        self.assertEqual(scanner.PREFIX_HASH_SIZE, 4096)

        scan_dir = self.tmp / "scan"
        scan_dir.mkdir()
        size = scanner.PREFIX_HASH_SIZE + 8
        shared_a = b"A" * scanner.PREFIX_HASH_SIZE + b"tail-one"
        shared_b = b"B" * scanner.PREFIX_HASH_SIZE + b"tail-two"
        tail_one = b"D" * scanner.PREFIX_HASH_SIZE + b"tail-one"
        tail_two = b"D" * scanner.PREFIX_HASH_SIZE + b"tail-two"
        (scan_dir / "same-a.bin").write_bytes(shared_a)
        (scan_dir / "same-b.bin").write_bytes(shared_a)
        (scan_dir / "prefix-a.bin").write_bytes(shared_b)
        (scan_dir / "prefix-b.bin").write_bytes(
            b"C" * scanner.PREFIX_HASH_SIZE + b"tail-two"
        )
        (scan_dir / "tail-a.bin").write_bytes(tail_one)
        (scan_dir / "tail-b.bin").write_bytes(tail_two)
        self.assertEqual(scanner.calculate_prefix_sha256(scan_dir / "same-a.bin"), hashlib.sha256(shared_a[:4096]).hexdigest())

        files_by_size, scanned, skipped = scanner.discover_files(scan_dir, 0)
        self.assertEqual(scanned, 6)
        self.assertEqual(skipped, 0)
        self.assertEqual(len(files_by_size[size]), 6)

        with mock.patch.object(
            scanner, "calculate_sha256", wraps=scanner.calculate_sha256
        ) as full_hash:
            groups, candidates, hashed, hash_skips = scanner.identify_duplicates(
                files_by_size
            )

        self.assertEqual(len(groups), 1)
        self.assertEqual(
            sorted(path.name for path in groups[0]["files"]),
            ["same-a.bin", "same-b.bin"],
        )
        self.assertEqual(groups[0]["sha256"], hashlib.sha256(shared_a).hexdigest())
        self.assertEqual(candidates, 6)
        self.assertEqual(hashed, 4)
        self.assertEqual(full_hash.call_count, 4)
        self.assertEqual(hash_skips, 0)


class BundleEngineTests(EngineTestCase):
    def test_redacts_identifiers_deterministically(self):
        redactor = bundle_engine.Redactor(
            user="alice",
            home="/home/alice",
            hosts=["alice-laptop.example.test", "alice-laptop"],
        )
        text = "\n".join(
            [
                "user=alice home=/home/alice literal=$HOME short=${HOME}",
                "host=alice-laptop.example.test short=alice-laptop other=Ubuntu",
                "v4=192.0.2.10 backup=192.0.2.20 repeat=192.0.2.10 loop=127.0.0.1 zero=0.0.0.0",
                "v6=2001:db8::5 loop6=::1",
                "mac=AA:BB:CC:DD:EE:FF repeat=aa:bb:cc:dd:ee:ff",
                "uuid=12345678-1234-5678-1234-567812345678",
                "disk=/dev/disk/by-uuid/12345678-1234-5678-1234-567812345678",
                "disk2=/dev/disk/by-uuid/other-disk",
            ]
        )
        output = redactor.redact(text)

        self.assertIn(
            "user=<USER> home=<HOME> literal=<HOME> short=<HOME>", output
        )
        self.assertIn("host=<HOST> short=<HOST> other=Ubuntu", output)
        self.assertIn(
            "v4=<IP_1> backup=<IP_2> repeat=<IP_1> loop=127.0.0.1 zero=<IP_3>",
            output,
        )
        self.assertIn("v6=<IP_4> loop6=::1", output)
        self.assertIn("mac=<MAC_1> repeat=<MAC_1>", output)
        self.assertIn("uuid=<UUID_1>", output)
        self.assertIn("disk=<UUID_1>", output)
        self.assertIn("disk2=<UUID_2>", output)
        self.assertNotIn("alice", output)
        self.assertNotIn("192.0.2.", output)
        self.assertNotIn("2001:db8", output)
        self.assertNotIn("AA:BB", output)
        self.assertNotIn("12345678-1234", output)

        # A separate call with the same input gives identical tokens.
        self.assertEqual(
            bundle_engine.redact_text(
                text,
                user="alice",
                home="/home/alice",
                hosts=["alice-laptop.example.test", "alice-laptop"],
            ),
            output,
        )

    def test_redact_directory_shares_tokens_and_is_idempotent(self):
        directory = self.tmp / "bundle"
        (directory / "nested").mkdir(parents=True)
        first = directory / "a.txt"
        second = directory / "nested" / "b.txt"
        first.write_text(
            "ip=192.0.2.10 host=alice-laptop user=alice\n", encoding="utf-8"
        )
        second.write_text(
            "\n".join(
                [
                    "ip=192.0.2.10",
                    "mac=AA:BB:CC:DD:EE:FF",
                    "uuid=12345678-1234-5678-1234-567812345678",
                    "",
                ]
            ),
            encoding="utf-8",
        )

        redactor = bundle_engine.Redactor(
            user="alice", home="/home/alice", hosts=["alice-laptop"]
        )
        self.assertEqual(bundle_engine.redact_directory(directory, redactor), 2)
        first_text = first.read_text(encoding="utf-8")
        second_text = second.read_text(encoding="utf-8")
        self.assertIn("ip=<IP_1>", first_text)
        self.assertIn("ip=<IP_1>", second_text)
        self.assertIn("mac=<MAC_1>", second_text)
        self.assertIn("uuid=<UUID_1>", second_text)
        self.assertNotIn("192.0.2.10", first_text + second_text)

        # Redacting the already-tokenized directory changes nothing.
        self.assertEqual(
            bundle_engine.redact_directory(
                directory,
                bundle_engine.Redactor(
                    user="alice",
                    home="/home/alice",
                    hosts=["alice-laptop"],
                ),
            ),
            2,
        )
        self.assertEqual(first.read_text(encoding="utf-8"), first_text)
        self.assertEqual(second.read_text(encoding="utf-8"), second_text)

        # The CLI accepts explicit identity options for sandboxed use.
        cli_file = directory / "cli.txt"
        cli_file.write_text("alice 198.51.100.4\n", encoding="utf-8")
        self.assertEqual(
            bundle_engine.main(
                [
                    "redact-dir",
                    str(directory),
                    "--user",
                    "alice",
                    "--home",
                    "/home/alice",
                    "--hostname",
                    "alice-laptop",
                ]
            ),
            0,
        )
        self.assertEqual(
            cli_file.read_text(encoding="utf-8"), "<USER> <IP_1>\n"
        )

    def test_settings_whitelist(self):
        config_dir = self.tmp / "config"
        config_dir.mkdir()
        settings = config_dir / "settings.conf"
        settings.write_text(
            "\n".join(
                [
                    "# Settings comment",
                    "DISK_WARN_PERCENT=80",
                    "MAX_REPORTS_HEALTH=30",
                    "TIMER_NOTIFY_ENABLED=false",
                    "SECRET_TOKEN=hidden",
                    'export ALLOWED_EXTERNAL_PORTS="5353"',
                    "",
                ]
            ),
            encoding="utf-8",
        )
        (config_dir / "local.conf").write_text(
            "\n".join(
                [
                    "DISK_WARN_PERCENT=70 # host override",
                    "export TIMER_INTERVAL_HEALTH='hourly'",
                    "BUNDLE_API_KEY=do-not-leak",
                    "echo raw-line-should-not-appear",
                    "",
                ]
            ),
            encoding="utf-8",
        )

        values = bundle_engine.load_whitelisted_settings(settings)
        self.assertEqual(values["DISK_WARN_PERCENT"], "70")
        self.assertEqual(values["MAX_REPORTS_HEALTH"], "30")
        self.assertEqual(values["TIMER_NOTIFY_ENABLED"], "false")
        self.assertEqual(values["ALLOWED_EXTERNAL_PORTS"], "5353")
        self.assertEqual(values["TIMER_INTERVAL_HEALTH"], "hourly")
        self.assertNotIn("SECRET_TOKEN", values)
        self.assertNotIn("BUNDLE_API_KEY", values)

        status, output, _stderr = capture(
            bundle_engine.main, ["settings-whitelist", str(settings)]
        )
        self.assertEqual(status, 0)
        self.assertIn("DISK_WARN_PERCENT=70\n", output)
        self.assertNotIn("hidden", output)
        self.assertNotIn("raw-line-should-not-appear", output)
        self.assertNotIn("#", output)

        status, _output, stderr = capture(
            bundle_engine.main,
            ["settings-whitelist", str(config_dir / "missing.conf")],
        )
        self.assertEqual(status, 1)
        self.assertIn("Settings file not found", stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
```

---

## tests/test_structure.sh

- **Path:** `tests/test_structure.sh` | **Language:** bash | **Lines:** 2328
- **Summary:** Structural Test Suite

`````bash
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
`````
