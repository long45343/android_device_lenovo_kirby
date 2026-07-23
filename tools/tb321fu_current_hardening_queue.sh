#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_current_hardening_queue.sh [--summary|--queue|--commands|--paths]

Print the current TB321FU hardening queue after M9.470.
This helper is local/read-only. It does not use adb, fastboot, launch apps,
run audits, reboot, flash, sideload, or mutate device state.
USAGE
}

mode="summary"
if [[ $# -gt 1 ]]; then
  usage >&2
  exit 2
fi

if [[ $# -eq 1 ]]; then
  case "$1" in
    --summary) mode="summary" ;;
    --queue) mode="queue" ;;
    --commands) mode="commands" ;;
    --paths) mode="paths" ;;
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
fi

packet="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8978_20260714_062800"
active_progress="device/lenovo/kirby/documents/tb321fu_active_progress.md"

m9416_doc="device/lenovo/kirby/documents/20260722_m9.416_identity_build_runtime_closure.md"
m9421_doc="device/lenovo/kirby/documents/20260723_m9.421_power_stock_firmware_boundary_closure.md"
m9422_doc="device/lenovo/kirby/documents/20260723_m9.422_ui_perf_dmesg_source_progress.md"
m9423_doc="device/lenovo/kirby/documents/20260723_m9.423_port1_usb_static_policy_review.md"
m9424_doc="device/lenovo/kirby/documents/20260723_m9.424_dmesg005_camera_sensor_static_review.md"
m9425_doc="device/lenovo/kirby/documents/20260723_m9.425_runtime_gate_runbook_and_port1_trace.md"
m9435_doc="device/lenovo/kirby/documents/20260723_m9.435_deferred_late_mount_rollback_dmesg_runtime.md"
m9436_doc="device/lenovo/kirby/documents/20260723_m9.436_deferred_late_mount_action_guard_runtime.md"
m9437_doc="device/lenovo/kirby/documents/20260723_m9.437_adb_runtime_pregate.md"
m9438_doc="device/lenovo/kirby/documents/20260723_m9.438_camera_gate_checker_and_physical_package.md"
m9439_doc="device/lenovo/kirby/documents/20260723_m9.439_physical_gate_package_hardening.md"
m9440_doc="device/lenovo/kirby/documents/20260723_m9.440_physical_gate_checker_content_hardening.md"
m9441_doc="device/lenovo/kirby/documents/20260723_m9.441_human_gate_machine_evidence_hardening.md"
m9442_doc="device/lenovo/kirby/documents/20260723_m9.442_human_gate_focus_evidence_hardening.md"
m9443_doc="device/lenovo/kirby/documents/20260723_m9.443_visual_timestamp_order_hardening.md"
m9444_doc="device/lenovo/kirby/documents/20260723_m9.444_perf_summary_content_hardening.md"
m9445_doc="device/lenovo/kirby/documents/20260723_m9.445_port1_unroot_hardening.md"
m9446_doc="device/lenovo/kirby/documents/20260723_m9.446_component_gatecheck_review_hardening.md"
m9447_doc="device/lenovo/kirby/documents/20260723_m9.447_final_human_gate_snapshot_hardening.md"
m9448_doc="device/lenovo/kirby/documents/20260723_m9.448_physical_gate_timestamp_order_hardening.md"
m9449_doc="device/lenovo/kirby/documents/20260723_m9.449_physical_lane_timestamp_chain_hardening.md"
m9450_doc="device/lenovo/kirby/documents/20260723_m9.450_component_gatecheck_generated_at_hardening.md"
m9451_doc="device/lenovo/kirby/documents/20260723_m9.451_logo_visual_discrepancy_adb_booted_snapshot.md"
m9452_doc="device/lenovo/kirby/documents/20260723_m9.452_logo_visual_discrepancy_package_hardening.md"
m9453_doc="device/lenovo/kirby/documents/20260723_m9.453_logo_after_wake_snapshot_hardening.md"
m9454_doc="device/lenovo/kirby/documents/20260723_m9.454_registered_todo_status_alignment.md"
m9455_doc="device/lenovo/kirby/documents/20260723_m9.455_logo_after_wake_timestamp_hardening.md"
m9456_doc="device/lenovo/kirby/documents/20260723_m9.456_logo_prewake_snapshot_hardening.md"
m9457_doc="device/lenovo/kirby/documents/20260723_m9.457_physical_package_readme_concrete_path.md"
m9458_doc="device/lenovo/kirby/documents/20260723_m9.458_logo_discrepancy_human_observation.md"
m9459_doc="device/lenovo/kirby/documents/20260723_m9.459_logo_after_wake_machine_pass.md"
m9460_doc="device/lenovo/kirby/documents/20260723_m9.460_physical_gate_before_snapshot_and_remaining_todos.md"
m9461_doc="device/lenovo/kirby/documents/20260723_m9.461_official_mindthegapps_install.md"
m9462_doc="device/lenovo/kirby/documents/20260723_m9.462_google_play_login_failure_gms_bluetooth_permission.md"
m9463_doc="device/lenovo/kirby/documents/20260723_m9.463_gms_bluetooth_permission_fix.md"
m9464_doc="device/lenovo/kirby/documents/20260723_m9.464_google_play_login_success_gapps_auth_closed.md"
m9467_doc="device/lenovo/kirby/documents/20260723_m9.467_media_c2audio_recurrence_gate_closure.md"
m9468_doc="device/lenovo/kirby/documents/20260723_m9.468_physical_gate_camera_glimpse_port1_progress.md"
m9469_doc="device/lenovo/kirby/documents/20260723_m9.469_folio_close_open_trace_helper.md"
m9470_doc="device/lenovo/kirby/documents/20260723_m9.470_physical_gate_final_closure.md"
dmesg_todo_doc="device/lenovo/kirby/documents/20260722_m9.418_dmesg_error_classification_todos.md"

