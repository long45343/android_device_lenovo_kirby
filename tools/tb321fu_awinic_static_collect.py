#!/usr/bin/env python3
"""Collect read-only TB321FU AWINIC reset/DT/module static evidence."""

from __future__ import annotations

import argparse
import hashlib
import re
import shutil
import subprocess
import sys
from pathlib import Path


AWINIC_LOG_RE = re.compile(
    r"aw882xx_read_chipid|aw882xx_hw_reset|aw_dev_soft_reset|aw882xx_device_init: init done|"
    r"aw882xx_i2c_read:.*error=-107|aw882xx_voltage_offset_get|gpio120|gpio128|aw882xx_rst",
    re.I,
)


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


def find_tool(root: Path, name: str) -> str | None:
    variants = {
        "objcopy": ["llvm-objcopy", "aarch64-linux-android-objcopy", "objcopy"],
    }.get(name, [name])
    candidates: list[Path] = []
    for variant in variants:
        candidates.extend(
            [
                root / "prebuilts" / "misc" / "linux-x86" / "libufdt" / variant,
                root / "prebuilts" / "misc" / "linux-x86" / variant,
                root / "prebuilts" / "misc" / "linux-x86" / "dtc" / variant,
                root / "prebuilts" / "kernel-build-tools" / "linux-x86" / "bin" / variant,
                root / "prebuilts" / "clang" / "host" / "linux-x86" / "llvm-binutils-stable" / variant,
                root / "prebuilts" / "gcc" / "linux-x86" / "aarch64" / "aarch64-linux-android-4.9"
                / "bin" / variant,
            ]
        )
    for candidate in candidates:
        if candidate.exists() and candidate.is_file():
            return str(candidate)
    for variant in variants:
        resolved = shutil.which(variant)
        if resolved and "/out/.path/" not in resolved:
            return resolved
    return None


def repo_paths(root: Path) -> dict[str, Path]:
    return {
        "current_dtb": root / "device/lenovo/TB321FU/prebuilt/dtb",
        "current_dtbo": root / "device/lenovo/TB321FU/prebuilt/dtbo.img",
        "built_dtbo": root / "out/target/product/TB321FU/dtbo.img",
        "stock_zux_dtbo": root
        / "stock_rom/extracted_20260613_TB321FU_ZUX_1.5.10.106_Tool/"
        / "TB321FU_ZUX_1.5.10.106_Tool/image/dtbo.img",
        "stock_zui_dtbo": root
        / "stock_images/TB321FU_ZUI_16.1.11.187_UNOFFICAL/image/dtbo.img",
        "current_acf": root / "vendor/lenovo/TB321FU/proprietary/vendor/firmware/aw882xx_acf.bin",
        "built_acf": root / "out/target/product/TB321FU/vendor/firmware/aw882xx_acf.bin",
        "stock_zux_acf": root / "stock_rom/unpacked_20260706_ZUX_1.5.10.106/tree_vendor/firmware/aw882xx_acf.bin",
        "stock_zui_acf": root / "stock_rom/unpacked_20260706_ZUI_16.1.11.187/tree_vendor/firmware/aw882xx_acf.bin",
        "stock_row_acf": root / "stock_rom/unpacked_20260706_ROW_ZUI_16.1.10.147/tree_vendor/firmware/aw882xx_acf.bin",
        "current_cali": root / "vendor/lenovo/TB321FU/proprietary/vendor/bin/aw882xx_cali",
        "built_cali": root / "out/target/product/TB321FU/vendor/bin/aw882xx_cali",
        "stock_zux_cali": root / "stock_rom/unpacked_20260706_ZUX_1.5.10.106/tree_vendor/bin/aw882xx_cali",
        "stock_zui_cali": root / "stock_rom/unpacked_20260706_ZUI_16.1.11.187/tree_vendor/bin/aw882xx_cali",
        "stock_row_cali": root / "stock_rom/unpacked_20260706_ROW_ZUI_16.1.10.147/tree_vendor/bin/aw882xx_cali",
        "current_module": root / "vendor/lenovo/TB321FU/proprietary/vendor_dlkm/lib/modules/aw882xx_dlkm.ko",
        "built_module": root / "out/target/product/TB321FU/vendor_dlkm/lib/modules/aw882xx_dlkm.ko",
        "built_vendor_dlkm_img": root / "out/target/product/TB321FU/vendor_dlkm.img",
        "stock_zux_module": root
        / "stock_rom/unpacked_20260706_ZUX_1.5.10.106/tree_vendor_dlkm/lib/modules/aw882xx_dlkm.ko",
        "stock_zui_module": root
        / "stock_rom/unpacked_20260706_ZUI_16.1.11.187/tree_vendor_dlkm/lib/modules/aw882xx_dlkm.ko",
        "stock_row_module": root
        / "stock_rom/unpacked_20260706_ROW_ZUI_16.1.10.147/tree_vendor_dlkm/lib/modules/aw882xx_dlkm.ko",
        "stock_gsi_logcat": root / "device_info/restart_20260416_gsi/logcat_all_threadtime.txt",
        "current_lineage_awinic_log": root
        / "/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/"
        / "speaker_awinic_earlyboot_resetlog_20260710_042549/post_2_kernel_logcat_awinic_reset_focus.txt",
        "current_lineage_gpio": root
        / "/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/"
        / "speaker_awinic_earlyboot_resetlog_20260710_042549/final_rooted_gpio_debugfs_focus_after_mount.txt",
        "awinic_source_ref": root
        / "/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/"
        / "m7_114_plan_v3_phase0_phase1_20260706_2154/reference_repos/y700-gen3-kirby/"
        / "Vendor/vendor/qcom/opensource/audio-kernel/asoc/codecs/aw882xx/aw882xx.c",
    }


