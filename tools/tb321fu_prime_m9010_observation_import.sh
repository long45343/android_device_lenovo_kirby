#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9010_observation_import.sh --write-templates DIR [--overwrite]
  tb321fu_prime_m9010_observation_import.sh --streaming-observation FILE --downloaded-observation FILE --output-dir DIR [options]

Options:
  --streaming-runtime-fields FILE    Default: accepted M9.010 streaming fields.
                                     May be replaced with current M9.042/M9.053 fields.
  --downloaded-runtime-fields FILE   Default: accepted M9.010 downloaded fields.
                                     May be replaced with current M9.042/M9.053 fields.
  --packet-dir DIR                   Also run Prime transfer dry-run against packet.
  --overwrite                        Replace existing generated files.
  --allow-synthetic-fixture          Only for tooling smoke fixtures.
  -h, --help

This local helper imports two short reviewed human-observation env files and
creates Prime streaming/downloaded human_playback_result.env files through the
strict M9.010-family helper. It does not use adb, fastboot, launch apps, reboot,
build, flash, wipe data, or modify the device. If --packet-dir is supplied,
transfer is dry-run only.
USAGE
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "${script_dir}/../../../.." && pwd)"
prepare_helper="${script_dir}/tb321fu_prime_m9010_human_env_prepare.sh"
checker="${script_dir}/tb321fu_prime_m8876_evidence_check.sh"
transfer_helper="${script_dir}/tb321fu_prime_retest_transfer.sh"
default_streaming_fields="/mnt/ssd2/tb321fu_image_backups/m9013_prime_m9010_closure_contract_20260715_024015/runtime_fields_streaming_m9010.env"
default_downloaded_fields="/mnt/ssd2/tb321fu_image_backups/m9013_prime_m9010_closure_contract_20260715_024015/runtime_fields_downloaded_m9010.env"

write_templates_dir=""
streaming_observation=""
downloaded_observation=""
output_dir=""
packet_dir=""
streaming_runtime_fields="${default_streaming_fields}"
downloaded_runtime_fields="${default_downloaded_fields}"
overwrite=0
allow_synthetic_fixture=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --write-templates)
      write_templates_dir="${2:?missing value for --write-templates}"
      shift 2
      ;;
    --streaming-observation)
      streaming_observation="${2:?missing value for --streaming-observation}"
      shift 2
      ;;
    --downloaded-observation)
      downloaded_observation="${2:?missing value for --downloaded-observation}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --streaming-runtime-fields)
      streaming_runtime_fields="${2:?missing value for --streaming-runtime-fields}"
      shift 2
      ;;
    --downloaded-runtime-fields)
      downloaded_runtime_fields="${2:?missing value for --downloaded-runtime-fields}"
      shift 2
      ;;
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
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

write_file_checked() {
  local path="$1"
  if [[ -e "${path}" && "${overwrite}" != "1" ]]; then
    fail "output exists; use --overwrite to replace: ${path}"
  fi
}

