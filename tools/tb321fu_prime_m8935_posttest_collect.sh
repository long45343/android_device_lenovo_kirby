#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m8935_posttest_collect.sh [options]

Options:
  --serial SERIAL       target serial. default: HA2C5K1V
  --artifact-dir DIR    output directory. default under /mnt/ssd2/tb321fu_image_backups
  --recent-minutes N    collect logcat from the last N minutes. default: 20
  -h, --help            show this help

Read-only collector for the M8.935 Prime Video runtime diagnostic after the
human playback / 3-button Back observation. This does not launch apps, stop
apps, reboot, flash, change properties, clear logcat, or write device data.
USAGE
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/m8935_prime_posttest_collect_$(date +%Y%m%d_%H%M%S)"
recent_minutes="20"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --recent-minutes)
      recent_minutes="${2:?missing value for --recent-minutes}"
      if ! [[ "${recent_minutes}" =~ ^[0-9]+$ ]] || [[ "${recent_minutes}" -lt 1 ]]; then
        echo "--recent-minutes must be a positive integer" >&2
        exit 2
      fi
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

mkdir -p "${artifact_dir}"

adb_cmd() {
  adb -s "${serial}" "$@"
}

adb_shell() {
  adb_cmd shell "$@" 2>/dev/null | tr -d '\r' || true
}

summary="${artifact_dir}/summary.env"
raw="${artifact_dir}/raw_state.txt"
logcat_file="${artifact_dir}/logcat_main_system_crash_events.txt"
log_focus="${artifact_dir}/logcat_display_prime_focus.txt"
sf_file="${artifact_dir}/dumpsys_surfaceflinger.txt"
window_file="${artifact_dir}/dumpsys_window.txt"
activity_file="${artifact_dir}/dumpsys_activity_activities.txt"
logcat_since="$(date -d "-${recent_minutes} minutes" '+%m-%d %H:%M:%S.000' 2>/dev/null || true)"
logcat_scope="last_${recent_minutes}_minutes"

adb_state="$(adb_cmd get-state 2>&1 || true)"

runtime_fail_detail_append() {
  local name="$1"
  local expected="$2"
  local actual="$3"
  local detail="${name}:expected_${expected}_actual_${actual:-empty}"
  runtime_preflight_fail_count=$((runtime_preflight_fail_count + 1))
  if [[ "${runtime_preflight_details}" == "none" ]]; then
    runtime_preflight_details="${detail}"
  else
    runtime_preflight_details="${runtime_preflight_details},${detail}"
  fi
}

require_runtime_value() {
  local name="$1"
  local expected="$2"
  local actual="$3"
  if [[ "${actual}" != "${expected}" ]]; then
    runtime_fail_detail_append "${name}" "${expected}" "${actual}"
  fi
}

run_runtime_preflight() {
  runtime_preflight_status="pass"
  runtime_preflight_fail_count="0"
  runtime_preflight_details="none"

  require_runtime_value "adb_shell_uid" "2000" "${uid}"
  require_runtime_value "sys_boot_completed" "1" "${boot_completed}"
  require_runtime_value "slot" "_a" "${slot}"
  require_runtime_value "buffer_trace" "1" "${buffer_trace}"
  require_runtime_value "prepare_trace" "1" "${prepare_trace}"
  require_runtime_value "windowed_guard" "0" "${windowed_guard}"
  require_runtime_value "overlay_guard" "0" "${overlay_guard}"
  require_runtime_value "overlay_hold_frames" "0" "${overlay_hold_frames}"
  require_runtime_value "exit_client_frames" "0" "${exit_client_frames}"
  require_runtime_value "force_client_target_split" "1" "${force_client_target_split}"

  if [[ "${runtime_preflight_fail_count}" != "0" ]]; then
    runtime_preflight_status="fail"
  fi
}

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'serial=%s\n' "${serial}"
  printf 'adb_state=%s\n' "${adb_state}"
  if [[ "${adb_state}" == "device" ]]; then
    adb_cmd shell 'id; getprop sys.boot_completed; getprop ro.boot.slot_suffix; getprop service.adb.root; getprop debug.display.tb321fu_buffer_trace; getprop debug.display.tb321fu_prepare_trace; getprop debug.display.tb321fu_secure_video_fullscreen_only; getprop debug.display.tb321fu_secure_video_windowed_guard; getprop debug.display.tb321fu_secure_video_overlay_guard; getprop debug.display.tb321fu_secure_video_overlay_hold_frames; getprop debug.display.tb321fu_secure_video_exit_client_frames; getprop debug.display.tb321fu_force_client_target_split; pidof com.amazon.avod.thirdpartyclient; pidof surfaceflinger; pidof vendor.qti.hardware.display.composer-service; pidof android.hardware.graphics.composer3-service.sm8550' 2>&1 || true
  fi
} > "${raw}"

