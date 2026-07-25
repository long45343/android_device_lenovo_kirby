#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_m9069_to_m9088_transition_runner.sh [options]

Options:
  --phase PHASE       status | preflash | flash | postflash | all-through-postflash.
                      Default: status.
  --plan-dir DIR      M9.090 transition plan dir.
  --output-dir DIR    write runner logs and summary to DIR.
  --allow-flash       required for phases that run the M9.088 flash step.
  -h, --help

Run the generated M9.090 transition command wrappers with a single host-side
entry point. The runner itself does not know how to flash; it only invokes the
reviewed plan command files and records their stdout/stderr/rc values. Phases
that include the device-mutating M9.088 flash step require --allow-flash.
USAGE
}

phase="status"
plan_dir="/mnt/ssd2/tb321fu_image_backups/m9090_m9069_to_m9088_transition_plan_20260718_064200"
output_dir=""
allow_flash=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --phase)
      phase="${2:?missing value for --phase}"
      shift 2
      ;;
    --plan-dir)
      plan_dir="${2:?missing value for --plan-dir}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --allow-flash)
      allow_flash=1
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

case "${phase}" in
  status|preflash|flash|postflash|all-through-postflash|all)
    ;;
  *)
    echo "unknown --phase: ${phase}" >&2
    usage >&2
    exit 2
    ;;
esac
[[ "${phase}" == "all" ]] && phase="all-through-postflash"

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9091_m9069_to_m9088_transition_runner_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${output_dir}"

cmd00="${plan_dir}/00_require_m9069_completed_pass_command.sh"
cmd01="${plan_dir}/01_post_soak_review_command.sh"
cmd02="${plan_dir}/02_freeze_m9069_artifact_manifest_command.sh"
cmd03="${plan_dir}/03_generate_prime_post_soak_closeout_plan_command.sh"
cmd04="${plan_dir}/04_flash_m9088_vendor_after_completed_pass_command.sh"
cmd05="${plan_dir}/05_m9088_present_fence_runtime_check_command.sh"

for command in "${cmd00}" "${cmd01}" "${cmd02}" "${cmd03}" "${cmd04}" "${cmd05}"; do
  [[ -x "${command}" ]] || {
    echo "missing executable plan command: ${command}" >&2
    exit 2
  }
done

steps_tsv="${output_dir}/steps.tsv"
summary="${output_dir}/summary.env"
printf 'step\tmutating\trc\tclassification\tstdout\tstderr\n' >"${steps_tsv}"

last_step="none"
last_rc="0"
last_classification="not_run"
ran_mutating_step=0
flash_step_requested=0

extract_classification() {
  local file="$1"
  awk -F= '$1 == "classification" { print substr($0, length("classification") + 2); found=1 } END { if (!found) exit 1 }' "${file}" 2>/dev/null | tail -n 1 || true
}

run_step() {
  local step="$1"
  local command="$2"
  local mutating="$3"
  local stdout="${output_dir}/${step}.stdout"
  local stderr="${output_dir}/${step}.stderr"
  local rc
  local classification

  last_step="${step}"
  if [[ "${mutating}" == "1" ]]; then
    flash_step_requested=1
    if [[ "${allow_flash}" != "1" ]]; then
      rc=20
      classification="skipped_flash_not_allowed"
      {
        printf 'step=%s\n' "${step}"
        printf 'classification=%s\n' "${classification}"
        printf 'reason=rerun_with_allow_flash_to_execute_this_phase\n'
        printf 'command=%s\n' "${command}"
      } >"${stdout}"
      : >"${stderr}"
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "${step}" "${mutating}" "${rc}" "${classification}" "${stdout}" "${stderr}" >>"${steps_tsv}"
      last_rc="${rc}"
      last_classification="${classification}"
      return 0
    fi
    ran_mutating_step=1
  fi

  set +e
  "${command}" >"${stdout}" 2>"${stderr}"
  rc="$?"
  set -e
  classification="$(extract_classification "${stdout}")"
  [[ -n "${classification}" ]] || classification="missing"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "${step}" "${mutating}" "${rc}" "${classification}" "${stdout}" "${stderr}" >>"${steps_tsv}"
  last_rc="${rc}"
  last_classification="${classification}"
}

