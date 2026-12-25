#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Software Inventory & Persistence Drift Engine
# File: lib/drift_engine.py
# Version: 0.8.1
# ============================================================

import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime
from pathlib import Path
from typing import Any, Dict, List, Optional


# Resolve the checkout beside this file; KNOWNSTATE_ROOT wins when exported.
KNOWNSTATE_ROOT = Path(
    os.environ.get("KNOWNSTATE_ROOT") or Path(__file__).resolve().parent.parent
)


def snapshot_dir() -> Path:
    override = os.environ.get("KNOWNSTATE_SNAPSHOT_DIR")
    if override:
        return Path(override)
    return KNOWNSTATE_ROOT / "snapshots"


def baseline_file() -> Path:
    return snapshot_dir() / "software_baseline.json"


def security_baseline_file() -> Path:
    return snapshot_dir() / "security_baseline.json"


def network_baseline_file() -> Path:
    return snapshot_dir() / "network_baseline.json"


def write_json_atomic(path: Path, payload: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = None
    try:
        descriptor, temporary = tempfile.mkstemp(
            prefix=f".{path.name}.",
            suffix=".tmp",
            dir=str(path.parent),
        )
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, indent=2)
        os.replace(temporary, path)
        temporary = None
    finally:
        if temporary:
            try:
                os.unlink(temporary)
            except OSError:
                pass


SECURITY_GROUPS = ("sudo", "admin")
SECURITY_CONFIG_FILES = (
    Path("/etc/fstab"),
    Path("/etc/ufw/ufw.conf"),
    Path("/etc/ssh/sshd_config"),
)


def run_cmd(cmd: List[str]) -> str:
    try:
        res = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=15,
            shell=False,
            check=False,
        )
        return res.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def collect_deb_packages() -> Dict[str, str]:
    pkgs: Dict[str, str] = {}
    if not shutil.which("dpkg-query"):
        return pkgs
    out = run_cmd(["dpkg-query", "-f", "${Status}\t${Package}\t${Version}\n", "-W"])
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) == 3 and parts[0] == "install ok installed":
            pkgs[parts[1]] = parts[2]
    return pkgs


def collect_snap_packages() -> Dict[str, str]:
    snaps: Dict[str, str] = {}
    if not shutil.which("snap"):
        return snaps
    out = run_cmd(["snap", "list"])
    for line in out.splitlines()[1:]:
        parts = line.split()
        if len(parts) >= 3:
            snaps[parts[0]] = f"{parts[1]} (rev {parts[2]})"
    return snaps


def collect_enabled_units() -> List[str]:
    units: List[str] = []
    if not shutil.which("systemctl"):
        return units
    sys_out = run_cmd(["systemctl", "list-unit-files", "--state=enabled", "--no-legend", "--plain"])
    for line in sys_out.splitlines():
        parts = line.split()
        if parts:
            units.append(parts[0])
    usr_out = run_cmd(["systemctl", "--user", "list-unit-files", "--state=enabled", "--no-legend", "--plain"])
    for line in usr_out.splitlines():
        parts = line.split()
        if parts:
            units.append(f"user:{parts[0]}")
    return sorted(set(units))


def collect_cron_digest() -> Dict[str, str]:
    entries: Dict[str, str] = {}
    if shutil.which("crontab"):
        user_cron = run_cmd(["crontab", "-l"])
        if user_cron:
            entries["user_crontab"] = hashlib.sha256(
                user_cron.encode("utf-8")
            ).hexdigest()[:16]

    for cron_dir in ("/etc/cron.d", "/etc/cron.daily", "/etc/cron.hourly", "/etc/cron.weekly"):
        p = Path(cron_dir)
        if p.is_dir():
            files = sorted(f.name for f in p.iterdir() if not f.name.startswith("."))
            entries[cron_dir] = ",".join(files)
    return entries


