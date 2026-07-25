#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9053_clean_exit_handoff_guard.sh --artifact-dir DIR [options]

Options:
  --artifact-dir DIR       M9.053/M9.069 Prime normal-use soak artifact.
  --output-dir DIR         write guard summary to DIR.
  --min-seconds N          minimum clean playback/watch duration. default: 3600.
  -h, --help

Review a failed M9.053 Prime normal-use soak artifact and allow a runtime
handoff only when the failure is a clean app/player foreground exit, not a
system/display/DRM crash class. This is not Prime closure evidence and is not a
24-hour pass. It is a guard for preserving the evidence and moving to the next
build/flash/observe iteration.

This helper is artifact-local/read-only. It does not use adb, fastboot, app
input, root toggles, reboot, flash, shutdown, packet writes, Gate 7 writes, or
slot-B Recovery.
USAGE
}

artifact_dir=""
output_dir=""
min_seconds=3600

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
    --min-seconds)
      min_seconds="${2:?missing value for --min-seconds}"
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
  echo "--artifact-dir is required" >&2
  usage >&2
  exit 2
fi
if ! [[ "${min_seconds}" =~ ^[0-9]+$ ]]; then
  echo "--min-seconds must be an integer" >&2
  exit 2
fi
[[ -d "${artifact_dir}" ]] || {
  echo "artifact dir missing: ${artifact_dir}" >&2
  exit 2
}

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9092_prime_m9053_clean_exit_handoff_guard_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${output_dir}"

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
status_helper="${repo_root}/device/lenovo/kirby/tools/tb321fu_prime_m9053_normal_use_soak_status.sh"
summary_file="${artifact_dir}/normal_use_soak_summary.env"
watch_summary="${artifact_dir}/prime_watch_m9053_normal_use/summary.env"
status_env="${output_dir}/status.env"
status_stdout="${output_dir}/status.stdout"
status_stderr="${output_dir}/status.stderr"
summary="${output_dir}/summary.env"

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

set +e
"${status_helper}" \
  --artifact-dir "${artifact_dir}" \
  --offline \
  --output "${status_env}" \
  >"${status_stdout}" 2>"${status_stderr}"
status_rc="$?"
set -e

status_classification="$(kv_value "${status_env}" classification)"
status_reason="$(kv_value "${status_env}" status_reason)"
completed_classification="$(kv_value "${status_env}" completed_classification)"
completed_summary_present="$(kv_value "${status_env}" completed_summary_present)"
watch_elapsed_seconds="$(kv_value "${status_env}" watch_elapsed_seconds)"
normal_use_hours="$(kv_value "${status_env}" normal_use_hours)"
summary_normal_use_hours="$(kv_value "${status_env}" summary_normal_use_hours)"
watch_classification="$(kv_value "${summary_file}" watch_classification)"
runtime_preflight_status="$(kv_value "${summary_file}" runtime_preflight_status)"
player_seen="$(kv_value "${summary_file}" player_seen)"
authoritative_restart="$(kv_value "${summary_file}" authoritative_reboot_or_restart_detected)"
adb_loss_seen="$(kv_value "${summary_file}" adb_loss_seen)"
boot_id_changed="$(kv_value "${summary_file}" boot_id_changed)"
sf_pid_changed="$(kv_value "${summary_file}" surfaceflinger_pid_changed)"
composer_pid_changed="$(kv_value "${summary_file}" composer_pid_changed)"
system_server_pid_changed="$(kv_value "${summary_file}" system_server_pid_changed)"
guard_overrun="$(kv_value "${summary_file}" poweron_guard_overrun_force_clear_signal_count)"
secure_exit_overrun="$(kv_value "${summary_file}" secure_exit_guard_overrun_signal_count)"
create_fb_failures="$(kv_value "${summary_file}" create_fb_id_failure_count)"
dma_map_failures="$(kv_value "${summary_file}" dma_buf_map_attachment_failure_count)"
focused_fatal_count="$(kv_value "${summary_file}" focused_fatal_reset_signal_count)"
post_thermal_status="$(kv_value "${summary_file}" post_thermal_status)"
watch_player_first_seen="$(kv_value "${watch_summary}" player_first_seen_time)"
watch_player_last_seen="$(kv_value "${watch_summary}" player_last_seen_time)"
watch_exit_detected="$(kv_value "${watch_summary}" exit_detected_time)"
watch_machine_transition="$(kv_value "${watch_summary}" machine_transition_classification)"
watch_final_focus="$(cat "${artifact_dir}/prime_watch_m9053_normal_use/foreground_last_state.txt" 2>/dev/null | tr '\n' ' ' | sed 's/[[:space:]][[:space:]]*/ /g' | sed 's/[[:space:]]*$//' || true)"

