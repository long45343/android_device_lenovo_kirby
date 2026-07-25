#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9053_post_soak_closeout_plan.sh [options]

Options:
  --output-dir DIR       write command plan to DIR.
  --packet-dir DIR       closure packet dir.
  --session-dir DIR      Prime observation session dir.
  --soak-artifact DIR    Prime normal-use soak artifact.
  --closure-audit DIR    latest closure audit dir for post-soak review context.
  -h, --help

Generate a host-side command plan for the Prime M9.053 post-soak closeout path:
strict post-soak review, reviewed human observation env import, packet transfer,
Gate 7 generation, and final closure audit. This helper only writes local plan
files. It does not use adb, fastboot, launch apps, press keys, toggle root,
reboot, flash, clear logcat, change properties, write closure-packet evidence,
generate Gate 7 evidence, or run the final audit.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8978_20260714_062800"
session_dir="/mnt/ssd2/tb321fu_image_backups/m9027_prime_m9010_observation_session_20260717_224001"
soak_artifact="/mnt/ssd2/tb321fu_image_backups/m9069_prime_m9053_normal_use_24h_soak_retry_20260718_050610"
closure_audit="/mnt/ssd2/tb321fu_image_backups/post_source_gki_hardening_closure_audit_m9013_current_packet_20260717_210156"
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --session-dir)
      session_dir="${2:?missing value for --session-dir}"
      shift 2
      ;;
    --soak-artifact)
      soak_artifact="${2:?missing value for --soak-artifact}"
      shift 2
      ;;
    --closure-audit)
      closure_audit="${2:?missing value for --closure-audit}"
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
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9077_prime_m9053_post_soak_closeout_plan_$(date +%Y%m%d_%H%M%S)"
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
mkdir -p "${output_dir}"

post_soak_review="device/lenovo/kirby/tools/tb321fu_prime_m9053_post_soak_review.sh"
prime_transfer="device/lenovo/kirby/tools/tb321fu_prime_retest_transfer.sh"
pre_gate7_check="device/lenovo/kirby/tools/tb321fu_pre_gate7_packet_evidence_check.sh"
gate7_command="${packet_dir}/gate7_from_packet_command.sh"
closure_audit_command="${packet_dir}/closure_audit_command.sh"
prime_evidence_check_command="${packet_dir}/prime_evidence_check_command.sh"
closure_packet_evidence_check_command="${packet_dir}/closure_packet_evidence_check_command.sh"
gate7_evidence_check_command="${packet_dir}/gate7_evidence_check_command.sh"
prompt_command="${session_dir}/prompt_observation_command.sh"
answer_review_command="${session_dir}/answer_sheet_review_command.sh"
import_dry_run_command="${session_dir}/import_dry_run_command.sh"
session_review_command="${session_dir}/session_review_command.sh"
transfer_write_command="${session_dir}/transfer_write_command.sh"

summary="${output_dir}/summary.env"
readme="${output_dir}/POST_SOAK_CLOSEOUT_ORDER.md"

write_script() {
  local path="$1"
  shift
  cat >"${path}"
  chmod +x "${path}"
}

write_script "${output_dir}/01_post_soak_review_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${post_soak_review}" \\
  --artifact-dir "${soak_artifact}" \\
  --packet-dir "${packet_dir}" \\
  --closure-audit "${closure_audit}" \\
  --output-dir "${output_dir}/01_post_soak_review_\$(date +%Y%m%d_%H%M%S)"
EOF

write_script "${output_dir}/02_prompt_prime_observation_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${prompt_command}"
EOF

write_script "${output_dir}/03_answer_sheet_review_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${answer_review_command}"
EOF

write_script "${output_dir}/04_import_prime_envs_dry_run_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${import_dry_run_command}"
EOF

write_script "${output_dir}/05_prime_session_review_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${session_review_command}"
EOF

write_script "${output_dir}/06_prime_transfer_dry_run_direct_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${prime_transfer}" \\
  --packet-dir "${packet_dir}" \\
  --streaming "${session_dir}/imported_envs/prime_streaming/human_playback_result.env" \\
  --downloaded "${session_dir}/imported_envs/prime_downloaded/human_playback_result.env"
EOF

write_script "${output_dir}/07_prime_transfer_write_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${transfer_write_command}"
EOF

write_script "${output_dir}/08_prime_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${prime_evidence_check_command}" "${packet_dir}"
EOF

write_script "${output_dir}/09_pre_gate7_packet_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${pre_gate7_check}" \\
  --packet-dir "${packet_dir}" \\
  --output-dir "${output_dir}/09_pre_gate7_packet_evidence_check_\$(date +%Y%m%d_%H%M%S)"
EOF

write_script "${output_dir}/10_gate7_from_packet_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${gate7_command}" "${packet_dir}" "${packet_dir}/gate7/final_gate7_result.env"
EOF

