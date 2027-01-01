#!/usr/bin/env python3

# ============================================================
# KNOWNSTATE - Fast Python Engine Unit Tests
# File: tests/test_engines.py
# Version: 0.9.0
# Standard-library unittest coverage for lib/ engines.
# Runs in under two seconds and never writes live runtime state.
# ============================================================

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import shlex
import stat
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
LIB_DIR = ROOT / "lib"
if str(LIB_DIR) not in sys.path:
    sys.path.insert(0, str(LIB_DIR))

import baseline_engine  # noqa: E402
import bundle_engine  # noqa: E402
import drift_engine  # noqa: E402
import findings_engine  # noqa: E402
import notify_engine  # noqa: E402
import report_retention  # noqa: E402
import timer_engine  # noqa: E402

CATALOG = ROOT / "config" / "diagnostic_catalog.json"


def capture(function, *args, **kwargs):
    """Call function while capturing stdout and stderr."""
    stdout = io.StringIO()
    stderr = io.StringIO()
    with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
        result = function(*args, **kwargs)
    return result, stdout.getvalue(), stderr.getvalue()


class EngineTestCase(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory(prefix="knownstate_engines_")
        self.addCleanup(self._tmp.cleanup)
        self.tmp = Path(self._tmp.name)

        env = {
            "KNOWNSTATE_LOG_FILE": str(self.tmp / "knownstate.log"),
            "KNOWNSTATE_SNAPSHOT_DIR": str(self.tmp / "snapshots"),
            "KNOWNSTATE_NOTIFY_STATE_DIR": str(self.tmp / "notifications"),
            "KNOWNSTATE_REPORTS_DIR": str(self.tmp / "reports"),
            "KNOWNSTATE_SETTINGS_FILE": str(ROOT / "config" / "settings.conf"),
        }
        env_patch = mock.patch.dict(os.environ, env)
        env_patch.start()
        self.addCleanup(env_patch.stop)

    def write_findings(self, name, rows):
        path = self.tmp / name
        lines = []
        for severity, finding_id, module, message, context in rows:
            lines.append(
                "\t".join(
                    [
                        "2026-01-01 00:00:00",
                        module,
                        severity,
                        finding_id,
                        message,
                        "",
                        context,
                    ]
                )
            )
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        return path


class FindingsEngineTests(EngineTestCase):
    def write_catalog(
        self, name, findings, allowed=("UNIT", "SCOPE_FLAG"), schema="1.2"
    ):
        path = self.tmp / name
        payload = {
            "schema_version": schema,
            "placeholder_schema": {"allowed": list(allowed)},
            "findings": findings,
        }
        path.write_text(json.dumps(payload), encoding="utf-8")
        return path

    def minimal_finding(self, **overrides):
        entry = {
            "category": "test",
            "default_severity": "PASS",
            "title": "Test finding",
            "significance": "Used by the unit test suite.",
            "diagnostics": ["echo ok"],
        }
        entry.update(overrides)
        return entry

    def assert_catalog_error(
        self, name, findings, message, allowed=("UNIT", "SCOPE_FLAG"), schema="1.2"
    ):
        path = self.write_catalog(name, findings, allowed, schema)
        status, _stdout, stderr = capture(findings_engine.validate_catalog, path)
        self.assertEqual(status, 1)
        self.assertIn(message, stderr)

    def test_catalog_validation_valid_and_invalid(self):
        status, stdout, _stderr = capture(
            findings_engine.validate_catalog, CATALOG
        )
        self.assertEqual(status, 0)
        self.assertIn("Catalog valid:", stdout)

        valid = self.write_catalog(
            "valid.json", {"KNOWNSTATE_TEST_OK": self.minimal_finding()}
        )
        status, stdout, _stderr = capture(findings_engine.validate_catalog, valid)
        self.assertEqual(status, 0)
        self.assertIn("Catalog valid: 1 finding definitions verified.", stdout)

        self.assert_catalog_error(
            "bad-severity.json",
            {"KNOWNSTATE_TEST_OK": self.minimal_finding(default_severity="LOUD")},
            "invalid severity",
        )
        self.assert_catalog_error(
            "missing-keys.json",
            {
                "KNOWNSTATE_TEST_OK": {
                    "category": "test",
                    "default_severity": "PASS",
                    "title": "Test",
                }
            },
            "missing keys",
        )
        self.assert_catalog_error(
            "undeclared.json",
            {
                "KNOWNSTATE_TEST_OK": self.minimal_finding(
                    diagnostics=["echo {NOT_DECLARED}"]
                )
            },
            "Undeclared placeholders",
        )
        self.assert_catalog_error(
            "no-schema.json",
            {"KNOWNSTATE_TEST_OK": self.minimal_finding()},
            "placeholder_schema.allowed",
            allowed=(),
        )
        self.assert_catalog_error(
            "old-version.json",
            {"KNOWNSTATE_TEST_OK": self.minimal_finding()},
            "schema_version",
            schema="1.1",
        )

        malformed = self.tmp / "malformed.json"
        malformed.write_text("{ not json", encoding="utf-8")
        status, _stdout, stderr = capture(
            findings_engine.validate_catalog, malformed
        )
        self.assertEqual(status, 1)
        self.assertIn("Invalid JSON", stderr)

        status, _stdout, stderr = capture(
            findings_engine.validate_catalog, self.tmp / "missing.json"
        )
        self.assertEqual(status, 1)
        self.assertIn("Catalog not found", stderr)

    def playbook_finding(self, severity="WARN", **overrides):
        entry = self.minimal_finding(
            default_severity=severity,
            next_steps=[
                "Check the service with {UNIT}.",
                "Read the log in ${HOME} before changing anything.",
            ],
            remediation={
                "level": 2,
                "description": "Test action",
                "command": "echo {UNIT}",
                "requires_confirm": True,
                "dry_run": "echo {UNIT}",
                "verify": "echo ok",
                "what_it_does": "Runs a harmless test command.",
                "why_safe": "The test command only prints text.",
            },
        )
        entry.update(overrides)
        return entry

    def test_fix_playbook_catalog_validation(self):
        valid = self.write_catalog(
            "playbook-valid.json",
            {"KNOWNSTATE_TEST_WARN": self.playbook_finding()},
        )
        status, _stdout, stderr = capture(
            findings_engine.validate_catalog, valid
        )
        self.assertEqual(status, 0, stderr)

        info_only = self.write_catalog(
            "playbook-info.json",
            {
                "KNOWNSTATE_TEST_INFO": self.minimal_finding(
                    default_severity="INFO"
                )
            },
        )
        status, _stdout, stderr = capture(
            findings_engine.validate_catalog, info_only
        )
        self.assertEqual(status, 0, stderr)

        missing_steps = self.playbook_finding()
        missing_steps.pop("next_steps")
        self.assert_catalog_error(
            "playbook-missing-steps.json",
            {"KNOWNSTATE_TEST_WARN": missing_steps},
            "missing next_steps",
        )
        self.assert_catalog_error(
            "playbook-empty-steps.json",
            {"KNOWNSTATE_TEST_WARN": self.playbook_finding(next_steps=[])},
            "non-empty list",
        )
        self.assert_catalog_error(
            "playbook-short-steps.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Only one step."]
                )
            },
            "2-4 steps",
        )
        self.assert_catalog_error(
            "playbook-long-steps.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", "Step two.", "Step three.", "Step four.", "Step five."]
                )
            },
            "2-4 steps",
        )
        self.assert_catalog_error(
            "playbook-nonstring-step.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", 42]
                )
            },
            "must be a non-empty string",
        )
        self.assert_catalog_error(
            "playbook-blank-step.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", "   "]
                )
            },
            "must be a non-empty string",
        )
        self.assert_catalog_error(
            "playbook-multiline-step.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", "Line one\nLine two"]
                )
            },
            "single-line",
        )
        self.assert_catalog_error(
            "playbook-tab-step.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", "Col one\tCol two"]
                )
            },
            "single-line",
        )
        self.assert_catalog_error(
            "playbook-scalar-steps.json",
            {"KNOWNSTATE_TEST_WARN": self.playbook_finding(next_steps=7)},
            "next_steps must be a non-empty list",
        )
        scalar_remediation = self.playbook_finding()
        scalar_remediation["remediation"] = "not an object"
        self.assert_catalog_error(
            "playbook-scalar-remediation.json",
            {"KNOWNSTATE_TEST_WARN": scalar_remediation},
            "remediation must be an object",
        )
        self.assert_catalog_error(
            "playbook-scalar-finding.json",
            {"KNOWNSTATE_TEST_WARN": "not an object"},
            "must be a JSON object",
        )
        self.assert_catalog_error(
            "playbook-unknown-placeholder.json",
            {
                "KNOWNSTATE_TEST_WARN": self.playbook_finding(
                    next_steps=["Step one.", "Inspect {MOUNT}."]
                )
            },
            "Undeclared placeholders",
        )

        for field_name in ("what_it_does", "why_safe"):
            entry = self.playbook_finding()
            del entry["remediation"][field_name]
            self.assert_catalog_error(
                f"playbook-missing-{field_name}.json",
                {"KNOWNSTATE_TEST_WARN": entry},
                f"remediation.{field_name} must be a non-empty string",
            )

        for field_name, value, message in (
            ("what_it_does", "   ", "remediation.what_it_does"),
            ("why_safe", 42, "remediation.why_safe"),
            ("why_safe", "Line one\nLine two", "remediation.why_safe"),
            ("what_it_does", "Touches {UNIT}", "must not use {KEY} placeholders"),
        ):
            entry = self.playbook_finding()
            entry["remediation"][field_name] = value
            self.assert_catalog_error(
                f"playbook-bad-{field_name}.json",
                {"KNOWNSTATE_TEST_WARN": entry},
                message,
            )

        catalog = json.loads(CATALOG.read_text(encoding="utf-8"))["findings"]
        backup_steps = " ".join(
            step
            for finding_id in (
                "KNOWNSTATE_SECURITY_BACKUP_STALE",
                "KNOWNSTATE_SECURITY_BACKUP_MISSING",
            )
            for step in catalog[finding_id]["next_steps"]
        )
        self.assertIn("knownstate backup create <backup-dir> home --yes", backup_steps)
        self.assertNotIn("<label>", backup_steps)
        log_steps = " ".join(
            catalog["KNOWNSTATE_OVERVIEW_MODULE_FAILED"]["next_steps"]
        )
        self.assertIn("knownstate log", log_steps)
        self.assertNotIn("$KNOWNSTATE_LOG_FILE", log_steps)
        for finding_id, entry in catalog.items():
            remediation = entry.get("remediation") or {}
            if remediation.get("level") != 3:
                continue
            why_safe = remediation.get("why_safe", "").lower()
            self.assertNotIn("asks before", why_safe, finding_id)
            self.assertNotIn("confirm", why_safe, finding_id)

    def test_fix_playbook_rendering_and_flat_metadata(self):
        status, output, _stderr = capture(
            findings_engine.resolve_info,
            ["KNOWNSTATE_SERVICE_FAILURE", "UNIT=demo.service"],
        )
        self.assertEqual(status, 0)
        fields = dict(
            line.split("\t", 1)
            for line in output.splitlines()
            if "\t" in line
        )
        self.assertEqual(fields["severity"], "WARN")
        self.assertEqual(fields["next_step_count"], "4")
        self.assertIn("next_step_1", fields)
        self.assertIn("demo.service", fields["next_step_1"])
        self.assertNotIn("{UNIT}", fields["next_step_1"])
        self.assertNotIn("\n", fields["what_it_does"])
        self.assertNotIn("\n", fields["why_safe"])
        self.assertTrue(fields["what_it_does"])
        self.assertTrue(fields["why_safe"])

        status, output, _stderr = capture(
            findings_engine.resolve_info, ["KNOWNSTATE_CRASH_DUMPS_FOUND"]
        )
        self.assertEqual(status, 0)
        no_fix = dict(
            line.split("\t", 1)
            for line in output.splitlines()
            if "\t" in line
        )
        self.assertEqual(no_fix["level"], "")
        self.assertGreater(int(no_fix["next_step_count"]), 0)
        self.assertIn("next_step_1", no_fix)

        status, output, _stderr = capture(
            findings_engine.resolve_info,
            ["KNOWNSTATE_DISK_MOUNT_WARN", "MOUNT=/home"],
        )
        self.assertEqual(status, 0)
        mount_fields = dict(
            line.split("\t", 1)
            for line in output.splitlines()
            if "\t" in line
        )
        self.assertIn("/home", mount_fields["title"])
        self.assertNotIn("{MOUNT}", mount_fields["title"])
        self.assertIn("/home", mount_fields["next_step_1"])
        self.assertNotIn("{MOUNT}", mount_fields["next_step_1"])

        status, output, _stderr = capture(
            findings_engine.get_remediation, ["KNOWNSTATE_APT_CACHE_LARGE"]
        )
        self.assertEqual(status, 0)
        remediation_fields = dict(
            line.split("\t", 1)
            for line in output.splitlines()
            if "\t" in line
        )
        self.assertIn("what_it_does", remediation_fields)
        self.assertIn("why_safe", remediation_fields)
        self.assertIn("next_step_count", remediation_fields)
        self.assertIn("next_step_1", remediation_fields)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_APT_CACHE_LARGE"]
        )
        self.assertEqual(status, 0)
        self.assertIn("How to Fix / Next Steps:", output)
        self.assertIn("What it does :", output)
        self.assertIn("Why it's safe:", output)
        self.assertNotIn("Tip: pass context", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_SERVICE_FAILURE"]
        )
        self.assertEqual(status, 0)
        self.assertIn("Tip: pass context like UNIT=apport.service or MOUNT=/home", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate,
            ["KNOWNSTATE_DISK_MOUNT_WARN", "MOUNT=/home"],
        )
        self.assertEqual(status, 0)
        self.assertIn("Filesystem /home usage exceeds warning threshold", output)
        self.assertIn("df -hT /home", output)
        self.assertNotIn("{MOUNT}", output)
        self.assertNotIn("Tip: pass context", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_DISK_MOUNT_WARN"]
        )
        self.assertEqual(status, 0)
        self.assertIn("{MOUNT}", output)
        self.assertIn("Tip: pass context", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_RO_MOUNT_DETECTED"]
        )
        self.assertEqual(status, 0)
        self.assertIn("What to do   :", output)
        self.assertIn("Why to be careful:", output)
        self.assertNotIn("Command  :", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_FIRMWARE_BIOS"]
        )
        self.assertEqual(status, 0)
        self.assertIn("What You Can Do (Optional):", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_FIRMWARE_UEFI"]
        )
        self.assertEqual(status, 0)
        self.assertNotIn("How to Fix / Next Steps:", output)
        self.assertNotIn("What You Can Do (Optional):", output)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_CRASH_DUMPS_FOUND"]
        )
        self.assertEqual(status, 0)
        self.assertIn("How to Fix / Next Steps:", output)
        self.assertNotIn("Guided Remediation", output)

    def test_severity_ranking(self):
        expected = {
            "CRITICAL": 4,
            "WARN": 3,
            "NOTICE": 2,
            "INFO": 1,
            "PASS": 0,
        }
        for severity, rank in expected.items():
            finding = findings_engine.Finding(
                "2026-01-01 00:00:00",
                "health",
                severity,
                "KNOWNSTATE_TEST_OK",
                "message",
            )
            self.assertEqual(finding.rank, rank, severity)

        unknown = findings_engine.Finding(
            "2026-01-01 00:00:00",
            "health",
            "OTHER",
            "KNOWNSTATE_TEST_OK",
            "message",
        )
        self.assertEqual(unknown.rank, 1)

        self.assertTrue(
            findings_engine.determine_overall_status(
                {"CRITICAL": 1, "WARN": 2, "NOTICE": 3}
            ).startswith("CRITICAL")
        )
        self.assertTrue(
            findings_engine.determine_overall_status(
                {"CRITICAL": 0, "WARN": 1, "NOTICE": 3}
            ).startswith("REVIEW")
        )
        self.assertTrue(
            findings_engine.determine_overall_status(
                {"CRITICAL": 0, "WARN": 0, "NOTICE": 1}
            ).startswith("HEALTHY (Notices")
        )
        self.assertEqual(
            findings_engine.determine_overall_status(
                {"CRITICAL": 0, "WARN": 0, "NOTICE": 0}
            ),
            "HEALTHY",
        )

    def test_placeholder_substitution_unit_and_scope(self):
        self.assertEqual(
            findings_engine.extract_placeholders("echo ${HOME} {UNIT}"), ["UNIT"]
        )
        system = findings_engine.substitute_placeholders(
            "systemctl {SCOPE_FLAG} status {UNIT} --no-pager -l",
            {"UNIT": "demo.service"},
        )
        self.assertEqual(system, "systemctl status demo.service --no-pager -l")

        user = findings_engine.substitute_placeholders(
            "journalctl {SCOPE_FLAG} -u {UNIT} -n 50 --no-pager",
            {"UNIT": "demo.service", "SCOPE_FLAG": "--user"},
        )
        self.assertEqual(
            user, "journalctl --user -u demo.service -n 50 --no-pager"
        )

        # A UNIT-only fallback leaves SCOPE_FLAG empty; double spaces collapse.
        trailing = findings_engine.substitute_placeholders(
            "journalctl -u {UNIT} {SCOPE_FLAG}", {"UNIT": "demo.service"}
        )
        self.assertEqual(trailing, "journalctl -u demo.service")
        self.assertNotIn("  ", trailing)

    def test_render_digest_compact_and_quiet(self):
        findings_path = self.write_findings(
            "digest.tsv",
            [
                (
                    "PASS",
                    "KNOWNSTATE_DISK_SPACE_OK",
                    "health",
                    "Root disk usage is healthy",
                    "",
                ),
                (
                    "NOTICE",
                    "KNOWNSTATE_APT_CACHE_LARGE",
                    "health",
                    "APT cache is large",
                    "",
                ),
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                ),
            ],
        )

        compact = findings_engine.render_digest(
            "compact",
            findings_path,
            CATALOG,
            "/tmp/report.txt",
            "KNOWNSTATE HEALTH",
            "knownstate health --full",
        )
        self.assertIn("Overall Status : REVIEW (Warnings Detected)", compact)
        self.assertIn("Summary Counts : 1 Passed | 0 Info | 1 Notice", compact)
        self.assertIn("1 Warnings | 0 Critical | 2 Actionable", compact)
        self.assertIn("Report         : /tmp/report.txt", compact)
        self.assertIn("CONCERNS (2)", compact)
        self.assertIn(
            "[WARN] KNOWNSTATE_SERVICE_FAILURE (health) Unit failed", compact
        )
        self.assertIn(
            "\u2192 [Level 3 \u2014 review & manual confirm] "
            "systemctl restart demo.service",
            compact,
        )
        self.assertIn(
            "\u2192 knownstate investigate KNOWNSTATE_SERVICE_FAILURE "
            "UNIT=demo.service",
            compact,
        )
        self.assertIn("Full detail: knownstate health --full", compact)

        quiet = findings_engine.render_digest(
            "quiet",
            findings_path,
            CATALOG,
            "/tmp/report.txt",
            "KNOWNSTATE HEALTH",
        )
        lines = quiet.splitlines()
        self.assertEqual(len(lines), 2)
        self.assertEqual(
            lines[0],
            "KNOWNSTATE HEALTH: REVIEW \u00b7 1 warnings, 0 critical, 2 actionable",
        )
        self.assertEqual(lines[1], "Report: /tmp/report.txt")

    def test_render_investigate_plain_english_and_placeholders(self):
        status, system, _stderr = capture(
            findings_engine.render_investigate,
            ["KNOWNSTATE_SERVICE_FAILURE", "UNIT=demo.service"],
        )
        self.assertEqual(status, 0)
        self.assertIn("Significance :", system)
        self.assertIn("In Plain English :", system)
        self.assertLess(
            system.index("Significance :"), system.index("In Plain English :")
        )
        self.assertIn("demo.service", system.split("In Plain English :", 1)[1])
        self.assertIn("systemctl status demo.service --no-pager -l", system)
        self.assertIn("journalctl -u demo.service -n 50 --no-pager", system)
        self.assertNotIn("journalctl -u --user", system)
        self.assertNotIn("{UNIT}", system)
        self.assertNotIn("{SCOPE_FLAG}", system)

        status, user, _stderr = capture(
            findings_engine.render_investigate,
            [
                "KNOWNSTATE_SERVICE_FAILURE",
                "UNIT=demo.service",
                "SCOPE_FLAG=--user",
            ],
        )
        self.assertEqual(status, 0)
        self.assertIn("systemctl --user status demo.service --no-pager -l", user)
        self.assertIn(
            "journalctl --user -u demo.service -n 50 --no-pager", user
        )
        self.assertNotIn("journalctl -u --user", user)

        status, output, _stderr = capture(
            findings_engine.render_investigate, ["KNOWNSTATE_NOT_A_REAL_ID"]
        )
        self.assertEqual(status, 1)
        self.assertIn("Unknown Finding ID", output)

        status, _output, stderr = capture(
            findings_engine.render_investigate, []
        )
        self.assertEqual(status, 2)
        self.assertIn("Usage:", stderr)

    def test_render_json_schema(self):
        findings_path = self.write_findings(
            "json.tsv",
            [
                (
                    "PASS",
                    "KNOWNSTATE_DISK_SPACE_OK",
                    "health",
                    "Disk looks fine",
                    "",
                ),
                (
                    "NOTICE",
                    "KNOWNSTATE_APT_CACHE_LARGE",
                    "health",
                    "Cache is large",
                    "",
                ),
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                ),
            ],
        )

        document = json.loads(
            findings_engine.render_json(
                findings_path,
                CATALOG,
                "/tmp/report.txt",
                "knownstate health",
                multi_module=True,
            )
        )

        self.assertEqual(document["schema_version"], "1.0")
        self.assertEqual(
            set(document),
            {
                "schema_version",
                "tool",
                "version",
                "command",
                "overall_status",
                "counts",
                "report_path",
                "modules",
                "findings",
            },
        )
        self.assertEqual(document["tool"], "knownstate")
        self.assertEqual(document["version"], findings_engine.TOOL_VERSION)
        self.assertEqual(document["command"], "knownstate health")
        self.assertEqual(
            document["overall_status"], "REVIEW (Warnings Detected)"
        )
        self.assertEqual(document["report_path"], "/tmp/report.txt")
        self.assertEqual(
            document["counts"],
            {
                "passed": 1,
                "info": 0,
                "notice": 1,
                "warn": 1,
                "critical": 0,
                "actionable": 2,
            },
        )
        self.assertEqual(
            document["modules"],
            [
                {
                    "module": "health",
                    "passed": 1,
                    "info": 0,
                    "notice": 1,
                    "warn": 1,
                    "critical": 0,
                    "actionable": 2,
                }
            ],
        )

        ranks = [
            findings_engine.SEVERITY_ORDER[item["severity"]]
            for item in document["findings"]
        ]
        self.assertEqual(ranks, sorted(ranks, reverse=True))
        self.assertEqual(
            [item["id"] for item in document["findings"]],
            [
                "KNOWNSTATE_SERVICE_FAILURE",
                "KNOWNSTATE_APT_CACHE_LARGE",
                "KNOWNSTATE_DISK_SPACE_OK",
            ],
        )

        warn = document["findings"][0]
        self.assertEqual(
            set(warn),
            {
                "timestamp",
                "module",
                "severity",
                "id",
                "title",
                "category",
                "message",
                "evidence",
                "context",
                "actionable",
                "remediation_level",
                "remediation_command",
                "investigate_command",
            },
        )
        self.assertEqual(warn["severity"], "WARN")
        self.assertEqual(warn["module"], "health")
        self.assertEqual(warn["context"], {"UNIT": "demo.service"})
        self.assertTrue(warn["actionable"])
        self.assertEqual(warn["remediation_level"], 3)
        self.assertEqual(
            warn["remediation_command"], "systemctl restart demo.service"
        )
        self.assertEqual(
            warn["investigate_command"],
            "knownstate investigate KNOWNSTATE_SERVICE_FAILURE "
            "UNIT=demo.service",
        )
        self.assertTrue(warn["title"])
        self.assertTrue(warn["category"])

        single = json.loads(
            findings_engine.render_json(
                findings_path,
                CATALOG,
                "/tmp/report.txt",
                "knownstate health",
            )
        )
        self.assertEqual(single["modules"], [])


    def test_context_preserving_investigate_commands(self):
        findings_path = self.write_findings(
            "context.tsv",
            [
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "User unit failed",
                    "UNIT=foo.service;SCOPE_FLAG=--user",
                )
            ],
        )

        document = json.loads(
            findings_engine.render_json(
                findings_path,
                CATALOG,
                "/tmp/report.txt",
                "knownstate health",
            )
        )
        expected = (
            "knownstate investigate KNOWNSTATE_SERVICE_FAILURE "
            "UNIT=foo.service SCOPE_FLAG=--user"
        )
        self.assertEqual(document["findings"][0]["investigate_command"], expected)

        digest = findings_engine.render_digest(
            "compact",
            findings_path,
            CATALOG,
            "/tmp/report.txt",
            "KNOWNSTATE HEALTH",
        )
        self.assertIn(f"\u2192 {expected}", digest)
        self.assertNotIn("{UNIT}", digest)
        self.assertNotIn("{SCOPE_FLAG}", digest)

        # Values with spaces stay a single shell-quoted argument.
        quoted = findings_engine.Finding(
            "2026-01-01 00:00:00",
            "health",
            "WARN",
            "KNOWNSTATE_SERVICE_FAILURE",
            "Unit failed",
            context={"UNIT": "my unit.service", "SCOPE_FLAG": "--user"},
        )
        command = findings_engine.investigate_command(quoted)
        self.assertEqual(
            shlex.split(command),
            [
                "knownstate",
                "investigate",
                "KNOWNSTATE_SERVICE_FAILURE",
                "UNIT=my unit.service",
                "SCOPE_FLAG=--user",
            ],
        )

    def test_digest_tier_labels_and_manual_level4(self):
        findings_path = self.write_findings(
            "tiers.tsv",
            [
                (
                    "NOTICE",
                    "KNOWNSTATE_EXPIRED_REPORTS",
                    "maintenance",
                    "Old reports",
                    "",
                ),
                (
                    "NOTICE",
                    "KNOWNSTATE_APT_CACHE_LARGE",
                    "maintenance",
                    "Cache is large",
                    "",
                ),
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=foo.service;SCOPE_FLAG=--user",
                ),
                (
                    "CRITICAL",
                    "KNOWNSTATE_RO_MOUNT_DETECTED",
                    "storage",
                    "Read-only mount",
                    "",
                ),
            ],
        )

        digest = findings_engine.render_digest(
            "compact",
            findings_path,
            CATALOG,
            "/tmp/report.txt",
            "KNOWNSTATE TEST",
        )
        self.assertIn(
            "\u2192 [Level 1] knownstate maintenance clean-reports", digest
        )
        self.assertIn(
            "\u2192 [Level 2 \u2014 preview & confirm] "
            "knownstate maintenance clean-cache",
            digest,
        )
        self.assertIn(
            "\u2192 [Level 3 \u2014 review & manual confirm] "
            "systemctl --user restart foo.service",
            digest,
        )
        self.assertIn(
            "\u2192 knownstate investigate KNOWNSTATE_SERVICE_FAILURE "
            "UNIT=foo.service SCOPE_FLAG=--user",
            digest,
        )
        self.assertIn("[Level 4 \u2014 manual guidance only]", digest)
        self.assertIn(
            "\u2192 knownstate investigate KNOWNSTATE_RO_MOUNT_DETECTED", digest
        )

    def test_resolve_info_and_list(self):
        status, output, _stderr = capture(
            findings_engine.resolve_info,
            ["KNOWNSTATE_SERVICE_FAILURE", "UNIT=foo.service", "SCOPE_FLAG=--user"],
        )
        self.assertEqual(status, 0)
        fields = dict(
            line.split("\t", 1)
            for line in output.splitlines()
            if "\t" in line
        )
        self.assertEqual(fields["finding_id"], "KNOWNSTATE_SERVICE_FAILURE")
        self.assertEqual(fields["level"], "3")
        self.assertIn("foo.service", fields["plain_english"])
        self.assertEqual(
            fields["command"], "systemctl --user restart foo.service"
        )
        self.assertEqual(
            fields["dry_run"],
            "systemctl --user status foo.service --no-pager -l",
        )
        self.assertEqual(
            fields["verify"], "systemctl --user is-active foo.service"
        )

        status, _output, stderr = capture(
            findings_engine.resolve_info, ["KNOWNSTATE_NOT_A_REAL_ID"]
        )
        self.assertEqual(status, 1)
        self.assertIn("Unknown Finding ID", stderr)
        status, _output, stderr = capture(findings_engine.resolve_info, [])
        self.assertEqual(status, 2)
        self.assertIn("Usage:", stderr)

        report = self.tmp / "overview_20260101_000000.txt"
        report.write_text(
            "\n".join(
                [
                    "PRIORITY FINDINGS",
                    "  - [WARN] KNOWNSTATE_SERVICE_FAILURE [ACTIONABLE] (health) Unit failed",
                    "  - [NOTICE] KNOWNSTATE_APT_CACHE_LARGE [ACTIONABLE] (maintenance) Cache is large",
                    "  - [CRITICAL] KNOWNSTATE_RO_MOUNT_DETECTED (storage) Read-only mount",
                    "  - [NOTICE] KNOWNSTATE_REBOOT_REQUIRED (health) Reboot required",
                    "[WARN] KNOWNSTATE_SERVICE_FAILURE [ACTIONABLE] (health)",
                    "  Resolve      : knownstate resolve KNOWNSTATE_SERVICE_FAILURE UNIT=foo.service SCOPE_FLAG=--user",
                    "",
                ]
            ),
            encoding="utf-8",
        )
        status, listing, _stderr = capture(
            findings_engine.resolve_list, [str(report), "--catalog", str(CATALOG)]
        )
        self.assertEqual(status, 0)
        self.assertIn(
            "[CRITICAL] [Level 4 \u2014 manual guidance only] "
            "KNOWNSTATE_RO_MOUNT_DETECTED",
            listing,
        )
        self.assertIn(
            "[WARN] [Level 3 \u2014 review & manual confirm] "
            "KNOWNSTATE_SERVICE_FAILURE",
            listing,
        )
        self.assertIn(
            "    knownstate resolve KNOWNSTATE_SERVICE_FAILURE "
            "UNIT=foo.service SCOPE_FLAG=--user",
            listing,
        )
        self.assertIn(
            "[NOTICE] [Level 2 \u2014 preview & confirm] "
            "KNOWNSTATE_APT_CACHE_LARGE",
            listing,
        )
        self.assertIn(
            "[NOTICE] [Manual review] KNOWNSTATE_REBOOT_REQUIRED", listing
        )
        self.assertLess(
            listing.index("KNOWNSTATE_RO_MOUNT_DETECTED"),
            listing.index("KNOWNSTATE_SERVICE_FAILURE"),
        )
        self.assertLess(
            listing.index("KNOWNSTATE_SERVICE_FAILURE"),
            listing.index("KNOWNSTATE_APT_CACHE_LARGE"),
        )
        status, _output, stderr = capture(
            findings_engine.resolve_list, [str(self.tmp / "missing.txt")]
        )
        self.assertEqual(status, 1)
        self.assertIn("Overview report not found", stderr)


