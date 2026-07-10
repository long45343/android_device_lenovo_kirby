#!/usr/bin/env python3
"""Collect read-only TB321FU AWINIC reset, GPIO, I2C, and log state."""

from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
import sys
import time
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"

AWINIC_FOCUS_RE = re.compile(
    r"aw882|aw_dev|5-0034|5-0037|4-0034|4-0037|gpio120|gpio128|GPIO_120|GPIO_128|"
    r"spkr|speaker|smartpa|reset-gpio|one_rst|error=-107|I/O error|remote I/O|voltage_offset",
    re.I,
)

STRICT_RE = re.compile(
    r"aw882xx_i2c_read:.*error=-107|dev\[[01]\]:read st failed|aw_dev_soft_reset|"
    r"aw882xx_device_init: init done|aw882xx_read_chipid|aw882xx_hw_reset|"
    r"gpio120|gpio128|GPIO_120|GPIO_128",
    re.I,
)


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


def capture_host(serial: str, out_dir: Path) -> None:
    write(out_dir / "host_date.txt", run(["date", "-Is"], timeout=5).stdout)
    write(out_dir / "adb_scoped_state.txt", adb(serial, ["get-state"], timeout=10).stdout)


def device_identity(serial: str, out_dir: Path, name: str) -> str:
    command = (
        "echo device_date=$(date -Iseconds); "
        "echo id=$(id); "
        "echo serialno=$(getprop ro.serialno); "
        "echo product=$(getprop ro.boot.product.hardware.sku); "
        "echo slot=$(getprop ro.boot.slot_suffix); "
        "echo boot_completed=$(getprop sys.boot_completed); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo service_adb_root=$(getprop service.adb.root); "
        "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
        "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); "
        "echo service_adb_tls_port=$(getprop service.adb.tls.port); "
        "echo sys_usb_config=$(getprop sys.usb.config); "
        "echo sys_usb_state=$(getprop sys.usb.state); "
        "echo wifi_on=$(settings get global wifi_on); "
        "echo bluetooth_on=$(settings get global bluetooth_on)"
    )
    proc = adb_shell(serial, command, timeout=20)
    write(out_dir / f"{name}.txt", proc.stdout)
    return proc.stdout


def is_root_identity(text: str) -> bool:
    return "id=uid=0(root)" in text or re.search(r"^id=uid=0\(root\)", text, re.M) is not None


def wait_for_device(serial: str, out_dir: Path, label: str) -> None:
    proc = adb(serial, ["wait-for-device"], timeout=60)
    write(out_dir / f"{label}_wait_for_device.txt", proc.stdout)
    time.sleep(2)


def request_root_if_needed(serial: str, out_dir: Path, initial_identity: str, allow_root: bool) -> bool:
    if not allow_root or is_root_identity(initial_identity):
        return False
    proc = adb(serial, ["root"], timeout=30)
    write(out_dir / "adb_root_request.txt", proc.stdout)
    wait_for_device(serial, out_dir, "adb_root")
    rooted_identity = device_identity(serial, out_dir, "runtime_state_after_adb_root")
    return is_root_identity(rooted_identity)


def restore_shell_adbd(serial: str, out_dir: Path) -> bool:
    proc = adb(serial, ["unroot"], timeout=30)
    write(out_dir / "adb_unroot_request.txt", proc.stdout)
    wait_for_device(serial, out_dir, "adb_unroot")
    final_identity = device_identity(serial, out_dir, "runtime_state_after_adb_unroot")
    return not is_root_identity(final_identity)


def debugfs_mounts(serial: str) -> str:
    return adb_shell(
        serial,
        "grep ' /sys/kernel/debug ' /proc/mounts 2>&1 || true",
        timeout=10,
    ).stdout


