#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_final_closure_matrix_log_pair_reader.sh --artifact-dir DIR [--require-ready]
  tb321fu_final_closure_matrix_log_pair_reader.sh --summary FILE [--require-ready]
  tb321fu_final_closure_matrix_log_pair_reader.sh --pre-log FILE --post-log FILE [--require-ready]

Read local pre-transfer and post-transfer final-closure requirement-matrix logs
and print their packet-ready summaries side by side. This helper does not run
adb, fastboot, packet generation, transfer helpers, audits, summary readers,
app launches, builds, flashes, reboots, wipes, runtime validation, or
device-state mutation.

With --require-ready, exit 0 only when both logs are present and both report
packet_ready_status=ready_for_value_validation, packet_schema_status=pass, and
missing_required_packet_env_count=0, and both logs refer to the same packet
directory and expected schema; otherwise exit 2 after printing the summary.
USAGE
}

summary_file=""
pre_log=""
post_log=""
require_ready=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir)
      summary_file="${2:?missing value for --artifact-dir}/summary.txt"
      shift 2
      ;;
    --summary)
      summary_file="${2:?missing value for --summary}"
      shift 2
      ;;
    --pre-log)
      pre_log="${2:?missing value for --pre-log}"
      shift 2
      ;;
    --post-log)
      post_log="${2:?missing value for --post-log}"
      shift 2
      ;;
    --require-ready)
      require_ready=1
      shift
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

kv_from_file() {
  local file="$1"
  local key="$2"
  if [[ -f "${file}" ]]; then
    sed -n "s/^${key}=//p" "${file}" | tail -n 1
  fi
}

file_status() {
  local path="$1"
  if [[ -z "${path}" ]]; then
    printf 'missing\n'
  elif [[ -f "${path}" ]]; then
    printf 'present\n'
  else
    printf 'missing\n'
  fi
}

if [[ -n "${summary_file}" ]]; then
  if [[ ! -f "${summary_file}" ]]; then
    echo "summary file missing: ${summary_file}" >&2
    exit 2
  fi
  [[ -n "${pre_log}" ]] || pre_log="$(kv_from_file "${summary_file}" requirement_matrix_pretransfer_log)"
  [[ -n "${post_log}" ]] || post_log="$(kv_from_file "${summary_file}" requirement_matrix_posttransfer_log)"
fi

if [[ -z "${pre_log}" || -z "${post_log}" ]]; then
  echo "--pre-log and --post-log, or --summary/--artifact-dir with matrix log fields, are required" >&2
  usage >&2
  exit 2
fi

pre_status="$(file_status "${pre_log}")"
post_status="$(file_status "${post_log}")"

pre_packet_ready="$(kv_from_file "${pre_log}" packet_ready_status)"
pre_packet_dir="$(kv_from_file "${pre_log}" packet_dir)"
pre_schema="$(kv_from_file "${pre_log}" packet_schema_status)"
pre_schema_value="$(kv_from_file "${pre_log}" packet_schema_value)"
pre_expected_schema="$(kv_from_file "${pre_log}" expected_closure_schema)"
pre_missing="$(kv_from_file "${pre_log}" missing_required_packet_env_count)"
pre_first_item="$(kv_from_file "${pre_log}" first_blocking_item)"
pre_first_status="$(kv_from_file "${pre_log}" first_blocking_status)"
pre_first_file="$(kv_from_file "${pre_log}" first_blocking_packet_file)"
pre_first_action="$(kv_from_file "${pre_log}" first_blocking_next_action)"

post_packet_ready="$(kv_from_file "${post_log}" packet_ready_status)"
post_packet_dir="$(kv_from_file "${post_log}" packet_dir)"
post_schema="$(kv_from_file "${post_log}" packet_schema_status)"
post_schema_value="$(kv_from_file "${post_log}" packet_schema_value)"
post_expected_schema="$(kv_from_file "${post_log}" expected_closure_schema)"
post_missing="$(kv_from_file "${post_log}" missing_required_packet_env_count)"
post_first_item="$(kv_from_file "${post_log}" first_blocking_item)"
post_first_status="$(kv_from_file "${post_log}" first_blocking_status)"
post_first_file="$(kv_from_file "${post_log}" first_blocking_packet_file)"
post_first_action="$(kv_from_file "${post_log}" first_blocking_next_action)"

