#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9088_timed_visual_sampler.sh [options]

Options:
  --serial SERIAL          Target serial. Default: HA2C5K1V.
  --artifact-dir DIR       Output directory. Default under image backups.
  --duration-seconds N     Total sampling window. Default: 240.
  --interval-seconds N     Delay between samples. Default: 15.
  --max-logcat-bytes N     Stop host logcat stream at this size. Default: 268435456.
  -h, --help

Read-only M9.088 Prime visual sampler. Start this after Prime PlayerActivity is
foreground, or while reproducing the stuck-loading state. It periodically
captures screencap, focus, machine identity, SurfaceFlinger, and media.metrics,
then summarizes whether secure Widevine/codec/audio activity appeared while
the foreground remained stable.

This helper does not launch apps, press keys, toggle root, clear logcat, set
properties, reboot, flash, shut down, or write device data.
USAGE
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/m9094_prime_m9088_timed_visual_sampler_$(date +%Y%m%d_%H%M%S)"
duration_seconds=240
interval_seconds=15
max_logcat_bytes=268435456

require_non_negative_integer() {
  local name="$1"
  local value="$2"
  if ! [[ "${value}" =~ ^[0-9]+$ ]]; then
    echo "${name} must be a non-negative integer" >&2
    exit 2
  fi
}

require_positive_integer() {
  local name="$1"
  local value="$2"
  require_non_negative_integer "${name}" "${value}"
  if [[ "${value}" -lt 1 ]]; then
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
    --duration-seconds)
      duration_seconds="${2:?missing value for --duration-seconds}"
      require_positive_integer "--duration-seconds" "${duration_seconds}"
      shift 2
      ;;
    --interval-seconds)
      interval_seconds="${2:?missing value for --interval-seconds}"
      require_positive_integer "--interval-seconds" "${interval_seconds}"
      shift 2
      ;;
    --max-logcat-bytes)
      max_logcat_bytes="${2:?missing value for --max-logcat-bytes}"
      require_positive_integer "--max-logcat-bytes" "${max_logcat_bytes}"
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

mkdir -p "${artifact_dir}"

summary="${artifact_dir}/summary.env"
sample_summary="${artifact_dir}/sample_summary.tsv"
secure_surface_buffer_ids="${artifact_dir}/secure_surface_buffer_ids.tsv"
secure_surface_buffer_summary="${artifact_dir}/secure_surface_buffer_ids.summary.env"
logcat_stream="${artifact_dir}/logcat_stream_threadtime.txt"
logcat_stderr="${artifact_dir}/logcat_stream_stderr.txt"
logcat_focus="${artifact_dir}/logcat_prime_visual_focus.txt"
initial_state="${artifact_dir}/initial_state.env"
final_state="${artifact_dir}/final_state.env"
logcat_pid=""

adb_cmd() {
  adb -s "${serial}" "$@"
}

adb_shell() {
  timeout 25s adb -s "${serial}" shell "$@" 2>/dev/null | tr -d '\r' || true
}

count_regex() {
  local pattern="$1"
  local file="$2"
  if [[ -s "${file}" ]]; then
    grep -aEic -- "${pattern}" "${file}" 2>/dev/null || true
  else
    printf '0\n'
  fi
}

kv_value() {
  local file="$1"
  local key="$2"
  awk -F= -v key="${key}" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' "${file}" 2>/dev/null || true
}

