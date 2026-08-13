#!/usr/bin/env bash
set -euo pipefail

authorization_file=""
authorization_review_file=""
host_gates_review_file=""
executor_review_file=""
post_pin_dir=""
artifact_dir=""
timeout_seconds=900
stability_seconds=20

script_dir="$(cd "$(dirname "$0")" && pwd)"
authorization_gate="$script_dir/tb321fu_frp_gate_f_authorization_gate.sh"
safe_logcat="$script_dir/tb321fu_frp_gate_f_safe_logcat.sh"
runbook="$script_dir/../documents/20260812_m9.710_frp_gate_f_authorization_runbook.md"
runbook_sha256='0fe0f695d31f899ed78e2b2e9da261420983dce8d25e5b05bbba27c07d202338'
artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'
serial='HA2C5K1V'
expected_vbmeta_digest='bb8bf60bf157bc8254d9faec1f5ab5adeea6346c3adb59fccf66305a30610234'
expected_vendor_incremental='1786501616'
adb_bin="$(command -v adb || true)"
reboot_dispatched=no

usage() {
  cat <<'EOF'
Usage:
  tb321fu_frp_gate_f_persistence_reboot.sh \
    --authorization FILE --authorization-review FILE \
    --host-gates-review FILE --executor-review FILE \
    --post-pin-dir DIRECTORY \
    --artifact-dir DIRECTORY [--timeout-seconds 1..1800] \
    [--stability-seconds 1..60]

Run exactly one normal Android persistence reboot after an independently
reviewed M9.711 post-PIN pass. The executor freezes a dispatch record before
issuing its only serial-scoped `adb reboot`, refuses reuse of a nonempty
artifact directory, waits for a new boot ID and boot completion, and requires
the human to enter the private PIN physically. It never receives a credential.

After physical unlock it verifies user 0 RUNNING_UNLOCKED, the same PII-free
Google-account count, secure-screen state, FRP secret/credential-handle
presence through contents-omitted binder output, and the exact M9.709 runtime.

This executor does not enter Recovery, wipe, flash, read raw FRP, run a build
or change ccache. Its pass does not authorize the Recovery factory reset.
EOF
}

