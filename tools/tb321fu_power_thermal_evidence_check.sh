#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_power_thermal_evidence_check.sh [options]

Options:
  --env FILE   Power/thermal human_closure_result.env.
  -h, --help   Show this help.

Default file is the clean M8.861 closure-packet power/thermal evidence template.

This checker validates pass-ready power/thermal/charging/suspend-resume evidence
values. It does not prove runtime behavior by itself; pair it with the
power/thermal wrapper artifact and human observation.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
env_file="${packet_dir}/power_thermal/human_closure_result.env"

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
    END { if (!found) exit 1 }
  ' "${file}" 2>/dev/null || true
}

is_yes() {
  case "$1" in
    yes|pass) return 0 ;;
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
  local key="$1" value="$2" expected="$3"
  fail_count=$((fail_count + 1))
  printf 'FAIL\tpower_thermal\t%s\tvalue=%s\texpected=%s\n' "${key}" "${value}" "${expected}"
}

record_pending() {
  local key="$1"
  pending_count=$((pending_count + 1))
  printf 'PENDING\tpower_thermal\t%s\n' "${key}"
}

require_value() {
  local key="$1" expected="$2" value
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
  local key="$1" value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if ! is_yes "${value}"; then
    record_fail "${key}" "${value}" "yes_or_pass"
  fi
}

require_observed() {
  local key="$1" value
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
  require_yes "baseline_snapshot_positive"
  require_observed "baseline_duration_observed"
  require_yes "thermal_watch_positive"
  require_observed "thermal_watch_duration_observed"
  require_observed "thermal_state_observed"
  require_yes "charging_observation_positive"
  require_observed "charging_duration_observed"
  require_observed "battery_delta_observed"
  require_yes "suspend_resume_positive"
  require_observed "suspend_resume_cycle_count_observed"
  require_yes "folio_repeated_close_open_positive"
  require_observed "folio_close_open_cycle_count_observed"
  require_yes "no_abnormal_heat"
  require_yes "no_unexpected_reboot"
  require_yes "no_static_or_blackout"
fi

classification="power_thermal_evidence_check_pass"
if ((fail_count > 0 || pending_count > 0)); then
  classification="power_thermal_evidence_check_fail"
fi

cat <<EOF_SUMMARY
classification=${classification}
env_file=${env_file}
fail_count=${fail_count}
pending_count=${pending_count}
power_thermal_artifact_required=power_thermal_session_artifact
packet_section=power_thermal
EOF_SUMMARY

if ((fail_count > 0 || pending_count > 0)); then
  exit 1
fi
