#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_m9069_to_m9088_transition_plan.sh [options]

Options:
  --serial SERIAL        target serial. default: HA2C5K1V
  --output-dir DIR       write command plan to DIR.
  --soak-artifact DIR    M9.069 Prime normal-use soak artifact.
  --packet-dir DIR       closure packet dir for post-soak review context.
  --closure-audit DIR    latest closure audit dir for post-soak review context.
  --m9088-artifact DIR   M9.088 vendor build artifact dir.
  --session-dir DIR      Prime observation session dir for closeout plan context.
  -h, --help

Generate a local command plan for the handoff from the active M9.069 Prime
24-hour soak to the next M9.088 build/flash/observe loop. Generation only
writes local plan files. It does not use adb, fastboot, launch apps, press
keys, toggle root, reboot, flash, shut down, clear logcat, write closure-packet
evidence, generate Gate 7 evidence, run the final audit, or touch slot-B
Recovery.
USAGE
}

serial="HA2C5K1V"
output_dir=""
soak_artifact="/mnt/ssd2/tb321fu_image_backups/m9069_prime_m9053_normal_use_24h_soak_retry_20260718_050610"
packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8978_20260714_062800"
closure_audit="/mnt/ssd2/tb321fu_image_backups/post_source_gki_hardening_closure_audit_m9013_current_packet_20260717_210156"
m9088_artifact="/mnt/ssd2/tb321fu_image_backups/m9088_present_fence_unreliable_vendor_build_20260718_063000"
session_dir="/mnt/ssd2/tb321fu_image_backups/m9027_prime_m9010_observation_session_20260717_224001"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --soak-artifact)
      soak_artifact="${2:?missing value for --soak-artifact}"
      shift 2
      ;;
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --closure-audit)
      closure_audit="${2:?missing value for --closure-audit}"
      shift 2
      ;;
    --m9088-artifact)
      m9088_artifact="${2:?missing value for --m9088-artifact}"
      shift 2
      ;;
    --session-dir)
      session_dir="${2:?missing value for --session-dir}"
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

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9090_m9069_to_m9088_transition_plan_$(date +%Y%m%d_%H%M%S)"
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
mkdir -p "${output_dir}"

status_helper="device/lenovo/kirby/tools/tb321fu_prime_m9053_normal_use_soak_status.sh"
post_soak_review_helper="device/lenovo/kirby/tools/tb321fu_prime_m9053_post_soak_review.sh"
post_soak_closeout_plan_helper="device/lenovo/kirby/tools/tb321fu_prime_m9053_post_soak_closeout_plan.sh"
prime_watch_helper="device/lenovo/kirby/tools/tb321fu_prime_m8952_crash_watch_collect.sh"
waitlist_helper="device/lenovo/kirby/tools/tb321fu_current_human_waitlist.sh"
m9088_flash_command="${m9088_artifact}/flash_after_m9069_completed_pass_command.sh"
m9088_postflash_runtime_check="${m9088_artifact}/postflash_runtime_check_command.sh"

for required in \
  "${repo_root}/${status_helper}" \
  "${repo_root}/${post_soak_review_helper}" \
  "${repo_root}/${post_soak_closeout_plan_helper}" \
  "${repo_root}/${prime_watch_helper}" \
  "${repo_root}/${waitlist_helper}" \
  "${m9088_flash_command}" \
  "${m9088_postflash_runtime_check}"; do
  [[ -x "${required}" ]] || {
    echo "missing executable: ${required}" >&2
    exit 2
  }
done

[[ -d "${soak_artifact}" ]] || {
  echo "missing soak artifact: ${soak_artifact}" >&2
  exit 2
}
[[ -d "${m9088_artifact}" ]] || {
  echo "missing M9.088 artifact: ${m9088_artifact}" >&2
  exit 2
}

summary="${output_dir}/summary.env"
readme="${output_dir}/M9069_TO_M9088_ORDER.md"

write_script() {
  local path="$1"
  shift
  cat >"${path}"
  chmod +x "${path}"
}

write_script "${output_dir}/00_require_m9069_completed_pass_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
out="${output_dir}/00_m9069_completed_pass_\$(date +%Y%m%d_%H%M%S)"
mkdir -p "\${out}"
"${status_helper}" \\
  --serial "${serial}" \\
  --artifact-dir "${soak_artifact}" \\
  --output "\${out}/status.env" \\
  --require-completed-pass
EOF

