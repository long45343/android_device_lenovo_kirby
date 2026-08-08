#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_official_gapps_target_files_provision.sh \
    --target-files ZIP --output-dir DIR [options]

Options:
  --target-files ZIP  Coherent TB321FU target-files archive to provision.
  --gapps-zip ZIP     Unchanged official MindTheGapps package.
                      Default: repository-pinned Android 16 ARM64 package.
  --output-dir DIR    New or empty evidence/output directory.
  --work-root DIR     Filesystem for the large temporary target-files tree.
                      Default: /tmp.
  --stock-work-dir DIR
                      Directory containing the preserved Stock pvmfw.img.
                      Default: repository Stock .106 image directory.
  --keep-work         Preserve the temporary tree for diagnosis.
  -h, --help          Show this help.

This is a host-only, fail-closed provisioning tool. It verifies the unchanged
official MindTheGapps whole-file signature and pinned SHA-256, overlays the
official payload into a coherent target-files tree using the upstream
installer's device-independent semantics, then asks AOSP releasetools to
regenerate system/product/system_ext, their AVB hashtrees, vbmeta_system, and
top-level vbmeta.

It never invokes adb or fastboot, never changes the device, never modifies the
official package, and never writes private signing keys to the device or the
output bundle.
EOF
}

serial="HA2C5K1V"
target_files=""
output_dir=""
work_root="/tmp"
stock_work_dir=""
keep_work="no"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
stock_work_dir="$repo_root/stock_rom/extracted_20260613_TB321FU_ZUX_1.5.10.106_Tool/TB321FU_ZUX_1.5.10.106_Tool/image"
gapps_zip="$repo_root/MindTheGapps-16.0.0-arm64-20260409_073023.zip"
gapps_cert="$repo_root/device/lenovo/kirby/security/mindthegapps.x509.pem"
expected_gapps_sha256="a6ff8b8c31f7ccd0a9f2fd651fa4438a8e39a5f63b95be246ea1f98982af2c28"
expected_gapps_cert_pem_sha256="efd45e07d29a13db60f6db46a6d8b7c42f65ed657b274a3e946c850766bc1399"
expected_gapps_cert_fingerprint="91370E897E35BD90A262B73E8296661819C13D5467FD30A10DF848DE14F56776"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target-files)
      target_files="${2:?missing --target-files value}"
      shift 2
      ;;
    --gapps-zip)
      gapps_zip="${2:?missing --gapps-zip value}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing --output-dir value}"
      shift 2
      ;;
    --work-root)
      work_root="${2:?missing --work-root value}"
      shift 2
      ;;
    --stock-work-dir)
      stock_work_dir="${2:?missing --stock-work-dir value}"
      shift 2
      ;;
    --keep-work)
      keep_work="yes"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$target_files" || -z "$output_dir" ]]; then
  echo "--target-files and --output-dir are required" >&2
  usage >&2
  exit 2
fi

target_files="$(realpath -e "$target_files")"
gapps_zip="$(realpath -e "$gapps_zip")"
gapps_cert="$(realpath -e "$gapps_cert")"
work_root="$(realpath -e "$work_root")"
stock_work_dir="$(realpath -e "$stock_work_dir")"
output_dir="$(realpath -m "$output_dir")"

if [[ ! -f "$stock_work_dir/pvmfw.img" ]]; then
  echo "--stock-work-dir does not contain pvmfw.img: $stock_work_dir" >&2
  exit 2
fi

case "$output_dir/" in
  "$repo_root/"*)
    echo "--output-dir must be outside the source tree" >&2
    exit 2
    ;;
