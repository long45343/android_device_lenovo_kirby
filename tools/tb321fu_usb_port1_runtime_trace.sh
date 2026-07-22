#!/usr/bin/env bash
set -euo pipefail

serial="HA2C5K1V"
artifact_dir=""
watch_seconds="0"
adb_root=0
restore_unroot=1

usage() {
  cat <<'EOF'
Usage:
  tb321fu_usb_port1_runtime_trace.sh [options]

Collect a read-only USB Port1 runtime trace for the TB321FU Port1 platform
ToDo. The helper captures before/final snapshots and can optionally wait while
the operator physically attaches an accessory. It does not write USB role
sysfs, clear dmesg, reboot, flash, sideload, wipe data, or launch apps.

Options:
  --serial SERIAL          ADB serial. Default: HA2C5K1V.
  --output-dir DIR         Artifact directory. Default: timestamped dir.
  --watch-seconds N        Passive wait between before/final snapshots.
                           Default: 0.
  --adb-root               Temporarily restart adbd as root for dmesg and
                           root-only Type-C/sysfs paths.
  --no-restore-unroot      Leave adbd in its post-collection root state.
  -h, --help               Show this help.

Suggested use:
  1. Run with --watch-seconds 0 for a baseline with no Port1 accessory.
  2. Run again with --watch-seconds 30 --adb-root, attach the known-good
     accessory to physical Port1 during the wait, and do not write roles.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --output-dir)
      artifact_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --watch-seconds)
      watch_seconds="${2:?missing value for --watch-seconds}"
      shift 2
      ;;
    --adb-root)
      adb_root=1
      shift
      ;;
    --no-restore-unroot)
      restore_unroot=0
      shift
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

if ! [[ "$watch_seconds" =~ ^[0-9]+$ ]]; then
  echo "--watch-seconds must be a non-negative integer" >&2
  exit 2
fi

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/m9425_usb_port1_runtime_trace_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$artifact_dir"

adb_cmd=(adb -s "$serial")

run_host() {
  local name="$1"
  shift
  "$@" >"$artifact_dir/$name" 2>&1 || true
}

run_adb() {
  local name="$1"
  shift
  "${adb_cmd[@]}" "$@" >"$artifact_dir/$name" 2>&1 || true
}

run_shell() {
  local name="$1"
  shift
  "${adb_cmd[@]}" shell "$@" >"$artifact_dir/$name" 2>&1 || true
}

kv_from_file() {
  local key="$1" file="$2"
  awk -F= -v k="$key" '$1 == k { print $2; exit }' "$file" 2>/dev/null || true
}

