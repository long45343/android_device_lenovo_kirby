#!/usr/bin/env bash
set -euo pipefail

phase=""
authorization_file=""
authorization_review_file=""
host_gates_review_file=""
persistence_review_file=""
reset_review_file=""
reset_dir=""
observer_review_file=""
human_observation_file=""
artifact_dir=""
timeout_seconds=1800
stability_seconds=20

script_dir="$(cd "$(dirname "$0")" && pwd)"
authorization_gate="$script_dir/tb321fu_frp_gate_f_authorization_gate.sh"
safe_logcat="$script_dir/tb321fu_frp_gate_f_safe_logcat.sh"
preflight="$script_dir/tb321fu_frp_gate_f_preflight.sh"
pin_observer="$script_dir/tb321fu_frp_gate_f_pin_observer.sh"
persistence_executor="$script_dir/tb321fu_frp_gate_f_persistence_reboot.sh"
reset_observer="$script_dir/tb321fu_frp_gate_f_recovery_reset_observer.sh"
reset_secure_shell_recovery="$script_dir/tb321fu_frp_gate_f_recovery_reset_secure_shell_recovery.sh"
runbook="$script_dir/../documents/20260812_m9.710_frp_gate_f_authorization_runbook.md"
runbook_sha256='0fe0f695d31f899ed78e2b2e9da261420983dce8d25e5b05bbba27c07d202338'
artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'
reset_secure_shell_review="$artifact_root/codex_m9713_secure_shell_reset_recovery_final_audit.txt"
serial='HA2C5K1V'
expected_vbmeta_digest='bb8bf60bf157bc8254d9faec1f5ab5adeea6346c3adb59fccf66305a30610234'
expected_vendor_incremental='1786501616'
adb_bin="$(command -v adb || true)"
reboot_dispatched=no

usage() {
  cat <<'EOF'
Usage:
  tb321fu_frp_gate_f_setupwizard_recovery_observer.sh --phase arm|finish \
    --authorization FILE --authorization-review FILE \
    --host-gates-review FILE --persistence-review FILE \
    --reset-review FILE --reset-dir DIRECTORY \
    --observer-review FILE --artifact-dir DIRECTORY \
    [--human-observation FILE] [--timeout-seconds 1..3600] \
    [--stability-seconds 1..60]

arm validates the reviewed Gate F chain, the exact M9.713 one-reset result and
the still-running qualified Recovery. It never reboots. The human then selects
Reboot system physically, connects SetupWizard to Wi-Fi, observes the explicit
previous-owner challenge, enters one previously present account once, reaches
Home, enables Android ADB and confirms an authenticated Play catalog query.

finish accepts only a schema-bound PII-free human observation, verifies the
fresh Android runtime and filtered first-boot evidence, freezes a one-shot
dispatch record, and invokes exactly one serial-scoped normal reboot. It waits
for the human to unlock if needed and proves post-reboot persistence. It never
accepts credentials, performs a reset, accesses raw FRP, invokes fastboot,
writes a partition, runs a build or changes ccache.
EOF
}

