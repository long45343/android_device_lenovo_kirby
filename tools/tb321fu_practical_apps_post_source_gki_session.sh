#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tb321fu_practical_apps_post_source_gki_session.sh SCENARIO [options]

Scenarios:
  plan
      Create an offline operator worksheet and command template. No adb.

  resolve
      Resolve the practical app package set on the current runtime.

  collect
      Read-only app compatibility snapshot for one package, or broad app state
      when --package is omitted.

  launch
      Before/after human app launch lane for one package.

  network
      Before/after human app network-use lane for one package.

  media
      Before/after human app media-use lane for one package. Refuses Prime
      Video packages by default to avoid mixing protected playback.

  background
      Before/after human app background/resume/notification-like lane for one
      package.

  triage
      Generate practical-app regression triage from collected app_matrix
      artifacts.

Options:
  --serial SERIAL              Target adb serial. Default: HA2C5K1V.
  --artifact-dir DIR           Output artifact directory.
  --artifact-root DIR          Artifact root for generated lanes/triage.
                               Default: /mnt/ssd2/tb321fu_image_backups.
  --package PACKAGE            Focus package for collect/launch/network/media/
                               background. Repeat for collect only.
  --representative-packages P  Space/comma separated expected packages for
                               triage, or explicit package set for plan text.
  --window-seconds N           Human-operation window. Default: 45.
  --since TEXT                 Triage artifact directory lower bound.
  --allow-prime-media          Permit media scenario for Prime package. Use only
                               for deliberate non-protected Prime UI/media work;
                               protected playback must use the Prime runbook.
  --dry-run                    Print planned actions without using adb.
  -h, --help                   Show this help.

This wrapper is the post-M8.601 representative practical-app hardening entry
point. It coordinates existing package resolution, app matrix, app compatibility,
and triage tools while keeping Prime Video protected playback separate.

It does not build, flash, reboot, toggle adb root, clear app data, clear logcat
globally, modify metadata, or touch slot-B Recovery.
USAGE
}

if (($# < 1)); then
  usage >&2
  exit 2
fi

scenario="$1"
shift

case "$scenario" in
  plan|resolve|collect|launch|network|media|background|triage) ;;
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
artifact_root="/mnt/ssd2/tb321fu_image_backups"
artifact_dir=""
representative_packages=""
window_seconds=45
since=""
allow_prime_media=0
dry_run=0
packages=()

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
    --artifact-root)
      artifact_root="${2:?missing value for --artifact-root}"
      shift 2
      ;;
    --package)
      packages+=("${2:?missing value for --package}")
      shift 2
      ;;
    --representative-packages)
      representative_packages="${2:?missing value for --representative-packages}"
      shift 2
      ;;
    --window-seconds)
      window_seconds="${2:?missing value for --window-seconds}"
      shift 2
      ;;
    --since)
      since="${2:?missing value for --since}"
      shift 2
      ;;
    --allow-prime-media)
      allow_prime_media=1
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

if ! [[ "$window_seconds" =~ ^[0-9]+$ ]] || (( window_seconds < 1 )); then
  echo "--window-seconds must be a positive integer" >&2
  exit 2
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
resolver="$repo_root/device/lenovo/kirby/tools/tb321fu_practical_app_package_resolve.py"
app_collector="$repo_root/device/lenovo/kirby/tools/tb321fu_app_compat_collect.py"
app_matrix_lane="$repo_root/device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh"
triage="$repo_root/device/lenovo/kirby/tools/tb321fu_practical_app_regression_triage.py"
wrapper_source="$repo_root/device/lenovo/kirby/tools/tb321fu_practical_apps_post_source_gki_session.sh"

if [[ -z "$artifact_dir" ]]; then
  safe_scenario="${scenario//-/_}"
  artifact_dir="$artifact_root/practical_apps_post_source_gki_${safe_scenario}_$(date +%Y%m%d_%H%M%S)"
fi

is_prime_package() {
  case "$1" in
    com.amazon.avod.thirdpartyclient|com.amazon.avod)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

lane_scenario=""
case "$scenario" in
  launch) lane_scenario="representative-app-launch" ;;
  network) lane_scenario="representative-app-network" ;;
  media) lane_scenario="representative-app-media" ;;
  background) lane_scenario="representative-app-background" ;;
esac

planned_actions=""
device_mutation="none"
case "$scenario" in
  plan)
    planned_actions="write_operator_worksheet"
    ;;
  resolve)
    planned_actions="resolve_practical_app_packages"
    ;;
  collect)
    planned_actions="read_only_app_compat_snapshot"
    ;;
  launch|network|media|background)
    planned_actions="before_snapshot,human_${scenario}_window,after_snapshot"
    device_mutation="human_app_operation_only"
    ;;
  triage)
    planned_actions="offline_regression_triage"
    ;;
esac

if (( dry_run )); then
  cat <<EOF
