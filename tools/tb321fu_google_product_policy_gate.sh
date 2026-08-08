#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_google_product_policy_gate.sh --output-dir DIR [options]

Options:
  --serial SERIAL       Target ADB serial (default: HA2C5K1V).
  --expected-slot SLOT  Expected active slot: _a or _b (default: _a).
  --stable-seconds N    GMS/boot continuity window (default: 60).
  --sample-seconds N    Continuity sample interval (default: 10).
  --max-uptime-seconds N
                        Maximum uptime when the gate starts (default: 900).
  --output-dir DIR      Host artifact directory (required).
  -h, --help            Show this help.

Read-only Google product-policy regression gate for TB321FU. It does not
request root, clear logs, reboot, flash, sideload, launch apps, grant
permissions, write settings, or mutate device state.

A qualifying post-fix run should use --stable-seconds 1800 after a fresh boot.
The maximum-uptime limit is checked when the gate starts, not after its window.
Human Play Store launch/install/update evidence remains a separate final gate.
EOF
}

serial="HA2C5K1V"
output_dir=""
stable_seconds=60
sample_seconds=10
max_uptime_seconds=900
expected_slot="_a"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial) serial="$2"; shift 2 ;;
    --expected-slot) expected_slot="$2"; shift 2 ;;
    --output-dir) output_dir="$2"; shift 2 ;;
    --stable-seconds) stable_seconds="$2"; shift 2 ;;
    --sample-seconds) sample_seconds="$2"; shift 2 ;;
    --max-uptime-seconds) max_uptime_seconds="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$output_dir" ]]; then
  echo "--output-dir is required" >&2
  exit 2
fi
if [[ ! "$stable_seconds" =~ ^[1-9][0-9]*$ ||
      ! "$sample_seconds" =~ ^[1-9][0-9]*$ ||
      ! "$max_uptime_seconds" =~ ^[1-9][0-9]*$ ]]; then
  echo "--stable-seconds, --sample-seconds, and --max-uptime-seconds must be positive integers" >&2
  exit 2
fi
if [[ "$expected_slot" != "_a" && "$expected_slot" != "_b" ]]; then
  echo "--expected-slot must be _a or _b" >&2
  exit 2
fi

mkdir -p "$output_dir"
adb=(/usr/bin/adb -s "$serial")
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
failures=()

device_value() {
  "${adb[@]}" shell "$1" 2>/dev/null | tr -d '\r'
}

count_file() {
  local pattern="$1"
  local path="$2"
  grep -E -c "$pattern" "$path" 2>/dev/null || true
}

require_line() {
  local pattern="$1"
  local path="$2"
  local failure="$3"
  if ! grep -E -q "$pattern" "$path"; then
    failures+=("$failure")
  fi
}

state="$("${adb[@]}" get-state 2>/dev/null || true)"
if [[ "$state" != "device" ]]; then
  {
    printf 'status=not_ready\n'
    printf 'classification=google_product_policy_gate_not_ready\n'
    printf 'reason=adb_state_not_device\n'
    printf 'adb_state=%s\n' "$state"
    printf 'serial=%s\n' "$serial"
  } > "$output_dir/summary.env"
  cat "$output_dir/summary.env"
  exit 10
fi

boot_completed="$(device_value 'getprop sys.boot_completed' || true)"
bootanim="$(device_value 'getprop init.svc.bootanim' || true)"
slot_suffix="$(device_value 'getprop ro.boot.slot_suffix' || true)"
uid="$(device_value 'id -u' || true)"
boot_id="$(device_value 'cat /proc/sys/kernel/random/boot_id' || true)"
lineage_version="$(device_value 'getprop ro.lineage.version' || true)"
build_type="$(device_value 'getprop ro.build.type' || true)"
adb_secure="$(device_value 'getprop ro.adb.secure' || true)"
verified_boot_state="$(device_value 'getprop ro.boot.verifiedbootstate' || true)"

[[ "$boot_completed" == "1" ]] || failures+=("boot_completed_not_1")
[[ "$bootanim" == "stopped" ]] || failures+=("bootanim_not_stopped")
[[ "$slot_suffix" == "$expected_slot" ]] || \
  failures+=("slot_${slot_suffix:-missing}_expected_${expected_slot}")
