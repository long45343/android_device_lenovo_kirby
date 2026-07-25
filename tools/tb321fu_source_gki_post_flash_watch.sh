#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
artifact_dir=""
transport_seconds=60
boot_seconds=180
wifi_wait_seconds=30
dry_run=0

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_post_flash_watch.sh [options]

Options:
  --serial SERIAL          Target adb serial. Default: HA2C5K1V or TB321FU_SERIAL.
  --artifact-dir DIR       Output artifact directory.
  --transport-seconds N    ADB transport watch window. Default: 60.
  --boot-seconds N         Boot-completed watch window. Default: 180.
  --wifi-wait-seconds N    Wait for Wi-Fi connected after boot_completed before
                           classification. Default: 30.
  --dry-run                Print the planned read-only watch.
  -h, --help               Show this help.

This helper is intended to run immediately after a source-GKI boot/vbmeta flash
wrapper reboots the device. It waits for scoped adb transport and boot
completion, then collects a minimal source-GKI runtime sanity snapshot. It does
not reboot, flash, use adb root, set properties, clear logcat, wipe data, modify
metadata, or touch slot-B Recovery.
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
    --transport-seconds)
      transport_seconds="$2"
      shift 2
      ;;
    --boot-seconds)
      boot_seconds="$2"
      shift 2
      ;;
    --wifi-wait-seconds)
      wifi_wait_seconds="$2"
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

if ! [[ "$transport_seconds" =~ ^[0-9]+$ ]] || (( transport_seconds < 1 )); then
  echo "--transport-seconds must be a positive integer" >&2
  exit 2
fi

if ! [[ "$boot_seconds" =~ ^[0-9]+$ ]] || (( boot_seconds < transport_seconds )); then
  echo "--boot-seconds must be an integer >= --transport-seconds" >&2
  exit 2
fi

if ! [[ "$wifi_wait_seconds" =~ ^[0-9]+$ ]]; then
  echo "--wifi-wait-seconds must be a non-negative integer" >&2
  exit 2
fi

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/source_gki_post_flash_watch_$(date +%Y%m%d_%H%M%S)"
fi

adb_cmd=(adb -s "$serial")

if (( dry_run )); then
  cat <<EOF
dry_run=1
serial=$serial
artifact_dir=$artifact_dir
transport_seconds=$transport_seconds
boot_seconds=$boot_seconds
planned_actions=wait_scoped_adb_transport,wait_boot_completed,collect_minimal_source_gki_runtime,classification
device_mutation=none
reboot=none
flash=none
root=none
EOF
  exit 0
fi

mkdir -p "$artifact_dir"

adb_get_state() {
  "${adb_cmd[@]}" get-state 2>/dev/null || true
}

adb_shell_value() {
  "${adb_cmd[@]}" shell "$@" 2>/dev/null | tr -d '\r' || true
}

kv_get() {
  local key="$1"
  local path="$2"
  awk -F= -v key="$key" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' "$path" 2>/dev/null || true
}

wait_for_wifi_connected() {
  local sample_file="$artifact_dir/wifi_wait_samples.txt"
  : > "$sample_file"
  for second in $(seq 0 "$wifi_wait_seconds"); do
    local status
    status="$("${adb_cmd[@]}" shell cmd wifi status 2>&1 | tr -d '\r' || true)"
    {
      printf 'sample=%s\n' "$second"
      printf '%s\n' "$status"
      printf '%s\n' '---'
    } >> "$sample_file"
    if printf '%s\n' "$status" | grep -q 'Wifi is enabled' && \
       printf '%s\n' "$status" | grep -q 'Wifi is connected'; then
      return 0
    fi
    sleep 1
  done
  return 1
}

{
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'serial=%s\n' "$serial"
  printf 'transport_seconds=%s\n' "$transport_seconds"
  printf 'boot_seconds=%s\n' "$boot_seconds"
  printf 'wifi_wait_seconds=%s\n' "$wifi_wait_seconds"
  printf 'start=%s\n' "$(date -Is)"
} > "$artifact_dir/run_config.txt"

transport_seen=0
boot_completed=0
samples="$artifact_dir/watch_samples.txt"
: > "$samples"

for second in $(seq 0 "$boot_seconds"); do
  state="$(adb_get_state)"
  boot=""
  slot=""
  uptime=""
  if [[ "$state" == "device" ]]; then
    if (( second <= transport_seconds )); then
      transport_seen=1
    fi
    boot="$(adb_shell_value getprop sys.boot_completed)"
    slot="$(adb_shell_value getprop ro.boot.slot_suffix)"
    uptime="$(adb_shell_value cat /proc/uptime)"
  fi
  printf 'sample=%s state=%s boot=%s slot=%s uptime=%s\n' \
    "$second" "${state:-none}" "${boot:-none}" "${slot:-none}" "${uptime:-none}" \
    >> "$samples"
  if [[ "$boot" == "1" ]]; then
    boot_completed=1
    break
  fi
  sleep 1
