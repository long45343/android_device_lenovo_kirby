#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"

exec "$script_dir/flash_tb321fu_slot_b_bundle.sh" \
  --bundle-dir "$repo_root/device_info/slot_b_lineage_recovery_battery_adb_20260708" \
  "$@"
