#!/usr/bin/env python3
"""Collect TB321FU camera matrix evidence without MediaStore shell queries.

This helper is intentionally conservative. Rear still capture can be automated
because M8.158 established stable Aperture PHOTO/shutter coordinates. Other
lanes are collected as human-assisted windows so the evidence does not depend
on brittle UI coordinates for camera switch, lens selection, or video mode.
"""

from __future__ import annotations

import argparse
import datetime as dt
import ipaddress
import json
import re
import subprocess
import time
from dataclasses import asdict, dataclass
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
DEFAULT_ACTIVITY = "org.lineageos.aperture/.CameraActivity"
SHUTTER_TAP = "800 2130"
STILL_IMAGE_CAMERA_ACTION = "android.media.action.STILL_IMAGE_CAMERA"
APERTURE_PACKAGE = "org.lineageos.aperture"
PRELAUNCH_STABLE_SAMPLES = 3
PRELAUNCH_IDLE_TIMEOUT_SECONDS = 15

IMAGE_EXTENSIONS = (".jpg", ".jpeg", ".dng", ".heic", ".webp")
VIDEO_EXTENSIONS = (".mp4", ".3gp", ".mkv", ".webm")


def run(cmd: list[str], *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        timeout=timeout,
        check=False,
    )


def run_bytes(cmd: list[str], *, timeout: int = 30) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=timeout,
        check=False,
    )