done

if (( boot_completed )); then
  if wait_for_wifi_connected; then
    printf 'wifi_wait=pass\n' > "$artifact_dir/wifi_wait_result.txt"
  else
    printf 'wifi_wait=fail\n' > "$artifact_dir/wifi_wait_result.txt"
  fi
else
  printf 'wifi_wait=skipped_boot_not_completed\n' > "$artifact_dir/wifi_wait_result.txt"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'adb_state=%s\n' "$(adb_get_state)"
  printf 'transport_seen_within_%ss=%s\n' "$transport_seconds" "$transport_seen"
  printf 'sys_boot_completed=%s\n' "$(adb_shell_value getprop sys.boot_completed)"
  printf 'slot=%s\n' "$(adb_shell_value getprop ro.boot.slot_suffix)"
  printf 'verifiedbootstate=%s\n' "$(adb_shell_value getprop ro.boot.verifiedbootstate)"
  printf 'uname=%s\n' "$(adb_shell_value uname -a)"
  printf 'uptime=%s\n' "$(adb_shell_value cat /proc/uptime)"
  printf 'wifi_on=%s\n' "$(adb_shell_value settings get global wifi_on)"
} > "$artifact_dir/runtime_keyvals.txt" 2>&1

"${adb_cmd[@]}" shell cmd wifi status > "$artifact_dir/cmd_wifi_status.txt" 2>&1 || true
"${adb_cmd[@]}" shell service check SurfaceFlinger > "$artifact_dir/service_surfaceflinger.txt" 2>&1 || true
"${adb_cmd[@]}" shell service check audio > "$artifact_dir/service_audio.txt" 2>&1 || true
"${adb_cmd[@]}" shell service check android.hardware.wifi.IWifi/default > "$artifact_dir/service_wifi_hal.txt" 2>&1 || true
"${adb_cmd[@]}" shell dumpsys wifi > "$artifact_dir/dumpsys_wifi.txt" 2>&1 || true
"${adb_cmd[@]}" shell 'cat /proc/modules | grep -E "(^qca_cld3|^cfg80211|^cnss|^icnss|^wlan_firmware|^ucsi|^aw882|^wcd938x)"' \
  > "$artifact_dir/proc_modules_focus.txt" 2>&1 || true
"${adb_cmd[@]}" shell 'logcat -d -b all -t 5000 | grep -Ei "cfg80211|rfkill|qca_cld3|wlan|wifi|ucsi|aw882|wcd938x|fatal|crash|ANR"' \
  > "$artifact_dir/logcat_tail_focus.txt" 2>&1 || true

classification="$artifact_dir/classification.txt"
failures=0

{
  if (( transport_seen )); then
    echo "adb_transport_within_${transport_seconds}s=pass"
  else
    echo "adb_transport_within_${transport_seconds}s=fail"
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

  if grep -q '6.1.112' "$artifact_dir/runtime_keyvals.txt"; then
    echo "kernel_6_1_112=pass"
  else
    echo "kernel_6_1_112=fail"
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

  if grep -q 'Service SurfaceFlinger: found' "$artifact_dir/service_surfaceflinger.txt"; then
    echo "surfaceflinger=pass"
  else
    echo "surfaceflinger=fail"
    failures=$((failures + 1))
  fi

  if grep -q 'Service audio: found' "$artifact_dir/service_audio.txt"; then
    echo "audio_service=pass"
  else
    echo "audio_service=fail"
    failures=$((failures + 1))
  fi

  if grep -q 'Service android.hardware.wifi.IWifi/default: found' "$artifact_dir/service_wifi_hal.txt"; then
    echo "wifi_hal=pass"
  else
    echo "wifi_hal=fail"
    failures=$((failures + 1))
  fi

  if grep -q 'cfg80211: Unknown symbol rfkill_' "$artifact_dir/logcat_tail_focus.txt"; then
    echo "rfkill_unknown_symbol_absent=fail"
    failures=$((failures + 1))
  else
    echo "rfkill_unknown_symbol_absent=pass"
  fi

  if grep -Eiq 'FATAL EXCEPTION|Fatal signal|ANR in|tombstoned.*crash' "$artifact_dir/logcat_tail_focus.txt"; then
    echo "focused_crash_absent=fail"
    failures=$((failures + 1))
  else
    echo "focused_crash_absent=pass"
  fi

  printf 'failures=%s\n' "$failures"
  if (( failures == 0 )); then
    echo "classification=source_gki_post_flash_watch_pass"
  else
    echo "classification=source_gki_post_flash_watch_fail"
  fi
} > "$classification"

cat "$classification"
if (( failures != 0 )); then
  exit 1
fi
