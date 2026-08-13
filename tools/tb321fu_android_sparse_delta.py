#!/usr/bin/env python3
"""Create and verify an Android sparse image containing only changed blocks.

Unchanged blocks are encoded as DONT_CARE, so applying the sparse image to the
source block device preserves them. Changed blocks are encoded as RAW. The
tool verifies the resulting sparse stream against both source and target
before reporting success.
"""

from __future__ import annotations

import argparse
import hashlib
import os
from pathlib import Path
import struct
import sys
from typing import BinaryIO, Iterator


SPARSE_MAGIC = 0xED26FF3A
SPARSE_MAJOR = 1
SPARSE_MINOR = 0
SPARSE_HEADER_SIZE = 28
CHUNK_HEADER_SIZE = 12
CHUNK_RAW = 0xCAC1
CHUNK_DONT_CARE = 0xCAC3
DEFAULT_BLOCK_SIZE = 4096
MAX_RUN_BLOCKS = 65536
IO_SIZE = 1024 * 1024


class DeltaError(RuntimeError):
    pass


def read_exact(stream: BinaryIO, size: int, label: str) -> bytes:
    data = stream.read(size)
    if len(data) != size:
        raise DeltaError(f"short read for {label}: expected={size} actual={len(data)}")
    return data


def iter_exact(stream: BinaryIO, size: int, label: str) -> Iterator[bytes]:
    remaining = size
    while remaining:
        data = read_exact(stream, min(IO_SIZE, remaining), label)
        remaining -= len(data)
        yield data


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        while data := stream.read(IO_SIZE):
            digest.update(data)
    return digest.hexdigest()


def scan_runs(source: Path, target: Path, block_size: int) -> tuple[list[tuple[bool, int, int]], int]:
    source_size = source.stat().st_size
    target_size = target.stat().st_size
    if source_size == 0 or source_size != target_size:
        raise DeltaError(
            f"input size mismatch or empty: source={source_size} target={target_size}"
        )
    if source_size % block_size:
        raise DeltaError(f"input size is not aligned to block size {block_size}: {source_size}")

    runs: list[tuple[bool, int, int]] = []
    run_changed: bool | None = None
    run_start = 0
    run_count = 0
    changed_blocks = 0
    total_blocks = source_size // block_size

    with source.open("rb") as source_stream, target.open("rb") as target_stream:
        for block_index in range(total_blocks):
            source_block = read_exact(source_stream, block_size, "source block")
            target_block = read_exact(target_stream, block_size, "target block")
            changed = source_block != target_block
            if changed:
                changed_blocks += 1
            if run_changed is None:
                run_changed = changed
                run_start = block_index
                run_count = 1
            elif changed == run_changed and run_count < MAX_RUN_BLOCKS:
                run_count += 1
            else:
                runs.append((run_changed, run_start, run_count))
                run_changed = changed
                run_start = block_index
                run_count = 1

    if run_changed is not None:
        runs.append((run_changed, run_start, run_count))
    if changed_blocks == 0:
        raise DeltaError("source and target are byte-exact; refusing an empty delta")
    return runs, changed_blocks


def write_delta(
    source: Path, target: Path, output: Path, block_size: int
) -> tuple[list[tuple[bool, int, int]], int]:
    if output.exists():
        raise DeltaError(f"output already exists: {output}")
    runs, changed_blocks = scan_runs(source, target, block_size)
    total_blocks = source.stat().st_size // block_size
    temporary = output.with_name(f".{output.name}.tmp.{os.getpid()}")
    try:
        with temporary.open("xb") as sparse, target.open("rb") as target_stream:
            sparse.write(
                struct.pack(
                    "<IHHHHIIII",
                    SPARSE_MAGIC,
                    SPARSE_MAJOR,
                    SPARSE_MINOR,
                    SPARSE_HEADER_SIZE,
                    CHUNK_HEADER_SIZE,
                    block_size,
                    total_blocks,
                    len(runs),
                    0,
                )
            )
            for changed, start_block, block_count in runs:
                byte_count = block_count * block_size
                if changed:
                    sparse.write(
                        struct.pack(
                            "<HHII", CHUNK_RAW, 0, block_count, CHUNK_HEADER_SIZE + byte_count
                        )
                    )
                    target_stream.seek(start_block * block_size)
                    for data in iter_exact(target_stream, byte_count, "target RAW range"):
                        sparse.write(data)
                else:
                    sparse.write(
                        struct.pack(
                            "<HHII", CHUNK_DONT_CARE, 0, block_count, CHUNK_HEADER_SIZE
                        )
                    )
            sparse.flush()
            os.fsync(sparse.fileno())
        os.replace(temporary, output)
    finally:
        try:
            temporary.unlink()
        except FileNotFoundError:
            pass
    return runs, changed_blocks


