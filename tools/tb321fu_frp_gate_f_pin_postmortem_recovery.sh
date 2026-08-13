#!/usr/bin/env bash
set -euo pipefail

authorization_file=""
authorization_review_file=""
host_gates_review_file=""
recovery_review_file=""
preflight_dir=""
failed_pin_dir=""
post_pin_log_dir=""
artifact_dir=""

script_dir="$(cd "$(dirname "$0")" && pwd)"
artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'
authorization_gate="$script_dir/tb321fu_frp_gate_f_authorization_gate.sh"
safe_logcat="$script_dir/tb321fu_frp_gate_f_safe_logcat.sh"
preflight="$script_dir/tb321fu_frp_gate_f_preflight.sh"
pin_observer="$script_dir/tb321fu_frp_gate_f_pin_observer.sh"
serial='HA2C5K1V'
adb_bin="$(command -v adb || true)"

fail() {
  printf 'Gate F PIN postmortem recovery: %s\n' "$*" >&2
  exit 2
}

while (($#)); do
  case "$1" in
    --authorization) authorization_file="${2:?}"; shift 2 ;;
    --authorization-review) authorization_review_file="${2:?}"; shift 2 ;;
    --host-gates-review) host_gates_review_file="${2:?}"; shift 2 ;;
    --recovery-review) recovery_review_file="${2:?}"; shift 2 ;;
    --preflight-dir) preflight_dir="${2:?}"; shift 2 ;;
    --failed-pin-dir) failed_pin_dir="${2:?}"; shift 2 ;;
    --post-pin-log-dir) post_pin_log_dir="${2:?}"; shift 2 ;;
    --artifact-dir) artifact_dir="${2:?}"; shift 2 ;;
    *) fail "unknown option: $1" ;;
  esac
done

for pair in \
  "authorization:$authorization_file" \
  "authorization-review:$authorization_review_file" \
  "host-gates-review:$host_gates_review_file" \
  "recovery-review:$recovery_review_file"; do
  label="${pair%%:*}"
  file="${pair#*:}"
  [[ -f "$file" && ! -L "$file" ]] || fail "$label is missing or a symlink"
done
for pair in "preflight:$preflight_dir" "failed-pin:$failed_pin_dir" \
  "post-pin-log:$post_pin_log_dir"; do
  label="${pair%%:*}"
  directory="${pair#*:}"
  [[ -d "$directory" && ! -L "$directory" ]] || fail "$label directory is missing or a symlink"
done
[[ -n "$adb_bin" && -x "$adb_bin" ]] || fail 'adb is unavailable'

authorization_file="$(realpath "$authorization_file")"
authorization_review_file="$(realpath "$authorization_review_file")"
host_gates_review_file="$(realpath "$host_gates_review_file")"
recovery_review_file="$(realpath "$recovery_review_file")"
preflight_dir="$(realpath "$preflight_dir")"
failed_pin_dir="$(realpath "$failed_pin_dir")"
post_pin_log_dir="$(realpath "$post_pin_log_dir")"
for item in "$host_gates_review_file" "$recovery_review_file" "$preflight_dir" \
  "$failed_pin_dir" "$post_pin_log_dir"; do
  [[ "$(realpath "$(dirname "$item")")" == "$artifact_root" ]] ||
    fail 'an input is not a direct child of the frozen artifact root'
done
[[ "$(basename "$host_gates_review_file")" == codex_m9711_host_gates_final_audit.txt ]] ||
  fail 'host-gates audit basename is not canonical'
[[ "$(basename "$recovery_review_file")" == codex_m9711_pin_postmortem_recovery_final_audit.txt ]] ||
  fail 'postmortem audit basename is not canonical'
[[ "$(realpath "$(dirname "$artifact_dir")" 2>/dev/null || true)" == "$artifact_root" ]] ||
  fail 'artifact directory parent is wrong'
[[ ! -e "$artifact_dir" ]] || fail 'artifact directory already exists'

