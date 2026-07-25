#!/usr/bin/env python3
"""Collect read-only TB321FU Bluetooth and advanced-audio state."""

from __future__ import annotations

import argparse
import hashlib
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


def parse_logcat_epoch(line: str) -> int | None:
    match = re.match(r"\s*(\d+)(?:\.\d+)?\s", line)
    if not match:
        return None
    try:
        return int(match.group(1))
    except ValueError:
        return None


def bluetooth_feature_probe_script() -> str:
    return r"""
echo "===pm bluetooth/audio features==="
pm list features 2>&1 | grep -Ei 'bluetooth|audio|media|usb|midi|low_latency' | sort || true
echo "===has-feature probes==="
for f in \
  android.hardware.bluetooth \
  android.hardware.bluetooth_le \
  android.hardware.bluetooth_le_peripheral \
  android.hardware.audio.low_latency \
  android.hardware.audio.output \
  android.hardware.audio.pro \
  android.hardware.microphone \
  android.hardware.usb.host \
  android.hardware.usb.accessory; do
  printf '%s=' "$f"
  cmd package has-feature "$f" 2>&1
done
"""


def bluetooth_static_runtime_script() -> str:
    return r"""
echo "===services==="
service list 2>&1 | grep -Ei 'bluetooth|audio|media.audio|media.metrics' || true
echo "===cmds==="
cmd -l 2>&1 | grep -Ei 'bluetooth|audio|media' || true
echo "===processes==="
ps -A -Z 2>&1 | grep -Ei 'bluetooth|audioserver|audioadsprpcd|bt|btservices|statsd' | grep -v grep || true
echo "===init services==="
getprop 2>&1 | grep -Ei '^\[init\.svc\..*(bluetooth|bt|audio|audioserver|audioadsprpcd|a2dp)' | sort || true
echo "===properties==="
getprop 2>&1 | grep -Ei 'bluetooth|a2dp|avrcp|hfp|headset|hid|ldac|aptx|audio|codec|dolby|dax|dms|dvs' | sort || true
echo "===settings==="
settings list global 2>&1 | grep -Ei 'bluetooth|a2dp|avrcp|hfp|headset|audio|volume|dolby|dax|dms|dvs' | sort || true
"""


def dolby_absence_script() -> str:
    return r"""
echo "===packages==="
pm list packages 2>&1 | grep -Ei 'dolby|dax|dms|dvs|atmos' || true
echo "===features==="
pm list features 2>&1 | grep -Ei 'dolby|dax|dms|dvs|atmos' || true
echo "===services==="
service list 2>&1 | grep -Ei 'dolby|dax|dms|dvs|atmos' || true
echo "===props==="
getprop 2>&1 | grep -Ei 'dolby|dax|dms|dvs|atmos' | sort || true
echo "===runtime files==="
for base in /vendor /odm /product /system_ext /system; do
  [ -d "$base" ] || continue
  echo "---$base---"
  find "$base" -maxdepth 5 \( \
    -iname '*dolby*' -o -iname '*dax*' -o -iname '*dms*' -o \
    -iname '*dvs*' -o -iname '*atmos*' \
  \) -print 2>/dev/null | sort | head -200
done
"""


