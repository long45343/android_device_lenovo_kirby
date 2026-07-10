#!/usr/bin/env python3
"""Prepare a reviewed AWINIC cold-probe boot-trace candidate artifact."""

from __future__ import annotations

import argparse
import difflib
import hashlib
import subprocess
import textwrap
from pathlib import Path


VENDOR_RC = Path("vendor/lenovo/TB321FU/proprietary/vendor/etc/init/hw/init.qti.kernel.rc")
VENDOR_BP = Path("vendor/lenovo/TB321FU/Android.bp")
VENDOR_MK = Path("vendor/lenovo/TB321FU/TB321FU-vendor.mk")
VENDOR_QTI_INIT_SHELL_TE = Path("device/lenovo/TB321FU/sepolicy/vendor/vendor_qti_init_shell.te")
SCRIPT_REL = Path("proprietary/vendor/bin/tb321fu_awinic_boot_trace.sh")


def run(cmd: list[str], *, timeout: int = 30, cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        timeout=timeout,
        cwd=cwd,
        check=False,
    )


def write(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content if content.endswith("\n") else content + "\n", encoding="utf-8")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def unified_diff(path: Path, old: str, new: str) -> str:
    return "".join(
        difflib.unified_diff(
            old.splitlines(keepends=True),
            new.splitlines(keepends=True),
            fromfile=f"a/{path}",
            tofile=f"b/{path}",
        )
    )


