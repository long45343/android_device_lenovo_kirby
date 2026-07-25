#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tb321fu_google_play_post_source_gki_session.sh SCENARIO [options]

Scenarios:
  plan
      Create an offline operator worksheet and command template. No adb.

  snapshot
      Read-only Google Play / GMS / locale / install-state snapshot.

  update-window
      Before/after snapshots around a human Play Store update attempt. If no
      real update is available, record pending_update_availability.

  install-window
      Before/after snapshots around a human Play Store new-install attempt for
      a low-risk package chosen by the operator.

Options:
  --serial SERIAL          Target adb serial. Default: HA2C5K1V.
  --artifact-dir DIR       Output artifact directory.
  --window-seconds N       Human-operation window. Default: 90.
  --dry-run                Print planned actions without using adb.
  -h, --help               Show this help.

This wrapper is the post-M8.601 Google Play language/install/update hardening
entry point. It does not launch Play Store, press keys, install packages by
itself, update packages by itself, clear app data, build, flash, reboot, toggle
adb root, modify metadata, or touch slot-B Recovery.
USAGE
}

if (($# < 1)); then
  usage >&2
  exit 2
fi

scenario="$1"
shift

case "$scenario" in
  plan|snapshot|update-window|install-window) ;;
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
window_seconds=90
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

if ! [[ "$window_seconds" =~ ^[0-9]+$ ]] || (( window_seconds < 1 )); then
  echo "--window-seconds must be a positive integer" >&2
  exit 2
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
collector="$repo_root/device/lenovo/kirby/tools/tb321fu_collect_play_install_state.sh"

if [[ -z "$artifact_dir" ]]; then
  safe_scenario="${scenario//-/_}"
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/google_play_post_source_gki_${safe_scenario}_$(date +%Y%m%d_%H%M%S)"
fi

planned_actions=""
device_mutation="none"
case "$scenario" in
  plan)
    planned_actions="write_operator_worksheet"
    ;;
  snapshot)
    planned_actions="read_only_play_gms_locale_install_snapshot"
    ;;
  update-window)
    planned_actions="before_snapshot,human_play_update_window,after_snapshot"
    device_mutation="human_play_store_update_attempt_only_if_real_update_available"
    ;;
  install-window)
    planned_actions="before_snapshot,human_play_store_new_install_window,after_snapshot"
    device_mutation="human_play_store_install_attempt_for_operator_chosen_low_risk_package"
    ;;
esac

if (( dry_run )); then
  cat <<EOF
dry_run=1
scenario=$scenario
serial=$serial
artifact_dir=$artifact_dir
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

if [[ ! -x "$collector" ]]; then
  echo "missing executable collector: $collector" >&2
  exit 2
fi

mkdir -p "$artifact_dir"

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'scenario=%s\n' "$scenario"
  printf 'serial=%s\n' "$serial"
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'window_seconds=%s\n' "$window_seconds"
  printf 'planned_actions=%s\n' "$planned_actions"
  printf 'device_mutation=%s\n' "$device_mutation"
} > "$artifact_dir/session_config.env"

cat > "$artifact_dir/human_play_result_template.env" <<'EOF'
# Fill after the human Play Store operation.
# Allowed status values: pass, pending, fail, blocked.
# Preferred transfer target:
#   <closure_packet>/google_play_language_install_update/human_play_result_template.env
# This template is consumed by the final closure audit through
# --google-play-artifact <closure_packet>/google_play_language_install_update.
# Keep real_update_available/update_attempted/update_result pending until Play
# actually offers and completes an installed-app update.
system_language_japanese=pending
play_store_ui_japanese=pending
new_install_attempted=pending
new_install_result=pending
new_install_package_observed=pending
real_update_available=pending
update_attempted=pending
update_result=pending
updated_package_observed=pending
update_version_before_observed=pending
update_version_after_observed=pending
account_network_state_summary=
notes=
EOF

window() {
  local message="$1"
  local remaining="$window_seconds"
  printf '%s\n' "$message; collector waits ${window_seconds}s" | tee -a "$artifact_dir/operator_log.txt"
  while (( remaining > 0 )); do
    local step=5
    if (( remaining < step )); then
      step="$remaining"
    fi
    sleep "$step"
    remaining=$((remaining - step))
    if (( remaining > 0 )); then
      printf '%ss remaining\n' "$remaining" | tee -a "$artifact_dir/operator_log.txt"
    fi
  done
  printf 'window closed\n' | tee -a "$artifact_dir/operator_log.txt"
}

collect() {
  local name="$1"
  "$collector" "$serial" "$artifact_dir/$name" > "$artifact_dir/$name.stdout" 2> "$artifact_dir/$name.stderr"
}

exit_code=0
case "$scenario" in
  plan)
    cat > "$artifact_dir/operator_workflow.md" <<'EOF'
# TB321FU post-source-GKI Google Play hardening worksheet

Use `snapshot` for current state:

```bash
device/lenovo/kirby/tools/tb321fu_google_play_post_source_gki_session.sh \
  snapshot \
  --serial HA2C5K1V \
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/google_play_post_source_gki_snapshot_<stamp>
```

Use `update-window` only when Play Store shows an actual app update:

```bash
device/lenovo/kirby/tools/tb321fu_google_play_post_source_gki_session.sh \
  update-window \
  --serial HA2C5K1V \
  --window-seconds 90 \
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/google_play_post_source_gki_update_<stamp>
```

If no update is available, record `real_update_available=pending` and
`update_result=pending` in `human_play_result_template.env`. Do not mark update
hardening pass.

Use `install-window` only for a low-risk package chosen by the operator:

```bash
device/lenovo/kirby/tools/tb321fu_google_play_post_source_gki_session.sh \
  install-window \
  --serial HA2C5K1V \
  --window-seconds 90 \
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/google_play_post_source_gki_install_<stamp>
```
EOF
    ;;
  snapshot)
    collect snapshot || exit_code=$?
    ;;
  update-window)
    collect before_update || exit_code=$?
    if (( exit_code == 0 )); then
      window "Use Play Store to check for an actual app update. If an update exists, update one app and leave Play Store/result visible. If none exists, leave the update screen visible."
      collect after_update || exit_code=$?
    fi
    ;;
  install-window)
    collect before_install || exit_code=$?
    if (( exit_code == 0 )); then
      window "Use Play Store to install one low-risk package selected by the operator, then leave Play Store/result visible."
      collect after_install || exit_code=$?
    fi
    ;;
esac

classification="google_play_post_source_gki_${scenario}_ready"
if [[ "$scenario" != "plan" ]]; then
  classification="google_play_post_source_gki_${scenario}_collected"
fi
if (( exit_code != 0 )); then
  classification="google_play_post_source_gki_${scenario}_nonzero"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "$classification"
  printf 'exit_code=%s\n' "$exit_code"
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'scenario=%s\n' "$scenario"
  printf 'serial=%s\n' "$serial"
  printf 'human_play_result_template=%s\n' "$artifact_dir/human_play_result_template.env"
  printf 'failure_triage_command=device/lenovo/kirby/tools/tb321fu_google_play_failure_triage.sh --artifact-dir %s\n' "$artifact_dir"
  printf 'closure_packet_target=google_play_language_install_update/\n'
  printf 'closure_audit_arg=--google-play-artifact <closure_packet>/google_play_language_install_update\n'
  printf 'real_update_availability_required=1\n'
} > "$artifact_dir/summary.txt"

cat "$artifact_dir/summary.txt"
exit "$exit_code"