dry_run=1
scenario=$scenario
serial=$serial
artifact_dir=$artifact_dir
artifact_root=$artifact_root
packages=${packages[*]:-}
representative_packages=$representative_packages
window_seconds=$window_seconds
since=$since
allow_prime_media=$allow_prime_media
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

for tool in "$resolver" "$app_collector" "$app_matrix_lane" "$triage"; do
  if [[ ! -f "$tool" ]]; then
    echo "missing tool: $tool" >&2
    exit 2
  fi
done

if [[ "$scenario" =~ ^(launch|network|media|background)$ ]] && (( ${#packages[@]} != 1 )); then
  echo "$scenario requires exactly one --package" >&2
  exit 2
fi

if [[ "$scenario" == "media" ]] && (( allow_prime_media == 0 )) && is_prime_package "${packages[0]}"; then
  mkdir -p "$artifact_dir"
  {
    printf 'classification=practical_apps_refused_prime_media_boundary\n'
    printf 'reason=Prime Video media/protected playback must use the dedicated Prime protected-playback runbook unless --allow-prime-media is explicit.\n'
    printf 'package=%s\n' "${packages[0]}"
    printf 'artifact_dir=%s\n' "$artifact_dir"
  } > "$artifact_dir/summary.txt"
  cat "$artifact_dir/summary.txt"
  exit 20
fi

mkdir -p "$artifact_dir"

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'scenario=%s\n' "$scenario"
  printf 'serial=%s\n' "$serial"
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'artifact_root=%s\n' "$artifact_root"
  printf 'packages=%s\n' "${packages[*]:-}"
  printf 'representative_packages=%s\n' "$representative_packages"
  printf 'window_seconds=%s\n' "$window_seconds"
  printf 'since=%s\n' "$since"
  printf 'allow_prime_media=%s\n' "$allow_prime_media"
  printf 'planned_actions=%s\n' "$planned_actions"
  printf 'device_mutation=%s\n' "$device_mutation"
} > "$artifact_dir/session_config.env"

{
  printf 'source_contract_schema=tb321fu_practical_apps_source_v1\n'
  printf 'wrapper_sha256=%s\n' "$(sha256sum "$wrapper_source" | awk '{print $1}')"
  printf 'resolver_sha256=%s\n' "$(sha256sum "$resolver" | awk '{print $1}')"
  printf 'app_collector_sha256=%s\n' "$(sha256sum "$app_collector" | awk '{print $1}')"
  printf 'app_matrix_lane_sha256=%s\n' "$(sha256sum "$app_matrix_lane" | awk '{print $1}')"
  printf 'triage_sha256=%s\n' "$(sha256sum "$triage" | awk '{print $1}')"
} > "$artifact_dir/source_contract_sha256.env"

cat > "$artifact_dir/human_results_template.env" <<'EOF'
# Fill one row per tested app/workflow after the human operation.
# Allowed status values: pass, pending, fail, blocked.
# Do not include credentials, paid-content details, notification bodies, tokens,
# or account-sensitive data.
app_label=
package=
scenario=
representative_task=
network_account_state_summary=
human_status=pending
crash_anr_reboot_seen=pending
ui_breakage_seen=pending
persistent_high_cpu_seen=pending
notes=
EOF

cat > "$artifact_dir/practical_apps_closure_result.env" <<'EOF'
# Fill after reviewing representative practical-app artifacts for final closure.
# Preferred transfer target:
#   <closure_packet>/practical_apps/practical_apps_closure_result.env
# This template is consumed by the final closure audit through
# --practical-apps-artifact <closure_packet>/practical_apps.
closure_status=pending
practical_app_package_versions_observed=pending
onepassword_workflow_positive=pending
onepassword_workflow_observed=pending
firefox_workflow_positive=pending
firefox_workflow_observed=pending
adguard_workflow_positive=pending
adguard_workflow_observed=pending
kindle_workflow_positive=pending
kindle_workflow_observed=pending
prime_non_protected_ui_positive=pending
prime_non_protected_ui_observed=pending
notifications_or_background_resume_positive=pending
notifications_or_background_resume_observed=pending
network_transition_positive=pending
network_transition_observed=pending
usb_accessory_workflows_positive=pending
usb_accessory_workflows_observed=pending
usb_dac_audio_workflow_positive=pending
usb_dac_audio_workflow_observed=pending
usb_mouse_workflow_positive=pending
usb_mouse_workflow_observed=pending
usb_keyboard_workflow_positive=pending
usb_keyboard_workflow_observed=pending
usb_storage_workflow_positive=pending
usb_storage_workflow_observed=pending
bluetooth_hfp_voice_workflow_positive=pending
bluetooth_hfp_voice_workflow_observed=pending
no_app_specific_regression=pending
artifact_notes=
human_notes=
EOF

exit_code=0
case "$scenario" in
  plan)
    cat > "$artifact_dir/operator_workflow.md" <<EOF
# TB321FU post-source-GKI practical-app hardening worksheet

Use one artifact per app/workflow. Resolve package names first:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_practical_apps_post_source_gki_session.sh resolve \\
  --serial HA2C5K1V \\
  --artifact-dir /mnt/ssd2/tb321fu_image_backups/practical_apps_post_source_gki_resolve_<stamp>
\`\`\`

Suggested workflow order:

1. 1Password unlock and non-sensitive item / QR flow.
2. Firefox page load, tab switching, and ordinary download/media page if useful.
3. AdGuard foreground launch, VPN/filtering state, and basic network behavior.
4. Kindle library/book open and download if available.
5. Prime Video ordinary account/UI behavior only. Protected playback remains the dedicated Prime blocker.
6. USB accessory workflows: aggregate USB accessory review plus individual
   USB-DAC audio, mouse, keyboard, and USB storage observations reviewed as
   positive, or keep the matching USB fields pending.
7. Bluetooth HFP voice workflow reviewed as positive, or keep
   bluetooth_hfp_voice_workflow_positive=pending.

For each package, run one of:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_practical_apps_post_source_gki_session.sh launch --serial HA2C5K1V --package PACKAGE
device/lenovo/kirby/tools/tb321fu_practical_apps_post_source_gki_session.sh network --serial HA2C5K1V --package PACKAGE
device/lenovo/kirby/tools/tb321fu_practical_apps_post_source_gki_session.sh media --serial HA2C5K1V --package PACKAGE
device/lenovo/kirby/tools/tb321fu_practical_apps_post_source_gki_session.sh background --serial HA2C5K1V --package PACKAGE
\`\`\`

After collecting artifacts, run triage:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_practical_apps_post_source_gki_session.sh triage \\
  --artifact-root /mnt/ssd2/tb321fu_image_backups \\
  --representative-packages "$representative_packages"
\`\`\`
EOF
    ;;
  resolve)
    python3 "$resolver" --serial "$serial" --artifact-dir "$artifact_dir/resolve" \
      > "$artifact_dir/resolve.stdout" 2> "$artifact_dir/resolve.stderr" || exit_code=$?
    ;;
  collect)
    collect_args=(--serial "$serial" --artifact-dir "$artifact_dir/collect")
    for package in "${packages[@]}"; do
      collect_args+=(--package "$package")
    done
    python3 "$app_collector" "${collect_args[@]}" \
      > "$artifact_dir/collect.stdout" 2> "$artifact_dir/collect.stderr" || exit_code=$?
    ;;
  launch|network|media|background)
    "$app_matrix_lane" "$lane_scenario" \
      --serial "$serial" \
      --artifact-dir "$artifact_dir/$scenario" \
      --package "${packages[0]}" \
      --window-seconds "$window_seconds" \
      > "$artifact_dir/${scenario}.stdout" 2> "$artifact_dir/${scenario}.stderr" || exit_code=$?
    ;;
  triage)
    triage_args=(--artifact-root "$artifact_root" --output "$artifact_dir/practical_app_regression_triage.md")
    if [[ -n "$since" ]]; then
      triage_args+=(--since "$since")
    fi
    if [[ -n "$representative_packages" ]]; then
      triage_args+=(--representative-packages "$representative_packages")
    fi
    python3 "$triage" "${triage_args[@]}" \
      > "$artifact_dir/triage.stdout" 2> "$artifact_dir/triage.stderr" || exit_code=$?
    ;;
esac

classification="practical_apps_post_source_gki_${scenario}_ready"
if [[ "$scenario" != "plan" ]]; then
  classification="practical_apps_post_source_gki_${scenario}_collected"
fi
if (( exit_code != 0 )); then
  classification="practical_apps_post_source_gki_${scenario}_nonzero"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "$classification"
  printf 'exit_code=%s\n' "$exit_code"
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'scenario=%s\n' "$scenario"
  printf 'serial=%s\n' "$serial"
  printf 'human_results_template=%s\n' "$artifact_dir/human_results_template.env"
  printf 'practical_apps_closure_result=%s\n' "$artifact_dir/practical_apps_closure_result.env"
  printf 'failure_triage_command=device/lenovo/kirby/tools/tb321fu_practical_apps_failure_triage.sh --artifact-dir %s\n' "$artifact_dir"
  printf 'closure_packet_target=practical_apps/\n'
  printf 'closure_audit_arg=--practical-apps-artifact <closure_packet>/practical_apps\n'
  printf 'required_external_workflows=usb_accessory_workflows_positive,usb_dac_audio_workflow_positive,usb_mouse_workflow_positive,usb_keyboard_workflow_positive,usb_storage_workflow_positive,bluetooth_hfp_voice_workflow_positive\n'
} > "$artifact_dir/summary.txt"

(
  cd "$artifact_dir"
  find . -type f ! -name evidence_sha256.txt -print0 \
    | sort -z \
    | xargs -0 sha256sum
) > "$artifact_dir/evidence_sha256.txt"

cat "$artifact_dir/summary.txt"
exit "$exit_code"