class ReportRetentionTests(EngineTestCase):
    def write_report(self, directory, name, mtime=None):
        path = Path(directory) / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("report\n", encoding="utf-8")
        if mtime is not None:
            os.utime(path, (mtime, mtime))
        return path

    def today_start(self):
        now = time.localtime()
        return time.mktime(
            (now.tm_year, now.tm_mon, now.tm_mday, 0, 0, 0, 0, 0, -1)
        )

    def test_age_cutoff_and_zero_day(self):
        reports = self.tmp / "age-reports"
        midnight = self.today_start()
        old = self.write_report(
            reports, "health_20251101_000000.txt", midnight - (40 * 86400)
        )
        self.write_report(reports, "health_20260101_000000.txt", midnight - 3600)
        self.write_report(reports, "health_20260102_000000.txt", midnight + 60)

        eligible = report_retention.collect_eligible(
            reports, ("health",), 30, {}, {}
        )
        self.assertEqual(eligible, [old])

        # REPORT_RETENTION_DAYS=0 comes from settings and keeps today's report.
        zero_dir = self.tmp / "zero-reports"
        zero_old = self.write_report(
            zero_dir, "health_20251101_000000.txt", midnight - 86400
        )
        zero_today = self.write_report(
            zero_dir, "health_20260102_000000.txt", midnight + 60
        )
        settings = self.tmp / "zero-settings.conf"
        settings.write_text("REPORT_RETENTION_DAYS=0\n", encoding="utf-8")
        values, warnings = report_retention.load_settings(settings)
        self.assertEqual(values, {"REPORT_RETENTION_DAYS": 0})
        self.assertEqual(warnings, [])
        removed, failed = report_retention.prune_type(
            zero_dir, "health", settings_path=settings, quiet=True
        )
        self.assertEqual((removed, failed), (1, 0))
        self.assertFalse(zero_old.exists())
        self.assertTrue(zero_today.exists())

    def test_per_type_count_cap_and_zero_disables(self):
        reports = self.tmp / "count-reports"
        for index in range(5):
            self.write_report(
                reports, f"health_2026010{index + 1}_000000.txt"
            )
        for index in range(3):
            self.write_report(reports, f"boot_2026010{index + 1}_000000.txt")

        settings = self.tmp / "count-settings.conf"
        settings.write_text(
            "MAX_REPORTS_HEALTH=2\nREPORT_RETENTION_DAYS=30\n",
            encoding="utf-8",
        )
        values, warnings = report_retention.load_settings(settings)
        self.assertEqual(warnings, [])
        self.assertEqual(values["MAX_REPORTS_HEALTH"], 2)

        eligible = report_retention.collect_eligible(
            reports, ("health", "boot"), 30, {}, values
        )
        self.assertEqual(
            [path.name for path in eligible],
            [
                "health_20260101_000000.txt",
                "health_20260102_000000.txt",
                "health_20260103_000000.txt",
            ],
        )

        values["MAX_REPORTS_HEALTH"] = 0
        disabled = report_retention.collect_eligible(
            reports, ("health", "boot"), 30, {}, values
        )
        self.assertEqual(disabled, [])

        # A per-type override passed to the engine wins over settings.
        override = report_retention.collect_eligible(
            reports, ("health",), 30, {"health": 1}, values
        )
        self.assertEqual(len(override), 4)

    def test_paired_txt_csv_stem_deletion(self):
        reports = self.tmp / "paired-reports"
        old_txt = self.write_report(reports, "health_20260101_000000.txt")
        old_csv = self.write_report(reports, "health_20260101_000000.csv")
        new_txt = self.write_report(reports, "health_20260102_000000.txt")
        new_csv = self.write_report(reports, "health_20260102_000000.csv")
        other = self.write_report(reports, "overview_notes.txt")

        eligible = report_retention.collect_eligible(
            reports, ("health",), 30, {"health": 1}, {}
        )
        self.assertEqual(
            eligible,
            sorted([old_txt, old_csv], key=lambda path: path.name),
        )
        removed, failed = report_retention.remove_files(eligible, quiet=True)
        self.assertEqual((removed, failed), (2, 0))
        self.assertFalse(old_txt.exists())
        self.assertFalse(old_csv.exists())
        self.assertTrue(new_txt.exists())
        self.assertTrue(new_csv.exists())
        self.assertTrue(other.exists())

        # Age eligibility requires every file in the paired stem to be old.
        midnight = self.today_start()
        age_dir = self.tmp / "paired-age"
        old_part = self.write_report(
            age_dir, "health_20251101_000000.txt", midnight - (40 * 86400)
        )
        fresh_part = self.write_report(
            age_dir, "health_20251101_000000.csv", midnight + 60
        )
        self.assertEqual(
            report_retention.collect_eligible(age_dir, ("health",), 30, {}, {}),
            [],
        )
        os.utime(fresh_part, (midnight - (40 * 86400), midnight - (40 * 86400)))
        both_old = report_retention.collect_eligible(
            age_dir, ("health",), 30, {}, {}
        )
        self.assertEqual(
            both_old, sorted([old_part, fresh_part], key=lambda path: path.name)
        )

    def test_inline_comment_stripping(self):
        cases = {
            "10 # keep ten": "10",
            '"10" # keep ten': '"10"',
            "'10' # keep ten": "'10'",
            "'10 # keep' # drop": "'10 # keep'",
            '"10 # keep" # drop': '"10 # keep"',
            "  # full comment": "",
            "10": "10",
        }
        for raw, expected in cases.items():
            self.assertEqual(
                report_retention.strip_inline_comment(raw), expected, raw
            )

        settings = self.tmp / "comment-settings.conf"
        settings.write_text(
            "\n".join(
                [
                    "# leading comment",
                    "MAX_REPORTS_HEALTH=10 # keep ten",
                    'REPORT_RETENTION_DAYS="7" # one week',
                    "MAX_REPORTS_BOOT=3 # three boots",
                    "MAX_REPORTS_NETWORK=not-a-number # invalid",
                    "",
                ]
            ),
            encoding="utf-8",
        )
        values, warnings = report_retention.load_settings(settings)
        self.assertEqual(
            values,
            {
                "MAX_REPORTS_HEALTH": 10,
                "REPORT_RETENTION_DAYS": 7,
                "MAX_REPORTS_BOOT": 3,
            },
        )
        self.assertEqual(len(warnings), 1)
        self.assertIn("MAX_REPORTS_NETWORK", warnings[0])

    def test_local_conf_overrides_settings(self):
        config_dir = self.tmp / "retention-config"
        config_dir.mkdir()
        settings = config_dir / "settings.conf"
        settings.write_text(
            "MAX_REPORTS_HEALTH=10\nREPORT_RETENTION_DAYS=30\n",
            encoding="utf-8",
        )
        local = config_dir / "local.conf"
        local.write_text(
            "MAX_REPORTS_HEALTH=2 # host preference\nREPORT_RETENTION_DAYS=0\n",
            encoding="utf-8",
        )
        values, warnings = report_retention.load_settings(settings)
        self.assertEqual(warnings, [])
        self.assertEqual(
            values, {"MAX_REPORTS_HEALTH": 2, "REPORT_RETENTION_DAYS": 0}
        )


