#!/usr/bin/env python3
#
# SPDX-License-Identifier: Apache-2.0
#
# Build a reviewer bundle that keeps the stock TB321FU init_boot ramdisk layout
# and ancillary assets, but swaps in the currently built /init binary.

import argparse
import pathlib
import re
import shlex
import subprocess
import sys


def run(cmd, *, cwd=None, input_bytes=None, stdout=None):
    kwargs = {"cwd": cwd, "check": True}
    if input_bytes is not None:
        kwargs["input"] = input_bytes
    if stdout is not None:
        kwargs["stdout"] = stdout
    else:
        kwargs["stdout"] = subprocess.PIPE
        kwargs["stderr"] = subprocess.PIPE
    proc = subprocess.run(cmd, **kwargs)
    if stdout is None:
        return proc.stdout
    return b""


def align4(value):
    return (value + 3) & ~3


def parse_newc_entries(blob):
    offset = 0
    entries = []
    while True:
        header = blob[offset:offset + 110]
        if len(header) != 110 or header[:6] != b"070701":
            raise ValueError(f"bad newc header at offset {offset}")
        fields = []
        pos = 6
        for _ in range(13):
            fields.append(int(header[pos:pos + 8], 16))
            pos += 8
        (
            ino,
            mode,
            uid,
            gid,
            nlink,
            mtime,
            filesize,
            devmajor,
            devminor,
            rdevmajor,
            rdevminor,
            namesize,
            check,
        ) = fields
        name_start = offset + 110
        name_end = name_start + namesize
        name = blob[name_start:name_end - 1].decode("utf-8")
        data_start = align4(name_end)
        data_end = data_start + filesize
        data = blob[data_start:data_end]
        offset = align4(data_end)
        entries.append(
            {
                "ino": ino,
                "mode": mode,
                "uid": uid,
                "gid": gid,
                "nlink": nlink,
                "mtime": mtime,
                "filesize": filesize,
                "devmajor": devmajor,
                "devminor": devminor,
                "rdevmajor": rdevmajor,
                "rdevminor": rdevminor,
                "namesize": namesize,
                "check": check,
                "name": name,
                "data": data,
            }
        )
        if name == "TRAILER!!!":
            break
    return entries


def build_newc(entries):
    out = bytearray()
    for entry in entries:
        name_bytes = entry["name"].encode("utf-8") + b"\0"
        data = entry["data"]
        filesize = len(data)
        header = (
            "070701"
            f"{entry['ino']:08x}"
            f"{entry['mode']:08x}"
            f"{entry['uid']:08x}"
            f"{entry['gid']:08x}"
            f"{entry['nlink']:08x}"
            f"{entry['mtime']:08x}"
            f"{filesize:08x}"
            f"{entry['devmajor']:08x}"
            f"{entry['devminor']:08x}"
            f"{entry['rdevmajor']:08x}"
            f"{entry['rdevminor']:08x}"
            f"{len(name_bytes):08x}"
            "00000000"
        ).encode("ascii")
        out.extend(header)
        out.extend(name_bytes)
        out.extend(b"\0" * (align4(len(out)) - len(out)))
        out.extend(data)
        out.extend(b"\0" * (align4(len(out)) - len(out)))
    return bytes(out)


def replace_init(stock_ramdisk_lz4, current_init, output_ramdisk_lz4):
    stock_cpio = run(["lz4", "-dc", str(stock_ramdisk_lz4)])
    entries = parse_newc_entries(stock_cpio)
    init_bytes = current_init.read_bytes()
    replaced = False
    rewritten = []
    for entry in entries:
        if entry["name"] == "TRAILER!!!":
            continue
        if entry["name"] == "init":
            entry = dict(entry)
            entry["data"] = init_bytes
            replaced = True
        rewritten.append(entry)
    if not replaced:
        raise ValueError("stock ramdisk has no init entry")
    rewritten.append(
        {
            "ino": 0,
            "mode": 0,
            "uid": 0,
            "gid": 0,
            "nlink": 1,
            "mtime": 0,
            "filesize": 0,
            "devmajor": 0,
            "devminor": 0,
            "rdevmajor": 0,
            "rdevminor": 0,
            "namesize": len("TRAILER!!!") + 1,
            "check": 0,
            "name": "TRAILER!!!",
            "data": b"",
        }
    )
    new_cpio = build_newc(rewritten)
    run(
        ["lz4", "-l", "-12", "--favor-decSpeed", "-f", "-", str(output_ramdisk_lz4)],
        input_bytes=new_cpio,
        stdout=subprocess.DEVNULL,
    )


def parse_unpack_args(unpack_text):
    tokens = shlex.split(unpack_text.decode("utf-8").strip())
    values = {"--cmdline": ""}
    index = 0
    while index < len(tokens):
        token = tokens[index]
        if token in {"--header_version", "--os_version", "--os_patch_level", "--cmdline"}:
            values[token] = tokens[index + 1]
            index += 2
        else:
            index += 1
    return values


