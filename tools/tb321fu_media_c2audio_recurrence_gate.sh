#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_media_c2audio_recurrence_gate.sh --output-dir DIR [options]

Options:
  --serial SERIAL       Target ADB serial (default: HA2C5K1V).
  --stable-seconds N    PID continuity window (default: 30).
  --sample-seconds N    Sample interval (default: 5).
  --output-dir DIR      Host artifact directory (required).
  -h, --help            Show this help.

Read-only MEDIA-C2AUDIO-001 recurrence gate. It does not request root, clear
logs, reboot, flash, sideload, launch apps, write settings, or mutate device
state. It verifies the current boot has no QTI c2audio/default2 recurrence while
recording any stale full crash-buffer entries separately.
EOF
}

serial="HA2C5K1V"
output_dir=""
stable_seconds=30
sample_seconds=5

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial) serial="$2"; shift 2 ;;
    --output-dir) output_dir="$2"; shift 2 ;;
    --stable-seconds) stable_seconds="$2"; shift 2 ;;
    --sample-seconds) sample_seconds="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$output_dir" ]]; then
  echo "--output-dir is required" >&2
  exit 2
fi
if [[ ! "$stable_seconds" =~ ^[1-9][0-9]*$ || ! "$sample_seconds" =~ ^[1-9][0-9]*$ ]]; then
  echo "--stable-seconds and --sample-seconds must be positive integers" >&2
  exit 2
fi

mkdir -p "$output_dir"
adb=(/usr/bin/adb -s "$serial")
failures=()

device_value() {
  "${adb[@]}" shell "$1" 2>/dev/null | tr -d '\r'
}

count_file() {
  local pattern="$1"
  local path="$2"
  grep -E -c "$pattern" "$path" 2>/dev/null || true
}

state="$("${adb[@]}" get-state 2>/dev/null || true)"
if [[ "$state" != "device" ]]; then
  {
    printf 'status=not_ready\n'
    printf 'classification=media_c2audio_recurrence_gate_not_ready\n'
    printf 'reason=adb_state_not_device\n'
    printf 'adb_state=%s\n' "$state"
    printf 'serial=%s\n' "$serial"
  } > "$output_dir/summary.env"
  cat "$output_dir/summary.env"
  exit 10
fi

boot_completed="$(device_value 'getprop sys.boot_completed' || true)"
slot_suffix="$(device_value 'getprop ro.boot.slot_suffix' || true)"
uid="$(device_value 'id -u' || true)"
bootanim="$(device_value 'getprop init.svc.bootanim' || true)"
boot_id="$(device_value 'cat /proc/sys/kernel/random/boot_id' || true)"
boot_time_fields="$(device_value 'printf "%s|%s\n" "$(date +%s)" "$(cut -d" " -f1 /proc/uptime)"' || true)"
device_epoch="${boot_time_fields%%|*}"
uptime_seconds_raw="${boot_time_fields#*|}"
uptime_seconds="${uptime_seconds_raw%%.*}"
if [[ "$device_epoch" =~ ^[0-9]+$ && "$uptime_seconds" =~ ^[0-9]+$ ]]; then
  boot_epoch=$((device_epoch - uptime_seconds))
  boot_logcat_since="$(date -d "@${boot_epoch}" '+%m-%d %H:%M:%S.000')"
else
  boot_epoch=""
  boot_logcat_since=""
  failures+=("boot_logcat_since_unavailable")
fi

row_command='printf "%s|%s|%s|%s|%s|%s" "$(pidof media.audio.qc.codec)" "$(pidof mediaserver)" "$(getprop init.svc.vendor-qti-media-c2audio-hal-1-0)" "$(cat /proc/sys/kernel/random/boot_id)" "$(getprop sys.boot_completed)" "$(getprop ro.boot.slot_suffix)"'
header='elapsed_s|c2audio_pid|mediaserver_pid|c2audio_svc|boot_id|boot_completed|slot'
printf '%s\n' "$header" > "$output_dir/c2audio_continuity.psv"
baseline="$(device_value "$row_command" || true)"
printf '0|%s\n' "$baseline" >> "$output_dir/c2audio_continuity.psv"

