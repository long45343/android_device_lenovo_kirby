#!/usr/bin/env python3
"""Generate practical-app regression triage skeletons from app artifacts."""

from __future__ import annotations

import argparse
import datetime as dt
import re
from dataclasses import dataclass
from pathlib import Path


DEFAULT_ARTIFACT_ROOT = Path(
    "/home/romanov/.copilot/session-state/"
    "882a75e5-bf85-4c59-9caf-8788633d2130/files"
)

REPRESENTATIVE_SCENARIOS = {
    "representative-app-launch",
    "representative-app-network",
    "representative-app-media",
    "representative-app-background",
}

PRACTICAL_PACKAGE_INFO = {
    "com.onepassword.android": (
        "1Password",
        "credential provider, autofill, biometric/unlock, accessibility, overlay, secure storage, network, background service",
    ),
    "com.agilebits.onepassword": (
        "1Password",
        "credential provider, autofill, biometric/unlock, accessibility, overlay, secure storage, network, background service",
    ),
    "com.amazon.avod.thirdpartyclient": (
        "Amazon Prime Video",
        "Widevine/DRM grade, protected playback, hardware decode, audio route, display/orientation, network, suspend/resume",
    ),
    "com.amazon.avod": (
        "Amazon Prime Video",
        "Widevine/DRM grade, protected playback, hardware decode, audio route, display/orientation, network, suspend/resume",
    ),
    "org.mozilla.firefox": (
        "Firefox",
        "browser rendering, WebView-like behavior, network, downloads, media playback, storage picker, file permissions, background behavior",
    ),
    "org.mozilla.fenix": (
        "Firefox",
        "browser rendering, WebView-like behavior, network, downloads, media playback, storage picker, file permissions, background behavior",
    ),
    "org.mozilla.firefox_beta": (
        "Firefox",
        "browser rendering, WebView-like behavior, network, downloads, media playback, storage picker, file permissions, background behavior",
    ),
    "com.adguard.android": (
        "AdGuard",
        "VPN, DNS/filtering, always-on/background service, network validation, battery optimization, boot persistence",
    ),
    "com.adguard.vpn": (
        "AdGuard",
        "VPN, DNS/filtering, always-on/background service, network validation, battery optimization, boot persistence",
    ),
    "com.amazon.kindle": (
        "Amazon Kindle",
        "storage/media access, account/sync, downloads, DRM/content rendering, display/orientation, suspend/resume",
    ),
}

INVALID_PACKAGE_VALUES = {
    "",
    "(missing)",
    "(not specified)",
    "not specified",
    "package_under_review",
    "$tb321fu_representative_app_package",
    "${tb321fu_representative_app_package}",
}


@dataclass(frozen=True)
class AppArtifact:
    path: Path
    scenario: str
    package_name: str
    strict_count: int
    has_integration_focus: bool
    has_summary: bool
    review_items: tuple[str, ...]


def read_text(path: Path, limit: int = 200000) -> str:
    if not path.exists() or not path.is_file():
        return ""
    return path.read_text(encoding="utf-8", errors="replace")[:limit]


def parse_field(text: str, key: str) -> str:
    match = re.search(rf"^{re.escape(key)}\s*[:=]\s*(.*)$", text, re.M)
    return match.group(1).strip() if match else ""


def parse_package_list(raw: str | None) -> list[str]:
    if not raw:
        return []
    packages: list[str] = []
    for value in raw.replace(",", " ").split():
        value = value.strip()
        if value:
            packages.append(value)
    return packages


def invalid_package(package_name: str) -> bool:
    normalized = package_name.strip().lower()
    return normalized in INVALID_PACKAGE_VALUES or normalized.startswith("package_under_review")


def scenario_from_name(path: Path) -> str:
    name = path.name
    prefix = "app_matrix_"
    if not name.startswith(prefix):
        return ""
    suffix = name[len(prefix):]
    for scenario in sorted(REPRESENTATIVE_SCENARIOS, key=len, reverse=True):
        normalized = scenario.replace("-", "_")
        if suffix == scenario or suffix == normalized:
            return scenario
        if suffix.startswith(f"{scenario}_") or suffix.startswith(f"{normalized}_"):
            return scenario
    return ""


