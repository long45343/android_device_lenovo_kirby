#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_practical_apps_runtime_workflow.sh --artifact-dir DIR [options]

Options:
  --serial SERIAL        Target adb serial. Default: HA2C5K1V.
  --settle-seconds N     App foreground/background settle time. Default: 3.
  --network-wait N       Wi-Fi validation timeout. Default: 60.
  -h, --help             Show this help.

Runs two bounded non-root practical-app workflows:

1. Resolve, launch, background with HOME, and resume the five representative
   apps. Verify foreground package, main-process continuity, and machine
   identity continuity.
2. Open a non-sensitive example.com URL in Firefox, temporarily disable and
   restore Wi-Fi, then open a cache-busting example.com URL. Verify Wi-Fi loss,
   validated-network recovery, Firefox focus/process continuity, and positive
   Firefox UID receive-byte deltas before and after the transition.

The script does not clear app data or logcat, enter credentials, capture screen
content, toggle adb root, reboot, build, flash, or touch slot-B Recovery. Wi-Fi
must be enabled and validated at entry. A trap restores Wi-Fi if the workflow
exits while it is disabled.
USAGE
}

serial="HA2C5K1V"
artifact_dir=""
settle_seconds=3
network_wait=60

while (($#)); do
  case "$1" in
    --serial)
      serial="${2:?missing --serial value}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing --artifact-dir value}"
      shift 2
      ;;
    --settle-seconds)
      settle_seconds="${2:?missing --settle-seconds value}"
      shift 2
      ;;
    --network-wait)
      network_wait="${2:?missing --network-wait value}"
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

if [[ -z "$artifact_dir" ]]; then
  echo "--artifact-dir is required" >&2
  exit 2
fi
if ! [[ "$settle_seconds" =~ ^[1-9][0-9]*$ ]]; then
  echo "--settle-seconds must be a positive integer" >&2
  exit 2
fi
if ! [[ "$network_wait" =~ ^[1-9][0-9]*$ ]]; then
  echo "--network-wait must be a positive integer" >&2
  exit 2
fi

mkdir -p "$artifact_dir/app_runs"
artifact_dir="$(realpath "$artifact_dir")"
script_path="$(realpath "${BASH_SOURCE[0]}")"

{
  printf 'source_contract_schema=tb321fu_practical_apps_runtime_workflow_v1\n'
  printf 'collector_path=%s\n' "$script_path"
  printf 'collector_sha256_at_execution=%s\n' "$(sha256sum "$script_path" | awk '{print $1}')"
} > "$artifact_dir/collector_source_contract.env"

adb_target() {
  adb -s "$serial" "$@"
}

adb_shell() {
  adb -s "$serial" shell "$@"
}

value_from_file() {
  local file="$1" key="$2"
  sed -n "s/^${key}=//p" "$file" | tail -n 1
}

process_id() {
  adb_shell pidof "$1" 2>/dev/null | tr ' ' ',' | tr -d '\r' || true
}

current_focus_component() {
  adb_shell dumpsys activity activities 2>/dev/null \
    | sed -n 's/.*topResumedActivity=.* u[0-9][0-9]* \([^ ]*\) .*/\1/p' \
    | head -n 1
}

resolve_launcher() {
  local package="$1"
  adb_shell cmd package resolve-activity --brief \
    -a android.intent.action.MAIN \
    -c android.intent.category.LAUNCHER \
    "$package" 2>/dev/null \
    | tail -n 1 \
    | tr -d '\r'
}

wifi_status_line() {
  local output
  output="$(adb_shell cmd wifi status 2>/dev/null || true)"
  printf '%s\n' "$output" | sed -n '1p'
}

wifi_is_validated() {
  local output
  output="$(adb_shell dumpsys connectivity 2>/dev/null || true)"
  grep -Eq 'NetworkAgentInfo.*Transports: WIFI.*INTERNET.*NOT_VPN.*VALIDATED' <<<"$output"
}

