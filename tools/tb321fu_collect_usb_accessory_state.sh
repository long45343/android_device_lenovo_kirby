#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage:
  tb321fu_collect_usb_accessory_state.sh [--serial SERIAL] [--kind KIND] [--out DIR] [--watch-seconds N]

Read-only TB321FU USB accessory evidence collector for physical validation.

Kinds are labels only and do not change device behavior:
  audio | mouse | storage | hub | generic

Defaults:
  --serial 192.168.200.205:5555
  --kind generic
  --out /mnt/ssd2/tb321fu_image_backups/m8389_usb_accessory_<kind>_<timestamp>
  --watch-seconds 10
USAGE
}

serial="192.168.200.205:5555"
kind="generic"
out=""
watch_seconds=10

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="$2"
      shift 2
      ;;
    --kind)
      kind="$2"
      shift 2
      ;;
    --out)
      out="$2"
      shift 2
      ;;
    --watch-seconds)
      watch_seconds="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage
      exit 2
      ;;
  esac
done

safe_kind="$(printf '%s' "$kind" | tr -c 'A-Za-z0-9_.-' '_')"
if [[ -z "$out" ]]; then
  out="/mnt/ssd2/tb321fu_image_backups/m8389_usb_accessory_${safe_kind}_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$out"

run_adb() {
  timeout 15 adb -s "$serial" "$@"
}

adb_connect_if_needed() {
  if [[ "$serial" == *:* ]]; then
    timeout 10 adb connect "$serial" >"$out/adb_connect.txt" 2>&1 || true
  fi
}

