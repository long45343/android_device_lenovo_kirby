#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: flash_tb321fu_slot_a_vendor_only.sh [--serial <serial>] [--product-out <dir>] [--phase3-avb-dir <dir>] [--include-odm] [--reboot] [--skip-preflight]

Flashes vendor_a from the current product output while preserving slot-B
LineageOS Recovery as the safe path. When --include-odm is supplied, odm_a is
also flashed from the same product output. When --phase3-avb-dir is supplied,
the matching phase3 top-level vbmeta.img is flashed to vbmeta_a in the same
lane. This is intended for small vendor/odm updates from a slot-A bring-up
image, especially when physical/boot images and userdata/metadata must remain
untouched.
EOF
}

serial="HA2C5K1V"
product_out=""
phase3_avb_dir=""
include_odm=0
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
    --phase3-avb-dir)
      phase3_avb_dir="$2"
      shift 2
      ;;
    --include-odm)
      include_odm=1
      shift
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
  product_out="$repo_root/out/target/product/kirby"
fi
product_out="$(cd "$product_out" && pwd)"
vendor_img="$product_out/vendor.img"
odm_img="$product_out/odm.img"
phase3_vbmeta_img=""
checker_script="$repo_root/tools/tb321fu/check_boot_chain.py"

if [[ ! -f "$vendor_img" ]]; then
  echo "Missing required vendor image: $vendor_img" >&2
  exit 1
fi
if [[ "$include_odm" -eq 1 && ! -f "$odm_img" ]]; then
  echo "Missing required odm image: $odm_img" >&2
  exit 1
fi
if [[ -n "$phase3_avb_dir" ]]; then
  phase3_avb_dir="$(cd "$phase3_avb_dir" && pwd)"
  phase3_vbmeta_img="$phase3_avb_dir/vbmeta.img"
  if [[ ! -f "$phase3_vbmeta_img" ]]; then
    echo "Missing phase3 top-level vbmeta image: $phase3_vbmeta_img" >&2
    exit 1
  fi
fi

if [[ "$skip_preflight" -eq 0 ]]; then
  if [[ ! -f "$checker_script" ]]; then
    echo "Missing preflight checker: $checker_script" >&2
    exit 1
  fi
  if [[ -n "$phase3_avb_dir" ]]; then
    python3 "$checker_script" --product-out "$product_out" --avb-dir "$phase3_avb_dir" --checks all
  else
    python3 "$checker_script" --product-out "$product_out" --checks all
  fi
fi

adb_visible() {
  "$adb_bin" devices | awk -v serial="$serial" 'NR > 1 && $1 == serial { found=1 } END { exit(found ? 0 : 1) }'
}

fastboot_transport() {
  "$fastboot_bin" devices | awk -v serial="$serial" '$1 == serial { print $2 }' | head -n1
}

wait_adb() {
  for _ in $(seq 1 30); do
    if adb_visible; then
      return 0
    fi
    sleep 2
  done
  echo "Timed out waiting for adb on $serial" >&2
  return 1
}

wait_fastboot() {
  for _ in $(seq 1 30); do
    if [[ "$(fastboot_transport)" == "fastboot" ]]; then
      return 0
    fi
    sleep 2
  done
  echo "Timed out waiting for bootloader fastboot on $serial" >&2
  return 1
}

wait_fastbootd() {
  for _ in $(seq 1 30); do
    if [[ "$(fastboot_transport)" == "fastbootd" ]]; then
      return 0
    fi
    sleep 2
  done
  echo "Timed out waiting for fastbootd on $serial" >&2
  return 1
}

enter_fastbootd() {
  transport="$(fastboot_transport)"
  if [[ "$transport" == "fastbootd" ]]; then
    return 0
  fi
  if [[ "$transport" == "fastboot" ]]; then
    echo "Bootloader fastboot detected; entering slot-B Recovery then fastbootd..."
    "$fastboot_bin" -s "$serial" set_active b
    "$fastboot_bin" -s "$serial" reboot recovery
    wait_adb
    "$adb_bin" -s "$serial" reboot fastboot
    wait_fastbootd
    return 0
  fi
  if adb_visible; then
    echo "ADB detected; entering bootloader fastboot first, then slot-B Recovery fastbootd..."
    "$adb_bin" -s "$serial" reboot bootloader
    wait_fastboot
    "$fastboot_bin" -s "$serial" set_active b
    "$fastboot_bin" -s "$serial" reboot recovery
    wait_adb
    "$adb_bin" -s "$serial" reboot fastboot
    wait_fastbootd
    return 0
  fi
  echo "Device $serial is not visible in adb, bootloader fastboot, or fastbootd" >&2
  return 1
}

enter_fastbootd

if [[ "$include_odm" -eq 1 ]]; then
  echo "Flashing odm_a from $odm_img..."
  "$fastboot_bin" -s "$serial" flash odm_a "$odm_img"
fi

echo "Flashing vendor_a from $vendor_img..."
"$fastboot_bin" -s "$serial" flash vendor_a "$vendor_img"

"$fastboot_bin" -s "$serial" reboot bootloader
wait_fastboot
if [[ -n "$phase3_vbmeta_img" ]]; then
  echo "Flashing matching phase3 vbmeta_a from $phase3_vbmeta_img..."
  "$fastboot_bin" -s "$serial" flash vbmeta_a "$phase3_vbmeta_img"
fi
"$fastboot_bin" -s "$serial" set_active a
"$fastboot_bin" -s "$serial" getvar current-slot 2>&1

if [[ "$reboot_after" -eq 1 ]]; then
  "$fastboot_bin" -s "$serial" reboot
else
  echo "vendor_a flashed; device left in bootloader fastboot with slot a active."
fi
