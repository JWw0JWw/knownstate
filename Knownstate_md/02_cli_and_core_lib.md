# Knownstate Agent Mirror — CLI and Core Library

- **Bundle:** `02_cli_and_core_lib.md`
- **Knownstate Version:** `0.9.0`
- **Included Files:** 5

## Table of Contents

- [knownstate](#knownstate)
- [lib/common.sh](#libcommonsh)
- [scripts/install.sh](#scriptsinstallsh)
- [scripts/knownstate-completion.bash](#scriptsknownstate-completionbash)
- [scripts/sync_md_mirror.sh](#scriptssync_md_mirrorsh)
---

## knownstate

- **Path:** `knownstate` | **Language:** bash | **Lines:** 327
- **Summary:** Linux System Maintenance Toolkit — Main command interface

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Linux System Maintenance Toolkit
# Main command interface
# Version: 0.9.0
# ============================================================

set -o nounset
set -o pipefail

KNOWNSTATE_ROOT="$(
    cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd
)"
export KNOWNSTATE_ROOT

# ------------------------------------------------------------
# Load shared library
# ------------------------------------------------------------

if [[ ! -f "$KNOWNSTATE_ROOT/lib/common.sh" ]]; then
    printf '[FAIL] Shared library not found.\n' >&2
    exit 1
fi

source "$KNOWNSTATE_ROOT/lib/common.sh"

# ------------------------------------------------------------
# Load configuration
# ------------------------------------------------------------

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"

if [[ ! -f "$KNOWNSTATE_CONFIG" ]]; then
    warning "Configuration file missing."
fi
knownstate_source_settings "$KNOWNSTATE_CONFIG"

KNOWNSTATE_VERSION="0.9.0"
export KNOWNSTATE_VERSION
knownstate_maybe_show_upgrade_notice "$@"

# ------------------------------------------------------------
# Help
# ------------------------------------------------------------

show_help() {
    banner

    cat <<'HELP'
Usage:
    knownstate [command]

Available commands:

    help          Display help
    version       Display toolkit version
    test          Alias for selftest (foundation, integrity, catalog)
    selftest      Run full toolkit self-test and integrity verification
    health        Run system health check (--json|--full|--quiet)
    boot          Read-only boot, kernel, and crash analysis (--json|--full|--quiet)
    network       Read-only network gateway, DNS, and interface error audit (--json|--full|--quiet)
    storage       Run storage audit (--json|--full|--quiet)
    hardware      Read-only thermal, throttling, and drive-health audit (--json|--full|--quiet)
    duplicates    Find duplicate files (read-only; --clean to review, --full|--quiet)
    backup        Create, list, verify, and test-restore backups
    security      Read-only security baseline audit (--json|--full|--quiet)
    packages      Read-only package inventory and database audit (--json|--full|--quiet)
    diagnostics   Read-only system hardware and environment inventory
    doctor        Read-only environment and readiness check for this host
    tour          Interactive read-only onboarding walkthrough (--non-interactive, --step <1|2|3>)
    whats-new     Show recent release notes (offline; --all, --check)
    timer         Manage scheduled systemd user report timers and notifications
    maintenance   Run maintenance audit (--json|--full|--quiet) or action (clean-cache, autoremove, etc.)
    log           Display maintenance log
    overview      Run all read-only audits and generate a master report (--json|--full|--quiet)
    overview diff Compare latest overview report against the previous
    trends        Compare current system metrics against saved baseline
    changes       Compare installed packages, services, and cron against baseline
    investigate   Run targeted multi-stage diagnostics by topic or Finding ID
    resolve       Guided resolution for active findings with safety-tier gates
    bundle        Create a redacted, reviewable support bundle

Examples:

    knownstate help
    knownstate version
    knownstate doctor
    knownstate tour
    knownstate whats-new
    knownstate test
    knownstate health
    knownstate boot
    knownstate network
    knownstate storage
    knownstate hardware
    knownstate duplicates
    knownstate backup inspect
    knownstate backup create DESTINATION project
    knownstate backup test-restore ARCHIVE
    knownstate duplicates --clean
    knownstate security
    knownstate packages
    knownstate diagnostics
    knownstate timer status
    knownstate timer enable overview
    knownstate timer notify on
    knownstate maintenance
    knownstate maintenance clean-cache
    knownstate log
    knownstate overview
    knownstate overview diff
    knownstate trends
    knownstate changes
    knownstate investigate
    knownstate resolve
    knownstate resolve KNOWNSTATE_SERVICE_FAILURE UNIT=apport-autoreport.service
    knownstate bundle

Report output:
    Every report-writing command saves its full report under reports/.
    The terminal shows a compact digest of concerns and fix hints; add
    --full to stream the complete report or --quiet for counts and the
    report path only. Add --json for a single machine-readable JSON
    document on stdout (conflicts with --full/--quiet). Add --notify to
    request a one-time desktop notification (a GUI/D-Bus session is
    required).

        knownstate overview --full
        knownstate overview --json
        knownstate health --json
        knownstate duplicates --quiet
        knownstate security --full
        knownstate maintenance audit --quiet
        knownstate health --quiet
        knownstate boot --full

New to Knownstate? Read GETTING_STARTED.md for a plain-English walkthrough.
Feedback, questions, or distro quirks? Open a Discussion or Issue at:
  https://github.com/JWw0JWw/knownstate

HELP
    printf '\nProject location:\n    %s\n' "$KNOWNSTATE_ROOT"
}

# ------------------------------------------------------------
# Version
# ------------------------------------------------------------

show_version() {
    printf 'Knownstate version %s\n' "$KNOWNSTATE_VERSION"
}

# ------------------------------------------------------------
# Health module
# ------------------------------------------------------------

run_health_module() {
    local module="$KNOWNSTATE_ROOT/modules/health/health_check.sh"

    if [[ -f "$module" ]]; then
        bash "$module" "$@"
    else
        error "Health module not found: $module"
        return 1
    fi
}

# ------------------------------------------------------------
# Display log
# ------------------------------------------------------------

show_log() {
    if [[ -f "$KNOWNSTATE_LOG_FILE" ]]; then
        cat "$KNOWNSTATE_LOG_FILE"
    else
        warning "No log file exists yet."
    fi
}

# ------------------------------------------------------------
# Command dispatcher
# ------------------------------------------------------------

case "${1:-help}" in

    help|-h|--help)
        show_help
        ;;

    version|-v|--version)
        show_version
        ;;

    test)
        bash "$KNOWNSTATE_ROOT/modules/selftest/selftest.sh" "${@:2}"
        ;;
	selftest)
		bash "$KNOWNSTATE_ROOT/modules/selftest/selftest.sh" "${@:2}"
		;;

    health)
        run_health_module "${@:2}"
        ;;

	boot)
        bash "$KNOWNSTATE_ROOT/modules/boot/boot_audit.sh" "${@:2}"
        ;;

	network)
        bash "$KNOWNSTATE_ROOT/modules/network/network_audit.sh" "${@:2}"
        ;;

    storage)
        bash "$KNOWNSTATE_ROOT/modules/storage/storage_audit.sh" "${@:2}"
        ;;

    hardware)
        bash "$KNOWNSTATE_ROOT/modules/hardware/hardware_audit.sh" "${@:2}"
        ;;

    duplicates)
        # Honor DUPLICATE_* settings; explicit CLI flags still override
        # them because argparse keeps the last occurrence of a flag.
        knownstate_source_settings \
            "${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
        python3 "$KNOWNSTATE_ROOT/modules/storage/duplicate_scan.py" \
            --scan-dir "${DUPLICATE_SCAN_DIR:-$HOME}" \
            --min-size-mib "${DUPLICATE_MIN_SIZE_MIB:-1}" \
            "${@:2}"
        ;;

    overview)
        bash "$KNOWNSTATE_ROOT/modules/overview/overview.sh" "${@:2}"
        ;;

    trends)
        if (( $# > 2 )); then
            error "Unexpected trends arguments: ${*:3}"
            exit 2
        fi
        python3 "$KNOWNSTATE_ROOT/lib/baseline_engine.py" "${2:-preview}"
        ;;

    changes)
        if (( $# > 2 )); then
            error "Unexpected changes arguments: ${*:3}"
            exit 2
        fi
        python3 "$KNOWNSTATE_ROOT/lib/drift_engine.py" "${2:-preview}"
        ;;

    investigate)
        bash "$KNOWNSTATE_ROOT/modules/investigate/investigate.sh" "${@:2}"
        ;;

    resolve)
        bash "$KNOWNSTATE_ROOT/modules/resolve/resolve.sh" "${@:2}"
        ;;

    bundle)
        bash "$KNOWNSTATE_ROOT/modules/bundle/bundle.sh" "${@:2}"
        ;;

    backup)
        bash "$KNOWNSTATE_ROOT/modules/backup/backup.sh" "${@:2}"
        ;;

    security)
        bash "$KNOWNSTATE_ROOT/modules/security/security_audit.sh" "${@:2}"
        ;;

    packages)
        bash "$KNOWNSTATE_ROOT/modules/packages/package_audit.sh" "${@:2}"
        ;;

    diagnostics)
        bash "$KNOWNSTATE_ROOT/modules/diagnostics/diagnostics.sh" "${@:2}"
        ;;

    doctor)
        bash "$KNOWNSTATE_ROOT/modules/doctor/doctor.sh" "${@:2}"
        ;;

    tour)
        bash "$KNOWNSTATE_ROOT/modules/tour/tour.sh" "${@:2}"
        ;;

    whats-new)
        bash "$KNOWNSTATE_ROOT/modules/whats_new/whats_new.sh" "${@:2}"
        ;;

    timer)
        bash "$KNOWNSTATE_ROOT/modules/timers/report_timers.sh" "${@:2}"
        ;;

    maintenance)
        case "${2:-audit}" in
            audit)
                bash "$KNOWNSTATE_ROOT/modules/maintenance/maintenance_audit.sh" "${@:3}"
                ;;
            help|-h|--help)
                bash "$KNOWNSTATE_ROOT/modules/maintenance/maintenance_audit.sh" "$2"
                printf '\n'
                bash "$KNOWNSTATE_ROOT/modules/maintenance/maintenance_actions.sh" help
                ;;
            --full|--quiet|--json|--notify)
                bash "$KNOWNSTATE_ROOT/modules/maintenance/maintenance_audit.sh" "${@:2}"
                ;;
            *)
                bash "$KNOWNSTATE_ROOT/modules/maintenance/maintenance_actions.sh" "${@:2}"
                ;;
        esac
        ;;

    log)
        show_log
        ;;

    *)
        error "Unknown command: $1"
        printf '\n'
        show_help
        exit 2
        ;;

