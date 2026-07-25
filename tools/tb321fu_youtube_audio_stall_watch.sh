#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_youtube_audio_stall_watch.sh [--serial SERIAL] [--artifact-dir DIR] [--watch-seconds N] [--sample-interval N]

Collect a lightweight read-only watch around the reported YouTube windowed
playback audio-stall hardening case. The tool does not launch YouTube, press
keys, change properties, toggle adb root, reboot, flash, or clear logcat.

Start this while the tester keeps YouTube playing in the target windowed mode.
If the tester notices the audio stop, leave the device as-is until the watch
finishes so the end-state samples remain causal.
USAGE
}

serial="HA2C5K1V"
artifact_dir=""
watch_seconds="600"
sample_interval="10"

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
    --watch-seconds)
      watch_seconds="${2:?missing value for --watch-seconds}"
      shift 2
      ;;
    --sample-interval)
      sample_interval="${2:?missing value for --sample-interval}"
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

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/youtube_audio_stall_watch_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$artifact_dir"

adb_shell() {
  adb -s "$serial" shell "$@" | tr -d '\r'
}

run() {
  local name="$1"
  shift
  {
    echo "# $name"
    echo "# $(date -Is)"
    "$@"
  } >"$artifact_dir/$name.txt" 2>&1 || true
}

focus_command='
printf "device_date=%s\n" "$(date -Iseconds)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "adb_root=%s\n" "$(getprop service.adb.root)"
printf "\n== focus ==\n"
dumpsys activity activities 2>/dev/null | grep -Ei "topResumedActivity|ResumedActivity|mFocusedApp|mCurrentFocus|com.google.android.youtube|youtube|com.amazon.avod.thirdpartyclient" | head -120 || true
printf "\n== window ==\n"
dumpsys window 2>/dev/null | grep -Ei "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState|com.google.android.youtube|youtube|com.amazon.avod.thirdpartyclient" | head -120 || true
printf "\n== media session focus ==\n"
dumpsys media_session 2>/dev/null | grep -Ei "com.google.android.youtube|youtube|state=|PlaybackState|active|metadata|volume|session" | head -240 || true
printf "\n== audio focus/playback focus ==\n"
dumpsys audio 2>/dev/null | grep -Ei "com.google.android.youtube|youtube|AudioFocus|focus stack|PlaybackActivityMonitor|AudioPlaybackConfiguration|PLAYER_STATE|USAGE_MEDIA|isActive|uid|pid" | head -260 || true
'

sample_command='
printf "sample_date=%s\n" "$(date -Iseconds)"
printf "focus="
dumpsys window 2>/dev/null | sed -n "s/.*mCurrentFocus=//p" | head -1
printf "top="
dumpsys activity activities 2>/dev/null | sed -n "s/.*topResumedActivity=//p" | head -1
printf "\n-- media_session --\n"
dumpsys media_session 2>/dev/null | grep -Ei "com.google.android.youtube|youtube|state=|PlaybackState|active|session" | head -120 || true
printf "\n-- audio --\n"
dumpsys audio 2>/dev/null | grep -Ei "com.google.android.youtube|youtube|AudioFocus|AudioPlaybackConfiguration|PLAYER_STATE|USAGE_MEDIA|isActive|uid|pid" | head -140 || true
printf "\n-- audio_flinger focus --\n"
dumpsys media.audio_flinger 2>/dev/null | grep -Ei "underrun|xrun|standby|active|Track|Thread|offload|mixer" | head -160 || true
'

run adb_state adb -s "$serial" get-state
run packages adb_shell '
cmd package list packages | grep -Ei "youtube|google.android.youtube" || true
dumpsys package com.google.android.youtube 2>/dev/null | grep -E "Package \\[|versionName|versionCode|targetSdk=|userId=|installerPackageName=|firstInstallTime=|lastUpdateTime=|enabled=|stopped=|suspended=|hidden=" | head -120 || true
'
run start_state adb_shell "$focus_command"

if grep -q 'com.amazon.avod.thirdpartyclient' "$artifact_dir/start_state.txt"; then
  {
    printf 'classification=youtube_watch_refused_prime_foreground\n'
    printf 'reason=Prime Video is foreground; preserving Prime protected-playback evidence takes priority.\n'
    printf 'artifact_dir=%s\n' "$artifact_dir"
  } >"$artifact_dir/summary.txt"
  cat "$artifact_dir/summary.txt"
  exit 20
fi

