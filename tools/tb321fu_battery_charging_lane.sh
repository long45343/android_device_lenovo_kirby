#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_battery_charging_lane.sh SCENARIO [options]

Scenarios:
  baseline
      Collect one read-only battery/charging/power snapshot.

  plug-charge
      Collect before/plugged snapshots around connecting charger power.

  unplug-discharge
      Collect before/unplugged snapshots around disconnecting charger power.

  short-charge-watch
      Collect repeated snapshots during a short charging window.

Options:
  --serial SERIAL              Device serial. Default: HA2C5K1V
  --artifact-root DIR          Artifact root. Default: TB321FU session files root
  --artifact-dir DIR           Exact artifact directory. Overrides --artifact-root
  --window-seconds N           Human operation window. Default: 30
  --watch-minutes N            Number of charging watch minutes. Default: 10
  --sample-seconds N           Watch sample interval. Default: 120
  -h, --help                   Show this help

Environment overrides:
  TB321FU_SERIAL
  TB321FU_ARTIFACT_ROOT
USAGE
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
collector="${script_dir}/tb321fu_power_hall_collect.py"

serial="${TB321FU_SERIAL:-HA2C5K1V}"
artifact_root="${TB321FU_ARTIFACT_ROOT:-/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files}"
artifact_dir=""
window_seconds="30"
watch_minutes="10"
sample_seconds="120"

if [[ $# -lt 1 ]]; then
  usage >&2
  exit 2
fi

scenario="$1"
shift

case "${scenario}" in
  baseline|plug-charge|unplug-discharge|short-charge-watch) ;;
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
    --watch-minutes)
      watch_minutes="${2:?missing value for --watch-minutes}"
      shift 2
      ;;
    --sample-seconds)
      sample_seconds="${2:?missing value for --sample-seconds}"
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
  artifact_dir="${artifact_root}/battery_charging_${safe_scenario}_${stamp}"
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

collect_phase() {
  local phase="$1"
  local phase_dir="${artifact_dir}/${phase}"
  log "collect phase=${phase} dir=${phase_dir}"
  python3 "${collector}" --serial "${serial}" --artifact-dir "${phase_dir}" >"${artifact_dir}/${phase}.stdout.txt" 2>&1
}

watch_charge() {
  local total_seconds=$((watch_minutes * 60))
  local elapsed=0
  local index=0
  while [[ "${elapsed}" -le "${total_seconds}" ]]; do
    collect_phase "sample_$(printf '%03d' "${index}")"
    if [[ "${elapsed}" -eq "${total_seconds}" ]]; then
      break
    fi
    local sleep_for="${sample_seconds}"
    if [[ $((elapsed + sleep_for)) -gt "${total_seconds}" ]]; then
      sleep_for=$((total_seconds - elapsed))
    fi
    log "charging watch sleeping ${sleep_for}s"
    sleep "${sleep_for}"
    elapsed=$((elapsed + sleep_for))
    index=$((index + 1))
  done
}

log "TB321FU battery/charging lane"
log "serial=${serial}"
log "scenario=${scenario}"
log "artifact_dir=${artifact_dir}"
log "window_seconds=${window_seconds}"
log "watch_minutes=${watch_minutes}"
log "sample_seconds=${sample_seconds}"

case "${scenario}" in
  baseline)
    collect_phase baseline
    ;;
  plug-charge)
    collect_phase before
    window "Connect charger power and wait for charging UI/state to settle"
    collect_phase plugged
    ;;
  unplug-discharge)
    collect_phase before
    window "Disconnect charger power and wait for discharge/battery UI state to settle"
    collect_phase unplugged
    ;;
  short-charge-watch)
    window "Connect charger power before the watch begins; leave charger attached"
    watch_charge
    ;;
esac

log "complete"
printf '%s\n' "${artifact_dir}"
