#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_m9675_post_gapps_avb_finalize.sh --host-preflight-only

  tb321fu_m9675_post_gapps_avb_finalize.sh \
    --raw-dir <recovery-pulled-raw-images> \
    --pvmfw-image <exact-preserved-pvmfw-image> \
    --install-manifest <immutable-install-manifest> \
    --install-manifest-sha256 <expected-sha256> \
    --output-dir <new-empty-output-dir> \
    --execute

Finalizes only M9.675 post-MindTheGapps raw system/product/system_ext images.
It never invokes adb or fastboot and never modifies an input image. Execution
requires the exact M9.675 footer/descriptor identity, the exact preserved Stock
pvmfw image, the private production vbmeta_system key, and an explicit
--execute flag.

Required raw-dir files:
  system.img
  product.img
  system_ext.img

Outputs include raw finalized images, sparse flash images, a private-signed
flags-zero vbmeta_system.img, AVB/filesystem/round-trip checks, and summary.env.
EOF
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
artifact_root="/mnt/ssd2/tb321fu_image_backups/m9675_clean_no_ccache_build_20260810_UNNCLu"
manifest="/mnt/ssd2/tb321fu_image_backups/m9676_m9675_clean_install_20260811_cWWLPs/post_gapps_immutable_manifest.env"
candidate_system_dlkm_entry="IMAGES/system_dlkm.img"
candidate_vbmeta_system="$artifact_root/phase3_flags0_matching_avb_zux/vbmeta_system.img"
candidate_ota="$artifact_root/final_phase3_ota_zux/lineage-23.2-20260810-UNOFFICIAL-kirby-m9675-phase3-zux.zip"
candidate_target_files="$artifact_root/phase3_finalized_target_files_zux/final_target_files.zip"
gapps_zip="$repo_root/MindTheGapps-16.0.0-arm64-20260409_073023.zip"
vbmeta_system_key="/mnt/ssd2/tb321fu_private_signing_keys/avb/kirby-vbmeta-system.pem"
vbmeta_system_pub="/mnt/ssd2/tb321fu_private_signing_keys/avb/kirby-vbmeta-system.avbpubkey"
stock_pvmfw_source="$artifact_root/phase3_stock_input_zux/pvmfw.img"

expected_manifest_sha256="76f86f0a4a16458b4b8ad1b542b59d4e42c2e21b3471d17043fd603f1e590bf9"
expected_ota_sha256="a68f0f00465c0a0d4dbbc3dc3603c5801d1483abd15675ab7e4c4e9202419aa9"
expected_target_files_sha256="e73d3536f6980dbcc98263eb2c9aec14750afe03f15dfa180b72bd57d6e7cbf6"
expected_gapps_sha256="a6ff8b8c31f7ccd0a9f2fd651fa4438a8e39a5f63b95be246ea1f98982af2c28"
expected_pvmfw_sha256="7febe8ccadacf3a8dd2dfa85f98385fdca35044046b592b119849dd8c9428dc5"
expected_pvmfw_digest="33a68c350837f8ac470bfb43817019cb56c8f47dd6e0a9cca941f550755e4ff6"
expected_system_dlkm_sha256="52bf52bef0899f01f009654a4280b59f5665abcbfc6c084836d1f75d2959a745"
expected_vbmeta_system_sha256="8048e4d67841583f71f25ffc60481aa0dda3dbbd08d0abf4ce5cd4e8ede3bb18"
expected_key_sha1="985bff031a3d7b8627bf2d705298053cd60fc5e3"
expected_salt="a3e8b92e850c3f698aeacaddf4d230344452e07c9158aa50314b190d5031167e"
expected_fingerprint="Lenovo/lineage_kirby/kirby:16/BP4A.251205.006/eng.romano:user/test-keys"

host_bin="$repo_root/out/host/linux-x86/bin"
avbtool="$host_bin/avbtool"
img2simg="$host_bin/img2simg"
simg2img="$host_bin/simg2img"

host_preflight_only="no"
execute="no"
raw_dir=""
pvmfw_image=""
output_dir=""
manifest_overridden="no"
manifest_sha256_overridden="no"

