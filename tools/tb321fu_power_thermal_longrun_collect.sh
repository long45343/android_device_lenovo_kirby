#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_power_thermal_longrun_collect.sh --artifact-dir DIR [options]

Options:
  --serial SERIAL          Target adb serial. Default: HA2C5K1V.
  --mode MODE              thermal or charging. Default: thermal.
  --watch-seconds N        Requested observation duration. Default: 1800.
  --sample-interval N      Compact sample interval. Default: 30.
  --expected-kernel VALUE  Required kernel release. Default: 6.1.112.
  --dry-run                Print the plan without using adb or writing files.
  -h, --help               Show this help.

Collect a compact post-source-GKI power, thermal, and charging timeline. Full
diagnostic snapshots are taken only at the start and end. The collector never
builds, flashes, reboots, toggles root, clears logcat, changes properties,
launches apps, sends input, modifies userdata/metadata, or touches slot B.
USAGE
}

serial="HA2C5K1V"
artifact_dir=""
mode="thermal"
watch_seconds=1800
sample_interval=30
expected_kernel="6.1.112"
dry_run=0
adb_bin="${ADB:-adb}"

while (($#)); do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --mode)
      mode="${2:?missing value for --mode}"
      shift 2
      ;;
    --watch-seconds)
      watch_seconds="${2:?missing value for --watch-seconds}"
      shift 2
      ;;
    --sample-interval)
      sample_interval="${2:?missing value for --sample-interval}"
      shift 2
      ;;
    --expected-kernel)
      expected_kernel="${2:?missing value for --expected-kernel}"
      shift 2
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      echo "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "${artifact_dir}" ]]; then
  echo "--artifact-dir is required" >&2
  usage >&2
  exit 2
fi

case "${mode}" in
  thermal|charging) ;;
  *)
    echo "--mode must be thermal or charging" >&2
    exit 2
    ;;
esac

for numeric_name in watch_seconds sample_interval; do
  numeric_value="${!numeric_name}"
  if ! [[ "${numeric_value}" =~ ^[1-9][0-9]*$ ]]; then
    echo "${numeric_name} must be a positive integer" >&2
    exit 2
  fi
done

if (( sample_interval > watch_seconds )); then
  echo "sample_interval must not exceed watch_seconds" >&2
  exit 2
fi

if (( dry_run )); then
  cat <<EOF
dry_run=1
serial=${serial}
artifact_dir=${artifact_dir}
mode=${mode}
watch_seconds=${watch_seconds}
sample_interval=${sample_interval}
expected_kernel=${expected_kernel}
device_operation=read_only_adb_when_executed
build=none
flash=none
reboot=none
root_toggle=none
logcat_clear=none
input=none
slot_b_recovery=untouched
EOF
  exit 0
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
full_collector="${script_dir}/tb321fu_collect_thermal_runaway_state.sh"
if [[ ! -x "${full_collector}" ]]; then
  echo "missing executable full snapshot collector: ${full_collector}" >&2
  exit 2
fi
if [[ -e "${artifact_dir}" ]]; then
  echo "artifact directory already exists: ${artifact_dir}" >&2
  exit 2
fi

mkdir -p "${artifact_dir}"
samples_file="${artifact_dir}/samples.tsv"
sample_raw_file="${artifact_dir}/sample_raw.txt"
logcat_file="${artifact_dir}/logcat_since_start.txt"
strict_log_file="${artifact_dir}/strict_failure_markers.txt"
summary_file="${artifact_dir}/summary.env"
hash_file="${artifact_dir}/evidence_sha256.txt"

session_start_epoch="$(date +%s)"
session_start_iso="$(date -Is)"
start_logcat_time="$(${adb_bin} -s "${serial}" shell "date '+%m-%d %H:%M:%S.000'" 2>/dev/null | tr -d '\r' || true)"
logcat_time_source="device"
if ! [[ "${start_logcat_time}" =~ ^[0-9]{2}-[0-9]{2}[[:space:]][0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}$ ]]; then
  start_logcat_time="$(date '+%m-%d %H:%M:%S.000')"
  logcat_time_source="host_fallback"
fi

