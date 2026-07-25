#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_prime_m9010_promotion_matrix.sh --write-template FILE [--overwrite]
  tb321fu_prime_m9010_promotion_matrix.sh --result FILE --output-dir DIR [options]

Check the Prime promotion matrix described by the M9.010/M9.053/M9.088 runtime
contract.
This is separate from closure-packet syntax. It does not transfer evidence,
run adb/fastboot, launch apps, build, flash, reboot, wipe data, or run the
final closure audit.

Options:
  --write-template FILE     Write a reviewed-result template and exit.
  --result FILE             Reviewed promotion matrix env to check.
  --output-dir DIR          Directory for summary.env and matrix.tsv.
  --require-pass            Exit 10 unless the matrix is pass-ready.
  --allow-synthetic-fixture Only for tooling smoke fixtures.
  --overwrite               Allow replacing --write-template destination.
  -h, --help
EOF
}

template_file=""
result_file=""
output_dir=""
require_pass=0
allow_synthetic_fixture=0
overwrite=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --write-template)
      template_file="${2:?missing value for --write-template}"
      shift 2
      ;;
    --result)
      result_file="${2:?missing value for --result}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --require-pass)
      require_pass=1
      shift
      ;;
    --allow-synthetic-fixture)
      allow_synthetic_fixture=1
      shift
      ;;
    --overwrite)
      overwrite=1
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

if [[ -n "${template_file}" && -n "${result_file}" ]]; then
  fail "choose either --write-template or --result, not both"
fi
if [[ -z "${template_file}" && -z "${result_file}" ]]; then
  fail "one of --write-template or --result is required"
fi

write_template() {
  local path="$1"
  if [[ -e "${path}" && "${overwrite}" -ne 1 ]]; then
    fail "template exists; use --overwrite: ${path}"
  fi
  mkdir -p "$(dirname "${path}")"
  cat >"${path}" <<'EOF'
# Prime M9.053/M9.088 promotion matrix result.
# Replace every pending value after real current protected-playback testing.
# Values must be single shell/env-safe tokens: letters, numbers, . _ : @ % + = , / -
# Do not use spaces.

active_runtime_observed=M9.053_protected_rgb_gpu_target_suppression_vendor_a_source_gki_nonroot
adb_root_state_at_promotion=disabled

ordinary_varied_wake_count=pending
ordinary_varied_wake_failures_seen=pending
abr_cdn_transition_observed=pending
abr_cdn_transition_failure_seen=pending
ten_minute_stream_observed=pending
ten_minute_stream_failure_seen=pending
exact_streaming_reproducer_rerun_observed=pending
exact_streaming_reproducer_failure_seen=pending
exact_downloaded_reproducer_rerun_observed=pending
exact_downloaded_reproducer_failure_seen=pending
matched_back_exit_observed=pending
matched_back_exit_failure_seen=pending
wake_latency_human_ok=pending
normal_use_soak_hours_observed=pending
normal_use_soak_failure_seen=pending

reset_or_hang_seen=pending
guard_overrun_seen=pending
security_mismatch_backstop_seen=pending
wake_blackout_over_0_5s_seen=pending
black_screen_seen=pending
noise_or_static_seen=pending
hang_or_reboot_seen=pending
abnormal_heat_seen=pending

streaming_exact_runtime_artifact=/mnt/ssd2/tb321fu_image_backups/m9053_prime_canonical_runtime_contract_retry_20260718_030136/runtime_fields_m9053.env
downloaded_exact_runtime_artifact=/mnt/ssd2/tb321fu_image_backups/m9057_prime_m9053_downloaded_runtime_calibrated_from_launch_20260718_032256/runtime_fields_downloaded_m9053.env
streaming_ten_minute_runtime_artifact=pending
downloaded_ten_minute_runtime_artifact=pending
human_notes=reviewed_real_prime_m9053_promotion_matrix
EOF
  printf 'template=%s\n' "${path}"
  printf 'device_operation=none\n'
  printf 'packet_write=none\n'
}

if [[ -n "${template_file}" ]]; then
  write_template "${template_file}"
  exit 0
fi

