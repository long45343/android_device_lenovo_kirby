#!/usr/bin/env bash
set -euo pipefail

phase=""
authorization_file=""
authorization_review_file=""
host_gates_review_file=""
persistence_review_file=""
persistence_dir=""
observer_review_file=""
human_observation_file=""
artifact_dir=""

script_dir="$(cd "$(dirname "$0")" && pwd)"
authorization_gate="$script_dir/tb321fu_frp_gate_f_authorization_gate.sh"
safe_logcat="$script_dir/tb321fu_frp_gate_f_safe_logcat.sh"
preflight="$script_dir/tb321fu_frp_gate_f_preflight.sh"
pin_observer="$script_dir/tb321fu_frp_gate_f_pin_observer.sh"
persistence_executor="$script_dir/tb321fu_frp_gate_f_persistence_reboot.sh"
runbook="$script_dir/../documents/20260812_m9.710_frp_gate_f_authorization_runbook.md"
runbook_sha256='0fe0f695d31f899ed78e2b2e9da261420983dce8d25e5b05bbba27c07d202338'
artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'
serial='HA2C5K1V'
expected_vbmeta_digest='bb8bf60bf157bc8254d9faec1f5ab5adeea6346c3adb59fccf66305a30610234'
expected_vendor_incremental='1786501616'
expected_recovery='/mnt/ssd2/tb321fu_image_backups/m9682_recovery_battery_policy_fix_20260811_kkSggz/recovery.img'
expected_recovery_sha256='776f647d4e84426d308671632522633a23afc18134a049b7d307019aff0fc136'
recovery_authority="$script_dir/../documents/20260811_m9.680_recovery_battery_fastbootd_identity.md"
recovery_authority_sha256='50a39f036aa5294dd54d924608f1dde202062c42e6a8c47267532562868ec4cc'
adb_bin="$(command -v adb || true)"

usage() {
  cat <<'EOF'
Usage:
  tb321fu_frp_gate_f_recovery_reset_observer.sh --phase arm|finish \
    --authorization FILE --authorization-review FILE \
    --host-gates-review FILE --persistence-review FILE \
    --persistence-dir DIRECTORY --observer-review FILE \
    --artifact-dir DIRECTORY [--human-observation FILE]

arm validates the full Gate F authorization/review chain and a recent exact
M9.712 persistence-reboot pass on the same Android boot. It then freezes a
one-shot record instructing the human to enter the qualified Recovery and
perform exactly one physical factory reset. arm does not reboot or reset.

After Recovery reports completion, the human physically confirms the LineageOS
Recovery UI and a plausible battery value, selects Advanced -> Enable ADB, and
supplies a PII-free ten-line observation file. finish uses only
serial-scoped read-only ADB to capture /tmp/recovery.log and validate one
userdata/metadata wipe, metadata OTA preparation, no failure/AVC/sideload, and
ADB enablement after completion. It does not reboot to Android; that remains a
physical menu action. Neither phase accesses raw FRP or credentials.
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
  printf 'Gate F Recovery reset observer: %s\n' "$message" >&2
  if safe_artifact_dir; then
    {
      printf 'classification=tb321fu_m9713_frp_gate_f_recovery_reset_observer_fail\n'
      printf 'phase=%s\n' "${phase:-unknown}"
      printf 'finish_timestamp=%s\n' "$(date --iso-8601=seconds)"
      printf 'failure=%s\n' "${message//$'\n'/ }"
      printf 'host_reboot=none\n'
      printf 'host_factory_reset=none\n'
      printf 'credential_material_received=no\n'
      printf 'account_identifiers_stored=no\n'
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
    --persistence-dir) persistence_dir="${2:?missing --persistence-dir value}"; shift 2 ;;
    --observer-review) observer_review_file="${2:?missing --observer-review value}"; shift 2 ;;
    --human-observation) human_observation_file="${2:?missing --human-observation value}"; shift 2 ;;
    --artifact-dir) artifact_dir="${2:?missing --artifact-dir value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) fail "unknown option: $1" ;;
  esac
done

case "$phase" in arm|finish) ;; *) fail '--phase must be arm or finish' ;; esac
for pair in \
  "authorization:$authorization_file" \
  "authorization-review:$authorization_review_file" \
  "host-gates-review:$host_gates_review_file" \
  "persistence-review:$persistence_review_file" \
  "observer-review:$observer_review_file"; do
  label="${pair%%:*}"
  file="${pair#*:}"
  [[ -n "$file" && -f "$file" && ! -L "$file" ]] ||
    fail "--$label must name a non-symlink regular file"
done
[[ -n "$persistence_dir" && -d "$persistence_dir" && ! -L "$persistence_dir" ]] ||
  fail '--persistence-dir must name a non-symlink directory'