wait_for_wifi_state() {
  local expected="$1" timeout="$2" elapsed=0
  while ((elapsed < timeout)); do
    case "$expected" in
      disabled)
        if [[ "$(wifi_status_line)" == "Wifi is disabled" ]]; then
          return 0
        fi
        ;;
      validated)
        if [[ "$(wifi_status_line)" == "Wifi is enabled" ]] && wifi_is_validated; then
          return 0
        fi
        ;;
    esac
    sleep 1
    elapsed=$((elapsed + 1))
  done
  return 1
}

firefox_uid_counters() {
  local uid="$1"
  adb_shell dumpsys netstats detail 2>/dev/null \
    | awk -v uid="$uid" '
        $1 == "mAppUidStatsMap:" { in_map=1; next }
        in_map && $1 == uid { print $2, $3, $4, $5; exit }
      '
}

snapshot_identity() {
  local output="$1"
  {
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'adb_state=%s\n' "$(adb_target get-state 2>/dev/null || true)"
    printf 'boot_completed=%s\n' "$(adb_shell getprop sys.boot_completed | tr -d '\r')"
    printf 'slot=%s\n' "$(adb_shell getprop ro.boot.slot_suffix | tr -d '\r')"
    printf 'kernel_release=%s\n' "$(adb_shell uname -r | tr -d '\r')"
    printf 'shell_uid=%s\n' "$(adb_shell id -u | tr -d '\r')"
    printf 'boot_id=%s\n' "$(adb_shell cat /proc/sys/kernel/random/boot_id | tr -d '\r')"
    printf 'surfaceflinger_pid=%s\n' "$(process_id surfaceflinger)"
    printf 'composer_pid=%s\n' "$(process_id vendor.qti.hardware.display.composer-service)"
    printf 'system_server_pid=%s\n' "$(process_id system_server)"
    printf 'wifi_status=%s\n' "$(wifi_status_line | tr ' ' '_')"
    printf 'wifi_validated=%s\n' "$(wifi_is_validated && printf yes || printf no)"
    printf 'poweron_guard_commit_admission=%s\n' \
      "$(adb_shell getprop debug.display.tb321fu_poweron_guard_commit_admission | tr -d '\r')"
    printf 'poweron_guard_max_suppressed_frames=%s\n' \
      "$(adb_shell getprop debug.display.tb321fu_poweron_guard_max_suppressed_frames | tr -d '\r')"
  } > "$output"
}

failures=()
add_failure() {
  failures+=("$1")
}

wifi_restore_needed=0
cleanup() {
  if ((wifi_restore_needed)); then
    adb_shell cmd wifi set-wifi-enabled enabled >/dev/null 2>&1 || true
    wait_for_wifi_state validated "$network_wait" || true
  fi
}
trap cleanup EXIT

snapshot_identity "$artifact_dir/identity_start.env"

for check in \
  'adb_state=device' \
  'boot_completed=1' \
  'slot=_a' \
  'kernel_release=6.1.112' \
  'shell_uid=2000' \
  'wifi_status=Wifi_is_enabled' \
  'wifi_validated=yes' \
  'poweron_guard_commit_admission=1' \
  'poweron_guard_max_suppressed_frames=18'; do
  if ! grep -Fqx "$check" "$artifact_dir/identity_start.env"; then
    echo "preflight failed: $check" >&2
    exit 10
  fi
done

logcat_start="$(adb_shell "date '+%m-%d %H:%M:%S.000'" | tr -d '\r')"
printf 'package\tcomponent\tlaunch_focus\tbackground_focus\tresume_focus\tlaunch_pid\tbackground_pid\tresume_pid\tpid_continuity\tresume_retries\tresult\n' \
  > "$artifact_dir/background_resume_results.tsv"

packages=(
  com.onepassword.android
  com.amazon.avod.thirdpartyclient
  org.mozilla.firefox
  com.adguard.android
  com.amazon.kindle
)

