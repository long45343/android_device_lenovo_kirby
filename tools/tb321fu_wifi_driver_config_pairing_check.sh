#!/usr/bin/env bash
set -euo pipefail

serial="HA2C5K1V"
output_dir=""

row_driver_sha256="a7310da5a06bc37717e6987121f92f755fbf1c81d306f5d021f362c52ad7d286"
zux_driver_sha256="4e77264279c5f5d0be37a95c8c88b220cb5be3334b12789e7998de00ec609bec"
row_config_sha256="b277f3ee25c68d0f647ae0a4a68b462dcfacf8d7ad51d5ff7275cc09819c4a54"
zux_config_sha256="a8be9672f94d073911db328561dc2c6e42c8714478ee25a7b11785ca8a02478a"

usage() {
  cat <<'EOF'
Usage: tb321fu_wifi_driver_config_pairing_check.sh [options]

Read-only, fail-closed runtime check for the qca_cld3/WCNSS configuration
pairing used by TB321FU. Root adbd is required because the firmware copy is
not readable from the SELinux shell domain.

Options:
  --serial SERIAL      ADB serial. Default: HA2C5K1V.
  --output-dir DIR     Artifact directory. Default: timestamped directory.
  -h, --help           Show this help.
EOF
}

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

if [[ -z "$output_dir" ]]; then
  output_dir="/mnt/ssd2/tb321fu_image_backups/wifi_driver_config_pairing_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$output_dir"

adb_cmd=(adb -s "$serial")
etc_cfg="/vendor/etc/wifi/kiwi_v2/WCNSS_qcom_cfg.ini"
firmware_cfg="/vendor/firmware/wlan/qca_cld/kiwi_v2/WCNSS_qcom_cfg.ini"
driver_module="/vendor_dlkm/lib/modules/qca_cld3_kiwi_v2.ko"

run_device() {
  local name="$1"
  shift
  "${adb_cmd[@]}" shell "$@" >"$output_dir/$name" 2>&1 || true
}

cfg_value() {
  local key="$1" file="$2"
  awk -F= -v key="$key" '
    $1 == key {
      sub(/\r$/, "", $2)
      print $2
      found = 1
      exit
    }
    END {
      if (!found) print "unset"
    }
  ' "$file"
}

"${adb_cmd[@]}" wait-for-device

run_device device_state.txt '
printf "uid=%s\n" "$(id -u)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "slot_suffix=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "kernel_release=%s\n" "$(uname -r)"
printf "wifi_status_begin\n"
cmd wifi status 2>/dev/null | head -80
printf "wifi_status_end\n"
'
run_device driver_module_sha256.txt "sha256sum '$driver_module'"
run_device driver_modinfo.txt "modinfo qca_cld3_kiwi_v2"
run_device wifi_versions.txt \
  'dumpsys wifi | grep -E "FW Version is:|Driver Version is:|current SW build:" | tail -20'
run_device config_sha256.txt "sha256sum '$etc_cfg' '$firmware_cfg'"
run_device config_etc.txt \
  "grep -E 'gStaKeepAlivePeriod|gBpfFilterEnable|gActiveUcBpfMode|gActiveMcBcBpfMode' '$etc_cfg'"
run_device config_firmware.txt \
  "grep -E 'gStaKeepAlivePeriod|gBpfFilterEnable|gActiveUcBpfMode|gActiveMcBcBpfMode' '$firmware_cfg'"

driver_sha256="$(awk 'NR == 1 { print $1 }' "$output_dir/driver_module_sha256.txt")"
driver_version="$(
  sed -n 's/^Driver Version is:[[:space:]]*//p' "$output_dir/wifi_versions.txt" | head -n 1
)"
etc_sha256="$(awk -v path="$etc_cfg" '$2 == path { print $1; exit }' "$output_dir/config_sha256.txt")"
firmware_sha256="$(
  awk -v path="$firmware_cfg" '$2 == path { print $1; exit }' "$output_dir/config_sha256.txt"
)"

etc_bpf_enable="$(cfg_value gBpfFilterEnable "$output_dir/config_etc.txt")"
etc_active_uc="$(cfg_value gActiveUcBpfMode "$output_dir/config_etc.txt")"
etc_active_mcbc="$(cfg_value gActiveMcBcBpfMode "$output_dir/config_etc.txt")"
etc_keepalive="$(cfg_value gStaKeepAlivePeriod "$output_dir/config_etc.txt")"
firmware_bpf_enable="$(cfg_value gBpfFilterEnable "$output_dir/config_firmware.txt")"
firmware_active_uc="$(cfg_value gActiveUcBpfMode "$output_dir/config_firmware.txt")"
firmware_active_mcbc="$(cfg_value gActiveMcBcBpfMode "$output_dir/config_firmware.txt")"
firmware_keepalive="$(cfg_value gStaKeepAlivePeriod "$output_dir/config_firmware.txt")"

