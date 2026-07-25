#!/usr/bin/env python3
"""Run a TB321FU AudioTrack left/right/both speaker probe and collect evidence.

This is intentionally a foreground, audible probe. It plays a short stereo
AudioTrack tone through Android's normal media path, then captures AudioFlinger,
AudioPolicy, AWINIC, logcat, and thermal state around each playback mode.
"""

from __future__ import annotations

import argparse
import re
import shlex
import shutil
import subprocess
import sys
import time
import zipfile
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
DEFAULT_REMOTE_JAR = "/data/local/tmp/tb321fu_audioprobe.jar"
DEFAULT_REPO_ROOT = Path(__file__).resolve().parents[4]

AUDIO_PROBE_JAVA = r"""
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;

public class AudioProbe {
    private static short sample(double t, double freq, double amp) {
        double raw = Math.sin(2.0 * Math.PI * freq * t) * amp * 32767.0;
        return (short)Math.max(Short.MIN_VALUE, Math.min(Short.MAX_VALUE, raw));
    }

    public static void main(String[] args) throws Exception {
        String mode = args.length > 0 ? args[0] : "both";
        int seconds = args.length > 1 ? Integer.parseInt(args[1]) : 4;
        int rate = 48000;
        int frames = rate * seconds;
        short[] pcm = new short[frames * 2];
        for (int i = 0; i < frames; i++) {
            double t = i / (double) rate;
            short s = sample(t, 660.0, 0.25);
            short left = 0;
            short right = 0;
            if ("left".equals(mode)) {
                left = s;
            } else if ("right".equals(mode)) {
                right = s;
            } else {
                left = s;
                right = s;
            }
            pcm[i * 2] = left;
            pcm[i * 2 + 1] = right;
        }
        AudioFormat format = new AudioFormat.Builder()
                .setSampleRate(rate)
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                .build();
        AudioAttributes attrs = new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build();
        int min = AudioTrack.getMinBufferSize(
                rate,
                AudioFormat.CHANNEL_OUT_STEREO,
                AudioFormat.ENCODING_PCM_16BIT);
        AudioTrack track = new AudioTrack.Builder()
                .setAudioAttributes(attrs)
                .setAudioFormat(format)
                .setBufferSizeInBytes(Math.max(min, pcm.length * 2))
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build();
        System.out.println("mode=" + mode + " seconds=" + seconds + " state=" + track.getState()
                + " sampleRate=" + track.getSampleRate() + " channelCount=" + track.getChannelCount()
                + " bufferSize=" + track.getBufferSizeInFrames());
        track.play();
        int written = track.write(pcm, 0, pcm.length);
        System.out.println("written_samples=" + written + " playState=" + track.getPlayState());
        Thread.sleep(seconds * 1000L + 700L);
        track.stop();
        track.release();
        System.out.println("done mode=" + mode);
        System.exit(0);
    }
}
"""


def run(cmd: list[str], *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
        timeout=timeout,
        check=False,
    )


def write(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content if content.endswith("\n") else content + "\n", encoding="utf-8")


