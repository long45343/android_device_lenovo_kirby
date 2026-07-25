#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_usb_port1_readonly_baseline.sh [--serial SERIAL] [--artifact-dir DIR] [--watch-seconds N]

Collect a non-root, read-only USB Port1 baseline for the low-priority Port1
specification/platform ToDo. This helper does not run adb root, clear dmesg,
change USB roles, launch apps, build, flash, reboot, wipe data, or write
closure packet evidence.

Options:
  --serial SERIAL       Default: HA2C5K1V.
  --artifact-dir DIR    Default: /mnt/ssd2/tb321fu_image_backups/m9025_usb_port1_readonly_baseline_<timestamp>.
  --watch-seconds N     Optional passive wait between before/final snapshots. Default: 0.
  -h, --help
USAGE
}

serial="HA2C5K1V"
artifact_dir=""
watch_seconds="0"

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

if ! [[ "${watch_seconds}" =~ ^[0-9]+$ ]]; then
  echo "--watch-seconds must be a non-negative integer" >&2
  exit 2
fi

if [[ -z "${artifact_dir}" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/m9025_usb_port1_readonly_baseline_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${artifact_dir}"

run_adb() {
  timeout 20 adb -s "${serial}" "$@"
}

collect_snapshot() {
  local tag="$1"

  run_adb get-state >"${artifact_dir}/${tag}_adb_state.txt" 2>&1 || true

  run_adb shell '
echo "=== identity ==="
date
id
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "adb_root_prop=%s\n" "$(getprop service.adb.root)"
printf "kernel=%s\n" "$(uname -r)"
printf "sys_usb_config=%s\n" "$(getprop sys.usb.config)"
printf "sys_usb_state=%s\n" "$(getprop sys.usb.state)"
printf "sys_usb_controller=%s\n" "$(getprop sys.usb.controller)"
printf "vendor_usb_controller=%s\n" "$(getprop vendor.usb.controller)"

echo "=== dumpsys_usb ==="
dumpsys usb 2>&1

echo "=== usb_role_readable ==="
for d in /sys/class/usb_role/*; do
  [ -e "$d" ] || continue
  echo "---$d---"
  for f in role; do
    [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f" 2>&1
  done
done

echo "=== typec_nonroot_probe ==="
ls -la /sys/class/typec 2>&1 || true
for p in /sys/class/typec/port0 /sys/class/typec/port1; do
  echo "---$p---"
  ls -la "$p" 2>&1 || true
  for f in data_role power_role mode port_type online current_data_role current_power_role current_mode; do
    [ -e "$p/$f" ] && printf "%s=" "$f" && cat "$p/$f" 2>&1
  done
done

echo "=== usb_devices_tree ==="
find /sys/bus/usb/devices -maxdepth 4 -print 2>&1 | sort || true

echo "=== usb_devices_attrs ==="
for d in /sys/bus/usb/devices/*; do
  [ -e "$d" ] || continue
  echo "---$d---"
  for f in busnum devnum devpath speed version product manufacturer serial idVendor idProduct bDeviceClass bDeviceSubClass bDeviceProtocol bMaxPower authorized configuration bNumConfigurations bNumInterfaces; do
    [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f" 2>&1
  done
done

echo "=== power_usb_battery ==="
dumpsys battery 2>&1 | grep -E "AC powered|USB powered|Wireless powered|level:|temperature:" || true

echo "=== dmesg_usb_tail_no_clear ==="
dmesg 2>&1 | grep -Ei "ucsi|typec|usb_role|dwc3|a600000|xhci|gadget|UDC|connect|disconnect|port0|port1|vbus|source|sink|host|device" | tail -240 || true
' >"${artifact_dir}/${tag}_state.txt" 2>&1 || true
}

extract_port_field() {
  local port="$1"
  local field="$2"
  local file="$3"
  awk -v port="${port}" -v field="${field}" '
    $0 ~ "id=" port { in_port=1; next }
    in_port && index($0, field "=") {
      line=$0
      sub(".*" field "=", "", line)
      sub(/[ ,].*/, "", line)
      print line
      exit
    }
    in_port && /id=port[0-9]/ { in_port=0 }
  ' "${file}" 2>/dev/null || true
}

extract_first_role() {
  local file="$1"
  awk -F= '/^role=/ { print $2; exit }' "${file}" 2>/dev/null || true
}

collect_snapshot before
if (( watch_seconds > 0 )); then
  sleep "${watch_seconds}"
fi
collect_snapshot final

