#!/usr/bin/env python3
"""Run the reviewed, exactly-once TB321FU camera SIGPIPE trigger diagnostic."""

from __future__ import annotations

import argparse
import collections
import hashlib
import os
import re
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
PROVIDER_NAME = "vendor.qti.camera.provider-service_64"
APERTURE_PACKAGE = "org.lineageos.aperture"
APERTURE_ACTIVITY = "org.lineageos.aperture/.CameraActivity"
STILL_IMAGE_ACTION = "android.media.action.STILL_IMAGE_CAMERA"
EXPECTED_CAPS = "0000001000800000"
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
STOCK_PROVIDER_SHA256 = "751fa24b9d44a790a2594828c5aaa2a9e98f1a2a7734cf7cd103023893031f6a"
PATCHED_PROVIDER_SHA256 = "90a61e3bb016a97a043078517647614e246247fb4ff3f26e10216ca1264364d1"
GUARD_SHA256 = "daed6b6cf2044de42e0568462d063021eaa5538b95cb3e04d1eab378aa858baa"
MAX_RAW_LOG_BYTES = 512 * 1024 * 1024
MARKERS = (
    "META",
    "PROVIDER_STATUS",
    "PROVIDER_STAT",
    "TOTAL_STAT",
    "CAMERA_DUMPSYS",
)


class DiagnosticError(RuntimeError):
    """A host-side collection or command error."""


@dataclass(frozen=True)
class CandidateContract:
    name: str
    expected_provider_sha256: str
    expected_guard_sha256: str
    guard_state: str
    expected_sigpipe: str
    device_fail_action: str

    @property
    def failback_on_device_fail(self) -> bool:
        return self.device_fail_action == "failback"


CANDIDATE_CONTRACTS = {
    "guarded": CandidateContract(
        name="guarded",
        expected_provider_sha256=PATCHED_PROVIDER_SHA256,
        expected_guard_sha256=GUARD_SHA256,
        guard_state="present",
        expected_sigpipe="ignored",
        device_fail_action="failback",
    ),
    "unguarded-normalized": CandidateContract(
        name="unguarded-normalized",
        expected_provider_sha256=STOCK_PROVIDER_SHA256,
        expected_guard_sha256="absent",
        guard_state="absent",
        expected_sigpipe="default",
        device_fail_action="stop_and_collect",
    ),
}


def candidate_contract(name: str) -> CandidateContract:
    try:
        return CANDIDATE_CONTRACTS[name]
    except KeyError as exc:
        raise ValueError(f"unsupported candidate mode: {name}") from exc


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


def camera_log_property_failures(values: dict[str, str]) -> list[str]:
    failures: list[str] = []
    for key in NOISY_LOG_PROPS:
        actual = values.get(key, "")
        if actual and actual != "0x0":
            failures.append(f"runtime_{key}:{actual}:0x0")
    for key, expected_value in FIXED_LOG_PROPS.items():
        actual = values.get(key, "")
        if actual and actual != expected_value:
            failures.append(f"runtime_{key}:{actual}:{expected_value}")
    return failures


def parse_pid(text: str) -> str:
    pids = text.strip().split()
    return pids[0] if len(pids) == 1 and pids[0].isdigit() else ""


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


def current_camera_state(text: str) -> str:
    return text.split(PREVIOUS_SESSION_MARKER, 1)[0]


def camera_error_count(text: str) -> int:
    current = current_camera_state(text)
    return current.count("Device status: ERROR") + current.count("Broken pipe (-32)")


def open_camera_clients(text: str) -> list[str]:
    return re.findall(
        r"^\s*Client package:\s*(\S+)\s*$",
        current_camera_state(text),
        re.M,
    )


def has_two_cameras(text: str) -> bool:
    return "Number of camera devices: 2" in current_camera_state(text)


def has_open_camera(text: str) -> bool:
    return bool(re.search(r"Device [0-9]+ is open", current_camera_state(text)))


def camera_idle(text: str) -> bool:
    return bool(
        has_two_cameras(text)
        and not has_open_camera(text)
        and not open_camera_clients(text)
        and camera_error_count(text) == 0
    )


def photo_preview_healthy(text: str) -> bool:
    current = current_camera_state(text)
    return bool(
        has_two_cameras(current)
        and has_open_camera(current)
        and open_camera_clients(current) == [APERTURE_PACKAGE]
        and "Latest received frame:" in current
        and "[CONTINUOUS_PICTURE ]" in current
        and camera_error_count(current) == 0
    )


def split_marked_output(text: str) -> dict[str, str]:
    marker_re = re.compile(r"^__TB321FU_([A-Z_]+)__$", re.M)
    matches = list(marker_re.finditer(text))
    sections: dict[str, str] = {}
    for index, match in enumerate(matches):
        end = matches[index + 1].start() if index + 1 < len(matches) else len(text)
        sections[match.group(1)] = text[match.end() : end].lstrip("\r\n")
    return sections


def cpu_percent(before: "Sample", after: "Sample") -> float | None:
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


@dataclass(frozen=True)
class Sample:
    index: int
    phase: str
    epoch: float
    monotonic: float
    device_epoch: float | None
    boot_id: str
    system_server_start_count: str
    system_server_pid: str
    provider_pid: str
    cameraserver_pid: str
    app_pid: str
    provider_context: str
    focus: str
    status: dict[str, str]
    proc_ticks: int | None
    total_ticks: int | None
    cpu_count: int | None
    camera_dump: str


