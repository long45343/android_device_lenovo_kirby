#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tb321fu_drminfo_post_source_gki_visual_session.sh [options]

Options:
  --serial SERIAL          Target adb serial. Default: HA2C5K1V.
  --artifact-dir DIR       Output artifact directory.
  --collect-only           Do not launch DRM Info; collect current state only.
  --allow-prime-interrupt  Allow launching DRM Info while Prime PlayerActivity
                           is foreground. Default is to refuse.
  --dry-run                Print planned actions without using adb.
  -h, --help               Show this help.

This wrapper is the post-M8.601 DRM Info / Widevine hardening entry point. It
preserves the Prime Video protected-playback boundary, records adb-root state,
delegates Chimera/DRM collection to tb321fu_collect_drminfo_ads_dynamite.sh,
and creates a human visual-confirmation template.

It does not build, flash, reboot, toggle adb root, clear app data, clear GMS
data, modify metadata, or touch slot-B Recovery.
USAGE
}

serial="HA2C5K1V"
artifact_dir=""
collect_only=0
allow_prime_interrupt=0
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
    --collect-only)
      collect_only=1
      shift
      ;;
    --allow-prime-interrupt)
      allow_prime_interrupt=1
      shift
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

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
collector="$repo_root/device/lenovo/kirby/tools/tb321fu_collect_drminfo_ads_dynamite.sh"

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/drminfo_post_source_gki_visual_$(date +%Y%m%d_%H%M%S)"
fi

if (( dry_run )); then
  cat <<EOF
dry_run=1
serial=$serial
artifact_dir=$artifact_dir
collect_only=$collect_only
allow_prime_interrupt=$allow_prime_interrupt
planned_actions=record_root_focus_state,run_drminfo_ads_dynamite_collector,write_visual_confirmation_template,write_summary
device_mutation=drm_info_launch_only_unless_collect_only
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

if [[ ! -x "$collector" ]]; then
  echo "missing executable collector: $collector" >&2
  exit 2
fi

mkdir -p "$artifact_dir"

adb_cmd=(adb -s "$serial")

capture() {
  local out="$1"
  shift
  set +e
  "$@" > "$out" 2>&1
  local rc="$?"
  set -e
  printf '%s.rc=%s\n' "$(basename "$out")" "$rc" >> "$artifact_dir/capture_status.txt"
  return 0
}

capture "$artifact_dir/adb_state.txt" "${adb_cmd[@]}" get-state
capture "$artifact_dir/pre_state.txt" "${adb_cmd[@]}" shell '
date -Is
printf "sys.boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "service.adb.root=%s\n" "$(getprop service.adb.root)"
printf "id=%s\n" "$(id)"
printf "getenforce=%s\n" "$(getenforce)"
printf "window_focus=\n"
dumpsys window | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" | head -n 40 || true
printf "activity_focus=\n"
dumpsys activity activities | grep -E "topResumedActivity|ResumedActivity|mResumedActivity" | head -n 40 || true
'

collector_args=()
if (( collect_only == 0 )); then
  collector_args+=(--launch)
fi
if (( allow_prime_interrupt )); then
  collector_args+=(--allow-prime-interrupt)
fi

collector_exit_code=0
collector_stdout="$artifact_dir/collector_stdout.txt"
if "$collector" "${collector_args[@]}" "$serial" "$artifact_dir/collector" > "$collector_stdout" 2> "$artifact_dir/collector_stderr.txt"; then
  collector_exit_code=0
else
  collector_exit_code=$?
fi

capture "$artifact_dir/post_state.txt" "${adb_cmd[@]}" shell '
date -Is
printf "sys.boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "service.adb.root=%s\n" "$(getprop service.adb.root)"
printf "window_focus=\n"
dumpsys window | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" | head -n 40 || true
printf "activity_focus=\n"
dumpsys activity activities | grep -E "topResumedActivity|ResumedActivity|mResumedActivity" | head -n 40 || true
'

collector_summary="$artifact_dir/collector/summary.txt"
collector_classification="missing"
collector_next_action="missing"
if [[ -f "$collector_summary" ]]; then
  collector_classification="$(sed -n 's/^classification=//p' "$collector_summary" | tail -1)"
  collector_next_action="$(sed -n 's/^next_action=//p' "$collector_summary" | tail -1)"
fi

cat > "$artifact_dir/human_visual_confirmation_template.env" <<'EOF'
# Fill these after looking at the device screen.
# Allowed values: pass, pending, fail.
# Preferred transfer target:
#   <closure_packet>/drminfo/human_visual_confirmation_template.env
# This template is consumed by the final closure audit through
# --drminfo-artifact <closure_packet>/drminfo.
drminfo_app_visible=pending
widevine_entry_visible=pending
security_level_recorded=pending
widevine_security_level_value=pending
hdcp_info_recorded=pending
hdcp_level_value=pending
no_blank_or_broken_ui=pending
notes=
EOF

classification="drminfo_post_source_gki_visual_pending_human"
if [[ "$collector_classification" == "drminfo_launch_refused_prime_foreground" ]]; then
  classification="drminfo_post_source_gki_refused_prime_foreground"
elif (( collector_exit_code != 0 )); then
  classification="drminfo_post_source_gki_collector_nonzero"
elif [[ "$collector_classification" == "drminfo_ads_dynamite_launch_positive" ]]; then
  classification="drminfo_post_source_gki_launch_positive_visual_pending"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "$classification"
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'serial=%s\n' "$serial"
  printf 'collect_only=%s\n' "$collect_only"
  printf 'allow_prime_interrupt=%s\n' "$allow_prime_interrupt"
  printf 'collector_exit_code=%s\n' "$collector_exit_code"
  printf 'collector_artifact=%s\n' "$artifact_dir/collector"
  printf 'collector_classification=%s\n' "$collector_classification"
  printf 'collector_next_action=%s\n' "$collector_next_action"
  printf 'human_visual_confirmation_template=%s\n' "$artifact_dir/human_visual_confirmation_template.env"
  printf 'failure_triage_command=device/lenovo/kirby/tools/tb321fu_drminfo_failure_triage.sh --artifact-dir %s\n' "$artifact_dir"
  printf 'closure_packet_target=drminfo/\n'
  printf 'closure_audit_arg=--drminfo-artifact <closure_packet>/drminfo\n'
} > "$artifact_dir/summary.txt"

cat "$artifact_dir/summary.txt"

case "$classification" in
  drminfo_post_source_gki_refused_prime_foreground)
    exit 20
    ;;
  drminfo_post_source_gki_collector_nonzero)
    exit 1
    ;;
  *)
    exit 0
    ;;
esac
