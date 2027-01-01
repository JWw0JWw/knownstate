# Knownstate Agent Mirror — Python Engines

- **Bundle:** `04_python_engines.md`
- **Knownstate Version:** `0.9.0`
- **Included Files:** 7

## Table of Contents

- [lib/baseline_engine.py](#libbaseline_enginepy)
- [lib/bundle_engine.py](#libbundle_enginepy)
- [lib/drift_engine.py](#libdrift_enginepy)
- [lib/findings_engine.py](#libfindings_enginepy)
- [lib/notify_engine.py](#libnotify_enginepy)
- [lib/report_retention.py](#libreport_retentionpy)
- [lib/timer_engine.py](#libtimer_enginepy)
---

## lib/baseline_engine.py

- **Path:** `lib/baseline_engine.py` | **Language:** python | **Lines:** 274
- **Summary:** Baseline Snapshot & Trend Analysis Engine

```python
#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Baseline Snapshot & Trend Analysis Engine
# File: lib/baseline_engine.py
# Version: 0.9.0
# ============================================================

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
MAX_HISTORY = 50


def snapshot_file() -> Path:
    override = os.environ.get("KNOWNSTATE_SNAPSHOT_DIR")
    base = Path(override) if override else KNOWNSTATE_ROOT / "snapshots"
    return base / "baseline_history.json"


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


def run_cmd(cmd: List[str]) -> str:
    try:
        res = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=10,
            shell=False,
            check=False,
        )
        return res.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def get_dir_mb(path_str: str) -> int:
    root = Path(path_str)
    if not root.exists():
        return 0

    # du is much faster than walking a large journal tree in Python.
    if shutil.which("du"):
        output = run_cmd(["du", "-sm", str(root)])
        first = output.splitlines()[0].split() if output else []
        if first and first[0].isdigit():
            return int(first[0])

    # Safe fallback when du is unavailable or fails.
    total = 0
    for dirpath, _, filenames in os.walk(root):
        for fname in filenames:
            try:
                total += (Path(dirpath) / fname).stat().st_size
            except OSError:
                pass
    return total // (1024 * 1024)


def parse_failed_units(output: str, prefix: str = "") -> List[str]:
    units: List[str] = []
    for line in output.splitlines():
        parts = line.split()
        if parts:
            units.append(f"{prefix}{parts[0]}")
    return units


def collect_failed_units() -> List[str]:
    if not shutil.which("systemctl"):
        return []
    system_failed = parse_failed_units(
        run_cmd(["systemctl", "--failed", "--no-legend", "--plain"])
    )
    user_failed = parse_failed_units(
        run_cmd(["systemctl", "--user", "--failed", "--no-legend", "--plain"]),
        "user:",
    )
    return sorted(set(system_failed + user_failed))


def collect_metrics() -> Dict[str, Any]:
    st = os.statvfs("/")
    disk_total = st.f_blocks * st.f_frsize
    disk_used = (st.f_blocks - st.f_bfree) * st.f_frsize
    disk_pct = round((disk_used / disk_total) * 100) if disk_total else 0
    inode_pct = round(((st.f_files - st.f_ffree) / st.f_files) * 100) if st.f_files else 0

    mem_info: Dict[str, int] = {}
    try:
        for line in Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
            parts = line.split()
            if len(parts) >= 2:
                mem_info[parts[0].rstrip(":")] = int(parts[1])
    except OSError:
        pass

    mem_tot = mem_info.get("MemTotal", 0)
    mem_avail = mem_info.get("MemAvailable", 0)
    mem_pct = round(((mem_tot - mem_avail) / mem_tot) * 100) if mem_tot else 0

    swap_tot = mem_info.get("SwapTotal", 0)
    swap_free = mem_info.get("SwapFree", 0)
    swap_pct = round(((swap_tot - swap_free) / swap_tot) * 100) if swap_tot else 0

    failed_units = collect_failed_units()

    deb_count = 0
    if shutil.which("dpkg-query"):
        out = run_cmd(["dpkg-query", "-f", "${Status}\n", "-W"])
        deb_count = sum(1 for ln in out.splitlines() if ln == "install ok installed")

    return {
        "timestamp": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "kernel": os.uname().release,
        "disk_pct": disk_pct,
        "inode_pct": inode_pct,
        "mem_pct": mem_pct,
        "swap_pct": swap_pct,
        "journal_mb": get_dir_mb("/var/log/journal"),
        "deb_count": deb_count,
        "failed_units": failed_units,
    }

def load_history(path: Optional[Path] = None) -> List[Dict[str, Any]]:
    if path is None:
        path = snapshot_file()
    if not path.is_file():
        return []
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, list) else []
    except (OSError, ValueError):
        return []


def save_snapshot(snapshot: Dict[str, Any], path: Optional[Path] = None) -> None:
    if path is None:
        path = snapshot_file()
    history = load_history(path)
    history.append(snapshot)
    write_json_atomic(path, history[-MAX_HISTORY:])


def append_finding(findings_path: Optional[Path], sev: str, fid: str, msg: str, ev: str = "") -> None:
    if not findings_path:
        return
    ts = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    line = f"{ts}\ttrends\t{sev}\t{fid}\t{msg}\t{ev}\t\n"
    with findings_path.open("a", encoding="utf-8") as handle:
        handle.write(line)


def analyze_and_record(findings_path: Optional[Path] = None, persist: bool = True) -> str:
    current = collect_metrics()
    history = load_history()
    previous = history[-1] if history else None

    out: List[str] = []
    out.append("\n--- Baseline & Trend Comparison ---")

    if not previous:
        out.append(f"[INFO] Initial baseline snapshot recorded ({current['timestamp']}).")
        out.append(
            f"[INFO] Disk: {current['disk_pct']}% | RAM: {current['mem_pct']}% | "
            f"Journal: {current['journal_mb']} MB | Packages: {current['deb_count']}"
        )
        append_finding(findings_path, "PASS", "KNOWNSTATE_TREND_STABLE",
                       "Initial system baseline snapshot recorded")
        if persist:
            save_snapshot(current)
        return "\n".join(out)

    out.append(f"[INFO] Previous Baseline : {previous.get('timestamp', 'unknown')}")
    out.append(f"[INFO] Current Snapshot  : {current['timestamp']}")

    disk_delta = current["disk_pct"] - int(previous.get("disk_pct", current["disk_pct"]))
    mem_delta = current["mem_pct"] - int(previous.get("mem_pct", current["mem_pct"]))
    jrn_delta = current["journal_mb"] - int(previous.get("journal_mb", current["journal_mb"]))
    pkg_delta = current["deb_count"] - int(previous.get("deb_count", current["deb_count"]))

    out.append(f"[INFO] Root Disk Usage   : {previous.get('disk_pct')}% -> {current['disk_pct']}% ({disk_delta:+d}%)")
    out.append(f"[INFO] Physical RAM Used : {previous.get('mem_pct')}% -> {current['mem_pct']}% ({mem_delta:+d}%)")
    out.append(f"[INFO] Journal Disk Size : {previous.get('journal_mb')} MB -> {current['journal_mb']} MB ({jrn_delta:+d} MB)")
    out.append(f"[INFO] DEB Package Count : {previous.get('deb_count')} -> {current['deb_count']} ({pkg_delta:+d})")

    if previous.get("kernel") != current["kernel"]:
        out.append(f"[NOTICE] Kernel changed  : {previous.get('kernel')} -> {current['kernel']}")

    anomalies = 0
    if disk_delta >= 5:
        out.append(f"[WARN] Root disk usage jumped by {disk_delta:+d}% since last baseline.")
        append_finding(findings_path, "WARN", "KNOWNSTATE_TREND_DISK_SPIKE",
                       f"Root filesystem usage increased by {disk_delta:+d}% since {previous.get('timestamp')}",
                       f"{previous.get('disk_pct')}% -> {current['disk_pct']}%")
        anomalies += 1

    if jrn_delta >= 100:
        out.append(f"[NOTICE] Systemd journal grew by {jrn_delta:+d} MB since last baseline.")
        append_finding(findings_path, "NOTICE", "KNOWNSTATE_TREND_JOURNAL_SPIKE",
                       f"Systemd journal grew by {jrn_delta:+d} MB since {previous.get('timestamp')}",
                       f"{previous.get('journal_mb')} MB -> {current['journal_mb']} MB")
        anomalies += 1

    prev_failed = set(previous.get("failed_units", []))
    new_failed = sorted(set(current["failed_units"]) - prev_failed)
    if new_failed:
        joined = ", ".join(new_failed)
        out.append(f"[WARN] New failed unit(s) since last baseline: {joined}")
        append_finding(findings_path, "WARN", "KNOWNSTATE_TREND_NEW_FAILURES",
                       f"New failed systemd unit(s) since last baseline: {joined}",
                       f"New failures: {joined}")
        anomalies += 1

    if anomalies == 0:
        out.append("[PASS] System metrics are stable compared to previous baseline.")
        append_finding(findings_path, "PASS", "KNOWNSTATE_TREND_STABLE",
                       "System metrics are stable compared to previous baseline")

    if persist:
        save_snapshot(current)
    return "\n".join(out)


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "preview"
    if cmd in ("help", "-h", "--help"):
        print("Usage: baseline_engine.py [record FINDINGS_FILE | preview]")
        return 0
    if cmd == "record":
        f_path = Path(sys.argv[2]) if len(sys.argv) > 2 and sys.argv[2] else None
        print(analyze_and_record(f_path, persist=True))
    elif cmd == "preview":
        print(analyze_and_record(None, persist=False))
    else:
        print("Usage: baseline_engine.py [record FINDINGS_FILE | preview]", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
```

---

## lib/bundle_engine.py

- **Path:** `lib/bundle_engine.py` | **Language:** python | **Lines:** 422
- **Summary:** Support Bundle Redaction Engine — Deterministic redaction of personal and host identifiers plus whitelisted configuration extraction. Standard library only. Tokens: <USER>, <HOME>, <HOST>, <IP_N>, <MAC_N>, <UUID_N>.

```python
#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Support Bundle Redaction Engine
# File: lib/bundle_engine.py
# Version: 0.9.0
# Deterministic redaction of personal and host identifiers plus
# whitelisted configuration extraction. Standard library only.
# Tokens: <USER>, <HOME>, <HOST>, <IP_N>, <MAC_N>, <UUID_N>.
# ============================================================

import getpass
import ipaddress
import os
import re
import socket
import sys
from pathlib import Path

SETTINGS_WHITELIST = (
    "DISK_WARN_PERCENT",
    "DISK_CRIT_PERCENT",
    "INODE_WARN_PERCENT",
    "INODE_CRIT_PERCENT",
    "MEM_WARN_PERCENT",
    "MEM_CRIT_PERCENT",
    "SWAP_WARN_PERCENT",
    "TEMP_WARN_C",
    "TEMP_CRIT_C",
    "MOUNT_IGNORE_PATTERNS",
    "PSI_CPU_WARN_AVG10",
    "PSI_CPU_WARN_AVG60",
    "PSI_MEMORY_WARN_AVG10",
    "PSI_MEMORY_WARN_AVG60",
    "PSI_IO_WARN_AVG10",
    "PSI_IO_WARN_AVG60",
    "BACKUP_EXPECT_DIR",
    "BACKUP_MAX_AGE_DAYS",
    "LARGE_FILE_SIZE",
    "OLD_DOWNLOAD_DAYS",
    "LARGE_FILE_EXCLUDE_PATHS",
    "APT_CACHE_WARN_MB",
    "JOURNAL_WARN_MB",
    "JOURNAL_RETENTION_DAYS",
    "JOURNAL_MAX_SIZE",
    "TMP_FILE_AGE_DAYS",
    "REPORT_RETENTION_DAYS",
    "MAX_REPORTS_OVERVIEW",
    "MAX_REPORTS_HEALTH",
    "MAX_REPORTS_BOOT",
    "MAX_REPORTS_NETWORK",
    "MAX_REPORTS_STORAGE",
    "MAX_REPORTS_HARDWARE",
    "MAX_REPORTS_SECURITY",
    "MAX_REPORTS_PACKAGES",
    "MAX_REPORTS_DIAGNOSTICS",
    "MAX_REPORTS_MAINTENANCE",
    "MAX_REPORTS_DUPLICATES",
    "BOOT_WARN_SECONDS",
    "JOURNAL_WARN_DISTINCT_SIGNATURES",
    "IGNORED_BOOT_UNITS",
    "IGNORED_JOURNAL_REGEX",
    "AUTO_CLEAN_EXPIRED_REPORTS",
    "DUPLICATE_SCAN_DIR",
    "DUPLICATE_MIN_SIZE_MIB",
    "ALLOWED_EXTERNAL_PORTS",
    "BACKUP_MOUNT_DIR",
    "TIMER_INTERVAL_OVERVIEW",
    "TIMER_INTERVAL_HEALTH",
    "TIMER_INTERVAL_BOOT",
    "TIMER_INTERVAL_NETWORK",
    "TIMER_INTERVAL_STORAGE",
    "TIMER_INTERVAL_SECURITY",
    "TIMER_INTERVAL_PACKAGES",
    "TIMER_INTERVAL_MAINTENANCE",
    "TIMER_INTERVAL_HARDWARE",
    "TIMER_INTERVAL_DUPLICATES",
    "TIMER_NOTIFY_ENABLED",
)

SETTINGS_ASSIGNMENT = re.compile(
    r"^\s*(?:export\s+)?([A-Z][A-Z0-9_]*)=(.*)$"
)
BY_UUID_PATH = re.compile(r"/dev/disk/by-uuid/([^\s'\"<>()\[\],;]+)")
UUID_PATTERN = re.compile(
    r"(?<![0-9A-Fa-f-])"
    r"([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-"
    r"[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})"
    r"(?![0-9A-Fa-f-])"
)
MAC_PATTERN = re.compile(
    r"(?<![0-9A-Fa-f])(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}(?![0-9A-Fa-f])"
)
IPV4_PATTERN = re.compile(r"(?<![0-9.])(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?![0-9.])")
IPV6_PATTERN = re.compile(
    r"(?<![0-9A-Za-z:.])(?:[0-9A-Fa-f]{0,4}:){2,7}[0-9A-Fa-f]{0,4}"
    r"(?:\.[0-9]{1,3}){0,3}(?![0-9A-Za-z:.])"
)


def strip_inline_comment(value):
    """Remove an unquoted # comment from a settings value."""

    result = []
    quote = ""
    escaped = False

    for char in value:
        if escaped:
            result.append(char)
            escaped = False
            continue
        if char == "\\" and quote != "'":
            result.append(char)
            escaped = True
            continue
        if quote:
            result.append(char)
            if char == quote:
                quote = ""
            continue
        if char in ("'", '"'):
            quote = char
            result.append(char)
            continue
        if char == "#":
            break
        result.append(char)

    return "".join(result).strip()


def unquote(value):
    value = value.strip()
    if (
        len(value) >= 2
        and value[0] == value[-1]
        and value[0] in ("'", '"')
    ):
        return value[1:-1]
    return value


def load_whitelisted_settings(settings_path):
    """Read only whitelisted keys from settings.conf and local.conf."""

    base = Path(settings_path)
    candidates = [base]
    local = base.with_name("local.conf")
    if local != base:
        candidates.append(local)

    values = {}
    for path in candidates:
        if not path.is_file():
            continue
        try:
            lines = path.read_text(
                encoding="utf-8", errors="replace"
            ).splitlines()
        except OSError:
            continue
        for raw_line in lines:
            if not raw_line.strip() or raw_line.lstrip().startswith("#"):
                continue
            match = SETTINGS_ASSIGNMENT.match(raw_line)
            if not match:
                continue
            key = match.group(1)
            if key not in SETTINGS_WHITELIST:
                continue
            values[key] = unquote(strip_inline_comment(match.group(2)))

    return values


def format_whitelisted_settings(values):
    return "".join(
        f"{key}={values[key]}\n" for key in sorted(values)
    )


class Redactor:
    """Replace personal and host identifiers with stable numbered tokens."""

    def __init__(self, user=None, home=None, hosts=None):
        if user is None:
            user = os.environ.get("USER") or os.environ.get("LOGNAME") or ""
            if not user:
                try:
                    user = getpass.getuser()
                except (KeyError, OSError):
                    user = ""
        if home is None:
            home = os.environ.get("HOME") or ""
            if not home:
                try:
                    home = str(Path.home())
                except (OSError, RuntimeError):
                    home = ""
        if hosts is None:
            host_candidates = []
            for value in (socket.getfqdn(), socket.gethostname()):
                if value and value not in host_candidates:
                    host_candidates.append(value)
            hosts = host_candidates

        self.user = user.strip()
        home = home.strip()
        self.home = home.rstrip("/") if home not in ("", "/") else home

        filtered_hosts = []
        for host in hosts:
            cleaned = (host or "").strip().rstrip(".")
            if not cleaned:
                continue
            if cleaned.lower() in ("localhost", "localhost.localdomain"):
                continue
            if cleaned not in filtered_hosts:
                filtered_hosts.append(cleaned)
        self.hosts = sorted(filtered_hosts, key=len, reverse=True)

        self._ip_tokens = {}
        self._mac_tokens = {}
        self._uuid_tokens = {}

    @staticmethod
    def _token(mapping, key, label):
        token = mapping.get(key)
        if token is None:
            token = f"<{label}_{len(mapping) + 1}>"
            mapping[key] = token
        return token

    def _replace_by_uuid_paths(self, text):
        def replace(match):
            raw = match.group(1)
            token = raw.rstrip(".,")
            suffix = raw[len(token):]
            if UUID_PATTERN.fullmatch(token):
                key = token.lower()
            else:
                key = f"by-uuid:{token.lower()}"
            return self._token(self._uuid_tokens, key, "UUID") + suffix

        return BY_UUID_PATH.sub(replace, text)

    def _replace_uuids(self, text):
        def replace(match):
            value = match.group(1)
            return self._token(self._uuid_tokens, value.lower(), "UUID")

        return UUID_PATTERN.sub(replace, text)

    def _replace_macs(self, text):
        def replace(match):
            value = match.group(0).lower()
            return self._token(self._mac_tokens, value, "MAC")

        return MAC_PATTERN.sub(replace, text)

    def _replace_ips(self, text):
        candidates = []
        for pattern, version in ((IPV6_PATTERN, 6), (IPV4_PATTERN, 4)):
            for match in pattern.finditer(text):
                raw = match.group(0)
                try:
                    address = ipaddress.ip_address(raw)
                except ValueError:
                    continue
                if version == 6 and not isinstance(address, ipaddress.IPv6Address):
                    continue
                if version == 4 and not isinstance(address, ipaddress.IPv4Address):
                    continue
                if address.is_loopback:
                    continue
                candidates.append((match.start(), match.end(), str(address)))

        if not candidates:
            return text

        candidates.sort(key=lambda item: (item[0], -(item[1] - item[0])))
        pieces = []
        last = 0
        for start, end, address in candidates:
            if start < last:
                continue
            pieces.append(text[last:start])
            pieces.append(self._token(self._ip_tokens, address, "IP"))
            last = end
        pieces.append(text[last:])
        return "".join(pieces)

    def _replace_hosts(self, text):
        for host in self.hosts:
            pattern = re.compile(
                rf"(?<![A-Za-z0-9.-]){re.escape(host)}(?![A-Za-z0-9.-])"
            )
            text = pattern.sub("<HOST>", text)
        return text

    def _replace_home(self, text):
        if self.home and self.home != "/":
            text = text.replace(self.home, "<HOME>")
        return text.replace("${HOME}", "<HOME>").replace("$HOME", "<HOME>")

    def _replace_user(self, text):
        if self.user:
            pattern = re.compile(
                rf"(?<![A-Za-z0-9._-]){re.escape(self.user)}(?![A-Za-z0-9._-])"
            )
            text = pattern.sub("<USER>", text)
        return text.replace("${USER}", "<USER>").replace("$USER", "<USER>")

    def redact(self, text):
        text = self._replace_by_uuid_paths(text)
        text = self._replace_uuids(text)
        text = self._replace_macs(text)
        text = self._replace_ips(text)
        text = self._replace_hosts(text)
        text = self._replace_home(text)
        return self._replace_user(text)


def redact_text(text, user=None, home=None, hosts=None):
    return Redactor(user=user, home=home, hosts=hosts).redact(text)


def redact_directory(directory, redactor=None):
    root = Path(directory)
    if not root.is_dir():
        return 0
    redactor = redactor or Redactor()
    processed = 0
    for path in sorted(root.rglob("*")):
        if path.is_symlink() or not path.is_file():
            continue
        original = path.read_text(encoding="utf-8", errors="replace")
        redacted = redactor.redact(original)
        if redacted != original:
            path.write_text(redacted, encoding="utf-8")
        processed += 1
    return processed


USAGE = """Usage: bundle_engine.py redact-dir DIR [--user U] [--home H] [--hostname HOST]
       bundle_engine.py settings-whitelist SETTINGS_FILE"""


def main(argv=None):
    args = list(sys.argv[1:] if argv is None else argv)
    if not args:
        print(USAGE, file=sys.stderr)
        return 2
    command = args.pop(0)

    if command in ("help", "-h", "--help"):
        print(USAGE)
        return 0

    if command == "redact-dir":
        directory = None
        user = None
        home = None
        hosts = []
        index = 0
        while index < len(args):
            arg = args[index]
            if arg in ("--user", "--home", "--hostname"):
                if index + 1 >= len(args):
                    print(USAGE, file=sys.stderr)
                    return 2
                value = args[index + 1]
                if arg == "--user":
                    user = value
                elif arg == "--home":
                    home = value
                else:
                    hosts.append(value)
                index += 2
                continue
            if arg.startswith("-"):
                print(USAGE, file=sys.stderr)
                return 2
            if directory is not None:
                print(USAGE, file=sys.stderr)
                return 2
            directory = arg
            index += 1
        if directory is None:
            print(USAGE, file=sys.stderr)
            return 2
        redactor = Redactor(
            user=user,
            home=home,
            hosts=hosts if hosts else None,
        )
        try:
            redact_directory(directory, redactor)
        except OSError as exc:
            print(f"Could not redact bundle files: {exc}", file=sys.stderr)
            return 1
        return 0

    if command == "settings-whitelist":
        if len(args) != 1:
            print(USAGE, file=sys.stderr)
            return 2
        settings_path = Path(args[0])
        if not settings_path.is_file():
            print(f"Settings file not found: {settings_path}", file=sys.stderr)
            return 1
        values = load_whitelisted_settings(settings_path)
        print(format_whitelisted_settings(values), end="")
        return 0

    print(f"Unknown command: {command}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
```

---

## lib/drift_engine.py

- **Path:** `lib/drift_engine.py` | **Language:** python | **Lines:** 573
- **Summary:** Software Inventory & Persistence Drift Engine

```python
#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Software Inventory & Persistence Drift Engine
# File: lib/drift_engine.py
# Version: 0.9.0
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
```

---

## lib/findings_engine.py

- **Path:** `lib/findings_engine.py` | **Language:** python | **Lines:** 1535
- **Summary:** Unified Findings & Diagnostic Engine

```python
#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Unified Findings & Diagnostic Engine
# File: lib/findings_engine.py
# Version: 0.9.0
# ============================================================

import json
import os
import re
import shlex
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Dict, List, Optional


# Resolve the checkout beside this file so the catalog is found after a
# rename, a relocation, or a non-Git source extract. An already-resolved
# KNOWNSTATE_ROOT wins, so CLI and child-process callers stay authoritative.
KNOWNSTATE_ROOT = Path(
    os.environ.get("KNOWNSTATE_ROOT") or Path(__file__).resolve().parent.parent
)
DEFAULT_CATALOG_PATH = KNOWNSTATE_ROOT / "config" / "diagnostic_catalog.json"

SEVERITY_ORDER = {
    "CRITICAL": 4,
    "WARN": 3,
    "NOTICE": 2,
    "INFO": 1,
    "PASS": 0,
}


@dataclass
class Finding:
    timestamp: str
    module: str
    severity: str
    finding_id: str
    message: str
    evidence: str = ""
    context: Dict[str, str] = field(default_factory=dict)

    @property
    def rank(self) -> int:
        return SEVERITY_ORDER.get(self.severity.upper(), 1)


def parse_context(raw_context: str) -> Dict[str, str]:
    context: Dict[str, str] = {}
    if not raw_context:
        return context
    for pair in raw_context.split(";"):
        if "=" in pair:
            key, value = pair.split("=", 1)
            key = key.strip()
            if key:
                context[key] = value.strip()
    return context


ACTIONABLE_SEVERITIES = ("NOTICE", "WARN", "CRITICAL")
ACTIONABLE_MAX_LEVEL = 3
MANUAL_LEVEL = 4
_PLACEHOLDER_PATTERN = re.compile(r"(?<!\$)\{([A-Z0-9_]+)\}")
_SINGLE_LINE_FORBIDDEN = ("\t", "\r", "\n")
CONTEXT_PLACEHOLDER_TIP = (
    "Tip: pass context like UNIT=apport.service or MOUNT=/home "
    "to fill in placeholders."
)


def extract_placeholders(text: str) -> List[str]:
    if not isinstance(text, str):
        return []
    return _PLACEHOLDER_PATTERN.findall(text)


def catalog_steps(entry: Dict[str, object]) -> List[str]:
    steps = entry.get("next_steps")
    if not isinstance(steps, list):
        return []
    return [step for step in steps if isinstance(step, str)]


def remediation_level(remediation: Dict[str, object]) -> int:
    try:
        return int(remediation.get("level", 2))
    except (TypeError, ValueError):
        return 2


def resolved_commands(finding: Finding, catalog: Dict[str, dict]) -> List[str]:
    entry = catalog.get(finding.finding_id, {})
    return [
        substitute_placeholders(command, finding.context)
        for command in entry.get("diagnostics", [])
    ]


def remediation_entry(finding: Finding, catalog: Dict[str, dict]):
    if finding.severity not in ACTIONABLE_SEVERITIES:
        return None

    remediation = catalog.get(finding.finding_id, {}).get("remediation")
    if not remediation:
        return None

    if remediation_level(remediation) > ACTIONABLE_MAX_LEVEL:
        return None

    return remediation


def is_actionable(finding: Finding, catalog: Dict[str, dict]) -> bool:
    return remediation_entry(finding, catalog) is not None


def actionable_findings(
    findings: List[Finding],
    catalog: Dict[str, dict],
) -> List[Finding]:
    """Return deduplicated ACTIONABLE findings in priority order."""

    unique: Dict[tuple, Finding] = {}

    for finding in findings:
        if not is_actionable(finding, catalog):
            continue

        signature = (finding.finding_id, tuple(resolved_commands(finding, catalog)))
        unique.setdefault(signature, finding)

    return sorted(
        unique.values(),
        key=lambda f: (-f.rank, f.module, f.finding_id),
    )


def load_catalog(catalog_path: Path = DEFAULT_CATALOG_PATH) -> Dict[str, dict]:
    if not catalog_path.is_file():
        return {}
    with catalog_path.open("r", encoding="utf-8") as handle:
        data = json.load(handle)
    return data.get("findings", {})


def load_findings(findings_path: Path) -> List[Finding]:
    findings: List[Finding] = []
    if not findings_path.is_file():
        return findings

    with findings_path.open("r", encoding="utf-8") as handle:
        for raw_line in handle:
            line = raw_line.rstrip("\n")
            if not line:
                continue
            parts = line.split("\t")
            while len(parts) < 7:
                parts.append("")
            ts, module, severity, finding_id, message, evidence, raw_ctx = parts[:7]
            findings.append(
                Finding(
                    timestamp=ts,
                    module=module,
                    severity=severity.upper(),
                    finding_id=finding_id,
                    message=message.replace("\\n", "\n"),
                    evidence=evidence.replace("\\n", "\n"),
                    context=parse_context(raw_ctx),
                )
            )
    return findings


def substitute_placeholders(command: str, context: Dict[str, str]) -> str:
    # SCOPE_FLAG is empty for system units and "--user" for user units.
    values = {"SCOPE_FLAG": "", **context}
    result = command
    for key, value in values.items():
        result = result.replace(f"{{{key}}}", value)
    # An empty optional flag must not leave a double space in the command.
    return re.sub(r"[ \t]{2,}", " ", result).strip()


TIER_LABELS = {
    1: "[Level 1]",
    2: "[Level 2 — preview & confirm]",
    3: "[Level 3 — review & manual confirm]",
    4: "[Level 4 — manual guidance only]",
}


def tier_label(level: int) -> str:
    return TIER_LABELS.get(level, f"[Level {level}]")


def context_arguments(finding: Finding) -> List[str]:
    return [f"{key}={value}" for key, value in finding.context.items()]


def investigate_command(finding: Finding) -> str:
    return shlex.join(
        [
            "knownstate",
            "investigate",
            finding.finding_id,
            *context_arguments(finding),
        ]
    )


def resolve_command(finding: Finding) -> str:
    return shlex.join(
        ["knownstate", "resolve", finding.finding_id, *context_arguments(finding)]
    )


def compute_counts(findings: List[Finding], catalog: Dict[str, dict]) -> Dict[str, int]:
    counts = {
        "PASS": 0,
        "INFO": 0,
        "NOTICE": 0,
        "WARN": 0,
        "CRITICAL": 0,
        "ACTIONABLE": 0,
    }
    for item in findings:
        sev = item.severity if item.severity in counts else "INFO"
        counts[sev] += 1

    # ACTIONABLE is defined once and reused for rendering, so the
    # reported count always matches the rendered actionable items.
    counts["ACTIONABLE"] = len(actionable_findings(findings, catalog))
    return counts


def determine_overall_status(counts: Dict[str, int]) -> str:
    if counts["CRITICAL"] > 0:
        return "CRITICAL (Immediate Investigation Required)"
    if counts["WARN"] > 0:
        return "REVIEW (Warnings Detected)"
    if counts["NOTICE"] > 0:
        return "HEALTHY (Notices Available)"
    return "HEALTHY"


def render_action_blocks(
    findings: List[Finding],
    catalog: Dict[str, dict],
    actionable_signatures: set,
) -> List[str]:
    lines: List[str] = []

    for finding in findings:
        entry = catalog.get(finding.finding_id, {})
        commands = resolved_commands(finding, catalog)
        signature = (finding.finding_id, tuple(commands))
        tag = " [ACTIONABLE]" if signature in actionable_signatures else ""

        lines.append("")
        lines.append(
            f"[{finding.severity}] {finding.finding_id}{tag} ({finding.module})"
        )
        lines.append(f"  Finding      : {finding.message}")
        if finding.evidence:
            evidence_single = finding.evidence.replace("\n", " | ")
            lines.append(f"  Evidence     : {evidence_single}")
        if entry.get("significance"):
            lines.append(f"  Significance : {entry['significance']}")

        if commands:
            lines.append("  Investigate  :")
            for step, command in enumerate(commands, start=1):
                lines.append(f"    {step}. {command}")
        else:
            lines.append("  Investigate  : Review module output above for details.")
        lines.append(f"  Resolve      : {resolve_command(finding)}")

    return lines


def render_diagnostic_actions(
    findings: List[Finding],
    catalog: Dict[str, dict],
) -> List[str]:
    actionable = actionable_findings(findings, catalog)
    actionable_signatures = {
        (f.finding_id, tuple(resolved_commands(f, catalog))) for f in actionable
    }

    priority: List[Finding] = []
    seen_signatures = set()
    for finding in sorted(
        [f for f in findings if f.severity in ("CRITICAL", "WARN")],
        key=lambda f: (-f.rank, f.module, f.finding_id),
    ):
        signature = (finding.finding_id, tuple(resolved_commands(finding, catalog)))
        if signature in seen_signatures:
            continue
        seen_signatures.add(signature)
        priority.append(finding)

    optional = [f for f in actionable if f.severity == "NOTICE"]

    lines: List[str] = []
    lines.append("------------------------------------------------------------")
    lines.append("DIAGNOSTIC ACTIONS (GENERATED FROM ACTIVE WARNINGS/CRITICALS)")
    lines.append("------------------------------------------------------------")

    if not priority and not optional:
        lines.append("No warnings or critical findings detected. No diagnostic commands required.")
        return lines

    if priority:
        lines.extend(render_action_blocks(priority, catalog, actionable_signatures))
    else:
        lines.append("")
        lines.append("No warnings or critical findings detected.")

    if optional:
        lines.append("")
        lines.append("OPTIONAL / MAINTENANCE ACTIONS (ACTIONABLE NOTICES)")
        lines.append("------------------------------------------------------------")
        lines.extend(render_action_blocks(optional, catalog, actionable_signatures))

    return lines


def render_remediation_candidates(
    findings: List[Finding],
    catalog: Dict[str, dict],
) -> List[str]:
    lines: List[str] = []
    candidates = actionable_findings(findings, catalog)

    if not candidates:
        return lines

    lines.append("")
    lines.append("AUTOMATED & GUIDED REMEDIATION CANDIDATES")
    lines.append("------------------------------------------------------------")

    for finding in candidates:
        rem = catalog.get(finding.finding_id, {}).get("remediation") or {}
        command = substitute_placeholders(rem.get("command", ""), finding.context)
        level = rem.get("level", 2)
        description = rem.get("description", finding.message)
        lines.append(f"  [Level {level}] {description}")
        lines.append(f"            Finding : {finding.message}")
        lines.append(f"            Command : {command or '(no command defined)'}")
        if rem.get("requires_confirm"):
            lines.append("            Confirm : required")
        dry_run = rem.get("dry_run")
        if dry_run:
            lines.append(
                "            Dry-run : "
                + substitute_placeholders(dry_run, finding.context)
            )
        verify = rem.get("verify")
        if verify:
            lines.append(
                "            Verify  : "
                + substitute_placeholders(verify, finding.context)
            )

    return lines


def manual_guidance_findings(
    findings: List[Finding],
    catalog: Dict[str, dict],
) -> List[tuple]:
    items = []

    for finding in findings:
        if finding.severity not in ACTIONABLE_SEVERITIES:
            continue

        remediation = catalog.get(finding.finding_id, {}).get("remediation")
        if not remediation:
            continue

        if remediation_level(remediation) != MANUAL_LEVEL:
            continue

        items.append((finding, remediation))

    return items


def render_manual_guidance(
    findings: List[Finding],
    catalog: Dict[str, dict],
) -> List[str]:
    items = manual_guidance_findings(findings, catalog)
    if not items:
        return []

    lines: List[str] = []
    lines.append("")
    lines.append("MANUAL / HIGH-RISK GUIDANCE (LEVEL 4, NOT AUTO-EXECUTED)")
    lines.append("------------------------------------------------------------")

    for finding, remediation in items:
        lines.append(
            f"  [Level 4] {remediation.get('description', finding.message)}"
        )
        lines.append(f"            Finding : {finding.message}")
        guidance = remediation.get("guidance") or ""
        if guidance:
            lines.append(f"            Guidance: {guidance}")
        verify = remediation.get("verify")
        if verify:
            lines.append(
                "            Verify  : "
                + substitute_placeholders(verify, finding.context)
            )
        lines.append(
            "            Note    : Manual intervention only. No command is executed automatically."
        )

    return lines


def render_module_footer(findings_path: Path, catalog_path: Path) -> str:
    catalog = load_catalog(catalog_path)
    findings = load_findings(findings_path)
    counts = compute_counts(findings, catalog)
    status = determine_overall_status(counts)

    out: List[str] = []
    out.append("")
    out.append("------------------------------------------------------------")
    out.append("MODULE FINDINGS SUMMARY")
    out.append("------------------------------------------------------------")
    out.append(f"Overall Status : {status}")
    out.append(
        f"Breakdown      : {counts['PASS']} Passed | {counts['INFO']} Info | "
        f"{counts['NOTICE']} Notice | {counts['WARN']} Warnings | "
        f"{counts['CRITICAL']} Critical | {counts['ACTIONABLE']} Actionable"
    )

    priority = [
        f for f in findings if f.severity in ("CRITICAL", "WARN", "NOTICE")
    ]
    priority.sort(key=lambda f: (-f.rank, f.finding_id))

    if priority:
        out.append("")
        out.append("Priority Findings:")
        for item in priority:
            entry = catalog.get(item.finding_id, {})
            tag = " [ACTIONABLE]" if is_actionable(item, catalog) else ""
            out.append(f"  - [{item.severity}]{tag} {item.message}")

    out.extend(render_remediation_candidates(findings, catalog))
    out.append("")
    out.extend(render_diagnostic_actions(findings, catalog))
    out.extend(render_manual_guidance(findings, catalog))
    return "\n".join(out)


def render_overview_sections(
    findings_path: Path,
    catalog_path: Path,
    mode: str,
) -> str:
    catalog = load_catalog(catalog_path)
    findings = load_findings(findings_path)
    counts = compute_counts(findings, catalog)
    status = determine_overall_status(counts)

    if mode == "counts":
        return (
            f"{status}\t{counts['PASS']}\t{counts['INFO']}\t"
            f"{counts['NOTICE']}\t{counts['WARN']}\t{counts['CRITICAL']}\t"
            f"{counts['ACTIONABLE']}"
        )

    if mode == "priority":
        out: List[str] = []
        priority = [
            f for f in findings if f.severity in ("CRITICAL", "WARN", "NOTICE")
        ]
        priority.sort(key=lambda f: (-f.rank, f.module, f.finding_id))

        if priority:
            out.append("PRIORITY FINDINGS")
            out.append("------------------------------------------------------------")
            for item in priority:
                entry = catalog.get(item.finding_id, {})
                tag = " [ACTIONABLE]" if is_actionable(item, catalog) else ""
                out.append(
                    f"  - [{item.severity}] {item.finding_id}{tag} "
                    f"({item.module}) {item.message}"
                )

        out.extend(render_remediation_candidates(findings, catalog))
        out.extend(render_manual_guidance(findings, catalog))
        return "\n".join(out)

    if mode == "diagnostics":
        return "\n".join(render_diagnostic_actions(findings, catalog))

    raise ValueError(f"Unknown overview render mode: {mode}")


def digest_fix_commands(finding: Finding, catalog: Dict[str, dict]) -> List[str]:
    commands: List[str] = []
    remediation = catalog.get(finding.finding_id, {}).get("remediation")

    if remediation:
        level = remediation_level(remediation)
        if level <= ACTIONABLE_MAX_LEVEL:
            command = substitute_placeholders(
                remediation.get("command", "") or "", finding.context
            )
            if command:
                commands.append(f"{tier_label(level)} {command}")
        else:
            commands.append(
                f"{tier_label(level)} Manual guidance only — no command is run automatically."
            )

    commands.append(investigate_command(finding))
    return commands


def digest_module_rollup(findings: List[Finding]) -> List[str]:
    modules = sorted({finding.module for finding in findings})
    if len(modules) < 2:
        return []

    counted = {
        name: {"PASS": 0, "NOTICE": 0, "WARN": 0, "CRITICAL": 0}
        for name in modules
    }

    for finding in findings:
        if finding.module in counted and finding.severity in counted[finding.module]:
            counted[finding.module][finding.severity] += 1

    lines = ["MODULE ROLL-UP"]
    for name in modules:
        counts = counted[name]
        lines.append(
            f"  {name:<18} {counts['PASS']} passed · "
            f"{counts['NOTICE']} notice · {counts['WARN']} warn · "
            f"{counts['CRITICAL']} critical"
        )
    return lines


def render_digest(
    mode: str,
    findings_path: Path,
    catalog_path: Path,
    report_path: str,
    title: str,
    hint: str = "",
) -> str:
    """Render the compact terminal digest that accompanies a saved report."""

    catalog = load_catalog(catalog_path)
    findings = load_findings(findings_path)
    counts = compute_counts(findings, catalog)
    status = determine_overall_status(counts)

    if mode == "quiet":
        short_status = status.split(" ", 1)[0]
        return "\n".join(
            [
                f"{title}: {short_status} · {counts['WARN']} warnings, "
                f"{counts['CRITICAL']} critical, "
                f"{counts['ACTIONABLE']} actionable",
                f"Report: {report_path}",
            ]
        )

    concerns: List[str] = []
    concern_count = 0
    seen: set = set()

    priority = [
        finding
        for finding in findings
        if finding.severity in ("CRITICAL", "WARN", "NOTICE")
    ]
    priority.sort(key=lambda f: (-f.rank, f.module, f.finding_id))

    for item in priority:
        signature = (item.finding_id, item.message)
        if signature in seen:
            continue
        seen.add(signature)
        concern_count += 1
        concerns.append(
            f"[{item.severity}] {item.finding_id} ({item.module}) {item.message}"
        )
        for command in digest_fix_commands(item, catalog):
            concerns.append(f"  → {command}")

    lines = [
        "=" * 60,
        f"  {title}",
        "=" * 60,
        f"Overall Status : {status}",
        f"Summary Counts : {counts['PASS']} Passed | {counts['INFO']} Info | "
        f"{counts['NOTICE']} Notice | {counts['WARN']} Warnings | "
        f"{counts['CRITICAL']} Critical | {counts['ACTIONABLE']} Actionable",
        f"Report         : {report_path}",
    ]

    rollup = digest_module_rollup(findings)
    if rollup:
        lines.append("")
        lines.extend(rollup)

    lines.append("")
    lines.append(f"CONCERNS ({concern_count})")
    if concerns:
        lines.extend(concerns)
    else:
        lines.append("No warnings, notices or actionable findings detected.")

    if hint:
        lines.append("")
        lines.append(f"Full detail: {hint}   (report keeps every item)")

    return "\n".join(lines)


def render_investigate(argv: List[str]) -> int:
    catalog_path = DEFAULT_CATALOG_PATH
    finding_id = ""
    context_args: List[str] = []

    index = 0
    while index < len(argv):
        arg = argv[index]
        if arg in ("--catalog", "-c"):
            if index + 1 >= len(argv):
                print("ERROR: --catalog requires a path", file=sys.stderr)
                return 2
            catalog_path = Path(argv[index + 1])
            index += 2
            continue
        if not finding_id:
            finding_id = arg
        else:
            context_args.append(arg)
        index += 1

    if not finding_id:
        print(
            "Usage: findings_engine.py render-investigate FINDING_ID "
            "[KEY=VALUE ...] [--catalog PATH]",
            file=sys.stderr,
        )
        return 2

    if not catalog_path.is_file():
        print(f"[FAIL] Diagnostic catalog not found: {catalog_path}")
        return 1

    catalog = load_catalog(catalog_path)
    entry = catalog.get(finding_id)
    if not entry:
        print(f"[FAIL] Unknown Finding ID: {finding_id}")
        return 1

    context = parse_context_arguments(context_args)
    severity = entry.get("default_severity", "INFO")
    lines: List[str] = []
    lines.append(f"Category     : {entry.get('category', 'unknown')}")
    lines.append(f"Severity     : {severity}")
    lines.append(
        "Title        : "
        + substitute_placeholders(entry.get("title") or "", context)
    )
    lines.append(
        "Significance : "
        + substitute_placeholders(entry.get("significance") or "", context)
    )
    plain_english = entry.get("plain_english")
    if plain_english:
        lines.append(
            "In Plain English : "
            + substitute_placeholders(plain_english, context)
        )

    diagnostics = entry.get("diagnostics", [])
    if isinstance(diagnostics, list) and diagnostics:
        lines.append("")
        lines.append("Recommended Diagnostic Commands:")
        for number, command in enumerate(diagnostics, start=1):
            if isinstance(command, str):
                lines.append(
                    f"  {number}. {substitute_placeholders(command, context)}"
                )

    next_steps = catalog_steps(entry)
    if next_steps:
        lines.append("")
        if severity == "INFO":
            lines.append("What You Can Do (Optional):")
        else:
            lines.append("How to Fix / Next Steps:")
        for number, step in enumerate(next_steps, start=1):
            lines.append(f"  {number}. {substitute_placeholders(step, context)}")

    remediation = entry.get("remediation")
    if isinstance(remediation, dict) and remediation:
        level = remediation_level(remediation)
        lines.append("")
        description = substitute_placeholders(
            remediation.get("description") or "", context
        )
        guidance = substitute_placeholders(
            remediation.get("guidance") or "", context
        )
        what_it_does = substitute_placeholders(
            remediation.get("what_it_does") or "", context
        )
        why_safe = substitute_placeholders(
            remediation.get("why_safe") or "", context
        )

        if level >= MANUAL_LEVEL:
            lines.append("Guided Remediation (Level 4, MANUAL ONLY, NOT AUTO-EXECUTED):")
            lines.append(f"  Action   : {description}")
            if what_it_does:
                lines.append(f"  What to do   : {what_it_does}")
            if why_safe:
                lines.append(f"  Why to be careful: {why_safe}")
            if guidance:
                lines.append(f"  Guidance : {guidance}")
            if remediation.get("verify"):
                lines.append(
                    "  Verify   : "
                    + substitute_placeholders(remediation.get("verify") or "", context)
                )
            lines.append(
                "  Note     : Manual intervention required. No command is executed automatically."
            )
        else:
            confirmation = (
                "requires confirmation"
                if remediation.get("requires_confirm")
                else "no confirmation required"
            )
            lines.append(f"Guided Remediation (Level {level}, {confirmation}):")
            lines.append(f"  Action   : {description}")
            if what_it_does:
                lines.append(f"  What it does : {what_it_does}")
            if why_safe:
                lines.append(f"  Why it's safe: {why_safe}")
            lines.append(
                "  Command  : "
                + substitute_placeholders(remediation.get("command") or "", context)
            )
            if remediation.get("dry_run"):
                lines.append(
                    "  Dry-run  : "
                    + substitute_placeholders(remediation.get("dry_run") or "", context)
                )
            if remediation.get("verify"):
                lines.append(
                    "  Verify   : "
                    + substitute_placeholders(remediation.get("verify") or "", context)
                )

    rendered = "\n".join(lines)
    if extract_placeholders(rendered):
        lines.append("")
        lines.append(CONTEXT_PLACEHOLDER_TIP)
    print("\n".join(lines))
    return 0


def remediation_tsv_fields(
    entry: Dict[str, object],
    remediation: Dict[str, object],
    context: Optional[Dict[str, str]] = None,
) -> List[tuple]:
    def resolved(value: object) -> str:
        text = value if isinstance(value, str) else ""
        return substitute_placeholders(text, context) if context is not None else text

    fields = [
        ("description", resolved(remediation.get("description"))),
        ("command", resolved(remediation.get("command"))),
        ("guidance", resolved(remediation.get("guidance"))),
        (
            "requires_confirm",
            "true" if remediation.get("requires_confirm") else "false",
        ),
        ("dry_run", resolved(remediation.get("dry_run"))),
        ("verify", resolved(remediation.get("verify"))),
        ("what_it_does", resolved(remediation.get("what_it_does"))),
        ("why_safe", resolved(remediation.get("why_safe"))),
    ]
    steps = catalog_steps(entry)
    fields.append(("next_step_count", str(len(steps))))
    for number, step in enumerate(steps, start=1):
        fields.append((f"next_step_{number}", resolved(step)))
    return fields


def get_remediation(argv: List[str]) -> int:
    """Emit remediation metadata as tab-separated key/value lines."""

    catalog_path = DEFAULT_CATALOG_PATH
    finding_id = ""

    index = 0
    while index < len(argv):
        arg = argv[index]
        if arg in ("--catalog", "-c"):
            if index + 1 >= len(argv):
                print("ERROR: --catalog requires a path", file=sys.stderr)
                return 2
            catalog_path = Path(argv[index + 1])
            index += 2
            continue
        if not finding_id:
            finding_id = arg
        index += 1

    if not finding_id:
        print(
            "Usage: findings_engine.py get-remediation FINDING_ID [--catalog PATH]",
            file=sys.stderr,
        )
        return 2

    if not catalog_path.is_file():
        print(f"[FAIL] Diagnostic catalog not found: {catalog_path}", file=sys.stderr)
        return 1

    entry = load_catalog(catalog_path).get(finding_id)
    if not entry:
        print(f"[FAIL] Unknown Finding ID: {finding_id}", file=sys.stderr)
        return 1

    remediation = entry.get("remediation")
    if not isinstance(remediation, dict) or not remediation:
        print(f"[FAIL] No remediation defined for: {finding_id}", file=sys.stderr)
        return 1

    fields = [("level", str(remediation_level(remediation)))]
    fields.extend(remediation_tsv_fields(entry, remediation))
    for key, value in fields:
        print(f"{key}\t{value}")

    return 0


def parse_context_arguments(context_args: List[str]) -> Dict[str, str]:
    context: Dict[str, str] = {}
    for arg in context_args:
        if "=" in arg:
            key, value = arg.split("=", 1)
        else:
            key, value = "UNIT", arg
        if key.strip():
            context[key.strip()] = value.strip()
    return context


def resolve_info(argv: List[str]) -> int:
    """Emit resolved catalog metadata for one finding as key/value lines."""

    catalog_path = DEFAULT_CATALOG_PATH
    finding_id = ""
    context_args: List[str] = []

    index = 0
    while index < len(argv):
        arg = argv[index]
        if arg in ("--catalog", "-c"):
            if index + 1 >= len(argv):
                print("ERROR: --catalog requires a path", file=sys.stderr)
                return 2
            catalog_path = Path(argv[index + 1])
            index += 2
            continue
        if not finding_id:
            finding_id = arg
        else:
            context_args.append(arg)
        index += 1

    if not finding_id:
        print(
            "Usage: findings_engine.py resolve-info FINDING_ID "
            "[KEY=VALUE ...] [--catalog PATH]",
            file=sys.stderr,
        )
        return 2

    if not catalog_path.is_file():
        print(f"[FAIL] Diagnostic catalog not found: {catalog_path}", file=sys.stderr)
        return 1

    entry = load_catalog(catalog_path).get(finding_id)
    if not entry:
        print(f"[FAIL] Unknown Finding ID: {finding_id}", file=sys.stderr)
        return 1

    context = parse_context_arguments(context_args)
    remediation = entry.get("remediation")
    if not isinstance(remediation, dict):
        remediation = {}
    level = remediation_level(remediation) if remediation else None

    fields = [
        ("finding_id", finding_id),
        ("severity", entry.get("default_severity", "INFO")),
        ("title", substitute_placeholders(entry.get("title") or "", context)),
        (
            "plain_english",
            substitute_placeholders(entry.get("plain_english") or "", context),
        ),
        ("level", str(level) if level is not None else ""),
    ]
    fields.extend(remediation_tsv_fields(entry, remediation, context))

    for key, value in fields:
        print(f"{key}\t{value}")

    return 0


def resolve_list(argv: List[str]) -> int:
    """List active findings and resolve commands from an overview report."""

    catalog_path = DEFAULT_CATALOG_PATH
    report_path = ""

    index = 0
    while index < len(argv):
        arg = argv[index]
        if arg in ("--catalog", "-c"):
            if index + 1 >= len(argv):
                print("ERROR: --catalog requires a path", file=sys.stderr)
                return 2
            catalog_path = Path(argv[index + 1])
            index += 2
            continue
        if report_path:
            print(
                "Usage: findings_engine.py resolve-list REPORT_FILE [--catalog PATH]",
                file=sys.stderr,
            )
            return 2
        report_path = arg
        index += 1

    if not report_path:
        print(
            "Usage: findings_engine.py resolve-list REPORT_FILE [--catalog PATH]",
            file=sys.stderr,
        )
        return 2

    path = Path(report_path)
    if not path.is_file():
        print(f"[FAIL] Overview report not found: {report_path}", file=sys.stderr)
        return 1

    catalog = load_catalog(catalog_path) if catalog_path.is_file() else {}
    text = path.read_text(encoding="utf-8", errors="replace")

    active_pattern = re.compile(
        r"\[(NOTICE|WARN|CRITICAL)\]\s+(KNOWNSTATE_[A-Z0-9_]+)"
    )
    resolve_pattern = re.compile(
        r"knownstate\s+resolve\s+(KNOWNSTATE_[A-Z0-9_]+)([^\n]*)"
    )

    severities: Dict[str, str] = {}
    order: List[str] = []
    contexts: Dict[str, List[tuple]] = {}

    def add_context(finding_id: str, args: List[str]) -> None:
        bucket = contexts.setdefault(finding_id, [])
        key = tuple(args)
        if key not in bucket:
            bucket.append(key)

    def split_args(raw: str) -> List[str]:
        try:
            tokens = shlex.split(raw)
        except ValueError:
            tokens = raw.split()
        return [token for token in tokens if "=" in token]

    for line in text.splitlines():
        for match in active_pattern.finditer(line):
            severity, finding_id = match.group(1), match.group(2)
            if finding_id not in severities:
                order.append(finding_id)
                severities[finding_id] = severity
            elif SEVERITY_ORDER.get(severity, 0) > SEVERITY_ORDER.get(
                severities[finding_id], 0
            ):
                severities[finding_id] = severity

        for match in resolve_pattern.finditer(line):
            add_context(match.group(1), split_args(match.group(2)))

    for finding_id, buckets in contexts.items():
        if finding_id in severities:
            continue
        default = catalog.get(finding_id, {}).get("default_severity")
        if default in ("NOTICE", "WARN", "CRITICAL"):
            order.append(finding_id)
            severities[finding_id] = default

    entries: List[tuple] = []
    for finding_id in order:
        severity = severities.get(finding_id)
        if severity not in ("NOTICE", "WARN", "CRITICAL"):
            continue
        for args in contexts.get(finding_id) or [()]:
            entries.append((finding_id, severity, args))

    entries.sort(
        key=lambda item: (
            -SEVERITY_ORDER.get(item[1], 0),
            item[0],
            tuple(item[2]),
        )
    )

    if not entries:
        print("No active NOTICE/WARN/CRITICAL findings in the latest overview report.")
        return 0

    for finding_id, severity, args in entries:
        entry = catalog.get(finding_id, {})
        remediation = entry.get("remediation")
        level = remediation_level(remediation) if remediation else None
        label = tier_label(level) if level is not None else "[Manual review]"
        context = parse_context_arguments(list(args))
        title = substitute_placeholders(entry.get("title", ""), context)
        command = shlex.join(["knownstate", "resolve", finding_id, *args])
        header = f"[{severity}] {label} {finding_id}"
        if title:
            header += f" — {title}"
        print(header)
        print(f"    {command}")

    return 0


def validate_catalog(catalog_path: Path) -> int:
    if not catalog_path.is_file():
        print(f"ERROR: Catalog not found at {catalog_path}", file=sys.stderr)
        return 1

    try:
        with catalog_path.open("r", encoding="utf-8") as handle:
            data = json.load(handle)
    except json.JSONDecodeError as exc:
        print(f"ERROR: Invalid JSON in catalog: {exc}", file=sys.stderr)
        return 1

    if not isinstance(data, dict):
        print("ERROR: Catalog root must be a JSON object.", file=sys.stderr)
        return 1

    findings = data.get("findings")
    if not isinstance(findings, dict) or not findings:
        print("ERROR: Catalog 'findings' object is missing or empty.", file=sys.stderr)
        return 1

    errors = 0
    if data.get("schema_version") != "1.2":
        print("ERROR: Catalog schema_version must be '1.2'.", file=sys.stderr)
        errors += 1

    allowed_placeholders = set()
    placeholder_schema = data.get("placeholder_schema")
    if not isinstance(placeholder_schema, dict):
        print(
            "ERROR: Catalog 'placeholder_schema.allowed' is missing or empty.",
            file=sys.stderr,
        )
        errors += 1
    else:
        raw_allowed = placeholder_schema.get("allowed")
        if (
            not isinstance(raw_allowed, list)
            or not raw_allowed
            or not all(isinstance(item, str) and item.strip() for item in raw_allowed)
        ):
            print(
                "ERROR: Catalog 'placeholder_schema.allowed' is missing or empty.",
                file=sys.stderr,
            )
            errors += 1
        else:
            allowed_placeholders = set(raw_allowed)

    required_keys = {"category", "default_severity", "title", "significance", "diagnostics"}
    used_placeholders = set()

    for fid, entry in findings.items():
        if not fid.startswith("KNOWNSTATE_"):
            print(f"ERROR: Finding ID '{fid}' must start with KNOWNSTATE_", file=sys.stderr)
            errors += 1
        if not isinstance(entry, dict):
            print(f"ERROR: Finding '{fid}' must be a JSON object", file=sys.stderr)
            errors += 1
            continue

        missing = required_keys - set(entry.keys())
        if missing:
            print(f"ERROR: Finding '{fid}' missing keys: {sorted(missing)}", file=sys.stderr)
            errors += 1
        sev = entry.get("default_severity", "")
        if sev not in SEVERITY_ORDER:
            print(f"ERROR: Finding '{fid}' has invalid severity '{sev}'", file=sys.stderr)
            errors += 1

        diagnostics = entry.get("diagnostics")
        if not isinstance(diagnostics, list):
            print(f"ERROR: Finding '{fid}' diagnostics must be a list", file=sys.stderr)
            errors += 1
        else:
            for text in diagnostics:
                if isinstance(text, str):
                    used_placeholders.update(extract_placeholders(text))

        if "plain_english" in entry:
            plain_english = entry.get("plain_english")
            if not isinstance(plain_english, str) or not plain_english.strip():
                print(
                    f"ERROR: Finding '{fid}' plain_english must be a non-empty string",
                    file=sys.stderr,
                )
                errors += 1
            else:
                used_placeholders.update(extract_placeholders(plain_english))

        next_steps = entry.get("next_steps")
        if sev in ("NOTICE", "WARN", "CRITICAL") and "next_steps" not in entry:
            print(
                f"ERROR: Finding '{fid}' missing next_steps for severity {sev}",
                file=sys.stderr,
            )
            errors += 1
        elif "next_steps" in entry:
            if not isinstance(next_steps, list) or not next_steps:
                print(
                    f"ERROR: Finding '{fid}' next_steps must be a non-empty list",
                    file=sys.stderr,
                )
                errors += 1
            else:
                if len(next_steps) < 2 or len(next_steps) > 4:
                    print(
                        f"ERROR: Finding '{fid}' next_steps must contain 2-4 steps",
                        file=sys.stderr,
                    )
                    errors += 1
                for index, step in enumerate(next_steps, start=1):
                    if not isinstance(step, str) or not step.strip():
                        print(
                            f"ERROR: Finding '{fid}' next_steps[{index}] must be a non-empty string",
                            file=sys.stderr,
                        )
                        errors += 1
                        continue
                    used_placeholders.update(extract_placeholders(step))
                    if any(ch in step for ch in _SINGLE_LINE_FORBIDDEN):
                        print(
                            f"ERROR: Finding '{fid}' next_steps[{index}] must be a single-line string without tabs or newlines",
                            file=sys.stderr,
                        )
                        errors += 1

        remediation = entry.get("remediation")
        if remediation is None:
            continue
        if not isinstance(remediation, dict):
            print(f"ERROR: Finding '{fid}' remediation must be an object", file=sys.stderr)
            errors += 1
            continue

        for field_name in ("command", "guidance", "dry_run", "verify"):
            value = remediation.get(field_name)
            if isinstance(value, str):
                used_placeholders.update(extract_placeholders(value))

        level = remediation.get("level")
        if not isinstance(level, int) or isinstance(level, bool) or not 1 <= level <= 4:
            print(
                f"ERROR: Finding '{fid}' remediation.level must be an integer 1-4",
                file=sys.stderr,
            )
            errors += 1
            level = 2

        description = remediation.get("description")
        if not isinstance(description, str) or not description.strip():
            print(
                f"ERROR: Finding '{fid}' remediation.description is required",
                file=sys.stderr,
            )
            errors += 1

        if not isinstance(remediation.get("requires_confirm"), bool):
            print(
                f"ERROR: Finding '{fid}' remediation.requires_confirm must be a boolean",
                file=sys.stderr,
            )
            errors += 1

        for field_name in ("what_it_does", "why_safe"):
            value = remediation.get(field_name)
            if not isinstance(value, str) or not value.strip():
                print(
                    f"ERROR: Finding '{fid}' remediation.{field_name} must be a non-empty string",
                    file=sys.stderr,
                )
                errors += 1
            elif any(ch in value for ch in _SINGLE_LINE_FORBIDDEN):
                print(
                    f"ERROR: Finding '{fid}' remediation.{field_name} must be a single-line string",
                    file=sys.stderr,
                )
                errors += 1
            elif extract_placeholders(value):
                print(
                    f"ERROR: Finding '{fid}' remediation.{field_name} must not use {{KEY}} placeholders",
                    file=sys.stderr,
                )
                errors += 1

        for field_name in ("dry_run", "verify"):
            if field_name not in remediation:
                print(
                    f"ERROR: Finding '{fid}' remediation.{field_name} is required (string or null)",
                    file=sys.stderr,
                )
                errors += 1
            elif remediation[field_name] is not None and not isinstance(
                remediation[field_name], str
            ):
                print(
                    f"ERROR: Finding '{fid}' remediation.{field_name} must be a string or null",
                    file=sys.stderr,
                )
                errors += 1

        if level <= ACTIONABLE_MAX_LEVEL:
            if not isinstance(remediation.get("command"), str) or not remediation["command"].strip():
                print(
                    f"ERROR: Finding '{fid}' Level {level} remediation requires a command",
                    file=sys.stderr,
                )
                errors += 1
        else:
            if not isinstance(remediation.get("guidance"), str) or not remediation["guidance"].strip():
                print(
                    f"ERROR: Finding '{fid}' Level 4 remediation requires guidance",
                    file=sys.stderr,
                )
                errors += 1
            if remediation.get("command"):
                print(
                    f"ERROR: Finding '{fid}' Level 4 remediation must use guidance, not an executable command",
                    file=sys.stderr,
                )
                errors += 1

    if allowed_placeholders:
        undeclared = used_placeholders - allowed_placeholders
        if undeclared:
            print(
                f"ERROR: Undeclared placeholders used in catalog: {sorted(undeclared)}",
                file=sys.stderr,
            )
            errors += 1

    if errors:
        return 1

    print(f"Catalog valid: {len(findings)} finding definitions verified.")
    return 0


TOOL_VERSION = "0.9.0"
JSON_SCHEMA_VERSION = "1.0"


def json_finding_payload(finding: Finding, catalog: Dict[str, dict]) -> dict:
    entry = catalog.get(finding.finding_id, {})
    remediation = entry.get("remediation") or {}
    level = remediation_level(remediation) if remediation else None
    command = None

    if remediation and level is not None and level <= ACTIONABLE_MAX_LEVEL:
        resolved = substitute_placeholders(
            remediation.get("command") or "", finding.context
        )
        command = resolved or None

    return {
        "timestamp": finding.timestamp,
        "module": finding.module,
        "severity": finding.severity,
        "id": finding.finding_id,
        "title": entry.get("title", ""),
        "category": entry.get("category", ""),
        "message": finding.message,
        "evidence": finding.evidence,
        "context": dict(sorted(finding.context.items())),
        "actionable": is_actionable(finding, catalog),
        "remediation_level": level,
        "remediation_command": command,
        "investigate_command": investigate_command(finding),
    }


def json_module_summary(
    findings: List[Finding],
    catalog: Dict[str, dict],
) -> List[dict]:
    modules: List[dict] = []

    for name in sorted({finding.module for finding in findings}):
        module_findings = [f for f in findings if f.module == name]
        counts = compute_counts(module_findings, catalog)
        modules.append(
            {
                "module": name,
                "passed": counts["PASS"],
                "info": counts["INFO"],
                "notice": counts["NOTICE"],
                "warn": counts["WARN"],
                "critical": counts["CRITICAL"],
                "actionable": counts["ACTIONABLE"],
            }
        )

    return modules


def render_json(
    findings_path: Path,
    catalog_path: Path,
    report_path: str,
    command_name: str,
    multi_module: bool = False,
) -> str:
    """Render a deterministic machine-readable snapshot of a saved report."""

    catalog = load_catalog(catalog_path)
    findings = load_findings(findings_path)
    counts = compute_counts(findings, catalog)

    ordered = sorted(
        findings,
        key=lambda f: (-f.rank, f.module, f.finding_id, f.timestamp),
    )

    document = {
        "schema_version": JSON_SCHEMA_VERSION,
        "tool": "knownstate",
        "version": TOOL_VERSION,
        "command": command_name,
        "overall_status": determine_overall_status(counts),
        "counts": {
            "passed": counts["PASS"],
            "info": counts["INFO"],
            "notice": counts["NOTICE"],
            "warn": counts["WARN"],
            "critical": counts["CRITICAL"],
            "actionable": counts["ACTIONABLE"],
        },
        "report_path": report_path,
        "modules": json_module_summary(findings, catalog) if multi_module else [],
        "findings": [json_finding_payload(finding, catalog) for finding in ordered],
    }

    return json.dumps(document, indent=2, ensure_ascii=False)


def main() -> int:
    cli_args = list(sys.argv)
    cli_args.pop(0)

    if not cli_args:
        print(
            "Usage: findings_engine.py (render-module | render-overview | "
            "render-digest | render-json | render-investigate | "
            "get-remediation | resolve-info | resolve-list | "
            "validate-catalog) ...",
            file=sys.stderr,
        )
        return 2

    command = cli_args.pop(0)

    if command == "validate-catalog":
        cat_path = Path(cli_args.pop(0)) if cli_args else DEFAULT_CATALOG_PATH
        return validate_catalog(cat_path)

    if command == "render-module":
        if not cli_args:
            print("Usage: findings_engine.py render-module FINDINGS_FILE [CATALOG_FILE]", file=sys.stderr)
            return 2
        f_path = Path(cli_args.pop(0))
        c_path = Path(cli_args.pop(0)) if cli_args else DEFAULT_CATALOG_PATH
        print(render_module_footer(f_path, c_path))
        return 0

    if command == "render-overview":
        if len(cli_args) < 2:
            print(
                "Usage: findings_engine.py render-overview (counts | priority | diagnostics) FINDINGS_FILE [CATALOG_FILE]",
                file=sys.stderr,
            )
            return 2
        mode = cli_args.pop(0)
        f_path = Path(cli_args.pop(0))
        c_path = Path(cli_args.pop(0)) if cli_args else DEFAULT_CATALOG_PATH
        output = render_overview_sections(f_path, c_path, mode)
        if output:
            print(output)
        return 0

    if command == "render-digest":
        if len(cli_args) < 5:
            print(
                "Usage: findings_engine.py render-digest MODE FINDINGS_FILE "
                "CATALOG_FILE REPORT_PATH TITLE [HINT]",
                file=sys.stderr,
            )
            return 2
        mode = cli_args.pop(0)
        f_path = Path(cli_args.pop(0))
        c_path = Path(cli_args.pop(0))
        report_path = cli_args.pop(0)
        title = cli_args.pop(0)
        hint = cli_args.pop(0) if cli_args else ""
        if mode not in ("compact", "quiet"):
            print(f"Unknown digest mode: {mode}", file=sys.stderr)
            return 2
        print(render_digest(mode, f_path, c_path, report_path, title, hint))
        return 0

    if command == "render-json":
        if len(cli_args) < 4:
            print(
                "Usage: findings_engine.py render-json FINDINGS_FILE "
                "CATALOG_FILE REPORT_PATH COMMAND [--multi-module]",
                file=sys.stderr,
            )
            return 2
        f_path = Path(cli_args.pop(0))
        c_path = Path(cli_args.pop(0))
        report_path = cli_args.pop(0)
        command_name = cli_args.pop(0)
        multi_module = False
        if cli_args:
            option = cli_args.pop(0)
            if option != "--multi-module" or cli_args:
                print(
                    "Usage: findings_engine.py render-json FINDINGS_FILE "
                    "CATALOG_FILE REPORT_PATH COMMAND [--multi-module]",
                    file=sys.stderr,
                )
                return 2
            multi_module = True
        print(
            render_json(
                f_path, c_path, report_path, command_name, multi_module
            )
        )
        return 0

    if command == "render-investigate":
        return render_investigate(cli_args)

    if command == "get-remediation":
        return get_remediation(cli_args)

    if command == "resolve-info":
        return resolve_info(cli_args)

    if command == "resolve-list":
        return resolve_list(cli_args)

    if command == "list-finding-ids":
        cat_path = Path(cli_args.pop(0)) if cli_args else DEFAULT_CATALOG_PATH
        catalog = load_catalog(cat_path)
        if not catalog:
            print(f"[FAIL] Diagnostic catalog not found: {cat_path}", file=sys.stderr)
            return 1
        for finding_id in sorted(catalog):
            print(finding_id)
        return 0

    if command == "list-placeholders":
        cat_path = Path(cli_args.pop(0)) if cli_args else DEFAULT_CATALOG_PATH
        if not cat_path.is_file():
            print(f"[FAIL] Diagnostic catalog not found: {cat_path}", file=sys.stderr)
            return 1
        try:
            data = json.loads(cat_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            print(f"ERROR: Invalid JSON in catalog: {exc}", file=sys.stderr)
            return 1
        allowed = (data.get("placeholder_schema") or {}).get("allowed") or []
        if not allowed:
            print("ERROR: Catalog 'placeholder_schema.allowed' is empty.", file=sys.stderr)
            return 1
        for name in allowed:
            print(name)
        return 0

    print(f"Unknown command: {command}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
```

---

## lib/notify_engine.py

- **Path:** `lib/notify_engine.py` | **Language:** python | **Lines:** 526
- **Summary:** Desktop Notification Engine — Builds concise notify-send payloads, diffs non-passing findings against the previous report of the same type, and degrades quietly on headless or D-Bus-less systems.

```python
#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Desktop Notification Engine
# File: lib/notify_engine.py
# Version: 0.9.0
# Builds concise notify-send payloads, diffs non-passing findings
# against the previous report of the same type, and degrades
# quietly on headless or D-Bus-less systems.
# ============================================================

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime
from pathlib import Path

LIB_DIR = Path(__file__).resolve().parent
if str(LIB_DIR) not in sys.path:
    sys.path.insert(0, str(LIB_DIR))

import findings_engine as fe

NOTIFY_SEVERITIES = ("NOTICE", "WARN", "CRITICAL")

REPORT_LABELS = {
    "overview": "Overview",
    "health": "Health",
    "boot": "Boot",
    "network": "Network",
    "storage": "Storage",
    "hardware": "Hardware",
    "security": "Security",
    "packages": "Packages",
    "diagnostics": "Diagnostics",
    "maintenance": "Maintenance",
    "duplicates": "Duplicate Scan",
}


def default_root():
    return Path(
        os.environ.get(
            "KNOWNSTATE_ROOT",
            str(Path(__file__).resolve().parent.parent),
        )
    )


def default_state_dir():
    return Path(
        os.environ.get(
            "KNOWNSTATE_NOTIFY_STATE_DIR",
            str(default_root() / "snapshots/notifications"),
        )
    )


def default_catalog_path():
    return Path(
        os.environ.get(
            "KNOWNSTATE_CATALOG_FILE",
            str(default_root() / "config/diagnostic_catalog.json"),
        )
    )


def default_log_file():
    return Path(
        os.environ.get(
            "KNOWNSTATE_LOG_FILE",
            str(default_root() / "logs/knownstate.log"),
        )
    )


def log_info(message):
    path = default_log_file()
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("a", encoding="utf-8") as handle:
            handle.write(
                f"[{datetime.now():%Y-%m-%d %H:%M:%S}] [INFO] {message}\n"
            )
    except OSError:
        pass


def format_bytes(value):
    units = ["B", "KiB", "MiB", "GiB", "TiB"]
    amount = float(value)

    for unit in units:
        if amount < 1024 or unit == units[-1]:
            return f"{amount:.2f} {unit}"
        amount /= 1024

    return f"{amount:.2f} TiB"


# ------------------------------------------------------------
# State and diffing
# ------------------------------------------------------------

def state_file(state_dir, report_type):
    return Path(state_dir) / f"{report_type}.json"


def finding_signature(finding):
    context = ";".join(
        f"{key}={finding.context[key]}" for key in sorted(finding.context)
    )
    return "|".join(
        (
            finding.module,
            finding.finding_id,
            context,
            finding.severity,
        )
    )


def load_signatures(path):
    if not path.is_file():
        return set()

    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        log_info(f"notification state unreadable at {path}; starting a new baseline")
        return set()

    signatures = data.get("signatures", [])
    if not isinstance(signatures, list):
        return set()

    return {str(item) for item in signatures}


def save_signatures(path, report_type, signatures):
    payload = {
        "version": 1,
        "type": report_type,
        "updated": datetime.now().isoformat(timespec="seconds"),
        "signatures": sorted(signatures),
    }

    temporary = None
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        descriptor, temporary = tempfile.mkstemp(
            prefix=f".{path.name}.",
            suffix=".tmp",
            dir=str(path.parent),
        )
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, indent=2)
            handle.write("\n")
        os.replace(temporary, path)
        temporary = None
    except OSError as exc:
        log_info(f"unable to save notification state at {path}: {exc}")
    finally:
        if temporary:
            try:
                os.unlink(temporary)
            except OSError:
                pass


# ------------------------------------------------------------
# Payload
# ------------------------------------------------------------

def short_status(status):
    if status.startswith("CRITICAL"):
        return "CRITICAL"
    if status.startswith("REVIEW"):
        return "REVIEW"
    return "HEALTHY"


def notification_urgency(counts):
    if counts.get("CRITICAL", 0) > 0:
        return "critical"
    if counts.get("WARN", 0) > 0:
        return "normal"
    return "low"


def build_report_payload(
    report_type,
    counts,
    status,
    new_findings,
    report_path,
    first_run,
):
    label = REPORT_LABELS.get(report_type, report_type.title())
    title = f"Knownstate {label} — {short_status(status)}"

    lines = [
        f"Status: {status}",
        (
            f"Pass {counts['PASS']} · Info {counts['INFO']} · "
            f"Notice {counts['NOTICE']} · WARN {counts['WARN']} · "
            f"Critical {counts['CRITICAL']} · Actionable {counts['ACTIONABLE']}"
        ),
    ]

    if first_run:
        lines.append("First report — baseline established.")

    if new_findings:
        lines.append(f"New concerns ({len(new_findings)}):")
        for finding in new_findings[:5]:
            lines.append(
                f"  [{finding.severity}] ({finding.module}) {finding.message}"
            )
        if len(new_findings) > 5:
            lines.append(f"  …and {len(new_findings) - 5} more.")
    else:
        lines.append("No new concerns.")

    lines.append(f"Report: {report_path}")
    return title, "\n".join(lines), notification_urgency(counts)


def deliver_notification(
    title,
    body,
    urgency,
    notify_send="notify-send",
    dry_run=False,
):
    if dry_run:
        print(f"TITLE={title}")
        print(f"URGENCY={urgency}")
        print(f"BODY={body}")
        return 0

    binary = notify_send or "notify-send"
    resolved = shutil.which(binary)
    if not resolved:
        log_info(f"desktop notification skipped: '{binary}' is unavailable")
        return 0

    if not any(
        os.environ.get(name)
        for name in ("DBUS_SESSION_BUS_ADDRESS", "DISPLAY", "WAYLAND_DISPLAY")
    ):
        log_info("desktop notification skipped: no graphical/D-Bus session")
        return 0

    try:
        result = subprocess.run(
            [
                resolved,
                "-a",
                "Knownstate",
                "-u",
                urgency,
                "-t",
                "8000",
                title,
                body,
            ],
            capture_output=True,
            text=True,
            check=False,
            timeout=5,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        log_info(f"desktop notification failed: {exc}")
        return 0

    if result.returncode != 0:
        detail = (result.stderr or result.stdout or "").strip()
        log_info(
            "desktop notification failed"
            + (f": {detail}" if detail else f" (exit {result.returncode})")
        )

    return 0


# ------------------------------------------------------------
# Findings reports
# ------------------------------------------------------------

def notify_report(
    report_type,
    findings_path,
    report_path,
    catalog_path=None,
    state_dir=None,
    deliver=False,
    notify_send="notify-send",
    dry_run=False,
):
    findings_file = Path(findings_path)
    if not findings_file.is_file():
        return 0

    state_path = state_file(
        state_dir or default_state_dir(),
        report_type,
    )
    first_run = not state_path.is_file()

    catalog = fe.load_catalog(Path(catalog_path or default_catalog_path()))
    findings = fe.load_findings(findings_file)
    counts = fe.compute_counts(findings, catalog)
    status = fe.determine_overall_status(counts)

    concerns = sorted(
        [
            finding
            for finding in findings
            if finding.severity in NOTIFY_SEVERITIES
        ],
        key=lambda finding: (
            -finding.rank,
            finding.module,
            finding.finding_id,
            finding.message,
        ),
    )

    previous = load_signatures(state_path)
    current_signatures = {finding_signature(finding) for finding in concerns}
    new_findings = [
        finding
        for finding in concerns
        if finding_signature(finding) not in previous
    ]

    save_signatures(state_path, report_type, current_signatures)

    if not deliver:
        return 0

    title, body, urgency = build_report_payload(
        report_type,
        counts,
        status,
        new_findings,
        report_path,
        first_run,
    )
    return deliver_notification(
        title,
        body,
        urgency,
        notify_send=notify_send,
        dry_run=dry_run,
    )


# ------------------------------------------------------------
# Duplicate reports
# ------------------------------------------------------------

def notify_duplicates(
    groups,
    report_path,
    total_files=0,
    recoverable_bytes=0,
    state_dir=None,
    deliver=False,
    notify_send="notify-send",
    dry_run=False,
):
    signatures = sorted(
        f"{group['sha256']}:{group['size']}" for group in groups
    )
    state_path = state_file(
        state_dir or default_state_dir(),
        "duplicates",
    )
    first_run = not state_path.is_file()
    previous = load_signatures(state_path)
    new_groups = [
        signature for signature in signatures if signature not in previous
    ]

    save_signatures(state_path, "duplicates", set(signatures))

    if not deliver:
        return 0

    groups_count = len(groups)
    status = "REVIEW" if groups_count else "HEALTHY"
    title = f"Knownstate Duplicate Scan — {status}"

    lines = [
        f"Status: {status}",
        (
            f"Groups {groups_count} · Files {total_files} · "
            f"Recoverable {format_bytes(recoverable_bytes)}"
        ),
    ]

    if first_run:
        lines.append("First report — baseline established.")

    if new_groups:
        lines.append(f"New duplicate groups: {len(new_groups)}")
    else:
        lines.append("No new duplicate groups.")

    lines.append(f"Report: {report_path}")

    return deliver_notification(
        title,
        "\n".join(lines),
        "normal" if new_groups else "low",
        notify_send=notify_send,
        dry_run=dry_run,
    )


# ------------------------------------------------------------
# CLI
# ------------------------------------------------------------

def build_parser():
    parser = argparse.ArgumentParser(
        description="Build and optionally send Knownstate desktop notifications."
    )
    subparsers = parser.add_subparsers(dest="command", required=True)

    report_parser = subparsers.add_parser(
        "report", help="Notify from a findings report."
    )
    report_parser.add_argument("--type", required=True)
    report_parser.add_argument("--findings", required=True)
    report_parser.add_argument("--report", required=True)
    report_parser.add_argument(
        "--catalog",
        default=str(default_catalog_path()),
    )
    report_parser.add_argument(
        "--state-dir",
        default=str(default_state_dir()),
    )
    report_parser.add_argument(
        "--deliver",
        choices=("no", "yes"),
        default="no",
    )
    report_parser.add_argument("--notify-send", default="notify-send")
    report_parser.add_argument("--dry-run", action="store_true")

    duplicate_parser = subparsers.add_parser(
        "duplicates", help="Notify from a duplicate-scan summary."
    )
    duplicate_parser.add_argument("--report", required=True)
    duplicate_parser.add_argument("--groups", type=int, default=0)
    duplicate_parser.add_argument("--files", type=int, default=0)
    duplicate_parser.add_argument("--recoverable", type=int, default=0)
    duplicate_parser.add_argument(
        "--signature",
        action="append",
        default=[],
        help="Group signature (sha256:size); repeat for each group.",
    )
    duplicate_parser.add_argument(
        "--state-dir",
        default=str(default_state_dir()),
    )
    duplicate_parser.add_argument(
        "--deliver",
        choices=("no", "yes"),
        default="no",
    )
    duplicate_parser.add_argument("--notify-send", default="notify-send")
    duplicate_parser.add_argument("--dry-run", action="store_true")

    return parser


def main():
    parser = build_parser()
    args = parser.parse_args()

    if args.command == "report":
        return notify_report(
            args.type,
            args.findings,
            args.report,
            catalog_path=args.catalog,
            state_dir=args.state_dir,
            deliver=args.deliver == "yes",
            notify_send=args.notify_send,
            dry_run=args.dry_run,
        )

    groups = [
        {
            "sha256": signature.split(":", 1)[0],
            "size": int(signature.split(":", 1)[1])
            if ":" in signature
            else 0,
        }
        for signature in args.signature
    ]

    return notify_duplicates(
        groups,
        args.report,
        total_files=args.files,
        recoverable_bytes=args.recoverable,
        state_dir=args.state_dir,
        deliver=args.deliver == "yes",
        notify_send=args.notify_send,
        dry_run=args.dry_run,
    )


if __name__ == "__main__":
    sys.exit(main())
```

---

## lib/report_retention.py

- **Path:** `lib/report_retention.py` | **Language:** python | **Lines:** 496
- **Summary:** Report Retention Engine — Selects and prunes timestamped reports by age and per-type count. Paired .txt/.csv files are always handled together.

```python
#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Report Retention Engine
# File: lib/report_retention.py
# Version: 0.9.0
# Selects and prunes timestamped reports by age and per-type
# count. Paired .txt/.csv files are always handled together.
# ============================================================

import argparse
import os
import re
import sys
import time
from pathlib import Path

REPORT_TYPES = (
    "overview",
    "health",
    "boot",
    "network",
    "storage",
    "security",
    "packages",
    "hardware",
    "diagnostics",
    "maintenance",
    "duplicates",
)

DEFAULT_MAX = {
    "overview": 12,
    "health": 30,
    "boot": 30,
    "network": 30,
    "storage": 12,
    "security": 30,
    "packages": 12,
    "hardware": 12,
    "diagnostics": 12,
    "maintenance": 30,
    "duplicates": 6,
}

DEFAULT_RETENTION_DAYS = 30

NAME_PATTERN = re.compile(
    r"^(?P<type>[a-z]+)_(?P<stamp>\d{8}_\d{6}(?:_\d{1,9})?)\.(?P<ext>txt|csv)$"
)
SETTINGS_PATTERN = re.compile(
    r"^(?P<key>REPORT_RETENTION_DAYS|MAX_REPORTS_[A-Z]+)\s*=\s*(?P<value>.*)$"
)


# ------------------------------------------------------------
# Configuration
# ------------------------------------------------------------

def default_root():
    return Path(
        os.environ.get(
            "KNOWNSTATE_ROOT",
            str(Path(__file__).resolve().parent.parent),
        )
    )


def default_reports_dir():
    return Path(
        os.environ.get(
            "KNOWNSTATE_REPORTS_DIR",
            str(default_root() / "reports"),
        )
    )


def default_settings_path():
    return Path(
        os.environ.get(
            "KNOWNSTATE_SETTINGS_FILE",
            str(default_root() / "config/settings.conf"),
        )
    )


def strip_inline_comment(value):
    """Remove an unquoted # comment from a settings value."""

    result = []
    quote = ""
    escaped = False

    for char in value:
        if escaped:
            result.append(char)
            escaped = False
            continue
        if char == "\\" and quote != "'":
            result.append(char)
            escaped = True
            continue
        if quote:
            result.append(char)
            if char == quote:
                quote = ""
            continue
        if char in ("'", '"'):
            quote = char
            result.append(char)
            continue
        if char == "#":
            break
        result.append(char)

    return "".join(result).strip()


def load_settings(settings_path):
    """Read numeric retention keys, then host overrides in local.conf."""

    values = {}
    warnings = []

    base = Path(settings_path)
    candidates = [base]
    local = base.with_name("local.conf")
    if local != base:
        candidates.append(local)

    for path in candidates:
        if not path.is_file():
            continue

        try:
            lines = path.read_text(encoding="utf-8").splitlines()
        except OSError as exc:
            warnings.append(f"cannot read settings file {path}: {exc}")
            continue

        for raw_line in lines:
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue

            match = SETTINGS_PATTERN.match(line)
            if not match:
                continue

            key = match.group("key")
            value = strip_inline_comment(match.group("value")).strip('"').strip("'")

            # Empty values intentionally fall back to the built-in default.
            if not value:
                continue

            if value.isdigit():
                values[key] = int(value)
            else:
                warnings.append(
                    f"ignoring non-numeric {key} value in {path}; using the built-in default"
                )

    return values, warnings


def resolve_days(cli_days, settings_values):
    if cli_days is not None:
        return cli_days
    return settings_values.get("REPORT_RETENTION_DAYS", DEFAULT_RETENTION_DAYS)


def resolve_max(report_type, settings_values, max_overrides):
    if report_type in max_overrides:
        return max_overrides[report_type]

    key = f"MAX_REPORTS_{report_type.upper()}"
    if key in settings_values:
        return settings_values[key]

    return DEFAULT_MAX[report_type]


# ------------------------------------------------------------
# Report discovery
# ------------------------------------------------------------

def stamp_sort_key(stamp):
    """Return a deterministic key for YYYYMMDD_HHMMSS[_subsecond]."""

    parts = stamp.split("_")
    base = "_".join(parts[:2])
    subsecond = int(parts[2]) if len(parts) > 2 else 0
    return base, subsecond


def scan_reports(reports_dir, report_types):
    directory = Path(reports_dir)
    stems = {}

    if not directory.is_dir():
        return stems

    for path in directory.iterdir():
        if not path.is_file():
            continue

        match = NAME_PATTERN.match(path.name)
        if not match:
            continue

        report_type = match.group("type")
        if report_type not in report_types:
            continue

        stem = f"{report_type}_{match.group('stamp')}"
        stems.setdefault((report_type, stem), []).append(path)

    for paths in stems.values():
        paths.sort(key=lambda item: item.name)

    return stems


def stem_mtime(paths):
    mtimes = []
    for path in paths:
        try:
            mtimes.append(path.stat().st_mtime)
        except OSError:
            continue
    return min(mtimes) if mtimes else 0.0


def stem_is_old(paths, cutoff):
    """A stem is age-eligible only when every file in it is old."""

    for path in paths:
        try:
            if path.stat().st_mtime >= cutoff:
                return False
        except OSError:
            return False
    return True


def collect_eligible(
    reports_dir,
    report_types,
    days,
    max_overrides,
    settings_values,
):
    """Return eligible paths for the requested report types."""

    stems = scan_reports(reports_dir, report_types)
    eligible = set()

    if days == 0:
        # Zero-day retention keeps everything written today. Using the start
        # of the day (instead of the current instant) keeps automatic pruning
        # from deleting the report that was just saved.
        now = time.localtime()
        cutoff = time.mktime(
            (now.tm_year, now.tm_mon, now.tm_mday, 0, 0, 0, 0, 0, -1)
        )
    else:
        cutoff = time.time() - (days * 86400)

    for report_type in report_types:
        type_stems = [
            (stem, paths)
            for (stem_type, stem), paths in stems.items()
            if stem_type == report_type
        ]

        if days >= 0:
            for _stem, paths in type_stems:
                if stem_is_old(paths, cutoff):
                    eligible.update(paths)

        cap = resolve_max(report_type, settings_values, max_overrides)
        if cap <= 0 or len(type_stems) <= cap:
            continue

        ordered = sorted(
            type_stems,
            key=lambda entry: (
                stamp_sort_key(entry[0]),
                stem_mtime(entry[1]),
            ),
        )
        for _stem, paths in ordered[: len(ordered) - cap]:
            eligible.update(paths)

    return sorted(eligible, key=lambda item: item.name)


# ------------------------------------------------------------
# Deletion
# ------------------------------------------------------------

def remove_files(paths, dry_run=False, quiet=False):
    removed = 0
    failed = 0

    for path in paths:
        if dry_run:
            if not quiet:
                print(f"would-remove {path}")
            removed += 1
            continue

        try:
            path.unlink()
        except FileNotFoundError:
            # Another run already pruned it; this is still a success.
            continue
        except OSError as exc:
            print(f"error: unable to remove {path}: {exc}", file=sys.stderr)
            failed += 1
            continue

        if not quiet:
            print(f"removed {path}")
        removed += 1

    if not quiet:
        if dry_run:
            print(f"Would remove {removed} report file(s)")
        else:
            print(f"Removed {removed} report file(s)")

    return removed, failed


def prune_type(
    reports_dir,
    report_type,
    settings_path=None,
    days=None,
    max_override=None,
    dry_run=False,
    quiet=False,
):
    """Best-effort pruning entry point used by report writers."""

    settings_values, _warnings = load_settings(
        settings_path or default_settings_path()
    )
    overrides = {}
    if max_override is not None:
        overrides[report_type] = max_override

    effective_days = resolve_days(days, settings_values)
    paths = collect_eligible(
        reports_dir,
        (report_type,),
        effective_days,
        overrides,
        settings_values,
    )
    return remove_files(paths, dry_run=dry_run, quiet=quiet)


# ------------------------------------------------------------
# CLI
# ------------------------------------------------------------

def add_common_arguments(parser):
    parser.add_argument(
        "--reports-dir",
        default=str(default_reports_dir()),
        help="Directory containing timestamped reports.",
    )
    parser.add_argument(
        "--settings",
        default=str(default_settings_path()),
        help="Path to config/settings.conf.",
    )
    parser.add_argument(
        "--days",
        type=int,
        default=None,
        help="Age retention in days (overrides REPORT_RETENTION_DAYS).",
    )
    parser.add_argument(
        "--max",
        action="append",
        default=[],
        metavar="TYPE=N",
        help="Per-type count override; repeat for multiple types.",
    )


def parse_max_overrides(raw_values):
    overrides = {}

    for raw_value in raw_values:
        report_type, separator, raw_count = raw_value.partition("=")
        if not separator or report_type not in REPORT_TYPES:
            raise argparse.ArgumentTypeError(
                f"invalid --max value '{raw_value}' (expected TYPE=N)"
            )
        if not raw_count.isdigit():
            raise argparse.ArgumentTypeError(
                f"invalid count in --max value '{raw_value}'"
            )
        overrides[report_type] = int(raw_count)

    return overrides


def build_parser():
    parser = argparse.ArgumentParser(
        description="Select or prune Knownstate reports by age and per-type count."
    )
    subparsers = parser.add_subparsers(dest="command", required=True)

    select_parser = subparsers.add_parser(
        "select", help="Print report files eligible for retention."
    )
    add_common_arguments(select_parser)
    select_group = select_parser.add_mutually_exclusive_group(required=True)
    select_group.add_argument("--type", choices=REPORT_TYPES)
    select_group.add_argument("--all", action="store_true")

    count_parser = subparsers.add_parser(
        "count", help="Print the number of eligible report files."
    )
    add_common_arguments(count_parser)
    count_group = count_parser.add_mutually_exclusive_group(required=True)
    count_group.add_argument("--type", choices=REPORT_TYPES)
    count_group.add_argument("--all", action="store_true")

    prune_parser = subparsers.add_parser(
        "prune", help="Delete eligible reports for one type or all types."
    )
    add_common_arguments(prune_parser)
    prune_group = prune_parser.add_mutually_exclusive_group(required=True)
    prune_group.add_argument("--type", choices=REPORT_TYPES)
    prune_group.add_argument("--all", action="store_true")
    prune_parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print what would be removed without deleting anything.",
    )

    return parser


def main():
    parser = build_parser()
    args = parser.parse_args()

    if args.days is not None and args.days < 0:
        parser.error("--days must be zero or positive")

    try:
        max_overrides = parse_max_overrides(args.max)
    except argparse.ArgumentTypeError as exc:
        parser.error(str(exc))

    settings_values, warnings = load_settings(args.settings)
    for warning in warnings:
        print(f"warning: {warning}", file=sys.stderr)

    if args.all:
        report_types = REPORT_TYPES
    else:
        report_types = (args.type,)

    days = resolve_days(args.days, settings_values)
    eligible = collect_eligible(
        args.reports_dir,
        report_types,
        days,
        max_overrides,
        settings_values,
    )

    if args.command == "select":
        for path in eligible:
            print(path)
        return 0

    if args.command == "count":
        print(len(eligible))
        return 0

    _removed, failed = remove_files(eligible, dry_run=args.dry_run)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
```

---

## lib/timer_engine.py

- **Path:** `lib/timer_engine.py` | **Language:** python | **Lines:** 298
- **Summary:** Report Timer Engine — Validates report intervals and renders unprivileged systemd user units for scheduled reports. Writes to stdout only.

```python
#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Report Timer Engine
# File: lib/timer_engine.py
# Version: 0.9.0
# Validates report intervals and renders unprivileged systemd
# user units for scheduled reports. Writes to stdout only.
# ============================================================

import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

REPORTS = (
    "overview",
    "health",
    "boot",
    "network",
    "storage",
    "security",
    "packages",
    "maintenance",
    "hardware",
    "duplicates",
)

# Every scheduled command prints the compact digest and saves the
# full report under reports/, exactly like a manual run.
REPORT_COMMANDS = {
    "overview": "overview --quiet",
    "health": "health --quiet",
    "boot": "boot --quiet",
    "network": "network --quiet",
    "storage": "storage --quiet",
    "security": "security --quiet",
    "packages": "packages --quiet",
    "maintenance": "maintenance audit --quiet",
    "hardware": "hardware --quiet",
    "duplicates": "duplicates --quiet",
}

DEFAULT_INTERVALS = {
    "overview": "weekly",
    "health": "daily",
    "boot": "daily",
    "network": "daily",
    "storage": "weekly",
    "security": "daily",
    "packages": "weekly",
    "maintenance": "daily",
    "hardware": "weekly",
    "duplicates": "monthly",
}

FRIENDLY_CALENDARS = {
    "hourly": "*-*-* *:00:00",
    "daily": "*-*-* 06:00:00",
    "weekly": "Mon *-*-* 06:00:00",
    "monthly": "*-*-01 06:00:00",
}

DEFAULT_INSTALL_DIR = "Knownstate"


class IntervalError(ValueError):
    """Raised when a report or interval value is not supported."""


def validate_report(report: str) -> str:
    if report not in REPORT_COMMANDS:
        raise IntervalError(f"Unknown report type: {report}")
    return report


def normalize_interval(value: str) -> str:
    text = value.strip()
    if text.startswith("OnCalendar="):
        text = text[len("OnCalendar=") :].strip()

    if not text:
        raise IntervalError("Report interval is empty")

    friendly = FRIENDLY_CALENDARS.get(text.lower())
    if friendly:
        return friendly

    if "*" not in text or "\n" in text:
        raise IntervalError(
            "Use hourly, daily, weekly, monthly, or a systemd OnCalendar expression"
        )

    # Read-only validation when systemd is present; the shape check above
    # keeps custom expressions usable on minimal hosts.
    analyzer = shutil.which("systemd-analyze")
    if analyzer:
        try:
            result = subprocess.run(
                [analyzer, "calendar", text],
                capture_output=True,
                text=True,
                timeout=10,
                check=False,
            )
        except (OSError, subprocess.SubprocessError):
            result = None
        if result is not None and result.returncode != 0:
            raise IntervalError(f"Invalid systemd calendar expression: {text}")

    return text


def render_service(report: str, root: str, home: str) -> str:
    default_root = Path(home) / DEFAULT_INSTALL_DIR
    if Path(root) == default_root:
        executable = '"%h/Knownstate/knownstate"'
    else:
        executable = f'"{Path(root) / "knownstate"}"'

    return "\n".join(
        [
            "[Unit]",
            f"Description=Knownstate scheduled {report} report",
            "",
            "[Service]",
            "Type=oneshot",
            "Nice=10",
            f"ExecStart={executable} {REPORT_COMMANDS[report]}",
            "",
        ]
    )


def render_timer(report: str, oncalendar: str) -> str:
    return "\n".join(
        [
            "[Unit]",
            f"Description=Knownstate scheduled {report} report timer",
            "",
            "[Timer]",
            f"OnCalendar={oncalendar}",
            "Persistent=true",
            f"Unit=knownstate-report-{report}.service",
            "",
            "[Install]",
            "WantedBy=timers.target",
            "",
        ]
    )


def set_notify(settings_path: str, value: str) -> int:
    normalized = value.lower()
    if normalized not in ("on", "off"):
        print("ERROR: notify value must be 'on' or 'off'", file=sys.stderr)
        return 2

    base = Path(settings_path)
    if not base.is_file():
        print(f"ERROR: settings file not found: {base}", file=sys.stderr)
        return 1

    enabled = "true" if normalized == "on" else "false"

    # The preference is host-specific, so it always lives in the gitignored
    # sibling local.conf. The tracked settings.conf keeps its portable
    # default and is never rewritten by this command.
    path = base.with_name("local.conf")

    if path.is_file():
        try:
            lines = path.read_text(encoding="utf-8").splitlines(keepends=True)
            mode = stat.S_IMODE(path.stat().st_mode)
        except OSError as exc:
            print(f"ERROR: unable to read {path}: {exc}", file=sys.stderr)
            return 1
    else:
        lines = [
            "# Local host overrides. This file is intentionally ignored by git.\n",
            "# Copy values here instead of changing portable tracked defaults.\n",
            "\n",
        ]
        mode = 0o644

    pattern = re.compile(r"^TIMER_NOTIFY_ENABLED=.*$")
    replaced = False
    for index, line in enumerate(lines):
        if pattern.match(line.rstrip("\r\n")):
            ending = "\n" if line.endswith("\n") else ""
            lines[index] = f"TIMER_NOTIFY_ENABLED={enabled}{ending}"
            replaced = True
            break

    if not replaced:
        if lines and not lines[-1].endswith("\n"):
            lines[-1] += "\n"
        lines.append(f"TIMER_NOTIFY_ENABLED={enabled}\n")

    temporary = None
    try:
        descriptor, temporary = tempfile.mkstemp(
            prefix=f".{path.name}.",
            dir=str(path.parent),
        )
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            handle.write("".join(lines))
        os.chmod(temporary, mode)
        os.replace(temporary, path)
        temporary = None
    except OSError as exc:
        print(f"ERROR: unable to update {path}: {exc}", file=sys.stderr)
        return 1
    finally:
        if temporary:
            try:
                os.unlink(temporary)
            except OSError:
                pass

    print(enabled)
    return 0


def usage() -> int:
    print(
        "Usage: timer_engine.py (default-interval REPORT | to-oncalendar VALUE | "
        "render-service REPORT ROOT HOME | render-timer REPORT ONCALENDAR | "
        "set-notify --settings PATH on|off)",
        file=sys.stderr,
    )
    return 2


def main() -> int:
    args = sys.argv[1:]
    if not args:
        return usage()

    command = args.pop(0)

    try:
        if command == "default-interval":
            if len(args) != 1:
                return usage()
            print(DEFAULT_INTERVALS[validate_report(args[0])])
            return 0

        if command == "to-oncalendar":
            if len(args) != 1:
                return usage()
            print(normalize_interval(args[0]))
            return 0

        if command == "render-service":
            if len(args) != 3:
                return usage()
            print(
                render_service(
                    validate_report(args[0]),
                    args[1],
                    args[2],
                ),
                end="",
            )
            return 0

        if command == "render-timer":
            if len(args) != 2:
                return usage()
            print(
                render_timer(
                    validate_report(args[0]),
                    normalize_interval(args[1]),
                ),
                end="",
            )
            return 0

        if command == "set-notify":
            if len(args) != 3 or args[0] != "--settings":
                return usage()
            return set_notify(args[1], args[2])

    except IntervalError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    print(f"Unknown command: {command}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
```
