#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_final_closure_command_plan_reader.sh --summary FILE [--require-files] [--require-helpers] [--require-toolchain] [--require-local-ready] [--require-decision-logs] [--require-final-summary-pass] [--require-executed-complete] [--require-artifact-complete]
  tb321fu_final_closure_command_plan_reader.sh --artifact-dir DIR [--require-files] [--require-helpers] [--require-toolchain] [--require-local-ready] [--require-decision-logs] [--require-final-summary-pass] [--require-executed-complete] [--require-artifact-complete]

Read a local final-closure command-plan summary and print the command files and
saved-log pointers. This helper does not run adb, fastboot, packet generation,
transfer helpers, audits, summary readers, command plans, app launches, builds,
flashes, reboots, wipes, runtime validation, or device-state mutation.

With --require-files, exit 0 only when the final end-to-end command file and
packet-only command file both exist and are executable; otherwise exit 2 after
printing the summary.

With --require-helpers, exit 0 only when the requirement matrix helper and
matrix log pair reader referenced by the summary both exist and are executable;
otherwise exit 3 after printing the summary.

With --require-toolchain, exit 0 only when every local helper used by the final
closure command plan exists and is executable; otherwise exit 4 after printing
the summary.

With --require-local-ready, exit 0 only when both generated command files are
executable and the full local toolchain is present/executable; otherwise exit 5
after printing the summary.

With --require-decision-logs, exit 0 only when every path listed in
closure_decision_log_set exists as a local file; otherwise exit 6 after printing
the summary.

With --require-final-summary-pass, exit 0 only when the saved summary-reader log
reports final_closure_complete=yes and requirement_matrix_pair_ready=pass;
otherwise exit 7 after printing the summary.

With --require-executed-complete, exit 0 only when all decision logs exist and
the saved final summary passes; otherwise exit 8 after printing the summary.

With --require-artifact-complete, exit 0 only when the local command plan is
ready and the executed artifact is complete; otherwise exit 9 after printing the
summary.
USAGE
}

summary_file=""
require_files=0
require_helpers=0
require_toolchain=0
require_local_ready=0
require_decision_logs=0
require_final_summary_pass=0
require_executed_complete=0
require_artifact_complete=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --summary)
      summary_file="${2:?missing value for --summary}"
      shift 2
      ;;
    --artifact-dir)
      summary_file="${2:?missing value for --artifact-dir}/summary.txt"
      shift 2
      ;;
    --require-files)
      require_files=1
      shift
      ;;
    --require-helpers)
      require_helpers=1
      shift
      ;;
    --require-toolchain)
      require_toolchain=1
      shift
      ;;
    --require-local-ready)
      require_local_ready=1
      shift
      ;;
    --require-decision-logs)
      require_decision_logs=1
      shift
      ;;
    --require-final-summary-pass)
      require_final_summary_pass=1
      shift
      ;;
    --require-executed-complete)
      require_executed_complete=1
      shift
      ;;
    --require-artifact-complete)
      require_artifact_complete=1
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

if [[ -z "${summary_file}" ]]; then
  echo "--summary or --artifact-dir is required" >&2
  usage >&2
  exit 2
fi

if [[ ! -f "${summary_file}" ]]; then
  echo "summary file missing: ${summary_file}" >&2
  exit 2
fi

kv() {
  local key="$1"
  sed -n "s/^${key}=//p" "${summary_file}" | tail -n 1
}

file_status() {
  local path="$1"
  if [[ -z "${path}" ]]; then
    printf 'missing\n'
  elif [[ ! -f "${path}" ]]; then
    printf 'missing\n'
  elif [[ ! -x "${path}" ]]; then
    printf 'not_executable\n'
  else
    printf 'present_executable\n'
  fi
}

log_file_status() {
  local path="$1"
  if [[ -z "${path}" ]]; then
    printf 'not_supplied\n'
  elif [[ -f "${path}" ]]; then
    printf 'present\n'
  else
    printf 'missing\n'
  fi
}

kv_from_log() {
  local path="$1"
  local key="$2"
  if [[ -f "${path}" ]]; then
    sed -n "s/^${key}=//p" "${path}" | tail -n 1
  fi
}

