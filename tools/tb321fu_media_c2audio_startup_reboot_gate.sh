#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_media_c2audio_startup_reboot_gate.sh --output-dir DIR [options]

Options:
  --serial SERIAL                 Target ADB serial (default: HA2C5K1V).
  --cycles N                      Reboot cycles (default: 10).
  --stable-seconds N              Post-boot PID continuity window (default: 30).
  --boot-timeout-seconds N        Per-cycle boot timeout (default: 240).
  --candidate-not-before-epoch N  Earliest valid candidate crash epoch.
  --output-dir DIR                Host artifact directory (required).
  -h, --help                      Show this help.

Reboots the target and fails closed on any QTI audio Codec2 startup crash,
service/PID replacement, default2 registration loss, or boot continuity loss.
The crash and main/system buffers are archived and cleared before every reboot
so the qualifying window is bounded. Persisted pre-candidate tombstones are
classified separately by their embedded timestamp; current init SIGSEGV/SIGABRT
records remain fatal even if the early-boot RTC has not yet synchronized.
EOF
}

serial="HA2C5K1V"
output_dir=""
cycles=10
stable_seconds=30
boot_timeout_seconds=240
candidate_not_before_epoch=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial) serial="$2"; shift 2 ;;
    --cycles) cycles="$2"; shift 2 ;;
    --stable-seconds) stable_seconds="$2"; shift 2 ;;
    --boot-timeout-seconds) boot_timeout_seconds="$2"; shift 2 ;;
    --candidate-not-before-epoch) candidate_not_before_epoch="$2"; shift 2 ;;
    --output-dir) output_dir="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$output_dir" ]]; then
  echo "--output-dir is required" >&2
  exit 2
fi
for value in "$cycles" "$stable_seconds" "$boot_timeout_seconds"; do
  if [[ ! "$value" =~ ^[1-9][0-9]*$ ]]; then
    echo "Cycle, stability, and timeout values must be positive integers" >&2
    exit 2
  fi
done
if [[ -n "$candidate_not_before_epoch" &&
      ! "$candidate_not_before_epoch" =~ ^[1-9][0-9]*$ ]]; then
  echo "--candidate-not-before-epoch must be a positive integer" >&2
  exit 2
fi

mkdir -p "$output_dir"
adb=(/usr/bin/adb -s "$serial")

device_value() {
  "${adb[@]}" shell "$1" 2>/dev/null | tr -d '\r'
}

field() {
  local row="$1"
  local number="$2"
  printf '%s\n' "$row" | cut -d '|' -f "$number"
}

extract_c2audio_tombstones() {
  local input="$1"
  local output="$2"
  awk '
    function flush_block() {
      if (executable ~ /vendor\.qti\.media\.c2audio/ ||
          cmdline ~ /(media\.audio\.qc\.codec|vendor\.qti\.media\.c2audio)/) {
        print timestamp "|" executable "|" cmdline "|" process "|" signal
      }
      timestamp = ""
      executable = ""
      cmdline = ""
      process = ""
      signal = ""
    }
    /F DEBUG[[:space:]]*: \*\*\* \*\*\*/ {
      flush_block()
      next
    }
    /F DEBUG[[:space:]]*: Timestamp: / {
      timestamp = $0
      sub(/^.*F DEBUG[[:space:]]*: Timestamp: /, "", timestamp)
      next
    }
    /F DEBUG[[:space:]]*: Executable: / {
      executable = $0
      sub(/^.*F DEBUG[[:space:]]*: Executable: /, "", executable)
      next
    }
    /F DEBUG[[:space:]]*: Cmdline: / {
      cmdline = $0
      sub(/^.*F DEBUG[[:space:]]*: Cmdline: /, "", cmdline)
      next
    }
    /F DEBUG[[:space:]]*: pid: / {
      process = $0
      sub(/^.*F DEBUG[[:space:]]*: /, "", process)
      next
    }
    /F DEBUG[[:space:]]*: signal / {
      signal = $0
      sub(/^.*F DEBUG[[:space:]]*: /, "", signal)
      next
    }
    END {
      flush_block()
    }
  ' "$input" > "$output"
}

