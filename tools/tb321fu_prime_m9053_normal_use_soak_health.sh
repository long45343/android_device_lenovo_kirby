#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9053_normal_use_soak_health.sh [options]

Options:
  --artifact-dir DIR   M9.053 normal-use soak artifact.
  --output-dir DIR     Write summary and extracts to DIR.
  --status-env FILE    Existing status env to include. Default: <artifact>/status_latest.env.
  -h, --help

Read the current Prime M9.053 normal-use soak artifact and summarize log/timeline
health without using adb, fastboot, app input, root, reboot, flash, logcat clear,
or packet writes. This helper only reads the existing artifact files and writes
its --output-dir.
USAGE
}

artifact_dir="/mnt/ssd2/tb321fu_image_backups/m9069_prime_m9053_normal_use_24h_soak_retry_20260718_050610"
output_dir=""
status_env=""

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
    --status-env)
      status_env="${2:?missing value for --status-env}"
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

[[ -d "${artifact_dir}" ]] || {
  echo "artifact dir missing: ${artifact_dir}" >&2
  exit 2
}

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9087_prime_m9053_normal_use_soak_health_$(date +%Y%m%d_%H%M%S)"
fi
if [[ -z "${status_env}" ]]; then
  status_env="${artifact_dir}/status_latest.env"
fi

watch_dir="${artifact_dir}/prime_watch_m9053_normal_use"
machine_timeline="${watch_dir}/machine_timeline.tsv"
logcat_stream="${watch_dir}/logcat_stream_threadtime.txt"
summary="${output_dir}/summary.env"
mkdir -p "${output_dir}"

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

count_regex() {
  local pattern="$1"
  local file="$2"
  local count=""
  [[ -f "${file}" ]] || {
    printf '0\n'
    return
  }
  count="$(grep -Eai -c -- "${pattern}" "${file}" 2>/dev/null || true)"
  if [[ "${count}" =~ ^[0-9]+$ ]]; then
    printf '%s\n' "${count}"
  else
    printf '0\n'
  fi
}

timeline_field_first() {
  local key="$1"
  [[ -f "${machine_timeline}" ]] || return 0
  awk -v key="${key}" '
    NR > 1 {
      for (i = 1; i <= NF; i++) {
        if ($i ~ "^" key "=") {
          sub("^" key "=", "", $i)
          print $i
          exit
        }
      }
    }
  ' "${machine_timeline}" 2>/dev/null || true
}

timeline_field_last() {
  local key="$1"
  [[ -f "${machine_timeline}" ]] || return 0
  awk -v key="${key}" '
    NR > 1 {
      for (i = 1; i <= NF; i++) {
        if ($i ~ "^" key "=") {
          sub("^" key "=", "", $i)
          value=$i
        }
      }
    }
    END { print value }
  ' "${machine_timeline}" 2>/dev/null || true
}

timeline_unique_count() {
  local key="$1"
  [[ -f "${machine_timeline}" ]] || {
    printf '0\n'
    return
  }
  awk -v key="${key}" '
    NR > 1 {
      for (i = 1; i <= NF; i++) {
        if ($i ~ "^" key "=") {
          sub("^" key "=", "", $i)
          if ($i != "" && $i != "missing" && $i != "none") seen[$i]=1
        }
      }
    }
    END {
      for (v in seen) c++
      print c + 0
    }
  ' "${machine_timeline}" 2>/dev/null || printf '0\n'
}

status_classification="$(kv_value "${status_env}" classification)"
status_reason="$(kv_value "${status_env}" status_reason)"
status_timeline_sample_count="$(kv_value "${status_env}" timeline_sample_count)"
status_elapsed="$(kv_value "${status_env}" timeline_last_elapsed_seconds)"
status_logcat_cap_hit="$(kv_value "${status_env}" logcat_cap_hit)"
status_boot_changed="$(kv_value "${status_env}" timeline_boot_id_changed)"
status_sf_changed="$(kv_value "${status_env}" timeline_surfaceflinger_pid_changed)"
status_composer_changed="$(kv_value "${status_env}" timeline_composer_pid_changed)"
status_system_server_changed="$(kv_value "${status_env}" timeline_system_server_pid_changed)"
status_prime_foreground="$(kv_value "${status_env}" prime_player_foreground)"

