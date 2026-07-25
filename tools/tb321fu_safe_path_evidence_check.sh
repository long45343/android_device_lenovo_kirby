#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_safe_path_evidence_check.sh [options]

Options:
  --env FILE   Safe-path human_safe_path_result.env.
  -h, --help   Show this help.

Default file is the clean M8.861 closure-packet safe-path evidence template.

This checker validates pass-ready slot-B Recovery / boot-chain safe-path
evidence values. It does not prove device state by itself; pair it with the
safe-path closure evidence-plan artifact and human/operator review.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
env_file="${packet_dir}/safe_path/human_safe_path_result.env"

while (($#)); do
  case "$1" in
    --env)
      env_file="${2:?missing --env value}"
      shift 2
      ;;
    -h|--help)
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

get_value() {
  local file="$1"
  local key="$2"
  awk -F= -v key="${key}" '
    $0 ~ /^[[:space:]]*#/ { next }
    $1 == key {
      sub(/^[^=]*=/, "")
      print
      found=1
      exit
    }
    END { if (!found) exit 1 }
  ' "${file}" 2>/dev/null || true
}

is_yes() {
  case "$1" in
    yes|pass) return 0 ;;
    *) return 1 ;;
  esac
}

is_observed() {
  case "$1" in
    ""|pending|not_applicable) return 1 ;;
    *) return 0 ;;
  esac
}

fail_count=0
pending_count=0

record_fail() {
  local key="$1" value="$2" expected="$3"
  fail_count=$((fail_count + 1))
  printf 'FAIL\tsafe_path\t%s\tvalue=%s\texpected=%s\n' "${key}" "${value}" "${expected}"
}

record_pending() {
  local key="$1"
  pending_count=$((pending_count + 1))
  printf 'PENDING\tsafe_path\t%s\n' "${key}"
}

require_value() {
  local key="$1" expected="$2" value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if [[ "${value}" != "${expected}" ]]; then
    record_fail "${key}" "${value}" "${expected}"
  fi
}

require_yes() {
  local key="$1" value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if ! is_yes "${value}"; then
    record_fail "${key}" "${value}" "yes_or_pass"
  fi
}

require_observed() {
  local key="$1" value
  value="$(get_value "${env_file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${key}"
    return
  fi
  if ! is_observed "${value}"; then
    record_fail "${key}" "${value}" "observed_non_empty_value"
  fi
}

if [[ ! -f "${env_file}" ]]; then
  record_fail "file" "${env_file}" "existing_env_file"
else
  require_value "closure_status" "pass"
  require_observed "safe_path_bundle_observed"
  require_yes "slot_b_recovery_bootable"
  require_observed "slot_b_recovery_slot_observed"
  require_yes "recovery_adb_accessible"
  require_observed "recovery_adb_serial_observed"
  require_yes "recovery_battery_visible"
  require_observed "recovery_battery_state_observed"
  require_yes "slot_a_android_bootable"
  require_observed "slot_a_android_slot_observed"
  require_observed "slot_a_android_transport_observed"
  require_yes "userdata_metadata_untouched_or_explicitly_approved"
  require_observed "userdata_metadata_state_observed"
  require_yes "no_boot_chain_topology_change"
  require_observed "boot_chain_topology_check_observed"
  require_yes "no_unapproved_slot_b_recovery_mutation"
  require_observed "slot_b_recovery_mutation_review_observed"
  require_value "safe_path_bundle" "device_info/slot_b_lineage_recovery_battery_adb_20260708"
fi

classification="safe_path_evidence_check_pass"
if ((fail_count > 0 || pending_count > 0)); then
  classification="safe_path_evidence_check_fail"
fi

cat <<EOF_SUMMARY
classification=${classification}
env_file=${env_file}
fail_count=${fail_count}
pending_count=${pending_count}
safe_path_artifact_required=safe_path_closure_plan_artifact
packet_section=safe_path
EOF_SUMMARY

if ((fail_count > 0 || pending_count > 0)); then
  exit 1
fi
