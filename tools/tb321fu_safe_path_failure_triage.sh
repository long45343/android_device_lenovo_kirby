#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_safe_path_failure_triage.sh --artifact-dir DIR [--output-dir DIR]

Classify local/offline safe-path closure artifacts. This helper only reads
local files and writes a triage summary. It does not run adb, fastboot,
boot-chain checks, builds, flashes, reboots, dry-runs runtime tools, switch
slots, write partitions, wipe data, modify metadata, or inspect userdata.
USAGE
}

artifact_dir=""
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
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
  echo "missing --artifact-dir" >&2
  usage >&2
  exit 2
fi

if [[ ! -d "${artifact_dir}" ]]; then
  echo "artifact directory missing: ${artifact_dir}" >&2
  exit 1
fi

if [[ -z "${output_dir}" ]]; then
  output_dir="${artifact_dir}/safe_path_failure_triage"
fi

mkdir -p "${output_dir}"

mapfile -d '' files < <(
  find "${artifact_dir}" -type f \
    \( -name '*.env' -o -name '*.txt' -o -name '*.md' -o -name '*.log' \) \
    -print0 2>/dev/null
)

file_count="${#files[@]}"

kv_value() {
  local key="$1"
  if [[ "${file_count}" -eq 0 ]]; then
    return 0
  fi
  grep -I -h -E "^${key}=" "${files[@]}" 2>/dev/null \
    | tail -n 1 \
    | sed -E "s/^${key}=//"
}

has_re() {
  local pattern="$1"
  if [[ "${file_count}" -eq 0 ]]; then
    return 1
  fi
  grep -I -E -q "${pattern}" "${files[@]}" 2>/dev/null
}

is_yes() {
  [[ "$1" =~ ^(yes|YES|pass|PASS|true|TRUE|1)$ ]]
}

is_no() {
  [[ "$1" =~ ^(no|NO|fail|FAIL|false|FALSE|0)$ ]]
}

is_recorded() {
  [[ -n "$1" ]] && [[ ! "$1" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]]
}

classification="safe_path_insufficient_signal"
recommended_next_branch="collect_complete_safe_path_artifacts"
reason="no_classifiable_local_signal"

closure_status="$(kv_value closure_status)"
safe_bundle="$(kv_value safe_path_bundle_observed)"
slot_b_bootable="$(kv_value slot_b_recovery_bootable)"
slot_b_slot="$(kv_value slot_b_recovery_slot_observed)"
recovery_adb="$(kv_value recovery_adb_accessible)"
recovery_adb_serial="$(kv_value recovery_adb_serial_observed)"
recovery_battery="$(kv_value recovery_battery_visible)"
recovery_battery_state="$(kv_value recovery_battery_state_observed)"
slot_a_boot="$(kv_value slot_a_android_bootable)"
slot_a_slot="$(kv_value slot_a_android_slot_observed)"
slot_a_transport="$(kv_value slot_a_android_transport_observed)"
userdata_metadata="$(kv_value userdata_metadata_untouched_or_explicitly_approved)"
userdata_metadata_state="$(kv_value userdata_metadata_state_observed)"
boot_chain="$(kv_value no_boot_chain_topology_change)"
boot_chain_observed="$(kv_value boot_chain_topology_check_observed)"
slot_b_mutation="$(kv_value no_unapproved_slot_b_recovery_mutation)"
slot_b_mutation_review="$(kv_value slot_b_recovery_mutation_review_observed)"

if [[ "${file_count}" -eq 0 ]]; then
  classification="safe_path_no_local_artifacts"
  recommended_next_branch="collect_safe_path_plan_outputs"
  reason="artifact_dir_contains_no_text_env_md_log_files"
elif is_no "${userdata_metadata}" || has_re '(^|[^A-Za-z])(userdata|metadata).*(wipe|format|erased|modified|changed|mutated|fail|FAIL)|(^|[^A-Za-z])(wipe|format|erased).*(userdata|metadata)'; then
  classification="safe_path_userdata_metadata_invariant_failure"
  recommended_next_branch="stop_and_review_userdata_metadata_state"
  reason="userdata_or_metadata_preservation_not_proven"
elif is_no "${boot_chain}" || has_re '(check_boot_chain|boot.chain|AVB|vbmeta|fstab|slot layout).*(FAIL|fail|changed|modified|mismatch|error)'; then
  classification="safe_path_boot_chain_topology_failure"
  recommended_next_branch="boot_chain_avb_fstab_topology_review"
  reason="boot_chain_topology_preservation_not_proven"
elif is_no "${slot_b_mutation}" || has_re '(slot-B|slot_b|recovery).*?(mutation|modified|changed|flashed|rewritten|overwritten).*?(unapproved|FAIL|fail|unexpected)'; then
  classification="safe_path_slot_b_recovery_mutation_failure"
  recommended_next_branch="slot_b_recovery_mutation_review"
  reason="slot_b_recovery_no_mutation_invariant_not_proven"
