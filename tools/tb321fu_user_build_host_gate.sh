#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_user_build_host_gate.sh --output-dir DIR [options]

Options:
  --profile PROFILE    production or development (default: production).
  --product-out DIR   Product output (default: out/target/product/kirby).
  --phase3-product-images-dir DIR
                      Image directory used to generate Phase3 AVB. Defaults to
                      product-out. For post-signed target-files, point this at
                      an extracted coherent IMAGES staging directory.
  --phase3-dir DIR    Matching generated Phase3 AVB directory (required).
  --stock-work-dir DIR
                      Extracted Stock AVB inputs (default: /tmp/tb321fu_stock_full_rom).
  --target-files-zip FILE
                      Matching final signed target-files zip whose IMAGES
                      entries generated the OTA payload (required).
  --ota-zip FILE      Generated A/B OTA zip (required).
  --ota-certificate FILE
                      Public certificate expected to sign the whole OTA and
                      A/B payload (required).
  --expected-ota-cert-sha256 HEX
                      Release-owner attested OTA certificate SHA-256.
                      Required in production.
  --expected-apex-payload-key-manifest FILE
                      Expected `sha256  apex-basename` manifest for embedded
                      APEX payload public keys. Required in production.
  --expected-container-certificate-manifest FILE
                      Expected `sha256  target-files-entry` manifest for every
                      APK/APEX signer certificate. Required in production.
  --expected-vendor-spl DATE
                      Expected vendor SPL. Defaults to BoardConfig.mk.
  --expected-avb-key-sha1 HEX
                      Optional attested top-level AVB public-key SHA-1.
  --expected-avb-system-key-sha1 HEX
                      Optional attested vbmeta_system public-key SHA-1.
  --expected-platform-cert-sha256 HEX
                      Optional expected framework platform certificate SHA-256.
  --expected-build-type TYPE
                      Expected ro.build.type: user or userdebug (default:
                      user). A hardened userdebug build must still satisfy the
                      secure-ADB and non-debuggable property checks below.
  --output-dir DIR    Host evidence directory (required).
  -h, --help          Show this help.

Read-only user-profile host gate. It never invokes adb or fastboot and
does not build, flash, reboot, sideload, or modify the source/product output.
It checks a completed Kirby user image set, secure-ADB build properties,
absence of the retired deferred-mount/forced-ADB boot path, matching Phase3
AVB, and matching OTA identity.
EOF
}

product_out="out/target/product/kirby"
phase3_product_images_dir=""
profile="production"
phase3_dir=""
stock_work_dir="/tmp/tb321fu_stock_full_rom"
target_files_zip=""
ota_zip=""
ota_certificate=""
expected_ota_cert_sha256=""
expected_apex_payload_key_manifest=""
expected_container_certificate_manifest=""
expected_vendor_spl=""
expected_avb_key_sha1=""
expected_avb_system_key_sha1=""
expected_platform_cert_sha256=""
expected_build_type="user"
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile) profile="${2:?missing --profile value}"; shift 2 ;;
    --product-out) product_out="${2:?missing --product-out value}"; shift 2 ;;
    --phase3-product-images-dir)
      phase3_product_images_dir="${2:?missing --phase3-product-images-dir value}"
      shift 2
      ;;
    --phase3-dir) phase3_dir="${2:?missing --phase3-dir value}"; shift 2 ;;
    --stock-work-dir) stock_work_dir="${2:?missing --stock-work-dir value}"; shift 2 ;;
    --target-files-zip) target_files_zip="${2:?missing --target-files-zip value}"; shift 2 ;;
    --ota-zip) ota_zip="${2:?missing --ota-zip value}"; shift 2 ;;
    --ota-certificate) ota_certificate="${2:?missing --ota-certificate value}"; shift 2 ;;
    --expected-ota-cert-sha256)
      expected_ota_cert_sha256="${2:?missing --expected-ota-cert-sha256 value}"
      shift 2
      ;;
    --expected-apex-payload-key-manifest)
      expected_apex_payload_key_manifest="${2:?missing --expected-apex-payload-key-manifest value}"
      shift 2
      ;;
    --expected-container-certificate-manifest)
      expected_container_certificate_manifest="${2:?missing --expected-container-certificate-manifest value}"
      shift 2
      ;;
    --expected-vendor-spl) expected_vendor_spl="${2:?missing --expected-vendor-spl value}"; shift 2 ;;
    --expected-avb-key-sha1) expected_avb_key_sha1="${2:?missing --expected-avb-key-sha1 value}"; shift 2 ;;
    --expected-avb-system-key-sha1) expected_avb_system_key_sha1="${2:?missing --expected-avb-system-key-sha1 value}"; shift 2 ;;
    --expected-platform-cert-sha256) expected_platform_cert_sha256="${2:?missing --expected-platform-cert-sha256 value}"; shift 2 ;;
    --expected-build-type) expected_build_type="${2:?missing --expected-build-type value}"; shift 2 ;;
    --output-dir) output_dir="${2:?missing --output-dir value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ "$profile" != "production" && "$profile" != "development" ]]; then
  echo "--profile must be production or development" >&2
  exit 2
fi
if [[ "$expected_build_type" != "user" &&
      "$expected_build_type" != "userdebug" ]]; then
  echo "--expected-build-type must be user or userdebug" >&2
  exit 2
fi
if [[ -z "$output_dir" || -z "$phase3_dir" || -z "$target_files_zip" ||
      -z "$ota_zip" || -z "$ota_certificate" ]]; then
  echo "--output-dir, --phase3-dir, --target-files-zip, --ota-zip, and --ota-certificate are required" >&2
  exit 2
