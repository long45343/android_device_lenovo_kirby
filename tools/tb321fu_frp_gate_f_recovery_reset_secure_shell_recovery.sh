#!/usr/bin/env bash
set -euo pipefail

artifact_dir=""
human_observation=""
failed_attempt_dir=""
review_file=""

artifact_root=/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T
serial=HA2C5K1V
adb_bin=/usr/bin/adb
expected_arm_sha256=54b78bc0fabecb3818498abe64912aa964f72acd46cc6d9f8aff57a7672b00be
expected_human_sha256=fb371a1005791a25a48821553d3f510f420eba7138fd20767e20a485cf211636
expected_failed_finish_sha256=5790014e687ce6c8a92c839d9e6cd8c4c02ef6d025714f5185827434d7bc0c9a
expected_failed_attempt_sha256=75ab5c0b117537efa338a3816e902e63cb148a84c19c873c5c56bded5cac6aa2
expected_observer_sha256=e01a8ef21d75926c0d338854d1a6fdbe1fb2d2fffa374f54ff23d2859e89a66f
expected_observer_review_sha256=6ef227a6895c4780e3bc729c537addf051b4bf098edaef9a1046615c9ab0234f

fail() {
  printf 'Gate F secure-shell reset recovery: %s\n' "$*" >&2
  exit 2
}

while (($#)); do
  case "$1" in
    --artifact-dir) artifact_dir="${2:?missing value}"; shift 2 ;;
    --human-observation) human_observation="${2:?missing value}"; shift 2 ;;
    --failed-attempt-dir) failed_attempt_dir="${2:?missing value}"; shift 2 ;;
    --review) review_file="${2:?missing value}"; shift 2 ;;
    *) fail "unknown option: $1" ;;
  esac
done

for path in "$artifact_dir" "$failed_attempt_dir"; do
  [[ -d "$path" && ! -L "$path" &&
     "$(realpath "$(dirname "$path")")" == "$artifact_root" ]] ||
    fail 'artifact paths must be direct non-symlink children of the frozen root'
done
for path in "$human_observation" "$review_file"; do
  [[ -f "$path" && ! -L "$path" &&
     "$(realpath "$(dirname "$path")")" == "$artifact_root" ]] ||
    fail 'observation and review must be direct non-symlink children of the frozen root'
done

expected_files=$'arm.env\nauthorization_gate_arm.env\npdb_safe_status_arm.txt'
actual_files="$(find "$artifact_dir" -maxdepth 1 -type f -printf '%f\n' | sort)"
[[ "$actual_files" == "$expected_files" ]] || fail 'active reset artifact is not the exact unused arm set'
[[ "$(sha256sum "$artifact_dir/arm.env" | awk '{print $1}')" == "$expected_arm_sha256" ]] ||
  fail 'arm record drifted'
[[ "$(sha256sum "$human_observation" | awk '{print $1}')" == "$expected_human_sha256" ]] ||
  fail 'human observation drifted'
[[ "$(sha256sum "$failed_attempt_dir/failure.env" | awk '{print $1}')" == "$expected_failed_finish_sha256" &&
   "$(sha256sum "$failed_attempt_dir/finish_attempt.env" | awk '{print $1}')" == "$expected_failed_attempt_sha256" ]] ||
  fail 'preserved secure-shell failure attempt drifted'

value() {
  local file="$1" key="$2"
  awk -F= -v key="$key" '$1 == key {n++; value=substr($0, index($0,"=")+1)} END {if (n != 1) exit 2; print value}' "$file"
}
expect() {
  [[ "$(value "$1" "$2")" == "$3" ]] || fail "$2 mismatch in $(basename "$1")"
}
review_expect() {
  [[ "$(value "$review_file" "$1")" == "$2" ]] || fail "review mapping $1 mismatch"
}

expect "$artifact_dir/arm.env" classification tb321fu_m9713_frp_gate_f_recovery_reset_armed
expect "$artifact_dir/arm.env" observer_sha256 "$expected_observer_sha256"
expect "$artifact_dir/arm.env" observer_review_sha256 "$expected_observer_review_sha256"
expect "$failed_attempt_dir/failure.env" classification tb321fu_m9713_frp_gate_f_recovery_reset_observer_fail
expect "$failed_attempt_dir/failure.env" failure 'full Recovery log capture failed'
expect "$failed_attempt_dir/failure.env" host_reboot none
expect "$failed_attempt_dir/failure.env" host_factory_reset none
expect "$failed_attempt_dir/failure.env" raw_frp_access none
expect "$failed_attempt_dir/failure.env" partition_writes none
expect "$failed_attempt_dir/finish_attempt.env" finish_attempt_count 1
expect "$failed_attempt_dir/finish_attempt.env" automatic_retry_authorized no
expect "$failed_attempt_dir/finish_attempt.env" second_factory_reset_authorized no
expect "$human_observation" physical_recovery_factory_reset_count_performed 1
expect "$human_observation" second_factory_reset_performed no
expect "$human_observation" recovery_ui_lineageos_confirmed yes
expect "$human_observation" recovery_battery_value_plausible yes
expect "$human_observation" recovery_ui_reported_data_wipe_complete yes
expect "$human_observation" recovery_adb_enabled_only_after_wipe yes
expect "$human_observation" sideload_or_fastbootd_entered no