while (( $# > 0 )); do
  case "$1" in
    --host-preflight-only)
      host_preflight_only="yes"
      shift
      ;;
    --raw-dir)
      raw_dir="${2:?missing --raw-dir value}"
      shift 2
      ;;
    --pvmfw-image)
      pvmfw_image="${2:?missing --pvmfw-image value}"
      shift 2
      ;;
    --install-manifest)
      manifest="${2:?missing --install-manifest value}"
      manifest_overridden="yes"
      shift 2
      ;;
    --install-manifest-sha256)
      expected_manifest_sha256="${2:?missing --install-manifest-sha256 value}"
      manifest_sha256_overridden="yes"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing --output-dir value}"
      shift 2
      ;;
    --execute)
      execute="yes"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'Unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ "$manifest_overridden" != "$manifest_sha256_overridden" ]]; then
  printf '%s\n' \
    '--install-manifest and --install-manifest-sha256 must be provided together' \
    >&2
  exit 2
fi

sha256_of() {
  sha256sum "$1" | awk '{print $1}'
}

require_sha256() {
  local path="$1"
  local expected="$2"
  local label="$3"
  if [[ ! -f "$path" ]]; then
    printf 'Missing %s: %s\n' "$label" "$path" >&2
    return 1
  fi
  local actual
  actual="$(sha256_of "$path")"
  if [[ "$actual" != "$expected" ]]; then
    printf '%s SHA-256 mismatch: expected=%s actual=%s path=%s\n' \
      "$label" "$expected" "$actual" "$path" >&2
    return 1
  fi
}

require_info_token() {
  local info_file="$1"
  local token="$2"
  local label="$3"
  if ! grep -Fq "$token" "$info_file"; then
    printf '%s missing AVB token: %s\n' "$label" "$token" >&2
    return 1
  fi
}

normalize_partition_info() {
  sed -E \
    -e 's/Minimum libavb version:[[:space:]]+1\.0 \(Sparse\)/Minimum libavb version:   1.0/' \
    -e 's/(Root Digest:[[:space:]]+)[0-9a-f]+/\1<NORMALIZED>/' \
    "$1"
}

host_preflight() {
  for tool in "$avbtool" "$img2simg" "$simg2img"; do
    [[ -x "$tool" ]] || {
      printf 'Missing host tool: %s\n' "$tool" >&2
      return 1
    }
  done
  for tool in cmp debugfs e2fsck python3 sha1sum sha256sum stat unzip; do
    command -v "$tool" >/dev/null 2>&1 || {
      printf 'Missing host tool: %s\n' "$tool" >&2
      return 1
    }
  done

  require_sha256 "$manifest" "$expected_manifest_sha256" phase_b_manifest
  require_sha256 "$candidate_ota" "$expected_ota_sha256" owner_signed_ota
  require_sha256 "$candidate_target_files" \
    "$expected_target_files_sha256" final_target_files
  require_sha256 "$gapps_zip" "$expected_gapps_sha256" official_gapps
  local streamed_system_dlkm_sha256
  streamed_system_dlkm_sha256="$(
    unzip -p "$candidate_target_files" "$candidate_system_dlkm_entry" |
      sha256sum | awk '{print $1}'
  )"
  [[ "$streamed_system_dlkm_sha256" == "$expected_system_dlkm_sha256" ]] || {
    printf 'Target-files system_dlkm hash mismatch\n' >&2
    return 1
  }
  require_sha256 "$candidate_vbmeta_system" \
    "$expected_vbmeta_system_sha256" candidate_vbmeta_system

  [[ -f "$vbmeta_system_key" && -f "$vbmeta_system_pub" ]] || {
    printf 'Missing private vbmeta_system key boundary\n' >&2
    return 1
  }
  [[ "$(stat -c %a "$vbmeta_system_key")" == "600" ]] || {
    printf 'Private vbmeta_system key mode is not 0600\n' >&2
    return 1
  }
  [[ "$(sha1sum "$vbmeta_system_pub" | awk '{print $1}')" == \
      "$expected_key_sha1" ]] || {
    printf 'vbmeta_system public-key identity mismatch\n' >&2
    return 1
  }

  local candidate_info
  candidate_info="$($avbtool info_image --image "$candidate_vbmeta_system")"
  grep -Fq "Public key (sha1):        $expected_key_sha1" \
    <<<"$candidate_info"
  grep -Fq 'Algorithm:                SHA256_RSA4096' <<<"$candidate_info"
  grep -Fq 'Rollback Index:           1762300800' <<<"$candidate_info"
  grep -Fq 'Flags:                    0' <<<"$candidate_info"
  for partition in pvmfw product system system_dlkm system_ext; do
    grep -Eq "^[[:space:]]+Partition Name:[[:space:]]+$partition$" \
      <<<"$candidate_info"
  done

  local streamed_pvmfw_sha256
  streamed_pvmfw_sha256="$(sha256sum "$stock_pvmfw_source" | awk '{print $1}')"
  [[ "$streamed_pvmfw_sha256" == "$expected_pvmfw_sha256" ]] || {
    printf 'Stock pvmfw fallback hash mismatch\n' >&2
    return 1
  }

  [[ -d "$repo_root/out" ]] || {
    printf 'Required clean-build out tree is missing\n' >&2
    return 1
  }
}