esac
```

---

## lib/common.sh

- **Path:** `lib/common.sh` | **Language:** bash | **Lines:** 539
- **Summary:** Shared Library

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Shared Library
# File: lib/common.sh
# Version: 0.9.0
# ============================================================

# ------------------------------------------------------------
# Core paths
# ------------------------------------------------------------

KNOWNSTATE_ROOT="${KNOWNSTATE_ROOT:-$(
    cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd
)}"
KNOWNSTATE_LOG_DIR="${KNOWNSTATE_LOG_DIR:-$KNOWNSTATE_ROOT/logs}"
KNOWNSTATE_LOG_FILE="${KNOWNSTATE_LOG_FILE:-$KNOWNSTATE_LOG_DIR/knownstate.log}"
KNOWNSTATE_FINDINGS_ENGINE="$KNOWNSTATE_ROOT/lib/findings_engine.py"
KNOWNSTATE_CATALOG_FILE="${KNOWNSTATE_CATALOG_FILE:-$KNOWNSTATE_ROOT/config/diagnostic_catalog.json}"
KNOWNSTATE_REPORTS_DIR="${KNOWNSTATE_REPORTS_DIR:-$KNOWNSTATE_ROOT/reports}"
KNOWNSTATE_RETENTION_ENGINE="$KNOWNSTATE_ROOT/lib/report_retention.py"
KNOWNSTATE_NOTIFY_ENGINE="$KNOWNSTATE_ROOT/lib/notify_engine.py"
KNOWNSTATE_SETTINGS_FILE="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
KNOWNSTATE_NOTIFY_STATE_DIR="${KNOWNSTATE_NOTIFY_STATE_DIR:-$KNOWNSTATE_ROOT/snapshots/notifications}"
KNOWNSTATE_SNAPSHOT_DIR="${KNOWNSTATE_SNAPSHOT_DIR:-$KNOWNSTATE_ROOT/snapshots}"

# Python report/notification helpers, child modules, and catalog
# verification/diagnostic commands run through `bash -c` inherit these paths.
export KNOWNSTATE_ROOT KNOWNSTATE_REPORTS_DIR KNOWNSTATE_SETTINGS_FILE \
    KNOWNSTATE_CATALOG_FILE KNOWNSTATE_NOTIFY_STATE_DIR KNOWNSTATE_LOG_DIR \
    KNOWNSTATE_LOG_FILE KNOWNSTATE_SNAPSHOT_DIR

# Load tracked defaults followed by optional host-specific overrides.
knownstate_source_settings() {
    local settings_file="${1:-$KNOWNSTATE_SETTINGS_FILE}"
    local local_file

    local_file="$(dirname -- "$settings_file")/local.conf"

    if [[ -f "$settings_file" ]]; then
        # shellcheck disable=SC1090
        source "$settings_file"
    fi
    if [[ -f "$local_file" ]]; then
        # shellcheck disable=SC1090
        source "$local_file"
    fi
}

# ------------------------------------------------------------
# Logging
# ------------------------------------------------------------

timestamp() {
    date '+%Y-%m-%d %H:%M:%S'
}

log_write() {
    local level="$1"
    local message="$2"

    mkdir -p -- "$(dirname -- "$KNOWNSTATE_LOG_FILE")" 2>/dev/null || true
    printf '[%s] [%s] %s\n' "$(timestamp)" "$level" "$message" >> "$KNOWNSTATE_LOG_FILE"
}

# ------------------------------------------------------------
# Console output helpers
# ------------------------------------------------------------

info() {
    printf '[INFO] %s\n' "$1"
    log_write "INFO" "$1"
}

notice() {
    printf '[NOTICE] %s\n' "$1"
    log_write "NOTICE" "$1"
}

success() {
    printf '[PASS] %s\n' "$1"
    log_write "PASS" "$1"
}

warning() {
    printf '[WARN] %s\n' "$1"
    log_write "WARN" "$1"
}

critical() {
    printf '[CRITICAL] %s\n' "$1"
    log_write "CRITICAL" "$1"
}

error() {
    printf '[FAIL] %s\n' "$1" >&2
    log_write "FAIL" "$1"
}

section() {
    printf '\n--- %s --- \n' "$1"
}

banner() {
    printf '\n'
    printf '============================================================\n'
    printf '  KNOWNSTATE - Linux System Maintenance Toolkit\n'
    printf '============================================================\n'
    printf '\n'
}

# After an upgrade, print one offline reminder to read the release notes.
# The first run writes the current version silently. Machine-readable and
# quiet output, help/version text, doctor, tour, and selftest stay untouched.
knownstate_maybe_show_upgrade_notice() {
    local version="${KNOWNSTATE_VERSION:-}"
    local command="${1:-help}"
    local arg state_file previous

    [[ -n "$version" ]] || return 0

    for arg in "$@"; do
        case "$arg" in
            --json|--quiet|help|-h|--help)
                return 0
                ;;
        esac
    done

    case "$command" in
        doctor|tour|selftest|test|help|-h|--help|version|-v|--version)
            return 0
            ;;
    esac

    state_file="${KNOWNSTATE_LAST_SEEN_FILE:-$KNOWNSTATE_ROOT/snapshots/.last_seen_version}"
    if [[ ! -f "$state_file" ]]; then
        mkdir -p -- "$(dirname -- "$state_file")" 2>/dev/null || true
        printf '%s\n' "$version" > "$state_file" 2>/dev/null || true
        return 0
    fi

    previous=""
    IFS= read -r previous < "$state_file" || true
    if [[ "$previous" != "$version" ]]; then
        info "Updated to Knownstate v${version} — run 'knownstate whats-new' to see what was added."
        printf '%s\n' "$version" > "$state_file" 2>/dev/null || true
    fi
    return 0
}

# ------------------------------------------------------------
# Report capture & compact terminal digest
# ------------------------------------------------------------

KNOWNSTATE_TERMINAL_DETAIL="${KNOWNSTATE_TERMINAL_DETAIL:-compact}"

# Resolve one terminal-detail flag against the current mode.
# `--full` and `--quiet` keep their last-wins behavior; `--json` must never be
# combined with either of them, so a conflicting request exits 2.
knownstate_resolve_terminal_detail() {
    local requested="$1"
    local current="${KNOWNSTATE_TERMINAL_DETAIL:-compact}"

    case "$requested" in
        full|quiet)
            if [[ "$current" == "json" ]]; then
                error "Cannot combine --json with --full or --quiet."
                return 2
            fi
            ;;
        json)
            if [[ "$current" == "full" || "$current" == "quiet" ]]; then
                error "Cannot combine --json with --full or --quiet."
                return 2
            fi
            ;;
        *)
            error "Unknown terminal detail: $requested"
            return 2
            ;;
    esac

    KNOWNSTATE_TERMINAL_DETAIL="$requested"
}

# Parse the standard flags shared by standalone report modules.
# Usage: knownstate_parse_report_args <label> "<usage>" "<help-text>" "$@"
# A non-empty help-text replaces the one-line Usage for help|-h|--help.
knownstate_parse_report_args() {
    local label="$1"
    local usage="$2"
    local help_text="$3"
    shift 3

    while (( $# > 0 )); do
        case "$1" in
            --full|--quiet|--json)
                knownstate_resolve_terminal_detail "${1#--}" || exit 2
                ;;
            --notify)
                KNOWNSTATE_NOTIFY_REQUESTED=1
                ;;
            help|-h|--help)
                if [[ -n "$help_text" ]]; then
                    printf '%s\n' "$help_text"
                else
                    info "Usage: $usage"
                fi
                exit 0
                ;;
            *)
                error "Unexpected ${label} arguments: $*"
                info "Usage: $usage"
                exit 2
                ;;
        esac
        shift
    done
}

# Print the compact/quiet terminal digest for a saved report.
knownstate_render_digest() {
    local mode="$1"
    local findings_file="$2"
    local report_file="$3"
    local title="$4"
    local hint="${5:-}"

    if [[ -f "$KNOWNSTATE_FINDINGS_ENGINE" ]] && command_exists python3; then
        local digest
        digest=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-digest \
            "$mode" "$findings_file" "$KNOWNSTATE_CATALOG_FILE" \
            "$report_file" "$title" "$hint" 2>/dev/null || true)
        if [[ -n "$digest" ]]; then
            printf '%s\n' "$digest"
            return 0
        fi
    fi

    printf '[FAIL] Terminal digest unavailable; see %s\n' "$report_file"
}

# Apply age and per-type count retention after a report is saved.
# Failures are logged but never fail the audit that produced the report.
knownstate_prune_reports() {
    local report_type="$1"
    local output status

    [[ -f "$KNOWNSTATE_RETENTION_ENGINE" ]] || return 0
    command_exists python3 || return 0
    [[ -d "$KNOWNSTATE_REPORTS_DIR" ]] || return 0

    output=$(python3 "$KNOWNSTATE_RETENTION_ENGINE" prune \
        --reports-dir "$KNOWNSTATE_REPORTS_DIR" \
        --type "$report_type" \
        --settings "$KNOWNSTATE_SETTINGS_FILE" 2>&1)
    status=$?

    if [[ -n "$output" ]]; then
        log_write "INFO" "Report retention (${report_type}): ${output//$'\n'/ | }"
    fi
    if (( status != 0 )); then
        warning "Automatic report retention for '${report_type}' did not complete cleanly."
    fi

    return 0
}

# Record the current non-passing findings for future new-issue diffing and,
# when requested, deliver a non-intrusive desktop notification. Delivery
# failures never change the report's exit status.
knownstate_notify_report() {
    local report_type="$1"
    local findings_file="$2"
    local report_file="$3"
    local deliver="no" notify_bin output status
    local -a command

    [[ -f "$KNOWNSTATE_NOTIFY_ENGINE" ]] || return 0
    command_exists python3 || return 0
    [[ -f "$findings_file" ]] || return 0

    if [[ "${KNOWNSTATE_OVERVIEW_MODE:-0}" == "1" && "$report_type" != "overview" ]]; then
        return 0
    fi

    if [[ "${KNOWNSTATE_NOTIFY_REQUESTED:-0}" == "1" || "${KNOWNSTATE_TIMER_NOTIFY:-0}" == "1" ]]; then
        deliver="yes"
    fi

    notify_bin="${KNOWNSTATE_NOTIFY_SEND:-notify-send}"
    if [[ "$deliver" == "yes" && "${KNOWNSTATE_NOTIFY_DRY_RUN:-0}" != "1" ]]; then
        if ! command_exists "$notify_bin"; then
            log_write "INFO" "Desktop notification skipped (${report_type}): ${notify_bin} is unavailable."
            deliver="no"
        elif [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -z "${DISPLAY:-}" && -z "${WAYLAND_DISPLAY:-}" ]]; then
            log_write "INFO" "Desktop notification skipped (${report_type}): no graphical/D-Bus session."
            deliver="no"
        fi
    fi

    command=(python3 "$KNOWNSTATE_NOTIFY_ENGINE" report \
        --type "$report_type" \
        --findings "$findings_file" \
        --report "$report_file" \
        --catalog "$KNOWNSTATE_CATALOG_FILE" \
        --state-dir "${KNOWNSTATE_NOTIFY_STATE_DIR:-$KNOWNSTATE_ROOT/snapshots/notifications}" \
        --deliver "$deliver" \
        --notify-send "$notify_bin")
    [[ "${KNOWNSTATE_NOTIFY_DRY_RUN:-0}" == "1" ]] && command+=(--dry-run)

    output=$("${command[@]}" 2>&1)
    status=$?

    if [[ -n "$output" ]]; then
        log_write "INFO" "Notification (${report_type}): ${output//$'\n'/ | }"
    fi
    if (( status != 0 )); then
        log_write "INFO" "Notification (${report_type}) did not complete; report status is unchanged."
    fi

    return 0
}

# Run an audit body function and persist its complete output.
#
#   full     stream exactly what the report contains (tee)
#   compact  save the full report, print concerns plus fix hints
#   quiet    save the full report, print counts and the report path
knownstate_report_module() {
    local module="$1"
    local title="$2"
    local audit_function="$3"
    local hint="${4:-}"

    local report_dir="$KNOWNSTATE_REPORTS_DIR"
    mkdir -p "$report_dir"

    local report_file
    report_file="$report_dir/${module}_$(date '+%Y%m%d_%H%M%S_%N').txt"

    if [[ "$KNOWNSTATE_TERMINAL_DETAIL" == "full" ]]; then
        {
            "$audit_function"
            knownstate_notify_report "$module" "$KNOWNSTATE_FINDINGS_FILE" "$report_file"
            finalize_findings
            printf '\nReport saved to: %s\n' "$report_file"
        } | tee "$report_file"
        knownstate_prune_reports "$module"
        return
    fi

    if [[ "$KNOWNSTATE_TERMINAL_DETAIL" == "json" ]]; then
        "$audit_function" > "$report_file"

        # Render before finalize_findings consumes (and removes) the file.
        local json_document=""
        if [[ -f "$KNOWNSTATE_FINDINGS_ENGINE" ]] && command_exists python3; then
            json_document=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-json \
                "$KNOWNSTATE_FINDINGS_FILE" "$KNOWNSTATE_CATALOG_FILE" \
                "$report_file" "knownstate ${module}" 2>/dev/null || true)
        fi

        knownstate_notify_report "$module" "$KNOWNSTATE_FINDINGS_FILE" "$report_file"
        finalize_findings >> "$report_file"
        printf '\nReport saved to: %s\n' "$report_file" >> "$report_file"

        if [[ -n "$json_document" ]]; then
            printf '%s\n' "$json_document"
        else
            printf '[FAIL] JSON output unavailable; see %s\n' "$report_file" >&2
        fi

        # Keep stdout parseable: retention warnings go to stderr.
        knownstate_prune_reports "$module" >&2
        return
    fi

    "$audit_function" > "$report_file"

    # Render before finalize_findings consumes the findings file.
    knownstate_render_digest "$KNOWNSTATE_TERMINAL_DETAIL" \
        "$KNOWNSTATE_FINDINGS_FILE" "$report_file" "$title" "$hint"

    knownstate_notify_report "$module" "$KNOWNSTATE_FINDINGS_FILE" "$report_file"
    finalize_findings >> "$report_file"
    printf '\nReport saved to: %s\n' "$report_file" >> "$report_file"
    knownstate_prune_reports "$module"
}

# Run an audit module body through the shared standalone/overview path.
knownstate_finish_report_module() {
    local module="$1"
    local title="$2"
    local audit_function="$3"
    local hint="${4:-}"

    if [[ "${KNOWNSTATE_OVERVIEW_MODE:-0}" == "1" ]]; then
        # overview.sh composes the master report; keep this capture unchanged.
        "$audit_function"
        finalize_findings
    else
        knownstate_report_module "$module" "$title" "$audit_function" "$hint"
    fi
}

# ------------------------------------------------------------
# Utility helpers
# ------------------------------------------------------------

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

knownstate_init() {
    mkdir -p \
        "$KNOWNSTATE_LOG_DIR" \
        "$(dirname -- "$KNOWNSTATE_LOG_FILE")" \
        "$KNOWNSTATE_REPORTS_DIR" \
        "$KNOWNSTATE_SNAPSHOT_DIR" \
        "$KNOWNSTATE_ROOT/backups"
    touch "$KNOWNSTATE_LOG_FILE"
}

# ------------------------------------------------------------
# Unified Findings Engine helpers
# ------------------------------------------------------------

KNOWNSTATE_ACTIVE_MODULE=""
KNOWNSTATE_FINDINGS_FILE=""
KNOWNSTATE_OWNS_FINDINGS_FILE=0

# ------------------------------------------------------------
# Findings contract (loaded once per process by init_findings)
# ------------------------------------------------------------

KNOWNSTATE_VALID_SEVERITIES=" PASS INFO NOTICE WARN CRITICAL "
KNOWNSTATE_CONTRACT_LOADED=0
declare -A KNOWNSTATE_VALID_IDS=()

knownstate_load_contract() {
    KNOWNSTATE_CONTRACT_LOADED=0

    if [[ ! -f "$KNOWNSTATE_FINDINGS_ENGINE" ]] || ! command_exists python3; then
        return 0
    fi

    if [[ ! -f "$KNOWNSTATE_CATALOG_FILE" ]]; then
        return 0
    fi

    local id_output
    if ! id_output=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" \
        list-finding-ids "$KNOWNSTATE_CATALOG_FILE" 2>/dev/null); then
        return 0
    fi

    if [[ -z "$id_output" ]]; then
        return 0
    fi

    local id
    while IFS= read -r id; do
        if [[ -n "$id" ]]; then
            KNOWNSTATE_VALID_IDS["$id"]=1
        fi
    done <<< "$id_output"

    KNOWNSTATE_CONTRACT_LOADED=1
}

init_findings() {
    local module_name="${1:-unknown}"
    KNOWNSTATE_ACTIVE_MODULE="$module_name"
    knownstate_load_contract

    if [[ -n "${KNOWNSTATE_SHARED_FINDINGS_FILE:-}" ]]; then
        KNOWNSTATE_FINDINGS_FILE="$KNOWNSTATE_SHARED_FINDINGS_FILE"
        KNOWNSTATE_OWNS_FINDINGS_FILE=0
    else
        KNOWNSTATE_FINDINGS_FILE=$(mktemp "/tmp/knownstate_findings_${module_name}.XXXXXX")
        KNOWNSTATE_OWNS_FINDINGS_FILE=1
    fi
}

record_finding() {
    local severity="${1:-INFO}"
    local finding_id="${2:-KNOWNSTATE_UNCLASSIFIED}"
    local message="${3:-}"
    local evidence="${4:-}"
    local context="${5:-}"

    # Fail loudly instead of silently recording invalid contract values.
    case "$KNOWNSTATE_VALID_SEVERITIES" in
        *" $severity "*)
            ;;
        *)
            error "Invalid finding severity '$severity' in module '${KNOWNSTATE_ACTIVE_MODULE:-unknown}' (allowed: PASS INFO NOTICE WARN CRITICAL)"
            return 2
            ;;
    esac

    if (( KNOWNSTATE_CONTRACT_LOADED == 1 )) \
        && [[ -z "${KNOWNSTATE_VALID_IDS[$finding_id]:-}" ]]; then
        error "Unregistered finding ID '$finding_id' in module '${KNOWNSTATE_ACTIVE_MODULE:-unknown}' (register it in config/diagnostic_catalog.json)"
        return 2
    fi

    [[ -z "$KNOWNSTATE_FINDINGS_FILE" ]] && return 0

    local clean_msg clean_ev clean_ctx
    clean_msg=$(printf '%s' "$message" | tr '\t\r' '  ' | sed ':a;N;$!ba;s/\n/\\n/g')
    clean_ev=$(printf '%s' "$evidence" | tr '\t\r' '  ' | sed ':a;N;$!ba;s/\n/\\n/g')
    clean_ctx=$(printf '%s' "$context" | tr '\t\r\n' '   ')

    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$(timestamp)" \
        "${KNOWNSTATE_ACTIVE_MODULE:-unknown}" \
        "$severity" \
        "$finding_id" \
        "$clean_msg" \
        "$clean_ev" \
        "$clean_ctx" >> "$KNOWNSTATE_FINDINGS_FILE"
}

finalize_findings() {
    [[ -z "$KNOWNSTATE_FINDINGS_FILE" ]] && return 0

    if (( KNOWNSTATE_OWNS_FINDINGS_FILE == 1 )); then
        if [[ -f "$KNOWNSTATE_FINDINGS_ENGINE" ]] && command_exists python3; then
            python3 "$KNOWNSTATE_FINDINGS_ENGINE" render-module \
                "$KNOWNSTATE_FINDINGS_FILE" \
                "$KNOWNSTATE_CATALOG_FILE"
        fi
        rm -f -- "$KNOWNSTATE_FINDINGS_FILE"
        KNOWNSTATE_FINDINGS_FILE=""
    fi
}
```

