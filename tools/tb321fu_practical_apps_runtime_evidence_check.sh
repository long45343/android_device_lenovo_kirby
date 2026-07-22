#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_practical_apps_runtime_evidence_check.sh --artifact-dir DIR [options]

Options:
  --expected-serial SERIAL   Expected device serial. Default: HA2C5K1V.
  --expected-kernel RELEASE Expected source-GKI release. Default: 6.1.112.
  -h, --help                Show this help.

DIR must contain resolve_session/, collect_session/, and privacy_scan.md from a
paired read-only source-GKI practical-app baseline. This validates package,
version, integration, runtime identity, strict-log, privacy, and hash evidence.
It does not claim that a human operated any app or accessory workflow.
USAGE
}

artifact_dir=""
expected_serial="HA2C5K1V"
expected_kernel="6.1.112"

while (($#)); do
  case "$1" in
    --artifact-dir)
      artifact_dir="${2:?missing --artifact-dir value}"
      shift 2
      ;;
    --expected-serial)
      expected_serial="${2:?missing --expected-serial value}"
      shift 2
      ;;
    --expected-kernel)
      expected_kernel="${2:?missing --expected-kernel value}"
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

if [[ -z "$artifact_dir" || ! -d "$artifact_dir" ]]; then
  echo "--artifact-dir must name an existing directory" >&2
  exit 2
fi
artifact_dir="$(realpath "$artifact_dir")"

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
resolve_session="$artifact_dir/resolve_session"
collect_session="$artifact_dir/collect_session"
resolve_dir="$resolve_session/resolve"
collect_dir="$collect_session/collect"
privacy_scan="$artifact_dir/privacy_scan.md"
expected_packages=(
  com.onepassword.android
  com.amazon.avod.thirdpartyclient
  org.mozilla.firefox
  com.adguard.android
  com.amazon.kindle
)
expected_package_string="${expected_packages[*]}"
failure_reasons=()
version_records=()
baseline_boot_id=""
hash_check_status=pass
source_contract_status=pass
privacy_scan_status=fail
identity_continuity=pass
strict_marker_nonblank_lines=0
warning_marker_nonblank_lines=0

fail() {
  failure_reasons+=("$1")
}

value() {
  local file="$1" key="$2"
  sed -n "s/^${key}=//p" "$file" 2>/dev/null | tail -n 1
}

require_regex() {
  local file="$1" label="$2" regex="$3"
  if ! grep -Eq "$regex" "$file" 2>/dev/null; then
    fail "${label}_missing"
  fi
}

require_exact_value() {
  local file="$1" key="$2" expected="$3" label="$4" actual
  actual="$(value "$file" "$key")"
  if [[ "$actual" != "$expected" ]]; then
    fail "${label}_${key}_expected_${expected}_got_${actual:-missing}"
  fi
}

check_device_state() {
  local file="$1" label="$2" boot_id
  if [[ ! -s "$file" ]]; then
    fail "missing_or_empty_${label}_device_state"
    return
  fi
  require_exact_value "$file" ro_boot_serialno "$expected_serial" "$label"
  require_exact_value "$file" ro_product_model TB321FU "$label"
  require_exact_value "$file" ro_product_device kirby "$label"
  require_exact_value "$file" boot_completed 1 "$label"
  require_exact_value "$file" slot _a "$label"
  require_exact_value "$file" kernel_release "$expected_kernel" "$label"
  require_exact_value "$file" shell_uid 2000 "$label"
  require_exact_value "$file" selinux Enforcing "$label"
  require_exact_value "$file" system_server_start_count 1 "$label"
  require_exact_value "$file" ro_build_tags release-keys "$label"
  require_exact_value "$file" ro_build_type userdebug "$label"
  require_exact_value "$file" ro_debuggable 1 "$label"
  require_exact_value "$file" ro_boot_verifiedbootstate orange "$label"
  require_exact_value "$file" wifi_on 1 "$label"
  require_exact_value "$file" bluetooth_on 1 "$label"
  require_regex "$file" "${label}_shell_context" '^id=uid=2000\(shell\).+context=u:r:shell:s0$'
  require_regex "$file" "${label}_adb_root_off" '^adb_root=$'
  require_regex "$file" "${label}_adb_tcp_off" '^service_adb_tcp_port=$'
  require_regex "$file" "${label}_persist_adb_tcp_off" '^persist_adb_tcp_port=$'
  require_regex "$file" "${label}_boot_id" '^boot_id=[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'

  boot_id="$(value "$file" boot_id)"
  if [[ -z "$baseline_boot_id" ]]; then
    baseline_boot_id="$boot_id"
  elif [[ "$boot_id" != "$baseline_boot_id" ]]; then
    fail "${label}_boot_id_continuity_failed"
    identity_continuity=fail
  fi
}

