#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_camera_log_mask_normalize.sh [options]

Options:
  --serial SERIAL       Device serial. Default: HA2C5K1V
  --artifact-dir DIR    New exact evidence directory. Required.
  -h, --help            Show this help.

This lane does not open a camera. It temporarily restarts adbd as root, writes
only the six stale camera log masks, returns adbd to non-root, reboots once,
and accepts only post-reboot non-root evidence.
USAGE
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
checkout_root="$(cd "${script_dir}/../../../.." && pwd)"
checker="${script_dir}/tb321fu_camera_log_mask_check.py"
source_override="${checkout_root}/vendor/lenovo/kirby/proprietary/vendor/etc/camera/camxoverridesettings.txt"
stock_override="${checkout_root}/stock_rom/unpacked_20260706_ROW_ZUI_16.1.10.147/tree_vendor/etc/camera/camxoverridesettings.txt"

serial="HA2C5K1V"
artifact_dir=""
noisy_props=(
  persist.vendor.camera.logInfoMask
  persist.vendor.camera.logConfigMask
  persist.vendor.camera.logVerboseMask
  persist.vendor.camera.chiLogInfoMask
  persist.vendor.camera.chiLogConfigMask
  persist.vendor.camera.chiLogVerboseMask
)

while [[ $# -gt 0 ]]; do
  case "$1" in
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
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

if [[ -z "${artifact_dir}" ]]; then
  echo "ERROR: --artifact-dir is required" >&2
  exit 2
fi
if [[ -e "${artifact_dir}" ]]; then
  echo "ERROR: artifact directory already exists: ${artifact_dir}" >&2
  exit 2
fi
for path in "${checker}" "${source_override}" "${stock_override}"; do
  if [[ ! -f "${path}" ]]; then
    echo "ERROR: required file missing: ${path}" >&2
    exit 2
  fi
done

mkdir -p "$(dirname "${artifact_dir}")"
mkdir "${artifact_dir}"
artifact_dir="$(cd "${artifact_dir}" && pwd)"
exec > >(tee -a "${artifact_dir}/operator_log.txt") 2>&1

cleanup_needed=no
cleanup() {
  local rc=$?
  trap - EXIT
  if [[ ${rc} -ne 0 && "${cleanup_needed}" == yes ]]; then
    echo "FAILURE_CLEANUP: forcing adbd non-root and rebooting without camera activity"
    adb -s "${serial}" unroot >"${artifact_dir}/failure_cleanup_unroot.txt" 2>&1 || true
    for _ in $(seq 1 30); do
      if [[ "$(adb -s "${serial}" get-state 2>/dev/null || true)" == device ]]; then
        break
      fi
      sleep 1
    done
    adb -s "${serial}" reboot >"${artifact_dir}/failure_cleanup_reboot.txt" 2>&1 || true
  fi
  exit "${rc}"
}
trap cleanup EXIT

wait_for_device_state() {
  local limit="${1:-120}"
  local state=""
  for _ in $(seq 1 "${limit}"); do
    state="$(adb -s "${serial}" get-state 2>/dev/null || true)"
    if [[ "${state}" == device ]]; then
      return 0
    fi
    sleep 1
  done
  echo "ERROR: scoped ADB did not reach device state" >&2
  return 1
}

wait_for_uid() {
  local expected_uid="$1"
  local limit="${2:-30}"
  local uid=""
  for _ in $(seq 1 "${limit}"); do
    uid="$(adb -s "${serial}" shell id -u 2>/dev/null | tr -d '\r' || true)"
    if [[ "${uid}" == "${expected_uid}" ]]; then
      return 0
    fi
    sleep 1
  done
  echo "ERROR: scoped ADB UID is ${uid:-missing}, expected ${expected_uid}" >&2
  return 1
}

config_value() {
  local path="$1"
  local key="$2"
  awk -F= -v key="${key}" '$1 == key { print $2; count++ } END { if (count != 1) exit 1 }' "${path}"
}

echo "TB321FU camera log-mask normalization"
echo "serial=${serial}"
echo "artifact_dir=${artifact_dir}"
echo "camera_open_allowed=false"
echo "camera_trigger_allowed=false"

source_contract_dir="${artifact_dir}/source_contract"
mkdir "${source_contract_dir}"
cp -p -- "${BASH_SOURCE[0]}" "${checker}" "${source_contract_dir}/"
cp -p -- "${source_override}" "${source_contract_dir}/source_camxoverridesettings.txt"
cp -p -- "${stock_override}" "${source_contract_dir}/stock_camxoverridesettings.txt"
{
  echo "schema=tb321fu_camera_log_mask_normalize_source_v1"
  echo "normalizer=${BASH_SOURCE[0]}"
  echo "normalizer_sha256=$(sha256sum "${BASH_SOURCE[0]}" | awk '{print $1}')"
  echo "checker=${checker}"
  echo "checker_sha256=$(sha256sum "${checker}" | awk '{print $1}')"
  echo "source_override=${source_override}"
  echo "source_override_sha256=$(sha256sum "${source_override}" | awk '{print $1}')"
  echo "stock_override=${stock_override}"
  echo "stock_override_sha256=$(sha256sum "${stock_override}" | awk '{print $1}')"
  echo "setprop_count_limit=6"
  echo "camera_open_allowed=false"
  echo "camera_trigger_allowed=false"
} >"${artifact_dir}/source_contract.env"

for config in "${source_override}" "${stock_override}"; do
  for key in logInfoMask logConfigMask logVerboseMask; do
    value="$(config_value "${config}" "${key}")"
    if [[ "${value}" != 0x0 ]]; then
      echo "ERROR: ${config}:${key}=${value}, expected 0x0" >&2
      exit 10
    fi
  done
done

# CHI masks are runtime properties without matching keys in this stock override.
# Their stock-adjacent baseline is the same zero value proven in historical captures.
before_boot_id="$(adb -s "${serial}" shell cat /proc/sys/kernel/random/boot_id 2>/dev/null | tr -d '\r')"
if [[ -z "${before_boot_id}" ]]; then
  echo "ERROR: failed to read pre-normalization boot ID" >&2
  exit 10
fi

python3 "${checker}" \
  --serial "${serial}" \
  --artifact-dir "${artifact_dir}/before_debug_all" \
  --expected-mask-state debug-all \
  --expected-sigpipe default \
  --expected-boot-id "${before_boot_id}"

cleanup_needed=yes
adb -s "${serial}" root | tee "${artifact_dir}/adb_root.txt"
wait_for_device_state 30
wait_for_uid 0 30

{
  echo "setprop_count=6"
  for prop in "${noisy_props[@]}"; do
    echo "setprop ${prop} 0x0"
  done
} >"${artifact_dir}/setprop_contract.txt"

setprop_command=""
for prop in "${noisy_props[@]}"; do
  setprop_command+="setprop ${prop} 0x0; "
done
adb -s "${serial}" shell "${setprop_command}" >"${artifact_dir}/setprop_stdout.txt" 2>&1

root_readback="${artifact_dir}/root_readback.txt"
: >"${root_readback}"
for prop in "${noisy_props[@]}"; do
  value="$(adb -s "${serial}" shell getprop "${prop}" | tr -d '\r')"
  printf '%s=%s\n' "${prop}" "${value}" >>"${root_readback}"
  if [[ "${value}" != 0x0 ]]; then
    echo "ERROR: root readback ${prop}=${value}, expected 0x0" >&2
    exit 10
  fi
done
adb -s "${serial}" shell sync >"${artifact_dir}/root_sync.txt" 2>&1

adb -s "${serial}" unroot | tee "${artifact_dir}/adb_unroot.txt"
wait_for_device_state 30
wait_for_uid 2000 30

adb -s "${serial}" reboot | tee "${artifact_dir}/reboot.txt"
wait_for_device_state 180
for _ in $(seq 1 180); do
  boot_completed="$(adb -s "${serial}" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
  if [[ "${boot_completed}" == 1 ]]; then
    break
  fi
  sleep 1
done
if [[ "${boot_completed:-}" != 1 ]]; then
  echo "ERROR: post-normalization boot did not complete" >&2
  exit 10
fi
wait_for_uid 2000 30
cleanup_needed=no

after_boot_id="$(adb -s "${serial}" shell cat /proc/sys/kernel/random/boot_id | tr -d '\r')"
if [[ -z "${after_boot_id}" || "${after_boot_id}" == "${before_boot_id}" ]]; then
  echo "ERROR: post-normalization boot ID was not replaced" >&2
  exit 10
fi

python3 "${checker}" \
  --serial "${serial}" \
  --artifact-dir "${artifact_dir}/after_stock_nonroot" \
  --expected-mask-state stock \
  --expected-sigpipe default \
  --expected-boot-id "${after_boot_id}"

cat >"${artifact_dir}/summary.txt" <<EOF
schema=tb321fu_camera_log_mask_normalize_summary_v1
classification=pass
serial=${serial}
before_boot_id=${before_boot_id}
after_boot_id=${after_boot_id}
setprop_count=6
camera_open_count=0
camera_trigger_count=0
root_session_count=1
post_reboot_shell_uid=2000
post_reboot_mask_state=stock
post_reboot_sigpipe_state=default
EOF
cat "${artifact_dir}/summary.txt"
