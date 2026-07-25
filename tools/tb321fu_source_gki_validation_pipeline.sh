#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
current_stage="init"
pipeline_completed=0

artifact_root="/mnt/ssd2/tb321fu_image_backups"
artifact_dir=""
build_artifact=""
human_spot_check_artifact=""
promotion_artifact_dir=""
promotion_baseline_name=""
promotion_notes=""
serial="${TB321FU_SERIAL:-HA2C5K1V}"
jobs=""

allow_build=0
allow_readiness_check=0
allow_flash=0
allow_post_flash_watch=0
allow_reboot_soak=0
allow_component_sanity=0
allow_acceptance_audit=0
allow_promotion_record=0
confirm_flash=0
flash_no_reboot=0
# Source-GKI first boot on TB321FU has been observed to publish adb/boot_completed
# around 75s after flash. Keep the standalone watcher default at 60s, but make
# the coordinated source-GKI runtime pipeline use the justified wider bound.
post_flash_transport_seconds=90

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_validation_pipeline.sh [options]

Default behavior is plan-only. Each mutating or expensive stage requires an
explicit allow flag.

Options:
  --artifact-dir DIR       Pipeline artifact directory.
  --build-artifact DIR     Existing source-GKI build artifact to flash/watch.
  --artifact-root DIR      Artifact root. Default: /mnt/ssd2/tb321fu_image_backups.
  --serial SERIAL          Target device serial. Default: HA2C5K1V or TB321FU_SERIAL.
  --human-spot-check-artifact DIR
                           Human spot-check artifact for acceptance audit.
  --promotion-artifact-dir DIR
                           Output directory for promotion record.
  --promotion-baseline-name TEXT
                           Baseline label for promotion record.
  --promotion-notes TEXT   Free-form promotion record note.
  -j N                     Job count for build wrapper.

Stage gates:
  --allow-readiness-check Run offline validation readiness checker.
  --allow-build            Run source-GKI bootimage build wrapper.
  --allow-flash            Run source-GKI boot/vbmeta flash wrapper.
  --confirm-flash          Pass the required flash confirmation flag.
  --flash-no-reboot        Pass --no-reboot to the flash wrapper.
  --allow-post-flash-watch Run post-flash watch helper.
  --post-flash-transport-seconds N
                           ADB transport watch window for post-flash helper.
                           Default: 90 for this source-GKI pipeline.
  --allow-reboot-soak      Run reboot soak helper.
  --allow-component-sanity Run component sanity collector.
  --allow-acceptance-audit Run offline acceptance auditor.
  --allow-promotion-record Create promotion record after promotable audit.

Examples:
  Plan only:
    tb321fu_source_gki_validation_pipeline.sh

  Build only:
    tb321fu_source_gki_validation_pipeline.sh --allow-build

  Flash an existing build artifact, then watch first boot:
    tb321fu_source_gki_validation_pipeline.sh \
      --build-artifact /mnt/ssd2/tb321fu_image_backups/source_gki_bootimage_build_<stamp> \
      --allow-flash --confirm-flash --allow-post-flash-watch

  Full staged runtime validation after build:
    tb321fu_source_gki_validation_pipeline.sh \
      --allow-readiness-check --allow-build --allow-flash --confirm-flash \
      --allow-post-flash-watch --allow-reboot-soak --allow-component-sanity \
      --allow-acceptance-audit --allow-promotion-record

This pipeline only coordinates existing source-GKI wrappers. It does not widen
their partition scope.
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
    --artifact-root)
      artifact_root="$2"
      shift 2
      ;;
    --serial)
      serial="$2"
      shift 2
      ;;
    --human-spot-check-artifact)
      human_spot_check_artifact="$2"
      shift 2
      ;;
    --promotion-artifact-dir)
      promotion_artifact_dir="$2"
      shift 2
      ;;
    --promotion-baseline-name)
      promotion_baseline_name="$2"
      shift 2
      ;;
    --promotion-notes)
      promotion_notes="$2"
      shift 2
      ;;
    -j)
      jobs="$2"
      shift 2
      ;;
    --allow-readiness-check)
      allow_readiness_check=1
      shift
      ;;
    --allow-build)
      allow_build=1
      shift
      ;;
    --allow-flash)
      allow_flash=1
      shift
      ;;
    --confirm-flash)
      confirm_flash=1
      shift
      ;;
    --flash-no-reboot)
      flash_no_reboot=1
      shift
      ;;
    --post-flash-transport-seconds)
      post_flash_transport_seconds="$2"
      shift 2
      ;;
    --allow-post-flash-watch)
      allow_post_flash_watch=1
      shift
      ;;
    --allow-reboot-soak)
      allow_reboot_soak=1
      shift
      ;;
    --allow-component-sanity)
      allow_component_sanity=1
      shift
      ;;
    --allow-acceptance-audit)
      allow_acceptance_audit=1
      shift
      ;;
    --allow-promotion-record)
      allow_promotion_record=1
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