check_session() {
  local session_dir="$1" scenario="$2"
  local summary="$session_dir/summary.txt"
  if [[ ! -s "$summary" ]]; then
    fail "missing_or_empty_${scenario}_session_summary"
    return
  fi
  require_exact_value "$summary" classification "practical_apps_post_source_gki_${scenario}_collected" "${scenario}_session"
  require_exact_value "$summary" exit_code 0 "${scenario}_session"
  require_exact_value "$summary" scenario "$scenario" "${scenario}_session"
  require_exact_value "$summary" serial "$expected_serial" "${scenario}_session"
  require_exact_value "$session_dir/session_config.env" serial "$expected_serial" "${scenario}_config"
  require_exact_value "$session_dir/session_config.env" scenario "$scenario" "${scenario}_config"
  require_regex "$session_dir/session_config.env" "${scenario}_device_mutation_none" '^device_mutation=none$'

  if [[ ! -s "$session_dir/evidence_sha256.txt" ]] \
    || ! (cd "$session_dir" && sha256sum -c evidence_sha256.txt >/dev/null 2>&1); then
    fail "${scenario}_evidence_hash_check_failed"
    hash_check_status=fail
  fi
}

check_source_contract() {
  local session_dir="$1" label="$2"
  local contract="$session_dir/source_contract_sha256.env"
  local key path expected actual
  if [[ ! -s "$contract" ]]; then
    fail "missing_${label}_source_contract"
    source_contract_status=fail
    return
  fi
  require_exact_value "$contract" source_contract_schema tb321fu_practical_apps_source_v1 "$label"
  while read -r key path; do
    expected="$(sha256sum "$path" | awk '{print $1}')"
    actual="$(value "$contract" "$key")"
    if [[ "$actual" != "$expected" ]]; then
      fail "${label}_${key}_mismatch"
      source_contract_status=fail
    fi
  done <<EOF
wrapper_sha256 $repo_root/device/lenovo/kirby/tools/tb321fu_practical_apps_post_source_gki_session.sh
resolver_sha256 $repo_root/device/lenovo/kirby/tools/tb321fu_practical_app_package_resolve.py
app_collector_sha256 $repo_root/device/lenovo/kirby/tools/tb321fu_app_compat_collect.py
app_matrix_lane_sha256 $repo_root/device/lenovo/kirby/tools/tb321fu_app_matrix_lane.sh
triage_sha256 $repo_root/device/lenovo/kirby/tools/tb321fu_practical_app_regression_triage.py
EOF
}

for required in \
  "$resolve_dir/adb_state.txt" \
  "$resolve_dir/host_adb_target_state.txt" \
  "$resolve_dir/device_state.txt" \
  "$resolve_dir/representative_packages.txt" \
  "$collect_dir/summary.txt" \
  "$privacy_scan"; do
  if [[ ! -s "$required" ]]; then
    fail "missing_or_empty_$(basename "$required")"
  fi
done

if find "$artifact_dir" -type f -name host_adb_devices.txt -print -quit | grep -q .; then
  fail unscoped_host_adb_inventory_present
fi
if find "$artifact_dir" -type f -name error.txt -print -quit | grep -q .; then
  fail collector_error_file_present
fi

check_session "$resolve_session" resolve
check_session "$collect_session" collect
check_source_contract "$resolve_session" resolve_source
check_source_contract "$collect_session" collect_source

require_regex "$resolve_dir/adb_state.txt" resolve_adb_state '^device$'
require_regex "$resolve_dir/host_adb_target_state.txt" resolve_host_target_state '^device$'
check_device_state "$resolve_dir/device_state.txt" resolve

