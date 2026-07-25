#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_setupwizard_dual_flow_runtime_gate.sh --flow FLOW --output-dir DIR [options]

Options:
  --flow FLOW       gapps-first, lineage-first-pre-gapps,
                    lineage-first-post-gapps, or auto.
  --serial SERIAL   Target ADB serial (default: HA2C5K1V).
  --output-dir DIR  Host artifact directory (required).
  --pre-gapps-evidence-dir DIR
                    Required for lineage-first-post-gapps. Must be a passing
                    lineage-first-pre-gapps artifact from the same userdata
                    cycle.
  -h, --help        Show this help.

Read-only SetupWizard dual-flow gate for TB321FU.

It does not request adb root, clear logs, launch apps, press UI buttons, change
settings, install packages, reboot, flash, sideload, or write device storage.

Pass criteria are intentionally post-setup:
  - normal slot-A Android with boot completed;
  - GApps and Lineage SetupWizard package paths present;
  - device_provisioned=1 and user_setup_complete=1;
  - no current Android ResolverActivity;
  - no SetupWizard foreground re-entry after setup completion;
  - no Lineage WizardManager uriString crash signature in the current log;
  - /data/app exists with apk_data_file label;
  - for GApps-first, Google SetupWizard ACCESS_FINE_LOCATION is both granted
    and marked GRANTED_BY_DEFAULT;
  - lineage-first-pre-gapps proves setup complete while all Google packages
    are absent and records a hashed Android ID;
  - lineage-first-post-gapps requires that pre-GApps artifact and proves the
    hashed Android ID, Lineage version, and slot match the same userdata cycle;
    because Google SetupWizard is added only after setup is already complete,
    its main activity must be disabled and Launcher3 must remain HOME instead
    of requiring an unused setup-time location grant.

The package-install write-path is not attempted here because this gate is
read-only. DATA-APP-DIR-001 remains open until a separate authorized install
test succeeds.
USAGE
}

serial="HA2C5K1V"
flow=""
output_dir=""
pre_gapps_evidence_dir=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --flow)
      flow="${2:?missing --flow value}"
      shift 2
      ;;
    --serial)
      serial="${2:?missing --serial value}"
      shift 2
      ;;
    --output-dir)
      output_dir="${2:?missing --output-dir value}"
      shift 2
      ;;
    --pre-gapps-evidence-dir)
      pre_gapps_evidence_dir="${2:?missing --pre-gapps-evidence-dir value}"
      shift 2
      ;;
    -h|--help)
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

case "$flow" in
  gapps-first|lineage-first-pre-gapps|lineage-first-post-gapps|auto) ;;
  "")
    echo "--flow is required" >&2
    usage >&2
    exit 2
    ;;
  *)
    echo "unsupported --flow: $flow" >&2
    usage >&2
    exit 2
    ;;
esac

if [[ -z "$output_dir" ]]; then
  echo "--output-dir is required" >&2
  usage >&2
  exit 2
fi

mkdir -p "$output_dir"
adb=(/usr/bin/adb -s "$serial")

if [[ "$flow" == "lineage-first-post-gapps" && -z "$pre_gapps_evidence_dir" ]]; then
  {
    printf 'status=not_ready\n'
    printf 'classification=setupwizard_lineage_first_post_gapps_provenance_missing\n'
    printf 'flow=%s\n' "$flow"
    printf 'serial=%s\n' "$serial"
    printf 'reason=pre_gapps_evidence_dir_required\n'
  } > "$output_dir/summary.env"
  cat "$output_dir/summary.env"
  exit 10
fi

join_by() {
  local separator="$1"
  shift || true
  local IFS="$separator"
  echo "$*"
}

write_not_ready() {
  local state="$1"
  {
    printf 'status=not_ready\n'
    printf 'classification=setupwizard_dual_flow_runtime_gate_not_ready\n'
    printf 'reason=adb_state_not_device\n'
    printf 'flow=%s\n' "$flow"
    printf 'serial=%s\n' "$serial"
    printf 'adb_state=%s\n' "${state:-missing}"
  } > "$output_dir/summary.env"
}

device_sh() {
  "${adb[@]}" shell "$1" 2>&1 | tr -d '\r' || true
}

