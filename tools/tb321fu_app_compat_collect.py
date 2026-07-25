#!/usr/bin/env python3
"""Collect read-only TB321FU representative-app compatibility state."""

from __future__ import annotations

import argparse
import ipaddress
import re
import shlex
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


def redact_ipv6(text: str) -> str:
    candidate = re.compile(
        r"(?i)(?<![0-9a-f:])(?:[0-9a-f]{0,4}:){2,7}[0-9a-f]{0,4}(?![0-9a-f:])"
    )

    def replace(match: re.Match[str]) -> str:
        value = match.group(0)
        try:
            return "<ipv6>" if ipaddress.ip_address(value).version == 6 else value
        except ValueError:
            return value

    return candidate.sub(replace, text)


def redact(text: str) -> str:
    text = re.sub(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}", "<email>", text)
    text = re.sub(r"(?i)(access_token|refresh_token|id_token|auth|authorization|cookie)=\S+", r"\1=<redacted>", text)
    text = re.sub(r"(?i)(bearer)\s+[A-Za-z0-9._~+/=-]{16,}", r"\1 <redacted>", text)
    text = re.sub(r"\b[A-Fa-f0-9]{32,}\b", "<hex-token>", text)
    text = re.sub(
        r'(?i)(Wifi\s+is\s+connected\s+to\s+)"[^"]*"',
        r'\1"<ssid>"',
        text,
    )
    text = re.sub(
        r'(?i)"[^"]+"(?=(?:wpa[23]?|wep|sae|owe|eap|none)(?:\b|[-_]))',
        '"<ssid>"',
        text,
    )
    text = re.sub(
        r'(?i)((?<![A-Za-z])SSID\s*[:=]\s*)"?[^,\s>\"]+"?',
        r"\1<ssid>",
        text,
    )
    text = re.sub(r"(?i)(BSSID|MAC)(\s*[:=]\s*)[0-9a-f]{2}(?::[0-9a-f]{2}){5}", r"\1\2<mac>", text)
    text = re.sub(r"\b[0-9a-fA-F]{2}(?::[0-9a-fA-F]{2}){5}\b", "<mac>", text)
    text = re.sub(
        r"(?<![0-9.])(?:10(?:\.[0-9]{1,3}){3}|192\.168(?:\.[0-9]{1,3}){2}|172\.(?:1[6-9]|2[0-9]|3[01])(?:\.[0-9]{1,3}){2})(?![0-9.])",
        "<private-ipv4>",
        text,
    )
    text = redact_ipv6(text)
    text = re.sub(r"/data/app/(?:~~[^/\s]+/)?[^/\s]+-[^/\s]+/", "/data/app/<install-id>/", text)
    return text


def logcat_pid(line: str) -> str | None:
    match = re.match(r"^\d\d-\d\d\s+\S+\s+(\d+)\s+\d+\s+[A-Z]\s+", line)
    return match.group(1) if match else None


def normalize_logcat_message(line: str) -> str:
    return re.sub(r"^\d\d-\d\d\s+\S+\s+\d+\s+\d+\s+[A-Z]\s+", "", line).strip()


def capture_host(serial: str, out_dir: Path) -> None:
    write(out_dir / "host_date.txt", run(["date", "-Is"], timeout=5).stdout)
    write(out_dir / "host_adb_target_state.txt", adb(serial, ["get-state"], timeout=10).stdout)


def app_inventory_script() -> str:
    return r"""
echo "===third-party packages==="
pm list packages -3 -i -U | sort || true
echo "===launcher resolve==="
cmd package resolve-activity --brief android.intent.action.MAIN android.intent.category.HOME 2>&1 || true
echo "===features app/media/network focus==="
pm list features | grep -Ei 'camera|media|audio|video|drm|widevine|bluetooth|wifi|usb|opengl|vulkan|touchscreen|location|notification' | sort || true
"""