host_preflight

if [[ "$host_preflight_only" == "yes" ]]; then
  if [[ "$execute" == "yes" || -n "$raw_dir$pvmfw_image$output_dir" ]]; then
    printf '--host-preflight-only cannot be combined with execution inputs\n' >&2
    exit 2
  fi
  cat <<'EOF'
status=pass
classification=m9675_post_gapps_avb_finalizer_host_preflight_pass
candidate=m9675
official_gapps=exact
ota=exact
target_files=exact
system_dlkm=exact
pvmfw_stock_fallback=exact
vbmeta_system_private_key_identity=exact
out_preserved=yes
ccache_required=no
device_command_count=0
EOF
  exit 0
fi

if [[ "$execute" != "yes" ]]; then
  printf 'Execution requires explicit --execute\n' >&2
  usage >&2
  exit 2
fi
if [[ -z "$raw_dir" || -z "$pvmfw_image" || -z "$output_dir" ]]; then
  printf 'Execution requires --raw-dir, --pvmfw-image, and --output-dir\n' >&2
  exit 2
fi
if [[ ! -d "$raw_dir" ]]; then
  printf 'Raw input directory does not exist: %s\n' "$raw_dir" >&2
  exit 2
fi
if [[ -e "$output_dir" ]]; then
  printf 'Output path must not already exist: %s\n' "$output_dir" >&2
  exit 2
fi

require_sha256 "$pvmfw_image" "$expected_pvmfw_sha256" preserved_pvmfw

declare -A partition_size=(
  [system]=1258291200
  [product]=1610612736
  [system_ext]=671088640
)
declare -A original_size=(
  [system]=1238351872
  [product]=1585115136
  [system_ext]=660418560
)
declare -A source_payload_sha256=(
  [system]=efef03e4b9abd0d3d8f968ef5c74acfabc0bb9445fac30ec8c1c083f37b49c7a
  [product]=7f2bdc7c705b76236863685455632f01cc964a392bebed9031a4935ca6e9740e
  [system_ext]=ae001928027f9a8ab98a635e3240f3daaba8fd9258d9c0e5cb9e48995d5affd8
)
declare -A source_root_digest=(
  [system]=d302917c581fdea3714ea6a41a333f0397c9de98b261f6ae2ad48b18ac705b09
  [product]=8ac0a0f0ce814c92d19ce175dab2d94b63fc59544b1247cf328386510b17f0e7
  [system_ext]=73889e70aa6ea5c1845a02cac2d35af250caa420172ad078f5128cb9e2dcbdfc
)

mkdir -p "$output_dir" "$output_dir/final" "$output_dir/sparse" \
  "$output_dir/roundtrip" "$output_dir/input_info" \
  "$output_dir/final_info" "$output_dir/checks" \
  "$output_dir/checks/gapps_payloads"

