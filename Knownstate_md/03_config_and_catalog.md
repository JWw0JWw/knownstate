# Knownstate Agent Mirror — Configuration and Catalog

- **Bundle:** `03_config_and_catalog.md`
- **Knownstate Version:** `0.9.0`
- **Included Files:** 2

## Table of Contents

- [config/diagnostic_catalog.json](#configdiagnostic_catalogjson)
- [config/settings.conf](#configsettingsconf)
---

## config/diagnostic_catalog.json

- **Path:** `config/diagnostic_catalog.json` | **Language:** json | **Lines:** 1893

```json
{
  "schema_version": "1.2",
  "placeholder_schema": {
    "allowed": [
      "UNIT",
      "SCOPE_FLAG",
      "MOUNT"
    ]
  },
  "findings": {
    "KNOWNSTATE_DISK_SPACE_OK": {
      "category": "storage",
      "default_severity": "PASS",
      "title": "Root filesystem capacity is within normal limits",
      "significance": "Sufficient free disk space is available for normal system operation and package updates.",
      "diagnostics": []
    },
    "KNOWNSTATE_DISK_SPACE_HIGH": {
      "category": "storage",
      "default_severity": "WARN",
      "title": "Root filesystem usage exceeds warning threshold",
      "significance": "High disk utilization can prevent package updates, block log writes, and degrade system stability.",
      "plain_english": "The main drive is getting full. Free up some space soon so updates, logs, and apps still have room to work.",
      "diagnostics": [
        "df -hT -x tmpfs -x devtmpfs -x squashfs",
        "sudo du -xhd 1 /var | sort -h | tail -n 15",
        "knownstate storage"
      ],
      "next_steps": [
        "Run `sudo du -xhd 1 /var | sort -h | tail -n 15` to see which system folders use the most space.",
        "Clear safe caches such as APT archives with `knownstate resolve KNOWNSTATE_APT_CACHE_LARGE` or old journal logs with `knownstate maintenance journal-clean`.",
        "Move large personal files to another drive, or add storage if the root disk stays above 80% full."
      ]
    },
    "KNOWNSTATE_DISK_SPACE_CRITICAL": {
      "category": "storage",
      "default_severity": "CRITICAL",
      "title": "Root filesystem usage is critically full",
      "significance": "Critically low disk space can cause service crashes, failed boots, and data corruption.",
      "plain_english": "The main drive is almost out of free space. Act now: move or remove large files so the system can keep running and updating safely.",
      "diagnostics": [
        "df -hT -x tmpfs -x devtmpfs -x squashfs",
        "sudo du -xhd 1 / | sort -h | tail -n 15",
        "sudo find /var/log -type f -size +50M -exec ls -lh {} +"
      ],
      "remediation": {
        "level": 4,
        "guidance": "No automated cleanup: identify the largest consumers, move or archive data deliberately, and only delete files you have verified are disposable.",
        "description": "Manual disk space recovery",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "df -P / | awk 'NR==2 {gsub(\"%\",\"\",$5); print $5}'",
        "what_it_does": "Explains how to find the largest space users and free space safely by hand.",
        "why_safe": "Nothing is deleted automatically; you review and choose every file before moving or removing it."
      },
      "next_steps": [
        "Stop large downloads or updates, then run `sudo du -xhd 1 / | sort -h | tail -n 15` to find the biggest folders.",
        "Move personal files to another drive or delete only files you have confirmed you no longer need.",
        "Check `df -h /` again; if it is still near full, clear the APT cache with `knownstate resolve KNOWNSTATE_APT_CACHE_LARGE`."
      ]
    },
    "KNOWNSTATE_DISK_SPACE_UNKNOWN": {
      "category": "storage",
      "default_severity": "CRITICAL",
      "title": "Unable to determine root filesystem usage",
      "significance": "Storage capacity could not be read, indicating a possible mount or filesystem issue.",
      "plain_english": "Knownstate could not read how full the main drive is. That usually points to a mount or filesystem problem, so check it soon.",
      "diagnostics": [
        "df -P /",
        "findmnt /"
      ],
      "next_steps": [
        "Check that the root filesystem is mounted by running `findmnt /` and `df -P /`.",
        "Review recent kernel storage errors with `journalctl -k -b -p 3 --no-pager | tail -n 30` before rebooting.",
        "If `/` will not mount, back up important data and check the disk from rescue mode before making changes."
      ]
    },
    "KNOWNSTATE_INODE_OK": {
      "category": "storage",
      "default_severity": "PASS",
      "title": "Filesystem inode usage is normal",
      "significance": "Plenty of filesystem metadata slots remain available for creating new files.",
      "diagnostics": []
    },
    "KNOWNSTATE_INODE_HIGH": {
      "category": "storage",
      "default_severity": "WARN",
      "title": "Root filesystem inode usage is elevated",
      "significance": "Running out of inodes prevents new file creation even when free gigabytes remain.",
      "plain_english": "The main drive is running low on file slots, which track each file and folder. New files can fail to save even when free space remains, so clean up many small files soon.",
      "diagnostics": [
        "df -Pi /",
        "sudo find / -xdev -printf '%h\\n' 2>/dev/null | sort | uniq -c | sort -nr | head -n 15"
      ],
      "next_steps": [
        "Run `df -Pi /` to confirm inode usage.",
        "Use `knownstate investigate KNOWNSTATE_INODE_HIGH` to list folders with the most files, then remove old session or temporary files you do not need.",
        "Recheck with `df -Pi /` after cleanup; small files use many file slots even when free space remains."
      ]
    },
    "KNOWNSTATE_INODE_CRITICAL": {
      "category": "storage",
      "default_severity": "CRITICAL",
      "title": "Root filesystem inode table is nearly exhausted",
      "significance": "Services and package managers will fail to create temporary or lock files.",
      "plain_english": "The main drive has almost no file slots left. New files, updates, and services may fail soon, so free up many small files now.",
      "diagnostics": [
        "df -Pi /",
        "sudo find /var /tmp -xdev -printf '%h\\n' 2>/dev/null | sort | uniq -c | sort -nr | head -n 15"
      ],
      "next_steps": [
        "Run `df -Pi /` to confirm the full inode count and see which filesystem is affected.",
        "Find folders with many small files using `sudo du --inodes -x /var /tmp | sort -n | tail -n 15`.",
        "Delete unneeded session caches, mail spools, or temporary files, then recheck `df -Pi /`."
      ]
    },
    "KNOWNSTATE_MEMORY_OK": {
      "category": "resources",
      "default_severity": "PASS",
      "title": "Physical memory utilization is within normal limits",
      "significance": "Adequate RAM is available without active memory starvation.",
      "diagnostics": []
    },
    "KNOWNSTATE_MEMORY_HIGH": {
      "category": "resources",
      "default_severity": "WARN",
      "title": "Physical memory utilization is elevated",
      "significance": "Sustained high memory use increases swap activity and risks out-of-memory kills.",
      "plain_english": "The computer is using a lot of its working memory (RAM). If it feels slow, find and close memory-hungry programs before it starts using the disk as extra memory.",
      "diagnostics": [
        "free -h",
        "ps -eo pid,ppid,user,%mem,%cpu,comm --sort=-%mem | head -n 15"
      ],
      "next_steps": [
        "Check the top memory users with `ps -eo pid,user,%mem,rss,comm --sort=-rss | head -n 15`.",
        "Close unused apps, browser tabs, or virtual machines if the computer feels slow.",
        "If memory stays high, log out and back in or reboot, then watch for the same program growing again."
      ]
    },
    "KNOWNSTATE_MEMORY_CRITICAL": {
      "category": "resources",
      "default_severity": "CRITICAL",
      "title": "Physical memory is critically exhausted",
      "significance": "The kernel OOM killer may terminate running applications or background services.",
      "plain_english": "The computer is almost out of free working memory (RAM). It may freeze or force-close programs to recover, so close large apps and check for a runaway process now.",
      "diagnostics": [
        "free -h",
        "ps -eo pid,ppid,user,%mem,%cpu,comm --sort=-%mem | head -n 20",
        "journalctl -k -b --no-pager | grep -i -E 'oom|out of memory' | tail -n 20"
      ],
      "next_steps": [
        "Close large apps or browser tabs, then run `ps -eo pid,user,%mem,rss,comm --sort=-rss | head -n 15` to find the top memory user.",
        "Save work and restart the computer if memory does not recover after closing programs.",
        "If the problem returns, check `journalctl -k -b -p 3 | grep -iE 'oom|out of memory'` for the process the kernel killed."
      ]
    },
    "KNOWNSTATE_SWAP_OK": {
      "category": "resources",
      "default_severity": "PASS",
      "title": "Swap utilization is within normal limits",
      "significance": "Swap space is not under heavy pressure.",
      "diagnostics": []
    },
    "KNOWNSTATE_SWAP_HIGH": {
      "category": "resources",
      "default_severity": "WARN",
      "title": "Swap space utilization is high",
      "significance": "Heavy swap usage slows system responsiveness and signals past or ongoing RAM pressure.",
      "plain_english": "The computer is leaning heavily on disk space as extra memory (swap). This can make it feel slow and usually means physical RAM is under pressure.",
      "diagnostics": [
        "swapon --show",
        "vmstat 1 5",
        "ps -eo pid,user,%mem,rss,comm --sort=-rss | head -n 15"
      ],
      "next_steps": [
        "Run `swapon --show` and `free -h` to check swap use and free RAM.",
        "Close heavy apps or stop a runaway process; a reboot clears swap when it is safe to restart.",
        "If swap is always full, reduce memory demand or add RAM rather than increasing swap size alone."
      ]
    },
    "KNOWNSTATE_SERVICE_OK": {
      "category": "services",
      "default_severity": "PASS",
      "title": "All systemd units are healthy",
      "significance": "No systemd services or units are currently in a failed state.",
      "diagnostics": []
    },
    "KNOWNSTATE_SERVICE_FAILURE": {
      "category": "services",
      "default_severity": "WARN",
      "title": "One or more systemd units are in a failed state",
      "significance": "A background service or scheduled task crashed or failed to start cleanly.",
      "plain_english": "A background service or scheduled task (`{UNIT}`) failed to start or crashed. Check what it does; if it matters for your system, restart or repair it soon.",
      "diagnostics": [
        "systemctl --failed --no-pager",
        "systemctl --user --failed --no-pager",
        "systemctl {SCOPE_FLAG} status {UNIT} --no-pager -l",
        "journalctl {SCOPE_FLAG} -u {UNIT} -n 50 --no-pager"
      ],
      "remediation": {
        "level": 3,
        "command": "systemctl {SCOPE_FLAG} restart {UNIT}",
        "description": "Restart the failed unit after reviewing its logs",
        "requires_confirm": true,
        "dry_run": "systemctl {SCOPE_FLAG} status {UNIT} --no-pager -l",
        "verify": "systemctl {SCOPE_FLAG} is-active {UNIT}",
        "what_it_does": "Restarts the failed systemd unit after you review its status and logs.",
        "why_safe": "The command restarts only that unit, and resolve shows it for you to run manually."
      },
      "next_steps": [
        "Run `systemctl {SCOPE_FLAG} status {UNIT} --no-pager -l` and read the last few error lines.",
        "Review recent logs with `journalctl {SCOPE_FLAG} -u {UNIT} -n 50 --no-pager` to see why it failed.",
        "After fixing the cause, run `knownstate resolve KNOWNSTATE_SERVICE_FAILURE UNIT={UNIT}` to review the manual restart command (add `SCOPE_FLAG=--user` for user units).",
        "Check `systemctl {SCOPE_FLAG} is-active {UNIT}` after the restart; if it fails again, keep the log details for your next step."
      ]
    },
    "KNOWNSTATE_REBOOT_NOT_REQUIRED": {
      "category": "system",
      "default_severity": "PASS",
      "title": "No pending system reboot required",
      "significance": "The running kernel and core libraries match installed updates.",
      "diagnostics": []
    },
    "KNOWNSTATE_REBOOT_REQUIRED": {
      "category": "system",
      "default_severity": "NOTICE",
      "title": "System reboot required to apply updates",
      "significance": "Kernel or core system library updates remain pending until the next restart.",
      "plain_english": "A system update needs a restart to take effect. Save your work and restart when convenient; no emergency action is needed.",
      "diagnostics": [
        "cat /var/run/reboot-required.pkgs 2>/dev/null || ls -l /var/run/reboot-required",
        "uname -r"
      ],
      "next_steps": [
        "Save your work and restart when convenient; kernel and core library updates usually need a reboot.",
        "Check `cat /var/run/reboot-required.pkgs` if you want to know which packages requested it.",
        "After rebooting, run `knownstate health` to confirm the notice is gone; this is normal after updates, not an emergency."
      ]
    },
    "KNOWNSTATE_PACKAGE_DB_OK": {
      "category": "packages",
      "default_severity": "PASS",
      "title": "Debian/APT package database is consistent",
      "significance": "No half-configured, broken, or dependency-conflicted packages were found.",
      "diagnostics": []
    },
    "KNOWNSTATE_PACKAGE_DB_ISSUE": {
      "category": "packages",
      "default_severity": "WARN",
      "title": "Package database inconsistency or broken dependencies detected",
      "significance": "Future package installations or upgrades will fail until dpkg/APT state is repaired.",
      "plain_english": "The list of installed software is damaged or has broken dependencies. Installing or updating programs may fail until it is repaired, so fix it soon.",
      "diagnostics": [
        "dpkg --audit",
        "sudo apt-get check",
        "grep -E '^(Start-Date|Commandline|Error):' /var/log/apt/history.log | tail -n 20"
      ],
      "remediation": {
        "level": 3,
        "command": "dpkg --configure -a",
        "description": "Configure pending or half-installed packages",
        "requires_confirm": true,
        "dry_run": "dpkg --audit",
        "verify": "dpkg --audit",
        "what_it_does": "Configures packages left half-installed by an interrupted apt or dpkg operation.",
        "why_safe": "It finishes existing package setup only; resolve shows the audit first and prints the command for you to run manually."
      },
      "next_steps": [
        "Run `dpkg --audit` to list half-installed or broken packages.",
        "Check the APT history tail for the failed operation, then try `sudo dpkg --configure -a` in a terminal so you can read the prompts.",
        "If dependency errors remain, run `sudo apt-get -f install` and `sudo apt-get check`; avoid deleting package locks unless no package tool is running."
      ]
    },
    "KNOWNSTATE_PACKAGE_HELD": {
      "category": "packages",
      "default_severity": "INFO",
      "title": "One or more packages are held back from upgrades",
      "significance": "Held packages will not receive automatic bugfixes or security patches until unheld.",
      "plain_english": "Some installed packages are pinned to their current version. They will not get updates until they are released from hold; no urgent action is needed unless you need those fixes.",
      "diagnostics": [
        "apt-mark showhold"
      ],
      "next_steps": [
        "Run `apt-mark showhold` to see which packages are pinned.",
        "Keep holds for packages you intentionally pin; release a hold with `sudo apt-mark unhold <package>` only when you want updates again."
      ]
    },
    "KNOWNSTATE_JOURNAL_ERRORS_NONE": {
      "category": "logs",
      "default_severity": "PASS",
      "title": "No critical/error journal entries in current boot",
      "significance": "No priority-3 (err) or higher system log events were recorded since boot.",
      "diagnostics": []
    },
    "KNOWNSTATE_JOURNAL_ERRORS": {
      "category": "logs",
      "default_severity": "WARN",
      "title": "Uncategorized error-priority journal entries in current boot",
      "significance": "Error-priority messages not matched to mount, unit-start, kernel, or hardware categories remain. Distinct signatures below JOURNAL_WARN_DISTINCT_SIGNATURES are reported as NOTICE; at or above that threshold the finding is WARN.",
      "plain_english": "The system log has error messages that do not fit a known category. They may be harmless startup noise, but check them soon if your computer shows problems.",
      "diagnostics": [
        "journalctl -p 3 -b --no-pager -n 50",
        "journalctl -p 3 -b --no-pager -o short-monotonic | awk '{print $2}' | sort | uniq -c | sort -nr"
      ],
      "next_steps": [
        "Run `journalctl -p 3 -b --no-pager -n 50` and group the messages by service or driver.",
        "If the messages are harmless desktop or Bluetooth noise, add a matching pattern to `IGNORED_JOURNAL_REGEX` in `config/local.conf`.",
        "If a real service is failing, check its unit logs with `systemctl status` and `journalctl -u <unit>` before changing anything.",
        "Keep `JOURNAL_WARN_DISTINCT_SIGNATURES` in mind: a few startup lines are less urgent than many repeat errors."
      ]
    },
    "KNOWNSTATE_SECURITY_UID0_OK": {
      "category": "security",
      "default_severity": "PASS",
      "title": "Only root holds UID 0 privileges",
      "significance": "No unexpected superuser accounts exist in /etc/passwd.",
      "diagnostics": []
    },
    "KNOWNSTATE_SECURITY_UID0_EXTRA": {
      "category": "security",
      "default_severity": "CRITICAL",
      "title": "Unexpected UID 0 account configuration detected",
      "significance": "Any non-root account with UID 0 has unrestricted superuser access.",
      "plain_english": "An account other than root has full administrator (root) powers. If you did not create it on purpose, treat it as urgent and review it immediately.",
      "diagnostics": [
        "awk -F: '$3 == 0 { print $0 }' /etc/passwd",
        "sudo grep -E '^[^:]+:[^!*]' /etc/shadow"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Investigate the unexpected UID 0 account before changing anything: confirm intent, review login records and package ownership, then remove or re-privilege it deliberately.",
        "description": "Manual review of unexpected superuser accounts",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "awk -F: '$3 == 0 {print $1}' /etc/passwd",
        "what_it_does": "Guides a manual review of accounts with root user ID before any account change.",
        "why_safe": "It never edits accounts automatically so you can verify ownership, logins, and intent first."
      },
      "next_steps": [
        "Run `awk -F: '$3 == 0 {print $1}' /etc/passwd` and confirm whether every account listed should have root access.",
        "Check recent logins and file ownership for any unexpected account before changing its password or UID.",
        "Back up `/etc/passwd` and `/etc/shadow`, then remove or re-privilege only the account you have confirmed is unauthorized."
      ]
    },
    "KNOWNSTATE_FIREWALL_ACTIVE": {
      "category": "security",
      "default_severity": "PASS",
      "title": "UFW host firewall is enabled",
      "significance": "Host-level packet filtering is configured or active.",
      "diagnostics": []
    },
    "KNOWNSTATE_FIREWALL_INACTIVE": {
      "category": "security",
      "default_severity": "WARN",
      "title": "UFW host firewall is inactive or disabled",
      "significance": "Listening network services may be exposed without host firewall filtering.",
      "plain_english": "The built-in firewall (UFW) is turned off. Turn it on soon if this computer is on a network, so incoming connections are blocked unless you allow them.",
      "diagnostics": [
        "sudo ufw status verbose",
        "ss -lntup"
      ],
      "remediation": {
        "level": 3,
        "command": "ufw enable",
        "description": "Enable the UFW host firewall after reviewing its rules",
        "requires_confirm": true,
        "dry_run": "ufw status verbose",
        "verify": "ufw status | head -n 1",
        "what_it_does": "Enables the UFW host firewall using the rules already configured on the system.",
        "why_safe": "The preview shows current rules first, and resolve prints the enable command without changing firewall rules or running it for you."
      },
      "next_steps": [
        "Run `sudo ufw status verbose` to see current rules and confirm SSH or other needed ports are allowed before enabling it.",
        "If you use remote access, allow that port first, for example `sudo ufw allow OpenSSH`, so you do not lock yourself out.",
        "If the rules look right, enable UFW with `sudo ufw enable`, then check `sudo ufw status`."
      ]
    },
    "KNOWNSTATE_APPARMOR_ACTIVE": {
      "category": "security",
      "default_severity": "PASS",
      "title": "AppArmor mandatory access control is enabled",
      "significance": "Kernel-level application confinement profiles are active.",
      "diagnostics": []
    },
    "KNOWNSTATE_APPARMOR_DISABLED": {
      "category": "security",
      "default_severity": "WARN",
      "title": "AppArmor is disabled or has zero loaded profiles",
      "significance": "Applications run without AppArmor confinement policies.",
      "plain_english": "The AppArmor safety layer that limits what programs can access is off or has no rules loaded. Turn it back on soon to keep apps contained if one is compromised.",
      "diagnostics": [
        "sudo aa-status",
        "cat /sys/kernel/security/lsm"
      ],
      "remediation": {
        "level": 3,
        "command": "systemctl enable --now apparmor",
        "description": "Enable and start the AppArmor service",
        "requires_confirm": true,
        "dry_run": "aa-status",
        "verify": "cat /sys/module/apparmor/parameters/enabled",
        "what_it_does": "Enables and starts the AppArmor service so loaded security profiles apply.",
        "why_safe": "It only turns on the existing service; resolve shows aa-status first and prints the enable command for you to run manually."
      },
      "next_steps": [
        "Run `sudo aa-status` and `cat /sys/kernel/security/lsm` to check AppArmor status.",
        "Install AppArmor if it is missing with `sudo apt install apparmor apparmor-utils`, then reboot if the kernel module is not loaded.",
        "Enable and start AppArmor with `sudo systemctl enable --now apparmor`, then confirm `aa-status` shows loaded profiles."
      ]
    },
    "KNOWNSTATE_TMP_PERMS_OK": {
      "category": "security",
      "default_severity": "PASS",
      "title": "Temporary directory permissions match standard 1777 root ownership",
      "significance": "Sticky bit and root ownership prevent users from deleting each other's temporary files.",
      "diagnostics": []
    },
    "KNOWNSTATE_TMP_PERMS_WARN": {
      "category": "security",
      "default_severity": "WARN",
      "title": "Temporary directory permissions or ownership differ from 1777 root",
      "significance": "Improper /tmp or /var/tmp permissions create privilege escalation or denial-of-service risks.",
      "plain_english": "The shared temporary folder (`/tmp` or `/var/tmp`) has unusual permissions or ownership. Restore its standard setup (owned by root, with the sticky bit that stops users deleting each other's files) soon.",
      "diagnostics": [
        "stat -c '%a %U:%G %n' /tmp /var/tmp"
      ],
      "remediation": {
        "level": 3,
        "command": "chmod 1777 /tmp /var/tmp && chown root:root /tmp /var/tmp",
        "description": "Restore the standard 1777 root:root temporary directory permissions",
        "requires_confirm": true,
        "dry_run": "stat -c '%a %U:%G %n' /tmp /var/tmp",
        "verify": "stat -c '%a %U:%G %n' /tmp /var/tmp",
        "what_it_does": "Restores /tmp and /var/tmp to mode 1777 owned by root.",
        "why_safe": "Those are the standard shared temporary folder permissions; resolve previews current modes and prints the restore commands for you to run manually."
      },
      "next_steps": [
        "Inspect current modes with `stat -c '%a %U:%G %n' /tmp /var/tmp`.",
        "If the modes are wrong, restore them with `sudo chmod 1777 /tmp /var/tmp && sudo chown root:root /tmp /var/tmp`.",
        "If the permissions change again, check startup scripts or mount options that may reset them."
      ]
    },
    "KNOWNSTATE_LARGE_FILES_NONE": {
      "category": "storage",
      "default_severity": "PASS",
      "title": "No oversized files found above threshold",
      "significance": "No single home-directory file exceeds the configured large-file limit.",
      "diagnostics": []
    },
    "KNOWNSTATE_LARGE_FILES_FOUND": {
      "category": "storage",
      "default_severity": "NOTICE",
      "title": "Large files exceeding threshold detected in home directory",
      "significance": "Large archives, ISOs, or media files may be consuming significant disk space.",
      "plain_english": "Some large files were found in your home folder. Review them when you have time; deleting ones you do not need can free space.",
      "diagnostics": [
        "knownstate storage"
      ],
      "next_steps": [
        "Run `knownstate storage --full` or use the top files list to see the large files in your home folder.",
        "Move archives, ISO images, or videos you still need to another drive or cloud backup.",
        "Delete only files you have confirmed you no longer need; adjust `LARGE_FILE_SIZE` or `LARGE_FILE_EXCLUDE_PATHS` in `config/local.conf` if the threshold or skip list is wrong."
      ]
    },
    "KNOWNSTATE_OLD_DOWNLOADS_NONE": {
      "category": "storage",
      "default_severity": "PASS",
      "title": "No stale files found in Downloads",
      "significance": "Downloads directory has no files exceeding the configured age threshold.",
      "diagnostics": []
    },
    "KNOWNSTATE_OLD_DOWNLOADS_FOUND": {
      "category": "storage",
      "default_severity": "NOTICE",
      "title": "Old files detected in Downloads directory",
      "significance": "Stale installers and archives accumulate over time and consume home storage.",
      "plain_english": "Older files are sitting in Downloads. They are safe to keep, but removing installers and archives you no longer need frees space.",
      "diagnostics": [
        "find \"$HOME/Downloads\" -type f -mtime +180 -printf '%TY-%Tm-%Td %s %p\\n' | sort | head -n 30"
      ],
      "next_steps": [
        "List old downloads with `ls -lht ~/Downloads | tail -n 30` or use the command shown by `knownstate investigate KNOWNSTATE_OLD_DOWNLOADS_FOUND`.",
        "Delete installers and archives you no longer need after checking them.",
        "Change `OLD_DOWNLOAD_DAYS` in `config/local.conf` if you prefer to keep older downloads."
      ]
    },
    "KNOWNSTATE_DUPLICATE_NO_SCAN": {
      "category": "storage",
      "default_severity": "INFO",
      "title": "No prior duplicate file scan report exists",
      "significance": "Run 'knownstate duplicates' to inventory duplicate files in your home directory.",
      "plain_english": "Knownstate has not scanned for duplicate files yet. Run `knownstate duplicates` when you want to see files that take extra space; nothing is wrong.",
      "diagnostics": [
        "knownstate duplicates"
      ],
      "next_steps": [
        "Run `knownstate duplicates` when you want to find duplicate files and recoverable space.",
        "Review the saved CSV report before deleting any copies."
      ]
    },
    "KNOWNSTATE_DUPLICATE_NONE": {
      "category": "storage",
      "default_severity": "PASS",
      "title": "Latest duplicate scan found zero duplicate groups",
      "significance": "No redundant duplicate files were recorded in the most recent scan.",
      "diagnostics": []
    },
    "KNOWNSTATE_DUPLICATE_FILES": {
      "category": "storage",
      "default_severity": "NOTICE",
      "title": "Duplicate file groups recorded in latest scan",
      "significance": "Duplicate files are occupying recoverable space in your home directory.",
      "plain_english": "The latest scan found duplicate copies of files in your home folder. Review them when convenient; removing extra copies can free space.",
      "diagnostics": [
        "ls -lt \"${KNOWNSTATE_ROOT:-$HOME/Knownstate}/reports/duplicates_\"*.csv | head -n 5"
      ],
      "next_steps": [
        "Open the latest `reports/duplicates_*.csv` file and review the groups with the largest recoverable space.",
        "Check that copies are truly identical and decide which one location to keep before deleting anything.",
        "Use `knownstate duplicates --clean` only after previewing, and run `knownstate duplicates` again after cleanup to confirm the space dropped."
      ]
    },
    "KNOWNSTATE_APT_CACHE_OK": {
      "category": "maintenance",
      "default_severity": "PASS",
      "title": "APT package cache size is within threshold",
      "significance": "Downloaded .deb archives are not consuming excessive disk space.",
      "diagnostics": []
    },
    "KNOWNSTATE_APT_CACHE_LARGE": {
      "category": "maintenance",
      "default_severity": "NOTICE",
      "title": "APT package cache exceeds warning threshold",
      "significance": "Cached .deb installer files can be safely cleared to reclaim disk space.",
      "plain_english": "Downloaded package installer files are taking up space in the package cache. They are safe to clear when convenient, so no urgent action is needed.",
      "diagnostics": [
        "du -sh /var/cache/apt/archives"
      ],
      "remediation": {
        "level": 2,
        "command": "knownstate maintenance clean-cache",
        "description": "Clear downloaded APT package archives",
        "requires_confirm": true,
        "dry_run": "du -sh /var/cache/apt/archives",
        "verify": "du -sm /var/cache/apt/archives",
        "what_it_does": "Deletes downloaded .deb installer files from the APT package cache.",
        "why_safe": "The cache only holds copies of packages that can be downloaded again; installed programs and settings are not touched."
      },
      "next_steps": [
        "Run `du -sh /var/cache/apt/archives` to see how much the package cache uses.",
        "Use `knownstate resolve KNOWNSTATE_APT_CACHE_LARGE` to preview and clear downloaded `.deb` files; this only removes cached installers.",
        "Check with `du -sm /var/cache/apt/archives` after cleanup."
      ]
    },
    "KNOWNSTATE_AUTOREMOVE_NONE": {
      "category": "maintenance",
      "default_severity": "PASS",
      "title": "No orphaned packages eligible for autoremove",
      "significance": "All automatically installed dependencies are still required by installed packages.",
      "diagnostics": []
    },
    "KNOWNSTATE_AUTOREMOVE_CANDIDATES": {
      "category": "maintenance",
      "default_severity": "NOTICE",
      "title": "Unused dependency packages are eligible for removal",
      "significance": "Orphaned packages occupy disk space and receive unnecessary updates.",
      "plain_english": "Some installed packages are no longer needed by anything else. You can remove them when convenient to free space; this is optional.",
      "diagnostics": [
        "apt-get -s autoremove | grep '^Remv '"
      ],
      "remediation": {
        "level": 2,
        "command": "knownstate maintenance autoremove",
        "description": "Review and remove unused dependency packages",
        "requires_confirm": true,
        "dry_run": "apt-get -s autoremove",
        "verify": "apt-get -s autoremove | grep -c '^Remv '",
        "what_it_does": "Removes packages APT marks as no longer needed by installed software.",
        "why_safe": "You see the exact apt-get simulation list first, and nothing runs until you confirm."
      },
      "next_steps": [
        "Run `apt-get -s autoremove` to preview exactly which unused packages would be removed.",
        "Use `knownstate resolve KNOWNSTATE_AUTOREMOVE_CANDIDATES` to remove the listed packages after reviewing the preview.",
        "If you rely on one of them, install it explicitly with `sudo apt install <package>` or keep it with `sudo apt-mark manual <package>` before cleanup."
      ]
    },
    "KNOWNSTATE_UPDATES_NONE": {
      "category": "maintenance",
      "default_severity": "PASS",
      "title": "System packages are up to date",
      "significance": "No pending APT package upgrades are currently listed.",
      "diagnostics": []
    },
    "KNOWNSTATE_UPDATES_AVAILABLE": {
      "category": "maintenance",
      "default_severity": "INFO",
      "title": "Pending package updates are available",
      "significance": "Installing available updates applies bugfixes and security patches.",
      "plain_english": "Software updates are waiting to be installed. Install them when convenient for fixes and security patches; no urgent action is needed.",
      "diagnostics": [
        "apt list --upgradable"
      ],
      "remediation": {
        "level": 2,
        "command": "knownstate maintenance upgrade",
        "description": "Review and install available package upgrades",
        "requires_confirm": true,
        "dry_run": "apt list --upgradable",
        "verify": "apt list --upgradable",
        "what_it_does": "Runs the package upgrade step for available software updates after showing the upgradable list.",
        "why_safe": "It installs normal repository updates only, shows what is pending first, and asks for confirmation."
      },
      "next_steps": [
        "Run `apt list --upgradable` to review the pending updates.",
        "Apply them with `knownstate resolve KNOWNSTATE_UPDATES_AVAILABLE` or `sudo apt upgrade`, then reboot if the kernel or core libraries changed."
      ]
    },
    "KNOWNSTATE_JOURNAL_SIZE_OK": {
      "category": "maintenance",
      "default_severity": "PASS",
      "title": "Systemd journal disk usage is within limits",
      "significance": "Persistent journal logs are within the configured size threshold.",
      "diagnostics": []
    },
    "KNOWNSTATE_JOURNAL_SIZE_LARGE": {
      "category": "maintenance",
      "default_severity": "NOTICE",
      "title": "Systemd journal disk usage exceeds threshold",
      "significance": "Archived journal logs can be vacuumed to reclaim /var space.",
      "plain_english": "Saved system logs are taking up a lot of disk space. You can trim old logs when convenient; they are not needed for normal operation.",
      "diagnostics": [
        "journalctl --disk-usage"
      ],
      "remediation": {
        "level": 2,
        "command": "knownstate maintenance journal-clean",
        "description": "Vacuum archived journal files to configured limits",
        "requires_confirm": true,
        "dry_run": "journalctl --disk-usage",
        "verify": "journalctl --disk-usage",
        "what_it_does": "Removes archived systemd journal entries older than the configured age or above the size limit.",
        "why_safe": "Only old archived logs are vacuumed; active logs and current service records are kept."
      },
      "next_steps": [
        "Run `journalctl --disk-usage` to check current log size.",
        "Use `knownstate resolve KNOWNSTATE_JOURNAL_SIZE_LARGE` to preview and vacuum archived logs to the limits in `config/settings.conf`.",
        "To keep a larger window, raise `JOURNAL_RETENTION_DAYS` or `JOURNAL_MAX_SIZE` in `config/local.conf` instead of skipping cleanup."
      ]
    },
    "KNOWNSTATE_OLD_TMP_NONE": {
      "category": "maintenance",
      "default_severity": "PASS",
      "title": "No stale temporary files exceed age threshold",
      "significance": "/tmp and /var/tmp contain no files older than the configured retention window.",
      "diagnostics": []
    },
    "KNOWNSTATE_OLD_TMP_FILES": {
      "category": "maintenance",
      "default_severity": "NOTICE",
      "title": "Stale temporary files found in /tmp or /var/tmp",
      "significance": "Old temporary files can be reviewed and cleaned using systemd-tmpfiles.",
      "plain_english": "Temporary files have been left in `/tmp` or `/var/tmp` for a long time. They can be cleaned when convenient after checking nothing you need is using them.",
      "diagnostics": [
        "find /tmp /var/tmp -xdev -type f -mtime +7 2>/dev/null | head -n 30"
      ],
      "remediation": {
        "level": 2,
        "command": "knownstate maintenance temp-clean",
        "description": "Preview and apply systemd temporary-file cleanup rules",
        "requires_confirm": true,
        "dry_run": "systemd-tmpfiles --clean --dry-run",
        "verify": "find /tmp /var/tmp -xdev -type f -mtime +7 | wc -l",
        "what_it_does": "Applies the systemd-tmpfiles cleanup rules to old files in /tmp and /var/tmp after a dry-run.",
        "why_safe": "The preview lists candidate files first, only configured age rules are applied, and you confirm before cleanup."
      },
      "next_steps": [
        "Inspect old files with `find /tmp /var/tmp -xdev -type f -mtime +7 2>/dev/null | head -n 30` and check whether any app is still using them.",
        "Use `knownstate resolve KNOWNSTATE_OLD_TMP_FILES` to preview `systemd-tmpfiles --clean` before applying it.",
        "Keep files that belong to a running service; change `TMP_FILE_AGE_DAYS` in `config/local.conf` if the age limit is too short."
      ]
    },
    "KNOWNSTATE_EXPIRED_REPORTS_NONE": {
      "category": "maintenance",
      "default_severity": "PASS",
      "title": "All Knownstate reports are within age and per-type count retention",
      "significance": "No report files exceed REPORT_RETENTION_DAYS or their MAX_REPORTS_* cap.",
      "diagnostics": []
    },
    "KNOWNSTATE_EXPIRED_REPORTS": {
      "category": "maintenance",
      "default_severity": "NOTICE",
      "title": "Historical Knownstate reports exceed age or per-type count retention",
      "significance": "Reports can be pruned by age (REPORT_RETENTION_DAYS) or by their per-type MAX_REPORTS_* cap.",
      "plain_english": "Old Knownstate reports are above the cleanup limit. You can safely remove expired reports when convenient; no urgent action is needed.",
      "diagnostics": [
        "python3 \"${KNOWNSTATE_ROOT:-$HOME/Knownstate}/lib/report_retention.py\" count --reports-dir \"${KNOWNSTATE_REPORTS_DIR:-${KNOWNSTATE_ROOT:-$HOME/Knownstate}/reports}\" --all --days \"${REPORT_RETENTION_DAYS:-30}\" --settings \"${KNOWNSTATE_SETTINGS_FILE:-${KNOWNSTATE_ROOT:-$HOME/Knownstate}/config/settings.conf}\""
      ],
      "remediation": {
        "level": 1,
        "command": "knownstate maintenance clean-reports",
        "description": "Apply age and per-type count report retention",
        "requires_confirm": false,
        "dry_run": null,
        "verify": "python3 \"${KNOWNSTATE_ROOT:-$HOME/Knownstate}/lib/report_retention.py\" count --reports-dir \"${KNOWNSTATE_REPORTS_DIR:-${KNOWNSTATE_ROOT:-$HOME/Knownstate}/reports}\" --all --days \"${REPORT_RETENTION_DAYS:-30}\" --settings \"${KNOWNSTATE_SETTINGS_FILE:-${KNOWNSTATE_ROOT:-$HOME/Knownstate}/config/settings.conf}\"",
        "what_it_does": "Deletes Knownstate report files that exceed the configured age or per-type count limits.",
        "why_safe": "Only old Knownstate reports are selected; other files and newer reports stay untouched."
      },
      "next_steps": [
        "Run `knownstate maintenance clean-reports` or `knownstate resolve KNOWNSTATE_EXPIRED_REPORTS`; only old Knownstate reports beyond retention are removed.",
        "To keep more history, raise `REPORT_RETENTION_DAYS` or the matching `MAX_REPORTS_*` value in `config/local.conf`."
      ]
    },
    "KNOWNSTATE_CPU_LOAD_OK": {
      "category": "resources",
      "default_severity": "PASS",
      "title": "CPU load average is within normal core capacity",
      "significance": "System CPU load is balanced relative to available logical cores.",
      "diagnostics": []
    },
    "KNOWNSTATE_CPU_LOAD_HIGH": {
      "category": "resources",
      "default_severity": "WARN",
      "title": "System load average exceeds CPU core count",
      "significance": "Sustained load above core count indicates CPU contention or heavy I/O wait.",
      "plain_english": "The computer has more work waiting for the processor than it can handle right now. If this continues, find the busy program or slow disk; short spikes are usually harmless.",
      "diagnostics": [
        "uptime",
        "ps -eo pid,ppid,user,%cpu,%mem,state,comm --sort=-%cpu | head -n 15",
        "vmstat 1 5"
      ],
      "next_steps": [
        "Check `uptime` and `ps -eo pid,user,%cpu,comm --sort=-%cpu | head -n 15` to find the busy process.",
        "Wait a few minutes to see whether it is a short spike; use `vmstat 1 5` to check for high I/O wait.",
        "Close or stop the heavy program if load stays above the number of CPU cores, then check again."
      ]
    },
    "KNOWNSTATE_ZOMBIE_PROCESSES_NONE": {
      "category": "resources",
      "default_severity": "PASS",
      "title": "No defunct zombie processes detected",
      "significance": "Parent processes are reaping child processes properly.",
      "diagnostics": []
    },
    "KNOWNSTATE_ZOMBIE_PROCESSES_FOUND": {
      "category": "resources",
      "default_severity": "WARN",
      "title": "Defunct (zombie) processes detected",
      "significance": "A parent application is failing to reap terminated child processes.",
      "plain_english": "Some finished programs are stuck waiting for their parent program to collect them. This usually points to a buggy app; restarting that app or the computer clears them.",
      "diagnostics": [
        "ps -eo pid,ppid,user,state,comm | awk '$4 ~ /Z/ {print $0}'"
      ],
      "next_steps": [
        "Run `ps -eo pid,ppid,user,state,comm | awk '$4 ~ /Z/ {print $0}'` to list zombies and their parent process IDs.",
        "Identify the parent program with `ps -p <PPID> -o pid,comm`; restarting that parent usually clears its zombies.",
        "If the parent is stuck, log out and back in or reboot; if zombies return, report the bug to the parent app."
      ]
    },
    "KNOWNSTATE_MOUNTS_OK": {
      "category": "storage",
      "default_severity": "PASS",
      "title": "All configured filesystems are mounted read-write cleanly",
      "significance": "Active mounts match /etc/fstab and no block filesystem has dropped read-only.",
      "diagnostics": []
    },
    "KNOWNSTATE_RO_MOUNT_DETECTED": {
      "category": "storage",
      "default_severity": "CRITICAL",
      "title": "Block filesystem is mounted read-only",
      "significance": "The kernel often remounts a filesystem read-only after detecting disk or journal corruption.",
      "plain_english": "A disk partition was switched to read-only mode, usually because the system found errors on it. Do not write to it or run repairs on the mounted volume; back up and inspect it now.",
      "diagnostics": [
        "findmnt -lo source,target,fstype,options | grep -E '(^|,)ro(,|$)'",
        "dmesg -T | grep -i -E 'remount|ext4-fs|xfs|btrfs|i/o error' | tail -n 25"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Do not remount read-write or run fsck on a mounted filesystem. Capture the kernel and journal errors, back up what you can, then repair the filesystem from a rescue or unmounted environment.",
        "description": "Manual filesystem repair and remount",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "journalctl -k -b -p err --no-pager",
        "what_it_does": "Explains how to capture errors and repair a read-only filesystem from rescue mode.",
        "why_safe": "No repair runs on a mounted volume, so the filesystem cannot be damaged further by an automatic fsck."
      },
      "next_steps": [
        "Capture the kernel errors with `journalctl -k -b -p err --no-pager | tail -n 40` and note the affected mount point.",
        "Copy important files from the read-only filesystem to another drive or backup location if you can.",
        "Do not remount read-write or run `fsck` while it is mounted; reboot to rescue mode and repair the filesystem from there."
      ]
    },
    "KNOWNSTATE_FSTAB_MISSING_MOUNT": {
      "category": "storage",
      "default_severity": "WARN",
      "title": "One or more /etc/fstab entries are not currently mounted",
      "significance": "A configured partition or volume failed to mount at boot or was unmounted.",
      "plain_english": "A partition listed to mount at startup is not mounted right now. Files on it are unavailable, so check whether the drive is connected and mounted soon.",
      "diagnostics": [
        "cat /etc/fstab",
        "findmnt --verify"
      ],
      "remediation": {
        "level": 3,
        "command": "mount -a",
        "description": "Mount entries configured in /etc/fstab after verifying them",
        "requires_confirm": true,
        "dry_run": "findmnt --verify",
        "verify": "findmnt --verify",
        "what_it_does": "Mounts all entries listed in /etc/fstab that are not currently mounted.",
        "why_safe": "The preview verifies fstab first, and the command only mounts configured entries without editing fstab; resolve prints it for you to run manually."
      },
      "next_steps": [
        "Run `findmnt --verify` and read `/etc/fstab` to find the missing entry and check its device path.",
        "Make sure the drive or network share is connected and available, then mount only the affected entry.",
        "Mount configured entries with `sudo mount -a` once the fstab entry is fixed, then verify with `findmnt --verify`."
      ]
    },
    "KNOWNSTATE_BOOT_TIME_OK": {
      "category": "boot",
      "default_severity": "PASS",
      "title": "System boot duration is within expected threshold",
      "significance": "Kernel and userspace initialization completed promptly.",
      "diagnostics": []
    },
    "KNOWNSTATE_BOOT_TIME_SLOW": {
      "category": "boot",
      "default_severity": "NOTICE",
      "title": "Total system boot duration exceeded threshold",
      "significance": "One or more systemd services or device waits delayed startup.",
      "plain_english": "Startup took longer than expected. Some background service or device delayed boot; check the slow list when convenient, since it is not an emergency.",
      "diagnostics": [
        "systemd-analyze",
        "systemd-analyze blame | head -n 15",
        "systemd-analyze critical-chain"
      ],
      "next_steps": [
        "Run `systemd-analyze blame | head -n 15` and `systemd-analyze critical-chain` to see which service or device delays startup.",
        "Check the logs of the top slow service and disable or fix anything you do not need.",
        "Increase `BOOT_WARN_SECONDS` in `config/local.conf` only if your normal boot time is longer than the default."
      ]
    },
    "KNOWNSTATE_KERNEL_HEALTH_OK": {
      "category": "boot",
      "default_severity": "PASS",
      "title": "No kernel oops, panic, or OOM events detected in current boot",
      "significance": "Kernel ring buffer shows no critical fault signatures since boot.",
      "diagnostics": []
    },
    "KNOWNSTATE_KERNEL_ERRORS": {
      "category": "boot",
      "default_severity": "WARN",
      "title": "Unclassified kernel fault signatures found in boot log",
      "significance": "The kernel logged oops, panic, segfault, or call-trace events that do not match the memory, storage, or hardware categories.",
      "plain_english": "The kernel (the core of the operating system) logged crash-like errors during startup. They may be harmless or a driver bug, but check them soon if the computer is unstable.",
      "diagnostics": [
        "journalctl -k -b -p err --no-pager -n 40",
        "journalctl -k -b --no-pager | grep -i -E 'bug:|call trace|kernel panic|general protection|segfault' | tail -n 30"
      ],
      "next_steps": [
        "Run `journalctl -k -b -p err --no-pager -n 40` and note the device, driver, or trace name.",
        "If the errors started after a kernel, driver, or firmware update, gather the version and check the matching package changelog.",
        "Back up important data and re-test after a reboot; seek help with the exact trace before changing kernel settings."
      ]
    },
    "KNOWNSTATE_KERNEL_MEMORY_PRESSURE": {
      "category": "boot",
      "default_severity": "WARN",
      "title": "Kernel reported OOM or memory-pressure events",
      "significance": "The kernel killed processes or hit memory pressure during this boot, which can destabilize services and indicate a workload or leak problem.",
      "plain_english": "The system ran so low on memory that the kernel had to force-close programs. Close large apps and check for a memory leak if it happens again.",
      "diagnostics": [
        "journalctl -k -b -p 3 | grep -iE 'oom-kill|out of memory|oom_reaper|killed process'",
        "ps -eo pid,user,rss,%mem,comm --sort=-rss | head -n 15"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Identify the processes consuming memory and address the workload, unit limits, or leak instead of dropping caches or auto-killing processes. A controlled reboot is safer than blind reclamation.",
        "description": "Manual memory-pressure investigation",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "journalctl -k -b -p 3 | grep -ciE 'oom-kill|out of memory|killed process'",
        "what_it_does": "Explains how to find the process that caused OOM pressure and address its memory use.",
        "why_safe": "It never kills processes or drops caches automatically; you choose a safe workload or reboot."
      },
      "next_steps": [
        "Read the OOM lines with `journalctl -k -b -p 3 | grep -iE 'oom|out of memory|killed process'` to see which process was killed.",
        "Close large apps or reduce the workload, then check `ps -eo pid,user,rss,%mem,comm --sort=-rss | head -n 15`.",
        "If the same service is killed again, fix its memory use or set a safe resource limit; a controlled reboot is safer than dropping caches blindly."
      ]
    },
    "KNOWNSTATE_KERNEL_STORAGE_ERRORS": {
      "category": "boot",
      "default_severity": "WARN",
      "title": "Kernel reported storage I/O or filesystem errors",
      "significance": "Disk, NVMe, ATA, or filesystem errors can indicate failing hardware or corruption and may cause read-only remounts or data loss.",
      "plain_english": "The kernel reported disk or filesystem errors during this startup. This can mean a failing drive or damaged filesystem, so back up important data and check it soon.",
      "diagnostics": [
        "journalctl -k -b -p 3 | grep -iE 'i/o error|ext4-fs error|xfs|blk_update_request|medium error'",
        "findmnt -lo source,target,fstype,options"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Do not run fsck on a mounted filesystem. Back up accessible data, check SMART/NVMe health and cabling, then repair the filesystem from a rescue or unmounted environment.",
        "description": "Manual storage and filesystem diagnosis",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "journalctl -k -b -p 3 | grep -ciE 'i/o error|ext4-fs error|blk_update_request|medium error'",
        "what_it_does": "Explains how to back up data and diagnose disk or filesystem errors from rescue mode.",
        "why_safe": "No fsck or repair runs on a mounted filesystem, so your data is not put at extra risk."
      },
      "next_steps": [
        "Copy important data off the affected disk now and run `sudo smartctl -H` or `nvme smart-log` if available.",
        "Check drive cables and connections, then review `journalctl -k -b -p 3 | grep -iE 'i/o error|ext4-fs error|medium error'`.",
        "Do not run `fsck` on a mounted filesystem; repair it from rescue mode after the backup is safe."
      ]
    },
    "KNOWNSTATE_KERNEL_HARDWARE_ERRORS": {
      "category": "boot",
      "default_severity": "WARN",
      "title": "Kernel reported hardware, firmware, or driver errors",
      "significance": "Machine-check events, ACPI/firmware failures, thermal throttling, or GPU/DRM errors point at hardware or driver-level faults.",
      "plain_english": "The kernel reported hardware, firmware, or driver problems during startup. Check system logs and hardware health soon if the issue repeats.",
      "diagnostics": [
        "journalctl -k -b -p 3 | grep -iE 'hardware error|mce:|machine check|acpi.*error|failed to load firmware|drm.*error'",
        "lspci -nnk | head -n 40"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Capture the kernel messages and correlate them with recent kernel, firmware, or driver changes. Check cooling and connections before replacing hardware; do not mask the errors with log filters.",
        "description": "Manual hardware, firmware, and driver review",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "journalctl -k -b -p 3 | grep -ciE 'hardware error|mce:|machine check|acpi.*error|failed to load firmware'",
        "what_it_does": "Explains how to collect hardware, firmware, and driver errors and compare recent changes.",
        "why_safe": "It changes no drivers or firmware and does not hide errors; you inspect evidence before acting."
      },
      "next_steps": [
        "Capture the exact messages with `journalctl -k -b -p 3 | grep -iE 'hardware error|mce:|machine check|acpi|firmware|drm'`.",
        "Check cooling, power connections, and whether the issue started after a kernel, BIOS/UEFI, or GPU driver update.",
        "If messages repeat, test with a live USB or older kernel before replacing hardware, and do not hide the errors with log filters."
      ]
    },
    "KNOWNSTATE_BOOT_MOUNT_ERRORS": {
      "category": "boot",
      "default_severity": "WARN",
      "title": "Boot-time mount or filesystem-check failures",
      "significance": "A configured filesystem failed to mount or fsck reported problems during boot, which can leave services running without required storage.",
      "plain_english": "Startup failed to mount a filesystem or found errors while checking one. Files or services may be missing, so check your drives and mount settings soon.",
      "diagnostics": [
        "journalctl -b -p 3 | grep -iE 'mount|fstab|fsck|emergency mode'",
        "systemctl --failed --type=mount",
        "findmnt --verify"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Inspect /etc/fstab and the failed unit before changing anything. Do not force-mount or repair a filesystem that may be damaged; correct the fstab entry or repair it from an unmounted environment.",
        "description": "Manual boot mount investigation",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "systemctl --failed --type=mount --no-legend --plain | wc -l",
        "what_it_does": "Explains how to inspect failed boot mounts and fstab entries before repairing anything.",
        "why_safe": "It never force-mounts or repairs storage automatically, so a damaged filesystem is not touched."
      },
      "next_steps": [
        "Run `systemctl --failed --type=mount` and read the current boot errors with `journalctl -b -p 3 | grep -iE 'mount|fstab|fsck'`.",
        "Compare the failed mount with `/etc/fstab` and check that the device is connected and named correctly.",
        "Do not force-mount or repair a damaged filesystem while it is mounted; fix the fstab entry or use rescue mode if needed."
      ]
    },
    "KNOWNSTATE_BOOT_UNIT_FAILURES": {
      "category": "boot",
      "default_severity": "WARN",
      "title": "Systemd units failed to start during boot",
      "significance": "Startup failures that are not currently in the failed-unit list are usually transient, but repeated failures indicate a service dependency or configuration problem.",
      "plain_english": "A background service failed during startup, though it is not marked failed now. If this happens often, check that service's logs soon.",
      "diagnostics": [
        "journalctl -b -p 3 | grep -iE 'failed to start|dependency failed|start request repeated'",
        "systemctl --failed"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Inspect the unit logs and dependencies before restarting it. Do not put a crash-looping unit into an automatic restart loop; fix the underlying configuration or dependency first.",
        "description": "Manual systemd startup failure review",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "systemctl --failed --no-legend --plain | wc -l",
        "what_it_does": "Explains how to review startup unit logs and dependencies before restarting a failed unit.",
        "why_safe": "It does not create restart loops or change unit files, so a crash-looping service is not retried blindly."
      },
      "next_steps": [
        "Run `journalctl -b -p 3 | grep -iE 'failed to start|dependency failed'` and list any unit that failed during boot.",
        "Check whether it is a known transient unit such as `apport-autoreport.service`; if so, no action is needed unless it repeats every boot.",
        "For a real failure, inspect the unit with `systemctl status <unit>` and `journalctl -u <unit> -b`, then fix or restart it.",
        "If a harmless unit keeps appearing, add its exact name to `IGNORED_BOOT_UNITS` in `config/local.conf` instead of ignoring all boot errors."
      ]
    },
    "KNOWNSTATE_JOURNAL_RECURRING_ERRORS": {
      "category": "logs",
      "default_severity": "NOTICE",
      "title": "Error signatures recur across boots",
      "significance": "The same error messages appear in the current and previous boot, indicating a persistent problem rather than a one-off startup race.",
      "plain_english": "The same error message appears in both the current and previous startup. It is a persistent annoyance rather than a one-off glitch; check it when convenient.",
      "diagnostics": [
        "journalctl -b -1 -p 3 --no-pager -o cat | sort | uniq -c | sort -nr | head -n 20",
        "journalctl -b -p 3 --no-pager -o cat | sort | uniq -c | sort -nr | head -n 20"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Identify the owning service or driver for the recurring signatures and fix the source. Do not suppress the messages or mask them with journal filters.",
        "description": "Manual recurring-error investigation",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "journalctl -b -1 -p 3 --no-pager -o cat | wc -l",
        "what_it_does": "Explains how to find the service or driver behind repeated boot errors and fix the source.",
        "why_safe": "It does not hide messages with filters, so real problems stay visible while you investigate."
      },
      "next_steps": [
        "List repeated signatures from the last two boots with `journalctl -b -1 -p 3 --no-pager -o cat | sort | uniq -c | sort -nr | head -n 20`.",
        "Find the owning service or driver, then read its logs and configuration; fix the source instead of hiding the messages.",
        "If the repeated lines are harmless desktop noise, add a precise pattern to `IGNORED_JOURNAL_REGEX` in `config/local.conf` after confirming the source."
      ]
    },
    "KNOWNSTATE_CRASH_DUMPS_NONE": {
      "category": "boot",
      "default_severity": "PASS",
      "title": "No crash reports found in /var/crash",
      "significance": "No unreviewed application or kernel crash dumps are stored in /var/crash.",
      "diagnostics": []
    },
    "KNOWNSTATE_CRASH_DUMPS_FOUND": {
      "category": "boot",
      "default_severity": "NOTICE",
      "title": "Crash report files detected in /var/crash",
      "significance": "A program or service crashed previously and left crash artifacts in /var/crash.",
      "plain_english": "A program crashed earlier and left a crash report in `/var/crash`. You can inspect or remove old reports when convenient; it does not always mean a serious problem.",
      "diagnostics": [
        "ls -lh /var/crash"
      ],
      "next_steps": [
        "List old crash files with `ls -lh /var/crash` and check their dates and program names.",
        "If a crash happened just after an update or during a one-off app error, it may be harmless; read the report if you need details.",
        "Remove old reports only after you no longer need them, for example `sudo rm /var/crash/<file>`; use `ubuntu-bug` to report a repeatable crash."
      ]
    },
    "KNOWNSTATE_NET_GATEWAY_OK": {
      "category": "network",
      "default_severity": "PASS",
      "title": "Default network gateway is configured and reachable",
      "significance": "A valid IPv4/IPv6 default route exists on an active network interface.",
      "diagnostics": []
    },
    "KNOWNSTATE_NET_GATEWAY_MISSING": {
      "category": "network",
      "default_severity": "WARN",
      "title": "No default network gateway route configured",
      "significance": "Without a default route, outbound network traffic beyond the local subnet will fail.",
      "plain_english": "This computer has no default route to reach the internet. Check your network cable, Wi-Fi connection, and router soon if you need online access.",
      "diagnostics": [
        "ip -brief addr",
        "ip route show",
        "nmcli general status 2>/dev/null || networkctl status 2>/dev/null"
      ],
      "next_steps": [
        "Run `ip route show` and `ip -brief addr` to check whether an interface has an address and a default route.",
        "Reconnect the Ethernet cable or Wi-Fi network, or restart NetworkManager with `sudo systemctl restart NetworkManager` if needed.",
        "Check the router or DHCP server if no default route appears, then test with `ip route get 1.1.1.1`."
      ]
    },
    "KNOWNSTATE_NET_DNS_OK": {
      "category": "network",
      "default_severity": "PASS",
      "title": "System DNS resolver configuration is present and responsive",
      "significance": "Hostname resolution is active via configured DNS servers.",
      "diagnostics": []
    },
    "KNOWNSTATE_NET_DNS_FAILED": {
      "category": "network",
      "default_severity": "WARN",
      "title": "DNS resolver configuration missing or hostname lookup failed",
      "significance": "Applications cannot translate domain names into IP addresses.",
      "plain_english": "The computer cannot turn website names into network addresses because DNS settings are missing or broken. Check your network settings or router soon; internet connections may fail even if the link is up.",
      "diagnostics": [
        "resolvectl status 2>/dev/null || cat /etc/resolv.conf",
        "getent hosts ubuntu.com"
      ],
      "next_steps": [
        "Run `resolvectl status` or read `/etc/resolv.conf` to check which DNS servers are configured.",
        "Test the link with `getent hosts ubuntu.com` and check your Wi-Fi or Ethernet connection to the router.",
        "Set working DNS servers in NetworkManager or a VPN connection, then reconnect and test the lookup again."
      ]
    },
    "KNOWNSTATE_NET_IFACE_ERRORS_NONE": {
      "category": "network",
      "default_severity": "PASS",
      "title": "Network interfaces show zero TX/RX error counters",
      "significance": "Physical and virtual network links are operating without packet errors.",
      "diagnostics": []
    },
    "KNOWNSTATE_NET_IFACE_ERRORS": {
      "category": "network",
      "default_severity": "WARN",
      "title": "Network interface packet errors detected",
      "significance": "Elevated RX/TX errors indicate cabling, driver, or wireless signal issues.",
      "plain_english": "The network card is reporting errors sending or receiving data. Check cables, Wi-Fi signal, and drivers soon if the connection is unreliable.",
      "diagnostics": [
        "ip -s link"
      ],
      "next_steps": [
        "Run `ip -s link` and note which interface shows growing RX or TX errors or drops.",
        "For wired links, reseat the cable and try another port or cable; for Wi-Fi, move closer to the access point.",
        "If errors continue, update or roll back the network driver and compare the result after a reboot."
      ]
    },
    "KNOWNSTATE_TREND_STABLE": {
      "category": "trends",
      "default_severity": "PASS",
      "title": "System metrics are stable compared to previous baseline",
      "significance": "No abnormal jumps in disk usage, memory pressure, journal size, or service failures occurred since the last snapshot.",
      "diagnostics": []
    },
    "KNOWNSTATE_TREND_DISK_SPIKE": {
      "category": "trends",
      "default_severity": "WARN",
      "title": "Root filesystem usage increased sharply since last baseline",
      "significance": "Rapid disk consumption can exhaust free space even before static capacity thresholds are crossed.",
      "plain_english": "The main drive filled up quickly compared with the last snapshot. Find what recently grew before free space runs out.",
      "diagnostics": [
        "sudo du -xhd 1 / 2>/dev/null | sort -h | tail -n 15",
        "du -xhd 1 \"$HOME\" 2>/dev/null | sort -h | tail -n 15",
        "knownstate overview diff"
      ],
      "next_steps": [
        "Run `sudo du -xhd 1 / | sort -h | tail -n 15` and `du -xhd 1 \"$HOME\" | sort -h | tail -n 15` to find what grew.",
        "Check recent downloads, logs, backups, virtual machines, or package caches that changed since the last snapshot.",
        "Move or delete confirmed-unneeded files, then run `knownstate overview diff` to confirm growth has slowed."
      ]
    },
    "KNOWNSTATE_TREND_JOURNAL_SPIKE": {
      "category": "trends",
      "default_severity": "NOTICE",
      "title": "Systemd journal size grew significantly since last baseline",
      "significance": "Rapid journal growth indicates a noisy or repeatedly failing service writing high log volume.",
      "plain_english": "The system log grew much larger since the last snapshot. A noisy or failing service may be writing many messages; check when convenient.",
      "diagnostics": [
        "journalctl --disk-usage",
        "journalctl -b -p err --no-pager -n 30"
      ],
      "next_steps": [
        "Run `journalctl --disk-usage` to confirm current log size and compare it with the last snapshot.",
        "Run `journalctl -b -p err --no-pager -n 30` and look for repeated messages or service names.",
        "Fix or restart the noisy service, or clean archived logs with `knownstate maintenance journal-clean` if disk space is tight."
      ]
    },
    "KNOWNSTATE_TREND_NEW_FAILURES": {
      "category": "trends",
      "default_severity": "WARN",
      "title": "New failed systemd unit(s) appeared since last baseline",
      "significance": "A service that was healthy in the previous baseline has entered a failed state.",
      "plain_english": "A background service that was healthy before is now failed. Check its logs and restart or repair it soon.",
      "diagnostics": [
        "systemctl --failed --no-pager",
        "systemctl --user --failed --no-pager"
      ],
      "next_steps": [
        "Run `systemctl --failed --no-pager` and `systemctl --user --failed --no-pager` to list the newly failed units.",
        "Read each unit's recent logs with `journalctl -u <unit> -n 50 --no-pager` to find the cause.",
        "Fix the cause, then restart the unit and confirm it stays active; ignore known transient units only after checking their logs."
      ]
    },
    "KNOWNSTATE_DRIFT_NONE": {
      "category": "changes",
      "default_severity": "PASS",
      "title": "No software or persistence drift detected since last snapshot",
      "significance": "Installed packages, enabled services/timers, and cron entries match the previous software baseline.",
      "diagnostics": []
    },
    "KNOWNSTATE_DRIFT_DETECTED": {
      "category": "changes",
      "default_severity": "NOTICE",
      "title": "Software or persistence configuration changes detected since last snapshot",
      "significance": "Reviewing recently added/upgraded packages or newly enabled services helps trace unexpected behavior.",
      "plain_english": "Installed software, startup services, or scheduled jobs changed since the last snapshot. Review the list when convenient to confirm the changes were intentional.",
      "diagnostics": [
        "knownstate changes",
        "grep -E '^(Start-Date|Commandline|Install|Upgrade|Remove):' /var/log/apt/history.log | tail -n 25",
        "systemctl list-unit-files --state=enabled --no-pager"
      ],
      "next_steps": [
        "Run `knownstate changes` to review added or upgraded packages, services, autostart entries, and user timers.",
        "Check whether each change matches an update or installation you made; investigate anything you do not recognize.",
        "If everything is expected, the next snapshot records the new state; if not, undo the change or review the related logs."
      ]
    },
    "KNOWNSTATE_DIAG_INVENTORY_OK": {
      "category": "system",
      "default_severity": "PASS",
      "title": "System hardware and OS inventory collected",
      "significance": "A complete read-only hardware and operating-system inventory is available for review.",
      "diagnostics": []
    },
    "KNOWNSTATE_FIRMWARE_UEFI": {
      "category": "boot",
      "default_severity": "INFO",
      "title": "System booted using UEFI firmware",
      "significance": "Firmware boot mode affects boot entries, secure boot, and firmware update tooling.",
      "plain_english": "This computer started in modern UEFI mode. This is normal information; no action is needed.",
      "diagnostics": [
        "find /sys/firmware/efi -maxdepth 1",
        "findmnt /sys/firmware/efi"
      ]
    },
    "KNOWNSTATE_FIRMWARE_BIOS": {
      "category": "boot",
      "default_severity": "INFO",
      "title": "System appears to boot using legacy BIOS firmware",
      "significance": "Legacy BIOS boot changes boot-entry management and may lack secure boot or EFI runtime features.",
      "plain_english": "This computer started in older legacy BIOS mode. This is mostly informational, though UEFI is needed for some modern security features.",
      "diagnostics": [
        "ls -la /sys/firmware",
        "dmesg | grep -iE 'BIOS|UEFI|EFI'"
      ],
      "next_steps": [
        "Run `ls -la /sys/firmware` and `dmesg | grep -iE 'BIOS|UEFI|EFI'` if you need to confirm the boot mode.",
        "No action is needed for most users; use UEFI mode only if your hardware supports it and you need Secure Boot or modern firmware features."
      ]
    },
    "KNOWNSTATE_DIAG_VIRTUALIZED": {
      "category": "system",
      "default_severity": "INFO",
      "title": "System is running in a virtualized or container environment",
      "significance": "Virtualized hosts have different hardware visibility, kernel modules, and performance baselines than bare metal.",
      "plain_english": "This system is running inside a virtual machine or container. Hardware readings can differ from a physical computer; no action is needed.",
      "diagnostics": [
        "systemd-detect-virt",
        "grep -E 'docker|lxc|kubepods' /proc/1/cgroup"
      ]
    },
    "KNOWNSTATE_NET_EXPOSED_PORT": {
      "category": "network",
      "default_severity": "WARN",
      "title": "Unexpected externally bound TCP/UDP listener",
      "significance": "A service is reachable from the network instead of localhost only. Exposure is only acceptable when intentional, firewalled, and authenticated.",
      "plain_english": "A program is accepting network connections from other machines, not just this computer. Keep it only if you intended to share it, and make sure the firewall protects it soon.",
      "diagnostics": [
        "ss -tulnp",
        "ss -tulnp | grep -vE '127\\.|\\[::1\\]|::1'",
        "ss -tuln"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Identify the owning service and bind it to loopback (127.0.0.1 / [::1]), or add the port to ALLOWED_EXTERNAL_PORTS in config/settings.conf (prefer config/local.conf for host-specific allowlists) if the exposure is intentional. Never expose a service without a firewall and authentication.",
        "description": "Manual listener exposure review",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "ss -tulnp",
        "what_it_does": "Explains how to identify an exposed service and bind it to localhost or allowlist it.",
        "why_safe": "It makes no firewall or service changes automatically, so you review the listener and access needs first."
      },
      "next_steps": [
        "Run `sudo ss -tulnp` and match the listening port to its process and service.",
        "Bind the service to `127.0.0.1` or `[::1]` if it only needs local access, then reload or restart it.",
        "If other machines must connect, allow the port or enable UFW protection, and add it to `ALLOWED_EXTERNAL_PORTS` in `config/local.conf`.",
        "Recheck with `knownstate network`; never expose a service without a firewall and authentication."
      ]
    },
    "KNOWNSTATE_NET_NO_EXPOSED_PORTS": {
      "category": "network",
      "default_severity": "PASS",
      "title": "No unexpected externally bound TCP/UDP listeners",
      "significance": "All listening TCP/UDP sockets are bound to localhost or explicitly allowlisted.",
      "diagnostics": [
        "ss -tulnp",
        "ss -tuln"
      ]
    },
    "KNOWNSTATE_SECURITY_UPDATES_PENDING": {
      "category": "security",
      "default_severity": "WARN",
      "title": "Security-pocket package updates are pending",
      "significance": "Pending security updates leave known vulnerabilities unpatched on the host.",
      "plain_english": "Security updates are available but not installed yet. Install them soon to close known security holes.",
      "diagnostics": [
        "apt-get -s upgrade | grep '^Inst ' | grep -i security",
        "apt list --upgradable 2>/dev/null | grep -i security",
        "knownstate packages"
      ],
      "remediation": {
        "level": 2,
        "command": "knownstate maintenance upgrade",
        "description": "Install available security and package upgrades",
        "requires_confirm": true,
        "dry_run": "apt-get -s upgrade | grep -i security",
        "verify": "apt-get -s upgrade | grep -ci security",
        "what_it_does": "Applies available package upgrades, including pending security updates, after showing the simulation.",
        "why_safe": "Only repository upgrades are installed; you see the preview first and confirm before anything runs."
      },
      "next_steps": [
        "Run `apt list --upgradable 2>/dev/null | grep -i security` to see the pending security updates.",
        "Back up important data and apply them with `knownstate resolve KNOWNSTATE_SECURITY_UPDATES_PENDING` or `sudo apt upgrade`.",
        "Reboot if the kernel or core libraries were updated, then recheck `knownstate security`."
      ]
    },
    "KNOWNSTATE_SECURITY_UPDATES_NONE": {
      "category": "security",
      "default_severity": "PASS",
      "title": "No pending security package updates",
      "significance": "No packages from security pockets are awaiting installation.",
      "diagnostics": [
        "apt-get -s upgrade | grep '^Inst '"
      ]
    },
    "KNOWNSTATE_SECURITY_GROUPS_BASELINE": {
      "category": "security",
      "default_severity": "PASS",
      "title": "Privileged-group baseline recorded",
      "significance": "The first run recorded sudo/admin membership so later changes can be detected without a false alarm.",
      "diagnostics": [
        "getent group sudo",
        "getent group admin",
        "cat snapshots/security_baseline.json"
      ]
    },
    "KNOWNSTATE_SECURITY_GROUPS_OK": {
      "category": "security",
      "default_severity": "PASS",
      "title": "Privileged group membership matches baseline",
      "significance": "sudo/admin membership has not changed since the recorded baseline.",
      "diagnostics": [
        "getent group sudo",
        "getent group admin"
      ]
    },
    "KNOWNSTATE_SECURITY_GROUP_DRIFT": {
      "category": "security",
      "default_severity": "WARN",
      "title": "Privileged group membership changed since baseline",
      "significance": "A user was added to or removed from sudo/admin after the baseline, which changes who can gain root privileges.",
      "plain_english": "The list of administrator users changed since the first check. Confirm that you or someone you trust made the change; otherwise review it soon.",
      "diagnostics": [
        "getent group sudo",
        "getent group admin",
        "cat snapshots/security_baseline.json"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Confirm the membership change was intentional. Remove an unauthorized member with gpasswd -d USER GROUP after verifying their access. If the change is legitimate, delete snapshots/security_baseline.json to re-baseline on the next run.",
        "description": "Manual privileged-group review",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "python3 \"${KNOWNSTATE_ROOT:-$HOME/Knownstate}/lib/drift_engine.py\" security-drift",
        "what_it_does": "Explains how to compare privileged group members with the baseline and remove unauthorized access.",
        "why_safe": "It changes no group membership automatically; you confirm whether the change was intentional."
      },
      "next_steps": [
        "Compare current members with the baseline using `getent group sudo` and `cat snapshots/security_baseline.json`.",
        "If you made the change, remove `snapshots/security_baseline.json` so the next run records a fresh baseline.",
        "If the change was not authorized, remove the account from the group with `sudo gpasswd -d <user> <group>` and review its login history."
      ]
    },
    "KNOWNSTATE_SECURITY_CONFIG_BASELINE": {
      "category": "security",
      "default_severity": "PASS",
      "title": "Critical configuration checksum baseline recorded",
      "significance": "The first run recorded SHA-256 checksums of readable critical config files so later changes can be detected without a false alarm.",
      "diagnostics": [
        "cat snapshots/security_baseline.json",
        "sha256sum /etc/fstab /etc/ufw/ufw.conf /etc/ssh/sshd_config"
      ]
    },
    "KNOWNSTATE_SECURITY_CONFIG_OK": {
      "category": "security",
      "default_severity": "PASS",
      "title": "Critical configuration checksums match baseline",
      "significance": "Tracked critical configuration files have not changed since the recorded baseline.",
      "diagnostics": [
        "sha256sum /etc/fstab /etc/ufw/ufw.conf /etc/ssh/sshd_config"
      ]
    },
    "KNOWNSTATE_SECURITY_CONFIG_DRIFT": {
      "category": "security",
      "default_severity": "WARN",
      "title": "Critical configuration file changed since baseline",
      "significance": "A tracked critical configuration file changed its SHA-256 checksum, which can weaken boot, firewall, or SSH posture.",
      "plain_english": "An important system file (boot, firewall, or remote login settings) changed since the first check. Confirm the change was intentional; if not, review it soon.",
      "diagnostics": [
        "sha256sum /etc/fstab /etc/ufw/ufw.conf /etc/ssh/sshd_config",
        "cat snapshots/security_baseline.json"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Review the changed file against its intended configuration and restore it manually if the change was not authorized. Never auto-rewrite critical configuration; if the change is legitimate, delete snapshots/security_baseline.json to re-baseline.",
        "description": "Manual critical-config review",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "python3 \"${KNOWNSTATE_ROOT:-$HOME/Knownstate}/lib/drift_engine.py\" security-drift",
        "what_it_does": "Explains how to review a changed critical configuration file and restore or accept it.",
        "why_safe": "It never rewrites critical configuration files automatically, so a bad restore cannot lock you out."
      },
      "next_steps": [
        "Inspect the changed file and compare it with the expected settings for boot, firewall, or SSH.",
        "Restore the file manually from a known-good backup if the change was not authorized; do not overwrite it blindly.",
        "If the change was intentional, delete `snapshots/security_baseline.json` to accept the new state on the next run."
      ]
    },
    "KNOWNSTATE_SECURITY_WORLD_WRITABLE_OK": {
      "category": "security",
      "default_severity": "PASS",
      "title": "No unexpected world-writable files in sensitive paths",
      "significance": "World-writable entries under /etc or /usr/local/{bin,sbin} would let any local user modify privileged executables or configuration.",
      "diagnostics": [
        "find /etc /usr/local/bin /usr/local/sbin -xdev -maxdepth 3 -perm -0002 ! -type l -print",
        "knownstate security"
      ]
    },
    "KNOWNSTATE_SECURITY_WORLD_WRITABLE": {
      "category": "security",
      "default_severity": "WARN",
      "title": "World-writable file or non-sticky directory in a sensitive path",
      "significance": "A world-writable file or directory can be modified by any local user; in sensitive paths that can escalate to code execution or configuration tampering.",
      "plain_english": "A file or folder in a sensitive system location can be changed by any user. That can let another user tamper with the system, so fix the permissions soon.",
      "diagnostics": [
        "find /etc /usr/local/bin /usr/local/sbin -xdev -maxdepth 3 -perm -0002 ! -type l -exec ls -ld {} +",
        "namei -l /path/to/flagged/entry",
        "knownstate security"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Review each entry with its owning package or application before changing permissions. Only remove the world-writable bit (chmod o-w PATH) once you have confirmed nothing depends on it; a legitimate shared drop directory should get sticky-bit protection (chmod +t PATH) instead. Never auto-fix privilege bits.",
        "description": "Manual privilege/permission review",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "find /etc /usr/local/bin /usr/local/sbin -xdev -maxdepth 3 -perm -0002 ! -type l -print",
        "what_it_does": "Explains how to review world-writable paths and remove or constrain their permissions.",
        "why_safe": "It changes no permissions automatically; you check ownership and purpose before using chmod."
      },
      "next_steps": [
        "List the flagged paths with `find /etc /usr/local/bin /usr/local/sbin -xdev -maxdepth 3 -perm -0002 ! -type l`.",
        "Check which package or app owns each path before changing permissions.",
        "Remove the world-writable bit with `sudo chmod o-w <path>`, or add the sticky bit with `sudo chmod +t <path>` only for a shared drop directory."
      ]
    },
    "KNOWNSTATE_THERMAL_OK": {
      "category": "hardware",
      "default_severity": "PASS",
      "title": "CPU/package temperatures are within normal range",
      "significance": "Sustained high temperatures can shorten CPU lifespan, trigger thermal throttling, and destabilise the system.",
      "diagnostics": [
        "sensors",
        "grep -H . /sys/class/thermal/thermal_zone*/temp",
        "knownstate hardware"
      ]
    },
    "KNOWNSTATE_THERMAL_HIGH": {
      "category": "hardware",
      "default_severity": "WARN",
      "title": "CPU/package temperature exceeds the warning threshold",
      "significance": "A temperature at or above the warning threshold usually points to blocked airflow, dust buildup, a failing fan, or a sustained heavy load.",
      "plain_english": "The processor is running hot. Check that fans spin and vents are clear; repeated high readings can mean dust, a failing fan, or too much load.",
      "diagnostics": [
        "sensors",
        "sensors | grep -E 'temp|Package|Core'",
        "grep -H . /sys/class/thermal/thermal_zone*/temp",
        "knownstate hardware"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Check that fans spin and vents are unobstructed, remove dust, confirm ambient temperature is reasonable, and re-run the audit after the load drops. Never disable thermal protection or raise the thresholds just to hide the warning.",
        "description": "Manual cooling and airflow inspection",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "sensors",
        "what_it_does": "Explains how to check fans, airflow, and workload when the CPU is running hot.",
        "why_safe": "It keeps thermal protection enabled and does not raise thresholds to hide the warning."
      },
      "next_steps": [
        "Check temperatures and fan speed with `sensors` and confirm vents are not blocked.",
        "Reduce heavy workloads or move the computer to a cooler, well-ventilated place.",
        "Clean dust from fans and heatsinks; if heat persists at idle, inspect cooling hardware before raising any threshold."
      ]
    },
    "KNOWNSTATE_THERMAL_CRITICAL": {
      "category": "hardware",
      "default_severity": "CRITICAL",
      "title": "CPU/package temperature reaches the critical threshold",
      "significance": "At the critical threshold the CPU may throttle or shut itself down; sustained readings risk instability and hardware damage.",
      "plain_english": "The processor is at a dangerous temperature and may slow down or shut off to protect itself. Stop heavy work, let it cool, and check cooling now.",
      "diagnostics": [
        "sensors",
        "sensors -j",
        "grep -H . /sys/class/thermal/thermal_zone*/temp",
        "knownstate hardware"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Stop non-essential workloads and let the system cool, verify every fan is spinning, and inspect for a failed cooler or blocked intake before continuing. Do not disable thermal protection or raise the threshold to suppress the finding.",
        "description": "Manual overheating response",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "sensors",
        "what_it_does": "Explains how to cool the system and check the cooler when the CPU reaches a critical temperature.",
        "why_safe": "It does not disable thermal shutdown or masking thresholds, so hardware protection stays active."
      },
      "next_steps": [
        "Stop heavy jobs and close games or video encoders so the CPU can cool.",
        "Check that fans spin and vents are clear; use `sensors` to watch temperatures drop.",
        "If the temperature stays high while idle, shut down and inspect the cooler and thermal paste before using the computer again."
      ]
    },
    "KNOWNSTATE_THERMAL_UNAVAILABLE": {
      "category": "hardware",
      "default_severity": "INFO",
      "title": "Thermal monitoring data is unavailable",
      "significance": "Without readable temperature sensors or a usable current-boot kernel log the toolkit cannot detect overheating or throttling; install lm-sensors or unlock journal access and run the audit again.",
      "plain_english": "Knownstate could not read temperature sensors or the startup log. Install `lm-sensors` or allow access to the system log if you want overheating checks; no problem was found.",
      "diagnostics": [
        "command -v sensors",
        "ls /sys/class/thermal/",
        "grep -H . /sys/class/thermal/thermal_zone*/type",
        "knownstate hardware"
      ],
      "next_steps": [
        "Install the sensor tools with `sudo apt install lm-sensors` and run `sudo sensors-detect` if you want temperature checks.",
        "Run `knownstate hardware` again; no fault was found if sensors or the kernel log remain unavailable."
      ]
    },
    "KNOWNSTATE_THERMAL_THROTTLE_NONE": {
      "category": "hardware",
      "default_severity": "PASS",
      "title": "No CPU/package thermal throttling this boot",
      "significance": "Without throttling signatures in the current boot kernel log the CPU has not had to slow itself under thermal pressure.",
      "diagnostics": [
        "journalctl -k -b -q --no-pager | grep -Ei 'thermal.*throttl|package temperature above threshold|cpu clock throttled'",
        "knownstate hardware"
      ]
    },
    "KNOWNSTATE_THERMAL_THROTTLE": {
      "category": "hardware",
      "default_severity": "WARN",
      "title": "CPU/package thermal throttling detected in the current boot",
      "significance": "Thermal throttling slows the CPU to protect it; repeated events point to inadequate cooling or a sustained thermal load.",
      "plain_english": "The processor slowed itself down to avoid overheating during this startup. Improve cooling or reduce heavy load soon if this repeats.",
      "diagnostics": [
        "journalctl -k -b -q --no-pager | grep -Ei 'thermal.*throttl|package temperature above threshold|cpu clock throttled'",
        "sensors",
        "knownstate hardware"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Inspect fans, heatsink contact, and vents, remove dust, and confirm the workload is appropriate for the machine. Do not disable thermal throttling or raise trip points; throttling protects the CPU from damage.",
        "description": "Manual thermal throttling review",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "journalctl -k -b -q --no-pager | grep -Ei 'thermal.*throttl|package temperature above threshold|cpu clock throttled'",
        "what_it_does": "Explains how to inspect cooling hardware and workload after the CPU throttled to avoid heat damage.",
        "why_safe": "It leaves throttling and trip points enabled, preserving the CPU's own protection."
      },
      "next_steps": [
        "Run the kernel throttling search in `knownstate investigate KNOWNSTATE_THERMAL_THROTTLE` and note the timestamps.",
        "Check `sensors`, clean vents and fans, and make sure the heatsink is seated properly on laptops and desktops.",
        "If throttling happens during normal work, limit heavy jobs or improve cooling; do not disable thermal protection."
      ]
    },
    "KNOWNSTATE_SMART_HEALTH_OK": {
      "category": "hardware",
      "default_severity": "PASS",
      "title": "Drive SMART health self-assessment passed",
      "significance": "The drive firmware reports healthy SMART status, so no immediate replacement is indicated.",
      "diagnostics": [
        "sudo smartctl -H /dev/sda",
        "smartctl -H /dev/nvme0n1",
        "lsblk -d -o NAME,TYPE,MODEL",
        "knownstate hardware"
      ]
    },
    "KNOWNSTATE_SMART_HEALTH_FAIL": {
      "category": "hardware",
      "default_severity": "CRITICAL",
      "title": "Drive SMART health self-assessment failed",
      "significance": "A failing SMART health status means the drive itself predicts imminent failure; copy irreplaceable data off it before anything else.",
      "plain_english": "The drive's own health check says it may fail soon. Copy important files off it now and plan to replace the drive.",
      "diagnostics": [
        "sudo smartctl -H /dev/sda",
        "sudo smartctl -a /dev/sda",
        "lsblk -d -o NAME,TYPE,MODEL",
        "knownstate hardware"
      ],
      "remediation": {
        "level": 4,
        "guidance": "Back up irreplaceable data now and replace the drive rather than trusting it with new writes. Never attempt a firmware update or partition change as a first response to a failing SMART status.",
        "description": "Manual drive replacement review",
        "requires_confirm": true,
        "dry_run": null,
        "verify": "sudo smartctl -H /dev/sda",
        "what_it_does": "Explains how to back up data and replace a drive whose SMART health check failed.",
        "why_safe": "It avoids risky firmware or partition changes and puts data backup first."
      },
      "next_steps": [
        "Copy irreplaceable files and a fresh backup off this drive now, then stop writing new data to it.",
        "Record the drive name and health details with `lsblk -d -o NAME,MODEL` and `sudo smartctl -H /dev/sda`.",
        "Replace the drive and restore from backup; do not rely on firmware updates or partition tools to fix a failing SMART status."
      ]
    },
    "KNOWNSTATE_SMART_UNAVAILABLE": {
      "category": "hardware",
      "default_severity": "INFO",
      "title": "Drive SMART health is unavailable",
      "significance": "SMART health needs root privileges or smartmontools support; without it a failing drive can go unnoticed until it fails outright.",
      "plain_english": "The drive health check could not run, usually because it needs administrator rights or `smartmontools`. Install or allow it if you want early warning of drive failure; no fault was detected.",
      "diagnostics": [
        "command -v smartctl",
        "lsblk -d -o NAME,TYPE,MODEL",
        "sudo smartctl -H /dev/sda",
        "knownstate hardware"
      ],
      "next_steps": [
        "Install `smartmontools` with `sudo apt install smartmontools` if you want drive health checks.",
        "Run `knownstate hardware` again; SMART checks may need administrator rights for the drive device."
      ]
    },
    "KNOWNSTATE_DISK_MOUNT_WARN": {
      "category": "storage",
      "default_severity": "WARN",
      "title": "Filesystem {MOUNT} usage exceeds warning threshold",
      "significance": "A non-root local filesystem is filling up and can cause service failures or lost writes if it reaches capacity.",
      "plain_english": "The drive or partition mounted at `{MOUNT}` is getting full. Free up some space there soon so apps and logs keep working.",
      "diagnostics": [
        "df -hT {MOUNT}",
        "sudo du -xhd 1 {MOUNT} | sort -h | tail -n 15",
        "knownstate health --full"
      ],
      "next_steps": [
        "Run `df -hT {MOUNT}` to confirm free space and `sudo du -xhd 1 {MOUNT} | sort -h | tail -n 15` to find large folders.",
        "Move or delete confirmed-unneeded files on `{MOUNT}`, or clean caches and old logs on that filesystem.",
        "If this is a mount you intentionally skip, add a glob pattern to `MOUNT_IGNORE_PATTERNS` in `config/local.conf`."
      ]
    },
    "KNOWNSTATE_DISK_MOUNT_CRITICAL": {
      "category": "storage",
      "default_severity": "CRITICAL",
      "title": "Filesystem {MOUNT} usage is critically full",
      "significance": "A non-root local filesystem is almost out of space, which can cause service crashes and failed writes.",
      "plain_english": "The drive or partition mounted at `{MOUNT}` is almost out of free space. Move or remove files there now so services can keep writing safely.",
      "diagnostics": [
        "df -hT {MOUNT}",
        "sudo du -xhd 1 {MOUNT} | sort -h | tail -n 15",
        "knownstate health --full"
      ],
      "next_steps": [
        "Run `df -hT {MOUNT}` and `sudo du -xhd 1 {MOUNT} | sort -h | tail -n 15` to find what fills this filesystem.",
        "Move or delete confirmed-unneeded files on `{MOUNT}`, or clear old logs and caches on that filesystem.",
        "Check `df -hT {MOUNT}` again; if space does not free up, look for a deleted file still held open by a process."
      ]
    },
    "KNOWNSTATE_DISK_MOUNTS_OK": {
      "category": "storage",
      "default_severity": "PASS",
      "title": "All local filesystems are within disk capacity thresholds",
      "significance": "Every real local filesystem has enough free space for normal operation.",
      "plain_english": "All real local drives and partitions have enough free space.",
      "diagnostics": [
        "df -hT -x tmpfs -x devtmpfs -x squashfs",
        "knownstate health --full"
      ]
    },
    "KNOWNSTATE_INODE_MOUNT_WARN": {
      "category": "storage",
      "default_severity": "WARN",
      "title": "Filesystem {MOUNT} inode usage exceeds warning threshold",
      "significance": "A non-root local filesystem is using many inodes; no new files can be created when the inode table is full even if free bytes remain.",
      "plain_english": "The drive or partition mounted at `{MOUNT}` is running low on file slots. Remove lots of tiny or temporary files there soon.",
      "diagnostics": [
        "df -PiT {MOUNT}",
        "sudo find {MOUNT} -xdev -type f -printf '%h\\n' | sort | uniq -c | sort -nr | head -n 15",
        "knownstate health --full"
      ],
      "next_steps": [
        "Run `df -PiT {MOUNT}` to confirm the inode count and filesystem.",
        "Find folders with many files using `sudo du --inodes -x {MOUNT} | sort -n | tail -n 15`.",
        "Remove temporary or session files you no longer need, then recheck; use `MOUNT_IGNORE_PATTERNS` in `config/local.conf` only for mounts you intentionally skip."
      ]
    },
    "KNOWNSTATE_INODE_MOUNT_CRITICAL": {
      "category": "storage",
      "default_severity": "CRITICAL",
      "title": "Filesystem {MOUNT} inode usage is critically high",
      "significance": "A non-root local filesystem is almost out of inodes, so new files cannot be created even when disk space remains.",
      "plain_english": "The drive or partition mounted at `{MOUNT}` is almost out of file slots. Delete unneeded tiny or temporary files there now.",
      "diagnostics": [
        "df -PiT {MOUNT}",
        "sudo find {MOUNT} -xdev -type f -printf '%h\\n' | sort | uniq -c | sort -nr | head -n 15",
        "knownstate health --full"
      ],
      "next_steps": [
        "Run `df -PiT {MOUNT}` to confirm inode use and identify the filesystem.",
        "Find folders with many small files using `sudo du --inodes -x {MOUNT} | sort -n | tail -n 15`.",
        "Remove unneeded caches, session files, or temporary files on `{MOUNT}` and recheck `df -PiT {MOUNT}`."
      ]
    },
    "KNOWNSTATE_INODE_MOUNTS_OK": {
      "category": "storage",
      "default_severity": "PASS",
      "title": "All local filesystems are within inode thresholds",
      "significance": "Every real local filesystem has enough free inodes for normal operation.",
      "plain_english": "All real local drives and partitions have enough file slots left.",
      "diagnostics": [
        "df -PiT -x tmpfs -x devtmpfs -x squashfs",
        "knownstate health --full"
      ]
    },
    "KNOWNSTATE_PSI_PRESSURE": {
      "category": "system",
      "default_severity": "WARN",
      "title": "System resource pressure is elevated",
      "significance": "Sustained Pressure Stall Information (PSI) stalls show tasks waiting for CPU, memory, or I/O and can signal contention or thrashing.",
      "plain_english": "Programs are waiting for CPU time, memory, or disk input/output. Check what is busy if the system feels slow.",
      "diagnostics": [
        "cat /proc/pressure/cpu /proc/pressure/memory /proc/pressure/io",
        "knownstate health --full"
      ],
      "next_steps": [
        "Check `cat /proc/pressure/cpu /proc/pressure/memory /proc/pressure/io` to see whether CPU, memory, or I/O is under pressure.",
        "Use `ps` and `vmstat 1 5` to find a busy program or slow disk while the system feels slow.",
        "Reduce the workload or add resources if pressure stays high; short spikes during updates or backups are usually harmless."
      ]
    },
    "KNOWNSTATE_PSI_OK": {
      "category": "system",
      "default_severity": "PASS",
      "title": "System resource pressure is normal",
      "significance": "CPU, memory, and I/O pressure averages are below the configured warning thresholds.",
      "plain_english": "Programs are not waiting much for CPU time, memory, or disk input/output.",
      "diagnostics": [
        "cat /proc/pressure/cpu /proc/pressure/memory /proc/pressure/io"
      ]
    },
    "KNOWNSTATE_PSI_UNAVAILABLE": {
      "category": "system",
      "default_severity": "INFO",
      "title": "Pressure Stall Information is unavailable",
      "significance": "The kernel does not expose /proc/pressure or the files cannot be read, so the optional PSI check is skipped.",
      "plain_english": "This kernel does not provide resource pressure feedback, so this optional extra check was skipped. This is not an error.",
      "diagnostics": [
        "uname -r",
        "ls /proc/pressure 2>/dev/null",
        "knownstate health --full"
      ]
    },
    "KNOWNSTATE_NET_LISTENERS_BASELINE": {
      "category": "network",
      "default_severity": "INFO",
      "title": "External network listener baseline initialized",
      "significance": "Knownstate recorded the current externally bound TCP/UDP listeners so later runs can detect new ones.",
      "plain_english": "Knownstate recorded the programs that accept network connections from other machines. Later runs can spot new ones.",
      "diagnostics": [
        "ss -tulnp",
        "knownstate network"
      ],
      "next_steps": [
        "This first run only records the current external listeners; no action is needed now.",
        "Run `knownstate network` again later to see new listeners, and add expected ports to `ALLOWED_EXTERNAL_PORTS` in `config/local.conf`."
      ]
    },
    "KNOWNSTATE_NET_NEW_LISTENER": {
      "category": "network",
      "default_severity": "NOTICE",
      "title": "New external network listener detected since baseline",
      "significance": "A TCP/UDP listener bound to a non-loopback address appeared since the last network baseline snapshot.",
      "plain_english": "A program started accepting network connections from other machines since the last snapshot. Check that this service is expected and protected.",
      "diagnostics": [
        "ss -tulnp",
        "knownstate network",
        "knownstate changes"
      ],
      "next_steps": [
        "Run `sudo ss -tulnp` and match the listening address and port to its process.",
        "If it is an app you installed and need, add its port to `ALLOWED_EXTERNAL_PORTS` in `config/local.conf` after checking the firewall.",
        "If it should be local only, bind it to `127.0.0.1` or stop the service; recheck with `knownstate network`."
      ]
    },
    "KNOWNSTATE_NET_LISTENERS_OK": {
      "category": "network",
      "default_severity": "PASS",
      "title": "No new external network listeners detected",
      "significance": "The externally bound TCP/UDP listener set matches the previous network baseline snapshot.",
      "plain_english": "The list of programs accepting network connections from other machines matches the previous snapshot.",
      "diagnostics": [
        "ss -tulnp",
        "knownstate network"
      ]
    },
    "KNOWNSTATE_SECURITY_AUTO_UPGRADES_OK": {
      "category": "security",
      "default_severity": "PASS",
      "title": "Automatic security updates are enabled",
      "significance": "/etc/apt/apt.conf.d/20auto-upgrades enables periodic package list updates and unattended upgrades.",
      "plain_english": "/etc/apt/apt.conf.d/20auto-upgrades turns on periodic updates and unattended upgrades.",
      "diagnostics": [
        "cat /etc/apt/apt.conf.d/20auto-upgrades"
      ]
    },
    "KNOWNSTATE_SECURITY_AUTO_UPGRADES_DISABLED": {
      "category": "security",
      "default_severity": "NOTICE",
      "title": "Automatic security updates are not enabled",
      "significance": "Without unattended-upgrades enabled in 20auto-upgrades, security fixes can wait until someone installs them manually.",
      "plain_english": "This computer is not set to install updates automatically. Turn on unattended upgrades so important security fixes are installed soon.",
      "diagnostics": [
        "cat /etc/apt/apt.conf.d/20auto-upgrades 2>/dev/null",
        "systemctl status unattended-upgrades --no-pager",
        "knownstate security --full"
      ],
      "next_steps": [
        "Run `cat /etc/apt/apt.conf.d/20auto-upgrades` and `systemctl status unattended-upgrades --no-pager` to check current settings.",
        "Enable the service with `sudo systemctl enable --now unattended-upgrades` and install `unattended-upgrades` if it is missing.",
        "Turn on automatic checks with `sudo dpkg-reconfigure -plow unattended-upgrades`, then confirm the service is active."
      ]
    },
    "KNOWNSTATE_SECURITY_BACKUP_NOT_CONFIGURED": {
      "category": "security",
      "default_severity": "INFO",
      "title": "Backup directory is not configured",
      "significance": "BACKUP_EXPECT_DIR is empty, so Knownstate cannot check the age of recent backup archives.",
      "plain_english": "Knownstate was not told where backups are kept, so the backup age check was skipped. Set BACKUP_EXPECT_DIR in config/local.conf to enable it.",
      "diagnostics": [
        "grep -n BACKUP_EXPECT_DIR config/settings.conf config/local.conf 2>/dev/null",
        "knownstate security --full"
      ],
      "next_steps": [
        "Set `BACKUP_EXPECT_DIR=\"/path/to/your/backups\"` and optionally `BACKUP_MAX_AGE_DAYS=7` in `config/local.conf`.",
        "Run `knownstate security --full` to check the newest backup archive."
      ]
    },
    "KNOWNSTATE_SECURITY_BACKUP_FRESH": {
      "category": "security",
      "default_severity": "PASS",
      "title": "Newest backup archive is recent",
      "significance": "A backup archive newer than BACKUP_MAX_AGE_DAYS exists in BACKUP_EXPECT_DIR.",
      "plain_english": "A recent backup archive was found in the configured backup folder. Keep making backups on a regular schedule.",
      "diagnostics": [
        "knownstate security --full"
      ]
    },
    "KNOWNSTATE_SECURITY_BACKUP_STALE": {
      "category": "security",
      "default_severity": "NOTICE",
      "title": "Newest backup archive is stale",
      "significance": "The newest archive in BACKUP_EXPECT_DIR is older than BACKUP_MAX_AGE_DAYS, so recent data may be unprotected.",
      "plain_english": "The newest backup in the configured folder is older than expected. Create a fresh backup soon.",
      "diagnostics": [
        "knownstate security --full",
        "knownstate backup --help"
      ],
      "next_steps": [
        "Check the newest archive in the folder set by `BACKUP_EXPECT_DIR` and confirm the path is still correct.",
        "Create a fresh backup with `knownstate backup create <backup-dir> home --yes` (or `project` instead of `home`), or use your normal backup tool.",
        "If the age limit is too strict for your schedule, raise `BACKUP_MAX_AGE_DAYS` in `config/local.conf`."
      ]
    },
    "KNOWNSTATE_SECURITY_BACKUP_MISSING": {
      "category": "security",
      "default_severity": "NOTICE",
      "title": "No backup archives found in configured directory",
      "significance": "BACKUP_EXPECT_DIR is configured but has no readable backup archive files.",
      "plain_english": "The configured backup folder has no backup archives yet, or it cannot be read. Check the folder path and create a backup soon.",
      "diagnostics": [
        "knownstate security --full",
        "knownstate backup --help"
      ],
      "next_steps": [
        "Check that `BACKUP_EXPECT_DIR` in `config/local.conf` points to the right folder and that it is readable.",
        "Create an archive in that folder with `knownstate backup create <backup-dir> home --yes` (or `project`), or use your normal backup tool.",
        "Run `knownstate security --full` again to confirm the new archive is detected."
      ]
    },
    "KNOWNSTATE_OVERVIEW_MODULE_FAILED": {
      "category": "overview",
      "default_severity": "WARN",
      "title": "An overview audit module failed to complete",
      "significance": "A sub-module exited with an error or was missing, so some checks are missing from this overview report.",
      "plain_english": "One part of the overview check could not finish. Run that module by itself to see what went wrong.",
      "diagnostics": [
        "knownstate doctor",
        "knownstate overview",
        "tail -n 50 \"${KNOWNSTATE_LOG_FILE:-${KNOWNSTATE_ROOT:-$HOME/Knownstate}/logs/knownstate.log}\""
      ],
      "next_steps": [
        "Run `knownstate doctor` to confirm the installation and required tools are healthy.",
        "Run the failing module by itself, or run `knownstate overview` again, to get the full error message.",
        "Check the last log lines with `knownstate log | tail -n 50`, and report the error if it repeats."
      ]
    }
  }
}
```

---

## config/settings.conf

- **Path:** `config/settings.conf` | **Language:** ini | **Lines:** 123
- **Summary:** User Configuration

```ini
# ============================================================
# KNOWNSTATE - User Configuration
# File: config/settings.conf
# Version: 0.9.0
# ============================================================

