#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_gate7_from_packet.sh --packet-dir DIR --output FILE [options]

Required observed detail options:
  --camera-detail VALUE
  --speaker-detail VALUE
  --bluetooth-detail VALUE
  --usb-detail VALUE
  --folio-detail VALUE

Options:
  --gate7-artifact VALUE       Default: output file path.
  --overwrite
  --allow-synthetic-fixture    Only for tooling smoke fixtures.
  -h, --help

Generate a strict Gate 7 final_gate7_result.env from an already pass-ready
closure packet. The helper first runs Prime, DRM Info, location, Google Play,
power/thermal, practical-app, and safe-path evidence checkers. It refuses to
write Gate 7 output unless every required gate checker passes and every core
human-facing detail value is explicit.

This is local-only. It does not use adb, fastboot, launch apps, reboot, build,
flash, wipe data, or modify the device.
USAGE
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
packet_dir=""
output_file=""
gate7_artifact=""
overwrite=0
allow_synthetic_fixture=0
camera_detail=""
speaker_detail=""
bluetooth_detail=""
usb_detail=""
folio_detail=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --output)
      output_file="${2:?missing value for --output}"
      shift 2
      ;;
    --gate7-artifact)
      gate7_artifact="${2:?missing value for --gate7-artifact}"
      shift 2
      ;;
    --camera-detail)
      camera_detail="${2:?missing value for --camera-detail}"
      shift 2
      ;;
    --speaker-detail)
      speaker_detail="${2:?missing value for --speaker-detail}"
      shift 2
      ;;
    --bluetooth-detail)
      bluetooth_detail="${2:?missing value for --bluetooth-detail}"
      shift 2
      ;;
    --usb-detail)
      usb_detail="${2:?missing value for --usb-detail}"
      shift 2
      ;;
    --folio-detail)
      folio_detail="${2:?missing value for --folio-detail}"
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
    pending|unknown|UNKNOWN|Unknown|tbd|TBD|null|NULL|none|None|not_applicable|n/a|N/A)
      fail "invalid unresolved value for ${key}: ${value}"
      ;;
  esac
  if (( ! allow_synthetic_fixture )) &&
     [[ "${value,,}" == *synthetic* || "${value,,}" == *fixture* ]]; then
    fail "synthetic/fixture value refused for real Gate 7 ${key}: ${value}"
  fi
  if ! [[ "${value}" =~ ^[A-Za-z0-9._:@%+=,/-]+$ ]]; then
    fail "value for ${key} is not shell/env-safe; use tokens without spaces: ${value}"
  fi
}

[[ -n "${packet_dir}" ]] || fail "--packet-dir is required"
[[ -n "${output_file}" ]] || fail "--output is required"
[[ -d "${packet_dir}" ]] || fail "packet directory missing: ${packet_dir}"
[[ -f "${packet_dir}/SCHEMA.md" ]] || fail "packet SCHEMA.md missing: ${packet_dir}/SCHEMA.md"
schema_value="$(sed -n 's/^schema=//p' "${packet_dir}/SCHEMA.md" | tail -n 1)"
[[ "${schema_value}" == "post_source_gki_closure_packet_m8825" ]] ||
  fail "unexpected packet schema: ${schema_value:-missing}"

require_token camera_detail "${camera_detail}"
require_token speaker_detail "${speaker_detail}"
require_token bluetooth_detail "${bluetooth_detail}"
require_token usb_detail "${usb_detail}"
require_token folio_detail "${folio_detail}"
if [[ -z "${gate7_artifact}" ]]; then
  gate7_artifact="${output_file}"
fi
require_token gate7_artifact "${gate7_artifact}"

if [[ -e "${output_file}" && "${overwrite}" != "1" ]]; then
  fail "output exists; use --overwrite to replace: ${output_file}"
fi
output_dir="$(dirname "${output_file}")"
output_base="$(basename "${output_file}")"
[[ -d "${output_dir}" ]] || fail "output directory does not exist: ${output_dir}"
check_dir="${output_dir}/gate7_from_packet_checks"
mkdir -p "${check_dir}"

