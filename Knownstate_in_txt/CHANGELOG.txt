# Knownstate Changelog

Release notes for Knownstate users. For developer checkpoints and release
gates, see `PROGRESS.md`. You can read these notes offline with
`knownstate whats-new` or view them on the
[GitHub Releases page](https://github.com/JWw0JWw/knownstate/releases).

## v0.8.1 — 2026-12-18 (upcoming)

A patch and onboarding release that makes Knownstate easier to learn and
easier to keep up to date. `Knownstate v0.8.0` is the current public release
until `v0.8.1` is tagged.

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