def ensure_debugfs_ro(serial: str, out_dir: Path, allow_mount: bool) -> bool:
    before = debugfs_mounts(serial)
    write(out_dir / "debugfs_mount_before.txt", before)
    if before.strip() or not allow_mount:
        return False

    mount_cmd = (
        "mount -t debugfs -o ro,nosuid,nodev,noexec debugfs /sys/kernel/debug"
    )
    proc = adb_shell(serial, mount_cmd, timeout=15)
    write(
        out_dir / "debugfs_mount_request.txt",
        f"$ {mount_cmd}\nreturncode={proc.returncode}\n\n{proc.stdout}",
    )
    after = debugfs_mounts(serial)
    write(out_dir / "debugfs_mount_after.txt", after)
    return proc.returncode == 0 and bool(after.strip())


def restore_debugfs(serial: str, out_dir: Path, mounted_by_tool: bool) -> bool:
    if not mounted_by_tool:
        return True
    proc = adb_shell(serial, "umount /sys/kernel/debug", timeout=15)
    write(
        out_dir / "debugfs_umount_request.txt",
        f"$ umount /sys/kernel/debug\nreturncode={proc.returncode}\n\n{proc.stdout}",
    )
    after = debugfs_mounts(serial)
    write(out_dir / "debugfs_mount_final.txt", after)
    return proc.returncode == 0 and not after.strip()


def capture_command(serial: str, out_dir: Path, filename: str, command: str, *, timeout: int = 30) -> None:
    proc = adb_shell(serial, command, timeout=timeout)
    header = f"$ adb -s {serial} shell {command}\nreturncode={proc.returncode}\n\n"
    write(out_dir / filename, header + proc.stdout)


