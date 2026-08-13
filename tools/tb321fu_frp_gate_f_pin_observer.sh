#!/usr/bin/env bash
set -euo pipefail

phase=""
authorization_file=""
review_file=""
implementation_review_file=""
preflight_dir=""
artifact_dir=""
human_preflight_observation_file=""
observer_timeout_seconds=180

script_dir="$(cd "$(dirname "$0")" && pwd)"
authorization_gate="$script_dir/tb321fu_frp_gate_f_authorization_gate.sh"
safe_logcat="$script_dir/tb321fu_frp_gate_f_safe_logcat.sh"
artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'
serial='HA2C5K1V'
expected_vbmeta_digest='bb8bf60bf157bc8254d9faec1f5ab5adeea6346c3adb59fccf66305a30610234'
adb_bin="$(command -v adb || true)"
observer_pid=""
observer_owned=no

usage() {
  cat <<'EOF'
Usage:
  tb321fu_frp_gate_f_pin_observer.sh --phase arm|finish \
    --authorization FILE --review FILE --implementation-review FILE \
    --preflight-dir DIRECTORY [--human-preflight-observation FILE] \
    --artifact-dir DIRECTORY [--timeout-seconds 1..180]

arm validates the exact Choice-A authorization, a same-boot read-only preflight
no more than 15 minutes old and a fixed PII-free physical Settings observation
that the bootloader is already unlocked. It then starts a serial-scoped,
tag-filtered logcat observer. It does not set a PIN or change device state.

After the human physically sets the private PIN, finish validates the same
boot/process/account identity, normal GMS FRP-secret success, secure-screen
state and PDB safe status without reading any secret or account identifier.

This tool never accepts or transmits a PIN, password, account identifier or
second factor. It never reboots, wipes, flashes, reads raw FRP, runs a build or
changes ccache. A post-PIN pass does not authorize the persistence reboot or
Recovery factory reset; those remain later phase gates.
EOF
}

stop_observer() {
  if [[ -n "$observer_pid" && "$observer_pid" =~ ^[0-9]+$ ]] &&
     kill -0 "$observer_pid" 2>/dev/null; then
    kill "$observer_pid" 2>/dev/null || true
    wait "$observer_pid" 2>/dev/null || true
  fi
}

