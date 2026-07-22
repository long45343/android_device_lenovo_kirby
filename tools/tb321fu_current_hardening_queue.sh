#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_current_hardening_queue.sh [--summary|--queue|--commands|--paths]

Print the current TB321FU hardening queue after M9.425.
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
dmesg_todo_doc="device/lenovo/kirby/documents/20260722_m9.418_dmesg_error_classification_todos.md"

m9422_artifact="/mnt/ssd2/tb321fu_image_backups/m9422_ui_perf_dmesg_source_flash_ready_20260723_020453"
m9423_artifact="/mnt/ssd2/tb321fu_image_backups/m9423_port1_usb_static_policy_review_20260723_020804"
m9424_artifact="/mnt/ssd2/tb321fu_image_backups/m9424_dmesg005_camera_sensor_static_review_20260723_032521"
m9425_artifact="/mnt/ssd2/tb321fu_image_backups/m9425_runtime_gate_runbook_and_port1_trace_20260723_032521"

boot_latency_helper="device/lenovo/kirby/tools/tb321fu_boot_latency_audit.sh"
port1_trace_helper="device/lenovo/kirby/tools/tb321fu_usb_port1_runtime_trace.sh"
wifi_ipv6_helper="device/lenovo/kirby/tools/tb321fu_wifi_ipv6_ndp_recurrence_collect.sh"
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
dmesg_todo_doc=${dmesg_todo_doc}
m9422_flash_ready_artifact=${m9422_artifact}
m9423_port1_static_artifact=${m9423_artifact}
m9424_camera_static_artifact=${m9424_artifact}
m9425_runtime_gate_artifact=${m9425_artifact}
boot_latency_helper=${boot_latency_helper}
port1_trace_helper=${port1_trace_helper}
wifi_ipv6_ndp_recurrence_helper=${wifi_ipv6_helper}
source_patch_stack_helper=${source_patch_stack_helper}
slot_a_flash_helper=${slot_a_flash_helper}
EOF
}

print_summary() {
  cat <<EOF
current_queue_version=M9.425
current_queue_classification=runtime_physical_gate_pending_no_remaining_nonphysical_implementation
closure_packet_classification=post_source_gki_hardening_closure_pass
closure_packet_pending_count=0
closure_packet_fail_count=0
identity_001_status=M9.416_closed_runtime_pass
build_001_status=M9.416_closed_runtime_pass
power_001_status=M9.421_closed_stock_firmware_boundary
power_002_status=M9.421_closed_stock_firmware_boundary
prime_gate7_status=M9.255_closed_packet_gate7_final_closure_pass
ui_001_status=M9.422_source_ready_flash_ready_runtime_visual_check_pending
perf_001_status=M9.422_source_ready_flash_ready_runtime_boot_timing_pending
dmesg_001_status=M9.422_source_ready_runtime_health_hal_ucsi_avc_check_pending
dmesg_002_status=M9.422_source_ready_runtime_usb_functionfs_udc_check_pending
dmesg_003_status=M9.422_source_ready_runtime_keymint_credential_check_pending
dmesg_004_status=M9.422_source_ready_runtime_firmware_fallback_component_check_pending
dmesg_005_status=M9.424_monitor_no_prune_stock_multi_supplier_camera_probe
dmesg_006_status=monitor_until_repeated_service_pair_or_user_symptom
dmesg_007_status=monitor_until_wifi_symptom_recurrence
dmesg_008_status=M9.422_debug_helper_hygiene_done_no_production_shell_sysfs_access
usb_port1_status=M9.423_static_policy_review_done_runtime_physical_mapping_trace_pending
usb_port1_trace_helper_status=M9.425_ready_readonly_before_final_collector
wifi_ipv6_ndp_status=M9.422_recurrence_collector_ready_monitor_only_capture_before_reconnect_if_symptom_returns
m9422_host_artifact=${m9422_artifact}
m9422_host_classification=m9422_ui_perf_dmesg_source_flash_ready_host_pass
next_required_gate=physical_flash_reboot_runtime_validation_per_m9425_runbook
nonphysical_implementation_remaining=none_identified_after_m9426_queue_refresh
EOF
}

