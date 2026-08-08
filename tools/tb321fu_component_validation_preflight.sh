#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script_path="${script_dir}/$(basename "${BASH_SOURCE[0]}")"
repo_root="$(cd "${script_dir}/../../../.." && pwd)"

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_component_validation_preflight.sh [options]

Options:
  --serial SERIAL              Device serial. Default: HA2C5K1V
  --artifact-root DIR          Artifact root. Default: TB321FU session files root
  --artifact-dir DIR           Exact artifact directory. Overrides --artifact-root
  -h, --help                   Show this help

Environment overrides:
  TB321FU_SERIAL
  TB321FU_ARTIFACT_ROOT
USAGE
}

serial="${TB321FU_SERIAL:-HA2C5K1V}"
artifact_root="${TB321FU_ARTIFACT_ROOT:-/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files}"
artifact_dir=""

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
  artifact_dir="${artifact_root}/component_validation_preflight_${stamp}"
fi

mkdir -p "${artifact_dir}"

log() {
  printf '%s\n' "$*" | tee -a "${artifact_dir}/operator_log.txt"
}

adb_shell() {
  adb -s "${serial}" shell "$@"
}

runtime_snapshot() {
  local output="$1"
  adb_shell '
    echo device_date=$(date -Iseconds)
    echo serial=$(getprop ro.boot.serialno)
    echo product_device=$(getprop ro.product.device)
    echo slot=$(getprop ro.boot.slot_suffix)
    echo kernel_release=$(uname -r)
    echo boot_id=$(cat /proc/sys/kernel/random/boot_id)
    echo shell_uid=$(id -u)
    echo shell_id=$(id)
    echo selinux=$(getenforce)
    echo boot_completed=$(getprop sys.boot_completed)
    echo system_server_start_count=$(getprop sys.system_server.start_count)
    echo boot_reason=$(getprop sys.boot.reason)
    echo build_type=$(getprop ro.build.type)
    echo build_tags=$(getprop ro.build.tags)
    echo debuggable=$(getprop ro.debuggable)
    echo adb_root=$(getprop service.adb.root)
    echo service_adb_tcp_port=$(getprop service.adb.tcp.port)
    echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port)
    echo service_adb_tls_port=$(getprop service.adb.tls.port)
    echo wifi_on=$(settings get global wifi_on)
    echo bluetooth_on=$(settings get global bluetooth_on)
    echo airplane_mode_on=$(settings get global airplane_mode_on)
  ' >"${output}" 2>&1 || true
}

log "TB321FU component validation preflight"
log "serial=${serial}"
log "artifact_dir=${artifact_dir}"
log "host_date=$(date -Is)"

adb -s "${serial}" get-state >"${artifact_dir}/adb_state.txt" 2>&1 || true
start_epoch="$(adb_shell 'date +%s' 2>/dev/null | tr -d '\r' || true)"
printf 'start_epoch=%s\n' "${start_epoch}" >"${artifact_dir}/collection_window.env"

runtime_snapshot "${artifact_dir}/runtime_state.txt"

adb_shell 'getprop 2>&1 | grep -Ei "init\.svc\.(vendor\.qti\.camera|cameraserver|audioserver|bluetooth|wpa_supplicant|wificond|tb321fu_hall_lid_bridge|vendor\.health|adbd)" | sort || true' >"${artifact_dir}/init_service_focus.txt" 2>&1 || true

adb_shell 'dumpsys media.camera 2>&1 | sed -n "1,80p"; echo "---audio---"; dumpsys audio 2>&1 | grep -Ei "mMode=|mMicMute|mRingerMode|STREAM_MUSIC" | head -80 || true; echo "---power---"; dumpsys power 2>&1 | grep -E "mWakefulness|mIsPowered|mBatteryLevel|mHoldingDisplaySuspendBlocker|Display Power" | head -120 || true' >"${artifact_dir}/component_smoke_focus.txt" 2>&1 || true

adb_shell 'cmd wifi status 2>&1 | sed -n "1p"; echo "---bt---"; dumpsys bluetooth_manager 2>&1 | grep -Ei "enabled: (true|false)|state: (ON|OFF|BLE_ON|BLE_TURNING_ON|BLE_TURNING_OFF|TURNING_ON|TURNING_OFF)" | head -40 || true' >"${artifact_dir}/network_bt_focus.txt" 2>&1 || true

