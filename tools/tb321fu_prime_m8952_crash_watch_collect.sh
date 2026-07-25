#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m8952_crash_watch_collect.sh [options]

Options:
  --serial SERIAL          target serial. default: HA2C5K1V
  --artifact-dir DIR       output directory. default under /mnt/ssd2/tb321fu_image_backups
  --timeout-seconds N      total wait/watch timeout. default: 900
  --interval-seconds N     foreground poll interval. default: 2
  --exit-grace-seconds N   delay after PlayerActivity leaves foreground. default: 3
  --post-reboot-timeout-seconds N
                           wait for adb/boot after an adb-loss event. default: 240
  --max-logcat-bytes N     stop the host logcat stream at this size. default: 536870912
  --logcat-mode MODE       full | prime-longrun. default: full
  --expected-runtime NAME  m8909 | m8909-exact | m8935 | m8963 | m8966 | m8969 | m8970 | m8973 | m8985 | m9007 | m9008 | m9009 | m9010 | m9042 | m9053 | m9088 | m9240 | m9244 | m9245 | none. default: m8909
  --collect-on-timeout     if PlayerActivity was seen, collect live state on timeout
  --allow-adb-root-invalid-capture
                           allow diagnostic capture when adb root is enabled
  --allow-runtime-mismatch-diagnostic
                           continue even if the selected runtime preflight fails
  -h, --help               show this help

Read-only M8.952 Prime crash watch for the video-visible M8.909-style branch.
Start this before the human begins protected Prime Video playback. It keeps a
host-side logcat stream open, records the foreground/focus timeline, detects
PlayerActivity exit or adb loss, and pairs the result with live or post-reboot
display evidence. Each poll also records boot identity, uptime, the display
stack PIDs, wakefulness, and display state so a kernel reboot, service restart,
and display-only power cycle can be distinguished.

This does not launch apps, stop apps, press keys, toggle root, reboot, flash,
set properties, clear logcat, or write device data.

M9.011 renamed broad crash/color keyword counters to triage_* fields. Cross-era
summary consumers must accept both the historical and current field names.
USAGE
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/m8952_prime_video_visible_crash_watch_$(date +%Y%m%d_%H%M%S)"
timeout_seconds="900"
interval_seconds="2"
exit_grace_seconds="3"
post_reboot_timeout_seconds="240"
max_logcat_bytes="536870912"
logcat_mode="full"
expected_runtime="m8909"
collect_on_timeout="0"
allow_adb_root_invalid_capture="0"
allow_runtime_mismatch_diagnostic="0"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

require_positive_integer() {
  local name="$1"
  local value="$2"
  if ! [[ "${value}" =~ ^[0-9]+$ ]] || [[ "${value}" -lt 1 ]]; then
    echo "${name} must be a positive integer" >&2
    exit 2
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --timeout-seconds)
      timeout_seconds="${2:?missing value for --timeout-seconds}"
      require_positive_integer "--timeout-seconds" "${timeout_seconds}"
      shift 2
      ;;
    --interval-seconds)
      interval_seconds="${2:?missing value for --interval-seconds}"
      require_positive_integer "--interval-seconds" "${interval_seconds}"
      shift 2
      ;;
    --exit-grace-seconds)
      exit_grace_seconds="${2:?missing value for --exit-grace-seconds}"
      require_positive_integer "--exit-grace-seconds" "${exit_grace_seconds}"
      shift 2
      ;;
    --post-reboot-timeout-seconds)
      post_reboot_timeout_seconds="${2:?missing value for --post-reboot-timeout-seconds}"
      require_positive_integer "--post-reboot-timeout-seconds" "${post_reboot_timeout_seconds}"
      shift 2
      ;;
    --max-logcat-bytes)
      max_logcat_bytes="${2:?missing value for --max-logcat-bytes}"
      require_positive_integer "--max-logcat-bytes" "${max_logcat_bytes}"
      shift 2
      ;;
    --logcat-mode)
      logcat_mode="${2:?missing value for --logcat-mode}"
      shift 2
      ;;
    --expected-runtime)
      expected_runtime="${2:?missing value for --expected-runtime}"
      shift 2
      ;;
    --collect-on-timeout)
      collect_on_timeout="1"
      shift
      ;;
    --allow-adb-root-invalid-capture)
      allow_adb_root_invalid_capture="1"
      shift
      ;;
    --allow-runtime-mismatch-diagnostic)
      allow_runtime_mismatch_diagnostic="1"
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

case "${expected_runtime}" in
  m8909|m8909-exact|m8935|m8963|m8966|m8969|m8970|m8973|m8985|m9007|m9008|m9009|m9010|m9042|m9053|m9088|m9240|m9244|m9245|none)
    ;;
  *)
    echo "unknown --expected-runtime: ${expected_runtime}" >&2
    usage >&2
    exit 2
    ;;
esac

case "${logcat_mode}" in
  full|prime-longrun)
    ;;
  *)
    echo "unknown --logcat-mode: ${logcat_mode}" >&2
    usage >&2
    exit 2
    ;;
esac

mkdir -p "${artifact_dir}"

adb_cmd() {
  adb -s "${serial}" "$@"
}

adb_shell() {
  timeout 15s adb -s "${serial}" shell "$@" 2>/dev/null | tr -d '\r' || true
}

capture_host() {
  local out="$1"
  shift
  {
    printf '# %s\n' "$(basename "${out}")"
    printf '# %s\n\n' "$(date -Is)"
    "$@"
  } >"${out}" 2>&1 || true
}

capture_shell() {
  local out="$1"
  shift
  {
    printf '# %s\n' "$(basename "${out}")"
    printf '# %s\n\n' "$(date -Is)"
    adb_shell "$@" 2>&1 || true
  } >"${out}"
}

host_focus_filter() {
  local src="$1"
  local dst="$2"
  local pattern="$3"
  local context="${4:-6}"
  local tail_lines="${5:-1000}"

  {
    printf '# %s\n' "$(basename "${dst}")"
    printf '# %s\n\n' "$(date -Is)"
    if [[ -s "${src}" ]]; then
      if command -v rg >/dev/null 2>&1; then
        rg -a -i -C "${context}" -e "${pattern}" "${src}" | tail -n "${tail_lines}" || true
      else
        grep -a -Ei -C "${context}" "${pattern}" "${src}" | tail -n "${tail_lines}" || true
      fi
    fi
  } >"${dst}" 2>&1 || true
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
      if (armed) {
        incomplete++
      }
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
      if (suppressed > max_suppressed) {
        max_suppressed = suppressed
      }
      armed = 0
      suppressed = 0
    }
    END {
      if (armed) {
        incomplete++
      }
      if (frames == "") {
        frames = "none"
      }
      if (reasons == "") {
        reasons = "none"
      }
      printf "%d\t%s\t%d\t%s\t%d\n", completed, frames, max_suppressed,
             reasons, incomplete
    }
  ' "${file}"
}

focus_log="${artifact_dir}/foreground_watch.log"
focus_last="${artifact_dir}/foreground_last_state.txt"
machine_timeline="${artifact_dir}/machine_timeline.tsv"
summary="${artifact_dir}/summary.env"
logcat_stream="${artifact_dir}/logcat_stream_threadtime.txt"
logcat_stderr="${artifact_dir}/logcat_stream_stderr.txt"
logcat_focus="${artifact_dir}/logcat_prime_display_focus.txt"
live_after_exit_dir="${artifact_dir}/live_after_exit"
during_player_dir="${artifact_dir}/during_player"
post_reboot_dir="${artifact_dir}/post_reboot_collect"
post_reboot_stdout="${artifact_dir}/post_reboot_collect_stdout.txt"
post_reboot_stderr="${artifact_dir}/post_reboot_collect_stderr.txt"
post_reboot_root_command="${artifact_dir}/post_reboot_collect_root_command.sh"
triage_command="${artifact_dir}/prime_post_reboot_triage_command.sh"
logcat_pid=""
logcat_stream_state="not_started"

cleanup() {
  if [[ -n "${logcat_pid}" ]] && kill -0 "${logcat_pid}" 2>/dev/null; then
    kill "${logcat_pid}" 2>/dev/null || true
    wait "${logcat_pid}" 2>/dev/null || true
  fi
}
trap cleanup EXIT

start_logcat_stream() {
  case "${logcat_mode}" in
    full)
      adb -s "${serial}" logcat -v threadtime -T 1 -b main,system,crash,events,kernel \
        >"${logcat_stream}" 2>"${logcat_stderr}" &
      ;;
    prime-longrun)
      adb -s "${serial}" logcat -v threadtime -T 1 -b main,system,crash,events,kernel \
        'SDM:W' 'SurfaceFlinger:W' 'AmazonVideo:W' 'MediaCodec:W' \
        'MediaDrm:W' 'AndroidRuntime:V' 'DEBUG:V' 'Watchdog:V' 'libc:W' \
        '*:S' >"${logcat_stream}" 2>"${logcat_stderr}" &
      ;;
  esac
  logcat_pid="$!"
  logcat_stream_state="running"
}

write_post_reboot_commands() {
  cat >"${post_reboot_root_command}" <<EOF
#!/usr/bin/env bash
set -euo pipefail
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_evidence_plan.sh \\
  --scenario post-reboot-collect \\
  --serial ${serial} \\
  --artifact-dir ${artifact_dir}/post_reboot_collect_root \\
  --adb-root-for-pstore
EOF
  chmod +x "${post_reboot_root_command}"

  cat >"${triage_command}" <<EOF
#!/usr/bin/env bash
set -euo pipefail
device/lenovo/kirby/tools/tb321fu_prime_static_reboot_triage.sh \\
  --artifact-dir ${post_reboot_dir}
EOF
  chmod +x "${triage_command}"
}

capture_focus_state() {
  adb_shell '
    {
      dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" || true
      dumpsys activity activities 2>/dev/null | grep -E "topResumedActivity|ResumedActivity|mResumedActivity" || true
    } | head -n 100
  '
}

capture_machine_state() {
  adb_shell '
    boot_id="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || true)"
    uptime_seconds="$(cut -d" " -f1 /proc/uptime 2>/dev/null || true)"
    sf_pid="$(pidof /system/bin/surfaceflinger 2>/dev/null || pidof surfaceflinger 2>/dev/null || true)"
    composer_pid="$(pidof vendor.qti.hardware.display.composer-service 2>/dev/null || pidof android.hardware.graphics.composer3-service.qti 2>/dev/null || true)"
    system_server_pid="$(pidof system_server 2>/dev/null || true)"
    wakefulness="$(dumpsys power 2>/dev/null | sed -n "s/.*mWakefulness=\([^[:space:]]*\).*/\1/p" | head -n 1)"
    display_state="$(dumpsys display 2>/dev/null | sed -n "s/.*mState=\([^,[:space:]]*\).*/\1/p" | head -n 1)"
    printf "boot_id=%s\tuptime_seconds=%s\tsurfaceflinger_pid=%s\tcomposer_pid=%s\tsystem_server_pid=%s\twakefulness=%s\tdisplay_state=%s\n" \
      "${boot_id}" "${uptime_seconds}" "${sf_pid}" "${composer_pid}" \
      "${system_server_pid}" "${wakefulness}" "${display_state}"
  '
}