def top_activity_script() -> str:
    return r"""
echo "===focused/resumed activity==="
dumpsys activity activities 2>&1 | grep -Ei 'mResumedActivity|topResumedActivity|mFocusedApp|mCurrentFocus|ResumedActivity|Hist #' | head -220 || true
echo "===window focus==="
dumpsys window 2>&1 | grep -Ei 'mCurrentFocus|mFocusedApp|mInputMethodTarget|DisplayId|Window #|mHasSurface|mViewVisibility' | head -220 || true
"""


def network_app_script() -> str:
    return r"""
echo "===wifi status head==="
cmd wifi status 2>&1 | sed -n '1,40p' || true
echo "===connectivity focus==="
dumpsys connectivity 2>&1 | grep -Ei 'NetworkAgentInfo|validated|internet|wifi|cellular|vpn|uid|blocked|metered|default' | head -260 || true
echo "===netpolicy focus==="
dumpsys netpolicy 2>&1 | grep -Ei 'restrict|allowlist|denylist|metered|idle|uid' | head -180 || true
"""


def package_script(package_name: str) -> str:
    pkg = shlex.quote(package_name)
    return f"""
echo "===package {pkg}==="
cmd package resolve-activity --brief {pkg} 2>&1 || true
pm path {pkg} 2>&1 || true
dumpsys package {pkg} 2>&1 | grep -Ei 'Package \\[|versionName|versionCode|installerPackageName|firstInstallTime|lastUpdateTime|pkgFlags|privateFlags|uses-permission|granted=true|User 0|enabled=|stopped=|suspended=|hidden=|instant=|overlay' | head -420 || true
echo "===appops {pkg}==="
cmd appops get {pkg} 2>&1 | head -260 || true
echo "===battery/standby {pkg}==="
cmd jobscheduler get-battery-seq 2>&1 || true
am get-standby-bucket {pkg} 2>&1 || true
dumpsys deviceidle whitelist 2>&1 | grep -F {pkg} || true
"""


def practical_integration_script(package_name: str | None) -> str:
    package_block = ""
    if package_name:
        pkg = shlex.quote(package_name)
        package_block = f"""
echo "===package integration focus {pkg}==="
cmd appops get {pkg} 2>&1 | grep -Ei 'auto|access|notif|alert|overlay|vpn|run|wake|background|foreground|settings|install|storage|media|camera|audio|location' || true
dumpsys package {pkg} 2>&1 | grep -Ei 'Package \\[|versionName|installerPackageName|uses-permission|granted=true|enabled=|stopped=|suspended=|hidden=|instant=|foreground|background|autofill|credential|vpn|notification|accessibility|overlay' | head -320 || true
"""

    return r"""
echo "===secure settings integration focus==="
for key in \
  autofill_service \
  enabled_accessibility_services \
  enabled_notification_listeners \
  enabled_vr_listeners \
  default_input_method; do
  echo "$key=$(settings get secure "$key" 2>&1)"
done
echo "===role holders focus==="
for role in \
  android.app.role.BROWSER \
  android.app.role.CREDENTIAL_PROVIDER \
  android.app.role.ASSISTANT \
  android.app.role.HOME; do
  echo "---$role---"
  cmd role get-role-holders --user 0 "$role" 2>&1 || \
    cmd role get-role-holders "$role" 2>&1 || true
done
echo "===vpn/connectivity focus==="
dumpsys connectivity 2>&1 | grep -Ei 'vpn|validated|default|NetworkAgentInfo|uid|package|blocked|metered|underlying|legacy' | head -320 || true
echo "===netpolicy integration focus==="
dumpsys netpolicy 2>&1 | grep -Ei 'restrict|allowlist|denylist|metered|idle|uid|background|foreground|vpn' | head -260 || true
echo "===deviceidle whitelist focus==="
dumpsys deviceidle whitelist 2>&1 || true
""" + package_block