esac
if [[ -d "$output_dir" ]] &&
   [[ -n "$(find "$output_dir" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
  echo "--output-dir must be new or empty: $output_dir" >&2
  exit 2
fi
mkdir -p "$output_dir"

current_step="initializing"
work_dir=""
failure_reasons=()
target_product="missing"
target_sdk="missing"
target_build_type="missing"
target_avb_flags="missing"
gapps_hash_status="missing"
gapps_signature_status="missing"
gapps_certificate_status="missing"
target_files_extract_status="missing"
payload_overlay_status="missing"
vendor_presigned_apex_metadata_status="missing"
invalid_exchange_filter_status="missing"
filesystem_config_status="missing"
image_rebuild_status="missing"
unchanged_image_status="missing"
avb_graph_status="missing"
payload_byte_verification_status="missing"
filesystem_check_status="missing"
affected_image_count=0
verified_payload_file_count=0

write_summary() {
  local status="$1"
  local classification="$2"
  local failure_count failure_csv
  failure_count="${#failure_reasons[@]}"
  failure_csv="none"
  if (( failure_count > 0 )); then
    failure_csv="$(IFS=,; printf '%s' "${failure_reasons[*]}")"
  fi
  {
    printf 'status=%s\n' "$status"
    printf 'classification=%s\n' "$classification"
    printf 'serial=%s\n' "$serial"
    printf 'current_step=%s\n' "$current_step"
    printf 'target_files=%s\n' "$target_files"
    printf 'target_product=%s\n' "$target_product"
    printf 'target_sdk=%s\n' "$target_sdk"
    printf 'target_build_type=%s\n' "$target_build_type"
    printf 'target_avb_flags=%s\n' "$target_avb_flags"
    printf 'stock_work_dir=%s\n' "$stock_work_dir"
    printf 'pvmfw_sha256=%s\n' \
      "$(sha256sum "$stock_work_dir/pvmfw.img" | awk '{print $1}')"
    printf 'gapps_zip=%s\n' "$gapps_zip"
    printf 'gapps_expected_sha256=%s\n' "$expected_gapps_sha256"
    printf 'gapps_hash_status=%s\n' "$gapps_hash_status"
    printf 'gapps_signature_status=%s\n' "$gapps_signature_status"
    printf 'gapps_certificate_status=%s\n' "$gapps_certificate_status"
    printf 'target_files_extract_status=%s\n' "$target_files_extract_status"
    printf 'payload_overlay_status=%s\n' "$payload_overlay_status"
    printf 'vendor_presigned_apex_metadata_status=%s\n' \
      "$vendor_presigned_apex_metadata_status"
    printf 'invalid_exchange_filter_status=%s\n' \
      "$invalid_exchange_filter_status"
    printf 'filesystem_config_status=%s\n' "$filesystem_config_status"
    printf 'image_rebuild_status=%s\n' "$image_rebuild_status"
    printf 'unchanged_image_status=%s\n' "$unchanged_image_status"
    printf 'avb_graph_status=%s\n' "$avb_graph_status"
    printf 'payload_byte_verification_status=%s\n' "$payload_byte_verification_status"
    printf 'filesystem_check_status=%s\n' "$filesystem_check_status"
    printf 'affected_image_count=%s\n' "$affected_image_count"
    printf 'verified_payload_file_count=%s\n' "$verified_payload_file_count"
    printf 'official_zip_modified=no\n'
    printf 'official_updater_executed=no\n'
    printf 'recovery_policy_changed=no\n'
    printf 'device_mutation=none\n'
    printf 'private_keys_copied_to_output=no\n'
    printf 'preserve_userdata_required=yes\n'
    printf 'preserve_metadata_required=yes\n'
    printf 'preserve_slot_b_required=yes\n'
    printf 'failure_count=%s\n' "$failure_count"
    printf 'failure_reasons=%s\n' "$failure_csv"
    if [[ -n "$work_dir" ]]; then
      if [[ "$keep_work" == "yes" ]]; then
        printf 'work_dir=%s\n' "$work_dir"
      else
        printf 'work_dir=removed_on_exit\n'
      fi
    fi
  } > "$output_dir/summary.env"
}

cleanup() {
  if [[ -n "$work_dir" && -d "$work_dir" && "$keep_work" != "yes" ]]; then
    case "$work_dir/" in
      "$work_root"/tb321fu-official-gapps-provision.*/*)
        rm -rf -- "$work_dir"
        ;;
      *)
        printf 'refusing to remove unexpected work directory: %s\n' \
          "$work_dir" >&2
        ;;
    esac
  fi
}

handle_error() {
  local rc=$?
  trap - ERR
  failure_reasons+=("step_${current_step}_rc_${rc}")
  write_summary "fail" "official_gapps_target_files_provision_fail"
  printf 'Provisioning failed at %s (rc=%s)\n' "$current_step" "$rc" >&2
  exit "$rc"
}

trap cleanup EXIT
trap handle_error ERR

host_bin="$repo_root/out/host/linux-x86/bin"
required_tools=(
  "$host_bin/add_img_to_target_files"
  "$host_bin/avbtool"
  "$host_bin/check_ota_package_signature"
  "$host_bin/fs_config"
  "$host_bin/simg2img"
)
for tool_file in "${required_tools[@]}"; do
  if [[ ! -x "$tool_file" ]]; then
    failure_reasons+=("missing_host_tool_$(basename "$tool_file")")
  fi
done
for tool_name in debugfs e2fsck openssl python3 sha256sum unzip; do
  if ! command -v "$tool_name" >/dev/null 2>&1; then
    failure_reasons+=("missing_host_tool_${tool_name}")
  fi
done
if (( ${#failure_reasons[@]} > 0 )); then
  current_step="host_tool_preflight"
  write_summary "fail" "official_gapps_target_files_provision_host_tool_fail"
  exit 1
fi

available_kib="$(df -Pk "$work_root" | awk 'NR == 2 {print $4}')"
if [[ ! "$available_kib" =~ ^[0-9]+$ ]] || (( available_kib < 12582912 )); then
  failure_reasons+=("work_root_requires_12GiB_free")
  current_step="work_space_preflight"
  write_summary "fail" "official_gapps_target_files_provision_space_fail"
  exit 1
fi

exec > >(tee "$output_dir/provision.log") 2>&1

current_step="input_hashes"
sha256sum "$target_files" > "$output_dir/source_target_files.sha256"
actual_gapps_sha256="$(sha256sum "$gapps_zip" | awk '{print $1}')"
printf '%s  %s\n' "$actual_gapps_sha256" "$gapps_zip" \
  > "$output_dir/official_gapps.sha256"
if [[ "$actual_gapps_sha256" != "$expected_gapps_sha256" ]]; then
  failure_reasons+=("official_gapps_sha256_mismatch")
  false
fi
gapps_hash_status="pass"

actual_cert_pem_sha256="$(sha256sum "$gapps_cert" | awk '{print $1}')"
if [[ "$actual_cert_pem_sha256" != "$expected_gapps_cert_pem_sha256" ]]; then
  failure_reasons+=("pinned_gapps_certificate_file_mismatch")
  false
fi

current_step="zip_structure_validation"
python3 - "$target_files" "$gapps_zip" \
  > "$output_dir/zip_structure_validation.txt" <<'PY'
import os
import stat
import sys
import zipfile

for archive_path in sys.argv[1:]:
    seen = set()
    with zipfile.ZipFile(archive_path) as archive:
        for info in archive.infolist():
            name = info.filename
            normalized = os.path.normpath(name)
            if (
                not name
                or name.startswith("/")
                or normalized == ".."
                or normalized.startswith("../")
                or "\x00" in name
            ):
                raise SystemExit(f"unsafe_entry={archive_path}:{name!r}")
            if name in seen:
                raise SystemExit(f"duplicate_entry={archive_path}:{name!r}")
            seen.add(name)
            unix_mode = (info.external_attr >> 16) & 0xFFFF
            if stat.S_ISLNK(unix_mode):
                target = archive.read(info).decode("utf-8")
                resolved = os.path.normpath(
                    os.path.join(os.path.dirname(name), target)
                )
                if (
                    (not os.path.isabs(target) and resolved == "..")
                    or resolved.startswith("../")
                ):
                    raise SystemExit(
                        f"unsafe_symlink={archive_path}:{name!r}->{target!r}"
                    )
    print(f"archive={archive_path} entries={len(seen)} status=pass")
PY

current_step="official_package_signature"
"$host_bin/check_ota_package_signature" "$gapps_cert" "$gapps_zip" \
  > "$output_dir/whole_file_signature_check.txt" 2>&1
gapps_signature_status="pass"

unzip -p "$gapps_zip" META-INF/com/android/otacert \
  > "$output_dir/embedded_mindthegapps_otacert.pem"
if ! cmp -s "$gapps_cert" "$output_dir/embedded_mindthegapps_otacert.pem"; then
  failure_reasons+=("embedded_gapps_certificate_mismatch")
  false
fi
actual_cert_fingerprint="$(
  openssl x509 -in "$gapps_cert" -noout -fingerprint -sha256 |
    sed 's/^.*=//; s/://g'
)"
if [[ "$actual_cert_fingerprint" != "$expected_gapps_cert_fingerprint" ]]; then
  failure_reasons+=("gapps_certificate_fingerprint_mismatch")
  false
fi
openssl x509 -in "$gapps_cert" -noout -subject -issuer -serial \
  > "$output_dir/gapps_certificate_identity.txt"
printf 'sha256_fingerprint=%s\n' "$actual_cert_fingerprint" \
  >> "$output_dir/gapps_certificate_identity.txt"
gapps_certificate_status="pass"

current_step="work_tree_creation"
work_dir="$(mktemp -d "$work_root/tb321fu-official-gapps-provision.XXXXXX")"
target_root="$work_dir/target_files"
payload_root="$work_dir/gapps"
mkdir -p "$target_root" "$payload_root"

current_step="target_files_extract"
unzip -q "$target_files" -d "$target_root"
target_files_extract_status="pass"

current_step="target_identity_preflight"
system_build_prop="$target_root/SYSTEM/build.prop"
gapps_build_prop="$payload_root/build.prop"
misc_info="$target_root/META/misc_info.txt"
for required_file in \
  "$system_build_prop" \
  "$misc_info" \
  "$target_root/META/file_contexts.bin" \
  "$target_root/META/filesystem_config.txt" \
  "$target_root/META/product_filesystem_config.txt" \
  "$target_root/META/system_ext_filesystem_config.txt"; do
  if [[ ! -f "$required_file" ]]; then
    failure_reasons+=("target_files_missing_$(basename "$required_file")")
  fi
done
if (( ${#failure_reasons[@]} > 0 )); then
  false
fi

target_product="$(
  awk -F= '$1 == "ro.product.system.device" {print $2; exit}' \
    "$system_build_prop"
)"
target_sdk="$(
  awk -F= '$1 == "ro.build.version.sdk" {print $2; exit}' \
    "$system_build_prop"
)"
target_build_type="$(
  awk -F= '$1 == "ro.build.type" {print $2; exit}' "$system_build_prop"
)"
target_avb_args="$(
  awk -F= '$1 == "avb_vbmeta_args" {sub(/^[^=]*=/, ""); print; exit}' \
    "$misc_info"
)"
target_avb_flags="$(
  sed -En 's/.*--flags[[:space:]]+([0-9]+).*/\1/p' \
    <<< "$target_avb_args"
)"
if [[ "$target_product" != "kirby" || "$target_sdk" != "36" ]]; then
  failure_reasons+=("target_identity_not_kirby_sdk36")
  false
fi
if [[ "$target_build_type" != "user" && "$target_build_type" != "userdebug" ]]; then
  failure_reasons+=("unsupported_target_build_type_${target_build_type:-missing}")
  false
fi
if [[ "$target_avb_flags" != "0" ]]; then
  failure_reasons+=("target_top_level_avb_flags_not_zero")
  false
fi
if ! rg -q '^avb_enable=true$' "$misc_info" ||
   ! rg -q '^avb_vbmeta_system=system system_ext product$' "$misc_info"; then
  failure_reasons+=("target_avb_layout_mismatch")
  false
fi

top_level_algorithm="$(
  awk -F= '$1 == "avb_vbmeta_algorithm" {print $2; exit}' "$misc_info"
)"
vbmeta_system_algorithm="$(
  awk -F= '$1 == "avb_vbmeta_system_algorithm" {print $2; exit}' "$misc_info"
)"
case "$top_level_algorithm:$vbmeta_system_algorithm" in
  SHA256_RSA2048:SHA256_RSA2048|SHA256_RSA2048:SHA256_RSA4096|SHA256_RSA4096:SHA256_RSA2048|SHA256_RSA4096:SHA256_RSA4096)
    ;;
  *)
    failure_reasons+=("unsupported_vbmeta_algorithms")
    false
    ;;
