#!/usr/bin/env bash
set -euo pipefail

serial="HA2C5K1V"
output_dir=""
execute=0
adb_timeout_seconds=20

usage() {
  cat <<'EOF'
Usage:
  tb321fu_m9582_recovery_pmsg_capture.sh [options]

Options:
  --serial SERIAL       Exact ADB serial. Default: HA2C5K1V.
  --output-dir DIR      New or empty host artifact directory.
  --execute             Perform the read-only Recovery capture.
  -h, --help            Show this help.

Default mode is plan-only and does not contact or change the device.

Execute mode fails closed unless scoped ADB identifies Kirby slot-A Recovery.
It first pulls /sys/fs/pstore, then captures previous-boot logcat when
supported, current Recovery dmesg/log/properties, and read-only input/power
state. It never reboots, flashes, wipes, formats, mounts, unmounts, enables
ADB, clears logs, restarts adbd, or reads userdata/metadata block contents.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --execute)
      execute=1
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

if [[ -z "${serial}" || "${serial}" == *[[:space:]]* ]]; then
  echo "--serial must be a nonempty exact serial without whitespace" >&2
  exit 2
fi

if (( ! execute )); then
  cat <<EOF
classification=m9582_recovery_pmsg_capture_plan_ready
serial=${serial}
execute=0
device_contact=none
device_mutation=none
required_state=slot_A_Recovery_with_physical_ADB_enabled
first_capture=/sys/fs/pstore
captures=pstore,previous_boot_logcat,recovery_dmesg,recovery_log,getprop,input,power
forbidden=flash,reboot,wipe,format,mount,unmount,adb_root,log_clear,userdata_metadata_block_read
EOF
  exit 0
fi

if [[ -z "${output_dir}" ]]; then
  echo "--execute requires --output-dir" >&2
  exit 2
fi

if [[ -e "${output_dir}" && ! -d "${output_dir}" ]]; then
  echo "output path exists and is not a directory: ${output_dir}" >&2
  exit 2
fi
if [[ -d "${output_dir}" ]] && find "${output_dir}" -mindepth 1 -print -quit | grep -q .; then
  echo "refusing to overwrite nonempty output directory: ${output_dir}" >&2
  exit 2
fi
mkdir -p "${output_dir}"
output_dir="$(cd "${output_dir}" && pwd)"

adb_cmd=(timeout "${adb_timeout_seconds}" adb -s "${serial}")

capture_adb() {
  local name="$1"
  shift
  "${adb_cmd[@]}" "$@" >"${output_dir}/${name}" 2>&1 || true
}

capture_shell() {
  local name="$1"
  shift
  "${adb_cmd[@]}" shell "$@" >"${output_dir}/${name}" 2>&1 || true
}

read_prop() {
  local key="$1"
  "${adb_cmd[@]}" shell getprop "${key}" 2>/dev/null | tr -d '\r\n' || true
}

host_start="$(date -Iseconds)"
adb_state="$("${adb_cmd[@]}" get-state 2>/dev/null | tr -d '\r\n' || true)"
ro_bootmode="$(read_prop ro.bootmode)"
ro_boot_slot_suffix="$(read_prop ro.boot.slot_suffix)"
ro_product_device="$(read_prop ro.product.device)"
ro_serialno="$(read_prop ro.serialno)"
init_svc_recovery="$(read_prop init.svc.recovery)"

preflight_reason="none"
if [[ "${adb_state}" != "device" && "${adb_state}" != "recovery" ]]; then
  preflight_reason="scoped_adb_not_ready"
elif [[ "${ro_bootmode}" != "recovery" && "${init_svc_recovery}" != "running" ]]; then
  preflight_reason="not_recovery"
elif [[ "${ro_boot_slot_suffix}" != "_a" ]]; then
  preflight_reason="not_slot_a"
elif [[ "${ro_product_device}" != "kirby" ]]; then
  preflight_reason="not_kirby"
elif [[ -n "${ro_serialno}" && "${ro_serialno}" != "${serial}" ]]; then
  preflight_reason="serial_property_mismatch"
fi

if [[ "${preflight_reason}" != "none" ]]; then
  {
    echo "classification=m9582_recovery_pmsg_capture_refused"
    echo "serial=${serial}"
    echo "execute=1"
    echo "adb_state=${adb_state:-missing}"
    echo "ro_bootmode=${ro_bootmode:-missing}"
    echo "ro_boot_slot_suffix=${ro_boot_slot_suffix:-missing}"
    echo "ro_product_device=${ro_product_device:-missing}"
    echo "ro_serialno=${ro_serialno:-missing}"
    echo "init_svc_recovery=${init_svc_recovery:-missing}"
    echo "preflight_reason=${preflight_reason}"
    echo "device_mutation=none"
  } >"${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
  exit 10
fi