collect_snapshot() {
  local tag="$1"

  run_adb shell '
echo "=== props ==="
date
uptime
getprop sys.boot_completed
getprop ro.boot.verifiedbootstate
getprop ro.boot.slot_suffix
getprop sys.usb.config
getprop sys.usb.state
getprop sys.usb.controller
getprop vendor.usb.controller

echo "=== usb_role ==="
for f in /sys/class/usb_role/*/role; do
  [ -e "$f" ] || continue
  echo "---$f---"
  cat "$f" 2>/dev/null
done

echo "=== typec ==="
for p in /sys/class/typec/port0 /sys/class/typec/port1; do
  [ -e "$p" ] || continue
  echo "---$p---"
  for f in data_role power_role mode port_type online; do
    [ -e "$p/$f" ] && printf "%s=" "$f" && cat "$p/$f"
  done
  for pr in "$p"-partner "$p"/partner; do
    [ -e "$pr" ] || continue
    echo "---$pr---"
    find "$pr" -maxdepth 2 -type f -print -exec sh -c '"'"'printf "%s=" "$1"; cat "$1"'"'"' sh {} \; 2>/dev/null
  done
done

echo "=== dwc3 ==="
for f in /sys/bus/platform/devices/a600000.ssusb/otg_enable /sys/bus/platform/devices/a600000.ssusb/mode; do
  [ -e "$f" ] && echo "---$f---" && cat "$f"
done

echo "=== power_supply ==="
for p in /sys/class/power_supply/ucsi-source-* /sys/class/power_supply/usb /sys/class/power_supply/battery; do
  [ -e "$p" ] || continue
  echo "---$p---"
  for f in type online present status current_now voltage_now input_current_limit usb_type scope; do
    [ -e "$p/$f" ] && printf "%s=" "$f" && cat "$p/$f"
  done
done

echo "=== usb_devices_tree ==="
find /sys/bus/usb/devices -maxdepth 4 -print 2>/dev/null | sort

echo "=== usb_devices_attrs ==="
for d in /sys/bus/usb/devices/*; do
  [ -e "$d" ] || continue
  echo "---$d---"
  for f in busnum devnum devpath speed version product manufacturer serial idVendor idProduct bDeviceClass bDeviceSubClass bDeviceProtocol bMaxPower authorized configuration bNumConfigurations bNumInterfaces; do
    [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f"
  done
done

echo "=== input_devices ==="
cat /proc/bus/input/devices 2>/dev/null
for d in /sys/class/input/event*; do
  [ -e "$d" ] || continue
  echo "---$d---"
  for f in device/name device/phys device/uniq device/id/vendor device/id/product device/id/bustype; do
    [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f"
  done
done

echo "=== storage ==="
cat /proc/partitions 2>/dev/null
ls -l /dev/block/vold 2>/dev/null
sm list-disks 2>/dev/null
sm list-volumes all 2>/dev/null
dumpsys mount 2>/dev/null | head -240

echo "=== asound ==="
cat /proc/asound/cards 2>/dev/null
cat /proc/asound/devices 2>/dev/null

echo "=== audio_policy_usb ==="
dumpsys media.audio_policy 2>/dev/null | grep -Ei "USB|AUDIO_DEVICE_OUT_USB|AUDIO_DEVICE_IN_USB|USB-Audio|USB Headset" | head -120

echo "=== dumpsys_input_usb_hid ==="
dumpsys input 2>/dev/null | grep -Ei "USB|mouse|keyboard|touchpad|hid|vendor|product|device" | head -240
' >"$out/${tag}_state.txt" 2>&1 || true

  run_adb shell '
dmesg | grep -Ei "LENOVO_UCSI|ucsi|typec|usb_role|role|dwc3|a600000|xhci|gadget|UDC|B_SESS|DRD_STATE|start_host|start_peripheral|snd|audio|hid|input|mouse|keyboard|storage|uas|scsi|sd[a-z]|vold|blk|reset|connect|disconnect|enumerat|over-current|overcurrent|source|sink|vbus" | tail -1200
' >"$out/${tag}_dmesg_usb_accessory_focus.txt" 2>&1 || true
}

classify() {
  local final_state="$out/final_state.txt"
  local final_dmesg="$out/final_dmesg_usb_accessory_focus.txt"
  local role="unknown"
  local usb_child="no"
  local usb_audio="no"
  local usb_hid="no"
  local usb_storage="no"
  local disks="none"
  local volumes="none"

  role="$(awk '/^---\/sys\/class\/usb_role\/.*\/role---$/ { getline; print; exit }' "$final_state" 2>/dev/null || true)"
  [[ -n "$role" ]] || role="unknown"

  if grep -qE -- '^---/sys/bus/usb/devices/[0-9]+-[0-9]+---$' "$final_state" 2>/dev/null; then
    usb_child="yes"
  fi
  if grep -qE '^[[:space:]]+[1-9][0-9]*[[:space:]]+\[[^]]+\]: USB-Audio|product=USB-C Audio|snd-usb-audio' "$final_state" "$final_dmesg" 2>/dev/null; then
    usb_audio="yes"
  fi
  if grep -qEi 'I: Bus=0003|hid-generic|usb.*hid|input: .* as /devices/.*/usb' "$final_state" "$final_dmesg" 2>/dev/null; then
    usb_hid="maybe"
  fi
  if grep -qEi 'usb-storage|uas|Direct-Access|SCSI removable|Attached SCSI removable disk|sd[a-z]: sd[a-z][0-9]|/dev/block/vold/[0-9]+:[0-9]+|^disk:[0-9]+,' "$final_state" "$final_dmesg" 2>/dev/null; then
    usb_storage="maybe"
  fi

  disks="$(awk '/^=== storage ===$/ { in_storage=1; next } /^=== / { in_storage=0 } in_storage && /^disk:/ { print }' "$final_state" 2>/dev/null | tr '\n' ';' || true)"
  [[ -n "$disks" ]] || disks="none"
  volumes="$(awk '/^=== storage ===$/ { in_storage=1; next } /^=== / { in_storage=0 } in_storage && /^public:/ { print }' "$final_state" 2>/dev/null | tr '\n' ';' || true)"
  [[ -n "$volumes" ]] || volumes="none"

  {
    echo "artifact=$out"
    echo "serial=$serial"
    echo "kind=$kind"
    echo "watch_seconds=$watch_seconds"
    echo "usb_role=$role"
    echo "usb_child_device=$usb_child"
    echo "usb_audio=$usb_audio"
    echo "usb_hid=$usb_hid"
    echo "usb_storage=$usb_storage"
    echo "sm_disks=$disks"
    echo "sm_public_volumes=$volumes"
    if [[ "$role" == "host" && "$usb_child" == "yes" ]]; then
      echo "classification=host_child_enumerated"
    elif [[ "$role" == "host" ]]; then
      echo "classification=host_no_child"
    else
      echo "classification=no_host_role"
    fi
  } | tee "$out/summary.txt"
}

adb_connect_if_needed
run_adb get-state >"$out/adb_state.txt" 2>&1 || true
run_adb root >"$out/adb_root.txt" 2>&1 || true
sleep 2
adb_connect_if_needed

collect_snapshot before

if [[ "$watch_seconds" =~ ^[0-9]+$ ]] && (( watch_seconds > 0 )); then
  run_adb shell 'dmesg -c >/dev/null 2>&1 || true' >"$out/dmesg_clear.txt" 2>&1 || true
  sleep "$watch_seconds"
fi

collect_snapshot final
classify