capture_shell() {
  local command="$1"
  local file="$2"
  timeout 30s "${adb[@]}" shell "$command" > "$file" 2>&1 || true
  perl -pi -e 's/\r$//' "$file"
}

state="$("${adb[@]}" get-state 2>/dev/null || true)"
if [[ "$state" != "device" ]]; then
  write_not_ready "$state"
  echo "SetupWizard dual-flow gate not ready: adb state is '${state:-missing}'" >&2
  exit 10
fi

failures=()
warnings=()

add_fail() {
  failures+=("$1")
}

add_warning() {
  warnings+=("$1")
}

count_matches() {
  local pattern="$1"
  shift
  { rg -i "$pattern" "$@" || true; } | wc -l | tr -d '[:space:]'
}

package_runtime_permission_state() {
  local package_name="$1"
  local permission_name="$2"
  device_sh "dumpsys package ${package_name} | sed -n '/runtime permissions:/,/install permissions:/p' | grep -m1 '${permission_name}:'" \
    | awk '
      BEGIN { state = "unknown" }
      /granted=true/ { state = "granted"; exit }
      /granted=false/ { state = "denied"; exit }
      END { print state }
    '
}

read_env_field() {
  local env_file="$1"
  local key="$2"
  awk -F= -v wanted="$key" '$1 == wanted {sub(/^[^=]*=/, ""); print; exit}' "$env_file"
}

package_runtime_permission_line() {
  local package_name="$1"
  local permission_name="$2"
  device_sh "dumpsys package ${package_name} | grep -m1 '${permission_name}:'"
}

boot_completed="$(device_sh 'getprop sys.boot_completed' | tail -n1)"
slot_suffix="$(device_sh 'getprop ro.boot.slot_suffix' | tail -n1)"
lineage_version="$(device_sh 'getprop ro.lineage.version' | tail -n1)"
uid_line="$(device_sh 'id' | tail -n1)"
device_provisioned="$(device_sh 'settings get global device_provisioned' | tail -n1)"
user_setup_complete="$(device_sh 'settings get secure user_setup_complete' | tail -n1)"
android_id_sha256="$(device_sh 'settings get secure android_id | sha256sum | cut -d" " -f1' | tail -n1)"
google_suw_location_permission="$(package_runtime_permission_state \
  com.google.android.setupwizard android.permission.ACCESS_FINE_LOCATION)"
google_suw_location_permission_line="$(package_runtime_permission_line \
  com.google.android.setupwizard android.permission.ACCESS_FINE_LOCATION)"
google_suw_location_granted_by_default="no"
google_suw_location_user_set="no"
if [[ "$google_suw_location_permission_line" == *"GRANTED_BY_DEFAULT"* ]]; then
  google_suw_location_granted_by_default="yes"
fi
if [[ "$google_suw_location_permission_line" == *"USER_SET"* ||
      "$google_suw_location_permission_line" == *"USER_FIXED"* ]]; then
  google_suw_location_user_set="yes"
fi
host_epoch="$(date +%s)"

{
  printf 'host_epoch=%s\n' "$host_epoch"
  printf 'boot_completed=%s\n' "$boot_completed"
  printf 'slot_suffix=%s\n' "$slot_suffix"
  printf 'lineage_version=%s\n' "$lineage_version"
  printf 'uid_line=%s\n' "$uid_line"
  printf 'device_provisioned=%s\n' "$device_provisioned"
  printf 'user_setup_complete=%s\n' "$user_setup_complete"
  printf 'android_id_sha256=%s\n' "$android_id_sha256"
  printf 'google_setupwizard_access_fine_location=%s\n' "$google_suw_location_permission"
  printf 'google_setupwizard_access_fine_location_granted_by_default=%s\n' \
    "$google_suw_location_granted_by_default"
  printf 'google_setupwizard_access_fine_location_user_set=%s\n' \
    "$google_suw_location_user_set"
} > "$output_dir/runtime_state.env"

capture_shell 'for p in com.google.android.gms com.android.vending com.google.android.gsf com.google.android.setupwizard org.lineageos.setupwizard; do path="$(pm path "$p" | head -n1)"; printf "%s=%s\n" "$p" "$path"; done' \
  "$output_dir/package_paths.txt"
