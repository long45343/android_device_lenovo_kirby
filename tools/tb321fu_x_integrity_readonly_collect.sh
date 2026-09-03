#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_x_integrity_readonly_collect.sh --output-dir DIR [options]

Options:
  --serial SERIAL      Exact ADB serial. Default: HA2C5K1V.
  --package PACKAGE    X package name. Default: com.twitter.android.
  --output-dir DIR     New or empty host artifact directory (required).
  -h, --help           Show this help.

Collect a read-only X installation and ROM-integrity preflight. The collector
does not launch or stop X, enter credentials, read account databases, clear a
log buffer, change package/app-op/setting state, request ADB root, reboot,
flash, sideload, or write device storage. It streams installed APK splits to
the host only for hash, archive, manifest, and signing-certificate inspection.
The APK copies are proprietary diagnostic inputs and must not be committed or
redistributed.

This collector cannot reveal X's server-side Play Integrity verdict and cannot
close the human dialog/login gate by itself.
USAGE
}

serial="HA2C5K1V"
package_name="com.twitter.android"
output_dir=""

while (($#)); do
  case "$1" in
    --serial)
      serial="${2:?missing --serial value}"
      shift 2
      ;;
    --package)
      package_name="${2:?missing --package value}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing --output-dir value}"
      shift 2
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      echo "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$output_dir" ]]; then
  echo "--output-dir is required" >&2
  exit 2
fi
if [[ ! "$serial" =~ ^[A-Za-z0-9._:-]+$ ]]; then
  echo "--serial contains unsupported characters" >&2
  exit 2
fi
if [[ ! "$package_name" =~ ^[A-Za-z0-9_]+([.][A-Za-z0-9_]+)+$ ]]; then
  echo "--package is not a valid Android package name" >&2
  exit 2
fi
if [[ -e "$output_dir" ]] && find "$output_dir" -mindepth 1 -print -quit | rg -q '.'; then
  echo "--output-dir must be new or empty" >&2
  exit 2
fi

mkdir -p "$output_dir"
output_dir="$(realpath "$output_dir")"
mkdir -p "$output_dir/apks"

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
apksigner="$repo_root/out/host/linux-x86/bin/apksigner"
aapt2="$repo_root/out/host/linux-x86/bin/aapt2"
if [[ ! -x "$apksigner" ]]; then
  apksigner="$repo_root/prebuilts/sdk/tools/linux/bin/apksigner"
fi
if [[ ! -x "$aapt2" ]]; then
  aapt2="$repo_root/prebuilts/sdk/tools/linux/bin/aapt2"
fi
if [[ ! -x "$apksigner" || ! -x "$aapt2" ]]; then
  printf 'status=not_ready\nreason=missing_host_apk_tools\n' > "$output_dir/summary.env"
  echo "required host apksigner/aapt2 not found" >&2
  exit 3
fi

adb_cmd=(/usr/bin/adb -s "$serial")

adb_state="$("${adb_cmd[@]}" get-state 2>/dev/null || true)"
printf '%s\n' "$adb_state" > "$output_dir/adb_state.txt"
if [[ "$adb_state" != "device" ]]; then
  cat > "$output_dir/summary.env" <<EOF
status=not_ready
classification=x_integrity_readonly_preflight_not_ready
reason=adb_state_not_device
serial=$serial
adb_state=${adb_state:-missing}
device_mutation=none
EOF
  echo "X integrity preflight not ready: adb state is '${adb_state:-missing}'" >&2
  exit 10
fi

device_shell() {
  "${adb_cmd[@]}" shell "$1" 2>/dev/null | tr -d '\r'
}

