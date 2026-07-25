#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_power_thermal_failure_triage.sh --artifact-dir DIR [--output-dir DIR]

Classify an existing power/thermal/charging/suspend-resume hardening artifact.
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
  output_dir="${artifact_dir}/power_thermal_failure_triage"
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
  {
    grep -RInaE \
      --exclude-dir='power_thermal_failure_triage*' \
      --exclude-dir="$(basename "${output_dir}")" \
      "${regex}" "${artifact_dir}" 2>/dev/null || true
  } | wc -l | tr -d ' '
}

grep_artifact() {
  local regex="$1"
  grep -RInaE \
    --exclude-dir='power_thermal_failure_triage*' \
    --exclude-dir="$(basename "${output_dir}")" \
    "${regex}" "${artifact_dir}" 2>/dev/null || true
}

{
  printf 'path\tsize\n'
  find "${artifact_dir}" -maxdepth 5 -type f -printf '%p\t%s\n' 2>/dev/null | sort
} >"${files_index}"

{
  printf '## thermal_runaway\n'
  grep_artifact 'thermal|temperature|skin|cpu|gpu|hot|overheat|throttl|shutdown|critical|runaway' | head -n 240 || true
  printf '\n## reboot_watchdog_panic\n'
  grep_artifact 'reboot|bootreason|sys.boot.reason|watchdog|panic|Oops|BUG:|subsys|SSR|kernel_restart|unexpected reboot' | head -n 240 || true
  printf '\n## display_static_blackout\n'
  grep_artifact 'static|noise|blackout|black screen|display.*off|SurfaceFlinger|composer|HWC|hwc|fence|timeout' | head -n 240 || true
  printf '\n## charging_battery_power\n'
  grep_artifact 'battery|charging|charger|usb|wireless|capacity|current_now|voltage|power_supply|pmic|brownout' | head -n 240 || true
  printf '\n## suspend_resume_folio_hall\n'
  grep_artifact 'suspend|resume|wakeup|wake lock|wakelock|Hall|hall|SW_LID|folio|sleep' | head -n 240 || true
  printf '\n## youtube_audio_stall\n'
  grep_artifact 'YouTube|youtube|audio|AudioTrack|audioserver|stall|underrun|offload|mixer|USB-DAC|dac' | head -n 240 || true
} >"${focused_matches}"

wrapper_classification="$(kv_from_summary classification)"
scenario="$(kv_from_summary scenario)"
exit_code="$(kv_from_summary exit_code)"

thermal_count="$(count_regex 'thermal|temperature|skin|cpu|gpu|hot|overheat|throttl|shutdown|critical|runaway')"
reboot_count="$(count_regex 'reboot|bootreason|sys.boot.reason|watchdog|panic|Oops|BUG:|subsys|SSR|kernel_restart|unexpected reboot')"
display_count="$(count_regex 'static|noise|blackout|black screen|SurfaceFlinger|composer|HWC|hwc|fence|timeout')"
charging_count="$(count_regex 'battery|charging|charger|capacity|current_now|voltage|power_supply|pmic|brownout')"
suspend_count="$(count_regex 'suspend|resume|wakeup|wake lock|wakelock|Hall|hall|SW_LID|folio|sleep')"
youtube_count="$(count_regex 'YouTube|youtube|audio|AudioTrack|audioserver|stall|underrun|offload|mixer|USB-DAC|dac')"
failure_marker_count="$(count_regex 'classification=.*(fail|fatal|invalid|blocked|refused|regression|nonzero)|status=.*fail|exit_code=[1-9]')"

classification="power_thermal_failure_triage_insufficient_signal"
primary_suspect="unknown"
next_action="collect_or_review_power_thermal_artifact_and_fill_observed_duration_cycle_values"

if [[ "${failure_marker_count}" != "0" && "${reboot_count}" != "0" ]]; then
  classification="power_thermal_failure_triage_reboot_watchdog_or_panic"
  primary_suspect="unexpected_reboot_watchdog_kernel_or_subsystem_restart"
  next_action="preserve_bootreason_pstore_if_available_before_power_config_changes"
elif [[ "${thermal_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="power_thermal_failure_triage_thermal_runaway"
  primary_suspect="thermal_policy_or_runaway_process"
  next_action="inspect_thermal_zones_cooling_devices_top_processes_and_recent_policy_changes"
elif [[ "${display_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="power_thermal_failure_triage_display_static_or_blackout"
  primary_suspect="display_composer_power_transition"
  next_action="inspect_display_surfaceflinger_hwc_lines_before_thermal_or_charging_changes"
elif [[ "${charging_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="power_thermal_failure_triage_charging_or_battery"
  primary_suspect="charging_battery_power_supply_reporting"
  next_action="inspect_power_supply_state_battery_delta_and_usb_charger_role"
elif [[ "${suspend_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="power_thermal_failure_triage_suspend_resume_or_folio"
  primary_suspect="suspend_resume_hall_or_wakeup_path"
  next_action="inspect_wakeup_sources_hall_input_and_power_folio_lane_output"
elif [[ "${youtube_count}" != "0" && "${failure_marker_count}" != "0" ]]; then
  classification="power_thermal_failure_triage_youtube_audio_stall"
  primary_suspect="longrun_media_audio_stall"
  next_action="inspect_audio_youtube_watch_output_and_route_before_power_changes"
elif [[ "${failure_marker_count}" == "0" ]]; then
  classification="power_thermal_failure_triage_no_failure_marker_needs_human_review"
  primary_suspect="human_closure_template_pending"
  next_action="review_artifact_and_fill_human_closure_result_observed_duration_cycle_values"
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
thermal_match_count=${thermal_count}
reboot_watchdog_match_count=${reboot_count}
display_static_blackout_match_count=${display_count}
charging_battery_match_count=${charging_count}
suspend_resume_folio_match_count=${suspend_count}
youtube_audio_match_count=${youtube_count}
primary_suspect=${primary_suspect}
focused_matches=${focused_matches}
artifact_files=${files_index}
next_action=${next_action}
device_operation=none
EOF

cat "${summary_file}"
