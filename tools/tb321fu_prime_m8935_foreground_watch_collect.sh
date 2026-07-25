#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m8935_foreground_watch_collect.sh [options]

Options:
  --serial SERIAL          target serial. default: HA2C5K1V
  --artifact-dir DIR       output directory. default under /mnt/ssd2/tb321fu_image_backups
  --timeout-seconds N      total wait/watch timeout. default: 900
  --interval-seconds N     foreground poll interval. default: 2
  --exit-grace-seconds N   delay after Prime PlayerActivity leaves foreground. default: 3
  --recent-minutes N       pass through to the M8.935 collector. default: 20
  --collect-on-timeout     if PlayerActivity was seen, collect when timeout expires
  --allow-adb-root-invalid-capture
                           allow diagnostic collection when adb root is enabled
  --allow-runtime-mismatch-diagnostic
                           continue when M8.935 runtime preflight does not match
  -h, --help               show this help

Read-only M8.935 Prime foreground watch. Start this before the human begins
Prime protected playback. It waits for Prime PlayerActivity, keeps polling
through the same 3-button Back/exit path, and runs the hardened M8.935
post-test collector immediately after PlayerActivity leaves foreground.

This does not launch apps, stop apps, toggle root, reboot, flash, set
properties, clear logcat, or write device data.
USAGE
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/m8935_prime_foreground_watch_collect_$(date +%Y%m%d_%H%M%S)"
timeout_seconds="900"
interval_seconds="2"
exit_grace_seconds="3"
recent_minutes="20"
collect_on_timeout="0"
allow_adb_root_invalid_capture="0"
allow_runtime_mismatch_diagnostic="0"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

require_positive_integer() {
  local name="$1"
  local value="$2"
  if ! [[ "${value}" =~ ^[0-9]+$ ]] || [[ "${value}" -lt 1 ]]; then
    echo "${name} must be a positive integer" >&2
    exit 2
  fi
}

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
    --timeout-seconds)
      timeout_seconds="${2:?missing value for --timeout-seconds}"
      require_positive_integer "--timeout-seconds" "${timeout_seconds}"
      shift 2
      ;;
    --interval-seconds)
      interval_seconds="${2:?missing value for --interval-seconds}"
      require_positive_integer "--interval-seconds" "${interval_seconds}"
      shift 2
      ;;
    --exit-grace-seconds)
      exit_grace_seconds="${2:?missing value for --exit-grace-seconds}"
      require_positive_integer "--exit-grace-seconds" "${exit_grace_seconds}"
      shift 2
      ;;
    --recent-minutes)
      recent_minutes="${2:?missing value for --recent-minutes}"
      require_positive_integer "--recent-minutes" "${recent_minutes}"
      shift 2
      ;;
    --collect-on-timeout)
      collect_on_timeout="1"
      shift
      ;;
    --allow-adb-root-invalid-capture)
      allow_adb_root_invalid_capture="1"
      shift
      ;;
    --allow-runtime-mismatch-diagnostic)
      allow_runtime_mismatch_diagnostic="1"
      shift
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

focus_log="${artifact_dir}/foreground_watch.log"
focus_last="${artifact_dir}/foreground_last_state.txt"
summary="${artifact_dir}/summary.env"
collector_artifact="${artifact_dir}/m8935_posttest_collect"
collector_stdout="${artifact_dir}/collector_stdout.txt"
collector_stderr="${artifact_dir}/collector_stderr.txt"

capture_focus_state() {
  adb_shell '
    {
      dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" || true
      dumpsys activity activities 2>/dev/null | grep -E "topResumedActivity|ResumedActivity" || true
    } | head -n 80
  '
}

is_prime_player_foreground() {
  local focus_text="$1"
  grep -Eq 'com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity' <<<"${focus_text}"
}

is_prime_app_foreground() {
  local focus_text="$1"
  grep -Eq 'com\.amazon\.avod\.thirdpartyclient' <<<"${focus_text}"
}