# Health thresholds (percentages)
DISK_WARN_PERCENT=80
DISK_CRIT_PERCENT=90
INODE_WARN_PERCENT=80
INODE_CRIT_PERCENT=90
MEM_WARN_PERCENT=85
MEM_CRIT_PERCENT=95
SWAP_WARN_PERCENT=50

# Hardware thermal thresholds in degrees Celsius
TEMP_WARN_C=80
TEMP_CRIT_C=95

# Filesystem capacity checks beyond /: colon- or space-separated mount-point
# glob patterns skipped by the all-mount disk and inode checks. Pseudo
# filesystems and read-only squashfs/iso9660 mounts are always skipped.
MOUNT_IGNORE_PATTERNS="/snap/*"

# Pressure Stall Information (PSI) warning thresholds in percent.
PSI_CPU_WARN_AVG10=20
PSI_CPU_WARN_AVG60=10
PSI_MEMORY_WARN_AVG10=10
PSI_MEMORY_WARN_AVG60=5
PSI_IO_WARN_AVG10=20
PSI_IO_WARN_AVG60=10

# Optional backup freshness check in `knownstate security`.
# Set BACKUP_EXPECT_DIR in config/local.conf to the folder that holds
# backup archives; an empty value reports INFO and skips the age check.
BACKUP_EXPECT_DIR=""
BACKUP_MAX_AGE_DAYS=7

