#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
cycles=3
artifact_dir=""
dry_run=0
wait_seconds=180
wifi_wait_seconds=30

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_reboot_soak.sh [options]

Options:
  --serial SERIAL        Target adb serial. Default: HA2C5K1V or TB321FU_SERIAL.
  --cycles N            Number of normal reboot cycles. Default: 3.
  --wait-seconds N      Boot-completed wait per cycle. Default: 180.
  --wifi-wait-seconds N Wait for Wi-Fi connected after boot_completed before
                        classification. Default: 30.
  --artifact-dir DIR    Output artifact directory.
  --dry-run             Print the planned run without touching the device.
  -h, --help            Show this help.

This tool performs normal Android reboots through scoped adb and collects a
source-GKI runtime sanity summary after each cycle. It does not use adb root,
fastboot, flash partitions, change properties, clear logcat, wipe data, or
modify metadata.
EOF
}

while (($#)); do
  case "$1" in
    --serial)
      serial="$2"
      shift 2
      ;;
    --cycles)
      cycles="$2"
      shift 2
      ;;
    --wait-seconds)
      wait_seconds="$2"
      shift 2
      ;;
    --wifi-wait-seconds)
      wifi_wait_seconds="$2"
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

if ! [[ "$cycles" =~ ^[0-9]+$ ]] || (( cycles < 1 )); then
  echo "--cycles must be a positive integer" >&2
  exit 2
fi

if ! [[ "$wait_seconds" =~ ^[0-9]+$ ]] || (( wait_seconds < 30 )); then
  echo "--wait-seconds must be an integer >= 30" >&2
  exit 2
fi

if ! [[ "$wifi_wait_seconds" =~ ^[0-9]+$ ]]; then
  echo "--wifi-wait-seconds must be a non-negative integer" >&2
  exit 2
fi

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/source_gki_reboot_soak_$(date +%Y%m%d_%H%M%S)"
fi

adb_cmd=(adb -s "$serial")

kv_get() {
  local key="$1"
  local path="$2"
  awk -F= -v key="$key" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' "$path" 2>/dev/null || true
}

adb_get_state() {
  "${adb_cmd[@]}" get-state 2>/dev/null || true
}

adb_shell_value() {
  "${adb_cmd[@]}" shell "$@" 2>/dev/null | tr -d '\r' || true
}

wait_for_boot_completed() {
  local out_dir="$1"
  local sample_file="$out_dir/boot_wait_samples.txt"
  : > "$sample_file"
  for second in $(seq 0 "$wait_seconds"); do
    local state boot slot uptime
    state="$(adb_get_state)"
    boot=""
    slot=""
    uptime=""
    if [[ "$state" == "device" ]]; then
      boot="$(adb_shell_value getprop sys.boot_completed)"
      slot="$(adb_shell_value getprop ro.boot.slot_suffix)"
      uptime="$(adb_shell_value cat /proc/uptime)"
    fi
    printf 'sample=%s state=%s boot=%s slot=%s uptime=%s\n' \
      "$second" "${state:-none}" "${boot:-none}" "${slot:-none}" "${uptime:-none}" \
      >> "$sample_file"
    if [[ "$boot" == "1" ]]; then
      return 0
    fi
    sleep 1
  done
  return 1
}

