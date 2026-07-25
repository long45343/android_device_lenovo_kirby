#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_prime_m9010_observation_prompt.sh --session-dir DIR [options]

Prompt for reviewed Prime M9.010 streaming and downloaded/new-download
observation values, write observation_answer_sheet.reviewed.env, and optionally
run the existing answer-sheet review helper.

This helper only writes a local answer sheet and optionally runs
tb321fu_prime_m9010_observation_answer_sheet.sh. It does not run adb/fastboot,
launch apps, start playback, build, flash, reboot, wipe data, write packet
evidence, or run the final closure audit.

Options:
  --session-dir DIR       Observation session directory.
  --output FILE           Default: DIR/observation_answer_sheet.reviewed.env.
  --run-review            Run the answer-sheet helper with --require-ready.
  --allow-synthetic-fixture
                          Only for tooling smoke fixtures.
  --overwrite             Allow replacing an existing output file.
  -h, --help
EOF
}

session_dir=""
output_file=""
run_review=0
allow_synthetic_fixture=0
overwrite=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --session-dir)
      session_dir="${2:?missing value for --session-dir}"
      shift 2
      ;;
    --output)
      output_file="${2:?missing value for --output}"
      shift 2
      ;;
    --run-review)
      run_review=1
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
[[ -n "${output_file}" ]] || output_file="${session_dir}/observation_answer_sheet.reviewed.env"
if [[ -e "${output_file}" && "${overwrite}" -ne 1 ]]; then
  fail "output exists; use --overwrite: ${output_file}"
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
answer_helper="${script_dir}/tb321fu_prime_m9010_observation_answer_sheet.sh"
[[ -x "${answer_helper}" ]] || fail "missing executable answer-sheet helper: ${answer_helper}"

validate_value() {
  local key="$1"
  local value="$2"
  case "${value}" in
    ""|pending|unknown|UNKNOWN|Unknown|tbd|TBD|null|NULL|none|None)
      fail "refusing unresolved value for ${key}: ${value}"
      ;;
  esac
  if (( ! allow_synthetic_fixture )) &&
     [[ "${value,,}" == *synthetic* || "${value,,}" == *fixture* ]]; then
    fail "synthetic/fixture value refused for ${key}: ${value}"
  fi
  if ! [[ "${value}" =~ ^[A-Za-z0-9._:@%+=,/-]+$ ]]; then
    fail "value for ${key} is not shell/env-safe; use a token without spaces: ${value}"
  fi
}

prompt_value() {
  local key="$1"
  local prompt="$2"
  local default="${3:-}"
  local value
  while true; do
    if [[ -n "${default}" ]]; then
      printf '%s [%s]: ' "${prompt}" "${default}" >&2
    else
      printf '%s: ' "${prompt}" >&2
    fi
    if ! IFS= read -r value; then
      fail "input ended while reading ${key}"
    fi
    value="${value%$'\r'}"
    if [[ -z "${value}" && -n "${default}" ]]; then
      value="${default}"
    fi
    validate_value "${key}" "${value}"
    printf '%s' "${value}"
    return
  done
}

write_pair() {
  local key="$1"
  local value="$2"
  printf '%s=%s\n' "${key}" "${value}" >>"${tmp}"
}

