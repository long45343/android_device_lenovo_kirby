#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_post_source_gki_human_closure_packet.sh [options]

Options:
  --artifact-dir DIR       Output packet directory.
  --serial SERIAL          Target serial for generated command examples.
                           Default: HA2C5K1V.
  -h, --help               Show this help.

Create an offline human-confirmation packet for post-source-GKI commercial-
quality closure. This tool does not use adb, fastboot, launch apps, build,
flash, reboot, dry-run runtime tools, modify device state, or inspect userdata.
USAGE
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_$(date +%Y%m%d_%H%M%S)"
closure_schema="post_source_gki_closure_packet_m8825"
repo_root="/mnt/ssd2/lineage-23-TB321FU"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --serial)
      serial="${2:?missing value for --serial}"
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

mkdir -p \
  "${artifact_dir}/safe_path" \
  "${artifact_dir}/basic_smoke" \
  "${artifact_dir}/prime_streaming" \
  "${artifact_dir}/prime_downloaded" \
  "${artifact_dir}/drminfo" \
  "${artifact_dir}/location" \
  "${artifact_dir}/google_play_language_install_update" \
  "${artifact_dir}/power_thermal" \
  "${artifact_dir}/practical_apps" \
  "${artifact_dir}/gate7"

cat >"${artifact_dir}/README.md" <<EOF
# TB321FU post-source-GKI human closure packet

This packet records the human observations needed before final commercial-
quality closure can be claimed on the M8.601 source-GKI baseline.

