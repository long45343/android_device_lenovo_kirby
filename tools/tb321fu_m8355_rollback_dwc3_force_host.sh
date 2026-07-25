#!/usr/bin/env bash
set -euo pipefail

serial="${SERIAL:-HA2C5K1V}"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
vendor_boot_img="${VENDOR_BOOT_IMG:-/mnt/ssd2/tb321fu_image_backups/m8354_pre_vendorboot_20260712_183116/vendor_boot.img}"
vbmeta_img="${VBMETA_IMG:-/mnt/ssd2/tb321fu_image_backups/m8352_dwc3_binary_override_flash_20260712_182319/phase3_avb/vbmeta.img}"
fastboot_bin="${FASTBOOT:-fastboot}"

if [[ ! -f "$vendor_boot_img" ]]; then
  echo "missing vendor_boot rollback image: $vendor_boot_img" >&2
  exit 2
fi
if [[ ! -f "$vbmeta_img" ]]; then
  echo "missing vbmeta rollback image: $vbmeta_img" >&2
  exit 2
fi

product_out="$($fastboot_bin -s "$serial" getvar product 2>&1 || true)"
echo "$product_out"
if ! grep -q 'product: kirby' <<<"$product_out"; then
  echo "device is not visible as kirby fastboot on serial $serial" >&2
  exit 3
fi

slot_out="$($fastboot_bin -s "$serial" getvar current-slot 2>&1 || true)"
echo "$slot_out"
slot="$(awk -F': ' '/current-slot:/ {print $2}' <<<"$slot_out" | tr -d '[:space:]')"
if [[ "$slot" != "a" ]]; then
  echo "unexpected current slot: ${slot:-unknown}; refusing rollback flash" >&2
  exit 4
fi

set -x
"$fastboot_bin" -s "$serial" flash vendor_boot_a "$vendor_boot_img"
"$fastboot_bin" -s "$serial" flash vbmeta_a "$vbmeta_img"
"$fastboot_bin" -s "$serial" reboot
