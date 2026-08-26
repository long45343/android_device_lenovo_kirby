#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_component_validation_preflight_check.sh --artifact-dir DIR [options]

Options:
  --artifact-dir DIR           Exact preflight artifact directory
  --serial SERIAL              Expected serial. Default: HA2C5K1V
  --kernel-release RELEASE     Expected kernel. Default: 6.1.112
  --expected-slot a|b          Expected active slot. Default: a
  --expected-build-type TYPE   Expected build type: user|userdebug. Default: userdebug
  --expected-debuggable 0|1    Expected ro.debuggable. Default: 1
  --expected-product-device V  Expected app-facing device. Default: TB321FU
  -h, --help                   Show this help
USAGE
}

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
preflight_script="${script_dir}/tb321fu_component_validation_preflight.sh"
artifact_dir=""
serial="HA2C5K1V"
kernel_release="6.1.112"
expected_slot="a"
expected_build_type="userdebug"
expected_debuggable="1"
expected_product_device="TB321FU"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --serial)
      serial="${2:?missing value for --serial}"
      shift 2
      ;;
    --kernel-release)
      kernel_release="${2:?missing value for --kernel-release}"
      shift 2
      ;;
    --expected-slot)
      expected_slot="${2:?missing value for --expected-slot}"
      shift 2
      ;;
    --expected-build-type)
      expected_build_type="${2:?missing value for --expected-build-type}"
      shift 2
      ;;
    --expected-debuggable)
      expected_debuggable="${2:?missing value for --expected-debuggable}"
      shift 2
      ;;
    --expected-product-device)
      expected_product_device="${2:?missing value for --expected-product-device}"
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
if [[ "${expected_debuggable}" != 0 && "${expected_debuggable}" != 1 ]]; then
  echo "ERROR: --expected-debuggable must be 0 or 1" >&2
  exit 2
fi
if [[ "${expected_slot}" != a && "${expected_slot}" != b ]]; then
  echo "ERROR: --expected-slot must be a or b" >&2
  exit 2
fi
if [[ "${expected_build_type}" != user && "${expected_build_type}" != userdebug ]]; then
  echo "ERROR: --expected-build-type must be user or userdebug" >&2
  exit 2
fi

failures=()

fail() {
  failures+=("$1")
}

require_file() {
  local file="$1"
  [[ -f "${file}" ]] || fail "missing_file:$(basename "${file}")"
}

value() {
  local file="$1" key="$2"
  sed -n "s/^${key}=//p" "${file}" 2>/dev/null | head -n 1
}

require_value() {
  local file="$1" key="$2" expected="$3" label="$4" actual
  actual="$(value "${file}" "${key}")"
  [[ "${actual}" == "${expected}" ]] || fail "${label}:${actual:-missing}"
}

for name in \
  adb_state.txt \
  runtime_state.txt \
  runtime_state_end.txt \
  collection_window.env \
  logcat_collection_status.env \
  safe_path_assertions.txt \
  strict_crash_anr_filter.txt \
  source_contract_sha256.env; do
  require_file "${artifact_dir}/${name}"
done

start_state="${artifact_dir}/runtime_state.txt"
end_state="${artifact_dir}/runtime_state_end.txt"

if [[ -f "${artifact_dir}/adb_state.txt" ]]; then
  [[ "$(tr -d '\r\n' <"${artifact_dir}/adb_state.txt")" == "device" ]] || fail "adb_state_not_device"
fi