capture_adb adb_get_state.txt get-state
capture_adb adb_get_serialno.txt get-serialno
capture_shell identity.txt '
id
printf "ro_bootmode=%s\n" "$(getprop ro.bootmode)"
printf "ro_boot_slot_suffix=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "ro_product_device=%s\n" "$(getprop ro.product.device)"
printf "ro_serialno=%s\n" "$(getprop ro.serialno)"
printf "init_svc_recovery=%s\n" "$(getprop init.svc.recovery)"
printf "init_svc_adbd=%s\n" "$(getprop init.svc.adbd)"
'
capture_shell pstore_listing_before_pull.txt '
ls -laZ /sys/fs/pstore 2>&1 || true
for f in /sys/fs/pstore/*; do
    [ -f "$f" ] || continue
    printf "%s " "$f"
    wc -c <"$f" 2>/dev/null || true
done
'

# Preserve the raw previous-boot records before invoking any pmsg decoder.
mkdir -p "${output_dir}/pstore"
"${adb_cmd[@]}" pull /sys/fs/pstore/. "${output_dir}/pstore/" \
  >"${output_dir}/pstore_pull.txt" 2>&1 || true

capture_shell previous_boot_logcat_epoch.txt \
  'logcat -L -b all -d -v epoch 2>&1 || true'
capture_shell recovery_dmesg.txt 'dmesg 2>&1 || true'
capture_shell recovery_log.txt 'cat /tmp/recovery.log 2>&1 || true'
capture_shell getprop.txt 'getprop 2>&1 || true'
capture_shell mounts.txt 'cat /proc/mounts 2>&1 || true'
capture_shell input_devices.txt 'cat /proc/bus/input/devices 2>&1 || true'
capture_shell getevent_devices.txt 'getevent -lp 2>&1 || true'
capture_shell input_sysfs.txt '
for n in /sys/class/input/input*/name; do
    [ -r "$n" ] || continue
    printf "%s=" "$n"
    cat "$n" 2>/dev/null || true
done
'
capture_shell power_state.txt '
printf "wakeup_count="
cat /sys/power/wakeup_count 2>/dev/null || true
printf "mem_sleep="
cat /sys/power/mem_sleep 2>/dev/null || true
printf "state="
cat /sys/power/state 2>/dev/null || true
printf "wakeup_reasons=\n"
cat /sys/kernel/wakeup_reasons/last_resume_reason 2>/dev/null || true
printf "suspend_stats=\n"
cat /sys/kernel/debug/suspend_stats 2>/dev/null || true
printf "wakeup_sources=\n"
cat /sys/kernel/debug/wakeup_sources 2>/dev/null ||
    cat /d/wakeup_sources 2>/dev/null || true
'
capture_shell interrupts_focus.txt \
  'cat /proc/interrupts 2>&1 | grep -Ei "nvt|touch|gpio.key|pwrkey|resin|hall|lid|sensor" || true'

find "${output_dir}/pstore" -maxdepth 1 -type f -printf '%f %s bytes\n' \
  | sort >"${output_dir}/pstore_host_listing.txt"
(
  cd "${output_dir}"
  find pstore -maxdepth 1 -type f -print0 \
    | sort -z \
    | xargs -0 -r sha256sum
) >"${output_dir}/pstore.sha256"

pstore_file_count="$(find "${output_dir}/pstore" -maxdepth 1 -type f | wc -l)"
pmsg_file_count="$(find "${output_dir}/pstore" -maxdepth 1 -type f -name '*pmsg*' | wc -l)"
previous_boot_logcat_bytes="$(stat -c %s "${output_dir}/previous_boot_logcat_epoch.txt")"
touch_input_count="$(
  {
    grep -Eih 'NVTCapacitiveTouchScreen|touchscreen|touch screen' \
      "${output_dir}/input_devices.txt" "${output_dir}/getevent_devices.txt" \
      "${output_dir}/recovery_dmesg.txt" 2>/dev/null || true
  } | wc -l
)"
hall_lid_signal_count="$(
  {
    grep -Eiah 'tb321fu_hall|TB321FU Folio Lid|SW_LID|lid_switch|hall=' \
      "${output_dir}/previous_boot_logcat_epoch.txt" 2>/dev/null || true
    find "${output_dir}/pstore" -maxdepth 1 -type f \
      -exec grep -Eiah 'tb321fu_hall|TB321FU Folio Lid|SW_LID|lid_switch|hall=' {} + \
      2>/dev/null || true
  } | wc -l
)"
power_wake_signal_count="$(
  {
    grep -Eiah 'going to sleep|goToSleep|waking up|wakeUp|Wakefulness|wakeup group|lid_switch' \
      "${output_dir}/previous_boot_logcat_epoch.txt" 2>/dev/null || true
    find "${output_dir}/pstore" -maxdepth 1 -type f \
      -exec grep -Eiah \
        'going to sleep|goToSleep|waking up|wakeUp|Wakefulness|wakeup group|lid_switch' \
        {} + 2>/dev/null || true
  } | wc -l
)"

{
  echo "classification=m9582_recovery_pmsg_capture_complete"
  echo "serial=${serial}"
  echo "execute=1"
  echo "host_start=${host_start}"
  echo "host_end=$(date -Iseconds)"
  echo "adb_state=${adb_state}"
  echo "ro_bootmode=${ro_bootmode}"
  echo "ro_boot_slot_suffix=${ro_boot_slot_suffix}"
  echo "ro_product_device=${ro_product_device}"
  echo "ro_serialno=${ro_serialno:-missing}"
  echo "init_svc_recovery=${init_svc_recovery}"
  echo "pstore_file_count=${pstore_file_count}"
  echo "pmsg_file_count=${pmsg_file_count}"
  echo "previous_boot_logcat_bytes=${previous_boot_logcat_bytes}"
  echo "touch_input_signal_count=${touch_input_count}"
  echo "hall_lid_signal_count=${hall_lid_signal_count}"
  echo "power_wake_signal_count=${power_wake_signal_count}"
  echo "userdata_metadata_mount_attempted=0"
  echo "userdata_metadata_block_read_attempted=0"
  echo "device_mutation=none"
  echo "next_action=analyze_current_M9.582_previous_boot_before_reboot_flash_or_source_change"
} >"${output_dir}/summary.env"

cat "${output_dir}/summary.env"
