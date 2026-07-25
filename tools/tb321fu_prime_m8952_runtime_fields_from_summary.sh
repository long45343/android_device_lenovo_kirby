#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m8952_runtime_fields_from_summary.sh --artifact PATH [options]
  tb321fu_prime_m8952_runtime_fields_from_summary.sh --summary FILE [options]

Options:
  --artifact PATH       M8.952 watcher artifact directory, or summary.env.
  --summary FILE        Explicit M8.952 watcher summary.env.
  --output FILE         Write closure runtime fields to FILE. Default: stdout.
  --allow-diagnostic    Emit fields even when the summary is not pass-ready.
  -h, --help            Show this help.

Convert a clean M8.973, M8.985, M9.010, M9.042, M9.088, or M9.245 M8.952-watcher
playback/exit result into the runtime_* fields used by Prime
human_playback_result.env. M9.240 summaries are diagnostic-only after the
human-visible-video negative result; use --allow-diagnostic to emit them for
analysis. Default mode requires non-root ADB, exact PlayerActivity capture,
runtime-specific protected-video signals, a normal exit, and unchanged machine
state. M9.010-family runtimes also require two complete executions of the
formerly deterministic seek and sleep/wake reproducer with bounded PowerOn guard
behavior.
USAGE
}

artifact_path=""
summary_file=""
output_file=""
allow_diagnostic=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact)
      artifact_path="${2:?missing value for --artifact}"
      shift 2
      ;;
    --summary)
      summary_file="${2:?missing value for --summary}"
      shift 2
      ;;
    --output)
      output_file="${2:?missing value for --output}"
      shift 2
      ;;
    --allow-diagnostic)
      allow_diagnostic=1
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

if [[ -n "${artifact_path}" && -n "${summary_file}" ]]; then
  echo "use only one of --artifact or --summary" >&2
  exit 2
fi

if [[ -z "${artifact_path}" && -z "${summary_file}" ]]; then
  echo "--artifact or --summary is required" >&2
  usage >&2
  exit 2
fi

resolve_summary_file() {
  local path="$1"
  if [[ -f "${path}" ]]; then
    printf '%s\n' "${path}"
    return 0
  fi
  if [[ -d "${path}" && -f "${path}/summary.env" ]]; then
    printf '%s\n' "${path}/summary.env"
    return 0
  fi
  return 1
}

if [[ -z "${summary_file}" ]]; then
  if ! summary_file="$(resolve_summary_file "${artifact_path}")"; then
    echo "could not find M8.952 watcher summary.env under ${artifact_path}" >&2
    exit 2
  fi
fi

if [[ ! -f "${summary_file}" ]]; then
  echo "summary file missing: ${summary_file}" >&2
  exit 2
fi

kv_value() {
  local key="$1"
  sed -n "s/^${key}=//p" "${summary_file}" | tail -n 1
}

classification="$(kv_value classification)"
expected_runtime="$(kv_value expected_runtime)"
runtime_preflight_status="$(kv_value runtime_preflight_status)"
runtime_preflight_fail_count="$(kv_value runtime_preflight_fail_count)"
runtime_preflight_warn_count="$(kv_value runtime_preflight_warn_count)"
adb_state="$(kv_value adb_state)"
adb_shell_uid="$(kv_value adb_shell_uid)"
adb_root="$(kv_value adb_root)"
sys_boot_completed="$(kv_value sys_boot_completed)"
slot="$(kv_value slot)"
kernel_release="$(kv_value kernel_release)"
service_sf_present_timestamp="$(kv_value service_sf_present_timestamp)"
tb321fu_present_fence_unreliable="$(kv_value tb321fu_present_fence_unreliable)"
buffer_trace="$(kv_value buffer_trace)"
prepare_trace="$(kv_value prepare_trace)"
sf_disable_protected_client_target="$(kv_value sf_disable_protected_client_target)"
suppress_protected_rgb_gpu_target="$(kv_value suppress_protected_rgb_gpu_target)"
secure_video_gpu_only_sde_fallback="$(kv_value secure_video_gpu_only_sde_fallback)"
secure_video_rgb_hole_punch_hint="$(kv_value secure_video_rgb_hole_punch_hint)"
secure_video_exempt_client_fallback="$(kv_value secure_video_exempt_client_fallback)"
display_service="$(kv_value display_service)"
evidence_use="$(kv_value evidence_use)"
player_seen="$(kv_value player_seen)"
player_first_seen_time="$(kv_value player_first_seen_time)"
player_last_seen_time="$(kv_value player_last_seen_time)"
during_player_collected="$(kv_value during_player_collected)"
during_player_collect_time="$(kv_value during_player_collect_time)"
exit_detected_time="$(kv_value exit_detected_time)"
adb_loss_seen="$(kv_value adb_loss_seen)"
post_reboot_collect_rc="$(kv_value post_reboot_collect_rc)"
secure_count="$(kv_value secure_or_protected_signal_count)"
video_layer_count="$(kv_value video_layer_trace_signal_count)"
exempt_signal_count="$(kv_value secure_video_exempt_signal_count)"
protected_rgb_target_signal_count="$(kv_value protected_rgb_gpu_target_suppression_signal_count)"
gpu_only_fallback_signal_count="$(kv_value gpu_only_fallback_signal_count)"
resource_prepare_error14_count="$(kv_value resource_prepare_error14_count)"
resource_prepare_error0_hw1_count="$(kv_value resource_prepare_error0_hw1_count)"
commit_before_count="$(kv_value commit_before_signal_count)"
commit_after_count="$(kv_value commit_after_signal_count)"
exit_guard_enabled="$(kv_value secure_video_exit_target_guard)"
preclear_before_count="$(kv_value secure_exit_preclear_before_signal_count)"
preclear_after_count="$(kv_value secure_exit_preclear_after_signal_count)"
guard_clear_count="$(kv_value secure_exit_guard_clear_signal_count)"
guard_overrun_count="$(kv_value secure_exit_guard_overrun_signal_count)"
drm_import_failure_count="$(kv_value drm_prime_fd_to_handle_failure_count)"
create_fb_failure_count="$(kv_value create_fb_id_failure_count)"
dma_buf_map_failure_count="$(kv_value dma_buf_map_attachment_failure_count)"
invalid_present_fence_count="$(kv_value invalid_present_fence_count)"
bad_display_signal_count="$(kv_value bad_display_signal_count)"
display_power_off_count="$(kv_value display_power_off_signal_count)"
machine_transition_classification="$(kv_value machine_transition_classification)"
boot_id_changed="$(kv_value boot_id_changed)"
surfaceflinger_pid_changed="$(kv_value surfaceflinger_pid_changed)"
composer_pid_changed="$(kv_value composer_pid_changed)"
system_server_pid_changed="$(kv_value system_server_pid_changed)"
initial_boot_id="$(kv_value initial_boot_id)"
final_boot_id="$(kv_value final_boot_id)"
initial_surfaceflinger_pid="$(kv_value initial_surfaceflinger_pid)"
final_surfaceflinger_pid="$(kv_value final_surfaceflinger_pid)"
initial_composer_pid="$(kv_value initial_composer_pid)"
final_composer_pid="$(kv_value final_composer_pid)"
initial_system_server_pid="$(kv_value initial_system_server_pid)"
final_system_server_pid="$(kv_value final_system_server_pid)"
initial_display_state="$(kv_value initial_display_state)"
final_display_state="$(kv_value final_display_state)"
artifact_dir_value="$(kv_value artifact_dir)"
during_player_dir="$(kv_value during_player_dir)"
live_after_exit_dir="$(kv_value live_after_exit_dir)"
poweron_guard_commit_admission="$(kv_value poweron_guard_commit_admission)"
poweron_guard_max_suppressed_frames="$(kv_value poweron_guard_max_suppressed_frames)"
poweron_guard_arm_count="$(kv_value poweron_guard_arm_signal_count)"
poweron_guard_suppress_count="$(kv_value poweron_guard_suppress_signal_count)"
poweron_guard_clear_count="$(kv_value poweron_guard_clear_signal_count)"
poweron_guard_target_mismatch_count="$(kv_value poweron_guard_target_mismatch_signal_count)"
poweron_guard_target_phase_offset_count="$(kv_value poweron_guard_target_phase_offset_signal_count)"
poweron_guard_security_mismatch_count="$(kv_value poweron_guard_security_mismatch_signal_count)"
poweron_guard_overrun_count="$(kv_value poweron_guard_overrun_force_clear_signal_count)"
poweron_guard_completed_wake_count="$(kv_value poweron_guard_completed_wake_count)"
poweron_guard_final_frames_csv="$(kv_value poweron_guard_final_suppressed_frames_csv)"
poweron_guard_max_final_frames="$(kv_value poweron_guard_max_final_suppressed_frames)"
poweron_guard_clear_reasons_csv="$(kv_value poweron_guard_clear_reasons_csv)"
poweron_guard_incomplete_arm_count="$(kv_value poweron_guard_incomplete_arm_count)"
authoritative_restart_detected="$(kv_value authoritative_reboot_or_restart_detected)"
focused_fatal_reset_count="$(kv_value focused_fatal_reset_signal_count)"

