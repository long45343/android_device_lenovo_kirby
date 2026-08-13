#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
boots=10
artifact_dir=""
wait_seconds=180
settle_seconds=10
max_boot_seconds=60
candidate_vendor_image=""
candidate_odm_image=""
candidate_vbmeta_image=""
ucsi_policy_cil=""
expected_vendor_fingerprint=""
expected_slot="_a"
require_ucsi=0
dry_run=0

usage() {
  cat <<'EOF'
Usage: tb321fu_perf_ucsi_reboot_gate.sh [options]

Options:
  --serial SERIAL       Target adb serial. Default: HA2C5K1V.
  --boots N             Number of consecutive Android boots. Default: 10.
  --artifact-dir DIR    Evidence output directory.
  --wait-seconds N      Boot-completed timeout. Default: 180.
  --settle-seconds N    Per-boot PERF PID continuity interval. Default: 10.
  --max-boot-seconds N  Maximum accepted boot-completed time. Default: 60.
  --candidate-vendor-image FILE
                        Exact host vendor.img whose hash binds this run.
  --candidate-odm-image FILE
                        Exact host odm.img whose hash binds a UCSI run.
  --candidate-vbmeta-image FILE
                        Exact host vbmeta.img whose hash binds a UCSI run.
  --ucsi-policy-cil FILE
                        checkpolicy-decompiled ODM policy proof. Required with
                        --require-ucsi.
  --expected-vendor-fingerprint VALUE
                        Required live ro.vendor.build.fingerprint value.
  --expected-slot _a|_b Required live slot. Default: _a.
  --require-ucsi        Also require the UCSI2 dynamic wakeup label contract.
  --dry-run             Print the plan without contacting the device.
  -h, --help            Show this help.

The tool performs N normal Android reboots and requires N distinct completed
boot IDs. Every adb command is serial-scoped. The tool does not use adb root,
fastboot, flash, clear logcat, change properties, wipe data, or access FRP
contents. A pass proves registration and reboot stability only; it does not
replace the separate >=60-second workload or consumer-regression gates.
EOF
}

while (($#)); do
  case "$1" in
    --serial)
      serial="${2:?missing --serial value}"
      shift 2
      ;;
    --boots)
      boots="${2:?missing --boots value}"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="${2:?missing --artifact-dir value}"
      shift 2
      ;;
    --wait-seconds)
      wait_seconds="${2:?missing --wait-seconds value}"
      shift 2
      ;;
    --settle-seconds)
      settle_seconds="${2:?missing --settle-seconds value}"
      shift 2
      ;;
    --max-boot-seconds)
      max_boot_seconds="${2:?missing --max-boot-seconds value}"
      shift 2
      ;;
    --candidate-vendor-image)
      candidate_vendor_image="${2:?missing --candidate-vendor-image value}"
      shift 2
      ;;
    --candidate-odm-image)
      candidate_odm_image="${2:?missing --candidate-odm-image value}"
      shift 2
      ;;
    --candidate-vbmeta-image)
      candidate_vbmeta_image="${2:?missing --candidate-vbmeta-image value}"
      shift 2
      ;;
    --ucsi-policy-cil)
      ucsi_policy_cil="${2:?missing --ucsi-policy-cil value}"
      shift 2
      ;;
    --expected-vendor-fingerprint)
      expected_vendor_fingerprint="${2:?missing --expected-vendor-fingerprint value}"
      shift 2
      ;;
    --expected-slot)
      expected_slot="${2:?missing --expected-slot value}"
      shift 2
      ;;
    --require-ucsi)
      require_ucsi=1
      shift
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

for value_name in boots wait_seconds settle_seconds max_boot_seconds; do
  value="${!value_name}"
  if ! [[ "$value" =~ ^[0-9]+$ ]]; then
    echo "--${value_name//_/-} must be a non-negative integer" >&2
    exit 2
  fi
done
if (( boots < 10 || wait_seconds < 30 || settle_seconds < 1 || max_boot_seconds < 1 )); then
  echo "Require boots >= 10, wait-seconds >= 30, settle-seconds >= 1, and max-boot-seconds >= 1" >&2
  exit 2
fi
if [[ "$expected_slot" != "_a" && "$expected_slot" != "_b" ]]; then
  echo "--expected-slot must be _a or _b" >&2
  exit 2
fi

if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/tb321fu_perf_ucsi_reboot_gate_$(date +%Y%m%d_%H%M%S)"
fi

adb_cmd=(adb -s "$serial")
perf_instance="vendor.qti.hardware.perf2.IPerf/default"
perf_init_service="perf2-hal-1-0"
perf_process="vendor.qti.hardware.perf2-hal-service"
ucsi_root="/sys/devices/platform/soc/soc:qcom,pmic_glink/soc:qcom,pmic_glink:qcom,ucsi/power_supply/ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2"

if (( dry_run )); then
  printf 'dry_run=1\nserial=%s\nboots=%s\nwait_seconds=%s\n' \
    "$serial" "$boots" "$wait_seconds"
  printf 'settle_seconds=%s\nrequire_ucsi=%s\nartifact_dir=%s\n' \
    "$settle_seconds" "$require_ucsi" "$artifact_dir"
  printf 'max_boot_seconds=%s\nexpected_slot=%s\n' "$max_boot_seconds" "$expected_slot"
  printf 'candidate_vendor_image=%s\nexpected_vendor_fingerprint=%s\n' \
    "${candidate_vendor_image:-missing}" "${expected_vendor_fingerprint:-missing}"
  printf 'candidate_odm_image=%s\ncandidate_vbmeta_image=%s\n' \
    "${candidate_odm_image:-missing}" "${candidate_vbmeta_image:-missing}"
  printf 'ucsi_policy_cil=%s\n' "${ucsi_policy_cil:-missing}"
  printf 'device_mutation=normal_android_reboot_N\n'
  exit 0
