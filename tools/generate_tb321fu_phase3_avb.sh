#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: generate_tb321fu_phase3_avb.sh [options]

Options:
  --product-out DIR
  --stock-work-dir DIR
  --output-dir DIR
  --logical-source current|stock
  --init-boot-image FILE
  --top-level-flags 0|3
  --signing-profile development|production
  --top-level-key FILE
  --top-level-algorithm SHA256_RSA2048|SHA256_RSA4096
  --vbmeta-system-key FILE
  --vbmeta-system-algorithm SHA256_RSA2048|SHA256_RSA4096
  --boot-key FILE
  --recovery-key FILE

Generate coherent Phase 3 AVB images for TB321FU slot-A development boots.
The generated vbmeta images combine:
- current build images for dtbo/vendor_boot/odm/vendor/product/system/system_ext
- the selected init_boot image (current build by default, or a preserved live image)
- stock-preserved pvmfw and the selected logical-source DLKM images

logical-source modes:
- current: phase-3 development set (current logical images, including the
  device-packaged DLKM prebuilts, plus stock-preserved pvmfw)
- stock: static-chain-only split (stock logical images + stock-preserved pvmfw/system_dlkm/vendor_dlkm)

top-level-flags modes:
- 3: existing development/failback profile with verification and hashtree disabled (default)
- 0: verification-enabled host candidate; requires separate guarded runtime validation

signing profiles:
- development: defaults to the public AOSP AVB test keys
- production: requires all four key options explicitly, requires flags 0, and
  rejects the known public AOSP AVB test keys

Private keys are read in place. They are never copied into the output.

Outputs:
- <output-dir>/vbmeta.img
- <output-dir>/vbmeta_system.img
- <output-dir>/signing_profile.env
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
signing_profile="development"
top_level_key="$repo_root/external/avb/test/data/testkey_rsa4096.pem"
top_level_algorithm="SHA256_RSA4096"
vbmeta_system_key="$repo_root/external/avb/test/data/testkey_rsa2048.pem"
vbmeta_system_algorithm="SHA256_RSA2048"
boot_key="$repo_root/external/avb/test/data/testkey_rsa4096.pem"
recovery_key="$repo_root/external/avb/test/data/testkey_rsa4096.pem"
top_level_key_explicit=0
vbmeta_system_key_explicit=0
boot_key_explicit=0
recovery_key_explicit=0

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
    --signing-profile)
      signing_profile="$2"
      shift 2
      ;;
    --top-level-key)
      top_level_key="$2"
      top_level_key_explicit=1
      shift 2
      ;;
    --top-level-algorithm)
      top_level_algorithm="${2:?missing --top-level-algorithm value}"
      shift 2
      ;;
    --vbmeta-system-key)
      vbmeta_system_key="$2"
      vbmeta_system_key_explicit=1
      shift 2
      ;;
    --vbmeta-system-algorithm)
      vbmeta_system_algorithm="${2:?missing --vbmeta-system-algorithm value}"
      shift 2
      ;;
    --boot-key)
      boot_key="$2"
      boot_key_explicit=1
      shift 2
      ;;
    --recovery-key)
      recovery_key="$2"
      recovery_key_explicit=1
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
if [[ "$signing_profile" != "development" &&
      "$signing_profile" != "production" ]]; then
  echo "Unsupported signing profile: $signing_profile" >&2
  exit 2
fi
for algorithm in "$top_level_algorithm" "$vbmeta_system_algorithm"; do
  case "$algorithm" in
    SHA256_RSA2048|SHA256_RSA4096)
      ;;
    *)
      echo "Unsupported AVB algorithm: $algorithm" >&2
      exit 2
      ;;
  esac
done
if [[ "$signing_profile" == "production" ]]; then
  if [[ "$top_level_flags" != "0" ]]; then
    echo "Production signing requires --top-level-flags 0" >&2
    exit 2
  fi
  if (( ! top_level_key_explicit ||
        ! vbmeta_system_key_explicit ||
        ! boot_key_explicit ||
        ! recovery_key_explicit )); then
    echo "Production signing requires all four key options explicitly" >&2
    exit 2
  fi
fi