if [[ -z "${artifact_dir_value}" ]]; then
  artifact_dir_value="$(cd "$(dirname "${summary_file}")" && pwd)"
fi
if [[ -z "${during_player_dir}" ]]; then
  during_player_dir="${artifact_dir_value}/during_player"
fi
if [[ -z "${live_after_exit_dir}" ]]; then
  live_after_exit_dir="${artifact_dir_value}/live_after_exit"
fi

raw_log="${artifact_dir_value}/logcat_stream_threadtime.txt"
surface_dump="${during_player_dir}/surfaceflinger.txt"
surface_layers="${during_player_dir}/surfaceflinger_layers.txt"

count_matches() {
  local pattern="$1"
  shift
  local total=0 file count
  for file in "$@"; do
    [[ -s "${file}" ]] || continue
    count="$(grep -Eic "${pattern}" "${file}" || true)"
    total=$((total + count))
  done
  printf '%s\n' "${total}"
}

count_log_window_matches() {
  local pattern="$1"
  local start="$2"
  local end="$3"
  local file="$4"
  [[ -s "${file}" && -n "${start}" && -n "${end}" ]] || {
    printf '0\n'
    return
  }
  awk -v re="${pattern}" -v start="${start}" -v end="${end}" '
    {
      timestamp = substr($0, 1, 18)
      if (timestamp >= start && timestamp <= end && $0 ~ re) {
        count++
      }
    }
    END { print count + 0 }
  ' "${file}"
}

grep_count() {
  local pattern="$1"
  local file="$2"
  if [[ -s "${file}" ]]; then
    grep -a -Eci "${pattern}" "${file}" 2>/dev/null || true
  else
    printf '0\n'
  fi
}

poweron_guard_wake_metrics() {
  local file="$1"
  if [[ ! -s "${file}" ]]; then
    printf '0\tnone\t0\tnone\t0\n'
    return
  fi

  awk '
    /TB321FU_POWER_ON_GUARD phase=arm/ {
      if (armed) incomplete++
      armed = 1
      suppressed = 0
      next
    }
    armed && /TB321FU_POWER_ON_GUARD phase=suppress/ {
      if (match($0, /[[:space:]]suppressed_frames=[0-9]+/)) {
        value = substr($0, RSTART, RLENGTH)
        sub(/^[[:space:]]*suppressed_frames=/, "", value)
        suppressed = value + 0
      }
      next
    }
    armed && /TB321FU_POWER_ON_GUARD phase=clear/ {
      reason = "unknown"
      if (match($0, /reason=[a-z_]+/)) {
        reason = substr($0, RSTART, RLENGTH)
        sub(/^reason=/, "", reason)
      }
      completed++
      frames = frames (frames == "" ? "" : ",") suppressed
      reasons = reasons (reasons == "" ? "" : ",") reason
      if (suppressed > max_suppressed) max_suppressed = suppressed
      armed = 0
      suppressed = 0
    }
    END {
      if (armed) incomplete++
      if (frames == "") frames = "none"
      if (reasons == "") reasons = "none"
      printf "%d\t%s\t%d\t%s\t%d\n", completed, frames, max_suppressed,
             reasons, incomplete
    }
  ' "${file}"
}

exact_seek_metrics() {
  local file="$1"
  if [[ ! -s "${file}" ]]; then
    printf '0\t0\n'
    return
  fi

  awk '
    /SDK[.]Player[.]seek[(][0-9]+[)]/ {
      value = $0
      sub(/^.*SDK[.]Player[.]seek[(]/, "", value)
      sub(/[)].*$/, "", value)
      positions[++count] = value + 0
    }
    END {
      matched = 0
      for (base = 1; base + 5 <= count; base += 6) {
        valid = positions[base] < positions[base + 1] &&
                positions[base + 1] < positions[base + 2] &&
                positions[base + 2] > positions[base + 3] &&
                positions[base + 3] > positions[base + 4] &&
                positions[base + 4] > positions[base + 5]
        for (i = base + 1; i <= base + 5 && valid; i++) {
          delta = positions[i] - positions[i - 1]
          if (delta < 0) delta = -delta
          if (delta < 5000 || delta > 15000) valid = 0
        }
        if (valid) matched++
      }
      printf "%d\t%d\n", count, matched
    }
  ' "${file}"
}

