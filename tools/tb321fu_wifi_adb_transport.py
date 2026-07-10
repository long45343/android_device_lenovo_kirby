#!/usr/bin/env python3
"""TB321FU Wi-Fi ADB transport preflight and bounded raw-TCP proof helper."""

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


class StepError(RuntimeError):
    pass


def run(cmd: list[str], *, timeout: int = 20, check: bool = False) -> subprocess.CompletedProcess[str]:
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


def adb(serial: str, args: list[str], *, timeout: int = 20, check: bool = False) -> subprocess.CompletedProcess[str]:
    return run(["adb", "-s", serial, *args], timeout=timeout, check=check)


def shell(serial: str, command: str, *, timeout: int = 20, check: bool = False) -> str:
    return adb(serial, ["shell", command], timeout=timeout, check=check).stdout.strip()


def emit(lines: list[str], title: str, body: str | list[str]) -> None:
    lines.append(f"## {title}")
    if isinstance(body, list):
        lines.extend(body)
    else:
        lines.append(body.rstrip())
    lines.append("")


def parse_wifi_status(status: str) -> dict[str, str]:
    info: dict[str, str] = {}
    ssid = re.search(r'Wifi is connected to "([^"]+)"', status)
    mac = re.search(r"MAC: ([0-9a-fA-F:]{17})", status)
    ip = re.search(r"IP: /([0-9]+(?:\.[0-9]+){3})", status)
    bssid = re.search(r"BSSID: ([0-9a-fA-F:]{17})", status)
    if ssid:
        info["ssid"] = ssid.group(1)
    if mac:
        info["mac"] = mac.group(1).lower()
    if ip:
        info["ip"] = ip.group(1)
    if bssid:
        info["bssid"] = bssid.group(1).lower()
    return info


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


def require_usb_device(serial: str) -> None:
    state = adb(serial, ["get-state"], timeout=10).stdout.strip()
    if state != "device":
        raise StepError(f"{serial} is not available as USB adb device: {state!r}")


def wait_for_usb_device(serial: str, timeout_sec: int = 30) -> str:
    deadline = time.monotonic() + timeout_sec
    last = ""
    while time.monotonic() < deadline:
        proc = adb(serial, ["get-state"], timeout=10)
        last = proc.stdout.strip()
        if last == "device":
            return last
        time.sleep(1)
    raise StepError(f"timed out waiting for USB adb device {serial}: last_state={last!r}")


