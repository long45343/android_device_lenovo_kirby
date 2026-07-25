#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9010_session_review.sh --session-dir DIR [--output-dir DIR] [--require-ready]

Review a generated Prime M9.010 observation session after its copied review
envs have been edited. The helper runs the session readiness command first. If
readiness is not ready, it stops before import/transfer dry-run. If ready, it
runs the session import dry-run command and summarizes the generated Prime
evidence check plus packet transfer dry-run files.

This helper does not run adb, fastboot, launch apps, press keys, build, flash,
reboot, wipe data, write packet evidence, or run the final closure audit.

Options:
  --session-dir DIR     Observation session directory.
  --output-dir DIR      Default: DIR/session_review.
  --require-ready       Exit nonzero unless the review reaches import dry-run pass.
  -h, --help
USAGE
}

session_dir=""
output_dir=""
require_ready=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --session-dir)
      session_dir="${2:?missing value for --session-dir}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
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

fail() {
  echo "$*" >&2
  exit 2
}

[[ -n "${session_dir}" ]] || fail "--session-dir is required"
[[ -d "${session_dir}" ]] || fail "session dir missing: ${session_dir}"
[[ -n "${output_dir}" ]] || output_dir="${session_dir}/session_review"
mkdir -p "${output_dir}"

readiness_command="${session_dir}/readiness_check_command.sh"
import_command="${session_dir}/import_dry_run_command.sh"
transfer_guard="${session_dir}/transfer_write_command.sh"
streaming_env="${session_dir}/streaming_observation.review.env"
downloaded_env="${session_dir}/downloaded_observation.review.env"

[[ -x "${readiness_command}" ]] || fail "missing executable readiness command: ${readiness_command}"
[[ -x "${import_command}" ]] || fail "missing executable import dry-run command: ${import_command}"
[[ -x "${transfer_guard}" ]] || fail "missing executable transfer guard command: ${transfer_guard}"
[[ -f "${streaming_env}" ]] || fail "missing streaming review env: ${streaming_env}"
[[ -f "${downloaded_env}" ]] || fail "missing downloaded review env: ${downloaded_env}"

readiness_stdout="${output_dir}/readiness_stdout.txt"
readiness_stderr="${output_dir}/readiness_stderr.txt"
import_stdout="${output_dir}/import_dry_run_stdout.txt"
import_stderr="${output_dir}/import_dry_run_stderr.txt"
transfer_guard_stdout="${output_dir}/transfer_guard_stdout.txt"
transfer_guard_stderr="${output_dir}/transfer_guard_stderr.txt"
summary="${output_dir}/summary.env"

set +e
"${readiness_command}" >"${readiness_stdout}" 2>"${readiness_stderr}"
readiness_rc="$?"
set -e

get_key() {
  local file="$1"
  local key="$2"
  awk -F= -v key="${key}" '$1 == key { print substr($0, length(key) + 2); exit }' "${file}" 2>/dev/null || true
}

readiness_summary="${session_dir}/readiness_check/summary.env"
ready="$(get_key "${readiness_summary}" ready)"
readiness_classification="$(get_key "${readiness_summary}" classification)"
readiness_pending_count="$(get_key "${readiness_summary}" pending_count)"
readiness_fail_count="$(get_key "${readiness_summary}" fail_count)"
readiness_first_blocking="$(get_key "${readiness_summary}" first_blocking)"
[[ -n "${ready}" ]] || ready="unknown"
[[ -n "${readiness_classification}" ]] || readiness_classification="unknown"
[[ -n "${readiness_pending_count}" ]] || readiness_pending_count="unknown"
[[ -n "${readiness_fail_count}" ]] || readiness_fail_count="unknown"
[[ -n "${readiness_first_blocking}" ]] || readiness_first_blocking="unknown"

classification="prime_m9010_session_review_not_ready"
import_rc="not_run"
import_summary_path="${session_dir}/imported_envs/summary.txt"
prime_evidence_check="${session_dir}/imported_envs/prime_evidence_check.txt"
prime_transfer_dry_run="${session_dir}/imported_envs/prime_transfer_dry_run.txt"
import_classification="not_run"
transfer_status="not_run"
prime_evidence_line="not_run"
transfer_mode_line="not_run"
transfer_classification_line="not_run"

