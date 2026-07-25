#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
output_dir=""
adb_root=0
restore_unroot=1
install_apk=""

usage() {
  cat <<'EOF'
Usage:
  tb321fu_m9490_vendor_runtime_gate.sh --output-dir DIR [options]

Options:
  --serial SERIAL       ADB serial. Default: HA2C5K1V or TB321FU_SERIAL.
  --output-dir DIR      Artifact directory. Default: timestamped dir.
  --adb-root            Temporarily restart adbd as root for current-boot dmesg
                        and SELinux AVC proof.
  --no-restore-unroot   Leave adbd in its post-collection root state.
  --install-apk APK     Optional package-install write-path test. If omitted,
                        the helper verifies /data/app state but does not mutate
                        package state.
  -h, --help            Show this help.

Runtime gate for the M9.490 vendor-side hardening payload:
  - DATA-APP-DIR-001: /data/app* directory recreation and labels;
  - SELINUX-VENDOR-MODPROBE-001: vendor_modprobe sys_nice AVC absence;
  - Wi-Fi/module sanity after the M9.490 vendor flash.

The helper does not reboot, flash, sideload, change slots, write settings,
write sysfs, clear logs, launch apps, or tap UI. It requests adb root only when
--adb-root is explicitly supplied, and restores non-root by default.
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
    --adb-root)
      adb_root=1
      shift
      ;;
    --no-restore-unroot)
      restore_unroot=0
      shift
      ;;
    --install-apk)
      install_apk="${2:?missing value for --install-apk}"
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