cat >"${artifact_dir}/session_config.env" <<EOF
timestamp=${session_start_iso}
serial=${serial}
mode=${mode}
watch_seconds=${watch_seconds}
sample_interval=${sample_interval}
expected_kernel=${expected_kernel}
logcat_start_time=${start_logcat_time}
logcat_time_source=${logcat_time_source}
device_operation=read_only_adb
build=none
flash=none
reboot=none
root_toggle=none
logcat_clear=none
input=none
slot_b_recovery=untouched
EOF

printf 'sample_index\thost_epoch\thost_iso\tadb_state\tshell_uid\tboot_completed\tslot\tkernel_release\tboot_id\tuptime_seconds\tthermal_status\tbattery_level\tbattery_status\tbattery_health\tbattery_temp_deci_c\tusb_powered\tac_powered\twireless_powered\tvoltage_mv\tcurrent_now_ua\tcharge_counter_uah\twakefulness\tsurfaceflinger_pid\tcomposer_pid\tsystem_server_pid\n' \
  >"${samples_file}"
: >"${sample_raw_file}"

kv_value() {
  local key="$1"
  local input="$2"
  sed '/^top_processes_begin$/,$d' <<<"${input}" |
    sed -n "s/^${key}=//p" |
    tail -n 1
}

normalize_field() {
  local value="$1"
  value="${value//$'\t'/ }"
  value="${value//$'\r'/}"
  value="${value//$'\n'/ }"
  if [[ -z "${value}" ]]; then
    value="missing"
  fi
  printf '%s' "${value}"
}

append_missing_sample() {
  local index="$1"
  local host_epoch="$2"
  local host_iso="$3"
  local state="$4"
  printf '%s\t%s\t%s\t%s' "${index}" "${host_epoch}" "${host_iso}" "${state}" >>"${samples_file}"
  for _ in {1..21}; do
    printf '\tmissing' >>"${samples_file}"
  done
  printf '\n' >>"${samples_file}"
}

collect_sample() {
  local index="$1"
  local host_epoch host_iso adb_state raw key value
  local fields=()

  host_epoch="$(date +%s)"
  host_iso="$(date -Is)"
  adb_state="$(${adb_bin} -s "${serial}" get-state 2>/dev/null || true)"
  adb_state="$(normalize_field "${adb_state}")"
  if [[ "${adb_state}" != "device" ]]; then
    append_missing_sample "${index}" "${host_epoch}" "${host_iso}" "${adb_state}"
    return 0
  fi

  if ! raw="$(${adb_bin} -s "${serial}" shell '
battery_dump="$(dumpsys battery 2>/dev/null)"
thermal_dump="$(dumpsys thermalservice 2>/dev/null)"
power_dump="$(dumpsys power 2>/dev/null)"
printf "shell_uid=%s\n" "$(id -u 2>/dev/null)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "kernel_release=%s\n" "$(uname -r)"
printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
printf "uptime_seconds=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
printf "thermal_status=%s\n" "$(printf "%s\n" "$thermal_dump" | sed -n "s/.*Thermal Status: *//p" | head -1)"
printf "battery_level=%s\n" "$(printf "%s\n" "$battery_dump" | sed -n "s/  level: //p" | head -1)"
printf "battery_status=%s\n" "$(printf "%s\n" "$battery_dump" | sed -n "s/  status: //p" | head -1)"
printf "battery_health=%s\n" "$(printf "%s\n" "$battery_dump" | sed -n "s/  health: //p" | head -1)"
printf "battery_temp_deci_c=%s\n" "$(printf "%s\n" "$battery_dump" | sed -n "s/  temperature: //p" | head -1)"
printf "usb_powered=%s\n" "$(printf "%s\n" "$battery_dump" | sed -n "s/  USB powered: //p" | head -1)"
printf "ac_powered=%s\n" "$(printf "%s\n" "$battery_dump" | sed -n "s/  AC powered: //p" | head -1)"
printf "wireless_powered=%s\n" "$(printf "%s\n" "$battery_dump" | sed -n "s/  Wireless powered: //p" | head -1)"
printf "voltage_mv=%s\n" "$(printf "%s\n" "$battery_dump" | sed -n "s/  voltage: //p" | head -1)"
printf "current_now_ua=%s\n" "$(cat /sys/class/power_supply/battery/current_now 2>/dev/null)"
printf "charge_counter_uah=%s\n" "$(cat /sys/class/power_supply/battery/charge_counter 2>/dev/null)"
printf "wakefulness=%s\n" "$(printf "%s\n" "$power_dump" | sed -n "s/.*mWakefulness=//p" | head -1)"
printf "surfaceflinger_pid=%s\n" "$(pidof surfaceflinger 2>/dev/null)"
printf "composer_pid=%s\n" "$(pidof vendor.qti.hardware.display.composer-service 2>/dev/null)"
printf "system_server_pid=%s\n" "$(pidof system_server 2>/dev/null)"
printf "top_processes_begin\n"
top -b -n 2 -d 1 -o %CPU,PID,%MEM,ARGS -s 1 -m 8 2>/dev/null || true
printf "top_processes_end\n"
printf "cpuinfo_begin\n"
dumpsys cpuinfo 2>/dev/null | head -40 || true
printf "cpuinfo_end\n"
' 2>/dev/null | tr -d '\r')"; then
    append_missing_sample "${index}" "${host_epoch}" "${host_iso}" "shell_failed"
    return 0
  fi

  {
    printf '## sample=%s host_iso=%s\n' "${index}" "${host_iso}"
    printf '%s\n\n' "${raw}"
  } >>"${sample_raw_file}"

  for key in \
    shell_uid boot_completed slot kernel_release boot_id uptime_seconds \
    thermal_status battery_level battery_status battery_health \
    battery_temp_deci_c usb_powered ac_powered wireless_powered voltage_mv \
    current_now_ua charge_counter_uah wakefulness surfaceflinger_pid \
    composer_pid system_server_pid; do
    value="$(kv_value "${key}" "${raw}")"
    fields+=("$(normalize_field "${value}")")
  done

  printf '%s\t%s\t%s\t%s' "${index}" "${host_epoch}" "${host_iso}" "${adb_state}" >>"${samples_file}"
  for value in "${fields[@]}"; do
    printf '\t%s' "${value}" >>"${samples_file}"
  done
  printf '\n' >>"${samples_file}"
}

