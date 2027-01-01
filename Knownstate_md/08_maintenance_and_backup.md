# Knownstate Agent Mirror — Maintenance and Backup Modules

- **Bundle:** `08_maintenance_and_backup.md`
- **Knownstate Version:** `0.9.0`
- **Included Files:** 4

## Table of Contents

- [modules/backup/auto_backup.sh](#modulesbackupauto_backupsh)
- [modules/backup/backup.sh](#modulesbackupbackupsh)
- [modules/maintenance/maintenance_actions.sh](#modulesmaintenancemaintenance_actionssh)
- [modules/maintenance/maintenance_audit.sh](#modulesmaintenancemaintenance_auditsh)
---

## modules/backup/auto_backup.sh

- **Path:** `modules/backup/auto_backup.sh` | **Language:** bash | **Lines:** 55
- **Summary:** Automated External SSD Backup Runner

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Automated External SSD Backup Runner
# File: modules/backup/auto_backup.sh
# Version: 0.9.0
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"
KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

MOUNT="${BACKUP_MOUNT_DIR:-}"
if [[ -z "$MOUNT" ]]; then
    info "Automatic external backup is disabled; set BACKUP_MOUNT_DIR in config/local.conf."
    exit 0
fi

if ! mountpoint -q "$MOUNT"; then
    exit 0
fi

# A. Back up the Knownstate repository (keeps 5 newest)
SYS_DEST="$MOUNT/KnownstateBackups"
mkdir -p "$SYS_DEST"
if ! find "$SYS_DEST" -maxdepth 1 -type f -name "knownstate-project-*.tar.gz" -mtime -7 | grep -q .; then
    if "$KNOWNSTATE_ROOT/knownstate" backup create "$SYS_DEST" project --yes; then
        ls -1t "$SYS_DEST"/knownstate-project-*.tar.gz 2>/dev/null | tail -n +6 | xargs -r -I{} rm -f -- "{}" "{}.sha256" || true
    fi
fi

# B. Back up ~/Desktop/Dev (verified tar.gz + sha256, keeps 5 newest)
DEV_SRC="$HOME/Desktop/Dev"
DEV_DEST="$MOUNT/DevBackups"
if [[ -d "$DEV_SRC" ]]; then
    mkdir -p "$DEV_DEST"
    if ! find "$DEV_DEST" -maxdepth 1 -type f -name "dev-backup-*.tar.gz" -mtime -7 | grep -q .; then
        TS=$(date "+%Y%m%d_%H%M%S")
        ARCHIVE="$DEV_DEST/dev-backup-${TS}.tar.gz"
        TMP=$(mktemp --tmpdir="$DEV_DEST" ".dev-backup.XXXXXX")
        if tar -czf "$TMP" -C "$HOME/Desktop" "Dev" && gzip -t "$TMP"; then
            mv -- "$TMP" "$ARCHIVE"
            (cd "$DEV_DEST" && sha256sum "$(basename "$ARCHIVE")" > "${ARCHIVE}.sha256")
            ls -1t "$DEV_DEST"/dev-backup-*.tar.gz 2>/dev/null | tail -n +6 | xargs -r -I{} rm -f -- "{}" "{}.sha256" || true
        else
            rm -f -- "$TMP"
        fi
    fi
fi
```

---

## modules/backup/backup.sh

- **Path:** `modules/backup/backup.sh` | **Language:** bash | **Lines:** 766
- **Summary:** Backup and Recovery

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Backup and Recovery
# File: modules/backup/backup.sh
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"
KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

# Temporary files and extraction staging created by this module.
TEMP_FILES=()
STAGING_DIR=""

cleanup_temporary_files() {
    local file

    for file in "${TEMP_FILES[@]}"; do
        if [[ -n "$file" && -f "$file" ]]; then
            rm -f -- "$file"
        fi
    done

    if [[ -n "$STAGING_DIR" && -d "$STAGING_DIR" ]]; then
        rm -rf -- "$STAGING_DIR"
    fi
}

trap cleanup_temporary_files EXIT

# ------------------------------------------------------------
# Help
# ------------------------------------------------------------

show_help() {
    cat <<'HELP'
KNOWNSTATE BACKUP AND RECOVERY

Usage:
    knownstate backup help
    knownstate backup inspect
    knownstate backup create DESTINATION [project|home]
    knownstate backup list DESTINATION
    knownstate backup verify ARCHIVE

Commands:

    inspect
        Show available storage devices, mounted filesystems,
        and available space.

    create
        Create a compressed backup on an existing destination.

        project:
            Back up ~/Knownstate.

        home:
            Back up the user's home directory, including hidden
            configuration and application data.

            Excludes:
                .cache
                .thumbnails
                .local/share/Trash

    list
        List Knownstate backup archives in a destination directory.

    verify
        Verify a backup archive's SHA-256 checksum, gzip integrity,
        and tar archive structure. Nothing is extracted.

    test-restore ARCHIVE
        Fully extract an archive into an isolated staging directory
        under /tmp, verify the extracted files are readable and
        non-empty, then remove the staging directory.

Safety:
    - Destination must already exist.
    - Destination must be writable.
    - Destination must be on a different filesystem from the source.
    - Backup creation requires explicit confirmation.
    - Existing backup files are never overwritten.
    - Temporary incomplete archives are removed on normal exit.

Test-restore never replaces live files: it extracts into an
isolated temporary staging directory under /tmp, verifies the
result, and removes the staging directory automatically.

HELP
}

# ------------------------------------------------------------
# Storage inspection
# ------------------------------------------------------------

backup_inspect() {
    section "Storage Devices"

    if command_exists lsblk; then
        lsblk -o NAME,TYPE,SIZE,FSTYPE,LABEL,MOUNTPOINT
    else
        warning "lsblk is unavailable."
    fi

    section "Mounted Filesystems"

    if command_exists findmnt; then
        findmnt -rn -o TARGET,SOURCE,FSTYPE,MAJ:MIN
    else
        warning "findmnt is unavailable."
    fi

    section "Available Filesystem Space"

    if command_exists df; then
        df -hT -x tmpfs -x devtmpfs -x squashfs
    else
        warning "df is unavailable."
    fi

    info "Choose a writable destination on a different filesystem from the source."
    info "A different filesystem does not by itself prove that the destination is a physically separate device."
}

# ------------------------------------------------------------
# Resolve and validate a destination directory.
# ------------------------------------------------------------

resolve_destination() {
    local input="$1"
    local resolved

    if [[ ! -d "$input" ]]; then
        error "Destination directory does not exist: $input"
        return 1
    fi

    if ! resolved=$(realpath -e -- "$input" 2>/dev/null); then
        error "Could not resolve destination directory."
        return 1
    fi

    if [[ ! -d "$resolved" ]]; then
        error "Destination is not a directory."
        return 1
    fi

    if [[ ! -w "$resolved" ]]; then
        error "Destination is not writable by the current user."
        return 1
    fi

    printf '%s\n' "$resolved"
}

# ------------------------------------------------------------
# Create a backup
# ------------------------------------------------------------

backup_create() {
    local destination_input="$1"
    local scope="${2:-project}"
	local auto_confirm="${3:-}"
    local destination
    local source_path
    local source_parent
    local source_name

    local source_device
    local destination_device
    local source_filesystem
    local destination_filesystem

    local estimate_line
    local estimate_bytes
    local available_bytes
    local required_bytes

    local timestamp
    local filename
    local final_archive
    local partial_archive
    local checksum
    local checksum_temp

    local answer

    local -a du_options=()
    local -a tar_options=()

    # Scope validation.
    case "$scope" in
        project)
            source_path="$KNOWNSTATE_ROOT"
            ;;
        home)
            source_path="$HOME"
            du_options+=(
                --exclude=.cache
                --exclude=.thumbnails
                --exclude=.local/share/Trash
            )
            tar_options+=(
                --exclude="$(basename "$HOME")/.cache"
                --exclude="$(basename "$HOME")/.thumbnails"
                --exclude="$(basename "$HOME")/.local/share/Trash"
            )
            ;;
        *)
            error "Unknown backup scope: $scope"
            error "Valid scopes are: project, home"
            return 2
            ;;
    esac

    # Destination validation.
    if ! destination=$(resolve_destination "$destination_input"); then
        return 1
    fi

    if ! source_path=$(realpath -e -- "$source_path" 2>/dev/null); then
        error "Backup source does not exist."
        return 1
    fi

    if ! command_exists stat || ! command_exists findmnt; then
        error "Required storage inspection commands are unavailable."
        return 1
    fi

    # Compare filesystem device IDs.
    source_device=$(stat -c '%d' "$source_path") || return 1
    destination_device=$(stat -c '%d' "$destination") || return 1

    source_filesystem=$(findmnt -n -o SOURCE -T "$source_path" 2>/dev/null || true)
    destination_filesystem=$(findmnt -n -o SOURCE -T "$destination" 2>/dev/null || true)

    info "Backup scope: $scope"
    info "Source: $source_path"
    info "Source filesystem: ${source_filesystem:-unknown}"
    info "Destination: $destination"
    info "Destination filesystem: ${destination_filesystem:-unknown}"

    if [[ "$source_device" == "$destination_device" ]]; then
        error "Source and destination are on the same filesystem."
        error "Choose a destination on a different mounted filesystem."
        return 1
    fi

    # Estimate source size before creating the archive.
    info "Estimating backup source size..."

    if ! estimate_line=$(
        LC_ALL=C du -s -B1 --one-file-system \
            "${du_options[@]}" -- "$source_path" 2>/dev/null
    ); then
        error "Could not reliably measure the backup source."
        error "Backup cancelled to avoid an inaccurate space estimate."
        return 1
    fi

    estimate_bytes=$(awk '{print $1}' <<< "$estimate_line")

    if [[ ! "$estimate_bytes" =~ ^[0-9]+$ ]]; then
        error "Could not interpret source-size measurement."
        return 1
    fi

    if ! available_bytes=$(
        df -B1 --output=avail "$destination" 2>/dev/null |
            awk 'NR == 2 {print $1}'
    ); then
        error "Could not determine destination free space."
        return 1
    fi

    if [[ ! "$available_bytes" =~ ^[0-9]+$ ]]; then
        error "Could not interpret destination free-space measurement."
        return 1
    fi

    # Require the estimated uncompressed size plus a safety margin.
    required_bytes=$((estimate_bytes + estimate_bytes / 10 + 67108864))

    info "Estimated source size: $(numfmt --to=iec --suffix=B "$estimate_bytes")"
    info "Available destination space: $(numfmt --to=iec --suffix=B "$available_bytes")"
    info "Required space with safety margin: $(numfmt --to=iec --suffix=B "$required_bytes")"

    if (( available_bytes < required_bytes )); then
        error "Insufficient free space for the conservative backup estimate."
        return 1
    fi

    # Prepare archive names.
    source_parent=$(dirname -- "$source_path")
    source_name=$(basename -- "$source_path")

    timestamp=$(date '+%Y%m%d_%H%M%S')
    filename="knownstate-${scope}-${timestamp}.tar.gz"
    final_archive="$destination/$filename"

	if [[ "$auto_confirm" == "--yes" ]]; then
	    info "Unattended confirmation (--yes) accepted."
	else
	    echo
	    warning "Backup creation will write a new archive to the destination."
	    printf 'Create this backup? [y/N]: '

	    if ! read -r answer; then
	        answer=""
	    fi

	    case "${answer,,}" in
	        y|yes)
	            ;;
	        *)
	            info "Backup cancelled."
	            return 0
	            ;;
	    esac
	fi


    # Create archive in a temporary file on the destination filesystem.
    local previous_umask
    previous_umask=$(umask)
    umask 077

    if ! partial_archive=$(
        mktemp --tmpdir="$destination" ".${filename}.partial.XXXXXX"
    ); then
        umask "$previous_umask"
        error "Could not create temporary archive in destination."
        return 1
    fi

    TEMP_FILES+=("$partial_archive")

    section "Creating Backup"

    info "Creating compressed archive..."

    if ! tar \
        --create \
        --gzip \
        --file="$partial_archive" \
        --directory="$source_parent" \
        --one-file-system \
        --acls \
        --xattrs \
        --sparse \
        "${tar_options[@]}" \
        -- "$source_name"
    then
        umask "$previous_umask"
        error "Archive creation failed. The incomplete archive will be removed."
        return 1
    fi

    # Verify archive before assigning its final filename.
    if ! gzip -t -- "$partial_archive"; then
        umask "$previous_umask"
        error "Gzip integrity verification failed."
        return 1
    fi

    if ! tar -tzf "$partial_archive" > /dev/null; then
        umask "$previous_umask"
        error "Tar archive verification failed."
        return 1
    fi

    if ! checksum=$(
        sha256sum -- "$partial_archive" | awk '{print $1}'
    ); then
        umask "$previous_umask"
        error "Could not calculate archive checksum."
        return 1
    fi

    # Move verified archive into its final location.
    if ! mv -- "$partial_archive" "$final_archive"; then
        umask "$previous_umask"
        error "Could not move verified archive into final location."
        return 1
    fi

    # Write checksum sidecar using the final archive filename.
    if ! checksum_temp=$(
        mktemp --tmpdir="$destination" ".${filename}.sha256.XXXXXX"
    ); then
        umask "$previous_umask"
        warning "Archive was created, but checksum sidecar could not be created."
        info "Archive: $final_archive"
        return 1
    fi

    TEMP_FILES+=("$checksum_temp")

    if ! printf '%s  %s\n' "$checksum" "$filename" > "$checksum_temp"; then
        umask "$previous_umask"
        warning "Archive was created, but checksum sidecar could not be written."
        info "Archive: $final_archive"
        return 1
    fi

    if ! mv -- "$checksum_temp" "$final_archive.sha256"; then
        umask "$previous_umask"
        warning "Archive was created, but checksum sidecar could not be finalized."
        info "Archive: $final_archive"
        return 1
    fi

    umask "$previous_umask"

    section "Backup Complete"

    success "Backup archive created and internally verified."
    info "Archive: $final_archive"
    info "Checksum: $final_archive.sha256"

    du -h -- "$final_archive"

    info "The archive was created on a different filesystem from its source."
    info "A different filesystem is not necessarily a physically separate device."
}

# ------------------------------------------------------------
# List existing backups
# ------------------------------------------------------------

backup_list() {
    local destination

    if ! destination=$(resolve_destination "$1"); then
        return 1
    fi

    local -a archives=()

    section "Available Knownstate Backups"

    mapfile -t archives < <(
        find "$destination" \
            -maxdepth 1 \
            -type f \
            -name 'knownstate-*.tar.gz' \
            -printf '%f\n' |
            sort
    )

    if (( ${#archives[@]} == 0 )); then
        info "No Knownstate backup archives found."
        return 0
    fi

    local archive

    for archive in "${archives[@]}"; do
        stat -c '%y | %s bytes | %n' "$destination/$archive"
    done
}

# ------------------------------------------------------------
# Verify archive members before any extraction
# ------------------------------------------------------------

archive_members_are_safe() {
    local archive="$1"

    tar -tzf "$archive" 2>/dev/null |
        awk '
            /^\// { unsafe = 1 }

            {
                path = $0

                if (path ~ /(^|\/)\.\.($|\/)/) {
                    unsafe = 1
                }

                count++
            }

            END {
                if (unsafe || count == 0) {
                    exit 1
                }

                printf "%d\n", count
            }
        '
}

# ------------------------------------------------------------
# Verify archive and checksum
# ------------------------------------------------------------

backup_verify() {
    local archive_input="$1"
    local archive
    local archive_directory
    local archive_name
    local checksum_file

    if ! archive=$(realpath -e -- "$archive_input" 2>/dev/null); then
        error "Archive does not exist: $archive_input"
        return 1
    fi

    if [[ ! -f "$archive" || "$archive" != *.tar.gz ]]; then
        error "Expected an existing .tar.gz archive."
        return 1
    fi

    archive_directory=$(dirname -- "$archive")
    archive_name=$(basename -- "$archive")
    checksum_file="$archive.sha256"

    section "Backup Verification"

    # Verify SHA-256 sidecar when available.
    if [[ -f "$checksum_file" ]]; then
        if (
            cd -- "$archive_directory" &&
            sha256sum -c "$(basename -- "$checksum_file")"
        ); then
            success "SHA-256 checksum verified."
        else
            error "SHA-256 checksum verification failed."
            return 1
        fi
    else
        warning "No SHA-256 sidecar found; checksum verification skipped."
    fi

    # Verify gzip compression.
    if gzip -t -- "$archive"; then
        success "Gzip integrity verified."
    else
        error "Gzip integrity verification failed."
        return 1
    fi

    # Verify tar structure and reject unsafe member paths.
    local member_count

    if ! member_count=$(archive_members_are_safe "$archive"); then
        error "Tar archive is invalid, empty, or contains unsafe paths."
        return 1
    fi

    success "Tar archive structure verified (${member_count} members)."

    info "Verification completed. No files were extracted or restored."
}

# ------------------------------------------------------------
# Test-restore: extract and verify in an isolated staging area
# ------------------------------------------------------------

backup_test_restore() {
    local archive_input="$1"
    local archive
    local archive_directory
    local checksum_file

    local member_count
    local staging
    local extracted_count
    local unreadable_count
    local total_bytes
    local extracted_file

    if ! archive=$(realpath -e -- "$archive_input" 2>/dev/null); then
        error "Archive does not exist: $archive_input"
        return 1
    fi

    if [[ ! -f "$archive" || ! -r "$archive" || "$archive" != *.tar.gz ]]; then
        error "Expected a readable .tar.gz archive."
        return 1
    fi

    section "Backup Test-Restore"

    archive_directory=$(dirname -- "$archive")
    checksum_file="$archive.sha256"

    # Verify the SHA-256 sidecar before touching the archive contents.
    if [[ -f "$checksum_file" ]]; then
        if (
            cd -- "$archive_directory" &&
            sha256sum -c "$(basename -- "$checksum_file")"
        ); then
            success "SHA-256 checksum verified."
        else
            error "SHA-256 checksum verification failed."
            return 1
        fi
    else
        warning "No SHA-256 sidecar found; checksum verification skipped."
    fi

    if gzip -t -- "$archive"; then
        success "Gzip integrity verified."
    else
        error "Gzip integrity verification failed."
        return 1
    fi

    if ! member_count=$(archive_members_are_safe "$archive"); then
        error "Tar archive is invalid, empty, or contains unsafe paths."
        return 1
    fi

    success "Tar archive structure verified (${member_count} members)."

    # Extract only into an isolated staging directory under /tmp.
    if ! staging=$(mktemp -d "${TMPDIR:-/tmp}/knownstate-restore.XXXXXX"); then
        error "Could not create an isolated staging directory."
        return 1
    fi

    STAGING_DIR="$staging"

    if ! tar \
        --extract \
        --gzip \
        --file="$archive" \
        --directory="$staging" \
        --no-same-owner \
        --no-same-permissions \
        --no-overwrite-dir
    then
        error "Archive extraction failed."
        return 1
    fi

    extracted_count=$(
        find "$staging" -type f 2>/dev/null | wc -l || true
    )

    total_bytes=$(
        find "$staging" -type f -printf '%s\n' 2>/dev/null |
            awk '{ total += $1 } END { print total + 0 }' || true
    )

    unreadable_count=0

    while IFS= read -r extracted_file; do
        if [[ ! -r "$extracted_file" ]]; then
            ((unreadable_count += 1))
        fi
    done < <(find "$staging" -type f 2>/dev/null || true)

    info "Archive members listed: ${member_count}"
    info "Files extracted: ${extracted_count}"
    info "Extracted content size: $(numfmt --to=iec --suffix=B "${total_bytes:-0}")"

    if (( extracted_count == 0 )); then
        error "No regular files were extracted from the archive."
        return 1
    fi

    if (( total_bytes == 0 )); then
        error "Every extracted file is empty; the archive has no content."
        return 1
    fi

    if (( unreadable_count > 0 )); then
        error "Extracted files are not readable: ${unreadable_count}"
        return 1
    fi

    success "All ${extracted_count} extracted file(s) are readable and non-empty."

    rm -rf -- "$staging"
    STAGING_DIR=""

    section "Test-Restore Complete"

    success "The archive was extracted and verified in isolation."
    info "No files were restored to their original locations."
}

# ------------------------------------------------------------
# Command dispatcher
# ------------------------------------------------------------

case "${1:-help}" in

    help|-h|--help)
        if (( $# > 1 )); then
            error "Unexpected help arguments."
            exit 2
        fi

        show_help
        ;;

    inspect)
        if (( $# != 1 )); then
            error "Usage: knownstate backup inspect"
            exit 2
        fi

        knownstate_init
        backup_inspect
        ;;

    create)
        if (( $# < 2 || $# > 4 )); then
            error "Usage: knownstate backup create DESTINATION [project|home] [--yes]"
            exit 2
        fi

        knownstate_init
        backup_create "$2" "${3:-project}" "${4:-}"
        ;;

    list)
        if (( $# != 2 )); then
            error "Usage: knownstate backup list DESTINATION"
            exit 2
        fi

        knownstate_init
        backup_list "$2"
        ;;

    verify)
        if (( $# != 2 )); then
            error "Usage: knownstate backup verify ARCHIVE"
            exit 2
        fi

        knownstate_init
        backup_verify "$2"
        ;;

    test-restore)
        if (( $# != 2 )); then
            error "Usage: knownstate backup test-restore ARCHIVE"
            exit 2
        fi

        knownstate_init
        backup_test_restore "$2"
        ;;

    *)
        error "Unknown backup command: $1"
        show_help
        exit 2
        ;;
esac
```

---

## modules/maintenance/maintenance_actions.sh

- **Path:** `modules/maintenance/maintenance_actions.sh` | **Language:** bash | **Lines:** 587
- **Summary:** Maintenance Actions — Catalog-driven remediation with a Detect -> Resolve -> Verify loop. Remediation tiers, previews, confirmations and verification commands are read from config/diagnostic_catalog.json through findings_engine.py.

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Maintenance Actions
# File: modules/maintenance/maintenance_actions.sh
# Version: 0.9.0
#
# Catalog-driven remediation with a Detect -> Resolve -> Verify loop.
# Remediation tiers, previews, confirmations and verification commands
# are read from config/diagnostic_catalog.json through findings_engine.py.
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"

knownstate_source_settings "$KNOWNSTATE_CONFIG"

REPORTS_DIR="${KNOWNSTATE_REPORTS_DIR:-$KNOWNSTATE_ROOT/reports}"
export KNOWNSTATE_REPORTS_DIR="$REPORTS_DIR"
export KNOWNSTATE_SETTINGS_FILE="$KNOWNSTATE_CONFIG"

JOURNAL_RETENTION_DAYS="${JOURNAL_RETENTION_DAYS:-30}"
JOURNAL_MAX_SIZE="${JOURNAL_MAX_SIZE:-500M}"
REPORT_RETENTION_DAYS="${REPORT_RETENTION_DAYS:-30}"
AUTO_CLEAN_EXPIRED_REPORTS="${AUTO_CLEAN_EXPIRED_REPORTS:-false}"

# Catalog verify commands run in a child shell; export the retention value so
# KNOWNSTATE_EXPIRED_REPORTS verification matches the configured window.
export REPORT_RETENTION_DAYS

# Remediation metadata for the action currently being handled.
declare -A REMEDIATION=()

# ------------------------------------------------------------
# Confirmation
# ------------------------------------------------------------

confirm_action() {
    local prompt="$1"
    local answer

    printf '\n'
    warning "$prompt"
    read -r -p "Continue? [y/N]: " answer

    [[ "$answer" =~ ^[Yy]$ ]]
}

# ------------------------------------------------------------
# Administrative access
# ------------------------------------------------------------

require_sudo() {
    if ! command_exists sudo; then
        error "sudo is unavailable."
        return 1
    fi

    info "Administrative authentication may be required."

    sudo -v
}

# ------------------------------------------------------------
# Catalog bridge (no JSON parsing in Bash)
# ------------------------------------------------------------

load_remediation() {
    local finding_id="$1"
    local output key value

    REMEDIATION=()

    if [[ ! -f "$KNOWNSTATE_FINDINGS_ENGINE" ]] || ! command_exists python3; then
        error "Findings engine unavailable; cannot read remediation metadata."
        return 1
    fi

    if ! output=$(python3 "$KNOWNSTATE_FINDINGS_ENGINE" get-remediation \
        "$finding_id" --catalog "$KNOWNSTATE_CATALOG_FILE" 2>/dev/null); then
        error "No catalog remediation metadata for $finding_id."
        return 1
    fi

    while IFS=$'\t' read -r key value; do
        if [[ -n "$key" ]]; then
            REMEDIATION["$key"]="$value"
        fi
    done <<< "$output"

    return 0
}

capture_metric() {
    local command="$1"
    local value

    value=$(bash -c "$command" 2>/dev/null | head -n 1 | awk '{print $1}' || true)

    if [[ "$value" =~ ^[0-9]+$ ]]; then
        printf '%s' "$value"
    fi
}

# ------------------------------------------------------------
# Tier safety gate
# ------------------------------------------------------------
#
# Returns:
#   0  allowed to proceed
#   2  --auto refused for a non-Level-1 remediation
#   3  Level 4 (manual only) refusal
#   4  user cancelled
#   1  catalog metadata unavailable

remediation_gate() {
    local finding_id="$1"
    local auto="${2:-false}"
    local dry_run_as_root="${3:-0}"

    if ! load_remediation "$finding_id"; then
        return 1
    fi

    local level="${REMEDIATION[level]:-2}"
    local description="${REMEDIATION[description]:-}"
    local guidance="${REMEDIATION[guidance]:-}"
    local requires_confirm="${REMEDIATION[requires_confirm]:-true}"
    local dry_run="${REMEDIATION[dry_run]:-}"
    local verify="${REMEDIATION[verify]:-}"
    local what_it_does="${REMEDIATION[what_it_does]:-}"
    local why_safe="${REMEDIATION[why_safe]:-}"

    info "Finding         : $finding_id"
    info "Remediation tier: Level $level"
    if [[ -n "$description" ]]; then
        info "Action          : $description"
    fi

    if (( level >= 4 )); then
        if [[ -n "$what_it_does" ]]; then
            printf '  What to do   : %s\n' "$what_it_does"
        fi
        if [[ -n "$why_safe" ]]; then
            printf '  Why to be careful: %s\n' "$why_safe"
        fi
        warning "Level 4 remediation is manual-only. No command will be executed."
        if [[ -n "$guidance" ]]; then
            printf '  Guidance : %s\n' "$guidance"
        fi
        if [[ -n "$verify" ]]; then
            printf '  Verify   : %s\n' "$verify"
        fi
        return 3
    fi

    if [[ -n "$what_it_does" ]]; then
        printf '  What it does : %s\n' "$what_it_does"
    fi
    if [[ -n "$why_safe" ]]; then
        printf "  Why it's safe: %s\n" "$why_safe"
    fi

    if [[ "$auto" == "true" && "$level" -gt 1 ]]; then
        error "Refusing --auto for Level $level remediation; interactive confirmation is required."
        return 2
    fi

    if [[ -n "$dry_run" ]]; then
        info "Dry-run preview : $dry_run"

        local preview_output preview_status
        if (( dry_run_as_root == 1 )); then
            preview_output=$(sudo bash -c "$dry_run" 2>&1)
            preview_status=$?
        else
            preview_output=$(bash -c "$dry_run" 2>&1)
            preview_status=$?
        fi

        if [[ -n "$preview_output" ]]; then
            printf '%s\n' "$preview_output" | sed 's/^/  /'
        fi

        if (( preview_status != 0 )); then
            warning "Dry-run preview exited with status $preview_status; the preview may be incomplete."
        fi
    fi

    if [[ "$requires_confirm" == "true" ]]; then
        if ! confirm_action "${description:-Apply this remediation?}"; then
            return 4
        fi
    fi

    return 0
}

# ------------------------------------------------------------
# Detect -> Resolve -> Verify
# ------------------------------------------------------------

run_verification() {
    local finding_id="$1"
    local before_metric="${2:-}"

    if ! load_remediation "$finding_id"; then
        return 1
    fi

    local verify="${REMEDIATION[verify]:-}"

    section "Verify: After State ($finding_id)"

    if [[ -z "$verify" ]]; then
        info "No catalog verification check is defined."
        return 0
    fi

    info "Check: $verify"

    local output status after_metric
    output=$(bash -c "$verify" 2>&1)
    status=$?
    printf '%s\n' "$output" | sed 's/^/  /'

    if (( status != 0 )); then
        warning "Verification check exited with status $status."
        return 1
    fi

    after_metric=$(printf '%s\n' "$output" | head -n 1 | awk '{print $1}')

    if [[ -n "$before_metric" && "$after_metric" =~ ^[0-9]+$ ]]; then
        if (( after_metric < before_metric )); then
            success "Resolved: metric decreased from ${before_metric} to ${after_metric}."
        elif (( after_metric == before_metric )); then
            notice "Metric unchanged at ${after_metric}; the finding may persist."
        else
            warning "Metric increased from ${before_metric} to ${after_metric}."
        fi
    else
        info "Review the verification output above to confirm resolution."
    fi
}

run_action_cycle() {
    local finding_id="$1"
    local title="$2"
    local auto="$3"
    local dry_run_as_root="$4"
    local action_command="$5"

    section "$title"

    if ! load_remediation "$finding_id"; then
        return 1
    fi

    local verify="${REMEDIATION[verify]:-}"
    local before_metric=""

    section "Detect: Before State ($finding_id)"
    info "Catalog action: ${REMEDIATION[description]:-unavailable}"
    if [[ -n "$verify" ]]; then
        info "Check: $verify"
        before_metric=$(capture_metric "$verify")
        bash -c "$verify" 2>&1 | sed 's/^/  /' || true
    else
        info "No catalog verification check is defined."
    fi

    remediation_gate "$finding_id" "$auto" "$dry_run_as_root"
    local gate_status=$?

    if (( gate_status == 4 )); then
        info "Operation cancelled."
        return 0
    fi

    if (( gate_status != 0 )); then
        return 1
    fi

    if ! bash -c "$action_command"; then
        error "Remediation failed: $action_command"
        return 1
    fi

    run_verification "$finding_id" "$before_metric"
}

# ------------------------------------------------------------
# APT cache cleanup
# ------------------------------------------------------------

clean_package_cache() {
    run_action_cycle \
        "KNOWNSTATE_APT_CACHE_LARGE" \
        "APT Package Cache Cleanup" \
        "false" \
        "0" \
        "sudo apt-get clean"
}

# ------------------------------------------------------------
# Orphaned package cleanup
# ------------------------------------------------------------

remove_orphaned_packages() {
    run_action_cycle \
        "KNOWNSTATE_AUTOREMOVE_CANDIDATES" \
        "Unused Package Removal" \
        "false" \
        "0" \
        "sudo apt-get autoremove"
}

# ------------------------------------------------------------
# Journal cleanup
# ------------------------------------------------------------

clean_journal() {
    if ! command_exists journalctl; then
        error "journalctl is unavailable."
        return 1
    fi

    run_action_cycle \
        "KNOWNSTATE_JOURNAL_SIZE_LARGE" \
        "System Journal Cleanup" \
        "false" \
        "0" \
        "sudo journalctl --vacuum-time=${JOURNAL_RETENTION_DAYS}d --vacuum-size=${JOURNAL_MAX_SIZE}"
}

# ------------------------------------------------------------
# Temporary-file cleanup
# ------------------------------------------------------------

clean_temporary_files() {
    if ! command_exists systemd-tmpfiles; then
        error "systemd-tmpfiles is unavailable."
        return 1
    fi

    # Do not perform cleanup unless this system supports a dry run.
    if ! systemd-tmpfiles --help 2>&1 | grep -q -- '--dry-run'; then
        warning "This system does not advertise systemd-tmpfiles dry-run support."
        warning "Cleanup has been disabled rather than run without a preview."
        return 1
    fi

    run_action_cycle \
        "KNOWNSTATE_OLD_TMP_FILES" \
        "Temporary File Cleanup" \
        "false" \
        "1" \
        "sudo systemd-tmpfiles --clean"
}

# ------------------------------------------------------------
# Old report cleanup (Level 1, optional --auto)
# ------------------------------------------------------------

clean_old_reports() {
    local auto="${1:-false}"
    local finding_id="KNOWNSTATE_EXPIRED_REPORTS"
    local report_dir="$REPORTS_DIR"
    local -a old_reports=()

    section "Old Report Cleanup"
    info "Configured report retention: ${REPORT_RETENTION_DAYS} days plus per-type count caps"

    if ! load_remediation "$finding_id"; then
        return 1
    fi

    local verify="${REMEDIATION[verify]:-}"
    local before_metric=""

    if [[ ! -d "$report_dir" ]]; then
        info "Reports directory does not exist yet."
        return 0
    fi

    if [[ -n "$verify" ]]; then
        section "Detect: Before State ($finding_id)"
        info "Check: $verify"
        before_metric=$(capture_metric "$verify")
        bash -c "$verify" 2>&1 | sed 's/^/  /' || true
    fi

    if [[ ! -f "$KNOWNSTATE_RETENTION_ENGINE" ]] || ! command_exists python3; then
        error "Report retention engine unavailable; no reports were removed."
        return 1
    fi

    mapfile -t old_reports < <(
        python3 "$KNOWNSTATE_RETENTION_ENGINE" select \
            --reports-dir "$report_dir" \
            --all \
            --days "$REPORT_RETENTION_DAYS" \
            --settings "$KNOWNSTATE_CONFIG" 2>/dev/null
    )

    if (( ${#old_reports[@]} == 0 )); then
        success "No reports exceed age or per-type count retention."
        return 0
    fi

    info "Reports eligible for removal: ${#old_reports[@]}"
    printf '\n'
    printf '  %s\n' "${old_reports[@]}"

    remediation_gate "$finding_id" "$auto" "0"
    local gate_status=$?

    if (( gate_status == 4 )); then
        info "Operation cancelled."
        return 0
    fi

    if (( gate_status != 0 )); then
        return 1
    fi

    local deleted=0
    local failed=0
    local file

    for file in "${old_reports[@]}"; do
        if rm -f -- "$file"; then
            ((deleted += 1))
        else
            error "Failed to remove: $file"
            ((failed += 1))
        fi
    done

    if (( failed == 0 )); then
        success "Removed ${deleted} report file(s) beyond age or per-type count retention."
    else
        warning "Removed ${deleted} file(s), but ${failed} failed."
        return 1
    fi

    run_verification "$finding_id" "$before_metric"
}

# ------------------------------------------------------------
# Package index refresh
# ------------------------------------------------------------

update_package_index() {
    section "APT Package Index Refresh"

    if ! confirm_action \
        "This will download current package repository indexes."
    then
        info "Operation cancelled."
        return 0
    fi

    require_sudo || return 1

    if sudo apt-get update; then
        success "Package indexes refreshed."
    else
        error "Package index refresh failed."
        return 1
    fi
}

# ------------------------------------------------------------
# Package upgrades
# ------------------------------------------------------------

upgrade_packages() {
    run_action_cycle \
        "KNOWNSTATE_UPDATES_AVAILABLE" \
        "Package Upgrades" \
        "false" \
        "0" \
        "sudo apt-get upgrade"
}

# ------------------------------------------------------------
# Command help
# ------------------------------------------------------------

show_action_help() {
    printf '%s\n' \
        "KNOWNSTATE MAINTENANCE ACTIONS" \
        "" \
        "Usage: knownstate maintenance <action> [--auto]" \
        "" \
        "Actions:" \
        "  audit          Run read-only maintenance audit" \
        "  clean-cache    Clear downloaded APT archives" \
        "  autoremove     Review and remove unused packages" \
        "  journal-clean  Apply configured journal limits" \
        "  temp-clean     Preview and apply systemd temp cleanup" \
        "  clean-reports  Apply age and per-type count report retention" \
        "                 (--auto permits non-interactive Level 1 cleanup)" \
        "  update-index   Refresh APT package lists" \
        "  upgrade        Install available package upgrades" \
        "  help           Display this help" \
        "" \
        "Actions run Detect -> Resolve -> Verify using the remediation" \
        "tier, dry-run preview and verify check from diagnostic_catalog.json."
}

# ------------------------------------------------------------
# Main action dispatcher
# ------------------------------------------------------------

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    action="${1:-help}"
    auto_flag="false"

    if (( $# > 2 )); then
        error "Unexpected extra arguments: ${*:3}"
        show_action_help
        exit 2
    fi

    if (( $# == 2 )); then
        case "$action" in
            clean-reports)
                if [[ "$2" == "--auto" ]]; then
                    auto_flag="true"
                else
                    error "Unknown clean-reports option: $2"
                    show_action_help
                    exit 2
                fi
                ;;
            *)
                # Reject extra arguments before dispatching an action so
                # "clean-cache --help" can never start an operation.
                error "Unexpected extra arguments: $2"
                show_action_help
                exit 2
                ;;
        esac
    fi

    case "$action" in
        clean-cache)
            clean_package_cache
            ;;
        autoremove)
            remove_orphaned_packages
            ;;
        journal-clean)
            clean_journal
            ;;
        temp-clean)
            clean_temporary_files
            ;;
        clean-reports)
            clean_old_reports "$auto_flag"
            ;;
        update-index)
            update_package_index
            ;;
        upgrade)
            upgrade_packages
            ;;
        help|-h|--help)
            show_action_help
            ;;
        *)
            error "Unknown maintenance action: $action"
            show_action_help
            exit 2
            ;;
    esac
