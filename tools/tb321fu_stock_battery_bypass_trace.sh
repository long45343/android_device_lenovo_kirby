#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
output_dir=""
phase=""
compare=0

usage() {
  cat <<'EOF'
Usage:
  tb321fu_stock_battery_bypass_trace.sh --phase before --output-dir DIR [--serial SERIAL]
  tb321fu_stock_battery_bypass_trace.sh --phase after --output-dir DIR [--serial SERIAL]
  tb321fu_stock_battery_bypass_trace.sh --compare --output-dir DIR

Read-only Stock ROM battery-bypass trace helper for TB321FU.

Intended workflow:
  1. Boot Stock ROM Android and leave the bypass UI unchanged.
  2. Run --phase before.
  3. On the tablet, toggle the Stock Settings/game-assistant bypass UI.
  4. Run --phase after.
  5. Run --compare.

The helper does not use adb root, reboot, flash, sideload, write settings,
write sysfs, launch apps, tap UI, clear logs, or modify device storage. It only
captures targeted battery/power/game/perf properties, settings, dumpsys output,
readable power-supply/qcom-battery sysfs state, package/service presence, and
filtered logcat signals.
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
    --phase)
      phase="${2:?missing value for --phase}"
      shift 2
      ;;
    --compare)
      compare=1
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

case "${phase}" in
  ""|before|after) ;;
  *)
    echo "unsupported --phase: ${phase}" >&2
    usage >&2
    exit 2
    ;;
esac

if (( compare )) && [[ -n "${phase}" ]]; then
  echo "--compare and --phase are mutually exclusive" >&2
  exit 2
fi

if (( ! compare )) && [[ -z "${phase}" ]]; then
  echo "either --phase or --compare is required" >&2
  usage >&2
  exit 2
fi

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9492_stock_battery_bypass_trace_$(date +%Y%m%d_%H%M%S)"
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

write_not_ready() {
  local state="$1"
  {
    echo "status=not_ready"
    echo "classification=stock_battery_bypass_trace_not_ready"
    echo "reason=adb_state_not_device"
    echo "serial=${serial}"
    echo "adb_state=${state:-missing}"
    echo "phase=${phase:-compare}"
    echo "adb_root_requested=0"
    echo "device_mutation=none"
  } >"${output_dir}/summary.env"
}

