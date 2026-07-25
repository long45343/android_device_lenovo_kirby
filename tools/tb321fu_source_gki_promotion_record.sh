#!/usr/bin/env bash
set -euo pipefail

pipeline_artifact=""
acceptance_audit=""
artifact_dir=""
baseline_name="source-GKI hardening baseline"
notes=""
require_gate7_all_pass=0

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_promotion_record.sh [options]

Required:
  --pipeline-artifact DIR   Source-GKI validation pipeline artifact.

Options:
  --acceptance-audit PATH   Acceptance audit output.
                            Default: <pipeline-artifact>/acceptance_audit.txt.
  --artifact-dir DIR        Output promotion record artifact directory.
  --baseline-name TEXT      Promotion label. Default: source-GKI hardening baseline.
  --notes TEXT              Free-form operator note.
  --require-gate7-all-pass  Refuse promotion unless Gate 7 has no pending or
                            blocked items when Gate 7 count metadata is present.
  -h, --help                Show this help.

This is an offline promotion-record generator. It refuses to create a promotion
record unless the acceptance audit proves source_gki_acceptance_promotable. It
does not run adb, fastboot, builds, flashes, reboots, or mutate the device.
EOF
}

while (($#)); do
  case "$1" in
    --pipeline-artifact)
      pipeline_artifact="$2"
      shift 2
      ;;
    --acceptance-audit)
      acceptance_audit="$2"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="$2"
      shift 2
      ;;
    --baseline-name)
      baseline_name="$2"
      shift 2
      ;;
    --notes)
      notes="$2"
      shift 2
      ;;
    --require-gate7-all-pass)
      require_gate7_all_pass=1
      shift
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

if [[ -z "$pipeline_artifact" ]]; then
  echo "--pipeline-artifact is required" >&2
  usage >&2
  exit 2
fi

if [[ ! -d "$pipeline_artifact" ]]; then
  echo "missing pipeline artifact directory: $pipeline_artifact" >&2
  exit 2
fi
pipeline_artifact="$(cd "$pipeline_artifact" && pwd)"

if [[ -z "$acceptance_audit" ]]; then
  acceptance_audit="$pipeline_artifact/acceptance_audit.txt"
fi
if [[ ! -f "$acceptance_audit" ]]; then
  echo "missing acceptance audit output: $acceptance_audit" >&2
  exit 2
fi
acceptance_audit="$(cd "$(dirname "$acceptance_audit")" && pwd)/$(basename "$acceptance_audit")"

classification="$(sed -n 's/^classification=//p' "$acceptance_audit" | tail -1)"
summary_failures="$(sed -n 's/^summary_failures=//p' "$acceptance_audit" | tail -1)"
summary_pending="$(sed -n 's/^summary_pending=//p' "$acceptance_audit" | tail -1)"

if [[ "$classification" != "source_gki_acceptance_promotable" ]]; then
  echo "refusing promotion record: acceptance classification is '${classification:-missing}', expected source_gki_acceptance_promotable" >&2
  exit 1
fi

if [[ "$summary_failures" != "0" || "$summary_pending" != "0" ]]; then
  echo "refusing promotion record: summary_failures=${summary_failures:-missing} summary_pending=${summary_pending:-missing}" >&2
  exit 1
fi

required_gates=(
  gate_contract_preflight
  gate_wrapper_build
  gate_controlled_flash
  gate_post_flash_watch
  gate_reboot_soak
  gate_component_sanity
  gate_human_spot_checks
)

for gate in "${required_gates[@]}"; do
  if ! grep -Eq "^${gate}=pass( |$)" "$acceptance_audit"; then
    echo "refusing promotion record: missing pass evidence for $gate" >&2
    exit 1
  fi
done

if [[ -f "$pipeline_artifact/summary.txt" ]]; then
  pipeline_audit_classification="$(
    sed -n 's/^acceptance_audit_classification=//p' "$pipeline_artifact/summary.txt" | tail -1
  )"
  default_acceptance_audit="$pipeline_artifact/acceptance_audit.txt"
  if [[ -n "$pipeline_audit_classification" &&
        "$pipeline_audit_classification" != "source_gki_acceptance_promotable" &&
        "$acceptance_audit" == "$default_acceptance_audit" ]]; then
    echo "refusing promotion record: pipeline summary audit classification is $pipeline_audit_classification" >&2
    exit 1
  fi
fi

readiness_classification=""
if [[ -f "$pipeline_artifact/readiness_check.txt" ]]; then
  readiness_classification="$(
    sed -n 's/^classification=//p' "$pipeline_artifact/readiness_check.txt" | tail -1
  )"
  if [[ "$readiness_classification" == "source_gki_validation_readiness_fail" ]]; then
    echo "refusing promotion record: readiness check failed" >&2
    exit 1
  fi