def collect_preflight(serial: str, port: int) -> tuple[list[str], dict[str, str]]:
    require_usb_device(serial)
    data: dict[str, str] = {}
    lines: list[str] = []

    emit(lines, "Host", run(["date", "-Is"], timeout=5).stdout)
    emit(lines, "ADB devices", run(["adb", "devices", "-l"], timeout=10).stdout)

    props_cmd = (
        "echo id=$(id); "
        "echo ro_boot_serialno=$(getprop ro.boot.serialno); "
        "echo ro_product_model=$(getprop ro.product.model); "
        "echo ro_product_device=$(getprop ro.product.device); "
        "echo slot=$(getprop ro.boot.slot_suffix); "
        "echo boot_completed=$(getprop sys.boot_completed); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo adb_root=$(getprop service.adb.root); "
        "echo ro_adb_secure=$(getprop ro.adb.secure); "
        "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
        "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); "
        "echo persist_sys_adb_tcp_port=$(getprop persist.sys.adb.tcp.port); "
        "echo service_adb_tls_port=$(getprop service.adb.tls.port); "
        "echo adb_wifi_enabled=$(settings get global adb_wifi_enabled 2>/dev/null); "
        "echo wifi_on=$(settings get global wifi_on); "
        "echo bluetooth_on=$(settings get global bluetooth_on)"
    )
    props = shell(serial, props_cmd, timeout=20, check=True)
    for line in props.splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            data[key] = value
    emit(lines, "Device state", props)

    wifi_status = shell(serial, "cmd wifi status", timeout=20, check=True)
    wifi_info = parse_wifi_status(wifi_status)
    data.update({f"wifi_{key}": value for key, value in wifi_info.items()})
    emit(lines, "Wi-Fi status", wifi_status)

    ip_focus = shell(
        serial,
        "echo '===ip addr wlan0==='; ip addr show wlan0 2>&1; "
        "echo '===ip route==='; ip route 2>&1; "
        "echo '===wifi props==='; getprop 2>&1 | grep -Ei 'wifi|wlan|dhcp|dns' | sort || true",
        timeout=20,
        check=False,
    )
    emit(lines, "Device IP focus", ip_focus)

    connectivity_focus = shell(
        serial,
        "dumpsys connectivity 2>&1 | "
        "grep -Ei 'NetworkAgentInfo\\{network\\{100\\}|VALIDATED|LinkProperties|InterfaceName: wlan0|"
        "LinkAddresses|Routes:|DnsAddresses|ServerAddress|PrivateDns|DefaultNetwork' | head -80 || true",
        timeout=20,
        check=False,
    )
    emit(lines, "Connectivity focus", connectivity_focus)

    wifi_config_focus = shell(
        serial,
        "dumpsys wifi 2>&1 | "
        "grep -Ei 'Current wifi mode|curState=|mClientInterfaceName|mWifiInfo|IP assignment|"
        "Proxy settings|DhcpResultsParcelable|CMD_IPV4_PROVISIONING_SUCCESS|"
        "CMD_IP_CONFIGURATION_SUCCESSFUL|CMD_STA_START_FAILURE|setup failure' | head -80 || true",
        timeout=25,
        check=False,
    )
    emit(lines, "Wi-Fi config focus", wifi_config_focus)

    adb_wifi = shell(
        serial,
        "cmd adb is-wifi-supported; cmd adb is-wifi-qr-supported",
        timeout=10,
        check=False,
    )
    emit(lines, "Wireless Debugging support", adb_wifi)

    adb_manager = shell(serial, "dumpsys adb 2>&1 | head -120", timeout=20, check=False)
    emit(lines, "ADB manager", adb_manager)

    ip_addr = wifi_info.get("ip", "")
    if ip_addr:
        emit(lines, "Host route", run(["ip", "route", "get", ip_addr], timeout=10).stdout)
        emit(lines, "Host neighbor", run(["ip", "neighbor", "show", ip_addr], timeout=10).stdout)
        emit(lines, "Host ping", run(["ping", "-c", "2", "-W", "2", ip_addr], timeout=10).stdout)
        emit(lines, "Host TCP probes", [f"{ip_addr}:{port} {tcp_probe(ip_addr, port)}", f"{ip_addr}:5555 {tcp_probe(ip_addr, 5555)}"])
    else:
        emit(lines, "Host route", "skipped: no Wi-Fi IPv4 address parsed")

    verdict: list[str] = []
    verdict.append(f"serial={serial}")
    verdict.append(f"default_raw_tcp_port={port}")
    verdict.append(f"wifi_ip={wifi_info.get('ip', 'unknown')}")
    verdict.append(f"wifi_mac={wifi_info.get('mac', 'unknown')}")
    verdict.append(f"ro_adb_secure={data.get('ro_adb_secure', 'unknown')}")
    verdict.append(f"adb_tcp_service={data.get('service_adb_tcp_port', '')}")
    verdict.append(f"adb_tcp_persist={data.get('persist_adb_tcp_port', '')}")
    verdict.append(f"adb_tls_service={data.get('service_adb_tls_port', '')}")
    verdict.append("address_pinning_preference=router/DHCP reservation")
    if wifi_info.get("ip") and wifi_info.get("mac"):
        verdict.append(f"dhcp_reservation_candidate={wifi_info['mac']}->{wifi_info['ip']}")
    verdict.append("raw_tcp_default=disabled")
    verdict.append("persistent_raw_tcp_default=forbidden")
    if data.get("ro_adb_secure") == "0":
        verdict.append("raw_tcp_requires_explicit_ack=ro.adb.secure=0")
    emit(lines, "Verdict", verdict)
    return lines, data


def section(lines: list[str], title: str) -> list[str]:
    marker = f"## {title}"
    try:
        start = lines.index(marker) + 1
    except ValueError:
        return []
    out: list[str] = []
    for line in lines[start:]:
        if line.startswith("## "):
            break
        out.append(line)
    return out


