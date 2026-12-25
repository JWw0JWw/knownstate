#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Master System Overview Report
# File: modules/overview/overview.sh
# Version: 0.8.1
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
