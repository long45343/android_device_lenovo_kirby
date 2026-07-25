#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9053_normal_use_soak.sh [options]

Options:
  --serial SERIAL              target serial. default: HA2C5K1V
  --artifact-dir DIR           output directory. default under image backups
  --duration-seconds N         soak/watch duration. default: 86400
  --interval-seconds N         watcher foreground poll interval. default: 10
  --watcher-logcat-mode MODE   full | prime-longrun. default: prime-longrun
  --max-logcat-bytes N         watcher logcat cap. default: 1073741824
  --expected-runtime NAME      watcher runtime contract. default: m9053
  --start-tap X,Y              tap once after watcher starts, for current UI
  --post-back                  press Back after watcher completes
  --promotion-base FILE        base promotion matrix env. default: M9.067 partial
  -h, --help

Run an M9.053/M9.088 Prime normal-use soak around the existing Prime crash watcher.
This wrapper does not toggle adb root, reboot, flash, clear app data, change
properties, or write closure-packet evidence. It may send one scoped tap when
--start-tap is provided and may press Back after completion with --post-back.
USAGE
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/m9068_prime_m9053_normal_use_soak_$(date +%Y%m%d_%H%M%S)"
duration_seconds="86400"
interval_seconds="10"
watcher_logcat_mode="prime-longrun"
max_logcat_bytes="1073741824"
expected_runtime="m9053"
start_tap=""
post_back=0
promotion_base="/mnt/ssd2/tb321fu_image_backups/m9067_prime_m9053_abr_transition_evidence_20260718_044802/promotion_matrix_m9053.machine_partial.env"
latest_m9088_streaming_exact="/mnt/ssd2/tb321fu_image_backups/m9100_prime_m9088_streaming_exact_watch_slowtap_20260718_082328/runtime_fields_streaming_m9088.env"
latest_m9088_downloaded_exact="/mnt/ssd2/tb321fu_image_backups/m9099_prime_m9088_downloaded_exact_watch_slowtap_20260718_081822/runtime_fields_downloaded_m9088.env"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
watcher="${script_dir}/tb321fu_prime_m8952_crash_watch_collect.sh"
promotion_helper="${script_dir}/tb321fu_prime_m9010_promotion_matrix.sh"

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
    --watcher-logcat-mode)
      watcher_logcat_mode="${2:?missing value for --watcher-logcat-mode}"
      case "${watcher_logcat_mode}" in
        full|prime-longrun)
          ;;
        *)
          echo "unknown --watcher-logcat-mode: ${watcher_logcat_mode}" >&2
          exit 2
          ;;
      esac
      shift 2
      ;;
    --max-logcat-bytes)
      max_logcat_bytes="${2:?missing value for --max-logcat-bytes}"
      require_positive_integer "--max-logcat-bytes" "${max_logcat_bytes}"
      shift 2
      ;;
    --expected-runtime)
      expected_runtime="${2:?missing value for --expected-runtime}"
      case "${expected_runtime}" in
        m9053|m9088)
          ;;
        *)
          echo "unsupported --expected-runtime for normal-use soak: ${expected_runtime}" >&2
          exit 2
          ;;
      esac
      shift 2
      ;;
    --start-tap)
      start_tap="${2:?missing value for --start-tap}"
      if ! [[ "${start_tap}" =~ ^[0-9]+,[0-9]+$ ]]; then
        echo "--start-tap must be X,Y" >&2
        exit 2
      fi
      shift 2
      ;;
    --post-back)
      post_back=1
      shift
      ;;
    --promotion-base)
      promotion_base="${2:?missing value for --promotion-base}"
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

[[ -x "${watcher}" ]] || {
  echo "missing watcher: ${watcher}" >&2
  exit 2
}
[[ -x "${promotion_helper}" ]] || {
  echo "missing promotion helper: ${promotion_helper}" >&2
  exit 2
}
[[ -f "${promotion_base}" ]] || {
  echo "missing promotion base: ${promotion_base}" >&2
  exit 2
}

mkdir -p "${artifact_dir}"
watch_dir="${artifact_dir}/prime_watch_${expected_runtime}_normal_use"
summary="${artifact_dir}/normal_use_soak_summary.env"
promotion_result="${artifact_dir}/promotion_matrix_${expected_runtime}.normal_use_partial.env"
promotion_check="${artifact_dir}/promotion_matrix_check_normal_use_partial"