safe_artifact_dir() {
  [[ -n "$artifact_dir" && "$artifact_dir" == /* && -d "$artifact_dir" &&
     ! -L "$artifact_dir" &&
     "$(realpath "$(dirname "$artifact_dir")" 2>/dev/null || true)" == "$artifact_root" &&
     "$(realpath "$(dirname "$(realpath "$artifact_dir")")" 2>/dev/null || true)" == "$artifact_root" ]]
}

fail() {
  local message="$*"
  printf 'Gate F SetupWizard recovery observer: %s\n' "$message" >&2
  if safe_artifact_dir; then
    for log in "$artifact_dir"/*filtered*.txt "$artifact_dir"/*crash_buffer.txt; do
      [[ -f "$log" ]] || continue
      if grep -Eiq 'Account \{name=|[[:alnum:]._%+-]+@[[:alnum:]-]+(\.[[:alnum:]-]+)*\.[[:alpha:]][[:alpha:]]+' \
        "$log"; then
        : > "$log"
      fi
    done
    {
      printf 'classification=tb321fu_m9714_frp_gate_f_setupwizard_recovery_observer_fail\n'
      printf 'phase=%s\n' "${phase:-unknown}"
      printf 'finish_timestamp=%s\n' "$(date --iso-8601=seconds)"
      printf 'failure=%s\n' "${message//$'\n'/ }"
      printf 'final_reboot_dispatch_record_present=%s\n' "$reboot_dispatched"
      printf 'credential_material_received=no\n'
      printf 'account_identifiers_stored=no\n'
      printf 'second_factory_reset=none\n'
      printf 'raw_frp_access=none\n'
      printf 'fastboot_contact=none\n'
      printf 'partition_writes=none\n'
      printf 'clean_build=none\n'
      printf 'ccache_change=none\n'
      printf 'automatic_retry=none\n'
    } > "$artifact_dir/failure.env"
  fi
  exit 2
}

while (($#)); do
  case "$1" in
    --phase) phase="${2:?missing --phase value}"; shift 2 ;;
    --authorization) authorization_file="${2:?missing --authorization value}"; shift 2 ;;
    --authorization-review)
      authorization_review_file="${2:?missing --authorization-review value}"
      shift 2
      ;;
    --host-gates-review) host_gates_review_file="${2:?missing --host-gates-review value}"; shift 2 ;;
    --persistence-review) persistence_review_file="${2:?missing --persistence-review value}"; shift 2 ;;
    --reset-review) reset_review_file="${2:?missing --reset-review value}"; shift 2 ;;
    --reset-dir) reset_dir="${2:?missing --reset-dir value}"; shift 2 ;;
    --observer-review) observer_review_file="${2:?missing --observer-review value}"; shift 2 ;;
    --human-observation) human_observation_file="${2:?missing --human-observation value}"; shift 2 ;;
    --artifact-dir) artifact_dir="${2:?missing --artifact-dir value}"; shift 2 ;;
    --timeout-seconds) timeout_seconds="${2:?missing --timeout-seconds value}"; shift 2 ;;
    --stability-seconds) stability_seconds="${2:?missing --stability-seconds value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) fail "unknown option: $1" ;;
  esac
done

case "$phase" in arm|finish) ;; *) fail '--phase must be arm or finish' ;; esac
[[ "$timeout_seconds" =~ ^[0-9]+$ ]] &&
  (( timeout_seconds >= 1 && timeout_seconds <= 3600 )) ||
  fail '--timeout-seconds must be an integer from 1 through 3600'
[[ "$stability_seconds" =~ ^[0-9]+$ ]] &&
  (( stability_seconds >= 1 && stability_seconds <= 60 )) ||
  fail '--stability-seconds must be an integer from 1 through 60'
for pair in \
  "authorization:$authorization_file" \
  "authorization-review:$authorization_review_file" \
  "host-gates-review:$host_gates_review_file" \
  "persistence-review:$persistence_review_file" \
  "reset-review:$reset_review_file" \
  "observer-review:$observer_review_file"; do
  label="${pair%%:*}"
  file="${pair#*:}"
  [[ -n "$file" && -f "$file" && ! -L "$file" ]] ||
    fail "--$label must name a non-symlink regular file"
done
[[ -n "$reset_dir" && -d "$reset_dir" && ! -L "$reset_dir" ]] ||
  fail '--reset-dir must name a non-symlink directory'
[[ -n "$artifact_dir" && "$artifact_dir" == /* ]] || fail '--artifact-dir must be absolute'
if [[ "$phase" == finish ]]; then
  [[ -n "$human_observation_file" && -f "$human_observation_file" &&
     ! -L "$human_observation_file" ]] ||
    fail 'finish requires --human-observation as a non-symlink regular file'
else
  [[ -z "$human_observation_file" ]] || fail 'arm does not accept --human-observation'
fi
[[ -x "$authorization_gate" && -x "$safe_logcat" && -x "$preflight" &&
   -x "$pin_observer" && -x "$persistence_executor" && -x "$reset_observer" ]] ||
  fail 'a reviewed Gate F dependency is missing or not executable'
[[ -n "$adb_bin" && -x "$adb_bin" ]] || fail 'adb is unavailable'
[[ -f "$runbook" && ! -L "$runbook" &&
   "$(sha256sum "$runbook" | awk '{print $1}')" == "$runbook_sha256" ]] ||
  fail 'M9.710 runbook is missing or drifted'

authorization_file="$(realpath "$authorization_file")"
authorization_review_file="$(realpath "$authorization_review_file")"
host_gates_review_file="$(realpath "$host_gates_review_file")"
persistence_review_file="$(realpath "$persistence_review_file")"
reset_review_file="$(realpath "$reset_review_file")"
reset_dir="$(realpath "$reset_dir")"
observer_review_file="$(realpath "$observer_review_file")"
[[ "$phase" == finish ]] && human_observation_file="$(realpath "$human_observation_file")"
for file in "$host_gates_review_file" "$persistence_review_file" \
  "$reset_review_file" "$observer_review_file"; do
  [[ "$(realpath "$(dirname "$file")")" == "$artifact_root" ]] ||
    fail 'implementation review files must be direct children of the frozen M9.709 artifact root'
done
validate_review_file() {
  local file="$1" basename_expected="$2" label="$3" mode
  [[ "$(basename "$file")" == "$basename_expected" ]] || fail "$label basename is not canonical"
  mode="$(stat -c '%a' "$file")"
  [[ "$mode" =~ ^[0-7]{3,4}$ ]] && (( (8#$mode & 8#022) == 0 )) ||
    fail "$label is group/world writable"
}
validate_review_file "$host_gates_review_file" \
  codex_m9711_host_gates_final_audit.txt host-gates-review
validate_review_file "$persistence_review_file" \
  codex_m9712_persistence_executor_final_audit.txt persistence-review
validate_review_file "$reset_review_file" \
  codex_m9713_recovery_reset_observer_final_audit.txt reset-review
validate_review_file "$observer_review_file" \
  codex_m9714_setupwizard_recovery_observer_final_audit.txt observer-review
host_gates_review_sha256_initial="$(sha256sum "$host_gates_review_file" | awk '{print $1}')"
persistence_review_sha256_initial="$(sha256sum "$persistence_review_file" | awk '{print $1}')"
reset_review_sha256_initial="$(sha256sum "$reset_review_file" | awk '{print $1}')"
observer_review_sha256_initial="$(sha256sum "$observer_review_file" | awk '{print $1}')"
[[ "$(realpath "$(dirname "$reset_dir")")" == "$artifact_root" ]] ||
  fail 'M9.713 reset artifact must be a direct child of the frozen M9.709 artifact root'
if [[ "$phase" == finish ]]; then
  [[ "$(realpath "$(dirname "$human_observation_file")")" == "$artifact_root" ]] ||
    fail 'human observation must be a direct child of the frozen M9.709 artifact root'
fi
artifact_parent="$(realpath "$(dirname "$artifact_dir")" 2>/dev/null || true)"
[[ "$artifact_parent" == "$artifact_root" ]] || fail 'artifact directory has the wrong parent'
if [[ "$phase" == arm ]]; then
  if [[ -e "$artifact_dir" ]]; then
    [[ -d "$artifact_dir" && ! -L "$artifact_dir" &&
       -z "$(find "$artifact_dir" -mindepth 1 -maxdepth 1 -print -quit)" ]] ||
      fail 'arm artifact directory must be absent or empty and non-symlink'
  else
    mkdir "$artifact_dir"
  fi
else
  [[ -d "$artifact_dir" && ! -L "$artifact_dir" ]] ||
    fail 'finish artifact directory is absent or a symlink'
fi
artifact_dir="$(realpath "$artifact_dir")"
[[ "$(realpath "$(dirname "$artifact_dir")")" == "$artifact_root" ]] ||
  fail 'resolved artifact directory escaped the frozen M9.709 artifact root'
if [[ "$phase" == finish ]]; then
  [[ -z "$(find "$artifact_dir" -mindepth 1 -maxdepth 1 ! -type f -print -quit)" ]] ||
    fail 'finish artifact directory contains a non-regular entry'
  [[ "$(find "$artifact_dir" -mindepth 1 -maxdepth 1 -type f -printf '%f\n' | sort |
    tr '\n' ',')" == 'arm.env,authorization_gate_arm.env,recovery_identity_arm.env,' ]] ||
    fail 'finish artifact directory is not the exact unused arm file set'
fi

file_value_exact() {
  local file="$1" key="$2" count value
  count="$(awk -F= -v wanted="$key" '$1 == wanted {count++} END {print count + 0}' "$file")"
  [[ "$count" == 1 ]] || fail "$file must contain exactly one $key entry"
  value="$(awk -F= -v wanted="$key" '$1 == wanted {sub(/^[^=]*=/, ""); print}' "$file")"
  [[ -n "$value" ]] || fail "$file contains an empty $key entry"
  printf '%s\n' "$value"
}

expect_value() {
  local file="$1" key="$2" expected="$3"
  [[ "$(file_value_exact "$file" "$key")" == "$expected" ]] || fail "$file $key mismatch"
}

review_value_exact() {
  local file="$1" key="$2" expected="$3" exact_count key_count
  exact_count="$(grep -Fxc "$key=$expected" "$file" || true)"
  key_count="$(grep -Ec "^${key}=" "$file" || true)"
  [[ "$exact_count" == 1 && "$key_count" == 1 ]] ||
    fail "$file must map exactly one $key=$expected"
}

timestamp_epoch() {
  local value="$1" label="$2"
  [[ "$value" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([+-][0-9]{2}:[0-9]{2}|Z)$ ]] ||
    fail "$label must be ISO-8601 with timezone"
  date -d "$value" +%s 2>/dev/null || fail "$label is not parseable"
}

validate_exact_manifest() {
  local directory="$1" summary="$2" manifest="$3" manifest_count actual_count file
  local absolute_file digest path extra relative
  [[ -f "$summary" && ! -L "$summary" && -f "$manifest" && ! -L "$manifest" ]] ||
    fail 'artifact summary or manifest is missing'
  [[ -z "$(find "$directory" -mindepth 1 -maxdepth 1 ! -type f -print -quit)" ]] ||
    fail 'artifact directory contains a non-regular entry'
  manifest_count="$(wc -l < "$manifest" | tr -d '[:space:]')"
  actual_count="$(find "$directory" -mindepth 1 -maxdepth 1 -type f \
    ! -name artifact_sha256.txt -printf '%f\n' | wc -l | tr -d '[:space:]')"
  [[ "$manifest_count" =~ ^[0-9]+$ && "$manifest_count" -ge 1 &&
     "$manifest_count" == "$actual_count" ]] || fail 'artifact manifest does not cover the exact file set'
  while IFS= read -r file; do
    absolute_file="$(realpath "$file")"
    [[ "$(awk -v path="$absolute_file" '$2 == path {count++} END {print count + 0}' "$manifest")" == 1 ]] ||
      fail 'artifact manifest is missing or duplicates a path'
  done < <(find "$directory" -mindepth 1 -maxdepth 1 -type f ! -name artifact_sha256.txt -print)
  while read -r digest path extra; do
    [[ -z "${extra:-}" && "$digest" =~ ^[0-9a-f]{64}$ && "$path" == "$directory/"* ]] ||
      fail 'artifact manifest contains an invalid row'
    relative="${path#"$directory/"}"
    [[ "$relative" != */* && -f "$directory/$relative" && ! -L "$directory/$relative" &&
       "$(sha256sum "$directory/$relative" | awk '{print $1}')" == "$digest" ]] ||
      fail 'artifact manifest digest or path mismatch'
  done < "$manifest"
}

authorization_gate_output="$artifact_dir/authorization_gate_${phase}.env"
"$authorization_gate" --authorization "$authorization_file" \
  --review "$authorization_review_file" > "$authorization_gate_output" ||
  fail 'exact Choice-A authorization gate rejected'
grep -Fqx 'classification=tb321fu_m9710_frp_gate_f_authorization_pass' \
  "$authorization_gate_output" || fail 'authorization gate classification is not pass'

