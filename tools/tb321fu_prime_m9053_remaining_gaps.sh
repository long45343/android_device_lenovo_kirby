#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9053_remaining_gaps.sh [options]

Options:
  --artifact-dir DIR       Prime normal-use soak artifact.
  --packet-dir DIR         closure packet dir.
  --promotion-check DIR    promotion matrix check dir.
  --closure-audit DIR      latest closure audit dir.
  --output-dir DIR         write summary.env and TSVs to DIR.
  --offline                skip adb reads in the normal-use status helper.
  -h, --help

Summarize remaining Prime M9.053 closure and promotion gaps from local
artifacts. This is host-side/read-only except for writing --output-dir.
It does not launch apps, press keys, toggle root, reboot, flash, clear logcat,
change properties, or write closure-packet evidence.
USAGE
}

soak_artifact="/mnt/ssd2/tb321fu_image_backups/m9069_prime_m9053_normal_use_24h_soak_retry_20260718_050610"
packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8978_20260714_062800"
promotion_check_default="/mnt/ssd2/tb321fu_image_backups/m9067_prime_m9053_abr_transition_evidence_20260718_044802/promotion_matrix_check_machine_partial"
promotion_check="${promotion_check_default}"
promotion_check_explicit=0
closure_audit="/mnt/ssd2/tb321fu_image_backups/post_source_gki_hardening_closure_audit_m9013_current_packet_20260717_210156"
output_dir=""
offline=0
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
status_helper="${script_dir}/tb321fu_prime_m9053_normal_use_soak_status.sh"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir)
      soak_artifact="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --promotion-check)
      promotion_check="${2:?missing value for --promotion-check}"
      promotion_check_explicit=1
      shift 2
      ;;
    --closure-audit)
      closure_audit="${2:?missing value for --closure-audit}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --offline)
      offline=1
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

[[ -x "${status_helper}" ]] || {
  echo "missing status helper: ${status_helper}" >&2
  exit 2
}

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9072_prime_m9053_remaining_gaps_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${output_dir}"

summary="${output_dir}/summary.env"
promotion_blockers_tsv="${output_dir}/promotion_blockers.tsv"
closure_blockers_tsv="${output_dir}/closure_blockers.tsv"
prime_packet_pending_tsv="${output_dir}/prime_packet_pending.tsv"
status_env="${output_dir}/normal_use_status.env"

