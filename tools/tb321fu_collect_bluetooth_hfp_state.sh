#!/bin/bash
set -euo pipefail

SERIAL="${1:-192.168.200.205:5555}"
OUT_DIR="${2:-}"

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="/tmp/tb321fu_bluetooth_hfp_state_$(date +%Y%m%d_%H%M%S)"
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

run adb_state adb -s "$SERIAL" get-state

run android_state adb_shell '
printf "serial=%s\n" "$(getprop ro.serialno)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "uptime=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
id
getenforce
'

run bluetooth_props adb_shell '
getprop | grep -Ei "bluetooth|bt\\.|vendor\\.bt|persist\\.bluetooth|persist\\.vendor\\.bt" | sort
'

run bluetooth_services adb_shell '
service list | grep -Ei "bluetooth|audio|telecom|media_session|phone" || true
cmd package resolve-activity android.bluetooth.adapter.action.REQUEST_ENABLE 2>/dev/null || true
'

run bluetooth_package adb_shell '
for p in com.android.bluetooth com.google.android.gms com.android.settings; do
  echo "== $p =="
  pm path "$p" 2>/dev/null || true
  dumpsys package "$p" 2>/dev/null | grep -E "versionName=|versionCode=|targetSdk=|pkgFlags=|privateFlags=|installerPackageName=|firstInstallTime=|lastUpdateTime=" | head -80 || true
done
'

run dumpsys_bluetooth_manager adb_shell 'dumpsys bluetooth_manager'
run dumpsys_bluetooth adb_shell 'dumpsys bluetooth'

run dumpsys_audio adb_shell 'dumpsys audio'
run dumpsys_audio_policy adb_shell 'dumpsys media.audio_policy'
run dumpsys_audio_flinger adb_shell 'dumpsys media.audio_flinger'
run dumpsys_media_session adb_shell 'dumpsys media_session'
run dumpsys_telecom adb_shell 'dumpsys telecom'

run audio_kernel adb_shell '
cat /proc/asound/cards 2>/dev/null
cat /proc/asound/devices 2>/dev/null
cat /proc/asound/pcm 2>/dev/null
'

run input_devices adb_shell 'cat /proc/bus/input/devices 2>/dev/null'

run focused_dmesg adb_shell '
dmesg | grep -Ei "bluetooth|bt_|btif|hci|sco|hfp|audio|snd|wcn|wlan" | tail -300
'

run focused_logcat adb -s "$SERIAL" logcat -d -v threadtime -b main,system,kernel,crash
grep -Ei 'Bluetooth|btif|bt_|HFP|Headset|HeadsetStateMachine|Handsfree|SCO|Sco|A2dp|Avrcp|Hearing|AudioPolicy|AudioFlinger|AudioTrack|AudioRecord|AudioManager|telecom|Telecom|Microphone|mic' \
  "$OUT_DIR/focused_logcat.txt" >"$OUT_DIR/focused_logcat_bt_audio.txt" || true

echo "$OUT_DIR"
