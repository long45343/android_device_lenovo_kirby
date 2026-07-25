#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: flash_tb321fu_slot_a_development.sh [--serial <serial>] [--product-out <dir>] [--init-boot-override <img>] [--vendor-boot-override <img>] [--stock-work-dir <dir>] [--reboot]

Flashes the current development image set onto slot A while preserving slot B.
When the current build does not produce system_dlkm.img / vendor_dlkm.img, this
script preserves the stock slot-A dlkm partitions from step 1.
Before flashing, the script runs the TB321FU boot-chain checker so stale or
structurally invalid build outputs fail before touching the device.
Expected workflow:
1. restore full stock with flash_tb321fu_full_stock_rom.sh
2. restore slot-B Lineage Recovery with flash_tb321fu_slot_b_lineage_recovery_working.sh
3. run this script to place the current development images on slot A
EOF
}

serial="HA2C5K1V"
product_out=""
vendor_boot_override=""
init_boot_override=""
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
    --vendor-boot-override)
      vendor_boot_override="$2"
      shift 2
      ;;
    --init-boot-override)
      init_boot_override="$2"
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
  product_out="$repo_root/out/target/product/kirby"
fi
product_out="$(cd "$product_out" && pwd)"
if [[ -n "$vendor_boot_override" ]]; then
  vendor_boot_override="$(cd "$(dirname "$vendor_boot_override")" && pwd)/$(basename "$vendor_boot_override")"
fi
if [[ -n "$init_boot_override" ]]; then
  init_boot_override="$(cd "$(dirname "$init_boot_override")" && pwd)/$(basename "$init_boot_override")"
fi
stock_work_dir="$(cd "$stock_work_dir" && pwd)"
checker_script="$repo_root/tools/tb321fu/check_boot_chain.py"
phase3_avb_script="$script_dir/generate_tb321fu_phase3_avb.sh"
effective_product_out="$product_out"
overlay_product_out=""

required_physical=(
  boot.img
  init_boot.img
  vendor_boot.img
  dtbo.img
)
required_logical=(
  odm.img
  product.img
  system.img
  system_ext.img
  vendor.img
)
optional_logical=(
  system_dlkm.img
  vendor_dlkm.img
)
overlay_passthrough=(
  recovery.img
  vbmeta.img
  vbmeta_system.img
)

for image in "${required_physical[@]}" "${required_logical[@]}"; do
  if [[ ! -f "$product_out/$image" ]]; then
    echo "Missing required development image: $product_out/$image" >&2
    exit 1
  fi
done

if [[ -n "$vendor_boot_override" || -n "$init_boot_override" ]]; then
  if [[ -n "$vendor_boot_override" && ! -f "$vendor_boot_override" ]]; then
    echo "Missing vendor_boot override image: $vendor_boot_override" >&2
    exit 1
  fi
  if [[ -n "$init_boot_override" && ! -f "$init_boot_override" ]]; then
    echo "Missing init_boot override image: $init_boot_override" >&2
    exit 1
  fi
  overlay_product_out="$(mktemp -d /tmp/tb321fu_product_out_overlay.XXXXXX)"
  trap 'if [[ -n "$overlay_product_out" ]]; then rm -rf "$overlay_product_out"; fi' EXIT
  for image in "${required_physical[@]}" "${required_logical[@]}"; do
    ln -sf "$product_out/$image" "$overlay_product_out/$image"
  done
  for image in "${optional_logical[@]}"; do
    if [[ -f "$product_out/$image" ]]; then
      ln -sf "$product_out/$image" "$overlay_product_out/$image"
    fi
  done
  for image in "${overlay_passthrough[@]}"; do
    if [[ -f "$product_out/$image" ]]; then
      ln -sf "$product_out/$image" "$overlay_product_out/$image"
    fi
  done
  if [[ -n "$vendor_boot_override" ]]; then
    ln -sf "$vendor_boot_override" "$overlay_product_out/vendor_boot.img"
  fi
  if [[ -n "$init_boot_override" ]]; then
    ln -sf "$init_boot_override" "$overlay_product_out/init_boot.img"
  fi
  effective_product_out="$overlay_product_out"
fi

phase3_avb_dir="$effective_product_out/phase3_avb"

if [[ ! -x "$phase3_avb_script" ]]; then
  chmod +x "$phase3_avb_script"
fi
mapfile -t generated_phase3_avb < <(
  "$phase3_avb_script" \
    --product-out "$effective_product_out" \
    --stock-work-dir "$stock_work_dir" \
    --output-dir "$phase3_avb_dir"
)
if [[ "${#generated_phase3_avb[@]}" -ne 2 ]]; then
  echo "Phase 3 AVB generation did not return vbmeta image paths" >&2
  exit 1
fi
phase3_vbmeta_img="${generated_phase3_avb[0]}"
phase3_vbmeta_system_img="${generated_phase3_avb[1]}"

if [[ "$skip_preflight" -eq 0 ]]; then
  if [[ ! -f "$checker_script" ]]; then
    echo "Missing preflight checker: $checker_script" >&2
    exit 1
  fi
  python3 "$checker_script" --product-out "$effective_product_out" --avb-dir "$phase3_avb_dir" --checks all