esac

current_step="input_image_manifest"
(
  cd "$target_root/IMAGES"
  sha256sum *.img | LC_ALL=C sort
) > "$output_dir/input_images.sha256"

current_step="gapps_payload_extract"
unzip -q "$gapps_zip" 'build.prop' 'system/*' -d "$payload_root"
gapps_arch="$(awk -F= '$1 == "arch" {print $2; exit}' "$gapps_build_prop")"
gapps_sdk="$(awk -F= '$1 == "version" {print $2; exit}' "$gapps_build_prop")"
if [[ "$gapps_arch" != "arm64" || "$gapps_sdk" != "$target_sdk" ]]; then
  failure_reasons+=("gapps_arch_or_sdk_mismatch")
  false
fi

current_step="payload_device_filter"
rm -rf -- "$payload_root/system/product/priv-app/VelvetTitan"
invalid_exchange_relative="system/product/app/PrebuiltExchange3Google/PrebuiltExchange3Google.apk"
invalid_exchange_path="$work_dir/gapps/$invalid_exchange_relative"
invalid_exchange_sha256="3f65c5fb9da1e341590373497a520c18b286eb44946d0b1b6a8e588e6985acdb"
if [[ ! -f "$invalid_exchange_path" ]]; then
  failure_reasons+=("invalid_exchange_apk_missing")
  false