collect_phase() {
  local tag="$1"
  local tag_dir="${output_dir}/${tag}"
  mkdir -p "${tag_dir}"

  {
    echo "host_start_iso=$(date -Iseconds)"
    echo "serial=${serial}"
    echo "phase=${tag}"
    echo "operator_contract=run_before_then_toggle_stock_bypass_ui_then_run_after"
    echo "adb_root_requested=0"
    echo "device_mutation=none"
  } >"${tag_dir}/phase.env"

  "${adb_cmd[@]}" get-state >"${tag_dir}/adb_state.txt" 2>&1 || true
  state="$(tr -d '\r\n' <"${tag_dir}/adb_state.txt" 2>/dev/null || true)"
  if [[ "${state}" != "device" ]]; then
    write_not_ready "${state}"
    cp "${output_dir}/summary.env" "${tag_dir}/summary.env"
    cat "${output_dir}/summary.env"
    exit 10
  fi

  run_adb "${tag}/wait_for_device.txt" wait-for-device
  run_adb "${tag}/adb_devices.txt" devices -l

  run_shell "${tag}/identity.txt" '
printf "uid_line=%s\n" "$(id)"
printf "adb_product=%s\n" "$(getprop ro.product.name)"
printf "model=%s\n" "$(getprop ro.product.model)"
printf "device=%s\n" "$(getprop ro.product.device)"
printf "fingerprint=%s\n" "$(getprop ro.build.fingerprint)"
printf "display_build=%s\n" "$(getprop ro.build.display.id)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
printf "uptime_seconds=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
'

  run_shell "${tag}/battery.txt" 'dumpsys battery 2>&1'
  run_shell "${tag}/batteryproperties.txt" 'dumpsys batteryproperties 2>&1 || true'
  run_shell "${tag}/thermal.txt" 'dumpsys thermalservice 2>&1 || dumpsys thermal 2>&1 || true'
  run_shell "${tag}/power.txt" 'dumpsys power 2>&1 | head -260'
  run_shell "${tag}/selected_settings.txt" '
for ns in system secure global; do
  echo "### settings ${ns}"
  settings list "${ns}" 2>/dev/null \
    | grep -Ei "bypass|battery_maintenance|over_discharging|game_assistant|power_save|powersave|charge|charger|dock\\.defender|direct|protect|performance|targetfps|target_fps|fps|thermal|hyper" || true
done
'
  run_shell "${tag}/selected_props.txt" '
getprop 2>/dev/null \
  | grep -Ei "battery|bypass|charge|charger|power|thermal|game|fps|perf|hyper|dock|defender|qspm|boost|lgsi|dpps" || true
'
  run_shell "${tag}/packages.txt" '
for p in com.android.settings com.zui.game.service com.qualcomm.qti.powersavemode com.lenovo.hyperengine; do
  echo "### ${p}"
  pm path "${p}" 2>/dev/null || true
  dumpsys package "${p}" 2>/dev/null \
    | grep -Ei "Package \\[|versionName|versionCode|granted=true|granted=false|permission|service|receiver|activity" \
    | head -160 || true
done
'
  run_shell "${tag}/services.txt" '
service list 2>/dev/null \
  | grep -Ei "battery|health|power|thermal|perf|game|hyper|qspm|charger|vendor" || true
'
  run_shell "${tag}/power_supply.txt" '
for d in /sys/class/power_supply/*; do
  [ -e "${d}" ] || continue
  echo "### ${d}"
  ls -ldZ "${d}" 2>&1 || true
  for f in type present online status capacity voltage_now voltage_max voltage_ocv temp current_now current_max input_current_limit charge_control_limit charge_control_limit_max charge_control_start_threshold charge_control_end_threshold constant_charge_current constant_charge_current_max; do
    if [ -e "${d}/${f}" ]; then
      printf "%s=" "${f}"
      cat "${d}/${f}" 2>&1 || true
    fi
  done
done
'
  run_shell "${tag}/qcom_battery.txt" '
if [ -d /sys/class/qcom-battery ]; then
  find /sys/class/qcom-battery -maxdepth 1 -type f -o -type l 2>/dev/null | sort | while read -r f; do
    echo "### ${f}"
    ls -lZ "${f}" 2>&1 || true
    cat "${f}" 2>&1 || true
  done
else
  echo "qcom_battery_dir=missing"
fi
'
  run_shell "${tag}/logcat_bypass_signals.txt" '
logcat -b all -d -v threadtime 2>/dev/null \
  | grep -Ei "bypass|battery bypass|dock\\.defender|GameHelper|ZuxBatteryVirtualBypass|charge_control|qcom-battery|power_supply|BatteryService|healthd|vendor.*battery|charger|PowerSave|BoostFramework|HyperEngine|qspm|perfHint" \
  | tail -600 || true
'

  {
    echo "status=collected"
    echo "classification=stock_battery_bypass_trace_${tag}_collected"
    echo "serial=${serial}"
    echo "phase=${tag}"
    echo "adb_state=device"
    echo "adb_root_requested=0"
    echo "device_mutation=none"
    echo "host_end_iso=$(date -Iseconds)"
  } >"${tag_dir}/summary.env"
  cp "${tag_dir}/summary.env" "${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
}

compare_pair() {
  local before_dir="${output_dir}/before"
  local after_dir="${output_dir}/after"
  local compare_dir="${output_dir}/compare"
  mkdir -p "${compare_dir}"

  missing=()
  for f in \
    selected_settings.txt \
    selected_props.txt \
    battery.txt \
    batteryproperties.txt \
    power_supply.txt \
    qcom_battery.txt \
    services.txt \
    packages.txt; do
    if [[ ! -f "${before_dir}/${f}" || ! -f "${after_dir}/${f}" ]]; then
      missing+=("${f}")
      continue
    fi
    diff -u "${before_dir}/${f}" "${after_dir}/${f}" >"${compare_dir}/${f}.diff" 2>&1 || true
  done

  diff_count="$(find "${compare_dir}" -maxdepth 1 -type f -name '*.diff' -size +0c | wc -l | tr -d '[:space:]')"
  missing_count="${#missing[@]}"
  missing_list="none"
  if (( missing_count > 0 )); then
    local IFS=,
    missing_list="${missing[*]}"
  fi

  {
    echo "status=compared"
    echo "classification=stock_battery_bypass_trace_compare_complete"
    echo "serial=${serial}"
    echo "adb_root_requested=0"
    echo "device_mutation=none"
    echo "before_dir=${before_dir}"
    echo "after_dir=${after_dir}"
    echo "compare_dir=${compare_dir}"
    echo "diff_file_count=${diff_count}"
    echo "missing_count=${missing_count}"
    echo "missing_files=${missing_list}"
    echo "lineage_ui_decision=defer_until_low_level_contract_identified"
    echo "host_end_iso=$(date -Iseconds)"
  } >"${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
}

if (( compare )); then
  compare_pair
else
  collect_phase "${phase}"
fi
