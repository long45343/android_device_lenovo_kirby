#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_target_files_phase3_finalize.sh \
  --input-target-files FILE \
  --phase3-product-images-dir DIR \
  --phase3-dir DIR \
  --output-dir DIR

Create a new final target-files ZIP whose IMAGES/vbmeta.img,
IMAGES/vbmeta_system.img, and META/vbmeta_digest.txt match the supplied
flags-zero Phase3 set.

The input target-files must already be fully APK/APEX/OTA-key signed. Its twelve
non-vbmeta A/B images, AVB algorithms, and AVB key paths must match the exact
Phase3 source set. The input is never modified. The completed package is:

  <output-dir>/final_target_files.zip

This is a host-only tool. It never invokes adb or fastboot.
EOF
}

input_target_files=""
phase3_product_images_dir=""
phase3_dir=""
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --input-target-files)
      input_target_files="${2:?missing --input-target-files value}"
      shift 2
      ;;
    --phase3-product-images-dir)
      phase3_product_images_dir="${2:?missing --phase3-product-images-dir value}"
      shift 2
      ;;
    --phase3-dir)
      phase3_dir="${2:?missing --phase3-dir value}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing --output-dir value}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$input_target_files" ||
      -z "$phase3_product_images_dir" ||
      -z "$phase3_dir" ||
      -z "$output_dir" ]]; then
  echo "All four path arguments are required" >&2
  exit 2
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
for variable in \
  input_target_files \
  phase3_product_images_dir \
  phase3_dir \
  output_dir; do
  value="${!variable}"
  if [[ "$value" != /* ]]; then
    printf -v "$variable" '%s/%s' "$repo_root" "$value"
  fi
done

input_target_files="$(realpath -m "$input_target_files")"
phase3_product_images_dir="$(realpath -m "$phase3_product_images_dir")"
phase3_dir="$(realpath -m "$phase3_dir")"
output_dir="$(realpath -m "$output_dir")"

if [[ ! -f "$input_target_files" ]]; then
  echo "Missing input target-files: $input_target_files" >&2
  exit 2
fi
if [[ ! -d "$phase3_product_images_dir" ]]; then
  echo "Missing Phase3 product image directory: $phase3_product_images_dir" >&2
  exit 2
fi
if [[ ! -d "$phase3_dir" ]]; then
  echo "Missing Phase3 directory: $phase3_dir" >&2
  exit 2
fi
case "$output_dir/" in
  "$repo_root/"*|"$phase3_product_images_dir/"*|"$phase3_dir/"*)
    echo "--output-dir must be outside source and input image directories" >&2
    exit 2
    ;;
esac
if [[ -e "$output_dir" ]]; then
  echo "--output-dir must not already exist: $output_dir" >&2
  exit 2
fi

mkdir -p "$output_dir"
summary="$output_dir/summary.env"
final_target_files="$output_dir/final_target_files.zip"
partial_target_files="$output_dir/final_target_files.zip.partial"
completed=0
failure_reason="preflight_incomplete"

write_failure_summary() {
  {
    printf 'status=fail\n'
    printf 'classification=tb321fu_target_files_phase3_finalize_fail\n'
    printf 'failure_reason=%s\n' "$failure_reason"
    printf 'input_target_files=%s\n' "$input_target_files"
    printf 'phase3_product_images_dir=%s\n' "$phase3_product_images_dir"
    printf 'phase3_dir=%s\n' "$phase3_dir"
    printf 'source_mutation=none\n'
    printf 'input_target_files_mutation=none\n'
    printf 'device_mutation=none\n'
    printf 'physical_operation=none\n'
  } > "$summary"
}

cleanup_on_exit() {
  rc=$?
  if [[ -f "$partial_target_files" ]]; then
    rm -f -- "$partial_target_files"
  fi
  if (( rc != 0 && completed == 0 )); then
    if [[ -f "$final_target_files" ]]; then
      rm -f -- "$final_target_files"
    fi
    write_failure_summary
  fi
}
trap cleanup_on_exit EXIT

avbtool="$repo_root/out/host/linux-x86/bin/avbtool"
if [[ ! -x "$avbtool" ]]; then
  avbtool="$(command -v avbtool || true)"
fi
if [[ ! -x "$avbtool" ]]; then
  failure_reason="avbtool_missing"
  echo "Missing avbtool" >&2
  exit 2
fi
if ! command -v zip >/dev/null 2>&1; then
  failure_reason="zip_tool_missing"
  echo "Missing zip" >&2
  exit 2
fi
if ! command -v unzip >/dev/null 2>&1; then
  failure_reason="unzip_tool_missing"
  echo "Missing unzip" >&2
  exit 2
fi

payload_partitions=(
  boot
  dtbo
  init_boot
  odm
  product
  recovery
  system
  system_dlkm
  system_ext
  vendor
  vendor_dlkm
  vendor_boot
)
all_partitions=(
  "${payload_partitions[@]}"
  vbmeta
  vbmeta_system
)

for partition in "${payload_partitions[@]}"; do
  if [[ ! -f "$phase3_product_images_dir/$partition.img" ]]; then
    failure_reason="phase3_source_image_missing_${partition}"
    echo "Missing Phase3 source image: $partition.img" >&2
    exit 2
  fi
done
for partition in vbmeta vbmeta_system; do
  if [[ ! -f "$phase3_dir/$partition.img" ]]; then
    failure_reason="phase3_image_missing_${partition}"
    echo "Missing Phase3 image: $partition.img" >&2
    exit 2
  fi
done
signing_profile_env="$phase3_dir/signing_profile.env"
if [[ ! -f "$signing_profile_env" ]]; then
  failure_reason="phase3_signing_profile_missing"
  echo "Missing Phase3 signing profile: $signing_profile_env" >&2
  exit 2
fi

env_value() {
  local key="$1"
  awk -F= -v wanted="$key" '$1 == wanted {sub(/^[^=]*=/, ""); print; exit}' \
    "$signing_profile_env"
}

signing_profile="$(env_value signing_profile)"
top_level_flags="$(env_value top_level_flags)"
top_level_algorithm="$(env_value top_level_algorithm)"
vbmeta_system_algorithm="$(env_value vbmeta_system_algorithm)"
top_level_key_sha1="$(env_value top_level_key_sha1)"
vbmeta_system_key_sha1="$(env_value vbmeta_system_key_sha1)"
boot_key_sha1="$(env_value boot_key_sha1)"
recovery_key_sha1="$(env_value recovery_key_sha1)"
if [[ "$signing_profile" != "development" &&
      "$signing_profile" != "production" ]]; then
  failure_reason="invalid_phase3_signing_profile"
  echo "Invalid Phase3 signing profile" >&2
  exit 2
fi
if [[ "$top_level_flags" != "0" ]]; then
  failure_reason="phase3_top_level_flags_not_zero"
  echo "Final target-files requires a flags-zero Phase3 set" >&2
  exit 2
fi
for digest in \
  "$top_level_key_sha1" \
  "$vbmeta_system_key_sha1" \
  "$boot_key_sha1" \
  "$recovery_key_sha1"; do
  if [[ ! "$digest" =~ ^[0-9a-f]{40}$ ]]; then
    failure_reason="invalid_phase3_key_digest"
    echo "Invalid Phase3 key digest" >&2
    exit 2
  fi
done

failure_reason="input_target_files_listing_failed"
unzip -Z1 "$input_target_files" > "$output_dir/input_contents.txt"
failure_reason="input_contents_sort_failed"
LC_ALL=C sort "$output_dir/input_contents.txt" \
  > "$output_dir/input_contents.sorted.txt"
failure_reason="input_duplicate_scan_failed"
uniq -d "$output_dir/input_contents.sorted.txt" \
  > "$output_dir/input_duplicate_entries.txt"
if [[ -s "$output_dir/input_duplicate_entries.txt" ]]; then
  failure_reason="input_target_files_duplicate_entries"
  echo "Input target-files has duplicate ZIP entries" >&2
  exit 1
fi

for partition in "${all_partitions[@]}"; do
  entry="IMAGES/$partition.img"
  entry_count="$(awk -v wanted="$entry" '$0 == wanted {count++} END {print count + 0}' \
    "$output_dir/input_contents.txt")"
  if [[ "$entry_count" != "1" ]]; then
    failure_reason="input_target_files_${partition}_entry_count_${entry_count}"
    echo "Expected exactly one $entry" >&2
    exit 1
  fi
done
if ! rg -qx 'META/vbmeta_digest.txt' "$output_dir/input_contents.txt"; then
  failure_reason="input_vbmeta_digest_missing"
  echo "Input target-files lacks META/vbmeta_digest.txt" >&2
  exit 1
fi
if ! rg -qx 'META/misc_info.txt' "$output_dir/input_contents.txt"; then
  failure_reason="input_misc_info_missing"
  echo "Input target-files lacks META/misc_info.txt" >&2
  exit 1
fi

failure_reason="input_misc_info_extract_failed"
unzip -p "$input_target_files" META/misc_info.txt \
  > "$output_dir/input_misc_info.txt"
failure_reason="input_vbmeta_digest_extract_failed"
unzip -p "$input_target_files" META/vbmeta_digest.txt \
  > "$output_dir/input_vbmeta_digest.txt"

misc_value() {
  local key="$1"
  awk -F= -v wanted="$key" '$1 == wanted {sub(/^[^=]*=/, ""); print; exit}' \
    "$output_dir/input_misc_info.txt"
}

declare -A expected_algorithms=(
  [vbmeta]="$top_level_algorithm"
  [vbmeta_system]="$vbmeta_system_algorithm"
)
declare -A expected_key_sha1=(
  [vbmeta]="$top_level_key_sha1"
  [vbmeta_system]="$vbmeta_system_key_sha1"
  [boot]="$boot_key_sha1"
  [recovery]="$recovery_key_sha1"
)
declare -A image_paths=(
  [vbmeta]="$phase3_dir/vbmeta.img"
  [vbmeta_system]="$phase3_dir/vbmeta_system.img"
  [boot]="$phase3_product_images_dir/boot.img"
  [recovery]="$phase3_product_images_dir/recovery.img"
)

printf 'role|misc_algorithm|image_algorithm|image_key_sha1|misc_key_path|key_sha1|expected_key_sha1|status\n' \
  > "$output_dir/avb_metadata_coherence.psv"
for role in vbmeta vbmeta_system boot recovery; do
  misc_prefix="avb_${role}"
  misc_algorithm="$(misc_value "${misc_prefix}_algorithm")"
  misc_key_path="$(misc_value "${misc_prefix}_key_path")"
  if [[ -z "$misc_algorithm" || -z "$misc_key_path" ]]; then
    failure_reason="input_misc_info_${role}_avb_fields_missing"
    echo "Missing $role AVB metadata in META/misc_info.txt" >&2
    exit 1
  fi

  failure_reason="${role}_avb_info_failed"
  "$avbtool" info_image --image "${image_paths[$role]}" \
    > "$output_dir/${role}_info.txt"
  image_algorithm="$(
    awk -F: '/^[[:space:]]*Algorithm:/ {
      sub(/^[^:]*:[[:space:]]*/, "")
      print
      exit
    }' "$output_dir/${role}_info.txt"
  )"
  image_key_sha1="$(
    awk '/Public key \(sha1\):/ {print $4; exit}' \
      "$output_dir/${role}_info.txt"
  )"
  if [[ "$image_key_sha1" != "${expected_key_sha1[$role]}" ]]; then
    failure_reason="${role}_image_key_mismatch"
    echo "$role image/Phase3 key mismatch" >&2
    exit 1
  fi
  if [[ "$role" == "vbmeta" || "$role" == "vbmeta_system" ]]; then
    if [[ "$image_algorithm" != "${expected_algorithms[$role]}" ]]; then
      failure_reason="${role}_signing_profile_algorithm_mismatch"
      echo "$role image/signing-profile algorithm mismatch" >&2
      exit 1
    fi
  fi
  if [[ "$role" == "vbmeta" ]]; then
    image_flags="$(
      awk -F: '/^[[:space:]]*Flags:/ {
        sub(/^[^:]*:[[:space:]]*/, "")
        print
        exit
      }' "$output_dir/${role}_info.txt"
    )"
    if [[ "$image_flags" != "0" ]]; then
      failure_reason="vbmeta_image_flags_not_zero"
      echo "Final target-files requires a flags-zero vbmeta image" >&2
      exit 1
    fi
  fi
  if [[ "$misc_algorithm" != "$image_algorithm" ]]; then
    failure_reason="input_misc_info_${role}_algorithm_mismatch"
    echo "$role misc/image algorithm mismatch" >&2
    exit 1
  fi

  if [[ "$misc_key_path" != /* ]]; then
    misc_key_path="$repo_root/$misc_key_path"
  fi
  misc_key_path="$(realpath -m "$misc_key_path")"
  if [[ ! -f "$misc_key_path" ]]; then
    failure_reason="input_misc_info_${role}_key_missing"
    echo "Missing $role key named by META/misc_info.txt" >&2
    exit 1
  fi
  failure_reason="${role}_public_key_extract_failed"
  "$avbtool" extract_public_key \
    --key "$misc_key_path" \
    --output "$output_dir/${role}.avbpubkey" \
    >/dev/null
  key_sha1="$(sha1sum "$output_dir/${role}.avbpubkey" | awk '{print $1}')"
  if [[ "$key_sha1" != "${expected_key_sha1[$role]}" ]]; then
    failure_reason="input_misc_info_${role}_key_mismatch"
    echo "$role misc/Phase3 key mismatch" >&2
    exit 1
  fi
  printf '%s|%s|%s|%s|%s|%s|%s|pass\n' \
    "$role" \
    "$misc_algorithm" \
    "$image_algorithm" \
    "$image_key_sha1" \
    "$misc_key_path" \
    "$key_sha1" \
    "${expected_key_sha1[$role]}" \
    >> "$output_dir/avb_metadata_coherence.psv"
done

printf 'partition|target_files_sha256|phase3_source_sha256|status\n' \
  > "$output_dir/input_payload_image_coherence.psv"
for partition in "${payload_partitions[@]}"; do
  failure_reason="input_${partition}_extract_or_hash_failed"
  target_sha256="$(
    unzip -p "$input_target_files" "IMAGES/$partition.img" |
      sha256sum |
      awk '{print $1}'
  )"
  source_sha256="$(
    sha256sum "$phase3_product_images_dir/$partition.img" |
      awk '{print $1}'
  )"
  if [[ "$target_sha256" != "$source_sha256" ]]; then
    failure_reason="input_${partition}_phase3_source_mismatch"
    echo "Input target-files $partition image does not match Phase3 source" >&2
    exit 1
  fi
  printf '%s|%s|%s|pass\n' \
    "$partition" "$target_sha256" "$source_sha256" \
    >> "$output_dir/input_payload_image_coherence.psv"
done

mkdir -p \
  "$output_dir/digest_images" \
  "$output_dir/replacement/IMAGES" \
  "$output_dir/replacement/META"
for partition in "${payload_partitions[@]}"; do
  ln -s "$phase3_product_images_dir/$partition.img" \
    "$output_dir/digest_images/$partition.img"
done
for partition in vbmeta vbmeta_system; do
  ln -s "$phase3_dir/$partition.img" \
    "$output_dir/digest_images/$partition.img"
  cp -- "$phase3_dir/$partition.img" \
    "$output_dir/replacement/IMAGES/$partition.img"
done

failure_reason="phase3_vbmeta_digest_calculation_failed"
phase3_vbmeta_digest="$(
  "$avbtool" calculate_vbmeta_digest \
    --image "$output_dir/digest_images/vbmeta.img"
)"
if [[ ! "$phase3_vbmeta_digest" =~ ^[0-9a-f]{64}$ ]]; then
  failure_reason="phase3_vbmeta_digest_invalid"
  echo "Invalid calculated Phase3 vbmeta digest" >&2
  exit 1
fi
printf '%s' "$phase3_vbmeta_digest" \
  > "$output_dir/replacement/META/vbmeta_digest.txt"

failure_reason="input_target_files_copy_failed"
cp --reflink=auto --sparse=always -- \
  "$input_target_files" "$partial_target_files"
failure_reason="target_files_replacement_delete_failed"
zip -q -d "$partial_target_files" \
  IMAGES/vbmeta.img \
  IMAGES/vbmeta_system.img \
  META/vbmeta_digest.txt
failure_reason="target_files_replacement_add_failed"
(
  cd "$output_dir/replacement"
  zip -q -0 "$partial_target_files" \
    IMAGES/vbmeta.img \
    IMAGES/vbmeta_system.img \
    META/vbmeta_digest.txt
)
failure_reason="final_target_files_integrity_failed"
zip -T "$partial_target_files" > "$output_dir/zip_integrity.txt" 2>&1

failure_reason="output_target_files_listing_failed"
unzip -Z1 "$partial_target_files" > "$output_dir/output_contents.txt"
failure_reason="output_contents_sort_failed"
LC_ALL=C sort "$output_dir/output_contents.txt" \
  > "$output_dir/output_contents.sorted.txt"
failure_reason="output_duplicate_scan_failed"
uniq -d "$output_dir/output_contents.sorted.txt" \
  > "$output_dir/output_duplicate_entries.txt"
if [[ -s "$output_dir/output_duplicate_entries.txt" ]]; then
  failure_reason="output_target_files_duplicate_entries"
  echo "Final target-files has duplicate ZIP entries" >&2
  exit 1
fi
if ! cmp -s \
    "$output_dir/input_contents.sorted.txt" \
    "$output_dir/output_contents.sorted.txt"; then
  failure_reason="output_target_files_entry_set_changed"
  echo "Final target-files entry set changed" >&2
  exit 1
fi

for partition in vbmeta vbmeta_system; do
  failure_reason="output_${partition}_verification_failed"
  output_sha256="$(
    unzip -p "$partial_target_files" "IMAGES/$partition.img" |
      sha256sum |
      awk '{print $1}'
  )"
  phase3_sha256="$(
    sha256sum "$phase3_dir/$partition.img" |
      awk '{print $1}'
  )"
  if [[ "$output_sha256" != "$phase3_sha256" ]]; then
    failure_reason="output_${partition}_hash_mismatch"
    echo "Final target-files $partition hash mismatch" >&2
    exit 1
  fi
done
failure_reason="output_vbmeta_digest_extract_failed"
output_vbmeta_digest="$(
  unzip -p "$partial_target_files" META/vbmeta_digest.txt
)"
if [[ "$output_vbmeta_digest" != "$phase3_vbmeta_digest" ]]; then
  failure_reason="output_vbmeta_digest_mismatch"
  echo "Final target-files vbmeta digest mismatch" >&2
  exit 1
fi

mv -- "$partial_target_files" "$final_target_files"
sha256sum "$input_target_files" > "$output_dir/input_target_files.sha256"
sha256sum "$final_target_files" > "$output_dir/final_target_files.sha256"

{
  printf 'status=pass\n'
  printf 'classification=tb321fu_target_files_phase3_finalize_pass\n'
  printf 'signing_profile=%s\n' "$signing_profile"
  printf 'top_level_flags=%s\n' "$top_level_flags"
  printf 'input_target_files=%s\n' "$input_target_files"
  printf 'final_target_files=%s\n' "$final_target_files"
  printf 'payload_image_match_count=%s\n' "${#payload_partitions[@]}"
  printf 'phase3_image_replacement_count=2\n'
  printf 'input_vbmeta_digest=%s\n' \
    "$(tr -d '\r\n' < "$output_dir/input_vbmeta_digest.txt")"
  printf 'final_vbmeta_digest=%s\n' "$phase3_vbmeta_digest"
  printf 'zip_entry_set_unchanged=yes\n'
  printf 'zip_duplicate_entry_count=0\n'
  printf 'source_mutation=none\n'
  printf 'input_target_files_mutation=none\n'
  printf 'device_mutation=none\n'
  printf 'physical_operation=none\n'
} > "$summary"
completed=1
cat "$summary"
