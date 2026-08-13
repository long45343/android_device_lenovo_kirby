#!/usr/bin/env bash
set -euo pipefail

authorization_file=""
review_file=""
implementation_review_file=""
artifact_dir=""

script_dir="$(cd "$(dirname "$0")" && pwd)"
authorization_gate="$script_dir/tb321fu_frp_gate_f_authorization_gate.sh"
safe_logcat="$script_dir/tb321fu_frp_gate_f_safe_logcat.sh"
pin_observer="$script_dir/tb321fu_frp_gate_f_pin_observer.sh"
artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'
serial='HA2C5K1V'
expected_vbmeta_digest='bb8bf60bf157bc8254d9faec1f5ab5adeea6346c3adb59fccf66305a30610234'
expected_recovery='/mnt/ssd2/tb321fu_image_backups/m9682_recovery_battery_policy_fix_20260811_kkSggz/recovery.img'
expected_recovery_sha256='776f647d4e84426d308671632522633a23afc18134a049b7d307019aff0fc136'
gate_e_manifest="$artifact_root/frp_gate_e_result_manifest.env"
gate_e_manifest_sha256='4a685eb597f9f1662b652d79c01854c9cbb9f0ae26d6a59d83ec2dc16ed72eb5'
adb_bin="$(command -v adb || true)"

usage() {
  cat <<'EOF'
Usage:
  tb321fu_frp_gate_f_preflight.sh --authorization FILE --review FILE \
    --implementation-review FILE --artifact-dir DIRECTORY

Run the M9.710 Gate F Phase-A1 read-only preflight. The directory must be a
new direct child of the frozen M9.709 artifact root. This tool invokes only
serial-scoped adb get-state, adb shell read commands and a tag-filtered logcat
dump. It never reboots, changes a PIN/account/setting, wipes, flashes, reads
raw FRP, starts a build or changes ccache.

Passing this preflight does not authorize a PIN action or factory reset. A
separate phase gate must also prove that this same-boot preflight is no more
than 15 minutes old immediately before the physical PIN action.
EOF
}