def render_script() -> str:
    return textwrap.dedent(
        r"""
        #!/vendor/bin/sh
        # Temporary TB321FU AWINIC cold-probe trace helper.
        # This script is intended for a short diagnostic vendor_a lane only.

        TRACE=

        log_kmsg() {
            echo "tb321fu_awtrace: $*" > /dev/kmsg 2>/dev/null || true
        }

        log() {
            log_kmsg "$*"
        }

        find_tracefs() {
            for d in /sys/kernel/tracing /sys/kernel/debug/tracing; do
                if [ -d "$d/events" ]; then
                    TRACE="$d"
                    return 0
                fi
            done
            return 1
        }

        write_file() {
            path="$1"
            value="$2"
            printf '%s\n' "$value" > "$path" 2>/dev/null
            rc=$?
            log "write rc=$rc path=$path value=$value"
            return $rc
        }

        append_file() {
            path="$1"
            value="$2"
            printf '%s\n' "$value" >> "$path" 2>/dev/null
            rc=$?
            log "append rc=$rc path=$path value=$value"
            return $rc
        }

        enable_if_present() {
            path="$1"
            if [ -e "$path" ]; then
                write_file "$path" 1
            else
                log "enable_missing path=$path"
            fi
        }

        read_compact() {
            cat "$1" 2>&1 | tr '\n' ';'
        }

        log_state_path() {
            reason="$1"
            path="$2"
            if [ -e "$path" ]; then
                log "state reason=$reason path=$path value=$(read_compact "$path")"
            else
                log "state_missing reason=$reason path=$path"
            fi
        }

        dump_state() {
            reason="$1"
            if [ -z "$TRACE" ]; then
                find_tracefs || {
                    log "dump_state_no_tracefs reason=$reason"
                    return 1
                }
            fi
            log "state reason=$reason tracefs=$TRACE"
            log_state_path "$reason" "$TRACE/tracing_on"
            log_state_path "$reason" "$TRACE/current_tracer"
            log_state_path "$reason" "$TRACE/buffer_size_kb"
            log_state_path "$reason" "$TRACE/buffer_total_size_kb"
            log_state_path "$reason" "$TRACE/kprobe_events"
            for f in \
                "$TRACE/events/gpio/gpio_value/filter" \
                "$TRACE/events/gpio/gpio_direction/filter" \
                "$TRACE/events/i2c/i2c_read/filter" \
                "$TRACE/events/i2c/i2c_write/filter" \
                "$TRACE/events/i2c/i2c_result/filter" \
                "$TRACE/events/gpio/gpio_value/enable" \
                "$TRACE/events/gpio/gpio_direction/enable" \
                "$TRACE/events/i2c/i2c_read/enable" \
                "$TRACE/events/i2c/i2c_write/enable" \
                "$TRACE/events/i2c/i2c_result/enable" \
                "$TRACE/events/module/module_load/enable" \
                "$TRACE/events/tb321fu_awboot/aw_i2c_probe/enable" \
                "$TRACE/events/tb321fu_awboot/aw_hw_reset/enable" \
                "$TRACE/events/tb321fu_awboot/aw_init/enable" \
                "$TRACE/events/tb321fu_awboot/aw_dev_parse_acf/enable" \
                "$TRACE/events/tb321fu_awboot/aw_device_init/enable" \
                "$TRACE/events/tb321fu_awboot/aw_device_stop/enable" \
                "$TRACE/events/tb321fu_awboot/aw_start_pa/enable" \
                "$TRACE/events/tb321fu_awboot/aw_hw_reset_ret/enable" \
                "$TRACE/events/tb321fu_awboot/gpiod_raw_set/enable" \
                "$TRACE/events/tb321fu_awboot/gpiod_direction_output/enable" \
                "$TRACE/events/tb321fu_awboot/gpiod_direction_output_raw/enable" \
                "$TRACE/events/tb321fu_awboot/devm_gpio_request/enable"; do
                log_state_path "$reason" "$f"
            done
            log "dump_state_done reason=$reason"
        }

        configure_start() {
            find_tracefs || {
                log "start_failed tracefs_missing"
                return 1
            }
            log "start tracefs=$TRACE"
            write_file "$TRACE/tracing_on" 0
            write_file "$TRACE/events/enable" 0
            write_file "$TRACE/kprobe_events" ""
            write_file "$TRACE/current_tracer" nop
            write_file "$TRACE/buffer_size_kb" 8192
            write_file "$TRACE/trace" ""

            # The TLMM gpiochip base maps local GPIO120/128 to global 359/367.
            # Keep both forms so the filter remains explicit in captured state.
            write_file "$TRACE/events/gpio/gpio_value/filter" "(gpio == 120) || (gpio == 128) || (gpio == 359) || (gpio == 367)"
            write_file "$TRACE/events/gpio/gpio_direction/filter" "(gpio == 120) || (gpio == 128) || (gpio == 359) || (gpio == 367)"
            write_file "$TRACE/events/i2c/i2c_read/filter" "((adapter_nr >= 3) && (adapter_nr <= 8)) && ((addr == 0x34) || (addr == 0x37))"
            write_file "$TRACE/events/i2c/i2c_write/filter" "((adapter_nr >= 3) && (adapter_nr <= 8)) && ((addr == 0x34) || (addr == 0x37))"
            write_file "$TRACE/events/i2c/i2c_result/filter" "(adapter_nr >= 3) && (adapter_nr <= 8)"

            append_file "$TRACE/kprobe_events" "p:tb321fu_awboot/aw_i2c_probe aw882xx_dlkm:aw882xx_i2c_probe"
            append_file "$TRACE/kprobe_events" "p:tb321fu_awboot/aw_hw_reset aw882xx_dlkm:aw882xx_hw_reset"
            append_file "$TRACE/kprobe_events" "p:tb321fu_awboot/aw_init aw882xx_dlkm:aw882xx_init"
            append_file "$TRACE/kprobe_events" "p:tb321fu_awboot/aw_dev_parse_acf aw882xx_dlkm:aw882xx_dev_parse_acf"
            append_file "$TRACE/kprobe_events" "p:tb321fu_awboot/aw_device_init aw882xx_dlkm:aw882xx_device_init"
            append_file "$TRACE/kprobe_events" "p:tb321fu_awboot/aw_device_stop aw882xx_dlkm:aw882xx_device_stop"
            append_file "$TRACE/kprobe_events" "p:tb321fu_awboot/aw_start_pa aw882xx_dlkm:aw882xx_start_pa"
            append_file "$TRACE/kprobe_events" "r:tb321fu_awboot/aw_hw_reset_ret aw882xx_dlkm:aw882xx_hw_reset retval=\$retval:s32"
            append_file "$TRACE/kprobe_events" "p:tb321fu_awboot/gpiod_raw_set gpiod_set_raw_value_cansleep desc=\$arg1:x64 value=\$arg2:s32 caller=%x30:symstr"
            append_file "$TRACE/kprobe_events" "p:tb321fu_awboot/gpiod_direction_output gpiod_direction_output desc=\$arg1:x64 value=\$arg2:s32 caller=%x30:symstr"
            append_file "$TRACE/kprobe_events" "p:tb321fu_awboot/gpiod_direction_output_raw gpiod_direction_output_raw desc=\$arg1:x64 value=\$arg2:s32 caller=%x30:symstr"
            append_file "$TRACE/kprobe_events" "p:tb321fu_awboot/devm_gpio_request devm_gpio_request_one dev=\$arg1:x64 gpio=\$arg2:u32 flags=\$arg3:x64 label=+0(\$arg4):string caller=%x30:symstr"

            write_file "$TRACE/events/gpio/gpio_value/enable" 1
            write_file "$TRACE/events/gpio/gpio_direction/enable" 1
            write_file "$TRACE/events/i2c/i2c_read/enable" 1
            write_file "$TRACE/events/i2c/i2c_write/enable" 1
            write_file "$TRACE/events/i2c/i2c_result/enable" 1
            enable_if_present "$TRACE/events/module/module_load/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/aw_i2c_probe/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/aw_hw_reset/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/aw_init/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/aw_dev_parse_acf/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/aw_device_init/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/aw_device_stop/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/aw_start_pa/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/aw_hw_reset_ret/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/gpiod_raw_set/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/gpiod_direction_output/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/gpiod_direction_output_raw/enable"
            enable_if_present "$TRACE/events/tb321fu_awboot/devm_gpio_request/enable"
            dump_state start
            write_file "$TRACE/tracing_on" 1
            write_file "$TRACE/trace_marker" "tb321fu_awtrace start"
            log "start_done"
        }

        stop_and_snapshot() {
            reason="$1"
            find_tracefs || {
                log "stop_failed tracefs_missing reason=$reason"
                return 1
            }
            write_file "$TRACE/trace_marker" "tb321fu_awtrace stop reason=$reason"
            write_file "$TRACE/tracing_on" 0
            dump_state "$reason"
            log "trace_capture_required reason=$reason path=$TRACE/trace"
            log "stop_done reason=$reason"
        }

        rearm_trace() {
            reason="$1"
            find_tracefs || {
                log "rearm_failed tracefs_missing reason=$reason"
                return 1
            }
            log_state_path "$reason-pre" "$TRACE/tracing_on"
            write_file "$TRACE/tracing_on" 1
            write_file "$TRACE/trace_marker" "tb321fu_awtrace rearm reason=$reason"
            log_state_path "$reason-post" "$TRACE/tracing_on"
            log "rearm_done reason=$reason"
        }

        checkpoint_state() {
            reason="$1"
            rearm_trace "$reason" || return 1
            dump_state "$reason"
            log "checkpoint_done reason=$reason"
        }

        cleanup_runtime() {
            find_tracefs || exit 0
            write_file "$TRACE/tracing_on" 0
            write_file "$TRACE/events/gpio/gpio_value/enable" 0
            write_file "$TRACE/events/gpio/gpio_direction/enable" 0
            write_file "$TRACE/events/i2c/i2c_read/enable" 0
            write_file "$TRACE/events/i2c/i2c_write/enable" 0
            write_file "$TRACE/events/i2c/i2c_result/enable" 0
            write_file "$TRACE/kprobe_events" ""
            log "cleanup_done"
        }

        case "$1" in
            start)
                configure_start
                ;;
            stop)
                stop_and_snapshot "${2:-manual}"
                ;;
            checkpoint)
                checkpoint_state "${2:-manual}"
                ;;
            rearm)
                rearm_trace "${2:-manual}"
                ;;
            cleanup)
                cleanup_runtime
                ;;
            *)
                log "usage start|rearm|checkpoint|stop|cleanup"
                exit 2
                ;;
        esac
        """
    ).lstrip()