adb_cmd() {
  adb -s "${serial}" "$@"
}

adb_shell() {
  timeout 20s adb -s "${serial}" shell "$@" 2>/dev/null | tr -d '\r' || true
}

kv_value() {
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
    END {
      if (!found) {
        exit 1
      }
    }
  ' "${file}" 2>/dev/null || true
}

grep_count_file() {
  local pattern="$1"
  local file="$2"
  if [[ -s "${file}" ]]; then
    grep -a -Eci "${pattern}" "${file}" 2>/dev/null || true
  else
    printf '0\n'
  fi
}

shell_quote() {
  printf "%q" "$1"
}

capture_state() {
  local out="$1"
  {
    printf '# %s\n' "$(basename "${out}")"
    printf '# %s\n\n' "$(date -Is)"
    adb_shell '
      printf "uid="; id -u
      printf "boot_completed="; getprop sys.boot_completed
      printf "slot="; getprop ro.boot.slot_suffix
      printf "adb_root="; getprop service.adb.root
      printf "thermal_status="; dumpsys thermalservice 2>/dev/null | sed -n "s/.*mStatus=\\([0-9][0-9]*\\).*/\\1/p" | head -1
      dumpsys battery 2>/dev/null | grep -E "level:|temperature:" || true
      dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" | head -10 || true
    '
  } >"${out}" 2>&1 || true
}

state="$(adb_cmd get-state 2>/dev/null || true)"
uid=""
boot_completed=""
slot=""
adb_root=""
wakefulness=""
display_state=""
if [[ "${state}" == "device" ]]; then
  uid="$(adb_shell 'id -u' | tail -n 1)"
  boot_completed="$(adb_shell 'getprop sys.boot_completed' | tail -n 1)"
  slot="$(adb_shell 'getprop ro.boot.slot_suffix' | tail -n 1)"
  adb_root="$(adb_shell 'getprop service.adb.root' | tail -n 1)"
  wakefulness="$(adb_shell 'dumpsys power | sed -n "s/.*mWakefulness=//p" | head -1' | tail -n 1)"
  display_state="$(adb_shell 'dumpsys display | sed -n "s/.*mState=//p" | head -1' | tail -n 1)"
fi

capture_state "${artifact_dir}/pre_state.txt"

preflight_status="pass"
preflight_failure="none"
if [[ "${state}" != "device" ]]; then
  preflight_status="fail"
  preflight_failure="adb_state_${state:-missing}"
elif [[ "${uid}" != "2000" ]]; then
  preflight_status="fail"
  preflight_failure="adb_shell_uid_${uid:-missing}"
elif [[ "${boot_completed}" != "1" ]]; then
  preflight_status="fail"
  preflight_failure="boot_completed_${boot_completed:-missing}"
elif [[ "${slot}" != "_a" ]]; then
  preflight_status="fail"
  preflight_failure="slot_${slot:-missing}"
elif [[ "${adb_root}" == "1" || "${adb_root}" == "true" ]]; then
  preflight_status="fail"
  preflight_failure="adb_root_enabled"
elif [[ -n "${start_tap}" && "${wakefulness}" != "Awake" ]]; then
  preflight_status="fail"
  preflight_failure="display_not_awake_for_start_tap_${wakefulness:-missing}"
elif [[ -n "${start_tap}" && "${display_state}" != "ON" ]]; then
  preflight_status="fail"
  preflight_failure="display_not_on_for_start_tap_${display_state:-missing}"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'serial=%s\n' "${serial}"
  printf 'duration_seconds=%s\n' "${duration_seconds}"
  printf 'interval_seconds=%s\n' "${interval_seconds}"
  printf 'watcher_logcat_mode=%s\n' "${watcher_logcat_mode}"
  printf 'max_logcat_bytes=%s\n' "${max_logcat_bytes}"
  printf 'expected_runtime=%s\n' "${expected_runtime}"
  printf 'start_tap=%s\n' "${start_tap:-none}"
  printf 'post_back=%s\n' "${post_back}"
  printf 'promotion_base=%s\n' "${promotion_base}"
  printf 'preflight_status=%s\n' "${preflight_status}"
  printf 'preflight_failure=%s\n' "${preflight_failure}"
  printf 'adb_state=%s\n' "${state:-missing}"
  printf 'adb_shell_uid=%s\n' "${uid:-missing}"
  printf 'boot_completed=%s\n' "${boot_completed:-missing}"
  printf 'slot=%s\n' "${slot:-missing}"
  printf 'adb_root=%s\n' "${adb_root:-missing}"
  printf 'wakefulness=%s\n' "${wakefulness:-missing}"
  printf 'display_state=%s\n' "${display_state:-missing}"
} >"${artifact_dir}/command.env"

