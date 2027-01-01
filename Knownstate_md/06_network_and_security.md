# Knownstate Agent Mirror — Network and Security Modules

- **Bundle:** `06_network_and_security.md`
- **Knownstate Version:** `0.9.0`
- **Included Files:** 2

## Table of Contents

- [modules/network/network_audit.sh](#modulesnetworknetwork_auditsh)
- [modules/security/security_audit.sh](#modulessecuritysecurity_auditsh)
---

## modules/network/network_audit.sh

- **Path:** `modules/network/network_audit.sh` | **Language:** bash | **Lines:** 290
- **Summary:** Network Health & Configuration Audit Module — Read-only analysis of gateway routing, DNS, and link errors

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Network Health & Configuration Audit Module
# File: modules/network/network_audit.sh
# Version: 0.9.0
# Read-only analysis of gateway routing, DNS, and link errors
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

# ------------------------------------------------------------
# Interface overview & default gateway route
# ------------------------------------------------------------

check_gateway_and_interfaces() {
    section "Network Interfaces & Default Gateway"

    if command_exists ip; then
        ip -brief addr 2>/dev/null | sed 's/^/  /'
        printf '\n'

        local default_route
        default_route=$(ip route show default 2>/dev/null | head -n 1 || true)

        if [[ -n "$default_route" ]]; then
            success "Default gateway route active: $default_route"
            record_finding "PASS" "KNOWNSTATE_NET_GATEWAY_OK" \
                "Default network gateway is configured ($default_route)" "" ""
        else
            warning "No default IPv4 network gateway route is configured."
            record_finding "WARN" "KNOWNSTATE_NET_GATEWAY_MISSING" \
                "No default network gateway route configured" \
                "ip route show default returned empty" ""
        fi
    else
        info "ip utility unavailable; skipping routing check."
    fi
}

# ------------------------------------------------------------
# DNS resolver health
# ------------------------------------------------------------

dns_lookup_ok() {
    if command_exists timeout; then
        timeout 5 getent hosts ubuntu.com >/dev/null 2>&1
    else
        getent hosts ubuntu.com >/dev/null 2>&1
    fi
}

check_dns_resolution() {
    section "DNS Resolver Configuration & Lookup"

    local resolv_conf="${KNOWNSTATE_RESOLV_CONF:-/etc/resolv.conf}"
    local has_nameserver=0
    if [[ -r "$resolv_conf" ]] && grep -Eq '^[[:space:]]*nameserver[[:space:]]+' "$resolv_conf"; then
        has_nameserver=1
    fi

    local dns_ok=0
    if (( has_nameserver == 1 )) && command_exists getent; then
        if dns_lookup_ok; then
            dns_ok=1
        fi
    fi

    if (( dns_ok == 1 )); then
        success "DNS resolver is configured and resolved ubuntu.com cleanly."
        record_finding "PASS" "KNOWNSTATE_NET_DNS_OK" \
            "System DNS resolver is configured and responsive" "" ""
    else
        warning "DNS resolver missing nameservers or failed lookup test."
        record_finding "WARN" "KNOWNSTATE_NET_DNS_FAILED" \
            "DNS resolver configuration missing or hostname lookup failed" \
            "Checked $resolv_conf and getent hosts ubuntu.com (timeout 5s)" ""
    fi
}

# ------------------------------------------------------------
# Interface RX/TX error counters
# ------------------------------------------------------------

check_interface_errors() {
    section "Network Interface Error Counters"

    local total_errors=0
    local error_summary=""
    local iface_dir iface rx_err tx_err

    for iface_dir in /sys/class/net/*; do
        [[ -d "$iface_dir" ]] || continue
        iface=$(basename "$iface_dir")
        [[ "$iface" == "lo" ]] && continue

        rx_err=$(cat "$iface_dir/statistics/rx_errors" 2>/dev/null || echo 0)
        tx_err=$(cat "$iface_dir/statistics/tx_errors" 2>/dev/null || echo 0)
        rx_err="${rx_err:-0}"
        tx_err="${tx_err:-0}"

        info "Interface ${iface}: rx_errors=${rx_err}, tx_errors=${tx_err}"

        if (( rx_err > 0 || tx_err > 0 )); then
            ((total_errors += rx_err + tx_err))
            error_summary+="${iface}(rx=${rx_err},tx=${tx_err}) "
        fi
    done

    if (( total_errors == 0 )); then
        success "All network interfaces report zero RX/TX packet errors."
        record_finding "PASS" "KNOWNSTATE_NET_IFACE_ERRORS_NONE" \
            "Network interfaces show zero TX/RX error counters" "" ""
    else
        warning "Network interface packet errors detected: ${error_summary}"
        record_finding "WARN" "KNOWNSTATE_NET_IFACE_ERRORS" \
            "Network interface packet errors detected (${total_errors} total)" \
            "$error_summary" ""
    fi
}

# ------------------------------------------------------------
# Listening socket exposure
# ------------------------------------------------------------

port_is_allowed() {
    local port="$1"
    local list="${2:-}"
    local entry

    [[ -z "$port" || -z "$list" ]] && return 1

    # Accept comma-, semicolon-, space- and tab-separated lists without
    # touching IFS: normalise every separator to a newline and compare whole
    # entries one at a time.
    list="${list//[;,]/$'\n'}"
    list="${list//[[:space:]]/$'\n'}"

    while IFS= read -r entry; do
        [[ "$entry" == "$port" ]] && return 0
    done <<< "$list"

    return 1
}

check_listener_drift() {
    local sockets="$1"
    section "External Listener Drift"

    if ! command_exists python3; then
        info "python3 unavailable; skipping listener drift check."
        return
    fi
    if [[ -z "$sockets" ]]; then
        return
    fi

    local drift_output="" status=0
    drift_output=$(printf '%s\n' "$sockets" |
        python3 "$KNOWNSTATE_ROOT/lib/drift_engine.py" network-drift --stdin 2>/dev/null) || status=$?
    if (( status != 0 )); then
        warning "Network listener drift baseline engine failed."
        return
    fi
    if [[ -z "$drift_output" ]]; then
        return
    fi

    local sev fid message evidence
    while IFS=$'\t' read -r sev fid message evidence; do
        [[ -z "$sev" ]] && continue
        record_finding "$sev" "$fid" "$message" "$evidence" ""
    done <<< "$drift_output"
}

check_listening_exposure() {
    section "Listening Socket Exposure"

    if ! command_exists ss; then
        info "ss utility not available; skipping exposure check."
        return
    fi

    local sockets
    sockets=$(ss -tulnp 2>/dev/null || true)

    if [[ -z "$sockets" ]]; then
        warning "Could not enumerate listening sockets."
        return
    fi

    local allowed="${ALLOWED_EXTERNAL_PORTS:-}"
    local -a exposed=()
    declare -A seen=()
    local netid state recv send local_addr peer proc_name rest
    local addr port key program

    while read -r netid state recv send local_addr peer proc_name rest; do
        [[ "$netid" == "Netid" ]] && continue
        [[ -z "$netid" || -z "$local_addr" ]] && continue
        [[ "$state" == "LISTEN" || "$state" == "UNCONN" ]] || continue

        addr="${local_addr%:*}"
        port="${local_addr##*:}"
        addr="${addr%%%*}"   # strip the interface scope (127.0.0.53%lo)
        addr="${addr#[}"     # [::1] -> ::1]
        addr="${addr%]}"     # ::1] -> ::1

        # Localhost-only and multicast listeners are not remotely exposed.
        case "$addr" in
            127.*|::1|localhost)
                continue
                ;;
            224.*|239.*|ff*)
                # Multicast (mDNS/SSDP) does not accept unicast connections.
                continue
                ;;
        esac

        # One finding per protocol/port even when bound to multiple addresses.
        key="${netid}/${port}"
        [[ -n "${seen[$key]:-}" ]] && continue
        seen[$key]=1

        if port_is_allowed "$port" "$allowed"; then
            info "Allowed external listener: ${netid}/${port} (${addr})"
            continue
        fi

        program="unknown process"
        if [[ "$proc_name" == *'users:(('* ]]; then
            program=$(printf '%s\n' "$proc_name" |
                sed -E 's/.*users:\(\("([^"]+)".*/\1/')
        fi

        exposed+=("${netid}/${port} (${addr}) [${program}]")
    done <<< "$sockets"

    if (( ${#exposed[@]} == 0 )); then
        success "No unexpected externally bound TCP/UDP listeners detected."
        record_finding "PASS" "KNOWNSTATE_NET_NO_EXPOSED_PORTS" \
            "No unexpected externally bound TCP/UDP listeners detected" \
            "ALLOWED_EXTERNAL_PORTS=${allowed}" ""
    else
        local entry
        for entry in "${exposed[@]}"; do
            warning "Unexpected externally bound listener: ${entry}"
            record_finding "WARN" "KNOWNSTATE_NET_EXPOSED_PORT" \
                "Externally bound TCP/UDP listener: ${entry}" \
                "ss -tulnp listed ${entry}" ""
        done
    fi

    check_listener_drift "$sockets"
}

# ------------------------------------------------------------
# Main execution
# ------------------------------------------------------------

run_network_audit() {
    banner
    check_gateway_and_interfaces
    check_dns_resolution
    check_interface_errors
    check_listening_exposure
}

# Tests source this module to exercise helpers without a full audit run.
if [[ -n "${KNOWNSTATE_NETWORK_NO_AUTORUN:-}" ]]; then
    return 0 2>/dev/null || exit 0
fi

knownstate_parse_report_args "network" \
    "knownstate network [--json|--full|--quiet] [--notify]" "" "$@"

# Start findings only after flags validate so invalid usage leaks nothing.
init_findings "network"

knownstate_finish_report_module "network" "KNOWNSTATE NETWORK AUDIT" \
    run_network_audit "knownstate network --full"
```

---

## modules/security/security_audit.sh

- **Path:** `modules/security/security_audit.sh` | **Language:** bash | **Lines:** 414
- **Summary:** Security Baseline Audit Module — Read-only host security posture baseline checks

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Security Baseline Audit Module
# File: modules/security/security_audit.sh
# Version: 0.9.0
# Read-only host security posture baseline checks
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

BACKUP_EXPECT_DIR="${BACKUP_EXPECT_DIR:-}"
BACKUP_MAX_AGE_DAYS="${BACKUP_MAX_AGE_DAYS:-7}"
AUTO_UPGRADES_FILE="${KNOWNSTATE_AUTO_UPGRADES_FILE:-/etc/apt/apt.conf.d/20auto-upgrades}"

# ------------------------------------------------------------
# UID 0 account check
# ------------------------------------------------------------

check_uid_zero() {
    section "Superuser (UID 0) Accounts"

    local -a uid0_users=()
    mapfile -t uid0_users < <(awk -F: '$3 == 0 {print $1}' /etc/passwd 2>/dev/null)

    if (( ${#uid0_users[@]} == 1 )) && [[ "${uid0_users}" == "root" ]]; then
        success "Only 'root' holds UID 0 privileges."
        record_finding "PASS" "KNOWNSTATE_SECURITY_UID0_OK" \
            "Only root holds UID 0 privileges" "" ""
    else
        critical "Unexpected UID 0 accounts detected: ${uid0_users[*]:-none}"
        record_finding "CRITICAL" "KNOWNSTATE_SECURITY_UID0_EXTRA" \
            "Unexpected UID 0 account configuration: ${uid0_users[*]:-none}" \
            "UID 0 entries in /etc/passwd: ${uid0_users[*]:-none}" ""
    fi
}

# ------------------------------------------------------------
# UFW firewall status
# ------------------------------------------------------------

check_firewall() {
    section "Host Firewall Status (UFW)"

    if ! command_exists ufw; then
        warning "UFW is not installed."
        record_finding "WARN" "KNOWNSTATE_FIREWALL_INACTIVE" \
            "UFW firewall utility is not installed" "" ""
        return
    fi

    local ufw_state=""
    if ufw_state=$(ufw status 2>/dev/null | head -n 1); then
        if [[ "$ufw_state" == *"Status: active"* ]]; then
            success "UFW firewall is active."
            record_finding "PASS" "KNOWNSTATE_FIREWALL_ACTIVE" \
                "UFW host firewall is active" "" ""
            return
        elif [[ "$ufw_state" == *"Status: inactive"* ]]; then
            warning "UFW firewall is inactive."
            record_finding "WARN" "KNOWNSTATE_FIREWALL_INACTIVE" \
                "UFW host firewall is inactive" "$ufw_state" ""
            return
        fi
    fi

    if [[ -f /etc/ufw/ufw.conf ]] && grep -q '^ENABLED=yes' /etc/ufw/ufw.conf 2>/dev/null; then
        success "UFW firewall is enabled in /etc/ufw/ufw.conf."
        record_finding "PASS" "KNOWNSTATE_FIREWALL_ACTIVE" \
            "UFW host firewall is enabled in /etc/ufw/ufw.conf" "" ""
    else
        warning "UFW firewall appears disabled or requires sudo to inspect."
        record_finding "WARN" "KNOWNSTATE_FIREWALL_INACTIVE" \
            "UFW host firewall is disabled or inactive" \
            "Checked /etc/ufw/ufw.conf ENABLED flag" ""
    fi
}

# ------------------------------------------------------------
# AppArmor status
# ------------------------------------------------------------

check_apparmor() {
    section "AppArmor Mandatory Access Control"

    local aa_enabled="/sys/module/apparmor/parameters/enabled"

    if [[ -r "$aa_enabled" ]] && [[ "$(cat "$aa_enabled" 2>/dev/null)" == "Y" ]]; then
        success "AppArmor kernel module is enabled."
        record_finding "PASS" "KNOWNSTATE_APPARMOR_ACTIVE" \
            "AppArmor kernel module is enabled" "" ""
    else
        warning "AppArmor is disabled or unavailable."
        record_finding "WARN" "KNOWNSTATE_APPARMOR_DISABLED" \
            "AppArmor mandatory access control is disabled" "" ""
    fi
}

# ------------------------------------------------------------
# Temporary directory permissions
# ------------------------------------------------------------

check_tmp_permissions() {
    section "Temporary Directory Permissions"

    local dir mode owner
    local issues=0

    for dir in /tmp /var/tmp; do
        if [[ ! -d "$dir" ]]; then
            continue
        fi
        mode=$(stat -c '%a' "$dir" 2>/dev/null || echo "")
        owner=$(stat -c '%U:%G' "$dir" 2>/dev/null || echo "")
        info "$dir -> mode=$mode owner=$owner"

        if [[ "$mode" != "1777" || "$owner" != "root:root" ]]; then
            warning "$dir permissions/ownership unexpected ($mode $owner; expected 1777 root:root)."
            ((issues += 1))
        fi
    done

    if (( issues == 0 )); then
        success "/tmp and /var/tmp have standard 1777 root:root permissions."
        record_finding "PASS" "KNOWNSTATE_TMP_PERMS_OK" \
            "/tmp and /var/tmp match 1777 root:root permissions" "" ""
    else
        record_finding "WARN" "KNOWNSTATE_TMP_PERMS_WARN" \
            "Temporary directory permissions or ownership differ from 1777 root:root" \
            "Detected $issues directory mismatch(es)" ""
    fi
}

# ------------------------------------------------------------
# Pending security updates (read-only APT simulation)
# ------------------------------------------------------------

check_security_updates() {
    section "Pending Security Updates"

    if ! command_exists apt-get; then
        info "apt-get unavailable; skipping security-update check."
        return
    fi

    local simulation
    simulation=$(apt-get -s upgrade 2>/dev/null | grep '^Inst ' || true)

    if [[ -z "$simulation" ]]; then
        success "No pending security updates were found."
        record_finding "PASS" "KNOWNSTATE_SECURITY_UPDATES_NONE" \
            "No pending security package updates found" \
            "apt-get -s upgrade listed no package changes" ""
        return
    fi

    local pending
    pending=$(printf '%s\n' "$simulation" | grep -ci 'security' || true)
    pending="${pending:-0}"

    if (( pending == 0 )); then
        success "No security-pocket package updates are pending."
        record_finding "PASS" "KNOWNSTATE_SECURITY_UPDATES_NONE" \
            "No pending security package updates found" \
            "apt-get -s upgrade listed no security-pocket packages" ""
        return
    fi

    local sample
    sample=$(printf '%s\n' "$simulation" | grep -i 'security' |
        head -n 5 | awk '{print $2}' | tr '\n' ' ')

    warning "${pending} pending security package update(s) detected."
    printf '%s\n' "$simulation" | grep -i 'security' |
        head -n 10 | sed 's/^/  /' || true

    record_finding "WARN" "KNOWNSTATE_SECURITY_UPDATES_PENDING" \
        "${pending} pending security package update(s): ${sample}" \
        "apt-get -s upgrade matched ${pending} security line(s)" ""
}

# ------------------------------------------------------------
# Automatic security updates (read-only config check)
# ------------------------------------------------------------

check_auto_upgrades() {
    section "Automatic Security Updates"

    local auto_file="${KNOWNSTATE_AUTO_UPGRADES_FILE:-$AUTO_UPGRADES_FILE}"
    local enabled=0 detail=""
    if [[ -r "$auto_file" ]]; then
        if grep -Eq '^[[:space:]]*APT::Periodic::Unattended-Upgrade[[:space:]]+"[1-9][0-9]*"' "$auto_file" 2>/dev/null; then
            if grep -Eq '^[[:space:]]*APT::Periodic::Update-Package-Lists[[:space:]]+"0"' "$auto_file" 2>/dev/null; then
                detail="Update-Package-Lists is disabled"
            else
                enabled=1
                detail="Unattended-Upgrade is enabled"
            fi
        else
            detail="Unattended-Upgrade is not enabled"
        fi
    else
        detail="$auto_file is missing or unreadable"
    fi

    if (( enabled == 1 )); then
        success "Automatic security updates are enabled (${detail})."
        record_finding "PASS" "KNOWNSTATE_SECURITY_AUTO_UPGRADES_OK" \
            "Automatic security updates are enabled" \
            "${auto_file}: ${detail}" ""
    else
        notice "Automatic security updates are not enabled (${detail})."
        record_finding "NOTICE" "KNOWNSTATE_SECURITY_AUTO_UPGRADES_DISABLED" \
            "Automatic security updates are not enabled" \
            "${auto_file}: ${detail}" ""
    fi
}

# ------------------------------------------------------------
# Backup freshness (when BACKUP_EXPECT_DIR is configured)
# ------------------------------------------------------------

check_backup_freshness() {
    section "Backup Freshness"

    if [[ -z "$BACKUP_EXPECT_DIR" ]]; then
        info "BACKUP_EXPECT_DIR is not configured; skipping backup age check."
        record_finding "INFO" "KNOWNSTATE_SECURITY_BACKUP_NOT_CONFIGURED" \
            "Backup freshness check skipped: BACKUP_EXPECT_DIR is not configured" \
            "Set BACKUP_EXPECT_DIR in config/local.conf to enable this check" ""
        return
    fi

    if [[ ! -d "$BACKUP_EXPECT_DIR" || ! -r "$BACKUP_EXPECT_DIR" ]]; then
        notice "Backup directory is missing or unreadable: $BACKUP_EXPECT_DIR"
        record_finding "NOTICE" "KNOWNSTATE_SECURITY_BACKUP_MISSING" \
            "Configured backup directory is missing or unreadable" \
            "BACKUP_EXPECT_DIR=$BACKUP_EXPECT_DIR" ""
        return
    fi

    local newest="" newest_epoch="" newest_path=""
    newest=$(find "$BACKUP_EXPECT_DIR" -type f \
        \( -name '*.tar.gz' -o -name '*.tgz' -o -name '*.tar' \
        -o -name '*.tar.xz' -o -name '*.tar.zst' -o -name '*.zip' \) \
        -printf '%T@\t%p\n' 2>/dev/null | sort -nr | head -n 1 || true)

    if [[ -z "$newest" ]]; then
        notice "No backup archives found in $BACKUP_EXPECT_DIR."
        record_finding "NOTICE" "KNOWNSTATE_SECURITY_BACKUP_MISSING" \
            "No backup archives found in configured directory" \
            "BACKUP_EXPECT_DIR=$BACKUP_EXPECT_DIR" ""
        return
    fi

    newest_epoch="${newest%%$'\t'*}"
    newest_path="${newest#*$'\t'}"
    newest_epoch="${newest_epoch%%.*}"
    [[ "$newest_epoch" =~ ^[0-9]+$ ]] || newest_epoch=0

    local max_days="${BACKUP_MAX_AGE_DAYS:-7}"
    [[ "$max_days" =~ ^[0-9]+$ ]] || max_days=7
    max_days=$(( 10#$max_days ))
    local now age_seconds age_days
    now=$(date '+%s')
    age_seconds=$(( now - newest_epoch ))
    (( age_seconds < 0 )) && age_seconds=0
    age_days=$(( age_seconds / 86400 ))

    if (( age_seconds > max_days * 86400 )); then
        age_days=$(( (age_seconds + 86399) / 86400 ))
        notice "Newest backup archive is stale (${age_days} days old; limit ${max_days} days)."
        record_finding "NOTICE" "KNOWNSTATE_SECURITY_BACKUP_STALE" \
            "Newest backup archive is ${age_days} days old (limit ${max_days} days)" \
            "Newest archive: $newest_path" ""
    else
        success "Newest backup archive is recent (${age_days} days old; limit ${max_days} days)."
        record_finding "PASS" "KNOWNSTATE_SECURITY_BACKUP_FRESH" \
            "Newest backup archive is ${age_days} days old (limit ${max_days} days)" \
            "Newest archive: $newest_path" ""
    fi
}

# ------------------------------------------------------------
# Privileged group & critical config drift
# ------------------------------------------------------------

check_security_drift() {
    section "Privileged Groups & Critical Config Drift"

    if ! command_exists python3; then
        info "python3 unavailable; skipping security drift check."
        return
    fi

    local drift_output
    if ! drift_output=$(python3 "$KNOWNSTATE_ROOT/lib/drift_engine.py" \
        security-drift 2>/dev/null); then
        warning "Security drift baseline engine failed."
        return
    fi

    if [[ -z "$drift_output" ]]; then
        info "No privileged groups or readable critical config files tracked."
        return
    fi

    local sev fid message evidence
    while IFS=$'\t' read -r sev fid message evidence; do
        [[ -z "$sev" ]] && continue
        record_finding "$sev" "$fid" "$message" "$evidence" ""
    done <<< "$drift_output"
}

# ------------------------------------------------------------
# World-writable files in sensitive system paths
# ------------------------------------------------------------

WORLD_WRITABLE_MAX_DEPTH=3
WORLD_WRITABLE_ROOTS=(/etc /usr/local/bin /usr/local/sbin)

world_writable_entries() {
    local root="$1"
    local max_depth="${2:-$WORLD_WRITABLE_MAX_DEPTH}"

    [[ -d "$root" ]] || return 0

    # Bounded, read-only scan: never cross filesystems (-xdev), keep the
    # walk shallow (-maxdepth), skip symlinks, and ignore sticky-bit
    # directories such as /tmp-style shared drop boxes.
    find "$root" -xdev -maxdepth "$max_depth" \
        -perm -0002 ! -type l \
        \( -type f -o \( -type d ! -perm -1000 \) \) \
        -print 2>/dev/null || true
}

check_world_writable_paths() {
    section "World-Writable Files in Sensitive Paths"

    local root entry path scanned=0 sample=""
    local -a matches=()

    for root in "${WORLD_WRITABLE_ROOTS[@]}"; do
        [[ -d "$root" ]] || continue
        (( scanned += 1 ))

        while IFS= read -r entry; do
            [[ -n "$entry" ]] && matches+=("$entry")
        done < <(world_writable_entries "$root")
    done

    if (( scanned == 0 )); then
        info "None of the sensitive system paths exist on this host."
        return
    fi

    if (( ${#matches[@]} == 0 )); then
        success "No world-writable files in sensitive system paths."
        record_finding "PASS" "KNOWNSTATE_SECURITY_WORLD_WRITABLE_OK" \
            "No world-writable files or non-sticky directories in sensitive paths" \
            "Scanned $scanned root(s) with -xdev -maxdepth $WORLD_WRITABLE_MAX_DEPTH" ""
        return
    fi

    warning "${#matches[@]} world-writable entry(ies) in sensitive system paths."
    for path in "${matches[@]:0:5}"; do
        printf '  %s\n' "$path"
        sample+="${sample:+, }$path"
    done

    record_finding "WARN" "KNOWNSTATE_SECURITY_WORLD_WRITABLE" \
        "${#matches[@]} world-writable entry(ies) under /etc or /usr/local/{bin,sbin}" \
        "$sample" ""
}

# ------------------------------------------------------------
# Main execution
# ------------------------------------------------------------

# Tests source this module to exercise helpers without a full audit run.
if [[ -n "${KNOWNSTATE_SECURITY_NO_AUTORUN:-}" ]]; then
    return 0 2>/dev/null || exit 0
fi

knownstate_parse_report_args "security" \
    "knownstate security [--json|--full|--quiet] [--notify]" "" "$@"

# Start findings only after flags validate so invalid usage leaks nothing.
init_findings "security"

run_security_audit() {
    banner
    check_uid_zero
    check_firewall
    check_apparmor
    check_tmp_permissions
    check_security_updates
    check_auto_upgrades
    check_backup_freshness
    check_security_drift
    check_world_writable_paths
}

knownstate_finish_report_module "security" "KNOWNSTATE SECURITY AUDIT" \
    run_security_audit "knownstate security --full"
```
