#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9053_post_soak_review.sh [options]

Options:
  --serial SERIAL        target serial. default: HA2C5K1V
  --artifact-dir DIR     Prime normal-use soak artifact.
  --packet-dir DIR       closure packet dir.
  --closure-audit DIR    latest closure audit dir.
  --output-dir DIR       write review summary and child artifacts to DIR.
  --offline              skip adb reads in child helpers.
  -h, --help

Run the fail-closed post-soak review for the active M9.053 Prime normal-use
soak. This helper first requires the 24-hour completed-pass status, then reruns
the remaining-gaps summary against that artifact. It is host-side/read-only
except for writing --output-dir. It does not launch apps, press keys, toggle
root, reboot, flash, clear logcat, change properties, write closure-packet
evidence, or run the final audit.
USAGE
}

serial="HA2C5K1V"
soak_artifact="/mnt/ssd2/tb321fu_image_backups/m9069_prime_m9053_normal_use_24h_soak_retry_20260718_050610"
packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8978_20260714_062800"
closure_audit="/mnt/ssd2/tb321fu_image_backups/post_source_gki_hardening_closure_audit_m9013_current_packet_20260717_210156"
output_dir=""
offline=0
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
status_helper="${script_dir}/tb321fu_prime_m9053_normal_use_soak_status.sh"
remaining_gaps_helper="${script_dir}/tb321fu_prime_m9053_remaining_gaps.sh"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-dir)
      soak_artifact="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --closure-audit)
      closure_audit="${2:?missing value for --closure-audit}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --offline)
      offline=1
      shift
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

[[ -x "${status_helper}" ]] || {
  echo "missing status helper: ${status_helper}" >&2
  exit 2
}
[[ -x "${remaining_gaps_helper}" ]] || {
  echo "missing remaining-gaps helper: ${remaining_gaps_helper}" >&2
  exit 2
}
[[ -d "${soak_artifact}" ]] || {
  echo "soak artifact missing: ${soak_artifact}" >&2
  exit 2
}

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9076_prime_m9053_post_soak_review_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${output_dir}"

summary="${output_dir}/summary.env"
strict_status_env="${output_dir}/strict_completed_status.env"
strict_status_stdout="${output_dir}/strict_completed_status.stdout"
strict_status_stderr="${output_dir}/strict_completed_status.stderr"
remaining_gaps_dir="${output_dir}/remaining_gaps"
remaining_gaps_stdout="${output_dir}/remaining_gaps.stdout"
remaining_gaps_stderr="${output_dir}/remaining_gaps.stderr"

kv_value() {
  local file="$1"
  local key="$2"
  [[ -f "${file}" ]] || return 0
  awk -F= -v key="${key}" '
    $0 ~ /^[[:space:]]*#/ { next }
    $1 == key {
      sub(/^[^=]*=/, "")
      print
      found=1
      exit
    }
    END {
      if (!found) {
        exit 1
      }
    }
  ' "${file}" 2>/dev/null || true
}

status_args=(
  --serial "${serial}"
  --artifact-dir "${soak_artifact}"
  --output "${strict_status_env}"
  --require-completed-pass
)
if (( offline )); then
  status_args+=(--offline)
fi

set +e
"${status_helper}" "${status_args[@]}" >"${strict_status_stdout}" 2>"${strict_status_stderr}"
strict_status_rc=$?
set -e

strict_classification="$(kv_value "${strict_status_env}" classification)"
strict_reason="$(kv_value "${strict_status_env}" status_reason)"
strict_completed_present="$(kv_value "${strict_status_env}" completed_summary_present)"
strict_completed_classification="$(kv_value "${strict_status_env}" completed_classification)"
strict_elapsed="$(kv_value "${strict_status_env}" timeline_last_elapsed_seconds)"
strict_player_foreground="$(kv_value "${strict_status_env}" prime_player_foreground)"
strict_logcat_cap_hit="$(kv_value "${strict_status_env}" logcat_cap_hit)"
strict_boot_changed="$(kv_value "${strict_status_env}" timeline_boot_id_changed)"
strict_sf_changed="$(kv_value "${strict_status_env}" timeline_surfaceflinger_pid_changed)"
strict_composer_changed="$(kv_value "${strict_status_env}" timeline_composer_pid_changed)"
strict_system_server_changed="$(kv_value "${strict_status_env}" timeline_system_server_pid_changed)"
strict_thermal="$(kv_value "${strict_status_env}" thermal_status)"
strict_battery_temp_c="$(kv_value "${strict_status_env}" battery_temp_c)"

remaining_gaps_rc="not_run"
gaps_classification="not_run"
gaps_summary="${remaining_gaps_dir}/summary.env"
promotion_check_source="not_run"
promotion_pass_count="not_run"
promotion_pending_count="not_run"
promotion_fail_count="not_run"
closure_pending_count="not_run"
closure_fail_count="not_run"
prime_packet_pending_count="not_run"

