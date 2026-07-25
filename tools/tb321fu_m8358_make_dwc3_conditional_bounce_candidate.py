#!/usr/bin/env python3
"""Create the M8.358 dwc3-msm conditional C1 bounce candidate.

This is a short-term bring-up binary patch generator for TB321FU only. It
starts from the stock/prebuilt dwc3-msm.ko and writes a candidate module that:

  * skips the original C1-present current-role overwrite only for the observed
    current=DEVICE/requested=HOST transition, allowing host bring-up; and
  * keeps the original current-role overwrite for the observed
    current=HOST/requested=DEVICE bounce, preventing immediate xHCI teardown.

The patch deliberately also disables the three .rela.text relocations attached
to the replaced printk instructions. Without that, the module loader would
overwrite the patched instructions at load time.
"""

from __future__ import annotations

import argparse
import shutil
import struct
from pathlib import Path


TEXT_FILE_OFFSET = 0x2B38
PATCH_VADDR = 0x9000
PATCH_FILE_OFFSET = TEXT_FILE_OFFSET + PATCH_VADDR
PATCH_BYTES = bytes.fromhex(
    # 0x9000: cmp w26, #2
    "5f0b0071"
    # 0x9004: b.ne 0x9010
    "61000054"
    # 0x9008: cmp w21, #1
    "bf060071"
    # 0x900c: b.eq 0x902c
    "00010054"
    # 0x9010: mov w21, w26
    "f5031a2a"
    # 0x9014: b 0x902c
    "06000014"
)

EXPECTED_STOCK_BYTES = bytes.fromhex(
    # adrp/add/mov/bl printk setup plus mov/b to common path.
    "0000009000000091e10316aa00000094f5031a2a06000014"
)

RELA_TEXT_TARGETS = {0x9000, 0x9004, 0x900C}


def die(message: str) -> None:
    raise SystemExit(message)


def parse_section_headers(data: bytes) -> list[dict[str, int | str]]:
    if data[:4] != b"\x7fELF":
        die("input is not an ELF file")
    if data[4] != 2 or data[5] != 1:
        die("expected ELF64 little-endian input")

    e_shoff = struct.unpack_from("<Q", data, 0x28)[0]
    e_shentsize = struct.unpack_from("<H", data, 0x3A)[0]
    e_shnum = struct.unpack_from("<H", data, 0x3C)[0]
    e_shstrndx = struct.unpack_from("<H", data, 0x3E)[0]

    if e_shentsize != 64:
        die(f"unexpected ELF section header size: {e_shentsize}")
    if e_shstrndx >= e_shnum:
        die("invalid section string table index")

    raw_sections: list[tuple[int, int, int, int, int, int, int, int, int, int]] = []
    for index in range(e_shnum):
        off = e_shoff + index * e_shentsize
        raw_sections.append(struct.unpack_from("<IIQQQQIIQQ", data, off))

    shstr = raw_sections[e_shstrndx]
    shstr_off = shstr[4]
    shstr_size = shstr[5]
    shstr_data = data[shstr_off : shstr_off + shstr_size]

    sections: list[dict[str, int | str]] = []
    for raw in raw_sections:
        name_off = raw[0]
        end = shstr_data.find(b"\x00", name_off)
        if end < 0:
            name = ""
        else:
            name = shstr_data[name_off:end].decode("ascii", errors="replace")
        sections.append(
            {
                "name": name,
                "type": raw[1],
                "flags": raw[2],
                "addr": raw[3],
                "offset": raw[4],
                "size": raw[5],
                "link": raw[6],
                "info": raw[7],
                "addralign": raw[8],
                "entsize": raw[9],
            }
        )
    return sections


def patch_rela_text(module: bytearray, sections: list[dict[str, int | str]]) -> int:
    rela = next((s for s in sections if s["name"] == ".rela.text"), None)
    if rela is None:
        die("missing .rela.text")

    offset = int(rela["offset"])
    size = int(rela["size"])
    entsize = int(rela["entsize"])
    if entsize != 24:
        die(f"unexpected .rela.text entsize: {entsize}")

    patched = 0
    for pos in range(offset, offset + size, entsize):
        r_offset, r_info, r_addend = struct.unpack_from("<QQq", module, pos)
        if r_offset in RELA_TEXT_TARGETS:
            if r_info == 0:
                die(f"relocation at 0x{r_offset:x} is already R_AARCH64_NONE")
            struct.pack_into("<Q", module, pos + 8, 0)
            patched += 1

    if patched != len(RELA_TEXT_TARGETS):
        die(
            "patched "
            f"{patched} .rela.text entries, expected {len(RELA_TEXT_TARGETS)}"
        )
    return patched


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    if not args.input.is_file():
        die(f"missing input module: {args.input}")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(args.input, args.output)

    module = bytearray(args.output.read_bytes())
    original = bytes(module[PATCH_FILE_OFFSET : PATCH_FILE_OFFSET + len(PATCH_BYTES)])
    if original != EXPECTED_STOCK_BYTES:
        die(
            "unexpected stock bytes at "
            f"0x{PATCH_FILE_OFFSET:x}: {original.hex()}"
        )

    sections = parse_section_headers(module)
    patched_relocs = patch_rela_text(module, sections)
    module[PATCH_FILE_OFFSET : PATCH_FILE_OFFSET + len(PATCH_BYTES)] = PATCH_BYTES
    args.output.write_bytes(module)

    print(f"input={args.input}")
    print(f"output={args.output}")
    print(f"patch_file_offset=0x{PATCH_FILE_OFFSET:x}")
    print(f"patch_bytes={PATCH_BYTES.hex()}")
    print(f"rela_text_entries_disabled={patched_relocs}")


if __name__ == "__main__":
    main()
