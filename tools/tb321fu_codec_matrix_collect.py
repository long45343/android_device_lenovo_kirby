#!/usr/bin/env python3
"""Collect and parse a read-only TB321FU MediaCodec capability matrix."""

from __future__ import annotations

import argparse
import csv
import re
import subprocess
import sys
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from pathlib import Path


DEFAULT_SERIAL = "HA2C5K1V"


@dataclass
class CodecRecord:
    direction: str
    mime: str
    name: str
    owner: str = ""
    hal_name: str = ""
    rank: str = ""
    encoder: str = ""
    vendor: str = ""
    software_only: str = ""
    hw_accelerated: str = ""
    aliases: list[str] = field(default_factory=list)
    profile_levels: list[str] = field(default_factory=list)
    colors: list[str] = field(default_factory=list)
    features: dict[str, str] = field(default_factory=dict)
    details: dict[str, str] = field(default_factory=dict)

    @property
    def qti(self) -> bool:
        return self.name.startswith("c2.qti.") or self.hal_name.startswith("c2.qti.")

    @property
    def secure(self) -> bool:
        return self.features.get("feature-secure-playback") == "1" or ".secure" in self.name

    @property
    def low_latency(self) -> bool:
        return self.features.get("feature-low-latency") == "0" or ".low_latency" in self.name

    @property
    def tunneled(self) -> bool:
        return self.features.get("feature-tunneled-playback") == "0"

    @property
    def hdr_like(self) -> bool:
        text = " ".join([*self.profile_levels, *self.colors, *self.details.values()]).lower()
        return "main10" in text or "yuvp010" in text or "10" in text and self.mime.startswith("video/")


def run(cmd: list[str], *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        timeout=timeout,
        check=False,
    )