m9422_artifact="/mnt/ssd2/tb321fu_image_backups/m9422_ui_perf_dmesg_source_flash_ready_20260723_020453"
m9423_artifact="/mnt/ssd2/tb321fu_image_backups/m9423_port1_usb_static_policy_review_20260723_020804"
m9424_artifact="/mnt/ssd2/tb321fu_image_backups/m9424_dmesg005_camera_sensor_static_review_20260723_032521"
m9425_artifact="/mnt/ssd2/tb321fu_image_backups/m9425_runtime_gate_runbook_and_port1_trace_20260723_032521"
m9433_artifact="/mnt/ssd2/tb321fu_image_backups/m9433_deferred_late_mount_single_queue_20260723_042714"
m9434_artifact="/mnt/ssd2/tb321fu_image_backups/m9434_deferred_late_mount_rc_trigger_retire_20260723_044407"
m9435_artifact="/mnt/ssd2/tb321fu_image_backups/m9435_m9432_deferred_late_mount_rollback_20260723_050211"
m9436_artifact="/mnt/ssd2/tb321fu_image_backups/m9436_deferred_late_mount_action_guard_20260723_051935"
m9437_artifact="/mnt/ssd2/tb321fu_image_backups/m9437_adb_runtime_pregate_20260723_053827"
m9438_camera_artifact="/mnt/ssd2/tb321fu_image_backups/m9438_camera_identity_checker_20260723_054750"
m9438_physical_package="/mnt/ssd2/tb321fu_image_backups/m9438_physical_runtime_gate_package_20260723_055008"
m9439_physical_package="/mnt/ssd2/tb321fu_image_backups/m9439_physical_runtime_gate_package_20260723_055752"
m9440_physical_package="/mnt/ssd2/tb321fu_image_backups/m9440_physical_runtime_gate_package_20260723_063039"
m9441_physical_package="/mnt/ssd2/tb321fu_image_backups/m9441_physical_runtime_gate_package_20260723_064635"
m9442_physical_package="/mnt/ssd2/tb321fu_image_backups/m9442_physical_runtime_gate_package_20260723_065840"
m9443_physical_package="/mnt/ssd2/tb321fu_image_backups/m9443_physical_runtime_gate_package_20260723_071250"
m9444_physical_package="/mnt/ssd2/tb321fu_image_backups/m9444_physical_runtime_gate_package_20260723_073024"
m9445_physical_package="/mnt/ssd2/tb321fu_image_backups/m9445_physical_runtime_gate_package_20260723_075244"
m9446_physical_package="/mnt/ssd2/tb321fu_image_backups/m9446_physical_runtime_gate_package_20260723_062956"
m9447_physical_package="/mnt/ssd2/tb321fu_image_backups/m9447_physical_runtime_gate_package_20260723_063936"
m9448_physical_package="/mnt/ssd2/tb321fu_image_backups/m9448_physical_runtime_gate_package_20260723_064345"
m9449_physical_package="/mnt/ssd2/tb321fu_image_backups/m9449_physical_runtime_gate_package_20260723_064834"
m9450_physical_package="/mnt/ssd2/tb321fu_image_backups/m9450_physical_runtime_gate_package_20260723_065600"
m9451_logo_snapshot="/mnt/ssd2/tb321fu_image_backups/m9450_logo_visible_but_adb_booted_snapshot_20260723_070448"
m9452_physical_package="/mnt/ssd2/tb321fu_image_backups/m9452_physical_runtime_gate_package_20260723_071058"
m9452_logo_validation="/mnt/ssd2/tb321fu_image_backups/m9452_logo_visual_discrepancy_checker_validation_20260723_071121"
m9453_physical_package="/mnt/ssd2/tb321fu_image_backups/m9453_physical_runtime_gate_package_20260723_071733"
m9453_logo_validation="/mnt/ssd2/tb321fu_image_backups/m9453_logo_after_wake_checker_validation_20260723_071934"
m9454_todo_alignment="/mnt/ssd2/tb321fu_image_backups/m9454_todo_status_alignment_20260723_072442"
m9455_physical_package="/mnt/ssd2/tb321fu_image_backups/m9455_physical_runtime_gate_package_20260723_072913"
m9455_logo_timestamp_validation="/mnt/ssd2/tb321fu_image_backups/m9455_logo_after_wake_timestamp_validation_20260723_072948"
m9456_physical_package="/mnt/ssd2/tb321fu_image_backups/m9456_physical_runtime_gate_package_20260723_074247"
m9456_logo_prewake_validation="/mnt/ssd2/tb321fu_image_backups/m9456_logo_prewake_validation_20260723_074316"
m9457_physical_package="/mnt/ssd2/tb321fu_image_backups/m9457_physical_runtime_gate_package_20260723_075225"
m9458_logo_discrepancy_package="${m9457_physical_package}"
m9459_logo_after_wake_artifact="${m9457_physical_package}/logo_visual_discrepancy_after_wake"
m9460_human_gate_before_artifact="${m9457_physical_package}/human_gate_before_camera_port1"
m9461_gapps_artifact="/mnt/ssd2/tb321fu_image_backups/m9461_gapps_official_sideload_20260723_103349"
m9462_gapps_auth_artifact="/mnt/ssd2/tb321fu_image_backups/m9462_google_play_login_failure_20260723_104410"
m9463_gms_permission_artifact="/mnt/ssd2/tb321fu_image_backups/m9463_gms_bluetooth_permission_fix_20260723_105659"
m9464_gapps_login_success_artifact="/mnt/ssd2/tb321fu_image_backups/m9464_google_play_login_retest_success_20260723_110132"
m9465_media_c2audio_current_artifact="/mnt/ssd2/tb321fu_image_backups/m9465_media_c2audio_current_state_20260723_110809"
m9466_media_c2audio_reboot_artifact="/mnt/ssd2/tb321fu_image_backups/m9466_media_c2audio_reboot_recurrence_20260723_110906"
m9467_media_c2audio_gate_artifact="/mnt/ssd2/tb321fu_image_backups/m9467_media_c2audio_recurrence_gate_20260723_111427"
m9468_physical_progress_artifact="${m9457_physical_package}"
m9469_folio_helper_smoke_artifact="/mnt/ssd2/tb321fu_image_backups/m9469_folio_helper_smoke_20260723_115600"
m9469_folio_trace_attempt_artifact="${m9457_physical_package}/folio_close_open_trace_m9469_20260723_115614"
m9470_folio_trace_retry_artifact="${m9457_physical_package}/folio_close_open_trace_m9469_retry_20260723_120116"
m9470_physical_gate_check_summary="${m9457_physical_package}/m9457_physical_gate_check_summary.env"

boot_latency_helper="device/lenovo/kirby/tools/tb321fu_boot_latency_audit.sh"
port1_trace_helper="device/lenovo/kirby/tools/tb321fu_usb_port1_runtime_trace.sh"
wifi_ipv6_helper="device/lenovo/kirby/tools/tb321fu_wifi_ipv6_ndp_recurrence_collect.sh"
media_c2audio_gate_helper="device/lenovo/kirby/tools/tb321fu_media_c2audio_recurrence_gate.sh"
folio_close_open_trace_helper="device/lenovo/kirby/tools/tb321fu_folio_close_open_trace.sh"
physical_gate_package_helper="device/lenovo/kirby/tools/tb321fu_m9438_physical_runtime_gate_package.sh"
source_patch_stack_helper="device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh"
slot_a_flash_helper="device/lenovo/kirby/tools/flash_tb321fu_slot_a_development.sh"

