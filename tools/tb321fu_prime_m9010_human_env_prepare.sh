#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9010_human_env_prepare.sh --playback-mode MODE [runtime source] --output FILE [options]

Runtime source, choose one:
  --runtime-artifact DIR   M9.010/M9.042/M9.053/M9.088 Prime watch artifact directory.
  --runtime-summary FILE   M9.010/M9.042/M9.053/M9.088 Prime watch summary.env.
  --runtime-fields FILE    Already extracted M9.010/M9.042/M9.053/M9.088 runtime_*_observed env file.

Required common human observations:
  --title-class hd-capable
  --playback-quality-observed VALUE
  --video-visible yes
  --audio-present yes
  --black-screen-seen no
  --noise-or-static-seen no
  --hang-or-reboot-seen no
  --abnormal-heat-seen no
  --exit-navigation-tested yes
  --exit-navigation-method-observed VALUE
  --exit-navigation-result-observed VALUE
  --exit-navigation-black-screen-seen no
  --exit-navigation-noise-or-static-seen no
  --exit-navigation-display-corruption-seen no
  --exit-navigation-hang-or-reboot-seen no
  --exit-navigation-abnormal-heat-seen no
  --prime-restarted-after-debug-state-change yes
  --prime-foreground-playback yes
  --adb-root-state-at-playback disabled

Downloaded/new-download observations:
  --download-quality-setting-observed VALUE
  --download-size-observed VALUE
  [--download-quality-label VALUE]

Options:
  --source-gki-baseline M8.601       Default: M8.601.
  --title-or-content-class-notes VALUE
  --human-notes VALUE
  --overwrite
  --allow-synthetic-fixture          Only for tooling smoke fixtures.
  -h, --help

MODE is streaming, downloaded, or new-download.

This is a local helper. It writes one Prime human_playback_result.env by
combining explicit reviewed human observations with a strict M9.010-family runtime
contract through tb321fu_prime_apply_runtime_fields_to_human_env.sh. It does
not use adb, fastboot, launch apps, reboot, build, flash, wipe data, or modify
the device.

Values must be shell/env-safe tokens without spaces. Use underscores for
phrases, for example returned_from_playback_without_display_corruption.
USAGE
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
apply_helper="${script_dir}/tb321fu_prime_apply_runtime_fields_to_human_env.sh"

playback_mode=""
runtime_artifact=""
runtime_summary=""
runtime_fields=""
output_file=""
overwrite=0
allow_synthetic_fixture=0

