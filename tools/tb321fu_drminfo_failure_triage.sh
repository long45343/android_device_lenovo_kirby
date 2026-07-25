#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_drminfo_failure_triage.sh --artifact-dir DIR [--output-dir DIR]

Classify an existing DRM Info / Widevine post-source-GKI visual-session
artifact. This helper is offline/local only. It does not use adb, fastboot,
launch apps, collect logs, build, flash, reboot, wipe, or mutate device state.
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
  output_dir="${artifact_dir}/drminfo_failure_triage"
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
  find "${artifact_dir}" -maxdepth 4 -type f -printf '%p\t%s\n' 2>/dev/null | sort
} >"${files_index}"

{
  printf '## fatal_or_process_death\n'
  grep -RInaE 'FATAL EXCEPTION|AndroidRuntime|Force finishing .*com\.androidfung\.drminfo|Process .*com\.androidfung\.drminfo.*(has died|crash|died)|crash_dump|tombstone' "${artifact_dir}" 2>/dev/null | head -n 220 || true
  printf '\n## dynamite_ads_gms_webview\n'
  grep -RInaE 'Dynamite|Chimera|AdsFdrDynamite|ClassLoader referenced unknown path|Failed to validate PathClassLoader|ClassNotFoundException|NoClassDefFoundError|DynamiteLoader|WebView|webview|Gms|GMS' "${artifact_dir}" 2>/dev/null | head -n 220 || true
  printf '\n## drm_widevine_oemcrypto\n'
  grep -RInaE 'Widevine|widevine|WVCdm|OEMCrypto|oemcrypto|MediaDrm|Drm|drm|security level|HDCP|hdcp' "${artifact_dir}" 2>/dev/null | head -n 220 || true
  printf '\n## ui_focus_display\n'
  grep -RInaE 'mCurrentFocus|mFocusedApp|topResumedActivity|Displayed com\.androidfung\.drminfo|blank|broken|ANR|Input dispatching timed out' "${artifact_dir}" 2>/dev/null | head -n 220 || true
} >"${focused_matches}"

wrapper_classification="$(kv_from_summary classification)"
collector_classification="$(kv_from_summary collector_classification)"
collector_exit_code="$(kv_from_summary collector_exit_code)"
fatal_count="$(count_regex 'FATAL EXCEPTION|AndroidRuntime|Force finishing .*com\.androidfung\.drminfo|Process .*com\.androidfung\.drminfo.*(has died|crash|died)|crash_dump|tombstone')"
dynamite_failure_count="$(count_regex 'AdsFdrDynamite|ClassLoader referenced unknown path|Failed to validate PathClassLoader|ClassNotFoundException|NoClassDefFoundError|DynamiteLoaderV2Impl: Failed|Failed to instantiate dynamite module|Failed to load module descriptor')"
dynamite_positive_count="$(count_regex 'DynamitePackage: Instantiated singleton DynamitePackage|DynamitePackage: Instantiating com\.google\.android\.gms\.ads\.Chimera')"
displayed_count="$(count_regex 'Displayed com\.androidfung\.drminfo/\.MobileActivity')"
widevine_count="$(count_regex 'Widevine|widevine|WVCdm|OEMCrypto|oemcrypto|MediaDrm|security level|HDCP|hdcp')"
focus_count="$(count_regex 'com\.androidfung\.drminfo')"

classification="drminfo_failure_triage_insufficient_signal"
primary_suspect="unknown"
next_action="collect_or_review_drminfo_visual_session_artifact_and_human_screen_result"

case "${collector_classification}" in
  drminfo_launch_refused_prime_foreground)
    classification="drminfo_failure_triage_prime_foreground_refused"
    primary_suspect="prime_protected_playback_boundary"
    next_action="rerun_drminfo_session_when_prime_playeractivity_is_not_foreground"
    ;;
  drminfo_ads_remote_module_missing)
    classification="drminfo_failure_triage_gms_ads_dynamite_missing"
    primary_suspect="gms_ads_dynamite_module_state"
    next_action="refresh_or_repopulate_gms_ads_dynamite_module_then_retest_drminfo"
    ;;
  drminfo_ads_remote_multidex_boundary|drminfo_ads_remote_classesdex_boundary_not_present)
    classification="drminfo_failure_triage_gms_ads_dynamite_loader_boundary"
    primary_suspect="gms_ads_dynamite_loader_or_multidex"
    next_action="inspect_dynamite_loader_classpath_and_package_state_before_drm_changes"
    ;;
  drminfo_ads_dynamite_launch_positive)
    if [[ "${widevine_count}" != "0" && "${displayed_count}" != "0" ]]; then
      classification="drminfo_failure_triage_launch_positive_needs_human_values"
      primary_suspect="human_visual_value_capture_pending"
      next_action="fill_drminfo_app_visible_widevine_hdcp_values_and_no_blank_or_broken_ui"
    else
      classification="drminfo_failure_triage_launch_positive_visual_still_pending"
      primary_suspect="visual_confirmation_pending"
      next_action="human_confirm_ui_and_record_widevine_security_level_and_hdcp_values"
    fi
    ;;
esac

if [[ "${fatal_count}" != "0" ]]; then
  classification="drminfo_failure_triage_app_fatal_or_process_death"
  primary_suspect="drminfo_app_or_runtime_dependency_crash"
  next_action="inspect_fatal_stack_and_package_dependency_before_widevine_changes"
elif [[ "${classification}" == "drminfo_failure_triage_insufficient_signal" && "${dynamite_failure_count}" != "0" ]]; then
  classification="drminfo_failure_triage_gms_ads_dynamite_failure"
  primary_suspect="gms_ads_dynamite_or_webview_dependency"
  next_action="inspect_ads_dynamite_webview_gms_state_before_drm_changes"
elif [[ "${classification}" == "drminfo_failure_triage_insufficient_signal" && "${widevine_count}" != "0" && "${focus_count}" != "0" ]]; then
  classification="drminfo_failure_triage_drm_values_visible_in_artifact"
  primary_suspect="human_template_not_filled"
  next_action="copy_observed_widevine_security_level_and_hdcp_values_into_closure_template"
fi

cat >"${summary_file}" <<EOF
timestamp=$(date -Is)
classification=${classification}
artifact_dir=${artifact_dir}
output_dir=${output_dir}
wrapper_classification=${wrapper_classification:-missing}
collector_classification=${collector_classification:-missing}
collector_exit_code=${collector_exit_code:-missing}
fatal_or_process_death_count=${fatal_count}
dynamite_failure_count=${dynamite_failure_count}
dynamite_positive_count=${dynamite_positive_count}
displayed_activity_count=${displayed_count}
widevine_or_hdcp_match_count=${widevine_count}
drminfo_focus_match_count=${focus_count}
primary_suspect=${primary_suspect}
focused_matches=${focused_matches}
artifact_files=${files_index}
next_action=${next_action}
device_operation=none
EOF

cat "${summary_file}"