fail_reasons=()
[[ "${status_rc}" == "1" ]] || fail_reasons+=("unexpected_status_rc_${status_rc}")
[[ "${status_classification}" == "prime_m9053_normal_use_soak_status_completed_fail" ]] || fail_reasons+=("status_${status_classification:-missing}")
[[ "${completed_summary_present}" == "yes" ]] || fail_reasons+=("completed_summary_present_${completed_summary_present:-missing}")
[[ "${completed_classification}" == "prime_m9053_normal_use_soak_fail" ]] || fail_reasons+=("completed_classification_${completed_classification:-missing}")
[[ "${watch_classification}" == "prime_m8952_crash_watch_player_exit_live_collect" ]] || fail_reasons+=("watch_classification_${watch_classification:-missing}")
[[ "${runtime_preflight_status}" == "pass" ]] || fail_reasons+=("runtime_preflight_status_${runtime_preflight_status:-missing}")
[[ "${player_seen}" == "1" ]] || fail_reasons+=("player_seen_${player_seen:-missing}")
[[ "${authoritative_restart}" == "0" ]] || fail_reasons+=("authoritative_restart_${authoritative_restart:-missing}")
[[ "${adb_loss_seen}" == "0" ]] || fail_reasons+=("adb_loss_seen_${adb_loss_seen:-missing}")
[[ "${boot_id_changed}" == "0" ]] || fail_reasons+=("boot_id_changed_${boot_id_changed:-missing}")
[[ "${sf_pid_changed}" == "0" ]] || fail_reasons+=("surfaceflinger_pid_changed_${sf_pid_changed:-missing}")
[[ "${composer_pid_changed}" == "0" ]] || fail_reasons+=("composer_pid_changed_${composer_pid_changed:-missing}")
[[ "${system_server_pid_changed}" == "0" ]] || fail_reasons+=("system_server_pid_changed_${system_server_pid_changed:-missing}")
[[ "${guard_overrun}" == "0" ]] || fail_reasons+=("poweron_guard_overrun_${guard_overrun:-missing}")
[[ "${secure_exit_overrun}" == "0" ]] || fail_reasons+=("secure_exit_guard_overrun_${secure_exit_overrun:-missing}")
[[ "${create_fb_failures}" == "0" ]] || fail_reasons+=("create_fb_id_failure_count_${create_fb_failures:-missing}")
[[ "${dma_map_failures}" == "0" ]] || fail_reasons+=("dma_buf_map_attachment_failure_count_${dma_map_failures:-missing}")
[[ "${focused_fatal_count}" == "0" ]] || fail_reasons+=("focused_fatal_reset_signal_count_${focused_fatal_count:-missing}")
[[ "${post_thermal_status}" == "0" ]] || fail_reasons+=("post_thermal_status_${post_thermal_status:-missing}")
if ! [[ "${watch_elapsed_seconds}" =~ ^[0-9]+$ ]] || (( watch_elapsed_seconds < min_seconds )); then
  fail_reasons+=("watch_elapsed_seconds_${watch_elapsed_seconds:-missing}_lt_${min_seconds}")
fi