"${full_collector}" "${serial}" "${artifact_dir}/start_full" 0 \
  >"${artifact_dir}/start_full.stdout" 2>"${artifact_dir}/start_full.stderr" || true

watch_start_epoch="$(date +%s)"
watch_start_iso="$(date -Is)"
sample_index=0
collect_sample "${sample_index}"
target_end_epoch=$((watch_start_epoch + watch_seconds))
while (( $(date +%s) < target_end_epoch )); do
  now_epoch="$(date +%s)"
  remaining=$((target_end_epoch - now_epoch))
  sleep_for="${sample_interval}"
  if (( remaining < sleep_for )); then
    sleep_for="${remaining}"
  fi
  if (( sleep_for > 0 )); then
    sleep "${sleep_for}"
  fi
  sample_index=$((sample_index + 1))
  collect_sample "${sample_index}"
done
watch_end_epoch="$(date +%s)"
watch_end_iso="$(date -Is)"
actual_duration_seconds=$((watch_end_epoch - watch_start_epoch))

"${full_collector}" "${serial}" "${artifact_dir}/end_full" 0 \
  >"${artifact_dir}/end_full.stdout" 2>"${artifact_dir}/end_full.stderr" || true

session_end_epoch="$(date +%s)"
session_end_iso="$(date -Is)"
session_duration_seconds=$((session_end_epoch - session_start_epoch))

{
  printf '# collection_start=%s\n' "${session_start_iso}"
  "${adb_bin}" -s "${serial}" logcat -d -v threadtime -b main,system,events,kernel,crash -T "${start_logcat_time}" 2>&1 || true
} >"${logcat_file}"

