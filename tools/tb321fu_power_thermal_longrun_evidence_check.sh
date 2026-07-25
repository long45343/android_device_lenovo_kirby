#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_power_thermal_longrun_evidence_check.sh --artifact-dir DIR [options]

Options:
  --expected-mode MODE       thermal or charging. Default: charging.
  --minimum-duration N       Minimum timeline and sample span. Default: 1800.
  --expected-serial SERIAL   Expected target serial. Default: HA2C5K1V.
  -h, --help                 Show this help.

Validate an existing compact power/thermal long-run artifact offline. This
helper never uses adb or fastboot and never modifies the artifact. A machine
pass does not fill or replace human charging, suspend/resume, or folio fields.
USAGE
}

artifact_dir=""
expected_mode="charging"
minimum_duration=1800
expected_serial="HA2C5K1V"

while (($#)); do
  case "$1" in
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --expected-mode)
      expected_mode="${2:?missing value for --expected-mode}"
      shift 2
      ;;
    --minimum-duration)
      minimum_duration="${2:?missing value for --minimum-duration}"
      shift 2
      ;;
    --expected-serial)
      expected_serial="${2:?missing value for --expected-serial}"
      shift 2
      ;;
    -h|--help|help)
      usage
      exit 0
      ;;
    *)
      echo "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "${artifact_dir}" || ! -d "${artifact_dir}" ]]; then
  echo "--artifact-dir must name an existing directory" >&2
  exit 2
fi
case "${expected_mode}" in
  thermal|charging) ;;
  *)
    echo "--expected-mode must be thermal or charging" >&2
    exit 2
    ;;
esac
if ! [[ "${minimum_duration}" =~ ^[1-9][0-9]*$ ]]; then
  echo "--minimum-duration must be a positive integer" >&2
  exit 2
fi

scenario_dir=""
for candidate in \
  "${artifact_dir}" \
  "${artifact_dir}/charging_watch" \
  "${artifact_dir}/thermal_watch"; do
  if [[ -f "${candidate}/summary.env" ]]; then
    scenario_dir="${candidate}"
    break
  fi
done
if [[ -z "${scenario_dir}" ]]; then
  echo "long-run summary.env not found under: ${artifact_dir}" >&2
  exit 2
fi

summary_file="${scenario_dir}/summary.env"
samples_file="${scenario_dir}/samples.tsv"
hash_file="${scenario_dir}/evidence_sha256.txt"
failure_reasons=()

kv_value() {
  local key="$1"
  sed -n "s/^${key}=//p" "${summary_file}" | tail -n 1
}

require_exact() {
  local key="$1"
  local expected="$2"
  local actual
  actual="$(kv_value "${key}")"
  if [[ "${actual}" != "${expected}" ]]; then
    failure_reasons+=("${key}_expected_${expected}_got_${actual:-missing}")
  fi
}

require_zero() {
  local key="$1"
  local actual
  actual="$(kv_value "${key}")"
  if [[ "${actual}" != "0" ]]; then
    failure_reasons+=("${key}_expected_0_got_${actual:-missing}")
  fi
}

require_integer_at_least() {
  local key="$1"
  local minimum="$2"
  local actual
  actual="$(kv_value "${key}")"
  if ! [[ "${actual}" =~ ^[0-9]+$ ]] || (( actual < minimum )); then
    failure_reasons+=("${key}_expected_at_least_${minimum}_got_${actual:-missing}")
  fi
}

require_integer_range() {
  local key="$1"
  local minimum="$2"
  local maximum="$3"
  local actual
  actual="$(kv_value "${key}")"
  if ! [[ "${actual}" =~ ^-?[0-9]+$ ]] || (( actual < minimum || actual > maximum )); then
    failure_reasons+=("${key}_expected_${minimum}_to_${maximum}_got_${actual:-missing}")
  fi
}

require_equal_keys() {
  local first_key="$1"
  local second_key="$2"
  local first second
  first="$(kv_value "${first_key}")"
  second="$(kv_value "${second_key}")"
  if [[ -z "${first}" || -z "${second}" || "${first}" == "missing" || "${second}" == "missing" || "${first}" != "${second}" ]]; then
    failure_reasons+=("${first_key}_to_${second_key}_continuity_failed")
  fi
}

require_exact classification power_thermal_longrun_pass
require_exact exit_code 0
require_exact serial "${expected_serial}"
require_exact mode "${expected_mode}"
require_exact failure_reasons none
require_exact device_operation read_only_adb
require_exact build none
require_exact flash none
require_exact reboot none
require_exact root_toggle none
require_exact logcat_clear none
require_exact input none
require_exact slot_b_recovery untouched

require_integer_at_least requested_duration_seconds "${minimum_duration}"
require_integer_at_least actual_duration_seconds "${minimum_duration}"
require_integer_at_least sample_span_seconds "${minimum_duration}"
require_integer_at_least successful_sample_count 2

for key in \
  adb_loss_sample_count \
  shell_uid_failure_count \
  boot_completed_failure_count \
  slot_failure_count \
  kernel_failure_count \
  boot_id_change_count \
  surfaceflinger_pid_change_count \
  composer_pid_change_count \
  system_server_pid_change_count \
  severe_thermal_sample_count \
  thermal_missing_sample_count \
  critical_battery_temp_sample_count \
  battery_level_failure_count \
  battery_health_failure_count \
  strict_failure_marker_count; do
  require_zero "${key}"