field() {
  local row="$1"
  local number="$2"
  printf '%s\n' "$row" | cut -d '|' -f "$number"
}

baseline_c2audio_pid="$(field "$baseline" 1)"
baseline_mediaserver_pid="$(field "$baseline" 2)"
baseline_c2audio_svc="$(field "$baseline" 3)"
baseline_boot_id="$(field "$baseline" 4)"
baseline_boot_completed="$(field "$baseline" 5)"
baseline_slot="$(field "$baseline" 6)"

[[ "$boot_completed" == "1" ]] || failures+=("boot_completed_not_1")
[[ "$bootanim" == "stopped" ]] || failures+=("bootanim_not_stopped")
[[ "$slot_suffix" == "_a" ]] || failures+=("slot_not_a")
[[ "$uid" == "2000" ]] || failures+=("uid_not_2000")
[[ -n "$baseline_c2audio_pid" ]] || failures+=("c2audio_pid_missing")
[[ -n "$baseline_mediaserver_pid" ]] || failures+=("mediaserver_pid_missing")
[[ "$baseline_c2audio_svc" == "running" ]] || failures+=("c2audio_service_not_running")
[[ "$baseline_boot_id" == "$boot_id" ]] || failures+=("boot_id_mismatch")
[[ "$baseline_boot_completed" == "1" ]] || failures+=("continuity_boot_completed_not_1")
[[ "$baseline_slot" == "_a" ]] || failures+=("continuity_slot_not_a")

elapsed=0
while (( elapsed < stable_seconds )); do
  sleep "$sample_seconds"
  elapsed=$((elapsed + sample_seconds))
  row="$(device_value "$row_command" || true)"
  printf '%s|%s\n' "$elapsed" "$row" >> "$output_dir/c2audio_continuity.psv"
  [[ "$(field "$row" 1)" == "$baseline_c2audio_pid" ]] || failures+=("c2audio_pid_changed_at_${elapsed}s")
  [[ "$(field "$row" 2)" == "$baseline_mediaserver_pid" ]] || failures+=("mediaserver_pid_changed_at_${elapsed}s")
  [[ "$(field "$row" 3)" == "$baseline_c2audio_svc" ]] || failures+=("c2audio_service_changed_at_${elapsed}s")
  [[ "$(field "$row" 4)" == "$baseline_boot_id" ]] || failures+=("boot_id_changed_at_${elapsed}s")
  [[ "$(field "$row" 5)" == "$baseline_boot_completed" ]] || failures+=("boot_completed_changed_at_${elapsed}s")
  [[ "$(field "$row" 6)" == "$baseline_slot" ]] || failures+=("slot_changed_at_${elapsed}s")
done

"${adb[@]}" shell lshal --all > "$output_dir/lshal_all.txt" 2>&1 || true
rg 'android.hardware.media.c2@1.0::IComponentStore/default2' \
  "$output_dir/lshal_all.txt" > "$output_dir/default2_lshal.txt" || true
if ! [[ -s "$output_dir/default2_lshal.txt" ]]; then
  failures+=("default2_lshal_missing")
fi

"${adb[@]}" shell dumpsys media.player > "$output_dir/dumpsys_media_player.txt" 2>&1 || true
rg 'owner: "codec2::default2"' \
  "$output_dir/dumpsys_media_player.txt" > "$output_dir/default2_media_player_owners.txt" || true
default2_owner_count="$(wc -l < "$output_dir/default2_media_player_owners.txt" | tr -d ' ')"
if [[ "$default2_owner_count" == "0" ]]; then
  failures+=("default2_media_player_owner_missing")
fi

timeout 15s "${adb[@]}" logcat -b crash -d -v threadtime \
  > "$output_dir/crash_buffer_full.txt" 2>&1 || failures+=("crash_buffer_full_read_failed")