join_csv() {
  local IFS=,
  if (( $# == 0 )); then
    printf 'none'
  else
    printf '%s' "$*"
  fi
}

cleanup() {
  if [[ -n "${logcat_pid}" ]] && kill -0 "${logcat_pid}" 2>/dev/null; then
    kill "${logcat_pid}" 2>/dev/null || true
    wait "${logcat_pid}" 2>/dev/null || true
  fi
}
trap cleanup EXIT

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

collect_state_env() {
  local out="$1"
  {
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'adb_state=%s\n' "$(adb_cmd get-state 2>/dev/null || true)"
    printf 'adb_shell_uid=%s\n' "$(adb_shell 'id -u' | tail -n 1)"
    printf 'sys_boot_completed=%s\n' "$(adb_shell 'getprop sys.boot_completed' | tail -n 1)"
    printf 'slot=%s\n' "$(adb_shell 'getprop ro.boot.slot_suffix' | tail -n 1)"
    printf 'adb_root=%s\n' "$(adb_shell 'getprop service.adb.root' | tail -n 1)"
    printf 'kernel_release=%s\n' "$(adb_shell 'uname -r' | tail -n 1)"
    printf 'boot_id=%s\n' "$(adb_shell 'cat /proc/sys/kernel/random/boot_id' | tail -n 1)"
    printf 'uptime_seconds=%s\n' "$(adb_shell 'cut -d" " -f1 /proc/uptime' | tail -n 1)"
    printf 'surfaceflinger_pid=%s\n' "$(adb_shell 'pidof /system/bin/surfaceflinger 2>/dev/null || pidof surfaceflinger 2>/dev/null || true' | tail -n 1)"
    printf 'composer_pid=%s\n' "$(adb_shell 'pidof vendor.qti.hardware.display.composer-service 2>/dev/null || pidof android.hardware.graphics.composer3-service.qti 2>/dev/null || true' | tail -n 1)"
    printf 'system_server_pid=%s\n' "$(adb_shell 'pidof system_server' | tail -n 1)"
    printf 'service_sf_present_timestamp=%s\n' "$(adb_shell 'getprop service.sf.present_timestamp' | tail -n 1)"
    printf 'tb321fu_present_fence_unreliable=%s\n' "$(adb_shell 'getprop debug.display.tb321fu_present_fence_unreliable' | tail -n 1)"
    printf 'tb321fu_disable_protected_client_target=%s\n' "$(adb_shell 'getprop debug.sf.tb321fu_disable_protected_client_target' | tail -n 1)"
    printf 'tb321fu_suppress_protected_rgb_gpu_target=%s\n' "$(adb_shell 'getprop debug.display.tb321fu_suppress_protected_rgb_gpu_target' | tail -n 1)"
    printf 'prime_pid=%s\n' "$(adb_shell 'pidof com.amazon.avod.thirdpartyclient' | tail -n 1)"
    printf 'wakefulness=%s\n' "$(adb_shell 'dumpsys power 2>/dev/null | sed -n "s/.*mWakefulness=\([^[:space:]]*\).*/\1/p" | head -n 1' | tail -n 1)"
    printf 'display_state=%s\n' "$(adb_shell 'dumpsys display 2>/dev/null | sed -n "s/.*mState=\([^,[:space:]]*\).*/\1/p" | head -n 1' | tail -n 1)"
  } >"${out}"
}

extract_max_playback_seconds() {
  local file="$1"
  awk '
    {
      line = $0
      while (match(line, /(playback-duration-sec=|playback_duration_seconds:)[0-9]+/)) {
        value = substr(line, RSTART, RLENGTH)
        sub(/.*[=:]/, "", value)
        if ((value + 0) > max) {
          max = value + 0
        }
        line = substr(line, RSTART + RLENGTH)
      }
    }
    END { print max + 0 }
  ' "${file}" 2>/dev/null || printf '0\n'
}

sanitize_tsv_field() {
  tr '\t\r\n' '   ' | sed 's/[[:space:]][[:space:]]*/ /g; s/^ //; s/ $//; s/"/'\''/g' | cut -c1-220
}

extract_secure_surface_buffer_ids() {
  local total
  local unique
  : >"${secure_surface_buffer_ids}"

  for surfaceflinger_file in "${artifact_dir}"/sample_*/surfaceflinger.txt; do
    [[ -f "${surfaceflinger_file}" ]] || continue
    sample="$(basename "$(dirname "${surfaceflinger_file}")")"
    awk -v sample="${sample}" '
      /SurfaceView\[com\.amazon\.avod\.thirdpartyclient\/com\.amazon\.avod\.app\.PlayerActivity\]/ &&
      /Y_CBCR_420_VENUS_UBWC/ && /secure: 1/ {
        if (match($0, /buffer_id: 0x[0-9a-fA-F]+/)) {
          id = substr($0, RSTART, RLENGTH)
          sub(/^buffer_id: /, "", id)
          print sample "\t" id
          exit
        }
      }
    ' "${surfaceflinger_file}" >>"${secure_surface_buffer_ids}"
  done

  total="$(wc -l <"${secure_surface_buffer_ids}" | tr -d ' ')"
  unique="$(cut -f2 "${secure_surface_buffer_ids}" | sort -u | wc -l | tr -d ' ')"
  {
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'secure_surface_buffer_samples=%s\n' "${total}"
    printf 'secure_surface_buffer_unique_ids=%s\n' "${unique}"
    printf 'extraction_rule=%s\n' 'Prime_PlayerActivity_SurfaceView_Y_CBCR_420_VENUS_UBWC_secure_1_buffer_id'
    printf 'tsv=%s\n' "${secure_surface_buffer_ids}"
  } >"${secure_surface_buffer_summary}"
}

capture_sample() {
  local index="$1"
  local elapsed="$2"
  local sample_dir
  local timestamp
  sample_dir="${artifact_dir}/sample_$(printf '%03d' "${index}")"
  timestamp="$(date -Is)"
  mkdir -p "${sample_dir}"

  capture_shell "${sample_dir}/focus.txt" '
    dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" || true
    dumpsys activity activities 2>/dev/null | grep -E "topResumedActivity|ResumedActivity|mResumedActivity" | head -30 || true
  '
  capture_shell "${sample_dir}/machine_state.txt" '
    printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || true)"
    printf "uptime_seconds=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null || true)"
    printf "surfaceflinger_pid=%s\n" "$(pidof /system/bin/surfaceflinger 2>/dev/null || pidof surfaceflinger 2>/dev/null || true)"
    printf "composer_pid=%s\n" "$(pidof vendor.qti.hardware.display.composer-service 2>/dev/null || pidof android.hardware.graphics.composer3-service.qti 2>/dev/null || true)"
    printf "system_server_pid=%s\n" "$(pidof system_server 2>/dev/null || true)"
    dumpsys power 2>/dev/null | grep -E "mWakefulness|Display Power" | head -20 || true
    dumpsys display 2>/dev/null | grep -E "mState=|Display Power" | head -20 || true
  '
  capture_shell "${sample_dir}/media_metrics.txt" 'dumpsys media.metrics'
  capture_shell "${sample_dir}/surfaceflinger.txt" 'dumpsys SurfaceFlinger'
  capture_shell "${sample_dir}/display.txt" 'dumpsys display'
  adb_cmd exec-out screencap -p >"${sample_dir}/screencap.png" 2>"${sample_dir}/screencap_stderr.txt" || true

  grep -aEi 'SurfaceView\[com\.amazon\.avod|PlayerActivity#|Output Layer .*SurfaceView|composition=|displayFrame=|secure:|protected|ColorFade|HWC layers' \
    "${sample_dir}/surfaceflinger.txt" >"${sample_dir}/surfaceflinger_prime_focus.txt" 2>/dev/null || true

  local player_focus_count
  local prime_focus_count
  local prime_surface_count
  local prime_secure_surface_count
  local secure_codec_count
  local secure_codec_max_playback_seconds
  local widevine_l5_count
  local audio_track_active_count
  local latest_secure_codec

  player_focus_count="$(count_regex 'com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity' "${sample_dir}/focus.txt")"
  prime_focus_count="$(count_regex 'com\.amazon\.avod\.thirdpartyclient' "${sample_dir}/focus.txt")"
  prime_surface_count="$(count_regex 'SurfaceView\[com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity\]' "${sample_dir}/surfaceflinger.txt")"
  prime_secure_surface_count="$(count_regex 'SurfaceView\[com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity\].*secure: 1|\(Secure\).*SurfaceView\[com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity\]' "${sample_dir}/surfaceflinger.txt")"
  secure_codec_count="$(count_regex 'c2\.qti\..*\.secure|android\.media\.mediacodec\.codec=.*secure' "${sample_dir}/media_metrics.txt")"
  secure_codec_max_playback_seconds="$(extract_max_playback_seconds "${sample_dir}/media_metrics.txt")"
  widevine_l5_count="$(count_regex 'opened_security_level=5|opened_security_level:5' "${sample_dir}/media_metrics.txt")"
  audio_track_active_count="$(count_regex 'STATE_ACTIVE|event#=start' "${sample_dir}/media_metrics.txt")"
  latest_secure_codec="$(
    grep -aEi 'c2\.qti\..*\.secure|android\.media\.mediacodec\.codec=.*secure' "${sample_dir}/media_metrics.txt" 2>/dev/null |
      tail -n 1 | sanitize_tsv_field || true
  )"

  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "${index}" "${timestamp}" "${elapsed}" "${player_focus_count}" \
    "${prime_focus_count}" "${prime_surface_count}" "${prime_secure_surface_count}" \
    "${secure_codec_count}" "${secure_codec_max_playback_seconds}" \
    "${widevine_l5_count}" "${audio_track_active_count}" \
    "sample_$(printf '%03d' "${index}")/screencap.png" \
    "${latest_secure_codec}" >>"${sample_summary}"
}

