#!/usr/bin/env bash
set -Eeuo pipefail

umask 077

usage() {
  cat <<'EOF'
Usage:
  tb321fu_generate_signing_keys.sh \
    --target-files ZIP \
    --output-dir DIR \
    [--subject X509_SUBJECT] \
    [--expected-apex-count COUNT] \
    [--dry-run]

Required:
  --target-files ZIP
      Coherent TB321FU target-files archive. META/apexkeys.txt is used to
      discover every non-PRESIGNED APEX that needs a distinct payload key.
  --output-dir DIR
      New output directory outside the Android source tree. It must not exist.

Options:
  --subject X509_SUBJECT
      X.509 subject for package, OTA, and APEX-container certificates.
      Default:
        /C=JP/O=Private LineageOS/OU=TB321FU/CN=TB321FU Release
  --expected-apex-count COUNT
      Fail if the number of signable APEXes differs. Default: 34.
  --dry-run
      Validate inputs and print the planned inventory without generating keys.
  -h, --help
      Show this help.

The generated operational private keys are intentionally unencrypted so AOSP
signing and AVB tools can consume them noninteractively. The output directory
and all private files are mode 0700/0600. Keep the directory on encrypted
storage, never commit it, and make at least two independent encrypted backups.

The script is fail-closed and atomic:
  * an existing output path is never accepted or overwritten;
  * generation occurs in a private sibling staging directory;
  * the final directory appears only after all key and uniqueness checks pass;
  * no adb, fastboot, build, flash, sideload, or device operation is performed.
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 2
}

target_files=""
output_dir=""
certificate_subject="/C=JP/O=Private LineageOS/OU=TB321FU/CN=TB321FU Release"
expected_apex_count=34
dry_run="no"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target-files)
      target_files="${2:?missing --target-files value}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing --output-dir value}"
      shift 2
      ;;
    --subject)
      certificate_subject="${2:?missing --subject value}"
      shift 2
      ;;
    --expected-apex-count)
      expected_apex_count="${2:?missing --expected-apex-count value}"
      shift 2
      ;;
    --dry-run)
      dry_run="yes"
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

if [[ -z "$target_files" || -z "$output_dir" ]]; then
  die "--target-files and --output-dir are required"
fi
if [[ ! "$expected_apex_count" =~ ^[1-9][0-9]*$ ]]; then
  die "--expected-apex-count must be a positive integer"
fi
if [[ "$certificate_subject" != /* ]]; then
  die "--subject must use OpenSSL slash notation beginning with /"
fi
if [[ "$certificate_subject" == *$'\n'* ||
      "$certificate_subject" == *$'\r'* ]]; then
  die "--subject must be a single line"
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
avbtool="$repo_root/out/host/linux-x86/bin/avbtool"

for tool_name in awk mkfifo mktemp openssl realpath sed sha256sum sort tee unzip; do
  command -v "$tool_name" >/dev/null 2>&1 ||
    die "required host tool is missing: $tool_name"
done
if [[ ! -x "$avbtool" ]]; then
  die "built host avbtool is missing: $avbtool"
fi

target_files="$(realpath -e "$target_files")"
output_dir="$(realpath -m "$output_dir")"
output_parent="$(dirname "$output_dir")"

if [[ ! -f "$target_files" ]]; then
  die "--target-files is not a regular file: $target_files"
fi
if [[ ! -d "$output_parent" ]]; then
  die "output parent must already exist: $output_parent"
fi
if [[ -e "$output_dir" || -L "$output_dir" ]]; then
  die "--output-dir must not already exist: $output_dir"
fi
case "$output_dir/" in
  "$repo_root/"*)
    die "--output-dir must be outside the Android source tree"
    ;;
esac
if [[ "$output_dir" =~ [[:space:]] ||
      "$output_dir" == *"*"* ||
      "$output_dir" == *"?"* ||
      "$output_dir" == *"["* ]]; then
  die "--output-dir cannot contain whitespace or glob characters"
fi

if ! apex_metadata="$(unzip -p "$target_files" META/apexkeys.txt)"; then
  die "cannot read META/apexkeys.txt from target-files"
fi
if [[ -z "$apex_metadata" ]]; then
  die "META/apexkeys.txt is empty"
fi

mapfile -t raw_apex_names < <(
  printf '%s\n' "$apex_metadata" |
    sed -n '/private_key="PRESIGNED"/!s/^name="\([^"]*\)".*/\1/p'
)
non_presigned_metadata_count="$(
  printf '%s\n' "$apex_metadata" |
    awk '/^name="/ && index($0, "private_key=\"PRESIGNED\"") == 0 {
      count++
    } END {
      print count + 0
    }'
)"
presigned_apex_count="$(
  printf '%s\n' "$apex_metadata" |
    awk '/^name="/ && index($0, "private_key=\"PRESIGNED\"") != 0 {
      count++
    } END {
      print count + 0
    }'
)"

