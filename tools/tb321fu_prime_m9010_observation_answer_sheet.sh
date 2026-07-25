#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_prime_m9010_observation_answer_sheet.sh --session-dir DIR --write-template FILE [--overwrite]
  tb321fu_prime_m9010_observation_answer_sheet.sh --session-dir DIR --answers FILE [options]

Apply a compact Prime M9.010 observation answer sheet to a generated session,
then run the existing session review helper. Answer keys use:

  streaming.field=value
  downloaded.field=value

This helper only edits local session env files through
tb321fu_prime_m9010_observation_apply.sh, then runs
tb321fu_prime_m9010_session_review.sh. It does not run adb/fastboot, launch
apps, start playback, build, flash, reboot, wipe data, write packet evidence,
or run the final closure audit.

Options:
  --session-dir DIR          Observation session directory.
  --answers FILE            Reviewed answer sheet to apply.
  --write-template FILE      Write a blank answer sheet template and exit.
  --output-dir DIR           Default: DIR/answer_sheet_review.
  --require-ready            Exit 10 unless session review reaches import dry-run pass.
  --allow-synthetic-fixture  Only for tooling smoke fixtures.
  --overwrite                Allow replacing --write-template destination.
  -h, --help
EOF
}

session_dir=""
answers_file=""
template_file=""
output_dir=""
require_ready=0
allow_synthetic_fixture=0
overwrite=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --session-dir)
      session_dir="${2:?missing value for --session-dir}"
      shift 2
      ;;
    --answers)
      answers_file="${2:?missing value for --answers}"
      shift 2
      ;;
    --write-template)
      template_file="${2:?missing value for --write-template}"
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

[[ -n "${session_dir}" ]] || fail "--session-dir is required"
[[ -d "${session_dir}" ]] || fail "session dir missing: ${session_dir}"
if [[ -n "${answers_file}" && -n "${template_file}" ]]; then
  fail "choose either --answers or --write-template, not both"
fi
if [[ -z "${answers_file}" && -z "${template_file}" ]]; then
  fail "one of --answers or --write-template is required"
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
apply_helper="${script_dir}/tb321fu_prime_m9010_observation_apply.sh"
review_helper="${script_dir}/tb321fu_prime_m9010_session_review.sh"
[[ -x "${apply_helper}" ]] || fail "missing executable apply helper: ${apply_helper}"
[[ -x "${review_helper}" ]] || fail "missing executable review helper: ${review_helper}"
[[ -f "${session_dir}/streaming_observation.review.env" ]] ||
  fail "missing streaming review env in session: ${session_dir}"
[[ -f "${session_dir}/downloaded_observation.review.env" ]] ||
  fail "missing downloaded review env in session: ${session_dir}"

common_fields=(
  prime_restarted_after_debug_state_change
  prime_foreground_playback
  video_visible
  audio_present
  playback_quality_observed
  black_screen_seen
  noise_or_static_seen
  hang_or_reboot_seen
  abnormal_heat_seen
  exit_navigation_tested
  exit_navigation_method_observed
  exit_navigation_result_observed
  exit_navigation_black_screen_seen
  exit_navigation_noise_or_static_seen
  exit_navigation_display_corruption_seen
  exit_navigation_hang_or_reboot_seen
  exit_navigation_abnormal_heat_seen
  title_or_content_class_notes
  human_notes
)

download_fields=(
  download_quality_setting_observed
  download_size_observed
  download_quality_label
)