fi

human_gate7_classification_file=""
human_gate7_env_file=""
human_gate7_passes=""
human_gate7_pending=""
human_gate7_blocked=""
human_gate7_failures=""
human_gate7_missing=""
human_gate7_detail="$(
  sed -n 's/^gate_human_spot_checks=[^ ]* detail=//p' "$acceptance_audit" | tail -1
)"
if [[ -n "$human_gate7_detail" && -f "$human_gate7_detail" ]]; then
  human_gate7_classification_file="$human_gate7_detail"
  human_gate7_passes="$(sed -n 's/^passes=//p' "$human_gate7_classification_file" | tail -1)"
  human_gate7_pending="$(sed -n 's/^pending=//p' "$human_gate7_classification_file" | tail -1)"
  human_gate7_blocked="$(sed -n 's/^blocked=//p' "$human_gate7_classification_file" | tail -1)"
  human_gate7_failures="$(sed -n 's/^failures=//p' "$human_gate7_classification_file" | tail -1)"
  human_gate7_missing="$(sed -n 's/^missing=//p' "$human_gate7_classification_file" | tail -1)"
  if ! [[ "$human_gate7_passes" =~ ^[0-9]+$ &&
          "$human_gate7_pending" =~ ^[0-9]+$ &&
          "$human_gate7_blocked" =~ ^[0-9]+$ &&
          "$human_gate7_failures" =~ ^[0-9]+$ &&
          "$human_gate7_missing" =~ ^[0-9]+$ ]]; then
    echo "refusing promotion record: malformed human Gate 7 count metadata" >&2
    exit 1
  fi
  if (( human_gate7_failures != 0 || human_gate7_missing != 0 )); then
    echo "refusing promotion record: human Gate 7 reports failures or missing items" >&2
    exit 1
  fi
  if (( human_gate7_passes == 0 )); then
    echo "refusing promotion record: human Gate 7 has zero pass evidence" >&2
    exit 1
  fi
  if (( require_gate7_all_pass )) && (( human_gate7_pending != 0 || human_gate7_blocked != 0 )); then
    echo "refusing promotion record: strict Gate 7 all-pass mode found pending or blocked items" >&2
    exit 1
  fi
  if [[ "$(basename "$human_gate7_classification_file")" == "classification.txt" ]]; then
    candidate_env="$(dirname "$human_gate7_classification_file")/human_spot_checks.env"
    if [[ -f "$candidate_env" ]]; then
      human_gate7_env_file="$candidate_env"
    fi
  fi
fi

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/source_gki_promotion_record_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$artifact_dir"

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'baseline_name=%s\n' "$baseline_name"
  printf 'pipeline_artifact=%s\n' "$pipeline_artifact"
  printf 'acceptance_audit=%s\n' "$acceptance_audit"
  printf 'acceptance_classification=%s\n' "$classification"
  printf 'summary_failures=%s\n' "$summary_failures"
  printf 'summary_pending=%s\n' "$summary_pending"
  printf 'readiness_classification=%s\n' "${readiness_classification:-}"
  printf 'human_gate7_classification_file=%s\n' "${human_gate7_classification_file:-}"
  printf 'human_gate7_env_file=%s\n' "${human_gate7_env_file:-}"
  printf 'human_gate7_passes=%s\n' "${human_gate7_passes:-}"
  printf 'human_gate7_pending=%s\n' "${human_gate7_pending:-}"
  printf 'human_gate7_blocked=%s\n' "${human_gate7_blocked:-}"
  printf 'human_gate7_failures=%s\n' "${human_gate7_failures:-}"
  printf 'human_gate7_missing=%s\n' "${human_gate7_missing:-}"
  printf 'require_gate7_all_pass=%s\n' "$require_gate7_all_pass"
  printf 'notes=%s\n' "$notes"
} > "$artifact_dir/promotion.env"

grep -E '^gate_' "$acceptance_audit" > "$artifact_dir/gate_details.txt"