file_value() {
  local file="$1" key="$2" count value
  count="$(awk -F= -v wanted="$key" '$1 == wanted {count++} END {print count + 0}' "$file")"
  [[ "$count" == 1 ]] || fail "$file must contain exactly one $key"
  value="$(awk -F= -v wanted="$key" '$1 == wanted {sub(/^[^=]*=/, ""); print}' "$file")"
  [[ -n "$value" ]] || fail "$file has empty $key"
  printf '%s\n' "$value"
}

expect_value() {
  [[ "$(file_value "$1" "$2")" == "$3" ]] || fail "$1 $2 mismatch"
}

review_expect() {
  local file="$1" key="$2" expected="$3"
  [[ "$(grep -Fxc "$key=$expected" "$file" || true)" == 1 &&
     "$(grep -Ec "^${key}=" "$file" || true)" == 1 ]] ||
    fail "$file must map exactly one $key=$expected"
}

timestamp_epoch() {
  date -d "$1" +%s 2>/dev/null || fail "invalid timestamp: $1"
}

"$authorization_gate" --authorization "$authorization_file" \
  --review "$authorization_review_file" >/dev/null || fail 'authorization gate rejected'

authorization_sha="$(sha256sum "$authorization_file" | awk '{print $1}')"
authorization_review_sha="$(sha256sum "$authorization_review_file" | awk '{print $1}')"
host_review_sha="$(sha256sum "$host_gates_review_file" | awk '{print $1}')"
safe_logcat_sha="$(sha256sum "$safe_logcat" | awk '{print $1}')"
preflight_sha="$(sha256sum "$preflight" | awk '{print $1}')"
pin_observer_sha="$(sha256sum "$pin_observer" | awk '{print $1}')"
recovery_tool_sha="$(sha256sum "$(realpath "$0")" | awk '{print $1}')"

for mapping in \
  "AUDITOR:Codex" \
  "VERDICT:APPROVE_M9711_HOST_GATES" \
  "BLOCKING_FINDINGS:0" \
  "MAPPED_AUTHORIZATION_GATE_SHA256:$(sha256sum "$authorization_gate" | awk '{print $1}')" \
  "MAPPED_SAFE_LOGCAT_SHA256:$safe_logcat_sha" \
  "MAPPED_PREFLIGHT_SHA256:$preflight_sha" \
  "MAPPED_PIN_OBSERVER_SHA256:$pin_observer_sha" \
  "REAL_DEVICE_CONTACT:none" \
  "RAW_FRP_BOUNDARY:prohibited" \
  "CLEAN_BUILD_BOUNDARY:prohibited"; do
  review_expect "$host_gates_review_file" "${mapping%%:*}" "${mapping#*:}"
done
for mapping in \
  "AUDITOR:Codex" \
  "VERDICT:APPROVE_GATE_F_PIN_POSTMORTEM_RECOVERY" \
  "BLOCKING_FINDINGS:0" \
  "MAPPED_RECOVERY_TOOL_SHA256:$recovery_tool_sha" \
  "MAPPED_PIN_OBSERVER_SHA256:$pin_observer_sha" \
  "MAPPED_M9711_HOST_GATES_REVIEW_SHA256:$host_review_sha" \
  "SOURCE_FAILURE_ALLOWED:observer_process_ended_before_finish_only" \
  "LSKF_FRP_SYNC_EVIDENCE:required" \
  "PDB_HANDLE_FALSE_TO_TRUE:required" \
  "RAW_FRP_BOUNDARY:prohibited" \
  "REBOOT_BOUNDARY:prohibited"; do
  review_expect "$recovery_review_file" "${mapping%%:*}" "${mapping#*:}"
done
recovery_review_sha="$(sha256sum "$recovery_review_file" | awk '{print $1}')"

preflight_summary="$preflight_dir/summary.env"
preflight_pdb="$preflight_dir/pdb_safe_status.txt"
arm_file="$failed_pin_dir/arm.env"
failure_file="$failed_pin_dir/failure.env"
source_stream_log="$failed_pin_dir/pin_filtered_logcat.txt"
post_log="$post_pin_log_dir/frp_filtered_logcat.txt"
for file in "$preflight_summary" "$preflight_pdb" "$arm_file" "$failure_file" \
  "$source_stream_log" "$post_log"; do
  [[ -f "$file" && ! -L "$file" ]] || fail "required evidence is missing: $file"
