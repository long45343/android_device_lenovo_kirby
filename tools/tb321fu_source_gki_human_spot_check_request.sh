#!/usr/bin/env bash
set -euo pipefail

artifact_dir=""
pipeline_artifact=""
notes=""

usage() {
  cat <<'EOF'
Usage: tb321fu_source_gki_human_spot_check_request.sh [options]

Options:
  --artifact-dir DIR       Output artifact directory.
  --pipeline-artifact DIR  Source-GKI validation pipeline artifact under review.
  --notes TEXT             Free-form request note.
  -h, --help               Show this help.

This creates an offline Gate 7 human spot-check request artifact. It does not
run adb, fastboot, builds, flashes, reboots, or mutate the device.
EOF
}

while (($#)); do
  case "$1" in
    --artifact-dir)
      artifact_dir="$2"
      shift 2
      ;;
    --pipeline-artifact)
      pipeline_artifact="$2"
      shift 2
      ;;
    --notes)
      notes="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/source_gki_human_spot_check_request_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$artifact_dir"

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'pipeline_artifact=%s\n' "${pipeline_artifact:-}"
  printf 'notes=%s\n' "$notes"
  printf 'tool=tb321fu_source_gki_human_spot_check_request.sh\n'
} > "$artifact_dir/request.env"

cat > "$artifact_dir/request.md" <<EOF
# TB321FU source-GKI Gate 7 human spot-check request

This request is for source-GKI promotion only. Record whether each feature has
no post-source-GKI regression compared with the previous working baseline.

Pipeline artifact under review:

\`\`\`text
${pipeline_artifact:-not specified}
\`\`\`

Operator notes:

\`\`\`text
${notes:-none}
\`\`\`

## Status values

- \`pass\`: human confirmed no post-source-GKI regression.
- \`pending\`: explicitly not tested, or test depends on accessory/account/app
  state that is not available now.
- \`blocked\`: known blocker remains, but is not newly caused by source-GKI.
- \`fail\`: human observed a post-source-GKI regression.

## Required checks

- Camera: LineageOS camera still capture, LineageOS camera video capture, and
  one app-embedded camera path such as 1Password QR scan.
- Speaker: physical speaker output remains correct for the known-good baseline.
- Bluetooth: media output and HFP/voice path remain positive, or explicitly
  pending if the headset/test app is unavailable.
- Bluetooth HFP voice workflow: voice/microphone path remains positive, or
  explicitly pending if the headset/test app is unavailable.
- USB: USB DAC, mouse, keyboard, and storage remain positive, or explicitly
  pending if accessories are not attached.
- USB accessory workflows: USB-DAC audio, mouse, keyboard, and storage are all
  reviewed as positive, or explicitly pending if accessories are unavailable.
- USB-DAC audio, USB mouse, USB keyboard, and USB storage each have an
  individual row so a partial external-accessory regression cannot be hidden by
  an aggregate USB pass.
- Folio: close/open sleep/wake behavior remains positive, or explicitly pending
  if not tested.
- Location: Google Maps Wi-Fi location remains positive, or explicitly pending
  if account/network/app state prevents retest.
- Google Play: language/install/update behavior remains positive, with app
  update availability allowed to remain pending.
- Prime Video: protected playback is currently a known blocked feature item;
  do not mark it as pass unless video playback is actually confirmed.
- DRM Info: remains DRM/Widevine hardening pending unless the app opens and
  reports expected DRM state.
- Observed-contract review flags: keep these pending until the final closure
  packet evidence for DRM Info, Prime, Google Play, GPS-less location,
  power/thermal, practical apps, and safe path has been reviewed against the
  observed-field contracts.

## Next artifact

Use \`report_command_template.sh\` in this directory as the starting point for
creating the Gate 7 report artifact after the human checks are complete or
explicitly deferred.
EOF

cat > "$artifact_dir/report_command_template.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." 2>/dev/null && pwd || pwd)"

tool="$repo_root/device/lenovo/kirby/tools/tb321fu_source_gki_human_spot_check_report.sh"

"$tool" \
  --artifact-dir "$script_dir/report" \
  --camera pending \
  --camera-observed-detail pending \
  --speaker pending \
  --speaker-observed-detail pending \
  --bluetooth pending \
  --bluetooth-observed-detail pending \
  --bluetooth-hfp-voice pending \
  --usb pending \
  --usb-observed-detail pending \
  --usb-accessory-workflows pending \
  --usb-dac-audio pending \
  --usb-mouse pending \
  --usb-keyboard pending \
  --usb-storage pending \
  --folio pending \
  --folio-observed-detail pending \
  --location pending \
  --google-play pending \
  --prime-video blocked \
  --drminfo pending \
  --observed-field-contracts-reviewed pending \
  --drminfo-observed-values-reviewed pending \
  --prime-observed-quality-reviewed pending \
  --google-play-observed-package-versions-reviewed pending \
  --location-observed-network-fused-reviewed pending \
  --power-observed-duration-cycle-reviewed pending \
  --practical-apps-observed-workflows-reviewed pending \
  --safe-path-observed-invariants-reviewed pending \
  --notes "Post-source-GKI Gate 7 spot checks. Replace pending values with pass/fail/blocked as observed."
EOF

chmod +x "$artifact_dir/report_command_template.sh"

{
  printf 'classification=source_gki_human_spot_check_request_created\n'
  printf 'artifact_dir=%s\n' "$artifact_dir"
  printf 'request=%s\n' "$artifact_dir/request.md"
  printf 'report_template=%s\n' "$artifact_dir/report_command_template.sh"
} > "$artifact_dir/summary.txt"

cat "$artifact_dir/summary.txt"
