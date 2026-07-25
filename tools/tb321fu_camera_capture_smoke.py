#!/usr/bin/env python3
"""Collect capture-smoke evidence for TB321FU camera regression lanes."""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
PHOTO_MODE_TAP = "570 2320"
SHUTTER_TAP = "800 2130"


def run(cmd: list[str], *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
        timeout=timeout,
        check=False,
    )


def adb(serial: str, args: list[str], *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return run(["adb", "-s", serial, *args], timeout=timeout)


def adb_shell(serial: str, command: str, *, timeout: int = 40) -> subprocess.CompletedProcess[str]:
    return adb(serial, ["shell", command], timeout=timeout)


def write(path: Path, content: str) -> None:
    path.write_text(content if content.endswith("\n") else content + "\n", encoding="utf-8")


def list_camera_files(serial: str, *, min_epoch: int | None = None) -> list[str]:
    proc = adb_shell(
        serial,
        "for f in /storage/self/primary/DCIM/Camera/*; do if [ -f \"$f\" ]; then stat -c '%Y %n' \"$f\"; fi; done",
        timeout=30,
    )
    files: list[str] = []
    for line in proc.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        parts = line.split(maxsplit=1)
        if len(parts) != 2:
            continue
        try:
            mtime = int(float(parts[0]))
        except ValueError:
            continue
        if min_epoch is not None and mtime < min_epoch:
            continue
        files.append(Path(parts[1]).name)
    files.sort()
    return files


def list_media_rows(serial: str, limit: int = 20) -> list[str]:
    # Do not use `content query` here. On current TB321FU Android userspace it
    # can crash app_process because BOOTCLASSPATH/DEX2OATBOOTCLASSPATH are
    # absent in the shell environment, which pollutes camera-regression logs.
    del serial, limit
    return []


def wait_for_new_camera_files(
    serial: str,
    before: list[str],
    before_epoch: int,
    *,
    timeout_s: int = 15,
) -> tuple[list[str], list[str]]:
    before_set = set(before)
    deadline = time.monotonic() + timeout_s
    current = list_camera_files(serial)
    added = [
        name for name in list_camera_files(serial, min_epoch=before_epoch)
        if name not in before_set
    ]
    while not added and time.monotonic() < deadline:
        time.sleep(1)
        current = list_camera_files(serial)
        added = [
            name for name in list_camera_files(serial, min_epoch=before_epoch)
            if name not in before_set
        ]
    return current, added


def collect_camera_health(serial: str) -> dict[str, str]:
    probes = {
        "runtime_state.txt": "echo device_date=$(date -Iseconds); "
        "echo slot=$(getprop ro.boot.slot_suffix); "
        "echo boot_completed=$(getprop sys.boot_completed); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo boot_reason=$(getprop sys.boot.reason); "
        "echo service_adb_root=$(getprop service.adb.root); "
        "settings get global wifi_on; "
        "settings get global bluetooth_on",
        "camera_services.txt": "getprop 2>&1 | grep -Ei 'init\\.svc.*camera|init\\.svc.*cameraserver' | sort || true; "
        "echo '===service list==='; service list 2>&1 | grep -Ei 'camera|media.camera' || true; "
        "echo '===ps camera==='; ps -A -Z 2>&1 | grep -Ei 'cameraserver|camera.provider|camx|media.module' | grep -v grep || true; "
        "echo '===cmd media.camera read-only==='; cmd media.camera get-rotate-and-crop 2>&1 || true; "
        "cmd media.camera get-autoframing 2>&1 || true; "
        "cmd media.camera get-image-dump-mask 2>&1 || true",
        "camera_dumpsys.txt": "dumpsys media.camera 2>&1",
    }
    return {name: adb_shell(serial, command, timeout=60).stdout for name, command in probes.items()}


def parse_epoch(line: str) -> int | None:
    match = re.match(r"\s*(\d+)(?:\.\d+)?\s", line)
    if not match:
        return None
    try:
        return int(match.group(1))
    except ValueError:
        return None


@dataclass
class CaptureResult:
    before: list[str]
    added: list[str]
    after: list[str]
    before_media_rows: list[str]
    after_media_rows: list[str]
    before_health: dict[str, str]
    after_health: dict[str, str]
    launch_output: list[str]
    logcat_focus: list[str]
    logcat_strict: list[str]


def collect_capture(serial: str, before_epoch: int) -> CaptureResult:
    pre = list_camera_files(serial)
    pre_rows = list_media_rows(serial)
    before_health = collect_camera_health(serial)

    focus_pattern = re.compile(
        r"camera|cameraserver|camx|chi|qti\.camera|Aperture|BitML|qseg|nsp",
        re.I,
    )
    strict_pattern = re.compile(
        r"FATAL EXCEPTION.*(vendor\.qti\.camera|camera\.provider|cameraserver|camx|chi)|"
        r"am_crash.*(vendor\.qti\.camera|camera\.provider|cameraserver|camx|chi)|"
        r"am_anr.*(vendor\.qti\.camera|camera\.provider|cameraserver|camx|chi)|"
        r"Fatal signal.*(vendor\.qti\.camera|camera\.provider|cameraserver|camx|chi)|"
        r"crash_dump.*(vendor\.qti\.camera|camera\.provider|cameraserver|camx|chi)|"
        r"Abort message.*(vendor\.qti\.camera|camera\.provider|cameraserver|camx|chi|SegNodePostPipelineCreate)|"
        r"provider-service_64.*(has died|died|crash|fatal)|"
        r"SegNodePostPipelineCreate.*(fail|crash|abort|fatal|died)",
        re.I,
    )

    # Keep capture window deterministic.
    adb_shell(serial, "input keyevent KEYCODE_WAKEUP", timeout=10)
    adb_shell(serial, "wm dismiss-keyguard", timeout=10)
    time.sleep(1)
    adb_shell(serial, "logcat -c", timeout=20)
    adb_shell(serial, "am force-stop org.lineageos.aperture", timeout=20)

    launch_output: list[str] = []
    launch_output.append(adb_shell(serial, "wm size", timeout=10).stdout)
    launch_output.append(
        adb_shell(serial, "am start -n org.lineageos.aperture/.CameraActivity", timeout=20).stdout
    )
    time.sleep(4)
    launch_output.append(
        adb_shell(serial, f"input tap {PHOTO_MODE_TAP}", timeout=10).stdout
    )
    time.sleep(1)
    launch_output.append(
        adb_shell(serial, f"input tap {SHUTTER_TAP}", timeout=10).stdout
    )

    post, added = wait_for_new_camera_files(serial, pre, before_epoch)
    post_rows = list_media_rows(serial)
    after_health = collect_camera_health(serial)

    logcat = adb_shell(serial, "logcat -d -v epoch", timeout=60).stdout
    focus_lines: list[str] = []
    strict_lines: list[str] = []
    for line in logcat.splitlines():
        epoch = parse_epoch(line)
        if epoch is None or epoch < before_epoch:
            continue
        if focus_pattern.search(line):
            focus_lines.append(line)
        if strict_pattern.search(line):
            strict_lines.append(line)

    return CaptureResult(
        before=pre,
        added=added,
        after=post,
        before_media_rows=pre_rows,
        after_media_rows=post_rows,
        before_health=before_health,
        after_health=after_health,
        launch_output=launch_output,
        logcat_focus=focus_lines[-1200:],
        logcat_strict=strict_lines[-300:],
    )


def summarize(result: CaptureResult, before_epoch: int) -> str:
    added = result.added
    added_media = [line for line in result.after_media_rows if line not in set(result.before_media_rows)]
    before_has_two = "Number of camera devices: 2" in result.before_health.get("camera_dumpsys.txt", "")
    after_has_two = "Number of camera devices: 2" in result.after_health.get("camera_dumpsys.txt", "")
    lines = [
        f"before_epoch={before_epoch}",
        f"before_count={len(result.before)}",
        f"after_count={len(result.after)}",
        f"new_files={len(added)}",
        f"before_media_rows_count={len(result.before_media_rows)}",
        f"after_media_rows_count={len(result.after_media_rows)}",
        f"new_media_rows={len(added_media)}",
        "",
        "before_files:",
        *(result.before[-25:] if result.before else ["(none)"]),
        "",
        "after_files:",
        *(result.after[-50:] if result.after else ["(none)"]),
        "",
        "before_media_rows:",
        *(result.before_media_rows[:12] if result.before_media_rows else ["(none)"]),
        "",
        "after_media_rows:",
        *(result.after_media_rows[:12] if result.after_media_rows else ["(none)"]),
        "new_files_detected:",
        *(added if added else ["(none)"]),
        "",
        "new_media_rows_detected:",
        *(added_media if added_media else ["(none)"]),
        "",
        "provider_state_summary:",
        f"before_media_camera_has_two_devices={before_has_two}",
        f"after_media_camera_has_two_devices={after_has_two}",
        f"logcat_focus_count={len(result.logcat_focus)}",
        f"logcat_strict_count={len(result.logcat_strict)}",
    ]
    return "\n".join(lines) + "\n"


def evaluate_capture(result: CaptureResult, before_epoch: int) -> str:
    lines = []
    added = result.added
    added_media = [line for line in result.after_media_rows if line not in set(result.before_media_rows)]
    before_has_two = "Number of camera devices: 2" in result.before_health.get("camera_dumpsys.txt", "")
    after_has_two = "Number of camera devices: 2" in result.after_health.get("camera_dumpsys.txt", "")
    strict_critical = bool(result.logcat_strict)

    pass_capture = len(added) > 0
    pass_provider = before_has_two and after_has_two
    pass_strict = not strict_critical

    if pass_capture and pass_provider and pass_strict:
        lines.append("M8158_PASS_LIKELY")
    else:
        lines.append("M8158_UNCLEAR_OR_FAIL")

    lines.append(f"capture_gain_files={len(added)}")
    lines.append(f"capture_gain_media_rows={len(added_media)}")
    lines.append(f"media_camera_two_devices_before={before_has_two}")
    lines.append(f"media_camera_two_devices_after={after_has_two}")
    lines.append(f"segmentation_strict_present={strict_critical}")
    lines.append(f"logcat_strict_count={len(result.logcat_strict)}")
    lines.append(f"before_epoch={before_epoch}")
    lines.append("evidence=" +
                 ("new_file_gain observed; "
                  if pass_capture else "no_new_file_or_media_gain; ")
                 + ("media.camera two-device baseline retained; "
                    if pass_provider else "media.camera two-device baseline changed; ")
                 + ("no critical strict-segmentation crash in strict window." if pass_strict else "critical segmentation crash pattern seen in strict window.")
                 )
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    args = parser.parse_args()

    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)

    try:
        before_epoch = int(adb_shell(args.serial, "date +%s", timeout=10).stdout.strip() or "0")
        result = collect_capture(args.serial, before_epoch)
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        write(out_dir / "error.txt", f"{exc}\n")
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    for key, value in result.before_health.items():
        write(out_dir / f"before_{key}", value)
    for key, value in result.after_health.items():
        write(out_dir / f"after_{key}", value)
    write(out_dir / "camera_capture_pre_after.txt", "\n".join([
        "===before===",
        "\n".join(result.before),
        "",
        "===before media rows===",
        "\n".join(result.before_media_rows),
        "===after===",
        "\n".join(result.after),
        "",
        "===after media rows===",
        "\n".join(result.after_media_rows),
        "",
    ]))
    write(out_dir / "camera_capture_aperture_output.txt", "\n".join(result.launch_output))
    write(out_dir / "camera_capture_logcat_focus.txt", "\n".join(result.logcat_focus))
    write(out_dir / "camera_capture_strict.txt", "\n".join(result.logcat_strict))
    decision = evaluate_capture(result, before_epoch)
    summary = summarize(result, before_epoch)
    write(out_dir / "m8158_capture_decision.txt", decision)
    write(out_dir / "summary.txt", summary)

    print(out_dir)
    print(summary)
    return 0 if decision.startswith("M8158_PASS_LIKELY") else 1


if __name__ == "__main__":
    raise SystemExit(main())