fi
```

---

## modules/maintenance/maintenance_audit.sh

- **Path:** `modules/maintenance/maintenance_audit.sh` | **Language:** bash | **Lines:** 237
- **Summary:** Maintenance Audit Module — Read-only audit of reclaimable space and pending maintenance

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Maintenance Audit Module
# File: modules/maintenance/maintenance_audit.sh
# Version: 0.9.0
# Read-only audit of reclaimable space and pending maintenance
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

APT_CACHE_WARN_MB="${APT_CACHE_WARN_MB:-500}"
JOURNAL_WARN_MB="${JOURNAL_WARN_MB:-500}"
TMP_FILE_AGE_DAYS="${TMP_FILE_AGE_DAYS:-7}"
REPORT_RETENTION_DAYS="${REPORT_RETENTION_DAYS:-30}"

# Reject unexpected arguments before any findings file or report is created.
# `help` stays valid because `knownstate maintenance help` forwards it here.
maintenance_audit_help=$(cat <<'HELP'
KNOWNSTATE MAINTENANCE AUDIT

Usage:
    knownstate maintenance
    knownstate maintenance audit
    knownstate maintenance audit --json
    knownstate maintenance audit --full
    knownstate maintenance audit --quiet
    knownstate maintenance audit --notify

Read-only audit of reclaimable space and pending updates.
HELP
)
knownstate_parse_report_args "maintenance audit" \
    "knownstate maintenance [audit] [--json|--full|--quiet] [--notify]" \
    "$maintenance_audit_help" "$@"

init_findings "maintenance"

# ------------------------------------------------------------
# APT cache size
# ------------------------------------------------------------

check_apt_cache() {
    section "APT Package Cache Size"

    local cache_dir="/var/cache/apt/archives"
    if [[ ! -d "$cache_dir" ]]; then
        info "APT cache directory not present."
        return
    fi

    local cache_mb
    cache_mb=$(du -sm "$cache_dir" 2>/dev/null | awk '{print $1}')
    cache_mb="${cache_mb:-0}"

    info "APT cache size: ${cache_mb} MB (Threshold: ${APT_CACHE_WARN_MB} MB)"

    if (( cache_mb > APT_CACHE_WARN_MB )); then
        notice "APT cache exceeds ${APT_CACHE_WARN_MB} MB (${cache_mb} MB)."
        record_finding "NOTICE" "KNOWNSTATE_APT_CACHE_LARGE" \
            "APT package cache is ${cache_mb} MB (threshold ${APT_CACHE_WARN_MB} MB)" \
            "du -sm $cache_dir" ""
    else
        success "APT package cache size is within threshold (${cache_mb} MB)."
        record_finding "PASS" "KNOWNSTATE_APT_CACHE_OK" \
            "APT package cache size is within threshold (${cache_mb} MB)" "" ""
    fi
}

# ------------------------------------------------------------
# Orphaned packages (autoremove candidates)
# ------------------------------------------------------------

check_autoremove_candidates() {
    section "Unused / Orphaned Packages"

    if ! command_exists apt-get; then
        return
    fi

    local remv_count
    remv_count=$(apt-get -s autoremove 2>/dev/null | grep -c '^Remv ' || true)

    if (( remv_count > 0 )); then
        notice "${remv_count} unused dependency package(s) eligible for autoremove."
        record_finding "NOTICE" "KNOWNSTATE_AUTOREMOVE_CANDIDATES" \
            "${remv_count} unused dependency package(s) eligible for autoremove" \
            "apt-get -s autoremove reported ${remv_count} packages" ""
    else
        success "No orphaned packages eligible for autoremove."
        record_finding "PASS" "KNOWNSTATE_AUTOREMOVE_NONE" \
            "No orphaned packages eligible for autoremove" "" ""
    fi
}

# ------------------------------------------------------------
# Pending package upgrades
# ------------------------------------------------------------

check_pending_updates() {
    section "Pending Package Upgrades"

    if ! command_exists apt; then
        return
    fi

    local upgradable_count
    upgradable_count=$(apt list --upgradable 2>/dev/null | grep -c '/' || true)

    if (( upgradable_count > 0 )); then
        info "${upgradable_count} package upgrade(s) available."
        record_finding "INFO" "KNOWNSTATE_UPDATES_AVAILABLE" \
            "${upgradable_count} pending package upgrade(s) available" \
            "apt list --upgradable" ""
    else
        success "All installed packages are up to date."
        record_finding "PASS" "KNOWNSTATE_UPDATES_NONE" \
            "System packages are up to date" "" ""
    fi
}

# ------------------------------------------------------------
# Systemd journal disk usage
# ------------------------------------------------------------

check_journal_usage() {
    section "Systemd Journal Disk Usage"

    local journal_dir="/var/log/journal"
    if [[ ! -d "$journal_dir" ]]; then
        info "Persistent journal directory not present."
        return
    fi

    local journal_mb
    journal_mb=$(du -sm "$journal_dir" 2>/dev/null | awk '{print $1}')
    journal_mb="${journal_mb:-0}"

    info "Journal disk usage: ${journal_mb} MB (Threshold: ${JOURNAL_WARN_MB} MB)"

    if (( journal_mb > JOURNAL_WARN_MB )); then
        notice "Systemd journal usage exceeds ${JOURNAL_WARN_MB} MB (${journal_mb} MB)."
        record_finding "NOTICE" "KNOWNSTATE_JOURNAL_SIZE_LARGE" \
            "Systemd journal disk usage is ${journal_mb} MB (threshold ${JOURNAL_WARN_MB} MB)" \
            "du -sm $journal_dir" ""
    else
        success "Systemd journal disk usage is within limits (${journal_mb} MB)."
        record_finding "PASS" "KNOWNSTATE_JOURNAL_SIZE_OK" \
            "Systemd journal disk usage is within limits (${journal_mb} MB)" "" ""
    fi
}

# ------------------------------------------------------------
# Stale temporary files
# ------------------------------------------------------------

check_stale_temp_files() {
    section "Stale Temporary Files (> ${TMP_FILE_AGE_DAYS} days)"

    local old_tmp_count
    old_tmp_count=$(find /tmp /var/tmp -xdev -type f -mtime "+${TMP_FILE_AGE_DAYS}" 2>/dev/null | wc -l)

    if (( old_tmp_count > 0 )); then
        notice "Found ${old_tmp_count} temporary file(s) older than ${TMP_FILE_AGE_DAYS} days."
        record_finding "NOTICE" "KNOWNSTATE_OLD_TMP_FILES" \
            "Found ${old_tmp_count} stale temporary file(s) older than ${TMP_FILE_AGE_DAYS} days" \
            "Scanned /tmp and /var/tmp" ""
    else
        success "No stale temporary files older than ${TMP_FILE_AGE_DAYS} days."
        record_finding "PASS" "KNOWNSTATE_OLD_TMP_NONE" \
            "No stale temporary files exceed age threshold" "" ""
    fi
}

# ------------------------------------------------------------
# Expired Knownstate report files
# ------------------------------------------------------------

check_expired_reports() {
    section "Knownstate Report Retention (age ${REPORT_RETENTION_DAYS}d + per-type caps)"

    local report_dir="${KNOWNSTATE_REPORTS_DIR:-$KNOWNSTATE_ROOT/reports}"
    if [[ ! -d "$report_dir" ]]; then
        info "Reports directory not created yet."
        return
    fi

    local expired_count="0"
    if [[ -f "$KNOWNSTATE_RETENTION_ENGINE" ]] && command_exists python3; then
        expired_count=$(python3 "$KNOWNSTATE_RETENTION_ENGINE" count \
            --reports-dir "$report_dir" \
            --all \
            --days "$REPORT_RETENTION_DAYS" \
            --settings "$KNOWNSTATE_CONFIG" 2>/dev/null || printf '0')
    fi

    if [[ ! "$expired_count" =~ ^[0-9]+$ ]]; then
        expired_count="0"
    fi

    if (( expired_count > 0 )); then
        notice "Found ${expired_count} report file(s) beyond age or per-type count retention."
        record_finding "NOTICE" "KNOWNSTATE_EXPIRED_REPORTS" \
            "Found ${expired_count} historical report(s) beyond age or per-type count retention" \
            "Directory: $report_dir; Age: ${REPORT_RETENTION_DAYS} days" ""
    else
        success "All Knownstate reports are within age and per-type count retention."
        record_finding "PASS" "KNOWNSTATE_EXPIRED_REPORTS_NONE" \
            "All Knownstate reports are within age and per-type count retention" "" ""
    fi
}

# ------------------------------------------------------------
# Main execution
# ------------------------------------------------------------

run_maintenance_audit() {
    banner
    check_apt_cache
    check_autoremove_candidates
    check_pending_updates
    check_journal_usage
    check_stale_temp_files
    check_expired_reports
}

knownstate_finish_report_module "maintenance" "KNOWNSTATE MAINTENANCE AUDIT" \
    run_maintenance_audit "knownstate maintenance audit --full"
```