write_summary() {
  local classification="$1"
  local exit_code="$2"
  {
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'classification=%s\n' "${classification}"
    printf 'phase=%s\n' "${phase}"
    printf 'output_dir=%s\n' "${output_dir}"
    printf 'plan_dir=%s\n' "${plan_dir}"
    printf 'allow_flash=%s\n' "${allow_flash}"
    printf 'flash_step_requested=%s\n' "${flash_step_requested}"
    printf 'ran_mutating_step=%s\n' "${ran_mutating_step}"
    printf 'last_step=%s\n' "${last_step}"
    printf 'last_rc=%s\n' "${last_rc}"
    printf 'last_step_classification=%s\n' "${last_classification}"
    printf 'steps_tsv=%s\n' "${steps_tsv}"
    printf 'status_command=%s\n' "${cmd00}"
    printf 'post_soak_review_command=%s\n' "${cmd01}"
    printf 'freeze_command=%s\n' "${cmd02}"
    printf 'closeout_plan_command=%s\n' "${cmd03}"
    printf 'flash_command=%s\n' "${cmd04}"
    printf 'postflash_check_command=%s\n' "${cmd05}"
    printf 'exit_code=%s\n' "${exit_code}"
  } | tee "${summary}"

  find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z |
    xargs -0 sha256sum >"${output_dir}/sha256.txt"
}

stop_if_nonzero() {
  local step="$1"
  if [[ "${last_rc}" != "0" ]]; then
    write_summary "m9069_to_m9088_transition_runner_stopped_${step}_rc_${last_rc}" "${last_rc}"
    exit "${last_rc}"
  fi
}

case "${phase}" in
  status)
    run_step "00_require_m9069_completed_pass" "${cmd00}" 0
    if [[ "${last_rc}" == "0" ]]; then
      write_summary "m9069_to_m9088_transition_status_completed_pass" 0
      exit 0
    fi
    if [[ "${last_rc}" == "10" ]]; then
      case "${last_classification}" in
        prime_m9053_normal_use_soak_status_running_ok|\
        prime_m9053_normal_use_soak_status_running_attention)
          write_summary "m9069_to_m9088_transition_status_waiting_for_completed_pass" 10
          ;;
        prime_m9053_normal_use_soak_status_completed_fail|\
        prime_m9053_normal_use_soak_status_completed_precursor)
          write_summary "m9069_to_m9088_transition_status_completed_nonpass" 10
          ;;
        *)
          write_summary "m9069_to_m9088_transition_status_not_completed_pass" 10
          ;;
      esac
      exit 10
    fi
    write_summary "m9069_to_m9088_transition_status_failed_rc_${last_rc}" "${last_rc}"
    exit "${last_rc}"
    ;;
  preflash)
    run_step "00_require_m9069_completed_pass" "${cmd00}" 0
    stop_if_nonzero "00_require_m9069_completed_pass"
    run_step "01_post_soak_review" "${cmd01}" 0
    stop_if_nonzero "01_post_soak_review"
    run_step "02_freeze_m9069_artifact_manifest" "${cmd02}" 0
    stop_if_nonzero "02_freeze_m9069_artifact_manifest"
    run_step "03_generate_prime_post_soak_closeout_plan" "${cmd03}" 0
    stop_if_nonzero "03_generate_prime_post_soak_closeout_plan"
    write_summary "m9069_to_m9088_transition_preflash_complete" 0
    ;;
  flash)
    run_step "04_flash_m9088_vendor_after_completed_pass" "${cmd04}" 1
    stop_if_nonzero "04_flash_m9088_vendor_after_completed_pass"
    write_summary "m9069_to_m9088_transition_flash_complete" 0
    ;;
  postflash)
    run_step "05_m9088_present_fence_runtime_check" "${cmd05}" 0
    stop_if_nonzero "05_m9088_present_fence_runtime_check"
    write_summary "m9069_to_m9088_transition_postflash_check_complete" 0
    ;;
  all-through-postflash)
    run_step "00_require_m9069_completed_pass" "${cmd00}" 0
    stop_if_nonzero "00_require_m9069_completed_pass"
    run_step "01_post_soak_review" "${cmd01}" 0
    stop_if_nonzero "01_post_soak_review"
    run_step "02_freeze_m9069_artifact_manifest" "${cmd02}" 0
    stop_if_nonzero "02_freeze_m9069_artifact_manifest"
    run_step "03_generate_prime_post_soak_closeout_plan" "${cmd03}" 0
    stop_if_nonzero "03_generate_prime_post_soak_closeout_plan"
    run_step "04_flash_m9088_vendor_after_completed_pass" "${cmd04}" 1
    stop_if_nonzero "04_flash_m9088_vendor_after_completed_pass"
    run_step "05_m9088_present_fence_runtime_check" "${cmd05}" 0
    stop_if_nonzero "05_m9088_present_fence_runtime_check"
    write_summary "m9069_to_m9088_transition_all_through_postflash_complete" 0
    ;;
esac