source_gki_baseline="M8.601"
title_class=""
playback_quality_observed=""
video_visible=""
audio_present=""
black_screen_seen=""
noise_or_static_seen=""
hang_or_reboot_seen=""
abnormal_heat_seen=""
exit_navigation_tested=""
exit_navigation_method_observed=""
exit_navigation_result_observed=""
exit_navigation_black_screen_seen=""
exit_navigation_noise_or_static_seen=""
exit_navigation_display_corruption_seen=""
exit_navigation_hang_or_reboot_seen=""
exit_navigation_abnormal_heat_seen=""
prime_restarted_after_debug_state_change=""
prime_foreground_playback=""
adb_root_state_at_playback=""
download_quality_setting_observed=""
download_quality_label=""
download_size_observed=""
title_or_content_class_notes=""
human_notes=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --playback-mode)
      playback_mode="${2:?missing value for --playback-mode}"
      shift 2
      ;;
    --runtime-artifact)
      runtime_artifact="${2:?missing value for --runtime-artifact}"
      shift 2
      ;;
    --runtime-summary)
      runtime_summary="${2:?missing value for --runtime-summary}"
      shift 2
      ;;
    --runtime-fields)
      runtime_fields="${2:?missing value for --runtime-fields}"
      shift 2
      ;;
    --output)
      output_file="${2:?missing value for --output}"
      shift 2
      ;;
    --source-gki-baseline)
      source_gki_baseline="${2:?missing value for --source-gki-baseline}"
      shift 2
      ;;
    --title-class)
      title_class="${2:?missing value for --title-class}"
      shift 2
      ;;
    --playback-quality-observed)
      playback_quality_observed="${2:?missing value for --playback-quality-observed}"
      shift 2
      ;;
    --video-visible)
      video_visible="${2:?missing value for --video-visible}"
      shift 2
      ;;
    --audio-present)
      audio_present="${2:?missing value for --audio-present}"
      shift 2
      ;;
    --black-screen-seen)
      black_screen_seen="${2:?missing value for --black-screen-seen}"
      shift 2
      ;;
    --noise-or-static-seen)
      noise_or_static_seen="${2:?missing value for --noise-or-static-seen}"
      shift 2
      ;;
    --hang-or-reboot-seen)
      hang_or_reboot_seen="${2:?missing value for --hang-or-reboot-seen}"
      shift 2
      ;;
    --abnormal-heat-seen)
      abnormal_heat_seen="${2:?missing value for --abnormal-heat-seen}"
      shift 2
      ;;
    --exit-navigation-tested)
      exit_navigation_tested="${2:?missing value for --exit-navigation-tested}"
      shift 2
      ;;
    --exit-navigation-method-observed)
      exit_navigation_method_observed="${2:?missing value for --exit-navigation-method-observed}"
      shift 2
      ;;
    --exit-navigation-result-observed)
      exit_navigation_result_observed="${2:?missing value for --exit-navigation-result-observed}"
      shift 2
      ;;
    --exit-navigation-black-screen-seen)
      exit_navigation_black_screen_seen="${2:?missing value for --exit-navigation-black-screen-seen}"
      shift 2
      ;;
    --exit-navigation-noise-or-static-seen)
      exit_navigation_noise_or_static_seen="${2:?missing value for --exit-navigation-noise-or-static-seen}"
      shift 2
      ;;
    --exit-navigation-display-corruption-seen)
      exit_navigation_display_corruption_seen="${2:?missing value for --exit-navigation-display-corruption-seen}"
      shift 2
      ;;
    --exit-navigation-hang-or-reboot-seen)
      exit_navigation_hang_or_reboot_seen="${2:?missing value for --exit-navigation-hang-or-reboot-seen}"
      shift 2
      ;;
    --exit-navigation-abnormal-heat-seen)
      exit_navigation_abnormal_heat_seen="${2:?missing value for --exit-navigation-abnormal-heat-seen}"
      shift 2
      ;;
    --prime-restarted-after-debug-state-change)
      prime_restarted_after_debug_state_change="${2:?missing value for --prime-restarted-after-debug-state-change}"
      shift 2
      ;;
    --prime-foreground-playback)
      prime_foreground_playback="${2:?missing value for --prime-foreground-playback}"
      shift 2
      ;;
    --adb-root-state-at-playback)
      adb_root_state_at_playback="${2:?missing value for --adb-root-state-at-playback}"
      shift 2
      ;;
    --download-quality-setting-observed)
      download_quality_setting_observed="${2:?missing value for --download-quality-setting-observed}"
      shift 2
      ;;
    --download-quality-label)
      download_quality_label="${2:?missing value for --download-quality-label}"
      shift 2
      ;;
    --download-size-observed)
      download_size_observed="${2:?missing value for --download-size-observed}"
      shift 2
      ;;
    --title-or-content-class-notes)
      title_or_content_class_notes="${2:?missing value for --title-or-content-class-notes}"
      shift 2
      ;;
    --human-notes)
      human_notes="${2:?missing value for --human-notes}"
      shift 2
      ;;
    --overwrite)
      overwrite=1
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

require_token() {
  local key="$1"
  local value="$2"
  if [[ -z "${value}" ]]; then
    fail "missing required value: ${key}"
  fi
  case "${value}" in
    pending|unknown|UNKNOWN|Unknown|tbd|TBD|null|NULL|none|None)
      fail "invalid unresolved value for ${key}: ${value}"
      ;;
  esac
  if (( ! allow_synthetic_fixture )) &&
     [[ "${value,,}" == *synthetic* || "${value,,}" == *fixture* ]]; then
    fail "synthetic/fixture value refused for real evidence ${key}: ${value}"
  fi
  if ! [[ "${value}" =~ ^[A-Za-z0-9._:@%+=,/-]+$ ]]; then
    fail "value for ${key} is not shell/env-safe; use tokens without spaces: ${value}"
  fi
}

optional_token() {
  local key="$1"
  local value="$2"
  [[ -z "${value}" ]] && return 0
  require_token "${key}" "${value}"
}

require_exact() {
  local key="$1"
  local value="$2"
  local expected="$3"
  require_token "${key}" "${value}"
  if [[ "${value}" != "${expected}" ]]; then
    fail "${key} must be '${expected}', got '${value}'"
  fi
}

require_yes() {
  require_exact "$1" "$2" "yes"
}

require_no() {
  require_exact "$1" "$2" "no"
}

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

