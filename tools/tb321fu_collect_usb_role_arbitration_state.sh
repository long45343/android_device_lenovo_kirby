#!/bin/bash
set -euo pipefail

SERIAL="${1:-192.168.200.205:5555}"
OUT_DIR="${2:-}"
WATCH_SECONDS="${3:-0}"

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="/tmp/tb321fu_usb_role_arbitration_state_$(date +%Y%m%d_%H%M%S)"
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
printf "id=%s\n" "$(id 2>/dev/null)"
printf "serial=%s\n" "$(getprop ro.serialno)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "uptime=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
printf "wlan0_ipv4=%s\n" "$(ip -4 addr show wlan0 2>/dev/null | sed -n "s/.*inet \([0-9.]*\).*/\1/p")"
'

  run "${prefix}_usb_props_services" adb_shell '
getprop | grep -E "sys.usb|vendor.usb|persist.vendor.usb|persist.sys.usb|init.svc.vendor.usb|init.svc.adbd" | sort
printf "\n== services ==\n"
for s in adbd vendor.usb-hal vendor.usbgadget-hal; do
  printf "%s=%s\n" "$s" "$(getprop init.svc.$s)"
done
'

  run "${prefix}_typec" adb_shell '
for d in /sys/class/typec/*; do
  [ -e "$d" ] || continue
  echo "== $d =="
  for f in data_role power_role port_type mode supported_modes preferred_role current_data_role current_power_role current_mode accessory_mode identity; do
    [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f"
  done
done
'

  run "${prefix}_usb_role_udc_dwc3" adb_shell '
echo "== usb_role =="
for d in /sys/class/usb_role/*; do
  [ -e "$d" ] || continue
  echo "-- $d --"
  for f in role; do
    [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f"
  done
done

echo "== dwc3/msm mode =="
for f in /sys/bus/platform/devices/a600000.ssusb/mode /sys/bus/platform/devices/a600000.ssusb/usb_data_enabled /sys/bus/platform/devices/a600000.ssusb/dynamic_disable; do
  [ -e "$f" ] && printf "%s=" "$f" && cat "$f"
done

echo "== gadget =="
for f in /config/usb_gadget/g1/UDC /config/usb_gadget/g1/idVendor /config/usb_gadget/g1/idProduct /config/usb_gadget/g1/configs/b.1/strings/0x409/configuration; do
  [ -e "$f" ] && printf "%s=" "$f" && cat "$f"
done

echo "== udc =="
for d in /sys/class/udc/*; do
  [ -e "$d" ] || continue
  echo "-- $d --"
  for f in state current_speed maximum_speed function is_otg soft_connect; do
    [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f"
  done
done
'

  run "${prefix}_ucsi_modules_params" adb_shell '
printf "== modules ==\n"
cat /proc/modules 2>/dev/null | grep -E "ucsi|dwc3|phy_msm|repeater|redriver|ps5169|pmic_glink" || true
printf "\n== ucsi module parameters ==\n"
for d in /sys/module/ucsi_glink /sys/module/ucsi_core /sys/module/dwc3_msm; do
  [ -d "$d" ] || continue
  echo "-- $d --"
  find "$d/parameters" -maxdepth 1 -type f 2>/dev/null | sort | while read p; do
    printf "%s=" "$p"
    cat "$p" 2>/dev/null || true
  done
done
'

  run "${prefix}_power_supply_usb_ucsi" adb_shell '
for d in /sys/class/power_supply/*; do
  [ -e "$d" ] || continue
  name="$(basename "$d")"
  case "$name" in
    *usb*|*USB*|*ucsi*|*typec*|battery|wireless)
      echo "== $d =="
      for f in type online present status health current_max current_now voltage_now usb_type input_current_limit real_type charge_type; do
        [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f"
      done
      ;;
  esac
done
'

  run "${prefix}_usb_bus_audio_input_block" adb_shell '
printf "== usb bus ==\n"
ls -l /sys/bus/usb/devices 2>/dev/null
for d in /sys/bus/usb/devices/*; do
  [ -d "$d" ] || continue
  echo "-- $d --"
  for f in idVendor idProduct product manufacturer serial bDeviceClass bDeviceSubClass bDeviceProtocol speed authorized busnum devnum; do
    [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f"
  done
done
printf "\n== asound ==\n"
cat /proc/asound/cards 2>/dev/null
cat /proc/asound/devices 2>/dev/null
printf "\n== input ==\n"
cat /proc/bus/input/devices 2>/dev/null
printf "\n== block removable-ish ==\n"
for d in /sys/block/*; do
  [ -e "$d/removable" ] || continue
  printf "%s removable=" "$d"
  cat "$d/removable"
done
'

  run "${prefix}_dumpsys_usb" adb_shell 'dumpsys usb'

  run "${prefix}_dmesg_usb_role" adb_shell '
dmesg | grep -Ei "LENOVO_UCSI|ucsi|typec|usb_role|role|dwc3|a600000|xhci|gadget|UDC|B_SESS|DRD_STATE|start_host|start_peripheral|snd|audio|hid|storage|uas|scsi|ps5169|redriver|repeater|pmic_glink" | tail -500
'

  run "${prefix}_logcat_usb_role" adb -s "$SERIAL" logcat -d -v threadtime -b main,system,kernel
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