adb_state="$(adb_cmd get-state 2>/dev/null || true)"
if [[ "${adb_state}" != "device" ]]; then
  cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=prime_m9088_timed_visual_sampler_fail_no_adb
serial=${serial}
artifact_dir=${artifact_dir}
adb_state=${adb_state:-missing}
fail_reasons=adb_not_device
device_operation=readonly_adb_state_only
EOF
  cat "${summary}"
  exit 1
fi

collect_state_env "${initial_state}"
logcat_start="$(adb_shell 'date "+%m-%d %H:%M:%S.000"' | tail -n 1)"
adb -s "${serial}" logcat -v threadtime -T "${logcat_start}" -b main,system,crash,events,kernel \
  'SDM:W' 'SurfaceFlinger:W' 'AmazonVideo:V' 'MediaCodec:V' 'MediaDrm:V' \
  'AndroidRuntime:V' 'DEBUG:V' 'Watchdog:V' 'libc:W' '*:S' \
  >"${logcat_stream}" 2>"${logcat_stderr}" &
logcat_pid="$!"

printf 'sample_index\ttimestamp\telapsed_seconds\tplayer_focus_count\tprime_focus_count\tprime_surface_count\tprime_secure_surface_count\tsecure_codec_count\tsecure_codec_max_playback_seconds\twidevine_l5_count\taudio_track_active_count\tscreencap\tlatest_secure_codec\n' >"${sample_summary}"

