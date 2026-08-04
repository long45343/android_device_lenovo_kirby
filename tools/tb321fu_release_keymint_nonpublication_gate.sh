#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_release_keymint_nonpublication_gate.sh \
    [--serial HA2C5K1V] \
    [--expected-build-type userdebug] \
    [--expected-adb-mode nonroot|root] \
    [--expected-slot a|b] \
    [--duration-seconds N] \
    [--interval-seconds N] \
    [--artifact-dir DIR]

Validate the release configuration in which normal TEE KeyMint remains
available but unsupported SPU StrongBox KeyMint/RKP is not published. The
duration must be at least 90 seconds to cross the old SPU abort interval.

The helper creates one temporary TEE key, signs/verifies with it, and deletes
it. It does not root/unroot ADB, clear logs, reboot, flash, sideload, touch the
UI, or modify userdata/metadata outside that temporary Keystore entry.
USAGE
}

serial="HA2C5K1V"
expected_build_type="userdebug"
expected_adb_mode="nonroot"
expected_slot="b"
duration_seconds=95
interval_seconds=5
artifact_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --expected-build-type)
      expected_build_type="${2:?missing value for --expected-build-type}"
      shift 2
      ;;
    --expected-adb-mode)
      expected_adb_mode="${2:?missing value for --expected-adb-mode}"
      shift 2
      ;;
    --expected-slot)
      expected_slot="${2:?missing value for --expected-slot}"
      shift 2
      ;;
    --duration-seconds)
      duration_seconds="${2:?missing value for --duration-seconds}"
      shift 2
      ;;
    --interval-seconds)
      interval_seconds="${2:?missing value for --interval-seconds}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ ! "$serial" =~ ^[A-Za-z0-9._:-]+$ ]]; then
  echo "invalid serial: $serial" >&2
  exit 2
fi
if [[ "$expected_build_type" != "user" && "$expected_build_type" != "userdebug" ]]; then
  echo "--expected-build-type must be user or userdebug" >&2
  exit 2
fi
if [[ "$expected_adb_mode" != "nonroot" && "$expected_adb_mode" != "root" ]]; then
  echo "--expected-adb-mode must be nonroot or root" >&2
  exit 2
fi
if [[ "$expected_slot" != "a" && "$expected_slot" != "b" ]]; then
  echo "--expected-slot must be a or b" >&2
  exit 2
fi
if [[ ! "$duration_seconds" =~ ^[0-9]+$ ]] || (( duration_seconds < 90 )); then
  echo "--duration-seconds must be an integer >= 90" >&2
  exit 2
fi
if [[ ! "$interval_seconds" =~ ^[0-9]+$ ]] || (( interval_seconds < 1 )); then
  echo "--interval-seconds must be an integer >= 1" >&2
  exit 2
fi

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/m9629_release_keymint_nonpublication_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$artifact_dir"

summary_file="${artifact_dir}/summary.env"
preflight_file="${artifact_dir}/preflight.txt"
services_before_file="${artifact_dir}/services_before.txt"
services_after_file="${artifact_dir}/services_after.txt"
samples_file="${artifact_dir}/continuity_samples.tsv"
tee_operation_file="${artifact_dir}/tee_key_operation.txt"
logcat_file="${artifact_dir}/focused_window_logcat.txt"
crash_buffer_file="${artifact_dir}/current_boot_crash_buffer.txt"
logcat_pid=""
key_name="tb321fu_release_tee_probe_$$"
key_cleanup_needed="no"

adb_scoped() {
  adb -s "$serial" "$@"
}

trim_cr() {
  tr -d '\r'
}

device_prop() {
  adb_scoped shell getprop "$1" | trim_cr
}