stop_with_failure() {
  local message="$*"
  printf 'Gate F persistence reboot: %s\n' "$message" >&2
  if [[ -n "$artifact_dir" && "$artifact_dir" == /* && -d "$artifact_dir" &&
     ! -L "$artifact_dir" &&
     "$(realpath "$(dirname "$artifact_dir")" 2>/dev/null || true)" == "$artifact_root" &&
     "$(realpath "$(dirname "$(realpath "$artifact_dir")")" 2>/dev/null || true)" == "$artifact_root" ]]; then
    if [[ -f "$artifact_dir/frp_filtered_logcat.txt" ]] &&
       grep -Eiq 'Account \{name=|[[:alnum:]._%+-]+@[[:alnum:]-]+(\.[[:alnum:]-]+)*\.[[:alpha:]][[:alpha:]]+' \
         "$artifact_dir/frp_filtered_logcat.txt"; then
      : > "$artifact_dir/frp_filtered_logcat.txt"
    fi
    {
      printf 'classification=tb321fu_m9712_frp_gate_f_persistence_reboot_fail\n'
      printf 'finish_timestamp=%s\n' "$(date --iso-8601=seconds)"
      printf 'failure=%s\n' "${message//$'\n'/ }"
      printf 'reboot_dispatch_record_present=%s\n' "$reboot_dispatched"
      printf 'credential_material_received=no\n'
      printf 'account_identifiers_stored=no\n'
      printf 'raw_frp_access=none\n'
      printf 'recovery_entry=none\n'
      printf 'factory_reset=none\n'
      printf 'partition_writes=none\n'
      printf 'clean_build=none\n'
      printf 'ccache_change=none\n'
      printf 'retry_automatically=no\n'
    } > "$artifact_dir/failure.env"
  fi
  exit 2
}

while (($#)); do
  case "$1" in
    --authorization) authorization_file="${2:?missing --authorization value}"; shift 2 ;;
    --authorization-review)
      authorization_review_file="${2:?missing --authorization-review value}"
      shift 2
      ;;
    --host-gates-review)
      host_gates_review_file="${2:?missing --host-gates-review value}"
      shift 2
      ;;
    --executor-review) executor_review_file="${2:?missing --executor-review value}"; shift 2 ;;
    --post-pin-dir) post_pin_dir="${2:?missing --post-pin-dir value}"; shift 2 ;;
    --artifact-dir) artifact_dir="${2:?missing --artifact-dir value}"; shift 2 ;;
    --timeout-seconds) timeout_seconds="${2:?missing --timeout-seconds value}"; shift 2 ;;
    --stability-seconds) stability_seconds="${2:?missing --stability-seconds value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) stop_with_failure "unknown option: $1" ;;
  esac
done

[[ "$timeout_seconds" =~ ^[0-9]+$ ]] &&
  (( timeout_seconds >= 1 && timeout_seconds <= 1800 )) ||
  stop_with_failure '--timeout-seconds must be an integer from 1 through 1800'
[[ "$stability_seconds" =~ ^[0-9]+$ ]] &&
  (( stability_seconds >= 1 && stability_seconds <= 60 )) ||
  stop_with_failure '--stability-seconds must be an integer from 1 through 60'
[[ -n "$authorization_file" && -f "$authorization_file" && ! -L "$authorization_file" ]] ||
  stop_with_failure '--authorization must name a non-symlink regular file'
[[ -n "$authorization_review_file" && -f "$authorization_review_file" &&
   ! -L "$authorization_review_file" ]] ||
  stop_with_failure '--authorization-review must name a non-symlink regular file'
[[ -n "$host_gates_review_file" && -f "$host_gates_review_file" &&
   ! -L "$host_gates_review_file" ]] ||
  stop_with_failure '--host-gates-review must name a non-symlink regular file'
[[ -n "$executor_review_file" && -f "$executor_review_file" && ! -L "$executor_review_file" ]] ||
  stop_with_failure '--executor-review must name a non-symlink regular file'
[[ -n "$post_pin_dir" && -d "$post_pin_dir" && ! -L "$post_pin_dir" ]] ||
  stop_with_failure '--post-pin-dir must name a non-symlink directory'
[[ -n "$artifact_dir" && "$artifact_dir" == /* ]] ||
  stop_with_failure '--artifact-dir must be absolute'
[[ -x "$authorization_gate" ]] || stop_with_failure 'authorization gate is missing or not executable'
[[ -x "$safe_logcat" ]] || stop_with_failure 'safe logcat collector is missing or not executable'
[[ -n "$adb_bin" && -x "$adb_bin" ]] || stop_with_failure 'adb is unavailable'
[[ -f "$runbook" && ! -L "$runbook" ]] || stop_with_failure 'M9.710 runbook is unavailable'
[[ "$(sha256sum "$runbook" | awk '{print $1}')" == "$runbook_sha256" ]] ||
  stop_with_failure 'M9.710 runbook digest drifted'

authorization_file="$(realpath "$authorization_file")"
authorization_review_file="$(realpath "$authorization_review_file")"
host_gates_review_file="$(realpath "$host_gates_review_file")"
executor_review_file="$(realpath "$executor_review_file")"
post_pin_dir="$(realpath "$post_pin_dir")"
[[ "$(realpath "$(dirname "$post_pin_dir")")" == "$artifact_root" ]] ||
  stop_with_failure 'post-PIN directory has the wrong parent'
[[ "$(realpath "$(dirname "$executor_review_file")")" == "$artifact_root" ]] ||
  stop_with_failure 'executor review must be a direct child of the frozen M9.709 artifact root'
[[ "$(realpath "$(dirname "$host_gates_review_file")")" == "$artifact_root" ]] ||
  stop_with_failure 'host-gates review must be a direct child of the frozen M9.709 artifact root'
validate_review_file() {
  local file="$1" basename_expected="$2" label="$3" mode
  [[ "$(basename "$file")" == "$basename_expected" ]] ||
    stop_with_failure "$label basename is not canonical"
  mode="$(stat -c '%a' "$file")"
  [[ "$mode" =~ ^[0-7]{3,4}$ ]] && (( (8#$mode & 8#022) == 0 )) ||
    stop_with_failure "$label is group/world writable"
}
validate_review_file "$host_gates_review_file" \
  codex_m9711_host_gates_final_audit.txt host-gates-review
validate_review_file "$executor_review_file" \
  codex_m9712_persistence_executor_final_audit.txt executor-review
host_gates_review_sha256_initial="$(sha256sum "$host_gates_review_file" | awk '{print $1}')"
executor_review_sha256_initial="$(sha256sum "$executor_review_file" | awk '{print $1}')"
artifact_parent="$(realpath "$(dirname "$artifact_dir")" 2>/dev/null || true)"
[[ "$artifact_parent" == "$artifact_root" ]] ||
  stop_with_failure 'artifact directory has the wrong parent'
if [[ -e "$artifact_dir" ]]; then
  [[ -d "$artifact_dir" && ! -L "$artifact_dir" &&
     -z "$(find "$artifact_dir" -mindepth 1 -maxdepth 1 -print -quit)" ]] ||
    stop_with_failure 'artifact directory must be absent or empty and cannot be reused'
else
  mkdir "$artifact_dir"
fi
artifact_dir="$(realpath "$artifact_dir")"
[[ "$(realpath "$(dirname "$artifact_dir")")" == "$artifact_root" ]] ||
  stop_with_failure 'resolved artifact directory escaped the frozen M9.709 artifact root'

file_value_exact() {
  local file="$1" key="$2" count value
  count="$(awk -F= -v wanted="$key" '$1 == wanted {count++} END {print count + 0}' "$file")"
  [[ "$count" == 1 ]] || stop_with_failure "$file must contain exactly one $key entry"
  value="$(awk -F= -v wanted="$key" '$1 == wanted {sub(/^[^=]*=/, ""); print}' "$file")"
  [[ -n "$value" ]] || stop_with_failure "$file contains an empty $key entry"
  printf '%s\n' "$value"
}

expect_value() {
  local file="$1" key="$2" expected="$3"
  [[ "$(file_value_exact "$file" "$key")" == "$expected" ]] ||
    stop_with_failure "$file $key mismatch"
}

review_value_exact() {
  local key="$1" expected="$2" count
  count="$(grep -Fxc "$key=$expected" "$executor_review_file" || true)"
  [[ "$count" == 1 ]] ||
    stop_with_failure "executor review must contain exactly one $key=$expected"
  [[ "$(grep -Ec "^${key}=" "$executor_review_file" || true)" == 1 ]] ||
    stop_with_failure "executor review contains an ambiguous $key mapping"
}

host_review_value_exact() {
  local key="$1" expected="$2" exact_count key_count
  exact_count="$(grep -Fxc "$key=$expected" "$host_gates_review_file" || true)"
  key_count="$(grep -Ec "^${key}=" "$host_gates_review_file" || true)"
  [[ "$exact_count" == 1 && "$key_count" == 1 ]] ||
    stop_with_failure "host-gates review must map exactly one $key=$expected"
}

timestamp_epoch() {
  local value="$1" label="$2"
  [[ "$value" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([+-][0-9]{2}:[0-9]{2}|Z)$ ]] ||
    stop_with_failure "$label must be ISO-8601 with timezone"
  date -d "$value" +%s 2>/dev/null || stop_with_failure "$label is not parseable"
}

authorization_gate_output="$artifact_dir/authorization_gate.env"
"$authorization_gate" --authorization "$authorization_file" \
  --review "$authorization_review_file" > "$authorization_gate_output" ||
  stop_with_failure 'exact Choice-A authorization gate rejected'
grep -Fqx 'classification=tb321fu_m9710_frp_gate_f_authorization_pass' \
  "$authorization_gate_output" || stop_with_failure 'authorization gate classification is not pass'
grep -Fqx 'authority_scope=consistency_only_fresh_phase_gates_still_required' \
  "$authorization_gate_output" || stop_with_failure 'authorization gate scope boundary is missing'

authorization_sha256="$(sha256sum "$authorization_file" | awk '{print $1}')"
authorization_review_sha256="$(sha256sum "$authorization_review_file" | awk '{print $1}')"
authorization_gate_sha256="$(sha256sum "$authorization_gate" | awk '{print $1}')"
safe_logcat_sha256="$(sha256sum "$safe_logcat" | awk '{print $1}')"
preflight_sha256="$(sha256sum "$script_dir/tb321fu_frp_gate_f_preflight.sh" | awk '{print $1}')"
pin_observer_sha256="$(sha256sum "$script_dir/tb321fu_frp_gate_f_pin_observer.sh" | awk '{print $1}')"
host_review_value_exact AUDITOR Codex
host_review_value_exact VERDICT APPROVE_M9711_HOST_GATES
host_review_value_exact BLOCKING_FINDINGS 0
host_review_value_exact MAPPED_AUTHORIZATION_GATE_SHA256 "$authorization_gate_sha256"
host_review_value_exact MAPPED_SAFE_LOGCAT_SHA256 "$safe_logcat_sha256"
host_review_value_exact MAPPED_PREFLIGHT_SHA256 "$preflight_sha256"
host_review_value_exact MAPPED_PIN_OBSERVER_SHA256 "$pin_observer_sha256"
host_review_value_exact REAL_DEVICE_CONTACT none
host_review_value_exact RAW_FRP_BOUNDARY prohibited
host_review_value_exact CLEAN_BUILD_BOUNDARY prohibited
host_gates_review_sha256="$(sha256sum "$host_gates_review_file" | awk '{print $1}')"
[[ "$host_gates_review_sha256" == "$host_gates_review_sha256_initial" ]] ||
  stop_with_failure 'host-gates review changed during validation'
executor_sha256="$(sha256sum "$(realpath "$0")" | awk '{print $1}')"
review_value_exact AUDITOR Codex
review_value_exact VERDICT APPROVE_GATE_F_PERSISTENCE_REBOOT_EXECUTOR
review_value_exact BLOCKING_FINDINGS 0
review_value_exact MAPPED_EXECUTOR_SHA256 "$executor_sha256"
review_value_exact MAPPED_RUNBOOK_SHA256 "$runbook_sha256"
review_value_exact MAPPED_M9711_HOST_GATES_REVIEW_SHA256 "$host_gates_review_sha256"
review_value_exact AUTHORIZATION_GATE_REQUIRED yes
review_value_exact POST_PIN_DIGEST_BINDING required
review_value_exact NORMAL_PERSISTENCE_REBOOT_COUNT exactly_one
review_value_exact HUMAN_PHYSICAL_UNLOCK required
review_value_exact FACTORY_RESET_BOUNDARY prohibited
review_value_exact RAW_FRP_BOUNDARY prohibited
review_value_exact PARTITION_WRITE_BOUNDARY prohibited
review_value_exact CLEAN_BUILD_BOUNDARY prohibited
executor_review_sha256="$(sha256sum "$executor_review_file" | awk '{print $1}')"
[[ "$executor_review_sha256" == "$executor_review_sha256_initial" ]] ||
  stop_with_failure 'executor review changed during validation'

post_pin_summary="$post_pin_dir/summary.env"
post_pin_manifest="$post_pin_dir/artifact_sha256.txt"
[[ -f "$post_pin_summary" && ! -L "$post_pin_summary" &&
   -f "$post_pin_manifest" && ! -L "$post_pin_manifest" ]] ||
  stop_with_failure 'post-PIN summary or digest manifest is missing'
[[ -z "$(find "$post_pin_dir" -mindepth 1 -maxdepth 1 ! -type f -print -quit)" ]] ||
  stop_with_failure 'post-PIN artifact directory contains a non-regular entry'
manifest_entry_count="$(wc -l < "$post_pin_manifest" | tr -d '[:space:]')"
actual_file_count="$(find "$post_pin_dir" -mindepth 1 -maxdepth 1 -type f \
  ! -name artifact_sha256.txt -printf '%f\n' | wc -l | tr -d '[:space:]')"
[[ "$manifest_entry_count" =~ ^[0-9]+$ && "$actual_file_count" =~ ^[0-9]+$ &&
   "$manifest_entry_count" == "$actual_file_count" && "$manifest_entry_count" -ge 1 ]] ||
  stop_with_failure 'post-PIN digest manifest does not cover the exact file set'
while IFS= read -r file; do
  [[ ! -L "$file" ]] || stop_with_failure 'post-PIN artifact contains a symlink'
  absolute_file="$(realpath "$file")"
  expected_line_count="$(awk -v path="$absolute_file" '$2 == path {count++} END {print count + 0}' \
    "$post_pin_manifest")"
  [[ "$expected_line_count" == 1 ]] ||
    stop_with_failure 'post-PIN manifest is missing or duplicates an artifact path'
done < <(find "$post_pin_dir" -mindepth 1 -maxdepth 1 -type f ! -name artifact_sha256.txt -print)
while read -r digest path extra; do
  [[ -z "${extra:-}" && "$digest" =~ ^[0-9a-f]{64}$ && "$path" == "$post_pin_dir/"* ]] ||
    stop_with_failure 'post-PIN digest manifest contains an invalid row'
  relative="${path#"$post_pin_dir/"}"
  [[ "$relative" != */* && -f "$post_pin_dir/$relative" && ! -L "$post_pin_dir/$relative" ]] ||
    stop_with_failure 'post-PIN digest manifest escapes its directory'
  [[ "$(sha256sum "$post_pin_dir/$relative" | awk '{print $1}')" == "$digest" ]] ||
    stop_with_failure 'post-PIN artifact digest mismatch'
done < "$post_pin_manifest"

expect_value "$post_pin_summary" schema tb321fu_m9711_frp_gate_f_post_pin_v1
expect_value "$post_pin_summary" classification tb321fu_m9711_frp_gate_f_post_pin_machine_pass
expect_value "$post_pin_summary" serial "$serial"
expect_value "$post_pin_summary" authorization_sha256 "$authorization_sha256"
expect_value "$post_pin_summary" authorization_review_sha256 "$authorization_review_sha256"
expect_value "$post_pin_summary" implementation_review_sha256 "$host_gates_review_sha256"
expect_value "$post_pin_summary" authorization_gate_sha256 "$authorization_gate_sha256"
expect_value "$post_pin_summary" safe_logcat_sha256 "$safe_logcat_sha256"
expect_value "$post_pin_summary" preflight_sha256 "$preflight_sha256"
expect_value "$post_pin_summary" pin_observer_sha256 "$pin_observer_sha256"
post_pin_human_preflight="$post_pin_dir/human_preflight_observation.env"
[[ -f "$post_pin_human_preflight" && ! -L "$post_pin_human_preflight" ]] ||
  stop_with_failure 'post-PIN physical OEM-unlock UI observation is missing'
[[ "$(wc -l < "$post_pin_human_preflight" | tr -d '[:space:]')" == 5 ]] ||
  stop_with_failure 'post-PIN physical OEM-unlock UI observation must contain exactly five lines'
expect_value "$post_pin_human_preflight" schema tb321fu_m9711_frp_gate_f_oem_unlock_ui_preflight_v1
post_pin_preflight_summary_sha256="$(file_value_exact \
  "$post_pin_summary" preflight_summary_sha256)"
expect_value "$post_pin_human_preflight" preflight_summary_sha256 \
  "$post_pin_preflight_summary_sha256"
expect_value "$post_pin_human_preflight" developer_options_reports_bootloader_already_unlocked yes
expect_value "$post_pin_human_preflight" oem_unlock_or_bootloader_lock_state_changed no
human_preflight_observation_sha256="$(sha256sum "$post_pin_human_preflight" | awk '{print $1}')"
expect_value "$post_pin_summary" human_preflight_observation_sha256 \
  "$human_preflight_observation_sha256"
expect_value "$post_pin_summary" developer_options_reports_bootloader_already_unlocked yes
expect_value "$post_pin_summary" oem_unlock_or_bootloader_lock_state_changed no
expect_value "$post_pin_summary" account_identifiers_stored no
expect_value "$post_pin_summary" has_secure_screen_lock true
expect_value "$post_pin_summary" frp_secret_file_presence_without_contents yes
expect_value "$post_pin_summary" frp_secret_pdb_presence_without_contents yes
expect_value "$post_pin_summary" frp_secret_tmp_present no
expect_value "$post_pin_summary" frp_credential_handle_present yes
expect_value "$post_pin_summary" frp_state_before_reset inactive_normal_runtime
expect_value "$post_pin_summary" failed_set_count 0
expect_value "$post_pin_summary" accountless_clear_count 0
expect_value "$post_pin_summary" pdb_error_fatal_count 0
expect_value "$post_pin_summary" focused_avc_count 0
expect_value "$post_pin_summary" credential_material_received no
expect_value "$post_pin_summary" raw_frp_access none
expect_value "$post_pin_summary" factory_reset none
expect_value "$post_pin_summary" partition_writes none
expect_value "$post_pin_summary" persistence_reboot_authorized_by_this_output no
expect_value "$post_pin_summary" factory_reset_authorized_by_this_output no

post_pin_finish_timestamp="$(file_value_exact "$post_pin_summary" finish_timestamp)"
post_pin_finish_epoch="$(timestamp_epoch "$post_pin_finish_timestamp" post_pin_finish_timestamp)"
now_epoch="$(date +%s)"
(( post_pin_finish_epoch <= now_epoch + 300 )) ||
  stop_with_failure 'post-PIN timestamp is in the future'
(( now_epoch - post_pin_finish_epoch <= 900 )) ||
  stop_with_failure 'post-PIN evidence is older than 15 minutes'
post_pin_boot_id="$(file_value_exact "$post_pin_summary" boot_id)"
post_pin_system_server_pid="$(file_value_exact "$post_pin_summary" system_server_pid)"
post_pin_google_account_count="$(file_value_exact "$post_pin_summary" google_account_count)"
[[ "$post_pin_boot_id" =~ ^[0-9a-f-]{36}$ && "$post_pin_system_server_pid" =~ ^[0-9]+$ &&
   "$post_pin_google_account_count" =~ ^[0-9]+$ && "$post_pin_google_account_count" -ge 1 ]] ||
  stop_with_failure 'post-PIN identity fields are invalid'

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
  local output="$1"
  shell_output "dumpsys persistent_data_block | sed -n \
    -e '/^FRP state:/p' \
    -e '/^FRP secret file .* exists, contents omitted\\.$/p' \
    -e '/^FRP secret present but omitted\\.$/p' \
    -e '/^FRP magic not found$/p' \
    -e '/^Verified boot state:/p' \
    -e '/^Has FRP credential handle:/p'" > "$output"
}