start_epoch="$(date +%s)"
deadline=$((start_epoch + duration_seconds))
sample_index=0

while true; do
  now="$(date +%s)"
  elapsed=$((now - start_epoch))
  capture_sample "${sample_index}" "${elapsed}"
  sample_index=$((sample_index + 1))

  now="$(date +%s)"
  if (( now >= deadline )); then
    break
  fi

  remaining=$((deadline - now))
  sleep_seconds="${interval_seconds}"
  if (( remaining < sleep_seconds )); then
    sleep_seconds="${remaining}"
  fi
  sleep "${sleep_seconds}"
done

collect_state_env "${final_state}"
cleanup
logcat_pid=""

if [[ -s "${logcat_stream}" ]]; then
  size="$(wc -c <"${logcat_stream}" | tr -d ' ')"
  if [[ "${size}" =~ ^[0-9]+$ ]] && (( size > max_logcat_bytes )); then
    tail -c "${max_logcat_bytes}" "${logcat_stream}" >"${logcat_stream}.tail"
    mv "${logcat_stream}.tail" "${logcat_stream}"
  fi
fi

grep -aEai 'AmazonVideo|com\.amazon\.avod|PlayerActivity|Widevine|MediaDrm|c2\.qti|MediaCodec|AudioTrack|TB321FU_PROTECTED_RGB_TARGET|TB321FU_SECURE_EXIT|Invalid present fence|CreateFbId|dma_buf|BAD_DISPLAY|AtomicCommit|Fatal signal|crash|watchdog|panic|reboot|SurfaceFlinger|composer' \
  "${logcat_stream}" >"${logcat_focus}" 2>/dev/null || true

