#!/usr/bin/env python3
"""Generate a hash manifest for TB321FU component-validation artifacts."""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import os
from dataclasses import dataclass
from pathlib import Path


DEFAULT_ARTIFACT_ROOT = Path(
    "/home/romanov/.copilot/session-state/"
    "882a75e5-bf85-4c59-9caf-8788633d2130/files"
)

LANE_PREFIXES = [
    "component_validation_preflight_",
    "camera_matrix_",
    "display_input_matrix_",
    "wifi_matrix_",
    "battery_charging_",
    "power_folio_",
    "audio_matrix_",
    "usb_matrix_",
    "app_matrix_",
]

COMPONENT_BY_PREFIX = {
    "component_validation_preflight_": "Preflight",
    "camera_matrix_": "Camera M8.159",
    "display_input_matrix_": "Display/Input M8.166",
    "wifi_matrix_": "Wi-Fi M8.163",
    "battery_charging_": "Battery/Charging M8.167",
    "power_folio_": "Power/Folio M8.160",
    "audio_matrix_": "Audio/Bluetooth/Media M8.161",
    "usb_matrix_": "USB M8.162",
    "app_matrix_": "Apps/Google Photos M8.164",
}


@dataclass(frozen=True)
class ManifestEntry:
    rel_path: str
    kind: str
    size: int
    sha256: str
    target: str


@dataclass(frozen=True)
class ArtifactManifest:
    path: Path
    component: str
    entries: list[ManifestEntry]

    @property
    def total_bytes(self) -> int:
        return sum(entry.size for entry in self.entries if entry.kind == "file")

    @property
    def digest(self) -> str:
        hasher = hashlib.sha256()
        for entry in self.entries:
            hasher.update(entry.rel_path.encode("utf-8", errors="surrogateescape"))
            hasher.update(b"\0")
            hasher.update(entry.kind.encode("ascii"))
            hasher.update(b"\0")
            hasher.update(str(entry.size).encode("ascii"))
            hasher.update(b"\0")
            hasher.update(entry.sha256.encode("ascii"))
            hasher.update(b"\0")
            hasher.update(entry.target.encode("utf-8", errors="surrogateescape"))
            hasher.update(b"\n")
        return hasher.hexdigest()


def sha256_file(path: Path) -> str:
    hasher = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            hasher.update(chunk)
    return hasher.hexdigest()


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8", errors="surrogateescape")).hexdigest()


def component_name(path: Path) -> str:
    for prefix, component in COMPONENT_BY_PREFIX.items():
        if path.name.startswith(prefix):
            return component
    name = path.name
    for token, component in [
        ("component_validation_preflight", "Preflight"),
        ("display_input", "Display/Input M8.166"),
        ("wifi", "Wi-Fi M8.163"),
        ("battery", "Battery/Charging M8.167"),
        ("power_folio", "Power/Folio M8.160"),
        ("audio", "Audio/Bluetooth/Media M8.161"),
        ("usb", "USB M8.162"),
        ("app", "Apps/Google Photos M8.164"),
    ]:
        if token in name:
            return component
    return "Unknown"


def artifact_dirs(
    artifact_root: Path,
    since: str | None,
    explicit_artifacts: list[Path] | None = None,
) -> list[Path]:
    dirs: list[Path] = []
    if not artifact_root.exists():
        dirs = []
    else:
        dirs = [
            path for path in sorted(artifact_root.iterdir())
            if path.is_dir() and any(path.name.startswith(prefix) for prefix in LANE_PREFIXES)
        ]
    if since:
        dirs = [path for path in dirs if path.name >= since]
    if explicit_artifacts:
        dirs.extend(path for path in explicit_artifacts if path.is_dir())
    unique: dict[str, Path] = {}
    for path in dirs:
        unique[str(safe_resolve(path))] = path
    return [unique[key] for key in sorted(unique)]


def safe_resolve(path: Path) -> Path:
    try:
        return path.resolve(strict=False)
    except OSError:
        return path.absolute()


def should_skip(path: Path, output: Path) -> bool:
    return safe_resolve(path) == output


def entry_for_path(path: Path, artifact: Path) -> ManifestEntry:
    stat_result = path.lstat()
    rel_path = str(path.relative_to(artifact))

    if path.is_symlink():
        target = os.readlink(path)
        return ManifestEntry(
            rel_path=rel_path,
            kind="symlink",
            size=stat_result.st_size,
            sha256=sha256_text(target),
            target=target,
        )

    if path.is_file():
        return ManifestEntry(
            rel_path=rel_path,
            kind="file",
            size=stat_result.st_size,
            sha256=sha256_file(path),
            target="",
        )

    return ManifestEntry(
        rel_path=rel_path,
        kind="other",
        size=stat_result.st_size,
        sha256="-",
        target="",
    )