authorization_sha256="$(sha256sum "$authorization_file" | awk '{print $1}')"
authorization_review_sha256="$(sha256sum "$authorization_review_file" | awk '{print $1}')"
authorization_gate_sha256="$(sha256sum "$authorization_gate" | awk '{print $1}')"
safe_logcat_sha256="$(sha256sum "$safe_logcat" | awk '{print $1}')"
preflight_sha256="$(sha256sum "$preflight" | awk '{print $1}')"
pin_observer_sha256="$(sha256sum "$pin_observer" | awk '{print $1}')"
persistence_executor_sha256="$(sha256sum "$persistence_executor" | awk '{print $1}')"
reset_observer_sha256="$(sha256sum "$reset_observer" | awk '{print $1}')"
[[ -x "$reset_secure_shell_recovery" && -f "$reset_secure_shell_review" &&
   ! -L "$reset_secure_shell_review" ]] ||
  fail 'M9.713 secure-shell recovery dependency is missing'
reset_secure_shell_recovery_sha256="$(sha256sum "$reset_secure_shell_recovery" | awk '{print $1}')"
reset_secure_shell_review_sha256="$(sha256sum "$reset_secure_shell_review" | awk '{print $1}')"
observer_sha256="$(sha256sum "$(realpath "$0")" | awk '{print $1}')"

for mapping in \
  "AUDITOR:Codex" \
  "VERDICT:APPROVE_M9711_HOST_GATES" \
  "BLOCKING_FINDINGS:0" \
  "MAPPED_AUTHORIZATION_GATE_SHA256:$authorization_gate_sha256" \
  "MAPPED_SAFE_LOGCAT_SHA256:$safe_logcat_sha256" \
  "MAPPED_PREFLIGHT_SHA256:$preflight_sha256" \
  "MAPPED_PIN_OBSERVER_SHA256:$pin_observer_sha256" \
  "REAL_DEVICE_CONTACT:none" \
  "RAW_FRP_BOUNDARY:prohibited" \
  "CLEAN_BUILD_BOUNDARY:prohibited"; do
  review_value_exact "$host_gates_review_file" "${mapping%%:*}" "${mapping#*:}"
done
host_gates_review_sha256="$(sha256sum "$host_gates_review_file" | awk '{print $1}')"
[[ "$host_gates_review_sha256" == "$host_gates_review_sha256_initial" ]] ||
  fail 'host-gates review changed during validation'

for mapping in \
  "AUDITOR:Codex" \
  "VERDICT:APPROVE_GATE_F_PERSISTENCE_REBOOT_EXECUTOR" \
  "BLOCKING_FINDINGS:0" \
  "MAPPED_EXECUTOR_SHA256:$persistence_executor_sha256" \
  "MAPPED_RUNBOOK_SHA256:$runbook_sha256" \
  "MAPPED_M9711_HOST_GATES_REVIEW_SHA256:$host_gates_review_sha256" \
  "AUTHORIZATION_GATE_REQUIRED:yes" \
  "POST_PIN_DIGEST_BINDING:required" \
  "NORMAL_PERSISTENCE_REBOOT_COUNT:exactly_one" \
  "HUMAN_PHYSICAL_UNLOCK:required" \
  "FACTORY_RESET_BOUNDARY:prohibited" \
  "RAW_FRP_BOUNDARY:prohibited" \
  "PARTITION_WRITE_BOUNDARY:prohibited" \
  "CLEAN_BUILD_BOUNDARY:prohibited"; do
  review_value_exact "$persistence_review_file" "${mapping%%:*}" "${mapping#*:}"
done
persistence_review_sha256="$(sha256sum "$persistence_review_file" | awk '{print $1}')"
[[ "$persistence_review_sha256" == "$persistence_review_sha256_initial" ]] ||
  fail 'persistence review changed during validation'

for mapping in \
  "AUDITOR:Codex" \
  "VERDICT:APPROVE_GATE_F_PHYSICAL_RECOVERY_RESET_OBSERVER" \
  "BLOCKING_FINDINGS:0" \
  "MAPPED_OBSERVER_SHA256:$reset_observer_sha256" \
  "MAPPED_RUNBOOK_SHA256:$runbook_sha256" \
  "MAPPED_M9711_HOST_GATES_REVIEW_SHA256:$host_gates_review_sha256" \
  "MAPPED_M9712_PERSISTENCE_REVIEW_SHA256:$persistence_review_sha256" \
  "MAPPED_M9682_RECOVERY_AUTHORITY_SHA256:50a39f036aa5294dd54d924608f1dde202062c42e6a8c47267532562868ec4cc" \
  "PERSISTENCE_PASS_DIGEST_BINDING:required" \
  "FACTORY_RESET_EXECUTION:human_physical_only" \
  "FACTORY_RESET_COUNT:exactly_one" \
  "RECOVERY_ADB_ENABLE:human_physical_after_wipe_only" \
  "HOST_REBOOT:prohibited" \
  "SECOND_RESET_BOUNDARY:prohibited" \
  "RAW_FRP_BOUNDARY:prohibited" \
  "FASTBOOT_BOUNDARY:prohibited" \
  "CLEAN_BUILD_BOUNDARY:prohibited"; do
  review_value_exact "$reset_review_file" "${mapping%%:*}" "${mapping#*:}"
done
reset_review_sha256="$(sha256sum "$reset_review_file" | awk '{print $1}')"
[[ "$reset_review_sha256" == "$reset_review_sha256_initial" ]] ||
  fail 'reset review changed during validation'

for mapping in \
  "AUDITOR:Codex" \
  "VERDICT:APPROVE_GATE_F_SETUPWIZARD_RECOVERY_OBSERVER" \
  "BLOCKING_FINDINGS:0" \
  "MAPPED_OBSERVER_SHA256:$observer_sha256" \
  "MAPPED_RUNBOOK_SHA256:$runbook_sha256" \
  "MAPPED_M9711_HOST_GATES_REVIEW_SHA256:$host_gates_review_sha256" \
  "MAPPED_M9712_PERSISTENCE_REVIEW_SHA256:$persistence_review_sha256" \
  "MAPPED_M9713_RESET_REVIEW_SHA256:$reset_review_sha256" \
  "MAPPED_M9713_RESET_OBSERVER_SHA256:$reset_observer_sha256" \
  "MAPPED_M9713_SECURE_SHELL_RECOVERY_SHA256:$reset_secure_shell_recovery_sha256" \
  "MAPPED_M9713_SECURE_SHELL_REVIEW_SHA256:$reset_secure_shell_review_sha256" \
  "RESET_PASS_DIGEST_BINDING:required" \
  "RECOVERY_LOG_BOUNDARY:secure_shell_denial_deferred_to_downstream_challenge" \
  "CHALLENGE_EVIDENCE:human_physical_schema_bound" \
  "CREDENTIAL_ENTRY:human_physical_only" \
  "FIRST_CREDENTIAL_REJECTION_STOP:required" \
  "FINAL_NORMAL_REBOOT_COUNT:exactly_one" \
  "AUTOMATIC_REBOOT_RETRY:prohibited" \
  "ACCOUNT_IDENTIFIER_STORAGE:prohibited" \
  "SECOND_RESET_BOUNDARY:prohibited" \
  "RAW_FRP_BOUNDARY:prohibited" \
  "FASTBOOT_BOUNDARY:prohibited" \
  "PARTITION_WRITE_BOUNDARY:prohibited" \
  "CLEAN_BUILD_BOUNDARY:prohibited"; do
  review_value_exact "$observer_review_file" "${mapping%%:*}" "${mapping#*:}"
done
observer_review_sha256="$(sha256sum "$observer_review_file" | awk '{print $1}')"
[[ "$observer_review_sha256" == "$observer_review_sha256_initial" ]] ||
  fail 'observer review changed during validation'