---

## scripts/install.sh

- **Path:** `scripts/install.sh` | **Language:** bash | **Lines:** 300
- **Summary:** Unprivileged User Installer — Installs a ~/.local/bin/knownstate symlink, a sysmaint compatibility alias, and best-effort bash-completion links without changing shell profiles.

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Unprivileged User Installer
# File: scripts/install.sh
# Version: 0.9.0
# Installs a ~/.local/bin/knownstate symlink, a sysmaint
# compatibility alias, and best-effort bash-completion links
# without changing shell profiles.
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"

BIN_DIR="${HOME}/.local/bin"
KNOWNSTATE_LINK="${BIN_DIR}/knownstate"
ALIAS_LINK="${BIN_DIR}/sysmaint"
COMPLETION_SOURCE="${KNOWNSTATE_ROOT}/scripts/knownstate-completion.bash"
OLD_COMPLETION_SOURCE="${KNOWNSTATE_ROOT}/scripts/sysmaint-completion.bash"
COMPLETION_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/bash-completion/completions"
COMPLETION_LINK="${COMPLETION_DIR}/knownstate"
COMPLETION_ALIAS_LINK="${COMPLETION_DIR}/sysmaint"

show_help() {
    cat <<'HELP'
KNOWNSTATE UNPRIVILEGED INSTALLER

Usage:
    scripts/install.sh
    scripts/install.sh --uninstall
    scripts/install.sh --help

Installs a symlink at ~/.local/bin/knownstate pointing at this
checkout, plus a ~/.local/bin/sysmaint compatibility alias.
When ~/.local/bin is on PATH, run `knownstate help`; the old
`sysmaint` name still works. No root access or shell-profile
edits are performed. Bash-completion symlinks are added on a
best-effort basis for both names.
HELP
}