fi
observed_invalid_exchange_sha256="$(
  sha256sum "$invalid_exchange_path" | awk '{print $1}'
)"
if [[ "$observed_invalid_exchange_sha256" != "$invalid_exchange_sha256" ]]; then
  failure_reasons+=("invalid_exchange_apk_digest_changed")
  false
fi
sha256sum "$invalid_exchange_path" \
  > "$output_dir/removed_invalid_exchange.sha256"
rm -f -- "$invalid_exchange_path"
invalid_exchange_filter_status="pass"
mkdir -p "$payload_root/system/addon.d"
{
  cat "$payload_root/system/addon.d/addond_head"
  (
    cd "$payload_root/system"
    find . ! -path './addon.d/*' -type f -printf '%P\n' | LC_ALL=C sort
  )
  cat "$payload_root/system/addon.d/addond_tail"
} > "$payload_root/system/addon.d/30-gapps.sh"
rm -f -- \
  "$payload_root/system/addon.d/addond_head" \
  "$payload_root/system/addon.d/addond_tail"

find "$payload_root/system" -type d -exec chmod 0755 {} +
while IFS= read -r -d '' payload_file; do
  payload_base="$(basename "$payload_file")"
  if [[ "$payload_base" == *.sh || "$payload_base" != *.* ]]; then
    chmod 0755 "$payload_file"
  else
    chmod 0644 "$payload_file"
  fi
done < <(find "$payload_root/system" -type f -print0)