if [[ "${strict_status_rc}" == "0" ]]; then
  gaps_args=(
    --artifact-dir "${soak_artifact}"
    --packet-dir "${packet_dir}"
    --closure-audit "${closure_audit}"
    --output-dir "${remaining_gaps_dir}"
  )
  if (( offline )); then
    gaps_args+=(--offline)
  fi

  set +e
  "${remaining_gaps_helper}" "${gaps_args[@]}" >"${remaining_gaps_stdout}" 2>"${remaining_gaps_stderr}"
  remaining_gaps_rc=$?
  set -e

  gaps_classification="$(kv_value "${gaps_summary}" classification)"
  promotion_check_source="$(kv_value "${gaps_summary}" promotion_check_source)"
  promotion_pass_count="$(kv_value "${gaps_summary}" promotion_pass_count)"
  promotion_pending_count="$(kv_value "${gaps_summary}" promotion_pending_count)"
  promotion_fail_count="$(kv_value "${gaps_summary}" promotion_fail_count)"
  closure_pending_count="$(kv_value "${gaps_summary}" closure_pending_count)"
  closure_fail_count="$(kv_value "${gaps_summary}" closure_fail_count)"
  prime_packet_pending_count="$(kv_value "${gaps_summary}" prime_packet_pending_count)"
fi

classification="prime_m9053_post_soak_review_pending"
exit_code=10
next_action="wait_for_m9069_completion_then_rerun_post_soak_review"
if [[ "${strict_status_rc}" != "0" ]]; then
  classification="prime_m9053_post_soak_review_not_ready"
elif [[ "${gaps_classification}" == "prime_m9053_remaining_gaps_clear" ]]; then
  classification="prime_m9053_post_soak_review_clear"
  exit_code=0
  next_action="prime_post_soak_and_gap_review_clear_proceed_to_final_gate_sequence"
else
  classification="prime_m9053_post_soak_review_completed_pass_gaps_pending"
  next_action="collect_reviewed_m9053_streaming_and_downloaded_human_envs_then_transfer"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'output_dir=%s\n' "${output_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'offline=%s\n' "${offline}"
  printf 'soak_artifact=%s\n' "${soak_artifact}"
  printf 'packet_dir=%s\n' "${packet_dir}"
  printf 'closure_audit=%s\n' "${closure_audit}"
  printf 'status_helper=%s\n' "${status_helper}"
  printf 'remaining_gaps_helper=%s\n' "${remaining_gaps_helper}"
  printf 'strict_status_env=%s\n' "${strict_status_env}"
  printf 'strict_status_stdout=%s\n' "${strict_status_stdout}"
  printf 'strict_status_stderr=%s\n' "${strict_status_stderr}"
  printf 'strict_status_rc=%s\n' "${strict_status_rc}"
  printf 'strict_status_classification=%s\n' "${strict_classification:-missing}"
  printf 'strict_status_reason=%s\n' "${strict_reason:-missing}"
  printf 'strict_completed_summary_present=%s\n' "${strict_completed_present:-missing}"
  printf 'strict_completed_classification=%s\n' "${strict_completed_classification:-missing}"
  printf 'strict_elapsed_seconds=%s\n' "${strict_elapsed:-missing}"
  printf 'strict_prime_player_foreground=%s\n' "${strict_player_foreground:-missing}"
  printf 'strict_logcat_cap_hit=%s\n' "${strict_logcat_cap_hit:-missing}"
  printf 'strict_boot_id_changed=%s\n' "${strict_boot_changed:-missing}"
  printf 'strict_surfaceflinger_pid_changed=%s\n' "${strict_sf_changed:-missing}"
  printf 'strict_composer_pid_changed=%s\n' "${strict_composer_changed:-missing}"
  printf 'strict_system_server_pid_changed=%s\n' "${strict_system_server_changed:-missing}"
  printf 'strict_thermal_status=%s\n' "${strict_thermal:-missing}"
  printf 'strict_battery_temp_c=%s\n' "${strict_battery_temp_c:-missing}"
  printf 'remaining_gaps_dir=%s\n' "${remaining_gaps_dir}"
  printf 'remaining_gaps_summary=%s\n' "${gaps_summary}"
  printf 'remaining_gaps_stdout=%s\n' "${remaining_gaps_stdout}"
  printf 'remaining_gaps_stderr=%s\n' "${remaining_gaps_stderr}"
  printf 'remaining_gaps_rc=%s\n' "${remaining_gaps_rc}"
  printf 'remaining_gaps_classification=%s\n' "${gaps_classification:-missing}"
  printf 'promotion_check_source=%s\n' "${promotion_check_source:-missing}"
  printf 'promotion_pass_count=%s\n' "${promotion_pass_count:-missing}"
  printf 'promotion_pending_count=%s\n' "${promotion_pending_count:-missing}"
  printf 'promotion_fail_count=%s\n' "${promotion_fail_count:-missing}"
  printf 'closure_pending_count=%s\n' "${closure_pending_count:-missing}"
  printf 'closure_fail_count=%s\n' "${closure_fail_count:-missing}"
  printf 'prime_packet_pending_count=%s\n' "${prime_packet_pending_count:-missing}"
  printf 'next_action=%s\n' "${next_action}"
  printf 'device_operation=readonly_status_only\n'
  printf 'adb_input_operation=none\n'
  printf 'adb_root_toggle=none\n'
  printf 'reboot_operation=none\n'
  printf 'shutdown_operation=none\n'
  printf 'flash_operation=none\n'
  printf 'build_operation=none\n'
  printf 'packet_write=none\n'
  printf 'final_audit_operation=none\n'
  printf 'slot_b_recovery_change=none\n'
} | tee "${summary}"

find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z |
  xargs -0 sha256sum >"${output_dir}/sha256.txt"

exit "${exit_code}"
