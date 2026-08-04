#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_m9523_user_flags0_slot_a_flash.sh \
  --output-dir DIR [--serial SERIAL] [--execute]

Options:
  --serial SERIAL   Target serial (default: HA2C5K1V).
  --output-dir DIR  New external evidence directory (required).
  --execute         Perform the guarded slot-A flash. Without this flag,
                    only host/device preflight and the plan are emitted.
  -h, --help        Show this help.

Flashes the exact frozen M9.523 target-files image set with its matching
flags-zero Phase3 vbmeta pair. It preserves userdata, metadata, Stock DLKM,
all slot-B partitions, and physical firmware partitions.

Execution stops in bootloader fastboot with slot A active. Boot Recovery A and
restore the official MindTheGapps package before the first Android boot.
EOF
}

serial="HA2C5K1V"
output_dir=""
execute="no"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial) serial="${2:?missing --serial value}"; shift 2 ;;
    --output-dir) output_dir="${2:?missing --output-dir value}"; shift 2 ;;
    --execute) execute="yes"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$output_dir" ]]; then
  echo "--output-dir is required" >&2
  exit 2
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../../../.." && pwd)"
candidate_root="/mnt/ssd2/tb321fu_image_backups/m9523_user_release_finalization_20260726_052311"
image_dir="$candidate_root/user_target_files_baseline/images"
phase3_dir="$candidate_root/flags0_phase3"
rollback_root="/mnt/ssd2/tb321fu_image_backups/m9518_google_product_policy_hardening_20260726_014455/userdebug_m9518_pre_user_build"
rollback_image_dir="$rollback_root/images"
rollback_phase3_dir="$rollback_root/phase3_avb"
boot_chain_checker="$repo_root/tools/tb321fu/check_boot_chain.py"
expected_recovery_b_sha256="0239d1415310e67a91d5e60d14c2e66b6c9288ca05b3c51b87ddfbb9092c5462"

output_dir="$(realpath -m "$output_dir")"
case "$output_dir/" in
  "$repo_root/"*|"$candidate_root/"*|"$rollback_root/"*)
    echo "--output-dir must be outside source, candidate, and rollback trees" >&2
    exit 2
    ;;