for state in "${start_state}" "${end_state}"; do
  if [[ -f "${state}" ]]; then
    label="$(basename "${state}")"
    require_value "${state}" serial "${serial}" "${label}_serial"
    require_value "${state}" product_device "${expected_product_device}" "${label}_product_device"
    require_value "${state}" slot "_${expected_slot}" "${label}_slot"
    require_value "${state}" kernel_release "${kernel_release}" "${label}_kernel"
    require_value "${state}" shell_uid 2000 "${label}_shell_uid"
    require_value "${state}" selinux Enforcing "${label}_selinux"
    require_value "${state}" boot_completed 1 "${label}_boot_completed"
    require_value "${state}" build_type "${expected_build_type}" "${label}_build_type"
    require_value "${state}" build_tags release-keys "${label}_build_tags"
    require_value "${state}" debuggable "${expected_debuggable}" "${label}_debuggable"
    boot_id="$(value "${state}" boot_id)"
    [[ "${boot_id}" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || fail "${label}_boot_id_invalid"
  fi
done

if [[ -f "${start_state}" && -f "${end_state}" ]]; then
  [[ "$(value "${start_state}" boot_id)" == "$(value "${end_state}" boot_id)" ]] || fail "boot_id_continuity_failed"
  start_ss="$(value "${start_state}" system_server_start_count)"
  end_ss="$(value "${end_state}" system_server_start_count)"
  [[ -n "${start_ss}" && "${start_ss}" == "${end_ss}" ]] || fail "system_server_start_count_continuity_failed"
fi

if [[ -f "${artifact_dir}/collection_window.env" ]]; then
  start_epoch="$(value "${artifact_dir}/collection_window.env" start_epoch)"
  end_epoch="$(value "${artifact_dir}/collection_window.env" end_epoch)"
  [[ "${start_epoch}" =~ ^[0-9]+$ ]] || fail "start_epoch_invalid"
  [[ "${end_epoch}" =~ ^[0-9]+$ ]] || fail "end_epoch_invalid"
  if [[ "${start_epoch}" =~ ^[0-9]+$ && "${end_epoch}" =~ ^[0-9]+$ ]]; then
    (( end_epoch >= start_epoch )) || fail "collection_window_reversed"
  fi
fi

if [[ -f "${artifact_dir}/safe_path_assertions.txt" ]]; then
  require_value "${artifact_dir}/safe_path_assertions.txt" slot_b_recovery_should_remain_untouched yes safe_path_slot_b
  require_value "${artifact_dir}/safe_path_assertions.txt" no_userdata_metadata_change yes safe_path_userdata
  require_value "${artifact_dir}/safe_path_assertions.txt" no_flash_in_validation_preflight yes safe_path_no_flash
fi

if [[ -s "${artifact_dir}/strict_crash_anr_filter.txt" ]]; then
  fail "strict_crash_anr_filter_nonempty"
fi

if [[ -f "${artifact_dir}/logcat_collection_status.env" ]]; then
  require_value "${artifact_dir}/logcat_collection_status.env" logcat_return 0 logcat_collection
  filter_return="$(value "${artifact_dir}/logcat_collection_status.env" filter_return)"
  [[ "${filter_return}" == 0 || "${filter_return}" == 1 ]] || fail "strict_filter_execution:${filter_return:-missing}"
fi

if [[ -f "${artifact_dir}/source_contract_sha256.env" ]]; then
  require_value "${artifact_dir}/source_contract_sha256.env" source_contract_schema \
    tb321fu_component_validation_preflight_source_v1 source_contract_schema
  expected_hash="$(sha256sum "${preflight_script}" | awk '{print $1}')"
  require_value "${artifact_dir}/source_contract_sha256.env" preflight_sha256 \
    "${expected_hash}" source_contract_preflight_sha256
fi

if ((${#failures[@]} == 0)); then
  result=pass
else
  result=fail
fi

cat <<EOF
schema=tb321fu_component_validation_preflight_check_v1
artifact_dir=${artifact_dir}
expected_serial=${serial}
expected_kernel_release=${kernel_release}
expected_slot=${expected_slot}
expected_build_type=${expected_build_type}
expected_debuggable=${expected_debuggable}
result=${result}
failure_count=${#failures[@]}
EOF

for failure in "${failures[@]}"; do
  printf 'failure=%s\n' "${failure}"
done

[[ "${result}" == pass ]] || exit 10