resolved_packages="$(tr '\n' ' ' < "$resolve_dir/representative_packages.txt" 2>/dev/null | xargs || true)"
if [[ "$resolved_packages" != "$expected_package_string" ]]; then
  fail "representative_packages_expected_${expected_package_string// /+}_got_${resolved_packages// /+}"
fi
if ! grep -Fqx "packages=$expected_package_string" "$collect_dir/summary.txt" 2>/dev/null; then
  fail collect_package_set_missing
fi
require_exact_value "$collect_session/session_config.env" packages "$expected_package_string" collect_config

for package in "${expected_packages[@]}"; do
  resolve_focus="$resolve_dir/${package}_package_focus.txt"
  resolve_path="$resolve_dir/${package}_pm_path.txt"
  package_dir="$collect_dir/$package"
  collect_focus="$package_dir/package_focus.txt"
  state_file="$package_dir/device_state.txt"
  label="${package//./_}"

  for required in \
    "$resolve_focus" \
    "$resolve_path" \
    "$collect_focus" \
    "$package_dir/adb_state.txt" \
    "$package_dir/host_adb_target_state.txt" \
    "$state_file" \
    "$package_dir/logcat_window.env" \
    "$package_dir/network_app_state.txt" \
    "$package_dir/practical_app_integration_focus.txt" \
    "$package_dir/strict_app_compat_filter_redacted.txt" \
    "$package_dir/warning_app_compat_filter_redacted.txt"; do
    if [[ ! -e "$required" ]]; then
      fail "${label}_missing_$(basename "$required")"
    fi
  done

  require_regex "$resolve_path" "${label}_resolve_apk_path" '^package:/data/app/<install-id>/.+\.apk$'
  require_regex "$resolve_focus" "${label}_resolve_package" "^  Package \[${package//./\\.}\]"
  require_regex "$collect_focus" "${label}_collect_package" "^  Package \[${package//./\\.}\]"
  require_regex "$collect_focus" "${label}_installed" 'User 0:.*installed=true'
  require_regex "$collect_focus" "${label}_not_hidden" 'User 0:.*hidden=false'
  require_regex "$collect_focus" "${label}_not_suspended" 'User 0:.*suspended=false'
  require_regex "$collect_focus" "${label}_not_stopped" 'User 0:.*stopped=false'
  require_regex "$collect_focus" "${label}_enabled_default" 'User 0:.*enabled=0'
  require_regex "$collect_focus" "${label}_not_quarantined" 'User 0:.*quarantined=false'

  resolve_version_name="$(sed -n 's/^ *versionName=//p' "$resolve_focus" | head -n 1)"
  collect_version_name="$(sed -n 's/^ *versionName=//p' "$collect_focus" | head -n 1)"
  resolve_version_code="$(sed -n 's/^ *versionCode=\([0-9][0-9]*\).*$/\1/p' "$resolve_focus" | head -n 1)"
  collect_version_code="$(sed -n 's/^ *versionCode=\([0-9][0-9]*\).*$/\1/p' "$collect_focus" | head -n 1)"
  resolve_installer="$(sed -n 's/^ *installerPackageName=//p' "$resolve_focus" | head -n 1)"
  collect_installer="$(sed -n 's/^ *installerPackageName=//p' "$collect_focus" | head -n 1)"
  if [[ -z "$collect_version_name" || "$collect_version_name" != "$resolve_version_name" ]]; then
    fail "${label}_version_name_crosscheck_failed"
  fi
  if [[ ! "$collect_version_code" =~ ^[0-9]+$ || "$collect_version_code" != "$resolve_version_code" ]]; then
    fail "${label}_version_code_crosscheck_failed"
  fi
  if [[ -z "$collect_installer" || "$collect_installer" != "$resolve_installer" ]]; then
    fail "${label}_installer_crosscheck_failed"
  fi
  version_records+=("${package}:${collect_version_name}(${collect_version_code})@${collect_installer}")

  require_regex "$package_dir/adb_state.txt" "${label}_adb_state" '^device$'
  require_regex "$package_dir/host_adb_target_state.txt" "${label}_host_target_state" '^device$'
  check_device_state "$state_file" "$label"
  require_regex "$package_dir/logcat_window.env" "${label}_logcat_mode" '^logcat_window_mode=device_clock_since$'
  require_regex "$package_dir/logcat_window.env" "${label}_logcat_start" '^logcat_start=[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\.000$'
  require_regex "$package_dir/logcat_window.env" "${label}_logcat_not_cleared" '^logcat_clear=none$'
  require_regex "$package_dir/network_app_state.txt" "${label}_wifi_enabled" '^Wifi is enabled$'
  require_regex "$package_dir/network_app_state.txt" "${label}_default_network" '^Active default network: [0-9]+$'
  require_regex "$package_dir/network_app_state.txt" "${label}_validated_wifi" 'NetworkAgentInfo.*Transports: WIFI.*INTERNET.*NOT_VPN.*VALIDATED'

  strict_count="$(awk 'NF {count++} END {print count+0}' "$package_dir/strict_app_compat_filter_redacted.txt" 2>/dev/null || printf '0')"
  warning_count="$(awk 'NF {count++} END {print count+0}' "$package_dir/warning_app_compat_filter_redacted.txt" 2>/dev/null || printf '0')"
  strict_marker_nonblank_lines=$((strict_marker_nonblank_lines + strict_count))
  warning_marker_nonblank_lines=$((warning_marker_nonblank_lines + warning_count))
  if ((strict_count != 0)); then
    fail "${label}_strict_markers_nonzero"
  fi
  if ((warning_count != 0)); then
    fail "${label}_warning_markers_nonzero"
  fi
