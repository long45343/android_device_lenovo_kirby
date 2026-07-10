#!/usr/bin/env python3
"""Preflight a TB321FU system_a image candidate for the USB host-role guard."""

from __future__ import annotations

import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"
DEFAULT_MARKER = "INIT_USB_DIRECT_MODE_PERIPHERAL_SKIP_HOST"
DEFAULT_REQUIRED_SYSTEM_CORE_COMMIT = "011eba2d1"

PROTECTED_TOPOLOGY_TEXT_MARKERS = {
    "Android.bp": [
        "partition_name: \"pvmfw\"",
    ],
    "BoardConfig.mk": [
        "BOARD_PVMFWIMAGE_PARTITION_SIZE",
        "BOARD_PREBUILT_SYSTEM_DLKMIMAGE",
        "BOARD_PREBUILT_VENDOR_DLKMIMAGE",
        "BOARD_AVB_VBMETA_SYSTEM := system system_ext product pvmfw",
    ],
}

PROTECTED_TOPOLOGY_PREBUILTS = [
    "prebuilt/pvmfw_slot_a_ZUXOS_1.5.10.106.img",
    "prebuilt/system_dlkm_ROW_ZUI_16.1.10.147.img",
    "prebuilt/vendor_dlkm_ROW_ZUI_16.1.10.147.img",
]


@dataclass
class Check:
    name: str
    ok: bool
    detail: str