initial_boot_id="$(kv_value "${initial_state}" boot_id)"
final_boot_id="$(kv_value "${final_state}" boot_id)"
initial_sf_pid="$(kv_value "${initial_state}" surfaceflinger_pid)"
final_sf_pid="$(kv_value "${final_state}" surfaceflinger_pid)"
initial_composer_pid="$(kv_value "${initial_state}" composer_pid)"
final_composer_pid="$(kv_value "${final_state}" composer_pid)"
initial_system_server_pid="$(kv_value "${initial_state}" system_server_pid)"
final_system_server_pid="$(kv_value "${final_state}" system_server_pid)"

samples_collected="$(awk 'NR > 1 { count++ } END { print count + 0 }' "${sample_summary}")"
player_seen_samples="$(awk 'NR > 1 && $4 + 0 > 0 { count++ } END { print count + 0 }' "${sample_summary}")"
prime_seen_samples="$(awk 'NR > 1 && $5 + 0 > 0 { count++ } END { print count + 0 }' "${sample_summary}")"
secure_codec_seen_samples="$(awk 'NR > 1 && $8 + 0 > 0 { count++ } END { print count + 0 }' "${sample_summary}")"
max_secure_playback_seconds="$(awk 'NR > 1 && $9 + 0 > max { max = $9 + 0 } END { print max + 0 }' "${sample_summary}")"
widevine_l5_seen_samples="$(awk 'NR > 1 && $10 + 0 > 0 { count++ } END { print count + 0 }' "${sample_summary}")"
audio_active_seen_samples="$(awk 'NR > 1 && $11 + 0 > 0 { count++ } END { print count + 0 }' "${sample_summary}")"
extract_secure_surface_buffer_ids
secure_surface_buffer_samples="$(kv_value "${secure_surface_buffer_summary}" secure_surface_buffer_samples)"
secure_surface_buffer_unique_ids="$(kv_value "${secure_surface_buffer_summary}" secure_surface_buffer_unique_ids)"

protected_rgb_gpu_target_suppression_signal_count="$(count_regex 'TB321FU_PROTECTED_RGB_TARGET.*suppress=1' "${logcat_stream}")"
secure_exit_signal_count="$(count_regex 'TB321FU_SECURE_EXIT' "${logcat_stream}")"
invalid_present_fence_count="$(count_regex 'Invalid present fence' "${logcat_stream}")"
create_fb_id_failure_count="$(count_regex 'CreateFbId failed' "${logcat_stream}")"
dma_buf_map_attachment_failure_count="$(count_regex 'dma_buf_map_attachment failure' "${logcat_stream}")"
bad_display_signal_count="$(count_regex 'BAD_DISPLAY' "${logcat_stream}")"
focused_fatal_reset_signal_count="$(count_regex 'Fatal signal [0-9]+|Watchdog.*(killing|KILLING).*system|watchdog bite|Kernel panic|reboot: Restarting system|Restarting system with command|Subsys.*(restart|fatal)|SSR.*(restart|fatal)' "${logcat_stream}")"

