#!/usr/bin/env python3
"""Fail closed on TB321FU camera log-mask and idle runtime drift."""

from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
import time
from dataclasses import dataclass
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
PROVIDER_NAME = "vendor.qti.camera.provider-service_64"
EXPECTED_CAPS = "0000001000800000"
EXPECTED_CONTEXT = "u:r:hal_camera_default:s0"
SIGPIPE_MASK = 1 << (13 - 1)
PREVIOUS_SESSION_MARKER = "**********Dumpsys from previous open session**********"

NOISY_LOG_PROPS = (
    "persist.vendor.camera.logInfoMask",
    "persist.vendor.camera.logConfigMask",
    "persist.vendor.camera.logVerboseMask",
    "persist.vendor.camera.chiLogInfoMask",
    "persist.vendor.camera.chiLogConfigMask",
    "persist.vendor.camera.chiLogVerboseMask",
)
FIXED_LOG_PROPS = {
    "persist.vendor.camera.logCoreCfgMask": "0x80",
    "persist.vendor.camera.chiLogCoreCfgMask": "0x0",
    "persist.vendor.camera.logWarningMask": "0x0",
    "persist.vendor.camera.chiLogWarningMask": "0x0",
    "persist.vendor.camera.logRequestMapping": "0",
    "persist.vendor.camera.overrideLogLevels": "1",
}
OVERRIDE_VALUES = {
    "logCoreCfgMask": "0x80",
    "chiLogCoreCfgMask": "0x0",
    "logWarningMask": "0x0",
    "chiLogWarningMask": "0x0",
    "logRequestMapping": "0x0",
    "logInfoMask": "0x0",
    "logConfigMask": "0x0",
    "logVerboseMask": "0x0",
    "overrideLogLevels": "0x1",
}


def run(cmd: list[str], *, timeout: int = 60) -> subprocess.CompletedProcess[str]:
    try:
        return subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=timeout,
            check=False,
        )
    except subprocess.TimeoutExpired as exc:
        output = exc.stdout or ""
        if isinstance(output, bytes):
            output = output.decode("utf-8", errors="replace")
        stderr = exc.stderr or ""
        if isinstance(stderr, bytes):
            stderr = stderr.decode("utf-8", errors="replace")
        combined = output + stderr
        if combined and not combined.endswith("\n"):
            combined += "\n"
        combined += f"timeout_expired_after_seconds={timeout}\n"
        return subprocess.CompletedProcess(cmd, 124, combined)


def adb(serial: str, args: list[str], *, timeout: int = 60) -> subprocess.CompletedProcess[str]:
    return run(["adb", "-s", serial, *args], timeout=timeout)


def adb_shell(serial: str, command: str, *, timeout: int = 60) -> subprocess.CompletedProcess[str]:
    return adb(serial, ["shell", command], timeout=timeout)


def write(path: Path, content: str) -> None:
    path.write_text(content if content.endswith("\n") else content + "\n", encoding="utf-8")


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def parse_values(text: str) -> dict[str, str]:
    values: dict[str, str] = {}
    for line in text.splitlines():
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key.strip()] = value.strip()
    return values


def parse_status(text: str) -> dict[str, str]:
    values: dict[str, str] = {}
    for line in text.splitlines():
        if ":" not in line:
            continue
        key, value = line.split(":", 1)
        values[key.strip()] = value.strip().split()[0] if value.strip() else ""
    return values


def parse_single_pid(value: str) -> str:
    fields = value.strip().split()
    return fields[0] if len(fields) == 1 and fields[0].isdigit() else ""


def parse_override(text: str) -> dict[str, str]:
    values: dict[str, str] = {}
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line or line.startswith(";") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key.strip()] = value.strip()
    return values


def current_camera_state(text: str) -> str:
    return text.split(PREVIOUS_SESSION_MARKER, 1)[0]


