#!/usr/bin/env python3
"""Emit signed A/B OTA new-partition hashes without extracting payload.bin."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ota", type=Path, help="A/B OTA ZIP or payload.bin")
    return parser.parse_args()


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
    except Exception as error:  # pylint: disable=broad-exception-caught
        print(f"error: payload parse failed: {error}", file=sys.stderr)
        return 1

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
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
