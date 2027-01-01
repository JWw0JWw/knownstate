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
