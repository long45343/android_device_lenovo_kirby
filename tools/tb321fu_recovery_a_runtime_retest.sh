#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
output_dir=""
current_recovery="out/target/product/kirby/recovery.img"
working_recovery="/mnt/ssd2/tb321fu_image_backups/m9413_kirby_identity_clean_full_build_20260721_145716/out_pre_identity_TB321FU/target/product/TB321FU/recovery.img"
execute=0
confirm_flash=0
restore_on_fail=1
wait_seconds=90
fastboot_probe_timeout_seconds=15

usage() {
  cat <<'EOF'
Usage:
  tb321fu_recovery_a_runtime_retest.sh --output-dir DIR [options]

Options:
  --serial SERIAL                         ADB/Fastboot serial. Default:
                                          HA2C5K1V or TB321FU_SERIAL.
  --output-dir DIR                        Artifact directory. Default:
                                          timestamped dir.
  --current-recovery IMG                  Current kirby recovery image.
                                          Default: out/target/product/kirby/recovery.img
  --working-recovery IMG                  Known-working fallback recovery image.
  --wait-seconds N                        Wait for Recovery ADB after reboot.
                                          Default: 90.
  --execute                               Actually perform the recovery_a flash.
  --i-understand-recovery-a-flash          Required together with --execute.
  --no-restore-on-fail                    Do not restore the known-working
                                          recovery_a image if the current
                                          recovery retest fails and fastboot is
                                          available.
  -h, --help                              Show this help.

Default mode is plan-only. It writes the exact scoped command plan and image
hashes but does not mutate the device.

Execute mode is intentionally narrow for RECOVERY-A-001:
  - refuse to run while adb state is sideload;
  - flash only recovery_a with the current kirby recovery image;
  - do not flash broad vbmeta_a or logical partitions;
  - reboot to Recovery and require slot-A Recovery ADB;
  - collect /tmp/recovery.log and basic Recovery props when available;
  - if the retest fails and fastboot is visible, restore the known-working
    M9.413 recovery_a image by default.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing value for --output-dir}"
      shift 2
      ;;
    --current-recovery)
      current_recovery="${2:?missing value for --current-recovery}"
      shift 2
      ;;
    --working-recovery)
      working_recovery="${2:?missing value for --working-recovery}"
      shift 2
      ;;
    --wait-seconds)
      wait_seconds="${2:?missing value for --wait-seconds}"
      shift 2
      ;;
    --execute)
      execute=1
      shift
      ;;
    --i-understand-recovery-a-flash)
      confirm_flash=1
      shift
      ;;
    --no-restore-on-fail)
      restore_on_fail=0
      shift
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

if ! [[ "${wait_seconds}" =~ ^[0-9]+$ ]]; then
  echo "--wait-seconds must be a non-negative integer" >&2
  exit 2
fi

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9496_recovery_a_runtime_retest_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${output_dir}"

if [[ ! -f "${current_recovery}" ]]; then
  echo "current recovery image missing: ${current_recovery}" >&2
  exit 2
fi
if [[ ! -f "${working_recovery}" ]]; then
  echo "working recovery image missing: ${working_recovery}" >&2
  exit 2
fi
if (( execute && ! confirm_flash )); then
  echo "--execute requires --i-understand-recovery-a-flash" >&2
  exit 2
fi

adb_cmd=(adb -s "${serial}")
fastboot_cmd=(fastboot -s "${serial}")

run_host() {
  local name="$1"
  shift
  "$@" >"${output_dir}/${name}" 2>&1 || true
}

run_adb() {
  local name="$1"
  shift
  "${adb_cmd[@]}" "$@" >"${output_dir}/${name}" 2>&1 || true
}

run_fastboot() {
  local name="$1"
  shift
  timeout "${fastboot_probe_timeout_seconds}" "${fastboot_cmd[@]}" "$@" >"${output_dir}/${name}" 2>&1 || true
}

run_shell() {
  local name="$1"
  shift
  "${adb_cmd[@]}" shell "$@" >"${output_dir}/${name}" 2>&1 || true
}

adb_state() {
  "${adb_cmd[@]}" get-state 2>/dev/null | tr -d '\r\n' || true
}

fastboot_visible() {
  fastboot -s "${serial}" devices 2>/dev/null | awk -v s="${serial}" '$1 == s {print "yes"; exit}'
}