cleanup() {
  if [[ -n "$logcat_pid" ]] && kill -0 "$logcat_pid" 2>/dev/null; then
    kill "$logcat_pid" 2>/dev/null || true
    wait "$logcat_pid" 2>/dev/null || true
  fi
  if [[ "$key_cleanup_needed" == "yes" ]]; then
    adb_scoped shell keystore_cli_v2 delete --name="$key_name" \
      >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

write_terminal_summary() {
  local classification="$1"
  local failure_count="$2"
  local failure_reasons="$3"
  {
    printf 'classification=%s\n' "$classification"
    printf 'serial=%s\n' "$serial"
    printf 'expected_build_type=%s\n' "$expected_build_type"
    printf 'expected_adb_mode=%s\n' "$expected_adb_mode"
    printf 'expected_slot=%s\n' "$expected_slot"
    printf 'expected_strongbox=absent\n'
    printf 'duration_seconds=%s\n' "$duration_seconds"
    printf 'interval_seconds=%s\n' "$interval_seconds"
    printf 'temporary_tee_key_mutation=yes_deleted_on_exit\n'
    printf 'other_device_mutation=no\n'
    printf 'failure_count=%s\n' "$failure_count"
    printf 'failure_reasons=%s\n' "$failure_reasons"
  } >"$summary_file"
}

state="$(adb_scoped get-state 2>&1 || true)"
if [[ "$state" != "device" ]]; then
  printf 'adb_state=%s\n' "$state" >"$preflight_file"
  write_terminal_summary \
    "m9629_release_keymint_nonpublication_not_ready" \
    "1" \
    "adb_state_not_authorized_device"
  echo "M9.629 gate not ready: scoped ADB state is '$state'" >&2
  echo "artifact=$artifact_dir" >&2
  exit 10
fi

uid_line="$(adb_scoped shell id | trim_cr)"
build_type="$(device_prop ro.build.type)"
debuggable="$(device_prop ro.debuggable)"
adb_secure="$(device_prop ro.adb.secure)"
boot_completed="$(device_prop sys.boot_completed)"
slot_suffix="$(device_prop ro.boot.slot_suffix)"
selinux_state="$(adb_scoped shell getenforce | trim_cr)"
boot_id_before="$(adb_scoped shell cat /proc/sys/kernel/random/boot_id | trim_cr)"
strongbox_feature="$(
  adb_scoped shell pm has-feature android.hardware.strongbox_keystore |
    trim_cr || true
)"

adb_scoped shell service list | trim_cr >"$services_before_file"

{
  printf 'adb_state=device\n'
  printf 'uid_line=%s\n' "$uid_line"
  printf 'build_type=%s\n' "$build_type"
  printf 'debuggable=%s\n' "$debuggable"
  printf 'adb_secure=%s\n' "$adb_secure"
  printf 'boot_completed=%s\n' "$boot_completed"
  printf 'slot_suffix=%s\n' "$slot_suffix"
  printf 'selinux_state=%s\n' "$selinux_state"
  printf 'boot_id_before=%s\n' "$boot_id_before"
  printf 'strongbox_feature=%s\n' "$strongbox_feature"
  printf 'tee_keymint_pid=%s\n' "$(adb_scoped shell pidof android.hardware.security.keymint-service-qti | trim_cr || true)"
  printf 'spu_keymint_pid=%s\n' "$(adb_scoped shell pidof android.hardware.security.keymint-service-spu-qti | trim_cr || true)"
  printf 'gatekeeper_pid=%s\n' "$(adb_scoped shell pidof android.hardware.gatekeeper-service-qti | trim_cr || true)"
  printf 'keystore2_pid=%s\n' "$(adb_scoped shell pidof keystore2 | trim_cr || true)"
} >"$preflight_file"

preflight_failures=()
case "$expected_adb_mode" in
  nonroot)
    [[ "$uid_line" == uid=2000* ]] || preflight_failures+=("adb_shell_not_nonroot")
    ;;
  root)
    [[ "$uid_line" == uid=0* ]] || preflight_failures+=("adb_shell_not_root")
    ;;
esac
[[ "$build_type" == "$expected_build_type" ]] || preflight_failures+=("build_type")
[[ "$debuggable" == "0" ]] || preflight_failures+=("ro_debuggable")
[[ "$adb_secure" == "1" ]] || preflight_failures+=("ro_adb_secure")
[[ "$boot_completed" == "1" ]] || preflight_failures+=("boot_completed")
[[ "$slot_suffix" == "_${expected_slot}" ]] || preflight_failures+=("slot_suffix")
[[ "$selinux_state" == "Enforcing" ]] || preflight_failures+=("selinux")
[[ "$strongbox_feature" == "false" ]] || preflight_failures+=("strongbox_feature")