[[ "$uid" == "2000" ]] || failures+=("uid_not_2000")

boot_time_fields="$(device_value 'printf "%s|%s\n" "$(date +%s)" "$(cut -d" " -f1 /proc/uptime)"' || true)"
device_epoch="${boot_time_fields%%|*}"
uptime_seconds_raw="${boot_time_fields#*|}"
uptime_seconds="${uptime_seconds_raw%%.*}"
if [[ "$device_epoch" =~ ^[0-9]+$ && "$uptime_seconds" =~ ^[0-9]+$ ]]; then
  boot_epoch=$((device_epoch - uptime_seconds))
  boot_logcat_since="$(date -d "@${boot_epoch}" '+%m-%d %H:%M:%S.000')"
  if (( uptime_seconds > max_uptime_seconds )); then
    failures+=("uptime_${uptime_seconds}s_exceeds_${max_uptime_seconds}s")
  fi
else
  boot_epoch=""
  boot_logcat_since=""
  failures+=("boot_logcat_since_unavailable")
fi

policy_relpaths=(
  "etc/permissions/privapp-permissions-tb321fu-google.xml"
  "etc/sysconfig/tb321fu-gms-app-data-isolation.xml"
  "etc/sysconfig/tb321fu-google-play-exemptions.xml"
)
source_relpaths=(
  "configs/permissions/privapp-permissions-tb321fu-google.xml"
  "configs/sysconfig/tb321fu-gms-app-data-isolation.xml"
  "configs/sysconfig/tb321fu-google-play-exemptions.xml"
)

printf 'device_path|host_source|device_present|host_sha256|device_sha256|hash_match\n' \
  > "$output_dir/policy_hashes.psv"
for i in "${!policy_relpaths[@]}"; do
  device_path="/product/${policy_relpaths[$i]}"
  host_source="$repo_root/device/lenovo/kirby/${source_relpaths[$i]}"
  host_sha256="$(sha256sum "$host_source" | cut -d ' ' -f 1)"
  device_sha256="$(device_value "sha256sum '$device_path' 2>/dev/null | cut -d' ' -f1" || true)"
  if [[ -n "$device_sha256" ]]; then
    device_present="yes"
  else
    device_present="no"
    failures+=("missing_$(basename "$device_path")")
  fi
  if [[ -n "$device_sha256" && "$device_sha256" == "$host_sha256" ]]; then
    hash_match="yes"
  else
    hash_match="no"
    failures+=("hash_mismatch_$(basename "$device_path")")
  fi
  printf '%s|%s|%s|%s|%s|%s\n' \
    "$device_path" "$host_source" "$device_present" "$host_sha256" \
    "${device_sha256:-missing}" "$hash_match" >> "$output_dir/policy_hashes.psv"
done

for package in com.android.vending com.google.android.gms com.google.android.setupwizard; do
  safe_name="${package//./_}"
  "${adb[@]}" shell dumpsys package "$package" \
    > "$output_dir/dumpsys_package_${safe_name}.txt" 2>&1 || \
    failures+=("dumpsys_${safe_name}_failed")
  if ! grep -Eiq '^[[:space:]]*install permissions:' \
      "$output_dir/dumpsys_package_${safe_name}.txt"; then
    failures+=("install_permissions_section_${safe_name}_missing")
  fi
  sed -n '/^[[:space:]]*[Ii]nstall permissions:/,/^[[:space:]]*User [0-9][0-9]*:/p' \
    "$output_dir/dumpsys_package_${safe_name}.txt" \
    > "$output_dir/install_permissions_${safe_name}.txt"
done

play_permissions="$output_dir/install_permissions_com_android_vending.txt"
gms_permissions="$output_dir/install_permissions_com_google_android_gms.txt"
setupwizard_permissions="$output_dir/install_permissions_com_google_android_setupwizard.txt"

require_line 'android\.permission\.MANAGE_USERS: granted=true' \
  "$play_permissions" "play_manage_users_not_granted"
require_line 'android\.permission\.INTERACT_ACROSS_USERS: granted=true' \
  "$play_permissions" "play_interact_across_users_not_granted"
