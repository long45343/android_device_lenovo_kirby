#!/usr/bin/env bash
set -euo pipefail

artifact_dir=""
pipeline_artifact=""
human_spot_check_artifact=""
promotion_record_artifact=""
gate7_all_pass_audit=""
notes=""

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_review_packet.sh [options]

Options:
  --artifact-dir DIR                 Output review packet directory.
  --pipeline-artifact DIR            Source-GKI validation pipeline artifact.
  --human-spot-check-artifact DIR    Gate 7 human spot-check artifact.
  --promotion-record-artifact DIR    Source-GKI promotion-record artifact.
  --gate7-all-pass-audit PATH        Optional final-hardening Gate 7 all-pass
                                     audit output.
  --notes TEXT                       Free-form operator note.
  -h, --help                         Show this help.

This creates an offline external-review packet for source-GKI validation and
promotion decisions. It does not run Claude, adb, fastboot, builds, flashes,
reboots, dry-runs, or mutate the device.
EOF
}

while (($#)); do
  case "$1" in
    --artifact-dir)
      artifact_dir="$2"
      shift 2
      ;;
    --pipeline-artifact)
      pipeline_artifact="$2"
      shift 2
      ;;
    --human-spot-check-artifact)
      human_spot_check_artifact="$2"
      shift 2
      ;;
    --promotion-record-artifact)
      promotion_record_artifact="$2"
      shift 2
      ;;
    --gate7-all-pass-audit)
      gate7_all_pass_audit="$2"
      shift 2
      ;;
    --notes)
      notes="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/source_gki_review_packet_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$artifact_dir"

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'pipeline_artifact=%s\n' "${pipeline_artifact:-}"
  printf 'human_spot_check_artifact=%s\n' "${human_spot_check_artifact:-}"
  printf 'promotion_record_artifact=%s\n' "${promotion_record_artifact:-}"
  printf 'gate7_all_pass_audit=%s\n' "${gate7_all_pass_audit:-}"
  printf 'notes=%s\n' "$notes"
} > "$artifact_dir/review_scope.env"

{
  printf '# TB321FU source-GKI validation/promotion external review request\n\n'
  printf 'This is a read-only advisory review request. Do not edit files, operate the device, run adb/fastboot, build, flash, reboot, wipe data, change metadata, or touch slot-B Recovery.\n\n'
  printf '## Objective\n\n'
  printf 'Review whether the source-GKI validation and promotion evidence is sufficient to treat the source-built GKI Image as the active kernel baseline for continued hardening.\n\n'
  printf '## Evidence paths\n\n'
  printf '- Pipeline artifact: `%s`\n' "${pipeline_artifact:-not supplied}"
  printf '- Human spot-check artifact: `%s`\n' "${human_spot_check_artifact:-not supplied}"
  printf '- Promotion-record artifact: `%s`\n' "${promotion_record_artifact:-not supplied}"
  printf '- Gate 7 all-pass audit: `%s`\n' "${gate7_all_pass_audit:-not supplied}"
  printf '- Runbook: `device/lenovo/kirby/documents/20260713_m8.565_source_gki_validation_runbook.md`\n'
  printf '- Acceptance checklist: `device/lenovo/kirby/documents/20260713_m8.553_source_gki_acceptance_checklist.md`\n'
  printf '- Feature/hardening checkpoint: `device/lenovo/kirby/documents/20260713_m8.566_current_feature_hardening_checkpoint.md`\n'
  printf '- Kernel migration note: `kernel_sourcecode_migration.md`\n\n'
  printf '## Review questions\n\n'
  printf '1. Does the source-GKI validation artifact satisfy Gate 1 through Gate 6 without relying on weak or indirect evidence?\n'
  printf '2. Does Gate 7 explicitly record every human-facing regression boundary without silently treating Prime Video or DRM Info as fixed?\n'
  printf '3. Does the flash scope remain limited to `boot_a` and `vbmeta_a`, preserving DTB/DTBO, init_boot, vendor_boot, vbmeta_system, logical partitions, userdata, metadata, and slot-B Recovery?\n'
  printf '4. Is rollback metadata sufficient for the boot/vbmeta-only lane?\n'
  printf '5. Is the source-GKI promotion record present, tied to a promotable acceptance audit, and free of contradictions?\n'
  printf '6. If a Gate 7 all-pass audit is supplied, does it support final hardening readiness rather than only baseline promotion?\n'
  printf '7. Are there any reasons to keep source-GKI as a candidate rather than promoting it as the hardening baseline?\n\n'
  printf '## Non-goals and known open items\n\n'
  printf '- Prime Video protected playback remains blocked unless separately confirmed fixed.\n'
  printf '- DRM Info remains DRM/Widevine hardening pending unless separately confirmed fixed.\n'
  printf '- Vendor module source migration is not part of this lane.\n'
  printf '- DTS/DTBO source migration is not part of this lane.\n'
  printf '- GKI uprev is not part of this lane.\n\n'
  printf '## Operator notes\n\n'
  printf '%s\n' "${notes:-none}"
} > "$artifact_dir/review_request.md"

