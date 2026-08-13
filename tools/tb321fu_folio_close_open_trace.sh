#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
output_dir=""
watch_seconds="45"
wake_before=0

usage() {
  cat <<'EOF'
Usage:
  tb321fu_folio_close_open_trace.sh [options]

Collect a TB321FU folio close/open trace without fixed /dev/input/eventN
assumptions. The helper dynamically resolves the "TB321FU Folio Lid" input
node, records switch state and power snapshots, then passively watches for
SW_LID close and open events while the operator physically closes and opens the
folio/cover.

Options:
  --serial SERIAL          ADB serial. Default: HA2C5K1V or TB321FU_SERIAL.
  --output-dir DIR         Artifact directory. Default: timestamped dir.
  --watch-seconds N        Passive event watch length. Default: 45.
  --wake-before            Send KEYCODE_WAKEUP before the before snapshot.
  -h, --help               Show this help.

The helper does not use adb root, reboot, flash, sideload, write USB roles,
clear dmesg, or modify files on the device. With --wake-before it sends only a
WAKEUP keyevent so the operator can start from a visible screen.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --watch-seconds)
      watch_seconds="${2:?missing value for --watch-seconds}"
      shift 2
      ;;
    --wake-before)
      wake_before=1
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

if ! [[ "${watch_seconds}" =~ ^[0-9]+$ ]]; then
  echo "--watch-seconds must be a non-negative integer" >&2
  exit 2
fi

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9469_folio_close_open_trace_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${output_dir}"

adb_cmd=(adb -s "${serial}")

run_host() {
  local name="$1"
  shift
  "$@" >"${output_dir}/${name}" 2>&1 || true
}

run_adb() {
  local name="$1"
  shift
  "${adb_cmd[@]}" "$@" >"${output_dir}/${name}" 2>&1 || true
}

run_shell() {
  local name="$1"
  shift
  "${adb_cmd[@]}" shell "$@" >"${output_dir}/${name}" 2>&1 || true
}

kv_from_file() {
  local key="$1" file="$2"
  awk -F= -v k="${key}" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' "${file}" 2>/dev/null || true
}

collect_snapshot() {
  local tag="$1" node="$2"

  run_adb "${tag}_adb_state.txt" get-state
  run_shell "${tag}_identity.txt" '
printf "uid=%s\n" "$(id -u)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
printf "uptime_seconds=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
printf "wakefulness_prop=%s\n" "$(dumpsys power 2>/dev/null | sed -n "s/^  mWakefulness=//p" | head -1)"
'
  run_shell "${tag}_power.txt" \
    'dumpsys power 2>&1 | grep -E "mWakefulness=|mInteractive=|Display Power|mScreenState=|mLastSleepReason|mLastWakeTime|mLastSleepTime|mHoldingDisplaySuspendBlocker" | head -160'
  run_shell "${tag}_display.txt" \
    'dumpsys display 2>&1 | grep -Ei "DisplayDeviceInfo|state=|committedState|mScreenState|Display Power|brightness|mBrightness" | head -160'
  run_shell "${tag}_window.txt" \
    'dumpsys window 2>&1 | grep -E "mCurrentFocus=|mFocusedApp=|topResumedActivity=|ResumedActivity|mShowingDream=|mDreamingLockscreen=" | head -120'
  run_shell "${tag}_switch_state.txt" "getevent -S '${node}' 2>&1 || true"
}

host_start_iso="$(date -Iseconds)"
run_host host_date_start.txt date -Iseconds
run_host adb_devices.txt adb devices -l
run_adb wait_for_device.txt wait-for-device

if (( wake_before )); then
  run_shell wake_before.txt input keyevent WAKEUP
  sleep 1
else
  printf 'not_requested\n' >"${output_dir}/wake_before.txt"
fi

run_shell getevent_lp_all.txt 'getevent -lp 2>&1'
folio_node="$(
  awk '
    /^add device / {
      if (matched && node != "") {
        print node
      }
      node=$4
      matched=0
      next
    }
    /name:[[:space:]]+"TB321FU Folio Lid"/ {
      matched=1
    }
    END {
      if (matched && node != "") print node
    }
  ' "${output_dir}/getevent_lp_all.txt" | head -1
)"

