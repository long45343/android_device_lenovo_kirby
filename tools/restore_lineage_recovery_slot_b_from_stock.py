#!/usr/bin/env python3
#
# SPDX-License-Identifier: Apache-2.0
#
# Restore slot b to a LineageOS Recovery boot chain, starting from a stock ROM
# baseline. This script intentionally leaves super/pvmfw flashed state alone and
# only rebuilds the slot-b static chain needed for recovery boot.

import argparse
import pathlib
import re
import shutil
import subprocess
import sys
import time
import zipfile


ROLLBACK_INDEX = "1762300800"
RECOVERY_VBMETA_FLAGS = "3"
RECOVERY_VBMETA_SIZE = "4096"
TOP_VBMETA_SIZE = "8192"

STOCK_ZIP_IMAGES = {
    "odm": "super_2.img",
    "pvmfw": "pvmfw.img",
    "product": "super_3.img",
    "system": "super_4.img",
    "system_dlkm": "super_5.img",
    "system_ext": "super_6.img",
    "vendor": "super_7.img",
    "vendor_dlkm": "super_8.img",
}


def die(message: str) -> None:
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


def repo_root_from_script() -> pathlib.Path:
    return pathlib.Path(__file__).resolve().parents[4]


def resolve_tool(preferred: pathlib.Path, fallback: str) -> pathlib.Path:
    if preferred.exists():
        return preferred
    resolved = shutil.which(fallback)
    if resolved is None:
        die(f"missing tool: {fallback}")
    return pathlib.Path(resolved)


def run(cmd, *, cwd=None, capture=True, timeout=None):
    proc = subprocess.run(
        [str(arg) for arg in cmd],
        cwd=cwd,
        check=True,
        text=True,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.STDOUT if capture else None,
        timeout=timeout,
    )
    return proc.stdout if capture else ""


def fastboot_getvar(fastboot: pathlib.Path, serial: str, name: str) -> str:
    out = run([fastboot, "-s", serial, "getvar", name])
    match = re.search(rf"{re.escape(name)}:\s*(.+)", out)
    if not match:
        die(f"could not parse fastboot getvar {name!r}:\n{out}")
    return match.group(1).strip()


def adb_shell(adb: pathlib.Path, serial: str, *args: str) -> str:
    return run([adb, "-s", serial, "shell", *args], timeout=15)


def extract_zip_member(zf: zipfile.ZipFile, member: str, out_path: pathlib.Path) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with zf.open(member) as src, out_path.open("wb") as dst:
        shutil.copyfileobj(src, dst)


def resolve_stock_zip_members(zf: zipfile.ZipFile) -> dict[str, str]:
    members = zf.namelist()
    resolved = {}
    for partition, image_name in STOCK_ZIP_IMAGES.items():
        suffix = f"/image/{image_name}"
        matches = [member for member in members if member.endswith(suffix)]
        if len(matches) != 1:
            die(
                f"expected exactly one zip member ending with {suffix!r}, found {len(matches)}"
            )
        resolved[partition] = matches[0]
    return resolved


def ensure_exists(path: pathlib.Path) -> pathlib.Path:
    if not path.exists():
        die(f"missing required file: {path}")
    return path


def parse_partition_name(info_text: str) -> str:
    match = re.search(r"Partition Name:\s+([A-Za-z0-9_]+)", info_text)
    if not match:
        die(f"could not find partition name in avbtool output:\n{info_text}")
    return match.group(1)


def verify_stock_descriptor_images(avbtool: pathlib.Path, extracted: dict[str, pathlib.Path]) -> None:
    for partition in (
        "odm",
        "product",
        "system",
        "system_dlkm",
        "system_ext",
        "vendor",
        "vendor_dlkm",
        "pvmfw",
    ):
        info = run([avbtool, "info_image", "--image", extracted[partition]])
        actual = parse_partition_name(info)
        if actual != partition:
            die(
                f"stock zip mapping mismatch for {partition}: expected {partition}, got {actual}"
            )


def copy_lineage_inputs(product_out: pathlib.Path, bundle_dir: pathlib.Path) -> dict[str, pathlib.Path]:
    copies = {
        "boot": product_out / "boot.img",
        "dtbo": product_out / "dtbo.img",
        "init_boot": product_out / "init_boot.img",
        "recovery": product_out / "recovery.img",
        "vendor_boot": product_out / "vendor_boot.img",
    }
    out = {}
    for name, src in copies.items():
        ensure_exists(src)
        dst_name = f"{name}-lineage-slot-b.img"
        dst = bundle_dir / dst_name
        shutil.copy2(src, dst)
        out[name] = dst
    return out