done

onepassword_integration="$collect_dir/com.onepassword.android/practical_app_integration_focus.txt"
firefox_integration="$collect_dir/org.mozilla.firefox/practical_app_integration_focus.txt"
require_regex "$onepassword_integration" onepassword_autofill '^autofill_service=com\.onepassword\.android/'
require_regex "$firefox_integration" firefox_browser_role '^org\.mozilla\.firefox$'

if grep -Eq '^- artifact_count: `1`$' "$privacy_scan" 2>/dev/null \
  && grep -Eq '^- finding_count: `0`$' "$privacy_scan" 2>/dev/null \
  && grep -Eq '^- files_with_findings: `0`$' "$privacy_scan" 2>/dev/null \
  && grep -Eq '^- skipped_oversize_files: `0`$' "$privacy_scan" 2>/dev/null \
  && grep -Fqx -- "- scanned_artifact: \`$artifact_dir\`" "$privacy_scan" 2>/dev/null; then
  privacy_scan_status=pass
else
  fail privacy_scan_not_zero
fi

classification=practical_apps_runtime_evidence_check_pass
exit_code=0
aggregate_machine_status=pass
if ((${#failure_reasons[@]})); then
  classification=practical_apps_runtime_evidence_check_fail
  exit_code=10
  aggregate_machine_status=not_all_verified
fi
failure_reason_csv=none
if ((${#failure_reasons[@]})); then
  failure_reason_csv="$(IFS=,; printf '%s' "${failure_reasons[*]}")"
fi
version_summary="$(IFS=';'; printf '%s' "${version_records[*]}")"

cat <<EOF
classification=$classification
exit_code=$exit_code
artifact_dir=$artifact_dir
serial=$expected_serial
boot_completed=$(value "$resolve_dir/device_state.txt" boot_completed)
slot=$(value "$resolve_dir/device_state.txt" slot)
kernel_release=$(value "$resolve_dir/device_state.txt" kernel_release)
shell_uid=$(value "$resolve_dir/device_state.txt" shell_uid)
boot_id_continuity=$identity_continuity
representative_package_count=${#expected_packages[@]}
representative_packages=$expected_package_string
package_versions=$version_summary
package_install_state=$aggregate_machine_status
validated_wifi_default_network=$aggregate_machine_status
onepassword_autofill_registration=$aggregate_machine_status
firefox_browser_role=$aggregate_machine_status
strict_marker_nonblank_lines=$strict_marker_nonblank_lines
warning_marker_nonblank_lines=$warning_marker_nonblank_lines
logcat_collection=non_destructive_device_clock_since
source_contract_status=$source_contract_status
hash_check_status=$hash_check_status
privacy_scan_status=$privacy_scan_status
failure_reasons=$failure_reason_csv
human_app_workflows_observed=no
human_accessory_workflows_observed=no
closure_scope=machine_package_version_integration_runtime_only
device_operation=none
EOF

exit "$exit_code"
