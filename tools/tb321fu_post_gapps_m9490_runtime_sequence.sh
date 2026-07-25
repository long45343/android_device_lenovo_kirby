#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
output_dir=""
vendor_img="out/target/product/kirby/vendor.img"
vbmeta_img="/mnt/ssd2/tb321fu_image_backups/m9490_stock_refresh_rate_vendor_overlay_20260724_095147/phase3_avb/vbmeta.img"
expected_vendor_sha="a496b65714da21b0578e25f74902ae3b9e6107451b18bbeeb089a66dfedcbc08"
expected_vbmeta_sha="988cc3820c0c48a37905b13e3dad09dd287a68fd6a91151807d14eef146db99b"
execute=0
confirm_flash=0
wait_seconds=420
run_basic_boot_check=1

usage() {
  cat <<'EOF'
Usage:
  tb321fu_post_gapps_m9490_runtime_sequence.sh --output-dir DIR [options]

Options:
  --serial SERIAL                         ADB/Fastboot serial. Default:
                                          HA2C5K1V or TB321FU_SERIAL.
  --output-dir DIR                        Artifact directory. Default:
                                          timestamped dir.
  --vendor-img IMG                        M9.490 vendor image.
  --vbmeta-img IMG                        Matching M9.490 root vbmeta image.
  --expected-vendor-sha SHA               Expected vendor.img SHA-256.
  --expected-vbmeta-sha SHA               Expected vbmeta.img SHA-256.
  --wait-seconds N                        Wait for transports/boot. Default: 420.
  --execute                               Actually flash vendor_a/vbmeta_a.
  --i-understand-m9490-vendor-vbmeta-flash
                                          Required together with --execute.
  --no-basic-boot-check                   Skip post-reboot Android boot check.
  -h, --help                              Show this help.

Default mode is plan-only. It writes the scoped post-GApps/M9.490 sequence,
image hashes, and expected follow-up gates without mutating the device.

Execute mode is intentionally narrow:
  - refuses to run while adb state is sideload;
  - flashes only vendor_a in fastbootd and root vbmeta_a in bootloader fastboot;
  - does not flash product/system_ext/system/odm/recovery/logical partitions;
  - does not touch userdata or metadata;
  - sets active slot A and reboots;
  - optionally waits for Android sys.boot_completed=1.

Run this only after the official MindTheGapps sideload has returned host rc 0
and Recovery install status 0.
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
    --vendor-img)
      vendor_img="${2:?missing value for --vendor-img}"
      shift 2
      ;;
    --vbmeta-img)
      vbmeta_img="${2:?missing value for --vbmeta-img}"
      shift 2
      ;;
    --expected-vendor-sha)
      expected_vendor_sha="${2:?missing value for --expected-vendor-sha}"
      shift 2
      ;;
    --expected-vbmeta-sha)
      expected_vbmeta_sha="${2:?missing value for --expected-vbmeta-sha}"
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
    --i-understand-m9490-vendor-vbmeta-flash)
      confirm_flash=1
      shift
      ;;
    --no-basic-boot-check)
      run_basic_boot_check=0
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
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9497_post_gapps_m9490_runtime_sequence_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${output_dir}"

if [[ ! -f "${vendor_img}" ]]; then
  echo "vendor image missing: ${vendor_img}" >&2
  exit 2
fi
if [[ ! -f "${vbmeta_img}" ]]; then
  echo "vbmeta image missing: ${vbmeta_img}" >&2
  exit 2
fi
if (( execute && ! confirm_flash )); then
  echo "--execute requires --i-understand-m9490-vendor-vbmeta-flash" >&2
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
  "${fastboot_cmd[@]}" "$@" >"${output_dir}/${name}" 2>&1 || true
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