reset_summary="$reset_dir/summary.env"
reset_manifest="$reset_dir/artifact_sha256.txt"
validate_exact_manifest "$reset_dir" "$reset_summary" "$reset_manifest"
reset_classification="$(file_value_exact "$reset_summary" classification)"
case "$reset_classification" in
  tb321fu_m9713_frp_gate_f_recovery_reset_machine_human_pass)
    expect_value "$reset_summary" schema tb321fu_m9713_frp_gate_f_recovery_reset_v1
    expect_value "$reset_summary" userdata_format_count 1
    expect_value "$reset_summary" metadata_format_count 1
    expect_value "$reset_summary" data_wipe_complete_count 1
    for zero in data_wipe_failed_count post_wipe_failure_count label_failure_count \
      focused_avc_count sideload_entry_count wipe_operation_failure_count; do
      expect_value "$reset_summary" "$zero" 0
    done
    ;;
  tb321fu_m9713_frp_gate_f_recovery_reset_secure_shell_human_pass)
    expect_value "$reset_summary" schema tb321fu_m9713_frp_gate_f_recovery_reset_secure_shell_v1
    expect_value "$reset_summary" evidence_mode human_ui_plus_enforcing_secure_shell_plus_downstream_challenge
    expect_value "$reset_summary" secure_shell_recovery_sha256 "$reset_secure_shell_recovery_sha256"
    expect_value "$reset_summary" secure_shell_recovery_review_sha256 "$reset_secure_shell_review_sha256"
    expect_value "$reset_summary" recovery_physical_enable_policy_source /prop.default
    expect_value "$reset_summary" recovery_ui_reported_data_wipe_complete yes
    expect_value "$reset_summary" recovery_log_access denied_to_enforcing_uid_2000_shell
    expect_value "$reset_summary" userdata_format_count not_machine_observable
    expect_value "$reset_summary" metadata_format_count not_machine_observable
    expect_value "$reset_summary" data_wipe_complete_count human_observed_one
    expect_value "$reset_summary" wipe_failure_counters not_machine_observable
    expect_value "$reset_summary" downstream_frp_challenge_required yes
    ;;
  *) fail 'M9.713 reset classification is not reviewed' ;;
esac
expect_value "$reset_summary" serial "$serial"
expect_value "$reset_summary" authorization_sha256 "$authorization_sha256"
expect_value "$reset_summary" authorization_review_sha256 "$authorization_review_sha256"
expect_value "$reset_summary" host_gates_review_sha256 "$host_gates_review_sha256"
expect_value "$reset_summary" persistence_review_sha256 "$persistence_review_sha256"
expect_value "$reset_summary" observer_sha256 "$reset_observer_sha256"
expect_value "$reset_summary" observer_review_sha256 "$reset_review_sha256"
expect_value "$reset_summary" recovery_adb_uid 2000
expect_value "$reset_summary" recovery_selinux Enforcing
expect_value "$reset_summary" recovery_adb_physical_enable_after_wipe yes
expect_value "$reset_summary" recovery_ui_lineageos_confirmed yes
expect_value "$reset_summary" recovery_battery_value_plausible yes
expect_value "$reset_summary" developer_options_reports_bootloader_already_unlocked yes
expect_value "$reset_summary" oem_unlock_or_bootloader_lock_state_changed no
expect_value "$reset_summary" physical_recovery_factory_reset_count_performed 1
expect_value "$reset_summary" second_factory_reset_performed no
expect_value "$reset_summary" host_reboot none
expect_value "$reset_summary" host_factory_reset none
expect_value "$reset_summary" credential_material_received no
expect_value "$reset_summary" account_identifiers_stored no
expect_value "$reset_summary" raw_frp_access none
expect_value "$reset_summary" fastboot_contact none
expect_value "$reset_summary" partition_writes_by_host none
expect_value "$reset_summary" second_reset_authorized_by_this_output no
reset_finish_timestamp="$(file_value_exact "$reset_summary" finish_timestamp)"
reset_finish_epoch="$(timestamp_epoch "$reset_finish_timestamp" reset_finish_timestamp)"
now_epoch="$(date +%s)"
(( reset_finish_epoch <= now_epoch + 300 )) || fail 'M9.713 reset timestamp is in the future'
if [[ "$phase" == arm ]]; then
  (( now_epoch - reset_finish_epoch <= 900 )) ||
    fail 'M9.713 reset pass is older than 15 minutes at arm'
fi
reset_recovery_boot_id="$(file_value_exact "$reset_summary" recovery_boot_id)"
pre_reset_android_boot_id="$(file_value_exact "$reset_summary" android_pre_reset_boot_id)"
[[ "$reset_recovery_boot_id" =~ ^[0-9a-f-]{36}$ &&
   "$pre_reset_android_boot_id" =~ ^[0-9a-f-]{36}$ &&
   "$reset_recovery_boot_id" != "$pre_reset_android_boot_id" ]] ||
  fail 'M9.713 boot identities are invalid'

shell_value() {
  "$adb_bin" -s "$serial" shell "$1" 2>/dev/null | tr -d '\r' | sed -n '1p'
}

shell_output() {
  "$adb_bin" -s "$serial" shell "$1" 2>/dev/null | tr -d '\r'
}

live_account_count() {
  shell_value "dumpsys account | sed -n '/Account {name=.*type=com.google}/p' | sort -u | wc -l | tr -d '[:space:]'"
}

verify_recovery_identity() {
  local output="$1" state identity boot_id
  state="$("$adb_bin" -s "$serial" get-state 2>/dev/null | tr -d '\r')"
  [[ "$state" == device || "$state" == recovery ]] || fail 'serial-scoped Recovery ADB is unavailable'
  identity="$(shell_output 'id')"
  [[ "$identity" == uid=2000\(shell\)* && "$identity" == *'context=u:r:shell:s0'* ]] ||
    fail 'Recovery ADB is not uid-2000 shell'
  boot_id="$(shell_value 'cat /proc/sys/kernel/random/boot_id')"
  [[ "$boot_id" == "$reset_recovery_boot_id" ]] || fail 'live Recovery boot differs from M9.713 result'
  [[ "$(shell_value 'getprop init.svc.recovery')" == running &&
     "$(shell_value 'getprop ro.boot.slot_suffix')" == _a &&
     "$(shell_value 'getprop ro.product.device')" == TB321FU &&
     "$(shell_value 'getprop ro.lineage.device')" == kirby ]] ||
    fail 'live environment is not slot-A TB321FU/kirby Recovery'
  [[ "$(shell_value 'getprop ro.build.type')" == user &&
     "$(shell_value 'getprop ro.debuggable')" == 0 &&
     "$(shell_value 'getprop ro.secure')" == 1 &&
     "$(shell_value "grep -Fx 'ro.recovery.adb.require_physical_enable=1' /prop.default")" == ro.recovery.adb.require_physical_enable=1 &&
     "$(shell_value 'getenforce')" == Enforcing ]] ||
    fail 'Recovery security/default-off profile drifted'
  [[ "$(shell_value 'getprop init.svc.adbd')" == running &&
     "$(shell_value 'getprop init.svc.fastbootd')" != running ]] ||
    fail 'Recovery ADB/fastbootd state drifted'
  {
    printf 'recovery_adb_state=%s\n' "$state"
    printf 'recovery_boot_id=%s\n' "$boot_id"
    printf 'recovery_adb_uid=2000\n'
    printf 'recovery_adb_context=u:r:shell:s0\n'
    printf 'slot=_a\n'
    printf 'product_device=TB321FU\n'
    printf 'lineage_device=kirby\n'
    printf 'build_type=user\n'
    printf 'debuggable=0\n'
    printf 'secure=1\n'
    printf 'selinux=Enforcing\n'
    printf 'adbd=running\n'
    printf 'fastbootd=not_running\n'
  } > "$output"
}

if [[ "$phase" == arm ]]; then
  verify_recovery_identity "$artifact_dir/recovery_identity_arm.env"
  arm_timestamp="$(date --iso-8601=seconds)"
  {
    printf 'schema=tb321fu_m9714_frp_gate_f_setupwizard_recovery_arm_v1\n'
    printf 'classification=tb321fu_m9714_frp_gate_f_setupwizard_recovery_armed\n'
    printf 'arm_timestamp=%s\n' "$arm_timestamp"
    printf 'serial=%s\n' "$serial"
    printf 'authorization_sha256=%s\n' "$authorization_sha256"
    printf 'authorization_review_sha256=%s\n' "$authorization_review_sha256"
    printf 'host_gates_review_sha256=%s\n' "$host_gates_review_sha256"
    printf 'persistence_review_sha256=%s\n' "$persistence_review_sha256"
    printf 'reset_review_sha256=%s\n' "$reset_review_sha256"
    printf 'observer_sha256=%s\n' "$observer_sha256"
    printf 'observer_review_sha256=%s\n' "$observer_review_sha256"
    printf 'reset_summary_sha256=%s\n' "$(sha256sum "$reset_summary" | awk '{print $1}')"
    printf 'reset_manifest_sha256=%s\n' "$(sha256sum "$reset_manifest" | awk '{print $1}')"
    printf 'pre_reset_android_boot_id=%s\n' "$pre_reset_android_boot_id"
    printf 'recovery_boot_id=%s\n' "$reset_recovery_boot_id"
    printf 'developer_options_reports_bootloader_already_unlocked=yes\n'
    printf 'oem_unlock_or_bootloader_lock_state_changed=no\n'
    printf 'physical_recovery_factory_reset_count_performed=1\n'
    printf 'second_factory_reset_authorized=no\n'
    printf 'physical_reboot_system_selection_authorized=1\n'
    printf 'setupwizard_previous_owner_challenge_observation_required=yes\n'
    printf 'credential_entry=human_physical_once_only\n'
    printf 'first_credential_rejection_stop=required\n'
    printf 'final_host_normal_reboot_authorized_after_finish_preflight=1\n'
    printf 'raw_frp_access=none\n'
    printf 'next_action=human_physically_reboots_system_completes_owner_challenge_setup_home_play_and_enables_adb\n'
  } > "$artifact_dir/arm.env"
  chmod 0444 "$artifact_dir/arm.env" "$artifact_dir/recovery_identity_arm.env" \
    "$authorization_gate_output"
  cat <<EOF