if [[ "${adb_state}" == "device" ]]; then
  adb_cmd shell dumpsys SurfaceFlinger > "${sf_file}" 2>&1 || true
  adb_cmd shell dumpsys window > "${window_file}" 2>&1 || true
  adb_cmd shell dumpsys activity activities > "${activity_file}" 2>&1 || true
  if [[ -n "${logcat_since}" ]]; then
    if ! adb_cmd logcat -d -T "${logcat_since}" -b main -b system -b crash -b events > "${logcat_file}" 2>&1; then
      logcat_scope="full_logcat_fallback_after_since_failure"
      adb_cmd logcat -d -b main -b system -b crash -b events > "${logcat_file}" 2>&1 || true
    fi
  else
    logcat_scope="full_logcat_fallback_no_host_since"
    adb_cmd logcat -d -b main -b system -b crash -b events > "${logcat_file}" 2>&1 || true
  fi
  grep -Ei 'TB321FU_LAYER_TRACE|TB321FU_SECURE_VIDEO|TB321FU_BUFTRACE|TB321FU_SPLIT|drmPrimeFDToHandle|CreateFbId failed|FB secure mode|Prime Video|AmazonVideo|amazon|avod|protected|secure|SurfaceFlinger|composer|DRMPlane|DisplayBase|ResourceDefault|Invalid present fence|crash|fatal|reboot' "${logcat_file}" > "${log_focus}" 2>/dev/null || true
fi

getprop_value() {
  local name="$1"
  if [[ "${adb_state}" != "device" ]]; then
    printf 'missing'
    return
  fi
  adb_shell getprop "${name}" | tail -n 1
}

shell_value() {
  if [[ "${adb_state}" != "device" ]]; then
    printf 'missing'
    return
  fi
  adb_shell "$@" | tail -n 1
}

uid="missing"
boot_completed="missing"
slot="missing"
adb_root="missing"
buffer_trace="missing"
prepare_trace="missing"
fullscreen_only="missing"
windowed_guard="missing"
overlay_guard="missing"
overlay_hold_frames="missing"
exit_client_frames="missing"
force_client_target_split="missing"
prime_pid=""
surfaceflinger_pid=""
composer_pid=""
foreground="unknown"
secure_video_log_count="0"
layer_trace_log_count="0"
layer_trace_secure_count="0"
layer_trace_protected_count="0"
layer_trace_video_count="0"
protected_client_usage_count="0"
protected_layer_signal_count="0"
fb_secure_mode_log_count="0"
drm_prime_fd_to_handle_count="0"
create_fbid_failed_count="0"
static_reboot_signal_count="0"
foreground_status="unknown"
evidence_use="diagnostic_only"
runtime_preflight_status="not_run"
runtime_preflight_fail_count="0"
runtime_preflight_details="not_run"

if [[ "${adb_state}" == "device" ]]; then
  uid="$(shell_value id -u)"
  boot_completed="$(getprop_value sys.boot_completed)"
  slot="$(getprop_value ro.boot.slot_suffix)"
  adb_root="$(getprop_value service.adb.root)"
  buffer_trace="$(getprop_value debug.display.tb321fu_buffer_trace)"
  prepare_trace="$(getprop_value debug.display.tb321fu_prepare_trace)"
  fullscreen_only="$(getprop_value debug.display.tb321fu_secure_video_fullscreen_only)"
  windowed_guard="$(getprop_value debug.display.tb321fu_secure_video_windowed_guard)"
  overlay_guard="$(getprop_value debug.display.tb321fu_secure_video_overlay_guard)"
  overlay_hold_frames="$(getprop_value debug.display.tb321fu_secure_video_overlay_hold_frames)"
  exit_client_frames="$(getprop_value debug.display.tb321fu_secure_video_exit_client_frames)"
  force_client_target_split="$(getprop_value debug.display.tb321fu_force_client_target_split)"
  prime_pid="$(adb_shell pidof com.amazon.avod.thirdpartyclient | tail -n 1)"
  surfaceflinger_pid="$(adb_shell pidof surfaceflinger | tail -n 1)"
  composer_pid="$(adb_shell 'pidof vendor.qti.hardware.display.composer-service || pidof android.hardware.graphics.composer3-service.sm8550' | tail -n 1)"
  focus_lines="$(
    {
      grep -E 'mCurrentFocus|mFocusedApp' "${window_file}" 2>/dev/null || true
      grep -E 'topResumedActivity|ResumedActivity' "${activity_file}" 2>/dev/null || true
    } | head -n 20
  )"
  if printf '%s\n' "${focus_lines}" | grep -q 'com.amazon.avod.thirdpartyclient'; then
    foreground="prime_video_or_recent_window"
  elif grep -q 'mCurrentFocus' "${window_file}" 2>/dev/null; then
    foreground="other_window"
  fi
  secure_video_log_count="$(grep -c 'TB321FU_SECURE_VIDEO' "${logcat_file}" 2>/dev/null || true)"
  layer_trace_log_count="$(grep -c 'TB321FU_LAYER_TRACE' "${logcat_file}" 2>/dev/null || true)"
  layer_trace_secure_count="$(grep 'TB321FU_LAYER_TRACE' "${logcat_file}" 2>/dev/null | grep -c 'secure=1' || true)"
  layer_trace_protected_count="$(grep 'TB321FU_LAYER_TRACE' "${logcat_file}" 2>/dev/null | grep -c 'protected=1' || true)"
  layer_trace_video_count="$(grep 'TB321FU_LAYER_TRACE' "${logcat_file}" 2>/dev/null | grep -c 'video=1' || true)"
  protected_client_usage_count="$(grep -Eci 'TB321FU_(BUFTRACE|LAYER_TRACE).*usage=0x[0-9a-fA-F]*5b33' "${logcat_file}" 2>/dev/null || true)"
  protected_layer_signal_count="$((secure_video_log_count + layer_trace_secure_count + layer_trace_protected_count + layer_trace_video_count + protected_client_usage_count))"
  fb_secure_mode_log_count="$(grep -c 'FB secure mode' "${logcat_file}" 2>/dev/null || true)"
  drm_prime_fd_to_handle_count="$(grep -ci 'drmPrimeFDToHandle' "${logcat_file}" 2>/dev/null || true)"
  create_fbid_failed_count="$(grep -ci 'CreateFbId failed' "${logcat_file}" 2>/dev/null || true)"
  static_reboot_signal_count="$(grep -Eci 'reboot|fatal|crash|watchdog|subsys' "${logcat_file}" 2>/dev/null || true)"
  run_runtime_preflight