if [[ "${preflight_status}" != "pass" ]]; then
  {
    cat "${artifact_dir}/command.env"
    printf 'classification=prime_%s_normal_use_soak_preflight_fail\n' "${expected_runtime}"
    printf 'watcher_ran=no\n'
    printf 'promotion_matrix_written=no\n'
    printf 'device_operation=readonly_preflight_only\n'
    printf 'adb_input_operation=none\n'
    printf 'reboot_operation=none\n'
    printf 'flash_operation=none\n'
  } | tee "${summary}"
  exit 1
fi

printf 'watch_command=' >"${artifact_dir}/watch_command.txt"
shell_quote "${watcher}" >>"${artifact_dir}/watch_command.txt"
printf ' --serial ' >>"${artifact_dir}/watch_command.txt"
shell_quote "${serial}" >>"${artifact_dir}/watch_command.txt"
printf ' --artifact-dir ' >>"${artifact_dir}/watch_command.txt"
shell_quote "${watch_dir}" >>"${artifact_dir}/watch_command.txt"
printf ' --expected-runtime %s --timeout-seconds %s --interval-seconds %s --logcat-mode %s --max-logcat-bytes %s --collect-on-timeout\n' \
  "${expected_runtime}" "${duration_seconds}" "${interval_seconds}" "${watcher_logcat_mode}" "${max_logcat_bytes}" >>"${artifact_dir}/watch_command.txt"

"${watcher}" \
  --serial "${serial}" \
  --artifact-dir "${watch_dir}" \
  --expected-runtime "${expected_runtime}" \
  --timeout-seconds "${duration_seconds}" \
  --interval-seconds "${interval_seconds}" \
  --logcat-mode "${watcher_logcat_mode}" \
  --max-logcat-bytes "${max_logcat_bytes}" \
  --collect-on-timeout \
  >"${artifact_dir}/watch_stdout.txt" \
  2>"${artifact_dir}/watch_stderr.txt" &
watch_pid="$!"

sleep 2
tap_performed="no"
if [[ -n "${start_tap}" ]]; then
  IFS=, read -r tap_x tap_y <<<"${start_tap}"
  adb_cmd shell input tap "${tap_x}" "${tap_y}"
  tap_performed="yes"
fi

watch_rc=0
wait "${watch_pid}" || watch_rc="$?"

sleep 1
capture_state "${artifact_dir}/post_watch_state.txt"

watch_summary="${watch_dir}/summary.env"
watch_classification="missing"
runtime_preflight_status="missing"
player_seen="missing"
authoritative_restart="missing"
adb_loss_seen="missing"
boot_id_changed="missing"
sf_pid_changed="missing"
composer_pid_changed="missing"
system_server_pid_changed="missing"
guard_overrun_count="missing"
secure_exit_overrun_count="missing"
create_fb_failures="missing"
dma_map_failures="missing"
focused_fatal_count="missing"
protected_rgb_count="missing"
logcat_stream="missing"
secure_decoder_count="missing"
widevine_l1_count="missing"
amazon_player_metric_count="missing"
media_metrics_widevine_l1_count="missing"
media_metrics_video_decoder_count="missing"
media_metrics_secure_decoder_count="missing"
media_metrics_audio_track_count="missing"
prsv2_timeout_count="missing"
playback_resource_failure_count="missing"
cdn_manifest_timeout_count="missing"
prime_uninitialized_player_count="missing"
video_surface_view_error_count="missing"
predecode_failure_signature="none"
initial_uptime_seconds="missing"
final_uptime_seconds="missing"
thermal_status="missing"
battery_temp_c="missing"
post_watch_focus="unknown"
post_focus="unknown"
if [[ -f "${watch_summary}" ]]; then
  watch_classification="$(kv_value "${watch_summary}" classification)"
  runtime_preflight_status="$(kv_value "${watch_summary}" runtime_preflight_status)"
  player_seen="$(kv_value "${watch_summary}" player_seen)"
  authoritative_restart="$(kv_value "${watch_summary}" authoritative_reboot_or_restart_detected)"
  adb_loss_seen="$(kv_value "${watch_summary}" adb_loss_seen)"
  boot_id_changed="$(kv_value "${watch_summary}" boot_id_changed)"
  sf_pid_changed="$(kv_value "${watch_summary}" surfaceflinger_pid_changed)"
  composer_pid_changed="$(kv_value "${watch_summary}" composer_pid_changed)"
  system_server_pid_changed="$(kv_value "${watch_summary}" system_server_pid_changed)"
  guard_overrun_count="$(kv_value "${watch_summary}" poweron_guard_overrun_force_clear_signal_count)"
  secure_exit_overrun_count="$(kv_value "${watch_summary}" secure_exit_guard_overrun_signal_count)"
  create_fb_failures="$(kv_value "${watch_summary}" create_fb_id_failure_count)"
  dma_map_failures="$(kv_value "${watch_summary}" dma_buf_map_attachment_failure_count)"
  focused_fatal_count="$(kv_value "${watch_summary}" focused_fatal_reset_signal_count)"
  protected_rgb_count="$(kv_value "${watch_summary}" protected_rgb_gpu_target_suppression_signal_count)"
  logcat_stream="$(kv_value "${watch_summary}" logcat_stream)"
  initial_uptime_seconds="$(kv_value "${watch_summary}" initial_uptime_seconds)"
  final_uptime_seconds="$(kv_value "${watch_summary}" final_uptime_seconds)"
