#!/usr/bin/env python3
"""Run a bounded TB321FU USB accessory watch over temporary IPv4 root ADB."""

from __future__ import annotations

import argparse
import hashlib
import re
import socket
import subprocess
import sys
import time
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
DEFAULT_PORT = 37099
DEFAULT_EXPECTED_IP = "192.168.200.205"


class StepError(RuntimeError):
    pass


def run(cmd: list[str], *, timeout: int = 30, check: bool = False) -> subprocess.CompletedProcess[str]:
    proc = subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        timeout=timeout,
        check=False,
    )
    if check and proc.returncode != 0:
        raise StepError(f"command failed ({proc.returncode}): {' '.join(cmd)}\n{proc.stdout}")
    return proc


def adb(target: str, args: list[str], *, timeout: int = 30, check: bool = False) -> subprocess.CompletedProcess[str]:
    return run(["adb", "-s", target, *args], timeout=timeout, check=check)


def shell(target: str, command: str, *, timeout: int = 30, check: bool = False) -> str:
    return adb(target, ["shell", command], timeout=timeout, check=check).stdout.strip()


def write(path: Path, content: str) -> None:
    path.write_text(content if content.endswith("\n") else content + "\n", encoding="utf-8")


def tcp_probe(host: str, port: int, timeout: float = 1.5) -> str:
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return "open"
    except ConnectionRefusedError:
        return "closed-refused"
    except TimeoutError:
        return "closed-timeout"
    except OSError as exc:
        return f"closed-error:{exc.__class__.__name__}:{exc}"


def wait_for_usb_device(serial: str, timeout_sec: int = 30) -> str:
    deadline = time.monotonic() + timeout_sec
    last = ""
    while time.monotonic() < deadline:
        last = adb(serial, ["get-state"], timeout=10).stdout.strip()
        if last == "device":
            return last
        time.sleep(1)
    raise StepError(f"timed out waiting for USB adb {serial}: last_state={last!r}")


def wait_for_tcp(serial: str, host: str, port: int, timeout_sec: int) -> str:
    deadline = time.monotonic() + timeout_sec
    target = f"{host}:{port}"
    last = ""
    while time.monotonic() < deadline:
        last = run(["adb", "connect", target], timeout=10).stdout.strip()
        if "connected to" in last or "already connected" in last:
            state = adb(target, ["get-state"], timeout=10).stdout.strip()
            if state == "device":
                ro_serial = shell(target, "getprop ro.boot.serialno", timeout=10)
                if ro_serial == serial:
                    return target
                raise StepError(f"{target} serial={ro_serial!r}, expected {serial!r}")
        time.sleep(1)
    raise StepError(f"timed out waiting for {target}: last_connect={last!r}")


def parse_wifi_ip(status: str) -> str:
    match = re.search(r"IP: /([0-9]+(?:\.[0-9]+){3})", status)
    return match.group(1) if match else ""


def require_flags(args: argparse.Namespace) -> None:
    missing = []
    for attr, flag in [
        ("allow_raw_tcp", "--allow-raw-tcp"),
        ("allow_root", "--allow-root"),
        ("allow_disable_ipv6", "--allow-disable-ipv6"),
        ("ack_insecure_ro_adb_secure0", "--ack-insecure-ro-adb-secure0"),
        ("human_ready", "--human-ready"),
    ]:
        if not getattr(args, attr):
            missing.append(flag)
    if missing:
        raise StepError("open-watch-close requires " + ", ".join(missing))


