#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tb321fu_power_thermal_post_source_gki_session.sh SCENARIO [options]

Scenarios:
  baseline
      Read-only thermal/power/process snapshot.

  thermal-watch
      Compact read-only thermal/power/process watch for a fixed duration.

  charging-watch
      Compact read-only awake charging and thermal watch. Fails closed if the
      external power source or charging/full state disappears.

  suspend-resume
      Human-operated sleep/wake window with before/after power/Hall snapshots.

  folio-close-open
      Human-operated folio close/open windows with before/closed/opened
      power/Hall snapshots.

  youtube-watch
      Read-only watch while the human keeps YouTube playing in the target mode.

Options:
  --serial SERIAL          Target adb serial. Default: HA2C5K1V.
  --artifact-dir DIR       Output artifact directory.
  --watch-seconds N        Watch duration for thermal-watch/youtube-watch.
                           Default: 600.
  --sample-interval N      Compact sample interval for thermal/charging watch,
                           or sample interval for youtube-watch. Default: 10.
  --window-seconds N       Human-operation window for suspend/folio lanes.
                           Default: 30.
  --dry-run                Print planned actions without using adb.
  -h, --help               Show this help.

This wrapper is the post-M8.601 power / thermal / charging / suspend-resume
hardening entry point. It does not build, flash, reboot, toggle adb root, clear
logcat globally, change properties, wipe data, modify metadata, or touch slot-B
Recovery. Scenarios that need physical operation wait for the human instead of
issuing input key events.
USAGE
}

if (($# < 1)); then
  usage >&2
  exit 2
fi

scenario="$1"
shift

case "$scenario" in
  baseline|thermal-watch|charging-watch|suspend-resume|folio-close-open|youtube-watch) ;;
  -h|--help)
    usage
    exit 0
    ;;
  *)
    echo "unknown scenario: $scenario" >&2
    usage >&2
    exit 2
    ;;
esac

serial="HA2C5K1V"
artifact_dir=""
watch_seconds=600
sample_interval=10
window_seconds=30
dry_run=0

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
    --watch-seconds)
      watch_seconds="${2:?missing value for --watch-seconds}"
      shift 2
      ;;
    --sample-interval)
      sample_interval="${2:?missing value for --sample-interval}"
      shift 2
      ;;
    --window-seconds)
      window_seconds="${2:?missing value for --window-seconds}"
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
      echo "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

for value_name in watch_seconds sample_interval window_seconds; do
  value="${!value_name}"
  if ! [[ "$value" =~ ^[0-9]+$ ]] || (( value < 1 )); then
    echo "$value_name must be a positive integer" >&2
    exit 2
  fi
done

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
thermal_collector="$repo_root/device/lenovo/kirby/tools/tb321fu_collect_thermal_runaway_state.sh"
longrun_collector="$repo_root/device/lenovo/kirby/tools/tb321fu_power_thermal_longrun_collect.sh"
youtube_watch="$repo_root/device/lenovo/kirby/tools/tb321fu_youtube_audio_stall_watch.sh"
power_folio_lane="$repo_root/device/lenovo/kirby/tools/tb321fu_power_folio_lane.sh"

if [[ -z "$artifact_dir" ]]; then
  safe_scenario="${scenario//-/_}"
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/power_thermal_post_source_gki_${safe_scenario}_$(date +%Y%m%d_%H%M%S)"
fi

case "$scenario" in
  baseline)
    planned_actions="thermal_power_snapshot"
    device_mutation="none"
    ;;
  thermal-watch)
    planned_actions="compact_thermal_power_watch_with_start_end_full_snapshots"
    device_mutation="none"
    ;;
  charging-watch)
    planned_actions="compact_awake_charging_thermal_watch_with_start_end_full_snapshots"
    device_mutation="none"
    ;;
  suspend-resume)
    planned_actions="human_sleep_wake_window,power_hall_before_after"
    device_mutation="human_physical_sleep_wake_only"
    ;;
  folio-close-open)
    planned_actions="human_folio_close_open_windows,power_hall_before_closed_opened"
    device_mutation="human_physical_folio_only"
    ;;
  youtube-watch)
    planned_actions="youtube_audio_stall_watch_while_human_keeps_playback_running"
    device_mutation="none"
    ;;
esac

if (( dry_run )); then
  cat <<EOF
dry_run=1
scenario=$scenario
serial=$serial
artifact_dir=$artifact_dir
watch_seconds=$watch_seconds
sample_interval=$sample_interval
window_seconds=$window_seconds
planned_actions=$planned_actions
device_mutation=$device_mutation
build=none
flash=none
reboot=none
root_toggle=none
data_clear=none
metadata=none
slot_b_recovery=untouched
EOF
  exit 0
fi

for tool in "$thermal_collector" "$longrun_collector" "$youtube_watch" "$power_folio_lane"; do
  if [[ ! -x "$tool" ]]; then
    echo "missing executable tool: $tool" >&2
    exit 2
  fi
done