print_paths() {
  cat <<EOF
active_progress=${active_progress}
closure_packet=${packet}
m9416_identity_build_runtime_closure_doc=${m9416_doc}
m9421_power_stock_firmware_boundary_doc=${m9421_doc}
m9422_ui_perf_dmesg_source_doc=${m9422_doc}
m9423_port1_static_policy_doc=${m9423_doc}
m9424_dmesg005_camera_static_doc=${m9424_doc}
m9425_runtime_gate_runbook_doc=${m9425_doc}
m9435_deferred_late_mount_rollback_doc=${m9435_doc}
m9436_deferred_late_mount_action_guard_doc=${m9436_doc}
m9437_adb_runtime_pregate_doc=${m9437_doc}
m9438_camera_gate_checker_and_physical_package_doc=${m9438_doc}
m9439_physical_gate_package_hardening_doc=${m9439_doc}
m9440_physical_gate_checker_content_hardening_doc=${m9440_doc}
m9441_human_gate_machine_evidence_hardening_doc=${m9441_doc}
m9442_human_gate_focus_evidence_hardening_doc=${m9442_doc}
m9443_visual_timestamp_order_hardening_doc=${m9443_doc}
m9444_perf_summary_content_hardening_doc=${m9444_doc}
m9445_port1_unroot_hardening_doc=${m9445_doc}
m9446_component_gatecheck_review_hardening_doc=${m9446_doc}
m9447_final_human_gate_snapshot_hardening_doc=${m9447_doc}
m9448_physical_gate_timestamp_order_hardening_doc=${m9448_doc}
m9449_physical_lane_timestamp_chain_hardening_doc=${m9449_doc}
m9450_component_gatecheck_generated_at_hardening_doc=${m9450_doc}
m9451_logo_visual_discrepancy_snapshot_doc=${m9451_doc}
m9452_logo_visual_discrepancy_package_hardening_doc=${m9452_doc}
m9453_logo_after_wake_snapshot_hardening_doc=${m9453_doc}
m9454_registered_todo_status_alignment_doc=${m9454_doc}
m9455_logo_after_wake_timestamp_hardening_doc=${m9455_doc}
m9456_logo_prewake_snapshot_hardening_doc=${m9456_doc}
m9457_physical_package_readme_concrete_path_doc=${m9457_doc}
m9458_logo_discrepancy_human_observation_doc=${m9458_doc}
m9459_logo_after_wake_machine_pass_doc=${m9459_doc}
m9460_physical_gate_before_snapshot_remaining_todos_doc=${m9460_doc}
m9461_official_mindthegapps_install_doc=${m9461_doc}
m9462_google_play_login_failure_doc=${m9462_doc}
m9463_gms_bluetooth_permission_fix_doc=${m9463_doc}
m9464_google_play_login_success_doc=${m9464_doc}
m9467_media_c2audio_recurrence_gate_doc=${m9467_doc}
m9468_physical_gate_camera_glimpse_port1_progress_doc=${m9468_doc}
m9469_folio_close_open_trace_helper_doc=${m9469_doc}
m9470_physical_gate_final_closure_doc=${m9470_doc}
dmesg_todo_doc=${dmesg_todo_doc}
m9422_flash_ready_artifact=${m9422_artifact}
m9423_port1_static_artifact=${m9423_artifact}
m9424_camera_static_artifact=${m9424_artifact}
m9425_runtime_gate_artifact=${m9425_artifact}
m9433_rejected_single_queue_artifact=${m9433_artifact}
m9434_rejected_rc_trigger_retire_artifact=${m9434_artifact}
m9435_live_bootable_rollback_artifact=${m9435_artifact}
m9436_live_bootable_action_guard_artifact=${m9436_artifact}
m9437_adb_runtime_pregate_artifact=${m9437_artifact}
m9438_camera_identity_checker_artifact=${m9438_camera_artifact}
m9438_physical_runtime_gate_package=${m9438_physical_package}
m9439_physical_runtime_gate_package=${m9439_physical_package}
m9440_physical_runtime_gate_package=${m9440_physical_package}
m9441_physical_runtime_gate_package=${m9441_physical_package}
m9442_physical_runtime_gate_package=${m9442_physical_package}
m9443_physical_runtime_gate_package=${m9443_physical_package}
m9444_physical_runtime_gate_package=${m9444_physical_package}
m9445_physical_runtime_gate_package=${m9445_physical_package}
m9446_physical_runtime_gate_package=${m9446_physical_package}
m9447_physical_runtime_gate_package=${m9447_physical_package}
m9448_physical_runtime_gate_package=${m9448_physical_package}
m9449_physical_runtime_gate_package=${m9449_physical_package}
m9450_physical_runtime_gate_package=${m9450_physical_package}
m9451_logo_visual_discrepancy_snapshot=${m9451_logo_snapshot}
m9452_physical_runtime_gate_package=${m9452_physical_package}
m9452_logo_visual_discrepancy_checker_validation=${m9452_logo_validation}
m9453_physical_runtime_gate_package=${m9453_physical_package}
m9453_logo_after_wake_checker_validation=${m9453_logo_validation}
m9454_todo_status_alignment=${m9454_todo_alignment}
m9455_physical_runtime_gate_package=${m9455_physical_package}
m9455_logo_after_wake_timestamp_validation=${m9455_logo_timestamp_validation}
m9456_physical_runtime_gate_package=${m9456_physical_package}
m9456_logo_prewake_validation=${m9456_logo_prewake_validation}
m9457_physical_runtime_gate_package=${m9457_physical_package}
m9458_logo_discrepancy_package=${m9458_logo_discrepancy_package}
m9459_logo_after_wake_artifact=${m9459_logo_after_wake_artifact}
m9460_human_gate_before_artifact=${m9460_human_gate_before_artifact}
m9461_gapps_official_sideload_artifact=${m9461_gapps_artifact}
m9462_gapps_auth_artifact=${m9462_gapps_auth_artifact}
m9463_gms_permission_artifact=${m9463_gms_permission_artifact}
m9464_gapps_login_success_artifact=${m9464_gapps_login_success_artifact}
m9465_media_c2audio_current_artifact=${m9465_media_c2audio_current_artifact}
m9466_media_c2audio_reboot_artifact=${m9466_media_c2audio_reboot_artifact}
m9467_media_c2audio_gate_artifact=${m9467_media_c2audio_gate_artifact}
m9468_physical_progress_artifact=${m9468_physical_progress_artifact}
m9469_folio_helper_smoke_artifact=${m9469_folio_helper_smoke_artifact}
m9469_folio_trace_attempt_artifact=${m9469_folio_trace_attempt_artifact}
m9470_folio_trace_retry_artifact=${m9470_folio_trace_retry_artifact}
m9470_physical_gate_check_summary=${m9470_physical_gate_check_summary}
boot_latency_helper=${boot_latency_helper}
port1_trace_helper=${port1_trace_helper}
wifi_ipv6_ndp_recurrence_helper=${wifi_ipv6_helper}
media_c2audio_recurrence_gate_helper=${media_c2audio_gate_helper}
folio_close_open_trace_helper=${folio_close_open_trace_helper}
physical_gate_package_helper=${physical_gate_package_helper}
source_patch_stack_helper=${source_patch_stack_helper}
slot_a_flash_helper=${slot_a_flash_helper}
EOF
}