def artifact_dirs(artifact_root: Path, since: str | None) -> list[Path]:
    if not artifact_root.exists():
        return []
    dirs = [
        path for path in sorted(artifact_root.iterdir())
        if path.is_dir() and scenario_from_name(path)
    ]
    if since:
        dirs = [path for path in dirs if path.name >= since]
    return dirs


def strict_count(artifact: Path) -> int:
    total = 0
    for path in sorted(artifact.glob("**/strict_app_compat_filter_redacted.txt")):
        total += sum(1 for line in read_text(path).splitlines() if line.strip())
    return total


def audit_artifact(artifact: Path) -> AppArtifact:
    operator_log = read_text(artifact / "operator_log.txt", limit=60000)
    scenario = parse_field(operator_log, "scenario") or scenario_from_name(artifact)
    package_name = parse_field(operator_log, "package") or "(missing)"
    has_integration = any(artifact.glob("**/practical_app_integration_focus.txt"))
    has_summary = any(artifact.glob("**/summary.txt"))
    strict = strict_count(artifact)

    review_items: list[str] = []
    if not scenario:
        review_items.append("scenario missing")
    if invalid_package(package_name):
        review_items.append("package missing, placeholder, or not concrete")
    if strict:
        review_items.append(f"strict_app_compat_filter_redacted has {strict} non-empty line(s)")
    if not has_integration:
        review_items.append("practical_app_integration_focus.txt missing")
    if not has_summary:
        review_items.append("summary.txt missing")

    return AppArtifact(
        path=artifact,
        scenario=scenario or "(unknown)",
        package_name=package_name,
        strict_count=strict,
        has_integration_focus=has_integration,
        has_summary=has_summary,
        review_items=tuple(review_items),
    )


def rel(path: Path, root: Path) -> str:
    try:
        return str(path.relative_to(root))
    except ValueError:
        return str(path)


def md_escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace("|", "\\|").replace("\n", "\\n")


def package_label(package_name: str) -> tuple[str, str]:
    return PRACTICAL_PACKAGE_INFO.get(package_name, ("Unmapped app", "review app-specific launch, network, media, background, and integration behavior"))


