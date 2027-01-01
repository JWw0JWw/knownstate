# Knownstate Agent Mirror — Storage and Packages Modules

- **Bundle:** `07_storage_and_packages.md`
- **Knownstate Version:** `0.9.0`
- **Included Files:** 3

## Table of Contents

- [modules/packages/package_audit.sh](#modulespackagespackage_auditsh)
- [modules/storage/duplicate_scan.py](#modulesstorageduplicate_scanpy)
- [modules/storage/storage_audit.sh](#modulesstoragestorage_auditsh)
---

## modules/packages/package_audit.sh

- **Path:** `modules/packages/package_audit.sh` | **Language:** bash | **Lines:** 165
- **Summary:** Package Inventory & Database Audit Module — Read-only package manager health and inventory audit

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Package Inventory & Database Audit Module
# File: modules/packages/package_audit.sh
# Version: 0.9.0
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
```

---

## modules/storage/duplicate_scan.py

- **Path:** `modules/storage/duplicate_scan.py` | **Language:** python | **Lines:** 776
- **Summary:** Duplicate File Scanner — Duplicate detection using file size and SHA-256, classified into cleanup tiers. Scanning stays read-only; --clean adds an explicit, per-group interactive review that always keeps one verified copy.

```python
#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Duplicate File Scanner
# File: modules/storage/duplicate_scan.py
# Version: 0.9.0
#
# Duplicate detection using file size and SHA-256, classified into
# cleanup tiers. Scanning stays read-only; --clean adds an explicit,
# per-group interactive review that always keeps one verified copy.
# ============================================================

import argparse
import csv
import hashlib
import os
import sys
from collections import defaultdict
from datetime import datetime
from pathlib import Path


# ------------------------------------------------------------
# Configuration
# ------------------------------------------------------------

KNOWNSTATE_ROOT = Path(
    os.environ.get("KNOWNSTATE_ROOT") or Path(__file__).resolve().parents[2]
)
REPORT_DIR = Path(
    os.environ.get("KNOWNSTATE_REPORTS_DIR", str(KNOWNSTATE_ROOT / "reports"))
)
SETTINGS_PATH = Path(
    os.environ.get(
        "KNOWNSTATE_SETTINGS_FILE",
        str(KNOWNSTATE_ROOT / "config/settings.conf"),
    )
)

LIB_DIR = KNOWNSTATE_ROOT / "lib"
if str(LIB_DIR) not in sys.path:
    sys.path.insert(0, str(LIB_DIR))

try:
    import report_retention
except ImportError:
    report_retention = None

try:
    import notify_engine
except ImportError:
    notify_engine = None

DEFAULT_MIN_SIZE_MIB = 1
PREFIX_HASH_SIZE = 4 * 1024  # 4 KiB fast first-pass filter
HASH_CHUNK_SIZE = 4 * 1024 * 1024  # 4 MiB

EXCLUDED_DIR_NAMES = {
    ".cache",
    ".thumbnails",
    ".mozilla",
    ".vscode",
    "snap",
}

EXCLUDED_RELATIVE_PATHS = {
    Path(".local/share/Trash"),
}

TIER_LABELS = {
    1: "same folder or download copy",
    2: "cross-directory duplicate",
    3: "hidden or system path",
}

TIER1_DIR_NAMES = {"downloads", "download", "staging"}


# ------------------------------------------------------------
# Cleanup tier classification
# ------------------------------------------------------------

def is_hidden(path):
    """Return True when the file or one of its parents is hidden."""

    for part in path.parts:
        if part.startswith(".") and part not in {".", ".."}:
            return True

    return False


def in_download_folder(path):
    """Return True when a parent is a Downloads or staging folder."""

    return any(
        parent.name.casefold() in TIER1_DIR_NAMES
        for parent in path.parents
    )


def classify_tier(paths):
    """Classify a duplicate group into cleanup tiers 1, 2, or 3."""

    # Hidden and system paths are the most sensitive: extra caution.
    if any(is_hidden(path) for path in paths):
        return 3

    # Same filename, same folder, or Download/staging copies.
    names = {path.name for path in paths}
    parents = {path.parent for path in paths}

    if len(names) == 1 or len(parents) == 1:
        return 1

    if any(in_download_folder(path) for path in paths):
        return 1

    return 2


def deletion_plan(paths):
    """Choose one verified keeper and the copies that may be deleted.

    The returned deletions never include the keeper, so a reviewed group
    always keeps at least one verified copy. Fewer than two files means
    there is nothing to delete.
    """

    if len(paths) < 2:
        return None, []

    keeper = paths[0]

    return keeper, [path for path in paths[1:] if path != keeper]


# ------------------------------------------------------------
# File discovery
# ------------------------------------------------------------

def is_excluded_relative(path, root):
    """Return True when path is one of the excluded relative locations."""

    try:
        return path.relative_to(root) in EXCLUDED_RELATIVE_PATHS
    except ValueError:
        return False


def discover_files(root, minimum_size):
    """Find eligible regular files without following symlinks."""

    files_by_size = defaultdict(list)
    scanned_count = 0
    skipped_count = 0

    def handle_walk_error(error):
        nonlocal skipped_count
        skipped_count += 1

    for current_root, directories, filenames in os.walk(
        root,
        topdown=True,
        followlinks=False,
        onerror=handle_walk_error,
    ):
        current_path = Path(current_root)

        # Prevent scanning excluded directories. A path outside the scan
        # root (bind mounts, resolved-root mismatches) is treated as
        # excluded instead of aborting the walk.
        kept_directories = []
        for name in directories:
            candidate = current_path / name
            if name in EXCLUDED_DIR_NAMES or candidate.is_symlink():
                continue
            if is_excluded_relative(candidate, root):
                continue
            kept_directories.append(name)
        directories[:] = kept_directories

        for filename in filenames:
            filepath = current_path / filename

            try:
                file_stat = filepath.stat(follow_symlinks=False)

                # Ignore symbolic links and non-regular files.
                if not filepath.is_file() or filepath.is_symlink():
                    continue

                if file_stat.st_size < minimum_size:
                    continue

                # Record device and inode to identify hard links.
                identity = (file_stat.st_dev, file_stat.st_ino)

                files_by_size[file_stat.st_size].append(
                    (filepath, identity)
                )

                scanned_count += 1

            except (PermissionError, OSError):
                skipped_count += 1

    return files_by_size, scanned_count, skipped_count


# ------------------------------------------------------------
# SHA-256 calculation
# ------------------------------------------------------------

def calculate_sha256(filepath):
    """Calculate a file's SHA-256 hash using bounded memory."""

    digest = hashlib.sha256()

    with filepath.open("rb") as file_handle:
        while True:
            chunk = file_handle.read(HASH_CHUNK_SIZE)

            if not chunk:
                break

            digest.update(chunk)

    return digest.hexdigest()


def calculate_prefix_sha256(filepath):
    """Hash only the first 4 KiB to filter same-size candidates quickly."""

    digest = hashlib.sha256()
    with filepath.open("rb") as file_handle:
        digest.update(file_handle.read(PREFIX_HASH_SIZE))
    return digest.hexdigest()


# ------------------------------------------------------------
# Duplicate verification
# ------------------------------------------------------------

def identify_duplicates(files_by_size):
    """Confirm same-size duplicates with a 4 KiB prefix hash, then full SHA-256."""

    duplicate_groups = []
    candidate_count = sum(
        len(files)
        for files in files_by_size.values()
        if len(files) > 1
    )

    hashed_count = 0
    skipped_count = 0

    for size, files in files_by_size.items():
        if len(files) < 2:
            continue

        prefix_groups = defaultdict(list)
        identities_seen = set()

        for filepath, identity in files:
            # Hard links are the same underlying file, not duplicate data.
            if identity in identities_seen:
                continue

            identities_seen.add(identity)

            try:
                prefix_hash = calculate_prefix_sha256(filepath)
                prefix_groups[prefix_hash].append(filepath)
            except (PermissionError, OSError):
                skipped_count += 1

        for candidates in prefix_groups.values():
            if len(candidates) < 2:
                continue

            groups_by_hash = defaultdict(list)
            for filepath in candidates:
                try:
                    file_hash = calculate_sha256(filepath)
                    hashed_count += 1
                    groups_by_hash[file_hash].append(filepath)
                except (PermissionError, OSError):
                    skipped_count += 1

            for file_hash, matching_files in groups_by_hash.items():
                if len(matching_files) > 1:
                    ordered_files = sorted(
                        matching_files,
                        key=lambda path: str(path).casefold(),
                    )
                    duplicate_groups.append({
                        "size": size,
                        "sha256": file_hash,
                        "tier": classify_tier(ordered_files),
                        "files": ordered_files,
                    })

    return duplicate_groups, candidate_count, hashed_count, skipped_count


# ------------------------------------------------------------
# Report generation
# ------------------------------------------------------------

def write_reports(duplicate_groups):
    """Write human-readable and CSV reports."""

    REPORT_DIR.mkdir(parents=True, exist_ok=True)

    timestamp = datetime.now().strftime("%Y%m%d_%H%M%S_%f")

    text_report = REPORT_DIR / f"duplicates_{timestamp}.txt"
    csv_report = REPORT_DIR / f"duplicates_{timestamp}.csv"

    total_duplicate_files = 0
    recoverable_bytes = 0
    tier_groups = defaultdict(int)
    tier_bytes = defaultdict(int)

    for group in duplicate_groups:
        file_count = len(group["files"])
        total_duplicate_files += file_count
        group_recoverable = group["size"] * (file_count - 1)
        recoverable_bytes += group_recoverable
        tier_groups[group["tier"]] += 1
        tier_bytes[group["tier"]] += group_recoverable

    # Human-readable report.
    with text_report.open("w", encoding="utf-8") as report:
        report.write("KNOWNSTATE - DUPLICATE FILE REPORT\n")
        report.write("=" * 60 + "\n")
        report.write(f"Generated: {datetime.now().isoformat(timespec='seconds')}\n")
        report.write(f"Duplicate groups: {len(duplicate_groups)}\n")
        report.write(f"Files in duplicate groups: {total_duplicate_files}\n")
        report.write(
            f"Potentially recoverable space: "
            f"{format_bytes(recoverable_bytes)}\n"
        )

        for tier in sorted(TIER_LABELS):
            report.write(
                f"Tier {tier} ({TIER_LABELS[tier]}): "
                f"{tier_groups[tier]} groups, "
                f"{format_bytes(tier_bytes[tier])} recoverable\n"
            )

        report.write("\n")

        if not duplicate_groups:
            report.write("No duplicate files were found.\n")

        for number, group in enumerate(duplicate_groups, start=1):
            report.write("-" * 60 + "\n")
            report.write(f"GROUP {number}\n")
            report.write(
                f"Tier: {group['tier']} ({TIER_LABELS[group['tier']]})\n"
            )
            report.write(f"File size: {format_bytes(group['size'])}\n")
            report.write(f"SHA-256: {group['sha256']}\n")

            for filepath in group["files"]:
                report.write(f"  {filepath}\n")

            report.write("\n")

        report.write("=" * 60 + "\n")
        report.write("No files were modified, moved, or deleted.\n")

    # Machine-readable CSV report.
    with csv_report.open("w", newline="", encoding="utf-8") as report:
        writer = csv.writer(report)
        writer.writerow([
            "Group",
            "File Size (bytes)",
            "SHA-256",
            "Tier",
            "File Path",
        ])

        for number, group in enumerate(duplicate_groups, start=1):
            for filepath in group["files"]:
                writer.writerow([
                    number,
                    group["size"],
                    group["sha256"],
                    group["tier"],
                    str(filepath),
                ])

    return text_report, csv_report, total_duplicate_files, recoverable_bytes


# ------------------------------------------------------------
# Interactive Level 2 cleanup review
# ------------------------------------------------------------

def review_duplicates(duplicate_groups):
    """Delete confirmed duplicate copies while keeping one verified copy.

    Every group previews its keeper and candidates, needs an explicit
    'y' answer, re-verifies the content hashes, and never removes the
    last verified copy of a group.

    Returns 0 when the review finished and 1 when it needs a terminal.
    """

    if not sys.stdin.isatty():
        print(
            "\nERROR: --clean requires an interactive terminal so every "
            "deletion is explicitly confirmed.",
            file=sys.stderr,
        )
        print("No files were deleted.", file=sys.stderr)
        return 1

    deleted_count = 0
    reclaimed_bytes = 0

    print("\n" + "=" * 60)
    print("INTERACTIVE DUPLICATE REVIEW (LEVEL 2)")
    print("=" * 60)
    print("One verified copy is always preserved in every group.")
    print("No file is deleted without an explicit 'y' confirmation.")

    for number, group in enumerate(duplicate_groups, start=1):
        keeper, deletions = deletion_plan(group["files"])

        if keeper is None or not deletions:
            continue

        print("\n" + "-" * 60)
        print(
            f"GROUP {number}/{len(duplicate_groups)} - "
            f"Tier {group['tier']} ({TIER_LABELS[group['tier']]})"
        )
        print(f"File size: {format_bytes(group['size'])}")
        print(f"SHA-256: {group['sha256']}")
        print(f"Preserve: {keeper}")

        for filepath in deletions:
            print(f"Delete:   {filepath}")

        print(
            f"Delete {len(deletions)} cop(y/ies) and keep {keeper}? [y/N]: ",
            end="",
        )

        try:
            answer = sys.stdin.readline().strip().casefold()
        except KeyboardInterrupt:
            print("\nReview interrupted; stopping.")
            break

        if answer not in {"y", "yes"}:
            print("Skipped.")
            continue

        if not keeper.is_file():
            print(
                f"Skipped: the preserved copy disappeared: {keeper}",
                file=sys.stderr,
            )
            continue

        try:
            if calculate_sha256(keeper) != group["sha256"]:
                print(
                    f"Skipped: the preserved copy changed: {keeper}",
                    file=sys.stderr,
                )
                continue

        except (PermissionError, OSError) as read_error:
            print(
                f"Skipped: the preserved copy is unreadable: {read_error}",
                file=sys.stderr,
            )
            continue

        for filepath in deletions:
            # Never delete the last verified copy of a group.
            if not keeper.is_file():
                print(
                    "Stopping: the preserved copy is missing.",
                    file=sys.stderr,
                )
                break

            try:
                if (
                    not filepath.is_file()
                    or filepath.stat().st_size != group["size"]
                    or calculate_sha256(filepath) != group["sha256"]
                ):
                    print(f"Skipped: copy changed since the scan: {filepath}")
                    continue

                filepath.unlink()
                deleted_count += 1
                reclaimed_bytes += group["size"]
                print(f"Deleted: {filepath}")

            except (PermissionError, OSError) as delete_error:
                print(
                    f"Failed to delete {filepath}: {delete_error}",
                    file=sys.stderr,
                )

    print("\n" + "=" * 60)
    print(f"Deleted files: {deleted_count}")
    print(f"Reclaimed space: {format_bytes(reclaimed_bytes)}")
    print("At least one verified copy of every reviewed group was kept.")

    return 0


# ------------------------------------------------------------
# Formatting
# ------------------------------------------------------------

def format_bytes(value):
    """Convert bytes to a readable storage measurement."""

    units = ["B", "KiB", "MiB", "GiB", "TiB"]
    amount = float(value)

    for unit in units:
        if amount < 1024 or unit == units[-1]:
            return f"{amount:.2f} {unit}"

        amount /= 1024

    return f"{amount:.2f} TiB"


# ------------------------------------------------------------
# Main
# ------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(
        description="Read-only duplicate file detection for Knownstate."
    )

    parser.add_argument(
        "--scan-dir",
        default=os.environ.get("DUPLICATE_SCAN_DIR", str(Path.home())),
        help="Directory to scan (default: $DUPLICATE_SCAN_DIR or $HOME).",
    )

    parser.add_argument(
        "--min-size-mib",
        type=float,
        default=None,
        help="Minimum file size to examine in MiB (default: $DUPLICATE_MIN_SIZE_MIB or 1).",
    )

    parser.add_argument(
        "--clean",
        "--review",
        action="store_true",
        dest="clean",
        help=(
            "Interactively review duplicate groups and delete confirmed "
            "copies, always preserving one verified copy per group."
        ),
    )

    parser.add_argument(
        "--full",
        action="store_true",
        help="Stream the complete terminal output, including scan phases.",
    )

    parser.add_argument(
        "--quiet",
        action="store_true",
        help="Print only totals and the report paths.",
    )

    parser.add_argument(
        "--progress",
        action="store_true",
        help="Show the discovery/hash/report phase lines (folded by default).",
    )

    parser.add_argument(
        "--notify",
        action="store_true",
        help="Send a desktop notification after the report (requires a GUI/D-Bus session).",
    )

    args = parser.parse_args()

    minimum_mib = args.min_size_mib

    if minimum_mib is None:
        try:
            minimum_mib = float(
                os.environ.get("DUPLICATE_MIN_SIZE_MIB", DEFAULT_MIN_SIZE_MIB)
            )
        except ValueError:
            parser.error("DUPLICATE_MIN_SIZE_MIB must be numeric.")

    if minimum_mib < 0:
        parser.error("Minimum file size cannot be negative.")

    minimum_size = int(minimum_mib * 1024 * 1024)

    scan_root = Path(args.scan_dir).expanduser()

    if not scan_root.is_dir():
        print(f"\nERROR: Scan directory does not exist: {scan_root}", file=sys.stderr)
        sys.exit(1)

    scan_root = scan_root.resolve()

    if args.full:
        print("\nKNOWNSTATE - DUPLICATE FILE SCAN")
        print("=" * 60)
        print(f"Scan location: {scan_root}")
        print(f"Minimum file size: {format_bytes(minimum_size)}")
        print("Excluded: cache directories and user Trash")
        if args.clean:
            print("Operation: READ ONLY SCAN + CONFIRMED CLEANUP REVIEW")
        else:
            print("Operation: READ ONLY")
        print()
    elif args.quiet:
        # Quiet prints only the totals and report paths below.
        pass
    else:
        print("\nKNOWNSTATE - DUPLICATE FILE SCAN (read only)")
        print(
            f"Location: {scan_root} · Minimum: {format_bytes(minimum_size)} "
            "· Excluded: caches, Trash"
        )
        if args.clean:
            print("Operation: READ ONLY SCAN + CONFIRMED CLEANUP REVIEW")
        else:
            print("Operation: READ ONLY")
        print("Scanning…")

    if args.full or args.progress:
        print("[1/3] Discovering eligible files...")

    files_by_size, scanned_count, discovery_skips = discover_files(
        scan_root,
        minimum_size,
    )

    candidate_count = sum(
        len(files)
        for files in files_by_size.values()
        if len(files) > 1
    )

    if args.full:
        print(f"Eligible files found: {scanned_count:,}")
        print(f"Files in same-size candidate groups: {candidate_count:,}")
        print(f"Files skipped due to access errors: {discovery_skips:,}")

    if args.full or args.progress:
        print("\n[2/3] Comparing SHA-256 hashes...")

    groups, candidates, hashed, hash_skips = identify_duplicates(
        files_by_size
    )

    if args.full:
        print(f"Candidate files: {candidates:,}")
        print(f"Files hashed: {hashed:,}")
        print(f"Hashing errors: {hash_skips:,}")
        print(f"Duplicate groups confirmed: {len(groups):,}")

    if args.full or args.progress:
        print("\n[3/3] Generating reports...")

    text_report, csv_report, duplicate_files, recoverable = write_reports(
        groups
    )

    if report_retention is not None:
        try:
            report_retention.prune_type(
                REPORT_DIR,
                "duplicates",
                settings_path=SETTINGS_PATH,
                quiet=True,
            )
        except Exception as exc:
            print(
                f"[INFO] Automatic report retention skipped: {exc}",
                file=sys.stderr,
            )

    if notify_engine is not None:
        try:
            notify_engine.notify_duplicates(
                groups,
                text_report,
                total_files=duplicate_files,
                recoverable_bytes=recoverable,
                deliver=(
                    args.notify
                    or os.environ.get("KNOWNSTATE_TIMER_NOTIFY") == "1"
                ),
                notify_send=os.environ.get(
                    "KNOWNSTATE_NOTIFY_SEND", "notify-send"
                ),
                dry_run=os.environ.get("KNOWNSTATE_NOTIFY_DRY_RUN") == "1",
            )
        except Exception as exc:
            print(
                f"[INFO] Desktop notification skipped: {exc}",
                file=sys.stderr,
            )

    if args.quiet:
        print(f"Duplicate groups: {len(groups):,}")
        print(f"Files in duplicate groups: {duplicate_files:,}")
        print(f"Potentially recoverable space: {format_bytes(recoverable)}")
        print(f"Text report: {text_report}")
        print(f"CSV report:  {csv_report}")
    else:
        print("\n" + "=" * 60)
        print("DUPLICATE SCAN SUMMARY")
        print("=" * 60)
        print(f"Duplicate groups: {len(groups):,}")
        print(f"Files in duplicate groups: {duplicate_files:,}")
        print(f"Potentially recoverable space: {format_bytes(recoverable)}")

        for tier in sorted(TIER_LABELS):
            tier_group_count = sum(
                1 for group in groups if group["tier"] == tier
            )
            print(
                f"Tier {tier} groups ({TIER_LABELS[tier]}): "
                f"{tier_group_count:,}"
            )

        print(f"Text report: {text_report}")
        print(f"CSV report:  {csv_report}")

        if not args.clean:
            print("\nNo files were modified, moved, or deleted.")

    if discovery_skips or hash_skips:
        print(
            "\nWARNING: Some files could not be examined. "
            "The results may be incomplete."
        )

    if args.clean:
        if not groups:
            print("\nNo duplicate groups to review.")
            return

        sys.exit(review_duplicates(groups))


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nScan interrupted by user.", file=sys.stderr)
        sys.exit(130)
    except OSError as error:
        print(f"\nERROR: {error}", file=sys.stderr)
        sys.exit(1)
```

---

## modules/storage/storage_audit.sh

- **Path:** `modules/storage/storage_audit.sh` | **Language:** bash | **Lines:** 412
- **Summary:** Storage Audit Module — Read-only disk usage, large files, and duplicate summary

```bash
#!/usr/bin/env bash

# ============================================================
# KNOWNSTATE - Storage Audit Module
# File: modules/storage/storage_audit.sh
# Version: 0.9.0
# Read-only disk usage, large files, and duplicate summary
# ============================================================

set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KNOWNSTATE_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

source "$KNOWNSTATE_ROOT/lib/common.sh"

KNOWNSTATE_CONFIG="${KNOWNSTATE_SETTINGS_FILE:-$KNOWNSTATE_ROOT/config/settings.conf}"
knownstate_source_settings "$KNOWNSTATE_CONFIG"

LARGE_FILE_SIZE="${LARGE_FILE_SIZE:-+500M}"
OLD_DOWNLOAD_DAYS="${OLD_DOWNLOAD_DAYS:-180}"
# Additional colon-separated glob patterns excluded from the large-file scan.
LARGE_FILE_EXCLUDE_PATHS="${LARGE_FILE_EXCLUDE_PATHS:-}"

# ------------------------------------------------------------
# Mounted filesystems overview
# ------------------------------------------------------------

check_filesystems() {
    section "Mounted Filesystem Overview"
    df -hT -x tmpfs -x devtmpfs -x squashfs 2>/dev/null || df -h
}

# ------------------------------------------------------------
# Shared $HOME scan
# ------------------------------------------------------------

HOME_SCAN_LOADED=0
HOME_SCAN_DATA=""

# Walk $HOME once into a temporary cache file and reuse the size/mtime/path
# records for top-directory, large-file, and old-Downloads checks.
load_home_scan() {
    if (( HOME_SCAN_LOADED == 1 )); then
        return 0
    fi
    HOME_SCAN_LOADED=1
    HOME_SCAN_DATA=$(mktemp "${TMPDIR:-/tmp}/knownstate_home_scan.XXXXXX" 2>/dev/null) || {
        HOME_SCAN_DATA=""
        return 0
    }
    if [[ ! -d "$HOME" ]]; then
        return 0
    fi
    find "$HOME" -xdev -type f -printf '%s\t%T@\t%p\n' \
        > "$HOME_SCAN_DATA" 2>/dev/null || true
}

cleanup_home_scan() {
    if [[ -n "$HOME_SCAN_DATA" && -f "$HOME_SCAN_DATA" ]]; then
        rm -f -- "$HOME_SCAN_DATA"
    fi
    HOME_SCAN_DATA=""
    HOME_SCAN_LOADED=0
}

# Convert find-style -size values such as +1G or +500M to bytes.
large_file_threshold_bytes() {
    local raw="${1:-+1G}" number unit multiplier
    raw="${raw#[+-]}"
    if [[ ! "$raw" =~ ^([0-9]+)([cwbkKMGTP]?)$ ]]; then
        printf '%s\n' $(( 1024 * 1024 * 1024 ))
        return 0
    fi
    number="${BASH_REMATCH[1]}"
    unit="${BASH_REMATCH[2]}"
    case "$unit" in
        c) multiplier=1 ;;
        w) multiplier=2 ;;
        b|"") multiplier=512 ;;
        k|K) multiplier=1024 ;;
        M) multiplier=$(( 1024 * 1024 )) ;;
        G) multiplier=$(( 1024 * 1024 * 1024 )) ;;
        T) multiplier=$(( 1024 * 1024 * 1024 * 1024 )) ;;
        P) multiplier=$(( 1024 * 1024 * 1024 * 1024 * 1024 )) ;;
    esac
    printf '%s\n' $(( 10#$number * multiplier ))
}

# Built-in $HOME/.cache/* plus the configured LARGE_FILE_EXCLUDE_PATHS.
large_file_exclusions() {
    printf '%s\n' "$HOME/.cache/*"

    if [[ -z "$LARGE_FILE_EXCLUDE_PATHS" ]]; then
        return 0
    fi

    printf '%s\n' "$LARGE_FILE_EXCLUDE_PATHS" | tr ':' '\n' | sed '/^$/d'
}

# ------------------------------------------------------------
# Top space consumers in $HOME
# ------------------------------------------------------------

check_home_top_dirs() {
    section "Top Directories in $HOME"

    load_home_scan
    if [[ -z "$HOME_SCAN_DATA" || ! -s "$HOME_SCAN_DATA" ]]; then
        info "No files found under $HOME."
        return 0
    fi

    local home_prefix="${HOME%/}/"
    awk -F'\t' -v prefix="$home_prefix" -v home="${HOME%/}" '
        function human(bytes) {
            if (bytes >= 1073741824) return sprintf("%.1fG", bytes / 1073741824)
            if (bytes >= 1048576) return sprintf("%.1fM", bytes / 1048576)
            if (bytes >= 1024) return sprintf("%.1fK", bytes / 1024)
            return sprintf("%dB", bytes)
        }
        index($3, prefix) == 1 {
            rest = substr($3, length(prefix) + 1)
            if (rest !~ /\//) next
            split(rest, parts, "/")
            totals[parts[1]] += $1
        }
        END {
            for (name in totals) {
                printf "%s\t%s/%s\n", human(totals[name]), home, name
            }
        }
    ' "$HOME_SCAN_DATA" | sort -hr | head -n 15 || true
}

# ------------------------------------------------------------
# Large files in $HOME
# ------------------------------------------------------------

check_large_files() {
    section "Large Files in $HOME (${LARGE_FILE_SIZE})"

    load_home_scan
    local threshold
    threshold=$(large_file_threshold_bytes "$LARGE_FILE_SIZE")

    local -a exclusions=()
    mapfile -t exclusions < <(large_file_exclusions)

    local -a large_files=()
    local size_bytes file_path pattern excluded
    while IFS=$'\t' read -r size_bytes _ file_path; do
        excluded=0
        for pattern in "${exclusions[@]}"; do
            if [[ -n "$pattern" && "$file_path" == $pattern ]]; then
                excluded=1
                break
            fi
        done
        (( excluded == 1 )) && continue
        large_files+=("${size_bytes}"$'\t'"$file_path")
    done < <(
        awk -F'\t' -v limit="$threshold" \
            '$1 ~ /^[0-9]+$/ && ($1 + 0) > (limit + 0) { print $0 }' \
            "${HOME_SCAN_DATA:-/dev/null}"
    )

    if (( ${#large_files[@]} == 0 )); then
        success "No files larger than ${LARGE_FILE_SIZE} found in $HOME."
        record_finding "PASS" "KNOWNSTATE_LARGE_FILES_NONE" \
            "No files larger than ${LARGE_FILE_SIZE} found in $HOME" "" ""
        return
    fi

    mapfile -t large_files < <(
        printf '%s\n' "${large_files[@]}" | sort -nr -t $'\t' -k1,1 | head -n 20
    )

    notice "Found ${#large_files[@]} file(s) larger than ${LARGE_FILE_SIZE}:"
    local entry size_hr
    for entry in "${large_files[@]}"; do
        size_bytes="${entry%%$'\t'*}"
        file_path="${entry#*$'\t'}"
        size_hr=$(numfmt --to=iec-i --suffix=B "$size_bytes" 2>/dev/null || printf '%s B' "$size_bytes")
        printf '  %-10s  %s\n' "$size_hr" "$file_path"
    done

    record_finding "NOTICE" "KNOWNSTATE_LARGE_FILES_FOUND" \
        "Found ${#large_files[@]} large file(s) exceeding ${LARGE_FILE_SIZE} in $HOME" \
        "Top consumer: ${large_files[0]#*$'\t'}" ""
}

# ------------------------------------------------------------
# Stale files in ~/Downloads
# ------------------------------------------------------------

check_old_downloads() {
    section "Old Files in Downloads (> ${OLD_DOWNLOAD_DAYS} days)"

    local downloads="${HOME%/}/Downloads"
    if [[ ! -d "$downloads" ]]; then
        info "$downloads does not exist."
        return
    fi

    load_home_scan
    local now cutoff_seconds age_seconds mtime file_path
    now=$(date '+%s')
    cutoff_seconds=$(( OLD_DOWNLOAD_DAYS * 86400 ))
    local -a old_entries=()

    while IFS=$'\t' read -r _ mtime file_path; do
        mtime="${mtime%%.*}"
        [[ "$mtime" =~ ^[0-9]+$ ]] || continue
        age_seconds=$(( now - mtime ))
        if (( age_seconds > cutoff_seconds )); then
            old_entries+=("${mtime}"$'\t'"$file_path")
        fi
    done < <(
        awk -F'\t' -v prefix="${downloads}/" \
            'index($3, prefix) == 1 { print $0 }' \
            "${HOME_SCAN_DATA:-/dev/null}"
    )

    local old_count=${#old_entries[@]}
    if (( old_count == 0 )); then
        success "No files older than ${OLD_DOWNLOAD_DAYS} days in Downloads."
        record_finding "PASS" "KNOWNSTATE_OLD_DOWNLOADS_NONE" \
            "No stale files older than ${OLD_DOWNLOAD_DAYS} days in Downloads" "" ""
    else
        notice "Found ${old_count} file(s) in Downloads older than ${OLD_DOWNLOAD_DAYS} days."
        local old_mtime
        while IFS=$'\t' read -r old_mtime file_path; do
            printf '  %s  %s\n' \
                "$(date -d "@${old_mtime}" '+%Y-%m-%d' 2>/dev/null || printf 'unknown')" \
                "$file_path"
        done < <(printf '%s\n' "${old_entries[@]}" | sort -n -t $'\t' -k1,1) |
            head -n 15 || true
        record_finding "NOTICE" "KNOWNSTATE_OLD_DOWNLOADS_FOUND" \
            "Found ${old_count} file(s) in Downloads older than ${OLD_DOWNLOAD_DAYS} days" \
            "Directory: $downloads" ""
    fi
}

# ------------------------------------------------------------
# Latest duplicate scan summary
# ------------------------------------------------------------

check_duplicate_summary() {
    section "Duplicate File Scan Summary"

    local report_dir="${KNOWNSTATE_REPORTS_DIR:-$KNOWNSTATE_ROOT/reports}"
    local latest_dup=""

    if [[ -d "$report_dir" ]]; then
        latest_dup=$(ls -1t "$report_dir"/duplicates_*.csv 2>/dev/null | head -n 1 || true)
    fi

    if [[ -z "$latest_dup" || ! -f "$latest_dup" ]]; then
        info "No duplicate scan report found yet. Run 'knownstate duplicates' to scan."
        record_finding "INFO" "KNOWNSTATE_DUPLICATE_NO_SCAN" \
            "No prior duplicate file scan report exists" "" ""
        return
    fi

    local dup_rows
    dup_rows=$(tail -n +2 "$latest_dup" 2>/dev/null | wc -l)
    info "Latest duplicate report: $(basename "$latest_dup")"

    local tier1=0 tier2=0 tier3=0
    local tier_counts=""

    if command_exists python3; then
        tier_counts=$(python3 - "$latest_dup" 2>/dev/null <<'PY'
import csv
import sys

counts = {1: 0, 2: 0, 3: 0}

with open(sys.argv[1], newline="", encoding="utf-8") as handle:
    reader = csv.DictReader(handle)

    # Older reports predate tier classification.
    if "Tier" not in (reader.fieldnames or []):
        raise SystemExit(2)

    for row in reader:
        try:
            tier = int(row.get("Tier", ""))
        except (TypeError, ValueError):
            continue

        if tier in counts:
            counts[tier] += 1

print(counts[1], counts[2], counts[3])
PY
) || true
        read -r tier1 tier2 tier3 <<< "${tier_counts:-0 0 0}"
    fi

    if (( dup_rows == 0 )); then
        success "Zero duplicate files recorded in latest scan."
        record_finding "PASS" "KNOWNSTATE_DUPLICATE_NONE" \
            "Latest duplicate scan found zero duplicate files" "" ""
    elif [[ -n "$tier_counts" ]]; then
        notice "Latest scan lists ${dup_rows} duplicate file entries (Tier 1: ${tier1}, Tier 2: ${tier2}, Tier 3: ${tier3})."
        record_finding "NOTICE" "KNOWNSTATE_DUPLICATE_FILES" \
            "Latest duplicate scan lists ${dup_rows} duplicate file entries" \
            "Report: $(basename "$latest_dup"); Tier 1: ${tier1}; Tier 2: ${tier2}; Tier 3 (hidden/sensitive): ${tier3}" ""

        if (( tier3 > 0 )); then
            notice "Tier 3 duplicates touch hidden or system paths; review them manually before cleanup."
        fi
    else
        notice "Latest scan lists ${dup_rows} duplicate file entries."
        record_finding "NOTICE" "KNOWNSTATE_DUPLICATE_FILES" \
            "Latest duplicate scan lists ${dup_rows} duplicate file entries" \
            "Report: $(basename "$latest_dup") (pre-tier format; rescan for tiers)" ""
    fi
}

# ------------------------------------------------------------
# Filesystem integrity & mount analysis (read-only)
# ------------------------------------------------------------

# Decode the octal escapes used by fstab(5) for spaces, tabs, newlines,
# and backslashes in mount paths (\040, \011, \012, \134).
decode_fstab_path() {
    printf '%b' "$1"
}

check_mount_integrity() {
    section "Filesystem Mount Integrity"

    local ro_mounts=""
    if command_exists findmnt; then
        ro_mounts=$(findmnt -rn -t ext4,ext3,ext2,xfs,btrfs,vfat,ntfs3 \
            -o SOURCE,TARGET,FSTYPE,OPTIONS 2>/dev/null \
            | awk '$4 ~ /(^|,)ro(,|$)/ {print $0}')
    fi

    local missing_mounts="" mount_target
    if [[ -r /etc/fstab ]] && command_exists findmnt; then
        while read -r fs_spec fs_file fs_vfstype fs_mntops _ _; do
            [[ -z "$fs_spec" || "$fs_spec" == \#* ]] && continue
            [[ "$fs_vfstype" == "swap" || "$fs_file" == "none" ]] && continue
            [[ ",${fs_mntops}," == *",noauto,"* ]] && continue

            mount_target=$(decode_fstab_path "$fs_file")
            if ! findmnt -rn --target "$mount_target" >/dev/null 2>&1; then
                missing_mounts+="${mount_target} (${fs_spec})"$'\n'
            fi
        done < /etc/fstab
    fi

    local mount_issues=0

    if [[ -n "$ro_mounts" ]]; then
        critical "Read-only block filesystem mount(s) detected:"
        printf '  %s\n' "$ro_mounts"
        record_finding "CRITICAL" "KNOWNSTATE_RO_MOUNT_DETECTED" \
            "One or more block filesystems are mounted read-only" \
            "$ro_mounts" ""
        mount_issues=1
    fi

    if [[ -n "$missing_mounts" ]]; then
        warning "Configured /etc/fstab mount(s) are not currently mounted:"
        printf '%s' "$missing_mounts" | sed 's/^/  /'
        record_finding "WARN" "KNOWNSTATE_FSTAB_MISSING_MOUNT" \
            "One or more /etc/fstab entries are not mounted" \
            "$(printf '%s' "$missing_mounts" | tr '\n' '; ')" ""
        mount_issues=1
    fi

    if (( mount_issues == 0 )); then
        success "All /etc/fstab block filesystems are mounted read-write cleanly."
        record_finding "PASS" "KNOWNSTATE_MOUNTS_OK" \
            "All configured filesystems are mounted read-write cleanly" "" ""
    fi
}

# ------------------------------------------------------------
# Main execution
# ------------------------------------------------------------

# Tests source this module to exercise helpers without a full audit run.
if [[ -n "${KNOWNSTATE_STORAGE_AUDIT_NO_AUTORUN:-}" ]]; then
    return 0 2>/dev/null || exit 0
fi

knownstate_parse_report_args "storage" \
    "knownstate storage [--json|--full|--quiet] [--notify]" "" "$@"

# Start findings only after flags validate so invalid usage leaks nothing.
init_findings "storage"

run_storage_audit() {
    banner
    check_filesystems
    check_mount_integrity
    check_home_top_dirs
    check_large_files
    check_old_downloads
    check_duplicate_summary
    cleanup_home_scan
}

knownstate_finish_report_module "storage" "KNOWNSTATE STORAGE AUDIT" \
    run_storage_audit "knownstate storage --full"
```