fi
if [[ -n "$expected_vendor_spl" && ! "$expected_vendor_spl" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
  echo "--expected-vendor-spl must be YYYY-MM-DD" >&2
  exit 2
fi
if [[ -n "$expected_avb_key_sha1" && ! "$expected_avb_key_sha1" =~ ^[0-9a-fA-F]{40}$ ]]; then
  echo "--expected-avb-key-sha1 must be 40 hexadecimal characters" >&2
  exit 2
fi
if [[ -n "$expected_avb_system_key_sha1" &&
      ! "$expected_avb_system_key_sha1" =~ ^[0-9a-fA-F]{40}$ ]]; then
  echo "--expected-avb-system-key-sha1 must be 40 hexadecimal characters" >&2
  exit 2
fi
if [[ -n "$expected_platform_cert_sha256" &&
      ! "$expected_platform_cert_sha256" =~ ^[0-9a-fA-F]{64}$ ]]; then
  echo "--expected-platform-cert-sha256 must be 64 hexadecimal characters" >&2
  exit 2
fi
if [[ -n "$expected_ota_cert_sha256" &&
      ! "$expected_ota_cert_sha256" =~ ^[0-9a-fA-F]{64}$ ]]; then
  echo "--expected-ota-cert-sha256 must be 64 hexadecimal characters" >&2
  exit 2
fi
expected_avb_key_sha1="${expected_avb_key_sha1,,}"
expected_avb_system_key_sha1="${expected_avb_system_key_sha1,,}"
expected_platform_cert_sha256="${expected_platform_cert_sha256,,}"
expected_ota_cert_sha256="${expected_ota_cert_sha256,,}"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
aosp_apex_payload_key_denylist="$repo_root/device/lenovo/kirby/configs/release/kirby-aosp-apex-payload-key-denylist.sha256"
aosp_container_certificate_denylist="$repo_root/device/lenovo/kirby/configs/release/kirby-aosp-container-certificate-denylist.sha256"
trusted_presigned_container_certificates="$repo_root/device/lenovo/kirby/configs/release/kirby-trusted-presigned-container-certificates.sha256"
stock_libvmmem="$repo_root/vendor/lenovo/kirby/proprietary/vendor/lib64/libvmmem.so"
if [[ "$product_out" != /* ]]; then
  product_out="$repo_root/$product_out"
fi
if [[ -z "$phase3_product_images_dir" ]]; then
  phase3_product_images_dir="$product_out"
elif [[ "$phase3_product_images_dir" != /* ]]; then
  phase3_product_images_dir="$repo_root/$phase3_product_images_dir"
fi
if [[ -n "$phase3_dir" && "$phase3_dir" != /* ]]; then
  phase3_dir="$repo_root/$phase3_dir"
fi
if [[ "$stock_work_dir" != /* ]]; then
  stock_work_dir="$repo_root/$stock_work_dir"
fi
if [[ "$target_files_zip" != /* ]]; then
  target_files_zip="$repo_root/$target_files_zip"
fi
if [[ -n "$ota_zip" && "$ota_zip" != /* ]]; then
  ota_zip="$repo_root/$ota_zip"
fi
if [[ "$ota_certificate" != /* ]]; then
  ota_certificate="$repo_root/$ota_certificate"
fi
if [[ -n "$expected_apex_payload_key_manifest" &&
      "$expected_apex_payload_key_manifest" != /* ]]; then
  expected_apex_payload_key_manifest="$repo_root/$expected_apex_payload_key_manifest"
fi
if [[ -n "$expected_container_certificate_manifest" &&
      "$expected_container_certificate_manifest" != /* ]]; then
  expected_container_certificate_manifest="$repo_root/$expected_container_certificate_manifest"
fi

product_out="$(realpath -m "$product_out")"
phase3_product_images_dir="$(realpath -m "$phase3_product_images_dir")"
phase3_dir="$(realpath -m "$phase3_dir")"
stock_work_dir="$(realpath -m "$stock_work_dir")"
target_files_zip="$(realpath -m "$target_files_zip")"
ota_zip="$(realpath -m "$ota_zip")"
ota_certificate="$(realpath -m "$ota_certificate")"
if [[ -n "$expected_apex_payload_key_manifest" ]]; then
  expected_apex_payload_key_manifest="$(
    realpath -m "$expected_apex_payload_key_manifest"
  )"
fi
if [[ -n "$expected_container_certificate_manifest" ]]; then
  expected_container_certificate_manifest="$(
    realpath -m "$expected_container_certificate_manifest"
  )"
fi
output_dir="$(realpath -m "$output_dir")"
case "$output_dir/" in
  "$repo_root/"*|"$product_out/"*|"$phase3_product_images_dir/"*|\
  "$phase3_dir/"*|"$stock_work_dir/"*)
    echo "--output-dir must be outside the source tree and product output" >&2
    exit 2
    ;;
esac
if [[ -d "$output_dir" ]] &&
   [[ -n "$(find "$output_dir" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
  echo "--output-dir must be new or empty: $output_dir" >&2
  exit 2
fi
mkdir -p "$output_dir"
failures=()
warnings=()
checks_passed=0
checks_run=0

record_check() {
  local name="$1"
  local result="$2"
  local detail="$3"
  checks_run=$((checks_run + 1))
  if [[ "$result" == "pass" ]]; then
    checks_passed=$((checks_passed + 1))
  fi
  printf '%s|%s|%s\n' "$name" "$result" "$detail" >> "$output_dir/checks.psv"
}

fail_check() {
  local name="$1"
  local detail="$2"
  failures+=("${name}_${detail}")
  record_check "$name" "fail" "$detail"
}

warn_check() {
  local name="$1"
  local detail="$2"
  warnings+=("${name}_${detail}")
  record_check "$name" "warning" "$detail"
}

require_file() {
  local name="$1"
  local file="$2"
  if [[ -f "$file" ]]; then
    record_check "$name" "pass" "$file"
  else
    fail_check "$name" "missing"
  fi
}

certificate_sha256() {
  local certificate="$1"
  local fingerprint=""
  fingerprint="$(
    openssl x509 -in "$certificate" -noout -fingerprint -sha256 2>/dev/null |
      awk -F= '{gsub(/:/, "", $2); print tolower($2); exit}' || true
  )"
  if [[ ! "$fingerprint" =~ ^[0-9a-f]{64}$ ]]; then
    fingerprint="$(
      openssl x509 -inform DER -in "$certificate" \
        -noout -fingerprint -sha256 2>/dev/null |
        awk -F= '{gsub(/:/, "", $2); print tolower($2); exit}' || true
    )"
  fi
  printf '%s\n' "$fingerprint"
}

printf 'check|result|detail\n' > "$output_dir/checks.psv"

installed_libvmmem="$product_out/vendor/lib64/libvmmem.so"
if [[ ! -f "$stock_libvmmem" ]]; then
  fail_check "stock_libvmmem_source" "missing"
elif [[ ! -f "$installed_libvmmem" ]]; then
  fail_check "installed_stock_libvmmem" "missing"
elif cmp -s "$stock_libvmmem" "$installed_libvmmem"; then
  record_check "installed_stock_libvmmem" "pass" \
    "$(sha256sum "$installed_libvmmem" | awk '{print $1}')"
else
  fail_check "installed_stock_libvmmem" \
    "expected_$(sha256sum "$stock_libvmmem" | awk '{print $1}')_got_$(sha256sum "$installed_libvmmem" | awk '{print $1}')"
fi

aosp_apex_payload_key_denylist_status="missing"
aosp_apex_payload_key_denylist_count=0
aosp_container_certificate_denylist_status="missing"
aosp_container_certificate_denylist_count=0
aosp_container_certificate_source_mismatch_count=0
trusted_presigned_container_certificate_status="missing"
trusted_presigned_container_certificate_count=0
target_files_known_public_apex_payload_key_count="missing"
target_files_signable_apex_payload_key_count="missing"
target_files_signable_apex_unique_key_count="missing"
target_files_apex_inventory_status="missing"
: > "$output_dir/aosp_apex_payload_key_denylist.normalized"
: > "$output_dir/aosp_apex_payload_key_denylist_errors.txt"
if [[ ! -f "$aosp_apex_payload_key_denylist" ]]; then
  fail_check "aosp_apex_payload_key_denylist" "missing"
elif ! awk '
    NF != 2 ||
    length($1) != 64 ||
    $1 ~ /[^0-9a-fA-F]/ ||
    $2 !~ /^[A-Za-z0-9._-]+\.apex$/ {
      exit 1
    }
  ' "$aosp_apex_payload_key_denylist"; then
  fail_check "aosp_apex_payload_key_denylist" "invalid"
elif ! awk '
    {
      hash = tolower($1)
      if (++hash_count[hash] > 1 || ++name_count[$2] > 1) {
        exit 1
      }
    }
  ' "$aosp_apex_payload_key_denylist"; then
  fail_check "aosp_apex_payload_key_denylist" "duplicate_hash_or_name"
else
  awk '{print tolower($1) "  " $2}' \
    "$aosp_apex_payload_key_denylist" |
    LC_ALL=C sort -k2,2 \
      > "$output_dir/aosp_apex_payload_key_denylist.normalized"
  aosp_apex_payload_key_denylist_count="$(
    awk 'END {print NR + 0}' \
      "$output_dir/aosp_apex_payload_key_denylist.normalized"
  )"
  if (( aosp_apex_payload_key_denylist_count == 0 )); then
    fail_check "aosp_apex_payload_key_denylist" "empty"
  else
    aosp_apex_payload_key_denylist_status="pass"
    record_check "aosp_apex_payload_key_denylist" "pass" \
      "entries_${aosp_apex_payload_key_denylist_count}"
  fi
fi

: > "$output_dir/aosp_container_certificate_denylist.normalized"
: > "$output_dir/aosp_container_certificate_denylist_errors.psv"
if [[ ! -f "$aosp_container_certificate_denylist" ]]; then
  fail_check "aosp_container_certificate_denylist" "missing"
elif ! awk '
    NF != 2 ||
    length($1) != 64 ||
    $1 ~ /[^0-9a-fA-F]/ ||
    $2 !~ /^[A-Za-z0-9._+/-]+\.x509\.pem$/ ||
    $2 ~ /^\// ||
    $2 ~ /(^|\/)\.\.(\/|$)/ {
      exit 1
    }
  ' "$aosp_container_certificate_denylist"; then
  fail_check "aosp_container_certificate_denylist" "invalid"
elif ! awk '
    {
      hash = tolower($1)
      if (++hash_count[hash] > 1 || ++path_count[$2] > 1) {
        exit 1
      }
    }
  ' "$aosp_container_certificate_denylist"; then
  fail_check "aosp_container_certificate_denylist" \
    "duplicate_hash_or_path"
else
  awk '{print tolower($1) "  " $2}' \
    "$aosp_container_certificate_denylist" |
    LC_ALL=C sort -k2,2 \
      > "$output_dir/aosp_container_certificate_denylist.normalized"
  aosp_container_certificate_denylist_count="$(
    awk 'END {print NR + 0}' \
      "$output_dir/aosp_container_certificate_denylist.normalized"
  )"
  while read -r expected_certificate_sha256 certificate_path; do
    [[ -n "$expected_certificate_sha256" &&
       -n "$certificate_path" ]] || continue
    source_certificate="$repo_root/$certificate_path"
    if [[ ! -f "$source_certificate" ]]; then
      printf '%s|missing|%s\n' \
        "$certificate_path" "$expected_certificate_sha256" \
        >> "$output_dir/aosp_container_certificate_denylist_errors.psv"
      continue
    fi
    actual_certificate_sha256="$(certificate_sha256 "$source_certificate")"
    if [[ "$actual_certificate_sha256" != "$expected_certificate_sha256" ]]; then
      printf '%s|digest_mismatch|expected_%s_got_%s\n' \
        "$certificate_path" \
        "$expected_certificate_sha256" \
        "${actual_certificate_sha256:-invalid}" \
        >> "$output_dir/aosp_container_certificate_denylist_errors.psv"
    fi
  done < "$output_dir/aosp_container_certificate_denylist.normalized"
  aosp_container_certificate_source_mismatch_count="$(
    awk 'END {print NR + 0}' \
      "$output_dir/aosp_container_certificate_denylist_errors.psv"
  )"
  if (( aosp_container_certificate_denylist_count == 0 )); then
    fail_check "aosp_container_certificate_denylist" "empty"
  elif (( aosp_container_certificate_source_mismatch_count > 0 )); then
    fail_check "aosp_container_certificate_denylist" \
      "source_mismatch_${aosp_container_certificate_source_mismatch_count}"
  else
    aosp_container_certificate_denylist_status="pass"
    record_check "aosp_container_certificate_denylist" "pass" \
      "entries_${aosp_container_certificate_denylist_count}_source_exact"
  fi
fi

: > "$output_dir/trusted_presigned_container_certificates.normalized"
if [[ ! -f "$trusted_presigned_container_certificates" ]]; then
  fail_check "trusted_presigned_container_certificates" "missing"
elif ! awk '
    NF != 2 ||
    length($1) != 64 ||
    $1 ~ /[^0-9a-fA-F]/ ||
    $2 !~ /^[A-Za-z0-9._+/-]+\.(apk|apex)$/ ||
    $2 ~ /^\// ||
    $2 ~ /(^|\/)\.\.(\/|$)/ {
      exit 1
    }
  ' "$trusted_presigned_container_certificates"; then
  fail_check "trusted_presigned_container_certificates" "invalid"
elif ! awk '
    {
      hash = tolower($1)
      if (++hash_count[hash] > 1 || ++path_count[$2] > 1) {
        exit 1
      }
    }
  ' "$trusted_presigned_container_certificates"; then
  fail_check "trusted_presigned_container_certificates" \
    "duplicate_hash_or_path"
else
  awk '{print tolower($1) "  " $2}' \
    "$trusted_presigned_container_certificates" |
    LC_ALL=C sort -k1,1 -k2,2 \
      > "$output_dir/trusted_presigned_container_certificates.normalized"
  trusted_presigned_container_certificate_count="$(
    awk 'END {print NR + 0}' \
      "$output_dir/trusted_presigned_container_certificates.normalized"
  )"
  if (( trusted_presigned_container_certificate_count != 2 )); then
    fail_check "trusted_presigned_container_certificates" \
      "expected_2_got_${trusted_presigned_container_certificate_count}"
  else
    trusted_presigned_container_certificate_status="pass"
    record_check "trusted_presigned_container_certificates" "pass" \
      "exact_cts_shim_and_widevine"
  fi
fi

if [[ "$profile" == "production" ]]; then
  if [[ -z "$expected_ota_cert_sha256" ]]; then
    fail_check "ota_certificate_attestation" \
      "expected_ota_cert_sha256_required"
  fi
  if [[ -z "$expected_platform_cert_sha256" ]]; then
    fail_check "production_platform_certificate_attestation" \
      "expected_platform_cert_sha256_required"
  fi
  if [[ -z "$expected_avb_key_sha1" ]]; then
    fail_check "production_avb_top_key_attestation" \
      "expected_avb_key_sha1_required"
  fi
  if [[ -z "$expected_avb_system_key_sha1" ]]; then
    fail_check "production_avb_system_key_attestation" \
      "expected_avb_system_key_sha1_required"
  fi
  if [[ -z "$expected_apex_payload_key_manifest" ]]; then
    fail_check "production_apex_payload_key_attestation" \
      "expected_apex_payload_key_manifest_required"
  elif [[ ! -f "$expected_apex_payload_key_manifest" ]]; then
    fail_check "production_apex_payload_key_attestation" \
      "expected_apex_payload_key_manifest_missing"
  fi
  if [[ -z "$expected_container_certificate_manifest" ]]; then
    fail_check "production_container_certificate_attestation" \
      "expected_container_certificate_manifest_required"
  elif [[ ! -f "$expected_container_certificate_manifest" ]]; then
    fail_check "production_container_certificate_attestation" \
      "expected_container_certificate_manifest_missing"
  fi
fi

if [[ ! -d "$product_out" ]]; then
  fail_check "product_out" "missing"
else
  record_check "product_out" "pass" "$product_out"
fi
if [[ ! -d "$phase3_product_images_dir" ]]; then
  fail_check "phase3_product_images_dir" "missing"
else
  record_check "phase3_product_images_dir" "pass" \
    "$phase3_product_images_dir"
fi

expected_images=(
  boot.img
  recovery.img
  init_boot.img
  vendor_boot.img
  dtbo.img
  system.img
  system_dlkm.img
  system_ext.img
  product.img
  vendor.img
  vendor_dlkm.img
  odm.img
  vbmeta.img
  vbmeta_system.img
)
for image in "${expected_images[@]}"; do
  require_file "image_${image%.img}" "$product_out/$image"
done
for image in "${expected_images[@]}"; do
  require_file "phase3_source_image_${image%.img}" \
    "$phase3_product_images_dir/$image"
done

existing_property_files=()
for partition_root in system system_ext product vendor odm root vendor_ramdisk; do
  if [[ -d "$product_out/$partition_root" ]]; then
    while IFS= read -r -d '' file; do
      existing_property_files+=("$file")
    done < <(
      find "$product_out/$partition_root" -maxdepth 5 -type f \
        \( -name build.prop -o -name prop.default -o -name default.prop \) \
        -print0 | sort -z
    )
  fi
done
if (( ${#existing_property_files[@]} == 0 )); then
  fail_check "installed_build_properties" "none_found"
else
  record_check "installed_build_properties" "pass" "${#existing_property_files[@]}"
fi

get_property_values() {
  local key="$1"
  if (( ${#existing_property_files[@]} == 0 )); then
    return 0
  fi
  awk -F= -v wanted="$key" '
    $1 == wanted {
      sub(/^[^=]*=/, "")
      print
    }
  ' "${existing_property_files[@]}" 2>/dev/null | sort -u
}

require_property() {
  local key="$1"
  local expected="$2"
  local name="$3"
  local values
  values="$(get_property_values "$key")"
  printf '%s=%s\n' "$key" "${values//$'\n'/,}" >> "$output_dir/build_properties.env"
  if [[ "$values" == "$expected" ]]; then
    record_check "$name" "pass" "$expected"
  elif [[ -z "$values" ]]; then
    fail_check "$name" "missing"
  else
    fail_check "$name" "expected_${expected}_got_${values//$'\n'/_}"
  fi
}

: > "$output_dir/build_properties.env"
require_property \
  "ro.build.type" \
  "$expected_build_type" \
  "build_type_${expected_build_type}"
require_property "ro.debuggable" "0" "ro_debuggable_zero"
require_property "ro.adb.secure" "1" "ro_adb_secure_one"
require_property "ro.secure" "1" "ro_secure_one"
require_property \
  "ro.product.system.device" \
  "kirby" \
  "product_system_device_kirby"
for identity_partition in system_ext product vendor odm; do
  require_property \
    "ro.product.${identity_partition}.device" \
    "TB321FU" \
    "product_${identity_partition}_device_tb321fu"
done
for identity_partition in system system_ext product vendor odm; do
  require_property \
    "ro.product.${identity_partition}.model" \
    "TB321FU" \
    "product_${identity_partition}_model_tb321fu"
  require_property \
    "ro.product.${identity_partition}.manufacturer" \
    "LENOVO" \
    "product_${identity_partition}_manufacturer_stock_lenovo"
  require_property \
    "ro.product.${identity_partition}.brand" \
    "Lenovo" \
    "product_${identity_partition}_brand_lenovo"
done
require_property "ro.product.system.name" "lineage_kirby" \
  "product_system_name_lineage_kirby"
for identity_partition in system_ext product vendor odm; do
  require_property \
    "ro.product.${identity_partition}.name" \
    "TB321FU" \
    "product_${identity_partition}_name_tb321fu"
done
require_property "ro.lineage.device" "kirby" "lineage_device_kirby"
require_property \
  "ro.build.flavor" \
  "lineage_kirby-${expected_build_type}" \
  "build_flavor_lineage_kirby_${expected_build_type}"
require_property "apexd.config.compressed_apex" "false" \
  "compressed_apex_disabled"

build_fingerprint="$(get_property_values ro.build.fingerprint)"
build_tags="$(get_property_values ro.build.tags)"
vendor_spl="$(get_property_values ro.vendor.build.security_patch)"
build_fingerprint_line_count="$(
  awk 'NF {count++} END {print count + 0}' <<<"$build_fingerprint"
)"
printf 'ro.build.fingerprint=%s\n' "${build_fingerprint//$'\n'/,}" >> "$output_dir/build_properties.env"
printf 'ro.build.tags=%s\n' "${build_tags//$'\n'/,}" >> "$output_dir/build_properties.env"
printf 'ro.vendor.build.security_patch=%s\n' "${vendor_spl//$'\n'/,}" >> "$output_dir/build_properties.env"

if [[ -n "$build_fingerprint" &&
      "$build_fingerprint_line_count" == "1" &&
      "$build_fingerprint" == *":user/release-keys" ]]; then
  record_check "fingerprint_user_variant" "pass" "$build_fingerprint"
else
  fail_check "fingerprint_user_variant" \
    "not_single_user_release_keys_fingerprint"
fi
if [[ "$build_tags" == "release-keys" ]]; then
  record_check "app_visible_build_tags" "pass" "release-keys"
elif [[ "$profile" == "production" ]]; then
  fail_check "app_visible_build_tags" "not_release_keys_${build_tags:-missing}"
else
  warn_check "app_visible_build_tags" "not_release_keys_${build_tags:-missing}"
fi

ota_certificate_sha256="missing"
if [[ ! -f "$ota_certificate" ]]; then
  fail_check "ota_certificate" "missing"
  if [[ -n "$expected_ota_cert_sha256" ]]; then
    fail_check "ota_certificate_attestation" "ota_certificate_missing"
  elif [[ "$profile" == "development" ]]; then
    warn_check "ota_certificate_attestation" \
      "expected_certificate_not_supplied_actual_missing"
  fi
  fail_check "ota_signing_profile" "ota_certificate_missing"
else
  ota_certificate_sha256="$(certificate_sha256 "$ota_certificate")"
  if [[ "$ota_certificate_sha256" =~ ^[0-9a-f]{64}$ ]]; then
    record_check "ota_certificate" "pass" "$ota_certificate_sha256"
    if [[ -n "$expected_ota_cert_sha256" ]]; then
      if [[ "$ota_certificate_sha256" == "$expected_ota_cert_sha256" ]]; then
        record_check "ota_certificate_attestation" "pass" \
          "$ota_certificate_sha256"
      else
        fail_check "ota_certificate_attestation" \
          "expected_${expected_ota_cert_sha256}_got_${ota_certificate_sha256}"
      fi
    elif [[ "$profile" == "development" ]]; then
      warn_check "ota_certificate_attestation" \
        "expected_certificate_not_supplied_actual_${ota_certificate_sha256}"
    fi

    ota_known_public_certificate_path="$(
      awk -v actual="$ota_certificate_sha256" '
        tolower($1) == actual {
          print $2
          exit
        }
      ' "$output_dir/aosp_container_certificate_denylist.normalized"
    )"
    if [[ "$aosp_container_certificate_denylist_status" != "pass" ]]; then
      fail_check "ota_signing_profile" \
        "public_certificate_denylist_unavailable"
    elif [[ -n "$ota_known_public_certificate_path" ]]; then
      if [[ "$profile" == "production" ]]; then
        fail_check "ota_signing_profile" \
          "known_public_aosp_certificate_${ota_known_public_certificate_path//\//_}"
      else
        warn_check "ota_signing_profile" \
          "known_public_aosp_certificate_${ota_known_public_certificate_path//\//_}"
      fi
    else
      record_check "ota_signing_profile" "pass" \
        "not_known_public_aosp_certificate"
    fi
  else
    fail_check "ota_certificate" "invalid_x509"
    if [[ -n "$expected_ota_cert_sha256" ]]; then
      fail_check "ota_certificate_attestation" "ota_certificate_invalid"
    elif [[ "$profile" == "development" ]]; then
      warn_check "ota_certificate_attestation" \
        "expected_certificate_not_supplied_actual_invalid"
    fi
    fail_check "ota_signing_profile" "ota_certificate_invalid"
  fi
fi

target_files_status="missing"
target_files_public_signing_ref_count="missing"
target_files_actual_public_certificate_count="missing"
target_files_signing_artifact_count="missing"
target_files_actual_container_certificate_count="missing"
target_files_otacert_status="missing"
target_files_framework_apk=""
target_files_build_fingerprint="missing"
target_files_vbmeta_digest="missing"
target_files_vbmeta_algorithm="missing"
target_files_vbmeta_system_algorithm="missing"
target_files_boot_algorithm="missing"
target_files_recovery_algorithm="missing"
if [[ ! -f "$target_files_zip" ]]; then
  fail_check "target_files_zip" "missing"
else
  target_files_status="present"
  record_check "target_files_zip" "pass" "$target_files_zip"
  sha256sum "$target_files_zip" > "$output_dir/target_files.sha256"
  unzip -Z1 "$target_files_zip" > "$output_dir/target_files_contents.txt" 2>&1 || true
  if ! unzip -p "$target_files_zip" VENDOR/lib64/libvmmem.so \
      > "$output_dir/target_files_libvmmem.so" 2>/dev/null; then
    fail_check "target_files_stock_libvmmem" "missing"
  elif [[ ! -f "$stock_libvmmem" ]]; then
    fail_check "target_files_stock_libvmmem" "source_missing"
  elif cmp -s "$stock_libvmmem" "$output_dir/target_files_libvmmem.so"; then
    record_check "target_files_stock_libvmmem" "pass" \
      "$(sha256sum "$output_dir/target_files_libvmmem.so" | awk '{print $1}')"
  else
    fail_check "target_files_stock_libvmmem" \
      "expected_$(sha256sum "$stock_libvmmem" | awk '{print $1}')_got_$(sha256sum "$output_dir/target_files_libvmmem.so" | awk '{print $1}')"
  fi
  if unzip -p "$target_files_zip" META/postinstall_config.txt \
      > "$output_dir/target_files_postinstall_config.txt" 2>/dev/null &&
     rg -qx 'RUN_POSTINSTALL_system=true' \
       "$output_dir/target_files_postinstall_config.txt" &&
     rg -qx 'POSTINSTALL_PATH_system=system/bin/backuptool_postinstall.sh' \
       "$output_dir/target_files_postinstall_config.txt" &&
     rg -qx 'FILESYSTEM_TYPE_system=ext4' \
       "$output_dir/target_files_postinstall_config.txt" &&
     rg -qx 'POSTINSTALL_OPTIONAL_system=true' \
       "$output_dir/target_files_postinstall_config.txt" &&
     ! rg -qx 'POSTINSTALL_PATH_system=system/bin/otapreopt_script' \
       "$output_dir/target_files_postinstall_config.txt"; then
    record_check "target_files_ab_addon_preservation_postinstall" "pass" \
      "system_bin_backuptool_postinstall"
  else
    fail_check "target_files_ab_addon_preservation_postinstall" \
      "missing_or_misdirected"
  fi
  target_files_backuptool_entries=(
    SYSTEM/addon.d/50-lineage.sh
    SYSTEM/bin/backuptool_ab.functions
    SYSTEM/bin/backuptool_ab.sh
    SYSTEM/bin/backuptool_postinstall.sh
  )
  target_files_backuptool_missing=()
  for target_files_backuptool_entry in \
      "${target_files_backuptool_entries[@]}"; do
    if ! rg -qxF "$target_files_backuptool_entry" \
        "$output_dir/target_files_contents.txt"; then
      target_files_backuptool_missing+=("$target_files_backuptool_entry")
    fi
  done
  if (( ${#target_files_backuptool_missing[@]} == 0 )); then
    record_check "target_files_ab_addon_preservation_payload" "pass" \
      "lineage_backuptool_files_4"
  else
    fail_check "target_files_ab_addon_preservation_payload" \
      "missing_$(IFS=_; printf '%s' "${target_files_backuptool_missing[*]}")"
  fi
  target_files_virtual_ab_runtime_entries=(
    SYSTEM/bin/update_engine
    SYSTEM/etc/init/update_engine.rc
  )
  target_files_virtual_ab_runtime_missing=()
  for target_files_virtual_ab_runtime_entry in \
      "${target_files_virtual_ab_runtime_entries[@]}"; do
    if ! rg -qxF "$target_files_virtual_ab_runtime_entry" \
        "$output_dir/target_files_contents.txt"; then
      target_files_virtual_ab_runtime_missing+=(
        "$target_files_virtual_ab_runtime_entry"
      )
    fi
  done
  if (( ${#target_files_virtual_ab_runtime_missing[@]} == 0 )); then
    record_check "target_files_virtual_ab_merge_runtime" "pass" \
      "update_engine_binary_and_init"
  else
    fail_check "target_files_virtual_ab_merge_runtime" \
      "missing_$(IFS=_; printf '%s' \
        "${target_files_virtual_ab_runtime_missing[*]}")"
  fi
  target_files_capex_count="$(
    awk '/\.capex$/ {count++} END {print count + 0}' \
      "$output_dir/target_files_contents.txt"
  )"
  if (( target_files_capex_count == 0 )); then
    record_check "target_files_compressed_apex" "pass" "none"
  else
    fail_check "target_files_compressed_apex" \
      "unsupported_capex_entries_${target_files_capex_count}"
  fi
  target_files_phase3_image_failures=0
  printf 'image|target_files_sha256|phase3_source_sha256|status\n' \
    > "$output_dir/target_files_phase3_image_coherence.psv"
  phase3_coherent_images=(
    boot
    recovery
    init_boot
    vendor_boot
    dtbo
    odm
    vendor
    product
    system
    system_dlkm
    system_ext
    vendor_dlkm
    vbmeta
    vbmeta_system
  )
  for image_name in "${phase3_coherent_images[@]}"; do
    target_files_image_entry="IMAGES/${image_name}.img"
    if [[ "$image_name" == "vbmeta" ||
          "$image_name" == "vbmeta_system" ]]; then
      phase3_source_image="$phase3_dir/${image_name}.img"
    else
      phase3_source_image="$phase3_product_images_dir/${image_name}.img"
    fi
    target_files_image_sha256=""
    if [[ ! -f "$phase3_source_image" ]]; then
      phase3_source_image_sha256="missing"
      image_status="phase3_source_missing"
    elif ! target_files_image_sha256="$(
      unzip -p "$target_files_zip" "$target_files_image_entry" 2>/dev/null |
        sha256sum |
        awk '{print $1}'
    )"; then
      phase3_source_image_sha256="$(
        sha256sum "$phase3_source_image" | awk '{print $1}'
      )"
      target_files_image_sha256="missing"
      image_status="target_files_extract_failed"
    else
      phase3_source_image_sha256="$(
        sha256sum "$phase3_source_image" | awk '{print $1}'
      )"
      if [[ "$target_files_image_sha256" == "$phase3_source_image_sha256" ]]; then
        image_status="pass"
      else
        image_status="hash_mismatch"
      fi
    fi
    printf '%s|%s|%s|%s\n' \
      "$image_name" \
      "${target_files_image_sha256:-missing}" \
      "$phase3_source_image_sha256" \
      "$image_status" \
      >> "$output_dir/target_files_phase3_image_coherence.psv"
    if [[ "$image_status" != "pass" ]]; then
      target_files_phase3_image_failures=$((target_files_phase3_image_failures + 1))
    fi
  done
  if (( target_files_phase3_image_failures == 0 )); then
    record_check "target_files_phase3_image_coherence" "pass" \
      "exact_${#phase3_coherent_images[@]}"
  else
    fail_check "target_files_phase3_image_coherence" \
      "failures_${target_files_phase3_image_failures}"
  fi

  mapfile -t target_property_entries < <(
    awk '
      $0 == "SYSTEM/build.prop" ||
      $0 == "SYSTEM/system/build.prop" ||
      $0 == "SYSTEM/etc/prop.default" ||
      $0 == "SYSTEM/system/etc/prop.default" ||
      $0 == "SYSTEM_EXT/build.prop" ||
      $0 == "SYSTEM_EXT/etc/build.prop" ||
      $0 == "PRODUCT/build.prop" ||
      $0 == "PRODUCT/etc/build.prop" ||
      $0 == "VENDOR/build.prop" ||
      $0 == "VENDOR/default.prop" ||
      $0 == "VENDOR/etc/prop.default" ||
      $0 == "ODM/build.prop" ||
      $0 == "ODM/etc/build.prop" ||
      $0 == "ODM/default.prop" ||
      $0 == "ODM/etc/prop.default" ||
      $0 == "ROOT/default.prop" ||
      $0 == "ROOT/prop.default" ||
      $0 == "BOOT/RAMDISK/default.prop" ||
      $0 == "BOOT/RAMDISK/prop.default" ||
      $0 == "INIT_BOOT/RAMDISK/default.prop" ||
      $0 == "INIT_BOOT/RAMDISK/prop.default" ||
      $0 == "VENDOR_BOOT/RAMDISK/default.prop" ||
      $0 == "VENDOR_BOOT/RAMDISK/prop.default" {
        print
      }
    ' "$output_dir/target_files_contents.txt" |
      LC_ALL=C sort -u
  )
  target_property_files=()
  printf 'entry|extracted_file\n' \
    > "$output_dir/target_files_property_entries.psv"
  target_property_index=0
  for target_property_entry in "${target_property_entries[@]}"; do
    target_property_index=$((target_property_index + 1))
    target_property_file="$output_dir/target_files_property_${target_property_index}.prop"
    if unzip -p "$target_files_zip" "$target_property_entry" \
        > "$target_property_file" 2>/dev/null; then
      target_property_files+=("$target_property_file")
      printf '%s|%s\n' "$target_property_entry" "$target_property_file" \
        >> "$output_dir/target_files_property_entries.psv"
    else
      fail_check "target_files_property_files" \
        "extract_failed_${target_property_index}"
    fi
  done
  if (( ${#target_property_files[@]} == 0 )); then
    fail_check "target_files_property_files" "none_found"
  else
    record_check "target_files_property_files" "pass" \
      "${#target_property_files[@]}"
  fi

  get_target_property_values() {
    local key="$1"
    if (( ${#target_property_files[@]} == 0 )); then
      return 0
    fi
    awk -F= -v wanted="$key" '
      $1 == wanted {
        sub(/^[^=]*=/, "")
        print
      }
    ' "${target_property_files[@]}" 2>/dev/null | LC_ALL=C sort -u
  }

  target_property_keys=(
    ro.build.type
    ro.debuggable
    ro.adb.secure
    ro.secure
    ro.build.fingerprint
    ro.build.tags
    ro.vendor.build.security_patch
    apexd.config.compressed_apex
    ro.lineage.device
    ro.build.flavor
  )
  for identity_partition in system system_ext product vendor odm; do
    target_property_keys+=(
      "ro.product.${identity_partition}.device"
      "ro.product.${identity_partition}.model"
      "ro.product.${identity_partition}.manufacturer"
      "ro.product.${identity_partition}.brand"
      "ro.product.${identity_partition}.name"
    )
  done
  for target_property_key in "${target_property_keys[@]}"; do
    source_property_values="$(get_property_values "$target_property_key")"
    target_property_values="$(get_target_property_values "$target_property_key")"
    check_suffix="${target_property_key//./_}"
    if [[ -z "$target_property_values" ]]; then
      fail_check "target_files_property_${check_suffix}" "missing"
    elif [[ "$target_property_values" == "$source_property_values" ]]; then
      record_check "target_files_property_${check_suffix}" "pass" \
        "${target_property_values//$'\n'/,}"
    else
      fail_check "target_files_property_${check_suffix}" \
        "source_${source_property_values//$'\n'/_}_target_${target_property_values//$'\n'/_}"
    fi
  done
  target_files_build_fingerprint="$(
    get_target_property_values ro.build.fingerprint
  )"
  target_files_metadata_ok=yes
  for metadata in apkcerts apexkeys misc_info otakeys; do
    if unzip -p "$target_files_zip" "META/$metadata.txt" \
        > "$output_dir/target_files_${metadata}.txt" 2>/dev/null; then
      record_check "target_files_${metadata}" "pass" "META/${metadata}.txt"
    else
      target_files_metadata_ok=no
      fail_check "target_files_${metadata}" "missing"
    fi
  done
  if unzip -p "$target_files_zip" META/vbmeta_digest.txt \
      > "$output_dir/target_files_vbmeta_digest.txt" 2>/dev/null; then
    target_files_vbmeta_digest="$(
      tr -d '\r\n' < "$output_dir/target_files_vbmeta_digest.txt"
    )"
    if [[ "$target_files_vbmeta_digest" =~ ^[0-9a-f]{64}$ ]]; then
      record_check "target_files_vbmeta_digest" "pass" \
        "$target_files_vbmeta_digest"
    else
      fail_check "target_files_vbmeta_digest" "invalid"
    fi
  else
    fail_check "target_files_vbmeta_digest" "missing"
  fi
  target_files_vbmeta_algorithm="$(
    awk -F= '$1 == "avb_vbmeta_algorithm" {
      sub(/^[^=]*=/, "")
      print
      exit
    }' "$output_dir/target_files_misc_info.txt"
  )"
  target_files_vbmeta_system_algorithm="$(
    awk -F= '$1 == "avb_vbmeta_system_algorithm" {
      sub(/^[^=]*=/, "")
      print
      exit
    }' "$output_dir/target_files_misc_info.txt"
  )"
  target_files_boot_algorithm="$(
    awk -F= '$1 == "avb_boot_algorithm" {
      sub(/^[^=]*=/, "")
      print
      exit
    }' "$output_dir/target_files_misc_info.txt"
  )"
  target_files_recovery_algorithm="$(
    awk -F= '$1 == "avb_recovery_algorithm" {
      sub(/^[^=]*=/, "")
      print
      exit
    }' "$output_dir/target_files_misc_info.txt"
  )"

  : > "$output_dir/target_files_public_signing_refs.txt"
  rg -n -i \
    'build/(make/)?target/product/security/(testkey|devkey|platform|shared|media|networkstack|sdk_sandbox|bluetooth)' \
    "$output_dir/target_files_apkcerts.txt" \
    "$output_dir/target_files_apexkeys.txt" \
    "$output_dir/target_files_misc_info.txt" \
    "$output_dir/target_files_otakeys.txt" \
    > "$output_dir/target_files_public_signing_refs.txt" 2>/dev/null || true
  target_files_public_signing_ref_count="$(
    awk 'END {print NR + 0}' "$output_dir/target_files_public_signing_refs.txt"
  )"
  record_check "target_files_input_signing_metadata" "pass" \
    "informational_public_source_references_${target_files_public_signing_ref_count}"

  target_files_signature_checker="$repo_root/out/host/linux-x86/bin/check_target_files_signatures"
  if [[ ! -x "$target_files_signature_checker" ]]; then
    fail_check "target_files_apk_signature_check" "checker_missing"
  elif (
    cd "$repo_root"
    PATH="$repo_root/out/host/linux-x86/bin:$PATH" \
      "$target_files_signature_checker" "$target_files_zip"
  ) > "$output_dir/target_files_signature_check.txt" 2>&1; then
    record_check "target_files_apk_signature_check" "pass" "checker_rc_0"
  else
    fail_check "target_files_apk_signature_check" "checker_nonzero"
  fi

  target_files_apksigner="$repo_root/out/host/linux-x86/bin/apksigner"
  if [[ ! -x "$target_files_apksigner" ]]; then
    target_files_apksigner="$repo_root/prebuilts/sdk/tools/linux/bin/apksigner"
  fi
  : > "$output_dir/target_files_actual_container_certificates.psv"
  : > "$output_dir/target_files_actual_container_certificate_errors.psv"
  : > "$output_dir/target_files_known_public_container_certificates.psv"
  target_files_signing_artifact_count=0
  if [[ ! -x "$target_files_apksigner" ]]; then
    printf 'host|apksigner_missing\n' \
      > "$output_dir/target_files_actual_container_certificate_errors.psv"
  else
    while IFS= read -r signing_entry; do
      case "$signing_entry" in
        *.apk|*.apex) ;;
        *) continue ;;
      esac
      target_files_signing_artifact_count=$((target_files_signing_artifact_count + 1))
      if ! unzip -p "$target_files_zip" "$signing_entry" \
          > "$output_dir/target_files_current_signing_artifact" 2>/dev/null; then
        printf '%s|target_files_extract_failed\n' "$signing_entry" \
          >> "$output_dir/target_files_actual_container_certificate_errors.psv"
        continue
      fi
      if ! "$target_files_apksigner" verify --print-certs \
          "$output_dir/target_files_current_signing_artifact" \
          > "$output_dir/target_files_current_signing_certificates.txt" \
          2>&1; then
        printf '%s|apksigner_verify_failed\n' "$signing_entry" \
          >> "$output_dir/target_files_actual_container_certificate_errors.psv"
        continue
      fi
      signing_certificate_digests="$(
        awk -F': ' '
          /^Signer .* certificate SHA-256 digest:/ {
            digest = tolower($2)
            if (length(digest) == 64 && digest !~ /[^0-9a-f]/) {
              print digest
            }
          }
        ' "$output_dir/target_files_current_signing_certificates.txt" |
          LC_ALL=C sort -u
      )"
      if [[ -z "$signing_certificate_digests" ]]; then
        printf '%s|certificate_sha256_missing\n' "$signing_entry" \
          >> "$output_dir/target_files_actual_container_certificate_errors.psv"
        continue
      fi
      while IFS= read -r signing_certificate_digest; do
        [[ -n "$signing_certificate_digest" ]] || continue
        printf '%s|%s\n' "$signing_certificate_digest" "$signing_entry" \
          >> "$output_dir/target_files_actual_container_certificates.psv"
      done <<< "$signing_certificate_digests"
    done < "$output_dir/target_files_contents.txt"
  fi
  rm -f \
    "$output_dir/target_files_current_signing_artifact" \
    "$output_dir/target_files_current_signing_certificates.txt"
  LC_ALL=C sort -u \
    -o "$output_dir/target_files_actual_container_certificates.psv" \
    "$output_dir/target_files_actual_container_certificates.psv"
  awk -F'|' '{print tolower($1) "  " $2}' \
    "$output_dir/target_files_actual_container_certificates.psv" |
    LC_ALL=C sort -k1,1 -k2,2 \
      > "$output_dir/target_files_actual_container_certificates.sha256"
  target_files_actual_container_certificate_error_count="$(
    awk 'END {print NR + 0}' \
      "$output_dir/target_files_actual_container_certificate_errors.psv"
  )"
  target_files_actual_container_certificate_count="$(
    awk -F'|' '{seen[$1] = 1} END {
      for (hash in seen) {
        count++
      }
      print count + 0
    }' "$output_dir/target_files_actual_container_certificates.psv"
  )"
  if (( target_files_actual_container_certificate_error_count > 0 )); then
    fail_check "target_files_actual_container_certificates" \
      "errors_${target_files_actual_container_certificate_error_count}"
  elif (( target_files_signing_artifact_count == 0 ||
          target_files_actual_container_certificate_count == 0 )); then
    fail_check "target_files_actual_container_certificates" "none_found"
  else
    record_check "target_files_actual_container_certificates" "pass" \
      "artifacts_${target_files_signing_artifact_count}_unique_certificates_${target_files_actual_container_certificate_count}"
  fi

  : > "$output_dir/target_files_trusted_presigned_container_certificates.sha256"
  if [[ "$trusted_presigned_container_certificate_status" != "pass" ]]; then
    fail_check "target_files_trusted_presigned_container_certificates" \
      "policy_unavailable"
  elif (( target_files_actual_container_certificate_error_count > 0 )); then
    fail_check "target_files_trusted_presigned_container_certificates" \
      "actual_certificate_extraction_unavailable"
  else
    awk '
      NR == FNR {
        trusted_path[$2] = 1
        next
      }
      $2 in trusted_path {
        print
      }
    ' "$output_dir/trusted_presigned_container_certificates.normalized" \
      "$output_dir/target_files_actual_container_certificates.sha256" |
      LC_ALL=C sort -k1,1 -k2,2 \
        > "$output_dir/target_files_trusted_presigned_container_certificates.sha256"
    if cmp -s \
      "$output_dir/trusted_presigned_container_certificates.normalized" \
      "$output_dir/target_files_trusted_presigned_container_certificates.sha256"; then
      record_check "target_files_trusted_presigned_container_certificates" \
        "pass" "exact_cts_shim_and_widevine"
    else
      fail_check "target_files_trusted_presigned_container_certificates" \
        "missing_extra_or_certificate_mismatch"
    fi
  fi

  if (( target_files_actual_container_certificate_error_count > 0 )); then
    fail_check "target_files_container_certificate_manifest" \
      "actual_certificate_extraction_unavailable"
  elif [[ -n "$expected_container_certificate_manifest" ]]; then
    if [[ ! -f "$expected_container_certificate_manifest" ]]; then
      fail_check "target_files_container_certificate_manifest" \
        "expected_manifest_missing"
    elif ! awk '
        NF != 2 ||
        length($1) != 64 ||
        $1 ~ /[^0-9a-fA-F]/ ||
        $2 !~ /^[A-Za-z0-9._+/-]+\.(apk|apex)$/ ||
        $2 ~ /^\// ||
        $2 ~ /(^|\/)\.\.(\/|$)/ {
          exit 1
        }
      ' "$expected_container_certificate_manifest"; then
      fail_check "target_files_container_certificate_manifest" \
        "expected_manifest_invalid"
    else
      awk '{print tolower($1) "  " $2}' \
        "$expected_container_certificate_manifest" |
        LC_ALL=C sort -u -k1,1 -k2,2 \
          > "$output_dir/expected_container_certificates.sorted"
      expected_container_certificate_manifest_count="$(
        awk 'END {print NR + 0}' \
          "$expected_container_certificate_manifest"
      )"
      normalized_container_certificate_manifest_count="$(
        awk 'END {print NR + 0}' \
          "$output_dir/expected_container_certificates.sorted"
      )"
      if [[ "$expected_container_certificate_manifest_count" \
            != "$normalized_container_certificate_manifest_count" ]]; then
        fail_check "target_files_container_certificate_manifest" \
          "expected_manifest_duplicate_pair"
      elif cmp -s \
        "$output_dir/expected_container_certificates.sorted" \
        "$output_dir/target_files_actual_container_certificates.sha256"; then
        record_check "target_files_container_certificate_manifest" "pass" \
          "expected_manifest_exact_match"
      else
        fail_check "target_files_container_certificate_manifest" \
          "expected_manifest_mismatch"
      fi
    fi
  elif [[ "$profile" == "production" ]]; then
    fail_check "target_files_container_certificate_manifest" \
      "expected_manifest_required"
  else
    warn_check "target_files_container_certificate_manifest" \
      "observed_manifest_unattested"
  fi

  : > "$output_dir/target_files_trusted_presigned_public_certificate_exceptions.psv"
  if [[ "$aosp_container_certificate_denylist_status" == "pass" &&
        "$trusted_presigned_container_certificate_status" == "pass" &&
        "$target_files_actual_container_certificate_error_count" == "0" ]]; then
    awk -v exception_output="$output_dir/target_files_trusted_presigned_public_certificate_exceptions.psv" '
      FILENAME == ARGV[1] {
        split($0, fields, /[[:space:]]+/)
        deny[tolower(fields[1])] = fields[2]
        next
      }
      FILENAME == ARGV[2] {
        split($0, fields, /[[:space:]]+/)
        trusted[tolower(fields[1]) SUBSEP fields[2]] = 1
        next
      }
      FILENAME == ARGV[3] {
        split($0, fields, "|")
        hash = tolower(fields[1])
        entry = fields[2]
      }
      hash in deny {
        if ((hash SUBSEP entry) in trusted) {
          print hash "|" entry "|" deny[hash] > exception_output
        } else {
          print hash "|" entry "|" deny[hash]
        }
      }
    ' "$output_dir/aosp_container_certificate_denylist.normalized" \
      "$output_dir/trusted_presigned_container_certificates.normalized" \
      "$output_dir/target_files_actual_container_certificates.psv" |
      LC_ALL=C sort -u \
        > "$output_dir/target_files_known_public_container_certificates.psv"
    target_files_actual_public_certificate_count="$(
      awk -F'|' '{seen[$1] = 1} END {
        for (hash in seen) {
          count++
        }
        print count + 0
      }' "$output_dir/target_files_known_public_container_certificates.psv"
    )"
  else
    target_files_actual_public_certificate_count="missing"
  fi
  if [[ "$aosp_container_certificate_denylist_status" != "pass" ]]; then
    fail_check "target_files_actual_signing_profile" \
      "container_certificate_denylist_unavailable"
  elif [[ "$trusted_presigned_container_certificate_status" != "pass" ]]; then
    fail_check "target_files_actual_signing_profile" \
      "trusted_presigned_policy_unavailable"
  elif (( target_files_actual_container_certificate_error_count > 0 )); then
    fail_check "target_files_actual_signing_profile" \
      "actual_certificate_extraction_unavailable"
  elif (( target_files_actual_public_certificate_count > 0 )); then
    if [[ "$profile" == "production" ]]; then
      fail_check "target_files_actual_signing_profile" \
        "known_public_aosp_container_certificates_${target_files_actual_public_certificate_count}"
    else
      warn_check "target_files_actual_signing_profile" \
        "known_public_aosp_container_certificates_${target_files_actual_public_certificate_count}"
    fi
  else
    record_check "target_files_actual_signing_profile" "pass" \
      "no_actual_public_aosp_certificates"
  fi

  : > "$output_dir/target_files_apex_payload_keys.sha256"
  : > "$output_dir/target_files_apex_payload_key_errors.txt"
  awk '/\.apex$/ {
      basename = $0
      sub(/^.*\//, "", basename)
      count[basename]++
    }
    END {
      for (basename in count) {
        if (count[basename] > 1) {
          print basename "|" count[basename]
        }
      }
    }
  ' "$output_dir/target_files_contents.txt" |
    LC_ALL=C sort \
      > "$output_dir/target_files_duplicate_apex_basenames.psv"
  target_files_duplicate_apex_basenames=no
  if [[ -s "$output_dir/target_files_duplicate_apex_basenames.psv" ]]; then
    target_files_duplicate_apex_basenames=yes
  fi
  while IFS= read -r apex_entry; do
    [[ -n "$apex_entry" ]] || continue
    apex_basename="${apex_entry##*/}"
    if ! unzip -p "$target_files_zip" "$apex_entry" \
        > "$output_dir/target_files_current.apex" 2>/dev/null; then
      printf '%s|target_files_extract_failed\n' "$apex_entry" \
        >> "$output_dir/target_files_apex_payload_key_errors.txt"
      continue
    fi
    if ! unzip -p "$output_dir/target_files_current.apex" apex_pubkey \
        > "$output_dir/target_files_current.apex_pubkey" 2>/dev/null; then
      printf '%s|apex_pubkey_missing\n' "$apex_entry" \
        >> "$output_dir/target_files_apex_payload_key_errors.txt"
      continue
    fi
    apex_pubkey_sha256="$(
      sha256sum "$output_dir/target_files_current.apex_pubkey" |
        awk '{print $1}'
    )"
    printf '%s  %s\n' "$apex_pubkey_sha256" "$apex_basename" \
      >> "$output_dir/target_files_apex_payload_keys.sha256"
  done < <(
    awk '/\.apex$/ {print}' "$output_dir/target_files_contents.txt" |
      LC_ALL=C sort -u
  )
  LC_ALL=C sort -k2,2 -o "$output_dir/target_files_apex_payload_keys.sha256" \
    "$output_dir/target_files_apex_payload_keys.sha256"
  rm -f \
    "$output_dir/target_files_current.apex" \
    "$output_dir/target_files_current.apex_pubkey"

  awk '{print $2}' \
    "$output_dir/aosp_apex_payload_key_denylist.normalized" |
    LC_ALL=C sort -u \
      > "$output_dir/aosp_apex_payload_key_denylist_names.txt"
  sed -n \
    's/^name="\([^"]*\)" public_key="\([^"]*\)".*/\1|\2/p' \
    "$output_dir/target_files_apexkeys.txt" |
    awk -F'|' '$2 != "PRESIGNED" {print $1}' |
    LC_ALL=C sort -u \
      > "$output_dir/target_files_signable_apex_metadata_names.txt"
  awk '/\.apex$/ {
      basename = $0
      sub(/^.*\//, "", basename)
      print basename
    }
  ' "$output_dir/target_files_contents.txt" |
    LC_ALL=C sort -u \
      > "$output_dir/target_files_apex_basenames.txt"
  {
    cat "$output_dir/aosp_apex_payload_key_denylist_names.txt"
    printf '%s\n' \
      com.android.apex.cts.shim.apex \
      com.google.android.widevine.nonupdatable.apex
  } | LC_ALL=C sort -u \
      > "$output_dir/expected_target_files_apex_basenames.txt"

  if [[ "$aosp_apex_payload_key_denylist_status" != "pass" ]]; then
    fail_check "target_files_apex_inventory" "denylist_unavailable"
    fail_check "target_files_apex_payload_key_denylist_coverage" \
      "denylist_unavailable"
  else
    if cmp -s \
      "$output_dir/expected_target_files_apex_basenames.txt" \
      "$output_dir/target_files_apex_basenames.txt"; then
      target_files_apex_inventory_status="pass"
      record_check "target_files_apex_inventory" "pass" \
        "signable_${aosp_apex_payload_key_denylist_count}_trusted_presigned_2"
    else
      target_files_apex_inventory_status="fail"
      fail_check "target_files_apex_inventory" \
        "unexpected_missing_or_new_apex"
    fi
    if cmp -s \
      "$output_dir/aosp_apex_payload_key_denylist_names.txt" \
      "$output_dir/target_files_signable_apex_metadata_names.txt"; then
      record_check "target_files_apex_payload_key_denylist_coverage" "pass" \
        "exact_${aosp_apex_payload_key_denylist_count}"
    else
      fail_check "target_files_apex_payload_key_denylist_coverage" \
        "signable_metadata_name_mismatch"
    fi
  fi

  : > "$output_dir/target_files_known_public_apex_payload_keys.psv"
  : > "$output_dir/target_files_duplicate_signable_apex_payload_keys.psv"
  if [[ "$aosp_apex_payload_key_denylist_status" == "pass" ]]; then
    awk '
      NR == FNR {
        deny[tolower($1)] = $2
        next
      }
      {
        hash = tolower($1)
        if (hash in deny) {
          print $2 "|" hash "|" deny[hash]
        }
      }
    ' "$output_dir/aosp_apex_payload_key_denylist.normalized" \
      "$output_dir/target_files_apex_payload_keys.sha256" \
        > "$output_dir/target_files_known_public_apex_payload_keys.psv"
    target_files_known_public_apex_payload_key_count="$(
      awk 'END {print NR + 0}' \
        "$output_dir/target_files_known_public_apex_payload_keys.psv"
    )"

    awk '
      NR == FNR {
        signable[$2] = 1
        next
      }
      $2 in signable {
        print tolower($1) "  " $2
      }
    ' "$output_dir/aosp_apex_payload_key_denylist.normalized" \
      "$output_dir/target_files_apex_payload_keys.sha256" \
        > "$output_dir/target_files_signable_apex_payload_keys.sha256"
    target_files_signable_apex_payload_key_count="$(
      awk 'END {print NR + 0}' \
        "$output_dir/target_files_signable_apex_payload_keys.sha256"
    )"
    target_files_signable_apex_unique_key_count="$(
      awk '{seen[tolower($1)] = 1} END {
        for (hash in seen) {
          count++
        }
        print count + 0
      }' "$output_dir/target_files_signable_apex_payload_keys.sha256"
    )"
    awk '{
        hash = tolower($1)
        count[hash]++
        names[hash] = names[hash] (names[hash] ? "," : "") $2
      }
      END {
        for (hash in count) {
          if (count[hash] > 1) {
            print hash "|" count[hash] "|" names[hash]
          }
        }
      }
    ' "$output_dir/target_files_signable_apex_payload_keys.sha256" \
      > "$output_dir/target_files_duplicate_signable_apex_payload_keys.psv"

    if (( target_files_known_public_apex_payload_key_count > 0 )); then
      if [[ "$profile" == "production" ]]; then
        fail_check "target_files_apex_payload_signing_profile" \
          "known_public_aosp_payload_keys_${target_files_known_public_apex_payload_key_count}"
      else
        warn_check "target_files_apex_payload_signing_profile" \
          "known_public_aosp_payload_keys_${target_files_known_public_apex_payload_key_count}"
      fi
    else
      record_check "target_files_apex_payload_signing_profile" "pass" \
        "no_known_public_aosp_payload_keys"
    fi
    if [[ "$target_files_signable_apex_payload_key_count" \
          == "$aosp_apex_payload_key_denylist_count" ]] &&
       [[ "$target_files_signable_apex_unique_key_count" \
          == "$aosp_apex_payload_key_denylist_count" ]] &&
       [[ ! -s \
          "$output_dir/target_files_duplicate_signable_apex_payload_keys.psv" ]]; then
      record_check "target_files_apex_payload_key_uniqueness" "pass" \
        "unique_${target_files_signable_apex_unique_key_count}"
    else
      fail_check "target_files_apex_payload_key_uniqueness" \
        "signable_${target_files_signable_apex_payload_key_count}_unique_${target_files_signable_apex_unique_key_count}"
    fi
  else
    fail_check "target_files_apex_payload_signing_profile" \
      "denylist_unavailable"
    fail_check "target_files_apex_payload_key_uniqueness" \
      "denylist_unavailable"
  fi

  if [[ "$target_files_duplicate_apex_basenames" == "yes" ]]; then
    fail_check "target_files_apex_payload_keys" \
      "duplicate_apex_basenames"
  elif [[ -s "$output_dir/target_files_apex_payload_key_errors.txt" ]]; then
    fail_check "target_files_apex_payload_keys" "extraction_error"
  elif [[ ! -s "$output_dir/target_files_apex_payload_keys.sha256" ]]; then
    fail_check "target_files_apex_payload_keys" "none_found"
  elif [[ -n "$expected_apex_payload_key_manifest" ]]; then
    if [[ ! -f "$expected_apex_payload_key_manifest" ]]; then
      fail_check "target_files_apex_payload_keys" \
        "expected_manifest_missing"
    elif ! awk '
        NF != 2 || length($1) != 64 || $1 ~ /[^0-9a-fA-F]/ ||
        $2 !~ /\.apex$/ {
          exit 1
        }
      ' "$expected_apex_payload_key_manifest"; then
      fail_check "target_files_apex_payload_keys" \
        "expected_manifest_invalid"
    else
      awk '{print tolower($1) "  " $2}' \
        "$expected_apex_payload_key_manifest" |
        LC_ALL=C sort -k2,2 \
          > "$output_dir/expected_apex_payload_keys.sorted"
      if cmp -s \
        "$output_dir/expected_apex_payload_keys.sorted" \
        "$output_dir/target_files_apex_payload_keys.sha256"; then
        record_check "target_files_apex_payload_keys" "pass" \
          "expected_manifest_exact_match"
      else
        fail_check "target_files_apex_payload_keys" \
          "expected_manifest_mismatch"
      fi
    fi
  elif [[ "$profile" == "production" ]]; then
    fail_check "target_files_apex_payload_keys" \
      "expected_manifest_required"
  else
    warn_check "target_files_apex_payload_keys" \
      "observed_manifest_unattested"
  fi

  target_framework_entry="$(
    awk '
      $0 == "SYSTEM/framework/framework-res.apk" ||
      $0 == "SYSTEM/system/framework/framework-res.apk" {
        print
        exit
      }
    ' "$output_dir/target_files_contents.txt"
  )"
  if [[ -n "$target_framework_entry" ]] &&
     unzip -p "$target_files_zip" "$target_framework_entry" \
       > "$output_dir/target_files_framework-res.apk" 2>/dev/null; then
    target_files_framework_apk="$output_dir/target_files_framework-res.apk"
    record_check "target_files_framework_res" "pass" "$target_framework_entry"
  else
    fail_check "target_files_framework_res" "missing"
  fi

  mapfile -t target_otacerts_entries < <(
    awk '/\/etc\/security\/otacerts\.zip$/ {print}' \
      "$output_dir/target_files_contents.txt" | sort -u
  )
  if (( ${#target_otacerts_entries[@]} == 0 )); then
    target_files_otacert_status="fail"
    fail_check "target_files_otacerts" "missing"
  else
    : > "$output_dir/target_files_otacert_fingerprints.txt"
    : > "$output_dir/target_files_otacert_errors.txt"
    target_otacerts_index=0
    for target_otacerts_entry in "${target_otacerts_entries[@]}"; do
      target_otacerts_index=$((target_otacerts_index + 1))
      nested_otacerts_zip="$output_dir/target_files_otacerts_${target_otacerts_index}.zip"
      if ! unzip -p "$target_files_zip" "$target_otacerts_entry" \
          > "$nested_otacerts_zip" 2>/dev/null; then
        printf '%s|extract_failed\n' "$target_otacerts_entry" \
          >> "$output_dir/target_files_otacert_errors.txt"
        continue
      fi
      target_otacerts_match=no
      while IFS= read -r embedded_cert_entry; do
        [[ -n "$embedded_cert_entry" ]] || continue
        if unzip -p "$nested_otacerts_zip" "$embedded_cert_entry" \
            > "$output_dir/target_files_embedded_otacert" 2>/dev/null; then
          embedded_cert_sha256="$(
            certificate_sha256 "$output_dir/target_files_embedded_otacert"
          )"
          if [[ "$embedded_cert_sha256" =~ ^[0-9a-f]{64}$ ]]; then
            printf '%s|%s|%s\n' \
              "$target_otacerts_entry" \
              "$embedded_cert_entry" \
              "$embedded_cert_sha256" \
              >> "$output_dir/target_files_otacert_fingerprints.txt"
            if [[ "$embedded_cert_sha256" == "$ota_certificate_sha256" ]]; then
              target_otacerts_match=yes
            fi
          else
            printf '%s|%s|invalid_x509\n' \
              "$target_otacerts_entry" "$embedded_cert_entry" \
              >> "$output_dir/target_files_otacert_errors.txt"
          fi
        fi
      done < <(unzip -Z1 "$nested_otacerts_zip" 2>/dev/null || true)
      if [[ "$target_otacerts_match" != yes ]]; then
        printf '%s|expected_ota_certificate_not_embedded\n' \
          "$target_otacerts_entry" \
          >> "$output_dir/target_files_otacert_errors.txt"
      fi
    done
    rm -f "$output_dir/target_files_embedded_otacert"
    if [[ "$ota_certificate_sha256" =~ ^[0-9a-f]{64}$ ]] &&
       [[ ! -s "$output_dir/target_files_otacert_errors.txt" ]]; then
      target_files_otacert_status="pass"
      record_check "target_files_otacerts" "pass" \
        "expected_ota_certificate_embedded_in_all_${#target_otacerts_entries[@]}"
    else
      target_files_otacert_status="fail"
      fail_check "target_files_otacerts" \
        "missing_invalid_or_mismatched_entry"
    fi
  fi

  if [[ "$target_files_metadata_ok" != yes ]] ||
     rg -q '^target_files_[^|]*\|fail\|' "$output_dir/checks.psv"; then
    target_files_status="fail"
  else
    target_files_status="pass"
  fi
fi

platform_cert_sha256="missing"
platform_apk=""
for candidate in "$target_files_framework_apk" \
  "$product_out/system/system/framework/framework-res.apk" \
  "$product_out/system/framework/framework-res.apk"; do
  if [[ -f "$candidate" ]]; then
    platform_apk="$candidate"
    break
  fi
done
apksigner="$repo_root/out/host/linux-x86/bin/apksigner"
if [[ ! -x "$apksigner" ]]; then
  apksigner="$repo_root/prebuilts/sdk/tools/linux/bin/apksigner"
fi
if [[ -z "$platform_apk" ]]; then
  fail_check "platform_certificate" "framework_res_missing"
elif [[ ! -x "$apksigner" ]]; then
  fail_check "platform_certificate" "apksigner_missing"
elif "$apksigner" verify --print-certs "$platform_apk" \
    > "$output_dir/platform_apk_certs.txt" 2>&1; then
  platform_cert_sha256="$(
    awk -F': ' '
      /^Signer #1 certificate SHA-256 digest:/ {
        print tolower($2)
        exit
      }
    ' "$output_dir/platform_apk_certs.txt"
  )"
  if [[ ! "$platform_cert_sha256" =~ ^[0-9a-f]{64}$ ]]; then
    fail_check "platform_certificate" "sha256_missing"
  elif [[ -n "$expected_platform_cert_sha256" ]]; then
    if [[ "$platform_cert_sha256" == "$expected_platform_cert_sha256" ]]; then
      record_check "platform_certificate" "pass" "$platform_cert_sha256"
    else
      fail_check "platform_certificate" \
        "expected_${expected_platform_cert_sha256}_got_${platform_cert_sha256}"
    fi
  else
    if [[ "$profile" == "production" ]]; then
      fail_check "platform_certificate" \
        "expected_certificate_not_supplied_actual_${platform_cert_sha256}"
    else
      warn_check "platform_certificate" \
        "expected_certificate_not_supplied_actual_${platform_cert_sha256}"
    fi
  fi

  aosp_platform_cert_sha256="$(
    openssl x509 \
      -in "$repo_root/build/make/target/product/security/platform.x509.pem" \
      -noout -fingerprint -sha256 2>/dev/null |
      awk -F= '{gsub(/:/, "", $2); print tolower($2); exit}'
  )"
  if [[ -n "$aosp_platform_cert_sha256" &&
        "$platform_cert_sha256" == "$aosp_platform_cert_sha256" ]]; then
    if [[ "$profile" == "production" ]]; then
      fail_check "platform_signing_profile" \
        "public_aosp_platform_key_not_commercial_release_signing"
    else
      warn_check "platform_signing_profile" \
        "public_aosp_platform_key_not_commercial_release_signing"
    fi
  else
    record_check "platform_signing_profile" "pass" \
      "not_public_aosp_platform_key"
  fi
