#!/usr/bin/env python3
"""Inventory a saved TB321FU Stock ZUX Tool package without touching a device."""

from __future__ import annotations

import argparse
import hashlib
import os
import re
import sys
import xml.etree.ElementTree as ET
import zipfile
from datetime import datetime
from pathlib import Path


HASH_CHUNK_SIZE = 8 * 1024 * 1024


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        while chunk := stream.read(HASH_CHUNK_SIZE):
            digest.update(chunk)
    return digest.hexdigest()


def env_value(value: object) -> str:
    text = str(value)
    if re.fullmatch(r"[A-Za-z0-9_./:+,@=-]+", text):
        return text
    return "'" + text.replace("'", "'\\''") + "'"


def write_env(path: Path, values: list[tuple[str, object]]) -> None:
    with path.open("w", encoding="utf-8") as stream:
        for key, value in values:
            stream.write(f"{key}={env_value(value)}\n")


def xml_text(element: ET.Element, path: str) -> str:
    found = element.find(path)
    return (found.text or "").strip() if found is not None else ""


def integer_attr(element: ET.Element, name: str) -> int | None:
    value = element.get(name, "")
    try:
        return int(value, 10)
    except ValueError:
        return None


def classify_payload(label: str, filename: str) -> str:
    lower_label = label.lower()
    lower_file = filename.lower()
    if not filename:
        return "preserved_or_unprogrammed"
    if lower_label in {"primarygpt", "backupgpt"} or lower_file.startswith("gpt_"):
        return "gpt_layout"
    if lower_file.startswith("zeros_"):
        return "wipe_or_zero_placeholder"
    if lower_label == "super" or lower_file == "super.img" or re.fullmatch(
        r"super_\d+\.img", lower_file
    ):
        return "dynamic_partition_payload"
    if lower_label in {"userdata", "metadata"} or lower_file.startswith(
        ("userdata", "metadata")
    ):
        return "user_state_payload"
    return "physical_partition_payload"


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--image-dir", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--source-zip", type=Path)
    parser.add_argument(
        "--stock-fastboot-getvar",
        type=Path,
        help="Previously captured Stock fastboot getvar all output",
    )
    parser.add_argument(
        "--require-self-contained",
        action="store_true",
        help=(
            "Fail with rc 10 when any shipping --sendxml input or rawprogram "
            "payload is absent; use this before considering a full Stock flash"
        ),
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    image_dir = args.image_dir.resolve()
    output_dir = args.output_dir.resolve()
    contents_path = image_dir / "contents.xml"

    if not image_dir.is_dir():
        print(f"error: image directory not found: {image_dir}", file=sys.stderr)
        return 2
    if not contents_path.is_file():
        print(f"error: contents.xml not found: {contents_path}", file=sys.stderr)
        return 2
    if output_dir.exists():
        print(f"error: output directory already exists: {output_dir}", file=sys.stderr)
        return 2
    if args.source_zip is not None and not args.source_zip.is_file():
        print(f"error: source zip not found: {args.source_zip}", file=sys.stderr)
        return 2
    if (
        args.stock_fastboot_getvar is not None
        and not args.stock_fastboot_getvar.is_file()
    ):
        print(
            "error: Stock fastboot getvar capture not found: "
            f"{args.stock_fastboot_getvar}",
            file=sys.stderr,
        )
        return 2

    flash_batch_path: Path | None = None
    operational_rawprogram_names: list[str] = []
    shipping_sendxml_names: list[str] = []
    for candidate in sorted(image_dir.parent.glob("*.bat")):
        batch_text = candidate.read_text(encoding="utf-8", errors="replace")
        sendxml_groups = [
            match.group(1).split(",")
            for match in re.finditer(r"--sendxml=([^\s]+)", batch_text)
        ]
        for names in sendxml_groups:
            if any(name.startswith("rawprogram") for name in names):
                flash_batch_path = candidate
                operational_rawprogram_names = names
                shipping_sendxml_names = list(
                    dict.fromkeys(
                        name for group in sendxml_groups for name in group
                    )
                )
                break
        if operational_rawprogram_names:
            break
    if flash_batch_path is None or not operational_rawprogram_names:
        print("error: shipping flash batch rawprogram list not found", file=sys.stderr)
        return 2
    if len(operational_rawprogram_names) != 6:
        print("error: expected six operational rawprogram files", file=sys.stderr)
        return 2
    if not shipping_sendxml_names:
        print("error: shipping flash batch --sendxml list not found", file=sys.stderr)
        return 2

    rawprogram_paths = [image_dir / name for name in operational_rawprogram_names]
    missing_rawprograms = [path.name for path in rawprogram_paths if not path.is_file()]
    if missing_rawprograms:
        print(
            "error: operational rawprogram files missing: "
            + ",".join(missing_rawprograms),
            file=sys.stderr,
        )
        return 2
    missing_sendxml_files = sorted(
        {
            name
            for name in shipping_sendxml_names
            if not (image_dir / name).is_file()
        }
    )

    output_dir.mkdir(parents=True)

    contents_root = ET.parse(contents_path).getroot()
    product_info = contents_root.find("product_info")
    if product_info is None:
        print("error: contents.xml has no product_info", file=sys.stderr)
        return 2

    product_fields = {
        child.tag: (child.text or "").strip()
        for child in product_info
        if child.text and child.text.strip()
    }

    build_rows: list[tuple[str, str, str, str]] = []
    file_build_rows: list[tuple[str, str, str, str, str, str]] = []
    for build in contents_root.findall("./builds_flat/build"):
        name = xml_text(build, "name")
        role = xml_text(build, "role")
        build_id = xml_text(build, "build_id")
        image_subdir = xml_text(build, "image_dir")
        build_rows.append((name, role, build_id, image_subdir))
        for ref_kind in ("download_file", "file_ref"):
            for ref in build.findall(f".//{ref_kind}"):
                filename = xml_text(ref, "file_name")
                if not filename:
                    continue
                file_build_rows.append(
                    (
                        name,
                        role,
                        build_id,
                        ref_kind,
                        filename,
                        ref.get("ignore", "false"),
                    )
                )

    mapping_rows: list[dict[str, object]] = []
    referenced_files: set[str] = set()
    physical_files: set[str] = set()
    dynamic_files: set[str] = set()
    user_state_files: set[str] = set()
    missing_payload_files: set[str] = set()
    capacity_violations: list[str] = []

    for rawprogram_path in rawprogram_paths:
        lun_match = re.search(r"([0-5])\.xml$", rawprogram_path.name)
        assert lun_match is not None
        lun = lun_match.group(1)
        root = ET.parse(rawprogram_path).getroot()
        for index, program in enumerate(root.findall("./program"), start=1):
            label = program.get("label", "")
            filename = program.get("filename", "")
            start_sector = program.get("start_sector", "")
            sectors_text = program.get("num_partition_sectors", "")
            sector_size_text = program.get("SECTOR_SIZE_IN_BYTES", "")
            sectors = integer_attr(program, "num_partition_sectors")
            sector_size = integer_attr(program, "SECTOR_SIZE_IN_BYTES")
            capacity = (
                sectors * sector_size
                if sectors is not None and sector_size is not None
                else None
            )
            category = classify_payload(label, filename)
            file_path = image_dir / filename if filename else None
            present = bool(file_path and file_path.is_file())
            file_size = file_path.stat().st_size if present and file_path else None

            if filename:
                referenced_files.add(filename)
                if not present:
                    missing_payload_files.add(filename)
            if category == "physical_partition_payload" and filename:
                physical_files.add(filename)
            elif category == "dynamic_partition_payload" and filename:
                dynamic_files.add(filename)
            elif category == "user_state_payload" and filename:
                user_state_files.add(filename)

            capacity_status = "not_applicable"
            if capacity is not None and file_size is not None and sectors != 0:
                capacity_status = "pass" if file_size <= capacity else "fail"
                if capacity_status == "fail":
                    capacity_violations.append(f"{rawprogram_path.name}:{label}")

            mapping_rows.append(
                {
                    "lun": lun,
                    "rawprogram": rawprogram_path.name,
                    "entry": index,
                    "label": label,
                    "filename": filename,
                    "start_sector": start_sector,
                    "num_partition_sectors": sectors_text,
                    "sector_size_bytes": sector_size_text,
                    "partition_capacity_bytes": "" if capacity is None else capacity,
                    "file_size_bytes": "" if file_size is None else file_size,
                    "category": category,
                    "file_present": "yes" if present else ("no" if filename else "n/a"),
                    "capacity_check": capacity_status,
                }
            )

    hash_files = sorted(
        physical_files
        | {
            "contents.xml",
            *shipping_sendxml_names,
        }
    )
    file_hashes: dict[str, str] = {}
    for filename in hash_files:
        file_path = image_dir / filename
        if file_path.is_file():
            file_hashes[filename] = sha256_file(file_path)

    zip_hash = ""
    zip_size = ""
    zip_path = ""
    missing_from_source_zip: list[str] = []
    missing_sendxml_from_source_zip: list[str] = []
    if args.source_zip is not None:
        resolved_zip = args.source_zip.resolve()
        zip_path = str(resolved_zip)
        zip_size = str(resolved_zip.stat().st_size)
        zip_hash = sha256_file(resolved_zip)
        with zipfile.ZipFile(resolved_zip) as archive:
            zip_basenames = {Path(name).name for name in archive.namelist()}
        missing_from_source_zip = sorted(
            filename
            for filename in missing_payload_files
            if filename not in zip_basenames
        )
        missing_sendxml_from_source_zip = sorted(
            filename
            for filename in missing_sendxml_files
            if filename not in zip_basenames
        )

    flash_batch_hash = sha256_file(flash_batch_path)

    with (output_dir / "rawprogram_partition_map.tsv").open(
        "w", encoding="utf-8"
    ) as stream:
        columns = [
            "lun",
            "rawprogram",
            "entry",
            "label",
            "filename",
            "start_sector",
            "num_partition_sectors",
            "sector_size_bytes",
            "partition_capacity_bytes",
            "file_size_bytes",
            "category",
            "file_present",
            "capacity_check",
        ]
        stream.write("\t".join(columns) + "\n")
        for row in mapping_rows:
            stream.write("\t".join(str(row[column]) for column in columns) + "\n")

    with (output_dir / "firmware_build_versions.tsv").open(
        "w", encoding="utf-8"
    ) as stream:
        stream.write("name\trole\tbuild_id\timage_dir\n")
        for row in build_rows:
            stream.write("\t".join(row) + "\n")

    with (output_dir / "contents_file_build_map.tsv").open(
        "w", encoding="utf-8"
    ) as stream:
        stream.write(
            "build_name\trole\tbuild_id\treference_kind\tfilename\tignored\t"
            "package_file_present\tsha256_if_hashed\n"
        )
        for row in file_build_rows:
            filename = row[4]
            present = "yes" if (image_dir / filename).is_file() else "no"
            stream.write(
                "\t".join(
                    (*row, present, file_hashes.get(filename, "not_in_physical_hash_set"))
                )
                + "\n"
            )

    with (output_dir / "payload_hashes.sha256").open(
        "w", encoding="utf-8"
    ) as stream:
        for filename in sorted(file_hashes):
            stream.write(f"{file_hashes[filename]}  {filename}\n")
        stream.write(f"{flash_batch_hash}  {flash_batch_path.name}\n")
        if zip_hash:
            stream.write(f"{zip_hash}  {Path(zip_path).name}\n")

    fastboot_partition_sizes: dict[str, int] = {}
    fastboot_values: dict[str, str] = {}
    fastboot_getvar_path = ""
    if args.stock_fastboot_getvar is not None:
        resolved_getvar = args.stock_fastboot_getvar.resolve()
        fastboot_getvar_path = str(resolved_getvar)
        getvar_text = resolved_getvar.read_text(encoding="utf-8", errors="replace")
        for line in getvar_text.splitlines():
            partition_match = re.search(
                r"partition-size:([^:]+):\s*(0x[0-9A-Fa-f]+)", line
            )
            if partition_match:
                fastboot_partition_sizes[partition_match.group(1)] = int(
                    partition_match.group(2), 16
                )
            value_match = re.search(
                r"\(bootloader\)\s+(version-baseband|version-bootloader):\s*(.*)$",
                line,
            )
            if value_match:
                fastboot_values[value_match.group(1)] = value_match.group(2).strip()

    partition_comparison_rows: list[tuple[str, str, str, str, str]] = []
    partition_size_mismatches: list[str] = []
    partition_size_not_reported: list[str] = []
    seen_comparison_labels: set[str] = set()
    for row in mapping_rows:
        label = str(row["label"])
        if label in seen_comparison_labels:
            continue
        if row["category"] in {
            "dynamic_partition_payload",
            "user_state_payload",
            "gpt_layout",
        }:
            continue
        capacity_text = str(row["partition_capacity_bytes"])
        if not capacity_text or int(capacity_text) == 0:
            continue
        seen_comparison_labels.add(label)
        rawprogram_size = int(capacity_text)
        fastboot_size = fastboot_partition_sizes.get(label)
        if fastboot_size is None:
            status = "not_reported_by_fastboot"
            partition_size_not_reported.append(label)
            fastboot_size_text = ""
        elif fastboot_size == rawprogram_size:
            status = "match"
            fastboot_size_text = str(fastboot_size)
        else:
            status = "mismatch"
            fastboot_size_text = str(fastboot_size)
            partition_size_mismatches.append(label)
        partition_comparison_rows.append(
            (
                label,
                str(row["rawprogram"]),
                str(rawprogram_size),
                fastboot_size_text,
                status,
            )
        )

    with (output_dir / "stock_fastboot_partition_size_comparison.tsv").open(
        "w", encoding="utf-8"
    ) as stream:
        stream.write(
            "label\trawprogram\tdeclared_size_bytes\t"
            "stock_fastboot_size_bytes\tstatus\n"
        )
        for comparison_row in partition_comparison_rows:
            stream.write("\t".join(comparison_row) + "\n")

    write_env(
        output_dir / "source_identity.env",
        [
            ("source_image_dir", image_dir),
            ("shipping_flash_batch", flash_batch_path),
            ("shipping_flash_batch_sha256", flash_batch_hash),
            (
                "operational_rawprogram_files",
                ",".join(operational_rawprogram_names),
            ),
            ("shipping_sendxml_files", ",".join(shipping_sendxml_names)),
            ("source_zip", zip_path or "not_requested"),
            ("source_zip_size_bytes", zip_size or "not_requested"),
            ("source_zip_sha256", zip_hash or "not_requested"),
            (
                "stock_fastboot_getvar_capture",
                fastboot_getvar_path or "not_requested",
            ),
            (
                "stock_fastboot_version_baseband",
                fastboot_values.get("version-baseband") or "empty_or_not_captured",
            ),
            (
                "stock_fastboot_version_bootloader",
                fastboot_values.get("version-bootloader") or "empty_or_not_captured",
            ),
            ("product_name", product_fields.get("product_name", "missing")),
            ("chipid", product_fields.get("chipid", "missing")),
            (
                "additional_chipid",
                product_fields.get("additional_chipid", "missing"),
            ),
            ("meta_type", product_fields.get("meta_type", "missing")),
        ],
    )

    required_builds = {
        "boot",
        "aop",
        "tz",
        "tz_apps",
        "modem",
        "adsp",
        "cdsp",
        "cpucp",
        "wlan_hmt",
        "btfm_hmt",
        "apps_vendor",
        "apps_kernel",
        "display",
        "camera",
        "audio",
        "video",
        "sensors",
        "graphics",
    }
    build_ids_by_name = {
        name: build_id for name, _role, build_id, _image_dir in build_rows
    }
    missing_build_ids = sorted(
        name for name in required_builds if not build_ids_by_name.get(name)
    )
    available_physical_files = {
        filename for filename in physical_files if (image_dir / filename).is_file()
    }
    physical_hash_missing = sorted(available_physical_files - file_hashes.keys())

    classification = "stock_zux_package_inventory_pass"
    failure_reasons: list[str] = []
    if capacity_violations:
        failure_reasons.append("payload_exceeds_partition_capacity")
    if physical_hash_missing:
        failure_reasons.append("physical_payload_hash_missing")
    if missing_build_ids:
        failure_reasons.append("required_firmware_build_id_missing")
    if product_fields.get("additional_chipid") != "SM8650":
        failure_reasons.append("unexpected_additional_chipid")
    if partition_size_mismatches:
        failure_reasons.append("stock_fastboot_partition_size_mismatch")
    missing_shipping_inputs = bool(
        missing_payload_files or missing_sendxml_files
    )
    self_contained_reject = bool(
        args.require_self_contained and missing_shipping_inputs
    )
    if self_contained_reject:
        failure_reasons.append(
            "self_contained_stock_package_required_but_inputs_missing"
        )

    if self_contained_reject:
        classification = "stock_zux_full_flash_preflight_reject_missing_inputs"
    elif failure_reasons:
        classification = "stock_zux_package_inventory_fail"
    elif missing_shipping_inputs:
        classification = "stock_zux_package_inventory_pass_with_reference_gaps"

    attention_reasons: list[str] = []
    if missing_sendxml_files:
        attention_reasons.append("shipping_batch_references_missing_sendxml_files")
    if missing_payload_files:
        attention_reasons.append("shipping_rawprogram_references_missing_payloads")
    if missing_sendxml_from_source_zip:
        attention_reasons.append("sendxml_inputs_absent_from_source_zip")
    if missing_from_source_zip:
        attention_reasons.append("referenced_payloads_absent_from_source_zip")

    summary_values: list[tuple[str, object]] = [
        ("classification", classification),
        ("device_mutation", "none"),
        ("inventory_scope", "saved_stock_distribution_package"),
        ("live_partition_readback", "not_performed"),
        (
            "live_partition_hash_equivalence_claim",
            "no_package_payload_hashes_are_not_live_readback_hashes",
        ),
        (
            "self_contained_package_required",
            "yes" if args.require_self_contained else "no",
        ),
        (
            "self_contained_package_check",
            "fail"
            if missing_shipping_inputs
            else ("pass" if args.require_self_contained else "not_requested"),
        ),
        (
            "full_stock_flash_preflight_result",
            "reject_missing_inputs"
            if self_contained_reject
            else (
                "payload_completeness_pass_only"
                if args.require_self_contained
                else "inventory_only"
            ),
        ),
        (
            "full_stock_flash_authorization",
            "not_granted_this_tool_is_read_only_preflight",
        ),
        ("generated_at", datetime.now().astimezone().isoformat()),
        ("rawprogram_source", "shipping_flash_batch"),
        ("shipping_sendxml_file_count", len(shipping_sendxml_names)),
        (
            "shipping_sendxml_available_file_count",
            sum((image_dir / name).is_file() for name in shipping_sendxml_names),
        ),
        ("rawprogram_file_count", len(rawprogram_paths)),
        ("rawprogram_entry_count", len(mapping_rows)),
        ("rawprogram_referenced_unique_file_count", len(referenced_files)),
        ("physical_payload_declared_unique_file_count", len(physical_files)),
        ("physical_payload_available_unique_file_count", len(available_physical_files)),
        (
            "physical_payload_hash_count",
            len(available_physical_files & file_hashes.keys()),
        ),
        ("dynamic_payload_unique_file_count", len(dynamic_files)),
        ("dynamic_payload_hash_policy", "excluded_large_logical_payloads"),
        ("user_state_payload_unique_file_count", len(user_state_files)),
        ("user_state_payload_hash_policy", "excluded"),
        ("firmware_build_id_count", sum(bool(row[2]) for row in build_rows)),
        (
            "stock_fastboot_partition_size_comparison_count",
            len(partition_comparison_rows),
        ),
        (
            "stock_fastboot_partition_size_match_count",
            sum(row[4] == "match" for row in partition_comparison_rows),
        ),
        (
            "stock_fastboot_partition_size_mismatches",
            ",".join(partition_size_mismatches) or "none",
        ),
        (
            "stock_fastboot_partition_sizes_not_reported",
            ",".join(partition_size_not_reported) or "none",
        ),
        (
            "missing_rawprogram_payload_files",
            ",".join(sorted(missing_payload_files)) or "none",
        ),
        (
            "missing_shipping_sendxml_files",
            ",".join(missing_sendxml_files) or "none",
        ),
        (
            "missing_shipping_sendxml_files_also_absent_from_source_zip",
            ",".join(missing_sendxml_from_source_zip) or "not_checked_or_none",
        ),
        (
            "missing_declared_payloads_also_absent_from_source_zip",
            ",".join(missing_from_source_zip) or "not_checked_or_none",
        ),
        (
            "physical_payload_hash_missing",
            ",".join(physical_hash_missing) or "none",
        ),
        (
            "partition_capacity_violations",
            ",".join(capacity_violations) or "none",
        ),
        ("required_firmware_build_ids_missing", ",".join(missing_build_ids) or "none"),
        ("attention_reasons", ",".join(attention_reasons) or "none"),
        ("failure_reasons", ",".join(failure_reasons) or "none"),
    ]
    write_env(output_dir / "summary.env", summary_values)

    with (output_dir / "validation.txt").open("w", encoding="utf-8") as stream:
        for key, value in summary_values:
            stream.write(f"{key}={value}\n")
        stream.write("\nrequired_firmware_build_ids:\n")
        for name in sorted(required_builds):
            stream.write(f"{name}\t{build_ids_by_name.get(name, 'missing')}\n")

    print(output_dir)
    print(f"classification={classification}")
    print(
        "physical_payload_hash_count="
        f"{len(available_physical_files & file_hashes.keys())}"
    )
    print(f"firmware_build_id_count={sum(bool(row[2]) for row in build_rows)}")
    print(f"attention_reasons={','.join(attention_reasons) or 'none'}")
    print(f"failure_reasons={','.join(failure_reasons) or 'none'}")
    if self_contained_reject:
        return 10
    return 0 if not failure_reasons else 1


if __name__ == "__main__":
    raise SystemExit(main())