device_shell '
printf "serial=%s\n" "$(getprop ro.boot.serialno)"
printf "model=%s\n" "$(getprop ro.product.model)"
printf "device=%s\n" "$(getprop ro.product.device)"
printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "build_type=%s\n" "$(getprop ro.build.type)"
printf "build_tags=%s\n" "$(getprop ro.build.tags)"
printf "debuggable=%s\n" "$(getprop ro.debuggable)"
printf "secure=%s\n" "$(getprop ro.secure)"
printf "shell_uid=%s\n" "$(id -u)"
printf "selinux=%s\n" "$(getenforce)"
printf "crypto_state=%s\n" "$(getprop ro.crypto.state)"
printf "verified_boot_state=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "vbmeta_device_state=%s\n" "$(getprop ro.boot.vbmeta.device_state)"
printf "flash_locked=%s\n" "$(getprop ro.boot.flash.locked)"
printf "sdk=%s\n" "$(getprop ro.build.version.sdk)"
printf "release=%s\n" "$(getprop ro.build.version.release)"
printf "fingerprint=%s\n" "$(getprop ro.build.fingerprint)"
printf "lineage_version=%s\n" "$(getprop ro.lineage.version)"
printf "remote_provisioning_hostname=%s\n" "$(getprop remote_provisioning.hostname)"
printf "remote_provisioning_enable_rkpd=%s\n" "$(getprop remote_provisioning.enable_rkpd)"
printf "remote_provisioning_tee_rkp_only=%s\n" "$(getprop remote_provisioning.tee.rkp_only)"
printf "setup_complete=%s\n" "$(settings get secure user_setup_complete 2>/dev/null)"
' > "$output_dir/runtime_identity.env"

actual_serial="$(sed -n 's/^serial=//p' "$output_dir/runtime_identity.env")"
actual_model="$(sed -n 's/^model=//p' "$output_dir/runtime_identity.env")"
actual_device="$(sed -n 's/^device=//p' "$output_dir/runtime_identity.env")"
actual_lineage_version="$(sed -n 's/^lineage_version=//p' "$output_dir/runtime_identity.env")"
if [[ "$actual_serial" != "$serial" || "$actual_model" != "TB321FU" ||
      ( "$actual_device" != "TB321FU" && "$actual_device" != "kirby" ) ||
      "$actual_lineage_version" != *-kirby ]]; then
  cat > "$output_dir/summary.env" <<EOF
status=fail
classification=x_integrity_readonly_preflight_identity_fail
reason=target_identity_mismatch
expected_serial=$serial
actual_serial=${actual_serial:-missing}
actual_model=${actual_model:-missing}
actual_device=${actual_device:-missing}
actual_lineage_version=${actual_lineage_version:-missing}
device_mutation=none
EOF
  echo "target identity mismatch" >&2
  exit 11
fi

"${adb_cmd[@]}" shell dumpsys package "$package_name" 2>/dev/null \
  | tr -d '\r' > "$output_dir/package_dump.txt"
device_shell "cmd package list packages -i '$package_name'" \
  > "$output_dir/package_installer.txt"
device_shell "pm list packages -f -U '$package_name'" \
  > "$output_dir/package_path_uid.txt"
device_shell '
for p in com.google.android.gms com.android.vending com.google.android.gsf com.android.rkpdapp; do
  printf "package=%s " "$p"
  dumpsys package "$p" 2>/dev/null | sed -n "s/^[[:space:]]*versionName=/versionName=/p" | head -n 1
done
' > "$output_dir/google_package_versions.txt"
device_shell '
service list 2>/dev/null | grep -Ei "remotelyprovisioned|remote.?provision|keymint" || true
' > "$output_dir/rkp_keymint_services.txt"