is_positive_integer() {
  [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

source_count=0
[[ -n "${runtime_artifact}" ]] && source_count=$((source_count + 1))
[[ -n "${runtime_summary}" ]] && source_count=$((source_count + 1))
[[ -n "${runtime_fields}" ]] && source_count=$((source_count + 1))
[[ "${source_count}" == "1" ]] ||
  fail "choose exactly one runtime source: --runtime-artifact, --runtime-summary, or --runtime-fields"

[[ -n "${output_file}" ]] || fail "--output is required"
if [[ -e "${output_file}" && "${overwrite}" != "1" ]]; then
  fail "output exists; use --overwrite to replace: ${output_file}"
fi

case "${playback_mode}" in
  streaming|downloaded|new-download) ;;
  *) fail "--playback-mode must be streaming, downloaded, or new-download" ;;
esac

[[ -x "${apply_helper}" ]] || fail "missing executable apply helper: ${apply_helper}"

require_exact source_gki_baseline "${source_gki_baseline}" "M8.601"
require_exact title_class "${title_class}" "hd-capable"
require_token playback_quality_observed "${playback_quality_observed}"
require_yes video_visible "${video_visible}"
require_yes audio_present "${audio_present}"
require_no black_screen_seen "${black_screen_seen}"
require_no noise_or_static_seen "${noise_or_static_seen}"
require_no hang_or_reboot_seen "${hang_or_reboot_seen}"
require_no abnormal_heat_seen "${abnormal_heat_seen}"
require_yes exit_navigation_tested "${exit_navigation_tested}"
require_token exit_navigation_method_observed "${exit_navigation_method_observed}"
require_token exit_navigation_result_observed "${exit_navigation_result_observed}"
require_no exit_navigation_black_screen_seen "${exit_navigation_black_screen_seen}"
require_no exit_navigation_noise_or_static_seen "${exit_navigation_noise_or_static_seen}"
require_no exit_navigation_display_corruption_seen "${exit_navigation_display_corruption_seen}"
require_no exit_navigation_hang_or_reboot_seen "${exit_navigation_hang_or_reboot_seen}"
require_no exit_navigation_abnormal_heat_seen "${exit_navigation_abnormal_heat_seen}"
require_yes prime_restarted_after_debug_state_change "${prime_restarted_after_debug_state_change}"
require_yes prime_foreground_playback "${prime_foreground_playback}"
require_exact adb_root_state_at_playback "${adb_root_state_at_playback}" "disabled"
optional_token title_or_content_class_notes "${title_or_content_class_notes}"
optional_token human_notes "${human_notes}"

if [[ "${playback_mode}" == "streaming" ]]; then
  download_quality_label="not_applicable"
  download_quality_setting_observed=""
  download_size_observed="not_applicable"
else
  require_token download_quality_setting_observed "${download_quality_setting_observed}"
  if [[ -z "${download_quality_label}" ]]; then
    download_quality_label="${download_quality_setting_observed}"
  fi
  require_token download_quality_label "${download_quality_label}"
  require_token download_size_observed "${download_size_observed}"
fi

if [[ -z "${human_notes}" ]]; then
  if (( allow_synthetic_fixture )); then
    human_notes="synthetic_tooling_fixture_not_closure_evidence"
  else
    human_notes="reviewed_human_observation_imported_by_m9010_helper"
  fi
fi

tmp_human="$(mktemp)"
tmp_merged=""
cleanup() {
  [[ -f "${tmp_human}" ]] && rm -f "${tmp_human}"
  [[ -n "${tmp_merged}" && -f "${tmp_merged}" ]] && rm -f "${tmp_merged}"
  return 0
}
trap cleanup EXIT

{
  cat <<EOF
# Prime Video M9.010-family reviewed human playback env.
# Generated locally by tb321fu_prime_m9010_human_env_prepare.sh.
source_gki_baseline=${source_gki_baseline}
playback_mode=${playback_mode}
title_class=${title_class}
adb_root_state_at_playback=${adb_root_state_at_playback}
prime_restarted_after_debug_state_change=${prime_restarted_after_debug_state_change}
prime_foreground_playback=${prime_foreground_playback}
video_visible=${video_visible}
audio_present=${audio_present}
playback_quality_observed=${playback_quality_observed}
black_screen_seen=${black_screen_seen}
noise_or_static_seen=${noise_or_static_seen}
hang_or_reboot_seen=${hang_or_reboot_seen}
abnormal_heat_seen=${abnormal_heat_seen}
exit_navigation_tested=${exit_navigation_tested}
exit_navigation_method_observed=${exit_navigation_method_observed}
exit_navigation_result_observed=${exit_navigation_result_observed}
exit_navigation_black_screen_seen=${exit_navigation_black_screen_seen}
exit_navigation_noise_or_static_seen=${exit_navigation_noise_or_static_seen}
exit_navigation_display_corruption_seen=${exit_navigation_display_corruption_seen}
exit_navigation_hang_or_reboot_seen=${exit_navigation_hang_or_reboot_seen}
exit_navigation_abnormal_heat_seen=${exit_navigation_abnormal_heat_seen}
EOF
  if [[ "${playback_mode}" == "streaming" ]]; then
    cat <<EOF
download_quality_label=not_applicable
download_size_observed=not_applicable
EOF
  else
    cat <<EOF
download_quality_label=${download_quality_label}
download_quality_setting_observed=${download_quality_setting_observed}
download_size_observed=${download_size_observed}
EOF
  fi
  cat <<EOF
title_or_content_class_notes=${title_or_content_class_notes}
human_notes=${human_notes}
EOF
} >"${tmp_human}"