Fill only observations that were actually performed. Leave unavailable items as
\`pending\`. Do not convert audio-only playback, root-enabled Prime playback,
non-foreground playback, or update-unavailable Play Store state into a pass.

Run the closure audit only after the relevant runtime wrappers and human
templates are complete. Runtime wrapper directories are source evidence; copy
their conclusions into this packet, or an equivalent field-explicit closure
artifact, before passing them to the final closure audit.

Use \`PASS_READY_ENV_TEMPLATES.md\` for the exact pass-ready values accepted by
the local transfer helper. Those examples are not substitute evidence; copy
them only after the matching human/runtime observation is complete and reviewed
as pass.

After running the closure audit, use \`POST_AUDIT_GUIDE.md\` to interpret the
audit summary and the short blocking waitlist.

The optional \`basic_smoke/\` directory records source-GKI tablet smoke
observations such as home display, touch, Wi-Fi, speaker, camera smoke,
folio sleep/wake, USB smoke, and obvious instability negatives. It is not a
standalone final closure gate and is not passed to the closure audit directly.

Target serial for generated commands:

\`\`\`text
${serial}
\`\`\`
EOF

cat >"${artifact_dir}/SCHEMA.md" <<EOF
# Closure packet schema

\`\`\`text
schema=${closure_schema}
source_gki_baseline=M8.601
field_guide=FIELD_GUIDE.md
pass_ready_env_templates=PASS_READY_ENV_TEMPLATES.md
post_audit_guide=POST_AUDIT_GUIDE.md
closure_audit=device/lenovo/kirby/tools/tb321fu_post_source_gki_hardening_closure_audit.sh
\`\`\`

This packet schema expects field-explicit closure artifacts for safe path,
Prime Video, DRM Info, GPS-less location, Google Play language/install/update,
power/thermal, representative practical apps, and strict Gate 7.

The optional basic_smoke directory is a non-closure helper for preserving
human spot-check observations before they are copied into the applicable
power/thermal, USB, folio, or Gate 7 closure fields.
EOF

cat >"${artifact_dir}/FIELD_GUIDE.md" <<'EOF'
# Field guide

Use `yes` or `pass` for positive fields. Use `no`, `false`, `0`, or
`not_applicable` only where a field explicitly asks for a negative value. Leave
unperformed or unavailable observations as `pending`.

See `PASS_READY_ENV_TEMPLATES.md` for the exact pass-ready env values accepted
by the local transfer helper after observations are complete and reviewed.

Do not use `pass` for negative Prime fields. Use explicit `no` values for:

```text
black_screen_seen
noise_or_static_seen
hang_or_reboot_seen
abnormal_heat_seen
exit_navigation_black_screen_seen
exit_navigation_noise_or_static_seen
exit_navigation_display_corruption_seen
exit_navigation_hang_or_reboot_seen
exit_navigation_abnormal_heat_seen
```

## Requirements row mapping

The final closure audit writes `requirements.tsv`. Use this mapping to find the
packet section behind each row:

```text
source_gki_baseline_promoted -> external source-GKI promotion record
closure_packet_schema -> SCHEMA.md at this packet root
basic_smoke -> optional helper only, not consumed by final closure audit
slot_b_recovery_safe_path_preserved -> safe_path/
prime_protected_playback_streaming -> prime_streaming/
prime_protected_playback_downloaded -> prime_downloaded/
prime_protected_playback_overall -> prime_streaming/ and prime_downloaded/
drminfo_visual_report -> drminfo/
gpsless_network_fused_location -> location/
google_play_language_install_update -> google_play_language_install_update/
power_thermal_charging_suspend_resume -> power_thermal/
representative_practical_apps -> practical_apps/
strict_gate7_all_pass -> gate7/
```

`source_gki_baseline_promoted` is not filled inside this packet. It is supplied
to the closure audit through `--source-gki-promotion`, which defaults to the
M8.601 source-GKI promotion record. If a different baseline is used, pass the
matching promotion or deliberate-baseline-decision artifact explicitly.

## Preferred transfer files

Use these source files when copying reviewed runtime/human conclusions into the
packet:

```text
safe_path/ -> human_safe_path_result.env from tb321fu_safe_path_closure_evidence_plan.sh
prime_streaming/ -> human_playback_result.env from streaming Prime wrapper run
prime_downloaded/ -> human_playback_result.env from downloaded/new-download Prime wrapper run
drminfo/ -> human_visual_confirmation_template.env from DRM Info wrapper
location/ -> human_location_closure_result.env from tb321fu_gpsless_location_closure_plan.sh
google_play_language_install_update/ -> human_play_result_template.env from Google Play wrapper
power_thermal/ -> human_closure_result.env from power/thermal wrapper
practical_apps/ -> practical_apps_closure_result.env from practical-app wrapper
gate7/ -> Gate 7 all-pass auditor output or final_gate7_result.env
```

Do not use failing, pending, blocked, root-enabled, audio-only, update-
unavailable, or helper-only evidence to fill pass fields. `basic_smoke/` is not
consumed by the final closure audit.

## Safe path

```text
closure_status=pass
safe_path_bundle_observed=observed_safe_path_bundle
slot_b_recovery_bootable=yes/pass
slot_b_recovery_slot_observed=observed_recovery_slot
recovery_adb_accessible=yes/pass
recovery_adb_serial_observed=observed_recovery_adb_serial
recovery_battery_visible=yes/pass
recovery_battery_state_observed=observed_recovery_battery_state
slot_a_android_bootable=yes/pass
slot_a_android_slot_observed=observed_android_slot
slot_a_android_transport_observed=observed_android_transport
userdata_metadata_untouched_or_explicitly_approved=yes/pass
userdata_metadata_state_observed=observed_userdata_metadata_state
no_boot_chain_topology_change=yes/pass
boot_chain_topology_check_observed=observed_boot_chain_check
no_unapproved_slot_b_recovery_mutation=yes/pass
slot_b_recovery_mutation_review_observed=observed_slot_b_recovery_mutation_review
```

## Basic smoke helper

This section is not consumed directly by the final closure audit. Use it only
to preserve human source-GKI smoke observations before copying reviewed facts
into the applicable final closure fields.

```text
source_gki_basic_smoke_status=pass
boot_home_display_normal=yes/pass
touch_operation_normal=yes/pass
wifi_connected_and_communicating=yes/pass
speaker_audio_audible=yes/pass
camera_photo_smoke_positive=yes/pass
camera_short_video_smoke_positive=yes/pass
no_abnormal_heat=yes/pass
no_immediate_reboot=yes/pass
no_static_or_noise_display=yes/pass
no_blackout=yes/pass
folio_close_open_sleep_wake_positive=yes/pass
usb_accessory_smoke_positive=yes/pass
```

## Prime Video

```text
adb_root_state_at_playback=disabled
prime_restarted_after_debug_state_change=yes/pass
prime_foreground_playback=yes/pass
video_visible=yes/pass
audio_present=yes/pass
playback_quality_observed=observed_quality_or_indicator
black_screen_seen=no
noise_or_static_seen=no
hang_or_reboot_seen=no
abnormal_heat_seen=no
exit_navigation_tested=yes/pass
exit_navigation_method_observed=observed_back_or_3button_path
exit_navigation_result_observed=observed_return_result
exit_navigation_black_screen_seen=no
exit_navigation_noise_or_static_seen=no
exit_navigation_display_corruption_seen=no
exit_navigation_hang_or_reboot_seen=no
exit_navigation_abnormal_heat_seen=no
runtime_evidence_artifact_observed=/path/to/reviewed_runtime_artifact
runtime_preflight_status_observed=pass
runtime_foreground_status_observed=prime_foreground
runtime_protected_layer_signal_count_observed=runtime_contract_value
```

For the current M9.010/M9.013/M9.015 path, prefer
\`tb321fu_prime_m9010_human_env_prepare.sh\` for real streaming/downloaded
env creation. It requires explicit reviewed human observations, merges strict
M9.010 runtime evidence, checks delivery-mode consistency, and writes the final
env only after all checks pass. Lower-level runtime extraction/merge helpers
remain available as expert tools; do not hand-edit or relabel M9.010 evidence
as an older runtime. The historical M8.973 paired
watcher contract included:

```text
runtime_evidence_use_observed=diagnostic_crash_rootcause_only
runtime_collector_classification_observed=prime_m8952_crash_watch_player_exit_live_collect
runtime_expected_runtime_observed=m8973
runtime_foreground_derivation_observed=m8952_player_seen_during_player_and_clean_exit
runtime_closure_acceptance_basis_observed=m8973_paired_watch_invariants
runtime_adb_root_observed=disabled
runtime_player_first_seen_time_observed=observed_timestamp
runtime_player_last_seen_time_observed=observed_timestamp
runtime_during_player_collected_observed=1
runtime_exit_detected_time_observed=observed_timestamp
runtime_video_layer_trace_signal_count_observed=positive_integer
runtime_commit_before_signal_count_observed=matching_positive_integer
runtime_commit_after_signal_count_observed=matching_positive_integer
runtime_commit_pairing_observed=matched_positive
runtime_machine_transition_classification_observed=no_reboot_restart_or_display_poweroff_signal
runtime_adb_loss_seen_observed=0
runtime_boot_id_changed_observed=0
runtime_surfaceflinger_pid_changed_observed=0
runtime_composer_pid_changed_observed=0
runtime_system_server_pid_changed_observed=0
runtime_buffer_trace_observed=1
runtime_secure_video_exempt_client_fallback_observed=1
runtime_secure_video_exempt_signal_count_observed=nonnegative_integer
```

The historical M8.935 contract remains accepted only with its original
`human_playback_diagnostic_candidate` evidence use and exact M8.935
classification. Never relabel one classification as the other.

Streaming must also use:

```text
playback_mode=streaming
title_class=hd-capable
```

Downloaded playback must use either:

```text
playback_mode=downloaded
download_quality_setting_observed=observed_download_quality_setting
download_size_observed=observed_download_size
```

or:

```text
playback_mode=new-download
```

## DRM Info

```text
drminfo_app_visible=yes/pass
widevine_entry_visible=yes/pass
security_level_recorded=yes/pass
widevine_security_level_value=observed_security_level
hdcp_info_recorded=yes/pass
hdcp_level_value=observed_hdcp_level
no_blank_or_broken_ui=yes/pass
```

## GPS-less location

```text
closure_status=pass
source_gki_recheck_positive=yes/pass
google_maps_current_marker_visible=yes/pass
google_maps_marker_observed=observed_maps_marker_context
network_provider_positive=yes/pass
network_provider_state_observed=observed_network_provider_state
fused_provider_positive=yes/pass
fused_provider_state_observed=observed_fused_provider_state
gps_satellite_fix_required=no/false/0/not_applicable
no_gps_feature_expected=yes/pass
gps_feature_absence_observed=observed_no_gps_feature_expected
location_permission_state_observed=observed_location_permission_state
no_location_regression=yes/pass
```

## Google Play

If no real update is available, keep update fields pending:

```text
system_language_japanese=yes/pass
play_store_ui_japanese=yes/pass
new_install_attempted=yes/pass
new_install_result=yes/pass
new_install_package_observed=observed_new_install_package
real_update_available=yes/pass
update_attempted=yes/pass
update_result=yes/pass
updated_package_observed=observed_updated_package
update_version_before_observed=observed_version_before
update_version_after_observed=observed_version_after
```

## Power / thermal

```text
closure_status=pass
baseline_snapshot_positive=yes/pass
baseline_duration_observed=observed_baseline_duration
thermal_watch_positive=yes/pass
thermal_watch_duration_observed=observed_thermal_watch_duration
thermal_state_observed=observed_peak_or_summary_thermal_state
charging_observation_positive=yes/pass
charging_duration_observed=observed_charging_duration
battery_delta_observed=observed_battery_delta
suspend_resume_positive=yes/pass
suspend_resume_cycle_count_observed=observed_suspend_resume_cycle_count
folio_repeated_close_open_positive=yes/pass
folio_close_open_cycle_count_observed=observed_folio_cycle_count
no_abnormal_heat=yes/pass
no_unexpected_reboot=yes/pass
no_static_or_blackout=yes/pass
```

## Representative practical apps

```text
closure_status=pass
practical_app_package_versions_observed=observed_package_versions
onepassword_workflow_positive=yes/pass
onepassword_workflow_observed=observed_onepassword_workflow
firefox_workflow_positive=yes/pass
firefox_workflow_observed=observed_firefox_workflow
adguard_workflow_positive=yes/pass
adguard_workflow_observed=observed_adguard_workflow
kindle_workflow_positive=yes/pass
kindle_workflow_observed=observed_kindle_workflow
prime_non_protected_ui_positive=yes/pass
prime_non_protected_ui_observed=observed_prime_non_protected_ui
notifications_or_background_resume_positive=yes/pass
notifications_or_background_resume_observed=observed_background_resume
network_transition_positive=yes/pass
network_transition_observed=observed_network_transition
usb_accessory_workflows_positive=yes/pass
usb_accessory_workflows_observed=observed_usb_accessory_workflows
usb_dac_audio_workflow_positive=yes/pass
usb_dac_audio_workflow_observed=observed_usb_dac_audio_workflow
usb_mouse_workflow_positive=yes/pass
usb_mouse_workflow_observed=observed_usb_mouse_workflow
usb_keyboard_workflow_positive=yes/pass
usb_keyboard_workflow_observed=observed_usb_keyboard_workflow
usb_storage_workflow_positive=yes/pass
usb_storage_workflow_observed=observed_usb_storage_workflow
bluetooth_hfp_voice_workflow_positive=yes/pass
bluetooth_hfp_voice_workflow_observed=observed_bluetooth_hfp_voice_workflow
no_app_specific_regression=yes/pass
```

## Gate 7

```text
closure_status=pass
all_pass=yes/pass
camera=yes/pass
camera_observed_detail=observed_camera_photo_video_embedded_path
speaker=yes/pass
speaker_observed_detail=observed_speaker_audio_path
bluetooth=yes/pass
bluetooth_observed_detail=observed_bluetooth_media_or_connection
usb=yes/pass
usb_observed_detail=observed_usb_accessory_set
folio=yes/pass
folio_observed_detail=observed_folio_sleep_wake
bluetooth_hfp_voice_workflow=yes/pass
usb_accessory_workflows=yes/pass
usb_dac_audio_workflow=yes/pass
usb_mouse_workflow=yes/pass
usb_keyboard_workflow=yes/pass
usb_storage_workflow=yes/pass
observed_field_contracts_reviewed=yes/pass
drminfo_observed_values_reviewed=yes/pass
prime_observed_quality_reviewed=yes/pass
google_play_observed_package_versions_reviewed=yes/pass
location_observed_network_fused_reviewed=yes/pass
power_observed_duration_cycle_reviewed=yes/pass
practical_apps_observed_workflows_reviewed=yes/pass
safe_path_observed_invariants_reviewed=yes/pass
summary_failures=0
summary_pending=0
```
EOF

cat >"${artifact_dir}/PASS_READY_ENV_TEMPLATES.md" <<'EOF'
# Pass-ready env templates

These examples describe values that are acceptable for transfer into this
closure packet after the matching observation has actually been performed and
reviewed. Do not paste these values for an unperformed, unavailable, blocked,
root-enabled, ambiguous, or failed observation. Leave the generated packet
placeholder pending instead.

The source-GKI basic smoke lane is already closed by M8.651/M8.675/M8.723/M8.780,
but it is helper-only context. It must not be copied into any pass-ready final
commercial closure gate below unless the gate-specific observation was also
performed and reviewed.

## Prime streaming

Use only after the current M9.010/M9.013 runtime contract or a historical
M8.973/M8.985 runtime contract passes, and the human playback/exit observation
matches the current runbook. For M9.010, use
\`tb321fu_prime_m9010_human_env_prepare.sh\` unless a reviewed expert flow needs
the lower-level runtime merge helper.

```text
playback_mode=streaming
title_class=hd-capable
adb_root_state_at_playback=disabled
prime_restarted_after_debug_state_change=yes
prime_foreground_playback=yes
video_visible=yes
audio_present=yes
playback_quality_observed=observed_quality_or_indicator
black_screen_seen=no
noise_or_static_seen=no
hang_or_reboot_seen=no
abnormal_heat_seen=no
exit_navigation_tested=yes
exit_navigation_method_observed=3button_back_or_equivalent
exit_navigation_result_observed=returned_from_playback_without_display_corruption_or_reboot
exit_navigation_black_screen_seen=no
exit_navigation_noise_or_static_seen=no
exit_navigation_display_corruption_seen=no
exit_navigation_hang_or_reboot_seen=no
exit_navigation_abnormal_heat_seen=no
runtime_evidence_artifact_observed=/path/to/m9010_exact_watch_artifact
runtime_preflight_status_observed=pass
runtime_foreground_status_observed=prime_foreground
runtime_evidence_use_observed=diagnostic_crash_rootcause_only
runtime_collector_classification_observed=prime_m8952_crash_watch_player_exit_live_collect
runtime_protected_layer_signal_count_observed=0
runtime_expected_runtime_observed=m9010
runtime_foreground_derivation_observed=m8952_player_seen_during_player_and_clean_exit
runtime_closure_acceptance_basis_observed=m9010_poweron_commit_admission_exact_x2_invariants
runtime_adb_root_observed=disabled
runtime_player_first_seen_time_observed=observed_timestamp
runtime_player_last_seen_time_observed=observed_timestamp
runtime_during_player_collected_observed=1
runtime_exit_detected_time_observed=observed_timestamp
runtime_video_layer_trace_signal_count_observed=0
runtime_commit_before_signal_count_observed=0
runtime_commit_after_signal_count_observed=0
runtime_commit_pairing_observed=diagnostic_not_matched
runtime_machine_transition_classification_observed=display_power_transition_without_detected_restart
runtime_adb_loss_seen_observed=0
runtime_boot_id_changed_observed=0
runtime_surfaceflinger_pid_changed_observed=0
runtime_composer_pid_changed_observed=0
runtime_system_server_pid_changed_observed=0
runtime_buffer_trace_observed=0
runtime_secure_video_exempt_client_fallback_observed=0
runtime_secure_video_exempt_signal_count_observed=0
# The merge helper must add the remaining M9.010 runtime_secure_exit_*,
# runtime_poweron_guard_*, runtime_exact_reproducer_*, decoder/surface,
# delivery-mode, fatal/reset, and authoritative-continuity fields.
```

## Prime downloaded or new-download

Use only after the current M9.010/M9.013 runtime contract or a historical
M8.973/M8.985 runtime contract passes, and the human downloaded/new-download
playback/exit observation matches the current runbook. For M9.010, use
\`tb321fu_prime_m9010_human_env_prepare.sh\` unless a reviewed expert flow needs
the lower-level runtime merge helper.

```text
playback_mode=downloaded
adb_root_state_at_playback=disabled
prime_restarted_after_debug_state_change=yes
prime_foreground_playback=yes
video_visible=yes
audio_present=yes
playback_quality_observed=observed_quality_or_indicator
download_quality_setting_observed=observed_download_quality_setting
download_size_observed=observed_download_size
black_screen_seen=no
noise_or_static_seen=no
hang_or_reboot_seen=no
abnormal_heat_seen=no
exit_navigation_tested=yes
exit_navigation_method_observed=3button_back_or_equivalent
exit_navigation_result_observed=returned_from_playback_without_display_corruption_or_reboot
exit_navigation_black_screen_seen=no
exit_navigation_noise_or_static_seen=no
exit_navigation_display_corruption_seen=no
exit_navigation_hang_or_reboot_seen=no
exit_navigation_abnormal_heat_seen=no
runtime_evidence_artifact_observed=/path/to/m9010_exact_watch_artifact
runtime_preflight_status_observed=pass
runtime_foreground_status_observed=prime_foreground
runtime_evidence_use_observed=diagnostic_crash_rootcause_only
runtime_collector_classification_observed=prime_m8952_crash_watch_player_exit_live_collect
runtime_protected_layer_signal_count_observed=0
runtime_expected_runtime_observed=m9010
runtime_foreground_derivation_observed=m8952_player_seen_during_player_and_clean_exit
runtime_closure_acceptance_basis_observed=m9010_poweron_commit_admission_exact_x2_invariants
runtime_adb_root_observed=disabled
runtime_player_first_seen_time_observed=observed_timestamp
runtime_player_last_seen_time_observed=observed_timestamp
runtime_during_player_collected_observed=1
runtime_exit_detected_time_observed=observed_timestamp
runtime_video_layer_trace_signal_count_observed=0
runtime_commit_before_signal_count_observed=0
runtime_commit_after_signal_count_observed=0
runtime_commit_pairing_observed=diagnostic_not_matched
runtime_machine_transition_classification_observed=display_power_transition_without_detected_restart
runtime_adb_loss_seen_observed=0
runtime_boot_id_changed_observed=0
runtime_surfaceflinger_pid_changed_observed=0
runtime_composer_pid_changed_observed=0
runtime_system_server_pid_changed_observed=0
runtime_buffer_trace_observed=0
runtime_secure_video_exempt_client_fallback_observed=0
runtime_secure_video_exempt_signal_count_observed=0
# The merge helper must add the remaining M9.010 runtime_secure_exit_*,
# runtime_poweron_guard_*, runtime_exact_reproducer_*, decoder/surface,
# delivery-mode, fatal/reset, and authoritative-continuity fields.
```

For a fresh download path, `playback_mode=new-download` is also acceptable.

## DRM Info

```text
drminfo_app_visible=yes
widevine_entry_visible=yes
security_level_recorded=yes
widevine_security_level_value=observed_security_level
hdcp_info_recorded=yes
hdcp_level_value=observed_hdcp_level
no_blank_or_broken_ui=yes
```

## GPS-less location

```text
closure_status=pass
source_gki_recheck_positive=yes
google_maps_current_marker_visible=yes
google_maps_marker_observed=observed_maps_marker_context
network_provider_positive=yes
network_provider_state_observed=observed_network_provider_state
fused_provider_positive=yes
fused_provider_state_observed=observed_fused_provider_state
gps_satellite_fix_required=no
no_gps_feature_expected=yes
gps_feature_absence_observed=observed_no_gps_feature_expected
location_permission_state_observed=observed_location_permission_state
no_location_regression=yes
```

## Google Play language / install / real update

```text
system_language_japanese=yes
play_store_ui_japanese=yes
new_install_attempted=yes
new_install_result=yes
new_install_package_observed=observed_new_install_package
real_update_available=yes
update_attempted=yes
update_result=yes
updated_package_observed=observed_updated_package
update_version_before_observed=observed_version_before
update_version_after_observed=observed_version_after
```

If Play has no real installed-app update available, keep the update fields
pending.

## Power / thermal / charging / suspend-resume

```text
closure_status=pass
baseline_snapshot_positive=yes
baseline_duration_observed=observed_baseline_duration
thermal_watch_positive=yes
thermal_watch_duration_observed=observed_thermal_watch_duration
thermal_state_observed=observed_peak_or_summary_thermal_state
charging_observation_positive=yes
charging_duration_observed=observed_charging_duration
battery_delta_observed=observed_battery_delta
suspend_resume_positive=yes
suspend_resume_cycle_count_observed=observed_suspend_resume_cycle_count
folio_repeated_close_open_positive=yes
folio_close_open_cycle_count_observed=observed_folio_cycle_count
no_abnormal_heat=yes
no_unexpected_reboot=yes
no_static_or_blackout=yes
```

## Representative practical apps

```text
closure_status=pass
practical_app_package_versions_observed=observed_package_versions
onepassword_workflow_positive=yes
onepassword_workflow_observed=observed_onepassword_workflow
firefox_workflow_positive=yes
firefox_workflow_observed=observed_firefox_workflow
adguard_workflow_positive=yes
adguard_workflow_observed=observed_adguard_workflow
kindle_workflow_positive=yes
kindle_workflow_observed=observed_kindle_workflow
prime_non_protected_ui_positive=yes
prime_non_protected_ui_observed=observed_prime_non_protected_ui
notifications_or_background_resume_positive=yes
notifications_or_background_resume_observed=observed_background_resume
network_transition_positive=yes
network_transition_observed=observed_network_transition
usb_accessory_workflows_positive=yes
usb_accessory_workflows_observed=observed_usb_accessory_workflows
usb_dac_audio_workflow_positive=yes
usb_dac_audio_workflow_observed=observed_usb_dac_audio_workflow
usb_mouse_workflow_positive=yes
usb_mouse_workflow_observed=observed_usb_mouse_workflow
usb_keyboard_workflow_positive=yes
usb_keyboard_workflow_observed=observed_usb_keyboard_workflow
usb_storage_workflow_positive=yes
usb_storage_workflow_observed=observed_usb_storage_workflow
bluetooth_hfp_voice_workflow_positive=yes
bluetooth_hfp_voice_workflow_observed=observed_bluetooth_hfp_voice_workflow
no_app_specific_regression=yes
```

## Safe path

```text
closure_status=pass
safe_path_bundle_observed=observed_safe_path_bundle
slot_b_recovery_bootable=yes
slot_b_recovery_slot_observed=observed_recovery_slot
recovery_adb_accessible=yes
recovery_adb_serial_observed=observed_recovery_adb_serial
recovery_battery_visible=yes
recovery_battery_state_observed=observed_recovery_battery_state
slot_a_android_bootable=yes
slot_a_android_slot_observed=observed_android_slot
slot_a_android_transport_observed=observed_android_transport
userdata_metadata_untouched_or_explicitly_approved=yes
userdata_metadata_state_observed=observed_userdata_metadata_state
no_boot_chain_topology_change=yes
boot_chain_topology_check_observed=observed_boot_chain_check
no_unapproved_slot_b_recovery_mutation=yes
slot_b_recovery_mutation_review_observed=observed_slot_b_recovery_mutation_review
```

## Gate 7

```text
closure_status=pass
all_pass=yes
camera=yes
camera_observed_detail=observed_camera_photo_video_embedded_path
speaker=yes
speaker_observed_detail=observed_speaker_audio_path
bluetooth=yes
bluetooth_observed_detail=observed_bluetooth_media_or_connection
usb=yes
usb_observed_detail=observed_usb_accessory_set
folio=yes
folio_observed_detail=observed_folio_sleep_wake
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
```
EOF

cat >"${artifact_dir}/POST_AUDIT_GUIDE.md" <<'EOF'
# Post-audit guide

After running `closure_audit_command.sh`, read the audit output in this order:

```text
summary.txt
blocking_next_actions.tsv
requirements.tsv
next_actions.tsv
schema_roots.tsv
audit_details.txt
```

Optional local summary reader:

```bash
device/lenovo/kirby/tools/tb321fu_closure_audit_summary_reader.sh \
  --audit-dir /path/to/post_source_gki_hardening_closure_audit
