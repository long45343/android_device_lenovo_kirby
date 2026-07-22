#!/usr/bin/env python3
"""Fail-closed runtime contract check for the TB321FU camera SIGPIPE guard."""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
PROVIDER_NAME = "vendor.qti.camera.provider-service_64"
APERTURE_PACKAGE = "org.lineageos.aperture"
EXPECTED_CAPS = "0000001000800000"
SIGPIPE_MASK = 1 << (13 - 1)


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


def adb_shell(serial: str, command: str, *, timeout: int = 60) -> subprocess.CompletedProcess[str]:
    return adb(serial, ["shell", command], timeout=timeout)


def write(path: Path, content: str) -> None:
    path.write_text(content if content.endswith("\n") else content + "\n", encoding="utf-8")


def parse_values(text: str) -> dict[str, str]:
    result: dict[str, str] = {}
    for line in text.splitlines():
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        result[key.strip()] = value.strip()
    return result


def parse_status(text: str) -> dict[str, str]:
    result: dict[str, str] = {}
    for line in text.splitlines():
        if ":" not in line:
            continue
        key, value = line.split(":", 1)
        result[key.strip()] = value.strip().split()[0] if value.strip() else ""
    return result


def parse_pid(text: str) -> str:
    pids = text.strip().split()
    return pids[0] if len(pids) == 1 and pids[0].isdigit() else ""


def camera_error_count(text: str) -> int:
    return text.count("Device status: ERROR") + text.count("Broken pipe (-32)")


def current_camera_state(text: str) -> str:
    return text.split("**********Dumpsys from previous open session**********", 1)[0]


def camera_idle(text: str) -> bool:
    current = current_camera_state(text)
    return bool(
        "Number of camera devices: 2" in current
        and not re.search(r"Device [0-9]+ is open", current)
        and not re.search(r"^\s*Client package:\s*\S+", current, re.M)
        and camera_error_count(current) == 0
    )


def open_camera_clients(text: str) -> list[str]:
    return re.findall(
        r"^\s*Client package:\s*(\S+)\s*$",
        current_camera_state(text),
        re.M,
    )


def parse_proc_ticks(text: str) -> int | None:
    close = text.rfind(")")
    if close < 0:
        return None
    fields = text[close + 1 :].split()
    if len(fields) < 13:
        return None
    try:
        return int(fields[11]) + int(fields[12])
    except ValueError:
        return None


def parse_total_ticks(text: str) -> int | None:
    line = text.splitlines()[0] if text.splitlines() else ""
    fields = line.split()
    if not fields or fields[0] != "cpu":
        return None
    try:
        values = [int(value) for value in fields[1:]]
    except ValueError:
        return None
    if len(values) >= 9:
        values[0] -= values[8]
    if len(values) >= 10:
        values[1] -= values[9]
    return sum(values)


def parse_cpu_count(text: str) -> int | None:
    try:
        value = int(text.strip())
    except ValueError:
        return None
    return value if value > 0 else None


@dataclass(frozen=True)
class Sample:
    index: int
    provider_pid: str
    cameraserver_pid: str
    context: str
    status: dict[str, str]
    proc_ticks: int | None
    total_ticks: int | None
    cpu_count: int | None
    camera_dump: str


def take_sample(serial: str, index: int) -> Sample:
    provider_pid = parse_pid(
        adb_shell(serial, f"pidof {PROVIDER_NAME} 2>/dev/null || true", timeout=15).stdout
    )
    cameraserver_pid = parse_pid(
        adb_shell(serial, "pidof cameraserver 2>/dev/null || true", timeout=15).stdout
    )
    status_text = ""
    proc_stat = ""
    context = ""
    if provider_pid:
        status_text = adb_shell(
            serial,
            f"cat /proc/{provider_pid}/status 2>&1",
            timeout=15,
        ).stdout
        proc_stat = adb_shell(
            serial,
            f"cat /proc/{provider_pid}/stat 2>&1",
            timeout=15,
        ).stdout
        context = adb_shell(
            serial,
            f"cat /proc/{provider_pid}/attr/current 2>&1",
            timeout=15,
        ).stdout.strip().rstrip("\x00")
    total_stat = adb_shell(serial, "sed -n '1p' /proc/stat", timeout=15).stdout
    cpu_count = adb_shell(
        serial,
        "grep -c '^processor' /proc/cpuinfo 2>/dev/null || true",
        timeout=15,
    ).stdout
    camera_dump = adb_shell(serial, "dumpsys media.camera 2>&1", timeout=70).stdout
    return Sample(
        index=index,
        provider_pid=provider_pid,
        cameraserver_pid=cameraserver_pid,
        context=context,
        status=parse_status(status_text),
        proc_ticks=parse_proc_ticks(proc_stat),
        total_ticks=parse_total_ticks(total_stat),
        cpu_count=parse_cpu_count(cpu_count),
        camera_dump=camera_dump,
    )