resolve_key() {
  local key="$1"
  if [[ "$key" != /* ]]; then
    key="$repo_root/$key"
  fi
  if [[ ! -f "$key" ]]; then
    echo "Missing AVB key: $key" >&2
    return 1
  fi
  realpath "$key"
}

top_level_key="$(resolve_key "$top_level_key")"
vbmeta_system_key="$(resolve_key "$vbmeta_system_key")"
boot_key="$(resolve_key "$boot_key")"
recovery_key="$(resolve_key "$recovery_key")"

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
  boot.img
  dtbo.img
  recovery.img
  vendor_boot.img
)
for image in "${required_current[@]}"; do
  if [[ ! -f "$product_out/$image" ]]; then
    echo "Missing current build image: $product_out/$image" >&2
    exit 1
  fi
done

required_stock=(pvmfw.img)
if [[ "$logical_source" == "stock" ]]; then
  required_stock+=(
    super_2.img
    super_3.img
    super_4.img
    super_5.img
    super_6.img
    super_7.img
    super_8.img
  )
fi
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
      system_dlkm.img
      system_ext.img
      vendor_dlkm.img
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
      "$product_out/system_dlkm.img"
      "$product_out/system_ext.img"
    )
    vbmeta_descriptor_images=(
      "$product_out/odm.img"
      "$product_out/vendor.img"
      "$product_out/vendor_dlkm.img"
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

top_level_pub="$output_dir/top_level.avbpubkey"
vbmeta_system_pub="$output_dir/vbmeta_system.avbpubkey"
boot_pub="$output_dir/boot.avbpubkey"
recovery_pub="$output_dir/recovery.avbpubkey"
"$avbtool_bin" extract_public_key \
  --key "$top_level_key" --output "$top_level_pub" >/dev/null
"$avbtool_bin" extract_public_key \
  --key "$vbmeta_system_key" --output "$vbmeta_system_pub" >/dev/null
"$avbtool_bin" extract_public_key \
  --key "$boot_key" --output "$boot_pub" >/dev/null
"$avbtool_bin" extract_public_key \
  --key "$recovery_key" --output "$recovery_pub" >/dev/null

top_level_key_sha1="$(sha1sum "$top_level_pub" | awk '{print $1}')"
vbmeta_system_key_sha1="$(sha1sum "$vbmeta_system_pub" | awk '{print $1}')"
boot_key_sha1="$(sha1sum "$boot_pub" | awk '{print $1}')"
recovery_key_sha1="$(sha1sum "$recovery_pub" | awk '{print $1}')"

if [[ "$signing_profile" == "production" ]]; then
  public_key_uses=0
  for key_sha1 in \
    "$top_level_key_sha1" \
    "$vbmeta_system_key_sha1" \
    "$boot_key_sha1" \
    "$recovery_key_sha1"; do
    case "$key_sha1" in
      2597c218aae470a130f61162feaae70afd97f011|cdbb77177f731920bbe0a0f94f84d9038ae0617d)
        public_key_uses=$((public_key_uses + 1))
        ;;
    esac
  done
  if (( public_key_uses > 0 )); then
    echo "Production signing rejects known public AOSP AVB keys ($public_key_uses uses)" >&2
    exit 2
  fi
fi

if ! "$avbtool_bin" info_image --image "$product_out/boot.img" \
    > "$output_dir/boot_source_info.txt" 2>&1; then
  echo "Invalid AVB boot image: $product_out/boot.img" >&2
  exit 2
fi
if ! "$avbtool_bin" info_image --image "$product_out/recovery.img" \
    > "$output_dir/recovery_source_info.txt" 2>&1; then
  echo "Invalid AVB recovery image: $product_out/recovery.img" >&2
  exit 2
fi
boot_image_key_sha1="$(
  awk '/Public key \(sha1\):/ {print $4; exit}' \
    "$output_dir/boot_source_info.txt"
)"
recovery_image_key_sha1="$(
  awk '/Public key \(sha1\):/ {print $4; exit}' \
    "$output_dir/recovery_source_info.txt"
)"
if [[ ! "$boot_image_key_sha1" =~ ^[0-9a-f]{40}$ ]]; then
  echo "Boot image AVB public-key digest missing" >&2
  exit 2
fi
if [[ ! "$recovery_image_key_sha1" =~ ^[0-9a-f]{40}$ ]]; then
  echo "Recovery image AVB public-key digest missing" >&2
  exit 2
fi
if [[ "$boot_image_key_sha1" != "$boot_key_sha1" ]]; then
  echo "Boot image/key mismatch: image=$boot_image_key_sha1 key=$boot_key_sha1" >&2
  exit 2
fi
if [[ "$recovery_image_key_sha1" != "$recovery_key_sha1" ]]; then
  echo "Recovery image/key mismatch: image=$recovery_image_key_sha1 key=$recovery_key_sha1" >&2
  exit 2
fi

vbmeta_system_img="$output_dir/vbmeta_system.img"
vbmeta_img="$output_dir/vbmeta.img"
rm -f "$vbmeta_system_img" "$vbmeta_img"

"$avbtool_bin" make_vbmeta_image \
  --output "$vbmeta_system_img" \
  --algorithm "$vbmeta_system_algorithm" \
  --key "$vbmeta_system_key" \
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
  --algorithm "$top_level_algorithm" \
  --key "$top_level_key" \
  --padding_size 4096 \
  --flags "$top_level_flags" \
  --chain_partition boot:3:"$boot_pub" \
  --chain_partition recovery:1:"$recovery_pub" \
  --chain_partition vbmeta_system:2:"$vbmeta_system_pub" \
  --include_descriptors_from_image "$product_out/dtbo.img" \
  --include_descriptors_from_image "$init_boot_image" \
  --include_descriptors_from_image "$product_out/vendor_boot.img" \
  $(printf -- '--include_descriptors_from_image %q ' "${vbmeta_descriptor_images[@]}")

vbmeta_info="$("$avbtool_bin" info_image --image "$vbmeta_img")"
vbmeta_system_info="$("$avbtool_bin" info_image --image "$vbmeta_system_img")"

for token in \
  "Algorithm:                $top_level_algorithm" \
  "Flags:                    $top_level_flags" \
  "Partition Name:          boot" \
  "Partition Name:          recovery" \
  "Partition Name:          vbmeta_system" \
  "Public key (sha1):       $vbmeta_system_key_sha1" \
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
  "Algorithm:                $vbmeta_system_algorithm" \
  "Public key (sha1):        $vbmeta_system_key_sha1" \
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

generated_top_level_key_sha1="$(
  awk '/Public key \(sha1\):/ {print $4; exit}' <<<"$vbmeta_info"
)"
generated_vbmeta_system_key_sha1="$(
  awk '/Public key \(sha1\):/ {print $4; exit}' <<<"$vbmeta_system_info"
)"
if [[ "$generated_top_level_key_sha1" != "$top_level_key_sha1" ]]; then
  echo "Generated top-level key mismatch" >&2
  exit 1
fi
if [[ "$generated_vbmeta_system_key_sha1" != "$vbmeta_system_key_sha1" ]]; then
  echo "Generated vbmeta_system key mismatch" >&2
  exit 1
fi

{
  printf 'signing_profile=%s\n' "$signing_profile"
  printf 'top_level_flags=%s\n' "$top_level_flags"
  printf 'top_level_algorithm=%s\n' "$top_level_algorithm"
  printf 'vbmeta_system_algorithm=%s\n' "$vbmeta_system_algorithm"
  printf 'top_level_key_sha1=%s\n' "$top_level_key_sha1"
  printf 'vbmeta_system_key_sha1=%s\n' "$vbmeta_system_key_sha1"
  printf 'boot_key_sha1=%s\n' "$boot_key_sha1"
  printf 'recovery_key_sha1=%s\n' "$recovery_key_sha1"
  printf 'boot_image_key_sha1=%s\n' "$boot_image_key_sha1"
  printf 'recovery_image_key_sha1=%s\n' "$recovery_image_key_sha1"
  printf 'private_key_copy=none\n'
} > "$output_dir/signing_profile.env"

printf '%s\n' "$vbmeta_img"
printf '%s\n' "$vbmeta_system_img"
