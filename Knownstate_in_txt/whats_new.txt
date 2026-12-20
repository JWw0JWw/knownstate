#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Release Notes & Opt-In Release Check
# File: modules/whats_new/whats_new.sh
# Version: 0.8.1
# Offline release notes by default; --check contacts GitHub once.
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

CHANGELOG_FILE="$KNOWNSTATE_ROOT/CHANGELOG.md"
KNOWNSTATE_VERSION="${KNOWNSTATE_VERSION:-0.8.1}"
WHATS_NEW_DEFAULT_URL="https://api.github.com/repos/JWw0JWw/knownstate/releases/latest"

show_help() {
    cat <<'HELP'
KNOWNSTATE WHAT'S NEW

Usage:
    knownstate whats-new
    knownstate whats-new --all
    knownstate whats-new --check
    knownstate whats-new help

Options:
    (none)            Show the latest release notes from CHANGELOG.md (offline)
    --all             Show the full CHANGELOG.md (offline)
    --check           Ask GitHub once for the latest release (3-second timeout)
    help, -h, --help  Show this help and exit

The default command never uses the network. --check contacts the GitHub
Releases API only when you explicitly ask for it. Offline tests can set
KNOWNSTATE_RELEASE_API_URL or KNOWNSTATE_WHATS_NEW_MOCK_JSON.

Exit codes:
    0  Notes shown, check completed, or help shown
    1  Missing changelog or failed release check
    2  Invalid usage
HELP
}

usage_error() {
    error "$1"
    info "Usage: knownstate whats-new [--all | --check | help]"
    exit 2
}

show_latest() {
    if [[ ! -f "$CHANGELOG_FILE" ]]; then
        error "CHANGELOG.md not found at: $CHANGELOG_FILE"
        return 1
    fi

    awk '
        /^## / { section += 1 }
        section == 1 { lines[++n] = $0 }
        section == 2 {
            while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--
            for (i = 1; i <= n; i++) print lines[i]
            exit
        }
        END {
            if (section == 1) {
                while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--
                for (i = 1; i <= n; i++) print lines[i]
            }
        }
    ' "$CHANGELOG_FILE"

    printf '\nUpdate an existing checkout: cd "%s" && git pull\n' "$KNOWNSTATE_ROOT"
}

show_all() {
    if [[ ! -f "$CHANGELOG_FILE" ]]; then
        error "CHANGELOG.md not found at: $CHANGELOG_FILE"
        return 1
    fi

    cat "$CHANGELOG_FILE"
}

check_release() {
    if ! command_exists python3; then
        error "Python 3 is required for knownstate whats-new --check."
        return 1
    fi

    python3 - "$KNOWNSTATE_VERSION" "$WHATS_NEW_DEFAULT_URL" <<'PY'
import json
import os
import re
import sys
import urllib.error
import urllib.request

local_raw = str(sys.argv[1]).strip()
default_url = sys.argv[2]
local = local_raw[1:] if local_raw[:1] in ("v", "V") else local_raw

mock_path = os.environ.get('KNOWNSTATE_WHATS_NEW_MOCK_JSON', '').strip()
api_url = os.environ.get('KNOWNSTATE_RELEASE_API_URL', '').strip() or default_url

if mock_path:
    try:
        with open(mock_path, "r", encoding="utf-8") as handle:
            payload = json.load(handle)
    except (OSError, ValueError) as exc:
        print(f"[FAIL] Could not read release mock JSON: {exc}", file=sys.stderr)
        sys.exit(1)
else:
    request = urllib.request.Request(
        api_url,
        headers={
            "Accept": "application/vnd.github+json",
            "User-Agent": "knownstate",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=3) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
        print(f"[WARN] Could not check for releases: {exc}", file=sys.stderr)
        sys.exit(1)

if not isinstance(payload, dict):
    print("[WARN] Release check returned an unexpected response.", file=sys.stderr)
    sys.exit(1)

tag = str(payload.get("tag_name") or payload.get("version") or "").strip()
latest = tag[1:] if tag[:1] in ("v", "V") else tag


def version_key(value):
    parts = [int(part) for part in re.findall(r"\d+", value)]
    if not parts:
        return None
    while len(parts) < 3:
        parts.append(0)
    return tuple(parts[:3])


local_key = version_key(local)
latest_key = version_key(latest)
if local_key is None or latest_key is None or not latest:
    print("[WARN] Release check returned no valid version.", file=sys.stderr)
    sys.exit(1)

if latest_key > local_key:
    print(f"[NOTICE] A newer release is available: v{latest} (you have v{local}).")
    release_url = str(payload.get("html_url") or "").strip()
    if release_url:
        print(f"[INFO] Release page: {release_url}")
else:
    print(f"[PASS] Knownstate is up to date (v{local}).")
PY
}

if (( $# > 1 )); then
    usage_error "Too many whats-new arguments."
fi

case "${1:-}" in
    "")
        show_latest
        ;;
    --all)
        show_all
        ;;
    --check)
        check_release
        ;;
    help|-h|--help)
        show_help
        ;;
    *)
        usage_error "Unknown whats-new argument: $1"
        ;;
esac
exit $?