def collect_runtime(serial: str, out_dir: Path) -> None:
    start_epoch = adb_shell(serial, "date +%s", timeout=10).stdout.strip().splitlines()[-1]
    write(out_dir / "device_log_start_epoch.txt", start_epoch)

    commands: list[tuple[str, str, int]] = [
        (
            "runtime_props_audio_usb.txt",
            "getprop 2>&1 | grep -Ei 'audio|speaker|spkr|aw882|snd|pal|agm|usb|typec|boot\\.slot|adb' | sort || true",
            30,
        ),
        (
            "awinic_i2c_inventory.txt",
            "echo '=== i2c driver ==='; "
            "ls -lZ /sys/bus/i2c/drivers/aw882xx_smartpa 2>&1 || true; "
            "find /sys/bus/i2c/drivers/aw882xx_smartpa -maxdepth 2 -mindepth 1 -print 2>&1 | sort || true; "
            "echo '=== awinic nodes ==='; "
            "for d in /sys/bus/i2c/drivers/aw882xx_smartpa/*-*; do "
            "[ -e \"$d\" ] || continue; "
            "echo ===$d===; readlink -f \"$d\" 2>&1 || true; ls -lZ \"$d\" 2>&1 || true; "
            "for f in name modalias uevent driver_override power/runtime_status power/control; do "
            "[ -e \"$d/$f\" ] && echo ---$f--- && cat \"$d/$f\" 2>&1; "
            "done; "
            "if [ -d \"$d/of_node\" ]; then "
            "echo ---of_node_link---; readlink -f \"$d/of_node\" 2>&1 || true; "
            "ls -lZ \"$d/of_node\" 2>&1 || true; "
            "for f in name compatible reg sound-channel one_rst_flag reset-gpio status; do "
            "[ -e \"$d/of_node/$f\" ] && echo ---of_node/$f--- && od -An -tx1 -v \"$d/of_node/$f\" 2>&1; "
            "done; "
            "fi; "
            "done",
            60,
        ),
        (
            "i2c_bus_topology.txt",
            "echo '=== i2c buses ==='; "
            "for d in /sys/bus/i2c/devices/i2c-*; do "
            "[ -e \"$d\" ] || continue; echo ===$d===; "
            "cat \"$d/name\" 2>&1 || true; ls -l \"$d\" 2>&1 || true; "
            "done; "
            "echo '=== awinic symlinks ==='; "
            "find /sys/bus/i2c/devices -maxdepth 2 \\( -name '*-0034' -o -name '*-0037' -o -name '*aw882*' \\) -print -exec ls -l {} \\; 2>&1 || true",
            60,
        ),
        (
            "live_fdt_awinic_focus.txt",
            "echo '=== fdt hash ==='; "
            "ls -lZ /sys/firmware/fdt /proc/device-tree 2>&1 || true; "
            "sha256sum /sys/firmware/fdt 2>&1 || true; "
            "echo '=== model compatible ==='; "
            "printf 'model='; tr '\\0' '\\n' < /proc/device-tree/model 2>/dev/null || true; "
            "printf 'compatible='; tr '\\0' ' ' < /proc/device-tree/compatible 2>/dev/null || true; echo; "
            "echo '=== aliases focus ==='; "
            "for f in /proc/device-tree/aliases/*; do "
            "b=$(basename \"$f\"); "
            "case \"$b\" in qupv3*|i2c*|i3c*|serial0|hsuart0) printf '%s=' \"$b\"; tr '\\0' '\\n' < \"$f\" 2>/dev/null; esac; "
            "done | sort; "
            "echo '=== live awinic of_node props ==='; "
            "for d in /sys/bus/i2c/drivers/aw882xx_smartpa/*-*; do "
            "[ -e \"$d/of_node\" ] || continue; echo ===$d===; readlink -f \"$d/of_node\" 2>&1 || true; "
            "for f in name compatible reg sound-channel one_rst_flag reset-gpio status aw-cali-mode aw-re-min aw-re-max rename-flag sync-load; do "
            "[ -e \"$d/of_node/$f\" ] && echo ---$f--- && od -An -tx1 -v \"$d/of_node/$f\" 2>&1; "
            "done; "
            "done",
            45,
        ),
        (
            "awinic_module_firmware.txt",
            "echo '=== proc modules focus ==='; "
            "cat /proc/modules 2>&1 | grep -Ei 'aw882|snd|audio|q6|pinctrl|gpio' || true; "
            "echo '=== aw module sysfs ==='; "
            "find /sys/module/aw882xx_dlkm -maxdepth 2 -print -exec ls -lZ {} \\; 2>&1 || true; "
            "echo '=== vendor artifacts ==='; "
            "for f in /vendor/bin/aw882xx_cali /vendor/firmware/aw882xx_acf.bin /vendor_dlkm/lib/modules/aw882xx_dlkm.ko; do "
            "echo ===$f===; ls -lZ \"$f\" 2>&1 || true; sha256sum \"$f\" 2>&1 || true; "
            "done",
            45,
        ),
        (
            "gpio_debugfs_focus.txt",
            "echo '=== debugfs mount ==='; "
            "grep ' /sys/kernel/debug ' /proc/mounts 2>&1 || true; "
            "echo '=== gpioinfo focus ==='; "
            "if command -v gpioinfo >/dev/null 2>&1; then gpioinfo 2>&1 | grep -Ei 'gpiochip|120|128|aw882|spkr|speaker' || true; else echo gpioinfo_missing; fi; "
            "echo '=== /sys/kernel/debug/gpio ==='; "
            "if [ -r /sys/kernel/debug/gpio ]; then cat /sys/kernel/debug/gpio 2>&1 | grep -Ei 'gpio-?120|gpio-?128|GPIO_120|GPIO_128|aw882|spkr|speaker' || true; else ls -l /sys/kernel/debug/gpio 2>&1 || true; fi; "
            "echo '=== sysfs gpio class ==='; "
            "find /sys/class/gpio /sys/bus/gpio/devices -maxdepth 2 -print -exec ls -l {} \\; 2>&1 | head -300 || true",
            45,
        ),
        (
            "pinctrl_debugfs_focus.txt",
            "echo '=== pinctrl focus ==='; "
            "for f in /sys/kernel/debug/pinctrl/*/pinmux-pins /sys/kernel/debug/pinctrl/*/pins /sys/kernel/debug/pinctrl/*/gpio-ranges; do "
            "[ -e \"$f\" ] || continue; echo ===$f===; "
            "if [ -r \"$f\" ]; then grep -Ei 'GPIO_120|GPIO_128|gpio120|gpio128|120|128|aw882|spkr|speaker' \"$f\" 2>&1 || true; else ls -l \"$f\" 2>&1 || true; fi; "
            "done",
            60,
        ),
        (
            "power_irq_regulator_focus.txt",
            "echo '=== interrupts focus ==='; "
            "cat /proc/interrupts 2>&1 | grep -Ei 'aw882|spkr|speaker|gpio|tlmm|pinctrl|i2c' || true; "
            "echo '=== regulator focus ==='; "
            "if [ -r /sys/kernel/debug/regulator/regulator_summary ]; then "
            "cat /sys/kernel/debug/regulator/regulator_summary 2>&1 | grep -Ei 'aw882|spkr|speaker|audio|vdd|pmic|swr|wsa' || true; "
            "else ls -l /sys/kernel/debug/regulator/regulator_summary 2>&1 || true; fi; "
            "echo '=== class regulator focus ==='; "
            "for r in /sys/class/regulator/regulator*; do "
            "[ -d \"$r\" ] || continue; name=$(cat \"$r/name\" 2>/dev/null || true); "
            "case \"$name\" in *aw*|*AW*|*spk*|*SPK*|*speaker*|*audio*|*vdd*|*VDD*|*swr*|*wsa*|*pm*|*PM*) "
            "echo ===$r:$name===; "
            "for f in name state status microvolts min_microvolts max_microvolts microamps num_users type; do "
            "[ -e \"$r/$f\" ] && printf '%s=' \"$f\" && cat \"$r/$f\" 2>&1; "
            "done;; "
            "esac; "
            "done; "
            "echo '=== awinic device power sysfs ==='; "
            "for d in /sys/bus/i2c/drivers/aw882xx_smartpa/*-*; do "
            "[ -e \"$d\" ] || continue; echo ===$d===; "
            "find \"$d/power\" -maxdepth 1 -type f -print -exec cat {} \\; 2>&1 | head -120; "
            "done",
            45,
        ),
        (
            "audio_route_idle_focus.txt",
            "echo '=== services ==='; service list 2>&1 | grep -Ei 'audio|sound' || true; "
            "echo '=== audio processes ==='; ps -A -Z 2>&1 | grep -Ei 'audioserver|audioadsprpcd|adsprpcd|agm|pal|aw882' | grep -v grep || true; "
            "echo '=== audio policy speaker focus ==='; dumpsys media.audio_policy 2>&1 | grep -Ei 'speaker|primary output|deep_buffer|AUDIO_DEVICE_OUT_SPEAKER|channel masks|encoded formats' | head -260 || true; "
            "echo '=== audio flinger speaker focus ==='; dumpsys media.audio_flinger 2>&1 | grep -Ei 'Output thread|AUDIO_DEVICE_OUT_SPEAKER|Standby:|Output devices|underrun|xrun|Tracks' | head -260 || true",
            80,
        ),
        (
            "kernel_log_awinic_focus.txt",
            "dmesg 2>&1 | grep -Ei 'aw882|5-0034|5-0037|4-0034|4-0037|gpio120|gpio128|GPIO_120|GPIO_128|speaker|spkr|smartpa|i2c.*0034|i2c.*0037|error=-107|reset' | tail -1200 || true",
            60,
        ),
        (
            "logcat_awinic_focus.txt",
            "logcat -d -v epoch -t 6000 2>&1 | grep -Ei 'aw882|aw_dev|5-0034|5-0037|4-0034|4-0037|gpio120|gpio128|GPIO_120|GPIO_128|speaker|spkr|smartpa|i2c.*0034|i2c.*0037|error=-107|audio|audioserver' | tail -1600 || true",
            70,
        ),
    ]

    for filename, command, timeout in commands:
        capture_command(serial, out_dir, filename, command, timeout=timeout)


