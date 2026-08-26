#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_ota_recovery_signature_preflight.sh \
  --ota-zip PATH \
  --ota-certificate PATH \
  --recovery-otacerts PATH \
  --output-dir PATH \
  [--host-bin-dir PATH]

Verifies an Android A/B OTA with both the AOSP whole-package/payload checker
and Recovery's exact C++ FilePackage/verify_file implementation. Standard JAR
entry-signature tools such as keytool -jarfile are intentionally not used.
EOF
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
host_bin_dir="$repo_root/out/host/linux-x86/bin"
ota_zip=
ota_certificate=
recovery_otacerts=
output_dir=

while (($#)); do
  case "$1" in
    --ota-zip)
      ota_zip=${2:?missing value for --ota-zip}
      shift 2
      ;;
    --ota-certificate)
      ota_certificate=${2:?missing value for --ota-certificate}
      shift 2
      ;;
    --recovery-otacerts)
      recovery_otacerts=${2:?missing value for --recovery-otacerts}
      shift 2
      ;;
    --output-dir)
      output_dir=${2:?missing value for --output-dir}
      shift 2
      ;;
    --host-bin-dir)
      host_bin_dir=${2:?missing value for --host-bin-dir}
      shift 2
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

for value_name in ota_zip ota_certificate recovery_otacerts output_dir; do
  if [[ -z "${!value_name}" ]]; then
    printf 'missing required argument: %s\n' "$value_name" >&2
    usage >&2
    exit 2
  fi
done

for input_path in "$ota_zip" "$ota_certificate" "$recovery_otacerts"; do
  if [[ ! -f "$input_path" ]]; then
    printf 'missing input file: %s\n' "$input_path" >&2
    exit 2
  fi
done

aosp_checker="$host_bin_dir/check_ota_package_signature"
recovery_checker="$host_bin_dir/tb321fu_recovery_verify_package"
for executable in "$aosp_checker" "$recovery_checker"; do
  if [[ ! -x "$executable" ]]; then
    printf 'missing executable: %s\n' "$executable" >&2
    exit 2
  fi
done

if [[ -e "$output_dir" ]]; then
  printf 'refusing to overwrite output directory: %s\n' "$output_dir" >&2
  exit 2
fi
mkdir -p "$output_dir/certificates"

sha256sum "$ota_zip" > "$output_dir/ota.sha256"
sha256sum "$ota_certificate" > "$output_dir/ota_certificate_file.sha256"
sha256sum "$recovery_otacerts" > "$output_dir/recovery_otacerts.sha256"
openssl x509 -in "$ota_certificate" -outform DER |
  sha256sum > "$output_dir/ota_certificate_der.sha256"
openssl x509 -in "$ota_certificate" -noout -fingerprint -sha256 -subject \
  > "$output_dir/ota_certificate_identity.txt"

: > "$output_dir/recovery_certificates.psv"
printf '%s\n' 'entry|certificate_der_sha256|subject' \
  >> "$output_dir/recovery_certificates.psv"
while IFS= read -r entry; do
  [[ "$entry" == *.x509.pem ]] || continue
  safe_entry=${entry//\//_}
  extracted="$output_dir/certificates/$safe_entry"
  unzip -p "$recovery_otacerts" "$entry" > "$extracted"
  certificate_sha256="$(
    openssl x509 -in "$extracted" -outform DER | sha256sum | awk '{print $1}'
  )"
  certificate_subject="$(
    openssl x509 -in "$extracted" -noout -subject | sed 's/^subject=//'
  )"
  printf '%s|%s|%s\n' "$entry" "$certificate_sha256" "$certificate_subject" \
    >> "$output_dir/recovery_certificates.psv"
done < <(unzip -Z1 "$recovery_otacerts")

ota_certificate_der_sha256="$(awk '{print $1}' "$output_dir/ota_certificate_der.sha256")"
if ! awk -F'|' -v expected="$ota_certificate_der_sha256" \
    'NR > 1 && $2 == expected { found = 1 } END { exit !found }' \
    "$output_dir/recovery_certificates.psv"; then
  printf 'OTA certificate is absent from Recovery otacerts archive\n' >&2
  exit 1
fi

set +e
PATH="$host_bin_dir:$PATH" "$aosp_checker" "$ota_certificate" "$ota_zip" \
  > "$output_dir/aosp_ota_signature_check.txt" 2>&1
aosp_status=$?
"$recovery_checker" "$ota_zip" "$recovery_otacerts" \
  > "$output_dir/recovery_cpp_verify_file.txt" 2>&1
recovery_status=$?
set -e

aosp_markers=fail
if ((aosp_status == 0)) &&
   rg -q '^Whole package signature VERIFIED$' \
     "$output_dir/aosp_ota_signature_check.txt" &&
   rg -q '^Payload signatures VERIFIED$' \
     "$output_dir/aosp_ota_signature_check.txt"; then
  aosp_markers=pass
fi

recovery_markers=fail
if ((recovery_status == 0)) &&
   rg -q 'whole-file signature verified against (RSA|EC) key [0-9]+' \
     "$output_dir/recovery_cpp_verify_file.txt" &&
   rg -q '^verification_result=success$' \
     "$output_dir/recovery_cpp_verify_file.txt"; then
  recovery_markers=pass
fi

overall_status=fail
if [[ "$aosp_markers" == pass && "$recovery_markers" == pass ]]; then
  overall_status=pass
fi

cat > "$output_dir/summary.env" <<EOF
schema=tb321fu_ota_recovery_signature_preflight_v1
status=$overall_status
ota_zip=$ota_zip
ota_sha256=$(awk '{print $1}' "$output_dir/ota.sha256")
ota_certificate=$ota_certificate
ota_certificate_der_sha256=$ota_certificate_der_sha256
recovery_otacerts=$recovery_otacerts
recovery_otacerts_sha256=$(awk '{print $1}' "$output_dir/recovery_otacerts.sha256")
recovery_certificate_count=$(($(wc -l < "$output_dir/recovery_certificates.psv") - 1))
ota_certificate_present_in_recovery_otacerts=yes
aosp_checker=$aosp_checker
aosp_checker_exit=$aosp_status
aosp_whole_package_and_payload_markers=$aosp_markers
recovery_checker=$recovery_checker
recovery_checker_exit=$recovery_status
recovery_cpp_verify_file_markers=$recovery_markers
jar_entry_signature_tool_applicability=not_applicable_to_android_ota_whole_file_signature
EOF

sha256sum "$output_dir/summary.env" \
  "$output_dir/aosp_ota_signature_check.txt" \
  "$output_dir/recovery_cpp_verify_file.txt" \
  "$output_dir/recovery_certificates.psv" \
  > "$output_dir/evidence.sha256"

cat "$output_dir/summary.env"
if [[ "$overall_status" != pass ]]; then
  exit 1
fi