fi

classification="prime_m8935_posttest_collect_pending_human_interpretation"
if [[ "${adb_state}" != "device" ]]; then
  classification="prime_m8935_posttest_collect_no_adb"
elif [[ "${uid}" != "2000" ]]; then
  classification="prime_m8935_posttest_collect_adb_not_nonroot_invalid"
elif [[ "${runtime_preflight_status}" != "pass" ]]; then
  classification="prime_m8935_posttest_collect_runtime_preflight_mismatch_diagnostic"
elif [[ -z "${prime_pid}" ]]; then
  classification="prime_m8935_posttest_collect_prime_not_running"
elif [[ "${foreground}" != "prime_video_or_recent_window" ]]; then
  foreground_status="not_prime_foreground"
  if (( layer_trace_log_count > 0 || fb_secure_mode_log_count > 0 )); then
    classification="prime_m8935_posttest_collect_nonforeground_display_trace_diagnostic"
  else
    classification="prime_m8935_posttest_collect_nonforeground_no_display_trace"
  fi
elif (( protected_layer_signal_count > 0 )); then
  foreground_status="prime_foreground"
  evidence_use="human_playback_diagnostic_candidate"
  classification="prime_m8935_posttest_collect_prime_foreground_protected_layer_signal_present"
elif (( layer_trace_log_count > 0 || fb_secure_mode_log_count > 0 )); then
  foreground_status="prime_foreground"
  classification="prime_m8935_posttest_collect_prime_foreground_no_protected_layer_signal"
else
  foreground_status="prime_foreground"
  classification="prime_m8935_posttest_collect_prime_foreground_no_display_trace"
fi

cat > "${summary}" <<SUMMARY
timestamp=$(date -Is)
classification=${classification}
serial=${serial}
adb_state=${adb_state}
adb_shell_uid=${uid}
sys_boot_completed=${boot_completed}
slot=${slot}
adb_root=${adb_root}
buffer_trace=${buffer_trace}
prepare_trace=${prepare_trace}
fullscreen_only=${fullscreen_only}
windowed_guard=${windowed_guard}
overlay_guard=${overlay_guard}
overlay_hold_frames=${overlay_hold_frames}
exit_client_frames=${exit_client_frames}
force_client_target_split=${force_client_target_split}
runtime_preflight_status=${runtime_preflight_status}
runtime_preflight_required=adb_shell_uid=2000,sys_boot_completed=1,slot=_a,buffer_trace=1,prepare_trace=1,windowed_guard=0,overlay_guard=0,overlay_hold_frames=0,exit_client_frames=0,force_client_target_split=1
runtime_preflight_fail_count=${runtime_preflight_fail_count}
runtime_preflight_details=${runtime_preflight_details}
prime_pid=${prime_pid}
surfaceflinger_pid=${surfaceflinger_pid}
composer_pid=${composer_pid}
foreground=${foreground}
foreground_status=${foreground_status}
evidence_use=${evidence_use}
logcat_scope=${logcat_scope}
logcat_since=${logcat_since}
recent_minutes=${recent_minutes}
secure_video_log_count=${secure_video_log_count}
layer_trace_log_count=${layer_trace_log_count}
layer_trace_secure_count=${layer_trace_secure_count}
layer_trace_protected_count=${layer_trace_protected_count}
layer_trace_video_count=${layer_trace_video_count}
protected_client_usage_count=${protected_client_usage_count}
protected_layer_signal_count=${protected_layer_signal_count}
fb_secure_mode_log_count=${fb_secure_mode_log_count}
drm_prime_fd_to_handle_count=${drm_prime_fd_to_handle_count}
create_fbid_failed_count=${create_fbid_failed_count}
static_reboot_signal_count=${static_reboot_signal_count}
raw_state=${raw}
logcat=${logcat_file}
log_focus=${log_focus}
dumpsys_surfaceflinger=${sf_file}
dumpsys_window=${window_file}
dumpsys_activity=${activity_file}
SUMMARY

cat "${summary}"
