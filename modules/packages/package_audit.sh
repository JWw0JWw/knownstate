#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Package Inventory & Database Audit Module
# File: modules/packages/package_audit.sh
# Version: 0.8.1
# Read-only package manager health and inventory audit
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

# Shared dpkg-query cache: populated once per module run and reused for
# both database-state checks and installed package counting.
DPKG_QUERY_OUTPUT=""
DPKG_QUERY_LOADED=0

load_dpkg_status() {
    if (( DPKG_QUERY_LOADED == 1 )); then
        return 0
    fi
    DPKG_QUERY_LOADED=1
    if command_exists dpkg-query; then
        DPKG_QUERY_OUTPUT=$(dpkg-query -f '${Status}\t${Package}\n' -W 2>/dev/null || true)
    fi
}

broken_dpkg_records() {
    load_dpkg_status
    [[ -n "$DPKG_QUERY_OUTPUT" ]] || return 0
    printf '%s\n' "$DPKG_QUERY_OUTPUT" |
        awk -F'\t' '$1 != "install ok installed" && $1 != "deinstall ok config-files" {print $0}'
}

count_installed_deb_packages() {
    load_dpkg_status
    [[ -n "$DPKG_QUERY_OUTPUT" ]] || { printf '0\n'; return 0; }
    printf '%s\n' "$DPKG_QUERY_OUTPUT" |
        awk -F'\t' '$1 == "install ok installed" {count++} END {print count + 0}'
}

# ------------------------------------------------------------
# Package database integrity (read-only, no root lock needed)
# ------------------------------------------------------------

check_package_database() {
    section "Package Database Integrity"

    if ! command_exists dpkg || ! command_exists dpkg-query; then
        info "APT/dpkg not available on this system."
        return
    fi

    local dpkg_audit=""
    local broken_pkgs=""
    local db_ok=1

    dpkg_audit=$(dpkg --audit 2>&1 || true)
    if [[ -n "$dpkg_audit" ]]; then
        warning "dpkg --audit reported incomplete or broken packages:"
        printf '%s\n' "$dpkg_audit"
        db_ok=0
    fi

    broken_pkgs=$(broken_dpkg_records)

    if [[ -n "$broken_pkgs" ]]; then
        warning "Packages in non-standard dpkg states detected:"
        printf '%s\n' "$broken_pkgs"
        db_ok=0
    fi

    if (( db_ok == 1 )); then
        success "Debian/APT package database is consistent."
        record_finding "PASS" "KNOWNSTATE_PACKAGE_DB_OK" \
            "Debian/APT package database is consistent" "" ""
    else
        record_finding "WARN" "KNOWNSTATE_PACKAGE_DB_ISSUE" \
            "Package database inconsistency or broken packages detected" \
            "dpkg --audit or dpkg-query reported non-installed states" ""
    fi
}

# ------------------------------------------------------------
# Held packages
# ------------------------------------------------------------

check_held_packages() {
    section "Held Packages"

    if ! command_exists apt-mark; then
        return
    fi

    local -a held=()
    mapfile -t held < <(apt-mark showhold 2>/dev/null)

    if (( ${#held[@]} == 0 )); then
        success "No packages are currently held back."
    else
        info "Held packages (${#held[@]}): ${held[*]}"
        record_finding "INFO" "KNOWNSTATE_PACKAGE_HELD" \
            "${#held[@]} package(s) are held back from upgrades: ${held[*]}" \
            "apt-mark showhold" ""
    fi
}

# ------------------------------------------------------------
# Installed package inventory
# ------------------------------------------------------------

check_package_inventory() {
    section "Installed Package Inventory"

    if command_exists dpkg-query; then
        local deb_count
        deb_count=$(count_installed_deb_packages)
        info "Installed DEB packages : $deb_count"
    fi

    if command_exists snap; then
        local snap_count
        snap_count=$(snap list 2>/dev/null | tail -n +2 | wc -l)
        info "Installed Snap packages: $snap_count"
    fi

    if command_exists flatpak; then
        local flatpak_count
        flatpak_count=$(flatpak list --app 2>/dev/null | wc -l)
        info "Installed Flatpak apps : $flatpak_count"
    fi
}

# ------------------------------------------------------------
# Main execution
# ------------------------------------------------------------

run_package_audit() {
    banner
    check_package_database
    check_held_packages
    check_package_inventory
}

# Tests source this module to exercise helpers without a full audit run.
if [[ -n "${KNOWNSTATE_PACKAGES_NO_AUTORUN:-}" ]]; then
    return 0 2>/dev/null || exit 0
fi

knownstate_parse_report_args "package" \
    "knownstate packages [--json|--full|--quiet] [--notify]" "" "$@"

# Start findings only after flags validate so invalid usage leaks nothing.
init_findings "packages"

knownstate_finish_report_module "packages" "KNOWNSTATE PACKAGES AUDIT" \
    run_package_audit "knownstate packages --full"
