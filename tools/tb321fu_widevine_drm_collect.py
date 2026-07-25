#!/usr/bin/env python3
"""Collect read-only TB321FU Widevine/MediaDrm state."""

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


def drm_file_inventory_script() -> str:
    return r"""
for base in /vendor /odm /product /system_ext /system; do
  [ -d "$base" ] || continue
  echo "===$base drm/widevine files==="
  find "$base" -maxdepth 6 \( \
    -iname '*widevine*' -o \
    -iname '*wv*drm*' -o \
    -iname '*drm*' -o \
    -iname '*oemcrypto*' -o \
    -iname '*mediadrm*' -o \
    -iname '*hdcp*' \
  \) -print 2>&1 | sort | head -500
done
"""


def drm_property_probe_script() -> str:
    return r"""
echo "===drm/widevine/media properties==="
getprop | grep -Ei 'drm|widevine|mediadrm|oemcrypto|hdcp|media\.drm|crypto|cas|keymint|keymaster|tee|verifiedboot|vbmeta|bootloader' | sort || true
echo "===drm services==="
service list | grep -Ei 'drm|widevine|crypto|cas|media' || true
echo "===drm commands==="
cmd -l | grep -Ei 'drm|media|cas' || true
echo "===drm features==="
pm list features | grep -Ei 'drm|widevine|media|hdcp|secure|codec' | sort || true
echo "===drm packages==="
pm list packages | grep -Ei 'drm|widevine|netflix|youtube|prime|disney|photos|video|media' | sort || true
"""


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
            "echo ro_boot_verifiedbootstate=$(getprop ro.boot.verifiedbootstate); "
            "echo ro_boot_vbmeta_device_state=$(getprop ro.boot.vbmeta.device_state); "
            "echo ro_boot_flash_locked=$(getprop ro.boot.flash.locked); "
            "echo ro_boot_veritymode=$(getprop ro.boot.veritymode); "
            "echo ro_boot_warranty_bit=$(getprop ro.boot.warranty_bit); "
            "echo adb_root=$(getprop service.adb.root); "
            "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
            "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port)",
            20,
        ),
        (
            "identity_prime_package_state.txt",
            "echo '===device identity props==='; "
            "getprop | grep -Ei '(^\\[ro\\.(build|product|odm|vendor|system|system_ext|bootimage|boot|treble)|fingerprint|description|tags|type|brand|manufacturer|model|device|marketname|version\\.security_patch|first_api|vbmeta|verifiedboot|flash\\.locked|unlock|warranty|debuggable|secure|build\\.keys|build\\.flavor|build\\.type)' | sort || true; "
            "echo '===packages prime/play/gms==='; "
            "for p in com.amazon.avod.thirdpartyclient com.android.vending com.google.android.gms com.google.android.gsf; do "
            "echo ---$p---; pm path $p 2>&1; "
            "dumpsys package $p 2>&1 | grep -Ei 'versionName=|versionCode=|targetSdk=|minSdk=|flags=|privateFlags=|pkgFlags=|enabled=|stopped=|installerPackageName|firstInstallTime|lastUpdateTime' | head -220; "
            "done",
            40,
        ),
        ("drm_property_probe.txt", drm_property_probe_script(), 30),
        ("lshal_drm.txt", "lshal 2>&1 | grep -Ei 'drm|widevine|clearkey|cas|crypto|oemcrypto|hdcp|keymint|keymaster' || true", 30),
        ("dumpsys_media_drm.txt", "dumpsys media.drm 2>&1", 40),
        ("dumpsys_media_metrics_drm.txt", "dumpsys media.metrics 2>&1 | grep -Ei 'drm|widevine|crypto|oemcrypto|security|secure|hdcp|cas' || true", 40),
        ("dumpsys_media_resource_monitor.txt", "dumpsys media_resource_monitor 2>&1 || true", 30),
        ("dumpsys_media_player_drm_focus.txt", "dumpsys media.player 2>&1 | grep -Ei 'drm|widevine|crypto|secure|oemcrypto|hdcp|cas|codec|c2\\.qti' | head -1000 || true", 40),
        ("drm_file_inventory.txt", drm_file_inventory_script(), 40),
        ("init_services_drm.txt", "getprop | grep -Ei '^\\[init\\.svc\\..*(drm|widevine|media|crypto|cas|keymint|keymaster)' | sort || true", 20),
        ("ps_drm_media.txt", "ps -A -o USER,PID,PPID,NAME,ARGS 2>&1 | grep -Ei 'drm|widevine|media|crypto|cas|keymint|keymaster|tee' || true", 20),
        ("cmd_wifi_status_head.txt", "cmd wifi status | sed -n '1,16p'", 20),
    ]
    for filename, command, timeout in commands:
        proc = adb_shell(serial, command, timeout=timeout)
        write(out_dir / filename, proc.stdout)

    logcat = adb_shell(serial, "logcat -d -v threadtime", timeout=60).stdout
    write(out_dir / "logcat_full_tail.txt", "\n".join(logcat.splitlines()[-2000:]))
    focus = []
    pattern = re.compile(r"drm|widevine|oemcrypto|mediadrm|clearkey|cas|hdcp|crypto|secure decoder", re.I)
    for line in logcat.splitlines():
        if pattern.search(line):
            focus.append(line)
    write(out_dir / "logcat_drm_focus.txt", "\n".join(focus[-2000:]))
    strict = []
    strict_pattern = re.compile(r"\b(FATAL EXCEPTION|native crash|tombstoned|segfault|abort|ANR)\b|drm.*(denied|fail|error)|widevine.*(denied|fail|error)|oemcrypto.*(denied|fail|error)", re.I)
    for line in focus:
        if strict_pattern.search(line):
            strict.append(line)
    write(out_dir / "strict_drm_filter.txt", "\n".join(strict))