def collect_usb_preflight(serial: str, out_dir: Path) -> dict[str, str]:
    wait_for_usb_device(serial, timeout_sec=20)
    state = shell(
        serial,
        "echo id=$(id); "
        "echo serial=$(getprop ro.boot.serialno); "
        "echo slot=$(getprop ro.boot.slot_suffix); "
        "echo boot=$(getprop sys.boot_completed); "
        "echo ss=$(getprop sys.system_server.start_count); "
        "echo root=$(getprop service.adb.root); "
        "echo tcp=$(getprop service.adb.tcp.port); "
        "echo tls=$(getprop service.adb.tls.port); "
        "echo ro_adb_secure=$(getprop ro.adb.secure); "
        "echo wifi_on=$(settings get global wifi_on)",
        timeout=20,
        check=True,
    )
    wifi_status = shell(serial, "cmd wifi status", timeout=20, check=True)
    ip4 = parse_wifi_ip(wifi_status)
    write(out_dir / "usb_preflight_state.txt", state)
    write(out_dir / "usb_preflight_wifi_status.txt", wifi_status)
    return {"ip4": ip4, "state": state, "wifi_status": wifi_status}


def disable_ipv6(serial: str) -> str:
    command = (
        "set -x; "
        "for node in all default wlan0; do "
        "  echo 1 > /proc/sys/net/ipv6/conf/$node/disable_ipv6; "
        "  echo $node=$(cat /proc/sys/net/ipv6/conf/$node/disable_ipv6); "
        "done; "
        "ip -6 addr flush dev wlan0 2>&1 || true; "
        "ip -6 route flush dev wlan0 2>&1 || true; "
        "sleep 1; "
        "echo '===ip4==='; ip -4 addr show wlan0 2>&1; "
        "echo '===ip6==='; ip -6 addr show wlan0 2>&1; "
        "echo '===route6==='; ip -6 route show 2>&1"
    )
    return shell(serial, command, timeout=20, check=True)


def sample_command() -> str:
    return r"""
echo device_date=$(date -Iseconds)
echo id=$(id)
echo boot=$(getprop sys.boot_completed) ss=$(getprop sys.system_server.start_count)
echo usb_state=$(getprop sys.usb.state) usb_config=$(getprop sys.usb.config) usb_controller=$(getprop sys.usb.controller)
echo service_adb_root=$(getprop service.adb.root) service_adb_tcp_port=$(getprop service.adb.tcp.port) service_adb_tls_port=$(getprop service.adb.tls.port)
echo "---dumpsys_usb_focus---"
dumpsys usb 2>&1 | grep -E 'current_functions_applied|connected=|configured=|host_connected=|source_power=|sink_power=|audio_accessory_connected=|num_connects=|id=port|current_mode=|power_role=|data_role=|usb_hal_version' || true
echo "---typec---"
if [ -d /sys/class/typec ]; then
  for p in /sys/class/typec/port*; do
    [ -e "$p" ] || continue
    echo "TYPEC $p"
    for a in data_role power_role port_type mode supported_modes preferred_role usb_typec_revision; do
      [ -e "$p/$a" ] && echo "$a=$(cat "$p/$a" 2>&1)"
    done
    for q in "$p"/*partner* "$p"/*cable*; do
      [ -e "$q" ] || continue
      echo "TYPEC_CHILD $q"
      for a in accessory_mode supports_usb_power_delivery usb_power_delivery_revision; do
        [ -e "$q/$a" ] && echo "$a=$(cat "$q/$a" 2>&1)"
      done
    done
  done
else
  echo "/sys/class/typec missing"
fi
echo "---usb_devices---"
ls -la /sys/bus/usb/devices 2>&1
for d in /sys/bus/usb/devices/*; do
  [ -e "$d" ] || continue
  echo "USBDEV $d"
  for a in busnum devnum idVendor idProduct manufacturer product serial bDeviceClass bDeviceSubClass bDeviceProtocol authorized speed; do
    [ -e "$d/$a" ] && echo "$a=$(cat "$d/$a" 2>&1)"
  done
done
echo "---dev_usb_hidraw---"
ls -la /dev/bus/usb 2>&1
ls -la /dev/hidraw* 2>&1
echo "---input_focus---"
cat /proc/bus/input/devices 2>&1 | grep -i -E 'usb|hid|mouse|keyboard|Vendor|Product|Name=' || true
echo "---storage---"
sm list-disks 2>&1 || true
sm list-volumes all 2>&1 || true
ls -la /sys/block/sd* 2>&1 || true
for b in /sys/block/sd*; do
  [ -e "$b" ] || continue
  echo "BLOCK $b removable=$(cat "$b/removable" 2>&1) size=$(cat "$b/size" 2>&1)"
done
"""