def read_lines(path: Path, limit: int) -> list[str]:
    if not path.exists():
        return []
    return path.read_text(encoding="utf-8", errors="replace").splitlines()[:limit]


def grep_lines(path: Path, regex: re.Pattern[str], limit: int) -> list[str]:
    if not path.exists():
        return []
    lines: list[str] = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("$ adb ") or line.startswith("returncode="):
            continue
        if regex.search(line):
            lines.append(line.rstrip())
            if len(lines) >= limit:
                break
    return lines


def parse_strict_lines(out_dir: Path) -> list[str]:
    lines: list[str] = []
    for name in [
        "awinic_i2c_inventory.txt",
        "gpio_debugfs_focus.txt",
        "pinctrl_debugfs_focus.txt",
        "kernel_log_awinic_focus.txt",
        "logcat_awinic_focus.txt",
    ]:
        for line in grep_lines(out_dir / name, STRICT_RE, 400):
            lines.append(f"{name}: {line}")
    return lines


def summarize(
    out_dir: Path,
    allow_root: bool,
    allow_debugfs_mount_ro: bool,
    root_changed: bool,
    root_restored: bool,
    debugfs_mounted_by_tool: bool,
    debugfs_restored: bool,
) -> str:
    lines: list[str] = [f"artifact={out_dir}", ""]
    lines.append("## runtime_initial")
    lines.extend(read_lines(out_dir / "runtime_state_initial.txt", 80))
    lines.append("")

    if (out_dir / "runtime_state_after_adb_root.txt").exists():
        lines.append("## runtime_after_adb_root")
        lines.extend(read_lines(out_dir / "runtime_state_after_adb_root.txt", 80))
        lines.append("")

    if (out_dir / "runtime_state_after_adb_unroot.txt").exists():
        lines.append("## runtime_after_adb_unroot")
        lines.extend(read_lines(out_dir / "runtime_state_after_adb_unroot.txt", 80))
        lines.append("")

    lines.append("## awinic_nodes")
    lines.extend(grep_lines(out_dir / "awinic_i2c_inventory.txt", AWINIC_FOCUS_RE, 220))
    lines.append("")

    lines.append("## live_fdt_awinic_focus")
    lines.extend(grep_lines(out_dir / "live_fdt_awinic_focus.txt", AWINIC_FOCUS_RE, 220))
    lines.append("")

    lines.append("## gpio_pinctrl_focus")
    for path in [out_dir / "gpio_debugfs_focus.txt", out_dir / "pinctrl_debugfs_focus.txt"]:
        lines.extend(grep_lines(path, AWINIC_FOCUS_RE, 180))
    lines.append("")

    lines.append("## power_regulator_focus")
    lines.extend(grep_lines(out_dir / "power_irq_regulator_focus.txt", AWINIC_FOCUS_RE, 180))
    lines.append("")

    lines.append("## module_firmware_focus")
    lines.extend(grep_lines(out_dir / "awinic_module_firmware.txt", AWINIC_FOCUS_RE, 120))
    lines.append("")

    lines.append("## log_focus")
    for path in [out_dir / "kernel_log_awinic_focus.txt", out_dir / "logcat_awinic_focus.txt"]:
        lines.extend(grep_lines(path, AWINIC_FOCUS_RE, 220))
    lines.append("")

    strict = parse_strict_lines(out_dir)
    lines.append("## strict_awinic_filter")
    lines.append(f"strict_line_count={len(strict)}")
    lines.extend(strict[:500])
    lines.append("")

    lines.append("## boundary")
    lines.append(f"allow_root={int(allow_root)}")
    lines.append(f"allow_debugfs_mount_ro={int(allow_debugfs_mount_ro)}")
    lines.append(f"root_changed_by_tool={int(root_changed)}")
    lines.append(f"root_restored_by_tool={int(root_restored)}")
    lines.append(f"debugfs_mounted_by_tool={int(debugfs_mounted_by_tool)}")
    lines.append(f"debugfs_restored_by_tool={int(debugfs_restored)}")
    lines.append("no_gpio_write_or_export=1")
    lines.append("no_awinic_register_rw_sysfs_read=1")
    lines.append("no_raw_i2c_or_awinic_cali=1")
    lines.append("no_playback_or_volume_change=1")
    lines.append("no_build_flash_partition_avb_fstab_userdata_metadata_or_usb_role_change=1")
    return "\n".join(lines) + "\n"