adb_shell 'dumpsys display 2>&1 | grep -Ei "mScreenState|mDisplayState|Display Power|state=|policy=|rotation" | head -140 || true; echo "---input---"; dumpsys input 2>&1 | grep -Ei "Input Device|touch|keyboard|mouse|TB321FU|Folio|Hall|SW_LID" | head -180 || true' >"${artifact_dir}/display_input_focus.txt" 2>&1 || true

adb_shell 'ls -l /dev/block/by-name 2>/dev/null | grep -Ei "boot|vendor|vbmeta|recovery|metadata|userdata" || true; echo "---slot props---"; getprop 2>&1 | grep -Ei "slot|bootloader|vbmeta|verity|verifiedboot" | sort || true' >"${artifact_dir}/boot_chain_runtime_focus.txt" 2>&1 || true

if [[ "${start_epoch}" =~ ^[0-9]+$ ]]; then
  set +e
  adb_shell "logcat -d -v epoch -T '${start_epoch}.000' 2>&1" | grep -Ei \
    'FATAL EXCEPTION|Fatal signal [0-9]+|am_crash|am_anr|Watchdog.*system_server|system_server.*(died|restart)|cameraserver.*(died|fatal)|camera\.provider.*(died|fatal|crash)|vendor\.qti\.camera.*(died|fatal|crash)' \
    >"${artifact_dir}/strict_crash_anr_filter.txt"
  pipeline_status=("${PIPESTATUS[@]}")
  set -e
  printf 'logcat_return=%s\nfilter_return=%s\n' \
    "${pipeline_status[0]}" "${pipeline_status[1]}" \
    >"${artifact_dir}/logcat_collection_status.env"
else
  : >"${artifact_dir}/strict_crash_anr_filter.txt"
  printf 'logcat_return=not_run\nfilter_return=not_run\n' \
    >"${artifact_dir}/logcat_collection_status.env"
fi

runtime_snapshot "${artifact_dir}/runtime_state_end.txt"
end_epoch="$(adb_shell 'date +%s' 2>/dev/null | tr -d '\r' || true)"
printf 'end_epoch=%s\n' "${end_epoch}" >>"${artifact_dir}/collection_window.env"

{
  echo "source_contract_schema=tb321fu_component_validation_preflight_source_v1"
  echo "preflight_script=${script_path}"
  echo "preflight_sha256=$(sha256sum "${script_path}" | awk '{print $1}')"
} >"${artifact_dir}/source_contract_sha256.env"

{
  echo "safe_path_expected=device_info/slot_b_lineage_recovery_battery_adb_20260708"
  echo "slot_b_recovery_should_remain_untouched=yes"
  echo "no_userdata_metadata_change=yes"
  echo "no_flash_in_validation_preflight=yes"
  if [[ -f "${repo_root}/tools/tb321fu/check_boot_chain.py" ]]; then
    echo "boot_chain_checker_present=yes"
  else
    echo "boot_chain_checker_present=no"
  fi
} >"${artifact_dir}/safe_path_assertions.txt"

{
  echo "artifact=${artifact_dir}"
  echo "## adb_state"
  sed -n '1,40p' "${artifact_dir}/adb_state.txt"
  echo
  echo "## runtime_state"
  sed -n '1,80p' "${artifact_dir}/runtime_state.txt"
  echo
  echo "## runtime_state_end"
  sed -n '1,80p' "${artifact_dir}/runtime_state_end.txt"
  echo
  echo "## strict_crash_anr_filter"
  sed -n '1,80p' "${artifact_dir}/strict_crash_anr_filter.txt"
  echo
  echo "## safe_path_assertions"
  sed -n '1,80p' "${artifact_dir}/safe_path_assertions.txt"
  echo
  echo "## component_smoke_focus"
  sed -n '1,160p' "${artifact_dir}/component_smoke_focus.txt"
  echo
  echo "## network_bt_focus"
  sed -n '1,120p' "${artifact_dir}/network_bt_focus.txt"
} >"${artifact_dir}/summary.txt"

log "complete"
printf '%s\n' "${artifact_dir}"