def run_watch(target: str, out_dir: Path, seconds: int, interval: float) -> str:
    samples = max(1, int(seconds / interval))
    chunks: list[str] = []
    for index in range(1, samples + 1):
        chunks.append(f"=== sample {index:03d} host={run(['date', '-Is'], timeout=5).stdout.strip()} ===")
        try:
            chunks.append(shell(target, sample_command(), timeout=20, check=False))
        except (OSError, subprocess.TimeoutExpired) as exc:
            chunks.append(f"SAMPLE_ERROR {exc.__class__.__name__}: {exc}")
        time.sleep(interval)
    text = "\n".join(chunks).rstrip() + "\n"
    write(out_dir / "watch_samples.txt", text)
    return text


def summarize_watch(text: str, out_dir: Path, target: str, port: int) -> str:
    rows = [
        f"artifact={out_dir}",
        f"tcp_target={target}",
        f"samples={text.count('=== sample ')}",
        f"host_connected_true={len(re.findall(r'host_connected=true', text))}",
        f"source_power_true={len(re.findall(r'source_power=true', text))}",
        f"sink_power_true={len(re.findall(r'sink_power=true', text))}",
        f"current_mode_dfp={len(re.findall(r'current_mode=dfp', text))}",
        f"current_mode_ufp={len(re.findall(r'current_mode=ufp', text))}",
        f"num_connects_nonzero={len(re.findall(r'num_connects=[1-9]', text))}",
        f"root_hub_vidpid={len(re.findall(r'idVendor=1d6b', text))}",
        f"downstream_vidpid={len(re.findall(r'idVendor=(?!1d6b)[0-9a-fA-F]{{4}}', text))}",
        f"hidraw_present={0 if 'No such file or directory' in text and '/dev/hidraw' in text else len(re.findall(r'/dev/hidraw[0-9]+', text))}",
        f"usb_input_focus={len(re.findall(r'(?i)usb|hid|mouse|keyboard', text))}",
        f"storage_disk_lines={len(re.findall(r'(?m)^disk:', text))}",
        f"removable_block_true={len(re.findall(r'removable=1', text))}",
        f"sample_error={len(re.findall(r'SAMPLE_ERROR', text))}",
        f"tcp_probe_before_cleanup={tcp_probe(target.split(':', 1)[0], port)}",
    ]
    focus_patterns = [
        "current_mode=dfp",
        "current_mode=ufp",
        "host_connected=true",
        "source_power=true",
        "idVendor=",
        "/dev/hidraw",
        "disk:",
        "removable=1",
        "SAMPLE_ERROR",
    ]
    rows.append("")
    rows.append("## focus_tail")
    focus = []
    for line in text.splitlines():
        if any(pattern in line for pattern in focus_patterns):
            focus.append(line)
    rows.extend(focus[-160:])
    return "\n".join(rows).rstrip() + "\n"


def capture_logs(target: str, out_dir: Path) -> None:
    logcat = shell(target, "logcat -d -v threadtime 2>&1 | tail -3000", timeout=80, check=False)
    focus = []
    pattern = re.compile(r"usb|type.?c|ucsi|hid|mouse|keyboard|accessory|dwc3|xhci|storage|uas|scsi|vold", re.I)
    for line in logcat.splitlines():
        if pattern.search(line):
            focus.append(line)
    write(out_dir / "logcat_tail.txt", logcat)
    write(out_dir / "logcat_usb_focus_tail.txt", "\n".join(focus[-1200:]))
    dmesg = shell(
        target,
        "dmesg -T 2>&1 | grep -i -E 'usb|type.?c|ucsi|hid|mouse|keyboard|dwc3|xhci|storage|uas|scsi|vold' | tail -1200",
        timeout=60,
        check=False,
    )
    write(out_dir / "dmesg_usb_focus_tail.txt", dmesg)