verify_pdb_safe_status() {
  local output="$1" phase="$2"
  [[ "$(grep -Fxc 'FRP secret file /data/system/frp_secret_tmp exists, contents omitted.' \
    "$output" || true)" == 0 ]] ||
    stop_with_failure "$phase PDB status contains an unfinished FRP temporary secret file"
  [[ "$(wc -l < "$output" | tr -d '[:space:]')" == 5 ]] ||
    stop_with_failure "$phase PDB status does not contain exactly five safe fields"
  for expected in \
    'FRP state: false' \
    'FRP secret file /data/system/frp_secret exists, contents omitted.' \
    'FRP secret present but omitted.' \
    'Verified boot state: orange' \
    'Has FRP credential handle: true'; do
    [[ "$(grep -Fxc "$expected" "$output" || true)" == 1 ]] ||
      stop_with_failure "$phase PDB status is missing or duplicates: $expected"
  done
}

verify_runtime() {
  local phase="$1" expected_boot_id="$2" expected_pid="$3" account_count
  [[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$expected_boot_id" ]] ||
    stop_with_failure "$phase boot ID mismatch"
  if [[ -n "$expected_pid" ]]; then
    [[ "$(shell_value 'pidof system_server')" == "$expected_pid" ]] ||
      stop_with_failure "$phase system_server PID mismatch"
  fi
  [[ "$(shell_value 'getprop sys.boot_completed')" == 1 ]] ||
    stop_with_failure "$phase boot is not complete"
  [[ "$(shell_value 'getprop ro.boot.slot_suffix')" == _a ]] ||
    stop_with_failure "$phase slot is not A"
  [[ "$(shell_value 'getprop ro.product.device')" == TB321FU &&
     "$(shell_value 'getprop ro.product.system.device')" == kirby ]] ||
    stop_with_failure "$phase product identity drifted"
  [[ "$(shell_value 'getprop ro.build.type')" == user &&
     "$(shell_value 'getprop ro.debuggable')" == 0 &&
     "$(shell_value 'getenforce')" == Enforcing &&
     "$(shell_value 'getprop ro.crypto.state')" == encrypted ]] ||
    stop_with_failure "$phase production security profile drifted"
  [[ "$(shell_value 'getprop ro.vendor.build.version.incremental')" == "$expected_vendor_incremental" ]] ||
    stop_with_failure "$phase vendor carrier drifted"
  [[ "$(shell_value 'getprop ro.frp.pst')" == /dev/block/bootdevice/by-name/frp ]] ||
    stop_with_failure "$phase FRP property drifted"
  [[ "$(shell_value 'readlink -f /dev/block/bootdevice/by-name/frp')" == /dev/block/sda9 ]] ||
    stop_with_failure "$phase FRP target drifted"
  [[ "$(shell_value 'getprop ro.boot.vbmeta.digest')" == "$expected_vbmeta_digest" &&
     "$(shell_value 'getprop ro.boot.vbmeta.size')" == 16896 ]] ||
    stop_with_failure "$phase AVB identity drifted"
  [[ "$(shell_value 'getprop ro.boot.verifiedbootstate')" == orange &&
     "$(shell_value 'getprop ro.boot.vbmeta.device_state')" == unlocked ]] ||
    stop_with_failure "$phase verified-boot/device state drifted"
  [[ -z "$(shell_value 'getprop ro.boot.flash.locked')" ]] ||
    stop_with_failure "$phase flash-locked property drifted"
  snapshot_state="$(shell_value 'getprop ro.virtual_ab.snapshot_merge_status')"
  [[ -z "$snapshot_state" || "$snapshot_state" == none ]] ||
    stop_with_failure "$phase snapshot state is nonterminal"
  [[ "$(shell_value 'settings get secure user_setup_complete')" == 1 &&
     "$(shell_value 'settings get global device_provisioned')" == 1 ]] ||
    stop_with_failure "$phase setup/provisioned state drifted"
  [[ "$(live_secure_state)" == true ]] ||
    stop_with_failure "$phase secure-screen state is not true"
  account_count="$(live_account_count)"
  [[ "$account_count" == "$post_pin_google_account_count" ]] ||
    stop_with_failure "$phase Google-account count drifted"
  service_state="$("$adb_bin" -s "$serial" shell service check persistent_data_block \
    2>&1 | tr -d '\r')"
  [[ "$service_state" == 'Service persistent_data_block: found' ]] ||
    stop_with_failure "$phase persistent_data_block service is unavailable"
}

[[ "$("$adb_bin" -s "$serial" get-state 2>/dev/null)" == device ]] ||
  stop_with_failure 'serial-scoped ADB is unavailable before reboot'
verify_runtime pre_reboot "$post_pin_boot_id" "$post_pin_system_server_pid"
[[ "$(shell_value 'am get-started-user-state 0')" == RUNNING_UNLOCKED ]] ||
  stop_with_failure 'user 0 is not RUNNING_UNLOCKED before reboot'
capture_pdb_safe_status "$artifact_dir/pdb_safe_status_pre_reboot.txt"
verify_pdb_safe_status "$artifact_dir/pdb_safe_status_pre_reboot.txt" pre_reboot

start_timestamp="$(date --iso-8601=seconds)"
{
  printf 'schema=tb321fu_m9712_frp_gate_f_persistence_reboot_prepared_v1\n'
  printf 'classification=tb321fu_m9712_frp_gate_f_persistence_reboot_prepared\n'
  printf 'start_timestamp=%s\n' "$start_timestamp"
  printf 'serial=%s\n' "$serial"
  printf 'authorization_sha256=%s\n' "$authorization_sha256"
  printf 'authorization_review_sha256=%s\n' "$authorization_review_sha256"
  printf 'host_gates_review_sha256=%s\n' "$host_gates_review_sha256"
  printf 'authorization_gate_sha256=%s\n' "$authorization_gate_sha256"
  printf 'safe_logcat_sha256=%s\n' "$safe_logcat_sha256"
  printf 'preflight_sha256=%s\n' "$preflight_sha256"
  printf 'pin_observer_sha256=%s\n' "$pin_observer_sha256"
  printf 'human_preflight_observation_sha256=%s\n' "$human_preflight_observation_sha256"
  printf 'developer_options_reports_bootloader_already_unlocked=yes\n'
  printf 'oem_unlock_or_bootloader_lock_state_changed=no\n'
  printf 'executor_sha256=%s\n' "$executor_sha256"
  printf 'executor_review_sha256=%s\n' "$executor_review_sha256"
  printf 'post_pin_summary_sha256=%s\n' "$(sha256sum "$post_pin_summary" | awk '{print $1}')"
  printf 'post_pin_manifest_sha256=%s\n' "$(sha256sum "$post_pin_manifest" | awk '{print $1}')"
  printf 'pre_reboot_boot_id=%s\n' "$post_pin_boot_id"
  printf 'pre_reboot_system_server_pid=%s\n' "$post_pin_system_server_pid"
  printf 'pre_reboot_google_account_count=%s\n' "$post_pin_google_account_count"
  printf 'pre_reboot_user0_state=RUNNING_UNLOCKED\n'
  printf 'credential_material_received=no\n'
  printf 'reboot_invocations_authorized=1\n'
  printf 'factory_reset_authorized_by_executor=no\n'
  printf 'raw_frp_authorized_by_executor=no\n'
  printf 'partition_write_authorized_by_executor=no\n'
} > "$artifact_dir/prepared.env"
chmod 0444 "$artifact_dir/prepared.env" "$authorization_gate_output" \
  "$artifact_dir/pdb_safe_status_pre_reboot.txt"

dispatch_timestamp="$(date --iso-8601=seconds)"
{
  printf 'schema=tb321fu_m9712_frp_gate_f_persistence_reboot_dispatch_v1\n'
  printf 'classification=tb321fu_m9712_frp_gate_f_persistence_reboot_dispatch_frozen\n'
  printf 'dispatch_timestamp=%s\n' "$dispatch_timestamp"
  printf 'serial=%s\n' "$serial"
  printf 'pre_reboot_boot_id=%s\n' "$post_pin_boot_id"
  printf 'reboot_command=adb_-s_HA2C5K1V_reboot\n'
  printf 'reboot_command_invocation_count=1\n'
  printf 'automatic_retry_authorized=no\n'
  printf 'recovery_target=none\n'
  printf 'factory_reset=none\n'
} > "$artifact_dir/reboot_dispatch.env"
chmod 0444 "$artifact_dir/reboot_dispatch.env"
sync "$artifact_dir/prepared.env" "$artifact_dir/reboot_dispatch.env" 2>/dev/null || sync
reboot_dispatched=yes

set +e
"$adb_bin" -s "$serial" reboot
reboot_rc=$?
set -e
printf 'adb_reboot_rc=%s\n' "$reboot_rc" > "$artifact_dir/reboot_command_result.env"
chmod 0444 "$artifact_dir/reboot_command_result.env"
[[ "$reboot_rc" == 0 ]] ||
  stop_with_failure 'the single reboot command returned nonzero; automatic retry is prohibited'

deadline=$((SECONDS + timeout_seconds))
new_boot_id=""
while (( SECONDS < deadline )); do
  if [[ "$("$adb_bin" -s "$serial" get-state 2>/dev/null || true)" == device ]]; then
    candidate_boot_id="$(shell_value 'cat /proc/sys/kernel/random/boot_id')"
    if [[ -n "$candidate_boot_id" && "$candidate_boot_id" != "$post_pin_boot_id" ]]; then
      new_boot_id="$candidate_boot_id"
      break
    fi
  fi
  sleep 1
done
[[ "$new_boot_id" =~ ^[0-9a-f-]{36}$ ]] ||
  stop_with_failure 'a new Android boot ID did not appear before timeout'

while (( SECONDS < deadline )); do
  [[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$new_boot_id" ]] ||
    stop_with_failure 'boot ID changed again while waiting for boot completion'
  [[ "$(shell_value 'getprop sys.boot_completed')" == 1 ]] && break
  sleep 1
done
[[ "$(shell_value 'getprop sys.boot_completed')" == 1 ]] ||
  stop_with_failure 'Android did not reach boot completion before timeout'

printf '%s\n' \
  'Gate F persistence reboot: unlock the tablet physically with the private PIN; do not disclose it.' \
  >&2
while (( SECONDS < deadline )); do
  [[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$new_boot_id" ]] ||
    stop_with_failure 'boot ID changed while waiting for physical unlock'
  user0_state="$(shell_value 'am get-started-user-state 0')"
  [[ "$user0_state" == RUNNING_UNLOCKED ]] && break
  sleep 1
done
[[ "$(shell_value 'am get-started-user-state 0')" == RUNNING_UNLOCKED ]] ||
  stop_with_failure 'user 0 did not reach RUNNING_UNLOCKED after physical PIN entry'

post_reboot_system_server_pid="$(shell_value 'pidof system_server')"
[[ "$post_reboot_system_server_pid" =~ ^[0-9]+$ ]] ||
  stop_with_failure 'post-reboot system_server PID is invalid'
verify_runtime post_reboot "$new_boot_id" "$post_reboot_system_server_pid"
capture_pdb_safe_status "$artifact_dir/pdb_safe_status_post_reboot.txt"
verify_pdb_safe_status "$artifact_dir/pdb_safe_status_post_reboot.txt" post_reboot

"$safe_logcat" --mode dump --serial "$serial" \
  --output "$artifact_dir/frp_filtered_logcat.txt" \
  --stderr "$artifact_dir/frp_filtered_logcat.stderr" \
  --pii-marker "$artifact_dir/frp_filtered_logcat_pii.env" ||
  stop_with_failure 'tag-filtered post-reboot logcat capture failed'
[[ ! -e "$artifact_dir/frp_filtered_logcat_pii.env" ]] ||
  stop_with_failure 'post-reboot filtered log contained a discarded account-like identifier'
log="$artifact_dir/frp_filtered_logcat.txt"
pdb_log_signal_count="$(grep -Fc 'PersistentDataBlockService:' "$log" || true)"
missing_service_count="$(grep -Fc 'No service published for: persistent_data_block' "$log" || true)"
missing_wrapper_count="$(grep -Fc 'Manager wrapper not available: persistent_data_block' "$log" || true)"
failed_set_count="$(grep -Eic '(Failed to set FRP secret|Cannot set FRP secret|FactoryResetProtectionManager.*(fail|error))' "$log" || true)"
accountless_clear_count="$(grep -Eic '(No LSKF is set, clearing accounts for FRP|Attempting to clear FRP secret because no accounts were given)' "$log" || true)"
pdb_error_fatal_count="$(grep -Ec ' [EF] PersistentDataBlockService:' "$log" || true)"
focused_avc_count="$(grep -Eic 'avc: *denied.*(frp_block_device|persistent_data_block|/dev/block/.*/frp)' "$log" || true)"
[[ "$pdb_log_signal_count" -ge 1 && "$missing_service_count" == 0 &&
   "$missing_wrapper_count" == 0 && "$failed_set_count" == 0 && "$accountless_clear_count" == 0 &&
   "$pdb_error_fatal_count" == 0 && "$focused_avc_count" == 0 ]] ||
  stop_with_failure 'post-reboot filtered log lacks PDB evidence or contains a scoped failure/clear signal'

sleep "$stability_seconds"
[[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$new_boot_id" ]] ||
  stop_with_failure 'boot ID changed during the post-reboot stability window'
[[ "$(shell_value 'pidof system_server')" == "$post_reboot_system_server_pid" ]] ||
  stop_with_failure 'system_server restarted during the post-reboot stability window'
[[ "$(shell_value 'am get-started-user-state 0')" == RUNNING_UNLOCKED ]] ||
  stop_with_failure 'user 0 left RUNNING_UNLOCKED during the stability window'
[[ "$(live_account_count)" == "$post_pin_google_account_count" ]] ||
  stop_with_failure 'Google-account count drifted during the stability window'
[[ "$("$adb_bin" -s "$serial" get-state 2>/dev/null)" == device ]] ||
  stop_with_failure 'serial-scoped ADB was lost during the stability window'

finish_timestamp="$(date --iso-8601=seconds)"
{
  printf 'schema=tb321fu_m9712_frp_gate_f_persistence_reboot_v1\n'
  printf 'classification=tb321fu_m9712_frp_gate_f_persistence_reboot_machine_pass\n'
  printf 'start_timestamp=%s\n' "$start_timestamp"
  printf 'dispatch_timestamp=%s\n' "$dispatch_timestamp"
  printf 'finish_timestamp=%s\n' "$finish_timestamp"
  printf 'serial=%s\n' "$serial"
  printf 'authorization_sha256=%s\n' "$authorization_sha256"
  printf 'authorization_review_sha256=%s\n' "$authorization_review_sha256"
  printf 'host_gates_review_sha256=%s\n' "$host_gates_review_sha256"
  printf 'authorization_gate_sha256=%s\n' "$authorization_gate_sha256"
  printf 'safe_logcat_sha256=%s\n' "$safe_logcat_sha256"
  printf 'preflight_sha256=%s\n' "$preflight_sha256"
  printf 'pin_observer_sha256=%s\n' "$pin_observer_sha256"
  printf 'executor_sha256=%s\n' "$executor_sha256"
  printf 'executor_review_sha256=%s\n' "$executor_review_sha256"
  printf 'post_pin_summary_sha256=%s\n' "$(sha256sum "$post_pin_summary" | awk '{print $1}')"
  printf 'post_pin_manifest_sha256=%s\n' "$(sha256sum "$post_pin_manifest" | awk '{print $1}')"
  printf 'pre_reboot_boot_id=%s\n' "$post_pin_boot_id"
  printf 'post_reboot_boot_id=%s\n' "$new_boot_id"
  printf 'pre_reboot_system_server_pid=%s\n' "$post_pin_system_server_pid"
  printf 'post_reboot_system_server_pid=%s\n' "$post_reboot_system_server_pid"
  printf 'google_account_count=%s\n' "$post_pin_google_account_count"
  printf 'human_preflight_observation_sha256=%s\n' "$human_preflight_observation_sha256"
  printf 'developer_options_reports_bootloader_already_unlocked=yes\n'
  printf 'oem_unlock_or_bootloader_lock_state_changed=no\n'
  printf 'account_identifiers_stored=no\n'
  printf 'has_secure_screen_lock=true\n'
  printf 'user0_state=RUNNING_UNLOCKED\n'
  printf 'credential_material_received=no\n'
  printf 'frp_secret_file_presence_without_contents=yes\n'
  printf 'frp_secret_pdb_presence_without_contents=yes\n'
  printf 'frp_secret_tmp_present=no\n'
  printf 'frp_credential_handle_present=yes\n'
  printf 'normal_reboot_invocation_count=1\n'
  printf 'automatic_reboot_retry=none\n'
  printf 'pdb_log_signal_count=%s\n' "$pdb_log_signal_count"
  printf 'missing_service_count=0\n'
  printf 'missing_wrapper_count=0\n'
  printf 'failed_set_count=0\n'
  printf 'accountless_clear_count=0\n'
  printf 'pdb_error_fatal_count=0\n'
  printf 'focused_avc_count=0\n'
  printf 'system_server_stability_seconds=%s\n' "$stability_seconds"
  printf 'raw_frp_access=none\n'
  printf 'recovery_entry=none\n'
  printf 'factory_reset=none\n'
  printf 'partition_writes=none\n'
  printf 'out_deletion=none\n'
  printf 'clean_build=none\n'
  printf 'ccache_change=none\n'
  printf 'factory_reset_authorized_by_this_output=no\n'
} > "$artifact_dir/summary.env"

chmod 0444 "$artifact_dir"/*.env "$artifact_dir"/*.txt "$artifact_dir"/*.stderr
sha256sum "$artifact_dir"/* > "$artifact_dir/artifact_sha256.txt"
chmod 0444 "$artifact_dir/artifact_sha256.txt"
sed -n '1,140p' "$artifact_dir/summary.env"