done
post_log_sha_initial="$(sha256sum "$post_log" | awk '{print $1}')"
source_stream_sha_initial="$(sha256sum "$source_stream_log" | awk '{print $1}')"
[[ ! -e "$post_pin_log_dir/frp_filtered_logcat_pii.env" ]] ||
  fail 'post-PIN log discarded an account-like line'
grep -Eiq 'Account \{name=|[[:alnum:]._%+-]+@[[:alnum:]-]+(\.[[:alnum:]-]+)*\.[[:alpha:]][[:alpha:]]+' \
  "$post_log" && fail 'post-PIN log contains account-like material'

expect_value "$preflight_summary" classification tb321fu_m9711_frp_gate_f_preflight_pass
expect_value "$preflight_summary" authorization_sha256 "$authorization_sha"
expect_value "$preflight_summary" authorization_review_sha256 "$authorization_review_sha"
expect_value "$preflight_summary" implementation_review_sha256 "$host_review_sha"
expect_value "$preflight_summary" has_secure_screen_lock false
expect_value "$preflight_summary" lock_credential_type NONE
grep -Fqx 'Has FRP credential handle: false' "$preflight_pdb" ||
  fail 'preflight did not establish the false FRP credential-handle baseline'

expect_value "$arm_file" classification tb321fu_m9711_frp_gate_f_pin_observer_armed
expect_value "$arm_file" authorization_sha256 "$authorization_sha"
expect_value "$arm_file" authorization_review_sha256 "$authorization_review_sha"
expect_value "$arm_file" implementation_review_sha256 "$host_review_sha"
expect_value "$arm_file" preflight_summary_sha256 "$(sha256sum "$preflight_summary" | awk '{print $1}')"
expect_value "$failure_file" classification tb321fu_m9711_frp_gate_f_pin_observer_fail
expect_value "$failure_file" phase finish
expect_value "$failure_file" failure 'tag-filtered PIN observer is no longer running'

arm_epoch="$(timestamp_epoch "$(file_value "$arm_file" arm_timestamp)")"
deadline_epoch="$(file_value "$arm_file" observer_deadline_epoch)"
failure_epoch="$(timestamp_epoch "$(file_value "$failure_file" finish_timestamp)")"
[[ "$deadline_epoch" =~ ^[0-9]+$ && "$failure_epoch" -le "$deadline_epoch" ]] ||
  fail 'original finish was not attempted inside the observer deadline'

changing_count="$(grep -Fc 'LockSettingsService: Changing lockscreen credential of user 0; newCredentialType=PIN' "$post_log" || true)"
creating_count="$(grep -Ec 'SyntheticPasswordManager: Creating LSKF-based protector [0-9a-f]+ for user 0' "$post_log" || true)"
sync_count="$(grep -Fc 'SyntheticPasswordManager: Syncing Gatekeeper-based FRP credential tied to user 0' "$post_log" || true)"
success_count="$(grep -Fc 'LockSettingsService: Successfully changed lockscreen credential of user 0' "$post_log" || true)"
[[ "$changing_count" == 1 && "$creating_count" == 1 && "$sync_count" == 1 &&
   "$success_count" == 1 ]] || fail 'exact one PIN/LSKF/FRP-sync/success sequence is absent'
changing_line="$(grep -Fn 'LockSettingsService: Changing lockscreen credential of user 0; newCredentialType=PIN' "$post_log" | cut -d: -f1)"
creating_line="$(grep -En 'SyntheticPasswordManager: Creating LSKF-based protector [0-9a-f]+ for user 0' "$post_log" | cut -d: -f1)"
sync_line="$(grep -Fn 'SyntheticPasswordManager: Syncing Gatekeeper-based FRP credential tied to user 0' "$post_log" | cut -d: -f1)"
success_line="$(grep -Fn 'LockSettingsService: Successfully changed lockscreen credential of user 0' "$post_log" | cut -d: -f1)"
(( changing_line < creating_line && creating_line < sync_line && sync_line < success_line )) ||
  fail 'PIN/LSKF/FRP-sync/success sequence ordering is wrong'
