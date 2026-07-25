#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_final_closure_requirement_matrix.sh [--packet-dir DIR] [--require-present] [--require-schema] [--require-packet-ready]

Print the local final-closure requirement matrix for the post-source-GKI
commercial-quality gate. This helper does not run adb, fastboot, packet
generation, transfer helpers, audits, summary readers, app launches, builds,
flashes, reboots, wipes, runtime validation, or device-state mutation.

When --packet-dir is supplied, the helper prints expected packet-relative file
paths and local file presence for the packet slots. It does not inspect values
or decide pass/fail; pass-ready value validation remains in the transfer helper
and final closure audit.

With --require-present, --packet-dir is required and the helper exits 0 only
when every required packet env slot exists; otherwise it exits 2 after printing
the matrix.

With --require-schema, --packet-dir is required and the helper exits 0 only
when the packet SCHEMA.md declares the expected closure packet schema; otherwise
it exits 2 after printing the matrix.

With --require-packet-ready, --packet-dir is required and both --require-present
and --require-schema are enforced. This checks local packet structure and env
slot presence only; it does not validate env values.
USAGE
}

packet_dir=""
require_present=0
require_schema=0
require_packet_ready=0
missing_required_count=0
expected_closure_schema="post_source_gki_closure_packet_m8825"
first_blocking_item="none"
first_blocking_status="none"
first_blocking_packet_file="none"
first_blocking_next_action="none"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --require-present)
      require_present=1
      shift
      ;;
    --require-schema)
      require_schema=1
      shift
      ;;
    --require-packet-ready)
      require_packet_ready=1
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

if [[ "${require_packet_ready}" == "1" ]]; then
  require_present=1
  require_schema=1
fi

if [[ "${require_present}" == "1" && -z "${packet_dir}" ]]; then
  echo "--require-present requires --packet-dir" >&2
  exit 2
fi

if [[ "${require_schema}" == "1" && -z "${packet_dir}" ]]; then
  echo "--require-schema requires --packet-dir" >&2
  exit 2
fi

path_or_placeholder() {
  local relative="$1"
  if [[ -n "${packet_dir}" ]]; then
    printf '%s/%s\n' "${packet_dir}" "${relative}"
  else
    printf '<packet-dir>/%s\n' "${relative}"
  fi
}

file_status() {
  local path="$1"
  if [[ "${path}" == '<packet-dir>/'* ]]; then
    printf 'not_checked_no_packet_dir\n'
  elif [[ -f "${path}" ]]; then
    printf 'present\n'
  else
    printf 'missing\n'
  fi
}

packet_dir_status="not_checked_no_packet_dir"
packet_schema_file="<packet-dir>/SCHEMA.md"
packet_schema_value="not_checked_no_packet_dir"
packet_schema_status="not_checked_no_packet_dir"
if [[ -n "${packet_dir}" ]]; then
  packet_schema_file="${packet_dir}/SCHEMA.md"
  if [[ -d "${packet_dir}" ]]; then
    packet_dir_status="present"
  else
    packet_dir_status="missing"
  fi
  if [[ -f "${packet_schema_file}" ]]; then
    packet_schema_value="$(sed -n 's/^schema=//p' "${packet_schema_file}" | tail -n 1)"
    if [[ "${packet_schema_value}" == "${expected_closure_schema}" ]]; then
      packet_schema_status="pass"
    else
      packet_schema_status="fail"
    fi
  else
    packet_schema_value="missing"
    packet_schema_status="missing"
  fi
fi

if [[ -z "${packet_dir}" ]]; then
  first_blocking_item="packet_dir"
  first_blocking_status="not_supplied"
  first_blocking_packet_file="<packet-dir>"
  first_blocking_next_action="supply_packet_dir_or_generate_current_closure_packet"
elif [[ "${packet_dir_status}" != "present" ]]; then
  first_blocking_item="packet_dir"
  first_blocking_status="${packet_dir_status}"
  first_blocking_packet_file="${packet_dir}"
  first_blocking_next_action="use_existing_post_source_gki_human_closure_packet_directory"
elif [[ "${packet_schema_status}" != "pass" ]]; then
  first_blocking_item="packet_schema"
  first_blocking_status="${packet_schema_status}"
  first_blocking_packet_file="${packet_schema_file}"
  first_blocking_next_action="use_a_current_human_closure_packet_with_expected_schema"
fi

