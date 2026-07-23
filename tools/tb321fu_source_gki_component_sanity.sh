#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
artifact_dir=""
dry_run=0

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_component_sanity.sh [options]

Options:
  --serial SERIAL        Target adb serial. Default: HA2C5K1V or TB321FU_SERIAL.
  --artifact-dir DIR    Output artifact directory.
  --dry-run             Print the planned read-only collection.
  -h, --help            Show this help.

This is a read-only source-GKI post-migration component sanity collector. It
does not use adb root, launch apps, reboot, flash, set properties, clear logcat,
wipe data, or modify metadata.
EOF
}

while (($#)); do
  case "$1" in
    --serial)
      serial="$2"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="$2"
      shift 2
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/source_gki_component_sanity_$(date +%Y%m%d_%H%M%S)"
fi

adb_cmd=(adb -s "$serial")

if (( dry_run )); then
  cat <<EOF
dry_run=1
serial=$serial
artifact_dir=$artifact_dir
planned_actions=read_only_runtime_component_collection
device_mutation=none
root_required=none
app_launch=none
reboot=none
flash=none
EOF
  exit 0
fi

mkdir -p "$artifact_dir"
host_start_iso="$(date -Iseconds)"

run_adb_shell() {
  local out="$1"
  shift
  "${adb_cmd[@]}" shell "$@" > "$out" 2>&1 || true
}

run_adb() {
  local out="$1"
  shift
  "${adb_cmd[@]}" "$@" > "$out" 2>&1 || true
}

kv_get() {
  local key="$1"
  local path="$2"
  awk -F= -v key="$key" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' "$path" 2>/dev/null || true
}

{
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'serial=%s\n' "$serial"
  printf 'host_start_iso=%s\n' "$host_start_iso"
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'adb_state=%s\n' "$("${adb_cmd[@]}" get-state 2>/dev/null || true)"
  printf 'sys_boot_completed=%s\n' "$("${adb_cmd[@]}" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
  printf 'slot=%s\n' "$("${adb_cmd[@]}" shell getprop ro.boot.slot_suffix 2>/dev/null | tr -d '\r' || true)"
  printf 'verifiedbootstate=%s\n' "$("${adb_cmd[@]}" shell getprop ro.boot.verifiedbootstate 2>/dev/null | tr -d '\r' || true)"
  printf 'uname=%s\n' "$("${adb_cmd[@]}" shell uname -a 2>/dev/null | tr -d '\r' || true)"
  printf 'uptime=%s\n' "$("${adb_cmd[@]}" shell cat /proc/uptime 2>/dev/null | tr -d '\r' || true)"
  printf 'wifi_on=%s\n' "$("${adb_cmd[@]}" shell settings get global wifi_on 2>/dev/null | tr -d '\r' || true)"
  printf 'thermal_status=%s\n' "$("${adb_cmd[@]}" shell dumpsys thermalservice 2>/dev/null | sed -n 's/.*mStatus=//p' | head -1 | tr -d '\r' || true)"
} > "$artifact_dir/runtime_keyvals.txt"

run_adb "$artifact_dir/adb_devices.txt" devices
run_adb_shell "$artifact_dir/getprop_selected.txt" 'getprop | grep -E "^(\\[ro\\.boot\\.|\\[ro\\.build\\.|\\[ro\\.vendor\\.|\\[ro\\.product\\.|\\[sys\\.boot_completed\\]|\\[init\\.svc\\.|\\[persist\\.vendor\\.|\\[debug\\.display\\.|\\[wlan\\.|\\[wifi\\.)"'
run_adb_shell "$artifact_dir/service_list.txt" service list
run_adb_shell "$artifact_dir/service_surfaceflinger.txt" service check SurfaceFlinger
run_adb_shell "$artifact_dir/service_audio.txt" service check audio
run_adb_shell "$artifact_dir/service_audio_flinger.txt" service check media.audio_flinger
run_adb_shell "$artifact_dir/service_audio_policy.txt" service check media.audio_policy
run_adb_shell "$artifact_dir/service_wifi_hal.txt" service check android.hardware.wifi.IWifi/default
run_adb_shell "$artifact_dir/service_bluetooth_manager.txt" service check bluetooth_manager
run_adb_shell "$artifact_dir/service_usb.txt" service check usb
run_adb_shell "$artifact_dir/service_location.txt" service check location
run_adb_shell "$artifact_dir/service_drm_widevine.txt" service check android.hardware.drm.IDrmFactory/widevine
run_adb_shell "$artifact_dir/service_drm_wfdhdcp.txt" service check android.hardware.drm.IDrmFactory/wfdhdcp
run_adb_shell "$artifact_dir/cmd_wifi_status.txt" cmd wifi status
run_adb_shell "$artifact_dir/dumpsys_wifi.txt" dumpsys wifi
run_adb_shell "$artifact_dir/dumpsys_bluetooth_manager.txt" dumpsys bluetooth_manager
run_adb_shell "$artifact_dir/dumpsys_audio.txt" dumpsys audio
run_adb_shell "$artifact_dir/dumpsys_media_audio_flinger.txt" dumpsys media.audio_flinger
run_adb_shell "$artifact_dir/dumpsys_media_camera.txt" dumpsys media.camera
run_adb_shell "$artifact_dir/dumpsys_usb.txt" dumpsys usb
run_adb_shell "$artifact_dir/dumpsys_input.txt" dumpsys input
run_adb_shell "$artifact_dir/dumpsys_sensorservice.txt" dumpsys sensorservice
run_adb_shell "$artifact_dir/dumpsys_battery.txt" dumpsys battery
run_adb_shell "$artifact_dir/dumpsys_power.txt" dumpsys power
run_adb_shell "$artifact_dir/dumpsys_display.txt" dumpsys display
run_adb_shell "$artifact_dir/dumpsys_surfaceflinger.txt" dumpsys SurfaceFlinger
run_adb_shell "$artifact_dir/pm_features.txt" pm list features
run_adb_shell "$artifact_dir/pm_libraries.txt" pm list libraries
run_adb_shell "$artifact_dir/lshal_drm_camera_audio_usb_wifi_bt.txt" 'lshal 2>/dev/null | grep -Ei "drm|widevine|wfdhdcp|camera|audio|usb|wifi|bluetooth"'
run_adb_shell "$artifact_dir/proc_modules_focus.txt" 'cat /proc/modules | grep -E "(^qca_cld3|^cfg80211|^cnss|^icnss|^wlan_firmware|^ucsi|^aw882|^wcd938x|^snd_usb|^bt|^bluetooth|^camera|^msm_drm|^goodix|^fsa4480|^dwc3|^pmic_glink)"'
run_adb_shell "$artifact_dir/logcat_tail_component_focus.txt" 'logcat -d -b all -t 8000 | grep -Ei "cfg80211|rfkill|qca_cld3|wlan|wifi|bluetooth|btif|audio|AudioFlinger|camera|CameraProvider|usb|ucsi|aw882|widevine|wfdhdcp|drm|thermal|fatal|crash|ANR"'

classification="$artifact_dir/classification.txt"
failures=0
pending=0
host_end_iso="$(date -Iseconds)"

{
  echo "host_start_iso=$host_start_iso"
  echo "host_end_iso=$host_end_iso"

  if [[ "$(kv_get adb_state "$artifact_dir/runtime_keyvals.txt")" == "device" ]]; then
    echo "adb_state=pass"
  else
    echo "adb_state=fail"
    failures=$((failures + 1))
  fi

  if [[ "$(kv_get sys_boot_completed "$artifact_dir/runtime_keyvals.txt")" == "1" ]]; then
    echo "boot_completed=pass"
  else
    echo "boot_completed=fail"
    failures=$((failures + 1))
  fi

  if [[ "$(kv_get slot "$artifact_dir/runtime_keyvals.txt")" == "_a" ]]; then
    echo "slot_a=pass"
  else
    echo "slot_a=fail"
    failures=$((failures + 1))
  fi

  if grep -q 'Wifi is enabled' "$artifact_dir/cmd_wifi_status.txt" && \
     grep -q 'Wifi is connected' "$artifact_dir/cmd_wifi_status.txt"; then
    echo "wifi_connected=pass"
  else
    echo "wifi_connected=fail"
    failures=$((failures + 1))
  fi

  for module in qca_cld3_kiwi_v2 cfg80211 ucsi_glink aw882xx_dlkm wcd938x_dlkm; do
    if grep -q "^${module} " "$artifact_dir/proc_modules_focus.txt"; then
      echo "module_${module}=pass"
    else
      echo "module_${module}=fail"
      failures=$((failures + 1))
    fi
  done

  for service_file in \
    service_surfaceflinger.txt \
    service_audio.txt \
    service_audio_flinger.txt \
    service_audio_policy.txt \
    service_wifi_hal.txt \
    service_bluetooth_manager.txt \
    service_usb.txt \
    service_location.txt; do
    service_name="${service_file%.txt}"
    if grep -q ': found' "$artifact_dir/$service_file"; then
      echo "${service_name}=pass"
    else
      echo "${service_name}=fail"
      failures=$((failures + 1))
    fi
  done

  if grep -q 'android.hardware.camera' "$artifact_dir/lshal_drm_camera_audio_usb_wifi_bt.txt" || \
     grep -qi 'Camera' "$artifact_dir/dumpsys_media_camera.txt"; then
    echo "camera_framework_observed=pass"
  else
    echo "camera_framework_observed=pending"
    pending=$((pending + 1))
  fi

  if grep -q 'android.hardware.drm.IDrmFactory/widevine: found' "$artifact_dir/service_drm_widevine.txt"; then
    echo "widevine_service=pass"
  else
    echo "widevine_service=pending"
    pending=$((pending + 1))
  fi

  if grep -q 'android.hardware.drm.IDrmFactory/wfdhdcp: found' "$artifact_dir/service_drm_wfdhdcp.txt"; then
    echo "wfdhdcp_service=pass"
  else
    echo "wfdhdcp_service=pending"
    pending=$((pending + 1))
  fi

  if grep -Eqi 'SW_LID|Hall|Folio|gpio-keys' "$artifact_dir/dumpsys_input.txt"; then
    echo "folio_input_path_observed=pass"
  else
    echo "folio_input_path_observed=pending"
    pending=$((pending + 1))
  fi

  if grep -Eqi 'UsbDevice|USB Device|Accessory|connected=true|USB_STATE=CONFIGURED' "$artifact_dir/dumpsys_usb.txt"; then
    echo "usb_external_accessory_observed=pass"
  else
    echo "usb_external_accessory_observed=human_or_accessory_pending"
    pending=$((pending + 1))
  fi

  if grep -q 'cfg80211: Unknown symbol rfkill_' "$artifact_dir/logcat_tail_component_focus.txt"; then
    echo "rfkill_unknown_symbol_absent=fail"
    failures=$((failures + 1))
  else
    echo "rfkill_unknown_symbol_absent=pass"
  fi

  if grep -Eiq 'FATAL EXCEPTION|Fatal signal|ANR in|tombstoned.*(received crash request|crash_dump|failed to dump)' "$artifact_dir/logcat_tail_component_focus.txt"; then
    echo "focused_crash_absent=fail"
    failures=$((failures + 1))
  else
    echo "focused_crash_absent=pass"
  fi

  printf 'failures=%s\n' "$failures"
  printf 'pending=%s\n' "$pending"
  if (( failures == 0 )); then
    echo "classification=source_gki_component_core_pass"
  else
    echo "classification=source_gki_component_core_fail"
  fi
} > "$classification"

cat "$classification"
if (( failures != 0 )); then
  exit 1
fi
