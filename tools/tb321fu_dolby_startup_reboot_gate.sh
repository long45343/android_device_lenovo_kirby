#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_dolby_startup_reboot_gate.sh --output-dir DIR [--serial SERIAL] [--cycles N] [--stable-seconds N]

Runs scoped-ADB reboot cycles and fails on Dolby Codec2 PID replacement,
default9 ownership mismatch, media crash evidence, or boot continuity loss.
EOF
}

serial="HA2C5K1V"
output_dir=""
cycles=5
stable_seconds=60
boot_timeout_seconds=240

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial) serial="$2"; shift 2 ;;
    --output-dir) output_dir="$2"; shift 2 ;;
    --cycles) cycles="$2"; shift 2 ;;
    --stable-seconds) stable_seconds="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$output_dir" ]]; then
  echo "--output-dir is required" >&2
  exit 2
fi

mkdir -p "$output_dir"
adb=(/usr/bin/adb -s "$serial")

device_value() {
  "${adb[@]}" shell "$1" 2>/dev/null | tr -d '\r'
}

for cycle in $(seq 1 "$cycles"); do
  cycle_dir="$output_dir/cycle${cycle}"
  mkdir -p "$cycle_dir"
  old_boot_id="$(device_value 'cat /proc/sys/kernel/random/boot_id')"
  "${adb[@]}" logcat -b crash -c >/dev/null 2>&1 || true
  reboot_epoch="$(date +%s)"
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
    printf 'status=fail\nreason=new_boot_timeout\n' > "$cycle_dir/result.env"
    exit 10
  fi

  printf 'elapsed_s\thost_epoch\tboot_completed\tnormal_init\tnormal_pid\tvision_pid\tmediaserver_pid\tsf_pid\tsystem_server_pid\tboot_id\n' > "$cycle_dir/boot_timeline.tsv"
  first_normal=""
  first_vision=""
  first_mediaserver=""
  complete_elapsed=""
  failure=""
  watch_start="$(date +%s)"

  for _ in $(seq 1 "$boot_timeout_seconds"); do
    now="$(date +%s)"
    elapsed=$((now - watch_start))
    row="$(device_value 'printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s" "$(getprop sys.boot_completed)" "$(getprop init.svc.vendor-dolby-media-c2-hal-1-0)" "$(pidof vendor.dolby.media.c2@1.0-service)" "$(pidof vendor.dolby.media.c2@1.0-service-vision)" "$(pidof mediaserver)" "$(pidof surfaceflinger)" "$(pidof system_server)" "$(cat /proc/sys/kernel/random/boot_id)"' || true)"
    printf '%s\t%s\t%s\n' "$elapsed" "$now" "$row" >> "$cycle_dir/boot_timeline.tsv"

    boot_completed="$(printf '%s' "$row" | cut -f1)"
    normal_init="$(printf '%s' "$row" | cut -f2)"
    normal_pid="$(printf '%s' "$row" | cut -f3)"
    vision_pid="$(printf '%s' "$row" | cut -f4)"
    mediaserver_pid="$(printf '%s' "$row" | cut -f5)"
    observed_boot_id="$(printf '%s' "$row" | cut -f8)"

    # adbd briefly re-enumerates during boot; an empty sample is transport loss,
    # not evidence that an already observed service disappeared.
    if [[ -z "$observed_boot_id" ]]; then
      sleep 1
      continue
    fi

    [[ -z "$normal_pid" || -n "$first_normal" ]] || first_normal="$normal_pid"
    [[ -z "$vision_pid" || -n "$first_vision" ]] || first_vision="$vision_pid"
    [[ -z "$mediaserver_pid" || -n "$first_mediaserver" ]] || first_mediaserver="$mediaserver_pid"

    if [[ -n "$first_normal" && "$normal_pid" != "$first_normal" ]]; then failure="normal_pid_changed"; break; fi
    if [[ -n "$first_vision" && "$vision_pid" != "$first_vision" ]]; then failure="vision_pid_changed"; break; fi
    if [[ -n "$first_mediaserver" && "$mediaserver_pid" != "$first_mediaserver" ]]; then failure="mediaserver_pid_changed"; break; fi
    if [[ -n "$observed_boot_id" && "$observed_boot_id" != "$new_boot_id" ]]; then failure="boot_id_changed"; break; fi

    if [[ "$boot_completed" == "1" && -z "$complete_elapsed" ]]; then
      complete_elapsed="$elapsed"
      if [[ -z "$normal_pid" || -z "$vision_pid" || -z "$mediaserver_pid" || "$normal_init" != "running" ]]; then
        failure="services_not_ready_at_boot_complete"
        break
      fi
      printf 'cycle=%s boot_complete_elapsed=%s normal=%s vision=%s mediaserver=%s\n' \
        "$cycle" "$elapsed" "$normal_pid" "$vision_pid" "$mediaserver_pid"
    fi

    if [[ -n "$complete_elapsed" && $elapsed -ge $((complete_elapsed + stable_seconds)) ]]; then
      break
    fi
    if (( elapsed > 0 && elapsed % 15 == 0 )); then
      printf 'cycle=%s elapsed=%s normal=%s vision=%s mediaserver=%s\n' \
        "$cycle" "$elapsed" "$normal_pid" "$vision_pid" "$mediaserver_pid"
    fi
    sleep 1
  done

  for _ in $(seq 1 30); do
    [[ "$("${adb[@]}" get-state 2>/dev/null || true)" != "device" ]] || break
    sleep 1
  done
  timeout 15s "${adb[@]}" logcat -b crash -d > "$cycle_dir/crash_buffer.txt"
  timeout 15s "${adb[@]}" logcat -b all -d -t 5000 \
    | rg -i 'dolby.media.c2|default9|IConfigurable|CANNOT LINK|Fatal signal|SIGSEGV|RefBase::decStrong' \
    > "$cycle_dir/focused_logcat.txt" || true
  "${adb[@]}" shell lshal 2>/dev/null \
    | rg 'android.hardware.media.c2@1.0::IComponentStore/default9' \
    > "$cycle_dir/default9_lshal.txt" || true
  "${adb[@]}" shell lshal 2>/dev/null \
    | rg 'android.hardware.media.c2@1.0::IComponentStore/dolby' \
    > "$cycle_dir/dolby_lshal.txt" || true

  final_normal="$(device_value 'pidof vendor.dolby.media.c2@1.0-service')"
  final_vision="$(device_value 'pidof vendor.dolby.media.c2@1.0-service-vision')"
  final_mediaserver="$(device_value 'pidof mediaserver')"
  default9_owner="$(awk 'NF {print $NF}' "$cycle_dir/default9_lshal.txt" | tail -n1)"
  dolby_owner="$(awk 'NF {print $NF}' "$cycle_dir/dolby_lshal.txt" | tail -n1)"

  if [[ -z "$failure" && -z "$complete_elapsed" ]]; then failure="boot_complete_timeout"; fi
  if [[ -z "$failure" && "$final_normal" != "$first_normal" ]]; then failure="normal_final_mismatch"; fi
  if [[ -z "$failure" && "$final_vision" != "$first_vision" ]]; then failure="vision_final_mismatch"; fi
  if [[ -z "$failure" && "$final_mediaserver" != "$first_mediaserver" ]]; then failure="mediaserver_final_mismatch"; fi
  if [[ -z "$failure" && "$default9_owner" != "$final_normal" ]]; then failure="default9_owner_mismatch"; fi
  if [[ -z "$failure" && "$dolby_owner" != "$final_vision" ]]; then failure="dolby_owner_mismatch"; fi
  if [[ -z "$failure" ]] && rg -qi \
      'vendor\.dolby\.media\.c2|Cmdline:.*mediaserver|Process:.*mediaserver|default9.*IConfigurable' \
      "$cycle_dir/crash_buffer.txt"; then
    failure="media_crash_buffer_nonzero"
  fi
  if [[ -z "$failure" ]] && rg -qi \
      'CANNOT LINK EXECUTABLE.*vendor\.dolby|Service .*vendor-dolby-media-c2.*exited|default9.*does not have IConfigurable' \
      "$cycle_dir/focused_logcat.txt"; then
    failure="media_focused_fatal_nonzero"
  fi

  if [[ -n "$failure" ]]; then
    printf 'status=fail\nreason=%s\ncycle=%s\nboot_id=%s\n' \
      "$failure" "$cycle" "$new_boot_id" > "$cycle_dir/result.env"
    exit 11
  fi

  printf 'status=pass\ncycle=%s\nboot_id=%s\nnormal_pid=%s\nvision_pid=%s\nmediaserver_pid=%s\ndefault9_owner=%s\ndolby_owner=%s\n' \
    "$cycle" "$new_boot_id" "$final_normal" "$final_vision" "$final_mediaserver" "$default9_owner" "$dolby_owner" \
    > "$cycle_dir/result.env"
  printf 'cycle=%s status=pass default9_owner=%s dolby_owner=%s\n' \
    "$cycle" "$default9_owner" "$dolby_owner"
done

printf 'status=pass\ncompleted_cycles=%s\nstable_seconds=%s\n' "$cycles" "$stable_seconds" \
  > "$output_dir/summary.env"