elif is_no "${slot_b_bootable}" || { is_recorded "${slot_b_slot}" && [[ ! "${slot_b_slot}" =~ (_b|slot[[:space:]]*b|current-slot:[[:space:]]*b) ]]; }; then
  classification="safe_path_slot_b_recovery_boot_failure"
  recommended_next_branch="slot_b_recovery_boot_path_review"
  reason="slot_b_recovery_bootability_or_slot_identity_not_positive"
elif is_no "${recovery_adb}" || has_re '(recovery_adb_state|adb).*?(offline|unauthorized|no devices|not found|failed|FAIL)|init\.svc\.adbd=.*(stopped|restarting)'; then
  classification="safe_path_recovery_adb_failure"
  recommended_next_branch="recovery_usb_adbd_path_review"
  reason="recovery_adb_access_not_positive"
elif is_no "${recovery_battery}" || has_re '(power_supply|battery|usb).*?(No such file|not found|missing|failed|FAIL)|battery/present.*[^1]'; then
  classification="safe_path_recovery_battery_failure"
  recommended_next_branch="recovery_battery_pmic_glink_firmware_review"
  reason="recovery_battery_or_usb_power_supply_not_positive"
elif is_no "${slot_a_boot}" || { is_recorded "${slot_a_slot}" && [[ ! "${slot_a_slot}" =~ (_a|slot[[:space:]]*a|current-slot:[[:space:]]*a) ]]; } || { is_recorded "${slot_a_transport}" && [[ ! "${slot_a_transport}" =~ (device|sys.boot_completed_1|boot_completed=1|boot_completed.*1) ]]; }; then
  classification="safe_path_slot_a_android_return_failure"
  recommended_next_branch="slot_a_android_return_boot_review"
  reason="slot_a_android_return_boot_or_transport_not_positive"
elif is_yes "${closure_status}" &&
     is_recorded "${safe_bundle}" &&
     is_yes "${slot_b_bootable}" &&
     is_recorded "${slot_b_slot}" &&
     is_yes "${recovery_adb}" &&
     is_recorded "${recovery_adb_serial}" &&
     is_yes "${recovery_battery}" &&
     is_recorded "${recovery_battery_state}" &&
     is_yes "${slot_a_boot}" &&
     is_recorded "${slot_a_slot}" &&
     is_recorded "${slot_a_transport}" &&
     is_yes "${userdata_metadata}" &&
     is_recorded "${userdata_metadata_state}" &&
     is_yes "${boot_chain}" &&
     is_recorded "${boot_chain_observed}" &&
     is_yes "${slot_b_mutation}" &&
     is_recorded "${slot_b_mutation_review}"; then
  classification="safe_path_no_failure_human_review"
  recommended_next_branch="submit_to_final_closure_audit"
  reason="all_required_safe_path_fields_are_positive_and_observed"
elif [[ -n "${closure_status}${safe_bundle}${slot_b_bootable}${slot_b_slot}${recovery_adb}${recovery_adb_serial}${recovery_battery}${recovery_battery_state}${slot_a_boot}${slot_a_slot}${slot_a_transport}${userdata_metadata}${userdata_metadata_state}${boot_chain}${boot_chain_observed}${slot_b_mutation}${slot_b_mutation_review}" ]]; then
  classification="safe_path_observed_field_gap"
  recommended_next_branch="complete_missing_safe_path_observed_fields"
  reason="some_safe_path_fields_are_present_but_not_all_required_values_are_positive_recorded"
fi

cat >"${output_dir}/triage_summary.env" <<EOF
timestamp=$(date -Is)
classification=${classification}
recommended_next_branch=${recommended_next_branch}
reason=${reason}
artifact_dir=${artifact_dir}
files_scanned=${file_count}
closure_status=${closure_status}
safe_path_bundle_observed=${safe_bundle}
slot_b_recovery_bootable=${slot_b_bootable}
slot_b_recovery_slot_observed=${slot_b_slot}
recovery_adb_accessible=${recovery_adb}
recovery_adb_serial_observed=${recovery_adb_serial}
recovery_battery_visible=${recovery_battery}
recovery_battery_state_observed=${recovery_battery_state}
slot_a_android_bootable=${slot_a_boot}
slot_a_android_slot_observed=${slot_a_slot}
slot_a_android_transport_observed=${slot_a_transport}
userdata_metadata_untouched_or_explicitly_approved=${userdata_metadata}
userdata_metadata_state_observed=${userdata_metadata_state}
no_boot_chain_topology_change=${boot_chain}
boot_chain_topology_check_observed=${boot_chain_observed}
no_unapproved_slot_b_recovery_mutation=${slot_b_mutation}
slot_b_recovery_mutation_review_observed=${slot_b_mutation_review}
device_operation=none
EOF

cat >"${output_dir}/triage_notes.md" <<EOF
# TB321FU safe-path failure triage

This is an offline classification of local artifacts only.

- Classification: \`${classification}\`
- Recommended next branch: \`${recommended_next_branch}\`
- Reason: \`${reason}\`
- Files scanned: \`${file_count}\`

The helper did not run ADB, fastboot, boot-chain checks, builds, flashes,
reboots, slot switching, userdata inspection, metadata mutation, or runtime
validation.
EOF

cat "${output_dir}/triage_summary.env"