esac
if [[ -d "$output_dir" ]] &&
   [[ -n "$(find "$output_dir" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
  echo "--output-dir must be new or empty: $output_dir" >&2
  exit 2
fi
mkdir -p "$output_dir"

declare -A expected_candidate_sha256=(
  [boot.img]="44de0ddfa31edb2bb417b888f3b6552f56e3b2611663f9e6148b44c633ca9356"
  [dtbo.img]="a4b5c64502d143c1f6d94b96b9e2306d13badd1398b8a2f93ba0b41d4a494c86"
  [init_boot.img]="de0f6a7437d4f0c09a11754cdb1ff2c06055bf548b2ff37978be8242782de0e0"
  [odm.img]="4784e14fea06db8031dc1e735480decf990e820461d4b75156b980e2af6f359a"
  [product.img]="dfdca80665962485bc0e8743ab5b41342759da1f42f275310dac9c5eeade2dbe"
  [recovery.img]="e4c5a10111446aa08b1195e0b3e03af8e08a7b7b03b6f8cab6cec8aa26993303"
  [system.img]="7081e5cf0145af21c9e613dc952ecfd97973c7e5d89eb0236d95f89ce8b68025"
  [system_ext.img]="e34df3fd644d2ba3c2e1bbe35be3cf1f327e62c41eafe7203594b5c87f9440fb"
  [vendor.img]="c20195c7449046c60cd4e09daad5f35a4850c3d7e454031016dc3fe7a7325816"
  [vendor_boot.img]="b841e72843b223576cbd199ee21c58d717fa9371dc12e785338e4e1e3683cb7f"
)
expected_vbmeta_sha256="09887f16aa6895a77bd312c5373a2821d6adc363f27fb12e5a5607b0fd035dd4"
expected_vbmeta_system_sha256="6a42739d45143487883306726a0a2d591c49091188495bbad642ed3174b64be8"

failure_reasons=()
candidate_hash_pass_count=0
rollback_hash_status="missing"
boot_chain_status="missing"
transport_initial="missing"
recovery_b_before_sha256="missing"
current_step="host_preflight"
mutation_started="no"
boot_slot_selection_changed="no"

write_summary() {
  local status="$1"
  local classification="$2"
  local failure_count failure_csv
  failure_count="${#failure_reasons[@]}"
  failure_csv="none"
  if (( failure_count > 0 )); then
    failure_csv="$(IFS=,; printf '%s' "${failure_reasons[*]}")"
  fi
  {
    printf 'status=%s\n' "$status"
    printf 'classification=%s\n' "$classification"
    printf 'serial=%s\n' "$serial"
    printf 'execute=%s\n' "$execute"
    printf 'current_step=%s\n' "$current_step"
    printf 'mutation_started=%s\n' "$mutation_started"
    printf 'boot_slot_selection_changed=%s\n' "$boot_slot_selection_changed"
    printf 'candidate_root=%s\n' "$candidate_root"
    printf 'candidate_hash_pass_count=%s\n' "$candidate_hash_pass_count"
    printf 'expected_candidate_hash_count=12\n'
    printf 'rollback_root=%s\n' "$rollback_root"
    printf 'rollback_hash_status=%s\n' "$rollback_hash_status"
    printf 'boot_chain_status=%s\n' "$boot_chain_status"
    printf 'transport_initial=%s\n' "$transport_initial"
    printf 'recovery_b_before_sha256=%s\n' "$recovery_b_before_sha256"
    printf 'expected_recovery_b_sha256=%s\n' "$expected_recovery_b_sha256"
    printf 'failure_count=%s\n' "$failure_count"
    printf 'failure_reasons=%s\n' "$failure_csv"
    printf 'flashed_slot=a\n'
    printf 'preserved_slot_b=yes\n'
    printf 'preserved_userdata=yes\n'
    printf 'preserved_metadata=yes\n'
    printf 'preserved_system_dlkm_a=yes\n'
    printf 'preserved_vendor_dlkm_a=yes\n'
    printf 'preserved_physical_firmware=yes\n'
    printf 'safe_recovery_condition=only_if_mutation_started_and_bootloader_fastboot_is_available\n'
    printf 'safe_recovery_command_1=%q\n' "fastboot -s $serial set_active b"
    printf 'safe_recovery_command_2=%q\n' "fastboot -s $serial reboot recovery"
  } > "$output_dir/summary.env"
}

handle_error() {
  local rc=$?
  failure_reasons+=("step_${current_step}_rc_${rc}")
  write_summary "fail" "m9523_user_flags0_slot_a_flash_fail"
  exit "$rc"
}
trap handle_error ERR

current_step="host_tool_resolution"
host_fastboot="$repo_root/out/host/linux-x86/bin/fastboot"
host_adb="$repo_root/out/host/linux-x86/bin/adb"
if [[ -x "$host_fastboot" ]]; then
  fastboot_bin="$host_fastboot"
elif command -v fastboot >/dev/null 2>&1; then
  fastboot_bin="$(command -v fastboot)"
else
  failure_reasons+=("host_fastboot_missing")
  write_summary "fail" "m9523_user_flags0_slot_a_flash_host_tool_fail"
  exit 1
fi
if [[ -x "$host_adb" ]]; then
  adb_bin="$host_adb"
elif command -v adb >/dev/null 2>&1; then
  adb_bin="$(command -v adb)"
else
  failure_reasons+=("host_adb_missing")
  write_summary "fail" "m9523_user_flags0_slot_a_flash_host_tool_fail"
  exit 1
fi

sha256_file() {
  sha256sum "$1" | awk '{print $1}'
}

for image in "${!expected_candidate_sha256[@]}"; do
  image_path="$image_dir/$image"
  if [[ ! -f "$image_path" ]]; then
    failure_reasons+=("candidate_${image}_missing")
    continue
  fi
  actual_hash="$(sha256_file "$image_path")"
  if [[ "$actual_hash" != "${expected_candidate_sha256[$image]}" ]]; then
    failure_reasons+=("candidate_${image}_hash_mismatch")
    continue
  fi
  candidate_hash_pass_count=$((candidate_hash_pass_count + 1))
  printf '%s  %s\n' "$actual_hash" "$image_path" \
    >> "$output_dir/candidate_images.sha256"
done

for vbmeta_name in vbmeta.img vbmeta_system.img; do
  vbmeta_path="$phase3_dir/$vbmeta_name"
  if [[ ! -f "$vbmeta_path" ]]; then
    failure_reasons+=("phase3_${vbmeta_name}_missing")
    continue
  fi
  actual_hash="$(sha256_file "$vbmeta_path")"
  if [[ "$vbmeta_name" == "vbmeta.img" ]]; then
    expected_hash="$expected_vbmeta_sha256"
  else
    expected_hash="$expected_vbmeta_system_sha256"
  fi
  if [[ "$actual_hash" != "$expected_hash" ]]; then
    failure_reasons+=("phase3_${vbmeta_name}_hash_mismatch")
    continue
  fi
  candidate_hash_pass_count=$((candidate_hash_pass_count + 1))
  printf '%s  %s\n' "$actual_hash" "$vbmeta_path" \
    >> "$output_dir/candidate_images.sha256"
done

current_step="rollback_hash_check"
if (
  cd "$rollback_image_dir"
  sha256sum -c ../images.sha256
  cd "$rollback_phase3_dir"
  sha256sum -c ../phase3_avb.sha256
) > "$output_dir/rollback_hash_check.txt" 2>&1; then
  rollback_hash_status="pass"
else
  rollback_hash_status="fail"
  failure_reasons+=("rollback_hash_check_failed")
fi

current_step="boot_chain_check"
if python3 "$boot_chain_checker" \
  --product-out "$image_dir" \
  --avb-dir "$phase3_dir" \
  --checks all \
  > "$output_dir/check_boot_chain.txt" 2>&1; then
  boot_chain_status="pass"
else
  boot_chain_status="fail"
  failure_reasons+=("boot_chain_check_failed")
fi

if (( candidate_hash_pass_count != 12 )); then
  failure_reasons+=("candidate_hash_pass_count_${candidate_hash_pass_count}_expected_12")
fi

fastboot_mode() {
  local output
  output="$(timeout 3 "$fastboot_bin" -s "$serial" getvar is-userspace 2>&1 || true)"
  if grep -Fq 'is-userspace: yes' <<<"$output"; then
    printf 'fastbootd\n'
  elif grep -Fq 'is-userspace: no' <<<"$output"; then
    printf 'fastboot\n'
  else
    printf 'none\n'
  fi
}

adb_state() {
  timeout 3 "$adb_bin" -s "$serial" get-state 2>/dev/null || true
}

wait_fastboot_mode() {
  local expected="$1"
  local observed
  for _ in $(seq 1 60); do
    observed="$(fastboot_mode)"
    if [[ "$observed" == "$expected" ]]; then
      return 0
    fi
    sleep 1
  done
  return 1
}

wait_adb_recovery() {
  local state slot
  for _ in $(seq 1 60); do
    state="$(adb_state)"
    if [[ "$state" == "recovery" || "$state" == "device" ]]; then
      slot="$("$adb_bin" -s "$serial" shell getprop ro.boot.slot_suffix 2>/dev/null | tr -d '\r' || true)"
      if [[ "$slot" == "_b" ]]; then
        return 0
      fi
    fi
    sleep 1
  done
  return 1
}

observed_fastboot_mode="$(fastboot_mode)"
observed_adb_state="$(adb_state)"
if [[ "$observed_fastboot_mode" == "fastboot" ||
      "$observed_fastboot_mode" == "fastbootd" ]]; then
  transport_initial="$observed_fastboot_mode"
elif [[ "$observed_adb_state" == "device" ||
        "$observed_adb_state" == "recovery" ]]; then
  transport_initial="adb_${observed_adb_state}"
else
  failure_reasons+=("target_transport_missing")
fi

{
  printf 'serial=%s\n' "$serial"
  printf 'initial_fastboot_mode=%s\n' "$observed_fastboot_mode"
  printf 'initial_adb_state=%s\n' "${observed_adb_state:-missing}"
  printf 'planned_physical_partitions=boot_a,init_boot_a,vendor_boot_a,dtbo_a,recovery_a,vbmeta_system_a,vbmeta_a\n'
  printf 'planned_logical_partitions=odm_a,product_a,system_a,system_ext_a,vendor_a\n'
  printf 'preserved_partitions=all_slot_b,userdata,metadata,system_dlkm_a,vendor_dlkm_a,pvmfw_and_other_firmware\n'
  printf 'post_flash_state=bootloader_fastboot_slot_a_active\n'
} > "$output_dir/plan.env"

if (( ${#failure_reasons[@]} > 0 )); then
  write_summary "fail" "m9523_user_flags0_slot_a_flash_preflight_fail"
  cat "$output_dir/summary.env"
  exit 1
fi

if [[ "$execute" != "yes" ]]; then
  current_step="plan_complete"
  write_summary "pass" "m9523_user_flags0_slot_a_flash_plan_pass"
  cat "$output_dir/summary.env"
  exit 0
fi

current_step="enter_bootloader_fastboot"
case "$transport_initial" in
  fastboot)
    ;;
  fastbootd)
    "$fastboot_bin" -s "$serial" reboot bootloader \
      > "$output_dir/reboot_bootloader_from_fastbootd.txt" 2>&1
    wait_fastboot_mode fastboot
    ;;
  adb_*)
    "$adb_bin" -s "$serial" reboot bootloader \
      > "$output_dir/adb_reboot_bootloader.txt" 2>&1
    wait_fastboot_mode fastboot
    ;;
esac

current_step="bootloader_identity"
"$fastboot_bin" -s "$serial" getvar product \
  > "$output_dir/fastboot_product.txt" 2>&1
grep -Fq 'product: kirby' "$output_dir/fastboot_product.txt"
"$fastboot_bin" -s "$serial" getvar current-slot \
  > "$output_dir/fastboot_current_slot_before.txt" 2>&1 || true
"$fastboot_bin" -s "$serial" getvar slot-unbootable:a \
  > "$output_dir/fastboot_slot_a_unbootable_before.txt" 2>&1 || true
"$fastboot_bin" -s "$serial" getvar slot-unbootable:b \
  > "$output_dir/fastboot_slot_b_unbootable_before.txt" 2>&1 || true

current_step="enter_slot_b_recovery_for_readback"
"$fastboot_bin" -s "$serial" set_active b \
  > "$output_dir/set_active_b_for_readback.txt" 2>&1
boot_slot_selection_changed="yes"
"$fastboot_bin" -s "$serial" reboot recovery \
  > "$output_dir/reboot_slot_b_recovery_for_readback.txt" 2>&1
wait_adb_recovery
{
  printf 'adb_state=%s\n' "$(adb_state)"
  printf 'slot=%s\n' "$("$adb_bin" -s "$serial" shell getprop ro.boot.slot_suffix | tr -d '\r')"
  printf 'init_svc_recovery=%s\n' "$("$adb_bin" -s "$serial" shell getprop init.svc.recovery | tr -d '\r')"
  printf 'init_svc_adbd=%s\n' "$("$adb_bin" -s "$serial" shell getprop init.svc.adbd | tr -d '\r')"
  printf 'sys_usb_state=%s\n' "$("$adb_bin" -s "$serial" shell getprop sys.usb.state | tr -d '\r')"
} > "$output_dir/slot_b_recovery_readback_state.env"

current_step="recovery_b_readback"
"$adb_bin" -s "$serial" shell \
  sha256sum /dev/block/by-name/recovery_b \
  > "$output_dir/recovery_b_before.sha256"
recovery_b_before_sha256="$(
  awk 'NR == 1 { print $1 }' "$output_dir/recovery_b_before.sha256" | tr -d '\r'
)"
if [[ "$recovery_b_before_sha256" != "$expected_recovery_b_sha256" ]]; then
  failure_reasons+=("recovery_b_before_hash_mismatch")
  false
fi

current_step="return_bootloader_after_recovery_b_readback"
"$adb_bin" -s "$serial" reboot bootloader \
  > "$output_dir/adb_reboot_bootloader_after_recovery_b_readback.txt" 2>&1
wait_fastboot_mode fastboot

mutation_started="yes"
current_step="flash_slot_a_static_non_vbmeta"
"$fastboot_bin" -s "$serial" flash boot_a "$image_dir/boot.img" \
  > "$output_dir/flash_boot_a.txt" 2>&1
"$fastboot_bin" -s "$serial" flash init_boot_a "$image_dir/init_boot.img" \
  > "$output_dir/flash_init_boot_a.txt" 2>&1
"$fastboot_bin" -s "$serial" flash vendor_boot_a "$image_dir/vendor_boot.img" \
  > "$output_dir/flash_vendor_boot_a.txt" 2>&1
"$fastboot_bin" -s "$serial" flash dtbo_a "$image_dir/dtbo.img" \
  > "$output_dir/flash_dtbo_a.txt" 2>&1
"$fastboot_bin" -s "$serial" flash recovery_a "$image_dir/recovery.img" \
  > "$output_dir/flash_recovery_a.txt" 2>&1

current_step="enter_slot_b_recovery"
"$fastboot_bin" -s "$serial" set_active b \
  > "$output_dir/set_active_b.txt" 2>&1
"$fastboot_bin" -s "$serial" reboot recovery \
  > "$output_dir/reboot_slot_b_recovery.txt" 2>&1
wait_adb_recovery
{
  printf 'adb_state=%s\n' "$(adb_state)"
  printf 'slot=%s\n' "$("$adb_bin" -s "$serial" shell getprop ro.boot.slot_suffix | tr -d '\r')"
  printf 'lineage_version=%s\n' "$("$adb_bin" -s "$serial" shell getprop ro.lineage.version | tr -d '\r')"
} > "$output_dir/slot_b_recovery_state.env"

current_step="enter_fastbootd"
"$adb_bin" -s "$serial" reboot fastboot \
  > "$output_dir/adb_reboot_fastbootd.txt" 2>&1
wait_fastboot_mode fastbootd
"$fastboot_bin" -s "$serial" getvar is-userspace \
  > "$output_dir/fastbootd_is_userspace.txt" 2>&1

current_step="flash_slot_a_logical"
"$fastboot_bin" -s "$serial" flash odm_a "$image_dir/odm.img" \
  > "$output_dir/flash_odm_a.txt" 2>&1
"$fastboot_bin" -s "$serial" flash product_a "$image_dir/product.img" \
  > "$output_dir/flash_product_a.txt" 2>&1
"$fastboot_bin" -s "$serial" flash system_a "$image_dir/system.img" \
  > "$output_dir/flash_system_a.txt" 2>&1
"$fastboot_bin" -s "$serial" flash system_ext_a "$image_dir/system_ext.img" \
  > "$output_dir/flash_system_ext_a.txt" 2>&1
"$fastboot_bin" -s "$serial" flash vendor_a "$image_dir/vendor.img" \
  > "$output_dir/flash_vendor_a.txt" 2>&1

current_step="return_bootloader"
"$fastboot_bin" -s "$serial" reboot bootloader \
  > "$output_dir/reboot_bootloader_after_logical.txt" 2>&1
wait_fastboot_mode fastboot

current_step="flash_slot_a_vbmeta"
"$fastboot_bin" -s "$serial" flash vbmeta_system_a \
  "$phase3_dir/vbmeta_system.img" \
  > "$output_dir/flash_vbmeta_system_a.txt" 2>&1
"$fastboot_bin" -s "$serial" flash vbmeta_a "$phase3_dir/vbmeta.img" \
  > "$output_dir/flash_vbmeta_a.txt" 2>&1
"$fastboot_bin" -s "$serial" set_active a \
  > "$output_dir/set_active_a.txt" 2>&1
current_slot_verified="no"
: > "$output_dir/fastboot_current_slot_after.txt"
for attempt in 1 2 3; do
  attempt_log="$output_dir/fastboot_current_slot_after_attempt_${attempt}.txt"
  if timeout 5 "$fastboot_bin" -s "$serial" getvar current-slot \
    > "$attempt_log" 2>&1; then
    :
  fi
  {
    printf 'attempt=%s\n' "$attempt"
    cat "$attempt_log"
  } >> "$output_dir/fastboot_current_slot_after.txt"
  if grep -Fq 'current-slot: a' "$attempt_log"; then
    current_slot_verified="yes"
    break
  fi
  sleep 1
done
if [[ "$current_slot_verified" != "yes" ]]; then
  failure_reasons+=("final_slot_a_not_verified_after_3_attempts")
  false
fi

current_step="flash_complete"
write_summary "pass" "m9523_user_flags0_slot_a_flash_pass_left_fastboot"
cat "$output_dir/summary.env"