player_window_start=""
player_window_end=""
if [[ -n "${player_first_seen_time}" && -n "${exit_detected_time}" ]]; then
  player_window_start="$(date -d "${player_first_seen_time} - 10 seconds" '+%m-%d %H:%M:%S' 2>/dev/null || true)"
  player_window_end="$(date -d "${exit_detected_time} + 1 second" '+%m-%d %H:%M:%S' 2>/dev/null || true)"
fi

player_surface_count="$(
  count_matches \
    'SurfaceView\[com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity\]|RequestedLayerState\{([[:xdigit:]]+[[:space:]]+)?com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity#[0-9]+[[:space:]]|Layer \[[0-9]+\] com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity#[0-9]+|Output Layer .*com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity#[0-9]+|name:VRI\[PlayerActivity\].*w/h:1600x2560' \
    "${surface_layers}" "${surface_dump}"
)"
secure_decoder_count="$(count_log_window_matches 'c2[.]qti[.][^[:space:]]*decoder[.]secure' "${player_window_start}" "${player_window_end}" "${raw_log}")"
widevine_l1_count="$(count_log_window_matches 'WIDEVINE.*LEVEL_1|opened_security_level=5.*requested_security_level=6' "${player_window_start}" "${player_window_end}" "${raw_log}")"
fully_downloaded_count="$(count_log_window_matches 'StartPlayback subtype: FullyDownloaded|eventSubtype.?:.?FullyDownloaded' "${player_window_start}" "${player_window_end}" "${raw_log}")"
streaming_delivery_count="$(count_log_window_matches 'StopPlayback.*deliveryType.?:.?streaming.*eventSubtype.?:.?Streaming' "${player_window_start}" "${player_window_end}" "${raw_log}")"
atomic_commit_failure_count="$(count_matches 'AtomicCommit.*(fail|error)|DRMAtomicReq::Commit.*(fail|error)' "${raw_log}")"

guard_metrics_derivation="summary"
if [[ -z "${poweron_guard_completed_wake_count}" ||
      -z "${poweron_guard_final_frames_csv}" ||
      -z "${poweron_guard_max_final_frames}" ||
      -z "${poweron_guard_clear_reasons_csv}" ||
      -z "${poweron_guard_incomplete_arm_count}" ]]; then
  guard_metrics_derivation="raw_log_backfill"
  guard_metrics="$(poweron_guard_wake_metrics "${raw_log}")"
  IFS=$'\t' read -r poweron_guard_completed_wake_count \
    poweron_guard_final_frames_csv poweron_guard_max_final_frames \
    poweron_guard_clear_reasons_csv poweron_guard_incomplete_arm_count \
    <<<"${guard_metrics}"
fi

[[ -n "${poweron_guard_arm_count}" ]] || poweron_guard_arm_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=arm' "${raw_log}")"
[[ -n "${poweron_guard_suppress_count}" ]] || poweron_guard_suppress_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=suppress' "${raw_log}")"
[[ -n "${poweron_guard_clear_count}" ]] || poweron_guard_clear_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=clear' "${raw_log}")"
[[ -n "${poweron_guard_target_mismatch_count}" ]] || poweron_guard_target_mismatch_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=target_mismatch' "${raw_log}")"
[[ -n "${poweron_guard_target_phase_offset_count}" ]] || poweron_guard_target_phase_offset_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=target_phase_offset' "${raw_log}")"
[[ -n "${poweron_guard_security_mismatch_count}" ]] || poweron_guard_security_mismatch_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=security_mismatch' "${raw_log}")"
[[ -n "${poweron_guard_overrun_count}" ]] || poweron_guard_overrun_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=guard_overrun_force_clear' "${raw_log}")"
[[ -n "${focused_fatal_reset_count}" ]] || focused_fatal_reset_count="$(grep_count 'Fatal signal [0-9]+|Watchdog.*(killing|KILLING).*system|watchdog bite|Kernel panic|reboot: Restarting system|Restarting system with command|Subsys.*(restart|fatal)|SSR.*(restart|fatal)' "${raw_log}")"

if [[ -z "${authoritative_restart_detected}" ]]; then
  authoritative_restart_detected=0
  if [[ "${boot_id_changed}" == "1" ||
        "${surfaceflinger_pid_changed}" == "1" ||
        "${composer_pid_changed}" == "1" ||
        "${system_server_pid_changed}" == "1" ]]; then
    authoritative_restart_detected=1
  fi
fi

if [[ "${expected_runtime}" == "m9010" || "${expected_runtime}" == "m9042" ||
      "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
      "${expected_runtime}" == "m9240" || "${expected_runtime}" == "m9245" ]]; then
  guard_metrics_derivation="raw_log_recomputed"
  guard_metrics="$(poweron_guard_wake_metrics "${raw_log}")"
  IFS=$'\t' read -r poweron_guard_completed_wake_count \
    poweron_guard_final_frames_csv poweron_guard_max_final_frames \
    poweron_guard_clear_reasons_csv poweron_guard_incomplete_arm_count \
    <<<"${guard_metrics}"
  poweron_guard_arm_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=arm' "${raw_log}")"
  poweron_guard_suppress_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=suppress' "${raw_log}")"
  poweron_guard_clear_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=clear' "${raw_log}")"
  poweron_guard_target_mismatch_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=target_mismatch' "${raw_log}")"
  poweron_guard_target_phase_offset_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=target_phase_offset' "${raw_log}")"
  poweron_guard_security_mismatch_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=security_mismatch' "${raw_log}")"
  poweron_guard_overrun_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=guard_overrun_force_clear' "${raw_log}")"
  focused_fatal_reset_count="$(grep_count 'Fatal signal [0-9]+|Watchdog.*(killing|KILLING).*system|watchdog bite|Kernel panic|reboot: Restarting system|Restarting system with command|Subsys.*(restart|fatal)|SSR.*(restart|fatal)' "${raw_log}")"
  authoritative_restart_detected=0
  if [[ "${boot_id_changed}" == "1" ||
        "${surfaceflinger_pid_changed}" == "1" ||
        "${composer_pid_changed}" == "1" ||
        "${system_server_pid_changed}" == "1" ]]; then
    authoritative_restart_detected=1
  fi
fi