def fixed_external_paths(root: Path) -> dict[str, Path]:
    # Path values starting with / must not be joined to the repo root.  Keep the
    # main repo-relative table readable above and repair the known external refs
    # here.
    paths = repo_paths(root)
    base = Path("/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files")
    paths["current_lineage_awinic_log"] = (
        base / "speaker_awinic_earlyboot_resetlog_20260710_042549/post_2_kernel_logcat_awinic_reset_focus.txt"
    )
    paths["current_lineage_gpio"] = (
        base / "speaker_awinic_earlyboot_resetlog_20260710_042549/final_rooted_gpio_debugfs_focus_after_mount.txt"
    )
    paths["awinic_source_ref"] = (
        base
        / "m7_114_plan_v3_phase0_phase1_20260706_2154/reference_repos/y700-gen3-kirby/"
        / "Vendor/vendor/qcom/opensource/audio-kernel/asoc/codecs/aw882xx/aw882xx.c"
    )
    return paths


def file_inventory(paths: dict[str, Path]) -> str:
    lines = ["label\tpresent\tsize\tsha256\tpath"]
    for label, path in sorted(paths.items()):
        if path.exists() and path.is_file():
            lines.append(f"{label}\t1\t{path.stat().st_size}\t{sha256(path)}\t{path}")
        else:
            lines.append(f"{label}\t0\t\t\t{path}")
    return "\n".join(lines) + "\n"


def identity_groups(paths: dict[str, Path], labels: list[str]) -> str:
    rows = ["label\tpresent\tsize\tsha256\tpath"]
    for label in labels:
        path = paths[label]
        if path.exists() and path.is_file():
            rows.append(f"{label}\t1\t{path.stat().st_size}\t{sha256(path)}\t{path}")
        else:
            rows.append(f"{label}\t0\t\t\t{path}")
    rows.append("")
    rows.append("sha256\tsize\tlabels")
    groups: dict[tuple[str, int], list[str]] = {}
    for label in labels:
        path = paths[label]
        if path.exists() and path.is_file():
            groups.setdefault((sha256(path), path.stat().st_size), []).append(label)
    for (digest, size), group_labels in sorted(groups.items(), key=lambda item: item[0]):
        rows.append(f"{digest}\t{size}\t{','.join(sorted(group_labels))}")
    return "\n".join(rows) + "\n"


def maybe_extract_built_vendor_dlkm_module(paths: dict[str, Path], out_dir: Path, fsck_erofs: str | None) -> str:
    image = paths["built_vendor_dlkm_img"]
    if paths["built_module"].exists():
        return f"built_module_path_exists={paths['built_module']}\n"
    if fsck_erofs is None:
        return "built_vendor_dlkm_erofs_extract=skipped fsck.erofs_missing\n"
    if not image.exists():
        return f"built_vendor_dlkm_erofs_extract=skipped image_missing {image}\n"
    extract_dir = out_dir / "vendor_dlkm_erofs_extract"
    proc = run(
        [
            fsck_erofs,
            f"--extract={extract_dir}",
            "--overwrite",
            "--no-preserve-owner",
            "--no-preserve-perms",
            str(image),
        ],
        timeout=120,
    )
    log = [
        f"cmd={' '.join(proc.args)}",
        f"rc={proc.returncode}",
        proc.stdout,
    ]
    extracted = extract_dir / "lib/modules/aw882xx_dlkm.ko"
    if extracted.exists():
        paths["built_module"] = extracted
        log.append(f"built_module_extracted={extracted}")
        log.append(f"built_module_sha256={sha256(extracted)}")
    else:
        log.append(f"built_module_extracted_missing={extracted}")
    return "\n".join(log) + "\n"