def sample_command() -> str:
    return (
        "pp=\"$(pidof " + PROVIDER_NAME + " 2>/dev/null)\"; "
        "echo __TB321FU_META__; "
        "echo device_epoch=$(date +%s.%3N); "
        "echo boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo system_server_pid=$(pidof system_server 2>/dev/null); "
        "echo provider_pid=$pp; "
        "echo cameraserver_pid=$(pidof cameraserver 2>/dev/null); "
        "echo app_pid=$(pidof " + APERTURE_PACKAGE + " 2>/dev/null); "
        "echo cpu_count=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null); "
        "echo provider_context=$(cat /proc/$pp/attr/current 2>/dev/null); "
        "echo focus_begin; "
        "dumpsys activity activities 2>/dev/null | grep 'mResumedActivity' || true; "
        "dumpsys window 2>/dev/null | grep -E 'mCurrentFocus|mFocusedApp' || true; "
        "echo focus_end; "
        "echo __TB321FU_PROVIDER_STATUS__; cat /proc/$pp/status 2>&1; "
        "echo __TB321FU_PROVIDER_STAT__; cat /proc/$pp/stat 2>&1; "
        "echo __TB321FU_TOTAL_STAT__; sed -n '1p' /proc/stat 2>&1; "
        "echo __TB321FU_CAMERA_DUMPSYS__; dumpsys media.camera 2>&1"
    )


def take_sample(serial: str, index: int, phase: str) -> Sample:
    epoch = time.time()
    monotonic = time.monotonic()
    proc = adb_shell(serial, sample_command(), timeout=90)
    if proc.returncode != 0:
        raise DiagnosticError(f"sample_{phase}_{index}_adb_return:{proc.returncode}")
    sections = split_marked_output(proc.stdout)
    missing = [marker for marker in MARKERS if marker not in sections]
    if missing:
        raise DiagnosticError(f"sample_{phase}_{index}_markers_missing:{','.join(missing)}")
    meta = parse_values(sections["META"])
    focus_match = re.search(r"focus_begin\n(.*?)\nfocus_end", sections["META"], re.S)
    focus = focus_match.group(1).strip() if focus_match else ""
    try:
        device_epoch = float(meta.get("device_epoch", ""))
    except ValueError:
        device_epoch = None
    return Sample(
        index=index,
        phase=phase,
        epoch=epoch,
        monotonic=monotonic,
        device_epoch=device_epoch,
        boot_id=meta.get("boot_id", ""),
        system_server_start_count=meta.get("system_server_start_count", ""),
        system_server_pid=parse_pid(meta.get("system_server_pid", "")),
        provider_pid=parse_pid(meta.get("provider_pid", "")),
        cameraserver_pid=parse_pid(meta.get("cameraserver_pid", "")),
        app_pid=parse_pid(meta.get("app_pid", "")),
        provider_context=meta.get("provider_context", "").rstrip("\x00"),
        focus=focus,
        status=parse_status(sections["PROVIDER_STATUS"]),
        proc_ticks=parse_proc_ticks(sections["PROVIDER_STAT"]),
        total_ticks=parse_total_ticks(sections["TOTAL_STAT"]),
        cpu_count=int(meta["cpu_count"]) if meta.get("cpu_count", "").isdigit() else None,
        camera_dump=sections["CAMERA_DUMPSYS"],
    )


def sample_summary(sample: Sample) -> str:
    lines = [
        f"index={sample.index}",
        f"phase={sample.phase}",
        f"epoch={sample.epoch:.3f}",
        f"device_epoch={sample.device_epoch:.3f}" if sample.device_epoch is not None else "device_epoch=missing",
        f"boot_id={sample.boot_id}",
        f"system_server_start_count={sample.system_server_start_count}",
        f"system_server_pid={sample.system_server_pid or 'missing'}",
        f"provider_pid={sample.provider_pid or 'missing'}",
        f"cameraserver_pid={sample.cameraserver_pid or 'missing'}",
        f"app_pid={sample.app_pid or 'none'}",
        f"provider_context={sample.provider_context or 'missing'}",
        f"foreground_aperture={str(APERTURE_PACKAGE in sample.focus).lower()}",
        f"camera_two_devices={str(has_two_cameras(sample.camera_dump)).lower()}",
        f"camera_open={str(has_open_camera(sample.camera_dump)).lower()}",
        f"camera_clients={','.join(open_camera_clients(sample.camera_dump)) or 'none'}",
        f"camera_idle={str(camera_idle(sample.camera_dump)).lower()}",
        f"photo_preview_healthy={str(photo_preview_healthy(sample.camera_dump)).lower()}",
        f"camera_runtime_error_count={camera_error_count(sample.camera_dump)}",
        f"proc_ticks={sample.proc_ticks if sample.proc_ticks is not None else 'missing'}",
        f"total_ticks={sample.total_ticks if sample.total_ticks is not None else 'missing'}",
        f"cpu_count={sample.cpu_count if sample.cpu_count is not None else 'missing'}",
    ]
    for key in ("SigIgn", "CapInh", "CapPrm", "CapEff", "CapBnd", "CapAmb"):
        lines.append(f"{key}={sample.status.get(key, 'missing')}")
    lines.extend(["", "## focus", sample.focus, "", "## current dumpsys media.camera", current_camera_state(sample.camera_dump)])
    return "\n".join(lines)