classification="$(kv classification)"
artifact_dir="$(kv artifact_dir)"
commands="$(kv commands)"
packet_only_commands="$(kv packet_only_commands)"
commands_status="$(file_status "${commands}")"
packet_only_commands_status="$(file_status "${packet_only_commands}")"
command_files_ready="fail"
if [[ "${commands_status}" == "present_executable" ]] &&
   [[ "${packet_only_commands_status}" == "present_executable" ]]; then
  command_files_ready="pass"
fi
packet_generation_log="$(kv packet_generation_log)"
matrix_pretransfer_log="$(kv requirement_matrix_pretransfer_log)"
transfer_dry_run_log="$(kv transfer_dry_run_log)"
transfer_apply_log="$(kv transfer_apply_log)"
matrix_posttransfer_log="$(kv requirement_matrix_posttransfer_log)"
matrix_pair_reader_log="$(kv requirement_matrix_pair_reader_log)"
closure_audit_log="$(kv closure_audit_log)"
summary_reader_log="$(kv summary_reader_log)"
closure_decision_log_set="$(kv closure_decision_log_set)"
requirement_matrix_helper="$(kv requirement_matrix_helper)"
requirement_matrix_log_pair_reader="$(kv requirement_matrix_log_pair_reader)"
packet_generator_helper="$(kv packet_generator_helper)"
closure_packet_transfer_helper="$(kv closure_packet_transfer_helper)"
closure_audit_helper="$(kv closure_audit_helper)"
closure_summary_reader_helper="$(kv closure_summary_reader_helper)"
requirement_matrix_helper_status="$(file_status "${requirement_matrix_helper}")"
requirement_matrix_log_pair_reader_status="$(file_status "${requirement_matrix_log_pair_reader}")"
packet_generator_helper_status="$(file_status "${packet_generator_helper}")"
closure_packet_transfer_helper_status="$(file_status "${closure_packet_transfer_helper}")"
closure_audit_helper_status="$(file_status "${closure_audit_helper}")"
closure_summary_reader_helper_status="$(file_status "${closure_summary_reader_helper}")"
helper_files_ready="fail"
if [[ "${requirement_matrix_helper_status}" == "present_executable" ]] &&
   [[ "${requirement_matrix_log_pair_reader_status}" == "present_executable" ]]; then
  helper_files_ready="pass"
fi
toolchain_helpers_ready="fail"
if [[ "${packet_generator_helper_status}" == "present_executable" ]] &&
   [[ "${closure_packet_transfer_helper_status}" == "present_executable" ]] &&
   [[ "${closure_audit_helper_status}" == "present_executable" ]] &&
   [[ "${closure_summary_reader_helper_status}" == "present_executable" ]] &&
   [[ "${helper_files_ready}" == "pass" ]]; then
  toolchain_helpers_ready="pass"
fi
local_command_plan_ready="fail"
if [[ "${command_files_ready}" == "pass" ]] &&
   [[ "${toolchain_helpers_ready}" == "pass" ]]; then
  local_command_plan_ready="pass"
fi
decision_log_count=0
decision_log_missing_count=0
decision_logs_ready="fail"
if [[ -n "${closure_decision_log_set}" ]]; then
  IFS=',' read -r -a decision_logs <<< "${closure_decision_log_set}"
  decision_log_count="${#decision_logs[@]}"
  for decision_log in "${decision_logs[@]}"; do
    if [[ "$(log_file_status "${decision_log}")" != "present" ]]; then
      decision_log_missing_count=$((decision_log_missing_count + 1))
    fi
  done
  if [[ "${decision_log_missing_count}" == "0" ]]; then
    decision_logs_ready="pass"
  fi
fi
summary_log_status="$(log_file_status "${summary_reader_log}")"
summary_log_classification="$(kv_from_log "${summary_reader_log}" classification)"
summary_log_final_closure_complete="$(kv_from_log "${summary_reader_log}" final_closure_complete)"
summary_log_pending_count="$(kv_from_log "${summary_reader_log}" pending_count)"
summary_log_fail_count="$(kv_from_log "${summary_reader_log}" fail_count)"
summary_log_first_blocking_item="$(kv_from_log "${summary_reader_log}" first_blocking_item)"
summary_log_first_blocking_status="$(kv_from_log "${summary_reader_log}" first_blocking_status)"
summary_log_next_step="$(kv_from_log "${summary_reader_log}" next_step)"
summary_log_requirement_matrix_pair_ready="$(kv_from_log "${summary_reader_log}" requirement_matrix_pair_ready)"
final_summary_pass="fail"
if [[ "${summary_log_final_closure_complete}" == "yes" ]] &&
   [[ "${summary_log_requirement_matrix_pair_ready}" == "pass" ]]; then
  final_summary_pass="pass"