exact_cycle_count=0
exact_forward_seek_count=0
exact_backward_seek_count=0
exact_sleep_wake_count=0
exact_player_focus_after_wake_count=0
exact_ordered_operation_count=0
for operation_log in "${artifact_dir_value}"/cycle*_operation.log; do
  [[ -s "${operation_log}" ]] || continue
  cycle_forward_count="$(grep_count '^forward_[123]=' "${operation_log}")"
  cycle_backward_count="$(grep_count '^backward_[123]=' "${operation_log}")"
  cycle_power_off_count="$(grep_count '^power_off_send=' "${operation_log}")"
  cycle_power_on_count="$(grep_count '^power_on_send=' "${operation_log}")"
  cycle_focus_count="$(grep_count 'com[.]amazon[.]avod[.]thirdpartyclient/com[.]amazon[.]avod[.]app[.]PlayerActivity' "${operation_log}")"
  cycle_ordered="$(awk '
    state == 0 && /^start=/ { state=1; next }
    state == 1 && /^forward_1=/ { state=2; next }
    state == 2 && /^forward_2=/ { state=3; next }
    state == 3 && /^forward_3=/ { state=4; next }
    state == 4 && /^backward_1=/ { state=5; next }
    state == 5 && /^backward_2=/ { state=6; next }
    state == 6 && /^backward_3=/ { state=7; next }
    state == 7 && /^power_off_send=/ { state=8; next }
    state == 8 && /^power_on_send=/ { state=9; next }
    state == 9 && /^post_wait=/ { state=10; next }
    state == 10 && /com[.]amazon[.]avod[.]thirdpartyclient\/com[.]amazon[.]avod[.]app[.]PlayerActivity/ { state=11; next }
    END { print state == 11 ? 1 : 0 }
  ' "${operation_log}")"
  if [[ "${cycle_forward_count}" == "3" && "${cycle_backward_count}" == "3" &&
        "${cycle_power_off_count}" == "1" && "${cycle_power_on_count}" == "1" &&
        "${cycle_ordered}" == "1" ]]; then
    exact_cycle_count=$((exact_cycle_count + 1))
  fi
  exact_forward_seek_count=$((exact_forward_seek_count + cycle_forward_count))
  exact_backward_seek_count=$((exact_backward_seek_count + cycle_backward_count))
  if [[ "${cycle_power_off_count}" == "1" && "${cycle_power_on_count}" == "1" ]]; then
    exact_sleep_wake_count=$((exact_sleep_wake_count + 1))
  fi
  if [[ "${cycle_focus_count}" == "1" ]]; then
    exact_player_focus_after_wake_count=$((exact_player_focus_after_wake_count + 1))
  fi
  exact_ordered_operation_count=$((exact_ordered_operation_count + cycle_ordered))
done
exact_seek_result="$(exact_seek_metrics "${raw_log}")"
IFS=$'\t' read -r exact_seek_position_count exact_seek_direction_pattern_count \
  <<<"${exact_seek_result}"
exact_forward_seek_label_count="$(grep_count 'Seek 10 seconds forward' "${raw_log}")"

pass_ready=1
fail_reason=()

fail_field() {
  local name="$1"
  local actual="$2"
  local expected="$3"
  pass_ready=0
  fail_reason+=("${name}=${actual:-missing}:expected_${expected}")
}

require_exact() {
  local name="$1"
  local actual="$2"
  local expected="$3"
  if [[ "${actual}" != "${expected}" ]]; then
    fail_field "${name}" "${actual}" "${expected}"
  fi
}

require_nonempty() {
  local name="$1"
  local actual="$2"
  if [[ -z "${actual}" ]]; then
    fail_field "${name}" "${actual}" "nonempty"
  fi
}

require_positive() {
  local name="$1"
  local actual="$2"
  if ! [[ "${actual}" =~ ^[1-9][0-9]*$ ]]; then
    fail_field "${name}" "${actual}" "positive_integer"
  fi
}

require_equal_nonempty() {
  local name="$1"
  local left="$2"
  local right="$3"
  if [[ -z "${left}" || -z "${right}" || "${left}" != "${right}" ]]; then
    fail_field "${name}" "${left:-missing}_to_${right:-missing}" "equal_nonempty"
  fi
}

require_integer_range() {
  local name="$1"
  local actual="$2"
  local minimum="$3"
  local maximum="$4"
  if ! [[ "${actual}" =~ ^[0-9]+$ ]] ||
     ((actual < minimum || actual > maximum)); then
    fail_field "${name}" "${actual}" "integer_${minimum}_through_${maximum}"
  fi
}

require_guard_clear_reasons() {
  local actual="$1"
  local reason
  IFS=, read -r -a reasons <<<"${actual}"
  if [[ "${#reasons[@]}" != "2" ]]; then
    fail_field "poweron_guard_clear_reasons_csv" "${actual}" "two_supported_reasons"
    return
  fi
  for reason in "${reasons[@]}"; do
    case "${reason}" in
      consistent_fresh_protected_pipeline|unprotected_target) ;;
      *)
        fail_field "poweron_guard_clear_reason" "${reason}" "supported_reason"
        ;;
    esac
  done
}

require_exact "classification" "${classification}" "prime_m8952_crash_watch_player_exit_live_collect"
case "${expected_runtime}" in
  m8973|m8985|m9010|m9042|m9053|m9088|m9240|m9245) ;;
  *) fail_field "expected_runtime" "${expected_runtime}" "m8973_m8985_m9010_m9042_m9053_m9088_m9240_or_m9245" ;;
esac
if [[ "${expected_runtime}" == "m9240" ]]; then
  fail_field "expected_runtime" "${expected_runtime}" "diagnostic_only_after_human_video_negative_M9.242"
fi
require_exact "runtime_preflight_status" "${runtime_preflight_status}" "pass"
require_exact "runtime_preflight_fail_count" "${runtime_preflight_fail_count}" "0"
require_exact "runtime_preflight_warn_count" "${runtime_preflight_warn_count}" "0"
require_exact "adb_state" "${adb_state}" "device"
require_exact "adb_shell_uid" "${adb_shell_uid}" "2000"
case "${adb_root}" in
  ""|0|false|n|no) ;;
  *) fail_field "adb_root" "${adb_root}" "disabled_or_empty" ;;