write_template() {
  local path="$1"
  if [[ -e "${path}" && "${overwrite}" -ne 1 ]]; then
    fail "template exists; use --overwrite: ${path}"
  fi
  mkdir -p "$(dirname "${path}")"
  cat >"${path}" <<'EOF'
# Prime M9.010 observation answer sheet.
# Replace every pending value after a current non-root foreground Prime run.
# Values must be single shell/env-safe tokens: letters, numbers, . _ : @ % + = , / -
# Do not use spaces. Use tokens such as Back or completed_without_crash_or_reboot.

streaming.prime_restarted_after_debug_state_change=pending
streaming.prime_foreground_playback=pending
streaming.video_visible=pending
streaming.audio_present=pending
streaming.playback_quality_observed=pending
streaming.black_screen_seen=pending
streaming.noise_or_static_seen=pending
streaming.hang_or_reboot_seen=pending
streaming.abnormal_heat_seen=pending
streaming.exit_navigation_tested=pending
streaming.exit_navigation_method_observed=pending
streaming.exit_navigation_result_observed=pending
streaming.exit_navigation_black_screen_seen=pending
streaming.exit_navigation_noise_or_static_seen=pending
streaming.exit_navigation_display_corruption_seen=pending
streaming.exit_navigation_hang_or_reboot_seen=pending
streaming.exit_navigation_abnormal_heat_seen=pending
streaming.title_or_content_class_notes=M9.010_streaming_current_runtime_required
streaming.human_notes=reviewed_real_streaming_observation

downloaded.playback_mode=downloaded
downloaded.prime_restarted_after_debug_state_change=pending
downloaded.prime_foreground_playback=pending
downloaded.video_visible=pending
downloaded.audio_present=pending
downloaded.playback_quality_observed=pending
downloaded.download_quality_setting_observed=pending
downloaded.download_size_observed=pending
downloaded.download_quality_label=pending
downloaded.black_screen_seen=pending
downloaded.noise_or_static_seen=pending
downloaded.hang_or_reboot_seen=pending
downloaded.abnormal_heat_seen=pending
downloaded.exit_navigation_tested=pending
downloaded.exit_navigation_method_observed=pending
downloaded.exit_navigation_result_observed=pending
downloaded.exit_navigation_black_screen_seen=pending
downloaded.exit_navigation_noise_or_static_seen=pending
downloaded.exit_navigation_display_corruption_seen=pending
downloaded.exit_navigation_hang_or_reboot_seen=pending
downloaded.exit_navigation_abnormal_heat_seen=pending
downloaded.title_or_content_class_notes=M9.010_downloaded_or_new_download_current_runtime_required
downloaded.human_notes=reviewed_real_downloaded_observation
EOF
  printf 'template=%s\n' "${path}"
  printf 'device_operation=none\n'
  printf 'packet_write=none\n'
}

is_common_field() {
  local field="$1"
  local item
  for item in "${common_fields[@]}"; do
    [[ "${item}" == "${field}" ]] && return 0
  done
  return 1
}

is_download_field() {
  local field="$1"
  local item
  for item in "${download_fields[@]}"; do
    [[ "${item}" == "${field}" ]] && return 0
  done
  return 1
}

if [[ -n "${template_file}" ]]; then
  write_template "${template_file}"
  exit 0
fi

[[ -f "${answers_file}" ]] || fail "answers file missing: ${answers_file}"
[[ -n "${output_dir}" ]] || output_dir="${session_dir}/answer_sheet_review"
mkdir -p "${output_dir}"
cp "${answers_file}" "${output_dir}/answers.env"

declare -A streaming_values=()
declare -A downloaded_values=()
downloaded_playback_mode="downloaded"

line_number=0
while IFS= read -r raw_line || [[ -n "${raw_line}" ]]; do
  line_number=$((line_number + 1))
  line="${raw_line%$'\r'}"
  [[ "${line}" =~ ^[[:space:]]*$ ]] && continue
  [[ "${line}" =~ ^[[:space:]]*# ]] && continue
  [[ "${line}" == *"="* ]] || fail "line ${line_number}: missing '='"
  key="${line%%=*}"
  value="${line#*=}"
  [[ "${key}" != *[[:space:]]* ]] || fail "line ${line_number}: key contains whitespace"
  [[ "${key}" == *.* ]] || fail "line ${line_number}: key must be mode.field"
  mode="${key%%.*}"
  field="${key#*.}"
  case "${mode}" in
    streaming)
      is_common_field "${field}" || fail "line ${line_number}: unsupported streaming field: ${field}"
      streaming_values["${field}"]="${value}"
      ;;
    downloaded)
      if [[ "${field}" == "playback_mode" ]]; then
        case "${value}" in
          downloaded|new-download) downloaded_playback_mode="${value}" ;;
          *) fail "line ${line_number}: downloaded.playback_mode must be downloaded or new-download" ;;
        esac
      elif is_common_field "${field}" || is_download_field "${field}"; then
        downloaded_values["${field}"]="${value}"
      else
        fail "line ${line_number}: unsupported downloaded field: ${field}"
      fi
      ;;
    *)
      fail "line ${line_number}: mode must be streaming or downloaded"
      ;;
  esac
done <"${answers_file}"

if [[ "${#streaming_values[@]}" -eq 0 && "${#downloaded_values[@]}" -eq 0 ]]; then
  fail "answers file did not provide any observation fields"
fi

field_to_option() {
  printf -- '--%s' "${1//_/-}"
}