else
  fail_check "platform_certificate" "apksigner_verification_failed"
fi

if [[ -z "$expected_vendor_spl" ]]; then
  expected_vendor_spl="$(
    awk -F':=' '
      /^[[:space:]]*VENDOR_SECURITY_PATCH[[:space:]]*:=/ {
        gsub(/[[:space:]]/, "", $2)
        print $2
        exit
      }
    ' "$repo_root/device/lenovo/kirby/BoardConfig.mk"
  )"
fi
if [[ -z "$expected_vendor_spl" ]]; then
  fail_check "vendor_spl_source" "missing"
elif [[ "$vendor_spl" == "$expected_vendor_spl" ]]; then
  record_check "vendor_spl_truthful" "pass" "$vendor_spl"
else
  fail_check "vendor_spl_truthful" "expected_${expected_vendor_spl}_got_${vendor_spl:-missing}"
fi

device_mk="$repo_root/device/lenovo/kirby/device.mk"
if [[ -f "$device_mk" ]] &&
   ! rg -q \
  '^[[:space:]]*WITH_ADB_INSECURE[[:space:]]*:=[[:space:]]*true[[:space:]]*$' \
  "$device_mk"; then
  record_check "source_adb_insecure_absent" "pass" "absent"
else
  fail_check "source_adb_insecure_absent" "present_or_unreadable"