ready="fail"
same_packet_dir="fail"
same_schema="fail"
if [[ -n "${pre_packet_dir}" &&
   "${pre_packet_dir}" == "${post_packet_dir}" ]]; then
  same_packet_dir="pass"
fi
if [[ -n "${pre_expected_schema}" &&
   "${pre_expected_schema}" == "${post_expected_schema}" &&
   "${pre_schema_value}" == "${post_schema_value}" ]]; then
  same_schema="pass"
fi
if [[ "${pre_status}" == "present" ]] &&
   [[ "${post_status}" == "present" ]] &&
   [[ "${same_packet_dir}" == "pass" ]] &&
   [[ "${same_schema}" == "pass" ]] &&
   [[ "${pre_packet_ready}" == "ready_for_value_validation" ]] &&
   [[ "${post_packet_ready}" == "ready_for_value_validation" ]] &&
   [[ "${pre_schema}" == "pass" ]] &&
   [[ "${post_schema}" == "pass" ]] &&
   [[ "${pre_missing}" == "0" ]] &&
   [[ "${post_missing}" == "0" ]]; then
  ready="pass"
fi

printf 'summary_file=%s\n' "${summary_file:-<not-supplied>}"
printf 'pre_log=%s\n' "${pre_log}"
printf 'pre_log_status=%s\n' "${pre_status}"
printf 'pre_packet_dir=%s\n' "${pre_packet_dir:-unknown}"
printf 'pre_packet_ready_status=%s\n' "${pre_packet_ready:-unknown}"
printf 'pre_packet_schema_status=%s\n' "${pre_schema:-unknown}"
printf 'pre_packet_schema_value=%s\n' "${pre_schema_value:-unknown}"
printf 'pre_expected_closure_schema=%s\n' "${pre_expected_schema:-unknown}"
printf 'pre_missing_required_packet_env_count=%s\n' "${pre_missing:-unknown}"
printf 'pre_first_blocking_item=%s\n' "${pre_first_item:-unknown}"
printf 'pre_first_blocking_status=%s\n' "${pre_first_status:-unknown}"
printf 'pre_first_blocking_packet_file=%s\n' "${pre_first_file:-unknown}"
printf 'pre_first_blocking_next_action=%s\n' "${pre_first_action:-unknown}"
printf 'post_log=%s\n' "${post_log}"
printf 'post_log_status=%s\n' "${post_status}"
printf 'post_packet_dir=%s\n' "${post_packet_dir:-unknown}"
printf 'post_packet_ready_status=%s\n' "${post_packet_ready:-unknown}"
printf 'post_packet_schema_status=%s\n' "${post_schema:-unknown}"
printf 'post_packet_schema_value=%s\n' "${post_schema_value:-unknown}"
printf 'post_expected_closure_schema=%s\n' "${post_expected_schema:-unknown}"
printf 'post_missing_required_packet_env_count=%s\n' "${post_missing:-unknown}"
printf 'post_first_blocking_item=%s\n' "${post_first_item:-unknown}"
printf 'post_first_blocking_status=%s\n' "${post_first_status:-unknown}"
printf 'post_first_blocking_packet_file=%s\n' "${post_first_file:-unknown}"
printf 'post_first_blocking_next_action=%s\n' "${post_first_action:-unknown}"
printf 'matrix_log_pair_same_packet_dir=%s\n' "${same_packet_dir}"
printf 'matrix_log_pair_same_schema=%s\n' "${same_schema}"
printf 'matrix_log_pair_ready=%s\n' "${ready}"
printf 'completion_boundary=local_matrix_logs_only_not_behavioral_pass\n'
printf 'device_operation=none\n'

if [[ "${require_ready}" == "1" && "${ready}" != "pass" ]]; then
  exit 2
fi
