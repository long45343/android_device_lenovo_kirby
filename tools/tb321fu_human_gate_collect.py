#!/usr/bin/env python3
"""Collect read-only TB321FU evidence around human-operated validation gates.

This tool is intentionally observational. It does not launch apps, play audio,
record audio, mount storage, toggle radios, pair Bluetooth devices, or change
settings. Run it before/during/after a human check to capture the system-side
state that explains the observed behavior.
"""

from __future__ import annotations

import argparse
import datetime as _dt
import os
from pathlib import Path
import subprocess
import sys
from typing import Iterable


DEFAULT_SERIAL = "HA2C5K1V"


GATES = {
    "core",
    "usb",
    "bluetooth_hfp",
    "folio",
    "speaker",
    "prime",
    "practical_apps",
    "thermal",
}


PRACTICAL_PACKAGES = [
    "com.onepassword.android",
    "com.amazon.avod.thirdpartyclient",
    "org.mozilla.firefox",
    "com.adguard.android",
    "com.amazon.kindle",
]


def write(path: Path, content: str | bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(content, bytes):
        path.write_bytes(content)
    else:
        path.write_text(content, encoding="utf-8", errors="replace")


def run_host(argv: list[str], timeout: int = 30) -> str:
    result = subprocess.run(
        argv,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
        timeout=timeout,
        check=False,
    )
    return result.stdout


def run_adb(serial: str, shell: str, timeout: int = 45) -> str:
    return run_host(["adb", "-s", serial, "shell", shell], timeout=timeout)


def capture_command(out_dir: Path, name: str, content: str) -> None:
    write(out_dir / name, content if content.endswith("\n") else content + "\n")


def host_state(out_dir: Path, serial: str) -> None:
    capture_command(out_dir, "host_date.txt", _dt.datetime.now().astimezone().isoformat())
    capture_command(out_dir, "host_adb_devices.txt", run_host(["adb", "devices", "-l"]))
    capture_command(out_dir, "collector_args.txt", f"serial={serial}\n")


def core_state(out_dir: Path, serial: str) -> None:
    capture_command(
        out_dir,
        "device_state.txt",
        run_adb(
            serial,
            r"""
date
id
echo ro_boot_serialno=$(getprop ro.boot.serialno)
echo ro_product_model=$(getprop ro.product.model)
echo ro_product_device=$(getprop ro.product.device)
echo slot=$(getprop ro.boot.slot_suffix)
echo boot_completed=$(getprop sys.boot_completed)
echo verifiedbootstate=$(getprop ro.boot.verifiedbootstate)
echo build_fingerprint=$(getprop ro.build.fingerprint)
echo vendor_build_fingerprint=$(getprop ro.vendor.build.fingerprint)
echo wifi_on=$(settings get global wifi_on)
echo bluetooth_on=$(settings get global bluetooth_on)
echo airplane_mode_on=$(settings get global airplane_mode_on)
""".strip(),
        ),
    )
    capture_command(
        out_dir,
        "top_activity_window.txt",
        run_adb(
            serial,
            r"""
echo '===focused/resumed activity==='
dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity|ResumedActivity|mCurrentFocus|mFocusedApp' | head -80
echo '===window focus==='
dumpsys window windows 2>/dev/null | grep -E 'mCurrentFocus|mFocusedApp|Window #[0-9]|displayId=' | head -140
""".strip(),
        ),
    )


def thermal_state(out_dir: Path, serial: str) -> None:
    capture_command(
        out_dir,
        "thermal_top.txt",
        run_adb(
            serial,
            r"""
date
dumpsys thermalservice | sed -n '1,120p'
echo '---TOP---'
top -b -n 1 -m 20 2>/dev/null
""".strip(),
        ),
    )


def usb_state(out_dir: Path, serial: str) -> None:
    capture_command(
        out_dir,
        "usb_state.txt",
        run_adb(
            serial,
            r"""
date
echo '===dumpsys usb==='
dumpsys usb
echo '===usb props==='
getprop | grep -iE 'usb|typec|mtp|adb'
echo '===block devices==='
ls -l /dev/block/by-name 2>/dev/null | sed -n '1,160p'
echo '===storage volumes==='
sm list-volumes all 2>/dev/null
echo '===mount usb/storage focus==='
mount | grep -iE 'usb|storage|media_rw|fuse|mnt/media_rw' || true
""".strip(),
            timeout=60,
        ),
    )


def bluetooth_hfp_state(out_dir: Path, serial: str) -> None:
    capture_command(
        out_dir,
        "bluetooth_manager.txt",
        run_adb(serial, "dumpsys bluetooth_manager", timeout=60),
    )
    capture_command(
        out_dir,
        "audio_bluetooth_hfp.txt",
        run_adb(
            serial,
            r"""
date
echo '===audio policy bluetooth/hfp focus==='
dumpsys media.audio_policy 2>&1 | grep -iE 'headset|handsfree|hfp|sco|bluetooth|ble|a2dp|mic|input|record|AUDIO_DEVICE_IN|AUDIO_DEVICE_OUT_BLUETOOTH|phone|communication' | head -360
echo '===audio flinger record/hfp focus==='
dumpsys media.audio_flinger 2>&1 | grep -iE 'record|input|bluetooth|sco|hfp|mic|AUDIO_DEVICE_IN|thread|session|active' | head -300
echo '===telecom/audio mode focus==='
dumpsys telecom 2>/dev/null | grep -iE 'bluetooth|headset|route|audio|call|hfp|sco' | head -220 || true
""".strip(),
            timeout=60,
        ),
    )


def folio_state(out_dir: Path, serial: str) -> None:
    capture_command(
        out_dir,
        "input_folio.txt",
        run_adb(
            serial,
            r"""
date
echo '===proc input devices==='
cat /proc/bus/input/devices
echo '===dumpsys input head==='
dumpsys input | sed -n '1,360p'
echo '===folio/hall service/log focus==='
logcat -b all -d -t 1200 | grep -iE 'folio|hall|SW_LID|tb321fu_hall|InputReader|InputDispatcher|(^|[^[:alpha:]])lid([^[:alpha:]]|$)' | tail -240
""".strip(),
            timeout=60,
        ),
    )


def speaker_state(out_dir: Path, serial: str) -> None:
    capture_command(
        out_dir,
        "speaker_audio_state.txt",
        run_adb(
            serial,
            r"""
date
echo '===audio policy speaker focus==='
dumpsys media.audio_policy 2>&1 | grep -iE 'speaker|AUDIO_DEVICE_OUT_SPEAKER|channel|mix|port|route|volume|primary' | head -360
echo '===audio flinger speaker focus==='
dumpsys media.audio_flinger 2>&1 | grep -iE 'speaker|AUDIO_DEVICE_OUT_SPEAKER|channel|track|thread|mixer|active|sampleRate|frameCount' | head -360
echo '===awinic/pal/qti audio log focus==='
logcat -b all -d -t 2000 | grep -iE 'awinic|aw882|speaker|PAL_DEVICE_OUT_SPEAKER|TDM-LPAIF|audio_route|spk' | tail -300
""".strip(),
            timeout=60,
        ),
    )


def prime_state(out_dir: Path, serial: str) -> None:
    capture_command(
        out_dir,
        "prime_widevine_state.txt",
        run_adb(
            serial,
            r"""
date
echo '===package focus==='
dumpsys package com.amazon.avod.thirdpartyclient 2>/dev/null | grep -E 'versionName=|versionCode=|targetSdk|installerPackageName=|User 0:|stopped=|enabled=|suspended=' | head -80
echo '===widevine/drm services==='
service list | grep -iE 'drm|widevine|crypto'
getprop | grep -iE 'widevine|oemcrypto|drm|rkp|spu|csr|keymint'
echo '===media metrics drm focus==='
dumpsys media.metrics 2>&1 | grep -iE 'mediadrm|widevine|oemcrypto|drm.vendor|openSession|session_opened|security_level|com.amazon.avod|com.amazon.kindle|error_code|cdm_err' | tail -320
echo '===widevine log focus==='
logcat -b all -d -t 2500 | grep -iE 'com.amazon.avod|WVCdm|QCOM-OEMCrypto|mediadrm|widevine|oemcrypto|openSession|not.provision|provision|cdm_err|error_code' | tail -320
""".strip(),
            timeout=60,
        ),
    )


def practical_apps_state(out_dir: Path, serial: str) -> None:
    package_expr = "|".join(PRACTICAL_PACKAGES)
    capture_command(
        out_dir,
        "practical_apps_state.txt",
        run_adb(
            serial,
            rf"""
date
echo '===package enabled/install focus==='
for pkg in {' '.join(PRACTICAL_PACKAGES)}; do
  echo "---$pkg---"
  dumpsys package "$pkg" 2>/dev/null | grep -E 'versionName=|versionCode=|targetSdk|installerPackageName=|User 0:|stopped=|enabled=|suspended=|quarantined=' | head -80
done
echo '===secure settings integration focus==='
settings get secure autofill_service
settings get secure enabled_accessibility_services
settings get secure enabled_notification_listeners
echo '===role holders focus==='
for role in android.app.role.BROWSER android.app.role.CREDENTIAL_PROVIDER android.app.role.ASSISTANT android.app.role.HOME; do
  echo "---$role---"
  cmd role get-role-holders --user 0 "$role" 2>&1 || cmd role get-role-holders "$role" 2>&1 || true
done
echo '===focused app logs redacted focus==='
logcat -b all -d -t 2200 | grep -iE '{package_expr}|FATAL EXCEPTION|ANR in|tombstone|SIGSEGV|Force finishing' | tail -260
""".strip(),
            timeout=80,
        ),
    )


def capture(out_dir: Path, serial: str, gates: Iterable[str]) -> None:
    selected = set(gates)
    host_state(out_dir, serial)
    if "core" in selected:
        core_state(out_dir, serial)
    if "thermal" in selected:
        thermal_state(out_dir, serial)
    if "usb" in selected:
        usb_state(out_dir, serial)
    if "bluetooth_hfp" in selected:
        bluetooth_hfp_state(out_dir, serial)
    if "folio" in selected:
        folio_state(out_dir, serial)
    if "speaker" in selected:
        speaker_state(out_dir, serial)
    if "prime" in selected:
        prime_state(out_dir, serial)
    if "practical_apps" in selected:
        practical_apps_state(out_dir, serial)


def summarize(out_dir: Path, gates: Iterable[str]) -> str:
    lines = [
        "# TB321FU human-gate read-only collection",
        "",
        f"artifact={out_dir}",
        f"gates={' '.join(gates)}",
        "",
        "## interpretation boundary",
        "This collector is read-only. It does not perform the human validation.",
        "Use it before/during/after physical or account-dependent checks to capture system-side evidence.",
        "Avoid pasting full logs publicly because package state and app logs can include device/account-adjacent metadata.",
        "",
        "## files",
    ]
    for path in sorted(out_dir.glob("*.txt")):
        if path.name == "summary.txt":
            continue
        lines.append(f"- {path.name}")
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument(
        "--gate",
        action="append",
        choices=sorted(GATES | {"all"}),
        default=[],
        help="Gate to collect. Repeatable. Default: all.",
    )
    args = parser.parse_args()

    gates = set(args.gate or ["all"])
    if "all" in gates:
        gates = set(GATES)
    gates.add("core")
    gates.add("thermal")

    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    try:
        capture(out_dir, args.serial, sorted(gates))
        write(out_dir / "summary.txt", summarize(out_dir, sorted(gates)))
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        write(out_dir / "error.txt", f"{type(exc).__name__}: {exc}\n")
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(out_dir)
    print(summarize(out_dir, sorted(gates)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