if [[ -n "$jobs" ]] && ! [[ "$jobs" =~ ^[0-9]+$ ]]; then
  echo "-j expects a positive integer" >&2
  exit 2
fi

if (( allow_flash )) && (( confirm_flash != 1 )); then
  echo "--allow-flash requires --confirm-flash" >&2
  exit 2
fi

if (( allow_promotion_record )) && (( allow_acceptance_audit != 1 )); then
  echo "--allow-promotion-record requires --allow-acceptance-audit" >&2
  exit 2
fi

if ! [[ "$post_flash_transport_seconds" =~ ^[0-9]+$ ]] || (( post_flash_transport_seconds < 1 )); then
  echo "--post-flash-transport-seconds expects a positive integer" >&2
  exit 2
fi

timestamp="$(date +%Y%m%d_%H%M%S)"
if [[ -z "$artifact_dir" ]]; then
  artifact_dir="$artifact_root/source_gki_validation_pipeline_$timestamp"
fi
mkdir -p "$artifact_dir"

write_failure_summary() {
  local code="$1"
  if (( code == 0 || pipeline_completed == 1 )); then
    return
  fi
  mkdir -p "$artifact_dir" 2>/dev/null || true
  {
    printf 'end=%s\n' "$(date -Is)"
    printf 'classification=source_gki_validation_pipeline_failed\n'
    printf 'exit_code=%s\n' "$code"
    printf 'failed_stage=%s\n' "$current_stage"
    printf 'artifact_dir=%s\n' "$artifact_dir"
    printf 'build_artifact=%s\n' "${build_artifact:-}"
    printf 'allow_readiness_check=%s\n' "$allow_readiness_check"
    printf 'allow_build=%s\n' "$allow_build"
    printf 'allow_flash=%s\n' "$allow_flash"
    printf 'allow_post_flash_watch=%s\n' "$allow_post_flash_watch"
    printf 'post_flash_transport_seconds=%s\n' "$post_flash_transport_seconds"
    printf 'allow_reboot_soak=%s\n' "$allow_reboot_soak"
    printf 'allow_component_sanity=%s\n' "$allow_component_sanity"
    printf 'allow_acceptance_audit=%s\n' "$allow_acceptance_audit"
    printf 'allow_promotion_record=%s\n' "$allow_promotion_record"
    if [[ -f "$artifact_dir/acceptance_audit.txt" ]]; then
      audit_classification="$(sed -n 's/^classification=//p' "$artifact_dir/acceptance_audit.txt" | tail -1)"
      printf 'acceptance_audit_classification=%s\n' "${audit_classification:-missing}"
    fi
    if [[ -f "$artifact_dir/promotion_record.stderr" ]]; then
      printf 'promotion_record_stderr=%s\n' "$artifact_dir/promotion_record.stderr"
    fi
  } > "$artifact_dir/failure_summary.txt"
}

trap 'code=$?; write_failure_summary "$code"; exit "$code"' EXIT

build_wrapper="$script_dir/tb321fu_source_gki_build_bootimage.sh"
flash_wrapper="$script_dir/tb321fu_source_gki_flash_boot_vbmeta.sh"
post_flash_watch="$script_dir/tb321fu_source_gki_post_flash_watch.sh"
  reboot_soak="$script_dir/tb321fu_source_gki_reboot_soak.sh"
  component_sanity="$script_dir/tb321fu_source_gki_component_sanity.sh"
  contract_check="$script_dir/tb321fu_source_gki_contract_check.sh"
readiness_check="$script_dir/tb321fu_source_gki_validation_readiness.sh"
acceptance_audit="$script_dir/tb321fu_source_gki_acceptance_audit.sh"
promotion_record="$script_dir/tb321fu_source_gki_promotion_record.sh"

for tool in "$build_wrapper" "$flash_wrapper" "$post_flash_watch" "$reboot_soak" "$component_sanity" "$contract_check" "$readiness_check" "$acceptance_audit" "$promotion_record"; do
  if [[ ! -x "$tool" ]]; then
    echo "missing executable tool: $tool" >&2
    exit 2
  fi
done