if (( ${#raw_apex_names[@]} != non_presigned_metadata_count )); then
  die "failed to parse every non-PRESIGNED APEX metadata row"
fi
if (( ${#raw_apex_names[@]} != expected_apex_count )); then
  die "expected $expected_apex_count signable APEXes, found ${#raw_apex_names[@]}"
fi

declare -A seen_apex_names=()
for apex_name in "${raw_apex_names[@]}"; do
  if [[ ! "$apex_name" =~ ^[A-Za-z0-9._-]+[.]apex$ ]]; then
    die "unsafe or malformed APEX name: $apex_name"
  fi
  if [[ -n "${seen_apex_names[$apex_name]:-}" ]]; then
    die "duplicate signable APEX name: $apex_name"
  fi
  seen_apex_names["$apex_name"]=1
done
mapfile -t apex_names < <(
  printf '%s\n' "${raw_apex_names[@]}" | LC_ALL=C sort
)

package_key_names=(
  releasekey
  platform
  shared
  media
  networkstack
  bluetooth
  nfc
  sdk_sandbox
  apex-container
)
avb_key_names=(
  kirby-vbmeta
  kirby-boot
  kirby-recovery
  kirby-vbmeta-system
)

printf 'target_files=%s\n' "$target_files"
printf 'output_dir=%s\n' "$output_dir"
printf 'package_key_count=%s\n' "${#package_key_names[@]}"
printf 'avb_key_count=%s\n' "${#avb_key_names[@]}"
printf 'signable_apex_count=%s\n' "${#apex_names[@]}"
printf 'presigned_apex_count=%s\n' "$presigned_apex_count"
printf 'total_private_key_count=%s\n' \
  "$(( ${#package_key_names[@]} + ${#avb_key_names[@]} + ${#apex_names[@]} ))"

if [[ "$dry_run" == "yes" ]]; then
  printf 'dry_run=pass\n'
  printf '%s\n' "${apex_names[@]}"
  exit 0
fi

staging_dir=""
cleanup() {
  if [[ -n "$staging_dir" && -d "$staging_dir" ]]; then
    staging_parent="$(dirname "$staging_dir")"
    staging_name="$(basename "$staging_dir")"
    if [[ "$staging_parent" == "$output_parent" &&
          "$staging_name" == .tb321fu-signing-keys.* ]]; then
      chmod -R u+rwX -- "$staging_dir" 2>/dev/null || true
      rm -rf -- "$staging_dir"
    else
      printf 'Refusing to remove unexpected staging directory: %s\n' \
        "$staging_dir" >&2
    fi
  fi
}
trap cleanup EXIT

staging_dir="$(
  mktemp -d "$output_parent/.tb321fu-signing-keys.XXXXXXXX"
)"
chmod 700 "$staging_dir"
mkdir -m 700 \
  "$staging_dir/package" \
  "$staging_dir/avb" \
  "$staging_dir/apex-payload" \
  "$staging_dir/public" \
  "$staging_dir/config"

generate_package_key() {
  local key_name="$1"
  local key_prefix="$staging_dir/package/$key_name"
  local key_fifo="$staging_dir/.${key_name}.key.fifo"
  local cert_pid

  mkfifo -m 600 "$key_fifo"
  openssl req \
    -new \
    -x509 \
    -sha256 \
    -days 10000 \
    -subj "$certificate_subject" \
    -key "$key_fifo" \
    -out "$key_prefix.x509.pem" &
  cert_pid=$!

  if ! openssl genpkey \
      -quiet \
      -algorithm RSA \
      -pkeyopt rsa_keygen_bits:2048 |
      tee "$key_fifo" |
      openssl pkcs8 \
        -topk8 \
        -inform PEM \
        -outform DER \
        -nocrypt \
        -out "$key_prefix.pk8"; then
    wait "$cert_pid" 2>/dev/null || true
    rm -f -- "$key_fifo"
    return 1
  fi
  if ! wait "$cert_pid"; then
    rm -f -- "$key_fifo"
    return 1
  fi
  rm -f -- "$key_fifo"
}

printf 'Generating package, OTA, and APEX-container keys...\n'
for key_name in "${package_key_names[@]}"; do
  printf '  %s\n' "$key_name"
  generate_package_key "$key_name"
done

printf 'Generating AVB keys...\n'
for key_name in "${avb_key_names[@]}"; do
  printf '  %s\n' "$key_name"
  openssl genpkey \
    -quiet \
    -algorithm RSA \
    -pkeyopt rsa_keygen_bits:4096 \
    -out "$staging_dir/avb/$key_name.pem"
  "$avbtool" extract_public_key \
    --key "$staging_dir/avb/$key_name.pem" \
    --output "$staging_dir/avb/$key_name.avbpubkey"
done

printf 'Generating distinct APEX payload keys...\n'
for apex_name in "${apex_names[@]}"; do
  apex_stem="${apex_name%.apex}"
  printf '  %s\n' "$apex_name"
  openssl genpkey \
    -quiet \
    -algorithm RSA \
    -pkeyopt rsa_keygen_bits:4096 \
    -out "$staging_dir/apex-payload/$apex_stem.pem"
  "$avbtool" extract_public_key \
    --key "$staging_dir/apex-payload/$apex_stem.pem" \
    --output "$staging_dir/apex-payload/$apex_stem.avbpubkey"
done

: > "$staging_dir/public/package-certificates.sha256"
for key_name in "${package_key_names[@]}"; do
  key_prefix="$staging_dir/package/$key_name"
  openssl pkcs8 \
    -inform DER \
    -in "$key_prefix.pk8" \
    -nocrypt \
    -out /dev/null
  openssl x509 \
    -in "$key_prefix.x509.pem" \
    -noout \
    -checkend 0 >/dev/null

  private_public_hash="$(
    openssl pkcs8 -inform DER -in "$key_prefix.pk8" -nocrypt |
      openssl pkey -pubout -outform DER |
      sha256sum |
      awk '{print $1}'
  )"
  certificate_public_hash="$(
    openssl x509 -in "$key_prefix.x509.pem" -pubkey -noout |
      openssl pkey -pubin -outform DER |
      sha256sum |
      awk '{print $1}'
  )"
  if [[ "$private_public_hash" != "$certificate_public_hash" ]]; then
    die "package private key and certificate do not match: $key_name"
  fi

  certificate_der_hash="$(
    openssl x509 -in "$key_prefix.x509.pem" -outform DER |
      sha256sum |
      awk '{print $1}'
  )"
  printf '%s  %s.x509.pem\n' \
    "$certificate_der_hash" "$key_name" \
    >> "$staging_dir/public/package-certificates.sha256"
done

: > "$staging_dir/public/avb-public-keys.sha256"
for key_name in "${avb_key_names[@]}"; do
  openssl pkey \
    -in "$staging_dir/avb/$key_name.pem" \
    -check \
    -noout >/dev/null
  public_hash="$(
    sha256sum "$staging_dir/avb/$key_name.avbpubkey" |
      awk '{print $1}'
  )"
  printf '%s  %s.avbpubkey\n' \
    "$public_hash" "$key_name" \
    >> "$staging_dir/public/avb-public-keys.sha256"
done

: > "$staging_dir/public/apex-payload-public-keys.sha256"
for apex_name in "${apex_names[@]}"; do
  apex_stem="${apex_name%.apex}"
  openssl pkey \
    -in "$staging_dir/apex-payload/$apex_stem.pem" \
    -check \
    -noout >/dev/null
  public_hash="$(
    sha256sum "$staging_dir/apex-payload/$apex_stem.avbpubkey" |
      awk '{print $1}'
  )"
  printf '%s  %s\n' \
    "$public_hash" "$apex_name" \
    >> "$staging_dir/public/apex-payload-public-keys.sha256"