current_step="preexisting_payload_collision_check"
: > "$output_dir/preexisting_payload_paths.txt"
: > "$output_dir/unsafe_payload_parent_symlinks.txt"
while IFS= read -r -d '' payload_file; do
  payload_relative="${payload_file#"$payload_root/system/"}"
  case "$payload_relative" in
    product/*)
      target_payload_path="$target_root/PRODUCT/${payload_relative#product/}"
      ;;
    system_ext/*)
      target_payload_path="$target_root/SYSTEM_EXT/${payload_relative#system_ext/}"
      ;;
    *)
      target_payload_path="$target_root/SYSTEM/$payload_relative"
      ;;
  esac
  target_payload_parent="$(dirname "$target_payload_path")"
  while [[ "$target_payload_parent" != "$target_root" &&
           "$target_payload_parent" != "/" ]]; do
    if [[ -L "$target_payload_parent" ]]; then
      printf '%s\n' "$target_payload_parent" \
        >> "$output_dir/unsafe_payload_parent_symlinks.txt"
    fi
    target_payload_parent="$(dirname "$target_payload_parent")"
  done
  if [[ -e "$target_payload_path" || -L "$target_payload_path" ]]; then
    printf '%s\n' "$target_payload_path" \
      >> "$output_dir/preexisting_payload_paths.txt"
  fi
done < <(find "$payload_root/system" -type f -print0)
if [[ -s "$output_dir/preexisting_payload_paths.txt" ]]; then
  failure_reasons+=("target_files_already_contains_gapps_payload_paths")
  false
fi
if [[ -s "$output_dir/unsafe_payload_parent_symlinks.txt" ]]; then
  LC_ALL=C sort -u -o "$output_dir/unsafe_payload_parent_symlinks.txt" \
    "$output_dir/unsafe_payload_parent_symlinks.txt"
  failure_reasons+=("target_files_payload_parent_symlink")
  false
fi

current_step="payload_manifest"
: > "$output_dir/official_payload_manifest.tsv"
while IFS= read -r -d '' payload_file; do
  payload_relative="${payload_file#"$payload_root/system/"}"
  payload_sha256="$(sha256sum "$payload_file" | awk '{print $1}')"
  case "$payload_relative" in
    product/*)
      partition="product"
      image_relative="${payload_relative#product/}"
      ;;
    system_ext/*)
      partition="system_ext"
      image_relative="${payload_relative#system_ext/}"
      ;;
    *)
      partition="system"
      image_relative="system/$payload_relative"
      ;;
  esac
  printf '%s\t%s\t%s\t%s\n' \
    "$payload_sha256" "$partition" "$image_relative" "$payload_relative" \
    >> "$output_dir/official_payload_manifest.tsv"
done < <(find "$payload_root/system" -type f -print0 | LC_ALL=C sort -z)

current_step="payload_overlay"
cp -a "$payload_root/system/product/." "$target_root/PRODUCT/"
cp -a "$payload_root/system/system_ext/." "$target_root/SYSTEM_EXT/"
while IFS= read -r -d '' payload_entry; do
  cp -a "$payload_entry" "$target_root/SYSTEM/"
done < <(
  find "$payload_root/system" -mindepth 1 -maxdepth 1 \
    ! -name product ! -name system_ext -print0
)
if [[ -d "$target_root/SYSTEM_EXT/priv-app/SetupWizard" ]]; then
  if [[ -d "$target_root/SYSTEM_EXT/priv-app/Provision" ]]; then
    find "$target_root/SYSTEM_EXT/priv-app/Provision" -type f \
      -exec sha256sum {} + \
      > "$output_dir/removed_lineage_provision.sha256"
  fi
  rm -rf -- "$target_root/SYSTEM_EXT/priv-app/Provision"
fi
payload_overlay_status="pass"

current_step="vendor_presigned_apex_metadata"
widevine_apex_name="com.google.android.widevine.nonupdatable.apex"
widevine_apex_path="$target_root/VENDOR/apex/$widevine_apex_name"
widevine_apex_metadata="$target_root/META/apexkeys.txt"
widevine_apex_row="name=\"$widevine_apex_name\" public_key=\"PRESIGNED\" private_key=\"PRESIGNED\" container_certificate=\"PRESIGNED\" container_private_key=\"PRESIGNED\" partition=\"vendor\""
if [[ -f "$widevine_apex_path" ]]; then
  if rg -q "^name=\"$widevine_apex_name\" " "$widevine_apex_metadata"; then
    if ! rg -Fxq "$widevine_apex_row" "$widevine_apex_metadata"; then
      failure_reasons+=("widevine_apex_metadata_not_presigned_vendor")
      false
    fi
  else
    printf '%s\n' "$widevine_apex_row" >> "$widevine_apex_metadata"
  fi
  vendor_presigned_apex_metadata_status="pass"
else
  failure_reasons+=("widevine_vendor_apex_missing")
  false
fi

generate_filesystem_config() {
  local source_dir="$1"
  local mount_prefix="$2"
  local output_file="$3"
  local regenerated="${output_file}.regenerated"
  (
    cd "$source_dir"
    {
      find . -type d | sed 's,$,/,'
      find . ! -type d
    } |
      cut -c 3- |
      LC_ALL=C sort |
      sed "s,^,$mount_prefix," |
      "$host_bin/fs_config" \
        -C \
        -D "$target_root/SYSTEM" \
        -R "$mount_prefix"
  ) > "$regenerated"
  mv "$regenerated" "$output_file"
}

current_step="filesystem_config_regeneration"
generate_filesystem_config \
  "$target_root/SYSTEM" \
  "system/" \
  "$target_root/META/filesystem_config.txt"
generate_filesystem_config \
  "$target_root/PRODUCT" \
  "product/" \
  "$target_root/META/product_filesystem_config.txt"
generate_filesystem_config \
  "$target_root/SYSTEM_EXT" \
  "system_ext/" \
  "$target_root/META/system_ext_filesystem_config.txt"

for config_file in \
  "$target_root/META/filesystem_config.txt" \
  "$target_root/META/product_filesystem_config.txt" \
  "$target_root/META/system_ext_filesystem_config.txt"; do
  if rg -n '(^|[[:space:]])(0777|777)([[:space:]]|$)' "$config_file"; then
    failure_reasons+=("world_writable_filesystem_config")
    false
  fi
done
filesystem_config_status="pass"
cp "$target_root/META/filesystem_config.txt" \
  "$output_dir/system_filesystem_config.txt"
cp "$target_root/META/product_filesystem_config.txt" \
  "$output_dir/product_filesystem_config.txt"
cp "$target_root/META/system_ext_filesystem_config.txt" \
  "$output_dir/system_ext_filesystem_config.txt"

current_step="avb_key_preflight"
declare -A avb_keys=()
for avb_field in \
  avb_boot_key_path \
  avb_recovery_key_path \
  avb_vbmeta_system_key_path \
  avb_vbmeta_key_path; do
  avb_key="$(
    awk -F= -v key="$avb_field" \
      '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$misc_info"
  )"
  if [[ -z "$avb_key" ]]; then
    failure_reasons+=("missing_${avb_field}")
    continue
  fi
  if [[ "$avb_key" = /* ]]; then
    resolved_avb_key="$avb_key"
  else
    resolved_avb_key="$repo_root/$avb_key"
  fi
  if [[ ! -f "$resolved_avb_key" ]]; then
    failure_reasons+=("unresolved_${avb_field}")
    continue
  fi
  avb_keys["$avb_field"]="$resolved_avb_key"
  printf '%s=%s\n' "$avb_field" "$avb_key" \
    >> "$output_dir/avb_key_ownership_boundary.env"
done
printf 'private_key_material_copied_to_output=no\n' \
  >> "$output_dir/avb_key_ownership_boundary.env"
if (( ${#failure_reasons[@]} > 0 )); then
  false
fi

declare -A avb_public_keys=()
for avb_field in "${!avb_keys[@]}"; do
  avb_public_key="$work_dir/${avb_field}.avbpubkey"
  "$host_bin/avbtool" extract_public_key \
    --key "${avb_keys[$avb_field]}" \
    --output "$avb_public_key"
  avb_public_keys["$avb_field"]="$avb_public_key"
  printf '%s_public_key_sha256=%s\n' \
    "$avb_field" \
    "$(sha256sum "$avb_public_key" | awk '{print $1}')" \
    >> "$output_dir/avb_key_ownership_boundary.env"
done

current_step="affected_image_retirement"
affected_images=(
  system.img
  product.img
  system_ext.img
  vbmeta_system.img
  vbmeta.img
)
affected_maps=(
  system.map
  product.map
  system_ext.map
)
rm -f -- \
  "${affected_images[@]/#/$target_root/IMAGES/}" \
  "${affected_maps[@]/#/$target_root/IMAGES/}"

current_step="aosp_image_rebuild"
(
  cd "$repo_root"
  PATH="$host_bin:$PATH" \
    "$host_bin/add_img_to_target_files" \
      --add_missing \
      --is_signing \
      --logfile "$output_dir/add_img_to_target_files.verbose.log" \
      "$target_root"
) > "$output_dir/add_img_to_target_files.log" 2>&1

current_step="kirby_phase3_avb_rebuild"
phase3_dir="$work_dir/phase3_avb"
"$script_dir/generate_tb321fu_phase3_avb.sh" \
  --product-out "$target_root/IMAGES" \
  --stock-work-dir "$stock_work_dir" \
  --output-dir "$phase3_dir" \
  --logical-source current \
  --top-level-flags 0 \
  --signing-profile production \
  --top-level-key "${avb_keys[avb_vbmeta_key_path]}" \
  --top-level-algorithm "$top_level_algorithm" \
  --vbmeta-system-key "${avb_keys[avb_vbmeta_system_key_path]}" \
  --vbmeta-system-algorithm "$vbmeta_system_algorithm" \
  --boot-key "${avb_keys[avb_boot_key_path]}" \
  --recovery-key "${avb_keys[avb_recovery_key_path]}" \
  > "$output_dir/phase3_avb_rebuild.log" 2>&1
cp --reflink=auto "$phase3_dir/vbmeta.img" "$target_root/IMAGES/vbmeta.img"
cp --reflink=auto \
  "$phase3_dir/vbmeta_system.img" "$target_root/IMAGES/vbmeta_system.img"
cp --reflink=auto "$stock_work_dir/pvmfw.img" "$target_root/IMAGES/pvmfw.img"
image_rebuild_status="pass"

current_step="output_image_presence"
for image_name in "${affected_images[@]}"; do
  if [[ ! -f "$target_root/IMAGES/$image_name" ]]; then
    failure_reasons+=("rebuilt_${image_name}_missing")
  fi
done
if (( ${#failure_reasons[@]} > 0 )); then
  false
fi

(
  cd "$target_root/IMAGES"
  sha256sum *.img | LC_ALL=C sort
) > "$output_dir/provisioned_all_images.sha256"

current_step="unaffected_image_check"
: > "$output_dir/unaffected_image_check.txt"
while read -r input_sha image_name; do
  case "$image_name" in
    system.img|product.img|system_ext.img|vbmeta_system.img|vbmeta.img)
      continue
      ;;
  esac
  output_sha="$(
    sha256sum "$target_root/IMAGES/$image_name" | awk '{print $1}'
  )"
  if [[ "$input_sha" != "$output_sha" ]]; then
    failure_reasons+=("unaffected_${image_name}_changed")
    printf '%s input=%s output=%s status=fail\n' \
      "$image_name" "$input_sha" "$output_sha" \
      >> "$output_dir/unaffected_image_check.txt"
  else
    printf '%s sha256=%s status=pass\n' \
      "$image_name" "$input_sha" \
      >> "$output_dir/unaffected_image_check.txt"
  fi
done < "$output_dir/input_images.sha256"
if (( ${#failure_reasons[@]} > 0 )); then
  false
fi
unchanged_image_status="pass"

current_step="affected_image_change_check"
for image_name in system.img product.img system_ext.img vbmeta_system.img; do
  input_sha="$(
    awk -v image="$image_name" '$2 == image {print $1; exit}' \
      "$output_dir/input_images.sha256"
  )"
  output_sha="$(
    sha256sum "$target_root/IMAGES/$image_name" | awk '{print $1}'
  )"
  if [[ -z "$input_sha" || "$input_sha" == "$output_sha" ]]; then
    failure_reasons+=("expected_${image_name}_change_missing")
  fi
done
if (( ${#failure_reasons[@]} > 0 )); then
  false
fi

current_step="avb_graph_verification"
"$host_bin/avbtool" verify_image \
  --image "$target_root/IMAGES/boot.img" \
  --key "${avb_keys[avb_boot_key_path]}" \
  > "$output_dir/verify_boot_avb.txt" 2>&1
"$host_bin/avbtool" verify_image \
  --image "$target_root/IMAGES/recovery.img" \
  --key "${avb_keys[avb_recovery_key_path]}" \
  > "$output_dir/verify_recovery_avb.txt" 2>&1
"$host_bin/avbtool" verify_image \
  --image "$target_root/IMAGES/vbmeta_system.img" \
  --key "${avb_keys[avb_vbmeta_system_key_path]}" \
  > "$output_dir/verify_vbmeta_system_graph.txt" 2>&1
"$host_bin/avbtool" verify_image \
  --image "$target_root/IMAGES/vbmeta.img" \
  --key "${avb_keys[avb_vbmeta_key_path]}" \
  --expected_chain_partition \
    "boot:3:${avb_public_keys[avb_boot_key_path]}" \
  --expected_chain_partition \
    "recovery:1:${avb_public_keys[avb_recovery_key_path]}" \
  --expected_chain_partition \
    "vbmeta_system:2:${avb_public_keys[avb_vbmeta_system_key_path]}" \
  > "$output_dir/verify_top_level_vbmeta_graph.txt" 2>&1
"$host_bin/avbtool" info_image \
  --image "$target_root/IMAGES/vbmeta.img" \
  > "$output_dir/vbmeta_info.txt"
"$host_bin/avbtool" info_image \
  --image "$target_root/IMAGES/vbmeta_system.img" \
  > "$output_dir/vbmeta_system_info.txt"
if ! rg -q '^Flags:[[:space:]]+0$' "$output_dir/vbmeta_info.txt"; then
  failure_reasons+=("rebuilt_top_level_vbmeta_flags_not_zero")
  false
fi
for partition in pvmfw product system system_dlkm system_ext; do
  if ! rg -q "^[[:space:]]+Partition Name:[[:space:]]+$partition$" \
      "$output_dir/vbmeta_system_info.txt"; then
    failure_reasons+=("vbmeta_system_${partition}_descriptor_missing")
    false
  fi
done
if rg -q '^[[:space:]]+Partition Name:[[:space:]]+(pvmfw|system_dlkm)$' \
    "$output_dir/vbmeta_info.txt"; then
  failure_reasons+=("top_level_vbmeta_system_partition_descriptor_duplicate")
  false
fi
avb_graph_status="pass"

current_step="filesystem_and_payload_byte_verification"
: > "$output_dir/final_payload_byte_verification.tsv"
: > "$output_dir/final_payload_xattrs.txt"
filesystem_pass_count=0
for partition in system product system_ext; do
  sparse_image="$target_root/IMAGES/${partition}.img"
  raw_image="$work_dir/${partition}.raw.img"
  dump_file="$work_dir/payload.dump"
  "$host_bin/simg2img" "$sparse_image" "$raw_image"
  if e2fsck -fn "$raw_image" \
      > "$output_dir/e2fsck_${partition}.txt" 2>&1; then
    filesystem_pass_count=$((filesystem_pass_count + 1))
  else
    failure_reasons+=("${partition}_filesystem_check_failed")
    false
  fi

  while IFS=$'\t' read -r expected_sha manifest_partition image_relative package_relative; do
    if [[ "$manifest_partition" != "$partition" ]]; then
      continue
    fi
    rm -f -- "$dump_file"
    debugfs -R "dump /$image_relative $dump_file" "$raw_image" \
      >> "$output_dir/debugfs_${partition}.log" 2>&1
    if [[ ! -f "$dump_file" ]]; then
      failure_reasons+=("payload_file_missing_${partition}_${image_relative//\//_}")
      false
    fi
    actual_sha="$(sha256sum "$dump_file" | awk '{print $1}')"
    if [[ "$actual_sha" != "$expected_sha" ]]; then
      failure_reasons+=("payload_hash_mismatch_${partition}_${image_relative//\//_}")
      false
    fi
    xattr_output="$(
      debugfs -R "ea_list /$image_relative" "$raw_image" 2>&1
    )"
    printf '%s\t/%s\t%s\n' \
      "$partition" "$image_relative" "$xattr_output" \
      >> "$output_dir/final_payload_xattrs.txt"
    if [[ "$xattr_output" != *"security.selinux"* ]]; then
      failure_reasons+=("payload_selinux_xattr_missing_${partition}_${image_relative//\//_}")
      false
    fi
    printf '%s\t%s\t%s\t%s\tpass\n' \
      "$actual_sha" "$partition" "$image_relative" "$package_relative" \
      >> "$output_dir/final_payload_byte_verification.tsv"
    verified_payload_file_count=$((verified_payload_file_count + 1))
  done < "$output_dir/official_payload_manifest.tsv"

  if [[ "$partition" == "product" ]]; then
    debugfs -R 'stat /priv-app/VelvetTitan/VelvetTitan.apk' "$raw_image" \
      > "$output_dir/velvet_titan_absence_check.txt" 2>&1 || true
    if ! rg -q 'File not found' \
        "$output_dir/velvet_titan_absence_check.txt"; then
      failure_reasons+=("velvet_titan_unexpectedly_present")
      false
    fi
  fi
  if [[ "$partition" == "system_ext" ]]; then
    debugfs -R 'stat /priv-app/Provision/Provision.apk' "$raw_image" \
      > "$output_dir/lineage_provision_absence_check.txt" 2>&1 || true
    if ! rg -q 'File not found' \
        "$output_dir/lineage_provision_absence_check.txt"; then
      failure_reasons+=("lineage_provision_unexpectedly_present")
      false
    fi
  fi
  rm -f -- "$dump_file" "$raw_image"
done
if (( filesystem_pass_count != 3 )); then
  failure_reasons+=("filesystem_pass_count_${filesystem_pass_count}_expected_3")
  false
fi
filesystem_check_status="pass"

expected_payload_file_count="$(wc -l < "$output_dir/official_payload_manifest.tsv")"
if (( verified_payload_file_count != expected_payload_file_count )); then
  failure_reasons+=(
    "payload_file_count_${verified_payload_file_count}_expected_${expected_payload_file_count}"
  )
  false
fi
payload_byte_verification_status="pass"

current_step="output_bundle"
mkdir -p "$output_dir/images"
for image_name in "${affected_images[@]}"; do
  cp --reflink=auto "$target_root/IMAGES/$image_name" \
    "$output_dir/images/$image_name"
  affected_image_count=$((affected_image_count + 1))
done
(
  cd "$output_dir/images"
  sha256sum *.img | LC_ALL=C sort
) > "$output_dir/images.sha256"

cat > "$output_dir/flash_boundary.md" <<EOF
# Official GApps coherent image flash boundary

This host artifact was derived from:

- target-files: \`$target_files\`
- unchanged official package: \`$gapps_zip\`
- package SHA-256: \`$expected_gapps_sha256\`

The output contains only the five regenerated affected images:
\`system.img\`, \`product.img\`, \`system_ext.img\`, \`vbmeta_system.img\`,
and top-level \`vbmeta.img\`.

Before any flash, combine these only with the unchanged \`odm.img\`,
\`vendor.img\`, and physical boot images from the exact same target-files
archive. Re-run the repository boot-chain checker on that complete bundle.
Flash the three logical images only in slot-A fastbootd and the two vbmeta
images only in bootloader fastboot. Preserve userdata, metadata, all slot-B
partitions, and the live slot-B Recovery. Do not run the MindTheGapps updater
in shipping Recovery for this artifact.

Runtime closure still requires package-path read-back, boot completion,
non-root Android, Google package enumeration, both SetupWizard flows,
Google-account login, Play install/update, and a normal reboot.
EOF

current_step="complete"
write_summary "pass" "official_gapps_target_files_provision_host_pass"
cat "$output_dir/summary.env"