esac
require_exact "sys_boot_completed" "${sys_boot_completed}" "1"
require_exact "slot" "${slot}" "_a"
require_exact "kernel_release" "${kernel_release}" "6.1.112"
require_exact "display_service" "${display_service}" "running"
require_exact "evidence_use" "${evidence_use}" "diagnostic_crash_rootcause_only"
require_exact "player_seen" "${player_seen}" "1"
require_nonempty "player_first_seen_time" "${player_first_seen_time}"
require_nonempty "player_last_seen_time" "${player_last_seen_time}"
require_exact "during_player_collected" "${during_player_collected}" "1"
require_nonempty "during_player_collect_time" "${during_player_collect_time}"
require_nonempty "exit_detected_time" "${exit_detected_time}"
require_exact "adb_loss_seen" "${adb_loss_seen}" "0"
require_exact "post_reboot_collect_rc" "${post_reboot_collect_rc}" "not_run"
case "${expected_runtime}" in
  m8973)
    require_exact "buffer_trace" "${buffer_trace}" "1"
    require_exact "secure_video_exempt_client_fallback" "${secure_video_exempt_client_fallback}" "1"
    require_positive "secure_or_protected_signal_count" "${secure_count}"
    require_positive "video_layer_trace_signal_count" "${video_layer_count}"
    require_positive "commit_before_signal_count" "${commit_before_count}"
    require_positive "commit_after_signal_count" "${commit_after_count}"
    if [[ "${commit_before_count}" != "${commit_after_count}" ]]; then
      fail_field "commit_pairing" "${commit_before_count:-missing}_to_${commit_after_count:-missing}" "matched_positive"
    fi
    ;;
  m8985|m9010|m9042|m9053|m9088|m9240|m9245)
    require_exact "buffer_trace" "${buffer_trace}" "0"
    if [[ "${expected_runtime}" == "m9042" || "${expected_runtime}" == "m9053" ||
          "${expected_runtime}" == "m9088" || "${expected_runtime}" == "m9240" ||
          "${expected_runtime}" == "m9245" ]]; then
      require_exact "secure_video_exempt_client_fallback" "${secure_video_exempt_client_fallback}" "1"
    else
      require_exact "secure_video_exempt_client_fallback" "${secure_video_exempt_client_fallback}" "0"
    fi
    if [[ "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
          "${expected_runtime}" == "m9240" ]]; then
      require_exact "sf_disable_protected_client_target" "${sf_disable_protected_client_target}" "1"
      require_exact "suppress_protected_rgb_gpu_target" "${suppress_protected_rgb_gpu_target}" "1"
    fi
    if [[ "${expected_runtime}" == "m9245" ]]; then
      require_exact "sf_disable_protected_client_target" "${sf_disable_protected_client_target}" "0"
      require_exact "suppress_protected_rgb_gpu_target" "${suppress_protected_rgb_gpu_target}" "0"
      require_exact "secure_video_gpu_only_sde_fallback" "${secure_video_gpu_only_sde_fallback}" "0"
      require_exact "secure_video_rgb_hole_punch_hint" "${secure_video_rgb_hole_punch_hint}" "0"
    fi
    if [[ "${expected_runtime}" == "m9053" ]]; then
      require_positive "protected_rgb_gpu_target_suppression_signal_count" "${protected_rgb_target_signal_count}"
    elif [[ "${expected_runtime}" == "m9088" ]]; then
      require_integer_range "protected_rgb_gpu_target_suppression_signal_count" "${protected_rgb_target_signal_count}" 0 999999999
    fi
    if [[ "${expected_runtime}" == "m9088" ]]; then
      require_exact "service_sf_present_timestamp" "${service_sf_present_timestamp}" "0"
      require_exact "tb321fu_present_fence_unreliable" "${tb321fu_present_fence_unreliable}" "1"
      require_exact "invalid_present_fence_count" "${invalid_present_fence_count}" "0"
      require_exact "bad_display_signal_count" "${bad_display_signal_count}" "0"
    fi
    if [[ "${expected_runtime}" == "m9245" ]]; then
      require_exact "prepare_trace" "${prepare_trace}" "0"
      require_exact "service_sf_present_timestamp" "${service_sf_present_timestamp}" "0"
      require_exact "tb321fu_present_fence_unreliable" "${tb321fu_present_fence_unreliable}" "1"
      require_exact "resource_prepare_error14_count" "${resource_prepare_error14_count}" "0"
      require_exact "protected_rgb_gpu_target_suppression_signal_count" "${protected_rgb_target_signal_count}" "0"
      require_exact "gpu_only_fallback_signal_count" "${gpu_only_fallback_signal_count}" "0"
      require_exact "invalid_present_fence_count" "${invalid_present_fence_count}" "0"
      require_exact "bad_display_signal_count" "${bad_display_signal_count}" "0"
    fi
    if [[ "${expected_runtime}" == "m9240" ]]; then
      require_exact "prepare_trace" "${prepare_trace}" "0"
      require_exact "service_sf_present_timestamp" "${service_sf_present_timestamp}" "0"
      require_exact "tb321fu_present_fence_unreliable" "${tb321fu_present_fence_unreliable}" "1"
      require_exact "secure_video_gpu_only_sde_fallback" "${secure_video_gpu_only_sde_fallback}" "1"
      require_positive "runtime_protected_layer_signal_count" "${secure_count}"
      require_positive "gpu_only_fallback_signal_count" "${gpu_only_fallback_signal_count}"
      require_exact "resource_prepare_error14_count" "${resource_prepare_error14_count}" "0"
      require_exact "protected_rgb_gpu_target_suppression_signal_count" "${protected_rgb_target_signal_count}" "0"
      require_exact "invalid_present_fence_count" "${invalid_present_fence_count}" "0"
      require_exact "bad_display_signal_count" "${bad_display_signal_count}" "0"
    fi
    require_exact "secure_video_exit_target_guard" "${exit_guard_enabled}" "1"
    require_positive "player_surface_signal_count" "${player_surface_count}"
    require_positive "secure_decoder_signal_count" "${secure_decoder_count}"
    require_positive "secure_exit_preclear_before_signal_count" "${preclear_before_count}"
    require_positive "secure_exit_preclear_after_signal_count" "${preclear_after_count}"
    if [[ "${preclear_before_count}" != "${preclear_after_count}" ]]; then
      fail_field "secure_exit_preclear_pairing" \
        "${preclear_before_count:-missing}_to_${preclear_after_count:-missing}" \
        "matched_positive"
    fi
    require_positive "secure_exit_guard_clear_signal_count" "${guard_clear_count}"
    require_exact "secure_exit_guard_overrun_signal_count" "${guard_overrun_count}" "0"
    require_exact "drm_prime_fd_to_handle_failure_count" "${drm_import_failure_count}" "0"
    require_exact "create_fb_id_failure_count" "${create_fb_failure_count}" "0"
    require_exact "dma_buf_map_attachment_failure_count" "${dma_buf_map_failure_count}" "0"
    require_exact "atomic_commit_failure_count" "${atomic_commit_failure_count}" "0"
    if [[ "${expected_runtime}" == "m8985" ]]; then
      require_positive "widevine_l1_signal_count" "${widevine_l1_count}"
    else
      require_exact "poweron_guard_commit_admission" "${poweron_guard_commit_admission}" "1"
      require_exact "poweron_guard_max_suppressed_frames" "${poweron_guard_max_suppressed_frames}" "18"
      require_exact "poweron_guard_arm_signal_count" "${poweron_guard_arm_count}" "2"
      if [[ "${expected_runtime}" == "m9245" ]]; then
        require_exact "poweron_guard_suppress_signal_count" "${poweron_guard_suppress_count}" "0"
      else
        require_positive "poweron_guard_suppress_signal_count" "${poweron_guard_suppress_count}"
      fi
      require_exact "poweron_guard_clear_signal_count" "${poweron_guard_clear_count}" "2"
      require_exact "poweron_guard_target_mismatch_signal_count" "${poweron_guard_target_mismatch_count}" "0"
      require_positive "poweron_guard_target_phase_offset_signal_count" "${poweron_guard_target_phase_offset_count}"
      if [[ "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
            "${expected_runtime}" == "m9240" || "${expected_runtime}" == "m9245" ]]; then
        require_integer_range "poweron_guard_security_mismatch_signal_count" "${poweron_guard_security_mismatch_count}" 0 36
      else
        require_integer_range "poweron_guard_security_mismatch_signal_count" "${poweron_guard_security_mismatch_count}" 0 2
      fi
      if [[ "${expected_runtime}" == "m9240" ]]; then
        require_exact "poweron_guard_overrun_force_clear_signal_count" "${poweron_guard_overrun_count}" "2"
      else
        require_exact "poweron_guard_overrun_force_clear_signal_count" "${poweron_guard_overrun_count}" "0"
      fi
      require_exact "poweron_guard_completed_wake_count" "${poweron_guard_completed_wake_count}" "2"
      if [[ "${expected_runtime}" == "m9245" ]]; then
        require_exact "poweron_guard_max_final_suppressed_frames" "${poweron_guard_max_final_frames}" "0"
      elif [[ "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
            "${expected_runtime}" == "m9240" ]]; then
        require_integer_range "poweron_guard_max_final_suppressed_frames" "${poweron_guard_max_final_frames}" 1 18
      else
        require_integer_range "poweron_guard_max_final_suppressed_frames" "${poweron_guard_max_final_frames}" 1 4
      fi
      if [[ "${expected_runtime}" == "m9240" ]]; then
        require_exact "poweron_guard_final_suppressed_frames_csv" "${poweron_guard_final_frames_csv}" "18,18"
        require_exact "poweron_guard_clear_reasons_csv" "${poweron_guard_clear_reasons_csv}" "guard_overrun_force_clear,guard_overrun_force_clear"
      elif [[ "${expected_runtime}" == "m9245" ]]; then
        require_exact "poweron_guard_final_suppressed_frames_csv" "${poweron_guard_final_frames_csv}" "0,0"
        require_exact "poweron_guard_clear_reasons_csv" "${poweron_guard_clear_reasons_csv}" "unprotected_target,unprotected_target"
      else
        require_guard_clear_reasons "${poweron_guard_clear_reasons_csv}"
      fi
      require_exact "poweron_guard_incomplete_arm_count" "${poweron_guard_incomplete_arm_count}" "0"
      require_exact "authoritative_reboot_or_restart_detected" "${authoritative_restart_detected}" "0"
      require_exact "focused_fatal_reset_signal_count" "${focused_fatal_reset_count}" "0"
      require_exact "exact_reproducer_completed_cycle_count" "${exact_cycle_count}" "2"
      require_exact "exact_reproducer_forward_seek_count" "${exact_forward_seek_count}" "6"
      require_exact "exact_reproducer_backward_seek_count" "${exact_backward_seek_count}" "6"
      require_exact "exact_reproducer_sleep_wake_count" "${exact_sleep_wake_count}" "2"
      require_exact "exact_reproducer_player_focus_after_wake_count" "${exact_player_focus_after_wake_count}" "2"
      require_exact "exact_reproducer_ordered_operation_count" "${exact_ordered_operation_count}" "2"
      if [[ "${expected_runtime}" != "m9240" && "${expected_runtime}" != "m9245" ]]; then
        require_exact "exact_reproducer_seek_position_count" "${exact_seek_position_count}" "12"
        require_exact "exact_reproducer_seek_direction_pattern_count" "${exact_seek_direction_pattern_count}" "2"
        require_exact "exact_reproducer_forward_seek_label_count" "${exact_forward_seek_label_count}" "6"
      fi
      if [[ "${fully_downloaded_count}" =~ ^[1-9][0-9]*$ && "${streaming_delivery_count}" == "0" ]]; then
        require_positive "widevine_l1_signal_count" "${widevine_l1_count}"
      elif [[ "${fully_downloaded_count}" == "0" && "${streaming_delivery_count}" =~ ^[1-9][0-9]*$ ]]; then
        :
      else
        fail_field "delivery_mode_signals" "fully_downloaded_${fully_downloaded_count}_streaming_${streaming_delivery_count}" "exactly_one_mode"
      fi
    fi
    ;;