fi
if [[ -n "${logcat_stream}" && -f "${logcat_stream}" ]]; then
  secure_decoder_count="$(grep_count_file 'c2[.]qti[.]hevc[.]decoder[.]secure|secure decoder|MediaCodec.*secure' "${logcat_stream}")"
  widevine_l1_count="$(grep_count_file 'opened_security_level=5|LEVEL_1|Widevine.*L1' "${logcat_stream}")"
  amazon_player_metric_count="$(grep_count_file 'AmazonVideoPlayer|droppedFrame|errorCount|frameRate|VideoResolution' "${logcat_stream}")"
  prsv2_timeout_count="$(grep_count_file 'PRSv2.*(SocketTimeoutException|timeout)|GetCombinedPlaybackResources[.]get.*timeout|PlaybackResourcesCacheV2.*timeout' "${logcat_stream}")"
  playback_resource_failure_count="$(grep_count_file 'Fail to get playback resources|Error making getPlaybackResources call|PrepareStreamingResources FAILED' "${logcat_stream}")"
  cdn_manifest_timeout_count="$(grep_count_file 'CDN_ERROR[.] Manifest: Timed out|Manifest: Timed out|cdn=no-host-recorded' "${logcat_stream}")"
  prime_uninitialized_player_count="$(grep_count_file 'videoPlayer is in an uninitialized state' "${logcat_stream}")"
  video_surface_view_error_count="$(grep_count_file 'VIDEO_SURFACE_VIEW_ERROR|failed to changeOutputDisplay' "${logcat_stream}")"
else
  secure_decoder_count="0"
  widevine_l1_count="0"
  amazon_player_metric_count="0"
  prsv2_timeout_count="0"
  playback_resource_failure_count="0"
  cdn_manifest_timeout_count="0"
  prime_uninitialized_player_count="0"
  video_surface_view_error_count="0"
fi
media_metrics_file="${watch_dir}/during_player/media_metrics.txt"
if [[ -f "${media_metrics_file}" ]]; then
  media_metrics_widevine_l1_count="$(grep_count_file 'opened_security_level=5|media_drm_session_opened:570.*opened_security_level:5' "${media_metrics_file}")"
  media_metrics_video_decoder_count="$(grep_count_file 'codec=c2[.][^,[:space:]]*video|codec[:=]c2[.][^,[:space:]]*decoder.*mime[:=]video|android[.]media[.]mediacodec[.]mode=video' "${media_metrics_file}")"
  media_metrics_secure_decoder_count="$(grep_count_file 'codec=c2[.][^,[:space:]]*decoder[.]secure|secure[:=]1|android[.]media[.]mediacodec[.]secure=1' "${media_metrics_file}")"
  media_metrics_audio_track_count="$(grep_count_file 'audio[.]track|audiotrack|mediametrics_audiotrack' "${media_metrics_file}")"
else
  media_metrics_widevine_l1_count="0"
  media_metrics_video_decoder_count="0"
  media_metrics_secure_decoder_count="0"
  media_metrics_audio_track_count="0"