done

require_integer_range thermal_status_max 0 2
require_integer_range battery_temp_min_deci_c -500 499
require_integer_range battery_temp_max_deci_c -500 499
require_integer_range initial_battery_level 0 100
require_integer_range final_battery_level 0 100
require_equal_keys initial_boot_id final_boot_id
require_equal_keys initial_surfaceflinger_pid final_surfaceflinger_pid
require_equal_keys initial_composer_pid final_composer_pid
require_equal_keys initial_system_server_pid final_system_server_pid

if [[ "${expected_mode}" == "charging" ]]; then
  require_zero charging_power_source_failure_count
  require_zero charging_status_failure_count
  require_integer_at_least battery_delta_percent 0
fi

if [[ ! -s "${samples_file}" ]]; then
  failure_reasons+=(samples_tsv_missing_or_empty)
else
  sample_rows="$(awk 'END { print (NR > 0 ? NR - 1 : 0) }' "${samples_file}")"
  summary_samples="$(kv_value sample_count)"
  successful_samples="$(kv_value successful_sample_count)"
  malformed_rows="$(awk -F '\t' 'NF != 25 { count++ } END { print count+0 }' "${samples_file}")"
  if [[ "${sample_rows}" != "${summary_samples}" ]]; then
    failure_reasons+=(samples_tsv_row_count_mismatch)
  fi
  if [[ "${sample_rows}" != "${successful_samples}" ]]; then
    failure_reasons+=(samples_tsv_contains_unsuccessful_rows)
  fi
  if [[ "${malformed_rows}" != "0" ]]; then
    failure_reasons+=(samples_tsv_column_count_invalid)
  fi
fi

for required_file in \
  "${scenario_dir}/sample_raw.txt" \
  "${scenario_dir}/logcat_since_start.txt"; do
  if [[ ! -s "${required_file}" ]]; then
    failure_reasons+=("missing_or_empty_$(basename "${required_file}")")
  fi
done

for phase in start_full end_full; do
  phase_dir="${scenario_dir}/${phase}"
  if [[ ! -d "${phase_dir}" ]]; then
    failure_reasons+=("missing_${phase}")
    continue
  fi
  for required_name in \
    snapshot_adb_state.txt \
    snapshot_android_state.txt \
    snapshot_thermal.txt \
    snapshot_power_battery.txt; do
    if [[ ! -s "${phase_dir}/${required_name}" ]]; then
      failure_reasons+=("${phase}_${required_name}_missing_or_empty")
    fi
  done
  if [[ -s "${phase_dir}/snapshot_adb_state.txt" ]] &&
     ! grep -qx 'device' "${phase_dir}/snapshot_adb_state.txt"; then
    failure_reasons+=("${phase}_adb_state_not_device")
  fi
  if [[ -s "${phase_dir}/snapshot_android_state.txt" ]]; then
    grep -q '^boot_completed=1$' "${phase_dir}/snapshot_android_state.txt" ||
      failure_reasons+=("${phase}_boot_not_completed")
    grep -q '^slot=_a$' "${phase_dir}/snapshot_android_state.txt" ||
      failure_reasons+=("${phase}_slot_not_a")
  fi
done

hash_check_status="fail"
if [[ ! -s "${hash_file}" ]]; then
  failure_reasons+=(evidence_hash_manifest_missing_or_empty)
else
  if (cd "${scenario_dir}" && sha256sum -c "$(basename "${hash_file}")" >/dev/null 2>&1); then
    hash_check_status="pass"
  else
    failure_reasons+=(evidence_hash_check_failed)
  fi
fi

classification="power_thermal_longrun_evidence_check_pass"
exit_code=0
if ((${#failure_reasons[@]})); then
  classification="power_thermal_longrun_evidence_check_fail"
  exit_code=10
fi
failure_reason_csv="none"
if ((${#failure_reasons[@]})); then
  failure_reason_csv="$(IFS=,; printf '%s' "${failure_reasons[*]}")"
fi

cat <<EOF
classification=${classification}
exit_code=${exit_code}
artifact_dir=${artifact_dir}
scenario_dir=${scenario_dir}
summary_file=${summary_file}
expected_mode=${expected_mode}
minimum_duration=${minimum_duration}
expected_serial=${expected_serial}
requested_duration_seconds=$(kv_value requested_duration_seconds)
actual_duration_seconds=$(kv_value actual_duration_seconds)
sample_span_seconds=$(kv_value sample_span_seconds)
successful_sample_count=$(kv_value successful_sample_count)
thermal_status_max=$(kv_value thermal_status_max)
battery_temp_min_deci_c=$(kv_value battery_temp_min_deci_c)
battery_temp_max_deci_c=$(kv_value battery_temp_max_deci_c)
initial_battery_level=$(kv_value initial_battery_level)
final_battery_level=$(kv_value final_battery_level)
battery_delta_percent=$(kv_value battery_delta_percent)
full_charge_hold_sample_count=$(kv_value full_charge_hold_sample_count)
hash_check_status=${hash_check_status}
failure_reasons=${failure_reason_csv}
closure_scope=machine_awake_longrun_only
human_charging_suspend_resume_folio_fields_mutated=no
device_operation=none
EOF

exit "${exit_code}"
