#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_refresh_closure_packet_sidecars.sh --packet-dir DIR [--overwrite]

Refresh non-evidence helper sidecars in an existing TB321FU post-source-GKI
closure packet. This writes packet-local wrapper scripts and a sidecar refresh
summary only. It does not modify gate env evidence, run adb/fastboot, launch
apps, build, flash, reboot, wipe data, or run closure transfer/audit.

Written files:
  prime_m9010_human_env_prepare_command.sh
  prime_m9010_observation_import_command.sh
  gate7_from_packet_command.sh
  SIDECAR_REFRESH_M9019.env

Options:
  --overwrite  Replace existing sidecar files.
  -h, --help
EOF
}

packet_dir=""
overwrite=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --packet-dir)
      packet_dir="${2:-}"
      shift 2
      ;;
    --overwrite)
      overwrite=1
      shift
      ;;
    -h|--help)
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

if [[ -z "${packet_dir}" ]]; then
  echo "--packet-dir is required" >&2
  usage >&2
  exit 2
fi

if [[ ! -d "${packet_dir}" ]]; then
  echo "packet_dir is not a directory: ${packet_dir}" >&2
  exit 2
fi

schema_file="${packet_dir}/SCHEMA.md"
if [[ ! -f "${schema_file}" ]]; then
  echo "missing packet schema: ${schema_file}" >&2
  exit 2
fi

if ! grep -q '^schema=post_source_gki_closure_packet_m8825$' "${schema_file}"; then
  echo "unsupported or missing closure packet schema in ${schema_file}" >&2
  exit 2
fi

for required_dir in prime_streaming prime_downloaded gate7; do
  if [[ ! -d "${packet_dir}/${required_dir}" ]]; then
    echo "missing required packet section: ${packet_dir}/${required_dir}" >&2
    exit 2
  fi
done

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
repo_root="$(cd "${script_dir}/../../../.." && pwd -P)"

write_file() {
  local path="$1"
  if [[ -e "${path}" && "${overwrite}" -ne 1 ]]; then
    echo "refusing to replace existing sidecar without --overwrite: ${path}" >&2
    exit 2
  fi
  mkdir -p "$(dirname "${path}")"
  local tmp
  tmp="$(mktemp "${path}.tmp.XXXXXX")"
  cat >"${tmp}"
  mv "${tmp}" "${path}"
}

human_prepare_command="${packet_dir}/prime_m9010_human_env_prepare_command.sh"
observation_import_command="${packet_dir}/prime_m9010_observation_import_command.sh"
gate7_from_packet_command="${packet_dir}/gate7_from_packet_command.sh"
summary_file="${packet_dir}/SIDECAR_REFRESH_M9019.env"

write_file "${human_prepare_command}" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}

case "\${1:-}" in
  -h|--help|help)
    device/lenovo/kirby/tools/tb321fu_prime_m9010_human_env_prepare.sh --help
    exit 0
    ;;
esac

if [[ "\$#" -lt 6 ]]; then
  cat >&2 <<'USAGE'
Usage:
  prime_m9010_human_env_prepare_command.sh --playback-mode streaming --runtime-artifact DIR --output FILE [human observation options]
  prime_m9010_human_env_prepare_command.sh --playback-mode downloaded --runtime-artifact DIR --output FILE [human observation options]
  prime_m9010_human_env_prepare_command.sh --playback-mode new-download --runtime-artifact DIR --output FILE [human observation options]

Runtime source may also be --runtime-summary FILE or --runtime-fields FILE.
This wrapper refuses root-enabled, unresolved, synthetic-by-default, and
delivery-mismatched values before writing a final Prime env.
USAGE
  exit 2
fi

device/lenovo/kirby/tools/tb321fu_prime_m9010_human_env_prepare.sh "\$@"
EOF

write_file "${observation_import_command}" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}

case "\${1:-}" in
  -h|--help|help)
    device/lenovo/kirby/tools/tb321fu_prime_m9010_observation_import.sh --help
    exit 0
    ;;
esac

if [[ "\$#" -lt 2 ]]; then
  cat >&2 <<'USAGE'
Usage:
  prime_m9010_observation_import_command.sh --write-templates DIR [--overwrite]
  prime_m9010_observation_import_command.sh --streaming-observation FILE --downloaded-observation FILE --output-dir DIR [helper options]

