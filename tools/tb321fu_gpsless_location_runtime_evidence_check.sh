#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_gpsless_location_runtime_evidence_check.sh --artifact-dir DIR [options]

Options:
  --expected-serial SERIAL   Expected device serial. Default: HA2C5K1V.
  --expected-kernel RELEASE Expected source-GKI release. Default: 6.1.112.
  -h, --help                Show this help.

Validate a read-only tb321fu_collect_maps_network_location.sh baseline artifact.
The summary never emits coordinates. A machine pass does not prove that Google
Maps displayed the blue current-location marker; that remains a human gate.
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

adb_state="$artifact_dir/adb_state.txt"
android_state="$artifact_dir/baseline_android_state.txt"
features="$artifact_dir/baseline_features.txt"
appops="$artifact_dir/baseline_appops.txt"
location="$artifact_dir/baseline_location.txt"
packages="$artifact_dir/baseline_packages.txt"
wifi="$artifact_dir/baseline_wifi.txt"
collector_summary="$artifact_dir/collector_summary.env"
hash_manifest="$artifact_dir/evidence_sha256.txt"
post_watch_android_state="$artifact_dir/post_watch_android_state.txt"
failure_reasons=()
watch_seconds=unknown
watch_actual_seconds=unknown
watch_tick_count=unknown
post_watch_identity_continuity=not_applicable

for required in \
  "$adb_state" \
  "$android_state" \
  "$features" \
  "$appops" \
  "$location" \
  "$packages" \
  "$wifi" \
  "$collector_summary" \
  "$hash_manifest"; do
  if [[ ! -s "$required" ]]; then
    failure_reasons+=("missing_or_empty_$(basename "$required")")
  fi
done

android_value() {
  local key="$1"
  sed -n "s/^${key}=//p" "$android_state" 2>/dev/null | tail -n 1
}

state_value() {
  local file="$1" key="$2"
  sed -n "s/^${key}=//p" "$file" 2>/dev/null | tail -n 1
}

require_android_exact() {
  local key="$1" expected="$2" actual
  actual="$(android_value "$key")"
  if [[ "$actual" != "$expected" ]]; then
    failure_reasons+=("${key}_expected_${expected}_got_${actual:-missing}")
  fi
}

require_file_regex() {
  local file="$1" label="$2" regex="$3"
  if ! grep -Eq "$regex" "$file" 2>/dev/null; then
    failure_reasons+=("${label}_missing")
  fi
}

require_block_regex() {
  local block="$1" label="$2" regex="$3"
  if ! grep -Eq "$regex" <<<"$block"; then
    failure_reasons+=("${label}_missing")
  fi
}

if [[ -s "$adb_state" ]]; then
  require_file_regex "$adb_state" adb_state_device '^device$'
fi
if [[ -s "$android_state" ]]; then
  require_android_exact serial "$expected_serial"
  require_android_exact boot_completed 1
  require_android_exact slot _a
  require_android_exact kernel_release "$expected_kernel"
  require_android_exact shell_uid 2000
  require_file_regex "$android_state" boot_id '^boot_id=[0-9a-f-]{36}$'
  require_file_regex "$android_state" wlan0_ipv4 '^wlan0_ipv4=[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'
fi