print_summary() {
  cat <<EOF
current_queue_version=M9.470
current_queue_classification=m9470_physical_package_pass_no_active_todos
closure_packet_classification=post_source_gki_hardening_closure_pass
closure_packet_pending_count=0
closure_packet_fail_count=0
live_slot_a_status=M9.436_boot_completed_deferred_late_mount_action_guard
identity_001_status=M9.416_closed_runtime_pass
build_001_status=M9.416_closed_runtime_pass
power_001_status=M9.421_closed_stock_firmware_boundary
power_002_status=M9.421_closed_stock_firmware_boundary
prime_gate7_status=M9.255_closed_packet_gate7_final_closure_pass
ui_001_status=M9.468_closed_glimpse_portrait_landscape_nav_exit_pass
perf_001_status=M9.470_closed_visual_timestamps_and_boot_latency_snapshot_collected
dmesg_001_status=M9.435_runtime_zero_health_ucsi_avc
dmesg_002_status=M9.435_runtime_zero_init_functionfs_and_ffs_file_exists
dmesg_003_status=M9.470_closed_physical_unlock_user0_return_recorded
dmesg_004_status=M9.470_closed_touch_wifi_component_and_folio_lid_switch_sleep_wake_pass
dmesg_005_status=M9.468_camera_still_video_pass_m9424_monitor_no_prune
dmesg_006_status=monitor_until_repeated_service_pair_or_user_symptom
dmesg_007_status=monitor_until_wifi_symptom_recurrence
dmesg_008_status=M9.422_debug_helper_hygiene_done_no_production_shell_sysfs_access
dmesg_late_mount_001_status=M9.436_closed_begin_count_1
dmesg_e2fsck_001_status=M9.436_closed_e2fsck_avc_zero
dmesg_backup_drmserver_status=monitor_only_until_repeated_symptom_or_stock_policy_proof
dmesg_adbd_fifo_status=monitor_only
dmesg_mediacodec_prop_logdr_status=monitor_only
usb_port1_status=M9.470_closed_runtime_physical_event_mapped_connector2_no_final_partner
usb_port1_trace_helper_status=M9.425_ready_readonly_before_final_collector
wifi_ipv6_ndp_status=M9.422_recurrence_collector_ready_monitor_only_capture_before_reconnect_if_symptom_returns
logo_visual_discrepancy_status=M9.459_closed_for_current_m9457_package
physical_gate_before_snapshot_status=M9.460_closed_readonly_human_gate_before_camera_port1
gapps_official_install_status=M9.461_installed_official_zip_package_present_setup_1_1
post_gapps_runtime_gate_status=M9.467_reviewed_current_boot_c2audio_recurrence_gate_pass
media_c2audio_001_status=closed_m9467_current_boot_clean_default2_stable
gapps_auth_001_status=closed_m9464_google_play_login_success
m9436_artifact=${m9436_artifact}
m9437_artifact=${m9437_artifact}
m9438_camera_artifact=${m9438_camera_artifact}
m9438_physical_package=${m9438_physical_package}
m9439_physical_package=${m9439_physical_package}
m9440_physical_package=${m9440_physical_package}
m9441_physical_package=${m9441_physical_package}
m9442_physical_package=${m9442_physical_package}
m9443_physical_package=${m9443_physical_package}
m9444_physical_package=${m9444_physical_package}
m9445_physical_package=${m9445_physical_package}
m9446_physical_package=${m9446_physical_package}
m9447_physical_package=${m9447_physical_package}
m9448_physical_package=${m9448_physical_package}
m9449_physical_package=${m9449_physical_package}
m9450_physical_package=${m9450_physical_package}
m9451_logo_snapshot=${m9451_logo_snapshot}
m9452_physical_package=${m9452_physical_package}
m9452_logo_validation=${m9452_logo_validation}
m9453_physical_package=${m9453_physical_package}
m9453_logo_validation=${m9453_logo_validation}
m9454_todo_alignment=${m9454_todo_alignment}
m9455_physical_package=${m9455_physical_package}
m9455_logo_timestamp_validation=${m9455_logo_timestamp_validation}
m9456_physical_package=${m9456_physical_package}
m9456_logo_prewake_validation=${m9456_logo_prewake_validation}
m9457_physical_package=${m9457_physical_package}
m9458_logo_discrepancy_package=${m9458_logo_discrepancy_package}
m9459_logo_after_wake_artifact=${m9459_logo_after_wake_artifact}
m9460_human_gate_before_artifact=${m9460_human_gate_before_artifact}
m9461_gapps_artifact=${m9461_gapps_artifact}
m9462_gapps_auth_artifact=${m9462_gapps_auth_artifact}
m9463_gms_permission_artifact=${m9463_gms_permission_artifact}
m9464_gapps_login_success_artifact=${m9464_gapps_login_success_artifact}
m9465_media_c2audio_current_artifact=${m9465_media_c2audio_current_artifact}
m9466_media_c2audio_reboot_artifact=${m9466_media_c2audio_reboot_artifact}
m9467_media_c2audio_gate_artifact=${m9467_media_c2audio_gate_artifact}
m9468_physical_progress_artifact=${m9468_physical_progress_artifact}
m9469_folio_helper_smoke_artifact=${m9469_folio_helper_smoke_artifact}
m9469_folio_trace_attempt_artifact=${m9469_folio_trace_attempt_artifact}
m9470_folio_trace_retry_artifact=${m9470_folio_trace_retry_artifact}
m9470_physical_gate_check_summary=${m9470_physical_gate_check_summary}
m9436_host_classification=build_pass_phase3_bootchain_pass_patch_stack_pass
m9436_runtime_classification=boot_completed_root_dmesg_begin_1_e2fsck_avc_0
m9437_runtime_pregate_classification=adb_runtime_pregate_pass_physical_observation_pending
m9438_camera_log_mask_check=pass_failure_count_0
m9438_physical_package_check=superseded_by_m9439_stricter_package_check
m9439_physical_package_check=superseded_by_m9440_content_checker
m9440_physical_package_check=superseded_by_m9441_human_gate_machine_evidence_checker
m9441_physical_package_check=superseded_by_m9442_human_gate_focus_evidence_checker
m9442_physical_package_check=superseded_by_m9443_visual_timestamp_order_checker
m9443_physical_package_check=superseded_by_m9444_perf_summary_content_checker
m9444_physical_package_check=superseded_by_m9445_port1_unroot_checker
m9445_physical_package_check=superseded_by_m9446_component_gatecheck_review_checker
m9446_physical_package_check=superseded_by_m9447_final_machine_snapshot_checker
m9447_physical_package_check=superseded_by_m9448_timestamp_order_checker
m9448_physical_package_check=superseded_by_m9449_lane_timestamp_chain_checker
m9449_physical_package_check=superseded_by_m9450_component_gatecheck_generated_at_checker
m9450_physical_package_check=superseded_by_m9452_logo_visual_discrepancy_checker
m9452_physical_package_check=superseded_by_m9453_logo_after_wake_snapshot_checker
m9453_physical_package_check=superseded_by_m9455_logo_after_wake_timestamp_checker
m9455_physical_package_check=superseded_by_m9456_logo_prewake_snapshot_checker
m9456_physical_package_check=superseded_by_m9457_readme_concrete_path_package
m9457_physical_package_check=pass_failure_count_0_all_remaining_physical_gates_pass_ready
failure_count_44_status=superseded_by_m9470_failure_count_0_final_package_pass
next_required_gate=none
nonphysical_implementation_remaining=none
active_implementation_remaining=none
EOF
}