for package in "${packages[@]}"; do
  component="$(resolve_launcher "$package")"
  run_dir="$artifact_dir/app_runs/${package}"
  mkdir -p "$run_dir"
  printf '%s\n' "$component" > "$run_dir/resolved_launcher.txt"
  if [[ "$component" != "$package/"* ]]; then
    add_failure "${package}_launcher_resolution"
    continue
  fi

  adb_shell am start -W -n "$component" > "$run_dir/launch.txt" 2>&1 || \
    add_failure "${package}_launch_command"
  sleep "$settle_seconds"
  launch_focus="$(current_focus_component)"
  launch_pid="$(process_id "$package")"

  adb_shell input keyevent KEYCODE_HOME >/dev/null
  sleep "$settle_seconds"
  background_focus="$(current_focus_component)"
  background_pid="$(process_id "$package")"

  adb_shell am start -W -n "$component" > "$run_dir/resume.txt" 2>&1 || \
    add_failure "${package}_resume_command"
  sleep "$settle_seconds"
  resume_focus="$(current_focus_component)"
  resume_pid="$(process_id "$package")"
  resume_retries=0
  if [[ "$resume_focus" != "$package/"* ]]; then
    resume_retries=1
    adb_shell am start -W -n "$component" > "$run_dir/resume_retry1.txt" 2>&1 || \
      add_failure "${package}_resume_retry_command"
    sleep "$settle_seconds"
    resume_focus="$(current_focus_component)"
    resume_pid="$(process_id "$package")"
  fi

  result=pass
  pid_continuity=yes
  if [[ "$launch_focus" != "$package/"* ]]; then
    add_failure "${package}_launch_focus"
    result=fail
  fi
  if [[ "$background_focus" == "$package/"* ]]; then
    add_failure "${package}_home_background"
    result=fail
  fi
  if [[ "$resume_focus" != "$package/"* ]]; then
    add_failure "${package}_resume_focus"
    result=fail
  fi
  if [[ -z "$launch_pid" || "$launch_pid" != "$background_pid" || "$launch_pid" != "$resume_pid" ]]; then
    add_failure "${package}_pid_continuity"
    pid_continuity=no
    result=fail
  fi

  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$package" "$component" "$launch_focus" "$background_focus" "$resume_focus" \
    "$launch_pid" "$background_pid" "$resume_pid" "$pid_continuity" "$resume_retries" "$result" \
    >> "$artifact_dir/background_resume_results.tsv"

  adb_shell input keyevent KEYCODE_HOME >/dev/null
  sleep 1
done

firefox_package=org.mozilla.firefox
firefox_uid="$(adb_shell cmd package list packages -U "$firefox_package" \
  | sed -n 's/^package:org\.mozilla\.firefox uid:\([0-9][0-9]*\)$/\1/p' \
  | tr -d '\r')"
if ! [[ "$firefox_uid" =~ ^[0-9]+$ ]]; then
  add_failure firefox_uid_resolution
fi

network_stamp="$(date +%s)"
url_before="https://example.com/?tb321fu_m9012_before=${network_stamp}"
url_offline="https://example.com/?tb321fu_m9012_offline=${network_stamp}"
url_after="https://example.com/?tb321fu_m9012_after=${network_stamp}"
counters_before="$(firefox_uid_counters "$firefox_uid")"
firefox_pid_before="$(process_id "$firefox_package")"

adb_shell am start -W -a android.intent.action.VIEW -d "$url_before" -p "$firefox_package" \
  > "$artifact_dir/firefox_network_before_launch.txt" 2>&1 || \
  add_failure firefox_network_before_launch
sleep 8
counters_loaded="$(firefox_uid_counters "$firefox_uid")"
focus_loaded="$(current_focus_component)"
firefox_pid_loaded="$(process_id "$firefox_package")"

wifi_restore_needed=1
adb_shell cmd wifi set-wifi-enabled disabled >/dev/null
if wait_for_wifi_state disabled 20; then
  wifi_disabled_seen=yes