final_state="${artifact_dir}/final_state.txt"
port0_connected="$(extract_port_field port0 connected "${final_state}")"
port1_connected="$(extract_port_field port1 connected "${final_state}")"
port0_current_mode="$(extract_port_field port0 current_mode "${final_state}")"
port1_current_mode="$(extract_port_field port1 current_mode "${final_state}")"
port0_power_role="$(extract_port_field port0 power_role "${final_state}")"
port1_power_role="$(extract_port_field port1 power_role "${final_state}")"
port0_data_role="$(extract_port_field port0 data_role "${final_state}")"
port1_data_role="$(extract_port_field port1 data_role "${final_state}")"
usb_role="$(extract_first_role "${final_state}")"
[[ -n "${port0_connected}" ]] || port0_connected="unknown"
[[ -n "${port1_connected}" ]] || port1_connected="unknown"
[[ -n "${port0_current_mode}" ]] || port0_current_mode="unknown"
[[ -n "${port1_current_mode}" ]] || port1_current_mode="unknown"
[[ -n "${port0_power_role}" ]] || port0_power_role="unknown"
[[ -n "${port1_power_role}" ]] || port1_power_role="unknown"
[[ -n "${port0_data_role}" ]] || port0_data_role="unknown"
[[ -n "${port1_data_role}" ]] || port1_data_role="unknown"
[[ -n "${usb_role}" ]] || usb_role="unknown"

host_manager_num_connects="$(awk -F= '/num_connects=/ { gsub(/[[:space:]]/, "", $2); print $2; exit }' "${final_state}" 2>/dev/null || true)"
usb_hal_version="$(awk -F= '/usb_hal_version=/ { gsub(/[[:space:]]/, "", $2); print $2; exit }' "${final_state}" 2>/dev/null || true)"
[[ -n "${host_manager_num_connects}" ]] || host_manager_num_connects="unknown"
[[ -n "${usb_hal_version}" ]] || usb_hal_version="unknown"

usb_child_device="no"
if grep -qE -- '^/sys/bus/usb/devices/[0-9]+-[0-9]+' "${final_state}" 2>/dev/null; then
  usb_child_device="yes"
fi

typec_sysfs_access="unknown"
if grep -q 'Permission denied' "${final_state}" 2>/dev/null; then
  typec_sysfs_access="permission_denied_nonroot"
elif grep -q '^---/sys/class/typec/port' "${final_state}" 2>/dev/null; then
  typec_sysfs_access="readable"
fi

classification="port1_todo_baseline_collected"
if [[ "${port1_connected}" == "true" ]]; then
  classification="port1_connected_needs_accessory_specific_followup"
elif [[ "${port1_connected}" == "false" ]]; then
  classification="port1_disconnected_current_baseline"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'artifact=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'watch_seconds=%s\n' "${watch_seconds}"
  printf 'adb_state=%s\n' "$(tr -d '\r\n' <"${artifact_dir}/final_adb_state.txt" 2>/dev/null || true)"
  printf 'port0_connected=%s\n' "${port0_connected}"
  printf 'port0_current_mode=%s\n' "${port0_current_mode}"
  printf 'port0_power_role=%s\n' "${port0_power_role}"
  printf 'port0_data_role=%s\n' "${port0_data_role}"
  printf 'port1_connected=%s\n' "${port1_connected}"
  printf 'port1_current_mode=%s\n' "${port1_current_mode}"
  printf 'port1_power_role=%s\n' "${port1_power_role}"
  printf 'port1_data_role=%s\n' "${port1_data_role}"
  printf 'usb_role_first=%s\n' "${usb_role}"
  printf 'host_manager_num_connects=%s\n' "${host_manager_num_connects}"
  printf 'usb_hal_version=%s\n' "${usb_hal_version}"
  printf 'usb_child_device=%s\n' "${usb_child_device}"
  printf 'typec_sysfs_access=%s\n' "${typec_sysfs_access}"
  printf 'device_operation=read_only\n'
  printf 'adb_root_operation=none\n'
  printf 'dmesg_clear_operation=none\n'
  printf 'usb_role_write_operation=none\n'
  printf 'build_operation=none\n'
  printf 'flash_operation=none\n'
  printf 'reboot_operation=none\n'
  printf 'packet_write=none\n'
  printf 'todo_scope=low_priority_port1_specification_platform_investigation\n'
} | tee "${artifact_dir}/summary.env"

find "${artifact_dir}" -type f ! -name sha256.txt -print0 | sort -z | xargs -0 sha256sum >"${artifact_dir}/sha256.txt"