if [[ -s "$collector_summary" ]]; then
  require_file_regex "$collector_summary" collector_read_only '^device_operation=read_only_adb$'
  require_file_regex "$collector_summary" collector_no_ui '^maps_ui_operation=none$'
  require_file_regex "$collector_summary" collector_no_settings '^settings_mutation=none$'
  require_file_regex "$collector_summary" collector_no_logcat_clear '^logcat_clear=none$'
  require_file_regex "$collector_summary" collector_watch_seconds '^watch_seconds=[0-9]+$'

  watch_seconds="$(state_value "$collector_summary" watch_seconds)"
  watch_actual_seconds="$(state_value "$collector_summary" watch_actual_seconds)"
  watch_tick_count="$(state_value "$collector_summary" watch_tick_count)"
  if [[ "$watch_seconds" =~ ^[0-9]+$ ]] && ((10#$watch_seconds > 0)); then
    post_watch_identity_continuity=pass
    if [[ ! "$watch_actual_seconds" =~ ^[0-9]+$ ]]; then
      failure_reasons+=(watch_actual_seconds_missing_or_invalid)
    elif ((10#$watch_actual_seconds < 10#$watch_seconds)); then
      failure_reasons+=("watch_actual_seconds_${watch_actual_seconds}_below_requested_${watch_seconds}")
    fi
    if [[ ! "$watch_tick_count" =~ ^[0-9]+$ ]]; then
      failure_reasons+=(watch_tick_count_missing_or_invalid)
    elif ((10#$watch_tick_count < 1)); then
      failure_reasons+=(watch_tick_count_below_1)
    fi
    if [[ ! -s "$post_watch_android_state" ]]; then
      failure_reasons+=(missing_or_empty_post_watch_android_state.txt)
      post_watch_identity_continuity=fail
    else
      for key in serial boot_completed slot kernel_release boot_id shell_uid; do
        baseline_value="$(state_value "$android_state" "$key")"
        post_watch_value="$(state_value "$post_watch_android_state" "$key")"
        if [[ "$post_watch_value" != "$baseline_value" ]]; then
          failure_reasons+=("post_watch_${key}_expected_${baseline_value:-missing}_got_${post_watch_value:-missing}")
          post_watch_identity_continuity=fail
        fi
      done
    fi
  fi
fi

if [[ -s "$features" ]]; then
  require_file_regex "$features" location_feature '^feature:android\.hardware\.location$'
  require_file_regex "$features" network_location_feature '^feature:android\.hardware\.location\.network$'
  require_file_regex "$features" wifi_feature '^feature:android\.hardware\.wifi$'
  if grep -Eq '^feature:android\.hardware\.(location\.gps|gnss)(\.|$)' "$features"; then
    failure_reasons+=(gps_or_gnss_feature_unexpected)
  fi
fi

network_block=""
fused_block=""
if [[ -s "$location" ]]; then
  require_file_regex "$location" location_setting '^    Location Setting: true$'
  if grep -Eq '^    gps provider:' "$location"; then
    failure_reasons+=(gps_provider_unexpected)
  fi
  network_block="$(awk '
    /^    [^ ]+ provider:/ {
      if ($0 == "    network provider:") capture=1
      else if (capture) capture=0
    }
    capture { print }
  ' "$location")"
  fused_block="$(awk '
    /^    [^ ]+ provider:/ {
      if ($0 == "    fused provider:") capture=1
      else if (capture) capture=0
    }
    /^  Historical Aggregate Location Provider Data:/ { capture=0 }
    capture { print }
  ' "$location")"

  require_block_regex "$network_block" network_enabled '^      enabled=true$'
  require_block_regex "$network_block" network_allowed '^      allowed=true$'
  require_block_regex "$network_block" network_connected '^      connected=true$'
  require_block_regex "$network_block" network_identity 'com\.google\.android\.gms\[network_location_provider\]'
  require_block_regex "$network_block" network_service 'com\.google\.android\.location\.network\.NetworkLocationService@2'
  require_block_regex "$network_block" network_last_location '^      last location=Location\['
  if grep -Eq '^      last location=null$' <<<"$network_block"; then
    failure_reasons+=(network_last_location_null)
  fi

  require_block_regex "$fused_block" fused_enabled '^      enabled=true$'
  require_block_regex "$fused_block" fused_allowed '^      allowed=true$'
  require_block_regex "$fused_block" fused_connected '^      connected=true$'
  require_block_regex "$fused_block" fused_identity 'com\.google\.android\.gms\[fused_location_provider\]'
  require_block_regex "$fused_block" fused_service 'com\.google\.android\.location\.fused\.FusedLocationService@1'
  require_block_regex "$fused_block" fused_last_location '^      last location=Location\['
  if grep -Eq '^      last location=null$' <<<"$fused_block"; then
    failure_reasons+=(fused_last_location_null)
  fi

  require_file_regex "$location" network_location_delivery 'network provider received location\[[1-9][0-9]*\]'
  require_file_regex "$location" fused_location_delivery 'fused provider received location\[[1-9][0-9]*\]'
fi

maps_appops=""
gms_appops=""
if [[ -s "$appops" ]]; then
  maps_appops="$(awk '
    /^== com.google.android.apps.maps ==/ { capture=1; next }
    /^== com.google.android.gms ==/ { capture=0 }
    capture { print }
  ' "$appops")"
  gms_appops="$(awk '
    /^== com.google.android.gms ==/ { capture=1; next }
    /^== com.android.location.fused ==/ { capture=0 }
    capture { print }
  ' "$appops")"
  require_block_regex "$maps_appops" maps_coarse_foreground '(^| )COARSE_LOCATION: foreground$'
  require_block_regex "$maps_appops" maps_fine_foreground '^FINE_LOCATION: foreground$'
  require_block_regex "$gms_appops" gms_coarse_allowed '^COARSE_LOCATION: allow$'
  require_block_regex "$gms_appops" gms_fine_allowed '^FINE_LOCATION: allow(;|$)'
  require_block_regex "$gms_appops" gms_wifi_scan_allowed '^WIFI_SCAN: allow(;|$)'
  require_block_regex "$gms_appops" gms_fine_location_source_allowed '^FINE_LOCATION_SOURCE: allow(;|$)'
fi

maps_package=""
if [[ -s "$packages" ]]; then
  maps_package="$(awk '
    /^== com.google.android.apps.maps ==/ { capture=1; next }
    /^== com.google.android.gms ==/ { capture=0 }
    capture { print }
  ' "$packages")"
  require_block_regex "$maps_package" maps_version '^    versionName=.+$'
  require_block_regex "$maps_package" maps_fine_permission 'android\.permission\.ACCESS_FINE_LOCATION: granted=true'
  require_block_regex "$maps_package" maps_coarse_permission 'android\.permission\.ACCESS_COARSE_LOCATION: granted=true'
fi

if [[ -s "$wifi" ]]; then
  require_file_regex "$wifi" wifi_enabled '^Wi-Fi is enabled$'
  require_file_regex "$wifi" wifi_l3_connected 'processed=L2ConnectedState org=L3ConnectedState'
fi

hash_check_status=fail
if [[ -s "$hash_manifest" ]]; then
  if (cd "$artifact_dir" && sha256sum -c "$(basename "$hash_manifest")" >/dev/null 2>&1); then
    hash_check_status=pass
  else
    failure_reasons+=(evidence_hash_check_failed)
  fi
fi

network_delivery_count="$(grep -Ec 'network provider received location\[[1-9][0-9]*\]' "$location" 2>/dev/null || true)"
fused_delivery_count="$(grep -Ec 'fused provider received location\[[1-9][0-9]*\]' "$location" 2>/dev/null || true)"

observed_regex() {
  local file="$1" regex="$2"
  if [[ ! -s "$file" ]]; then
    printf 'unknown'
  elif grep -Eq "$regex" "$file"; then
    printf 'yes'
  else
    printf 'no'
  fi
}

network_provider_ready=no
if grep -Eq '^      enabled=true$' <<<"$network_block" \
  && grep -Eq '^      allowed=true$' <<<"$network_block" \
  && grep -Eq '^      connected=true$' <<<"$network_block" \
  && grep -Eq 'com\.google\.android\.gms\[network_location_provider\]' <<<"$network_block" \
  && grep -Eq 'com\.google\.android\.location\.network\.NetworkLocationService@2' <<<"$network_block"; then
  network_provider_ready=yes
fi

network_last_location_present=no
if grep -Eq '^      last location=Location\[' <<<"$network_block" \
  && ! grep -Eq '^      last location=null$' <<<"$network_block"; then
  network_last_location_present=yes
fi

fused_provider_ready=no
if grep -Eq '^      enabled=true$' <<<"$fused_block" \
  && grep -Eq '^      allowed=true$' <<<"$fused_block" \
  && grep -Eq '^      connected=true$' <<<"$fused_block" \
  && grep -Eq 'com\.google\.android\.gms\[fused_location_provider\]' <<<"$fused_block" \
  && grep -Eq 'com\.google\.android\.location\.fused\.FusedLocationService@1' <<<"$fused_block"; then
  fused_provider_ready=yes
fi

fused_last_location_present=no
if grep -Eq '^      last location=Location\[' <<<"$fused_block" \
  && ! grep -Eq '^      last location=null$' <<<"$fused_block"; then
  fused_last_location_present=yes
fi

maps_appops_ready=no
if grep -Eq '(^| )COARSE_LOCATION: foreground$' <<<"$maps_appops" \
  && grep -Eq '^FINE_LOCATION: foreground$' <<<"$maps_appops"; then
  maps_appops_ready=yes
fi

maps_permissions_ready=no
if grep -Eq 'android\.permission\.ACCESS_FINE_LOCATION: granted=true' <<<"$maps_package" \
  && grep -Eq 'android\.permission\.ACCESS_COARSE_LOCATION: granted=true' <<<"$maps_package"; then
  maps_permissions_ready=yes
fi

gms_appops_ready=no
if grep -Eq '^COARSE_LOCATION: allow$' <<<"$gms_appops" \
  && grep -Eq '^FINE_LOCATION: allow(;|$)' <<<"$gms_appops" \
  && grep -Eq '^WIFI_SCAN: allow(;|$)' <<<"$gms_appops" \
  && grep -Eq '^FINE_LOCATION_SOURCE: allow(;|$)' <<<"$gms_appops"; then
  gms_appops_ready=yes
fi

wifi_ready=no
if [[ -s "$wifi" ]] \
  && grep -Eq '^Wi-Fi is enabled$' "$wifi" \
  && grep -Eq 'processed=L2ConnectedState org=L3ConnectedState' "$wifi"; then
  wifi_ready=yes
fi

classification=gpsless_location_runtime_evidence_check_pass
exit_code=0
if ((${#failure_reasons[@]})); then
  classification=gpsless_location_runtime_evidence_check_fail
  exit_code=10
fi
failure_reason_csv=none
if ((${#failure_reasons[@]})); then
  failure_reason_csv="$(IFS=,; printf '%s' "${failure_reasons[*]}")"
fi

cat <<EOF
classification=$classification
exit_code=$exit_code
artifact_dir=$artifact_dir
serial=$(android_value serial)
boot_completed=$(android_value boot_completed)
slot=$(android_value slot)
kernel_release=$(android_value kernel_release)
shell_uid=$(android_value shell_uid)
watch_seconds=$watch_seconds
watch_actual_seconds=$watch_actual_seconds
watch_tick_count=$watch_tick_count
post_watch_identity_continuity=$post_watch_identity_continuity
location_setting=$(observed_regex "$location" '^    Location Setting: true$')
location_feature_present=$(observed_regex "$features" '^feature:android\.hardware\.location$')
network_location_feature_present=$(observed_regex "$features" '^feature:android\.hardware\.location\.network$')
gps_gnss_feature_present=$(observed_regex "$features" '^feature:android\.hardware\.(location\.gps|gnss)(\.|$)')
gps_provider_present=$(observed_regex "$location" '^    gps provider:')
network_provider_enabled_allowed_connected=$network_provider_ready
network_last_location_present=$network_last_location_present
network_location_delivery_count=$network_delivery_count
fused_provider_enabled_allowed_connected=$fused_provider_ready
fused_last_location_present=$fused_last_location_present
fused_location_delivery_count=$fused_delivery_count
maps_coarse_fine_foreground=$maps_appops_ready
maps_runtime_permissions_granted=$maps_permissions_ready
gms_location_wifi_scan_appops_allowed=$gms_appops_ready
wifi_enabled_connected=$wifi_ready
hash_check_status=$hash_check_status
failure_reasons=$failure_reason_csv
human_maps_marker_observed=no
closure_scope=machine_provider_permission_feature_state_only
raw_location_privacy=sensitive_coordinates_may_be_present
device_operation=none
EOF

exit "$exit_code"
