#!/usr/bin/env bash
set -euo pipefail

default_serial="192.168.200.205:5555"
default_artifact_dir="/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m8446_usb_host_post_m8443_$(date +%Y%m%d_%H%M%S)"

if [ "${1:-}" = "--prepare" ] || [ "${1:-}" = "prepare" ]; then
  mode="prepare"
  serial="${2:-${default_serial}}"
  artifact_dir="${3:-${default_artifact_dir}}"
else
  mode="${3:-collect}"
  serial="${1:-${default_serial}}"
  artifact_dir="${2:-${default_artifact_dir}}"
fi

mkdir -p "${artifact_dir}"

adb_cmd() {
  adb -s "${serial}" "$@"
}

shell_cmd() {
  adb_cmd shell "$@"
}

if [ "${mode}" = "--prepare" ] || [ "${mode}" = "prepare" ]; then
  {
    printf 'serial=%s\n' "${serial}"
    printf 'artifact_dir=%s\n' "${artifact_dir}"
    printf 'date=%s\n' "$(date --iso-8601=seconds)"
    printf 'mode=prepare\n'
    printf '\n# adb state\n'
    adb_cmd get-state 2>&1 || true
    printf '\n# Android state\n'
    shell_cmd 'printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"; printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"; printf "adb_root=%s\n" "$(getprop service.adb.root)"; id' 2>&1 || true
    printf '\n# clear logcat\n'
    adb_cmd logcat -c 2>&1 || true
    printf '\n# clear dmesg best effort\n'
    shell_cmd 'dmesg -C 2>&1 || true' 2>&1 || true
    printf '\n# marker\n'
    shell_cmd 'log -t TB321FU_M8443_USB_PREPARE "ready for post-M8.443 host accessory reconnect" 2>/dev/null || true' 2>&1 || true
  } > "${artifact_dir}/prepare.txt"
  cat "${artifact_dir}/prepare.txt"
  exit 0
fi

capture_shell() {
  local name="$1"
  shift
  local argv=("$@")
  {
    printf '$ adb -s %s shell' "${serial}"
    for arg in "${argv[@]}"; do
      printf ' %q' "${arg}"
    done
    printf '\n\n'
    shell_cmd "${argv[@]}" 2>&1 || true
  } > "${artifact_dir}/${name}"
}

{
  printf 'serial=%s\n' "${serial}"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'date=%s\n' "$(date --iso-8601=seconds)"
  printf 'adb_state='
  adb_cmd get-state 2>&1 || true
} > "${artifact_dir}/host_summary.txt"

capture_shell props.txt '
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "adb_root=%s\n" "$(getprop service.adb.root)"
printf "adb_tcp_port=%s\n" "$(getprop service.adb.tcp.port)"
printf "sys_usb_config=%s\n" "$(getprop sys.usb.config)"
printf "sys_usb_state=%s\n" "$(getprop sys.usb.state)"
'

capture_shell typec_roles.txt '
for f in \
  /sys/class/typec/port0/current_data_role \
  /sys/class/typec/port0/current_power_role \
  /sys/class/typec/port0/data_role \
  /sys/class/typec/port0/power_role \
  /sys/class/typec/port0/port_type \
  /sys/class/typec/port0/partner/type \
  /sys/class/typec/port1/current_data_role \
  /sys/class/typec/port1/current_power_role \
  /sys/class/typec/port1/data_role \
  /sys/class/typec/port1/power_role \
  /sys/class/typec/port1/port_type \
  /sys/class/typec/port1/partner/type \
  /sys/kernel/debug/usb/a600000.dwc3/mode \
  /config/usb_gadget/g1/UDC
do
  printf "%s=" "$f"
  cat "$f" 2>/dev/null || printf "<missing>"
  printf "\n"
done
'

