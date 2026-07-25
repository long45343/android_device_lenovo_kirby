#!/usr/bin/env python3
"""Audit TB321FU component-validation artifacts against evidence gates."""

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

STRICT_NAMES = [
    "logcat_strict.txt",
    "strict_crash_anr_filter.txt",
    "strict_speaker_audio_filter.txt",
    "strict_photos_sync_filter_redacted.txt",
    "strict_crash_anr_process_filter.txt",
    "strict_drm_filter.txt",
    "strict_app_compat_filter_redacted.txt",
]

PACKAGE_REQUIRED_SCENARIOS = {
    "representative-app-launch",
    "representative-app-network",
    "representative-app-media",
    "representative-app-background",
}

INVALID_PACKAGE_VALUES = {
    "",
    "(not specified)",
    "not specified",
    "package_under_review",
    "$tb321fu_representative_app_package",
    "${tb321fu_representative_app_package}",
}


@dataclass(frozen=True)
class ComponentGate:
    prefix: str
    component: str
    required_scenarios: tuple[str, ...]
    human_scenarios: tuple[str, ...]
    optional_scenarios: tuple[str, ...] = ()
    note: str = ""


BASE_COMPONENT_GATES = [
    ComponentGate(
        prefix="component_validation_preflight_",
        component="Preflight",
        required_scenarios=("preflight",),
        human_scenarios=(),
        note="Preflight must prove scoped ADB, boot-completed runtime, and safe-path posture before component lanes.",
    ),
    ComponentGate(
        prefix="camera_matrix_",
        component="Camera M8.159",
        required_scenarios=("rear-still", "front-still", "wide-still", "video", "third-party-still"),
        human_scenarios=("front-still", "wide-still", "video", "third-party-still"),
        note="Even a full pass does not close deeper image-quality, low-light, autofocus, thermal, or long-soak camera polish.",
    ),
    ComponentGate(
        prefix="display_input_matrix_",
        component="Display/Input M8.166",
        required_scenarios=("baseline", "touch-interaction", "rotation", "sleep-wake-display"),
        human_scenarios=("baseline", "touch-interaction", "rotation", "sleep-wake-display"),
    ),
    ComponentGate(
        prefix="wifi_matrix_",
        component="Wi-Fi M8.163",
        required_scenarios=("baseline", "manual-toggle", "reconnect", "adb-coexistence", "screenoff-retention"),
        human_scenarios=("manual-toggle", "reconnect", "screenoff-retention"),
    ),
    ComponentGate(
        prefix="battery_charging_",
        component="Battery/Charging M8.167",
        required_scenarios=("baseline", "plug-charge", "unplug-discharge", "short-charge-watch"),
        human_scenarios=("plug-charge", "unplug-discharge"),
        note="Longer charging and suspend/resume retention still require review beyond short-charge-watch.",
    ),
    ComponentGate(
        prefix="power_folio_",
        component="Power/Folio M8.160",
        required_scenarios=("baseline", "suspend-resume", "folio-close-open", "post-resume-components"),
        human_scenarios=("suspend-resume", "folio-close-open", "post-resume-components"),
    ),
    ComponentGate(
        prefix="audio_matrix_",
        component="Audio/Bluetooth/Media M8.161",
        required_scenarios=("baseline", "speaker-playback", "bluetooth-a2dp", "media-codec", "widevine-drm", "mic-capture", "awinic-readonly"),
        human_scenarios=("speaker-playback", "bluetooth-a2dp", "mic-capture"),
        note="Read-only audio evidence does not authorize UCSI/AWINIC source or image changes by itself.",
    ),
    ComponentGate(
        prefix="usb_matrix_",
        component="USB M8.162",
        required_scenarios=("baseline", "no-accessory", "host-hid", "host-storage", "accessory"),
        human_scenarios=("no-accessory", "host-hid", "host-storage", "accessory"),
    ),
    ComponentGate(
        prefix="app_matrix_",
        component="Apps/Google Photos M8.164",
        required_scenarios=(
            "photos-baseline",
            "photos-launch",
            "photos-permission",
            "photos-passive-watch",
            "drm-protected-playback",
            "representative-app-launch",
            "representative-app-network",
            "representative-app-media",
            "representative-app-background",
        ),
        human_scenarios=(
            "photos-launch",
            "photos-permission",
            "photos-passive-watch",
            "drm-protected-playback",
            "representative-app-launch",
            "representative-app-network",
            "representative-app-media",
            "representative-app-background",
        ),
        optional_scenarios=("photos-sync",),
        note=(
            "Google Photos backup/sync/account-dependent behavior is closed by M8.168 human evidence by default; "
            "broader representative-app ecosystem quality remains outside this Photos-only lane."
        ),
    ),
]