write_script "${output_dir}/11_gate7_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${gate7_evidence_check_command}" "${packet_dir}"
EOF

write_script "${output_dir}/12_closure_packet_evidence_check_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${closure_packet_evidence_check_command}" "${packet_dir}"
EOF

write_script "${output_dir}/13_closure_audit_command.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
cd "${repo_root}"
"${closure_audit_command}"
EOF

cat >"${readme}" <<EOF
# Prime M9.053 Post-Soak Closeout Order

This is an execution plan only. The plan files are local shell wrappers around
existing reviewed helpers. This plan did not run adb, fastboot, packet transfer,
Gate 7 generation, or closure audit when generated.

## Order

1. Run \`01_post_soak_review_command.sh\`.
   It must pass the strict completed 24-hour soak gate before any Prime
   closeout evidence should move forward.
2. Run \`02_prompt_prime_observation_command.sh\` only after the required
   physical streaming and downloaded/new-download observations are reviewed.
3. Run \`03_answer_sheet_review_command.sh\` and require ready.
4. Run \`04_import_prime_envs_dry_run_command.sh\` to generate imported Prime
   envs and dry-run packet transfer.
5. Run \`05_prime_session_review_command.sh\` and require ready.
6. Run \`06_prime_transfer_dry_run_direct_command.sh\` if a direct dry-run of
   the imported envs is desired.
7. Run \`07_prime_transfer_write_command.sh\` only with
   \`I_REVIEWED_M9010_PRIME_IMPORT=yes\` after reviewing the dry-run artifacts.
8. Run \`08_prime_evidence_check_command.sh\`; it must pass.
9. Run \`09_pre_gate7_packet_evidence_check_command.sh\`; it must pass with
   Gate 7 as the only pending gate and no packet-evidence warnings before
   generating Gate 7.
10. Run \`10_gate7_from_packet_command.sh\` only after the Prime packet evidence
    check and all other packet gates are pass-ready. It requires explicit
    \`GATE7_*_DETAIL\` environment variables.
11. Run \`11_gate7_evidence_check_command.sh\`; it must pass.
12. Run \`12_closure_packet_evidence_check_command.sh\`; the full packet must
    pass after Gate 7 is generated.
13. Run \`13_closure_audit_command.sh\` after Gate 7 and full packet evidence
    checks pass.

## Key Paths

\`\`\`text
packet_dir=${packet_dir}
session_dir=${session_dir}
soak_artifact=${soak_artifact}
closure_audit_context=${closure_audit}
post_soak_review=${post_soak_review}
prime_transfer=${prime_transfer}
prime_evidence_check_command=${prime_evidence_check_command}
pre_gate7_check=${pre_gate7_check}
closure_packet_evidence_check_command=${closure_packet_evidence_check_command}
gate7_command=${gate7_command}
gate7_evidence_check_command=${gate7_evidence_check_command}
closure_audit_command=${closure_audit_command}
\`\`\`

## Safety

Do not run transfer write, Gate 7 generation, or final audit as a substitute for
missing human Prime fields or unresolved packet-evidence warnings. The expected
sequence is strict 24-hour pass, reviewed physical Prime fields, dry-run
import/transfer, guarded write, Prime and packet evidence checks, Gate 7
generation/check, then final audit.
EOF

cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=prime_m9053_post_soak_closeout_plan_ready
output_dir=${output_dir}
packet_dir=${packet_dir}
session_dir=${session_dir}
soak_artifact=${soak_artifact}
closure_audit_context=${closure_audit}
post_soak_review_command=${output_dir}/01_post_soak_review_command.sh
prompt_prime_observation_command=${output_dir}/02_prompt_prime_observation_command.sh
answer_sheet_review_command=${output_dir}/03_answer_sheet_review_command.sh
import_prime_envs_dry_run_command=${output_dir}/04_import_prime_envs_dry_run_command.sh
prime_session_review_command=${output_dir}/05_prime_session_review_command.sh
prime_transfer_dry_run_direct_command=${output_dir}/06_prime_transfer_dry_run_direct_command.sh
prime_transfer_write_command=${output_dir}/07_prime_transfer_write_command.sh
prime_evidence_check_command=${output_dir}/08_prime_evidence_check_command.sh
pre_gate7_packet_evidence_check_command=${output_dir}/09_pre_gate7_packet_evidence_check_command.sh
gate7_from_packet_command=${output_dir}/10_gate7_from_packet_command.sh
gate7_evidence_check_command=${output_dir}/11_gate7_evidence_check_command.sh
closure_packet_evidence_check_command=${output_dir}/12_closure_packet_evidence_check_command.sh
closure_audit_command=${output_dir}/13_closure_audit_command.sh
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
EOF

find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z |
  xargs -0 sha256sum >"${output_dir}/sha256.txt"

cat "${summary}"