def patch_vendor_rc(original: str) -> str:
    marker = "import /vendor/etc/init/hw/init.qti.kernel.test.rc\n"
    insert = textwrap.dedent(
        """\

        on early-init
            # Temporary TB321FU AWINIC cold-probe trace. This must run before
            # vendor module loading so deferred module kprobes catch probe-time
            # reset and I2C activity.
            exec u:r:vendor_qti_init_shell:s0 -- /vendor/bin/sh /vendor/bin/tb321fu_awinic_boot_trace.sh start

        on late-init && property:ro.boot.fastboot.boottrace=
            # frameworks/native atrace normally disables top-level tracing on
            # this trigger. Vendor rc is parsed later; re-arm immediately after.
            exec u:r:vendor_qti_init_shell:s0 -- /vendor/bin/sh /vendor/bin/tb321fu_awinic_boot_trace.sh rearm late-init-after-atrace

        on early-fs
            # Ordering fallback in case another late-init action runs afterward.
            exec u:r:vendor_qti_init_shell:s0 -- /vendor/bin/sh /vendor/bin/tb321fu_awinic_boot_trace.sh rearm early-fs

        on property:vendor.all.modules.ready=1
            # Keep tracing through the first audio HAL control enumeration. In
            # M8.135 the first 0x34 I2C -107 occurred after modules-ready.
            exec_background u:r:vendor_qti_init_shell:s0 -- /vendor/bin/sh /vendor/bin/tb321fu_awinic_boot_trace.sh checkpoint modules-ready

        on property:sys.boot_completed=1
            exec_background u:r:vendor_qti_init_shell:s0 -- /vendor/bin/sh /vendor/bin/tb321fu_awinic_boot_trace.sh stop boot-completed
        """
    )
    if insert.strip() in original:
        return original
    if marker not in original:
        raise RuntimeError(f"marker not found in {VENDOR_RC}")
    return original.replace(marker, marker + insert, 1)