[[ -n "${output_dir}" ]] || fail "--output-dir is required with --result"
[[ -f "${result_file}" ]] || fail "result file missing: ${result_file}"
bash -n "${result_file}" >/dev/null ||
  fail "result env is not shell-parseable: ${result_file}"
mkdir -p "${output_dir}"

get_value() {
  local key="$1"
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
  ' "${result_file}" 2>/dev/null || true
}

is_unresolved() {
  case "$1" in
    ""|pending|unknown|UNKNOWN|Unknown|tbd|TBD|null|NULL|none|None)
      return 0
      ;;
  esac
  return 1
}

is_token_safe() {
  [[ "$1" =~ ^[A-Za-z0-9._:@%+=,/-]+$ ]]
}

rows="$(mktemp)"
cleanup() {
  rm -f "${rows}"
}
trap cleanup EXIT

append_row() {
  local key="$1"
  local value="$2"
  local status="$3"
  local detail="$4"
  printf '%s\t%s\t%s\t%s\n' "${key}" "${value:-<missing>}" "${status}" "${detail}" >>"${rows}"
}

check_sane_token() {
  local key="$1"
  local value="$2"
  if is_unresolved "${value}"; then
    append_row "${key}" "${value}" "pending" "replace_with_reviewed_current_value"
    return 1
  fi
  if (( ! allow_synthetic_fixture )) &&
     [[ "${value,,}" == *synthetic* || "${value,,}" == *fixture* ]]; then
    append_row "${key}" "${value}" "fail" "synthetic_or_fixture_value_refused"
    return 1
  fi
  if ! is_token_safe "${value}"; then
    append_row "${key}" "${value}" "fail" "value_is_not_shell_env_safe_token"
    return 1
  fi
  return 0
}

check_exact() {
  local key="$1"
  local expected="$2"
  local value
  value="$(get_value "${key}")"
  if ! check_sane_token "${key}" "${value}"; then
    return
  fi
  if [[ "${value}" != "${expected}" ]]; then
    append_row "${key}" "${value}" "fail" "expected_${expected}"
    return
  fi
  append_row "${key}" "${value}" "pass" "reviewed"
}

check_min_number() {
  local key="$1"
  local minimum="$2"
  local value
  value="$(get_value "${key}")"
  if ! check_sane_token "${key}" "${value}"; then
    return
  fi
  if ! [[ "${value}" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    append_row "${key}" "${value}" "fail" "expected_numeric_min_${minimum}"
    return
  fi
  if ! awk -v value="${value}" -v minimum="${minimum}" 'BEGIN { exit !(value + 0 >= minimum + 0) }'; then
    append_row "${key}" "${value}" "fail" "expected_min_${minimum}"
    return
  fi
  append_row "${key}" "${value}" "pass" "reviewed"
}

check_optional_token() {
  local key="$1"
  local value
  value="$(get_value "${key}")"
  [[ -z "${value}" ]] && return
  if ! check_sane_token "${key}" "${value}"; then
    return
  fi
  append_row "${key}" "${value}" "pass" "optional_reviewed"
}

check_active_runtime() {
  local key="active_runtime_observed"
  local value
  value="$(get_value "${key}")"
  if ! check_sane_token "${key}" "${value}"; then
    return
  fi
  case "${value}" in
    M9.010_poweron_commit_admission_vendor_a_source_gki_nonroot|\
    M9.042_secure_video_exempt_poweron_commit_admission_vendor_a_source_gki_nonroot|\
    M9.053_protected_rgb_gpu_target_suppression_vendor_a_source_gki_nonroot|\
    M9.088_present_fence_unreliable_vendor_a_source_gki_nonroot)
      append_row "${key}" "${value}" "pass" "reviewed_supported_runtime"
      ;;
    *)
      append_row "${key}" "${value}" "fail" "expected_supported_prime_runtime"
      ;;
  esac
}

