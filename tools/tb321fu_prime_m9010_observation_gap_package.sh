#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_prime_m9010_observation_gap_package.sh --output-dir DIR [options]

Create a review-only Prime M9.010 observation gap package. The package lists
the human fields still needed for real streaming/downloaded closure envs, writes
pending draft observation envs, and records old partial downloaded observations
as reference-only values.

Options:
  --packet-dir DIR              Default: active M8.978/M8.997 closure packet.
  --downloaded-partial FILE     Default: M9.003 downloaded partial env.
  --overwrite                   Replace existing output files.
  -h, --help

This helper does not write closure evidence, transfer envs, run adb/fastboot,
launch apps, build, flash, reboot, wipe data, or run the final closure audit.
EOF
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8978_20260714_062800"
downloaded_partial="/mnt/ssd2/tb321fu_image_backups/m9003_human_observation_import_20260714_210945/prime_downloaded_human_partial.env"
output_dir=""
overwrite=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --downloaded-partial)
      downloaded_partial="${2:?missing value for --downloaded-partial}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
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

if [[ -z "${output_dir}" ]]; then
  echo "--output-dir is required" >&2
  usage >&2
  exit 2
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="$(cd "${script_dir}/../../../.." && pwd -P)"
import_helper="${script_dir}/tb321fu_prime_m9010_observation_import.sh"

required_packet_files=(
  "${packet_dir}/SCHEMA.md"
  "${packet_dir}/prime_streaming/human_playback_result.env"
  "${packet_dir}/prime_downloaded/human_playback_result.env"
  "${packet_dir}/prime_m9010_observation_import_command.sh"
)

for path in "${required_packet_files[@]}"; do
  if [[ ! -e "${path}" ]]; then
    echo "missing required packet file: ${path}" >&2
    exit 2
  fi
done

if ! grep -q '^schema=post_source_gki_closure_packet_m8825$' "${packet_dir}/SCHEMA.md"; then
  echo "unsupported packet schema: ${packet_dir}/SCHEMA.md" >&2
  exit 2
fi

if [[ ! -f "${downloaded_partial}" ]]; then
  echo "downloaded partial not found: ${downloaded_partial}" >&2
  exit 2
fi

if [[ -e "${output_dir}" && ! -d "${output_dir}" ]]; then
  echo "output path exists and is not a directory: ${output_dir}" >&2
  exit 2
fi

if [[ -d "${output_dir}" && "${overwrite}" -ne 1 ]]; then
  echo "output directory exists; use --overwrite to refresh helper-generated files: ${output_dir}" >&2
  exit 2
fi
mkdir -p "${output_dir}"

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
  download_quality_setting_observed
  download_size_observed
)

write_streaming_draft() {
  local out="$1"
  cat >"${out}" <<'EOF'
# Review-only Prime streaming observation draft for M9.010.
# Replace every pending value after a current non-root foreground streaming run.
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
title_or_content_class_notes=M9.010_streaming_current_runtime_required
human_notes=review_draft_not_closure_evidence
EOF
}

write_downloaded_draft() {
  local out="$1"
  cat >"${out}" <<EOF
# Review-only Prime downloaded/new-download observation draft for M9.010.
# Prior downloaded observations are comments only because the old partial env is
# not the current M9.010 downloaded runtime/content binding.
playback_mode=downloaded
title_class=hd-capable
adb_root_state_at_playback=disabled
EOF

  for key in "${common_fields[@]}"; do
    local prior
    prior="$(get_value "${downloaded_partial}" "${key}")"
    if [[ -n "${prior}" && "${prior}" != "pending" ]]; then
      printf '# prior_downloaded_partial_%s=%s\n' "${key}" "${prior}" >>"${out}"
    fi
    printf '%s=pending\n' "${key}" >>"${out}"
  done

  for key in "${download_fields[@]}"; do
    local prior
    prior="$(get_value "${downloaded_partial}" "${key}")"
    if [[ -n "${prior}" && "${prior}" != "pending" ]]; then
      printf '# prior_downloaded_partial_%s=%s\n' "${key}" "${prior}" >>"${out}"
    fi
    printf '%s=pending\n' "${key}" >>"${out}"
  done

  local prior_label
  prior_label="$(get_value "${downloaded_partial}" download_quality_label)"
  if [[ -n "${prior_label}" && "${prior_label}" != "pending" ]]; then
    printf '# prior_downloaded_partial_download_quality_label=%s\n' "${prior_label}" >>"${out}"
  fi

  cat >>"${out}" <<'EOF'
download_quality_label=
title_or_content_class_notes=M9.010_downloaded_or_new_download_current_runtime_required
human_notes=review_draft_not_closure_evidence
EOF
}