if [[ -z "${folio_node}" ]]; then
  {
    echo "classification=folio_close_open_trace_no_folio_node"
    echo "artifact_dir=${output_dir}"
    echo "serial=${serial}"
    echo "host_start_iso=${host_start_iso}"
    echo "host_end_iso=$(date -Iseconds)"
    echo "result=fail"
    echo "reason=TB321FU_Folio_Lid_input_node_not_found"
    echo "adb_root_requested=0"
    echo "reboot_operation=none"
    echo "flash_operation=none"
    echo "sideload_operation=none"
    echo "role_write_operation=none"
    echo "dmesg_clear_operation=none"
  } >"${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
  exit 1
fi

printf '%s\n' "${folio_node}" >"${output_dir}/folio_node.txt"
collect_snapshot before "${folio_node}"

{
  echo "watch_seconds=${watch_seconds}"
  echo "operator_action=physically_close_then_open_folio_during_this_window"
  date -Iseconds
} >"${output_dir}/watch_window.txt"

if [[ "${watch_seconds}" != "0" ]]; then
  run_shell folio_getevent_watch.txt "timeout ${watch_seconds} getevent -lt '${folio_node}' 2>&1"
else
  : >"${output_dir}/folio_getevent_watch.txt"
fi

collect_snapshot after "${folio_node}"
host_end_iso="$(date -Iseconds)"
run_host host_date_end.txt date -Iseconds

watch_file="${output_dir}/folio_getevent_watch.txt"
tr -d '\r' <"${watch_file}" >"${watch_file}.normalized"
mv "${watch_file}.normalized" "${watch_file}"
close_count="$(grep -Eic 'SW_LID[[:space:]]+0{7}1([[:space:]]|$)|0005[[:space:]]+0000[[:space:]]+0{7}1([[:space:]]|$)' "${watch_file}" 2>/dev/null || true)"
open_count="$(grep -Eic 'SW_LID[[:space:]]+0{8}([[:space:]]|$)|0005[[:space:]]+0000[[:space:]]+0{8}([[:space:]]|$)' "${watch_file}" 2>/dev/null || true)"
event_line_count="$(grep -Ec 'EV_SW|SW_LID|0005[[:space:]]+0000' "${watch_file}" 2>/dev/null || true)"
before_switch="$(tr -d '\r' <"${output_dir}/before_switch_state.txt" | tail -1)"
after_switch="$(tr -d '\r' <"${output_dir}/after_switch_state.txt" | tail -1)"
before_wakefulness="$(kv_from_file wakefulness_prop "${output_dir}/before_identity.txt")"
after_wakefulness="$(kv_from_file wakefulness_prop "${output_dir}/after_identity.txt")"

result="fail"
classification="folio_close_open_trace_incomplete"
if [[ "${close_count}" -ge 1 && "${open_count}" -ge 1 ]]; then
  result="pass"
  classification="folio_close_open_trace_pass"
fi

{
  echo "classification=${classification}"
  echo "artifact_dir=${output_dir}"
  echo "serial=${serial}"
  echo "host_start_iso=${host_start_iso}"
  echo "host_end_iso=${host_end_iso}"
  echo "watch_seconds=${watch_seconds}"
  echo "wake_before_requested=${wake_before}"
  echo "folio_node=${folio_node}"
  echo "before_switch_state=${before_switch}"
  echo "after_switch_state=${after_switch}"
  echo "before_wakefulness=${before_wakefulness}"
  echo "after_wakefulness=${after_wakefulness}"
  echo "event_line_count=${event_line_count}"
  echo "close_event_count=${close_count}"
  echo "open_event_count=${open_count}"
  echo "result=${result}"
  echo "adb_root_requested=0"
  echo "reboot_operation=none"
  echo "flash_operation=none"
  echo "sideload_operation=none"
  echo "role_write_operation=none"
  echo "dmesg_clear_operation=none"
} >"${output_dir}/summary.env"

cat "${output_dir}/summary.env"
[[ "${result}" == "pass" ]]