mkdir -p "$artifact_dir"

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'scenario=%s\n' "$scenario"
  printf 'serial=%s\n' "$serial"
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'watch_seconds=%s\n' "$watch_seconds"
  printf 'sample_interval=%s\n' "$sample_interval"
  printf 'window_seconds=%s\n' "$window_seconds"
  printf 'planned_actions=%s\n' "$planned_actions"
  printf 'device_mutation=%s\n' "$device_mutation"
} > "$artifact_dir/session_config.env"

cat > "$artifact_dir/human_closure_result.env" <<'EOF'
# Fill after reviewing the power / thermal / charging / suspend-resume
# artifacts needed for final closure.
# Preferred transfer target:
#   <closure_packet>/power_thermal/human_closure_result.env
# This template is consumed by the final closure audit through
# --power-artifact <closure_packet>/power_thermal.
closure_status=pending
baseline_snapshot_positive=pending
baseline_duration_observed=pending
thermal_watch_positive=pending
thermal_watch_duration_observed=pending
thermal_state_observed=pending
charging_observation_positive=pending
charging_duration_observed=pending
battery_delta_observed=pending
suspend_resume_positive=pending
suspend_resume_cycle_count_observed=pending
folio_repeated_close_open_positive=pending
folio_close_open_cycle_count_observed=pending
no_abnormal_heat=pending
no_unexpected_reboot=pending
no_static_or_blackout=pending
artifact_notes=
human_notes=
EOF

exit_code=0
scenario_artifact=""
case "$scenario" in
  baseline)
    scenario_artifact="$artifact_dir/thermal_baseline"
    "$thermal_collector" "$serial" "$artifact_dir/thermal_baseline" 0 \
      > "$artifact_dir/thermal_baseline.stdout" 2> "$artifact_dir/thermal_baseline.stderr" || exit_code=$?
    ;;
  thermal-watch)
    scenario_artifact="$artifact_dir/thermal_watch"
    "$longrun_collector" \
      --serial "$serial" \
      --artifact-dir "$artifact_dir/thermal_watch" \
      --mode thermal \
      --watch-seconds "$watch_seconds" \
      --sample-interval "$sample_interval" \
      > "$artifact_dir/thermal_watch.stdout" 2> "$artifact_dir/thermal_watch.stderr" || exit_code=$?
    ;;
  charging-watch)
    scenario_artifact="$artifact_dir/charging_watch"
    "$longrun_collector" \
      --serial "$serial" \
      --artifact-dir "$artifact_dir/charging_watch" \
      --mode charging \
      --watch-seconds "$watch_seconds" \
      --sample-interval "$sample_interval" \
      > "$artifact_dir/charging_watch.stdout" 2> "$artifact_dir/charging_watch.stderr" || exit_code=$?
    ;;
  suspend-resume)
    scenario_artifact="$artifact_dir/suspend_resume"
    "$power_folio_lane" suspend-resume \
      --serial "$serial" \
      --artifact-dir "$artifact_dir/suspend_resume" \
      --window-seconds "$window_seconds" \
      > "$artifact_dir/suspend_resume.stdout" 2> "$artifact_dir/suspend_resume.stderr" || exit_code=$?
    ;;
  folio-close-open)
    scenario_artifact="$artifact_dir/folio_close_open"
    "$power_folio_lane" folio-close-open \
      --serial "$serial" \
      --artifact-dir "$artifact_dir/folio_close_open" \
      --window-seconds "$window_seconds" \
      > "$artifact_dir/folio_close_open.stdout" 2> "$artifact_dir/folio_close_open.stderr" || exit_code=$?
    ;;
  youtube-watch)
    scenario_artifact="$artifact_dir/youtube_watch"
    "$youtube_watch" \
      --serial "$serial" \
      --artifact-dir "$artifact_dir/youtube_watch" \
      --watch-seconds "$watch_seconds" \
      --sample-interval "$sample_interval" \
      > "$artifact_dir/youtube_watch.stdout" 2> "$artifact_dir/youtube_watch.stderr" || exit_code=$?
    ;;
esac

classification="power_thermal_post_source_gki_${scenario}_collected"
if (( exit_code != 0 )); then
  classification="power_thermal_post_source_gki_${scenario}_nonzero"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "$classification"
  printf 'exit_code=%s\n' "$exit_code"
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'scenario=%s\n' "$scenario"
  printf 'serial=%s\n' "$serial"
  printf 'planned_actions=%s\n' "$planned_actions"
  printf 'device_mutation=%s\n' "$device_mutation"
  printf 'scenario_artifact=%s\n' "$scenario_artifact"
  printf 'human_closure_result=%s\n' "$artifact_dir/human_closure_result.env"
  printf 'failure_triage_command=device/lenovo/kirby/tools/tb321fu_power_thermal_failure_triage.sh --artifact-dir %s\n' "$artifact_dir"
  printf 'closure_packet_target=power_thermal/\n'
  printf 'closure_audit_arg=--power-artifact <closure_packet>/power_thermal\n'
} > "$artifact_dir/summary.txt"

cat "$artifact_dir/summary.txt"
exit "$exit_code"