def capture_device(serial: str, out_dir: Path, package_name: str | None) -> None:
    state = adb(serial, ["get-state"], timeout=10)
    write(out_dir / "adb_state.txt", state.stdout)
    if state.stdout.strip() != "device":
        raise RuntimeError(f"{serial} is not adb device: {state.stdout.strip()!r}")

    capture_started = adb_shell(serial, "date '+%m-%d %H:%M:%S.000'", timeout=10).stdout.strip()
    if not re.fullmatch(r"\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.000", capture_started):
        raise RuntimeError(f"invalid device logcat start time: {capture_started!r}")
    write(
        out_dir / "logcat_window.env",
        "\n".join(
            [
                "logcat_window_mode=device_clock_since",
                f"logcat_start={capture_started}",
                "logcat_clear=none",
            ]
        ),
    )

    commands: list[tuple[str, str, int]] = [
        (
            "device_state.txt",
            "echo device_date=$(date -Iseconds); "
            "echo id=$(id); "
            "echo shell_uid=$(id -u); "
            "echo ro_boot_serialno=$(getprop ro.boot.serialno); "
            "echo ro_product_model=$(getprop ro.product.model); "
            "echo ro_product_device=$(getprop ro.product.device); "
            "echo slot=$(getprop ro.boot.slot_suffix); "
            "echo boot_completed=$(getprop sys.boot_completed); "
            "echo kernel_release=$(uname -r); "
            "echo boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null); "
            "echo selinux=$(getenforce); "
            "echo system_server_start_count=$(getprop sys.system_server.start_count); "
            "echo ro_build_tags=$(getprop ro.build.tags); "
            "echo ro_build_type=$(getprop ro.build.type); "
            "echo ro_debuggable=$(getprop ro.debuggable); "
            "echo ro_boot_verifiedbootstate=$(getprop ro.boot.verifiedbootstate); "
            "echo adb_root=$(getprop service.adb.root); "
            "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
            "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); "
            "echo wifi_on=$(settings get global wifi_on); "
            "echo bluetooth_on=$(settings get global bluetooth_on)",
            20,
        ),
        ("app_inventory.txt", app_inventory_script(), 35),
        ("top_activity_window.txt", top_activity_script(), 35),
        ("network_app_state.txt", network_app_script(), 35),
        ("practical_app_integration_focus.txt", practical_integration_script(package_name), 35),
        ("activity_services_focus.txt", "dumpsys activity services 2>&1 | grep -Ei 'ServiceRecord|foreground|executing|process|started|uid' | head -260 || true", 35),
        ("process_focus.txt", "ps -A -o USER,PID,PPID,NAME,ARGS 2>&1 | grep -Ei 'app|gms|media|webview|chrome|photos|youtube|netflix|video|player' | head -260 || true", 20),
        ("media_metrics_app_focus.txt", "dumpsys media.metrics 2>&1 | grep -Ei 'app|uid|package|media|codec|drm|player|error' | head -320 || true", 40),
        ("package_session_focus.txt", "cmd package list staged-sessions 2>&1 || true; cmd package list 2>&1 | head -160 || true", 20),
    ]
    if package_name:
        commands.append(("package_focus.txt", package_script(package_name), 35))

    package_pids: set[str] = set()
    if package_name:
        pid_proc = adb_shell(serial, f"pidof {shlex.quote(package_name)} 2>/dev/null || true", timeout=10)
        package_pids = {pid for pid in pid_proc.stdout.split() if pid.isdigit()}
        write(out_dir / "package_pids.txt", " ".join(sorted(package_pids)) or "(not running)")

    for filename, command, timeout in commands:
        proc = adb_shell(serial, command, timeout=timeout)
        write(out_dir / filename, redact(proc.stdout))

    logcat_command = f"logcat -d -v threadtime -T {shlex.quote(capture_started)}"
    logcat = adb_shell(serial, logcat_command, timeout=60).stdout
    focus_pattern = re.compile(
        r"ActivityTaskManager|ActivityManager|WindowManager|PackageManager|StrictMode|ANR|FATAL EXCEPTION|crash|has died|not responding|SecurityException|Permission Denial"
        + (("|" + re.escape(package_name)) if package_name else ""),
        re.I,
    )
    strict_pattern = re.compile(
        r"\b(FATAL EXCEPTION|ANR in|am_crash|am_anr|native crash|tombstoned|segfault|Fatal signal|crash_dump|not responding)\b",
        re.I,
    )
    warning_pattern = re.compile(
        r"\b(SecurityException|Permission Denial|has died|ProviderInstaller|GoogleApiManager|FlagRegistrar|ANRReport|getAccessToken)\b",
        re.I,
    )
    focus_lines: list[str] = []
    strict_lines: list[str] = []
    warning_lines: list[str] = []
    spam_counts: dict[str, int] = {}
    for line in logcat.splitlines():
        is_package_pid_line = bool(package_pids and logcat_pid(line) in package_pids)
        if focus_pattern.search(line) or is_package_pid_line:
            focus_lines.append(redact(line))
        if strict_pattern.search(line) and (not package_name or package_name in line or "Activity" in line):
            strict_lines.append(redact(line))
        if warning_pattern.search(line) and (not package_name or package_name in line or "Activity" in line or is_package_pid_line):
            warning_lines.append(redact(line))
        if is_package_pid_line:
            normalized = redact(normalize_logcat_message(line))
            if normalized:
                spam_counts[normalized] = spam_counts.get(normalized, 0) + 1
    write(out_dir / "logcat_app_focus_redacted.txt", "\n".join(focus_lines[-2000:]))
    write(out_dir / "strict_app_compat_filter_redacted.txt", "\n".join(strict_lines[-800:]))
    write(out_dir / "warning_app_compat_filter_redacted.txt", "\n".join(warning_lines[-800:]))
    spam_lines = [
        f"{count}x {message}"
        for message, count in sorted(spam_counts.items(), key=lambda item: (-item[1], item[0]))
        if count >= 25
    ]
    write(out_dir / "logspam_app_compat_redacted.txt", "\n".join(spam_lines[:200]) or "(empty)")