classification=tb321fu_m9714_frp_gate_f_setupwizard_recovery_armed
serial=$serial
physical_action_required=reboot_system_then_complete_explicit_previous_owner_challenge
credential_entry=human_physical_once_only_do_not_disclose
final_normal_reboot=not_yet_dispatched
second_reset_authorized=no
raw_frp_access=none
EOF
  exit 0
fi

arm_file="$artifact_dir/arm.env"
[[ -f "$arm_file" && ! -L "$arm_file" ]] || fail 'arm record is missing'
expect_value "$arm_file" schema tb321fu_m9714_frp_gate_f_setupwizard_recovery_arm_v1
expect_value "$arm_file" classification tb321fu_m9714_frp_gate_f_setupwizard_recovery_armed
expect_value "$arm_file" serial "$serial"
expect_value "$arm_file" authorization_sha256 "$authorization_sha256"
expect_value "$arm_file" authorization_review_sha256 "$authorization_review_sha256"
expect_value "$arm_file" host_gates_review_sha256 "$host_gates_review_sha256"
expect_value "$arm_file" persistence_review_sha256 "$persistence_review_sha256"
expect_value "$arm_file" reset_review_sha256 "$reset_review_sha256"
expect_value "$arm_file" observer_sha256 "$observer_sha256"
expect_value "$arm_file" observer_review_sha256 "$observer_review_sha256"
expect_value "$arm_file" reset_summary_sha256 "$(sha256sum "$reset_summary" | awk '{print $1}')"
expect_value "$arm_file" reset_manifest_sha256 "$(sha256sum "$reset_manifest" | awk '{print $1}')"
expect_value "$arm_file" pre_reset_android_boot_id "$pre_reset_android_boot_id"
expect_value "$arm_file" recovery_boot_id "$reset_recovery_boot_id"
expect_value "$arm_file" developer_options_reports_bootloader_already_unlocked yes
expect_value "$arm_file" oem_unlock_or_bootloader_lock_state_changed no
expect_value "$arm_file" physical_recovery_factory_reset_count_performed 1
expect_value "$arm_file" second_factory_reset_authorized no
expect_value "$arm_file" physical_reboot_system_selection_authorized 1
expect_value "$arm_file" setupwizard_previous_owner_challenge_observation_required yes
expect_value "$arm_file" credential_entry human_physical_once_only
expect_value "$arm_file" first_credential_rejection_stop required
expect_value "$arm_file" final_host_normal_reboot_authorized_after_finish_preflight 1
expect_value "$arm_file" raw_frp_access none
arm_timestamp="$(file_value_exact "$arm_file" arm_timestamp)"
arm_epoch="$(timestamp_epoch "$arm_timestamp" arm_timestamp)"
now_epoch="$(date +%s)"
(( now_epoch - arm_epoch >= -300 && now_epoch - arm_epoch <= 14400 )) ||
  fail 'arm record is from the future or older than four hours'

retained_human_observation="$artifact_dir/human_observation.env"
[[ ! -e "$retained_human_observation" && ! -L "$retained_human_observation" ]] ||
  fail 'retained human-observation path already exists or is a symlink'
