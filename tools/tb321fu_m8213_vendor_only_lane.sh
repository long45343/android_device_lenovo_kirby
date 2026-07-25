#!/usr/bin/env bash
set -euo pipefail

serial="HA2C5K1V"
slot="a"
do_build=0
do_flash=0
do_collect=0
confirm=0
out_dir=""

usage() {
  cat <<'EOF'
Usage:
  tb321fu_m8213_vendor_only_lane.sh [options]

Options:
  --serial SERIAL          Target device serial. Default: HA2C5K1V
  --slot a|b               Vendor slot to flash. Default: a
  --build                  Build vendorimage using the project defaults
  --flash-vendor           Flash out/target/product/kirby/vendor.img to vendor_<slot>
  --collect                Run M8.211 post-flash collector after boot
  --out DIR                Collector output directory
  --yes-i-understand       Required for --flash-vendor
  -h, --help               Show this help

Safety boundary:
  This lane is intended for M8.208-M8.227 vendor payload validation:
  media/audio, Widevine/DRM, GNSS/location, reference brush-ups, perf2,
  thermal-engine, USB HAL dependencies/compositions, Dolby media C2/DMS/DVS,
  CLSTC display tuning, IPACM/tethering offload, direct vendor ELF dependency
  closure, and related vendor configs.
  It only builds/flashes vendor.img. It must not touch boot, init_boot,
  vendor_boot, dtbo, vbmeta, vbmeta_system, fstab, slot layout, userdata,
  metadata, or slot-B Recovery.

  M8.215 ucsi_glink.ko override validation is not covered by --flash-vendor;
  that path requires a separate reviewed vendor_boot/vendor_ramdisk image gate.

Examples:
  Build only:
    tb321fu_m8213_vendor_only_lane.sh --build

  Flash active slot A vendor image after manual review:
    tb321fu_m8213_vendor_only_lane.sh --flash-vendor --slot a --yes-i-understand

  Flash then collect:
    tb321fu_m8213_vendor_only_lane.sh --flash-vendor --slot a --collect --yes-i-understand
EOF
}

while (($#)); do
  case "$1" in
    --serial)
      serial="${2:?missing serial}"
      shift 2
      ;;
    --slot)
      slot="${2:?missing slot}"
      shift 2
      ;;
    --build)
      do_build=1
      shift
      ;;
    --flash-vendor)
      do_flash=1
      shift
      ;;
    --collect)
      do_collect=1
      shift
      ;;
    --out)
      out_dir="${2:?missing output directory}"
      shift 2
      ;;
    --yes-i-understand)
      confirm=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

case "$slot" in
  a|b) ;;
  *)
    echo "Invalid slot: $slot" >&2
    exit 2
    ;;
esac

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
vendor_img="$repo_root/out/target/product/kirby/vendor.img"
collector="$repo_root/device/lenovo/kirby/tools/tb321fu_m8211_vendor_payload_collect.sh"

if ((do_flash)) && ((confirm == 0)); then
  echo "--flash-vendor requires --yes-i-understand" >&2
  exit 2
fi

cd "$repo_root"

if ((do_build)); then
  # Project build defaults from AGENTS.md.
  # shellcheck disable=SC1091
  set +u
  source build/envsetup.sh
  lunch lineage_kirby-bp4a-userdebug
  export USE_CCACHE=1
  export CCACHE_EXEC="$(command -v ccache || true)"
  export ALLOW_MISSING_DEPENDENCIES=true
  export SOONG_ALLOW_MISSING_DEPENDENCIES=true
  m vendorimage
  set -u
fi

if ((do_flash)); then
  if [[ ! -f "$vendor_img" ]]; then
    echo "Missing vendor image: $vendor_img" >&2
    exit 1
  fi

  python3 tools/tb321fu/check_boot_chain.py --checks all

  fastboot -s "$serial" getvar product 2>&1 | tee /tmp/tb321fu_m8213_fastboot_product.txt
  fastboot -s "$serial" flash "vendor_${slot}" "$vendor_img"
  fastboot -s "$serial" reboot
fi

if ((do_collect)); then
  if [[ -n "$out_dir" ]]; then
    "$collector" "$serial" "$out_dir"
  else
    "$collector" "$serial"
  fi
fi
