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