capture_shell 'dumpsys activity activities | grep -E "mResumedActivity|mFocusedApp|topResumedActivity|ResolverActivity|setupwizard|SetupWizard" | head -200' \
  "$output_dir/activity_focus.txt"
capture_shell 'dumpsys window | grep -E "mCurrentFocus|mFocusedApp|ResolverActivity|setupwizard|SetupWizard" | head -200' \
  "$output_dir/window_focus.txt"
capture_shell 'dumpsys package com.google.android.setupwizard | grep -E "Package \[|ACCESS_FINE_LOCATION|granted=true|granted=false" | head -200' \
  "$output_dir/google_setupwizard_permissions.txt"
capture_shell 'dumpsys package com.google.android.setupwizard' \
  "$output_dir/google_setupwizard_package.txt"
capture_shell 'cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME' \
  "$output_dir/home_resolution.txt"
capture_shell 'if [ -d /data/app ]; then echo data_app_exists=yes; ls -ldZ /data/app; stat -c "mode=%a uid=%u gid=%g type=%F" /data/app 2>/dev/null || toybox stat -c "mode=%a uid=%u gid=%g type=%F" /data/app 2>/dev/null || true; else echo data_app_exists=no; ls -ldZ /data/app 2>&1 || true; fi' \
  "$output_dir/data_app_state.txt"

timeout 30s "${adb[@]}" logcat -b crash -d -v threadtime \
  > "$output_dir/crash_buffer.txt" 2>&1 || true
timeout 60s "${adb[@]}" logcat -b all -d -v threadtime 2>/dev/null \
  | rg -i 'org\.lineageos\.setupwizard|com\.google\.android\.setupwizard|WizardManager|WizardScript|NullPointerException: uriString|ResolverActivity|com\.android\.wizard\.NEXT|PackageInstaller|/data/app|ACCESS_FINE_LOCATION|WifiDialogActivity|android\.settings\.WIFI_SETTINGS' \
  > "$output_dir/setupwizard_signals.log" || true

foreground_focus_lines="$(
  {
    rg -h -i 'topResumedActivity|mResumedActivity|mFocusedApp=|mCurrentFocus=' \
      "$output_dir/activity_focus.txt" "$output_dir/window_focus.txt" || true
  } | rg -vi 'mLastWakeLock|launchedFromPackage|mPackageName' || true
)"
printf '%s\n' "$foreground_focus_lines" > "$output_dir/foreground_focus_lines.txt"

google_suw_main_activity_disabled="$(
  awk '
    /^    User 0:/ && !seen_user {
      seen_user = 1
      in_user = 1
      next
    }
    in_user && /disabledComponents:/ {
      in_disabled = 1
      next
    }
    in_user && in_disabled && /enabledComponents:/ {
      exit
    }
    in_user && in_disabled &&
        /com\.google\.android\.setupwizard\.SetupWizardActivity$/ {
      found = 1
    }
    END {
      print found ? "yes" : "no"
    }
  ' "$output_dir/google_setupwizard_package.txt"
)"
home_resolver="$(
  rg -o 'com\.[A-Za-z0-9._]+/[A-Za-z0-9._$]+' \
    "$output_dir/home_resolution.txt" | tail -n1 || true
)"
home_resolver="${home_resolver:-unknown}"
google_suw_location_requirement="advisory"
if [[ "$flow" == "gapps-first" ]]; then
  google_suw_location_requirement="required_for_setup_wifi"
elif [[ "$flow" == "lineage-first-pre-gapps" ]]; then
  google_suw_location_requirement="not_applicable_google_setupwizard_absent"
elif [[ "$flow" == "lineage-first-post-gapps" ]]; then
  google_suw_location_requirement="not_applicable_prior_setup_complete_main_disabled"
fi

require_package() {
  local package_name="$1"
  if ! rg -q "^${package_name}=package:" "$output_dir/package_paths.txt"; then
    add_fail "package_${package_name}_missing"
  fi
}

require_package_absent() {
  local package_name="$1"
  if rg -q "^${package_name}=package:" "$output_dir/package_paths.txt"; then
    add_fail "package_${package_name}_unexpectedly_present_before_gapps"
  fi
}

gapps_packages=(
  com.google.android.gms
  com.android.vending
  com.google.android.gsf
  com.google.android.setupwizard
)
gapps_package_count=0
for package_name in "${gapps_packages[@]}"; do
  if rg -q "^${package_name}=package:" "$output_dir/package_paths.txt"; then
    gapps_package_count=$((gapps_package_count + 1))
  fi