else
  wifi_disabled_seen=no
  add_failure wifi_disable_timeout
fi

adb_shell am start -W -a android.intent.action.VIEW -d "$url_offline" -p "$firefox_package" \
  > "$artifact_dir/firefox_network_offline_launch.txt" 2>&1 || \
  add_failure firefox_network_offline_launch
sleep "$settle_seconds"
focus_offline="$(current_focus_component)"
firefox_pid_offline="$(process_id "$firefox_package")"

adb_shell cmd wifi set-wifi-enabled enabled >/dev/null
if wait_for_wifi_state validated "$network_wait"; then
  wifi_revalidated_seen=yes
  wifi_restore_needed=0
else
  wifi_revalidated_seen=no
  add_failure wifi_revalidation_timeout
fi

counters_revalidated="$(firefox_uid_counters "$firefox_uid")"
adb_shell am start -W -a android.intent.action.VIEW -d "$url_after" -p "$firefox_package" \
  > "$artifact_dir/firefox_network_after_launch.txt" 2>&1 || \
  add_failure firefox_network_after_launch
sleep 8
counters_after="$(firefox_uid_counters "$firefox_uid")"
focus_after="$(current_focus_component)"
firefox_pid_after="$(process_id "$firefox_package")"

read -r rx_before rp_before tx_before tp_before <<<"$counters_before"
read -r rx_loaded rp_loaded tx_loaded tp_loaded <<<"$counters_loaded"
read -r rx_revalidated rp_revalidated tx_revalidated tp_revalidated <<<"$counters_revalidated"
read -r rx_after rp_after tx_after tp_after <<<"$counters_after"

rx_delta_before=$((rx_loaded - rx_before))
rx_delta_after=$((rx_after - rx_revalidated))
network_result=pass
if [[ "$focus_loaded" != "$firefox_package/"* || "$focus_offline" != "$firefox_package/"* ||
      "$focus_after" != "$firefox_package/"* ]]; then
  add_failure firefox_network_focus
  network_result=fail
fi
if [[ -z "$firefox_pid_loaded" || "$firefox_pid_loaded" != "$firefox_pid_offline" ||
      "$firefox_pid_loaded" != "$firefox_pid_after" ]]; then
  add_failure firefox_network_pid_continuity
  network_result=fail
fi
if ((rx_delta_before <= 0)); then
  add_failure firefox_initial_network_rx_delta
  network_result=fail
fi
if ((rx_delta_after <= 0)); then
  add_failure firefox_recovered_network_rx_delta
  network_result=fail
fi
if [[ "$wifi_disabled_seen" != yes || "$wifi_revalidated_seen" != yes ]]; then
  network_result=fail
fi

{
  printf 'firefox_uid=%s\n' "$firefox_uid"
  printf 'firefox_pid_before=%s\n' "$firefox_pid_before"
  printf 'firefox_pid_loaded=%s\n' "$firefox_pid_loaded"
  printf 'firefox_pid_offline=%s\n' "$firefox_pid_offline"
  printf 'firefox_pid_after=%s\n' "$firefox_pid_after"
  printf 'focus_loaded=%s\n' "$focus_loaded"
  printf 'focus_offline=%s\n' "$focus_offline"
  printf 'focus_after=%s\n' "$focus_after"
  printf 'wifi_disabled_seen=%s\n' "$wifi_disabled_seen"
  printf 'wifi_revalidated_seen=%s\n' "$wifi_revalidated_seen"
  printf 'rx_bytes_before=%s\n' "$rx_before"
  printf 'rx_bytes_loaded=%s\n' "$rx_loaded"
  printf 'rx_delta_initial_load=%s\n' "$rx_delta_before"
  printf 'rx_bytes_revalidated=%s\n' "$rx_revalidated"
  printf 'rx_bytes_after=%s\n' "$rx_after"
  printf 'rx_delta_after_recovery=%s\n' "$rx_delta_after"
  printf 'network_result=%s\n' "$network_result"
} > "$artifact_dir/network_transition.env"