is_prime_player_foreground() {
  local focus_text="$1"
  grep -Eq 'com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity' \
    <<<"${focus_text}"
}

is_prime_app_foreground() {
  local focus_text="$1"
  grep -Eq 'com\.amazon\.avod\.thirdpartyclient' <<<"${focus_text}"
}

root_enabled() {
  case "${adb_root}" in
    1|true|y|yes)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

runtime_fail_detail_append() {
  local name="$1"
  local expected="$2"
  local actual="$3"
  local detail="${name}:expected_${expected}_actual_${actual:-empty}"
  runtime_preflight_fail_count=$((runtime_preflight_fail_count + 1))
  if [[ "${runtime_preflight_details}" == "none" ]]; then
    runtime_preflight_details="${detail}"
  else
    runtime_preflight_details="${runtime_preflight_details},${detail}"
  fi
}

runtime_warn_detail_append() {
  local name="$1"
  local expected="$2"
  local actual="$3"
  local detail="${name}:expected_${expected}_actual_${actual:-empty}"
  runtime_preflight_warn_count=$((runtime_preflight_warn_count + 1))
  if [[ "${runtime_preflight_warnings}" == "none" ]]; then
    runtime_preflight_warnings="${detail}"
  else
    runtime_preflight_warnings="${runtime_preflight_warnings},${detail}"
  fi
}

require_runtime_value() {
  local name="$1"
  local expected="$2"
  local actual="$3"
  if [[ "${actual}" != "${expected}" ]]; then
    runtime_fail_detail_append "${name}" "${expected}" "${actual}"
  fi
}

warn_runtime_value() {
  local name="$1"
  local expected="$2"
  local actual="$3"
  if [[ "${actual}" != "${expected}" ]]; then
    runtime_warn_detail_append "${name}" "${expected}" "${actual}"
  fi
}

collect_runtime_state() {
  adb_state="$(adb_cmd get-state 2>&1 || true)"
  adb_shell_uid="missing"
  sys_boot_completed="missing"
  slot="missing"
  adb_root="missing"
  kernel_release="missing"
  kernel_version="missing"
  service_sf_present_timestamp="missing"
  tb321fu_present_fence_unreliable="missing"
  sf_client_target_trace="missing"
  sf_disable_protected_client_target="missing"
  suppress_protected_rgb_gpu_target="missing"
  secure_video_gpu_only_sde_fallback="missing"
  secure_video_rgb_hole_punch_hint="missing"
  buffer_trace="missing"
  prepare_trace="missing"
  client_target_trace="missing"
  commit_trace="missing"
  force_client_target_split="missing"
  force_split_trace="missing"
  fullscreen_only="missing"
  windowed_guard="missing"
  overlay_guard="missing"
  overlay_cover_percent="missing"
  overlay_hold_frames="missing"
  prepare_guard="missing"
  transition_validate="missing"
  enter_frames="missing"
  exit_frames="missing"
  exit_client_frames="missing"
  exit_client_compose="missing"
  overlay_blocks_sde="missing"
  secure_video_exempt_client_fallback="missing"
  secure_video_exit_target_guard="missing"
  poweroff_preclear_sync="missing"
  poweroff_nullcommit_sync="missing"
  poweron_nullcommit_sync="missing"
  poweron_protected_target_guard="missing"
  poweron_guard_commit_admission="missing"
  poweron_guard_max_suppressed_frames="missing"
  identity_color_transform_no_latch="missing"
  display_service="missing"
  color_manager_sha256="missing"
  digital_dimming_sha256="missing"
  stock_tinyxml_sha256="missing"
  color_config_sha256="missing"
  prime_pid=""
  boot_id="missing"
  uptime_seconds="missing"
  surfaceflinger_pid="missing"
  composer_pid="missing"
  system_server_pid="missing"
  wakefulness="missing"
  display_state="missing"

  if [[ "${adb_state}" != "device" ]]; then
    return
  fi

  adb_shell_uid="$(adb_shell id -u | tail -n 1)"
  sys_boot_completed="$(adb_shell getprop sys.boot_completed | tail -n 1)"
  slot="$(adb_shell getprop ro.boot.slot_suffix | tail -n 1)"
  adb_root="$(adb_shell getprop service.adb.root | tail -n 1)"
  kernel_release="$(adb_shell uname -r | tail -n 1)"
  kernel_version="$(adb_shell uname -v | tail -n 1)"
  service_sf_present_timestamp="$(adb_shell getprop service.sf.present_timestamp | tail -n 1)"
  tb321fu_present_fence_unreliable="$(adb_shell getprop debug.display.tb321fu_present_fence_unreliable | tail -n 1)"
  sf_client_target_trace="$(adb_shell getprop debug.sf.client_target_trace | tail -n 1)"
  sf_disable_protected_client_target="$(adb_shell getprop debug.sf.tb321fu_disable_protected_client_target | tail -n 1)"
  suppress_protected_rgb_gpu_target="$(adb_shell getprop debug.display.tb321fu_suppress_protected_rgb_gpu_target | tail -n 1)"
  secure_video_gpu_only_sde_fallback="$(adb_shell getprop debug.display.tb321fu_secure_video_gpu_only_sde_fallback | tail -n 1)"
  secure_video_rgb_hole_punch_hint="$(adb_shell getprop debug.display.tb321fu_secure_video_rgb_hole_punch_hint | tail -n 1)"
  buffer_trace="$(adb_shell getprop debug.display.tb321fu_buffer_trace | tail -n 1)"
  prepare_trace="$(adb_shell getprop debug.display.tb321fu_prepare_trace | tail -n 1)"
  client_target_trace="$(adb_shell getprop debug.display.tb321fu_client_target_trace | tail -n 1)"
  commit_trace="$(adb_shell getprop debug.display.tb321fu_commit_trace | tail -n 1)"
  force_client_target_split="$(adb_shell getprop debug.display.tb321fu_force_client_target_split | tail -n 1)"
  force_split_trace="$(adb_shell getprop debug.display.tb321fu_force_split_trace | tail -n 1)"
  fullscreen_only="$(adb_shell getprop debug.display.tb321fu_secure_video_fullscreen_only | tail -n 1)"
  windowed_guard="$(adb_shell getprop debug.display.tb321fu_secure_video_windowed_guard | tail -n 1)"
  overlay_guard="$(adb_shell getprop debug.display.tb321fu_secure_video_overlay_guard | tail -n 1)"
  overlay_cover_percent="$(adb_shell getprop debug.display.tb321fu_secure_video_overlay_cover_percent | tail -n 1)"
  overlay_hold_frames="$(adb_shell getprop debug.display.tb321fu_secure_video_overlay_hold_frames | tail -n 1)"
  prepare_guard="$(adb_shell getprop debug.display.tb321fu_secure_video_prepare_guard | tail -n 1)"
  transition_validate="$(adb_shell getprop debug.display.tb321fu_secure_video_transition_validate | tail -n 1)"
  enter_frames="$(adb_shell getprop debug.display.tb321fu_secure_video_enter_validate_frames | tail -n 1)"
  exit_frames="$(adb_shell getprop debug.display.tb321fu_secure_video_exit_validate_frames | tail -n 1)"
  exit_client_frames="$(adb_shell getprop debug.display.tb321fu_secure_video_exit_client_frames | tail -n 1)"
  exit_client_compose="$(adb_shell getprop debug.display.tb321fu_secure_video_exit_client_compose | tail -n 1)"
  overlay_blocks_sde="$(adb_shell getprop debug.display.tb321fu_secure_video_overlay_blocks_sde | tail -n 1)"
  secure_video_exempt_client_fallback="$(adb_shell getprop debug.display.tb321fu_secure_video_exempt_client_fallback | tail -n 1)"
  secure_video_exit_target_guard="$(adb_shell getprop debug.display.tb321fu_secure_video_exit_target_guard | tail -n 1)"
  poweroff_preclear_sync="$(adb_shell getprop debug.display.tb321fu_poweroff_preclear_sync | tail -n 1)"
  poweroff_nullcommit_sync="$(adb_shell getprop debug.display.tb321fu_poweroff_nullcommit_sync | tail -n 1)"
  poweron_nullcommit_sync="$(adb_shell getprop debug.display.tb321fu_poweron_nullcommit_sync | tail -n 1)"
  poweron_protected_target_guard="$(adb_shell getprop debug.display.tb321fu_poweron_protected_target_guard | tail -n 1)"
  poweron_guard_commit_admission="$(adb_shell getprop debug.display.tb321fu_poweron_guard_commit_admission | tail -n 1)"
  poweron_guard_max_suppressed_frames="$(adb_shell getprop debug.display.tb321fu_poweron_guard_max_suppressed_frames | tail -n 1)"
  identity_color_transform_no_latch="$(adb_shell getprop debug.display.tb321fu_identity_color_transform_no_latch | tail -n 1)"
  display_service="$(adb_shell getprop init.svc.display_aidl_service | tail -n 1)"
  color_manager_sha256="$(adb_shell sha256sum /vendor/lib64/libsnapdragoncolor-manager.so | awk '{print $1}' | tail -n 1)"
  digital_dimming_sha256="$(adb_shell sha256sum /vendor/lib64/libdigital-dimming.so | awk '{print $1}' | tail -n 1)"
  stock_tinyxml_sha256="$(adb_shell sha256sum /vendor/lib64/libtxml2stk.so | awk '{print $1}' | tail -n 1)"
  color_config_sha256="$(adb_shell sha256sum /vendor/etc/snapdragon_color_libs_config.xml | awk '{print $1}' | tail -n 1)"
  prime_pid="$(adb_shell pidof com.amazon.avod.thirdpartyclient | tail -n 1)"
  boot_id="$(adb_shell cat /proc/sys/kernel/random/boot_id | tail -n 1)"
  uptime_seconds="$(adb_shell 'read -r up rest < /proc/uptime; printf "%s\n" "${up}"' | tail -n 1)"
  surfaceflinger_pid="$(adb_shell 'pidof /system/bin/surfaceflinger 2>/dev/null || pidof surfaceflinger 2>/dev/null || true' | tail -n 1)"
  composer_pid="$(adb_shell 'pidof vendor.qti.hardware.display.composer-service 2>/dev/null || pidof android.hardware.graphics.composer3-service.qti 2>/dev/null || true' | tail -n 1)"
  system_server_pid="$(adb_shell 'pidof system_server 2>/dev/null || true' | tail -n 1)"
  wakefulness="$(adb_shell 'dumpsys power 2>/dev/null | sed -n "s/.*mWakefulness=\([^[:space:]]*\).*/\1/p" | head -n 1' | tail -n 1)"
  display_state="$(adb_shell 'dumpsys display 2>/dev/null | sed -n "s/.*mState=\([^,[:space:]]*\).*/\1/p" | head -n 1' | tail -n 1)"
}