write_script "${output_dir}/01_post_soak_review_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
review_dir="${output_dir}/01_post_soak_review_\$(date +%Y%m%d_%H%M%S)"
set +e
"${post_soak_review_helper}" \\
  --serial "${serial}" \\
  --artifact-dir "${soak_artifact}" \\
  --packet-dir "${packet_dir}" \\
  --closure-audit "${closure_audit}" \\
  --output-dir "\${review_dir}"
rc="\$?"
set -e
classification="\$(awk -F= '\$1 == "classification" { print substr(\$0, length("classification") + 2); exit }' "\${review_dir}/summary.env" 2>/dev/null || true)"
case "\${rc}:\${classification}" in
  0:prime_m9053_post_soak_review_clear|10:prime_m9053_post_soak_review_completed_pass_gaps_pending)
    cat "\${review_dir}/summary.env"
    exit 0
    ;;
  *)
    [[ -f "\${review_dir}/summary.env" ]] && cat "\${review_dir}/summary.env"
    exit "\${rc}"
    ;;
esac
EOF

write_script "${output_dir}/02_freeze_m9069_artifact_manifest_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
freeze_dir="${output_dir}/02_m9069_freeze_\$(date +%Y%m%d_%H%M%S)"
mkdir -p "\${freeze_dir}"
"${status_helper}" \\
  --serial "${serial}" \\
  --artifact-dir "${soak_artifact}" \\
  --output "\${freeze_dir}/status_required_completed_pass.env" \\
  --require-completed-pass
{
  printf 'timestamp=%s\\n' "\$(date -Is)"
  printf 'classification=m9069_artifact_manifest_frozen\\n'
  printf 'soak_artifact=%s\\n' "${soak_artifact}"
  printf 'freeze_dir=%s\\n' "\${freeze_dir}"
  printf 'device_operation=none\\n'
  printf 'flash_operation=none\\n'
  printf 'reboot_operation=none\\n'
  printf 'packet_write=none\\n'
} >"\${freeze_dir}/summary.env"
{
  printf 'relative_path\\tsize_bytes\\tmtime\\tabsolute_path\\n'
  find "${soak_artifact}" -maxdepth 3 -type f \\
    -printf '%P\\t%s\\t%TY-%Tm-%TdT%TH:%TM:%TS\\t%p\\n' | sort
} >"\${freeze_dir}/file_inventory.tsv"
key_files=(
  "command.env"
  "RUNNING.env"
  "normal_use_soak_summary.env"
  "status_latest.env"
  "status_m9070.env"
  "prime_watch_m9053_normal_use/summary.env"
  "prime_watch_m9053_normal_use/timeline.tsv"
  "promotion_matrix_check_normal_use_partial/summary.env"
)
: >"\${freeze_dir}/key_file_sha256.txt"
for relative in "\${key_files[@]}"; do
  file="${soak_artifact}/\${relative}"
  if [[ -f "\${file}" ]]; then
    sha256sum "\${file}" >>"\${freeze_dir}/key_file_sha256.txt"
  else
    printf 'missing  %s\\n' "\${file}" >>"\${freeze_dir}/key_file_sha256.txt"
  fi
done
du -sh "${soak_artifact}" >"\${freeze_dir}/du.txt"
cat "\${freeze_dir}/summary.env"
EOF

write_script "${output_dir}/03_generate_prime_post_soak_closeout_plan_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${post_soak_closeout_plan_helper}" \\
  --output-dir "${output_dir}/03_prime_post_soak_closeout_plan_\$(date +%Y%m%d_%H%M%S)" \\
  --packet-dir "${packet_dir}" \\
  --session-dir "${session_dir}" \\
  --soak-artifact "${soak_artifact}" \\
  --closure-audit "${closure_audit}"
EOF

write_script "${output_dir}/04_flash_m9088_vendor_after_completed_pass_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
"${m9088_flash_command}"
EOF

write_script "${output_dir}/05_m9088_present_fence_runtime_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
"${m9088_postflash_runtime_check}"
EOF

write_script "${output_dir}/06_prime_m9088_playback_watch_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${prime_watch_helper}" \\
  --serial "${serial}" \\
  --expected-runtime m9053 \\
  --timeout-seconds 900 \\
  --interval-seconds 2 \\
  --exit-grace-seconds 3 \\
  --max-logcat-bytes 536870912 \\
  --logcat-mode prime-longrun \\
  --collect-on-timeout \\
  --artifact-dir "${output_dir}/06_prime_m9088_playback_watch_\$(date +%Y%m%d_%H%M%S)"