def camera_idle_failures(text: str) -> list[str]:
    current = current_camera_state(text)
    failures: list[str] = []
    if "Number of camera devices: 2" not in current:
        failures.append("camera_device_count_not_two")
    if re.search(r"Device [0-9]+ is open", current):
        failures.append("camera_current_session_open")
    if re.search(r"^\s*Client package:\s*\S+", current, re.M):
        failures.append("camera_current_client_present")
    error_count = current.count("Device status: ERROR") + current.count("Broken pipe (-32)")
    if error_count:
        failures.append(f"camera_current_error_count:{error_count}")
    return failures


def property_failures(values: dict[str, str], mask_state: str) -> list[str]:
    expected_noisy = "0x0" if mask_state == "stock" else "0xFFFFFFFF"
    failures: list[str] = []
    for key in NOISY_LOG_PROPS:
        actual = values.get(key, "")
        if not actual:
            if mask_state != "stock":
                failures.append(f"property_{key}:missing:{expected_noisy}")
            continue
        if actual != expected_noisy:
            failures.append(f"property_{key}:{actual}:{expected_noisy}")
    for key, expected_value in FIXED_LOG_PROPS.items():
        actual = values.get(key, "")
        if actual and actual != expected_value:
            failures.append(f"property_{key}:{actual}:{expected_value}")
    return failures


def override_failures(values: dict[str, str]) -> list[str]:
    return [
        f"override_{key}:{values.get(key, 'missing')}:{expected_value}"
        for key, expected_value in OVERRIDE_VALUES.items()
        if values.get(key) != expected_value
    ]


@dataclass(frozen=True)
class Sample:
    index: int
    boot_id: str
    system_server_start_count: str
    system_server_pid: str
    provider_pid: str
    cameraserver_pid: str
    provider_context: str
    status: dict[str, str]
    proc_ticks: int | None
    total_ticks: int | None
    cpu_count: int | None
    camera_dump: str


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
    lines = text.splitlines()
    fields = lines[0].split() if lines else []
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


def take_sample(serial: str, index: int) -> tuple[Sample | None, str, list[str]]:
    command = (
        "pp=\"$(pidof " + PROVIDER_NAME + " 2>/dev/null)\"; "
        "echo __META__; "
        "echo boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo system_server_pid=$(pidof system_server 2>/dev/null); "
        "echo provider_pid=$pp; "
        "echo cameraserver_pid=$(pidof cameraserver 2>/dev/null); "
        "echo cpu_count=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null); "
        "echo provider_context=$(cat /proc/$pp/attr/current 2>/dev/null); "
        "echo __STATUS__; cat /proc/$pp/status 2>&1; "
        "echo __PROC__; cat /proc/$pp/stat 2>&1; "
        "echo __TOTAL__; sed -n '1p' /proc/stat 2>&1; "
        "echo __CAMERA__; dumpsys media.camera 2>&1"
    )
    proc = adb_shell(serial, command, timeout=100)
    raw = proc.stdout
    failures: list[str] = []
    if proc.returncode != 0:
        failures.append(f"sample_{index}_adb_return:{proc.returncode}")
    match = re.fullmatch(
        r"__META__\n(.*?)__STATUS__\n(.*?)__PROC__\n(.*?)__TOTAL__\n(.*?)__CAMERA__\n(.*)",
        raw,
        re.S,
    )
    if not match:
        return None, raw, failures + [f"sample_{index}_markers_invalid"]
    meta = parse_values(match.group(1))
    sample = Sample(
        index=index,
        boot_id=meta.get("boot_id", ""),
        system_server_start_count=meta.get("system_server_start_count", ""),
        system_server_pid=parse_single_pid(meta.get("system_server_pid", "")),
        provider_pid=parse_single_pid(meta.get("provider_pid", "")),
        cameraserver_pid=parse_single_pid(meta.get("cameraserver_pid", "")),
        provider_context=meta.get("provider_context", "").rstrip("\x00"),
        status=parse_status(match.group(2)),
        proc_ticks=parse_proc_ticks(match.group(3)),
        total_ticks=parse_total_ticks(match.group(4)),
        cpu_count=int(meta["cpu_count"]) if meta.get("cpu_count", "").isdigit() else None,
        camera_dump=match.group(5),
    )
    return sample, raw, failures


