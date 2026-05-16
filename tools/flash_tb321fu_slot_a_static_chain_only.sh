#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: flash_tb321fu_slot_a_static_chain_only.sh [--serial <serial>] [--product-out <dir>] [--stock-work-dir <dir>] [--reboot]

Flash only the current slot-A static chain while preserving stock logical
partitions on slot A and preserving the frozen slot-B safe recovery path.

Flashed to slot A:
- boot
- init_boot
- vendor_boot
- dtbo
- vbmeta (generated against stock logical partitions)
- vbmeta_system (generated against stock logical partitions)

Expected workflow:
1. restore full stock with flash_tb321fu_full_stock_rom.sh
2. restore slot-B Lineage Recovery with flash_tb321fu_slot_b_lineage_recovery_working.sh
3. run this script to test the current static chain in isolation
EOF
}

serial="HA2C5K1V"
product_out=""
stock_work_dir="/tmp/tb321fu_stock_full_rom"
reboot_after=0
skip_preflight=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="$2"
      shift 2
      ;;
    --product-out)
      product_out="$2"
      shift 2
      ;;
    --stock-work-dir)
      stock_work_dir="$2"
      shift 2
      ;;
    --reboot)
      reboot_after=1
      shift
      ;;
    --skip-preflight)
      skip_preflight=1
      shift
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

if [[ -z "$product_out" ]]; then
  product_out="$repo_root/out/target/product/TB321FU"
fi
product_out="$(cd "$product_out" && pwd)"
stock_work_dir="$(cd "$stock_work_dir" && pwd)"
checker_script="$repo_root/tools/tb321fu/check_boot_chain.py"
phase3_avb_script="$script_dir/generate_tb321fu_phase3_avb.sh"
phase3_avb_dir="$product_out/phase3_avb_stock_logicals"

required_physical=(
  boot.img
  init_boot.img
  vendor_boot.img
  dtbo.img
)
for image in "${required_physical[@]}"; do
  if [[ ! -f "$product_out/$image" ]]; then
    echo "Missing required static-chain image: $product_out/$image" >&2
    exit 1
  fi
done

if [[ "$skip_preflight" -eq 0 ]]; then
  if [[ ! -f "$checker_script" ]]; then
    echo "Missing preflight checker: $checker_script" >&2
    exit 1
  fi
  python3 "$checker_script" --checks all
fi

if [[ ! -x "$phase3_avb_script" ]]; then
  chmod +x "$phase3_avb_script"
fi
mapfile -t generated_phase3_avb < <(
  "$phase3_avb_script" \
    --product-out "$product_out" \
    --stock-work-dir "$stock_work_dir" \
    --output-dir "$phase3_avb_dir" \
    --logical-source stock
)
if [[ "${#generated_phase3_avb[@]}" -ne 2 ]]; then
  echo "Static-chain AVB generation did not return vbmeta image paths" >&2
  exit 1
fi
phase3_vbmeta_img="${generated_phase3_avb[0]}"
phase3_vbmeta_system_img="${generated_phase3_avb[1]}"

wait_fastboot() {
  for _ in $(seq 1 30); do
    if "$fastboot_bin" devices | awk -v serial="$serial" '$1 == serial { print $2 }' | grep -Fxq 'fastboot'; then
      return 0
    fi
    sleep 2
  done
  echo "Timed out waiting for bootloader fastboot on $serial" >&2
  return 1
}

wait_adb() {
  for _ in $(seq 1 30); do
    if "$adb_bin" devices | awk -v serial="$serial" 'NR > 1 && $1 == serial { found=1 } END { exit(found ? 0 : 1) }'; then
      return 0
    fi
    sleep 2
  done
  echo "Timed out waiting for adb on $serial" >&2
  return 1
}

transport="$("$fastboot_bin" devices | awk -v serial="$serial" '$1 == serial { print $2 }' | head -n1)"

if [[ "$transport" == "fastbootd" ]]; then
  "$fastboot_bin" -s "$serial" reboot bootloader
  wait_fastboot
elif [[ "$transport" == "fastboot" ]]; then
  :
else
  wait_adb
  if "$adb_bin" devices | awk -v serial="$serial" 'NR > 1 && $1 == serial { found=1 } END { exit(found ? 0 : 1) }'; then
    "$adb_bin" -s "$serial" reboot bootloader
    wait_fastboot
  else
    echo "Device $serial is not visible in adb or bootloader fastboot" >&2
    exit 1
  fi
fi

echo "Flashing slot-A static-chain-only images while preserving stock logical partitions..."
"$fastboot_bin" -s "$serial" flash boot_a "$product_out/boot.img"
"$fastboot_bin" -s "$serial" flash init_boot_a "$product_out/init_boot.img"
"$fastboot_bin" -s "$serial" flash vendor_boot_a "$product_out/vendor_boot.img"
"$fastboot_bin" -s "$serial" flash dtbo_a "$product_out/dtbo.img"
"$fastboot_bin" -s "$serial" flash vbmeta_a "$phase3_vbmeta_img"
"$fastboot_bin" -s "$serial" flash vbmeta_system_a "$phase3_vbmeta_system_img"
"$fastboot_bin" -s "$serial" set_active a
"$fastboot_bin" -s "$serial" getvar current-slot 2>&1

if [[ "$reboot_after" -eq 1 ]]; then
  "$fastboot_bin" -s "$serial" reboot
else
  echo "Slot-A static chain flashed; device left in bootloader fastboot with slot a active."
fi
