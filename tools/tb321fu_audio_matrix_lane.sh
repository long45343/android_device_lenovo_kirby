#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_audio_matrix_lane.sh SCENARIO [options]

Scenarios:
  baseline
      Collect speaker-route, Bluetooth-audio, and media-audio snapshots.

  speaker-playback
      Collect before/after speaker-route snapshots around human-audible speaker playback.

  speaker-audiotrack
      Play left/right/both AudioTrack tones and collect AWINIC/audio evidence.

  bluetooth-a2dp
      Collect before/after Bluetooth-audio snapshots around headset media playback.

  media-codec
      Collect media-audio and Bluetooth-audio codec/runtime snapshots.

  widevine-drm
      Collect read-only Widevine/MediaDrm grade, service, HAL, and log evidence.

  mic-capture
      Collect before/after speaker-route snapshots around a human-recorded mic sample.

  awinic-readonly
      Collect speaker-route plus AWINIC runtime state without changing USB-C/UCSI state.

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
speaker_collector="${script_dir}/tb321fu_speaker_route_collect.py"
speaker_audiotrack_probe="${script_dir}/tb321fu_speaker_audiotrack_probe.py"
bt_collector="${script_dir}/tb321fu_bluetooth_audio_collect.py"
media_collector="${script_dir}/tb321fu_media_audio_collect.py"
drm_collector="${script_dir}/tb321fu_widevine_drm_collect.py"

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
  baseline|speaker-playback|speaker-audiotrack|bluetooth-a2dp|media-codec|widevine-drm|mic-capture|awinic-readonly) ;;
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
  artifact_dir="${artifact_root}/audio_matrix_${safe_scenario}_${stamp}"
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

collect() {
  local collector="$1"
  local name="$2"
  local dir="${artifact_dir}/${name}"
  log "collect ${name} dir=${dir}"
  python3 "${collector}" --serial "${serial}" --artifact-dir "${dir}" >"${artifact_dir}/${name}.stdout.txt" 2>&1
}

log "TB321FU audio matrix lane"
log "serial=${serial}"
log "scenario=${scenario}"
log "artifact_dir=${artifact_dir}"
log "window_seconds=${window_seconds}"

case "${scenario}" in
  baseline)
    collect "${speaker_collector}" speaker_route
    collect "${bt_collector}" bluetooth_audio
    collect "${media_collector}" media_audio
    ;;
  speaker-playback)
    collect "${speaker_collector}" before_speaker_route
    window "Play representative media through the tablet speakers and note audible left/right quality"
    collect "${speaker_collector}" after_speaker_route
    ;;
  speaker-audiotrack)
    log "The probe will play audible left, right, then both-channel tones unless overridden by the probe defaults."
    python3 "${speaker_audiotrack_probe}" --serial "${serial}" --artifact-dir "${artifact_dir}/speaker_audiotrack" --seconds "${window_seconds}" >"${artifact_dir}/speaker_audiotrack.stdout.txt" 2>&1
    ;;
  bluetooth-a2dp)
    collect "${bt_collector}" before_bluetooth_audio
    window "Pair/connect the headset if needed, play media over Bluetooth A2DP, and note audible quality/controls"
    collect "${bt_collector}" after_bluetooth_audio
    ;;
  media-codec)
    collect "${media_collector}" media_audio
    collect "${bt_collector}" bluetooth_audio
    ;;
  widevine-drm)
    collect "${drm_collector}" widevine_drm
    ;;
  mic-capture)
    collect "${speaker_collector}" before_mic_audio
    window "Record a short microphone sample and play it back audibly"
    collect "${speaker_collector}" after_mic_audio
    ;;
  awinic-readonly)
    collect "${speaker_collector}" awinic_speaker_route
    ;;
esac

log "complete"
printf '%s\n' "${artifact_dir}"
