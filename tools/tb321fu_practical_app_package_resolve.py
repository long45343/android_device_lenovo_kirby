#!/usr/bin/env python3
"""Resolve practical TB321FU app package names from the current runtime."""

from __future__ import annotations

import argparse
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

from tb321fu_app_compat_collect import redact


DEFAULT_SERIAL = "HA2C5K1V"


@dataclass(frozen=True)
class PracticalApp:
    label: str
    candidates: tuple[str, ...]
    focus: str


PRACTICAL_APPS = [
    PracticalApp(
        label="1Password",
        candidates=("com.onepassword.android", "com.agilebits.onepassword"),
        focus="credential provider, autofill, biometric/unlock, secure storage",
    ),
    PracticalApp(
        label="Amazon Prime Video",
        candidates=("com.amazon.avod.thirdpartyclient", "com.amazon.avod"),
        focus="Widevine/DRM, protected playback, hardware decode, audio/display",
    ),
    PracticalApp(
        label="Firefox",
        candidates=("org.mozilla.firefox", "org.mozilla.fenix", "org.mozilla.firefox_beta"),
        focus="browser/network/download/media/storage behavior",
    ),
    PracticalApp(
        label="AdGuard",
        candidates=("com.adguard.android", "com.adguard.vpn"),
        focus="VPN/DNS/filtering/background persistence",
    ),
    PracticalApp(
        label="Amazon Kindle",
        candidates=("com.amazon.kindle",),
        focus="storage/sync/download/DRM/rendering/display",
    ),
]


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


def package_installed(serial: str, package_name: str) -> tuple[bool, str]:
    proc = adb_shell(serial, f"pm path {package_name} 2>&1", timeout=20)
    return "package:" in proc.stdout, proc.stdout


def package_focus(serial: str, package_name: str) -> str:
    command = (
        f"echo '===pm path {package_name}==='; "
        f"pm path {package_name} 2>&1 || true; "
        f"echo '===dumpsys package {package_name} focus==='; "
        f"dumpsys package {package_name} 2>&1 | "
        "grep -Ei 'Package \\[|versionName|versionCode|installerPackageName|"
        "firstInstallTime|lastUpdateTime|pkgFlags|privateFlags|User 0|enabled=|"
        "stopped=|suspended=|hidden=|instant=|granted=true' | head -260 || true; "
        f"echo '===appops {package_name}==='; "
        f"cmd appops get {package_name} 2>&1 | head -160 || true"
    )
    return adb_shell(serial, command, timeout=35).stdout


def capture_host(serial: str, out_dir: Path) -> None:
    write(out_dir / "host_date.txt", run(["date", "-Is"], timeout=5).stdout)
    write(out_dir / "host_adb_target_state.txt", adb(serial, ["get-state"], timeout=10).stdout)


def capture_device_state(serial: str, out_dir: Path) -> None:
    state = adb(serial, ["get-state"], timeout=10)
    write(out_dir / "adb_state.txt", state.stdout)
    if state.stdout.strip() != "device":
        raise RuntimeError(f"{serial} is not adb device: {state.stdout.strip()!r}")

    command = (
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
        "echo ro_boot_verifiedbootstate=$(getprop ro.boot.verifiedbootstate); "
        "echo selinux=$(getenforce); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo ro_build_tags=$(getprop ro.build.tags); "
        "echo ro_build_type=$(getprop ro.build.type); "
        "echo ro_debuggable=$(getprop ro.debuggable); "
        "echo adb_root=$(getprop service.adb.root); "
        "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
        "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); "
        "echo wifi_on=$(settings get global wifi_on); "
        "echo bluetooth_on=$(settings get global bluetooth_on)"
    )
    write(
        out_dir / "device_state.txt",
        redact(adb_shell(serial, command, timeout=20).stdout),
    )
    write(
        out_dir / "third_party_packages.txt",
        redact(adb_shell(serial, "pm list packages -3 -i -U | sort", timeout=40).stdout),
    )


def resolve_apps(serial: str, out_dir: Path) -> tuple[list[str], list[str]]:
    selected_packages: list[str] = []
    summary_lines: list[str] = [
        f"artifact={out_dir}",
        "## practical app package resolution",
        "",
        "Package candidates are not authoritative until confirmed by this runtime artifact.",
        "",
    ]

    for app in PRACTICAL_APPS:
        summary_lines.append(f"### {app.label}")
        summary_lines.append(f"- focus: {app.focus}")
        installed: list[str] = []
        for candidate in app.candidates:
            is_installed, pm_path = package_installed(serial, candidate)
            status = "installed" if is_installed else "not-found"
            summary_lines.append(f"- `{candidate}`: {status}")
            write(out_dir / f"{candidate}_pm_path.txt", redact(pm_path))
            if is_installed:
                installed.append(candidate)
                write(
                    out_dir / f"{candidate}_package_focus.txt",
                    redact(package_focus(serial, candidate)),
                )

        if installed:
            selected = installed[0]
            selected_packages.append(selected)
            summary_lines.append(f"- selected_package: `{selected}`")
            if len(installed) > 1:
                summary_lines.append(f"- review: multiple installed candidates: `{', '.join(installed)}`")
        else:
            summary_lines.append("- selected_package: `(missing)`")
            summary_lines.append("- review: app not found under known package candidates")
        summary_lines.append("")

    return selected_packages, summary_lines


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    args = parser.parse_args()

    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    try:
        capture_host(args.serial, out_dir)
        capture_device_state(args.serial, out_dir)
        selected_packages, summary_lines = resolve_apps(args.serial, out_dir)

        packages_text = " ".join(selected_packages)
        write(out_dir / "representative_packages.txt", packages_text)
        write(out_dir / "command_plan_args.txt", f"--representative-packages \"{packages_text}\"")
        summary_lines.extend([
            "## command-plan input",
            "",
            f"- representative_packages: `{packages_text or '(none)'}`",
            f"- command_plan_args: `--representative-packages \"{packages_text}\"`",
            "",
            "## boundary",
            "",
            "This resolver does not launch apps and does not prove app compatibility.",
            "Use the resolved package set as input to M8.176 representative-app validation lanes.",
        ])
        write(out_dir / "summary.txt", "\n".join(summary_lines))
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        write(out_dir / "error.txt", f"{exc}\n")
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(out_dir)
    print((out_dir / "summary.txt").read_text(encoding="utf-8", errors="replace"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
