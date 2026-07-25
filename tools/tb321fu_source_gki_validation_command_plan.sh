#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
artifact_dir=""
pipeline_artifact_placeholder="<pipeline-artifact>"
human_spot_check_artifact_placeholder="<human-spot-check-artifact>"
build_artifact=""
jobs=""
serial="${TB321FU_SERIAL:-HA2C5K1V}"
notes=""
require_gate7_all_pass=0

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_validation_command_plan.sh [options]

Options:
  --artifact-dir DIR       Output command-plan directory.
  --build-artifact DIR     Existing source-GKI build artifact to reuse.
  --pipeline-artifact DIR  Known pipeline artifact for phase-2 commands.
  --human-spot-check-artifact DIR
                           Known Gate 7 human spot-check artifact for phase-2.
  --serial SERIAL          Device serial for generated commands.
  -j N                     Build job count for phase-1 fresh build.
  --require-gate7-all-pass Add strict Gate 7 all-pass enforcement to the
                           generated Phase 2 promotion-record command.
  --notes TEXT             Free-form operator note.
  -h, --help               Show this help.

This is an offline command-plan generator. It writes command files but does not
run adb, fastboot, builds, flashes, reboots, dry-runs, Claude, or mutate the
device.
EOF
}

while (($#)); do
  case "$1" in
    --artifact-dir)
      artifact_dir="$2"
      shift 2
      ;;
    --build-artifact)
      build_artifact="$2"
      shift 2
      ;;
    --pipeline-artifact)
      pipeline_artifact_placeholder="$2"
      shift 2
      ;;
    --human-spot-check-artifact)
      human_spot_check_artifact_placeholder="$2"
      shift 2
      ;;
    --serial)
      serial="$2"
      shift 2
      ;;
    -j)
      jobs="$2"
      shift 2
      ;;
    --require-gate7-all-pass)
      require_gate7_all_pass=1
      shift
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

if [[ -n "$jobs" ]] && ! [[ "$jobs" =~ ^[0-9]+$ ]]; then
  echo "-j expects a positive integer" >&2
  exit 2
fi

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/source_gki_validation_command_plan_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$artifact_dir"

if [[ "$pipeline_artifact_placeholder" == "<pipeline-artifact>" ]]; then
  pipeline_artifact_placeholder="$artifact_dir/phase1_pipeline"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'repo_root=%s\n' "$repo_root"
  printf 'serial=%s\n' "$serial"
  printf 'build_artifact=%s\n' "${build_artifact:-}"
  printf 'pipeline_artifact=%s\n' "$pipeline_artifact_placeholder"
  printf 'human_spot_check_artifact=%s\n' "$human_spot_check_artifact_placeholder"
  printf 'jobs=%s\n' "${jobs:-}"
  printf 'require_gate7_all_pass=%s\n' "$require_gate7_all_pass"
  printf 'notes=%s\n' "$notes"
} > "$artifact_dir/command_plan.env"

phase1_args=(--artifact-dir "$pipeline_artifact_placeholder" --allow-readiness-check --allow-flash --confirm-flash --allow-post-flash-watch --allow-reboot-soak --allow-component-sanity --allow-acceptance-audit --serial "$serial")
if [[ -n "$build_artifact" ]]; then
  phase1_args=(--artifact-dir "$pipeline_artifact_placeholder" --allow-readiness-check --build-artifact "$build_artifact" --allow-flash --confirm-flash --allow-post-flash-watch --allow-reboot-soak --allow-component-sanity --allow-acceptance-audit --serial "$serial")
else
  phase1_args=(--artifact-dir "$pipeline_artifact_placeholder" --allow-readiness-check --allow-build --allow-flash --confirm-flash --allow-post-flash-watch --allow-reboot-soak --allow-component-sanity --allow-acceptance-audit --serial "$serial")
  if [[ -n "$jobs" ]]; then
    phase1_args+=(-j "$jobs")
  fi
fi

