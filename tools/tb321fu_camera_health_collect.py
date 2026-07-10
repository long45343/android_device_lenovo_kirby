#!/usr/bin/env python3
"""Collect read-only TB321FU camera service and capability health evidence."""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"


def run(cmd: list[str], *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        timeout=timeout,
        check=False,
    )


def adb(serial: str, args: list[str], *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return run(["adb", "-s", serial, *args], timeout=timeout)


def adb_shell(serial: str, command: str, *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return adb(serial, ["shell", command], timeout=timeout)


def write(path: Path, content: str) -> None:
    path.write_text(content if content.endswith("\n") else content + "\n", encoding="utf-8")


def capture_host(out_dir: Path) -> None:
    write(out_dir / "host_date.txt", run(["date", "-Is"], timeout=5).stdout)
    write(out_dir / "host_adb_devices.txt", run(["adb", "devices", "-l"], timeout=10).stdout)


def capture_device(serial: str, out_dir: Path) -> None:
    state = adb(serial, ["get-state"], timeout=10)
    write(out_dir / "adb_state.txt", state.stdout)
    if state.stdout.strip() != "device":
        raise RuntimeError(f"{serial} is not adb device: {state.stdout.strip()!r}")

    start_epoch_raw = adb_shell(serial, "date +%s", timeout=10).stdout.strip()
    try:
        start_epoch = int(start_epoch_raw.splitlines()[-1])
    except (IndexError, ValueError) as exc:
        raise RuntimeError(f"could not read device epoch: {start_epoch_raw!r}") from exc
    write(out_dir / "device_log_start_epoch.txt", f"{start_epoch}\n")

    commands: list[tuple[str, str, int]] = [
        (
            "runtime_state.txt",
            "echo device_date=$(date -Iseconds); "
            "echo id=$(id); "
            "echo slot=$(getprop ro.boot.slot_suffix); "
            "echo boot_completed=$(getprop sys.boot_completed); "
            "echo system_server_start_count=$(getprop sys.system_server.start_count); "
            "echo boot_reason=$(getprop sys.boot.reason); "
            "echo adb_root=$(getprop service.adb.root); "
            "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
            "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); "
            "echo service_adb_tls_port=$(getprop service.adb.tls.port); "
            "echo wifi_on=$(settings get global wifi_on); "
            "echo bluetooth_on=$(settings get global bluetooth_on)",
            20,
        ),
        (
            "camera_features.txt",
            "pm list features 2>&1 | grep -Ei 'camera|flash|torch' | sort || true; "
            "echo '===has-feature probes==='; "
            "for f in android.hardware.camera android.hardware.camera.any "
            "android.hardware.camera.front android.hardware.camera.autofocus "
            "android.hardware.camera.flash android.hardware.camera.concurrent "
            "android.hardware.camera.level.full android.hardware.camera.capability.raw "
            "android.hardware.camera.capability.manual_sensor "
            "android.hardware.camera.capability.manual_post_processing; do "
            "printf '%s=' \"$f\"; cmd package has-feature \"$f\" 2>&1; "
            "done",
            30,
        ),
        (
            "camera_services_processes.txt",
            "echo '===init services==='; "
            "getprop 2>&1 | grep -Ei 'init\\.svc.*camera|init\\.svc.*cameraserver' | sort || true; "
            "echo '===service list==='; service list 2>&1 | grep -Ei 'camera|media.camera' || true; "
            "echo '===ps camera==='; ps -A -Z 2>&1 | grep -Ei 'cameraserver|camera.provider|camx|media.module' | grep -v grep || true; "
            "echo '===cmd media.camera read-only state==='; "
            "cmd media.camera get-rotate-and-crop 2>&1 || true; "
            "cmd media.camera get-autoframing 2>&1 || true; "
            "cmd media.camera get-image-dump-mask 2>&1 || true",
            30,
        ),
        (
            "camera_props.txt",
            "getprop 2>&1 | grep -Ei 'camera|camx|qti.*camera' | sort || true",
            20,
        ),
        (
            "camera_lshal.txt",
            "lshal 2>/dev/null | grep -Ei 'camera|provider|postproc|offlinecamera|aon' | head -220 || true",
            30,
        ),
        (
            "camera_vendor_runtime_files.txt",
            "echo '===camera executables==='; "
            "pid=$(pidof vendor.qti.camera.provider-service_64 2>/dev/null); "
            "echo provider_pid=$pid; "
            "[ -n \"$pid\" ] && echo provider_cmdline=$(tr '\\0' ' ' < /proc/$pid/cmdline 2>&1); "
            "for f in /vendor/bin/hw/vendor.qti.camera.provider-service_64 "
            "/vendor/bin/vendor.qti.camera.provider-service_64 "
            "/vendor/bin/hw/vendor.qti.hardware.sensorscalibrate-service; do "
            "echo ===$f===; ls -lZ \"$f\" 2>&1; sha256sum \"$f\" 2>&1; "
            "done; "
            "echo '===camera libs selected hashes==='; "
            "for f in /vendor/lib64/libbitmlengine.so /vendor/lib64/libnspframework.so "
            "/vendor/lib64/libnspresource.so /vendor/lib64/camx.device-impl.so "
            "/vendor/lib64/camx.provider-impl.so /vendor/lib64/hw/camera.qcom.so "
            "/vendor/lib64/hw/camera.qcom.sm8650.so; do "
            "[ -e \"$f\" ] && ls -lZ \"$f\" && sha256sum \"$f\"; "
            "done; "
            "echo '===bitml model count==='; find /vendor/lib64 -maxdepth 1 -type f -name 'bm*.bin' 2>/dev/null | wc -l; "
            "echo '===camera etc==='; find /vendor/etc/camera -maxdepth 2 -type f 2>/dev/null | sort | head -220",
            40,
        ),
        (
            "mediastore_camera_probe.txt",
            "echo '===camera dcim==='; ls -ld /sdcard/DCIM /sdcard/DCIM/Camera 2>&1; "
            "echo '===latest camera images==='; "
            "content query --uri content://media/external/images/media "
            "--projection _id:_display_name:datetaken:width:height:mime_type "
            "--where \"relative_path LIKE 'DCIM/Camera/%'\" 2>&1 | head -20",
            30,
        ),
        (
            "dumpsys_media_camera.txt",
            "dumpsys media.camera 2>&1",
            60,
        ),
    ]

    for filename, command, timeout in commands:
        proc = adb_shell(serial, command, timeout=timeout)
        write(out_dir / filename, proc.stdout)

    logcat = adb_shell(serial, "logcat -d -v epoch", timeout=60).stdout
    write(out_dir / "logcat_epoch_full_tail.txt", "\n".join(logcat.splitlines()[-2000:]))
    focus_re = re.compile(
        r"camera|cameraserver|camx|chi|qti\.camera|CameraService|MediaProvider|Aperture|BitML|qseg|nsp",
        re.I,
    )
    strict_re = re.compile(
        r"FATAL EXCEPTION.*(camera|camx|provider)|am_crash.*(camera|camx|provider)|"
        r"am_anr.*(camera|camx|provider)|Fatal signal.*(camera|camx|provider)|"
        r"crash_dump.*(camera|camx|provider)|Abort message.*(camera|camx|provider)|"
        r"camera.*(has died|died|crash|fatal)|provider-service_64.*(has died|died|crash|fatal)|"
        r"network registration failed|SignalSystemEvent|Unable to find libPeripheralStateUtils",
        re.I,
    )
    focus: list[str] = []
    strict: list[str] = []
    for line in logcat.splitlines():
        epoch = parse_logcat_epoch(line)
        if epoch is None or epoch < start_epoch:
            continue
        if focus_re.search(line):
            focus.append(line)
        if strict_re.search(line):
            strict.append(line)
    write(out_dir / "logcat_camera_focus_tail.txt", "\n".join(focus[-1200:]))
    write(out_dir / "strict_camera_crash_filter.txt", "\n".join(strict[-300:]))


def parse_logcat_epoch(line: str) -> int | None:
    match = re.match(r"\s*(\d+)(?:\.\d+)?\s", line)
    if not match:
        return None
    try:
        return int(match.group(1))
    except ValueError:
        return None


def read_lines(path: Path, limit: int) -> list[str]:
    if not path.exists():
        return []
    return path.read_text(encoding="utf-8", errors="replace").splitlines()[:limit]


def grep_file(path: Path, pattern: str, limit: int) -> list[str]:
    if not path.exists():
        return []
    regex = re.compile(pattern, re.I)
    lines: list[str] = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if regex.search(line):
            lines.append(line.rstrip())
            if len(lines) >= limit:
                break
    return lines


def camera_inventory(dumpsys: str) -> list[str]:
    lines: list[str] = []
    patterns = [
        r"Number of camera devices:",
        r"Number of normal camera devices:",
        r"Number of public camera devices visible to API1:",
        r"Device [0-9]+ maps to",
        r"Active Camera Clients:",
        r"Allowed user IDs:",
        r"Camera Provider HAL",
        r"Camera HAL device",
        r"Has a flash unit:",
        r"Facing:",
        r"Orientation:",
        r"android\.request\.availableCapabilities",
        r"android\.info\.supportedHardwareLevel",
        r"android\.sensor\.orientation",
        r"android\.scaler\.availableStreamConfigurations",
        r"android\.control\.aeAvailableTargetFpsRanges",
        r"android\.control\.zoomRatioRange",
        r"android\.flash\.info\.available",
        r"android\.lens\.facing",
    ]
    regex = re.compile("|".join(patterns), re.I)
    for line in dumpsys.splitlines():
        if regex.search(line):
            lines.append(line.rstrip())
    return lines[:260]


def summarize(out_dir: Path) -> str:
    lines: list[str] = [f"artifact={out_dir}"]
    sections = [
        ("runtime_state", out_dir / "runtime_state.txt", 80),
        ("camera_features", out_dir / "camera_features.txt", 120),
        ("camera_services_processes", out_dir / "camera_services_processes.txt", 160),
        ("camera_lshal", out_dir / "camera_lshal.txt", 120),
        ("camera_vendor_runtime_files", out_dir / "camera_vendor_runtime_files.txt", 180),
        ("mediastore_camera_probe", out_dir / "mediastore_camera_probe.txt", 80),
    ]
    for title, path, limit in sections:
        lines.append(f"## {title}")
        lines.extend(read_lines(path, limit))
        lines.append("")

    dumpsys = (out_dir / "dumpsys_media_camera.txt").read_text(encoding="utf-8", errors="replace")
    lines.append("## camera_inventory_from_dumpsys")
    lines.extend(camera_inventory(dumpsys))
    lines.append("")

    strict = [line for line in read_lines(out_dir / "strict_camera_crash_filter.txt", 300) if line.strip()]
    lines.append("## strict_camera_crash_filter")
    lines.append(f"strict_line_count={len(strict)}")
    lines.extend(strict)
    lines.append("")

    lines.append("## camera_props_focus")
    lines.extend(grep_file(out_dir / "camera_props.txt", r"camera|camx|qti", 120))
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    args = parser.parse_args()

    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    try:
        capture_host(out_dir)
        capture_device(args.serial, out_dir)
        write(out_dir / "summary.txt", summarize(out_dir))
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        write(out_dir / "error.txt", f"{exc}\n")
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(out_dir)
    print((out_dir / "summary.txt").read_text(encoding="utf-8", errors="replace"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