def append(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as f:
        f.write(content if content.endswith("\n") else content + "\n")


def quote_cmd(cmd: list[str]) -> str:
    return " ".join(shlex.quote(part) for part in cmd)


def record_proc(path: Path, cmd: list[str], proc: subprocess.CompletedProcess[str]) -> None:
    write(path, f"$ {quote_cmd(cmd)}\nreturncode={proc.returncode}\n\n{proc.stdout}")


def adb(serial: str, args: list[str], *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return run(["adb", "-s", serial, *args], timeout=timeout)


def adb_shell(serial: str, command: str, *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return adb(serial, ["shell", command], timeout=timeout)


def record_shell(out_dir: Path, name: str, serial: str, command: str, *, timeout: int = 30) -> str:
    proc = adb_shell(serial, command, timeout=timeout)
    write(out_dir / name, f"$ adb -s {serial} shell {command}\nreturncode={proc.returncode}\n\n{proc.stdout}")
    return proc.stdout


def find_framework_jar(repo_root: Path) -> Path:
    candidates = [
        repo_root / "out/soong/.intermediates/frameworks/base/framework/android_common/combined/framework.jar",
        repo_root / "out/soong/.intermediates/frameworks/base/framework/android_common/turbine-combined/framework.jar",
        repo_root / "out/soong/.intermediates/frameworks/base/framework-minus-apex/android_common/combined/framework.jar",
        repo_root / "out/soong/.intermediates/frameworks/base/framework-minus-apex-headers/android_common/turbine-combined/framework.jar",
    ]
    for candidate in candidates:
        if candidate.is_file():
            return candidate

    roots = [
        repo_root / "out/soong/.intermediates/frameworks/base/framework/android_common",
        repo_root / "out/soong/.intermediates/frameworks/base/framework-minus-apex/android_common",
        repo_root / "out/soong/.intermediates/frameworks/base/framework-minus-apex-headers/android_common",
    ]
    for root in roots:
        if not root.is_dir():
            continue
        for candidate in root.rglob("framework.jar"):
            if candidate.is_file():
                return candidate
    raise RuntimeError("could not find Android framework.jar under out/; build framework headers first")


def find_d8(repo_root: Path) -> Path:
    candidate = repo_root / "out/host/linux-x86/bin/d8"
    if candidate.is_file():
        return candidate
    found = shutil.which("d8")
    if found:
        return Path(found)
    raise RuntimeError("could not find d8; expected out/host/linux-x86/bin/d8")


def build_probe(repo_root: Path, out_dir: Path) -> Path:
    build_dir = out_dir / "build"
    classes_dir = build_dir / "classes"
    dex_dir = build_dir / "dex"
    source = build_dir / "AudioProbe.java"
    jar_path = build_dir / "audioprobe.jar"
    build_dir.mkdir(parents=True, exist_ok=True)
    classes_dir.mkdir(parents=True, exist_ok=True)
    dex_dir.mkdir(parents=True, exist_ok=True)
    write(source, AUDIO_PROBE_JAVA.strip() + "\n")

    framework_jar = find_framework_jar(repo_root)
    d8 = find_d8(repo_root)
    write(out_dir / "build_inputs.txt", f"framework_jar={framework_jar}\nd8={d8}\n")

    javac_cmd = [
        "javac",
        "-source",
        "8",
        "-target",
        "8",
        "-classpath",
        str(framework_jar),
        "-d",
        str(classes_dir),
        str(source),
    ]
    javac_proc = run(javac_cmd, timeout=60)
    record_proc(out_dir / "javac.txt", javac_cmd, javac_proc)
    if javac_proc.returncode != 0:
        raise RuntimeError("javac failed while building AudioProbe")

    d8_cmd = [
        str(d8),
        "--min-api",
        "35",
        "--output",
        str(dex_dir),
        str(classes_dir / "AudioProbe.class"),
    ]
    d8_proc = run(d8_cmd, timeout=60)
    record_proc(out_dir / "d8.txt", d8_cmd, d8_proc)
    if d8_proc.returncode != 0:
        raise RuntimeError("d8 failed while building AudioProbe")

    classes_dex = dex_dir / "classes.dex"
    if not classes_dex.is_file():
        raise RuntimeError("d8 did not produce classes.dex")
    with zipfile.ZipFile(jar_path, "w", compression=zipfile.ZIP_DEFLATED) as jar:
        jar.write(classes_dex, "classes.dex")
    return jar_path


def capture_host(out_dir: Path, serial: str) -> None:
    write(out_dir / "host_date.txt", run(["date", "-Is"], timeout=5).stdout)
    state = run(["adb", "-s", serial, "get-state"], timeout=10)
    serialno = run(["adb", "-s", serial, "get-serialno"], timeout=10)
    write(
        out_dir / "host_adb_target.txt",
        f"serial={serial}\nstate={state.stdout.strip()}\nserialno={serialno.stdout.strip()}\n",
    )


def capture_device_state(out_dir: Path, serial: str) -> None:
    state = adb(serial, ["get-state"], timeout=10)
    record_proc(out_dir / "adb_state.txt", ["adb", "-s", serial, "get-state"], state)
    if state.stdout.strip() != "device":
        raise RuntimeError(f"{serial} is not an adb device: {state.stdout.strip()!r}")
    record_shell(
        out_dir,
        "device_state.txt",
        serial,
        "echo device_date=$(date -Iseconds); "
        "echo id=$(id); "
        "echo slot=$(getprop ro.boot.slot_suffix); "
        "echo boot_completed=$(getprop sys.boot_completed); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo usb=$(getprop sys.usb.state); "
        "echo wifi_on=$(settings get global wifi_on); "
        "echo bluetooth_on=$(settings get global bluetooth_on); "
        "echo ucsi_legacy_dpdm=$(cat /sys/module/ucsi_glink/parameters/legacy_dpdm_gpio_switch_enabled 2>&1); "
        "cmd media_session volume --get 2>&1 | tail -n 12",
        timeout=20,
    )


def awinic_command() -> str:
    return r"""
echo device_date=$(date -Iseconds)
echo "===ucsi module==="
cat /sys/module/ucsi_glink/parameters/legacy_dpdm_gpio_switch_enabled 2>&1 || true
echo "===awinic i2c devices==="
for d in /sys/bus/i2c/drivers/aw882xx_smartpa/*-0034 /sys/bus/i2c/drivers/aw882xx_smartpa/*-0037; do
  [ -e "$d" ] || continue
  echo "===$d==="
  ls -l "$d" 2>&1
  for f in name modalias uevent reg rw dsp_fw_status dsp_f0 dsp_re voltage_offset; do
    [ -e "$d/$f" ] && echo "---$f---" && cat "$d/$f" 2>&1
  done
done
echo "===gpio focus==="
if [ -r /sys/kernel/debug/gpio ]; then
  cat /sys/kernel/debug/gpio 2>&1 | grep -Ei 'gpio-?120|gpio-?128|aw882|speaker|spk' || true
else
  ls -l /sys/kernel/debug/gpio 2>&1 || true
fi
"""


def audio_flinger_command() -> str:
    return (
        "dumpsys media.audio_flinger 2>&1 | "
        "grep -Ei 'Output thread|Channel count|Channel mask|Mixer channel|Output devices|"
        "AUDIO_DEVICE_OUT_SPEAKER|Frames written|Tracks|Track-|active|underrun|xrun|Patch' | "
        "head -700 || true"
    )


def audio_policy_command() -> str:
    return (
        "dumpsys media.audio_policy 2>&1 | "
        "grep -Ei 'Speaker|AUDIO_DEVICE_OUT_SPEAKER|Output MixPorts|primary output|"
        "channel masks|AUDIO_FORMAT|route|patch|volume' | head -500 || true"
    )


def thermal_command() -> str:
    return (
        "dumpsys thermalservice 2>&1 | head -120; "
        "echo '===top==='; top -b -n 1 -o PID,USER,PR,NI,%CPU,%MEM,ARGS -m 15 2>&1 | head -40"
    )


def logcat_focus_command() -> str:
    return (
        "logcat -d -v threadtime -t 1600 2>&1 | "
        "grep -iE 'AudioTrack|AudioFlinger|AudioPolicy|aw882|PAL_DEVICE_OUT_SPEAKER|"
        "TDM-LPAIF|audio_route|speaker|spk|underrun|xrun|fatal|crash|thermal' | tail -400 || true"
    )


def set_volume(out_dir: Path, serial: str, volume: int) -> str:
    before = record_shell(out_dir, "volume_before_set.txt", serial, "cmd media_session volume --get", timeout=20)
    record_shell(out_dir, "volume_set.txt", serial, f"cmd media_session volume --stream 3 --set {volume}", timeout=20)
    return before


def restore_volume(out_dir: Path, serial: str, before: str) -> None:
    match = re.findall(r"volume is (\d+) in range", before)
    if not match:
        write(out_dir / "volume_restore.txt", "could not parse previous stream volume\n")
        return
    previous = int(match[-1])
    record_shell(out_dir, "volume_restore.txt", serial, f"cmd media_session volume --stream 3 --set {previous}", timeout=20)


def push_probe(out_dir: Path, serial: str, jar_path: Path, remote_jar: str) -> None:
    proc = adb(serial, ["push", str(jar_path), remote_jar], timeout=30)
    record_proc(out_dir / "adb_push_probe.txt", ["adb", "-s", serial, "push", str(jar_path), remote_jar], proc)
    if proc.returncode != 0:
        raise RuntimeError("adb push of AudioProbe jar failed")


def derive_art_classpath(repo_root: Path, out_dir: Path, serial: str) -> dict[str, str]:
    product_out = repo_root / "out/target/product/kirby"
    derive_classpath = repo_root / "out/host/linux-x86/bin/derive_classpath"
    if not derive_classpath.is_file():
        raise RuntimeError(
            "missing host derive_classpath; build out/host/linux-x86/bin/derive_classpath first"
        )

    system_dir = product_out / "system"
    extracted_apex_dir = product_out / "apex"
    if not system_dir.is_dir() or not extracted_apex_dir.is_dir():
        raise RuntimeError(f"missing product classpath inputs under {product_out}")

    classpath_root = out_dir / "classpath_root"
    apex_root = classpath_root / "apex"
    apex_root.mkdir(parents=True, exist_ok=True)
    system_link = classpath_root / "system"
    if not system_link.exists() and not system_link.is_symlink():
        system_link.symlink_to(system_dir, target_is_directory=True)

    installed_apexes: set[str] = set()
    for partition in ("system", "system_ext", "product"):
        apex_dir = product_out / partition / "apex"
        if apex_dir.is_dir():
            installed_apexes.update(path.stem for path in apex_dir.glob("*.apex"))
    if not installed_apexes:
        raise RuntimeError(f"no installed APEX files found under {product_out}")

    linked_apexes = 0
    for module in sorted(installed_apexes):
        source = extracted_apex_dir / module
        link = apex_root / module
        if not source.is_dir():
            continue
        if not link.exists() and not link.is_symlink():
            link.symlink_to(source, target_is_directory=True)
        linked_apexes += 1

    sdk_proc = adb_shell(serial, "getprop ro.build.version.sdk", timeout=10)
    codename_proc = adb_shell(serial, "getprop ro.build.version.codename", timeout=10)
    sdk = sdk_proc.stdout.strip()
    codename = codename_proc.stdout.strip()
    if sdk_proc.returncode != 0 or not sdk.isdigit() or codename_proc.returncode != 0 or not codename:
        raise RuntimeError("could not determine device SDK/codename for classpath derivation")

    exports_path = out_dir / "classpath_exports.txt"
    cmd = [
        str(derive_classpath),
        f"--glob-pattern-prefix={classpath_root}",
        f"--override-device-sdk-version={sdk}",
        f"--override-device-codename={codename}",
        str(exports_path),
    ]
    proc = run(cmd, timeout=60)
    record_proc(out_dir / "derive_classpath.txt", cmd, proc)
    if proc.returncode != 0 or not exports_path.is_file():
        raise RuntimeError("host derive_classpath failed")

    exports: dict[str, str] = {}
    for line in exports_path.read_text(encoding="utf-8", errors="replace").splitlines():
        parts = line.split(maxsplit=2)
        if len(parts) == 3 and parts[0] == "export":
            exports[parts[1]] = parts[2]
    for required in ("BOOTCLASSPATH", "DEX2OATBOOTCLASSPATH"):
        if not exports.get(required):
            raise RuntimeError(f"derived classpath is missing {required}")

    write(
        out_dir / "art_runtime_env.txt",
        f"sdk={sdk}\n"
        f"codename={codename}\n"
        f"installed_apex_count={len(installed_apexes)}\n"
        f"linked_apex_count={linked_apexes}\n"
        f"bootclasspath_entries={len(exports['BOOTCLASSPATH'].split(':'))}\n"
        f"dex2oatbootclasspath_entries={len(exports['DEX2OATBOOTCLASSPATH'].split(':'))}\n",
    )
    return exports


def run_mode(
    out_dir: Path,
    serial: str,
    remote_jar: str,
    art_env: dict[str, str],
    mode: str,
    seconds: int,
    during_delay: float,
) -> None:
    mode_dir = out_dir / mode
    mode_dir.mkdir(parents=True, exist_ok=True)
    append(out_dir / "operator_timeline.txt", f"{time.strftime('%Y-%m-%dT%H:%M:%S%z')} start mode={mode}")
    record_shell(mode_dir, "awinic_before.txt", serial, awinic_command(), timeout=30)

    env_prefix = " ".join(
        f"{name}={shlex.quote(art_env[name])}"
        for name in ("BOOTCLASSPATH", "DEX2OATBOOTCLASSPATH")
    )
    shell_cmd = (
        f"{env_prefix} CLASSPATH={shlex.quote(remote_jar)} "
        f"/system/bin/app_process /system/bin AudioProbe {shlex.quote(mode)} {seconds}"
    )
    cmd = ["adb", "-s", serial, "shell", shell_cmd]
    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
    )
    time.sleep(during_delay)

    record_shell(mode_dir, "audio_flinger_during.txt", serial, audio_flinger_command(), timeout=30)
    record_shell(mode_dir, "audio_policy_during.txt", serial, audio_policy_command(), timeout=30)
    record_shell(mode_dir, "awinic_during.txt", serial, awinic_command(), timeout=30)
    record_shell(mode_dir, "thermal_during.txt", serial, thermal_command(), timeout=30)

    try:
        stdout, _ = proc.communicate(timeout=seconds + 15)
    except subprocess.TimeoutExpired:
        proc.kill()
        stdout, _ = proc.communicate(timeout=5)
        write(mode_dir / "audioprobe_output.txt", f"$ {quote_cmd(cmd)}\nreturncode=timeout\n\n{stdout}")
        raise RuntimeError(f"AudioProbe timed out in mode={mode}")

    write(mode_dir / "audioprobe_output.txt", f"$ {quote_cmd(cmd)}\nreturncode={proc.returncode}\n\n{stdout}")
    if proc.returncode != 0:
        raise RuntimeError(f"AudioProbe failed in mode={mode}")

    record_shell(mode_dir, "awinic_after.txt", serial, awinic_command(), timeout=30)
    record_shell(mode_dir, "logcat_focus_after.txt", serial, logcat_focus_command(), timeout=40)
    append(out_dir / "operator_timeline.txt", f"{time.strftime('%Y-%m-%dT%H:%M:%S%z')} done mode={mode}")


def grep_first(path: Path, pattern: str, limit: int) -> list[str]:
    if not path.exists():
        return []
    regex = re.compile(pattern, re.I)
    lines: list[str] = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if regex.search(line):
            lines.append(line.rstrip())
            if len(lines) >= limit:
                break
    return lines


def summarize(out_dir: Path, modes: list[str], seconds: int) -> str:
    lines = [
        f"artifact={out_dir}",
        f"modes={' '.join(modes)}",
        f"seconds_per_mode={seconds}",
        "",
        "## human observation boundary",
        "The audible order is the order above. Confirm which physical portrait speaker",
        "is audible for left, right, and both. This artifact alone does not prove",
        "physical stereo; it proves Android/AWINIC state during the audible test.",
        "",
        "## device_state",
    ]
    lines.extend((out_dir / "device_state.txt").read_text(encoding="utf-8", errors="replace").splitlines()[:80])
    lines.append("")

    for mode in modes:
        mode_dir = out_dir / mode
        lines.append(f"## {mode}")
        lines.extend(grep_first(mode_dir / "audioprobe_output.txt", r"mode=|written_samples|done mode|returncode", 20))
        lines.append("-- audio flinger --")
        lines.extend(grep_first(mode_dir / "audio_flinger_during.txt", r"AUDIO_DEVICE_OUT_SPEAKER|Channel mask|Mixer channel|Tracks|Track-|Frames written|active", 80))
        lines.append("-- awinic registers --")
        lines.extend(grep_first(mode_dir / "awinic_during.txt", r"0034|0037|reg:0x01=|reg:0x02=|dsp_|voltage_offset|legacy", 120))
        lines.append("-- thermal --")
        lines.extend((mode_dir / "thermal_during.txt").read_text(encoding="utf-8", errors="replace").splitlines()[:50])
        lines.append("")

    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument("--repo-root", type=Path, default=DEFAULT_REPO_ROOT)
    parser.add_argument("--remote-jar", default=DEFAULT_REMOTE_JAR)
    parser.add_argument("--seconds", type=int, default=5)
    parser.add_argument("--during-delay", type=float, default=1.0)
    parser.add_argument("--mode", action="append", choices=("left", "right", "both"))
    parser.add_argument("--volume", type=int, default=None, help="Temporarily set STREAM_MUSIC volume")
    parser.add_argument("--no-restore-volume", action="store_true")
    args = parser.parse_args()

    modes = args.mode or ["left", "right", "both"]
    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)

    previous_volume = None
    try:
        capture_host(out_dir, args.serial)
        capture_device_state(out_dir, args.serial)
        jar_path = build_probe(args.repo_root, out_dir)
        push_probe(out_dir, args.serial, jar_path, args.remote_jar)
        art_env = derive_art_classpath(args.repo_root, out_dir, args.serial)
        if args.volume is not None:
            previous_volume = set_volume(out_dir, args.serial, args.volume)
        for mode in modes:
            run_mode(
                out_dir,
                args.serial,
                args.remote_jar,
                art_env,
                mode,
                args.seconds,
                args.during_delay,
            )
        if previous_volume is not None and not args.no_restore_volume:
            restore_volume(out_dir, args.serial, previous_volume)
        write(out_dir / "summary.txt", summarize(out_dir, modes, args.seconds))
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        if previous_volume is not None and not args.no_restore_volume:
            try:
                restore_volume(out_dir, args.serial, previous_volume)
            except (OSError, RuntimeError, subprocess.TimeoutExpired):
                pass
        write(out_dir / "error.txt", f"{exc}\n")
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(out_dir)
    print((out_dir / "summary.txt").read_text(encoding="utf-8", errors="replace"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