{
  printf '#!/usr/bin/env bash\n'
  printf 'set -euo pipefail\n\n'
  printf 'cd %q\n\n' "$repo_root"
  printf 'phase_summary=%q\n' "$artifact_dir/phase1_runtime_validation.summary.txt"
  printf 'trap '\''code=$?; if (( code == 0 )); then result=pass; else result=fail; fi; { printf "classification=source_gki_phase1_runtime_validation_%s\\n" "$result"; printf "exit_code=%s\\n" "$code"; printf "pipeline_artifact=%s\\n" %q; } > "$phase_summary"; exit "$code"'\'' EXIT\n\n' "$pipeline_artifact_placeholder"
  printf '# Phase 1: runtime validation without promotion.\n'
  printf '# Gate 7 human checks are expected to remain pending until the device is validated by a human after this run.\n'
  printf 'device/lenovo/kirby/tools/tb321fu_source_gki_validation_pipeline.sh'
  for arg in "${phase1_args[@]}"; do
    printf ' \\\n  %q' "$arg"
  done
  printf '\n'
} > "$artifact_dir/phase1_runtime_validation.sh"
chmod +x "$artifact_dir/phase1_runtime_validation.sh"

cat > "$artifact_dir/phase2_human_and_promotion.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

cd "$repo_root"

phase_summary="$artifact_dir/phase2_human_and_promotion.summary.txt"
trap 'code=\$?; if (( code == 0 )); then result=pass; else result=fail; fi; { printf "classification=source_gki_phase2_human_and_promotion_%s\n" "\$result"; printf "exit_code=%s\n" "\$code"; printf "pipeline_artifact=%s\n" "\${pipeline_artifact:-}"; } > "\$phase_summary"; exit "\$code"' EXIT

pipeline_artifact="${pipeline_artifact_placeholder}"
human_spot_check_artifact="${human_spot_check_artifact_placeholder}"
build_artifact="${build_artifact}"
if [[ "\$human_spot_check_artifact" == "<human-spot-check-artifact>" ]]; then
  human_spot_check_artifact="\$pipeline_artifact/human_spot_checks"
fi
human_spot_check_request_artifact="\$pipeline_artifact/human_spot_check_request"
promotion_record_artifact="\$pipeline_artifact/promotion_record"
promotion_args=(--pipeline-artifact "\$pipeline_artifact" --acceptance-audit "\$pipeline_artifact/acceptance_audit_after_human.txt" --artifact-dir "\$promotion_record_artifact" --notes "Source-GKI accepted as active kernel hardening baseline after Gate 1-7 evidence.")
if (( $require_gate7_all_pass )); then
  promotion_args+=(--require-gate7-all-pass)
fi

# Phase 2a: create a human Gate 7 request after source-GKI runtime validation.
device/lenovo/kirby/tools/tb321fu_source_gki_human_spot_check_request.sh \\
  --artifact-dir "\$human_spot_check_request_artifact" \\
  --pipeline-artifact "\$pipeline_artifact"

if [[ "\${CONFIRM_GATE7_STATUSES:-0}" != "1" ]]; then
  cat >&2 <<'MSG'
Refusing to continue before Gate 7 statuses are explicitly reviewed.
Edit the pass/pending/blocked/fail values below, then rerun with:

  CONFIRM_GATE7_STATUSES=1 <this-script>

MSG
  exit 2
fi

# Phase 2b: after human checks are complete, create the human spot-check report.
# Replace statuses below with observed pass/pending/blocked/fail values.
device/lenovo/kirby/tools/tb321fu_source_gki_human_spot_check_report.sh \\
  --artifact-dir "\$human_spot_check_artifact" \\
  --camera pending \\
  --speaker pending \\
  --bluetooth pending \\
  --usb pending \\
  --folio pending \\
  --location pending \\
  --google-play pending \\
  --prime-video blocked \\
  --drminfo pending \\
  --notes "Post-source-GKI Gate 7 spot checks."

