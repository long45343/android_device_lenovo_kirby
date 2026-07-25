#!/bin/bash
set -euo pipefail

SERIAL="${1:-192.168.200.205:5555}"
OUT_DIR="${2:-}"
WATCH_SECONDS="${3:-0}"

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="/tmp/tb321fu_media_playback_audio_state_$(date +%Y%m%d_%H%M%S)"
fi

mkdir -p "$OUT_DIR"

run() {
  local name="$1"
  shift
  {
    echo "# $name"
    echo "# $(date -Is)"
    "$@"
  } >"$OUT_DIR/$name.txt" 2>&1 || true
}

adb_shell() {
  adb -s "$SERIAL" shell "$@" | tr -d '\r'
}

collect_once() {
  local prefix="$1"

  run "${prefix}_adb_state" adb -s "$SERIAL" get-state

  run "${prefix}_android_state" adb_shell '
printf "serial=%s\n" "$(getprop ro.serialno)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "uptime=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
printf "wlan0_ipv4=%s\n" "$(ip -4 addr show wlan0 2>/dev/null | sed -n "s/.*inet \([0-9.]*\).*/\1/p")"
printf "screen_state=%s\n" "$(dumpsys power 2>/dev/null | sed -n "s/.*mWakefulness=//p" | head -1)"
'

  run "${prefix}_youtube_package" adb_shell '
cmd package list packages | grep -E "youtube|google.android.apps.youtube|com.google.android.youtube" || true
dumpsys package com.google.android.youtube 2>/dev/null | grep -E "Package \\[|versionName|versionCode|userId=|firstInstallTime|lastUpdateTime|installerPackageName|enabled=|stopped=|suspended=|hidden=|granted=true" || true
'

  run "${prefix}_top_activity_window" adb_shell '
dumpsys activity top 2>/dev/null
printf "\n== resumed/focused/windowing snippets ==\n"
dumpsys activity activities 2>/dev/null | grep -Ei "ResumedActivity|topResumed|mFocusedWindow|mCurrentFocus|windowingMode|com.google.android.youtube|youtube" | tail -120
printf "\n== window focus ==\n"
dumpsys window 2>/dev/null | grep -Ei "mCurrentFocus|mFocusedApp|mInputMethodTarget|Window #|com.google.android.youtube|youtube|WindowingMode|mBounds|displayId" | tail -180
'

  run "${prefix}_media_session" adb_shell 'dumpsys media_session'

  run "${prefix}_audio" adb_shell '
dumpsys audio
printf "\n== audio policy ==\n"
dumpsys media.audio_policy
printf "\n== audio flinger ==\n"
dumpsys media.audio_flinger
'

  run "${prefix}_media_pipeline" adb_shell '
dumpsys media.player 2>/dev/null
printf "\n== media metrics ==\n"
dumpsys media.metrics 2>/dev/null
printf "\n== media codec ==\n"
dumpsys media.codec 2>/dev/null
'

  run "${prefix}_surface_window" adb_shell '
dumpsys SurfaceFlinger --list 2>/dev/null
printf "\n== focused SurfaceFlinger snippets ==\n"
dumpsys SurfaceFlinger 2>/dev/null | grep -Ei "com.google.android.youtube|youtube|refresh|present|layer|frame|drop|jank|latency|audio" | tail -220
'

  run "${prefix}_thermal_cpu" adb_shell '
printf "== top ==\n"
top -b -n 1 -o PID,USER,PR,NI,%CPU,%MEM,TIME+,ARGS -m 30 2>/dev/null
printf "\n== pressure ==\n"
for f in /proc/pressure/cpu /proc/pressure/io /proc/pressure/memory; do [ -e "$f" ] && echo "-- $f --" && cat "$f"; done
printf "\n== thermal zones ==\n"
for d in /sys/class/thermal/thermal_zone*; do
  [ -d "$d" ] || continue
  type="$(cat "$d/type" 2>/dev/null)"
  temp="$(cat "$d/temp" 2>/dev/null)"
  case "$type" in
    *cpu*|*gpu*|*soc*|*skin*|*quiet*|*batt*|*usb*|*front*|*back*|*cam*|*user*)
      printf "%s type=%s temp=%s\n" "$d" "$type" "$temp"
      ;;
  esac
done
'

  run "${prefix}_focused_logcat" adb -s "$SERIAL" logcat -d -v threadtime -b main,system,events,kernel

  run "${prefix}_focused_logcat_filtered" adb_shell '
logcat -d -v threadtime -b main,system,events,kernel 2>/dev/null | grep -Ei "youtube|exo|mediacodec|mediadrm|audioflinger|audiopolicy|audiotrack|audioservice|offload|underrun|xrun|mixer|track|surfaceflinger|windowmanager|activitytaskmanager|thermal|cpufreq|binder|watchdog" | tail -600
'
}

collect_once "snapshot"

if [ "$WATCH_SECONDS" != "0" ]; then
  end=$(( $(date +%s) + WATCH_SECONDS ))
  index=0
  while [ "$(date +%s)" -lt "$end" ]; do
    sleep 5
    index=$((index + 1))
    collect_once "watch_${index}"
  done
fi

echo "$OUT_DIR"