run_runtime_preflight() {
  runtime_preflight_status="pass"
  runtime_preflight_fail_count="0"
  runtime_preflight_warn_count="0"
  runtime_preflight_details="none"
  runtime_preflight_warnings="none"

  require_runtime_value "adb_state" "device" "${adb_state}"
  require_runtime_value "adb_shell_uid" "2000" "${adb_shell_uid}"
  require_runtime_value "sys_boot_completed" "1" "${sys_boot_completed}"
  require_runtime_value "slot" "_a" "${slot}"

  case "${expected_runtime}" in
    m8909)
      require_runtime_value "fullscreen_only" "0" "${fullscreen_only}"
      require_runtime_value "windowed_guard" "1" "${windowed_guard}"
      require_runtime_value "overlay_guard" "1" "${overlay_guard}"
      require_runtime_value "overlay_cover_percent" "1" "${overlay_cover_percent}"
      require_runtime_value "overlay_hold_frames" "45" "${overlay_hold_frames}"
      require_runtime_value "prepare_guard" "1" "${prepare_guard}"
      require_runtime_value "transition_validate" "1" "${transition_validate}"
      require_runtime_value "enter_frames" "2" "${enter_frames}"
      require_runtime_value "exit_frames" "8" "${exit_frames}"
      require_runtime_value "exit_client_frames" "90" "${exit_client_frames}"
      require_runtime_value "poweroff_nullcommit_sync" "1" "${poweroff_nullcommit_sync}"
      require_runtime_value "sf_disable_protected_client_target" "0" "${sf_disable_protected_client_target}"
      ;;
    m8909-exact)
      require_runtime_value "kernel_release" "6.1.112" "${kernel_release}"
      require_runtime_value "sf_client_target_trace" "1" "${sf_client_target_trace}"
      require_runtime_value "sf_disable_protected_client_target" "" "${sf_disable_protected_client_target}"
      require_runtime_value "buffer_trace" "0" "${buffer_trace}"
      require_runtime_value "prepare_trace" "" "${prepare_trace}"
      require_runtime_value "client_target_trace" "" "${client_target_trace}"
      require_runtime_value "force_client_target_split" "1" "${force_client_target_split}"
      require_runtime_value "force_split_trace" "0" "${force_split_trace}"
      require_runtime_value "fullscreen_only" "0" "${fullscreen_only}"
      require_runtime_value "windowed_guard" "1" "${windowed_guard}"
      require_runtime_value "overlay_guard" "1" "${overlay_guard}"
      require_runtime_value "overlay_cover_percent" "1" "${overlay_cover_percent}"
      require_runtime_value "overlay_hold_frames" "45" "${overlay_hold_frames}"
      require_runtime_value "prepare_guard" "1" "${prepare_guard}"
      require_runtime_value "transition_validate" "1" "${transition_validate}"
      require_runtime_value "enter_frames" "2" "${enter_frames}"
      require_runtime_value "exit_frames" "8" "${exit_frames}"
      require_runtime_value "exit_client_frames" "90" "${exit_client_frames}"
      require_runtime_value "poweroff_preclear_sync" "" "${poweroff_preclear_sync}"
      require_runtime_value "poweroff_nullcommit_sync" "1" "${poweroff_nullcommit_sync}"
      ;;
    m8935)
      require_runtime_value "buffer_trace" "1" "${buffer_trace}"
      require_runtime_value "prepare_trace" "1" "${prepare_trace}"
      require_runtime_value "windowed_guard" "0" "${windowed_guard}"
      require_runtime_value "overlay_guard" "0" "${overlay_guard}"
      require_runtime_value "overlay_hold_frames" "0" "${overlay_hold_frames}"
      require_runtime_value "exit_client_frames" "0" "${exit_client_frames}"
      require_runtime_value "force_client_target_split" "1" "${force_client_target_split}"
      ;;
    m8963|m8966|m8969)
      require_runtime_value "kernel_release" "6.1.112" "${kernel_release}"
      require_runtime_value "sf_client_target_trace" "1" "${sf_client_target_trace}"
      require_runtime_value "sf_disable_protected_client_target" "0" "${sf_disable_protected_client_target}"
      require_runtime_value "buffer_trace" "1" "${buffer_trace}"
      require_runtime_value "prepare_trace" "1" "${prepare_trace}"
      require_runtime_value "client_target_trace" "1" "${client_target_trace}"
      require_runtime_value "force_client_target_split" "1" "${force_client_target_split}"
      require_runtime_value "force_split_trace" "1" "${force_split_trace}"
      require_runtime_value "fullscreen_only" "0" "${fullscreen_only}"
      require_runtime_value "windowed_guard" "1" "${windowed_guard}"
      require_runtime_value "overlay_guard" "1" "${overlay_guard}"
      require_runtime_value "overlay_cover_percent" "1" "${overlay_cover_percent}"
      require_runtime_value "overlay_hold_frames" "45" "${overlay_hold_frames}"
      require_runtime_value "prepare_guard" "1" "${prepare_guard}"
      require_runtime_value "transition_validate" "1" "${transition_validate}"
      require_runtime_value "enter_frames" "2" "${enter_frames}"
      require_runtime_value "exit_frames" "8" "${exit_frames}"
      require_runtime_value "exit_client_frames" "90" "${exit_client_frames}"
      require_runtime_value "poweroff_preclear_sync" "1" "${poweroff_preclear_sync}"
      require_runtime_value "poweroff_nullcommit_sync" "1" "${poweroff_nullcommit_sync}"
      require_runtime_value "identity_color_transform_no_latch" "1" "${identity_color_transform_no_latch}"
      if [[ "${expected_runtime}" == "m8969" ]]; then
        require_runtime_value "commit_trace" "1" "${commit_trace}"
      fi
      if [[ "${expected_runtime}" == "m8966" || "${expected_runtime}" == "m8969" ]]; then
        require_runtime_value "display_service" "running" "${display_service}"
        require_runtime_value "color_manager_sha256" "6624f213082b1c91438f27e491fabf749e8ae28f7f37b24351de8b0da545168a" "${color_manager_sha256}"
        require_runtime_value "digital_dimming_sha256" "e2c77b14ef26d04a86656e94d5da7b13496d4995da1a2af335a062e10af43a71" "${digital_dimming_sha256}"
        require_runtime_value "stock_tinyxml_sha256" "ea90d46e172e38bd9ef9f9f636cf2ddc16c48a565ed298603151fdf375926b53" "${stock_tinyxml_sha256}"
        require_runtime_value "color_config_sha256" "53f5511a298518b78fccf413938c47519ffa29af0d1f94eb27cee81919971f69" "${color_config_sha256}"
      fi
      ;;
    m8970)
      require_runtime_value "kernel_release" "6.1.112" "${kernel_release}"
      require_runtime_value "sf_client_target_trace" "1" "${sf_client_target_trace}"
      require_runtime_value "sf_disable_protected_client_target" "0" "${sf_disable_protected_client_target}"
      require_runtime_value "buffer_trace" "1" "${buffer_trace}"
      require_runtime_value "prepare_trace" "1" "${prepare_trace}"
      require_runtime_value "client_target_trace" "1" "${client_target_trace}"
      require_runtime_value "commit_trace" "1" "${commit_trace}"
      require_runtime_value "force_client_target_split" "1" "${force_client_target_split}"
      require_runtime_value "force_split_trace" "1" "${force_split_trace}"
      require_runtime_value "fullscreen_only" "0" "${fullscreen_only}"
      require_runtime_value "windowed_guard" "1" "${windowed_guard}"
      require_runtime_value "overlay_guard" "1" "${overlay_guard}"
      require_runtime_value "overlay_cover_percent" "1" "${overlay_cover_percent}"
      require_runtime_value "overlay_hold_frames" "45" "${overlay_hold_frames}"
      require_runtime_value "prepare_guard" "1" "${prepare_guard}"
      require_runtime_value "transition_validate" "1" "${transition_validate}"
      require_runtime_value "enter_frames" "2" "${enter_frames}"
      require_runtime_value "exit_frames" "8" "${exit_frames}"
      require_runtime_value "exit_client_frames" "90" "${exit_client_frames}"
      require_runtime_value "exit_client_compose" "1" "${exit_client_compose}"
      require_runtime_value "overlay_blocks_sde" "1" "${overlay_blocks_sde}"
      require_runtime_value "poweroff_preclear_sync" "0" "${poweroff_preclear_sync}"
      require_runtime_value "poweroff_nullcommit_sync" "1" "${poweroff_nullcommit_sync}"
      require_runtime_value "identity_color_transform_no_latch" "0" "${identity_color_transform_no_latch}"
      require_runtime_value "display_service" "running" "${display_service}"
      require_runtime_value "color_manager_sha256" "" "${color_manager_sha256}"
      require_runtime_value "digital_dimming_sha256" "" "${digital_dimming_sha256}"
      require_runtime_value "stock_tinyxml_sha256" "" "${stock_tinyxml_sha256}"
      require_runtime_value "color_config_sha256" "" "${color_config_sha256}"
      ;;
    m8973)
      require_runtime_value "kernel_release" "6.1.112" "${kernel_release}"
      require_runtime_value "sf_client_target_trace" "1" "${sf_client_target_trace}"
      require_runtime_value "sf_disable_protected_client_target" "0" "${sf_disable_protected_client_target}"
      require_runtime_value "buffer_trace" "1" "${buffer_trace}"
      require_runtime_value "prepare_trace" "0" "${prepare_trace}"
      require_runtime_value "client_target_trace" "0" "${client_target_trace}"
      require_runtime_value "commit_trace" "1" "${commit_trace}"
      require_runtime_value "force_client_target_split" "1" "${force_client_target_split}"
      require_runtime_value "force_split_trace" "0" "${force_split_trace}"
      require_runtime_value "fullscreen_only" "0" "${fullscreen_only}"
      require_runtime_value "windowed_guard" "1" "${windowed_guard}"
      require_runtime_value "overlay_guard" "1" "${overlay_guard}"
      require_runtime_value "overlay_cover_percent" "1" "${overlay_cover_percent}"
      require_runtime_value "overlay_hold_frames" "45" "${overlay_hold_frames}"
      require_runtime_value "prepare_guard" "1" "${prepare_guard}"
      require_runtime_value "transition_validate" "1" "${transition_validate}"
      require_runtime_value "enter_frames" "2" "${enter_frames}"
      require_runtime_value "exit_frames" "8" "${exit_frames}"
      require_runtime_value "exit_client_frames" "0" "${exit_client_frames}"
      require_runtime_value "exit_client_compose" "0" "${exit_client_compose}"
      require_runtime_value "overlay_blocks_sde" "0" "${overlay_blocks_sde}"
      require_runtime_value "secure_video_exempt_client_fallback" "1" "${secure_video_exempt_client_fallback}"
      require_runtime_value "poweroff_preclear_sync" "1" "${poweroff_preclear_sync}"
      require_runtime_value "poweroff_nullcommit_sync" "1" "${poweroff_nullcommit_sync}"
      require_runtime_value "identity_color_transform_no_latch" "1" "${identity_color_transform_no_latch}"
      require_runtime_value "display_service" "running" "${display_service}"
      require_runtime_value "color_manager_sha256" "6624f213082b1c91438f27e491fabf749e8ae28f7f37b24351de8b0da545168a" "${color_manager_sha256}"
      require_runtime_value "digital_dimming_sha256" "e2c77b14ef26d04a86656e94d5da7b13496d4995da1a2af335a062e10af43a71" "${digital_dimming_sha256}"
      require_runtime_value "stock_tinyxml_sha256" "ea90d46e172e38bd9ef9f9f636cf2ddc16c48a565ed298603151fdf375926b53" "${stock_tinyxml_sha256}"
      require_runtime_value "color_config_sha256" "53f5511a298518b78fccf413938c47519ffa29af0d1f94eb27cee81919971f69" "${color_config_sha256}"
      ;;
    m8985|m9007|m9008|m9009|m9010|m9042|m9053|m9088)
      require_runtime_value "kernel_release" "6.1.112" "${kernel_release}"
      require_runtime_value "sf_client_target_trace" "1" "${sf_client_target_trace}"
      if [[ "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ]]; then
        require_runtime_value "sf_disable_protected_client_target" "1" "${sf_disable_protected_client_target}"
        require_runtime_value "suppress_protected_rgb_gpu_target" "1" "${suppress_protected_rgb_gpu_target}"
      else
        require_runtime_value "sf_disable_protected_client_target" "0" "${sf_disable_protected_client_target}"
      fi
      if [[ "${expected_runtime}" == "m9088" ]]; then
        require_runtime_value "service_sf_present_timestamp" "0" "${service_sf_present_timestamp}"
        require_runtime_value "tb321fu_present_fence_unreliable" "1" "${tb321fu_present_fence_unreliable}"
      fi
      require_runtime_value "buffer_trace" "0" "${buffer_trace}"
      require_runtime_value "prepare_trace" "0" "${prepare_trace}"
      require_runtime_value "client_target_trace" "0" "${client_target_trace}"
      require_runtime_value "commit_trace" "0" "${commit_trace}"
      require_runtime_value "force_client_target_split" "1" "${force_client_target_split}"
      require_runtime_value "force_split_trace" "0" "${force_split_trace}"
      require_runtime_value "fullscreen_only" "0" "${fullscreen_only}"
      require_runtime_value "windowed_guard" "1" "${windowed_guard}"
      require_runtime_value "overlay_guard" "1" "${overlay_guard}"
      require_runtime_value "overlay_cover_percent" "1" "${overlay_cover_percent}"
      require_runtime_value "overlay_hold_frames" "45" "${overlay_hold_frames}"
      require_runtime_value "prepare_guard" "1" "${prepare_guard}"
      require_runtime_value "transition_validate" "1" "${transition_validate}"
      require_runtime_value "enter_frames" "2" "${enter_frames}"
      require_runtime_value "exit_frames" "8" "${exit_frames}"
      require_runtime_value "exit_client_frames" "90" "${exit_client_frames}"
      require_runtime_value "exit_client_compose" "1" "${exit_client_compose}"
      require_runtime_value "overlay_blocks_sde" "1" "${overlay_blocks_sde}"
      if [[ "${expected_runtime}" == "m9042" ||
            "${expected_runtime}" == "m9053" ||
            "${expected_runtime}" == "m9088" ]]; then
        require_runtime_value "secure_video_exempt_client_fallback" "1" "${secure_video_exempt_client_fallback}"
      else
        require_runtime_value "secure_video_exempt_client_fallback" "0" "${secure_video_exempt_client_fallback}"
      fi
      require_runtime_value "secure_video_exit_target_guard" "1" "${secure_video_exit_target_guard}"
      if [[ "${expected_runtime}" == "m9007" ||
            "${expected_runtime}" == "m9008" ||
            "${expected_runtime}" == "m9009" ||
            "${expected_runtime}" == "m9010" ||
            "${expected_runtime}" == "m9042" ||
            "${expected_runtime}" == "m9053" ||
            "${expected_runtime}" == "m9088" ]]; then
        require_runtime_value "poweroff_preclear_sync" "1" "${poweroff_preclear_sync}"
      else
        require_runtime_value "poweroff_preclear_sync" "0" "${poweroff_preclear_sync}"
      fi
      require_runtime_value "poweroff_nullcommit_sync" "1" "${poweroff_nullcommit_sync}"
      if [[ "${expected_runtime}" == "m9008" ||
            "${expected_runtime}" == "m9009" ||
            "${expected_runtime}" == "m9010" ||
            "${expected_runtime}" == "m9042" ||
            "${expected_runtime}" == "m9053" ||
            "${expected_runtime}" == "m9088" ]]; then
        require_runtime_value "poweron_nullcommit_sync" "1" "${poweron_nullcommit_sync}"
      else
        require_runtime_value "poweron_nullcommit_sync" "" "${poweron_nullcommit_sync}"
      fi
      if [[ "${expected_runtime}" == "m9009" ||
            "${expected_runtime}" == "m9010" ||
            "${expected_runtime}" == "m9042" ||
            "${expected_runtime}" == "m9053" ||
            "${expected_runtime}" == "m9088" ]]; then
        require_runtime_value "poweron_protected_target_guard" "1" "${poweron_protected_target_guard}"
      else
        require_runtime_value "poweron_protected_target_guard" "" "${poweron_protected_target_guard}"
      fi
      if [[ "${expected_runtime}" == "m9010" ||
            "${expected_runtime}" == "m9042" ||
            "${expected_runtime}" == "m9053" ||
            "${expected_runtime}" == "m9088" ]]; then
        require_runtime_value "poweron_guard_commit_admission" "1" "${poweron_guard_commit_admission}"
        require_runtime_value "poweron_guard_max_suppressed_frames" "18" "${poweron_guard_max_suppressed_frames}"
      else
        require_runtime_value "poweron_guard_commit_admission" "" "${poweron_guard_commit_admission}"
        require_runtime_value "poweron_guard_max_suppressed_frames" "" "${poweron_guard_max_suppressed_frames}"
      fi
      require_runtime_value "identity_color_transform_no_latch" "0" "${identity_color_transform_no_latch}"
      require_runtime_value "display_service" "running" "${display_service}"
      require_runtime_value "color_manager_sha256" "" "${color_manager_sha256}"
      require_runtime_value "digital_dimming_sha256" "" "${digital_dimming_sha256}"
      require_runtime_value "stock_tinyxml_sha256" "" "${stock_tinyxml_sha256}"
      require_runtime_value "color_config_sha256" "" "${color_config_sha256}"
      ;;
    m9240)
      require_runtime_value "kernel_release" "6.1.112" "${kernel_release}"
      require_runtime_value "service_sf_present_timestamp" "0" "${service_sf_present_timestamp}"
      require_runtime_value "tb321fu_present_fence_unreliable" "1" "${tb321fu_present_fence_unreliable}"
      require_runtime_value "sf_client_target_trace" "1" "${sf_client_target_trace}"
      require_runtime_value "sf_disable_protected_client_target" "1" "${sf_disable_protected_client_target}"
      require_runtime_value "suppress_protected_rgb_gpu_target" "1" "${suppress_protected_rgb_gpu_target}"
      require_runtime_value "secure_video_gpu_only_sde_fallback" "1" "${secure_video_gpu_only_sde_fallback}"
      require_runtime_value "buffer_trace" "0" "${buffer_trace}"
      require_runtime_value "prepare_trace" "0" "${prepare_trace}"
      require_runtime_value "client_target_trace" "0" "${client_target_trace}"
      require_runtime_value "commit_trace" "0" "${commit_trace}"
      require_runtime_value "force_client_target_split" "1" "${force_client_target_split}"
      require_runtime_value "force_split_trace" "0" "${force_split_trace}"
      require_runtime_value "fullscreen_only" "0" "${fullscreen_only}"
      require_runtime_value "windowed_guard" "1" "${windowed_guard}"
      require_runtime_value "overlay_guard" "1" "${overlay_guard}"
      require_runtime_value "overlay_cover_percent" "1" "${overlay_cover_percent}"
      require_runtime_value "overlay_hold_frames" "45" "${overlay_hold_frames}"
      require_runtime_value "prepare_guard" "1" "${prepare_guard}"
      require_runtime_value "transition_validate" "1" "${transition_validate}"
      require_runtime_value "enter_frames" "2" "${enter_frames}"
      require_runtime_value "exit_frames" "8" "${exit_frames}"
      require_runtime_value "exit_client_frames" "90" "${exit_client_frames}"
      require_runtime_value "exit_client_compose" "1" "${exit_client_compose}"
      require_runtime_value "overlay_blocks_sde" "1" "${overlay_blocks_sde}"
      require_runtime_value "secure_video_exempt_client_fallback" "1" "${secure_video_exempt_client_fallback}"
      require_runtime_value "secure_video_exit_target_guard" "1" "${secure_video_exit_target_guard}"
      require_runtime_value "poweroff_preclear_sync" "1" "${poweroff_preclear_sync}"
      require_runtime_value "poweroff_nullcommit_sync" "1" "${poweroff_nullcommit_sync}"
      require_runtime_value "poweron_nullcommit_sync" "1" "${poweron_nullcommit_sync}"
      require_runtime_value "poweron_protected_target_guard" "1" "${poweron_protected_target_guard}"
      require_runtime_value "poweron_guard_commit_admission" "1" "${poweron_guard_commit_admission}"
      require_runtime_value "poweron_guard_max_suppressed_frames" "18" "${poweron_guard_max_suppressed_frames}"
      require_runtime_value "identity_color_transform_no_latch" "0" "${identity_color_transform_no_latch}"
      require_runtime_value "display_service" "running" "${display_service}"
      require_runtime_value "color_manager_sha256" "" "${color_manager_sha256}"
      require_runtime_value "digital_dimming_sha256" "" "${digital_dimming_sha256}"
      require_runtime_value "stock_tinyxml_sha256" "" "${stock_tinyxml_sha256}"
      require_runtime_value "color_config_sha256" "" "${color_config_sha256}"
      ;;
    m9244)
      require_runtime_value "kernel_release" "6.1.112" "${kernel_release}"
      require_runtime_value "service_sf_present_timestamp" "0" "${service_sf_present_timestamp}"
      require_runtime_value "tb321fu_present_fence_unreliable" "1" "${tb321fu_present_fence_unreliable}"
      require_runtime_value "sf_client_target_trace" "1" "${sf_client_target_trace}"
      require_runtime_value "sf_disable_protected_client_target" "1" "${sf_disable_protected_client_target}"
      require_runtime_value "suppress_protected_rgb_gpu_target" "1" "${suppress_protected_rgb_gpu_target}"
      require_runtime_value "secure_video_gpu_only_sde_fallback" "0" "${secure_video_gpu_only_sde_fallback}"
      require_runtime_value "secure_video_rgb_hole_punch_hint" "1" "${secure_video_rgb_hole_punch_hint}"
      require_runtime_value "buffer_trace" "0" "${buffer_trace}"
      require_runtime_value "prepare_trace" "0" "${prepare_trace}"
      require_runtime_value "client_target_trace" "0" "${client_target_trace}"
      require_runtime_value "commit_trace" "0" "${commit_trace}"
      require_runtime_value "force_client_target_split" "1" "${force_client_target_split}"
      require_runtime_value "force_split_trace" "0" "${force_split_trace}"
      require_runtime_value "fullscreen_only" "0" "${fullscreen_only}"
      require_runtime_value "windowed_guard" "1" "${windowed_guard}"
      require_runtime_value "overlay_guard" "1" "${overlay_guard}"
      require_runtime_value "overlay_cover_percent" "1" "${overlay_cover_percent}"
      require_runtime_value "overlay_hold_frames" "45" "${overlay_hold_frames}"
      require_runtime_value "prepare_guard" "1" "${prepare_guard}"
      require_runtime_value "transition_validate" "1" "${transition_validate}"
      require_runtime_value "enter_frames" "2" "${enter_frames}"
      require_runtime_value "exit_frames" "8" "${exit_frames}"
      require_runtime_value "exit_client_frames" "90" "${exit_client_frames}"
      require_runtime_value "exit_client_compose" "1" "${exit_client_compose}"
      require_runtime_value "overlay_blocks_sde" "1" "${overlay_blocks_sde}"
      require_runtime_value "secure_video_exempt_client_fallback" "1" "${secure_video_exempt_client_fallback}"
      require_runtime_value "secure_video_exit_target_guard" "1" "${secure_video_exit_target_guard}"
      require_runtime_value "poweroff_preclear_sync" "1" "${poweroff_preclear_sync}"
      require_runtime_value "poweroff_nullcommit_sync" "1" "${poweroff_nullcommit_sync}"
      require_runtime_value "poweron_nullcommit_sync" "1" "${poweron_nullcommit_sync}"
      require_runtime_value "poweron_protected_target_guard" "1" "${poweron_protected_target_guard}"
      require_runtime_value "poweron_guard_commit_admission" "1" "${poweron_guard_commit_admission}"
      require_runtime_value "poweron_guard_max_suppressed_frames" "18" "${poweron_guard_max_suppressed_frames}"
      require_runtime_value "identity_color_transform_no_latch" "0" "${identity_color_transform_no_latch}"
      require_runtime_value "display_service" "running" "${display_service}"
      require_runtime_value "color_manager_sha256" "" "${color_manager_sha256}"
      require_runtime_value "digital_dimming_sha256" "" "${digital_dimming_sha256}"
      require_runtime_value "stock_tinyxml_sha256" "" "${stock_tinyxml_sha256}"
      require_runtime_value "color_config_sha256" "" "${color_config_sha256}"
      ;;
    m9245)
      require_runtime_value "kernel_release" "6.1.112" "${kernel_release}"
      require_runtime_value "service_sf_present_timestamp" "0" "${service_sf_present_timestamp}"
      require_runtime_value "tb321fu_present_fence_unreliable" "1" "${tb321fu_present_fence_unreliable}"
      require_runtime_value "sf_client_target_trace" "1" "${sf_client_target_trace}"
      require_runtime_value "sf_disable_protected_client_target" "0" "${sf_disable_protected_client_target}"
      require_runtime_value "suppress_protected_rgb_gpu_target" "0" "${suppress_protected_rgb_gpu_target}"
      require_runtime_value "secure_video_gpu_only_sde_fallback" "0" "${secure_video_gpu_only_sde_fallback}"
      require_runtime_value "secure_video_rgb_hole_punch_hint" "0" "${secure_video_rgb_hole_punch_hint}"
      require_runtime_value "buffer_trace" "0" "${buffer_trace}"
      require_runtime_value "prepare_trace" "0" "${prepare_trace}"
      require_runtime_value "client_target_trace" "0" "${client_target_trace}"
      require_runtime_value "commit_trace" "0" "${commit_trace}"
      require_runtime_value "force_client_target_split" "1" "${force_client_target_split}"
      require_runtime_value "force_split_trace" "0" "${force_split_trace}"
      require_runtime_value "fullscreen_only" "0" "${fullscreen_only}"
      require_runtime_value "windowed_guard" "1" "${windowed_guard}"
      require_runtime_value "overlay_guard" "1" "${overlay_guard}"
      require_runtime_value "overlay_cover_percent" "1" "${overlay_cover_percent}"
      require_runtime_value "overlay_hold_frames" "45" "${overlay_hold_frames}"
      require_runtime_value "prepare_guard" "1" "${prepare_guard}"
      require_runtime_value "transition_validate" "1" "${transition_validate}"
      require_runtime_value "enter_frames" "2" "${enter_frames}"
      require_runtime_value "exit_frames" "8" "${exit_frames}"
      require_runtime_value "exit_client_frames" "90" "${exit_client_frames}"
      require_runtime_value "exit_client_compose" "1" "${exit_client_compose}"
      require_runtime_value "overlay_blocks_sde" "1" "${overlay_blocks_sde}"
      require_runtime_value "secure_video_exempt_client_fallback" "1" "${secure_video_exempt_client_fallback}"
      require_runtime_value "secure_video_exit_target_guard" "1" "${secure_video_exit_target_guard}"
      require_runtime_value "poweroff_preclear_sync" "1" "${poweroff_preclear_sync}"
      require_runtime_value "poweroff_nullcommit_sync" "1" "${poweroff_nullcommit_sync}"
      require_runtime_value "poweron_nullcommit_sync" "1" "${poweron_nullcommit_sync}"
      require_runtime_value "poweron_protected_target_guard" "1" "${poweron_protected_target_guard}"
      require_runtime_value "poweron_guard_commit_admission" "1" "${poweron_guard_commit_admission}"
      require_runtime_value "poweron_guard_max_suppressed_frames" "18" "${poweron_guard_max_suppressed_frames}"
      require_runtime_value "identity_color_transform_no_latch" "0" "${identity_color_transform_no_latch}"
      require_runtime_value "display_service" "running" "${display_service}"
      require_runtime_value "color_manager_sha256" "" "${color_manager_sha256}"
      require_runtime_value "digital_dimming_sha256" "" "${digital_dimming_sha256}"
      require_runtime_value "stock_tinyxml_sha256" "" "${stock_tinyxml_sha256}"
      require_runtime_value "color_config_sha256" "" "${color_config_sha256}"
      ;;
    none)
      ;;
  esac

  if [[ "${expected_runtime}" != "m8909-exact" &&
        "${expected_runtime}" != "m8973" &&
        "${expected_runtime}" != "m8985" &&
        "${expected_runtime}" != "m9007" &&
        "${expected_runtime}" != "m9008" &&
        "${expected_runtime}" != "m9009" &&
        "${expected_runtime}" != "m9010" &&
        "${expected_runtime}" != "m9042" &&
        "${expected_runtime}" != "m9053" &&
        "${expected_runtime}" != "m9088" &&
        "${expected_runtime}" != "m9240" &&
        "${expected_runtime}" != "m9244" &&
        "${expected_runtime}" != "m9245" ]]; then
    warn_runtime_value "sf_client_target_trace" "1" "${sf_client_target_trace}"
    warn_runtime_value "buffer_trace" "1" "${buffer_trace}"
    warn_runtime_value "prepare_trace" "1" "${prepare_trace}"
    warn_runtime_value "client_target_trace" "1" "${client_target_trace}"
    warn_runtime_value "force_split_trace" "1" "${force_split_trace}"
  fi

  if [[ "${runtime_preflight_fail_count}" != "0" ]]; then
    runtime_preflight_status="fail"
  elif [[ "${runtime_preflight_warn_count}" != "0" ]]; then
    runtime_preflight_status="pass_with_trace_warnings"
  fi
}

