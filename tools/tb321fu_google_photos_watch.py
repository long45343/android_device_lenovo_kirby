#!/usr/bin/env python3
"""Run a bounded passive Google Photos process/power watch on TB321FU."""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
import time
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
MAX_DURATION_SECONDS = 3600
PHOTOS_PKG = "com.google.android.apps.photos"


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


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace") if path.exists() else ""


def capture_host(out_dir: Path) -> None:
    write(out_dir / "host_date.txt", run(["date", "-Is"], timeout=5).stdout)
    write(out_dir / "host_adb_devices.txt", run(["adb", "devices", "-l"], timeout=10).stdout)


def ensure_device(serial: str, out_dir: Path) -> None:
    state = adb(serial, ["get-state"], timeout=10)
    write(out_dir / "adb_state.txt", state.stdout)
    if state.stdout.strip() != "device":
        raise RuntimeError(f"{serial} is not adb device: {state.stdout.strip()!r}")


def capture_static(serial: str, out_dir: Path) -> int:
    start_epoch_raw = adb_shell(serial, "date +%s", timeout=10).stdout.strip()
    try:
        start_epoch = int(start_epoch_raw.splitlines()[-1])
    except (IndexError, ValueError) as exc:
        raise RuntimeError(f"could not read device epoch: {start_epoch_raw!r}") from exc
    write(out_dir / "device_log_start_epoch.txt", f"{start_epoch}\n")

    commands: list[tuple[str, str, int]] = [
        (
            "static_runtime_state.txt",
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
            "mediastore_probe.txt",
            "echo '===media images sample==='; "
            "content query --uri content://media/external/images/media --projection _id 2>&1 | head -5; "
            "echo '===media videos sample==='; "
            "content query --uri content://media/external/video/media --projection _id 2>&1 | head -5; "
            "echo '===media dirs==='; ls -ld /sdcard/DCIM /sdcard/Pictures /sdcard/Movies 2>&1",
            30,
        ),
    ]
    for filename, command, timeout in commands:
        write(out_dir / filename, adb_shell(serial, command, timeout=timeout).stdout)
    return start_epoch


def sample_command(index: int, elapsed_seconds: int) -> str:
    return (
        f"echo sample_index={index}; "
        f"echo host_elapsed_seconds={elapsed_seconds}; "
        "echo device_date=$(date -Iseconds); "
        "echo uptime=$(cat /proc/uptime); "
        "echo boot_completed=$(getprop sys.boot_completed); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo adb_root=$(getprop service.adb.root); "
        "echo wifi_on=$(settings get global wifi_on); "
        "echo bluetooth_on=$(settings get global bluetooth_on); "
        f"echo photos_pid=$(pidof {PHOTOS_PKG} 2>/dev/null); "
        "echo '===photos ps==='; "
        f"ps -A -o USER,PID,PPID,NAME,ARGS 2>&1 | grep -F {PHOTOS_PKG} | grep -v grep || true; "
        "echo '===activity focus==='; "
        "dumpsys activity activities 2>&1 | "
        "grep -E 'topResumedActivity|ResumedActivity|mCurrentFocus|mFocusedApp|mLastPausedActivity' | head -80 || true; "
        "echo '===power==='; "
        "dumpsys power 2>&1 | "
        "grep -E 'mWakefulness|mIsPowered|mPlugType|mBatteryLevel|mHoldingDisplaySuspendBlocker|mWakeLockSummary|Display Power' | head -100 || true; "
        "echo '===wifi==='; "
        "cmd wifi status 2>&1 | sed -n '1,28p'; "
        "echo '===ping 8.8.8.8==='; "
        "ping -c 1 -W 2 8.8.8.8 2>&1"
    )


def parse_sample(text: str) -> dict[str, str]:
    result: dict[str, str] = {}
    for key in [
        "sample_index",
        "host_elapsed_seconds",
        "device_date",
        "boot_completed",
        "system_server_start_count",
        "adb_root",
        "wifi_on",
        "bluetooth_on",
        "photos_pid",
    ]:
        match = re.search(rf"^{re.escape(key)}=(.*)$", text, re.M)
        result[key] = match.group(1).strip() if match else ""
    match = re.search(r"mWakefulness=([A-Za-z]+)", text)
    result["wakefulness"] = match.group(1) if match else ""
    match = re.search(r"mHoldingDisplaySuspendBlocker=(true|false)", text)
    result["display_suspend_blocker"] = match.group(1) if match else ""
    focus_match = re.search(r"===activity focus===\n(.*?)\n===power===", text, re.S)
    focus_text = focus_match.group(1) if focus_match else ""
    result["focus_has_photos"] = "1" if PHOTOS_PKG in focus_text else "0"
    result["wifi_connected"] = "1" if "Wifi is connected to" in text else "0"
    match = re.search(r"(\d+)% packet loss", text)
    result["ping_packet_loss"] = match.group(1) if match else ""
    return result