fi

source_system_init="$repo_root/system/core/rootdir/init.rc"
source_vendor_init="$repo_root/device/lenovo/kirby/init/init.target.rc"
usb_all_variants_block_present() {
  local file="$1"
  awk '
    function finish_block() {
      if (in_post_fs_data && saw_config && saw_adbd) {
        found=1
      }
    }
    /^[[:space:]]*on[[:space:]]+/ {
      finish_block()
      in_post_fs_data = ($0 ~ /^[[:space:]]*on[[:space:]]+post-fs-data[[:space:]]*$/)
      saw_config=0
      saw_adbd=0
      next
    }
    in_post_fs_data && /^[[:space:]]*setprop[[:space:]]+sys\.usb\.config[[:space:]]+adb[[:space:]]*$/ {
      saw_config=1
    }
    in_post_fs_data && /^[[:space:]]*start[[:space:]]+adbd[[:space:]]*$/ {
      saw_adbd=1
    }
    END {
      finish_block()
      exit(found ? 0 : 1)
    }
  ' "$file"
}
if [[ -f "$source_system_init" ]] &&
   [[ -f "$source_vendor_init" ]] &&
   ! rg -q \
  'TB321FU_DEFERRED_LATE_MOUNT_TIMEOUT_NO_USB_TRIGGER|trigger[[:space:]]+tb321fu-deferred-late-mount' \
  "$source_system_init" "$source_vendor_init"; then
  record_check "source_deferred_mount_replay_absent" "pass" "absent"
