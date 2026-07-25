#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_wifi_ipv6_ndp_soak.sh --output-dir DIR [options]

Options:
  --serial SERIAL         Target ADB serial (default: HA2C5K1V).
  --duration-seconds N    Required observation window (default: 86400).
  --sample-seconds N      Interval between samples (default: 300).
  --sample-timeout N      Maximum seconds per collector run (default: 60).
  --ping-count N          ICMPv6 burst size per sample (default: 3).
  --require-screen-off    Require every sampled display state to be noninteractive.
  --output-dir DIR        Host artifact directory (required).
  -h, --help              Show this help.

Read-only long-duration Wi-Fi IPv6/NDP recurrence gate. It never reconnects
Wi-Fi, changes routes/settings, requests root, turns the display on or off,
reboots, flashes, sideloads, or performs physical operations. Each sample runs
the existing recurrence collector and requires a positive device IPv6 path,
host-to-device IPv6 path, and stable boot identity.

The screen-off state is sampled during each ADB probe. ADB briefly wakes the
CPU, so this is a screen-off reachability monitor, not proof that the device
remained continuously suspended between samples.
EOF
}

serial="HA2C5K1V"
duration_seconds=86400
sample_seconds=300
sample_timeout=60
ping_count=3
require_screen_off="no"
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial) serial="${2:?missing --serial value}"; shift 2 ;;
    --duration-seconds) duration_seconds="${2:?missing --duration-seconds value}"; shift 2 ;;
    --sample-seconds) sample_seconds="${2:?missing --sample-seconds value}"; shift 2 ;;
    --sample-timeout) sample_timeout="${2:?missing --sample-timeout value}"; shift 2 ;;
    --ping-count) ping_count="${2:?missing --ping-count value}"; shift 2 ;;
    --require-screen-off) require_screen_off="yes"; shift ;;
    --output-dir) output_dir="${2:?missing --output-dir value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$output_dir" ]]; then
  echo "--output-dir is required" >&2
  exit 2
fi
for numeric_value in "$duration_seconds" "$sample_seconds" "$sample_timeout" "$ping_count"; do
  if [[ ! "$numeric_value" =~ ^[1-9][0-9]*$ ]]; then
    echo "duration, sample interval, and timeout must be positive integers" >&2
    exit 2
  fi
done

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
collector="$script_dir/tb321fu_wifi_ipv6_ndp_recurrence_collect.sh"
if [[ ! -x "$collector" ]]; then
  echo "collector is missing or not executable: $collector" >&2
  exit 2
fi

mkdir -p "$output_dir"
adb=(/usr/bin/adb -s "$serial")
started_epoch="$(date +%s)"
started_at="$(date --iso-8601=seconds)"
baseline_boot_id="$("${adb[@]}" shell 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r' || true)"
baseline_slot="$("${adb[@]}" shell 'getprop ro.boot.slot_suffix' 2>/dev/null | tr -d '\r' || true)"
baseline_boot_completed="$("${adb[@]}" shell 'getprop sys.boot_completed' 2>/dev/null | tr -d '\r' || true)"

failure_reasons=()
positive_samples=0
failed_samples=0
inconclusive_samples=0
screen_off_samples=0
screen_on_samples=0
sample_count=0
completed="no"

if [[ -z "$baseline_boot_id" ]]; then
  failure_reasons+=("baseline_boot_id_missing")
fi
if [[ "$baseline_slot" != "_a" ]]; then
  failure_reasons+=("baseline_slot_not_a")
fi
if [[ "$baseline_boot_completed" != "1" ]]; then
  failure_reasons+=("baseline_boot_completed_not_1")
fi

printf 'sample|elapsed_s|collector_rc|classification|device_ping6|device_curl6|host_ipv6|host_ping6_tb|host_neighbor|boot_id|boot_completed|slot|interactive|wakefulness|deviceidle_deep|deviceidle_light\n' \
  > "$output_dir/timeline.psv"
{
  printf 'status=running\n'
  printf 'serial=%s\n' "$serial"
  printf 'started_at=%s\n' "$started_at"
  printf 'started_epoch=%s\n' "$started_epoch"
  printf 'duration_seconds=%s\n' "$duration_seconds"
  printf 'sample_seconds=%s\n' "$sample_seconds"
  printf 'sample_timeout=%s\n' "$sample_timeout"
  printf 'ping_count=%s\n' "$ping_count"
  printf 'require_screen_off=%s\n' "$require_screen_off"
  printf 'baseline_boot_id=%s\n' "${baseline_boot_id:-missing}"
  printf 'baseline_slot=%s\n' "${baseline_slot:-missing}"
  printf 'baseline_boot_completed=%s\n' "${baseline_boot_completed:-missing}"
  printf 'device_mutation=none\n'
  printf 'physical_operations=none\n'
} > "$output_dir/RUNNING.env"