def render(
    artifacts: list[AppArtifact],
    artifact_root: Path,
    since: str | None,
    expected_packages: list[str],
) -> str:
    now = dt.datetime.now(dt.timezone.utc).astimezone().isoformat(timespec="seconds")
    lines = [
        "# TB321FU practical app regression triage",
        "",
        f"- generated_at: `{now}`",
        f"- artifact_root: `{artifact_root}`",
        f"- since: `{since or '(none)'}`",
        f"- expected_packages: `{', '.join(expected_packages) or '(not specified)'}`",
        f"- artifact_count: `{len(artifacts)}`",
        "",
        "## interpretation boundary",
        "",
        "This triage does not prove app compatibility and does not assign root cause.",
        "It routes representative-app evidence into subsystem-specific ToDo buckets.",
        "Only use human-approved observations and redacted artifacts; do not capture",
        "credentials, paid content, notification bodies, tokens, or account-sensitive content.",
        "",
    ]

    by_package: dict[str, list[AppArtifact]] = {}
    for artifact in artifacts:
        by_package.setdefault(artifact.package_name, []).append(artifact)

    lines.extend([
        "## package coverage",
        "",
        "| package | app label | focus | observed scenarios | strict lines | review status |",
        "| --- | --- | --- | --- | ---: | --- |",
    ])
    packages_for_summary = expected_packages or sorted(by_package)
    for package in packages_for_summary:
        package_artifacts = by_package.get(package, [])
        label, focus = package_label(package)
        scenarios = sorted({artifact.scenario for artifact in package_artifacts})
        strict = sum(artifact.strict_count for artifact in package_artifacts)
        missing = sorted(REPRESENTATIVE_SCENARIOS - set(scenarios))
        if invalid_package(package):
            status = "INVALID_PACKAGE"
        elif not package_artifacts:
            status = "NO_ARTIFACTS"
        elif strict:
            status = "STRICT_REVIEW"
        elif missing:
            status = "MISSING_SCENARIOS"
        elif any(artifact.review_items for artifact in package_artifacts):
            status = "REVIEW_REQUIRED"
        else:
            status = "TRIAGE_READY"
        lines.append(
            "| "
            + " | ".join(
                [
                    f"`{md_escape(package)}`",
                    md_escape(label),
                    md_escape(focus),
                    md_escape(", ".join(scenarios) if scenarios else "(none)"),
                    str(strict),
                    f"`{status}`",
                ]
            )
            + " |"
        )
    lines.append("")

    lines.extend([
        "## backlog candidate rows",
        "",
        "Review these rows before copying them into",
        "`device/lenovo/kirby/documents/tb321fu_practical_app_regression_backlog.md`.",
        "",
        "| app | package | scenario | subsystem | status | evidence | user-visible issue | next evidence |",
        "| --- | --- | --- | --- | --- | --- | --- | --- |",
    ])
    for artifact in artifacts:
        label, focus = package_label(artifact.package_name)
        subsystem = focus.split(",")[0]
        status = "review" if artifact.review_items else "todo"
        lines.append(
            "| "
            + " | ".join(
                [
                    md_escape(label),
                    f"`{md_escape(artifact.package_name)}`",
                    md_escape(artifact.scenario),
                    md_escape(subsystem),
                    md_escape(status),
                    f"`{md_escape(rel(artifact.path, artifact_root))}`",
                    "TODO",
                    "TODO",
                ]
            )
            + " |"
        )
    if not artifacts:
        lines.append("| TBD | TBD | TBD | TBD | todo | TBD | TODO | TODO |")
    lines.append("")

    lines.append("## app-specific ToDo skeletons")
    lines.append("")
    for package in packages_for_summary:
        label, focus = package_label(package)
        package_artifacts = by_package.get(package, [])
        lines.extend([
            f"### {label} `{package}`",
            "",
            f"- focus: {focus}",
            f"- observed_scenarios: `{', '.join(sorted({a.scenario for a in package_artifacts})) or '(none)'}`",
            f"- strict_lines: `{sum(a.strict_count for a in package_artifacts)}`",
            "- candidate_subsystem: TODO",
            "- user_visible_regression: TODO",
            "- reproduction_boundary: TODO",
            "- evidence_artifacts:",
        ])
        if package_artifacts:
            for artifact in package_artifacts:
                lines.append(f"  - `{rel(artifact.path, artifact_root)}`")
        else:
            lines.append("  - `(none)`")
        lines.extend([
            "- focused_fix_todo:",
            "  - TODO",
            "- failback_or_negative_boundary: TODO",
            "",
        ])

    if artifacts:
        lines.extend([
            "## artifact details",
            "",
            "| artifact | package | scenario | strict lines | integration focus | summary | review items |",
            "| --- | --- | --- | ---: | --- | --- | --- |",
        ])
        for artifact in artifacts:
            lines.append(
                "| "
                + " | ".join(
                    [
                        f"`{md_escape(rel(artifact.path, artifact_root))}`",
                        f"`{md_escape(artifact.package_name)}`",
                        md_escape(artifact.scenario),
                        str(artifact.strict_count),
                        "yes" if artifact.has_integration_focus else "no",
                        "yes" if artifact.has_summary else "no",
                        md_escape("; ".join(artifact.review_items) if artifact.review_items else "(none)"),
                    ]
                )
                + " |"
            )
        lines.append("")

    return "\n".join(lines).rstrip() + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifact-root", type=Path, default=DEFAULT_ARTIFACT_ROOT)
    parser.add_argument("--since", help="Only include artifact directory names lexically >= this value.")
    parser.add_argument(
        "--representative-packages",
        help="Space- or comma-separated package set expected for representative-app scenarios.",
    )
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    artifacts = [
        audit_artifact(artifact)
        for artifact in artifact_dirs(args.artifact_root, args.since)
    ]
    expected_packages = parse_package_list(args.representative_packages)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        render(artifacts, args.artifact_root, args.since, expected_packages),
        encoding="utf-8",
    )
    print(args.output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
