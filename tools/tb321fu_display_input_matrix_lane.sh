#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_display_input_matrix_lane.sh SCENARIO [options]

Scenarios:
  baseline
      Collect one read-only display/window/input state snapshot.

  touch-interaction
      Collect before/after snapshots around human touch and multi-touch use.

  rotation
      Collect before/after snapshots around human orientation/rotation checks.

  sleep-wake-display
      Collect before/after snapshots around display sleep/wake and input resume.

Options:
  --serial SERIAL              Device serial. Default: HA2C5K1V
  --artifact-root DIR          Artifact root. Default: TB321FU session files root
  --artifact-dir DIR           Exact artifact directory. Overrides --artifact-root
  --window-seconds N           Human operation window. Default: 30
  -h, --help                   Show this help

Environment overrides:
  TB321FU_SERIAL
  TB321FU_ARTIFACT_ROOT
USAGE
}

serial="${TB321FU_SERIAL:-HA2C5K1V}"
artifact_root="${TB321FU_ARTIFACT_ROOT:-/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files}"
artifact_dir=""
window_seconds="30"

if [[ $# -lt 1 ]]; then
  usage >&2
  exit 2
fi

scenario="$1"
shift

case "${scenario}" in
  baseline|touch-interaction|rotation|sleep-wake-display) ;;
  -h|--help)
    usage
    exit 0
    ;;
  *)
    echo "ERROR: unknown scenario: ${scenario}" >&2
    usage >&2
    exit 2
    ;;
esac

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-root)
      artifact_root="${2:?missing value for --artifact-root}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --window-seconds)
      window_seconds="${2:?missing value for --window-seconds}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "${artifact_dir}" ]]; then
  stamp="$(date +%Y%m%d_%H%M%S)"
  safe_scenario="${scenario//-/_}"
  artifact_dir="${artifact_root}/display_input_matrix_${safe_scenario}_${stamp}"
fi

mkdir -p "${artifact_dir}"

log() {
  printf '%s\n' "$*" | tee -a "${artifact_dir}/operator_log.txt"
}

window() {
  local message="$1"
  local remaining="${window_seconds}"
  log "${message}; collector waits ${window_seconds}s"
  while [[ "${remaining}" -gt 0 ]]; do
    local step=5
    if [[ "${remaining}" -lt "${step}" ]]; then
      step="${remaining}"
    fi
    sleep "${step}"
    remaining=$((remaining - step))
    if [[ "${remaining}" -gt 0 ]]; then
      log "${remaining}s remaining"
    fi
  done
  log "window closed"
}

adb_shell() {
  adb -s "${serial}" shell "$@"
}

collect_phase() {
  local phase="$1"
  local phase_dir="${artifact_dir}/${phase}"
  mkdir -p "${phase_dir}"
  log "collect phase=${phase} dir=${phase_dir}"

  date -Is >"${phase_dir}/host_date.txt"
  adb devices -l >"${phase_dir}/host_adb_devices.txt" 2>&1 || true
  adb -s "${serial}" get-state >"${phase_dir}/adb_state.txt" 2>&1 || true

  adb_shell 'echo device_date=$(date -Iseconds); echo id=$(id); echo serial=$(getprop ro.boot.serialno); echo slot=$(getprop ro.boot.slot_suffix); echo boot_completed=$(getprop sys.boot_completed); echo system_server_start_count=$(getprop sys.system_server.start_count); echo boot_reason=$(getprop sys.boot.reason); echo user_rotation=$(settings get system user_rotation 2>/dev/null); echo accelerometer_rotation=$(settings get system accelerometer_rotation 2>/dev/null)' >"${phase_dir}/runtime_state.txt" 2>&1 || true
  adb_shell 'wm size; wm density; wm user-rotation 2>&1 || true' >"${phase_dir}/wm_state.txt" 2>&1 || true
  adb_shell 'dumpsys display 2>&1 | grep -Ei "mScreenState|mDisplayState|Display Power|Brightness|mDoze|state=|policy=|DisplayDeviceInfo|mCurrentDisplayRect|rotation|logical|physical|LayerStack" | head -260 || true' >"${phase_dir}/display_focus.txt" 2>&1 || true
  adb_shell 'dumpsys window 2>&1 | grep -Ei "mCurrentFocus|mFocusedApp|mDisplayFrozen|mRotation|mCurrentAppOrientation|mLastOrientation|DisplayFrames|mPolicy|mShowingLockscreen|mDreamingLockscreen" | head -220 || true' >"${phase_dir}/window_focus.txt" 2>&1 || true
  adb_shell 'dumpsys input 2>&1 | grep -Ei "Input Device|touch|Touch|keyboard|mouse|motion|SurfaceOrientation|Viewport|DisplayViewport|TB321FU|Folio|Hall|SW_LID|ABS_MT|ABS_X|ABS_Y" | head -320 || true' >"${phase_dir}/input_focus.txt" 2>&1 || true
  adb_shell 'getevent -lp 2>&1 | grep -Ei "add device|name:|ABS_MT|ABS_X|ABS_Y|BTN_TOUCH|SW_LID|TB321FU|touch|fts|goodix|keyboard|mouse" -A 8 -B 2 | head -360 || true' >"${phase_dir}/getevent_lp_focus.txt" 2>&1 || true
  adb_shell 'dumpsys power 2>&1 | grep -E "mWakefulness|mWakefulnessChanging|mHoldingDisplaySuspendBlocker|mUserActivitySummary|mWakeLockSummary|mLastSleepReason|Display Power|mHalInteractiveModeEnabled|mHalAutoSuspendModeEnabled" | head -180 || true' >"${phase_dir}/power_display_focus.txt" 2>&1 || true
  adb_shell 'logcat -d -v threadtime 2>&1 | grep -Ei "SurfaceFlinger|DisplayPower|WindowManager|InputReader|InputDispatcher|touch|rotation|composer|hwc|drm|sdm|panel|suspend|wakeup" | tail -800 || true' >"${phase_dir}/logcat_display_input_focus_tail.txt" 2>&1 || true
  adb -s "${serial}" exec-out screencap -p >"${phase_dir}/screencap.png" 2>"${phase_dir}/screencap.err" || true

  {
    echo "artifact=${phase_dir}"
    echo "## runtime_state"
    sed -n '1,80p' "${phase_dir}/runtime_state.txt"
    echo
    echo "## wm_state"
    sed -n '1,80p' "${phase_dir}/wm_state.txt"
    echo
    echo "## display_focus"
    sed -n '1,140p' "${phase_dir}/display_focus.txt"
    echo
    echo "## window_focus"
    sed -n '1,100p' "${phase_dir}/window_focus.txt"
    echo
    echo "## input_focus"
    sed -n '1,160p' "${phase_dir}/input_focus.txt"
  } >"${phase_dir}/summary.txt"
}

log "TB321FU display/input matrix lane"
log "serial=${serial}"
log "scenario=${scenario}"
log "artifact_dir=${artifact_dir}"
log "window_seconds=${window_seconds}"

case "${scenario}" in
  baseline)
    collect_phase baseline
    ;;
  touch-interaction)
    collect_phase before
    window "Exercise normal touch, edge touch, scrolling, and any available multi-touch gesture"
    collect_phase after
    ;;
  rotation)
    collect_phase before
    window "Check portrait/landscape behavior or rotate/orientation behavior as supported"
    collect_phase after
    ;;
  sleep-wake-display)
    collect_phase before
    window "Turn display off, wake it, unlock if needed, and verify touch still works"
    collect_phase after
    ;;
esac

log "complete"
printf '%s\n' "${artifact_dir}"