fi
executed_closure_artifact_complete="fail"
if [[ "${decision_logs_ready}" == "pass" ]] &&
   [[ "${final_summary_pass}" == "pass" ]]; then
  executed_closure_artifact_complete="pass"
fi
artifact_complete="fail"
if [[ "${local_command_plan_ready}" == "pass" ]] &&
   [[ "${executed_closure_artifact_complete}" == "pass" ]]; then
  artifact_complete="pass"
fi
artifact_completion_blocker="none"
artifact_completion_next_step="none_final_artifact_complete"
artifact_completion_next_command="none"
if [[ "${artifact_complete}" != "pass" ]]; then
  if [[ "${local_command_plan_ready}" != "pass" ]]; then
    artifact_completion_blocker="local_command_plan_ready"
    artifact_completion_next_step="run_recommended_pre_run_check_or_fix_command_files_and_toolchain_helpers"
    artifact_completion_next_command="$(kv recommended_pre_run_check)"
  elif [[ "${decision_logs_ready}" != "pass" ]]; then
    artifact_completion_blocker="decision_logs_ready"
    artifact_completion_next_step="run_recommended_failure_triage_check_and_open_missing_decision_logs"
    artifact_completion_next_command="$(kv recommended_failure_triage_check)"
  elif [[ "${final_summary_pass}" != "pass" ]]; then
    artifact_completion_blocker="final_summary_pass"
    artifact_completion_next_step="inspect_summary_log_fields_and_active_waitlist"
    artifact_completion_next_command="open_summary_reader_log:${summary_reader_log}"
  else
    artifact_completion_blocker="unknown"
    artifact_completion_next_step="inspect_command_plan_summary_and_saved_logs"
    artifact_completion_next_command="open_command_plan_summary:${summary_file}"
  fi
fi