collect_snapshot() {
  local tag="$1"

  run_adb "${tag}_adb_state.txt" get-state

  run_shell "${tag}_identity.txt" '
printf "uid=%s\n" "$(id -u)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "bootmode=%s\n" "$(getprop ro.bootmode)"
printf "bootreason=%s\n" "$(getprop ro.boot.bootreason)"
printf "sys_usb_config=%s\n" "$(getprop sys.usb.config)"
printf "sys_usb_state=%s\n" "$(getprop sys.usb.state)"
printf "sys_usb_controller=%s\n" "$(getprop sys.usb.controller)"
printf "vendor_usb_controller=%s\n" "$(getprop vendor.usb.controller)"
printf "adb_root=%s\n" "$(getprop service.adb.root)"
printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
printf "uptime_seconds=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
'

  run_shell "${tag}_device_tree.txt" '
for p in /proc/device-tree/model /proc/device-tree/compatible /proc/device-tree/qcom,board-id /proc/device-tree/qcom,msm-id; do
  echo "---$p---"
  if [ -e "$p" ]; then
    tr "\000" "\n" < "$p" 2>&1
  else
    echo "missing"
  fi
done
'

  run_shell "${tag}_getprop_usb.txt" \
    'getprop | grep -E "^\[(ro\.bootmode|ro\.boot\.bootreason|ro\.boot\.slot_suffix|sys\.usb\.|vendor\.usb\.|service\.adb\.root)\]" | sort'

  run_shell "${tag}_dumpsys_usb.txt" 'dumpsys usb 2>&1'

  run_shell "${tag}_typec.txt" '
echo "=== typec_dir ==="
ls -la /sys/class/typec 2>&1 || true
for p in /sys/class/typec/port*; do
  [ -e "$p" ] || continue
  echo "---$p---"
  ls -la "$p" 2>&1 || true
  for f in data_role power_role mode port_type online current_data_role current_power_role current_mode supported_accessory_modes usb_power_delivery_revision; do
    [ -e "$p/$f" ] && printf "%s=" "$f" && cat "$p/$f" 2>&1
  done
  for partner in "$p"/port*-partner; do
    [ -e "$partner" ] || continue
    echo "---$partner---"
    ls -la "$partner" 2>&1 || true
    for f in identity product type supports_usb_power_delivery accessory_mode; do
      [ -e "$partner/$f" ] && printf "%s=" "$f" && cat "$partner/$f" 2>&1
    done
  done
done
'

  run_shell "${tag}_usb_role.txt" '
echo "=== usb_role_dir ==="
ls -la /sys/class/usb_role 2>&1 || true
for d in /sys/class/usb_role/*; do
  [ -e "$d" ] || continue
  echo "---$d---"
  for f in role supported_roles; do
    [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f" 2>&1
  done
done
'

  run_shell "${tag}_dwc3_ucsi.txt" '
echo "=== a600000.ssusb ==="
for p in /sys/bus/platform/devices/a600000.ssusb /sys/bus/platform/devices/a600000.dwc3; do
  echo "---$p---"
  ls -la "$p" 2>&1 || true
  for f in mode current_dr_role maximum_speed speed uevent; do
    [ -e "$p/$f" ] && printf "%s=" "$f" && cat "$p/$f" 2>&1
  done
done
echo "=== ucsi_candidates ==="
find /sys -maxdepth 6 \( -iname "*ucsi*" -o -iname "*typec*" \) -print 2>&1 | sort | head -300 || true
'

  run_shell "${tag}_usb_devices.txt" '
echo "=== usb_device_tree ==="
find /sys/bus/usb/devices -maxdepth 4 -print 2>&1 | sort || true
echo "=== usb_device_attrs ==="
for d in /sys/bus/usb/devices/*; do
  [ -e "$d" ] || continue
  echo "---$d---"
  for f in busnum devnum devpath speed version product manufacturer serial idVendor idProduct bDeviceClass bDeviceSubClass bDeviceProtocol bMaxPower authorized configuration bNumConfigurations bNumInterfaces; do
    [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f" 2>&1
  done
done
'

  run_shell "${tag}_battery.txt" \
    'dumpsys battery 2>&1; printf "\n=== power_supply ===\n"; for d in /sys/class/power_supply/*; do [ -e "$d" ] || continue; echo "---$d---"; for f in type online present status capacity current_now voltage_now usb_type; do [ -e "$d/$f" ] && printf "%s=" "$f" && cat "$d/$f" 2>&1; done; done'

  local snapshot_uid
  snapshot_uid="$(kv_from_file uid "$artifact_dir/${tag}_identity.txt")"
  if [[ "${snapshot_uid:-missing}" == "0" ]]; then
    run_shell "${tag}_dmesg.txt" dmesg
    run_shell "${tag}_dmesg_typec_usb_tail.txt" \
      'dmesg | grep -Ei "ucsi|type.?c|dwc3|ssusb|usb|charger|power_supply" | tail -300'
  else
    {
      echo "skipped=nonroot_helper_does_not_read_dmesg"
      echo "reason=use --adb-root when a dmesg trace is required"
    } >"$artifact_dir/${tag}_dmesg.txt"
    cp "$artifact_dir/${tag}_dmesg.txt" "$artifact_dir/${tag}_dmesg_typec_usb_tail.txt"
  fi
}

host_start_iso="$(date -Iseconds)"
run_host adb_devices_initial.txt adb devices
run_adb wait_for_device_initial.txt wait-for-device
run_shell initial_root_state.txt 'printf "uid=%s\n" "$(id -u)"; printf "adb_root=%s\n" "$(getprop service.adb.root)"'
initial_uid="$(kv_from_file uid "$artifact_dir/initial_root_state.txt")"

root_action="none"
if (( adb_root )); then
  root_action="attempted"
  run_adb adb_root.txt root
  run_adb wait_for_device_after_root.txt wait-for-device
fi

collect_snapshot before

if [[ "$watch_seconds" != "0" ]]; then
  {
    echo "watch_seconds=$watch_seconds"
    echo "operator_action=attach_or_detach_physical_port1_accessory_during_this_window"
    date -Iseconds
  } >"$artifact_dir/watch_window.txt"
  sleep "$watch_seconds"
fi

collect_snapshot final

final_uid="$(kv_from_file uid "$artifact_dir/final_identity.txt")"
unroot_action="not_requested"
if (( adb_root && restore_unroot )) && [[ "${initial_uid:-missing}" != "0" ]]; then
  unroot_action="attempted"
  run_adb adb_unroot.txt unroot
  run_adb wait_for_device_after_unroot.txt wait-for-device
  run_shell post_unroot_state.txt 'printf "uid=%s\n" "$(id -u)"; printf "adb_root=%s\n" "$(getprop service.adb.root)"; printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"'
fi
host_end_iso="$(date -Iseconds)"

{
  echo "classification=usb_port1_runtime_trace_collected"
  echo "artifact_dir=$artifact_dir"
  echo "serial=$serial"
  echo "host_start_iso=$host_start_iso"
  echo "host_end_iso=$host_end_iso"
  echo "watch_seconds=$watch_seconds"
  echo "adb_root_requested=$adb_root"
  echo "root_action=$root_action"
  echo "initial_uid=${initial_uid:-missing}"
  echo "final_uid=${final_uid:-missing}"
  echo "restore_unroot_requested=$restore_unroot"
  echo "unroot_action=$unroot_action"
  echo "role_write_operation=none"
  echo "dmesg_clear_operation=none"
  echo "reboot_operation=none"
  echo "flash_operation=none"
  echo "sideload_operation=none"
  echo "port1_expected_operator_action=physical_attach_or_detach_only_if_watch_seconds_positive"
} >"$artifact_dir/summary.env"

echo "$artifact_dir"