def file_manifest(path: Path) -> str:
    rows = ["sha256 size path"]
    for item in sorted(path.iterdir()):
        if not item.is_file() or item.name == "file_manifest.txt":
            continue
        rows.append(f"{hashlib.sha256(item.read_bytes()).hexdigest()} {item.stat().st_size} {item.name}")
    return "\n".join(rows) + "\n"


def cleanup_tcp_lane(serial: str, target: str, port: int, out_dir: Path) -> None:
    host = target.split(":", 1)[0]
    lines: list[str] = []
    lines.append(f"start={run(['date', '-Is'], timeout=5).stdout.strip()}")
    lines.append("===pre_cleanup_state===")
    lines.append(shell(target, "echo id=$(id); echo root=$(getprop service.adb.root); echo tcp=$(getprop service.adb.tcp.port); echo tls=$(getprop service.adb.tls.port)", timeout=20, check=False))
    lines.append("===adb unroot via tcp===")
    lines.append(adb(target, ["unroot"], timeout=20, check=False).stdout.strip())
    time.sleep(4)
    try:
        wait_for_tcp(serial, host, port, timeout_sec=20)
        lines.append("===post_unroot_tcp_state===")
        lines.append(shell(target, "echo id=$(id); echo root=$(getprop service.adb.root); echo tcp=$(getprop service.adb.tcp.port)", timeout=20, check=False))
        lines.append("===adb usb via tcp===")
        lines.append(adb(target, ["usb"], timeout=20, check=False).stdout.strip())
    except BaseException as exc:
        lines.append("===post_unroot_tcp_error===")
        lines.append(f"{exc.__class__.__name__}: {exc}")
    time.sleep(4)
    lines.append("===tcp_probe_final===")
    lines.append(f"{target} {tcp_probe(host, port)}")
    lines.append(f"{host}:5555 {tcp_probe(host, 5555)}")
    lines.append("===adb disconnect===")
    lines.append(run(["adb", "disconnect", target], timeout=10).stdout.strip())
    try:
        wait_for_usb_device(serial, timeout_sec=8)
        lines.append("===final_usb_state===")
        lines.append(shell(serial, "echo id=$(id); echo root=$(getprop service.adb.root); echo tcp=$(getprop service.adb.tcp.port); echo usb=$(getprop sys.usb.state)", timeout=20, check=False))
    except BaseException as exc:
        lines.append("===final_usb_state_unavailable===")
        lines.append(f"{exc.__class__.__name__}: {exc}")
    write(out_dir / "cleanup.txt", "\n".join(lines).rstrip() + "\n")


def append_cleanup_to_summary(out_dir: Path) -> None:
    summary_path = out_dir / "summary.txt"
    cleanup_path = out_dir / "cleanup.txt"
    if not summary_path.exists() or not cleanup_path.exists():
        return
    summary = summary_path.read_text(encoding="utf-8", errors="replace").rstrip()
    cleanup = cleanup_path.read_text(encoding="utf-8", errors="replace").rstrip()
    write(summary_path, f"{summary}\n\n## cleanup\n{cleanup}\n")


