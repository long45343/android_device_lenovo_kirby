#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: generate_tb321fu_phase3_avb.sh [--product-out <dir>] [--stock-work-dir <dir>] [--output-dir <dir>] [--logical-source <current|stock>] [--init-boot-image <path>] [--top-level-flags <0|3>]

Generate coherent Phase 3 AVB images for TB321FU slot-A development boots.
The generated vbmeta images combine:
- current build images for dtbo/vendor_boot/odm/vendor/product/system/system_ext
- the selected init_boot image (current build by default, or a preserved live image)
- stock-preserved images for pvmfw/system_dlkm/vendor_dlkm

logical-source modes:
- current: phase-3 development set (current logical images + stock-preserved pvmfw/system_dlkm/vendor_dlkm)
- stock: static-chain-only split (stock logical images + stock-preserved pvmfw/system_dlkm/vendor_dlkm)

top-level-flags modes:
- 3: existing development/failback profile with verification and hashtree disabled (default)
- 0: verification-enabled host candidate; requires separate guarded runtime validation

Outputs:
- <output-dir>/vbmeta.img
- <output-dir>/vbmeta_system.img
EOF
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
product_out="$repo_root/out/target/product/kirby"
stock_work_dir="/tmp/tb321fu_stock_full_rom"
output_dir=""
logical_source="current"
init_boot_image=""
top_level_flags="3"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --product-out)
      product_out="$2"
      shift 2
      ;;
    --stock-work-dir)
      stock_work_dir="$2"
      shift 2
      ;;
    --output-dir)
      output_dir="$2"
      shift 2
      ;;
    --logical-source)
      logical_source="$2"
      shift 2
      ;;
    --init-boot-image)
      init_boot_image="$2"
      shift 2
      ;;
    --top-level-flags)
      top_level_flags="$2"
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

if [[ "$top_level_flags" != "0" && "$top_level_flags" != "3" ]]; then
  echo "Unsupported top-level AVB flags: $top_level_flags (expected 0 or 3)" >&2
  exit 2
fi

product_out="$(cd "$product_out" && pwd)"
stock_work_dir="$(cd "$stock_work_dir" && pwd)"
if [[ -z "$init_boot_image" ]]; then
  init_boot_image="$product_out/init_boot.img"
fi
if [[ ! -f "$init_boot_image" ]]; then
  echo "Missing selected init_boot image: $init_boot_image" >&2
  exit 1
fi
init_boot_image="$(cd "$(dirname "$init_boot_image")" && pwd)/$(basename "$init_boot_image")"
if [[ -z "$output_dir" ]]; then
  case "$logical_source" in
    current)
      output_dir="$product_out/phase3_avb"
      ;;
    stock)
      output_dir="$product_out/phase3_avb_stock_logicals"
      ;;
    *)
      echo "Unsupported logical source: $logical_source" >&2
      exit 1
      ;;
  esac
fi
mkdir -p "$output_dir"
output_dir="$(cd "$output_dir" && pwd)"

avbtool_bin="$repo_root/out/host/linux-x86/bin/avbtool"
if [[ ! -x "$avbtool_bin" ]]; then
  avbtool_bin="$(command -v avbtool)"
fi
if [[ ! -x "$avbtool_bin" ]]; then
  echo "Missing avbtool" >&2
  exit 1
fi

required_current=(
  dtbo.img
  vendor_boot.img
)
for image in "${required_current[@]}"; do
  if [[ ! -f "$product_out/$image" ]]; then
    echo "Missing current build image: $product_out/$image" >&2
    exit 1
  fi
done

required_stock=(
  pvmfw.img
  super_2.img
  super_3.img
  super_4.img
  super_5.img
  super_6.img
  super_7.img
  super_8.img
)
for image in "${required_stock[@]}"; do
  if [[ ! -f "$stock_work_dir/$image" ]]; then
    echo "Missing stock image for Phase 3 AVB generation: $stock_work_dir/$image" >&2
    exit 1
  fi
done

case "$logical_source" in
  current)
    required_current_logicals=(
      odm.img
      vendor.img
      product.img
      system.img
      system_ext.img
    )
    for image in "${required_current_logicals[@]}"; do
      if [[ ! -f "$product_out/$image" ]]; then
        echo "Missing current logical image for logical-source=current: $product_out/$image" >&2
        exit 1
      fi
    done
    vbmeta_system_descriptor_images=(
      "$stock_work_dir/pvmfw.img"
      "$product_out/product.img"
      "$product_out/system.img"
      "$stock_work_dir/super_5.img"
      "$product_out/system_ext.img"
    )
    vbmeta_descriptor_images=(
      "$product_out/odm.img"
      "$product_out/vendor.img"
      "$stock_work_dir/super_8.img"
    )
    ;;
  stock)
    vbmeta_system_descriptor_images=(
      "$stock_work_dir/pvmfw.img"
      "$stock_work_dir/super_3.img"
      "$stock_work_dir/super_4.img"
      "$stock_work_dir/super_5.img"
      "$stock_work_dir/super_6.img"
    )
    vbmeta_descriptor_images=(
      "$stock_work_dir/super_2.img"
      "$stock_work_dir/super_7.img"
      "$stock_work_dir/super_8.img"
    )
    ;;
  *)
    echo "Unsupported logical source: $logical_source" >&2
    exit 1
    ;;
