# Knownstate Changelog

Release notes for Knownstate users. For developer checkpoints and release
gates, see `PROGRESS.md`. You can read these notes offline with
`knownstate whats-new` or view them on the
[GitHub Releases page](https://github.com/JWw0JWw/knownstate/releases).

## v0.9.0 — 2026-12-25

The v0.9.0 release is staged and will be tagged on GitHub after review.
`Knownstate v0.8.1` is the current public release until v0.9.0 is tagged.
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
easier to keep up to date. `Knownstate v0.8.1` is the current public release.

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
