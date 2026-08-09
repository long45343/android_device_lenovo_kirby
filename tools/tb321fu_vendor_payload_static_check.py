#!/usr/bin/env python3
"""Static checks for TB321FU staged vendor payloads.

This host-only helper is intended for pre-build/pre-flash review of the staged
M8.208+ vendor payload set. It does not modify the source tree or contact a
device.

Checks:
  - key staged payload existence;
  - duplicate PRODUCT_COPY_FILES destinations in selected makefiles;
  - ELF DT_NEEDED availability against staged vendor libs plus optional build
    output/system/vendor roots and a conservative platform/VNDK allowlist.

The dependency check is intentionally static and conservative. Android linker
namespaces are more precise than this script; use runtime linker/init evidence
from the M8.223 collector as the final authority.
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path
from typing import Iterable

DEFAULT_KEY_PAYLOADS = [
    # M9.650 Stock .187 kernel post-boot chain. Without these scripts the
    # imported QTI init service exits before replacing the boot-time
    # performance governor with the Pineapple WALT policy.
    "bin/init.kernel.post_boot.sh",
    "bin/init.kernel.post_boot-pineapple.sh",
    "bin/init.kernel.post_boot-pineapple_default_2_3_2_1.sh",
    # M8.208 media/audio config staging
    "etc/media_pineapple/video_system_specs.json",
    "etc/backend_conf.xml",
    "etc/microphone_characteristics.xml",
    # M8.209/M8.219 DRM/Widevine
    "apex/com.google.android.widevine.nonupdatable.apex",
    "bin/hw/android.hardware.drm-service.clearkey",
    "lib64/liboemcrypto.so",
    "lib64/android.hardware.drm-V1-ndk.so",
    # M8.210/M8.216 location. TB321FU is GPS-less, so GPS feature declaration is
    # not required in the default vendor payload.
    "etc/xtwifi.conf",
    "lib64/libloc_base_util.so",
    # M8.218 perf2
    "bin/hw/vendor.qti.hardware.perf2-hal-service",
    "etc/init/vendor.qti.hardware.perf2-hal-service.rc",
    "etc/perf/perfboostsconfig.xml",
    "etc/perf/targetconfig.xml",
    "lib64/libperfconfig.so",
    "lib64/libperfgluelayer.so",
    "lib64/libq-perflog.so",
    "lib64/libqti-util.so",
    # M8.220 thermal
    "bin/thermal-engine-v2",
    "etc/init/init_thermal-engine-v2.rc",
    "etc/thermal_user_case.conf",
    "etc/thermal-engine_cpu_4.conf",
    "etc/thermal-engine_gpu_1.conf",
    "lib64/android.hardware.thermal-V1-ndk.so",
    "lib64/liblmthermallistner.so",
    # M8.221 USB
    "etc/usb_compositions.conf",
    "etc/qvr/qvr_usb_device_list.txt",
    "lib64/android.hardware.usb-V1-ndk.so",
    "lib64/android.hardware.usb.gadget-V1-ndk.so",
    "lib64/android.hardware.usb.gadget@1.0.so",
    "lib64/android.hardware.usb.gadget@1.1.so",
    # M8.225 Dolby media C2 / DMS / DVS
    "bin/hw/vendor.dolby.media.c2@1.0-service",
    "bin/hw/vendor.dolby.media.c2@1.0-service-vision",
    "bin/hw/vendor.dolby.dms.service",
    "bin/hw/dvs-aidl-service",
    "etc/dolby/dax-default.xml",
    "etc/dolby_vision.cfg",
    "etc/init/dms-service.rc",
    "etc/init/dvs-aidl-service.rc",
    "etc/init/vendor.dolby.media.c2@1.0-service.rc",
    "etc/init/vendor.dolby.media.c2@1.0-service-vision.rc",
    "etc/vintf/manifest/c2_manifest_vendor.xml",
    "etc/vintf/manifest/dms-service.xml",
    "etc/vintf/manifest/dvs-aidl-service.xml",
    "etc/vintf/manifest/vendor.dolby.media.c2@1.0-service.xml",
    "lib64/c2.dolby.client.so",
    "lib64/c2.dolby.hevc.dec.so",
    "lib64/c2.dolby.hevc.sec.dec.so",
    "lib64/c2.dolby.store.so",
    "lib64/android.hardware.media.c2@1.0.dolby.so",
    "lib64/libcodec2_soft_common.so",
    "lib64/libcodec2_hidl@1.0.dolby.so",
    "lib64/libcodec2_store_dolby.so",
    "lib64/libdapparamstorage.so",
    "lib64/libdlbdsservice.so",
    "lib64/libdmshal.so",
    "lib64/libdolbydecoderprocessor.so",
    "lib64/libdolbyeglcore.so",
    "lib64/libsensorndkbridge.so",
    "lib64/libstagefright_bufferpool@2.0.1.so",
    "lib64/vendor.dolby.dms-V1-ndk.so",
    "lib64/vendor.dolby.dvs-V1-ndk.so",
    "lib64/vendor.dolby.hardware.dms@2.0.so",
    # M8.226 CLSTC display tuning / IPACM networking
    "etc/clstc_config_library.xml",
    "lib64/libclstc_tm.so",
    "lib64/libclstc_algorithm_adapter.so",
    "lib64/libclstc_gcp_adapter.so",
    "etc/IPACM_cfg.xml",
    "etc/IPACM_Filter_cfg.xml",
    "etc/init/ipacm.rc",
    "bin/ipacm",
    "lib64/android.hardware.tetheroffload-V1-ndk.so",
    "lib64/libipanat.so",
    "lib64/libnetfilter_conntrack.so",
    "lib64/libnfnetlink.so",
    "lib64/liboffloadhal.so",
    # M8.227 missing direct vendor ELF dependencies
    "lib64/libcpion.so",
    "lib64/libtrustedapploader.so",
    "lib64/libsdsprpc.so",
    "lib64/libintervmipc.so",
    "lib64/libvmfilexfer.so",
    "lib64/libtestutils.so",
]

# Libraries commonly resolved from Android platform/VNDK/APEX namespaces or
# source-built output, not necessarily copied under vendor/lenovo/.../proprietary.
DEFAULT_ALLOWED_NEEDED = {
    "android.frameworks.cameraservice.common-V1-ndk.so",
    "android.frameworks.cameraservice.device-V1-ndk.so",
    "android.frameworks.cameraservice.service-V1-ndk.so",
    "android.hardware.common-V2-ndk.so",
    "android.hardware.graphics.common-V4-ndk.so",
    "android.hardware.graphics.common-V5-ndk.so",
    "android.hardware.graphics.mapper-V5-ndk.so",
    "android.hardware.media.bufferpool2-V1-ndk.so",
    "android.hardware.media.c2-V1-ndk.so",
    "android.hardware.media.c2@1.0.so",
    "android.hardware.media.c2@1.1.so",
    "android.hardware.media.c2@1.2.so",
    "android.hardware.sensors-V2-ndk.so",
    "android.hardware.tetheroffload-V1-ndk.so",
    "android.hardware.thermal@2.0.so",
    "libEGL.so",
    "libGLESv2.so",
    "libGLESv3.so",
    "libOpenSLES.so",
    "libaudioutils.so",
    "libavservices_minijail.so",
    "libbase.so",
    "libbinder.so",
    "libbinder_ndk.so",
    "libc++.so",
    "libc++.so.1",
    "libc++abi.so.1",
    "libc.so",
    "libcgrouprc.so",
    "libcodec2.so",
    "libcodec2_hidl@1.0.so",
    "libcodec2_hidl@1.1.so",
    "libcodec2_hidl@1.2.so",
    "libcodec2_vndk.so",
    "libcrypto.so",
    "libdl.so",
    "libdmabufheap.so",
    "libfmq.so",
    "libgralloctypes.so",
    "libhardware.so",
    "libhidlbase.so",
    "libhidlmemory.so",
    "libion.so",
    "liblog.so",
    "libm.so",
    "libnativewindow.so",
    "libnl.so",
    "libprocessgroup.so",
    "libprotobuf-cpp-lite-21.7.so",
    "libsfplugin_ccodec_utils.so",
    "libstagefright_bufferpool@2.0.1.so",
    "libstagefright_foundation.so",
    "libui.so",
    "libutils.so",
    "libvndksupport.so",
    "libxml2.so",
}

SKIP_ELF_REL_PREFIXES = (
    "lib/rfsa/",
    "lib64/rfs/",
)

ELF_MAGIC = b"\x7fELF"
COPY_RE = re.compile(r"(?P<src>[^\s:#]+):(?P<dst>\$\([^)]*\)/[^\s\\]+|/[^\s\\]+)")


def rel(path: Path, root: Path) -> str:
    try:
        return path.relative_to(root).as_posix()
    except ValueError:
        return path.as_posix()


def is_elf(path: Path) -> bool:
    try:
        with path.open("rb") as fh:
            return fh.read(4) == ELF_MAGIC
    except OSError:
        return False


def should_skip_elf(path: Path, root: Path) -> bool:
    rel_path = rel(path, root)
    return any(rel_path.startswith(prefix) for prefix in SKIP_ELF_REL_PREFIXES)


def iter_files(root: Path) -> Iterable[Path]:
    if not root.exists():
        return
    for dirpath, _, filenames in os.walk(root):
        for name in filenames:
            yield Path(dirpath) / name


def needed_for(path: Path) -> list[str]:
    try:
        proc = subprocess.run(
            ["readelf", "-d", str(path)],
            check=False,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
    except FileNotFoundError:
        raise SystemExit("readelf not found; install binutils or pass --no-elf")
    if proc.returncode != 0:
        return []
    needed: list[str] = []
    for line in proc.stdout.splitlines():
        match = re.search(r"Shared library: \[(.+?)\]", line)
        if match:
            needed.append(match.group(1))
    return needed


def index_libs(roots: Iterable[Path]) -> dict[str, list[Path]]:
    libs: dict[str, list[Path]] = defaultdict(list)
    for root in roots:
        if not root or not root.exists():
            continue
        for path in iter_files(root):
            if path.name.endswith(".so") or ".so." in path.name:
                libs[path.name].append(path)
    return libs


def parse_product_copy_files(path: Path) -> dict[str, list[str]]:
    dests: dict[str, list[str]] = defaultdict(list)
    if not path.exists():
        return dests
    for lineno, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        for match in COPY_RE.finditer(line):
            dest = match.group("dst")
            src = match.group("src")
            dests[dest].append(f"{path}:{lineno}:{src}")
    return dests


def print_section(title: str) -> None:
    print(f"\n== {title} ==")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=Path.cwd())
    parser.add_argument("--vendor-root", type=Path, default=None)
    parser.add_argument("--product-out", type=Path, default=None)
    parser.add_argument("--no-elf", action="store_true", help="Skip ELF dependency check")
    parser.add_argument("--strict", action="store_true", help="Exit non-zero on missing payloads, duplicate copy destinations, or unresolved non-allowlisted DT_NEEDED entries")
    args = parser.parse_args()

    repo = args.repo_root.resolve()
    vendor_root = (args.vendor_root or repo / "vendor/lenovo/kirby/proprietary/vendor").resolve()
    product_out = (args.product_out or repo / "out/target/product/kirby").resolve()

    failures = 0

    print_section("paths")
    print(f"repo_root={repo}")
    print(f"vendor_root={vendor_root}")
    print(f"product_out={product_out}")

    print_section("key payload existence")
    for payload in DEFAULT_KEY_PAYLOADS:
        path = vendor_root / payload
        status = "OK" if path.exists() else "MISSING"
        print(f"{status} {payload}")
        if status != "OK":
            failures += 1

    print_section("PRODUCT_COPY_FILES duplicate destinations")
    makefiles = [
        repo / "device/lenovo/kirby/device.mk",
        repo / "vendor/lenovo/kirby/kirby-vendor.mk",
    ]
    combined: dict[str, list[str]] = defaultdict(list)
    for mk in makefiles:
        for dest, sources in parse_product_copy_files(mk).items():
            combined[dest].extend(sources)
    dupes = {dest: sources for dest, sources in combined.items() if len(sources) > 1}
    if not dupes:
        print("OK no duplicate PRODUCT_COPY_FILES destinations in checked makefiles")
    else:
        for dest, sources in sorted(dupes.items()):
            print(f"DUP {dest}")
            for source in sources:
                print(f"  {source}")
            failures += 1

    if args.no_elf:
        print_section("ELF dependencies")
        print("SKIPPED by --no-elf")
    else:
        print_section("ELF dependencies")
        search_roots = [
            vendor_root / "lib",
            vendor_root / "lib64",
            vendor_root / "apex",
            product_out / "vendor/lib",
            product_out / "vendor/lib64",
            product_out / "system/lib",
            product_out / "system/lib64",
            product_out / "system_ext/lib",
            product_out / "system_ext/lib64",
            product_out / "product/lib",
            product_out / "product/lib64",
        ]
        libs = index_libs(search_roots)
        unresolved: dict[str, list[str]] = defaultdict(list)
        checked = 0
        for path in iter_files(vendor_root):
            if should_skip_elf(path, vendor_root):
                continue
            if not is_elf(path):
                continue
            checked += 1
            for needed in needed_for(path):
                if needed in libs or needed in DEFAULT_ALLOWED_NEEDED:
                    continue
                unresolved[needed].append(rel(path, vendor_root))
        print(f"checked_elf={checked}")
        if not unresolved:
            print("OK no unresolved non-allowlisted DT_NEEDED entries")
        else:
            for needed, users in sorted(unresolved.items()):
                print(f"UNRESOLVED {needed}")
                for user in sorted(users)[:20]:
                    print(f"  needed_by {user}")
                if len(users) > 20:
                    print(f"  ... {len(users) - 20} more")
                failures += 1

    print_section("result")
    if failures:
        print(f"FAILURES {failures}")
        return 1 if args.strict else 0
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