esac
if [[ "${expected_runtime}" == "m9010" || "${expected_runtime}" == "m9042" ||
      "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
      "${expected_runtime}" == "m9240" || "${expected_runtime}" == "m9245" ]]; then
  require_positive "display_power_off_signal_count" "${display_power_off_count}"
  require_exact "machine_transition_classification" "${machine_transition_classification}" "display_power_transition_without_detected_restart"
else
  require_exact "display_power_off_signal_count" "${display_power_off_count}" "0"
  require_exact "machine_transition_classification" "${machine_transition_classification}" "no_reboot_restart_or_display_poweroff_signal"
fi
require_exact "boot_id_changed" "${boot_id_changed}" "0"
require_exact "surfaceflinger_pid_changed" "${surfaceflinger_pid_changed}" "0"
require_exact "composer_pid_changed" "${composer_pid_changed}" "0"
require_exact "system_server_pid_changed" "${system_server_pid_changed}" "0"
require_equal_nonempty "boot_id_continuity" "${initial_boot_id}" "${final_boot_id}"
require_equal_nonempty "surfaceflinger_pid_continuity" "${initial_surfaceflinger_pid}" "${final_surfaceflinger_pid}"
require_equal_nonempty "composer_pid_continuity" "${initial_composer_pid}" "${final_composer_pid}"
require_equal_nonempty "system_server_pid_continuity" "${initial_system_server_pid}" "${final_system_server_pid}"
require_exact "initial_display_state" "${initial_display_state}" "ON"
require_exact "final_display_state" "${final_display_state}" "ON"

