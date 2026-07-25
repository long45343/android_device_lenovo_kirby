#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_gate7_evidence_check.sh [options]

Options:
  --env FILE   Gate 7 final_gate7_result.env.
  -h, --help   Show this help.

Default file is the clean M8.861 closure-packet Gate 7 evidence template.

This checker validates pass-ready strict Gate 7 all-pass evidence values. It
checks the packet env fields only; it does not replace the Gate 7 audit artifact
or final closure audit.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
env_file="${packet_dir}/gate7/final_gate7_result.env"

while (($#)); do
  case "$1" in
    --env)
      env_file="${2:?missing --env value}"
      shift 2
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
    END { if (!found) exit 1 }
  ' "${file}" 2>/dev/null || true
}

is_yes() {
  case "$1" in
    yes|pass) return 0 ;;
    *) return 1 ;;
  esac
}

is_observed() {
  case "$1" in
    ""|pending|not_applicable) return 1 ;;
    *) return 0 ;;
  esac
}

fail_count=0
pending_count=0

record_fail() {
  local key="$1" value="$2" expected="$3"
  fail_count=$((fail_count + 1))
  printf 'FAIL\tgate7\t%s\tvalue=%s\texpected=%s\n' "${key}" "${value}" "${expected}"
}

record_pending() {
  local key="$1"
  pending_count=$((pending_count + 1))
  printf 'PENDING\tgate7\t%s\n' "${key}"
}

require_value() {
  local key="$1" expected="$2" value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if [[ "${value}" != "${expected}" ]]; then
    record_fail "${key}" "${value}" "${expected}"
  fi
}

require_yes() {
  local key="$1" value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if ! is_yes "${value}"; then
    record_fail "${key}" "${value}" "yes_or_pass"
  fi
}

require_observed() {
  local key="$1" value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if ! is_observed "${value}"; then
    record_fail "${key}" "${value}" "observed_non_empty_value"
  fi
}

require_yes_and_detail() {
  local key="$1" detail_key="$2"
  require_yes "${key}"
  require_observed "${detail_key}"
}

if [[ ! -f "${env_file}" ]]; then
  record_fail "file" "${env_file}" "existing_env_file"
else
  require_value "closure_status" "pass"
  require_observed "gate7_artifact"
  require_yes_and_detail "camera" "camera_observed_detail"
  require_yes_and_detail "speaker" "speaker_observed_detail"
  require_yes_and_detail "bluetooth" "bluetooth_observed_detail"
  require_yes_and_detail "usb" "usb_observed_detail"
  require_yes_and_detail "folio" "folio_observed_detail"
  require_yes "bluetooth_hfp_voice_workflow"
  require_yes "usb_accessory_workflows"
  require_yes "usb_dac_audio_workflow"
  require_yes "usb_mouse_workflow"
  require_yes "usb_keyboard_workflow"
  require_yes "usb_storage_workflow"
  require_yes "observed_field_contracts_reviewed"
  require_yes "drminfo_observed_values_reviewed"
  require_yes "prime_observed_quality_reviewed"
  require_yes "google_play_observed_package_versions_reviewed"
  require_yes "location_observed_network_fused_reviewed"
  require_yes "power_observed_duration_cycle_reviewed"
  require_yes "practical_apps_observed_workflows_reviewed"
  require_yes "safe_path_observed_invariants_reviewed"
  require_value "summary_failures" "0"
  require_value "summary_pending" "0"
  require_yes "all_pass"
fi

classification="gate7_evidence_check_pass"
if ((fail_count > 0 || pending_count > 0)); then
  classification="gate7_evidence_check_fail"
fi

cat <<EOF_SUMMARY
classification=${classification}
env_file=${env_file}
fail_count=${fail_count}
pending_count=${pending_count}
gate7_artifact_required=strict_gate7_all_pass_artifact
packet_section=gate7
EOF_SUMMARY

if ((fail_count > 0 || pending_count > 0)); then
  exit 1
fi