def sample_failures(
    sample: Sample,
    baseline: Sample,
    expected_sigpipe: str,
    expected_boot_id: str,
) -> list[str]:
    prefix = f"sample_{sample.index}"
    failures: list[str] = []
    expected_identity = {
        "boot_id": expected_boot_id or baseline.boot_id,
        "system_server_start_count": baseline.system_server_start_count,
        "system_server_pid": baseline.system_server_pid,
        "provider_pid": baseline.provider_pid,
        "cameraserver_pid": baseline.cameraserver_pid,
    }
    actual_identity = {
        "boot_id": sample.boot_id,
        "system_server_start_count": sample.system_server_start_count,
        "system_server_pid": sample.system_server_pid,
        "provider_pid": sample.provider_pid,
        "cameraserver_pid": sample.cameraserver_pid,
    }
    for key, expected_value in expected_identity.items():
        value = actual_identity[key]
        if not value or value != expected_value:
            failures.append(f"{prefix}_{key}:{value or 'missing'}:{expected_value or 'missing'}")
    if sample.provider_context != EXPECTED_CONTEXT:
        failures.append(f"{prefix}_provider_context:{sample.provider_context or 'missing'}")
    for key in ("CapInh", "CapPrm", "CapEff", "CapBnd", "CapAmb"):
        value = sample.status.get(key, "")
        if value != EXPECTED_CAPS:
            failures.append(f"{prefix}_{key}:{value or 'missing'}:{EXPECTED_CAPS}")
    sigign = sample.status.get("SigIgn", "")
    try:
        sigpipe_ignored = bool(int(sigign, 16) & SIGPIPE_MASK)
    except ValueError:
        failures.append(f"{prefix}_SigIgn_invalid:{sigign or 'missing'}")
    else:
        if expected_sigpipe == "default" and sigpipe_ignored:
            failures.append(f"{prefix}_SIGPIPE_unexpectedly_ignored:{sigign}")
        if expected_sigpipe == "ignored" and not sigpipe_ignored:
            failures.append(f"{prefix}_SIGPIPE_not_ignored:{sigign}")
    failures.extend(f"{prefix}_{failure}" for failure in camera_idle_failures(sample.camera_dump))
    return failures


def readiness_hard_failures(failures: list[str]) -> list[str]:
    return [
        failure
        for failure in failures
        if not failure.endswith("_camera_device_count_not_two")
    ]