def dump_dtbo(root: Path, out_dir: Path, label: str, image: Path, mkdtimg: str, dtc: str) -> list[Path]:
    target = out_dir / "dtbo" / label
    target.mkdir(parents=True, exist_ok=True)
    write(target / "mkdtimg_dump.txt", run([mkdtimg, "dump", str(image)], timeout=60).stdout)
    prefix = target / "entry.dtb"
    extract = run([mkdtimg, "dump", str(image), "-b", str(prefix)], timeout=120)
    write(target / "mkdtimg_extract.log", extract.stdout)
    entries = sorted(target.glob("entry.dtb.*"), key=lambda p: int(p.name.rsplit(".", 1)[-1]))
    hit_dts: list[Path] = []
    for entry in entries:
        proc = run([dtc, "-I", "dtb", "-O", "dts", "-o", "-", str(entry)], timeout=30)
        text = proc.stdout
        if "aw882xx_smartpa@" in text:
            dts_path = target / f"{entry.name}.dts"
            write(dts_path, text)
            hit_dts.append(dts_path)
        entry.unlink(missing_ok=True)
    return hit_dts


def extract_blocks(dts: str) -> list[str]:
    blocks: list[str] = []
    lines = dts.splitlines()
    for idx, line in enumerate(lines):
        if not re.match(r"^\s*(?:[A-Za-z0-9_,.-]+:\s*)?aw882xx_smartpa@[0-9a-fA-F]+\s*\{\s*$", line):
            continue
        depth = 0
        block: list[str] = []
        started = False
        for sub in lines[idx:]:
            if "{" in sub:
                depth += sub.count("{")
                started = True
            if started:
                block.append(sub)
            if "}" in sub:
                depth -= sub.count("}")
                if started and depth <= 0:
                    break
        if block:
            blocks.append("\n".join(block))
    return blocks


def prop_value(block: str, name: str) -> str:
    match = re.search(rf"\b{name}\s*=\s*([^;]+);", block)
    return match.group(1).strip() if match else ""


def node_name(block: str) -> str:
    first = block.splitlines()[0].strip()
    return first.split()[0].rstrip("{")


def dtbo_node_table(hit_dts: dict[str, list[Path]]) -> str:
    rows = ["source\tentry\tnode\treg\tsound_channel\tone_rst_flag\treset_gpio"]
    for label, paths in sorted(hit_dts.items()):
        for path in paths:
            text = path.read_text(encoding="utf-8", errors="replace")
            entry = path.name.removesuffix(".dts")
            for block in extract_blocks(text):
                if "aw882xx_smartpa" not in block:
                    continue
                rows.append(
                    "\t".join(
                        [
                            label,
                            entry,
                            node_name(block),
                            prop_value(block, "reg"),
                            prop_value(block, "sound-channel"),
                            prop_value(block, "one_rst_flag"),
                            prop_value(block, "reset-gpio"),
                        ]
                    )
                )
    return "\n".join(rows) + "\n"


def gpio_hit_focus(hit_dts: dict[str, list[Path]]) -> str:
    rows = ["source\tentry\tline"]
    patterns = [re.compile(r"0x78|gpio120|GPIO_120", re.I), re.compile(r"0x80|gpio128|GPIO_128", re.I)]
    for label, paths in sorted(hit_dts.items()):
        for path in paths:
            entry = path.name.removesuffix(".dts")
            for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
                if any(p.search(line) for p in patterns) or "aw882xx_smartpa@" in line:
                    rows.append(f"{label}\t{entry}\t{line.rstrip()}")
    return "\n".join(rows) + "\n"