def first_lines(path: Path, limit: int) -> list[str]:
    if not path.exists():
        return []
    return path.read_text(encoding="utf-8", errors="replace").splitlines()[:limit]


def grep_lines(path: Path, pattern: str, limit: int) -> list[str]:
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
    lines.append("## interpretation boundary")
    lines.append("This read-only collector captures framework/HAL/filesystem/log evidence.")
    lines.append("It does not launch protected content and does not by itself prove L1 playback.")
    lines.append("Use the human worksheet or an approved app/DRM-info observation for final protected-playback behavior.")
    lines.append("")

    lines.append("## device_state.txt")
    lines.extend(first_lines(out_dir / "device_state.txt", 80))
    lines.append("")

    lines.append("## dumpsys media.drm focus")
    lines.extend(first_lines(out_dir / "dumpsys_media_drm.txt", 220))
    lines.append("")

    lines.append("## property/service DRM focus")
    lines.extend(first_lines(out_dir / "drm_property_probe.txt", 220))
    lines.append("")

    lines.append("## identity / Prime package focus")
    lines.extend(grep_lines(out_dir / "identity_prime_package_state.txt", r"ro\.build\.(fingerprint|tags|type)|ro\.(system|product|system_ext|vendor|odm)\.build\.tags|ro\.debuggable|ro\.boot\.verifiedbootstate|versionName=|versionCode=|targetSdk=", 220))
    lines.append("")

    lines.append("## lshal DRM focus")
    lines.extend(first_lines(out_dir / "lshal_drm.txt", 160))
    lines.append("")

    lines.append("## Widevine/OEMCrypto file focus")
    lines.extend(grep_lines(out_dir / "drm_file_inventory.txt", r"widevine|wv|oemcrypto|mediadrm|hdcp", 220))
    lines.append("")

    lines.append("## media metrics DRM focus")
    lines.extend(first_lines(out_dir / "dumpsys_media_metrics_drm.txt", 180))
    lines.append("")

    lines.append("## strict DRM filter")
    strict = first_lines(out_dir / "strict_drm_filter.txt", 200)
    if strict:
        lines.extend(strict)
    else:
        lines.append("(empty)")
    lines.append("")

    lines.append("## logcat DRM focus tail")
    log_focus = out_dir / "logcat_drm_focus.txt"
    lines.extend(log_focus.read_text(encoding="utf-8", errors="replace").splitlines()[-160:] if log_focus.exists() else [])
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
