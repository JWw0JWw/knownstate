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