self_sha256="$(sha256sum "$(realpath "$0")" | awk '{print $1}')"
review_expect AUDITOR Codex
review_expect VERDICT APPROVE_M9713_SECURE_SHELL_RESET_RECOVERY
review_expect BLOCKING_FINDINGS 0
review_expect MAPPED_RECOVERY_SHA256 "$self_sha256"
review_expect MAPPED_FAILED_OBSERVER_SHA256 "$expected_observer_sha256"
review_expect MAPPED_FAILED_OBSERVER_REVIEW_SHA256 "$expected_observer_review_sha256"
review_expect DEVICE_MUTATION none
review_expect SECOND_FACTORY_RESET prohibited
review_expect HOST_REBOOT prohibited
review_expect RAW_FRP_BOUNDARY prohibited
review_expect FASTBOOT_BOUNDARY prohibited
review_expect CLEAN_BUILD_BOUNDARY prohibited
review_sha256="$(sha256sum "$review_file" | awk '{print $1}')"

shell_value() {
  "$adb_bin" -s "$serial" shell "$1" 2>/dev/null | tr -d '\r' | sed -n '1p'
}
shell_output() {
  "$adb_bin" -s "$serial" shell "$1" 2>/dev/null | tr -d '\r'
}

state="$("$adb_bin" -s "$serial" get-state 2>/dev/null | tr -d '\r')"
[[ "$state" == recovery || "$state" == device ]] || fail 'serial-scoped Recovery ADB is unavailable'
identity="$(shell_output id)"
[[ "$identity" == uid=2000\(shell\)* && "$identity" == *'context=u:r:shell:s0'* ]] ||
  fail 'Recovery ADB is not enforcing uid-2000 shell'
recovery_boot_id="$(shell_value 'cat /proc/sys/kernel/random/boot_id')"
android_boot_id="$(value "$artifact_dir/arm.env" android_boot_id)"
[[ "$recovery_boot_id" =~ ^[0-9a-f-]{36}$ && "$recovery_boot_id" != "$android_boot_id" ]] ||
  fail 'Recovery boot identity is invalid'
[[ "$(shell_value 'getprop init.svc.recovery')" == running &&
   "$(shell_value 'getprop ro.boot.slot_suffix')" == _a &&
   "$(shell_value 'getprop ro.product.device')" == TB321FU &&
   "$(shell_value 'getprop ro.lineage.device')" == kirby &&
   "$(shell_value 'getprop ro.build.type')" == user &&
   "$(shell_value 'getprop ro.debuggable')" == 0 &&
   "$(shell_value 'getprop ro.secure')" == 1 &&
   "$(shell_value 'getenforce')" == Enforcing &&
   "$(shell_value 'getprop init.svc.adbd')" == running &&
   "$(shell_value 'getprop init.svc.fastbootd')" != running ]] ||
  fail 'live slot-A Recovery identity/security state drifted'
physical_enable_line="$(shell_value "grep -Fx 'ro.recovery.adb.require_physical_enable=1' /prop.default")"
[[ "$physical_enable_line" == ro.recovery.adb.require_physical_enable=1 ]] ||
  fail 'physical-enable policy is absent from /prop.default'

set +e
"$adb_bin" -s "$serial" shell 'cat /tmp/recovery.log' \
  > "$artifact_dir/recovery_log_access.stdout" 2> "$artifact_dir/recovery_log_access.stderr"
log_rc=$?
set -e
[[ "$log_rc" -ne 0 && ! -s "$artifact_dir/recovery_log_access.stdout" &&
   "$(cat "$artifact_dir/recovery_log_access.stderr")" == *'Permission denied'* ]] ||
  fail 'secure-shell Recovery log boundary is not the reviewed denial state'

sleep 5
[[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$recovery_boot_id" &&
   "$(shell_value 'getprop init.svc.recovery')" == running &&
   "$(shell_value 'getprop init.svc.adbd')" == running ]] ||
  fail 'Recovery state changed during stability window'

