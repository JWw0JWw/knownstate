#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Support Bundle Redaction Engine
# File: lib/bundle_engine.py
# Version: 0.8.1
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