done

require_package org.lineageos.setupwizard
if [[ "$flow" == "lineage-first-pre-gapps" ]]; then
  for package_name in "${gapps_packages[@]}"; do
    require_package_absent "$package_name"
  done
else
  for package_name in "${gapps_packages[@]}"; do
    require_package "$package_name"
  done
fi

if [[ "$boot_completed" != "1" ]]; then
  add_fail "boot_not_completed"
fi
if [[ "$slot_suffix" != "_a" ]]; then
  add_fail "slot_not_a_actual_${slot_suffix:-missing}"
fi
if [[ "$device_provisioned" != "1" ]]; then
  add_fail "device_provisioned_not_1"
fi
if [[ "$user_setup_complete" != "1" ]]; then
  add_fail "user_setup_complete_not_1"
fi
if ! [[ "$android_id_sha256" =~ ^[0-9a-f]{64}$ ]]; then
  add_fail "android_id_sha256_invalid"
fi

if [[ "$flow" == "gapps-first" ]]; then
  if [[ "$google_suw_location_permission" != "granted" ]]; then
    add_fail "google_setupwizard_access_fine_location_not_granted"
  fi
  if [[ "$google_suw_location_granted_by_default" != "yes" ]]; then
    add_fail "google_setupwizard_access_fine_location_not_granted_by_default"
  fi
  if [[ "$google_suw_location_user_set" == "yes" ]]; then
    add_fail "google_setupwizard_access_fine_location_has_user_set_flag"
  fi
