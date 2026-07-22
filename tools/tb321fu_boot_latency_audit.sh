#!/usr/bin/env bash
set -euo pipefail

serial="HA2C5K1V"
output_dir=""
visual_timestamps=""
adb_root=0
restore_unroot=1

usage() {
  cat <<'EOF'
Usage: tb321fu_boot_latency_audit.sh [options]

Collect a read-only PERF-001 boot-latency snapshot from the current TB321FU
Android boot. The helper does not reboot, flash, sideload, clear dmesg, or
perform any physical-operation step.

Options:
  --serial SERIAL              ADB serial. Default: HA2C5K1V.
  --output-dir DIR             Artifact directory. Default: timestamped dir.
  --visual-timestamps FILE     Optional key=value file with human/video times:
                               lenovo_logo_first_epoch=<seconds>
                               bootanimation_first_epoch=<seconds>
                               lockscreen_first_epoch=<seconds>
  --adb-root                   Temporarily restart adbd as root for dmesg.
  --no-restore-unroot          Leave adbd in its post-collection root state.
  -h, --help                   Show this help.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing --serial value}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing --output-dir value}"
      shift 2
      ;;
    --visual-timestamps)
      visual_timestamps="${2:?missing --visual-timestamps value}"
      shift 2
      ;;
    --adb-root)
      adb_root=1
      shift
      ;;
    --no-restore-unroot)
      restore_unroot=0
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$output_dir" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9422_perf001_boot_latency_audit_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$output_dir"

adb_cmd=(adb -s "$serial")

adb_capture() {
  local name="$1"
  shift
  "${adb_cmd[@]}" "$@" >"$output_dir/$name" 2>&1 || true
}

adb_shell_capture() {
  local name="$1"
  shift
  "${adb_cmd[@]}" shell "$@" >"$output_dir/$name" 2>&1 || true
}

kv_from_file() {
  local key="$1" file="$2"
  awk -F= -v k="$key" '$1 == k { print $2; exit }' "$file" 2>/dev/null || true
}

float_delta() {
  local start="$1" end="$2"
  if [[ -z "$start" || -z "$end" ]]; then
    printf 'missing'
    return
  fi
  awk -v s="$start" -v e="$end" 'BEGIN { printf "%.3f", e - s }'
}

first_marker_time() {
  local marker="$1"
  awk -F '\t' -v m="$marker" '$2 == m { print $1; exit }' "$output_dir/bootmarks.tsv" 2>/dev/null || true
}

host_start_epoch="$(date +%s.%N)"
host_start_iso="$(date -Iseconds)"

adb_capture adb_devices.txt devices
adb_capture wait_for_device.txt wait-for-device
adb_shell_capture pre_root_state.txt 'printf "uid=%s\n" "$(id -u)"; getprop sys.boot_completed; getprop service.adb.root'

initial_root="$(awk -F= '$1 == "uid" { print $2; exit }' "$output_dir/pre_root_state.txt" 2>/dev/null || true)"
root_action="none"
if (( adb_root )); then
  root_action="attempted"
  adb_capture adb_root.txt root
  adb_capture wait_for_device_after_root.txt wait-for-device
fi

adb_shell_capture runtime_state.txt '
printf "uid=%s\n" "$(id -u)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "bootanim=%s\n" "$(getprop init.svc.bootanim)"
printf "surfaceflinger=%s\n" "$(getprop init.svc.surfaceflinger)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "bootreason=%s\n" "$(getprop ro.boot.bootreason)"
printf "sys_boot_reason=%s\n" "$(getprop sys.boot.reason)"
printf "adb_root=%s\n" "$(getprop service.adb.root)"
printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
printf "uptime_seconds=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
printf "surfaceflinger_pid=%s\n" "$(pidof surfaceflinger 2>/dev/null)"
printf "bootanimation_pid=%s\n" "$(pidof bootanimation 2>/dev/null)"
printf "system_server_pid=%s\n" "$(pidof system_server 2>/dev/null)"
'

adb_shell_capture getprop_boot_focus.txt 'getprop | grep -E "^\[(init\.svc\.bootanim|init\.svc\.surfaceflinger|sys\.boot_completed|ro\.boot\.slot_suffix|ro\.boot\.bootreason|sys\.boot\.reason|service\.adb\.root)\]" | sort'

runtime_boot_completed="$(kv_from_file boot_completed "$output_dir/runtime_state.txt")"
runtime_bootanim="$(kv_from_file bootanim "$output_dir/runtime_state.txt")"
runtime_uid="$(kv_from_file uid "$output_dir/runtime_state.txt")"

dmesg_collection="skipped_requires_root"
if [[ "${runtime_uid:-missing}" == "0" ]]; then
  dmesg_collection="collected"
  adb_shell_capture dmesg_raw.txt dmesg
  adb_shell_capture dmesg_time.txt 'dmesg -T'
else
  cat >"$output_dir/dmesg_raw.txt" <<'EOF'
skipped=nonroot_helper_does_not_read_dmesg
reason=reading_dmesg_from_nonroot_shell_creates_shell_syslog_read_AVC_noise
rerun_with=--adb-root
EOF
  cp "$output_dir/dmesg_raw.txt" "$output_dir/dmesg_time.txt"
fi

sed -nE 's/^\[[[:space:]]*([0-9]+(\.[0-9]+)?)\].*TB321FU_BOOTMARK:([^[:space:]]+)[[:space:]]*(.*)$/\1\t\3\t\4/p' \
  "$output_dir/dmesg_raw.txt" >"$output_dir/bootmarks.tsv" 2>/dev/null || true

{
  printf 'marker_uptime_s\tmarker\tdetail\n'
  cat "$output_dir/bootmarks.tsv"
} >"$output_dir/bootmarks_with_header.tsv"