mapfile -t remote_apks < <(
  device_shell "pm path '$package_name'" \
    | sed -n 's/^package://p'
)
if ((${#remote_apks[@]} == 0)); then
  cat > "$output_dir/summary.env" <<EOF
status=not_ready
classification=x_integrity_readonly_preflight_not_ready
reason=package_not_installed
serial=$serial
package=$package_name
device_mutation=none
EOF
  echo "$package_name is not installed" >&2
  exit 12
fi

printf '%s\n' "${remote_apks[@]}" > "$output_dir/device_apk_paths.txt"
: > "$output_dir/apk_manifest.tsv"
: > "$output_dir/apksigner_all.txt"
: > "$output_dir/aapt2_badging_all.txt"
: > "$output_dir/integrity_library_markers.txt"

failures=()
apk_index=0
for remote_apk in "${remote_apks[@]}"; do
  apk_index=$((apk_index + 1))
  if [[ ! "$remote_apk" =~ ^/data/app/[^[:space:]]+[.]apk$ ]]; then
    failures+=("unexpected_remote_apk_path_${apk_index}")
    continue
  fi

  remote_basename="$(basename "$remote_apk")"
  local_apk="$output_dir/apks/$(printf '%02d' "$apk_index")_${remote_basename}"
  if ! "${adb_cmd[@]}" exec-out cat "$remote_apk" > "$local_apk"; then
    failures+=("apk_stream_failed_${apk_index}")
    continue
  fi
  if ! unzip -tq "$local_apk" >/dev/null 2>&1; then
    failures+=("apk_archive_invalid_${apk_index}")
    continue
  fi

  apk_size="$(stat -c %s "$local_apk")"
  apk_sha256="$(sha256sum "$local_apk" | awk '{print $1}')"
  printf '%s\t%s\t%s\t%s\n' \
    "$apk_index" "$apk_sha256" "$apk_size" "$remote_apk" \
    >> "$output_dir/apk_manifest.tsv"

  {
    printf 'apk_index=%s file=%s\n' "$apk_index" "$(basename "$local_apk")"
    if ! "$apksigner" verify --verbose --print-certs "$local_apk"; then
      failures+=("apksigner_verify_failed_${apk_index}")
    fi
  } >> "$output_dir/apksigner_all.txt" 2>&1

  {
    printf 'apk_index=%s file=%s\n' "$apk_index" "$(basename "$local_apk")"
    if ! "$aapt2" dump badging "$local_apk"; then
      failures+=("aapt2_badging_failed_${apk_index}")
    fi
  } >> "$output_dir/aapt2_badging_all.txt" 2>&1

  {
    printf 'apk_index=%s file=%s\n' "$apk_index" "$(basename "$local_apk")"
    unzip -Z1 "$local_apk" 2>/dev/null \
      | rg -i 'integrity|playcore|play.*protection' || true
    unzip -p "$local_apk" '*.dex' 2>/dev/null \
      | strings \
      | rg -a -i 'com/google/android/play/core/integrity|StandardIntegrity|IntegrityManager|PlayAutomaticIntegrityProtection' \
      | sort -u || true
  } >> "$output_dir/integrity_library_markers.txt"
done

signer_sha256_count="$(
  sed -n 's/^Signer #[0-9][0-9]* certificate SHA-256 digest: //p' \
    "$output_dir/apksigner_all.txt" | sort -u | sed '/^$/d' | wc -l
)"
verified_apk_count="$(rg -c '^Verifies$' "$output_dir/apksigner_all.txt" || true)"
verified_apk_count="${verified_apk_count:-0}"
pulled_apk_count="$(find "$output_dir/apks" -maxdepth 1 -type f -name '*.apk' | wc -l)"

if [[ "$pulled_apk_count" != "${#remote_apks[@]}" ]]; then
  failures+=("pulled_apk_count_expected_${#remote_apks[@]}_got_${pulled_apk_count}")
fi
if [[ "$verified_apk_count" != "${#remote_apks[@]}" ]]; then
  failures+=("verified_apk_count_expected_${#remote_apks[@]}_got_${verified_apk_count}")
fi
if [[ "$signer_sha256_count" != "1" ]]; then
  failures+=("signer_sha256_unique_count_expected_1_got_${signer_sha256_count}")
fi

rg -n -i \
  'installerPackageName=|initiatingPackageName=|originatingPackageName=|packageSource=|versionCode=|versionName=|firstInstallTime=|lastUpdateTime=|signingInfo=|Signing KeySets:|flags=|privateFlags=' \
  "$output_dir/package_dump.txt" > "$output_dir/package_focus.txt" || true

status=pass
classification=x_integrity_readonly_preflight_collected
failure_reason=none
if ((${#failures[@]})); then
  status=fail
  classification=x_integrity_readonly_preflight_fail
  failure_reason="$(IFS=,; echo "${failures[*]}")"
fi

cat > "$output_dir/summary.env" <<EOF
status=$status
classification=$classification
failure_reason=$failure_reason
serial=$serial
package=$package_name
device_apk_count=${#remote_apks[@]}
pulled_apk_count=$pulled_apk_count
verified_apk_count=$verified_apk_count
signer_sha256_unique_count=$signer_sha256_count
package_launch=none
package_stop=none
package_install_or_uninstall=none
package_data_access=none
credential_or_account_access=none
logcat_read=none
device_mutation=none
server_side_integrity_verdict=not_observable
human_dialog_gate=pending
human_login_gate=pending
EOF

find "$output_dir" -type f ! -name 'evidence_sha256.txt' -print0 \
  | sort -z \
  | xargs -0 sha256sum > "$output_dir/evidence_sha256.txt"

printf '%s\n' "$classification"
if [[ "$status" != "pass" ]]; then
  exit 20
fi