fi

if [[ -z "$candidate_vendor_image" || ! -f "$candidate_vendor_image" ]]; then
  echo "--candidate-vendor-image must name an existing regular file" >&2
  exit 2
fi
candidate_vendor_image="$(realpath "$candidate_vendor_image")"
candidate_vendor_sha256="$(sha256sum "$candidate_vendor_image" | awk '{print $1}')"
candidate_odm_sha256=not_required
candidate_vbmeta_sha256=not_required
ucsi_policy_cil_sha256=not_required
if (( require_ucsi )); then
  if [[ -z "$candidate_odm_image" || ! -f "$candidate_odm_image" ]]; then
    echo "--candidate-odm-image must name an existing regular file with --require-ucsi" >&2
    exit 2
  fi
  if [[ -z "$candidate_vbmeta_image" || ! -f "$candidate_vbmeta_image" ]]; then
    echo "--candidate-vbmeta-image must name an existing regular file with --require-ucsi" >&2
    exit 2
  fi
  if [[ -z "$ucsi_policy_cil" || ! -f "$ucsi_policy_cil" ]]; then
    echo "--ucsi-policy-cil must name an existing policy proof with --require-ucsi" >&2
    exit 2
  fi
  candidate_odm_image="$(realpath "$candidate_odm_image")"
  candidate_vbmeta_image="$(realpath "$candidate_vbmeta_image")"
  ucsi_policy_cil="$(realpath "$ucsi_policy_cil")"
  candidate_odm_sha256="$(sha256sum "$candidate_odm_image" | awk '{print $1}')"
  candidate_vbmeta_sha256="$(sha256sum "$candidate_vbmeta_image" | awk '{print $1}')"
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
    echo "--ucsi-policy-cil requires --require-ucsi" >&2
    exit 2
  }
fi
if [[ -z "$expected_vendor_fingerprint" ]]; then
  echo "--expected-vendor-fingerprint is required" >&2
  exit 2
fi

mkdir -p "$artifact_dir"

adb_state() {
  "${adb_cmd[@]}" get-state 2>/dev/null | tr -d '\r' || true
}

adb_value() {
  "${adb_cmd[@]}" shell "$@" 2>/dev/null | tr -d '\r' || true
}

wait_for_boot() {
  local boot_dir="$1"
  local previous_boot_id="$2"
  local sample_file="$boot_dir/boot_wait.psv"
  local saw_transport_drop=0
  printf 'elapsed_s|adb_state|boot_completed|boot_id|slot|uptime|saw_transport_drop\n' > "$sample_file"
  for second in $(seq 0 "$wait_seconds"); do
    local state complete current_boot_id slot uptime
    state="$(adb_state)"
    complete=""
    current_boot_id=""
    slot=""
    uptime=""
    if [[ "$state" == "device" ]]; then
      complete="$(adb_value getprop sys.boot_completed)"
      current_boot_id="$(adb_value cat /proc/sys/kernel/random/boot_id)"
      slot="$(adb_value getprop ro.boot.slot_suffix)"
      uptime="$(adb_value cat /proc/uptime)"
    else
      saw_transport_drop=1
    fi
    printf '%s|%s|%s|%s|%s|%s|%s\n' "$second" "${state:-none}" \
      "${complete:-none}" "${current_boot_id:-none}" "${slot:-none}" \
      "${uptime:-none}" "$saw_transport_drop" >> "$sample_file"
    if (( saw_transport_drop )) && [[ "$complete" == "1" ]] && \
       [[ -n "$current_boot_id" && "$current_boot_id" != "$previous_boot_id" ]]; then
      printf '%s\n' "$second" > "$boot_dir/boot_completed_elapsed_seconds.txt"
      return 0
    fi
    sleep 1
  done
  return 1
}

collect_ucsi() {
  local output_file="$1"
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
printf 'ucsi_root_context='; context_or_unknown \"\$root\"
printf 'ucsi_negative_uevent_context='; context_or_unknown \"\$root/uevent\"
printf 'ucsi_negative_uevent_present='
if ls -a \"\$root\" 2>/dev/null | grep -Fxq uevent; then printf '1\\n'; else printf '0\\n'; fi
printf 'ucsi_root=%s\\n' \"\$root\"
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
    printf 'ucsi_child_%s_inode=' \"\$child\"
    inode_or_unknown \"\$path/\$child\"
    printf 'ucsi_child_%s_context=' \"\$child\"
    context_or_unknown \"\$path/\$child\"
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
" > "$output_file" 2>&1 || true
  tr -d '\r' < "$output_file" > "$output_file.tmp"
  mv "$output_file.tmp" "$output_file"
}

collect_power_policy() {
  local output_file="$1"
  "${adb_cmd[@]}" shell '
read_or_unknown() {
  value=$(cat "$1" 2>/dev/null) || value=unknown
  [ -n "$value" ] || value=unknown
  printf "%s\n" "$value"
}
printf "kernel_post_boot="; getprop init.svc.kernel-post-boot
printf "mem_sleep="; read_or_unknown /sys/power/mem_sleep
for spec in 0:556800 2:614400 5:499200 7:672000; do
  policy=${spec%%:*}
  printf "policy%s_governor=" "$policy"
  read_or_unknown "/sys/devices/system/cpu/cpufreq/policy${policy}/scaling_governor"
  printf "policy%s_min=" "$policy"
  read_or_unknown "/sys/devices/system/cpu/cpufreq/policy${policy}/scaling_min_freq"
done
' > "$output_file" 2>&1 || true
  tr -d '\r' < "$output_file" > "$output_file.tmp"
  mv "$output_file.tmp" "$output_file"
}