classification="prime_m9053_clean_exit_handoff_allowed"
exit_code=0
fail_reason_text="none"
next_action="freeze_m9053_clean_exit_evidence_then_flash_m9088_for_next_runtime_iteration"
if [[ "${#fail_reasons[@]}" -gt 0 ]]; then
  classification="prime_m9053_clean_exit_handoff_blocked"
  exit_code=10
  fail_reason_text="$(IFS=,; printf '%s' "${fail_reasons[*]}")"
  next_action="do_not_flash_m9088_until_m9053_failure_is_triaged_or_new_guard_passes"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'output_dir=%s\n' "${output_dir}"
  printf 'min_seconds=%s\n' "${min_seconds}"
  printf 'status_helper=%s\n' "${status_helper}"
  printf 'status_env=%s\n' "${status_env}"
  printf 'status_stdout=%s\n' "${status_stdout}"
  printf 'status_stderr=%s\n' "${status_stderr}"
  printf 'status_rc=%s\n' "${status_rc}"
  printf 'status_classification=%s\n' "${status_classification:-missing}"
  printf 'status_reason=%s\n' "${status_reason:-missing}"
  printf 'completed_summary_present=%s\n' "${completed_summary_present:-missing}"
  printf 'completed_classification=%s\n' "${completed_classification:-missing}"
  printf 'watch_classification=%s\n' "${watch_classification:-missing}"
  printf 'runtime_preflight_status=%s\n' "${runtime_preflight_status:-missing}"
  printf 'player_seen=%s\n' "${player_seen:-missing}"
  printf 'watch_elapsed_seconds=%s\n' "${watch_elapsed_seconds:-missing}"
  printf 'normal_use_hours=%s\n' "${normal_use_hours:-missing}"
  printf 'summary_normal_use_hours=%s\n' "${summary_normal_use_hours:-missing}"
  printf 'player_first_seen_time=%s\n' "${watch_player_first_seen:-missing}"
  printf 'player_last_seen_time=%s\n' "${watch_player_last_seen:-missing}"
  printf 'exit_detected_time=%s\n' "${watch_exit_detected:-missing}"
  printf 'machine_transition_classification=%s\n' "${watch_machine_transition:-missing}"
  printf 'authoritative_reboot_or_restart_detected=%s\n' "${authoritative_restart:-missing}"
  printf 'adb_loss_seen=%s\n' "${adb_loss_seen:-missing}"
  printf 'boot_id_changed=%s\n' "${boot_id_changed:-missing}"
  printf 'surfaceflinger_pid_changed=%s\n' "${sf_pid_changed:-missing}"
  printf 'composer_pid_changed=%s\n' "${composer_pid_changed:-missing}"
  printf 'system_server_pid_changed=%s\n' "${system_server_pid_changed:-missing}"
  printf 'poweron_guard_overrun_force_clear_signal_count=%s\n' "${guard_overrun:-missing}"
  printf 'secure_exit_guard_overrun_signal_count=%s\n' "${secure_exit_overrun:-missing}"
  printf 'create_fb_id_failure_count=%s\n' "${create_fb_failures:-missing}"
  printf 'dma_buf_map_attachment_failure_count=%s\n' "${dma_map_failures:-missing}"
  printf 'focused_fatal_reset_signal_count=%s\n' "${focused_fatal_count:-missing}"
  printf 'post_thermal_status=%s\n' "${post_thermal_status:-missing}"
  printf 'final_focus=%q\n' "${watch_final_focus:-missing}"
  printf 'fail_reasons=%s\n' "${fail_reason_text}"
  printf 'next_action=%s\n' "${next_action}"
  printf 'device_operation=offline_artifact_review_only\n'
  printf 'adb_operation=none\n'
  printf 'adb_input_operation=none\n'
  printf 'adb_root_toggle=none\n'
  printf 'reboot_operation=none\n'
  printf 'shutdown_operation=none\n'
  printf 'flash_operation=none\n'
  printf 'packet_write=none\n'
  printf 'gate7_write=none\n'
  printf 'slot_b_recovery_change=none\n'
} | tee "${summary}"

find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z |
  xargs -0 sha256sum >"${output_dir}/sha256.txt"

exit "${exit_code}"
