#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_power_shutdown_matrix_plan.sh [options]

Options:
  --output-dir DIR       Write the local command plan to DIR.
  --serial SERIAL        Default: HA2C5K1V.
  --watch-seconds N      Default: 420.
  --sample-interval N    Default: 1.
  -h, --help

Generate a local POWER-001 command plan for the two required physical cases:
shutdown with no new cable/power change, and shutdown followed by Port0 power
application after the device appears off. This helper only writes local plan
files. It does not use adb, fastboot, issue shutdown/reboot, press keys, toggle
root, build, flash, wipe, change the device, or touch slot-B Recovery. The
generated commands include a read-only guard that refuses to run unless the
Prime M9.069 normal-use soak has completed with the strict 24-hour pass
classification.
USAGE
}

serial="HA2C5K1V"
watch_seconds="420"
sample_interval="1"
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --watch-seconds)
      watch_seconds="${2:?missing value for --watch-seconds}"
      shift 2
      ;;
    --sample-interval)
      sample_interval="${2:?missing value for --sample-interval}"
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

for value_name in watch_seconds sample_interval; do
  value="${!value_name}"
  if ! [[ "${value}" =~ ^[1-9][0-9]*$ ]]; then
    echo "--${value_name//_/-} must be a positive integer" >&2
    exit 2
  fi
done

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9084_power_shutdown_matrix_plan_$(date +%Y%m%d_%H%M%S)"
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
watch_helper="device/lenovo/kirby/tools/tb321fu_power_shutdown_watch.sh"
prime_soak_status_helper="device/lenovo/kirby/tools/tb321fu_prime_m9053_normal_use_soak_status.sh"
prime_soak_artifact="/mnt/ssd2/tb321fu_image_backups/m9069_prime_m9053_normal_use_24h_soak_retry_20260718_050610"
mkdir -p "${output_dir}"

summary="${output_dir}/summary.env"
readme="${output_dir}/POWER_SHUTDOWN_MATRIX_ORDER.md"
case_a_notes="${output_dir}/case_a_no_new_power_human_notes.env"
case_b_notes="${output_dir}/case_b_port0_power_human_notes.env"
prime_soak_guard="${output_dir}/00_prime_m9069_soak_not_running_guard.sh"

write_script() {
  local path="$1"
  shift
  cat >"${path}"
  chmod +x "${path}"
}

write_script "${output_dir}/01_case_a_watch_no_new_power_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${prime_soak_guard}"
"${watch_helper}" watch \\
  --serial "${serial}" \\
  --artifact-dir "${output_dir}/case_a_no_new_power/watch_\$(date +%Y%m%d_%H%M%S)" \\
  --watch-seconds "${watch_seconds}" \\
  --sample-interval "${sample_interval}"
EOF

write_script "${output_dir}/02_case_a_root_snapshot_after_adb_return_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${prime_soak_guard}"
"${watch_helper}" root-snapshot \\
  --serial "${serial}" \\
  --artifact-dir "${output_dir}/case_a_no_new_power/root_snapshot_\$(date +%Y%m%d_%H%M%S)"
EOF

write_script "${output_dir}/03_case_a_post_forced_reboot_snapshot_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${prime_soak_guard}"
"${watch_helper}" post-reboot \\
  --serial "${serial}" \\
  --artifact-dir "${output_dir}/case_a_no_new_power/post_forced_reboot_\$(date +%Y%m%d_%H%M%S)"
EOF

write_script "${output_dir}/04_case_b_watch_port0_power_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${prime_soak_guard}"
"${watch_helper}" watch \\
  --serial "${serial}" \\
  --artifact-dir "${output_dir}/case_b_port0_power/watch_\$(date +%Y%m%d_%H%M%S)" \\
  --watch-seconds "${watch_seconds}" \\
  --sample-interval "${sample_interval}"
EOF

write_script "${output_dir}/05_case_b_root_snapshot_after_adb_return_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${prime_soak_guard}"
"${watch_helper}" root-snapshot \\
  --serial "${serial}" \\
  --artifact-dir "${output_dir}/case_b_port0_power/root_snapshot_\$(date +%Y%m%d_%H%M%S)"
EOF

write_script "${output_dir}/06_case_b_post_forced_reboot_snapshot_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${prime_soak_guard}"
"${watch_helper}" post-reboot \\
  --serial "${serial}" \\
  --artifact-dir "${output_dir}/case_b_port0_power/post_forced_reboot_\$(date +%Y%m%d_%H%M%S)"
EOF

write_script "${prime_soak_guard}" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"