def summary(lines: list[str]) -> str:
    out: list[str] = ["# TB321FU Wi-Fi ADB transport preflight summary", ""]
    for title, limit in [
        ("Verdict", 40),
        ("Device state", 40),
        ("Wi-Fi status", 42),
        ("Device IP focus", 80),
        ("Connectivity focus", 30),
        ("Wi-Fi config focus", 30),
        ("Host route", 20),
        ("Host neighbor", 20),
        ("Host ping", 30),
        ("Host TCP probes", 10),
        ("Wireless Debugging support", 20),
        ("ADB manager", 40),
        ("IPv4 root proof start", 10),
        ("Root USB state", 20),
        ("Disable IPv6 for wlan0 lane", 60),
        ("TCP target", 10),
        ("Wi-Fi root verify", 60),
        ("Host IPv4 TCP probe", 10),
        ("IPv4 root proof error", 20),
        ("Cleanup", 60),
    ]:
        body = section(lines, title)
        if not body:
            continue
        out.append(f"## {title}")
        out.extend(body[:limit])
        out.append("")
    return "\n".join(out).rstrip() + "\n"


def file_manifest(path: Path) -> str:
    rows = ["sha256 size path"]
    for item in sorted(path.iterdir()):
        if not item.is_file() or item.name == "file_manifest.txt":
            continue
        rows.append(f"{hashlib.sha256(item.read_bytes()).hexdigest()} {item.stat().st_size} {item.name}")
    return "\n".join(rows) + "\n"


