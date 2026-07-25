#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_static_reboot_branch_plan.sh --triage-summary FILE [--output-dir DIR]
  tb321fu_prime_static_reboot_branch_plan.sh --triage-dir DIR [--output-dir DIR]

Convert a Prime Video static/noise reboot triage summary into the next
implementation branch. This helper is offline/local only. It does not use adb,
fastboot, launch apps, collect logs, build, flash, reboot, wipe, or mutate
device state.
USAGE
}

triage_summary=""
triage_dir=""
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --triage-summary)
      triage_summary="${2:?missing value for --triage-summary}"
      shift 2
      ;;
    --triage-dir)
      triage_dir="${2:?missing value for --triage-dir}"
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

if [[ -n "${triage_dir}" && -z "${triage_summary}" ]]; then
  triage_summary="${triage_dir%/}/triage_summary.env"
fi

if [[ -z "${triage_summary}" ]]; then
  echo "--triage-summary or --triage-dir is required" >&2
  usage >&2
  exit 2
fi

if [[ ! -f "${triage_summary}" ]]; then
  echo "triage summary missing: ${triage_summary}" >&2
  exit 2
fi

if [[ -z "${output_dir}" ]]; then
  output_dir="$(dirname "${triage_summary}")/branch_plan"
fi

mkdir -p "${output_dir}"

kv() {
  local key="$1"
  sed -n "s/^${key}=//p" "${triage_summary}" | tail -n 1
}

classification="$(kv classification)"
artifact_dir="$(kv artifact_dir)"
primary_suspect="$(kv primary_suspect)"
focused_matches="$(kv focused_matches)"

branch="insufficient_evidence_recollect"
owner="evidence_collection"
scope="do_not_change_source_until_stronger_post_reboot_artifact_exists"
first_files="device/lenovo/kirby/tools/tb321fu_prime_static_reboot_evidence_plan.sh,device/lenovo/kirby/tools/tb321fu_prime_static_reboot_triage.sh"
allowed_changes="collection_or_classifier_improvements_only"
avoid_changes="display_composer_drm_vendor_blob_kernel_changes_without_new_signal"
next_gate="rerun_m8.826_post_reboot_collect_then_m8.827_triage"

case "${classification}" in
  prime_static_reboot_triage_kernel_or_watchdog_pstore_signal)
    branch="kernel_watchdog_pstore_rootcause"
    owner="kernel_or_subsystem_restart"
    scope="decode_pstore_call_trace_before_any_display_or_drm_change"
    first_files="kernel/lenovo/TB321FU,device/lenovo/kirby/documents/20260713_m8.826_prime_static_reboot_evidence_plan.md,.github/instructions/tb321fu-ramoops-repro.md"
    allowed_changes="minimal_kernel_or_module_change_after_call_trace_identifies_owner"
    avoid_changes="broad_composer_drm_vendor_blob_swaps_without_kernel_trace_mapping"
    next_gate="map_pstore_call_trace_to_symbol_owner_then_prepare_smallest_reversible_fix"
    ;;
  prime_static_reboot_triage_secure_display_or_composer_signal)
    branch="secure_display_composer_hwc_rootcause"
    owner="protected_surface_display_composer"
    scope="inspect_secure_surface_hwc_fence_commit_path_before_drm_or_kernel_changes"
    first_files="device/lenovo/kirby,hardware/qcom-caf/sm8650/display,hardware/qcom/display,vendor/lenovo/kirby"
    allowed_changes="device_owned_display_property_init_or_small_scoped_display_patch_with_failback"
    avoid_changes="widevine_blob_swaps_kernel_migration_avb_fstab_slot_changes"
    next_gate="compare_surfaceflinger_hwc_secure_layer_failure_against_non_prime_display_and_try_smallest_device_owned_mitigation"
    ;;
  prime_static_reboot_triage_display_composer_signal)
    branch="display_composer_hwc_rootcause"
    owner="surfaceflinger_composer_hwc"
    scope="inspect_non_drm_display_crash_or_commit_failure_path"
    first_files="device/lenovo/kirby,hardware/qcom-caf/sm8650/display,hardware/qcom/display,vendor/lenovo/kirby"
    allowed_changes="small_display_config_or_composer_path_mitigation_with_clear_revert"
    avoid_changes="drm_oemcrypto_secure_codec_changes_until_drm_signal_exists"
    next_gate="identify_display_failure_marker_and compare_with_known_m7_display_frontier"
    ;;
  prime_static_reboot_triage_drm_or_secure_codec_signal)
    branch="drm_widevine_secure_codec_rootcause"
    owner="mediadrm_oemcrypto_secure_codec"
    scope="inspect_drm_secure_codec_session_failure_before_display_changes"
    first_files="device/lenovo/kirby,vendor/lenovo/kirby,frameworks/av,hardware/interfaces/drm"
    allowed_changes="device_vendor_service_xml_property_or_codec_config_fix_after_exact_failure_marker"
    avoid_changes="composer_kernel_power_changes_without_correlated_signal"
    next_gate="map_mediadrm_oemcrypto_secure_codec_errors_to_service_or_codec_config_owner"
    ;;
  prime_static_reboot_triage_thermal_power_signal)
    branch="thermal_power_reset_rootcause"
    owner="thermal_power_pmic"
    scope="inspect_thermal_or_power_reset_before_media_display_changes"
    first_files="device/lenovo/kirby,vendor/lenovo/kirby,hardware/qcom-caf/sm8650/power,hardware/qcom-caf/sm8650/thermal"
    allowed_changes="thermal_power_config_or_service_fix_after_bootreason_and_temperature_evidence"
    avoid_changes="drm_display_kernel_changes_until_thermal_power_signal_is_cleared"
    next_gate="correlate_bootreason_thermal_state_and_power_supply_logs_then_choose_smallest_config_fix"
    ;;
esac

summary="${output_dir}/branch_plan.env"
readme="${output_dir}/README.md"

cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=prime_static_reboot_branch_plan_written
triage_classification=${classification:-missing}
triage_summary=${triage_summary}
artifact_dir=${artifact_dir:-missing}
focused_matches=${focused_matches:-missing}
primary_suspect=${primary_suspect:-missing}
branch=${branch}
owner=${owner}
scope=${scope}
first_files=${first_files}
allowed_changes=${allowed_changes}
avoid_changes=${avoid_changes}
next_gate=${next_gate}
source_edit_preflight=device/lenovo/kirby/tools/tb321fu_prime_static_reboot_source_edit_preflight.sh --branch-plan ${output_dir}/branch_plan.env
device_operation=none
EOF

cat >"${readme}" <<EOF
# Prime static/reboot branch plan

This plan converts a post-reboot triage result into the next implementation
branch. It is not a final closure result and does not prove Prime Video fixed.

\`\`\`text
triage_classification=${classification:-missing}
branch=${branch}
owner=${owner}
scope=${scope}
first_files=${first_files}
allowed_changes=${allowed_changes}
avoid_changes=${avoid_changes}
next_gate=${next_gate}
\`\`\`

Before editing source, run:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_source_edit_preflight.sh \\
  --branch-plan ${output_dir}/branch_plan.env
\`\`\`

## Safety boundary

Do not change AVB topology, fstab, slot layout, slot-B Recovery, userdata, or
metadata for this branch. Do not do broad vendor blob swaps or platform-wide
display/DRM changes without a fresh marker that makes that owner central.
EOF

cat "${summary}"
