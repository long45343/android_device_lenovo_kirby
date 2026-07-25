#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_component_validation_command_plan.sh [options]

Prints the M8.165 component-validation command sequence. It does not run ADB,
does not touch the device, and does not create artifacts.

Options:
  --serial SERIAL              Device serial. Default: HA2C5K1V
  --artifact-root DIR          Artifact root. Default: TB321FU session files root
  --run-label LABEL            Output document label. Default: 20260711_m8.xxx_component_validation
  --representative-package PKG Package for representative-app lanes. May be repeated.
  --representative-packages LIST
                              Space- or comma-separated representative app package list.
                              Default: PACKAGE_UNDER_REVIEW
  --output FILE                Write the command plan to FILE as well as stdout
  -h, --help                   Show this help
USAGE
}

serial="${TB321FU_SERIAL:-HA2C5K1V}"
artifact_root="${TB321FU_ARTIFACT_ROOT:-/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files}"
run_label="20260711_m8.xxx_component_validation"
representative_packages="${TB321FU_REPRESENTATIVE_APP_PACKAGES:-${TB321FU_REPRESENTATIVE_APP_PACKAGE:-PACKAGE_UNDER_REVIEW}}"
output_file=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-root)
      artifact_root="${2:?missing value for --artifact-root}"
      shift 2
      ;;
    --run-label)
      run_label="${2:?missing value for --run-label}"
      shift 2
      ;;
    --representative-package)
      value="${2:?missing value for --representative-package}"
      if [[ "${representative_packages}" == "PACKAGE_UNDER_REVIEW" ]]; then
        representative_packages="${value}"
      else
        representative_packages="${representative_packages} ${value}"
      fi
      shift 2
      ;;
    --representative-packages)
      representative_packages="${2:?missing value for --representative-packages}"
      representative_packages="${representative_packages//,/ }"
      shift 2
      ;;
    --output)
      output_file="${2:?missing value for --output}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

