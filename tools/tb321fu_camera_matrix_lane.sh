#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_camera_matrix_lane.sh SCENARIO [options]

Scenarios:
  rear-still
  front-still
  wide-still
  video
  third-party-still
  third-party-video
  manual

Options:
  --serial SERIAL              Device serial. Default: HA2C5K1V
  --artifact-root DIR          Artifact root. Default: TB321FU session files root
  --artifact-dir DIR           Exact artifact directory. Overrides --artifact-root
  --activity COMPONENT         Activity component passed to the collector
  --window-seconds N           Human-assisted operation window. Default: 30
  --file-wait-seconds N        Post-action DCIM polling window. Default: 20
  --capture-screens            Save camera UI screenshots (may contain scene data)
  --no-launch                  Do not launch the configured activity
  -h, --help                   Show this help

Environment overrides:
  TB321FU_SERIAL
  TB321FU_ARTIFACT_ROOT
USAGE
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
collector="${script_dir}/tb321fu_camera_matrix_collect.py"
log_mask_checker="${script_dir}/tb321fu_camera_log_mask_check.py"

serial="${TB321FU_SERIAL:-HA2C5K1V}"
artifact_root="${TB321FU_ARTIFACT_ROOT:-/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files}"
artifact_dir=""
activity="org.lineageos.aperture/.CameraActivity"
window_seconds="30"
file_wait_seconds="20"
no_launch=()
capture_screens=()

if [[ $# -lt 1 ]]; then
  usage >&2
  exit 2
fi

scenario="$1"
shift

case "${scenario}" in
  rear-still|front-still|wide-still|video|third-party-still|third-party-video|manual) ;;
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
    --activity)
      activity="${2:?missing value for --activity}"
      shift 2
      ;;
    --window-seconds)
      window_seconds="${2:?missing value for --window-seconds}"
      shift 2
      ;;
    --file-wait-seconds)
      file_wait_seconds="${2:?missing value for --file-wait-seconds}"
      shift 2
      ;;
    --capture-screens)
      capture_screens=(--capture-screens)
      shift
      ;;
    --no-launch)
      no_launch=(--no-launch)
      shift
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
  artifact_dir="${artifact_root}/camera_matrix_${safe_scenario}_${stamp}"
fi

mkdir -p "${artifact_dir}"

source_contract_dir="${artifact_dir}/source_contract"
mkdir -p "${source_contract_dir}"
cp -p -- "${BASH_SOURCE[0]}" "${source_contract_dir}/$(basename "${BASH_SOURCE[0]}")"
cp -p -- "${collector}" "${source_contract_dir}/$(basename "${collector}")"
cp -p -- "${log_mask_checker}" "${source_contract_dir}/$(basename "${log_mask_checker}")"

log() {
  printf '%s\n' "$*" | tee -a "${artifact_dir}/operator_log.txt"
}

log "TB321FU camera matrix lane"
log "serial=${serial}"
log "scenario=${scenario}"
log "activity=${activity}"
log "artifact_dir=${artifact_dir}"
log "window_seconds=${window_seconds}"
log "file_wait_seconds=${file_wait_seconds}"
log "capture_screens=$([[ ${#capture_screens[@]} -gt 0 ]] && echo yes || echo no)"

adb -s "${serial}" get-state >"${artifact_dir}/adb_state.txt" 2>&1 || true

{
  echo "source_contract_schema=tb321fu_camera_matrix_source_v1"
  echo "lane_script=${BASH_SOURCE[0]}"
  echo "lane_sha256=$(sha256sum "${BASH_SOURCE[0]}" | awk '{print $1}')"
  echo "collector_script=${collector}"
  echo "collector_sha256=$(sha256sum "${collector}" | awk '{print $1}')"
  echo "log_mask_checker=${log_mask_checker}"
  echo "log_mask_checker_sha256=$(sha256sum "${log_mask_checker}" | awk '{print $1}')"
} >"${artifact_dir}/source_contract_sha256.env"

python3 "${log_mask_checker}" \
  --serial "${serial}" \
  --artifact-dir "${artifact_dir}/camera_log_mask_preflight" \
  --expected-mask-state stock \
  --expected-sigpipe any

exec python3 "${collector}" \
  --serial "${serial}" \
  --scenario "${scenario}" \
  --activity "${activity}" \
  --window-seconds "${window_seconds}" \
  --file-wait-seconds "${file_wait_seconds}" \
  --artifact-dir "${artifact_dir}" \
  "${capture_screens[@]}" \
  "${no_launch[@]}"