def verify_delta(source: Path, target: Path, sparse_path: Path) -> dict[str, int | str]:
    logical_digest = hashlib.sha256()
    with (
        source.open("rb") as source_stream,
        target.open("rb") as target_stream,
        sparse_path.open("rb") as sparse,
    ):
        header = struct.unpack("<IHHHHIIII", read_exact(sparse, SPARSE_HEADER_SIZE, "header"))
        (
            magic,
            major,
            minor,
            file_header_size,
            chunk_header_size,
            block_size,
            total_blocks,
            total_chunks,
            checksum,
        ) = header
        if (
            magic != SPARSE_MAGIC
            or major != SPARSE_MAJOR
            or minor != SPARSE_MINOR
            or file_header_size != SPARSE_HEADER_SIZE
            or chunk_header_size != CHUNK_HEADER_SIZE
            or checksum != 0
        ):
            raise DeltaError(f"unsupported sparse header: {header}")
        if total_blocks * block_size != source.stat().st_size:
            raise DeltaError("sparse logical size does not match source")
        if source.stat().st_size != target.stat().st_size:
            raise DeltaError("source and target sizes changed during verification")

        logical_offset = 0
        raw_blocks = 0
        dont_care_blocks = 0
        for chunk_index in range(total_chunks):
            chunk_type, reserved, chunk_blocks, total_size = struct.unpack(
                "<HHII", read_exact(sparse, CHUNK_HEADER_SIZE, f"chunk {chunk_index} header")
            )
            if reserved != 0 or chunk_blocks == 0:
                raise DeltaError(f"invalid chunk {chunk_index}")
            byte_count = chunk_blocks * block_size
            source_stream.seek(logical_offset)
            target_stream.seek(logical_offset)
            if chunk_type == CHUNK_RAW:
                if total_size != CHUNK_HEADER_SIZE + byte_count:
                    raise DeltaError(f"invalid RAW size in chunk {chunk_index}")
                remaining = byte_count
                while remaining:
                    size = min(IO_SIZE, remaining)
                    sparse_data = read_exact(sparse, size, "RAW data")
                    target_data = read_exact(target_stream, size, "RAW target")
                    if sparse_data != target_data:
                        raise DeltaError(f"RAW data mismatch in chunk {chunk_index}")
                    logical_digest.update(sparse_data)
                    remaining -= size
                raw_blocks += chunk_blocks
            elif chunk_type == CHUNK_DONT_CARE:
                if total_size != CHUNK_HEADER_SIZE:
                    raise DeltaError(f"invalid DONT_CARE size in chunk {chunk_index}")
                remaining = byte_count
                while remaining:
                    size = min(IO_SIZE, remaining)
                    source_data = read_exact(source_stream, size, "DONT_CARE source")
                    target_data = read_exact(target_stream, size, "DONT_CARE target")
                    if source_data != target_data:
                        raise DeltaError(f"DONT_CARE mismatch in chunk {chunk_index}")
                    logical_digest.update(source_data)
                    remaining -= size
                dont_care_blocks += chunk_blocks
            else:
                raise DeltaError(f"unsupported chunk type 0x{chunk_type:04x}")
            logical_offset += byte_count

        if logical_offset != total_blocks * block_size:
            raise DeltaError("sparse chunks do not cover the complete logical image")
        if sparse.read(1):
            raise DeltaError("trailing bytes after final sparse chunk")

    target_sha256 = sha256_file(target)
    logical_sha256 = logical_digest.hexdigest()
    if logical_sha256 != target_sha256:
        raise DeltaError(
            f"logical SHA-256 mismatch: expected={target_sha256} actual={logical_sha256}"
        )
    return {
        "block_size": block_size,
        "total_blocks": total_blocks,
        "total_chunks": total_chunks,
        "raw_blocks": raw_blocks,
        "dont_care_blocks": dont_care_blocks,
        "source_sha256": sha256_file(source),
        "target_sha256": target_sha256,
        "logical_sha256": logical_sha256,
        "sparse_sha256": sha256_file(sparse_path),
        "sparse_size": sparse_path.stat().st_size,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--target", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--block-size", type=int, default=DEFAULT_BLOCK_SIZE)
    args = parser.parse_args()

    try:
        if args.block_size != DEFAULT_BLOCK_SIZE:
            raise DeltaError("only the verified 4096-byte block size is supported")
        if not args.source.is_file() or not args.target.is_file():
            raise DeltaError("source and target must be regular files")
        args.output.parent.mkdir(parents=True, exist_ok=True)
        runs, changed_blocks = write_delta(
            args.source, args.target, args.output, args.block_size
        )
        result = verify_delta(args.source, args.target, args.output)
    except (DeltaError, OSError) as error:
        print(f"status=fail", file=sys.stderr)
        print(f"error={error}", file=sys.stderr)
        return 1

    print("status=pass")
    print("classification=android_sparse_delta_verified")
    print(f"source={args.source.resolve()}")
    print(f"target={args.target.resolve()}")
    print(f"output={args.output.resolve()}")
    print(f"changed_blocks={changed_blocks}")
    print(f"changed_runs={sum(1 for changed, _, _ in runs if changed)}")
    for key, value in result.items():
        print(f"{key}={value}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
