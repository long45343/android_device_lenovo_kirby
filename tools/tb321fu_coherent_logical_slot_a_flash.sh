#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_coherent_logical_slot_a_flash.sh \
  --bundle-root DIR --rollback-bundle-root DIR --output-dir DIR \
  [--serial SERIAL] [--execute]

Options:
  --serial SERIAL             Target serial (default: HA2C5K1V).
  --bundle-root DIR           Candidate bundle with images/, phase3_avb/,
                              and SHA256SUMS.
  --rollback-bundle-root DIR  Independently verified rollback bundle with the
                              same layout.
  --output-dir DIR            New external evidence directory.
  --initial-adb-mode MODE     recovery or android-root (default: recovery).
                              android-root requires an already provisioned,
                              enforcing slot-A runtime with persistent root
                              ADB and the proven QTI USB-controller mapping.
  --allow-incomplete-android  Rescue-only: allow android-root transition when
                              sys.boot_completed is not 1. Invalid for the
                              initial candidate install and recovery mode.
  --device-preflight-only    Run host and selected ADB-mode preflights,
                              including live physical hashes, then stop before
                              any reboot or partition write.
  --execute                   Perform the guarded transaction. Without this,
                              run host preflight and emit the plan only unless
                              --device-preflight-only is selected.
  -h, --help                  Show this help.

The default execution path requires root ADB in slot-A Recovery. The optional
android-root path is for an already provisioned runtime whose persistent root
ADB remains the autonomous rollback transport. Both paths verify that the live
boot, dtbo, init_boot, vendor_boot, and recovery partitions exactly match the
descriptor inputs in the candidate bundle. The tool then flashes all five
slot-A logical partitions in fastbootd and the exact matching flags-zero
vbmeta_system/vbmeta pair in bootloader fastboot.

It never flashes a physical boot image, Recovery, slot B, userdata, metadata,
system_dlkm, vendor_dlkm, or pvmfw. It leaves the device in bootloader fastboot
with slot A active.
EOF
}

serial="HA2C5K1V"
bundle_root=""
rollback_bundle_root=""
output_dir=""
execute="no"
initial_adb_mode="recovery"
allow_incomplete_android="no"
device_preflight_only="no"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing --serial value}"
      shift 2
      ;;
    --bundle-root)
      bundle_root="${2:?missing --bundle-root value}"
      shift 2
      ;;
    --rollback-bundle-root)
      rollback_bundle_root="${2:?missing --rollback-bundle-root value}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing --output-dir value}"
      shift 2
      ;;
    --initial-adb-mode)
      initial_adb_mode="${2:?missing --initial-adb-mode value}"
      shift 2
      ;;
    --allow-incomplete-android)
      allow_incomplete_android="yes"
      shift
      ;;
    --device-preflight-only)
      device_preflight_only="yes"
      shift
      ;;
    --execute)
      execute="yes"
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

case "$initial_adb_mode" in
  recovery|android-root) ;;
  *)
    echo "--initial-adb-mode must be recovery or android-root" >&2
    exit 2
    ;;
esac
if [[ "$allow_incomplete_android" == "yes" &&
      "$initial_adb_mode" != "android-root" ]]; then
  echo "--allow-incomplete-android requires --initial-adb-mode android-root" >&2
  exit 2
fi
if [[ "$device_preflight_only" == "yes" && "$execute" == "yes" ]]; then
  echo "--device-preflight-only and --execute are mutually exclusive" >&2
  exit 2
fi

for required_value in bundle_root rollback_bundle_root output_dir; do
  if [[ -z "${!required_value}" ]]; then
    echo "--${required_value//_/-} is required" >&2
    exit 2
  fi
done

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
checker="$repo_root/tools/tb321fu/check_boot_chain.py"
host_adb="$repo_root/out/host/linux-x86/bin/adb"
host_fastboot="$repo_root/out/host/linux-x86/bin/fastboot"
avbtool_bin="$repo_root/out/host/linux-x86/bin/avbtool"

if [[ ! -x "$host_adb" ]]; then
  host_adb="$(command -v adb || true)"
fi
if [[ ! -x "$host_fastboot" ]]; then
  host_fastboot="$(command -v fastboot || true)"
fi
if [[ ! -x "$avbtool_bin" ]]; then
  avbtool_bin="$(command -v avbtool || true)"
fi
for tool_path in "$host_adb" "$host_fastboot" "$avbtool_bin" "$checker"; do
  if [[ ! -x "$tool_path" && ! -f "$tool_path" ]]; then
    echo "Required host tool is missing: $tool_path" >&2
    exit 1
  fi