def adb(serial: str, args: list[str], *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return run(["adb", "-s", serial, *args], timeout=timeout)


def adb_shell(serial: str, command: str, *, timeout: int = 40) -> subprocess.CompletedProcess[str]:
    return adb(serial, ["shell", command], timeout=timeout)


def write(path: Path, content: str) -> None:
    path.write_text(content if content.endswith("\n") else content + "\n", encoding="utf-8")


def redact_ipv6(text: str) -> str:
    candidate = re.compile(
        r"(?i)(?<![0-9a-f:])(?:[0-9a-f]{0,4}:){2,7}[0-9a-f]{0,4}(?![0-9a-f:])"
    )

    def replace(match: re.Match[str]) -> str:
        value = match.group(0)
        try:
            return "<ipv6>" if ipaddress.ip_address(value).version == 6 else value
        except ValueError:
            return value

    return candidate.sub(replace, text)


def redact(text: str) -> str:
    text = re.sub(
        r"(?i)\b(access_token|refresh_token|id_token|auth|authorization|cookie|session|password|passwd|secret)\s*[:=]\s*\S+",
        r"\1 <redacted>",
        text,
    )
    text = re.sub(r"\b[A-Fa-f0-9]{48,}\b", "<long-hex>", text)
    text = re.sub(
        r"/data/app/(?:~~[^/\s]+/)?([^/\s]+)-[^/\s]+/",
        r"/data/app/<install-id>/\1/",
        text,
    )
    return redact_ipv6(text)


def operator_note(message: str) -> str:
    print(message, flush=True)
    return message


def shell_quote(value: str) -> str:
    return "'" + value.replace("'", "'\"'\"'") + "'"


@dataclass(frozen=True)
class MediaFile:
    mtime: int
    size: int
    path: str

    @property
    def name(self) -> str:
        return self.path.rsplit("/", 1)[-1]

    @property
    def kind(self) -> str:
        lower = self.name.lower()
        if lower.endswith(IMAGE_EXTENSIONS):
            return "image"
        if lower.endswith(VIDEO_EXTENSIONS):
            return "video"
        return "other"


@dataclass(frozen=True)
class PrelaunchGuard:
    ready: bool
    provider_pid_continuity: bool
    initial_camera_runtime_error_count: int
    initial_provider_pid: str
    final_provider_pid: str
    initial_open_client_count: int
    stable_idle_samples: int
    back_sent: bool
    output: tuple[str, ...]


def list_camera_files(serial: str, *, min_epoch: int | None = None) -> list[MediaFile]:
    proc = adb_shell(
        serial,
        "for f in /storage/self/primary/DCIM/Camera/*; do "
        "if [ -f \"$f\" ]; then stat -c '%Y %s %n' \"$f\"; fi; "
        "done 2>/dev/null",
        timeout=30,
    )
    files: list[MediaFile] = []
    for line in proc.stdout.splitlines():
        parts = line.strip().split(maxsplit=2)
        if len(parts) != 3:
            continue
        try:
            mtime = int(float(parts[0]))
            size = int(parts[1])
        except ValueError:
            continue
        if min_epoch is not None and mtime < min_epoch:
            continue
        files.append(MediaFile(mtime=mtime, size=size, path=parts[2]))
    return sorted(files, key=lambda item: (item.mtime, item.path))


def collect_probe_bundle(serial: str) -> dict[str, str]:
    probes = {
        "runtime_state.txt": (
            "echo device_date=$(date -Iseconds); "
            "echo serial=$(getprop ro.boot.serialno); "
            "echo product_device=$(getprop ro.product.device); "
            "echo slot=$(getprop ro.boot.slot_suffix); "
            "echo kernel_release=$(uname -r); "
            "echo boot_id=$(cat /proc/sys/kernel/random/boot_id); "
            "echo shell_uid=$(id -u); "
            "echo shell_id=$(id); "
            "echo selinux=$(getenforce); "
            "echo boot_completed=$(getprop sys.boot_completed); "
            "echo system_server_start_count=$(getprop sys.system_server.start_count); "
            "echo boot_reason=$(getprop sys.boot.reason); "
            "echo build_type=$(getprop ro.build.type); "
            "echo build_tags=$(getprop ro.build.tags); "
            "echo debuggable=$(getprop ro.debuggable); "
            "echo adb_root=$(getprop service.adb.root); "
            "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
            "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); "
            "echo display_rotation=$(settings get system user_rotation 2>/dev/null); "
            "wm size; wm density"
        ),
        "camera_services.txt": (
            "getprop 2>&1 | grep -Ei 'init\\.svc.*camera|init\\.svc.*cameraserver' | sort || true; "
            "echo '===pids==='; pidof vendor.qti.camera.provider-service_64 2>/dev/null || true; "
            "pidof cameraserver 2>/dev/null || true; "
            "echo '===ps camera==='; ps -A -Z 2>&1 | "
            "grep -Ei 'cameraserver|camera.provider|camx|media.module' | grep -v grep || true"
        ),
        "camera_dumpsys.txt": "dumpsys media.camera 2>&1",
        "aperture_package.txt": (
            "dumpsys package org.lineageos.aperture 2>&1 | "
            "sed -n '/requested permissions:/,/User 0:/p'"
        ),
        "aperture_appops.txt": "cmd appops get org.lineageos.aperture 2>&1 || true",
        "dcim_camera_listing.txt": (
            "ls -lt /storage/self/primary/DCIM/Camera 2>/dev/null | head -80 || true"
        ),
    }
    return {name: adb_shell(serial, command, timeout=70).stdout for name, command in probes.items()}


def parse_epoch(line: str) -> int | None:
    match = re.match(r"\s*(\d+)(?:\.\d+)?\s", line)
    if not match:
        return None
    try:
        return int(match.group(1))
    except ValueError:
        return None


def strict_camera_lines(logcat: str, since_epoch: int) -> list[str]:
    pattern = re.compile(
        r"FATAL EXCEPTION|"
        r"am_crash|"
        r"am_anr|"
        r"Fatal signal [0-9]+|"
        r"Watchdog.*system_server|"
        r"system_server.*(has died|died|restart)|"
        r"vendor\.camera-provider.*(SIGPIPE|SIGKILL|has died|died|restart)|"
        r"Unable to submit capture request.*Broken pipe|"
        r"crash_dump.*(vendor\.qti\.camera|camera\.provider|cameraserver|camx|chi)|"
        r"Abort message.*(vendor\.qti\.camera|camera\.provider|cameraserver|camx|chi|SegNodePostPipelineCreate)|"
        r"provider-service_64.*(has died|died|crash|fatal)|"
        r"SegNodePostPipelineCreate.*(fail|crash|abort|fatal|died)",
        re.I,
    )
    lines: list[str] = []
    for line in logcat.splitlines():
        epoch = parse_epoch(line)
        if epoch is None or epoch < since_epoch:
            continue
        if pattern.search(line):
            lines.append(line)
    return lines


def focus_camera_lines(logcat: str, since_epoch: int, limit: int = 1500) -> list[str]:
    pattern = re.compile(
        r"camera|cameraserver|camx|chi|qti\.camera|Aperture|CameraX|BitML|qseg|nsp|MediaCodec",
        re.I,
    )
    lines: list[str] = []
    for line in logcat.splitlines():
        epoch = parse_epoch(line)
        if epoch is None or epoch < since_epoch:
            continue
        if pattern.search(line):
            lines.append(line)
    return lines[-limit:]


def save_screencap(serial: str, path: Path) -> str:
    proc = run_bytes(["adb", "-s", serial, "exec-out", "screencap", "-p"], timeout=30)
    if proc.returncode != 0:
        return (proc.stdout + proc.stderr).decode("utf-8", errors="replace")
    path.write_bytes(proc.stdout)
    return ""


def new_files(before: list[MediaFile], after: list[MediaFile], since_epoch: int) -> list[MediaFile]:
    before_paths = {item.path for item in before}
    return [
        item for item in after
        if item.path not in before_paths and item.mtime >= since_epoch and item.size > 0
    ]


def wait_for_added_files(
    serial: str,
    before: list[MediaFile],
    since_epoch: int,
    *,
    timeout_s: int,
) -> tuple[list[MediaFile], list[MediaFile]]:
    deadline = time.monotonic() + timeout_s
    after = list_camera_files(serial)
    added = new_files(before, after, since_epoch)
    while not added and time.monotonic() < deadline:
        time.sleep(1)
        after = list_camera_files(serial)
        added = new_files(before, after, since_epoch)
    return after, added


def current_camera_state(camera_dumpsys: str) -> str:
    return camera_dumpsys.split(
        "**********Dumpsys from previous open session**********",
        1,
    )[0]


def open_camera_client_packages(camera_dumpsys: str) -> list[str]:
    return re.findall(
        r"^\s*Client package:\s*(\S+)\s*$",
        current_camera_state(camera_dumpsys),
        re.M,
    )


def prepare_camera_idle(
    serial: str,
    before_probe: dict[str, str],
) -> PrelaunchGuard:
    output: list[str] = []
    initial_dumpsys = before_probe.get("camera_dumpsys.txt", "")
    initial_provider_pid, _ = parse_camera_service_pids(
        before_probe.get("camera_services.txt", "")
    )
    initial_errors = count_camera_runtime_errors(initial_dumpsys)
    open_clients = open_camera_client_packages(initial_dumpsys)
    has_open_device = bool(
        re.search(r"Device [0-9]+ is open", current_camera_state(initial_dumpsys))
    )
    back_sent = False

    output.extend(
        [
            f"initial_provider_pid={initial_provider_pid}",
            f"initial_camera_runtime_error_count={initial_errors}",
            f"initial_open_client_count={len(open_clients)}",
        ]
    )
    if not initial_provider_pid:
        output.append("prelaunch_guard_failed=provider_pid_missing")
        return PrelaunchGuard(
            False, False, initial_errors, "", "", len(open_clients), 0, False, tuple(output)
        )
    if initial_errors:
        output.append("prelaunch_guard_failed=existing_camera_runtime_error")
        return PrelaunchGuard(
            False,
            True,
            initial_errors,
            initial_provider_pid,
            initial_provider_pid,
            len(open_clients),
            0,
            False,
            tuple(output),
        )
    if has_open_device and not open_clients:
        output.append("prelaunch_guard_failed=open_client_unidentified")
        return PrelaunchGuard(
            False,
            True,
            initial_errors,
            initial_provider_pid,
            initial_provider_pid,
            0,
            0,
            False,
            tuple(output),
        )

    if open_clients:
        if any(package != APERTURE_PACKAGE for package in open_clients):
            output.append("prelaunch_guard_failed=non_aperture_camera_client_open")
            return PrelaunchGuard(
                False,
                True,
                initial_errors,
                initial_provider_pid,
                initial_provider_pid,
                len(open_clients),
                0,
                False,
                tuple(output),
            )
        foreground = adb_shell(
            serial,
            "dumpsys activity activities 2>&1 | grep -m1 'mResumedActivity' || true",
            timeout=20,
        ).stdout
        output.append("foreground_aperture=" + str(APERTURE_PACKAGE in foreground).lower())
        if APERTURE_PACKAGE not in foreground:
            output.append("prelaunch_guard_failed=active_aperture_not_foreground")
            return PrelaunchGuard(
                False,
                True,
                initial_errors,
                initial_provider_pid,
                initial_provider_pid,
                len(open_clients),
                0,
                False,
                tuple(output),
            )
        adb_shell(serial, "input keyevent KEYCODE_BACK", timeout=10)
        back_sent = True
        output.append("graceful_back_sent=true")

    deadline = time.monotonic() + PRELAUNCH_IDLE_TIMEOUT_SECONDS
    stable_idle_samples = 0
    final_provider_pid = initial_provider_pid
    provider_pid_continuity = True
    sample = 0
    while time.monotonic() < deadline:
        sample += 1
        time.sleep(1)
        final_provider_pid = adb_shell(
            serial,
            "pidof vendor.qti.camera.provider-service_64 2>/dev/null || true",
            timeout=10,
        ).stdout.strip()
        camera_dumpsys = adb_shell(serial, "dumpsys media.camera 2>&1", timeout=70).stdout
        sample_errors = count_camera_runtime_errors(camera_dumpsys)
        sample_clients = open_camera_client_packages(camera_dumpsys)
        sample_has_open_device = bool(
            re.search(r"Device [0-9]+ is open", current_camera_state(camera_dumpsys))
        )
        sample_has_two_devices = "Number of camera devices: 2" in camera_dumpsys
        output.append(
            "sample="
            f"{sample},provider_pid={final_provider_pid or 'missing'},"
            f"open_clients={len(sample_clients)},errors={sample_errors},"
            f"two_devices={str(sample_has_two_devices).lower()}"
        )
        if final_provider_pid != initial_provider_pid:
            provider_pid_continuity = False
            output.append("prelaunch_guard_failed=provider_pid_changed")
            break
        if sample_errors:
            output.append("prelaunch_guard_failed=camera_runtime_error_appeared")
            break
        if not sample_clients and not sample_has_open_device and sample_has_two_devices:
            stable_idle_samples += 1
            if stable_idle_samples >= PRELAUNCH_STABLE_SAMPLES:
                output.append("prelaunch_guard_ready=true")
                break
        else:
            stable_idle_samples = 0

    ready = bool(
        provider_pid_continuity
        and stable_idle_samples >= PRELAUNCH_STABLE_SAMPLES
        and final_provider_pid == initial_provider_pid
    )
    if not ready and not any(line.startswith("prelaunch_guard_failed=") for line in output):
        output.append("prelaunch_guard_failed=idle_stability_timeout")
    return PrelaunchGuard(
        ready,
        provider_pid_continuity,
        initial_errors,
        initial_provider_pid,
        final_provider_pid,
        len(open_clients),
        stable_idle_samples,
        back_sent,
        tuple(output),
    )


def run_rear_still_auto(
    serial: str,
    activity: str,
    wait_s: int,
) -> tuple[list[str], bool]:
    output: list[str] = []
    output.append(
        adb_shell(
            serial,
            f"am start -a {STILL_IMAGE_CAMERA_ACTION} -n {shell_quote(activity)}",
            timeout=20,
        ).stdout
    )
    time.sleep(4)
    mode_probe = adb_shell(
        serial,
        "dumpsys media.camera 2>&1 | "
        "sed -n '/Device [0-9][0-9]* is open/,/  Device dump:/p' | "
        "grep -A2 -m1 'android.control.afMode ('",
        timeout=30,
    ).stdout
    output.append("===photo_mode_probe===\n" + mode_probe)
    photo_mode_confirmed = "[CONTINUOUS_PICTURE ]" in mode_probe
    if not photo_mode_confirmed:
        output.append("photo_mode_not_confirmed; shutter_pressed_best_effort")
    else:
        output.append("photo_mode_confirmed=true")
    output.append(adb_shell(serial, f"input tap {SHUTTER_TAP}", timeout=10).stdout)
    time.sleep(max(wait_s, 1))
    return output, photo_mode_confirmed


def run_manual_window(serial: str, activity: str, scenario: str, wait_s: int, *, no_launch: bool) -> list[str]:
    output: list[str] = []
    if not no_launch:
        output.append(adb_shell(serial, f"am start -n {shell_quote(activity)}", timeout=20).stdout)
    message = (
        f"TB321FU {scenario}: perform the requested camera action now; "
        f"collector waits {wait_s}s"
    )
    output.append(operator_note(message))
    remaining = wait_s
    while remaining > 0:
        step = min(5, remaining)
        time.sleep(step)
        remaining -= step
        if remaining > 0:
            output.append(operator_note(f"TB321FU {scenario}: {remaining}s remaining"))
    output.append(operator_note(f"TB321FU {scenario}: manual window closed"))
    return output


def summarize(
    expected_serial: str,
    scenario: str,
    host_start_iso: str,
    host_end_iso: str,
    before: list[MediaFile],
    after: list[MediaFile],
    added: list[MediaFile],
    strict: list[str],
    before_probe: dict[str, str],
    after_probe: dict[str, str],
    logcat_return: int,
    capture_screens: bool,
    photo_mode_confirmed: bool,
    prelaunch_guard: PrelaunchGuard,
) -> str:
    image_count = sum(1 for item in added if item.kind == "image")
    video_count = sum(1 for item in added if item.kind == "video")
    before_two = "Number of camera devices: 2" in before_probe.get("camera_dumpsys.txt", "")
    after_two = "Number of camera devices: 2" in after_probe.get("camera_dumpsys.txt", "")
    strict_ok = not strict
    before_provider_pid, before_cameraserver_pid = parse_camera_service_pids(
        before_probe.get("camera_services.txt", "")
    )
    after_provider_pid, after_cameraserver_pid = parse_camera_service_pids(
        after_probe.get("camera_services.txt", "")
    )
    provider_pid_continuity = bool(
        before_provider_pid and before_provider_pid == after_provider_pid
    )
    cameraserver_pid_continuity = bool(
        before_cameraserver_pid
        and before_cameraserver_pid == after_cameraserver_pid
    )
    before_camera_errors = count_camera_runtime_errors(
        before_probe.get("camera_dumpsys.txt", "")
    )
    after_camera_errors = count_camera_runtime_errors(
        after_probe.get("camera_dumpsys.txt", "")
    )
    new_camera_error_count = max(after_camera_errors - before_camera_errors, 0)
    before_state = parse_state(before_probe.get("runtime_state.txt", ""))
    after_state = parse_state(after_probe.get("runtime_state.txt", ""))
    required_state = {
        "serial": expected_serial,
        "product_device": "kirby",
        "slot": "_a",
        "kernel_release": "6.1.112",
        "shell_uid": "2000",
        "selinux": "Enforcing",
        "boot_completed": "1",
        "build_type": "userdebug",
        "build_tags": "release-keys",
        "debuggable": "1",
    }
    identity_values_ok = all(
        state.get(key) == expected
        for state in (before_state, after_state)
        for key, expected in required_state.items()
    )
    boot_id = before_state.get("boot_id", "")
    boot_continuity_ok = bool(
        re.fullmatch(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}", boot_id)
        and boot_id == after_state.get("boot_id")
    )
    system_server_continuity_ok = bool(
        before_state.get("system_server_start_count")
        and before_state.get("system_server_start_count")
        == after_state.get("system_server_start_count")
    )
    runtime_identity_ok = (
        identity_values_ok and boot_continuity_ok and system_server_continuity_ok
    )

    if scenario.endswith("still"):
        media_ok = image_count > 0
    elif scenario == "video":
        media_ok = video_count > 0
    else:
        media_ok = bool(added)

    rear_still_evidence_ok = scenario != "rear-still" or photo_mode_confirmed or image_count > 0

    if (
        media_ok
        and before_two
        and after_two
        and strict_ok
        and runtime_identity_ok
        and logcat_return == 0
        and rear_still_evidence_ok
        and provider_pid_continuity
        and cameraserver_pid_continuity
        and new_camera_error_count == 0
        and prelaunch_guard.ready
    ):
        result = "PASS_LIKELY"
    elif strict:
        result = "FAIL_CAMERA_STRICT_CRASH"
    else:
        result = "NEEDS_HUMAN_REVIEW"

    lines = [
        f"scenario={scenario}",
        f"result={result}",
        f"host_start_iso={host_start_iso}",
        f"host_end_iso={host_end_iso}",
        f"before_file_count={len(before)}",
        f"after_file_count={len(after)}",
        f"new_file_count={len(added)}",
        f"new_image_count={image_count}",
        f"new_video_count={video_count}",
        f"camera_two_devices_before={before_two}",
        f"camera_two_devices_after={after_two}",
        f"strict_camera_crash_count={len(strict)}",
        f"runtime_identity_continuity={str(runtime_identity_ok).lower()}",
        f"boot_id_continuity={str(boot_continuity_ok).lower()}",
        f"system_server_start_count_continuity={str(system_server_continuity_ok).lower()}",
        f"logcat_return={logcat_return}",
        f"capture_screens={str(capture_screens).lower()}",
        f"photo_mode_confirmed={str(photo_mode_confirmed).lower()}",
        f"rear_still_evidence_ok={str(rear_still_evidence_ok).lower()}",
        "logcat_focus_redacted=true",
        "probe_outputs_redacted=true",
        f"prelaunch_idle_ready={str(prelaunch_guard.ready).lower()}",
        f"prelaunch_provider_pid_continuity={str(prelaunch_guard.provider_pid_continuity).lower()}",
        f"prelaunch_initial_camera_runtime_error_count={prelaunch_guard.initial_camera_runtime_error_count}",
        f"prelaunch_initial_open_client_count={prelaunch_guard.initial_open_client_count}",
        f"prelaunch_stable_idle_samples={prelaunch_guard.stable_idle_samples}",
        f"prelaunch_graceful_back_sent={str(prelaunch_guard.back_sent).lower()}",
        f"camera_provider_pid_before={before_provider_pid}",
        f"camera_provider_pid_after={after_provider_pid}",
        f"camera_provider_pid_continuity={str(provider_pid_continuity).lower()}",
        f"cameraserver_pid_before={before_cameraserver_pid}",
        f"cameraserver_pid_after={after_cameraserver_pid}",
        f"cameraserver_pid_continuity={str(cameraserver_pid_continuity).lower()}",
        f"camera_runtime_error_count_before={before_camera_errors}",
        f"camera_runtime_error_count_after={after_camera_errors}",
        f"new_camera_runtime_error_count={new_camera_error_count}",
        "",
        "new_files:",
    ]
    if added:
        lines.extend(f"{item.mtime} {item.size} {item.kind} {item.path}" for item in added)
    else:
        lines.append("(none)")
    return "\n".join(lines) + "\n"


def parse_state(text: str) -> dict[str, str]:
    state: dict[str, str] = {}
    for line in text.splitlines():
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        state[key.strip()] = value.strip()
    return state


def parse_camera_service_pids(text: str) -> tuple[str, str]:
    lines = [line.strip() for line in text.splitlines()]
    try:
        index = lines.index("===pids===")
    except ValueError:
        return "", ""
    pids = [line for line in lines[index + 1 :] if line.isdigit()][:2]
    if len(pids) != 2:
        return "", ""
    return pids[0], pids[1]


def count_camera_runtime_errors(text: str) -> int:
    return text.count("Device status: ERROR") + text.count("Broken pipe (-32)")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument(
        "--scenario",
        required=True,
        choices=[
            "rear-still",
            "front-still",
            "wide-still",
            "video",
            "third-party-still",
            "third-party-video",
            "manual",
        ],
    )
    parser.add_argument("--activity", default=DEFAULT_ACTIVITY)
    parser.add_argument("--window-seconds", type=int, default=25)
    parser.add_argument("--file-wait-seconds", type=int, default=20)
    parser.add_argument("--no-launch", action="store_true")
    parser.add_argument(
        "--capture-screens",
        action="store_true",
        help="Save before/after screenshots; camera preview may contain scene data.",
    )
    args = parser.parse_args()

    out_dir: Path = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)

    host_start_iso = dt.datetime.now().astimezone().isoformat()
    since_epoch = int(adb_shell(args.serial, "date +%s", timeout=10).stdout.strip() or "0")
    before = list_camera_files(args.serial)
    before_probe = collect_probe_bundle(args.serial)
    if args.capture_screens:
        save_screencap(args.serial, out_dir / "before.png")

    prelaunch_guard = prepare_camera_idle(args.serial, before_probe)
    action_output = list(prelaunch_guard.output)
    photo_mode_confirmed = False
    if not prelaunch_guard.ready:
        action_output.append("prelaunch guard failed; activity not launched and shutter not pressed")
        after = list_camera_files(args.serial)
        added = []
    elif args.scenario == "rear-still":
        rear_output, photo_mode_confirmed = run_rear_still_auto(
            args.serial,
            args.activity,
            1,
        )
        action_output.extend(rear_output)
        after, added = wait_for_added_files(
            args.serial,
            before,
            since_epoch,
            timeout_s=args.file_wait_seconds,
        )
    else:
        action_output.extend(
            run_manual_window(
                args.serial,
                args.activity,
                args.scenario,
                args.window_seconds,
                no_launch=args.no_launch,
            )
        )
        after, added = wait_for_added_files(
            args.serial,
            before,
            since_epoch,
            timeout_s=args.file_wait_seconds,
        )

    if args.capture_screens:
        save_screencap(args.serial, out_dir / "after.png")
    after_probe = collect_probe_bundle(args.serial)
    logcat_proc = adb_shell(
        args.serial,
        f"logcat -d -b main,system,crash,events -v epoch -T '{since_epoch}.000'",
        timeout=80,
    )
    logcat = logcat_proc.stdout
    strict = strict_camera_lines(logcat, since_epoch)
    focus = focus_camera_lines(logcat, since_epoch)

    for prefix, bundle in (("before", before_probe), ("after", after_probe)):
        for name, content in bundle.items():
            write(out_dir / f"{prefix}_{name}", redact(content))

    write(out_dir / "action_output.txt", redact("\n".join(action_output)))
    write(
        out_dir / "prelaunch_guard.env",
        "\n".join(
            [
                "schema=tb321fu_camera_prelaunch_guard_v1",
                f"ready={str(prelaunch_guard.ready).lower()}",
                "provider_pid_continuity="
                f"{str(prelaunch_guard.provider_pid_continuity).lower()}",
                "initial_camera_runtime_error_count="
                f"{prelaunch_guard.initial_camera_runtime_error_count}",
                f"initial_provider_pid={prelaunch_guard.initial_provider_pid}",
                f"final_provider_pid={prelaunch_guard.final_provider_pid}",
                f"initial_open_client_count={prelaunch_guard.initial_open_client_count}",
                f"stable_idle_samples={prelaunch_guard.stable_idle_samples}",
                f"graceful_back_sent={str(prelaunch_guard.back_sent).lower()}",
            ]
        ),
    )
    write(out_dir / "before_files.json", json.dumps([asdict(item) for item in before], indent=2))
    write(out_dir / "after_files.json", json.dumps([asdict(item) for item in after], indent=2))
    write(out_dir / "new_files.json", json.dumps([asdict(item) for item in added], indent=2))
    write(out_dir / "logcat_focus.txt", redact("\n".join(focus)))
    write(out_dir / "logcat_strict.txt", redact("\n".join(strict)))
    write(
        out_dir / "logcat_collection_status.env",
        f"start_epoch={since_epoch}\nlogcat_return={logcat_proc.returncode}",
    )
    host_end_iso = dt.datetime.now().astimezone().isoformat()
    summary = summarize(
        args.serial,
        args.scenario,
        host_start_iso,
        host_end_iso,
        before,
        after,
        added,
        strict,
        before_probe,
        after_probe,
        logcat_proc.returncode,
        args.capture_screens,
        photo_mode_confirmed,
        prelaunch_guard,
    )
    write(out_dir / "summary.txt", summary)

    print(out_dir)
    print(summary)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