def validate_contract(
    sample: Sample,
    baseline: Sample,
    expected_caps: str,
    expected_sigpipe: str,
    *,
    require_idle: bool = False,
    require_preview: bool = False,
) -> list[str]:
    failures: list[str] = []
    prefix = f"{sample.phase}_{sample.index}"
    continuity = {
        "boot_id": (sample.boot_id, baseline.boot_id),
        "system_server_start_count": (
            sample.system_server_start_count,
            baseline.system_server_start_count,
        ),
        "system_server_pid": (sample.system_server_pid, baseline.system_server_pid),
        "provider_pid": (sample.provider_pid, baseline.provider_pid),
        "cameraserver_pid": (sample.cameraserver_pid, baseline.cameraserver_pid),
    }
    for key, (actual, expected) in continuity.items():
        if not actual or actual != expected:
            failures.append(f"{prefix}_{key}:{actual or 'missing'}:{expected or 'missing'}")
    if sample.provider_context != "u:r:hal_camera_default:s0":
        failures.append(f"{prefix}_provider_context:{sample.provider_context or 'missing'}")
    sigign = sample.status.get("SigIgn", "")
    try:
        sigign_value = int(sigign, 16)
    except ValueError:
        failures.append(f"{prefix}_SigIgn_invalid:{sigign or 'missing'}")
    else:
        sigpipe_ignored = bool(sigign_value & SIGPIPE_MASK)
        if expected_sigpipe == "ignored" and not sigpipe_ignored:
            failures.append(f"{prefix}_SIGPIPE_not_ignored:{sigign}")
        if expected_sigpipe == "default" and sigpipe_ignored:
            failures.append(f"{prefix}_SIGPIPE_unexpectedly_ignored:{sigign}")
    for key in ("CapInh", "CapPrm", "CapEff", "CapBnd", "CapAmb"):
        value = sample.status.get(key, "")
        if value != expected_caps:
            failures.append(f"{prefix}_{key}:{value or 'missing'}")
    if not has_two_cameras(sample.camera_dump):
        failures.append(f"{prefix}_camera_device_count")
    errors = camera_error_count(sample.camera_dump)
    if errors:
        failures.append(f"{prefix}_current_camera_errors:{errors}")
    if require_idle and not camera_idle(sample.camera_dump):
        failures.append(f"{prefix}_camera_not_idle")
    if require_preview:
        if not photo_preview_healthy(sample.camera_dump):
            failures.append(f"{prefix}_photo_preview_unhealthy")
        if APERTURE_PACKAGE not in sample.focus:
            failures.append(f"{prefix}_aperture_not_foreground")
        if not sample.app_pid:
            failures.append(f"{prefix}_aperture_pid_missing_or_multiple")
    return failures


def runtime_preflight(serial: str, kernel_release: str) -> tuple[str, dict[str, str], list[str]]:
    property_commands = " ".join(
        f"echo {key}=$(getprop {key});" for key in (*NOISY_LOG_PROPS, *FIXED_LOG_PROPS)
    )
    command = (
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
    proc = adb_shell(serial, command, timeout=30)
    values = parse_values(proc.stdout)
    expected = {
        "serial": serial,
        "product_device": "kirby",
        "slot": "_a",
        "kernel_release": kernel_release,
        "shell_uid": "2000",
        "selinux": "Enforcing",
        "boot_completed": "1",
        "build_type": "userdebug",
        "build_tags": "release-keys",
        "debuggable": "1",
    }
    failures = [
        f"runtime_{key}:{values.get(key, 'missing')}"
        for key, expected_value in expected.items()
        if values.get(key) != expected_value
    ]
    if values.get("adb_root") not in ("", "0"):
        failures.append(f"runtime_adb_root:{values.get('adb_root')}")
    failures.extend(camera_log_property_failures(values))
    if proc.returncode != 0:
        failures.append(f"runtime_adb_return:{proc.returncode}")
    return proc.stdout, values, failures


def strict_boot_log(serial: str) -> str:
    command = (
        "logcat -d -b main,system,crash,events -v epoch 2>/dev/null | "
        "grep -Ei 'CANNOT LINK EXECUTABLE|linker.*(camera.provider|sigpipe_guard)|"
        "Fatal signal.*(camera|provider)|vendor.camera-provider.*(SIGPIPE|has died|died|restart)|"
        "Service .vendor.camera-provider.*received SIGPIPE|"
        "provider-service_64.*(has died|died|fatal|crash)|"
        "Unable to submit capture request.*Broken pipe|"
        "crash_dump.*(camera|provider)' || true"
    )
    return adb_shell(serial, command, timeout=90).stdout


def file_contract(
    serial: str,
    candidate: CandidateContract,
) -> tuple[str, list[str]]:
    command = (
        "provider=/vendor/bin/hw/vendor.qti.camera.provider-service_64; "
        "guard=/vendor/lib64/libtb321fu_camera_sigpipe_guard.so; "
        "rc=/vendor/etc/init/vendor.qti.camera.provider-service_64.rc; "
        "echo ===provider===; ls -lZ $provider 2>&1; sha256sum $provider 2>&1; "
        "echo ===guard===; if [ -e $guard ]; then echo guard_state=present; "
        "ls -lZ $guard 2>&1; sha256sum $guard 2>&1; else echo guard_state=absent; fi; "
        "echo ===rc===; ls -lZ $rc 2>&1; sha256sum $rc 2>&1"
    )
    output = adb_shell(serial, command, timeout=30).stdout
    failures: list[str] = []
    provider_available = candidate.expected_provider_sha256 in output
    provider_denied = bool(
        re.search(r"vendor\.qti\.camera\.provider-service_64: Permission denied", output)
    )
    if not provider_available and not provider_denied:
        failures.append("runtime_provider_sha256_mismatch")
    if f"guard_state={candidate.guard_state}" not in output:
        failures.append(f"runtime_guard_state_mismatch:{candidate.guard_state}")
    if candidate.guard_state == "present":
        if candidate.expected_guard_sha256 not in output:
            failures.append("runtime_guard_sha256_mismatch")
        if "u:object_r:vendor_file:s0" not in output:
            failures.append("runtime_file_label_missing:u:object_r:vendor_file:s0")
    elif GUARD_SHA256 in output:
        failures.append("runtime_guard_hash_present_in_unguarded_mode")
    if "u:object_r:vendor_configs_file:s0" not in output:
        failures.append("runtime_file_label_missing:u:object_r:vendor_configs_file:s0")
    if not provider_denied and "u:object_r:hal_camera_default_exec:s0" not in output:
        failures.append("runtime_file_label_missing:u:object_r:hal_camera_default_exec:s0")
    return output, failures


def read_device_epoch(serial: str) -> float:
    proc = adb_shell(serial, "date +%s.%3N", timeout=15)
    try:
        value = float(proc.stdout.strip())
    except ValueError as exc:
        raise DiagnosticError(
            f"device_epoch_invalid:{proc.returncode}:{proc.stdout.strip() or 'missing'}"
        ) from exc
    if proc.returncode != 0:
        raise DiagnosticError(f"device_epoch_adb_return:{proc.returncode}")
    return value


def start_continuous_logcat(serial: str, path: Path, start_epoch: float) -> tuple[subprocess.Popen[str], object]:
    handle = path.open("w", encoding="utf-8")
    process = subprocess.Popen(
        [
            "adb",
            "-s",
            serial,
            "logcat",
            "-b",
            "main,system,crash,events",
            "-v",
            "epoch",
            "-T",
            f"{start_epoch:.3f}",
        ],
        stdout=handle,
        stderr=subprocess.STDOUT,
        text=True,
    )
    time.sleep(0.5)
    if process.poll() is not None:
        handle.close()
        raise DiagnosticError(f"continuous_logcat_early_exit:{process.returncode}")
    return process, handle


def stop_continuous_logcat(process: subprocess.Popen[str] | None, handle: object | None) -> None:
    if process is not None and process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)
    if handle is not None:
        handle.close()  # type: ignore[attr-defined]