def sample_text(sample: Sample) -> str:
    lines = [
        f"sample={sample.index}",
        f"provider_pid={sample.provider_pid}",
        f"cameraserver_pid={sample.cameraserver_pid}",
        f"provider_context={sample.context}",
        f"camera_two_devices={str('Number of camera devices: 2' in sample.camera_dump).lower()}",
        f"camera_idle={str(camera_idle(sample.camera_dump)).lower()}",
        f"camera_runtime_error_count={camera_error_count(sample.camera_dump)}",
        f"proc_ticks={sample.proc_ticks if sample.proc_ticks is not None else 'missing'}",
        f"total_ticks={sample.total_ticks if sample.total_ticks is not None else 'missing'}",
        f"cpu_count={sample.cpu_count if sample.cpu_count is not None else 'missing'}",
    ]
    for key in ("SigIgn", "CapInh", "CapPrm", "CapEff", "CapBnd", "CapAmb"):
        lines.append(f"{key}={sample.status.get(key, 'missing')}")
    lines.extend(["", "## dumpsys media.camera", sample.camera_dump])
    return "\n".join(lines)


def cpu_percent(before: Sample, after: Sample) -> float | None:
    if (
        before.proc_ticks is None
        or after.proc_ticks is None
        or before.total_ticks is None
        or after.total_ticks is None
        or after.cpu_count is None
    ):
        return None
    process_delta = after.proc_ticks - before.proc_ticks
    total_delta = after.total_ticks - before.total_ticks
    if process_delta < 0 or total_delta <= 0:
        return None
    return process_delta * after.cpu_count * 100.0 / total_delta


