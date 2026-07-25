#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_source_gki_start_preflight.sh [--prime-resolved | --prime-parked-by-user] [--artifact-dir DIR]

Host-side preflight for the future source-built official/GKI reproduction lane.
By default this helper refuses to pass because Prime Video protected-playback
foreground evidence is still the active feature gate.

This helper does not run adb, build, flash, modify files, or change device
state. It only checks host-side source/prebuilt inputs and prints the required
gate status.
USAGE
}

prime_gate_state="open"
artifact_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prime-resolved)
      prime_gate_state="resolved"
      shift
      ;;
    --prime-parked-by-user)
      prime_gate_state="parked_by_user"
      shift
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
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

if [[ -z "${artifact_dir}" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/source_gki_start_preflight_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${artifact_dir}"

summary="${artifact_dir}/summary.txt"
hashes="${artifact_dir}/current_prebuilt_inputs.txt"

required_paths=(
  "kernel/lenovo/TB321FU"
  "device/lenovo/kirby/prebuilt/Image"
  "device/lenovo/kirby/prebuilt/dtbs/qcom-sm8650-lenovo-TB321FU.dtb"
  "device/lenovo/kirby/prebuilt/dtbo_full.img"
  "device/lenovo/kirby/prebuilt/vendor_ramdisk/lib/modules/modules.load"
  "device/lenovo/kirby/prebuilt/vendor_ramdisk/lib/modules/modules.blocklist"
  "device/lenovo/kirby/documents/20260713_m8.527_source_built_gki_prep_status.md"
  "device/lenovo/kirby/documents/20260713_m8.529_active_frontier_gate_order.md"
)

missing_count=0
{
  printf '# source-built GKI preflight host inputs\n'
  printf '# %s\n\n' "$(date -Is)"
  for path in "${required_paths[@]}"; do
    if [[ -e "${path}" ]]; then
      if [[ -f "${path}" ]]; then
        sha256sum "${path}"
      else
        printf 'DIR %s\n' "${path}"
      fi
    else
      printf 'MISSING %s\n' "${path}"
      missing_count=$((missing_count + 1))
    fi
  done
} >"${hashes}"

classification="source_gki_start_refused_prime_gate_open"
exit_code=22
next_action="capture or explicitly park Prime Video protected-playback foreground evidence before starting source-built GKI"

if [[ "${missing_count}" != "0" ]]; then
  classification="source_gki_start_refused_missing_inputs"
  exit_code=23
  next_action="restore missing source/prebuilt/checklist inputs before considering source-built GKI"
elif [[ "${prime_gate_state}" = "resolved" || "${prime_gate_state}" = "parked_by_user" ]]; then
  classification="source_gki_start_preflight_passed_${prime_gate_state}"
  exit_code=0
  next_action="proceed only with the M8.451/M8.527 reproduction-only lane: backup current boot-chain generation, run boot-chain sanity, request read-only review, then use a narrow rollback-safe flash recipe"
fi

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'prime_gate_state=%s\n' "${prime_gate_state}"
  printf 'missing_count=%s\n' "${missing_count}"
  printf 'classification=%s\n' "${classification}"
  printf 'next_action=%s\n' "${next_action}"
  printf '\n## required constraints\n'
  printf '%s\n' 'first_lane=reproduction_only'
  printf '%s\n' 'forbidden=kernel_config_tuning,feature_fixes,performance_tuning,avb_topology_changes,slot_b_recovery_changes,fstab_changes,userdata_changes,metadata_changes'
  printf '%s\n' 'required=previous_generation_backup,boot_chain_sanity,external_readonly_review,narrow_flash_recipe,rollback_recipe'
  printf '\n## host inputs\n'
  cat "${hashes}"
} >"${summary}"

cat "${summary}"
exit "${exit_code}"
