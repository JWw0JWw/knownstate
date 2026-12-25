#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Sanitized Support Bundle
# File: modules/bundle/bundle.sh
# Version: 0.8.1
# Collects read-only diagnostics, redacts personal identifiers,
# and writes a reviewable support archive. Never prompts for sudo.
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

BUNDLE_ENGINE="$KNOWNSTATE_ROOT/lib/bundle_engine.py"
BUNDLE_TMP=""

cleanup_bundle() {
    if [[ -n "$BUNDLE_TMP" ]]; then
        rm -rf -- "$BUNDLE_TMP" || true
    fi
}
trap cleanup_bundle EXIT

show_help() {
    cat <<'HELP'
KNOWNSTATE SUPPORT BUNDLE

Usage:
    knownstate bundle
    knownstate bundle --output PATH
    knownstate bundle help

Collects read-only diagnostics into a compressed archive that you can
inspect before attaching to a GitHub issue or discussion:
    knownstate --version
    knownstate doctor
    knownstate timer status
    knownstate overview --json and its full saved report
    whitelisted settings from config/settings.conf and config/local.conf

Personal and host identifiers are replaced with stable tokens, and
MANIFEST.txt lists every included file and redaction rule.

Options:
    --output PATH       Write the archive to PATH (refuses to overwrite)
    help, -h, --help    Show this help and exit

Without --output, the archive is written to:
    reports/knownstate_bundle_<YYYYmmdd_HHMMSS>.tar.gz

The command is read-only for the system: it never prompts for sudo and
never edits configuration files.

Exit codes:
    0  Bundle created or help shown
    1  Collection or archive failure, including an existing output file
    2  Invalid usage
HELP
}

collect_command() {
    local name="$1"
    shift
    local status=0

    KNOWNSTATE_LAST_SEEN_FILE="$BUNDLE_TMP/.last_seen" \
        "$@" > "$collect/$name" 2>&1 || status=$?
    if (( status != 0 )); then
        printf '\n[command exited with status %s]\n' "$status" >> "$collect/$name"
    fi
}

bundle_usage_error() {
    error "$1"
    info "Usage: knownstate bundle [--output PATH]"
    exit 2
}

output_path=""
while (( $# > 0 )); do
    case "$1" in
        --output)
            if (( $# < 2 )) || [[ -z "${2:-}" ]]; then
                bundle_usage_error "--output requires a path."
            fi
            output_path="$2"
            shift 2
            ;;
        --output=*)
            output_path="${1#--output=}"
            if [[ -z "$output_path" ]]; then
                bundle_usage_error "--output requires a path."
            fi
            shift
            ;;
        help|-h|--help)
            show_help
            exit 0
            ;;
        *)
            bundle_usage_error "Unexpected bundle arguments: $*"
            ;;
    esac
done

if ! command_exists python3; then
    error "Python 3 is required to redact and package the support bundle."
    exit 1
fi

if [[ -n "$output_path" ]]; then
    if [[ -e "$output_path" || -L "$output_path" ]]; then
        error "Refusing to overwrite existing file: $output_path"
        exit 1
    fi
    output_dir=$(dirname -- "$output_path")
    if [[ ! -d "$output_dir" ]]; then
        mkdir -p -- "$output_dir" || {
            error "Could not create output directory: $output_dir"
            exit 1
        }
    fi
else
    reports_dir="${KNOWNSTATE_REPORTS_DIR:-$KNOWNSTATE_ROOT/reports}"
    mkdir -p -- "$reports_dir" || {
        error "Could not create reports directory: $reports_dir"
        exit 1
    }
    output_path="$reports_dir/knownstate_bundle_$(date '+%Y%m%d_%H%M%S').tar.gz"
    if [[ -e "$output_path" || -L "$output_path" ]]; then
        error "Refusing to overwrite existing file: $output_path"
        exit 1
    fi
fi

if ! BUNDLE_TMP=$(mktemp -d "${TMPDIR:-/tmp}/knownstate_bundle.XXXXXX"); then
    BUNDLE_TMP=""
    error "Could not create a temporary directory for the bundle."
    exit 1
fi

collect="$BUNDLE_TMP/collect"
if ! mkdir -p -- "$collect"; then
    error "Could not prepare the bundle workspace."
    exit 1
fi

collect_command "version.txt" \
    bash "$KNOWNSTATE_ROOT/knownstate" --version
collect_command "doctor.txt" \
    bash "$KNOWNSTATE_ROOT/knownstate" doctor