def file_manifest(out_dir: Path) -> str:
    rows = ["sha256 size path"]
    for path in sorted(out_dir.rglob("*")):
        if path.is_file() and path.name != "file_manifest.txt":
            rows.append(f"{sha256(path)} {path.stat().st_size} {path.relative_to(out_dir)}")
    return "\n".join(rows) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument(
        "--allow-root",
        action="store_true",
        help="restart adbd as root for read-only debugfs/dmesg capture, then restore shell adbd",
    )
    parser.add_argument(
        "--allow-debugfs-mount-ro",
        action="store_true",
        help="with root, mount debugfs read-only for GPIO/pinctrl capture, then unmount if mounted by this tool",
    )
    args = parser.parse_args()
    if args.allow_debugfs_mount_ro and not args.allow_root:
        parser.error("--allow-debugfs-mount-ro requires --allow-root")

    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    root_changed = False
    root_restored = False
    debugfs_mounted_by_tool = False
    debugfs_restored = True
    rc = 0

    try:
        capture_host(args.serial, out_dir)
        state = (out_dir / "adb_scoped_state.txt").read_text(encoding="utf-8", errors="replace").strip()
        if state != "device":
            raise RuntimeError(f"{args.serial} is not adb device: {state!r}")

        initial_identity = device_identity(args.serial, out_dir, "runtime_state_initial")
        root_changed = request_root_if_needed(args.serial, out_dir, initial_identity, args.allow_root)
        debugfs_mounted_by_tool = ensure_debugfs_ro(
            args.serial,
            out_dir,
            args.allow_root and args.allow_debugfs_mount_ro,
        )
        collect_runtime(args.serial, out_dir)
    except (OSError, RuntimeError, subprocess.TimeoutExpired, IndexError) as exc:
        write(out_dir / "error.txt", f"{exc}\n")
        print(f"ERROR: {exc}", file=sys.stderr)
        rc = 1
    finally:
        if debugfs_mounted_by_tool:
            try:
                debugfs_restored = restore_debugfs(args.serial, out_dir, debugfs_mounted_by_tool)
                if not debugfs_restored:
                    append(out_dir / "error.txt", "failed to unmount debugfs after read-only capture\n")
                    rc = 1
            except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
                debugfs_restored = False
                append(out_dir / "error.txt", f"failed to unmount debugfs: {exc}\n")
                print(f"ERROR: failed to unmount debugfs: {exc}", file=sys.stderr)
                rc = 1
        if root_changed:
            try:
                root_restored = restore_shell_adbd(args.serial, out_dir)
                if not root_restored:
                    append(out_dir / "error.txt", "failed to restore shell adbd after temporary root\n")
                    rc = 1
            except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
                append(out_dir / "error.txt", f"failed to restore shell adbd: {exc}\n")
                print(f"ERROR: failed to restore shell adbd: {exc}", file=sys.stderr)
                rc = 1
        try:
            device_identity(args.serial, out_dir, "runtime_state_final")
        except (OSError, RuntimeError, subprocess.TimeoutExpired):
            pass

    try:
        write(
            out_dir / "summary.txt",
            summarize(
                out_dir,
                args.allow_root,
                args.allow_debugfs_mount_ro,
                root_changed,
                root_restored,
                debugfs_mounted_by_tool,
                debugfs_restored,
            ),
        )
        write(out_dir / "file_manifest.txt", file_manifest(out_dir))
    except OSError as exc:
        print(f"ERROR: failed to finish artifact: {exc}", file=sys.stderr)
        rc = 1

    print(out_dir)
    summary = out_dir / "summary.txt"
    if summary.exists():
        print(summary.read_text(encoding="utf-8", errors="replace"))
    return rc


if __name__ == "__main__":
    raise SystemExit(main())