human_observation_source_sha256="$(sha256sum "$human_observation_file" | awk '{print $1}')"
human_observation_snapshot="$(<"$human_observation_file")"
if ! printf '%s\n' "$human_observation_snapshot" | awk '
  NR == 1 {ok = ($0 == "schema=tb321fu_m9714_frp_gate_f_setupwizard_recovery_human_observation_v1")}
  NR == 2 {ok = ok && ($0 ~ /^observation_timestamp=[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([+-][0-9]{2}:[0-9]{2}|Z)$/)}
  NR == 3 {ok = ok && ($0 ~ /^arm_record_sha256=[0-9a-f]{64}$/)}
  NR == 4 {ok = ok && ($0 == "recovery_reboot_system_selected_count=1")}
  NR == 5 {ok = ok && ($0 == "wifi_connected=yes")}
  NR == 6 {ok = ok && ($0 == "explicit_previous_account_owner_challenge_present=yes")}
  NR == 7 {ok = ok && ($0 == "generic_optional_google_signin_only=no")}
  NR == 8 {ok = ok && ($0 == "credential_entry_attempt_count=1")}
  NR == 9 {ok = ok && ($0 == "credential_rejection_count=0")}
  NR == 10 {ok = ok && ($0 == "prior_account_accepted=yes")}
  NR == 11 {ok = ok && ($0 == "second_factor_completed_if_requested=yes")}
  NR == 12 {ok = ok && ($0 == "home_reached=yes")}
  NR == 13 {ok = ok && ($0 == "developer_options_and_adb_reenabled=yes")}
  NR == 14 {ok = ok && ($0 == "developer_options_reports_bootloader_already_unlocked=yes")}
  NR == 15 {ok = ok && ($0 == "play_authenticated_account_visible_without_identifier=yes")}
  NR == 16 {ok = ok && ($0 == "play_catalog_query_succeeded=yes")}
  NR == 17 {ok = ok && ($0 == "credential_material_disclosed=no")}
  NR == 18 {ok = ok && ($0 == "account_identifier_recorded=no")}
  NR == 19 {ok = ok && ($0 == "second_factory_reset_performed=no")}
  NR == 20 {ok = ok && ($0 == "sideload_fastbootd_stock_flash_or_bypass_attempted=no")}
  NR == 21 {ok = ok && ($0 == "raw_frp_operation_performed=no")}
  END {exit !(ok && NR == 21)}
'; then
  fail 'human observation is not the exact safe ordered twenty-one-line schema'
fi
printf '%s\n' "$human_observation_snapshot" > "$retained_human_observation"
chmod 0444 "$retained_human_observation"
[[ "$(sha256sum "$retained_human_observation" | awk '{print $1}')" == \
   "$human_observation_source_sha256" ]] ||
  fail 'human observation changed during capture or lacks canonical final newline'
human_observation_file="$retained_human_observation"

[[ "$(wc -l < "$human_observation_file" | tr -d '[:space:]')" == 21 ]] ||
  fail 'human observation must contain exactly twenty-one schema-bound lines'
if awk -F= '$1 !~ /^(schema|observation_timestamp|arm_record_sha256|recovery_reboot_system_selected_count|wifi_connected|explicit_previous_account_owner_challenge_present|generic_optional_google_signin_only|credential_entry_attempt_count|credential_rejection_count|prior_account_accepted|second_factor_completed_if_requested|home_reached|developer_options_and_adb_reenabled|developer_options_reports_bootloader_already_unlocked|play_authenticated_account_visible_without_identifier|play_catalog_query_succeeded|credential_material_disclosed|account_identifier_recorded|second_factory_reset_performed|sideload_fastbootd_stock_flash_or_bypass_attempted|raw_frp_operation_performed)$/ {bad++} END {exit bad != 0}' \
  "$human_observation_file"; then
  :
else
  fail 'human observation contains an unknown key or malformed line'
fi
expect_value "$human_observation_file" schema tb321fu_m9714_frp_gate_f_setupwizard_recovery_human_observation_v1
expect_value "$human_observation_file" arm_record_sha256 "$(sha256sum "$arm_file" | awk '{print $1}')"
expect_value "$human_observation_file" recovery_reboot_system_selected_count 1
expect_value "$human_observation_file" wifi_connected yes
expect_value "$human_observation_file" explicit_previous_account_owner_challenge_present yes
expect_value "$human_observation_file" generic_optional_google_signin_only no
expect_value "$human_observation_file" credential_entry_attempt_count 1
expect_value "$human_observation_file" credential_rejection_count 0
expect_value "$human_observation_file" prior_account_accepted yes
expect_value "$human_observation_file" second_factor_completed_if_requested yes
expect_value "$human_observation_file" home_reached yes
expect_value "$human_observation_file" developer_options_and_adb_reenabled yes
expect_value "$human_observation_file" developer_options_reports_bootloader_already_unlocked yes
expect_value "$human_observation_file" play_authenticated_account_visible_without_identifier yes
expect_value "$human_observation_file" play_catalog_query_succeeded yes
expect_value "$human_observation_file" credential_material_disclosed no
expect_value "$human_observation_file" account_identifier_recorded no
expect_value "$human_observation_file" second_factory_reset_performed no
expect_value "$human_observation_file" sideload_fastbootd_stock_flash_or_bypass_attempted no
expect_value "$human_observation_file" raw_frp_operation_performed no
observation_timestamp="$(file_value_exact "$human_observation_file" observation_timestamp)"
observation_epoch="$(timestamp_epoch "$observation_timestamp" observation_timestamp)"
now_epoch="$(date +%s)"
(( observation_epoch >= arm_epoch && observation_epoch <= now_epoch + 300 &&
   now_epoch - observation_epoch <= 14400 )) ||
  fail 'human observation is before arm, from the future, or older than four hours'
human_observation_sha256="$(sha256sum "$human_observation_file" | awk '{print $1}')"

finish_attempt_timestamp="$(date --iso-8601=seconds)"
{
  printf 'schema=tb321fu_m9714_frp_gate_f_setupwizard_recovery_finish_attempt_v1\n'
  printf 'classification=tb321fu_m9714_frp_gate_f_setupwizard_recovery_finish_attempt_frozen\n'
  printf 'finish_attempt_timestamp=%s\n' "$finish_attempt_timestamp"
  printf 'serial=%s\n' "$serial"
  printf 'arm_record_sha256=%s\n' "$(sha256sum "$arm_file" | awk '{print $1}')"
  printf 'human_observation_sha256=%s\n' "$human_observation_sha256"
  printf 'observer_sha256=%s\n' "$observer_sha256"
  printf 'observer_review_sha256=%s\n' "$observer_review_sha256"
  printf 'finish_attempt_count=1\n'
  printf 'final_normal_reboot_count_authorized=1\n'
  printf 'automatic_retry_authorized=no\n'
  printf 'second_factory_reset_authorized=no\n'
} > "$artifact_dir/finish_attempt.env"
chmod 0444 "$artifact_dir/finish_attempt.env"
sync "$artifact_dir/finish_attempt.env" 2>/dev/null || sync

runtime_value() {
  local command="$1" expected="$2" label="$3"
  [[ "$(shell_value "$command")" == "$expected" ]] || fail "$label mismatch"
}

verify_android_runtime() {
  local phase_label="$1" expected_boot_id="$2" expected_pid="$3" expected_accounts="$4"
  local identity boot_id pid account_count service_state snapshot_state frp_label
  [[ "$("$adb_bin" -s "$serial" get-state 2>/dev/null)" == device ]] ||
    fail "$phase_label serial-scoped Android ADB is unavailable"
  identity="$(shell_output 'id')"
  [[ "$identity" == uid=2000\(shell\)* && "$identity" == *'context=u:r:shell:s0'* ]] ||
    fail "$phase_label Android ADB is not uid-2000 shell"
  boot_id="$(shell_value 'cat /proc/sys/kernel/random/boot_id')"
  [[ "$boot_id" =~ ^[0-9a-f-]{36}$ && "$boot_id" != "$reset_recovery_boot_id" &&
     "$boot_id" != "$pre_reset_android_boot_id" ]] ||
    fail "$phase_label Android boot ID is invalid or not post-reset"
  [[ -z "$expected_boot_id" || "$boot_id" == "$expected_boot_id" ]] ||
    fail "$phase_label Android boot ID mismatch"
  pid="$(shell_value 'pidof system_server')"
  [[ "$pid" =~ ^[0-9]+$ ]] || fail "$phase_label system_server PID is invalid"
  [[ -z "$expected_pid" || "$pid" == "$expected_pid" ]] ||
    fail "$phase_label system_server PID mismatch"
  runtime_value 'getprop sys.boot_completed' 1 "$phase_label boot completion"
  runtime_value 'am get-started-user-state 0' RUNNING_UNLOCKED "$phase_label user 0 state"
  [[ "$(shell_value 'getprop init.svc.recovery')" != running ]] ||
    fail "$phase_label is still Recovery"
  runtime_value 'getprop ro.boot.slot_suffix' _a "$phase_label slot"
  runtime_value 'getprop ro.product.device' TB321FU "$phase_label product device"
  runtime_value 'getprop ro.product.system.device' kirby "$phase_label system device"
  runtime_value 'getprop ro.build.type' user "$phase_label build type"
  runtime_value 'getprop ro.debuggable' 0 "$phase_label debuggable"
  runtime_value 'getenforce' Enforcing "$phase_label SELinux"
  runtime_value 'getprop ro.crypto.state' encrypted "$phase_label encryption"
  runtime_value 'getprop ro.vendor.build.version.incremental' "$expected_vendor_incremental" \
    "$phase_label vendor carrier"
  runtime_value 'getprop ro.frp.pst' /dev/block/bootdevice/by-name/frp "$phase_label FRP property"
  runtime_value 'readlink -f /dev/block/bootdevice/by-name/frp' /dev/block/sda9 "$phase_label FRP target"
  frp_label="$(shell_value "stat -c '%A %U %G %C' /dev/block/sda9")"
  [[ "$frp_label" == 'brw------- system system u:object_r:frp_block_device:s0' ]] ||
    fail "$phase_label FRP node label drifted"
  runtime_value 'getprop ro.boot.vbmeta.digest' "$expected_vbmeta_digest" "$phase_label AVB digest"
  runtime_value 'getprop ro.boot.vbmeta.size' 16896 "$phase_label AVB size"
  runtime_value 'getprop ro.boot.verifiedbootstate' orange "$phase_label verified boot state"
  runtime_value 'getprop ro.boot.vbmeta.device_state' unlocked "$phase_label vbmeta device state"
  [[ -z "$(shell_value 'getprop ro.boot.flash.locked')" ]] ||
    fail "$phase_label flash-locked property drifted"
  snapshot_state="$(shell_value 'getprop ro.virtual_ab.snapshot_merge_status')"
  [[ -z "$snapshot_state" || "$snapshot_state" == none ]] ||
    fail "$phase_label snapshot state is nonterminal"
  runtime_value 'settings get secure user_setup_complete' 1 "$phase_label setup state"
  runtime_value 'settings get global device_provisioned' 1 "$phase_label provisioned state"
  account_count="$(live_account_count)"
  [[ "$account_count" =~ ^[0-9]+$ && "$account_count" -ge 1 ]] ||
    fail "$phase_label has no Google account"
  [[ -z "$expected_accounts" || "$account_count" == "$expected_accounts" ]] ||
    fail "$phase_label Google-account count drifted"
  service_state="$("$adb_bin" -s "$serial" shell service check persistent_data_block \
    2>&1 | tr -d '\r')"
  [[ "$service_state" == 'Service persistent_data_block: found' ]] ||
    fail "$phase_label persistent_data_block service is unavailable"
  for package in com.google.android.gms com.google.android.gsf com.android.vending \
    com.google.android.setupwizard; do
    package_count="$(shell_value "pm path $package | sed -n 's/^package://p' | wc -l | tr -d '[:space:]'")"
    [[ "$package_count" =~ ^[0-9]+$ && "$package_count" -ge 1 ]] ||
      fail "$phase_label required system package is absent: $package"
  done
  printf '%s;%s;%s\n' "$boot_id" "$pid" "$account_count"
}

capture_filtered() {
  local output="$1" stderr="$2" marker="$3" mode="$4"
  [[ ! -e "$marker" && ! -L "$output" && ! -L "$stderr" ]] ||
    fail 'filtered-log output path is preexisting or a symlink'
  case "$mode" in
    frp)
      "$adb_bin" -s "$serial" logcat -b all -d -v threadtime \
        'PersistentDataBlockService:*' 'FactoryResetProtectionManager:*' \
        'FRP:*' 'LockSettingsService:*' 'auditd:*' '*:S' 2> "$stderr"
      ;;
    crash)
      "$adb_bin" -s "$serial" logcat -b crash -d -v threadtime 2> "$stderr" |
        awk '/Process: (com\.google\.android\.setupwizard|com\.android\.setupwizard|system_server)/'
      ;;
    events)
      "$adb_bin" -s "$serial" logcat -b events -d -v threadtime 2> "$stderr" |
        awk '/boot_progress_(system_run|pms_start|ams_ready|enable_screen)/'
      ;;
    *) fail 'internal filtered-log mode is invalid' ;;
  esac | awk -v marker="$marker" '
    /Account \{name=/ || /[[:alnum:]._%+-]+@[[:alnum:]-]+(\.[[:alnum:]-]+)*\.[[:alpha:]][[:alpha:]]+/ {
      if (!marked) {
        print "pii_detected=yes" > marker
        close(marker)
        marked = 1
      }
      next
    }
    { print }
  ' > "$output" || fail "$mode filtered logcat capture failed"
  [[ ! -e "$marker" ]] || fail "$mode log contained an account-like identifier discarded before storage"
}

