#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_prime_m9010_observation_session.sh --output-dir DIR [options]

Create a Prime M9.010 real-observation session directory. The session contains
copied review envs, a watcher command, a readiness-check command, a packet-local
import dry-run command, a session review command, and a guarded transfer-write
command.

This helper only writes local files. It does not run adb/fastboot, launch apps,
press keys, start playback, clear logcat, build, flash, reboot, wipe data,
transfer packet evidence, or run the final closure audit.

Options:
  --serial SERIAL                Default: HA2C5K1V.
  --packet-dir DIR               Default: active M8.978/M8.997 closure packet.
  --gap-dir DIR                  Default: M9.020 observation gap package.
  --watch-timeout-seconds N      Default: 1800.
  --overwrite                    Replace existing session directory files.
  -h, --help
EOF
}

serial="HA2C5K1V"
packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8978_20260714_062800"
gap_dir="/mnt/ssd2/tb321fu_image_backups/m9020_prime_m9010_observation_gap_package_20260717_215712"
output_dir=""
watch_timeout_seconds="1800"
overwrite=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --gap-dir)
      gap_dir="${2:?missing value for --gap-dir}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --watch-timeout-seconds)
      watch_timeout_seconds="${2:?missing value for --watch-timeout-seconds}"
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

if ! [[ "${watch_timeout_seconds}" =~ ^[1-9][0-9]*$ ]]; then
  echo "--watch-timeout-seconds must be a positive integer" >&2
  exit 2
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="$(cd "${script_dir}/../../../.." && pwd -P)"

required_files=(
  "${packet_dir}/SCHEMA.md"
  "${packet_dir}/prime_m9010_observation_import_command.sh"
  "${gap_dir}/streaming_observation.review.env"
  "${gap_dir}/downloaded_observation.review.env"
  "${script_dir}/tb321fu_prime_m8952_crash_watch_collect.sh"
  "${script_dir}/tb321fu_prime_m9010_readonly_preflight.sh"
  "${script_dir}/tb321fu_prime_m9010_observation_readiness_check.sh"
  "${script_dir}/tb321fu_prime_m9010_session_review.sh"
  "${script_dir}/tb321fu_prime_retest_transfer.sh"
)

for path in "${required_files[@]}"; do
  if [[ ! -e "${path}" ]]; then
    echo "missing required file: ${path}" >&2
    exit 2
  fi
done

if ! grep -q '^schema=post_source_gki_closure_packet_m8825$' "${packet_dir}/SCHEMA.md"; then
  echo "unsupported packet schema: ${packet_dir}/SCHEMA.md" >&2
  exit 2
fi

if [[ -e "${output_dir}" && ! -d "${output_dir}" ]]; then
  echo "output path exists and is not a directory: ${output_dir}" >&2
  exit 2
fi

if [[ -d "${output_dir}" && "${overwrite}" -ne 1 ]]; then
  echo "output directory exists; use --overwrite to replace session files: ${output_dir}" >&2
  exit 2
fi

mkdir -p "${output_dir}"

streaming_env="${output_dir}/streaming_observation.review.env"
downloaded_env="${output_dir}/downloaded_observation.review.env"
watch_artifact_dir="${output_dir}/watch_m9010"
preflight_artifact_dir="${output_dir}/preflight_m9010"
readiness_dir="${output_dir}/readiness_check"
import_dir="${output_dir}/imported_envs"
transfer_dry_run_dir="${output_dir}/transfer_dry_run"
session_review_dir="${output_dir}/session_review"

cp "${gap_dir}/streaming_observation.review.env" "${streaming_env}"
cp "${gap_dir}/downloaded_observation.review.env" "${downloaded_env}"

cat >"${output_dir}/OBSERVATION_CHECKLIST.tsv" <<'EOF'
playback_mode	field	required_value
streaming	prime_restarted_after_debug_state_change	yes
streaming	prime_foreground_playback	yes
streaming	video_visible	yes
streaming	audio_present	yes
streaming	playback_quality_observed	reviewed_token
streaming	black_screen_seen	no
streaming	noise_or_static_seen	no
streaming	hang_or_reboot_seen	no
streaming	abnormal_heat_seen	no
streaming	exit_navigation_tested	yes
streaming	exit_navigation_method_observed	reviewed_token
streaming	exit_navigation_result_observed	reviewed_token
streaming	exit_navigation_black_screen_seen	no
streaming	exit_navigation_noise_or_static_seen	no
streaming	exit_navigation_display_corruption_seen	no
streaming	exit_navigation_hang_or_reboot_seen	no
streaming	exit_navigation_abnormal_heat_seen	no
downloaded	prime_restarted_after_debug_state_change	yes
downloaded	prime_foreground_playback	yes
downloaded	video_visible	yes
downloaded	audio_present	yes
downloaded	playback_quality_observed	reviewed_token
downloaded	download_quality_setting_observed	reviewed_token
downloaded	download_size_observed	reviewed_token
downloaded	black_screen_seen	no
downloaded	noise_or_static_seen	no
downloaded	hang_or_reboot_seen	no
downloaded	abnormal_heat_seen	no
downloaded	exit_navigation_tested	yes
downloaded	exit_navigation_method_observed	reviewed_token
downloaded	exit_navigation_result_observed	reviewed_token
downloaded	exit_navigation_black_screen_seen	no
downloaded	exit_navigation_noise_or_static_seen	no
downloaded	exit_navigation_display_corruption_seen	no
downloaded	exit_navigation_hang_or_reboot_seen	no
downloaded	exit_navigation_abnormal_heat_seen	no
EOF