else
  fail_check "source_deferred_mount_replay_absent" "present_or_unreadable"
fi
if [[ ! -f "$source_vendor_init" ]]; then
  fail_check "source_forced_adb_boot_absent" "unreadable"
elif usb_all_variants_block_present "$source_vendor_init"; then
  fail_check "source_forced_adb_boot_absent" "present"
else
  record_check "source_forced_adb_boot_absent" "pass" "absent"
fi

installed_system_init="$product_out/system/etc/init/hw/init.rc"
installed_vendor_init="$product_out/vendor/etc/init/hw/init.target.rc"
require_file "installed_system_init" "$installed_system_init"
require_file "installed_vendor_init" "$installed_vendor_init"
if [[ -f "$installed_system_init" ]] &&
   [[ -f "$installed_vendor_init" ]] &&
   ! rg -q \
     'TB321FU_DEFERRED_LATE_MOUNT_TIMEOUT_NO_USB_TRIGGER|trigger[[:space:]]+tb321fu-deferred-late-mount' \
     "$installed_system_init" "$installed_vendor_init"; then
  record_check "installed_deferred_mount_replay_absent" "pass" "absent"
else
  fail_check "installed_deferred_mount_replay_absent" "present_or_unreadable"
fi
if [[ ! -f "$installed_vendor_init" ]]; then
  fail_check "installed_forced_adb_boot_absent" "unreadable"
