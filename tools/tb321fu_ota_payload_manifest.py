#!/usr/bin/env python3
"""Emit signed A/B OTA new-partition hashes without extracting payload.bin."""

from __future__ import annotations

import argparse
import re
import sys
import zipfile
from pathlib import Path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--extent-summary",
        type=Path,
        help="write fail-closed payload data-extent validation as an env file",
    )
    parser.add_argument("ota", type=Path, help="A/B OTA ZIP or payload.bin")
    return parser.parse_args()


def payload_property_file_size(ota: Path) -> int | None:
    """Return FILE_SIZE from an OTA ZIP, or None for a raw payload."""
    if not zipfile.is_zipfile(ota):
        return None
    with zipfile.ZipFile(ota) as archive:
        properties = archive.read("payload_properties.txt").decode("utf-8")
    for line in properties.splitlines():
        key, separator, value = line.partition("=")
        if separator and key == "FILE_SIZE":
            return int(value)
    raise ValueError("payload_properties.txt has no FILE_SIZE")


def validate_payload_extents(parsed: object, property_size: int | None) -> dict[str, object]:
    """Prove every operation data blob exactly fills the signed payload."""
    extents: list[tuple[int, int]] = []
    for partition in parsed.manifest.partitions:
        for operation in partition.operations:
            length = int(operation.data_length)
            if length:
                start = int(operation.data_offset)
                extents.append((start, start + length))
    extents.sort()

    cursor = 0
    gap_count = 0
    overlap_count = 0
    for start, end in extents:
        if start > cursor:
            gap_count += 1
        elif start < cursor:
            overlap_count += 1
        cursor = max(cursor, end)

    signatures_offset = int(parsed.manifest.signatures_offset)
    signatures_size = int(parsed.manifest.signatures_size)
    expected_size = int(parsed.data_offset) + signatures_offset + signatures_size
    actual_size = int(parsed.payload_file_size)
    property_match = property_size is None or property_size == actual_size
    passed = (
        bool(extents)
        and gap_count == 0
        and overlap_count == 0
        and cursor == signatures_offset
        and expected_size == actual_size
        and property_match
    )
    return {
        "status": "pass" if passed else "fail",
        "classification": (
            "ota_payload_extent_pass" if passed else "ota_payload_extent_fail"
        ),
        "payload_file_size": actual_size,
        "payload_property_file_size": property_size if property_size is not None else "raw",
        "computed_expected_payload_size": expected_size,
        "data_offset": int(parsed.data_offset),
        "operation_data_extent": cursor,
        "manifest_signatures_offset": signatures_offset,
        "manifest_signatures_size": signatures_size,
        "data_operation_count": len(extents),
        "data_extent_gap_count": gap_count,
        "data_extent_overlap_count": overlap_count,
        "property_size_match": "yes" if property_match else "no",
    }


def write_extent_summary(path: Path, summary: dict[str, object]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        "".join(f"{key}={value}\n" for key, value in summary.items()),
        encoding="utf-8",
    )


def main() -> int:
    args = parse_args()
    ota = args.ota.resolve()
    if not ota.is_file():
        print(f"error: OTA or payload not found: {ota}", file=sys.stderr)
        return 2

    script_dir = Path(__file__).resolve().parent
    repo_root = script_dir.parents[3]
    update_engine_scripts = repo_root / "system/update_engine/scripts"
    if not update_engine_scripts.is_dir():
        print(
            f"error: update_engine scripts not found: {update_engine_scripts}",
            file=sys.stderr,
        )
        return 2
    sys.path.insert(0, str(update_engine_scripts))

    try:
        import update_payload  # pylint: disable=import-outside-toplevel

        parsed = update_payload.Payload(str(ota))
        extent_summary = validate_payload_extents(
            parsed, payload_property_file_size(ota)
        )
    except Exception as error:  # pylint: disable=broad-exception-caught
        print(f"error: payload parse failed: {error}", file=sys.stderr)
        return 1

    if args.extent_summary is not None:
        write_extent_summary(args.extent_summary.resolve(), extent_summary)
    if extent_summary["status"] != "pass":
        print(
            "error: payload data extents do not exactly fill the signed payload",
            file=sys.stderr,
        )

    print("partition|size_bytes|sha256|old_partition_present")
    failures = 0
    seen: set[str] = set()
    if parsed.manifest.partial_update:
        print("error: partial OTA payload is not accepted", file=sys.stderr)
        failures += 1
    for partition in sorted(
        parsed.manifest.partitions, key=lambda item: item.partition_name
    ):
        name = partition.partition_name
        if re.fullmatch(r"[a-z0-9_]+", name) is None:
            print(f"error: invalid payload partition name: {name}", file=sys.stderr)
            failures += 1
            continue
        if name in seen:
            print(f"error: duplicate payload partition: {name}", file=sys.stderr)
            failures += 1
            continue
        seen.add(name)
        info = partition.new_partition_info
        digest = bytes(info.hash).hex()
        size = int(info.size)
        old_present = "yes" if partition.HasField("old_partition_info") else "no"
        if not name or size <= 0 or len(digest) != 64:
            failures += 1
        print(f"{name}|{size}|{digest or 'missing'}|{old_present}")

    if not seen:
        print("error: payload has no partitions", file=sys.stderr)
        return 1
    if extent_summary["status"] != "pass":
        failures += 1
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