collect_live_state() {
  local include_logcat_dump="${1:-1}"
  mkdir -p "${live_after_exit_dir}"
  capture_host "${live_after_exit_dir}/adb_state.txt" adb_cmd get-state
  capture_shell "${live_after_exit_dir}/machine_state.txt" '
cat /proc/sys/kernel/random/boot_id 2>/dev/null || true
cat /proc/uptime 2>/dev/null || true
pidof /system/bin/surfaceflinger 2>/dev/null || pidof surfaceflinger 2>/dev/null || true
pidof vendor.qti.hardware.display.composer-service 2>/dev/null || true
pidof system_server 2>/dev/null || true
dumpsys power 2>/dev/null | grep -E "mWakefulness=|mInteractive=" | head -n 20 || true
dumpsys display 2>/dev/null | grep -E "mState=|Display Power" | head -n 40 || true
'
  capture_shell "${live_after_exit_dir}/runtime_props.txt" '
getprop | grep -E "sys.boot_completed|ro.boot.slot_suffix|service.adb.root|debug.display.tb321fu|debug.sf.client_target_trace|ro.boot.bootreason|sys.boot.reason" | sort
'
  capture_shell "${live_after_exit_dir}/focus_state.txt" '
dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" || true
dumpsys activity activities 2>/dev/null | grep -E "topResumedActivity|ResumedActivity|mResumedActivity" | head -n 100 || true
'
  capture_shell "${live_after_exit_dir}/surfaceflinger.txt" 'dumpsys SurfaceFlinger 2>&1 || true'
  capture_shell "${live_after_exit_dir}/display.txt" 'dumpsys display 2>&1 || true'
  capture_shell "${live_after_exit_dir}/activity_activities.txt" 'dumpsys activity activities 2>&1 || true'
  capture_shell "${live_after_exit_dir}/window.txt" 'dumpsys window 2>&1 || true'
  if [[ "${include_logcat_dump}" == "1" ]]; then
    adb_cmd logcat -d -v threadtime -b main,system,crash,events,kernel \
      >"${live_after_exit_dir}/logcat_dump_threadtime.txt" 2>&1 || true
  else
    printf 'skipped=max_logcat_bytes_reached\n' \
      >"${live_after_exit_dir}/logcat_dump_threadtime.skipped"
  fi
}

