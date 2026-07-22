#!/usr/bin/env python3
"""Gate-check TB321FU component-validation artifacts for stop conditions."""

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


@dataclass(frozen=True)
class Finding:
    level: str
    artifact: Path
    detail: str


def read_text(path: Path, limit: int = 300000) -> str:
    if not path.exists() or not path.is_file():
        return ""
    text = path.read_text(encoding="utf-8", errors="replace")
    return text[:limit]


def artifact_dirs(artifact_root: Path, since: str | None) -> list[Path]:
    if not artifact_root.exists():
        return []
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


def rel(path: Path, root: Path) -> str:
    try:
        return str(path.relative_to(root))
    except ValueError:
        return str(path)


def component_name(path: Path) -> str:
    if "source_gki_component_sanity" in path.name:
        return "Source-GKI component sanity"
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


def non_empty_lines(path: Path) -> list[str]:
    return [line for line in read_text(path).splitlines() if line.strip()]


def phase_roots(artifact: Path) -> list[Path]:
    phases = [path for path in sorted(artifact.iterdir()) if path.is_dir()]
    return phases or [artifact]


def state_files(phase: Path) -> list[Path]:
    seen: set[Path] = set()
    files: list[Path] = []
    for pattern in ["runtime_state.txt", "device_state.txt", "*runtime_state.txt", "*device_state.txt"]:
        for path in sorted(phase.glob(pattern)):
            if path.is_file() and path not in seen:
                seen.add(path)
                files.append(path)
    return files


def parse_key(text: str, key: str) -> str:
    match = re.search(rf"^{re.escape(key)}=(.*)$", text, re.M)
    return match.group(1).strip() if match else ""


def camera_service_pids(path: Path) -> tuple[str, str]:
    lines = [line.strip() for line in read_text(path, limit=100000).splitlines()]
    try:
        index = lines.index("===pids===")
    except ValueError:
        return "", ""
    pids = [line for line in lines[index + 1 :] if line.isdigit()][:2]
    if len(pids) != 2:
        return "", ""
    return pids[0], pids[1]


def camera_runtime_error_count(path: Path) -> int:
    text = read_text(path)
    return text.count("Device status: ERROR") + text.count("Broken pipe (-32)")


def source_gki_component_sanity_findings(artifact: Path) -> list[Finding] | None:
    text = read_text(artifact / "classification.txt", limit=20000)
    if not text:
        return None

    classification = parse_key(text, "classification")
    if not classification.startswith("source_gki_component_core_"):
        return None

    failures = parse_key(text, "failures")
    pending = parse_key(text, "pending")
    findings: list[Finding] = []

    if classification != "source_gki_component_core_pass":
        findings.append(
            Finding("STOP", artifact, f"classification={classification or 'missing'}")
        )

    if failures != "0":
        findings.append(Finding("STOP", artifact, f"failures={failures or 'missing'}"))

    if pending == "":
        findings.append(Finding("REVIEW", artifact, "pending missing"))
    elif pending != "0":
        findings.append(Finding("REVIEW", artifact, f"pending={pending}"))

    if not findings:
        findings.append(
            Finding(
                "PASS_CANDIDATE",
                artifact,
                "source-GKI component sanity pass with failures=0 pending=0",
            )
        )

    return findings


