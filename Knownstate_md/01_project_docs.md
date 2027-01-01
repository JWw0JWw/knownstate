# Knownstate Agent Mirror — Project Docs

- **Bundle:** `01_project_docs.md`
- **Knownstate Version:** `0.9.0`
- **Included Files:** 6

## Table of Contents

- [README.md](#readmemd)
- [GETTING_STARTED.md](#getting_startedmd)
- [CHANGELOG.md](#changelogmd)
- [AGENTS.md](#agentsmd)
- [PROGRESS.md](#progressmd)
- [docs/Knownstate_Tree.txt](#docsknownstate_treetxt)
---

## README.md

- **Path:** `README.md` | **Language:** markdown | **Lines:** 647
- **Summary:** Knownstate

````markdown
# Knownstate

[![CI](https://github.com/JWw0JWw/knownstate/actions/workflows/ci.yml/badge.svg)](https://github.com/JWw0JWw/knownstate/actions/workflows/ci.yml)
[![GitHub Release](https://img.shields.io/github/v/release/JWw0JWw/knownstate)](https://github.com/JWw0JWw/knownstate/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-Ubuntu%20%7C%20Debian-E95420)](#requirements)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero%20(Bash%20%2B%20Python%203)-success)](#requirements)

Lightweight, read-first Linux health auditing, baseline drift detection, and
guarded remediation. Version **0.9.0**.
Current public release: **v0.9.0**.

> Renamed from `sysmaint`. The old command name still works as an alias and will be removed at v1.0.

> **New to Linux, Ubuntu/Debian, or GitHub?** Read **[GETTING_STARTED.md](GETTING_STARTED.md)** for a plain-English walkthrough of what Knownstate does, why it's safe, and how to install and run it in 3 minutes.

The project is read-only by default. Routine audits never modify system state,
never change permissions, and never prompt for a root password. Remediation is a
separate, explicit action workflow with a preview and confirmation gate.

## Principles

1. **Read-only audits by default.** Health, boot, network, storage, hardware,
   security, packages, diagnostics, maintenance audit, investigate, trends,
   changes, and overview never alter the system during inspection.
2. **Diagnostic-first reporting.** Every non-`PASS` result maps to a stable
   `KNOWNSTATE_*` finding ID in `config/diagnostic_catalog.json`, so reports can
   render exact investigation commands and compact terminal digests.
3. **Tiered remediation safety.** Destructive or system-altering actions live
   only in explicit action workflows such as `maintenance_actions.sh`,
   `backup.sh`, and `duplicate_scan.py --clean`. They preview, confirm, and
   verify; Level 4 findings are manual guidance only.
4. **Portability.** No personal usernames, hostnames, or host-specific mount
   UUIDs are required in tracked defaults. Host-specific values belong in the
   ignored `config/local.conf`.

## Why Knownstate?

- **No background daemons.** Nothing runs until you start it. Scheduled reports
  are opt-in, unprivileged `systemd --user` timers.
- **No external dependencies.** No `pip` packages, no virtual environment, no
  build step. Standard Ubuntu/Debian Bash and Python 3 run it as-is.
- **Readable by default.** A compact terminal digest for each report
  (`overview`, `health`, `security`, and the rest), a complete timestamped
  report saved under `reports/`, and `knownstate investigate <ID>` for the full
  drill-down on any finding.
- **Safe by design.** The 4-tier remediation model keeps every routine audit
  read-only: no state changes and no `sudo` prompt. Actions that change the
  system are separate, explicit, and always previewed and confirmed.

## Requirements

- Ubuntu or Debian with Bash and Python 3 (standard library only)
- No build step, no `pip` packages, and no virtual environment; Bash, Python 3,
  and the required core utilities are part of a standard Ubuntu/Debian install
- Optional utilities are detected gracefully: `systemctl`, `journalctl`, `ss`,
  `ip`, `sensors`, `smartctl`, `notify-send`, `tar`, `gzip`, `sha256sum`,
  `findmnt`, `dpkg-query`, and `apt-get`

## Installation

The repository and installed command are both named `knownstate`.

```bash
git clone https://github.com/JWw0JWw/knownstate.git
cd knownstate
./scripts/install.sh
```

You can also download a source archive from GitHub, extract it, open a terminal
in the extracted folder, and run `./scripts/install.sh`. If a ZIP download drops
the executable bit, run `chmod +x knownstate scripts/install.sh` first.

To run the toolkit directly from the checkout without installing it:

```bash
./knownstate help
./knownstate overview
```

The installer is unprivileged. It creates `~/.local/bin/knownstate` as a symlink
to this checkout and a `~/.local/bin/sysmaint` compatibility alias, reports
whether `~/.local/bin` is on `PATH`, initializes the runtime directories, and
adds best-effort bash-completion symlinks for both names under
`~/.local/share/bash-completion/completions/`. It never edits shell profiles,
never uses root, and never installs into `/usr/local/bin`.

If `~/.local/bin` is not on `PATH`, add it yourself:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

Verify:

```bash
knownstate --version
knownstate help
```

Uninstall the symlinks without touching reports, snapshots, backups, or settings:

```bash
./scripts/install.sh --uninstall
```

The installer refuses to replace or delete an unrelated file or symlink.

### Upgrading from sysmaint

If you used the old `sysmaint` timers, stop and remove them before you enable the
new `knownstate-report-*` units:

```bash
systemctl --user disable --now sysmaint-report-*.timer
rm -f ~/.config/systemd/user/sysmaint-report-*.{service,timer}
systemctl --user daemon-reload
```

Old `SYSMAINT_*` environment variables are ignored. Use the matching
`KNOWNSTATE_*` names instead.

Re-run `./scripts/install.sh` to upgrade `~/.local/bin/sysmaint` into a
compatibility alias that points at `knownstate`. The alias remains until v1.0.

## Quickstart

```bash
knownstate tour                  # guided read-only onboarding walkthrough
knownstate doctor                # first-run setup & readiness check
knownstate whats-new             # release notes offline (--all, --check)
knownstate overview              # all read-only audits, compact digest
knownstate health --json         # one machine-readable JSON document on stdout
knownstate overview --full       # stream the complete saved report
knownstate overview --quiet      # counts and report path only

knownstate health
knownstate boot
knownstate network
knownstate storage
knownstate hardware
knownstate security
knownstate packages
knownstate diagnostics
knownstate maintenance
knownstate maintenance audit
knownstate investigate services
knownstate resolve                # guided list of active findings from the latest overview
knownstate resolve KNOWNSTATE_SERVICE_FAILURE UNIT=foo.service SCOPE_FLAG=--user
knownstate bundle                 # sanitized support archive in reports/
knownstate duplicates
```

Newer users can start with `knownstate tour`, a strictly read-only,
interactive three-step walkthrough: the safety guarantee, a live `doctor` and
`health` demo using a temporary report folder, and how the core commands chain
together. Use `--non-interactive` for CI or scripts, `--step <1|2|3>` to jump
to one step, or `knownstate tour help`. It creates no live reports and never
prompts for `sudo`.

Every report-writing command saves its complete report under `reports/` and
prints a compact digest. Add `--full` for the complete report or `--quiet` for
counts and the saved path. `--notify` requests a one-time desktop notification
on a manual run.

Add `--json` for machine-readable output. stdout then carries exactly one JSON
document and nothing else, so it pipes straight into `jq` or
`python3 -m json.tool`:

```bash
knownstate health --json | jq '.counts, .findings[].id'
knownstate overview --json | jq '.modules'
```

The document has `schema_version` (`1.0`), `tool`, `version`, `command`,
`overall_status`, `counts` (`passed`, `info`, `notice`, `warn`, `critical`,
`actionable`), `report_path`, `modules` (the per-module roll-up, populated for
`overview`), and `findings`. Every finding carries `timestamp`, `module`,
`severity`, `id`, `title`, `category`, `message`, `evidence`, `context`,
`actionable`, `remediation_level`, `remediation_command`, and
`investigate_command`, sorted by severity. The complete human-readable report is
still saved, retention still runs, and `--notify` still works. `--json` conflicts
with `--full` and `--quiet` and exits `2`.

## Setup check

Run the read-only doctor before the first audit, or when a command fails:

```bash
./knownstate doctor
```

It checks the Bash and Python versions, the resolved checkout and
runtime-directory write access (`reports/`, `snapshots/`, `logs/`, `backups/`),
`knownstate` on `PATH` and Bash completion, `config/settings.conf` plus an
optional `config/local.conf`, catalog validation, the `systemd` user manager and
desktop notifications, and the core and optional system tools. It also validates
the active threshold, retention, and timer values from both configuration files
(integer and `0-100` percentage checks, `warn < crit` ordering, non-negative
retention counts, and timer intervals), warning with the offending key name
without rewriting either file. A missing optional tool names the audit module
that skips it (for example `sensors` for `hardware` thermal readings).

The last block prints `Ready`, `Optional missing`, and `Action needed` counts. It
exits `0` when the core runtime is usable, `1` when Python 3, catalog validation,
or a runtime directory fails, and `2` for invalid usage. No check modifies system
state or prompts for `sudo`.

## Guided resolution

`knownstate resolve` lists the active `NOTICE`/`WARN`/`CRITICAL` findings from
the latest `overview` report, with the safety tier and exact command for each
finding (including recorded context such as `UNIT=foo.service SCOPE_FLAG=--user`):

```bash
knownstate resolve
knownstate resolve KNOWNSTATE_SERVICE_FAILURE UNIT=foo.service SCOPE_FLAG=--user
```

With a Finding ID, it shows the title, `In Plain English` summary, safety
level, and the catalog `next_steps` playbook as **How to Fix / Next Steps**
(or **What You Can Do (Optional)** for helpful `INFO` findings), including for
findings without an automated remediation. Levels 1–3 show `what_it_does` as
**What it does** and `why_safe` as **Why it's safe** before the preview or
prompt; Level 4 shows **What to do** and **Why to be careful** guidance. If an
unfilled placeholder such as `{UNIT}` or `{MOUNT}` remains, a short tip shows
how to pass `KEY=VALUE`. It then enforces the 4-tier boundary:

- **Level 1 and Level 2:** run the catalog dry-run preview, ask
  `Run this Level <N> action now? [y/N]: `, run the catalog command only after
  `y`, and immediately run the verify command. `n`, empty input, or a
  non-interactive stdin leaves the system unchanged and exits `0`.
- **Level 3:** run the read-only preview and print the exact repair and verify
  commands with `[Level 3 — Manual Confirmation Required]`. Nothing is
  auto-executed.
- **Level 4:** print `[Level 4 — Manual Intervention Only]` and the catalog
  guidance, then exit `0` without executing anything.

Direct `knownstate maintenance <action>` commands show the same `What it does`
and `Why it's safe` explanation before the dry-run preview and confirmation
prompt. `render-json` schema `1.0` is unchanged; the playbook is shown in the
human-readable `investigate`, `resolve`, and maintenance output.

An unknown Finding ID exits `1`; invalid usage exits `2`.

## Support bundles

Attach a sanitized bundle to a GitHub issue or discussion:

```bash
knownstate bundle
knownstate bundle --output ~/knownstate-support.tar.gz
```

The read-only command collects `knownstate --version`, `knownstate doctor`,
`knownstate timer status`, `knownstate overview --json` plus the full saved
report, and only whitelisted settings from `config/settings.conf` and
`config/local.conf` (never raw shell lines or unknown keys). Personal and host
identifiers are replaced with deterministic tokens in every file: `$USER` →
`<USER>`, `$HOME` → `<HOME>`, hostname/FQDN → `<HOST>`, non-loopback IPv4/IPv6
→ `<IP_N>`, MAC addresses → `<MAC_N>`, and `/dev/disk/by-uuid/*` or UUIDs →
`<UUID_N>`. Loopback addresses stay readable.

The archive is written to `reports/knownstate_bundle_<YYYYmmdd_HHMMSS>.tar.gz`
(or `--output PATH`, which refuses to overwrite an existing file). It contains
`MANIFEST.txt` listing every file and redaction rule so you can inspect it
before sharing. The command never prompts for `sudo`.

## What's new and updating

Read the latest release notes without using the network:

```bash
knownstate whats-new
knownstate whats-new --all
```

`knownstate whats-new` prints the newest section of [`CHANGELOG.md`](CHANGELOG.md)
plus a one-line update reminder; `--all` prints the full changelog. Both work
offline. The top section covers the current public release, `v0.9.0`. After
`git pull` updates an existing checkout, the next normal command prints one
`[INFO]` reminder to run `knownstate whats-new`. The reminder is skipped for
`--json`, `--quiet`, `doctor`, `tour`, `selftest`, and help/version output.

To update an existing checkout:

```bash
cd knownstate
git pull
```

Run `knownstate whats-new --check` when you want to ask GitHub once whether a
newer release exists. This is the only network request, and it has a 3-second
timeout; Knownstate never checks in the background. To receive release
announcements, open the
[GitHub Releases page](https://github.com/JWw0JWw/knownstate/releases) and use
GitHub's **Watch → Custom → Releases** option.

## Sample Output

These are real read-outs from an Ubuntu host checked out at `~/knownstate`. The
home directory is abbreviated and report timestamps change on every run, so your
counts and finding IDs will differ.

### `knownstate overview` (Compact Terminal Digest)

```text
============================================================
  KNOWNSTATE OVERVIEW
============================================================
Overall Status : HEALTHY (Notices Available)
Summary Counts : 39 Passed | 2 Info | 1 Notice | 0 Warnings | 0 Critical | 0 Actionable
Report         : ~/knownstate/reports/overview_20261207_010612_298092327.txt

MODULE ROLL-UP
  boot               4 passed · 0 notice · 0 warn · 0 critical
  changes            1 passed · 0 notice · 0 warn · 0 critical
  diagnostics        1 passed · 0 notice · 0 warn · 0 critical
  hardware           3 passed · 0 notice · 0 warn · 0 critical
  health             8 passed · 0 notice · 0 warn · 0 critical
  maintenance        5 passed · 0 notice · 0 warn · 0 critical
  network            4 passed · 0 notice · 0 warn · 0 critical
  packages           1 passed · 0 notice · 0 warn · 0 critical
  security           8 passed · 0 notice · 0 warn · 0 critical
  storage            3 passed · 1 notice · 0 warn · 0 critical
  trends             1 passed · 0 notice · 0 warn · 0 critical

CONCERNS (1)
[NOTICE] KNOWNSTATE_DUPLICATE_FILES (storage) Latest duplicate scan lists 29 duplicate file entries
  → knownstate investigate KNOWNSTATE_DUPLICATE_FILES

Full detail: knownstate overview --full   (report keeps every item)
```

The digest prints one block per `NOTICE`/`WARN`/`CRITICAL` concern, with the
exact `investigate` command for that finding ID. The command keeps any recorded
context arguments (for example
`knownstate investigate KNOWNSTATE_SERVICE_FAILURE UNIT=foo.service SCOPE_FLAG=--user`).
Actionable remediation hints carry their safety tier: `[Level 1]`,
`[Level 2 — preview & confirm]`, or `[Level 3 — review & manual confirm]`.
Level 4 findings are marked `[Level 4 — manual guidance only]` and never show
an automatic command. `PASS` and `INFO` results only appear in the counts and
the module roll-up.

### `knownstate investigate KNOWNSTATE_APT_CACHE_LARGE` (Catalog Drill-Down & Safety Tier)

```text
============================================================
  KNOWNSTATE - Linux System Maintenance Toolkit
============================================================


--- Catalog Lookup: KNOWNSTATE_APT_CACHE_LARGE ---
Category     : maintenance
Severity     : NOTICE
Title        : APT package cache exceeds warning threshold
Significance : Cached .deb installer files can be safely cleared to reclaim disk space.
In Plain English : Downloaded package installer files are taking up space in the package cache. They are safe to clear when convenient, so no urgent action is needed.

Recommended Diagnostic Commands:
  1. du -sh /var/cache/apt/archives

Guided Remediation (Level 2, requires confirmation):
  Action   : Clear downloaded APT package archives
  Command  : knownstate maintenance clean-cache
  Dry-run  : du -sh /var/cache/apt/archives
  Verify   : du -sm /var/cache/apt/archives
```

Every investigation is read-only. The `In Plain English` line translates the
technical finding into everyday terms before the diagnostic commands and
remediation steps. Catalog entries include a `next_steps` playbook shown as
**How to Fix / Next Steps** (or **What You Can Do (Optional)** for helpful
`INFO` findings). The remediation block names its safety level, explains
`what_it_does` as **What it does** and `why_safe` as **Why it's safe** for
Levels 1–3 (or **What to do** / **Why to be careful** for Level 4), then shows
the exact action command, the dry-run preview, and the check that verifies the
result afterwards. Level 2 actions ask before running; Level 3 prints manual
commands; Level 4 findings print guidance only. If a placeholder such as `{UNIT}` or `{MOUNT}`
remains unfilled, a short tip shows how to pass `KEY=VALUE`.

### `knownstate timer status` (Automated `systemd` User Schedules)

```text
--- KNOWNSTATE SCHEDULED REPORT TIMERS ---
  Report       State     OnCalendar                 Next run
  overview     disabled  Mon *-*-* 06:00:00         -
  health       disabled  *-*-* 06:00:00             -
  boot         disabled  *-*-* 06:00:00             -
  network      disabled  *-*-* 06:00:00             -
  storage      disabled  Mon *-*-* 06:00:00         -
  security     disabled  *-*-* 06:00:00             -
  packages     disabled  Mon *-*-* 06:00:00         -
  maintenance  disabled  *-*-* 06:00:00             -
  hardware     disabled  Mon *-*-* 06:00:00         -
  duplicates   disabled  *-*-01 06:00:00            -
[INFO] Unit directory: ~/.config/systemd/user
[INFO] Use 'knownstate timer enable <report>' to schedule a report.
```

Each row shows the configured default `OnCalendar=`; `timer enable <report>`
writes and starts the unprivileged user service and timer, and `Next run` then
shows the scheduled activation.

## The 11 modules

| Command | Purpose |
| --- | --- |
| `health` | Disk & inode on all local mounts, RAM/swap, PSI pressure, load, zombies, units, reboot packages |
| `boot` | Boot timing, categorized kernel/journal faults, crashes |
| `network` | Gateway, bounded DNS, interface errors, listener exposure and drift |
| `storage` | Filesystems, read-only mounts, fstab, shared HOME scan, duplicates |
| `hardware` | Thermal sensors, kernel throttling, SMART drive health |
| `security` | UID 0, firewall, AppArmor, tmp permissions, updates, auto-upgrades, backup age, drift |
| `packages` | dpkg/APT consistency, held packages, package inventory |
| `diagnostics` | Hardware and OS environment inventory |
| `maintenance` | Reclaimable space audit and catalog-driven actions |
| `investigate` | Targeted read-only deep dive by topic or Finding ID |
| `overview` | Master report combining all read-only audits |

`duplicates` is the storage module's duplicate scanner. It is read-only by
default and classifies duplicates into Tier 1 (same filename or download copy),
Tier 2 (cross-directory), and Tier 3 (hidden/system path). `--clean` is an
interactive Level 2 action that previews each group and keeps one verified copy.

`doctor` is not a report module: it is a read-only setup check that saves no
report and exits `0`/`1`/`2`. `tour` is also not a report module: it is the
interactive, read-only onboarding walkthrough. `whats-new` is a read-only
release-notes viewer that works offline and contacts GitHub only with `--check`.

## Exit codes and severity

- `0`: success or a deliberately cancelled interactive prompt
- `1`: runtime/operational failure, or an unknown finding ID
- `2`: invalid CLI usage, argument-count mismatch, or contract violation

Severities are `PASS`, `INFO`, `NOTICE`, `WARN`, and `CRITICAL`. `ACTIONABLE`
is derived for `NOTICE`/`WARN`/`CRITICAL` findings that have a Level 1–3
remediation entry.

## 4-tier remediation model

- **Level 1 — Safe automatic:** expired or count-exceeded reports and Knownstate
  staging files. `--auto` may be used only here.
- **Level 2 — Interactive cleanup:** APT cache, autoremove, journal vacuuming,
  `systemd-tmpfiles --clean`, duplicate review. Preview and ask `[y/N]`.
- **Level 3 — Guided remediation:** failed units, firewall/AppArmor, package DB
  or mount issues. Print diagnostics and repair commands; never auto-execute.
- **Level 4 — Manual intervention only:** thermal/SMART alerts, exposed ports,
  security drift, world-writable sensitive paths, filesystem corruption, kernel
  panics/OOMs, unexpected UID 0. Print guidance only.

`knownstate resolve <FINDING_ID> [KEY=VALUE ...]` enforces these tiers
interactively: Levels 1–2 preview, ask `[y/N]`, execute, and verify; Level 3
previews and prints repair + verify commands only; Level 4 prints guidance only.

Filesystem repair (`fsck`) is never run automatically on mounted filesystems.

## Scheduled report timers

Scheduled reports use unprivileged `systemd --user` timers:

```bash
knownstate timer status
knownstate timer enable overview
knownstate timer disable overview
knownstate timer interval health hourly
knownstate timer interval health default
knownstate timer reset overview
knownstate timer notify on
knownstate timer notify off
knownstate timer notify status
```

Supported reports are `overview`, `health`, `boot`, `network`, `storage`,
`security`, `packages`, `maintenance`, `hardware`, and `duplicates`. Intervals
accept `hourly`, `daily`, `weekly`, `monthly`, or a quoted systemd `OnCalendar=`
expression.

Timer units live in `~/.config/systemd/user/knownstate-report-<report>.{service,timer}`.
Scheduled services run with `--quiet`, so their reports match manual runs.
Notifications are toggled through `TIMER_NOTIFY_ENABLED` and a service drop-in.
The toggle is saved in `config/local.conf`, so the tracked `config/settings.conf`
keeps `TIMER_NOTIFY_ENABLED=false`. Existing `.service` units are never
regenerated.

`knownstate timer` must not run through `sudo`/root. Run it as your normal desktop
user. In headless or broken D-Bus sessions the command fails cleanly before
writing units. A user timer needs an active `systemd` user manager; consider
`loginctl enable-linger` if schedules must survive logout (a manual step; this
toolkit never asks for root).

## Report retention

Reports are bounded by both age and per-type count:

- `REPORT_RETENTION_DAYS=30` is the default age.
- `MAX_REPORTS_*` caps each type (overview 12, health 30, boot 30, network 30,
  storage 12, hardware 12, security 30, packages 12, diagnostics 12,
  maintenance 30, duplicates 6).
- A positive cap keeps the newest N reports of that type.
- `0` disables count pruning for that type; age retention still applies.
- Missing, empty, or invalid values use the built-in defaults.
- `REPORT_RETENTION_DAYS=0` keeps reports written today: the cutoff is today's
  midnight, so a just-written report survives automatic pruning.

Paired `.txt` and `.csv` reports are pruned together. Other report names and
non-report files are never touched. Retention runs automatically after every
saved report and on demand:

```bash
knownstate maintenance clean-reports --auto
```

## Desktop notifications

Desktop notifications are off by default (`TIMER_NOTIFY_ENABLED=false`).
`knownstate timer notify on|off` saves the preference in `config/local.conf`, so
the tracked default never changes. Scheduled runs notify only while enabled;
manual report commands notify only with `--notify`. The first report of a type establishes a baseline, and later
notifications show only new `NOTICE`/`WARN`/`CRITICAL` findings.

`notify-send` is optional. On a headless/SSH session, a missing `notify-send`, or
an unavailable D-Bus session, delivery is skipped with an `INFO` log and the
report exit code is unchanged. Tests use dry-run mode and a temporary state
directory, so they never send real popups.

## Configuration

Portable defaults are tracked in `config/settings.conf`. Put host-specific
overrides in `config/local.conf`, which is ignored by git and loaded immediately
after the tracked defaults:

```bash
# config/local.conf (never committed)
LARGE_FILE_EXCLUDE_PATHS="$HOME/snap/*:$HOME/Desktop/your-image.iso"
ALLOWED_EXTERNAL_PORTS="5353"
BACKUP_MOUNT_DIR="/media/$USER/backup-drive"
```

`ALLOWED_EXTERNAL_PORTS` is empty by default; list any external TCP/UDP ports
you intentionally expose. `BACKUP_MOUNT_DIR` is empty by default, which disables
the unattended external backup runner; set it to the mount point of the backup
drive to enable it. No personal mount UUID is required in tracked files.

Other useful keys include `DISK_WARN_PERCENT`, `INODE_WARN_PERCENT`,
`MOUNT_IGNORE_PATTERNS`, `PSI_CPU_WARN_AVG10` / `PSI_CPU_WARN_AVG60`,
`PSI_MEMORY_WARN_AVG10` / `PSI_MEMORY_WARN_AVG60`, `PSI_IO_WARN_AVG10` /
`PSI_IO_WARN_AVG60`, `TEMP_WARN_C`, `TEMP_CRIT_C`, `LARGE_FILE_SIZE`,
`TEMP_FILE_AGE_DAYS`, `BACKUP_EXPECT_DIR`, `BACKUP_MAX_AGE_DAYS`,
`TIMER_INTERVAL_*`, and the `MAX_REPORTS_*` caps.

### Capacity, pressure, drift, and backup checks

`knownstate health` checks disk and inode usage on every real local mount, not
just `/`. Pseudo/virtual filesystems and `squashfs`/`iso9660` images are skipped,
and `MOUNT_IGNORE_PATTERNS` (default `/snap/*`; colon- or space-separated) skips
extra mount-point globs. Non-root mounts emit per-mount findings;
`KNOWNSTATE_DISK_MOUNTS_OK` and `KNOWNSTATE_INODE_MOUNTS_OK` confirm that all real
mounts are healthy.

Pressure Stall Information (`/proc/pressure/{cpu,memory,io}`) is compared against
the `PSI_*_WARN_AVG10` and `PSI_*_WARN_AVG60` thresholds; kernels without PSI
report a clean `INFO` finding. When `/var/run/reboot-required` exists, the reboot
notice includes package names from `/var/run/reboot-required.pkgs` when readable.

External listeners seen by `ss -tulnp` are tracked in
`snapshots/network_baseline.json`; the first run records the baseline and later
new external listeners produce a `NOTICE`. Software drift also tracks
`~/.config/autostart/*.desktop` entries and user systemd timers. Scans avoid
redundant work: duplicate scanning filters same-size files with a 4 KiB prefix
SHA-256 before full SHA-256 verification, package counting reuses one
`dpkg-query -W` scan, the storage audit walks `$HOME` once, baseline journal size
uses `du -sm` with a fallback, and DNS lookups are bounded by `timeout 5`.

`knownstate security` reports whether automatic security updates are enabled in
`/etc/apt/apt.conf.d/20auto-upgrades` (read-only), and checks backup freshness
when `BACKUP_EXPECT_DIR` points to an archive folder. Set `BACKUP_MAX_AGE_DAYS`
(default 7) for the age limit; when `BACKUP_EXPECT_DIR` is empty, the check is
skipped with `INFO`.

## Backups and automation

```bash
knownstate backup inspect
knownstate backup create DESTINATION project --yes
knownstate backup list DESTINATION
knownstate backup verify ARCHIVE
knownstate backup test-restore ARCHIVE
```

`auto_backup.sh` is the unattended external-drive runner. It reads
`BACKUP_MOUNT_DIR` from the settings/local layer and exits with an `INFO` no-op
when it is empty or the drive is not mounted. It never writes to a guessed mount
point.

## Safety boundaries

- Audits do not install packages, change firewall rules, edit system files, or
  kill processes.
- Remediation is limited to the four tiers above and always previews/confirms.
  `knownstate resolve` never auto-runs Level 3 or Level 4 actions.
- `knownstate bundle` redacts identifiers before writing an archive and never
  prompts for `sudo` or changes configuration files.
- Reports, snapshots, logs, and backups are runtime artifacts and are gitignored.
- There is no telemetry and no background network service.
- No root credentials are stored or requested for routine checks.

## Development

```bash
python3 lib/findings_engine.py validate-catalog config/diagnostic_catalog.json
python3 tests/test_engines.py
./knownstate selftest
bash tests/test_structure.sh
bash scripts/sync_md_mirror.sh
bash scripts/sync_md_mirror.sh --check
```

`Knownstate_md/` holds agent-readable Markdown bundles of tracked sources
(grouped into 10–11 logical files) and `docs/Knownstate_Tree.txt` is the
repository tree; keep them in sync at every checkpoint. A GitHub source
tarball or zip download has no `.git` metadata: the helper then enumerates the
extracted files, and the test suites report
`Skipped git mirror drift check (not a Git work tree)` while keeping strict
`--check` enforcement in a real checkout.

## Documentation and support

- **[GETTING_STARTED.md](GETTING_STARTED.md)** is a plain-English walkthrough
  for newer Ubuntu/Debian and GitHub users: what Knownstate does, why it is
  safe, how to install it, and the first four commands to run.
- **[CHANGELOG.md](CHANGELOG.md)** lists user-facing changes in each release.
  Read it in the terminal with `knownstate whats-new` or `--all`.
- **Releases:** watch or browse
  [GitHub Releases](https://github.com/JWw0JWw/knownstate/releases) for new
  versions.
- **Questions, ideas, and distro quirks:** open a thread in
  [GitHub Discussions](https://github.com/JWw0JWw/knownstate/discussions).
- **Bugs and feature requests:** open an
  [Issue](https://github.com/JWw0JWw/knownstate/issues) using the
  [bug report](.github/ISSUE_TEMPLATE/bug_report.md) or
  [feature request](.github/ISSUE_TEMPLATE/feature_request.md) template.

## License

MIT. See [LICENSE](LICENSE).
````

---

## GETTING_STARTED.md

- **Path:** `GETTING_STARTED.md` | **Language:** markdown | **Lines:** 324
- **Summary:** Getting Started with Knownstate

````markdown
# Getting Started with Knownstate

Welcome! This guide walks you through Knownstate in plain English. You do not
need to be a Linux expert or know how to read code. If you use Ubuntu or
Debian on your own computer, you can follow along step by step.

## What Knownstate Does (in Plain English)

Knownstate is a **read-only health check and dashboard** for your Ubuntu or
Debian PC. You run it when you want to check that your computer is healthy.

- It **looks** at your system and prints a short summary. It does **not**
  change settings or delete files.
- It does **not** run in the background. Nothing happens until you start a
  command.
- It does **not** ask for `sudo` (the administrator password) during normal
  checks. Everything runs with your normal user account.
- It saves a complete report in the `reports/` folder and shows the most
  important findings in your terminal.

Think of it like a health check for your computer: it takes readings, points
out things worth checking, and tells you what command to run if you want a
closer look. Fixes are always separate, optional steps that show what they
will do and ask for your confirmation first.

## Why It's Useful on Your System

Small problems are easier to fix early. Knownstate looks for:

- **Low disk space** — full disks can stop updates, apps, and backups on any
  of your real local drives, not just the main system drive.
- **Drive health and high temperatures** — SMART drive warnings and hot CPUs
  can signal hardware trouble before a failure.
- **Memory and I/O pressure** — PSI readings show when the system is waiting on
  CPU, memory, or disk time instead of just reporting raw usage percentages.
- **Boot errors** — repeated startup problems or failed background services.
- **Leftover update caches** — downloaded package files that take up space and
  can be cleaned safely.
- **Unexpected system changes** — new startup services, login autostart entries,
  user timers, new network listeners, changed security settings, or pending
  security updates.
- **Updates and backups** — whether automatic security updates are enabled and
  whether your newest backup archive is recent.

You get a short summary first. If something needs attention, Knownstate shows
a stable finding ID (a name like `KNOWNSTATE_APT_CACHE_LARGE`) that you can
look up for details and suggested next steps.

## Step-by-Step Download & Setup

Knownstate needs only Bash and Python 3, which are already on a standard
Ubuntu or Debian install. There are two ways to get it.

### Option A: Download with `git clone`

Open a terminal and run:

```bash
git clone https://github.com/JWw0JWw/knownstate.git
cd knownstate
./scripts/install.sh
```

### Option B: Download the ZIP from GitHub

1. Open <https://github.com/JWw0JWw/knownstate> in a browser.
2. Click the green **Code** button, then **Download ZIP**.
3. Extract the ZIP file (for example, right-click it and choose **Extract
   Here**).
4. Open a terminal in the extracted folder. On most desktop systems you can
   right-click inside the folder and choose **Open in Terminal**.

Then make the scripts executable and install:

```bash
chmod +x knownstate scripts/install.sh
./scripts/install.sh
```

The installer does not need `sudo` and does not edit your shell settings. It
creates a `knownstate` command link in `~/.local/bin` and sets up the runtime
folders. If the installer says `~/.local/bin` is not on your `PATH`, add it
yourself:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

You can also run Knownstate directly from the folder without installing:

```bash
./knownstate help
```

Check that installation worked:

```bash
knownstate --version
```

## Your First 4 Commands (How Everything Chains Together)

Each command answers a question, and the next command goes one level deeper.

Want a guided start? Run the short, read-only tour:

```bash
knownstate tour
```

It explains the safety rules, runs a live `doctor` and `health` demo using a
temporary report folder (your `reports/` history is not touched), and shows how
the commands below chain together. Add `--non-interactive` to run without
pauses, use `--step 1`, `--step 2`, or `--step 3` to jump to one part, or run
`knownstate tour --help` for usage.

### 1. `knownstate doctor` — Check your setup

```bash
knownstate doctor
```

This first-run check makes no changes. It confirms that Bash, Python 3, the
configuration files, and the report folders are ready, checks the threshold,
report-retention, and timer settings in both configuration files without
rewriting them, and lists optional tools that add extra checks. If something is
missing or invalid, it tells you what to do.

### 2. `knownstate overview` — See the big picture

```bash
knownstate overview
```

This runs every read-only audit and prints a compact summary. At the end you
see counts and a **CONCERNS** list. Each concern shows a finding ID and the
exact `knownstate investigate ...` command to learn more. The complete report
is saved in `reports/`; add `--full` to read it in the terminal.

The summary uses four labels:

- **`[PASS]`** — this check ran and looks good.
- **`[INFO]`** — helpful information; nothing is wrong and no action is needed.
- **`[NOTICE]`** — worth knowing. Often harmless or an optional cleanup.
- **`[WARN]`** — needs attention soon. Investigate the finding to see what to do.

A `[CRITICAL]` label can also appear for urgent problems; treat it like a
`[WARN]` that should be checked first.

### 3. `knownstate investigate <ID>` — Ask "what does this mean?"

Pick any finding ID from the concerns list and run:

```bash
knownstate investigate KNOWNSTATE_APT_CACHE_LARGE
```

This read-only drill-down explains what the finding means, shows safe
diagnostic commands, and, when a safe fix exists, shows the exact command, a
preview (dry run), and how to verify the result. The output includes an
**In Plain English** line that explains the finding in everyday terms and
whether you need to act soon. A **How to Fix / Next Steps** list gives a short
step-by-step path for warnings, notices, and critical findings; helpful `INFO`
findings use **What You Can Do (Optional)** instead. Before any fix command,
the output explains what the action does and why it is safe. Level 4 manual
guidance uses **What to do** and **Why to be careful** instead. If a finding
needs context such as `UNIT` or `MOUNT`, a short tip shows how to pass
`KEY=VALUE`; for example:

```bash
knownstate investigate KNOWNSTATE_SERVICE_FAILURE UNIT=apport.service
```

You can also look up a topic such as `knownstate investigate storage` or
`knownstate investigate services`.

### 4. `knownstate timer enable overview` — Schedule automatic reports

```bash
knownstate timer enable overview
```

This turns on a scheduled report using your normal user account (no `sudo`).
The timer runs `knownstate overview` on the default schedule and saves the
report in `reports/`. Even an automated report stays read-only.

Related timer commands:

```bash
knownstate timer status
knownstate timer disable overview
```

If you do not want scheduled reports, skip this step. Knownstate never enables
a timer on its own. Do not run `knownstate timer` with `sudo`.

## Guided Resolution & Sharing a Support Bundle

When a concern shows up and you want help fixing it, run:

```bash
knownstate resolve
```

This reads your latest `overview` report and lists the active findings with
their safety level and the exact next command. Pick one and run it:

```bash
knownstate resolve KNOWNSTATE_APT_CACHE_LARGE
knownstate resolve KNOWNSTATE_SERVICE_FAILURE UNIT=foo.service SCOPE_FLAG=--user
```

Each finding displays a **How to Fix / Next Steps** playbook from the catalog
`next_steps` list (or **What You Can Do (Optional)** for helpful `INFO`
findings), including for findings with no automatic fix. Before the preview or
confirmation prompt, Levels 1–3 show **What it does** and **Why it's safe**.
For Level 1 and Level 2 findings, Knownstate then shows a preview, asks
`Run this Level <N> action now? [y/N]: `, and only runs the fix if you type `y`.
It then checks the result right away. If you type `n`, press Enter, or run the
command from a script, it stops safely with no changes. Level 3 findings show
the repair and check commands for you to copy and run yourself. Level 4
findings show **What to do** and **Why to be careful** guidance only and never
run anything automatically. If a placeholder such as `{UNIT}` or `{MOUNT}` is
still unfilled, a short tip shows how to pass `KEY=VALUE`.

Need to report a problem on GitHub? Create a support bundle first:

```bash
knownstate bundle
```

This creates `reports/knownstate_bundle_<date>_<time>.tar.gz`, a read-only
support archive with the version, `doctor` output, timer status, the latest
overview report, and a small set of safe settings. It replaces your user name,
home folder, host name, IP addresses, MAC addresses, and disk UUIDs with short
tokens such as `<USER>`, `<HOME>`, `<HOST>`, `<IP_1>`, and `<UUID_1>`. Read
`MANIFEST.txt` inside the archive before you attach it to an Issue or
Discussion. Add `--output PATH` to choose another file name. It never asks for
`sudo` and never changes your system.

## Extra Checks & Settings You Can Use

Everyday audits are still read-only, and these newer checks run automatically:

- **All local drives:** disk and inode checks cover every real local filesystem.
  CD images and squashfs/installed snap mounts are skipped, and you can add your
  own skip patterns with `MOUNT_IGNORE_PATTERNS` in `config/local.conf`.
- **Pressure and reboots:** CPU, memory, and I/O pressure thresholds live in
  `PSI_*_WARN_AVG10` / `PSI_*_WARN_AVG60`; when a reboot is pending, the notice
  names the packages from `/var/run/reboot-required.pkgs`.
- **Network and startup drift:** the first `network`/`changes` run records a
  baseline in `snapshots/`; later new externally reachable listeners and new
  `~/.config/autostart/*.desktop` entries or user timers are reported.
- **Automatic updates and backups:** `security` checks
  `/etc/apt/apt.conf.d/20auto-upgrades` and, when you set
  `BACKUP_EXPECT_DIR="/path/to/your/backups"` and `BACKUP_MAX_AGE_DAYS=7` in
  `config/local.conf`, reports a notice when the newest backup archive is too
  old. When `BACKUP_EXPECT_DIR` is empty, that check says `INFO` and skips
  itself.

## See What's New & Update Knownstate

You can read the release notes offline at any time:

```bash
knownstate whats-new
knownstate whats-new --all
```

The first command shows the newest release notes and how to update an existing
checkout. Add `--all` to see the full `CHANGELOG.md`. After a `git pull`
updates Knownstate, the next normal command prints one short `[INFO]` reminder
to run `knownstate whats-new`.

To update an existing checkout:

```bash
cd knownstate
git pull
```

Knownstate never checks the internet on its own. When you want to check whether
a newer release exists, run:

```bash
knownstate whats-new --check
```

This makes one request to GitHub with a 3-second timeout. If you want release
announcements, open the
[GitHub Releases page](https://github.com/JWw0JWw/knownstate/releases) and
choose **Watch → Custom → Releases** on GitHub.

## How to Verify It's Safe & Ask Questions

You do not have to take safety on trust:

- **Check the setup yourself:** `knownstate doctor` is read-only and reports
  exactly what is present and writable, with no changes and no `sudo`.
- **Read the details:** normal audits never change settings, install packages,
  or edit files. Actions that change the system live in separate commands with
  a preview and a confirmation prompt.
- **No hidden activity:** there are no background daemons (unless you enable
  the optional user timer), no telemetry, and no network service.

Have a question or a problem?

- **Questions, ideas, and distro quirks:** open a thread in
  [GitHub Discussions](https://github.com/JWw0JWw/knownstate/discussions).
- **Bugs and feature requests:** open an
  [Issue](https://github.com/JWw0JWw/knownstate/issues). The repository has
  [bug report](https://github.com/JWw0JWw/knownstate/issues/new?template=bug_report.md)
  and
  [feature request](https://github.com/JWw0JWw/knownstate/issues/new?template=feature_request.md)
  templates that ask for the details needed to help you.

When sharing output, run `knownstate bundle` first and inspect `MANIFEST.txt`
before you attach the archive. It replaces usernames, home paths, host names,
IP addresses, MAC addresses, and UUIDs with tokens. If you paste a report by
hand, remove personal information such as usernames or host names first.

For the full technical documentation, module list, configuration options, and
safety tiers, see [README.md](README.md). For the built-in help, run
`knownstate help`.
````

---

## CHANGELOG.md

- **Path:** `CHANGELOG.md` | **Language:** markdown | **Lines:** 107
- **Summary:** Knownstate Changelog

````markdown
# Knownstate Changelog

Release notes for Knownstate users. For developer checkpoints and release
gates, see `PROGRESS.md`. You can read these notes offline with
`knownstate whats-new` or view them on the
[GitHub Releases page](https://github.com/JWw0JWw/knownstate/releases).

## v0.9.0 — 2026-12-25

Knownstate v0.9.0 is the current public release.
This release hardens the diagnostic contract, speeds up routine audits, and
adds guided remediation and support workflows.

### New and improved

- **Contract hardening and atomic snapshots:** Shared report-argument and
  footer helpers, no runtime directory creation during `--version`/`--help`,
  inline comment handling in retention settings, octal fstab path decoding,
  atomic JSON snapshot writes with `KNOWNSTATE_SNAPSHOT_DIR` support, and visible
  warnings when an overview sub-module fails
  (`KNOWNSTATE_OVERVIEW_MODULE_FAILED`).
- **Fast engine tests and setup validation:** Added `tests/test_engines.py` (33
  standard-library unit tests) covering the Python engines, wired the suite
  into the structural checks and CI, added real `--json` checks for every report
  writer, and extended `knownstate doctor` to validate thresholds, retention,
  and timer values from `config/settings.conf` and `config/local.conf`.
- **Context-preserving commands:** Suggested `knownstate investigate ...` and
  `knownstate resolve ...` commands now keep recorded context arguments such as
  `UNIT=foo.service SCOPE_FLAG=--user`, and digest remediation hints carry their
  safety-tier label.
- **Guided resolution:** Added `knownstate resolve [FINDING_ID [KEY=VALUE ...]]`
  to list active findings from the latest overview report and to preview,
  confirm, execute, and verify Level 1–2 actions while keeping Level 3–4 manual.
- **Sanitized support bundles:** Added `knownstate bundle [--output PATH]`, a
  read-only archive with `doctor`, timer, overview, and whitelisted settings
  output plus deterministic redaction and a `MANIFEST.txt`.
- **Faster scans:** Duplicate scanning filters same-size files with a 4 KiB
  prefix SHA-256 before full verification; package checks reuse one
  `dpkg-query -W` scan; the storage audit walks `$HOME` once; baseline sizing
  uses `du -sm` with a fallback; DNS lookups are bounded by `timeout 5`.
- **All-mount health, pressure, and reboot details:** Disk and inode checks
  cover every real local mount (with `MOUNT_IGNORE_PATTERNS`), PSI `avg10`/`avg60`
  pressure thresholds are checked, and pending-reboot notices name the packages
  from `/var/run/reboot-required.pkgs`.
- **Network and startup drift:** New external TCP/UDP listeners are tracked in
  `snapshots/network_baseline.json`, and software drift includes
  `~/.config/autostart/*.desktop` entries and user systemd timers.
- **Backup and update checks:** Security checks read
  `/etc/apt/apt.conf.d/20auto-upgrades` to report whether unattended security
  updates are enabled, and report when the newest archive in `BACKUP_EXPECT_DIR`
  is missing or older than `BACKUP_MAX_AGE_DAYS`.

## v0.8.1 — 2026-12-18

A patch and onboarding release that makes Knownstate easier to learn and
easier to keep up to date.

### New and improved

- **Beginner walkthrough:** Added `GETTING_STARTED.md`, a plain-English guide
  to what Knownstate does, why it is safe, how to install it, and the first
  four commands to run.
- **Interactive onboarding tour:** Added `knownstate tour`, a strictly
  read-only three-step walkthrough with `--non-interactive` and
  `--step <1|2|3>` options. Its demo reports use a temporary folder that is
  removed when the tour ends.
- **Plain-English explanations:** `knownstate investigate <ID>` now prints an
  `In Plain English :` line after `Significance :` for all 61 non-PASS
  findings, explaining what the finding means for your computer and whether
  you need to act soon.
- **What's new command:** Added `knownstate whats-new` to read the latest
  release notes offline, `knownstate whats-new --all` for the full changelog,
  and opt-in `knownstate whats-new --check` to ask GitHub once whether a newer
  release exists. There are no automatic background network checks.
- **One-time upgrade notice:** After `git pull` updates an existing checkout,
  the next normal command prints one `[INFO]` reminder to run
  `knownstate whats-new`. The notice is skipped for `--json`, `--quiet`,
  `doctor`, `tour`, `selftest`, and help/version output.
- **Help and support footer:** `knownstate help` now points to
  `GETTING_STARTED.md`, GitHub Discussions, and the issue tracker.

## v0.8.0

- **Setup check:** Added `knownstate doctor`, a read-only first-run readiness
  check for the Bash and Python runtime, configuration, runtime folders,
  `systemd` user manager, notifications, completion, and optional tools.
- **Machine-readable output:** Added `--json` to every report writer and
  `knownstate overview`. Each run still saves the complete text report, while
  stdout carries one JSON document with schema version `1.0`.
- **Notification preference in `config/local.conf`:** `knownstate timer notify
  on|off` now saves `TIMER_NOTIFY_ENABLED` in the gitignored
  `config/local.conf`, so the tracked `config/settings.conf` default stays
  unchanged across updates.

## v0.7.0

- **Knownstate public release:** Renamed the project and command to
  `Knownstate` / `knownstate`, while keeping the temporary `sysmaint` alias
  until v1.0.
- **Portable `config/local.conf`:** Host-specific paths, ports, backup mounts,
  and preferences live in the gitignored `config/local.conf`, loaded after
  the tracked defaults in `config/settings.conf`.
- **Unprivileged installer:** Added `scripts/install.sh`, which links the
  command into `~/.local/bin`, installs Bash completion, needs no `sudo`, and
  never edits shell profiles.
- **Bash completion:** Added `scripts/knownstate-completion.bash` for commands,
  report names, timer actions, backup actions, and maintenance actions.
````

---

## AGENTS.md

- **Path:** `AGENTS.md` | **Language:** markdown | **Lines:** 204
- **Summary:** AGENTS.md — Knownstate (`knownstate`) Engineering Guide

````markdown
# AGENTS.md — Knownstate (`knownstate`) Engineering Guide

- **Tech Stack:** Bash (`#!/usr/bin/env bash`) and Python 3 (standard library only — zero external `pip` or `.venv` dependencies)
- **Project Stage:** **Live Public Release** — `Knownstate v0.9.0` is the current public release on GitHub at `JWw0JWw/knownstate` (tagged `v0.9.0`), and `main` is protected. Later work is post-release refinement on feature branches.

---

## Workflow Rules for All AI Agents
1. **Start of Session:** Always read `PROGRESS.md` and run `git status` before making any edits. Note the current branch, and do not do work on a branch that belongs to another task.
2. **Branching & Public-Repo Discipline:** `Knownstate` is public at `JWw0JWw/knownstate` and `main` is protected, so `main` history is shared and reviewed.
   - **Never commit directly to `main`.** Create or switch to a dedicated branch before you make any edit: `feat/<name>` for a new capability, `polish/<name>` for refinement, documentation or ergonomics, or `fix/<name>` for a defect. One task per branch.
   - Leave commit, push, tag, and release steps to the user unless they ask for them, and say which branch you worked on at the end of the session.
   - **Treat every change as public-facing.** Every change must keep full regression coverage (Section 7), clean and current documentation (`README.md`, `AGENTS.md`, `PROGRESS.md`), and **zero personal paths, usernames, hostnames, or host-specific mount UUIDs** in tracked files. Host-specific values belong only in the gitignored `config/local.conf`.
3. **Project-Local Skills:** Follow the project-specific rules in `.agents/skills/` (`ubuntu-sys-tool`, `cli-polish`, `safe-refactor`, `c-python-bridge`) whenever modifying scripts, Python engines, CLI flags, or tests. Keep `.agents/` listed in `.gitignore` so `sync_md_mirror.sh` does not mirror local skill files.
4. **Context Efficiency:** Use `git diff` to inspect recent changes instead of re-reading entire directories unless needed.
5. **Handoff / Checkpoint:** Whenever the user says `"checkpoint"` or before ending a session, update `PROGRESS.md` with:
   - What was just completed
   - Which files were modified
   - Any active bugs or blockers
   - The exact next step to take

   Then run `bash scripts/sync_md_mirror.sh` (and verify with `--check`) as a mandatory part of every checkpoint or session end so `Knownstate_md/` and `docs/Knownstate_Tree.txt` stay synchronized.

---

## 1. Project Identity, Core Philosophy & Release Goals
`Knownstate` (`knownstate`, version **0.9.0**) is a lightweight, transparent Linux system-health monitoring, diagnostic, and controlled-remediation toolkit targeting Ubuntu/Debian-based systems.

The toolkit has completed its core feature roadmap (Phases 1–9), including all 11 report modules (`health`, `boot`, `network`, `storage`, `hardware`, `security`, `packages`, `diagnostics`, `maintenance`, `investigate`, `overview`) with compact terminal digests and toggleable `systemd` user report schedules (`knownstate timer ...`). **`Knownstate v0.9.0` is the current public release on GitHub at `JWw0JWw/knownstate`** (tagged `v0.9.0`), with branch protection on `main`, so every later change is a change to a published project: it must pass the Section 7 release gates, stay portable, and be documented for public users. Every change made to this repository must uphold four core principles:

1. **Read-Only Audits by Default:** Audit modules (`health`, `boot`, `network`, `storage`, `hardware`, `security`, `packages`, `maintenance` audit, `diagnostics`, `investigate`, `trends`, `changes`, `overview`) must **never** modify system state, alter permissions, or require interactive `sudo` prompts during routine inspection.
2. **Diagnostic-First Reporting:** A warning is a detection, not an automatic diagnosis. Every non-`PASS` finding must map to a stable `KNOWNSTATE_*` Finding ID in `config/diagnostic_catalog.json` so `knownstate` can dynamically generate exact, context-aware investigation commands and compact terminal digests.
3. **Strict Tiered Safety for Remediation:** Destructive or system-altering operations must live in explicit action workflows (`maintenance_actions.sh`, `backup.sh`, `duplicate_scan.py --clean`) with preview/dry-run output and explicit user confirmation unless an approved Level 1 `--auto` or explicit `--yes` flag is passed.
4. **GitHub Portability, Aesthetics & Ergonomics:** Code, configuration defaults, documentation, and tests must be portable across any Ubuntu/Debian machine (never hardcode personal usernames, hostnames, or host-specific mount UUIDs in tracked files), with clean, skimmable terminal output and intuitive CLI ergonomics.

**Rename and compatibility (v0.7.0):** The CLI and every technical name are now `knownstate` / `KNOWNSTATE`; `SYSMAINT_*` Finding IDs are no longer accepted. `scripts/install.sh` keeps a `sysmaint` alias link and a completion entry until v1.0. Before upgrading, disable and remove old `sysmaint-report-*.timer` units; the new units are `knownstate-report-*`.

---

## 2. Language & Dependency Constraints
- **Allowed Languages:** Bash (`#!/usr/bin/env bash`), Python 3 (`#!/usr/bin/env python3`), and C (only if low-level system performance or binary inspection genuinely requires it). Do **not** introduce Node.js, Go, Rust, Ruby, or Perl.
- **Zero External Python Dependencies:** Python scripts must use the **Python 3 standard library only** (`json`, `os`, `pathlib`, `subprocess`, `hashlib`, `dataclasses`, `csv`, `re`, `argparse`, `shutil`, `datetime`, `grp`, `typing`, `collections`). Do not require `pip` packages or virtual environments.
- **Defensive Bash:** Use `set -o nounset` and `set -o pipefail` in all scripts. Quote all variable expansions (`"$var"`). Validate CLI arguments upfront (exiting `2` on usage errors before creating reports or temp files). Check external binary availability with `command_exists` (from `lib/common.sh`) and gracefully skip or emit an `INFO` message when optional utilities are absent.

---

## 3. Repository Architecture

```text
Knownstate/
├── knownstate                        # Main CLI entrypoint and command router
├── README.md                         # Installation, quickstart, modules, safety model & configuration
├── GETTING_STARTED.md                # Plain-English beginner guide (setup, first commands, safety & support)
├── CHANGELOG.md                      # User-facing release notes (shown by knownstate whats-new)
├── LICENSE                           # MIT license
├── .github/
│   ├── ISSUE_TEMPLATE/
│   │   ├── bug_report.md             # Bug report template (environment, version, command, sanitized output)
│   │   └── feature_request.md        # Feature request template (problem, change, area, safety impact)
│   └── workflows/ci.yml              # GitHub Actions release gates (catalog, mirror, suites, non-Git archive)
├── config/
│   ├── diagnostic_catalog.json       # Central catalog of KNOWNSTATE_* IDs, significance, diagnostics & remediation
│   ├── settings.conf                 # Portable tracked thresholds, ignore filters, schedules & retention values
│   └── local.conf                    # Host-specific overrides (gitignored; loaded after settings.conf)
├── lib/
│   ├── common.sh                     # Shared logging, output helpers, report capture & Bash findings API
│   ├── findings_engine.py            # Severity ranking, compact digests, placeholder substitution & catalog validator
│   ├── baseline_engine.py            # Point-in-time metric snapshots & trend delta engine
│   ├── drift_engine.py               # Software, persistence (systemd/cron/autostart), listener & security drift engine
│   ├── timer_engine.py               # Report-timer interval validation & systemd user-unit rendering
│   └── bundle_engine.py              # Deterministic support-bundle redaction & settings whitelist
├── modules/
│   ├── health/health_check.sh        # Disk/inodes on all local mounts, RAM/swap, PSI, load, zombies, units, reboot packages
│   ├── boot/boot_audit.sh            # Boot timing, categorized kernel faults, boot-journal categories & /var/crash
│   ├── network/network_audit.sh      # Gateway, bounded DNS, interface errors, listener exposure and drift
│   ├── storage/
│   │   ├── storage_audit.sh          # Filesystems, read-only mounts, fstab, shared HOME scan, large/old files
│   │   └── duplicate_scan.py         # Size + SHA-256 duplicate scanner (Tier 1–3, TXT + CSV, Level 2 --clean)
│   ├── hardware/hardware_audit.sh    # Thermal sensors/sysfs, kernel throttling & non-interactive SMART health
│   ├── security/security_audit.sh    # UID 0, UFW, AppArmor, tmp perms, updates, auto-upgrades, backup age, drift
│   ├── packages/package_audit.sh     # dpkg/APT consistency, held packages, DEB/Snap/Flatpak counts
│   ├── diagnostics/diagnostics.sh    # Hardware & OS environment inventory
│   ├── doctor/doctor.sh              # Read-only runtime, shell, config validation, timer & utility readiness check
│   ├── tour/tour.sh                  # Interactive read-only onboarding walkthrough (3 steps, temporary reports)
│   ├── whats_new/whats_new.sh        # Offline release notes + opt-in GitHub release check
│   ├── maintenance/
│   │   ├── maintenance_audit.sh      # Reclaimable space & pending update audit (compact/full/quiet)
│   │   └── maintenance_actions.sh    # Catalog-driven Detect -> Resolve -> Verify cleanup/upgrade actions
│   ├── backup/
│   │   ├── backup.sh                 # Cross-filesystem backup creation, SHA-256/gzip/tar verify & test-restore
│   │   └── auto_backup.sh            # Unattended external backup runner (systemd user timer/path)
│   ├── investigate/investigate.sh    # Multi-stage read-only deep dive by topic or KNOWNSTATE_* Finding ID
│   ├── resolve/resolve.sh            # Guided tier-aware resolution (levels 1-4, preview/confirm/verify)
│   ├── bundle/bundle.sh              # Read-only sanitized support bundle with MANIFEST & redaction
│   ├── overview/overview.sh          # Master orchestrator combining all audits + compact digest + report diff
│   ├── selftest/selftest.sh          # Toolkit self-audit (files, syntax, catalog cross-ref, contracts & probes)
│   └── timers/report_timers.sh       # Unprivileged systemd user report timers (status/enable/disable/interval/reset)
├── scripts/
│   ├── install.sh                    # Unprivileged ~/.local/bin installer and safe uninstaller
│   ├── knownstate-completion.bash    # Static Bash command/report completion
│   └── sync_md_mirror.sh             # Checkpoint sync: agent-readable Markdown bundles + repository tree
├── docs/
│   └── Knownstate_Tree.txt           # Tracked repository directory tree
├── tests/
│   ├── test_engines.py               # Fast stdlib unittest coverage for lib/ engines
│   └── test_structure.sh             # Structural, syntax, CLI registration, contract & guard test suite
├── snapshots/                        # Runtime JSON baselines (gitignored)
├── reports/                          # Runtime timestamped TXT/CSV audit outputs (gitignored)
├── logs/knownstate.log               # Runtime execution log (gitignored)
├── backups/                          # Runtime local backup staging directory (gitignored)
└── Knownstate_md/                    # Agent-readable Markdown source bundles (01–11) for external reference
```

---

## 4. Unified Findings Engine & Terminal Digest Contract
All audit modules must integrate with `lib/common.sh` and `lib/findings_engine.py`:

1. **Lifecycle in Bash Modules:**
   - Source `$KNOWNSTATE_ROOT/lib/common.sh` and `$KNOWNSTATE_ROOT/config/settings.conf`.
   - Validate CLI arguments upfront before calling `init_findings`.
   - Call `init_findings "<module_name>"` before running checks.
   - Emit findings via:
     ```bash
     record_finding "<SEVERITY>" "<KNOWNSTATE_FINDING_ID>" "<message>" "<evidence>" "<KEY=VALUE;KEY2=VALUE2>"
     ```
   - Finalize cleanly: standalone report-writing modules (`health`, `boot`, `network`, `storage`, `hardware`, `security`, `packages`, `maintenance`, `overview`) use `knownstate_report_module` (saving the complete report in `reports/` while printing a compact digest by default, or honoring `--full` / `--quiet`) and respect `KNOWNSTATE_OVERVIEW_MODE=1` when invoked inside `overview.sh`. Report writers apply dual retention after saving; timer-scheduled writers accept `--notify` for a one-time desktop notification, while diagnostics applies retention only. Overview mode suppresses per-module notifications and only the master overview notifies.
2. **Severity Levels & Exit Codes:**
   - Severities: `PASS` (0), `INFO` (1), `NOTICE` (2), `WARN` (3), `CRITICAL` (4). `ACTIONABLE` is computed automatically for `NOTICE`/`WARN`/`CRITICAL` findings with a Level 1–3 remediation entry.
   - Standard CLI exit codes: `0` (success or user-cancelled prompt), `1` (runtime/operational failure or unknown Finding ID), `2` (invalid CLI usage, wrong argument count, or contract violation).
3. **Catalog Registration (`config/diagnostic_catalog.json`):**
   - Every `KNOWNSTATE_*` string literal used in any `.sh` module **must** exist in `config/diagnostic_catalog.json` (enforced automatically by `knownstate selftest`).
   - Required JSON keys per finding: `"category"`, `"default_severity"`, `"title"`, `"significance"`, `"diagnostics"` (list of shell command strings; supports declared `{KEY}` placeholders). Optional keys: `"remediation"`, `"plain_english"`, and `"next_steps"`. Catalog `schema_version` is `"1.2"`. `"plain_english"` must be a non-empty string whose `{KEY}` placeholders match `placeholder_schema.allowed`; `knownstate investigate` prints it as an `In Plain English :` line right after `Significance :`, and `render-json` schema `1.0` stays unchanged.
   - Every `NOTICE`, `WARN`, and `CRITICAL` finding must have `"next_steps"`: a non-empty list of 2–4 non-empty single-line strings (no tabs, CR, or LF) whose `{KEY}` placeholders match `placeholder_schema.allowed`. Optional helpful `next_steps` are allowed on `INFO`; pure no-action `INFO` findings may omit them. Shell expansions such as `${VAR}` are not treated as `{KEY}` placeholders. `investigate` and `resolve` render the list as `How to Fix / Next Steps:` (or `What You Can Do (Optional):` for `INFO`), including for findings without remediation, and print a context tip when a placeholder remains unfilled.
   - Every `"remediation"` object must include non-empty single-line `"what_it_does"` and `"why_safe"` strings with no `{KEY}` placeholders. `investigate` and `resolve` show `What it does :` / `Why it's safe:` for Levels 1–3 and `What to do   :` / `Why to be careful:` for Level 4. `resolve-info` and `get-remediation` emit these fields plus `next_step_count` and flat single-line `next_step_1`, `next_step_2`, ... keys for Bash `IFS=$'\t'` parsing (`resolve-info` substitutes placeholders).
4. **Machine-Readable Output (`--json`):**
   - Every standalone report writer (`health`, `boot`, `network`, `storage`, `hardware`, `security`, `packages`, `maintenance audit`) and `knownstate overview` accept `--json`, alone or with `--notify`. The complete human-readable report is still saved under `reports/`, dual retention still runs, and notifications still respect `--notify` / `KNOWNSTATE_TIMER_NOTIFY=1`.
   - In json mode stdout carries exactly one JSON document from `lib/findings_engine.py render-json` (`schema_version` `1.0`, `tool`, `version`, `command`, `overall_status`, `counts`, `report_path`, per-module `modules` roll-up for `overview`, and every finding with `id`/`title`/`category`/`context`/`actionable`/`remediation_level`/`remediation_command`/`investigate_command`). Module banners and `[INFO]`/`[PASS]` chatter stay out of stdout, and retention warnings go to stderr.
   - `knownstate_resolve_terminal_detail` in `lib/common.sh` resolves the flag, and `--json` conflicts with `--full` or `--quiet` (exit `2` in either order). `KNOWNSTATE_OVERVIEW_MODE=1` keeps sub-modules on the text capture, so `overview --json` never emits nested JSON objects.
5. **Context-Preserving Commands & Digest Tiers:** `render-digest` and `render-json` keep recorded context keys as shell-quoted arguments on the suggested `knownstate investigate ...` command (for example `UNIT=foo.service SCOPE_FLAG=--user`), so `investigate` substitutes placeholders and never leaves literal `{UNIT}` text. Digest remediation hints carry their safety-tier label (`[Level 1]`, `[Level 2 — preview & confirm]`, `[Level 3 — review & manual confirm]`); Level 4 findings are marked `[Level 4 — manual guidance only]` with no automatic command. Report action blocks print a `Resolve : knownstate resolve <ID> [KEY=VALUE ...]` line so `knownstate resolve` can list exact commands from the latest overview report.

---

## 5. Tiered Remediation Safety Model
- **Level 1 (Safe Automatic):** Expired or count-exceeded Knownstate reports, temporary staging files owned by Knownstate.
- **Level 2 (Interactive Cleanup):** APT cache (`apt-get clean`), `apt-get autoremove`, journal vacuuming, `systemd-tmpfiles --clean`, duplicate file review (`duplicate_scan.py --clean`). Must preview impact and ask `[y/N]` confirmation.
- **Level 3 (Guided Remediation):** Failed systemd services, firewall/AppArmor changes, package DB errors, mount issues. Print diagnostic/repair commands; **never** auto-execute.
- **Level 4 (Manual Intervention Only):** Thermal/SMART hardware alerts, exposed ports, security drift, world-writable sensitive paths, filesystem corruption (`fsck` must **never** be run automatically on mounted filesystems), kernel panics/OOMs, unexpected UID 0 accounts.

`knownstate resolve` enforces this model interactively through `modules/resolve/resolve.sh`. With no arguments it reads the latest `overview` report (or prints a quick prompt when none exists) and lists active `NOTICE`/`WARN`/`CRITICAL` findings with their tier and exact `knownstate resolve <ID> [KEY=VALUE ...]` command. With a Finding ID it shows the title, `In Plain English` summary, safety level, and the `next_steps` playbook: Levels 1–2 show `What it does` and `Why it's safe`, run the catalog `dry_run` preview, prompt `Run this Level <N> action now? [y/N]: ` (exiting `0` on `N`, empty input, or non-interactive stdin), run the catalog `command` only after `y`, then immediately run `verify`; Level 3 shows the same safety details before the read-only preview and prints `[Level 3 — Manual Confirmation Required]` with copy-pasteable repair and verify commands; Level 4 prints `[Level 4 — Manual Intervention Only]`, `What to do`, `Why to be careful`, and the catalog guidance without executing anything. Findings without remediation still show their playbook and the `No automated remediation is defined` message. An unfilled placeholder prints a short `KEY=VALUE` tip. `modules/maintenance/maintenance_actions.sh` shows the same safety explanation in `remediation_gate`. Unknown IDs exit `1` and invalid usage exits `2`. The command never prompts for `sudo`.

---

## 6. Release Milestones & Architectural Standards

The v0.9.0 milestone adds core contract hardening and atomic snapshots, the fast Python engine unit-test suite and `doctor` configuration validation, context-preserving `investigate` hints, guided `knownstate resolve`, sanitized `knownstate bundle` archives, and the scan speedups, all-mount health/PSI checks, network/autostart drift, and backup/auto-upgrade audits described in items 5–7 (all **implemented and released**). The v0.8.1 milestone was a patch and onboarding release that adds the `0.8.1` version bump, `GETTING_STARTED.md`, the read-only `knownstate tour`, `In Plain English` explanations for all non-PASS findings, offline `knownstate whats-new` with opt-in `--check`, the one-time post-update notice, and the help/support footer (all **implemented and released**). It builds on the v0.8.0 report-automation features: toggleable `systemd` user report timers, dual report retention, and toggleable desktop notifications. Every module must keep the same data contract:

1. **Automated Report Schedules (`systemd` User Timers) — IMPLEMENTED:**
   - `knownstate timer status|enable <report>|disable <report>|interval <report> <interval|default>|reset <report>|notify <on|off|status>|help` manages unprivileged user units in `~/.config/systemd/user/knownstate-report-<report>.{service,timer}` through `modules/timers/report_timers.sh` and `lib/timer_engine.py`; it never uses root or system-wide unit edits.
   - Supported reports are `overview`, `health`, `boot`, `network`, `storage`, `security`, `packages`, `maintenance`, `hardware` and `duplicates`. Defaults live in `config/settings.conf` as `TIMER_INTERVAL_*` (`hourly`, `daily`, `weekly`, `monthly`, or a raw systemd `OnCalendar=` expression); `timer interval` persists a per-report override in the timer unit and `default` restores the configured default.
   - Generated services run one `knownstate <command> --quiet` (`maintenance audit --quiet` for maintenance), so scheduled runs save complete timestamped reports under `reports/` in exactly the same format and naming convention as manual runs. Timer units set `Persistent=true`, and the service path uses `%h` (or the resolved `$KNOWNSTATE_ROOT` when the tree is relocated), never a personal home directory.
   - `enable` renders both units, reloads the user manager, then enables the timer; an existing timer unit's `OnCalendar=` is preserved, so a custom interval survives disabling and re-enabling (`timer interval <report> default` and `timer reset` are the explicit ways back to the configured default). `disable` stops and disables it while keeping the files; `reset` disables and removes them. `timer notify on|off` persists `TIMER_NOTIFY_ENABLED` in the gitignored `config/local.conf` (creating it, or appending to it, when the key is absent) so the tracked `config/settings.conf` keeps its portable `false` default, and reconciles `Environment=KNOWNSTATE_TIMER_NOTIFY=1` drop-ins for existing services, so notifications toggle without regenerating unit files. All systemd interaction is `systemctl --user`, and the sandbox hooks (`KNOWNSTATE_TIMER_UNIT_DIR`, `KNOWNSTATE_TIMER_DRY_RUN`) keep tests out of the live unit directory.
2. **Dual Report Retention (Age-Based + Max Count per Report Type) — IMPLEMENTED:**
   - `config/settings.conf` keeps `REPORT_RETENTION_DAYS=30` and defines `MAX_REPORTS_*` for all eleven report types (overview 12, health 30, boot 30, network 30, storage 12, hardware 12, security 30, packages 12, diagnostics 12, maintenance 30, duplicates 6). A positive cap keeps the newest N; `0` disables count pruning for that type; missing/empty/invalid values use the engine defaults.
   - `lib/report_retention.py` exposes `select|count|prune`. Names must match `<type>_<YYYYmmdd_HHMMSS[_subsecond]>.{txt,csv}` with a whitelisted type; `.txt` and `.csv` sharing a stem are pruned together. Age eligibility requires every file in the stem to be older than the cutoff; with `REPORT_RETENTION_DAYS=0` the cutoff is today's midnight, so the just-written report survives automatic pruning. Count eligibility keeps the newest N stems by timestamp. Other report types and non-report files are never touched.
   - Pruning runs automatically after every saved report through `knownstate_prune_reports` in `lib/common.sh` (used by `knownstate_report_module`, `overview.sh`, `diagnostics.sh`, and `duplicate_scan.py`) and on demand through `knownstate maintenance clean-reports`; `maintenance_audit.sh` reports both age- and count-exceeding files. The catalog verify command uses the same engine, and `KNOWNSTATE_REPORTS_DIR`/`KNOWNSTATE_SETTINGS_FILE`/`KNOWNSTATE_SNAPSHOT_DIR`/`KNOWNSTATE_LOG_DIR`/`KNOWNSTATE_LOG_FILE` keep tests isolated.
3. **Toggleable Desktop Notifications for Timed Reports — IMPLEMENTED:**
   - `TIMER_NOTIFY_ENABLED=false` is the portable tracked default, and the single persisted preference lives in the host's gitignored `config/local.conf`; `knownstate timer notify on|off|status` writes that key atomically through `lib/timer_engine.py set-notify` — replacing it in place, appending it, or creating `local.conf` with a short header — and writes/removes systemd drop-ins for existing timer services, so the tracked `settings.conf` always stays byte-for-byte at `TIMER_NOTIFY_ENABLED=false`. Scheduled services run with `KNOWNSTATE_TIMER_NOTIFY=1`; manual report commands only notify when `--notify` is passed. Notifications never regenerate `.service` units.
   - `lib/notify_engine.py` composes a non-intrusive `notify-send` payload with the report name, full status, `Pass/Info/Notice/WARN/Critical/Actionable` totals, and up to five **new** `NOTICE`/`WARN`/`CRITICAL` findings relative to the previous report of the same type (state under `snapshots/notifications/`). The first report establishes a baseline; recurring findings do not repeat. Urgency maps CRITICAL→critical, WARN→normal, otherwise low. Duplicate scans summarize groups/files/recoverable/new groups.
   - Missing `notify-send`, no GUI/D-Bus session, a delivery timeout, or an unwritable state path logs `INFO` and exits `0`; notifications never change the report/audit exit code and never use modal actions. Tests use `KNOWNSTATE_NOTIFY_DRY_RUN`/`KNOWNSTATE_NOTIFY_SEND` and temp state so no real popup is sent.
4. **GitHub Release Readiness:**
   - Eliminate host-specific hardcoded paths or usernames in tracked defaults (derive paths from `$KNOWNSTATE_ROOT` / `$HOME`), maintain a clear `README.md` with installation, quickstart, configuration, and safety-model documentation, and keep terminal formatting crisp and consistent across all commands.
   - Public release assets are `README.md`, the MIT `LICENSE`, `scripts/install.sh`, and `scripts/knownstate-completion.bash`; host-specific values belong only in the gitignored `config/local.conf`, which is loaded immediately after `config/settings.conf`. The installer is unprivileged, refuses unrelated symlink/file collisions, never edits shell profiles or `/usr/local/bin`, and can be exercised safely under a temporary `HOME`. Timer commands reject root and preflight the unprivileged systemd user manager before writing units.
   - `knownstate doctor` is the first-run readiness check. It reports the Bash/Python runtime, the resolved checkout and runtime-directory write access, `PATH` and Bash completion, `config/settings.conf` plus the optional `config/local.conf`, catalog validation, the `systemd` user manager and notifications, and the core/optional utilities (naming the audit module that uses each optional tool). It also validates the active threshold, retention, and timer values read from both configuration files — integer and `0-100` percentage checks, non-negative retention counts, `warn < crit` ordering for disk/inode/memory/temperature pairs, and `lib/timer_engine.py` interval validation for every `TIMER_INTERVAL_*` key — printing `[WARN]` diagnostics with the offending key name and never rewriting either file. It is read-only, saves no report, exits `0`/`1`/`2`, and never prompts for `sudo`.
5. **Guided Resolution & Sanitized Support Bundles (v0.9.0 Milestone 3) — IMPLEMENTED:**
   - `knownstate resolve [FINDING_ID [KEY=VALUE ...]]` (`modules/resolve/resolve.sh`) reads the latest `overview` report to list active `NOTICE`/`WARN`/`CRITICAL` findings with tiers and exact resolve commands, or displays one finding's title, `In Plain English` summary, safety level, `next_steps` playbook, and remediation safety explanation. Level 1–2 actions preview, prompt `[y/N]`, execute, and verify; Level 3 prints `[Level 3 — Manual Confirmation Required]` plus manual repair/verify commands; Level 4 prints `[Level 4 — Manual Intervention Only]`, manual-scope safety details, and guidance only. `lib/findings_engine.py` provides `resolve-info` and `resolve-list` for catalog resolution and report parsing; `resolve-info` and `get-remediation` emit flat single-line `next_step_N`, `next_step_count`, `what_it_does`, and `why_safe` fields.
   - `knownstate bundle [--output PATH]` (`modules/bundle/bundle.sh` with `lib/bundle_engine.py`) is strictly read-only and collects `knownstate --version`, `knownstate doctor`, `knownstate timer status`, `knownstate overview --json` plus the saved report, and whitelisted keys from `config/settings.conf` + `config/local.conf` (never raw shell lines or unknown/secret keys). `lib/bundle_engine.py` deterministically redacts `$USER` → `<USER>`, `$HOME` → `<HOME>`, hostname/FQDN → `<HOST>`, non-loopback IPv4/IPv6 → `<IP_N>`, MAC addresses → `<MAC_N>`, and `/dev/disk/by-uuid/*` or UUIDs → `<UUID_N>` across all collected files. It writes `reports/knownstate_bundle_<YYYYmmdd_HHMMSS>.tar.gz` (or `--output PATH`, refusing to overwrite existing files) with a `MANIFEST.txt` listing every included file and redaction rule, never prompts for `sudo`, and exits `2` on invalid usage.
6. **Scan Speedups, All-Mount Health, PSI, Drift & Security Audits (v0.9.0 Milestone 4) — IMPLEMENTED:**
   - **Speedups:** `modules/storage/duplicate_scan.py` computes a 4 KiB prefix SHA-256 for same-size candidates before full SHA-256 verification, so every reported duplicate is still confirmed by full hash. `modules/packages/package_audit.sh` caches one `dpkg-query -W` output (`load_dpkg_status`) for both database-state checks and installed package counting. `modules/storage/storage_audit.sh` walks `$HOME` once (`load_home_scan`) and reuses `HOME_SCAN_DATA` for top directories, large files, and old Downloads. `lib/baseline_engine.py` uses `du -sm` with a Python walk fallback and shares `parse_failed_units`/`collect_failed_units` across system and user `systemctl --failed` output. `modules/network/network_audit.sh` bounds the DNS lookup with `timeout 5 getent hosts` (falling back only when `timeout` is unavailable), keeps the DNS failure finding, and accepts `KNOWNSTATE_RESOLV_CONF` as a test hook.
   - **All-mount capacity & PSI:** `modules/health/health_check.sh` uses `df -P -T` (and `df -P -T -i`) to check every real local mount, skips virtual/pseudo filesystems and read-only squashfs/iso9660 mounts, and honors `MOUNT_IGNORE_PATTERNS` (default `/snap/*`). Root keeps the existing root IDs; non-root mounts emit `KNOWNSTATE_DISK_MOUNT_WARN`/`_CRITICAL` and `KNOWNSTATE_INODE_MOUNT_WARN`/`_CRITICAL` with a `MOUNT=<path>` context, and healthy runs emit `KNOWNSTATE_DISK_MOUNTS_OK`/`KNOWNSTATE_INODE_MOUNTS_OK`. `/proc/pressure/{cpu,memory,io}` `avg10`/`avg60` values are compared against `PSI_CPU_WARN_*`, `PSI_MEMORY_WARN_*`, and `PSI_IO_WARN_*` (`KNOWNSTATE_PSI_PRESSURE`, `KNOWNSTATE_PSI_OK`, and `INFO` `KNOWNSTATE_PSI_UNAVAILABLE` when PSI is not present). The reboot notice includes deduplicated package names from `/var/run/reboot-required.pkgs` when readable. Test hooks: `KNOWNSTATE_PROC_PRESSURE_DIR`, `KNOWNSTATE_REBOOT_REQUIRED_FILE`, `KNOWNSTATE_REBOOT_PKGS_FILE`, and `KNOWNSTATE_SHARED_FINDINGS_FILE`.
   - **Drift & security:** `lib/drift_engine.py` records externally bound TCP/UDP listeners (`0.0.0.0`, `::`, or non-loopback) in `snapshots/network_baseline.json` and reports new ones with `KNOWNSTATE_NET_NEW_LISTENER` (`NOTICE`), initialized with `KNOWNSTATE_NET_LISTENERS_BASELINE` on first run; `modules/network/network_audit.sh` pipes `ss -tulnp` into `drift_engine.py network-drift --stdin`. Software drift also collects `~/.config/autostart/*.desktop` (content hashes) and user timers (`~/.config/systemd/user/*.timer` plus `systemctl --user list-timers --all --no-legend --plain`), labeling Autostart Added/Updated/Removed and User Timers Added/Removed. `modules/security/security_audit.sh` reads `/etc/apt/apt.conf.d/20auto-upgrades` without edits (`KNOWNSTATE_SECURITY_AUTO_UPGRADES_OK` PASS vs `KNOWNSTATE_SECURITY_AUTO_UPGRADES_DISABLED` NOTICE) and checks the newest archive in `BACKUP_EXPECT_DIR` against `BACKUP_MAX_AGE_DAYS` (`KNOWNSTATE_SECURITY_BACKUP_FRESH` PASS, `_STALE`/`_MISSING` NOTICE, `_NOT_CONFIGURED` INFO; test hook `KNOWNSTATE_AUTO_UPGRADES_FILE`).
   - All 18 new catalog findings are registered with `plain_english` explanations (`config/diagnostic_catalog.json`, 123 total), `MOUNT` is an allowed placeholder, and `config/settings.conf`, `lib/bundle_engine.py`, and `modules/doctor/doctor.sh` include the new keys.
7. **Core Hygiene, Engine Unit Tests & Doctor Config Validation (v0.9.0 Milestones 1–2) — IMPLEMENTED:**
   - Shared report helpers in `lib/common.sh` (`knownstate_parse_report_args`, `knownstate_finish_report_module`) remove duplicate flag parsing and footers; source-time directory creation is gone, `log_write` creates the log directory on demand, and `knownstate --version`/`--help` create no runtime directories.
   - Snapshots (`baseline_history.json`, `software_baseline.json`, `security_baseline.json`) honor `KNOWNSTATE_SNAPSHOT_DIR` and write atomically via a temp file plus `os.replace`. `overview.sh` records `KNOWNSTATE_OVERVIEW_MODULE_FAILED` when a sub-module fails, `storage_audit.sh` decodes fstab octal escapes, `report_retention.py` strips inline comments, and completion drops duplicates and unsupported options.
   - `tests/test_engines.py` runs 35 standard-library unit tests over `findings_engine`, `report_retention`, `notify_engine`, `timer_engine`, `baseline_engine`, and `drift_engine`, including schema `1.2` playbook validation, flat metadata fields, rendering, and JSON schema `1.0` key stability; it runs in `tests/test_structure.sh` and CI, including the relocated non-Git export. `tests/test_structure.sh` also runs every report writer with `--json` and parses the documents.
   - `knownstate doctor` validates the active threshold, retention, and timer values read-only and names each offending key (details in item 4).

---

## 7. Mandatory Verification & Maintenance Workflow
Before considering any task complete, agents **must** run and pass all five release gates on their feature branch. A failing gate blocks the task, and the result must be reported with real counts.

1. **Catalog validation (when catalog entries are modified):** `python3 lib/findings_engine.py validate-catalog config/diagnostic_catalog.json` must exit `0` and report the expected entry count.
2. **Self-test:** `./knownstate selftest` must pass every check (required files, executable bits, `bash -n`, `py_compile`, JSON catalog schema, cross-module `KNOWNSTATE_*` ID registration, contracts, and module behavior). Every added feature, flag, setting, or fix must come with new unit or sandbox assertions in `modules/selftest/selftest.sh`, not just a manual probe.
3. **Structural suite:** `bash tests/test_structure.sh` must pass every check (structural assertions, CLI command registration, `pipefail` hygiene, non-destructive argument guards, portability literals, and the `0`/`1`/`2` exit-code contract).
4. **Mirror sync:** `bash scripts/sync_md_mirror.sh` must run, and then `bash scripts/sync_md_mirror.sh --check` must exit `0`, so `Knownstate_md/` and `docs/Knownstate_Tree.txt` match the tracked tree.
5. **Relocated non-Git smoke check and diff hygiene:** export the committed tree with `git archive HEAD | tar -x -C "$(mktemp -d)"` into a temporary directory **outside** the repository, confirm the extract has no `.git`, then run `./knownstate selftest` and `bash tests/test_structure.sh` inside it (both must pass and print their non-Git skip note). `git diff --check` must also be clean, with no whitespace errors or conflict markers.

Supporting rules:
- The fast Python engine suite (`python3 tests/test_engines.py`, stdlib `unittest`, under 2 seconds) must stay green and runs from `tests/test_structure.sh` and CI, including inside the relocated non-Git archive export.
- Whenever new files, commands, settings, or maintenance actions are added, update `tests/test_structure.sh` and `modules/selftest/selftest.sh` to cover them, including dual retention (selftest section 20), notifications (section 21), public-release portability/ergonomics (section 22), onboarding and release docs (section 26), user-unit scope fix (section 27), core hygiene (section 28), configuration validation (section 29), resolve/bundle behavior (sections 30–31), and speed/all-mount/PSI/drift/security coverage (section 32).
- Update `PROGRESS.md` at every checkpoint (Workflow Rule 5) so the next session knows what changed, what is blocked, and the exact next step.
- CI (`.github/workflows/ci.yml`) mirrors these gates on every push and pull request, including both suites inside a relocated non-Git `git archive` export. CI is a backstop for the branches that reach GitHub, never a substitute for running the gates locally before the pull request.
````

---

## PROGRESS.md

- **Path:** `PROGRESS.md` | **Language:** markdown | **Lines:** 61
- **Summary:** PROGRESS.md — Knownstate (`knownstate`) Development Status & Roadmap

````markdown
# PROGRESS.md — Knownstate (`knownstate`) Development Status & Roadmap

**Current Version:** `0.9.0` | **Public Release:** `0.9.0` | **Last Updated:** 2027-01-01

**Status:** `Knownstate v0.9.0` is the current public release at `JWw0JWw/knownstate` (tagged `v0.9.0`). `main` is protected. All eleven report modules, the unified findings engine, catalog-driven remediation, baseline and drift tracking, guided `resolve`, sanitized `bundle`, report timers, retention, notifications, JSON output, `doctor` config validation, and the v0.9.0 speed and audit improvements are merged and pass all Section 7 release gates. Source checkpoints now use the condensed, agent-readable `Knownstate_md/` bundle set generated by `scripts/sync_md_mirror.sh`.

### Exact Next Step

Review and merge branch `feat/actionable-fix-playbooks`: it adds catalog schema `1.2` plain-English `next_steps` fix playbooks for every `NOTICE`/`WARN`/`CRITICAL` finding, `what_it_does`/`why_safe` explanations for every remediation, safe flat TSV rendering, and placeholder tips in `investigate`, `resolve`, and maintenance actions. All Section 7 release gates pass; commit, push, and merge stay with the user.

---

## Completed Release History (`v0.1.0` – `v0.9.0`)

Full user-facing release notes live in `CHANGELOG.md`; file-level detail lives in Git history.

| Release | Summary |
| --- | --- |
| `v0.1.0` – `v0.6.0` | Core CLI and shared library, unified findings/catalog engine, audit modules (`health`, `boot`, `network`, `storage`, `security`, `packages`, `maintenance`, `diagnostics`), baseline trends, software/security drift, targeted `investigate`, backup automation, self-test, and structural suite. |
| `v0.7.0` | Public rename to `Knownstate`/`knownstate` (temporary `sysmaint` alias), portable `config/local.conf`, unprivileged installer, Bash completion, toggleable `systemd --user` report timers, dual report retention, toggleable desktop notifications, and checkpoint mirror sync. |
| `v0.8.0` | Gitignored timer-notify preference, read-only `knownstate doctor` readiness check, machine-readable `--json` output for every report writer and `overview`, README discoverability, and issue templates. |
| `v0.8.1` | Onboarding release: `GETTING_STARTED.md`, read-only `knownstate tour`, `In Plain English` explanations for non-PASS findings, offline `knownstate whats-new` with opt-in `--check`, one-time upgrade notice, help/support footer, and the user-unit diagnostic fix. |
| `v0.9.0` | Contract hardening and atomic snapshots; `tests/test_engines.py` (33 tests) and `doctor` config validation; context-preserving `investigate`/`resolve` commands and guided `knownstate resolve`; sanitized `knownstate bundle`; faster scans; all-mount disk/inode and PSI checks with reboot packages; external-listener, autostart, and user-timer drift; auto-upgrade and backup-freshness checks. Includes `v0.9.0 Milestone 4` (speedups, all-mount/PSI, drift, backup/auto-upgrade audits); merged, tagged `v0.9.0`, and documented as the current public release. |

---

## Checkpoints (`v0.9.0` Forward)

### 54. [x] Agent-Readable Markdown Mirrors & Streamlined Progress (CHECKPOINT 2026-12-28)

Implemented on branch `feat/agent-readable-md-mirrors` from `main`.

- **Streamlined `PROGRESS.md`:** condensed checkpoints 1–53 into the scannable Completed Release History table (`v0.1.0` – `v0.9.0`), kept the top status header and `Exact Next Step`, kept detailed entries from `v0.9.0` forward, and replaced the old Phase 1–9 roadmap with the unscheduled `v0.10.0` candidate ideas (DKMS/kernel-module build health, NVMe/SMART wear delta tracking, headless `TIMER_NOTIFY_CMD` hook, `--format md|html` export, and `knownstate init`).
- **New Markdown mirror generator:** replaced `scripts/sync_txt_mirror.sh` with `scripts/sync_md_mirror.sh`, which keeps the same tracked-file enumeration and ignore rules (including the non-Git archive fallback, `.agents`/`.freebuff`/runtime exclusions, and `config/local.conf` exclusion) and groups sources into deterministic agent-readable bundles under `Knownstate_md/`: 11 bundles currently (`01_project_docs.md` through `10_tests_and_ci.md`, plus `11_other_sources.md` for files outside those buckets, currently `modules/doctor/doctor.sh`). Each bundle has a bundle/version/file-count header, a linked Table of Contents, per-file path/language/line metadata, a header-comment summary when present, and the full content in a syntax-tagged fenced code block (4+ backtick fence for Markdown). The repository tree and `--check` now cover `Knownstate_md/*.md` and `docs/Knownstate_Tree.txt`; stale bundles are pruned.
- **Removed obsolete mirror:** deleted `Knownstate_in_txt/` and `scripts/sync_txt_mirror.sh`.
- **Tests, CI, and docs:** updated `modules/selftest/selftest.sh` (required files, pipefail list, section 14, and section 22 non-Git extract), `tests/test_structure.sh` (mirror/tree/bundle checks, non-Git and nested-repo extracts, pipefail list), `.github/workflows/ci.yml`, `AGENTS.md`, and `README.md` to use `scripts/sync_md_mirror.sh` and `Knownstate_md/`.
- **Files modified:** `PROGRESS.md`, `AGENTS.md`, `README.md`, `.github/workflows/ci.yml`, `knownstate` (trailing-whitespace cleanup so embedded bundle content passes diff checks), `lib/baseline_engine.py` (same cleanup), `modules/selftest/selftest.sh`, `tests/test_structure.sh`, `docs/Knownstate_Tree.txt` (regenerated), and the new `scripts/sync_md_mirror.sh` and `Knownstate_md/` bundles (`01_project_docs.md`, `02_cli_and_core_lib.md`, `03_config_and_catalog.md`, `04_python_engines.md`, `05_health_boot_hardware.md`, `06_network_and_security.md`, `07_storage_and_packages.md`, `08_maintenance_and_backup.md`, `09_reporting_and_ux.md`, `10_tests_and_ci.md`, `11_other_sources.md`); removed `scripts/sync_txt_mirror.sh` and all 46 files under `Knownstate_in_txt/`.
- **Active bugs or blockers:** none known.
- **Next step:** review, commit, push, and merge branch `feat/agent-readable-md-mirrors`; commit and push stay with the user.

### 55. [x] Actionable Fix Playbooks & Remediation Safety Explanations (CHECKPOINT 2027-01-01)

Implemented on branch `feat/actionable-fix-playbooks` from `main`.

- **Catalog schema `1.2`:** bumped `config/diagnostic_catalog.json` from `1.1` to `1.2`; added 2–4 plain-English, single-line `next_steps` playbooks to all 63 `NOTICE`/`WARN`/`CRITICAL` findings plus helpful optional playbooks to 8 `INFO` findings (leaving pure no-action `INFO` findings clean), with Ubuntu/Debian troubleshooting, allowlist/ignore keys in `config/local.conf`, and harmless-noise guidance; added single-line `what_it_does` and `why_safe` strings to all 30 remediation objects.
- **Engine and TSV bridge:** updated `lib/findings_engine.py` to ignore `${VAR}` shell variables in placeholder scans, validate `next_steps` and remediation safety fields, emit flat `next_step_count`/`next_step_N`/`what_it_does`/`why_safe` keys from `resolve-info` and `get-remediation`, render headings, safety details, and the unresolved-placeholder tip in `render-investigate`, and keep `render-json` schema `1.0` keys unchanged.
- **CLI rendering:** updated `modules/resolve/resolve.sh` to show playbooks for every finding (including no-remediation, Level 3, Level 4, and helpful `INFO`), show `What it does`/`Why it's safe` before previews and commands, show `What to do`/`Why to be careful` for Level 4, and print the context tip; updated `modules/maintenance/maintenance_actions.sh` so `remediation_gate` shows the safety explanation; updated `modules/investigate/investigate.sh` help text.
- **Tests and docs:** updated synthetic catalogs to schema `1.2` in `modules/selftest/selftest.sh` and `tests/test_structure.sh`; added validation, rendering, flat-field, JSON key-stability, no-remediation, `INFO`, Level 4, maintenance, and placeholder-tip coverage in `tests/test_engines.py`, `modules/selftest/selftest.sh`, and `tests/test_structure.sh`; updated `GETTING_STARTED.md`, `README.md`, and `AGENTS.md`; regenerated `Knownstate_md/` bundles and `docs/Knownstate_Tree.txt`.
- **Files modified:** `PROGRESS.md`, `AGENTS.md`, `README.md`, `GETTING_STARTED.md`, `config/diagnostic_catalog.json`, `lib/findings_engine.py`, `modules/investigate/investigate.sh`, `modules/resolve/resolve.sh`, `modules/maintenance/maintenance_actions.sh`, `modules/selftest/selftest.sh`, `tests/test_engines.py`, `tests/test_structure.sh`, `Knownstate_md/*.md`, and `docs/Knownstate_Tree.txt`.
- **Active bugs or blockers:** none known.
- **Next step:** review, commit, push, and merge branch `feat/actionable-fix-playbooks`; commit and push stay with the user.

---

## Candidate Roadmap (`v0.10.0` Ideas — Unscheduled)

- **DKMS & kernel-module build health audit:** detect broken `dkms status` builds after kernel upgrades.
- **NVMe / SMART wear delta tracking:** store drive wear and usage data in `baseline_engine.py` and alert on changes.
- **Optional headless alert command hook:** add `TIMER_NOTIFY_CMD` so server users without a desktop session can receive alerts.
- **Standalone Markdown/static-HTML report export:** add `--format md|html` to export saved reports.
- **Interactive `config/local.conf` setup helper:** add `knownstate init` to guide host-specific overrides.
````

---

## docs/Knownstate_Tree.txt

- **Path:** `docs/Knownstate_Tree.txt` | **Language:** text | **Lines:** 97

```text
Knownstate
├── .github/
│   ├── ISSUE_TEMPLATE/
│   │   ├── bug_report.md
│   │   └── feature_request.md
│   └── workflows/
│       └── ci.yml
├── .gitignore
├── AGENTS.md
├── CHANGELOG.md
├── GETTING_STARTED.md
├── Knownstate_md/
│   ├── 01_project_docs.md
│   ├── 02_cli_and_core_lib.md
│   ├── 03_config_and_catalog.md
│   ├── 04_python_engines.md
│   ├── 05_health_boot_hardware.md
│   ├── 06_network_and_security.md
│   ├── 07_storage_and_packages.md
│   ├── 08_maintenance_and_backup.md
│   ├── 09_reporting_and_ux.md
│   ├── 10_tests_and_ci.md
│   └── 11_other_sources.md
├── LICENSE
├── PROGRESS.md
├── README.md
├── backups/
├── config/
│   ├── diagnostic_catalog.json
│   └── settings.conf
├── docs/
│   ├── Knownstate_Tree.txt
│   └── Knownstate_path.txt
├── knownstate
├── lib/
│   ├── baseline_engine.py
│   ├── bundle_engine.py
│   ├── common.sh
│   ├── drift_engine.py
│   ├── findings_engine.py
│   ├── notify_engine.py
│   ├── report_retention.py
│   └── timer_engine.py
├── logs/
├── modules/
│   ├── backup/
│   │   ├── auto_backup.sh
│   │   └── backup.sh
│   ├── boot/
│   │   └── boot_audit.sh
│   ├── bundle/
│   │   └── bundle.sh
│   ├── diagnostics/
│   │   └── diagnostics.sh
│   ├── doctor/
│   │   └── doctor.sh
│   ├── hardware/
│   │   └── hardware_audit.sh
│   ├── health/
│   │   └── health_check.sh
│   ├── investigate/
│   │   └── investigate.sh
│   ├── maintenance/
│   │   ├── maintenance_actions.sh
│   │   └── maintenance_audit.sh
│   ├── network/
│   │   └── network_audit.sh
│   ├── overview/
│   │   └── overview.sh
│   ├── packages/
│   │   └── package_audit.sh
│   ├── resolve/
│   │   └── resolve.sh
│   ├── security/
│   │   └── security_audit.sh
│   ├── selftest/
│   │   └── selftest.sh
│   ├── storage/
│   │   ├── duplicate_scan.py
│   │   └── storage_audit.sh
│   ├── timers/
│   │   └── report_timers.sh
│   ├── tour/
│   │   └── tour.sh
│   └── whats_new/
│       └── whats_new.sh
├── reports/
├── scripts/
│   ├── install.sh
│   ├── knownstate-completion.bash
│   └── sync_md_mirror.sh
├── snapshots/
└── tests/
    ├── test_engines.py
    └── test_structure.sh

33 directories, 61 files
```
