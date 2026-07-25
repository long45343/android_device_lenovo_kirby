#!/usr/bin/env bash
set -euo pipefail

artifact_dir=""
notes=""

declare -A status=(
  [camera]=""
  [camera_observed_detail]=""
  [speaker]=""
  [speaker_observed_detail]=""
  [bluetooth]=""
  [bluetooth_observed_detail]=""
  [bluetooth_hfp_voice_workflow]=""
  [usb]=""
  [usb_observed_detail]=""
  [usb_accessory_workflows]=""
  [usb_dac_audio_workflow]=""
  [usb_mouse_workflow]=""
  [usb_keyboard_workflow]=""
  [usb_storage_workflow]=""
  [folio]=""
  [folio_observed_detail]=""
  [location]=""
  [google_play]=""
  [prime_video]=""
  [drminfo]=""
  [observed_field_contracts_reviewed]=""
  [drminfo_observed_values_reviewed]=""
  [prime_observed_quality_reviewed]=""
  [google_play_observed_package_versions_reviewed]=""
  [location_observed_network_fused_reviewed]=""
  [power_observed_duration_cycle_reviewed]=""
  [practical_apps_observed_workflows_reviewed]=""
  [safe_path_observed_invariants_reviewed]=""
)

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_human_spot_check_report.sh [options]

Required unless generating an incomplete template:
  --camera STATUS
  --camera-observed-detail TEXT
  --speaker STATUS
  --speaker-observed-detail TEXT
  --bluetooth STATUS
  --bluetooth-observed-detail TEXT
  --bluetooth-hfp-voice STATUS
  --usb STATUS
  --usb-observed-detail TEXT
  --usb-accessory-workflows STATUS
  --usb-dac-audio STATUS
  --usb-mouse STATUS
  --usb-keyboard STATUS
  --usb-storage STATUS
  --folio STATUS
  --folio-observed-detail TEXT
  --location STATUS
  --google-play STATUS
  --prime-video STATUS
  --drminfo STATUS
  --observed-field-contracts-reviewed STATUS
  --drminfo-observed-values-reviewed STATUS
  --prime-observed-quality-reviewed STATUS
  --google-play-observed-package-versions-reviewed STATUS
  --location-observed-network-fused-reviewed STATUS
  --power-observed-duration-cycle-reviewed STATUS
  --practical-apps-observed-workflows-reviewed STATUS
  --safe-path-observed-invariants-reviewed STATUS

Options:
  --artifact-dir DIR    Output artifact directory.
  --notes TEXT          Free-form operator note.
  -h, --help            Show this help.

STATUS values:
  pass       Human confirmed no post-source-GKI regression.
  pending    Explicitly not tested or requires accessory/account/app state.
  blocked    Known blocker remains, not newly caused by source-GKI.
  fail       Human observed a post-source-GKI regression.

This tool creates an offline human spot-check artifact for the M8.553 Gate 7
acceptance step. It does not operate the device.
EOF
}

set_status() {
  local key="$1"
  local value="$2"
  if [[ "$key" == *_observed_detail ]]; then
    if [[ -z "$value" ]]; then
      echo "invalid empty observed detail for $key" >&2
      exit 2
    fi
    status["$key"]="$value"
    return
  fi
  case "$value" in
    pass|pending|blocked|fail)
      status["$key"]="$value"
      ;;
    *)
      echo "invalid status for $key: $value" >&2
      exit 2
      ;;
  esac
}

