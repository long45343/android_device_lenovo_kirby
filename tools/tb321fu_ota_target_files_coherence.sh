#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_ota_target_files_coherence.sh --ota-zip FILE --target-files-zip FILE --output-dir DIR

Read-only host gate proving that the signed A/B OTA payload contains exactly
the fourteen TB321FU AB_OTA_PARTITIONS, that its operation-data extents exactly
fill the declared signed payload, and that every new-partition size/hash matches
the corresponding final signed target-files IMAGES entry after sparse
expansion. The target-files package must be the package used to generate the
OTA.

The helper never invokes adb or fastboot and never modifies either input.
EOF
}

ota_zip=""
target_files_zip=""
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ota-zip) ota_zip="${2:?missing --ota-zip value}"; shift 2 ;;
    --target-files-zip)
      target_files_zip="${2:?missing --target-files-zip value}"
      shift 2
      ;;
    --output-dir) output_dir="${2:?missing --output-dir value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$ota_zip" || -z "$target_files_zip" || -z "$output_dir" ]]; then
  echo "--ota-zip, --target-files-zip, and --output-dir are required" >&2
  exit 2
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
for variable in ota_zip target_files_zip output_dir; do
  value="${!variable}"
  if [[ "$value" != /* ]]; then
    printf -v "$variable" '%s/%s' "$repo_root" "$value"
  fi
done
ota_zip="$(realpath -m "$ota_zip")"
target_files_zip="$(realpath -m "$target_files_zip")"
output_dir="$(realpath -m "$output_dir")"

if [[ ! -f "$ota_zip" ]]; then
  echo "Missing OTA ZIP: $ota_zip" >&2
  exit 2
fi
if [[ ! -f "$target_files_zip" ]]; then
  echo "Missing target-files ZIP: $target_files_zip" >&2
  exit 2
fi
case "$output_dir/" in
  "$repo_root/"*)
    echo "--output-dir must be outside the source tree" >&2
    exit 2
    ;;
esac
if [[ -e "$output_dir" ]]; then
  echo "--output-dir must not already exist: $output_dir" >&2
  exit 2
fi
mkdir -p "$output_dir"

manifest_helper="$script_dir/tb321fu_ota_payload_manifest.py"
simg2img="$repo_root/out/host/linux-x86/bin/simg2img"
if [[ ! -x "$manifest_helper" ]]; then
  echo "Missing payload manifest helper: $manifest_helper" >&2
  exit 2
fi
if [[ ! -x "$simg2img" ]]; then
  simg2img="$(command -v simg2img || true)"
fi
if [[ ! -x "$simg2img" ]]; then
  echo "Missing simg2img" >&2
  exit 2
fi

target_scratch="$output_dir/target_files_current.img"
raw_scratch="$output_dir/target_files_current.raw.img"
cleanup() {
  rm -f "$target_scratch" "$raw_scratch"
}
trap cleanup EXIT

manifest="$output_dir/ota_payload_new_partitions.psv"
extent_summary="$output_dir/payload_extent.env"
if ! "$manifest_helper" --extent-summary "$extent_summary" "$ota_zip" \
    > "$manifest" 2> "$output_dir/payload_manifest_errors.txt"; then
  {
    printf 'status=fail\n'
    printf 'classification=ota_target_files_coherence_fail\n'
    printf 'expected_partition_count=14\n'
    printf 'observed_partition_count=invalid\n'
    printf 'partition_pass_count=0\n'
    printf 'partition_fail_count=invalid\n'
    printf 'failure_reasons=payload_manifest_parse_failed\n'
    if [[ -f "$extent_summary" ]]; then
      sed 's/^/payload_extent_/' "$extent_summary"
    fi
    printf 'source_mutation=none\n'
    printf 'device_mutation=none\n'
    printf 'physical_operation=none\n'
  } > "$output_dir/summary.env"
  exit 1
fi

expected_partitions=(
  boot
  dtbo
  init_boot
  odm
  product
  recovery
  system
  system_dlkm
  system_ext
  vbmeta
  vbmeta_system
  vendor
  vendor_dlkm
  vendor_boot
)
printf '%s\n' "${expected_partitions[@]}" | LC_ALL=C sort \
  > "$output_dir/expected_partitions.txt"
awk -F'|' 'NR > 1 {print $1}' "$manifest" | LC_ALL=C sort \
  > "$output_dir/observed_partitions.txt"

failure_reasons=()
if ! cmp -s \
    "$output_dir/expected_partitions.txt" \
    "$output_dir/observed_partitions.txt"; then
  failure_reasons+=("payload_partition_set_mismatch")
fi

printf 'partition|payload_size_bytes|payload_sha256|target_size_bytes|target_sha256|sparse_input|status\n' \
  > "$output_dir/partition_coherence.psv"
partition_pass_count=0
partition_fail_count=0
while IFS='|' read -r partition payload_size payload_sha256 old_present; do
  [[ "$partition" != "partition" ]] || continue
  target_entry="IMAGES/${partition}.img"
  image_status="pass"
  sparse_input="no"
  target_size="missing"
  target_sha256="missing"
  : > "$target_scratch"
  : > "$raw_scratch"
  if ! unzip -p "$target_files_zip" "$target_entry" \
      > "$target_scratch" 2>/dev/null; then
    image_status="target_files_image_missing_or_extract_failed"
  else
    magic="$(od -An -tx1 -N4 "$target_scratch" | tr -d '[:space:]')"
    normalized_image="$target_scratch"
    if [[ "$magic" == "3aff26ed" ]]; then
      sparse_input="yes"
      if "$simg2img" "$target_scratch" "$raw_scratch" \
          > "$output_dir/simg2img_${partition}.txt" 2>&1; then
        normalized_image="$raw_scratch"
      else
        image_status="sparse_expansion_failed"
      fi
    fi
    if [[ "$image_status" == "pass" ]]; then
      target_size="$(stat -c %s "$normalized_image")"
      target_sha256="$(sha256sum "$normalized_image" | awk '{print $1}')"
      if [[ "$old_present" != "no" ]]; then
        image_status="incremental_payload_not_allowed"
      elif [[ "$target_size" != "$payload_size" ]]; then
        image_status="size_mismatch"
      elif [[ "$target_sha256" != "$payload_sha256" ]]; then
        image_status="hash_mismatch"
      fi
    fi
  fi
  printf '%s|%s|%s|%s|%s|%s|%s\n' \
    "$partition" \
    "$payload_size" \
    "$payload_sha256" \
    "$target_size" \
    "$target_sha256" \
    "$sparse_input" \
    "$image_status" \
    >> "$output_dir/partition_coherence.psv"
  if [[ "$image_status" == "pass" ]]; then
    partition_pass_count=$((partition_pass_count + 1))
  else
    partition_fail_count=$((partition_fail_count + 1))
  fi
done < "$manifest"

if (( partition_fail_count > 0 )); then
  failure_reasons+=("partition_content_mismatch_${partition_fail_count}")
fi

classification="ota_target_files_coherence_pass"
status="pass"
failure_csv="none"
if (( ${#failure_reasons[@]} > 0 )); then
  classification="ota_target_files_coherence_fail"
  status="fail"
  failure_csv="$(IFS=,; printf '%s' "${failure_reasons[*]}")"
fi

{
  printf 'status=%s\n' "$status"
  printf 'classification=%s\n' "$classification"
  printf 'expected_partition_count=%s\n' "${#expected_partitions[@]}"
  printf 'observed_partition_count=%s\n' \
    "$(( $(wc -l < "$manifest") - 1 ))"
  printf 'partition_pass_count=%s\n' "$partition_pass_count"
  printf 'partition_fail_count=%s\n' "$partition_fail_count"
  sed 's/^/payload_extent_/' "$extent_summary"
  printf 'failure_reasons=%s\n' "$failure_csv"
  printf 'source_mutation=none\n'
  printf 'device_mutation=none\n'
  printf 'physical_operation=none\n'
} > "$output_dir/summary.env"

cat "$output_dir/summary.env"
[[ "$status" == "pass" ]]
