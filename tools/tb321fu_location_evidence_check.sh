#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_location_evidence_check.sh [options]

Options:
  --env FILE   GPS-less location human_location_closure_result.env.
  -h, --help   Show this help.

Default file is the clean M8.861 closure-packet location evidence template.

This checker validates pass-ready GPS-less network/fused location evidence
values for TB321FU. It does not prove UI state by itself; pair it with the
location closure-plan artifact and human Google Maps/current-marker observation.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
env_file="${packet_dir}/location/human_location_closure_result.env"

while (($#)); do
  case "$1" in
    --env)
      env_file="${2:?missing --env value}"
      shift 2
      ;;
    -h|--help)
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

get_value() {
  local file="$1"
  local key="$2"
  awk -F= -v key="${key}" '
    $0 ~ /^[[:space:]]*#/ { next }
    $1 == key {
      sub(/^[^=]*=/, "")
      print
      found=1
      exit
    }
    END {
      if (!found) {
        exit 1
      }
    }
  ' "${file}" 2>/dev/null || true
}

is_yes() {
  case "$1" in
    yes|pass) return 0 ;;
    *) return 1 ;;
  esac
}

is_noish() {
  case "$1" in
    no|false|0|not_applicable) return 0 ;;
    *) return 1 ;;
  esac
}

is_observed() {
  case "$1" in
    ""|pending|not_applicable) return 1 ;;
    *) return 0 ;;
  esac
}

fail_count=0
pending_count=0

record_fail() {
  local key="$1"
  local value="$2"
  local expected="$3"
  fail_count=$((fail_count + 1))
  printf 'FAIL\tlocation\t%s\tvalue=%s\texpected=%s\n' "${key}" "${value}" "${expected}"
}

record_pending() {
  local key="$1"
  pending_count=$((pending_count + 1))
  printf 'PENDING\tlocation\t%s\n' "${key}"
}

require_value() {
  local key="$1"
  local expected="$2"
  local value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if [[ "${value}" != "${expected}" ]]; then
    record_fail "${key}" "${value}" "${expected}"
  fi
}

require_yes() {
  local key="$1"
  local value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if ! is_yes "${value}"; then
    record_fail "${key}" "${value}" "yes_or_pass"
  fi
}

require_noish() {
  local key="$1"
  local value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if ! is_noish "${value}"; then
    record_fail "${key}" "${value}" "no_false_0_or_not_applicable"
  fi
}

require_observed() {
  local key="$1"
  local value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if ! is_observed "${value}"; then
    record_fail "${key}" "${value}" "observed_non_empty_value"
  fi
}

if [[ ! -f "${env_file}" ]]; then
  record_fail "file" "${env_file}" "existing_env_file"
else
  require_value "closure_status" "pass"
  require_value "location_target" "gpsless_network_fused"
  require_yes "source_gki_recheck_positive"
  require_yes "google_maps_current_marker_visible"
  require_observed "google_maps_marker_observed"
  require_yes "network_provider_positive"
  require_observed "network_provider_state_observed"
  require_yes "fused_provider_positive"
  require_observed "fused_provider_state_observed"
  require_noish "gps_satellite_fix_required"
  require_yes "no_gps_feature_expected"
  require_observed "gps_feature_absence_observed"
  require_observed "location_permission_state_observed"
  require_yes "no_location_regression"
fi

classification="location_evidence_check_pass"
if ((fail_count > 0 || pending_count > 0)); then
  classification="location_evidence_check_fail"
fi

cat <<EOF_SUMMARY
classification=${classification}
env_file=${env_file}
fail_count=${fail_count}
pending_count=${pending_count}
closure_plan_artifact_required=gpsless_location_closure_plan_artifact
packet_section=location
EOF_SUMMARY

if ((fail_count > 0 || pending_count > 0)); then
  exit 1
fi