write_gap_report() {
  local out="$1"
  {
    printf 'playback_mode\tfield\tcurrent_required_value\tprior_downloaded_partial_value\tstatus\tnext_action\n'
    for key in "${common_fields[@]}"; do
      printf 'streaming\t%s\treviewed_current_value\t\tmissing\tobserve current M9.010 non-root streaming playback and exit\n' "${key}"
    done
    for key in "${common_fields[@]}" "${download_fields[@]}"; do
      local prior
      prior="$(get_value "${downloaded_partial}" "${key}")"
      if [[ -n "${prior}" && "${prior}" != "pending" ]]; then
        printf 'downloaded\t%s\treviewed_current_value\t%s\treconfirm_required\told partial value is reference only; reconfirm on current M9.010 downloaded/new-download playback\n' "${key}" "${prior}"
      else
        printf 'downloaded\t%s\treviewed_current_value\t%s\tmissing\tobserve current M9.010 downloaded/new-download playback and exit\n' "${key}" "${prior:-missing}"
      fi
    done
    local prior_label
    prior_label="$(get_value "${downloaded_partial}" download_quality_label)"
    printf 'downloaded\tdownload_quality_label\toptional_current_value\t%s\toptional\tcopy only if current UI label is reviewed\n' "${prior_label:-missing}"
  } >"${out}"
}

write_readme() {
  local out="$1"
  cat >"${out}" <<EOF
# Prime M9.010 Observation Gap Package

This package is review-only. It intentionally leaves observation env values as
\`pending\` until a current M9.010 non-root foreground Prime playback run is
reviewed.

Files:

\`\`\`text
streaming_observation.review.env
downloaded_observation.review.env
gap_report.tsv
downloaded_partial_reference.env
\`\`\`

Check readiness after every pending value is replaced:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_m9010_observation_readiness_check.sh \\
  --streaming ${output_dir}/streaming_observation.review.env \\
  --downloaded ${output_dir}/downloaded_observation.review.env \\
  --output-dir ${output_dir}/readiness_check \\
  --require-ready
\`\`\`

Then use the packet-local import helper:

\`\`\`bash
${packet_dir}/prime_m9010_observation_import_command.sh \\
  --streaming-observation ${output_dir}/streaming_observation.review.env \\
  --downloaded-observation ${output_dir}/downloaded_observation.review.env \\
  --output-dir /mnt/ssd2/tb321fu_image_backups/prime_m9010_real_env_import_<timestamp> \\
  --packet-dir ${packet_dir}
\`\`\`

That command writes local generated envs and transfer dry-run only. It does not
write into the real packet.
EOF
}

streaming_draft="${output_dir}/streaming_observation.review.env"
downloaded_draft="${output_dir}/downloaded_observation.review.env"
gap_report="${output_dir}/gap_report.tsv"
readme="${output_dir}/README.md"
summary="${output_dir}/summary.env"
partial_copy="${output_dir}/downloaded_partial_reference.env"

if [[ -e "${output_dir}/_must_not_import" ]]; then
  if [[ "${overwrite}" -ne 1 ]]; then
    echo "draft import scratch directory exists; use --overwrite to refresh: ${output_dir}/_must_not_import" >&2
    exit 2
  fi
  rm -rf "${output_dir}/_must_not_import"
fi

write_streaming_draft "${streaming_draft}"
write_downloaded_draft "${downloaded_draft}"
write_gap_report "${gap_report}"
write_readme "${readme}"
cp "${downloaded_partial}" "${partial_copy}"

# Prove that the drafts are not accidentally import-ready.
set +e
"${import_helper}" \
  --streaming-observation "${streaming_draft}" \
  --downloaded-observation "${downloaded_draft}" \
  --output-dir "${output_dir}/_must_not_import" \
  --packet-dir "${packet_dir}" \
  >"${output_dir}/draft_import_attempt.out" \
  2>"${output_dir}/draft_import_attempt.err"
draft_import_rc=$?
set -e

streaming_pending_count="${#common_fields[@]}"
downloaded_pending_count=$((${#common_fields[@]} + ${#download_fields[@]}))
reference_value_count="$(awk -F= '
  $0 ~ /^[[:space:]]*#/ { next }
  $2 != "" && $2 != "pending" { count++ }
  END { print count + 0 }
' "${downloaded_partial}")"

cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=prime_m9010_observation_gap_package_written
packet_dir=${packet_dir}
output_dir=${output_dir}
device_operation=none
adb_operation=none
fastboot_operation=none
build_operation=none
flash_operation=none
reboot_operation=none
closure_evidence_written=no
transfer_operation=none
streaming_review_env=${streaming_draft}
downloaded_review_env=${downloaded_draft}
gap_report=${gap_report}
downloaded_partial_reference=${partial_copy}
readme=${readme}
streaming_pending_count=${streaming_pending_count}
downloaded_pending_count=${downloaded_pending_count}
downloaded_partial_reference_value_count=${reference_value_count}
draft_import_attempt_rc=${draft_import_rc}
draft_import_expected_rc=2
draft_import_ready=no
next_step=replace_pending_values_after_current_m9010_prime_streaming_and_downloaded_review_then_run_packet_local_import_helper
EOF

cat "${summary}"
