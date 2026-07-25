#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_google_play_failure_triage.sh --artifact-dir DIR [--output-dir DIR]

Classify an existing Google Play language/install/update hardening artifact.
This helper is offline/local only. It does not use adb, fastboot, launch apps,
collect logs, build, flash, reboot, wipe, or mutate device state.
USAGE
}

artifact_dir=""
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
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

if [[ -z "${artifact_dir}" ]]; then
  echo "--artifact-dir is required" >&2
  usage >&2
  exit 2
fi

if [[ ! -d "${artifact_dir}" ]]; then
  echo "artifact directory missing: ${artifact_dir}" >&2
  exit 2
fi

if [[ -z "${output_dir}" ]]; then
  output_dir="${artifact_dir}/google_play_failure_triage"
fi

mkdir -p "${output_dir}"

summary_file="${output_dir}/triage_summary.env"
focused_matches="${output_dir}/focused_matches.txt"
files_index="${output_dir}/artifact_files.tsv"

kv_from_summary() {
  local key="$1"
  local file="${artifact_dir}/summary.txt"
  if [[ -f "${file}" ]]; then
    sed -n "s/^${key}=//p" "${file}" | tail -n 1
  fi
}

count_regex() {
  local regex="$1"
  grep -RInaE "${regex}" "${artifact_dir}" 2>/dev/null | wc -l | tr -d ' '
}

{
  printf 'path\tsize\n'
  find "${artifact_dir}" -maxdepth 5 -type f -printf '%p\t%s\n' 2>/dev/null | sort
} >"${files_index}"

{
  printf '## locale_language\n'
  grep -RInaE 'locale|language|Japanese|japanese|ja-JP|ja_JP|system_language_japanese|play_store_ui_japanese' "${artifact_dir}" 2>/dev/null | head -n 240 || true
  printf '\n## install_update_packageinstaller\n'
  grep -RInaE 'install|update|PackageInstaller|PackageInstallerService|Install|INSTALL_FAILED|PackageManager|PackageManagerService|staged|session|download|pending' "${artifact_dir}" 2>/dev/null | head -n 260 || true
  printf '\n## play_store_gms_account_network\n'
  grep -RInaE 'com\.android\.vending|Phonesky|Play Store|Finsky|Gms|GMS|Google Play services|account|auth|network|connectivity|HTTP|download' "${artifact_dir}" 2>/dev/null | head -n 260 || true
  printf '\n## crash_anr_reboot\n'
  grep -RInaE 'FATAL EXCEPTION|AndroidRuntime|ANR|crash|has died|Force finishing|tombstone|reboot|watchdog' "${artifact_dir}" 2>/dev/null | head -n 220 || true
} >"${focused_matches}"

wrapper_classification="$(kv_from_summary classification)"
scenario="$(kv_from_summary scenario)"
exit_code="$(kv_from_summary exit_code)"

failure_marker_count="$(count_regex 'classification=.*(fail|fatal|invalid|blocked|refused|regression|nonzero)|status=.*fail|INSTALL_FAILED|Failure|failed|error|Exception|result=.*(fail|blocked)')"
locale_count="$(count_regex 'locale|language|Japanese|japanese|ja-JP|ja_JP|system_language_japanese|play_store_ui_japanese')"
install_count="$(count_regex 'install|PackageInstaller|INSTALL_FAILED|PackageManager|session')"
update_count="$(count_regex 'update|updated_package|update_version|real_update|pending_update_availability')"
vending_gms_count="$(count_regex 'com\.android\.vending|Phonesky|Finsky|Gms|GMS|Google Play services')"
account_network_count="$(count_regex 'account|auth|network|connectivity|HTTP|download|timeout')"
crash_count="$(count_regex 'FATAL EXCEPTION|AndroidRuntime|ANR|crash|has died|Force finishing|tombstone|reboot|watchdog')"
pending_update_count="$(count_regex 'real_update_available=pending|update_result=pending|pending_update_availability|no update|No update')"

classification="google_play_failure_triage_insufficient_signal"
primary_suspect="unknown"
next_action="collect_or_review_google_play_artifact_and_fill_observed_package_version_fields"

if [[ "${pending_update_count}" != "0" && "${scenario}" == "update-window" ]]; then
  classification="google_play_failure_triage_update_availability_pending"
  primary_suspect="external_update_availability"
  next_action="wait_for_real_installed_app_update_before_final_closure"
elif [[ "${crash_count}" != "0" ]]; then
  classification="google_play_failure_triage_play_store_or_gms_crash"
  primary_suspect="play_store_gms_or_packageinstaller_crash"
  next_action="inspect_crash_stack_and_package_state_before_locale_or_network_changes"
elif [[ "${install_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="google_play_failure_triage_new_install_or_packageinstaller"
  primary_suspect="packageinstaller_package_manager_install_flow"
  next_action="inspect_install_session_packageinstaller_packagemanager_and_storage_state"
elif [[ "${update_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="google_play_failure_triage_real_update_flow"
  primary_suspect="play_store_update_flow_or_packageinstaller_update_session"
  next_action="inspect_update_session_before_after_versions_and_packageinstaller_logs"
elif [[ "${locale_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="google_play_failure_triage_language_or_locale"
  primary_suspect="system_locale_or_play_store_language_state"
  next_action="inspect_locale_resource_and_play_store_language_cache_before_install_changes"
elif [[ "${account_network_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="google_play_failure_triage_account_or_network"
  primary_suspect="google_account_auth_or_network_download_state"
  next_action="separate_account_auth_network_download_failure_from_packageinstaller_failure"
elif [[ "${failure_marker_count}" == "0" ]]; then
  classification="google_play_failure_triage_no_failure_marker_needs_human_review"
  primary_suspect="human_template_pending"
  next_action="review_artifact_and_fill_japanese_ui_install_package_update_package_version_fields"
fi

cat >"${summary_file}" <<EOF
timestamp=$(date -Is)
classification=${classification}
artifact_dir=${artifact_dir}
output_dir=${output_dir}
wrapper_classification=${wrapper_classification:-missing}
scenario=${scenario:-missing}
exit_code=${exit_code:-missing}
failure_marker_count=${failure_marker_count}
locale_language_match_count=${locale_count}
install_packageinstaller_match_count=${install_count}
update_flow_match_count=${update_count}
vending_gms_match_count=${vending_gms_count}
account_network_match_count=${account_network_count}
crash_anr_reboot_match_count=${crash_count}
pending_update_availability_match_count=${pending_update_count}
primary_suspect=${primary_suspect}
focused_matches=${focused_matches}
artifact_files=${files_index}
next_action=${next_action}
device_operation=none
EOF

cat "${summary_file}"
