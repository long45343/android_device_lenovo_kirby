#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_usb_matrix_lane.sh SCENARIO [options]

Scenarios:
  baseline
      Collect one read-only USB/Type-C/accessory state snapshot.

  no-accessory
      Collect an explicit no-accessory baseline.

  host-hid
      Collect before/connected/disconnected snapshots around a USB HID device.

  host-storage
      Collect before/connected/disconnected snapshots around USB mass storage.

  accessory
      Collect before/connected/disconnected snapshots around an external USB-C accessory.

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
collector="${script_dir}/tb321fu_usb_accessory_collect.py"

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
  baseline|no-accessory|host-hid|host-storage|accessory) ;;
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
  artifact_dir="${artifact_root}/usb_matrix_${safe_scenario}_${stamp}"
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

log "TB321FU USB matrix lane"
log "serial=${serial}"
log "scenario=${scenario}"
log "artifact_dir=${artifact_dir}"
log "window_seconds=${window_seconds}"

case "${scenario}" in
  baseline)
    collect_phase baseline
    ;;
  no-accessory)
    window "Ensure no USB-C accessory/peripheral is attached"
    collect_phase no_accessory
    ;;
  host-hid)
    collect_phase before
    window "Attach a USB HID device such as a mouse or keyboard and exercise it briefly"
    collect_phase connected
    window "Detach the USB HID device"
    collect_phase disconnected
    ;;
  host-storage)
    collect_phase before
    window "Attach USB mass storage and wait for Android to enumerate it; do not format media"
    collect_phase connected
    window "Safely detach USB mass storage without formatting"
    collect_phase disconnected
    ;;
  accessory)
    collect_phase before
    window "Attach the target USB-C accessory and exercise the expected behavior briefly"
    collect_phase connected
    window "Detach the USB-C accessory"
    collect_phase disconnected
    ;;
esac

log "complete"
printf '%s\n' "${artifact_dir}"