check_active_runtime
check_exact adb_root_state_at_promotion disabled
check_min_number ordinary_varied_wake_count 5
check_exact ordinary_varied_wake_failures_seen no
check_exact abr_cdn_transition_observed yes
check_exact abr_cdn_transition_failure_seen no
check_exact ten_minute_stream_observed yes
check_exact ten_minute_stream_failure_seen no
check_exact exact_streaming_reproducer_rerun_observed yes
check_exact exact_streaming_reproducer_failure_seen no
check_exact exact_downloaded_reproducer_rerun_observed yes
check_exact exact_downloaded_reproducer_failure_seen no
check_exact matched_back_exit_observed yes
check_exact matched_back_exit_failure_seen no
check_exact wake_latency_human_ok yes
check_min_number normal_use_soak_hours_observed 24
check_exact normal_use_soak_failure_seen no
check_exact reset_or_hang_seen no
check_exact guard_overrun_seen no
check_exact security_mismatch_backstop_seen no
check_exact wake_blackout_over_0_5s_seen no
check_exact black_screen_seen no
check_exact noise_or_static_seen no
check_exact hang_or_reboot_seen no
check_exact abnormal_heat_seen no
check_optional_token streaming_exact_runtime_artifact
check_optional_token downloaded_exact_runtime_artifact
check_optional_token streaming_ten_minute_runtime_artifact
check_optional_token downloaded_ten_minute_runtime_artifact
check_optional_token human_notes

pass_count="$(awk -F'\t' '$3 == "pass" { c++ } END { print c + 0 }' "${rows}")"
pending_count="$(awk -F'\t' '$3 == "pending" { c++ } END { print c + 0 }' "${rows}")"
fail_count="$(awk -F'\t' '$3 == "fail" { c++ } END { print c + 0 }' "${rows}")"

active_runtime_value="$(get_value active_runtime_observed)"
case "${active_runtime_value}" in
  M9.088_*)
    classification_prefix="prime_m9088_promotion_matrix"
    ;;
  M9.053_*)
    classification_prefix="prime_m9053_promotion_matrix"
    ;;
  M9.042_*)
    classification_prefix="prime_m9042_promotion_matrix"
    ;;
  *)
    classification_prefix="prime_m9010_promotion_matrix"
    ;;
esac

if [[ "${fail_count}" == "0" && "${pending_count}" == "0" ]]; then
  classification="${classification_prefix}_pass"
  promotion_ready="yes"
elif [[ "${fail_count}" != "0" ]]; then
  classification="${classification_prefix}_fail"
  promotion_ready="no"
else
  classification="${classification_prefix}_pending"
  promotion_ready="no"
fi

first_blocking="$(awk -F'\t' '$3 == "fail" || $3 == "pending" { print $1 ":" $3; exit }' "${rows}")"
first_blocking="${first_blocking:-none}"

matrix_tsv="${output_dir}/matrix.tsv"
summary="${output_dir}/summary.env"
{
  printf 'field\tvalue\tstatus\tdetail\n'
  cat "${rows}"
} >"${matrix_tsv}"

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'classification_prefix=%s\n' "${classification_prefix}"
  printf 'active_runtime_observed=%s\n' "${active_runtime_value}"
  printf 'promotion_ready=%s\n' "${promotion_ready}"
  printf 'result_file=%s\n' "${result_file}"
  printf 'output_dir=%s\n' "${output_dir}"
  printf 'matrix_tsv=%s\n' "${matrix_tsv}"
  printf 'pass_count=%s\n' "${pass_count}"
  printf 'pending_count=%s\n' "${pending_count}"
  printf 'fail_count=%s\n' "${fail_count}"
  printf 'first_blocking=%s\n' "${first_blocking}"
  printf 'require_pass=%s\n' "${require_pass}"
  printf 'allow_synthetic_fixture=%s\n' "${allow_synthetic_fixture}"
  printf 'device_operation=none\n'
  printf 'adb_operation=none\n'
  printf 'fastboot_operation=none\n'
  printf 'build_operation=none\n'
  printf 'flash_operation=none\n'
  printf 'reboot_operation=none\n'
  printf 'packet_write=none\n'
  printf 'final_audit_operation=none\n'
} | tee "${summary}"

find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z | xargs -0 sha256sum >"${output_dir}/sha256.txt"

if [[ "${classification}" == *_promotion_matrix_pass ]]; then
  exit 0
fi
if (( require_pass )); then
  exit 10
fi
exit 0
