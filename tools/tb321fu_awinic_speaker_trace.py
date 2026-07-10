#!/usr/bin/env python3
"""Trace TB321FU AWINIC speaker-start with live I2C adapter detection."""

from __future__ import annotations

import argparse
import hashlib
import re
import shlex
import socket
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
DEFAULT_AUDIO_URI = "file:///sdcard/Music/TB321FU_TRACE/tb321fu_trace_silence.wav"
DEFAULT_MIME = "audio/wav"
DEFAULT_PACKAGE = "org.videolan.vlc"
DEFAULT_PORTS = (5555, 37099)

TRACE_EVENTS = [
    ("gpio", "gpio_value"),
    ("gpio", "gpio_direction"),
    ("i2c", "i2c_read"),
    ("i2c", "i2c_write"),
    ("i2c", "i2c_result"),
]

KPROBES = [
    ("aw_hw_reset", "p:tb321fu_aw/aw_hw_reset", "aw882xx_hw_reset", "aw=$arg1"),
    ("aw_start_pa", "p:tb321fu_aw/aw_start_pa", "aw882xx_start_pa", "aw=$arg1"),
    ("aw_dev_start", "p:tb321fu_aw/aw_dev_start", "aw882xx_device_start", "awdev=$arg1"),
    ("aw_dev_stop", "p:tb321fu_aw/aw_dev_stop", "aw882xx_device_stop", "awdev=$arg1"),
]


@dataclass(frozen=True)
class AwinicDevice:
    name: str
    adapter: int
    addr_hex: str
    target: str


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


