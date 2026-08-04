#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_media_c2video_startup_reboot_gate.sh --output-dir DIR [options]

Options:
  --serial SERIAL            Target ADB serial (default: HA2C5K1V).
  --cycles N                 Reboot cycles (default: 10).
  --stable-seconds N         PID-continuity window after boot complete (default: 30).
  --boot-timeout-seconds N   Per-cycle boot timeout (default: 240).
  --expected-slot SUFFIX     Required slot suffix; default is the starting slot.
  --output-dir DIR           Host artifact directory (required).
  -h, --help                 Show this help.

Fails closed unless the first QTI video, QTI audio, Dolby default9, Dolby
Vision, software Codec2 and mediaserver PIDs remain continuous on every boot,
the exact ComponentStore ownership graph is present, and no relevant fatal is
seen. Log buffers are cleared immediately before each reboot; boot IDs and host
monotonic elapsed time delimit the gate and do not depend on the device RTC.
EOF
}

serial="HA2C5K1V"
cycles=10
stable_seconds=30
boot_timeout_seconds=240
expected_slot=""
output_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial) serial="$2"; shift 2 ;;
    --cycles) cycles="$2"; shift 2 ;;
    --stable-seconds) stable_seconds="$2"; shift 2 ;;
    --boot-timeout-seconds) boot_timeout_seconds="$2"; shift 2 ;;
    --expected-slot) expected_slot="$2"; shift 2 ;;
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
if [[ -n "$expected_slot" && "$expected_slot" != "_a" && "$expected_slot" != "_b" ]]; then
  echo "--expected-slot must be _a or _b" >&2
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

pid_row() {
  device_value 'printf "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s" "$(getprop sys.boot_completed)" "$(getprop init.svc.vendor-qti-media-c2-hal-1-0)" "$(getprop init.svc.vendor-qti-media-c2audio-hal-1-0)" "$(getprop init.svc.vendor-dolby-media-c2-hal-1-0)" "$(getprop init.svc.vendor.dolby.media.c2@1.0-service-vision)" "$(getprop init.svc.media.swcodec)" "$(pidof media.hwcodec)" "$(pidof media.audio.qc.codec)" "$(pidof vendor.dolby.media.c2@1.0-service)" "$(pidof vendor.dolby.media.c2@1.0-service-vision)" "$(pidof media.swcodec)" "$(pidof mediaserver)" "$(cat /proc/sys/kernel/random/boot_id)" "$(getprop ro.boot.slot_suffix)" "$(getprop ro.crypto.state)" "$(getenforce)"'
}

extract_relevant_tombstones() {
  local input="$1"
  local output="$2"
  awk '
    function flush_block() {
      joined = executable " " cmdline " " process
      if (joined ~ /(vendor\.qti\.media\.c2|media\.hwcodec|media\.audio\.qc\.codec|vendor\.dolby\.media\.c2|mediaserver)/) {
        print timestamp "|" executable "|" cmdline "|" process "|" signal
      }
      timestamp = executable = cmdline = process = signal = ""
    }
    /F DEBUG[[:space:]]*: \*\*\* \*\*\*/ { flush_block(); next }
    /F DEBUG[[:space:]]*: Timestamp: / {
      timestamp = $0; sub(/^.*F DEBUG[[:space:]]*: Timestamp: /, "", timestamp); next
    }
    /F DEBUG[[:space:]]*: Executable: / {
      executable = $0; sub(/^.*F DEBUG[[:space:]]*: Executable: /, "", executable); next
    }
    /F DEBUG[[:space:]]*: Cmdline: / {
      cmdline = $0; sub(/^.*F DEBUG[[:space:]]*: Cmdline: /, "", cmdline); next
    }
    /F DEBUG[[:space:]]*: pid: / {
      process = $0; sub(/^.*F DEBUG[[:space:]]*: /, "", process); next
    }
    /F DEBUG[[:space:]]*: signal / {
      signal = $0; sub(/^.*F DEBUG[[:space:]]*: /, "", signal); next
    }
    END { flush_block() }
  ' "$input" > "$output"
}

state="$("${adb[@]}" get-state 2>/dev/null || true)"
if [[ "$state" != "device" ]]; then
  printf 'status=not_ready\nreason=adb_state_%s\n' "${state:-missing}" > "$output_dir/summary.env"
  exit 10
fi
if [[ -z "$expected_slot" ]]; then
  expected_slot="$(device_value 'getprop ro.boot.slot_suffix')"
fi
if [[ "$expected_slot" != "_a" && "$expected_slot" != "_b" ]]; then
  printf 'status=not_ready\nreason=starting_slot_invalid\n' > "$output_dir/summary.env"
  exit 10