def generate_public_key(avbtool: pathlib.Path, pem: pathlib.Path, out_path: pathlib.Path) -> pathlib.Path:
    run([avbtool, "extract_public_key", "--key", pem, "--output", out_path], capture=False)
    return out_path


def generate_recovery_vbmeta_system(
    avbtool: pathlib.Path,
    key_pem: pathlib.Path,
    algorithm: str,
    stock_images: dict[str, pathlib.Path],
    out_path: pathlib.Path,
) -> pathlib.Path:
    cmd = [
        avbtool,
        "make_vbmeta_image",
        "--output",
        out_path,
        "--algorithm",
        algorithm,
        "--key",
        key_pem,
        "--rollback_index",
        ROLLBACK_INDEX,
        "--rollback_index_location",
        "2",
        "--flags",
        RECOVERY_VBMETA_FLAGS,
        "--padding_size",
        RECOVERY_VBMETA_SIZE,
    ]
    for partition in ("product", "system", "system_ext", "pvmfw"):
        cmd.extend(["--include_descriptors_from_image", stock_images[partition]])
    run(cmd, capture=False)
    return out_path


def generate_top_vbmeta(
    avbtool: pathlib.Path,
    key_pem: pathlib.Path,
    chain_pubkey: pathlib.Path,
    vbmeta_system_pubkey: pathlib.Path,
    lineage_images: dict[str, pathlib.Path],
    stock_images: dict[str, pathlib.Path],
    out_path: pathlib.Path,
) -> pathlib.Path:
    cmd = [
        avbtool,
        "make_vbmeta_image",
        "--output",
        out_path,
        "--algorithm",
        "SHA256_RSA4096",
        "--key",
        key_pem,
        "--rollback_index",
        "0",
        "--rollback_index_location",
        "0",
        "--flags",
        "0",
        "--padding_size",
        TOP_VBMETA_SIZE,
        "--chain_partition",
        f"boot:3:{chain_pubkey}",
        "--chain_partition",
        f"recovery:1:{chain_pubkey}",
        "--chain_partition",
        f"vbmeta_system:2:{vbmeta_system_pubkey}",
        "--include_descriptors_from_image",
        stock_images["odm"],
        "--include_descriptors_from_image",
        lineage_images["dtbo"],
        "--include_descriptors_from_image",
        lineage_images["init_boot"],
        "--include_descriptors_from_image",
        stock_images["system_dlkm"],
        "--include_descriptors_from_image",
        lineage_images["vendor_boot"],
        "--include_descriptors_from_image",
        stock_images["vendor"],
        "--include_descriptors_from_image",
        stock_images["vendor_dlkm"],
    ]
    run(cmd, capture=False)
    return out_path


def verify_vbmeta(
    avbtool: pathlib.Path,
    vbmeta: pathlib.Path,
    expected_location: str,
    expected_flags: str,
) -> None:
    info = run([avbtool, "info_image", "--image", vbmeta])
    if f"Rollback Index Location:  {expected_location}" not in info:
        die(f"unexpected rollback location for {vbmeta}:\n{info}")
    if f"Flags:                    {expected_flags}" not in info:
        die(f"unexpected flags for {vbmeta}:\n{info}")


def flash_partition(fastboot: pathlib.Path, serial: str, partition: str, image: pathlib.Path) -> None:
    run([fastboot, "-s", serial, "flash", partition, image], capture=False)


def wait_for_lineage_recovery(adb: pathlib.Path, serial: str, deadline_seconds: int) -> None:
    deadline = time.time() + deadline_seconds
    last_error = ""
    while time.time() < deadline:
        try:
            state = run([adb, "-s", serial, "get-state"], timeout=10).strip()
            if state == "device":
                bootmode = adb_shell(adb, serial, "getprop", "ro.bootmode").strip()
                if bootmode == "recovery":
                    recovery_id = adb_shell(adb, serial, "getprop", "ro.lineage.version").strip()
                    if recovery_id:
                        return
                    product = adb_shell(adb, serial, "getprop", "ro.product.device").strip()
                    if product == "TB321FU":
                        return
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
            last_error = str(exc)
        time.sleep(2)
    detail = f" last_error={last_error}" if last_error else ""
    die(f"Lineage Recovery did not come online on {serial}.{detail}")