{
  printf '# TB321FU source-GKI promotion record\n\n'
  printf 'Baseline label: `%s`\n\n' "$baseline_name"
  printf 'Created: `%s`\n\n' "$(date -Is)"
  printf '## Promotion evidence\n\n'
  printf '%s\n' "- Pipeline artifact: \`$pipeline_artifact\`"
  printf '%s\n' "- Acceptance audit: \`$acceptance_audit\`"
  printf '%s\n' "- Acceptance classification: \`$classification\`"
  printf '%s\n' "- Gate failures: \`$summary_failures\`"
  printf '%s\n' "- Gate pending: \`$summary_pending\`"
  if [[ -n "$readiness_classification" ]]; then
    printf '%s\n' "- Readiness classification: \`$readiness_classification\`"
  fi
  if [[ -n "$human_gate7_classification_file" ]]; then
    printf '%s\n' "- Human Gate 7 classification file: \`$human_gate7_classification_file\`"
    printf '%s\n' "- Human Gate 7 passes: \`${human_gate7_passes:-unknown}\`"
    printf '%s\n' "- Human Gate 7 pending: \`${human_gate7_pending:-unknown}\`"
    printf '%s\n' "- Human Gate 7 blocked: \`${human_gate7_blocked:-unknown}\`"
    printf '%s\n' "- Human Gate 7 failures: \`${human_gate7_failures:-unknown}\`"
    printf '%s\n' "- Human Gate 7 missing: \`${human_gate7_missing:-unknown}\`"
    printf '%s\n' "- Require Gate 7 all-pass: \`$require_gate7_all_pass\`"
  fi
  printf '\n'
  printf '## Boundary\n\n'
  printf 'This record means the source-GKI candidate has enough recorded evidence to be treated as the kernel baseline for continued hardening. It does not itself flash images, reboot the device, mark slots, change AVB topology, change DTB/DTBO packaging, wipe data, change metadata, or touch slot-B Recovery.\n\n'
  printf '## Known non-goals\n\n'
  printf '%s\n' "- Prime Video protected playback remains a separate blocked feature item unless independently confirmed fixed."
  printf '%s\n' "- DRM Info remains a DRM/Widevine hardening item unless independently confirmed fixed."
  printf '%s\n\n' "- Vendor module and DTS/DTBO source ownership remain separate later migration phases."
  printf '## Notes\n\n'
  printf '%s\n' "${notes:-none}"
} > "$artifact_dir/promotion.md"

{
  printf 'acceptance_audit '
  sha256sum "$acceptance_audit"
  printf 'gate_details '
  sha256sum "$artifact_dir/gate_details.txt"
  if [[ -f "$pipeline_artifact/summary.txt" ]]; then
    printf 'pipeline_summary '
    sha256sum "$pipeline_artifact/summary.txt"
  fi
  if [[ -f "$pipeline_artifact/readiness_check.txt" ]]; then
    printf 'readiness_check '
    sha256sum "$pipeline_artifact/readiness_check.txt"
  fi
  if [[ -f "$human_gate7_classification_file" ]]; then
    printf 'human_gate7_classification '
    sha256sum "$human_gate7_classification_file"
  fi
  if [[ -f "$human_gate7_env_file" ]]; then
    printf 'human_gate7_env '
    sha256sum "$human_gate7_env_file"
  fi
  for path in \
    "$pipeline_artifact/source_gki_contract_check.txt" \
    "$pipeline_artifact/build/summary.txt" \
    "$pipeline_artifact/build/postbuild_boot_sha256.txt" \
    "$pipeline_artifact/build/phase3_avb.sha256" \
    "$pipeline_artifact/post_flash_watch/classification.txt" \
    "$pipeline_artifact/reboot_soak/summary.txt" \
    "$pipeline_artifact/component_sanity/classification.txt"; do
    if [[ -f "$path" ]]; then
      printf 'evidence '
      sha256sum "$path"
    fi
  done
  while IFS= read -r gate_line; do
    detail="${gate_line#* detail=}"
    if [[ "$detail" == "$gate_line" ]]; then
      continue
    fi
    if [[ -f "$detail" ]]; then
      printf 'gate_detail_file '
      sha256sum "$detail"
    elif [[ -d "$detail" ]]; then
      for path in \
        "$detail/summary.txt" \
        "$detail/classification.txt" \
        "$detail/postbuild_boot_sha256.txt" \
        "$detail/phase3_avb.sha256" \
        "$detail/inputs.txt"; do
        if [[ -f "$path" ]]; then
          printf 'gate_detail_evidence '
          sha256sum "$path"
        fi
      done
    fi
  done < "$artifact_dir/gate_details.txt"
} > "$artifact_dir/evidence_manifest.sha256"

{
  printf 'classification=source_gki_promotion_record_created\n'
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'baseline_name=%s\n' "$baseline_name"
  printf 'acceptance_classification=%s\n' "$classification"
  printf 'promotion_record=%s\n' "$artifact_dir/promotion.md"
} > "$artifact_dir/summary.txt"

cat "$artifact_dir/summary.txt"