collect_during_player_state() {
  mkdir -p "${during_player_dir}"
  capture_host "${during_player_dir}/adb_state.txt" adb_cmd get-state
  capture_shell "${during_player_dir}/machine_state.txt" '
cat /proc/sys/kernel/random/boot_id 2>/dev/null || true
cat /proc/uptime 2>/dev/null || true
pidof /system/bin/surfaceflinger 2>/dev/null || pidof surfaceflinger 2>/dev/null || true
pidof vendor.qti.hardware.display.composer-service 2>/dev/null || true
pidof system_server 2>/dev/null || true
dumpsys power 2>/dev/null | grep -E "mWakefulness=|mInteractive=" | head -n 20 || true
dumpsys display 2>/dev/null | grep -E "mState=|Display Power" | head -n 40 || true
'
  capture_shell "${during_player_dir}/focus_state.txt" '
dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" || true
dumpsys activity activities 2>/dev/null | grep -E "topResumedActivity|ResumedActivity|mResumedActivity" | head -n 100 || true
'
  capture_shell "${during_player_dir}/surfaceflinger.txt" 'dumpsys SurfaceFlinger 2>&1 || true'
  capture_shell "${during_player_dir}/surfaceflinger_layers.txt" \
    'dumpsys SurfaceFlinger --list 2>&1 || true'
  capture_shell "${during_player_dir}/display.txt" 'dumpsys display 2>&1 || true'
  capture_shell "${during_player_dir}/media_codec.txt" 'dumpsys media.codec 2>&1 || true'
  capture_shell "${during_player_dir}/media_metrics.txt" 'dumpsys media.metrics 2>&1 || true'
  capture_shell "${during_player_dir}/prime_process.txt" '
date
pidof com.amazon.avod.thirdpartyclient || true
ps -A -o USER,PID,PPID,NAME,ARGS 2>/dev/null | grep -E "amazon|avod|media\\.codec|vendor\\.qti\\.media" || true
'
}

