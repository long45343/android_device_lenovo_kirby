#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_setupwizard_fresh_cycle_plan.sh --output-dir DIR [options]

Options:
  --serial SERIAL      Target serial. Default: HA2C5K1V.
  --output-dir DIR     Artifact directory for the plan.
  --image-dir DIR      Frozen GApps-free logical/AVB image directory.
  --gapps-zip ZIP      Official MindTheGapps package.
  -h, --help           Show this help.

This helper is plan-only. It verifies the frozen image and official GApps
inputs, records read-only current transport state, and writes the exact
two-cycle SetupWizard validation plan. It never flashes, wipes, reboots,
sideloads, changes settings, launches apps, or presses UI controls.

The generated plan has an explicit destructive boundary. Running it later
requires separate human consent for two userdata+metadata factory resets.
EOF
}

serial="HA2C5K1V"
output_dir=""
image_dir="/mnt/ssd2/tb321fu_image_backups/m9510_fresh_setup_gapps_free_logical_build_20260725_175112/staging"
gapps_zip="/mnt/ssd2/lineage-23-TB321FU/MindTheGapps-16.0.0-arm64-20260409_073023.zip"
expected_gapps_sha="a6ff8b8c31f7ccd0a9f2fd651fa4438a8e39a5f63b95be246ea1f98982af2c28"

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
    --image-dir)
      image_dir="${2:?missing --image-dir value}"
      shift 2
      ;;
    --gapps-zip)
      gapps_zip="${2:?missing --gapps-zip value}"
      shift 2
      ;;
    -h|--help)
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

if [[ -z "$output_dir" ]]; then
  echo "--output-dir is required" >&2
  usage >&2
  exit 2
fi

mkdir -p "$output_dir"

required_images=(
  odm.img
  product.img
  system.img
  system_ext.img
  vendor.img
  vbmeta.img
  vbmeta_system.img
)

missing=0
for image in "${required_images[@]}"; do
  if [[ ! -f "$image_dir/$image" ]]; then
    printf 'missing image: %s\n' "$image_dir/$image" >&2
    missing=1
  fi
done
if [[ ! -f "$image_dir/images.sha256" ]]; then
  printf 'missing image manifest: %s\n' "$image_dir/images.sha256" >&2
  missing=1
fi
if [[ ! -f "$gapps_zip" ]]; then
  printf 'missing official GApps zip: %s\n' "$gapps_zip" >&2
  missing=1
fi
if (( missing )); then
  {
    printf 'status=not_ready\n'
    printf 'classification=setupwizard_fresh_cycle_plan_inputs_missing\n'
    printf 'device_mutation=none\n'
  } > "$output_dir/summary.env"
  cat "$output_dir/summary.env"
  exit 10
fi

(
  cd "$image_dir"
  sha256sum -c images.sha256
) > "$output_dir/image_manifest_check.txt" 2>&1

sha256sum "${required_images[@]/#/$image_dir/}" > "$output_dir/current_image_sha256.txt"
gapps_sha="$(sha256sum "$gapps_zip" | awk '{print $1}')"
printf '%s  %s\n' "$gapps_sha" "$gapps_zip" > "$output_dir/gapps_sha256.txt"
if [[ "$gapps_sha" != "$expected_gapps_sha" ]]; then
  {
    printf 'status=not_ready\n'
    printf 'classification=setupwizard_fresh_cycle_plan_gapps_hash_mismatch\n'
    printf 'expected_gapps_sha256=%s\n' "$expected_gapps_sha"
    printf 'actual_gapps_sha256=%s\n' "$gapps_sha"
    printf 'device_mutation=none\n'
  } > "$output_dir/summary.env"
  cat "$output_dir/summary.env"
  exit 10
fi

adb_state="$(adb -s "$serial" get-state 2>/dev/null || true)"
fastboot_state="$(fastboot -s "$serial" devices 2>/dev/null | awk -v s="$serial" '$1 == s {print $2; exit}')"
printf 'adb_state=%s\nfastboot_state=%s\n' \
  "${adb_state:-missing}" "${fastboot_state:-missing}" > "$output_dir/current_transport.env"
if [[ "$adb_state" == "device" ]]; then
  adb -s "$serial" shell '
printf "sys_boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot_suffix=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "lineage_version=%s\n" "$(getprop ro.lineage.version)"
printf "device_provisioned=%s\n" "$(settings get global device_provisioned)"
printf "user_setup_complete=%s\n" "$(settings get secure user_setup_complete)"
id
' > "$output_dir/current_android_state.txt" 2>&1 || true
fi

cat > "$output_dir/operator_plan.md" <<EOF
# TB321FU SetupWizard two-cycle operator plan

This plan is **not authorized for execution yet**. It destroys current
userdata and metadata twice. Obtain explicit human consent before step A1.

