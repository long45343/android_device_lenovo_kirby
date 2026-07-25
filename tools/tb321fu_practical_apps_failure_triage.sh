#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_practical_apps_failure_triage.sh --artifact-dir DIR [--output-dir DIR]

Classify an existing representative practical-app hardening artifact. This
helper is offline/local only. It does not use adb, fastboot, launch apps,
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
  output_dir="${artifact_dir}/practical_apps_failure_triage"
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
  printf '## app_crash_anr_reboot\n'
  grep -RInaE 'FATAL EXCEPTION|AndroidRuntime|ANR|Application Not Responding|crash|has died|Force finishing|tombstone|reboot|watchdog' "${artifact_dir}" 2>/dev/null | head -n 260 || true
  printf '\n## representative_apps\n'
  grep -RInaE '1Password|onepassword|com\.onepassword|Firefox|firefox|org\.mozilla|AdGuard|adguard|Kindle|kindle|com\.amazon\.kindle|Prime|prime|com\.amazon\.avod' "${artifact_dir}" 2>/dev/null | head -n 260 || true
  printf '\n## network_background_notifications\n'
  grep -RInaE 'network|wifi|cell|connectivity|background|resume|notification|download|VPN|vpn|AdGuard' "${artifact_dir}" 2>/dev/null | head -n 260 || true
  printf '\n## usb_accessories\n'
  grep -RInaE 'USB|usb|DAC|dac|audio device|mouse|keyboard|storage|mtp|vold|InputDevice|HID|mass storage' "${artifact_dir}" 2>/dev/null | head -n 260 || true
  printf '\n## bluetooth_hfp_audio\n'
  grep -RInaE 'Bluetooth|bluetooth|HFP|hfp|SCO|sco|headset|handsfree|AudioRecord|AudioTrack|audioserver|voice' "${artifact_dir}" 2>/dev/null | head -n 260 || true
} >"${focused_matches}"

wrapper_classification="$(kv_from_summary classification)"
scenario="$(kv_from_summary scenario)"
exit_code="$(kv_from_summary exit_code)"

failure_marker_count="$(count_regex 'classification=.*(fail|fatal|invalid|blocked|refused|regression|nonzero)|status=.*fail|human_status=fail|crash_anr_reboot_seen=(yes|true|1)|ui_breakage_seen=(yes|true|1)|persistent_high_cpu_seen=(yes|true|1)')"
crash_count="$(count_regex 'FATAL EXCEPTION|AndroidRuntime|ANR|Application Not Responding|crash|has died|Force finishing|tombstone|reboot|watchdog')"
onepassword_count="$(count_regex '1Password|onepassword|com\.onepassword')"
firefox_count="$(count_regex 'Firefox|firefox|org\.mozilla')"
adguard_count="$(count_regex 'AdGuard|adguard|VPN|vpn')"
kindle_count="$(count_regex 'Kindle|kindle|com\.amazon\.kindle')"
prime_ui_count="$(count_regex 'Prime|prime|com\.amazon\.avod')"
network_count="$(count_regex 'network|wifi|connectivity|download|VPN|vpn')"
background_count="$(count_regex 'background|resume|notification')"
usb_count="$(count_regex 'USB|usb|DAC|dac|mouse|keyboard|storage|vold|InputDevice|HID|mass storage')"
bluetooth_hfp_count="$(count_regex 'Bluetooth|bluetooth|HFP|hfp|SCO|sco|headset|handsfree|voice')"

classification="practical_apps_failure_triage_insufficient_signal"
primary_suspect="unknown"
next_action="collect_or_review_practical_app_artifact_and_fill_observed_workflow_fields"

if [[ "${wrapper_classification}" == "practical_apps_refused_prime_media_boundary" ]]; then
  classification="practical_apps_failure_triage_prime_media_boundary_refused"
  primary_suspect="prime_protected_playback_boundary"
  next_action="use_prime_protected_playback_runbook_for_media_playback_or_rerun_with_non_protected_prime_ui_only"
elif [[ "${crash_count}" != "0" ]]; then
  classification="practical_apps_failure_triage_app_crash_anr_or_reboot"
  primary_suspect="app_runtime_crash_anr_or_system_reboot"
  next_action="inspect_crash_anr_stack_and_affected_package_before_framework_or_vendor_changes"
elif [[ "${usb_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="practical_apps_failure_triage_usb_accessory_workflow"
  primary_suspect="usb_accessory_subworkflow"
  next_action="split_usb_dac_mouse_keyboard_storage_observations_and_retest_only_failed_subflow"
elif [[ "${bluetooth_hfp_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="practical_apps_failure_triage_bluetooth_hfp_workflow"
  primary_suspect="bluetooth_hfp_voice_or_audio_route"
  next_action="inspect_hfp_sco_audio_route_and_voice_app_logs_before_generic_bluetooth_changes"
elif [[ "${network_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="practical_apps_failure_triage_network_or_vpn_workflow"
  primary_suspect="network_transition_or_vpn_filtering"
  next_action="separate_firefox_adguard_network_transition_from_app_ui_failures"
elif [[ "${background_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="practical_apps_failure_triage_background_resume_notification"
  primary_suspect="background_resume_or_notification_flow"
  next_action="inspect_activity_lifecycle_background_restriction_and_notification_state"
elif [[ "${failure_marker_count}" == "0" ]]; then
  classification="practical_apps_failure_triage_no_failure_marker_needs_human_review"
  primary_suspect="human_closure_template_pending"
  next_action="review_artifact_and_fill_package_versions_and_observed_workflow_fields"
fi

dominant_app="none"
max_count=0
for item in \
  "onepassword:${onepassword_count}" \
  "firefox:${firefox_count}" \
  "adguard:${adguard_count}" \
  "kindle:${kindle_count}" \
  "prime_non_protected_ui:${prime_ui_count}"; do
  name="${item%%:*}"
  count="${item##*:}"
  if [[ "${count}" =~ ^[0-9]+$ ]] && (( count > max_count )); then
    max_count="${count}"
    dominant_app="${name}"
  fi
done

cat >"${summary_file}" <<EOF
timestamp=$(date -Is)
classification=${classification}
artifact_dir=${artifact_dir}
output_dir=${output_dir}
wrapper_classification=${wrapper_classification:-missing}
scenario=${scenario:-missing}
exit_code=${exit_code:-missing}
failure_marker_count=${failure_marker_count}
crash_anr_reboot_match_count=${crash_count}
onepassword_match_count=${onepassword_count}
firefox_match_count=${firefox_count}
adguard_match_count=${adguard_count}
kindle_match_count=${kindle_count}
prime_non_protected_ui_match_count=${prime_ui_count}
network_match_count=${network_count}
background_notification_match_count=${background_count}
usb_accessory_match_count=${usb_count}
bluetooth_hfp_match_count=${bluetooth_hfp_count}
dominant_app=${dominant_app}
primary_suspect=${primary_suspect}
focused_matches=${focused_matches}
artifact_files=${files_index}
next_action=${next_action}
device_operation=none
EOF

cat "${summary_file}"
