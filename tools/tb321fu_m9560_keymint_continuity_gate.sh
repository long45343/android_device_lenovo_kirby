#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_m9560_keymint_continuity_gate.sh \
    [--serial HA2C5K1V] \
    [--expected-build-type user|userdebug] \
    [--expected-adb-mode nonroot|root] \
    [--duration-seconds N] \
    [--interval-seconds N] \
    [--artifact-dir DIR]

Run the read-only M9.560 KeyMint/Keystore2 continuity gate. The duration must
be at least 90 seconds so the observation crosses the old approximately
61-second Keystore2 abort interval.

This helper never runs adb root/unroot, setprop, logcat clear, reboot, flash,
sideload, input, package-manager mutation, or a userdata/metadata operation.
USAGE
}

serial="HA2C5K1V"
expected_build_type="user"
expected_adb_mode="nonroot"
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
if [[ ! "$duration_seconds" =~ ^[0-9]+$ ]] || (( duration_seconds < 90 )); then
  echo "--duration-seconds must be an integer >= 90" >&2
  exit 2
fi
if [[ ! "$interval_seconds" =~ ^[0-9]+$ ]] || (( interval_seconds < 1 )); then
  echo "--interval-seconds must be an integer >= 1" >&2
  exit 2
fi

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/m9560_authorized_keymint_continuity_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$artifact_dir"

summary_file="${artifact_dir}/summary.env"
preflight_file="${artifact_dir}/preflight.txt"
services_before_file="${artifact_dir}/services_before.txt"
services_after_file="${artifact_dir}/services_after.txt"
samples_file="${artifact_dir}/continuity_samples.tsv"
logcat_file="${artifact_dir}/focused_window_logcat.txt"
logcat_pid=""

cleanup() {
  if [[ -n "$logcat_pid" ]] && kill -0 "$logcat_pid" 2>/dev/null; then
    kill "$logcat_pid" 2>/dev/null || true
    wait "$logcat_pid" 2>/dev/null || true
  fi
}
trap cleanup EXIT

trim_cr() {
  tr -d '\r'
}

adb_scoped() {
  adb -s "$serial" "$@"
}

device_prop() {
  adb_scoped shell getprop "$1" | trim_cr
}

service_snapshot() {
  local output_file="$1"
  {
    printf 'keymint_default='
    adb_scoped shell service check \
      android.hardware.security.keymint.IKeyMintDevice/default 2>&1 | trim_cr
    printf 'keymint_strongbox='
    adb_scoped shell service check \
      android.hardware.security.keymint.IKeyMintDevice/strongbox 2>&1 | trim_cr
    printf 'security_maintenance='
    adb_scoped shell service check android.security.maintenance 2>&1 | trim_cr
    printf 'gatekeeper_default='
    adb_scoped shell service check \
      android.hardware.gatekeeper.IGatekeeper/default 2>&1 | trim_cr
  } >"$output_file"
}

write_terminal_summary() {
  local classification="$1"
  local failure_count="$2"
  local failure_reasons="$3"
  {
    printf 'classification=%s\n' "$classification"
    printf 'serial=%s\n' "$serial"
    printf 'expected_build_type=%s\n' "$expected_build_type"
    printf 'expected_adb_mode=%s\n' "$expected_adb_mode"
    printf 'duration_seconds=%s\n' "$duration_seconds"
    printf 'interval_seconds=%s\n' "$interval_seconds"
    printf 'device_mutation=no\n'
    printf 'failure_count=%s\n' "$failure_count"
    printf 'failure_reasons=%s\n' "$failure_reasons"
  } >"$summary_file"
}

state="$(adb_scoped get-state 2>&1 || true)"
if [[ "$state" != "device" ]]; then
  printf 'adb_state=%s\n' "$state" >"$preflight_file"
  write_terminal_summary \
    "m9560_keymint_continuity_not_ready" \
    "1" \
    "adb_state_not_authorized_device"
  echo "M9.560 continuity gate not ready: scoped ADB state is '$state'" >&2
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
gatekeeper_level="$(device_prop vendor.gatekeeper.is_security_level_spu)"
boot_id_before="$(adb_scoped shell cat /proc/sys/kernel/random/boot_id | trim_cr)"

{
  printf 'adb_state=device\n'
  printf 'uid_line=%s\n' "$uid_line"
  printf 'build_type=%s\n' "$build_type"
  printf 'debuggable=%s\n' "$debuggable"
  printf 'adb_secure=%s\n' "$adb_secure"
  printf 'boot_completed=%s\n' "$boot_completed"
  printf 'slot_suffix=%s\n' "$slot_suffix"
  printf 'selinux_state=%s\n' "$selinux_state"
  printf 'gatekeeper_security_level_spu=%s\n' "$gatekeeper_level"
  printf 'boot_id_before=%s\n' "$boot_id_before"
  for service_name in \
    vendor.keymint-qti \
    vendor.keymint-spu-qti \
    vendor.gatekeeper_default \
    keystore2; do
    printf 'init_svc_%s=%s\n' \
      "${service_name//./_}" \
      "$(device_prop "init.svc.${service_name}")"
  done
} >"$preflight_file"