fail() {
  local message="$*"
  printf 'Gate F PIN observer: %s\n' "$message" >&2
  stop_observer
  if [[ -n "$artifact_dir" && "$artifact_dir" == /* && -d "$artifact_dir" &&
     ! -L "$artifact_dir" &&
     "$(realpath "$(dirname "$artifact_dir")" 2>/dev/null || true)" == "$artifact_root" &&
     "$(realpath "$(dirname "$(realpath "$artifact_dir")")" 2>/dev/null || true)" == "$artifact_root" ]]; then
    if [[ -f "$artifact_dir/pin_filtered_logcat.txt" ]] &&
       grep -Eiq 'Account \{name=|[[:alnum:]._%+-]+@[[:alnum:]-]+(\.[[:alnum:]-]+)*\.[[:alpha:]][[:alpha:]]+' \
         "$artifact_dir/pin_filtered_logcat.txt"; then
      : > "$artifact_dir/pin_filtered_logcat.txt"
    fi
    {
      printf 'classification=tb321fu_m9711_frp_gate_f_pin_observer_fail\n'
      printf 'phase=%s\n' "${phase:-unknown}"
      printf 'finish_timestamp=%s\n' "$(date --iso-8601=seconds)"
      printf 'failure=%s\n' "${message//$'\n'/ }"
      printf 'credential_material_received=no\n'
      printf 'account_identifiers_stored=no\n'
      printf 'raw_frp_access=none\n'
      printf 'factory_reset=none\n'
      printf 'partition_writes=none\n'
      printf 'clean_build=none\n'
      printf 'ccache_change=none\n'
    } > "$artifact_dir/failure.env"
  fi
  exit 2
}

cleanup() {
  if [[ "$observer_owned" == yes ]]; then
    stop_observer
  fi
}
trap cleanup EXIT INT TERM

while (($#)); do
  case "$1" in
    --phase) phase="${2:?missing --phase value}"; shift 2 ;;
    --authorization) authorization_file="${2:?missing --authorization value}"; shift 2 ;;
    --review) review_file="${2:?missing --review value}"; shift 2 ;;
    --implementation-review)
      implementation_review_file="${2:?missing --implementation-review value}"
      shift 2
      ;;
    --preflight-dir) preflight_dir="${2:?missing --preflight-dir value}"; shift 2 ;;
    --human-preflight-observation)
      human_preflight_observation_file="${2:?missing --human-preflight-observation value}"
      shift 2
      ;;
    --artifact-dir) artifact_dir="${2:?missing --artifact-dir value}"; shift 2 ;;
    --timeout-seconds) observer_timeout_seconds="${2:?missing --timeout-seconds value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) fail "unknown option: $1" ;;
  esac
done

case "$phase" in arm|finish) ;; *) fail '--phase must be arm or finish' ;; esac
[[ "$observer_timeout_seconds" =~ ^[0-9]+$ ]] &&
  (( observer_timeout_seconds >= 1 && observer_timeout_seconds <= 180 )) ||
  fail '--timeout-seconds must be an integer from 1 through 180'
[[ -n "$authorization_file" && -f "$authorization_file" ]] ||
  fail '--authorization must name an existing regular file'
[[ -n "$review_file" && -f "$review_file" ]] ||
  fail '--review must name an existing regular file'
[[ -n "$implementation_review_file" && -f "$implementation_review_file" &&
   ! -L "$implementation_review_file" ]] ||
  fail '--implementation-review must name a non-symlink regular file'
[[ -n "$preflight_dir" && -d "$preflight_dir" ]] ||
  fail '--preflight-dir must name an existing directory'
[[ -n "$artifact_dir" && "$artifact_dir" == /* ]] ||
  fail '--artifact-dir must be absolute'
if [[ "$phase" == arm ]]; then
  [[ -n "$human_preflight_observation_file" &&
     -f "$human_preflight_observation_file" &&
     ! -L "$human_preflight_observation_file" ]] ||
    fail 'arm requires --human-preflight-observation as a non-symlink regular file'
else
  [[ -z "$human_preflight_observation_file" ]] ||
    fail 'finish does not accept --human-preflight-observation'
fi
[[ -n "$adb_bin" && -x "$adb_bin" ]] || fail 'adb is unavailable'
[[ -x "$safe_logcat" ]] || fail 'safe logcat collector is missing or not executable'

authorization_file="$(realpath "$authorization_file")"
review_file="$(realpath "$review_file")"
implementation_review_file="$(realpath "$implementation_review_file")"
preflight_dir="$(realpath "$preflight_dir")"
[[ "$phase" == arm ]] &&
  human_preflight_observation_file="$(realpath "$human_preflight_observation_file")"
preflight_parent="$(realpath "$(dirname "$preflight_dir")")"
artifact_parent="$(realpath "$(dirname "$artifact_dir")" 2>/dev/null || true)"
[[ "$artifact_parent" == "$artifact_root" ]] || fail 'artifact directory has the wrong parent'

if [[ "$phase" == arm ]]; then
  if [[ -e "$artifact_dir" ]]; then
    [[ -d "$artifact_dir" && ! -L "$artifact_dir" &&
       -z "$(find "$artifact_dir" -mindepth 1 -maxdepth 1 -print -quit)" ]] ||
      fail 'arm artifact directory must be absent or empty'
  else
    mkdir "$artifact_dir"
  fi
else
  [[ -d "$artifact_dir" && ! -L "$artifact_dir" ]] ||
    fail 'finish artifact directory does not exist or is a symlink'
fi
artifact_dir="$(realpath "$artifact_dir")"
[[ "$(realpath "$(dirname "$artifact_dir")")" == "$artifact_root" ]] ||
  fail 'resolved artifact directory escaped the frozen M9.709 artifact root'

# A finish invocation adopts the exact still-running observer as early as it
# can do so safely.  Any subsequent authorization, manifest or live-state
# failure will then terminate the bounded observer through fail()/EXIT rather
# than leave it streaming until its independent deadline.
if [[ "$phase" == finish && -f "$artifact_dir/arm.env" && ! -L "$artifact_dir/arm.env" ]]; then
  early_observer_pid="$(awk -F= '$1 == "observer_pid" {count++; value=$2} END {if (count == 1) print value}' \
    "$artifact_dir/arm.env")"
  early_observer_start_ticks="$(awk -F= '$1 == "observer_start_ticks" {count++; value=$2} END {if (count == 1) print value}' \
    "$artifact_dir/arm.env")"
  if [[ "$early_observer_pid" =~ ^[0-9]+$ && "$early_observer_start_ticks" =~ ^[0-9]+$ ]] &&
     kill -0 "$early_observer_pid" 2>/dev/null &&
     [[ "$(awk '{print $22}' "/proc/$early_observer_pid/stat" 2>/dev/null || true)" == \
       "$early_observer_start_ticks" ]]; then
    early_observer_cmdline="$(tr '\0' ' ' < "/proc/$early_observer_pid/cmdline" 2>/dev/null || true)"
    if [[ "$early_observer_cmdline" == *"$safe_logcat"* &&
       "$early_observer_cmdline" == *"--mode stream --serial $serial"* ]]; then
      observer_pid="$early_observer_pid"
      observer_owned=yes
    fi
  fi
fi

[[ "$preflight_parent" == "$artifact_root" ]] || fail 'preflight directory has the wrong parent'
[[ "$(realpath "$(dirname "$implementation_review_file")")" == "$artifact_root" ]] ||
  fail 'implementation review must be a direct child of the frozen M9.709 artifact root'
[[ "$(basename "$implementation_review_file")" == codex_m9711_host_gates_final_audit.txt ]] ||
  fail 'implementation review basename is not the canonical M9.711 final-review name'
implementation_review_mode="$(stat -c '%a' "$implementation_review_file")"
[[ "$implementation_review_mode" =~ ^[0-7]{3,4}$ ]] &&
  (( (8#$implementation_review_mode & 8#022) == 0 )) ||
  fail 'implementation review is group/world writable'
implementation_review_sha256_initial="$(sha256sum "$implementation_review_file" | awk '{print $1}')"
if [[ "$phase" == arm ]]; then
  [[ "$(realpath "$(dirname "$human_preflight_observation_file")")" == "$artifact_root" ]] ||
    fail 'human preflight observation must be a direct child of the frozen M9.709 artifact root'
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
  [[ "$(file_value_exact "$file" "$key")" == "$expected" ]] ||
    fail "$file $key mismatch"
}

implementation_review_value_exact() {
  local key="$1" expected="$2" exact_count key_count
  exact_count="$(grep -Fxc "$key=$expected" "$implementation_review_file" || true)"
  key_count="$(grep -Ec "^${key}=" "$implementation_review_file" || true)"
  [[ "$exact_count" == 1 && "$key_count" == 1 ]] ||
    fail "implementation review must map exactly one $key=$expected"
}

timestamp_epoch() {
  local value="$1" label="$2"
  [[ "$value" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([+-][0-9]{2}:[0-9]{2}|Z)$ ]] ||
    fail "$label must be ISO-8601 with timezone"
  date -d "$value" +%s 2>/dev/null || fail "$label is not parseable"
}

authorization_gate_output="$artifact_dir/authorization_gate_${phase}.env"
"$authorization_gate" --authorization "$authorization_file" --review "$review_file" \
  > "$authorization_gate_output" || fail 'exact Choice-A authorization gate rejected'
grep -Fqx 'classification=tb321fu_m9710_frp_gate_f_authorization_pass' \
  "$authorization_gate_output" || fail 'authorization gate classification is not pass'

authorization_gate_sha256="$(sha256sum "$authorization_gate" | awk '{print $1}')"
safe_logcat_sha256="$(sha256sum "$safe_logcat" | awk '{print $1}')"
preflight_sha256="$(sha256sum "$script_dir/tb321fu_frp_gate_f_preflight.sh" | awk '{print $1}')"
pin_observer_sha256="$(sha256sum "$(realpath "$0")" | awk '{print $1}')"
implementation_review_value_exact AUDITOR Codex
implementation_review_value_exact VERDICT APPROVE_M9711_HOST_GATES
implementation_review_value_exact BLOCKING_FINDINGS 0
implementation_review_value_exact MAPPED_AUTHORIZATION_GATE_SHA256 "$authorization_gate_sha256"
implementation_review_value_exact MAPPED_SAFE_LOGCAT_SHA256 "$safe_logcat_sha256"
implementation_review_value_exact MAPPED_PREFLIGHT_SHA256 "$preflight_sha256"
implementation_review_value_exact MAPPED_PIN_OBSERVER_SHA256 "$pin_observer_sha256"
implementation_review_value_exact REAL_DEVICE_CONTACT none
implementation_review_value_exact RAW_FRP_BOUNDARY prohibited
implementation_review_value_exact CLEAN_BUILD_BOUNDARY prohibited
implementation_review_sha256="$(sha256sum "$implementation_review_file" | awk '{print $1}')"
[[ "$implementation_review_sha256" == "$implementation_review_sha256_initial" ]] ||
  fail 'implementation review changed during validation'

preflight_summary="$preflight_dir/summary.env"
preflight_manifest="$preflight_dir/artifact_sha256.txt"
[[ -f "$preflight_summary" && -f "$preflight_manifest" ]] ||
  fail 'preflight summary or digest manifest is missing'
[[ -z "$(find "$preflight_dir" -mindepth 1 -maxdepth 1 ! -type f -print -quit)" ]] ||
  fail 'preflight artifact directory contains a non-regular entry'
manifest_entry_count="$(wc -l < "$preflight_manifest" | tr -d '[:space:]')"
actual_file_count="$(find "$preflight_dir" -mindepth 1 -maxdepth 1 -type f \
  ! -name artifact_sha256.txt -printf '%f\n' | wc -l | tr -d '[:space:]')"
[[ "$manifest_entry_count" =~ ^[0-9]+$ && "$actual_file_count" =~ ^[0-9]+$ &&
   "$manifest_entry_count" == "$actual_file_count" && "$manifest_entry_count" -ge 1 ]] ||
  fail 'preflight digest manifest does not cover the exact file set'
while IFS= read -r file; do
  absolute_file="$(realpath "$file")"
  [[ "$(awk -v path="$absolute_file" '$2 == path {count++} END {print count + 0}' \
    "$preflight_manifest")" == 1 ]] ||
    fail 'preflight manifest is missing or duplicates an artifact path'
done < <(find "$preflight_dir" -mindepth 1 -maxdepth 1 -type f ! -name artifact_sha256.txt -print)
(
  cd "$preflight_dir"
  while read -r digest path; do
    [[ "$digest" =~ ^[0-9a-f]{64}$ && "$path" == "$preflight_dir/"* ]] || exit 1
    relative="${path#"$preflight_dir/"}"
    [[ "$relative" != */* && -f "$relative" && ! -L "$relative" ]] || exit 1
    [[ "$(sha256sum "$relative" | awk '{print $1}')" == "$digest" ]] || exit 1
  done < "$preflight_manifest"
) || fail 'preflight digest manifest validation failed'
expect_value "$preflight_summary" schema tb321fu_m9711_frp_gate_f_preflight_v1
expect_value "$preflight_summary" classification tb321fu_m9711_frp_gate_f_preflight_pass
expect_value "$preflight_summary" serial "$serial"
expect_value "$preflight_summary" build_type user
expect_value "$preflight_summary" debuggable 0
expect_value "$preflight_summary" selinux Enforcing
expect_value "$preflight_summary" crypto_state encrypted
expect_value "$preflight_summary" setup_complete 1
expect_value "$preflight_summary" device_provisioned 1
expect_value "$preflight_summary" has_secure_screen_lock false
expect_value "$preflight_summary" persistent_data_block_service found
expect_value "$preflight_summary" raw_frp_access none
expect_value "$preflight_summary" factory_reset none
expect_value "$preflight_summary" partition_writes none
expect_value "$preflight_summary" pin_action_authorized_by_this_output no
expect_value "$preflight_summary" factory_reset_authorized_by_this_output no