elif usb_all_variants_block_present "$installed_vendor_init"; then
  fail_check "installed_forced_adb_boot_absent" "present"
else
  record_check "installed_forced_adb_boot_absent" "pass" "absent"
fi

if [[ -d "$product_out" ]]; then
  image_paths=()
  for image in "${expected_images[@]}"; do
    [[ -f "$product_out/$image" ]] && image_paths+=("$product_out/$image")
  done
  if (( ${#image_paths[@]} > 0 )); then
    sha256sum "${image_paths[@]}" > "$output_dir/images.sha256"
  else
    : > "$output_dir/images.sha256"
  fi
fi
if [[ -d "$phase3_product_images_dir" ]]; then
  phase3_source_image_paths=()
  for image in "${expected_images[@]}"; do
    [[ -f "$phase3_product_images_dir/$image" ]] &&
      phase3_source_image_paths+=("$phase3_product_images_dir/$image")
  done
  if (( ${#phase3_source_image_paths[@]} > 0 )); then
    sha256sum "${phase3_source_image_paths[@]}" \
      > "$output_dir/phase3_source_images.sha256"
  else
    : > "$output_dir/phase3_source_images.sha256"
  fi
fi

phase3_status="missing"
phase3_payload_status="missing"
avb_public_key_sha1="missing"
avb_system_public_key_sha1="missing"
avb_boot_public_key_sha1="missing"
avb_recovery_public_key_sha1="missing"
avb_vbmeta_flags="missing"
avb_vbmeta_algorithm="missing"
avb_vbmeta_system_algorithm="missing"
avb_boot_algorithm="missing"
avb_recovery_algorithm="missing"
phase3_vbmeta_digest="missing"
checker="$repo_root/tools/tb321fu/check_boot_chain.py"
if [[ ! -f "$phase3_dir/vbmeta.img" || ! -f "$phase3_dir/vbmeta_system.img" ]]; then
  fail_check "phase3_images" "missing"
elif python3 "$checker" --product-out "$phase3_product_images_dir" --avb-dir "$phase3_dir" --checks all \
    > "$output_dir/check_boot_chain_phase3.txt" 2>&1 &&
    rg -q 'SUMMARY failures=0 warnings=0' "$output_dir/check_boot_chain_phase3.txt"; then
  phase3_status="pass"
  record_check "phase3_boot_chain" "pass" "failures_0_warnings_0"
  sha256sum "$phase3_dir/vbmeta.img" "$phase3_dir/vbmeta_system.img" \
    > "$output_dir/phase3_avb.sha256"

  avbtool="$repo_root/out/host/linux-x86/bin/avbtool"
  if [[ ! -x "$avbtool" ]]; then
    avbtool="$repo_root/prebuilts/kernel-build-tools/linux-x86/bin/avbtool"
  fi
  if [[ -x "$avbtool" ]]; then
    declare -A avb_info_images=(
      [vbmeta]="$phase3_dir/vbmeta.img"
      [vbmeta_system]="$phase3_dir/vbmeta_system.img"
      [boot]="$phase3_product_images_dir/boot.img"
      [recovery]="$phase3_product_images_dir/recovery.img"
    )
    for avb_info_name in vbmeta vbmeta_system boot recovery; do
      avb_info_image="${avb_info_images[$avb_info_name]}"
      if [[ ! -f "$avb_info_image" ]]; then
        : > "$output_dir/${avb_info_name}_info.txt"
        fail_check "phase3_avb_info_${avb_info_name}" "image_missing"
      elif ! "$avbtool" info_image --image "$avb_info_image" \
          > "$output_dir/${avb_info_name}_info.txt" 2>&1; then
        fail_check "phase3_avb_info_${avb_info_name}" \
          "avbtool_info_image_failed"
      else
        record_check "phase3_avb_info_${avb_info_name}" "pass" \
          "$avb_info_image"
      fi
    done
    vbmeta_key_sha1="$(awk '/Public key \(sha1\):/{print $4; exit}' "$output_dir/vbmeta_info.txt")"
    vbmeta_system_key_sha1="$(awk '/Public key \(sha1\):/{print $4; exit}' "$output_dir/vbmeta_system_info.txt")"
    boot_image_key_sha1="$(awk '/Public key \(sha1\):/{print $4; exit}' "$output_dir/boot_info.txt")"
    recovery_image_key_sha1="$(awk '/Public key \(sha1\):/{print $4; exit}' "$output_dir/recovery_info.txt")"
    avb_vbmeta_algorithm="$(
      awk -F: '/^[[:space:]]*Algorithm:/ {
        sub(/^[^:]*:[[:space:]]*/, "")
        print
        exit
      }' "$output_dir/vbmeta_info.txt"
    )"
    avb_vbmeta_system_algorithm="$(
      awk -F: '/^[[:space:]]*Algorithm:/ {
        sub(/^[^:]*:[[:space:]]*/, "")
        print
        exit
      }' "$output_dir/vbmeta_system_info.txt"
    )"
    avb_boot_algorithm="$(
      awk -F: '/^[[:space:]]*Algorithm:/ {
        sub(/^[^:]*:[[:space:]]*/, "")
        print
        exit
      }' "$output_dir/boot_info.txt"
    )"
    avb_recovery_algorithm="$(
      awk -F: '/^[[:space:]]*Algorithm:/ {
        sub(/^[^:]*:[[:space:]]*/, "")
        print
        exit
      }' "$output_dir/recovery_info.txt"
    )"
    vbmeta_boot_chain_key_sha1="$(
      awk '
        /Chain Partition descriptor:/ { partition="" }
        /Partition Name:/ { partition=$3 }
        /Public key \(sha1\):/ && partition == "boot" { print $4; exit }
      ' "$output_dir/vbmeta_info.txt"
    )"
    vbmeta_recovery_chain_key_sha1="$(
      awk '
        /Chain Partition descriptor:/ { partition="" }
        /Partition Name:/ { partition=$3 }
        /Public key \(sha1\):/ && partition == "recovery" { print $4; exit }
      ' "$output_dir/vbmeta_info.txt"
    )"
    vbmeta_system_chain_key_sha1="$(
      awk '
        /Chain Partition descriptor:/ { partition="" }
        /Partition Name:/ { partition=$3 }
        /Public key \(sha1\):/ && partition == "vbmeta_system" { print $4; exit }
      ' "$output_dir/vbmeta_info.txt"
    )"
    avb_vbmeta_flags="$(awk '$1 == "Flags:" {print $2; exit}' "$output_dir/vbmeta_info.txt")"
    if [[ "$vbmeta_key_sha1" =~ ^[0-9a-f]{40}$ &&
          "$vbmeta_system_key_sha1" =~ ^[0-9a-f]{40}$ &&
          "$boot_image_key_sha1" =~ ^[0-9a-f]{40}$ &&
          "$recovery_image_key_sha1" =~ ^[0-9a-f]{40}$ &&
          "$vbmeta_boot_chain_key_sha1" == "$boot_image_key_sha1" &&
          "$vbmeta_recovery_chain_key_sha1" == "$recovery_image_key_sha1" &&
          "$vbmeta_system_chain_key_sha1" == "$vbmeta_system_key_sha1" ]]; then
      avb_public_key_sha1="$vbmeta_key_sha1"
      avb_system_public_key_sha1="$vbmeta_system_key_sha1"
      avb_boot_public_key_sha1="$boot_image_key_sha1"
      avb_recovery_public_key_sha1="$recovery_image_key_sha1"
      record_check "phase3_avb_key_coherence" "pass" \
        "top_${avb_public_key_sha1}_system_${avb_system_public_key_sha1}_boot_${avb_boot_public_key_sha1}_recovery_${avb_recovery_public_key_sha1}"
      public_avb_key_count=0
      for candidate_key_sha1 in \
        "$avb_public_key_sha1" \
        "$avb_system_public_key_sha1" \
        "$avb_boot_public_key_sha1" \
        "$avb_recovery_public_key_sha1"; do
        case "$candidate_key_sha1" in
          2597c218aae470a130f61162feaae70afd97f011|cdbb77177f731920bbe0a0f94f84d9038ae0617d)
            public_avb_key_count=$((public_avb_key_count + 1))
            ;;
        esac
      done
      if (( public_avb_key_count > 0 )); then
        if [[ "$profile" == "production" ]]; then
          fail_check "phase3_avb_signing_profile" \
            "public_aosp_avb_test_key_uses_${public_avb_key_count}_not_commercial_release_signing"
        else
          warn_check "phase3_avb_signing_profile" \
            "public_aosp_avb_test_key_uses_${public_avb_key_count}_not_commercial_release_signing"
        fi
      else
        record_check "phase3_avb_signing_profile" "pass" \
          "not_known_public_aosp_avb_test_key_pair"
      fi
      if [[ -n "$expected_avb_key_sha1" ]]; then
        if [[ "$avb_public_key_sha1" == "$expected_avb_key_sha1" ]]; then
          record_check "phase3_avb_top_key_attestation" "pass" "$avb_public_key_sha1"
        else
          fail_check "phase3_avb_top_key_attestation" "expected_${expected_avb_key_sha1}_got_${avb_public_key_sha1}"
        fi
      else
        if [[ "$profile" == "production" ]]; then
          fail_check "phase3_avb_top_key_attestation" \
            "expected_key_not_supplied_actual_${avb_public_key_sha1}"
        else
          warn_check "phase3_avb_top_key_attestation" \
            "expected_key_not_supplied_actual_${avb_public_key_sha1}"
        fi
      fi
      if [[ -n "$expected_avb_system_key_sha1" ]]; then
        if [[ "$avb_system_public_key_sha1" == "$expected_avb_system_key_sha1" ]]; then
          record_check "phase3_avb_system_key_attestation" "pass" "$avb_system_public_key_sha1"
        else
          fail_check "phase3_avb_system_key_attestation" \
            "expected_${expected_avb_system_key_sha1}_got_${avb_system_public_key_sha1}"
        fi
      else
        if [[ "$profile" == "production" ]]; then
          fail_check "phase3_avb_system_key_attestation" \
            "expected_key_not_supplied_actual_${avb_system_public_key_sha1}"
        else
          warn_check "phase3_avb_system_key_attestation" \
            "expected_key_not_supplied_actual_${avb_system_public_key_sha1}"
        fi
      fi
    else
      fail_check "phase3_avb_key_coherence" "missing_or_mismatch"
    fi
    if [[ -n "$target_files_vbmeta_algorithm" &&
          "$target_files_vbmeta_algorithm" != "missing" &&
          -n "$target_files_vbmeta_system_algorithm" &&
          "$target_files_vbmeta_system_algorithm" != "missing" &&
          -n "$target_files_boot_algorithm" &&
          "$target_files_boot_algorithm" != "missing" &&
          -n "$target_files_recovery_algorithm" &&
          "$target_files_recovery_algorithm" != "missing" &&
          -n "$avb_vbmeta_algorithm" &&
          "$avb_vbmeta_algorithm" != "missing" &&
          -n "$avb_vbmeta_system_algorithm" &&
          "$avb_vbmeta_system_algorithm" != "missing" &&
          -n "$avb_boot_algorithm" &&
          "$avb_boot_algorithm" != "missing" &&
          -n "$avb_recovery_algorithm" &&
          "$avb_recovery_algorithm" != "missing" &&
          "$target_files_vbmeta_algorithm" == "$avb_vbmeta_algorithm" &&
          "$target_files_vbmeta_system_algorithm" == \
            "$avb_vbmeta_system_algorithm" &&
          "$target_files_boot_algorithm" == "$avb_boot_algorithm" &&
          "$target_files_recovery_algorithm" == "$avb_recovery_algorithm" ]]; then
      record_check "target_files_phase3_avb_algorithms" "pass" \
        "top_${avb_vbmeta_algorithm}_system_${avb_vbmeta_system_algorithm}_boot_${avb_boot_algorithm}_recovery_${avb_recovery_algorithm}"
    else
      fail_check "target_files_phase3_avb_algorithms" \
        "misc_top_${target_files_vbmeta_algorithm}_system_${target_files_vbmeta_system_algorithm}_boot_${target_files_boot_algorithm}_recovery_${target_files_recovery_algorithm}_image_top_${avb_vbmeta_algorithm}_system_${avb_vbmeta_system_algorithm}_boot_${avb_boot_algorithm}_recovery_${avb_recovery_algorithm}"
    fi
    if [[ "$avb_vbmeta_flags" == "0" ]]; then
      record_check "phase3_avb_verification_state" "pass" "flags_0"
    elif [[ "$avb_vbmeta_flags" =~ ^[0-9]+$ ]]; then
      if [[ "$profile" == "production" ]]; then
        fail_check "phase3_avb_verification_state" \
          "verification_or_hashtree_disabled_flags_${avb_vbmeta_flags}"
      else
        warn_check "phase3_avb_verification_state" \
          "verification_or_hashtree_disabled_flags_${avb_vbmeta_flags}"
      fi
    else
      fail_check "phase3_avb_verification_state" "flags_missing"
    fi

    payload_verify_dir="$output_dir/phase3_payload_verify_inputs"
    payload_missing=()
    payload_names=(
      vbmeta
      vbmeta_system
      boot
      recovery
      dtbo
      init_boot
      vendor_boot
      odm
      vendor
      product
      system
      system_ext
      pvmfw
      system_dlkm
      vendor_dlkm
    )
    for name in "${payload_names[@]}"; do
      case "$name" in
        vbmeta|vbmeta_system)
          source_image="$phase3_dir/$name.img"
          ;;
        pvmfw)
          source_image="$stock_work_dir/pvmfw.img"
          ;;
        *)
          source_image="$phase3_product_images_dir/$name.img"
          ;;
      esac
      if [[ ! -f "$source_image" ]]; then
        payload_missing+=("$name")
      fi
    done
    if (( ${#payload_missing[@]} > 0 )); then
      phase3_payload_status="fail"
      fail_check "phase3_payload_verification" \
        "missing_$(IFS=_; printf '%s' "${payload_missing[*]}")"
    else
      mkdir -p "$payload_verify_dir"
      for name in "${payload_names[@]}"; do
        case "$name" in
          vbmeta|vbmeta_system)
            source_image="$phase3_dir/$name.img"
            ;;
          pvmfw)
            source_image="$stock_work_dir/pvmfw.img"
            ;;
          *)
            source_image="$phase3_product_images_dir/$name.img"
            ;;
        esac
        ln -s "$source_image" "$payload_verify_dir/$name.img"
      done
      if "$avbtool" verify_image \
          --image "$payload_verify_dir/vbmeta.img" \
          --follow_chain_partitions \
          > "$output_dir/phase3_payload_verify.txt" 2>&1; then
        phase3_payload_status="pass"
        record_check "phase3_payload_verification" "pass" \
          "signature_chain_hash_hashtree"
      else
        phase3_payload_status="fail"
        fail_check "phase3_payload_verification" "avbtool_verify_failed"
      fi
      if phase3_vbmeta_digest="$(
        "$avbtool" calculate_vbmeta_digest \
          --image "$payload_verify_dir/vbmeta.img" 2>/dev/null
      )" &&
         [[ "$phase3_vbmeta_digest" =~ ^[0-9a-f]{64}$ ]]; then
        if [[ "$target_files_vbmeta_digest" == "$phase3_vbmeta_digest" ]]; then
          record_check "target_files_phase3_vbmeta_digest" "pass" \
            "$phase3_vbmeta_digest"
        else
          fail_check "target_files_phase3_vbmeta_digest" \
            "target_${target_files_vbmeta_digest}_phase3_${phase3_vbmeta_digest}"
        fi
      else
        phase3_vbmeta_digest="invalid"
        fail_check "target_files_phase3_vbmeta_digest" \
          "calculation_failed"
      fi
    fi
  else
    fail_check "phase3_avbtool" "missing"
  fi