row() {
  local gate="$1"
  local required_state="$2"
  local preferred_transfer="$3"
  local audit_arg="$4"
  local packet_file="$5"
  local next_action="$6"
  local path
  path="$(path_or_placeholder "${packet_file}")"
  local status
  status="$(file_status "${path}")"
  if [[ -n "${packet_dir}" && "${status}" != "present" ]]; then
    missing_required_count=$((missing_required_count + 1))
  fi
  if [[ -n "${packet_dir}" && "${first_blocking_item}" == "none" && "${status}" != "present" ]]; then
    first_blocking_item="${gate}"
    first_blocking_status="${status}"
    first_blocking_packet_file="${path}"
    first_blocking_next_action="${next_action}"
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "${gate}" \
    "${required_state}" \
    "${preferred_transfer}" \
    "${audit_arg}" \
    "${path}" \
    "${status}" \
    "${next_action}"
}

printf 'device_operation=none\n'
printf 'source_gki_baseline=M8.601\n'
printf 'basic_smoke_status=closed_m8.651_m8.675_m8.723_m8.780_helper_only\n'
printf 'packet_dir=%s\n' "${packet_dir:-<not-supplied>}"
printf 'packet_dir_status=%s\n' "${packet_dir_status}"
printf 'packet_schema_file=%s\n' "${packet_schema_file}"
printf 'packet_schema_value=%s\n' "${packet_schema_value}"
printf 'packet_schema_status=%s\n' "${packet_schema_status}"
printf 'expected_closure_schema=%s\n' "${expected_closure_schema}"
printf 'require_present=%s\n' "${require_present}"
printf 'require_schema=%s\n' "${require_schema}"
printf 'require_packet_ready=%s\n' "${require_packet_ready}"
printf 'value_validation_owner=tb321fu_closure_packet_transfer.sh_and_tb321fu_post_source_gki_hardening_closure_audit.sh\n'
printf '\n'
printf 'gate\trequired_state\tpreferred_transfer\taudit_arg\tpacket_file\tpacket_file_status\tnext_action\n'

row \
  "safe_path" \
  "closure_status=pass_with_observed_safe_path_bundle_slots_transport_battery_and_invariants" \
  "--safe-path" \
  "--safe-path-artifact <packet-dir>/safe_path" \
  "safe_path/human_safe_path_result.env" \
  "record_safe_path_bundle_recovery_slot_adb_battery_android_slot_transport_userdata_metadata_boot_chain_and_slot_b_recovery_review"

row \
  "prime_streaming" \
  "nonroot_hd_capable_streaming_visible_video_audio_and_stable_exit_navigation_no_blackout_noise_corruption_hang_reboot_heat" \
  "--prime-streaming" \
  "--prime-artifact <packet-dir>/prime_streaming" \
  "prime_streaming/human_playback_result.env" \
  "collect_or_fill_nonroot_prime_streaming_playback_result"

row \
  "prime_downloaded" \
  "nonroot_downloaded_or_new_download_visible_video_audio_and_stable_exit_navigation_no_blackout_noise_corruption_hang_reboot_heat" \
  "--prime-downloaded" \
  "--prime-artifact <packet-dir>/prime_downloaded" \
  "prime_downloaded/human_playback_result.env" \
  "collect_or_fill_nonroot_prime_downloaded_or_new_download_playback_result"

row \
  "drminfo" \
  "closure_status=pass_and_visual_report_usable_expected_drm_info" \
  "--drminfo" \
  "--drminfo-artifact <packet-dir>/drminfo" \
  "drminfo/human_visual_confirmation_template.env" \
  "human_confirm_drm_info_ui_and_report_then_fill_env"

row \
  "location" \
  "closure_status=pass_for_gpsless_network_fused_maps_marker" \
  "--location" \
  "--location-artifact <packet-dir>/location" \
  "location/human_location_closure_result.env" \
  "record_source_gki_google_maps_current_location_marker_without_gnss_requirement"

row \
  "google_play" \
  "closure_status=pass_with_japanese_ui_new_install_real_update_and_observed_package_versions" \
  "--google-play" \
  "--google-play-artifact <packet-dir>/google_play_language_install_update" \
  "google_play_language_install_update/human_play_result_template.env" \
  "wait_for_real_installed_app_update_then_record_new_install_package_updated_package_and_before_after_versions"

row \
  "power_thermal" \
  "closure_status=pass_with_observed_power_thermal_charging_suspend_resume_values" \
  "--power" \
  "--power-artifact <packet-dir>/power_thermal" \
  "power_thermal/human_closure_result.env" \
  "record_longrun_baseline_thermal_charging_battery_suspend_and_folio_observed_values"

row \
  "practical_apps" \
  "closure_status=pass_with_observed_representative_app_package_versions_workflows_usb_subflows_and_bluetooth_hfp" \
  "--practical-apps" \
  "--practical-apps-artifact <packet-dir>/practical_apps" \
  "practical_apps/practical_apps_closure_result.env" \
  "record_package_versions_app_workflows_network_background_usb_subflows_and_bluetooth_hfp_observed_values"