[[ -n "$artifact_dir" && "$artifact_dir" == /* ]] || fail '--artifact-dir must be absolute'
if [[ "$phase" == finish ]]; then
  [[ -n "$human_observation_file" && -f "$human_observation_file" &&
     ! -L "$human_observation_file" ]] ||
    fail 'finish requires --human-observation as a non-symlink regular file'
else
  [[ -z "$human_observation_file" ]] || fail 'arm does not accept --human-observation'
fi
[[ -x "$authorization_gate" && -x "$safe_logcat" && -x "$preflight" &&
   -x "$pin_observer" && -x "$persistence_executor" ]] ||
  fail 'a reviewed Gate F dependency is missing or not executable'
[[ -n "$adb_bin" && -x "$adb_bin" ]] || fail 'adb is unavailable'
[[ -f "$runbook" && ! -L "$runbook" &&
   "$(sha256sum "$runbook" | awk '{print $1}')" == "$runbook_sha256" ]] ||
  fail 'M9.710 runbook is missing or drifted'
[[ -f "$expected_recovery" && ! -L "$expected_recovery" &&
   "$(sha256sum "$expected_recovery" | awk '{print $1}')" == "$expected_recovery_sha256" &&
   "$(stat -c '%s' "$expected_recovery")" == 104857600 ]] ||
  fail 'qualified M9.682 Recovery host image is missing or drifted'
[[ -f "$recovery_authority" && ! -L "$recovery_authority" &&
   "$(sha256sum "$recovery_authority" | awk '{print $1}')" == "$recovery_authority_sha256" ]] ||
  fail 'M9.682 installed-Recovery authority is missing or drifted'

authorization_file="$(realpath "$authorization_file")"
authorization_review_file="$(realpath "$authorization_review_file")"
host_gates_review_file="$(realpath "$host_gates_review_file")"
persistence_review_file="$(realpath "$persistence_review_file")"
persistence_dir="$(realpath "$persistence_dir")"
observer_review_file="$(realpath "$observer_review_file")"
[[ "$phase" == finish ]] && human_observation_file="$(realpath "$human_observation_file")"
for file in "$host_gates_review_file" "$persistence_review_file" "$observer_review_file"; do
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
validate_review_file "$observer_review_file" \
  codex_m9713_recovery_reset_observer_final_audit.txt observer-review
host_gates_review_sha256_initial="$(sha256sum "$host_gates_review_file" | awk '{print $1}')"
persistence_review_sha256_initial="$(sha256sum "$persistence_review_file" | awk '{print $1}')"
observer_review_sha256_initial="$(sha256sum "$observer_review_file" | awk '{print $1}')"
[[ "$(realpath "$(dirname "$persistence_dir")")" == "$artifact_root" ]] ||
  fail 'persistence artifact must be a direct child of the frozen M9.709 artifact root'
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
  [[ "$(find "$artifact_dir" -mindepth 1 -maxdepth 1 -type f -printf '%f\n' | sort | \
    tr '\n' ',')" == 'arm.env,authorization_gate_arm.env,pdb_safe_status_arm.txt,' ]] ||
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
  local directory="$1" summary="$2" manifest="$3" manifest_count actual_count file absolute_file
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
  "MAPPED_OBSERVER_SHA256:$observer_sha256" \
  "MAPPED_RUNBOOK_SHA256:$runbook_sha256" \
  "MAPPED_M9711_HOST_GATES_REVIEW_SHA256:$host_gates_review_sha256" \
  "MAPPED_M9712_PERSISTENCE_REVIEW_SHA256:$persistence_review_sha256" \
  "MAPPED_M9682_RECOVERY_AUTHORITY_SHA256:$recovery_authority_sha256" \
  "PERSISTENCE_PASS_DIGEST_BINDING:required" \
  "FACTORY_RESET_EXECUTION:human_physical_only" \
  "FACTORY_RESET_COUNT:exactly_one" \
  "RECOVERY_ADB_ENABLE:human_physical_after_wipe_only" \
  "HOST_REBOOT:prohibited" \
  "SECOND_RESET_BOUNDARY:prohibited" \
  "RAW_FRP_BOUNDARY:prohibited" \
  "FASTBOOT_BOUNDARY:prohibited" \
  "CLEAN_BUILD_BOUNDARY:prohibited"; do
  review_value_exact "$observer_review_file" "${mapping%%:*}" "${mapping#*:}"
done
observer_review_sha256="$(sha256sum "$observer_review_file" | awk '{print $1}')"
[[ "$observer_review_sha256" == "$observer_review_sha256_initial" ]] ||
  fail 'observer review changed during validation'

persistence_summary="$persistence_dir/summary.env"
persistence_manifest="$persistence_dir/artifact_sha256.txt"
validate_exact_manifest "$persistence_dir" "$persistence_summary" "$persistence_manifest"
expect_value "$persistence_summary" schema tb321fu_m9712_frp_gate_f_persistence_reboot_v1
expect_value "$persistence_summary" classification tb321fu_m9712_frp_gate_f_persistence_reboot_machine_pass
expect_value "$persistence_summary" serial "$serial"
expect_value "$persistence_summary" authorization_sha256 "$authorization_sha256"
expect_value "$persistence_summary" authorization_review_sha256 "$authorization_review_sha256"
expect_value "$persistence_summary" host_gates_review_sha256 "$host_gates_review_sha256"
expect_value "$persistence_summary" executor_review_sha256 "$persistence_review_sha256"
expect_value "$persistence_summary" authorization_gate_sha256 "$authorization_gate_sha256"
expect_value "$persistence_summary" safe_logcat_sha256 "$safe_logcat_sha256"
expect_value "$persistence_summary" preflight_sha256 "$preflight_sha256"
expect_value "$persistence_summary" pin_observer_sha256 "$pin_observer_sha256"
expect_value "$persistence_summary" executor_sha256 "$persistence_executor_sha256"
expect_value "$persistence_summary" developer_options_reports_bootloader_already_unlocked yes
expect_value "$persistence_summary" oem_unlock_or_bootloader_lock_state_changed no
expect_value "$persistence_summary" frp_secret_tmp_present no
expect_value "$persistence_summary" account_identifiers_stored no
expect_value "$persistence_summary" has_secure_screen_lock true
expect_value "$persistence_summary" user0_state RUNNING_UNLOCKED
expect_value "$persistence_summary" credential_material_received no
expect_value "$persistence_summary" normal_reboot_invocation_count 1
expect_value "$persistence_summary" automatic_reboot_retry none
expect_value "$persistence_summary" raw_frp_access none
expect_value "$persistence_summary" recovery_entry none
expect_value "$persistence_summary" factory_reset none
expect_value "$persistence_summary" partition_writes none
expect_value "$persistence_summary" factory_reset_authorized_by_this_output no
for zero in missing_service_count missing_wrapper_count failed_set_count \
  accountless_clear_count pdb_error_fatal_count focused_avc_count; do
  expect_value "$persistence_summary" "$zero" 0
done

persistence_finish_timestamp="$(file_value_exact "$persistence_summary" finish_timestamp)"
persistence_finish_epoch="$(timestamp_epoch "$persistence_finish_timestamp" persistence_finish_timestamp)"
now_epoch="$(date +%s)"
(( persistence_finish_epoch <= now_epoch + 300 )) || fail 'persistence timestamp is in the future'
if [[ "$phase" == arm ]]; then
  (( now_epoch - persistence_finish_epoch <= 900 )) ||
    fail 'persistence pass is older than 15 minutes at arm'
fi
persistence_boot_id="$(file_value_exact "$persistence_summary" post_reboot_boot_id)"
persistence_system_server_pid="$(file_value_exact "$persistence_summary" post_reboot_system_server_pid)"
persistence_google_account_count="$(file_value_exact "$persistence_summary" google_account_count)"

shell_value() {
  "$adb_bin" -s "$serial" shell "$1" 2>/dev/null | tr -d '\r' | sed -n '1p'
}

shell_output() {
  "$adb_bin" -s "$serial" shell "$1" 2>/dev/null | tr -d '\r'
}

live_account_count() {
  shell_value "dumpsys account | sed -n '/Account {name=.*type=com.google}/p' | sort -u | wc -l | tr -d '[:space:]'"
}

live_secure_state() {
  local credential_type
  credential_type="$(shell_value "dumpsys lock_settings | sed -n 's/^    CredentialType: //p' | head -n 1")"
  case "$credential_type" in
    NONE) printf '%s\n' false ;;
    PATTERN|PIN|PASSWORD) printf '%s\n' true ;;
    *) printf '%s\n' unknown ;;
  esac
}

capture_pdb_safe_status() {
  shell_output "dumpsys persistent_data_block | sed -n \
    -e '/^FRP state:/p' \
    -e '/^FRP secret file .* exists, contents omitted\\.$/p' \
    -e '/^FRP secret present but omitted\\.$/p' \
    -e '/^FRP magic not found$/p' \
    -e '/^Verified boot state:/p' \
    -e '/^Has FRP credential handle:/p'" > "$1"
}

verify_pdb_safe_status() {
  local output="$1"
  [[ "$(grep -Fxc 'FRP secret file /data/system/frp_secret_tmp exists, contents omitted.' \
    "$output" || true)" == 0 ]] ||
    fail 'Android PDB status contains an unfinished FRP temporary secret file'
  [[ "$(wc -l < "$output" | tr -d '[:space:]')" == 5 ]] ||
    fail 'Android PDB status does not contain exactly five safe fields'
  for expected in \
    'FRP state: false' \
    'FRP secret file /data/system/frp_secret exists, contents omitted.' \
    'FRP secret present but omitted.' \
    'Verified boot state: orange' \
    'Has FRP credential handle: true'; do
    [[ "$(grep -Fxc "$expected" "$output" || true)" == 1 ]] ||
      fail "Android PDB status is missing or duplicates: $expected"
  done
}

if [[ "$phase" == arm ]]; then
  [[ "$("$adb_bin" -s "$serial" get-state 2>/dev/null)" == device ]] ||
    fail 'serial-scoped Android ADB is unavailable at arm'
  [[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$persistence_boot_id" ]] ||
    fail 'live Android boot differs from the persistence pass'
  [[ "$(shell_value 'pidof system_server')" == "$persistence_system_server_pid" ]] ||
    fail 'live system_server differs from the persistence pass'
  [[ "$(shell_value 'getprop sys.boot_completed')" == 1 &&
     "$(shell_value 'am get-started-user-state 0')" == RUNNING_UNLOCKED ]] ||
    fail 'Android is not boot-complete and RUNNING_UNLOCKED'
  [[ "$(shell_value 'getprop ro.boot.slot_suffix')" == _a &&
     "$(shell_value 'getprop ro.vendor.build.version.incremental')" == "$expected_vendor_incremental" &&
     "$(shell_value 'getprop ro.frp.pst')" == /dev/block/bootdevice/by-name/frp &&
     "$(shell_value 'getprop ro.boot.vbmeta.digest')" == "$expected_vbmeta_digest" ]] ||
    fail 'Android M9.709 identity drifted before Recovery'
  [[ "$(live_secure_state)" == true &&
     "$(live_account_count)" == "$persistence_google_account_count" ]] ||
    fail 'Android secure state or PII-free account count drifted before Recovery'
  service_state="$("$adb_bin" -s "$serial" shell service check persistent_data_block \
    2>&1 | tr -d '\r')"
  [[ "$service_state" == 'Service persistent_data_block: found' ]] ||
    fail 'persistent_data_block is unavailable before Recovery'
  capture_pdb_safe_status "$artifact_dir/pdb_safe_status_arm.txt"
  verify_pdb_safe_status "$artifact_dir/pdb_safe_status_arm.txt"

  arm_timestamp="$(date --iso-8601=seconds)"
  {
    printf 'schema=tb321fu_m9713_frp_gate_f_recovery_reset_arm_v1\n'
    printf 'classification=tb321fu_m9713_frp_gate_f_recovery_reset_armed\n'
    printf 'arm_timestamp=%s\n' "$arm_timestamp"
    printf 'serial=%s\n' "$serial"
    printf 'authorization_sha256=%s\n' "$authorization_sha256"
    printf 'authorization_review_sha256=%s\n' "$authorization_review_sha256"
    printf 'host_gates_review_sha256=%s\n' "$host_gates_review_sha256"
    printf 'persistence_review_sha256=%s\n' "$persistence_review_sha256"
    printf 'observer_sha256=%s\n' "$observer_sha256"
    printf 'observer_review_sha256=%s\n' "$observer_review_sha256"
    printf 'persistence_summary_sha256=%s\n' "$(sha256sum "$persistence_summary" | awk '{print $1}')"
    printf 'persistence_manifest_sha256=%s\n' "$(sha256sum "$persistence_manifest" | awk '{print $1}')"
    printf 'android_boot_id=%s\n' "$persistence_boot_id"
    printf 'android_system_server_pid=%s\n' "$persistence_system_server_pid"
    printf 'google_account_count=%s\n' "$persistence_google_account_count"
    printf 'developer_options_reports_bootloader_already_unlocked=yes\n'
    printf 'oem_unlock_or_bootloader_lock_state_changed=no\n'
    printf 'account_identifiers_stored=no\n'
    printf 'qualified_recovery_sha256=%s\n' "$expected_recovery_sha256"
    printf 'recovery_authority_sha256=%s\n' "$recovery_authority_sha256"
    printf 'physical_recovery_factory_reset_count_authorized=1\n'
    printf 'second_factory_reset_authorized=no\n'
    printf 'host_reboot_or_reset=none\n'
    printf 'raw_frp_access=none\n'
    printf 'next_action=human_physically_enters_recovery_and_performs_exactly_one_factory_reset\n'
    printf 'recovery_adb_action=human_physically_enable_only_after_data_wipe_complete\n'
  } > "$artifact_dir/arm.env"
  chmod 0444 "$artifact_dir/arm.env" "$artifact_dir/pdb_safe_status_arm.txt" \
    "$authorization_gate_output"
  cat <<EOF
classification=tb321fu_m9713_frp_gate_f_recovery_reset_armed
serial=$serial
physical_action_required=enter_qualified_recovery_and_factory_reset_exactly_once
recovery_adb_enable_timing=only_after_ui_reports_data_wipe_complete
host_reboot_or_factory_reset=none
second_reset_authorized=no
raw_frp_access=none
EOF
  exit 0
fi

arm_file="$artifact_dir/arm.env"
[[ -f "$arm_file" && ! -L "$arm_file" ]] || fail 'arm record is missing'
expect_value "$arm_file" schema tb321fu_m9713_frp_gate_f_recovery_reset_arm_v1
expect_value "$arm_file" classification tb321fu_m9713_frp_gate_f_recovery_reset_armed
expect_value "$arm_file" serial "$serial"
expect_value "$arm_file" authorization_sha256 "$authorization_sha256"
expect_value "$arm_file" authorization_review_sha256 "$authorization_review_sha256"
expect_value "$arm_file" host_gates_review_sha256 "$host_gates_review_sha256"
expect_value "$arm_file" persistence_review_sha256 "$persistence_review_sha256"
expect_value "$arm_file" observer_sha256 "$observer_sha256"
expect_value "$arm_file" observer_review_sha256 "$observer_review_sha256"
expect_value "$arm_file" persistence_summary_sha256 "$(sha256sum "$persistence_summary" | awk '{print $1}')"
expect_value "$arm_file" persistence_manifest_sha256 "$(sha256sum "$persistence_manifest" | awk '{print $1}')"
expect_value "$arm_file" android_boot_id "$persistence_boot_id"
expect_value "$arm_file" android_system_server_pid "$persistence_system_server_pid"
expect_value "$arm_file" google_account_count "$persistence_google_account_count"
expect_value "$arm_file" developer_options_reports_bootloader_already_unlocked yes
expect_value "$arm_file" oem_unlock_or_bootloader_lock_state_changed no
expect_value "$arm_file" account_identifiers_stored no
expect_value "$arm_file" qualified_recovery_sha256 "$expected_recovery_sha256"
expect_value "$arm_file" recovery_authority_sha256 "$recovery_authority_sha256"
expect_value "$arm_file" physical_recovery_factory_reset_count_authorized 1
expect_value "$arm_file" second_factory_reset_authorized no
expect_value "$arm_file" host_reboot_or_reset none
expect_value "$arm_file" raw_frp_access none
arm_timestamp="$(file_value_exact "$arm_file" arm_timestamp)"
arm_epoch="$(timestamp_epoch "$arm_timestamp" arm_timestamp)"
(( now_epoch - arm_epoch >= -300 && now_epoch - arm_epoch <= 3600 )) ||
  fail 'arm record is from the future or older than 60 minutes'

retained_human_observation="$artifact_dir/human_observation.env"
[[ ! -e "$retained_human_observation" && ! -L "$retained_human_observation" ]] ||
  fail 'retained human-observation path already exists or is a symlink'
human_observation_source_sha256="$(sha256sum "$human_observation_file" | awk '{print $1}')"
human_observation_snapshot="$(<"$human_observation_file")"
if ! printf '%s\n' "$human_observation_snapshot" | awk '
  NR == 1 {ok = ($0 == "schema=tb321fu_m9713_frp_gate_f_recovery_reset_human_observation_v1")}
  NR == 2 {ok = ok && ($0 ~ /^observation_timestamp=[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([+-][0-9]{2}:[0-9]{2}|Z)$/)}
  NR == 3 {ok = ok && ($0 ~ /^arm_record_sha256=[0-9a-f]{64}$/)}
  NR == 4 {ok = ok && ($0 == "physical_recovery_factory_reset_count_performed=1")}
  NR == 5 {ok = ok && ($0 == "second_factory_reset_performed=no")}
  NR == 6 {ok = ok && ($0 == "recovery_ui_lineageos_confirmed=yes")}
  NR == 7 {ok = ok && ($0 == "recovery_battery_value_plausible=yes")}
  NR == 8 {ok = ok && ($0 == "recovery_ui_reported_data_wipe_complete=yes")}
  NR == 9 {ok = ok && ($0 == "recovery_adb_enabled_only_after_wipe=yes")}
  NR == 10 {ok = ok && ($0 == "sideload_or_fastbootd_entered=no")}
  END {exit !(ok && NR == 10)}
'; then
  fail 'human observation is not the exact safe ordered ten-line schema'
fi
printf '%s\n' "$human_observation_snapshot" > "$retained_human_observation"
chmod 0444 "$retained_human_observation"
[[ "$(sha256sum "$retained_human_observation" | awk '{print $1}')" == \
   "$human_observation_source_sha256" ]] ||
  fail 'human observation changed during capture or lacks canonical final newline'
human_observation_file="$retained_human_observation"

[[ "$(wc -l < "$human_observation_file" | tr -d '[:space:]')" == 10 ]] ||
  fail 'human observation must contain exactly ten schema-bound lines'
if awk -F= '$1 !~ /^(schema|observation_timestamp|arm_record_sha256|physical_recovery_factory_reset_count_performed|second_factory_reset_performed|recovery_ui_lineageos_confirmed|recovery_battery_value_plausible|recovery_ui_reported_data_wipe_complete|recovery_adb_enabled_only_after_wipe|sideload_or_fastbootd_entered)$/ {bad++} END {exit bad != 0}' \
  "$human_observation_file"; then
  :
else
  fail 'human observation contains an unknown key or malformed line'
fi
expect_value "$human_observation_file" schema tb321fu_m9713_frp_gate_f_recovery_reset_human_observation_v1
expect_value "$human_observation_file" arm_record_sha256 "$(sha256sum "$arm_file" | awk '{print $1}')"
expect_value "$human_observation_file" physical_recovery_factory_reset_count_performed 1
expect_value "$human_observation_file" second_factory_reset_performed no
expect_value "$human_observation_file" recovery_ui_lineageos_confirmed yes
expect_value "$human_observation_file" recovery_battery_value_plausible yes
expect_value "$human_observation_file" recovery_ui_reported_data_wipe_complete yes
expect_value "$human_observation_file" recovery_adb_enabled_only_after_wipe yes
expect_value "$human_observation_file" sideload_or_fastbootd_entered no
observation_timestamp="$(file_value_exact "$human_observation_file" observation_timestamp)"
observation_epoch="$(timestamp_epoch "$observation_timestamp" observation_timestamp)"
now_epoch="$(date +%s)"
(( observation_epoch >= arm_epoch && observation_epoch <= now_epoch + 300 &&
   now_epoch - observation_epoch <= 900 )) ||
  fail 'human observation is before arm, from the future, or older than 15 minutes'
human_observation_sha256="$(sha256sum "$human_observation_file" | awk '{print $1}')"

finish_attempt_timestamp="$(date --iso-8601=seconds)"
{
  printf 'schema=tb321fu_m9713_frp_gate_f_recovery_reset_finish_attempt_v1\n'
  printf 'classification=tb321fu_m9713_frp_gate_f_recovery_reset_finish_attempt_frozen\n'
  printf 'finish_attempt_timestamp=%s\n' "$finish_attempt_timestamp"
  printf 'serial=%s\n' "$serial"
  printf 'arm_record_sha256=%s\n' "$(sha256sum "$arm_file" | awk '{print $1}')"
  printf 'human_observation_sha256=%s\n' "$human_observation_sha256"
  printf 'observer_sha256=%s\n' "$observer_sha256"
  printf 'observer_review_sha256=%s\n' "$observer_review_sha256"
  printf 'finish_attempt_count=1\n'
  printf 'automatic_retry_authorized=no\n'
  printf 'second_factory_reset_authorized=no\n'
} > "$artifact_dir/finish_attempt.env"
chmod 0444 "$artifact_dir/finish_attempt.env"
sync "$artifact_dir/finish_attempt.env" 2>/dev/null || sync

adb_state="$("$adb_bin" -s "$serial" get-state 2>/dev/null | tr -d '\r')"
[[ "$adb_state" == device || "$adb_state" == recovery ]] ||
  fail 'serial-scoped Recovery ADB is unavailable after physical enablement'
identity="$(shell_output 'id')"
[[ "$identity" == uid=2000\(shell\)* && "$identity" == *'context=u:r:shell:s0'* ]] ||
  fail 'Recovery ADB is not uid-2000 shell'
recovery_boot_id="$(shell_value 'cat /proc/sys/kernel/random/boot_id')"
[[ "$recovery_boot_id" =~ ^[0-9a-f-]{36}$ && "$recovery_boot_id" != "$persistence_boot_id" ]] ||
  fail 'Recovery boot ID is invalid or did not change from Android'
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
[[ "$(shell_value 'getprop init.svc.adbd')" == running ]] || fail 'Recovery adbd is not running'
[[ "$(shell_value 'getprop init.svc.fastbootd')" != running ]] || fail 'fastbootd is running'

rm -f -- "$artifact_dir/recovery_log_pii.env"
"$adb_bin" -s "$serial" pull /tmp/recovery.log /dev/stdout \
  2> "$artifact_dir/recovery_log.stderr" | tr -d '\r' | \
  awk '
    NR > 1 { print previous }
    { previous = $0 }
    END {
      summary = "^/tmp/recovery\\.log: 1 file pulled, 0 skipped\\. [0-9.]+ MB/s \\([0-9]+ bytes in [0-9.]+s\\)$"
      if (NR == 0 || previous !~ summary) exit 97
    }
  ' | \
  awk -v marker="$artifact_dir/recovery_log_pii.env" '
    /Account \{name=/ || /[[:alnum:]._%+-]+@[[:alnum:]-]+(\.[[:alnum:]-]+)*\.[[:alpha:]][[:alpha:]]+/ {
      if (!marked) {
        print "pii_detected=yes" > marker
        close(marker)
        marked = 1
      }
      next
    }
    { print }
  ' > "$artifact_dir/recovery.log" ||
  fail 'full Recovery log capture failed'
[[ ! -e "$artifact_dir/recovery_log_pii.env" ]] ||
  fail 'Recovery log contained an account-like identifier discarded before storage'
log="$artifact_dir/recovery.log"
[[ "$(wc -l < "$log" | tr -d '[:space:]')" -ge 500 &&
   "$(stat -c '%s' "$log")" -ge 20000 ]] || fail 'Recovery log is too small for a complete current session'

require_exact_log_count() {
  local expected="$1" pattern="$2" label="$3" count
  count="$(grep -Fc -- "$pattern" "$log" || true)"
  [[ "$count" == "$expected" ]] || fail "$label count is $count, expected $expected"
}

require_exact_log_count 1 'I:Boot command: boot-recovery' recovery_boot_command
require_exact_log_count 1 '-- Wiping data ...' wipe_start
require_exact_log_count 1 'I:Erasing volume /data with new filesystem type' userdata_erase
require_exact_log_count 1 'Formatting /data...' userdata_format
require_exact_log_count 1 'I:format_volume: wipe metadata encrypted /dev/block/bootdevice/by-name/userdata' userdata_metadata_encryption_wipe
require_exact_log_count 1 'I:Erasing volume /metadata with new filesystem type' metadata_erase
require_exact_log_count 1 'Formatting /metadata...' metadata_format
require_exact_log_count 1 'I:Formatting /dev/block/by-name/metadata as f2fs' metadata_f2fs_format
require_exact_log_count 1 'Info: format successful' metadata_format_success
require_exact_log_count 1 'Resetting memtag message...' memtag_reset
require_exact_log_count 1 'Prepared /metadata/ota for A/B sideload.' metadata_ota_prepare
require_exact_log_count 1 'Data wipe complete.' data_wipe_complete
require_exact_log_count 1 'Enabled ADB.' physical_adb_enable

wipe_start_line="$(grep -Fn -- '-- Wiping data ...' "$log" | cut -d: -f1)"
userdata_erase_line="$(grep -Fn 'I:Erasing volume /data with new filesystem type' "$log" | cut -d: -f1)"
userdata_format_line="$(grep -Fn 'Formatting /data...' "$log" | cut -d: -f1)"
metadata_erase_line="$(grep -Fn 'I:Erasing volume /metadata with new filesystem type' "$log" | cut -d: -f1)"
metadata_format_line="$(grep -Fn 'Formatting /metadata...' "$log" | cut -d: -f1)"
metadata_success_line="$(grep -Fn 'Info: format successful' "$log" | cut -d: -f1)"
memtag_line="$(grep -Fn 'Resetting memtag message...' "$log" | cut -d: -f1)"
metadata_ota_line="$(grep -Fn 'Prepared /metadata/ota for A/B sideload.' "$log" | cut -d: -f1)"
complete_line="$(grep -Fn 'Data wipe complete.' "$log" | cut -d: -f1)"
adb_enable_line="$(grep -Fn 'Enabled ADB.' "$log" | cut -d: -f1)"
for line in "$wipe_start_line" "$userdata_erase_line" "$userdata_format_line" \
  "$metadata_erase_line" "$metadata_format_line" "$metadata_success_line" \
  "$memtag_line" "$metadata_ota_line" "$complete_line" "$adb_enable_line"; do
  [[ "$line" =~ ^[0-9]+$ ]] || fail 'a required wipe-order line number is invalid'
done
(( wipe_start_line < userdata_erase_line && userdata_erase_line < userdata_format_line &&
   userdata_format_line < metadata_erase_line && metadata_erase_line < metadata_format_line &&
   metadata_format_line < metadata_success_line && metadata_success_line < memtag_line &&
   memtag_line < metadata_ota_line && metadata_ota_line < complete_line &&
   complete_line < adb_enable_line )) ||
  fail 'Recovery wipe/metadata/ADB signals are not in the required strict order'
sed -n "${wipe_start_line},${complete_line}p" "$log" > "$artifact_dir/wipe_segment.txt"

data_wipe_failed_count="$(grep -Fic 'Data wipe failed' "$log" || true)"
post_wipe_failure_count="$(grep -Eic 'PostWipeData.*(fail|error)' "$log" || true)"
label_failure_count="$(grep -Eic '(Could not set context|Failed to label)' "$log" || true)"
focused_avc_count="$(grep -Eic 'avc: *denied.*(metadata|ota_metadata|recovery|userdata)' "$log" || true)"
sideload_entry_count="$(grep -Eic '(to the device with "adb sideload|sideload-host file size|Update package id: /sideload|Installing update\.\.\.)' "$log" || true)"
wipe_operation_failure_count="$(grep -Eic '((^|\][[:space:]]+)E:.*(format|wipe).*(/data|/metadata|userdata|metadata)|Failed to (format|mount) (/data|/metadata)|format_volume:.*(fail|error)|mkfs\.f2fs.*(fail|error))' \
  "$artifact_dir/wipe_segment.txt" || true)"
[[ "$data_wipe_failed_count" == 0 && "$post_wipe_failure_count" == 0 &&
   "$label_failure_count" == 0 && "$focused_avc_count" == 0 &&
   "$sideload_entry_count" == 0 && "$wipe_operation_failure_count" == 0 ]] ||
  fail 'Recovery log contains a wipe/format/label/AVC/sideload failure signal'

sleep 5
[[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$recovery_boot_id" &&
   "$(shell_value 'getprop init.svc.recovery')" == running &&
   "$(shell_value 'getprop init.svc.adbd')" == running ]] ||
  fail 'Recovery/ADB state changed during the finish stability window'
[[ "$("$adb_bin" -s "$serial" get-state 2>/dev/null | tr -d '\r')" == "$adb_state" ]] ||
  fail 'serial-scoped Recovery ADB state changed during finish'

finish_timestamp="$(date --iso-8601=seconds)"
{
  printf 'schema=tb321fu_m9713_frp_gate_f_recovery_reset_v1\n'
  printf 'classification=tb321fu_m9713_frp_gate_f_recovery_reset_machine_human_pass\n'
  printf 'arm_timestamp=%s\n' "$arm_timestamp"
  printf 'finish_timestamp=%s\n' "$finish_timestamp"
  printf 'serial=%s\n' "$serial"
  printf 'authorization_sha256=%s\n' "$authorization_sha256"
  printf 'authorization_review_sha256=%s\n' "$authorization_review_sha256"
  printf 'host_gates_review_sha256=%s\n' "$host_gates_review_sha256"
  printf 'persistence_review_sha256=%s\n' "$persistence_review_sha256"
  printf 'observer_sha256=%s\n' "$observer_sha256"
  printf 'observer_review_sha256=%s\n' "$observer_review_sha256"
  printf 'persistence_summary_sha256=%s\n' "$(sha256sum "$persistence_summary" | awk '{print $1}')"
  printf 'persistence_manifest_sha256=%s\n' "$(sha256sum "$persistence_manifest" | awk '{print $1}')"
  printf 'human_observation_sha256=%s\n' "$human_observation_sha256"
  printf 'human_observation_timestamp=%s\n' "$observation_timestamp"
  printf 'finish_attempt_timestamp=%s\n' "$finish_attempt_timestamp"
  printf 'finish_attempt_count=1\n'
  printf 'automatic_finish_retry=none\n'
  printf 'qualified_recovery_sha256=%s\n' "$expected_recovery_sha256"
  printf 'recovery_authority_sha256=%s\n' "$recovery_authority_sha256"
  printf 'android_pre_reset_boot_id=%s\n' "$persistence_boot_id"
  printf 'recovery_boot_id=%s\n' "$recovery_boot_id"
  printf 'recovery_adb_uid=2000\n'
  printf 'recovery_selinux=Enforcing\n'
  printf 'recovery_adb_physical_enable_after_wipe=yes\n'
  printf 'recovery_ui_lineageos_confirmed=yes\n'
  printf 'recovery_battery_value_plausible=yes\n'
  printf 'developer_options_reports_bootloader_already_unlocked=yes\n'
  printf 'oem_unlock_or_bootloader_lock_state_changed=no\n'
  printf 'physical_recovery_factory_reset_count_performed=1\n'
  printf 'second_factory_reset_performed=no\n'
  printf 'userdata_format_count=1\n'
  printf 'metadata_format_count=1\n'
  printf 'metadata_ota_prepare_count=1\n'
  printf 'memtag_reset_count=1\n'
  printf 'data_wipe_complete_count=1\n'
  printf 'data_wipe_failed_count=0\n'
  printf 'post_wipe_failure_count=0\n'
  printf 'label_failure_count=0\n'
  printf 'focused_avc_count=0\n'
  printf 'sideload_entry_count=0\n'
  printf 'wipe_operation_failure_count=0\n'
  printf 'fastbootd_entered=no\n'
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

chmod 0444 "$artifact_dir"/*.env "$artifact_dir"/*.txt "$artifact_dir"/*.log \
  "$artifact_dir"/*.stderr
sha256sum "$artifact_dir"/* > "$artifact_dir/artifact_sha256.txt"
chmod 0444 "$artifact_dir/artifact_sha256.txt"
sed -n '1,160p' "$artifact_dir/summary.env"