root_enabled() {
  case "${adb_root}" in
    1|true|y|yes)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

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

collect_runtime_state() {
  adb_shell_uid="$(adb_shell id -u | tail -n 1)"
  sys_boot_completed="$(adb_shell getprop sys.boot_completed | tail -n 1)"
  slot="$(adb_shell getprop ro.boot.slot_suffix | tail -n 1)"
  adb_root="$(adb_shell getprop service.adb.root | tail -n 1)"
  buffer_trace="$(adb_shell getprop debug.display.tb321fu_buffer_trace | tail -n 1)"
  prepare_trace="$(adb_shell getprop debug.display.tb321fu_prepare_trace | tail -n 1)"
  windowed_guard="$(adb_shell getprop debug.display.tb321fu_secure_video_windowed_guard | tail -n 1)"
  overlay_guard="$(adb_shell getprop debug.display.tb321fu_secure_video_overlay_guard | tail -n 1)"
  overlay_hold_frames="$(adb_shell getprop debug.display.tb321fu_secure_video_overlay_hold_frames | tail -n 1)"
  exit_client_frames="$(adb_shell getprop debug.display.tb321fu_secure_video_exit_client_frames | tail -n 1)"
  force_client_target_split="$(adb_shell getprop debug.display.tb321fu_force_client_target_split | tail -n 1)"
  prime_pid="$(adb_shell pidof com.amazon.avod.thirdpartyclient | tail -n 1)"
}

run_runtime_preflight() {
  runtime_preflight_status="pass"
  runtime_preflight_fail_count="0"
  runtime_preflight_details="none"

  require_runtime_value "adb_shell_uid" "2000" "${adb_shell_uid}"
  require_runtime_value "sys_boot_completed" "1" "${sys_boot_completed}"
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

write_summary() {
  local classification="$1"
  local collector_rc="${2:-not_run}"
  cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=${classification}
serial=${serial}
artifact_dir=${artifact_dir}
collector_artifact=${collector_artifact}
collector_rc=${collector_rc}
timeout_seconds=${timeout_seconds}
interval_seconds=${interval_seconds}
exit_grace_seconds=${exit_grace_seconds}
recent_minutes=${recent_minutes}
collect_on_timeout=${collect_on_timeout}
allow_adb_root_invalid_capture=${allow_adb_root_invalid_capture}
allow_runtime_mismatch_diagnostic=${allow_runtime_mismatch_diagnostic}
adb_state=$(adb_cmd get-state 2>&1 || true)
adb_shell_uid=${adb_shell_uid}
sys_boot_completed=${sys_boot_completed}
slot=${slot}
adb_root=${adb_root}
buffer_trace=${buffer_trace}
prepare_trace=${prepare_trace}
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
player_seen=${player_seen}
prime_app_seen=${prime_app_seen}
player_first_seen_time=${player_first_seen_time}
player_last_seen_time=${player_last_seen_time}
exit_detected_time=${exit_detected_time}
watch_log=${focus_log}
last_focus_state=${focus_last}
collector_stdout=${collector_stdout}
collector_stderr=${collector_stderr}
EOF
}

run_collector() {
  mkdir -p "${collector_artifact}"
  set +e
  "${script_dir}/tb321fu_prime_m8935_posttest_collect.sh" \
    --serial "${serial}" \
    --artifact-dir "${collector_artifact}" \
    --recent-minutes "${recent_minutes}" \
    >"${collector_stdout}" 2>"${collector_stderr}"
  local rc="$?"
  set -e
  return "${rc}"
}

adb_state="$(adb_cmd get-state 2>&1 || true)"
adb_shell_uid="missing"
sys_boot_completed="missing"
slot="missing"
adb_root="missing"
buffer_trace="missing"
prepare_trace="missing"
windowed_guard="missing"
overlay_guard="missing"
overlay_hold_frames="missing"
exit_client_frames="missing"
force_client_target_split="missing"
runtime_preflight_status="not_run"
runtime_preflight_fail_count="0"
runtime_preflight_details="not_run"
prime_pid=""
player_seen="0"
prime_app_seen="0"
player_first_seen_time=""
player_last_seen_time=""
exit_detected_time=""

if [[ "${adb_state}" != "device" ]]; then
  write_summary "prime_m8935_foreground_watch_no_adb" "not_run"
  cat "${summary}"
  exit 1
fi

collect_runtime_state
run_runtime_preflight

if root_enabled && [[ "${allow_adb_root_invalid_capture}" != "1" ]]; then
  write_summary "prime_m8935_foreground_watch_refused_adb_root_enabled" "not_run"
  cat "${summary}"
  exit 21
fi

if [[ "${adb_shell_uid}" != "2000" && "${allow_adb_root_invalid_capture}" != "1" ]]; then
  write_summary "prime_m8935_foreground_watch_refused_adb_uid_not_nonroot" "not_run"
  cat "${summary}"
  exit 21
fi

if [[ "${runtime_preflight_status}" != "pass" && "${allow_runtime_mismatch_diagnostic}" != "1" ]]; then
  write_summary "prime_m8935_foreground_watch_runtime_preflight_fail" "not_run"
  cat "${summary}"
  exit 22
fi

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'timeout_seconds=%s\n' "${timeout_seconds}"
  printf 'interval_seconds=%s\n' "${interval_seconds}"
  printf 'exit_grace_seconds=%s\n' "${exit_grace_seconds}"
  printf 'recent_minutes=%s\n' "${recent_minutes}"
  printf 'runtime_preflight_status=%s\n' "${runtime_preflight_status}"
  printf 'runtime_preflight_details=%s\n' "${runtime_preflight_details}"
  printf 'start_time=%s\n' "$(date -Is)"
} >"${focus_log}"