def patch_android_bp(original: str) -> str:
    insert = textwrap.dedent(
        """\

        sh_binary {
            name: "tb321fu_awinic_boot_trace",
            owner: "lenovo",
            src: "proprietary/vendor/bin/tb321fu_awinic_boot_trace.sh",
            filename: "tb321fu_awinic_boot_trace.sh",
            soc_specific: true,
        }
        """
    )
    if 'name: "tb321fu_awinic_boot_trace"' in original:
        return original
    marker = '\nsh_binary {\n    name: "vendor_modprobe",\n'
    if marker not in original:
        raise RuntimeError(f"marker not found in {VENDOR_BP}")
    return original.replace(marker, insert + marker, 1)


def patch_vendor_mk(original: str) -> str:
    if "tb321fu_awinic_boot_trace" in original:
        return original
    marker = "    system_dlkm_modprobe \\\n    vendor_modprobe \\\n"
    replacement = "    system_dlkm_modprobe \\\n    tb321fu_awinic_boot_trace \\\n    vendor_modprobe \\\n"
    if marker not in original:
        raise RuntimeError(f"marker not found in {VENDOR_MK}")
    return original.replace(marker, replacement, 1)


def patch_vendor_qti_init_shell_te(original: str) -> str:
    insert = textwrap.dedent(
        """\

        userdebug_or_eng(`
          # Temporary TB321FU AWINIC cold-probe trace helper. Keep this tied to
          # the short diagnostic vendor_a lane generated by
          # tb321fu_awinic_boot_trace_prepare.py, then remove it with the lane.
          allow vendor_qti_init_shell kmsg_device:chr_file w_file_perms;
          allow vendor_qti_init_shell debugfs_tracing:dir r_dir_perms;
          allow vendor_qti_init_shell debugfs_tracing:file rw_file_perms;
          allow vendor_qti_init_shell debugfs_tracing_debug:dir r_dir_perms;
          allow vendor_qti_init_shell debugfs_tracing_debug:file rw_file_perms;
        ')
        """
    )
    if "Temporary TB321FU AWINIC cold-probe trace helper" in original:
        return original
    return original.rstrip() + "\n" + insert


