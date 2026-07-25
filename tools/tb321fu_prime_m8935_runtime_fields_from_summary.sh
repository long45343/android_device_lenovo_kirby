#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m8935_runtime_fields_from_summary.sh --artifact PATH [options]
  tb321fu_prime_m8935_runtime_fields_from_summary.sh --summary FILE [options]

Options:
  --artifact PATH       M8.935 watch/collector artifact directory, or summary.env.
  --summary FILE        Explicit M8.935 post-test collector summary.env.
  --output FILE         Write closure runtime fields to FILE. Default: stdout.
  --allow-diagnostic    Emit fields even when the summary is not pass-ready.
  -h, --help            Show this help.

Convert an M8.935 post-test collector summary into the runtime_* fields required
by Prime closure human_playback_result.env files. Default mode only accepts a
non-root, runtime-preflight-pass, Prime-foreground, protected-layer-signal
collector summary.
USAGE
}

artifact_path=""
summary_file=""
output_file=""
allow_diagnostic=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact)
      artifact_path="${2:?missing value for --artifact}"
      shift 2
      ;;
    --summary)
      summary_file="${2:?missing value for --summary}"
      shift 2
      ;;
    --output)
      output_file="${2:?missing value for --output}"
      shift 2
      ;;
    --allow-diagnostic)
      allow_diagnostic=1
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

if [[ -n "${artifact_path}" && -n "${summary_file}" ]]; then
  echo "use only one of --artifact or --summary" >&2
  exit 2
fi

if [[ -z "${artifact_path}" && -z "${summary_file}" ]]; then
  echo "--artifact or --summary is required" >&2
  usage >&2
  exit 2
fi

resolve_summary_file() {
  local path="$1"
  if [[ -f "${path}" ]]; then
    printf '%s\n' "${path}"
    return 0
  fi
  if [[ ! -d "${path}" ]]; then
    return 1
  fi
  if [[ -f "${path}/m8935_posttest_collect/summary.env" ]]; then
    printf '%s\n' "${path}/m8935_posttest_collect/summary.env"
    return 0
  fi
  if [[ -f "${path}/summary.env" ]]; then
    printf '%s\n' "${path}/summary.env"
    return 0
  fi
  return 1
}

if [[ -z "${summary_file}" ]]; then
  if ! summary_file="$(resolve_summary_file "${artifact_path}")"; then
    echo "could not find M8.935 summary.env under ${artifact_path}" >&2
    exit 2
  fi
fi

if [[ ! -f "${summary_file}" ]]; then
  echo "summary file missing: ${summary_file}" >&2
  exit 2
fi

kv_value() {
  local key="$1"
  sed -n "s/^${key}=//p" "${summary_file}" | tail -n 1
}

classification="$(kv_value classification)"
runtime_preflight_status="$(kv_value runtime_preflight_status)"
foreground_status="$(kv_value foreground_status)"
evidence_use="$(kv_value evidence_use)"
protected_layer_signal_count="$(kv_value protected_layer_signal_count)"
adb_shell_uid="$(kv_value adb_shell_uid)"
artifact_dir_value="$(kv_value artifact_dir)"

if [[ -z "${artifact_dir_value}" ]]; then
  artifact_dir_value="$(cd "$(dirname "${summary_file}")" && pwd)"
fi

pass_ready=1
fail_reason=()

if [[ "${classification}" != "prime_m8935_posttest_collect_prime_foreground_protected_layer_signal_present" ]]; then
  pass_ready=0
  fail_reason+=("classification=${classification:-missing}")
fi

if [[ "${runtime_preflight_status}" != "pass" ]]; then
  pass_ready=0
  fail_reason+=("runtime_preflight_status=${runtime_preflight_status:-missing}")
fi

if [[ "${foreground_status}" != "prime_foreground" ]]; then
  pass_ready=0
  fail_reason+=("foreground_status=${foreground_status:-missing}")
fi

if [[ "${evidence_use}" != "human_playback_diagnostic_candidate" ]]; then
  pass_ready=0
  fail_reason+=("evidence_use=${evidence_use:-missing}")
fi

if ! [[ "${protected_layer_signal_count}" =~ ^[1-9][0-9]*$ ]]; then
  pass_ready=0
  fail_reason+=("protected_layer_signal_count=${protected_layer_signal_count:-missing}")
fi

if [[ "${adb_shell_uid}" != "2000" ]]; then
  pass_ready=0
  fail_reason+=("adb_shell_uid=${adb_shell_uid:-missing}")
fi

helper_classification="prime_m8935_runtime_fields_pass"
if [[ "${pass_ready}" != "1" ]]; then
  helper_classification="prime_m8935_runtime_fields_not_pass_ready"
fi

write_fields() {
  cat <<EOF
runtime_evidence_artifact_observed=${artifact_dir_value}
runtime_preflight_status_observed=${runtime_preflight_status:-missing}
runtime_foreground_status_observed=${foreground_status:-missing}
runtime_evidence_use_observed=${evidence_use:-missing}
runtime_collector_classification_observed=${classification:-missing}
runtime_protected_layer_signal_count_observed=${protected_layer_signal_count:-missing}
EOF
}

if [[ "${pass_ready}" != "1" && "${allow_diagnostic}" != "1" ]]; then
  {
    printf 'classification=%s\n' "${helper_classification}"
    printf 'summary_file=%s\n' "${summary_file}"
    printf 'artifact_dir=%s\n' "${artifact_dir_value}"
    printf 'fail_reasons=%s\n' "$(IFS=,; printf '%s' "${fail_reason[*]}")"
    printf 'required_classification=prime_m8935_posttest_collect_prime_foreground_protected_layer_signal_present\n'
    printf 'required_runtime_preflight_status=pass\n'
    printf 'required_foreground_status=prime_foreground\n'
    printf 'required_evidence_use=human_playback_diagnostic_candidate\n'
    printf 'required_protected_layer_signal_count=positive_integer\n'
    printf 'required_adb_shell_uid=2000\n'
  } >&2
  exit 1
fi

if [[ -n "${output_file}" ]]; then
  write_fields >"${output_file}"
  cat <<EOF
classification=${helper_classification}
summary_file=${summary_file}
output=${output_file}
artifact_dir=${artifact_dir_value}
allow_diagnostic=${allow_diagnostic}
EOF
else
  write_fields
fi