class NotifyEngineTests(EngineTestCase):
    def test_first_run_baseline_and_recurring_suppression(self):
        findings = self.write_findings(
            "notify.tsv",
            [
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                )
            ],
        )
        state_dir = self.tmp / "notify-state"

        status, first, _stderr = capture(
            notify_engine.notify_report,
            "health",
            findings,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=state_dir,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn("TITLE=Knownstate Health \u2014 REVIEW", first)
        self.assertIn("URGENCY=normal", first)
        self.assertIn("First report \u2014 baseline established.", first)
        self.assertIn("New concerns (1):", first)
        self.assertIn("[WARN] (health) Unit failed", first)
        self.assertIn("Report: /tmp/health_report.txt", first)

        state_file = state_dir / "health.json"
        self.assertTrue(state_file.is_file())
        state = json.loads(state_file.read_text(encoding="utf-8"))
        self.assertEqual(len(state["signatures"]), 1)

        status, second, _stderr = capture(
            notify_engine.notify_report,
            "health",
            findings,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=state_dir,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn("No new concerns.", second)
        self.assertNotIn("New concerns (", second)
        self.assertNotIn("First report", second)
        self.assertIn("URGENCY=normal", second)

    def test_new_finding_reporting_and_urgency(self):
        self.assertEqual(
            notify_engine.notification_urgency({"CRITICAL": 1, "WARN": 4}),
            "critical",
        )
        self.assertEqual(
            notify_engine.notification_urgency({"CRITICAL": 0, "WARN": 1}),
            "normal",
        )
        self.assertEqual(
            notify_engine.notification_urgency(
                {"CRITICAL": 0, "WARN": 0, "NOTICE": 2}
            ),
            "low",
        )
        self.assertEqual(notify_engine.notification_urgency({}), "low")

        state_dir = self.tmp / "notify-new"
        baseline = self.write_findings(
            "baseline.tsv",
            [
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                )
            ],
        )
        status, first, _stderr = capture(
            notify_engine.notify_report,
            "health",
            baseline,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=state_dir,
            deliver=False,
        )
        self.assertEqual(status, 0)
        self.assertEqual(first, "")
        self.assertTrue((state_dir / "health.json").is_file())

        with_new = self.write_findings(
            "with-new.tsv",
            [
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                ),
                (
                    "CRITICAL",
                    "KNOWNSTATE_DISK_SPACE_CRITICAL",
                    "health",
                    "Root disk is full",
                    "use=98%",
                ),
            ],
        )
        status, second, _stderr = capture(
            notify_engine.notify_report,
            "health",
            with_new,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=state_dir,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn("URGENCY=critical", second)
        self.assertIn("TITLE=Knownstate Health \u2014 CRITICAL", second)
        self.assertIn("New concerns (1):", second)
        self.assertIn(
            "[CRITICAL] (health) Root disk is full", second
        )
        self.assertNotIn("[WARN] (health) Unit failed", second)

        # An empty baseline followed by a WARN-only report maps to normal.
        warn_state = self.tmp / "notify-warn"
        empty = self.write_findings("empty.tsv", [])
        capture(
            notify_engine.notify_report,
            "health",
            empty,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=warn_state,
            deliver=False,
        )
        warn_findings = self.write_findings(
            "warn-only.tsv",
            [
                (
                    "WARN",
                    "KNOWNSTATE_SERVICE_FAILURE",
                    "health",
                    "Unit failed",
                    "UNIT=demo.service",
                )
            ],
        )
        status, warn_output, _stderr = capture(
            notify_engine.notify_report,
            "health",
            warn_findings,
            "/tmp/health_report.txt",
            catalog_path=CATALOG,
            state_dir=warn_state,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn("URGENCY=normal", warn_output)
        self.assertIn("New concerns (1):", warn_output)

    def test_duplicate_payload_summary(self):
        state_dir = self.tmp / "notify-duplicates"
        groups = [
            {"sha256": "a" * 64, "size": 1024},
            {"sha256": "b" * 64, "size": 2048},
        ]
        status, first, _stderr = capture(
            notify_engine.notify_duplicates,
            groups,
            "/tmp/duplicates.csv",
            total_files=4,
            recoverable_bytes=3072,
            state_dir=state_dir,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn(
            "TITLE=Knownstate Duplicate Scan \u2014 REVIEW", first
        )
        self.assertIn("URGENCY=normal", first)
        self.assertIn(
            "Groups 2 \u00b7 Files 4 \u00b7 Recoverable 3.00 KiB", first
        )
        self.assertIn("First report \u2014 baseline established.", first)
        self.assertIn("New duplicate groups: 2", first)
        self.assertIn("Report: /tmp/duplicates.csv", first)

        state_file = state_dir / "duplicates.json"
        state = json.loads(state_file.read_text(encoding="utf-8"))
        self.assertEqual(len(state["signatures"]), 2)

        status, second, _stderr = capture(
            notify_engine.notify_duplicates,
            groups,
            "/tmp/duplicates.csv",
            total_files=4,
            recoverable_bytes=3072,
            state_dir=state_dir,
            deliver=True,
            dry_run=True,
        )
        self.assertEqual(status, 0)
        self.assertIn("No new duplicate groups.", second)
        self.assertNotIn("First report", second)
        self.assertIn("URGENCY=low", second)


class TimerEngineTests(EngineTestCase):
    def test_interval_mapping_and_invalid_rejection(self):
        with mock.patch.object(timer_engine.shutil, "which", return_value=None):
            expected = {
                "hourly": "*-*-* *:00:00",
                "daily": "*-*-* 06:00:00",
                "weekly": "Mon *-*-* 06:00:00",
                "monthly": "*-*-01 06:00:00",
                "OnCalendar=daily": "*-*-* 06:00:00",
                "OnCalendar=*-*-* 03:30:00": "*-*-* 03:30:00",
                "Mon *-*-* 04:15:00": "Mon *-*-* 04:15:00",
            }
            for raw, mapped in expected.items():
                self.assertEqual(
                    timer_engine.normalize_interval(raw), mapped, raw
                )

            for raw in ("", "   ", "every-week", "OnCalendar=", "daily\nweekly"):
                with self.assertRaises(timer_engine.IntervalError, msg=raw):
                    timer_engine.normalize_interval(raw)

            self.assertEqual(timer_engine.validate_report("health"), "health")
            with self.assertRaises(timer_engine.IntervalError):
                timer_engine.validate_report("not-a-report")

            with mock.patch.object(
                sys,
                "argv",
                ["timer_engine.py", "to-oncalendar", "every-week"],
            ):
                status, _stdout, stderr = capture(timer_engine.main)
        self.assertEqual(status, 2)
        self.assertIn("ERROR:", stderr)

    def test_unit_rendering_home_and_relocated_root(self):
        home = "/home/tester"
        service = timer_engine.render_service(
            "health", f"{home}/Knownstate", home
        )
        self.assertIn(
            'ExecStart="%h/Knownstate/knownstate" health --quiet', service
        )
        self.assertNotIn(home, service)
        self.assertIn("Description=Knownstate scheduled health report", service)
        self.assertIn("Type=oneshot", service)

        relocated = timer_engine.render_service(
            "overview", "/opt/KustomKnownstate", home
        )
        self.assertIn(
            'ExecStart="/opt/KustomKnownstate/knownstate" overview --quiet',
            relocated,
        )
        self.assertNotIn("%h", relocated)

        maintenance = timer_engine.render_service(
            "maintenance", f"{home}/Knownstate", home
        )
        self.assertIn("maintenance audit --quiet", maintenance)

        timer = timer_engine.render_timer(
            "health", timer_engine.normalize_interval("daily")
        )
        self.assertIn("OnCalendar=*-*-* 06:00:00", timer)
        self.assertIn("Persistent=true", timer)
        self.assertIn("Unit=knownstate-report-health.service", timer)
        self.assertIn("WantedBy=timers.target", timer)

    def test_set_notify_updates_local_conf_atomically(self):
        config_dir = self.tmp / "timer-config"
        config_dir.mkdir()
        settings = config_dir / "settings.conf"
        original_settings = (
            "TIMER_NOTIFY_ENABLED=false\nREPORT_RETENTION_DAYS=30\n"
        )
        settings.write_text(original_settings, encoding="utf-8")

        status, stdout, stderr = capture(
            timer_engine.set_notify, str(settings), "on"
        )
        self.assertEqual(status, 0, stderr)
        self.assertEqual(stdout, "true\n")
        self.assertEqual(settings.read_text(encoding="utf-8"), original_settings)

        local = config_dir / "local.conf"
        self.assertTrue(local.is_file())
        local_text = local.read_text(encoding="utf-8")
        self.assertIn("# Local host overrides", local_text)
        self.assertIn("TIMER_NOTIFY_ENABLED=true\n", local_text)
        self.assertEqual(
            sorted(path.name for path in config_dir.iterdir()),
            ["local.conf", "settings.conf"],
        )

        status, stdout, _stderr = capture(
            timer_engine.set_notify, str(settings), "off"
        )
        self.assertEqual(status, 0)
        self.assertEqual(stdout, "false\n")
        local_text = local.read_text(encoding="utf-8")
        self.assertEqual(local_text.count("TIMER_NOTIFY_ENABLED="), 1)
        self.assertIn("TIMER_NOTIFY_ENABLED=false\n", local_text)
        self.assertEqual(settings.read_text(encoding="utf-8"), original_settings)

        # Existing local.conf content is preserved while the key is replaced.
        local.write_text(
            'ALLOWED_EXTERNAL_PORTS="5353"\nTIMER_NOTIFY_ENABLED=false\n',
            encoding="utf-8",
        )
        os.chmod(local, 0o600)
        status, _stdout, _stderr = capture(
            timer_engine.set_notify, str(settings), "on"
        )
        self.assertEqual(status, 0)
        local_text = local.read_text(encoding="utf-8")
        self.assertIn('ALLOWED_EXTERNAL_PORTS="5353"\n', local_text)
        self.assertIn("TIMER_NOTIFY_ENABLED=true\n", local_text)
        self.assertEqual(local_text.count("TIMER_NOTIFY_ENABLED="), 1)
        self.assertEqual(stat.S_IMODE(local.stat().st_mode), 0o600)
        self.assertEqual(settings.read_text(encoding="utf-8"), original_settings)

        status, _stdout, stderr = capture(
            timer_engine.set_notify, str(settings), "maybe"
        )
        self.assertEqual(status, 2)
        self.assertIn("notify value must be 'on' or 'off'", stderr)
        self.assertEqual(local.read_text(encoding="utf-8"), local_text)

        # A failed atomic replace keeps the old file and removes the temp file.
        with mock.patch.object(
            timer_engine.os, "replace", side_effect=OSError("simulated")
        ):
            status, _stdout, stderr = capture(
                timer_engine.set_notify, str(settings), "off"
            )
        self.assertEqual(status, 1)
        self.assertIn("unable to update", stderr)
        self.assertEqual(local.read_text(encoding="utf-8"), local_text)
        self.assertEqual(
            sorted(path.name for path in config_dir.iterdir()),
            ["local.conf", "settings.conf"],
        )
        self.assertEqual(settings.read_text(encoding="utf-8"), original_settings)


class BaselineDriftTests(EngineTestCase):
    def snapshot(
        self,
        timestamp,
        disk=50,
        journal=100,
        failed=(),
        kernel="6.0.0",
        deb_count=100,
    ):
        return {
            "timestamp": timestamp,
            "kernel": kernel,
            "disk_pct": disk,
            "inode_pct": 10,
            "mem_pct": 20,
            "swap_pct": 0,
            "journal_mb": journal,
            "deb_count": deb_count,
            "failed_units": list(failed),
        }

    def read_findings(self, path):
        rows = []
        if not path.is_file():
            return rows
        for line in path.read_text(encoding="utf-8").splitlines():
            if not line:
                continue
            parts = line.split("\t")
            while len(parts) < 7:
                parts.append("")
            rows.append(parts[:7])
        return rows

    def test_snapshot_history_cap(self):
        path = self.tmp / "history" / "baseline_history.json"
        for index in range(baseline_engine.MAX_HISTORY + 5):
            baseline_engine.save_snapshot({"timestamp": str(index)}, path)

        history = baseline_engine.load_history(path)
        self.assertEqual(len(history), baseline_engine.MAX_HISTORY)
        self.assertEqual(history[0]["timestamp"], "5")
        self.assertEqual(history[-1]["timestamp"], "54")
        self.assertEqual(
            [item.name for item in path.parent.iterdir()],
            ["baseline_history.json"],
        )

    def test_delta_alerts_disk_journal_failed_units(self):
        findings_path = self.tmp / "trend_findings.tsv"
        findings_path.write_text("", encoding="utf-8")
        base = self.snapshot("2026-01-01 00:00:00")
        grown = self.snapshot(
            "2026-01-02 00:00:00",
            disk=58,
            journal=260,
            failed=["user:demo.service"],
        )

        with mock.patch.object(
            baseline_engine,
            "collect_metrics",
            side_effect=[base, grown, grown],
        ):
            first_output, _stdout, _stderr = capture(
                baseline_engine.analyze_and_record,
                findings_path,
                persist=True,
            )
            self.assertIn("Initial baseline snapshot recorded", first_output)
            history_path = (
                self.tmp / "snapshots" / "baseline_history.json"
            )
            self.assertTrue(history_path.is_file())

            second_output, _stdout, _stderr = capture(
                baseline_engine.analyze_and_record,
                findings_path,
                persist=True,
            )
            self.assertIn(
                "Root disk usage jumped by +8% since last baseline.",
                second_output,
            )
            self.assertIn(
                "Systemd journal grew by +160 MB since last baseline.",
                second_output,
            )
            self.assertIn(
                "New failed unit(s) since last baseline: user:demo.service",
                second_output,
            )

            third_output, _stdout, _stderr = capture(
                baseline_engine.analyze_and_record,
                findings_path,
                persist=True,
            )
            self.assertIn(
                "System metrics are stable compared to previous baseline.",
                third_output,
            )

        rows = self.read_findings(findings_path)
        finding_ids = [row[3] for row in rows]
        self.assertIn("KNOWNSTATE_TREND_STABLE", finding_ids)
        self.assertIn("KNOWNSTATE_TREND_DISK_SPIKE", finding_ids)
        self.assertIn("KNOWNSTATE_TREND_JOURNAL_SPIKE", finding_ids)
        self.assertIn("KNOWNSTATE_TREND_NEW_FAILURES", finding_ids)
        severities = {row[3]: row[2] for row in rows}
        self.assertEqual(severities["KNOWNSTATE_TREND_DISK_SPIKE"], "WARN")
        self.assertEqual(severities["KNOWNSTATE_TREND_JOURNAL_SPIKE"], "NOTICE")
        self.assertEqual(severities["KNOWNSTATE_TREND_NEW_FAILURES"], "WARN")
        self.assertEqual(severities["KNOWNSTATE_TREND_STABLE"], "PASS")
        self.assertEqual(len(baseline_engine.load_history()), 3)

    def test_drift_detection_deb_snap_unit_cron(self):
        findings_path = self.tmp / "drift_findings.tsv"
        findings_path.write_text("", encoding="utf-8")
        first = {
            "timestamp": "2026-01-01 00:00:00",
            "deb": {"pkg-a": "1.0", "pkg-b": "2.0"},
            "snap": {"firefox": "1 (rev 1)", "old": "1 (rev 1)"},
            "enabled_units": ["ssh.service"],
            "cron": {"user_crontab": "aaa"},
        }
        second = {
            "timestamp": "2026-01-02 00:00:00",
            "deb": {"pkg-a": "1.1", "pkg-c": "3.0"},
            "snap": {"firefox": "2 (rev 2)", "code": "3 (rev 3)"},
            "enabled_units": [
                "ssh.service",
                "user:knownstate-report-health.timer",
            ],
            "cron": {"user_crontab": "bbb"},
        }
        third = dict(second)

        with mock.patch.object(
            drift_engine, "collect_state", side_effect=[first, second, third]
        ):
            baseline_output, _stdout, _stderr = capture(
                drift_engine.analyze_drift, findings_path, update_baseline=True
            )
            self.assertIn(
                "Initial software & persistence baseline recorded",
                baseline_output,
            )
            baseline_path = (
                self.tmp / "snapshots" / "software_baseline.json"
            )
            self.assertTrue(baseline_path.is_file())

            changed_output, _stdout, _stderr = capture(
                drift_engine.analyze_drift, findings_path, update_baseline=True
            )
            self.assertIn("[DEB Updated] pkg-a: 1.0 -> 1.1", changed_output)
            self.assertIn("[DEB Added] pkg-c (3.0)", changed_output)
            self.assertIn("[DEB Removed] pkg-b (2.0)", changed_output)
            self.assertIn(
                "[Snap Updated] firefox: 1 (rev 1) -> 2 (rev 2)",
                changed_output,
            )
            self.assertIn("[Snap Added] code (3 (rev 3))", changed_output)
            self.assertIn("[Snap Removed] old (1 (rev 1))", changed_output)
            self.assertIn(
                "[Enabled Units Added] user:knownstate-report-health.timer",
                changed_output,
            )
            self.assertIn("[Cron] Scheduled cron configuration changed", changed_output)
            self.assertEqual(
                json.loads(baseline_path.read_text(encoding="utf-8"))[
                    "timestamp"
                ],
                "2026-01-02 00:00:00",
            )

            stable_output, _stdout, _stderr = capture(
                drift_engine.analyze_drift, findings_path, update_baseline=True
            )
            self.assertIn(
                "No package, service, or cron changes detected", stable_output
            )

        rows = self.read_findings(findings_path)
        finding_ids = [row[3] for row in rows]
        self.assertEqual(rows[0][3], "KNOWNSTATE_DRIFT_NONE")
        self.assertIn("KNOWNSTATE_DRIFT_DETECTED", finding_ids)
        detected = next(
            row for row in rows if row[3] == "KNOWNSTATE_DRIFT_DETECTED"
        )
        self.assertEqual(detected[2], "NOTICE")
        self.assertEqual(finding_ids[-1], "KNOWNSTATE_DRIFT_NONE")

    def test_security_group_and_config_drift(self):
        base = {
            "timestamp": "2026-01-01 00:00:00",
            "groups": {"sudo": ["alice"]},
            "configs": {"/etc/fstab": "hash-one"},
        }
        changed = {
            "timestamp": "2026-01-02 00:00:00",
            "groups": {"sudo": ["alice", "bob"]},
            "configs": {"/etc/fstab": "hash-two"},
        }

        with mock.patch.object(
            drift_engine,
            "collect_security_state",
            side_effect=[base, changed, base],
        ):
            output = drift_engine.analyze_security_state()
            self.assertIn("KNOWNSTATE_SECURITY_GROUPS_BASELINE", output)
            self.assertIn("KNOWNSTATE_SECURITY_CONFIG_BASELINE", output)
            baseline_path = (
                self.tmp / "snapshots" / "security_baseline.json"
            )
            self.assertTrue(baseline_path.is_file())

            drift_output = drift_engine.analyze_security_state()
            self.assertIn(
                "WARN\tKNOWNSTATE_SECURITY_GROUP_DRIFT\t"
                "Privileged group membership changed since baseline\t"
                "sudo added: bob",
                drift_output,
            )
            self.assertIn(
                "WARN\tKNOWNSTATE_SECURITY_CONFIG_DRIFT\t"
                "Critical configuration checksums changed since baseline\t"
                "changed or unreadable: /etc/fstab",
                drift_output,
            )

            restored_output = drift_engine.analyze_security_state()
            self.assertIn(
                "PASS\tKNOWNSTATE_SECURITY_GROUPS_OK", restored_output
            )
            self.assertIn(
                "PASS\tKNOWNSTATE_SECURITY_CONFIG_OK", restored_output
            )

    def test_get_dir_mb_uses_du_and_falls_back(self):
        journal = self.tmp / "journal"
        journal.mkdir()
        (journal / "big.log").write_bytes(b"x" * (2 * 1024 * 1024))

        with mock.patch.object(
            baseline_engine.shutil, "which", return_value="/usr/bin/du"
        ), mock.patch.object(
            baseline_engine, "run_cmd", return_value="42\t/var/log/journal"
        ) as run_cmd:
            self.assertEqual(baseline_engine.get_dir_mb(str(journal)), 42)
            run_cmd.assert_called_once_with(["du", "-sm", str(journal)])

        with mock.patch.object(
            baseline_engine.shutil, "which", return_value=None
        ):
            self.assertEqual(baseline_engine.get_dir_mb(str(journal)), 2)
        self.assertEqual(baseline_engine.get_dir_mb(str(self.tmp / "missing")), 0)

    def test_failed_units_share_system_and_user_parsing(self):
        with mock.patch.object(
            baseline_engine.shutil, "which", return_value="/bin/systemctl"
        ), mock.patch.object(
            baseline_engine,
            "run_cmd",
            side_effect=[
                "foo.service loaded failed\nbar.service loaded failed\n",
                "user-job.service loaded failed\n",
            ],
        ) as run_cmd:
            self.assertEqual(
                baseline_engine.collect_failed_units(),
                ["bar.service", "foo.service", "user:user-job.service"],
            )
            self.assertEqual(
                run_cmd.call_args_list[0].args[0],
                ["systemctl", "--failed", "--no-legend", "--plain"],
            )
            self.assertEqual(
                run_cmd.call_args_list[1].args[0],
                [
                    "systemctl",
                    "--user",
                    "--failed",
                    "--no-legend",
                    "--plain",
                ],
            )

    def test_network_listener_drift_baseline_and_new_listener(self):
        base = "\n".join(
            [
                'tcp LISTEN 0 4096 0.0.0.0:22 0.0.0.0:* users:(("sshd",pid=1,fd=3))',
                'udp UNCONN 0 0 127.0.0.53%lo:53 0.0.0.0:* users:(("resolved",pid=2,fd=4))',
                'tcp LISTEN 0 4096 [::]:8080 [::]:* users:(("nginx",pid=3,fd=5))',
                'tcp LISTEN 0 4096 [fe80::1%eth0]:5353 [::]:* users:(("avahi",pid=4,fd=6))',
                'tcp LISTEN 0 4096 [::ffff:127.0.0.1]:2222 [::]:* users:(("local",pid=5,fd=7))',
            ]
        )
        first = drift_engine.analyze_network_listeners(base)
        self.assertIn("KNOWNSTATE_NET_LISTENERS_BASELINE", first)
        baseline = self.tmp / "snapshots" / "network_baseline.json"
        payload = json.loads(baseline.read_text(encoding="utf-8"))
        self.assertIn("tcp/22 0.0.0.0 [sshd]", payload["listeners"])
        self.assertIn("tcp/8080 :: [nginx]", payload["listeners"])
        self.assertIn("tcp/5353 fe80::1 [avahi]", payload["listeners"])
        self.assertNotIn("udp/53", first)
        self.assertNotIn("tcp/2222", first)

        added = base + '\ntcp LISTEN 0 4096 0.0.0.0:9999 0.0.0.0:* users:(("nc",pid=7,fd=8))'
        second = drift_engine.analyze_network_listeners(added)
        self.assertIn("NOTICE\tKNOWNSTATE_NET_NEW_LISTENER", second)
        self.assertIn("tcp/9999 0.0.0.0 [nc]", second)

        third = drift_engine.analyze_network_listeners(added)
        self.assertIn("PASS\tKNOWNSTATE_NET_LISTENERS_OK", third)
        self.assertNotIn("KNOWNSTATE_NET_NEW_LISTENER", third)

    def test_autostart_and_user_timers_are_collected_and_drifted(self):
        home = self.tmp / "home"
        autostart = home / ".config" / "autostart"
        user_units = home / ".config" / "systemd" / "user"
        autostart.mkdir(parents=True)
        user_units.mkdir(parents=True)
        desktop = autostart / "helper.desktop"
        desktop.write_text("[Desktop Entry]\nExec=helper\n", encoding="utf-8")
        (user_units / "demo.timer").write_text("[Unit]\n", encoding="utf-8")

        with mock.patch.dict(os.environ, {"HOME": str(home)}), mock.patch.object(
            drift_engine.shutil, "which", return_value=None
        ):
            self.assertEqual(
                drift_engine.collect_autostart(),
                {
                    "helper.desktop": hashlib.sha256(
                        desktop.read_bytes()
                    ).hexdigest()[:16]
                },
            )
            self.assertEqual(drift_engine.collect_user_timers(), ["demo.timer"])

        with mock.patch.dict(os.environ, {"HOME": str(home)}), mock.patch.object(
            drift_engine.shutil, "which", return_value="/bin/systemctl"
        ), mock.patch.object(
            drift_engine,
            "run_cmd",
            return_value="0 0 0 0 list-timer.timer list-timer.service",
        ):
            self.assertEqual(
                drift_engine.collect_user_timers(),
                ["demo.timer", "list-timer.timer"],
            )

        first = {
            "timestamp": "2026-01-01 00:00:00",
            "deb": {},
            "snap": {},
            "enabled_units": [],
            "cron": {},
            "autostart": {"helper.desktop": "oldhash"},
            "user_timers": ["demo.timer"],
        }
        second = {
            "timestamp": "2026-01-02 00:00:00",
            "deb": {},
            "snap": {},
            "enabled_units": [],
            "cron": {},
            "autostart": {"helper.desktop": "newhash", "new.desktop": "hash"},
            "user_timers": ["demo.timer", "new.timer"],
        }
        with mock.patch.object(
            drift_engine, "collect_state", side_effect=[first, second]
        ):
            capture(drift_engine.analyze_drift, None, update_baseline=True)
            changed_output, _stdout, _stderr = capture(
                drift_engine.analyze_drift, None, update_baseline=True
            )
        self.assertIn(
            "[Autostart Updated] helper.desktop: oldhash -> newhash",
            changed_output,
        )
        self.assertIn("[Autostart Added] new.desktop (hash)", changed_output)
        self.assertIn("[User Timers Added] new.timer", changed_output)

    def test_atomic_writes_under_snapshot_dir(self):
        snapshot_dir = self.tmp / "snapshots"
        self.assertEqual(
            baseline_engine.snapshot_file(),
            snapshot_dir / "baseline_history.json",
        )
        self.assertEqual(
            drift_engine.baseline_file(),
            snapshot_dir / "software_baseline.json",
        )
        self.assertEqual(
            drift_engine.security_baseline_file(),
            snapshot_dir / "security_baseline.json",
        )

        baseline_path = baseline_engine.snapshot_file()
        baseline_path.parent.mkdir(parents=True, exist_ok=True)
        baseline_path.write_text('[{"sentinel": true}]', encoding="utf-8")

        with mock.patch.object(
            baseline_engine.os, "replace", side_effect=OSError("simulated")
        ):
            with self.assertRaises(OSError):
                baseline_engine.save_snapshot({"timestamp": "now"})
        self.assertEqual(
            json.loads(baseline_path.read_text(encoding="utf-8")),
            [{"sentinel": True}],
        )
        self.assertEqual(
            [path.name for path in baseline_path.parent.iterdir()],
            ["baseline_history.json"],
        )

        drift_path = drift_engine.baseline_file()
        drift_path.write_text('{"sentinel": true}', encoding="utf-8")
        with mock.patch.object(
            drift_engine.os, "replace", side_effect=OSError("simulated")
        ):
            with self.assertRaises(OSError):
                drift_engine.write_json_atomic(drift_path, {"timestamp": "now"})
        self.assertEqual(
            json.loads(drift_path.read_text(encoding="utf-8")),
            {"sentinel": True},
        )
        self.assertEqual(
            sorted(path.name for path in drift_path.parent.iterdir()),
            ["baseline_history.json", "software_baseline.json"],
        )

        drift_engine.write_json_atomic(drift_path, {"timestamp": "updated"})
        self.assertEqual(
            json.loads(drift_path.read_text(encoding="utf-8")),
            {"timestamp": "updated"},
        )
        self.assertEqual(
            sorted(path.name for path in drift_path.parent.iterdir()),
            ["baseline_history.json", "software_baseline.json"],
        )


class DuplicateScanTests(EngineTestCase):
    def load_scanner(self):
        path = ROOT / "modules" / "storage" / "duplicate_scan.py"
        spec = importlib.util.spec_from_file_location("duplicate_scan", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def test_prefix_hash_filters_before_full_sha256(self):
        scanner = self.load_scanner()
        self.assertEqual(scanner.PREFIX_HASH_SIZE, 4096)

        scan_dir = self.tmp / "scan"
        scan_dir.mkdir()
        size = scanner.PREFIX_HASH_SIZE + 8
        shared_a = b"A" * scanner.PREFIX_HASH_SIZE + b"tail-one"
        shared_b = b"B" * scanner.PREFIX_HASH_SIZE + b"tail-two"
        tail_one = b"D" * scanner.PREFIX_HASH_SIZE + b"tail-one"
        tail_two = b"D" * scanner.PREFIX_HASH_SIZE + b"tail-two"
        (scan_dir / "same-a.bin").write_bytes(shared_a)
        (scan_dir / "same-b.bin").write_bytes(shared_a)
        (scan_dir / "prefix-a.bin").write_bytes(shared_b)
        (scan_dir / "prefix-b.bin").write_bytes(
            b"C" * scanner.PREFIX_HASH_SIZE + b"tail-two"
        )
        (scan_dir / "tail-a.bin").write_bytes(tail_one)
        (scan_dir / "tail-b.bin").write_bytes(tail_two)
        self.assertEqual(scanner.calculate_prefix_sha256(scan_dir / "same-a.bin"), hashlib.sha256(shared_a[:4096]).hexdigest())

        files_by_size, scanned, skipped = scanner.discover_files(scan_dir, 0)
        self.assertEqual(scanned, 6)
        self.assertEqual(skipped, 0)
        self.assertEqual(len(files_by_size[size]), 6)

        with mock.patch.object(
            scanner, "calculate_sha256", wraps=scanner.calculate_sha256
        ) as full_hash:
            groups, candidates, hashed, hash_skips = scanner.identify_duplicates(
                files_by_size
            )

        self.assertEqual(len(groups), 1)
        self.assertEqual(
            sorted(path.name for path in groups[0]["files"]),
            ["same-a.bin", "same-b.bin"],
        )
        self.assertEqual(groups[0]["sha256"], hashlib.sha256(shared_a).hexdigest())
        self.assertEqual(candidates, 6)
        self.assertEqual(hashed, 4)
        self.assertEqual(full_hash.call_count, 4)
        self.assertEqual(hash_skips, 0)


class BundleEngineTests(EngineTestCase):
    def test_redacts_identifiers_deterministically(self):
        redactor = bundle_engine.Redactor(
            user="alice",
            home="/home/alice",
            hosts=["alice-laptop.example.test", "alice-laptop"],
        )
        text = "\n".join(
            [
                "user=alice home=/home/alice literal=$HOME short=${HOME}",
                "host=alice-laptop.example.test short=alice-laptop other=Ubuntu",
                "v4=192.0.2.10 backup=192.0.2.20 repeat=192.0.2.10 loop=127.0.0.1 zero=0.0.0.0",
                "v6=2001:db8::5 loop6=::1",
                "mac=AA:BB:CC:DD:EE:FF repeat=aa:bb:cc:dd:ee:ff",
                "uuid=12345678-1234-5678-1234-567812345678",
                "disk=/dev/disk/by-uuid/12345678-1234-5678-1234-567812345678",
                "disk2=/dev/disk/by-uuid/other-disk",
            ]
        )
        output = redactor.redact(text)

        self.assertIn(
            "user=<USER> home=<HOME> literal=<HOME> short=<HOME>", output
        )
        self.assertIn("host=<HOST> short=<HOST> other=Ubuntu", output)
        self.assertIn(
            "v4=<IP_1> backup=<IP_2> repeat=<IP_1> loop=127.0.0.1 zero=<IP_3>",
            output,
        )
        self.assertIn("v6=<IP_4> loop6=::1", output)
        self.assertIn("mac=<MAC_1> repeat=<MAC_1>", output)
        self.assertIn("uuid=<UUID_1>", output)
        self.assertIn("disk=<UUID_1>", output)
        self.assertIn("disk2=<UUID_2>", output)
        self.assertNotIn("alice", output)
        self.assertNotIn("192.0.2.", output)
        self.assertNotIn("2001:db8", output)
        self.assertNotIn("AA:BB", output)
        self.assertNotIn("12345678-1234", output)

        # A separate call with the same input gives identical tokens.
        self.assertEqual(
            bundle_engine.redact_text(
                text,
                user="alice",
                home="/home/alice",
                hosts=["alice-laptop.example.test", "alice-laptop"],
            ),
            output,
        )

    def test_redact_directory_shares_tokens_and_is_idempotent(self):
        directory = self.tmp / "bundle"
        (directory / "nested").mkdir(parents=True)
        first = directory / "a.txt"
        second = directory / "nested" / "b.txt"
        first.write_text(
            "ip=192.0.2.10 host=alice-laptop user=alice\n", encoding="utf-8"
        )
        second.write_text(
            "\n".join(
                [
                    "ip=192.0.2.10",
                    "mac=AA:BB:CC:DD:EE:FF",
                    "uuid=12345678-1234-5678-1234-567812345678",
                    "",
                ]
            ),
            encoding="utf-8",
        )

        redactor = bundle_engine.Redactor(
            user="alice", home="/home/alice", hosts=["alice-laptop"]
        )
        self.assertEqual(bundle_engine.redact_directory(directory, redactor), 2)
        first_text = first.read_text(encoding="utf-8")
        second_text = second.read_text(encoding="utf-8")
        self.assertIn("ip=<IP_1>", first_text)
        self.assertIn("ip=<IP_1>", second_text)
        self.assertIn("mac=<MAC_1>", second_text)
        self.assertIn("uuid=<UUID_1>", second_text)
        self.assertNotIn("192.0.2.10", first_text + second_text)

        # Redacting the already-tokenized directory changes nothing.
        self.assertEqual(
            bundle_engine.redact_directory(
                directory,
                bundle_engine.Redactor(
                    user="alice",
                    home="/home/alice",
                    hosts=["alice-laptop"],
                ),
            ),
            2,
        )
        self.assertEqual(first.read_text(encoding="utf-8"), first_text)
        self.assertEqual(second.read_text(encoding="utf-8"), second_text)

        # The CLI accepts explicit identity options for sandboxed use.
        cli_file = directory / "cli.txt"
        cli_file.write_text("alice 198.51.100.4\n", encoding="utf-8")
        self.assertEqual(
            bundle_engine.main(
                [
                    "redact-dir",
                    str(directory),
                    "--user",
                    "alice",
                    "--home",
                    "/home/alice",
                    "--hostname",
                    "alice-laptop",
                ]
            ),
            0,
        )
        self.assertEqual(
            cli_file.read_text(encoding="utf-8"), "<USER> <IP_1>\n"
        )

    def test_settings_whitelist(self):
        config_dir = self.tmp / "config"
        config_dir.mkdir()
        settings = config_dir / "settings.conf"
        settings.write_text(
            "\n".join(
                [
                    "# Settings comment",
                    "DISK_WARN_PERCENT=80",
                    "MAX_REPORTS_HEALTH=30",
                    "TIMER_NOTIFY_ENABLED=false",
                    "SECRET_TOKEN=hidden",
                    'export ALLOWED_EXTERNAL_PORTS="5353"',
                    "",
                ]
            ),
            encoding="utf-8",
        )
        (config_dir / "local.conf").write_text(
            "\n".join(
                [
                    "DISK_WARN_PERCENT=70 # host override",
                    "export TIMER_INTERVAL_HEALTH='hourly'",
                    "BUNDLE_API_KEY=do-not-leak",
                    "echo raw-line-should-not-appear",
                    "",
                ]
            ),
            encoding="utf-8",
        )

        values = bundle_engine.load_whitelisted_settings(settings)
        self.assertEqual(values["DISK_WARN_PERCENT"], "70")
        self.assertEqual(values["MAX_REPORTS_HEALTH"], "30")
        self.assertEqual(values["TIMER_NOTIFY_ENABLED"], "false")
        self.assertEqual(values["ALLOWED_EXTERNAL_PORTS"], "5353")
        self.assertEqual(values["TIMER_INTERVAL_HEALTH"], "hourly")
        self.assertNotIn("SECRET_TOKEN", values)
        self.assertNotIn("BUNDLE_API_KEY", values)

        status, output, _stderr = capture(
            bundle_engine.main, ["settings-whitelist", str(settings)]
        )
        self.assertEqual(status, 0)
        self.assertIn("DISK_WARN_PERCENT=70\n", output)
        self.assertNotIn("hidden", output)
        self.assertNotIn("raw-line-should-not-appear", output)
        self.assertNotIn("#", output)

        status, _output, stderr = capture(
            bundle_engine.main,
            ["settings-whitelist", str(config_dir / "missing.conf")],
        )
        self.assertEqual(status, 1)
        self.assertIn("Settings file not found", stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
