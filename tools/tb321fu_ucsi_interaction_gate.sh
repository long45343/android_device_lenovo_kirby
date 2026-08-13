#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
scenario=all
artifact_dir=""
window_seconds=35
wait_seconds=180
candidate_vendor_image=""
candidate_odm_image=""
candidate_vbmeta_image=""
carrier_flash_manifest=""
ucsi_policy_cil=""
expected_vendor_fingerprint=""
expected_slot=_a
expected_ucsi_context='u:object_r:sysfs_wakeup:s0'
dry_run=0

usage() {
  cat <<'EOF'
Usage: tb321fu_ucsi_interaction_gate.sh [options]

Options:
  --serial SERIAL       Target adb serial. Default: HA2C5K1V.
  --scenario NAME       all, baseline, suspend-resume, folio-close-open, or
                        usb-attach-detach. Default: all.
  --artifact-dir DIR    Evidence output directory.
  --window-seconds N    Human-action window. Default: 35; minimum: 20.
  --wait-seconds N      ADB return timeout after an action. Default: 180.
  --candidate-vendor-image FILE
  --candidate-odm-image FILE
  --candidate-vbmeta-image FILE
                        Exact coherent carrier images whose hashes bind the run.
  --carrier-flash-manifest FILE
                        Immutable manifest that binds the exact vendor, ODM and
                        flashed Phase3 vbmeta paths and hashes. Required.
  --ucsi-policy-cil FILE
                        checkpolicy-decompiled ODM policy proof. Required for
                        the post-fix contract; omitted for the generic control.
  --expected-vendor-fingerprint VALUE
                        Required live ro.vendor.build.fingerprint value.
  --expected-slot _a|_b Required live slot. Default: _a.
  --expect-generic-negative-control
                        Require the old generic sysfs label. Baseline-only.
  --dry-run             Print the plan without contacting the device.
  -h, --help            Show this help.

The script is read-only from Android's perspective. It never uses adb root,
reboots, changes properties, clears logs, flashes, wipes, or reads FRP. The
operator physically performs the requested sleep/folio/USB-C actions. A pass is
machine evidence only and still requires the operator's recorded observation.
On TB321FU the wired-ADB port physically interferes with closing the folio, so
the folio scenario explicitly permits a temporary cable disconnect and waits
for the same boot to return before collecting its after snapshot.
EOF
}

while (($#)); do
  case "$1" in
    --serial) serial="${2:?missing --serial value}"; shift 2 ;;
    --scenario) scenario="${2:?missing --scenario value}"; shift 2 ;;
    --artifact-dir) artifact_dir="${2:?missing --artifact-dir value}"; shift 2 ;;
    --window-seconds) window_seconds="${2:?missing --window-seconds value}"; shift 2 ;;
    --wait-seconds) wait_seconds="${2:?missing --wait-seconds value}"; shift 2 ;;
    --candidate-vendor-image) candidate_vendor_image="${2:?missing value}"; shift 2 ;;
    --candidate-odm-image) candidate_odm_image="${2:?missing value}"; shift 2 ;;
    --candidate-vbmeta-image) candidate_vbmeta_image="${2:?missing value}"; shift 2 ;;
    --carrier-flash-manifest) carrier_flash_manifest="${2:?missing value}"; shift 2 ;;
    --ucsi-policy-cil) ucsi_policy_cil="${2:?missing value}"; shift 2 ;;
    --expected-vendor-fingerprint) expected_vendor_fingerprint="${2:?missing value}"; shift 2 ;;
    --expected-slot) expected_slot="${2:?missing value}"; shift 2 ;;
    --expect-generic-negative-control)
      expected_ucsi_context='u:object_r:sysfs:s0'
      shift
      ;;
    --dry-run) dry_run=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$scenario" in
  all|baseline|suspend-resume|folio-close-open|usb-attach-detach) ;;
  *) echo "Unsupported --scenario: $scenario" >&2; exit 2 ;;
esac
for value_name in window_seconds wait_seconds; do
  value="${!value_name}"
  [[ "$value" =~ ^[0-9]+$ ]] || { echo "--${value_name//_/-} must be an integer" >&2; exit 2; }
done
(( window_seconds >= 20 && wait_seconds >= 30 )) || {
  echo "Require window-seconds >= 20 and wait-seconds >= 30" >&2
  exit 2
}
[[ "$expected_slot" == _a || "$expected_slot" == _b ]] || {
  echo "--expected-slot must be _a or _b" >&2
  exit 2
}
if [[ "$expected_ucsi_context" == 'u:object_r:sysfs:s0' && "$scenario" != baseline ]]; then
  echo "--expect-generic-negative-control is baseline-only" >&2
  exit 2
fi
if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/tb321fu_ucsi_interaction_${scenario}_$(date +%Y%m%d_%H%M%S)"
fi

if (( dry_run )); then
  printf 'dry_run=1\nserial=%s\nscenario=%s\nartifact_dir=%s\n' \
    "$serial" "$scenario" "$artifact_dir"
  printf 'window_seconds=%s\nwait_seconds=%s\nexpected_slot=%s\n' \
    "$window_seconds" "$wait_seconds" "$expected_slot"
  printf 'expected_ucsi_context=%s\nexpected_vendor_fingerprint=%s\n' \
    "$expected_ucsi_context" "${expected_vendor_fingerprint:-missing}"
  printf 'candidate_vendor_image=%s\ncandidate_odm_image=%s\ncandidate_vbmeta_image=%s\n' \
    "${candidate_vendor_image:-missing}" "${candidate_odm_image:-missing}" \
    "${candidate_vbmeta_image:-missing}"
  printf 'carrier_flash_manifest=%s\n' "${carrier_flash_manifest:-missing}"
  printf 'ucsi_policy_cil=%s\n' "${ucsi_policy_cil:-not_required}"
  printf 'device_mutation=none_script_read_only_operator_physical_actions\n'
  exit 0
fi

for image_name in candidate_vendor_image candidate_odm_image candidate_vbmeta_image; do
  image_path="${!image_name}"
  [[ -n "$image_path" && -f "$image_path" ]] || {
    echo "--${image_name//_/-} must name an existing regular file" >&2
    exit 2
  }
  printf -v "$image_name" '%s' "$(realpath "$image_path")"
done
candidate_vendor_sha256="$(sha256sum "$candidate_vendor_image" | awk '{print $1}')"
candidate_odm_sha256="$(sha256sum "$candidate_odm_image" | awk '{print $1}')"
candidate_vbmeta_sha256="$(sha256sum "$candidate_vbmeta_image" | awk '{print $1}')"

[[ -n "$carrier_flash_manifest" && -f "$carrier_flash_manifest" ]] || {
  echo "--carrier-flash-manifest must name an existing immutable manifest" >&2
  exit 2
}
carrier_flash_manifest="$(realpath "$carrier_flash_manifest")"
carrier_flash_manifest_sha256="$(sha256sum "$carrier_flash_manifest" | awk '{print $1}')"
carrier_flash_manifest_dir="$(dirname "$carrier_flash_manifest")"

manifest_value_exact() {
  local key="$1" values count
  values="$(awk -F= -v key="$key" '$1 == key {sub(/^[^=]*=/, ""); print}' "$carrier_flash_manifest")"
  count="$(printf '%s\n' "$values" | sed '/^$/d' | wc -l)"
  [[ "$count" == 1 ]] || return 1
  printf '%s\n' "$values"
}