Serial: \`${serial}\`

Frozen GApps-free image bundle:
\`${image_dir}\`

Official GApps:
\`${gapps_zip}\`

## Common flash sequence

Use the live M9.508-passing slot-A Recovery. Do not flash \`recovery_a\`.

1. \`adb -s ${serial} reboot recovery\`
2. Confirm Recovery ADB, slot \`_a\`, Recovery/adbd running, and save
   \`/tmp/recovery.log\`.
3. \`adb -s ${serial} reboot fastboot\`
4. Confirm \`fastboot -s ${serial} getvar is-userspace\` reports \`yes\`.
5. Flash only these slot-A logical partitions:
   - \`fastboot -s ${serial} flash odm_a '${image_dir}/odm.img'\`
   - \`fastboot -s ${serial} flash product_a '${image_dir}/product.img'\`
   - \`fastboot -s ${serial} flash system_a '${image_dir}/system.img'\`
   - \`fastboot -s ${serial} flash system_ext_a '${image_dir}/system_ext.img'\`
   - \`fastboot -s ${serial} flash vendor_a '${image_dir}/vendor.img'\`
6. \`fastboot -s ${serial} reboot bootloader\`
7. Confirm bootloader fastboot (\`is-userspace=no\`), then flash:
   - \`fastboot -s ${serial} flash vbmeta_system_a '${image_dir}/vbmeta_system.img'\`
   - \`fastboot -s ${serial} flash vbmeta_a '${image_dir}/vbmeta.img'\`
8. \`fastboot -s ${serial} set_active a\`
9. \`fastboot -s ${serial} reboot recovery\`

The frozen Phase3 AVB chain references the Recovery signing key, not one
specific Recovery image hash. Preserve the live M9.508 Recovery.

## Cycle A: Lineage-first, official GApps later

### A1 — destructive boundary

In Recovery choose Factory reset / Format data. Require Recovery to report data
wipe success. This erases both userdata and metadata.

### A2 — Lineage-only first setup

Boot slot A without installing GApps. Complete Lineage SetupWizard, including
Wi-Fi, restore-skip, and launcher arrival. Do not use \`pm grant\`.

Capture the required pre-GApps provenance:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_setupwizard_dual_flow_runtime_gate.sh \\
  --flow lineage-first-pre-gapps \\
  --serial ${serial} \\
  --output-dir <cycle-a-dir>/pre_gapps
\`\`\`

The pre gate must pass with \`gapps_package_count=0\`.

### A3 — install official GApps

Reboot the same userdata cycle to slot-A Recovery, confirm slot \`_a\`, enter
ADB sideload, and run:

\`\`\`bash
adb -s ${serial} sideload '${gapps_zip}'
\`\`\`

Promptly select \`Install anyway\` for the known unsigned-package warning.
Require host sideload rc 0, Recovery install status 0, and save
\`/tmp/recovery.log\`.

Boot Android without wiping. Do not rerun setup or use \`pm grant\`. Run:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_setupwizard_dual_flow_runtime_gate.sh \\
  --flow lineage-first-post-gapps \\
  --serial ${serial} \\
  --pre-gapps-evidence-dir <cycle-a-dir>/pre_gapps \\
  --output-dir <cycle-a-dir>/post_gapps
\`\`\`

The post gate must match the pre-GApps hashed Android ID, Lineage version, and
slot; require no ResolverActivity, no SetupWizard re-entry/crash, GApps paths
present, and \`ACCESS_FINE_LOCATION\` marked \`GRANTED_BY_DEFAULT\`.

## Cycle B: official GApps before first setup

Repeat the common GApps-free logical flash sequence so no prior GApps payload
remains in read-only partitions.

### B1 — destructive boundary

Factory reset / Format data again in Recovery. Require wipe success. This
erases both userdata and metadata.

### B2 — install GApps before Android first boot

Before booting Android, confirm Recovery slot \`_a\`, enter ADB sideload, and
install the same official GApps zip. Require host rc 0, Recovery status 0, and
save Recovery log.

### B3 — Google SetupWizard fresh Wi-Fi proof

Boot Android, connect Wi-Fi through Google SetupWizard without any manual
\`pm grant\`, skip restore, complete the Lineage OEM pages, and reach Launcher.
Run:

\`\`\`bash
device/lenovo/kirby/tools/tb321fu_setupwizard_dual_flow_runtime_gate.sh \\
  --flow gapps-first \\
  --serial ${serial} \\
  --output-dir <cycle-b-dir>/gapps_first
\`\`\`

Require \`ACCESS_FINE_LOCATION=granted\`,
\`GRANTED_BY_DEFAULT=yes\`, \`USER_SET=no\`, no ResolverActivity, no wizard
loop/crash, and setup complete.

## Closure

Only after Cycle A and Cycle B both pass may
\`SETUPWIZARD-RESTORE-001\` and \`SETUPWIZARD-WIFI-PERM-001\` be closed.
EOF

{
  printf 'status=planned\n'
  printf 'classification=setupwizard_two_cycle_destructive_plan_ready\n'
  printf 'serial=%s\n' "$serial"
  printf 'image_dir=%s\n' "$image_dir"
  printf 'image_manifest_check=pass\n'
  printf 'gapps_zip=%s\n' "$gapps_zip"
  printf 'gapps_sha256=%s\n' "$gapps_sha"
  printf 'gapps_hash_check=pass\n'
  printf 'cycle_count=2\n'
  printf 'userdata_wipe_count=2\n'
  printf 'metadata_wipe_count=2\n'
  printf 'recovery_a_flash=0\n'
  printf 'slot_b_mutation=0\n'
  printf 'device_mutation=none\n'
  printf 'destructive_execution_authorized=no\n'
  printf 'next_action=obtain_explicit_human_consent_for_two_userdata_metadata_wipes\n'
} > "$output_dir/summary.env"

cat "$output_dir/summary.env"
