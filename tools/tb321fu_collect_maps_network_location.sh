#!/bin/bash
set -euo pipefail

WATCH_SECONDS=0
if [ "${1:-}" = "--watch" ]; then
  WATCH_SECONDS="${2:-60}"
  shift 2
fi

SERIAL="${1:-HA2C5K1V}"
OUT_DIR="${2:-}"

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="/tmp/tb321fu_maps_network_location_$(date +%Y%m%d_%H%M%S)"
fi

mkdir -p "$OUT_DIR"
LOGCAT_PID=""
WATCH_ACTUAL_SECONDS=0
WATCH_TICK_COUNT=0

cleanup() {
  if [[ -n "$LOGCAT_PID" ]]; then
    kill "$LOGCAT_PID" >/dev/null 2>&1 || true
    wait "$LOGCAT_PID" >/dev/null 2>&1 || true
    LOGCAT_PID=""
  fi
}
trap cleanup EXIT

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

snapshot() {
  local prefix="$1"
  run "${prefix}_android_state" adb_shell '
printf "serial=%s\n" "$(getprop ro.serialno)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "kernel_release=%s\n" "$(uname -r)"
printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
printf "shell_uid=%s\n" "$(id -u)"
printf "uptime=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
printf "wlan0_ipv4=%s\n" "$(ip -4 addr show wlan0 2>/dev/null | sed -n "s/.*inet \([0-9.]*\).*/\1/p")"
id
getenforce
'

  run "${prefix}_packages" adb_shell '
for p in com.google.android.apps.maps com.google.android.gms com.android.location.fused; do
  echo "== $p =="
  pm path "$p" 2>/dev/null || true
  dumpsys package "$p" 2>/dev/null | grep -E "versionName=|versionCode=|targetSdk=|pkgFlags=|privateFlags=|installerPackageName=|firstInstallTime=|lastUpdateTime=|android.permission.ACCESS_|android.permission.QUERY_ALL_PACKAGES" | head -180 || true
done
'

  run "${prefix}_features" adb_shell '
pm list features | grep -Ei "location|gps|gnss|wifi|bluetooth" | sort || true
'

  run "${prefix}_appops" adb_shell '
for p in com.google.android.apps.maps com.google.android.gms com.android.location.fused; do
  echo "== $p =="
  cmd appops get "$p" 2>/dev/null | grep -Ei "LOCATION|WIFI|BLUETOOTH|NEARBY|RUN_IN_BACKGROUND|FOREGROUND" || true
done
'

  run "${prefix}_location" adb_shell 'dumpsys location'
  run "${prefix}_wifi" adb_shell 'dumpsys wifi | sed -n "1,220p"'
  run "${prefix}_activity" adb_shell '
dumpsys activity top 2>/dev/null | head -160
dumpsys activity activities 2>/dev/null | grep -Ei "maps|google.android.gms|ResumedActivity|topResumed" | head -120 || true
'
}

run adb_state adb -s "$SERIAL" get-state
snapshot baseline

if [ "$WATCH_SECONDS" -gt 0 ]; then
  watch_start_epoch="$(date +%s)"
  watch_deadline_epoch="$((watch_start_epoch + WATCH_SECONDS))"
  run watch_start adb_shell "date -Is; echo watch_seconds=$WATCH_SECONDS"
  adb -s "$SERIAL" logcat -T 1 -v threadtime -b main,system,crash \
    >"$OUT_DIR/watch_logcat_raw.txt" 2>&1 &
  LOGCAT_PID=$!
  i=0
  while (( $(date +%s) < watch_deadline_epoch )); do
    {
      echo "# tick $i $(date -Is)"
      adb_shell 'printf "top="; dumpsys activity top 2>/dev/null | grep -m1 ACTIVITY || true'
      adb_shell 'dumpsys location 2>/dev/null | grep -Ei "last location|Last location|fused|network|gps|provider|request|com.google.android.apps.maps|com.google.android.gms" | head -220 || true'
    } >"$OUT_DIR/watch_tick_${i}.txt" 2>&1 || true
    i=$((i + 1))
    now_epoch="$(date +%s)"
    if ((now_epoch < watch_deadline_epoch)); then
      sleep 1
    fi
  done
  WATCH_TICK_COUNT="$i"
  WATCH_ACTUAL_SECONDS="$(( $(date +%s) - watch_start_epoch ))"
  cleanup
  grep -Ei 'Maps|google.android.apps.maps|LocationManager|LocationProvider|Fused|fused|network location|nlp|geofence|GmsLocation|Wifi|GNSS|gps|permission|appops' \
    "$OUT_DIR/watch_logcat_raw.txt" >"$OUT_DIR/watch_logcat_location_focus.txt" || true
  snapshot post_watch
fi

{
  printf 'collector=%s\n' "$(basename "$0")"
  printf 'serial=%s\n' "$SERIAL"
  printf 'watch_seconds=%s\n' "$WATCH_SECONDS"
  printf 'watch_actual_seconds=%s\n' "$WATCH_ACTUAL_SECONDS"
  printf 'watch_tick_count=%s\n' "$WATCH_TICK_COUNT"
  printf 'device_operation=read_only_adb\n'
  printf 'maps_ui_operation=none\n'
  printf 'settings_mutation=none\n'
  printf 'logcat_clear=none\n'
  printf 'raw_location_privacy=sensitive_coordinates_may_be_present\n'
} >"$OUT_DIR/collector_summary.env"

(
  cd "$OUT_DIR"
  find . -maxdepth 1 -type f ! -name evidence_sha256.txt -print0 \
    | sort -z \
    | xargs -0 sha256sum
) >"$OUT_DIR/evidence_sha256.txt"

echo "$OUT_DIR"
