#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tb321fu_remaining_human_checks.sh [options]

Options:
  --packet-dir DIR   Closure packet directory.
  --path-only        Print only the checklist path.
  -h, --help         Show this help.

This helper is read-only. It does not use adb, fastboot, reboot, launch apps,
modify packet values, or touch device state.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
path_only=0

while (($#)); do
  case "$1" in
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --path-only)
      path_only=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

checklist="${packet_dir}/REMAINING_HUMAN_CHECKS_M8915.md"

if [[ ! -f "${checklist}" ]]; then
  echo "missing remaining human checks checklist: ${checklist}" >&2
  echo "expected_packet=${packet_dir}" >&2
  exit 1
fi

if (( path_only )); then
  printf '%s\n' "${checklist}"
  exit 0
fi

cat <<EOF
remaining_human_checks=${checklist}
packet_dir=${packet_dir}
device_operation=none

EOF

cat "${checklist}"