strict_regex='Watchdog.*(KILLING SYSTEM PROCESS|killing system process)|Fatal signal.*(surfaceflinger|composer|system_server)|Kernel panic|kernel panic|THERMAL_SHUTDOWN|thermal_shutdown|thermal.*(critical|emergency).*shutdown|sys.powerctl=.*reboot|ShutdownThread.*reboot|am_crash.*(surfaceflinger|composer|system_server)|surfaceflinger.*(SIGABRT|fatal)|composer-service.*(SIGABRT|fatal)'
grep -Eina "${strict_regex}" "${logcat_file}" >"${strict_log_file}" || true
strict_failure_marker_count="$(wc -l <"${strict_log_file}" | tr -d ' ')"

timeline_summary="$(awk -F '\t' -v expected_kernel="${expected_kernel}" -v mode="${mode}" '
  NR == 1 { next }
  {
    total++
    if ($4 != "device") {
      adb_loss++
      next
    }
    good++
    if (!first_seen) {
      first_seen=1
      first_boot_id=$9
      first_sf=$23
      first_composer=$24
      first_ss=$25
      initial_level=$12
      initial_temp=$15
      initial_uptime=$10
      initial_host_epoch=$2
    }
    final_level=$12
    final_temp=$15
    final_uptime=$10
    final_host_epoch=$2
    final_boot_id=$9
    final_sf=$23
    final_composer=$24
    final_ss=$25
    if ($5 != "2000") uid_fail++
    if ($6 != "1") boot_fail++
    if ($7 != "_a") slot_fail++
    if ($8 != expected_kernel) kernel_fail++
    if ($9 != first_boot_id) boot_id_fail++
    if ($23 != first_sf) sf_fail++
    if ($24 != first_composer) composer_fail++
    if ($25 != first_ss) ss_fail++
    if ($11 ~ /^[0-9]+$/) {
      if (!thermal_seen || $11 > thermal_max) thermal_max=$11
      thermal_seen=1
      if ($11 >= 3) severe_thermal++
      else if ($11 > 0) thermal_warning++
    } else {
      thermal_missing++
    }
    if ($15 ~ /^-?[0-9]+$/) {
      if (!temp_seen || $15 < temp_min) temp_min=$15
      if (!temp_seen || $15 > temp_max) temp_max=$15
      temp_seen=1
      if ($15 >= 500) critical_battery_temp++
      else if ($15 >= 450) high_battery_temp++
    }
    if ($12 !~ /^[0-9]+$/ || $12 < 0 || $12 > 100) battery_level_fail++
    if ($14 != "2") battery_health_fail++
    powered=($16 == "true" || $17 == "true" || $18 == "true")
    if (mode == "charging" && !powered) power_source_fail++
    if (mode == "charging" && $13 != "2" && $13 != "5") {
      if ($13 == "4" && $12 ~ /^[0-9]+$/ && $12 >= 95 && powered) full_charge_hold++
      else charge_status_fail++
    }
  }
  END {
    if (initial_level ~ /^[0-9]+$/ && final_level ~ /^[0-9]+$/) delta=final_level-initial_level
    else delta="missing"
    if (initial_host_epoch ~ /^[0-9]+$/ && final_host_epoch ~ /^[0-9]+$/) sample_span=final_host_epoch-initial_host_epoch
    else sample_span="missing"
    printf "sample_count=%d\n", total+0
    printf "successful_sample_count=%d\n", good+0
    printf "adb_loss_sample_count=%d\n", adb_loss+0
    printf "shell_uid_failure_count=%d\n", uid_fail+0
    printf "boot_completed_failure_count=%d\n", boot_fail+0
    printf "slot_failure_count=%d\n", slot_fail+0
    printf "kernel_failure_count=%d\n", kernel_fail+0
    printf "boot_id_change_count=%d\n", boot_id_fail+0
    printf "surfaceflinger_pid_change_count=%d\n", sf_fail+0
    printf "composer_pid_change_count=%d\n", composer_fail+0
    printf "system_server_pid_change_count=%d\n", ss_fail+0
    printf "thermal_status_max=%s\n", thermal_seen ? thermal_max : "missing"
    printf "thermal_warning_sample_count=%d\n", thermal_warning+0
    printf "severe_thermal_sample_count=%d\n", severe_thermal+0
    printf "thermal_missing_sample_count=%d\n", thermal_missing+0
    printf "battery_temp_min_deci_c=%s\n", temp_seen ? temp_min : "missing"
    printf "battery_temp_max_deci_c=%s\n", temp_seen ? temp_max : "missing"
    printf "high_battery_temp_sample_count=%d\n", high_battery_temp+0
    printf "critical_battery_temp_sample_count=%d\n", critical_battery_temp+0
    printf "battery_level_failure_count=%d\n", battery_level_fail+0
    printf "battery_health_failure_count=%d\n", battery_health_fail+0
    printf "initial_battery_level=%s\n", first_seen ? initial_level : "missing"
    printf "final_battery_level=%s\n", first_seen ? final_level : "missing"
    printf "battery_delta_percent=%s\n", delta
    printf "sample_span_seconds=%s\n", sample_span
    printf "charging_power_source_failure_count=%d\n", power_source_fail+0
    printf "charging_status_failure_count=%d\n", charge_status_fail+0
    printf "full_charge_hold_sample_count=%d\n", full_charge_hold+0
    printf "initial_boot_id=%s\n", first_boot_id ? first_boot_id : "missing"
    printf "final_boot_id=%s\n", final_boot_id ? final_boot_id : "missing"
    printf "initial_surfaceflinger_pid=%s\n", first_sf ? first_sf : "missing"
    printf "final_surfaceflinger_pid=%s\n", final_sf ? final_sf : "missing"
    printf "initial_composer_pid=%s\n", first_composer ? first_composer : "missing"
    printf "final_composer_pid=%s\n", final_composer ? final_composer : "missing"
    printf "initial_system_server_pid=%s\n", first_ss ? first_ss : "missing"
    printf "final_system_server_pid=%s\n", final_ss ? final_ss : "missing"
    printf "initial_uptime_seconds=%s\n", initial_uptime ? initial_uptime : "missing"
    printf "final_uptime_seconds=%s\n", final_uptime ? final_uptime : "missing"
  }