else
  phase3_status="fail"
  fail_check "phase3_boot_chain" "not_zero"
fi

ota_status="missing"
ota_target_files_coherence_status="missing"
if [[ ! -f "$ota_zip" ]]; then
  fail_check "ota_zip" "missing"
else
  ota_status="present"
  sha256sum "$ota_zip" > "$output_dir/ota.sha256"
  unzip -p "$ota_zip" META-INF/com/android/metadata \
    > "$output_dir/ota_metadata.txt" 2>/dev/null || true
  unzip -l "$ota_zip" > "$output_dir/ota_contents.txt" 2>&1 || true
  ota_post_build="$(awk -F= '$1 == "post-build" {sub(/^[^=]*=/, ""); print; exit}' "$output_dir/ota_metadata.txt")"
  if rg -q '^ota-type=AB$' "$output_dir/ota_metadata.txt" &&
     rg -q '^pre-device=kirby\|TB321FU$' "$output_dir/ota_metadata.txt" &&
     rg -q '^post-build=.*:user/release-keys$' \
       "$output_dir/ota_metadata.txt" &&
     rg -q '[[:space:]]payload\.bin$' "$output_dir/ota_contents.txt" &&
     rg -q '[[:space:]]payload_properties\.txt$' "$output_dir/ota_contents.txt"; then
    ota_status="pass"
    record_check "ota_identity" "pass" "kirby_tb321fu_user_ab"
    if [[ -n "$target_files_build_fingerprint" &&
          "$target_files_build_fingerprint" != "missing" &&
          "$ota_post_build" == "$target_files_build_fingerprint" ]]; then
      record_check "ota_product_fingerprint_coherence" "pass" "$ota_post_build"
    else
      fail_check "ota_product_fingerprint_coherence" \
        "ota_${ota_post_build:-missing}_target_files_${target_files_build_fingerprint:-missing}"
    fi
  else
    ota_status="fail"
    fail_check "ota_identity" "metadata_or_payload_mismatch"
  fi
  ota_signature_checker="$repo_root/out/host/linux-x86/bin/check_ota_package_signature"
  if [[ ! -f "$ota_certificate" ]]; then
    ota_status="fail"
    fail_check "ota_whole_and_payload_signature" "certificate_missing"
  elif [[ ! -x "$ota_signature_checker" ]]; then
    ota_status="fail"
    fail_check "ota_whole_and_payload_signature" "checker_missing"
  elif PATH="$repo_root/out/host/linux-x86/bin:$PATH" \
      "$ota_signature_checker" "$ota_certificate" "$ota_zip" \
      > "$output_dir/ota_signature_check.txt" 2>&1; then
    record_check "ota_whole_and_payload_signature" "pass" \
      "whole_file_and_ab_payload_verified"
  else
    ota_status="fail"
    fail_check "ota_whole_and_payload_signature" "checker_nonzero"
  fi
  ota_coherence_helper="$script_dir/tb321fu_ota_target_files_coherence.sh"
  if [[ ! -f "$target_files_zip" ]]; then
    ota_status="fail"
    ota_target_files_coherence_status="fail"
    fail_check "ota_target_files_coherence" "target_files_missing"
  elif [[ ! -x "$ota_coherence_helper" ]]; then
    ota_status="fail"
    ota_target_files_coherence_status="fail"
    fail_check "ota_target_files_coherence" "helper_missing"
  elif "$ota_coherence_helper" \
      --ota-zip "$ota_zip" \
      --target-files-zip "$target_files_zip" \
      --output-dir "$output_dir/ota_target_files_coherence" \
      > "$output_dir/ota_target_files_coherence.console.txt" 2>&1; then
    ota_target_files_coherence_status="pass"
    record_check "ota_target_files_coherence" "pass" \
      "exact_full_payload_partition_hashes_14"
  else
    ota_status="fail"
    ota_target_files_coherence_status="fail"
    fail_check "ota_target_files_coherence" "helper_nonzero"
  fi