device_log_time="$(adb_shell 'date "+%m-%d %H:%M:%S.000"' 2>/dev/null | tail -1)"
printf '%s\n' "$device_log_time" >"$artifact_dir/logcat_start_time.txt"

(
  adb -s "$serial" logcat -v threadtime -b main,system,events,kernel -T "$device_log_time"
) >"$artifact_dir/logcat_watch.txt" 2>&1 &
logcat_pid=$!

samples_dir="$artifact_dir/samples"
mkdir -p "$samples_dir"
end_epoch=$(( $(date +%s) + watch_seconds ))
sample_index=0
while [[ "$(date +%s)" -lt "$end_epoch" ]]; do
  sample_index=$((sample_index + 1))
  run "samples/sample_${sample_index}" adb_shell "$sample_command"
  sleep "$sample_interval"
done

if kill -0 "$logcat_pid" 2>/dev/null; then
  kill "$logcat_pid" 2>/dev/null || true
  wait "$logcat_pid" 2>/dev/null || true
fi

run end_state adb_shell "$focus_command"

grep -Ei "youtube|exo|mediacodec|media codec|audioflinger|audiopolicy|audiotrack|audioservice|offload|underrun|xrun|mixer|track|surfaceflinger|windowmanager|activitytaskmanager|thermal|cpufreq|binder|watchdog|error|fatal|anr" \
  "$artifact_dir/logcat_watch.txt" >"$artifact_dir/logcat_focus.txt" 2>/dev/null || true

youtube_focus_samples="$(grep -R -Eic 'com.google.android.youtube|youtube' "$artifact_dir"/samples 2>/dev/null | awk -F: '{s += $2} END {print s + 0}')"
fatal_count="$(grep -Eic 'FATAL EXCEPTION|AndroidRuntime|ANR in com.google.android.youtube|Force finishing .*com.google.android.youtube|Process .*com.google.android.youtube.*has died' "$artifact_dir/logcat_watch.txt" 2>/dev/null || true)"
audio_stall_marker_count="$(grep -Eic 'underrun|xrun|AudioTrack.*stop|AudioTrack.*pause|AudioFlinger.*standby|offload.*drain|track.*disabled|no more buffers|timestamp.*discontinuity|ERROR_CODE_AUDIO' "$artifact_dir/logcat_focus.txt" 2>/dev/null || true)"
thermal_marker_count="$(grep -Eic 'thermal|throttl|overheat|skin' "$artifact_dir/logcat_focus.txt" 2>/dev/null || true)"
end_youtube_focus_count="$(grep -Eic 'mCurrentFocus=.*com.google.android.youtube|topResumedActivity=.*com.google.android.youtube|ResumedActivity=.*com.google.android.youtube' "$artifact_dir/end_state.txt" 2>/dev/null || true)"

classification="youtube_audio_stall_watch_collected"
next_action="inspect logcat_focus.txt and samples if the tester observed an audio stop"
if [[ "$fatal_count" = "0" && "$audio_stall_marker_count" = "0" && "$end_youtube_focus_count" != "0" ]]; then
  classification="youtube_audio_stall_watch_no_stall_markers"
  next_action="if the tester heard an audio stop, mark as human-observed without framework markers and collect a longer focused watch"
elif [[ "$audio_stall_marker_count" != "0" ]]; then
  classification="youtube_audio_stall_markers_seen"
  next_action="inspect audio policy/flinger and logcat markers to split underrun/offload/focus/thermal causes"
fi

{
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'serial=%s\n' "$serial"
  printf 'watch_seconds=%s\n' "$watch_seconds"
  printf 'sample_interval=%s\n' "$sample_interval"
  printf 'youtube_focus_samples=%s\n' "$youtube_focus_samples"
  printf 'end_youtube_focus_count=%s\n' "$end_youtube_focus_count"
  printf 'fatal_count=%s\n' "$fatal_count"
  printf 'audio_stall_marker_count=%s\n' "$audio_stall_marker_count"
  printf 'thermal_marker_count=%s\n' "$thermal_marker_count"
  printf 'classification=%s\n' "$classification"
  printf 'next_action=%s\n' "$next_action"
  printf '\n## end focus excerpt\n'
  grep -Ei "mCurrentFocus|mFocusedApp|topResumedActivity|ResumedActivity|com.google.android.youtube|youtube" "$artifact_dir/end_state.txt" | tail -80 || true
  printf '\n## logcat focus tail\n'
  tail -n 160 "$artifact_dir/logcat_focus.txt" 2>/dev/null || true
} >"$artifact_dir/summary.txt"

cat "$artifact_dir/summary.txt"