timeline_sample_count="$(awk 'NR > 1 && NF { c++ } END { print c + 0 }' "${machine_timeline}" 2>/dev/null || printf '0\n')"
timeline_non_device_sample_count="$(awk -F'\t' 'NR > 1 && NF && $3 != "device" { c++ } END { print c + 0 }' "${machine_timeline}" 2>/dev/null || printf '0\n')"
timeline_last_elapsed="$(awk -F'\t' 'NR > 1 && NF { value=$2 } END { print value }' "${machine_timeline}" 2>/dev/null || true)"
first_boot_id="$(timeline_field_first boot_id)"
last_boot_id="$(timeline_field_last boot_id)"
first_sf_pid="$(timeline_field_first surfaceflinger_pid)"
last_sf_pid="$(timeline_field_last surfaceflinger_pid)"
first_composer_pid="$(timeline_field_first composer_pid)"
last_composer_pid="$(timeline_field_last composer_pid)"
first_system_server_pid="$(timeline_field_first system_server_pid)"
last_system_server_pid="$(timeline_field_last system_server_pid)"
last_wakefulness="$(timeline_field_last wakefulness)"
last_display_state="$(timeline_field_last display_state)"
unique_boot_id_count="$(timeline_unique_count boot_id)"
unique_sf_pid_count="$(timeline_unique_count surfaceflinger_pid)"
unique_composer_pid_count="$(timeline_unique_count composer_pid)"
unique_system_server_pid_count="$(timeline_unique_count system_server_pid)"

logcat_bytes=0
if [[ -f "${logcat_stream}" ]]; then
  logcat_bytes="$(stat -c '%s' "${logcat_stream}" 2>/dev/null || printf '0')"
fi

secure_or_protected_signal_count="$(count_regex 'TB321FU_SECURE_VIDEO|TB321FU_LAYER_TRACE.*(secure=1|protected=1)' "${logcat_stream}")"
video_layer_trace_signal_count="$(count_regex 'TB321FU_LAYER_TRACE.*video=1' "${logcat_stream}")"
protected_rgb_gpu_target_suppression_signal_count="$(count_regex 'TB321FU_PROTECTED_RGB_TARGET.*suppress=1' "${logcat_stream}")"
secure_video_exempt_signal_count="$(count_regex 'TB321FU_SECURE_VIDEO exempted from client fallback' "${logcat_stream}")"
secure_exit_guard_overrun_signal_count="$(count_regex 'TB321FU_SECURE_EXIT phase=guard_overrun' "${logcat_stream}")"
poweron_guard_overrun_force_clear_signal_count="$(count_regex 'TB321FU_POWER_ON_GUARD phase=guard_overrun_force_clear' "${logcat_stream}")"
drm_prime_fd_to_handle_failure_count="$(count_regex 'drmPrimeFDToHandle failed' "${logcat_stream}")"
create_fb_id_failure_count="$(count_regex 'CreateFbId failed' "${logcat_stream}")"
dma_buf_map_attachment_failure_count="$(count_regex 'dma_buf_map_attachment failure' "${logcat_stream}")"
invalid_present_fence_count="$(count_regex 'Invalid present fence' "${logcat_stream}")"
bad_display_signal_count="$(count_regex 'BAD_DISPLAY' "${logcat_stream}")"
atomic_commit_failure_count="$(count_regex 'AtomicCommit.*(fail|error)|atomic commit.*(fail|error)|commit.*failed' "${logcat_stream}")"
focused_fatal_reset_signal_count="$(count_regex 'Fatal signal [0-9]+|Watchdog.*(killing|KILLING).*system|watchdog bite|Kernel panic|reboot: Restarting system|Restarting system with command|Subsys.*(restart|fatal)|SSR.*(restart|fatal)' "${logcat_stream}")"
triage_reboot_crash_keyword_count="$(count_regex 'fatal|crash|watchdog|panic|reboot|subsys' "${logcat_stream}")"