run_check() {
  local name="$1"
  shift
  local out="${check_dir}/${name}.txt"
  set +e
  "$@" >"${out}" 2>&1
  local rc=$?
  set -e
  local classification fail_count pending_count
  classification="$(sed -n 's/^classification=//p' "${out}" | tail -n 1)"
  fail_count="$(sed -n 's/^fail_count=//p' "${out}" | tail -n 1)"
  pending_count="$(sed -n 's/^pending_count=//p' "${out}" | tail -n 1)"
  if [[ "${rc}" != "0" ||
        -z "${classification}" ||
        ! "${fail_count}" =~ ^[0-9]+$ ||
        ! "${pending_count}" =~ ^[0-9]+$ ||
        "${classification}" != *_pass ||
        "${fail_count}" != "0" ||
        "${pending_count}" != "0" ]]; then
    cat >"${check_dir}/failure.env" <<EOF
classification=gate7_from_packet_precheck_fail
failed_gate=${name}
failed_output=${out}
failed_rc=${rc}
failed_classification=${classification:-missing}
failed_fail_count=${fail_count:-missing}
failed_pending_count=${pending_count:-missing}
device_operation=none
EOF
    cat "${check_dir}/failure.env" >&2
    exit 2
  fi
}

run_check prime \
  "${script_dir}/tb321fu_prime_m8876_evidence_check.sh" \
  --streaming "${packet_dir}/prime_streaming/human_playback_result.env" \
  --downloaded "${packet_dir}/prime_downloaded/human_playback_result.env"
run_check drminfo \
  "${script_dir}/tb321fu_drminfo_evidence_check.sh" \
  --env "${packet_dir}/drminfo/human_visual_confirmation_template.env"
run_check location \
  "${script_dir}/tb321fu_location_evidence_check.sh" \
  --env "${packet_dir}/location/human_location_closure_result.env"
run_check google_play \
  "${script_dir}/tb321fu_google_play_evidence_check.sh" \
  --env "${packet_dir}/google_play_language_install_update/human_play_result_template.env"
run_check power_thermal \
  "${script_dir}/tb321fu_power_thermal_evidence_check.sh" \
  --env "${packet_dir}/power_thermal/human_closure_result.env"
run_check practical_apps \
  "${script_dir}/tb321fu_practical_apps_evidence_check.sh" \
  --env "${packet_dir}/practical_apps/practical_apps_closure_result.env"
run_check safe_path \
  "${script_dir}/tb321fu_safe_path_evidence_check.sh" \
  --env "${packet_dir}/safe_path/human_safe_path_result.env"

tmp_output="$(mktemp "${output_dir}/.${output_base}.tmp.XXXXXX")"
cleanup() {
  [[ -n "${tmp_output:-}" && -f "${tmp_output}" ]] && rm -f "${tmp_output}"
  return 0
}
trap cleanup EXIT

cat >"${tmp_output}" <<EOF
# Strict Gate 7 all-pass closure generated from pass-ready packet checks.
closure_status=pass
gate7_artifact=${gate7_artifact}
camera=yes
camera_observed_detail=${camera_detail}
speaker=yes
speaker_observed_detail=${speaker_detail}
bluetooth=yes
bluetooth_observed_detail=${bluetooth_detail}
usb=yes
usb_observed_detail=${usb_detail}
folio=yes
folio_observed_detail=${folio_detail}
bluetooth_hfp_voice_workflow=yes
usb_accessory_workflows=yes
usb_dac_audio_workflow=yes
usb_mouse_workflow=yes
usb_keyboard_workflow=yes
usb_storage_workflow=yes
observed_field_contracts_reviewed=yes
drminfo_observed_values_reviewed=yes
prime_observed_quality_reviewed=yes
google_play_observed_package_versions_reviewed=yes
location_observed_network_fused_reviewed=yes
power_observed_duration_cycle_reviewed=yes
practical_apps_observed_workflows_reviewed=yes
safe_path_observed_invariants_reviewed=yes
summary_failures=0
summary_pending=0
all_pass=yes
notes=generated_from_packet_pass_ready_checks
EOF

bash -n "${tmp_output}" >/dev/null ||
  fail "generated Gate 7 env is not shell-parseable"
"${script_dir}/tb321fu_gate7_evidence_check.sh" --env "${tmp_output}" \
  >"${check_dir}/generated_gate7_check.txt"
mv "${tmp_output}" "${output_file}"
tmp_output=""

find "${check_dir}" -type f -print0 | sort -z | xargs -0 sha256sum >"${check_dir}/sha256.txt"

cat <<EOF
classification=gate7_from_packet_pass
packet_dir=${packet_dir}
output=${output_file}
check_dir=${check_dir}
gate7_artifact=${gate7_artifact}
device_operation=none
EOF