# Storage audit thresholds
LARGE_FILE_SIZE="+1G"
OLD_DOWNLOAD_DAYS=180

# Colon-separated glob patterns excluded from the large-file scan alongside
# the built-in $HOME/.cache/* exclusion.
LARGE_FILE_EXCLUDE_PATHS="$HOME/snap/*"

# Maintenance thresholds
APT_CACHE_WARN_MB=500
JOURNAL_WARN_MB=500
JOURNAL_RETENTION_DAYS=30
JOURNAL_MAX_SIZE="500M"
TMP_FILE_AGE_DAYS=7
REPORT_RETENTION_DAYS=30
# 0 keeps reports written today (the cutoff is today's midnight).

# Dual report retention: age (REPORT_RETENTION_DAYS) plus a maximum
# number of timestamped reports kept per report type. Positive values
# keep the newest N reports; 0 disables the count cap for that type
# (age retention still applies); an empty or invalid value uses the
# built-in default. Paired .txt/.csv reports are pruned together.
MAX_REPORTS_OVERVIEW=12
MAX_REPORTS_HEALTH=30
MAX_REPORTS_BOOT=30
MAX_REPORTS_NETWORK=30
MAX_REPORTS_STORAGE=12
MAX_REPORTS_HARDWARE=12
MAX_REPORTS_SECURITY=30
MAX_REPORTS_PACKAGES=12
MAX_REPORTS_DIAGNOSTICS=12
MAX_REPORTS_MAINTENANCE=30
MAX_REPORTS_DUPLICATES=6