def parse_epoch(line: str) -> float | None:
    match = re.match(r"\s*(\d+(?:\.\d+)?)\s", line)
    if not match:
        return None
    try:
        return float(match.group(1))
    except ValueError:
        return None


CAMERA_LOG_PATTERN = re.compile(
    r"\b(?:CamX|ChiX|camera-provider|provider-service_64|vendor\.qti\.camera)\b",
    re.I,
)


def camera_log_window(
    text: str,
    start_epoch: float | None,
    end_epoch: float | None,
) -> tuple[list[str], float | None, float | None]:
    if start_epoch is None or end_epoch is None or end_epoch <= start_epoch:
        return [], None, None
    lines = [
        line
        for line in text.splitlines()
        if CAMERA_LOG_PATTERN.search(line)
        and (epoch := parse_epoch(line)) is not None
        and start_epoch <= epoch <= end_epoch
    ]
    duration = end_epoch - start_epoch
    return lines, duration, len(lines) / duration


def raw_log_over_cap(path: Path, cap_bytes: int = MAX_RAW_LOG_BYTES) -> tuple[bool, int]:
    size = path.stat().st_size if path.exists() else 0
    return size > cap_bytes, size


def crash_timeline(text: str) -> list[str]:
    pattern = re.compile(
        r"SIGPIPE|binder(?:Died| died)|\bDIED\b|CameraService::connect|"
        r"connectHelper|disconnect|Service ['\"]?vendor\.camera-provider['\"]?.*"
        r"(?:start|stop|die|died|restart|signal)",
        re.I,
    )
    return [line for line in text.splitlines() if pattern.search(line)]


def log_findings(text: str) -> tuple[list[str], list[str], int, int]:
    strict_pattern = re.compile(
        r"CANNOT LINK EXECUTABLE|"
        r"linker.*(?:camera\.provider|sigpipe_guard)|"
        r"Fatal signal.*(?:camera|provider)|"
        r"Service ['\"]?vendor\.camera-provider['\"]?.*received SIGPIPE|"
        r"vendor\.camera-provider.*(?:has died|died|restart)|"
        r"provider-service_64.*(?:has died|died|fatal|crash)|"
        r"Unable to submit capture request.*Broken pipe|"
        r"crash_dump.*(?:camera|provider)",
        re.I,
    )
    provider_actor = r"(?:camera-provider|provider-service_64|vendor\.qti\.camera|CamX|CHI)"
    pipe_error = r"(?:\bEPIPE\b|Broken pipe)"
    provider_pipe_pattern = re.compile(
        rf"{provider_actor}.*{pipe_error}|{pipe_error}.*{provider_actor}",
        re.I,
    )
    strict = [line for line in text.splitlines() if strict_pattern.search(line)]
    pipe_lines = [line for line in text.splitlines() if provider_pipe_pattern.search(line)]

    events = sorted(
        (epoch, line)
        for line in pipe_lines
        if (epoch := parse_epoch(line)) is not None
    )
    max_five_second_count = 0
    left = 0
    for right, (epoch, _) in enumerate(events):
        while events[left][0] < epoch - 5.0:
            left += 1
        max_five_second_count = max(max_five_second_count, right - left + 1)

    normalized_counts: collections.Counter[str] = collections.Counter()
    for _, line in events:
        normalized = re.sub(r"^\s*\d+(?:\.\d+)?\s+\d+\s+\d+\s+", "", line)
        normalized_counts[normalized] += 1
    max_identical_count = max(normalized_counts.values(), default=0)
    return strict, pipe_lines, max_five_second_count, max_identical_count


def list_camera_files(serial: str) -> str:
    return adb_shell(
        serial,
        "for f in /storage/self/primary/DCIM/Camera/*; do "
        "if [ -f \"$f\" ]; then stat -c '%Y %s %n' \"$f\"; fi; done 2>/dev/null",
        timeout=30,
    ).stdout