authorization_sha256="$(sha256sum "$authorization_file" | awk '{print $1}')"
review_sha256="$(sha256sum "$review_file" | awk '{print $1}')"
expect_value "$preflight_summary" authorization_sha256 "$authorization_sha256"
expect_value "$preflight_summary" authorization_review_sha256 "$review_sha256"
expect_value "$preflight_summary" implementation_review_sha256 "$implementation_review_sha256"
expect_value "$preflight_summary" authorization_gate_sha256 "$authorization_gate_sha256"
expect_value "$preflight_summary" safe_logcat_sha256 "$safe_logcat_sha256"
expect_value "$preflight_summary" preflight_sha256 "$preflight_sha256"
expect_value "$preflight_summary" pin_observer_sha256 "$pin_observer_sha256"
preflight_boot_id="$(file_value_exact "$preflight_summary" boot_id)"
preflight_system_server_pid="$(file_value_exact "$preflight_summary" system_server_pid)"
preflight_google_account_count="$(file_value_exact "$preflight_summary" google_account_count)"
preflight_finish_timestamp="$(file_value_exact "$preflight_summary" finish_timestamp)"
preflight_finish_epoch="$(timestamp_epoch "$preflight_finish_timestamp" preflight_finish_timestamp)"
now_epoch="$(date +%s)"
(( preflight_finish_epoch <= now_epoch + 300 )) || fail 'preflight timestamp is in the future'
(( now_epoch - preflight_finish_epoch <= 900 )) || fail 'preflight is older than 15 minutes'

