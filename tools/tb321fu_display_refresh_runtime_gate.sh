#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
output_dir=""

usage() {
  cat <<'EOF'
Usage:
  tb321fu_display_refresh_runtime_gate.sh --output-dir DIR [--serial SERIAL]

Read-only runtime gate for TB321FU DISPLAY-REFRESH-001.

Checks/collects:
  - normal slot-A Android boot state;
  - FrameworksResOverlayTB321FU and SettingsResOverlayTB321FU package/overlay
    presence;
  - Settings.System peak/min refresh-rate values;
  - Android display command output and dumpsys display / SurfaceFlinger signals;
  - same-resolution 1600x2560 mode availability for 60/90/120/144/165 Hz.

The helper does not request adb root, write settings, set display modes, launch
Settings, tap UI, clear logs, reboot, flash, sideload, or modify device storage.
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

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9493_display_refresh_runtime_gate_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${output_dir}"

adb_cmd=(adb -s "${serial}")
framework_overlay="com.lenovo.overlay.frameworks.res.tb321fu"
settings_overlay="com.lenovo.overlay.settings.res.tb321fu"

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

join_by() {
  local separator="$1"
  shift || true
  local IFS="${separator}"
  echo "$*"
}

write_not_ready() {
  local state="$1"
  {
    echo "status=not_ready"
    echo "classification=display_refresh_runtime_gate_not_ready"
    echo "reason=adb_state_not_device"
    echo "serial=${serial}"
    echo "adb_state=${state:-missing}"
    echo "adb_root_requested=0"
    echo "device_mutation=none"
  } >"${output_dir}/summary.env"
}

rate_present() {
  local rate="$1"
  rg -q -e \
    "1600[^0-9]+2560.{0,120}([^0-9]|^)${rate}(\\.0+)?([^0-9]|$)|${rate}(\\.0+)?[^0-9].{0,120}1600[^0-9]+2560" \
    "${output_dir}/cmd_display.txt" \
    "${output_dir}/dumpsys_display.txt" \
    "${output_dir}/surfaceflinger_displays.txt"
}

state="$("${adb_cmd[@]}" get-state 2>/dev/null || true)"
if [[ "${state}" != "device" ]]; then
  write_not_ready "${state}"
  cat "${output_dir}/summary.env"
  exit 10
fi

run_host host_date.txt date -Iseconds
run_adb adb_devices.txt devices -l
run_adb wait_for_device.txt wait-for-device

run_shell runtime_state.env '
printf "uid_line=%s\n" "$(id)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot_suffix=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "lineage_version=%s\n" "$(getprop ro.lineage.version)"
printf "model=%s\n" "$(getprop ro.product.model)"
printf "device=%s\n" "$(getprop ro.product.device)"
printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
printf "peak_refresh_rate=%s\n" "$(settings get system peak_refresh_rate 2>/dev/null)"
printf "min_refresh_rate=%s\n" "$(settings get system min_refresh_rate 2>/dev/null)"
'
run_shell package_paths.txt "
for p in ${framework_overlay} ${settings_overlay} com.android.settings; do
  printf '%s=' \"\${p}\"
  pm path \"\${p}\" | head -1
done
"
run_shell overlay_list.txt 'cmd overlay list 2>&1'
run_shell cmd_display.txt '
cmd display get-displays 2>&1 || true
cmd display get-active-display-mode-at-start 0 2>&1 || true
cmd display get-user-preferred-display-mode 0 2>&1 || true
cmd display get-match-content-frame-rate-user-preference 2>&1 || true
'
run_shell dumpsys_display.txt \
  'dumpsys display 2>&1 | grep -Ei "DisplayDeviceInfo|supportedModes|DisplayMode|modes=|fps|refresh|peak|min|DisplayModeDirector|Vote|user|preferred" | head -500'
run_shell surfaceflinger_displays.txt \
  'dumpsys SurfaceFlinger --display-id 0 2>&1 || dumpsys SurfaceFlinger 2>&1 | grep -Ei "Display|refresh|fps|mode|1600|2560" | head -500'
run_shell settings_resources.txt \
  'dumpsys package com.android.settings 2>/dev/null | grep -Ei "overlay|resource|version|Package \\[" | head -200 || true'
run_shell logcat_display_refresh.txt '
logcat -b all -d -v threadtime 2>/dev/null \
  | grep -Ei "DisplayModeDirector|peak_refresh_rate|min_refresh_rate|SettingsProvider|OverlayManager|SettingsResOverlayTB321FU|FrameworksResOverlayTB321FU|refresh rate|setUserPreferredDisplayMode" \
  | tail -400 || true
'

runtime_state="${output_dir}/runtime_state.env"
boot_completed="$(awk -F= '$1 == "boot_completed" {print $2; exit}' "${runtime_state}" 2>/dev/null || true)"
slot_suffix="$(awk -F= '$1 == "slot_suffix" {print $2; exit}' "${runtime_state}" 2>/dev/null || true)"
peak_refresh_rate="$(awk -F= '$1 == "peak_refresh_rate" {print $2; exit}' "${runtime_state}" 2>/dev/null || true)"
min_refresh_rate="$(awk -F= '$1 == "min_refresh_rate" {print $2; exit}' "${runtime_state}" 2>/dev/null || true)"

failures=()
warnings=()

if [[ "${boot_completed}" != "1" ]]; then
  failures+=("boot_not_completed")
fi
if [[ "${slot_suffix}" != "_a" ]]; then
  failures+=("slot_not_a_actual_${slot_suffix:-missing}")
fi
if ! rg -q "^${framework_overlay}=package:" "${output_dir}/package_paths.txt"; then
  failures+=("framework_overlay_package_missing")
fi
if ! rg -q "^${settings_overlay}=package:" "${output_dir}/package_paths.txt"; then
  failures+=("settings_overlay_package_missing")
fi
if ! rg -q "${framework_overlay}" "${output_dir}/overlay_list.txt"; then
  failures+=("framework_overlay_not_listed")
fi
if ! rg -q "${settings_overlay}" "${output_dir}/overlay_list.txt"; then
  failures+=("settings_overlay_not_listed")
fi

for rate in 60 90 120 144 165; do
  if ! rate_present "${rate}"; then
    failures+=("mode_1600x2560_${rate}hz_missing")
  fi
done

case "${peak_refresh_rate}" in
  120|120.0|120.00|null|"")
    ;;
  *)
    warnings+=("peak_refresh_rate_not_120_or_null_actual_${peak_refresh_rate}")
    ;;