read_key() {
  local key="$1"
  local file="$2"
  awk -F= -v wanted="$key" '$1 == wanted { sub(/^[^=]*=/, ""); print; exit }' "$file" 2>/dev/null || true
}

write_summary() {
  local status="$1"
  local classification="$2"
  local ended_epoch elapsed_seconds failure_count failure_csv
  ended_epoch="$(date +%s)"
  elapsed_seconds=$((ended_epoch - started_epoch))
  failure_count="${#failure_reasons[@]}"
  failure_csv="none"
  if (( failure_count > 0 )); then
    failure_csv="$(IFS=,; printf '%s' "${failure_reasons[*]}")"
  fi
  {
    printf 'status=%s\n' "$status"
    printf 'classification=%s\n' "$classification"
    printf 'serial=%s\n' "$serial"
    printf 'started_at=%s\n' "$started_at"
    printf 'started_epoch=%s\n' "$started_epoch"
    printf 'ended_at=%s\n' "$(date --iso-8601=seconds)"
    printf 'ended_epoch=%s\n' "$ended_epoch"
    printf 'elapsed_seconds=%s\n' "$elapsed_seconds"
    printf 'required_duration_seconds=%s\n' "$duration_seconds"
    printf 'sample_seconds=%s\n' "$sample_seconds"
    printf 'sample_timeout=%s\n' "$sample_timeout"
    printf 'ping_count=%s\n' "$ping_count"
    printf 'require_screen_off=%s\n' "$require_screen_off"
    printf 'sample_count=%s\n' "$sample_count"
    printf 'positive_samples=%s\n' "$positive_samples"
    printf 'failed_samples=%s\n' "$failed_samples"
    printf 'inconclusive_samples=%s\n' "$inconclusive_samples"
    printf 'screen_off_samples=%s\n' "$screen_off_samples"
    printf 'screen_on_samples=%s\n' "$screen_on_samples"
    printf 'baseline_boot_id=%s\n' "${baseline_boot_id:-missing}"
    printf 'baseline_slot=%s\n' "${baseline_slot:-missing}"
    printf 'baseline_boot_completed=%s\n' "${baseline_boot_completed:-missing}"
    printf 'failure_count=%s\n' "$failure_count"
    printf 'failure_reasons=%s\n' "$failure_csv"
    printf 'device_mutation=none\n'
    printf 'physical_operations=none\n'
  } > "$output_dir/summary.env"
  if [[ -f "$output_dir/RUNNING.env" ]]; then
    mv "$output_dir/RUNNING.env" "$output_dir/RUN_FINISHED.env"
  fi
}

handle_interruption() {
  if [[ "$completed" != "yes" ]]; then
    failure_reasons+=("monitor_interrupted")
    write_summary "interrupted" "wifi_ipv6_ndp_soak_interrupted"
  fi
  exit 130
}
trap handle_interruption HUP INT TERM

