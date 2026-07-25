#!/usr/bin/env python3
"""Collect read-only TB321FU power, battery, Hall, and folio state."""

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
        errors="replace",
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
            "echo boot_reason=$(getprop sys.boot.reason); "
            "echo adb_root=$(getprop service.adb.root); "
            "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
            "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); "
            "echo service_adb_tls_port=$(getprop service.adb.tls.port); "
            "echo wifi_on=$(settings get global wifi_on); "
            "echo bluetooth_on=$(settings get global bluetooth_on); "
            "echo lid_behavior=$(settings get global lid_behavior); "
            "echo stay_on_while_plugged_in=$(settings get global stay_on_while_plugged_in); "
            "echo screen_off_timeout=$(settings get system screen_off_timeout); "
            "echo hall_bridge=$(getprop init.svc.tb321fu_hall_lid_bridge); "
            "echo wifi_guard=$(getprop init.svc.tb321fu_wifi_boot_enable_guard)",
            20,
        ),
        (
            "power_focus.txt",
            "dumpsys power 2>&1 | "
            "grep -E 'mWakefulness|mWakefulnessChanging|mIsPowered|mPlugType|mBatteryLevel|mBatteryLevelLow|mStayOn|mUseAutoSuspend|mHalAutoSuspendModeEnabled|mHalInteractiveModeEnabled|mHoldingDisplaySuspendBlocker|mLastSleepReason|mWakeLockSummary|mUserActivitySummary|mDirty|Display Power' | "
            "head -180 || true",
            30,
        ),
        ("battery.txt", "dumpsys battery 2>&1 | head -160", 30),
        (
            "battery_sysfs.txt",
            "for d in /sys/class/power_supply/*; do "
            "echo ===$d===; "
            "for f in type present online status capacity health voltage_now current_now temp charge_counter cycle_count usb_type; do "
            "[ -e \"$d/$f\" ] && echo \"$f=$(cat \"$d/$f\" 2>&1)\"; "
            "done; "
            "done",
            30,
        ),
        (
            "hall_bridge_process.txt",
            "echo init=$(getprop init.svc.tb321fu_hall_lid_bridge); "
            "ps -A -Z 2>&1 | grep -F tb321fu_hall_lid_bridge | grep -v grep || true",
            20,
        ),
        (
            "sensorservice_hall_focus.txt",
            "dumpsys sensorservice 2>&1 | "
            "grep -Ei 'Total [0-9]+ h/w sensors|bu52053|Hall Effect|qti.sensor.hall_effect|Active sensors|Connection Number|unknown_package_pid|0x000003f[de]|first flush pending|pending flush events|operation|flush' | "
            "head -260 || true",
            40,
        ),
        (
            "input_folio_focus.txt",
            "echo '===getevent -lp folio==='; getevent -lp 2>&1 | grep -F 'TB321FU Folio Lid' -A 4 -B 2 | head -80 || true; "
            "echo '===dumpsys input folio==='; dumpsys input 2>&1 | grep -F 'TB321FU Folio Lid' -A 14 -B 4 | head -120 || true; "
            "echo '===proc input==='; cat /proc/bus/input/devices 2>&1 | grep -Ei 'TB321FU Folio Lid|SW_LID|Handlers|Name' -A 8 -B 2 | head -160 || true",
            40,
        ),
        (
            "wifi_bluetooth_focus.txt",
            "echo '===wifi==='; cmd wifi status 2>&1 | sed -n '1,32p'; "
            "echo '===bt==='; dumpsys bluetooth_manager 2>&1 | grep -Ei 'enabled|state:|Bluetooth crashed|A2DP|HFP|Headset|WH-1000XM6|connected' | head -220 || true",
            40,
        ),
        (
            "thermal_focus.txt",
            "dumpsys thermalservice 2>&1 | head -240; "
            "echo '===thermal sysfs head==='; "
            "for z in /sys/class/thermal/thermal_zone*; do "
            "[ -e \"$z/type\" ] || continue; "
            "printf '%s ' \"$z\"; cat \"$z/type\" 2>/dev/null; "
            "cat \"$z/temp\" 2>/dev/null | sed 's/^/temp=/' ; "
            "done | head -120",
            40,
        ),
        (
            "display_power_focus.txt",
            "dumpsys display 2>&1 | grep -Ei 'mScreenState|mDisplayState|Display Power|Brightness|mDoze|state=|policy=' | head -220 || true",
            40,
        ),
        (
            "connectivity_probe.txt",
            "ping -c 2 -W 2 8.8.8.8 2>&1; echo '===google==='; ping -c 2 -W 2 google.com 2>&1",
            30,
        ),
    ]

    for filename, command, timeout in commands:
        proc = adb_shell(serial, command, timeout=timeout)
        write(out_dir / filename, proc.stdout)

    logcat = adb_shell(serial, "logcat -d -v threadtime", timeout=60).stdout
    focus_re = re.compile(
        r"tb321fu_hall|Folio|SW_LID|lid|Hall|sensorservice|PowerManager|"
        r"DisplayPower|Battery|thermal|suspend|wakeup|WakeLock|bluetooth|wifi",
        re.I,
    )
    strict_re = re.compile(
        r"FATAL EXCEPTION|am_crash|am_anr|system_server.*died|"
        r"tb321fu_hall_lid_bridge.*(crash|died)|sensorservice.*(crash|died)",
        re.I,
    )
    focus = []
    strict = []
    for line in logcat.splitlines():
        if focus_re.search(line):
            focus.append(line)
        if strict_re.search(line):
            strict.append(line)
    write(out_dir / "logcat_power_hall_focus_tail.txt", "\n".join(focus[-1200:]))
    write(out_dir / "strict_crash_anr_filter.txt", "\n".join(strict[-300:]))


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


def summarize(out_dir: Path) -> str:
    lines: list[str] = [f"artifact={out_dir}"]
    sections = [
        ("runtime_state", out_dir / "runtime_state.txt", 80),
        ("power_focus", out_dir / "power_focus.txt", 120),
        ("battery", out_dir / "battery.txt", 80),
        ("hall_bridge_process", out_dir / "hall_bridge_process.txt", 80),
        ("sensorservice_hall_focus", out_dir / "sensorservice_hall_focus.txt", 120),
        ("input_folio_focus", out_dir / "input_folio_focus.txt", 160),
        ("wifi_bluetooth_focus", out_dir / "wifi_bluetooth_focus.txt", 120),
        ("connectivity_probe", out_dir / "connectivity_probe.txt", 80),
    ]
    for title, path, limit in sections:
        lines.append(f"## {title}")
        lines.extend(read_lines(path, limit))
        lines.append("")
    strict = [line for line in read_lines(out_dir / "strict_crash_anr_filter.txt", 300) if line.strip()]
    lines.append("## strict_crash_anr_filter")
    lines.append(f"strict_line_count={len(strict)}")
    lines.extend(strict)
    lines.append("")
    lines.append("## thermal_focus_head")
    lines.extend(grep_file(out_dir / "thermal_focus.txt", r"Thermal|status|temp=|skin|cpu|battery", 120))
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