def write_artifact(path: Path | None, lines: list[str]) -> None:
    if path is None:
        return
    path.mkdir(parents=True, exist_ok=True)
    (path / "preflight.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    (path / "summary.txt").write_text(summary(lines), encoding="utf-8")
    (path / "file_manifest.txt").write_text(file_manifest(path), encoding="utf-8")


def wait_for_tcp(serial: str, host: str, port: int, timeout_sec: int) -> str:
    deadline = time.monotonic() + timeout_sec
    target = f"{host}:{port}"
    while time.monotonic() < deadline:
        connect = run(["adb", "connect", target], timeout=10).stdout.strip()
        if "connected to" in connect or "already connected" in connect:
            state = adb(target, ["get-state"], timeout=10).stdout.strip()
            if state == "device":
                ro_serial = shell(target, "getprop ro.boot.serialno", timeout=10)
                if ro_serial == serial:
                    return target
                raise StepError(f"{target} ro.boot.serialno={ro_serial!r}, expected {serial!r}")
        time.sleep(1)
    raise StepError(f"timed out waiting for {target}")


def run_raw_tcp_proof(args: argparse.Namespace) -> int:
    lines, data = collect_preflight(args.serial, args.port)
    ip_addr = data.get("wifi_ip", "")
    if not ip_addr:
        raise StepError("no Wi-Fi IPv4 address found")
    if args.expected_ip and ip_addr != args.expected_ip:
        raise StepError(f"current Wi-Fi IP {ip_addr} does not match --expected-ip {args.expected_ip}")
    if not args.allow_raw_tcp:
        raise StepError("raw TCP proof requires --allow-raw-tcp")
    if data.get("ro_adb_secure") == "0" and not args.ack_insecure_ro_adb_secure0:
        raise StepError("ro.adb.secure=0 requires --ack-insecure-ro-adb-secure0")

    proof_lines = list(lines)
    emit(proof_lines, "Raw TCP proof start", f"opening runtime-only adb tcpip {args.port} on {args.serial}")
    emit(proof_lines, "adb tcpip", adb(args.serial, ["tcpip", str(args.port)], timeout=20, check=True).stdout)
    tcp_target = wait_for_tcp(args.serial, ip_addr, args.port, args.connect_timeout)
    emit(proof_lines, "TCP target", tcp_target)
    emit(proof_lines, "TCP state", adb(tcp_target, ["shell", "getprop ro.boot.serialno"], timeout=10, check=True).stdout)
    emit(proof_lines, "Close via adb usb", adb(tcp_target, ["usb"], timeout=20, check=False).stdout)
    time.sleep(3)
    emit(proof_lines, "Post-close USB state", adb(args.serial, ["get-state"], timeout=20, check=False).stdout)
    emit(proof_lines, "Post-close TCP probe", f"{ip_addr}:{args.port} {tcp_probe(ip_addr, args.port)}")
    write_artifact(args.artifact_dir, proof_lines)
    print("\n".join(proof_lines))
    return 0


def disable_ipv6_for_ipv4_root_lane(serial: str) -> str:
    command = (
        "set -x; "
        "for node in all default wlan0; do "
        "  echo 1 > /proc/sys/net/ipv6/conf/$node/disable_ipv6; "
        "  echo /proc/sys/net/ipv6/conf/$node/disable_ipv6=$(cat /proc/sys/net/ipv6/conf/$node/disable_ipv6); "
        "done; "
        "ip -6 addr flush dev wlan0 2>&1 || true; "
        "ip -6 route flush dev wlan0 2>&1 || true; "
        "sleep 1; "
        "echo '===ip4==='; ip -4 addr show wlan0 2>&1; "
        "echo '===ip6==='; ip -6 addr show wlan0 2>&1; "
        "echo '===route6==='; ip -6 route show 2>&1; "
        "echo '===disable_flags==='; "
        "for node in all default wlan0; do "
        "  echo /proc/sys/net/ipv6/conf/$node/disable_ipv6=$(cat /proc/sys/net/ipv6/conf/$node/disable_ipv6); "
        "done"
    )
    return shell(serial, command, timeout=20, check=True)


def run_ipv4_root_proof(args: argparse.Namespace) -> int:
    lines, data = collect_preflight(args.serial, args.port)
    ip_addr = data.get("wifi_ip", "")
    if not ip_addr:
        raise StepError("no Wi-Fi IPv4 address found")
    if args.expected_ip and ip_addr != args.expected_ip:
        raise StepError(f"current Wi-Fi IP {ip_addr} does not match --expected-ip {args.expected_ip}")
    if not args.allow_raw_tcp:
        raise StepError("IPv4 root proof requires --allow-raw-tcp")
    if not args.allow_root:
        raise StepError("IPv4 root proof requires --allow-root")
    if not args.allow_disable_ipv6:
        raise StepError("IPv4 root proof requires --allow-disable-ipv6")
    if data.get("ro_adb_secure") == "0" and not args.ack_insecure_ro_adb_secure0:
        raise StepError("ro.adb.secure=0 requires --ack-insecure-ro-adb-secure0")

    proof_lines = list(lines)
    tcp_target = f"{ip_addr}:{args.port}"
    connected_target = ""
    error: BaseException | None = None

    try:
        emit(proof_lines, "IPv4 root proof start", f"opening temporary root adb on {tcp_target}")
        emit(proof_lines, "adb root", adb(args.serial, ["root"], timeout=20, check=True).stdout)
        wait_for_usb_device(args.serial, timeout_sec=30)
        root_state = shell(
            args.serial,
            "echo id=$(id); "
            "echo root=$(getprop service.adb.root); "
            "echo tcp=$(getprop service.adb.tcp.port); "
            "echo boot=$(getprop sys.boot_completed); "
            "echo ss=$(getprop sys.system_server.start_count)",
            timeout=20,
            check=True,
        )
        emit(proof_lines, "Root USB state", root_state)
        if "uid=0(root)" not in root_state:
            raise StepError("adb root did not produce uid=0(root)")

        emit(proof_lines, "Disable IPv6 for wlan0 lane", disable_ipv6_for_ipv4_root_lane(args.serial))
        emit(proof_lines, "adb tcpip", adb(args.serial, ["tcpip", str(args.port)], timeout=20, check=True).stdout)
        connected_target = wait_for_tcp(args.serial, ip_addr, args.port, args.connect_timeout)
        emit(proof_lines, "TCP target", connected_target)
        verify = adb(
            connected_target,
            [
                "shell",
                "echo id=$(id); "
                "echo serial=$(getprop ro.boot.serialno); "
                "echo root=$(getprop service.adb.root); "
                "echo tcp=$(getprop service.adb.tcp.port); "
                "echo tls=$(getprop service.adb.tls.port); "
                "echo boot=$(getprop sys.boot_completed); "
                "echo ss=$(getprop sys.system_server.start_count); "
                "echo '===ip4==='; ip -4 addr show wlan0 2>&1; "
                "echo '===ip6==='; ip -6 addr show wlan0 2>&1; "
                "echo '===listen==='; ss -ltnp 2>&1 | grep ':%d' || true" % args.port,
            ],
            timeout=20,
            check=True,
        ).stdout
        emit(proof_lines, "Wi-Fi root verify", verify)
        emit(proof_lines, "Host IPv4 TCP probe", f"{tcp_target} {tcp_probe(ip_addr, args.port)}")
    except BaseException as exc:
        error = exc
        emit(proof_lines, "IPv4 root proof error", f"{exc.__class__.__name__}: {exc}")
    finally:
        cleanup_lines: list[str] = []
        if connected_target:
            cleanup_lines.append("===close via tcp target===")
            cleanup_lines.append(adb(connected_target, ["usb"], timeout=20, check=False).stdout.strip())
        else:
            cleanup_lines.append("===close via tcp target skipped===")
        time.sleep(3)
        cleanup_lines.append("===post-close tcp probe===")
        cleanup_lines.append(f"{tcp_target} {tcp_probe(ip_addr, args.port)}")
        try:
            wait_for_usb_device(args.serial, timeout_sec=30)
            cleanup_lines.append("===adb unroot===")
            cleanup_lines.append(adb(args.serial, ["unroot"], timeout=20, check=False).stdout.strip())
            time.sleep(3)
            wait_for_usb_device(args.serial, timeout_sec=30)
            cleanup_lines.append("===final usb state===")
            cleanup_lines.append(
                shell(
                    args.serial,
                    "echo id=$(id); "
                    "echo root=$(getprop service.adb.root); "
                    "echo tcp=$(getprop service.adb.tcp.port); "
                    "echo tls=$(getprop service.adb.tls.port); "
                    "echo boot=$(getprop sys.boot_completed); "
                    "echo ss=$(getprop sys.system_server.start_count); "
                    "echo ipv6_all=$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6 2>&1); "
                    "echo ipv6_default=$(cat /proc/sys/net/ipv6/conf/default/disable_ipv6 2>&1); "
                    "echo ipv6_wlan0=$(cat /proc/sys/net/ipv6/conf/wlan0/disable_ipv6 2>&1); "
                    "ip -6 addr show wlan0 2>&1 | head -20",
                    timeout=20,
                    check=False,
                )
            )
        except BaseException as cleanup_exc:
            cleanup_lines.append("===cleanup error===")
            cleanup_lines.append(f"{cleanup_exc.__class__.__name__}: {cleanup_exc}")
            if error is None:
                error = cleanup_exc
        cleanup_lines.append("===adb disconnect===")
        cleanup_lines.append(run(["adb", "disconnect", tcp_target], timeout=10).stdout.strip())
        cleanup_lines.append("===final tcp probe===")
        cleanup_lines.append(f"{tcp_target} {tcp_probe(ip_addr, args.port)}")
        emit(proof_lines, "Cleanup", cleanup_lines)
        write_artifact(args.artifact_dir, proof_lines)
        print("\n".join(proof_lines))

    if error is not None:
        raise error
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    parser.add_argument("--artifact-dir", type=Path)

    subparsers = parser.add_subparsers(dest="command")
    subparsers.add_parser("preflight", help="read-only USB/Wi-Fi/ADB transport preflight")

    raw = subparsers.add_parser("raw-tcp-proof", help="runtime-only raw adb tcpip proof, then close")
    raw.add_argument("--allow-raw-tcp", action="store_true")
    raw.add_argument("--ack-insecure-ro-adb-secure0", action="store_true")
    raw.add_argument("--expected-ip")
    raw.add_argument("--connect-timeout", type=int, default=20)

    root = subparsers.add_parser(
        "ipv4-root-proof",
        help="temporary IPv4-only root adb tcpip proof, then close and unroot",
    )
    root.add_argument("--allow-raw-tcp", action="store_true")
    root.add_argument("--allow-root", action="store_true")
    root.add_argument("--allow-disable-ipv6", action="store_true")
    root.add_argument("--ack-insecure-ro-adb-secure0", action="store_true")
    root.add_argument("--expected-ip")
    root.add_argument("--connect-timeout", type=int, default=20)

    args = parser.parse_args()
    if args.command is None:
        args.command = "preflight"

    try:
        if args.command == "preflight":
            lines, _ = collect_preflight(args.serial, args.port)
            write_artifact(args.artifact_dir, lines)
            print("\n".join(lines))
            return 0
        if args.command == "raw-tcp-proof":
            return run_raw_tcp_proof(args)
        if args.command == "ipv4-root-proof":
            return run_ipv4_root_proof(args)
    except (OSError, StepError, subprocess.TimeoutExpired) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(f"ERROR: unknown command {args.command}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