adb_shell input keyevent KEYCODE_HOME >/dev/null
sleep 1
snapshot_identity "$artifact_dir/identity_end.env"

adb_shell logcat -b all -d -v threadtime -T "$logcat_start" 2>/dev/null \
  | grep -E 'FATAL EXCEPTION|ANR in|am_crash|am_anr|Fatal signal|Process .* died|has died' \
  | grep -E 'com\.onepassword\.android|com\.amazon\.avod\.thirdpartyclient|org\.mozilla\.firefox|com\.adguard\.android|com\.amazon\.kindle|surfaceflinger|composer|system_server' \
  > "$artifact_dir/focused_fatal_anr_restart.txt" || true

focused_failure_count="$(awk 'NF {count++} END {print count+0}' \
  "$artifact_dir/focused_fatal_anr_restart.txt")"
if ((focused_failure_count != 0)); then
  add_failure focused_fatal_anr_restart_nonzero
fi

for key in boot_id surfaceflinger_pid composer_pid system_server_pid; do
  start_value="$(value_from_file "$artifact_dir/identity_start.env" "$key")"
  end_value="$(value_from_file "$artifact_dir/identity_end.env" "$key")"
  if [[ -z "$start_value" || "$start_value" != "$end_value" ]]; then
    add_failure "${key}_continuity"
  fi
done

machine_identity_continuity=pass
for key in boot_id surfaceflinger_pid composer_pid system_server_pid; do
  if [[ "$(value_from_file "$artifact_dir/identity_start.env" "$key")" != \
        "$(value_from_file "$artifact_dir/identity_end.env" "$key")" ]]; then
    machine_identity_continuity=fail
  fi
done

if ! grep -Fqx 'wifi_status=Wifi_is_enabled' "$artifact_dir/identity_end.env" ||
   ! grep -Fqx 'wifi_validated=yes' "$artifact_dir/identity_end.env"; then
  add_failure final_wifi_not_restored
fi

classification=practical_apps_runtime_workflow_pass
exit_code=0
if ((${#failures[@]})); then
  classification=practical_apps_runtime_workflow_fail
  exit_code=10
fi
failure_reasons=none
if ((${#failures[@]})); then
  failure_reasons="$(IFS=,; printf '%s' "${failures[*]}")"
fi

{
  printf 'classification=%s\n' "$classification"
  printf 'exit_code=%s\n' "$exit_code"
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'serial=%s\n' "$serial"
  printf 'representative_package_count=%s\n' "${#packages[@]}"
  printf 'background_resume_pass_count=%s\n' \
    "$(awk -F '\t' 'NR > 1 && $11 == "pass" {count++} END {print count+0}' "$artifact_dir/background_resume_results.tsv")"
  printf 'network_transition_result=%s\n' "$network_result"
  printf 'wifi_restored_and_validated=%s\n' \
    "$(grep -Fqx 'wifi_validated=yes' "$artifact_dir/identity_end.env" && printf yes || printf no)"
  printf 'focused_fatal_anr_restart_count=%s\n' "$focused_failure_count"
  printf 'machine_identity_continuity=%s\n' "$machine_identity_continuity"
  printf 'failure_reasons=%s\n' "$failure_reasons"
  printf 'device_mutations=temporary_foreground_activity_and_wifi_disable_enable_only\n'
  printf 'build=none\n'
  printf 'flash=none\n'
  printf 'reboot=none\n'
  printf 'root_toggle=none\n'
  printf 'app_data_clear=none\n'
  printf 'logcat_clear=none\n'
  printf 'screen_content_capture=none\n'
  printf 'slot_b_recovery=untouched\n'
} > "$artifact_dir/summary.env"

(
  cd "$artifact_dir"
  find . -type f ! -name evidence_sha256.txt -print0 \
    | sort -z \
    | xargs -0 sha256sum
) > "$artifact_dir/evidence_sha256.txt"

cat "$artifact_dir/summary.env"
exit "$exit_code"