for service_pattern in \
  'android.hardware.security.keymint.IKeyMintDevice/default:' \
  'android.hardware.security.keymint.IRemotelyProvisionedComponent/default:' \
  'android.hardware.security.secureclock.ISecureClock/default:' \
  'android.hardware.security.sharedsecret.ISharedSecret/default:'; do
  rg -Fq "$service_pattern" "$services_before_file" || \
    preflight_failures+=("missing_${service_pattern%%:*}")
done
if rg -q 'android\.hardware\.security\.keymint\..*/strongbox:' "$services_before_file"; then
  preflight_failures+=("strongbox_binder_published")
fi
strongbox_binary_check="skipped_nonroot_dac"
if [[ "$expected_adb_mode" == "root" ]]; then
  if adb_scoped shell test ! -e /vendor/bin/hw/android.hardware.security.keymint-service-spu-qti; then
    strongbox_binary_check="absent"
  else
    strongbox_binary_check="present"
    preflight_failures+=("strongbox_binary_installed")
  fi
fi
adb_scoped shell test ! -e /vendor/etc/init/android.hardware.security.keymint-service-spu-qti.rc || \
  preflight_failures+=("strongbox_init_rc_installed")

tee_key_operation() {
  adb_scoped shell keystore_cli_v2 delete --name="$key_name" >/dev/null 2>&1 || true
  key_cleanup_needed="yes"
  adb_scoped shell keystore_cli_v2 generate --name="$key_name" --seclevel=tee
  adb_scoped shell keystore_cli_v2 exists --name="$key_name"
  adb_scoped shell keystore_cli_v2 sign-verify --name="$key_name"
  adb_scoped shell keystore_cli_v2 delete --name="$key_name"
  key_cleanup_needed="no"
}

if ! tee_key_operation >"$tee_operation_file" 2>&1; then
  preflight_failures+=("tee_key_operation")
fi
rg -q '^GenerateKey: success$' "$tee_operation_file" || preflight_failures+=("tee_generate_result")
rg -q '^DoesKeyExists: yes$' "$tee_operation_file" || preflight_failures+=("tee_exists_result")
rg -q '^Verify: OK$' "$tee_operation_file" || preflight_failures+=("tee_verify_result")
rg -q '^Successfully deleted key\.$' "$tee_operation_file" || preflight_failures+=("tee_delete_result")