def manifest(out_dir: Path) -> str:
    rows = ["sha256 size path"]
    for path in sorted(out_dir.rglob("*")):
        if path.is_file() and path.name != "file_manifest.txt":
            rows.append(f"{sha256(path)} {path.stat().st_size} {path.relative_to(out_dir)}")
    return "\n".join(rows) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.cwd())
    parser.add_argument("--artifact-dir", type=Path, required=True)
    args = parser.parse_args()

    root = args.root.resolve()
    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)

    write(out_dir / "host_date.txt", run(["date", "-Is"], timeout=5).stdout)

    script = render_script()
    write(out_dir / "candidate" / SCRIPT_REL, script)
    write(out_dir / "candidate" / "script_sha256.txt", sha256(out_dir / "candidate" / SCRIPT_REL))

    files = {
        VENDOR_RC: patch_vendor_rc((root / VENDOR_RC).read_text(encoding="utf-8", errors="replace")),
        VENDOR_BP: patch_android_bp((root / VENDOR_BP).read_text(encoding="utf-8", errors="replace")),
        VENDOR_MK: patch_vendor_mk((root / VENDOR_MK).read_text(encoding="utf-8", errors="replace")),
        VENDOR_QTI_INIT_SHELL_TE: patch_vendor_qti_init_shell_te(
            (root / VENDOR_QTI_INIT_SHELL_TE).read_text(encoding="utf-8", errors="replace")
        ),
    }

    for rel_path, new_text in files.items():
        old_text = (root / rel_path).read_text(encoding="utf-8", errors="replace")
        write(out_dir / "patches" / f"{rel_path.name}.patch", unified_diff(rel_path, old_text, new_text))

    summary = textwrap.dedent(
        f"""\
        artifact={out_dir}

        candidate_script=candidate/{SCRIPT_REL}
        patches=patches/

        boundary:
        - host-side preparation only
        - does not edit vendor source
        - does not build, flash, reboot, or run adb/fastboot
        - intended next use is a reviewed temporary vendor_a diagnostic lane

        design:
        - run blocking in early-init before vendor module loading
        - configure tracefs local GPIO120/GPIO128 and global GPIO359/GPIO367, I2C adapter 3-8 address 0x34/0x37, deferred AWINIC module kprobes, and preflighted reset-line gpiod/devm-gpio request kprobes
        - use >> for kprobe_events so events are appended
        - log every command rc to /dev/kmsg with tb321fu_awtrace prefix
        - use an 8192 KiB per-CPU trace buffer and retain start/checkpoint/stop markers in the trace itself
        - re-arm top-level tracing on late-init and early-fs after Android's normal atrace disable, with vendor.all.modules.ready=1 as a final checkpoint/re-arm
        - checkpoint state without stopping at vendor.all.modules.ready=1, then stop at sys.boot_completed=1 so the first later audio HAL 0x34 failure remains in the same trace
        - leave /sys/kernel/tracing/trace for immediate post-boot root ADB capture
        - include a temporary userdebug_or_eng sepolicy patch for the QTI init shell domain that runs the helper
        - do not write diagnostic files under /metadata
        """
    )
    write(out_dir / "summary.txt", summary)
    write(out_dir / "file_manifest.txt", manifest(out_dir))
    print(out_dir)
    print(summary)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
