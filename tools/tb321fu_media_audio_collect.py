#!/usr/bin/env python3
"""Collect read-only TB321FU media codec and advanced-audio state."""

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
            "device_state.txt",
            "echo device_date=$(date -Iseconds); "
            "echo id=$(id); "
            "echo ro_boot_serialno=$(getprop ro.boot.serialno); "
            "echo ro_product_model=$(getprop ro.product.model); "
            "echo ro_product_device=$(getprop ro.product.device); "
            "echo slot=$(getprop ro.boot.slot_suffix); "
            "echo boot_completed=$(getprop sys.boot_completed); "
            "echo system_server_start_count=$(getprop sys.system_server.start_count); "
            "echo adb_root=$(getprop service.adb.root); "
            "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
            "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); "
            "echo service_adb_tls_port=$(getprop service.adb.tls.port); "
            "echo wifi_on=$(settings get global wifi_on); "
            "echo bluetooth_on=$(settings get global bluetooth_on)",
            20,
        ),
        ("service_list_media_audio.txt", "service list | grep -Ei 'media|audio|bluetooth' || true", 20),
        ("cmd_list_media_audio.txt", "cmd -l | grep -Ei 'media|audio|bluetooth|device_config' || true", 20),
        ("media_properties.txt", "getprop | grep -Ei 'media|audio|codec|c2|dolby|dax|dms|dvs|bluetooth|a2dp|ldac|aptx' | sort", 20),
        ("init_services_media_audio.txt", "getprop | grep -Ei '^\\[init\\.svc\\..*(media|audio|codec|c2|dolby|dax|dms|dvs|bluetooth)' | sort", 20),
        ("lshal_media_audio.txt", "lshal 2>&1 | grep -Ei 'media|codec|c2|audio|bluetooth|dolby|dax|dms|dvs' || true", 30),
        ("dumpsys_media_player.txt", "dumpsys media.player", 40),
        ("dumpsys_media_metrics.txt", "dumpsys media.metrics", 40),
        ("dumpsys_audio_policy.txt", "dumpsys media.audio_policy", 40),
        ("dumpsys_audio_flinger.txt", "dumpsys media.audio_flinger", 40),
        ("dumpsys_bluetooth_manager.txt", "dumpsys bluetooth_manager", 40),
        ("audio_policy_focus.txt", "dumpsys media.audio_policy | grep -Ei 'a2dp|bluetooth|ldac|aptx|aac|sbc|encoded|offload|direct|speaker|deep|output' | head -800 || true", 40),
        ("audio_flinger_focus.txt", "dumpsys media.audio_flinger | grep -Ei 'a2dp|bluetooth|ldac|aptx|aac|sbc|offload|direct|speaker|track|mixer|thread' | head -800 || true", 40),
        ("bluetooth_codec_focus.txt", "dumpsys bluetooth_manager | grep -Ei 'a2dp|codec|ldac|aptx|aac|sbc|offload|active|connected|wh-1000xm6|headset|hid|avrcp|optional' | head -1000 || true", 40),
        ("media_codec_files.txt", media_codec_files_script(), 30),
        ("dolby_runtime_search.txt", dolby_runtime_script(), 30),
        ("qti_c2audio_runtime.txt", qti_c2audio_script(), 30),
        ("package_audio_features.txt", package_audio_features_script(), 30),
        ("cmd_wifi_status_head.txt", "cmd wifi status | sed -n '1,16p'", 20),
    ]
    for filename, command, timeout in commands:
        proc = adb_shell(serial, command, timeout=timeout)
        write(out_dir / filename, proc.stdout)

    logcat = adb_shell(serial, "logcat -d -v threadtime", timeout=60).stdout
    write(out_dir / "logcat_full_tail.txt", "\n".join(logcat.splitlines()[-2000:]))
    focus = []
    pattern = re.compile(r"media|codec|c2\.|audio|a2dp|bluetooth|ldac|aptx|dolby|dax|dms|dvs", re.I)
    for line in logcat.splitlines():
        if pattern.search(line):
            focus.append(line)
    write(out_dir / "logcat_media_audio_focus.txt", "\n".join(focus[-2000:]))