esac

case "${min_refresh_rate}" in
  null|"")
    ;;
  30|30.0|30.00|60|60.0|60.00|90|90.0|90.00|120|120.0|120.00|144|144.0|144.00|165|165.0|165.00)
    ;;
  *)
    warnings+=("min_refresh_rate_unexpected_actual_${min_refresh_rate}")
    ;;
esac

fail_count="${#failures[@]}"
warning_count="${#warnings[@]}"
status="pass"
classification="display_refresh_runtime_gate_pass"
if (( fail_count > 0 )); then
  status="fail"
  classification="display_refresh_runtime_gate_fail"
fi

fail_reasons="none"
warning_reasons="none"
if (( fail_count > 0 )); then
  fail_reasons="$(join_by , "${failures[@]}")"
fi
if (( warning_count > 0 )); then
  warning_reasons="$(join_by , "${warnings[@]}")"
fi

{
  echo "status=${status}"
  echo "classification=${classification}"
  echo "serial=${serial}"
  echo "adb_state=device"
  echo "boot_completed=${boot_completed}"
  echo "slot_suffix=${slot_suffix}"
  echo "framework_overlay=${framework_overlay}"
  echo "settings_overlay=${settings_overlay}"
  echo "peak_refresh_rate=${peak_refresh_rate}"
  echo "min_refresh_rate=${min_refresh_rate}"
  echo "required_rates=60,90,120,144,165"
  echo "adb_root_requested=0"
  echo "device_mutation=none"
  echo "fail_count=${fail_count}"
  echo "warning_count=${warning_count}"
  echo "fail_reasons=${fail_reasons}"
  echo "warning_reasons=${warning_reasons}"
  echo "host_end_iso=$(date -Iseconds)"
} >"${output_dir}/summary.env"

cat "${output_dir}/summary.env"

if (( fail_count > 0 )); then
  exit 11
fi