@dataclass(frozen=True)
class ArtifactAudit:
    path: Path
    component: str
    scenario: str
    package_name: str
    operator_log: Path | None
    lane_result: str
    strict_log_reviewed: str
    artifact_summary_reviewed: str
    strict_hits: int
    review_items: tuple[str, ...]


def component_gates(require_photos_sync_artifact: bool) -> list[ComponentGate]:
    gates: list[ComponentGate] = []
    for gate in BASE_COMPONENT_GATES:
        if gate.prefix == "app_matrix_" and require_photos_sync_artifact:
            gates.append(
                ComponentGate(
                    prefix=gate.prefix,
                    component=gate.component,
                    required_scenarios=gate.required_scenarios + ("photos-sync",),
                    human_scenarios=gate.human_scenarios + ("photos-sync",),
                    optional_scenarios=(),
                    note="photos-sync artifact is explicitly required for this audit run.",
                )
            )
        else:
            gates.append(gate)
    return gates


def read_text(path: Path, limit: int = 200000) -> str:
    if not path.exists() or not path.is_file():
        return ""
    return path.read_text(encoding="utf-8", errors="replace")[:limit]


def gate_for_artifact(path: Path, gates: list[ComponentGate]) -> ComponentGate | None:
    for gate in gates:
        if path.name.startswith(gate.prefix):
            return gate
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
            for gate in gates:
                if gate.component == component:
                    return gate
    return None


def artifact_dirs(
    artifact_root: Path,
    gates: list[ComponentGate],
    since: str | None,
    explicit_artifacts: list[Path] | None = None,
) -> list[Path]:
    dirs: list[Path] = []
    if artifact_root.exists():
        dirs = [
            path for path in sorted(artifact_root.iterdir())
            if path.is_dir() and gate_for_artifact(path, gates)
        ]
    if since:
        dirs = [path for path in dirs if path.name >= since]
    if explicit_artifacts:
        dirs.extend(path for path in explicit_artifacts if path.is_dir() and gate_for_artifact(path, gates))
    unique: dict[str, Path] = {}
    for path in dirs:
        try:
            key = str(path.resolve(strict=False))
        except OSError:
            key = str(path.absolute())
        unique[key] = path
    return [unique[key] for key in sorted(unique)]


def parse_field(text: str, key: str) -> str:
    match = re.search(rf"^{re.escape(key)}\s*[:=]\s*(.*)$", text, re.M)
    return match.group(1).strip() if match else ""


def invalid_representative_package(package_name: str) -> bool:
    normalized = package_name.strip().lower()
    return normalized in INVALID_PACKAGE_VALUES or normalized.startswith("package_under_review")


def parse_package_list(raw: str | None) -> list[str]:
    if not raw:
        return []
    packages: list[str] = []
    for value in raw.replace(",", " ").split():
        value = value.strip()
        if value:
            packages.append(value)
    return packages


def scenario_from_name(path: Path, gate: ComponentGate) -> str:
    suffix = path.name[len(gate.prefix):] if path.name.startswith(gate.prefix) else path.name
    candidates = sorted(
        gate.required_scenarios + gate.optional_scenarios + ("preflight",),
        key=len,
        reverse=True,
    )
    for scenario in candidates:
        normalized = scenario.replace("-", "_")
        if (
            suffix == scenario
            or suffix == normalized
            or suffix.startswith(f"{scenario}_")
            or suffix.startswith(f"{normalized}_")
            or f"_{scenario}_" in suffix
            or f"_{normalized}_" in suffix
        ):
            return scenario
    return ""


def scenario_from_operator_log(operator_text: str) -> str:
    raw = parse_field(operator_text, "scenario")
    if not raw:
        return ""
    return raw.split()[0]


def strict_hit_count(path: Path) -> int:
    count = 0
    for strict_name in STRICT_NAMES:
        for strict_file in sorted(path.glob(f"**/{strict_name}")):
            count += sum(1 for line in read_text(strict_file).splitlines() if line.strip())
    return count


