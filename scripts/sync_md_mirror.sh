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
