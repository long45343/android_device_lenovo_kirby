#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
device_path="$repo_root/device/lenovo/kirby"

build_artifact=""
human_spot_check_artifact=""
promotion_intended=0

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_validation_readiness.sh [options]

Options:
  --build-artifact DIR              Existing source-GKI build artifact intended
                                    for validation reuse.
  --human-spot-check-artifact DIR   Gate 7 human spot-check artifact.
  --promotion-intended              Treat missing Gate 7 promotion prerequisites
                                    as failures instead of pending.
  -h, --help                        Show this help.

This is an offline readiness checker for the source-GKI validation runbook. It
does not run adb, fastboot, builds, flashes, reboots, dry-runs, or mutate files.
EOF
}

while (($#)); do
  case "$1" in
    --build-artifact)
      build_artifact="$2"
      shift 2
      ;;
    --human-spot-check-artifact)
      human_spot_check_artifact="$2"
      shift 2
      ;;
    --promotion-intended)
      promotion_intended=1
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

passes=0
pending=0
failures=0

emit() {
  local key="$1"
  local status="$2"
  local detail="$3"
  printf '%s=%s detail=%s\n' "$key" "$status" "$detail"
  case "$status" in
    pass) passes=$((passes + 1)) ;;
    pending) pending=$((pending + 1)) ;;
    fail) failures=$((failures + 1)) ;;
    *) failures=$((failures + 1)) ;;
  esac
}

file_has() {
  local path="$1"
  local pattern="$2"
  [[ -f "$path" ]] && grep -Fq -- "$pattern" "$path"
}

check_tool() {
  local name="$1"
  local path="$device_path/tools/$name"
  if [[ -x "$path" ]]; then
    emit "tool_${name%.sh}" pass "$path"
  else
    emit "tool_${name%.sh}" fail "$path"
  fi
}

check_required_tools() {
  for tool in \
    tb321fu_source_gki_contract_check.sh \
    tb321fu_source_gki_build_bootimage.sh \
    tb321fu_source_gki_flash_boot_vbmeta.sh \
    tb321fu_source_gki_post_flash_watch.sh \
    tb321fu_source_gki_reboot_soak.sh \
    tb321fu_source_gki_component_sanity.sh \
    tb321fu_source_gki_acceptance_audit.sh \
    tb321fu_source_gki_human_spot_check_request.sh \
    tb321fu_source_gki_human_spot_check_report.sh \
    tb321fu_source_gki_promotion_record.sh \
    tb321fu_source_gki_validation_pipeline.sh; do
    check_tool "$tool"
  done
}

check_source_contract_static() {
  local board_config="$device_path/BoardConfig.mk"
  local fragment="$device_path/kernel/source_gki_tb321fu.config"
  local kernel_source="$repo_root/kernel/google/android14-6.1-2024-11_r1"
  local runbook="$device_path/documents/20260713_m8.565_source_gki_validation_runbook.md"

  if [[ -d "$kernel_source" ]]; then
    emit source_gki_tree pass "$kernel_source"
  else
    emit source_gki_tree fail "$kernel_source"
  fi

  if [[ -f "$kernel_source/Makefile" ]] && grep -Eq '^SUBLEVEL[[:space:]]*=[[:space:]]*112$' "$kernel_source/Makefile"; then
    emit source_gki_sublevel pass "$kernel_source/Makefile"
  else
    emit source_gki_sublevel fail "$kernel_source/Makefile"
  fi

  if file_has "$board_config" 'TARGET_KERNEL_SOURCE := kernel/google/android14-6.1-2024-11_r1'; then
    emit boardconfig_source_gki pass "$board_config"
  else
    emit boardconfig_source_gki fail "$board_config"
  fi

  if file_has "$board_config" 'TARGET_KERNEL_IMAGE_ONLY := true'; then
    emit boardconfig_image_only pass "$board_config"
  else
    emit boardconfig_image_only fail "$board_config"
  fi

  if file_has "$board_config" 'TARGET_KERNEL_SKIP_DTBS := true'; then
    emit boardconfig_skip_dtbs pass "$board_config"
  else
    emit boardconfig_skip_dtbs fail "$board_config"
  fi

  if file_has "$fragment" 'CONFIG_RFKILL=y'; then
    emit source_gki_rfkill_builtin pass "$fragment"
  else
    emit source_gki_rfkill_builtin fail "$fragment"
  fi

  if grep -Eq '^[[:space:]]*TARGET_(FORCE_PREBUILT_KERNEL|PREBUILT_KERNEL)[[:space:]]*:=' "$board_config"; then
    emit boardconfig_no_old_prebuilt_switches fail "$board_config"
  else
    emit boardconfig_no_old_prebuilt_switches pass "$board_config"
  fi

  if file_has "$board_config" 'TARGET_PREBUILT_DTB :=' && file_has "$board_config" 'BOARD_PREBUILT_DTBOIMAGE :='; then
    emit boardconfig_prebuilt_dtb_dtbo pass "$board_config"
  else
    emit boardconfig_prebuilt_dtb_dtbo fail "$board_config"
  fi

  if [[ -f "$runbook" ]]; then
    emit validation_runbook pass "$runbook"
  else
    emit validation_runbook fail "$runbook"
  fi
}

