#!/usr/bin/env python3
#
# Repack TB321FU vendor_boot while removing selected paths from vendor_ramdisk00.

from __future__ import annotations

import argparse
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def run(cmd: list[str], *, cwd: Path | None = None, input_bytes: bytes | None = None) -> str:
    result = subprocess.run(
        cmd,
        cwd=cwd,
        input=input_bytes,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=True,
    )
    if result.stderr:
        sys.stderr.write(result.stderr.decode("utf-8", errors="replace"))
    return result.stdout.decode("utf-8", errors="replace")


def parse_avb_info(text: str) -> tuple[int, str, list[tuple[str, str]]]:
    partition_size: int | None = None
    salt: str | None = None
    props: list[tuple[str, str]] = []

    for raw_line in text.splitlines():
        line = raw_line.strip()
        if line.startswith("Image size:"):
            partition_size = int(line.split(":", 1)[1].strip().split()[0])
        elif line.startswith("Salt:"):
            salt = line.split(":", 1)[1].strip()
        elif line.startswith("Prop:"):
            key, value = line[len("Prop:") :].split("->", 1)
            props.append((key.strip(), value.strip().strip("'")))

    if partition_size is None or salt is None:
        raise ValueError("failed to parse AVB partition size or salt from avbtool info_image output")
    return partition_size, salt, props


def replace_mkbootimg_path(args: list[str], flag: str, new_value: str) -> list[str]:
    out: list[str] = []
    i = 0
    while i < len(args):
        out.append(args[i])
        if args[i] == flag:
            i += 1
            out.append(new_value)
        i += 1
    return out