fi

failure_count="${#failures[@]}"
warning_count="${#warnings[@]}"
failure_csv="none"
warning_csv="none"
if (( failure_count > 0 )); then
  failure_csv="$(IFS=,; printf '%s' "${failures[*]}")"
fi
if (( warning_count > 0 )); then
  warning_csv="$(IFS=,; printf '%s' "${warnings[*]}")"
fi

status="pass"
if [[ "$profile" == "production" ]]; then
  classification="tb321fu_user_build_host_gate_production_pass"
else
  classification="tb321fu_user_build_host_gate_development_pass"
fi
if (( failure_count > 0 )); then
  status="fail"
  classification="tb321fu_user_build_host_gate_${profile}_fail"
elif (( warning_count > 0 )); then
  classification="tb321fu_user_build_host_gate_${profile}_pass_with_warnings"
fi

{
  printf 'status=%s\n' "$status"
  printf 'classification=%s\n' "$classification"
  printf 'failure_count=%s\n' "$failure_count"
  printf 'failures=%s\n' "$failure_csv"
  printf 'warning_count=%s\n' "$warning_count"
  printf 'warnings=%s\n' "$warning_csv"
  printf 'checks_run=%s\n' "$checks_run"
  printf 'checks_passed=%s\n' "$checks_passed"
  printf 'profile=%s\n' "$profile"
  printf 'product_out=%s\n' "$product_out"
  printf 'phase3_product_images_dir=%s\n' "$phase3_product_images_dir"
  printf 'expected_vendor_spl=%s\n' "${expected_vendor_spl:-missing}"
  printf 'platform_cert_sha256=%s\n' "$platform_cert_sha256"
  printf 'platform_cert_attestation_required=%s\n' "$([[ -n "$expected_platform_cert_sha256" ]] && echo yes || echo no)"
  printf 'target_files_zip=%s\n' "$target_files_zip"
  printf 'target_files_status=%s\n' "$target_files_status"
  printf 'target_files_public_signing_ref_count=%s\n' "$target_files_public_signing_ref_count"
  printf 'target_files_actual_public_certificate_count=%s\n' "$target_files_actual_public_certificate_count"
  printf 'target_files_signing_artifact_count=%s\n' \
    "$target_files_signing_artifact_count"
  printf 'target_files_actual_container_certificate_count=%s\n' \
    "$target_files_actual_container_certificate_count"
  printf 'expected_container_certificate_manifest=%s\n' \
    "${expected_container_certificate_manifest:-missing}"
  printf 'aosp_container_certificate_denylist=%s\n' \
    "$aosp_container_certificate_denylist"
  printf 'aosp_container_certificate_denylist_status=%s\n' \
    "$aosp_container_certificate_denylist_status"
  printf 'aosp_container_certificate_denylist_count=%s\n' \
    "$aosp_container_certificate_denylist_count"
  printf 'aosp_container_certificate_source_mismatch_count=%s\n' \
    "$aosp_container_certificate_source_mismatch_count"
  printf 'trusted_presigned_container_certificates=%s\n' \
    "$trusted_presigned_container_certificates"
  printf 'trusted_presigned_container_certificate_status=%s\n' \
    "$trusted_presigned_container_certificate_status"
  printf 'trusted_presigned_container_certificate_count=%s\n' \
    "$trusted_presigned_container_certificate_count"
  printf 'aosp_apex_payload_key_denylist=%s\n' \
    "$aosp_apex_payload_key_denylist"
  printf 'aosp_apex_payload_key_denylist_status=%s\n' \
    "$aosp_apex_payload_key_denylist_status"
  printf 'aosp_apex_payload_key_denylist_count=%s\n' \
    "$aosp_apex_payload_key_denylist_count"
  printf 'target_files_known_public_apex_payload_key_count=%s\n' \
    "$target_files_known_public_apex_payload_key_count"
  printf 'target_files_signable_apex_payload_key_count=%s\n' \
    "$target_files_signable_apex_payload_key_count"
  printf 'target_files_signable_apex_unique_key_count=%s\n' \
    "$target_files_signable_apex_unique_key_count"
  printf 'target_files_apex_inventory_status=%s\n' \
    "$target_files_apex_inventory_status"
  printf 'expected_apex_payload_key_manifest=%s\n' "${expected_apex_payload_key_manifest:-missing}"
  printf 'target_files_otacert_status=%s\n' "$target_files_otacert_status"
  printf 'target_files_build_fingerprint=%s\n' \
    "$target_files_build_fingerprint"
  printf 'target_files_vbmeta_digest=%s\n' "$target_files_vbmeta_digest"
  printf 'target_files_vbmeta_algorithm=%s\n' \
    "$target_files_vbmeta_algorithm"
  printf 'target_files_vbmeta_system_algorithm=%s\n' \
    "$target_files_vbmeta_system_algorithm"
  printf 'target_files_boot_algorithm=%s\n' \
    "$target_files_boot_algorithm"
  printf 'target_files_recovery_algorithm=%s\n' \
    "$target_files_recovery_algorithm"
  printf 'phase3_status=%s\n' "$phase3_status"
  printf 'phase3_payload_status=%s\n' "$phase3_payload_status"
  printf 'avb_public_key_sha1=%s\n' "$avb_public_key_sha1"
  printf 'avb_system_public_key_sha1=%s\n' "$avb_system_public_key_sha1"
  printf 'avb_boot_public_key_sha1=%s\n' "$avb_boot_public_key_sha1"
  printf 'avb_recovery_public_key_sha1=%s\n' "$avb_recovery_public_key_sha1"
  printf 'avb_vbmeta_flags=%s\n' "$avb_vbmeta_flags"
  printf 'avb_vbmeta_algorithm=%s\n' "$avb_vbmeta_algorithm"
  printf 'avb_vbmeta_system_algorithm=%s\n' \
    "$avb_vbmeta_system_algorithm"
  printf 'avb_boot_algorithm=%s\n' "$avb_boot_algorithm"
  printf 'avb_recovery_algorithm=%s\n' "$avb_recovery_algorithm"
  printf 'phase3_vbmeta_digest=%s\n' "$phase3_vbmeta_digest"
  printf 'avb_top_key_attestation_required=%s\n' "$([[ -n "$expected_avb_key_sha1" ]] && echo yes || echo no)"
  printf 'avb_system_key_attestation_required=%s\n' "$([[ -n "$expected_avb_system_key_sha1" ]] && echo yes || echo no)"
  printf 'ota_status=%s\n' "$ota_status"
  printf 'ota_target_files_coherence_status=%s\n' \
    "$ota_target_files_coherence_status"
  printf 'ota_certificate=%s\n' "$ota_certificate"
  printf 'ota_certificate_sha256=%s\n' "$ota_certificate_sha256"
  printf 'expected_ota_cert_sha256=%s\n' \
    "${expected_ota_cert_sha256:-missing}"
  printf 'source_mutation=none\n'
  printf 'product_output_mutation=none\n'
  printf 'device_mutation=none\n'
  printf 'physical_operations=none\n'
} > "$output_dir/summary.env"

cat "$output_dir/summary.env"
(( failure_count == 0 ))