def collect_autostart() -> Dict[str, str]:
    entries: Dict[str, str] = {}
    autostart_dir = Path.home() / ".config" / "autostart"
    if not autostart_dir.is_dir():
        return entries
    for path in sorted(autostart_dir.glob("*.desktop")):
        if not path.is_file():
            continue
        try:
            entries[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()[:16]
        except OSError:
            continue
    return entries


def collect_user_timers() -> List[str]:
    timers = set()
    timer_dir = Path.home() / ".config" / "systemd" / "user"
    if timer_dir.is_dir():
        for path in sorted(timer_dir.glob("*.timer")):
            if path.is_file():
                timers.add(path.name)
    if shutil.which("systemctl"):
        output = run_cmd(
            ["systemctl", "--user", "list-timers", "--all", "--no-legend", "--plain"]
        )
        for line in output.splitlines():
            for token in line.split():
                if token.endswith(".timer"):
                    timers.add(token)
                    break
    return sorted(timers)


def collect_state() -> Dict[str, Any]:
    return {
        "timestamp": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "deb": collect_deb_packages(),
        "snap": collect_snap_packages(),
        "enabled_units": collect_enabled_units(),
        "autostart": collect_autostart(),
        "user_timers": collect_user_timers(),
        "cron": collect_cron_digest(),
    }

def append_finding(findings_path: Optional[Path], sev: str, fid: str, msg: str, ev: str = "") -> None:
    if not findings_path:
        return
    ts = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    line = f"{ts}\tchanges\t{sev}\t{fid}\t{msg}\t{ev}\t\n"
    with findings_path.open("a", encoding="utf-8") as handle:
        handle.write(line)


def diff_dict(old: Dict[str, str], new: Dict[str, str]) -> Dict[str, List[str]]:
    added = [f"{k} ({new[k]})" for k in sorted(new.keys() - old.keys())]
    removed = [f"{k} ({old[k]})" for k in sorted(old.keys() - new.keys())]
    updated = [
        f"{k}: {old[k]} -> {new[k]}"
        for k in sorted(old.keys() & new.keys())
        if old[k] != new[k]
    ]
    return {"added": added, "removed": removed, "updated": updated}


def analyze_drift(findings_path: Optional[Path] = None, update_baseline: bool = True) -> str:
    current = collect_state()
    out: List[str] = ["\n--- Software Inventory & Persistence Drift ---"]
    baseline = baseline_file()

    if not baseline.is_file():
        write_json_atomic(baseline, current)
        out.append(f"[INFO] Initial software & persistence baseline recorded ({current['timestamp']}).")
        out.append(
            f"[INFO] Tracked: {len(current.get('deb', {}))} DEB packages, "
            f"{len(current.get('snap', {}))} Snaps, "
            f"{len(current.get('enabled_units', []))} enabled units, "
            f"{len(current.get('autostart', {}))} autostart entries, "
            f"{len(current.get('user_timers', []))} user timers."
        )
        append_finding(findings_path, "PASS", "KNOWNSTATE_DRIFT_NONE",
                       "Initial software and persistence baseline recorded")
        return "\n".join(out)

    try:
        previous = json.loads(baseline.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        previous = {}

    out.append(f"[INFO] Baseline Timestamp : {previous.get('timestamp', 'unknown')}")
    out.append(f"[INFO] Current Timestamp  : {current['timestamp']}")

    deb_diff = diff_dict(previous.get("deb", {}), current.get("deb", {}))
    snap_diff = diff_dict(previous.get("snap", {}), current.get("snap", {}))
    autostart_diff = diff_dict(
        previous.get("autostart", {}) or {}, current.get("autostart", {}) or {}
    )

    old_units = set(previous.get("enabled_units", []) or [])
    new_units = set(current.get("enabled_units", []) or [])
    added_units = sorted(new_units - old_units)
    removed_units = sorted(old_units - new_units)
    old_timers = set(previous.get("user_timers", []) or [])
    new_timers = set(current.get("user_timers", []) or [])
    added_timers = sorted(new_timers - old_timers)
    removed_timers = sorted(old_timers - new_timers)

    cron_changed = previous.get("cron", {}) != current.get("cron", {})

    change_count = (
        len(deb_diff["added"]) + len(deb_diff["removed"]) + len(deb_diff["updated"])
        + len(snap_diff["added"]) + len(snap_diff["removed"]) + len(snap_diff["updated"])
        + len(added_units) + len(removed_units)
        + len(autostart_diff["added"]) + len(autostart_diff["removed"])
        + len(autostart_diff["updated"])
        + len(added_timers) + len(removed_timers)
        + (1 if cron_changed else 0)
    )

    if change_count == 0:
        out.append("[PASS] No package, service, or cron changes detected since last baseline.")
        append_finding(findings_path, "PASS", "KNOWNSTATE_DRIFT_NONE",
                       "No software or persistence drift detected since last baseline")
    else:
        out.append(f"[NOTICE] Detected {change_count} software/persistence change(s) since baseline:")
        for label, items in [
            ("DEB Added", deb_diff["added"]),
            ("DEB Updated", deb_diff["updated"]),
            ("DEB Removed", deb_diff["removed"]),
            ("Snap Added", snap_diff["added"]),
            ("Snap Updated", snap_diff["updated"]),
            ("Snap Removed", snap_diff["removed"]),
            ("Enabled Units Added", added_units),
            ("Enabled Units Removed", removed_units),
            ("Autostart Added", autostart_diff["added"]),
            ("Autostart Updated", autostart_diff["updated"]),
            ("Autostart Removed", autostart_diff["removed"]),
            ("User Timers Added", added_timers),
            ("User Timers Removed", removed_timers),
        ]:
            for entry in items[:15]:
                out.append(f"  [{label}] {entry}")
            if len(items) > 15:
                out.append(f"  [{label}] ... and {len(items) - 15} more")
        if cron_changed:
            out.append("  [Cron] Scheduled cron configuration changed")

        append_finding(findings_path, "NOTICE", "KNOWNSTATE_DRIFT_DETECTED",
                       f"Detected {change_count} software/persistence change(s) since {previous.get('timestamp')}",
                       f"DEB:+{len(deb_diff['added'])}/~{len(deb_diff['updated'])}/-{len(deb_diff['removed'])}, "
                       f"Units:+{len(added_units)}/-{len(removed_units)}, "
                       f"Autostart:+{len(autostart_diff['added'])}/~{len(autostart_diff['updated'])}/-{len(autostart_diff['removed'])}, "
                       f"Timers:+{len(added_timers)}/-{len(removed_timers)}")

    if update_baseline:
        write_json_atomic(baseline, current)

    return "\n".join(out)


def hash_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def collect_privileged_groups() -> Dict[str, List[str]]:
    import grp as grp_module

    groups: Dict[str, List[str]] = {}
    for name in SECURITY_GROUPS:
        try:
            entry = grp_module.getgrnam(name)
        except KeyError:
            continue
        groups[name] = sorted(entry.gr_mem)
    return groups


def collect_config_checksums() -> Dict[str, str]:
    checksums: Dict[str, str] = {}
    for path in SECURITY_CONFIG_FILES:
        if not path.is_file():
            continue
        try:
            checksums[str(path)] = hash_file(path)
        except OSError:
            continue
    return checksums


def collect_security_state() -> Dict[str, Any]:
    return {
        "timestamp": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "groups": collect_privileged_groups(),
        "configs": collect_config_checksums(),
    }


def describe_groups(groups: Dict[str, List[str]]) -> str:
    if not groups:
        return "no privileged groups found"
    return ", ".join(
        f"{name}: {' '.join(members) if members else '(none)'}"
        for name, members in sorted(groups.items())
    )


def group_drift_summary(
    previous: Dict[str, List[str]], current: Dict[str, List[str]]
) -> str:
    changes: List[str] = []
    for name in sorted(set(previous) | set(current)):
        old = set(previous.get(name, []))
        new = set(current.get(name, []))
        added = sorted(new - old)
        removed = sorted(old - new)
        if added:
            changes.append(f"{name} added: {' '.join(added)}")
        if removed:
            changes.append(f"{name} removed: {' '.join(removed)}")
    return "; ".join(changes)


def analyze_security_state() -> str:
    """Compare privileged groups and critical file checksums to a baseline."""

    current = collect_security_state()
    lines: List[str] = []
    baseline = security_baseline_file()

    if not baseline.is_file():
        write_json_atomic(baseline, current)

        if current["groups"]:
            lines.append(
                "PASS\tKNOWNSTATE_SECURITY_GROUPS_BASELINE\t"
                "Privileged-group baseline recorded\t"
                f"{describe_groups(current['groups'])}"
            )
        if current["configs"]:
            lines.append(
                "PASS\tKNOWNSTATE_SECURITY_CONFIG_BASELINE\t"
                "Critical configuration checksum baseline recorded\t"
                f"{', '.join(sorted(current['configs']))}"
            )
        return "\n".join(lines)

    try:
        previous = json.loads(
            baseline.read_text(encoding="utf-8")
        )
    except (OSError, ValueError):
        previous = {}

    previous_groups = previous.get("groups", {})
    previous_configs = previous.get("configs", {})

    if previous_groups:
        if previous_groups == current["groups"]:
            lines.append(
                "PASS\tKNOWNSTATE_SECURITY_GROUPS_OK\t"
                "Privileged group membership matches baseline\t"
                f"{describe_groups(current['groups'])}"
            )
        else:
            lines.append(
                "WARN\tKNOWNSTATE_SECURITY_GROUP_DRIFT\t"
                "Privileged group membership changed since baseline\t"
                f"{group_drift_summary(previous_groups, current['groups'])}"
            )

    if previous_configs:
        changed = sorted(
            path
            for path in set(previous_configs) | set(current["configs"])
            if previous_configs.get(path) != current["configs"].get(path)
        )
        if not changed:
            lines.append(
                "PASS\tKNOWNSTATE_SECURITY_CONFIG_OK\t"
                "Critical configuration checksums match baseline\t"
                f"{', '.join(sorted(current['configs']))}"
            )
        else:
            lines.append(
                "WARN\tKNOWNSTATE_SECURITY_CONFIG_DRIFT\t"
                "Critical configuration checksums changed since baseline\t"
                f"changed or unreadable: {', '.join(changed)}"
            )

    return "\n".join(lines)


def parse_external_listeners(ss_output: str) -> List[str]:
    """Extract normalized externally bound TCP/UDP listeners from ss output."""

    entries = set()
    for line in ss_output.splitlines():
        parts = line.split()
        if len(parts) < 5 or parts[0] == "Netid":
            continue
        netid, state, local_addr = parts[0], parts[1], parts[4]
        if state not in ("LISTEN", "UNCONN") or ":" not in local_addr:
            continue
        address, port = local_addr.rsplit(":", 1)
        if address.startswith("[") and address.endswith("]"):
            address = address[1:-1]
        address = address.split("%", 1)[0]
        if (
            address.startswith("127.")
            or address.startswith("::ffff:127.")
            or address in ("::1", "localhost")
        ):
            continue
        if (
            address.startswith("224.")
            or address.startswith("239.")
            or address.lower().startswith("ff")
        ):
            continue
        if not port.isdigit():
            continue
        marker = 'users:(("'
        program = line.split(marker, 1)[1].split('"', 1)[0] if marker in line else ""
        program = program or "unknown process"
        entries.add(f"{netid}/{port} {address} [{program}]")
    return sorted(entries)


def analyze_network_listeners(
    ss_output: Optional[str] = None, update_baseline: bool = True
) -> str:
    """Initialize or compare externally bound listeners against the baseline."""

    if ss_output is None:
        if not shutil.which("ss"):
            return ""
        ss_output = run_cmd(["ss", "-tulnp"])

    listeners = parse_external_listeners(ss_output)
    baseline = network_baseline_file()
    timestamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")

    if not baseline.is_file():
        if update_baseline:
            write_json_atomic(
                baseline, {"timestamp": timestamp, "listeners": listeners}
            )
        return (
            "INFO\tKNOWNSTATE_NET_LISTENERS_BASELINE\t"
            "Initial external network listener baseline recorded\t"
            f"{len(listeners)} external listener(s)"
        )

    try:
        previous = json.loads(baseline.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        previous = {}
    previous_listeners = previous.get("listeners", []) if isinstance(previous, dict) else []
    if not isinstance(previous_listeners, list):
        previous_listeners = []

    new_listeners = sorted(set(listeners) - set(previous_listeners))
    lines: List[str] = []
    if new_listeners:
        for entry in new_listeners:
            lines.append(
                f"NOTICE\tKNOWNSTATE_NET_NEW_LISTENER\t"
                f"New external network listener detected: {entry}\t"
                f"ss -tulnp listed {entry}"
            )
    else:
        lines.append(
            "PASS\tKNOWNSTATE_NET_LISTENERS_OK\t"
            "No new external network listeners detected\t"
            f"{len(listeners)} external listener(s) match baseline"
        )

    if update_baseline:
        write_json_atomic(baseline, {"timestamp": timestamp, "listeners": listeners})
    return "\n".join(lines)


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "preview"
    usage = (
        "Usage: drift_engine.py [preview | record FINDINGS_FILE | "
        "security-drift | network-drift [--stdin | SS_FILE] | reset]"
    )
    if cmd in ("help", "-h", "--help"):
        print(usage)
        return 0
    if cmd == "record":
        f_path = Path(sys.argv[2]) if len(sys.argv) > 2 and sys.argv[2] else None
        print(analyze_drift(f_path, update_baseline=True))
    elif cmd == "security-drift":
        print(analyze_security_state())
    elif cmd == "network-drift":
        ss_output = None
        if "--stdin" in sys.argv[2:]:
            ss_output = sys.stdin.read()
        elif len(sys.argv) > 2:
            try:
                ss_output = Path(sys.argv[2]).read_text(encoding="utf-8")
            except OSError as exc:
                print(f"Could not read ss output: {exc}", file=sys.stderr)
                return 1
        print(analyze_network_listeners(ss_output))
    elif cmd == "preview":
        print(analyze_drift(None, update_baseline=False))
    elif cmd == "reset":
        baseline = baseline_file()
        if baseline.exists():
            baseline.unlink()
        print(analyze_drift(None, update_baseline=True))
    else:
        print(usage, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