done

package_unique_count="$(
  awk '{seen[tolower($1)] = 1} END {
    for (hash in seen) {
      count++
    }
    print count + 0
  }' "$staging_dir/public/package-certificates.sha256"
)"
avb_unique_count="$(
  awk '{seen[tolower($1)] = 1} END {
    for (hash in seen) {
      count++
    }
    print count + 0
  }' "$staging_dir/public/avb-public-keys.sha256"
)"
apex_unique_count="$(
  awk '{seen[tolower($1)] = 1} END {
    for (hash in seen) {
      count++
    }
    print count + 0
  }' "$staging_dir/public/apex-payload-public-keys.sha256"
)"

if (( package_unique_count != ${#package_key_names[@]} )); then
  die "package certificate public keys are not unique"
fi
if (( avb_unique_count != ${#avb_key_names[@]} )); then
  die "AVB public keys are not unique"
fi
if (( apex_unique_count != ${#apex_names[@]} )); then
  die "APEX payload public keys are not unique"
fi

printf '%s\n' "${apex_names[@]}" \
  > "$staging_dir/public/signable-apexes.txt"

target_files_sha256="$(sha256sum "$target_files" | awk '{print $1}')"
cat > "$staging_dir/public/generation-summary.env" <<EOF
status=pass
classification=tb321fu_private_signing_key_generation_pass
target_files=$target_files
target_files_sha256=$target_files_sha256
output_dir=$output_dir
package_key_count=${#package_key_names[@]}
package_unique_public_key_count=$package_unique_count
avb_key_count=${#avb_key_names[@]}
avb_unique_public_key_count=$avb_unique_count
signable_apex_count=${#apex_names[@]}
apex_unique_public_key_count=$apex_unique_count
presigned_apex_count=$presigned_apex_count
total_private_key_count=$(( ${#package_key_names[@]} + ${#avb_key_names[@]} + ${#apex_names[@]} ))
package_private_key_encryption=none
private_keys_committed=no
device_operation=none
EOF

cat > "$staging_dir/config/kirby-avb.mk" <<EOF
# Generated by tb321fu_generate_signing_keys.sh.
# Copy to vendor/lineage-priv/keys/kirby-avb.mk.
# Do not commit the copied file or any private key material.

TB321FU_AVB_SIGNING_PROFILE := production
TB321FU_AVB_PRIVATE_CONFIG_LOADED := true

TB321FU_AVB_TOP_LEVEL_KEY_PATH := vendor/lineage-priv/keys/avb/kirby-vbmeta.pem
TB321FU_AVB_TOP_LEVEL_ALGORITHM := SHA256_RSA4096

TB321FU_AVB_BOOT_KEY_PATH := vendor/lineage-priv/keys/avb/kirby-boot.pem
TB321FU_AVB_BOOT_ALGORITHM := SHA256_RSA4096

TB321FU_AVB_RECOVERY_KEY_PATH := vendor/lineage-priv/keys/avb/kirby-recovery.pem
TB321FU_AVB_RECOVERY_ALGORITHM := SHA256_RSA4096

TB321FU_AVB_SYSTEM_KEY_PATH := vendor/lineage-priv/keys/avb/kirby-vbmeta-system.pem
TB321FU_AVB_SYSTEM_ALGORITHM := SHA256_RSA4096
EOF

cat > "$staging_dir/README.txt" <<EOF
TB321FU private signing keys

This directory contains long-lived private release keys.
It is intentionally outside the Android source tree and must never be committed.

package/
  APK, OTA, and APEX-container PKCS#8 keys and X.509 certificates.
  releasekey is also the OTA signing identity.

avb/
  Four distinct RSA-4096 TB321FU AVB keys and extracted public keys.

apex-payload/
  One distinct RSA-4096 AVB payload key for each signable APEX.

public/
  Public-key/certificate digests and the generation summary. These files may
  be copied into a separate release attestation record.

config/kirby-avb.mk
  Non-secret, Soong-compatible integration configuration. Create this symlink:
    vendor/lineage-priv/keys/avb -> $output_dir/avb
  Then copy the configuration to:
    vendor/lineage-priv/keys/kirby-avb.mk
  The configuration deliberately uses source-tree-relative paths because Soong
  rejects absolute key paths outside the Android source tree.

The operational private keys are unencrypted and mode 0600. Keep this directory
on encrypted storage. Create at least two independent encrypted backups before
using the keys for a build that must remain update-compatible.
EOF

find "$staging_dir" -type d -exec chmod 700 {} +
find "$staging_dir" -type f -exec chmod 600 {} +
find "$staging_dir/package" -type f -name '*.x509.pem' -exec chmod 644 {} +
find "$staging_dir/avb" -type f -name '*.avbpubkey' -exec chmod 644 {} +
find "$staging_dir/apex-payload" \
  -type f -name '*.avbpubkey' -exec chmod 644 {} +
find "$staging_dir/public" -type f -exec chmod 644 {} +
chmod 644 "$staging_dir/config/kirby-avb.mk" "$staging_dir/README.txt"

mv -- "$staging_dir" "$output_dir"
staging_dir=""

printf 'status=pass\n'
printf 'generated_key_root=%s\n' "$output_dir"
printf 'avb_config=%s\n' "$output_dir/config/kirby-avb.mk"
printf 'public_attestation_dir=%s\n' "$output_dir/public"
printf '%s\n' \
  'IMPORTANT: create two independent encrypted backups before first use.'