require_line 'android\.permission\.FOREGROUND_SERVICE_SYSTEM_EXEMPTED: granted=true' \
  "$play_permissions" "play_fgs_system_exempted_not_granted"
require_line 'android\.permission\.MANAGE_USERS: granted=true' \
  "$gms_permissions" "gms_manage_users_not_granted"
require_line 'android\.permission\.INTERACT_ACROSS_USERS: granted=true' \
  "$gms_permissions" "gms_interact_across_users_not_granted"
require_line 'android\.permission\.MANAGE_USERS: granted=true' \
  "$setupwizard_permissions" "setupwizard_manage_users_not_granted"
require_line 'android\.permission\.INTERACT_ACROSS_USERS: granted=true' \
  "$setupwizard_permissions" "setupwizard_interact_across_users_not_granted"

baseline_gms_pid="$(device_value 'pidof com.google.android.gms.persistent' || true)"
[[ -n "$baseline_gms_pid" ]] || failures+=("gms_persistent_pid_missing")
printf 'elapsed_s|boot_id|boot_completed|gms_persistent_pid\n' \
  > "$output_dir/continuity.psv"
printf '0|%s|%s|%s\n' "$boot_id" "$boot_completed" \
  "${baseline_gms_pid:-missing}" >> "$output_dir/continuity.psv"

elapsed=0
while (( elapsed < stable_seconds )); do
  sleep "$sample_seconds"
  elapsed=$((elapsed + sample_seconds))
  sample_boot_id="$(device_value 'cat /proc/sys/kernel/random/boot_id' || true)"
  sample_boot_completed="$(device_value 'getprop sys.boot_completed' || true)"
  sample_gms_pid="$(device_value 'pidof com.google.android.gms.persistent' || true)"
  printf '%s|%s|%s|%s\n' "$elapsed" "$sample_boot_id" \
    "$sample_boot_completed" "${sample_gms_pid:-missing}" \
    >> "$output_dir/continuity.psv"
  [[ "$sample_boot_id" == "$boot_id" ]] || failures+=("boot_id_changed_at_${elapsed}s")
  [[ "$sample_boot_completed" == "1" ]] || failures+=("boot_completed_changed_at_${elapsed}s")
  [[ -n "$baseline_gms_pid" && "$sample_gms_pid" == "$baseline_gms_pid" ]] || \
    failures+=("gms_persistent_pid_changed_at_${elapsed}s")
done

if [[ -n "$boot_logcat_since" ]]; then
  timeout 20s "${adb[@]}" logcat -b crash -d -v threadtime -T "$boot_logcat_since" \
    > "$output_dir/crash_buffer_current_boot.txt" 2>&1 || \
    failures+=("crash_buffer_current_boot_read_failed")
  timeout 20s "${adb[@]}" logcat -b events -d -v threadtime -T "$boot_logcat_since" \
    > "$output_dir/events_buffer_current_boot.txt" 2>&1 || \
    failures+=("events_buffer_current_boot_read_failed")
else
  : > "$output_dir/crash_buffer_current_boot.txt"
  : > "$output_dir/events_buffer_current_boot.txt"
fi

rg -i -C 4 \
  'com\.android\.vending|com\.google\.android\.gms|com\.google\.android\.setupwizard|MANAGE_USERS|CREATE_USERS|INTERACT_ACROSS_USERS|FATAL EXCEPTION|SecurityException' \
  "$output_dir/crash_buffer_current_boot.txt" \
  > "$output_dir/crash_buffer_google_focus.txt" || true
rg -i \
  'am_crash|am_anr|am_proc_died|am_provider_lost_process|com\.android\.vending|com\.google\.android\.gms|com\.google\.android\.setupwizard' \
  "$output_dir/events_buffer_current_boot.txt" \
  > "$output_dir/events_buffer_google_focus.txt" || true

