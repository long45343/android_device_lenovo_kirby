#!/usr/bin/env python3
"""Scan TB321FU validation artifacts for possible sensitive-content leaks."""

from __future__ import annotations

import argparse
import datetime as dt
import ipaddress
import os
import re
from dataclasses import dataclass
from pathlib import Path


DEFAULT_ARTIFACT_ROOT = Path(
    "/home/romanov/.copilot/session-state/"
    "882a75e5-bf85-4c59-9caf-8788633d2130/files"
)

ARTIFACT_PREFIXES = [
    "component_validation_preflight_",
    "camera_matrix_",
    "display_input_matrix_",
    "wifi_matrix_",
    "battery_charging_",
    "power_folio_",
    "audio_matrix_",
    "usb_matrix_",
    "app_matrix_",
    "practical_app_package_resolve_",
]

SENSITIVE_PATTERNS = {
    "email": re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"),
    "bearer_token": re.compile(r"(?i)\bbearer\s+[A-Za-z0-9._~+/=-]{16,}"),
    "token_assignment": re.compile(r"(?i)\b(access_token|refresh_token|id_token|auth|authorization|cookie|session|password|passwd|secret)\s*[:=]\s*\S+"),
    "long_hex_token": re.compile(r"\b[A-Fa-f0-9]{48,}\b"),
    "aws_access_key_like": re.compile(r"\bAKIA[0-9A-Z]{16}\b"),
    "private_key_marker": re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    "private_ipv4_address": re.compile(
        r"(?<![0-9.])(?:10(?:\.[0-9]{1,3}){3}|192\.168(?:\.[0-9]{1,3}){2}|172\.(?:1[6-9]|2[0-9]|3[01])(?:\.[0-9]{1,3}){2})(?![0-9.])"
    ),
    "ipv6_address": re.compile(
        r"(?i)(?<![0-9a-f:])(?:[0-9a-f]{0,4}:){2,7}[0-9a-f]{0,4}(?![0-9a-f:])"
    ),
    "mac_address": re.compile(r"(?i)\b[0-9a-f]{2}(?::[0-9a-f]{2}){5}\b"),
    "ssid_assignment": re.compile(r"(?i)(?<![A-Za-z])SSID\s*[:=]\s*\"?[^,\s>\"]+"),
    "wifi_connected_ssid": re.compile(r'(?i)Wifi\s+is\s+connected\s+to\s+"[^"]+"'),
    "wifi_config_key_ssid": re.compile(
        r'(?i)"[^"]+"(?=(?:wpa[23]?|wep|sae|owe|eap|none)(?:\b|[-_]))'
    ),
    "android_data_app_install_id": re.compile(r"/data/app/(?:~~[^/\s]+/)?[^/\s]+-[^/\s]+/"),
    "notification_body_hint": re.compile(r"(?i)\b(notification|extras|android\.text|android\.title|message|body)\b.*\b(text|title|message|body|content)\b"),
    "credential_hint": re.compile(
        r"(?i)\b(password|passkey|otp|2fa|totp|secret|vault|recovery key)\b\s*[:=]\s*\S+"
    ),
}

SKIP_SUFFIXES = {
    ".png",
    ".jpg",
    ".jpeg",
    ".webp",
    ".mp4",
    ".m4a",
    ".aac",
    ".wav",
    ".zip",
    ".gz",
    ".xz",
    ".lz4",
    ".img",
    ".bin",
    ".so",
    ".apk",
}


@dataclass(frozen=True)
class Finding:
    artifact: Path
    file: Path
    pattern: str
    count: int


def artifact_dirs(
    artifact_root: Path,
    since: str | None,
    explicit_artifacts: list[Path] | None,
) -> list[Path]:
    if explicit_artifacts:
        return sorted({path.resolve() for path in explicit_artifacts if path.is_dir()})
    if not artifact_root.exists():
        return []
    dirs = [
        path for path in sorted(artifact_root.iterdir())
        if path.is_dir() and any(path.name.startswith(prefix) for prefix in ARTIFACT_PREFIXES)
    ]
    if since:
        dirs = [path for path in dirs if path.name >= since]
    return dirs


def should_scan(path: Path, max_bytes: int) -> bool:
    if path.suffix.lower() in SKIP_SUFFIXES:
        return False
    try:
        return path.is_file() and path.stat().st_size <= max_bytes
    except OSError:
        return False


def read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def scan_file(artifact: Path, path: Path) -> list[Finding]:
    text = read_text(path)
    findings: list[Finding] = []
    for name, pattern in SENSITIVE_PATTERNS.items():
        if name == "long_hex_token" and (
            "sha256" in path.name.lower() or path.suffix.lower() == ".sha256"
        ):
            continue
        matches = list(pattern.finditer(text))
        if name == "ipv6_address":
            valid_ipv6_matches = []
            for match in matches:
                try:
                    if ipaddress.ip_address(match.group(0)).version == 6:
                        valid_ipv6_matches.append(match)
                except ValueError:
                    pass
            matches = valid_ipv6_matches
        if name in {"ssid_assignment", "wifi_connected_ssid", "wifi_config_key_ssid"}:
            matches = [match for match in matches if "<ssid" not in match.group(0).lower()]
        if name == "android_data_app_install_id":
            matches = [match for match in matches if "<install-id>" not in match.group(0).lower()]
        count = len(matches)
        if count:
            findings.append(Finding(artifact=artifact, file=path, pattern=name, count=count))
    return findings


