#!/usr/bin/env python3
"""Generate a TB321FU component-validation report skeleton from artifacts."""

from __future__ import annotations

import argparse
import datetime as dt
from pathlib import Path


DEFAULT_ARTIFACT_ROOT = Path(
    "/home/romanov/.copilot/session-state/"
    "882a75e5-bf85-4c59-9caf-8788633d2130/files"
)

LANE_PREFIXES = [
    "component_validation_preflight_",
    "camera_matrix_",
    "display_input_matrix_",
    "wifi_matrix_",
    "battery_charging_",
    "power_folio_",
    "audio_matrix_",
    "usb_matrix_",
    "app_matrix_",
]

COMPONENT_BY_PREFIX = {
    "component_validation_preflight_": "Preflight",
    "camera_matrix_": "Camera M8.159",
    "display_input_matrix_": "Display/Input M8.166",
    "wifi_matrix_": "Wi-Fi M8.163",
    "battery_charging_": "Battery/Charging M8.167",
    "power_folio_": "Power/Folio M8.160",
    "audio_matrix_": "Audio/Bluetooth/Media M8.161",
    "usb_matrix_": "USB M8.162",
    "app_matrix_": "Apps/Google Photos M8.164",
}

STRICT_NAMES = [
    "logcat_strict.txt",
    "strict_crash_anr_filter.txt",
    "strict_speaker_audio_filter.txt",
    "strict_photos_sync_filter_redacted.txt",
    "strict_crash_anr_process_filter.txt",
    "strict_drm_filter.txt",
    "strict_app_compat_filter_redacted.txt",
]


def read_text(path: Path, limit: int = 12000) -> str:
    if not path.exists() or not path.is_file():
        return ""
    text = path.read_text(encoding="utf-8", errors="replace")
    if len(text) <= limit:
        return text.rstrip()
    return text[:limit].rstrip() + "\n...<truncated>..."


def first_existing_text(root: Path, names: list[str], limit: int = 12000) -> tuple[Path | None, str]:
    for name in names:
        direct = root / name
        text = read_text(direct, limit=limit)
        if text:
            return direct, text
        for nested in sorted(root.glob(f"*/{name}")):
            text = read_text(nested, limit=limit)
            if text:
                return nested, text
    return None, ""


def strict_hits(root: Path) -> list[tuple[Path, int]]:
    hits: list[tuple[Path, int]] = []
    for name in STRICT_NAMES:
        for path in sorted(root.glob(f"**/{name}")):
            text = read_text(path, limit=200000)
            count = sum(1 for line in text.splitlines() if line.strip())
            if count:
                hits.append((path, count))
    return hits


def operator_log(root: Path) -> str:
    return read_text(root / "operator_log.txt", limit=8000)


def phase_dirs(root: Path) -> list[Path]:
    return [path for path in sorted(root.iterdir()) if path.is_dir()]


def artifact_dirs(artifact_root: Path, since: str | None) -> list[Path]:
    dirs = [
        path for path in sorted(artifact_root.iterdir())
        if path.is_dir() and any(path.name.startswith(prefix) for prefix in LANE_PREFIXES)
    ]
    if since:
        dirs = [path for path in dirs if path.name >= since]
    return dirs


def merged_artifact_dirs(
    artifact_root: Path,
    since: str | None,
    explicit_artifacts: list[Path] | None = None,
) -> list[Path]:
    dirs = artifact_dirs(artifact_root, since)
    if explicit_artifacts:
        dirs.extend(path for path in explicit_artifacts if path.is_dir())
    unique: dict[str, Path] = {}
    for path in dirs:
        try:
            key = str(path.resolve(strict=False))
        except OSError:
            key = str(path.absolute())
        unique[key] = path
    return [unique[key] for key in sorted(unique)]