fail_reasons=()
attention_reasons=()
[[ "$(kv_value "${final_state}" sys_boot_completed)" == "1" ]] || fail_reasons+=("boot_not_completed")
[[ "$(kv_value "${final_state}" slot)" == "_a" ]] || fail_reasons+=("slot_not_a")
[[ "$(kv_value "${final_state}" adb_shell_uid)" == "2000" ]] || attention_reasons+=("adb_uid_not_2000")
[[ "${initial_boot_id}" == "${final_boot_id}" ]] || fail_reasons+=("boot_id_changed")
[[ "${initial_sf_pid}" == "${final_sf_pid}" ]] || fail_reasons+=("surfaceflinger_pid_changed")
[[ "${initial_composer_pid}" == "${final_composer_pid}" ]] || fail_reasons+=("composer_pid_changed")
[[ "${initial_system_server_pid}" == "${final_system_server_pid}" ]] || fail_reasons+=("system_server_pid_changed")
[[ "${invalid_present_fence_count}" == "0" ]] || attention_reasons+=("invalid_present_fence_${invalid_present_fence_count}")
[[ "${create_fb_id_failure_count}" == "0" ]] || fail_reasons+=("create_fb_id_failure_${create_fb_id_failure_count}")
[[ "${dma_buf_map_attachment_failure_count}" == "0" ]] || fail_reasons+=("dma_buf_map_attachment_failure_${dma_buf_map_attachment_failure_count}")
[[ "${bad_display_signal_count}" == "0" ]] || fail_reasons+=("bad_display_${bad_display_signal_count}")
[[ "${focused_fatal_reset_signal_count}" == "0" ]] || fail_reasons+=("focused_fatal_reset_${focused_fatal_reset_signal_count}")
if (( player_seen_samples > 0 && secure_codec_seen_samples > 0 && secure_surface_buffer_samples == 0 )); then
  attention_reasons+=("secure_codec_seen_but_no_secure_surface_buffer_id")
fi

classification="prime_m9088_timed_visual_sampler_no_secure_decode_seen"
exit_code=0
if (( ${#fail_reasons[@]} > 0 )); then
  classification="prime_m9088_timed_visual_sampler_fail"
  exit_code=1
elif (( player_seen_samples == 0 )); then
  classification="prime_m9088_timed_visual_sampler_no_player_foreground"
  exit_code=10
elif (( secure_codec_seen_samples > 0 )); then
  classification="prime_m9088_timed_visual_sampler_secure_decode_seen_visual_needs_review"
fi

cat >"${summary}" <<EOF
timestamp=$(date -Is)
classification=${classification}
serial=${serial}
artifact_dir=${artifact_dir}
duration_seconds=${duration_seconds}
interval_seconds=${interval_seconds}
samples_collected=${samples_collected}
player_seen_samples=${player_seen_samples}
prime_seen_samples=${prime_seen_samples}
secure_codec_seen_samples=${secure_codec_seen_samples}
max_secure_playback_seconds=${max_secure_playback_seconds}
widevine_l5_seen_samples=${widevine_l5_seen_samples}
audio_active_seen_samples=${audio_active_seen_samples}
secure_surface_buffer_samples=${secure_surface_buffer_samples}
secure_surface_buffer_unique_ids=${secure_surface_buffer_unique_ids}
secure_surface_buffer_ids=${secure_surface_buffer_ids}
initial_boot_id=${initial_boot_id}
final_boot_id=${final_boot_id}
initial_surfaceflinger_pid=${initial_sf_pid}
final_surfaceflinger_pid=${final_sf_pid}
initial_composer_pid=${initial_composer_pid}
final_composer_pid=${final_composer_pid}
initial_system_server_pid=${initial_system_server_pid}
final_system_server_pid=${final_system_server_pid}
protected_rgb_gpu_target_suppression_signal_count=${protected_rgb_gpu_target_suppression_signal_count}
secure_exit_signal_count=${secure_exit_signal_count}
invalid_present_fence_count=${invalid_present_fence_count}
create_fb_id_failure_count=${create_fb_id_failure_count}
dma_buf_map_attachment_failure_count=${dma_buf_map_attachment_failure_count}
bad_display_signal_count=${bad_display_signal_count}
focused_fatal_reset_signal_count=${focused_fatal_reset_signal_count}
fail_reasons=$(join_csv "${fail_reasons[@]}")
attention_reasons=$(join_csv "${attention_reasons[@]}")
sample_summary=${sample_summary}
logcat_stream=${logcat_stream}
logcat_focus=${logcat_focus}
evidence_use=diagnostic_prime_m9088_visual_spinner_vs_secure_decode_timeline
device_operation=scoped_adb_readonly_timed_visual_sampler_no_app_control_no_reboot_no_flash_no_property_change
EOF

cat "${summary}"
exit "${exit_code}"