event_threadtime="$(awk '/Syncing Gatekeeper-based FRP credential tied to user 0/ {print $1" "$2}' "$post_log")"
event_timestamp="2026-${event_threadtime:0:5}T${event_threadtime:6}+09:00"
event_epoch="$(timestamp_epoch "$event_timestamp")"
(( event_epoch >= arm_epoch && event_epoch <= deadline_epoch )) ||
  fail 'LSKF FRP sync event is outside the armed interval'

failed_set_count="$(grep -Eic '(Failed to set FRP secret|Cannot set FRP secret|FactoryResetProtectionManager.*(fail|error))' "$post_log" || true)"
accountless_clear_count="$(grep -Eic '(No LSKF is set, clearing accounts for FRP|Attempting to clear FRP secret because no accounts were given)' "$post_log" || true)"
pdb_error_fatal_count="$(grep -Ec ' [EF] PersistentDataBlockService:' "$post_log" || true)"
focused_avc_count="$(grep -Eic 'avc: *denied.*(frp_block_device|persistent_data_block|/dev/block/.*/frp)' "$post_log" || true)"
[[ "$failed_set_count" == 0 && "$accountless_clear_count" == 0 &&
   "$pdb_error_fatal_count" == 0 && "$focused_avc_count" == 0 ]] ||
  fail 'post-PIN log contains a scoped failure'

boot_id="$("$adb_bin" -s "$serial" shell 'cat /proc/sys/kernel/random/boot_id' | tr -d '\r')"
system_server_pid="$("$adb_bin" -s "$serial" shell 'pidof system_server' | tr -d '\r')"
credential_type="$("$adb_bin" -s "$serial" shell \
  "dumpsys lock_settings | sed -n 's/^    CredentialType: //p' | head -n 1" | tr -d '\r')"
account_count="$("$adb_bin" -s "$serial" shell \
  "dumpsys account | sed -n '/Account {name=.*type=com.google}/p' | sort -u | wc -l | tr -d '[:space:]'" | tr -d '\r')"
[[ "$boot_id" == "$(file_value "$arm_file" boot_id)" &&
   "$system_server_pid" == "$(file_value "$arm_file" system_server_pid)" &&
   "$account_count" == "$(file_value "$arm_file" google_account_count)" &&
   "$credential_type" == PIN ]] || fail 'live post-PIN identity or credential type drifted'

mkdir "$artifact_dir"
artifact_dir="$(realpath "$artifact_dir")"
"$adb_bin" -s "$serial" shell "dumpsys persistent_data_block | sed -n \
  -e '/^FRP state:/p' \
  -e '/^FRP secret file .* exists, contents omitted\\.$/p' \
  -e '/^FRP secret present but omitted\\.$/p' \
  -e '/^FRP magic not found$/p' \
  -e '/^Verified boot state:/p' \
  -e '/^Has FRP credential handle:/p'" | tr -d '\r' > "$artifact_dir/pdb_safe_status_post_pin.txt"
for expected in \
  'FRP state: false' \
  'FRP secret file /data/system/frp_secret exists, contents omitted.' \
  'FRP secret present but omitted.' \
  'Verified boot state: orange' \
  'Has FRP credential handle: true'; do
  [[ "$(grep -Fxc "$expected" "$artifact_dir/pdb_safe_status_post_pin.txt" || true)" == 1 ]] ||
    fail 'post-PIN PDB safe status is not exact'
done
[[ "$(wc -l < "$artifact_dir/pdb_safe_status_post_pin.txt" | tr -d '[:space:]')" == 5 ]] ||
  fail 'post-PIN PDB safe status has extra fields'