prime_soak_artifact="${prime_soak_artifact}"
prime_soak_status_helper="${prime_soak_status_helper}"
guard_output_dir="${output_dir}/prime_soak_guard"
mkdir -p "\${guard_output_dir}"
guard_status="\${guard_output_dir}/status_latest.env"
guard_stdout="\${guard_output_dir}/status_latest.stdout"
guard_stderr="\${guard_output_dir}/status_latest.stderr"

classification="missing"
status_rc=2
if [[ -x "\${prime_soak_status_helper}" && -d "\${prime_soak_artifact}" ]]; then
  set +e
  "\${prime_soak_status_helper}" \\
    --artifact-dir "\${prime_soak_artifact}" \\
    --require-completed-pass \\
    --output "\${guard_status}" \\
    >"\${guard_stdout}" 2>"\${guard_stderr}"
  status_rc=\$?
  set -e
  classification="\$(awk -F= '\$1 == "classification" { print \$2; exit }' "\${guard_status}" "\${guard_stdout}" 2>/dev/null || true)"
fi

if [[ "\${classification}" == "prime_m9053_normal_use_soak_status_completed_pass" && "\${status_rc}" == "0" ]]; then
  {
    printf 'timestamp=%s\\n' "\$(date -Is)"
    printf 'classification=power_shutdown_matrix_prime_soak_guard_pass\\n'
    printf 'prime_soak_artifact=%s\\n' "\${prime_soak_artifact}"
    printf 'prime_soak_status_helper=%s\\n' "\${prime_soak_status_helper}"
    printf 'prime_soak_status_classification=%s\\n' "\${classification}"
    printf 'prime_soak_status_rc=%s\\n' "\${status_rc}"
    printf 'device_operation=readonly_status_only\\n'
    printf 'shutdown_operation=allowed_by_guard\\n'
  } >"\${guard_output_dir}/summary.env"
  exit 0
fi

if [[ "\${classification}" == prime_m9053_normal_use_soak_status_running* ]]; then
  {
    printf 'timestamp=%s\\n' "\$(date -Is)"
    printf 'classification=power_shutdown_matrix_prime_soak_guard_blocked_running\\n'
    printf 'prime_soak_artifact=%s\\n' "\${prime_soak_artifact}"
    printf 'prime_soak_status_helper=%s\\n' "\${prime_soak_status_helper}"
    printf 'prime_soak_status_classification=%s\\n' "\${classification}"
    printf 'prime_soak_status_rc=%s\\n' "\${status_rc}"
    printf 'next_action=wait_for_m9069_completion_before_power_shutdown_matrix\\n'
    printf 'device_operation=readonly_status_only\\n'
    printf 'shutdown_operation=blocked\\n'
  } | tee "\${guard_output_dir}/summary.env" >&2
  exit 10
fi

if [[ -f "\${prime_soak_artifact}/RUNNING.env" && -z "\${classification}" ]]; then
  {
    printf 'timestamp=%s\\n' "\$(date -Is)"
    printf 'classification=power_shutdown_matrix_prime_soak_guard_blocked_unknown_running_artifact\\n'
    printf 'prime_soak_artifact=%s\\n' "\${prime_soak_artifact}"
    printf 'prime_soak_status_helper=%s\\n' "\${prime_soak_status_helper}"
    printf 'prime_soak_status_rc=%s\\n' "\${status_rc}"
    printf 'next_action=inspect_m9069_status_before_power_shutdown_matrix\\n'
    printf 'device_operation=readonly_status_only\\n'
    printf 'shutdown_operation=blocked\\n'
  } | tee "\${guard_output_dir}/summary.env" >&2
  exit 10
fi

{
  printf 'timestamp=%s\\n' "\$(date -Is)"
  printf 'classification=power_shutdown_matrix_prime_soak_guard_blocked_not_completed_pass\\n'
  printf 'prime_soak_artifact=%s\\n' "\${prime_soak_artifact}"
  printf 'prime_soak_status_helper=%s\\n' "\${prime_soak_status_helper}"
  printf 'prime_soak_status_classification=%s\\n' "\${classification:-missing}"
  printf 'prime_soak_status_rc=%s\\n' "\${status_rc}"
  printf 'next_action=complete_or_review_m9069_before_power_shutdown_matrix\\n'
  printf 'device_operation=readonly_status_only\\n'
  printf 'shutdown_operation=blocked\\n'
} | tee "\${guard_output_dir}/summary.env" >&2
exit 10
EOF

cat >"${case_a_notes}" <<'EOF'
case_id=case_a_no_new_power
human_started_watch_before_shutdown=pending
human_shutdown_method=android_power_menu_shutdown
human_no_new_cable_or_power_change=pending
human_wait_after_apparent_off_seconds=pending
human_device_stayed_off_observed=pending
human_charging_icon_seen=pending
human_lenovo_logo_seen=pending
human_android_boot_seen=pending
human_debug_or_fastboot_mode_seen=pending
human_adb_returned_without_forced_reboot=pending
human_forced_reboot_used=pending
human_forced_reboot_method=pending
notes=pending
EOF