printf 'summary_file=%s\n' "${summary_file}"
printf 'classification=%s\n' "${classification}"
printf 'artifact_dir=%s\n' "${artifact_dir}"
printf 'commands=%s\n' "${commands}"
printf 'commands_status=%s\n' "${commands_status}"
printf 'packet_only_commands=%s\n' "${packet_only_commands}"
printf 'packet_only_commands_status=%s\n' "${packet_only_commands_status}"
printf 'command_files_ready=%s\n' "${command_files_ready}"
printf 'helper_files_ready=%s\n' "${helper_files_ready}"
printf 'toolchain_helpers_ready=%s\n' "${toolchain_helpers_ready}"
printf 'local_command_plan_ready=%s\n' "${local_command_plan_ready}"
printf 'decision_log_count=%s\n' "${decision_log_count}"
printf 'decision_log_missing_count=%s\n' "${decision_log_missing_count}"
printf 'decision_logs_ready=%s\n' "${decision_logs_ready}"
printf 'final_summary_pass=%s\n' "${final_summary_pass}"
printf 'executed_closure_artifact_complete=%s\n' "${executed_closure_artifact_complete}"
printf 'artifact_complete=%s\n' "${artifact_complete}"
printf 'artifact_completion_blocker=%s\n' "${artifact_completion_blocker}"
printf 'artifact_completion_next_step=%s\n' "${artifact_completion_next_step}"
printf 'artifact_completion_next_command=%s\n' "${artifact_completion_next_command:-unknown}"
printf 'plan_scope=%s\n' "$(kv plan_scope)"
printf 'packet_only_alternative=%s\n' "$(kv packet_only_alternative)"
printf 'final_closure_complete_required=%s\n' "$(kv final_closure_complete_required)"
printf 'command_plan_reader_require_helpers_arg=%s\n' "$(kv command_plan_reader_require_helpers_arg)"
printf 'command_plan_reader_require_toolchain_arg=%s\n' "$(kv command_plan_reader_require_toolchain_arg)"
printf 'command_plan_reader_require_local_ready_arg=%s\n' "$(kv command_plan_reader_require_local_ready_arg)"
printf 'command_plan_reader_require_decision_logs_arg=%s\n' "$(kv command_plan_reader_require_decision_logs_arg)"
printf 'command_plan_reader_require_final_summary_pass_arg=%s\n' "$(kv command_plan_reader_require_final_summary_pass_arg)"
printf 'command_plan_reader_require_executed_complete_arg=%s\n' "$(kv command_plan_reader_require_executed_complete_arg)"
printf 'command_plan_reader_require_artifact_complete_arg=%s\n' "$(kv command_plan_reader_require_artifact_complete_arg)"
printf 'recommended_pre_run_check=%s\n' "$(kv recommended_pre_run_check)"
printf 'recommended_post_run_check=%s\n' "$(kv recommended_post_run_check)"
printf 'recommended_failure_triage_check=%s\n' "$(kv recommended_failure_triage_check)"
printf 'recommended_check_sequence=%s\n' "$(kv recommended_check_sequence)"
printf 'recommended_check_policy=%s\n' "$(kv recommended_check_policy)"
printf 'artifact_completion_fields=%s\n' "$(kv artifact_completion_fields)"
printf 'required_external_workflows=%s\n' "$(kv required_external_workflows)"
printf 'drminfo_required_observed_fields=%s\n' "$(kv drminfo_required_observed_fields)"
printf 'prime_streaming_required_observed_fields=%s\n' "$(kv prime_streaming_required_observed_fields)"
printf 'prime_download_required_observed_fields=%s\n' "$(kv prime_download_required_observed_fields)"
printf 'location_required_observed_fields=%s\n' "$(kv location_required_observed_fields)"
printf 'google_play_required_observed_fields=%s\n' "$(kv google_play_required_observed_fields)"
printf 'power_required_observed_fields=%s\n' "$(kv power_required_observed_fields)"
printf 'practical_apps_required_external_fields=%s\n' "$(kv practical_apps_required_external_fields)"
printf 'practical_apps_required_observed_fields=%s\n' "$(kv practical_apps_required_observed_fields)"
printf 'safe_path_required_observed_fields=%s\n' "$(kv safe_path_required_observed_fields)"
printf 'gate7_required_external_fields=%s\n' "$(kv gate7_required_external_fields)"
printf 'gate7_required_core_observed_fields=%s\n' "$(kv gate7_required_core_observed_fields)"
printf 'gate7_required_observed_contract_review_fields=%s\n' "$(kv gate7_required_observed_contract_review_fields)"
printf 'command_plan_reader_exit_code_map=%s\n' '2=require-files,3=require-helpers,4=require-toolchain,5=require-local-ready,6=require-decision-logs,7=require-final-summary-pass,8=require-executed-complete,9=require-artifact-complete'
printf 'packet_generator_helper=%s\n' "${packet_generator_helper}"
printf 'packet_generator_helper_status=%s\n' "${packet_generator_helper_status}"
printf 'closure_packet_transfer_helper=%s\n' "${closure_packet_transfer_helper}"
printf 'closure_packet_transfer_helper_status=%s\n' "${closure_packet_transfer_helper_status}"
printf 'closure_audit_helper=%s\n' "${closure_audit_helper}"
printf 'closure_audit_helper_status=%s\n' "${closure_audit_helper_status}"
printf 'closure_summary_reader_helper=%s\n' "${closure_summary_reader_helper}"
printf 'closure_summary_reader_helper_status=%s\n' "${closure_summary_reader_helper_status}"
printf 'requirement_matrix_helper=%s\n' "${requirement_matrix_helper}"
printf 'requirement_matrix_helper_status=%s\n' "${requirement_matrix_helper_status}"
printf 'requirement_matrix_packet_arg=%s\n' "$(kv requirement_matrix_packet_arg)"
printf 'requirement_matrix_require_present_arg=%s\n' "$(kv requirement_matrix_require_present_arg)"
printf 'requirement_matrix_require_schema_arg=%s\n' "$(kv requirement_matrix_require_schema_arg)"
printf 'requirement_matrix_require_packet_ready_arg=%s\n' "$(kv requirement_matrix_require_packet_ready_arg)"
printf 'requirement_matrix_status_fields=%s\n' "$(kv requirement_matrix_status_fields)"
printf 'requirement_matrix_pair_identity_fields=%s\n' "$(kv requirement_matrix_pair_identity_fields)"
printf 'requirement_matrix_log_pair=%s\n' "$(kv requirement_matrix_log_pair)"
printf 'requirement_matrix_log_pair_reader=%s\n' "${requirement_matrix_log_pair_reader}"
printf 'requirement_matrix_log_pair_reader_status=%s\n' "${requirement_matrix_log_pair_reader_status}"
printf 'requirement_matrix_log_pair_reader_require_ready_arg=%s\n' "$(kv requirement_matrix_log_pair_reader_require_ready_arg)"
printf 'toolchain_helper_set=%s\n' "$(kv toolchain_helper_set)"
printf 'summary_reader_matrix_pair_requirement=%s\n' "$(kv summary_reader_matrix_pair_requirement)"
printf 'command_plan_log_set=%s\n' "$(kv command_plan_log_set)"
printf 'closure_decision_log_set=%s\n' "${closure_decision_log_set}"
printf 'packet_generation_log=%s\n' "${packet_generation_log}"
printf 'packet_generation_log_status=%s\n' "$(file_status "${packet_generation_log}")"
printf 'requirement_matrix_pretransfer_log=%s\n' "${matrix_pretransfer_log}"
printf 'requirement_matrix_pretransfer_log_status=%s\n' "$(file_status "${matrix_pretransfer_log}")"
printf 'transfer_dry_run_log=%s\n' "${transfer_dry_run_log}"
printf 'transfer_dry_run_log_status=%s\n' "$(file_status "${transfer_dry_run_log}")"
printf 'transfer_apply_log=%s\n' "${transfer_apply_log}"
printf 'transfer_apply_log_status=%s\n' "$(file_status "${transfer_apply_log}")"
printf 'requirement_matrix_posttransfer_log=%s\n' "${matrix_posttransfer_log}"
printf 'requirement_matrix_posttransfer_log_status=%s\n' "$(file_status "${matrix_posttransfer_log}")"
printf 'requirement_matrix_pair_reader_log=%s\n' "${matrix_pair_reader_log}"
printf 'requirement_matrix_pair_reader_log_status=%s\n' "$(file_status "${matrix_pair_reader_log}")"
printf 'closure_audit_log=%s\n' "${closure_audit_log}"
printf 'closure_audit_log_status=%s\n' "$(file_status "${closure_audit_log}")"
printf 'summary_reader_log=%s\n' "${summary_reader_log}"
printf 'summary_reader_log_status=%s\n' "${summary_log_status}"
printf 'summary_log_classification=%s\n' "${summary_log_classification:-unknown}"
printf 'summary_log_final_closure_complete=%s\n' "${summary_log_final_closure_complete:-unknown}"
printf 'summary_log_pending_count=%s\n' "${summary_log_pending_count:-unknown}"
printf 'summary_log_fail_count=%s\n' "${summary_log_fail_count:-unknown}"
printf 'summary_log_first_blocking_item=%s\n' "${summary_log_first_blocking_item:-unknown}"
printf 'summary_log_first_blocking_status=%s\n' "${summary_log_first_blocking_status:-unknown}"
printf 'summary_log_next_step=%s\n' "${summary_log_next_step:-unknown}"
printf 'summary_log_requirement_matrix_pair_ready=%s\n' "${summary_log_requirement_matrix_pair_ready:-unknown}"
printf 'device_operation=none\n'

if [[ "${require_files}" == "1" && "${command_files_ready}" != "pass" ]]; then
  exit 2
fi

if [[ "${require_helpers}" == "1" && "${helper_files_ready}" != "pass" ]]; then
  exit 3
fi

if [[ "${require_toolchain}" == "1" && "${toolchain_helpers_ready}" != "pass" ]]; then
  exit 4
fi

if [[ "${require_local_ready}" == "1" && "${local_command_plan_ready}" != "pass" ]]; then
  exit 5
fi

if [[ "${require_decision_logs}" == "1" && "${decision_logs_ready}" != "pass" ]]; then
  exit 6
fi

if [[ "${require_final_summary_pass}" == "1" && "${final_summary_pass}" != "pass" ]]; then
  exit 7
fi

if [[ "${require_executed_complete}" == "1" && "${executed_closure_artifact_complete}" != "pass" ]]; then
  exit 8
fi

if [[ "${require_artifact_complete}" == "1" && "${artifact_complete}" != "pass" ]]; then
  exit 9
fi