power_policy_expected_count() {
  local file="$1"
  local count=0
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

count_regex() {
  local pattern="$1"
  shift
  { grep -Ehi "$pattern" "$@" 2>/dev/null || true; } | wc -l
}

collect_boot() {
  local boot_number="$1"
  local boot_dir="$2"
  local failures=0
  local state_file="$boot_dir/state.env"
  local log_file="$boot_dir/logcat_all.txt"
  local crash_file="$boot_dir/logcat_crash.txt"
  local ucsi_file="$boot_dir/ucsi_labels.env"
  local power_file="$boot_dir/power_policy.env"
  local pid_before pid_after init_state binder_result boot_elapsed
  local system_suspend_pid_before system_suspend_pid_after system_suspend_binder_result
  local perf_absent_count composer_hint_failure_count perf_target_init_incomplete_count
  local generic_cpu_hint_failure_count composer_tid_success_count perf_abort_count
  local perf_linker_count perf_exit_restart_count focused_perf_hal_avc_count
  local broad_system_suspend_sysfs_avc_count
  local ucsi_path_count ucsi_wakeup_context_count ucsi_dir_mode
  local ucsi_sibling_context_count ucsi_inode_value_count ucsi_child_unknown_context_count
  local ucsi_child_unknown_inode_count ucsi_stat_unknown_count ucsi_numeric_stat_count
  local ucsi_wakeup_entry_count ucsi_wakeup_exact_set ucsi_index ucsi_path
  local ucsi_root_context ucsi_negative_uevent_context ucsi_negative_uevent_present
  local kwl_line_count kwl_tail kwl_time_ms kwl_count kwl_current_ms kwl_max_ms
  local power_policy_expected_count_value

  pid_before="$(adb_value pidof "$perf_process")"
  init_state="$(adb_value getprop "init.svc.$perf_init_service")"
  "${adb_cmd[@]}" shell service check "$perf_instance" \
    > "$boot_dir/perf_service_check.txt" 2>&1 || true
  binder_result="$(tr -d '\r' < "$boot_dir/perf_service_check.txt")"
  system_suspend_pid_before="$(adb_value pidof android.system.suspend-service)"
  "${adb_cmd[@]}" shell service check android.system.suspend.ISystemSuspend/default \
    > "$boot_dir/system_suspend_service_check.txt" 2>&1 || true
  system_suspend_binder_result="$(tr -d '\r' < "$boot_dir/system_suspend_service_check.txt")"

  sleep "$settle_seconds"
  pid_after="$(adb_value pidof "$perf_process")"
  system_suspend_pid_after="$(adb_value pidof android.system.suspend-service)"
  boot_elapsed="$(tr -d '[:space:]' < "$boot_dir/boot_completed_elapsed_seconds.txt")"

  {
    printf 'boot_number=%s\n' "$boot_number"
    printf 'boot_completed_elapsed_seconds=%s\n' "$boot_elapsed"
    printf 'timestamp=%s\n' "$(date -Is)"
    printf 'adb_state=%s\n' "$(adb_state)"
    printf 'boot_completed=%s\n' "$(adb_value getprop sys.boot_completed)"
    printf 'boot_id=%s\n' "$(adb_value cat /proc/sys/kernel/random/boot_id)"
    printf 'serialno=%s\n' "$(adb_value getprop ro.serialno)"
    printf 'slot=%s\n' "$(adb_value getprop ro.boot.slot_suffix)"
    printf 'build_type=%s\n' "$(adb_value getprop ro.build.type)"
    printf 'build_fingerprint=%s\n' "$(adb_value getprop ro.build.fingerprint)"
    printf 'vendor_build_fingerprint=%s\n' "$(adb_value getprop ro.vendor.build.fingerprint)"
    printf 'debuggable=%s\n' "$(adb_value getprop ro.debuggable)"
    printf 'adb_uid=%s\n' "$(adb_value id -u)"
    printf 'selinux=%s\n' "$(adb_value getenforce)"
    printf 'verifiedbootstate=%s\n' "$(adb_value getprop ro.boot.verifiedbootstate)"
    printf 'perf_init_state=%s\n' "$init_state"
    printf 'perf_pid_before=%s\n' "$pid_before"
    printf 'perf_pid_after=%s\n' "$pid_after"
    printf 'perf_binder_check=%s\n' "$binder_result"
    printf 'system_suspend_pid_before=%s\n' "$system_suspend_pid_before"
    printf 'system_suspend_pid_after=%s\n' "$system_suspend_pid_after"
    printf 'system_suspend_binder_check=%s\n' "$system_suspend_binder_result"
    printf 'mem_sleep=%s\n' "$(adb_value cat /sys/power/mem_sleep)"
  } > "$state_file"

  collect_ucsi "$ucsi_file"
  collect_power_policy "$power_file"
  "${adb_cmd[@]}" shell dumpsys batterystats --checkin \
    > "$boot_dir/batterystats_checkin.txt" 2>&1 || true
  tr -d '\r' < "$boot_dir/batterystats_checkin.txt" > "$boot_dir/batterystats_checkin.txt.tmp"
  mv "$boot_dir/batterystats_checkin.txt.tmp" "$boot_dir/batterystats_checkin.txt"
  kwl_line_count="$(grep -Fc ',kwl,"ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2",' "$boot_dir/batterystats_checkin.txt" 2>/dev/null || true)"
  kwl_tail="$(sed -n 's/^.*,"ucsi-source-psy-soc:qcom,pmic_glink:qcom,ucsi2",//p' "$boot_dir/batterystats_checkin.txt" | head -n 1)"
  IFS=, read -r kwl_time_ms kwl_count kwl_current_ms kwl_max_ms _ <<< "$kwl_tail"

  "${adb_cmd[@]}" shell logcat -b all -d > "$log_file" 2>&1 || true
  "${adb_cmd[@]}" shell logcat -b crash -d > "$crash_file" 2>&1 || true
  tr -d '\r' < "$log_file" > "$log_file.tmp"
  mv "$log_file.tmp" "$log_file"
  tr -d '\r' < "$crash_file" > "$crash_file.tmp"
  mv "$crash_file.tmp" "$crash_file"

  perf_absent_count="$(count_regex "perf aidl service doesn't exist" "$log_file")"
  composer_hint_failure_count="$(count_regex "ReqTidChangeOffload: Failed to send HWC's tid" "$log_file")"
  perf_target_init_incomplete_count="$(count_regex "Request not Submitted as Target Init is not Complete" "$log_file")"
  generic_cpu_hint_failure_count="$(count_regex 'CPUHint::.*(Failed|not Submitted)' "$log_file")"
  composer_tid_success_count="$(count_regex "Successfully sent HWC's tid" "$log_file")"
  perf_abort_count="$(count_regex 'perf2.*(abort|fatal|status=-3)|Check failed: status == STATUS_OK.*status=-3' "$log_file")"
  perf_linker_count="$(count_regex 'CANNOT LINK EXECUTABLE.*perf2|perf2.*cannot locate symbol' "$log_file")"
  perf_exit_restart_count="$(count_regex "Service '$perf_init_service'.*(exited|restarting)|service $perf_init_service.*(exited|restarting)" "$log_file")"
  { grep -Ei 'avc: denied.*scontext=u:r:vendor_hal_perf_default:s0' "$log_file" || true; } \
    > "$boot_dir/perf_hal_focused_avc.txt"
  focused_perf_hal_avc_count="$(wc -l < "$boot_dir/perf_hal_focused_avc.txt")"
  { grep -Ei 'avc: denied.*scontext=u:r:system_suspend:s0.*tcontext=u:object_r:sysfs:s0' "$log_file" || true; } \
    > "$boot_dir/system_suspend_generic_sysfs_avc.txt"
  broad_system_suspend_sysfs_avc_count="$(wc -l < "$boot_dir/system_suspend_generic_sysfs_avc.txt")"
  sed -n 's/.*name="\([^"]*\)".*/\1/p' "$boot_dir/system_suspend_generic_sysfs_avc.txt" | \
    sort | uniq -c > "$boot_dir/system_suspend_generic_sysfs_avc_name_breakdown.txt"

  [[ "$(adb_state)" == "device" ]] || failures=$((failures + 1))
  [[ "$(adb_value getprop sys.boot_completed)" == "1" ]] || failures=$((failures + 1))
  [[ "$(adb_value getprop ro.serialno)" == "$serial" ]] || failures=$((failures + 1))
  [[ "$(adb_value getprop ro.boot.slot_suffix)" == "$expected_slot" ]] || failures=$((failures + 1))
  [[ "$(adb_value getprop ro.vendor.build.fingerprint)" == "$expected_vendor_fingerprint" ]] || failures=$((failures + 1))
  [[ "$(adb_value getenforce)" == "Enforcing" ]] || failures=$((failures + 1))
  [[ "$(adb_value id -u)" == "2000" ]] || failures=$((failures + 1))
  if ! [[ "$boot_elapsed" =~ ^[0-9]+$ ]] || (( boot_elapsed > max_boot_seconds )); then
    failures=$((failures + 1))
  fi
  [[ "$init_state" == "running" ]] || failures=$((failures + 1))
  [[ "$pid_before" =~ ^[0-9]+$ ]] || failures=$((failures + 1))
  [[ "$pid_before" == "$pid_after" ]] || failures=$((failures + 1))
  grep -Fq "Service $perf_instance: found" "$boot_dir/perf_service_check.txt" || failures=$((failures + 1))
  (( perf_absent_count == 0 )) || failures=$((failures + 1))
  (( composer_hint_failure_count == 0 )) || failures=$((failures + 1))
  (( perf_target_init_incomplete_count == 0 )) || failures=$((failures + 1))
  (( generic_cpu_hint_failure_count == 0 )) || failures=$((failures + 1))
  (( perf_abort_count == 0 )) || failures=$((failures + 1))
  (( perf_linker_count == 0 )) || failures=$((failures + 1))
  (( perf_exit_restart_count == 0 )) || failures=$((failures + 1))
  (( focused_perf_hal_avc_count == 0 )) || failures=$((failures + 1))

  ucsi_path_count="$(grep -Ec '^ucsi_path=.*/wakeup[0-9]+$' "$ucsi_file" 2>/dev/null || true)"
  ucsi_wakeup_entry_count="$(grep -Ec '^ucsi_wakeup_entry=' "$ucsi_file" 2>/dev/null || true)"
  ucsi_inode_value_count="$(grep -Ec '^ucsi_(dir|child_[^=]+)_inode=[0-9]+$' "$ucsi_file" 2>/dev/null || true)"
  ucsi_wakeup_context_count="$(grep -Ec '^ucsi_(dir|child_[^=]+)_context=u:object_r:sysfs_wakeup:s0$' "$ucsi_file" 2>/dev/null || true)"
  ucsi_child_unknown_context_count="$(grep -Ec '^ucsi_child_[^=]+_context=unknown$' "$ucsi_file" 2>/dev/null || true)"
  ucsi_child_unknown_inode_count="$(grep -Ec '^ucsi_child_[^=]+_inode=unknown$' "$ucsi_file" 2>/dev/null || true)"
  ucsi_stat_unknown_count="$(grep -Ec '^ucsi_stat_[^=]+=unknown$' "$ucsi_file" 2>/dev/null || true)"
  ucsi_numeric_stat_count="$(grep -Ec '^ucsi_stat_(active_count|event_count|active_time_ms|total_time_ms|max_time_ms|last_change_ms)=[0-9]+$' "$ucsi_file" 2>/dev/null || true)"
  ucsi_sibling_context_count="$(grep -Ec '^ucsi_sibling_(type|online)_context=u:object_r:sysfs_batteryinfo:s0$' "$ucsi_file" 2>/dev/null || true)"
  ucsi_dir_mode="$(awk -F= '$1 == "ucsi_dir_mode" {print $2; exit}' "$ucsi_file")"
  ucsi_root_context="$(awk -F= '$1 == "ucsi_root_context" {print $2; exit}' "$ucsi_file")"
  ucsi_negative_uevent_context="$(awk -F= '$1 == "ucsi_negative_uevent_context" {print $2; exit}' "$ucsi_file")"
  ucsi_negative_uevent_present="$(awk -F= '$1 == "ucsi_negative_uevent_present" {print $2; exit}' "$ucsi_file")"
  ucsi_index=unknown
  ucsi_wakeup_exact_set=0
  if (( ucsi_path_count == 1 )); then
    ucsi_path="$(awk -F= '$1 == "ucsi_path" {print $2; exit}' "$ucsi_file")"
    if [[ "$ucsi_path" =~ /wakeup([0-9]+)$ ]]; then
      ucsi_index="${BASH_REMATCH[1]}"
    fi
    if (( ucsi_wakeup_entry_count == 1 )) && \
       grep -Fxq "ucsi_wakeup_entry=$ucsi_path" "$ucsi_file"; then
      ucsi_wakeup_exact_set=1
    fi
  fi
  power_policy_expected_count_value="$(power_policy_expected_count "$power_file")"
  (( power_policy_expected_count_value == 10 )) || failures=$((failures + 1))
  if (( require_ucsi )); then
    [[ "$system_suspend_pid_before" =~ ^[0-9]+$ && \
       "$system_suspend_pid_before" == "$system_suspend_pid_after" ]] || failures=$((failures + 1))
    grep -Fq 'Service android.system.suspend.ISystemSuspend/default: found' \
      "$boot_dir/system_suspend_service_check.txt" || failures=$((failures + 1))
    [[ "$kwl_line_count" == 1 ]] || failures=$((failures + 1))
    [[ "${kwl_time_ms:-unknown}" =~ ^[0-9]+$ && "${kwl_count:-unknown}" =~ ^[0-9]+$ ]] || failures=$((failures + 1))
    [[ "${kwl_current_ms:-unknown}" =~ ^-?[0-9]+$ && "${kwl_max_ms:-unknown}" =~ ^-?[0-9]+$ ]] || failures=$((failures + 1))
    (( ucsi_path_count == 1 )) || failures=$((failures + 1))
    (( ucsi_wakeup_entry_count == 1 )) || failures=$((failures + 1))
    (( ucsi_wakeup_exact_set == 1 )) || failures=$((failures + 1))
    [[ "$ucsi_index" =~ ^[0-9]+$ ]] || failures=$((failures + 1))
    [[ "$ucsi_dir_mode" == 755 ]] || failures=$((failures + 1))
    (( ucsi_inode_value_count == 1 )) || failures=$((failures + 1))
    (( ucsi_wakeup_context_count == 1 )) || failures=$((failures + 1))
    (( ucsi_child_unknown_context_count == 7 )) || failures=$((failures + 1))
    (( ucsi_child_unknown_inode_count == 7 )) || failures=$((failures + 1))
    (( ucsi_stat_unknown_count == 7 && ucsi_numeric_stat_count == 0 )) || failures=$((failures + 1))
    (( ucsi_sibling_context_count == 2 )) || failures=$((failures + 1))
    (( broad_system_suspend_sysfs_avc_count == 0 )) || failures=$((failures + 1))
    [[ "$ucsi_root_context" =~ ^u:object_r:[a-z0-9_]+:s0$ && \
       "$ucsi_root_context" != "u:object_r:sysfs_wakeup:s0" ]] || failures=$((failures + 1))
    [[ "$ucsi_negative_uevent_present" == 1 ]] || failures=$((failures + 1))
    [[ "$ucsi_negative_uevent_context" != "u:object_r:sysfs_wakeup:s0" && \
       ( "$ucsi_negative_uevent_context" == unknown || \
         "$ucsi_negative_uevent_context" =~ ^u:object_r:[a-z0-9_]+:s0$ ) ]] || failures=$((failures + 1))
  fi

  {
    printf 'perf_absent_count=%s\n' "$perf_absent_count"
    printf 'composer_hint_failure_count=%s\n' "$composer_hint_failure_count"
    printf 'perf_target_init_incomplete_count=%s\n' "$perf_target_init_incomplete_count"
    printf 'generic_cpu_hint_failure_count=%s\n' "$generic_cpu_hint_failure_count"
    printf 'composer_tid_success_count=%s\n' "$composer_tid_success_count"
    printf 'perf_abort_count=%s\n' "$perf_abort_count"
    printf 'perf_linker_count=%s\n' "$perf_linker_count"
    printf 'perf_exit_restart_count=%s\n' "$perf_exit_restart_count"
    printf 'focused_perf_hal_avc_count=%s\n' "$focused_perf_hal_avc_count"
    printf 'broad_system_suspend_generic_sysfs_avc_count=%s\n' "$broad_system_suspend_sysfs_avc_count"
    printf 'ucsi_path_count=%s\n' "$ucsi_path_count"
    printf 'ucsi_wakeup_entry_count=%s\n' "$ucsi_wakeup_entry_count"
    printf 'ucsi_wakeup_exact_set=%s\n' "$ucsi_wakeup_exact_set"
    printf 'ucsi_index=%s\n' "$ucsi_index"
    printf 'ucsi_inode_value_count=%s\n' "$ucsi_inode_value_count"
    printf 'ucsi_wakeup_context_count=%s\n' "$ucsi_wakeup_context_count"
    printf 'ucsi_child_unknown_context_count=%s\n' "$ucsi_child_unknown_context_count"
    printf 'ucsi_child_unknown_inode_count=%s\n' "$ucsi_child_unknown_inode_count"
    printf 'ucsi_stat_unknown_count=%s\n' "$ucsi_stat_unknown_count"
    printf 'ucsi_numeric_stat_count=%s\n' "$ucsi_numeric_stat_count"
    printf 'ucsi_dir_mode=%s\n' "$ucsi_dir_mode"
    printf 'ucsi_sibling_context_count=%s\n' "$ucsi_sibling_context_count"
    printf 'system_suspend_pid_before=%s\n' "$system_suspend_pid_before"
    printf 'system_suspend_pid_after=%s\n' "$system_suspend_pid_after"
    printf 'ucsi_batterystats_kwl_line_count=%s\n' "$kwl_line_count"
    printf 'ucsi_batterystats_kwl_time_ms=%s\n' "${kwl_time_ms:-unknown}"
    printf 'ucsi_batterystats_kwl_count=%s\n' "${kwl_count:-unknown}"
    printf 'ucsi_batterystats_kwl_current_ms=%s\n' "${kwl_current_ms:-unknown}"
    printf 'ucsi_batterystats_kwl_max_ms=%s\n' "${kwl_max_ms:-unknown}"
    printf 'ucsi_root_context=%s\n' "$ucsi_root_context"
    printf 'ucsi_negative_uevent_context=%s\n' "$ucsi_negative_uevent_context"
    printf 'ucsi_negative_uevent_present=%s\n' "$ucsi_negative_uevent_present"
    printf 'power_policy_expected_count=%s\n' "$power_policy_expected_count_value"
    printf 'failure_count=%s\n' "$failures"
  } > "$boot_dir/classification.env"

  (( failures == 0 ))
}

{
  printf 'serial=%s\n' "$serial"
  printf 'boots=%s\n' "$boots"
  printf 'wait_seconds=%s\n' "$wait_seconds"
  printf 'settle_seconds=%s\n' "$settle_seconds"
  printf 'max_boot_seconds=%s\n' "$max_boot_seconds"
  printf 'expected_slot=%s\n' "$expected_slot"
  printf 'require_ucsi=%s\n' "$require_ucsi"
  printf 'candidate_vendor_image=%s\n' "$candidate_vendor_image"
  printf 'candidate_vendor_sha256=%s\n' "$candidate_vendor_sha256"
  printf 'candidate_odm_image=%s\n' "${candidate_odm_image:-not_required}"
  printf 'candidate_odm_sha256=%s\n' "$candidate_odm_sha256"
  printf 'candidate_vbmeta_image=%s\n' "${candidate_vbmeta_image:-not_required}"
  printf 'candidate_vbmeta_sha256=%s\n' "$candidate_vbmeta_sha256"
  printf 'ucsi_policy_cil=%s\n' "${ucsi_policy_cil:-not_required}"
  printf 'ucsi_policy_cil_sha256=%s\n' "$ucsi_policy_cil_sha256"
  printf 'expected_vendor_fingerprint=%s\n' "$expected_vendor_fingerprint"
  printf 'start=%s\n' "$(date -Is)"
  printf 'device_mutation=normal_android_reboot_N\n'
  printf 'scope=reboot_registration_stability_only_not_ticket_closure\n'
} > "$artifact_dir/run_config.env"

final_summary_written=0
write_interrupted_summary() {
  local rc="$1"
  if (( final_summary_written == 0 )); then
    {
      printf 'end=%s\n' "$(date -Is)"
      printf 'classification=tb321fu_perf_ucsi_reboot_stability_fail_interrupted\n'
      printf 'exit_status=%s\n' "$rc"
      printf 'scope=not_ticket_closure\n'
    } > "$artifact_dir/summary.env"
  fi
}
trap 'write_interrupted_summary "$?"' EXIT
trap 'exit 130' INT TERM

actual_adb_serial="$("${adb_cmd[@]}" get-serialno 2>/dev/null | tr -d '\r' || true)"
actual_prop_serial="$(adb_value getprop ro.serialno)"
actual_preflight_slot="$(adb_value getprop ro.boot.slot_suffix)"
actual_preflight_vendor_fingerprint="$(adb_value getprop ro.vendor.build.fingerprint)"
if [[ "$actual_adb_serial" != "$serial" || "$actual_prop_serial" != "$serial" || \
      "$actual_preflight_slot" != "$expected_slot" || \
      "$actual_preflight_vendor_fingerprint" != "$expected_vendor_fingerprint" ]]; then
  printf 'identity_check=fail adb_serial=%s prop_serial=%s expected=%s slot=%s expected_slot=%s vendor_fingerprint=%s expected_vendor_fingerprint=%s\n' \
    "${actual_adb_serial:-missing}" "${actual_prop_serial:-missing}" "$serial" \
    "${actual_preflight_slot:-missing}" "$expected_slot" \
    "${actual_preflight_vendor_fingerprint:-missing}" "$expected_vendor_fingerprint" \
    > "$artifact_dir/identity_check.env"
  {
    printf 'end=%s\n' "$(date -Is)"
    printf 'classification=tb321fu_perf_ucsi_reboot_stability_fail_identity_preflight\n'
    printf 'scope=not_ticket_closure\n'
  } > "$artifact_dir/summary.env"
  final_summary_written=1
  exit 1
fi
{
  printf 'identity_check=pass\n'
  printf 'adb_serial=%s\n' "$actual_adb_serial"
  printf 'prop_serial=%s\n' "$actual_prop_serial"
  printf 'preflight_slot=%s\n' "$actual_preflight_slot"
  printf 'preflight_build_fingerprint=%s\n' "$(adb_value getprop ro.build.fingerprint)"
  printf 'preflight_vendor_build_fingerprint=%s\n' "$(adb_value getprop ro.vendor.build.fingerprint)"
  printf 'preflight_boot_id=%s\n' "$(adb_value cat /proc/sys/kernel/random/boot_id)"
} > "$artifact_dir/identity_check.env"

overall_failures=0
stopped_reason=none
previous_boot_id="$(adb_value cat /proc/sys/kernel/random/boot_id)"
for boot_number in $(seq 1 "$boots"); do
  boot_dir="$(printf '%s/boot_%02d' "$artifact_dir" "$boot_number")"
  mkdir -p "$boot_dir"
  if [[ "$(adb_state)" != "device" || \
        ! "$previous_boot_id" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]; then
    stopped_reason="unsafe_pre_reboot_state_boot_${boot_number}"
    overall_failures=$((overall_failures + 1))
    break
  fi
  reboot_rc=0
  {
    printf 'previous_boot_id=%s\n' "$previous_boot_id"
    printf 'reboot_start=%s\n' "$(date -Is)"
    if "${adb_cmd[@]}" reboot; then
      reboot_rc=0
    else
      reboot_rc=$?
    fi
    printf 'reboot_command_returned=%s\n' "$(date -Is)"
    printf 'reboot_rc=%s\n' "$reboot_rc"
  } > "$boot_dir/reboot.env" 2>&1
  if (( reboot_rc != 0 )); then
    stopped_reason="adb_reboot_failed_boot_${boot_number}_rc_${reboot_rc}"
    overall_failures=$((overall_failures + 1))
    break
  fi
  if ! wait_for_boot "$boot_dir" "$previous_boot_id"; then
    printf 'boot_wait=fail\n' > "$boot_dir/boot_wait_result.env"
    overall_failures=$((overall_failures + 1))
    stopped_reason="boot_wait_timeout_stopped_before_next_reboot_boot_${boot_number}"
    break
  fi
  printf 'boot_wait=pass\n' > "$boot_dir/boot_wait_result.env"
  if ! collect_boot "$boot_number" "$boot_dir"; then
    overall_failures=$((overall_failures + 1))
  fi
  previous_boot_id="$(awk -F= '$1 == "boot_id" {print $2; exit}' "$boot_dir/state.env")"
done

boot_id_count="$(
  find "$artifact_dir" -mindepth 2 -maxdepth 2 -name state.env -type f \
    -exec awk -F= '$1 == "boot_id" {print $2}' {} + 2>/dev/null |
    sed '/^$/d' | sort -u | wc -l
)"
completed_boot_count="$(find "$artifact_dir" -maxdepth 2 -name classification.env -type f | wc -l)"
candidate_vendor_sha256_after="$(sha256sum "$candidate_vendor_image" | awk '{print $1}')"
candidate_odm_sha256_after=not_required
candidate_vbmeta_sha256_after=not_required
ucsi_policy_cil_sha256_after=not_required
ucsi_index_recorded_boot_count=0
ucsi_wakeup_exact_set_boot_count=0
power_policy_10_of_10_boot_count=0
system_suspend_observer_boot_count=0
system_suspend_generic_sysfs_avc_zero_boot_count=0
ucsi_indexes=()
for boot_number in $(seq 1 "$boots"); do
  classification_file="$(printf '%s/boot_%02d/classification.env' "$artifact_dir" "$boot_number")"
  [[ -f "$classification_file" ]] || continue
  ucsi_index_value="$(awk -F= '$1 == "ucsi_index" {print $2; exit}' "$classification_file")"
  if [[ "$ucsi_index_value" =~ ^[0-9]+$ ]]; then
    ucsi_indexes+=("$ucsi_index_value")
    ucsi_index_recorded_boot_count=$((ucsi_index_recorded_boot_count + 1))
  fi
  if grep -Fxq 'ucsi_wakeup_exact_set=1' "$classification_file"; then
    ucsi_wakeup_exact_set_boot_count=$((ucsi_wakeup_exact_set_boot_count + 1))
  fi
  if grep -Fxq 'power_policy_expected_count=10' "$classification_file"; then
    power_policy_10_of_10_boot_count=$((power_policy_10_of_10_boot_count + 1))
  fi
  if grep -Eq '^system_suspend_pid_before=[0-9]+$' "$classification_file" && \
     grep -Fxq 'ucsi_batterystats_kwl_line_count=1' "$classification_file"; then
    system_suspend_observer_boot_count=$((system_suspend_observer_boot_count + 1))
  fi
  if grep -Fxq 'broad_system_suspend_generic_sysfs_avc_count=0' "$classification_file"; then
    system_suspend_generic_sysfs_avc_zero_boot_count=$((system_suspend_generic_sysfs_avc_zero_boot_count + 1))
  fi
done
if ((${#ucsi_indexes[@]})); then
  ucsi_index_list="$(IFS=,; printf '%s' "${ucsi_indexes[*]}")"
  ucsi_unique_index_count="$(printf '%s\n' "${ucsi_indexes[@]}" | sort -u | wc -l)"
else
  ucsi_index_list=none
  ucsi_unique_index_count=0
fi
if (( require_ucsi )); then
  candidate_odm_sha256_after="$(sha256sum "$candidate_odm_image" | awk '{print $1}')"
  candidate_vbmeta_sha256_after="$(sha256sum "$candidate_vbmeta_image" | awk '{print $1}')"
  ucsi_policy_cil_sha256_after="$(sha256sum "$ucsi_policy_cil" | awk '{print $1}')"
  (( ucsi_index_recorded_boot_count == boots )) || overall_failures=$((overall_failures + 1))
  (( ucsi_wakeup_exact_set_boot_count == boots )) || overall_failures=$((overall_failures + 1))
  (( system_suspend_observer_boot_count == boots )) || overall_failures=$((overall_failures + 1))
  (( system_suspend_generic_sysfs_avc_zero_boot_count == boots )) || overall_failures=$((overall_failures + 1))
fi
(( power_policy_10_of_10_boot_count == boots )) || overall_failures=$((overall_failures + 1))
if (( boot_id_count != boots )); then
  overall_failures=$((overall_failures + 1))
fi
if (( completed_boot_count != boots )); then
  overall_failures=$((overall_failures + 1))
fi
if [[ "$candidate_vendor_sha256_after" != "$candidate_vendor_sha256" ]]; then
  overall_failures=$((overall_failures + 1))
fi
if [[ "$candidate_odm_sha256_after" != "$candidate_odm_sha256" ]]; then
  overall_failures=$((overall_failures + 1))
fi
if [[ "$candidate_vbmeta_sha256_after" != "$candidate_vbmeta_sha256" ]]; then
  overall_failures=$((overall_failures + 1))
fi
if [[ "$ucsi_policy_cil_sha256_after" != "$ucsi_policy_cil_sha256" ]]; then
  overall_failures=$((overall_failures + 1))
fi

{
  printf 'end=%s\n' "$(date -Is)"
  printf 'requested_boot_count=%s\n' "$boots"
  printf 'completed_boot_count=%s\n' "$completed_boot_count"
  printf 'unique_boot_id_count=%s\n' "$boot_id_count"
  printf 'candidate_vendor_sha256_before=%s\n' "$candidate_vendor_sha256"
  printf 'candidate_vendor_sha256_after=%s\n' "$candidate_vendor_sha256_after"
  printf 'candidate_odm_sha256_before=%s\n' "$candidate_odm_sha256"
  printf 'candidate_odm_sha256_after=%s\n' "$candidate_odm_sha256_after"
  printf 'candidate_vbmeta_sha256_before=%s\n' "$candidate_vbmeta_sha256"
  printf 'candidate_vbmeta_sha256_after=%s\n' "$candidate_vbmeta_sha256_after"
  printf 'ucsi_policy_cil_sha256_before=%s\n' "$ucsi_policy_cil_sha256"
  printf 'ucsi_policy_cil_sha256_after=%s\n' "$ucsi_policy_cil_sha256_after"
  printf 'ucsi_index_list=%s\n' "$ucsi_index_list"
  printf 'ucsi_index_recorded_boot_count=%s\n' "$ucsi_index_recorded_boot_count"
  printf 'ucsi_unique_index_count=%s\n' "$ucsi_unique_index_count"
  printf 'ucsi_wakeup_exact_set_boot_count=%s\n' "$ucsi_wakeup_exact_set_boot_count"
  printf 'power_policy_10_of_10_boot_count=%s\n' "$power_policy_10_of_10_boot_count"
  printf 'system_suspend_observer_boot_count=%s\n' "$system_suspend_observer_boot_count"
  printf 'system_suspend_generic_sysfs_avc_zero_boot_count=%s\n' \
    "$system_suspend_generic_sysfs_avc_zero_boot_count"
  printf 'require_ucsi=%s\n' "$require_ucsi"
  printf 'stopped_reason=%s\n' "$stopped_reason"
  printf 'overall_failure_count=%s\n' "$overall_failures"
  if (( overall_failures == 0 )); then
    printf 'classification=tb321fu_perf_ucsi_reboot_stability_pass_not_ticket_closure\n'
  else
    printf 'classification=tb321fu_perf_ucsi_reboot_stability_fail\n'
  fi
  printf 'scope=not_ticket_closure_requires_separate_workload_and_consumer_gates\n'
} > "$artifact_dir/summary.env"

final_summary_written=1
cat "$artifact_dir/summary.env"
(( overall_failures == 0 ))