emit_plan() {
cat <<EOF
# TB321FU M8.165 component validation command plan
# This is a dry-run command list. Review human-assisted windows before running.

export TB321FU_SERIAL=${serial}
export TB321FU_ARTIFACT_ROOT=${artifact_root}
export TB321FU_REPRESENTATIVE_APP_PACKAGES="${representative_packages}"

# 0. Read-only preflight. Stop if this contradicts expected boot/safe-path state.
device/lenovo/kirby/tools/tb321fu_component_validation_preflight.sh

# Stop-condition rule:
# If any lane hits preflight contradiction, strict crash, transport loss,
# system_server restart, provider crash, or unexpected hardware regression,
# stop collecting unrelated lanes and run the gatecheck/report commands at the
# end of this plan against the artifacts already collected.

# 1. Camera M8.159 remains outside this executable plan.
# M8.998/M8.999 passed one reviewed guard/rear-still/Back diagnostic after the
# M8.997 provider SIGPIPE. That is not blanket matrix authorization. A separate
# reviewed one-run decision must choose the exact trigger or one next scenario;
# camera commands remain intentionally omitted from this generated list.

# 2. Display/Input M8.166.
device/lenovo/kirby/tools/tb321fu_display_input_matrix_lane.sh baseline
device/lenovo/kirby/tools/tb321fu_display_input_matrix_lane.sh touch-interaction --window-seconds 45
device/lenovo/kirby/tools/tb321fu_display_input_matrix_lane.sh rotation --window-seconds 45
device/lenovo/kirby/tools/tb321fu_display_input_matrix_lane.sh sleep-wake-display --window-seconds 45

# 3. Wi-Fi M8.163.
device/lenovo/kirby/tools/tb321fu_wifi_matrix_lane.sh baseline
device/lenovo/kirby/tools/tb321fu_wifi_matrix_lane.sh manual-toggle --window-seconds 30
device/lenovo/kirby/tools/tb321fu_wifi_matrix_lane.sh reconnect --window-seconds 45
device/lenovo/kirby/tools/tb321fu_wifi_matrix_lane.sh adb-coexistence --window-seconds 45
device/lenovo/kirby/tools/tb321fu_wifi_matrix_lane.sh screenoff-retention --window-seconds 45

# 4. Battery/Charging M8.167.
device/lenovo/kirby/tools/tb321fu_battery_charging_lane.sh baseline
device/lenovo/kirby/tools/tb321fu_battery_charging_lane.sh plug-charge --window-seconds 45
device/lenovo/kirby/tools/tb321fu_battery_charging_lane.sh unplug-discharge --window-seconds 45
device/lenovo/kirby/tools/tb321fu_battery_charging_lane.sh short-charge-watch --watch-minutes 10 --sample-seconds 120

# 5. Power/Folio M8.160.
device/lenovo/kirby/tools/tb321fu_power_folio_lane.sh baseline
device/lenovo/kirby/tools/tb321fu_power_folio_lane.sh suspend-resume --window-seconds 45
device/lenovo/kirby/tools/tb321fu_power_folio_lane.sh folio-close-open --window-seconds 45
device/lenovo/kirby/tools/tb321fu_power_folio_lane.sh post-resume-components --window-seconds 60

# 6. Audio/Bluetooth/Media M8.161.
device/lenovo/kirby/tools/tb321fu_audio_matrix_lane.sh baseline
device/lenovo/kirby/tools/tb321fu_audio_matrix_lane.sh speaker-playback --window-seconds 45
device/lenovo/kirby/tools/tb321fu_audio_matrix_lane.sh bluetooth-a2dp --window-seconds 60
device/lenovo/kirby/tools/tb321fu_audio_matrix_lane.sh media-codec
device/lenovo/kirby/tools/tb321fu_audio_matrix_lane.sh widevine-drm
device/lenovo/kirby/tools/tb321fu_audio_matrix_lane.sh mic-capture --window-seconds 45
device/lenovo/kirby/tools/tb321fu_audio_matrix_lane.sh awinic-readonly

# 7. USB M8.162.
device/lenovo/kirby/tools/tb321fu_usb_matrix_lane.sh baseline
device/lenovo/kirby/tools/tb321fu_usb_matrix_lane.sh no-accessory --window-seconds 20
device/lenovo/kirby/tools/tb321fu_usb_matrix_lane.sh host-hid --window-seconds 45
device/lenovo/kirby/tools/tb321fu_usb_matrix_lane.sh host-storage --window-seconds 60
device/lenovo/kirby/tools/tb321fu_usb_matrix_lane.sh accessory --window-seconds 60

# 8. Apps/Google Photos M8.164.
# Replace TB321FU_REPRESENTATIVE_APP_PACKAGES with concrete installed packages
# before running representative-app lanes.
device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh photos-baseline
device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh photos-launch --window-seconds 45
device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh photos-permission --window-seconds 45
device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh photos-sync
device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh photos-passive-watch --watch-seconds 300
device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh drm-protected-playback --window-seconds 90
for TB321FU_REPRESENTATIVE_APP_PACKAGE in \${TB321FU_REPRESENTATIVE_APP_PACKAGES}; do
  device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh representative-app-launch --package "\${TB321FU_REPRESENTATIVE_APP_PACKAGE}" --window-seconds 60
  device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh representative-app-network --package "\${TB321FU_REPRESENTATIVE_APP_PACKAGE}" --window-seconds 60
  device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh representative-app-media --package "\${TB321FU_REPRESENTATIVE_APP_PACKAGE}" --window-seconds 90
  device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh representative-app-background --package "\${TB321FU_REPRESENTATIVE_APP_PACKAGE}" --window-seconds 120
done

# 9. Generate artifact manifest, gatecheck, evidence audit, and report skeletons
# after the run or after any stop condition.
python3 device/lenovo/kirby/tools/tb321fu_component_validation_manifest.py \\
  --artifact-root "\${TB321FU_ARTIFACT_ROOT}" \\
  --output device/lenovo/kirby/documents/${run_label}_artifact_manifest.md

python3 device/lenovo/kirby/tools/tb321fu_component_validation_gatecheck.py \\
  --artifact-root "\${TB321FU_ARTIFACT_ROOT}" \\
  --output device/lenovo/kirby/documents/${run_label}_gatecheck.md

python3 device/lenovo/kirby/tools/tb321fu_component_evidence_audit.py \\
  --artifact-root "\${TB321FU_ARTIFACT_ROOT}" \\
  --representative-packages "\${TB321FU_REPRESENTATIVE_APP_PACKAGES}" \\
  --output device/lenovo/kirby/documents/${run_label}_evidence_audit.md

python3 device/lenovo/kirby/tools/tb321fu_artifact_privacy_scan.py \\
  --artifact-root "\${TB321FU_ARTIFACT_ROOT}" \\
  --output device/lenovo/kirby/documents/${run_label}_privacy_scan.md

python3 device/lenovo/kirby/tools/tb321fu_component_validation_report.py \\
  --artifact-root "\${TB321FU_ARTIFACT_ROOT}" \\
  --output device/lenovo/kirby/documents/${run_label}_report.md

python3 device/lenovo/kirby/tools/tb321fu_practical_app_regression_triage.py \\
  --artifact-root "\${TB321FU_ARTIFACT_ROOT}" \\
  --representative-packages "\${TB321FU_REPRESENTATIVE_APP_PACKAGES}" \\
  --output device/lenovo/kirby/documents/${run_label}_practical_app_triage.md
EOF
}

if [[ -n "${output_file}" ]]; then
  mkdir -p "$(dirname "${output_file}")"
  emit_plan | tee "${output_file}"
else
  emit_plan
fi