kv_value() {
  local file="$1"
  local key="$2"
  [[ -f "${file}" ]] || return 0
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

safe_count() {
  local file="$1"
  local pattern="$2"
  if [[ -f "${file}" ]]; then
    grep -E -c "${pattern}" "${file}" 2>/dev/null || true
  else
    printf '0\n'
  fi
}

tsv_label_count() {
  local file="$1"
  local label="$2"
  if [[ -f "${file}" ]]; then
    awk -F'\t' -v label="${label}" 'NR > 1 && $1 == label { c++ } END { print c + 0 }' "${file}"
  else
    printf '0\n'
  fi
}

status_args=(--artifact-dir "${soak_artifact}" --output "${status_env}")
if (( offline )); then
  status_args+=(--offline)
fi
"${status_helper}" "${status_args[@]}" >"${output_dir}/normal_use_status.stdout" 2>"${output_dir}/normal_use_status.stderr" || true

promotion_check_source="explicit"
if (( ! promotion_check_explicit )); then
  candidate_promotion_check="${soak_artifact}/promotion_matrix_check_normal_use_partial"
  if [[ -f "${candidate_promotion_check}/summary.env" &&
        -f "${candidate_promotion_check}/matrix.tsv" ]]; then
    promotion_check="${candidate_promotion_check}"
    promotion_check_source="soak_artifact"
  else
    promotion_check="${promotion_check_default}"
    promotion_check_source="fallback_m9067"
  fi
fi

promotion_matrix="${promotion_check}/matrix.tsv"
promotion_summary="${promotion_check}/summary.env"
if [[ -f "${promotion_matrix}" ]]; then
  awk -F'\t' 'NR == 1 || $3 == "pending" || $3 == "fail" { print }' \
    "${promotion_matrix}" >"${promotion_blockers_tsv}"
else
  printf 'field\tvalue\tstatus\tdetail\n' >"${promotion_blockers_tsv}"
  printf 'promotion_matrix\tmissing\tfail\t%s\n' "${promotion_matrix}" >>"${promotion_blockers_tsv}"
fi

blocking_next_actions="${closure_audit}/blocking_next_actions.tsv"
if [[ -f "${blocking_next_actions}" ]]; then
  awk -F'\t' '
    NR == 1 { print; next }
    $1 ~ /^prime_/ || $1 == "strict_gate7_all_pass" { print }
  ' "${blocking_next_actions}" >"${closure_blockers_tsv}"
else
  printf 'requirement\tstatus\tsection\tpreferred_transfer\tnext_action\n' >"${closure_blockers_tsv}"
  printf 'closure_audit\tmissing\t%s\tblocking_next_actions.tsv\tmissing\n' "${closure_audit}" >>"${closure_blockers_tsv}"
fi

{
  printf 'artifact\tfield\tvalue\n'
  for label in prime_streaming prime_downloaded; do
    env_file="${packet_dir}/${label}/human_playback_result.env"
    if [[ ! -f "${env_file}" ]]; then
      printf '%s\t_human_playback_result_env\tmissing\n' "${label}"
      continue
    fi
    awk -F= -v label="${label}" '
      $0 ~ /^[[:space:]]*#/ { next }
      NF >= 2 && ($2 == "pending" || $2 == "unknown") {
        print label "\t" $1 "\t" $2
      }
    ' "${env_file}"
  done
} >"${prime_packet_pending_tsv}"

normal_status_classification="$(kv_value "${status_env}" classification)"
normal_status_reason="$(kv_value "${status_env}" status_reason)"
normal_completed_present="$(kv_value "${status_env}" completed_summary_present)"
normal_completed_classification="$(kv_value "${status_env}" completed_classification)"
normal_elapsed="$(kv_value "${status_env}" timeline_last_elapsed_seconds)"
normal_logcat_cap_hit="$(kv_value "${status_env}" logcat_cap_hit)"
normal_player_foreground="$(kv_value "${status_env}" prime_player_foreground)"

promotion_classification="$(kv_value "${promotion_summary}" classification)"
promotion_pass_count="$(kv_value "${promotion_summary}" pass_count)"
promotion_pending_count="$(kv_value "${promotion_summary}" pending_count)"
promotion_fail_count="$(kv_value "${promotion_summary}" fail_count)"
promotion_first_blocking="$(kv_value "${promotion_summary}" first_blocking)"
promotion_blocker_count="$(awk -F'\t' 'NR > 1 && ($3 == "pending" || $3 == "fail") { c++ } END { print c + 0 }' "${promotion_blockers_tsv}")"
promotion_normal_use_pending_count="$(awk -F'\t' 'NR > 1 && $1 ~ /^normal_use_soak_/ && ($3 == "pending" || $3 == "fail") { c++ } END { print c + 0 }' "${promotion_blockers_tsv}")"
promotion_human_review_blocker_count="$(awk -F'\t' 'NR > 1 && ($1 ~ /human|black|noise|heat|security_mismatch/) && ($3 == "pending" || $3 == "fail") { c++ } END { print c + 0 }' "${promotion_blockers_tsv}")"

closure_summary="${closure_audit}/summary.txt"
closure_classification="$(kv_value "${closure_summary}" classification)"
closure_pending_count="$(kv_value "${closure_summary}" pending_count)"
closure_fail_count="$(kv_value "${closure_summary}" fail_count)"
closure_first_blocking="$(kv_value "${closure_summary}" first_blocking_item)"
closure_blocker_count="$(awk -F'\t' 'NR > 1 && ($2 == "pending" || $2 == "fail") { c++ } END { print c + 0 }' "${closure_blockers_tsv}")"
prime_packet_pending_count="$(awk -F'\t' 'NR > 1 { c++ } END { print c + 0 }' "${prime_packet_pending_tsv}")"
prime_streaming_pending_count="$(tsv_label_count "${prime_packet_pending_tsv}" prime_streaming)"
prime_downloaded_pending_count="$(tsv_label_count "${prime_packet_pending_tsv}" prime_downloaded)"

classification="prime_m9053_remaining_gaps_pending"
if [[ "${promotion_blocker_count}" == "0" &&
      "${closure_blocker_count}" == "0" &&
      "${prime_packet_pending_count}" == "0" ]]; then
  classification="prime_m9053_remaining_gaps_clear"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'output_dir=%s\n' "${output_dir}"
  printf 'soak_artifact=%s\n' "${soak_artifact}"
  printf 'packet_dir=%s\n' "${packet_dir}"
  printf 'promotion_check=%s\n' "${promotion_check}"
  printf 'promotion_check_source=%s\n' "${promotion_check_source}"
  printf 'promotion_check_explicit=%s\n' "${promotion_check_explicit}"
  printf 'closure_audit=%s\n' "${closure_audit}"
  printf 'offline=%s\n' "${offline}"
  printf 'normal_use_status_env=%s\n' "${status_env}"
  printf 'normal_use_status_classification=%s\n' "${normal_status_classification:-missing}"
  printf 'normal_use_status_reason=%s\n' "${normal_status_reason:-missing}"
  printf 'normal_use_completed_summary_present=%s\n' "${normal_completed_present:-missing}"
  printf 'normal_use_completed_classification=%s\n' "${normal_completed_classification:-missing}"
  printf 'normal_use_elapsed_seconds=%s\n' "${normal_elapsed:-missing}"
  printf 'normal_use_logcat_cap_hit=%s\n' "${normal_logcat_cap_hit:-missing}"
  printf 'normal_use_prime_player_foreground=%s\n' "${normal_player_foreground:-missing}"
  printf 'promotion_summary=%s\n' "${promotion_summary}"
  printf 'promotion_classification=%s\n' "${promotion_classification:-missing}"
  printf 'promotion_pass_count=%s\n' "${promotion_pass_count:-missing}"
  printf 'promotion_pending_count=%s\n' "${promotion_pending_count:-missing}"
  printf 'promotion_fail_count=%s\n' "${promotion_fail_count:-missing}"
  printf 'promotion_first_blocking=%s\n' "${promotion_first_blocking:-missing}"
  printf 'promotion_blocker_count=%s\n' "${promotion_blocker_count}"
  printf 'promotion_normal_use_pending_count=%s\n' "${promotion_normal_use_pending_count}"
  printf 'promotion_human_review_blocker_count=%s\n' "${promotion_human_review_blocker_count}"
  printf 'promotion_blockers_tsv=%s\n' "${promotion_blockers_tsv}"
  printf 'closure_summary=%s\n' "${closure_summary}"
  printf 'closure_classification=%s\n' "${closure_classification:-missing}"
  printf 'closure_pending_count=%s\n' "${closure_pending_count:-missing}"
  printf 'closure_fail_count=%s\n' "${closure_fail_count:-missing}"
  printf 'closure_first_blocking=%s\n' "${closure_first_blocking:-missing}"
  printf 'closure_blocker_count=%s\n' "${closure_blocker_count}"
  printf 'closure_blockers_tsv=%s\n' "${closure_blockers_tsv}"
  printf 'prime_packet_pending_tsv=%s\n' "${prime_packet_pending_tsv}"
  printf 'prime_packet_pending_count=%s\n' "${prime_packet_pending_count}"
  printf 'prime_streaming_pending_count=%s\n' "${prime_streaming_pending_count}"
  printf 'prime_downloaded_pending_count=%s\n' "${prime_downloaded_pending_count}"
  printf 'next_action_1=let_m9069_24h_soak_finish_then_run_require_completed_pass\n'
  printf 'next_action_2=collect_reviewed_current_m9053_streaming_and_downloaded_human_envs\n'
  printf 'next_action_3=after_prime_packet_pass_generate_strict_gate7_all_pass\n'
  printf 'device_operation=readonly_status_only\n'
  printf 'adb_input_operation=none\n'
  printf 'reboot_operation=none\n'
  printf 'flash_operation=none\n'
  printf 'packet_write=none\n'
  printf 'final_audit_operation=none\n'
} | tee "${summary}"

find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z |
  xargs -0 sha256sum >"${output_dir}/sha256.txt"

if [[ "${classification}" == "prime_m9053_remaining_gaps_clear" ]]; then
  exit 0
fi
exit 10
