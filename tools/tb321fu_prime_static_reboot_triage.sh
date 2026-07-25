#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_static_reboot_triage.sh --artifact-dir DIR [--output-dir DIR]

Classify an existing Prime Video static/noise reboot evidence artifact produced
by tb321fu_prime_static_reboot_evidence_plan.sh --scenario post-reboot-collect.

This helper is offline/local only. It does not use adb, fastboot, launch apps,
collect device logs, reboot, flash, build, wipe, or mutate device state.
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
  output_dir="${artifact_dir}/prime_static_reboot_triage"
fi

mkdir -p "${output_dir}"

summary="${output_dir}/triage_summary.env"
focus="${output_dir}/focused_matches.txt"
files_index="${output_dir}/artifact_files.tsv"

{
  printf 'path\tsize\n'
  find "${artifact_dir}" -maxdepth 2 -type f -printf '%p\t%s\n' 2>/dev/null | sort
} >"${files_index}"

collect_matches() {
  local label="$1"
  local regex="$2"
  printf '\n## %s\n' "${label}"
  grep -RInaE "${regex}" "${artifact_dir}" 2>/dev/null | head -n 240 || true
}

{
  collect_matches "kernel_panic_watchdog" 'Kernel panic|panic|Oops|BUG:|Call trace|watchdog|soft lockup|hard lockup|subsys-restart|SSR|Fatal exception in interrupt'
  collect_matches "display_composer_surfaceflinger" 'SurfaceFlinger|surfaceflinger|composer|hwc|HWC|display.*fatal|drm_hwcomposer|gralloc|mapper|CWB|DPU|SDE|CRTC|commit.*fail|present.*fail|fence.*timeout|static|noise'
  collect_matches "drm_widevine_secure_codec" 'widevine|Widevine|oemcrypto|OEMCrypto|WVCdm|MediaDrm|CCodec|codec2|secure.*codec|secure.*decoder|c2\.qti.*secure|CryptoPlugin|decrypt|protected'
  collect_matches "thermal_power_reboot" 'thermal|overheat|shutdown|poweroff|brownout|battery|pmic|reboot reason|bootreason|sys.boot.reason|ro.boot.bootreason'
  collect_matches "amazon_prime" 'amazon|Prime|avod|com\.amazon\.avod|PlayerActivity'
} >"${focus}"

count_regex() {
  local regex="$1"
  grep -RInaE "${regex}" "${artifact_dir}" 2>/dev/null | wc -l | tr -d ' '
}

value_from_file() {
  local file="$1"
  local key="$2"
  if [[ -f "${file}" ]]; then
    sed -n "s/^${key}=//p" "${file}" | tail -n 1
  fi
}

pstore_count="$(value_from_file "${artifact_dir}/summary.txt" pstore_entry_count)"
tombstone_count="$(value_from_file "${artifact_dir}/summary.txt" tombstone_or_anr_entry_count)"
bootreason="$(value_from_file "${artifact_dir}/summary.txt" ro_boot_bootreason)"
sysreason="$(value_from_file "${artifact_dir}/summary.txt" sys_boot_reason)"

kernel_count="$(count_regex 'Kernel panic|panic|Oops|BUG:|Call trace|watchdog|soft lockup|hard lockup|subsys-restart|SSR|Fatal exception in interrupt')"
display_count="$(count_regex 'SurfaceFlinger|surfaceflinger|composer|hwc|HWC|display.*fatal|drm_hwcomposer|gralloc|mapper|CWB|DPU|SDE|CRTC|commit.*fail|present.*fail|fence.*timeout')"
drm_count="$(count_regex 'widevine|Widevine|oemcrypto|OEMCrypto|WVCdm|MediaDrm|CCodec|codec2|secure.*codec|secure.*decoder|c2\.qti.*secure|CryptoPlugin|decrypt|protected')"
thermal_count="$(count_regex 'thermal|overheat|shutdown|poweroff|brownout|battery|pmic')"
prime_count="$(count_regex 'amazon|Prime|avod|com\.amazon\.avod|PlayerActivity')"

classification="prime_static_reboot_triage_insufficient_signal"
primary_suspect="unknown"
next_action="collect_or_review_full_post_reboot_artifact_and_human_observation_env"

if [[ "${kernel_count}" != "0" ]] && [[ "${pstore_count:-0}" != "0" ]]; then
  classification="prime_static_reboot_triage_kernel_or_watchdog_pstore_signal"
  primary_suspect="kernel_watchdog_panic_or_subsystem_restart"
  next_action="inspect_pstore_call_trace_and_map_symbols_before_source_change"
elif [[ "${display_count}" != "0" ]] && [[ "${drm_count}" != "0" ]]; then
  classification="prime_static_reboot_triage_secure_display_or_composer_signal"
  primary_suspect="protected_surface_composer_hwc_secure_video_path"
  next_action="compare_secure_surface_composition_and_display_crash_lines_against_last_good_non_prime_display"
elif [[ "${display_count}" != "0" ]]; then
  classification="prime_static_reboot_triage_display_composer_signal"
  primary_suspect="surfaceflinger_composer_hwc_display_path"
  next_action="inspect_surfaceflinger_composer_hwc_fence_or_commit_failure_context"
elif [[ "${drm_count}" != "0" ]]; then
  classification="prime_static_reboot_triage_drm_or_secure_codec_signal"
  primary_suspect="widevine_oemcrypto_mediadrm_secure_codec_path"
  next_action="inspect_mediadrm_oemcrypto_secure_codec_errors_and_root_state"
elif [[ "${thermal_count}" != "0" ]]; then
  classification="prime_static_reboot_triage_thermal_power_signal"
  primary_suspect="thermal_power_or_pmic_reset"
  next_action="inspect_thermal_bootreason_and_power_supply_state_before_display_changes"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'output_dir=%s\n' "${output_dir}"
  printf 'device_operation=none\n'
  printf 'ro_boot_bootreason=%s\n' "${bootreason:-missing}"
  printf 'sys_boot_reason=%s\n' "${sysreason:-missing}"
  printf 'pstore_entry_count=%s\n' "${pstore_count:-missing}"
  printf 'tombstone_or_anr_entry_count=%s\n' "${tombstone_count:-missing}"
  printf 'kernel_watchdog_match_count=%s\n' "${kernel_count}"
  printf 'display_composer_match_count=%s\n' "${display_count}"
  printf 'drm_secure_codec_match_count=%s\n' "${drm_count}"
  printf 'thermal_power_match_count=%s\n' "${thermal_count}"
  printf 'prime_app_match_count=%s\n' "${prime_count}"
  printf 'primary_suspect=%s\n' "${primary_suspect}"
  printf 'focused_matches=%s\n' "${focus}"
  printf 'artifact_files=%s\n' "${files_index}"
  printf 'branch_planner=device/lenovo/kirby/tools/tb321fu_prime_static_reboot_branch_plan.sh --triage-summary %s\n' "${summary}"
  printf 'next_action=%s\n' "${next_action}"
} >"${summary}"

cat "${summary}"