The import helper creates Prime streaming/downloaded human_playback_result.env
files from short reviewed observation envs, then runs the Prime checker. With
--packet-dir it also runs Prime transfer dry-run only.
USAGE
  exit 2
fi

device/lenovo/kirby/tools/tb321fu_prime_m9010_observation_import.sh "\$@"
EOF

write_file "${gate7_from_packet_command}" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}

if [[ "\${1:-}" == "-h" || "\${1:-}" == "--help" || "\${1:-}" == "help" ]]; then
  device/lenovo/kirby/tools/tb321fu_gate7_from_packet.sh --help
  exit 0
fi

packet_dir="\${1:-${packet_dir}}"
output="\${2:-\${packet_dir}/gate7/final_gate7_result.env}"

if [[ -z "\${GATE7_CAMERA_DETAIL:-}" ||
      -z "\${GATE7_SPEAKER_DETAIL:-}" ||
      -z "\${GATE7_BLUETOOTH_DETAIL:-}" ||
      -z "\${GATE7_USB_DETAIL:-}" ||
      -z "\${GATE7_FOLIO_DETAIL:-}" ]]; then
  cat >&2 <<'NOTE'
Provide explicit observed detail tokens with environment variables:
  GATE7_CAMERA_DETAIL
  GATE7_SPEAKER_DETAIL
  GATE7_BLUETOOTH_DETAIL
  GATE7_USB_DETAIL
  GATE7_FOLIO_DETAIL

Example:
  GATE7_CAMERA_DETAIL=observed_camera_photo_video \\
  GATE7_SPEAKER_DETAIL=observed_speaker_audio \\
  GATE7_BLUETOOTH_DETAIL=observed_bluetooth_media_hfp \\
  GATE7_USB_DETAIL=observed_usb_port0_accessory_set \\
  GATE7_FOLIO_DETAIL=observed_folio_sleep_wake \\
  ./gate7_from_packet_command.sh /path/to/packet /path/to/final_gate7_result.env
NOTE
  exit 2
fi

device/lenovo/kirby/tools/tb321fu_gate7_from_packet.sh \\
  --packet-dir "\${packet_dir}" \\
  --output "\${output}" \\
  --camera-detail "\${GATE7_CAMERA_DETAIL}" \\
  --speaker-detail "\${GATE7_SPEAKER_DETAIL}" \\
  --bluetooth-detail "\${GATE7_BLUETOOTH_DETAIL}" \\
  --usb-detail "\${GATE7_USB_DETAIL}" \\
  --folio-detail "\${GATE7_FOLIO_DETAIL}" \\
  --overwrite
EOF

chmod +x "${human_prepare_command}" "${observation_import_command}" "${gate7_from_packet_command}"

human_prepare_sha256="$(sha256sum "${human_prepare_command}" | awk '{print $1}')"
observation_import_sha256="$(sha256sum "${observation_import_command}" | awk '{print $1}')"
gate7_from_packet_sha256="$(sha256sum "${gate7_from_packet_command}" | awk '{print $1}')"

write_file "${summary_file}" <<EOF
timestamp=$(date -Is)
classification=closure_packet_sidecar_refresh_pass
packet_dir=${packet_dir}
schema=post_source_gki_closure_packet_m8825
sidecar_refresh_non_evidence_only=yes
device_operation=none
adb_operation=none
fastboot_operation=none
build_operation=none
flash_operation=none
reboot_operation=none
evidence_env_modified=no
prime_m9010_human_env_prepare_command=${human_prepare_command}
prime_m9010_human_env_prepare_command_sha256=${human_prepare_sha256}
prime_m9010_observation_import_command=${observation_import_command}
prime_m9010_observation_import_command_sha256=${observation_import_sha256}
gate7_from_packet_command=${gate7_from_packet_command}
gate7_from_packet_command_sha256=${gate7_from_packet_sha256}
prime_observation_import_status=M9.017_ready_packet_local_wrapper_refreshed
gate7_from_packet_status=M9.018_ready_packet_local_wrapper_refreshed
expected_real_packet_status=prime_streaming_downloaded_pending_until_reviewed_real_human_envs_are_transferred
EOF

cat "${summary_file}"