current_step="initializing"
failure_reason="none"
write_summary() {
  local result_status="$1"
  local result_classification="$2"
  {
    printf 'status=%s\n' "$result_status"
    printf 'classification=%s\n' "$result_classification"
    printf 'candidate=m9675\n'
    printf 'current_step=%s\n' "$current_step"
    printf 'failure_reason=%s\n' "$failure_reason"
    printf 'input_mutation=none\n'
    printf 'device_mutation=none\n'
    printf 'device_command_count=0\n'
    printf 'private_key_material_copied=no\n'
  } > "$output_dir/summary.env"
}
handle_error() {
  local rc=$?
  trap - ERR
  failure_reason="step_${current_step}_rc_${rc}"
  write_summary fail m9675_post_gapps_avb_finalize_fail
  printf 'M9.675 post-GApps AVB finalization failed at %s (rc=%s)\n' \
    "$current_step" "$rc" >&2
  exit "$rc"
}
trap handle_error ERR

exec > >(tee "$output_dir/finalize.log") 2>&1
export PATH="$host_bin:$PATH"

current_step="input_preflight"
: > "$output_dir/input_images.sha256"
for partition in system product system_ext; do
  input_image="$raw_dir/$partition.img"
  [[ -f "$input_image" ]] || {
    printf 'Missing raw input: %s\n' "$input_image" >&2
    false
  }
  [[ "$(stat -c %s "$input_image")" == "${partition_size[$partition]}" ]] || {
    printf '%s raw input partition size mismatch\n' "$partition" >&2
    false
  }
  input_sha256="$(sha256_of "$input_image")"
  [[ "$input_sha256" != "${source_payload_sha256[$partition]}" ]] || {
    printf '%s is still the GApps-free M9.675 payload\n' "$partition" >&2
    false
  }
  printf '%s  %s\n' "$input_sha256" "$input_image" \
    >> "$output_dir/input_images.sha256"

  input_info="$output_dir/input_info/$partition.txt"
  "$avbtool" info_image --image "$input_image" > "$input_info"
  require_info_token "$input_info" \
    "Image size:               ${partition_size[$partition]} bytes" "$partition"
  require_info_token "$input_info" \
    "Original image size:      ${original_size[$partition]} bytes" "$partition"
  require_info_token "$input_info" \
    "Image Size:            ${original_size[$partition]} bytes" "$partition"
  require_info_token "$input_info" "Partition Name:        $partition" "$partition"
  require_info_token "$input_info" "Salt:                  $expected_salt" "$partition"
  require_info_token "$input_info" \
    "Root Digest:           ${source_root_digest[$partition]}" "$partition"
  require_info_token "$input_info" 'Data Block Size:       4096 bytes' "$partition"
  require_info_token "$input_info" 'Hash Block Size:       4096 bytes' "$partition"
  require_info_token "$input_info" 'FEC num roots:         2' "$partition"
  require_info_token "$input_info" 'Hash Algorithm:        sha256' "$partition"
  require_info_token "$input_info" 'Algorithm:                NONE' "$partition"
  require_info_token "$input_info" 'Flags:                    0' "$partition"
  require_info_token "$input_info" \
    "Prop: com.android.build.$partition.os_version -> '16'" "$partition"
  require_info_token "$input_info" \
    "Prop: com.android.build.$partition.fingerprint -> '$expected_fingerprint'" \
    "$partition"
  require_info_token "$input_info" \
    "Prop: com.android.build.$partition.security_patch -> '2026-07-01'" \
    "$partition"

  if "$avbtool" verify_image --image "$input_image" \
      > "$output_dir/checks/${partition}_modified_negative.txt" 2>&1; then
    printf '%s raw image still verifies; expected Recovery-modified data\n' \
      "$partition" >&2
    false
  fi
done