def section_hashes(out_dir: Path, modules: dict[str, Path], objcopy: str | None) -> str:
    rows = ["module\tsection\tsha256\tsize"]
    sections = [".text", ".rodata", ".rodata.str1.1", ".data", "__versions"]
    if objcopy is None:
        return "objcopy_missing\n"
    section_dir = out_dir / "module_sections"
    section_dir.mkdir(parents=True, exist_ok=True)
    for label, path in sorted(modules.items()):
        if not path.exists():
            rows.append(f"{label}\tmissing\t\t")
            continue
        for section in sections:
            safe = section.replace(".", "_")
            dest = section_dir / f"{label}{safe}.bin"
            proc = run([objcopy, f"--dump-section", f"{section}={dest}", str(path)], timeout=30)
            if proc.returncode == 0 and dest.exists():
                rows.append(f"{label}\t{section}\t{sha256(dest)}\t{dest.stat().st_size}")
            else:
                rows.append(f"{label}\t{section}\tmissing\t0")
    return "\n".join(rows) + "\n"


def module_metadata(modules: dict[str, Path]) -> str:
    lines: list[str] = []
    for label, path in sorted(modules.items()):
        lines.append(f"## {label}")
        if not path.exists():
            lines.append(f"missing: {path}")
            lines.append("")
            continue
        lines.append(f"path={path}")
        lines.append(f"sha256={sha256(path)}")
        lines.append(run(["modinfo", str(path)], timeout=30).stdout.strip())
        lines.append("strings_focus:")
        strings = run(["strings", str(path)], timeout=30).stdout.splitlines()
        focus = [
            line
            for line in strings
            if re.search(r"one_rst|reset-gpio|aw882xx_rst|soft reset|hw_reset|i2c_read|voltage_offset", line, re.I)
        ]
        lines.extend(focus[:220])
        lines.append("")
    return "\n".join(lines) + "\n"


def cali_metadata(cali_bins: dict[str, Path]) -> str:
    lines: list[str] = []
    patterns = re.compile(r"aw882|awinic|get_spkr|get_re|cali|dev|help|version", re.I)
    for label, path in sorted(cali_bins.items()):
        lines.append(f"## {label}")
        if not path.exists():
            lines.append(f"missing: {path}")
            lines.append("")
            continue
        lines.append(f"path={path}")
        lines.append(f"sha256={sha256(path)}")
        file_cmd = run(["file", str(path)], timeout=30).stdout.strip()
        lines.append(file_cmd)
        lines.append("strings_focus:")
        strings = run(["strings", str(path)], timeout=30).stdout.splitlines()
        focus = [line for line in strings if patterns.search(line)]
        lines.extend(focus[:260])
        lines.append("")
    return "\n".join(lines) + "\n"