preflight_failures=()
case "$expected_adb_mode" in
  nonroot)
    [[ "$uid_line" == uid=2000* ]] ||
      preflight_failures+=("adb_shell_not_nonroot")
    ;;
  root)
    [[ "$uid_line" == uid=0* ]] ||
      preflight_failures+=("adb_shell_not_root")
    ;;
esac
[[ "$build_type" == "$expected_build_type" ]] ||
  preflight_failures+=("build_type")
[[ "$debuggable" == "0" ]] ||
  preflight_failures+=("ro_debuggable")
[[ "$adb_secure" == "1" ]] ||
  preflight_failures+=("ro_adb_secure")
[[ "$boot_completed" == "1" ]] ||
  preflight_failures+=("boot_completed")
[[ "$slot_suffix" == "_a" ]] ||
  preflight_failures+=("slot_suffix")
[[ "$selinux_state" == "Enforcing" ]] ||
  preflight_failures+=("selinux")
[[ "$gatekeeper_level" == "0" ]] ||
  preflight_failures+=("gatekeeper_security_level")

for service_name in \
  vendor.keymint-qti \
  vendor.keymint-spu-qti \
  vendor.gatekeeper_default \
  keystore2; do
  service_state="$(device_prop "init.svc.${service_name}")"
  [[ "$service_state" == "running" ]] ||
    preflight_failures+=("init_svc_${service_name//./_}")
done

service_snapshot "$services_before_file"
for service_label in \
  keymint_default \
  keymint_strongbox \
  security_maintenance \
  gatekeeper_default; do
  rg -q "^${service_label}=Service .*: found$" "$services_before_file" ||
    preflight_failures+=("binder_${service_label}")
done

