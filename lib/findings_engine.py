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