def run_open_watch_close(args: argparse.Namespace) -> int:
    require_flags(args)
    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    write(out_dir / "host_start.txt", run(["date", "-Is"], timeout=5).stdout)
    write(out_dir / "host_adb_devices_start.txt", run(["adb", "devices", "-l"], timeout=10).stdout)

    preflight = collect_usb_preflight(args.serial, out_dir)
    ip4 = preflight["ip4"]
    if not ip4:
        raise StepError("no Wi-Fi IPv4 address parsed")
    if args.expected_ip and ip4 != args.expected_ip:
        raise StepError(f"current Wi-Fi IP {ip4} does not match --expected-ip {args.expected_ip}")

    open_lines: list[str] = []
    target = f"{ip4}:{args.port}"
    try:
        open_lines.append("===adb root===")
        open_lines.append(adb(args.serial, ["root"], timeout=20, check=True).stdout.strip())
        wait_for_usb_device(args.serial, timeout_sec=30)
        open_lines.append("===root_state===")
        root_state = shell(args.serial, "echo id=$(id); echo root=$(getprop service.adb.root); echo tcp=$(getprop service.adb.tcp.port)", timeout=20, check=True)
        open_lines.append(root_state)
        if "uid=0(root)" not in root_state:
            raise StepError("adb root did not produce uid=0(root)")
        open_lines.append("===disable_ipv6===")
        open_lines.append(disable_ipv6(args.serial))
        open_lines.append("===adb tcpip===")
        open_lines.append(adb(args.serial, ["tcpip", str(args.port)], timeout=20, check=True).stdout.strip())
        target = wait_for_tcp(args.serial, ip4, args.port, timeout_sec=args.connect_timeout)
        open_lines.append("===tcp_target===")
        open_lines.append(target)
        open_lines.append("===tcp_verify===")
        open_lines.append(shell(target, "echo id=$(id); echo serial=$(getprop ro.boot.serialno); echo boot=$(getprop sys.boot_completed); echo ss=$(getprop sys.system_server.start_count); ip -6 addr show wlan0 2>&1", timeout=20, check=True))
        write(out_dir / "open_wifi_root_lane.txt", "\n".join(open_lines).rstrip() + "\n")

        if args.pre_watch_delay:
            write(out_dir / "pre_watch_delay.txt", f"seconds={args.pre_watch_delay}\n")
            time.sleep(args.pre_watch_delay)
        watch_text = run_watch(target, out_dir, args.watch_seconds, args.interval)
        capture_logs(target, out_dir)
        write(out_dir / "summary.txt", summarize_watch(watch_text, out_dir, target, args.port))
    finally:
        if args.close_at_end:
            try:
                cleanup_tcp_lane(args.serial, target, args.port, out_dir)
                append_cleanup_to_summary(out_dir)
            finally:
                write(out_dir / "file_manifest.txt", file_manifest(out_dir))
        else:
            write(out_dir / "file_manifest.txt", file_manifest(out_dir))

    print(out_dir)
    print((out_dir / "summary.txt").read_text(encoding="utf-8", errors="replace"))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    parser.add_argument("--expected-ip", default=DEFAULT_EXPECTED_IP)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument("--watch-seconds", type=int, default=180)
    parser.add_argument("--interval", type=float, default=1.0)
    parser.add_argument("--connect-timeout", type=int, default=30)
    parser.add_argument("--pre-watch-delay", type=int, default=0)
    parser.add_argument("--allow-raw-tcp", action="store_true")
    parser.add_argument("--allow-root", action="store_true")
    parser.add_argument("--allow-disable-ipv6", action="store_true")
    parser.add_argument("--ack-insecure-ro-adb-secure0", action="store_true")
    parser.add_argument("--human-ready", action="store_true")
    parser.add_argument("--no-close-at-end", dest="close_at_end", action="store_false")
    parser.set_defaults(close_at_end=True)
    subparsers = parser.add_subparsers(dest="command")
    subparsers.add_parser("open-watch-close", help="open root Wi-Fi ADB, watch accessory state, then close")
    args = parser.parse_args()
    if args.command is None:
        args.command = "open-watch-close"

    try:
        if args.command == "open-watch-close":
            return run_open_watch_close(args)
    except (OSError, StepError, subprocess.TimeoutExpired) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(f"ERROR: unknown command {args.command}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