def audit_artifact(path: Path, gate: ComponentGate) -> ArtifactAudit:
    operator_log = path / "operator_log.txt"
    operator_text = read_text(operator_log, limit=60000)
    if not operator_text:
        nested_logs = sorted(path.glob("*/operator_log.txt"))
        if nested_logs:
            operator_log = nested_logs[0]
            operator_text = read_text(operator_log, limit=60000)

    scenario = scenario_from_operator_log(operator_text) or scenario_from_name(path, gate)
    if not scenario and gate.prefix == "component_validation_preflight_":
        scenario = "preflight"

    lane_result = parse_field(operator_text, "lane_result").lower()
    strict_reviewed = parse_field(operator_text, "strict_log_reviewed").lower()
    summary_reviewed = parse_field(operator_text, "artifact_summary_reviewed").lower()
    hits = strict_hit_count(path)
    package_name = parse_field(operator_text, "package")

    review_items: list[str] = []
    if not scenario:
        review_items.append("scenario not identified from artifact name or operator_log")
    elif scenario not in gate.required_scenarios and scenario not in gate.optional_scenarios:
        review_items.append(f"scenario {scenario!r} is not expected for {gate.component}")

    if not operator_text:
        review_items.append("operator_log.txt missing or empty")
    if not lane_result:
        review_items.append("lane_result missing from operator_log result decision")
    elif lane_result != "pass":
        review_items.append(f"lane_result is {lane_result!r}, not 'pass'")
    if strict_reviewed != "yes":
        review_items.append("strict_log_reviewed is not 'yes'")
    if summary_reviewed != "yes":
        review_items.append("artifact_summary_reviewed is not 'yes'")
    if scenario in gate.human_scenarios and "lane_result:" not in operator_text and "lane_result=" not in operator_text:
        review_items.append("human-assisted scenario lacks worksheet result decision")
    if scenario in PACKAGE_REQUIRED_SCENARIOS and invalid_representative_package(package_name):
        review_items.append("representative-app scenario requires a concrete named package in operator_log.txt")
    if hits:
        review_items.append(f"strict filter files contain {hits} non-empty line(s)")

    return ArtifactAudit(
        path=path,
        component=gate.component,
        scenario=scenario or "(unknown)",
        package_name=package_name or "(missing)",
        operator_log=operator_log if operator_text else None,
        lane_result=lane_result or "(missing)",
        strict_log_reviewed=strict_reviewed or "(missing)",
        artifact_summary_reviewed=summary_reviewed or "(missing)",
        strict_hits=hits,
        review_items=tuple(review_items),
    )


def rel(path: Path, root: Path) -> str:
    try:
        return str(path.relative_to(root))
    except ValueError:
        return str(path)


def md_escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace("|", "\\|").replace("\n", "\\n")


def component_status(
    gate: ComponentGate,
    audits: list[ArtifactAudit],
    expected_representative_packages: list[str],
) -> tuple[str, list[str]]:
    observed = {audit.scenario for audit in audits if not audit.scenario.startswith("(")}
    missing = [scenario for scenario in gate.required_scenarios if scenario not in observed]
    stop_items = [
        f"{audit.path.name}: {audit.strict_hits} strict line(s)"
        for audit in audits
        if audit.strict_hits
    ]
    stop_items.extend(
        f"{audit.path.name}: lane_result={audit.lane_result}"
        for audit in audits
        if audit.lane_result == "fail"
    )
    review_items = [
        f"{audit.path.name}: {item}"
        for audit in audits
        for item in audit.review_items
        if not item.startswith("strict filter files contain")
    ]
    if gate.prefix == "app_matrix_" and expected_representative_packages:
        invalid_expected = [
            package for package in expected_representative_packages
            if invalid_representative_package(package)
        ]
        for package in invalid_expected:
            review_items.append(f"representative package set contains placeholder/invalid package: {package}")

        concrete_expected = [
            package for package in expected_representative_packages
            if not invalid_representative_package(package)
        ]
        for package in concrete_expected:
            for scenario in sorted(PACKAGE_REQUIRED_SCENARIOS):
                if not any(
                    audit.scenario == scenario and audit.package_name == package
                    for audit in audits
                ):
                    review_items.append(
                        f"missing representative-app artifact for package={package} scenario={scenario}"
                    )

    if stop_items:
        return "STOP_REVIEW", stop_items
    if missing:
        return "MISSING_REQUIRED_SCENARIOS", [f"missing scenario: {scenario}" for scenario in missing]
    if review_items:
        return "REVIEW_REQUIRED", review_items
    if audits:
        return "PASS_CANDIDATE", ["all required scenarios have reviewed pass decisions; confirm lane-specific evidence manually"]
    return "NO_ARTIFACTS", ["no artifact directory found for this component"]