def remove_path(path: Path) -> bool:
    if not path.exists() and not path.is_symlink():
        return False
    if path.is_dir() and not path.is_symlink():
        shutil.rmtree(path)
    else:
        path.unlink()
    return True


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Repack TB321FU vendor_boot.img after removing selected vendor ramdisk paths."
    )
    parser.add_argument("--input", required=True, type=Path, help="Input vendor_boot.img")
    parser.add_argument("--output", required=True, type=Path, help="Output vendor_boot.img")
    parser.add_argument(
        "--remove-path",
        action="append",
        default=[],
        help="Path inside vendor_ramdisk00 to remove",
    )
    parser.add_argument(
        "--drop-bootconfig",
        action="append",
        default=[],
        help="Remove bootconfig lines starting with this prefix, e.g. androidboot.console=",
    )
    parser.add_argument(
        "--drop-vendor-cmdline-token",
        action="append",
        default=[],
        help="Remove an exact token from vendor_cmdline, e.g. panic=5",
    )
    parser.add_argument(
        "--set-bootconfig",
        action="append",
        default=[],
        help="Set or replace a bootconfig entry, e.g. tb321fu.probe_crash=MAIN_ENTRY",
    )
    args = parser.parse_args()
    args.input = args.input.resolve()
    args.output = args.output.resolve()

    repo_root = Path(__file__).resolve().parents[4]
    unpack_bootimg = repo_root / "system/tools/mkbootimg/unpack_bootimg.py"
    host_bin = repo_root / "out/host/linux-x86/bin"
    mkbootimg = host_bin / "mkbootimg"
    avbtool = host_bin / "avbtool"
    mkbootfs = host_bin / "mkbootfs"
    lz4 = host_bin / "lz4"

    remove_paths = args.remove_path

    for path in (args.input, unpack_bootimg, mkbootimg, avbtool, mkbootfs, lz4):
        if not path.exists():
            raise FileNotFoundError(path)

    with tempfile.TemporaryDirectory(prefix="tb321fu_vendorboot_repack_") as tmp:
        tmpdir = Path(tmp)
        unpack_dir = tmpdir / "out"
        unpack_dir.mkdir()

        unpack_cmd = [
            sys.executable,
            str(unpack_bootimg),
            "--boot_img",
            str(args.input),
            "--out",
            str(unpack_dir),
            "--format=mkbootimg",
        ]
        mkbootimg_args = shlex.split(run(unpack_cmd, cwd=tmpdir).strip())

        avb_info = run([str(avbtool), "info_image", "--image", str(args.input)], cwd=repo_root)
        partition_size, salt, props = parse_avb_info(avb_info)

        ramdisk_dir = tmpdir / "vendor_ramdisk"
        ramdisk_dir.mkdir()
        ramdisk_fragment = unpack_dir / "vendor_ramdisk00"
        extract_cmd = (
            f"set -euo pipefail; "
            f"cd {shlex.quote(str(ramdisk_dir))} && "
            f"{shlex.quote(str(lz4))} -d -c {shlex.quote(str(ramdisk_fragment))} | "
            "cpio -i --quiet"
        )
        subprocess.run(["bash", "-lc", extract_cmd], check=True)

        removed: list[str] = []
        for rel in remove_paths:
            if remove_path(ramdisk_dir / rel):
                removed.append(rel)
        if remove_paths and not removed:
            raise FileNotFoundError(
                f"none of the requested paths were present in vendor ramdisk: {', '.join(remove_paths)}"
            )

        ramdisk_cpio = tmpdir / "vendor_ramdisk.cpio"
        ramdisk_lz4 = tmpdir / "vendor_ramdisk_stripped.lz4"
        ramdisk_cpio.write_bytes(subprocess.check_output([str(mkbootfs), str(ramdisk_dir)]))
        run([str(lz4), "-l", "-12", "--favor-decSpeed", "-f", str(ramdisk_cpio), str(ramdisk_lz4)], cwd=repo_root)

        bootconfig_path = unpack_dir / "bootconfig"
        if args.drop_bootconfig:
            bootconfig_lines = bootconfig_path.read_text(encoding="utf-8").splitlines()
            kept_lines = [
                line
                for line in bootconfig_lines
                if not any(line.startswith(prefix) for prefix in args.drop_bootconfig)
            ]
            if len(kept_lines) == len(bootconfig_lines):
                raise ValueError(
                    f"none of the requested bootconfig prefixes were present: {', '.join(args.drop_bootconfig)}"
                )
            bootconfig_path.write_text("\n".join(kept_lines) + "\n", encoding="utf-8")
        if args.set_bootconfig:
            bootconfig_lines = bootconfig_path.read_text(encoding="utf-8").splitlines()
            key_pattern = re.compile(r"^\s*([^=\s]+)\s*=")
            replacements: dict[str, str] = {}
            for entry in args.set_bootconfig:
                match = key_pattern.match(entry)
                if match is None:
                    raise ValueError(f"invalid bootconfig assignment: {entry}")
                replacements[match.group(1)] = entry

            filtered_lines: list[str] = []
            for line in bootconfig_lines:
                match = key_pattern.match(line)
                if match is not None and match.group(1) in replacements:
                    continue
                filtered_lines.append(line)
            filtered_lines.extend(replacements[key] for key in replacements)
            bootconfig_path.write_text("\n".join(filtered_lines) + "\n", encoding="utf-8")

        rel_fragment = os.path.relpath(ramdisk_lz4, tmpdir)
        mkbootimg_args = replace_mkbootimg_path(mkbootimg_args, "--vendor_ramdisk_fragment", rel_fragment)
        if args.drop_vendor_cmdline_token:
            if "--vendor_cmdline" not in mkbootimg_args:
                raise ValueError("mkbootimg args did not contain --vendor_cmdline")
            index = mkbootimg_args.index("--vendor_cmdline") + 1
            cmdline_tokens = mkbootimg_args[index].split()
            filtered_tokens = [token for token in cmdline_tokens if token not in args.drop_vendor_cmdline_token]
            if len(filtered_tokens) == len(cmdline_tokens):
                raise ValueError(
                    "none of the requested vendor_cmdline tokens were present: "
                    + ", ".join(args.drop_vendor_cmdline_token)
                )
            mkbootimg_args[index] = " ".join(filtered_tokens)
        build_cmd = [str(mkbootimg), "--vendor_boot", str(args.output)] + mkbootimg_args
        run(build_cmd, cwd=tmpdir)

        footer_cmd = [
            str(avbtool),
            "add_hash_footer",
            "--image",
            str(args.output),
            "--partition_name",
            "vendor_boot",
            "--partition_size",
            str(partition_size),
            "--algorithm",
            "NONE",
            "--salt",
            salt,
        ]
        for key, value in props:
            footer_cmd.extend(["--prop", f"{key}:{value}"])
        run(footer_cmd, cwd=repo_root)

        verify_dir = tmpdir / "verify"
        verify_dir.mkdir()
        run(
            [
                sys.executable,
                str(unpack_bootimg),
                "--boot_img",
                str(args.output),
                "--out",
                str(verify_dir),
            ],
            cwd=tmpdir,
        )
        verify_extract_cmd = (
            f"set -euo pipefail; "
            f"mkdir -p {shlex.quote(str(tmpdir / 'verify_ramdisk'))}; "
            f"cd {shlex.quote(str(tmpdir / 'verify_ramdisk'))} && "
            f"{shlex.quote(str(lz4))} -d -c {shlex.quote(str(verify_dir / 'vendor_ramdisk00'))} | "
            "cpio -i --quiet"
        )
        subprocess.run(["bash", "-lc", verify_extract_cmd], check=True)

        for rel in remove_paths:
            if (tmpdir / "verify_ramdisk" / rel).exists():
                raise RuntimeError(f"repacked vendor ramdisk still contains {rel}")

        if not (removed or args.drop_bootconfig or args.drop_vendor_cmdline_token or args.set_bootconfig):
            raise ValueError("no vendor_boot modifications were requested")

        changes: list[str] = []
        if removed:
            changes.append("removed " + ", ".join(removed))
        if args.drop_bootconfig:
            changes.append("dropped bootconfig " + ", ".join(args.drop_bootconfig))
        if args.drop_vendor_cmdline_token:
            changes.append("dropped cmdline " + ", ".join(args.drop_vendor_cmdline_token))
        if args.set_bootconfig:
            changes.append("set bootconfig " + ", ".join(args.set_bootconfig))
        print(f"repacked {args.output}: {'; '.join(changes)}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