state="$("${adb[@]}" get-state 2>/dev/null || true)"
if [[ "$state" != "device" ]]; then
  printf 'status=not_ready\nreason=adb_state_%s\n' "${state:-missing}" \
    > "$output_dir/summary.env"
  exit 10
fi

if [[ -z "$candidate_not_before_epoch" ]]; then
  candidate_not_before_epoch="$(date +%s)"
fi

printf 'cycle|boot_id|c2audio_pid|mediaserver_pid|boot_complete_elapsed_s|current_tombstones|pre_candidate_replays|status\n' \
  > "$output_dir/cycles.psv"

completed_cycles=0
for cycle in $(seq 1 "$cycles"); do
  cycle_dir="$output_dir/cycle${cycle}"
  mkdir -p "$cycle_dir"
  old_boot_id="$(device_value 'cat /proc/sys/kernel/random/boot_id' || true)"
  if [[ -z "$old_boot_id" ]]; then
    printf 'status=fail\nreason=old_boot_id_missing\ncycle=%s\n' "$cycle" \
      > "$cycle_dir/result.env"
    exit 10
  fi

  timeout 15s "${adb[@]}" logcat -b crash -d -v threadtime \
    > "$cycle_dir/preboot_crash_buffer.txt" 2>&1 || true
  timeout 15s "${adb[@]}" logcat -b main -b system -d -v threadtime -t 8000 \
    > "$cycle_dir/preboot_main_system_tail.txt" 2>&1 || true
  "${adb[@]}" logcat -b all -c >/dev/null

  printf 'cycle=%s old_boot_id=%s\n' "$cycle" "$old_boot_id"
  "${adb[@]}" reboot

  new_boot_id=""
  for _ in $(seq 1 "$boot_timeout_seconds"); do
    state="$("${adb[@]}" get-state 2>/dev/null || true)"
    if [[ "$state" == "device" ]]; then
      candidate="$(device_value 'cat /proc/sys/kernel/random/boot_id' || true)"
      if [[ -n "$candidate" && "$candidate" != "$old_boot_id" ]]; then
        new_boot_id="$candidate"
        break
      fi
    fi
    sleep 1
  done
  if [[ -z "$new_boot_id" ]]; then
    printf 'status=fail\nreason=new_boot_timeout\ncycle=%s\n' "$cycle" \
      > "$cycle_dir/result.env"
    exit 10
  fi

  printf 'elapsed_s|host_epoch|boot_completed|c2audio_svc|c2audio_pid|mediaserver_pid|boot_id|slot\n' \
    > "$cycle_dir/boot_timeline.psv"
  first_c2audio_pid=""
  first_mediaserver_pid=""
  complete_elapsed=""
  failure=""
  watch_start="$(date +%s)"

  for _ in $(seq 1 "$boot_timeout_seconds"); do
    now="$(date +%s)"
    elapsed=$((now - watch_start))
    row="$(device_value 'printf "%s|%s|%s|%s|%s|%s" "$(getprop sys.boot_completed)" "$(getprop init.svc.vendor-qti-media-c2audio-hal-1-0)" "$(pidof media.audio.qc.codec)" "$(pidof mediaserver)" "$(cat /proc/sys/kernel/random/boot_id)" "$(getprop ro.boot.slot_suffix)"' || true)"
    printf '%s|%s|%s\n' "$elapsed" "$now" "$row" \
      >> "$cycle_dir/boot_timeline.psv"

    boot_completed="$(field "$row" 1)"
    c2audio_svc="$(field "$row" 2)"
    c2audio_pid="$(field "$row" 3)"
    mediaserver_pid="$(field "$row" 4)"
    observed_boot_id="$(field "$row" 5)"
    slot="$(field "$row" 6)"

    if [[ -z "$observed_boot_id" ]]; then
      sleep 1
      continue
    fi
    [[ -z "$c2audio_pid" || -n "$first_c2audio_pid" ]] ||
      first_c2audio_pid="$c2audio_pid"
    [[ -z "$mediaserver_pid" || -n "$first_mediaserver_pid" ]] ||
      first_mediaserver_pid="$mediaserver_pid"

    if [[ -n "$first_c2audio_pid" &&
          -n "$c2audio_pid" &&
          "$c2audio_pid" != "$first_c2audio_pid" ]]; then
      failure="c2audio_pid_changed"
      break
    fi
    if [[ -n "$first_c2audio_pid" && -z "$c2audio_pid" ]]; then
      failure="c2audio_pid_disappeared"
      break
    fi
    if [[ -n "$first_mediaserver_pid" &&
          -n "$mediaserver_pid" &&
          "$mediaserver_pid" != "$first_mediaserver_pid" ]]; then
      failure="mediaserver_pid_changed"
      break
    fi
    if [[ "$observed_boot_id" != "$new_boot_id" ]]; then
      failure="boot_id_changed"
      break
    fi
    if [[ "$slot" != "_a" ]]; then
      failure="slot_not_a"
      break
    fi

    if [[ "$boot_completed" == "1" && -z "$complete_elapsed" ]]; then
      complete_elapsed="$elapsed"
      if [[ -z "$c2audio_pid" ||
            -z "$mediaserver_pid" ||
            "$c2audio_svc" != "running" ]]; then
        failure="services_not_ready_at_boot_complete"
        break
      fi
      printf 'cycle=%s boot_complete_elapsed=%s c2audio=%s mediaserver=%s\n' \
        "$cycle" "$complete_elapsed" "$c2audio_pid" "$mediaserver_pid"
    fi

    if [[ -n "$complete_elapsed" &&
          "$elapsed" -ge $((complete_elapsed + stable_seconds)) ]]; then
      break
    fi
    sleep 1
  done

  timeout 15s "${adb[@]}" logcat -b crash -d -v threadtime \
    > "$cycle_dir/crash_buffer.txt" 2>&1 || true
  timeout 20s "${adb[@]}" logcat -b main -b system -b crash -d -v threadtime \
    > "$cycle_dir/main_system_crash.txt" 2>&1 || true
  rg -i 'media\.audio\.qc\.codec|vendor\.qti\.media\.c2audio|vendor-qti-media-c2audio|default2|Fatal signal|SIGSEGV|SIGABRT|IConfigurable' \
    "$cycle_dir/main_system_crash.txt" > "$cycle_dir/focused_logcat.txt" || true

  extract_c2audio_tombstones \
    "$cycle_dir/crash_buffer.txt" "$cycle_dir/c2audio_tombstones.psv"
  printf 'timestamp|epoch|classification|executable|cmdline|process|signal\n' \
    > "$cycle_dir/c2audio_tombstone_classification.psv"
  current_tombstones=0
  pre_candidate_replays=0
  unclassified_tombstones=0
  while IFS='|' read -r timestamp executable cmdline process signal; do
    [[ -n "$timestamp$executable$cmdline$process$signal" ]] || continue
    tombstone_epoch="$(date -d "$timestamp" +%s 2>/dev/null || true)"
    if [[ ! "$tombstone_epoch" =~ ^[0-9]+$ ]]; then
      classification="timestamp_unclassified"
      unclassified_tombstones=$((unclassified_tombstones + 1))
    elif (( tombstone_epoch >= candidate_not_before_epoch )); then
      classification="current_candidate"
      current_tombstones=$((current_tombstones + 1))
    else
      classification="pre_candidate_replay"
      pre_candidate_replays=$((pre_candidate_replays + 1))
    fi
    printf '%s|%s|%s|%s|%s|%s|%s\n' \
      "$timestamp" "${tombstone_epoch:-missing}" "$classification" \
      "$executable" "$cmdline" "$process" "$signal" \
      >> "$cycle_dir/c2audio_tombstone_classification.psv"
  done < "$cycle_dir/c2audio_tombstones.psv"

  init_fatal_count="$(
    grep -Eic "Service 'vendor-qti-media-c2audio-hal-1-0'.*received SIG(SEGV|ABRT)" \
      "$cycle_dir/main_system_crash.txt" 2>/dev/null || true
  )"
  libc_fatal_count="$(
    grep -Eic 'F libc[[:space:]]*: Fatal signal.*(media\.audio\.qc\.codec|vendor\.qti\.media\.c2audio)' \
      "$cycle_dir/main_system_crash.txt" 2>/dev/null || true
  )"
  default2_abort_count="$(
    grep -Eic 'Codec2 service "default2"does not have IConfigurable|default2.*IConfigurable' \
      "$cycle_dir/main_system_crash.txt" 2>/dev/null || true
  )"

  "${adb[@]}" shell lshal --all > "$cycle_dir/lshal_all.txt" 2>&1 || true
  rg 'android.hardware.media.c2@1.0::IComponentStore/default2' \
    "$cycle_dir/lshal_all.txt" > "$cycle_dir/default2_lshal.txt" || true
  "${adb[@]}" shell dumpsys media.player \
    > "$cycle_dir/dumpsys_media_player.txt" 2>&1 || true
  rg 'owner: "codec2::default2"' "$cycle_dir/dumpsys_media_player.txt" \
    > "$cycle_dir/default2_media_player_owners.txt" || true

  final_row="$(device_value 'printf "%s|%s|%s|%s|%s|%s" "$(getprop sys.boot_completed)" "$(getprop init.svc.vendor-qti-media-c2audio-hal-1-0)" "$(pidof media.audio.qc.codec)" "$(pidof mediaserver)" "$(cat /proc/sys/kernel/random/boot_id)" "$(getprop ro.boot.slot_suffix)"' || true)"
  final_c2audio_pid="$(field "$final_row" 3)"
  final_mediaserver_pid="$(field "$final_row" 4)"

  if [[ -z "$failure" && -z "$complete_elapsed" ]]; then failure="boot_complete_timeout"; fi
  if [[ -z "$failure" && "$final_c2audio_pid" != "$first_c2audio_pid" ]]; then failure="c2audio_final_pid_mismatch"; fi
  if [[ -z "$failure" && "$final_mediaserver_pid" != "$first_mediaserver_pid" ]]; then failure="mediaserver_final_pid_mismatch"; fi
  if [[ -z "$failure" && "$(field "$final_row" 2)" != "running" ]]; then failure="c2audio_service_not_running"; fi
  if [[ -z "$failure" && "$(field "$final_row" 1)" != "1" ]]; then failure="boot_not_complete"; fi
  if [[ -z "$failure" && "$(field "$final_row" 5)" != "$new_boot_id" ]]; then failure="final_boot_id_mismatch"; fi
  if [[ -z "$failure" && "$(field "$final_row" 6)" != "_a" ]]; then failure="final_slot_not_a"; fi
  if [[ -z "$failure" && ! -s "$cycle_dir/default2_lshal.txt" ]]; then failure="default2_lshal_missing"; fi
  if [[ -z "$failure" && ! -s "$cycle_dir/default2_media_player_owners.txt" ]]; then failure="default2_media_owner_missing"; fi
  if [[ -z "$failure" && "$init_fatal_count" != "0" ]]; then failure="c2audio_init_fatal"; fi
  if [[ -z "$failure" && "$libc_fatal_count" != "0" ]]; then failure="c2audio_libc_fatal"; fi
  if [[ -z "$failure" && "$default2_abort_count" != "0" ]]; then failure="default2_iconfigurable_abort"; fi
  if [[ -z "$failure" && "$current_tombstones" != "0" ]]; then failure="current_candidate_c2audio_tombstone"; fi
  if [[ -z "$failure" && "$unclassified_tombstones" != "0" ]]; then failure="unclassified_c2audio_tombstone"; fi

  if [[ -n "$failure" ]]; then
    {
      printf 'status=fail\n'
      printf 'classification=media_c2audio_startup_reboot_gate_fail\n'
      printf 'reason=%s\n' "$failure"
      printf 'cycle=%s\n' "$cycle"
      printf 'boot_id=%s\n' "$new_boot_id"
      printf 'c2audio_pid=%s\n' "$final_c2audio_pid"
      printf 'mediaserver_pid=%s\n' "$final_mediaserver_pid"
      printf 'current_tombstones=%s\n' "$current_tombstones"
      printf 'pre_candidate_replays=%s\n' "$pre_candidate_replays"
      printf 'unclassified_tombstones=%s\n' "$unclassified_tombstones"
      printf 'init_fatal_count=%s\n' "$init_fatal_count"
      printf 'libc_fatal_count=%s\n' "$libc_fatal_count"
      printf 'default2_abort_count=%s\n' "$default2_abort_count"
    } > "$cycle_dir/result.env"
    printf '%s|%s|%s|%s|%s|%s|%s|fail:%s\n' \
      "$cycle" "$new_boot_id" "$final_c2audio_pid" "$final_mediaserver_pid" \
      "${complete_elapsed:-missing}" "$current_tombstones" \
      "$pre_candidate_replays" "$failure" >> "$output_dir/cycles.psv"
    cp "$cycle_dir/result.env" "$output_dir/summary.env"
    cat "$output_dir/summary.env"
    exit 11
  fi

  {
    printf 'status=pass\n'
    printf 'classification=media_c2audio_startup_reboot_cycle_pass\n'
    printf 'cycle=%s\n' "$cycle"
    printf 'boot_id=%s\n' "$new_boot_id"
    printf 'c2audio_pid=%s\n' "$final_c2audio_pid"
    printf 'mediaserver_pid=%s\n' "$final_mediaserver_pid"
    printf 'boot_complete_elapsed_s=%s\n' "$complete_elapsed"
    printf 'current_tombstones=%s\n' "$current_tombstones"
    printf 'pre_candidate_replays=%s\n' "$pre_candidate_replays"
    printf 'unclassified_tombstones=%s\n' "$unclassified_tombstones"
    printf 'init_fatal_count=%s\n' "$init_fatal_count"
    printf 'libc_fatal_count=%s\n' "$libc_fatal_count"
    printf 'default2_abort_count=%s\n' "$default2_abort_count"
  } > "$cycle_dir/result.env"
  printf '%s|%s|%s|%s|%s|%s|%s|pass\n' \
    "$cycle" "$new_boot_id" "$final_c2audio_pid" "$final_mediaserver_pid" \
    "$complete_elapsed" "$current_tombstones" "$pre_candidate_replays" \
    >> "$output_dir/cycles.psv"
  completed_cycles=$((completed_cycles + 1))
  printf 'cycle=%s status=pass c2audio=%s mediaserver=%s\n' \
    "$cycle" "$final_c2audio_pid" "$final_mediaserver_pid"
done

{
  printf 'status=pass\n'
  printf 'classification=media_c2audio_startup_reboot_gate_pass\n'
  printf 'completed_cycles=%s\n' "$completed_cycles"
  printf 'stable_seconds=%s\n' "$stable_seconds"
  printf 'candidate_not_before_epoch=%s\n' "$candidate_not_before_epoch"
  printf 'slot=_a\n'
  printf 'device_mutations=scoped_reboots_and_log_buffer_clear\n'
} > "$output_dir/summary.env"
cat "$output_dir/summary.env"