evaluate_boot_logs() {
  local prefix="$1" frp_log="$2" crash_log="$3" events_log="$4"
  local pdb_signal missing_service missing_wrapper failed_set pdb_ef avc
  local accountless_clear deactivated setup_fatal system_server_fatal system_runs
  pdb_signal="$(grep -Fc 'PersistentDataBlockService:' "$frp_log" || true)"
  missing_service="$(grep -Fc 'No service published for: persistent_data_block' "$frp_log" || true)"
  missing_wrapper="$(grep -Fc 'Manager wrapper not available: persistent_data_block' "$frp_log" || true)"
  failed_set="$(grep -Eic '(Failed to set FRP secret|Cannot set FRP secret|FactoryResetProtectionManager.*(fail|error))' "$frp_log" || true)"
  pdb_ef="$(grep -Ec ' [EF] PersistentDataBlockService:' "$frp_log" || true)"
  avc="$(grep -Eic 'avc: *denied.*(frp_block_device|persistent_data_block|/dev/block/.*/frp)' "$frp_log" || true)"
  accountless_clear="$(grep -Eic '(No LSKF is set, clearing accounts for FRP|Attempting to clear FRP secret because no accounts were given)' "$frp_log" || true)"
  deactivated="$(grep -Fc 'FRP secret matched, FRP deactivated.' "$frp_log" || true)"
  setup_fatal="$(grep -Eic 'Process: (com\.google\.android\.setupwizard|com\.android\.setupwizard)' "$crash_log" || true)"
  system_server_fatal="$(grep -Eic 'Process: system_server' "$crash_log" || true)"
  system_runs="$(grep -Ec 'boot_progress_system_run' "$events_log" || true)"
  [[ "$missing_service" == 0 && "$missing_wrapper" == 0 && "$failed_set" == 0 &&
     "$pdb_ef" == 0 && "$avc" == 0 && "$setup_fatal" == 0 &&
     "$system_server_fatal" == 0 && "$system_runs" == 1 ]] ||
    fail "$prefix logs contain a missing service/wrapper, PDB failure, focused AVC, SetupWizard/system_server fatal, or system_server restart"
  {
    printf '%s_pdb_log_signal_count=%s\n' "$prefix" "$pdb_signal"
    printf '%s_missing_service_count=0\n' "$prefix"
    printf '%s_missing_wrapper_count=0\n' "$prefix"
    printf '%s_failed_set_count=0\n' "$prefix"
    printf '%s_pdb_error_fatal_count=0\n' "$prefix"
    printf '%s_focused_avc_count=0\n' "$prefix"
    printf '%s_accountless_clear_count=%s\n' "$prefix" "$accountless_clear"
    printf '%s_frp_deactivated_log_count=%s\n' "$prefix" "$deactivated"
    printf '%s_setupwizard_fatal_count=0\n' "$prefix"
    printf '%s_system_server_fatal_count=0\n' "$prefix"
    printf '%s_boot_progress_system_run_count=1\n' "$prefix"
  } > "$artifact_dir/${prefix}_log_counts.env"
}

pre_fields="$(verify_android_runtime post_setup '' '' '')"
IFS=';' read -r setup_boot_id setup_system_server_pid google_account_count <<< "$pre_fields"
capture_filtered "$artifact_dir/post_setup_frp_filtered.txt" \
  "$artifact_dir/post_setup_frp_filtered.stderr" "$artifact_dir/post_setup_frp_pii.env" frp
capture_filtered "$artifact_dir/post_setup_crash_buffer.txt" \
  "$artifact_dir/post_setup_crash_buffer.stderr" "$artifact_dir/post_setup_crash_pii.env" crash
capture_filtered "$artifact_dir/post_setup_boot_events.txt" \
  "$artifact_dir/post_setup_boot_events.stderr" "$artifact_dir/post_setup_events_pii.env" events
evaluate_boot_logs post_setup "$artifact_dir/post_setup_frp_filtered.txt" \
  "$artifact_dir/post_setup_crash_buffer.txt" "$artifact_dir/post_setup_boot_events.txt"

{
  printf 'schema=tb321fu_m9714_frp_gate_f_post_setup_pre_reboot_v1\n'
  printf 'classification=tb321fu_m9714_frp_gate_f_post_setup_pre_reboot_pass\n'
  printf 'timestamp=%s\n' "$(date --iso-8601=seconds)"
  printf 'serial=%s\n' "$serial"
  printf 'boot_id=%s\n' "$setup_boot_id"
  printf 'system_server_pid=%s\n' "$setup_system_server_pid"
  printf 'google_account_count=%s\n' "$google_account_count"
  printf 'account_identifiers_stored=no\n'
  printf 'human_observation_sha256=%s\n' "$human_observation_sha256"
  printf 'explicit_previous_account_owner_challenge_present=yes\n'
  printf 'credential_entry_attempt_count=1\n'
  printf 'credential_rejection_count=0\n'
  printf 'prior_account_accepted=yes\n'
  printf 'home_reached=yes\n'
  printf 'play_authenticated_catalog_query_succeeded=yes\n'
  printf 'developer_options_reports_bootloader_already_unlocked=yes\n'
  printf 'oem_unlock_or_bootloader_lock_state_changed=no\n'
  printf 'second_factory_reset_performed=no\n'
  printf 'raw_frp_access=none\n'
} > "$artifact_dir/post_setup_pre_reboot.env"
chmod 0444 "$artifact_dir/post_setup_pre_reboot.env" "$artifact_dir"/post_setup_*.txt \
  "$artifact_dir"/post_setup_*.stderr "$artifact_dir/post_setup_log_counts.env" \
  "$authorization_gate_output"

[[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$setup_boot_id" &&
   "$(shell_value 'pidof system_server')" == "$setup_system_server_pid" &&
   "$(shell_value 'am get-started-user-state 0')" == RUNNING_UNLOCKED &&
   "$(live_account_count)" == "$google_account_count" &&
   "$("$adb_bin" -s "$serial" get-state 2>/dev/null)" == device ]] ||
  fail 'post-setup Android runtime changed before final reboot dispatch'

dispatch_timestamp="$(date --iso-8601=seconds)"
{
  printf 'schema=tb321fu_m9714_frp_gate_f_final_reboot_dispatch_v1\n'
  printf 'classification=tb321fu_m9714_frp_gate_f_final_reboot_dispatch_frozen\n'
  printf 'dispatch_timestamp=%s\n' "$dispatch_timestamp"
  printf 'serial=%s\n' "$serial"
  printf 'pre_reboot_boot_id=%s\n' "$setup_boot_id"
  printf 'reboot_command=adb_-s_HA2C5K1V_reboot\n'
  printf 'reboot_command_invocation_count=1\n'
  printf 'automatic_retry_authorized=no\n'
  printf 'recovery_target=none\n'
  printf 'factory_reset=none\n'
} > "$artifact_dir/final_reboot_dispatch.env"
chmod 0444 "$artifact_dir/final_reboot_dispatch.env"
sync "$artifact_dir/post_setup_pre_reboot.env" "$artifact_dir/final_reboot_dispatch.env" \
  2>/dev/null || sync