capture_shell usb_sysfs.txt '
printf "usb_devices:\n"
find /sys/bus/usb/devices -maxdepth 1 -mindepth 1 -printf "%f\n" 2>/dev/null | sort || true
printf "\nusb_device_details:\n"
for d in /sys/bus/usb/devices/*; do
  [ -e "$d" ] || continue
  printf "\n[%s]\n" "$d"
  for f in idVendor idProduct manufacturer product serial speed busnum devnum bDeviceClass bDeviceSubClass bDeviceProtocol; do
    printf "%s=" "$f"
    cat "$d/$f" 2>/dev/null || printf "<missing>"
    printf "\n"
  done
done
'

capture_shell dumpsys_usb.txt 'dumpsys usb'
capture_shell audio_state.txt 'dumpsys audio; printf "\n/proc/asound/cards\n"; cat /proc/asound/cards 2>/dev/null; printf "\n/proc/asound/pcm\n"; cat /proc/asound/pcm 2>/dev/null'
capture_shell input_state.txt 'dumpsys input; printf "\n/proc/bus/input/devices\n"; cat /proc/bus/input/devices 2>/dev/null'
capture_shell storage_state.txt 'sm list-disks 2>/dev/null; sm list-volumes all 2>/dev/null; printf "\nmount\n"; mount'
capture_shell process_health.txt 'pidof vendor.qti.hardware.usb-service vendor.qti.hardware.usb@1.3-service 2>/dev/null || true; dumpsys activity processes | grep -Ei "crash|anr|vendor.qti.hardware.usb|Usb" || true'

adb_cmd logcat -d -v threadtime > "${artifact_dir}/logcat.txt" 2>&1 || true
adb_cmd shell dmesg > "${artifact_dir}/dmesg.txt" 2>&1 || true

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf '\nType-C active-role evidence:\n'
  grep -E 'current_data_role|current_power_role|data_role=|power_role=|mode=|UDC=' "${artifact_dir}/typec_roles.txt" || true
  printf '\nUSB bus evidence:\n'
  grep -E 'idVendor=|idProduct=|manufacturer=|product=|speed=' "${artifact_dir}/usb_sysfs.txt" || true
  printf '\nAudio USB evidence:\n'
  grep -Ei 'USB|usb|card|pcm' "${artifact_dir}/audio_state.txt" | head -n 80 || true
  printf '\nInput USB evidence:\n'
  grep -Ei 'USB|usb|keyboard|mouse|event' "${artifact_dir}/input_state.txt" | head -n 120 || true
  printf '\nStorage USB evidence:\n'
  grep -Ei 'disk|public|mounted|media_rw|usb|sd[a-z]' "${artifact_dir}/storage_state.txt" | head -n 120 || true
  printf '\nSELinux denial counts:\n'
  printf 'vendor_hal_usb_qti_sysfs_udc_logcat='
  (rg -i 'avc:.*vendor_hal_usb_qti.*sysfs_udc|avc:.*sysfs_udc.*vendor_hal_usb_qti|vendor_hal_usb_qti.*sysfs_udc|sysfs_udc.*vendor_hal_usb_qti' "${artifact_dir}/logcat.txt" 2>/dev/null || true) | wc -l
  printf 'vendor_hal_usb_qti_sysfs_udc_dmesg='
  (rg -i 'avc:.*vendor_hal_usb_qti.*sysfs_udc|avc:.*sysfs_udc.*vendor_hal_usb_qti|vendor_hal_usb_qti.*sysfs_udc|sysfs_udc.*vendor_hal_usb_qti' "${artifact_dir}/dmesg.txt" 2>/dev/null || true) | wc -l
  printf 'all_vendor_hal_usb_qti_avc_logcat='
  (rg -i 'avc:.*vendor_hal_usb_qti|vendor_hal_usb_qti.*avc:' "${artifact_dir}/logcat.txt" 2>/dev/null || true) | wc -l
  printf 'all_vendor_hal_usb_qti_avc_dmesg='
  (rg -i 'avc:.*vendor_hal_usb_qti|vendor_hal_usb_qti.*avc:' "${artifact_dir}/dmesg.txt" 2>/dev/null || true) | wc -l
} > "${artifact_dir}/post_m8443_usb_host_summary.txt"

typec_host_count="$(
  awk -F= '
    /current_data_role=/ && $2 ~ /^host$/ { count++ }
    /\/data_role=/ && $2 ~ /\[host\]/ { count++ }
    /\/data_role=/ && $2 ~ /^host$/ { count++ }
    END { print count + 0 }
  ' "${artifact_dir}/typec_roles.txt" 2>/dev/null || printf '0'
)"
typec_source_count="$(
  awk -F= '
    /current_power_role=/ && $2 ~ /^source$/ { count++ }
    /\/power_role=/ && $2 ~ /\[source\]/ { count++ }
    /\/power_role=/ && $2 ~ /^source$/ { count++ }
    END { print count + 0 }
  ' "${artifact_dir}/typec_roles.txt" 2>/dev/null || printf '0'
)"
usb_external_device_count="$(
  awk '
    function flush_device() {
      if (seen_vendor && seen_product && vendor != "1d6b") count++
      seen_vendor=0
      seen_product=0
      vendor=""
    }
    /^idVendor=/ && $0 !~ /<missing>/ {
      seen_vendor=1
      vendor=$0
      sub(/^idVendor=/, "", vendor)
    }
    /^idProduct=/ && $0 !~ /<missing>/ { seen_product=1 }
    /^\[/ {
      flush_device()
    }
    END {
      flush_device()
      print count + 0
    }
  ' "${artifact_dir}/usb_sysfs.txt" 2>/dev/null || printf '0'
)"
all_avc_denials="$(
  {
    rg -i 'avc:\s+denied' "${artifact_dir}/logcat.txt" 2>/dev/null || true
    rg -i 'avc:\s+denied' "${artifact_dir}/dmesg.txt" 2>/dev/null || true
  } | wc -l
)"
sysfs_udc_denials="$(
  {
    rg -i 'avc:.*vendor_hal_usb_qti.*sysfs_udc|avc:.*sysfs_udc.*vendor_hal_usb_qti|vendor_hal_usb_qti.*sysfs_udc|sysfs_udc.*vendor_hal_usb_qti' "${artifact_dir}/logcat.txt" 2>/dev/null || true
    rg -i 'avc:.*vendor_hal_usb_qti.*sysfs_udc|avc:.*sysfs_udc.*vendor_hal_usb_qti|vendor_hal_usb_qti.*sysfs_udc|sysfs_udc.*vendor_hal_usb_qti' "${artifact_dir}/dmesg.txt" 2>/dev/null || true
  } | wc -l
)"
all_usb_hal_denials="$(
  {
    rg -i 'avc:.*vendor_hal_usb_qti|vendor_hal_usb_qti.*avc:' "${artifact_dir}/logcat.txt" 2>/dev/null || true
    rg -i 'avc:.*vendor_hal_usb_qti|vendor_hal_usb_qti.*avc:' "${artifact_dir}/dmesg.txt" 2>/dev/null || true
  } | wc -l
)"

{
  printf 'serial=%s\n' "${serial}"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'typec_host_count=%s\n' "${typec_host_count}"
  printf 'typec_source_count=%s\n' "${typec_source_count}"
  printf 'usb_external_device_count=%s\n' "${usb_external_device_count}"
  printf 'all_avc_denials=%s\n' "${all_avc_denials}"
  printf 'vendor_hal_usb_qti_sysfs_udc_denials=%s\n' "${sysfs_udc_denials}"
  printf 'all_vendor_hal_usb_qti_denials=%s\n' "${all_usb_hal_denials}"
  printf 'post_m8443_data_host_gate='
  if [ "${typec_host_count}" -gt 0 ] &&
     [ "${usb_external_device_count}" -gt 0 ] &&
     [ "${sysfs_udc_denials}" -eq 0 ] &&
     [ "${all_usb_hal_denials}" -eq 0 ]; then
    printf 'positive\n'
  else
    printf 'not_closed\n'
  fi
  printf 'post_m8443_gate='
  if [ "${typec_host_count}" -gt 0 ] &&
     [ "${typec_source_count}" -gt 0 ] &&
     [ "${usb_external_device_count}" -gt 0 ] &&
     [ "${sysfs_udc_denials}" -eq 0 ] &&
     [ "${all_usb_hal_denials}" -eq 0 ]; then
    printf 'positive\n'
  else
    printf 'not_closed\n'
  fi
  printf 'post_m8443_strict_avc_gate='
  if [ "${typec_host_count}" -gt 0 ] &&
     [ "${usb_external_device_count}" -gt 0 ] &&
     [ "${all_avc_denials}" -eq 0 ]; then
    printf 'positive\n'
  else
    printf 'not_closed\n'
  fi
} > "${artifact_dir}/post_m8443_usb_host_verdict.txt"

cat "${artifact_dir}/post_m8443_usb_host_summary.txt"
printf '\nPost-M8.443 gate verdict:\n'
cat "${artifact_dir}/post_m8443_usb_host_verdict.txt"
