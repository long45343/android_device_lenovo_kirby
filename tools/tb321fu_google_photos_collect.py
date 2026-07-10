#!/usr/bin/env python3
"""Collect read-only Google Photos health evidence on TB321FU."""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
PHOTOS_PKG = "com.google.android.apps.photos"
PHOTOS_ACTIVITY = "com.google.android.apps.photos/.home.HomeActivity"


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

    commands: list[tuple[str, str, int]] = [
        (
            "runtime_state.txt",
            "echo device_date=$(date -Iseconds); "
            "echo id=$(id); "
            "echo slot=$(getprop ro.boot.slot_suffix); "
            "echo boot_completed=$(getprop sys.boot_completed); "
            "echo system_server_start_count=$(getprop sys.system_server.start_count); "
            "echo adb_root=$(getprop service.adb.root); "
            "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
            "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); "
            "echo service_adb_tls_port=$(getprop service.adb.tls.port); "
            "echo wifi_on=$(settings get global wifi_on); "
            "echo bluetooth_on=$(settings get global bluetooth_on); "
            "echo ro_product_model=$(getprop ro.product.model); "
            "echo ro_product_device=$(getprop ro.product.device)",
            20,
        ),
        (
            "activity_focus.txt",
            "dumpsys activity activities 2>&1 | "
            "grep -E 'topResumedActivity|ResumedActivity|mCurrentFocus|mFocusedApp|mLastPausedActivity' | "
            "head -80 || true",
            30,
        ),
        (
            "photos_package_brief.txt",
            f"pm path {PHOTOS_PKG}; "
            f"cmd package list packages -i | grep {PHOTOS_PKG} || true; "
            f"dumpsys package {PHOTOS_PKG} 2>&1 | "
            "grep -E 'versionName|versionCode|firstInstallTime|lastUpdateTime|installerPackageName|Package \\[' | head -80",
            30,
        ),
        (
            "photos_permissions_appops.txt",
            f"echo '===appops==='; cmd appops get {PHOTOS_PKG} 2>&1; "
            "echo '===runtime permissions==='; "
            f"dumpsys package {PHOTOS_PKG} 2>&1 | "
            "grep -E 'READ_MEDIA|ACCESS_MEDIA_LOCATION|CAMERA|POST_NOTIFICATIONS|granted=true|granted=false' | head -180",
            40,
        ),
        (
            "photos_process.txt",
            f"pidof {PHOTOS_PKG}; "
            f"ps -A -o USER,PID,PPID,NAME,ARGS 2>&1 | grep -F {PHOTOS_PKG} | grep -v grep || true",
            20,
        ),
        (
            "photos_activity_process_focus.txt",
            f"dumpsys activity processes 2>&1 | grep -F {PHOTOS_PKG} -A 12 -B 4 | head -220 || true",
            40,
        ),
        (
            "mediastore_probe.txt",
            media_store_probe_script(),
            30,
        ),
        (
            "connectivity_probe.txt",
            "cmd wifi status 2>&1 | sed -n '1,40p'; "
            "echo '===ping 8.8.8.8==='; ping -c 2 -W 2 8.8.8.8 2>&1; "
            "echo '===ping google.com==='; ping -c 2 -W 2 google.com 2>&1",
            30,
        ),
        (
            "power_battery_focus.txt",
            "dumpsys power 2>&1 | grep -E 'mWakefulness|mHoldingDisplaySuspendBlocker|mWakeLockSummary|Display Power' | head -80; "
            "echo '===battery==='; dumpsys battery 2>&1 | head -80",
            30,
        ),
        (
            "jobscheduler_photos_focus.txt",
            f"dumpsys jobscheduler 2>&1 | grep -F {PHOTOS_PKG} -A 6 -B 3 | head -220 || true",
            40,
        ),
        (
            "alarm_photos_focus.txt",
            f"dumpsys alarm 2>&1 | grep -F {PHOTOS_PKG} -A 6 -B 3 | head -180 || true",
            40,
        ),
    ]

    for filename, command, timeout in commands:
        proc = adb_shell(serial, command, timeout=timeout)
        write(out_dir / filename, proc.stdout)

    logcat = adb_shell(serial, "logcat -d -v threadtime", timeout=60).stdout
    focus = []
    strict = []
    focus_re = re.compile(r"photos|google.android.apps.photos|ActivityManager|WindowManager|MediaProvider", re.I)
    strict_re = re.compile(
        r"FATAL EXCEPTION|am_crash|am_anr|Application not responding|"
        r"Force finishing.*photos|Process com\.google\.android\.apps\.photos.*has died|WIN DEATH.*photos",
        re.I,
    )
    for line in logcat.splitlines():
        if focus_re.search(line):
            focus.append(line)
        if strict_re.search(line):
            strict.append(line)
    write(out_dir / "logcat_photos_focus_tail.txt", "\n".join(focus[-1000:]))
    write(out_dir / "strict_crash_anr_process_filter.txt", "\n".join(strict[-300:]))


def media_store_probe_script() -> str:
    return rf"""
echo "===media provider package==="
pm list packages | grep -E 'com\.android\.providers\.media|{PHOTOS_PKG}' || true
echo "===media images sample==="
content query --uri content://media/external/images/media --projection _id 2>&1 | head -5
echo "===media videos sample==="
content query --uri content://media/external/video/media --projection _id 2>&1 | head -5
echo "===photos external files==="
ls -ld /sdcard/DCIM /sdcard/Pictures /sdcard/Movies 2>&1
"""


def read_lines(path: Path, limit: int) -> list[str]:
    if not path.exists():
        return []
    return path.read_text(encoding="utf-8", errors="replace").splitlines()[:limit]


def grep_file(path: Path, pattern: str, limit: int) -> list[str]:
    if not path.exists():
        return []
    regex = re.compile(pattern, re.I)
    lines = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if regex.search(line):
            lines.append(line.rstrip())
            if len(lines) >= limit:
                break
    return lines


def summarize(out_dir: Path) -> str:
    lines: list[str] = [f"artifact={out_dir}"]
    lines.append("## runtime_state")
    lines.extend(read_lines(out_dir / "runtime_state.txt", 80))
    lines.append("")
    lines.append("## activity_focus")
    lines.extend(read_lines(out_dir / "activity_focus.txt", 80))
    lines.append("")
    lines.append("## photos_package")
    lines.extend(read_lines(out_dir / "photos_package_brief.txt", 80))
    lines.append("")
    lines.append("## photos_permissions_appops")
    lines.extend(grep_file(out_dir / "photos_permissions_appops.txt", r"READ_MEDIA|ACCESS_MEDIA_LOCATION|CAMERA|POST_NOTIFICATIONS|allow|deny|foreground", 120))
    lines.append("")
    lines.append("## photos_process")
    lines.extend(read_lines(out_dir / "photos_process.txt", 80))
    lines.append("")
    lines.append("## mediastore_probe")
    lines.extend(read_lines(out_dir / "mediastore_probe.txt", 80))
    lines.append("")
    lines.append("## connectivity_probe")
    lines.extend(grep_file(out_dir / "connectivity_probe.txt", r"Wifi is|Connected|SSID|packet loss|unknown host|Name or service|failure", 120))
    lines.append("")
    strict = read_lines(out_dir / "strict_crash_anr_process_filter.txt", 300)
    lines.append("## strict_crash_anr_process_filter")
    lines.append(f"strict_line_count={len(strict)}")
    lines.extend(strict)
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
