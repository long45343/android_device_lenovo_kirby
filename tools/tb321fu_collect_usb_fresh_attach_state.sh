#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage:
  tb321fu_collect_usb_fresh_attach_state.sh [--serial SERIAL] [--out DIR] [--watch-seconds N]

Collects TB321FU USB-C fresh-attach evidence without changing partitions,
images, userdata, metadata, or slot state. The default serial is the Wi-Fi ADB
endpoint used during USB accessory work.

Default:
  --serial 192.168.200.205:5555
  --out /mnt/ssd2/tb321fu_image_backups/m8387_usb_fresh_attach_<timestamp>
  --watch-seconds 20
USAGE
}

serial="192.168.200.205:5555"
out=""
watch_seconds=20

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="$2"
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

if [[ -z "$out" ]]; then
  out="/mnt/ssd2/tb321fu_image_backups/m8387_usb_fresh_attach_$(date +%Y%m%d_%H%M%S)"
fi

mkdir -p "$out"

run_adb() {
  timeout 10 adb -s "$serial" "$@"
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
echo "=== asound ==="
cat /proc/asound/cards 2>/dev/null
cat /proc/asound/devices 2>/dev/null
' >"$out/${tag}_state.txt" 2>&1 || true

  run_adb shell '
dmesg | grep -Ei "LENOVO_UCSI|TB321FU_BOOTMARK|ucsi|typec|usb_role|role|dwc3|a600000|xhci|gadget|UDC|B_SESS|DRD_STATE|start_host|start_peripheral|snd|audio|hid|storage|uas|scsi|ps5169|redriver|repeater|pmic_glink|vbus|over-current|overcurrent|enumerat|reset|connect|disconnect|source|sink" | tail -900
' >"$out/${tag}_dmesg_usb_focus.txt" 2>&1 || true
}

classify() {
  local final_state="$out/final_state.txt"
  local final_dmesg="$out/final_dmesg_usb_focus.txt"
  local role="unknown"
  local usb_child="no"
  local usb_audio="no"
  local ucsi_line="none"
  local typec_summary="unknown"

  role="$(awk '/^---\/sys\/class\/usb_role\/.*\/role---$/ { getline; print; exit }' "$final_state" 2>/dev/null || true)"
  [[ -n "$role" ]] || role="unknown"

  if grep -qE -- '---/sys/bus/usb/devices/[0-9]+-[0-9]+' "$final_state" 2>/dev/null; then
    usb_child="yes"
  fi
  if grep -qE 'USB|UAC|audio|Device' "$final_state" 2>/dev/null &&
     grep -qE '^[[:space:]]*[1-9][0-9]*[[:space:]]+\[' "$final_state" 2>/dev/null; then
    usb_audio="maybe"
  fi
  if grep -qE 'USB-Audio|snd-usb|UAC|usbcore: registered new interface driver snd-usb-audio' "$final_dmesg" 2>/dev/null; then
    usb_audio="yes"
  fi
  ucsi_line="$(grep -E '\\[LENOVO_UCSI\\].*partner_type|\\[LENOVO_UCSI\\] cur_role' "$final_dmesg" 2>/dev/null | tail -1 || true)"
  [[ -n "$ucsi_line" ]] || ucsi_line="none"
  typec_summary="$(awk '
    /^---\/sys\/class\/typec\/port[0-9]---$/ { port=$0 }
    /^data_role=/ { data=$0 }
    /^power_role=/ { print port " " data " " $0 }
  ' "$final_state" 2>/dev/null | tr '\n' ';' || true)"
  [[ -n "$typec_summary" ]] || typec_summary="unknown"

  {
    echo "artifact=$out"
    echo "serial=$serial"
    echo "watch_seconds=$watch_seconds"
    echo "usb_role=$role"
    echo "usb_child_device=$usb_child"
    echo "usb_audio=$usb_audio"
    echo "typec_summary=$typec_summary"
    echo "last_ucsi=$ucsi_line"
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
