#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_gpsless_location_failure_triage.sh --artifact-dir DIR [--output-dir DIR]

Classify an existing GPS-less network/fused location closure artifact. This
helper is offline/local only. It does not use adb, fastboot, launch apps,
collect logs, build, flash, reboot, wipe, change location settings, or mutate
device state.
USAGE
}

artifact_dir=""
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "${artifact_dir}" ]]; then
  echo "--artifact-dir is required" >&2
  usage >&2
  exit 2
fi

if [[ ! -d "${artifact_dir}" ]]; then
  echo "artifact directory missing: ${artifact_dir}" >&2
  exit 2
fi

if [[ -z "${output_dir}" ]]; then
  output_dir="${artifact_dir}/gpsless_location_failure_triage"
fi

mkdir -p "${output_dir}"

summary_file="${output_dir}/triage_summary.env"
focused_matches="${output_dir}/focused_matches.txt"
files_index="${output_dir}/artifact_files.tsv"

count_regex() {
  local regex="$1"
  grep -RInaE "${regex}" "${artifact_dir}" 2>/dev/null | wc -l | tr -d ' '
}

{
  printf 'path\tsize\n'
  find "${artifact_dir}" -maxdepth 5 -type f -printf '%p\t%s\n' 2>/dev/null | sort
} >"${files_index}"

{
  printf '## maps_ui_marker\n'
  grep -RInaE 'Google Maps|Maps|current.location|blue.*marker|marker|com\.google\.android\.apps\.maps|google_maps_current_marker_visible|google_maps_marker_observed' "${artifact_dir}" 2>/dev/null | head -n 240 || true
  printf '\n## network_fused_provider\n'
  grep -RInaE 'network provider|fused provider|network_provider|fused_provider|com\.google\.android\.gms|nlp|location provider|LocationManager|dumpsys location|passive|gps' "${artifact_dir}" 2>/dev/null | head -n 260 || true
  printf '\n## permissions_appops\n'
  grep -RInaE 'ACCESS_FINE_LOCATION|ACCESS_COARSE_LOCATION|COARSE_LOCATION|FINE_LOCATION|AppOps|appops|granted=true|permission|location_permission_state_observed' "${artifact_dir}" 2>/dev/null | head -n 240 || true
  printf '\n## gpsless_feature_boundary\n'
  grep -RInaE 'android\.hardware\.location\.gps|gps_satellite_fix_required|no_gps_feature_expected|gps_feature_absence_observed|has-feature|feature' "${artifact_dir}" 2>/dev/null | head -n 220 || true
  printf '\n## crash_or_regression\n'
  grep -RInaE 'FATAL EXCEPTION|AndroidRuntime|ANR|crash|has died|Force finishing|reboot|watchdog|regression|fail|failed' "${artifact_dir}" 2>/dev/null | head -n 220 || true
} >"${focused_matches}"

failure_marker_count="$(count_regex 'classification=.*(fail|fatal|invalid|blocked|refused|regression|nonzero)|status=.*fail|=fail|failed|not visible|missing|disabled')"
maps_count="$(count_regex 'Google Maps|Maps|current.location|blue.*marker|marker|com\.google\.android\.apps\.maps|google_maps_current_marker_visible|google_maps_marker_observed')"
network_count="$(count_regex 'network provider|network_provider|nlp|com\.google\.android\.gms.*location')"
fused_count="$(count_regex 'fused provider|fused_provider|fused')"
permission_count="$(count_regex 'ACCESS_FINE_LOCATION|ACCESS_COARSE_LOCATION|COARSE_LOCATION|FINE_LOCATION|AppOps|appops|granted=true|permission')"
gps_feature_count="$(count_regex 'android\.hardware\.location\.gps|gps_satellite_fix_required|no_gps_feature_expected|gps_feature_absence_observed|has-feature')"
crash_count="$(count_regex 'FATAL EXCEPTION|AndroidRuntime|ANR|crash|has died|Force finishing|reboot|watchdog')"

classification="gpsless_location_failure_triage_insufficient_signal"
primary_suspect="unknown"
next_action="collect_or_review_provider_state_and_human_maps_marker_observation"

if [[ "${crash_count}" != "0" ]]; then
  classification="gpsless_location_failure_triage_maps_or_location_crash"
  primary_suspect="maps_gms_or_location_service_crash"
  next_action="inspect_crash_stack_before_location_provider_or_permission_changes"
elif [[ "${maps_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="gpsless_location_failure_triage_maps_marker_not_visible"
  primary_suspect="maps_ui_or_location_fix_delivery"
  next_action="separate_maps_ui_permission_state_from_network_fused_provider_state"
elif [[ "${network_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="gpsless_location_failure_triage_network_provider"
  primary_suspect="network_location_provider_state"
  next_action="inspect_dumpsys_location_network_provider_and_gms_nlp_state"
elif [[ "${fused_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="gpsless_location_failure_triage_fused_provider"
  primary_suspect="fused_location_provider_state"
  next_action="inspect_fused_provider_state_and_google_play_services_location_binding"
elif [[ "${permission_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="gpsless_location_failure_triage_permission_or_appops"
  primary_suspect="maps_location_permission_or_appops"
  next_action="inspect_maps_permission_and_appops_before_provider_changes"
elif [[ "${gps_feature_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="gpsless_location_failure_triage_gpsless_feature_boundary"
  primary_suspect="gps_feature_expectation_mismatch"
  next_action="preserve_tb321fu_gpsless_boundary_and_do_not_require_gnss_fix"
elif [[ "${failure_marker_count}" == "0" ]]; then
  classification="gpsless_location_failure_triage_no_failure_marker_needs_human_review"
  primary_suspect="human_closure_template_pending"
  next_action="review_artifact_and_fill_maps_marker_provider_permission_no_gps_observed_fields"
fi

cat >"${summary_file}" <<EOF
timestamp=$(date -Is)
classification=${classification}
artifact_dir=${artifact_dir}
output_dir=${output_dir}
failure_marker_count=${failure_marker_count}
maps_marker_match_count=${maps_count}
network_provider_match_count=${network_count}
fused_provider_match_count=${fused_count}
permission_appops_match_count=${permission_count}
gps_feature_boundary_match_count=${gps_feature_count}
crash_anr_reboot_match_count=${crash_count}
primary_suspect=${primary_suspect}
focused_matches=${focused_matches}
artifact_files=${files_index}
next_action=${next_action}
device_operation=none
EOF

cat "${summary_file}"