def adb_shell_quote(serial: str, command: str, *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return adb_shell(serial, "sh -c " + shlex.quote(command), timeout=timeout)


def write(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content if content.endswith("\n") else content + "\n", encoding="utf-8")


def append(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as f:
        f.write(content if content.endswith("\n") else content + "\n")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def record_proc(path: Path, cmd: list[str], proc: subprocess.CompletedProcess[str]) -> None:
    write(
        path,
        "$ " + " ".join(shlex.quote(p) for p in cmd)
        + f"\nreturncode={proc.returncode}\n\n{proc.stdout}",
    )


def record_shell(out_dir: Path, name: str, serial: str, command: str, *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    proc = adb_shell(serial, command, timeout=timeout)
    write(
        out_dir / name,
        f"$ adb -s {serial} shell {command}\nreturncode={proc.returncode}\n\n{proc.stdout}",
    )
    return proc


def device_state(serial: str, out_dir: Path, name: str) -> str:
    command = (
        "printf 'id='; id; "
        "printf 'boot='; getprop sys.boot_completed; "
        "printf 'ss='; getprop sys.system_server.start_count; "
        "printf 'root='; getprop service.adb.root; "
        "printf 'tcp='; getprop service.adb.tcp.port; "
        "printf 'ptcp='; getprop persist.adb.tcp.port; "
        "printf 'tls='; getprop service.adb.tls.port; "
        "printf 'slot='; getprop ro.boot.slot_suffix; "
        "printf 'usb='; getprop sys.usb.state; "
        "printf 'wifi='; settings get global wifi_on; "
        "printf 'ip='; ip -4 addr show wlan0 | sed -n 's/.*inet \\([^ ]*\\).*/\\1/p' | head -n 1; "
        "cmd media_session volume --get | tail -n 1"
    )
    proc = record_shell(out_dir, name, serial, command, timeout=20)
    return proc.stdout


def is_root_state(text: str) -> bool:
    return "uid=0(root)" in text or re.search(r"^id=uid=0\(root\)", text, re.M) is not None


def parse_ip(text: str) -> str | None:
    match = re.search(r"^ip=([0-9.]+)/\d+", text, re.M)
    return match.group(1) if match else None


def wait_for_device(serial: str, out_dir: Path, label: str) -> None:
    proc = adb(serial, ["wait-for-device"], timeout=60)
    record_proc(out_dir / f"{label}_wait_for_device.txt", ["adb", "-s", serial, "wait-for-device"], proc)
    time.sleep(1)


def ensure_root(serial: str, out_dir: Path) -> None:
    proc = adb(serial, ["root"], timeout=30)
    record_proc(out_dir / "adb_root_request.txt", ["adb", "-s", serial, "root"], proc)
    wait_for_device(serial, out_dir, "adb_root")
    state = device_state(serial, out_dir, "state_after_adb_root.txt")
    if not is_root_state(state):
        raise RuntimeError("adbd did not become root")


def unroot(serial: str, out_dir: Path) -> None:
    proc = adb(serial, ["unroot"], timeout=30)
    record_proc(out_dir / "adb_unroot_request.txt", ["adb", "-s", serial, "unroot"], proc)
    wait_for_device(serial, out_dir, "adb_unroot")


def parse_awinic_devices(text: str) -> list[AwinicDevice]:
    devices: list[AwinicDevice] = []
    for line in text.splitlines():
        parts = line.split(maxsplit=1)
        if len(parts) != 2:
            continue
        name, target = parts
        match = re.fullmatch(r"(\d+)-00(34|37)", name)
        if not match:
            continue
        devices.append(
            AwinicDevice(
                name=name,
                adapter=int(match.group(1)),
                addr_hex=match.group(2),
                target=target,
            )
        )
    return sorted(devices, key=lambda d: d.addr_hex)


def discover_awinic(serial: str, out_dir: Path) -> list[AwinicDevice]:
    command = (
        "for d in /sys/bus/i2c/drivers/aw882xx_smartpa/*-0034 "
        "/sys/bus/i2c/drivers/aw882xx_smartpa/*-0037; do "
        "[ -e \"$d\" ] || continue; "
        "printf '%s ' \"$(basename \"$d\")\"; readlink -f \"$d\"; "
        "done"
    )
    proc = record_shell(out_dir, "live_awinic_i2c_devices.txt", serial, command, timeout=20)
    devices = parse_awinic_devices(proc.stdout)
    addrs = {d.addr_hex for d in devices}
    adapters = {d.adapter for d in devices}
    if addrs != {"34", "37"}:
        raise RuntimeError(f"expected AWINIC 0x34 and 0x37, found {sorted(addrs)}")
    if len(adapters) != 1:
        raise RuntimeError(f"expected one AWINIC adapter, found {sorted(adapters)}")
    summary = "\n".join(f"{d.name} adapter={d.adapter} addr=0x{d.addr_hex} target={d.target}" for d in devices)
    write(out_dir / "live_awinic_i2c_summary.txt", summary)
    return devices


def find_tracefs(serial: str, out_dir: Path) -> str:
    command = (
        "for d in /sys/kernel/tracing /sys/kernel/debug/tracing; do "
        "[ -d \"$d/events\" ] && echo \"$d\" && exit 0; "
        "done; exit 1"
    )
    proc = record_shell(out_dir, "tracefs_path_probe.txt", serial, command, timeout=10)
    for line in proc.stdout.splitlines():
        if line.startswith("/sys/kernel/"):
            return line.strip()
    raise RuntimeError("tracefs path not found")


def tracefs_write(serial: str, out_dir: Path, log_name: str, path: str, value: str) -> int:
    command = f"printf '%s\\n' {shlex.quote(value)} > {shlex.quote(path)}"
    proc = adb_shell_quote(serial, command, timeout=10)
    append(out_dir / log_name, f"$ {command}\nreturncode={proc.returncode}\n{proc.stdout}")
    return proc.returncode


def tracefs_append(serial: str, out_dir: Path, log_name: str, path: str, value: str) -> int:
    command = f"printf '%s\\n' {shlex.quote(value)} >> {shlex.quote(path)}"
    proc = adb_shell_quote(serial, command, timeout=10)
    append(out_dir / log_name, f"$ {command}\nreturncode={proc.returncode}\n{proc.stdout}")
    return proc.returncode


def tracefs_read(serial: str, out_dir: Path, log_name: str, path: str, *, timeout: int = 30) -> str:
    command = f"cat {shlex.quote(path)}"
    proc = adb_shell_quote(serial, command, timeout=timeout)
    write(out_dir / log_name, f"$ {command}\nreturncode={proc.returncode}\n\n{proc.stdout}")
    return proc.stdout


def configure_trace(serial: str, out_dir: Path, tracefs: str, adapter: int, buffer_kb: int) -> None:
    log_name = "trace_config_commands.txt"
    write(out_dir / log_name, f"tracefs={tracefs}\nadapter={adapter}\n")

    tracefs_write(serial, out_dir, log_name, f"{tracefs}/tracing_on", "0")
    for group, event in TRACE_EVENTS:
        tracefs_write(serial, out_dir, log_name, f"{tracefs}/events/{group}/{event}/enable", "0")
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/kprobe_events", "")
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/current_tracer", "nop")
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/buffer_size_kb", str(buffer_kb))
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/trace", "")

    for _event, prefix, symbol, arg in KPROBES:
        tracefs_append(serial, out_dir, log_name, f"{tracefs}/kprobe_events", f"{prefix} {symbol} {arg}")

    gpio_filter = "(gpio == 120) || (gpio == 128)"
    i2c_filter = f"adapter_nr == {adapter} && (addr == 0x34 || addr == 0x37)"
    i2c_result_filter = f"adapter_nr == {adapter}"

    tracefs_write(serial, out_dir, log_name, f"{tracefs}/events/gpio/gpio_value/filter", gpio_filter)
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/events/gpio/gpio_direction/filter", gpio_filter)
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/events/i2c/i2c_read/filter", i2c_filter)
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/events/i2c/i2c_write/filter", i2c_filter)
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/events/i2c/i2c_result/filter", i2c_result_filter)

    for group, event in TRACE_EVENTS:
        tracefs_write(serial, out_dir, log_name, f"{tracefs}/events/{group}/{event}/enable", "1")
    for event, _prefix, _symbol, _arg in KPROBES:
        tracefs_write(serial, out_dir, log_name, f"{tracefs}/events/tb321fu_aw/{event}/enable", "1")
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/tracing_on", "1")

    command = (
        f"echo tracing_on=$(cat {tracefs}/tracing_on); "
        f"echo kprobe_events=; cat {tracefs}/kprobe_events; "
        f"echo enabled_events=; "
        f"for f in {tracefs}/events/gpio/gpio_value/enable "
        f"{tracefs}/events/gpio/gpio_direction/enable "
        f"{tracefs}/events/i2c/i2c_read/enable "
        f"{tracefs}/events/i2c/i2c_write/enable "
        f"{tracefs}/events/i2c/i2c_result/enable "
        f"{tracefs}/events/tb321fu_aw/aw_hw_reset/enable "
        f"{tracefs}/events/tb321fu_aw/aw_start_pa/enable "
        f"{tracefs}/events/tb321fu_aw/aw_dev_start/enable "
        f"{tracefs}/events/tb321fu_aw/aw_dev_stop/enable; do echo $f=$(cat $f 2>&1); done"
    )
    record_shell(out_dir, "trace_config_state.txt", serial, command, timeout=20)


def cleanup_trace(serial: str, out_dir: Path, tracefs: str) -> None:
    log_name = "trace_cleanup_commands.txt"
    write(out_dir / log_name, f"tracefs={tracefs}\n")
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/tracing_on", "0")
    for group, event in TRACE_EVENTS:
        tracefs_write(serial, out_dir, log_name, f"{tracefs}/events/{group}/{event}/enable", "0")
        tracefs_write(serial, out_dir, log_name, f"{tracefs}/events/{group}/{event}/filter", "0")
    for event, _prefix, _symbol, _arg in KPROBES:
        tracefs_write(serial, out_dir, log_name, f"{tracefs}/events/tb321fu_aw/{event}/enable", "0")
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/kprobe_events", "")
    tracefs_write(serial, out_dir, log_name, f"{tracefs}/trace", "")
    command = (
        f"echo tracing_on=$(cat {tracefs}/tracing_on 2>&1); "
        f"echo kprobe_events=$(cat {tracefs}/kprobe_events 2>&1); "
        f"echo gpio_value_filter=$(cat {tracefs}/events/gpio/gpio_value/filter 2>&1); "
        f"echo gpio_direction_filter=$(cat {tracefs}/events/gpio/gpio_direction/filter 2>&1); "
        f"echo i2c_read_filter=$(cat {tracefs}/events/i2c/i2c_read/filter 2>&1); "
        f"echo i2c_write_filter=$(cat {tracefs}/events/i2c/i2c_write/filter 2>&1); "
        f"echo i2c_result_filter=$(cat {tracefs}/events/i2c/i2c_result/filter 2>&1)"
    )
    record_shell(out_dir, "trace_cleanup_state.txt", serial, command, timeout=20)


def get_music_volume(serial: str, out_dir: Path, name: str) -> int | None:
    proc = record_shell(out_dir, name, serial, "cmd media_session volume --get", timeout=20)
    matches = re.findall(r"volume is (\d+) in range", proc.stdout)
    return int(matches[-1]) if matches else None


def set_music_volume(serial: str, out_dir: Path, name: str, volume: int) -> None:
    record_shell(out_dir, name, serial, f"cmd media_session volume --stream 3 --set {volume}", timeout=20)


def run_stimulus(
    serial: str,
    out_dir: Path,
    package: str,
    audio_uri: str,
    mime: str,
    duration: int,
) -> None:
    record_shell(out_dir, "stimulus_force_stop_before.txt", serial, f"am force-stop {shlex.quote(package)}; input keyevent HOME", timeout=20)
    start_cmd = (
        f"am start -W -p {shlex.quote(package)} "
        f"-a android.intent.action.VIEW "
        f"-d {shlex.quote(audio_uri)} "
        f"-t {shlex.quote(mime)}"
    )
    record_shell(out_dir, "stimulus_start_vlc.txt", serial, start_cmd, timeout=30)
    time.sleep(duration)
    focus_cmd = (
        "echo '=== media_session ==='; dumpsys media_session 2>&1 | grep -Ei 'org.videolan|PlaybackState|state=PLAYING|AudioTrack|active=true' || true; "
        "echo '=== audio focus ==='; dumpsys audio 2>&1 | grep -Ei 'org.videolan|AudioTrack|Audio Focus|Devices: speaker|STREAM_MUSIC|AUDIO_STREAM_MUSIC' || true"
    )
    record_shell(out_dir, "stimulus_audio_focus.txt", serial, focus_cmd, timeout=45)


def stop_stimulus(serial: str, out_dir: Path, package: str) -> None:
    record_shell(out_dir, "stimulus_cleanup_app.txt", serial, f"am force-stop {shlex.quote(package)}; input keyevent HOME", timeout=20)


def capture_after_trace(serial: str, out_dir: Path, tracefs: str) -> None:
    tracefs_write(serial, out_dir, "trace_capture_commands.txt", f"{tracefs}/tracing_on", "0")
    tracefs_read(serial, out_dir, "trace_capture.txt", f"{tracefs}/trace", timeout=60)
    record_shell(out_dir, "dmesg_focus_after_trace.txt", serial, "dmesg | grep -Ei 'Awinic|aw882|0034|0037|error=-107|start_pa|device_start|hw_reset|gpio120|gpio128' || true", timeout=45)
    record_shell(out_dir, "logcat_focus_after_trace.txt", serial, "logcat -d -b kernel | grep -Ei 'Awinic|aw882|0034|0037|error=-107|start_pa|device_start|hw_reset|gpio120|gpio128' || true", timeout=45)
    record_shell(out_dir, "audio_focus_after_trace.txt", serial, "dumpsys audio; dumpsys media_session", timeout=60)


def summarize_trace(out_dir: Path, adapter: int) -> None:
    trace_path = out_dir / "trace_capture.txt"
    text = trace_path.read_text(encoding="utf-8", errors="replace") if trace_path.exists() else ""
    raw_trace = text.split("\n\n", 1)[1] if "\n\n" in text else text
    focus_lines = []
    for i, line in enumerate(raw_trace.splitlines(), start=1):
        if re.search(r"aw_|i2c-|gpio_|GPIO|0034|0037", line):
            focus_lines.append(f"{i}:{line}")
    write(out_dir / "trace_focus_lines.txt", "\n".join(focus_lines[:400]) or "none")

    patterns = {
        "aw_start_pa": r"\baw_start_pa:",
        "aw_dev_start": r"\baw_dev_start:",
        "aw_hw_reset": r"\baw_hw_reset:",
        "aw_dev_stop": r"\baw_dev_stop:",
        "gpio_value": r"\bgpio_value:",
        "gpio_direction": r"\bgpio_direction:",
        f"i2c-{adapter}_ret_minus_107": rf"i2c-{adapter} .*ret=-107",
        f"i2c-{adapter}_addr_034": rf"i2c-{adapter} .*a=034",
        f"i2c-{adapter}_addr_037": rf"i2c-{adapter} .*a=037",
        "trace_entries_header": r"entries-in-buffer/entries-written",
    }
    counts = [f"adapter={adapter}", f"trace_lines={len(raw_trace.splitlines())}"]
    for name, pattern in patterns.items():
        counts.append(f"{name}={len(re.findall(pattern, raw_trace))}")
    write(out_dir / "trace_normalized_counts.txt", "\n".join(counts))


def host_tcp_probe(ip: str | None, ports: tuple[int, ...]) -> str:
    lines = []
    if not ip:
        return "ip_missing"
    for port in ports:
        ok = False
        try:
            with socket.create_connection((ip, port), timeout=1):
                ok = True
        except OSError:
            ok = False
        lines.append(f"{ip}:{port}={'open' if ok else 'closed'}")
    return "\n".join(lines)


def write_manifest(out_dir: Path) -> None:
    lines = [f"artifact={out_dir}", f"generated_at={time.strftime('%Y-%m-%dT%H:%M:%S%z')}"]
    for path in sorted(p for p in out_dir.rglob("*") if p.is_file() and p.name != "file_manifest.txt"):
        lines.append(f"{sha256(path)}  {path.relative_to(out_dir)}")
    write(out_dir / "file_manifest.txt", "\n".join(lines))


def require_flags(args: argparse.Namespace) -> None:
    missing = []
    for attr, flag in [
        ("allow_root", "--allow-root"),
        ("allow_tracefs", "--allow-tracefs"),
        ("allow_volume_change", "--allow-volume-change"),
        ("allow_playback", "--allow-playback"),
    ]:
        if not getattr(args, attr):
            missing.append(flag)
    if missing:
        raise SystemExit("refusing state-changing trace without " + ", ".join(missing))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", required=True, type=Path)
    parser.add_argument("--audio-uri", default=DEFAULT_AUDIO_URI)
    parser.add_argument("--mime", default=DEFAULT_MIME)
    parser.add_argument("--package", default=DEFAULT_PACKAGE)
    parser.add_argument("--duration", type=int, default=10)
    parser.add_argument("--buffer-kb", type=int, default=65536)
    parser.add_argument("--allow-root", action="store_true")
    parser.add_argument("--allow-tracefs", action="store_true")
    parser.add_argument("--allow-volume-change", action="store_true")
    parser.add_argument("--allow-playback", action="store_true")
    args = parser.parse_args()

    require_flags(args)
    out_dir: Path = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)

    tracefs = ""
    original_volume: int | None = None
    ip: str | None = None
    rooted = False
    configured = False

    try:
        write(out_dir / "host_start.txt", run(["date", "-Is"], timeout=5).stdout)
        state = device_state(args.serial, out_dir, "pre_state_shell.txt")
        ip = parse_ip(state)
        original_volume = get_music_volume(args.serial, out_dir, "volume_before.txt")
        ensure_root(args.serial, out_dir)
        rooted = True
        devices = discover_awinic(args.serial, out_dir)
        adapter = devices[0].adapter
        tracefs = find_tracefs(args.serial, out_dir)
        configure_trace(args.serial, out_dir, tracefs, adapter, args.buffer_kb)
        configured = True
        set_music_volume(args.serial, out_dir, "volume_set_muted.txt", 0)
        run_stimulus(args.serial, out_dir, args.package, args.audio_uri, args.mime, args.duration)
        capture_after_trace(args.serial, out_dir, tracefs)
        summarize_trace(out_dir, adapter)
        returncode = 0
    except Exception as exc:
        write(out_dir / "error.txt", f"{type(exc).__name__}: {exc}")
        returncode = 1
    finally:
        if tracefs and configured:
            try:
                cleanup_trace(args.serial, out_dir, tracefs)
            except Exception as exc:  # pragma: no cover - cleanup best effort
                write(out_dir / "trace_cleanup_error.txt", f"{type(exc).__name__}: {exc}")
        try:
            stop_stimulus(args.serial, out_dir, args.package)
        except Exception as exc:  # pragma: no cover
            write(out_dir / "stimulus_cleanup_error.txt", f"{type(exc).__name__}: {exc}")
        if original_volume is not None:
            try:
                set_music_volume(args.serial, out_dir, "volume_restore.txt", original_volume)
            except Exception as exc:  # pragma: no cover
                write(out_dir / "volume_restore_error.txt", f"{type(exc).__name__}: {exc}")
        if rooted:
            try:
                unroot(args.serial, out_dir)
            except Exception as exc:  # pragma: no cover
                write(out_dir / "adb_unroot_error.txt", f"{type(exc).__name__}: {exc}")
        try:
            final_state = device_state(args.serial, out_dir, "final_state.txt")
            final_ip = parse_ip(final_state) or ip
            write(out_dir / "host_tcp_probe_final.txt", host_tcp_probe(final_ip, DEFAULT_PORTS))
        except Exception as exc:  # pragma: no cover
            write(out_dir / "final_state_error.txt", f"{type(exc).__name__}: {exc}")
        write_manifest(out_dir)

    return returncode


if __name__ == "__main__":
    sys.exit(main())