if (( ${#preflight_failures[@]} > 0 )); then
  preflight_failure_reasons="$(IFS=,; echo "${preflight_failures[*]}")"
  write_terminal_summary \
    "m9560_keymint_continuity_preflight_fail" \
    "${#preflight_failures[@]}" \
    "$preflight_failure_reasons"
  echo "M9.560 continuity preflight failed: $preflight_failure_reasons" >&2
  echo "artifact=$artifact_dir" >&2
  exit 1
fi

timeout --signal=TERM "$((duration_seconds + 20))" \
  adb -s "$serial" logcat -b all -v epoch -T 1 >"$logcat_file" 2>&1 &
logcat_pid="$!"

printf '%s\n' \
  $'elapsed_seconds\tadb_state\tboot_id\tkeymint_pid\tkeymint_spu_pid\tgatekeeper_pid\tkeystore2_pid\tboot_completed\tselinux' \
  >"$samples_file"

sample_start_epoch="$(date +%s)"
while :; do
  sample_now_epoch="$(date +%s)"
  elapsed="$((sample_now_epoch - sample_start_epoch))"
  if sample_payload="$(adb_scoped shell \
    'printf "boot_id="; cat /proc/sys/kernel/random/boot_id; printf "keymint_pid="; pidof android.hardware.security.keymint-service-qti || true; printf "\nkeymint_spu_pid="; pidof android.hardware.security.keymint-service-spu-qti || true; printf "\ngatekeeper_pid="; pidof android.hardware.gatekeeper-service-qti || true; printf "\nkeystore2_pid="; pidof keystore2 || true; printf "\nboot_completed="; getprop sys.boot_completed; printf "\nselinux="; getenforce' \
    2>/dev/null | trim_cr)"; then
    sample_boot_id="$(printf '%s\n' "$sample_payload" | sed -n 's/^boot_id=//p')"
    sample_keymint_pid="$(printf '%s\n' "$sample_payload" | sed -n 's/^keymint_pid=//p')"
    sample_keymint_spu_pid="$(printf '%s\n' "$sample_payload" | sed -n 's/^keymint_spu_pid=//p')"
    sample_gatekeeper_pid="$(printf '%s\n' "$sample_payload" | sed -n 's/^gatekeeper_pid=//p')"
    sample_keystore2_pid="$(printf '%s\n' "$sample_payload" | sed -n 's/^keystore2_pid=//p')"
    sample_boot_completed="$(printf '%s\n' "$sample_payload" | sed -n 's/^boot_completed=//p')"
    sample_selinux="$(printf '%s\n' "$sample_payload" | sed -n 's/^selinux=//p')"
    printf '%s\tdevice\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$elapsed" \
      "$sample_boot_id" \
      "$sample_keymint_pid" \
      "$sample_keymint_spu_pid" \
      "$sample_gatekeeper_pid" \
      "$sample_keystore2_pid" \
      "$sample_boot_completed" \
      "$sample_selinux" >>"$samples_file"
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

service_snapshot "$services_after_file"

sample_count="$(awk 'NR > 1 {count++} END {print count + 0}' "$samples_file")"
adb_unavailable_count="$(awk -F '\t' 'NR > 1 && $2 != "device" {count++} END {print count + 0}' "$samples_file")"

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

boot_id_unique_count="$(unique_nonempty_field_count 3)"
keymint_pid_unique_count="$(unique_nonempty_field_count 4)"
keymint_spu_pid_unique_count="$(unique_nonempty_field_count 5)"
gatekeeper_pid_unique_count="$(unique_nonempty_field_count 6)"
keystore2_pid_unique_count="$(unique_nonempty_field_count 7)"
bad_boot_completed_count="$(awk -F '\t' 'NR > 1 && $8 != "1" {count++} END {print count + 0}' "$samples_file")"
bad_selinux_count="$(awk -F '\t' 'NR > 1 && $9 != "Enforcing" {count++} END {print count + 0}' "$samples_file")"

focused_pattern='keystore2.*(fatal|panic|sigabrt|abort)|vendor[ ._-]*keymint.*(fatal|panic|sigabrt|abort)|critical.*keystore2|different policy|accounts_ce.*(fail|denied)|fscrypt.*(fail|error)|rebooting.*(recovery|bootloader)'
focused_log_count="$(tail -n +2 "$logcat_file" | rg -i -c "$focused_pattern" || true)"
focused_log_count="${focused_log_count:-0}"

post_binder_failure_count=0
for service_label in \
  keymint_default \
  keymint_strongbox \
  security_maintenance \
  gatekeeper_default; do
  if ! rg -q "^${service_label}=Service .*: found$" "$services_after_file"; then
    post_binder_failure_count="$((post_binder_failure_count + 1))"
  fi
done

failures=()
(( sample_count >= 19 )) ||
  failures+=("sample_count")
(( adb_unavailable_count == 0 )) ||
  failures+=("adb_continuity")
(( boot_id_unique_count == 1 )) ||
  failures+=("boot_id_continuity")
(( keymint_pid_unique_count == 1 )) ||
  failures+=("keymint_pid_continuity")
(( keymint_spu_pid_unique_count == 1 )) ||
  failures+=("keymint_spu_pid_continuity")
(( gatekeeper_pid_unique_count == 1 )) ||
  failures+=("gatekeeper_pid_continuity")
(( keystore2_pid_unique_count == 1 )) ||
  failures+=("keystore2_pid_continuity")
(( bad_boot_completed_count == 0 )) ||
  failures+=("boot_completed_continuity")
(( bad_selinux_count == 0 )) ||
  failures+=("selinux_continuity")
(( post_binder_failure_count == 0 )) ||
  failures+=("post_binder_services")
(( focused_log_count == 0 )) ||
  failures+=("focused_fatal_log")

if (( ${#failures[@]} == 0 )); then
  classification="m9560_keymint_keystore_continuity_90s_pass"
  failure_reasons="none"
else
  classification="m9560_keymint_keystore_continuity_fail"
  failure_reasons="$(IFS=,; echo "${failures[*]}")"
fi

{
  printf 'classification=%s\n' "$classification"
  printf 'serial=%s\n' "$serial"
  printf 'expected_build_type=%s\n' "$expected_build_type"
  printf 'expected_adb_mode=%s\n' "$expected_adb_mode"
  printf 'actual_build_type=%s\n' "$build_type"
  printf 'debuggable=%s\n' "$debuggable"
  printf 'adb_secure=%s\n' "$adb_secure"
  printf 'duration_seconds=%s\n' "$duration_seconds"
  printf 'interval_seconds=%s\n' "$interval_seconds"
  printf 'sample_count=%s\n' "$sample_count"
  printf 'adb_unavailable_count=%s\n' "$adb_unavailable_count"
  printf 'boot_id_unique_count=%s\n' "$boot_id_unique_count"
  printf 'keymint_pid_unique_count=%s\n' "$keymint_pid_unique_count"
  printf 'keymint_spu_pid_unique_count=%s\n' "$keymint_spu_pid_unique_count"
  printf 'gatekeeper_pid_unique_count=%s\n' "$gatekeeper_pid_unique_count"
  printf 'keystore2_pid_unique_count=%s\n' "$keystore2_pid_unique_count"
  printf 'bad_boot_completed_count=%s\n' "$bad_boot_completed_count"
  printf 'bad_selinux_count=%s\n' "$bad_selinux_count"
  printf 'post_binder_failure_count=%s\n' "$post_binder_failure_count"
  printf 'focused_fatal_log_count=%s\n' "$focused_log_count"
  printf 'gatekeeper_security_level_spu=%s\n' "$gatekeeper_level"
  printf 'selinux=%s\n' "$selinux_state"
  printf 'slot_suffix=%s\n' "$slot_suffix"
  case "$expected_adb_mode" in
    nonroot) printf 'adb_uid=2000\n' ;;
    root) printf 'adb_uid=0\n' ;;
  esac
  printf 'device_mutation=no\n'
  printf 'failure_count=%s\n' "${#failures[@]}"
  printf 'failure_reasons=%s\n' "$failure_reasons"
} >"$summary_file"

echo "classification=$classification"
echo "artifact=$artifact_dir"
if (( ${#failures[@]} > 0 )); then
  exit 1
fi