if (( ${#preflight_failures[@]} > 0 )); then
  failure_reasons="$(IFS=,; echo "${preflight_failures[*]}")"
  write_terminal_summary \
    "m9629_release_keymint_nonpublication_preflight_fail" \
    "${#preflight_failures[@]}" \
    "$failure_reasons"
  echo "M9.629 preflight failed: $failure_reasons" >&2
  echo "artifact=$artifact_dir" >&2
  exit 1
fi

start_epoch="$(date +%s)"
adb -s "$serial" logcat -b all -v epoch -T "${start_epoch}.000" \
  >"$logcat_file" 2>&1 &
logcat_pid="$!"

printf '%s\n' \
  $'elapsed_seconds\tadb_state\tboot_id\ttee_keymint_pid\tspu_keymint_pid\tgatekeeper_pid\tkeystore2_pid\tboot_completed\tselinux' \
  >"$samples_file"

sample_start_epoch="$(date +%s)"
while :; do
  now_epoch="$(date +%s)"
  elapsed="$((now_epoch - sample_start_epoch))"
  if payload="$(adb_scoped shell \
    'printf "boot_id="; cat /proc/sys/kernel/random/boot_id; printf "tee_keymint_pid="; pidof android.hardware.security.keymint-service-qti || true; printf "\nspu_keymint_pid="; pidof android.hardware.security.keymint-service-spu-qti || true; printf "\ngatekeeper_pid="; pidof android.hardware.gatekeeper-service-qti || true; printf "\nkeystore2_pid="; pidof keystore2 || true; printf "\nboot_completed="; getprop sys.boot_completed; printf "\nselinux="; getenforce' \
    2>/dev/null | trim_cr)"; then
    printf '%s\tdevice\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$elapsed" \
      "$(printf '%s\n' "$payload" | sed -n 's/^boot_id=//p')" \
      "$(printf '%s\n' "$payload" | sed -n 's/^tee_keymint_pid=//p')" \
      "$(printf '%s\n' "$payload" | sed -n 's/^spu_keymint_pid=//p')" \
      "$(printf '%s\n' "$payload" | sed -n 's/^gatekeeper_pid=//p')" \
      "$(printf '%s\n' "$payload" | sed -n 's/^keystore2_pid=//p')" \
      "$(printf '%s\n' "$payload" | sed -n 's/^boot_completed=//p')" \
      "$(printf '%s\n' "$payload" | sed -n 's/^selinux=//p')" \
      >>"$samples_file"
  else
    printf '%s\tunavailable\tmissing\tmissing\tmissing\tmissing\tmissing\tmissing\tmissing\n' \
      "$elapsed" >>"$samples_file"
  fi

  (( elapsed >= duration_seconds )) && break
  remaining="$((duration_seconds - elapsed))"
  sleep_for="$interval_seconds"
  (( remaining < sleep_for )) && sleep_for="$remaining"
  sleep "$sleep_for"
done

if kill -0 "$logcat_pid" 2>/dev/null; then
  kill "$logcat_pid" 2>/dev/null || true
fi
wait "$logcat_pid" 2>/dev/null || true
logcat_pid=""

adb_scoped shell service list | trim_cr >"$services_after_file"
device_boot_epoch="$(adb_scoped shell 'now=$(date +%s); up=$(cut -d. -f1 /proc/uptime); echo $((now - up - 5))' | trim_cr)"
adb_scoped shell logcat -b crash -d -v epoch -T "${device_boot_epoch}.000" \
  >"$crash_buffer_file" 2>&1

unique_nonempty_field_count() {
  local field_number="$1"
  awk -F '\t' -v field_number="$field_number" \
    'NR > 1 && $field_number != "" && $field_number != "missing" {
       values[$field_number] = 1
     }
     END {
       for (value in values) count++
       print count + 0
     }' "$samples_file"
}

sample_count="$(awk 'NR > 1 {count++} END {print count + 0}' "$samples_file")"
adb_unavailable_count="$(awk -F '\t' 'NR > 1 && $2 != "device" {count++} END {print count + 0}' "$samples_file")"
boot_id_unique_count="$(unique_nonempty_field_count 3)"
tee_keymint_pid_unique_count="$(unique_nonempty_field_count 4)"
spu_keymint_pid_nonempty_count="$(awk -F '\t' 'NR > 1 && $5 != "" && $5 != "missing" {count++} END {print count + 0}' "$samples_file")"
gatekeeper_pid_unique_count="$(unique_nonempty_field_count 6)"
keystore2_pid_unique_count="$(unique_nonempty_field_count 7)"
bad_boot_completed_count="$(awk -F '\t' 'NR > 1 && $8 != "1" {count++} END {print count + 0}' "$samples_file")"
bad_selinux_count="$(awk -F '\t' 'NR > 1 && $9 != "Enforcing" {count++} END {print count + 0}' "$samples_file")"
strongbox_service_after_count="$(rg -c 'android\.hardware\.security\.keymint\..*/strongbox:' "$services_after_file" || true)"
strongbox_service_after_count="${strongbox_service_after_count:-0}"
focused_pattern='keymint-service-spu-qti|SB KM is unavailable|keystore2.*(fatal|panic|sigabrt|abort)|keymint.*(fatal|panic|sigabrt|abort)'
focused_window_fatal_count="$(rg -i -c "$focused_pattern" "$logcat_file" || true)"
focused_window_fatal_count="${focused_window_fatal_count:-0}"
current_boot_crash_count="$(rg -i -c "$focused_pattern" "$crash_buffer_file" || true)"
current_boot_crash_count="${current_boot_crash_count:-0}"

failures=()
(( sample_count >= 19 )) || failures+=("sample_count")
(( adb_unavailable_count == 0 )) || failures+=("adb_continuity")
(( boot_id_unique_count == 1 )) || failures+=("boot_id_continuity")
(( tee_keymint_pid_unique_count == 1 )) || failures+=("tee_keymint_pid_continuity")
(( spu_keymint_pid_nonempty_count == 0 )) || failures+=("spu_keymint_pid_present")
(( gatekeeper_pid_unique_count == 1 )) || failures+=("gatekeeper_pid_continuity")
(( keystore2_pid_unique_count == 1 )) || failures+=("keystore2_pid_continuity")
(( bad_boot_completed_count == 0 )) || failures+=("boot_completed_continuity")
(( bad_selinux_count == 0 )) || failures+=("selinux_continuity")
(( strongbox_service_after_count == 0 )) || failures+=("strongbox_service_after")
(( focused_window_fatal_count == 0 )) || failures+=("focused_window_fatal")
(( current_boot_crash_count == 0 )) || failures+=("current_boot_keymint_crash")

if (( ${#failures[@]} == 0 )); then
  classification="m9629_release_keymint_nonpublication_90s_pass"
  failure_reasons="none"
else
  classification="m9629_release_keymint_nonpublication_fail"
  failure_reasons="$(IFS=,; echo "${failures[*]}")"
fi

{
  printf 'classification=%s\n' "$classification"
  printf 'serial=%s\n' "$serial"
  printf 'expected_build_type=%s\n' "$expected_build_type"
  printf 'expected_adb_mode=%s\n' "$expected_adb_mode"
  printf 'expected_slot=%s\n' "$expected_slot"
  printf 'expected_strongbox=absent\n'
  printf 'actual_build_type=%s\n' "$build_type"
  printf 'debuggable=%s\n' "$debuggable"
  printf 'adb_secure=%s\n' "$adb_secure"
  printf 'strongbox_feature=%s\n' "$strongbox_feature"
  printf 'strongbox_binary_check=%s\n' "$strongbox_binary_check"
  printf 'duration_seconds=%s\n' "$duration_seconds"
  printf 'interval_seconds=%s\n' "$interval_seconds"
  printf 'sample_count=%s\n' "$sample_count"
  printf 'adb_unavailable_count=%s\n' "$adb_unavailable_count"
  printf 'boot_id_unique_count=%s\n' "$boot_id_unique_count"
  printf 'tee_keymint_pid_unique_count=%s\n' "$tee_keymint_pid_unique_count"
  printf 'spu_keymint_pid_nonempty_count=%s\n' "$spu_keymint_pid_nonempty_count"
  printf 'gatekeeper_pid_unique_count=%s\n' "$gatekeeper_pid_unique_count"
  printf 'keystore2_pid_unique_count=%s\n' "$keystore2_pid_unique_count"
  printf 'bad_boot_completed_count=%s\n' "$bad_boot_completed_count"
  printf 'bad_selinux_count=%s\n' "$bad_selinux_count"
  printf 'strongbox_service_after_count=%s\n' "$strongbox_service_after_count"
  printf 'focused_window_fatal_count=%s\n' "$focused_window_fatal_count"
  printf 'current_boot_crash_count=%s\n' "$current_boot_crash_count"
  printf 'slot_suffix=%s\n' "$slot_suffix"
  printf 'selinux=%s\n' "$selinux_state"
  printf 'temporary_tee_key_mutation=yes_deleted\n'
  printf 'other_device_mutation=no\n'
  printf 'failure_count=%s\n' "${#failures[@]}"
  printf 'failure_reasons=%s\n' "$failure_reasons"
} >"$summary_file"

echo "classification=$classification"
echo "artifact=$artifact_dir"
if (( ${#failures[@]} > 0 )); then
  exit 1
fi
