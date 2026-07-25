#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_m9088_present_fence_runtime_check.sh [options]

Options:
  --serial SERIAL        Target serial. Default: HA2C5K1V.
  --output-dir DIR       Write summary and log extracts to DIR.
  --sample-seconds N     Logcat sample window. Default: 60.
  --max-invalid-fence N  Attention threshold for the sample. Default: 0.
  -h, --help

Read-only post-flash check for the M9.088 present-fence-unreliable vendor
candidate. It does not launch apps, press keys, toggle root, clear logcat,
reboot, flash, shut down, write closure-packet evidence, or touch slot-B
Recovery. It samples logcat without clearing it and records identity/properties.
USAGE
}

serial="HA2C5K1V"
output_dir=""
sample_seconds=60
max_invalid_fence=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --sample-seconds)
      sample_seconds="${2:?missing value for --sample-seconds}"
      shift 2
      ;;
    --max-invalid-fence)
      max_invalid_fence="${2:?missing value for --max-invalid-fence}"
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

if [[ ! "${sample_seconds}" =~ ^[0-9]+$ || "${sample_seconds}" -lt 1 ]]; then
  echo "--sample-seconds must be a positive integer" >&2
  exit 2
fi
if [[ ! "${max_invalid_fence}" =~ ^[0-9]+$ ]]; then
  echo "--max-invalid-fence must be a non-negative integer" >&2
  exit 2
fi

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9089_present_fence_runtime_check_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${output_dir}"

summary="${output_dir}/summary.env"
pre_props="${output_dir}/pre_properties.env"
post_props="${output_dir}/post_properties.env"
focus_file="${output_dir}/focus.txt"
sample_log="${output_dir}/logcat_sample_threadtime.txt"
sample_focus="${output_dir}/logcat_sample_focus.txt"

adb_cmd() {
  adb -s "${serial}" "$@"
}