# Boot timing threshold in seconds (matches boot_audit.sh)
BOOT_WARN_SECONDS=120

# Boot journal categorization: uncategorized error signatures below this
# distinct count are NOTICE; at or above it the finding is WARN.
JOURNAL_WARN_DISTINCT_SIGNATURES=8

# Transient boot-unit start failures to ignore (space- or comma-separated).
IGNORED_BOOT_UNITS="apport-autoreport.service"

# Harmless desktop/Bluetooth journal noise (extended regex) stripped before
# KNOWNSTATE_JOURNAL_ERRORS and KNOWNSTATE_JOURNAL_RECURRING_ERRORS are recorded.
# Includes Xubuntu desktop noise from current and previous boots (keyring
# PAM, the IPMI DMI probe, desktop portals, and the missing GNOME
# Evolution backend); hardware, storage, and kernel faults are matched
# separately and never go through this filter.
IGNORED_JOURNAL_REGEX="Hands-Free Voice gateway SDP record|Bluetooth: hci[0-9]+:|GtkStyleContext|evolution-source-registry\.service not found|gkr-pam:|ipmi:dmi:|apport-autoreport\.service|xdg-desktop-portal-gtk\.service|Failed to set mode: Failed \(0x03\)"

# Level 1 automation (opt-in). When false, no audit run modifies disk.
AUTO_CLEAN_EXPIRED_REPORTS=false