def media_codec_files_script() -> str:
    return r"""
for base in /vendor/etc /odm/etc /product/etc /system_ext/etc /system/etc; do
  [ -d "$base" ] || continue
  echo "===$base media codec/audio files==="
  find "$base" -maxdepth 4 \( -iname '*media_codecs*' -o -iname '*codec*xml' -o -iname '*audio*xml' \) -print 2>&1 | sort | head -300
done
"""


def dolby_runtime_script() -> str:
    return r"""
echo "===packages==="
pm list packages | grep -Ei 'dolby|dax|dms|dvs' || true
echo "===features==="
pm list features | grep -Ei 'dolby|dax|dms|dvs|audio|media|codec' || true
echo "===services==="
service list | grep -Ei 'dolby|dax|dms|dvs' || true
echo "===props==="
getprop | grep -Ei 'dolby|dax|dms|dvs' | sort || true
echo "===files==="
for base in /vendor /odm /product /system_ext /system; do
  [ -d "$base" ] || continue
  echo "---$base---"
  find "$base" -maxdepth 5 \( -iname '*dolby*' -o -iname '*dax*' -o -iname '*dms*' -o -iname '*dvs*' \) -print 2>&1 | sort | head -300
done
"""


def qti_c2audio_script() -> str:
    return r"""
echo "===qti c2 props/services==="
getprop | grep -Ei 'qti.*c2|c2.*qti|media.*c2|codec2' | sort || true
echo "===qti c2 services==="
service list | grep -Ei 'qti|codec|c2|media' || true
echo "===qti c2 files==="
for base in /vendor/bin /vendor/bin/hw /vendor/lib64 /vendor/lib /odm/lib64 /odm/bin/hw; do
  [ -d "$base" ] || continue
  echo "---$base---"
  find "$base" -maxdepth 2 \( -iname '*c2*' -o -iname '*codec2*' -o -iname '*mm*codec*' \) -print 2>&1 | sort | head -300
done
"""


def package_audio_features_script() -> str:
    return r"""
echo "===audio/media/bluetooth features==="
pm list features | grep -Ei 'audio|media|codec|bluetooth|usb|camera' | sort || true
echo "===audio packages==="
pm list packages | grep -Ei 'audio|music|sound|dolby|dax|vlc|youtube|photos' | sort || true
"""


def first_lines(path: Path, limit: int) -> list[str]:
    text = path.read_text(encoding="utf-8", errors="replace")
    return text.splitlines()[:limit]


def grep_lines(path: Path, pattern: str, limit: int) -> list[str]:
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
    lines.append("## device_state.txt")
    lines.extend(first_lines(out_dir / "device_state.txt", 80))
    lines.append("")

    player = out_dir / "dumpsys_media_player.txt"
    qti = grep_lines(player, r"c2\.qti", 120)
    sw = grep_lines(player, r"c2\.android|codec2::software", 80)
    dolby_codecs = grep_lines(player, r"dolby|dax|dms|dvs", 80)
    audio_codecs = grep_lines(player, r"audio/|c2\.qti\..*audio|audio.*c2\.qti", 120)
    lines.append("## media.player codec focus")
    lines.append(f"qti_codec_lines={len(qti)}")
    lines.extend(qti)
    lines.append(f"software_or_aosp_lines={len(sw)}")
    lines.extend(sw)
    lines.append(f"audio_codec_lines={len(audio_codecs)}")
    lines.extend(audio_codecs)
    lines.append(f"dolby_codec_lines={len(dolby_codecs)}")
    lines.extend(dolby_codecs)
    lines.append("")

    lines.append("## bluetooth codec focus")
    lines.extend(first_lines(out_dir / "bluetooth_codec_focus.txt", 180))
    lines.append("")

    lines.append("## audio policy focus")
    lines.extend(first_lines(out_dir / "audio_policy_focus.txt", 180))
    lines.append("")

    lines.append("## dolby runtime search")
    lines.extend(first_lines(out_dir / "dolby_runtime_search.txt", 200))
    lines.append("")

    lines.append("## qti c2audio runtime")
    lines.extend(first_lines(out_dir / "qti_c2audio_runtime.txt", 200))
    lines.append("")

    lines.append("## package audio/media features")
    lines.extend(first_lines(out_dir / "package_audio_features.txt", 160))
    lines.append("")

    lines.append("## logcat media/audio focus tail")
    lines.extend((out_dir / "logcat_media_audio_focus.txt").read_text(encoding="utf-8", errors="replace").splitlines()[-100:])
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