def parse_info_props(info_text):
    text = info_text.decode("utf-8")
    props = {}
    for key in (
        "os_version",
        "fingerprint",
        "security_patch",
    ):
        match = re.search(
            rf"Prop: com\.android\.build\.init_boot\.{key} -> '([^']*)'",
            text,
        )
        if not match:
            raise ValueError(f"missing init_boot prop {key}")
        props[key] = match.group(1)
    salt_match = re.search(r"Salt:\s+([0-9a-f]+)", text)
    if not salt_match:
        raise ValueError("missing init_boot salt")
    props["salt"] = salt_match.group(1)
    return props


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo-root", required=True)
    parser.add_argument("--bundle-dir", required=True)
    parser.add_argument("--product-out", default="out/target/product/TB321FU")
    parser.add_argument("--stock-init-boot", default="stock_images/init_boot.img")
    parser.add_argument("--base-vbmeta", default="")
    args = parser.parse_args()

    repo_root = pathlib.Path(args.repo_root).resolve()
    bundle_dir = pathlib.Path(args.bundle_dir).resolve()
    product_out = (repo_root / args.product_out).resolve()
    stock_init_boot = (repo_root / args.stock_init_boot).resolve()
    base_vbmeta = pathlib.Path(args.base_vbmeta).resolve() if args.base_vbmeta else None
    stock_ramdisk_lz4 = repo_root / "stock_images/init_boot_cmp/ramdisk"
    current_init = product_out / "ramdisk/init"
    current_init_boot = product_out / "init_boot.img"
    vbmeta_system = product_out / "vbmeta_system.img"
    boot_img = product_out / "boot.img"
    dtbo_img = product_out / "dtbo.img"
    vendor_boot_img = product_out / "vendor_boot.img"
    odm_img = product_out / "odm.img"
    vendor_img = product_out / "vendor.img"
    kernel_stub = repo_root / "stock_images/init_boot_unpacked/kernel"
    tools_dir = repo_root / "out/host/linux-x86/bin"
    mkbootimg = tools_dir / "mkbootimg"
    avbtool = tools_dir / "avbtool"
    testkey_pem = repo_root / "external/avb/test/data/testkey_rsa4096.pem"
    pubkey_path = bundle_dir / "testkey_rsa4096.avbpubkey"

    for path in (
        stock_init_boot,
        stock_ramdisk_lz4,
        current_init,
        current_init_boot,
        vbmeta_system,
        boot_img,
        dtbo_img,
        vendor_boot_img,
        odm_img,
        vendor_img,
        kernel_stub,
        mkbootimg,
        avbtool,
        testkey_pem,
    ):
        if not path.exists():
            raise FileNotFoundError(path)
    if base_vbmeta is not None and not base_vbmeta.exists():
        raise FileNotFoundError(base_vbmeta)

    bundle_dir.mkdir(parents=True, exist_ok=True)

    unpack_text = run(
        [
            sys.executable,
            str(repo_root / "system/tools/mkbootimg/unpack_bootimg.py"),
            "--boot_img",
            str(current_init_boot),
            "--format=mkbootimg",
        ],
        cwd=repo_root,
    )
    mk_args = parse_unpack_args(unpack_text)
    init_info = parse_info_props(
        run([str(avbtool), "info_image", "--image", str(current_init_boot)], cwd=repo_root)
    )

    ramdisk_out = bundle_dir / "ramdisk-stock-layout-current-init.lz4"
    replace_init(stock_ramdisk_lz4, current_init, ramdisk_out)

    unsigned_init_boot = bundle_dir / "init_boot.img"
    cmd = [
        str(mkbootimg),
        "--header_version",
        mk_args["--header_version"],
        "--kernel",
        str(kernel_stub),
        "--ramdisk",
        str(ramdisk_out),
        "--cmdline",
        mk_args.get("--cmdline", ""),
        "-o",
        str(unsigned_init_boot),
    ]
    if "--os_version" in mk_args:
        cmd.extend(["--os_version", mk_args["--os_version"]])
    if "--os_patch_level" in mk_args:
        cmd.extend(["--os_patch_level", mk_args["--os_patch_level"]])
    run(cmd, cwd=repo_root)

    run(
        [
            str(avbtool),
            "add_hash_footer",
            "--image",
            str(unsigned_init_boot),
            "--partition_name",
            "init_boot",
            "--partition_size",
            "8388608",
            "--algorithm",
            "NONE",
            "--salt",
            init_info["salt"],
            "--prop",
            f"com.android.build.init_boot.os_version:{init_info['os_version']}",
            "--prop",
            f"com.android.build.init_boot.fingerprint:{init_info['fingerprint']}",
            "--prop",
            f"com.android.build.init_boot.security_patch:{init_info['security_patch']}",
        ],
        cwd=repo_root,
    )

    run(
        [
            str(avbtool),
            "extract_public_key",
            "--key",
            str(testkey_pem),
            "--output",
            str(pubkey_path),
        ],
        cwd=repo_root,
    )

    vbmeta_out = bundle_dir / "vbmeta.img"
    if base_vbmeta is not None:
        run(
            [
                str(avbtool),
                "update_partition_descriptor",
                "--image",
                str(base_vbmeta),
                "--partition_image",
                str(unsigned_init_boot),
                "--output",
                str(vbmeta_out),
                "--algorithm",
                "SHA256_RSA4096",
                "--key",
                str(testkey_pem),
                "--rollback_index",
                "0",
                "--rollback_index_location",
                "0",
                "--flags",
                "0",
            ],
            cwd=repo_root,
        )
    else:
        run(
            [
                str(avbtool),
                "make_vbmeta_image",
                "--output",
                str(vbmeta_out),
                "--algorithm",
                "SHA256_RSA4096",
                "--key",
                str(testkey_pem),
                "--rollback_index",
                "0",
                "--flags",
                "0",
                "--padding_size",
                "4096",
                "--chain_partition",
                f"boot:3:{pubkey_path}",
                "--chain_partition",
                f"recovery:1:{pubkey_path}",
                "--chain_partition",
                f"vbmeta_system:2:{pubkey_path}",
                "--include_descriptors_from_image",
                str(dtbo_img),
                "--include_descriptors_from_image",
                str(unsigned_init_boot),
                "--include_descriptors_from_image",
                str(vendor_boot_img),
                "--include_descriptors_from_image",
                str(odm_img),
                "--include_descriptors_from_image",
                str(vendor_img),
            ],
            cwd=repo_root,
        )


if __name__ == "__main__":
    main()