done

bundle_root="$(realpath "$bundle_root")"
rollback_bundle_root="$(realpath "$rollback_bundle_root")"
output_dir="$(realpath -m "$output_dir")"
for protected_root in "$repo_root" "$bundle_root" "$rollback_bundle_root"; do
  case "$output_dir/" in
    "$protected_root/"*)
      echo "--output-dir must be outside source and bundle trees" >&2
      exit 2
      ;;
  esac
done
if [[ -d "$output_dir" ]] &&
   [[ -n "$(find "$output_dir" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
  echo "--output-dir must be new or empty: $output_dir" >&2
  exit 2
fi
mkdir -p "$output_dir"

readonly expected_bundle_paths=(
  images/boot.img
  images/dtbo.img
  images/init_boot.img
  images/odm.img
  images/product.img
  images/recovery.img
  images/system.img
  images/system_ext.img
  images/vendor.img
  images/vendor_boot.img
  phase3_avb/vbmeta.img
  phase3_avb/vbmeta_system.img
)
readonly logical_partitions=(odm product system system_ext vendor)
readonly physical_descriptor_partitions=(
  boot
  dtbo
  init_boot
  vendor_boot
  recovery
)

failure_reasons=()
current_step="initialization"
mutation_started="no"
candidate_manifest_status="missing"
rollback_manifest_status="missing"
candidate_boot_chain_status="missing"
rollback_boot_chain_status="missing"
live_physical_hash_status="not_checked"
metadata_mount_safety="not_checked"
transport_initial="missing"
final_slot_status="not_checked"

failure_csv() {
  if (( ${#failure_reasons[@]} == 0 )); then
    printf 'none\n'
  else
    local joined
    joined="$(IFS=,; printf '%s' "${failure_reasons[*]}")"
    printf '%s\n' "$joined"
  fi
}

write_summary() {
  local status="$1"
  local classification="$2"
  {
    printf 'status=%s\n' "$status"
    printf 'classification=%s\n' "$classification"
    printf 'serial=%s\n' "$serial"
    printf 'execute=%s\n' "$execute"
    printf 'initial_adb_mode=%s\n' "$initial_adb_mode"
    printf 'allow_incomplete_android=%s\n' "$allow_incomplete_android"
    printf 'device_preflight_only=%s\n' "$device_preflight_only"
    printf 'current_step=%s\n' "$current_step"
    printf 'mutation_started=%s\n' "$mutation_started"
    printf 'bundle_root=%s\n' "$bundle_root"
    printf 'rollback_bundle_root=%s\n' "$rollback_bundle_root"
    printf 'candidate_manifest_status=%s\n' "$candidate_manifest_status"
    printf 'rollback_manifest_status=%s\n' "$rollback_manifest_status"
    printf 'candidate_boot_chain_status=%s\n' "$candidate_boot_chain_status"
    printf 'rollback_boot_chain_status=%s\n' "$rollback_boot_chain_status"
    printf 'live_physical_hash_status=%s\n' "$live_physical_hash_status"
    printf 'metadata_mount_safety=%s\n' "$metadata_mount_safety"
    printf 'transport_initial=%s\n' "$transport_initial"
    printf 'final_slot_status=%s\n' "$final_slot_status"
    printf 'failure_count=%s\n' "${#failure_reasons[@]}"
    printf 'failure_reasons=%s\n' "$(failure_csv)"
    printf 'flashed_slot=a\n'
    printf 'flashed_logical_partitions=odm_a,product_a,system_a,system_ext_a,vendor_a\n'
    printf 'flashed_avb_partitions=vbmeta_system_a,vbmeta_a\n'
    printf 'preserved_physical_boot_images=yes\n'
    printf 'preserved_recovery_a=yes\n'
    printf 'preserved_slot_b=yes\n'
    printf 'preserved_userdata=yes\n'
    printf 'preserved_metadata=yes\n'
    printf 'preserved_system_dlkm_a=yes\n'
    printf 'preserved_vendor_dlkm_a=yes\n'
    printf 'preserved_pvmfw=yes\n'
    printf 'post_success_state=bootloader_fastboot_slot_a_active\n'
    printf 'rollback_command=%q\n' \
      "$0 --serial $serial --bundle-root $rollback_bundle_root --rollback-bundle-root $rollback_bundle_root --output-dir NEW_EMPTY_DIR --initial-adb-mode android-root --allow-incomplete-android --execute"
  } > "$output_dir/summary.env"
}

handle_error() {
  local rc=$?
  failure_reasons+=("step_${current_step}_rc_${rc}")
  write_summary "fail" "tb321fu_coherent_logical_slot_a_flash_fail"
  exit "$rc"
}
trap handle_error ERR

validate_manifest() {
  local root="$1"
  local label="$2"
  local manifest="$root/SHA256SUMS"
  local listed_path expected_path
  local -a listed_paths=()
  local -a sorted_listed=()
  local -a sorted_expected=()

  if [[ ! -f "$manifest" ]]; then
    failure_reasons+=("${label}_manifest_missing")
    return 1
  fi
  while read -r _hash listed_path extra; do
    if [[ -n "${extra:-}" || -z "${listed_path:-}" ]]; then
      failure_reasons+=("${label}_manifest_malformed")
      return 1
    fi
    listed_path="${listed_path#\*}"
    listed_paths+=("$listed_path")
  done < "$manifest"
  mapfile -t sorted_listed < <(printf '%s\n' "${listed_paths[@]}" | LC_ALL=C sort)
  mapfile -t sorted_expected < <(printf '%s\n' "${expected_bundle_paths[@]}" | LC_ALL=C sort)
  if [[ "${#sorted_listed[@]}" -ne "${#sorted_expected[@]}" ]]; then
    failure_reasons+=("${label}_manifest_path_count")
    return 1
  fi
  for ((i = 0; i < ${#sorted_expected[@]}; i++)); do
    expected_path="${sorted_expected[$i]}"
    listed_path="${sorted_listed[$i]}"
    if [[ "$listed_path" != "$expected_path" ]]; then
      failure_reasons+=("${label}_manifest_path_set")
      return 1
    fi
  done
  if ! (
    cd "$root"
    sha256sum -c SHA256SUMS
  ) > "$output_dir/${label}_manifest_check.txt" 2>&1; then
    failure_reasons+=("${label}_manifest_hash")
    return 1
  fi
}

check_flags_zero() {
  local root="$1"
  local label="$2"
  local image
  for image in vbmeta.img vbmeta_system.img; do
    "$avbtool_bin" info_image \
      --image "$root/phase3_avb/$image" \
      > "$output_dir/${label}_${image%.img}_info.txt"
    if ! grep -Fq 'Flags:                    0' \
      "$output_dir/${label}_${image%.img}_info.txt"; then
      failure_reasons+=("${label}_${image%.img}_flags_not_zero")
      return 1
    fi
  done
}

check_boot_chain() {
  local root="$1"
  local label="$2"
  if ! python3 "$checker" \
    --product-out "$root/images" \
    --avb-dir "$root/phase3_avb" \
    --checks all \
    > "$output_dir/${label}_boot_chain_check.txt" 2>&1; then
    failure_reasons+=("${label}_boot_chain")
    return 1
  fi
  if ! grep -Fq 'SUMMARY failures=0 warnings=0' \
    "$output_dir/${label}_boot_chain_check.txt"; then
    failure_reasons+=("${label}_boot_chain_summary")
    return 1
  fi
}

current_step="candidate_host_preflight"
if validate_manifest "$bundle_root" candidate; then
  candidate_manifest_status="pass"
else
  candidate_manifest_status="fail"
fi
if [[ "$candidate_manifest_status" == "pass" ]] &&
   check_flags_zero "$bundle_root" candidate &&
   check_boot_chain "$bundle_root" candidate; then
  candidate_boot_chain_status="pass"
else
  candidate_boot_chain_status="fail"
fi

current_step="rollback_host_preflight"
if validate_manifest "$rollback_bundle_root" rollback; then
  rollback_manifest_status="pass"
else
  rollback_manifest_status="fail"
fi
if [[ "$rollback_manifest_status" == "pass" ]] &&
   check_flags_zero "$rollback_bundle_root" rollback &&
   check_boot_chain "$rollback_bundle_root" rollback; then
  rollback_boot_chain_status="pass"
else
  rollback_boot_chain_status="fail"
fi

if (( ${#failure_reasons[@]} > 0 )); then
  write_summary "fail" "tb321fu_coherent_logical_slot_a_flash_host_preflight_fail"
  cat "$output_dir/summary.env"
  exit 1
fi

{
  printf 'serial=%s\n' "$serial"
  printf 'candidate_bundle=%s\n' "$bundle_root"
  printf 'rollback_bundle=%s\n' "$rollback_bundle_root"
  printf 'required_initial_state=slot_a_root_adb_%s\n' "$initial_adb_mode"
  printf 'allow_incomplete_android=%s\n' "$allow_incomplete_android"
  printf 'planned_logical_partitions=odm_a,product_a,system_a,system_ext_a,vendor_a\n'
  printf 'planned_avb_partitions=vbmeta_system_a,vbmeta_a\n'
  printf 'preserved_partitions=all_physical_boot_images,recovery_a,all_slot_b,userdata,metadata,system_dlkm_a,vendor_dlkm_a,pvmfw\n'
  printf 'post_success_state=bootloader_fastboot_slot_a_active\n'
} > "$output_dir/plan.env"

if [[ "$execute" != "yes" && "$device_preflight_only" != "yes" ]]; then
  current_step="plan_complete"
  write_summary "pass" "tb321fu_coherent_logical_slot_a_flash_plan_pass"
  cat "$output_dir/summary.env"
  exit 0
fi

current_step="${initial_adb_mode}_transport_preflight"
adb_state="$(timeout 5 "$host_adb" -s "$serial" get-state 2>/dev/null || true)"
if [[ "$adb_state" != "recovery" && "$adb_state" != "device" ]]; then
  failure_reasons+=("slot_a_${initial_adb_mode}_adb_missing")
  false
fi
transport_initial="adb_${adb_state}"
initial_preflight="$output_dir/${initial_adb_mode}_preflight.txt"
"$host_adb" -s "$serial" shell '
  printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
  printf "recovery=%s\n" "$(getprop init.svc.recovery)"
  printf "adbd=%s\n" "$(getprop init.svc.adbd)"
  printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
  printf "device=%s\n" "$(getprop ro.product.device)"
  printf "model=%s\n" "$(getprop ro.product.model)"
  printf "debuggable=%s\n" "$(getprop ro.debuggable)"
  printf "adb_root=%s\n" "$(getprop service.adb.root)"
  printf "persist_usb=%s\n" "$(getprop persist.sys.usb.config)"
  printf "boot_usb_controller=%s\n" "$(getprop ro.boot.usbcontroller)"
  printf "vendor_usb_controller=%s\n" "$(getprop vendor.usb.controller)"
  printf "device_provisioned=%s\n" "$(settings get global device_provisioned)"
  printf "user_setup_complete=%s\n" "$(settings get secure user_setup_complete)"
  id
  getenforce
  cat /proc/mounts
' > "$initial_preflight"
grep -Fq 'slot=_a' "$initial_preflight"
grep -Fq 'uid=0(root)' "$initial_preflight"
grep -Fq 'Enforcing' "$initial_preflight"

if [[ "$initial_adb_mode" == "recovery" ]]; then
  grep -Fq 'recovery=running' "$initial_preflight"
  if grep -Eq '^[^ ]+ /metadata [^ ]+ rw[, ]' "$initial_preflight"; then
    metadata_mount_safety="fail_rw"
    failure_reasons+=("metadata_mounted_rw")
    false
  elif grep -Eq '^[^ ]+ /metadata [^ ]+ ro[, ]' "$initial_preflight"; then
    metadata_mount_safety="pass_ro"
  else
    metadata_mount_safety="pass_unmounted"
  fi
else
  grep -Fq 'device=kirby' "$initial_preflight"
  grep -Fq 'model=TB321FU' "$initial_preflight"
  grep -Fq 'debuggable=0' "$initial_preflight"
  grep -Fq 'adb_root=1' "$initial_preflight"
  grep -Fq 'adbd=running' "$initial_preflight"
  grep -Eq '^persist_usb=([^,]*,)*adb(,|$)' "$initial_preflight"
  boot_usb_controller="$(
    awk -F= '$1 == "boot_usb_controller" {print $2; exit}' "$initial_preflight"
  )"
  vendor_usb_controller="$(
    awk -F= '$1 == "vendor_usb_controller" {print $2; exit}' "$initial_preflight"
  )"
  if [[ -z "$boot_usb_controller" ||
        "$boot_usb_controller" != "$vendor_usb_controller" ]]; then
    failure_reasons+=("android_root_usb_controller_mapping_mismatch")
    false
  fi
  if [[ "$allow_incomplete_android" != "yes" ]]; then
    grep -Fq 'boot_completed=1' "$initial_preflight"
    grep -Fq 'device_provisioned=1' "$initial_preflight"
    grep -Fq 'user_setup_complete=1' "$initial_preflight"
  fi
  metadata_mount_safety="pass_android_orderly_reboot_to_fastbootd"
fi

current_step="live_physical_hash_preflight"
: > "$output_dir/live_physical.sha256"
for partition in "${physical_descriptor_partitions[@]}"; do
  device_hash="$(
    "$host_adb" -s "$serial" shell \
      "sha256sum /dev/block/by-name/${partition}_a" |
      awk 'NR == 1 {print $1}' |
      tr -d '\r'
  )"
  host_hash="$(sha256sum "$bundle_root/images/${partition}.img" | awk '{print $1}')"
  printf '%s device=%s host=%s\n' "$partition" "$device_hash" "$host_hash" \
    >> "$output_dir/live_physical.sha256"
  if [[ "$device_hash" != "$host_hash" ]]; then
    failure_reasons+=("live_${partition}_hash_mismatch")
  fi
done
if (( ${#failure_reasons[@]} > 0 )); then
  live_physical_hash_status="fail"
  false
fi
live_physical_hash_status="pass"

if [[ "$device_preflight_only" == "yes" ]]; then
  current_step="device_preflight_complete"
  write_summary "pass" \
    "tb321fu_coherent_logical_slot_a_flash_device_preflight_pass_no_mutation"
  cat "$output_dir/summary.env"
  exit 0
fi

wait_fastboot_mode() {
  local expected="$1"
  local observed=""
  for _ in $(seq 1 60); do
    observed="$(
      timeout 3 "$host_fastboot" -s "$serial" getvar is-userspace 2>&1 || true
    )"
    if [[ "$expected" == "fastbootd" ]] &&
       grep -Fq 'is-userspace: yes' <<<"$observed"; then
      return 0
    fi
    if [[ "$expected" == "fastboot" ]] &&
       grep -Fq 'is-userspace: no' <<<"$observed"; then
      return 0
    fi
    sleep 1
  done
  return 1
}

current_step="enter_fastbootd"
"$host_adb" -s "$serial" reboot fastboot \
  > "$output_dir/adb_reboot_fastbootd.txt" 2>&1
wait_fastboot_mode fastbootd
"$host_fastboot" -s "$serial" getvar product \
  > "$output_dir/fastbootd_product.txt" 2>&1
# The preserved M9.413 Recovery predates the Kirby product-identity migration.
# Its userspace fastboot reports TB321FU; bootloader fastboot remains kirby.
# The exact live Recovery hash was already matched above, so accept only this
# known pair rather than weakening target identification.
grep -Fq 'product: TB321FU' "$output_dir/fastbootd_product.txt"

mutation_started="yes"
current_step="flash_all_five_slot_a_logicals"
for partition in "${logical_partitions[@]}"; do
  "$host_fastboot" -s "$serial" flash "${partition}_a" \
    "$bundle_root/images/${partition}.img" \
    > "$output_dir/flash_${partition}_a.txt" 2>&1
done

current_step="return_bootloader_fastboot"
"$host_fastboot" -s "$serial" reboot bootloader \
  > "$output_dir/reboot_bootloader_after_logicals.txt" 2>&1
wait_fastboot_mode fastboot
"$host_fastboot" -s "$serial" getvar product \
  > "$output_dir/bootloader_product.txt" 2>&1
grep -Fq 'product: kirby' "$output_dir/bootloader_product.txt"

current_step="flash_matching_avb_pair"
"$host_fastboot" -s "$serial" flash vbmeta_system_a \
  "$bundle_root/phase3_avb/vbmeta_system.img" \
  > "$output_dir/flash_vbmeta_system_a.txt" 2>&1
"$host_fastboot" -s "$serial" flash vbmeta_a \
  "$bundle_root/phase3_avb/vbmeta.img" \
  > "$output_dir/flash_vbmeta_a.txt" 2>&1
"$host_fastboot" -s "$serial" set_active a \
  > "$output_dir/set_active_a.txt" 2>&1

current_step="verify_final_slot"
for attempt in 1 2 3; do
  if timeout 5 "$host_fastboot" -s "$serial" getvar current-slot \
    > "$output_dir/current_slot_attempt_${attempt}.txt" 2>&1 &&
    grep -Fq 'current-slot: a' \
      "$output_dir/current_slot_attempt_${attempt}.txt"; then
    final_slot_status="pass_a"
    break
  fi
  sleep 1
done
if [[ "$final_slot_status" != "pass_a" ]]; then
  failure_reasons+=("final_slot_a_not_verified")
  false
fi

current_step="transaction_complete"
write_summary "pass" "tb321fu_coherent_logical_slot_a_flash_pass_left_fastboot"
cat "$output_dir/summary.env"