manifest_expect() {
  local key="$1" expected="$2" actual
  actual="$(manifest_value_exact "$key")" || {
    echo "Carrier manifest must contain exactly one $key entry" >&2
    exit 2
  }
  [[ "$actual" == "$expected" ]] || {
    echo "Carrier manifest $key mismatch: expected $expected, got $actual" >&2
    exit 2
  }
}

manifest_expect serial "$serial"
manifest_expect target_slot "${expected_slot#_}"
manifest_expect write_count 3
manifest_expect write_1_partition "vendor${expected_slot}"
manifest_expect write_2_partition "odm${expected_slot}"
manifest_expect write_3_partition "vbmeta${expected_slot}"
manifest_expect write_1_sha256 "$candidate_vendor_sha256"
manifest_expect write_2_sha256 "$candidate_odm_sha256"
manifest_expect write_3_sha256 "$candidate_vbmeta_sha256"
manifest_expect write_order "vendor${expected_slot},odm${expected_slot},vbmeta${expected_slot}"
manifest_expect vbmeta_written_last yes

for binding in \
  "write_1_image:$candidate_vendor_image" \
  "write_2_image:$candidate_odm_image" \
  "write_3_image:$candidate_vbmeta_image"; do
  manifest_key="${binding%%:*}"
  expected_image_path="${binding#*:}"
  manifest_image_entry="$(manifest_value_exact "$manifest_key")" || {
    echo "Carrier manifest must contain exactly one $manifest_key entry" >&2
    exit 2
  }
  [[ "$manifest_image_entry" != /* ]] || {
    echo "Carrier manifest $manifest_key must be relative to the manifest" >&2
    exit 2
  }
  manifest_image_path="$(realpath "$carrier_flash_manifest_dir/$manifest_image_entry" 2>/dev/null || true)"
  [[ "$manifest_image_path" == "$expected_image_path" ]] || {
    echo "Carrier manifest $manifest_key does not bind the supplied candidate path" >&2
    exit 2
  }
done

if [[ "$expected_ucsi_context" == 'u:object_r:sysfs_wakeup:s0' ]]; then
  [[ -n "$ucsi_policy_cil" && -f "$ucsi_policy_cil" ]] || {
    echo "--ucsi-policy-cil must name an existing post-fix policy proof" >&2
    exit 2
  }
  ucsi_policy_cil="$(realpath "$ucsi_policy_cil")"
  ucsi_policy_prefix='/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/power_supply/ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2'
  [[ "$(grep -Fc "(genfscon sysfs \"$ucsi_policy_prefix/wakeup\" (u object_r sysfs_wakeup" "$ucsi_policy_cil" || true)" == 1 ]] || {
    echo "UCSI policy proof lacks one exact stable wakeup prefix" >&2
    exit 2
  }
  [[ "$(grep -Ec "$ucsi_policy_prefix/wakeup[0-9]+" "$ucsi_policy_cil" || true)" == 0 ]] || {
    echo "UCSI policy proof still contains a numbered wakeup path" >&2
    exit 2
  }
  for sibling in type online; do
    [[ "$(grep -Fc "(genfscon sysfs \"$ucsi_policy_prefix/$sibling\" (u object_r sysfs_batteryinfo" "$ucsi_policy_cil" || true)" == 1 ]] || {
      echo "UCSI policy proof lacks the exact $sibling sibling override" >&2
      exit 2
    }
  done
  ucsi_policy_cil_sha256="$(sha256sum "$ucsi_policy_cil" | awk '{print $1}')"
else
  [[ -z "$ucsi_policy_cil" ]] || {
    echo "--ucsi-policy-cil is not accepted for the generic negative control" >&2
    exit 2
  }
  ucsi_policy_cil_sha256=not_required
fi
[[ -n "$expected_vendor_fingerprint" ]] || {
  echo "--expected-vendor-fingerprint is required" >&2
  exit 2
}

adb_cmd=(adb -s "$serial")
ucsi_root='/sys/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/power_supply/ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2'

adb_value() {
  "${adb_cmd[@]}" shell "$@" 2>/dev/null | tr -d '\r' || true
}

wait_for_adb() {
  local expected_boot_id="$1"
  local second state boot_id complete
  for second in $(seq 0 "$wait_seconds"); do
    state="$("${adb_cmd[@]}" get-state 2>/dev/null | tr -d '\r' || true)"
    if [[ "$state" == device ]]; then
      boot_id="$(adb_value cat /proc/sys/kernel/random/boot_id)"
      complete="$(adb_value getprop sys.boot_completed)"
      if [[ "$boot_id" == "$expected_boot_id" && "$complete" == 1 ]]; then
        return 0
      fi
    fi
    sleep 1
  done
  return 1
}

collect_snapshot() {
  local tag="$1"
  local phase_dir="$artifact_dir/$tag" running_start_count running_stop_count
  local kwl_line_count kwl_tail kwl_time_ms kwl_count kwl_current_ms kwl_max_ms
  local checkin_capture_start checkin_capture_end
  mkdir -p "$phase_dir"
  "${adb_cmd[@]}" shell "
root='$ucsi_root'
read_or_unknown() {
  value=\$(cat \"\$1\" 2>/dev/null) || value=unknown
  [ -n \"\$value\" ] || value=unknown
  printf '%s\\n' \"\$value\"
}
context_or_unknown() {
  value=\$(ls -Zd \"\$1\" 2>/dev/null | awk '{print \$1}') || value=unknown
  [ -n \"\$value\" ] || value=unknown
  printf '%s\\n' \"\$value\"
}
inode_or_unknown() {
  value=\$(stat -c '%i' \"\$1\" 2>/dev/null) || value=unknown
  [ -n \"\$value\" ] || value=unknown
  printf '%s\\n' \"\$value\"
}
mode_or_unknown() {
  value=\$(stat -c '%a' \"\$1\" 2>/dev/null) || value=unknown
  [ -n \"\$value\" ] || value=unknown
  printf '%s\\n' \"\$value\"
}
printf 'timestamp='; date -Iseconds
printf 'boot_id='; read_or_unknown /proc/sys/kernel/random/boot_id
printf 'serialno='; getprop ro.serialno
printf 'boot_completed='; getprop sys.boot_completed
printf 'slot='; getprop ro.boot.slot_suffix
printf 'vendor_build_fingerprint='; getprop ro.vendor.build.fingerprint
printf 'adb_uid='; id -u
printf 'selinux='; getenforce
printf 'system_suspend_pid='; pidof android.system.suspend-service 2>/dev/null || printf 'unknown\n'
printf 'system_suspend_binder_found='
if service check android.system.suspend.ISystemSuspend/default 2>/dev/null | grep -Fq 'found'; then printf '1\n'; else printf '0\n'; fi
printf 'uptime='; read_or_unknown /proc/uptime
printf 'suspend_success='; read_or_unknown /sys/power/suspend_stats/success
value=\$(dumpsys power 2>/dev/null | sed -n 's/^  mWakefulness=\([^[:space:]]*\).*$/\1/p' | head -n 1)
[ -n "\$value" ] || value=unknown
printf 'power_wakefulness=%s\\n' "\$value"
value=\$(dumpsys power 2>/dev/null | sed -n 's/^  mLastSleepTime=\([0-9][0-9]*\).*$/\1/p' | head -n 1)
[ -n "\$value" ] || value=unknown
printf 'power_last_sleep_time_ms=%s\\n' "\$value"
value=\$(dumpsys power 2>/dev/null | sed -n 's/^  mLastWakeTime=\([0-9][0-9]*\).*$/\1/p' | head -n 1)
[ -n "\$value" ] || value=unknown
printf 'power_last_wake_time_ms=%s\\n' "\$value"
value=\$(dumpsys power 2>/dev/null | sed -n 's/^  mLastSleepReason=//p' | head -n 1)
[ -n "\$value" ] || value=unknown
printf 'power_last_sleep_reason=%s\\n' "\$value"
printf 'kernel_post_boot='; getprop init.svc.kernel-post-boot
printf 'mem_sleep='; read_or_unknown /sys/power/mem_sleep
for spec in 0:556800 2:614400 5:499200 7:672000; do
  policy=\${spec%%:*}
  printf 'policy%s_governor=' \"\$policy\"
  read_or_unknown \"/sys/devices/system/cpu/cpufreq/policy\${policy}/scaling_governor\"
  printf 'policy%s_min=' \"\$policy\"
  read_or_unknown \"/sys/devices/system/cpu/cpufreq/policy\${policy}/scaling_min_freq\"
done
printf 'ucsi_root_context='; context_or_unknown \"\$root\"
printf 'ucsi_negative_uevent_context='; context_or_unknown \"\$root/uevent\"
printf 'ucsi_negative_uevent_present='
if ls -a \"\$root\" 2>/dev/null | grep -Fxq uevent; then printf '1\\n'; else printf '0\\n'; fi
for entry in \"\$root\"/wakeup*; do
  [ -e \"\$entry\" ] || [ -L \"\$entry\" ] || continue
  printf 'ucsi_wakeup_entry=%s\\n' \"\$entry\"
done
for path in \"\$root\"/wakeup[0-9]*; do
  [ -e \"\$path\" ] || continue
  printf 'ucsi_path=%s\\n' \"\$path\"
  printf 'ucsi_dir_context='; context_or_unknown \"\$path\"
  printf 'ucsi_dir_inode='; inode_or_unknown \"\$path\"
  printf 'ucsi_dir_mode='; mode_or_unknown \"\$path\"
  for child in name active_count event_count active_time_ms total_time_ms max_time_ms last_change_ms; do
    printf 'ucsi_child_%s_context=' \"\$child\"
    context_or_unknown \"\$path/\$child\"
    printf 'ucsi_child_%s_inode=' \"\$child\"
    inode_or_unknown \"\$path/\$child\"
    printf 'ucsi_stat_%s=' \"\$child\"
    read_or_unknown \"\$path/\$child\"
  done
done
for sibling in type online; do
  printf 'ucsi_sibling_%s_context=' \"\$sibling\"
  context_or_unknown \"\$root/\$sibling\"
  printf 'ucsi_sibling_%s_value=' \"\$sibling\"
  read_or_unknown \"\$root/\$sibling\"
done
" > "$phase_dir/snapshot.env" 2>&1 || true
  tr -d '\r' < "$phase_dir/snapshot.env" > "$phase_dir/snapshot.env.tmp"
  mv "$phase_dir/snapshot.env.tmp" "$phase_dir/snapshot.env"
  "${adb_cmd[@]}" shell logcat -b crash -v epoch -d > "$phase_dir/logcat_crash.txt" 2>&1 || true
  tr -d '\r' < "$phase_dir/logcat_crash.txt" > "$phase_dir/logcat_crash.txt.tmp"
  mv "$phase_dir/logcat_crash.txt.tmp" "$phase_dir/logcat_crash.txt"
  "${adb_cmd[@]}" shell dumpsys batterystats --history > "$phase_dir/batterystats_history.txt" 2>&1 || true
  tr -d '\r' < "$phase_dir/batterystats_history.txt" > "$phase_dir/batterystats_history.txt.tmp"
  mv "$phase_dir/batterystats_history.txt.tmp" "$phase_dir/batterystats_history.txt"
  running_start_count="$(grep -Ec '(^|[[:space:]])\+running([[:space:]]|$)' "$phase_dir/batterystats_history.txt" 2>/dev/null || true)"
  running_stop_count="$(grep -Ec '(^|[[:space:]])-running([[:space:]]|$)' "$phase_dir/batterystats_history.txt" 2>/dev/null || true)"
  checkin_capture_start="$(date -Is)"
  printf '%s\n' "$checkin_capture_start" > "$phase_dir/batterystats_checkin_capture_start.txt"
  "${adb_cmd[@]}" shell dumpsys batterystats --checkin > "$phase_dir/batterystats_checkin.txt" 2>&1 || true
  checkin_capture_end="$(date -Is)"
  printf '%s\n' "$checkin_capture_end" > "$phase_dir/batterystats_checkin_capture_end.txt"
  tr -d '\r' < "$phase_dir/batterystats_checkin.txt" > "$phase_dir/batterystats_checkin.txt.tmp"
  mv "$phase_dir/batterystats_checkin.txt.tmp" "$phase_dir/batterystats_checkin.txt"
  kwl_line_count="$(grep -Fc ',kwl,"ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2",' "$phase_dir/batterystats_checkin.txt" 2>/dev/null || true)"
  kwl_tail="$(sed -n 's/^.*,"ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2",//p' "$phase_dir/batterystats_checkin.txt" | head -n 1)"
  IFS=, read -r kwl_time_ms kwl_count kwl_current_ms kwl_max_ms _ <<< "$kwl_tail"
  {
    printf 'batterystats_running_start_count=%s\n' "$running_start_count"
    printf 'batterystats_running_stop_count=%s\n' "$running_stop_count"
    printf 'ucsi_batterystats_kwl_line_count=%s\n' "$kwl_line_count"
    printf 'ucsi_batterystats_kwl_time_ms=%s\n' "${kwl_time_ms:-unknown}"
    printf 'ucsi_batterystats_kwl_count=%s\n' "${kwl_count:-unknown}"
    printf 'ucsi_batterystats_kwl_current_ms=%s\n' "${kwl_current_ms:-unknown}"
    printf 'ucsi_batterystats_kwl_max_ms=%s\n' "${kwl_max_ms:-unknown}"
    printf 'batterystats_checkin_capture_start=%s\n' "$checkin_capture_start"
    printf 'batterystats_checkin_capture_end=%s\n' "$checkin_capture_end"
  } >> "$phase_dir/snapshot.env"
}

read_key() {
  local file="$1" key="$2"
  awk -F= -v key="$key" '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$file"
}

power_policy_expected_count() {
  local file="$1" count=0
  grep -Fxq 'kernel_post_boot=stopped' "$file" && count=$((count + 1))
  grep -Fxq 'mem_sleep=[s2idle] deep' "$file" && count=$((count + 1))
  grep -Fxq 'policy0_governor=walt' "$file" && count=$((count + 1))
  grep -Fxq 'policy0_min=556800' "$file" && count=$((count + 1))
  grep -Fxq 'policy2_governor=walt' "$file" && count=$((count + 1))
  grep -Fxq 'policy2_min=614400' "$file" && count=$((count + 1))
  grep -Fxq 'policy5_governor=walt' "$file" && count=$((count + 1))
  grep -Fxq 'policy5_min=499200' "$file" && count=$((count + 1))
  grep -Fxq 'policy7_governor=walt' "$file" && count=$((count + 1))
  grep -Fxq 'policy7_min=672000' "$file" && count=$((count + 1))
  printf '%s\n' "$count"
}

evaluate_snapshot() {
  local tag="$1"
  local phase_dir="$artifact_dir/$tag" file="$artifact_dir/$tag/snapshot.env"
  local failures=0 path_count entry_count context_count inode_count sibling_count
  local numeric_stat_count root_context uevent_context uevent_present path exact_set=0 index=unknown
  local stat_name
  local child_unknown_context_count child_unknown_inode_count stat_unknown_count dir_context dir_mode
  local system_suspend_pid system_suspend_binder_found
  local kwl_line_count kwl_time_ms kwl_count kwl_current_ms kwl_max_ms
  local power_wakefulness power_last_sleep_time_ms power_last_wake_time_ms power_last_sleep_reason
  path_count="$(grep -Ec '^ucsi_path=.*/wakeup[0-9]+$' "$file" 2>/dev/null || true)"
  entry_count="$(grep -Ec '^ucsi_wakeup_entry=' "$file" 2>/dev/null || true)"
  context_count="$(grep -Ec "^ucsi_(dir|child_[^=]+)_context=${expected_ucsi_context}$" "$file" 2>/dev/null || true)"
  inode_count="$(grep -Ec '^ucsi_(dir|child_[^=]+)_inode=[0-9]+$' "$file" 2>/dev/null || true)"
  sibling_count="$(grep -Ec '^ucsi_sibling_(type|online)_context=u:object_r:sysfs_batteryinfo:s0$' "$file" 2>/dev/null || true)"
  numeric_stat_count="$(grep -Ec '^ucsi_stat_(active_count|event_count|active_time_ms|total_time_ms|max_time_ms|last_change_ms)=[0-9]+$' "$file" 2>/dev/null || true)"
  child_unknown_context_count="$(grep -Ec '^ucsi_child_[^=]+_context=unknown$' "$file" 2>/dev/null || true)"
  child_unknown_inode_count="$(grep -Ec '^ucsi_child_[^=]+_inode=unknown$' "$file" 2>/dev/null || true)"
  stat_unknown_count="$(grep -Ec '^ucsi_stat_[^=]+=unknown$' "$file" 2>/dev/null || true)"
  dir_context="$(read_key "$file" ucsi_dir_context)"
  dir_mode="$(read_key "$file" ucsi_dir_mode)"
  system_suspend_pid="$(read_key "$file" system_suspend_pid)"
  system_suspend_binder_found="$(read_key "$file" system_suspend_binder_found)"
  kwl_line_count="$(read_key "$file" ucsi_batterystats_kwl_line_count)"
  kwl_time_ms="$(read_key "$file" ucsi_batterystats_kwl_time_ms)"
  kwl_count="$(read_key "$file" ucsi_batterystats_kwl_count)"
  kwl_current_ms="$(read_key "$file" ucsi_batterystats_kwl_current_ms)"
  kwl_max_ms="$(read_key "$file" ucsi_batterystats_kwl_max_ms)"
  stat_name="$(read_key "$file" ucsi_stat_name)"
  power_wakefulness="$(read_key "$file" power_wakefulness)"
  power_last_sleep_time_ms="$(read_key "$file" power_last_sleep_time_ms)"
  power_last_wake_time_ms="$(read_key "$file" power_last_wake_time_ms)"
  power_last_sleep_reason="$(read_key "$file" power_last_sleep_reason)"
  root_context="$(read_key "$file" ucsi_root_context)"
  uevent_context="$(read_key "$file" ucsi_negative_uevent_context)"
  uevent_present="$(read_key "$file" ucsi_negative_uevent_present)"
  if (( path_count == 1 )); then
    path="$(read_key "$file" ucsi_path)"
    [[ "$path" =~ /wakeup([0-9]+)$ ]] && index="${BASH_REMATCH[1]}"
    if (( entry_count == 1 )) && grep -Fxq "ucsi_wakeup_entry=$path" "$file"; then
      exact_set=1
    fi
  fi
  [[ "$(read_key "$file" serialno)" == "$serial" ]] || failures=$((failures + 1))
  [[ "$(read_key "$file" boot_completed)" == 1 ]] || failures=$((failures + 1))
  [[ "$(read_key "$file" slot)" == "$expected_slot" ]] || failures=$((failures + 1))
  [[ "$(read_key "$file" vendor_build_fingerprint)" == "$expected_vendor_fingerprint" ]] || failures=$((failures + 1))
  [[ "$(read_key "$file" adb_uid)" == 2000 ]] || failures=$((failures + 1))
  [[ "$(read_key "$file" selinux)" == Enforcing ]] || failures=$((failures + 1))
  [[ "$system_suspend_pid" =~ ^[0-9]+$ ]] || failures=$((failures + 1))
  [[ "$system_suspend_binder_found" == 1 ]] || failures=$((failures + 1))
  [[ "$kwl_line_count" == 1 ]] || failures=$((failures + 1))
  [[ "$kwl_time_ms" =~ ^[0-9]+$ && "$kwl_count" =~ ^[0-9]+$ ]] || failures=$((failures + 1))
  [[ "$kwl_current_ms" =~ ^-?[0-9]+$ && "$kwl_max_ms" =~ ^-?[0-9]+$ ]] || failures=$((failures + 1))
  [[ "$(read_key "$file" batterystats_running_start_count)" =~ ^[0-9]+$ ]] || failures=$((failures + 1))
  [[ "$(read_key "$file" batterystats_running_stop_count)" =~ ^[0-9]+$ ]] || failures=$((failures + 1))
  [[ "$power_wakefulness" =~ ^(Awake|Asleep|Dozing)$ ]] || failures=$((failures + 1))
  [[ "$power_last_sleep_time_ms" =~ ^[0-9]+$ ]] || failures=$((failures + 1))
  [[ "$power_last_wake_time_ms" =~ ^[0-9]+$ ]] || failures=$((failures + 1))
  [[ -n "$power_last_sleep_reason" && "$power_last_sleep_reason" != unknown ]] || failures=$((failures + 1))
  (( path_count == 1 && entry_count == 1 && exact_set == 1 )) || failures=$((failures + 1))
  [[ "$index" =~ ^[0-9]+$ ]] || failures=$((failures + 1))
  (( sibling_count == 2 )) || failures=$((failures + 1))
  [[ "$uevent_present" == 1 ]] || failures=$((failures + 1))
  [[ "$dir_mode" == 755 ]] || failures=$((failures + 1))
  if [[ "$expected_ucsi_context" == 'u:object_r:sysfs:s0' ]]; then
    [[ "$dir_context" == 'u:object_r:sysfs:s0' ]] || failures=$((failures + 1))
    (( context_count == 8 && inode_count == 8 )) || failures=$((failures + 1))
    (( child_unknown_context_count == 0 && child_unknown_inode_count == 0 )) || failures=$((failures + 1))
    (( stat_unknown_count == 0 && numeric_stat_count == 6 )) || failures=$((failures + 1))
    [[ -n "$stat_name" && "$stat_name" != unknown ]] || failures=$((failures + 1))
    [[ "$root_context" == 'u:object_r:sysfs:s0' && "$uevent_context" == unknown ]] || failures=$((failures + 1))
  else
    [[ "$dir_context" == 'u:object_r:sysfs_wakeup:s0' ]] || failures=$((failures + 1))
    (( context_count == 1 && inode_count == 1 )) || failures=$((failures + 1))
    (( child_unknown_context_count == 7 && child_unknown_inode_count == 7 )) || failures=$((failures + 1))
    (( stat_unknown_count == 7 && numeric_stat_count == 0 )) || failures=$((failures + 1))
    [[ "$root_context" =~ ^u:object_r:[a-z0-9_]+:s0$ && "$root_context" != 'u:object_r:sysfs_wakeup:s0' ]] || failures=$((failures + 1))
    [[ "$uevent_context" != 'u:object_r:sysfs_wakeup:s0' && \
       ( "$uevent_context" == unknown || "$uevent_context" =~ ^u:object_r:[a-z0-9_]+:s0$ ) ]] || failures=$((failures + 1))
  fi
  power_count="$(power_policy_expected_count "$file")"
  (( power_count == 10 )) || failures=$((failures + 1))
  {
    printf 'tag=%s\nucsi_index=%s\nucsi_path_count=%s\n' "$tag" "$index" "$path_count"
    printf 'ucsi_wakeup_entry_count=%s\nucsi_wakeup_exact_set=%s\n' "$entry_count" "$exact_set"
    printf 'ucsi_expected_context_count=%s\nucsi_inode_count=%s\n' "$context_count" "$inode_count"
    printf 'ucsi_sibling_context_count=%s\nucsi_numeric_stat_count=%s\n' "$sibling_count" "$numeric_stat_count"
    printf 'ucsi_child_unknown_context_count=%s\nucsi_child_unknown_inode_count=%s\n' "$child_unknown_context_count" "$child_unknown_inode_count"
    printf 'ucsi_stat_unknown_count=%s\nucsi_negative_uevent_present=%s\n' "$stat_unknown_count" "$uevent_present"
    printf 'ucsi_dir_mode=%s\nsystem_suspend_pid=%s\nsystem_suspend_binder_found=%s\n' "$dir_mode" "$system_suspend_pid" "$system_suspend_binder_found"
    printf 'ucsi_batterystats_kwl_line_count=%s\nucsi_batterystats_kwl_time_ms=%s\nucsi_batterystats_kwl_count=%s\n' "$kwl_line_count" "$kwl_time_ms" "$kwl_count"
    printf 'power_wakefulness=%s\npower_last_sleep_time_ms=%s\npower_last_wake_time_ms=%s\n' \
      "$power_wakefulness" "$power_last_sleep_time_ms" "$power_last_wake_time_ms"
    printf 'power_last_sleep_reason=%s\n' "$power_last_sleep_reason"
    printf 'power_policy_expected_count=%s\nfailure_count=%s\n' "$power_count" "$failures"
  } > "$phase_dir/snapshot_gate.env"
  (( failures == 0 ))
}

operator_window() {
  local label="$1" instruction="$2"
  printf '\n[%s] %s\n' "$label" "$instruction"
  printf 'You have %s seconds. The collector will not issue adb commands during this window.\n' "$window_seconds"
  sleep "$window_seconds"
}

collect_window_log() {
  local label="$1" start_epoch="$2"
  local output="$artifact_dir/$label/window_logcat.txt"
  "${adb_cmd[@]}" shell logcat -b all -v epoch -d 2>/dev/null | tr -d '\r' | \
    awk -v start="$start_epoch" '$1 ~ /^[0-9]+\.[0-9]+$/ && ($1 + 0) >= start' > "$output" || true
}

evaluate_window() {
  local label="$1" before_tag="$2" after_tag="$3" require_suspend="$4" require_usb="$5" require_lid="$6"
  local dir="$artifact_dir/$label" failures=0 system_suspend_sysfs_avc_count=0 usb_signal_count=0
  local before_file="$artifact_dir/$before_tag/snapshot.env"
  local after_file="$artifact_dir/$after_tag/snapshot.env"
  local log_file="$dir/window_logcat.txt"
  local focused_file="$dir/system_suspend_generic_sysfs_avc.txt"
  local before_boot after_boot before_suspend after_suspend suspend_delta=unknown suspend_metric=none
  local before_running_start after_running_start before_running_stop after_running_stop
  local running_start_delta=unknown running_stop_delta=unknown
  local before_suspend_pid after_suspend_pid before_kwl_time after_kwl_time before_kwl_count after_kwl_count
  local before_kwl_line_count after_kwl_line_count ucsi_mediated_row_read_proof=0
  local ucsi_kwl_decrease_count=0 ucsi_observer_exercised=0 avc_zero_credit_precondition=0
  local ucsi_kwl_strict_advance=0
  local wakefulness_cycle_exercised=0 kernel_suspend_entry=not_observable_on_user_build_uid2000
  local stimulus=not_required
  local folio_lid_reason_observed=not_required
  local batterystats_transition_scope=evidence_only_unreliable_while_plugged
  local before_wakefulness after_wakefulness before_sleep_time after_sleep_time before_wake_time after_wake_time
  local after_sleep_reason
  local before_crash_sha after_crash_sha
  local window_start_epoch window_end_epoch
  local usb_ucsi_remove_count=0 usb_ucsi_add_count=0 usb_port0_disconnected_count=0 usb_port0_connected_count=0
  local usb_final_role_count=0 usb_adbd_termination_count=0 usb_ucsi_remove_epoch=unknown usb_ucsi_add_epoch=unknown
  local usb_exact_ordered_cycle=not_required scoped_adb_return=1
  evaluate_snapshot "$before_tag" || failures=$((failures + 1))
  evaluate_snapshot "$after_tag" || failures=$((failures + 1))
  before_boot="$(read_key "$before_file" boot_id)"
  after_boot="$(read_key "$after_file" boot_id)"
  [[ "$before_boot" =~ ^[0-9a-f-]{36}$ && "$before_boot" == "$after_boot" ]] || failures=$((failures + 1))
  before_crash_sha="$(sha256sum "$artifact_dir/$before_tag/logcat_crash.txt" | awk '{print $1}')"
  after_crash_sha="$(sha256sum "$artifact_dir/$after_tag/logcat_crash.txt" | awk '{print $1}')"
  [[ "$before_crash_sha" == "$after_crash_sha" ]] || failures=$((failures + 1))
  { grep -Ei 'avc: denied.*scontext=u:r:system_suspend:s0.*tcontext=u:object_r:sysfs:s0' "$log_file" || true; } \
    > "$focused_file"
  system_suspend_sysfs_avc_count="$(wc -l < "$focused_file")"
  sed -n 's/.*name="\([^"]*\)".*/\1/p' "$focused_file" | sort | uniq -c \
    > "$dir/system_suspend_generic_sysfs_avc_name_breakdown.txt"
  (( system_suspend_sysfs_avc_count == 0 )) || failures=$((failures + 1))
  before_suspend_pid="$(read_key "$before_file" system_suspend_pid)"
  after_suspend_pid="$(read_key "$after_file" system_suspend_pid)"
  [[ "$before_suspend_pid" =~ ^[0-9]+$ && "$before_suspend_pid" == "$after_suspend_pid" ]] || failures=$((failures + 1))
  before_kwl_time="$(read_key "$before_file" ucsi_batterystats_kwl_time_ms)"
  after_kwl_time="$(read_key "$after_file" ucsi_batterystats_kwl_time_ms)"
  before_kwl_count="$(read_key "$before_file" ucsi_batterystats_kwl_count)"
  after_kwl_count="$(read_key "$after_file" ucsi_batterystats_kwl_count)"
  before_kwl_line_count="$(read_key "$before_file" ucsi_batterystats_kwl_line_count)"
  after_kwl_line_count="$(read_key "$after_file" ucsi_batterystats_kwl_line_count)"
  if [[ "$before_kwl_time" =~ ^[0-9]+$ && "$after_kwl_time" =~ ^[0-9]+$ && \
        "$before_kwl_count" =~ ^[0-9]+$ && "$after_kwl_count" =~ ^[0-9]+$ ]]; then
    ucsi_observer_exercised=1
    (( after_kwl_time >= before_kwl_time )) || ucsi_kwl_decrease_count=$((ucsi_kwl_decrease_count + 1))
    (( after_kwl_count >= before_kwl_count )) || ucsi_kwl_decrease_count=$((ucsi_kwl_decrease_count + 1))
    if (( after_kwl_time > before_kwl_time || after_kwl_count > before_kwl_count )); then
      ucsi_kwl_strict_advance=1
    fi
  else
    failures=$((failures + 1))
  fi
  (( ucsi_kwl_decrease_count == 0 )) || failures=$((failures + 1))
  if (( ucsi_observer_exercised )) && (( ucsi_kwl_decrease_count == 0 )) && \
     [[ "$before_kwl_line_count" == 1 && "$after_kwl_line_count" == 1 ]]; then
    ucsi_mediated_row_read_proof=1
  fi
  before_suspend="$(read_key "$before_file" suspend_success)"
  after_suspend="$(read_key "$after_file" suspend_success)"
  if [[ "$before_suspend" =~ ^[0-9]+$ && "$after_suspend" =~ ^[0-9]+$ ]] && \
     (( after_suspend >= before_suspend )); then
    suspend_delta=$((after_suspend - before_suspend))
  fi
  before_running_start="$(read_key "$before_file" batterystats_running_start_count)"
  after_running_start="$(read_key "$after_file" batterystats_running_start_count)"
  before_running_stop="$(read_key "$before_file" batterystats_running_stop_count)"
  after_running_stop="$(read_key "$after_file" batterystats_running_stop_count)"
  before_wakefulness="$(read_key "$before_file" power_wakefulness)"
  after_wakefulness="$(read_key "$after_file" power_wakefulness)"
  before_sleep_time="$(read_key "$before_file" power_last_sleep_time_ms)"
  after_sleep_time="$(read_key "$after_file" power_last_sleep_time_ms)"
  before_wake_time="$(read_key "$before_file" power_last_wake_time_ms)"
  after_wake_time="$(read_key "$after_file" power_last_wake_time_ms)"
  after_sleep_reason="$(read_key "$after_file" power_last_sleep_reason)"
  if [[ "$before_running_start" =~ ^[0-9]+$ && "$after_running_start" =~ ^[0-9]+$ ]] && \
     (( after_running_start >= before_running_start )); then
    running_start_delta=$((after_running_start - before_running_start))
  fi
  if [[ "$before_running_stop" =~ ^[0-9]+$ && "$after_running_stop" =~ ^[0-9]+$ ]] && \
     (( after_running_stop >= before_running_stop )); then
    running_stop_delta=$((after_running_stop - before_running_stop))
  fi
  if (( require_suspend )); then
    if (( require_lid )); then
      stimulus=folio_lid_sleep_wake_cycle_wired_adb_temporarily_disconnected
      batterystats_transition_scope=evidence_only_transport_disconnect_during_folio
      if [[ "$after_sleep_reason" == lid_switch ]]; then
        folio_lid_reason_observed=1
      else
        folio_lid_reason_observed=0
        failures=$((failures + 1))
      fi
    else
      stimulus=display_sleep_wake_cycle_usb_attached
    fi
    if [[ "$suspend_delta" =~ ^[0-9]+$ ]] && (( suspend_delta >= 1 )); then
      suspend_metric=sysfs_suspend_stats_success
      wakefulness_cycle_exercised=1
      kernel_suspend_entry=observed_by_sysfs_suspend_stats
    elif [[ "$before_wakefulness" == Awake && "$after_wakefulness" == Awake && \
            "$before_sleep_time" =~ ^[0-9]+$ && "$after_sleep_time" =~ ^[0-9]+$ && \
            "$before_wake_time" =~ ^[0-9]+$ && "$after_wake_time" =~ ^[0-9]+$ ]] && \
         (( after_sleep_time > before_sleep_time && \
            after_wake_time > before_wake_time && after_wake_time > after_sleep_time )); then
      suspend_metric=dumpsys_power_wakefulness_cycle
      wakefulness_cycle_exercised=1
    else
      failures=$((failures + 1))
    fi
  elif (( require_usb )); then
    stimulus=usb_detach_attach
    window_start_epoch="$(read_key "$dir/window.env" start_epoch)"
    window_end_epoch="$(read_key "$dir/window.env" action_end_epoch)"
    if [[ "$window_start_epoch" =~ ^[0-9]+$ && "$window_end_epoch" =~ ^[0-9]+$ ]] && \
       (( window_end_epoch > window_start_epoch )); then
      awk -v start="$window_start_epoch" -v end="$window_end_epoch" '
        $1 ~ /^[0-9]+\.[0-9]+$/ && ($1 + 0) >= start && ($1 + 0) <= end
      ' "$log_file" > "$dir/window_bounded_logcat.txt"
      usb_remove_pattern='uevent received remove@/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/typec/port0/port0-partner'
      usb_add_pattern='uevent received add@/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/typec/port0/port0-partner'
      usb_ucsi_remove_count="$(grep -Fc "$usb_remove_pattern" "$dir/window_bounded_logcat.txt" || true)"
      usb_ucsi_add_count="$(grep -Fc "$usb_add_pattern" "$dir/window_bounded_logcat.txt" || true)"
      usb_port0_disconnected_count="$(grep -Fc '2:port0 connected:0 ' "$dir/window_bounded_logcat.txt" || true)"
      usb_port0_connected_count="$(grep -Fc '2:port0 connected:1 ' "$dir/window_bounded_logcat.txt" || true)"
      usb_final_role_count="$(grep -Ec 'UsbPortManager: USB port changed: port=UsbPort\{id=port0,.*connected=true, currentMode=ufp, currentPowerRole=sink, currentDataRole=device' "$dir/window_bounded_logcat.txt" || true)"
      usb_adbd_termination_count="$(grep -Ec 'adbd[[:space:]]*: UsbFfs: connection terminated:' "$dir/window_bounded_logcat.txt" || true)"
      usb_ucsi_remove_epoch="$(awk -v pattern="$usb_remove_pattern" 'index($0, pattern) {print $1; exit}' "$dir/window_bounded_logcat.txt")"
      usb_ucsi_add_epoch="$(awk -v pattern="$usb_add_pattern" 'index($0, pattern) {print $1; exit}' "$dir/window_bounded_logcat.txt")"
      if (( usb_ucsi_remove_count == 1 && usb_ucsi_add_count == 1 && \
            usb_port0_disconnected_count == 1 && usb_port0_connected_count == 1 && \
            usb_final_role_count >= 1 && usb_adbd_termination_count >= 1 )) && \
         [[ "$usb_ucsi_remove_epoch" =~ ^[0-9]+\.[0-9]+$ && "$usb_ucsi_add_epoch" =~ ^[0-9]+\.[0-9]+$ ]] && \
         awk -v remove="$usb_ucsi_remove_epoch" -v add="$usb_ucsi_add_epoch" 'BEGIN {exit !(add > remove)}'; then
        usb_exact_ordered_cycle=1
      else
        usb_exact_ordered_cycle=0
        failures=$((failures + 1))
      fi
    else
      usb_exact_ordered_cycle=0
      failures=$((failures + 1))
    fi
  fi
  if (( ucsi_mediated_row_read_proof )) && \
     (( require_suspend == 0 || wakefulness_cycle_exercised == 1 )) && \
     (( require_usb == 0 || usb_exact_ordered_cycle == 1 )); then
    avc_zero_credit_precondition=1
  fi
  (( avc_zero_credit_precondition == 1 )) || failures=$((failures + 1))
  { grep -Ei 'ucsi|type.?c|dwc3|usb_role|start_host|start_peripheral|USB.*(connect|disconnect)|(connect|disconnect).*USB' "$log_file" || true; } \
    > "$dir/usb_activity_matches.txt"
  usb_signal_count="$(wc -l < "$dir/usb_activity_matches.txt")"
  if (( require_usb )); then
    (( usb_signal_count >= 1 )) || failures=$((failures + 1))
  fi
  {
    printf 'label=%s\nbefore_tag=%s\nafter_tag=%s\n' "$label" "$before_tag" "$after_tag"
    printf 'boot_id_before=%s\nboot_id_after=%s\n' "$before_boot" "$after_boot"
    printf 'crash_sha256_before=%s\ncrash_sha256_after=%s\n' "$before_crash_sha" "$after_crash_sha"
    printf 'suspend_success_before=%s\nsuspend_success_after=%s\nsuspend_success_delta=%s\n' \
      "$before_suspend" "$after_suspend" "$suspend_delta"
    printf 'batterystats_running_start_delta=%s\nbatterystats_running_stop_delta=%s\n' \
      "$running_start_delta" "$running_stop_delta"
    printf 'suspend_metric=%s\nwakefulness_cycle_exercised=%s\n' "$suspend_metric" "$wakefulness_cycle_exercised"
    printf 'kernel_suspend_entry=%s\n' "$kernel_suspend_entry"
    printf 'stimulus=%s\n' "$stimulus"
    printf 'power_wakefulness_before=%s\npower_wakefulness_after=%s\n' "$before_wakefulness" "$after_wakefulness"
    printf 'power_last_sleep_time_ms_before=%s\npower_last_sleep_time_ms_after=%s\n' "$before_sleep_time" "$after_sleep_time"
    printf 'power_last_wake_time_ms_before=%s\npower_last_wake_time_ms_after=%s\n' "$before_wake_time" "$after_wake_time"
    printf 'power_last_sleep_reason_after=%s\n' "$after_sleep_reason"
    printf 'folio_lid_reason_observed=%s\n' "$folio_lid_reason_observed"
    printf 'batterystats_running_transitions=%s\n' "$batterystats_transition_scope"
    printf 'ucsi_direct_stat_observation=shell_denied_expected\n'
    printf 'system_suspend_pid_before=%s\nsystem_suspend_pid_after=%s\n' "$before_suspend_pid" "$after_suspend_pid"
    printf 'ucsi_batterystats_kwl_time_ms_before=%s\nucsi_batterystats_kwl_time_ms_after=%s\n' "$before_kwl_time" "$after_kwl_time"
    printf 'ucsi_batterystats_kwl_count_before=%s\nucsi_batterystats_kwl_count_after=%s\n' "$before_kwl_count" "$after_kwl_count"
    printf 'ucsi_batterystats_kwl_decrease_count=%s\nucsi_observer_exercised=%s\n' "$ucsi_kwl_decrease_count" "$ucsi_observer_exercised"
    printf 'ucsi_batterystats_kwl_strict_advance=%s\n' "$ucsi_kwl_strict_advance"
    printf 'ucsi_mediated_row_read_proof=%s\n' "$ucsi_mediated_row_read_proof"
    printf 'usb_window_start_epoch=%s\nusb_window_end_epoch=%s\n' "${window_start_epoch:-not_required}" "${window_end_epoch:-not_required}"
    printf 'usb_ucsi_port0_partner_remove_count=%s\nusb_ucsi_port0_partner_add_count=%s\n' "$usb_ucsi_remove_count" "$usb_ucsi_add_count"
    printf 'usb_ucsi_port0_partner_remove_epoch=%s\nusb_ucsi_port0_partner_add_epoch=%s\n' "$usb_ucsi_remove_epoch" "$usb_ucsi_add_epoch"
    printf 'usb_port0_connected_false_count=%s\nusb_port0_connected_true_count=%s\n' "$usb_port0_disconnected_count" "$usb_port0_connected_count"
    printf 'usb_final_ufp_sink_device_count=%s\nusb_adbd_termination_count=%s\n' "$usb_final_role_count" "$usb_adbd_termination_count"
    printf 'usb_exact_ordered_ucsi_cycle=%s\nscoped_adb_return=%s\n' "$usb_exact_ordered_cycle" "$scoped_adb_return"
    printf 'avc_zero_credit_precondition=%s\nsystem_suspend_generic_sysfs_avc_count=%s\n' "$avc_zero_credit_precondition" "$system_suspend_sysfs_avc_count"
    printf 'usb_activity_signal_count=%s\nfailure_count=%s\n' "$usb_signal_count" "$failures"
  } > "$dir/window_gate.env"
  (( failures == 0 ))
}

run_window() {
  local label="$1" instruction="$2" require_suspend="$3" require_usb="$4" require_lid="$5"
  local before_tag="${label}_before" after_tag="${label}_after" start_epoch action_end_epoch boot_id
  collect_snapshot "$before_tag"
  evaluate_snapshot "$before_tag" || return 1
  boot_id="$(read_key "$artifact_dir/$before_tag/snapshot.env" boot_id)"
  start_epoch="$(date +%s)"
  action_end_epoch=$((start_epoch + window_seconds))
  mkdir -p "$artifact_dir/$label"
  {
    printf 'start_epoch=%s\naction_end_epoch=%s\ninstruction=%s\n' "$start_epoch" "$action_end_epoch" "$instruction"
    if (( require_lid )); then
      printf 'before_snapshot_boundary=before_wired_adb_disconnect\n'
      printf 'after_snapshot_boundary=after_same_cable_reconnect\n'
    fi
  } > "$artifact_dir/$label/window.env"
  operator_window "$label" "$instruction"
  wait_for_adb "$boot_id" || return 1
  collect_snapshot "$after_tag"
  collect_window_log "$label" "$start_epoch"
  evaluate_window "$label" "$before_tag" "$after_tag" "$require_suspend" "$require_usb" "$require_lid"
}

mkdir -p "$artifact_dir"
{
  printf 'serial=%s\nscenario=%s\nstart=%s\n' "$serial" "$scenario" "$(date -Is)"
  printf 'window_seconds=%s\nwait_seconds=%s\nexpected_slot=%s\n' "$window_seconds" "$wait_seconds" "$expected_slot"
  printf 'expected_ucsi_context=%s\nexpected_vendor_fingerprint=%s\n' "$expected_ucsi_context" "$expected_vendor_fingerprint"
  printf 'candidate_vendor_image=%s\ncandidate_vendor_sha256=%s\n' "$candidate_vendor_image" "$candidate_vendor_sha256"
  printf 'candidate_odm_image=%s\ncandidate_odm_sha256=%s\n' "$candidate_odm_image" "$candidate_odm_sha256"
  printf 'candidate_vbmeta_image=%s\ncandidate_vbmeta_sha256=%s\n' "$candidate_vbmeta_image" "$candidate_vbmeta_sha256"
  printf 'carrier_flash_manifest=%s\ncarrier_flash_manifest_sha256=%s\n' \
    "$carrier_flash_manifest" "$carrier_flash_manifest_sha256"
  printf 'ucsi_policy_cil=%s\nucsi_policy_cil_sha256=%s\n' \
    "${ucsi_policy_cil:-not_required}" "$ucsi_policy_cil_sha256"
  printf 'device_mutation=none_script_read_only_operator_physical_actions\n'
  printf 'scope=machine_interaction_evidence_human_observation_still_required\n'
} > "$artifact_dir/run_config.env"

actual_adb_serial="$("${adb_cmd[@]}" get-serialno 2>/dev/null | tr -d '\r' || true)"
actual_prop_serial="$(adb_value getprop ro.serialno)"
actual_boot_id="$(adb_value cat /proc/sys/kernel/random/boot_id)"
if [[ "$actual_adb_serial" != "$serial" || "$actual_prop_serial" != "$serial" || \
      ! "$actual_boot_id" =~ ^[0-9a-f-]{36}$ ]]; then
  printf 'classification=tb321fu_ucsi_interaction_fail_identity_preflight\n' > "$artifact_dir/summary.env"
  exit 1
fi

overall_failures=0
case "$scenario" in
  baseline)
    collect_snapshot baseline
    evaluate_snapshot baseline || overall_failures=$((overall_failures + 1))
    ;;
  suspend-resume)
    run_window suspend_resume \
      'Confirm the screen is on and the tablet is awake, then turn the screen off, leave it off, then wake and unlock it.' 1 0 0 || overall_failures=$((overall_failures + 1))
    ;;
  folio-close-open)
    run_window folio_close_open \
      'Confirm the screen is awake, disconnect the interfering wired-ADB cable, close the folio long enough for lid sleep, open it and confirm automatic wake/unlock, then reconnect the same cable. The collector waits for the same boot to return.' 1 0 1 || overall_failures=$((overall_failures + 1))
    ;;
  usb-attach-detach)
    run_window usb_attach_detach \
      'Detach and reattach the USB-C connection or accessory; finish with scoped ADB connected.' 0 1 0 || overall_failures=$((overall_failures + 1))
    ;;
  all)
    run_window suspend_resume \
      'Confirm the screen is on and the tablet is awake, then turn the screen off, leave it off, then wake and unlock it.' 1 0 0 || overall_failures=$((overall_failures + 1))
    run_window folio_close_open \
      'Confirm the screen is awake, disconnect the interfering wired-ADB cable, close the folio long enough for lid sleep, open it and confirm automatic wake/unlock, then reconnect the same cable. The collector waits for the same boot to return.' 1 0 1 || overall_failures=$((overall_failures + 1))
    run_window usb_attach_detach \
      'Detach and reattach the USB-C connection or accessory; finish with scoped ADB connected.' 0 1 0 || overall_failures=$((overall_failures + 1))
    ;;
