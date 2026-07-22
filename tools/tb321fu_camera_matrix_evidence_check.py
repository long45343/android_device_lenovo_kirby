#!/usr/bin/env python3
"""Fail-closed checker for a TB321FU automated camera rear-still artifact."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path


def read(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def values(path: Path) -> dict[str, str]:
    result: dict[str, str] = {}
    for line in read(path).splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            result[key.strip()] = value.strip()
    return result


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def camera_service_pids(path: Path) -> tuple[str, str]:
    lines = [line.strip() for line in read(path).splitlines()]
    try:
        index = lines.index("===pids===")
    except ValueError:
        return "", ""
    pids = [line for line in lines[index + 1 :] if line.isdigit()][:2]
    if len(pids) != 2:
        return "", ""
    return pids[0], pids[1]


def camera_runtime_error_count(path: Path) -> int:
    content = read(path)
    return content.count("Device status: ERROR") + content.count("Broken pipe (-32)")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument("--serial", default="HA2C5K1V")
    parser.add_argument("--kernel-release", default="6.1.112")
    args = parser.parse_args()

    artifact = args.artifact_dir.resolve()
    tool_dir = Path(__file__).resolve().parent
    lane = tool_dir / "tb321fu_camera_matrix_lane.sh"
    collector = tool_dir / "tb321fu_camera_matrix_collect.py"
    failures: list[str] = []

    required = [
        "adb_state.txt",
        "summary.txt",
        "before_runtime_state.txt",
        "after_runtime_state.txt",
        "before_camera_services.txt",
        "after_camera_services.txt",
        "before_camera_dumpsys.txt",
        "after_camera_dumpsys.txt",
        "prelaunch_guard.env",
        "new_files.json",
        "logcat_strict.txt",
        "logcat_collection_status.env",
        "source_contract_sha256.env",
    ]
    for name in required:
        if not (artifact / name).is_file():
            failures.append(f"missing_file:{name}")

    if read(artifact / "adb_state.txt").strip() != "device":
        failures.append("adb_state_not_device")
    if (artifact / "host_adb_devices.txt").exists():
        failures.append("unscoped_host_adb_inventory_present")

    summary = values(artifact / "summary.txt")
    expected_summary = {
        "scenario": "rear-still",
        "result": "PASS_LIKELY",
        "camera_two_devices_before": "True",
        "camera_two_devices_after": "True",
        "strict_camera_crash_count": "0",
        "runtime_identity_continuity": "true",
        "boot_id_continuity": "true",
        "system_server_start_count_continuity": "true",
        "logcat_return": "0",
        "capture_screens": "false",
        "photo_mode_confirmed": "true",
        "logcat_focus_redacted": "true",
        "probe_outputs_redacted": "true",
        "camera_provider_pid_continuity": "true",
        "cameraserver_pid_continuity": "true",
        "new_camera_runtime_error_count": "0",
        "prelaunch_idle_ready": "true",
        "prelaunch_provider_pid_continuity": "true",
        "prelaunch_initial_camera_runtime_error_count": "0",
    }
    for key, expected in expected_summary.items():
        if summary.get(key) != expected:
            failures.append(f"summary_{key}:{summary.get(key, 'missing')}")
    try:
        if int(summary.get("new_image_count", "0")) < 1:
            failures.append("no_new_image")
    except ValueError:
        failures.append("new_image_count_invalid")

    states = [
        values(artifact / "before_runtime_state.txt"),
        values(artifact / "after_runtime_state.txt"),
    ]
    expected_state = {
        "serial": args.serial,
        "product_device": "kirby",
        "slot": "_a",
        "kernel_release": args.kernel_release,
        "shell_uid": "2000",
        "selinux": "Enforcing",
        "boot_completed": "1",
        "build_type": "userdebug",
        "build_tags": "release-keys",
        "debuggable": "1",
    }
    for index, state in enumerate(states):
        for key, expected in expected_state.items():
            if state.get(key) != expected:
                failures.append(f"state{index}_{key}:{state.get(key, 'missing')}")
    boot_ids = [state.get("boot_id", "") for state in states]
    if not re.fullmatch(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}", boot_ids[0]):
        failures.append("boot_id_invalid")
    if boot_ids[0] != boot_ids[1]:
        failures.append("boot_id_continuity_failed")
    if not states[0].get("system_server_start_count") or (
        states[0].get("system_server_start_count")
        != states[1].get("system_server_start_count")
    ):
        failures.append("system_server_start_count_continuity_failed")

    if any(line.strip() for line in read(artifact / "logcat_strict.txt").splitlines()):
        failures.append("logcat_strict_nonempty")
    if values(artifact / "logcat_collection_status.env").get("logcat_return") != "0":
        failures.append("logcat_collection_failed")

    prelaunch = values(artifact / "prelaunch_guard.env")
    if prelaunch.get("schema") != "tb321fu_camera_prelaunch_guard_v1":
        failures.append("prelaunch_guard_schema")
    for key, expected in (
        ("ready", "true"),
        ("provider_pid_continuity", "true"),
        ("initial_camera_runtime_error_count", "0"),
    ):
        if prelaunch.get(key) != expected:
            failures.append(f"prelaunch_guard_{key}:{prelaunch.get(key, 'missing')}")
    initial_guard_pid = prelaunch.get("initial_provider_pid", "")
    final_guard_pid = prelaunch.get("final_provider_pid", "")
    if not initial_guard_pid.isdigit() or initial_guard_pid != final_guard_pid:
        failures.append(
            f"prelaunch_guard_provider_pid:{initial_guard_pid or 'missing'}:"
            f"{final_guard_pid or 'missing'}"
        )
    try:
        if int(prelaunch.get("stable_idle_samples", "0")) < 3:
            failures.append("prelaunch_guard_stable_idle_samples")
    except ValueError:
        failures.append("prelaunch_guard_stable_idle_samples_invalid")
    try:
        initial_open_clients = int(prelaunch.get("initial_open_client_count", "-1"))
    except ValueError:
        initial_open_clients = -1
        failures.append("prelaunch_guard_initial_open_client_count_invalid")
    if initial_open_clients > 0 and prelaunch.get("graceful_back_sent") != "true":
        failures.append("prelaunch_guard_active_client_without_graceful_back")

    before_provider, before_cameraserver = camera_service_pids(
        artifact / "before_camera_services.txt"
    )
    after_provider, after_cameraserver = camera_service_pids(
        artifact / "after_camera_services.txt"
    )
    if not before_provider or before_provider != after_provider:
        failures.append(
            f"camera_provider_pid_continuity:{before_provider or 'missing'}:"
            f"{after_provider or 'missing'}"
        )
    if not before_cameraserver or before_cameraserver != after_cameraserver:
        failures.append(
            f"cameraserver_pid_continuity:{before_cameraserver or 'missing'}:"
            f"{after_cameraserver or 'missing'}"
        )

    before_camera_errors = camera_runtime_error_count(
        artifact / "before_camera_dumpsys.txt"
    )
    after_camera_errors = camera_runtime_error_count(
        artifact / "after_camera_dumpsys.txt"
    )
    if before_camera_errors:
        failures.append(f"existing_camera_runtime_errors:{before_camera_errors}")
    if after_camera_errors > before_camera_errors:
        failures.append(
            f"new_camera_runtime_errors:{before_camera_errors}:{after_camera_errors}"
        )

    try:
        new_files = json.loads(read(artifact / "new_files.json"))
    except json.JSONDecodeError:
        new_files = []
        failures.append("new_files_json_invalid")
    images = [
        item
        for item in new_files
        if isinstance(item, dict)
        and item.get("size", 0) > 0
        and str(item.get("path", "")).startswith("/storage/self/primary/DCIM/Camera/")
        and str(item.get("path", "")).lower().endswith((".jpg", ".jpeg", ".dng", ".heic", ".webp"))
    ]
    if not images:
        failures.append("new_image_metadata_missing")

    contract = values(artifact / "source_contract_sha256.env")
    if contract.get("source_contract_schema") != "tb321fu_camera_matrix_source_v1":
        failures.append("source_contract_schema")
    archived_sources = artifact / "source_contract"
    for key, path in (("lane_sha256", lane), ("collector_sha256", collector)):
        archived = archived_sources / path.name
        contract_path = archived if archived.is_file() else path
        if not contract_path.is_file() or contract.get(key) != sha256(contract_path):
            failures.append(f"source_contract_{key}")

    result = "pass" if not failures else "fail"
    print("schema=tb321fu_camera_matrix_evidence_check_v1")
    print(f"artifact_dir={artifact}")
    print(f"result={result}")
    print(f"failure_count={len(failures)}")
    for failure in failures:
        print(f"failure={failure}")
    return 0 if result == "pass" else 10


if __name__ == "__main__":
    raise SystemExit(main())