def save_sample(out_dir: Path, sample: Sample) -> None:
    write(out_dir / f"sample_{sample.index:03d}_{sample.phase}.txt", sample_summary(sample))


def wait_for_preview(
    serial: str,
    out_dir: Path,
    baseline: Sample,
    start_index: int,
    phase: str,
    expected_caps: str,
    expected_sigpipe: str,
    expected_app_pid_not: str = "",
    timeout_seconds: int = 10,
) -> tuple[Sample | None, int, list[str]]:
    deadline = time.monotonic() + timeout_seconds
    index = start_index
    last_failures: list[str] = []
    while time.monotonic() < deadline:
        sample = take_sample(serial, index, phase)
        save_sample(out_dir, sample)
        index += 1
        failures = validate_contract(
            sample,
            baseline,
            expected_caps,
            expected_sigpipe,
            require_preview=True,
        )
        if expected_app_pid_not and sample.app_pid == expected_app_pid_not:
            failures.append(f"{phase}_aperture_pid_not_replaced:{sample.app_pid}")
        if not failures:
            return sample, index, []
        hard = [failure for failure in failures if "photo_preview" not in failure and "foreground" not in failure and "aperture_pid" not in failure]
        if hard:
            return sample, index, failures
        last_failures = failures
        time.sleep(1)
    return None, index, last_failures or [f"{phase}_preview_timeout"]


def failure_diagnostics(serial: str) -> str:
    command = (
        "echo device_date=$(date -Iseconds); "
        "echo boot_id=$(cat /proc/sys/kernel/random/boot_id 2>&1); "
        "echo boot_completed=$(getprop sys.boot_completed); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo provider_pid=$(pidof " + PROVIDER_NAME + " 2>&1); "
        "echo cameraserver_pid=$(pidof cameraserver 2>&1); "
        "echo ===tombstones===; ls -laZ /data/tombstones 2>&1 || true; "
        "echo ===pstore===; ls -laZ /sys/fs/pstore 2>&1 || true; "
        "echo ===camera_services===; getprop 2>&1 | grep -Ei 'init.svc.*camera' | sort || true; "
        "echo ===camera_dumpsys===; dumpsys media.camera 2>&1"
    )
    return adb_shell(serial, command, timeout=100).stdout


def unexpected_failure_classification(
    mutation_started: bool,
    liveness_confirmed: bool,
) -> str:
    if not mutation_started:
        return "host_error"
    return "host_error" if liveness_confirmed else "device_fail"