check_build_artifact() {
  if [[ -z "$build_artifact" ]]; then
    emit build_artifact pending "fresh_build_expected"
    return
  fi

  if [[ ! -d "$build_artifact" ]]; then
    emit build_artifact fail "$build_artifact"
    return
  fi

  if [[ -f "$build_artifact/boot.img" ]] &&
     [[ -f "$build_artifact/phase3_avb/vbmeta.img" ]] &&
     file_has "$build_artifact/summary.txt" 'classification=source_gki_bootimage_build_pass' &&
     file_has "$build_artifact/postbuild_rfkill_config_symbols.txt" 'CONFIG_RFKILL=y'; then
    emit build_artifact pass "$build_artifact"
  else
    emit build_artifact fail "$build_artifact"
  fi
}

check_flash_scope_static() {
  local flash_wrapper="$device_path/tools/tb321fu_source_gki_flash_boot_vbmeta.sh"
  local pipeline="$device_path/tools/tb321fu_source_gki_validation_pipeline.sh"

  if grep -Eq '^[[:space:]]*fastboot[[:space:]].*[[:space:]]flash[[:space:]]boot_a[[:space:]]' "$flash_wrapper" &&
     grep -Eq '^[[:space:]]*fastboot[[:space:]].*[[:space:]]flash[[:space:]]vbmeta_a[[:space:]]' "$flash_wrapper"; then
    emit flash_wrapper_required_partitions pass "$flash_wrapper"
  else
    emit flash_wrapper_required_partitions fail "$flash_wrapper"
  fi

  if grep -Eq '^[[:space:]]*fastboot[[:space:]].*[[:space:]]flash[[:space:]](boot_b|vbmeta_b|dtbo|init_boot|vendor_boot|vbmeta_system|super|system|vendor|product|system_ext|odm|userdata|metadata|recovery)[[:space:]]' "$flash_wrapper"; then
    emit flash_wrapper_no_extra_partitions fail "$flash_wrapper"
  else
    emit flash_wrapper_no_extra_partitions pass "$flash_wrapper"
  fi

  if grep -Eq '^[[:space:]]*(timeout[[:space:]]+[0-9]+[[:space:]]+)?(adb|fastboot)[[:space:]]' "$pipeline"; then
    emit pipeline_no_direct_device_commands fail "$pipeline"
  else
    emit pipeline_no_direct_device_commands pass "$pipeline"
  fi
}

check_human_spot_check_artifact() {
  if [[ -z "$human_spot_check_artifact" ]]; then
    if (( promotion_intended )); then
      emit human_spot_check_artifact fail "missing_for_promotion"
    else
      emit human_spot_check_artifact pending "not_supplied"
    fi
    return
  fi

  local classification="$human_spot_check_artifact"
  if [[ -d "$human_spot_check_artifact" ]]; then
    classification="$human_spot_check_artifact/classification.txt"
  fi

  if [[ ! -f "$classification" ]]; then
    emit human_spot_check_artifact fail "$classification"
    return
  fi

  if file_has "$classification" 'classification=source_gki_human_spot_checks_no_regressions'; then
    emit human_spot_check_artifact pass "$classification"
  elif file_has "$classification" 'classification=source_gki_human_spot_checks_regression'; then
    emit human_spot_check_artifact fail "$classification"
  else
    if (( promotion_intended )); then
      emit human_spot_check_artifact fail "$classification"
    else
      emit human_spot_check_artifact pending "$classification"
    fi
  fi
}

check_required_tools
check_source_contract_static
check_flash_scope_static
check_build_artifact
check_human_spot_check_artifact

printf 'summary_passes=%s\n' "$passes"
printf 'summary_pending=%s\n' "$pending"
printf 'summary_failures=%s\n' "$failures"
if (( failures > 0 )); then
  printf 'classification=source_gki_validation_readiness_fail\n'
  exit 1
elif (( pending > 0 )); then
  printf 'classification=source_gki_validation_readiness_pending\n'
else
  printf 'classification=source_gki_validation_readiness_pass\n'
fi