run_apply() {
  local mode="$1"
  local output_prefix="$2"
  shift 2
  local -a fields=("$@")
  local -a args=("${apply_helper}" --session-dir "${session_dir}" --playback-mode "${mode}")
  local field
  for field in "${fields[@]}"; do
    case "${mode}" in
      streaming)
        [[ -v "streaming_values[${field}]" ]] || continue
        args+=("$(field_to_option "${field}")" "${streaming_values[${field}]}")
        ;;
      downloaded|new-download)
        [[ -v "downloaded_values[${field}]" ]] || continue
        args+=("$(field_to_option "${field}")" "${downloaded_values[${field}]}")
        ;;
    esac
  done
  if [[ "${#args[@]}" -eq 4 ]]; then
    printf 'skipped_no_fields\n' >"${output_dir}/${output_prefix}.out"
    : >"${output_dir}/${output_prefix}.err"
    printf '0'
    return
  fi
  if (( allow_synthetic_fixture )); then
    args+=(--allow-synthetic-fixture)
  fi
  set +e
  "${args[@]}" >"${output_dir}/${output_prefix}.out" 2>"${output_dir}/${output_prefix}.err"
  local rc="$?"
  set -e
  printf '%s' "${rc}"
}

all_downloaded_fields=("${common_fields[@]}" "${download_fields[@]}")
streaming_apply_rc="$(run_apply streaming streaming_apply "${common_fields[@]}")"
downloaded_apply_rc="$(run_apply "${downloaded_playback_mode}" downloaded_apply "${all_downloaded_fields[@]}")"

review_args=("${review_helper}" --session-dir "${session_dir}" --output-dir "${output_dir}/session_review")
if (( require_ready )); then
  review_args+=(--require-ready)
fi
set +e
"${review_args[@]}" >"${output_dir}/session_review.out" 2>"${output_dir}/session_review.err"
review_rc="$?"
set -e

get_key() {
  local file="$1"
  local key="$2"
  awk -F= -v key="${key}" '$1 == key { print substr($0, length(key) + 2); exit }' "${file}" 2>/dev/null || true
}

review_summary="${output_dir}/session_review/summary.env"
review_classification="$(get_key "${review_summary}" classification)"
readiness_ready="$(get_key "${review_summary}" readiness_ready)"
readiness_pending_count="$(get_key "${review_summary}" readiness_pending_count)"
readiness_fail_count="$(get_key "${review_summary}" readiness_fail_count)"
readiness_first_blocking="$(get_key "${review_summary}" readiness_first_blocking)"
[[ -n "${review_classification}" ]] || review_classification="unknown"
[[ -n "${readiness_ready}" ]] || readiness_ready="unknown"
[[ -n "${readiness_pending_count}" ]] || readiness_pending_count="unknown"
[[ -n "${readiness_fail_count}" ]] || readiness_fail_count="unknown"
[[ -n "${readiness_first_blocking}" ]] || readiness_first_blocking="unknown"

classification="prime_m9010_answer_sheet_review_not_ready"
if [[ "${streaming_apply_rc}" != "0" || "${downloaded_apply_rc}" != "0" ]]; then
  classification="prime_m9010_answer_sheet_apply_fail"
elif [[ "${review_classification}" == "prime_m9010_session_review_import_dry_run_pass" ]]; then
  classification="prime_m9010_answer_sheet_review_pass"
elif [[ "${review_classification}" == "prime_m9010_session_review_not_ready" ]]; then
  classification="prime_m9010_answer_sheet_review_not_ready"
else
  classification="prime_m9010_answer_sheet_review_incomplete"
fi

summary="${output_dir}/summary.env"
{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'session_dir=%s\n' "${session_dir}"
  printf 'answers_file=%s\n' "${answers_file}"
  printf 'output_dir=%s\n' "${output_dir}"
  printf 'streaming_apply_rc=%s\n' "${streaming_apply_rc}"
  printf 'downloaded_playback_mode=%s\n' "${downloaded_playback_mode}"
  printf 'downloaded_apply_rc=%s\n' "${downloaded_apply_rc}"
  printf 'review_rc=%s\n' "${review_rc}"
  printf 'review_classification=%s\n' "${review_classification}"
  printf 'readiness_ready=%s\n' "${readiness_ready}"
  printf 'readiness_pending_count=%s\n' "${readiness_pending_count}"
  printf 'readiness_fail_count=%s\n' "${readiness_fail_count}"
  printf 'readiness_first_blocking=%s\n' "${readiness_first_blocking}"
  printf 'require_ready=%s\n' "${require_ready}"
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

if [[ "${streaming_apply_rc}" != "0" ]]; then
  exit "${streaming_apply_rc}"
fi
if [[ "${downloaded_apply_rc}" != "0" ]]; then
  exit "${downloaded_apply_rc}"
fi
if (( require_ready )) && [[ "${review_rc}" != "0" ]]; then
  exit "${review_rc}"
fi
exit 0
