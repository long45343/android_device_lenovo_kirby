#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_closure_audit_summary_reader.sh --summary FILE [--matrix-pair-log FILE] [--require-matrix-pair-ready] [--require-complete]
  tb321fu_closure_audit_summary_reader.sh --audit-dir DIR [--matrix-pair-log FILE] [--require-matrix-pair-ready] [--require-complete]

Read a local post-source-GKI closure audit summary and print the completion
state plus the first blocking action. This helper does not run adb, fastboot,
audits, packet generation, transfer helpers, app launches, builds, flashes,
reboots, wipes, runtime validation, or device-state mutation.

With --require-complete, exit 0 only when final_closure_complete=yes; otherwise
exit 10 after printing the summary.

With --matrix-pair-log, also print the local pre/post requirement-matrix pair
guard log path, file status, and key readiness fields from that log.

With --require-matrix-pair-ready, exit 11 unless the supplied matrix pair log
reports matrix_log_pair_ready=pass. This is a local packet guard requirement,
not behavioral pass evidence.
USAGE
}

summary_file=""
matrix_pair_log=""
require_complete=0
require_matrix_pair_ready=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --summary)
      summary_file="${2:?missing value for --summary}"
      shift 2
      ;;
    --audit-dir)
      summary_file="${2:?missing value for --audit-dir}/summary.txt"
      shift 2
      ;;
    --matrix-pair-log)
      matrix_pair_log="${2:?missing value for --matrix-pair-log}"
      shift 2
      ;;
    --require-matrix-pair-ready)
      require_matrix_pair_ready=1
      shift
      ;;
    --require-complete)
      require_complete=1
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
  echo "--summary or --audit-dir is required" >&2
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
    printf 'not_supplied\n'
  elif [[ -f "${path}" ]]; then
    printf 'present\n'
  else
    printf 'missing\n'
  fi
}

matrix_kv() {
  local key="$1"
  if [[ -f "${matrix_pair_log}" ]]; then
    sed -n "s/^${key}=//p" "${matrix_pair_log}" | tail -n 1
  fi
}

classification="$(kv classification)"
final_closure_complete="$(kv final_closure_complete)"
pending_count="$(kv pending_count)"
fail_count="$(kv fail_count)"

if [[ -z "${final_closure_complete}" ]]; then
  final_closure_complete="unknown"
  if [[ "${classification}" == "post_source_gki_hardening_closure_pass" ]] &&
     [[ "${pending_count}" == "0" ]] &&
     [[ "${fail_count}" == "0" ]]; then
    final_closure_complete="yes"
  fi
fi

completion_condition="$(kv completion_condition)"
active_waitlist="$(kv active_waitlist)"
blocking_next_actions="$(kv blocking_next_actions)"
first_blocking_item="$(kv first_blocking_item)"
first_blocking_status="$(kv first_blocking_status)"
first_blocking_section="$(kv first_blocking_section)"
first_blocking_preferred_transfer="$(kv first_blocking_preferred_transfer)"
first_blocking_next_action="$(kv first_blocking_next_action)"
matrix_log_pair_ready="$(matrix_kv matrix_log_pair_ready)"
matrix_log_pair_same_packet_dir="$(matrix_kv matrix_log_pair_same_packet_dir)"
matrix_log_pair_same_schema="$(matrix_kv matrix_log_pair_same_schema)"
matrix_pre_packet_ready_status="$(matrix_kv pre_packet_ready_status)"
matrix_post_packet_ready_status="$(matrix_kv post_packet_ready_status)"
matrix_pre_first_blocking_item="$(matrix_kv pre_first_blocking_item)"
matrix_post_first_blocking_item="$(matrix_kv post_first_blocking_item)"
active_waitlist_value="${active_waitlist:-${blocking_next_actions:-unknown}}"
open_next_file="${active_waitlist_value}"
next_step="open_active_waitlist"
if [[ "${final_closure_complete}" == "yes" ]]; then
  open_next_file="none"
  next_step="none_final_closure_complete"
elif [[ -n "${first_blocking_item}" && "${first_blocking_item}" != "none" ]]; then
  next_step="resolve_first_blocking_item_then_open_active_waitlist"
fi

printf 'summary_file=%s\n' "${summary_file}"
printf 'classification=%s\n' "${classification:-unknown}"
printf 'final_closure_complete=%s\n' "${final_closure_complete}"
printf 'completion_required=final_closure_complete=yes\n'
printf 'completion_condition=%s\n' "${completion_condition:-classification=post_source_gki_hardening_closure_pass,pending_count=0,fail_count=0}"
printf 'pending_count=%s\n' "${pending_count:-unknown}"
printf 'fail_count=%s\n' "${fail_count:-unknown}"
printf 'active_waitlist=%s\n' "${active_waitlist_value}"
printf 'open_next_file=%s\n' "${open_next_file}"
printf 'next_step=%s\n' "${next_step}"
printf 'first_blocking_item=%s\n' "${first_blocking_item:-unknown}"
printf 'first_blocking_status=%s\n' "${first_blocking_status:-unknown}"
printf 'first_blocking_section=%s\n' "${first_blocking_section:-unknown}"
printf 'first_blocking_preferred_transfer=%s\n' "${first_blocking_preferred_transfer:-unknown}"
printf 'first_blocking_next_action=%s\n' "${first_blocking_next_action:-unknown}"
printf 'requirement_matrix_pair_reader_log=%s\n' "${matrix_pair_log:-<not-supplied>}"
printf 'requirement_matrix_pair_reader_log_status=%s\n' "$(file_status "${matrix_pair_log}")"
printf 'requirement_matrix_pair_ready=%s\n' "${matrix_log_pair_ready:-unknown}"
printf 'requirement_matrix_pair_same_packet_dir=%s\n' "${matrix_log_pair_same_packet_dir:-unknown}"
printf 'requirement_matrix_pair_same_schema=%s\n' "${matrix_log_pair_same_schema:-unknown}"
printf 'requirement_matrix_pre_packet_ready_status=%s\n' "${matrix_pre_packet_ready_status:-unknown}"
printf 'requirement_matrix_post_packet_ready_status=%s\n' "${matrix_post_packet_ready_status:-unknown}"
printf 'requirement_matrix_pre_first_blocking_item=%s\n' "${matrix_pre_first_blocking_item:-unknown}"
printf 'requirement_matrix_post_first_blocking_item=%s\n' "${matrix_post_first_blocking_item:-unknown}"
printf 'device_operation=none\n'

if [[ "${require_matrix_pair_ready}" == "1" && "${matrix_log_pair_ready:-}" != "pass" ]]; then
  exit 11
fi

if [[ "${require_complete}" == "1" && "${final_closure_complete}" != "yes" ]]; then
  exit 10
fi