payload_specs=(
  'product|/priv-app/Phonesky/Phonesky.apk|8ee254546102d2a6accf269abe62869c54b098e1ba54fd538a47d2f79b9991d2'
  'product|/priv-app/GmsCore/GmsCore.apk|25c27184482da38ea7ddc8b75488eaeb49e756dae1096ded20912092ea30c19b'
  'system_ext|/priv-app/GoogleServicesFramework/GoogleServicesFramework.apk|41c0d547ac1466e87ccf783e36192cacbda0f6010128327a2503b4330dc8b534'
  'system_ext|/priv-app/SetupWizard/SetupWizard.apk|ea8fffab89ca4ac161057d21b5abe0f9e6cd7bb2f9970df3173c02c23a21b8fd'
)
: > "$output_dir/checks/gapps_payloads.tsv"
for payload_spec in "${payload_specs[@]}"; do
  IFS='|' read -r payload_partition payload_relative expected_payload_sha256 \
    <<< "$payload_spec"
  payload_dump="$output_dir/checks/gapps_payloads/${payload_partition}_$(basename "$payload_relative")"
  payload_stat="$payload_dump.stat"
  debugfs -R "stat $payload_relative" "$raw_dir/$payload_partition.img" \
    > "$payload_stat" 2>&1
  grep -Eq 'Type:[[:space:]]+regular[[:space:]]+Mode:[[:space:]]+0644' \
    "$payload_stat"
  debugfs -R "dump $payload_relative $payload_dump" \
    "$raw_dir/$payload_partition.img" \
    > "$payload_dump.debugfs.txt" 2>&1
  actual_payload_sha256="$(sha256_of "$payload_dump")"
  [[ "$actual_payload_sha256" == "$expected_payload_sha256" ]] || {
    printf 'GApps payload mismatch: %s:%s expected=%s actual=%s\n' \
      "$payload_partition" "$payload_relative" \
      "$expected_payload_sha256" "$actual_payload_sha256" >&2
    false
  }
  printf '%s\t%s\t%s\tpass\n' \
    "$payload_partition" "$payload_relative" "$actual_payload_sha256" \
    >> "$output_dir/checks/gapps_payloads.tsv"
done

"$avbtool" info_image --image "$pvmfw_image" \
  > "$output_dir/input_info/pvmfw.txt"
require_info_token "$output_dir/input_info/pvmfw.txt" \
  'Image Size:            774144 bytes' pvmfw
require_info_token "$output_dir/input_info/pvmfw.txt" \
  "Digest:                $expected_pvmfw_digest" pvmfw

current_step="filesystem_refinalization"
for partition in system product system_ext; do
  input_image="$raw_dir/$partition.img"
  final_image="$output_dir/final/$partition.img"
  cp --sparse=always "$input_image" "$final_image"
  "$avbtool" erase_footer --image "$final_image"
  [[ "$(stat -c %s "$final_image")" == "${original_size[$partition]}" ]]

  e2fsck -fn "$final_image" \
    > "$output_dir/checks/e2fsck_${partition}_before_footer.txt" 2>&1

  "$avbtool" add_hashtree_footer \
    --image "$final_image" \
    --partition_size "${partition_size[$partition]}" \
    --partition_name "$partition" \
    --hash_algorithm sha256 \
    --salt "$expected_salt" \
    --block_size 4096 \
    --fec_num_roots 2 \
    --algorithm NONE \
    --flags 0 \
    --prop "com.android.build.$partition.os_version:16" \
    --prop "com.android.build.$partition.fingerprint:$expected_fingerprint" \
    --prop "com.android.build.$partition.security_patch:2026-07-01"

  final_info="$output_dir/final_info/$partition.txt"
  "$avbtool" info_image --image "$final_image" > "$final_info"
  normalize_partition_info "$output_dir/input_info/$partition.txt" \
    > "$output_dir/checks/${partition}_input_info.normalized"
  normalize_partition_info "$final_info" \
    > "$output_dir/checks/${partition}_final_info.normalized"
  cmp -s \
    "$output_dir/checks/${partition}_input_info.normalized" \
    "$output_dir/checks/${partition}_final_info.normalized"

  final_root_digest="$({ awk '/Root Digest:/ {print $3; exit}' "$final_info"; })"
  [[ "$final_root_digest" =~ ^[0-9a-f]{64}$ ]]
  [[ "$final_root_digest" != "${source_root_digest[$partition]}" ]]

  "$avbtool" verify_image --image "$final_image" \
    > "$output_dir/checks/verify_${partition}.txt" 2>&1
  e2fsck -fn "$final_image" \
    > "$output_dir/checks/e2fsck_${partition}_final.txt" 2>&1

  "$img2simg" "$final_image" "$output_dir/sparse/$partition.img"
  "$simg2img" "$output_dir/sparse/$partition.img" \
    "$output_dir/roundtrip/$partition.img"
  cmp -s "$final_image" "$output_dir/roundtrip/$partition.img"
  rm -f "$output_dir/roundtrip/$partition.img"