while (($#)); do
  case "$1" in
    --artifact-dir)
      artifact_dir="$2"
      shift 2
      ;;
    --notes)
      notes="$2"
      shift 2
      ;;
    --camera)
      set_status camera "$2"
      shift 2
      ;;
    --camera-observed-detail)
      set_status camera_observed_detail "$2"
      shift 2
      ;;
    --speaker)
      set_status speaker "$2"
      shift 2
      ;;
    --speaker-observed-detail)
      set_status speaker_observed_detail "$2"
      shift 2
      ;;
    --bluetooth)
      set_status bluetooth "$2"
      shift 2
      ;;
    --bluetooth-observed-detail)
      set_status bluetooth_observed_detail "$2"
      shift 2
      ;;
    --bluetooth-hfp-voice)
      set_status bluetooth_hfp_voice_workflow "$2"
      shift 2
      ;;
    --usb)
      set_status usb "$2"
      shift 2
      ;;
    --usb-observed-detail)
      set_status usb_observed_detail "$2"
      shift 2
      ;;
    --usb-accessory-workflows)
      set_status usb_accessory_workflows "$2"
      shift 2
      ;;
    --usb-dac-audio)
      set_status usb_dac_audio_workflow "$2"
      shift 2
      ;;
    --usb-mouse)
      set_status usb_mouse_workflow "$2"
      shift 2
      ;;
    --usb-keyboard)
      set_status usb_keyboard_workflow "$2"
      shift 2
      ;;
    --usb-storage)
      set_status usb_storage_workflow "$2"
      shift 2
      ;;
    --folio)
      set_status folio "$2"
      shift 2
      ;;
    --folio-observed-detail)
      set_status folio_observed_detail "$2"
      shift 2
      ;;
    --location)
      set_status location "$2"
      shift 2
      ;;
    --google-play)
      set_status google_play "$2"
      shift 2
      ;;
    --prime-video)
      set_status prime_video "$2"
      shift 2
      ;;
    --drminfo)
      set_status drminfo "$2"
      shift 2
      ;;
    --observed-field-contracts-reviewed)
      set_status observed_field_contracts_reviewed "$2"
      shift 2
      ;;
    --drminfo-observed-values-reviewed)
      set_status drminfo_observed_values_reviewed "$2"
      shift 2
      ;;
    --prime-observed-quality-reviewed)
      set_status prime_observed_quality_reviewed "$2"
      shift 2
      ;;
    --google-play-observed-package-versions-reviewed)
      set_status google_play_observed_package_versions_reviewed "$2"
      shift 2
      ;;
    --location-observed-network-fused-reviewed)
      set_status location_observed_network_fused_reviewed "$2"
      shift 2
      ;;
    --power-observed-duration-cycle-reviewed)
      set_status power_observed_duration_cycle_reviewed "$2"
      shift 2
      ;;
    --practical-apps-observed-workflows-reviewed)
      set_status practical_apps_observed_workflows_reviewed "$2"
      shift 2
      ;;
    --safe-path-observed-invariants-reviewed)
      set_status safe_path_observed_invariants_reviewed "$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/source_gki_human_spot_checks_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$artifact_dir"

missing=0
failures=0
pending=0
blocked=0
passes=0

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'notes=%s\n' "$notes"
  for key in camera camera_observed_detail speaker speaker_observed_detail bluetooth bluetooth_observed_detail bluetooth_hfp_voice_workflow usb usb_observed_detail usb_accessory_workflows usb_dac_audio_workflow usb_mouse_workflow usb_keyboard_workflow usb_storage_workflow folio folio_observed_detail location google_play prime_video drminfo observed_field_contracts_reviewed drminfo_observed_values_reviewed prime_observed_quality_reviewed google_play_observed_package_versions_reviewed location_observed_network_fused_reviewed power_observed_duration_cycle_reviewed practical_apps_observed_workflows_reviewed safe_path_observed_invariants_reviewed; do
    value="${status[$key]}"
    if [[ -z "$value" ]]; then
      value="missing"
      missing=$((missing + 1))
    fi
    printf '%s=%s\n' "$key" "$value"
    case "$value" in
      pass) passes=$((passes + 1)) ;;
      pending) pending=$((pending + 1)) ;;
      blocked) blocked=$((blocked + 1)) ;;
      fail) failures=$((failures + 1)) ;;
    esac
  done
} > "$artifact_dir/human_spot_checks.env"

{
  printf 'passes=%s\n' "$passes"
  printf 'pending=%s\n' "$pending"
  printf 'blocked=%s\n' "$blocked"
  printf 'failures=%s\n' "$failures"
  printf 'missing=%s\n' "$missing"
  if (( failures > 0 )); then
    printf 'classification=source_gki_human_spot_checks_regression\n'
  elif (( missing > 0 )); then
    printf 'classification=source_gki_human_spot_checks_incomplete\n'
  elif (( pending > 0 )); then
    printf 'classification=source_gki_human_spot_checks_pending\n'
  elif (( blocked > 0 )); then
    printf 'classification=source_gki_human_spot_checks_blocked\n'
  else
    printf 'classification=source_gki_human_spot_checks_no_regressions\n'
  fi
} > "$artifact_dir/classification.txt"

cat "$artifact_dir/classification.txt"
