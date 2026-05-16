#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: flash_tb321fu_full_stock_rom.sh [--serial <serial>] [--stock-zip <zip>] [--work-dir <dir>] [--flash-pvmfw]

Restores the TB321FU stock OS baseline by:
1. flashing non-dynamic partitions in bootloader fastboot
2. rebooting to fastbootd
3. reconstructing and flashing the stock physical super image
4. returning to bootloader fastboot and setting the active slot to a
EOF
}

serial="HA2C5K1V"
stock_zip=""
work_dir="/tmp/tb321fu_stock_full_rom"
flash_pvmfw=0
super_sparse_img_name="super_stock.sparse.img"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="$2"
      shift 2
      ;;
    --stock-zip)
      stock_zip="$2"
      shift 2
      ;;
    --work-dir)
      work_dir="$2"
      shift 2
      ;;
    --flash-pvmfw)
      flash_pvmfw=1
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
if [[ -z "$stock_zip" ]]; then
  stock_zip="$repo_root/stock_rom/TB321FU_ZUI_16.1.11.187_UNOFFICAL.zip"
fi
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
unzip_bin="$(command -v unzip)"

if [[ ! -f "$stock_zip" ]]; then
  echo "Missing stock zip: $stock_zip" >&2
  exit 1
fi

mkdir -p "$work_dir"
work_dir="$(cd "$work_dir" && pwd)"

required_images=(
  boot.img
  init_boot.img
  vendor_boot.img
  dtbo.img
  vbmeta.img
  vbmeta_system.img
  recovery.img
  pvmfw.img
  super_1.img
  super_2.img
  super_3.img
  super_4.img
  super_5.img
  super_6.img
  super_7.img
  super_8.img
)

stock_image_prefix="$("$unzip_bin" -Z1 "$stock_zip" | awk '/\/image\/boot\.img$/ { sub(/boot\.img$/, "", $0); print; exit }')"
if [[ -z "$stock_image_prefix" ]]; then
  echo "Could not locate stock image directory inside $stock_zip" >&2
  exit 1
fi

zip_members=()
for image in "${required_images[@]}"; do
  zip_members+=("${stock_image_prefix}${image}")
done

"$unzip_bin" -oj "$stock_zip" "${zip_members[@]}" -d "$work_dir" >/dev/null

for image in "${required_images[@]}"; do
  if [[ ! -f "$work_dir/$image" ]]; then
    echo "Missing extracted stock image: $work_dir/$image" >&2
    exit 1
  fi
done

wait_fastboot() {
  for _ in $(seq 1 90); do
    if "$fastboot_bin" devices | awk -v serial="$serial" '$1 == serial { print $2 }' | grep -Fxq 'fastboot'; then
      return 0
    fi
    sleep 2
  done
  echo "Timed out waiting for fastboot on $serial" >&2
  return 1
}

wait_fastbootd() {
  for _ in $(seq 1 90); do
    if "$fastboot_bin" devices | awk -v serial="$serial" '$1 == serial { print $2 }' | grep -Fxq 'fastbootd'; then
      return 0
    fi
    sleep 2
  done
  echo "Timed out waiting for fastbootd on $serial" >&2
  return 1
}

build_sparse_super_image() {
  local raw_super="$work_dir/super_stock.raw"
  local sparse_super="$work_dir/$super_sparse_img_name"
  local img2simg_bin="$repo_root/out/host/linux-x86/bin/img2simg"

  if [[ ! -x "$img2simg_bin" ]]; then
    img2simg_bin="$(command -v img2simg)"
  fi

  if [[ ! -x "$img2simg_bin" ]]; then
    echo "Missing img2simg tool" >&2
    exit 1
  fi

  rm -f "$raw_super" "$sparse_super"
  truncate -s 13958643712 "$raw_super"

  # Offsets come from the stock rawprogram_unsparse0.xml and rebuild the stock
  # physical super image that contains LP metadata plus populated _a partitions.
  for spec in \
    "super_1.img:0" \
    "super_2.img:256" \
    "super_3.img:512" \
    "super_4.img:274176" \
    "super_5.img:1987072" \
    "super_6.img:1990144" \
    "super_7.img:2142464" \
    "super_8.img:2510336"; do
    local image="${spec%%:*}"
    local sector="${spec##*:}"
    dd if="$work_dir/$image" of="$raw_super" bs=4096 seek="$sector" conv=notrunc status=none
  done

  "$img2simg_bin" "$raw_super" "$sparse_super"
}

transport="$("$fastboot_bin" devices | awk -v serial="$serial" '$1 == serial { print $2 }' | head -n1)"

if [[ "$transport" == "fastboot" || "$transport" == "fastbootd" ]]; then
  if [[ "$transport" == "fastbootd" ]]; then
    "$fastboot_bin" -s "$serial" reboot bootloader
    wait_fastboot
  fi
elif "$adb_bin" devices | awk 'NR > 1 {print $1}' | grep -Fxq "$serial"; then
  "$adb_bin" -s "$serial" reboot bootloader
  wait_fastboot
else
  echo "Device $serial is not visible in adb or fastboot" >&2
  exit 1
fi

echo "Flashing stock non-dynamic partitions in bootloader fastboot..."
if [[ "$flash_pvmfw" -eq 1 ]]; then
  "$fastboot_bin" -s "$serial" flash pvmfw "$work_dir/pvmfw.img"
else
  echo "Skipping pvmfw rewrite; leaving the current partition contents untouched."
fi

for slot in a b; do
  "$fastboot_bin" -s "$serial" flash "boot_${slot}" "$work_dir/boot.img"
  "$fastboot_bin" -s "$serial" flash "init_boot_${slot}" "$work_dir/init_boot.img"
  "$fastboot_bin" -s "$serial" flash "vendor_boot_${slot}" "$work_dir/vendor_boot.img"
  "$fastboot_bin" -s "$serial" flash "dtbo_${slot}" "$work_dir/dtbo.img"
  "$fastboot_bin" -s "$serial" flash "vbmeta_${slot}" "$work_dir/vbmeta.img"
  "$fastboot_bin" -s "$serial" flash "vbmeta_system_${slot}" "$work_dir/vbmeta_system.img"
  "$fastboot_bin" -s "$serial" flash "recovery_${slot}" "$work_dir/recovery.img"
done

"$fastboot_bin" -s "$serial" set_active a
"$fastboot_bin" -s "$serial" getvar current-slot 2>&1
"$fastboot_bin" -s "$serial" reboot fastboot

wait_fastbootd

echo "Reconstructing stock sparse super image..."
build_sparse_super_image

echo "Flashing stock physical super image in fastbootd..."
"$fastboot_bin" -s "$serial" flash super "$work_dir/$super_sparse_img_name"

"$fastboot_bin" -s "$serial" reboot bootloader
wait_fastboot
"$fastboot_bin" -s "$serial" set_active a
"$fastboot_bin" -s "$serial" getvar current-slot 2>&1
echo "Stock restore complete; active slot is a."