if [[ -z "${output_dir}" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/m9494_m9490_vendor_runtime_gate_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${output_dir}"

if [[ -n "${install_apk}" && ! -f "${install_apk}" ]]; then
  echo "--install-apk does not exist: ${install_apk}" >&2
  exit 2
fi

adb_cmd=(adb -s "${serial}")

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

run_shell() {
  local name="$1"
  shift
  "${adb_cmd[@]}" shell "$@" >"${output_dir}/${name}" 2>&1 || true
}

join_by() {
  local separator="$1"
  shift || true
  local IFS="${separator}"
  echo "$*"
}

write_not_ready() {
  local state="$1"
  {
    echo "status=not_ready"
    echo "classification=m9490_vendor_runtime_gate_not_ready"
    echo "reason=adb_state_not_device"
    echo "serial=${serial}"
    echo "adb_state=${state:-missing}"
    echo "adb_root_requested=${adb_root}"
    echo "install_apk_requested=$([[ -n "${install_apk}" ]] && echo 1 || echo 0)"
  } >"${output_dir}/summary.env"
}

state="$("${adb_cmd[@]}" get-state 2>/dev/null || true)"
if [[ "${state}" != "device" ]]; then
  write_not_ready "${state}"
  cat "${output_dir}/summary.env"
  exit 10
fi

run_host host_date_start.txt date -Iseconds
run_adb adb_devices.txt devices -l
run_adb wait_for_device.txt wait-for-device

initial_root="$( "${adb_cmd[@]}" shell getprop service.adb.root 2>/dev/null | tr -d '\r\n' || true )"
root_attempted=0
if (( adb_root )); then
  root_attempted=1
  run_adb adb_root.txt root
  run_adb wait_after_root.txt wait-for-device
fi

run_shell runtime_state.env '
printf "uid_line=%s\n" "$(id)"
printf "uid=%s\n" "$(id -u)"
printf "service_adb_root=%s\n" "$(getprop service.adb.root)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot_suffix=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "lineage_version=%s\n" "$(getprop ro.lineage.version)"
printf "model=%s\n" "$(getprop ro.product.model)"
printf "device=%s\n" "$(getprop ro.product.device)"
printf "boot_id=%s\n" "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
printf "uptime_seconds=%s\n" "$(cut -d" " -f1 /proc/uptime 2>/dev/null)"
'

run_shell data_app_state.txt '
for d in /data/app-private /data/app-ephemeral /data/app-asec /data/app-lib /data/app /data/app-metadata; do
  echo "### ${d}"
  if [ -d "${d}" ]; then
    echo "exists=yes"
    ls -ldZ "${d}" 2>&1 || true
    stat -c "mode=%a uid=%u gid=%g type=%F" "${d}" 2>/dev/null || toybox stat -c "mode=%a uid=%u gid=%g type=%F" "${d}" 2>/dev/null || true
  else
    echo "exists=no"
    ls -ldZ "${d}" 2>&1 || true
  fi
done
'

run_shell package_installer_state.txt '
for p in com.google.android.packageinstaller com.android.packageinstaller com.android.vending; do
  echo "### ${p}"
  pm path "${p}" 2>&1 | head -5 || true
done
'

run_shell wifi_module_state.txt '
printf "wifi_status_begin\n"
cmd wifi status 2>&1 || true
printf "wifi_status_end\n"
printf "dev_wlan="
if [ -e /dev/wlan ]; then ls -lZ /dev/wlan 2>&1; else echo missing; fi
printf "sys_kernel_cnss="
if [ -e /sys/kernel/cnss ]; then ls -ldZ /sys/kernel/cnss 2>&1; else echo missing; fi
printf "module_cnss2="
if [ -e /sys/module/cnss2 ]; then echo present; else echo missing; fi
printf "module_qca_cld3_kiwi_v2="
if [ -e /sys/module/qca_cld3_kiwi_v2 ]; then echo present; else echo missing; fi
lsmod 2>/dev/null | grep -Ei "cnss2|qca_cld|kiwi|wlan|mhi" || true
'

run_shell vendor_modprobe_logcat.txt '
logcat -b all -d -v threadtime 2>/dev/null \
  | grep -Ei "vendor_modprobe|modprobe|sys_nice|avc:.*vendor_modprobe|qca_cld3_kiwi_v2|cnss2|Failed to load WiFi|symbol.*mismatch|Unknown symbol" \
  | tail -600 || true
'

uid="$(awk -F= '$1 == "uid" {print $2; exit}' "${output_dir}/runtime_state.env" 2>/dev/null || true)"
if [[ "${uid}" == "0" ]]; then
  run_shell dmesg_vendor_modprobe_wifi.txt \
    'dmesg | grep -Ei "vendor_modprobe|modprobe|sys_nice|avc:.*vendor_modprobe|qca_cld3_kiwi_v2|cnss2|Failed to load WiFi|symbol.*mismatch|Unknown symbol|/dev/wlan|cnss" | tail -600'
  run_shell dmesg_avc_summary.txt \
    'dmesg | grep -Ei "avc:.*(vendor_modprobe|modprobe|sys_nice)" | tail -300'
else
  {
    echo "skipped=nonroot"
    echo "reason=run_with_--adb-root_for_strict_vendor_modprobe_avc_proof"
  } >"${output_dir}/dmesg_vendor_modprobe_wifi.txt"
  cp "${output_dir}/dmesg_vendor_modprobe_wifi.txt" "${output_dir}/dmesg_avc_summary.txt"
fi

install_result="not_requested"
if [[ -n "${install_apk}" ]]; then
  install_result="fail"
  run_host install_apk_sha256.txt sha256sum "${install_apk}"
  "${adb_cmd[@]}" install -r "${install_apk}" >"${output_dir}/install_apk.txt" 2>&1 || true
  if rg -q '^Success$|Success' "${output_dir}/install_apk.txt"; then
    install_result="pass"
  fi
else
  echo "not_requested=provide --install-apk to validate PackageInstaller write path" >"${output_dir}/install_apk.txt"
fi

if (( adb_root && restore_unroot )); then
  run_adb adb_unroot.txt unroot
  run_adb wait_after_unroot.txt wait-for-device
fi
final_root="$( "${adb_cmd[@]}" shell getprop service.adb.root 2>/dev/null | tr -d '\r\n' || true )"
printf 'initial_service_adb_root=%s\nfinal_service_adb_root=%s\n' "${initial_root}" "${final_root}" >"${output_dir}/adb_root_state.env"

boot_completed="$(awk -F= '$1 == "boot_completed" {print $2; exit}' "${output_dir}/runtime_state.env" 2>/dev/null || true)"
slot_suffix="$(awk -F= '$1 == "slot_suffix" {print $2; exit}' "${output_dir}/runtime_state.env" 2>/dev/null || true)"
failures=()
warnings=()

if [[ "${boot_completed}" != "1" ]]; then
  failures+=("boot_not_completed")
fi
if [[ "${slot_suffix}" != "_a" ]]; then
  failures+=("slot_not_a_actual_${slot_suffix:-missing}")
fi

if [[ "${uid}" == "0" ]]; then
  for d in /data/app-private /data/app-ephemeral /data/app-asec /data/app-lib /data/app /data/app-metadata; do
    if ! awk -v target="### ${d}" '
        $0 == target { in_section = 1; next }
        /^### / && in_section { exit }
        in_section && $0 == "exists=yes" { found = 1; exit }
        END { exit found ? 0 : 1 }
      ' "${output_dir}/data_app_state.txt"; then
      failures+=("$(basename "${d}" | tr '-' '_')_missing")
    fi
  done
else
  warnings+=("full_data_app_dir_check_requires_adb_root")
  if ! awk '
      $0 == "### /data/app" { in_section = 1; next }
      /^### / && in_section { exit }
      in_section && $0 == "exists=yes" { found = 1; exit }
      END { exit found ? 0 : 1 }
    ' "${output_dir}/data_app_state.txt"; then
    failures+=("app_missing")
  fi
fi

if ! rg -A4 '^### /data/app$' "${output_dir}/data_app_state.txt" | rg -q 'u:object_r:apk_data_file:s0'; then
  failures+=("data_app_label_not_apk_data_file")
fi

if [[ "${install_result}" == "fail" ]]; then
  failures+=("install_apk_failed")
elif [[ "${install_result}" == "not_requested" ]]; then
  warnings+=("install_apk_not_requested_data_app_write_path_not_closed")
fi

if [[ "${uid}" != "0" ]]; then
  failures+=("root_dmesg_not_collected_for_vendor_modprobe_avc_proof")
fi

if rg -qi 'avc:.*vendor_modprobe.*sys_nice|vendor_modprobe.*avc:.*sys_nice|vendor_modprobe.*denied.*sys_nice' \
    "${output_dir}/vendor_modprobe_logcat.txt" "${output_dir}/dmesg_avc_summary.txt"; then
  failures+=("vendor_modprobe_sys_nice_avc_present")
fi

if rg -qi 'Failed to load WiFi|Unknown symbol|symbol.*mismatch' \
    "${output_dir}/wifi_module_state.txt" "${output_dir}/vendor_modprobe_logcat.txt" "${output_dir}/dmesg_vendor_modprobe_wifi.txt"; then
  failures+=("wifi_module_load_error_signal_present")
fi

if ! rg -q 'module_cnss2=present' "${output_dir}/wifi_module_state.txt"; then
  failures+=("cnss2_module_missing")
fi
if ! rg -q 'module_qca_cld3_kiwi_v2=present' "${output_dir}/wifi_module_state.txt"; then
  failures+=("qca_cld3_kiwi_v2_module_missing")
fi
if ! rg -q 'dev_wlan=.*u:object_r:' "${output_dir}/wifi_module_state.txt"; then
  failures+=("dev_wlan_missing")
fi

fail_count="${#failures[@]}"
warning_count="${#warnings[@]}"
status="pass"
classification="m9490_vendor_runtime_gate_pass"
if (( fail_count > 0 )); then
  status="fail"
  classification="m9490_vendor_runtime_gate_fail"
fi

fail_reasons="none"
warning_reasons="none"
if (( fail_count > 0 )); then
  fail_reasons="$(join_by , "${failures[@]}")"
fi
if (( warning_count > 0 )); then
  warning_reasons="$(join_by , "${warnings[@]}")"
fi

{
  echo "status=${status}"
  echo "classification=${classification}"
  echo "serial=${serial}"
  echo "adb_state=device"
  echo "boot_completed=${boot_completed}"
  echo "slot_suffix=${slot_suffix}"
  echo "adb_root_requested=${adb_root}"
  echo "root_attempted=${root_attempted}"
  echo "restore_unroot=${restore_unroot}"
  echo "initial_service_adb_root=${initial_root}"
  echo "final_service_adb_root=${final_root}"
  echo "install_apk_requested=$([[ -n "${install_apk}" ]] && echo 1 || echo 0)"
  echo "install_apk_result=${install_result}"
  echo "data_app_dir_check=see_data_app_state_txt"
  echo "vendor_modprobe_avc_check=see_dmesg_avc_summary_txt"
  echo "wifi_module_check=see_wifi_module_state_txt"
  echo "device_mutation=optional_adb_root_and_optional_install_apk_only"
  echo "fail_count=${fail_count}"
  echo "warning_count=${warning_count}"
  echo "fail_reasons=${fail_reasons}"
  echo "warning_reasons=${warning_reasons}"
  echo "host_end_iso=$(date -Iseconds)"
} >"${output_dir}/summary.env"

cat "${output_dir}/summary.env"

if (( fail_count > 0 )); then
  exit 11
fi