fastboot_is_userspace() {
  "${fastboot_cmd[@]}" getvar is-userspace 2>&1 | sed -n 's/^is-userspace: //p' | tail -1 | tr -d '\r\n' || true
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

wait_for_android_boot() {
  local deadline=$((SECONDS + wait_seconds))
  local state="" boot_completed=""
  while (( SECONDS <= deadline )); do
    state="$(adb_state)"
    if [[ "${state}" == "device" ]]; then
      boot_completed="$("${adb_cmd[@]}" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n' || true)"
      if [[ "${boot_completed}" == "1" ]]; then
        return 0
      fi
    fi
    sleep 2
  done
  return 1
}

vendor_sha="$(sha256sum "${vendor_img}" | awk '{print $1}')"
vbmeta_sha="$(sha256sum "${vbmeta_img}" | awk '{print $1}')"
vendor_size="$(stat -c %s "${vendor_img}")"
vbmeta_size="$(stat -c %s "${vbmeta_img}")"
sha_status="pass"
if [[ "${vendor_sha}" != "${expected_vendor_sha}" || "${vbmeta_sha}" != "${expected_vbmeta_sha}" ]]; then
  sha_status="fail"
fi

run_host host_date_start.txt date -Iseconds
run_host image_sha256.txt sha256sum "${vendor_img}" "${vbmeta_img}"
run_host image_stat.txt stat -c '%n size=%s mtime=%y' "${vendor_img}" "${vbmeta_img}"
run_adb adb_state_initial.txt get-state
run_host fastboot_devices_initial.txt fastboot -s "${serial}" devices

cat >"${output_dir}/command_plan.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

# Post-official-GApps M9.490 runtime sequence. Run only after sideload host rc 0
# and Recovery install status 0 are confirmed. This flashes vendor_a and root
# vbmeta_a only.

adb -s ${serial} get-state
adb -s ${serial} shell cat /tmp/recovery.log > recovery_log_before_m9490_flash.txt || true
adb -s ${serial} reboot fastboot
fastboot -s ${serial} getvar is-userspace
fastboot -s ${serial} flash vendor_a '${vendor_img}'
fastboot -s ${serial} reboot bootloader
fastboot -s ${serial} flash vbmeta_a '${vbmeta_img}'
fastboot -s ${serial} set_active a
fastboot -s ${serial} reboot
adb -s ${serial} wait-for-device
adb -s ${serial} shell 'getprop ro.boot.slot_suffix; getprop sys.boot_completed; getprop ro.lineage.version'

device/lenovo/kirby/tools/tb321fu_setupwizard_dual_flow_runtime_gate.sh \\
  --flow gapps-first \\
  --serial ${serial} \\
  --output-dir /mnt/ssd2/tb321fu_image_backups/m9488_setupwizard_gapps_first_gate_<timestamp>

device/lenovo/kirby/tools/tb321fu_display_refresh_runtime_gate.sh \\
  --serial ${serial} \\
  --output-dir /mnt/ssd2/tb321fu_image_backups/m9493_display_refresh_runtime_gate_<timestamp>

device/lenovo/kirby/tools/tb321fu_m9490_vendor_runtime_gate.sh \\
  --serial ${serial} \\
  --adb-root \\
  --output-dir /mnt/ssd2/tb321fu_image_backups/m9494_m9490_vendor_runtime_gate_<timestamp>
EOF

if [[ "${sha_status}" != "pass" ]]; then
  {
    echo "status=fail"
    echo "classification=post_gapps_m9490_runtime_sequence_image_hash_mismatch"
    echo "serial=${serial}"
    echo "execute=${execute}"
    echo "vendor_img=${vendor_img}"
    echo "vbmeta_img=${vbmeta_img}"
    echo "vendor_sha256=${vendor_sha}"
    echo "expected_vendor_sha256=${expected_vendor_sha}"
    echo "vbmeta_sha256=${vbmeta_sha}"
    echo "expected_vbmeta_sha256=${expected_vbmeta_sha}"
    echo "device_mutation=none"
  } >"${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
  exit 12
fi

initial_adb_state="$(adb_state)"

if (( ! execute )); then
  {
    echo "status=planned"
    echo "classification=post_gapps_m9490_runtime_sequence_plan_ready"
    echo "serial=${serial}"
    echo "execute=0"
    echo "vendor_img=${vendor_img}"
    echo "vbmeta_img=${vbmeta_img}"
    echo "vendor_sha256=${vendor_sha}"
    echo "vbmeta_sha256=${vbmeta_sha}"
    echo "vendor_size=${vendor_size}"
    echo "vbmeta_size=${vbmeta_size}"
    echo "flash_scope=vendor_a,vbmeta_a"
    echo "logical_partition_flash=0"
    echo "recovery_flash=0"
    echo "userdata_metadata_touch=0"
    echo "device_mutation=none"
    echo "next_action=run_execute_after_official_gapps_sideload_success"
  } >"${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
  exit 0
fi

if [[ "${initial_adb_state}" == "sideload" ]]; then
  {
    echo "status=not_ready"
    echo "classification=post_gapps_m9490_runtime_sequence_refused_sideload"
    echo "reason=adb_state_sideload"
    echo "serial=${serial}"
    echo "execute=1"
    echo "device_mutation=none"
    echo "next_action=approve_and_finish_current_official_gapps_sideload"
  } >"${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
  exit 10
fi

if [[ "${initial_adb_state}" == "device" || "${initial_adb_state}" == "recovery" ]]; then
  run_shell recovery_log_before_m9490_flash.txt 'cat /tmp/recovery.log 2>&1 || true'
  run_adb adb_reboot_fastboot.txt reboot fastboot
  if ! wait_for_fastboot; then
    {
      echo "status=fail"
      echo "classification=post_gapps_m9490_runtime_sequence_no_fastboot_after_adb_reboot"
      echo "serial=${serial}"
      echo "execute=1"
      echo "device_mutation=adb_reboot_fastboot_only"
    } >"${output_dir}/summary.env"
    cat "${output_dir}/summary.env"
    exit 11
  fi
elif [[ "$(fastboot_visible)" == "yes" ]]; then
  :
else
  {
    echo "status=not_ready"
    echo "classification=post_gapps_m9490_runtime_sequence_no_transport"
    echo "serial=${serial}"
    echo "execute=1"
    echo "adb_state=${initial_adb_state:-missing}"
    echo "device_mutation=none"
  } >"${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
  exit 10
fi

run_fastboot fastboot_getvar_before_vendor_flash.txt getvar all
userspace="$(fastboot_is_userspace)"
if [[ "${userspace}" != "yes" ]]; then
  run_fastboot fastboot_reboot_fastboot.txt reboot fastboot
  if ! wait_for_fastboot; then
    {
      echo "status=fail"
      echo "classification=post_gapps_m9490_runtime_sequence_no_fastbootd"
      echo "serial=${serial}"
      echo "execute=1"
      echo "device_mutation=fastboot_reboot_fastboot_only"
    } >"${output_dir}/summary.env"
    cat "${output_dir}/summary.env"
    exit 11
  fi
fi

run_fastboot fastboot_getvar_fastbootd.txt getvar is-userspace
"${fastboot_cmd[@]}" flash vendor_a "${vendor_img}" >"${output_dir}/flash_vendor_a.txt" 2>&1
"${fastboot_cmd[@]}" reboot bootloader >"${output_dir}/reboot_bootloader_after_vendor.txt" 2>&1 || true
if ! wait_for_fastboot; then
  {
    echo "status=fail"
    echo "classification=post_gapps_m9490_runtime_sequence_no_bootloader_after_vendor"
    echo "serial=${serial}"
    echo "execute=1"
    echo "device_mutation=vendor_a_flashed"
  } >"${output_dir}/summary.env"
  cat "${output_dir}/summary.env"
  exit 11
fi

run_fastboot fastboot_getvar_bootloader.txt getvar is-userspace
"${fastboot_cmd[@]}" flash vbmeta_a "${vbmeta_img}" >"${output_dir}/flash_vbmeta_a.txt" 2>&1
"${fastboot_cmd[@]}" set_active a >"${output_dir}/set_active_a.txt" 2>&1 || true
"${fastboot_cmd[@]}" reboot >"${output_dir}/fastboot_reboot_android.txt" 2>&1 || true

boot_check="skipped"
if (( run_basic_boot_check )); then
  if wait_for_android_boot; then
    boot_check="pass"
    run_shell android_runtime_state.txt '
printf "slot_suffix=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "lineage_version=%s\n" "$(getprop ro.lineage.version)"
printf "device_provisioned=%s\n" "$(settings get global device_provisioned 2>/dev/null)"
printf "user_setup_complete=%s\n" "$(settings get secure user_setup_complete 2>/dev/null)"
for p in com.google.android.gms com.android.vending com.google.android.gsf com.google.android.setupwizard org.lineageos.setupwizard; do
  printf "%s=" "${p}"
  pm path "${p}" | head -1
done
'
  else
    boot_check="fail"
  fi
fi

status="pass"
classification="post_gapps_m9490_runtime_sequence_flash_pass"
if [[ "${boot_check}" == "fail" ]]; then
  status="fail"
  classification="post_gapps_m9490_runtime_sequence_boot_check_fail"
fi

{
  echo "status=${status}"
  echo "classification=${classification}"
  echo "serial=${serial}"
  echo "execute=1"
  echo "vendor_img=${vendor_img}"
  echo "vbmeta_img=${vbmeta_img}"
  echo "vendor_sha256=${vendor_sha}"
  echo "vbmeta_sha256=${vbmeta_sha}"
  echo "flash_scope=vendor_a,vbmeta_a"
  echo "logical_partition_flash=0"
  echo "recovery_flash=0"
  echo "userdata_metadata_touch=0"
  echo "set_active_a_attempted=1"
  echo "basic_boot_check=${boot_check}"
  echo "next_gate=complete_setup_then_run_setupwizard_display_refresh_and_m9490_vendor_runtime_gates"
  echo "host_end_iso=$(date -Iseconds)"
} >"${output_dir}/summary.env"

cat "${output_dir}/summary.env"
if [[ "${status}" != "pass" ]]; then
  exit 11
fi