bash -n "${tmp_human}" >/dev/null ||
  fail "generated base human env is not shell-parseable"

output_dir="$(dirname "${output_file}")"
output_base="$(basename "${output_file}")"
[[ -d "${output_dir}" ]] || fail "output directory does not exist: ${output_dir}"
tmp_merged="$(mktemp "${output_dir}/.${output_base}.tmp.XXXXXX")"
rm -f "${tmp_merged}"

apply_args=(--human-env "${tmp_human}" --output "${tmp_merged}")
if [[ -n "${runtime_artifact}" ]]; then
  apply_args+=(--runtime-artifact "${runtime_artifact}")
elif [[ -n "${runtime_summary}" ]]; then
  apply_args+=(--runtime-summary "${runtime_summary}")
else
  apply_args+=(--runtime-fields "${runtime_fields}")
fi
if (( overwrite )); then
  apply_args+=(--overwrite)
fi

apply_output="$("${apply_helper}" "${apply_args[@]}")"
bash -n "${tmp_merged}" >/dev/null ||
  fail "merged output is not shell-parseable: ${tmp_merged}"

runtime_expected="$(get_value "${tmp_merged}" runtime_expected_runtime_observed)"
runtime_classification="$(get_value "${tmp_merged}" runtime_collector_classification_observed)"
if [[ "${runtime_classification}" != "prime_m8952_crash_watch_player_exit_live_collect" ||
      ( "${runtime_expected}" != "m9010" && "${runtime_expected}" != "m9042" &&
        "${runtime_expected}" != "m9053" && "${runtime_expected}" != "m9088" &&
        "${runtime_expected}" != "m9245" ) ]]; then
  fail "runtime source is not a Prime closure-capable strict M9.010-family contract: classification=${runtime_classification:-missing} expected=${runtime_expected:-missing}"
fi

fully_downloaded_count="$(get_value "${tmp_merged}" runtime_fully_downloaded_signal_count_observed)"
streaming_delivery_count="$(get_value "${tmp_merged}" runtime_streaming_delivery_signal_count_observed)"
widevine_l1_count="$(get_value "${tmp_merged}" runtime_widevine_l1_signal_count_observed)"

case "${playback_mode}" in
  streaming)
    [[ "${fully_downloaded_count}" == "0" ]] ||
      fail "streaming env got downloaded runtime evidence: fully_downloaded=${fully_downloaded_count:-missing}"
    is_positive_integer "${streaming_delivery_count}" ||
      fail "streaming env lacks positive streaming delivery evidence: ${streaming_delivery_count:-missing}"
    ;;
  downloaded|new-download)
    is_positive_integer "${fully_downloaded_count}" ||
      fail "downloaded env lacks positive FullyDownloaded evidence: ${fully_downloaded_count:-missing}"
    [[ "${streaming_delivery_count}" == "0" ]] ||
      fail "downloaded env got streaming runtime evidence: streaming_delivery=${streaming_delivery_count:-missing}"
    is_positive_integer "${widevine_l1_count}" ||
      fail "downloaded env lacks positive Widevine L1 evidence: ${widevine_l1_count:-missing}"
    ;;
esac

mv "${tmp_merged}" "${output_file}"
tmp_merged=""

cat <<EOF
classification=prime_m9010_human_env_prepare_pass
playback_mode=${playback_mode}
output=${output_file}
runtime_classification=${runtime_classification}
runtime_expected_runtime=${runtime_expected}
runtime_fully_downloaded_signal_count=${fully_downloaded_count}
runtime_streaming_delivery_signal_count=${streaming_delivery_count}
runtime_widevine_l1_signal_count=${widevine_l1_count}
allow_synthetic_fixture=${allow_synthetic_fixture}
device_operation=none
apply_helper_result_begin
${apply_output}
apply_helper_result_end
next_pair_check=device/lenovo/kirby/tools/tb321fu_prime_m8876_evidence_check.sh --streaming /path/to/streaming.env --downloaded /path/to/downloaded.env
EOF