' "${samples_file}")"

summary_value() {
  local key="$1"
  sed -n "s/^${key}=//p" <<<"${timeline_summary}" | tail -n 1
}

summary_count() {
  local value
  value="$(summary_value "$1")"
  if ! [[ "${value}" =~ ^[0-9]+$ ]]; then
    value=0
  fi
  printf '%s' "${value}"
}

successful_sample_count="$(summary_count successful_sample_count)"
adb_loss_sample_count="$(summary_count adb_loss_sample_count)"
shell_uid_failure_count="$(summary_count shell_uid_failure_count)"
boot_completed_failure_count="$(summary_count boot_completed_failure_count)"
slot_failure_count="$(summary_count slot_failure_count)"
kernel_failure_count="$(summary_count kernel_failure_count)"
boot_id_change_count="$(summary_count boot_id_change_count)"
sf_pid_change_count="$(summary_count surfaceflinger_pid_change_count)"
composer_pid_change_count="$(summary_count composer_pid_change_count)"
ss_pid_change_count="$(summary_count system_server_pid_change_count)"
severe_thermal_sample_count="$(summary_count severe_thermal_sample_count)"
thermal_missing_sample_count="$(summary_count thermal_missing_sample_count)"
critical_battery_temp_sample_count="$(summary_count critical_battery_temp_sample_count)"
battery_level_failure_count="$(summary_count battery_level_failure_count)"
battery_health_failure_count="$(summary_count battery_health_failure_count)"
charging_power_source_failure_count="$(summary_count charging_power_source_failure_count)"
charging_status_failure_count="$(summary_count charging_status_failure_count)"
battery_delta_percent="$(summary_value battery_delta_percent)"
sample_span_seconds="$(summary_value sample_span_seconds)"

failure_reasons=()
(( successful_sample_count >= 2 )) || failure_reasons+=(insufficient_successful_samples)
(( actual_duration_seconds >= watch_seconds )) || failure_reasons+=(requested_duration_not_met)
if [[ "${sample_span_seconds}" == "missing" ]] || (( sample_span_seconds < watch_seconds )); then
  failure_reasons+=(sample_span_too_short)
