#!/bin/bash
set -euo pipefail

SERIAL="${1:-192.168.200.205:5555}"
OUT_DIR="${2:-}"
WATCH_SECONDS="${3:-0}"

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="/tmp/tb321fu_thermal_runaway_state_$(date +%Y%m%d_%H%M%S)"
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

  run "${prefix}_process_cpu" adb_shell '
printf "== top cpu ==\n"
top -b -n 1 -o PID,USER,PR,NI,%CPU,%MEM,TIME+,ARGS -m 50 2>/dev/null
printf "\n== ps cpu/mem ==\n"
ps -A -o PID,PPID,USER,PRI,NICE,CPU,PCY,VSZ,RSS,WCHAN:24,NAME,ARGS 2>/dev/null | head -1
ps -A -o PID,PPID,USER,PRI,NICE,CPU,PCY,VSZ,RSS,WCHAN:24,NAME,ARGS 2>/dev/null | sort -k6,6nr | head -80
'

  run "${prefix}_thermal" adb_shell '
printf "== thermal service ==\n"
dumpsys thermalservice 2>/dev/null
printf "\n== thermal zones ==\n"
for d in /sys/class/thermal/thermal_zone*; do
  [ -d "$d" ] || continue
  type="$(cat "$d/type" 2>/dev/null)"
  temp="$(cat "$d/temp" 2>/dev/null)"
  policy="$(cat "$d/policy" 2>/dev/null)"
  printf "%s type=%s temp=%s policy=%s\n" "$d" "$type" "$temp" "$policy"
done
printf "\n== cooling devices ==\n"
for d in /sys/class/thermal/cooling_device*; do
  [ -d "$d" ] || continue
  type="$(cat "$d/type" 2>/dev/null)"
  cur="$(cat "$d/cur_state" 2>/dev/null)"
  max="$(cat "$d/max_state" 2>/dev/null)"
  printf "%s type=%s cur=%s max=%s\n" "$d" "$type" "$cur" "$max"
done
'

  run "${prefix}_freq_pressure" adb_shell '
printf "== cpu freq ==\n"
for d in /sys/devices/system/cpu/cpu[0-9]*; do
  [ -d "$d/cpufreq" ] || continue
  cpu="$(basename "$d")"
  printf "%s online=%s cur=%s min=%s max=%s governor=%s\n" \
    "$cpu" \
    "$(cat "$d/online" 2>/dev/null || printf 1)" \
    "$(cat "$d/cpufreq/scaling_cur_freq" 2>/dev/null)" \
    "$(cat "$d/cpufreq/scaling_min_freq" 2>/dev/null)" \
    "$(cat "$d/cpufreq/scaling_max_freq" 2>/dev/null)" \
    "$(cat "$d/cpufreq/scaling_governor" 2>/dev/null)"
done
printf "\n== devfreq ==\n"
for d in /sys/class/devfreq/*; do
  [ -d "$d" ] || continue
  printf "%s cur=%s min=%s max=%s governor=%s\n" \
    "$d" \
    "$(cat "$d/cur_freq" 2>/dev/null)" \
    "$(cat "$d/min_freq" 2>/dev/null)" \
    "$(cat "$d/max_freq" 2>/dev/null)" \
    "$(cat "$d/governor" 2>/dev/null)"
done
printf "\n== pressure ==\n"
for f in /proc/pressure/cpu /proc/pressure/io /proc/pressure/memory; do
  [ -e "$f" ] && echo "-- $f --" && cat "$f"
done
'

  run "${prefix}_power_battery" adb_shell '
printf "== dumpsys battery ==\n"
dumpsys battery 2>/dev/null
printf "\n== dumpsys power ==\n"
dumpsys power 2>/dev/null
printf "\n== power supplies ==\n"
for d in /sys/class/power_supply/*; do
  [ -d "$d" ] || continue
  echo "== $d =="
  for f in type online present status health capacity temp voltage_now current_now current_max input_current_limit usb_type charge_type; do
    [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f"
  done
done
'

  run "${prefix}_wakelocks_binder" adb_shell '
printf "== wakeup sources ==\n"
cat /d/wakeup_sources 2>/dev/null || cat /sys/kernel/debug/wakeup_sources 2>/dev/null || true
printf "\n== binder state snippets ==\n"
cat /d/binder/state 2>/dev/null | grep -Ei "proc |thread |transaction|pending|async" | head -300 || true
'

  run "${prefix}_audio_media" adb_shell '
printf "== audio ==\n"
dumpsys audio 2>/dev/null
printf "\n== audio policy ==\n"
dumpsys media.audio_policy 2>/dev/null
printf "\n== media session ==\n"
dumpsys media_session 2>/dev/null
printf "\n== media codec ==\n"
dumpsys media.codec 2>/dev/null
'

  run "${prefix}_activity_window" adb_shell '
printf "== top activity ==\n"
dumpsys activity top 2>/dev/null
printf "\n== focused windows ==\n"
dumpsys window 2>/dev/null | grep -Ei "mCurrentFocus|mFocusedApp|Window #|WindowingMode|mBounds|displayId" | tail -200
'

  run "${prefix}_dmesg_thermal_focus" adb_shell '
dmesg | grep -Ei "thermal|temp|throttle|cooling|cpu|gpu|cpufreq|devfreq|kgsl|adreno|sched|watchdog|binder|audio|adsp|cdsp|camera|cam|media|surfaceflinger|lowmemory|lmk|oom" | tail -700
'

  run "${prefix}_logcat_focus" adb -s "$SERIAL" logcat -d -v threadtime -b main,system,events,kernel

  run "${prefix}_logcat_filtered" adb_shell '
logcat -d -v threadtime -b main,system,events,kernel 2>/dev/null | grep -Ei "thermal|overheat|throttle|cpu|gpu|kgsl|adreno|watchdog|binder|ANR|am_anr|lowmemory|lmk|oom|audio|audioserver|media|mediacodec|camera|surfaceflinger|hwcomposer|power|battery|wakelock" | tail -900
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