cat >"${case_b_notes}" <<'EOF'
case_id=case_b_port0_power
human_started_watch_before_shutdown=pending
human_shutdown_method=android_power_menu_shutdown
human_wait_until_apparent_off_before_port0_power_seconds=pending
human_port0_power_applied_after_apparent_off=pending
human_port0_power_source_observed=pending
human_port1_left_unchanged=pending
human_charging_icon_seen=pending
human_lenovo_logo_seen=pending
human_android_boot_seen=pending
human_debug_or_fastboot_mode_seen=pending
human_adb_returned_without_forced_reboot=pending
human_forced_reboot_used=pending
human_forced_reboot_method=pending
notes=pending
EOF

cat >"${readme}" <<EOF
# POWER-001 Shutdown Matrix Order

This is a local execution plan only. Generating it did not use adb, fastboot,
build, flash, reboot, root, shutdown, packet transfer, or slot-B Recovery.
Each generated execution command first runs
\`00_prime_m9069_soak_not_running_guard.sh\`, which performs only a read-only
M9.069 status check and exits rc 10 unless the Prime normal-use soak has
completed with \`prime_m9053_normal_use_soak_status_completed_pass\`.

## Case A: No New Power

1. Run \`01_case_a_watch_no_new_power_command.sh\`. It will refuse to continue
   until M9.069 has a strict completed 24-hour pass.
2. While that watch is running, use the Android power menu shutdown path.
3. After the device appears off, do not add/remove a cable or apply new Port0
   power for at least 120 seconds.
4. Record physical observations in:
   \`${case_a_notes}\`.
5. If ADB returns, immediately run
   \`02_case_a_root_snapshot_after_adb_return_command.sh\`.
6. If ADB does not return and a forced reboot is needed, after Android returns
   run \`03_case_a_post_forced_reboot_snapshot_command.sh\`, then run a root
   snapshot if the root-snapshot path is still safe and relevant.

## Case B: Port0 Power Applied

1. Run \`04_case_b_watch_port0_power_command.sh\`. It will refuse to continue
   until M9.069 has a strict completed 24-hour pass.
2. While that watch is running, use the Android power menu shutdown path.
3. After the device appears off, apply power to Port0 and do not touch Port1.
4. Record physical observations in:
   \`${case_b_notes}\`.
5. If ADB returns, immediately run
   \`05_case_b_root_snapshot_after_adb_return_command.sh\`.
6. If ADB does not return and a forced reboot is needed, after Android returns
   run \`06_case_b_post_forced_reboot_snapshot_command.sh\`, then run a root
   snapshot if the root-snapshot path is still safe and relevant.

## Classification Target

The comparison is meant to distinguish:

\`\`\`text
case_a=no_new_power_after_shutdown
case_b=Port0_VBUS_after_apparent_off
boundary=kernel_poweroff_vs_pmic_charger_policy_vs_bootloader_charger_or_debug_mode_vs_typec_wake
\`\`\`

Do not run this until Prime M9.069 normal-use soak has completed with a strict
24-hour pass.
EOF

cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=power_shutdown_matrix_plan_ready
output_dir=${output_dir}
serial=${serial}
watch_seconds=${watch_seconds}
sample_interval=${sample_interval}
watch_helper=${watch_helper}
prime_soak_status_helper=${prime_soak_status_helper}
prime_soak_artifact=${prime_soak_artifact}
prime_soak_guard_command=${prime_soak_guard}
case_a_watch_command=${output_dir}/01_case_a_watch_no_new_power_command.sh
case_a_root_snapshot_command=${output_dir}/02_case_a_root_snapshot_after_adb_return_command.sh
case_a_post_forced_reboot_command=${output_dir}/03_case_a_post_forced_reboot_snapshot_command.sh
case_b_watch_command=${output_dir}/04_case_b_watch_port0_power_command.sh
case_b_root_snapshot_command=${output_dir}/05_case_b_root_snapshot_after_adb_return_command.sh
case_b_post_forced_reboot_command=${output_dir}/06_case_b_post_forced_reboot_snapshot_command.sh
case_a_human_notes=${case_a_notes}
case_b_human_notes=${case_b_notes}
readme=${readme}
device_operation=none
adb_operation=none
adb_input_operation=none
adb_root_toggle=none
build_operation=none
flash_operation=none
reboot_operation=none
shutdown_operation=none
packet_write=none
slot_b_recovery_change=none
EOF

find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z |
  xargs -0 sha256sum >"${output_dir}/sha256.txt"

cat "${summary}"