def source_focus(path: Path) -> str:
    if not path.exists():
        return f"missing: {path}\n"
    patterns = re.compile(
        r"aw882xx_gpio_request|GPIOF_OUT_INIT_LOW|devm_gpio_request_one|aw882xx_hw_reset|"
        r"gpiod_set_raw_value_cansleep|one_rst_hw|one_rst_request|one_rst_flag|aw882xx_i2c_probe",
        re.I,
    )
    lines = []
    for no, line in enumerate(path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        if patterns.search(line):
            lines.append(f"{no}:{line}")
    return "\n".join(lines) + "\n"


def log_focus(paths: dict[str, Path]) -> str:
    lines: list[str] = []
    for label in ["stock_gsi_logcat", "current_lineage_awinic_log", "current_lineage_gpio"]:
        path = paths[label]
        lines.append(f"## {label}")
        lines.append(f"path={path}")
        if not path.exists():
            lines.append("missing")
            lines.append("")
            continue
        hits = []
        for no, line in enumerate(path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            if AWINIC_LOG_RE.search(line):
                hits.append(f"{no}:{line}")
        lines.extend(hits[:260])
        lines.append("")
    return "\n".join(lines) + "\n"


def summarize(out_dir: Path) -> str:
    node_table = (out_dir / "dtbo_node_table.tsv").read_text(encoding="utf-8", errors="replace")
    section_table = (out_dir / "module_section_hashes.tsv").read_text(encoding="utf-8", errors="replace")
    acf_identity = (out_dir / "acf_identity.tsv").read_text(encoding="utf-8", errors="replace")
    cali_identity = (out_dir / "cali_identity.tsv").read_text(encoding="utf-8", errors="replace")
    module_identity = (out_dir / "module_identity.tsv").read_text(encoding="utf-8", errors="replace")
    log_text = (out_dir / "awinic_log_focus.txt").read_text(encoding="utf-8", errors="replace")
    lines = [f"artifact={out_dir}", ""]
    lines.append("## dtbo_node_table_awinic")
    lines.extend([line for line in node_table.splitlines() if "aw882xx_smartpa@34" in line or "aw882xx_smartpa@37" in line][:40])
    lines.append("")
    lines.append("## module_section_hashes_focus")
    for section in [".text", ".rodata", ".rodata.str1.1", ".data", "__versions"]:
        rows = [line for line in section_table.splitlines() if f"\t{section}\t" in line]
        lines.extend(rows)
    lines.append("")
    lines.append("## acf_identity_groups")
    lines.extend([line for line in acf_identity.splitlines() if line and not line.startswith("label\t")][:20])
    lines.append("")
    lines.append("## cali_identity_groups")
    lines.extend([line for line in cali_identity.splitlines() if line and not line.startswith("label\t")][:20])
    lines.append("")
    lines.append("## module_identity_groups")
    lines.extend([line for line in module_identity.splitlines() if line and not line.startswith("label\t")][:20])
    lines.append("")
    lines.append("## log_focus_key_lines")
    for pattern in [
        "aw882xx_read_chipid",
        "aw_dev_soft_reset",
        "aw882xx_device_init: init done",
        "error=-107",
        "aw882xx_voltage_offset_get",
        "gpio120",
        "gpio128",
    ]:
        matched = [line for line in log_text.splitlines() if pattern in line]
        lines.extend(matched[:16])
    lines.append("")
    lines.append("## boundary")
    lines.extend(
        [
            "static_dtbo_current_stock_awinic_nodes_recollected=1",
            "acf_cali_module_identity_recollected=1",
            "module_section_hashes_recollected=1",
            "log_timeline_focus_recollected=1",
            "no_gpio_i2c_reset_playback_root_flash_or_device_command=1",
        ]
    )
    return "\n".join(lines) + "\n"


def file_manifest(out_dir: Path) -> str:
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
    mkdtimg = find_tool(root, "mkdtimg")
    dtc = find_tool(root, "dtc")
    objcopy = find_tool(root, "objcopy")
    fsck_erofs = find_tool(root, "fsck.erofs")
    if mkdtimg is None or dtc is None:
        print("ERROR: mkdtimg and dtc are required", file=sys.stderr)
        return 1

    paths = fixed_external_paths(root)
    acf_labels = ["current_acf", "built_acf", "stock_row_acf", "stock_zui_acf", "stock_zux_acf"]
    cali_labels = ["current_cali", "built_cali", "stock_row_cali", "stock_zui_cali", "stock_zux_cali"]
    module_labels = ["current_module", "built_module", "stock_row_module", "stock_zui_module", "stock_zux_module"]
    write(out_dir / "host_date.txt", run(["date", "-Is"], timeout=5).stdout)
    write(out_dir / "tool_paths.txt", f"mkdtimg={mkdtimg}\ndtc={dtc}\nobjcopy={objcopy or ''}\nfsck_erofs={fsck_erofs or ''}\n")
    write(out_dir / "vendor_dlkm_erofs_extract.log", maybe_extract_built_vendor_dlkm_module(paths, out_dir, fsck_erofs))
    write(out_dir / "file_inventory.tsv", file_inventory(paths))
    write(out_dir / "acf_identity.tsv", identity_groups(paths, acf_labels))
    write(out_dir / "cali_identity.tsv", identity_groups(paths, cali_labels))
    write(out_dir / "module_identity.tsv", identity_groups(paths, module_labels))

    hit_dts: dict[str, list[Path]] = {}
    for label in ["current_dtbo", "built_dtbo", "stock_zux_dtbo", "stock_zui_dtbo"]:
        if paths[label].exists():
            hit_dts[label] = dump_dtbo(root, out_dir, label, paths[label], mkdtimg, dtc)
    write(out_dir / "dtbo_node_table.tsv", dtbo_node_table(hit_dts))
    write(out_dir / "dtbo_gpio_hit_focus.tsv", gpio_hit_focus(hit_dts))

    modules = {label.removesuffix("_module"): paths[label] for label in module_labels}
    cali_bins = {label.removesuffix("_cali"): paths[label] for label in cali_labels}
    write(out_dir / "module_metadata.txt", module_metadata(modules))
    write(out_dir / "module_section_hashes.tsv", section_hashes(out_dir, modules, objcopy))
    write(out_dir / "cali_metadata.txt", cali_metadata(cali_bins))
    write(out_dir / "awinic_source_focus.txt", source_focus(paths["awinic_source_ref"]))
    write(out_dir / "awinic_log_focus.txt", log_focus(paths))
    write(out_dir / "summary.txt", summarize(out_dir))
    write(out_dir / "file_manifest.txt", file_manifest(out_dir))

    print(out_dir)
    print((out_dir / "summary.txt").read_text(encoding="utf-8", errors="replace"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