required_during_player_files=(
  focus_state.txt
  machine_state.txt
  surfaceflinger.txt
  media_codec.txt
)
if [[ ! -d "${during_player_dir}" ]]; then
  fail_field "during_player_dir" "${during_player_dir}" "existing_directory"
else
  for name in "${required_during_player_files[@]}"; do
    if [[ ! -s "${during_player_dir}/${name}" ]]; then
      fail_field "during_player_file_${name}" "missing_or_empty" "present"
    fi
  done
  if [[ -s "${during_player_dir}/focus_state.txt" ]] &&
     ! grep -q 'com.amazon.avod.thirdpartyclient/com.amazon.avod.app.PlayerActivity' \
       "${during_player_dir}/focus_state.txt"; then
    fail_field "during_player_focus" "not_exact_player_activity" "exact_player_activity"
  fi
fi

required_live_exit_files=(machine_state.txt surfaceflinger.txt activity_activities.txt)
if [[ ! -d "${live_after_exit_dir}" ]]; then
  fail_field "live_after_exit_dir" "${live_after_exit_dir}" "existing_directory"
else
  for name in "${required_live_exit_files[@]}"; do
    if [[ ! -s "${live_after_exit_dir}/${name}" ]]; then
      fail_field "live_after_exit_file_${name}" "missing_or_empty" "present"
    fi
  done
fi

helper_classification="prime_m8952_runtime_fields_pass"
if [[ "${pass_ready}" != "1" ]]; then
  helper_classification="prime_m8952_runtime_fields_not_pass_ready"
fi

normalized_exempt_signal_count="${exempt_signal_count:-0}"
normalized_foreground_status="diagnostic_not_pass_ready"
normalized_foreground_derivation="diagnostic_not_pass_ready"
normalized_acceptance_basis="diagnostic_not_pass_ready"
normalized_adb_root="${adb_root:-empty}"
normalized_commit_pairing="diagnostic_not_matched"
normalized_preclear_pairing="diagnostic_not_matched"

case "${adb_root}" in
  ""|0|false|n|no)
    normalized_adb_root="disabled"
    ;;
esac

if [[ "${expected_runtime}" == "m8985" || "${expected_runtime}" == "m9010" ||
      "${expected_runtime}" == "m9042" || "${expected_runtime}" == "m9053" ||
      "${expected_runtime}" == "m9088" || "${expected_runtime}" == "m9240" ||
      "${expected_runtime}" == "m9245" ]]; then
  if [[ "${preclear_before_count}" =~ ^[1-9][0-9]*$ ]] &&
     [[ "${preclear_before_count}" == "${preclear_after_count}" ]]; then
    normalized_preclear_pairing="matched_positive"
  fi
elif [[ "${commit_before_count}" =~ ^[1-9][0-9]*$ ]] &&
     [[ "${commit_before_count}" == "${commit_after_count}" ]]; then
  normalized_commit_pairing="matched_positive"
fi

if [[ "${pass_ready}" == "1" ]]; then
  normalized_foreground_status="prime_foreground"
  normalized_foreground_derivation="m8952_player_seen_during_player_and_clean_exit"
  if [[ "${expected_runtime}" == "m9088" ]]; then
    normalized_acceptance_basis="m9088_present_fence_disabled_protected_rgb_gpu_target_suppression_poweron_exact_x2_invariants"
  elif [[ "${expected_runtime}" == "m9240" ]]; then
    normalized_acceptance_basis="m9240_gpu_only_secure_video_default_poweron_exact_x2_bounded_overrun_invariants"
  elif [[ "${expected_runtime}" == "m9245" ]]; then
    normalized_acceptance_basis="m9245_protected_client_target_rebaseline_poweron_exact_x2_invariants"
  elif [[ "${expected_runtime}" == "m9053" ]]; then
    normalized_acceptance_basis="m9053_protected_rgb_gpu_target_suppression_poweron_exact_x2_invariants"
  elif [[ "${expected_runtime}" == "m9042" ]]; then
    normalized_acceptance_basis="m9042_poweron_commit_admission_secure_video_exempt_client_fallback_exact_x2_invariants"
  elif [[ "${expected_runtime}" == "m9010" ]]; then
    normalized_acceptance_basis="m9010_poweron_commit_admission_exact_x2_invariants"
  elif [[ "${expected_runtime}" == "m8985" ]]; then
    normalized_acceptance_basis="m8985_secure_exit_guard_invariants"
  else
    normalized_acceptance_basis="m8973_paired_watch_invariants"
  fi
fi