fail() {
    printf '[FAIL] %s\n' "$1" >&2
    exit 1
}

has_command() {
    command -v "$1" >/dev/null 2>&1
}

check_required_tools() {
    local missing=()

    for tool in python3 readlink mkdir ln rm; do
        has_command "$tool" || missing+=("$tool")
    done

    if (( ${#missing[@]} > 0 )); then
        fail "Required tools are missing: ${missing[*]}"
    fi
}

report_optional_tools() {
    local missing=()
    local tool

    for tool in systemctl journalctl ss ip sensors smartctl notify-send \
        tar gzip sha256sum findmnt dpkg-query apt-get; do
        has_command "$tool" || missing+=("$tool")
    done

    if (( ${#missing[@]} > 0 )); then
        printf '[INFO] Optional tools not found: %s\n' "${missing[*]}"
        printf '[INFO] Audits that need them will skip cleanly or report INFO.\n'
    fi
}

install_completion_link() {
    local link="$1" target

    [[ -f "$COMPLETION_SOURCE" ]] || return 0

    if [[ -L "$link" ]]; then
        target=$(readlink -f -- "$link" 2>/dev/null || true)
        if [[ "$target" == "$COMPLETION_SOURCE" ]]; then
            return 0
        fi
        if [[ "$target" != "$OLD_COMPLETION_SOURCE" ]]; then
            warning "Leaving unrelated completion symlink in place: $link"
            return 0
        fi
        # A pre-rename install points at the removed sysmaint source.
        # Replace that dangling link with the renamed completion file.
        rm -f -- "$link" || {
            warning "Unable to replace outdated completion symlink: $link"
            return 0
        }
    fi

    if [[ -e "$link" ]]; then
        warning "Leaving unrelated completion file in place: $link"
        return 0
    fi

    if ln -s "$COMPLETION_SOURCE" "$link" 2>/dev/null; then
        success "Installed bash completion: $link"
    else
        warning "Unable to install bash completion: $link"
    fi
}

install_completion() {
    [[ -f "$COMPLETION_SOURCE" ]] || return 0

    if ! mkdir -p "$COMPLETION_DIR" 2>/dev/null; then
        warning "Unable to create completion directory: $COMPLETION_DIR"
        return 0
    fi

    install_completion_link "$COMPLETION_LINK"
    install_completion_link "$COMPLETION_ALIAS_LINK"
}

install_alias() {
    local target

    if [[ -L "$ALIAS_LINK" ]]; then
        target=$(readlink -- "$ALIAS_LINK" 2>/dev/null || true)
        if [[ "$target" == "$KNOWNSTATE_ROOT/knownstate" ]]; then
            success "Already installed: $ALIAS_LINK"
            return 0
        fi
        if [[ "$target" == "$KNOWNSTATE_ROOT/sysmaint" ]]; then
            rm -f -- "$ALIAS_LINK"
        else
            warning "Leaving unrelated alias link in place: $ALIAS_LINK"
            return 0
        fi
    elif [[ -e "$ALIAS_LINK" ]]; then
        warning "Leaving unrelated alias file in place: $ALIAS_LINK"
        return 0
    fi

    if ln -s "$KNOWNSTATE_ROOT/knownstate" "$ALIAS_LINK" 2>/dev/null; then
        success "Installed compatibility alias: $ALIAS_LINK"
    else
        warning "Unable to install compatibility alias: $ALIAS_LINK"
    fi
}

install_knownstate() {
    local target

    [[ -x "$KNOWNSTATE_ROOT/knownstate" ]] \
        || fail "Entrypoint is not executable: $KNOWNSTATE_ROOT/knownstate"

    if [[ -L "$KNOWNSTATE_LINK" ]]; then
        target=$(readlink -f -- "$KNOWNSTATE_LINK" 2>/dev/null || true)
        if [[ "$target" == "$KNOWNSTATE_ROOT/knownstate" ]]; then
            success "Already installed: $KNOWNSTATE_LINK"
            install_completion
            install_alias
            return 0
        fi
        fail "Refusing to replace unrelated symlink: $KNOWNSTATE_LINK"
    fi

    if [[ -e "$KNOWNSTATE_LINK" ]]; then
        fail "Refusing to replace existing file: $KNOWNSTATE_LINK"
    fi

    mkdir -p "$BIN_DIR" || fail "Unable to create $BIN_DIR"
    ln -s "$KNOWNSTATE_ROOT/knownstate" "$KNOWNSTATE_LINK" \
        || fail "Unable to create $KNOWNSTATE_LINK"

    success "Installed $KNOWNSTATE_LINK"
    install_completion
    install_alias
    return 0
}

remove_completion_link() {
    local link="$1" target

    if [[ -L "$link" ]]; then
        target=$(readlink -f -- "$link" 2>/dev/null || true)
        if [[ "$target" == "$COMPLETION_SOURCE" \
            || "$target" == "$OLD_COMPLETION_SOURCE" ]]; then
            rm -f -- "$link"
            success "Removed bash completion: $link"
        else
            warning "Leaving unrelated completion symlink in place: $link"
        fi
    elif [[ -e "$link" ]]; then
        warning "Leaving unrelated completion file in place: $link"
    fi
}

remove_completion() {
    remove_completion_link "$COMPLETION_LINK"
    remove_completion_link "$COMPLETION_ALIAS_LINK"
}

remove_alias() {
    local target

    if [[ -L "$ALIAS_LINK" ]]; then
        target=$(readlink -- "$ALIAS_LINK" 2>/dev/null || true)
        if [[ "$target" == "$KNOWNSTATE_ROOT/knownstate" \
            || "$target" == "$KNOWNSTATE_ROOT/sysmaint" ]]; then
            rm -f -- "$ALIAS_LINK"
            success "Removed $ALIAS_LINK"
        else
            warning "Leaving unrelated alias link in place: $ALIAS_LINK"
        fi
    elif [[ -e "$ALIAS_LINK" ]]; then
        warning "Leaving unrelated alias file in place: $ALIAS_LINK"
    fi
}

uninstall_knownstate() {
    local target

    remove_completion

    if [[ -L "$KNOWNSTATE_LINK" ]]; then
        target=$(readlink -f -- "$KNOWNSTATE_LINK" 2>/dev/null || true)
        if [[ "$target" != "$KNOWNSTATE_ROOT/knownstate" ]]; then
            fail "Refusing to remove unrelated symlink: $KNOWNSTATE_LINK"
        fi
        rm -f -- "$KNOWNSTATE_LINK"
        success "Removed $KNOWNSTATE_LINK"
    elif [[ -e "$KNOWNSTATE_LINK" ]]; then
        fail "Refusing to remove regular file: $KNOWNSTATE_LINK"
    else
        notice "No knownstate symlink is installed at $KNOWNSTATE_LINK"
    fi

    remove_alias
    return 0
}

if (( $# > 1 )); then
    printf '[FAIL] Unexpected installer arguments: %s\n' "${*:2}" >&2
    show_help >&2
    exit 2
fi

action="${1:-install}"

case "$action" in
    --help|-h)
        show_help
        exit 0
        ;;
    --uninstall)
        if [[ ! -f "$KNOWNSTATE_ROOT/lib/common.sh" ]]; then
            fail "Shared library not found: $KNOWNSTATE_ROOT/lib/common.sh"
        fi
        # shellcheck disable=SC1090
        source "$KNOWNSTATE_ROOT/lib/common.sh"
        uninstall_knownstate
        exit $?
        ;;
    install)
        ;;
    *)
        printf '[FAIL] Unknown installer option: %s\n' "$action" >&2
        show_help >&2
        exit 2
        ;;
esac

check_required_tools
report_optional_tools

if [[ ! -f "$KNOWNSTATE_ROOT/lib/common.sh" ]]; then
    fail "Shared library not found: $KNOWNSTATE_ROOT/lib/common.sh"
fi

# shellcheck disable=SC1090
source "$KNOWNSTATE_ROOT/lib/common.sh"
KNOWNSTATE_ROOT="$KNOWNSTATE_ROOT"

install_knownstate

case ":${PATH}:" in
    *":${BIN_DIR}:"*)
        ;;
    *)
        warning "${BIN_DIR} is not on PATH. Add this to your shell profile:"
        printf '  export PATH="%s:$PATH"\n' "$BIN_DIR"
        ;;
esac

knownstate_init
success "Run 'knownstate help' to get started. 'sysmaint' still works as an alias."
```

---

## scripts/knownstate-completion.bash

- **Path:** `scripts/knownstate-completion.bash` | **Language:** bash | **Lines:** 96
- **Summary:** Bash Completion — Static completion only: no filesystem scans or command execution. Source this file, or let bash-completion load the installed symlink.

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Bash Completion
# File: scripts/knownstate-completion.bash
# Version: 0.9.0
# Static completion only: no filesystem scans or command execution.
# Source this file, or let bash-completion load the installed symlink.
# ============================================================

_knownstate() {
    local cur prev commands reports actions
    local timer_actions backup_actions maintenance_actions

    COMPREPLY=()
    cur="${COMP_WORDS[COMP_CWORD]}"
    prev="${COMP_WORDS[COMP_CWORD-1]}"

    commands="help version test selftest health boot network storage \
hardware duplicates backup security packages diagnostics doctor tour \
whats-new timer maintenance log overview trends changes investigate \
resolve bundle"
    reports="overview health boot network storage security packages \
maintenance hardware duplicates"
    timer_actions="status enable disable interval reset notify help"
    backup_actions="help inspect create list verify test-restore"
    maintenance_actions="audit clean-cache autoremove journal-clean temp-clean \
clean-reports update-index upgrade help"

    case "$prev" in
        timer)
            if (( COMP_CWORD == 2 )); then
                COMPREPLY=( $(compgen -W "$timer_actions" -- "$cur") )
                return 0
            fi
            ;;
        enable|disable|interval|reset)
            COMPREPLY=( $(compgen -W "$reports" -- "$cur") )
            return 0
            ;;
        notify)
            COMPREPLY=( $(compgen -W "on off status" -- "$cur") )
            return 0
            ;;
        backup)
            if (( COMP_CWORD == 2 )); then
                COMPREPLY=( $(compgen -W "$backup_actions" -- "$cur") )
                return 0
            fi
            ;;
        maintenance)
            if (( COMP_CWORD == 2 )); then
                COMPREPLY=( $(compgen -W "$maintenance_actions --json --full --quiet --notify" -- "$cur") )
                return 0
            fi
            ;;
        overview)
            COMPREPLY=( $(compgen -W "diff run help" -- "$cur") )
            return 0
            ;;
        doctor)
            COMPREPLY=( $(compgen -W "help" -- "$cur") )
            return 0
            ;;
        tour)
            COMPREPLY=( $(compgen -W "--non-interactive --step 1 2 3 help" -- "$cur") )
            return 0
            ;;
        whats-new)
            COMPREPLY=( $(compgen -W "--all --check help" -- "$cur") )
            return 0
            ;;
        bundle)
            COMPREPLY=( $(compgen -W "--output help" -- "$cur") )
            return 0
            ;;
        resolve)
            COMPREPLY=( $(compgen -W "help" -- "$cur") )
            return 0
            ;;
        duplicates)
            COMPREPLY=( $(compgen -W "--clean --progress --full --quiet --notify help" -- "$cur") )
            return 0
            ;;
        health|boot|network|storage|hardware|security|packages|diagnostics|investigate)
            COMPREPLY=( $(compgen -W "--json --full --quiet --notify help" -- "$cur") )
            return 0
            ;;
    esac

    COMPREPLY=( $(compgen -W "$commands" -- "$cur") )
    return 0
}

complete -F _knownstate knownstate
complete -F _knownstate sysmaint
```

---

## scripts/sync_md_mirror.sh

- **Path:** `scripts/sync_md_mirror.sh` | **Language:** bash | **Lines:** 628
- **Summary:** Agent-Readable Markdown Mirror & Tree Sync — Groups tracked shell, Python, JSON, config, markdown and docs files (plus the knownstate entrypoint and the repository tree) into logical, agent-readable Markdown bundles under Knownstate_md/, prunes stale bundles, and regenerates docs/Knownstate_Tree.txt. Volatile runtime artifacts (snapshots/, reports/, logs/, backups/) and config/local.conf are never mirrored, so audit runs and host overrides cannot cause drift or publish host values. GitHub source tarballs and zip downloads carry no .git directory; those extracts are enumerated from the filesystem with the same extension filter and ignore rules, so the bundles and tree stay byte-identical to a Git checkout.

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Agent-Readable Markdown Mirror & Tree Sync
# File: scripts/sync_md_mirror.sh
# Version: 0.9.0
# Groups tracked shell, Python, JSON, config, markdown and docs
# files (plus the knownstate entrypoint and the repository tree)
# into logical, agent-readable Markdown bundles under
# Knownstate_md/, prunes stale bundles, and regenerates
# docs/Knownstate_Tree.txt.
# Volatile runtime artifacts (snapshots/, reports/, logs/,
# backups/) and config/local.conf are never mirrored, so audit
# runs and host overrides cannot cause drift or publish host
# values.
# GitHub source tarballs and zip downloads carry no .git directory;
# those extracts are enumerated from the filesystem with the same
# extension filter and ignore rules, so the bundles and tree stay
# byte-identical to a Git checkout.
# Usage: scripts/sync_md_mirror.sh [--check]
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"

# The tree header is the project name, not the checkout directory name, so
# `--check` stays stable in a renamed clone, a GitHub release tarball extract,
# or any other directory outside $HOME/Knownstate.
REPO_NAME="Knownstate"

MIRROR_DIR="$KNOWNSTATE_ROOT/Knownstate_md"
TREE_FILE="$KNOWNSTATE_ROOT/docs/Knownstate_Tree.txt"

# Created on demand at runtime; named here so the committed tree is
# identical before and after the first audit run on a fresh checkout.
RUNTIME_DIRS=(backups logs reports snapshots)

# Mirrored file types (the knownstate entrypoint and the generated repository
# tree are matched by name).
MIRROR_SUFFIXES=(sh bash py json conf md)

# The single owner of the ignore rules. A GitHub source tarball or zip
# download carries no .gitignore, so the filesystem fallback filters with this
# expression; a checkout applies the same rules to its tracked set so both
# enumerations describe exactly one repository. Runtime state, generated
# mirror bundles, and local agent state are excluded, and config/local.conf is
# excluded anywhere because it holds host-specific values that must never be
# published.
IGNORED_PATHS='^(\.git|\.agents|\.freebuff|snapshots|reports|logs|backups|Knownstate_md)(/|$)|(^|/)__pycache__/|(\.pyc|\.o|\.log|\.DS_Store)$|(^|/)config/local\.conf$'

CHECK_ONLY=0

if (( $# > 1 )); then
    printf 'Usage: %s [--check]\n' "$0" >&2
    exit 2
fi

case "${1:-}" in
    "")
        ;;
    --check)
        CHECK_ONLY=1
        ;;
    *)
        printf 'Usage: %s [--check]\n' "$0" >&2
        exit 2
        ;;
esac

source "$KNOWNSTATE_ROOT/lib/common.sh"

# True only when KNOWNSTATE_ROOT *is* the work-tree top level. A source extract
# nested inside an unrelated repository still answers `--is-inside-work-tree`,
# but its empty `git ls-files` would prune every bundle.
is_git_work_tree() {
    local toplevel

    toplevel=$(git -C "$KNOWNSTATE_ROOT" rev-parse --show-toplevel 2>/dev/null) || return 1
    [[ -n "$toplevel" ]] || return 1
    [[ "$toplevel" == "$(cd -- "$KNOWNSTATE_ROOT" && pwd -P)" ]]
}

# Prints every path the mirror and tree may consider, NUL-separated and
# relative to the root. This is the only enumeration: Git checkouts use the
# tracked set, while a GitHub tarball/zip extract has no metadata and is read
# from the filesystem. Both sources then pass through the same filters below.
enumerate_repository_files() {
    if is_git_work_tree; then
        git -C "$KNOWNSTATE_ROOT" ls-files -z
    else
        (cd -- "$KNOWNSTATE_ROOT" && find . -type f -print0 2>/dev/null)
    fi
}

# Applies the ignore rules and skips paths that are not present in the working
# tree, so a deletion still staged in Git cannot become a mirror source. The
# generated repository tree is always kept so a fresh sync can rebuild it.
list_repository_files() {
    local relative

    while IFS= read -r -d '' relative; do
        relative="${relative#./}"
        [[ "$relative" =~ $IGNORED_PATHS ]] && continue
        if [[ "$relative" != "docs/Knownstate_Tree.txt" \
            && ! -f "$KNOWNSTATE_ROOT/$relative" ]]; then
            continue
        fi
        printf '%s\0' "$relative"
    done < <(enumerate_repository_files)
}

# The mirror covers shell, Python, JSON, config and markdown files plus the
# extensionless knownstate entrypoint and the generated repository tree.
is_mirror_source() {
    local relative="$1" name suffix

    if [[ "$relative" == "knownstate" || "$relative" == "docs/Knownstate_Tree.txt" ]]; then
        return 0
    fi

    name="${relative##*/}"
    for suffix in "${MIRROR_SUFFIXES[@]}"; do
        if [[ "$name" == *".$suffix" ]]; then
            return 0
        fi
    done

    return 1
}

collect_mirror_sources() {
    local relative found_tree=0 found_script=0

    while IFS= read -r -d '' relative; do
        if ! is_mirror_source "$relative"; then
            continue
        fi
        printf '%s\0' "$relative"
        if [[ "$relative" == "docs/Knownstate_Tree.txt" ]]; then
            found_tree=1
        fi
        if [[ "$relative" == "scripts/sync_md_mirror.sh" ]]; then
            found_script=1
        fi
    done < <(list_repository_files)

    if (( ! found_tree )); then
        printf '%s\0' "docs/Knownstate_Tree.txt"
    fi
    if (( ! found_script )); then
        printf '%s\0' "scripts/sync_md_mirror.sh"
    fi
}

section "KNOWNSTATE Agent-Readable Markdown Mirror & Tree Sync"

if ! is_git_work_tree; then
    info "Git metadata unavailable; enumerating the extracted source tree"
fi

TMP_ROOT=$(mktemp -d "/tmp/knownstate_md_mirror.XXXXXX") || {
    error "Unable to create a temporary working directory"
    exit 1
}
trap 'rm -rf -- "$TMP_ROOT"' EXIT

REPO_LIST="$TMP_ROOT/repository_files.nul"
SOURCE_LIST="$TMP_ROOT/mirror_sources.nul"
OUT_DIR="$TMP_ROOT/out"
mkdir -p "$OUT_DIR"

list_repository_files > "$REPO_LIST"
collect_mirror_sources > "$SOURCE_LIST"

VERSION=$(sed -n 's/^KNOWNSTATE_VERSION="\([^"]*\)".*/\1/p' "$KNOWNSTATE_ROOT/knownstate" | head -n 1)
VERSION="${VERSION:-0.9.0}"

if ! python3 - "$KNOWNSTATE_ROOT" "$REPO_LIST" "$SOURCE_LIST" "$OUT_DIR" \
    "$REPO_NAME" "$VERSION" "${RUNTIME_DIRS[@]}" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
repo_list_path = Path(sys.argv[2])
source_list_path = Path(sys.argv[3])
out_dir = Path(sys.argv[4])
repo_name = sys.argv[5]
version = sys.argv[6]
runtime_dirs = sys.argv[7:]


def read_nul(path):
    return [
        entry.decode("utf-8")
        for entry in path.read_bytes().split(b"\0")
        if entry
    ]


repo_files = read_nul(repo_list_path)
sources = read_nul(source_list_path)
source_set = set(sources)

BUCKETS = [
    (
        "01_project_docs.md",
        "Project Docs",
        [
            "README.md",
            "GETTING_STARTED.md",
            "CHANGELOG.md",
            "AGENTS.md",
            "PROGRESS.md",
            "docs/Knownstate_Tree.txt",
        ],
        True,
    ),
    (
        "02_cli_and_core_lib.md",
        "CLI and Core Library",
        ["knownstate", "lib/common.sh", "scripts/*"],
        False,
    ),
    (
        "03_config_and_catalog.md",
        "Configuration and Catalog",
        ["config/settings.conf", "config/diagnostic_catalog.json"],
        False,
    ),
    (
        "04_python_engines.md",
        "Python Engines",
        ["lib/*.py"],
        False,
    ),
    (
        "05_health_boot_hardware.md",
        "Health, Boot, and Hardware Modules",
        ["modules/health/*", "modules/boot/*", "modules/hardware/*"],
        False,
    ),
    (
        "06_network_and_security.md",
        "Network and Security Modules",
        ["modules/network/*", "modules/security/*"],
        False,
    ),
    (
        "07_storage_and_packages.md",
        "Storage and Packages Modules",
        ["modules/storage/*", "modules/packages/*"],
        False,
    ),
    (
        "08_maintenance_and_backup.md",
        "Maintenance and Backup Modules",
        ["modules/maintenance/*", "modules/backup/*"],
        False,
    ),
    (
        "09_reporting_and_ux.md",
        "Reporting and User Experience Modules",
        [
            "modules/overview/*",
            "modules/diagnostics/*",
            "modules/investigate/*",
            "modules/resolve/*",
            "modules/bundle/*",
            "modules/timers/*",
            "modules/tour/*",
            "modules/whats_new/*",
        ],
        False,
    ),
    (
        "10_tests_and_ci.md",
        "Tests and CI",
        ["modules/selftest/*", "tests/*", ".github/**/*"],
        False,
    ),
]


def pattern_matches(rel, pattern):
    if pattern.endswith("/**/*"):
        return rel.startswith(pattern[:-5] + "/")
    if "/*." in pattern:
        prefix, _, extension = pattern.rpartition("/*.")
        if not rel.startswith(prefix + "/"):
            return False
        rest = rel[len(prefix) + 1:]
        return "/" not in rest and rest.endswith("." + extension)
    if pattern.endswith("/*"):
        prefix = pattern[:-1]
        if not rel.startswith(prefix):
            return False
        return "/" not in rel[len(prefix):]
    return rel == pattern


assigned = set()
buckets = []
for filename, title, patterns, ordered in BUCKETS:
    if ordered:
        members = [pattern for pattern in patterns if pattern in source_set]
    else:
        members = [
            rel
            for rel in sorted(sources)
            if rel not in assigned
            and any(pattern_matches(rel, pattern) for pattern in patterns)
        ]
    assigned.update(members)
    if members:
        buckets.append((filename, title, members))

remaining = sorted(rel for rel in sources if rel not in assigned)
if remaining:
    buckets.append(("11_other_sources.md", "Other Sources", remaining))


def slug(rel):
    text = rel.lower()
    text = re.sub(r"[^\w\s-]", "", text)
    text = re.sub(r"\s+", "-", text)
    return text


def language_for(rel):
    name = rel.rsplit("/", 1)[-1]
    if rel == "knownstate" or name.endswith((".sh", ".bash")):
        return "bash"
    if name.endswith(".py"):
        return "python"
    if name.endswith(".json"):
        return "json"
    if name.endswith(".conf"):
        return "ini"
    if name.endswith(".md"):
        return "markdown"
    return "text"


META_PREFIXES = (
    "file:",
    "version:",
    "usage:",
    "requires:",
    "copyright",
    "license",
    "spdx",
)


def header_summary(text, rel):
    lines = text.splitlines()
    if language_for(rel) == "markdown":
        for line in lines:
            stripped = line.strip()
            if not stripped:
                continue
            if stripped.startswith("#"):
                return stripped.lstrip("#").strip()
            return ""
        return ""

    index = 1 if lines and lines[0].startswith("#!") else 0
    block = []
    started = False
    for line in lines[index:]:
        stripped = line.strip()
        if not stripped:
            if started:
                break
            continue
        if not stripped.startswith("#"):
            break
        started = True
        block.append(stripped[1:].strip())

    parts = []
    for entry in block:
        if not entry or re.fullmatch(r"[=\-+_*]{3,}", entry):
            continue
        if any(entry.lower().startswith(prefix) for prefix in META_PREFIXES):
            continue
        match = re.match(r"^KNOWNSTATE\s+-\s+(.+)$", entry)
        if match:
            entry = match.group(1)
        parts.append(entry)

    if not parts:
        return ""
    title = parts[0].rstrip(".")
    description = " ".join(parts[1:]).strip()
    if not description:
        return title
    return title + " — " + description


class Node:
    __slots__ = ("dirs", "files")

    def __init__(self):
        self.dirs = {}
        self.files = set()


tree = Node()


def add_tree_file(entry):
    parts = entry.split("/")
    node = tree
    for part in parts[:-1]:
        node = node.dirs.setdefault(part, Node())
    node.files.add(parts[-1])


def add_tree_dir(entry):
    node = tree
    for part in entry.rstrip("/").split("/"):
        node = node.dirs.setdefault(part, Node())


tree_files = set(repo_files)
tree_files.add("docs/Knownstate_Tree.txt")
tree_files.add("scripts/sync_md_mirror.sh")
for filename, _title, _members in buckets:
    tree_files.add("Knownstate_md/" + filename)

for entry in sorted(tree_files):
    add_tree_file(entry)
for directory in runtime_dirs:
    add_tree_dir(directory)


def render_node(node, prefix, lines):
    names = sorted([*node.dirs, *node.files])
    for index, name in enumerate(names):
        leaf = index == len(names) - 1
        branch = "└── " if leaf else "├── "
        if name in node.files:
            lines.append(f"{prefix}{branch}{name}")
        else:
            lines.append(f"{prefix}{branch}{name}/")
            render_node(node.dirs[name], prefix + ("    " if leaf else "│   "), lines)


def count_node(node):
    directories = len(node.dirs)
    files = len(node.files)
    for child in node.dirs.values():
        child_dirs, child_files = count_node(child)
        directories += child_dirs
        files += child_files
    return directories, files


tree_lines = [repo_name]
render_node(tree, "", tree_lines)
directory_count, file_count = count_node(tree)
tree_lines.append("")
tree_lines.append(f"{directory_count} directories, {file_count} files")
tree_text = "\n".join(tree_lines) + "\n"


def fence_for(content, lang):
    longest = 0
    for match in re.finditer(r"`+", content):
        longest = max(longest, len(match.group(0)))
    minimum = 4 if lang == "markdown" else 3
    return "`" * max(minimum, longest + 1)


def render_bundle(filename, title, members):
    lines = [
        f"# Knownstate Agent Mirror — {title}",
        "",
        f"- **Bundle:** `{filename}`",
        f"- **Knownstate Version:** `{version}`",
        f"- **Included Files:** {len(members)}",
        "",
        "## Table of Contents",
        "",
    ]
    for rel in members:
        lines.append(f"- [{rel}](#{slug(rel)})")

    text = "\n".join(lines) + "\n"
    for rel in members:
        if rel == "docs/Knownstate_Tree.txt":
            content = tree_text
        else:
            content = (root / rel).read_text(encoding="utf-8", errors="replace")
        if not content.endswith("\n"):
            content += "\n"
        lang = language_for(rel)
        fence = fence_for(content, lang)

        section_text = "---\n\n"
        section_text += f"## {rel}\n\n"
        section_text += (
            f"- **Path:** `{rel}` | **Language:** {lang} | "
            f"**Lines:** {len(content.splitlines())}\n"
        )
        summary = header_summary(content, rel)
        if summary:
            section_text += f"- **Summary:** {summary}\n"
        section_text += f"\n{fence}{lang}\n"
        section_text += content
        section_text += f"{fence}\n\n"
        text += section_text

    return text.rstrip("\n") + "\n"


md_dir = out_dir / "md"
md_dir.mkdir(parents=True, exist_ok=True)
(out_dir / "Knownstate_Tree.txt").write_text(tree_text, encoding="utf-8")

expected_bundles = []
for filename, title, members in buckets:
    (md_dir / filename).write_text(
        render_bundle(filename, title, members), encoding="utf-8"
    )
    expected_bundles.append(filename)

(out_dir / "bundles.txt").write_text(
    "\n".join(expected_bundles) + "\n", encoding="utf-8"
)
PY
then
    error "Unable to render the Markdown mirror bundles or repository tree"
    exit 1
fi

SOURCE_COUNT=0
while IFS= read -r -d '' _; do
    SOURCE_COUNT=$((SOURCE_COUNT + 1))
done < "$SOURCE_LIST"
BUNDLE_COUNT=$(wc -l < "$OUT_DIR/bundles.txt" | tr -d ' ')

if (( CHECK_ONLY )); then
    info "Checking ${SOURCE_COUNT} tracked source files grouped into ${BUNDLE_COUNT} Markdown bundles (--check)"
else
    info "Grouping ${SOURCE_COUNT} tracked source files into ${BUNDLE_COUNT} Markdown bundles in Knownstate_md/"
    mkdir -p "$KNOWNSTATE_ROOT/docs" "$MIRROR_DIR"
fi

status=0

if cmp -s "$OUT_DIR/Knownstate_Tree.txt" "$TREE_FILE"; then
    (( CHECK_ONLY )) || success "Regenerated docs/Knownstate_Tree.txt"
elif (( CHECK_ONLY )); then
    error "Tree drift: docs/Knownstate_Tree.txt is out of date"
    status=1
else
    if cp -- "$OUT_DIR/Knownstate_Tree.txt" "$TREE_FILE"; then
        success "Regenerated docs/Knownstate_Tree.txt"
    else
        error "Unable to write docs/Knownstate_Tree.txt"
        status=1
    fi
fi

UPDATED_BUNDLES=0
UNCHANGED_BUNDLES=0
PRUNED_BUNDLES=0

while IFS= read -r bundle; do
    [[ -n "$bundle" ]] || continue
    target="$MIRROR_DIR/$bundle"

    if [[ -f "$target" ]] && cmp -s "$OUT_DIR/md/$bundle" "$target"; then
        UNCHANGED_BUNDLES=$((UNCHANGED_BUNDLES + 1))
        continue
    fi

    if (( CHECK_ONLY )); then
        error "Mirror drift: Knownstate_md/$bundle is out of date"
        status=1
        continue
    fi

    if cp -- "$OUT_DIR/md/$bundle" "$target"; then
        info "Updated Knownstate_md/$bundle"
        UPDATED_BUNDLES=$((UPDATED_BUNDLES + 1))
    else
        error "Unable to write Knownstate_md/$bundle"
        status=1
    fi
done < "$OUT_DIR/bundles.txt"

if [[ -d "$MIRROR_DIR" ]]; then
    for target in "$MIRROR_DIR"/*; do
        [[ -f "$target" ]] || continue
        name="${target##*/}"
        if grep -qxF "$name" "$OUT_DIR/bundles.txt"; then
            continue
        fi

        if (( CHECK_ONLY )); then
            error "Stale mirror: Knownstate_md/$name has no source in the current buckets"
            status=1
            continue
        fi

        rm -f -- "$target"
        notice "Pruned stale mirror: Knownstate_md/$name"
        PRUNED_BUNDLES=$((PRUNED_BUNDLES + 1))
    done
fi

if (( status != 0 )); then
    error "Markdown mirror or repository tree is stale (run bash scripts/sync_md_mirror.sh)"
    exit 1
fi

if (( CHECK_ONLY )); then
    success "Markdown mirror and repository tree are in sync (${BUNDLE_COUNT} bundles, ${SOURCE_COUNT} sources)"
else
    success "Mirror sync complete (${BUNDLE_COUNT} bundles, ${SOURCE_COUNT} sources, ${UPDATED_BUNDLES} updated, ${PRUNED_BUNDLES} pruned)"
fi
```