def adb(serial: str, args: list[str], *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return run(["adb", "-s", serial, *args], timeout=timeout)


def adb_shell(serial: str, command: str, *, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    return adb(serial, ["shell", command], timeout=timeout)


def write(path: Path, content: str) -> None:
    path.write_text(content if content.endswith("\n") else content + "\n", encoding="utf-8")


def capture_runtime(serial: str, out_dir: Path) -> None:
    write(out_dir / "host_date.txt", run(["date", "-Is"], timeout=5).stdout)
    write(out_dir / "host_adb_devices.txt", run(["adb", "devices", "-l"], timeout=10).stdout)

    state = adb(serial, ["get-state"], timeout=10)
    write(out_dir / "adb_state.txt", state.stdout)
    if state.stdout.strip() != "device":
        raise RuntimeError(f"{serial} is not adb device: {state.stdout.strip()!r}")

    state_cmd = (
        "echo device_date=$(date -Iseconds); "
        "echo id=$(id); "
        "echo slot=$(getprop ro.boot.slot_suffix); "
        "echo boot_completed=$(getprop sys.boot_completed); "
        "echo system_server_start_count=$(getprop sys.system_server.start_count); "
        "echo adb_root=$(getprop service.adb.root); "
        "echo service_adb_tcp_port=$(getprop service.adb.tcp.port); "
        "echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); "
        "echo service_adb_tls_port=$(getprop service.adb.tls.port); "
        "echo ro_product_model=$(getprop ro.product.model); "
        "echo ro_product_device=$(getprop ro.product.device); "
        "echo ro_build_fingerprint=$(getprop ro.build.fingerprint)"
    )
    write(out_dir / "runtime_state.txt", adb_shell(serial, state_cmd, timeout=20).stdout)
    write(out_dir / "dumpsys_media_player.txt", adb_shell(serial, "dumpsys media.player", timeout=60).stdout)
    write(out_dir / "dumpsys_media_codec.txt", adb_shell(serial, "dumpsys media.codec", timeout=60).stdout)
    write(
        out_dir / "lshal_media_c2.txt",
        adb_shell(serial, "lshal 2>&1 | grep -Ei 'media\\.c2|codec2|codec|media' || true", timeout=40).stdout,
    )
    write(
        out_dir / "media_codec_file_inventory.txt",
        adb_shell(serial, media_file_inventory_script(), timeout=40).stdout,
    )
    pull_media_codec_xml(serial, out_dir)


def media_file_inventory_script() -> str:
    return r"""
for base in /vendor/etc /odm/etc /product/etc /system_ext/etc /system/etc; do
  [ -d "$base" ] || continue
  echo "===$base==="
  find "$base" -maxdepth 4 \( -iname '*media_codecs*.xml' -o -iname '*codec*xml' \) -print 2>&1 | sort
done
"""


def pull_media_codec_xml(serial: str, out_dir: Path) -> None:
    pull_dir = out_dir / "device_media_xml"
    pull_dir.mkdir(exist_ok=True)
    listing = adb_shell(serial, media_file_inventory_script(), timeout=40).stdout.splitlines()
    pulled: list[str] = []
    for line in listing:
        if not line.startswith("/"):
            continue
        safe = line.strip("/").replace("/", "__")
        proc = adb(serial, ["exec-out", f"cat {line}"], timeout=20)
        if proc.returncode == 0 and proc.stdout:
            write(pull_dir / safe, proc.stdout)
            pulled.append(line)
    write(out_dir / "pulled_media_xml_files.txt", "\n".join(pulled))


def parse_dumpsys_media_player(text: str) -> list[CodecRecord]:
    records: list[CodecRecord] = []
    direction = ""
    mime = ""
    current: CodecRecord | None = None
    block = ""

    def add_block_line(value: str) -> None:
        if current is None:
            return
        stripped = value.strip().rstrip(",")
        if not stripped or stripped == "]":
            return
        stripped = stripped.replace(" ]", "").rstrip("], ")
        quoted = re.findall(r'"([^"]+)"', stripped)
        if block == "aliases":
            current.aliases.extend(quoted)
        elif block == "profile_levels":
            current.profile_levels.append(stripped)
        elif block == "colors":
            current.colors.append(stripped)

    for raw in text.splitlines():
        line = raw.rstrip()
        stripped = line.strip()
        if stripped == "Decoder infos by media types:":
            direction = "decoder"
            continue
        if stripped == "Encoder infos by media types:":
            direction = "encoder"
            continue

        media_match = re.match(r"Media type '([^']+)':", stripped)
        if media_match:
            mime = media_match.group(1)
            continue

        comp_match = re.match(r'(Decoder|Encoder) "([^"]+)" supports', stripped)
        if comp_match:
            current = CodecRecord(direction=comp_match.group(1).lower(), mime=mime, name=comp_match.group(2))
            records.append(current)
            block = ""
            continue

        if current is None:
            continue

        if block:
            add_block_line(stripped)
            if "]" in stripped:
                block = ""
            continue

        if stripped.startswith("aliases:"):
            if stripped == "aliases: []":
                continue
            block = "aliases"
            if "[" in stripped and "]" in stripped:
                add_block_line(stripped)
                block = ""
            continue
        if stripped.startswith("profile/levels:"):
            if stripped == "profile/levels: []":
                continue
            block = "profile_levels"
            continue
        if stripped.startswith("colors:"):
            if stripped == "colors: []":
                continue
            block = "colors"
            continue
        if stripped.startswith("attributes:"):
            block = "attributes"
            continue
        if block == "attributes":
            # This is unreachable because block handling above consumes it, but
            # keep the parser shape obvious if Android changes indentation.
            continue

        attr_match = re.match(r"(encoder|vendor|software-only|hw-accelerated):\s*(\d+)", stripped)
        if attr_match:
            key = attr_match.group(1)
            value = attr_match.group(2)
            if key == "software-only":
                current.software_only = value
            elif key == "hw-accelerated":
                current.hw_accelerated = value
            else:
                setattr(current, key.replace("-", "_"), value)
            continue

        simple_match = re.match(r'(owner|hal name):\s*"([^"]*)"', stripped)
        if simple_match:
            if simple_match.group(1) == "owner":
                current.owner = simple_match.group(2)
            else:
                current.hal_name = simple_match.group(2)
            continue

        rank_match = re.match(r"rank:\s*(\S+)", stripped)
        if rank_match:
            current.rank = rank_match.group(1)
            continue

        detail_match = re.match(r'(string|int32_t)\s+([A-Za-z0-9_.-]+)\s+=\s+"?([^"]+?)"?$', stripped)
        if detail_match:
            key = detail_match.group(2)
            value = detail_match.group(3)
            if key.startswith("feature-"):
                current.features[key] = value
            else:
                current.details[key] = value

    # AOSP currently prints attributes as a bracket block. The generic block
    # parser above intentionally handles aliases/profile/colors first, so parse
    # attribute lines in a second pass over each component text for robustness.
    hydrate_attributes_from_text(records, text)
    return records


def hydrate_attributes_from_text(records: list[CodecRecord], text: str) -> None:
    starts = [
        (match.start(), match.group(1).lower(), match.group(2))
        for match in re.finditer(r'^\s*(Decoder|Encoder) "([^"]+)" supports', text, flags=re.MULTILINE)
    ]
    for idx, (start, _direction, name) in enumerate(starts):
        end = starts[idx + 1][0] if idx + 1 < len(starts) else len(text)
        chunk = text[start:end]
        record = next((item for item in records if item.name == name), None)
        if record is None:
            continue
        for key, attr in (
            ("encoder", "encoder"),
            ("vendor", "vendor"),
            ("software_only", "software-only"),
            ("hw_accelerated", "hw-accelerated"),
        ):
            match = re.search(rf"^\s*{re.escape(attr)}:\s*(\d+)", chunk, flags=re.MULTILINE)
            if match:
                setattr(record, key, match.group(1))


def write_codec_tsv(records: list[CodecRecord], out_dir: Path) -> None:
    path = out_dir / "codec_inventory.tsv"
    fields = [
        "direction",
        "mime",
        "name",
        "owner",
        "hal_name",
        "vendor",
        "software_only",
        "hw_accelerated",
        "rank",
        "qti",
        "secure",
        "low_latency",
        "tunneled",
        "hdr_like",
        "aliases",
        "profile_levels",
        "colors",
        "features",
        "bitrate_range",
        "size_range",
        "frame_rate_range",
        "max_concurrent_instances",
        "max_channel_count",
        "sample_rate_ranges",
    ]
    with path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
        writer.writeheader()
        for record in records:
            writer.writerow(
                {
                    "direction": record.direction,
                    "mime": record.mime,
                    "name": record.name,
                    "owner": record.owner,
                    "hal_name": record.hal_name,
                    "vendor": record.vendor,
                    "software_only": record.software_only,
                    "hw_accelerated": record.hw_accelerated,
                    "rank": record.rank,
                    "qti": int(record.qti),
                    "secure": int(record.secure),
                    "low_latency": int(record.low_latency),
                    "tunneled": int(record.tunneled),
                    "hdr_like": int(record.hdr_like),
                    "aliases": "|".join(record.aliases),
                    "profile_levels": "|".join(record.profile_levels),
                    "colors": "|".join(record.colors),
                    "features": "|".join(f"{k}={v}" for k, v in sorted(record.features.items())),
                    "bitrate_range": record.details.get("bitrate-range", ""),
                    "size_range": record.details.get("size-range", ""),
                    "frame_rate_range": record.details.get("frame-rate-range", ""),
                    "max_concurrent_instances": record.details.get("max-concurrent-instances", ""),
                    "max_channel_count": record.details.get("max-channel-count", ""),
                    "sample_rate_ranges": record.details.get("sample-rate-ranges", ""),
                }
            )


def write_mime_matrix(records: list[CodecRecord], out_dir: Path) -> None:
    grouped: dict[tuple[str, str], list[CodecRecord]] = defaultdict(list)
    for record in records:
        grouped[(record.direction, record.mime)].append(record)

    fields = [
        "direction",
        "mime",
        "total",
        "qti_hw",
        "qti_secure",
        "qti_low_latency",
        "software",
        "encoders",
        "hdr_or_10bit",
        "names",
    ]
    with (out_dir / "mime_matrix.tsv").open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
        writer.writeheader()
        for key in sorted(grouped):
            items = grouped[key]
            writer.writerow(
                {
                    "direction": key[0],
                    "mime": key[1],
                    "total": len(items),
                    "qti_hw": sum(1 for item in items if item.qti and item.hw_accelerated == "1"),
                    "qti_secure": sum(1 for item in items if item.qti and item.secure),
                    "qti_low_latency": sum(1 for item in items if item.qti and item.low_latency),
                    "software": sum(1 for item in items if item.software_only == "1"),
                    "encoders": sum(1 for item in items if item.direction == "encoder"),
                    "hdr_or_10bit": sum(1 for item in items if item.hdr_like),
                    "names": "|".join(item.name for item in items),
                }
            )


def summarize(records: list[CodecRecord], out_dir: Path) -> str:
    qti = [item for item in records if item.qti]
    software = [item for item in records if item.software_only == "1"]
    by_key = Counter((item.direction, item.owner, item.vendor, item.software_only, item.hw_accelerated) for item in records)
    qti_by_mime = defaultdict(list)
    for item in qti:
        qti_by_mime[(item.direction, item.mime)].append(item)

    lines: list[str] = [f"artifact={out_dir}"]
    lines.append(f"total_codecs={len(records)}")
    lines.append(f"qti_codecs={len(qti)}")
    lines.append(f"software_codecs={len(software)}")
    lines.append("")
    lines.append("counts_by_direction_owner_vendor_sw_hw:")
    for key, count in sorted(by_key.items()):
        lines.append(f"{key}: {count}")
    lines.append("")
    lines.append("qti_advertised_codecs:")
    for item in sorted(qti, key=lambda rec: (rec.direction, rec.mime, rec.name)):
        lines.append(
            "\t".join(
                [
                    item.direction,
                    item.mime,
                    item.name,
                    f"owner={item.owner}",
                    f"hw={item.hw_accelerated}",
                    f"vendor={item.vendor}",
                    f"secure={int(item.secure)}",
                    f"low_latency={int(item.low_latency)}",
                    f"rank={item.rank}",
                ]
            )
        )
    lines.append("")
    lines.append("mime_matrix_focus:")
    for key in sorted(qti_by_mime):
        items = qti_by_mime[key]
        lines.append(
            f"{key[0]}\t{key[1]}\tqti={len(items)}\t"
            f"secure={sum(1 for item in items if item.secure)}\t"
            f"low_latency={sum(1 for item in items if item.low_latency)}\t"
            f"names={'|'.join(item.name for item in items)}"
        )
    lines.append("")
    lines.append("missing_qti_audio_codec2=" + str(int(not any(item.qti and item.mime.startswith("audio/") for item in records))))
    lines.append("dolby_codec_entries=" + str(sum(1 for item in records if re.search(r"dolby|dax|dms|dvs", item.name, re.I))))
    return "\n".join(lines) + "\n"


def run_collection(args: argparse.Namespace) -> int:
    out_dir = args.artifact_dir
    out_dir.mkdir(parents=True, exist_ok=True)

    if args.from_dumpsys:
        text = args.from_dumpsys.read_text(encoding="utf-8", errors="replace")
        write(out_dir / "dumpsys_media_player.txt", text)
    else:
        capture_runtime(args.serial, out_dir)
        text = (out_dir / "dumpsys_media_player.txt").read_text(encoding="utf-8", errors="replace")

    records = parse_dumpsys_media_player(text)
    write_codec_tsv(records, out_dir)
    write_mime_matrix(records, out_dir)
    summary = summarize(records, out_dir)
    write(out_dir / "summary.txt", summary)
    print(out_dir)
    print(summary)
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", default=DEFAULT_SERIAL)
    parser.add_argument("--artifact-dir", type=Path, required=True)
    parser.add_argument(
        "--from-dumpsys",
        type=Path,
        help="Parse an existing dumpsys media.player file instead of using ADB.",
    )
    args = parser.parse_args()

    try:
        return run_collection(args)
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        args.artifact_dir.mkdir(parents=True, exist_ok=True)
        write(args.artifact_dir / "error.txt", f"{exc}\n")
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