elif [[ "$flow" == "lineage-first-post-gapps" ]]; then
  if [[ "$google_suw_main_activity_disabled" != "yes" ]]; then
    add_fail "google_setupwizard_main_activity_not_disabled_after_prior_setup"
  fi
  if [[ "$home_resolver" != com.android.launcher3/* ]]; then
    add_fail "launcher3_not_home_after_post_gapps_actual_${home_resolver}"
  fi
  if [[ "$google_suw_location_user_set" == "yes" ]]; then
    add_fail "google_setupwizard_access_fine_location_has_user_set_flag"
  fi
elif [[ "$flow" == "lineage-first-pre-gapps" ]]; then
  if (( gapps_package_count != 0 )); then
    add_fail "gapps_packages_present_before_gapps_count_${gapps_package_count}"
  fi
elif [[ "$flow" == "auto" && "$google_suw_location_permission" != "granted" ]]; then
  add_warning "google_setupwizard_access_fine_location_not_granted_for_auto_flow"
fi

pre_gapps_provenance_status="not_applicable"
pre_gapps_android_id_sha256="not_applicable"
pre_gapps_lineage_version="not_applicable"
pre_gapps_slot_suffix="not_applicable"
if [[ "$flow" == "lineage-first-post-gapps" ]]; then
  pre_summary="$pre_gapps_evidence_dir/summary.env"
  pre_runtime="$pre_gapps_evidence_dir/runtime_state.env"
  pre_packages="$pre_gapps_evidence_dir/package_paths.txt"
  if [[ ! -f "$pre_summary" ]]; then
    add_fail "pre_gapps_summary_missing"
    pre_gapps_provenance_status="missing"
  else
    pre_status="$(read_env_field "$pre_summary" status)"
    pre_classification="$(read_env_field "$pre_summary" classification)"
    pre_flow="$(read_env_field "$pre_summary" flow)"
    pre_gapps_count="$(read_env_field "$pre_summary" gapps_package_count)"
    pre_setup_complete="$(read_env_field "$pre_summary" user_setup_complete)"
    pre_device_provisioned="$(read_env_field "$pre_summary" device_provisioned)"
    pre_gapps_android_id_sha256="$(read_env_field "$pre_summary" android_id_sha256)"
    pre_gapps_lineage_version="$(read_env_field "$pre_summary" lineage_version)"
    pre_gapps_slot_suffix="$(read_env_field "$pre_summary" slot_suffix)"
    pre_host_epoch="$(read_env_field "$pre_summary" host_epoch)"
    pre_gapps_provenance_status="checked"

    if [[ "$pre_status" != "pass" ||
          "$pre_classification" != "setupwizard_lineage_first_pre_gapps_gate_pass" ||
          "$pre_flow" != "lineage-first-pre-gapps" ]]; then
      add_fail "pre_gapps_summary_not_passing_pre_gapps_gate"
    fi
    if [[ "$pre_gapps_count" != "0" ]]; then
      add_fail "pre_gapps_summary_gapps_package_count_not_0"
    fi
    if [[ "$pre_setup_complete" != "1" || "$pre_device_provisioned" != "1" ]]; then
      add_fail "pre_gapps_summary_setup_not_complete"
    fi
    if [[ "$pre_gapps_android_id_sha256" != "$android_id_sha256" ]]; then
      add_fail "pre_post_android_id_hash_mismatch"
    fi
    if [[ "$pre_gapps_lineage_version" != "$lineage_version" ]]; then
      add_fail "pre_post_lineage_version_mismatch"
    fi
    if [[ "$pre_gapps_slot_suffix" != "$slot_suffix" ]]; then
      add_fail "pre_post_slot_suffix_mismatch"
    fi
    if ! [[ "$pre_host_epoch" =~ ^[0-9]+$ ]] || (( pre_host_epoch >= host_epoch )); then
      add_fail "pre_gapps_evidence_timestamp_not_before_post_gate"
    fi

    if [[ ! -f "$pre_runtime" ]]; then
      add_fail "pre_gapps_runtime_state_missing"
    else
      pre_runtime_android_id_sha256="$(read_env_field "$pre_runtime" android_id_sha256)"
      pre_runtime_lineage_version="$(read_env_field "$pre_runtime" lineage_version)"
      pre_runtime_slot_suffix="$(read_env_field "$pre_runtime" slot_suffix)"
      pre_runtime_setup_complete="$(read_env_field "$pre_runtime" user_setup_complete)"
      pre_runtime_device_provisioned="$(read_env_field "$pre_runtime" device_provisioned)"
      if [[ "$pre_runtime_android_id_sha256" != "$pre_gapps_android_id_sha256" ||
            "$pre_runtime_lineage_version" != "$pre_gapps_lineage_version" ||
            "$pre_runtime_slot_suffix" != "$pre_gapps_slot_suffix" ||
            "$pre_runtime_setup_complete" != "1" ||
            "$pre_runtime_device_provisioned" != "1" ]]; then
        add_fail "pre_gapps_runtime_state_summary_mismatch"
      fi
    fi

    if [[ ! -f "$pre_packages" ]]; then
      add_fail "pre_gapps_package_paths_missing"
    else
      if ! rg -q '^org\.lineageos\.setupwizard=package:' "$pre_packages"; then
        add_fail "pre_gapps_lineage_setupwizard_path_missing"
      fi
      if rg -q '^(com\.google\.android\.gms|com\.android\.vending|com\.google\.android\.gsf|com\.google\.android\.setupwizard)=package:' \
          "$pre_packages"; then
        add_fail "pre_gapps_package_paths_contain_google_package"
      fi
    fi
  fi
fi

if printf '%s\n' "$foreground_focus_lines" | rg -q 'ResolverActivity'; then
  add_fail "resolver_activity_currently_visible"
fi

if [[ "$device_provisioned" == "1" && "$user_setup_complete" == "1" ]] &&
    printf '%s\n' "$foreground_focus_lines" | rg -qi 'setupwizard|SetupWizard'; then
  add_fail "setupwizard_foreground_after_setup_complete"
fi

if rg -qi 'NullPointerException: uriString|WizardScript\.loadFromUri|WizardManager\.checkNextAction|Process: org\.lineageos\.setupwizard' \
    "$output_dir/crash_buffer.txt" "$output_dir/setupwizard_signals.log"; then
  add_fail "lineage_setupwizard_wizardmanager_crash_signal"
fi

if rg -qi 'ResolverActivity' "$output_dir/setupwizard_signals.log"; then
  add_fail "resolver_activity_signal_in_setupwizard_log"
fi

if rg -qi 'PackageInstaller.*No such file|/data/app/vmdl.*No such file|/data/app.*ENOENT' \
    "$output_dir/setupwizard_signals.log"; then
  add_fail "packageinstaller_data_app_enoent_signal"
fi

if ! rg -q '^data_app_exists=yes$' "$output_dir/data_app_state.txt"; then
  add_fail "data_app_missing"
elif ! rg -q 'u:object_r:apk_data_file:s0' "$output_dir/data_app_state.txt"; then
  add_fail "data_app_label_not_apk_data_file"
fi

lineage_crash_signal_count="$(count_matches 'NullPointerException: uriString|WizardScript\.loadFromUri|WizardManager\.checkNextAction|Process: org\.lineageos\.setupwizard' \
  "$output_dir/crash_buffer.txt" "$output_dir/setupwizard_signals.log")"
resolver_signal_count="$(count_matches 'ResolverActivity' \
  "$output_dir/activity_focus.txt" "$output_dir/window_focus.txt" "$output_dir/setupwizard_signals.log")"
packageinstaller_enoent_count="$(count_matches 'PackageInstaller.*No such file|/data/app/vmdl.*No such file|/data/app.*ENOENT' \
  "$output_dir/setupwizard_signals.log")"

fail_count="${#failures[@]}"
warning_count="${#warnings[@]}"
classification="setupwizard_dual_flow_runtime_gate_pass"
status="pass"
if [[ "$flow" == "lineage-first-pre-gapps" ]]; then
  classification="setupwizard_lineage_first_pre_gapps_gate_pass"
elif [[ "$flow" == "lineage-first-post-gapps" ]]; then
  classification="setupwizard_lineage_first_post_gapps_gate_pass"
fi
if (( fail_count > 0 )); then
  classification="setupwizard_dual_flow_runtime_gate_fail"
  status="fail"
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
  printf 'status=%s\n' "$status"
  printf 'classification=%s\n' "$classification"
  printf 'flow=%s\n' "$flow"
  printf 'serial=%s\n' "$serial"
  printf 'adb_state=%s\n' "$state"
  printf 'host_epoch=%s\n' "$host_epoch"
  printf 'boot_completed=%s\n' "$boot_completed"
  printf 'slot_suffix=%s\n' "$slot_suffix"
  printf 'lineage_version=%s\n' "$lineage_version"
  printf 'device_provisioned=%s\n' "$device_provisioned"
  printf 'user_setup_complete=%s\n' "$user_setup_complete"
  printf 'android_id_sha256=%s\n' "$android_id_sha256"
  printf 'gapps_package_count=%s\n' "$gapps_package_count"
  printf 'google_setupwizard_access_fine_location=%s\n' "$google_suw_location_permission"
  printf 'google_setupwizard_access_fine_location_granted_by_default=%s\n' \
    "$google_suw_location_granted_by_default"
  printf 'google_setupwizard_access_fine_location_user_set=%s\n' \
    "$google_suw_location_user_set"
  printf 'google_setupwizard_access_fine_location_requirement=%s\n' \
    "$google_suw_location_requirement"
  printf 'google_setupwizard_main_activity_disabled=%s\n' \
    "$google_suw_main_activity_disabled"
  printf 'home_resolver=%s\n' "$home_resolver"
  printf 'pre_gapps_evidence_dir=%s\n' "${pre_gapps_evidence_dir:-not_applicable}"
  printf 'pre_gapps_provenance_status=%s\n' "$pre_gapps_provenance_status"
  printf 'pre_gapps_android_id_sha256=%s\n' "$pre_gapps_android_id_sha256"
  printf 'pre_gapps_lineage_version=%s\n' "$pre_gapps_lineage_version"
  printf 'pre_gapps_slot_suffix=%s\n' "$pre_gapps_slot_suffix"
  printf 'lineage_crash_signal_count=%s\n' "$lineage_crash_signal_count"
  printf 'resolver_signal_count=%s\n' "$resolver_signal_count"
  printf 'packageinstaller_enoent_count=%s\n' "$packageinstaller_enoent_count"
  printf 'package_install_write_path_test=not_performed_readonly_gate\n'
  printf 'fail_count=%s\n' "$fail_count"
  printf 'warning_count=%s\n' "$warning_count"
  printf 'fail_reasons=%s\n' "$fail_reasons"
  printf 'warning_reasons=%s\n' "$warning_reasons"
} > "$output_dir/summary.env"

cat "$output_dir/summary.env"

if (( fail_count > 0 )); then
  exit 11
fi