cat > "$artifact_dir/claude_prompt.md" <<EOF
Please perform a read-only advisory review of the TB321FU source-GKI validation
and promotion evidence.

Rules:

- Do not edit files.
- Do not operate the device.
- Do not run adb, fastboot, builds, flashes, reboots, dry-runs, wipes, or
  metadata operations.
- Treat Prime Video protected playback as blocked unless the supplied evidence
  independently proves it fixed.
- Treat DRM Info as hardening pending unless the supplied evidence independently
  proves it fixed.
- Focus on boot/vbmeta-only flash scope, rollback metadata, acceptance gates,
  Gate 7 human-facing regression coverage, and promotion-record consistency.

Primary review request:

\`\`\`text
$artifact_dir/review_request.md
\`\`\`

Evidence index:

\`\`\`text
$artifact_dir/evidence_index.txt
\`\`\`

Return findings first, ordered by severity. If there are no findings, state that
explicitly and list residual risks or missing evidence.
EOF

cat > "$artifact_dir/claude_send_instructions.txt" <<EOF
Use the existing reviewer helper only if external review is explicitly requested:

device/lenovo/kirby/tools/claude_tmux_reviewer.sh start
device/lenovo/kirby/tools/claude_tmux_reviewer.sh send "\$(cat "$artifact_dir/claude_prompt.md")"
device/lenovo/kirby/tools/claude_tmux_reviewer.sh capture

The reviewer helper defaults to Claude Fable5
(`CLAUDE_TMUX_SESSION=tb321fu_claude_fable5_reviewer`,
`CLAUDE_MODEL=claude-fable-5`).
Do not let Claude edit files or operate the device.
EOF

{
  for path in \
    "$pipeline_artifact/summary.txt" \
    "$pipeline_artifact/failure_summary.txt" \
    "$pipeline_artifact/readiness_check.txt" \
    "$pipeline_artifact/source_gki_contract_check.txt" \
    "$pipeline_artifact/acceptance_audit.txt" \
    "$pipeline_artifact/promotion_record.stdout" \
    "$pipeline_artifact/promotion_record.stderr" \
    "$human_spot_check_artifact/classification.txt" \
    "$human_spot_check_artifact/human_spot_checks.env" \
    "$promotion_record_artifact/summary.txt" \
    "$promotion_record_artifact/promotion.env" \
    "$promotion_record_artifact/promotion.md" \
    "$promotion_record_artifact/evidence_manifest.sha256" \
    "$gate7_all_pass_audit"; do
    if [[ -f "$path" ]]; then
      printf '%s\n' "$path"
    fi
  done
} > "$artifact_dir/evidence_index.txt"

{
  printf 'classification=source_gki_review_packet_created\n'
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'review_request=%s\n' "$artifact_dir/review_request.md"
  printf 'claude_prompt=%s\n' "$artifact_dir/claude_prompt.md"
  printf 'claude_send_instructions=%s\n' "$artifact_dir/claude_send_instructions.txt"
  printf 'evidence_index=%s\n' "$artifact_dir/evidence_index.txt"
} > "$artifact_dir/summary.txt"

cat "$artifact_dir/summary.txt"
