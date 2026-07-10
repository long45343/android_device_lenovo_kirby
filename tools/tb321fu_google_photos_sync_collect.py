#!/usr/bin/env python3
"""Collect read-only Google Photos account/sync evidence on TB321FU."""

from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
import sys
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
PHOTOS_PKG = "com.google.android.apps.photos"

EMAIL_RE = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
ACCOUNT_NAME_RE = re.compile(r"(Account\s*\{?name=)[^,\}\s]+", re.I)
TOKEN_RE = re.compile(r"((?:auth)?token=)[^,\s\}]+", re.I)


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


def redact(text: str) -> str:
    text = EMAIL_RE.sub("<redacted-email>", text)
    text = ACCOUNT_NAME_RE.sub(r"\1<redacted-account>", text)
    text = TOKEN_RE.sub(r"\1<redacted-token>", text)
    return text


def write(path: Path, content: str, *, redact_content: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if redact_content:
        content = redact(content)
    path.write_text(content if content.endswith("\n") else content + "\n", encoding="utf-8")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def capture_host(out_dir: Path) -> None:
    write(out_dir / "host_date.txt", run(["date", "-Is"], timeout=5).stdout)
    write(out_dir / "host_adb_devices.txt", run(["adb", "devices", "-l"], timeout=10).stdout, redact_content=True)


def capture_command(
    serial: str,
    out_dir: Path,
    filename: str,
    command: str,
    *,
    timeout: int = 30,
    redact_content: bool = False,
) -> None:
    proc = adb_shell(serial, command, timeout=timeout)
    header = f"$ adb -s {serial} shell {command}\nreturncode={proc.returncode}\n\n"
    write(out_dir / filename, header + proc.stdout, redact_content=redact_content)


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

    commands: list[tuple[str, str, int, bool]] = [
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
            "echo master_sync=$(settings get global master_sync_enabled 2>/dev/null)",
            20,
            False,
        ),
        (
            "photos_package_permissions.txt",
            f"pm path {PHOTOS_PKG}; "
            f"cmd package list packages -i | grep {PHOTOS_PKG} || true; "
            f"dumpsys package {PHOTOS_PKG} 2>&1 | "
            "grep -E 'versionName|versionCode|firstInstallTime|lastUpdateTime|installerPackageName|Package \\[|READ_MEDIA|ACCESS_MEDIA_LOCATION|CAMERA|POST_NOTIFICATIONS|granted=true|granted=false' | head -220; "
            f"echo '===appops==='; cmd appops get {PHOTOS_PKG} 2>&1",
            45,
            False,
        ),
        (
            "accounts_focus_redacted.txt",
            "echo '===cmd account list==='; cmd account list 2>&1 || true; "
            "echo '===dumpsys account focus==='; dumpsys account 2>&1 | "
            "grep -Ei 'Account|accounts:|type=|com.google|sync|visibility|authenticator|registered' | head -260 || true",
            60,
            True,
        ),
        (
            "content_sync_focus_redacted.txt",
            "echo '===content service focus==='; dumpsys content 2>&1 | "
            "grep -Ei 'Sync|syncadapter|sync adapter|isSyncable|syncAutomatically|Periodic|Pending|Active|"
            "com.google|photos|media|authority|account|master' | head -420 || true",
            80,
            True,
        ),
        (
            "jobscheduler_photos_sync_focus_redacted.txt",
            f"dumpsys jobscheduler 2>&1 | "
            f"grep -Ei '{PHOTOS_PKG}|photos|backup|upload|sync|gms|com.google.android.gms' -A 8 -B 4 | head -500 || true",
            70,
            True,
        ),
        (
            "alarm_photos_sync_focus_redacted.txt",
            f"dumpsys alarm 2>&1 | "
            f"grep -Ei '{PHOTOS_PKG}|photos|backup|upload|sync|gms|com.google.android.gms' -A 6 -B 3 | head -360 || true",
            60,
            True,
        ),
        (
            "notification_photos_focus_redacted.txt",
            f"dumpsys notification 2>&1 | "
            f"grep -Ei '{PHOTOS_PKG}|photos|NotificationBackup|NotificationRestore|Photo' -A 5 -B 3 | head -220 || true",
            60,
            True,
        ),
        (
            "gms_photos_dependency_focus_redacted.txt",
            "echo '===gms package brief==='; "
            "dumpsys package com.google.android.gms 2>&1 | grep -E 'versionName|versionCode|firstInstallTime|lastUpdateTime|Package \\[' | head -80; "
            "echo '===gms processes==='; ps -A -o USER,PID,PPID,NAME,ARGS 2>&1 | grep -E 'com.google.android.gms|com.google.android.apps.photos' | grep -v grep || true",
            45,
            True,
        ),
        (
            "media_store_probe.txt",
            "echo '===media images sample==='; "
            "content query --uri content://media/external/images/media --projection _id 2>&1 | head -5; "
            "echo '===media videos sample==='; "
            "content query --uri content://media/external/video/media --projection _id 2>&1 | head -5; "
            "echo '===media dirs==='; ls -ld /sdcard/DCIM /sdcard/Pictures /sdcard/Movies 2>&1",
            30,
            False,
        ),
        (
            "connectivity_focus.txt",
            "cmd wifi status 2>&1 | sed -n '1,40p'; "
            "echo '===connectivity validated focus==='; "
            "dumpsys connectivity 2>&1 | grep -Ei 'DefaultNetwork|VALIDATED|LinkProperties|InterfaceName: wlan0|DnsAddresses|PrivateDns' | head -80 || true; "
            "echo '===ping 8.8.8.8==='; ping -c 2 -W 2 8.8.8.8 2>&1; "
            "echo '===ping google.com==='; ping -c 2 -W 2 google.com 2>&1",
            45,
            False,
        ),
        (
            "photos_process_focus_redacted.txt",
            f"pidof {PHOTOS_PKG}; "
            f"ps -A -o USER,PID,PPID,NAME,ARGS 2>&1 | grep -F {PHOTOS_PKG} | grep -v grep || true; "
            "echo '===activity focus==='; "
            "dumpsys activity activities 2>&1 | grep -E 'topResumedActivity|ResumedActivity|mCurrentFocus|mFocusedApp|mLastPausedActivity' | head -80 || true",
            30,
            True,
        ),
    ]
    for filename, command, timeout, redact_content in commands:
        capture_command(serial, out_dir, filename, command, timeout=timeout, redact_content=redact_content)

    logcat = adb_shell(serial, "logcat -d -v epoch", timeout=60).stdout
    focus_re = re.compile(
        rf"{PHOTOS_PKG}|photos|backup|upload|sync|SyncManager|ContentService|com\.google\.android\.gms|MediaProvider",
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
    write(out_dir / "logcat_photos_sync_focus_tail_redacted.txt", "\n".join(focus[-1500:]), redact_content=True)
    write(out_dir / "strict_photos_sync_filter_redacted.txt", "\n".join(strict[-300:]), redact_content=True)


def read_lines(path: Path, limit: int) -> list[str]:
    if not path.exists():
        return []
    return path.read_text(encoding="utf-8", errors="replace").splitlines()[:limit]


def parse_logcat_epoch(line: str) -> int | None:
    match = re.match(r"\s*(\d+)(?:\.\d+)?\s", line)
    if not match:
        return None
    try:
        return int(match.group(1))
    except ValueError:
        return None


def grep_file(path: Path, pattern: str, limit: int) -> list[str]:
    if not path.exists():
        return []
    regex = re.compile(pattern, re.I)
    lines: list[str] = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("$ adb ") or line.startswith("returncode="):
            continue
        if "queriesIntents=[" in line:
            continue
        if regex.search(line):
            lines.append(line.rstrip())
            if len(lines) >= limit:
                break
    return lines


def file_manifest(out_dir: Path) -> str:
    rows = ["sha256 size path"]
    for path in sorted(out_dir.rglob("*")):
        if path.is_file() and path.name != "file_manifest.txt":
            rows.append(f"{sha256(path)} {path.stat().st_size} {path.relative_to(out_dir)}")
    return "\n".join(rows) + "\n"


def summarize(out_dir: Path) -> str:
    strict = [line for line in read_lines(out_dir / "strict_photos_sync_filter_redacted.txt", 300) if line.strip()]
    lines: list[str] = [f"artifact={out_dir}", ""]
    lines.append("## runtime_state")
    lines.extend(read_lines(out_dir / "runtime_state.txt", 80))
    lines.append("")
    lines.append("## photos_package_permissions")
    lines.extend(grep_file(out_dir / "photos_package_permissions.txt", r"versionName|installer|READ_MEDIA|ACCESS_MEDIA_LOCATION|CAMERA|POST_NOTIFICATIONS|allow|deny|foreground", 120))
    lines.append("")
    lines.append("## accounts_focus_redacted")
    lines.extend(grep_file(out_dir / "accounts_focus_redacted.txt", r"com.google|Account|accounts:|type=|authenticator|registered", 180))
    lines.append("")
    lines.append("## content_sync_focus_redacted")
    lines.extend(grep_file(out_dir / "content_sync_focus_redacted.txt", r"master|sync|photos|com.google|media|authority|isSyncable|syncAutomatically|Pending|Active", 140))
    lines.append("")
    lines.append("## jobscheduler_photos_sync_focus_redacted")
    lines.extend(grep_file(out_dir / "jobscheduler_photos_sync_focus_redacted.txt", r"photos|backup|upload|sync|com.google|Requires:|Satisfied constraints|Has media backup exemption", 120))
    lines.append("")
    lines.append("## notification_photos_focus_redacted")
    lines.extend(grep_file(out_dir / "notification_photos_focus_redacted.txt", r"com.google.android.apps.photos|NotificationBackup|PhotoPickerSync|backup_|AppSettings|importance", 90))
    lines.append("")
    lines.append("## media_store_probe")
    lines.extend(read_lines(out_dir / "media_store_probe.txt", 80))
    lines.append("")
    lines.append("## connectivity_focus")
    lines.extend(grep_file(out_dir / "connectivity_focus.txt", r"Wifi is|VALIDATED|InterfaceName|DnsAddresses|packet loss|unknown host|failure", 140))
    lines.append("")
    lines.append("## photos_process_focus_redacted")
    lines.extend(read_lines(out_dir / "photos_process_focus_redacted.txt", 120))
    lines.append("")
    lines.append("## strict_photos_sync_filter_redacted")
    lines.append(f"strict_line_count={len(strict)}")
    lines.extend(strict)
    lines.append("")
    lines.append("## boundary")
    lines.append("redaction_applied=1")
    lines.append("no_photos_launch_or_ui_automation=1")
    lines.append("no_account_or_sync_setting_change=1")
    lines.append("no_permission_setting_change=1")
    lines.append("no_root_adb_tcp_usb_role_build_flash_partition_avb_fstab_userdata_metadata_vendor_blob_or_slot_b_recovery_change=1")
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