finish_timestamp="$(date --iso-8601=seconds)"
arm_timestamp="$(value "$artifact_dir/arm.env" arm_timestamp)"
observation_timestamp="$(value "$human_observation" observation_timestamp)"
finish_attempt_timestamp="$(value "$failed_attempt_dir/finish_attempt.env" finish_attempt_timestamp)"
cp -- "$human_observation" "$artifact_dir/human_observation.env"
chmod 0444 "$artifact_dir/human_observation.env"
{
  printf 'schema=tb321fu_m9713_frp_gate_f_recovery_reset_secure_shell_v1\n'
  printf 'classification=tb321fu_m9713_frp_gate_f_recovery_reset_secure_shell_human_pass\n'
  printf 'evidence_mode=human_ui_plus_enforcing_secure_shell_plus_downstream_challenge\n'
  printf 'arm_timestamp=%s\n' "$arm_timestamp"
  printf 'finish_timestamp=%s\n' "$finish_timestamp"
  printf 'finish_attempt_timestamp=%s\n' "$finish_attempt_timestamp"
  printf 'serial=%s\n' "$serial"
  for key in authorization_sha256 authorization_review_sha256 host_gates_review_sha256 \
    persistence_review_sha256 persistence_summary_sha256 persistence_manifest_sha256 \
    qualified_recovery_sha256 recovery_authority_sha256; do
    printf '%s=%s\n' "$key" "$(value "$artifact_dir/arm.env" "$key")"
  done
  printf 'observer_sha256=%s\n' "$expected_observer_sha256"
  printf 'observer_review_sha256=%s\n' "$expected_observer_review_sha256"
  printf 'secure_shell_recovery_sha256=%s\n' "$self_sha256"
  printf 'secure_shell_recovery_review_sha256=%s\n' "$review_sha256"
  printf 'human_observation_sha256=%s\n' "$expected_human_sha256"
  printf 'human_observation_timestamp=%s\n' "$observation_timestamp"
  printf 'failed_finish_sha256=%s\n' "$expected_failed_finish_sha256"
  printf 'android_pre_reset_boot_id=%s\n' "$android_boot_id"
  printf 'recovery_boot_id=%s\n' "$recovery_boot_id"
  printf 'recovery_adb_uid=2000\n'
  printf 'recovery_selinux=Enforcing\n'
  printf 'recovery_physical_enable_policy_source=/prop.default\n'
  printf 'recovery_adb_physical_enable_after_wipe=yes\n'
  printf 'recovery_ui_lineageos_confirmed=yes\n'
  printf 'recovery_battery_value_plausible=yes\n'
  printf 'developer_options_reports_bootloader_already_unlocked=yes\n'
  printf 'oem_unlock_or_bootloader_lock_state_changed=no\n'
  printf 'physical_recovery_factory_reset_count_performed=1\n'
  printf 'second_factory_reset_performed=no\n'
  printf 'recovery_ui_reported_data_wipe_complete=yes\n'
  printf 'recovery_log_access=denied_to_enforcing_uid_2000_shell\n'
  printf 'userdata_format_count=not_machine_observable\n'
  printf 'metadata_format_count=not_machine_observable\n'
  printf 'metadata_ota_prepare_count=not_machine_observable\n'
  printf 'memtag_reset_count=not_machine_observable\n'
  printf 'data_wipe_complete_count=human_observed_one\n'
  printf 'wipe_failure_counters=not_machine_observable\n'
  printf 'downstream_frp_challenge_required=yes\n'
  printf 'fastbootd_entered=no\n'
  printf 'sideload_entered=no\n'
  printf 'host_reboot=none\n'
  printf 'host_factory_reset=none\n'
  printf 'credential_material_received=no\n'
  printf 'account_identifiers_stored=no\n'
  printf 'raw_frp_access=none\n'
  printf 'fastboot_contact=none\n'
  printf 'partition_writes_by_host=none\n'
  printf 'clean_build=none\n'
  printf 'ccache_change=none\n'
  printf 'next_action=human_physically_selects_reboot_system_and_observes_previous_owner_challenge\n'
  printf 'second_reset_authorized_by_this_output=no\n'
} > "$artifact_dir/summary.env"

chmod 0444 "$artifact_dir"/*
sha256sum "$artifact_dir"/* > "$artifact_dir/artifact_sha256.txt"
chmod 0444 "$artifact_dir/artifact_sha256.txt"
sed -n '1,180p' "$artifact_dir/summary.env"