wait_for_adb_after_loss() {
  local deadline now boot_completed
  timeout "${post_reboot_timeout_seconds}s" adb -s "${serial}" wait-for-device \
    >"${artifact_dir}/adb_wait_after_loss.txt" 2>&1 || return 1

  deadline=$(($(date +%s) + post_reboot_timeout_seconds))
  while true; do
    boot_completed="$(adb_shell getprop sys.boot_completed | tail -n 1)"
    if [[ "${boot_completed}" == "1" ]]; then
      return 0
    fi
    now="$(date +%s)"
    if [[ "${now}" -ge "${deadline}" ]]; then
      return 1
    fi
    sleep 2
  done
}

run_post_reboot_collect() {
  mkdir -p "${post_reboot_dir}"
  set +e
  "${script_dir}/tb321fu_prime_static_reboot_evidence_plan.sh" \
    --scenario post-reboot-collect \
    --serial "${serial}" \
    --artifact-dir "${post_reboot_dir}" \
    >"${post_reboot_stdout}" 2>"${post_reboot_stderr}"
  local rc="$?"
  set -e
  return "${rc}"
}

finalize_logcat_focus() {
  cleanup
  logcat_pid=""
  logcat_stream_state="stopped_after_finalize"
  host_focus_filter \
    "${logcat_stream}" \
    "${logcat_focus}" \
    'TB321FU_SECURE_VIDEO|TB321FU_SECURE_EXIT|TB321FU_POWER_ON|TB321FU_SPLIT|TB321FU_CLIENT_TARGET|TB321FU_COMMIT|TB321FU_COLOR_TRANSFORM|MarkLayersForClientComposition|SetColorTransform|drmWaitVBlank|BAD_DISPLAY|drmPrimeFDToHandle|CreateFbId failed|dma_buf_map_attachment failure|FB secure mode|Prime Video|AmazonVideo|amazon|avod|protected|secure|SurfaceFlinger|composer|hwc|DRMPlane|DisplayBase|ResourceDefault|Invalid present fence|fatal|crash|watchdog|panic|reboot'
}

