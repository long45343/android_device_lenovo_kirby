#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tb321fu_closure_dashboard.sh [options]

Options:
  --packet-dir DIR      Closure packet directory.
  --pending-only        Include pending/failed/ambiguous field details.
  --paths-only          Print only key file/helper paths.
  -h, --help            Show this help.

This helper is read-only. It does not use adb, fastboot, reboot, launch apps,
modify packet values, build, flash, wipe data, modify metadata, inspect
userdata, switch slots, or operate slot-B Recovery.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
pending_only=0
paths_only=0

while (($#)); do
  case "$1" in
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --pending-only)
      pending_only=1
      shift
      ;;
    --paths-only)
      paths_only=1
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

remaining_helper="device/lenovo/kirby/tools/tb321fu_remaining_human_checks.sh"
pending_helper="device/lenovo/kirby/tools/tb321fu_closure_packet_pending_fields.sh"
queue_helper="device/lenovo/kirby/tools/tb321fu_current_hardening_queue.sh"
prime_transfer_helper="device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh"

remaining_file="${packet_dir}/REMAINING_HUMAN_CHECKS_M8915.md"
summary_file="${packet_dir}/summary.txt"
queue_file="${packet_dir}/HARDENING_QUEUE.md"
next_actions_file="${packet_dir}/NEXT_HUMAN_ACTIONS.md"

cat <<EOF
packet_dir=${packet_dir}
device_operation=none
remaining_human_checks=${remaining_file}
summary=${summary_file}
hardening_queue=${queue_file}
next_human_actions=${next_actions_file}
remaining_human_checks_helper=${remaining_helper}
pending_fields_helper=${pending_helper}
hardening_queue_helper=${queue_helper}
prime_retest_transfer_helper=${prime_transfer_helper}
EOF

if (( paths_only )); then
  exit 0
fi

printf '\n## Pending field summary\n\n'
pending_args=(--packet-dir "${packet_dir}")
if (( pending_only )); then
  pending_args+=(--pending-only)
fi
"${pending_helper}" "${pending_args[@]}"

printf '\n## Remaining human checks\n\n'
"${remaining_helper}" --packet-dir "${packet_dir}"