cat >"${output_dir}/preflight_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
device/lenovo/kirby/tools/tb321fu_prime_m9010_readonly_preflight.sh \\
  --serial "${serial}" \\
  --timeout-seconds 1 \\
  --artifact-dir "${preflight_artifact_dir}"
EOF

cat >"${output_dir}/start_watcher_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
device/lenovo/kirby/tools/tb321fu_prime_m8952_crash_watch_collect.sh \\
  --serial "${serial}" \\
  --expected-runtime m9010 \\
  --timeout-seconds "${watch_timeout_seconds}" \\
  --interval-seconds 1 \\
  --exit-grace-seconds 3 \\
  --collect-on-timeout \\
  --artifact-dir "${watch_artifact_dir}"
EOF

cat >"${output_dir}/readiness_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
device/lenovo/kirby/tools/tb321fu_prime_m9010_observation_readiness_check.sh \\
  --streaming "${streaming_env}" \\
  --downloaded "${downloaded_env}" \\
  --output-dir "${readiness_dir}" \\
  --require-ready
EOF

cat >"${output_dir}/import_dry_run_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${packet_dir}/prime_m9010_observation_import_command.sh" \\
  --streaming-observation "${streaming_env}" \\
  --downloaded-observation "${downloaded_env}" \\
  --output-dir "${import_dir}" \\
  --packet-dir "${packet_dir}" \\
  --overwrite
EOF

cat >"${output_dir}/session_review_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
device/lenovo/kirby/tools/tb321fu_prime_m9010_session_review.sh \\
  --session-dir "${output_dir}" \\
  --output-dir "${session_review_dir}" \\
  --require-ready
EOF

cat >"${output_dir}/transfer_write_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
if [[ "\${I_REVIEWED_M9010_PRIME_IMPORT:-}" != "yes" ]]; then
  cat >&2 <<'NOTE'
Refusing to write Prime evidence into the real packet.
Set I_REVIEWED_M9010_PRIME_IMPORT=yes only after reviewing:
  1. readiness_check/summary.env is ready=yes
  2. imported_envs/prime_evidence_check.txt is pass/pending0/fail0
  3. imported_envs/prime_transfer_dry_run.txt is a dry-run pass
NOTE
  exit 2
fi
device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh \\
  --packet-dir "${packet_dir}" \\
  --streaming "${import_dir}/prime_streaming/human_playback_result.env" \\
  --downloaded "${import_dir}/prime_downloaded/human_playback_result.env" \\
  --write \\
  --overwrite
EOF

chmod +x \
  "${output_dir}/preflight_command.sh" \
  "${output_dir}/start_watcher_command.sh" \
  "${output_dir}/readiness_check_command.sh" \
  "${output_dir}/import_dry_run_command.sh" \
  "${output_dir}/session_review_command.sh" \
  "${output_dir}/transfer_write_command.sh"

cat >"${output_dir}/README.md" <<EOF
# Prime M9.010 Observation Session

This session is for real Prime streaming/downloaded observation on the active
M9.010 runtime.

Order:

1. Run \`./preflight_command.sh\` if the device state may have changed.
2. Run \`./start_watcher_command.sh\`.
3. While the watcher is running, perform current non-root Prime streaming and
   downloaded/new-download playback and exit/navigation checks on the device.
4. Replace every \`pending\` value in:
   - \`${streaming_env}\`
   - \`${downloaded_env}\`
5. Run \`./readiness_check_command.sh\`.
6. Run \`./import_dry_run_command.sh\`.
7. Run \`./session_review_command.sh\` for one readiness/import/transfer dry-run
   review summary.
8. Only after reviewing readiness/import/transfer dry-run output, run
   \`I_REVIEWED_M9010_PRIME_IMPORT=yes ./transfer_write_command.sh\`.

This setup helper did not run device commands, launch apps, transfer evidence,
or run final audit.
EOF

find "${output_dir}" -maxdepth 1 -type f -print0 | sort -z | xargs -0 sha256sum >"${output_dir}/sha256.txt"

cat >"${output_dir}/summary.env" <<EOF
timestamp=$(date -Is)
classification=prime_m9010_observation_session_written
output_dir=${output_dir}
packet_dir=${packet_dir}
gap_dir=${gap_dir}
serial=${serial}
watch_timeout_seconds=${watch_timeout_seconds}
streaming_review_env=${streaming_env}
downloaded_review_env=${downloaded_env}
preflight_command=${output_dir}/preflight_command.sh
start_watcher_command=${output_dir}/start_watcher_command.sh
readiness_check_command=${output_dir}/readiness_check_command.sh
import_dry_run_command=${output_dir}/import_dry_run_command.sh
session_review_command=${output_dir}/session_review_command.sh
transfer_write_command=${output_dir}/transfer_write_command.sh
observation_checklist=${output_dir}/OBSERVATION_CHECKLIST.tsv
readme=${output_dir}/README.md
device_operation=none
adb_operation=none
fastboot_operation=none
build_operation=none
flash_operation=none
reboot_operation=none
transfer_operation=none
final_audit_operation=none
next_step=run_start_watcher_then_fill_review_envs_then_session_review_then_guarded_transfer
EOF

cat "${output_dir}/summary.env"