if [[ ! -f "\$human_spot_check_artifact/classification.txt" ||
      ! -f "\$human_spot_check_artifact/human_spot_checks.env" ]]; then
  echo "Gate 7 report artifact is incomplete: \$human_spot_check_artifact" >&2
  exit 1
fi

echo "Gate 7 report classification:" >&2
cat "\$human_spot_check_artifact/classification.txt" >&2
echo "Gate 7 report statuses:" >&2
cat "\$human_spot_check_artifact/human_spot_checks.env" >&2

# Phase 2c: rerun offline acceptance with the Gate 7 report.
acceptance_args=(--pipeline-artifact "\$pipeline_artifact" --human-spot-check-artifact "\$human_spot_check_artifact")
if [[ -n "\$build_artifact" ]]; then
  acceptance_args+=(--build-artifact "\$build_artifact")
fi
acceptance_exit_code=0
if device/lenovo/kirby/tools/tb321fu_source_gki_acceptance_audit.sh "\${acceptance_args[@]}" \\
    > "\$pipeline_artifact/acceptance_audit_after_human.txt"; then
  acceptance_exit_code=0
else
  acceptance_exit_code=\$?
fi

acceptance_classification="\$(
  sed -n 's/^classification=//p' "\$pipeline_artifact/acceptance_audit_after_human.txt" | tail -1
)"
if (( acceptance_exit_code != 0 )) || [[ "\$acceptance_classification" != "source_gki_acceptance_promotable" ]]; then
  echo "Refusing promotion: acceptance rerun exit code is \$acceptance_exit_code and classification is '\$acceptance_classification'" >&2
  echo "Inspect \$pipeline_artifact/acceptance_audit_after_human.txt before retrying." >&2
  exit 1
fi

# Phase 2d: create promotion record only if the acceptance audit is promotable.
device/lenovo/kirby/tools/tb321fu_source_gki_promotion_record.sh "\${promotion_args[@]}"
EOF
chmod +x "$artifact_dir/phase2_human_and_promotion.sh"

cat > "$artifact_dir/gate7_all_pass_audit.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

cd "$repo_root"

phase_summary="$artifact_dir/gate7_all_pass_audit.summary.txt"
trap 'code=\$?; if (( code == 0 )); then result=pass; else result=fail; fi; { printf "classification=source_gki_gate7_all_pass_audit_script_%s\n" "\$result"; printf "exit_code=%s\n" "\$code"; printf "pipeline_artifact=%s\n" "\${pipeline_artifact:-}"; } > "\$phase_summary"; exit "\$code"' EXIT

pipeline_artifact="${pipeline_artifact_placeholder}"
human_spot_check_artifact="${human_spot_check_artifact_placeholder}"
if [[ "\$human_spot_check_artifact" == "<human-spot-check-artifact>" ]]; then
  human_spot_check_artifact="\$pipeline_artifact/human_spot_checks"
fi
gate7_all_pass_audit="\$pipeline_artifact/gate7_all_pass_audit.txt"

audit_exit_code=0
if device/lenovo/kirby/tools/tb321fu_source_gki_gate7_all_pass_audit.sh \\
    --human-spot-check-artifact "\$human_spot_check_artifact" \\
    > "\$gate7_all_pass_audit"; then
  audit_exit_code=0
else
  audit_exit_code=\$?
fi

cat "\$gate7_all_pass_audit"
exit "\$audit_exit_code"
EOF
chmod +x "$artifact_dir/gate7_all_pass_audit.sh"

cat > "$artifact_dir/review_packet_after_promotion.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

cd "$repo_root"

phase_summary="$artifact_dir/review_packet_after_promotion.summary.txt"
trap 'code=\$?; if (( code == 0 )); then result=pass; else result=fail; fi; { printf "classification=source_gki_review_packet_after_promotion_%s\n" "\$result"; printf "exit_code=%s\n" "\$code"; printf "pipeline_artifact=%s\n" "\${pipeline_artifact:-}"; } > "\$phase_summary"; exit "\$code"' EXIT