def run(cmd: list[str], *, timeout: int = 60, cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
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


def file_contains(path: Path, token: str) -> bool:
    needle = token.encode()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            if needle in chunk:
                return True
    return False


def tool_path(name: str) -> str:
    path = shutil.which(name)
    return path or ""


def git_info(root: Path, repo: str, out_dir: Path) -> tuple[str, str]:
    repo_path = root / repo
    head = run(["git", "-C", str(repo_path), "rev-parse", "--short", "HEAD"], timeout=20).stdout.strip()
    status = run(["git", "-C", str(repo_path), "status", "--short"], timeout=20).stdout
    write(out_dir / f"git_{repo.replace('/', '_')}_status.txt", status)
    write(out_dir / f"git_{repo.replace('/', '_')}_head.txt", head)
    return head, status


def git_commit_is_ancestor(root: Path, repo: str, commit: str) -> tuple[bool, str]:
    repo_path = root / repo
    proc = run(["git", "-C", str(repo_path), "merge-base", "--is-ancestor", commit, "HEAD"], timeout=20)
    if proc.returncode == 0:
        return True, f"{commit} is ancestor of HEAD"
    if proc.returncode == 1:
        return False, f"{commit} is not ancestor of HEAD"
    return False, f"merge-base rc={proc.returncode}: {proc.stdout.strip()}"


def status_paths(status: str) -> list[str]:
    paths: list[str] = []
    for line in status.splitlines():
        if len(line) < 4:
            continue
        path = line[3:]
        if " -> " in path:
            path = path.split(" -> ", 1)[1]
        paths.append(path)
    return paths


def non_doc_tool_dirty(status: str) -> list[str]:
    ignored_prefixes = ("documents/", "tools/")
    return [path for path in status_paths(status) if not path.startswith(ignored_prefixes)]


def protected_topology_hits(root: Path) -> list[str]:
    device_root = root / "device/lenovo/TB321FU"
    hits: list[str] = []
    for rel_path, markers in PROTECTED_TOPOLOGY_TEXT_MARKERS.items():
        path = device_root / rel_path
        if not path.exists():
            continue
        content = path.read_text(encoding="utf-8", errors="replace")
        for marker in markers:
            if marker in content:
                hits.append(f"{rel_path}: {marker}")
    for rel_path in PROTECTED_TOPOLOGY_PREBUILTS:
        if (device_root / rel_path).exists():
            hits.append(rel_path)
    return hits


def stat_line(path: Path) -> str:
    if not path.exists():
        return f"missing {path}"
    st = path.stat()
    return f"{path} size={st.st_size} mtime_ns={st.st_mtime_ns}"


def extract_init_from_system_image(system_img: Path, out_dir: Path) -> tuple[Path | None, str]:
    simg2img = tool_path("simg2img")
    debugfs = tool_path("debugfs")
    if not simg2img or not debugfs:
        return None, f"missing tools: simg2img={simg2img or 'missing'} debugfs={debugfs or 'missing'}"

    with tempfile.TemporaryDirectory(prefix="tb321fu_systemimg_") as tmp:
        tmpdir = Path(tmp)
        raw = tmpdir / "system.raw"
        proc = run([simg2img, str(system_img), str(raw)], timeout=180)
        write(out_dir / "simg2img.log", proc.stdout)
        if proc.returncode != 0:
            return None, f"simg2img failed rc={proc.returncode}"

        debugfs_ls = run([debugfs, "-R", "stat /system/bin/init", str(raw)], timeout=60)
        write(out_dir / "debugfs_stat_system_bin_init.txt", debugfs_ls.stdout)

        extracted_tmp = tmpdir / "init_from_system"
        dump = run([debugfs, "-R", f"dump /system/bin/init {extracted_tmp}", str(raw)], timeout=60)
        write(out_dir / "debugfs_dump_system_bin_init.txt", dump.stdout)
        if dump.returncode != 0 or not extracted_tmp.exists() or extracted_tmp.stat().st_size == 0:
            return None, f"debugfs dump failed rc={dump.returncode} size={extracted_tmp.stat().st_size if extracted_tmp.exists() else 'missing'}"

        extracted = out_dir / "system_image_init.bin"
        shutil.copyfile(extracted_tmp, extracted)
        return extracted, "ok"


def run_boot_chain_check(root: Path, out_dir: Path) -> Check:
    script = root / "tools/tb321fu/check_boot_chain.py"
    if not script.exists():
        return Check("boot_chain_check", False, f"missing {script}")
    proc = run(["python3", str(script), "--checks", "all"], timeout=120, cwd=root)
    write(out_dir / "boot_chain_check_all.txt", proc.stdout)
    summary = ""
    for line in proc.stdout.splitlines():
        if line.startswith("SUMMARY "):
            summary = line
    ok = proc.returncode == 0 and "failures=0" in summary and "warnings=0" in summary
    return Check("boot_chain_check", ok, summary or f"rc={proc.returncode}")


def capture_device_state(serial: str, out_dir: Path) -> None:
    write(out_dir / "adb_devices.txt", run(["adb", "devices", "-l"], timeout=10).stdout)
    state = run(["adb", "-s", serial, "get-state"], timeout=10).stdout
    write(out_dir / "adb_scoped_state.txt", state)
    if state.strip() != "device":
        return
    command = (
        "echo id=$(id); "
        "echo slot=$(getprop ro.boot.slot_suffix); "
        "echo boot_completed=$(getprop sys.boot_completed); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo service_adb_root=$(getprop service.adb.root); "
        "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
        "echo sys_usb_config=$(getprop sys.usb.config); "
        "echo sys_usb_state=$(getprop sys.usb.state)"
    )
    write(out_dir / "device_state.txt", run(["adb", "-s", serial, "shell", command], timeout=20).stdout)


def file_manifest(out_dir: Path) -> str:
    rows = ["sha256 size path"]
    for path in sorted(out_dir.rglob("*")):
        if path.is_file() and path.name != "file_manifest.txt":
            rows.append(f"{sha256(path)} {path.stat().st_size} {path.relative_to(out_dir)}")
    return "\n".join(rows) + "\n"


def summarize(out_dir: Path, checks: list[Check]) -> str:
    rows = [f"artifact={out_dir}", ""]
    failures = [c for c in checks if not c.ok]
    rows.append("## verdict")
    rows.append(f"flash_candidate_ready={int(not failures)}")
    rows.append(f"failure_count={len(failures)}")
    for check in checks:
        rows.append(f"{'PASS' if check.ok else 'FAIL'} {check.name}: {check.detail}")
    rows.append("")
    for name in [
        "image_inventory.txt",
        "git_system_core_status.txt",
        "git_device_lenovo_TB321FU_status.txt",
        "boot_chain_check_all.txt",
        "device_state.txt",
    ]:
        path = out_dir / name
        if not path.exists():
            continue
        rows.append(f"## {name}")
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        if name == "boot_chain_check_all.txt":
            lines = [line for line in lines if line.startswith("PASS ") or line.startswith("FAIL ") or line.startswith("SUMMARY ")]
        rows.extend(lines[:160])
        rows.append("")
    return "\n".join(rows) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.cwd())
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--system-image", type=Path, default=Path("out/target/product/TB321FU/system.img"))
    parser.add_argument("--built-init", type=Path, default=Path("out/target/product/TB321FU/system/bin/init"))
    parser.add_argument("--required-marker", default=DEFAULT_MARKER)
    parser.add_argument(
        "--required-system-core-commit",
        "--expected-system-core-commit",
        dest="required_system_core_commit",
        default=DEFAULT_REQUIRED_SYSTEM_CORE_COMMIT,
        help="Required system/core guard commit. It may be HEAD or an ancestor of later validated commits.",
    )
    parser.add_argument("--skip-boot-chain-check", action="store_true")
    parser.add_argument("--skip-device-state", action="store_true")
    args = parser.parse_args()

    root = args.root.resolve()
    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    system_img = (root / args.system_image).resolve() if not args.system_image.is_absolute() else args.system_image
    built_init = (root / args.built_init).resolve() if not args.built_init.is_absolute() else args.built_init

    checks: list[Check] = []
    write(out_dir / "host_date.txt", run(["date", "-Is"], timeout=5).stdout)
    write(
        out_dir / "tool_paths.txt",
        "\n".join(
            [
                f"simg2img={tool_path('simg2img')}",
                f"debugfs={tool_path('debugfs')}",
                f"adb={tool_path('adb')}",
                f"fastboot={tool_path('fastboot')}",
            ]
        )
        + "\n",
    )

    system_core_head, system_core_status = git_info(root, "system/core", out_dir)
    device_head, device_status = git_info(root, "device/lenovo/TB321FU", out_dir)
    required_ok, required_detail = git_commit_is_ancestor(
        root, "system/core", args.required_system_core_commit
    )
    checks.append(
        Check(
            "system_core_required_commit",
            required_ok,
            f"head={system_core_head} required={args.required_system_core_commit}: {required_detail}",
        )
    )
    checks.append(Check("system_core_clean", system_core_status.strip() == "", "clean" if not system_core_status.strip() else "dirty"))
    device_image_dirty = non_doc_tool_dirty(device_status)
    checks.append(
        Check(
            "device_repo_image_affecting_clean",
            not device_image_dirty,
            "clean" if not device_image_dirty else "dirty: " + ", ".join(device_image_dirty[:40]),
        )
    )
    topology_hits = protected_topology_hits(root)
    checks.append(
        Check(
            "protected_avb_dlkm_topology_absent",
            not topology_hits,
            "absent" if not topology_hits else "present: " + ", ".join(topology_hits[:40]),
        )
    )

    inv_lines = [
        stat_line(system_img),
        stat_line(built_init),
    ]
    write(out_dir / "image_inventory.txt", "\n".join(inv_lines) + "\n")
    checks.append(Check("system_image_exists", system_img.exists(), str(system_img)))
    checks.append(Check("built_init_exists", built_init.exists(), str(built_init)))

    if built_init.exists():
        built_hash = sha256(built_init)
        built_marker = file_contains(built_init, args.required_marker)
        write(out_dir / "built_init_hash_marker.txt", f"sha256={built_hash}\nmarker_present={int(built_marker)}\n")
        checks.append(Check("built_init_marker", built_marker, f"sha256={built_hash} marker={args.required_marker}"))
    else:
        built_hash = ""

    extracted: Path | None = None
    if system_img.exists():
        extracted, detail = extract_init_from_system_image(system_img, out_dir)
        checks.append(Check("system_image_init_extract", extracted is not None, detail))
        if extracted is not None:
            image_init_hash = sha256(extracted)
            image_marker = file_contains(extracted, args.required_marker)
            write(out_dir / "system_image_init_hash_marker.txt", f"sha256={image_init_hash}\nmarker_present={int(image_marker)}\n")
            checks.append(Check("system_image_init_marker", image_marker, f"sha256={image_init_hash} marker={args.required_marker}"))
            if built_hash:
                checks.append(Check("system_image_matches_built_init", image_init_hash == built_hash, f"image_init={image_init_hash} built_init={built_hash}"))

    if system_img.exists() and built_init.exists():
        checks.append(
            Check(
                "system_image_not_older_than_built_init",
                system_img.stat().st_mtime_ns >= built_init.stat().st_mtime_ns,
                f"system_img_mtime_ns={system_img.stat().st_mtime_ns} built_init_mtime_ns={built_init.stat().st_mtime_ns}",
            )
        )

    if not args.skip_boot_chain_check:
        checks.append(run_boot_chain_check(root, out_dir))
    if not args.skip_device_state:
        capture_device_state(args.serial, out_dir)

    write(out_dir / "summary.txt", summarize(out_dir, checks))
    write(out_dir / "file_manifest.txt", file_manifest(out_dir))
    print(out_dir)
    print((out_dir / "summary.txt").read_text(encoding="utf-8", errors="replace"))
    return 0 if all(c.ok for c in checks) else 2


if __name__ == "__main__":
    raise SystemExit(main())