def main() -> int:
    repo_root = repo_root_from_script()
    default_product_out = repo_root / "out/target/product/TB321FU"
    default_bundle_dir = default_product_out / "slot-b-lineage-recovery-restore"
    default_stock_zip = pathlib.Path(
        repo_root / "stock_rom/TB321FU_ZUI_16.1.11.187_UNOFFICAL.zip"
    )

    parser = argparse.ArgumentParser()
    parser.add_argument("--serial", required=True)
    parser.add_argument("--product-out", default=str(default_product_out))
    parser.add_argument("--stock-zip", default=str(default_stock_zip))
    parser.add_argument("--bundle-dir", default=str(default_bundle_dir))
    parser.add_argument("--prepare-only", action="store_true")
    parser.add_argument("--recovery-wait-seconds", type=int, default=90)
    args = parser.parse_args()

    product_out = pathlib.Path(args.product_out).resolve()
    stock_zip = pathlib.Path(args.stock_zip).resolve()
    bundle_dir = pathlib.Path(args.bundle_dir).resolve()

    ensure_exists(stock_zip)
    ensure_exists(product_out / "recovery.img")

    host_tools = repo_root / "out/host/linux-x86/bin"
    avbtool = resolve_tool(host_tools / "avbtool", "avbtool")
    fastboot = resolve_tool(host_tools / "fastboot", "fastboot")
    adb = resolve_tool(host_tools / "adb", "adb")

    testkey_4096 = ensure_exists(repo_root / "external/avb/test/data/testkey_rsa4096.pem")
    testkey_2048 = ensure_exists(repo_root / "external/avb/test/data/testkey_rsa2048.pem")

    bundle_dir.mkdir(parents=True, exist_ok=True)
    stock_dir = bundle_dir / "stock-descriptor-images"
    stock_dir.mkdir(parents=True, exist_ok=True)

    with zipfile.ZipFile(stock_zip) as zf:
        stock_zip_members = resolve_stock_zip_members(zf)
        extracted = {}
        for name, member in stock_zip_members.items():
            out_path = stock_dir / pathlib.Path(member).name
            extract_zip_member(zf, member, out_path)
            extracted[name] = out_path

    verify_stock_descriptor_images(avbtool, extracted)
    lineage_images = copy_lineage_inputs(product_out, bundle_dir)

    chain_pubkey = generate_public_key(
        avbtool, testkey_4096, bundle_dir / "testkey_rsa4096.avbpubkey"
    )
    vbmeta_system_pubkey = generate_public_key(
        avbtool, testkey_2048, bundle_dir / "testkey_rsa2048.avbpubkey"
    )

    vbmeta_system_out = bundle_dir / "vbmeta_system_recovery_disabled.img"
    generate_recovery_vbmeta_system(
        avbtool,
        testkey_2048,
        "SHA256_RSA2048",
        extracted,
        vbmeta_system_out,
    )
    verify_vbmeta(avbtool, vbmeta_system_out, expected_location="2", expected_flags="3")

    vbmeta_out = bundle_dir / "vbmeta_recovery_slot_b.img"
    generate_top_vbmeta(
        avbtool,
        testkey_4096,
        chain_pubkey,
        vbmeta_system_pubkey,
        lineage_images,
        extracted,
        vbmeta_out,
    )
    verify_vbmeta(avbtool, vbmeta_out, expected_location="0", expected_flags="0")

    print(f"Prepared bundle in: {bundle_dir}")
    if args.prepare_only:
        return 0

    fastboot_serials = run([fastboot, "devices"]).splitlines()
    if not any(line.split()[:1] == [args.serial] for line in fastboot_serials):
        die(f"device {args.serial} is not visible in fastboot")

    current_slot = fastboot_getvar(fastboot, args.serial, "current-slot")
    if current_slot != "a":
        run([fastboot, "-s", args.serial, "set_active", "a"], capture=False)
        current_slot = fastboot_getvar(fastboot, args.serial, "current-slot")
        if current_slot != "a":
            die(f"could not switch active slot to a, current slot is {current_slot}")

    flash_partition(fastboot, args.serial, "dtbo_b", lineage_images["dtbo"])
    flash_partition(fastboot, args.serial, "init_boot_b", lineage_images["init_boot"])
    flash_partition(fastboot, args.serial, "vendor_boot_b", lineage_images["vendor_boot"])
    flash_partition(fastboot, args.serial, "boot_b", lineage_images["boot"])
    flash_partition(fastboot, args.serial, "vbmeta_system_b", vbmeta_system_out)
    flash_partition(fastboot, args.serial, "recovery_b", lineage_images["recovery"])
    flash_partition(fastboot, args.serial, "vbmeta_b", vbmeta_out)

    run([fastboot, "-s", args.serial, "set_active", "b"], capture=False)
    if fastboot_getvar(fastboot, args.serial, "current-slot") != "b":
        die("slot b did not become active")
    if fastboot_getvar(fastboot, args.serial, "slot-unbootable:b") != "no":
        die("slot b is marked unbootable immediately after flashing")

    run([fastboot, "-s", args.serial, "reboot", "recovery"], capture=False)
    wait_for_lineage_recovery(adb, args.serial, args.recovery_wait_seconds)
    print(f"Lineage Recovery is online on slot b for {args.serial}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