def check_artifact(artifact: Path) -> list[Finding]:
    findings: list[Finding] = []

    source_gki_findings = source_gki_component_sanity_findings(artifact)
    if source_gki_findings is not None:
        return source_gki_findings

    phases = phase_roots(artifact)

    system_server_counts: set[str] = set()
    saw_runtime = False

    for phase in phases:
        phase_label = phase.relative_to(artifact) if phase != artifact else Path(".")

        adb_state = read_text(phase / "adb_state.txt", limit=1000).strip()
        if adb_state and adb_state != "device":
            findings.append(Finding("STOP", artifact, f"{phase_label}: adb_state={adb_state!r}"))
        elif not adb_state:
            findings.append(Finding("REVIEW", artifact, f"{phase_label}: missing adb_state.txt"))

        states = state_files(phase)
        if states:
            saw_runtime = True
            for state_file in states:
                runtime = read_text(state_file, limit=50000)
                state_label = state_file.relative_to(phase)
                boot_completed = parse_key(runtime, "boot_completed")
                if boot_completed and boot_completed != "1":
                    findings.append(
                        Finding(
                            "STOP",
                            artifact,
                            f"{phase_label}/{state_label}: boot_completed={boot_completed!r}",
                        )
                    )
                elif not boot_completed:
                    findings.append(
                        Finding("REVIEW", artifact, f"{phase_label}/{state_label}: boot_completed missing")
                    )

                ss_count = parse_key(runtime, "system_server_start_count")
                if ss_count:
                    system_server_counts.add(ss_count)
                else:
                    findings.append(
                        Finding(
                            "REVIEW",
                            artifact,
                            f"{phase_label}/{state_label}: system_server_start_count missing",
                        )
                    )
        else:
            findings.append(Finding("REVIEW", artifact, f"{phase_label}: missing runtime/device state"))

    if saw_runtime and len(system_server_counts) > 1:
        findings.append(
            Finding(
                "STOP",
                artifact,
                "system_server_start_count changed within artifact: "
                + ", ".join(sorted(system_server_counts)),
            )
        )

    for strict_name in STRICT_NAMES:
        for strict_file in sorted(artifact.glob(f"**/{strict_name}")):
            lines = non_empty_lines(strict_file)
            if lines:
                label = strict_file.relative_to(artifact)
                findings.append(
                    Finding("STOP", artifact, f"{label}: {len(lines)} strict line(s)")
                )

    if artifact.name.startswith("camera_matrix_"):
        for phase in phases:
            phase_label = phase.relative_to(artifact) if phase != artifact else Path(".")
            before_provider, before_cameraserver = camera_service_pids(
                phase / "before_camera_services.txt"
            )
            after_provider, after_cameraserver = camera_service_pids(
                phase / "after_camera_services.txt"
            )
            if before_provider and after_provider and before_provider != after_provider:
                findings.append(
                    Finding(
                        "STOP",
                        artifact,
                        f"{phase_label}: camera provider PID changed "
                        f"{before_provider}->{after_provider}",
                    )
                )
            if (
                before_cameraserver
                and after_cameraserver
                and before_cameraserver != after_cameraserver
            ):
                findings.append(
                    Finding(
                        "STOP",
                        artifact,
                        f"{phase_label}: cameraserver PID changed "
                        f"{before_cameraserver}->{after_cameraserver}",
                    )
                )

            before_errors = camera_runtime_error_count(
                phase / "before_camera_dumpsys.txt"
            )
            after_errors = camera_runtime_error_count(
                phase / "after_camera_dumpsys.txt"
            )
            if before_errors:
                findings.append(
                    Finding(
                        "STOP",
                        artifact,
                        f"{phase_label}: existing camera runtime errors="
                        f"{before_errors}",
                    )
                )
            if after_errors > before_errors:
                findings.append(
                    Finding(
                        "STOP",
                        artifact,
                        f"{phase_label}: camera runtime errors increased "
                        f"{before_errors}->{after_errors}",
                    )
                )

    if not findings:
        findings.append(Finding("PASS_CANDIDATE", artifact, "No generic gate stop found. Review lane-specific evidence."))

    return findings


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifact-root", type=Path, default=DEFAULT_ARTIFACT_ROOT)
    parser.add_argument("--since", help="Only include artifact directory names lexically >= this value.")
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
    all_findings: list[Finding] = []
    for artifact in artifacts:
        all_findings.extend(check_artifact(artifact))

    stop_count = sum(1 for finding in all_findings if finding.level == "STOP")
    review_count = sum(1 for finding in all_findings if finding.level == "REVIEW")
    pass_count = sum(1 for finding in all_findings if finding.level == "PASS_CANDIDATE")

    lines = [
        "# TB321FU component validation gatecheck",
        "",
        f"- generated_at: `{now}`",
        f"- artifact_root: `{args.artifact_root}`",
        f"- since: `{args.since or '(none)'}`",
        f"- artifact_count: `{len(artifacts)}`",
        f"- stop_count: `{stop_count}`",
        f"- review_count: `{review_count}`",
        f"- pass_candidate_count: `{pass_count}`",
        "",
    ]

    if not artifacts:
        lines.extend(["## result", "", "No matching component matrix artifacts found.", ""])
    else:
        for level in ["STOP", "REVIEW", "PASS_CANDIDATE"]:
            selected = [finding for finding in all_findings if finding.level == level]
            lines.extend([f"## {level}", ""])
            if not selected:
                lines.append("(none)")
            for finding in selected:
                lines.append(
                    f"- `{rel(finding.artifact, args.artifact_root)}` "
                    f"({component_name(finding.artifact)}): {finding.detail}"
                )
            lines.append("")

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text("\n".join(lines).rstrip() + "\n", encoding="utf-8")
    print(args.output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