def component_name(path: Path) -> str:
    for prefix, component in COMPONENT_BY_PREFIX.items():
        if path.name.startswith(prefix):
            return component
    name = path.name
    for token, component in [
        ("component_validation_preflight", "Preflight"),
        ("display_input", "Display/Input M8.166"),
        ("wifi", "Wi-Fi M8.163"),
        ("battery", "Battery/Charging M8.167"),
        ("power_folio", "Power/Folio M8.160"),
        ("audio", "Audio/Bluetooth/Media M8.161"),
        ("usb", "USB M8.162"),
        ("app", "Apps/Google Photos M8.164"),
    ]:
        if token in name:
            return component
    return "Unknown"


def summarize_artifact(root: Path, artifact_root: Path) -> list[str]:
    rel = root.relative_to(artifact_root) if root.is_relative_to(artifact_root) else root
    lines = [f"## {rel}", ""]
    lines.extend([f"- component: `{component_name(root)}`", ""])

    op = operator_log(root)
    if op:
        lines.extend(["### operator_log", "```text", op, "```", ""])

    summary_path, summary = first_existing_text(root, ["summary.txt"], limit=9000)
    if summary:
        label = summary_path.relative_to(root) if summary_path else "summary.txt"
        lines.extend([f"### {label}", "```text", summary, "```", ""])

    strict = strict_hits(root)
    lines.append("### strict filters")
    if strict:
        for path, count in strict:
            label = path.relative_to(root)
            lines.append(f"- `{label}`: {count} non-empty line(s)")
    else:
        lines.append("- No non-empty strict filter file found in this artifact.")
    lines.append("")

    phases = phase_dirs(root)
    if phases:
        lines.append("### phases")
        for phase in phases:
            label = phase.relative_to(root)
            phase_summary = read_text(phase / "summary.txt", limit=2500)
            lines.append(f"- `{label}`")
            if phase_summary:
                compact = " | ".join(
                    line.strip() for line in phase_summary.splitlines()
                    if line.strip() and not line.startswith("## ")
                )
                if compact:
                    lines.append(f"  summary: {compact[:500]}")
        lines.append("")

    lines.extend([
        "### result",
        "- `PASS/FAIL/REVIEW`: TODO",
        "- `human observation`: TODO",
        "- `remaining gate`: TODO",
        "",
    ])
    return lines


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifact-root", type=Path, default=DEFAULT_ARTIFACT_ROOT)
    parser.add_argument(
        "--since",
        help="Only include artifact directory names lexically >= this value.",
    )
    parser.add_argument(
        "--artifact-dir",
        type=Path,
        action="append",
        default=[],
        help="Explicit artifact directory to include even when its name does not use a standard lane prefix. May be repeated.",
    )
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    artifacts = merged_artifact_dirs(args.artifact_root, args.since, args.artifact_dir)
    now = dt.datetime.now(dt.timezone.utc).astimezone().isoformat(timespec="seconds")

    lines = [
        "# TB321FU component validation report skeleton",
        "",
        f"- generated_at: `{now}`",
        f"- artifact_root: `{args.artifact_root}`",
        f"- since: `{args.since or '(none)'}`",
        f"- artifact_count: `{len(artifacts)}`",
        "",
        "## run result",
        "",
        "- `overall`: TODO",
        "- `active slot`: TODO",
        "- `safe path`: slot-B LineageOS Recovery unchanged unless documented otherwise",
        "- `stop condition hit`: TODO",
        "- `privacy scan`: TODO",
        "- `failback wording`: TODO",
        "- `remaining unproven gates`: TODO",
        "",
    ]

    if not artifacts:
        lines.extend([
            "## artifacts",
            "",
            "No matching component matrix artifacts found.",
            "",
        ])
    else:
        lines.append("## artifacts")
        lines.append("")
        for artifact in artifacts:
            lines.extend(summarize_artifact(artifact, args.artifact_root))

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text("\n".join(lines).rstrip() + "\n", encoding="utf-8")
    print(args.output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