cp -- "$failed_pin_dir/human_preflight_observation.env" "$artifact_dir/human_preflight_observation.env"
cp -- "$arm_file" "$artifact_dir/source_arm.env"
cp -- "$failure_file" "$artifact_dir/source_failure.env"
cp -- "$post_log" "$artifact_dir/post_pin_filtered_logcat.txt"
finish_timestamp="$(date --iso-8601=seconds)"
{
  printf 'schema=tb321fu_m9711_frp_gate_f_post_pin_v1\n'
  printf 'classification=tb321fu_m9711_frp_gate_f_post_pin_machine_pass\n'
  printf 'finish_timestamp=%s\n' "$finish_timestamp"
  printf 'serial=%s\n' "$serial"
  printf 'authorization_sha256=%s\n' "$authorization_sha"
  printf 'authorization_review_sha256=%s\n' "$authorization_review_sha"
  printf 'implementation_review_sha256=%s\n' "$host_review_sha"
  printf 'authorization_gate_sha256=%s\n' "$(sha256sum "$authorization_gate" | awk '{print $1}')"
  printf 'safe_logcat_sha256=%s\n' "$safe_logcat_sha"
  printf 'preflight_sha256=%s\n' "$preflight_sha"
  printf 'pin_observer_sha256=%s\n' "$pin_observer_sha"
  printf 'pin_postmortem_recovery_sha256=%s\n' "$recovery_tool_sha"
  printf 'pin_postmortem_recovery_review_sha256=%s\n' "$recovery_review_sha"
  printf 'preflight_summary_sha256=%s\n' "$(sha256sum "$preflight_summary" | awk '{print $1}')"
  printf 'human_preflight_observation_sha256=%s\n' "$(sha256sum "$artifact_dir/human_preflight_observation.env" | awk '{print $1}')"
  printf 'developer_options_reports_bootloader_already_unlocked=yes\n'
  printf 'oem_unlock_or_bootloader_lock_state_changed=no\n'
  printf 'arm_record_sha256=%s\n' "$(sha256sum "$arm_file" | awk '{print $1}')"
  printf 'source_failure_sha256=%s\n' "$(sha256sum "$failure_file" | awk '{print $1}')"
  printf 'source_failure_retained=yes\n'
  printf 'source_failure_classification=observer_process_ended_before_finish\n'
  printf 'lskf_frp_sync_timestamp=%s\n' "$event_timestamp"
  printf 'boot_id=%s\n' "$boot_id"
  printf 'system_server_pid=%s\n' "$system_server_pid"
  printf 'google_account_count=%s\n' "$account_count"
  printf 'account_identifiers_stored=no\n'
  printf 'has_secure_screen_lock=true\n'
  printf 'lock_credential_type=PIN\n'
  printf 'frp_secret_write_success_count=0\n'
  printf 'lskf_frp_sync_success_count=1\n'
  printf 'lockscreen_credential_change_success_count=1\n'
  printf 'frp_secret_file_presence_without_contents=yes\n'
  printf 'frp_secret_pdb_presence_without_contents=yes\n'
  printf 'frp_secret_tmp_present=no\n'
  printf 'frp_credential_handle_present=yes\n'
  printf 'frp_credential_handle_transition=false_to_true\n'
  printf 'frp_state_before_reset=inactive_normal_runtime\n'
  printf 'failed_set_count=0\n'
  printf 'accountless_clear_count=0\n'
  printf 'pdb_error_fatal_count=0\n'
  printf 'focused_avc_count=0\n'
  printf 'credential_material_received=no\n'
  printf 'raw_frp_access=none\n'
  printf 'factory_reset=none\n'
  printf 'partition_writes=none\n'
  printf 'clean_build=none\n'
  printf 'ccache_change=none\n'
  printf 'persistence_reboot_authorized_by_this_output=no\n'
  printf 'factory_reset_authorized_by_this_output=no\n'
} > "$artifact_dir/summary.env"

[[ "$(sha256sum "$post_log" | awk '{print $1}')" == "$post_log_sha_initial" &&
   "$(sha256sum "$source_stream_log" | awk '{print $1}')" == "$source_stream_sha_initial" ]] ||
  fail 'source evidence changed during validation'
chmod 0444 "$artifact_dir"/*
find "$artifact_dir" -mindepth 1 -maxdepth 1 -type f ! -name artifact_sha256.txt \
  -print0 | sort -z | xargs -0 sha256sum > "$artifact_dir/artifact_sha256.txt"
chmod 0444 "$artifact_dir/artifact_sha256.txt"
cat "$artifact_dir/summary.env"