write_summary() {
  local classification="$1"
  local post_reboot_rc="${2:-not_run}"
  local logcat_alive="${logcat_stream_state}"
  if [[ -n "${logcat_pid}" ]]; then
    if kill -0 "${logcat_pid}" 2>/dev/null; then
      logcat_alive="yes"
    else
      logcat_alive="no"
    fi
  fi

  local secure_count video_layer_count split_count client_target_count
  local triage_reboot_keyword_count focused_fatal_reset_count
  local triage_color_transform_failure_count identity_no_latch_count mark_client_count
  local exempt_fallback_count protected_rgb_target_count gpu_only_fallback_count
  local rgb_hole_punch_hint_count
  local resource_prepare_error14_count resource_prepare_error0_hw1_count
  local secure_exit_preclear_before_count secure_exit_preclear_after_count
  local secure_exit_guard_clear_count secure_exit_reentry_count secure_exit_overrun_count
  local drm_import_failure_count create_fb_failure_count dma_map_failure_count invalid_fence_count
  local display_power_off_count display_power_on_count null_commit_count
  local poweron_marker_count poweron_sync_count vblank_errno22_count bad_display_count
  local poweron_guard_arm_count poweron_guard_suppress_count poweron_guard_clear_count
  local poweron_guard_mismatch_count poweron_guard_phase_offset_count
  local poweron_guard_security_mismatch_count poweron_guard_overrun_count
  local poweron_guard_completed_wake_count poweron_guard_final_frames_csv
  local poweron_guard_max_final_frames poweron_guard_clear_reasons_csv
  local poweron_guard_incomplete_arm_count poweron_guard_metrics
  local commit_before_count commit_after_count
  local boot_id_changed sf_pid_changed composer_pid_changed system_server_pid_changed
  local authoritative_restart_detected machine_transition_classification
  secure_count="$(grep_count 'TB321FU_SECURE_VIDEO|TB321FU_LAYER_TRACE.*(secure=1|protected=1)' "${logcat_stream}")"
  video_layer_count="$(grep_count 'TB321FU_LAYER_TRACE.*video=1' "${logcat_stream}")"
  split_count="$(grep_count 'TB321FU_SPLIT' "${logcat_stream}")"
  client_target_count="$(grep_count 'TB321FU_CLIENT_TARGET' "${logcat_stream}")"
  triage_reboot_keyword_count="$(grep_count 'fatal|crash|watchdog|panic|reboot|subsys' "${logcat_stream}")"
  focused_fatal_reset_count="$(grep_count 'Fatal signal [0-9]+|Watchdog.*(killing|KILLING).*system|watchdog bite|Kernel panic|reboot: Restarting system|Restarting system with command|Subsys.*(restart|fatal)|SSR.*(restart|fatal)' "${logcat_stream}")"
  triage_color_transform_failure_count="$(grep_count 'HWCDisplayBuiltIn::SetColorTransform: failed for hint|HWCColorModeStc::SetColorTransform: Failed to set Color Transform Matrix' "${logcat_stream}")"
  identity_no_latch_count="$(grep_count 'TB321FU_COLOR_TRANSFORM identity failure not latched' "${logcat_stream}")"
  mark_client_count="$(grep_count 'MarkLayersForClientComposition' "${logcat_stream}")"
  exempt_fallback_count="$(grep_count 'TB321FU_SECURE_VIDEO exempted from client fallback' "${logcat_stream}")"
  protected_rgb_target_count="$(grep_count 'TB321FU_PROTECTED_RGB_TARGET.*suppress=1' "${logcat_stream}")"
  gpu_only_fallback_count="$(grep_count 'TB321FU_SECURE_VIDEO gpu-only fallback' "${logcat_stream}")"
  rgb_hole_punch_hint_count="$(grep_count 'TB321FU_SECURE_VIDEO rgb-hole-punch hint' "${logcat_stream}")"
  resource_prepare_error14_count="$(grep_count 'ResourcePrepare.*error[= ]14|TB321FU_CMPTRACE_FEEDBACK error=14' "${logcat_stream}")"
  resource_prepare_error0_hw1_count="$(grep_count 'ResourcePrepare.*error[= ]0.*hw_layers=1|TB321FU_CMPTRACE_HW.*error=0.*hw_layers=1' "${logcat_stream}")"
  secure_exit_preclear_before_count="$(grep_count 'TB321FU_SECURE_EXIT phase=preclear_before' "${logcat_stream}")"
  secure_exit_preclear_after_count="$(grep_count 'TB321FU_SECURE_EXIT phase=preclear_after' "${logcat_stream}")"
  secure_exit_guard_clear_count="$(grep_count 'TB321FU_SECURE_EXIT phase=guard_clear' "${logcat_stream}")"
  secure_exit_reentry_count="$(grep_count 'TB321FU_SECURE_EXIT phase=reentry' "${logcat_stream}")"
  secure_exit_overrun_count="$(grep_count 'TB321FU_SECURE_EXIT phase=guard_overrun' "${logcat_stream}")"
  drm_import_failure_count="$(grep_count 'drmPrimeFDToHandle failed' "${logcat_stream}")"
  create_fb_failure_count="$(grep_count 'CreateFbId failed' "${logcat_stream}")"
  dma_map_failure_count="$(grep_count 'dma_buf_map_attachment failure' "${logcat_stream}")"
  invalid_fence_count="$(grep_count 'Invalid present fence' "${logcat_stream}")"
  display_power_off_count="$(grep_count 'Setting power mode 0|SetPowerMode.*OFF|TB321FU_POWER_OFF' "${logcat_stream}")"
  display_power_on_count="$(grep_count 'Setting power mode (2|ON)|SetPowerMode.*ON' "${logcat_stream}")"
  null_commit_count="$(grep_count 'NullCommit' "${logcat_stream}")"
  poweron_marker_count="$(grep_count 'TB321FU_POWER_ON phase=after' "${logcat_stream}")"
  poweron_sync_count="$(grep_count 'TB321FU_POWER_ON phase=before.*sync=1' "${logcat_stream}")"
  poweron_guard_arm_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=arm' "${logcat_stream}")"
  poweron_guard_suppress_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=suppress' "${logcat_stream}")"
  poweron_guard_clear_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=clear' "${logcat_stream}")"
  poweron_guard_mismatch_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=target_mismatch' "${logcat_stream}")"
  poweron_guard_phase_offset_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=target_phase_offset' "${logcat_stream}")"
  poweron_guard_security_mismatch_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=security_mismatch' "${logcat_stream}")"
  poweron_guard_overrun_count="$(grep_count 'TB321FU_POWER_ON_GUARD phase=guard_overrun_force_clear' "${logcat_stream}")"
  poweron_guard_metrics="$(poweron_guard_wake_metrics "${logcat_stream}")"
  IFS=$'\t' read -r poweron_guard_completed_wake_count \
    poweron_guard_final_frames_csv poweron_guard_max_final_frames \
    poweron_guard_clear_reasons_csv poweron_guard_incomplete_arm_count \
    <<<"${poweron_guard_metrics}"
  vblank_errno22_count="$(grep_count 'drmWaitVBlank failed with err 22' "${logcat_stream}")"
  bad_display_count="$(grep_count 'BAD_DISPLAY' "${logcat_stream}")"
  commit_before_count="$(grep_count 'TB321FU_COMMIT.*phase=before' "${logcat_stream}")"
  commit_after_count="$(grep_count 'TB321FU_COMMIT.*phase=after' "${logcat_stream}")"

  boot_id_changed="0"
  sf_pid_changed="0"
  composer_pid_changed="0"
  system_server_pid_changed="0"
  authoritative_restart_detected="0"
  [[ -n "${initial_boot_id}" && "${initial_boot_id}" != "missing" && \
     -n "${boot_id}" && "${boot_id}" != "missing" && \
     "${initial_boot_id}" != "${boot_id}" ]] && boot_id_changed="1"
  [[ -n "${initial_surfaceflinger_pid}" && -n "${surfaceflinger_pid}" && \
     "${initial_surfaceflinger_pid}" != "${surfaceflinger_pid}" ]] && sf_pid_changed="1"
  [[ -n "${initial_composer_pid}" && -n "${composer_pid}" && \
     "${initial_composer_pid}" != "${composer_pid}" ]] && composer_pid_changed="1"
  [[ -n "${initial_system_server_pid}" && -n "${system_server_pid}" && \
     "${initial_system_server_pid}" != "${system_server_pid}" ]] && system_server_pid_changed="1"

  if [[ "${boot_id_changed}" == "1" || "${sf_pid_changed}" == "1" || \
        "${composer_pid_changed}" == "1" || "${system_server_pid_changed}" == "1" ]]; then
    authoritative_restart_detected="1"
  fi

  if [[ "${boot_id_changed}" == "1" ]]; then
    machine_transition_classification="kernel_reboot"
  elif [[ "${sf_pid_changed}" == "1" ]]; then
    machine_transition_classification="surfaceflinger_restart_without_kernel_reboot"
  elif [[ "${composer_pid_changed}" == "1" ]]; then
    machine_transition_classification="composer_restart_without_kernel_reboot"
  elif [[ "${system_server_pid_changed}" == "1" ]]; then
    machine_transition_classification="system_server_restart_without_kernel_reboot"
  elif [[ "${display_power_off_count}" != "0" ]]; then
    machine_transition_classification="display_power_transition_without_detected_restart"
  else
    machine_transition_classification="no_reboot_restart_or_display_poweroff_signal"
  fi

  cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=${classification}
serial=${serial}
artifact_dir=${artifact_dir}
expected_runtime=${expected_runtime}
timeout_seconds=${timeout_seconds}
interval_seconds=${interval_seconds}
exit_grace_seconds=${exit_grace_seconds}
post_reboot_timeout_seconds=${post_reboot_timeout_seconds}
max_logcat_bytes=${max_logcat_bytes}
logcat_mode=${logcat_mode}
collect_on_timeout=${collect_on_timeout}
allow_adb_root_invalid_capture=${allow_adb_root_invalid_capture}
allow_runtime_mismatch_diagnostic=${allow_runtime_mismatch_diagnostic}
adb_state=${adb_state}
adb_shell_uid=${adb_shell_uid}
sys_boot_completed=${sys_boot_completed}
slot=${slot}
adb_root=${adb_root}
kernel_release=${kernel_release}
kernel_version=${kernel_version}
service_sf_present_timestamp=${service_sf_present_timestamp}
tb321fu_present_fence_unreliable=${tb321fu_present_fence_unreliable}
sf_client_target_trace=${sf_client_target_trace}
sf_disable_protected_client_target=${sf_disable_protected_client_target}
suppress_protected_rgb_gpu_target=${suppress_protected_rgb_gpu_target}
secure_video_gpu_only_sde_fallback=${secure_video_gpu_only_sde_fallback}
secure_video_rgb_hole_punch_hint=${secure_video_rgb_hole_punch_hint}
buffer_trace=${buffer_trace}
prepare_trace=${prepare_trace}
client_target_trace=${client_target_trace}
commit_trace=${commit_trace}
force_client_target_split=${force_client_target_split}
force_split_trace=${force_split_trace}
fullscreen_only=${fullscreen_only}
windowed_guard=${windowed_guard}
overlay_guard=${overlay_guard}
overlay_cover_percent=${overlay_cover_percent}
overlay_hold_frames=${overlay_hold_frames}
prepare_guard=${prepare_guard}
transition_validate=${transition_validate}
enter_frames=${enter_frames}
exit_frames=${exit_frames}
exit_client_frames=${exit_client_frames}
exit_client_compose=${exit_client_compose}
overlay_blocks_sde=${overlay_blocks_sde}
secure_video_exempt_client_fallback=${secure_video_exempt_client_fallback}
secure_video_exit_target_guard=${secure_video_exit_target_guard}
poweroff_preclear_sync=${poweroff_preclear_sync}
poweroff_nullcommit_sync=${poweroff_nullcommit_sync}
poweron_nullcommit_sync=${poweron_nullcommit_sync}
poweron_protected_target_guard=${poweron_protected_target_guard}
poweron_guard_commit_admission=${poweron_guard_commit_admission}
poweron_guard_max_suppressed_frames=${poweron_guard_max_suppressed_frames}
identity_color_transform_no_latch=${identity_color_transform_no_latch}
display_service=${display_service}
color_manager_sha256=${color_manager_sha256}
digital_dimming_sha256=${digital_dimming_sha256}
stock_tinyxml_sha256=${stock_tinyxml_sha256}
color_config_sha256=${color_config_sha256}
runtime_preflight_status=${runtime_preflight_status}
runtime_preflight_fail_count=${runtime_preflight_fail_count}
runtime_preflight_details=${runtime_preflight_details}
runtime_preflight_warn_count=${runtime_preflight_warn_count}
runtime_preflight_warnings=${runtime_preflight_warnings}
prime_pid=${prime_pid}
initial_boot_id=${initial_boot_id}
final_boot_id=${boot_id}
initial_uptime_seconds=${initial_uptime_seconds}
final_uptime_seconds=${uptime_seconds}
initial_surfaceflinger_pid=${initial_surfaceflinger_pid}
final_surfaceflinger_pid=${surfaceflinger_pid}
initial_composer_pid=${initial_composer_pid}
final_composer_pid=${composer_pid}
initial_system_server_pid=${initial_system_server_pid}
final_system_server_pid=${system_server_pid}
initial_wakefulness=${initial_wakefulness}
final_wakefulness=${wakefulness}
initial_display_state=${initial_display_state}
final_display_state=${display_state}
boot_id_changed=${boot_id_changed}
surfaceflinger_pid_changed=${sf_pid_changed}
composer_pid_changed=${composer_pid_changed}
system_server_pid_changed=${system_server_pid_changed}
authoritative_reboot_or_restart_detected=${authoritative_restart_detected}
machine_transition_classification=${machine_transition_classification}
player_seen=${player_seen}
prime_app_seen=${prime_app_seen}
player_first_seen_time=${player_first_seen_time}
player_last_seen_time=${player_last_seen_time}
during_player_collected=${during_player_collected}
during_player_collect_time=${during_player_collect_time}
exit_detected_time=${exit_detected_time}
adb_loss_seen=${adb_loss_seen}
adb_loss_time=${adb_loss_time}
adb_return_seen=${adb_return_seen}
adb_return_time=${adb_return_time}
post_reboot_collect_rc=${post_reboot_rc}
logcat_stream=${logcat_stream}
logcat_stream_bytes=$(stat -c %s "${logcat_stream}" 2>/dev/null || printf '0')
logcat_stream_stderr=${logcat_stderr}
logcat_stream_alive_at_summary=${logcat_alive}
logcat_focus=${logcat_focus}
secure_or_protected_signal_count=${secure_count}
video_layer_trace_signal_count=${video_layer_count}
split_trace_signal_count=${split_count}
client_target_trace_signal_count=${client_target_count}
triage_color_transform_failure_keyword_count=${triage_color_transform_failure_count}
identity_color_transform_no_latch_signal_count=${identity_no_latch_count}
mark_layers_for_client_composition_signal_count=${mark_client_count}
secure_video_exempt_signal_count=${exempt_fallback_count}
protected_rgb_gpu_target_suppression_signal_count=${protected_rgb_target_count}
gpu_only_fallback_signal_count=${gpu_only_fallback_count}
rgb_hole_punch_hint_signal_count=${rgb_hole_punch_hint_count}
resource_prepare_error14_count=${resource_prepare_error14_count}
resource_prepare_error0_hw1_count=${resource_prepare_error0_hw1_count}
secure_exit_preclear_before_signal_count=${secure_exit_preclear_before_count}
secure_exit_preclear_after_signal_count=${secure_exit_preclear_after_count}
secure_exit_guard_clear_signal_count=${secure_exit_guard_clear_count}
secure_exit_reentry_signal_count=${secure_exit_reentry_count}
secure_exit_guard_overrun_signal_count=${secure_exit_overrun_count}
drm_prime_fd_to_handle_failure_count=${drm_import_failure_count}
create_fb_id_failure_count=${create_fb_failure_count}
dma_buf_map_attachment_failure_count=${dma_map_failure_count}
invalid_present_fence_count=${invalid_fence_count}
display_power_off_signal_count=${display_power_off_count}
display_power_on_signal_count=${display_power_on_count}
null_commit_signal_count=${null_commit_count}
poweron_marker_signal_count=${poweron_marker_count}
poweron_sync_signal_count=${poweron_sync_count}
poweron_guard_arm_signal_count=${poweron_guard_arm_count}
poweron_guard_suppress_signal_count=${poweron_guard_suppress_count}
poweron_guard_clear_signal_count=${poweron_guard_clear_count}
poweron_guard_target_mismatch_signal_count=${poweron_guard_mismatch_count}
poweron_guard_target_phase_offset_signal_count=${poweron_guard_phase_offset_count}
poweron_guard_security_mismatch_signal_count=${poweron_guard_security_mismatch_count}
poweron_guard_overrun_force_clear_signal_count=${poweron_guard_overrun_count}
poweron_guard_completed_wake_count=${poweron_guard_completed_wake_count}
poweron_guard_final_suppressed_frames_csv=${poweron_guard_final_frames_csv}
poweron_guard_max_final_suppressed_frames=${poweron_guard_max_final_frames}
poweron_guard_clear_reasons_csv=${poweron_guard_clear_reasons_csv}
poweron_guard_incomplete_arm_count=${poweron_guard_incomplete_arm_count}
drm_wait_vblank_errno22_count=${vblank_errno22_count}
bad_display_signal_count=${bad_display_count}
commit_before_signal_count=${commit_before_count}
commit_after_signal_count=${commit_after_count}
focused_fatal_reset_signal_count=${focused_fatal_reset_count}
triage_reboot_crash_keyword_count=${triage_reboot_keyword_count}
watch_log=${focus_log}
last_focus_state=${focus_last}
machine_timeline=${machine_timeline}
during_player_dir=${during_player_dir}
live_after_exit_dir=${live_after_exit_dir}
post_reboot_collect_dir=${post_reboot_dir}
post_reboot_collect_stdout=${post_reboot_stdout}
post_reboot_collect_stderr=${post_reboot_stderr}
post_reboot_root_command=${post_reboot_root_command}
post_reboot_triage_command=${triage_command}
evidence_use=diagnostic_crash_rootcause_only
device_operation=scoped_adb_readonly_watch_no_app_control_no_reboot_no_flash_no_property_change
EOF
}