fi

wait_fastboot() {
  local output
  for _ in $(seq 1 20); do
    if output="$(timeout 2 "$fastboot_bin" -s "$serial" getvar is-userspace 2>&1)" &&
       grep -Fq 'is-userspace: no' <<<"$output"; then
      return 0
    fi
    sleep 1
  done
  echo "Timed out waiting for bootloader fastboot on $serial" >&2
  return 1
}

wait_fastbootd() {
  local output
  for _ in $(seq 1 20); do
    if output="$(timeout 2 "$fastboot_bin" -s "$serial" getvar is-userspace 2>&1)" &&
       grep -Fq 'is-userspace: yes' <<<"$output"; then
      return 0
    fi
    sleep 1
  done
  echo "Timed out waiting for fastbootd on $serial" >&2
  return 1
}

adb_state_ready() {
  case "$1" in
    device|recovery|sideload) return 0 ;;
    *) return 1 ;;
  esac
}

wait_adb() {
  local state
  for _ in $(seq 1 20); do
    if state="$(timeout 2 "$adb_bin" -s "$serial" get-state 2>/dev/null)" &&
       adb_state_ready "$state"; then
      return 0
    fi
    sleep 1
  done
  echo "Timed out waiting for adb on $serial" >&2
  return 1
}

transport=""
fastboot_userspace="$(timeout 2 "$fastboot_bin" -s "$serial" getvar is-userspace 2>&1 || true)"
if grep -Fq 'is-userspace: yes' <<<"$fastboot_userspace"; then
  transport="fastbootd"
elif grep -Fq 'is-userspace: no' <<<"$fastboot_userspace"; then
  transport="fastboot"
else
  adb_state="$(timeout 2 "$adb_bin" -s "$serial" get-state 2>/dev/null || true)"
  if adb_state_ready "$adb_state"; then
    transport="adb"
  fi
fi

if [[ "$transport" == "fastbootd" ]]; then
  "$fastboot_bin" -s "$serial" reboot bootloader
  wait_fastboot
elif [[ "$transport" == "fastboot" ]]; then
  :
else
  if [[ "$transport" != "adb" ]]; then
    wait_adb || {
      echo "Device $serial is not visible in adb or bootloader fastboot" >&2
      exit 1
    }
  fi
  adb_state="$(timeout 2 "$adb_bin" -s "$serial" get-state 2>/dev/null || true)"
  if adb_state_ready "$adb_state"; then
    "$adb_bin" -s "$serial" reboot bootloader
    wait_fastboot
  else
    echo "Device $serial is not visible in adb or bootloader fastboot" >&2
    exit 1
  fi
fi

echo "Flashing slot-A physical development images while keeping slot B as the boot path..."
"$fastboot_bin" -s "$serial" flash boot_a "$effective_product_out/boot.img"
"$fastboot_bin" -s "$serial" flash init_boot_a "$effective_product_out/init_boot.img"
"$fastboot_bin" -s "$serial" flash vendor_boot_a "$effective_product_out/vendor_boot.img"
"$fastboot_bin" -s "$serial" flash dtbo_a "$effective_product_out/dtbo.img"
"$fastboot_bin" -s "$serial" flash vbmeta_a "$phase3_vbmeta_img"
"$fastboot_bin" -s "$serial" flash vbmeta_system_a "$phase3_vbmeta_system_img"
"$fastboot_bin" -s "$serial" set_active b
"$fastboot_bin" -s "$serial" getvar current-slot 2>&1
"$fastboot_bin" -s "$serial" reboot recovery

wait_adb

echo "Entering fastbootd from slot-B recovery..."
"$adb_bin" -s "$serial" reboot fastboot

wait_fastbootd

echo "Flashing slot-A logical development images..."
"$fastboot_bin" -s "$serial" flash odm_a "$effective_product_out/odm.img"
"$fastboot_bin" -s "$serial" flash product_a "$effective_product_out/product.img"
"$fastboot_bin" -s "$serial" flash system_a "$effective_product_out/system.img"
"$fastboot_bin" -s "$serial" flash system_ext_a "$effective_product_out/system_ext.img"
"$fastboot_bin" -s "$serial" flash vendor_a "$effective_product_out/vendor.img"

for image in "${optional_logical[@]}"; do
  if [[ -f "$effective_product_out/$image" ]]; then
    partition="${image%.img}_a"
    "$fastboot_bin" -s "$serial" flash "$partition" "$effective_product_out/$image"
  else
    echo "Preserving existing ${image%.img}_a (stock baseline / Phase 3 prebuilt GKI path)."
  fi
done

"$fastboot_bin" -s "$serial" reboot bootloader
wait_fastboot

"$fastboot_bin" -s "$serial" set_active a
"$fastboot_bin" -s "$serial" getvar current-slot 2>&1

if [[ "$reboot_after" -eq 1 ]]; then
  "$fastboot_bin" -s "$serial" reboot
else
  echo "Slot-A development images flashed; device left in bootloader fastboot with slot a active."
fi
