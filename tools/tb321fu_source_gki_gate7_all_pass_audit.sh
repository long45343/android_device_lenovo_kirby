#!/usr/bin/env bash
set -euo pipefail

human_spot_check_artifact=""

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_gate7_all_pass_audit.sh [options]

Required:
  --human-spot-check-artifact DIR|FILE
      Human Gate 7 spot-check artifact directory, or human_spot_checks.env path.

Options:
  -h, --help
      Show this help.

This is an offline final-hardening auditor for the source-GKI Gate 7 human
spot-check artifact. It does not run adb, fastboot, builds, flashes, reboots,
dry-runs, Claude, or mutate the device.
EOF
}

while (($#)); do
  case "$1" in
    --human-spot-check-artifact)
      human_spot_check_artifact="$2"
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

if [[ -z "$human_spot_check_artifact" ]]; then
  echo "--human-spot-check-artifact is required" >&2
  usage >&2
  exit 2
fi

if [[ -d "$human_spot_check_artifact" ]]; then
  env_file="$human_spot_check_artifact/human_spot_checks.env"
  classification_file="$human_spot_check_artifact/classification.txt"
else
  env_file="$human_spot_check_artifact"
  classification_file="$(dirname "$human_spot_check_artifact")/classification.txt"
fi

if [[ ! -f "$env_file" ]]; then
  echo "missing Gate 7 env file: $env_file" >&2
  exit 2
fi

required_pass_keys=(
  camera
  speaker
  bluetooth
  bluetooth_hfp_voice_workflow
  usb
  usb_accessory_workflows
  usb_dac_audio_workflow
  usb_mouse_workflow
  usb_keyboard_workflow
  usb_storage_workflow
  folio
  location
  google_play
  prime_video
  drminfo
  observed_field_contracts_reviewed
  drminfo_observed_values_reviewed
  prime_observed_quality_reviewed
  google_play_observed_package_versions_reviewed
  location_observed_network_fused_reviewed
  power_observed_duration_cycle_reviewed
  practical_apps_observed_workflows_reviewed
  safe_path_observed_invariants_reviewed
)

required_observed_detail_keys=(
  camera_observed_detail
  speaker_observed_detail
  bluetooth_observed_detail
  usb_observed_detail
  folio_observed_detail
)

failures=0
passes=0

value_for_key() {
  local key="$1"
  sed -n "s/^${key}=//p" "$env_file" | tail -1
}

is_recorded_value() {
  local value="$1"
  [[ -n "$value" ]] &&
    [[ ! "$value" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]]
}

for key in "${required_pass_keys[@]}"; do
  value="$(value_for_key "$key")"
  if [[ "$value" == "pass" ]]; then
    printf '%s=pass\n' "$key"
    passes=$((passes + 1))
  else
    printf '%s=fail detail=%s\n' "$key" "${value:-missing}"
    failures=$((failures + 1))
  fi
done

for key in "${required_observed_detail_keys[@]}"; do
  value="$(value_for_key "$key")"
  if is_recorded_value "$value"; then
    printf '%s=%s\n' "$key" "$value"
    passes=$((passes + 1))
  else
    printf '%s=fail detail=%s\n' "$key" "${value:-missing}"
    failures=$((failures + 1))
  fi
done

if [[ -f "$classification_file" ]]; then
  classification="$(sed -n 's/^classification=//p' "$classification_file" | tail -1)"
  printf 'input_classification=%s\n' "${classification:-missing}"
  case "${classification}" in
    source_gki_human_spot_checks_no_regressions)
      printf 'input_classification_status=pass\n'
      ;;
    source_gki_human_spot_checks_pending)
      printf 'input_classification_status=fail_pending_rows\n'
      failures=$((failures + 1))
      ;;
    source_gki_human_spot_checks_blocked)
      printf 'input_classification_status=fail_blocked_rows\n'
      failures=$((failures + 1))
      ;;
    source_gki_human_spot_checks_incomplete)
      printf 'input_classification_status=fail_missing_rows\n'
      failures=$((failures + 1))
      ;;
    source_gki_human_spot_checks_regression)
      printf 'input_classification_status=fail_regression_rows\n'
      failures=$((failures + 1))
      ;;
    *)
      printf 'input_classification_status=fail_unknown_classification\n'
      failures=$((failures + 1))
      ;;
  esac
else
  printf 'input_classification=missing\n'
  printf 'input_classification_status=fail_missing_classification_file\n'
  failures=$((failures + 1))
fi

printf 'summary_passes=%s\n' "$passes"
printf 'summary_failures=%s\n' "$failures"
printf 'summary_pending=0\n'
if (( failures == 0 )); then
  printf 'closure_status=pass\n'
  printf 'all_pass=yes\n'
  printf 'classification=source_gki_gate7_all_pass_pass\n'
else
  printf 'closure_status=pending\n'
  printf 'all_pass=no\n'
  printf 'classification=source_gki_gate7_all_pass_fail\n'
  exit 1
fi