if [[ "${readiness_rc}" == "0" && "${ready}" == "yes" ]]; then
  set +e
  "${import_command}" >"${import_stdout}" 2>"${import_stderr}"
  import_rc="$?"
  set -e
  if [[ "${import_rc}" == "0" ]]; then
    import_classification="$(get_key "${import_summary_path}" classification)"
    transfer_status="$(get_key "${import_summary_path}" transfer_status)"
    if [[ -f "${prime_evidence_check}" ]]; then
      prime_evidence_line="$(grep -E 'classification=|pass_count=|pending_count=|fail_count=' "${prime_evidence_check}" | paste -sd ',' - || true)"
      [[ -n "${prime_evidence_line}" ]] || prime_evidence_line="present_no_summary_fields"
    else
      prime_evidence_line="missing"
    fi
    if [[ -f "${prime_transfer_dry_run}" ]]; then
      transfer_mode_line="$(grep -E '^mode=|^classification=|^dry_run=' "${prime_transfer_dry_run}" | paste -sd ',' - || true)"
      [[ -n "${transfer_mode_line}" ]] || transfer_mode_line="present_no_summary_fields"
      transfer_classification_line="$(grep -E '^classification=' "${prime_transfer_dry_run}" | tail -1 || true)"
      [[ -n "${transfer_classification_line}" ]] || transfer_classification_line="classification_missing"
    else
      transfer_mode_line="missing"
      transfer_classification_line="missing"
    fi
    if [[ "${import_classification}" == "prime_m9010_observation_import_pass" && \
          "${transfer_status}" == "dry_run_pass" && \
          "${prime_evidence_line}" != "missing" && \
          "${transfer_mode_line}" != "missing" ]]; then
      classification="prime_m9010_session_review_import_dry_run_pass"
    else
      classification="prime_m9010_session_review_import_dry_run_incomplete"
    fi
  else
    classification="prime_m9010_session_review_import_dry_run_fail"
  fi
fi

set +e
"${transfer_guard}" >"${transfer_guard_stdout}" 2>"${transfer_guard_stderr}"
transfer_guard_rc="$?"
set -e

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'session_dir=%s\n' "${session_dir}"
  printf 'output_dir=%s\n' "${output_dir}"
  printf 'require_ready=%s\n' "${require_ready}"
  printf 'streaming_env=%s\n' "${streaming_env}"
  printf 'downloaded_env=%s\n' "${downloaded_env}"
  printf 'readiness_rc=%s\n' "${readiness_rc}"
  printf 'readiness_ready=%s\n' "${ready}"
  printf 'readiness_classification=%s\n' "${readiness_classification}"
  printf 'readiness_pending_count=%s\n' "${readiness_pending_count}"
  printf 'readiness_fail_count=%s\n' "${readiness_fail_count}"
  printf 'readiness_first_blocking=%s\n' "${readiness_first_blocking}"
  printf 'readiness_stdout=%s\n' "${readiness_stdout}"
  printf 'readiness_stderr=%s\n' "${readiness_stderr}"
  printf 'import_rc=%s\n' "${import_rc}"
  printf 'import_summary=%s\n' "${import_summary_path}"
  printf 'import_classification=%s\n' "${import_classification}"
  printf 'prime_evidence_check=%s\n' "${prime_evidence_check}"
  printf 'prime_evidence_summary=%s\n' "${prime_evidence_line}"
  printf 'transfer_status=%s\n' "${transfer_status}"
  printf 'prime_transfer_dry_run=%s\n' "${prime_transfer_dry_run}"
  printf 'prime_transfer_summary=%s\n' "${transfer_mode_line}"
  printf 'prime_transfer_classification=%s\n' "${transfer_classification_line}"
  printf 'transfer_guard_rc=%s\n' "${transfer_guard_rc}"
  printf 'transfer_guard_stdout=%s\n' "${transfer_guard_stdout}"
  printf 'transfer_guard_stderr=%s\n' "${transfer_guard_stderr}"
  printf 'device_operation=none\n'
  printf 'adb_operation=none\n'
  printf 'fastboot_operation=none\n'
  printf 'build_operation=none\n'
  printf 'flash_operation=none\n'
  printf 'reboot_operation=none\n'
  printf 'packet_write=none\n'
} | tee "${summary}"

find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z | xargs -0 sha256sum >"${output_dir}/sha256.txt"

if [[ "${classification}" == "prime_m9010_session_review_import_dry_run_pass" ]]; then
  exit 0
fi
if (( require_ready )); then
  exit 10
fi
exit 0