EOF

write_script "${output_dir}/07_human_waitlist_readonly_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${waitlist_helper}" --serial "${serial}"
EOF

cat >"${readme}" <<EOF
# M9.069 To M9.088 Transition Order

This artifact is a local command plan. Generating it did not use adb, fastboot,
app input, root toggles, reboot, flash, shutdown, closure-packet writes, Gate 7
writes, final audit execution, or slot-B Recovery.

## Execution Order

1. Run \`00_require_m9069_completed_pass_command.sh\`.
   It must return success and report
   \`prime_m9053_normal_use_soak_status_completed_pass\`. While the 24-hour soak
   is still running this is expected to stop with rc 10 before any state change.
2. Run \`01_post_soak_review_command.sh\`.
   This repeats the strict completed-pass gate and summarizes remaining Prime
   closure, packet, and promotion gaps.
3. Run \`02_freeze_m9069_artifact_manifest_command.sh\`.
   This freezes an inventory and key-file SHA-256 set for the completed M9.053
   Prime evidence before any runtime-affecting flash.
4. Run \`03_generate_prime_post_soak_closeout_plan_command.sh\`.
   This writes the packet-closeout command plan for reviewed human env import,
   guarded packet transfer, Gate 7, and final audit. It is still plan-only.
5. Run \`04_flash_m9088_vendor_after_completed_pass_command.sh\`.
   This is the first real device-mutating step. The wrapped M9.088 flash command
   begins by requiring M9.069 completed-pass, then flashes only slot-A vendor
   through the reviewed phase3 AVB lane and reboots.
6. Run \`05_m9088_present_fence_runtime_check_command.sh\`.
   Require the post-flash checker to confirm the TB321FU present-fence property,
   no reliable present timestamp path, stable boot/SF/composer/system_server
   identity, and no display/DRM fatal signals.
7. For Prime playback on M9.088, start
   \`06_prime_m9088_playback_watch_command.sh\` before human playback. It does
   not launch Prime or press keys; it records the next real protected playback
   observation under the transition artifact.
8. Use \`07_human_waitlist_readonly_command.sh\` for the current human-facing
   queue after the M9.088 runtime check.

## Paths

\`\`\`text
serial=${serial}
soak_artifact=${soak_artifact}
packet_dir=${packet_dir}
closure_audit=${closure_audit}
m9088_artifact=${m9088_artifact}
m9088_flash_command=${m9088_flash_command}
m9088_postflash_runtime_check=${m9088_postflash_runtime_check}
session_dir=${session_dir}
\`\`\`

## Safety Notes

Do not run step 04 while M9.069 is still running. The command is guarded, but
the intended operating model is: completed-pass, post-soak review, evidence
manifest freeze, then flash M9.088 and immediately observe it on-device.
Slot-B Recovery is not part of this plan.
EOF

cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=m9069_to_m9088_transition_plan_ready
output_dir=${output_dir}
serial=${serial}
soak_artifact=${soak_artifact}
packet_dir=${packet_dir}
closure_audit=${closure_audit}
m9088_artifact=${m9088_artifact}
session_dir=${session_dir}
require_m9069_completed_pass_command=${output_dir}/00_require_m9069_completed_pass_command.sh
post_soak_review_command=${output_dir}/01_post_soak_review_command.sh
freeze_m9069_artifact_manifest_command=${output_dir}/02_freeze_m9069_artifact_manifest_command.sh
prime_post_soak_closeout_plan_command=${output_dir}/03_generate_prime_post_soak_closeout_plan_command.sh
flash_m9088_vendor_after_completed_pass_command=${output_dir}/04_flash_m9088_vendor_after_completed_pass_command.sh
m9088_present_fence_runtime_check_command=${output_dir}/05_m9088_present_fence_runtime_check_command.sh
prime_m9088_playback_watch_command=${output_dir}/06_prime_m9088_playback_watch_command.sh
human_waitlist_readonly_command=${output_dir}/07_human_waitlist_readonly_command.sh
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
gate7_write=none
final_audit_operation=none
slot_b_recovery_change=none
first_device_mutating_step=04_flash_m9088_vendor_after_completed_pass_command.sh
first_device_mutating_step_guard=m9069_completed_pass_required
EOF

find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z |
  xargs -0 sha256sum >"${output_dir}/sha256.txt"

cat "${summary}"