fail_reasons=()
attention_reasons=()
[[ "${timeline_sample_count}" =~ ^[0-9]+$ && "${timeline_sample_count}" -gt 0 ]] || fail_reasons+=("missing_timeline_samples")
[[ -f "${logcat_stream}" ]] || fail_reasons+=("missing_logcat_stream")
[[ "${timeline_non_device_sample_count}" == "0" ]] || fail_reasons+=("timeline_non_device_samples_${timeline_non_device_sample_count}")
[[ "${unique_boot_id_count}" == "1" ]] || fail_reasons+=("boot_id_unique_count_${unique_boot_id_count}")
[[ "${unique_sf_pid_count}" == "1" ]] || fail_reasons+=("surfaceflinger_pid_unique_count_${unique_sf_pid_count}")
[[ "${unique_composer_pid_count}" == "1" ]] || fail_reasons+=("composer_pid_unique_count_${unique_composer_pid_count}")
[[ "${unique_system_server_pid_count}" == "1" ]] || fail_reasons+=("system_server_pid_unique_count_${unique_system_server_pid_count}")
[[ "${status_boot_changed:-0}" == "0" ]] || fail_reasons+=("status_boot_id_changed_${status_boot_changed}")
[[ "${status_sf_changed:-0}" == "0" ]] || fail_reasons+=("status_surfaceflinger_pid_changed_${status_sf_changed}")
[[ "${status_composer_changed:-0}" == "0" ]] || fail_reasons+=("status_composer_pid_changed_${status_composer_changed}")
[[ "${status_system_server_changed:-0}" == "0" ]] || fail_reasons+=("status_system_server_pid_changed_${status_system_server_changed}")
[[ "${status_logcat_cap_hit:-no}" != "yes" ]] || fail_reasons+=("logcat_cap_hit")
[[ "${secure_exit_guard_overrun_signal_count}" == "0" ]] || fail_reasons+=("secure_exit_guard_overrun_${secure_exit_guard_overrun_signal_count}")
[[ "${poweron_guard_overrun_force_clear_signal_count}" == "0" ]] || fail_reasons+=("poweron_guard_overrun_${poweron_guard_overrun_force_clear_signal_count}")
[[ "${drm_prime_fd_to_handle_failure_count}" == "0" ]] || fail_reasons+=("drm_prime_fd_to_handle_failure_${drm_prime_fd_to_handle_failure_count}")
[[ "${create_fb_id_failure_count}" == "0" ]] || fail_reasons+=("create_fb_id_failure_${create_fb_id_failure_count}")
[[ "${dma_buf_map_attachment_failure_count}" == "0" ]] || fail_reasons+=("dma_buf_map_attachment_failure_${dma_buf_map_attachment_failure_count}")
[[ "${focused_fatal_reset_signal_count}" == "0" ]] || fail_reasons+=("focused_fatal_reset_${focused_fatal_reset_signal_count}")
[[ "${atomic_commit_failure_count}" == "0" ]] || fail_reasons+=("atomic_commit_failure_${atomic_commit_failure_count}")
[[ "${bad_display_signal_count}" == "0" ]] || fail_reasons+=("bad_display_${bad_display_signal_count}")

case "${status_classification}" in
  prime_m9053_normal_use_soak_status_running_ok|\
  prime_m9053_normal_use_soak_status_completed_pass|\
  prime_m9053_normal_use_soak_status_completed_precursor)
    ;;
  "")
    attention_reasons+=("missing_status_env_classification")
    ;;
  *)
    attention_reasons+=("status_${status_classification}")
    ;;
esac
[[ "${status_prime_foreground:-unknown}" == "yes" || "${status_prime_foreground:-unknown}" == "unknown" ]] ||
  attention_reasons+=("prime_player_foreground_${status_prime_foreground}")