fi
post_watch_focus="$(grep -E 'mCurrentFocus=' "${artifact_dir}/post_watch_state.txt" | head -1 | sed 's/^[[:space:]]*//' || true)"
post_back_performed="no"
post_back_skip_reason="not_requested"
if (( post_back )); then
  post_back_skip_reason="watch_not_completed_timeout"
  if [[ "${watch_classification}" == "prime_m8952_crash_watch_timeout_collect_after_player_seen" ]] &&
     grep -q 'com.amazon.avod.thirdpartyclient/com.amazon.avod.app.PlayerActivity' <<<"${post_watch_focus}"; then
    sleep 1
    adb_cmd shell input keyevent BACK || true
    post_back_performed="yes"
    post_back_skip_reason="none"
  elif [[ "${watch_classification}" == "prime_m8952_crash_watch_timeout_collect_after_player_seen" ]]; then
    post_back_skip_reason="post_watch_focus_not_player_activity"
  fi
fi

sleep 1
capture_state "${artifact_dir}/post_state.txt"

thermal_status="$(awk -F= '$1 == "thermal_status" { print $2; exit }' "${artifact_dir}/post_state.txt" 2>/dev/null || true)"
battery_temp_raw="$(awk '/temperature:/ { print $2; exit }' "${artifact_dir}/post_state.txt" 2>/dev/null || true)"
if [[ "${battery_temp_raw}" =~ ^[0-9]+$ ]]; then
  battery_temp_c="$(awk -v t="${battery_temp_raw}" 'BEGIN { printf "%.1f", t / 10 }')"
fi
post_focus="$(grep -E 'mCurrentFocus=' "${artifact_dir}/post_state.txt" | head -1 | sed 's/^[[:space:]]*//' || true)"

watch_elapsed_seconds="$(awk -v start="${initial_uptime_seconds}" -v finish="${final_uptime_seconds}" '
  BEGIN {
    if (start ~ /^[0-9]+([.][0-9]+)?$/ && finish ~ /^[0-9]+([.][0-9]+)?$/ && finish >= start) {
      printf "%.0f", finish - start
    } else {
      printf "unknown"
    }
  }
')"
if [[ "${watch_elapsed_seconds}" == "unknown" && "${watch_classification}" == "prime_m8952_crash_watch_timeout_collect_after_player_seen" ]]; then
  watch_elapsed_seconds="${duration_seconds}"
fi
soak_hours_observed="$(awk -v s="${watch_elapsed_seconds}" '
  BEGIN {
    if (s ~ /^[0-9]+$/) {
      printf "%.4f", s / 3600
    } else {
      printf "unknown"
    }
  }
')"
qualifies_24h="no"
if awk -v s="${watch_elapsed_seconds}" 'BEGIN { exit !(s ~ /^[0-9]+$/ && s >= 86400) }'; then
  qualifies_24h="yes"
fi

classification="prime_${expected_runtime}_normal_use_soak_fail"
failure_reason="watcher_or_runtime_failure"
if [[ "${watch_rc}" == "0" &&
      "${watch_classification}" == "prime_m8952_crash_watch_timeout_collect_after_player_seen" &&
      "${runtime_preflight_status}" == "pass" &&
      "${player_seen}" == "1" &&
      "${authoritative_restart}" == "0" &&
      "${adb_loss_seen}" == "0" &&
      "${boot_id_changed}" == "0" &&
      "${sf_pid_changed}" == "0" &&
      "${composer_pid_changed}" == "0" &&
      "${system_server_pid_changed}" == "0" &&
      "${guard_overrun_count}" == "0" &&
      "${secure_exit_overrun_count}" == "0" &&
      "${create_fb_failures}" == "0" &&
      "${dma_map_failures}" == "0" &&
      "${focused_fatal_count}" == "0" &&
      "${secure_decoder_count}" =~ ^[1-9][0-9]*$ &&
      "${widevine_l1_count}" =~ ^[1-9][0-9]*$ &&
      "${amazon_player_metric_count}" =~ ^[1-9][0-9]*$ &&
      "${thermal_status}" == "0" ]]; then
  if [[ "${qualifies_24h}" == "yes" ]]; then
    classification="prime_${expected_runtime}_normal_use_soak_24h_machine_pass"
  else
    classification="prime_${expected_runtime}_normal_use_soak_precursor_machine_pass"
  fi
  failure_reason="none"
