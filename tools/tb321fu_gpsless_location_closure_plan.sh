#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_gpsless_location_closure_plan.sh [options]

Options:
  --artifact-dir DIR       Output plan directory.
  --serial SERIAL          Target serial for generated command examples.
                           Default: HA2C5K1V.
  -h, --help               Show this help.

Create an offline command plan and field template for the GPS-less
network/fused location closure gate. This tool does not run adb, fastboot,
launch Maps, request location, build, flash, reboot, dry-run runtime tools,
modify settings, wipe data, modify metadata, or touch slot-B Recovery.
USAGE
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_gpsless_location_closure_plan_$(date +%Y%m%d_%H%M%S)"
maps_package="com.google.android.apps.maps"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

mkdir -p "${artifact_dir}"

cat >"${artifact_dir}/human_location_closure_result.env" <<EOF
# GPS-less TB321FU network/fused location closure.
# Fill this after collecting source-GKI provider state and human Maps UI
# current-location evidence.
# Preferred transfer target:
#   <closure_packet>/location/human_location_closure_result.env
# This template is consumed by the final closure audit through
# --location-artifact <closure_packet>/location.
closure_status=pending
location_target=gpsless_network_fused
source_gki_recheck_positive=pending
google_maps_current_marker_visible=pending
google_maps_marker_observed=pending
network_provider_positive=pending
network_provider_state_observed=pending
fused_provider_positive=pending
fused_provider_state_observed=pending
gps_satellite_fix_required=no
no_gps_feature_expected=yes
gps_feature_absence_observed=pending
location_permission_state_observed=pending
no_location_regression=pending
maps_package=${maps_package}
provider_state_artifact=
human_maps_ui_artifact=
artifact_notes=
human_notes=
EOF

cat >"${artifact_dir}/commands.md" <<EOF
# TB321FU GPS-less location closure evidence plan

This is an offline plan. It has not been executed by the generator.

Target serial:

\`\`\`text
${serial}
\`\`\`

Maps package:

\`\`\`text
${maps_package}
\`\`\`

## Closure boundary

TB321FU is treated as GPS-less for the default runtime. Final location closure
requires Google Maps current-location through network/fused providers. It does
not require physical GNSS satellite fix, GNSS TTFF, GPS PackageManager feature
publication, or GNSS service publication.

## Required closure fields

\`\`\`text
closure_status=pass
source_gki_recheck_positive=yes
google_maps_current_marker_visible=yes
google_maps_marker_observed=observed_maps_marker_context
network_provider_positive=yes
network_provider_state_observed=observed_network_provider_state
fused_provider_positive=yes
fused_provider_state_observed=observed_fused_provider_state
gps_satellite_fix_required=no
no_gps_feature_expected=yes
gps_feature_absence_observed=observed_no_gps_feature_expected
location_permission_state_observed=observed_location_permission_state
no_location_regression=yes
\`\`\`

## Phase 1: source-GKI provider snapshot

Collect provider and permission state without changing settings:

Preferred strict collector and offline checker:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_collect_maps_network_location.sh \\
  ${serial} \\
  ${artifact_dir}/provider_state
device/lenovo/kirby/tools/tb321fu_gpsless_location_runtime_evidence_check.sh \\
  --artifact-dir ${artifact_dir}/provider_state
\`\`\`

The checker summary is coordinate-free. Keep the raw provider-state artifact
private because location, Wi-Fi, and hardware identifiers may be present.

Equivalent manual inspection commands:

\`\`\`bash
adb -s ${serial} get-state | tee "\${ARTIFACT_DIR}/adb_state.txt"
adb -s ${serial} shell 'getprop sys.boot_completed; getprop ro.boot.slot_suffix; getprop service.adb.root' \\
  | tee "\${ARTIFACT_DIR}/android_state.txt"
adb -s ${serial} shell 'cmd package has-feature android.hardware.location.gps; cmd package has-feature android.hardware.location.network; cmd package has-feature android.hardware.location' \\
  | tee "\${ARTIFACT_DIR}/package_location_features.txt"
adb -s ${serial} shell 'cmd location is-location-enabled; dumpsys location' \\
  | tee "\${ARTIFACT_DIR}/dumpsys_location.txt"
adb -s ${serial} shell 'cmd appops get ${maps_package} | grep -Ei "COARSE_LOCATION|FINE_LOCATION|LOCATION" || true; dumpsys package ${maps_package} | grep -Ei "ACCESS_FINE_LOCATION|ACCESS_COARSE_LOCATION|granted=true" || true' \\
  | tee "\${ARTIFACT_DIR}/maps_location_permissions.txt"
\`\`\`

Expected interpretation:

\`\`\`text
network_provider_positive=yes only if the network provider is enabled/allowed
and backed by Google Play services or equivalent provider state.

fused_provider_positive=yes only if the fused provider is enabled/allowed and
has usable provider state.

no_gps_feature_expected=yes when GPS remains absent by default and this is
consistent with the GPS-less TB321FU product boundary.
\`\`\`

## Phase 2: human Maps UI recheck

Human operation:

\`\`\`text
Open Google Maps.
Press the current-location button.
Confirm whether the blue current-location marker appears near the expected
Wi-Fi/network location.
Do not require GNSS satellite lock or outdoor TTFF.
\`\`\`

Record the human observation in:

\`\`\`text
\${ARTIFACT_DIR}/human_maps_current_location_notes.txt
\`\`\`

## Phase 3: fill closure packet fields

After reviewing provider state and human Maps UI behavior, copy final values
into:

\`\`\`text
<closure_packet>/location/human_location_closure_result.env
\`\`\`

or use this plan's template:

\`\`\`text
${artifact_dir}/human_location_closure_result.env
\`\`\`

The final closure audit must receive the location artifact through:

\`\`\`bash
--location-artifact <closure_packet>/location
\`\`\`

## Fail / pending conditions

Keep the location gate pending or failed if any of these happen:

- Maps current-location marker is not human-visible on source-GKI.
- Network provider state is missing or disabled.
- Fused provider state is missing or disabled.
- The result depends on claiming a physical GNSS/GPS requirement for TB321FU.
- Location behavior regresses during ordinary Maps use.
EOF

cat >"${artifact_dir}/summary.txt" <<EOF
timestamp=$(date -Is)
classification=gpsless_location_closure_evidence_plan_written
artifact_dir=${artifact_dir}
serial=${serial}
maps_package=${maps_package}
device_operation=none
commands=${artifact_dir}/commands.md
field_template=${artifact_dir}/human_location_closure_result.env
failure_triage_command=device/lenovo/kirby/tools/tb321fu_gpsless_location_failure_triage.sh --artifact-dir ${artifact_dir}
closure_packet_target=location/
closure_audit_arg=--location-artifact <closure_packet>/location
gps_satellite_fix_required=no
EOF

cat "${artifact_dir}/summary.txt"