while true; do
  now_epoch="$(date +%s)"
  elapsed_seconds=$((now_epoch - started_epoch))
  sample_dir="$output_dir/sample_$(printf '%05d' "$sample_count")"
  collector_rc=0
  timeout "${sample_timeout}s" "$collector" \
    --serial "$serial" \
    --output-dir "$sample_dir" \
    --ping-count "$ping_count" \
    --timeout-seconds 8 \
    > "$output_dir/sample_$(printf '%05d' "$sample_count").console.txt" 2>&1 || \
    collector_rc=$?

  summary_file="$sample_dir/summary.env"
  classification="$(read_key classification "$summary_file")"
  device_ping6="$(read_key device_ping6_status "$summary_file")"
  device_curl6="$(read_key device_curl6_status "$summary_file")"
  host_ipv6="$(read_key host_ipv6_status "$summary_file")"
  host_ping6_tb="$(read_key host_ping6_tb_status "$summary_file")"
  host_neighbor="$(read_key host_neighbor_state "$summary_file")"
  sample_boot_id="$(read_key device_boot_id "$summary_file")"
  sample_boot_completed="$(read_key device_boot_completed "$summary_file")"
  sample_slot="$(read_key device_slot "$summary_file")"
  sample_interactive="$(read_key device_power_interactive "$summary_file")"
  sample_wakefulness="$(read_key device_power_wakefulness "$summary_file")"
  sample_deviceidle_deep="$(read_key deviceidle_deep "$summary_file")"
  sample_deviceidle_light="$(read_key deviceidle_light "$summary_file")"

  # Older collector summaries do not carry boot_id, so read it separately while
  # retaining the same explicitly scoped target.
  if [[ -z "$sample_boot_id" ]]; then
    sample_boot_id="$("${adb[@]}" shell 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r' || true)"
  fi

  sample_failed="no"
  sample_inconclusive="no"
  if [[ "$collector_rc" != "0" ]]; then
    failure_reasons+=("sample_${sample_count}_collector_rc_${collector_rc}")
    sample_failed="yes"
  fi
  case "$classification" in
    wifi_ipv6_ndp_positive)
      ;;
    wifi_ipv6_ndp_host_ipv6_unavailable)
      sample_inconclusive="yes"
      ;;
    *)
      failure_reasons+=("sample_${sample_count}_classification_${classification:-missing}")
      sample_failed="yes"
      ;;
  esac
  if [[ "$sample_boot_id" != "$baseline_boot_id" ]]; then
    failure_reasons+=("sample_${sample_count}_boot_id_changed")
    sample_failed="yes"
  fi
  if [[ "$sample_boot_completed" != "1" ]]; then
    failure_reasons+=("sample_${sample_count}_boot_completed_not_1")
    sample_failed="yes"
  fi
  if [[ "$sample_slot" != "_a" ]]; then
    failure_reasons+=("sample_${sample_count}_slot_not_a")
    sample_failed="yes"
  fi
  if [[ "$sample_interactive" == "false" ||
        "$sample_wakefulness" == "Asleep" ||
        "$sample_wakefulness" == "Dozing" ]]; then
    screen_off_samples=$((screen_off_samples + 1))
  else
    screen_on_samples=$((screen_on_samples + 1))
    if [[ "$require_screen_off" == "yes" ]]; then
      failure_reasons+=("sample_${sample_count}_screen_not_off")
      sample_failed="yes"
    fi
  fi

  if [[ "$sample_failed" == "yes" ]]; then
    failed_samples=$((failed_samples + 1))
  elif [[ "$sample_inconclusive" == "yes" ]]; then
    inconclusive_samples=$((inconclusive_samples + 1))
  else
    positive_samples=$((positive_samples + 1))
  fi

  printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
    "$sample_count" "$elapsed_seconds" "$collector_rc" \
    "${classification:-missing}" "${device_ping6:-missing}" \
    "${device_curl6:-missing}" "${host_ipv6:-missing}" \
    "${host_ping6_tb:-missing}" \
    "${host_neighbor:-missing}" "${sample_boot_id:-missing}" \
    "${sample_boot_completed:-missing}" "${sample_slot:-missing}" \
    "${sample_interactive:-missing}" "${sample_wakefulness:-missing}" \
    "${sample_deviceidle_deep:-missing}" "${sample_deviceidle_light:-missing}" \
    >> "$output_dir/timeline.psv"
  sample_count=$((sample_count + 1))

  now_epoch="$(date +%s)"
  elapsed_seconds=$((now_epoch - started_epoch))
  if (( elapsed_seconds >= duration_seconds )); then
    break
  fi
  remaining_seconds=$((duration_seconds - elapsed_seconds))
  sleep_seconds="$sample_seconds"
  if (( remaining_seconds < sample_seconds )); then
    sleep_seconds="$remaining_seconds"
  fi
  sleep "$sleep_seconds"
done

completed="yes"
failure_count="${#failure_reasons[@]}"
if (( failure_count == 0 && failed_samples == 0 && positive_samples == sample_count )); then
  if [[ "$require_screen_off" == "yes" && "$screen_off_samples" == "$sample_count" ]]; then
    write_summary "pass" "wifi_ipv6_ndp_screen_off_soak_pass"
  else
    write_summary "pass" "wifi_ipv6_ndp_awake_reachability_monitor_pass"
  fi
  cat "$output_dir/summary.env"
  exit 0
fi

if (( failure_count == 0 && failed_samples == 0 && inconclusive_samples > 0 )); then
  write_summary "inconclusive" "wifi_ipv6_ndp_soak_host_network_inconclusive"
  cat "$output_dir/summary.env"
  exit 12
fi

write_summary "fail" "wifi_ipv6_ndp_soak_fail"
cat "$output_dir/summary.env"
exit 1