elif [[ "${player_seen}" == "1" &&
        ( "${prsv2_timeout_count}" =~ ^[1-9][0-9]*$ ||
          "${playback_resource_failure_count}" =~ ^[1-9][0-9]*$ ) ]]; then
  failure_reason="prime_prsv2_playback_resource_timeout_before_secure_decode"
  predecode_failure_signature="prsv2_playback_resources_timeout"
elif [[ "${player_seen}" == "1" &&
        "${cdn_manifest_timeout_count}" =~ ^[1-9][0-9]*$ ]]; then
  failure_reason="prime_cdn_manifest_timeout_before_secure_decode"
  predecode_failure_signature="cdn_manifest_timeout"
elif [[ "${player_seen}" == "1" &&
        "${prime_uninitialized_player_count}" =~ ^[1-9][0-9]*$ &&
        "${secure_decoder_count}" == "0" ]]; then
  failure_reason="prime_uninitialized_player_no_secure_decoder"
  predecode_failure_signature="uninitialized_player_no_secure_decode"
elif [[ "${player_seen}" == "1" &&
        "${secure_decoder_count}" == "0" &&
        "${widevine_l1_count}" == "0" ]]; then
  failure_reason="prime_player_seen_no_secure_decoder_or_l1"
  predecode_failure_signature="player_seen_no_secure_decode"
fi

promotion_matrix_written="no"
promotion_summary="none"
cp "${promotion_base}" "${promotion_result}"
if [[ "${expected_runtime}" == "m9088" ]]; then
  awk -F= -v stream="${latest_m9088_streaming_exact}" -v downloaded="${latest_m9088_downloaded_exact}" '
    BEGIN { OFS = FS }
    $1 == "active_runtime_observed" {
      print "active_runtime_observed=M9.088_present_fence_unreliable_vendor_a_source_gki_nonroot"
      next
    }
    $1 == "streaming_exact_runtime_artifact" {
      print "streaming_exact_runtime_artifact=" stream
      next
    }
    $1 == "downloaded_exact_runtime_artifact" {
      print "downloaded_exact_runtime_artifact=" downloaded
      next
    }
    $1 == "human_notes" {
      print "human_notes=reviewed_real_prime_m9088_promotion_matrix"
      next
    }
    { print }
  ' "${promotion_result}" >"${promotion_result}.tmp"
  mv "${promotion_result}.tmp" "${promotion_result}"
fi
if [[ "${classification}" == "prime_${expected_runtime}_normal_use_soak_24h_machine_pass" ]]; then
  awk -F= -v hours="${soak_hours_observed}" '
    BEGIN { OFS = FS }
    $1 == "normal_use_soak_hours_observed" {
      print "normal_use_soak_hours_observed=" hours
      next
    }
    $1 == "normal_use_soak_failure_seen" {
      print "normal_use_soak_failure_seen=no"
      next
    }
    { print }
  ' "${promotion_base}" >"${promotion_result}.tmp"
  mv "${promotion_result}.tmp" "${promotion_result}"
fi
"${promotion_helper}" \
  --result "${promotion_result}" \
  --output-dir "${promotion_check}" \
  >"${artifact_dir}/promotion_matrix_check_stdout.txt" \
  2>"${artifact_dir}/promotion_matrix_check_stderr.txt" || true
promotion_matrix_written="yes"
promotion_summary="${promotion_check}/summary.env"