# Duplicate scan settings (units match duplicate_scan.py flags)
DUPLICATE_SCAN_DIR="$HOME"
DUPLICATE_MIN_SIZE_MIB=1

# Externally bound TCP/UDP ports considered expected (space/comma separated)
ALLOWED_EXTERNAL_PORTS=""

# External backup target. Empty disables the unattended backup runner.
# Set this in config/local.conf for host-specific drives.
BACKUP_MOUNT_DIR=""

# Report timers (systemd user units managed by `knownstate timer ...`).
# Accepted values: hourly, daily, weekly, monthly, or a raw systemd
# OnCalendar= expression containing '*' (quote values with spaces).
# An empty value keeps the built-in default for that report.
TIMER_INTERVAL_OVERVIEW="weekly"
TIMER_INTERVAL_HEALTH="daily"
TIMER_INTERVAL_BOOT="daily"
TIMER_INTERVAL_NETWORK="daily"
TIMER_INTERVAL_STORAGE="weekly"
TIMER_INTERVAL_SECURITY="daily"
TIMER_INTERVAL_PACKAGES="weekly"
TIMER_INTERVAL_MAINTENANCE="daily"
TIMER_INTERVAL_HARDWARE="weekly"
TIMER_INTERVAL_DUPLICATES="monthly"

# Desktop notifications for scheduled report runs (default off).
# `knownstate timer notify on|off` updates this value and reconciles
# systemd drop-ins; manual runs stay silent unless --notify is passed.
TIMER_NOTIFY_ENABLED=false
```