write_fields() {
  cat <<EOF
runtime_evidence_artifact_observed=${artifact_dir_value}
runtime_preflight_status_observed=${runtime_preflight_status:-missing}
runtime_foreground_status_observed=${normalized_foreground_status}
runtime_evidence_use_observed=${evidence_use:-missing}
runtime_collector_classification_observed=${classification:-missing}
runtime_protected_layer_signal_count_observed=${secure_count:-missing}
runtime_expected_runtime_observed=${expected_runtime:-missing}
runtime_foreground_derivation_observed=${normalized_foreground_derivation}
runtime_closure_acceptance_basis_observed=${normalized_acceptance_basis}
runtime_adb_root_observed=${normalized_adb_root}
runtime_service_sf_present_timestamp_observed=${service_sf_present_timestamp:-missing}
runtime_tb321fu_present_fence_unreliable_observed=${tb321fu_present_fence_unreliable:-missing}
runtime_player_first_seen_time_observed=${player_first_seen_time:-missing}
runtime_player_last_seen_time_observed=${player_last_seen_time:-missing}
runtime_during_player_collected_observed=${during_player_collected:-missing}
runtime_exit_detected_time_observed=${exit_detected_time:-missing}
runtime_video_layer_trace_signal_count_observed=${video_layer_count:-missing}
runtime_commit_before_signal_count_observed=${commit_before_count:-missing}
runtime_commit_after_signal_count_observed=${commit_after_count:-missing}
runtime_commit_pairing_observed=${normalized_commit_pairing}
runtime_machine_transition_classification_observed=${machine_transition_classification:-missing}
runtime_adb_loss_seen_observed=${adb_loss_seen:-missing}
runtime_boot_id_changed_observed=${boot_id_changed:-missing}
runtime_surfaceflinger_pid_changed_observed=${surfaceflinger_pid_changed:-missing}
runtime_composer_pid_changed_observed=${composer_pid_changed:-missing}
runtime_system_server_pid_changed_observed=${system_server_pid_changed:-missing}
runtime_buffer_trace_observed=${buffer_trace:-missing}
runtime_prepare_trace_observed=${prepare_trace:-missing}
runtime_sf_disable_protected_client_target_observed=${sf_disable_protected_client_target:-missing}
runtime_suppress_protected_rgb_gpu_target_observed=${suppress_protected_rgb_gpu_target:-missing}
runtime_secure_video_gpu_only_sde_fallback_observed=${secure_video_gpu_only_sde_fallback:-missing}
runtime_secure_video_rgb_hole_punch_hint_observed=${secure_video_rgb_hole_punch_hint:-missing}
runtime_secure_video_exempt_client_fallback_observed=${secure_video_exempt_client_fallback:-missing}
runtime_secure_video_exempt_signal_count_observed=${normalized_exempt_signal_count}
runtime_protected_rgb_gpu_target_suppression_signal_count_observed=${protected_rgb_target_signal_count:-missing}
runtime_gpu_only_fallback_signal_count_observed=${gpu_only_fallback_signal_count:-missing}
runtime_resource_prepare_error14_count_observed=${resource_prepare_error14_count:-missing}
runtime_resource_prepare_error0_hw1_count_observed=${resource_prepare_error0_hw1_count:-missing}
runtime_secure_video_exit_target_guard_observed=${exit_guard_enabled:-missing}
runtime_secure_exit_preclear_before_signal_count_observed=${preclear_before_count:-missing}
runtime_secure_exit_preclear_after_signal_count_observed=${preclear_after_count:-missing}
runtime_secure_exit_preclear_pairing_observed=${normalized_preclear_pairing}
runtime_secure_exit_guard_clear_signal_count_observed=${guard_clear_count:-missing}
runtime_secure_exit_guard_overrun_signal_count_observed=${guard_overrun_count:-missing}
runtime_drm_prime_fd_to_handle_failure_count_observed=${drm_import_failure_count:-missing}
runtime_create_fb_id_failure_count_observed=${create_fb_failure_count:-missing}
runtime_dma_buf_map_attachment_failure_count_observed=${dma_buf_map_failure_count:-missing}
runtime_invalid_present_fence_count_observed=${invalid_present_fence_count:-missing}
runtime_bad_display_signal_count_observed=${bad_display_signal_count:-missing}
runtime_atomic_commit_failure_count_observed=${atomic_commit_failure_count:-missing}
runtime_secure_decoder_signal_count_observed=${secure_decoder_count:-missing}
runtime_widevine_l1_signal_count_observed=${widevine_l1_count:-missing}
runtime_fully_downloaded_signal_count_observed=${fully_downloaded_count:-missing}
runtime_streaming_delivery_signal_count_observed=${streaming_delivery_count:-missing}
runtime_player_surface_signal_count_observed=${player_surface_count:-missing}
runtime_poweron_guard_commit_admission_observed=${poweron_guard_commit_admission:-missing}
runtime_poweron_guard_max_suppressed_frames_observed=${poweron_guard_max_suppressed_frames:-missing}
runtime_poweron_guard_arm_signal_count_observed=${poweron_guard_arm_count:-missing}
runtime_poweron_guard_suppress_signal_count_observed=${poweron_guard_suppress_count:-missing}
runtime_poweron_guard_clear_signal_count_observed=${poweron_guard_clear_count:-missing}
runtime_poweron_guard_target_mismatch_signal_count_observed=${poweron_guard_target_mismatch_count:-missing}
runtime_poweron_guard_target_phase_offset_signal_count_observed=${poweron_guard_target_phase_offset_count:-missing}
runtime_poweron_guard_security_mismatch_signal_count_observed=${poweron_guard_security_mismatch_count:-missing}
runtime_poweron_guard_overrun_force_clear_signal_count_observed=${poweron_guard_overrun_count:-missing}
runtime_poweron_guard_completed_wake_count_observed=${poweron_guard_completed_wake_count:-missing}
runtime_poweron_guard_final_suppressed_frames_csv_observed=${poweron_guard_final_frames_csv:-missing}
runtime_poweron_guard_max_final_suppressed_frames_observed=${poweron_guard_max_final_frames:-missing}
runtime_poweron_guard_clear_reasons_csv_observed=${poweron_guard_clear_reasons_csv:-missing}
runtime_poweron_guard_incomplete_arm_count_observed=${poweron_guard_incomplete_arm_count:-missing}
runtime_poweron_guard_metrics_derivation_observed=${guard_metrics_derivation:-missing}
runtime_authoritative_reboot_or_restart_detected_observed=${authoritative_restart_detected:-missing}
runtime_focused_fatal_reset_signal_count_observed=${focused_fatal_reset_count:-missing}
runtime_exact_reproducer_completed_cycle_count_observed=${exact_cycle_count}
runtime_exact_reproducer_forward_seek_count_observed=${exact_forward_seek_count}
runtime_exact_reproducer_backward_seek_count_observed=${exact_backward_seek_count}
runtime_exact_reproducer_sleep_wake_count_observed=${exact_sleep_wake_count}
runtime_exact_reproducer_player_focus_after_wake_count_observed=${exact_player_focus_after_wake_count}
runtime_exact_reproducer_ordered_operation_count_observed=${exact_ordered_operation_count}
runtime_exact_reproducer_seek_position_count_observed=${exact_seek_position_count}
runtime_exact_reproducer_seek_direction_pattern_count_observed=${exact_seek_direction_pattern_count}
runtime_exact_reproducer_forward_seek_label_count_observed=${exact_forward_seek_label_count}
EOF
}

if [[ "${pass_ready}" != "1" && "${allow_diagnostic}" != "1" ]]; then
  {
    printf 'classification=%s\n' "${helper_classification}"
    printf 'summary_file=%s\n' "${summary_file}"
    printf 'artifact_dir=%s\n' "${artifact_dir_value}"
    printf 'fail_reasons=%s\n' "$(IFS=,; printf '%s' "${fail_reason[*]}")"
  } >&2
  exit 1
fi

if [[ -n "${output_file}" ]]; then
  write_fields >"${output_file}"
  cat <<EOF
classification=${helper_classification}
summary_file=${summary_file}
output=${output_file}
artifact_dir=${artifact_dir_value}
allow_diagnostic=${allow_diagnostic}
EOF
else
  write_fields
fi