write_templates() {
  local dir="$1"
  mkdir -p "${dir}"
  write_file_checked "${dir}/streaming_observation.env"
  write_file_checked "${dir}/downloaded_observation.env"
  write_file_checked "${dir}/README.md"

  cat >"${dir}/streaming_observation.env" <<'EOF'
# Prime streaming reviewed human observation input for M9.010-family env preparation.
# Replace every pending value with a shell/env-safe token, then import with
# tb321fu_prime_m9010_observation_import.sh.
title_class=hd-capable
adb_root_state_at_playback=disabled
prime_restarted_after_debug_state_change=pending
prime_foreground_playback=pending
video_visible=pending
audio_present=pending
playback_quality_observed=pending
black_screen_seen=pending
noise_or_static_seen=pending
hang_or_reboot_seen=pending
abnormal_heat_seen=pending
exit_navigation_tested=pending
exit_navigation_method_observed=pending
exit_navigation_result_observed=pending
exit_navigation_black_screen_seen=pending
exit_navigation_noise_or_static_seen=pending
exit_navigation_display_corruption_seen=pending
exit_navigation_hang_or_reboot_seen=pending
exit_navigation_abnormal_heat_seen=pending
title_or_content_class_notes=
human_notes=
EOF

  cat >"${dir}/downloaded_observation.env" <<'EOF'
# Prime downloaded/new-download reviewed human observation input for M9.010-family env
# preparation. Use playback_mode=downloaded or playback_mode=new-download.
playback_mode=downloaded
title_class=hd-capable
adb_root_state_at_playback=disabled
prime_restarted_after_debug_state_change=pending
prime_foreground_playback=pending
video_visible=pending
audio_present=pending
playback_quality_observed=pending
download_quality_setting_observed=pending
download_size_observed=pending
download_quality_label=
black_screen_seen=pending
noise_or_static_seen=pending
hang_or_reboot_seen=pending
abnormal_heat_seen=pending
exit_navigation_tested=pending
exit_navigation_method_observed=pending
exit_navigation_result_observed=pending
exit_navigation_black_screen_seen=pending
exit_navigation_noise_or_static_seen=pending
exit_navigation_display_corruption_seen=pending
exit_navigation_hang_or_reboot_seen=pending
exit_navigation_abnormal_heat_seen=pending
title_or_content_class_notes=
human_notes=
EOF

  cat >"${dir}/README.md" <<EOF
# Prime M9.010-family observation import templates

Fill:

\`\`\`text
${dir}/streaming_observation.env
${dir}/downloaded_observation.env
\`\`\`

Then run:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_m9010_observation_import.sh \\
  --streaming-observation ${dir}/streaming_observation.env \\
  --downloaded-observation ${dir}/downloaded_observation.env \\
  --output-dir /path/to/prime_m9010_real_env_import \\
  --packet-dir /mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8978_20260714_062800
\`\`\`

This helper writes local env files and runs transfer dry-run only.
EOF

  cat <<EOF
classification=prime_m9010_observation_templates_written
template_dir=${dir}
streaming_template=${dir}/streaming_observation.env
downloaded_template=${dir}/downloaded_observation.env
readme=${dir}/README.md
device_operation=none
EOF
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

require_observation_file() {
  local label="$1"
  local file="$2"
  [[ -f "${file}" ]] || fail "${label} observation file missing: ${file}"
  bash -n "${file}" >/dev/null ||
    fail "${label} observation file is not shell-parseable: ${file}"
}

require_value() {
  local file="$1"
  local key="$2"
  local value
  value="$(get_value "${file}" "${key}")"
  if [[ -z "${value}" ]]; then
    fail "missing required observation key '${key}' in ${file}"
  fi
  printf '%s' "${value}"
}

optional_value() {
  local file="$1"
  local key="$2"
  get_value "${file}" "${key}"
}

common_prepare_args_from() {
  local file="$1"
  printf '%s\0%s\0' --title-class "$(require_value "${file}" title_class)"
  printf '%s\0%s\0' --playback-quality-observed "$(require_value "${file}" playback_quality_observed)"
  printf '%s\0%s\0' --video-visible "$(require_value "${file}" video_visible)"
  printf '%s\0%s\0' --audio-present "$(require_value "${file}" audio_present)"
  printf '%s\0%s\0' --black-screen-seen "$(require_value "${file}" black_screen_seen)"
  printf '%s\0%s\0' --noise-or-static-seen "$(require_value "${file}" noise_or_static_seen)"
  printf '%s\0%s\0' --hang-or-reboot-seen "$(require_value "${file}" hang_or_reboot_seen)"
  printf '%s\0%s\0' --abnormal-heat-seen "$(require_value "${file}" abnormal_heat_seen)"
  printf '%s\0%s\0' --exit-navigation-tested "$(require_value "${file}" exit_navigation_tested)"
  printf '%s\0%s\0' --exit-navigation-method-observed "$(require_value "${file}" exit_navigation_method_observed)"
  printf '%s\0%s\0' --exit-navigation-result-observed "$(require_value "${file}" exit_navigation_result_observed)"
  printf '%s\0%s\0' --exit-navigation-black-screen-seen "$(require_value "${file}" exit_navigation_black_screen_seen)"
  printf '%s\0%s\0' --exit-navigation-noise-or-static-seen "$(require_value "${file}" exit_navigation_noise_or_static_seen)"
  printf '%s\0%s\0' --exit-navigation-display-corruption-seen "$(require_value "${file}" exit_navigation_display_corruption_seen)"
  printf '%s\0%s\0' --exit-navigation-hang-or-reboot-seen "$(require_value "${file}" exit_navigation_hang_or_reboot_seen)"
  printf '%s\0%s\0' --exit-navigation-abnormal-heat-seen "$(require_value "${file}" exit_navigation_abnormal_heat_seen)"
  printf '%s\0%s\0' --prime-restarted-after-debug-state-change "$(require_value "${file}" prime_restarted_after_debug_state_change)"
  printf '%s\0%s\0' --prime-foreground-playback "$(require_value "${file}" prime_foreground_playback)"
  printf '%s\0%s\0' --adb-root-state-at-playback "$(require_value "${file}" adb_root_state_at_playback)"
  local notes
  notes="$(optional_value "${file}" title_or_content_class_notes)"
  if [[ -n "${notes}" ]]; then
    printf '%s\0%s\0' --title-or-content-class-notes "${notes}"
  fi
  notes="$(optional_value "${file}" human_notes)"
  if [[ -n "${notes}" ]]; then
    printf '%s\0%s\0' --human-notes "${notes}"
  fi
}

if [[ -n "${write_templates_dir}" ]]; then
  if [[ -n "${streaming_observation}" || -n "${downloaded_observation}" || -n "${output_dir}" ]]; then
    fail "--write-templates cannot be combined with import arguments"
  fi
  write_templates "${write_templates_dir}"
  exit 0
fi

[[ -n "${streaming_observation}" ]] || fail "--streaming-observation is required"
[[ -n "${downloaded_observation}" ]] || fail "--downloaded-observation is required"
[[ -n "${output_dir}" ]] || fail "--output-dir is required"
[[ -x "${prepare_helper}" ]] || fail "missing executable prepare helper: ${prepare_helper}"
[[ -x "${checker}" ]] || fail "missing executable Prime checker: ${checker}"
[[ -f "${streaming_runtime_fields}" ]] || fail "streaming runtime fields missing: ${streaming_runtime_fields}"
[[ -f "${downloaded_runtime_fields}" ]] || fail "downloaded runtime fields missing: ${downloaded_runtime_fields}"
require_observation_file streaming "${streaming_observation}"
require_observation_file downloaded "${downloaded_observation}"

mkdir -p "${output_dir}/prime_streaming" "${output_dir}/prime_downloaded"
streaming_out="${output_dir}/prime_streaming/human_playback_result.env"
downloaded_out="${output_dir}/prime_downloaded/human_playback_result.env"
if [[ "${overwrite}" != "1" ]]; then
  [[ ! -e "${streaming_out}" ]] || fail "output exists; use --overwrite: ${streaming_out}"
  [[ ! -e "${downloaded_out}" ]] || fail "output exists; use --overwrite: ${downloaded_out}"
fi

mapfile -d '' streaming_common_args < <(common_prepare_args_from "${streaming_observation}")
mapfile -d '' downloaded_common_args < <(common_prepare_args_from "${downloaded_observation}")

streaming_args=(
  --playback-mode streaming
  --runtime-fields "${streaming_runtime_fields}"
  --output "${streaming_out}"
  "${streaming_common_args[@]}"
)
downloaded_mode="$(optional_value "${downloaded_observation}" playback_mode)"
if [[ -z "${downloaded_mode}" ]]; then
  downloaded_mode="downloaded"
fi
downloaded_args=(
  --playback-mode "${downloaded_mode}"
  --runtime-fields "${downloaded_runtime_fields}"
  --output "${downloaded_out}"
  "${downloaded_common_args[@]}"
  --download-quality-setting-observed "$(require_value "${downloaded_observation}" download_quality_setting_observed)"
  --download-size-observed "$(require_value "${downloaded_observation}" download_size_observed)"
)
download_quality_label="$(optional_value "${downloaded_observation}" download_quality_label)"
if [[ -n "${download_quality_label}" ]]; then
  downloaded_args+=(--download-quality-label "${download_quality_label}")
fi
if (( overwrite )); then
  streaming_args+=(--overwrite)
  downloaded_args+=(--overwrite)
fi
if (( allow_synthetic_fixture )); then
  streaming_args+=(--allow-synthetic-fixture)
  downloaded_args+=(--allow-synthetic-fixture)
fi

"${prepare_helper}" "${streaming_args[@]}" >"${output_dir}/prime_streaming/prepare.txt"
"${prepare_helper}" "${downloaded_args[@]}" >"${output_dir}/prime_downloaded/prepare.txt"
"${checker}" --streaming "${streaming_out}" --downloaded "${downloaded_out}" \
  >"${output_dir}/prime_evidence_check.txt"

transfer_status="not_requested"
transfer_dry_run_path="not_requested"
if [[ -n "${packet_dir}" ]]; then
  [[ -x "${transfer_helper}" ]] || fail "missing executable transfer helper: ${transfer_helper}"
  transfer_dry_run_path="${output_dir}/prime_transfer_dry_run.txt"
  "${transfer_helper}" \
    --packet-dir "${packet_dir}" \
    --streaming "${streaming_out}" \
    --downloaded "${downloaded_out}" \
    >"${transfer_dry_run_path}"
  transfer_status="dry_run_pass"
fi

find "${output_dir}" -type f -print0 | sort -z | xargs -0 sha256sum >"${output_dir}/sha256.txt"

cat >"${output_dir}/summary.txt" <<EOF
classification=prime_m9010_observation_import_pass
streaming_observation=${streaming_observation}
downloaded_observation=${downloaded_observation}
streaming_runtime_fields=${streaming_runtime_fields}
downloaded_runtime_fields=${downloaded_runtime_fields}
streaming_env=${streaming_out}
downloaded_env=${downloaded_out}
prime_evidence_check=${output_dir}/prime_evidence_check.txt
transfer_status=${transfer_status}
transfer_dry_run=${transfer_dry_run_path}
sha256=${output_dir}/sha256.txt
allow_synthetic_fixture=${allow_synthetic_fixture}
device_operation=none
EOF

cat "${output_dir}/summary.txt"