pipeline_artifact="${pipeline_artifact_placeholder}"
human_spot_check_artifact="${human_spot_check_artifact_placeholder}"
if [[ "\$human_spot_check_artifact" == "<human-spot-check-artifact>" ]]; then
  human_spot_check_artifact="\$pipeline_artifact/human_spot_checks"
fi
promotion_record_artifact="\$pipeline_artifact/promotion_record"
review_packet_artifact="\$pipeline_artifact/review_packet"
gate7_all_pass_audit="\$pipeline_artifact/gate7_all_pass_audit.txt"

review_args=(--artifact-dir "\$review_packet_artifact" --pipeline-artifact "\$pipeline_artifact" --human-spot-check-artifact "\$human_spot_check_artifact" --promotion-record-artifact "\$promotion_record_artifact")
if [[ -f "\$gate7_all_pass_audit" ]]; then
  review_args+=(--gate7-all-pass-audit "\$gate7_all_pass_audit")
fi

device/lenovo/kirby/tools/tb321fu_source_gki_review_packet.sh "\${review_args[@]}"
EOF
chmod +x "$artifact_dir/review_packet_after_promotion.sh"

{
  printf '# TB321FU source-GKI validation command plan\n\n'
  printf 'This artifact separates source-GKI validation into two phases because Gate 7 human checks normally require a device booted into the source-GKI candidate.\n\n'
  printf 'Pipeline artifact: `%s`\n\n' "$pipeline_artifact_placeholder"
  printf 'Require Gate 7 all-pass: `%s`\n\n' "$require_gate7_all_pass"
  printf '## Phase 1\n\n'
  printf 'Run `phase1_runtime_validation.sh` to build/reuse, flash, watch first boot, run reboot soak, component sanity, and acceptance audit. Promotion is intentionally omitted.\n\n'
  printf '## Phase 2\n\n'
  printf 'After the human completes Gate 7 checks on the source-GKI runtime, adapt `phase2_human_and_promotion.sh` to create the human spot-check report, rerun acceptance audit with Gate 7 evidence, and create the promotion record only if acceptance is promotable. The generated Phase 2 script refuses to proceed past request generation unless rerun with `CONFIRM_GATE7_STATUSES=1` after status review, and it refuses to call the promotion-record tool unless the acceptance rerun is `source_gki_acceptance_promotable`.\n\n'
  printf '## Final hardening Gate 7 audit\n\n'
  printf 'Use `gate7_all_pass_audit.sh` after Phase 2 if final all-human-facing-item hardening readiness is being evaluated. Its output path is `%s/gate7_all_pass_audit.txt`; baseline promotion does not require this audit to pass.\n\n' "$pipeline_artifact_placeholder"
  printf '## Review\n\n'
  printf 'Use `review_packet_after_promotion.sh` after a promotion-record artifact exists and external review is requested. By default the promotion record is `%s/promotion_record` and the review packet is `%s/review_packet`. If `%s/gate7_all_pass_audit.txt` exists, the review packet command attaches it as optional final-hardening evidence.\n\n' "$pipeline_artifact_placeholder" "$pipeline_artifact_placeholder" "$pipeline_artifact_placeholder"
  printf '## Script summaries\n\n'
  printf 'Each generated executable writes a sibling `*.summary.txt` file with pass/fail classification and exit code when it exits.\n\n'
  printf '## Notes\n\n'
  printf '%s\n' "${notes:-none}"
} > "$artifact_dir/README.md"

{
  printf 'classification=source_gki_validation_command_plan_created\n'
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'phase1=%s\n' "$artifact_dir/phase1_runtime_validation.sh"
  printf 'phase2=%s\n' "$artifact_dir/phase2_human_and_promotion.sh"
  printf 'gate7_all_pass_audit=%s\n' "$artifact_dir/gate7_all_pass_audit.sh"
  printf 'review=%s\n' "$artifact_dir/review_packet_after_promotion.sh"
} > "$artifact_dir/summary.txt"

cat "$artifact_dir/summary.txt"