wait_for_fastboot() {
  local deadline=$((SECONDS + wait_seconds))
  while (( SECONDS <= deadline )); do
    if [[ "$(fastboot_visible)" == "yes" ]]; then
      return 0
    fi
    sleep 1
  done
  return 1
}

wait_for_recovery_adb() {
  local deadline=$((SECONDS + wait_seconds))
  local state=""
  while (( SECONDS <= deadline )); do
    state="$(adb_state)"
    if [[ "${state}" == "recovery" || "${state}" == "device" ]]; then
      run_shell recovery_props.txt '
printf "ro_boot_slot_suffix=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "ro_bootmode=%s\n" "$(getprop ro.bootmode)"
printf "init_svc_recovery=%s\n" "$(getprop init.svc.recovery)"
printf "init_svc_adbd=%s\n" "$(getprop init.svc.adbd)"
printf "ro_product_device=%s\n" "$(getprop ro.product.device)"
printf "ro_lineage_device=%s\n" "$(getprop ro.lineage.device)"
'
      return 0
    fi
    sleep 1
  done
  return 1
}

write_plan() {
  cat >"${output_dir}/command_plan.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

# RECOVERY-A-001 narrow runtime retest. Do not run while another sideload is in
# progress. This plan intentionally flashes recovery_a only.

adb -s ${serial} get-state
fastboot -s ${serial} devices
sha256sum '${current_recovery}' '${working_recovery}'

# If Android/Recovery ADB is available and not sideload:
adb -s ${serial} reboot bootloader

fastboot -s ${serial} getvar product
fastboot -s ${serial} getvar current-slot
fastboot -s ${serial} getvar slot-successful:a
fastboot -s ${serial} flash recovery_a '${current_recovery}'
fastboot -s ${serial} set_active a
fastboot -s ${serial} reboot recovery

adb -s ${serial} wait-for-recovery
adb -s ${serial} shell 'getprop ro.boot.slot_suffix; getprop init.svc.recovery; getprop init.svc.adbd'
adb -s ${serial} shell cat /tmp/recovery.log

# Restore path if current recovery does not expose slot-A Recovery ADB and
# fastboot is visible:
fastboot -s ${serial} flash recovery_a '${working_recovery}'
fastboot -s ${serial} set_active a
fastboot -s ${serial} reboot recovery
EOF
}

current_sha="$(sha256sum "${current_recovery}" | awk '{print $1}')"
working_sha="$(sha256sum "${working_recovery}" | awk '{print $1}')"
current_size="$(stat -c %s "${current_recovery}")"
working_size="$(stat -c %s "${working_recovery}")"

run_host host_date_start.txt date -Iseconds
run_host image_sha256.txt sha256sum "${current_recovery}" "${working_recovery}"
run_host image_stat.txt stat -c '%n size=%s mtime=%y' "${current_recovery}" "${working_recovery}"
write_plan

initial_adb_state="$(adb_state)"
run_adb adb_state_initial.txt get-state
run_host fastboot_devices_initial.txt fastboot -s "${serial}" devices

if (( ! execute )); then
  {
    echo "status=planned"
    echo "classification=recovery_a_runtime_retest_plan_ready"
    echo "serial=${serial}"
    echo "execute=0"
    echo "current_recovery=${current_recovery}"
    echo "working_recovery=${working_recovery}"
    echo "current_sha256=${current_sha}"
    echo "working_sha256=${working_sha}"
    echo "current_size=${current_size}"
    echo "working_size=${working_size}"
    echo "fastboot_probe_timeout_seconds=${fastboot_probe_timeout_seconds}"
    echo "device_mutation=none"
    echo "next_action=no_retest_required_after_m9508_pass_rerun_only_for_new_recovery_or_init_change"
  } >"${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
  exit 0
fi

if [[ "${initial_adb_state}" == "sideload" ]]; then
  {
    echo "status=not_ready"
    echo "classification=recovery_a_runtime_retest_refused_sideload"
    echo "reason=adb_state_sideload"
    echo "serial=${serial}"
    echo "execute=1"
    echo "device_mutation=none"
    echo "next_action=finish_current_sideload_before_recovery_a_retest"
  } >"${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
  exit 10
fi