def collect_samples(
    serial: str,
    out_dir: Path,
    duration_seconds: int,
    interval_seconds: int,
) -> list[dict[str, str]]:
    samples_dir = out_dir / "samples"
    samples_dir.mkdir(exist_ok=True)
    rows: list[dict[str, str]] = []
    start = time.monotonic()
    index = 0
    while True:
        elapsed = int(time.monotonic() - start)
        proc = adb_shell(serial, sample_command(index, elapsed), timeout=60)
        sample_path = samples_dir / f"sample_{index:03d}.txt"
        write(sample_path, proc.stdout)
        row = parse_sample(proc.stdout)
        row["sample_file"] = str(sample_path.relative_to(out_dir))
        rows.append(row)

        if elapsed >= duration_seconds:
            break
        sleep_for = min(interval_seconds, duration_seconds - elapsed)
        if sleep_for > 0:
            time.sleep(sleep_for)
        index += 1
    return rows


def capture_logcat_since(serial: str, out_dir: Path, start_epoch: int) -> tuple[list[str], list[str]]:
    logcat = adb_shell(serial, "logcat -d -v epoch", timeout=60).stdout
    write(out_dir / "logcat_epoch_full_tail.txt", "\n".join(logcat.splitlines()[-2000:]))
    focus_re = re.compile(
        rf"{PHOTOS_PKG}|\bphotos\b|ActivityManager|ActivityTaskManager|WindowManager|MediaProvider|lmkd",
        re.I,
    )
    strict_re = re.compile(
        rf"FATAL EXCEPTION|am_crash|am_anr|Application not responding|"
        rf"ANR in {re.escape(PHOTOS_PKG)}|Force finishing.*photos|"
        rf"Process {re.escape(PHOTOS_PKG)}.*has died|WIN DEATH.*photos",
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
    write(out_dir / "logcat_photos_watch_focus.txt", "\n".join(focus[-1200:]))
    write(out_dir / "strict_photos_watch_filter.txt", "\n".join(strict[-300:]))
    return focus, strict


def parse_logcat_epoch(line: str) -> int | None:
    match = re.match(r"\s*(\d+)(?:\.\d+)?\s", line)
    if not match:
        return None
    try:
        return int(match.group(1))
    except ValueError:
        return None


def write_samples_tsv(out_dir: Path, rows: list[dict[str, str]]) -> None:
    fields = [
        "sample_index",
        "host_elapsed_seconds",
        "device_date",
        "boot_completed",
        "system_server_start_count",
        "adb_root",
        "wifi_on",
        "bluetooth_on",
        "photos_pid",
        "focus_has_photos",
        "wakefulness",
        "display_suspend_blocker",
        "wifi_connected",
        "ping_packet_loss",
        "sample_file",
    ]
    lines = ["\t".join(fields)]
    for row in rows:
        lines.append("\t".join(row.get(field, "") for field in fields))
    write(out_dir / "samples.tsv", "\n".join(lines))


def summarize(out_dir: Path, rows: list[dict[str, str]], strict: list[str]) -> str:
    lines: list[str] = [f"artifact={out_dir}"]
    lines.append("## static_runtime_state")
    lines.extend(read(out_dir / "static_runtime_state.txt").splitlines()[:80])
    lines.append("")
    lines.append("## photos_package")
    lines.extend(read(out_dir / "photos_package_brief.txt").splitlines()[:80])
    lines.append("")
    lines.append("## samples")
    lines.extend(read(out_dir / "samples.tsv").splitlines()[:120])
    lines.append("")
    lines.append("## mediastore_probe")
    lines.extend(read(out_dir / "mediastore_probe.txt").splitlines()[:60])
    lines.append("")
    lines.append("## strict_photos_watch_filter")
    strict_lines = [line for line in strict if line.strip()]
    lines.append(f"strict_line_count={len(strict_lines)}")
    lines.extend(strict_lines)
    return "\n".join(lines) + "\n"


def validate_args(duration_seconds: int, interval_seconds: int) -> None:
    if duration_seconds < 0:
        raise ValueError("--duration-seconds must be >= 0")
    if duration_seconds > MAX_DURATION_SECONDS:
        raise ValueError("--duration-seconds must be <= 3600")
    if interval_seconds <= 0:
        raise ValueError("--interval-seconds must be > 0")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument("--duration-seconds", type=int, default=120)
    parser.add_argument("--interval-seconds", type=int, default=30)
    args = parser.parse_args()

    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    try:
        validate_args(args.duration_seconds, args.interval_seconds)
        capture_host(out_dir)
        ensure_device(args.serial, out_dir)
        start_epoch = capture_static(args.serial, out_dir)
        rows = collect_samples(args.serial, out_dir, args.duration_seconds, args.interval_seconds)
        write_samples_tsv(out_dir, rows)
        _, strict = capture_logcat_since(args.serial, out_dir, start_epoch)
        write(out_dir / "summary.txt", summarize(out_dir, rows, strict))
    except (OSError, RuntimeError, ValueError, subprocess.TimeoutExpired) as exc:
        write(out_dir / "error.txt", f"{exc}\n")
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(out_dir)
    print((out_dir / "summary.txt").read_text(encoding="utf-8", errors="replace"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