def connectivity_focus_script() -> str:
    return r"""
echo "===wifi status==="
cmd wifi status 2>&1 | sed -n '1,28p'
echo "===connectivity wifi validation==="
dumpsys connectivity 2>&1 | grep -Ei 'NetworkAgentInfo|VALIDATED|WIFI|internet|LinkProperties|mNetworkCapabilities' | head -80 || true
echo "===power focus==="
dumpsys power 2>&1 | grep -Ei 'mWakefulness|mWakefulnessChanging|mIsPowered|mPlugType|mBatteryLevel|mHoldingDisplaySuspendBlocker|mHalAutoSuspend|mHalInteractive' | head -80 || true
echo "===ping 8.8.8.8==="
ping -c 3 -W 2 8.8.8.8 2>&1
echo "===ping google.com==="
ping -c 3 -W 2 google.com 2>&1
"""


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
            "echo ro_boot_serialno=$(getprop ro.boot.serialno); "
            "echo ro_product_model=$(getprop ro.product.model); "
            "echo ro_product_device=$(getprop ro.product.device); "
            "echo slot=$(getprop ro.boot.slot_suffix); "
            "echo boot_completed=$(getprop sys.boot_completed); "
            "echo system_server_start_count=$(getprop sys.system_server.start_count); "
            "echo boot_reason=$(getprop sys.boot.reason); "
            "echo bootanim=$(getprop init.svc.bootanim); "
            "echo adb_root=$(getprop service.adb.root); "
            "echo ro_adb_secure=$(getprop ro.adb.secure); "
            "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
            "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); "
            "echo service_adb_tls_port=$(getprop service.adb.tls.port); "
            "echo wifi_on=$(settings get global wifi_on); "
            "echo bluetooth_on=$(settings get global bluetooth_on)",
            20,
        ),
        ("bluetooth_features.txt", bluetooth_feature_probe_script(), 30),
        ("bluetooth_runtime_services.txt", bluetooth_static_runtime_script(), 40),
        ("dumpsys_bluetooth_manager.txt", "dumpsys bluetooth_manager 2>&1", 60),
        (
            "bluetooth_manager_focus.txt",
            "dumpsys bluetooth_manager 2>&1 | "
            "grep -Ei 'Bluetooth Status|enabled:|state:|Bluetooth crashed|A2DP:|HFP:|Headset|HID|"
            "Connected:|Active:|active device|current device|mCurrentDevice|mActiveDevice|WH-1000XM6|"
            "codecName|Current Codec|LDAC|aptX|AAC|SBC|optional codec|codec priority|"
            "A2dpOffload|mA2dpOffload|Offload started|stream started|stream sink|"
            "profile connection policy|manufacturer_name|model_name|software_version' "
            "| head -1400 || true",
            60,
        ),
        ("dumpsys_audio.txt", "dumpsys audio 2>&1", 60),
        (
            "audio_service_bt_focus.txt",
            "dumpsys audio 2>&1 | "
            "grep -Ei 'A2DP|Bluetooth|BT|STREAM_MUSIC|Current:|Devices:|device|"
            "mBluetooth|mSco|mMusicActiveMs|SafeMedia|Volume|muted|LDAC|aptX|AAC|SBC' "
            "| head -600 || true",
            60,
        ),
        ("dumpsys_media_audio_policy.txt", "dumpsys media.audio_policy 2>&1", 60),
        (
            "audio_policy_bt_focus.txt",
            "dumpsys media.audio_policy 2>&1 | "
            "grep -Ei 'A2DP|BLUETOOTH|BT A2DP|LDAC|APTX|AAC|SBC|Encoded formats|"
            "STRATEGY_MEDIA|Selected Device|Available output devices|Output MixPorts|"
            "primary output|deep_buffer|direct|offload|AUDIO_OUTPUT_FLAG|AUDIO_FORMAT|"
            "AUDIO_DEVICE_OUT_SPEAKER|speaker' "
            "| head -1000 || true",
            60,
        ),
        ("dumpsys_media_audio_flinger.txt", "dumpsys media.audio_flinger 2>&1", 60),
        (
            "audio_flinger_bt_focus.txt",
            "dumpsys media.audio_flinger 2>&1 | "
            "grep -Ei 'A2DP|BLUETOOTH|LDAC|APTX|AAC|SBC|Output thread|Output devices|"
            "Standby:|Tracks|active|mixer|offload|direct|underrun|xrun|VLC|AudioOut' "
            "| head -1000 || true",
            60,
        ),
        ("dumpsys_media_session.txt", "dumpsys media_session 2>&1", 60),
        (
            "media_session_focus.txt",
            "dumpsys media_session 2>&1 | grep -Ei 'Sessions Stack|package=|PlaybackState|state=|active|VLC|spotify|youtube|photos|bluetooth' | head -500 || true",
            60,
        ),
        ("dumpsys_media_player.txt", "dumpsys media.player 2>&1", 60),
        (
            "media_player_advanced_audio_focus.txt",
            "dumpsys media.player 2>&1 | grep -Ei 'c2\\.qti\\..*audio|audio/|dolby|dax|dms|dvs|ldac|aptx|aac|sbc|codec2::software|codec2::default2|default2' | head -900 || true",
            60,
        ),
        (
            "codec2_hidl_focus.txt",
            "echo '===lshal media c2==='; "
            "lshal --all 2>/dev/null | grep -Ei 'media\\.c2|IComponentStore|default2|c2audio|codec' || true; "
            "echo '===c2audio processes==='; "
            "ps -A -o USER,PID,PPID,NAME,ARGS 2>/dev/null | grep -E 'c2audio|media\\.c2|codec2|vendor\\.qti\\.media' | grep -v grep || true; "
            "echo '===c2audio manifests==='; "
            "ls -l /vendor/etc/vintf/manifest/*c2* 2>&1; "
            "cat /vendor/etc/vintf/manifest/c2_manifest_vendor_audio.xml 2>&1",
            40,
        ),
        ("dolby_current_runtime_absence.txt", dolby_absence_script(), 40),
        ("connectivity_power_focus.txt", connectivity_focus_script(), 50),
    ]

    for filename, command, timeout in commands:
        proc = adb_shell(serial, command, timeout=timeout)
        write(out_dir / filename, proc.stdout)

    logcat = adb_shell(serial, "logcat -d -v epoch", timeout=60).stdout
    write(out_dir / "logcat_epoch_full_tail.txt", "\n".join(logcat.splitlines()[-2500:]))
    focus_re = re.compile(
        r"bluetooth|btif|btm|bta_|a2dp|avrcp|headset|hfp|sco|hid|ldac|aptx|aac|sbc|"
        r"AudioPolicy|AudioFlinger|audioserver|audio.bluetooth|PAL_DEVICE_OUT_BLUETOOTH_A2DP|"
        r"qti\.media\.c2audio|vendor-qti-media-c2audio|c2audio|libqc2audio|"
        r"CANNOT LINK EXECUTABLE|WH-1000XM6|dolby|dax|dms|dvs",
        re.I,
    )
    strict_re = re.compile(
        r"FATAL EXCEPTION.*(bluetooth|bt|a2dp|headset|audio)|"
        r"am_crash.*(bluetooth|bt|a2dp|headset|audioserver|audio)|"
        r"am_anr.*(bluetooth|bt|a2dp|headset|audio)|"
        r"Fatal signal.*(bluetooth|bt|a2dp|headset|audioserver|audio)|"
        r"crash_dump.*(bluetooth|bt|a2dp|headset|audioserver|audio)|"
        r"Bluetooth crashed [1-9][0-9]* times|"
        r"(bluetooth|btif|a2dp|headset|audioserver|audio\.bluetooth).*(died|crash|fatal)|"
        r"a2dp handle is not identified|PAL_DEVICE_OUT_BLUETOOTH_A2DP.*failed|"
        r"CANNOT LINK EXECUTABLE.*(c2audio|libqc2audio)|"
        r"(vendor-qti-media-c2audio|vendor\.qti\.media\.c2audio|libqc2audio).*(crash|died|exited|failed|fatal|not found|restarting)",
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
    write(out_dir / "logcat_bluetooth_audio_focus_tail.txt", "\n".join(focus[-1200:]))
    write(out_dir / "strict_bluetooth_audio_filter.txt", "\n".join(strict[-300:]))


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


def file_manifest(out_dir: Path) -> str:
    lines = ["sha256 size path"]
    for path in sorted(out_dir.iterdir()):
        if not path.is_file() or path.name == "file_manifest.txt":
            continue
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        lines.append(f"{digest} {path.stat().st_size} {path.name}")
    return "\n".join(lines) + "\n"


def summarize(out_dir: Path) -> str:
    lines: list[str] = [f"artifact={out_dir}"]
    sections = [
        ("runtime_state", out_dir / "runtime_state.txt", 80),
        ("bluetooth_features", out_dir / "bluetooth_features.txt", 120),
        ("bluetooth_runtime_services", out_dir / "bluetooth_runtime_services.txt", 180),
        ("bluetooth_manager_focus", out_dir / "bluetooth_manager_focus.txt", 260),
        ("audio_service_bt_focus", out_dir / "audio_service_bt_focus.txt", 180),
        ("audio_policy_bt_focus", out_dir / "audio_policy_bt_focus.txt", 240),
        ("audio_flinger_bt_focus", out_dir / "audio_flinger_bt_focus.txt", 220),
        ("media_session_focus", out_dir / "media_session_focus.txt", 140),
        ("media_player_advanced_audio_focus", out_dir / "media_player_advanced_audio_focus.txt", 200),
        ("codec2_hidl_focus", out_dir / "codec2_hidl_focus.txt", 160),
        ("dolby_current_runtime_absence", out_dir / "dolby_current_runtime_absence.txt", 160),
        ("connectivity_power_focus", out_dir / "connectivity_power_focus.txt", 160),
    ]
    for title, path, limit in sections:
        lines.append(f"## {title}")
        lines.extend(read_lines(path, limit))
        lines.append("")

    lines.append("## derived_bluetooth_boundaries")
    bt_dump = out_dir / "dumpsys_bluetooth_manager.txt"
    lines.extend(
        grep_file(
            bt_dump,
            r"Bluetooth Status|enabled:|state:|Bluetooth crashed|A2DP:|HFP:|"
            r"Connected:|Active:|mCurrentDevice|mActiveDevice|WH-1000XM6|NotConnected|"
            r"codecName|Current Codec|A2dpOffload|mA2dpOffload|Offload started|"
            r"optional codec|profile connection policy|manufacturer_name|model_name|software_version",
            260,
        )
    )
    lines.append("")

    lines.append("## derived_codec_capability_boundaries")
    policy = out_dir / "dumpsys_media_audio_policy.txt"
    lines.extend(
        grep_file(
            policy,
            r"AUDIO_FORMAT_LDAC|AUDIO_FORMAT_APTX|AUDIO_FORMAT_APTX_HD|AUDIO_FORMAT_AAC|AUDIO_FORMAT_SBC|"
            r"BT A2DP Out|AUDIO_DEVICE_OUT_BLUETOOTH_A2DP|Encoded formats|STRATEGY_MEDIA|Selected Device",
            220,
        )
    )
    media_player = out_dir / "dumpsys_media_player.txt"
    lines.extend(
        grep_file(
            media_player,
            r"c2\.qti\..*(audio|decoder|encoder)|codec2::default2|IComponentStore/default2",
            220,
        )
    )
    hidl = out_dir / "codec2_hidl_focus.txt"
    lines.extend(
        grep_file(
            hidl,
            r"android\.hardware\.media\.c2|IComponentStore/default2|media\.audio\.qc\.codec|c2audio|libqc2audio",
            120,
        )
    )
    lines.append("")

    strict = [line for line in read_lines(out_dir / "strict_bluetooth_audio_filter.txt", 300) if line.strip()]
    lines.append("## strict_bluetooth_audio_filter")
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
        write(out_dir / "file_manifest.txt", file_manifest(out_dir))
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        write(out_dir / "error.txt", f"{exc}\n")
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(out_dir)
    print((out_dir / "summary.txt").read_text(encoding="utf-8", errors="replace"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
