#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_prime_m9010_observation_readiness_check.sh --streaming FILE --downloaded FILE [options]

Check whether Prime M9.010 reviewed observation envs are ready to be imported
by tb321fu_prime_m9010_observation_import.sh. This validates reviewed human
observation fields only; it does not generate final closure envs, transfer
packet evidence, run adb/fastboot, launch apps, build, flash, reboot, wipe
data, or run the final closure audit.

Options:
  --output-dir DIR        Also write summary.env and readiness.tsv.
  --require-ready         Exit 10 unless both envs are ready.
  --allow-synthetic-fixture
                          Only for tooling smoke fixtures.
  -h, --help
EOF
}

streaming_file=""
downloaded_file=""
output_dir=""
require_ready=0
allow_synthetic_fixture=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --streaming)
      streaming_file="${2:?missing value for --streaming}"
      shift 2
      ;;
    --downloaded)
      downloaded_file="${2:?missing value for --downloaded}"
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

[[ -n "${streaming_file}" ]] || fail "--streaming is required"
[[ -n "${downloaded_file}" ]] || fail "--downloaded is required"
[[ -f "${streaming_file}" ]] || fail "streaming env missing: ${streaming_file}"
[[ -f "${downloaded_file}" ]] || fail "downloaded env missing: ${downloaded_file}"
bash -n "${streaming_file}" >/dev/null ||
  fail "streaming env is not shell-parseable: ${streaming_file}"
bash -n "${downloaded_file}" >/dev/null ||
  fail "downloaded env is not shell-parseable: ${downloaded_file}"

get_value() {
  local file="$1"
  local key="$2"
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

common_fields=(
  title_class
  adb_root_state_at_playback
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
)

download_fields=(
  playback_mode
  download_quality_setting_observed
  download_size_observed
)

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

status_rows="$(mktemp)"
cleanup() {
  rm -f "${status_rows}"
}
trap cleanup EXIT

append_row() {
  local mode="$1"
  local key="$2"
  local value="$3"
  local status="$4"
  local detail="$5"
  printf '%s\t%s\t%s\t%s\t%s\n' "${mode}" "${key}" "${value:-<missing>}" "${status}" "${detail}" >>"${status_rows}"
}

check_token() {
  local mode="$1"
  local file="$2"
  local key="$3"
  local expected="${4:-}"
  local value
  value="$(get_value "${file}" "${key}")"
  if is_unresolved "${value}"; then
    append_row "${mode}" "${key}" "${value}" "pending" "replace_with_reviewed_current_value"
    return
  fi
  if [[ -n "${expected}" && "${value}" != "${expected}" ]]; then
    append_row "${mode}" "${key}" "${value}" "fail" "expected_${expected}"
    return
  fi
  if (( ! allow_synthetic_fixture )) &&
     [[ "${value,,}" == *synthetic* || "${value,,}" == *fixture* ]]; then
    append_row "${mode}" "${key}" "${value}" "fail" "synthetic_or_fixture_value_refused"
    return
  fi
  if ! is_token_safe "${value}"; then
    append_row "${mode}" "${key}" "${value}" "fail" "value_is_not_shell_env_safe_token"
    return
  fi
  append_row "${mode}" "${key}" "${value}" "pass" "reviewed"
}

check_common() {
  local mode="$1"
  local file="$2"
  check_token "${mode}" "${file}" title_class hd-capable
  check_token "${mode}" "${file}" adb_root_state_at_playback disabled
  check_token "${mode}" "${file}" prime_restarted_after_debug_state_change yes
  check_token "${mode}" "${file}" prime_foreground_playback yes
  check_token "${mode}" "${file}" video_visible yes
  check_token "${mode}" "${file}" audio_present yes
  check_token "${mode}" "${file}" playback_quality_observed
  check_token "${mode}" "${file}" black_screen_seen no
  check_token "${mode}" "${file}" noise_or_static_seen no
  check_token "${mode}" "${file}" hang_or_reboot_seen no
  check_token "${mode}" "${file}" abnormal_heat_seen no
  check_token "${mode}" "${file}" exit_navigation_tested yes
  check_token "${mode}" "${file}" exit_navigation_method_observed
  check_token "${mode}" "${file}" exit_navigation_result_observed
  check_token "${mode}" "${file}" exit_navigation_black_screen_seen no
  check_token "${mode}" "${file}" exit_navigation_noise_or_static_seen no
  check_token "${mode}" "${file}" exit_navigation_display_corruption_seen no
  check_token "${mode}" "${file}" exit_navigation_hang_or_reboot_seen no
  check_token "${mode}" "${file}" exit_navigation_abnormal_heat_seen no
}

check_optional_token() {
  local mode="$1"
  local file="$2"
  local key="$3"
  local value
  value="$(get_value "${file}" "${key}")"
  [[ -z "${value}" ]] && return
  if (( ! allow_synthetic_fixture )) &&
     [[ "${value,,}" == *synthetic* || "${value,,}" == *fixture* ]]; then
    append_row "${mode}" "${key}" "${value}" "fail" "synthetic_or_fixture_value_refused"
    return
  fi
  if ! is_token_safe "${value}"; then
    append_row "${mode}" "${key}" "${value}" "fail" "value_is_not_shell_env_safe_token"
    return
  fi
  append_row "${mode}" "${key}" "${value}" "pass" "optional_reviewed"
}

check_common streaming "${streaming_file}"
streaming_mode="$(get_value "${streaming_file}" playback_mode)"
if [[ -n "${streaming_mode}" && "${streaming_mode}" != "streaming" ]]; then
  append_row streaming playback_mode "${streaming_mode}" "fail" "expected_streaming_or_omitted"
fi
check_optional_token streaming "${streaming_file}" title_or_content_class_notes
check_optional_token streaming "${streaming_file}" human_notes

check_common downloaded "${downloaded_file}"
downloaded_mode="$(get_value "${downloaded_file}" playback_mode)"
case "${downloaded_mode}" in
  downloaded|new-download)
    append_row downloaded playback_mode "${downloaded_mode}" "pass" "reviewed"
    ;;
  *)
    append_row downloaded playback_mode "${downloaded_mode}" "fail" "expected_downloaded_or_new-download"
    ;;