write_post_reboot_commands

adb_state="unknown"
adb_shell_uid="missing"
sys_boot_completed="missing"
slot="missing"
adb_root="missing"
kernel_release="missing"
kernel_version="missing"
sf_client_target_trace="missing"
sf_disable_protected_client_target="missing"
suppress_protected_rgb_gpu_target="missing"
secure_video_gpu_only_sde_fallback="missing"
secure_video_rgb_hole_punch_hint="missing"
buffer_trace="missing"
prepare_trace="missing"
client_target_trace="missing"
commit_trace="missing"
force_client_target_split="missing"
force_split_trace="missing"
fullscreen_only="missing"
windowed_guard="missing"
overlay_guard="missing"
overlay_cover_percent="missing"
overlay_hold_frames="missing"
prepare_guard="missing"
transition_validate="missing"
enter_frames="missing"
exit_frames="missing"
exit_client_frames="missing"
exit_client_compose="missing"
overlay_blocks_sde="missing"
secure_video_exempt_client_fallback="missing"
secure_video_exit_target_guard="missing"
poweroff_preclear_sync="missing"
poweroff_nullcommit_sync="missing"
poweron_nullcommit_sync="missing"
poweron_protected_target_guard="missing"
poweron_guard_commit_admission="missing"
poweron_guard_max_suppressed_frames="missing"
identity_color_transform_no_latch="missing"
display_service="missing"
color_manager_sha256="missing"
digital_dimming_sha256="missing"
stock_tinyxml_sha256="missing"
color_config_sha256="missing"
prime_pid=""
boot_id="missing"
uptime_seconds="missing"
surfaceflinger_pid="missing"
composer_pid="missing"
system_server_pid="missing"
wakefulness="missing"
display_state="missing"
initial_boot_id="missing"
initial_uptime_seconds="missing"
initial_surfaceflinger_pid="missing"
initial_composer_pid="missing"
initial_system_server_pid="missing"
initial_wakefulness="missing"
initial_display_state="missing"
runtime_preflight_status="not_run"
runtime_preflight_fail_count="0"
runtime_preflight_warn_count="0"
runtime_preflight_details="not_run"
runtime_preflight_warnings="not_run"
player_seen="0"
prime_app_seen="0"
player_first_seen_time=""
player_last_seen_time=""
during_player_collected="0"
during_player_collect_time=""
exit_detected_time=""
adb_loss_seen="0"
adb_loss_time=""
adb_return_seen="0"
adb_return_time=""

collect_runtime_state
run_runtime_preflight

initial_boot_id="${boot_id}"
initial_uptime_seconds="${uptime_seconds}"
initial_surfaceflinger_pid="${surfaceflinger_pid}"
initial_composer_pid="${composer_pid}"
initial_system_server_pid="${system_server_pid}"
initial_wakefulness="${wakefulness}"
initial_display_state="${display_state}"

if [[ "${adb_state}" != "device" ]]; then
  write_summary "prime_m8952_crash_watch_no_adb" "not_run"
  cat "${summary}"
  exit 1
fi

if root_enabled && [[ "${allow_adb_root_invalid_capture}" != "1" ]]; then
  write_summary "prime_m8952_crash_watch_refused_adb_root_enabled" "not_run"
  cat "${summary}"
  exit 21
fi

if [[ "${adb_shell_uid}" != "2000" && "${allow_adb_root_invalid_capture}" != "1" ]]; then
  write_summary "prime_m8952_crash_watch_refused_adb_uid_not_nonroot" "not_run"
  cat "${summary}"
  exit 21
fi

if [[ "${runtime_preflight_status}" == "fail" &&
      "${allow_runtime_mismatch_diagnostic}" != "1" ]]; then
  write_summary "prime_m8952_crash_watch_runtime_preflight_fail" "not_run"
  cat "${summary}"
  exit 22
fi

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'expected_runtime=%s\n' "${expected_runtime}"
  printf 'timeout_seconds=%s\n' "${timeout_seconds}"
  printf 'interval_seconds=%s\n' "${interval_seconds}"
  printf 'exit_grace_seconds=%s\n' "${exit_grace_seconds}"
  printf 'post_reboot_timeout_seconds=%s\n' "${post_reboot_timeout_seconds}"
  printf 'max_logcat_bytes=%s\n' "${max_logcat_bytes}"
  printf 'logcat_mode=%s\n' "${logcat_mode}"
  printf 'runtime_preflight_status=%s\n' "${runtime_preflight_status}"
  printf 'runtime_preflight_details=%s\n' "${runtime_preflight_details}"
  printf 'runtime_preflight_warnings=%s\n' "${runtime_preflight_warnings}"
  printf 'start_time=%s\n' "$(date -Is)"
} >"${focus_log}"

printf 'host_timestamp\telapsed_seconds\tadb_state\tmachine_state\n' >"${machine_timeline}"

start_logcat_stream
sleep 1

start_epoch="$(date +%s)"
deadline=$((start_epoch + timeout_seconds))
classification="prime_m8952_crash_watch_timeout_no_player_foreground"
post_reboot_rc="not_run"

while true; do
  now="$(date +%s)"
  adb_state="$(adb_cmd get-state 2>/dev/null || true)"

  logcat_stream_bytes="$(stat -c %s "${logcat_stream}" 2>/dev/null || printf '0')"
  if [[ "${logcat_stream_bytes}" -ge "${max_logcat_bytes}" ]]; then
    cleanup
    logcat_pid=""
    logcat_stream_state="stopped_at_size_limit"
    if [[ "${adb_state}" == "device" ]]; then
      collect_live_state 0
    fi
    classification="prime_m8952_crash_watch_logcat_size_limit_before_player"
    if [[ "${player_seen}" == "1" ]]; then
      classification="prime_m8952_crash_watch_logcat_size_limit_after_player_seen"
    elif [[ "${prime_app_seen}" == "1" ]]; then
      classification="prime_m8952_crash_watch_logcat_size_limit_after_prime_app_seen"
    fi
    {
      printf '\n# %s elapsed=%ss logcat_stream_bytes=%s max_logcat_bytes=%s\n' \
        "$(date -Is)" "$((now - start_epoch))" "${logcat_stream_bytes}" "${max_logcat_bytes}"
      printf 'logcat_size_limit_reached=1\n'
    } >>"${focus_log}"
    break
  fi

  if [[ "${adb_state}" != "device" ]]; then
    adb_loss_seen="1"
    adb_loss_time="$(date -Is)"
    classification="prime_m8952_crash_watch_adb_loss_before_player"
    if [[ "${player_seen}" == "1" ]]; then
      classification="prime_m8952_crash_watch_adb_loss_after_player_seen"
    elif [[ "${prime_app_seen}" == "1" ]]; then
      classification="prime_m8952_crash_watch_adb_loss_after_prime_app_seen"
    fi
    {
      printf '\n# %s elapsed=%ss adb_state=%s\n' "$(date -Is)" "$((now - start_epoch))" "${adb_state}"
      printf 'adb_loss_seen=1\n'
    } >>"${focus_log}"
    printf '%s\t%s\t%s\t%s\n' "$(date -Is)" "$((now - start_epoch))" \
      "${adb_state}" "unavailable" >>"${machine_timeline}"
    break
  fi

  focus_state="$(capture_focus_state || true)"
  machine_state="$(capture_machine_state || true)"
  {
    printf '\n# %s elapsed=%ss adb_state=%s\n' "$(date -Is)" "$((now - start_epoch))" "${adb_state}"
    printf '%s\n' "${focus_state}"
  } >>"${focus_log}"
  printf '%s\n' "${focus_state}" >"${focus_last}"
  printf '%s\t%s\t%s\t%s\n' "$(date -Is)" "$((now - start_epoch))" \
    "${adb_state}" "${machine_state}" >>"${machine_timeline}"

  if is_prime_app_foreground "${focus_state}"; then
    prime_app_seen="1"
  fi

  if is_prime_player_foreground "${focus_state}"; then
    if [[ "${player_seen}" != "1" ]]; then
      player_first_seen_time="$(date -Is)"
    fi
    player_seen="1"
    player_last_seen_time="$(date -Is)"
    if [[ "${during_player_collected}" != "1" ]]; then
      during_player_collect_time="$(date -Is)"
      collect_during_player_state
      during_player_collected="1"
    fi
  elif [[ "${player_seen}" == "1" ]]; then
    exit_detected_time="$(date -Is)"
    sleep "${exit_grace_seconds}"
    collect_live_state
    classification="prime_m8952_crash_watch_player_exit_live_collect"
    break
  fi

  if [[ "${now}" -ge "${deadline}" ]]; then
    if [[ "${player_seen}" == "1" && "${collect_on_timeout}" == "1" ]]; then
      collect_live_state
      classification="prime_m8952_crash_watch_timeout_collect_after_player_seen"
    elif [[ "${player_seen}" == "1" ]]; then
      classification="prime_m8952_crash_watch_timeout_player_seen_no_collect"
    elif [[ "${prime_app_seen}" == "1" ]]; then
      classification="prime_m8952_crash_watch_timeout_prime_app_seen_no_player"
    fi
    break
  fi

  sleep "${interval_seconds}"
done

if [[ "${adb_loss_seen}" == "1" ]]; then
  if wait_for_adb_after_loss; then
    adb_return_seen="1"
    adb_return_time="$(date -Is)"
    set +e
    run_post_reboot_collect
    post_reboot_rc="$?"
    set -e
    if [[ "${classification}" == "prime_m8952_crash_watch_adb_loss_after_player_seen" ]]; then
      classification="prime_m8952_crash_watch_player_adb_loss_post_reboot_collect"
    else
      classification="${classification}_post_reboot_collect"
    fi
  else
    classification="${classification}_no_adb_return"
  fi
fi

collect_runtime_state
finalize_logcat_focus
write_summary "${classification}" "${post_reboot_rc}"
cat "${summary}"
if [[ -s "${post_reboot_stdout}" ]]; then
  cat "${post_reboot_stdout}"
fi

case "${classification}" in
  prime_m8952_crash_watch_player_exit_live_collect|\
  prime_m8952_crash_watch_timeout_collect_after_player_seen|\
  prime_m8952_crash_watch_player_adb_loss_post_reboot_collect|\
  prime_m8952_crash_watch_logcat_size_limit_after_player_seen|\
  *_post_reboot_collect)
    exit 0
    ;;
  prime_m8952_crash_watch_timeout_no_player_foreground|\
  prime_m8952_crash_watch_timeout_player_seen_no_collect|\
  prime_m8952_crash_watch_timeout_prime_app_seen_no_player)
    exit 124
    ;;
  *)
    exit 1
    ;;
esac