[[ "${invalid_present_fence_count}" == "0" ]] || attention_reasons+=("invalid_present_fence_${invalid_present_fence_count}")
[[ "${triage_reboot_crash_keyword_count}" == "0" ]] || attention_reasons+=("broad_reboot_crash_keywords_${triage_reboot_crash_keyword_count}")

classification="prime_m9053_normal_use_soak_health_clean_so_far"
exit_code=0
if (( ${#fail_reasons[@]} > 0 )); then
  classification="prime_m9053_normal_use_soak_health_fail_signal"
  exit_code=1
elif (( ${#attention_reasons[@]} > 0 )); then
  classification="prime_m9053_normal_use_soak_health_attention"
  exit_code=10
fi

join_csv() {
  local IFS=,
  if (($#)); then
    printf '%s' "$*"
  else
    printf 'none'
  fi
}

cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=${classification}
artifact_dir=${artifact_dir}
output_dir=${output_dir}
status_env=${status_env}
status_classification=${status_classification:-missing}
status_reason=${status_reason:-missing}
status_timeline_sample_count=${status_timeline_sample_count:-missing}
status_elapsed_seconds=${status_elapsed:-missing}
status_prime_player_foreground=${status_prime_foreground:-missing}
status_logcat_cap_hit=${status_logcat_cap_hit:-missing}
watch_dir=${watch_dir}
machine_timeline=${machine_timeline}
logcat_stream=${logcat_stream}
logcat_stream_bytes=${logcat_bytes}
timeline_sample_count=${timeline_sample_count}
timeline_non_device_sample_count=${timeline_non_device_sample_count}
timeline_last_elapsed_seconds=${timeline_last_elapsed:-missing}
first_boot_id=${first_boot_id:-missing}
last_boot_id=${last_boot_id:-missing}
unique_boot_id_count=${unique_boot_id_count}
first_surfaceflinger_pid=${first_sf_pid:-missing}
last_surfaceflinger_pid=${last_sf_pid:-missing}
unique_surfaceflinger_pid_count=${unique_sf_pid_count}
first_composer_pid=${first_composer_pid:-missing}
last_composer_pid=${last_composer_pid:-missing}
unique_composer_pid_count=${unique_composer_pid_count}
first_system_server_pid=${first_system_server_pid:-missing}
last_system_server_pid=${last_system_server_pid:-missing}
unique_system_server_pid_count=${unique_system_server_pid_count}
last_wakefulness=${last_wakefulness:-missing}
last_display_state=${last_display_state:-missing}
secure_or_protected_signal_count=${secure_or_protected_signal_count}
video_layer_trace_signal_count=${video_layer_trace_signal_count}
protected_rgb_gpu_target_suppression_signal_count=${protected_rgb_gpu_target_suppression_signal_count}
secure_video_exempt_signal_count=${secure_video_exempt_signal_count}
secure_exit_guard_overrun_signal_count=${secure_exit_guard_overrun_signal_count}
poweron_guard_overrun_force_clear_signal_count=${poweron_guard_overrun_force_clear_signal_count}
drm_prime_fd_to_handle_failure_count=${drm_prime_fd_to_handle_failure_count}
create_fb_id_failure_count=${create_fb_id_failure_count}
dma_buf_map_attachment_failure_count=${dma_buf_map_attachment_failure_count}
invalid_present_fence_count=${invalid_present_fence_count}
bad_display_signal_count=${bad_display_signal_count}
atomic_commit_failure_count=${atomic_commit_failure_count}
focused_fatal_reset_signal_count=${focused_fatal_reset_signal_count}
triage_reboot_crash_keyword_count=${triage_reboot_crash_keyword_count}
fail_reasons=$(join_csv "${fail_reasons[@]}")
attention_reasons=$(join_csv "${attention_reasons[@]}")
device_operation=none
adb_operation=none
adb_input_operation=none
adb_root_toggle=none
build_operation=none
flash_operation=none
reboot_operation=none
shutdown_operation=none
packet_write=none
slot_b_recovery_change=none
EOF

find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z |
  xargs -0 sha256sum >"${output_dir}/sha256.txt"

cat "${summary}"
exit "${exit_code}"
