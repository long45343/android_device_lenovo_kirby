#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_wifi_matrix_lane.sh SCENARIO [options]

Scenarios:
  baseline
      Collect one read-only Wi-Fi/connectivity/ADB state snapshot.

  manual-toggle
      Collect before/off/on snapshots around a human Wi-Fi off/on toggle.

  reconnect
      Collect before/after snapshots around a human reconnect to the normal AP.

  adb-coexistence
      Collect before/after snapshots while keeping USB ADB connected and
      exercising Wi-Fi internet connectivity.

  screenoff-retention
      Collect before/after snapshots around human screen-off then wake.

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
  baseline|manual-toggle|reconnect|adb-coexistence|screenoff-retention) ;;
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
  artifact_dir="${artifact_root}/wifi_matrix_${safe_scenario}_${stamp}"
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

  adb_shell 'echo device_date=$(date -Iseconds); echo id=$(id); echo serial=$(getprop ro.boot.serialno); echo slot=$(getprop ro.boot.slot_suffix); echo boot_completed=$(getprop sys.boot_completed); echo system_server_start_count=$(getprop sys.system_server.start_count); echo adb_root=$(getprop service.adb.root); echo service_adb_tcp_port=$(getprop service.adb.tcp.port); echo persist_adb_tcp_port=$(getprop persist.adb.tcp.port); echo service_adb_tls_port=$(getprop service.adb.tls.port); echo adb_wifi_enabled=$(settings get global adb_wifi_enabled 2>/dev/null); echo wifi_on=$(settings get global wifi_on); echo airplane_mode_on=$(settings get global airplane_mode_on); echo bluetooth_on=$(settings get global bluetooth_on)' >"${phase_dir}/runtime_state.txt" 2>&1 || true
  adb_shell 'cmd wifi status' >"${phase_dir}/cmd_wifi_status.txt" 2>&1 || true
  adb_shell 'dumpsys wifi 2>&1 | grep -Ei "Current wifi mode|curState=|mClientInterfaceName|mWifiInfo|IP assignment|DhcpResultsParcelable|CMD_IPV4_PROVISIONING_SUCCESS|CMD_IP_CONFIGURATION_SUCCESSFUL|CMD_STA_START_FAILURE|WifiState|setup failure|Last failed" | head -180 || true' >"${phase_dir}/wifi_focus.txt" 2>&1 || true
  adb_shell 'dumpsys connectivity 2>&1 | grep -Ei "NetworkAgentInfo|VALIDATED|WIFI|internet|LinkProperties|InterfaceName: wlan0|LinkAddresses|Routes:|DnsAddresses|DefaultNetwork|PrivateDns" | head -160 || true' >"${phase_dir}/connectivity_focus.txt" 2>&1 || true
  adb_shell 'ip addr show wlan0 2>&1; echo "---route---"; ip route 2>&1; echo "---dns props---"; getprop 2>&1 | grep -Ei "wifi|wlan|dhcp|dns" | sort || true' >"${phase_dir}/ip_route_props.txt" 2>&1 || true
  adb_shell 'cmd adb is-wifi-supported; cmd adb is-wifi-qr-supported; dumpsys adb 2>&1 | head -120' >"${phase_dir}/adb_wireless_focus.txt" 2>&1 || true
  adb_shell 'ping -c 2 -W 2 8.8.8.8 2>&1; echo "---google---"; ping -c 2 -W 2 google.com 2>&1' >"${phase_dir}/device_ping.txt" 2>&1 || true
  adb_shell 'logcat -d -v threadtime 2>&1 | grep -Ei "wifi|wlan|wificond|supplicant|NetworkAgent|ConnectivityService|Dhcp|CMD_STA_START_FAILURE|CMD_IPV4|adb" | tail -500 || true' >"${phase_dir}/logcat_wifi_focus_tail.txt" 2>&1 || true

  {
    echo "artifact=${phase_dir}"
    echo "## runtime_state"
    sed -n '1,80p' "${phase_dir}/runtime_state.txt"
    echo
    echo "## cmd_wifi_status"
    sed -n '1,80p' "${phase_dir}/cmd_wifi_status.txt"
    echo
    echo "## connectivity_focus"
    sed -n '1,120p' "${phase_dir}/connectivity_focus.txt"
    echo
    echo "## device_ping"
    sed -n '1,80p' "${phase_dir}/device_ping.txt"
  } >"${phase_dir}/summary.txt"
}

log "TB321FU Wi-Fi matrix lane"
log "serial=${serial}"
log "scenario=${scenario}"
log "artifact_dir=${artifact_dir}"
log "window_seconds=${window_seconds}"

case "${scenario}" in
  baseline)
    collect_phase baseline
    ;;
  manual-toggle)
    collect_phase before
    window "Turn Wi-Fi off from the UI and leave it off"
    collect_phase off
    window "Turn Wi-Fi back on from the UI and wait for reconnect"
    collect_phase on
    ;;
  reconnect)
    collect_phase before
    window "Disconnect/reconnect to the normal AP without changing saved network credentials"
    collect_phase after
    ;;
  adb-coexistence)
    collect_phase before
    window "Keep USB ADB attached, exercise Wi-Fi internet connectivity, and avoid enabling raw TCP ADB"
    collect_phase after
    ;;
  screenoff-retention)
    collect_phase before
    window "Turn the screen off, wait, then wake/unlock and confirm Wi-Fi user-visible state"
    collect_phase after
    ;;
esac

log "complete"
printf '%s\n' "${artifact_dir}"
