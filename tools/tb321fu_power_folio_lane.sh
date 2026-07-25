#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_power_folio_lane.sh SCENARIO [options]

Scenarios:
  baseline
      Collect one read-only power/Hall/folio state snapshot.

  suspend-resume
      Collect before/after snapshots around a human-performed sleep/wake cycle.

  folio-close-open
      Collect before/closed/opened snapshots around physical folio close/open.

  post-resume-components
      Collect before/after snapshots around a sleep/wake cycle intended to be
      followed by Wi-Fi/Bluetooth/camera spot checks.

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

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
collector="${script_dir}/tb321fu_power_hall_collect.py"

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
  baseline|suspend-resume|folio-close-open|post-resume-components) ;;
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
  artifact_dir="${artifact_root}/power_folio_${safe_scenario}_${stamp}"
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

log "TB321FU power/folio lane"
log "serial=${serial}"
log "scenario=${scenario}"
log "artifact_dir=${artifact_dir}"
log "window_seconds=${window_seconds}"

case "${scenario}" in
  baseline)
    collect_phase baseline
    ;;
  suspend-resume)
    collect_phase before
    window "Put the tablet to sleep, wait for the display to turn off, then wake/unlock it"
    collect_phase after
    ;;
  folio-close-open)
    collect_phase before
    window "Close the physical folio/cover and leave it closed"
    collect_phase closed
    window "Open the physical folio/cover, wake/unlock if needed, and leave it open"
    collect_phase opened
    ;;
  post-resume-components)
    collect_phase before
    window "Sleep and wake the tablet, then quickly check Wi-Fi/Bluetooth/camera UI state"
    collect_phase after
    ;;
esac

log "complete"
printf '%s\n' "${artifact_dir}"