reboot_dispatched=yes

set +e
"$adb_bin" -s "$serial" reboot
reboot_rc=$?
set -e
printf 'adb_reboot_rc=%s\n' "$reboot_rc" > "$artifact_dir/final_reboot_command_result.env"
chmod 0444 "$artifact_dir/final_reboot_command_result.env"
[[ "$reboot_rc" == 0 ]] ||
  fail 'the single final reboot command returned nonzero; automatic retry is prohibited'

deadline=$((SECONDS + timeout_seconds))
final_boot_id=""
while (( SECONDS < deadline )); do
  if [[ "$("$adb_bin" -s "$serial" get-state 2>/dev/null || true)" == device ]]; then
    candidate_boot_id="$(shell_value 'cat /proc/sys/kernel/random/boot_id')"
    if [[ -n "$candidate_boot_id" && "$candidate_boot_id" != "$setup_boot_id" ]]; then
      final_boot_id="$candidate_boot_id"
      break
    fi
  fi
  sleep 1
done
[[ "$final_boot_id" =~ ^[0-9a-f-]{36}$ && "$final_boot_id" != "$reset_recovery_boot_id" &&
   "$final_boot_id" != "$pre_reset_android_boot_id" ]] ||
  fail 'a new final Android boot ID did not appear before timeout'

while (( SECONDS < deadline )); do
  [[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$final_boot_id" ]] ||
    fail 'boot ID changed again while waiting for final boot completion'
  [[ "$(shell_value 'getprop sys.boot_completed')" == 1 ]] && break
  sleep 1
done
[[ "$(shell_value 'getprop sys.boot_completed')" == 1 ]] ||
  fail 'final Android boot did not complete before timeout'

printf '%s\n' \
  'Gate F final reboot: unlock the tablet physically if requested; do not disclose any credential.' \
  >&2
while (( SECONDS < deadline )); do
  [[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$final_boot_id" ]] ||
    fail 'boot ID changed while waiting for final physical unlock'
  [[ "$(shell_value 'am get-started-user-state 0')" == RUNNING_UNLOCKED ]] && break
  sleep 1
done
[[ "$(shell_value 'am get-started-user-state 0')" == RUNNING_UNLOCKED ]] ||
  fail 'user 0 did not become RUNNING_UNLOCKED after the final reboot'

final_pid="$(shell_value 'pidof system_server')"
final_fields="$(verify_android_runtime final_reboot "$final_boot_id" "$final_pid" "$google_account_count")"
IFS=';' read -r verified_final_boot verified_final_pid verified_final_accounts <<< "$final_fields"
[[ "$verified_final_boot" == "$final_boot_id" && "$verified_final_pid" == "$final_pid" &&
   "$verified_final_accounts" == "$google_account_count" ]] ||
  fail 'final runtime verifier returned inconsistent identity'
capture_filtered "$artifact_dir/final_reboot_frp_filtered.txt" \
  "$artifact_dir/final_reboot_frp_filtered.stderr" "$artifact_dir/final_reboot_frp_pii.env" frp
capture_filtered "$artifact_dir/final_reboot_crash_buffer.txt" \
  "$artifact_dir/final_reboot_crash_buffer.stderr" "$artifact_dir/final_reboot_crash_pii.env" crash
capture_filtered "$artifact_dir/final_reboot_boot_events.txt" \
  "$artifact_dir/final_reboot_boot_events.stderr" "$artifact_dir/final_reboot_events_pii.env" events
evaluate_boot_logs final_reboot "$artifact_dir/final_reboot_frp_filtered.txt" \
  "$artifact_dir/final_reboot_crash_buffer.txt" "$artifact_dir/final_reboot_boot_events.txt"

sleep "$stability_seconds"
[[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$final_boot_id" &&
   "$(shell_value 'pidof system_server')" == "$final_pid" &&
   "$(shell_value 'am get-started-user-state 0')" == RUNNING_UNLOCKED &&
   "$(live_account_count)" == "$google_account_count" &&
   "$("$adb_bin" -s "$serial" get-state 2>/dev/null)" == device ]] ||
  fail 'final Android runtime changed during the stability window'

finish_timestamp="$(date --iso-8601=seconds)"
{
  printf 'schema=tb321fu_m9714_frp_gate_f_setupwizard_recovery_v1\n'
  printf 'classification=tb321fu_m9714_frp_gate_f_setupwizard_recovery_machine_human_pass\n'
  printf 'arm_timestamp=%s\n' "$arm_timestamp"
  printf 'human_observation_timestamp=%s\n' "$observation_timestamp"
  printf 'finish_attempt_timestamp=%s\n' "$finish_attempt_timestamp"
  printf 'dispatch_timestamp=%s\n' "$dispatch_timestamp"
  printf 'finish_timestamp=%s\n' "$finish_timestamp"
  printf 'serial=%s\n' "$serial"
  printf 'authorization_sha256=%s\n' "$authorization_sha256"
  printf 'authorization_review_sha256=%s\n' "$authorization_review_sha256"
  printf 'host_gates_review_sha256=%s\n' "$host_gates_review_sha256"
  printf 'persistence_review_sha256=%s\n' "$persistence_review_sha256"
  printf 'reset_review_sha256=%s\n' "$reset_review_sha256"
  printf 'observer_sha256=%s\n' "$observer_sha256"
  printf 'observer_review_sha256=%s\n' "$observer_review_sha256"
  printf 'reset_summary_sha256=%s\n' "$(sha256sum "$reset_summary" | awk '{print $1}')"
  printf 'reset_manifest_sha256=%s\n' "$(sha256sum "$reset_manifest" | awk '{print $1}')"
  printf 'human_observation_sha256=%s\n' "$human_observation_sha256"
  printf 'pre_reset_android_boot_id=%s\n' "$pre_reset_android_boot_id"
  printf 'recovery_boot_id=%s\n' "$reset_recovery_boot_id"
  printf 'post_setup_boot_id=%s\n' "$setup_boot_id"
  printf 'final_reboot_boot_id=%s\n' "$final_boot_id"
  printf 'post_setup_system_server_pid=%s\n' "$setup_system_server_pid"
  printf 'final_reboot_system_server_pid=%s\n' "$final_pid"
  printf 'google_account_count=%s\n' "$google_account_count"
  printf 'account_identifiers_stored=no\n'
  printf 'explicit_previous_account_owner_challenge_present=yes\n'
  printf 'generic_optional_google_signin_only=no\n'
  printf 'credential_entry_attempt_count=1\n'
  printf 'credential_rejection_count=0\n'
  printf 'prior_account_accepted=yes\n'
  printf 'home_reached=yes\n'
  printf 'play_authenticated_catalog_query_succeeded=yes\n'
  printf 'developer_options_reports_bootloader_already_unlocked=yes\n'
  printf 'oem_unlock_or_bootloader_lock_state_changed=no\n'
  printf 'setup_complete=1\n'
  printf 'device_provisioned=1\n'
  printf 'persistent_data_block_service=found\n'
  printf 'final_normal_reboot_invocation_count=1\n'
  printf 'automatic_reboot_retry=none\n'
  cat "$artifact_dir/post_setup_log_counts.env"
  cat "$artifact_dir/final_reboot_log_counts.env"
  printf 'system_server_stability_seconds=%s\n' "$stability_seconds"
  printf 'credential_material_received=no\n'
  printf 'second_factory_reset_performed=no\n'
  printf 'raw_frp_access=none\n'
  printf 'fastboot_contact=none\n'
  printf 'partition_writes=none\n'
  printf 'clean_build=none\n'
  printf 'ccache_change=none\n'
  printf 'security_frp_001_machine_human_gate_f=pass_pending_final_codex_audit\n'
} > "$artifact_dir/summary.env"

chmod 0444 "$artifact_dir"/*.env "$artifact_dir"/*.txt "$artifact_dir"/*.stderr
sha256sum "$artifact_dir"/* > "$artifact_dir/artifact_sha256.txt"
chmod 0444 "$artifact_dir/artifact_sha256.txt"
sed -n '1,180p' "$artifact_dir/summary.env"