def first_lines(path: Path, limit: int) -> list[str]:
    if not path.exists():
        return []
    return path.read_text(encoding="utf-8", errors="replace").splitlines()[:limit]


def summarize(out_dir: Path, package_name: str | None) -> str:
    lines: list[str] = [f"artifact={out_dir}"]
    lines.append("## interpretation boundary")
    lines.append("This collector is read-only and does not launch or operate apps.")
    lines.append("Use the paired operator_log worksheet for human app behavior results.")
    lines.append("Notification bodies, account identifiers, and token-like strings should not be captured.")
    lines.append("")
    lines.append(f"package={package_name or '(not specified)'}")
    lines.append("")

    for name, limit in [
        ("device_state.txt", 80),
        ("top_activity_window.txt", 180),
        ("package_focus.txt", 220),
        ("practical_app_integration_focus.txt", 240),
        ("network_app_state.txt", 160),
        ("media_metrics_app_focus.txt", 160),
        ("logspam_app_compat_redacted.txt", 80),
        ("strict_app_compat_filter_redacted.txt", 200),
        ("warning_app_compat_filter_redacted.txt", 200),
        ("logcat_app_focus_redacted.txt", 160),
    ]:
        path = out_dir / name
        if not path.exists():
            continue
        lines.append(f"## {name}")
        content = first_lines(path, limit)
        lines.extend(content if content else ["(empty)"])
        lines.append("")
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument(
        "--package",
        action="append",
        help="Optional package name for focused package/appops/log review. Repeatable.",
    )
    args = parser.parse_args()

    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    try:
        packages = args.package or [None]
        if len(packages) == 1:
            capture_host(args.serial, out_dir)
            capture_device(args.serial, out_dir, packages[0])
            write(out_dir / "summary.txt", summarize(out_dir, packages[0]))
        else:
            write(out_dir / "summary.txt", "packages=" + " ".join(packages) + "\n")
            for package_name in packages:
                package_dir = out_dir / package_name
                package_dir.mkdir(parents=True, exist_ok=True)
                capture_host(args.serial, package_dir)
                capture_device(args.serial, package_dir, package_name)
                write(package_dir / "summary.txt", summarize(package_dir, package_name))
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        write(out_dir / "error.txt", f"{exc}\n")
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(out_dir)
    print((out_dir / "summary.txt").read_text(encoding="utf-8", errors="replace"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
