#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_practical_apps_evidence_check.sh [options]

Options:
  --env FILE   Practical apps practical_apps_closure_result.env.
  -h, --help   Show this help.

Default file is the clean M8.861 closure-packet practical-apps evidence template.

This checker validates pass-ready representative practical apps and accessory
workflow evidence values. It does not prove runtime behavior by itself; pair it
with the practical-apps wrapper artifact and human observation.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
env_file="${packet_dir}/practical_apps/practical_apps_closure_result.env"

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
  printf 'FAIL\tpractical_apps\t%s\tvalue=%s\texpected=%s\n' "${key}" "${value}" "${expected}"
}

record_pending() {
  local key="$1"
  pending_count=$((pending_count + 1))
  printf 'PENDING\tpractical_apps\t%s\n' "${key}"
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

require_pair() {
  local positive_key="$1" observed_key="$2"
  require_yes "${positive_key}"
  require_observed "${observed_key}"
}

if [[ ! -f "${env_file}" ]]; then
  record_fail "file" "${env_file}" "existing_env_file"
else
  require_value "closure_status" "pass"
  require_observed "practical_app_package_versions_observed"
  require_pair "onepassword_workflow_positive" "onepassword_workflow_observed"
  require_pair "firefox_workflow_positive" "firefox_workflow_observed"
  require_pair "adguard_workflow_positive" "adguard_workflow_observed"
  require_pair "kindle_workflow_positive" "kindle_workflow_observed"
  require_pair "prime_non_protected_ui_positive" "prime_non_protected_ui_observed"
  require_pair "notifications_or_background_resume_positive" "notifications_or_background_resume_observed"
  require_pair "network_transition_positive" "network_transition_observed"
  require_pair "usb_accessory_workflows_positive" "usb_accessory_workflows_observed"
  require_pair "usb_dac_audio_workflow_positive" "usb_dac_audio_workflow_observed"
  require_pair "usb_mouse_workflow_positive" "usb_mouse_workflow_observed"
  require_pair "usb_keyboard_workflow_positive" "usb_keyboard_workflow_observed"
  require_pair "usb_storage_workflow_positive" "usb_storage_workflow_observed"
  require_pair "bluetooth_hfp_voice_workflow_positive" "bluetooth_hfp_voice_workflow_observed"
  require_yes "no_app_specific_regression"
fi

classification="practical_apps_evidence_check_pass"
if ((fail_count > 0 || pending_count > 0)); then
  classification="practical_apps_evidence_check_fail"
fi

cat <<EOF_SUMMARY
classification=${classification}
env_file=${env_file}
fail_count=${fail_count}
pending_count=${pending_count}
practical_apps_artifact_required=practical_apps_session_artifact
packet_section=practical_apps
EOF_SUMMARY

if ((fail_count > 0 || pending_count > 0)); then
  exit 1
fi