driver_generation="unknown"
expected_driver_version="unknown"
expected_bpf_contract="unknown"
expected_config_sha256="unknown"
case "$driver_sha256" in
  "$row_driver_sha256")
    driver_generation="zui_16_1_11_187_qca_cld3_5_2_1_90"
    expected_driver_version="5.2.1.90"
    expected_bpf_contract="disabled_unset_zui_stock_exact"
    expected_config_sha256="$row_config_sha256"
    ;;
  "$zux_driver_sha256")
    driver_generation="zux_1_5_10_106_qca_cld3_5_2_1_93c"
    expected_driver_version="5.2.1.93C"
    expected_bpf_contract="enabled_1_uc_2_mcbc_1"
    expected_config_sha256="$zux_config_sha256"
    ;;
esac

failures=()
warnings=()

device_uid="$(awk -F= '$1 == "uid" { print $2; exit }' "$output_dir/device_state.txt")"
if [[ "$device_uid" != "0" ]]; then
  failures+=("adb_root_required_to_read_firmware_config")
fi
if [[ "$(awk -F= '$1 == "boot_completed" { print $2; exit }' "$output_dir/device_state.txt")" != "1" ]]; then
  failures+=("boot_not_completed")
fi
if [[ "$(awk -F= '$1 == "slot_suffix" { print $2; exit }' "$output_dir/device_state.txt")" != "_a" ]]; then
  failures+=("slot_a_not_active")
fi
if [[ "$driver_generation" == "unknown" ]]; then
  failures+=("unknown_qca_cld3_module_hash")
fi
if [[ -z "$etc_sha256" || -z "$firmware_sha256" || "$etc_sha256" != "$firmware_sha256" ]]; then
  failures+=("wcnss_config_copies_differ")
fi
if [[ "$expected_config_sha256" != "unknown" &&
      ( "$etc_sha256" != "$expected_config_sha256" ||
        "$firmware_sha256" != "$expected_config_sha256" ) ]]; then
  failures+=("wcnss_config_not_exact_stock_pair")
fi
if [[ -n "$expected_driver_version" && "$expected_driver_version" != "unknown" &&
      "$driver_version" != "$expected_driver_version" ]]; then
  failures+=("driver_version_does_not_match_module_hash")
fi

if [[ "$expected_bpf_contract" == "disabled_unset_zui_stock_exact" ]]; then
  for value in \
    "$etc_bpf_enable" "$etc_active_uc" "$etc_active_mcbc" \
    "$etc_keepalive" "$firmware_bpf_enable" "$firmware_active_uc" \
    "$firmware_active_mcbc" "$firmware_keepalive"; do
    if [[ "$value" != "unset" ]]; then
      failures+=("zui_stock_pair_has_unexpected_filter_or_keepalive_override")
      break
    fi
  done
elif [[ "$expected_bpf_contract" == "enabled_1_uc_2_mcbc_1" ]]; then
  if [[ "$etc_bpf_enable" != "1" || "$etc_active_uc" != "2" ||
        "$etc_active_mcbc" != "1" || "$firmware_bpf_enable" != "1" ||
        "$firmware_active_uc" != "2" || "$firmware_active_mcbc" != "1" ]]; then
    failures+=("required_wifi_bpf_modes_missing")
  fi
fi

classification="wifi_driver_config_pairing_pass"
if (( ${#failures[@]} > 0 )); then
  classification="wifi_driver_config_pairing_fail"
fi

{
  printf 'classification=%s\n' "$classification"
  printf 'serial=%s\n' "$serial"
  printf 'device_uid=%s\n' "$device_uid"
  printf 'driver_sha256=%s\n' "$driver_sha256"
  printf 'driver_generation=%s\n' "$driver_generation"
  printf 'driver_version=%s\n' "$driver_version"
  printf 'expected_driver_version=%s\n' "$expected_driver_version"
  printf 'expected_bpf_contract=%s\n' "$expected_bpf_contract"
  printf 'expected_config_sha256=%s\n' "$expected_config_sha256"
  printf 'etc_config_sha256=%s\n' "$etc_sha256"
  printf 'firmware_config_sha256=%s\n' "$firmware_sha256"
  printf 'etc_gStaKeepAlivePeriod=%s\n' "$etc_keepalive"
  printf 'etc_gBpfFilterEnable=%s\n' "$etc_bpf_enable"
  printf 'etc_gActiveUcBpfMode=%s\n' "$etc_active_uc"
  printf 'etc_gActiveMcBcBpfMode=%s\n' "$etc_active_mcbc"
  printf 'firmware_gStaKeepAlivePeriod=%s\n' "$firmware_keepalive"
  printf 'firmware_gBpfFilterEnable=%s\n' "$firmware_bpf_enable"
  printf 'firmware_gActiveUcBpfMode=%s\n' "$firmware_active_uc"
  printf 'firmware_gActiveMcBcBpfMode=%s\n' "$firmware_active_mcbc"
  printf 'fail_count=%d\n' "${#failures[@]}"
  printf 'warning_count=%d\n' "${#warnings[@]}"
  printf 'fail_reasons=%s\n' "$(IFS=,; echo "${failures[*]:-none}")"
  printf 'warning_reasons=%s\n' "$(IFS=,; echo "${warnings[*]:-none}")"
} >"$output_dir/summary.env"

cat "$output_dir/summary.env"
if (( ${#failures[@]} > 0 )); then
  exit 10
fi