wait_for_wifi_connected() {
  local out_dir="$1"
  local sample_file="$out_dir/wifi_wait_samples.txt"
  mkdir -p "$out_dir"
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

collect_runtime() {
  local out_dir="$1"
  mkdir -p "$out_dir"

  {
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'serial=%s\n' "$serial"
    printf 'adb_state=%s\n' "$(adb_get_state)"
    printf 'sys_boot_completed=%s\n' "$(adb_shell_value getprop sys.boot_completed)"
    printf 'slot=%s\n' "$(adb_shell_value getprop ro.boot.slot_suffix)"
    printf 'verifiedbootstate=%s\n' "$(adb_shell_value getprop ro.boot.verifiedbootstate)"
    printf 'uname=%s\n' "$(adb_shell_value uname -a)"
    printf 'uptime=%s\n' "$(adb_shell_value cat /proc/uptime)"
    printf 'wifi_on=%s\n' "$(adb_shell_value settings get global wifi_on)"
    printf 'wlan_driver_status=%s\n' "$(adb_shell_value getprop wlan.driver.status)"
    printf 'wifi_active_interface=%s\n' "$(adb_shell_value getprop wifi.active.interface)"
  } > "$out_dir/runtime_keyvals.txt" 2>&1

  "${adb_cmd[@]}" shell cmd wifi status > "$out_dir/cmd_wifi_status.txt" 2>&1 || true
  "${adb_cmd[@]}" shell service check SurfaceFlinger > "$out_dir/service_surfaceflinger.txt" 2>&1 || true
  "${adb_cmd[@]}" shell service check audio > "$out_dir/service_audio.txt" 2>&1 || true
  "${adb_cmd[@]}" shell service check android.hardware.wifi.IWifi/default > "$out_dir/service_wifi_hal.txt" 2>&1 || true
  "${adb_cmd[@]}" shell dumpsys wifi > "$out_dir/dumpsys_wifi.txt" 2>&1 || true
  "${adb_cmd[@]}" shell logcat -d -b all -t 5000 > "$out_dir/logcat_tail_all.txt" 2>&1 || true
  "${adb_cmd[@]}" shell 'cat /proc/modules | grep -E "(^qca_cld3|^cfg80211|^cnss|^icnss|^wlan_firmware|^ucsi|^aw882|^wcd938x|^snd_usb)"' \
    > "$out_dir/proc_modules_focus.txt" 2>&1 || true
}

classify_runtime() {
  local out_dir="$1"
  local classification="$out_dir/classification.txt"
  local failures=0
  local keyvals="$out_dir/runtime_keyvals.txt"

  {
    if [[ "$(kv_get adb_state "$keyvals")" == "device" ]]; then
      echo "adb_state=pass"
    else
      echo "adb_state=fail"
      failures=$((failures + 1))
    fi

    if [[ "$(kv_get sys_boot_completed "$keyvals")" == "1" ]]; then
      echo "boot_completed=pass"
    else
      echo "boot_completed=fail"
      failures=$((failures + 1))
    fi

    if [[ "$(kv_get slot "$keyvals")" == "_a" ]]; then
      echo "slot_a=pass"
    else
      echo "slot_a=fail"
      failures=$((failures + 1))
    fi

    if grep -q 'Wifi is enabled' "$out_dir/cmd_wifi_status.txt" && \
       grep -q 'Wifi is connected' "$out_dir/cmd_wifi_status.txt"; then
      echo "wifi_connected=pass"
    else
      echo "wifi_connected=fail"
      failures=$((failures + 1))
    fi

    if grep -q '^qca_cld3_kiwi_v2 ' "$out_dir/proc_modules_focus.txt"; then
      echo "qca_cld3_kiwi_v2=pass"
    else
      echo "qca_cld3_kiwi_v2=fail"
      failures=$((failures + 1))
    fi

    if grep -q '^cfg80211 ' "$out_dir/proc_modules_focus.txt"; then
      echo "cfg80211=pass"
    else
      echo "cfg80211=fail"
      failures=$((failures + 1))
    fi

    if grep -q 'Service SurfaceFlinger: found' "$out_dir/service_surfaceflinger.txt"; then
      echo "surfaceflinger=pass"
    else
      echo "surfaceflinger=fail"
      failures=$((failures + 1))
    fi

    if grep -q 'Service audio: found' "$out_dir/service_audio.txt"; then
      echo "audio_service=pass"
    else
      echo "audio_service=fail"
      failures=$((failures + 1))
    fi

    if grep -q 'Service android.hardware.wifi.IWifi/default: found' "$out_dir/service_wifi_hal.txt"; then
      echo "wifi_hal_service=pass"
    else
      echo "wifi_hal_service=fail"
      failures=$((failures + 1))
    fi

    if grep -q 'Current wifi mode: EnabledState' "$out_dir/dumpsys_wifi.txt"; then
      echo "wifi_mode_enabled=pass"
    else
      echo "wifi_mode_enabled=fail"
      failures=$((failures + 1))
    fi

    if grep -q 'cfg80211: Unknown symbol rfkill_' "$out_dir/logcat_tail_all.txt" "$out_dir/dumpsys_wifi.txt" 2>/dev/null; then
      echo "rfkill_unknown_symbol_absent=fail"
      failures=$((failures + 1))
    else
      echo "rfkill_unknown_symbol_absent=pass"
    fi

    printf 'failures=%s\n' "$failures"
  } > "$classification"

  return "$failures"
}

if (( dry_run )); then
  cat <<EOF
dry_run=1
serial=$serial
cycles=$cycles
wait_seconds=$wait_seconds
wifi_wait_seconds=$wifi_wait_seconds
artifact_dir=$artifact_dir
planned_actions=collect_runtime,reboot,wait_boot_completed,classify_per_cycle
device_mutation=normal_reboot_only_when_not_dry_run
EOF
  exit 0
fi

mkdir -p "$artifact_dir"

{
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'serial=%s\n' "$serial"
  printf 'cycles=%s\n' "$cycles"
  printf 'wait_seconds=%s\n' "$wait_seconds"
  printf 'wifi_wait_seconds=%s\n' "$wifi_wait_seconds"
  printf 'start=%s\n' "$(date -Is)"
} > "$artifact_dir/run_config.txt"

overall_failures=0

if wait_for_wifi_connected "$artifact_dir/baseline"; then
  printf 'wifi_wait=pass\n' > "$artifact_dir/baseline/wifi_wait_result.txt"
else
  printf 'wifi_wait=fail\n' > "$artifact_dir/baseline/wifi_wait_result.txt"
fi
collect_runtime "$artifact_dir/baseline"
if ! classify_runtime "$artifact_dir/baseline"; then
  overall_failures=$((overall_failures + 1))
fi

for cycle in $(seq 1 "$cycles"); do
  cycle_dir="$artifact_dir/cycle_${cycle}"
  mkdir -p "$cycle_dir"
  {
    printf 'cycle=%s\n' "$cycle"
    printf 'reboot_start=%s\n' "$(date -Is)"
    "${adb_cmd[@]}" reboot
    printf 'reboot_command_returned=%s\n' "$(date -Is)"
  } > "$cycle_dir/reboot_command.txt" 2>&1 || true

  if wait_for_boot_completed "$cycle_dir"; then
    printf 'boot_wait=pass\n' > "$cycle_dir/boot_wait_result.txt"
  else
    printf 'boot_wait=fail\n' > "$cycle_dir/boot_wait_result.txt"
    overall_failures=$((overall_failures + 1))
  fi

  if wait_for_wifi_connected "$cycle_dir"; then
    printf 'wifi_wait=pass\n' > "$cycle_dir/wifi_wait_result.txt"
  else
    printf 'wifi_wait=fail\n' > "$cycle_dir/wifi_wait_result.txt"
  fi
  collect_runtime "$cycle_dir/runtime"
  if ! classify_runtime "$cycle_dir/runtime"; then
    overall_failures=$((overall_failures + 1))
  fi
done

{
  printf 'end=%s\n' "$(date -Is)"
  printf 'overall_failures=%s\n' "$overall_failures"
  if (( overall_failures == 0 )); then
    printf 'classification=source_gki_reboot_soak_pass\n'
  else
    printf 'classification=source_gki_reboot_soak_fail\n'
  fi
} > "$artifact_dir/summary.txt"

cat "$artifact_dir/summary.txt"

if (( overall_failures != 0 )); then
  exit 1
fi