esac

rsa4096_pem="$repo_root/external/avb/test/data/testkey_rsa4096.pem"
rsa2048_pem="$repo_root/external/avb/test/data/testkey_rsa2048.pem"
for key in "$rsa4096_pem" "$rsa2048_pem"; do
  if [[ ! -f "$key" ]]; then
    echo "Missing AVB key: $key" >&2
    exit 1
  fi
done

rsa4096_pub="$output_dir/testkey_rsa4096.avbpubkey"
rsa2048_pub="$output_dir/testkey_rsa2048.avbpubkey"
"$avbtool_bin" extract_public_key --key "$rsa4096_pem" --output "$rsa4096_pub" >/dev/null
"$avbtool_bin" extract_public_key --key "$rsa2048_pem" --output "$rsa2048_pub" >/dev/null

vbmeta_system_img="$output_dir/vbmeta_system.img"
vbmeta_img="$output_dir/vbmeta.img"
rm -f "$vbmeta_system_img" "$vbmeta_img"

"$avbtool_bin" make_vbmeta_image \
  --output "$vbmeta_system_img" \
  --algorithm SHA256_RSA2048 \
  --key "$rsa2048_pem" \
  --padding_size 4096 \
  --rollback_index 1762300800 \
  --flags 0 \
  $(printf -- '--include_descriptors_from_image %q ' "${vbmeta_system_descriptor_images[@]}")

# Phase A1 defaults to top-level --flags 3
# (HASHTREE_DISABLED | VERIFICATION_DISABLED), matching the TB321FU slot-A
# development AVB chain validated for this bring-up. --top-level-flags 0 emits
# a verification-enabled host candidate without changing the default/failback
# profile; it still requires a separately guarded runtime validation.
"$avbtool_bin" make_vbmeta_image \
  --output "$vbmeta_img" \
  --algorithm SHA256_RSA4096 \
  --key "$rsa4096_pem" \
  --padding_size 4096 \
  --flags "$top_level_flags" \
  --chain_partition boot:3:"$rsa4096_pub" \
  --chain_partition recovery:1:"$rsa4096_pub" \
  --chain_partition vbmeta_system:2:"$rsa2048_pub" \
  --include_descriptors_from_image "$product_out/dtbo.img" \
  --include_descriptors_from_image "$init_boot_image" \
  --include_descriptors_from_image "$product_out/vendor_boot.img" \
  $(printf -- '--include_descriptors_from_image %q ' "${vbmeta_descriptor_images[@]}")

vbmeta_info="$("$avbtool_bin" info_image --image "$vbmeta_img")"
vbmeta_system_info="$("$avbtool_bin" info_image --image "$vbmeta_system_img")"

for token in \
  "Flags:                    $top_level_flags" \
  "Partition Name:          boot" \
  "Partition Name:          recovery" \
  "Partition Name:          vbmeta_system" \
  "Public key (sha1):       cdbb77177f731920bbe0a0f94f84d9038ae0617d" \
  "Partition Name:        dtbo" \
  "Partition Name:        init_boot" \
  "Partition Name:        vendor_boot" \
  "Partition Name:        odm" \
  "Partition Name:        vendor" \
  "Partition Name:        vendor_dlkm"; do
  if ! grep -Fq "$token" <<<"$vbmeta_info"; then
    echo "Generated vbmeta.img missing token: $token" >&2
    exit 1
  fi
done

for token in \
  "Algorithm:                SHA256_RSA2048" \
  "Public key (sha1):        cdbb77177f731920bbe0a0f94f84d9038ae0617d" \
  "Rollback Index Location:  0" \
  "Flags:                    0" \
  "Partition Name:        pvmfw" \
  "Partition Name:        product" \
  "Partition Name:        system" \
  "Partition Name:        system_dlkm" \
  "Partition Name:        system_ext"; do
  if ! grep -Fq "$token" <<<"$vbmeta_system_info"; then
    echo "Generated vbmeta_system.img missing token: $token" >&2
    exit 1
  fi
done

printf '%s\n' "$vbmeta_img"
printf '%s\n' "$vbmeta_system_img"