def confirm_post_exception_liveness(
    serial: str,
    baseline: Sample | None,
) -> tuple[bool, str]:
    if baseline is None:
        return False, "liveness_confirmed=false\nreason=baseline_missing\n"
    state = adb(serial, ["get-state"], timeout=15)
    command = (
        "echo boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo system_server_pid=$(pidof system_server 2>/dev/null); "
        "echo provider_pid=$(pidof " + PROVIDER_NAME + " 2>/dev/null); "
        "echo cameraserver_pid=$(pidof cameraserver 2>/dev/null)"
    )
    probe = adb_shell(serial, command, timeout=20)
    values = parse_values(probe.stdout)
    expected = {
        "boot_id": baseline.boot_id,
        "system_server_start_count": baseline.system_server_start_count,
        "system_server_pid": baseline.system_server_pid,
        "provider_pid": baseline.provider_pid,
        "cameraserver_pid": baseline.cameraserver_pid,
    }
    confirmed = bool(
        state.returncode == 0
        and state.stdout.strip() == "device"
        and probe.returncode == 0
        and all(values.get(key) == value for key, value in expected.items())
    )
    report = [
        f"liveness_confirmed={str(confirmed).lower()}",
        f"adb_state_return={state.returncode}",
        f"adb_state={state.stdout.strip() or 'missing'}",
        f"probe_return={probe.returncode}",
    ]
    for key, expected_value in expected.items():
        report.append(f"{key}={values.get(key, 'missing')}")
        report.append(f"expected_{key}={expected_value or 'missing'}")
    return confirmed, "\n".join(report)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument(
        "--candidate-mode",
        choices=tuple(CANDIDATE_CONTRACTS),
        required=True,
    )
    parser.add_argument("--expected-boot-id", required=True)
    parser.add_argument("--expected-provider-pid", required=True)
    parser.add_argument("--expected-cameraserver-pid", required=True)
    parser.add_argument("--expected-caps", default=EXPECTED_CAPS)
    parser.add_argument("--kernel-release", default="6.1.112")
    parser.add_argument("--first-preview-dwell-seconds", type=int, default=6)
    parser.add_argument("--trigger-watch-seconds", type=int, default=30)
    parser.add_argument("--idle-watch-seconds", type=int, default=30)
    args = parser.parse_args()
    candidate = candidate_contract(args.candidate_mode)

    out_dir = args.artifact_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=False)
    failures: list[str] = []
    classification = "preflight_blocked"
    mutation_started = False
    launch_count = 0
    force_stop_count = 0
    back_count = 0
    shutter_count = 0
    sample_index = 0
    log_process: subprocess.Popen[str] | None = None
    log_handle: object | None = None
    baseline: Sample | None = None
    all_samples: list[Sample] = []
    active_cpu: list[float] = []
    idle_cpu: list[float] = []
    first_preview_cpu: float | None = None
    first_preview_start_epoch: float | None = None
    first_preview_end_epoch: float | None = None
    reconnect_start_epoch: float | None = None
    reconnect_end_epoch: float | None = None
    new_app_pid = ""
    old_app_pid = ""
    start_epoch: float | None = None

    self_path = Path(__file__).resolve()
    log_mask_checker = self_path.with_name("tb321fu_camera_log_mask_check.py")
    write(
        out_dir / "source_contract.env",
        "\n".join(
            [
                "schema=tb321fu_camera_sigpipe_trigger_diagnostic_v2",
                f"tool={self_path}",
                f"tool_sha256={sha256(self_path)}",
                f"log_mask_checker={log_mask_checker}",
                f"log_mask_checker_sha256={sha256(log_mask_checker) if log_mask_checker.is_file() else 'missing'}",
                f"serial={args.serial}",
                f"candidate_mode={candidate.name}",
                f"expected_provider_sha256={candidate.expected_provider_sha256}",
                f"expected_guard_state={candidate.guard_state}",
                f"expected_guard_sha256={candidate.expected_guard_sha256}",
                f"expected_sigpipe={candidate.expected_sigpipe}",
                f"device_fail_action={candidate.device_fail_action}",
                "design_review_model=claude-fable-5",
                "design_review_decision=pending_exact_implementation_review",
                "trigger_count_limit=1",
                "rerun_allowed=false",
                "shutter_allowed=false",
            ]
        ),
    )

    try:
        state = adb(args.serial, ["get-state"], timeout=15)
        write(out_dir / "adb_state.txt", state.stdout)
        if state.returncode != 0 or state.stdout.strip() != "device":
            failures.append("adb_state_not_device")

        if not log_mask_checker.is_file():
            failures.append("log_mask_checker_missing")
        else:
            checker_proc = run(
                [
                    sys.executable,
                    str(log_mask_checker),
                    "--serial",
                    args.serial,
                    "--artifact-dir",
                    str(out_dir / "camera_log_mask_preflight"),
                    "--expected-mask-state",
                    "stock",
                    "--expected-sigpipe",
                    candidate.expected_sigpipe,
                    "--expected-boot-id",
                    args.expected_boot_id,
                ],
                timeout=220,
            )
            write(out_dir / "camera_log_mask_preflight_stdout.txt", checker_proc.stdout)
            if checker_proc.returncode != 0:
                failures.append(f"camera_log_mask_preflight_return:{checker_proc.returncode}")

        runtime_text, _, runtime_failures = runtime_preflight(args.serial, args.kernel_release)
        write(out_dir / "runtime_state.txt", runtime_text)
        failures.extend(runtime_failures)

        file_text, file_failures = file_contract(args.serial, candidate)
        write(out_dir / "runtime_file_contract.txt", file_text)
        failures.extend(file_failures)

        strict_before = strict_boot_log(args.serial)
        write(out_dir / "strict_current_boot_before.txt", strict_before)
        if strict_before.strip():
            failures.append(f"strict_current_boot_before:{len(strict_before.splitlines())}")

        baseline = take_sample(args.serial, sample_index, "preflight")
        sample_index += 1
        all_samples.append(baseline)
        save_sample(out_dir, baseline)
        if baseline.boot_id != args.expected_boot_id:
            failures.append(f"expected_boot_id:{baseline.boot_id}:{args.expected_boot_id}")
        if baseline.provider_pid != args.expected_provider_pid:
            failures.append(
                f"expected_provider_pid:{baseline.provider_pid}:{args.expected_provider_pid}"
            )
        if baseline.cameraserver_pid != args.expected_cameraserver_pid:
            failures.append(
                "expected_cameraserver_pid:"
                f"{baseline.cameraserver_pid}:{args.expected_cameraserver_pid}"
            )
        failures.extend(
            validate_contract(
                baseline,
                baseline,
                args.expected_caps,
                require_idle=True,
            )
        )
        for _ in range(2):
            time.sleep(1)
            sample = take_sample(args.serial, sample_index, "preflight")
            sample_index += 1
            all_samples.append(sample)
            save_sample(out_dir, sample)
            failures.extend(
                validate_contract(
                    sample,
                    baseline,
                    args.expected_caps,
                    require_idle=True,
                )
            )
        if failures:
            raise DiagnosticError("preflight_gate_failed")

        media_before = list_camera_files(args.serial)
        write(out_dir / "dcim_camera_before.txt", media_before)

        log_process, log_handle = start_continuous_logcat(
            args.serial,
            out_dir / "continuous_logcat_raw.txt",
            start_epoch,
        )
        mutation_started = True

        launch = adb_shell(
            args.serial,
            f"am start -a {STILL_IMAGE_ACTION} -n {APERTURE_ACTIVITY}",
            timeout=20,
        )
        launch_count += 1
        write(out_dir / "launch_1.txt", launch.stdout)
        if launch.returncode != 0:
            failures.append(f"launch_1_return:{launch.returncode}")
            raise DiagnosticError("launch_1_failed")

        first, sample_index, preview_failures = wait_for_preview(
            args.serial,
            out_dir,
            baseline,
            sample_index,
            "first_preview",
            args.expected_caps,
        )
        failures.extend(preview_failures)
        if first is None or preview_failures:
            raise DiagnosticError("first_preview_gate_failed")
        all_samples.append(first)
        old_app_pid = first.app_pid

        first_ready_monotonic = first.monotonic
        time.sleep(max(args.first_preview_dwell_seconds, 5))
        first_dwell = take_sample(args.serial, sample_index, "first_preview_dwell")
        sample_index += 1
        all_samples.append(first_dwell)
        save_sample(out_dir, first_dwell)
        failures.extend(
            validate_contract(
                first_dwell,
                baseline,
                args.expected_caps,
                require_preview=True,
            )
        )
        if first_dwell.app_pid != old_app_pid:
            failures.append(f"first_preview_app_pid_changed:{first_dwell.app_pid}:{old_app_pid}")
        if first_dwell.monotonic - first_ready_monotonic < 5.0:
            failures.append("first_preview_dwell_under_5_seconds")
        first_preview_cpu = cpu_percent(first, first_dwell)
        if first_preview_cpu is None:
            failures.append("first_preview_cpu_measurement_missing")
        if failures:
            raise DiagnosticError("first_preview_dwell_gate_failed")

        force_stop = adb_shell(args.serial, f"am force-stop {APERTURE_PACKAGE}", timeout=15)
        force_stop_count += 1
        write(out_dir / "force_stop_1.txt", force_stop.stdout)
        if force_stop.returncode != 0:
            failures.append(f"force_stop_return:{force_stop.returncode}")
            raise DiagnosticError("force_stop_failed")

        time.sleep(0.35)
        launch = adb_shell(
            args.serial,
            f"am start -a {STILL_IMAGE_ACTION} -n {APERTURE_ACTIVITY}",
            timeout=20,
        )
        launch_count += 1
        write(out_dir / "launch_2.txt", launch.stdout)
        if launch.returncode != 0:
            failures.append(f"launch_2_return:{launch.returncode}")
            raise DiagnosticError("launch_2_failed")

        second, sample_index, preview_failures = wait_for_preview(
            args.serial,
            out_dir,
            baseline,
            sample_index,
            "reconnect_preview",
            args.expected_caps,
            expected_app_pid_not=old_app_pid,
        )
        failures.extend(preview_failures)
        if second is None or preview_failures:
            raise DiagnosticError("reconnect_preview_gate_failed")
        all_samples.append(second)
        new_app_pid = second.app_pid

        time.sleep(1)
        reconnect_confirm = take_sample(args.serial, sample_index, "reconnect_confirm")
        sample_index += 1
        all_samples.append(reconnect_confirm)
        save_sample(out_dir, reconnect_confirm)
        failures.extend(
            validate_contract(
                reconnect_confirm,
                baseline,
                args.expected_caps,
                require_preview=True,
            )
        )
        if reconnect_confirm.app_pid != new_app_pid:
            failures.append(
                f"reconnect_app_pid_changed:{reconnect_confirm.app_pid}:{new_app_pid}"
            )
        if failures:
            raise DiagnosticError("reconnect_confirm_gate_failed")

        previous = reconnect_confirm
        watch_deadline = time.monotonic() + max(args.trigger_watch_seconds, 20)
        while time.monotonic() < watch_deadline:
            time.sleep(1)
            sample = take_sample(args.serial, sample_index, "trigger_watch")
            sample_index += 1
            all_samples.append(sample)
            save_sample(out_dir, sample)
            sample_failures = validate_contract(
                sample,
                baseline,
                args.expected_caps,
                require_preview=True,
            )
            if sample.app_pid != new_app_pid:
                sample_failures.append(
                    f"trigger_watch_app_pid_changed:{sample.app_pid}:{new_app_pid}"
                )
            value = cpu_percent(previous, sample)
            if value is None:
                sample_failures.append("trigger_watch_cpu_measurement_missing")
            else:
                active_cpu.append(value)
            failures.extend(sample_failures)
            if sample_failures:
                raise DiagnosticError("trigger_watch_gate_failed")
            previous = sample

        guarded = all(
            (
                photo_preview_healthy(previous.camera_dump),
                APERTURE_PACKAGE in previous.focus,
                previous.app_pid == new_app_pid,
            )
        )
        if not guarded:
            failures.append("guarded_back_precondition_failed")
            raise DiagnosticError("guarded_back_blocked")
        back = adb_shell(args.serial, "input keyevent KEYCODE_BACK", timeout=15)
        back_count += 1
        write(out_dir / "guarded_back_1.txt", back.stdout)
        if back.returncode != 0:
            failures.append(f"guarded_back_return:{back.returncode}")
            raise DiagnosticError("guarded_back_failed")

        idle_streak = 0
        previous = all_samples[-1]
        idle_settle_deadline = time.monotonic() + 10
        while time.monotonic() < idle_settle_deadline:
            time.sleep(1)
            sample = take_sample(args.serial, sample_index, "idle_settle")
            sample_index += 1
            all_samples.append(sample)
            save_sample(out_dir, sample)
            sample_failures = validate_contract(
                sample,
                baseline,
                args.expected_caps,
            )
            failures.extend(sample_failures)
            if sample_failures:
                raise DiagnosticError("idle_settle_contract_failed")
            previous = sample
            if camera_idle(sample.camera_dump):
                idle_streak = 1
                break
        if not idle_streak:
            failures.append("idle_settle_timeout")
            raise DiagnosticError("idle_settle_timeout")

        idle_deadline = time.monotonic() + max(args.idle_watch_seconds, 30)
        while time.monotonic() < idle_deadline:
            time.sleep(1)
            sample = take_sample(args.serial, sample_index, "idle_watch")
            sample_index += 1
            all_samples.append(sample)
            save_sample(out_dir, sample)
            sample_failures = validate_contract(
                sample,
                baseline,
                args.expected_caps,
                require_idle=True,
            )
            value = cpu_percent(previous, sample)
            if value is None:
                sample_failures.append("idle_watch_cpu_measurement_missing")
            else:
                idle_cpu.append(value)
            idle_streak = idle_streak + 1 if camera_idle(sample.camera_dump) else 0
            failures.extend(sample_failures)
            if sample_failures:
                raise DiagnosticError("idle_watch_gate_failed")
            previous = sample

        if idle_streak < 3:
            failures.append(f"idle_stable_samples:{idle_streak}")
        idle_average = sum(idle_cpu) / len(idle_cpu) if idle_cpu else None
        if idle_average is None:
            failures.append("idle_average_cpu_missing")
        elif idle_average > 3.0:
            failures.append(f"idle_average_cpu_high:{idle_average:.2f}")
        for start in range(max(0, len(idle_cpu) - 4)):
            window = idle_cpu[start : start + 5]
            if len(window) == 5 and sum(window) / 5 > 10.0:
                failures.append(
                    f"idle_five_sample_cpu_high:{start}:{sum(window) / 5:.2f}"
                )
                break
        if failures:
            raise DiagnosticError("idle_postcheck_failed")

        media_after = list_camera_files(args.serial)
        write(out_dir / "dcim_camera_after.txt", media_after)
        if media_after != media_before:
            failures.append("dcim_camera_listing_changed_without_shutter")
            raise DiagnosticError("unexpected_media_change")

        classification = "pass"
    except DiagnosticError as exc:
        if mutation_started and failures:
            classification = "device_fail"
        elif mutation_started:
            failures.append(f"unexpected_diagnostic_error:{exc}")
            try:
                liveness, report = confirm_post_exception_liveness(args.serial, baseline)
            except (OSError, subprocess.TimeoutExpired, ValueError) as liveness_exc:
                liveness = False
                report = f"liveness_confirmed=false\nprobe_exception={type(liveness_exc).__name__}:{liveness_exc}"
            write(out_dir / "post_exception_liveness.env", report)
            classification = unexpected_failure_classification(True, liveness)
        elif str(exc) == "preflight_gate_failed":
            classification = "preflight_blocked"
        else:
            failures.append(f"host_error:{exc}")
            classification = "host_error"
    except (OSError, subprocess.TimeoutExpired, ValueError) as exc:
        failures.append(f"host_exception:{type(exc).__name__}:{exc}")
        try:
            liveness, report = confirm_post_exception_liveness(args.serial, baseline)
        except (OSError, subprocess.TimeoutExpired, ValueError) as liveness_exc:
            liveness = False
            report = f"liveness_confirmed=false\nprobe_exception={type(liveness_exc).__name__}:{liveness_exc}"
        write(out_dir / "post_exception_liveness.env", report)
        classification = unexpected_failure_classification(mutation_started, liveness)
    finally:
        stop_continuous_logcat(log_process, log_handle)

    raw_log_path = out_dir / "continuous_logcat_raw.txt"
    strict_lines: list[str] = []
    pipe_lines: list[str] = []
    max_pipe_five_seconds = 0
    max_identical_pipe = 0
    if raw_log_path.exists():
        raw_log = raw_log_path.read_text(encoding="utf-8", errors="replace")
        strict_lines, pipe_lines, max_pipe_five_seconds, max_identical_pipe = log_findings(raw_log)
        write(out_dir / "continuous_strict_camera_lines.txt", "\n".join(strict_lines))
        write(out_dir / "continuous_provider_pipe_lines.txt", "\n".join(pipe_lines))
        if strict_lines:
            failures.append(f"continuous_strict_camera_lines:{len(strict_lines)}")
        if max_pipe_five_seconds > 50:
            failures.append(f"provider_pipe_lines_over_10_per_second_5s:{max_pipe_five_seconds}")
        if max_identical_pipe >= 20:
            failures.append(f"provider_pipe_identical_loop:{max_identical_pipe}")
        if strict_lines and mutation_started:
            classification = "device_fail"
        elif failures and mutation_started and classification == "pass":
            classification = "device_fail"

    if classification in ("device_fail", "host_error"):
        try:
            write(out_dir / "failure_nonroot_diagnostics.txt", failure_diagnostics(args.serial))
        except (OSError, subprocess.TimeoutExpired):
            pass

    failures = list(dict.fromkeys(failures))
    if classification == "pass" and failures:
        classification = "device_fail" if mutation_started else "preflight_blocked"
    active_average = sum(active_cpu) / len(active_cpu) if active_cpu else None
    idle_average = sum(idle_cpu) / len(idle_cpu) if idle_cpu else None
    summary = [
        "schema=tb321fu_camera_sigpipe_trigger_diagnostic_v1",
        f"artifact_dir={out_dir}",
        f"classification={classification}",
        f"failure_count={len(failures)}",
        f"mutation_started={str(mutation_started).lower()}",
        f"launch_count={launch_count}",
        f"force_stop_count={force_stop_count}",
        f"back_count={back_count}",
        f"shutter_count={shutter_count}",
        f"old_aperture_pid={old_app_pid or 'missing'}",
        f"new_aperture_pid={new_app_pid or 'missing'}",
        f"sample_count={len(all_samples)}",
        f"boot_id={baseline.boot_id if baseline else 'missing'}",
        f"provider_pid={baseline.provider_pid if baseline else 'missing'}",
        f"cameraserver_pid={baseline.cameraserver_pid if baseline else 'missing'}",
        f"first_preview_cpu_percent={first_preview_cpu:.2f}" if first_preview_cpu is not None else "first_preview_cpu_percent=missing",
        f"active_average_cpu_percent={active_average:.2f}" if active_average is not None else "active_average_cpu_percent=missing",
        f"idle_average_cpu_percent={idle_average:.2f}" if idle_average is not None else "idle_average_cpu_percent=missing",
        f"strict_log_count={len(strict_lines)}",
        f"provider_pipe_line_count={len(pipe_lines)}",
        f"provider_pipe_max_5s_count={max_pipe_five_seconds}",
        f"provider_pipe_max_identical_count={max_identical_pipe}",
        "failback_required=" + str(classification == "device_fail").lower(),
    ]
    summary.extend(f"failure={failure}" for failure in failures)
    write(out_dir / "summary.txt", "\n".join(summary))
    print("\n".join(summary))
    return {"pass": 0, "device_fail": 10, "preflight_blocked": 20}.get(classification, 1)


if __name__ == "__main__":
    raise SystemExit(main())