esac

candidate_vendor_sha256_after="$(sha256sum "$candidate_vendor_image" | awk '{print $1}')"
candidate_odm_sha256_after="$(sha256sum "$candidate_odm_image" | awk '{print $1}')"
candidate_vbmeta_sha256_after="$(sha256sum "$candidate_vbmeta_image" | awk '{print $1}')"
carrier_flash_manifest_sha256_after="$(sha256sum "$carrier_flash_manifest" | awk '{print $1}')"
ucsi_policy_cil_sha256_after=not_required
if [[ "$ucsi_policy_cil_sha256" != not_required ]]; then
  ucsi_policy_cil_sha256_after="$(sha256sum "$ucsi_policy_cil" | awk '{print $1}')"
fi
[[ "$candidate_vendor_sha256_after" == "$candidate_vendor_sha256" ]] || overall_failures=$((overall_failures + 1))
[[ "$candidate_odm_sha256_after" == "$candidate_odm_sha256" ]] || overall_failures=$((overall_failures + 1))
[[ "$candidate_vbmeta_sha256_after" == "$candidate_vbmeta_sha256" ]] || overall_failures=$((overall_failures + 1))
[[ "$carrier_flash_manifest_sha256_after" == "$carrier_flash_manifest_sha256" ]] || overall_failures=$((overall_failures + 1))
[[ "$ucsi_policy_cil_sha256_after" == "$ucsi_policy_cil_sha256" ]] || overall_failures=$((overall_failures + 1))
{
  printf 'end=%s\nscenario=%s\nexpected_ucsi_context=%s\n' "$(date -Is)" "$scenario" "$expected_ucsi_context"
  printf 'candidate_vendor_sha256_before=%s\ncandidate_vendor_sha256_after=%s\n' "$candidate_vendor_sha256" "$candidate_vendor_sha256_after"
  printf 'candidate_odm_sha256_before=%s\ncandidate_odm_sha256_after=%s\n' "$candidate_odm_sha256" "$candidate_odm_sha256_after"
  printf 'candidate_vbmeta_sha256_before=%s\ncandidate_vbmeta_sha256_after=%s\n' "$candidate_vbmeta_sha256" "$candidate_vbmeta_sha256_after"
  printf 'carrier_flash_manifest_sha256_before=%s\ncarrier_flash_manifest_sha256_after=%s\n' \
    "$carrier_flash_manifest_sha256" "$carrier_flash_manifest_sha256_after"
  printf 'ucsi_policy_cil_sha256_before=%s\nucsi_policy_cil_sha256_after=%s\n' \
    "$ucsi_policy_cil_sha256" "$ucsi_policy_cil_sha256_after"
  printf 'overall_failure_count=%s\n' "$overall_failures"
  if (( overall_failures == 0 )); then
    if [[ "$expected_ucsi_context" == 'u:object_r:sysfs:s0' ]]; then
      printf 'classification=tb321fu_ucsi_generic_label_negative_control_pass\n'
    else
      printf 'classification=tb321fu_ucsi_interaction_machine_pass_human_observation_pending\n'
    fi
  else
    printf 'classification=tb321fu_ucsi_interaction_fail\n'
  fi
  printf 'scope=not_ticket_closure_requires_explicit_human_observation\n'
} > "$artifact_dir/summary.env"
cat "$artifact_dir/summary.env"
(( overall_failures == 0 ))
