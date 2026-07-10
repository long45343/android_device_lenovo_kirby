#!/usr/bin/env python3
"""Collect read-only TB321FU USB/Type-C/HID accessory state."""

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
        ("dumpsys_usb.txt", "dumpsys usb", 30),
        (
            "usb_features.txt",
            "echo has_usb_host=$(pm has-feature android.hardware.usb.host); "
            "echo has_usb_accessory=$(pm has-feature android.hardware.usb.accessory); "
            "echo has_future_usb_accessory=$(pm has-feature com.android.future.usb.accessory); "
            "echo all_usb_features; pm list features | grep -i usb || true",
            20,
        ),
        ("usb_properties.txt", "getprop | grep -Ei 'usb|typec|adb|sys.usb|persist.sys.usb' | sort", 20),
        ("cmd_usb.txt", "cmd usb 2>&1 || true", 10),
        ("sys_class_typec.txt", typec_script(), 30),
        ("sys_bus_usb_devices.txt", bus_usb_script(), 30),
        ("sys_class_udc_configfs.txt", udc_configfs_script(), 30),
        ("dev_usb_hidraw.txt", "ls -la /dev/bus/usb 2>&1; echo ---; ls -la /dev/hidraw* 2>&1", 10),
        ("lsusb.txt", "lsusb 2>&1 || true", 10),
        ("proc_bus_input_devices.txt", "cat /proc/bus/input/devices 2>&1 || true", 10),
        ("dumpsys_input.txt", "dumpsys input", 30),
        ("dumpsys_input_focus.txt", "dumpsys input | grep -i -E 'usb|hid|mouse|keyboard|touchpad|TB321FU|SW_LID|Hall|Input Device|Vendor|Product' || true", 30),
        ("dumpsys_bluetooth_manager_head.txt", "dumpsys bluetooth_manager | sed -n '1,80p'", 20),
        ("cmd_wifi_status.txt", "cmd wifi status | sed -n '1,16p'", 20),
    ]
    for filename, command, timeout in commands:
        proc = adb_shell(serial, command, timeout=timeout)
        write(out_dir / filename, proc.stdout)

    logcat = adb_shell(serial, "logcat -d -v threadtime", timeout=60).stdout
    write(out_dir / "logcat_full_tail.txt", "\n".join(logcat.splitlines()[-2000:]))
    focus = []
    pattern = re.compile(r"usb|type.?c|ucsi|hid|mouse|keyboard|accessory|mtp|dwc3|xhci|android_usb", re.I)
    for line in logcat.splitlines():
        if pattern.search(line):
            focus.append(line)
    write(out_dir / "logcat_usb_focus.txt", "\n".join(focus[-2000:]))


def typec_script() -> str:
    return r"""
if [ -d /sys/class/typec ]; then
  find /sys/class/typec -maxdepth 2 -print 2>&1
  for p in /sys/class/typec/*; do
    [ -e "$p" ] || continue
    echo "===$p==="
    ls -la "$p" 2>&1
    for a in data_role power_role port_type mode supported_modes preferred_role usb_typec_revision; do
      [ -e "$p/$a" ] && echo "$a=$(cat "$p/$a" 2>&1)"
    done
    for q in "$p"/*; do
      case "$q" in
        *partner*|*cable*)
          [ -e "$q" ] || continue
          echo "---$q---"
          ls -la "$q" 2>&1
          for a in accessory_mode identity product_type usb_power_delivery_revision; do
            [ -e "$q/$a" ] && echo "$a=$(cat "$q/$a" 2>&1)"
          done
          ;;
      esac
    done
  done
else
  echo "/sys/class/typec missing"
fi
"""


def bus_usb_script() -> str:
    return r"""
echo "/sys/bus/usb/devices"
ls -la /sys/bus/usb/devices 2>&1
for d in /sys/bus/usb/devices/*; do
  [ -e "$d" ] || continue
  echo "===$d==="
  ls -la "$d" 2>&1
  for a in busnum devnum idVendor idProduct manufacturer product serial bDeviceClass bDeviceSubClass bDeviceProtocol authorized speed; do
    [ -e "$d/$a" ] && echo "$a=$(cat "$d/$a" 2>&1)"
  done
done
"""


def udc_configfs_script() -> str:
    return r"""
echo "/sys/class/udc"
ls -la /sys/class/udc 2>&1
for u in /sys/class/udc/*; do
  [ -e "$u" ] || continue
  echo "===$u==="
  ls -la "$u" 2>&1
  for a in state function current_speed maximum_speed; do
    [ -e "$u/$a" ] && echo "$a=$(cat "$u/$a" 2>&1)"
  done
done
echo "/config/usb_gadget"
find /config/usb_gadget -maxdepth 3 -print 2>&1 | head -300
"""


def summarize(out_dir: Path) -> str:
    lines: list[str] = []
    lines.append(f"artifact={out_dir}")
    for filename in [
        "device_state.txt",
        "usb_features.txt",
        "dumpsys_usb.txt",
        "sys_class_typec.txt",
        "sys_bus_usb_devices.txt",
        "dev_usb_hidraw.txt",
        "lsusb.txt",
        "proc_bus_input_devices.txt",
    ]:
        text = (out_dir / filename).read_text(encoding="utf-8", errors="replace")
        lines.append(f"## {filename}")
        if filename == "dumpsys_usb.txt":
            for pattern in [
                "current_functions_applied",
                "connected=",
                "configured=",
                "host_connected=",
                "source_power=",
                "sink_power=",
                "num_connects=",
                "id=port",
                "current_mode=",
                "power_role=",
                "data_role=",
                "usb_hal_version=",
            ]:
                matches = [line.rstrip() for line in text.splitlines() if pattern in line]
                lines.extend(matches[:40])
        else:
            lines.extend(text.splitlines()[:80])
        lines.append("")
    focus = (out_dir / "logcat_usb_focus.txt").read_text(encoding="utf-8", errors="replace")
    lines.append("## logcat_usb_focus_tail")
    lines.extend(focus.splitlines()[-80:])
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