{
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'repo_root=%s\n' "$repo_root"
  printf 'serial=%s\n' "$serial"
  printf 'allow_readiness_check=%s\n' "$allow_readiness_check"
  printf 'allow_build=%s\n' "$allow_build"
  printf 'allow_flash=%s\n' "$allow_flash"
  printf 'confirm_flash=%s\n' "$confirm_flash"
  printf 'flash_no_reboot=%s\n' "$flash_no_reboot"
  printf 'post_flash_transport_seconds=%s\n' "$post_flash_transport_seconds"
  printf 'allow_post_flash_watch=%s\n' "$allow_post_flash_watch"
  printf 'allow_reboot_soak=%s\n' "$allow_reboot_soak"
  printf 'allow_component_sanity=%s\n' "$allow_component_sanity"
  printf 'allow_acceptance_audit=%s\n' "$allow_acceptance_audit"
  printf 'allow_promotion_record=%s\n' "$allow_promotion_record"
  printf 'input_build_artifact=%s\n' "${build_artifact:-}"
  printf 'human_spot_check_artifact=%s\n' "${human_spot_check_artifact:-}"
  printf 'promotion_artifact_dir=%s\n' "${promotion_artifact_dir:-}"
  printf 'promotion_baseline_name=%s\n' "${promotion_baseline_name:-}"
  printf 'promotion_notes=%s\n' "${promotion_notes:-}"
  printf 'start=%s\n' "$(date -Is)"
} > "$artifact_dir/pipeline_config.txt"

if (( allow_readiness_check )); then
  current_stage="readiness_check"
  readiness_args=()
  if [[ -n "$build_artifact" ]]; then
    readiness_args+=(--build-artifact "$build_artifact")
  fi
  if [[ -n "$human_spot_check_artifact" ]]; then
    readiness_args+=(--human-spot-check-artifact "$human_spot_check_artifact")
  fi
  if (( allow_promotion_record )); then
    readiness_args+=(--promotion-intended)
  fi
  "$readiness_check" "${readiness_args[@]}" > "$artifact_dir/readiness_check.txt" 2> "$artifact_dir/readiness_check.stderr"
else
  {
    printf 'readiness checker not run.\n'
    printf 'Run with --allow-readiness-check to perform offline prerequisite checks before runtime stages.\n'
  } > "$artifact_dir/readiness_check.plan.txt"
fi

current_stage="contract_preflight"
"$contract_check" > "$artifact_dir/source_gki_contract_check.txt" 2>&1

if (( allow_build )); then
  current_stage="build_wrapper"
  build_artifact="$artifact_dir/build"
  build_args=(--artifact-dir "$build_artifact")
  if [[ -n "$jobs" ]]; then
    build_args+=(-j "$jobs")
  fi
  "$build_wrapper" "${build_args[@]}" > "$artifact_dir/build_wrapper.stdout" 2> "$artifact_dir/build_wrapper.stderr"
else
  current_stage="build_wrapper_dry_run"
  "$build_wrapper" --artifact-dir "$artifact_dir/build" --dry-run > "$artifact_dir/build_wrapper.dry_run.txt"
fi

if (( allow_flash )); then
  current_stage="flash_wrapper"
  if [[ -z "$build_artifact" ]]; then
    echo "No build artifact available for flash. Use --allow-build or --build-artifact." >&2
    exit 2
  fi
  flash_args=(--artifact-dir "$build_artifact" --serial "$serial" --confirm-source-gki-boot-vbmeta-flash)
  if (( flash_no_reboot )); then
    flash_args+=(--no-reboot)
  fi
  "$flash_wrapper" "${flash_args[@]}" > "$artifact_dir/flash_wrapper.stdout" 2> "$artifact_dir/flash_wrapper.stderr"
else
  current_stage="flash_wrapper_dry_run"
  flash_dry_artifact="${build_artifact:-$artifact_dir/build}"
  "$flash_wrapper" --artifact-dir "$flash_dry_artifact" --dry-run > "$artifact_dir/flash_wrapper.dry_run.txt" 2>&1 || true
fi

if (( allow_post_flash_watch )); then
  current_stage="post_flash_watch"
  "$post_flash_watch" \
    --serial "$serial" \
    --artifact-dir "$artifact_dir/post_flash_watch" \
    --transport-seconds "$post_flash_transport_seconds" \
    > "$artifact_dir/post_flash_watch.stdout" 2> "$artifact_dir/post_flash_watch.stderr"
else
  current_stage="post_flash_watch_dry_run"
  "$post_flash_watch" \
    --serial "$serial" \
    --artifact-dir "$artifact_dir/post_flash_watch" \
    --transport-seconds "$post_flash_transport_seconds" \
    --dry-run > "$artifact_dir/post_flash_watch.dry_run.txt"
fi

if (( allow_reboot_soak )); then
  current_stage="reboot_soak"
  "$reboot_soak" \
    --serial "$serial" \
    --artifact-dir "$artifact_dir/reboot_soak" \
    > "$artifact_dir/reboot_soak.stdout" 2> "$artifact_dir/reboot_soak.stderr"
else
  current_stage="reboot_soak_dry_run"
  "$reboot_soak" \
    --serial "$serial" \
    --artifact-dir "$artifact_dir/reboot_soak" \
    --dry-run > "$artifact_dir/reboot_soak.dry_run.txt"