fi

printf 'cycle|boot_id|qti_video_pid|c2audio_pid|default9_pid|vision_pid|software_pid|mediaserver_pid|boot_complete_elapsed_s|current_tombstones|preboot_replays|status\n' > "$output_dir/cycles.psv"

completed_cycles=0
for cycle in $(seq 1 "$cycles"); do
  cycle_dir="$output_dir/cycle${cycle}"
  mkdir -p "$cycle_dir"
  old_boot_id="$(device_value 'cat /proc/sys/kernel/random/boot_id' || true)"
  if [[ -z "$old_boot_id" ]]; then
    printf 'status=fail\nreason=old_boot_id_missing\ncycle=%s\n' "$cycle" > "$cycle_dir/result.env"
    exit 10
  fi

  timeout 15s "${adb[@]}" logcat -b crash -d -v threadtime > "$cycle_dir/preboot_crash_buffer.txt" 2>&1 || true
  extract_relevant_tombstones "$cycle_dir/preboot_crash_buffer.txt" "$cycle_dir/preboot_relevant_tombstones.psv"
  "${adb[@]}" logcat -b all -c >/dev/null
  host_reboot_epoch="$(date +%s)"
  printf 'cycle=%s old_boot_id=%s\n' "$cycle" "$old_boot_id"
  "${adb[@]}" reboot

  new_boot_id=""
  for _ in $(seq 1 "$boot_timeout_seconds"); do
    if [[ "$("${adb[@]}" get-state 2>/dev/null || true)" == "device" ]]; then
      candidate="$(device_value 'cat /proc/sys/kernel/random/boot_id' || true)"
      if [[ -n "$candidate" && "$candidate" != "$old_boot_id" ]]; then
        new_boot_id="$candidate"
        break
      fi
    fi
    sleep 1
  done
  if [[ -z "$new_boot_id" ]]; then
    printf 'status=fail\nreason=new_boot_timeout\ncycle=%s\n' "$cycle" > "$cycle_dir/result.env"
    cp "$cycle_dir/result.env" "$output_dir/summary.env"
    exit 11
  fi

  printf 'elapsed_s|host_epoch|boot_completed|qti_svc|audio_svc|default9_svc|vision_svc|software_svc|qti_video_pid|c2audio_pid|default9_pid|vision_pid|software_pid|mediaserver_pid|boot_id|slot|crypto|selinux\n' > "$cycle_dir/boot_timeline.psv"
  first_qti="" first_audio="" first_default9="" first_vision="" first_software="" first_mediaserver=""
  complete_elapsed=""
  failure=""
  watch_start="$(date +%s)"

  for _ in $(seq 1 "$boot_timeout_seconds"); do
    now="$(date +%s)"
    elapsed=$((now - watch_start))
    row="$(pid_row || true)"
    printf '%s|%s|%s\n' "$elapsed" "$now" "$row" >> "$cycle_dir/boot_timeline.psv"

    qti="$(field "$row" 7)"; audio="$(field "$row" 8)"
    default9="$(field "$row" 9)"; vision="$(field "$row" 10)"
    software="$(field "$row" 11)"; mediaserver="$(field "$row" 12)"
    observed_boot_id="$(field "$row" 13)"; slot="$(field "$row" 14)"
    [[ -n "$qti" && -z "$first_qti" ]] && first_qti="$qti"
    [[ -n "$audio" && -z "$first_audio" ]] && first_audio="$audio"
    [[ -n "$default9" && -z "$first_default9" ]] && first_default9="$default9"
    [[ -n "$vision" && -z "$first_vision" ]] && first_vision="$vision"
    [[ -n "$software" && -z "$first_software" ]] && first_software="$software"
    [[ -n "$mediaserver" && -z "$first_mediaserver" ]] && first_mediaserver="$mediaserver"

    for pair in "qti:$qti:$first_qti" "audio:$audio:$first_audio" "default9:$default9:$first_default9" "vision:$vision:$first_vision" "software:$software:$first_software" "mediaserver:$mediaserver:$first_mediaserver"; do
      name="${pair%%:*}"; rest="${pair#*:}"; current="${rest%%:*}"; first="${rest#*:}"
      if [[ -n "$first" && -z "$current" ]]; then failure="${name}_pid_disappeared"; break; fi
      if [[ -n "$first" && -n "$current" && "$current" != "$first" ]]; then failure="${name}_pid_changed"; break; fi
    done
    [[ -z "$failure" ]] || break
    if [[ -n "$observed_boot_id" && "$observed_boot_id" != "$new_boot_id" ]]; then failure="boot_id_changed"; break; fi
    if [[ -n "$slot" && "$slot" != "$expected_slot" ]]; then failure="slot_changed"; break; fi

    if [[ "$(field "$row" 1)" == "1" && -z "$complete_elapsed" ]]; then
      complete_elapsed="$elapsed"
      if [[ -z "$qti" || -z "$audio" || -z "$default9" || -z "$vision" || -z "$software" || -z "$mediaserver" ]]; then
        failure="pids_not_ready_at_boot_complete"; break
      fi
      # The Vision init service name exceeds the property-name boundary on
      # some boots, so its authoritative checks are PID continuity and lshal
      # ownership. The other four service-state properties remain mandatory.
      for service_field in 2 3 4 6; do
        if [[ "$(field "$row" "$service_field")" != "running" ]]; then failure="services_not_ready_at_boot_complete"; break; fi
      done
      [[ -z "$failure" ]] || break
      printf 'cycle=%s boot_complete_elapsed=%s qti=%s audio=%s default9=%s vision=%s software=%s mediaserver=%s\n' "$cycle" "$complete_elapsed" "$qti" "$audio" "$default9" "$vision" "$software" "$mediaserver"
    fi
    if [[ -n "$complete_elapsed" && "$elapsed" -ge $((complete_elapsed + stable_seconds)) ]]; then break; fi
    sleep 1
  done

  timeout 15s "${adb[@]}" logcat -b crash -d -v threadtime > "$cycle_dir/crash_buffer.txt" 2>&1 || true
  timeout 20s "${adb[@]}" logcat -b main -b system -b crash -d -v threadtime > "$cycle_dir/main_system_crash.txt" 2>&1 || true
  rg -i 'media\.hwcodec|vendor\.qti\.media\.c2|media\.audio\.qc\.codec|vendor\.dolby\.media\.c2|mediaserver|ComponentStore/(default|default2|default9|dolby|software)|Fatal signal|SIGSEGV|SIGABRT' "$cycle_dir/main_system_crash.txt" > "$cycle_dir/focused_logcat.txt" || true
  extract_relevant_tombstones "$cycle_dir/crash_buffer.txt" "$cycle_dir/relevant_tombstones.psv"
  current_tombstones=0
  preboot_replays=0
  while IFS= read -r tombstone; do
    [[ -n "$tombstone" ]] || continue
    if grep -Fqx -- "$tombstone" "$cycle_dir/preboot_relevant_tombstones.psv"; then
      preboot_replays=$((preboot_replays + 1))
    else
      current_tombstones=$((current_tombstones + 1))
    fi
  done < "$cycle_dir/relevant_tombstones.psv"
  init_fatals="$(grep -Eic "Service '(vendor-qti-media-c2-hal-1-0|vendor-qti-media-c2audio-hal-1-0|vendor-dolby-media-c2-hal-1-0|vendor\.dolby\.media\.c2@1\.0-service-vision|media\.swcodec|media)' .*received SIG(SEGV|ABRT)" "$cycle_dir/main_system_crash.txt" 2>/dev/null || true)"

  "${adb[@]}" shell lshal --all > "$cycle_dir/lshal_all.txt" 2>&1 || true
  rg 'android.hardware.media.c2@1\.[012]::IComponentStore/(default|default2|default9|dolby|software)' "$cycle_dir/lshal_all.txt" > "$cycle_dir/component_store_lshal.txt" || true
  lshal_pid() { awk -v iface="$1" '$1 == iface { print $3 }' "$cycle_dir/component_store_lshal.txt" | sort -u | paste -sd, -; }

  final="$(pid_row || true)"
  qti="$(field "$final" 7)"; audio="$(field "$final" 8)"; default9="$(field "$final" 9)"
  vision="$(field "$final" 10)"; software="$(field "$final" 11)"; mediaserver="$(field "$final" 12)"
  [[ -n "$failure" || -n "$complete_elapsed" ]] || failure="boot_complete_timeout"
  for pair in "qti:$qti:$first_qti" "audio:$audio:$first_audio" "default9:$default9:$first_default9" "vision:$vision:$first_vision" "software:$software:$first_software" "mediaserver:$mediaserver:$first_mediaserver"; do
    name="${pair%%:*}"; rest="${pair#*:}"; current="${rest%%:*}"; first="${rest#*:}"
    if [[ -z "$failure" && ( -z "$first" || "$current" != "$first" ) ]]; then failure="${name}_final_pid_mismatch"; fi
  done
  if [[ -z "$failure" && "$(field "$final" 1)" != "1" ]]; then failure="boot_not_complete"; fi
  if [[ -z "$failure" && "$(field "$final" 13)" != "$new_boot_id" ]]; then failure="final_boot_id_mismatch"; fi
  if [[ -z "$failure" && "$(field "$final" 14)" != "$expected_slot" ]]; then failure="final_slot_mismatch"; fi
  if [[ -z "$failure" && "$(field "$final" 15)" != "encrypted" ]]; then failure="encryption_not_preserved"; fi
  if [[ -z "$failure" && "$(field "$final" 16)" != "Enforcing" ]]; then failure="selinux_not_enforcing"; fi
  if [[ -z "$failure" && "$current_tombstones" != "0" ]]; then failure="current_relevant_tombstone"; fi
  if [[ -z "$failure" && "$init_fatals" != "0" ]]; then failure="relevant_init_fatal"; fi

  declare -a ownership=(
    'android.hardware.media.c2@1.0::IComponentStore/default:qti'
    'android.hardware.media.c2@1.1::IComponentStore/default:qti'
    'android.hardware.media.c2@1.2::IComponentStore/default:qti'
    'android.hardware.media.c2@1.0::IComponentStore/default2:audio'
    'android.hardware.media.c2@1.0::IComponentStore/default9:default9'
    'android.hardware.media.c2@1.0::IComponentStore/dolby:vision'
    'android.hardware.media.c2@1.0::IComponentStore/software:software'
    'android.hardware.media.c2@1.1::IComponentStore/software:software'
    'android.hardware.media.c2@1.2::IComponentStore/software:software'
  )
  for expectation in "${ownership[@]}"; do
    iface="${expectation%:*}"; owner_name="${expectation##*:}"; expected_pid="${!owner_name}"
    actual_pid="$(lshal_pid "$iface")"
    if [[ -z "$failure" && "$actual_pid" != "$expected_pid" ]]; then failure="component_store_owner_mismatch_${owner_name}"; fi
  done

  status="pass"
  [[ -z "$failure" ]] || status="fail"
  {
    printf 'status=%s\n' "$status"
    printf 'classification=media_c2video_startup_reboot_cycle_%s\n' "$status"
    printf 'reason=%s\n' "${failure:-none}"
    printf 'cycle=%s\nboot_id=%s\nexpected_slot=%s\n' "$cycle" "$new_boot_id" "$expected_slot"
    printf 'qti_video_pid=%s\nc2audio_pid=%s\ndefault9_pid=%s\nvision_pid=%s\nsoftware_pid=%s\nmediaserver_pid=%s\n' "$qti" "$audio" "$default9" "$vision" "$software" "$mediaserver"
    printf 'boot_complete_elapsed_s=%s\ncurrent_tombstones=%s\npreboot_replays=%s\ninit_fatals=%s\nhost_reboot_epoch=%s\n' "${complete_elapsed:-missing}" "$current_tombstones" "$preboot_replays" "$init_fatals" "$host_reboot_epoch"
  } > "$cycle_dir/result.env"
  printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "$cycle" "$new_boot_id" "$qti" "$audio" "$default9" "$vision" "$software" "$mediaserver" "${complete_elapsed:-missing}" "$current_tombstones" "$preboot_replays" "$status${failure:+:$failure}" >> "$output_dir/cycles.psv"
  if [[ -n "$failure" ]]; then
    cp "$cycle_dir/result.env" "$output_dir/summary.env"
    cat "$output_dir/summary.env"
    exit 11
  fi
  completed_cycles=$((completed_cycles + 1))
  printf 'cycle=%s status=pass qti=%s audio=%s default9=%s vision=%s software=%s mediaserver=%s\n' "$cycle" "$qti" "$audio" "$default9" "$vision" "$software" "$mediaserver"
done

{
  printf 'status=pass\n'
  printf 'classification=media_c2video_startup_reboot_gate_pass\n'
  printf 'completed_cycles=%s\nstable_seconds=%s\nexpected_slot=%s\n' "$completed_cycles" "$stable_seconds" "$expected_slot"
  printf 'fatal_scope=qti_video_c2audio_dolby_vision_software_mediaserver\n'
  printf 'ownership_scope=default_1_0_1_1_1_2_default2_default9_dolby_software_1_0_1_1_1_2\n'
  printf 'time_boundary=boot_id_and_host_monotonic\n'
  printf 'device_mutations=scoped_reboots_and_log_buffer_clear\n'
} > "$output_dir/summary.env"
cat "$output_dir/summary.env"