awk -F '\t' '
  NF >= 2 {
    if (!first[$2]) first[$2] = $1
    last[$2] = $1
    count[$2]++
  }
  END {
    print "marker\tfirst_uptime_s\tlast_uptime_s\tcount"
    for (m in count) {
      print m "\t" first[m] "\t" last[m] "\t" count[m]
    }
  }
' "$output_dir/bootmarks.tsv" | sort >"$output_dir/bootmark_summary.tsv"

first_bootmark="$(awk -F '\t' 'NF >= 2 { print $1; exit }' "$output_dir/bootmarks.tsv" 2>/dev/null || true)"
class_main="$(first_marker_time SECOND_STAGE_BEFORE_CLASS_START_MAIN)"
surfaceflinger_running="$(first_marker_time SURFACEFLINGER_RUNNING)"
bootanim_running="$(first_marker_time BOOTANIMATION_RUNNING)"
bootanim_stopped="$(first_marker_time BOOTANIMATION_STOPPED)"
boot_completed_marker="$(first_marker_time SYS_BOOT_COMPLETED_PROPERTY)"
if [[ -z "$boot_completed_marker" ]]; then
  boot_completed_marker="$(first_marker_time POST_FS_DATA_DONE)"
fi

visual_logo_epoch=""
visual_bootanim_epoch=""
visual_lockscreen_epoch=""
visual_status="not_provided"
if [[ -n "$visual_timestamps" ]]; then
  cp "$visual_timestamps" "$output_dir/visual_timestamps.env"
  visual_logo_epoch="$(kv_from_file lenovo_logo_first_epoch "$visual_timestamps")"
  visual_bootanim_epoch="$(kv_from_file bootanimation_first_epoch "$visual_timestamps")"
  visual_lockscreen_epoch="$(kv_from_file lockscreen_first_epoch "$visual_timestamps")"
  visual_status="provided"
fi

logo_to_bootanim_visual_s="$(float_delta "$visual_logo_epoch" "$visual_bootanim_epoch")"
bootanim_to_lockscreen_visual_s="$(float_delta "$visual_bootanim_epoch" "$visual_lockscreen_epoch")"
class_main_to_bootanim_marker_s="$(float_delta "$class_main" "$bootanim_running")"
surfaceflinger_to_bootanim_marker_s="$(float_delta "$surfaceflinger_running" "$bootanim_running")"
bootanim_duration_marker_s="$(float_delta "$bootanim_running" "$bootanim_stopped")"
first_bootmark_to_boot_completed_marker_s="$(float_delta "$first_bootmark" "$boot_completed_marker")"

early_boot_marker_window="present"
if [[ -z "$class_main" && -z "$surfaceflinger_running" && -z "$bootanim_running" ]]; then
  early_boot_marker_window="missing_current_dmesg_ring"
fi

classification="perf001_boot_latency_snapshot_collected"
if [[ "$runtime_boot_completed" != "1" ]]; then
  classification="perf001_boot_latency_snapshot_boot_incomplete"
elif [[ "$dmesg_collection" != "collected" ]]; then
  classification="perf001_boot_latency_snapshot_dmesg_requires_adb_root"
elif [[ ! -s "$output_dir/bootmarks.tsv" ]]; then
  classification="perf001_boot_latency_snapshot_missing_bootmarks"
elif [[ "$early_boot_marker_window" != "present" ]]; then
  classification="perf001_boot_latency_snapshot_early_marker_window_missing_visual_pending"
elif [[ "$visual_status" != "provided" ]]; then
  classification="perf001_boot_latency_snapshot_visual_pending"
fi

cat >"$output_dir/summary.env" <<EOF
classification=$classification
serial=$serial
host_start_epoch=$host_start_epoch
host_start_iso=$host_start_iso
root_action=$root_action
initial_uid=${initial_root:-missing}
runtime_uid=${runtime_uid:-missing}
runtime_boot_completed=${runtime_boot_completed:-missing}
runtime_bootanim=${runtime_bootanim:-missing}
dmesg_collection=$dmesg_collection
bootmark_count=$(wc -l <"$output_dir/bootmarks.tsv" | tr -d ' ')
first_bootmark_uptime_s=${first_bootmark:-missing}
early_boot_marker_window=$early_boot_marker_window
class_start_main_uptime_s=${class_main:-missing}
surfaceflinger_running_uptime_s=${surfaceflinger_running:-missing}
bootanimation_running_uptime_s=${bootanim_running:-missing}
bootanimation_stopped_uptime_s=${bootanim_stopped:-missing}
boot_completed_marker_uptime_s=${boot_completed_marker:-missing}
class_start_main_to_bootanimation_marker_s=$class_main_to_bootanim_marker_s
surfaceflinger_to_bootanimation_marker_s=$surfaceflinger_to_bootanim_marker_s
bootanimation_duration_marker_s=$bootanim_duration_marker_s
first_bootmark_to_boot_completed_marker_s=$first_bootmark_to_boot_completed_marker_s
visual_timestamps=$visual_status
logo_to_bootanimation_visual_s=$logo_to_bootanim_visual_s
bootanimation_to_lockscreen_visual_s=$bootanim_to_lockscreen_visual_s
planned_physical_operations=none
planned_reboot_operations=none
EOF

if (( adb_root && restore_unroot )) && [[ "${initial_root:-missing}" != "0" ]]; then
  adb_capture adb_unroot.txt unroot
  adb_capture wait_for_device_after_unroot.txt wait-for-device
  adb_shell_capture post_unroot_state.txt 'printf "uid=%s\n" "$(id -u)"; getprop service.adb.root; getprop sys.boot_completed'
fi

printf '%s\n' "$output_dir"
cat "$output_dir/summary.env"