if [[ "${initial_adb_state}" == "device" || "${initial_adb_state}" == "recovery" ]]; then
  run_adb adb_reboot_bootloader.txt reboot bootloader
  if ! wait_for_fastboot; then
    {
      echo "status=fail"
      echo "classification=recovery_a_runtime_retest_no_fastboot_after_adb_reboot"
      echo "serial=${serial}"
      echo "execute=1"
      echo "device_mutation=adb_reboot_bootloader_only"
    } >"${output_dir}/summary.env"
    cat "${output_dir}/summary.env"
    exit 11
  fi
elif [[ "$(fastboot_visible)" == "yes" ]]; then
  :
else
  {
    echo "status=not_ready"
    echo "classification=recovery_a_runtime_retest_no_transport"
    echo "serial=${serial}"
    echo "execute=1"
    echo "adb_state=${initial_adb_state:-missing}"
    echo "device_mutation=none"
  } >"${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
  exit 10
fi

run_fastboot fastboot_getvar_product.txt getvar product
run_fastboot fastboot_getvar_current_slot.txt getvar current-slot
run_fastboot fastboot_getvar_slot_a.txt getvar slot-successful:a

"${fastboot_cmd[@]}" flash recovery_a "${current_recovery}" >"${output_dir}/flash_current_recovery_a.txt" 2>&1
"${fastboot_cmd[@]}" set_active a >"${output_dir}/set_active_a_after_current_flash.txt" 2>&1 || true
"${fastboot_cmd[@]}" reboot recovery >"${output_dir}/reboot_recovery_after_current_flash.txt" 2>&1 || true

retest_pass=0
if wait_for_recovery_adb; then
  run_adb recovery_adb_state.txt get-state
  run_shell tmp_recovery_log.txt 'cat /tmp/recovery.log 2>&1 || true'
  slot="$(awk -F= '$1 == "ro_boot_slot_suffix" {print $2; exit}' "${output_dir}/recovery_props.txt" 2>/dev/null || true)"
  recovery_svc="$(awk -F= '$1 == "init_svc_recovery" {print $2; exit}' "${output_dir}/recovery_props.txt" 2>/dev/null || true)"
  if [[ "${slot}" == "_a" && "${recovery_svc}" == "running" ]]; then
    retest_pass=1
  fi
else
  run_host fastboot_devices_after_recovery_wait.txt fastboot -s "${serial}" devices
  run_fastboot fastboot_getvar_after_recovery_wait.txt getvar all
fi

restore_result="not_needed"
if (( retest_pass == 0 && restore_on_fail )); then
  if [[ "$(fastboot_visible)" == "yes" ]]; then
    "${fastboot_cmd[@]}" flash recovery_a "${working_recovery}" >"${output_dir}/restore_working_recovery_a.txt" 2>&1 || true
    "${fastboot_cmd[@]}" set_active a >"${output_dir}/set_active_a_after_restore.txt" 2>&1 || true
    "${fastboot_cmd[@]}" reboot recovery >"${output_dir}/reboot_recovery_after_restore.txt" 2>&1 || true
    restore_result="attempted"
  else
    restore_result="skipped_fastboot_not_visible"
  fi
fi

status="fail"
classification="recovery_a_runtime_retest_fail"
if (( retest_pass )); then
  status="pass"
  classification="recovery_a_runtime_retest_pass"
fi

{
  echo "status=${status}"
  echo "classification=${classification}"
  echo "serial=${serial}"
  echo "execute=1"
  echo "current_recovery=${current_recovery}"
  echo "working_recovery=${working_recovery}"
  echo "current_sha256=${current_sha}"
  echo "working_sha256=${working_sha}"
  echo "flash_scope=recovery_a_only"
  echo "broad_vbmeta_flash=0"
  echo "logical_partition_flash=0"
  echo "set_active_a_attempted=1"
  echo "fastboot_probe_timeout_seconds=${fastboot_probe_timeout_seconds}"
  echo "retest_pass=${retest_pass}"
  echo "restore_on_fail=${restore_on_fail}"
  echo "restore_result=${restore_result}"
  echo "host_end_iso=$(date -Iseconds)"
} >"${output_dir}/summary.env"

cat "${output_dir}/summary.env"
if (( ! retest_pass )); then
  exit 11
fi