fi
(( adb_loss_sample_count == 0 )) || failure_reasons+=(adb_loss)
(( shell_uid_failure_count == 0 )) || failure_reasons+=(root_or_uid_change)
(( boot_completed_failure_count == 0 )) || failure_reasons+=(boot_not_completed)
(( slot_failure_count == 0 )) || failure_reasons+=(slot_change)
(( kernel_failure_count == 0 )) || failure_reasons+=(kernel_mismatch)
(( boot_id_change_count == 0 )) || failure_reasons+=(unexpected_reboot)
(( sf_pid_change_count == 0 )) || failure_reasons+=(surfaceflinger_restart)
(( composer_pid_change_count == 0 )) || failure_reasons+=(composer_restart)
(( ss_pid_change_count == 0 )) || failure_reasons+=(system_server_restart)
(( severe_thermal_sample_count == 0 )) || failure_reasons+=(severe_thermal_status)
(( thermal_missing_sample_count == 0 )) || failure_reasons+=(missing_thermal_status)
(( critical_battery_temp_sample_count == 0 )) || failure_reasons+=(critical_battery_temperature)
(( battery_level_failure_count == 0 )) || failure_reasons+=(invalid_battery_level)
(( battery_health_failure_count == 0 )) || failure_reasons+=(battery_health_not_good)
(( strict_failure_marker_count == 0 )) || failure_reasons+=(strict_log_failure_marker)
if [[ "${mode}" == "charging" ]]; then
  (( charging_power_source_failure_count == 0 )) || failure_reasons+=(charging_power_source_lost)
  (( charging_status_failure_count == 0 )) || failure_reasons+=(charging_status_invalid)
  if [[ "${battery_delta_percent}" == "missing" ]] || (( battery_delta_percent < 0 )); then
    failure_reasons+=(charging_battery_declined)
  fi
fi

classification="power_thermal_longrun_pass"
exit_code=0
if ((${#failure_reasons[@]})); then
  classification="power_thermal_longrun_fail"
  exit_code=10
fi
failure_reason_csv="none"
if ((${#failure_reasons[@]})); then
  failure_reason_csv="$(IFS=,; printf '%s' "${failure_reasons[*]}")"
fi

{
  printf 'timestamp=%s\n' "${session_end_iso}"
  printf 'classification=%s\n' "${classification}"
  printf 'exit_code=%s\n' "${exit_code}"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'mode=%s\n' "${mode}"
  printf 'requested_duration_seconds=%s\n' "${watch_seconds}"
  printf 'actual_duration_seconds=%s\n' "${actual_duration_seconds}"
  printf 'session_duration_seconds=%s\n' "${session_duration_seconds}"
  printf 'sample_interval_seconds=%s\n' "${sample_interval}"
  printf 'session_start_host_iso=%s\n' "${session_start_iso}"
  printf 'logcat_start_time=%s\n' "${start_logcat_time}"
  printf 'logcat_time_source=%s\n' "${logcat_time_source}"
  printf 'watch_start_host_iso=%s\n' "${watch_start_iso}"
  printf 'watch_end_host_iso=%s\n' "${watch_end_iso}"
  printf 'session_end_host_iso=%s\n' "${session_end_iso}"
  printf '%s\n' "${timeline_summary}"
  printf 'strict_failure_marker_count=%s\n' "${strict_failure_marker_count}"
  printf 'failure_reasons=%s\n' "${failure_reason_csv}"
  printf 'samples=%s\n' "${samples_file}"
  printf 'sample_raw=%s\n' "${sample_raw_file}"
  printf 'logcat_since_start=%s\n' "${logcat_file}"
  printf 'strict_failure_markers=%s\n' "${strict_log_file}"
  printf 'start_full_snapshot=%s\n' "${artifact_dir}/start_full"
  printf 'end_full_snapshot=%s\n' "${artifact_dir}/end_full"
  printf 'device_operation=read_only_adb\n'
  printf 'build=none\nflash=none\nreboot=none\nroot_toggle=none\nlogcat_clear=none\ninput=none\nslot_b_recovery=untouched\n'
} >"${summary_file}"

(
  cd "${artifact_dir}"
  find . -type f ! -name "$(basename "${hash_file}")" -print0 |
    sort -z |
    while IFS= read -r -d '' file; do
      sha256sum "${file}"
    done
) >"${hash_file}"

cat "${summary_file}"
exit "${exit_code}"
