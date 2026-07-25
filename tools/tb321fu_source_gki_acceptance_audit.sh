#!/usr/bin/env bash
set -euo pipefail

pipeline_artifact=""
contract_artifact=""
build_artifact=""
flash_artifact=""
post_flash_artifact=""
reboot_soak_artifact=""
component_sanity_artifact=""
human_spot_check_artifact=""

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_acceptance_audit.sh [options]

Options:
  --pipeline-artifact DIR      Artifact from tb321fu_source_gki_validation_pipeline.sh.
  --contract-artifact PATH     Contract check output file.
  --build-artifact DIR         Build wrapper artifact.
  --flash-artifact DIR         Flash wrapper artifact directory.
  --post-flash-artifact DIR    Post-flash watch artifact.
  --reboot-soak-artifact DIR   Reboot soak artifact.
  --component-sanity-artifact DIR
                              Component sanity artifact.
  --human-spot-check-artifact DIR
                              Human post-source-GKI spot-check artifact.
  -h, --help                   Show this help.

This is an offline auditor for the M8.553 source-GKI acceptance checklist. It
does not run adb, fastboot, builds, flashes, reboots, or mutate files outside
stdout/stderr.
EOF
}

while (($#)); do
  case "$1" in
    --pipeline-artifact)
      pipeline_artifact="$2"
      shift 2
      ;;
    --contract-artifact)
      contract_artifact="$2"
      shift 2
      ;;
    --build-artifact)
      build_artifact="$2"
      shift 2
      ;;
    --flash-artifact)
      flash_artifact="$2"
      shift 2
      ;;
    --post-flash-artifact)
      post_flash_artifact="$2"
      shift 2
      ;;
    --reboot-soak-artifact)
      reboot_soak_artifact="$2"
      shift 2
      ;;
    --component-sanity-artifact)
      component_sanity_artifact="$2"
      shift 2
      ;;
    --human-spot-check-artifact)
      human_spot_check_artifact="$2"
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

if [[ -n "$pipeline_artifact" ]]; then
  pipeline_artifact="$(cd "$pipeline_artifact" && pwd)"
  [[ -z "$contract_artifact" ]] && contract_artifact="$pipeline_artifact/source_gki_contract_check.txt"
  [[ -z "$build_artifact" && -d "$pipeline_artifact/build" ]] && build_artifact="$pipeline_artifact/build"
  if [[ -z "$flash_artifact" && -n "$build_artifact" && -d "$build_artifact" ]]; then
    flash_artifact="$(find "$build_artifact" -maxdepth 1 -type d -name 'flash_boot_vbmeta_*' 2>/dev/null | sort | tail -1 || true)"
  fi
  [[ -z "$post_flash_artifact" && -d "$pipeline_artifact/post_flash_watch" ]] && post_flash_artifact="$pipeline_artifact/post_flash_watch"
  [[ -z "$reboot_soak_artifact" && -d "$pipeline_artifact/reboot_soak" ]] && reboot_soak_artifact="$pipeline_artifact/reboot_soak"
  [[ -z "$component_sanity_artifact" && -d "$pipeline_artifact/component_sanity" ]] && component_sanity_artifact="$pipeline_artifact/component_sanity"
  [[ -z "$human_spot_check_artifact" && -d "$pipeline_artifact/human_spot_checks" ]] && human_spot_check_artifact="$pipeline_artifact/human_spot_checks"
fi

passes=0
fails=0
pending=0

emit() {
  local gate="$1"
  local status="$2"
  local detail="$3"
  printf '%s=%s detail=%s\n' "$gate" "$status" "$detail"
  case "$status" in
    pass) passes=$((passes + 1)) ;;
    fail) fails=$((fails + 1)) ;;
    pending) pending=$((pending + 1)) ;;
    *) fails=$((fails + 1)) ;;
  esac
}

file_has() {
  local path="$1"
  local pattern="$2"
  [[ -f "$path" ]] && grep -Fq -- "$pattern" "$path"
}

file_has_regex() {
  local path="$1"
  local pattern="$2"
  [[ -f "$path" ]] && grep -Eq -- "$pattern" "$path"
}

check_contract() {
  local path="$contract_artifact"
  if [[ -z "$path" || ! -f "$path" ]]; then
    emit gate_contract_preflight pending "missing_contract_output"
    return
  fi
  if file_has "$path" "SUMMARY source_gki_contract=pass failures=0"; then
    emit gate_contract_preflight pass "$path"
  else
    emit gate_contract_preflight fail "$path"
  fi
}