adb_shell() {
  timeout 20s adb -s "${serial}" shell "$@" 2>/dev/null | tr -d '\r' || true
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

count_regex_excluding() {
  local pattern="$1"
  local exclude_pattern="$2"
  local file="$3"
  [[ -f "${file}" ]] || {
    printf '0\n'
    return
  }
  awk -v pattern="${pattern}" -v exclude="${exclude_pattern}" '
    BEGIN { IGNORECASE = 1 }
    $0 ~ pattern && $0 !~ exclude { count++ }
    END { print count + 0 }
  ' "${file}" 2>/dev/null || printf '0\n'
}

collect_props() {
  local file="$1"
  {
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'adb_state=%s\n' "$(adb_cmd get-state 2>/dev/null || true)"
    printf 'adb_shell_uid=%s\n' "$(adb_shell 'id -u' | tail -n 1)"
    printf 'boot_completed=%s\n' "$(adb_shell 'getprop sys.boot_completed' | tail -n 1)"
    printf 'slot=%s\n' "$(adb_shell 'getprop ro.boot.slot_suffix' | tail -n 1)"
    printf 'boot_id=%s\n' "$(adb_shell 'cat /proc/sys/kernel/random/boot_id' | tail -n 1)"
    printf 'surfaceflinger_pid=%s\n' "$(adb_shell 'pidof surfaceflinger' | tail -n 1)"
    printf 'composer_pid=%s\n' "$(adb_shell 'pidof vendor.qti.hardware.display.composer-service' | tail -n 1)"
    printf 'system_server_pid=%s\n' "$(adb_shell 'pidof system_server' | tail -n 1)"
    printf 'service_sf_present_timestamp=%s\n' "$(adb_shell 'getprop service.sf.present_timestamp' | tail -n 1)"
    printf 'tb321fu_present_fence_unreliable=%s\n' "$(adb_shell 'getprop debug.display.tb321fu_present_fence_unreliable' | tail -n 1)"
    printf 'tb321fu_disable_protected_client_target=%s\n' "$(adb_shell 'getprop debug.sf.tb321fu_disable_protected_client_target' | tail -n 1)"
    printf 'tb321fu_suppress_protected_rgb_gpu_target=%s\n' "$(adb_shell 'getprop debug.display.tb321fu_suppress_protected_rgb_gpu_target' | tail -n 1)"
    printf 'thermal_status=%s\n' "$(adb_shell 'cat /sys/class/thermal/thermal_message/sconfig 2>/dev/null || dumpsys thermalservice 2>/dev/null | grep -m1 "Thermal Status" || true' | tail -n 1)"
    printf 'battery_level=%s\n' "$(adb_shell 'cat /sys/class/power_supply/battery/capacity 2>/dev/null' | tail -n 1)"
    printf 'battery_temp_raw=%s\n' "$(adb_shell 'cat /sys/class/power_supply/battery/temp 2>/dev/null' | tail -n 1)"
  } >"${file}"
}

kv_value() {
  local file="$1"
  local key="$2"
  awk -F= -v key="${key}" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' "${file}" 2>/dev/null || true
}

adb_state="$(adb_cmd get-state 2>/dev/null || true)"
if [[ "${adb_state}" != "device" ]]; then
  cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=m9088_present_fence_runtime_check_fail_no_adb
serial=${serial}
adb_state=${adb_state:-missing}
output_dir=${output_dir}
fail_reasons=adb_not_device
attention_reasons=none
device_operation=readonly_adb_state_only
adb_input_operation=none
adb_root_toggle=none
reboot_operation=none
shutdown_operation=none
flash_operation=none
packet_write=none
slot_b_recovery_change=none
EOF
  cat "${summary}"
  exit 1
fi

collect_props "${pre_props}"
logcat_start="$(adb_shell 'date "+%m-%d %H:%M:%S.000"' | tail -n 1)"
sleep "${sample_seconds}"
collect_props "${post_props}"

adb_shell '
  dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" || true
  dumpsys activity activities 2>/dev/null | grep -E "topResumedActivity|ResumedActivity" | head -20 || true
' >"${focus_file}" || true

adb_cmd logcat -d -v threadtime -T "${logcat_start}" >"${sample_log}" 2>"${output_dir}/logcat_sample_stderr.txt" || true
grep -Eai 'Invalid present fence|service.sf.present_timestamp|PRESENT_FENCE|TB321FU_PROTECTED_RGB_TARGET|TB321FU_POWER_ON_GUARD|TB321FU_SECURE_EXIT|drmPrimeFDToHandle|CreateFbId failed|dma_buf_map_attachment failure|BAD_DISPLAY|AtomicCommit|fatal|crash|watchdog|panic|reboot|SurfaceFlinger|composer' \
  "${sample_log}" >"${sample_focus}" 2>/dev/null || true

pre_boot_id="$(kv_value "${pre_props}" boot_id)"
post_boot_id="$(kv_value "${post_props}" boot_id)"
pre_sf_pid="$(kv_value "${pre_props}" surfaceflinger_pid)"
post_sf_pid="$(kv_value "${post_props}" surfaceflinger_pid)"
pre_composer_pid="$(kv_value "${pre_props}" composer_pid)"
post_composer_pid="$(kv_value "${post_props}" composer_pid)"
pre_system_server_pid="$(kv_value "${pre_props}" system_server_pid)"
post_system_server_pid="$(kv_value "${post_props}" system_server_pid)"
present_timestamp="$(kv_value "${post_props}" service_sf_present_timestamp)"
present_fence_prop="$(kv_value "${post_props}" tb321fu_present_fence_unreliable)"
slot="$(kv_value "${post_props}" slot)"
boot_completed="$(kv_value "${post_props}" boot_completed)"
adb_uid="$(kv_value "${post_props}" adb_shell_uid)"

invalid_present_fence_count="$(count_regex 'Invalid present fence' "${sample_log}")"
drm_prime_fd_to_handle_failure_count="$(count_regex 'drmPrimeFDToHandle failed' "${sample_log}")"
create_fb_id_failure_count="$(count_regex 'CreateFbId failed' "${sample_log}")"
dma_buf_map_attachment_failure_count="$(count_regex 'dma_buf_map_attachment failure' "${sample_log}")"
bad_display_signal_count="$(count_regex 'BAD_DISPLAY' "${sample_log}")"
atomic_commit_failure_count="$(count_regex 'AtomicCommit.*(fail|error)|atomic commit.*(fail|error)|commit.*failed' "${sample_log}")"
focused_fatal_reset_signal_count="$(count_regex 'Fatal signal [0-9]+|Watchdog.*(killing|KILLING).*system|watchdog bite|Kernel panic|reboot: Restarting system|Restarting system with command|Subsys.*(restart|fatal)|SSR.*(restart|fatal)' "${sample_log}")"
triage_reboot_crash_keyword_raw_count="$(count_regex 'fatal|crash|watchdog|panic|reboot|subsys' "${sample_log}")"
triage_reboot_crash_keyword_count="$(count_regex_excluding 'fatal|crash|watchdog|panic|reboot|subsys' 'crashlytics|crashhelper|watchdog thread idle|WifiLastResortWatchdog|LastResortWatchdog|preBootScan|preBootScanTimeMs|Have a great day' "${sample_log}")"
protected_rgb_gpu_target_suppression_signal_count="$(count_regex 'TB321FU_PROTECTED_RGB_TARGET.*suppress=1' "${sample_log}")"

fail_reasons=()
attention_reasons=()
[[ "${boot_completed}" == "1" ]] || fail_reasons+=("boot_completed_${boot_completed:-missing}")
[[ "${slot}" == "_a" ]] || fail_reasons+=("slot_${slot:-missing}")
[[ "${present_fence_prop}" == "1" ]] || fail_reasons+=("present_fence_unreliable_prop_${present_fence_prop:-missing}")
[[ "${present_timestamp}" == "0" ]] || fail_reasons+=("service_sf_present_timestamp_${present_timestamp:-missing}")
[[ "${pre_boot_id}" == "${post_boot_id}" ]] || fail_reasons+=("boot_id_changed")
[[ "${pre_sf_pid}" == "${post_sf_pid}" ]] || fail_reasons+=("surfaceflinger_pid_changed")
[[ "${pre_composer_pid}" == "${post_composer_pid}" ]] || fail_reasons+=("composer_pid_changed")
[[ "${pre_system_server_pid}" == "${post_system_server_pid}" ]] || fail_reasons+=("system_server_pid_changed")
[[ "${drm_prime_fd_to_handle_failure_count}" == "0" ]] || fail_reasons+=("drm_prime_fd_to_handle_failure_${drm_prime_fd_to_handle_failure_count}")
[[ "${create_fb_id_failure_count}" == "0" ]] || fail_reasons+=("create_fb_id_failure_${create_fb_id_failure_count}")
[[ "${dma_buf_map_attachment_failure_count}" == "0" ]] || fail_reasons+=("dma_buf_map_attachment_failure_${dma_buf_map_attachment_failure_count}")
[[ "${bad_display_signal_count}" == "0" ]] || fail_reasons+=("bad_display_${bad_display_signal_count}")
[[ "${atomic_commit_failure_count}" == "0" ]] || fail_reasons+=("atomic_commit_failure_${atomic_commit_failure_count}")
[[ "${focused_fatal_reset_signal_count}" == "0" ]] || fail_reasons+=("focused_fatal_reset_${focused_fatal_reset_signal_count}")
(( invalid_present_fence_count <= max_invalid_fence )) ||
  attention_reasons+=("invalid_present_fence_${invalid_present_fence_count}_gt_${max_invalid_fence}")
[[ "${triage_reboot_crash_keyword_count}" == "0" ]] ||
  attention_reasons+=("broad_reboot_crash_keywords_${triage_reboot_crash_keyword_count}")
[[ "${adb_uid}" == "2000" ]] || attention_reasons+=("adb_uid_${adb_uid:-missing}")

classification="m9088_present_fence_runtime_check_pass"
exit_code=0
if (( ${#fail_reasons[@]} > 0 )); then
  classification="m9088_present_fence_runtime_check_fail"
  exit_code=1
elif (( ${#attention_reasons[@]} > 0 )); then
  classification="m9088_present_fence_runtime_check_attention"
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
serial=${serial}
output_dir=${output_dir}
sample_seconds=${sample_seconds}
max_invalid_fence=${max_invalid_fence}
logcat_start=${logcat_start}
pre_properties=${pre_props}
post_properties=${post_props}
focus_file=${focus_file}
sample_log=${sample_log}
sample_focus=${sample_focus}
adb_shell_uid=${adb_uid:-missing}
boot_completed=${boot_completed:-missing}
slot=${slot:-missing}
pre_boot_id=${pre_boot_id:-missing}
post_boot_id=${post_boot_id:-missing}
pre_surfaceflinger_pid=${pre_sf_pid:-missing}
post_surfaceflinger_pid=${post_sf_pid:-missing}
pre_composer_pid=${pre_composer_pid:-missing}
post_composer_pid=${post_composer_pid:-missing}
pre_system_server_pid=${pre_system_server_pid:-missing}
post_system_server_pid=${post_system_server_pid:-missing}
service_sf_present_timestamp=${present_timestamp:-missing}
tb321fu_present_fence_unreliable=${present_fence_prop:-missing}
invalid_present_fence_count=${invalid_present_fence_count}
protected_rgb_gpu_target_suppression_signal_count=${protected_rgb_gpu_target_suppression_signal_count}
drm_prime_fd_to_handle_failure_count=${drm_prime_fd_to_handle_failure_count}
create_fb_id_failure_count=${create_fb_id_failure_count}
dma_buf_map_attachment_failure_count=${dma_buf_map_attachment_failure_count}
bad_display_signal_count=${bad_display_signal_count}
atomic_commit_failure_count=${atomic_commit_failure_count}
focused_fatal_reset_signal_count=${focused_fatal_reset_signal_count}
triage_reboot_crash_keyword_raw_count=${triage_reboot_crash_keyword_raw_count}
triage_reboot_crash_keyword_count=${triage_reboot_crash_keyword_count}
fail_reasons=$(join_csv "${fail_reasons[@]}")
attention_reasons=$(join_csv "${attention_reasons[@]}")
device_operation=readonly_postflash_state_log_sample
adb_input_operation=none
adb_root_toggle=none
reboot_operation=none
shutdown_operation=none
flash_operation=none
packet_write=none
slot_b_recovery_change=none
EOF

find "${output_dir}" -type f ! -name sha256.txt -print0 | sort -z |
  xargs -0 sha256sum >"${output_dir}/sha256.txt"

cat "${summary}"
exit "${exit_code}"