def validate_sample(sample: Sample, expected_caps: str, failures: list[str]) -> None:
    prefix = f"sample{sample.index}"
    if not sample.provider_pid:
        failures.append(f"{prefix}_provider_pid_missing_or_multiple")
    if not sample.cameraserver_pid:
        failures.append(f"{prefix}_cameraserver_pid_missing_or_multiple")
    if sample.context != "u:r:hal_camera_default:s0":
        failures.append(f"{prefix}_provider_context:{sample.context or 'missing'}")
    sigign = sample.status.get("SigIgn", "")
    try:
        sigign_value = int(sigign, 16)
    except ValueError:
        failures.append(f"{prefix}_SigIgn_invalid:{sigign or 'missing'}")
    else:
        if sigign_value & SIGPIPE_MASK == 0:
            failures.append(f"{prefix}_SIGPIPE_not_ignored:{sigign}")
    for key in ("CapInh", "CapPrm", "CapEff", "CapBnd", "CapAmb"):
        value = sample.status.get(key, "")
        if value != expected_caps:
            failures.append(f"{prefix}_{key}:{value or 'missing'}")
    if "Number of camera devices: 2" not in sample.camera_dump:
        failures.append(f"{prefix}_camera_device_count")
    errors = camera_error_count(sample.camera_dump)
    if errors:
        failures.append(f"{prefix}_camera_runtime_errors:{errors}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument("--expected-provider-sha256", required=True)
    parser.add_argument("--expected-guard-sha256", required=True)
    parser.add_argument("--expected-caps", default=EXPECTED_CAPS)
    parser.add_argument("--kernel-release", default="6.1.112")
    parser.add_argument("--watch-seconds", type=int, default=30)
    parser.add_argument("--sample-seconds", type=int, default=3)
    parser.add_argument("--max-average-cpu-percent", type=float, default=20.0)
    parser.add_argument(
        "--settle-aperture",
        action="store_true",
        help="Send Back only when Aperture is the sole foreground camera client.",
    )
    args = parser.parse_args()

    out_dir = args.artifact_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    failures: list[str] = []

    state = adb(args.serial, ["get-state"], timeout=15)
    write(out_dir / "adb_state.txt", state.stdout)
    if state.returncode != 0 or state.stdout.strip() != "device":
        failures.append("adb_state_not_device")

    runtime_command = (
        "echo serial=$(getprop ro.boot.serialno); "
        "echo product_device=$(getprop ro.product.device); "
        "echo slot=$(getprop ro.boot.slot_suffix); "
        "echo kernel_release=$(uname -r); "
        "echo boot_id=$(cat /proc/sys/kernel/random/boot_id); "
        "echo shell_uid=$(id -u); "
        "echo selinux=$(getenforce); "
        "echo boot_completed=$(getprop sys.boot_completed); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo build_type=$(getprop ro.build.type); "
        "echo build_tags=$(getprop ro.build.tags); "
        "echo debuggable=$(getprop ro.debuggable); "
        "echo adb_root=$(getprop service.adb.root)"
    )
    runtime = adb_shell(args.serial, runtime_command, timeout=30).stdout
    write(out_dir / "runtime_state.txt", runtime)
    runtime_values = parse_values(runtime)
    expected_runtime = {
        "serial": args.serial,
        "product_device": "kirby",
        "slot": "_a",
        "kernel_release": args.kernel_release,
        "shell_uid": "2000",
        "selinux": "Enforcing",
        "boot_completed": "1",
        "build_type": "userdebug",
        "build_tags": "release-keys",
        "debuggable": "1",
    }
    for key, expected in expected_runtime.items():
        if runtime_values.get(key) != expected:
            failures.append(f"runtime_{key}:{runtime_values.get(key, 'missing')}")
    if runtime_values.get("adb_root") not in ("", "0"):
        failures.append(f"runtime_adb_root:{runtime_values.get('adb_root')}")
    if not re.fullmatch(
        r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}",
        runtime_values.get("boot_id", ""),
    ):
        failures.append("runtime_boot_id_invalid")

    file_command = (
        "for f in /vendor/bin/hw/vendor.qti.camera.provider-service_64 "
        "/vendor/lib64/libtb321fu_camera_sigpipe_guard.so "
        "/vendor/etc/init/vendor.qti.camera.provider-service_64.rc; do "
        "echo ===$f===; ls -lZ $f 2>&1; sha256sum $f 2>&1; done"
    )
    file_contract = adb_shell(args.serial, file_command, timeout=30).stdout
    write(out_dir / "runtime_file_contract.txt", file_contract)
    provider_hash_available = args.expected_provider_sha256 in file_contract
    provider_access_denied = bool(
        re.search(
            r"vendor\.qti\.camera\.provider-service_64: Permission denied",
            file_contract,
        )
    )
    if not provider_hash_available and not provider_access_denied:
        failures.append("runtime_provider_sha256_mismatch")
    if args.expected_guard_sha256 not in file_contract:
        failures.append("runtime_guard_sha256_mismatch")
    required_labels = [
        "u:object_r:vendor_file:s0",
        "u:object_r:vendor_configs_file:s0",
    ]
    if not provider_access_denied:
        required_labels.append("u:object_r:hal_camera_default_exec:s0")
    for label in required_labels:
        if label not in file_contract:
            failures.append(f"runtime_file_label_missing:{label}")

    initial = take_sample(args.serial, 0)
    write(out_dir / "sample_000.txt", sample_text(initial))
    validate_sample(initial, args.expected_caps, failures)

    settle_result = [
        f"settle_requested={str(args.settle_aperture).lower()}",
        "graceful_back_sent=false",
    ]
    clients = open_camera_clients(initial.camera_dump)
    has_open_device = bool(
        re.search(r"Device [0-9]+ is open", current_camera_state(initial.camera_dump))
    )
    if args.settle_aperture and (clients or has_open_device):
        foreground = adb_shell(
            args.serial,
            "dumpsys activity activities 2>&1 | "
            "grep -m1 'mResumedActivity' || true; "
            "dumpsys window 2>&1 | "
            "grep -m1 -E 'mCurrentFocus|mFocusedApp' || true",
            timeout=20,
        ).stdout
        settle_result.append(f"initial_clients={','.join(clients) or 'unidentified'}")
        settle_result.append(
            f"foreground_aperture={str(APERTURE_PACKAGE in foreground).lower()}"
        )
        if clients and all(client == APERTURE_PACKAGE for client in clients) and APERTURE_PACKAGE in foreground:
            back = adb_shell(args.serial, "input keyevent KEYCODE_BACK", timeout=15)
            settle_result.append(f"back_return={back.returncode}")
            settle_result[1] = "graceful_back_sent=true"
            if back.returncode != 0:
                failures.append("graceful_back_failed")
            time.sleep(1)
        else:
            failures.append("open_camera_client_not_safe_to_settle")

    sample_count = max(3, (max(args.watch_seconds, 0) + max(args.sample_seconds, 1) - 1) // max(args.sample_seconds, 1))
    samples = [initial]
    for index in range(1, sample_count + 1):
        time.sleep(max(args.sample_seconds, 1))
        sample = take_sample(args.serial, index)
        samples.append(sample)
        write(out_dir / f"sample_{index:03d}.txt", sample_text(sample))
        validate_sample(sample, args.expected_caps, failures)

    write(out_dir / "settle_result.env", "\n".join(settle_result))

    provider_pids = {sample.provider_pid for sample in samples if sample.provider_pid}
    cameraserver_pids = {
        sample.cameraserver_pid for sample in samples if sample.cameraserver_pid
    }
    if any(not sample.provider_pid for sample in samples) or len(provider_pids) != 1:
        failures.append("provider_pid_continuity_failed")
    if any(not sample.cameraserver_pid for sample in samples) or len(cameraserver_pids) != 1:
        failures.append("cameraserver_pid_continuity_failed")

    stable_idle_samples = 0
    max_stable_idle_samples = 0
    for sample in samples[1:]:
        if camera_idle(sample.camera_dump):
            stable_idle_samples += 1
            max_stable_idle_samples = max(max_stable_idle_samples, stable_idle_samples)
        else:
            stable_idle_samples = 0
    if max_stable_idle_samples < 3:
        failures.append(f"camera_idle_samples:{max_stable_idle_samples}")

    cpu_values = [
        value
        for before, after in zip(samples, samples[1:])
        if (value := cpu_percent(before, after)) is not None
    ]
    average_cpu = sum(cpu_values) / len(cpu_values) if cpu_values else None
    if average_cpu is None:
        failures.append("provider_cpu_measurement_missing")
    elif average_cpu > args.max_average_cpu_percent:
        failures.append(f"provider_average_cpu_high:{average_cpu:.2f}")
    write(
        out_dir / "provider_cpu_watch.txt",
        "\n".join(
            [f"interval_{index + 1}_cpu_percent={value:.2f}" for index, value in enumerate(cpu_values)]
            + [f"average_cpu_percent={average_cpu:.2f}" if average_cpu is not None else "average_cpu_percent=missing"]
        ),
    )

    log_command = (
        "logcat -d -b main,system,crash,events -v epoch 2>/dev/null | "
        "grep -Ei 'CANNOT LINK EXECUTABLE|linker.*(camera.provider|sigpipe_guard)|"
        "Fatal signal.*(camera|provider)|vendor.camera-provider.*(SIGPIPE|has died|died|restart)|"
        "provider-service_64.*(has died|died|fatal|crash)|"
        "Unable to submit capture request.*Broken pipe|"
        "(camera|provider).*(EPIPE|Broken pipe)|"
        "crash_dump.*(camera|provider)|Device status: ERROR' || true"
    )
    strict_log = adb_shell(args.serial, log_command, timeout=80).stdout
    write(out_dir / "current_boot_strict_camera_log.txt", strict_log)
    strict_lines = [line for line in strict_log.splitlines() if line.strip()]
    if strict_lines:
        failures.append(f"current_boot_strict_camera_log:{len(strict_lines)}")

    failures = list(dict.fromkeys(failures))
    result = "pass" if not failures else "fail"
    summary = [
        "schema=tb321fu_camera_sigpipe_guard_runtime_check_v1",
        f"artifact_dir={out_dir}",
        f"result={result}",
        f"failure_count={len(failures)}",
        f"boot_id={runtime_values.get('boot_id', 'missing')}",
        f"provider_pid={next(iter(provider_pids), 'missing') if len(provider_pids) == 1 else 'unstable'}",
        f"cameraserver_pid={next(iter(cameraserver_pids), 'missing') if len(cameraserver_pids) == 1 else 'unstable'}",
        f"sample_count={len(samples)}",
        f"max_stable_idle_samples={max_stable_idle_samples}",
        f"runtime_provider_hash_available={str(provider_hash_available).lower()}",
        f"runtime_provider_access_denied={str(provider_access_denied).lower()}",
        f"average_provider_cpu_percent={average_cpu:.2f}" if average_cpu is not None else "average_provider_cpu_percent=missing",
        f"strict_camera_log_count={len(strict_lines)}",
    ]
    summary.extend(f"failure={failure}" for failure in failures)
    write(out_dir / "summary.txt", "\n".join(summary))
    print("\n".join(summary))
    return 0 if result == "pass" else 10


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, subprocess.TimeoutExpired) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1) from exc
