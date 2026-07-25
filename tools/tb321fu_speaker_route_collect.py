#!/usr/bin/env python3
"""Collect read-only TB321FU speaker, stereo route, and AWINIC state."""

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


def parse_logcat_epoch(line: str) -> int | None:
    match = re.match(r"\s*(\d+)(?:\.\d+)?\s", line)
    if not match:
        return None
    try:
        return int(match.group(1))
    except ValueError:
        return None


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
            "audio_services.txt",
            "service list 2>&1 | grep -Ei 'audio|sound|media.audio|bluetooth.audio' || true; "
            "echo '===audio processes==='; "
            "ps -A -Z 2>&1 | grep -Ei 'audioserver|audioadsprpcd|adsprpcd|cdsprpcd|sscrpcd|agm|pal' | grep -v grep || true; "
            "echo '===audio props==='; getprop 2>&1 | grep -Ei 'audio|speaker|spkr|aw882|agm|pal|snd' | sort || true",
            30,
        ),
        (
            "audio_volume_state.txt",
            "dumpsys audio 2>&1",
            60,
        ),
        (
            "audio_policy.txt",
            "dumpsys media.audio_policy 2>&1",
            60,
        ),
        (
            "audio_flinger.txt",
            "dumpsys media.audio_flinger 2>&1",
            60,
        ),
        (
            "audio_hw_visibility.txt",
            "echo '===tinymix availability==='; command -v tinymix 2>&1 || true; tinymix 2>&1 | head -40 || true; "
            "echo '===proc asound cards==='; cat /proc/asound/cards 2>&1; "
            "echo '===proc modules aw/audio==='; cat /proc/modules 2>&1 | grep -Ei 'aw882|snd|audio|q6|wsa|bolero|pinctrl' | head -160 || true; "
            "echo '===dev snd==='; ls -lZ /dev/snd 2>&1 | head -120",
            30,
        ),
        (
            "aw882xx_runtime.txt",
            "echo '===aw class==='; "
            "find /sys/class/misc/aw882xx_smartpa -maxdepth 2 -print 2>&1 | head -120; "
            "echo '===aw i2c driver==='; "
            "find /sys/bus/i2c/drivers/aw882xx_smartpa -maxdepth 2 -mindepth 1 -print 2>&1 | head -160; "
            "echo '===aw i2c nodes==='; "
            "for d in /sys/bus/i2c/drivers/aw882xx_smartpa/5-0034 /sys/bus/i2c/drivers/aw882xx_smartpa/5-0037; do "
            "echo ===$d===; ls -l \"$d\" 2>&1; "
            "for f in name modalias uevent reg rw dsp_fw_status dsp_f0 dsp_re voltage_offset; do "
            "[ -e \"$d/$f\" ] && echo \"$f=$(cat \"$d/$f\" 2>&1)\"; "
            "done; "
            "done; "
            "echo '===runtime hashes / access boundary==='; "
            "for f in /vendor/bin/aw882xx_cali /vendor/firmware/aw882xx_acf.bin /vendor_dlkm/lib/modules/aw882xx_dlkm.ko; do "
            "echo ===$f===; ls -lZ \"$f\" 2>&1; sha256sum \"$f\" 2>&1; "
            "done",
            40,
        ),
        (
            "connectivity_bt_focus.txt",
            "echo '===wifi==='; cmd wifi status 2>&1 | sed -n '1,20p'; "
            "echo '===bt==='; dumpsys bluetooth_manager 2>&1 | grep -Ei 'enabled|state:|Bluetooth crashed|A2DP|HFP|Headset|WH-1000XM6|connected' | head -180 || true",
            40,
        ),
    ]

    for filename, command, timeout in commands:
        proc = adb_shell(serial, command, timeout=timeout)
        write(out_dir / filename, proc.stdout)

    logcat = adb_shell(serial, "logcat -d -v epoch", timeout=60).stdout
    write(out_dir / "logcat_epoch_full_tail.txt", "\n".join(logcat.splitlines()[-2000:]))
    focus_re = re.compile(
        r"aw882|audio|audioserver|AudioPolicy|AudioFlinger|speaker|spkr|agm|pal|tinyalsa|xrun|underrun",
        re.I,
    )
    strict_re = re.compile(
        r"FATAL EXCEPTION.*(audio|audioserver|aw882|agm|pal)|am_crash.*(audio|audioserver|aw882|agm|pal)|"
        r"am_anr.*(audio|audioserver)|Fatal signal.*(audio|audioserver|aw882|agm|pal)|"
        r"crash_dump.*(audio|audioserver|aw882|agm|pal)|audioserver.*(died|crash|fatal)|"
        r"audio.*(has died|crash|fatal)|aw882.*error=-107|dev\\[0\\]:read st failed|"
        r"aw_ar_.*failed|Failed to mixer_ctl_get_array",
        re.I,
    )
    focus: list[str] = []
    strict: list[str] = []
    for line in logcat.splitlines():
        epoch = parse_logcat_epoch(line)
        if epoch is None:
            continue
        if focus_re.search(line):
            focus.append(line)
        if epoch >= start_epoch and strict_re.search(line):
            strict.append(line)
    write(out_dir / "logcat_speaker_audio_focus_tail.txt", "\n".join(focus[-1200:]))
    write(out_dir / "strict_speaker_audio_filter.txt", "\n".join(strict[-300:]))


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
    lines.append("## runtime_state")
    lines.extend(read_lines(out_dir / "runtime_state.txt", 80))
    lines.append("")

    lines.append("## audio_services")
    lines.extend(read_lines(out_dir / "audio_services.txt", 160))
    lines.append("")

    lines.append("## audio_volume_focus")
    lines.extend(
        grep_file(
            out_dir / "audio_volume_state.txt",
            r"STREAM_MUSIC|STREAM_ACCESSIBILITY|Muted|streamVolume|Current:|Devices:|SafeMedia|mMusicActiveMs|Connected devices|A2DP|speaker",
            180,
        )
    )
    lines.append("")

    lines.append("## audio_policy_speaker_focus")
    lines.extend(
        grep_file(
            out_dir / "audio_policy.txt",
            r"Primary Output|Speaker|Speaker Safe|primary output|deep_buffer|AUDIO_DEVICE_OUT_SPEAKER|AUDIO_FORMAT|channel masks|Encoded formats|Output MixPorts",
            220,
        )
    )
    lines.append("")

    lines.append("## audio_flinger_speaker_focus")
    lines.extend(
        grep_file(
            out_dir / "audio_flinger.txt",
            r"Output thread|Standby:|Output devices|AUDIO_DEVICE_OUT_SPEAKER|AUDIO_OUTPUT_FLAG|Normal mixer raw underrun|FastMixer|Tracks|removeTrack|xrun|underrun|Patch",
            220,
        )
    )
    lines.append("")

    lines.append("## audio_hw_visibility")
    lines.extend(read_lines(out_dir / "audio_hw_visibility.txt", 180))
    lines.append("")

    lines.append("## aw882xx_runtime")
    lines.extend(read_lines(out_dir / "aw882xx_runtime.txt", 220))
    lines.append("")

    lines.append("## connectivity_bt_focus")
    lines.extend(read_lines(out_dir / "connectivity_bt_focus.txt", 160))
    lines.append("")

    strict = [line for line in read_lines(out_dir / "strict_speaker_audio_filter.txt", 300) if line.strip()]
    lines.append("## strict_speaker_audio_filter")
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