def render_audit(
    gates: list[ComponentGate],
    audits: list[ArtifactAudit],
    artifact_root: Path,
    since: str | None,
    require_photos_sync_artifact: bool,
    expected_representative_packages: list[str],
) -> str:
    now = dt.datetime.now(dt.timezone.utc).astimezone().isoformat(timespec="seconds")
    by_component: dict[str, list[ArtifactAudit]] = {gate.component: [] for gate in gates}
    for audit in audits:
        by_component.setdefault(audit.component, []).append(audit)

    lines = [
        "# TB321FU component evidence audit",
        "",
        f"- generated_at: `{now}`",
        f"- artifact_root: `{artifact_root}`",
        f"- since: `{since or '(none)'}`",
        f"- artifact_count: `{len(audits)}`",
        f"- require_photos_sync_artifact: `{str(require_photos_sync_artifact).lower()}`",
        f"- representative_packages: `{', '.join(expected_representative_packages) or '(not specified)'}`",
        "",
        "## interpretation boundary",
        "",
        "This audit does not prove commercial-quality runtime behavior by itself. It only checks",
        "whether the expected evidence set is present, whether operator result decisions were",
        "recorded, and whether generic strict-stop files contain lines. `PASS_CANDIDATE` still",
        "requires lane-specific review against the milestone plan and human observations.",
        "",
        "## component summary",
        "",
        "| component | status | artifacts | observed scenarios | required missing | primary review item |",
        "| --- | --- | ---: | --- | --- | --- |",
    ]

    component_details: list[tuple[ComponentGate, list[ArtifactAudit], str, list[str]]] = []
    for gate in gates:
        gate_audits = by_component.get(gate.component, [])
        status, items = component_status(gate, gate_audits, expected_representative_packages)
        component_details.append((gate, gate_audits, status, items))
        observed = sorted({audit.scenario for audit in gate_audits})
        missing = [scenario for scenario in gate.required_scenarios if scenario not in observed]
        lines.append(
            "| "
            + " | ".join(
                [
                    md_escape(gate.component),
                    f"`{status}`",
                    str(len(gate_audits)),
                    md_escape(", ".join(observed) if observed else "(none)"),
                    md_escape(", ".join(missing) if missing else "(none)"),
                    md_escape(items[0] if items else "(none)"),
                ]
            )
            + " |"
        )
    lines.append("")

    lines.append("## component details")
    lines.append("")
    for gate, gate_audits, status, items in component_details:
        lines.extend([
            f"### {gate.component}",
            "",
            f"- status: `{status}`",
            f"- required_scenarios: `{', '.join(gate.required_scenarios)}`",
            f"- human_scenarios: `{', '.join(gate.human_scenarios) or '(none)'}`",
        ])
        if gate.optional_scenarios:
            lines.append(f"- optional_scenarios: `{', '.join(gate.optional_scenarios)}`")
        if gate.prefix == "app_matrix_":
            observed_packages = sorted(
                {
                    audit.package_name for audit in gate_audits
                    if audit.scenario in PACKAGE_REQUIRED_SCENARIOS
                }
            )
            lines.append(f"- expected_representative_packages: `{', '.join(expected_representative_packages) or '(not specified)'}`")
            lines.append(f"- observed_representative_packages: `{', '.join(observed_packages) or '(none)'}`")
        if gate.note:
            lines.append(f"- note: {gate.note}")
        if items:
            lines.append("- review_items:")
            for item in items:
                lines.append(f"  - {item}")
        else:
            lines.append("- review_items: `(none)`")
        lines.append("")

        if not gate_audits:
            lines.extend(["No artifacts found.", ""])
            continue

        lines.extend([
            "| artifact | scenario | package | lane_result | strict_reviewed | summary_reviewed | strict_hits |",
            "| --- | --- | --- | --- | --- | --- | ---: |",
        ])
        for audit in gate_audits:
            lines.append(
                "| "
                + " | ".join(
                    [
                        f"`{md_escape(rel(audit.path, artifact_root))}`",
                        md_escape(audit.scenario),
                        md_escape(audit.package_name),
                        md_escape(audit.lane_result),
                        md_escape(audit.strict_log_reviewed),
                        md_escape(audit.artifact_summary_reviewed),
                        str(audit.strict_hits),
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
        "--artifact-dir",
        type=Path,
        action="append",
        default=[],
        help="Explicit artifact directory to include even when its name does not use a standard lane prefix. May be repeated.",
    )
    parser.add_argument(
        "--require-photos-sync-artifact",
        action="store_true",
        help="Require an M8.164 photos-sync artifact instead of accepting the M8.168 human completion boundary.",
    )
    parser.add_argument(
        "--representative-packages",
        help="Space- or comma-separated package set expected for representative-app scenarios.",
    )
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    gates = component_gates(args.require_photos_sync_artifact)
    artifacts = artifact_dirs(args.artifact_root, gates, args.since, args.artifact_dir)
    expected_representative_packages = parse_package_list(args.representative_packages)
    audits = [
        audit_artifact(artifact, gate_for_artifact(artifact, gates))  # type: ignore[arg-type]
        for artifact in artifacts
    ]
    text = render_audit(
        gates,
        audits,
        args.artifact_root,
        args.since,
        args.require_photos_sync_artifact,
        expected_representative_packages,
    )

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(text, encoding="utf-8")
    print(args.output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