row \
  "gate7" \
  "closure_status=pass_and_strict_gate7_all_pass_including_external_workflows_and_observed_contract_reviews" \
  "--gate7" \
  "--gate7-artifact <packet-dir>/gate7" \
  "gate7/final_gate7_result.env" \
  "record_strict_gate7_all_pass_zero_pending_external_workflows_and_observed_contract_reviews"

printf '\n'
printf 'helper_only_not_audit_input\tbasic_smoke\t%s\t%s\n' \
  "device/lenovo/kirby/documents/20260713_m8.780_latest_basic_smoke_human_confirmation.env" \
  "do_not_use_basic_smoke_to_satisfy_final_closure_gates"

printf 'drminfo_required_observed_fields=%s\n' "widevine_security_level_value,hdcp_level_value"
printf 'prime_streaming_required_observed_fields=%s\n' "playback_quality_observed,exit_navigation_method_observed,exit_navigation_result_observed"
printf 'prime_download_required_observed_fields=%s\n' "playback_quality_observed,download_quality_setting_observed,download_size_observed,exit_navigation_method_observed,exit_navigation_result_observed"
printf 'location_required_observed_fields=%s\n' "google_maps_marker_observed,network_provider_state_observed,fused_provider_state_observed,gps_feature_absence_observed,location_permission_state_observed"
printf 'google_play_required_observed_fields=%s\n' "new_install_package_observed,updated_package_observed,update_version_before_observed,update_version_after_observed"
printf 'power_required_observed_fields=%s\n' "baseline_duration_observed,thermal_watch_duration_observed,thermal_state_observed,charging_duration_observed,battery_delta_observed,suspend_resume_cycle_count_observed,folio_close_open_cycle_count_observed"
printf 'practical_apps_required_observed_fields=%s\n' "practical_app_package_versions_observed,onepassword_workflow_observed,firefox_workflow_observed,adguard_workflow_observed,kindle_workflow_observed,prime_non_protected_ui_observed,notifications_or_background_resume_observed,network_transition_observed,usb_accessory_workflows_observed,usb_dac_audio_workflow_observed,usb_mouse_workflow_observed,usb_keyboard_workflow_observed,usb_storage_workflow_observed,bluetooth_hfp_voice_workflow_observed"
printf 'safe_path_required_observed_fields=%s\n' "safe_path_bundle_observed,slot_b_recovery_slot_observed,recovery_adb_serial_observed,recovery_battery_state_observed,slot_a_android_slot_observed,slot_a_android_transport_observed,userdata_metadata_state_observed,boot_chain_topology_check_observed,slot_b_recovery_mutation_review_observed"
printf 'gate7_required_core_observed_fields=%s\n' "camera,camera_observed_detail,speaker,speaker_observed_detail,bluetooth,bluetooth_observed_detail,usb,usb_observed_detail,folio,folio_observed_detail"
printf 'gate7_required_observed_contract_review_fields=%s\n' "observed_field_contracts_reviewed,drminfo_observed_values_reviewed,prime_observed_quality_reviewed,google_play_observed_package_versions_reviewed,location_observed_network_fused_reviewed,power_observed_duration_cycle_reviewed,practical_apps_observed_workflows_reviewed,safe_path_observed_invariants_reviewed"

printf 'missing_required_packet_env_count=%s\n' "${missing_required_count}"
packet_ready_status="not_checked_no_packet_dir"
next_step="supply_packet_dir_or_generate_current_closure_packet"
if [[ -n "${packet_dir}" ]]; then
  if [[ "${packet_dir_status}" != "present" ]]; then
    packet_ready_status="missing_packet_dir"
    next_step="use_existing_post_source_gki_human_closure_packet_directory"
  elif [[ "${packet_schema_status}" != "pass" ]]; then
    packet_ready_status="fail_schema"
    next_step="use_a_current_human_closure_packet_with_expected_schema"
  elif [[ "${missing_required_count}" != "0" ]]; then
    packet_ready_status="missing_required_env_slots"
    next_step="fill_or_transfer_required_packet_env_slots_then_rerun_matrix"
  else
    packet_ready_status="ready_for_value_validation"
    next_step="run_transfer_value_validation_then_final_closure_audit"
  fi
fi
printf 'packet_ready_status=%s\n' "${packet_ready_status}"
printf 'next_step=%s\n' "${next_step}"
printf 'first_blocking_item=%s\n' "${first_blocking_item}"
printf 'first_blocking_status=%s\n' "${first_blocking_status}"
printf 'first_blocking_packet_file=%s\n' "${first_blocking_packet_file}"
printf 'first_blocking_next_action=%s\n' "${first_blocking_next_action}"
if [[ "${require_schema}" == "1" && "${packet_schema_status}" != "pass" ]]; then
  exit 2
fi
if [[ "${require_present}" == "1" && "${missing_required_count}" != "0" ]]; then
  exit 2
fi