print_queue() {
  cat <<EOF
# TB321FU current hardening queue after M9.470

## 1. Current live baseline

M9.436 is live on slot A and boot completed. It supersedes M9.435 by adding a
property guard to the \`tb321fu-deferred-late-mount\` rc action. The rejected
M9.433/M9.434 C++ timeout fallback / early latch design remains do-not-reapply.
M9.436 root dmesg has \`TB321FU_DEFERRED_LATE_MOUNT_BEGIN=1\` and zero e2fsck
AVCs.

Artifact:
${m9436_artifact}

Detailed record:
${m9436_doc}

## 2. ADB-only pre-gate status

M9.437 collected all currently useful non-physical runtime evidence without
reboot, flash, sideload, dmesg clear, role writes, camera capture, or human
operation.

- PERF-001: boot-marker snapshot collected; visual timestamps still pending.
- DMESG-003: FBE/unlocked-user ADB snapshot passed; physical credential
  lock/unlock cycle still pending.
- DMESG-004: source-GKI component sanity is \`source_gki_component_core_pass\`
  with failures 0; physical component behavior still pending.
- DMESG-005: camera framework observed; still/video smoke still pending and
  M9.424 monitor/no-prune remains in effect.

Artifact:
${m9437_artifact}

Detailed record:
${m9437_doc}

M9.451 records the immediate Lenovo-logo visual discrepancy check. The user
reported that the device appeared stuck at the Lenovo logo, but ADB remained
online with \`sys.boot_completed=1\`, bootanimation stopped, WindowManager focus
on NotificationShade/Settings, no BootAnimation SurfaceFlinger layer, and root
dmesg had no targeted display/GPU/panel fatal rows. dumpsys display/power showed
the internal display OFF/asleep. Root ADB was used only for dmesg and restored
to non-root. Do not return to fastboot solely for this state; wake the screen
with a short power-button press first.

M9.452 moves that decision into the physical package. The operator must record
\`logo_visual_discrepancy_seen=yes|no\`. If yes, the checker requires ADB
boot-complete confirmation, power-button wake success, no Lenovo-logo visual
state after wake, and no user-visible error.

M9.453 adds the required post-wake machine snapshot for that yes branch. When
\`logo_visual_discrepancy_seen=yes\`, the package checker now requires
\`logo_visual_discrepancy_after_wake\` to prove ADB online, slot A, boot
complete, bootanimation stopped, non-root shell, awake/interactive display,
display ON, no BootAnimation SurfaceFlinger layer, a SystemUI/launcher/keyguard
layer, and focused/resumed window evidence.

M9.455 adds timestamp freshness to that branch. The package summary now carries
\`host_start_iso\`, and when \`logo_visual_discrepancy_seen=yes\` the checker
requires package host start <= after-wake snapshot host date <= final
human-gate host date. The after-wake snapshot may predate the formal pre-lane
human gate because this visual discrepancy can be observed at the beginning of
the physical window before the runbook gate starts.

M9.456 adds the matching pre-wake machine snapshot. When
\`logo_visual_discrepancy_seen=yes\`, the checker now requires
\`logo_visual_discrepancy_prewake\` to prove ADB online, slot A, boot complete,
bootanimation stopped, non-root shell, Android asleep/dozing or display-off,
no BootAnimation layer, and SystemUI/launcher/keyguard/focus evidence before
the power-button wake. The timestamp chain is package host start <= pre-wake
snapshot <= after-wake snapshot <= final human-gate snapshot. The generated
logo collectors also record full \`id\` output as \`shell_id=...\` so
\`uid=<numeric>\` remains the only parsed uid key.

M9.457 fixes the generated package README so the \`Run:\` command uses the
concrete package path instead of the literal \`\${artifact_dir}\` placeholder.

M9.458 imports the user's observation for that branch: the normal lock screen
was visible, and after unlock the home screen was visible. This proves the
state is not a boot-chain hang and should not be handled by fastboot by itself.
The after-wake collector was run, but it captured after the display had already
slept again, so the human yes/no fields are filled and the remaining
Lenovo-logo-specific package failures are only display-awake/display-ON machine
evidence. Wake/unlock the screen and keep it ON, then immediately rerun the
M9.457 package's \`collect_logo_visual_discrepancy_after_wake.sh\`.

M9.459 reruns that after-wake collector while the screen is unlocked and ON.
It records ADB online, shell uid 2000, slot A, boot complete, bootanimation
stopped, awake/interactive evidence, display ON evidence, and no BootAnimation
layer. The package checker now has no Lenovo-logo-specific fail rows; the
remaining failures are the ordinary physical gates.

M9.460 captures the read-only \`human_gate_before_camera_port1\` snapshot. This
supersedes the previous \`failure_count=44\` package-check state; current
\`failure_count=36\` is now registered as explicit remaining physical/final
gate ToDos.

M9.461 installs GApps from the official upstream MindTheGapps zip, not a
wrapper. The install completed with host rc 0, Recovery status 0, and Android
boot complete on slot A. GmsCore, Play Store, GSF, SetupWizard, PartnerSetup,
and Velvet are present and setup remains 1/1. The post-GApps read-only gate
fails only because the crash buffer contains a QTI audio Codec2 \`default2\`
startup crash: \`media.audio.qc.codec\` SIGSEGV followed by \`mediaserver\`
SIGABRT. Current \`default2\` is re-published and the media processes are
stable, so this is an open crash-buffer hardening ToDo, not a failed GApps
install.

M9.462 records a Google Play login failure after password plus other-device
approval. Redacted logs show the flow reached GMS FIDO hybrid authentication,
then \`com.google.android.gms.ui\` crashed in
\`HybridAuthenticateActivity\` with \`Need android.permission.BLUETOOTH_SCAN
permission\`. GMS requests \`BLUETOOTH_SCAN\`, \`BLUETOOTH_CONNECT\`,
\`BLUETOOTH_ADVERTISE\`, and \`NEARBY_WIFI_DEVICES\`, but user 0 has those
permissions ungranted and appops \`ignore\`. Wi-Fi is validated and GMS/Play
network success signals exist, so this is a GMS runtime-permission/default-
permission migration defect, not a missing-GApps or primary network failure.

M9.463 implements the source and current-runtime fix for that failure. It adds
a TB321FU-local product default-permissions supplement for GmsCore and grants
only \`BLUETOOTH_SCAN\`, \`BLUETOOTH_CONNECT\`, \`BLUETOOTH_ADVERTISE\`, and
\`NEARBY_WIFI_DEVICES\`. The same data-preserving migration was applied on the
current slot-A runtime with \`pm grant\` plus appops \`allow\`.

M9.464 closes \`GAPPS-AUTH-001\`. The user retried Google Play login after
M9.463 and reported success. The M9.464 artifact records slot A, boot complete,
main user 0, all four GMS nearby-device permissions granted, all four appops
\`allow\`, and zero repeat \`Need android.permission.BLUETOOTH_SCAN permission\`
fatal rows in the post-migration log window.

M9.467 closes \`MEDIA-C2AUDIO-001\` with a reviewed current-boot recurrence
gate. M9.465 confirmed the current runtime already had c2audio/mediaserver
running and \`default2\` published. M9.466 rebooted slot A and found no
post-reboot c2audio fatal/default2 abort recurrence. M9.467 adds and runs the
read-only recurrence helper; it passes with 30 seconds of PID continuity,
\`default2_lshal_count=2\`, \`default2_media_player_owner_count=11\`, and zero
current-boot c2audio fatal/default2 abort counters.

GApps artifacts:
${m9461_gapps_artifact}
${m9462_gapps_auth_artifact}
${m9463_gms_permission_artifact}
${m9464_gapps_login_success_artifact}
${m9465_media_c2audio_current_artifact}
${m9466_media_c2audio_reboot_artifact}
${m9467_media_c2audio_gate_artifact}

Logo discrepancy artifact:
${m9451_logo_snapshot}

Current physical package:
${m9457_physical_package}

Validation:
M9.457 README concrete-path check plus M9.458 human-observation import plus
M9.459 after-wake machine pass. This was later superseded by the M9.470 final
package pass.

Detailed record:
${m9457_doc}
${m9458_doc}
${m9459_doc}
${m9460_doc}
${m9461_doc}
${m9462_doc}
${m9463_doc}
${m9464_doc}
${m9467_doc}

## 3. Camera/component gate checker status

M9.438 fixes stale \`product_device=TB321FU\` checker assumptions to the current
\`product_device=kirby\` identity and validates the camera log-mask preflight on
the live runtime. It also prepares a fail-closed package for the next physical
window.

- Camera log-mask runtime preflight: pass, failure_count 0.
- M9.437 component preflight checker: pass, failure_count 0.
- Physical gate package: prepared; check intentionally fails until human
  observations and physical artifacts are filled.

Artifacts:
${m9438_camera_artifact}
${m9438_physical_package}

Detailed record:
${m9438_doc}

## 4. Physical package checker hardening

M9.439 supersedes the M9.438 prepared physical package with a stricter
fail-closed checker. It requires camera rear-still and short-video machine
summaries in addition to human observations, visual timestamps, Port1 trace,
and component sanity. It also makes the live M9.436 slot-A runtime the normal
physical gate target, with flash only for a future superseding build.

M9.440 further hardens content validation. The checker now requires component
sanity \`pending=0\`, component gatecheck \`stop_count=0\`, a real Port1 physical
watch window with rooted dmesg collection, no USB role/dmesg/reboot/flash/
sideload mutation, and a bounded closing value for \`usb_port1_result\` instead
of free-form text.

M9.441 adds the read-only human-gate machine evidence to the package close
conditions. The checker now requires the \`human_gate_before_camera_port1\`
core/folio/usb/thermal artifact and validates device identity, slot, boot
completion, Wi-Fi enabled state, ADB visibility, thermal normal status, folio
input path, touch path, and USB manager/port-manager dumps.

M9.442 validates the focus evidence inside that same human-gate artifact. The
checker now requires \`top_activity_window.txt\` to include a resumed activity,
current focus window, and focused app record.

M9.443 validates visual timestamp order. The checker now requires both
\`human_observation.env\` and \`visual_timestamps.env\`, when numeric, to keep
\`lenovo_logo_first_epoch <= bootanimation_first_epoch <= lockscreen_first_epoch\`.

M9.444 validates the PERF-001 machine summary content. The checker now requires
rooted dmesg collection, boot complete, bootanimation stopped, at least one
bootmark, an early boot marker window, no planned physical/reboot operation,
and non-negative visual boot deltas.

M9.445 validates Port1 root restoration. If the Port1 trace began from a
non-root shell, the checker now requires unroot to be requested and attempted,
then verifies \`post_unroot_state.txt\` reports a non-root uid and boot complete.

M9.446 validates component gatecheck closure. The checker now requires
\`component_gatecheck_after_physical.txt\` to prove \`artifact_count>=1\`,
\`stop_count=0\`, \`review_count=0\`, and \`pass_candidate_count>=1\`, and the
component gatecheck now treats \`source_gki_component_sanity_after_physical\` as
first-class source-GKI component sanity evidence only when failures and pending
are both zero.

M9.447 validates final post-lane machine evidence. The checker now requires a
\`human_gate_after_camera_port1\` artifact after camera, Port1, and component
checks, then validates serial, model, product device, slot A, boot complete,
Wi-Fi on, ADB host visibility, resumed/focused UI state, normal thermal status,
HAL ready, folio/touch input paths, USB manager/port-manager presence, and no
collector error.

M9.448 validates physical-gate timestamp order. The checker now requires
\`host_date.txt\` in both pre-lane and final human-gate snapshots, parses those
dates and Port1 \`host_start_iso\` as timezone-qualified ISO datetimes, and
requires pre-lane host date <= Port1 host start <= final host date.

M9.449 validates the full physical-lane timestamp chain. Camera summaries now
carry host start/end timestamps, Port1 carries host end, component sanity carries
host start/end, and the checker requires pre-lane human-gate <= rear still <=
short video <= Port1 <= component sanity <= final human-gate.

M9.450 validates the component gatecheck generation timestamp. The checker now
requires \`component_gatecheck_after_physical.txt\` to contain a timezone-qualified
\`generated_at\` value, and requires component sanity end <= component gatecheck
generated_at <= final human-gate host date. A stale component gatecheck copied
from before the final physical lane, or generated after the final snapshot, can
no longer close the package.

M9.452 adds the M9.451 Lenovo-logo visual discrepancy class to the package. It
requires an explicit yes/no observation, and when seen it requires ADB
boot-complete confirmation, power-button wake success, no Lenovo-logo visual
state after wake, and no user-visible error.

M9.453 adds a generated post-wake collector and requires its machine snapshot
whenever that branch is seen.

M9.454 aligns the Registered ToDos entrypoint with the live queue. It marks
DMESG-001 and DMESG-002 closed by M9.435 runtime-zero evidence, DMESG-006 and
DMESG-007 monitor-only, and DMESG-008 closed as debug-helper hygiene. The
Current ordering in the dmesg ToDo document now points to the M9.453 physical
package instead of reopening closed dmesg items.

M9.455 supersedes the active physical package again by preventing stale copied
Lenovo-logo after-wake snapshots from satisfying the discrepancy branch.

M9.456 supersedes it by also requiring a package-local pre-wake snapshot before
the power-button wake whenever that branch is seen, and by fixing the generated
logo collectors so parsed \`uid\` is numeric.

M9.457 supersedes M9.456 by generating a concrete README run command for the
operator-facing physical package.

M9.458 records the user's lock-screen/home-screen observation in the physical
package. It does not close the full package because the after-wake machine
snapshot was collected after the display slept again.

M9.459 reruns that collector while the display is unlocked/ON and closes the
current Lenovo-logo discrepancy branch for the M9.457 package. The checker
still fails with failure_count 44 because the remaining physical gates have not
been filled.

M9.460 captures the before-camera/Port1 read-only human-gate snapshot, reducing
the package check to failure_count 36. The remaining failures are now registered
as TODO-PHYSICAL-001 through TODO-PHYSICAL-008 in the M9.460 document.

M9.461 supersedes the old wrapper-based GApps handoff. It uses the official
MindTheGapps zip and succeeds, but opens MEDIA-C2AUDIO-001 for the post-GApps
crash buffer.

M9.462 adds GAPPS-AUTH-001 for the Play login FIDO / other-device approval
crash caused by missing GMS nearby-device runtime permissions.

M9.463 implements the TB321FU-scoped default-permissions supplement and current
runtime grant/appops migration. M9.464 confirms the human Google Play login
retry succeeded and closes GAPPS-AUTH-001.

M9.467 adds the read-only c2audio recurrence gate and closes
MEDIA-C2AUDIO-001 after a normal reboot and current-boot clean gate pass.

M9.468 closes the M9.457 package rows for camera still/video, Glimpse portrait
and landscape layout with three-button navigation, component sanity/gatecheck,
and Port1 physical mapping. It also fixes three source-side helper false
negatives found during the real run: rear-still capture best-effort media
evidence, camera log-mask current-boot timeout handling, and component sanity
folio/USB grep alternation. The package remains fail-closed only for
folio close/open confirmation and `overall_result`.

M9.469 adds a focused dynamic folio trace helper for the last physical row. The
helper resolves `TB321FU Folio Lid` from `getevent -lp`, records before/after
power/display/window/switch state, and passes only when both `SW_LID` close and
open events are captured. Syntax and node-detection smoke are valid. The first
45-second real watch resolved `/dev/input/event10` and woke the tablet, but
captured no `SW_LID` events, so it is an incomplete trace and the row remains
pending.

M9.470 closes the M9.457 physical package. The final 60-second retry lost ADB
transport while the user physically closed the folio; the user reported that
port0 had to be unplugged to perform that operation. After ADB returned,
PowerManager recorded `mLastSleepReason=lid_switch`, `mWakefulness=Awake`, and
the switch state was open (`0000`). The package human fields are
`dmesg004_folio_close_open=yes` and `overall_result=yes`; the package checker
now passes with `failure_count=0` and
`queue_impact=all_remaining_physical_gates_pass_ready`.

Artifact:
${m9457_physical_package}

Detailed record:
${m9457_doc}
${m9458_doc}
${m9459_doc}
${m9460_doc}
${m9461_doc}
${m9462_doc}
${m9463_doc}
${m9464_doc}
${m9467_doc}
${m9468_doc}
${m9469_doc}
${m9470_doc}

## 5. Non-physical implementation status

No non-physical implementation items remain open after the M9.469 helper
fixes, and no active physical/final-gate rows remain after the M9.470 package
pass.

The active physical package remains M9.457. Its final checker state is:

```text
failure_count=0
result=pass
queue_impact=all_remaining_physical_gates_pass_ready
```

- DMESG-LATE-MOUNT-001: closed by M9.436.
- DMESG-E2FSCK-001: closed by M9.436.
- Camera/component checker false-negative risk: closed by M9.438.
- Physical package checker coverage gap: closed by M9.439.
- Physical package content-validation gap: closed by M9.440.
- Physical human-gate machine-evidence gap: closed by M9.441.
- Physical human-gate focus-evidence gap: closed by M9.442.
- Physical visual timestamp order gap: closed by M9.443.
- Physical PERF summary content gap: closed by M9.444.
- Physical Port1 post-root unroot gap: closed by M9.445.
- Physical component gatecheck review/artifact gap: closed by M9.446.
- Physical final machine-snapshot gap: closed by M9.447.
- Physical gate timestamp-order gap: closed by M9.448.
- Physical lane timestamp-chain gap: closed by M9.449.
- Physical component-gatecheck generated-at gap: closed by M9.450.
- Lenovo-logo visual discrepancy package gap: closed by M9.452.
- Lenovo-logo after-wake machine-snapshot gap: closed by M9.453.
- Registered ToDos stale open/order gap: closed by M9.454.
- Lenovo-logo after-wake timestamp gap: closed by M9.455.
- Lenovo-logo pre-wake package-local snapshot gap: closed by M9.456.
- Physical package README literal path gap: closed by M9.457.
- Lenovo-logo lock-screen/home-screen human observation import: recorded by
  M9.458.
- Lenovo-logo after-wake display-ON machine recollection: closed by M9.459 for
  the current M9.457 package.
- Physical package before-camera/Port1 read-only snapshot: closed by M9.460.
- Official upstream MindTheGapps install: closed by M9.461.
- GMS FIDO / Google Play login Bluetooth runtime permission defect:
  closed by M9.464.
- Post-GApps QTI audio Codec2 \`default2\` first-boot crash-buffer item:
  closed by M9.467 with current-boot recurrence gate pass.
- Camera still/video, Glimpse portrait/landscape/navigation, component
  sanity/gatecheck, and Port1 physical mapping rows: closed by M9.468 for the
  current M9.457 package.
- Dynamic folio close/open trace helper: added by M9.469.
- Folio lid-switch close/open and final M9.457 package pass: closed by M9.470.

## 6. Future physical/runtime gate

- Use the M9.425 runbook style for future runtime validation. M9.435 has
  been superseded by M9.436; do not blindly reflash the older M9.422
  image set.
- The reviewed post-GApps GMS auth and c2audio blockers are closed by
  M9.464/M9.467; camera/Glimpse/Port1/component rows are closed by M9.468, and
  the folio/final rows are closed by M9.470.
- Current closure proof:
  ${physical_gate_package_helper} --check --artifact-dir ${m9457_physical_package}
- Do not rerun or replace the M9.457 package unless a new runtime build,
  regression, or newly observed symptom creates a new validation target.
- Capture Wi-Fi IPv6/NDP recurrence only if the stale-GUA symptom returns,
  before reconnecting Wi-Fi.
- If the panel visually appears stuck at Lenovo logo while ADB still reports
  \`sys.boot_completed=1\`, first run the pre-wake collector, then short-press
  power and record whether the display wakes. Do not go to fastboot unless ADB
  is lost, boot completion is false, or a separate boot-chain failure appears.
- The already observed M9.458/M9.459 branch is satisfied for the current
  package; repeat the pre-wake/after-wake collectors only for a fresh
  recurrence or a new package.
- For a fresh recurrence of that branch, run
  \`${m9457_physical_package}/collect_logo_visual_discrepancy_prewake.sh\`
  before the power-button wake, then run
  \`${m9457_physical_package}/collect_logo_visual_discrepancy_after_wake.sh\`
  immediately after the wake.

Runbook:
${m9425_doc}

Artifact:
${m9457_physical_package}

Registered ToDo alignment:
${m9454_todo_alignment}

Logo after-wake timestamp validation:
${m9455_logo_timestamp_validation}

Logo pre-wake snapshot validation:
${m9456_logo_prewake_validation}

M9.457 README concrete-path package:
${m9457_physical_package}

M9.470 final package check summary:
${m9470_physical_gate_check_summary}

## 7. Monitor / reopen-only items

- DMESG-005: monitor/no-prune after M9.424; do not remove Stock multi-supplier
  camera entries without stronger SKU evidence or a real camera regression.
- DMESG-006: binder allocation/dead transaction noise; reopen only when tied to
  a repeated service pair or foreground user symptom.
- DMESG-007: WLAN CFR/thermal/DHCP/roam noise; reopen only when tied to Wi-Fi
  instability, IPv6/NDP stale route recurrence, or throughput failure.
- DMESG-BACKUP-001 / DMESG-DRMSERVER-001: monitor backup/drmserver
  \`system_data_root_file\` denials; do not add broad data-root allows without a
  repeated symptom or stock-policy proof.
- DMESG-ADBD-FIFO-001: monitor the two adbd/init fifo denials.
- DMESG-MEDIACODEC-001: monitor mediacodec \`logdr_socket\`,
  \`custom_version_prop\`, and \`misctrl_prop\` denials.
- Wi-Fi IPv6/NDP stale-GUA return path: monitor recurrence only; use the
  collector before Wi-Fi reconnect.
- Lenovo-logo visual discrepancy while ADB booted: M9.451 classifies the
  observed state as display OFF/asleep, not boot hang. Reopen as display wake
  failure only if the panel fails to wake while ADB remains boot-complete.

## 8. Closed / do-not-reopen without new regression

- IDENTITY-001 and BUILD-001: closed by M9.416 runtime closure.
- POWER-001 and POWER-002: closed by M9.421 as Stock-firmware-boundary items.
- DMESG-001 health/UCSI AVC and DMESG-002 init/functionfs/ffs noise:
  runtime-zero in M9.435.
- DMESG-003 KeyMint kmsg AVC: runtime-zero in M9.435; M9.437 ADB FBE
  pre-gate passed.
- DMESG-004 ADB component core sanity: M9.437 pass.
- Camera preflight and checker identity: M9.438 pass.
- Physical package checker coverage: M9.439 pass.
- Physical package content validation: M9.440 pass.
- Physical human-gate machine evidence validation: M9.441 pass.
- Physical human-gate focus evidence validation: M9.442 pass.
- Physical visual timestamp order validation: M9.443 pass.
- Physical PERF summary content validation: M9.444 pass.
- Physical Port1 post-root unroot validation: M9.445 pass.
- Physical component gatecheck review/artifact validation: M9.446 pass.
- Physical final machine-snapshot validation: M9.447 pass.
- Physical gate timestamp-order validation: M9.448 pass.
- Physical lane timestamp-chain validation: M9.449 pass.
- Physical component-gatecheck generated-at validation: M9.450 pass.
- Lenovo-logo visual discrepancy ADB snapshot: M9.451 pass / no fastboot.
- Lenovo-logo visual discrepancy package validation: M9.452 pass.
- Lenovo-logo after-wake snapshot validation: M9.453 pass.
- Registered ToDo status alignment: M9.454 pass.
- Lenovo-logo after-wake timestamp validation: M9.455 pass.
- Lenovo-logo pre-wake snapshot validation: M9.456 pass.
- Physical package README concrete path: M9.457 pass.
- Camera/Glimpse/Port1/component physical rows: M9.468 pass.
- Folio close/open and final physical package: M9.470 pass.
- DMESG-LATE-MOUNT-001 and DMESG-E2FSCK-001: closed by M9.436.
- Prime protected playback / Gate 7 / closure packet: closed by M9.255.
- DEV-001 / DEV-002, Dolby MEDIA-001/002, BT-001, safe path, practical-app
  closure, DRM Info, location, Google Play, and power/thermal packet gates are
  closed in the current active progress unless a new regression appears.
EOF
}

print_commands() {
  cat <<'EOF'
# Host-only preflight before any device mutation
cd /mnt/ssd2/lineage-23-TB321FU
sha256sum -c /mnt/ssd2/tb321fu_image_backups/m9436_deferred_late_mount_action_guard_20260723_051935/images.sha256
python3 tools/tb321fu/check_boot_chain.py \
  --product-out out/target/product/kirby \
  --avb-dir /mnt/ssd2/tb321fu_image_backups/m9436_deferred_late_mount_action_guard_20260723_051935/phase3_avb \
  --checks all
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh status
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh check
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh reverse-check

# Current-live read-only identity check. M9.436 remains the runtime that the
# M9.470 physical package closed; do not reflash without a newer explicit target.
adb -s HA2C5K1V wait-for-device
adb -s HA2C5K1V shell 'getprop ro.boot.slot_suffix; getprop sys.boot_completed; getprop init.svc.bootanim; id'

# Closed package proof from M9.470.
device/lenovo/kirby/tools/tb321fu_m9438_physical_runtime_gate_package.sh \
  --check \
  --serial HA2C5K1V \
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/m9457_physical_runtime_gate_package_20260723_075225

# Recurrence-only; run before Wi-Fi reconnect if stale IPv6/GUA symptoms return
device/lenovo/kirby/tools/tb321fu_wifi_ipv6_ndp_recurrence_collect.sh \
  --serial HA2C5K1V \
  --output-dir /mnt/ssd2/tb321fu_image_backups/m9445_wifi_ipv6_ndp_recurrence_<timestamp>

# Optional only if a newer build explicitly supersedes the live M9.436 slot-A
# runtime. Do not use this path for ordinary physical observation on M9.436.
device/lenovo/kirby/tools/flash_tb321fu_slot_a_development.sh \
  --serial HA2C5K1V \
  --product-out out/target/product/kirby \
  --reboot
EOF
}

case "$mode" in
  summary) print_paths; print_summary ;;
  paths) print_paths ;;
  queue) print_queue ;;
  commands) print_commands ;;
esac