fi

if (( allow_component_sanity )); then
  current_stage="component_sanity"
  "$component_sanity" \
    --serial "$serial" \
    --artifact-dir "$artifact_dir/component_sanity" \
    > "$artifact_dir/component_sanity.stdout" 2> "$artifact_dir/component_sanity.stderr"
else
  current_stage="component_sanity_dry_run"
  "$component_sanity" \
    --serial "$serial" \
    --artifact-dir "$artifact_dir/component_sanity" \
    --dry-run > "$artifact_dir/component_sanity.dry_run.txt"
fi

if (( allow_acceptance_audit )); then
  current_stage="acceptance_audit"
  audit_args=(--pipeline-artifact "$artifact_dir")
  if [[ -n "$build_artifact" ]]; then
    audit_args+=(--build-artifact "$build_artifact")
  fi
  if [[ -n "$human_spot_check_artifact" ]]; then
    audit_args+=(--human-spot-check-artifact "$human_spot_check_artifact")
  fi
  "$acceptance_audit" "${audit_args[@]}" > "$artifact_dir/acceptance_audit.txt" 2> "$artifact_dir/acceptance_audit.stderr"
else
  {
    printf 'acceptance auditor not run.\n'
    printf 'Run with --allow-acceptance-audit after collecting required artifacts.\n'
    printf 'Use --human-spot-check-artifact DIR to close Gate 7 when available.\n'
  } > "$artifact_dir/acceptance_audit.plan.txt"
fi

promotion_record_exit_code=0
if (( allow_promotion_record )); then
  current_stage="promotion_record"
  promotion_args=(--pipeline-artifact "$artifact_dir" --acceptance-audit "$artifact_dir/acceptance_audit.txt")
  if [[ -n "$promotion_artifact_dir" ]]; then
    promotion_args+=(--artifact-dir "$promotion_artifact_dir")
  fi
  if [[ -n "$promotion_baseline_name" ]]; then
    promotion_args+=(--baseline-name "$promotion_baseline_name")
  fi
  if [[ -n "$promotion_notes" ]]; then
    promotion_args+=(--notes "$promotion_notes")
  fi
  if "$promotion_record" "${promotion_args[@]}" > "$artifact_dir/promotion_record.stdout" 2> "$artifact_dir/promotion_record.stderr"; then
    promotion_record_exit_code=0
  else
    promotion_record_exit_code=$?
  fi
else
  {
    printf 'promotion record not created.\n'
    printf 'Run with --allow-promotion-record only after acceptance audit is expected to be promotable.\n'
  } > "$artifact_dir/promotion_record.plan.txt"
fi

current_stage="summary"
{
  printf 'end=%s\n' "$(date -Is)"
  if (( allow_readiness_check || allow_build || allow_flash || allow_post_flash_watch || allow_reboot_soak || allow_component_sanity || allow_acceptance_audit || allow_promotion_record )); then
    printf 'classification=source_gki_validation_pipeline_executed_selected_stages\n'
  else
    printf 'classification=source_gki_validation_pipeline_plan_only\n'
  fi
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'build_artifact=%s\n' "${build_artifact:-}"
  if [[ -f "$artifact_dir/readiness_check.txt" ]]; then
    readiness_classification="$(sed -n 's/^classification=//p' "$artifact_dir/readiness_check.txt" | tail -1)"
    printf 'readiness_check_classification=%s\n' "${readiness_classification:-missing}"
  fi
  if [[ -f "$artifact_dir/acceptance_audit.txt" ]]; then
    audit_classification="$(sed -n 's/^classification=//p' "$artifact_dir/acceptance_audit.txt" | tail -1)"
    printf 'acceptance_audit_classification=%s\n' "${audit_classification:-missing}"
  fi
  if [[ -f "$artifact_dir/promotion_record.stdout" ]]; then
    promotion_classification="$(sed -n 's/^classification=//p' "$artifact_dir/promotion_record.stdout" | tail -1)"
    promotion_artifact="$(sed -n 's/^artifact_dir=//p' "$artifact_dir/promotion_record.stdout" | tail -1)"
    printf 'promotion_record_exit_code=%s\n' "$promotion_record_exit_code"
    if (( promotion_record_exit_code != 0 )); then
      printf 'promotion_record_classification=%s\n' "${promotion_classification:-not_created}"
    else
      printf 'promotion_record_classification=%s\n' "${promotion_classification:-missing}"
    fi
    printf 'promotion_record_artifact=%s\n' "${promotion_artifact:-missing}"
  fi
} > "$artifact_dir/summary.txt"

pipeline_completed=1
cat "$artifact_dir/summary.txt"

if (( promotion_record_exit_code != 0 )); then
  exit "$promotion_record_exit_code"
fi