print_queue() {
  cat <<EOF
# TB321FU current hardening queue after M9.425

## 1. Deferred physical/runtime gate

This is the only active implementation-closing gate. It is deferred while
physical flash/reboot/observation is unavailable.

- Flash and boot the M9.422 candidate on slot A using the M9.425 runbook.
- Verify UI-001 Glimpse in portrait and landscape with three-button navigation.
- Measure PERF-001 boot timing with boot markers and visual timestamps.
- Verify DMESG-001..004 against fresh root dmesg and component checks.
- Run camera still/video smoke; keep DMESG-005 monitor/no-prune unless the
  M9.424 reopen conditions are met.
- Run the Port1 physical attach trace before any USB role writes.
- Capture Wi-Fi IPv6/NDP recurrence only if the stale-GUA symptom returns,
  before reconnecting Wi-Fi.

Runbook:
${m9425_doc}

Artifact:
${m9422_artifact}

## 2. Monitor / reopen-only items

- DMESG-005: monitor/no-prune after M9.424; do not remove Stock multi-supplier
  camera entries without stronger SKU evidence or a real camera regression.
- DMESG-006: binder allocation/dead transaction noise; reopen only when tied to
  a repeated service pair or foreground user symptom.
- DMESG-007: WLAN CFR/thermal/DHCP/roam noise; reopen only when tied to Wi-Fi
  instability, IPv6/NDP stale route recurrence, or throughput failure.
- Wi-Fi IPv6/NDP stale-GUA return path: monitor recurrence only; use the
  collector before Wi-Fi reconnect.

## 3. Closed / do-not-reopen without new regression

- IDENTITY-001 and BUILD-001: closed by M9.416 runtime closure.
- POWER-001 and POWER-002: closed by M9.421 as Stock-firmware-boundary items.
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
sha256sum -c /mnt/ssd2/tb321fu_image_backups/m9422_ui_perf_dmesg_source_flash_ready_20260723_020453/images.sha256
python3 tools/tb321fu/check_boot_chain.py \
  --product-out out/target/product/kirby \
  --avb-dir /mnt/ssd2/tb321fu_image_backups/m9422_ui_perf_dmesg_source_flash_ready_20260723_020453/phase3_avb \
  --checks all
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh status
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh check
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh reverse-check

# Physical/runtime gate; run only when flash/reboot/physical observation is allowed
device/lenovo/kirby/tools/flash_tb321fu_slot_a_development.sh \
  --serial HA2C5K1V \
  --product-out out/target/product/kirby \
  --reboot

adb -s HA2C5K1V wait-for-device
adb -s HA2C5K1V shell 'getprop ro.boot.slot_suffix; getprop sys.boot_completed; getprop init.svc.bootanim; id'

device/lenovo/kirby/tools/tb321fu_boot_latency_audit.sh \
  --serial HA2C5K1V \
  --adb-root \
  --output-dir /mnt/ssd2/tb321fu_image_backups/m9425_perf001_post_m9422_boot_latency_<timestamp>

device/lenovo/kirby/tools/tb321fu_usb_port1_runtime_trace.sh \
  --serial HA2C5K1V \
  --adb-root \
  --watch-seconds 30 \
  --output-dir /mnt/ssd2/tb321fu_image_backups/m9425_port1_attach_trace_<timestamp>

# Recurrence-only; run before Wi-Fi reconnect if stale IPv6/GUA symptoms return
device/lenovo/kirby/tools/tb321fu_wifi_ipv6_ndp_recurrence_collect.sh \
  --serial HA2C5K1V \
  --output-dir /mnt/ssd2/tb321fu_image_backups/m9425_wifi_ipv6_ndp_recurrence_<timestamp>
EOF
}

case "$mode" in
  summary) print_paths; print_summary ;;
  paths) print_paths ;;
  queue) print_queue ;;
  commands) print_commands ;;
esac
