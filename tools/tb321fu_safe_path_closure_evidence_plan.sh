#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_safe_path_closure_evidence_plan.sh [options]

Options:
  --artifact-dir DIR       Output plan directory.
  --serial SERIAL          Target serial for generated command examples.
                           Default: HA2C5K1V.
  -h, --help               Show this help.

Create an offline command plan and field template for the final safe-path
closure gate. This tool does not run adb, fastboot, boot-chain checks, builds,
flashes, reboots, dry-runs runtime tools, switch slots, write partitions, wipe
data, modify metadata, or inspect userdata.
USAGE
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_safe_path_closure_plan_$(date +%Y%m%d_%H%M%S)"
safe_bundle="device_info/slot_b_lineage_recovery_battery_adb_20260708"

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

mkdir -p "${artifact_dir}"

cat >"${artifact_dir}/human_safe_path_result.env" <<EOF
# Final safe-path closure field template.
# Fill this after executing and reviewing a scoped safe-path collection.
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
safe_path_bundle=${safe_bundle}
safe_path_collection_artifact=
slot_a_android_artifact=
slot_b_recovery_artifact=
boot_chain_check_artifact=
human_notes=
EOF

cat >"${artifact_dir}/commands.md" <<EOF
# TB321FU final safe-path closure evidence plan

This is an offline plan. It has not been executed by the generator.

Target serial:

\`\`\`text
${serial}
\`\`\`

Known safe-path bundle:

\`\`\`text
${safe_bundle}
\`\`\`

## Preconditions

- Scope every command to \`${serial}\`.
- Preserve slot-B LineageOS Recovery.
- Do not wipe \`userdata\` or \`metadata\`.
- Do not modify AVB topology, \`fstab.qcom\`, slot layout, boot-chain images, or
  slot-B Recovery while collecting final closure evidence.
- If physical intervention is required, stop and ask the user for the exact
  target state.

## Required closure fields

\`\`\`text
closure_status=pass
safe_path_bundle_observed=device_info/slot_b_lineage_recovery_battery_adb_20260708
slot_b_recovery_bootable=yes
slot_b_recovery_slot_observed=_b
recovery_adb_accessible=yes
recovery_adb_serial_observed=HA2C5K1V
recovery_battery_visible=yes
recovery_battery_state_observed=observed_battery_usb_power_supply_state
slot_a_android_bootable=yes
slot_a_android_slot_observed=_a
slot_a_android_transport_observed=adb_device_sys_boot_completed_1
userdata_metadata_untouched_or_explicitly_approved=yes
userdata_metadata_state_observed=untouched_or_explicitly_approved
no_boot_chain_topology_change=yes
boot_chain_topology_check_observed=check_boot_chain_all_pass_before_safe_path
no_unapproved_slot_b_recovery_mutation=yes
slot_b_recovery_mutation_review_observed=no_unapproved_slot_b_recovery_mutation
\`\`\`

## Phase 0: local preflight before device movement

Run this before rebooting or switching any slot:

\`\`\`bash
python3 tools/tb321fu/check_boot_chain.py --checks all \\
  | tee "\${ARTIFACT_DIR}/check_boot_chain_before_safe_path.txt"
\`\`\`

The final safe-path gate should not proceed if the boot-chain check reports a
failure that affects the active closure image or the preserved slot-B Recovery
path.

## Phase 1: slot-A Android evidence

Collect while the current source-GKI Android runtime is booted:

\`\`\`bash
adb -s ${serial} get-state | tee "\${ARTIFACT_DIR}/slot_a_adb_state.txt"
adb -s ${serial} shell 'getprop sys.boot_completed; getprop ro.boot.slot_suffix; getprop ro.boot.verifiedbootstate; getprop service.adb.root' \\
  | tee "\${ARTIFACT_DIR}/slot_a_android_props.txt"
adb -s ${serial} shell 'cmd bootctl get-current-slot 2>/dev/null || bootctl get-current-slot 2>/dev/null || true' \\
  | tee "\${ARTIFACT_DIR}/slot_a_bootctl_current_slot.txt"
\`\`\`

Expected interpretation:

\`\`\`text
slot_a_android_bootable=yes only if sys.boot_completed=1 on slot _a.
\`\`\`

## Phase 2: slot-B Recovery evidence

This phase may require rebooting or physical intervention. Do not start it
unless the operator is ready to return the device to the source-GKI slot-A
Android baseline afterward.

Collect bootloader variables before changing active slot:

\`\`\`bash
adb -s ${serial} reboot bootloader
fastboot -s ${serial} getvar current-slot 2>&1 | tee "\${ARTIFACT_DIR}/fastboot_current_slot_before.txt"
fastboot -s ${serial} getvar slot-unbootable:a 2>&1 | tee "\${ARTIFACT_DIR}/fastboot_slot_unbootable_a_before.txt"
fastboot -s ${serial} getvar slot-unbootable:b 2>&1 | tee "\${ARTIFACT_DIR}/fastboot_slot_unbootable_b_before.txt"
\`\`\`

Enter the preserved slot-B LineageOS Recovery using the established safe-path
procedure for this device. If a slot switch is used, record the exact command
and restore slot A afterward.

After Recovery is booted and USB is connected:

\`\`\`bash
adb -s ${serial} get-state | tee "\${ARTIFACT_DIR}/recovery_adb_state.txt"
adb -s ${serial} shell 'getprop ro.boot.slot_suffix; getprop sys.usb.state; getprop init.svc.adbd; getprop ro.debuggable; getprop ro.adb.secure' \\
  | tee "\${ARTIFACT_DIR}/recovery_props.txt"
adb -s ${serial} shell 'ls -1 /sys/class/power_supply 2>/dev/null; cat /sys/class/power_supply/battery/present 2>/dev/null; cat /sys/class/power_supply/battery/capacity 2>/dev/null; cat /sys/class/power_supply/battery/status 2>/dev/null' \\
  | tee "\${ARTIFACT_DIR}/recovery_power_supply.txt"
\`\`\`

Expected interpretation:

\`\`\`text
slot_b_recovery_bootable=yes only if Recovery is running from slot _b.
recovery_adb_accessible=yes only if adb state is recovery or device and adbd is running.
recovery_battery_visible=yes only if battery/USB power-supply state is visible.
\`\`\`

## Phase 3: return to slot-A Android

Return to the source-GKI slot-A Android baseline and prove it booted:

\`\`\`bash
adb -s ${serial} reboot bootloader || true
fastboot -s ${serial} --set-active=a
fastboot -s ${serial} reboot
for i in \$(seq 1 60); do
  if adb -s ${serial} get-state 2>/dev/null | grep -qx device; then
    break
  fi
  sleep 1
done
adb -s ${serial} get-state | tee "\${ARTIFACT_DIR}/slot_a_after_recovery_adb_state.txt"
adb -s ${serial} shell 'getprop sys.boot_completed; getprop ro.boot.slot_suffix' \\
  | tee "\${ARTIFACT_DIR}/slot_a_after_recovery_return.txt"
\`\`\`

Do not use \`adb wait-for-device\` here because it is unbounded. If transport
does not return within the chosen bound, stop and request physical
fastboot/Recovery intervention.

## Phase 4: fill closure packet fields

After reviewing the artifacts, copy the final values into:

\`\`\`text
<closure_packet>/safe_path/human_safe_path_result.env
\`\`\`

or use this plan's template:

\`\`\`text
${artifact_dir}/human_safe_path_result.env
\`\`\`

The final closure audit must receive this safe-path artifact through:

\`\`\`bash
--safe-path-artifact <closure_packet>/safe_path
\`\`\`

If any field remains pending, failed, or ambiguous after collection, classify
the local artifacts before choosing a remediation branch:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_safe_path_failure_triage.sh \\
  --artifact-dir "\${ARTIFACT_DIR}"
\`\`\`

## Fail conditions

Do not mark the safe-path gate pass if any of these happen:

- slot-B Recovery is not proven bootable;
- Recovery ADB is not accessible;
- Recovery battery/USB power supply is not visible;
- slot-A Android cannot return to \`sys.boot_completed=1\`;
- userdata or metadata was wiped or modified without explicit approval;
- boot-chain topology, AVB topology, \`fstab.qcom\`, slot layout, or slot-B
  Recovery was changed during collection.
EOF

cat >"${artifact_dir}/summary.txt" <<EOF
timestamp=$(date -Is)
classification=safe_path_closure_evidence_plan_written
artifact_dir=${artifact_dir}
serial=${serial}
safe_path_bundle=${safe_bundle}
device_operation=none
commands=${artifact_dir}/commands.md
field_template=${artifact_dir}/human_safe_path_result.env
failure_triage_command=device/lenovo/kirby/tools/tb321fu_safe_path_failure_triage.sh --artifact-dir ${artifact_dir}
EOF

cat "${artifact_dir}/summary.txt"
