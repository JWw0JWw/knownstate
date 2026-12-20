#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Read-Only Onboarding Tour
# File: modules/tour/tour.sh
# Version: 0.8.1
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