check_build() {
  local dir="$build_artifact"
  if [[ -z "$dir" || ! -d "$dir" ]]; then
    emit gate_wrapper_build pending "missing_build_artifact"
    return
  fi
  local summary="$dir/summary.txt"
  local boot_hash="$dir/postbuild_boot_sha256.txt"
  local rfkill="$dir/postbuild_rfkill_config_symbols.txt"
  local avb_check="$dir/check_boot_chain_phase3_avb.txt"
  if file_has "$summary" "classification=source_gki_bootimage_build_pass" &&
     [[ -s "$boot_hash" ]] &&
     file_has "$rfkill" "CONFIG_RFKILL=y" &&
     file_has "$rfkill" "rfkill_alloc" &&
     file_has "$avb_check" "SUMMARY failures=0 warnings=0"; then
    emit gate_wrapper_build pass "$dir"
  else
    emit gate_wrapper_build fail "$dir"
  fi
}

check_flash() {
  local dir="$flash_artifact"
  if [[ -z "$dir" || ! -d "$dir" ]]; then
    emit gate_controlled_flash pending "missing_flash_artifact"
    return
  fi
  local summary="$dir/summary.txt"
  local inputs="$dir/inputs.txt"
  if file_has "$summary" "classification=source_gki_flash_boot_vbmeta_pass" &&
     file_has "$summary" "flashed=boot_a,vbmeta_a" &&
     file_has "$summary" "set_active=a" &&
     file_has "$inputs" "rollback_available=1" &&
     [[ -x "$dir/rollback_to_known_good.sh" ]]; then
    emit gate_controlled_flash pass "$dir"
  else
    emit gate_controlled_flash fail "$dir"
  fi
}

check_post_flash() {
  local dir="$post_flash_artifact"
  if [[ -z "$dir" || ! -d "$dir" ]]; then
    emit gate_post_flash_watch pending "missing_post_flash_artifact"
    return
  fi
  local classification="$dir/classification.txt"
  if file_has "$classification" "classification=source_gki_post_flash_watch_pass" &&
     file_has "$classification" "failures=0"; then
    emit gate_post_flash_watch pass "$dir"
  else
    emit gate_post_flash_watch fail "$dir"
  fi
}

check_reboot_soak() {
  local dir="$reboot_soak_artifact"
  if [[ -z "$dir" || ! -d "$dir" ]]; then
    emit gate_reboot_soak pending "missing_reboot_soak_artifact"
    return
  fi
  local summary="$dir/summary.txt"
  if file_has "$summary" "classification=source_gki_reboot_soak_pass" &&
     file_has "$summary" "overall_failures=0"; then
    emit gate_reboot_soak pass "$dir"
  else
    emit gate_reboot_soak fail "$dir"
  fi
}

check_component_sanity() {
  local dir="$component_sanity_artifact"
  if [[ -z "$dir" || ! -d "$dir" ]]; then
    emit gate_component_sanity pending "missing_component_sanity_artifact"
    return
  fi
  local classification="$dir/classification.txt"
  if file_has "$classification" "classification=source_gki_component_core_pass" &&
     file_has "$classification" "failures=0"; then
    emit gate_component_sanity pass "$dir"
  else
    emit gate_component_sanity fail "$dir"
  fi
}

check_human_spot_checks() {
  local artifact="$human_spot_check_artifact"
  if [[ -z "$artifact" ]]; then
    emit gate_human_spot_checks pending "manual_post_source_gki_spot_checks_required"
    return
  fi

  local classification=""
  if [[ -d "$artifact" ]]; then
    classification="$artifact/classification.txt"
  else
    classification="$artifact"
  fi

  if [[ ! -f "$classification" ]]; then
    emit gate_human_spot_checks pending "missing_human_spot_check_classification"
    return
  fi

  if file_has "$classification" "classification=source_gki_human_spot_checks_no_regressions"; then
    emit gate_human_spot_checks pass "$classification"
  elif file_has "$classification" "classification=source_gki_human_spot_checks_regression"; then
    emit gate_human_spot_checks fail "$classification"
  else
    emit gate_human_spot_checks pending "$classification"
  fi
}

check_contract
check_build
check_flash
check_post_flash
check_reboot_soak
check_component_sanity
check_human_spot_checks

printf 'summary_passes=%s\n' "$passes"
printf 'summary_failures=%s\n' "$fails"
printf 'summary_pending=%s\n' "$pending"

if (( fails == 0 && pending == 0 )); then
  printf 'classification=source_gki_acceptance_promotable\n'
elif (( fails == 0 )); then
  printf 'classification=source_gki_acceptance_pending\n'
else
  printf 'classification=source_gki_acceptance_fail\n'
fi

if (( fails != 0 )); then
  exit 1
fi