start_epoch="$(date +%s)"
deadline=$((start_epoch + timeout_seconds))

while true; do
  now="$(date +%s)"
  focus_state="$(capture_focus_state || true)"
  {
    printf '\n# %s elapsed=%ss\n' "$(date -Is)" "$((now - start_epoch))"
    printf '%s\n' "${focus_state}"
  } >>"${focus_log}"
  printf '%s\n' "${focus_state}" >"${focus_last}"

  if is_prime_app_foreground "${focus_state}"; then
    prime_app_seen="1"
  fi

  if is_prime_player_foreground "${focus_state}"; then
    if [[ "${player_seen}" != "1" ]]; then
      player_first_seen_time="$(date -Is)"
    fi
    player_seen="1"
    player_last_seen_time="$(date -Is)"
  elif [[ "${player_seen}" == "1" ]]; then
    exit_detected_time="$(date -Is)"
    sleep "${exit_grace_seconds}"
    set +e
    run_collector
    collector_rc="$?"
    set -e
    write_summary "prime_m8935_foreground_watch_exit_collect" "${collector_rc}"
    cat "${summary}"
    cat "${collector_stdout}" 2>/dev/null || true
    exit "${collector_rc}"
  fi

  if [[ "${now}" -ge "${deadline}" ]]; then
    if [[ "${player_seen}" == "1" && "${collect_on_timeout}" == "1" ]]; then
      set +e
      run_collector
      collector_rc="$?"
      set -e
      write_summary "prime_m8935_foreground_watch_timeout_collect_after_player_seen" "${collector_rc}"
      cat "${summary}"
      cat "${collector_stdout}" 2>/dev/null || true
      exit "${collector_rc}"
    fi
    if [[ "${player_seen}" == "1" ]]; then
      write_summary "prime_m8935_foreground_watch_timeout_player_still_or_recently_seen_no_collect" "not_run"
    else
      write_summary "prime_m8935_foreground_watch_timeout_no_player_foreground" "not_run"
    fi
    cat "${summary}"
    exit 124
  fi

  sleep "${interval_seconds}"
done