done

current_step="vbmeta_system_generation"
cp --sparse=always "$pvmfw_image" "$output_dir/final/pvmfw.img"
unzip -p "$candidate_target_files" "$candidate_system_dlkm_entry" \
  > "$output_dir/final/system_dlkm.img"
require_sha256 "$output_dir/final/system_dlkm.img" \
  "$expected_system_dlkm_sha256" system_dlkm_final

generated_vbmeta_system="$output_dir/final/vbmeta_system.img"
"$avbtool" make_vbmeta_image \
  --output "$generated_vbmeta_system" \
  --algorithm SHA256_RSA4096 \
  --key "$vbmeta_system_key" \
  --padding_size 4096 \
  --rollback_index 1762300800 \
  --flags 0 \
  --include_descriptors_from_image "$output_dir/final/pvmfw.img" \
  --include_descriptors_from_image "$output_dir/final/product.img" \
  --include_descriptors_from_image "$output_dir/final/system.img" \
  --include_descriptors_from_image "$output_dir/final/system_dlkm.img" \
  --include_descriptors_from_image "$output_dir/final/system_ext.img"

"$avbtool" info_image --image "$candidate_vbmeta_system" \
  > "$output_dir/checks/candidate_vbmeta_system_info.txt"
"$avbtool" info_image --image "$generated_vbmeta_system" \
  > "$output_dir/final_info/vbmeta_system.txt"
normalize_partition_info "$output_dir/checks/candidate_vbmeta_system_info.txt" \
  > "$output_dir/checks/candidate_vbmeta_system_info.normalized"
normalize_partition_info "$output_dir/final_info/vbmeta_system.txt" \
  > "$output_dir/checks/final_vbmeta_system_info.normalized"
cmp -s \
  "$output_dir/checks/candidate_vbmeta_system_info.normalized" \
  "$output_dir/checks/final_vbmeta_system_info.normalized"

"$avbtool" verify_image \
  --image "$generated_vbmeta_system" \
  --key "$vbmeta_system_key" \
  > "$output_dir/checks/verify_vbmeta_system_graph.txt" 2>&1

current_step="input_immutability_and_summary"
sha256sum \
  "$output_dir/final/system.img" \
  "$output_dir/final/product.img" \
  "$output_dir/final/system_ext.img" \
  "$output_dir/final/vbmeta_system.img" \
  > "$output_dir/final_images.sha256"
sha256sum "$output_dir/sparse/"*.img > "$output_dir/sparse_images.sha256"

while read -r before_sha input_image; do
  after_sha="$(sha256_of "$input_image")"
  [[ "$after_sha" == "$before_sha" ]]
done < "$output_dir/input_images.sha256"
require_sha256 "$pvmfw_image" "$expected_pvmfw_sha256" preserved_pvmfw_after

current_step="complete"
write_summary pass m9675_post_gapps_avb_finalize_pass
cat <<EOF
status=pass
classification=m9675_post_gapps_avb_finalize_pass
output_dir=$output_dir
finalized_partitions=system,product,system_ext,vbmeta_system
avb_algorithm=SHA256_RSA4096
avb_flags=0
vbmeta_system_public_key_sha1=$expected_key_sha1
input_mutation=none
device_mutation=none
device_command_count=0
private_key_material_copied=no
EOF
