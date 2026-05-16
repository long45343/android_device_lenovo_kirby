#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: flash_tb321fu_slot_b_bundle.sh --bundle-dir <dir> [--serial <serial>]

Required bundle contents:
  boot.img
  init_boot.img
  vendor_boot.img
  dtbo.img
  vbmeta.img
  vbmeta_system.img
  recovery.img
EOF
}

serial="HA2C5K1V"
bundle_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="$2"
      shift 2
      ;;
    --bundle-dir)
      bundle_dir="$2"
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

if [[ -z "$bundle_dir" ]]; then
  echo "--bundle-dir is required" >&2
  usage >&2
  exit 1
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
host_fastboot="$repo_root/out/host/linux-x86/bin/fastboot"
if [[ -x "$host_fastboot" ]]; then
  fastboot_bin="$host_fastboot"
else
  fastboot_bin="$(command -v fastboot)"
fi

bundle_dir="$(cd "$bundle_dir" && pwd)"
hash_manifest="$bundle_dir/sha256sum.txt"

required_images=(
  boot.img
  init_boot.img
  vendor_boot.img
  dtbo.img
  vbmeta.img
  vbmeta_system.img
  recovery.img
)

for image in "${required_images[@]}"; do
  if [[ ! -f "$bundle_dir/$image" ]]; then
    echo "Missing required bundle image: $bundle_dir/$image" >&2
    exit 1
  fi
done

if [[ -f "$hash_manifest" ]]; then
  (
    cd /
    sha256sum -c "$hash_manifest" >/dev/null
  )
fi

if ! "$fastboot_bin" devices | awk '{print $1}' | grep -Fxq "$serial"; then
  echo "Device $serial is not visible in fastboot" >&2
  exit 1
fi

"$fastboot_bin" -s "$serial" set_active a
"$fastboot_bin" -s "$serial" flash dtbo_b "$bundle_dir/dtbo.img"
"$fastboot_bin" -s "$serial" flash init_boot_b "$bundle_dir/init_boot.img"
"$fastboot_bin" -s "$serial" flash vendor_boot_b "$bundle_dir/vendor_boot.img"
"$fastboot_bin" -s "$serial" flash boot_b "$bundle_dir/boot.img"
"$fastboot_bin" -s "$serial" flash vbmeta_system_b "$bundle_dir/vbmeta_system.img"
"$fastboot_bin" -s "$serial" flash recovery_b "$bundle_dir/recovery.img"
"$fastboot_bin" -s "$serial" flash vbmeta_b "$bundle_dir/vbmeta.img"
"$fastboot_bin" -s "$serial" set_active b
"$fastboot_bin" -s "$serial" getvar current-slot 2>&1
"$fastboot_bin" -s "$serial" getvar slot-unbootable:b 2>&1
"$fastboot_bin" -s "$serial" reboot recovery