```

The reader only reads local `summary.txt` and prints the completion state plus
the first blocking action. It does not run device commands or change audit
criteria.

For automation that must fail unless final closure is complete, add
`--require-complete`:

```bash
device/lenovo/kirby/tools/tb321fu_closure_audit_summary_reader.sh \
  --audit-dir /path/to/post_source_gki_hardening_closure_audit \
  --require-complete
```

## Summary

`summary.txt` is the first stop. It reports:

```text
classification
final_closure_complete
completion_condition
requirements
blocking_next_actions
active_waitlist
first_blocking_item
first_blocking_status
first_blocking_section
first_blocking_preferred_transfer
first_blocking_next_action
pass_count
pending_count
fail_count
device_operation=none
```

Final commercial-quality closure is not complete unless classification is
`post_source_gki_hardening_closure_pass`, `pending_count=0`, and `fail_count=0`.
After M8.688, the audit summary also records that combined decision directly as
`final_closure_complete=yes/no`.

## Blocking next actions

`blocking_next_actions.tsv` is the short active waitlist. It contains only
`pending` and `fail` rows from the full audit mapping.

After M8.690, `summary.txt` also repeats the first row from that file as
`first_blocking_item`, `first_blocking_status`, `first_blocking_section`,
`first_blocking_preferred_transfer`, and `first_blocking_next_action`. If there
are no blocking rows, those fields are `none`.

Use the columns as follows:

```text
item -> audit requirement row
status -> pending or fail
packet_section -> packet directory or external evidence source to update
preferred_transfer -> preferred env/output file for that packet section
next_action -> concrete evidence needed to clear the row
```

Do not overwrite packet placeholders with incomplete data just to remove a row.
Collect the required evidence, review it, and then transfer only pass-ready env
files that satisfy `PASS_READY_ENV_TEMPLATES.md`.

## Full requirements and traceability

`requirements.tsv` is the authoritative row status table.

`next_actions.tsv` repeats the row-to-action mapping for every emitted row,
including rows that already passed.

`schema_roots.tsv` records whether supplied packet-style artifact roots carried
the expected schema marker.

`audit_details.txt` records the artifact inputs and schema roots used by the
audit.

## Basic smoke boundary

`basic_smoke/` can preserve source-GKI tablet smoke observations, but it is not
passed to the final closure audit directly. The latest helper record is M8.780.
If a final gate remains in `blocking_next_actions.tsv`, the basic smoke lane
does not close it.

## Final gate input checklist

Before replacing any pending packet env file, confirm that the matching
gate-specific observation is actually complete:

- `safe_path/`: slot-B Recovery bootability, Recovery ADB, Recovery battery
  visibility, slot-A Android bootability, userdata/metadata preservation, boot
  chain topology preservation, and no unapproved slot-B Recovery mutation.
- `prime_streaming/`: non-root foreground playback of an HD-capable streaming
  title with visible video and audio, no black screen/static, no hang/reboot,
  and no abnormal heat.
- `prime_downloaded/`: non-root foreground playback of a downloaded or newly
  downloaded protected title with visible video and audio and the same
  instability negatives.
- `drminfo/`: visible DRM Info UI with Widevine entry, observed Widevine
  security-level value, observed HDCP value, and no blank/broken UI.
- `location/`: source-GKI Google Maps current marker through network/fused
  location without treating GNSS satellite fix as required hardware.
- `google_play_language_install_update/`: Japanese UI, successful new install,
  and a real installed-app update after Play offers one.
- `power_thermal/`: long-run thermal, charging, suspend/resume, folio repeated
  close/open, and no abnormal heat/reboot/static/blackout.
- `practical_apps/`: representative 1Password, Firefox, AdGuard, Kindle,
  non-protected Prime UI, notification/background resume, network transition,
  USB-DAC audio, USB mouse, USB keyboard, USB storage, and Bluetooth HFP voice
  workflows without app-specific regressions.
- `gate7/`: all required rows are already positive, including explicit
  Bluetooth HFP voice workflow and USB accessory workflow rows, with zero
  failures and zero pending rows.
EOF

cat >"${artifact_dir}/safe_path/human_safe_path_result.env" <<'EOF'
# Slot-B Recovery / boot-chain safe-path preservation closure.
# Set closure_status=pass only after these preservation facts are explicitly
# true for the final closure image/runtime.
closure_status=pending
safe_path_bundle_observed=pending
slot_b_recovery_bootable=pending
slot_b_recovery_slot_observed=pending
recovery_adb_accessible=pending
recovery_adb_serial_observed=pending
recovery_battery_visible=pending
recovery_battery_state_observed=pending
slot_a_android_bootable=pending
slot_a_android_slot_observed=pending
slot_a_android_transport_observed=pending
userdata_metadata_untouched_or_explicitly_approved=pending
userdata_metadata_state_observed=pending
no_boot_chain_topology_change=pending
boot_chain_topology_check_observed=pending
no_unapproved_slot_b_recovery_mutation=pending
slot_b_recovery_mutation_review_observed=pending
safe_path_bundle=device_info/slot_b_lineage_recovery_battery_adb_20260708
artifact_notes=
human_notes=
EOF

cat >"${artifact_dir}/basic_smoke/human_basic_smoke_result.env" <<'EOF'
# Optional source-GKI basic tablet smoke helper.
# This file preserves human spot-check observations. It is not consumed
# directly by the final closure audit, and source_gki_basic_smoke_status=pass
# does not close Prime, DRM Info, Google Play real update, long-run power,
# practical-app, safe-path, or strict Gate 7 gates.
source_gki_baseline=M8.601
latest_confirmed_record=device/lenovo/kirby/documents/20260713_m8.780_latest_basic_smoke_human_confirmation.env
latest_confirmation_milestone=M8.780
closure_gate_consumed_by_audit=no
source_gki_basic_smoke_status=pass_m8.651_reconfirmed_m8.675_m8.723_m8.780
boot_home_display_normal=pass
touch_operation_normal=pass
wifi_connected_and_communicating=pass
speaker_audio_audible=pass
camera_photo_smoke_positive=pass
camera_short_video_smoke_positive=pass
no_abnormal_heat=pass
no_immediate_reboot=pass
no_static_or_noise_display=pass
no_blackout=pass
folio_close_open_sleep_wake_positive=pass
usb_accessory_smoke_positive=pass
usb_accessory_type_observed=representative_accessory_smoke
artifact_notes=
human_notes=
EOF

cat >"${artifact_dir}/prime_streaming/human_playback_result.env" <<'EOF'
# Prime Video HD-capable streaming playback.
# This artifact is invalid if adb root was enabled during playback.
source_gki_baseline=M8.601
playback_mode=streaming
title_class=hd-capable
adb_root_state_at_playback=pending
prime_restarted_after_debug_state_change=pending
prime_foreground_playback=pending
video_visible=pending
audio_present=pending
playback_quality_observed=pending
black_screen_seen=pending
noise_or_static_seen=pending
hang_or_reboot_seen=pending
abnormal_heat_seen=pending
exit_navigation_tested=pending
exit_navigation_method_observed=pending
exit_navigation_result_observed=pending
exit_navigation_black_screen_seen=pending
exit_navigation_noise_or_static_seen=pending
exit_navigation_display_corruption_seen=pending
exit_navigation_hang_or_reboot_seen=pending
exit_navigation_abnormal_heat_seen=pending
runtime_evidence_artifact_observed=pending
runtime_preflight_status_observed=pending
runtime_foreground_status_observed=pending
runtime_evidence_use_observed=pending
runtime_collector_classification_observed=pending
runtime_protected_layer_signal_count_observed=pending
runtime_expected_runtime_observed=pending
runtime_foreground_derivation_observed=pending
runtime_closure_acceptance_basis_observed=pending
runtime_adb_root_observed=pending
runtime_player_first_seen_time_observed=pending
runtime_player_last_seen_time_observed=pending
runtime_during_player_collected_observed=pending
runtime_exit_detected_time_observed=pending
runtime_video_layer_trace_signal_count_observed=pending
runtime_commit_before_signal_count_observed=pending
runtime_commit_after_signal_count_observed=pending
runtime_commit_pairing_observed=pending
runtime_machine_transition_classification_observed=pending
runtime_adb_loss_seen_observed=pending
runtime_boot_id_changed_observed=pending
runtime_surfaceflinger_pid_changed_observed=pending
runtime_composer_pid_changed_observed=pending
runtime_system_server_pid_changed_observed=pending
runtime_buffer_trace_observed=pending
runtime_secure_video_exempt_client_fallback_observed=pending
runtime_secure_video_exempt_signal_count_observed=pending
download_quality_label=not_applicable
download_size_observed=not_applicable
title_or_content_class_notes=
human_notes=

# For pass, use:
# adb_root_state_at_playback=disabled
# prime_restarted_after_debug_state_change=yes
# prime_foreground_playback=yes
# video_visible=yes
# audio_present=yes
# black_screen_seen=no
# noise_or_static_seen=no
# hang_or_reboot_seen=no
# abnormal_heat_seen=no
# exit_navigation_tested=yes
# exit_navigation_method_observed=3button_back_or_equivalent
# exit_navigation_result_observed=returned_from_playback_without_display_corruption_or_reboot
# exit_navigation_black_screen_seen=no
# exit_navigation_noise_or_static_seen=no
# exit_navigation_display_corruption_seen=no
# exit_navigation_hang_or_reboot_seen=no
# exit_navigation_abnormal_heat_seen=no
# runtime_evidence_artifact_observed=/path/to/m9010_exact_watch_artifact
# runtime_preflight_status_observed=pass
# runtime_foreground_status_observed=prime_foreground
# runtime_evidence_use_observed=diagnostic_crash_rootcause_only
# runtime_collector_classification_observed=prime_m8952_crash_watch_player_exit_live_collect
# runtime_expected_runtime_observed=m9010
# runtime_closure_acceptance_basis_observed=m9010_poweron_commit_admission_exact_x2_invariants
# runtime_protected_layer_signal_count_observed=0
# Fill every additional runtime_* field from prime_apply_runtime_fields_to_human_env_command.sh.
EOF

cat >"${artifact_dir}/prime_downloaded/human_playback_result.env" <<'EOF'
# Prime Video downloaded or newly downloaded protected playback.
# This artifact is invalid if adb root was enabled during playback.
source_gki_baseline=M8.601
playback_mode=downloaded
title_class=hd-capable
adb_root_state_at_playback=pending
prime_restarted_after_debug_state_change=pending
prime_foreground_playback=pending
video_visible=pending
audio_present=pending
playback_quality_observed=pending
black_screen_seen=pending
noise_or_static_seen=pending
hang_or_reboot_seen=pending
abnormal_heat_seen=pending
exit_navigation_tested=pending
exit_navigation_method_observed=pending
exit_navigation_result_observed=pending
exit_navigation_black_screen_seen=pending
exit_navigation_noise_or_static_seen=pending
exit_navigation_display_corruption_seen=pending
exit_navigation_hang_or_reboot_seen=pending
exit_navigation_abnormal_heat_seen=pending
runtime_evidence_artifact_observed=pending
runtime_preflight_status_observed=pending
runtime_foreground_status_observed=pending
runtime_evidence_use_observed=pending
runtime_collector_classification_observed=pending
runtime_protected_layer_signal_count_observed=pending
runtime_expected_runtime_observed=pending
runtime_foreground_derivation_observed=pending
runtime_closure_acceptance_basis_observed=pending
runtime_adb_root_observed=pending
runtime_player_first_seen_time_observed=pending
runtime_player_last_seen_time_observed=pending
runtime_during_player_collected_observed=pending
runtime_exit_detected_time_observed=pending
runtime_video_layer_trace_signal_count_observed=pending
runtime_commit_before_signal_count_observed=pending
runtime_commit_after_signal_count_observed=pending
runtime_commit_pairing_observed=pending
runtime_machine_transition_classification_observed=pending
runtime_adb_loss_seen_observed=pending
runtime_boot_id_changed_observed=pending
runtime_surfaceflinger_pid_changed_observed=pending
runtime_composer_pid_changed_observed=pending
runtime_system_server_pid_changed_observed=pending
runtime_buffer_trace_observed=pending
runtime_secure_video_exempt_client_fallback_observed=pending
runtime_secure_video_exempt_signal_count_observed=pending
download_quality_label=
download_quality_setting_observed=pending
download_size_observed=
title_or_content_class_notes=
human_notes=

# If the artifact is from a newly downloaded title, set:
# playback_mode=new-download
# For pass, use:
# runtime_evidence_artifact_observed=/path/to/m9010_exact_watch_artifact
# runtime_preflight_status_observed=pass
# runtime_foreground_status_observed=prime_foreground
# runtime_evidence_use_observed=diagnostic_crash_rootcause_only
# runtime_collector_classification_observed=prime_m8952_crash_watch_player_exit_live_collect
# runtime_expected_runtime_observed=m9010
# runtime_closure_acceptance_basis_observed=m9010_poweron_commit_admission_exact_x2_invariants
# runtime_protected_layer_signal_count_observed=0
# Fill every additional runtime_* field from prime_apply_runtime_fields_to_human_env_command.sh.
EOF

cat >"${artifact_dir}/drminfo/human_visual_confirmation_template.env" <<'EOF'
# DRM Info visual/report confirmation.
# Allowed pass values: yes or pass.
drminfo_app_visible=pending
widevine_entry_visible=pending
security_level_recorded=pending
widevine_security_level_value=pending
hdcp_info_recorded=pending
hdcp_level_value=pending
no_blank_or_broken_ui=pending
notes=
EOF

cat >"${artifact_dir}/google_play_language_install_update/human_play_result_template.env" <<'EOF'
# Google Play language, install, and real update flow closure.
# closure_status is not used for this gate; every non-note field below must be
# explicit and positive. Keep real_update_available=pending/no until Play
# actually offers an installed-app update.
system_language_japanese=pending
play_store_ui_japanese=pending
new_install_attempted=pending
new_install_result=pending
new_install_package_observed=pending
real_update_available=pending
update_attempted=pending
update_result=pending
updated_package_observed=pending
update_version_before_observed=pending
update_version_after_observed=pending
account_network_state_summary=
notes=
EOF

cat >"${artifact_dir}/location/human_location_closure_result.env" <<'EOF'
# GPS-less TB321FU network/fused location closure.
# Physical GNSS satellite fix is not required for the default runtime because
# TB321FU is treated as GPS-less.
# For pass, every non-note field below must be explicit and positive/negative
# as appropriate; closure_status=pass alone is not sufficient.
closure_status=pending
location_target=gpsless_network_fused
source_gki_recheck_positive=pending
google_maps_current_marker_visible=pending
google_maps_marker_observed=pending
network_provider_positive=pending
network_provider_state_observed=pending
fused_provider_positive=pending
fused_provider_state_observed=pending
gps_satellite_fix_required=no
no_gps_feature_expected=yes
gps_feature_absence_observed=pending
location_permission_state_observed=pending
no_location_regression=pending
artifact_notes=
human_notes=
EOF

cat >"${artifact_dir}/power_thermal/human_closure_result.env" <<'EOF'
# Power / thermal / charging / suspend-resume closure.
# Set closure_status=pass only after the corresponding runtime artifacts are positive.
# closure_status=pass alone is not sufficient; every non-note field below must
# be explicit and positive.
closure_status=pending
baseline_snapshot_positive=pending
baseline_duration_observed=pending
thermal_watch_positive=pending
thermal_watch_duration_observed=pending
thermal_state_observed=pending
charging_observation_positive=pending
charging_duration_observed=pending
battery_delta_observed=pending
suspend_resume_positive=pending
suspend_resume_cycle_count_observed=pending
folio_repeated_close_open_positive=pending
folio_close_open_cycle_count_observed=pending
no_abnormal_heat=pending
no_unexpected_reboot=pending
no_static_or_blackout=pending
artifact_notes=
human_notes=
EOF

cat >"${artifact_dir}/practical_apps/practical_apps_closure_result.env" <<'EOF'
# Representative practical app closure.
# Set closure_status=pass only after representative workflows are positive.
# closure_status=pass alone is not sufficient; every non-note field below must
# be explicit and positive.
closure_status=pending
practical_app_package_versions_observed=pending
onepassword_workflow_positive=pending
onepassword_workflow_observed=pending
firefox_workflow_positive=pending
firefox_workflow_observed=pending
adguard_workflow_positive=pending
adguard_workflow_observed=pending
kindle_workflow_positive=pending
kindle_workflow_observed=pending
prime_non_protected_ui_positive=pending
prime_non_protected_ui_observed=pending
notifications_or_background_resume_positive=pending
notifications_or_background_resume_observed=pending
network_transition_positive=pending
network_transition_observed=pending
usb_accessory_workflows_positive=pending
usb_accessory_workflows_observed=pending
usb_dac_audio_workflow_positive=pending
usb_dac_audio_workflow_observed=pending
usb_mouse_workflow_positive=pending
usb_mouse_workflow_observed=pending
usb_keyboard_workflow_positive=pending
usb_keyboard_workflow_observed=pending
usb_storage_workflow_positive=pending
usb_storage_workflow_observed=pending
bluetooth_hfp_voice_workflow_positive=pending
bluetooth_hfp_voice_workflow_observed=pending
no_app_specific_regression=pending
artifact_notes=
human_notes=
EOF

cat >"${artifact_dir}/gate7/final_gate7_result.env" <<'EOF'
# Strict Gate 7 all-pass closure.
# This is only a pointer/result note; the actual Gate 7 audit artifact should
# still be supplied with --gate7-artifact to the closure audit.
closure_status=pending
gate7_artifact=
camera=pending
camera_observed_detail=pending
speaker=pending
speaker_observed_detail=pending
bluetooth=pending
bluetooth_observed_detail=pending
usb=pending
usb_observed_detail=pending
folio=pending
folio_observed_detail=pending
bluetooth_hfp_voice_workflow=pending
usb_accessory_workflows=pending
usb_dac_audio_workflow=pending
usb_mouse_workflow=pending
usb_keyboard_workflow=pending
usb_storage_workflow=pending
observed_field_contracts_reviewed=pending
drminfo_observed_values_reviewed=pending
prime_observed_quality_reviewed=pending
google_play_observed_package_versions_reviewed=pending
location_observed_network_fused_reviewed=pending
power_observed_duration_cycle_reviewed=pending
practical_apps_observed_workflows_reviewed=pending
safe_path_observed_invariants_reviewed=pending
summary_failures=pending
summary_pending=pending
all_pass=pending
notes=
EOF

cat >"${artifact_dir}/closure_audit_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

device/lenovo/kirby/tools/tb321fu_post_source_gki_hardening_closure_audit.sh \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/post_source_gki_hardening_closure_audit_\$(date +%Y%m%d_%H%M%S) \\
  --safe-path-artifact '${artifact_dir}/safe_path' \\
  --prime-artifact '${artifact_dir}/prime_streaming' \\
  --prime-artifact '${artifact_dir}/prime_downloaded' \\
  --drminfo-artifact '${artifact_dir}/drminfo' \\
  --location-artifact '${artifact_dir}/location' \\
  --google-play-artifact '${artifact_dir}/google_play_language_install_update' \\
  --power-artifact '${artifact_dir}/power_thermal' \\
  --practical-apps-artifact '${artifact_dir}/practical_apps' \\
  --gate7-artifact '${artifact_dir}/gate7'
EOF

cat >"${artifact_dir}/runtime_collection_commands.md" <<EOF
# Runtime collection command references

Before collecting or copying conclusions, review:

\`\`\`text
SCHEMA.md
FIELD_GUIDE.md
PASS_READY_ENV_TEMPLATES.md
POST_AUDIT_GUIDE.md
\`\`\`

The final closure audit expects the current packet schema:

\`\`\`text
post_source_gki_closure_packet_m8825
\`\`\`

If old or ad hoc artifacts are used as source evidence, copy reviewed field
values into this current packet before running \`closure_audit_command.sh\`.
Otherwise the audit's \`closure_packet_schema\` row remains pending.

After M8.674, the transfer helper is intentionally pass-ready-only. Use it only
for reviewed env files whose values already satisfy \`PASS_READY_ENV_TEMPLATES.md\`.
Do not use it to overwrite generated placeholders with pending, blocked,
root-enabled Prime, ambiguous, audio-only, update-unavailable, or failed
observations. Leave those placeholders pending until the matching evidence is
complete.

Optional local transfer helper:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_closure_packet_transfer.sh \\
  --packet-dir '${artifact_dir}' \\
  --safe-path /path/to/human_safe_path_result.env \\
  --prime-streaming /path/to/streaming/human_playback_result.env \\
  --prime-downloaded /path/to/downloaded/human_playback_result.env \\
  --drminfo /path/to/human_visual_confirmation_template.env \\
  --location /path/to/human_location_closure_result.env \\
  --google-play /path/to/human_play_result_template.env \\
  --power /path/to/human_closure_result.env \\
  --practical-apps /path/to/practical_apps_closure_result.env \\
  --gate7 /path/to/final_gate7_result.env \\
  --overwrite
\`\`\`

The helper copies local files only. It refuses packet schema mismatches, missing
required keys, existing destinations unless \`--overwrite\` is supplied, and
non-pass gate values. Pending or incomplete env files should remain as packet
placeholders.

Current Prime watch/runtime source:

\`\`\`text
device/lenovo/kirby/tools/tb321fu_prime_m8952_crash_watch_collect.sh
\`\`\`

After the human Prime retest is complete and reviewed as pass, transfer the
reviewed streaming and downloaded human_playback_result.env files into this
closure packet with:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_closure_packet_transfer.sh \\
  --packet-dir '${artifact_dir}' \\
  --prime-streaming /path/to/streaming/human_playback_result.env \\
  --prime-downloaded /path/to/downloaded_or_new_download/human_playback_result.env \\
  --overwrite
\`\`\`

Do not run that transfer while either Prime retest env remains pending,
root-enabled, audio-only, failed, or unreviewed.

Prime M9.010 exact PowerOn-guard playback/exit watch session:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_m8952_crash_watch_collect.sh \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/m9010_prime_exact_watch_\$(date +%Y%m%d_%H%M%S) \\
  --expected-runtime m9010 \\
  --timeout-seconds 1800 \\
  --interval-seconds 1 \\
  --exit-grace-seconds 5 \\
  --collect-on-timeout
\`\`\`

DRM Info visual session:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_drminfo_post_source_gki_visual_session.sh \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/post_source_gki_drminfo_visual_\$(date +%Y%m%d_%H%M%S)
\`\`\`

Power thermal baseline:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_power_thermal_post_source_gki_session.sh \\
  baseline \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/post_source_gki_power_baseline_\$(date +%Y%m%d_%H%M%S)
\`\`\`

Practical apps plan:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_practical_apps_post_source_gki_session.sh \\
  plan \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/post_source_gki_practical_apps_plan_\$(date +%Y%m%d_%H%M%S)
\`\`\`

Google Play install window:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_google_play_post_source_gki_session.sh \\
  install-window \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/post_source_gki_google_play_install_\$(date +%Y%m%d_%H%M%S)
\`\`\`

Google Play real update window:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_google_play_post_source_gki_session.sh \\
  update-window \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/post_source_gki_google_play_real_update_\$(date +%Y%m%d_%H%M%S)
\`\`\`

Safe path, GPS-less location, and strict Gate 7:

\`\`\`text
safe_path/ requires explicit slot-B Recovery safe-path evidence.
location/ requires source-GKI Google Maps network/fused current-location evidence.
gate7/ requires the strict Gate 7 all-pass summary fields plus the M8.813
observed-contract review flags.
\`\`\`

Safe-path closure evidence plan:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_safe_path_closure_evidence_plan.sh \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/post_source_gki_safe_path_closure_plan_\$(date +%Y%m%d_%H%M%S)
\`\`\`

GPS-less location closure evidence plan:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_gpsless_location_closure_plan.sh \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/post_source_gki_gpsless_location_closure_plan_\$(date +%Y%m%d_%H%M%S)
\`\`\`

Runtime wrapper directories are source evidence. Copy their conclusions into
the packet fields before running closure_audit_command.sh.

Preferred transfer files:

\`\`\`text
safe_path/ -> human_safe_path_result.env from tb321fu_safe_path_closure_evidence_plan.sh
prime_streaming/ -> reviewed streaming human_playback_result.env with strict current Prime runtime fields
prime_downloaded/ -> reviewed downloaded/new-download human_playback_result.env with strict current Prime runtime fields
drminfo/ -> human_visual_confirmation_template.env from the DRM Info wrapper
location/ -> human_location_closure_result.env from tb321fu_gpsless_location_closure_plan.sh
google_play_language_install_update/ -> human_play_result_template.env from the Google Play wrapper
power_thermal/ -> human_closure_result.env from the power/thermal wrapper
practical_apps/ -> practical_apps_closure_result.env from the practical-app wrapper
gate7/ -> Gate 7 all-pass auditor output or final_gate7_result.env
\`\`\`

Do not copy a failing \`classification=source_gki_gate7_all_pass_fail\` artifact
as Gate 7 all-pass evidence. Do not use \`basic_smoke/\` directly as final
closure evidence.

Optional basic smoke helper:

\`\`\`text
basic_smoke/ can preserve source-GKI human smoke observations, but it is not
passed to the final closure audit. The latest recorded basic smoke confirmation
is M8.780:
device/lenovo/kirby/documents/20260713_m8.780_latest_basic_smoke_human_confirmation.env
Reviewed facts must be copied into the specific closure packet sections they
support.
\`\`\`
EOF

cat >"${artifact_dir}/EVIDENCE_CHECK_GUIDE.md" <<'EOF'
# Evidence pre-audit guide

This guide is a local input-quality pass before the final closure audit. It does
not replace human observation, wrapper artifacts, strict Gate 7 audit, or the
final closure audit.

## Required order

1. Complete the human/runtime observation for a gate.
2. Fill that gate's env file in this packet.
3. Run the gate-specific evidence checker.
4. Fix pending or failing packet fields.
5. After every gate-specific checker is pass-ready, run the aggregate checker.
6. Only then run the final closure audit.

## Gate-specific checkers

```bash
./prime_evidence_check_command.sh
./drminfo_evidence_check_command.sh
./location_evidence_check_command.sh
./google_play_evidence_check_command.sh
./power_thermal_evidence_check_command.sh
./practical_apps_evidence_check_command.sh
./safe_path_evidence_check_command.sh
./gate7_from_packet_command.sh
./gate7_evidence_check_command.sh
```

## Aggregate checker

```bash
./closure_packet_evidence_check_command.sh
```

Acceptable aggregate classifications:

```text
closure_packet_evidence_check_pass
closure_packet_evidence_check_pass_with_update_pending
```

The `pass_with_update_pending` classification only means the packet's Google
Play language/install values are pass-ready while Play has not yet offered a
real installed-app update. Final closure still cannot complete until the final
closure audit accepts the complete evidence set.

`closure_packet_evidence_check_pending` is the expected classification for an
incomplete packet with pending fields and no failing field. Continue the listed
gate observations; do not treat pending as pass or as a hard failure.

## Hard failures

Do not proceed to final closure audit while any checker reports:

```text
*_evidence_check_fail
closure_packet_evidence_check_fail
```

Do not treat these checkers as proof of runtime behavior. They only confirm that
packet env fields are internally pass-ready.
EOF

cat >"${artifact_dir}/NEXT_HUMAN_ACTIONS.md" <<EOF
# Next human actions for this closure packet

Packet:

\`\`\`text
${artifact_dir}
\`\`\`

Use this file as the short active checklist. The detailed field contract remains
in \`FIELD_GUIDE.md\` and \`PASS_READY_ENV_TEMPLATES.md\`.

## 1. Active feature gate: Prime Video

Active runtime: M9.010 slot-A \`vendor_a\` with source-GKI and non-root ADB.
M9.013 accepts the exact PowerOn Commit-side admission runtime contract through
the runtime-field extractor, merge helper, evidence checker, transfer preflight,
and final audit. Use strict \`--expected-runtime m9010\` for new watcher
evidence.

Current Prime status keys:

\`\`\`text
prime_previous_playback_observation=M9.008_exact_sequence_hard_warm_reset_after_poweron_security_phase_flip
prime_latest_human_observation=M9.014_shared_exact_reproducer_still_no_longer_crashes
prime_latest_operator_status=M9.015_runtime_contract_and_human_env_prepare_helper_ready_real_human_prime_envs_pending
\`\`\`

Preferred watch command:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_m8952_crash_watch_collect.sh \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/m9010_prime_exact_watch_\$(date +%Y%m%d_%H%M%S) \\
  --expected-runtime m9010 \\
  --timeout-seconds 1800 \\
  --interval-seconds 1 \\
  --exit-grace-seconds 5 \\
  --collect-on-timeout
\`\`\`

Fill these files after human non-root playback/exit validation:

\`\`\`text
/path/to/streaming/human_playback_result.env
/path/to/downloaded_or_new_download/human_playback_result.env
\`\`\`

Preferred real env preparation helper after reviewed human observations are
available:

\`\`\`bash
${artifact_dir}/prime_m9010_observation_import_command.sh \\
  --write-templates /path/to/prime_observation_templates
\`\`\`

After filling those two short observation env files, import them:

\`\`\`bash
${artifact_dir}/prime_m9010_observation_import_command.sh \\
  --streaming-observation /path/to/prime_observation_templates/streaming_observation.env \\
  --downloaded-observation /path/to/prime_observation_templates/downloaded_observation.env \\
  --output-dir /path/to/prime_m9010_real_env_import \\
  --packet-dir ${artifact_dir}
\`\`\`

The import helper runs the M9.015 env prepare helper, the Prime evidence
checker, and Prime transfer dry-run. For a single env, call the lower-level
prepare helper directly:

\`\`\`bash
${artifact_dir}/prime_m9010_human_env_prepare_command.sh \\
  --playback-mode streaming \\
  --runtime-artifact /path/to/streaming_m9010_watch_artifact \\
  --output /path/to/streaming/human_playback_result.env \\
  --title-class hd-capable \\
  --playback-quality-observed observed_quality_token \\
  --video-visible yes \\
  --audio-present yes \\
  --black-screen-seen no \\
  --noise-or-static-seen no \\
  --hang-or-reboot-seen no \\
  --abnormal-heat-seen no \\
  --exit-navigation-tested yes \\
  --exit-navigation-method-observed observed_back_path_token \\
  --exit-navigation-result-observed returned_without_display_corruption_or_reboot \\
  --exit-navigation-black-screen-seen no \\
  --exit-navigation-noise-or-static-seen no \\
  --exit-navigation-display-corruption-seen no \\
  --exit-navigation-hang-or-reboot-seen no \\
  --exit-navigation-abnormal-heat-seen no \\
  --prime-restarted-after-debug-state-change yes \\
  --prime-foreground-playback yes \\
  --adb-root-state-at-playback disabled
\`\`\`

For downloaded/new-download, use \`--playback-mode downloaded\` or
\`--playback-mode new-download\` and add:

\`\`\`bash
  --download-quality-setting-observed observed_download_quality_token \\
  --download-size-observed observed_download_size_token
\`\`\`

Before starting Prime playback, run the watch wrapper. It confirms the exact
M9.010 runtime, non-root ADB, PowerOn guard properties, and display service
before waiting for PlayerActivity.

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_m8952_crash_watch_collect.sh \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/m9010_prime_exact_watch_\$(date +%Y%m%d_%H%M%S) \\
  --expected-runtime m9010 \\
  --timeout-seconds 1800 \\
  --interval-seconds 1 \\
  --exit-grace-seconds 5 \\
  --collect-on-timeout
\`\`\`

Only after both are pass-reviewed, dry-run the Prime-specific transfer helper:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh \\
  --packet-dir '${artifact_dir}' \\
  --streaming /path/to/streaming/human_playback_result.env \\
  --downloaded /path/to/downloaded_or_new_download/human_playback_result.env
\`\`\`

Write only after the dry-run passes and replacing this packet's Prime env files
is intended:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh \\
  --packet-dir '${artifact_dir}' \\
  --streaming /path/to/streaming/human_playback_result.env \\
  --downloaded /path/to/downloaded_or_new_download/human_playback_result.env \\
  --write --overwrite
\`\`\`

If static/noise, black screen, hang, reboot/restart, abnormal heat, or
display/touch loss recurs, leave Prime untouched and collect post-reboot
evidence before changing app/debug state.

Post-reboot collection command after Android/ADB returns:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_evidence_plan.sh \\
  --scenario post-reboot-collect \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/m8908_prime_static_reboot_post_reboot_\$(date +%Y%m%d_%H%M%S)
\`\`\`

If pstore/tombstones are permission-denied and the protected playback window is
already over, use the root-assisted collector only after the reboot:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_evidence_plan.sh \\
  --scenario post-reboot-collect \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/m8908_prime_static_reboot_post_reboot_root_\$(date +%Y%m%d_%H%M%S) \\
  --adb-root-for-pstore
\`\`\`

Then classify the collected artifact before selecting the next implementation
branch:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_triage.sh \\
  --artifact-dir /path/to/m8908_prime_static_reboot_post_reboot_artifact
\`\`\`

Packet-local shortcuts generated with this closure packet:

\`\`\`bash
${artifact_dir}/prime_post_reboot_collect_command.sh
${artifact_dir}/prime_post_reboot_collect_root_command.sh
${artifact_dir}/prime_post_reboot_triage_command.sh /path/to/m8908_prime_static_reboot_post_reboot_artifact
\`\`\`

## 2. Hardening gates that still need human evidence

- \`drminfo/\`: visually confirm DRM Info UI, Widevine security level, and HDCP
  value.
- \`location/\`: recheck Google Maps current location on source-GKI using
  network/fused location; GNSS satellite lock is not required for TB321FU.
- \`google_play_language_install_update/\`: Japanese UI and new install are
  required; the real update fields stay pending until Play offers an installed
  app update.
- \`power_thermal/\`: long-run thermal, charging, suspend/resume, folio cycles,
  and no abnormal heat/reboot/static/blackout.
- \`practical_apps/\`: 1Password, Firefox, AdGuard, Kindle, non-protected Prime
  UI, background/notification resume, network transition, USB-DAC, USB mouse,
  USB keyboard, USB storage, and Bluetooth HFP voice.
- \`safe_path/\`: explicit slot-B Recovery safe-path evidence and no unapproved
  slot-B Recovery mutation.
- \`gate7/\`: strict all-pass after all required gate rows and observed-contract
  reviews are positive. After Prime and every other packet checker is pass-ready,
  use \`gate7_from_packet_command.sh\` to generate a fail-closed Gate 7 env from
  packet state plus explicit camera/speaker/Bluetooth/USB/folio detail tokens.

Packet-local shortcuts for these hardening gates:

\`\`\`bash
${artifact_dir}/drminfo_visual_session_command.sh
${artifact_dir}/gpsless_location_closure_plan_command.sh
${artifact_dir}/google_play_install_session_command.sh
${artifact_dir}/google_play_update_session_command.sh
${artifact_dir}/power_thermal_session_command.sh
${artifact_dir}/practical_apps_session_command.sh
${artifact_dir}/safe_path_closure_plan_command.sh
${artifact_dir}/gate7_from_packet_command.sh
\`\`\`

## 3. Final audit

Run only after reviewed evidence has been transferred and no packet section is
still pending:

\`\`\`bash
${artifact_dir}/closure_audit_command.sh
\`\`\`

Final closure is valid only if the audit reports:

\`\`\`text
final_closure_complete=yes
classification=post_source_gki_hardening_closure_pass
pending_count=0
fail_count=0
\`\`\`
EOF

cat >"${artifact_dir}/HARDENING_QUEUE.md" <<EOF
# Ordered hardening queue

Packet:

\`\`\`text
${artifact_dir}
\`\`\`

Use this as the short execution order for remaining human-dependent gates. The
packet-local \`NEXT_HUMAN_ACTIONS.md\`, \`FIELD_GUIDE.md\`, and
\`PASS_READY_ENV_TEMPLATES.md\` remain authoritative for exact field semantics.

## 1. Prime Video protected playback

Current status:

\`\`\`text
prime_previous_playback_observation=M9.008_exact_sequence_hard_warm_reset_after_poweron_security_phase_flip
prime_latest_human_observation=M9.014_shared_exact_reproducer_still_no_longer_crashes
prime_latest_operator_status=M9.015_runtime_contract_and_human_env_prepare_helper_ready_real_human_prime_envs_pending
\`\`\`

Run preflight first:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_m8952_crash_watch_collect.sh \\
  --serial ${serial} \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/m9010_prime_exact_watch_\$(date +%Y%m%d_%H%M%S) \\
  --expected-runtime m9010 \\
  --timeout-seconds 1800 \\
  --interval-seconds 1 \\
  --exit-grace-seconds 5 \\
  --collect-on-timeout
\`\`\`

Then perform the M9.010 human playback and 3-button/back exit test while the
watcher is live.
Fill using the preferred M9.015 helper:

\`\`\`text
/path/to/streaming/human_playback_result.env
/path/to/downloaded_or_new_download/human_playback_result.env
\`\`\`

Use \`${artifact_dir}/prime_m9010_observation_import_command.sh\` to create and
import the short reviewed observation env files, or use
\`${artifact_dir}/prime_m9010_human_env_prepare_command.sh\` directly with
explicit reviewed human observation fields and the matching
\`--runtime-artifact\`, \`--runtime-summary\`, or \`--runtime-fields\` source.
These helpers refuse root-enabled, unresolved, synthetic-by-default, and
delivery-mismatched values.

After both reviewed env files include the strict M9.013/M9.015 M9.010 runtime
evidence fields,
dry-run the Prime-specific transfer helper:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh --packet-dir ${artifact_dir} \\
  --streaming /path/to/streaming/human_playback_result.env \\
  --downloaded /path/to/downloaded_or_new_download/human_playback_result.env
\`\`\`

Write only after the dry-run passes and replacement is intended:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh --packet-dir ${artifact_dir} \\
  --streaming /path/to/streaming/human_playback_result.env \\
  --downloaded /path/to/downloaded_or_new_download/human_playback_result.env \\
  --write --overwrite
\`\`\`

If static/noise, blackout, hang, reboot/restart, abnormal heat, or display/touch
loss recurs, wait for Android/ADB to return and use:

\`\`\`bash
${artifact_dir}/prime_post_reboot_collect_command.sh
${artifact_dir}/prime_post_reboot_triage_command.sh /path/to/prime_post_reboot_artifact
\`\`\`

Use the root collector only after protected playback is over and normal
post-reboot collection cannot read required pstore/tombstone evidence:

\`\`\`bash
${artifact_dir}/prime_post_reboot_collect_root_command.sh
\`\`\`

## 2. DRM Info visual/report closure

\`\`\`bash
${artifact_dir}/drminfo_visual_session_command.sh
\`\`\`

Target packet section:

\`\`\`text
${artifact_dir}/drminfo/
\`\`\`

## 3. GPS-less network/fused location

\`\`\`bash
${artifact_dir}/gpsless_location_closure_plan_command.sh
\`\`\`

Target packet section:

\`\`\`text
${artifact_dir}/location/
\`\`\`

## 4. Google Play language/install/update

Run the install/language session when ready:

\`\`\`bash
${artifact_dir}/google_play_install_session_command.sh
\`\`\`

Run the real-update session only when Play offers an installed app update:

\`\`\`bash
${artifact_dir}/google_play_update_session_command.sh
\`\`\`

Target packet section:

\`\`\`text
${artifact_dir}/google_play_language_install_update/
\`\`\`

## 5. Power, thermal, charging, suspend/resume, folio

\`\`\`bash
${artifact_dir}/power_thermal_session_command.sh
\`\`\`

Target packet section:

\`\`\`text
${artifact_dir}/power_thermal/
\`\`\`

## 6. Representative practical apps and accessories

\`\`\`bash
${artifact_dir}/practical_apps_session_command.sh
\`\`\`

Target packet section:

\`\`\`text
${artifact_dir}/practical_apps/
\`\`\`

## 7. Slot-B Recovery safe path

\`\`\`bash
${artifact_dir}/safe_path_closure_plan_command.sh
\`\`\`

Target packet section:

\`\`\`text
${artifact_dir}/safe_path/
\`\`\`

## 8. Final transfer and audit

After reviewed pass-ready evidence is in the packet sections, use:

\`\`\`bash
${artifact_dir}/closure_audit_command.sh
\`\`\`

Do not close unless it reports:

\`\`\`text
final_closure_complete=yes
classification=post_source_gki_hardening_closure_pass
pending_count=0
fail_count=0
\`\`\`
EOF

cat >"${artifact_dir}/OBSERVATION_IMPORT_REVIEW.md" <<EOF
# Observation import review

This packet is generated from the current closure schema. It intentionally
imports only helper-level observations that are already represented by durable
machine-readable records and are safe to preserve without claiming final closure
of unrelated gates.

## Imported into this packet

- \`basic_smoke/human_basic_smoke_result.env\` is prefilled from the latest
  source-GKI basic-smoke human confirmation lineage, ending at M8.780:

\`\`\`text
device/lenovo/kirby/documents/20260713_m8.780_latest_basic_smoke_human_confirmation.env
\`\`\`

This confirms boot/home display, touch, Wi-Fi communication, speaker audio,
LineageOS camera photo and short-video smoke, absence of abnormal heat,
immediate reboot, static/noise display, or blackout during the smoke window,
folio close/open sleep/wake, and representative USB accessory smoke.

## Not automatically promoted to final closure pass

The imported basic-smoke helper does not close these final gates:

- \`prime_streaming/\`
- \`prime_downloaded/\`
- \`drminfo/\`
- \`location/\`
- \`google_play_language_install_update/\`
- \`power_thermal/\`
- \`practical_apps/\`
- \`safe_path/\`
- \`gate7/\`

Historical human-positive observations for camera, speaker, USB accessories,
Bluetooth HFP, folio, Maps, and similar components remain useful context, but
the current final closure packet requires the gate-specific observed fields in
the packet sections above. Do not convert historical or broad observations into
pass values unless they satisfy the exact current field contract and have been
reviewed for the current baseline.

## Current active blocker

Prime Video protected playback remains the active feature gate. M9.013 runtime
evidence must preserve the actual M8.952 watcher classification and show strict
M9.010 preflight pass, non-root exact PlayerActivity capture, exact former-
reproducer cycles, bounded per-wake PowerOn guard metrics, secure decoder/
player-surface evidence, delivery-mode telemetry, clean exit, and unchanged
machine state before transfer into \`prime_streaming/\` and
\`prime_downloaded/\`.
EOF

cat >"${artifact_dir}/REMAINING_HUMAN_CHECKS_M8915.md" <<EOF
# Remaining human checks after M8.914

This is a short operator-facing checklist for this closure packet. It does not
replace the full field contract in \`FIELD_GUIDE.md\`, the queue in
\`HARDENING_QUEUE.md\`, or the final closure audit.

## Already machine-recorded

- Prime runtime preflight on slot A is expected to pass only on M9.010 for new
  closure evidence: adb shell UID 2000, \`sys.boot_completed=1\`, slot \`_a\`,
  source-GKI 6.1.112, PowerOn commit admission enabled, and max suppressed
  frames set to 18.
- Representative app package/version evidence can be machine-recorded for
  1Password, Prime Video, Firefox, AdGuard, and Kindle, but app workflows still
  need human/runtime observation.
- Power/thermal baseline snapshot can be machine-recorded, but long thermal
  watch, charging, suspend/resume, folio cycles, and no-regression observations
  still need reviewed evidence.
- Safe-path closure plan and field template can be generated offline, but the
  actual slot-B Recovery collection must run before safe-path pass.

## Highest-priority human checks

1. Prime Video M9.010 protected playback retest under non-root ADB:
   streaming video/audio, downloaded or new-download video/audio if available,
   then the same 3-button Back path. Preserve the runtime collector artifact
   with strict runtime_preflight_status=pass, exact PlayerActivity capture,
   exact former-reproducer operation logs, bounded PowerOn guard metrics,
   secure decoder/player-surface evidence, delivery telemetry, and machine
   continuity.
   Report static/noise, black screen, hang, reboot/restart, abnormal heat, or
   touch/display loss.
2. DRM Info visual check: confirm the UI opens and reported DRM/Widevine values
   are visible enough to close the app-level hardening gate.
3. GPS-less Google Maps location recheck on the current source-GKI baseline:
   confirm whether the current-location marker appears.
4. Google Play pending availability gate: wait for a real installed-app update,
   then record package name and before/after versions.
5. Representative practical-app workflows: 1Password, Firefox, AdGuard, Kindle,
   Prime non-protected UI, notification/background resume, network transition,
   USB accessory subflows, and Bluetooth HFP voice workflow.
6. Power hardening: long thermal watch, charging observation, suspend/resume,
   folio repeated close/open, and no-regression observation for heat, unexpected
   reboot, static/noise, or blackout.
7. Safe-path closure collection: only when operator timing is acceptable,
   execute the safe-path plan to prove slot-B Recovery bootability, Recovery
   ADB, Recovery battery visibility, and return to slot-A Android.

## Artifact transfer map

Use this map after each human/runtime check produces reviewed evidence. Keep a
field pending when the evidence is not from the current M9.010 runtime, does
not satisfy the strict M9.013 runtime contract, or does not cover the
listed workflow.

\`\`\`text
Prime streaming protected playback -> prime_streaming/human_playback_result.env
Prime downloaded/new-download protected playback -> prime_downloaded/human_playback_result.env
DRM Info visual report -> drminfo/human_visual_confirmation_template.env
GPS-less Maps current location -> location/human_location_closure_result.env
Google Play language/install/update -> google_play_language_install_update/human_play_result_template.env
Power/thermal/charging/suspend/folio -> power_thermal/human_closure_result.env
Representative practical apps and accessories -> practical_apps/practical_apps_closure_result.env
Slot-B Recovery safe-path evidence -> safe_path/human_safe_path_result.env
Strict final all-pass review -> gate7/final_gate7_result.env
\`\`\`

Current partial machine evidence can be transferred only as partial evidence:

\`\`\`text
practical_apps/practical_apps_closure_result.env: package/version field only
power_thermal/human_closure_result.env: baseline snapshot fields only
safe_path/human_safe_path_result.env: plan/template only, no pass fields
\`\`\`

Do not convert a partial machine field into \`closure_status=pass\` until every
required human/runtime field in that section is positive and reviewed.

## Prime retest transfer helper

After both Prime human result env files are filled and reviewed, dry-run the
transfer first:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh --packet-dir ${artifact_dir} \\
  --streaming /path/to/streaming/human_playback_result.env \\
  --downloaded /path/to/downloaded_or_new_download/human_playback_result.env
\`\`\`

If the dry-run passes and replacing the packet's Prime env files is intended:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh --packet-dir ${artifact_dir} \\
  --streaming /path/to/streaming/human_playback_result.env \\
  --downloaded /path/to/downloaded_or_new_download/human_playback_result.env \\
  --write --overwrite
\`\`\`

The wrapper delegates to \`tb321fu_closure_packet_transfer.sh\`, so the same
pass-ready field checks are applied before any write.

## Packet

\`\`\`text
${artifact_dir}
\`\`\`
EOF

cat >"${artifact_dir}/prime_post_reboot_collect_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/m8908_prime_static_reboot_post_reboot_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_prime_static_reboot_evidence_plan.sh \\
  --scenario post-reboot-collect \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}"

printf 'prime_post_reboot_artifact=%s\\n' "\${artifact_dir}"
printf 'next_triage_command=%s %s\\n' "${artifact_dir}/prime_post_reboot_triage_command.sh" "\${artifact_dir}"
EOF

cat >"${artifact_dir}/prime_post_reboot_collect_root_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/m8908_prime_static_reboot_post_reboot_root_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_prime_static_reboot_evidence_plan.sh \\
  --scenario post-reboot-collect \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}" \\
  --adb-root-for-pstore

printf 'prime_post_reboot_root_artifact=%s\\n' "\${artifact_dir}"
printf 'next_triage_command=%s %s\\n' "${artifact_dir}/prime_post_reboot_triage_command.sh" "\${artifact_dir}"
EOF

cat >"${artifact_dir}/prime_post_reboot_triage_command.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: $0 /path/to/prime_post_reboot_artifact" >&2
  exit 2
fi

device/lenovo/kirby/tools/tb321fu_prime_static_reboot_triage.sh \
  --artifact-dir "$1"
EOF

cat >"${artifact_dir}/drminfo_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd /mnt/ssd2/lineage-23-TB321FU
packet_dir="\${1:-${artifact_dir}}"
device/lenovo/kirby/tools/tb321fu_drminfo_evidence_check.sh \\
  --env "\${packet_dir}/drminfo/human_visual_confirmation_template.env"
EOF

cat >"${artifact_dir}/drminfo_visual_session_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/post_source_gki_drminfo_visual_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_drminfo_post_source_gki_visual_session.sh \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}"
EOF

cat >"${artifact_dir}/gpsless_location_closure_plan_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/post_source_gki_gpsless_location_closure_plan_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_gpsless_location_closure_plan.sh \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}"
EOF

cat >"${artifact_dir}/location_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}
packet_dir="\${1:-${artifact_dir}}"
device/lenovo/kirby/tools/tb321fu_location_evidence_check.sh \\
  --env "\${packet_dir}/location/human_location_closure_result.env"
EOF

cat >"${artifact_dir}/google_play_install_session_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/post_source_gki_google_play_install_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_google_play_post_source_gki_session.sh \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}"
EOF

cat >"${artifact_dir}/google_play_update_session_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/post_source_gki_google_play_real_update_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_google_play_post_source_gki_session.sh \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}"
EOF

cat >"${artifact_dir}/google_play_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}
packet_dir="\${1:-${artifact_dir}}"
device/lenovo/kirby/tools/tb321fu_google_play_evidence_check.sh \\
  --env "\${packet_dir}/google_play_language_install_update/human_play_result_template.env"
EOF

cat >"${artifact_dir}/power_thermal_session_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/post_source_gki_power_thermal_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_power_thermal_post_source_gki_session.sh \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}"
EOF

cat >"${artifact_dir}/power_thermal_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}
packet_dir="\${1:-${artifact_dir}}"
device/lenovo/kirby/tools/tb321fu_power_thermal_evidence_check.sh \\
  --env "\${packet_dir}/power_thermal/human_closure_result.env"
EOF

cat >"${artifact_dir}/practical_apps_session_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/post_source_gki_practical_apps_plan_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_practical_apps_post_source_gki_session.sh \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}"
EOF

cat >"${artifact_dir}/practical_apps_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}
packet_dir="\${1:-${artifact_dir}}"
device/lenovo/kirby/tools/tb321fu_practical_apps_evidence_check.sh \\
  --env "\${packet_dir}/practical_apps/practical_apps_closure_result.env"
EOF

cat >"${artifact_dir}/safe_path_closure_plan_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/post_source_gki_safe_path_closure_plan_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_safe_path_closure_evidence_plan.sh \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}"
EOF

cat >"${artifact_dir}/safe_path_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}
packet_dir="\${1:-${artifact_dir}}"
device/lenovo/kirby/tools/tb321fu_safe_path_evidence_check.sh \\
  --env "\${packet_dir}/safe_path/human_safe_path_result.env"
EOF

cat >"${artifact_dir}/gate7_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}
packet_dir="\${1:-${artifact_dir}}"
device/lenovo/kirby/tools/tb321fu_gate7_evidence_check.sh \
  --env "\${packet_dir}/gate7/final_gate7_result.env"
EOF

cat >"${artifact_dir}/gate7_from_packet_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}

if [[ "\${1:-}" == "-h" || "\${1:-}" == "--help" || "\${1:-}" == "help" ]]; then
  device/lenovo/kirby/tools/tb321fu_gate7_from_packet.sh --help
  exit 0
fi

packet_dir="\${1:-${artifact_dir}}"
output="\${2:-\${packet_dir}/gate7/final_gate7_result.env}"

if [[ -z "\${GATE7_CAMERA_DETAIL:-}" ||
      -z "\${GATE7_SPEAKER_DETAIL:-}" ||
      -z "\${GATE7_BLUETOOTH_DETAIL:-}" ||
      -z "\${GATE7_USB_DETAIL:-}" ||
      -z "\${GATE7_FOLIO_DETAIL:-}" ]]; then
  cat >&2 <<'NOTE'
Provide explicit observed detail tokens with environment variables:
  GATE7_CAMERA_DETAIL
  GATE7_SPEAKER_DETAIL
  GATE7_BLUETOOTH_DETAIL
  GATE7_USB_DETAIL
  GATE7_FOLIO_DETAIL

Example:
  GATE7_CAMERA_DETAIL=observed_camera_photo_video \\
  GATE7_SPEAKER_DETAIL=observed_speaker_audio \\
  GATE7_BLUETOOTH_DETAIL=observed_bluetooth_media_hfp \\
  GATE7_USB_DETAIL=observed_usb_port0_accessory_set \\
  GATE7_FOLIO_DETAIL=observed_folio_sleep_wake \\
  ./gate7_from_packet_command.sh /path/to/packet /path/to/final_gate7_result.env
NOTE
  exit 2
fi

device/lenovo/kirby/tools/tb321fu_gate7_from_packet.sh \\
  --packet-dir "\${packet_dir}" \\
  --output "\${output}" \\
  --camera-detail "\${GATE7_CAMERA_DETAIL}" \\
  --speaker-detail "\${GATE7_SPEAKER_DETAIL}" \\
  --bluetooth-detail "\${GATE7_BLUETOOTH_DETAIL}" \\
  --usb-detail "\${GATE7_USB_DETAIL}" \\
  --folio-detail "\${GATE7_FOLIO_DETAIL}" \\
  --overwrite
EOF


cat >"${artifact_dir}/closure_packet_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}
packet_dir="\${1:-${artifact_dir}}"
device/lenovo/kirby/tools/tb321fu_closure_packet_evidence_check.sh \
  --packet-dir "\${packet_dir}"
EOF

cat >"${artifact_dir}/prime_m8852_pretest_preflight_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/m8903_prime_pretest_preflight_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_prime_m8852_pretest_preflight.sh \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}"
EOF

cat >"${artifact_dir}/prime_m8903_pretest_preflight_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/m8903_prime_pretest_preflight_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_prime_m8903_pretest_preflight.sh \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}"
EOF

cat >"${artifact_dir}/prime_m8935_foreground_watch_collect_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/m8935_prime_foreground_watch_collect_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_prime_m8935_foreground_watch_collect.sh \\
  --serial "\${serial}" \\
  --artifact-dir "\${artifact_dir}" \\
  --timeout-seconds 900 \\
  --interval-seconds 2 \\
  --exit-grace-seconds 3 \\
  --recent-minutes 20
EOF

cat >"${artifact_dir}/prime_m8935_runtime_fields_from_summary_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}

if [[ "\$#" -lt 2 ]]; then
  cat >&2 <<'USAGE'
Usage:
  prime_m8935_runtime_fields_from_summary_command.sh --artifact PATH [helper options]
  prime_m8935_runtime_fields_from_summary_command.sh --summary FILE [helper options]
USAGE
  exit 2
fi

device/lenovo/kirby/tools/tb321fu_prime_m8935_runtime_fields_from_summary.sh "\$@"
EOF

cat >"${artifact_dir}/prime_m8952_crash_watch_collect_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

serial="\${TB321FU_SERIAL:-${serial}}"
artifact_dir="\${1:-/mnt/ssd2/tb321fu_image_backups/m9010_prime_exact_watch_\$(date +%Y%m%d_%H%M%S)}"

device/lenovo/kirby/tools/tb321fu_prime_m8952_crash_watch_collect.sh \
  --serial "\${serial}" \
  --artifact-dir "\${artifact_dir}" \
  --expected-runtime m9010 \
  --timeout-seconds 1800 \
  --interval-seconds 1 \
  --exit-grace-seconds 3 \
  --collect-on-timeout
EOF

cat >"${artifact_dir}/prime_m8952_runtime_fields_from_summary_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}

if [[ "\$#" -lt 2 ]]; then
  cat >&2 <<'USAGE'
Usage:
  prime_m8952_runtime_fields_from_summary_command.sh --artifact PATH [helper options]
  prime_m8952_runtime_fields_from_summary_command.sh --summary FILE [helper options]
USAGE
  exit 2
fi

device/lenovo/kirby/tools/tb321fu_prime_m8952_runtime_fields_from_summary.sh "\$@"
EOF

cat >"${artifact_dir}/prime_apply_runtime_fields_to_human_env_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}

if [[ "\$#" -lt 4 ]]; then
  cat >&2 <<'USAGE'
Usage:
  prime_apply_runtime_fields_to_human_env_command.sh --human-env FILE --runtime-artifact DIR [helper options]
  prime_apply_runtime_fields_to_human_env_command.sh --human-env FILE --runtime-summary FILE [helper options]
  prime_apply_runtime_fields_to_human_env_command.sh --human-env FILE --runtime-fields FILE [helper options]
USAGE
  exit 2
fi

device/lenovo/kirby/tools/tb321fu_prime_apply_runtime_fields_to_human_env.sh "\$@"
EOF

cat >"${artifact_dir}/prime_m9010_human_env_prepare_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}

case "\${1:-}" in
  -h|--help|help)
    device/lenovo/kirby/tools/tb321fu_prime_m9010_human_env_prepare.sh --help
    exit 0
    ;;
esac

if [[ "\$#" -lt 6 ]]; then
  cat >&2 <<'USAGE'
Usage:
  prime_m9010_human_env_prepare_command.sh --playback-mode streaming --runtime-artifact DIR --output FILE [human observation options]
  prime_m9010_human_env_prepare_command.sh --playback-mode downloaded --runtime-artifact DIR --output FILE [human observation options]
  prime_m9010_human_env_prepare_command.sh --playback-mode new-download --runtime-artifact DIR --output FILE [human observation options]

Runtime source may also be --runtime-summary FILE or --runtime-fields FILE.
This wrapper refuses root-enabled, unresolved, synthetic-by-default, and
delivery-mismatched values before writing a final Prime env.
USAGE
  exit 2
fi

device/lenovo/kirby/tools/tb321fu_prime_m9010_human_env_prepare.sh "\$@"
EOF

cat >"${artifact_dir}/prime_m9010_observation_import_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}

case "\${1:-}" in
  -h|--help|help)
    device/lenovo/kirby/tools/tb321fu_prime_m9010_observation_import.sh --help
    exit 0
    ;;
esac

if [[ "\$#" -lt 2 ]]; then
  cat >&2 <<'USAGE'
Usage:
  prime_m9010_observation_import_command.sh --write-templates DIR [--overwrite]
  prime_m9010_observation_import_command.sh --streaming-observation FILE --downloaded-observation FILE --output-dir DIR [helper options]

The import helper creates Prime streaming/downloaded human_playback_result.env
files from short reviewed observation envs, then runs the Prime checker. With
--packet-dir it also runs Prime transfer dry-run only.
USAGE
  exit 2
fi

device/lenovo/kirby/tools/tb321fu_prime_m9010_observation_import.sh "\$@"
EOF

chmod +x "${artifact_dir}/prime_post_reboot_collect_command.sh"
chmod +x "${artifact_dir}/prime_post_reboot_collect_root_command.sh"
chmod +x "${artifact_dir}/prime_post_reboot_triage_command.sh"
chmod +x "${artifact_dir}/drminfo_visual_session_command.sh"
chmod +x "${artifact_dir}/drminfo_evidence_check_command.sh"
chmod +x "${artifact_dir}/gpsless_location_closure_plan_command.sh"
chmod +x "${artifact_dir}/location_evidence_check_command.sh"
chmod +x "${artifact_dir}/google_play_install_session_command.sh"
chmod +x "${artifact_dir}/google_play_update_session_command.sh"
chmod +x "${artifact_dir}/google_play_evidence_check_command.sh"
chmod +x "${artifact_dir}/power_thermal_session_command.sh"
chmod +x "${artifact_dir}/power_thermal_evidence_check_command.sh"
chmod +x "${artifact_dir}/practical_apps_session_command.sh"
chmod +x "${artifact_dir}/practical_apps_evidence_check_command.sh"
chmod +x "${artifact_dir}/safe_path_closure_plan_command.sh"
chmod +x "${artifact_dir}/safe_path_evidence_check_command.sh"
chmod +x "${artifact_dir}/gate7_from_packet_command.sh"
chmod +x "${artifact_dir}/gate7_evidence_check_command.sh"
chmod +x "${artifact_dir}/closure_packet_evidence_check_command.sh"
cat >"${artifact_dir}/prime_m8903_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd /mnt/ssd2/lineage-23-TB321FU
packet_dir="\${1:-${artifact_dir}}"
device/lenovo/kirby/tools/tb321fu_prime_m8903_evidence_check.sh \\
  --streaming "\${packet_dir}/prime_streaming/human_playback_result.env" \\
  --downloaded "\${packet_dir}/prime_downloaded/human_playback_result.env"
EOF

cat >"${artifact_dir}/prime_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd ${repo_root}
packet_dir="\${1:-${artifact_dir}}"
device/lenovo/kirby/tools/tb321fu_prime_m8876_evidence_check.sh \
  --streaming "\${packet_dir}/prime_streaming/human_playback_result.env" \
  --downloaded "\${packet_dir}/prime_downloaded/human_playback_result.env"
EOF

chmod +x "${artifact_dir}/prime_m8852_pretest_preflight_command.sh"
chmod +x "${artifact_dir}/prime_m8903_pretest_preflight_command.sh"
chmod +x "${artifact_dir}/prime_m8935_foreground_watch_collect_command.sh"
chmod +x "${artifact_dir}/prime_m8935_runtime_fields_from_summary_command.sh"
chmod +x "${artifact_dir}/prime_m8952_crash_watch_collect_command.sh"
chmod +x "${artifact_dir}/prime_m8952_runtime_fields_from_summary_command.sh"
chmod +x "${artifact_dir}/prime_apply_runtime_fields_to_human_env_command.sh"
chmod +x "${artifact_dir}/prime_m9010_human_env_prepare_command.sh"
chmod +x "${artifact_dir}/prime_m9010_observation_import_command.sh"
chmod +x "${artifact_dir}/prime_m8903_evidence_check_command.sh"
chmod +x "${artifact_dir}/prime_evidence_check_command.sh"
chmod +x "${artifact_dir}/closure_audit_command.sh"

cat >"${artifact_dir}/summary.txt" <<EOF
timestamp=$(date -Is)
classification=post_source_gki_human_closure_packet_written
closure_schema=${closure_schema}
artifact_dir=${artifact_dir}
serial=${serial}
device_operation=none
schema_file=${artifact_dir}/SCHEMA.md
safe_path_template=${artifact_dir}/safe_path/human_safe_path_result.env
basic_smoke_template=${artifact_dir}/basic_smoke/human_basic_smoke_result.env
basic_smoke_latest_confirmed_record=device/lenovo/kirby/documents/20260713_m8.780_latest_basic_smoke_human_confirmation.env
prime_streaming_template=${artifact_dir}/prime_streaming/human_playback_result.env
prime_downloaded_template=${artifact_dir}/prime_downloaded/human_playback_result.env
prime_previous_playback_observation=M8.972_m8970_audio_only_no_video_no_hang_no_reboot
prime_latest_human_observation=M9.014_shared_exact_reproducer_still_no_longer_crashes
prime_latest_operator_status=M9.015_runtime_contract_and_human_env_prepare_helper_ready_real_human_prime_envs_pending
drminfo_template=${artifact_dir}/drminfo/human_visual_confirmation_template.env
location_template=${artifact_dir}/location/human_location_closure_result.env
google_play_template=${artifact_dir}/google_play_language_install_update/human_play_result_template.env
power_template=${artifact_dir}/power_thermal/human_closure_result.env
practical_apps_template=${artifact_dir}/practical_apps/practical_apps_closure_result.env
gate7_template=${artifact_dir}/gate7/final_gate7_result.env
closure_audit_command=${artifact_dir}/closure_audit_command.sh
field_guide=${artifact_dir}/FIELD_GUIDE.md
pass_ready_env_templates=${artifact_dir}/PASS_READY_ENV_TEMPLATES.md
post_audit_guide=${artifact_dir}/POST_AUDIT_GUIDE.md
evidence_check_guide=${artifact_dir}/EVIDENCE_CHECK_GUIDE.md
audit_summary_reader=device/lenovo/kirby/tools/tb321fu_closure_audit_summary_reader.sh
audit_summary_reader_require_complete=--require-complete
post_audit_summary=generated_by_closure_audit_command
post_audit_active_waitlist=blocking_next_actions.tsv
next_human_actions=${artifact_dir}/NEXT_HUMAN_ACTIONS.md
hardening_queue=${artifact_dir}/HARDENING_QUEUE.md
observation_import_review=${artifact_dir}/OBSERVATION_IMPORT_REVIEW.md
remaining_human_checks=${artifact_dir}/REMAINING_HUMAN_CHECKS_M8915.md
closure_packet_pending_fields_helper=device/lenovo/kirby/tools/tb321fu_closure_packet_pending_fields.sh
closure_packet_pending_fields_summary_command=device/lenovo/kirby/tools/tb321fu_closure_packet_pending_fields.sh --packet-dir ${artifact_dir}
closure_packet_pending_fields_pending_only_command=device/lenovo/kirby/tools/tb321fu_closure_packet_pending_fields.sh --packet-dir ${artifact_dir} --pending-only
closure_packet_pending_fields_fail_on_pending_command=device/lenovo/kirby/tools/tb321fu_closure_packet_pending_fields.sh --packet-dir ${artifact_dir} --fail-on-pending
prime_retest_transfer_helper=device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh
prime_retest_transfer_dry_run_command=device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh --packet-dir ${artifact_dir} --streaming /path/to/streaming/human_playback_result.env --downloaded /path/to/downloaded_or_new_download/human_playback_result.env
prime_retest_transfer_write_command=device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh --packet-dir ${artifact_dir} --streaming /path/to/streaming/human_playback_result.env --downloaded /path/to/downloaded_or_new_download/human_playback_result.env --write --overwrite
closure_dashboard_helper=device/lenovo/kirby/tools/tb321fu_closure_dashboard.sh
closure_dashboard_command=device/lenovo/kirby/tools/tb321fu_closure_dashboard.sh --packet-dir ${artifact_dir}
closure_dashboard_pending_only_command=device/lenovo/kirby/tools/tb321fu_closure_dashboard.sh --packet-dir ${artifact_dir} --pending-only
prime_m8935_foreground_watch_collect_command=${artifact_dir}/prime_m8935_foreground_watch_collect_command.sh
prime_m8935_runtime_fields_from_summary_command=${artifact_dir}/prime_m8935_runtime_fields_from_summary_command.sh
prime_m8952_crash_watch_collect_command=${artifact_dir}/prime_m8952_crash_watch_collect_command.sh
prime_m8952_runtime_fields_from_summary_command=${artifact_dir}/prime_m8952_runtime_fields_from_summary_command.sh
prime_apply_runtime_fields_to_human_env_command=${artifact_dir}/prime_apply_runtime_fields_to_human_env_command.sh
prime_m9010_human_env_prepare_command=${artifact_dir}/prime_m9010_human_env_prepare_command.sh
prime_m9010_observation_import_command=${artifact_dir}/prime_m9010_observation_import_command.sh
prime_m9010_human_env_prepare_status=M9.017_fail_closed_observation_import_and_m9010_env_helper_ready
prime_current_runtime_command=${artifact_dir}/prime_m8952_crash_watch_collect_command.sh
prime_pretest_preflight_command=${artifact_dir}/prime_m8952_crash_watch_collect_command.sh
prime_legacy_m8903_pretest_preflight_command=${artifact_dir}/prime_m8903_pretest_preflight_command.sh
prime_evidence_check_command=${artifact_dir}/prime_evidence_check_command.sh
prime_legacy_pretest_preflight_command=${artifact_dir}/prime_m8852_pretest_preflight_command.sh
prime_post_reboot_collect_command=${artifact_dir}/prime_post_reboot_collect_command.sh
prime_post_reboot_collect_root_command=${artifact_dir}/prime_post_reboot_collect_root_command.sh
prime_post_reboot_triage_command=${artifact_dir}/prime_post_reboot_triage_command.sh
drminfo_visual_session_command=${artifact_dir}/drminfo_visual_session_command.sh
drminfo_evidence_check_command=${artifact_dir}/drminfo_evidence_check_command.sh
gpsless_location_closure_plan_command=${artifact_dir}/gpsless_location_closure_plan_command.sh
location_evidence_check_command=${artifact_dir}/location_evidence_check_command.sh
google_play_install_session_command=${artifact_dir}/google_play_install_session_command.sh
google_play_update_session_command=${artifact_dir}/google_play_update_session_command.sh
google_play_evidence_check_command=${artifact_dir}/google_play_evidence_check_command.sh
power_thermal_session_command=${artifact_dir}/power_thermal_session_command.sh
power_thermal_evidence_check_command=${artifact_dir}/power_thermal_evidence_check_command.sh
practical_apps_session_command=${artifact_dir}/practical_apps_session_command.sh
practical_apps_evidence_check_command=${artifact_dir}/practical_apps_evidence_check_command.sh
safe_path_closure_plan_command=${artifact_dir}/safe_path_closure_plan_command.sh
safe_path_evidence_check_command=${artifact_dir}/safe_path_evidence_check_command.sh
gate7_from_packet_command=${artifact_dir}/gate7_from_packet_command.sh
gate7_evidence_check_command=${artifact_dir}/gate7_evidence_check_command.sh
closure_packet_evidence_check_command=${artifact_dir}/closure_packet_evidence_check_command.sh
final_closure_complete_required=final_closure_complete=yes
completion_condition=classification=post_source_gki_hardening_closure_pass,pending_count=0,fail_count=0
first_blocking_summary=first_blocking_item,first_blocking_status,first_blocking_section,first_blocking_preferred_transfer,first_blocking_next_action
summary_reader_next_step_fields=completion_required,open_next_file,next_step
EOF

cat "${artifact_dir}/summary.txt"