retained_human_preflight="$artifact_dir/human_preflight_observation.env"
if [[ "$phase" == arm ]]; then
  [[ ! -e "$retained_human_preflight" && ! -L "$retained_human_preflight" ]] ||
    fail 'retained human preflight path already exists or is a symlink'
  human_preflight_source_sha256="$(sha256sum "$human_preflight_observation_file" | awk '{print $1}')"
  human_preflight_snapshot="$(<"$human_preflight_observation_file")"
  if ! printf '%s\n' "$human_preflight_snapshot" | awk '
    NR == 1 {ok = ($0 == "schema=tb321fu_m9711_frp_gate_f_oem_unlock_ui_preflight_v1")}
    NR == 2 {ok = ok && ($0 ~ /^observation_timestamp=[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([+-][0-9]{2}:[0-9]{2}|Z)$/)}
    NR == 3 {ok = ok && ($0 ~ /^preflight_summary_sha256=[0-9a-f]{64}$/)}
    NR == 4 {ok = ok && ($0 == "developer_options_reports_bootloader_already_unlocked=yes")}
    NR == 5 {ok = ok && ($0 == "oem_unlock_or_bootloader_lock_state_changed=no")}
    END {exit !(ok && NR == 5)}
  '; then
    fail 'human preflight observation is not the exact safe ordered five-line schema'
  fi
  printf '%s\n' "$human_preflight_snapshot" > "$retained_human_preflight"
  chmod 0444 "$retained_human_preflight"
  [[ "$(sha256sum "$retained_human_preflight" | awk '{print $1}')" == \
     "$human_preflight_source_sha256" ]] ||
    fail 'human preflight observation changed during capture or lacks canonical final newline'
else
  [[ -f "$retained_human_preflight" && ! -L "$retained_human_preflight" ]] ||
    fail 'retained human preflight observation is missing'
fi
[[ "$(wc -l < "$retained_human_preflight" | tr -d '[:space:]')" == 5 ]] ||
  fail 'human preflight observation must contain exactly five lines'
expect_value "$retained_human_preflight" schema tb321fu_m9711_frp_gate_f_oem_unlock_ui_preflight_v1
expect_value "$retained_human_preflight" preflight_summary_sha256 \
  "$(sha256sum "$preflight_summary" | awk '{print $1}')"
expect_value "$retained_human_preflight" developer_options_reports_bootloader_already_unlocked yes
expect_value "$retained_human_preflight" oem_unlock_or_bootloader_lock_state_changed no
human_preflight_timestamp="$(file_value_exact "$retained_human_preflight" observation_timestamp)"
human_preflight_epoch="$(timestamp_epoch "$human_preflight_timestamp" human_preflight_observation_timestamp)"
now_epoch="$(date +%s)"
(( human_preflight_epoch >= preflight_finish_epoch &&
   human_preflight_epoch <= now_epoch + 300 &&
   now_epoch - human_preflight_epoch <= 900 )) ||
  fail 'human preflight observation predates preflight, is in the future, or is older than 15 minutes'
human_preflight_sha256="$(sha256sum "$retained_human_preflight" | awk '{print $1}')"

shell_value() {
  "$adb_bin" -s "$serial" shell "$1" 2>/dev/null | tr -d '\r' | sed -n '1p'
}

shell_output() {
  "$adb_bin" -s "$serial" shell "$1" 2>/dev/null | tr -d '\r'
}

[[ "$("$adb_bin" -s "$serial" get-state 2>/dev/null)" == device ]] ||
  fail 'serial-scoped ADB is unavailable'
live_boot_id="$(shell_value 'cat /proc/sys/kernel/random/boot_id')"
live_system_server_pid="$(shell_value 'pidof system_server')"
[[ "$live_boot_id" == "$preflight_boot_id" ]] || fail 'live boot differs from the preflight'
[[ "$live_system_server_pid" == "$preflight_system_server_pid" ]] ||
  fail 'system_server differs from the preflight'
[[ "$(shell_value 'getprop ro.boot.slot_suffix')" == _a ]] || fail 'live slot is not A'
[[ "$(shell_value 'getprop ro.frp.pst')" == /dev/block/bootdevice/by-name/frp ]] ||
  fail 'FRP property drifted'
[[ "$(shell_value 'getprop ro.boot.vbmeta.digest')" == "$expected_vbmeta_digest" ]] ||
  fail 'M9.709 AVB identity drifted'
[[ "$("$adb_bin" -s "$serial" shell service check persistent_data_block 2>&1 | tr -d '\r')" == \
  'Service persistent_data_block: found' ]] || fail 'persistent_data_block is unavailable'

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

current_account_count="$(live_account_count)"
[[ "$current_account_count" == "$preflight_google_account_count" ]] ||
  fail 'Google account count differs from the PII-free preflight count'

if [[ "$phase" == arm ]]; then
  [[ "$(live_secure_state)" == false ]] || fail 'device is already secure before the PIN action'
  arm_timestamp="$(date --iso-8601=seconds)"
  arm_epoch="$(date +%s)"
  observer_deadline_epoch=$((arm_epoch + observer_timeout_seconds))
  nohup "$safe_logcat" --mode stream --serial "$serial" \
    --output "$artifact_dir/pin_filtered_logcat.txt" \
    --stderr "$artifact_dir/pin_filtered_logcat.stderr" \
    --pii-marker "$artifact_dir/pin_filtered_logcat_pii.env" \
    --max-seconds "$observer_timeout_seconds" \
    > "$artifact_dir/safe_logcat.stdout" \
    2> "$artifact_dir/safe_logcat.stderr" < /dev/null &
  observer_pid=$!
  observer_owned=yes
  sleep 2
  kill -0 "$observer_pid" 2>/dev/null || fail 'tag-filtered PIN observer exited at startup'
  observer_start_ticks="$(awk '{print $22}' "/proc/$observer_pid/stat" 2>/dev/null || true)"
  [[ "$observer_start_ticks" =~ ^[0-9]+$ ]] || fail 'observer process start identity is unavailable'
  observer_cmdline="$(tr '\0' ' ' < "/proc/$observer_pid/cmdline" 2>/dev/null || true)"
  [[ "$observer_cmdline" == *"$safe_logcat"* &&
     "$observer_cmdline" == *"--mode stream --serial $serial"* ]] ||
    fail 'observer process command identity is wrong'
  {
    printf 'schema=tb321fu_m9711_frp_gate_f_pin_arm_v1\n'
    printf 'classification=tb321fu_m9711_frp_gate_f_pin_observer_armed\n'
    printf 'arm_timestamp=%s\n' "$arm_timestamp"
    printf 'serial=%s\n' "$serial"
    printf 'authorization_sha256=%s\n' "$authorization_sha256"
    printf 'authorization_review_sha256=%s\n' "$review_sha256"
    printf 'implementation_review_sha256=%s\n' "$implementation_review_sha256"
    printf 'authorization_gate_sha256=%s\n' "$authorization_gate_sha256"
    printf 'safe_logcat_sha256=%s\n' "$safe_logcat_sha256"
    printf 'preflight_sha256=%s\n' "$preflight_sha256"
    printf 'pin_observer_sha256=%s\n' "$pin_observer_sha256"
    printf 'preflight_summary_sha256=%s\n' "$(sha256sum "$preflight_summary" | awk '{print $1}')"
    printf 'human_preflight_observation_sha256=%s\n' "$human_preflight_sha256"
    printf 'human_preflight_observation_timestamp=%s\n' "$human_preflight_timestamp"
    printf 'developer_options_reports_bootloader_already_unlocked=yes\n'
    printf 'oem_unlock_or_bootloader_lock_state_changed=no\n'
    printf 'preflight_finish_timestamp=%s\n' "$preflight_finish_timestamp"
    printf 'boot_id=%s\n' "$live_boot_id"
    printf 'system_server_pid=%s\n' "$live_system_server_pid"
    printf 'google_account_count=%s\n' "$current_account_count"
    printf 'account_identifiers_stored=no\n'
    printf 'has_secure_screen_lock=false\n'
    printf 'observer_pid=%s\n' "$observer_pid"
    printf 'observer_start_ticks=%s\n' "$observer_start_ticks"
    printf 'observer_timeout_seconds=%s\n' "$observer_timeout_seconds"
    printf 'observer_deadline_epoch=%s\n' "$observer_deadline_epoch"
    printf 'credential_material_received=no\n'
    printf 'device_mutation_by_arm=none\n'
    printf 'raw_frp_access=none\n'
    printf 'factory_reset=none\n'
    printf 'partition_writes=none\n'
    printf 'next_action=human_physically_sets_private_pin_without_disclosure\n'
    printf 'post_pin_pass_authorizes_reboot_or_reset=no\n'
  } > "$artifact_dir/arm.env"
  chmod 0444 "$artifact_dir/arm.env" "$authorization_gate_output"
  observer_owned=no
  cat <<EOF
classification=tb321fu_m9711_frp_gate_f_pin_observer_armed
serial=$serial
boot_id=$live_boot_id
preflight_age_seconds=$((now_epoch - preflight_finish_epoch))
credential_material_received=no
physical_action_required=set_private_pin_in_android_settings
do_not_disclose_pin_or_account_credentials=yes
observer_timeout_seconds=$observer_timeout_seconds
finish_deadline=before_observer_deadline_and_within_15_minutes_of_preflight_finish
reboot_or_factory_reset_authorized_by_arm=no
EOF
  exit 0
fi

arm_file="$artifact_dir/arm.env"
[[ -f "$arm_file" && ! -L "$arm_file" ]] || fail 'arm record is missing'
expect_value "$arm_file" schema tb321fu_m9711_frp_gate_f_pin_arm_v1
expect_value "$arm_file" classification tb321fu_m9711_frp_gate_f_pin_observer_armed
expect_value "$arm_file" serial "$serial"
expect_value "$arm_file" authorization_sha256 "$authorization_sha256"
expect_value "$arm_file" authorization_review_sha256 "$review_sha256"
expect_value "$arm_file" implementation_review_sha256 "$implementation_review_sha256"
expect_value "$arm_file" authorization_gate_sha256 "$authorization_gate_sha256"
expect_value "$arm_file" safe_logcat_sha256 "$safe_logcat_sha256"
expect_value "$arm_file" preflight_sha256 "$preflight_sha256"
expect_value "$arm_file" pin_observer_sha256 "$pin_observer_sha256"
expect_value "$arm_file" preflight_summary_sha256 "$(sha256sum "$preflight_summary" | awk '{print $1}')"
expect_value "$arm_file" human_preflight_observation_sha256 "$human_preflight_sha256"
expect_value "$arm_file" human_preflight_observation_timestamp "$human_preflight_timestamp"
expect_value "$arm_file" developer_options_reports_bootloader_already_unlocked yes
expect_value "$arm_file" oem_unlock_or_bootloader_lock_state_changed no
expect_value "$arm_file" boot_id "$preflight_boot_id"
expect_value "$arm_file" system_server_pid "$preflight_system_server_pid"
expect_value "$arm_file" google_account_count "$preflight_google_account_count"
expect_value "$arm_file" account_identifiers_stored no
expect_value "$arm_file" has_secure_screen_lock false
expect_value "$arm_file" device_mutation_by_arm none
expect_value "$arm_file" raw_frp_access none
expect_value "$arm_file" factory_reset none
expect_value "$arm_file" partition_writes none
expect_value "$arm_file" post_pin_pass_authorizes_reboot_or_reset no

observer_pid="$(file_value_exact "$arm_file" observer_pid)"
observer_start_ticks="$(file_value_exact "$arm_file" observer_start_ticks)"
arm_observer_timeout_seconds="$(file_value_exact "$arm_file" observer_timeout_seconds)"
observer_deadline_epoch="$(file_value_exact "$arm_file" observer_deadline_epoch)"
[[ "$observer_pid" =~ ^[0-9]+$ && "$observer_start_ticks" =~ ^[0-9]+$ &&
   "$arm_observer_timeout_seconds" =~ ^[0-9]+$ && "$observer_deadline_epoch" =~ ^[0-9]+$ ]] ||
  fail 'observer identity fields are invalid'
[[ "$arm_observer_timeout_seconds" == "$observer_timeout_seconds" ]] ||
  fail 'finish timeout differs from the armed observer bound'
(( $(date +%s) <= observer_deadline_epoch )) || fail 'tag-filtered PIN observer deadline expired'
kill -0 "$observer_pid" 2>/dev/null || fail 'tag-filtered PIN observer is no longer running'
[[ "$(awk '{print $22}' "/proc/$observer_pid/stat" 2>/dev/null || true)" == "$observer_start_ticks" ]] ||
  fail 'observer PID was reused or its identity drifted'
observer_cmdline="$(tr '\0' ' ' < "/proc/$observer_pid/cmdline" 2>/dev/null || true)"
[[ "$observer_cmdline" == *"$safe_logcat"* &&
   "$observer_cmdline" == *"--mode stream --serial $serial"* ]] ||
  fail 'observer process command identity drifted'
observer_owned=yes

deadline=$((SECONDS + observer_timeout_seconds))
post_pin_safe=no
while (( SECONDS < deadline )); do
  [[ "$(shell_value 'cat /proc/sys/kernel/random/boot_id')" == "$preflight_boot_id" ]] ||
    fail 'device rebooted during the PIN action window'
  [[ "$(shell_value 'pidof system_server')" == "$preflight_system_server_pid" ]] ||
    fail 'system_server restarted during the PIN action window'
  secure_state="$(live_secure_state)"
  shell_output "dumpsys persistent_data_block | sed -n \
    -e '/^FRP state:/p' \
    -e '/^FRP secret file .* exists, contents omitted\\.$/p' \
    -e '/^FRP secret present but omitted\\.$/p' \
    -e '/^FRP magic not found$/p' \
    -e '/^Verified boot state:/p' \
    -e '/^Has FRP credential handle:/p'" > "$artifact_dir/pdb_safe_status_post_pin.txt"
  pdb_tmp_count="$(grep -Fxc \
    'FRP secret file /data/system/frp_secret_tmp exists, contents omitted.' \
    "$artifact_dir/pdb_safe_status_post_pin.txt" || true)"
  success_count="$(grep -Fc 'FactoryResetProtectionManager: Successfully wrote new FRP secret' \
    "$artifact_dir/pin_filtered_logcat.txt" 2>/dev/null || true)"
  pdb_safe_field_count="$(wc -l < "$artifact_dir/pdb_safe_status_post_pin.txt" | tr -d '[:space:]')"
  pdb_safe_exact=yes
  [[ "$pdb_safe_field_count" == 5 && "$pdb_tmp_count" == 0 ]] || pdb_safe_exact=no
  for expected in \
    'FRP state: false' \
    'FRP secret file /data/system/frp_secret exists, contents omitted.' \
    'FRP secret present but omitted.' \
    'Verified boot state: orange' \
    'Has FRP credential handle: true'; do
    [[ "$(grep -Fxc "$expected" "$artifact_dir/pdb_safe_status_post_pin.txt" || true)" == 1 ]] ||
      pdb_safe_exact=no
  done
  if [[ "$secure_state" == true && "$success_count" -ge 1 && "$pdb_safe_exact" == yes ]]; then
    post_pin_safe=yes
    break
  fi
  sleep 2
done
[[ "$post_pin_safe" == yes ]] ||
  fail "post-PIN normal GMS/PDB success evidence did not converge within ${observer_timeout_seconds} seconds"

stop_observer
observer_owned=no
observer_pid=""
[[ ! -e "$artifact_dir/pin_filtered_logcat_pii.env" ]] ||
  fail 'tag-filtered PIN log contained an account-like identifier discarded before storage'

finish_timestamp="$(date --iso-8601=seconds)"
finish_epoch="$(timestamp_epoch "$finish_timestamp" finish_timestamp)"
(( finish_epoch - preflight_finish_epoch <= 900 )) ||
  fail 'PIN success was not completed within 15 minutes of the preflight'
final_boot_id="$(shell_value 'cat /proc/sys/kernel/random/boot_id')"
final_system_server_pid="$(shell_value 'pidof system_server')"
final_account_count="$(live_account_count)"
[[ "$final_boot_id" == "$preflight_boot_id" ]] || fail 'boot identity changed after PIN success'
[[ "$final_system_server_pid" == "$preflight_system_server_pid" ]] ||
  fail 'system_server changed after PIN success'
[[ "$final_account_count" == "$preflight_google_account_count" ]] ||
  fail 'Google account count changed after PIN success'
[[ "$(live_secure_state)" == true ]] || fail 'secure-screen state did not persist after PIN success'
[[ "$("$adb_bin" -s "$serial" shell service check persistent_data_block 2>&1 | tr -d '\r')" == \
  'Service persistent_data_block: found' ]] || fail 'persistent_data_block disappeared after PIN success'

log="$artifact_dir/pin_filtered_logcat.txt"
success_count="$(grep -Fc 'FactoryResetProtectionManager: Successfully wrote new FRP secret' "$log" || true)"
failed_set_count="$(grep -Eic '(Failed to set FRP secret|Cannot set FRP secret|FactoryResetProtectionManager.*(fail|error))' "$log" || true)"
accountless_clear_count="$(grep -Eic '(No LSKF is set, clearing accounts for FRP|Attempting to clear FRP secret because no accounts were given)' "$log" || true)"
pdb_error_fatal_count="$(grep -Ec ' [EF] PersistentDataBlockService:' "$log" || true)"
focused_avc_count="$(grep -Eic 'avc: *denied.*(frp_block_device|persistent_data_block|/dev/block/.*/frp)' "$log" || true)"
[[ "$success_count" -ge 1 && "$failed_set_count" == 0 && "$accountless_clear_count" == 0 &&
   "$pdb_error_fatal_count" == 0 && "$focused_avc_count" == 0 ]] ||
  fail 'post-PIN filtered log contains a failure/clear signal or lacks success'

{
  printf 'schema=tb321fu_m9711_frp_gate_f_post_pin_v1\n'
  printf 'classification=tb321fu_m9711_frp_gate_f_post_pin_machine_pass\n'
  printf 'finish_timestamp=%s\n' "$finish_timestamp"
  printf 'serial=%s\n' "$serial"
  printf 'authorization_sha256=%s\n' "$authorization_sha256"
  printf 'authorization_review_sha256=%s\n' "$review_sha256"
  printf 'implementation_review_sha256=%s\n' "$implementation_review_sha256"
  printf 'authorization_gate_sha256=%s\n' "$authorization_gate_sha256"
  printf 'safe_logcat_sha256=%s\n' "$safe_logcat_sha256"
  printf 'preflight_sha256=%s\n' "$preflight_sha256"
  printf 'pin_observer_sha256=%s\n' "$pin_observer_sha256"
  printf 'preflight_summary_sha256=%s\n' "$(sha256sum "$preflight_summary" | awk '{print $1}')"
  printf 'human_preflight_observation_sha256=%s\n' "$human_preflight_sha256"
  printf 'developer_options_reports_bootloader_already_unlocked=yes\n'
  printf 'oem_unlock_or_bootloader_lock_state_changed=no\n'
  printf 'arm_record_sha256=%s\n' "$(sha256sum "$arm_file" | awk '{print $1}')"
  printf 'boot_id=%s\n' "$final_boot_id"
  printf 'system_server_pid=%s\n' "$final_system_server_pid"
  printf 'google_account_count=%s\n' "$final_account_count"
  printf 'account_identifiers_stored=no\n'
  printf 'has_secure_screen_lock=true\n'
  printf 'frp_secret_write_success_count=%s\n' "$success_count"
  printf 'frp_secret_file_presence_without_contents=yes\n'
  printf 'frp_secret_pdb_presence_without_contents=yes\n'
  printf 'frp_secret_tmp_present=no\n'
  printf 'frp_credential_handle_present=yes\n'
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

chmod 0444 "$artifact_dir"/*.env "$artifact_dir"/*.txt "$artifact_dir"/*.stderr
sha256sum "$artifact_dir"/* > "$artifact_dir/artifact_sha256.txt"
chmod 0444 "$artifact_dir/artifact_sha256.txt"
sed -n '1,120p' "$artifact_dir/summary.env"