def scan_artifact(
    artifact: Path,
    max_bytes: int,
    exclude_paths: set[Path] | None = None,
) -> tuple[list[Finding], int]:
    findings: list[Finding] = []
    skipped_oversize_files = 0
    excluded = exclude_paths or set()
    for dirpath, dirnames, filenames in os.walk(artifact, topdown=True, followlinks=False):
        dirnames.sort()
        for filename in sorted(filenames):
            path = Path(dirpath) / filename
            if path.resolve() in excluded:
                continue
            if path.suffix.lower() not in SKIP_SUFFIXES:
                try:
                    if path.is_file() and path.stat().st_size > max_bytes:
                        skipped_oversize_files += 1
                except OSError:
                    pass
            if should_scan(path, max_bytes):
                findings.extend(scan_file(artifact, path))
    return findings, skipped_oversize_files


def rel(path: Path, root: Path) -> str:
    try:
        return str(path.relative_to(root))
    except ValueError:
        return str(path)


def md_escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace("|", "\\|").replace("\n", "\\n")


def render(
    artifact_root: Path,
    since: str | None,
    artifacts: list[Path],
    findings: list[Finding],
    max_bytes: int,
    skipped_oversize_files: int,
) -> str:
    now = dt.datetime.now(dt.timezone.utc).astimezone().isoformat(timespec="seconds")
    finding_count = sum(finding.count for finding in findings)
    files_with_findings = len({finding.file for finding in findings})

    lines = [
        "# TB321FU artifact privacy scan",
        "",
        f"- generated_at: `{now}`",
        f"- artifact_root: `{artifact_root}`",
        f"- since: `{since or '(none)'}`",
        f"- artifact_count: `{len(artifacts)}`",
        f"- files_with_findings: `{files_with_findings}`",
        f"- finding_count: `{finding_count}`",
        f"- max_file_bytes_scanned: `{max_bytes}`",
        f"- skipped_oversize_files: `{skipped_oversize_files}`",
        *[f"- scanned_artifact: `{artifact}`" for artifact in artifacts],
        "",
        "## interpretation boundary",
        "",
        "This scan is conservative and pattern-based. It does not prove that an",
        "artifact is safe, and it does not print matched sensitive content. Any",
        "finding must be reviewed before the artifact is copied into milestone",
        "documents or shared as evidence.",
        "",
    ]

    if not artifacts:
        lines.extend(["## result", "", "No matching validation artifacts found.", ""])
        return "\n".join(lines).rstrip() + "\n"

    if not findings:
        lines.extend([
            "## result",
            "",
            "No configured sensitive-content pattern was found in scanned text files.",
            "This is not a guarantee; review app artifacts manually before publication.",
            "",
        ])
        return "\n".join(lines).rstrip() + "\n"

    lines.extend([
        "## findings",
        "",
        "| artifact | file | pattern | count |",
        "| --- | --- | --- | ---: |",
    ])
    for finding in findings:
        lines.append(
            "| "
            + " | ".join(
                [
                    f"`{md_escape(rel(finding.artifact, artifact_root))}`",
                    f"`{md_escape(rel(finding.file, finding.artifact))}`",
                    md_escape(finding.pattern),
                    str(finding.count),
                ]
            )
            + " |"
        )
    lines.append("")
    lines.extend([
        "## required action",
        "",
        "- Review each finding in the local artifact only.",
        "- Redact or replace the artifact before using it in a milestone document if sensitive content is confirmed.",
        "- Do not paste matched credential, token, account, paid-content, or notification-body text into documentation.",
        "",
    ])
    return "\n".join(lines).rstrip() + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifact-root", type=Path, default=DEFAULT_ARTIFACT_ROOT)
    parser.add_argument(
        "--artifact-dir",
        type=Path,
        action="append",
        help="Scan this exact artifact directory. Repeatable; overrides prefix discovery.",
    )
    parser.add_argument("--since", help="Only include artifact directory names lexically >= this value.")
    parser.add_argument("--max-file-bytes", type=int, default=2_000_000)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    artifacts = artifact_dirs(args.artifact_root, args.since, args.artifact_dir)
    findings: list[Finding] = []
    skipped_oversize_files = 0
    excluded = {args.output.resolve()}
    for artifact in artifacts:
        artifact_findings, artifact_skipped = scan_artifact(
            artifact, args.max_file_bytes, excluded
        )
        findings.extend(artifact_findings)
        skipped_oversize_files += artifact_skipped

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        render(
            args.artifact_root,
            args.since,
            artifacts,
            findings,
            args.max_file_bytes,
            skipped_oversize_files,
        ),
        encoding="utf-8",
    )
    print(args.output)
    return 0 if artifacts else 3


if __name__ == "__main__":
    raise SystemExit(main())