rg -i 'media\.audio\.qc\.codec|mediaserver|default2|IConfigurable|Fatal signal|SIGSEGV|SIGABRT|Codec2 service' \
  "$output_dir/crash_buffer_full.txt" > "$output_dir/crash_buffer_full_c2audio_focus.txt" || true

if [[ -n "$boot_logcat_since" ]]; then
  timeout 15s "${adb[@]}" logcat -b crash -d -v threadtime -T "$boot_logcat_since" \
    > "$output_dir/crash_buffer_current_boot.txt" 2>&1 || failures+=("crash_buffer_current_boot_read_failed")
else
  : > "$output_dir/crash_buffer_current_boot.txt"
fi
rg -i 'media\.audio\.qc\.codec|mediaserver|default2|IConfigurable|Fatal signal|SIGSEGV|SIGABRT|Codec2 service' \
  "$output_dir/crash_buffer_current_boot.txt" > "$output_dir/crash_buffer_current_boot_c2audio_focus.txt" || true

current_boot_c2audio_fatal_count="$(count_file 'media\.audio\.qc\.codec|Fatal signal.*media\.audio|SIGSEGV' "$output_dir/crash_buffer_current_boot_c2audio_focus.txt")"
current_boot_default2_abort_count="$(count_file 'Codec2 service "default2"does not have IConfigurable|IConfigurable' "$output_dir/crash_buffer_current_boot_c2audio_focus.txt")"
full_c2audio_focus_count="$(wc -l < "$output_dir/crash_buffer_full_c2audio_focus.txt" | tr -d ' ')"

if [[ "$current_boot_c2audio_fatal_count" != "0" ]]; then
  failures+=("current_boot_c2audio_fatal_count_${current_boot_c2audio_fatal_count}")
fi
if [[ "$current_boot_default2_abort_count" != "0" ]]; then
  failures+=("current_boot_default2_abort_count_${current_boot_default2_abort_count}")
fi

if (( ${#failures[@]} > 0 )); then
  status="fail"
  classification="media_c2audio_recurrence_gate_fail"
else
  status="pass"
  classification="media_c2audio_recurrence_gate_pass_current_boot_clean"
fi

{
  printf 'status=%s\n' "$status"
  printf 'classification=%s\n' "$classification"
  printf 'failure_count=%s\n' "${#failures[@]}"
  printf 'failures=%s\n' "$(IFS=,; echo "${failures[*]:-none}")"
  printf 'serial=%s\n' "$serial"
  printf 'slot=%s\n' "$slot_suffix"
  printf 'uid=%s\n' "$uid"
  printf 'boot_completed=%s\n' "$boot_completed"
  printf 'bootanim=%s\n' "$bootanim"
  printf 'boot_id=%s\n' "$boot_id"
  printf 'boot_epoch=%s\n' "$boot_epoch"
  printf 'boot_logcat_since=%s\n' "$boot_logcat_since"
  printf 'stable_seconds=%s\n' "$stable_seconds"
  printf 'c2audio_pid=%s\n' "$baseline_c2audio_pid"
  printf 'mediaserver_pid=%s\n' "$baseline_mediaserver_pid"
  printf 'c2audio_service=%s\n' "$baseline_c2audio_svc"
  printf 'default2_lshal_count=%s\n' "$(wc -l < "$output_dir/default2_lshal.txt" | tr -d ' ')"
  printf 'default2_media_player_owner_count=%s\n' "$default2_owner_count"
  printf 'full_crash_buffer_c2audio_focus_count=%s\n' "$full_c2audio_focus_count"
  printf 'current_boot_c2audio_fatal_count=%s\n' "$current_boot_c2audio_fatal_count"
  printf 'current_boot_default2_abort_count=%s\n' "$current_boot_default2_abort_count"
  printf 'device_mutation=none\n'
} > "$output_dir/summary.env"

cat "$output_dir/summary.env"
if [[ "$status" != "pass" ]]; then
  exit 11
fi