prompt_mode_common() {
  local mode="$1"
  write_pair "${mode}.prime_restarted_after_debug_state_change" \
    "$(prompt_value "${mode}.prime_restarted_after_debug_state_change" "${mode}: Prime was restarted after debug/state changes? yes/no" "yes")"
  write_pair "${mode}.prime_foreground_playback" \
    "$(prompt_value "${mode}.prime_foreground_playback" "${mode}: Prime foreground playback? yes/no" "yes")"
  write_pair "${mode}.video_visible" \
    "$(prompt_value "${mode}.video_visible" "${mode}: video visible? yes/no" "yes")"
  write_pair "${mode}.audio_present" \
    "$(prompt_value "${mode}.audio_present" "${mode}: audio present? yes/no" "yes")"
  write_pair "${mode}.playback_quality_observed" \
    "$(prompt_value "${mode}.playback_quality_observed" "${mode}: playback quality token")"
  write_pair "${mode}.black_screen_seen" \
    "$(prompt_value "${mode}.black_screen_seen" "${mode}: black screen seen? yes/no" "no")"
  write_pair "${mode}.noise_or_static_seen" \
    "$(prompt_value "${mode}.noise_or_static_seen" "${mode}: noise/static seen? yes/no" "no")"
  write_pair "${mode}.hang_or_reboot_seen" \
    "$(prompt_value "${mode}.hang_or_reboot_seen" "${mode}: hang or reboot seen? yes/no" "no")"
  write_pair "${mode}.abnormal_heat_seen" \
    "$(prompt_value "${mode}.abnormal_heat_seen" "${mode}: abnormal heat seen? yes/no" "no")"
  write_pair "${mode}.exit_navigation_tested" \
    "$(prompt_value "${mode}.exit_navigation_tested" "${mode}: exit/navigation tested? yes/no" "yes")"
  write_pair "${mode}.exit_navigation_method_observed" \
    "$(prompt_value "${mode}.exit_navigation_method_observed" "${mode}: exit method token" "Back")"
  write_pair "${mode}.exit_navigation_result_observed" \
    "$(prompt_value "${mode}.exit_navigation_result_observed" "${mode}: exit result token" "completed_without_crash_or_reboot")"
  write_pair "${mode}.exit_navigation_black_screen_seen" \
    "$(prompt_value "${mode}.exit_navigation_black_screen_seen" "${mode}: exit black screen seen? yes/no" "no")"
  write_pair "${mode}.exit_navigation_noise_or_static_seen" \
    "$(prompt_value "${mode}.exit_navigation_noise_or_static_seen" "${mode}: exit noise/static seen? yes/no" "no")"
  write_pair "${mode}.exit_navigation_display_corruption_seen" \
    "$(prompt_value "${mode}.exit_navigation_display_corruption_seen" "${mode}: exit display corruption seen? yes/no" "no")"
  write_pair "${mode}.exit_navigation_hang_or_reboot_seen" \
    "$(prompt_value "${mode}.exit_navigation_hang_or_reboot_seen" "${mode}: exit hang/reboot seen? yes/no" "no")"
  write_pair "${mode}.exit_navigation_abnormal_heat_seen" \
    "$(prompt_value "${mode}.exit_navigation_abnormal_heat_seen" "${mode}: exit abnormal heat seen? yes/no" "no")"
  write_pair "${mode}.title_or_content_class_notes" \
    "$(prompt_value "${mode}.title_or_content_class_notes" "${mode}: title/content notes token" "M9.010_${mode}_current_runtime")"
  write_pair "${mode}.human_notes" \
    "$(prompt_value "${mode}.human_notes" "${mode}: human notes token" "reviewed_real_${mode}_observation")"
}

tmp="$(mktemp "${output_file}.tmp.XXXXXX")"
trap 'rm -f "${tmp}"' EXIT

{
  printf '# Prime M9.010 reviewed observation answer sheet.\n'
  printf '# Generated by tb321fu_prime_m9010_observation_prompt.sh at %s.\n\n' "$(date -Is)"
} >"${tmp}"

prompt_mode_common streaming
printf '\n' >>"${tmp}"
downloaded_mode="$(prompt_value "downloaded.playback_mode" "downloaded: playback mode downloaded/new-download" "downloaded")"
case "${downloaded_mode}" in
  downloaded|new-download) ;;
  *) fail "downloaded.playback_mode must be downloaded or new-download" ;;
esac
write_pair downloaded.playback_mode "${downloaded_mode}"
prompt_mode_common downloaded
write_pair downloaded.download_quality_setting_observed \
  "$(prompt_value downloaded.download_quality_setting_observed "downloaded: quality setting token")"
write_pair downloaded.download_size_observed \
  "$(prompt_value downloaded.download_size_observed "downloaded: size observed token")"
write_pair downloaded.download_quality_label \
  "$(prompt_value downloaded.download_quality_label "downloaded: quality label token")"

mv "${tmp}" "${output_file}"
trap - EXIT

summary="${output_file}.summary.env"
{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=prime_m9010_observation_prompt_written\n'
  printf 'session_dir=%s\n' "${session_dir}"
  printf 'output_file=%s\n' "${output_file}"
  printf 'run_review=%s\n' "${run_review}"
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

if (( run_review )); then
  args=("${answer_helper}" --session-dir "${session_dir}" --answers "${output_file}" --require-ready)
  if (( allow_synthetic_fixture )); then
    args+=(--allow-synthetic-fixture)
  fi
  "${args[@]}"
fi
