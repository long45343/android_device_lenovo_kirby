#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_app_matrix_lane.sh SCENARIO [options]

Scenarios:
  photos-baseline
      Collect Google Photos package, permission, process, media, and connectivity state.

  photos-launch
      Collect before/after snapshots around a human Google Photos launch.

  photos-permission
      Collect before/after snapshots around a human media-permission review.

  photos-sync
      Collect Google Photos account/sync evidence with redaction.

  photos-passive-watch
      Run the bounded passive Google Photos watch.

  drm-protected-playback
      Collect before/after DRM state around a human DRM-info or protected-playback check.

  representative-app-launch
      Collect before/after app compatibility state around a representative app launch.

  representative-app-network
      Collect before/after app compatibility state around representative network use.

  representative-app-media
      Collect before/after app compatibility state around representative media use.

  representative-app-background
      Collect before/after app compatibility state around background/notification-like use.

Options:
  --serial SERIAL              Device serial. Default: HA2C5K1V
  --artifact-root DIR          Artifact root. Default: TB321FU session files root
  --artifact-dir DIR           Exact artifact directory. Overrides --artifact-root
  --package PACKAGE            Optional package name for focused app compatibility collection
  --window-seconds N           Human operation window. Default: 30
  --watch-seconds N            Passive watch duration. Default: 300
  --watch-interval N           Passive watch interval. Default: 30
  -h, --help                   Show this help

Environment overrides:
  TB321FU_SERIAL
  TB321FU_ARTIFACT_ROOT
USAGE
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
photos_collector="${script_dir}/tb321fu_google_photos_collect.py"
sync_collector="${script_dir}/tb321fu_google_photos_sync_collect.py"
watch_collector="${script_dir}/tb321fu_google_photos_watch.py"
drm_collector="${script_dir}/tb321fu_widevine_drm_collect.py"
app_collector="${script_dir}/tb321fu_app_compat_collect.py"

serial="${TB321FU_SERIAL:-HA2C5K1V}"
artifact_root="${TB321FU_ARTIFACT_ROOT:-/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files}"
artifact_dir=""
package_name=""
window_seconds="30"
watch_seconds="300"
watch_interval="30"

if [[ $# -lt 1 ]]; then
  usage >&2
  exit 2
fi

scenario="$1"
shift

case "${scenario}" in
  photos-baseline|photos-launch|photos-permission|photos-sync|photos-passive-watch|drm-protected-playback|representative-app-launch|representative-app-network|representative-app-media|representative-app-background) ;;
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
    --package)
      package_name="${2:?missing value for --package}"
      shift 2
      ;;
    --window-seconds)
      window_seconds="${2:?missing value for --window-seconds}"
      shift 2
      ;;
    --watch-seconds)
      watch_seconds="${2:?missing value for --watch-seconds}"
      shift 2
      ;;
    --watch-interval)
      watch_interval="${2:?missing value for --watch-interval}"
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
  artifact_dir="${artifact_root}/app_matrix_${safe_scenario}_${stamp}"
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

collect_app() {
  local name="$1"
  local dir="${artifact_dir}/${name}"
  log "collect ${name} dir=${dir} package=${package_name:-'(not specified)'}"
  if [[ -n "${package_name}" ]]; then
    python3 "${app_collector}" --serial "${serial}" --artifact-dir "${dir}" --package "${package_name}" >"${artifact_dir}/${name}.stdout.txt" 2>&1
  else
    python3 "${app_collector}" --serial "${serial}" --artifact-dir "${dir}" >"${artifact_dir}/${name}.stdout.txt" 2>&1
  fi
}

log "TB321FU app matrix lane"
log "serial=${serial}"
log "scenario=${scenario}"
log "artifact_dir=${artifact_dir}"
log "package=${package_name:-'(not specified)'}"
log "window_seconds=${window_seconds}"

case "${scenario}" in
  photos-baseline)
    collect "${photos_collector}" photos_baseline
    ;;
  photos-launch)
    collect "${photos_collector}" before_photos
    window "Launch Google Photos, dismiss only expected prompts, and leave it foregrounded"
    collect "${photos_collector}" after_photos
    ;;
  photos-permission)
    collect "${photos_collector}" before_permissions
    window "Review or set Google Photos media permissions without changing unrelated app settings"
    collect "${photos_collector}" after_permissions
    ;;
  photos-sync)
    collect "${sync_collector}" photos_sync
    ;;
  photos-passive-watch)
    log "run passive watch duration=${watch_seconds}s interval=${watch_interval}s"
    python3 "${watch_collector}" \
      --serial "${serial}" \
      --artifact-dir "${artifact_dir}/photos_passive_watch" \
      --duration-seconds "${watch_seconds}" \
      --interval-seconds "${watch_interval}" \
      >"${artifact_dir}/photos_passive_watch.stdout.txt" 2>&1
    ;;
  drm-protected-playback)
    collect "${drm_collector}" before_drm
    window "Use an approved DRM-info app or protected-playback app; record DRM grade/security level and playback result without exposing account-sensitive content"
    collect "${drm_collector}" after_drm
    ;;
  representative-app-launch)
    collect_app before_app
    window "Launch the representative app, complete only non-sensitive prompts, and record visible launch result"
    collect_app after_app
    ;;
  representative-app-network)
    collect_app before_app_network
    window "Use a representative network feature in the app without entering account credentials or exposing account-sensitive content"
    collect_app after_app_network
    ;;
  representative-app-media)
    collect_app before_app_media
    window "Use representative app media playback/capture/viewing without paid-content or destructive media actions"
    collect_app after_app_media
    ;;
  representative-app-background)
    collect_app before_app_background
    window "Exercise representative background, resume, or notification-like behavior without dumping notification bodies"
    collect_app after_app_background
    ;;
esac

log "complete"
printf '%s\n' "${artifact_dir}"
