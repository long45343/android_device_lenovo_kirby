#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: run_tb321fu_deterministic_boot_attempt.sh [--serial <serial>] [--stock-work-dir <dir>]

Runs the deterministic TB321FU boot-attempt recipe:
1. restore full stock baseline
2. restore frozen slot-B Lineage Recovery
3. flash slot-A development images with preflight checks
4. erase rawdump
5. boot slot A and classify the result

Outcome classification:
- returned to bootloader fastboot with slot-unbootable:a=yes
  => the flashed slot-A image set is unbootable under the deterministic recipe
- adb on slot A with sys.boot_completed=1
  => boot succeeded
- recovery fallback / no transport
  => not yet enough to blame only the image set; inspect recovery reason,
     userdata/metadata state, or collect rawdump/pstore from slot B

Follow-up tools:
- diagnose_tb321fu_first_boot_state.sh
  => non-destructive first-boot classification
- repair_tb321fu_first_boot_state.sh
  => explicit, opt-in destructive repair helper for userdata recreation or
     metadata key-state removal
EOF
}

serial="HA2C5K1V"
stock_work_dir="/tmp/tb321fu_stock_full_rom"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="$2"
      shift 2
      ;;
    --stock-work-dir)
      stock_work_dir="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
host_fastboot="$repo_root/out/host/linux-x86/bin/fastboot"
host_adb="$repo_root/out/host/linux-x86/bin/adb"
if [[ -x "$host_fastboot" ]]; then
  fastboot_bin="$host_fastboot"
else
  fastboot_bin="$(command -v fastboot)"
fi
if [[ -x "$host_adb" ]]; then
  adb_bin="$host_adb"
else
  adb_bin="$(command -v adb)"
fi

"$script_dir/flash_tb321fu_full_stock_rom.sh" --serial "$serial" --work-dir "$stock_work_dir"
"$script_dir/flash_tb321fu_slot_b_lineage_recovery_working.sh" --serial "$serial"
"$script_dir/flash_tb321fu_slot_a_development.sh" --serial "$serial" --stock-work-dir "$stock_work_dir"

"$fastboot_bin" -s "$serial" erase rawdump
"$fastboot_bin" -s "$serial" set_active a
"$fastboot_bin" -s "$serial" getvar current-slot 2>&1
"$fastboot_bin" -s "$serial" reboot

for _ in $(seq 1 48); do
  fastboot_transport="$("$fastboot_bin" devices | awk -v serial="$serial" '$1 == serial { print $2 }' | head -n1)"
  adb_state="$("$adb_bin" devices | awk -v serial="$serial" 'NR > 1 && $1 == serial { print $2 }' | head -n1)"

  if [[ -n "$fastboot_transport" ]]; then
    current_slot="$("$fastboot_bin" -s "$serial" getvar current-slot 2>&1 | awk -F': ' '/current-slot:/ {print $2}' | tail -n1)"
    slot_unbootable="$("$fastboot_bin" -s "$serial" getvar slot-unbootable:a 2>&1 | awk -F': ' '/slot-unbootable:a:/ {print $2}' | tail -n1)"
    slot_successful="$("$fastboot_bin" -s "$serial" getvar slot-successful:a 2>&1 | awk -F': ' '/slot-successful:a:/ {print $2}' | tail -n1)"
    echo "RESULT transport=fastboot current-slot=${current_slot:-unknown} slot-unbootable:a=${slot_unbootable:-unknown} slot-successful:a=${slot_successful:-unknown}"
    if [[ "$slot_unbootable" == "yes" ]]; then
      echo "CLASSIFICATION deterministic-image-failure"
      exit 2
    fi
    echo "CLASSIFICATION fastboot-return-inconclusive"
    exit 3
  fi

  if [[ -n "$adb_state" ]]; then
    slot="$("$adb_bin" -s "$serial" shell getprop ro.boot.slot_suffix 2>/dev/null | tr -d '\r')"
    product="$("$adb_bin" -s "$serial" shell getprop ro.product.device 2>/dev/null | tr -d '\r')"
    boot_completed="$("$adb_bin" -s "$serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')"
    bootmode="$("$adb_bin" -s "$serial" shell getprop ro.bootmode 2>/dev/null | tr -d '\r')"
    lineage="$("$adb_bin" -s "$serial" shell getprop ro.lineage.version 2>/dev/null | tr -d '\r')"
    echo "RESULT transport=adb state=$adb_state slot=$slot product=$product boot_completed=$boot_completed bootmode=$bootmode lineage=$lineage"
    if [[ "$adb_state" == "device" && "$slot" == "_a" && "$boot_completed" == "1" ]]; then
      echo "CLASSIFICATION boot-succeeded"
      exit 0
    fi
    echo "NEXT diagnose: $script_dir/diagnose_tb321fu_first_boot_state.sh --serial $serial"
    echo "CLASSIFICATION adb-visible-but-not-fully-booted"
    exit 4
  fi

  sleep 5
done

echo "RESULT transport=none"
echo "NEXT diagnose: $script_dir/diagnose_tb321fu_first_boot_state.sh --serial $serial"
echo "CLASSIFICATION no-transport-inconclusive"
exit 5