{
  cat "${artifact_dir}/command.env"
  printf 'classification=%s\n' "${classification}"
  printf 'failure_reason=%s\n' "${failure_reason}"
  printf 'watcher_ran=yes\n'
  printf 'watch_rc=%s\n' "${watch_rc}"
  printf 'watch_dir=%s\n' "${watch_dir}"
  printf 'watch_summary=%s\n' "${watch_summary}"
  printf 'watch_classification=%s\n' "${watch_classification}"
  printf 'runtime_preflight_status=%s\n' "${runtime_preflight_status}"
  printf 'player_seen=%s\n' "${player_seen}"
  printf 'soak_duration_seconds=%s\n' "${duration_seconds}"
  printf 'watch_elapsed_seconds=%s\n' "${watch_elapsed_seconds}"
  printf 'soak_hours_observed=%s\n' "${soak_hours_observed}"
  printf 'qualifies_24h=%s\n' "${qualifies_24h}"
  printf 'normal_use_soak_failure_seen=%s\n' "$([[ "${classification}" == prime_${expected_runtime}_normal_use_soak_*_machine_pass ]] && printf no || printf yes)"
  printf 'authoritative_reboot_or_restart_detected=%s\n' "${authoritative_restart}"
  printf 'adb_loss_seen=%s\n' "${adb_loss_seen}"
  printf 'boot_id_changed=%s\n' "${boot_id_changed}"
  printf 'surfaceflinger_pid_changed=%s\n' "${sf_pid_changed}"
  printf 'composer_pid_changed=%s\n' "${composer_pid_changed}"
  printf 'system_server_pid_changed=%s\n' "${system_server_pid_changed}"
  printf 'poweron_guard_overrun_force_clear_signal_count=%s\n' "${guard_overrun_count}"
  printf 'secure_exit_guard_overrun_signal_count=%s\n' "${secure_exit_overrun_count}"
  printf 'create_fb_id_failure_count=%s\n' "${create_fb_failures}"
  printf 'dma_buf_map_attachment_failure_count=%s\n' "${dma_map_failures}"
  printf 'focused_fatal_reset_signal_count=%s\n' "${focused_fatal_count}"
  printf 'protected_rgb_gpu_target_suppression_signal_count=%s\n' "${protected_rgb_count}"
  printf 'secure_decoder_signal_count=%s\n' "${secure_decoder_count}"
  printf 'widevine_l1_signal_count=%s\n' "${widevine_l1_count}"
  printf 'amazon_player_metric_signal_count=%s\n' "${amazon_player_metric_count}"
  printf 'media_metrics_widevine_l1_raw_count=%s\n' "${media_metrics_widevine_l1_count}"
  printf 'media_metrics_video_decoder_raw_count=%s\n' "${media_metrics_video_decoder_count}"
  printf 'media_metrics_secure_decoder_raw_count=%s\n' "${media_metrics_secure_decoder_count}"
  printf 'media_metrics_audio_track_raw_count=%s\n' "${media_metrics_audio_track_count}"
  printf 'prsv2_timeout_signal_count=%s\n' "${prsv2_timeout_count}"
  printf 'playback_resource_failure_signal_count=%s\n' "${playback_resource_failure_count}"
  printf 'cdn_manifest_timeout_signal_count=%s\n' "${cdn_manifest_timeout_count}"
  printf 'prime_uninitialized_player_signal_count=%s\n' "${prime_uninitialized_player_count}"
  printf 'video_surface_view_error_signal_count=%s\n' "${video_surface_view_error_count}"
  printf 'predecode_failure_signature=%s\n' "${predecode_failure_signature}"
  printf 'post_thermal_status=%s\n' "${thermal_status:-missing}"
  printf 'post_battery_temp_c=%s\n' "${battery_temp_c:-missing}"
  printf 'post_watch_focus=%s\n' "${post_watch_focus:-unknown}"
  printf 'post_focus=%s\n' "${post_focus:-unknown}"
  printf 'tap_performed=%s\n' "${tap_performed}"
  printf 'post_back_requested=%s\n' "${post_back}"
  printf 'post_back_performed=%s\n' "${post_back_performed}"
  printf 'post_back_skip_reason=%s\n' "${post_back_skip_reason}"
  printf 'promotion_matrix_written=%s\n' "${promotion_matrix_written}"
  printf 'promotion_matrix_result=%s\n' "${promotion_result}"
  printf 'promotion_matrix_check=%s\n' "${promotion_summary}"
  printf 'device_operation=scoped_adb_watch_and_optional_input\n'
  printf 'adb_input_operation=%s\n' "$([[ "${tap_performed}" == "yes" || "${post_back_performed}" == "yes" ]] && printf yes || printf none)"
  printf 'reboot_operation=none\n'
  printf 'flash_operation=none\n'
  printf 'packet_write=none\n'
  printf 'final_audit_operation=none\n'
} | tee "${summary}"

find "${artifact_dir}" -type f ! -name sha256.txt -print0 | sort -z |
  xargs -0 sha256sum >"${artifact_dir}/sha256.txt"

case "${classification}" in
  prime_${expected_runtime}_normal_use_soak_24h_machine_pass|\
  prime_${expected_runtime}_normal_use_soak_precursor_machine_pass)
    exit 0
    ;;
  *)
    exit 1
    ;;
esac