def collect_entries(artifact: Path, output: Path) -> list[ManifestEntry]:
    entries: list[ManifestEntry] = []
    for dirpath, dirnames, filenames in os.walk(artifact, topdown=True, followlinks=False):
        dirnames.sort()
        filenames.sort()
        current = Path(dirpath)

        for dirname in list(dirnames):
            child = current / dirname
            if child.is_symlink():
                entries.append(entry_for_path(child, artifact))

        for filename in filenames:
            child = current / filename
            if should_skip(child, output):
                continue
            entries.append(entry_for_path(child, artifact))

    return sorted(entries, key=lambda entry: entry.rel_path)


def collect_manifests(
    artifact_root: Path,
    since: str | None,
    output: Path,
    explicit_artifacts: list[Path] | None = None,
) -> list[ArtifactManifest]:
    return [
        ArtifactManifest(
            path=artifact,
            component=component_name(artifact),
            entries=collect_entries(artifact, output),
        )
        for artifact in artifact_dirs(artifact_root, since, explicit_artifacts)
    ]


def rel(path: Path, root: Path) -> str:
    try:
        return str(path.relative_to(root))
    except ValueError:
        return str(path)


def md_escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace("|", "\\|").replace("\n", "\\n")


def render_markdown(manifests: list[ArtifactManifest], artifact_root: Path, since: str | None) -> str:
    now = dt.datetime.now(dt.timezone.utc).astimezone().isoformat(timespec="seconds")
    total_files = sum(len(manifest.entries) for manifest in manifests)
    total_bytes = sum(manifest.total_bytes for manifest in manifests)

    rollup = hashlib.sha256()
    for manifest in manifests:
        rollup.update(rel(manifest.path, artifact_root).encode("utf-8", errors="surrogateescape"))
        rollup.update(b"\0")
        rollup.update(manifest.component.encode("utf-8"))
        rollup.update(b"\0")
        rollup.update(manifest.digest.encode("ascii"))
        rollup.update(b"\n")

    lines = [
        "# TB321FU component validation artifact manifest",
        "",
        f"- generated_at: `{now}`",
        f"- artifact_root: `{artifact_root}`",
        f"- since: `{since or '(none)'}`",
        f"- artifact_count: `{len(manifests)}`",
        f"- entry_count: `{total_files}`",
        f"- file_content_bytes: `{total_bytes}`",
        f"- manifest_rollup_sha256: `{rollup.hexdigest()}`",
        "",
        "Hash rules:",
        "",
        "- Regular files are hashed with SHA-256 over file contents.",
        "- Symlinks are hashed with SHA-256 over the UTF-8 link target string.",
        "- Non-regular entries are listed without content hash.",
        "- Artifact digests are deterministic rollups of relative path, kind, size,",
        "  SHA-256, and symlink target fields.",
        "",
    ]

    if not manifests:
        lines.extend(["## artifacts", "", "No matching component matrix artifacts found.", ""])
        return "\n".join(lines).rstrip() + "\n"

    lines.extend([
        "## artifact summaries",
        "",
        "| artifact | component | entries | file bytes | artifact digest |",
        "| --- | --- | ---: | ---: | --- |",
    ])
    for manifest in manifests:
        lines.append(
            "| "
            + " | ".join(
                [
                    f"`{md_escape(rel(manifest.path, artifact_root))}`",
                    md_escape(manifest.component),
                    str(len(manifest.entries)),
                    str(manifest.total_bytes),
                    f"`{manifest.digest}`",
                ]
            )
            + " |"
        )
    lines.append("")

    lines.append("## file manifests")
    lines.append("")
    for manifest in manifests:
        artifact_label = rel(manifest.path, artifact_root)
        lines.extend([
            f"### `{artifact_label}`",
            "",
            f"- component: `{manifest.component}`",
            f"- entries: `{len(manifest.entries)}`",
            f"- file_content_bytes: `{manifest.total_bytes}`",
            f"- artifact_digest: `{manifest.digest}`",
            "",
        ])
        if not manifest.entries:
            lines.extend(["No files found.", ""])
            continue

        lines.extend([
            "| path | kind | bytes | sha256 | target |",
            "| --- | --- | ---: | --- | --- |",
        ])
        for entry in manifest.entries:
            lines.append(
                "| "
                + " | ".join(
                    [
                        f"`{md_escape(entry.rel_path)}`",
                        entry.kind,
                        str(entry.size),
                        f"`{entry.sha256}`",
                        md_escape(entry.target),
                    ]
                )
                + " |"
            )
        lines.append("")

    return "\n".join(lines).rstrip() + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifact-root", type=Path, default=DEFAULT_ARTIFACT_ROOT)
    parser.add_argument(
        "--since",
        help="Only include artifact directory names lexically >= this value.",
    )
    parser.add_argument(
        "--artifact-dir",
        type=Path,
        action="append",
        default=[],
        help="Explicit artifact directory to include even when its name does not use a standard lane prefix. May be repeated.",
    )
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    output = safe_resolve(args.output)
    manifests = collect_manifests(args.artifact_root, args.since, output, args.artifact_dir)
    text = render_markdown(manifests, args.artifact_root, args.since)

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(text, encoding="utf-8")
    print(args.output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