esac
check_token downloaded "${downloaded_file}" download_quality_setting_observed
check_token downloaded "${downloaded_file}" download_size_observed
check_optional_token downloaded "${downloaded_file}" download_quality_label
check_optional_token downloaded "${downloaded_file}" title_or_content_class_notes
check_optional_token downloaded "${downloaded_file}" human_notes

pass_count="$(awk -F'\t' '$4 == "pass" { c++ } END { print c + 0 }' "${status_rows}")"
pending_count="$(awk -F'\t' '$4 == "pending" { c++ } END { print c + 0 }' "${status_rows}")"
fail_count="$(awk -F'\t' '$4 == "fail" { c++ } END { print c + 0 }' "${status_rows}")"

if [[ "${fail_count}" == "0" && "${pending_count}" == "0" ]]; then
  classification="prime_m9010_observation_readiness_ready"
  ready="yes"
else
  classification="prime_m9010_observation_readiness_not_ready"
  ready="no"
fi

first_blocking="$(awk -F'\t' '$4 == "fail" || $4 == "pending" { print $1 ":" $2 ":" $4; exit }' "${status_rows}")"
first_blocking="${first_blocking:-none}"

if [[ -n "${output_dir}" ]]; then
  mkdir -p "${output_dir}"
  {
    printf 'playback_mode\tfield\tvalue\tstatus\tdetail\n'
    cat "${status_rows}"
  } >"${output_dir}/readiness.tsv"
  cat >"${output_dir}/summary.env" <<EOF
classification=${classification}
ready=${ready}
streaming=${streaming_file}
downloaded=${downloaded_file}
pass_count=${pass_count}
pending_count=${pending_count}
fail_count=${fail_count}
first_blocking=${first_blocking}
readiness_tsv=${output_dir}/readiness.tsv
device_operation=none
adb_operation=none
fastboot_operation=none
build_operation=none
flash_operation=none
reboot_operation=none
transfer_operation=none
EOF
fi

cat <<EOF
classification=${classification}
ready=${ready}
streaming=${streaming_file}
downloaded=${downloaded_file}
pass_count=${pass_count}
pending_count=${pending_count}
fail_count=${fail_count}
first_blocking=${first_blocking}
device_operation=none
EOF

if (( require_ready )) && [[ "${ready}" != "yes" ]]; then
  exit 10
fi