fail() {
  local message="$*"
  printf 'Gate F preflight: %s\n' "$message" >&2
  if [[ -n "$artifact_dir" && "$artifact_dir" == /* && -d "$artifact_dir" &&
     ! -L "$artifact_dir" &&
     "$(realpath "$(dirname "$artifact_dir")" 2>/dev/null || true)" == "$artifact_root" &&
     "$(realpath "$(dirname "$(realpath "$artifact_dir")")" 2>/dev/null || true)" == "$artifact_root" ]]; then
    {
      printf 'classification=tb321fu_m9711_frp_gate_f_preflight_fail\n'
      printf 'finish_timestamp=%s\n' "$(date --iso-8601=seconds)"
      printf 'failure=%s\n' "${message//$'\n'/ }"
      printf 'device_actions=read_only_serial_scoped_adb_only\n'
      printf 'raw_frp_access=none\n'
      printf 'lifecycle_actions=none\n'
      printf 'factory_reset=none\n'
      printf 'partition_writes=none\n'
      printf 'clean_build=none\n'
      printf 'ccache_change=none\n'
    } > "$artifact_dir/summary.env"
  fi
  exit 2
}

while (($#)); do
  case "$1" in
    --authorization)
      authorization_file="${2:?missing --authorization value}"
      shift 2
      ;;
    --review)
      review_file="${2:?missing --review value}"
      shift 2
      ;;
    --implementation-review)
      implementation_review_file="${2:?missing --implementation-review value}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing --artifact-dir value}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *) fail "unknown option: $1" ;;
  esac
done

[[ -n "$authorization_file" && -f "$authorization_file" ]] ||
  fail '--authorization must name an existing regular file'
[[ -n "$review_file" && -f "$review_file" ]] ||
  fail '--review must name an existing regular file'
[[ -n "$implementation_review_file" && -f "$implementation_review_file" &&
   ! -L "$implementation_review_file" ]] ||
  fail '--implementation-review must name a non-symlink regular file'
[[ -x "$authorization_gate" ]] || fail 'authorization gate is missing or not executable'
[[ -x "$safe_logcat" ]] || fail 'safe logcat collector is missing or not executable'
[[ -x "$pin_observer" ]] || fail 'PIN observer is missing or not executable'
[[ -n "$adb_bin" && -x "$adb_bin" ]] || fail 'adb is unavailable'
[[ -n "$artifact_dir" && "$artifact_dir" == /* ]] ||
  fail '--artifact-dir must be an absolute path'
authorization_file="$(realpath "$authorization_file")"
review_file="$(realpath "$review_file")"
implementation_review_file="$(realpath "$implementation_review_file")"
[[ "$(realpath "$(dirname "$implementation_review_file")")" == "$artifact_root" ]] ||
  fail 'implementation review must be a direct child of the frozen M9.709 artifact root'
[[ "$(basename "$implementation_review_file")" == codex_m9711_host_gates_final_audit.txt ]] ||
  fail 'implementation review basename is not the canonical M9.711 final-review name'
implementation_review_mode="$(stat -c '%a' "$implementation_review_file")"
[[ "$implementation_review_mode" =~ ^[0-7]{3,4}$ ]] &&
  (( (8#$implementation_review_mode & 8#022) == 0 )) ||
  fail 'implementation review is group/world writable'
implementation_review_sha256_initial="$(sha256sum "$implementation_review_file" | awk '{print $1}')"

artifact_parent="$(realpath "$(dirname "$artifact_dir")" 2>/dev/null || true)"
[[ "$artifact_parent" == "$artifact_root" ]] ||
  fail '--artifact-dir must be a direct child of the frozen M9.709 artifact root'
if [[ -e "$artifact_dir" ]]; then
  [[ -d "$artifact_dir" && ! -L "$artifact_dir" &&
     -z "$(find "$artifact_dir" -mindepth 1 -maxdepth 1 -print -quit)" ]] ||
    fail '--artifact-dir must be absent or empty'
else
  mkdir "$artifact_dir"
fi
artifact_dir="$(realpath "$artifact_dir")"
[[ "$(realpath "$(dirname "$artifact_dir")")" == "$artifact_root" ]] ||
  fail 'resolved artifact directory escaped the frozen M9.709 artifact root'

authorization_gate_output="$artifact_dir/authorization_gate.env"
"$authorization_gate" --authorization "$authorization_file" --review "$review_file" \
  > "$authorization_gate_output" || fail 'exact Choice-A authorization gate rejected'
grep -Fqx 'classification=tb321fu_m9710_frp_gate_f_authorization_pass' \
  "$authorization_gate_output" || fail 'authorization gate classification is not pass'
grep -Fqx 'authority_scope=consistency_only_fresh_phase_gates_still_required' \
  "$authorization_gate_output" || fail 'authorization gate scope boundary is missing'

file_value_exact() {
  local file="$1" key="$2" count value
  count="$(awk -F= -v wanted="$key" '$1 == wanted {count++} END {print count + 0}' "$file")"
  [[ "$count" == 1 ]] || fail "$file must contain exactly one $key entry"
  value="$(awk -F= -v wanted="$key" '$1 == wanted {sub(/^[^=]*=/, ""); print}' "$file")"
  [[ -n "$value" ]] || fail "$file contains an empty $key entry"
  printf '%s\n' "$value"
}

implementation_review_value_exact() {
  local key="$1" expected="$2" exact_count key_count
  exact_count="$(grep -Fxc "$key=$expected" "$implementation_review_file" || true)"
  key_count="$(grep -Ec "^${key}=" "$implementation_review_file" || true)"
  [[ "$exact_count" == 1 && "$key_count" == 1 ]] ||
    fail "implementation review must map exactly one $key=$expected"
}

authorization_gate_sha256="$(sha256sum "$authorization_gate" | awk '{print $1}')"
safe_logcat_sha256="$(sha256sum "$safe_logcat" | awk '{print $1}')"
preflight_sha256="$(sha256sum "$(realpath "$0")" | awk '{print $1}')"
pin_observer_sha256="$(sha256sum "$pin_observer" | awk '{print $1}')"
implementation_review_value_exact AUDITOR Codex
implementation_review_value_exact VERDICT APPROVE_M9711_HOST_GATES
implementation_review_value_exact BLOCKING_FINDINGS 0
implementation_review_value_exact MAPPED_AUTHORIZATION_GATE_SHA256 "$authorization_gate_sha256"
implementation_review_value_exact MAPPED_SAFE_LOGCAT_SHA256 "$safe_logcat_sha256"
implementation_review_value_exact MAPPED_PREFLIGHT_SHA256 "$preflight_sha256"
implementation_review_value_exact MAPPED_PIN_OBSERVER_SHA256 "$pin_observer_sha256"
implementation_review_value_exact REAL_DEVICE_CONTACT none
implementation_review_value_exact RAW_FRP_BOUNDARY prohibited
implementation_review_value_exact CLEAN_BUILD_BOUNDARY prohibited
implementation_review_sha256="$(sha256sum "$implementation_review_file" | awk '{print $1}')"
[[ "$implementation_review_sha256" == "$implementation_review_sha256_initial" ]] ||
  fail 'implementation review changed during validation'

authorization_context_boot_id="$(file_value_exact "$authorization_file" authorization_context_boot_id)"
authorization_sha256="$(sha256sum "$authorization_file" | awk '{print $1}')"
review_sha256="$(sha256sum "$review_file" | awk '{print $1}')"

[[ -f "$expected_recovery" && ! -L "$expected_recovery" ]] ||
  fail 'qualified M9.682 Recovery image is unavailable'
[[ "$(sha256sum "$expected_recovery" | awk '{print $1}')" == "$expected_recovery_sha256" ]] ||
  fail 'qualified M9.682 Recovery image digest drifted'
[[ "$(stat -c '%s' "$expected_recovery")" == 104857600 ]] ||
  fail 'qualified M9.682 Recovery image size drifted'
[[ -f "$gate_e_manifest" && ! -L "$gate_e_manifest" ]] ||
  fail 'frozen Gate E result manifest is unavailable'
[[ "$(sha256sum "$gate_e_manifest" | awk '{print $1}')" == "$gate_e_manifest_sha256" ]] ||
  fail 'frozen Gate E result manifest digest drifted'
grep -Fqx 'classification=m9709_frp_gate_e_results_frozen_opus_review_pending' \
  "$gate_e_manifest" || fail 'frozen Gate E manifest classification drifted'
grep -Fqx 'proposed_classification=m9709_security_frp001_candidate_positive_gate_e_only_lifecycle_pending' \
  "$gate_e_manifest" || fail 'frozen Gate E proposed classification drifted'
grep -Fqx 'gate_f_lifecycle_status=separate_explicit_authorization_required' "$gate_e_manifest" ||
  fail 'frozen Gate E lifecycle boundary drifted'

shell_value() {
  "$adb_bin" -s "$serial" shell "$1" 2>/dev/null | tr -d '\r' | sed -n '1p'
}

shell_output() {
  "$adb_bin" -s "$serial" shell "$1" 2>/dev/null | tr -d '\r'
}

[[ "$("$adb_bin" -s "$serial" get-state 2>/dev/null)" == device ]] ||
  fail 'serial-scoped ADB is unavailable'

preflight_start_timestamp="$(date --iso-8601=seconds)"
boot_id_initial="$(shell_value 'cat /proc/sys/kernel/random/boot_id')"
[[ "$boot_id_initial" == "$authorization_context_boot_id" ]] ||
  fail 'live boot ID differs from the authorization context'
system_server_pid_initial="$(shell_value 'pidof system_server')"
[[ "$system_server_pid_initial" =~ ^[0-9]+$ ]] || fail 'system_server PID is invalid'

slot="$(shell_value 'getprop ro.boot.slot_suffix')"
product_device="$(shell_value 'getprop ro.product.device')"
system_product_device="$(shell_value 'getprop ro.product.system.device')"
build_type="$(shell_value 'getprop ro.build.type')"
debuggable="$(shell_value 'getprop ro.debuggable')"
selinux="$(shell_value 'getenforce')"
crypto_state="$(shell_value 'getprop ro.crypto.state')"
boot_completed="$(shell_value 'getprop sys.boot_completed')"
vendor_incremental="$(shell_value 'getprop ro.vendor.build.version.incremental')"
frp_property="$(shell_value 'getprop ro.frp.pst')"
vbmeta_digest="$(shell_value 'getprop ro.boot.vbmeta.digest')"
vbmeta_size="$(shell_value 'getprop ro.boot.vbmeta.size')"
verified_boot_state="$(shell_value 'getprop ro.boot.verifiedbootstate')"
vbmeta_device_state="$(shell_value 'getprop ro.boot.vbmeta.device_state')"
flash_locked_property="$(shell_value 'getprop ro.boot.flash.locked')"
snapshot_property="$(shell_value 'getprop ro.virtual_ab.snapshot_merge_status')"
setup_complete="$(shell_value 'settings get secure user_setup_complete')"
device_provisioned="$(shell_value 'settings get global device_provisioned')"
lockscreen_disabled_raw="$(shell_value 'settings get secure lockscreen.disabled')"
wifi_on="$(shell_value 'settings get global wifi_on')"

[[ "$slot" == _a ]] || fail 'live slot is not A'
[[ "$product_device" == TB321FU && "$system_product_device" == kirby ]] ||
  fail 'live product identity is not the accepted TB321FU/kirby pair'
[[ "$build_type" == user && "$debuggable" == 0 && "$selinux" == Enforcing ]] ||
  fail 'live production security profile drifted'
[[ "$crypto_state" == encrypted && "$boot_completed" == 1 ]] ||
  fail 'live encryption or boot-complete state drifted'
[[ "$vendor_incremental" == 1786501616 ]] || fail 'live vendor carrier drifted'
[[ "$frp_property" == /dev/block/bootdevice/by-name/frp ]] ||
  fail 'live FRP property drifted'
[[ "$vbmeta_digest" == "$expected_vbmeta_digest" && "$vbmeta_size" == 16896 ]] ||
  fail 'live M9.709 AVB identity drifted'
[[ "$verified_boot_state" == orange && "$vbmeta_device_state" == unlocked ]] ||
  fail 'live verified-boot/device state drifted'
[[ -z "$flash_locked_property" ]] || fail 'live flash-locked property drifted from the accepted empty state'
[[ -z "$snapshot_property" || "$snapshot_property" == none ]] ||
  fail 'live Android snapshot property is nonterminal'
[[ "$setup_complete" == 1 && "$device_provisioned" == 1 ]] ||
  fail 'setup/provisioned state drifted'
[[ "$wifi_on" == 1 ]] || fail 'Wi-Fi is not enabled'

case "$lockscreen_disabled_raw" in
  0|false) lockscreen_disabled=false ;;
  1|true) lockscreen_disabled=true ;;
  *) fail 'lockscreen.disabled state is unreadable' ;;
esac
[[ "$lockscreen_disabled" == false ]] || fail 'lockscreen is administratively disabled'

lock_credential_type="$(shell_value "dumpsys lock_settings | sed -n 's/^    CredentialType: //p' | head -n 1")"
case "$lock_credential_type" in
  NONE) secure_screen_lock=false ;;
  PATTERN|PIN|PASSWORD) secure_screen_lock=true ;;
  *) fail 'pre-PIN lock credential type is unavailable or unknown' ;;
esac
[[ "$secure_screen_lock" == false ]] ||
  fail 'pre-PIN preflight requires CredentialType NONE'

google_account_count="$(shell_value "dumpsys account | sed -n '/Account {name=.*type=com.google}/p' | sort -u | wc -l | tr -d '[:space:]'")"
[[ "$google_account_count" =~ ^[0-9]+$ ]] && (( google_account_count >= 1 )) ||
  fail 'no Google account is present before the PIN action'

battery_level="$(shell_value "dumpsys battery | sed -n 's/^  level: //p' | head -n 1")"
battery_temperature="$(shell_value "dumpsys battery | sed -n 's/^  temperature: //p' | head -n 1")"
usb_powered="$(shell_value "dumpsys battery | sed -n 's/^  USB powered: //p' | head -n 1")"
ac_powered="$(shell_value "dumpsys battery | sed -n 's/^  AC powered: //p' | head -n 1")"
wireless_powered="$(shell_value "dumpsys battery | sed -n 's/^  Wireless powered: //p' | head -n 1")"
[[ "$battery_level" =~ ^[0-9]+$ ]] && (( battery_level >= 50 && battery_level <= 100 )) ||
  fail 'battery level is below 50% or invalid'
[[ "$battery_temperature" =~ ^-?[0-9]+$ ]] &&
  (( battery_temperature >= -200 && battery_temperature <= 1000 )) ||
  fail 'battery temperature is invalid or implausible'
[[ "$usb_powered" == true || "$ac_powered" == true || "$wireless_powered" == true ]] ||
  fail 'external power is not present'

service_check="$("$adb_bin" -s "$serial" shell service check persistent_data_block 2>&1 | tr -d '\r')"
[[ "$service_check" == 'Service persistent_data_block: found' ]] ||
  fail 'persistent_data_block is not published'
printf '%s\n' "$service_check" > "$artifact_dir/service_check.txt"

frp_target="$(shell_value 'readlink -f /dev/block/bootdevice/by-name/frp')"
[[ "$frp_target" == /dev/block/sda9 ]] || fail 'FRP node target drifted'
shell_output 'target=$(readlink -f /dev/block/bootdevice/by-name/frp); ls -lZ "$target"' \
  > "$artifact_dir/frp_label.txt"
grep -Eq '^brw-------[[:space:]]+.*[[:space:]]system[[:space:]]+system[[:space:]]+u:object_r:frp_block_device:s0' \
  "$artifact_dir/frp_label.txt" || fail 'FRP node mode/owner/context drifted'

shell_output "dumpsys persistent_data_block | sed -n \
  -e '/^FRP state:/p' \
  -e '/^FRP secret file .* exists, contents omitted\\.$/p' \
  -e '/^FRP secret present but omitted\\.$/p' \
  -e '/^FRP magic not found$/p' \
  -e '/^Verified boot state:/p' \
  -e '/^Has FRP credential handle:/p'" > "$artifact_dir/pdb_safe_status.txt"
[[ "$(grep -Fxc 'FRP secret file /data/system/frp_secret_tmp exists, contents omitted.' \
  "$artifact_dir/pdb_safe_status.txt" || true)" == 0 ]] ||
  fail 'PDB normal status contains an unfinished FRP temporary secret file'
[[ "$(wc -l < "$artifact_dir/pdb_safe_status.txt" | tr -d '[:space:]')" == 5 ]] ||
  fail 'PDB normal status does not contain exactly five safe fields'
for expected in \
  'FRP state: false' \
  'FRP secret file /data/system/frp_secret exists, contents omitted.' \
  'FRP secret present but omitted.' \
  'Verified boot state: orange' \
  'Has FRP credential handle: false'; do
  [[ "$(grep -Fxc "$expected" "$artifact_dir/pdb_safe_status.txt" || true)" == 1 ]] ||
    fail "PDB normal status is missing or duplicates: $expected"
done

for package in com.google.android.gms com.google.android.gsf com.android.vending \
  com.google.android.setupwizard; do
  package_count="$(shell_value "pm path $package | sed -n 's/^package://p' | wc -l | tr -d '[:space:]'")"
  [[ "$package_count" =~ ^[0-9]+$ ]] && (( package_count >= 1 )) ||
    fail "required system package is absent: $package"
  printf '%s=%s\n' "${package//./_}_path_count" "$package_count" \
    >> "$artifact_dir/package_presence.env"
done

"$safe_logcat" --mode dump --serial "$serial" \
  --output "$artifact_dir/frp_filtered_logcat.txt" \
  --stderr "$artifact_dir/frp_filtered_logcat.stderr" \
  --pii-marker "$artifact_dir/frp_filtered_logcat_pii.env" ||
  fail 'tag-filtered FRP logcat capture failed'
[[ ! -e "$artifact_dir/frp_filtered_logcat_pii.env" ]] ||
  fail 'tag-filtered log contained an account-like identifier that was discarded before storage'
pdb_error_fatal_count="$(grep -Ec ' [EF] PersistentDataBlockService:' "$artifact_dir/frp_filtered_logcat.txt" || true)"
frp_manager_failure_count="$(grep -Eic '(FactoryResetProtectionManager.*(fail|error)|Failed to set FRP secret|Cannot set FRP secret)' "$artifact_dir/frp_filtered_logcat.txt" || true)"
focused_avc_count="$(grep -Eic 'avc: *denied.*(frp_block_device|persistent_data_block|/dev/block/.*/frp)' "$artifact_dir/frp_filtered_logcat.txt" || true)"
[[ "$pdb_error_fatal_count" == 0 && "$frp_manager_failure_count" == 0 && "$focused_avc_count" == 0 ]] ||
  fail 'preflight filtered logs contain a scoped FRP/PDB failure'

sleep 5
boot_id_final="$(shell_value 'cat /proc/sys/kernel/random/boot_id')"
system_server_pid_final="$(shell_value 'pidof system_server')"
[[ "$boot_id_final" == "$boot_id_initial" ]] || fail 'device rebooted during read-only preflight'
[[ "$system_server_pid_final" == "$system_server_pid_initial" ]] ||
  fail 'system_server restarted during read-only preflight'
[[ "$("$adb_bin" -s "$serial" get-state 2>/dev/null)" == device ]] ||
  fail 'serial-scoped ADB was lost during preflight'

preflight_finish_timestamp="$(date --iso-8601=seconds)"
{
  printf 'schema=tb321fu_m9711_frp_gate_f_preflight_v1\n'
  printf 'classification=tb321fu_m9711_frp_gate_f_preflight_pass\n'
  printf 'start_timestamp=%s\n' "$preflight_start_timestamp"
  printf 'finish_timestamp=%s\n' "$preflight_finish_timestamp"
  printf 'serial=%s\n' "$serial"
  printf 'authorization_sha256=%s\n' "$authorization_sha256"
  printf 'authorization_review_sha256=%s\n' "$review_sha256"
  printf 'implementation_review_sha256=%s\n' "$implementation_review_sha256"
  printf 'authorization_gate_sha256=%s\n' "$authorization_gate_sha256"
  printf 'safe_logcat_sha256=%s\n' "$safe_logcat_sha256"
  printf 'preflight_sha256=%s\n' "$preflight_sha256"
  printf 'pin_observer_sha256=%s\n' "$pin_observer_sha256"
  printf 'authorization_context_boot_id=%s\n' "$authorization_context_boot_id"
  printf 'boot_id=%s\n' "$boot_id_initial"
  printf 'system_server_pid=%s\n' "$system_server_pid_initial"
  printf 'slot=%s\n' "$slot"
  printf 'product_device=%s\n' "$product_device"
  printf 'system_product_device=%s\n' "$system_product_device"
  printf 'build_type=%s\n' "$build_type"
  printf 'debuggable=%s\n' "$debuggable"
  printf 'selinux=%s\n' "$selinux"
  printf 'crypto_state=%s\n' "$crypto_state"
  printf 'setup_complete=%s\n' "$setup_complete"
  printf 'device_provisioned=%s\n' "$device_provisioned"
  printf 'google_account_count=%s\n' "$google_account_count"
  printf 'account_identifiers_stored=no\n'
  printf 'has_secure_screen_lock=%s\n' "$secure_screen_lock"
  printf 'lock_credential_type=%s\n' "$lock_credential_type"
  printf 'lockscreen_disabled=%s\n' "$lockscreen_disabled"
  printf 'battery_level=%s\n' "$battery_level"
  printf 'battery_temperature_tenths_c=%s\n' "$battery_temperature"
  printf 'external_power=yes\n'
  printf 'wifi_enabled=yes\n'
  printf 'frp_property=%s\n' "$frp_property"
  printf 'frp_target=%s\n' "$frp_target"
  printf 'vbmeta_digest=%s\n' "$vbmeta_digest"
  printf 'vbmeta_size=%s\n' "$vbmeta_size"
  printf 'verified_boot_state=%s\n' "$verified_boot_state"
  printf 'vbmeta_device_state=%s\n' "$vbmeta_device_state"
  printf 'flash_locked_property=empty\n'
  printf 'snapshot_live_nonterminal_absent=yes\n'
  printf 'snapshot_gate_e_manifest_digest_verified=yes\n'
  printf 'persistent_data_block_service=found\n'
  printf 'frp_secret_tmp_present=no\n'
  printf 'pdb_error_fatal_count=0\n'
  printf 'frp_manager_failure_count=0\n'
  printf 'focused_avc_count=0\n'
  printf 'system_server_stability=pass\n'
  printf 'qualified_recovery_sha256=%s\n' "$expected_recovery_sha256"
  printf 'gate_e_manifest_sha256=%s\n' "$gate_e_manifest_sha256"
  printf 'device_actions=read_only_serial_scoped_adb_only\n'
  printf 'raw_frp_access=none\n'
  printf 'lifecycle_actions=none\n'
  printf 'account_state_change=none\n'
  printf 'factory_reset=none\n'
  printf 'partition_writes=none\n'
  printf 'clean_build=none\n'
  printf 'ccache_change=none\n'
  printf 'pin_action_authorized_by_this_output=no\n'
  printf 'factory_reset_authorized_by_this_output=no\n'
} > "$artifact_dir/summary.env"

chmod 0444 "$artifact_dir"/*.env "$artifact_dir"/*.txt "$artifact_dir"/*.stderr
sha256sum "$artifact_dir"/* > "$artifact_dir/artifact_sha256.txt"
chmod 0444 "$artifact_dir/artifact_sha256.txt"
sed -n '1,120p' "$artifact_dir/summary.env"