collect_command "timer_status.txt" \
    bash "$KNOWNSTATE_ROOT/knownstate" timer status

overview_status=0
KNOWNSTATE_LAST_SEEN_FILE="$BUNDLE_TMP/.last_seen" \
    bash "$KNOWNSTATE_ROOT/knownstate" overview --json \
    > "$collect/overview.json" 2> "$BUNDLE_TMP/overview.stderr" || overview_status=$?
if [[ ! -s "$collect/overview.json" ]]; then
    printf '{"error": "knownstate overview --json produced no output (exit %s)"}\n' \
        "$overview_status" > "$collect/overview.json"
fi

report_path=""
report_path=$(python3 - "$collect/overview.json" <<'PY' 2>/dev/null || true
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as handle:
        data = json.load(handle)
    print(data.get("report_path", ""))
except (OSError, ValueError):
    pass
PY
)
if [[ -n "$report_path" && -f "$report_path" ]]; then
    cp -- "$report_path" "$collect/overview_report.txt" 2>/dev/null || true
else
    latest_overview=$(ls -1t "${KNOWNSTATE_REPORTS_DIR:-$KNOWNSTATE_ROOT/reports}"/overview_*.txt 2>/dev/null | head -n 1 || true)
    if [[ -n "$latest_overview" && -f "$latest_overview" ]]; then
        cp -- "$latest_overview" "$collect/overview_report.txt" 2>/dev/null || true
    fi
fi
if [[ ! -f "$collect/overview_report.txt" ]]; then
    printf 'No full overview report was available.\n' > "$collect/overview_report.txt"
fi

settings_status=0
python3 "$BUNDLE_ENGINE" settings-whitelist "$KNOWNSTATE_CONFIG" \
    > "$collect/settings.txt" 2> "$BUNDLE_TMP/settings.stderr" || settings_status=$?
if (( settings_status != 0 )); then
    printf '(Could not read whitelisted settings from %s)\n' "$KNOWNSTATE_CONFIG" \
        > "$collect/settings.txt"
fi

if ! python3 "$BUNDLE_ENGINE" redact-dir "$collect"; then
    error "Could not redact the collected files; no bundle was written."
    exit 1
fi

files=(version.txt doctor.txt timer_status.txt overview.json overview_report.txt settings.txt)
bundle_version=$(sed -n 's/^Knownstate version //p' "$collect/version.txt" | head -n 1 || true)

{
    printf 'KNOWNSTATE SUPPORT BUNDLE MANIFEST\n'
    printf '==================================\n\n'
    printf 'Tool      : Knownstate %s\n' "${bundle_version:-unknown}"
    printf 'Generated : %s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
    printf 'Archive   : %s\n\n' "$(basename -- "$output_path")"
    printf 'Included files (inspect every file before sharing):\n'
    printf '  %-20s %s\n' "MANIFEST.txt" "(this file)"
    for file in "${files[@]}"; do
        if [[ -f "$collect/$file" ]]; then
            size=$(wc -c < "$collect/$file" | tr -d ' ')
            printf '  %-20s %s bytes\n' "$file" "$size"
        fi
    done
    cat <<'RULES'

Redaction applied to every collected file:
  $USER                              -> <USER>
  $HOME                              -> <HOME>
  hostname and FQDN                  -> <HOST>
  non-loopback IPv4/IPv6 addresses   -> <IP_N>
  MAC addresses                      -> <MAC_N>
  /dev/disk/by-uuid/* and UUIDs      -> <UUID_N>

Loopback addresses (127.0.0.0/8 and ::1) are kept. Numbered tokens are
stable within this bundle: the same value maps to the same token in every
file. No telemetry is sent; nothing is uploaded unless you attach this file.
RULES
} > "$collect/MANIFEST.txt"

if ! tar -czf "$BUNDLE_TMP/bundle.tar.gz" -C "$collect" \
    MANIFEST.txt "${files[@]}"; then
    error "Could not create the bundle archive."
    exit 1
fi

if [[ -e "$output_path" || -L "$output_path" ]]; then
    error "Refusing to overwrite existing file: $output_path"
    exit 1
fi

if ! mv -- "$BUNDLE_TMP/bundle.tar.gz" "$output_path"; then
    error "Could not write the bundle archive: $output_path"
    exit 1
fi

success "Support bundle written: $output_path"
info "Inspect it with: tar -xzf \"$output_path\" -O MANIFEST.txt"
info "Review every file before attaching it to an issue or discussion."