play_permission_failure_count="$(count_file 'MANAGE_USERS or CREATE_USERS|Process: com\.android\.vending' "$output_dir/crash_buffer_google_focus.txt")"
gms_cross_user_failure_count="$(count_file 'INTERACT_ACROSS_USERS|Process: com\.google\.android\.gms\.persistent' "$output_dir/crash_buffer_google_focus.txt")"
play_crash_count="$(count_file 'am_crash: .*com\.android\.vending' "$output_dir/events_buffer_google_focus.txt")"
play_anr_count="$(count_file 'am_anr[[:space:]]*: .*com\.android\.vending' "$output_dir/events_buffer_google_focus.txt")"
gms_crash_count="$(count_file 'am_crash: .*com\.google\.android\.gms' "$output_dir/events_buffer_google_focus.txt")"
gms_anr_count="$(count_file 'am_anr[[:space:]]*: .*com\.google\.android\.gms' "$output_dir/events_buffer_google_focus.txt")"
setupwizard_crash_count="$(count_file 'am_crash: .*com\.google\.android\.setupwizard' "$output_dir/events_buffer_google_focus.txt")"
setupwizard_anr_count="$(count_file 'am_anr[[:space:]]*: .*com\.google\.android\.setupwizard' "$output_dir/events_buffer_google_focus.txt")"

[[ "$play_permission_failure_count" == "0" ]] || failures+=("play_permission_failure_count_${play_permission_failure_count}")
[[ "$gms_cross_user_failure_count" == "0" ]] || failures+=("gms_cross_user_failure_count_${gms_cross_user_failure_count}")
[[ "$play_crash_count" == "0" ]] || failures+=("play_crash_count_${play_crash_count}")
[[ "$play_anr_count" == "0" ]] || failures+=("play_anr_count_${play_anr_count}")
[[ "$gms_crash_count" == "0" ]] || failures+=("gms_crash_count_${gms_crash_count}")
[[ "$gms_anr_count" == "0" ]] || failures+=("gms_anr_count_${gms_anr_count}")
[[ "$setupwizard_crash_count" == "0" ]] || failures+=("setupwizard_crash_count_${setupwizard_crash_count}")
[[ "$setupwizard_anr_count" == "0" ]] || failures+=("setupwizard_anr_count_${setupwizard_anr_count}")

if (( ${#failures[@]} > 0 )); then
  status="fail"
  classification="google_product_policy_gate_fail"
else
  status="pass"
  classification="google_product_policy_gate_pass"
fi

{
  printf 'status=%s\n' "$status"
  printf 'classification=%s\n' "$classification"
  printf 'failure_count=%s\n' "${#failures[@]}"
  printf 'failures=%s\n' "$(IFS=,; echo "${failures[*]:-none}")"
  printf 'serial=%s\n' "$serial"
  printf 'slot=%s\n' "$slot_suffix"
  printf 'expected_slot=%s\n' "$expected_slot"
  printf 'uid=%s\n' "$uid"
  printf 'boot_completed=%s\n' "$boot_completed"
  printf 'bootanim=%s\n' "$bootanim"
  printf 'boot_id=%s\n' "$boot_id"
  printf 'boot_epoch=%s\n' "$boot_epoch"
  printf 'boot_logcat_since=%s\n' "$boot_logcat_since"
  printf 'lineage_version=%s\n' "$lineage_version"
  printf 'build_type=%s\n' "$build_type"
  printf 'adb_secure=%s\n' "$adb_secure"
  printf 'verified_boot_state=%s\n' "$verified_boot_state"
  printf 'start_uptime_seconds=%s\n' "${uptime_seconds:-missing}"
  printf 'max_uptime_seconds=%s\n' "$max_uptime_seconds"
  printf 'stable_seconds=%s\n' "$stable_seconds"
  printf 'gms_persistent_pid=%s\n' "${baseline_gms_pid:-missing}"
  printf 'play_permission_failure_count=%s\n' "$play_permission_failure_count"
  printf 'gms_cross_user_failure_count=%s\n' "$gms_cross_user_failure_count"
  printf 'play_crash_count=%s\n' "$play_crash_count"
  printf 'play_anr_count=%s\n' "$play_anr_count"
  printf 'gms_crash_count=%s\n' "$gms_crash_count"
  printf 'gms_anr_count=%s\n' "$gms_anr_count"
  printf 'setupwizard_crash_count=%s\n' "$setupwizard_crash_count"
  printf 'setupwizard_anr_count=%s\n' "$setupwizard_anr_count"
  printf 'device_mutation=none\n'
} > "$output_dir/summary.env"

cat "$output_dir/summary.env"
if [[ "$status" != "pass" ]]; then
  exit 11
fi