def strict_boot_log(serial: str) -> subprocess.CompletedProcess[str]:
    command = (
        "now=$(date +%s); "
        "up=$(cut -d' ' -f1 /proc/uptime | cut -d. -f1); "
        "since=$((now - up)); "
        "logcat -d -b main,system,crash,events -v epoch -T \"${since}.000\" 2>/dev/null | "
        "grep -Ei 'CANNOT LINK EXECUTABLE|linker.*camera.provider|"
        "Fatal signal.*(camera|provider)|vendor.camera-provider.*(SIGPIPE|has died|died|restart)|"
        "Service .vendor.camera-provider.*received SIGPIPE|"
        "provider-service_64.*(has died|died|fatal|crash)|"
        "Unable to submit capture request.*Broken pipe|crash_dump.*(camera|provider)' || true"
    )
    return adb_shell(serial, command, timeout=100)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument("--expected-mask-state", choices=("stock", "debug-all"), required=True)
    parser.add_argument("--expected-sigpipe", choices=("default", "ignored", "any"), required=True)
    parser.add_argument("--expected-boot-id", default="")
    parser.add_argument("--kernel-release", default="6.1.112")
    parser.add_argument("--samples", type=int, default=6)
    parser.add_argument("--sample-interval-seconds", type=float, default=1.0)
    parser.add_argument("--readiness-timeout-seconds", type=float, default=120.0)
    parser.add_argument("--ready-settle-seconds", type=float, default=3.0)
    args = parser.parse_args()

    if (
        args.samples < 2
        or args.sample_interval_seconds < 0
        or args.readiness_timeout_seconds <= 0
        or args.ready_settle_seconds < 0
    ):
        parser.error(
            "--samples must be >= 2, intervals must be >= 0, and readiness timeout must be > 0"
        )

    out_dir = args.artifact_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=False)
    failures: list[str] = []
    samples: list[Sample] = []
    idle_cpu: list[float] = []
    readiness_samples: list[Sample] = []
    readiness_ready = False

    self_path = Path(__file__).resolve()
    source_override = self_path.parents[4] / "vendor/lenovo/kirby/proprietary/vendor/etc/camera/camxoverridesettings.txt"
    write(
        out_dir / "source_contract.env",
        "\n".join(
            (
                "schema=tb321fu_camera_log_mask_check_v2",
                f"tool={self_path}",
                f"tool_sha256={sha256(self_path)}",
                f"serial={args.serial}",
                f"expected_mask_state={args.expected_mask_state}",
                f"expected_sigpipe={args.expected_sigpipe}",
                f"expected_boot_id={args.expected_boot_id or 'any_stable'}",
                f"readiness_timeout_seconds={args.readiness_timeout_seconds}",
                f"ready_settle_seconds={args.ready_settle_seconds}",
                f"source_override={source_override}",
                f"source_override_sha256={sha256(source_override) if source_override.is_file() else 'missing'}",
                "camera_open_allowed=false",
                "camera_trigger_allowed=false",
                "root_allowed=false",
            )
        ),
    )

    state = adb(args.serial, ["get-state"], timeout=15)
    write(out_dir / "adb_state.txt", state.stdout)
    if state.returncode != 0 or state.stdout.strip() != "device":
        failures.append(f"adb_state:{state.returncode}:{state.stdout.strip() or 'missing'}")

    property_commands = " ".join(
        f"echo {key}=$(getprop {key});" for key in (*NOISY_LOG_PROPS, *FIXED_LOG_PROPS)
    )
    runtime_command = (
        "echo serial=$(getprop ro.boot.serialno); "
        "echo product_device=$(getprop ro.product.device); "
        "echo slot=$(getprop ro.boot.slot_suffix); "
        "echo kernel_release=$(uname -r); "
        "echo shell_uid=$(id -u); "
        "echo selinux=$(getenforce); "
        "echo boot_completed=$(getprop sys.boot_completed); "
        "echo build_type=$(getprop ro.build.type); "
        "echo build_tags=$(getprop ro.build.tags); "
        "echo debuggable=$(getprop ro.debuggable); "
        "echo adb_root=$(getprop service.adb.root); "
        + property_commands
    )
    runtime = adb_shell(args.serial, runtime_command, timeout=30)
    write(out_dir / "runtime_state_and_properties.txt", runtime.stdout)
    values = parse_values(runtime.stdout)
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
    if runtime.returncode != 0:
        failures.append(f"runtime_adb_return:{runtime.returncode}")
    failures.extend(
        f"runtime_{key}:{values.get(key, 'missing')}:{expected_value}"
        for key, expected_value in expected_runtime.items()
        if values.get(key) != expected_value
    )
    if values.get("adb_root") not in ("", "0"):
        failures.append(f"runtime_adb_root:{values.get('adb_root')}")
    failures.extend(property_failures(values, args.expected_mask_state))

    override = adb_shell(
        args.serial,
        "cat /vendor/etc/camera/camxoverridesettings.txt 2>&1; "
        "echo __SHA256__; sha256sum /vendor/etc/camera/camxoverridesettings.txt 2>&1",
        timeout=30,
    )
    write(out_dir / "runtime_camxoverridesettings.txt", override.stdout)
    override_parts = override.stdout.split("__SHA256__\n", 1)
    if override.returncode != 0 or len(override_parts) != 2:
        failures.append(f"runtime_override_read:{override.returncode}")
    else:
        runtime_override_values = parse_override(override_parts[0])
        failures.extend(override_failures(runtime_override_values))
        runtime_sha = override_parts[1].strip().split()[0] if override_parts[1].strip() else ""
        if not re.fullmatch(r"[0-9a-f]{64}", runtime_sha):
            failures.append(f"runtime_override_sha256_invalid:{runtime_sha or 'missing'}")
        elif source_override.is_file() and runtime_sha != sha256(source_override):
            failures.append(f"runtime_override_sha256_source_mismatch:{runtime_sha}:{sha256(source_override)}")

    strict_before = strict_boot_log(args.serial)
    write(out_dir / "strict_current_boot_before_readiness.txt", strict_before.stdout)
    if strict_before.returncode != 0:
        failures.append(f"strict_before_readiness_adb_return:{strict_before.returncode}")
    if strict_before.stdout.strip():
        failures.append(
            f"strict_before_readiness_lines:{len(strict_before.stdout.splitlines())}"
        )

    baseline: Sample | None = None
    readiness_deadline = time.monotonic() + args.readiness_timeout_seconds
    readiness_streak = 0
    readiness_index = 0
    while time.monotonic() < readiness_deadline:
        if readiness_index:
            time.sleep(args.sample_interval_seconds)
        sample, raw, sample_errors = take_sample(args.serial, readiness_index)
        write(out_dir / f"readiness_{readiness_index:02d}.txt", raw)
        readiness_index += 1
        failures.extend(sample_errors)
        if sample_errors:
            break
        if sample is None:
            break
        if baseline is None:
            baseline = sample
        readiness_samples.append(sample)
        contract_failures = sample_failures(
            sample,
            baseline,
            args.expected_sigpipe,
            args.expected_boot_id,
        )
        hard_failures = readiness_hard_failures(contract_failures)
        if hard_failures:
            failures.extend(f"readiness_{failure}" for failure in hard_failures)
            break
        if not camera_idle_failures(sample.camera_dump):
            readiness_streak += 1
            if readiness_streak >= 2:
                readiness_ready = True
                break
        else:
            readiness_streak = 0
    if not readiness_ready:
        failures.append(
            f"readiness_timeout_or_failure:{len(readiness_samples)}:{readiness_streak}"
        )
    else:
        time.sleep(args.ready_settle_seconds)

    device_epoch = adb_shell(args.serial, "date +%s", timeout=15)
    device_epoch_text = device_epoch.stdout.strip()
    if device_epoch.returncode != 0 or not device_epoch_text.isdigit():
        failures.append(
            f"device_log_epoch_invalid:{device_epoch.returncode}:{device_epoch_text or 'missing'}"
        )
        log_window_start_epoch = time.time()
    else:
        log_window_start_epoch = float(device_epoch_text)
    log_window_start_monotonic = time.monotonic()

    if readiness_ready:
        for index in range(args.samples):
            if index:
                time.sleep(args.sample_interval_seconds)
            sample, raw, sample_errors = take_sample(args.serial, index)
            write(out_dir / f"sample_{index:02d}.txt", raw)
            failures.extend(sample_errors)
            if sample is None:
                continue
            if samples:
                value = cpu_percent(samples[-1], sample)
                if value is None:
                    failures.append(f"sample_{index}_idle_cpu_measurement_missing")
                else:
                    idle_cpu.append(value)
            samples.append(sample)
            failures.extend(
                sample_failures(
                    sample,
                    baseline,
                    args.expected_sigpipe,
                    args.expected_boot_id,
                )
            )

    if baseline is None or len(samples) != args.samples:
        failures.append(f"sample_count:{len(samples)}:{args.samples}")
    idle_average = sum(idle_cpu) / len(idle_cpu) if idle_cpu else None
    if idle_average is None:
        failures.append("idle_average_cpu_missing")
    elif idle_average > 3.0:
        failures.append(f"idle_average_cpu_high:{idle_average:.2f}:3.00")
    if idle_cpu and max(idle_cpu) > 10.0:
        failures.append(f"idle_peak_cpu_high:{max(idle_cpu):.2f}:10.00")

    log_window_duration = time.monotonic() - log_window_start_monotonic
    idle_log = adb(
        args.serial,
        [
            "logcat",
            "-d",
            "-b",
            "main,system,crash,events",
            "-v",
            "epoch",
            "-T",
            f"{log_window_start_epoch:.3f}",
        ],
        timeout=100,
    )
    write(out_dir / "idle_window_logcat.txt", idle_log.stdout)
    if idle_log.returncode != 0:
        failures.append(f"idle_logcat_adb_return:{idle_log.returncode}")
    idle_log_lines = idle_log.stdout.splitlines()
    camera_log_pattern = re.compile(
        r"\b(?:CamX|ChiX|camera-provider|provider-service_64|vendor\.qti\.camera)\b",
        re.I,
    )
    idle_camera_log_lines = [line for line in idle_log_lines if camera_log_pattern.search(line)]

    strict_after = strict_boot_log(args.serial)
    write(out_dir / "strict_current_boot_after_readiness.txt", strict_after.stdout)
    if strict_after.returncode != 0:
        failures.append(f"strict_after_readiness_adb_return:{strict_after.returncode}")
    if strict_after.stdout.strip():
        failures.append(
            f"strict_after_readiness_lines:{len(strict_after.stdout.splitlines())}"
        )

    summary = [
        "schema=tb321fu_camera_log_mask_check_summary_v2",
        f"classification={'pass' if not failures else 'fail'}",
        f"failure_count={len(failures)}",
        f"serial={args.serial}",
        f"expected_mask_state={args.expected_mask_state}",
        f"expected_sigpipe={args.expected_sigpipe}",
        f"readiness_ready={str(readiness_ready).lower()}",
        f"readiness_sample_count={len(readiness_samples)}",
        f"readiness_stable_count={readiness_streak}",
        f"ready_settle_seconds={args.ready_settle_seconds}",
        f"sample_count={len(samples)}",
        f"boot_id={baseline.boot_id if baseline else 'missing'}",
        f"provider_pid={baseline.provider_pid if baseline else 'missing'}",
        f"cameraserver_pid={baseline.cameraserver_pid if baseline else 'missing'}",
        f"provider_SigIgn={baseline.status.get('SigIgn', 'missing') if baseline else 'missing'}",
        f"idle_cpu_sample_count={len(idle_cpu)}",
        f"idle_average_cpu_percent={idle_average:.2f}" if idle_average is not None else "idle_average_cpu_percent=missing",
        f"idle_peak_cpu_percent={max(idle_cpu):.2f}" if idle_cpu else "idle_peak_cpu_percent=missing",
        f"idle_log_window_seconds={log_window_duration:.3f}",
        f"idle_log_total_lines={len(idle_log_lines)}",
        f"idle_camera_log_lines={len(idle_camera_log_lines)}",
        f"idle_camera_log_lines_per_second={len(idle_camera_log_lines) / log_window_duration:.3f}",
        "camera_open_count=0",
        "camera_trigger_count=0",
        "root_count=0",
        "",
        "## failures",
        *(failures or ["none"]),
    ]
    write(out_dir / "summary.txt", "\n".join(summary))
    print("\n".join(summary))
    return 0 if not failures else 10


if __name__ == "__main__":
    raise SystemExit(main())
