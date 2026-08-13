#!/usr/bin/env bash
set -euo pipefail

serial="${TB321FU_SERIAL:-HA2C5K1V}"
duration_seconds=75
sample_interval_seconds=5
artifact_dir=""
candidate_vendor_image=""
expected_vendor_fingerprint=""
expected_slot="_a"
expected_package="com.google.android.youtube"
expect_unexercised=0
retry_cessation_startup_dir=""
dry_run=0

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(realpath "$script_dir/../../../..")"
cpuhint_source="$repo_root/hardware/qcom-caf/sm8650/display/composer/cpuhint.cpp"
hwc_display_builtin_source="$repo_root/hardware/qcom-caf/sm8650/display/composer/hwc_display_builtin.cpp"
hwc_session_source="$repo_root/hardware/qcom-caf/sm8650/display/composer/hwc_session.cpp"
debug_handler_source="$repo_root/hardware/qcom-caf/sm8650/display/libdebug/debug_handler.h"
expected_cpuhint_source_sha256="362c389716c677543d17c86ab0a03699744d811ae008971f9de7e3ea5d739030"
expected_hwc_display_builtin_source_sha256="ccc78c48c6c8198885776a51c32adcaaf55245ee511128419d8883a71b69f8a6"
expected_hwc_session_source_sha256="f11624b5e3e9d676c2049855279ddbe48711f382bc01d1afab2f0b43468bc792"
expected_debug_handler_source_sha256="44d32db4f7b4e9b2b01da091cc1bc0556facbbc9fdc0c02e19b19e4ef29f5d83"

usage() {
  cat <<'EOF'
Usage: tb321fu_perf_workload_gate.sh [options]

Options:
  --serial SERIAL
  --duration-seconds N              Must be >= 60. Default: 75.
  --sample-interval-seconds N       Default: 5.
  --artifact-dir DIR
  --candidate-vendor-image FILE     Exact host candidate vendor.img.
  --expected-vendor-fingerprint VALUE
  --expected-slot _a|_b             Default: _a.
  --expected-package PACKAGE        Default: com.google.android.youtube.
  --expect-unexercised              Paused/idle negative control. This mode
                                    must observe no PERF hint attempt and
                                    deliberately exits nonzero.
  --retry-cessation-startup-dir DIR
                                    Explicit same-boot startup evidence with
                                    a prior ReqTidChangeOffload failure. When
                                    the reviewed success log is verbosity-
                                    gated, admit only the fail-closed retry-
                                    cessation proof.
  --dry-run
  -h, --help

Start a long video in the expected package and leave it playing in the
foreground before invoking this tool. The gate is read-only: it does not
launch or control apps, reboot, use adb root, clear logs, change properties,
flash, wipe, or access FRP contents. It requires positive current-boot PERF
hint delivery plus >=60 seconds of active playback with zero paired provider
failures. Camera, protected playback, human display and other consumer gates
remain separate requirements.

Use --expect-unexercised only while the expected package is foreground but
paused/idle. A valid negative control emits workload_hint_state=unexercised and
still exits nonzero, proving that an unexercised window cannot pass the gate.

Use --retry-cessation-startup-dir only for the reviewed composer source hashes
pinned by this tool. It requires the same boot and composer PID as an earlier
unconditional failure, the large-composition property enabled, verbose logging
disabled, refresh below 90 Hz for the entire window, continuous media/frame
progress, a healthy provider, and zero paired failures. A qualifying run emits
workload_hint_state=exercised_pass_by_retry_cessation. Without the explicit
reference failure, a window with no visible success remains unexercised and
fails closed.
EOF
}

while (($#)); do
  case "$1" in
    --serial) serial="${2:?missing --serial value}"; shift 2 ;;
    --duration-seconds) duration_seconds="${2:?missing --duration value}"; shift 2 ;;
    --sample-interval-seconds) sample_interval_seconds="${2:?missing interval value}"; shift 2 ;;
    --artifact-dir) artifact_dir="${2:?missing artifact value}"; shift 2 ;;
    --candidate-vendor-image) candidate_vendor_image="${2:?missing candidate value}"; shift 2 ;;
    --expected-vendor-fingerprint) expected_vendor_fingerprint="${2:?missing fingerprint value}"; shift 2 ;;
    --expected-slot) expected_slot="${2:?missing slot value}"; shift 2 ;;
    --expected-package) expected_package="${2:?missing package value}"; shift 2 ;;
    --expect-unexercised) expect_unexercised=1; shift ;;
    --retry-cessation-startup-dir) retry_cessation_startup_dir="${2:?missing startup evidence value}"; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

for value_name in duration_seconds sample_interval_seconds; do
  value="${!value_name}"
  [[ "$value" =~ ^[0-9]+$ ]] || {
    echo "--${value_name//_/-} must be an integer" >&2
    exit 2
  }
done
if (( duration_seconds < 60 || sample_interval_seconds < 1 )); then
  echo "Require duration-seconds >= 60 and sample-interval-seconds >= 1" >&2
  exit 2
fi
if [[ "$expected_slot" != "_a" && "$expected_slot" != "_b" ]]; then
  echo "--expected-slot must be _a or _b" >&2
  exit 2
fi
if ! [[ "$expected_package" =~ ^[A-Za-z0-9_.]+$ ]]; then
  echo "--expected-package contains unsupported characters" >&2
  exit 2
fi
if (( expect_unexercised )) && [[ -n "$retry_cessation_startup_dir" ]]; then
  echo "--expect-unexercised and --retry-cessation-startup-dir are mutually exclusive" >&2
  exit 2
fi
if [[ -z "$artifact_dir" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/tb321fu_perf_workload_gate_$(date +%Y%m%d_%H%M%S)"
fi

if (( dry_run )); then
  printf 'dry_run=1\nserial=%s\nduration_seconds=%s\nsample_interval_seconds=%s\n' \
    "$serial" "$duration_seconds" "$sample_interval_seconds"
  printf 'artifact_dir=%s\ncandidate_vendor_image=%s\nexpected_vendor_fingerprint=%s\n' \
    "$artifact_dir" "${candidate_vendor_image:-missing}" \
    "${expected_vendor_fingerprint:-missing}"
  printf 'expected_slot=%s\nexpected_package=%s\nexpect_unexercised=%s\ndevice_mutation=none\n' \
    "$expected_slot" "$expected_package" "$expect_unexercised"
  printf 'retry_cessation_startup_dir=%s\n' \
    "${retry_cessation_startup_dir:-missing}"
  exit 0
fi

if [[ -z "$candidate_vendor_image" || ! -f "$candidate_vendor_image" ]]; then
  echo "--candidate-vendor-image must name an existing regular file" >&2
  exit 2
fi
candidate_vendor_image="$(realpath "$candidate_vendor_image")"
candidate_vendor_sha256="$(sha256sum "$candidate_vendor_image" | awk '{print $1}')"
[[ -n "$expected_vendor_fingerprint" ]] || {
  echo "--expected-vendor-fingerprint is required" >&2
  exit 2
}

retry_cessation_enabled=0
reference_boot_id="missing"
reference_failure_count=0
reference_composer_pid="missing"
reference_composer_pid_count=0
reference_failure_first_timestamp="missing"
reference_capture_timestamp="missing"
reference_capture_epoch=0
if [[ -n "$retry_cessation_startup_dir" ]]; then
  retry_cessation_enabled=1
  [[ -d "$retry_cessation_startup_dir" ]] || {
    echo "--retry-cessation-startup-dir must name an existing directory" >&2
    exit 2
  }
  retry_cessation_startup_dir="$(realpath "$retry_cessation_startup_dir")"
  for required in state.env logcat_all.txt; do
    [[ -f "$retry_cessation_startup_dir/$required" ]] || {
      echo "retry-cessation evidence is missing $required" >&2
      exit 2
    }
  done
  reference_boot_id="$(sed -n 's/^boot_id=//p' "$retry_cessation_startup_dir/state.env" | head -n1)"
  reference_capture_timestamp="$(sed -n 's/^timestamp=//p' "$retry_cessation_startup_dir/state.env" | head -n1)"
  reference_failure_count="$({ grep -E "CPUHint::ReqTidChangeOffload: Failed to send HWC's tid:[0-9]+" \
    "$retry_cessation_startup_dir/logcat_all.txt" 2>/dev/null || true; } | wc -l)"
  reference_composer_pid_count="$({ grep -E "CPUHint::ReqTidChangeOffload: Failed to send HWC's tid:[0-9]+" \
    "$retry_cessation_startup_dir/logcat_all.txt" 2>/dev/null || true; } | awk '{print $3}' | sort -u | sed '/^$/d' | wc -l)"
  reference_composer_pid="$({ grep -E "CPUHint::ReqTidChangeOffload: Failed to send HWC's tid:[0-9]+" \
    "$retry_cessation_startup_dir/logcat_all.txt" 2>/dev/null || true; } | awk 'NR == 1 {print $3}')"
  reference_failure_first_timestamp="$({ grep -E "CPUHint::ReqTidChangeOffload: Failed to send HWC's tid:[0-9]+" \
    "$retry_cessation_startup_dir/logcat_all.txt" 2>/dev/null || true; } | awk 'NR == 1 {print $1 " " $2}')"
  if reference_capture_epoch="$(date -d "$reference_capture_timestamp" +%s 2>/dev/null)"; then
    :
  else
    reference_capture_epoch=0
  fi
fi

for source_file in "$cpuhint_source" "$hwc_display_builtin_source" \
  "$hwc_session_source" "$debug_handler_source"; do
  [[ -f "$source_file" ]] || {
    echo "reviewed composer source is missing: $source_file" >&2
    exit 2
  }
done
cpuhint_source_sha256="$(sha256sum "$cpuhint_source" | awk '{print $1}')"
hwc_display_builtin_source_sha256="$(sha256sum "$hwc_display_builtin_source" | awk '{print $1}')"
hwc_session_source_sha256="$(sha256sum "$hwc_session_source" | awk '{print $1}')"
debug_handler_source_sha256="$(sha256sum "$debug_handler_source" | awk '{print $1}')"
source_contract_match_count=0
[[ "$cpuhint_source_sha256" == "$expected_cpuhint_source_sha256" ]] && \
  source_contract_match_count=$((source_contract_match_count + 1))
[[ "$hwc_display_builtin_source_sha256" == "$expected_hwc_display_builtin_source_sha256" ]] && \
  source_contract_match_count=$((source_contract_match_count + 1))
[[ "$hwc_session_source_sha256" == "$expected_hwc_session_source_sha256" ]] && \
  source_contract_match_count=$((source_contract_match_count + 1))
[[ "$debug_handler_source_sha256" == "$expected_debug_handler_source_sha256" ]] && \
  source_contract_match_count=$((source_contract_match_count + 1))

adb_cmd=(adb -s "$serial")
perf_instance="vendor.qti.hardware.perf2.IPerf/default"
perf_init_service="perf2-hal-1-0"
perf_process="vendor.qti.hardware.perf2-hal-service"
composer_process="vendor.qti.hardware.display.composer-service"

adb_value() {
  "${adb_cmd[@]}" shell "$@" 2>/dev/null | tr -d '\r' || true
}

count_regex() {
  local pattern="$1"
  shift
  { grep -Ehi "$pattern" "$@" 2>/dev/null || true; } | wc -l
}

hint_state() {
  local success_count="$1"
  local failure_count="$2"
  if (( failure_count > 0 )); then
    printf 'exercised_fail\n'
  elif (( success_count > 0 )); then
    printf 'exercised_pass\n'
  else
    printf 'unexercised\n'
  fi
}

media_state_line() {
  awk -v pkg="$expected_package" '
    {
      needle="package=" pkg
      start=index($0, needle)
      if (start > 0) {
        nextchar=substr($0, start + length(needle), 1)
        if (nextchar == "" || nextchar !~ /[A-Za-z0-9_.]/) {
          remaining=25
          next
        }
      }
    }
    remaining > 0 && /state=PlaybackState/ {print; exit}
    remaining > 0 {remaining--}
  ' "$1"
}

media_state_number() {
  local token
  token="$(media_state_line "$1" | sed -n 's/.*PlaybackState {state=\([^,]*\),.*/\1/p')"
  if [[ "$token" =~ ^[A-Z_]+\(([0-9]+)\)$ ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  elif [[ "$token" =~ ^[0-9]+$ ]]; then
    printf '%s\n' "$token"
  fi
}

media_position() {
  media_state_line "$1" | sed -n \
    's/.*state=[^,]*, position=\([0-9][0-9]*\),.*/\1/p'
}

media_updated_time() {
  media_state_line "$1" | sed -n 's/.*updated=\([0-9][0-9]*\),.*/\1/p'
}

resumed_package_count() {
  awk -v pkg="$expected_package" \
    '/(topResumedActivity=|ResumedActivity:|mResumedActivity)/ && index($0, pkg "/") {found=1} END {print found+0}' "$1"
}

thermal_status() {
  adb_value dumpsys thermalservice | sed -n 's/^[[:space:]]*Thermal Status: //p' | head -n1
}

normalized_bool_property() {
  case "$1" in
    1|true) printf '1\n' ;;
    ""|0|false) printf '0\n' ;;
    *) printf 'unknown\n' ;;
  esac
}

active_render_fps() {
  adb_value dumpsys display | sed -n \
    's/.*mBaseDisplayInfo=DisplayInfo.*renderFrameRate \([0-9][0-9.]*\).*/\1/p' | head -n1
}

gfx_total_frames() {
  sed -n 's/^Total frames rendered: \([0-9][0-9]*\).*/\1/p' "$1" | head -n1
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

mkdir -p "$artifact_dir"
logcat_pid=""
final_summary_written=0

stop_logcat_stream() {
  local pid="$1"
  local attempt
  [[ -n "$pid" ]] || return 0
  if kill -0 "$pid" 2>/dev/null; then
    kill -TERM "$pid" 2>/dev/null || true
    for attempt in {1..20}; do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then
      kill -KILL "$pid" 2>/dev/null || true
    fi
  fi
  wait "$pid" 2>/dev/null || true
}

cleanup() {
  local rc="$1"
  stop_logcat_stream "$logcat_pid"
  if (( final_summary_written == 0 )); then
    {
      printf 'end=%s\n' "$(date -Is)"
      printf 'classification=tb321fu_perf_workload_gate_fail_interrupted\n'
      printf 'exit_status=%s\n' "$rc"
    } > "$artifact_dir/summary.env"
  fi
}
trap 'cleanup "$?"' EXIT
trap 'exit 130' INT TERM

actual_adb_serial="$("${adb_cmd[@]}" get-serialno 2>/dev/null | tr -d '\r' || true)"
actual_prop_serial="$(adb_value getprop ro.serialno)"
actual_slot="$(adb_value getprop ro.boot.slot_suffix)"
actual_vendor_fingerprint="$(adb_value getprop ro.vendor.build.fingerprint)"
if [[ "$actual_adb_serial" != "$serial" || "$actual_prop_serial" != "$serial" || \
      "$actual_slot" != "$expected_slot" || \
      "$actual_vendor_fingerprint" != "$expected_vendor_fingerprint" ]]; then
  printf 'identity_check=fail\n' > "$artifact_dir/identity.env"
  {
    printf 'end=%s\n' "$(date -Is)"
    printf 'classification=tb321fu_perf_workload_gate_fail_identity_preflight\n'
  } > "$artifact_dir/summary.env"
  final_summary_written=1
  exit 1
fi

gate_start_epoch="$(date +%s)"
boot_id_before="$(adb_value cat /proc/sys/kernel/random/boot_id)"
perf_pid_before="$(adb_value pidof "$perf_process")"
composer_pid_before="$(adb_value pidof "$composer_process")"
perf_init_before="$(adb_value getprop "init.svc.$perf_init_service")"
large_comp_raw_before="$(adb_value getprop vendor.display.enable_perf_hint_large_comp_cycle)"
large_comp_enabled_before="$(normalized_bool_property "$large_comp_raw_before")"
verbose_log_raw_before="$(adb_value getprop vendor.display.enable_verbose_log)"
verbose_log_enabled_before="$(normalized_bool_property "$verbose_log_raw_before")"
active_render_fps_before="$(active_render_fps)"
"${adb_cmd[@]}" shell service check "$perf_instance" \
  > "$artifact_dir/perf_service_check_before.txt" 2>&1 || true
"${adb_cmd[@]}" shell logcat -b all -d \
  > "$artifact_dir/current_boot_logcat_before.txt" 2>&1 || true
"${adb_cmd[@]}" shell dumpsys media_session \
  > "$artifact_dir/media_session_before.txt" 2>&1 || true
"${adb_cmd[@]}" shell dumpsys activity activities \
  > "$artifact_dir/activity_before.txt" 2>&1 || true
"${adb_cmd[@]}" shell dumpsys thermalservice \
  > "$artifact_dir/thermal_before.txt" 2>&1 || true
"${adb_cmd[@]}" shell dumpsys gfxinfo "$expected_package" \
  > "$artifact_dir/gfxinfo_before.txt" 2>&1 || true
collect_power_policy "$artifact_dir/power_policy_before.env"

media_state_before="$(media_state_number "$artifact_dir/media_session_before.txt")"
media_position_before="$(media_position "$artifact_dir/media_session_before.txt")"
gfx_frames_before="$(gfx_total_frames "$artifact_dir/gfxinfo_before.txt")"
foreground_before_count="$(resumed_package_count "$artifact_dir/activity_before.txt")"
boot_perf_tid_success_count="$(count_regex "Successfully sent HWC's tid" "$artifact_dir/current_boot_logcat_before.txt")"
boot_perf_target_init_incomplete_count="$(count_regex "Request not Submitted as Target Init is not Complete" "$artifact_dir/current_boot_logcat_before.txt")"
boot_generic_cpu_hint_failure_count="$(count_regex 'CPUHint::.*(Failed|not Submitted)' "$artifact_dir/current_boot_logcat_before.txt")"
boot_perf_abort_count="$(count_regex 'perf2.*(abort|fatal|status=-3)|Check failed: status == STATUS_OK.*status=-3' "$artifact_dir/current_boot_logcat_before.txt")"
boot_perf_linker_count="$(count_regex 'CANNOT LINK EXECUTABLE.*perf2|perf2.*cannot locate symbol' "$artifact_dir/current_boot_logcat_before.txt")"
boot_perf_exit_restart_count="$(count_regex "Service '$perf_init_service'.*(exited|restarting)|service $perf_init_service.*(exited|restarting)" "$artifact_dir/current_boot_logcat_before.txt")"
boot_focused_perf_hal_avc_count="$(count_regex 'avc: denied.*scontext=u:r:vendor_hal_perf_default:s0' "$artifact_dir/current_boot_logcat_before.txt")"
boot_pasr_hal_missing_count="$(count_regex 'AIDL pasrmanager HAL does not exist' "$artifact_dir/current_boot_logcat_before.txt")"
boot_hint_failure_count=$((boot_perf_target_init_incomplete_count + boot_generic_cpu_hint_failure_count))
boot_hint_state="$(hint_state "$boot_perf_tid_success_count" "$boot_hint_failure_count")"
power_policy_before_expected_count="$(power_policy_expected_count "$artifact_dir/power_policy_before.env")"
sleep 2
perf_pid_preflight_after="$(adb_value pidof "$perf_process")"
composer_pid_preflight_after="$(adb_value pidof "$composer_process")"

preflight_failures=0
[[ "$(adb_value getprop sys.boot_completed)" == "1" ]] || preflight_failures=$((preflight_failures + 1))
[[ "$(adb_value getenforce)" == "Enforcing" ]] || preflight_failures=$((preflight_failures + 1))
[[ "$(adb_value id -u)" == "2000" ]] || preflight_failures=$((preflight_failures + 1))
[[ "$perf_init_before" == "running" ]] || preflight_failures=$((preflight_failures + 1))
[[ "$perf_pid_before" =~ ^[0-9]+$ ]] || preflight_failures=$((preflight_failures + 1))
[[ "$perf_pid_preflight_after" == "$perf_pid_before" ]] || preflight_failures=$((preflight_failures + 1))
grep -Fq "Service $perf_instance: found" "$artifact_dir/perf_service_check_before.txt" || preflight_failures=$((preflight_failures + 1))
if (( expect_unexercised )); then
  [[ "$media_state_before" != "3" ]] || preflight_failures=$((preflight_failures + 1))
else
  [[ "$media_state_before" == "3" ]] || preflight_failures=$((preflight_failures + 1))
  [[ "$media_position_before" =~ ^[0-9]+$ ]] || preflight_failures=$((preflight_failures + 1))
fi
(( foreground_before_count > 0 )) || preflight_failures=$((preflight_failures + 1))
(( boot_perf_abort_count == 0 )) || preflight_failures=$((preflight_failures + 1))
(( boot_perf_linker_count == 0 )) || preflight_failures=$((preflight_failures + 1))
(( boot_perf_exit_restart_count == 0 )) || preflight_failures=$((preflight_failures + 1))
(( boot_focused_perf_hal_avc_count == 0 )) || preflight_failures=$((preflight_failures + 1))
(( power_policy_before_expected_count == 10 )) || preflight_failures=$((preflight_failures + 1))
if (( retry_cessation_enabled )); then
  [[ "$reference_boot_id" == "$boot_id_before" ]] || preflight_failures=$((preflight_failures + 1))
  (( reference_failure_count >= 1 )) || preflight_failures=$((preflight_failures + 1))
  (( reference_composer_pid_count == 1 )) || preflight_failures=$((preflight_failures + 1))
  [[ "$reference_composer_pid" =~ ^[0-9]+$ ]] || preflight_failures=$((preflight_failures + 1))
  [[ "$composer_pid_before" == "$reference_composer_pid" ]] || preflight_failures=$((preflight_failures + 1))
  [[ "$composer_pid_preflight_after" == "$composer_pid_before" ]] || preflight_failures=$((preflight_failures + 1))
  [[ "$large_comp_enabled_before" == "1" ]] || preflight_failures=$((preflight_failures + 1))
  [[ "$verbose_log_enabled_before" == "0" ]] || preflight_failures=$((preflight_failures + 1))
  [[ "$active_render_fps_before" =~ ^[0-9]+([.][0-9]+)?$ ]] || preflight_failures=$((preflight_failures + 1))
  if [[ "$active_render_fps_before" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    awk -v fps="$active_render_fps_before" 'BEGIN {exit !(fps < 90)}' || \
      preflight_failures=$((preflight_failures + 1))
  fi
  (( source_contract_match_count == 4 )) || preflight_failures=$((preflight_failures + 1))
  (( reference_capture_epoch > 0 && reference_capture_epoch < gate_start_epoch )) || \
    preflight_failures=$((preflight_failures + 1))
fi
if (( preflight_failures > 0 )); then
  {
    printf 'preflight_failure_count=%s\n' "$preflight_failures"
    printf 'media_state_before=%s\n' "${media_state_before:-missing}"
    printf 'media_position_before=%s\n' "${media_position_before:-missing}"
    printf 'foreground_before_count=%s\n' "$foreground_before_count"
    printf 'perf_pid_before=%s\nperf_pid_preflight_after=%s\n' \
      "$perf_pid_before" "$perf_pid_preflight_after"
    printf 'composer_pid_before=%s\ncomposer_pid_preflight_after=%s\n' \
      "${composer_pid_before:-missing}" "${composer_pid_preflight_after:-missing}"
    printf 'retry_cessation_enabled=%s\nretry_cessation_startup_dir=%s\n' \
      "$retry_cessation_enabled" "${retry_cessation_startup_dir:-missing}"
    printf 'reference_boot_id=%s\nreference_failure_count=%s\n' \
      "$reference_boot_id" "$reference_failure_count"
    printf 'reference_composer_pid=%s\nreference_composer_pid_count=%s\n' \
      "$reference_composer_pid" "$reference_composer_pid_count"
    printf 'reference_failure_first_timestamp=%s\nreference_capture_timestamp=%s\n' \
      "$reference_failure_first_timestamp" "$reference_capture_timestamp"
    printf 'large_comp_enabled_before=%s\nverbose_log_enabled_before=%s\n' \
      "$large_comp_enabled_before" "$verbose_log_enabled_before"
    printf 'active_render_fps_before=%s\nsource_contract_match_count=%s\n' \
      "${active_render_fps_before:-missing}" "$source_contract_match_count"
    printf 'boot_perf_tid_success_count=%s\n' "$boot_perf_tid_success_count"
    printf 'boot_perf_target_init_incomplete_count=%s\n' "$boot_perf_target_init_incomplete_count"
    printf 'boot_generic_cpu_hint_failure_count=%s\n' "$boot_generic_cpu_hint_failure_count"
    printf 'boot_hint_state=%s\n' "$boot_hint_state"
    printf 'boot_perf_abort_count=%s\nboot_perf_linker_count=%s\n' \
      "$boot_perf_abort_count" "$boot_perf_linker_count"
    printf 'boot_perf_exit_restart_count=%s\n' "$boot_perf_exit_restart_count"
    printf 'boot_focused_perf_hal_avc_count=%s\n' "$boot_focused_perf_hal_avc_count"
    printf 'boot_pasr_hal_missing_count=%s\n' "$boot_pasr_hal_missing_count"
    printf 'power_policy_before_expected_count=%s\n' "$power_policy_before_expected_count"
  } > "$artifact_dir/preflight.env"
  {
    printf 'end=%s\n' "$(date -Is)"
    printf 'classification=tb321fu_perf_workload_gate_fail_runtime_preflight\n'
    printf 'preflight_failure_count=%s\n' "$preflight_failures"
  } > "$artifact_dir/summary.env"
  final_summary_written=1
  exit 1
fi

{
  printf 'serial=%s\n' "$serial"
  printf 'duration_seconds=%s\n' "$duration_seconds"
  printf 'sample_interval_seconds=%s\n' "$sample_interval_seconds"
  printf 'candidate_vendor_image=%s\n' "$candidate_vendor_image"
  printf 'candidate_vendor_sha256=%s\n' "$candidate_vendor_sha256"
  printf 'expected_vendor_fingerprint=%s\n' "$expected_vendor_fingerprint"
  printf 'expected_slot=%s\n' "$expected_slot"
  printf 'expected_package=%s\n' "$expected_package"
  printf 'expect_unexercised=%s\n' "$expect_unexercised"
  printf 'boot_id_before=%s\n' "$boot_id_before"
  printf 'perf_pid_before=%s\n' "$perf_pid_before"
  printf 'perf_pid_preflight_after=%s\n' "$perf_pid_preflight_after"
  printf 'composer_pid_before=%s\ncomposer_pid_preflight_after=%s\n' \
    "$composer_pid_before" "$composer_pid_preflight_after"
  printf 'retry_cessation_enabled=%s\nretry_cessation_startup_dir=%s\n' \
    "$retry_cessation_enabled" "${retry_cessation_startup_dir:-missing}"
  printf 'reference_boot_id=%s\nreference_failure_count=%s\n' \
    "$reference_boot_id" "$reference_failure_count"
  printf 'reference_composer_pid=%s\nreference_composer_pid_count=%s\n' \
    "$reference_composer_pid" "$reference_composer_pid_count"
  printf 'reference_failure_first_timestamp=%s\nreference_capture_timestamp=%s\n' \
    "$reference_failure_first_timestamp" "$reference_capture_timestamp"
  printf 'large_comp_raw_before=%s\nlarge_comp_enabled_before=%s\n' \
    "${large_comp_raw_before:-unset}" "$large_comp_enabled_before"
  printf 'verbose_log_raw_before=%s\nverbose_log_enabled_before=%s\n' \
    "${verbose_log_raw_before:-unset}" "$verbose_log_enabled_before"
  printf 'active_render_fps_before=%s\n' "${active_render_fps_before:-missing}"
  printf 'cpuhint_source_sha256=%s\nhwc_display_builtin_source_sha256=%s\n' \
    "$cpuhint_source_sha256" "$hwc_display_builtin_source_sha256"
  printf 'hwc_session_source_sha256=%s\ndebug_handler_source_sha256=%s\n' \
    "$hwc_session_source_sha256" "$debug_handler_source_sha256"
  printf 'source_contract_match_count=%s\n' "$source_contract_match_count"
  printf 'media_state_before=%s\n' "$media_state_before"
  printf 'media_position_before=%s\n' "$media_position_before"
  printf 'gfx_frames_before=%s\n' "${gfx_frames_before:-missing}"
  printf 'boot_perf_tid_success_count=%s\n' "$boot_perf_tid_success_count"
  printf 'boot_perf_target_init_incomplete_count=%s\n' "$boot_perf_target_init_incomplete_count"
  printf 'boot_generic_cpu_hint_failure_count=%s\n' "$boot_generic_cpu_hint_failure_count"
  printf 'boot_hint_state=%s\n' "$boot_hint_state"
  printf 'boot_perf_abort_count=%s\nboot_perf_linker_count=%s\n' \
    "$boot_perf_abort_count" "$boot_perf_linker_count"
  printf 'boot_perf_exit_restart_count=%s\n' "$boot_perf_exit_restart_count"
  printf 'boot_focused_perf_hal_avc_count=%s\n' "$boot_focused_perf_hal_avc_count"
  printf 'boot_pasr_hal_missing_count=%s\n' "$boot_pasr_hal_missing_count"
  printf 'position_clock_assumption=proc_uptime_boottime_matches_PlaybackState_updated_elapsedRealtime\n'
  printf 'start=%s\n' "$(date -Is)"
  printf 'device_mutation=none\n'
} > "$artifact_dir/run_config.env"

"${adb_cmd[@]}" logcat -b all -v threadtime -T 1 \
  > "$artifact_dir/workload_logcat.txt" 2>&1 &
logcat_pid=$!
sleep 1

printf 'elapsed_s|boot_id|perf_pid|init_state|thermal_status|media_state|media_position|media_updated|estimated_position|foreground_count|composer_pid|large_comp_enabled|verbose_log_enabled|active_render_fps\n' \
  > "$artifact_dir/timeline.psv"
start_epoch="$(date +%s)"
next_sample_deadline=0
while :; do
  now_epoch="$(date +%s)"
  elapsed=$((now_epoch - start_epoch))
  "${adb_cmd[@]}" shell dumpsys media_session \
    > "$artifact_dir/media_session_sample.txt" 2>&1 || true
  sample_state="$(media_state_number "$artifact_dir/media_session_sample.txt")"
  sample_position="$(media_position "$artifact_dir/media_session_sample.txt")"
  sample_updated="$(media_updated_time "$artifact_dir/media_session_sample.txt")"
  sample_uptime_ms="$(adb_value cat /proc/uptime | awk '{printf "%.0f", $1 * 1000}')"
  estimated_position="missing"
  if [[ "$sample_state" == "3" && "$sample_position" =~ ^[0-9]+$ && \
        "$sample_updated" =~ ^[0-9]+$ && "$sample_uptime_ms" =~ ^[0-9]+$ ]] && \
     (( sample_uptime_ms >= sample_updated )); then
    estimated_position=$((sample_position + sample_uptime_ms - sample_updated))
  fi
  foreground_dump="$(adb_value dumpsys activity activities)"
  foreground_count="$(printf '%s\n' "$foreground_dump" | awk -v pkg="$expected_package" \
    '/(topResumedActivity=|ResumedActivity:|mResumedActivity)/ && index($0, pkg "/") {found=1} END {print found+0}')"
  sample_composer_pid="$(adb_value pidof "$composer_process")"
  sample_large_comp_enabled="$(normalized_bool_property \
    "$(adb_value getprop vendor.display.enable_perf_hint_large_comp_cycle)")"
  sample_verbose_log_enabled="$(normalized_bool_property \
    "$(adb_value getprop vendor.display.enable_verbose_log)")"
  sample_active_render_fps="$(active_render_fps)"
  printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
    "$elapsed" \
    "$(adb_value cat /proc/sys/kernel/random/boot_id)" \
    "$(adb_value pidof "$perf_process")" \
    "$(adb_value getprop "init.svc.$perf_init_service")" \
    "$(thermal_status)" \
    "${sample_state:-missing}" \
    "${sample_position:-missing}" \
    "${sample_updated:-missing}" \
    "$estimated_position" \
    "$foreground_count" \
    "${sample_composer_pid:-missing}" \
    "$sample_large_comp_enabled" \
    "$sample_verbose_log_enabled" \
    "${sample_active_render_fps:-missing}" >> "$artifact_dir/timeline.psv"
  after_sample_epoch="$(date +%s)"
  after_sample_elapsed=$((after_sample_epoch - start_epoch))
  (( after_sample_elapsed >= duration_seconds )) && break
  next_sample_deadline=$((next_sample_deadline + sample_interval_seconds))
  sleep_for=$((next_sample_deadline - after_sample_elapsed))
  if (( sleep_for > 0 )); then
    sleep "$sleep_for"
  fi
done
end_epoch="$(date +%s)"
elapsed_seconds=$((end_epoch - start_epoch))

logcat_stream_alive_at_end=0
if kill -0 "$logcat_pid" 2>/dev/null; then
  logcat_stream_alive_at_end=1
fi
stop_logcat_stream "$logcat_pid"
logcat_pid=""
workload_log_line_count="$(wc -l < "$artifact_dir/workload_logcat.txt")"

"${adb_cmd[@]}" shell dumpsys media_session \
  > "$artifact_dir/media_session_after.txt" 2>&1 || true
"${adb_cmd[@]}" shell dumpsys activity activities \
  > "$artifact_dir/activity_after.txt" 2>&1 || true
"${adb_cmd[@]}" shell dumpsys thermalservice \
  > "$artifact_dir/thermal_after.txt" 2>&1 || true
"${adb_cmd[@]}" shell dumpsys gfxinfo "$expected_package" \
  > "$artifact_dir/gfxinfo_after.txt" 2>&1 || true
"${adb_cmd[@]}" shell service check "$perf_instance" \
  > "$artifact_dir/perf_service_check_after.txt" 2>&1 || true
collect_power_policy "$artifact_dir/power_policy_after.env"

boot_id_after="$(adb_value cat /proc/sys/kernel/random/boot_id)"
perf_pid_after="$(adb_value pidof "$perf_process")"
composer_pid_after="$(adb_value pidof "$composer_process")"
perf_init_after="$(adb_value getprop "init.svc.$perf_init_service")"
large_comp_raw_after="$(adb_value getprop vendor.display.enable_perf_hint_large_comp_cycle)"
large_comp_enabled_after="$(normalized_bool_property "$large_comp_raw_after")"
verbose_log_raw_after="$(adb_value getprop vendor.display.enable_verbose_log)"
verbose_log_enabled_after="$(normalized_bool_property "$verbose_log_raw_after")"
active_render_fps_after="$(active_render_fps)"
media_state_after="$(media_state_number "$artifact_dir/media_session_after.txt")"
media_position_after="$(media_position "$artifact_dir/media_session_after.txt")"
gfx_frames_after="$(gfx_total_frames "$artifact_dir/gfxinfo_after.txt")"
foreground_after_count="$(resumed_package_count "$artifact_dir/activity_after.txt")"
candidate_vendor_sha256_after="$(sha256sum "$candidate_vendor_image" | awk '{print $1}')"
power_policy_after_expected_count="$(power_policy_expected_count "$artifact_dir/power_policy_after.env")"

perf_absent_count="$(count_regex "perf aidl service doesn't exist" "$artifact_dir/workload_logcat.txt")"
composer_hint_failure_count="$(count_regex "ReqTidChangeOffload: Failed to send HWC's tid" "$artifact_dir/workload_logcat.txt")"
perf_target_init_incomplete_count="$(count_regex "Request not Submitted as Target Init is not Complete" "$artifact_dir/workload_logcat.txt")"
generic_cpu_hint_failure_count="$(count_regex 'CPUHint::.*(Failed|not Submitted)' "$artifact_dir/workload_logcat.txt")"
workload_tid_success_count="$(count_regex "Successfully sent HWC's tid" "$artifact_dir/workload_logcat.txt")"
perf_abort_count="$(count_regex 'perf2.*(abort|fatal|status=-3)|Check failed: status == STATUS_OK.*status=-3' "$artifact_dir/workload_logcat.txt")"
perf_linker_count="$(count_regex 'CANNOT LINK EXECUTABLE.*perf2|perf2.*cannot locate symbol' "$artifact_dir/workload_logcat.txt")"
perf_exit_restart_count="$(count_regex "Service '$perf_init_service'.*(exited|restarting)|service $perf_init_service.*(exited|restarting)" "$artifact_dir/workload_logcat.txt")"
focused_perf_hal_avc_count="$(count_regex 'avc: denied.*scontext=u:r:vendor_hal_perf_default:s0' "$artifact_dir/workload_logcat.txt")"
pasr_hal_missing_count="$(count_regex 'AIDL pasrmanager HAL does not exist' "$artifact_dir/workload_logcat.txt")"
workload_hint_failure_count=$((perf_target_init_incomplete_count + generic_cpu_hint_failure_count))
workload_hint_state="$(hint_state "$workload_tid_success_count" "$workload_hint_failure_count")"

gfx_frame_delta=-1
if [[ "$gfx_frames_before" =~ ^[0-9]+$ && "$gfx_frames_after" =~ ^[0-9]+$ ]]; then
  gfx_frame_delta=$((gfx_frames_after - gfx_frames_before))
fi
minimum_media_delta=$((duration_seconds * 500))
minimum_gfx_frame_delta=$((duration_seconds * 5))

timeline_sample_count="$(tail -n +2 "$artifact_dir/timeline.psv" | wc -l)"
timeline_boot_id_count="$(tail -n +2 "$artifact_dir/timeline.psv" | cut -d'|' -f2 | sort -u | wc -l)"
timeline_perf_pid_count="$(tail -n +2 "$artifact_dir/timeline.psv" | cut -d'|' -f3 | sort -u | wc -l)"
timeline_composer_pid_count="$(tail -n +2 "$artifact_dir/timeline.psv" | cut -d'|' -f11 | sort -u | wc -l)"
timeline_bad_boot_id_count="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' -v id="$boot_id_before" '$2 != id {n++} END {print n+0}')"
timeline_bad_perf_pid_count="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' -v pid="$perf_pid_before" '$3 != pid {n++} END {print n+0}')"
timeline_bad_composer_pid_count="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' -v pid="$composer_pid_before" '$11 != pid {n++} END {print n+0}')"
timeline_bad_init_count="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' '$4 != "running" {n++} END {print n+0}')"
timeline_bad_thermal_count="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' '$5 != "0" {n++} END {print n+0}')"
timeline_bad_media_state_count="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' '$6 != "3" {n++} END {print n+0}')"
timeline_playing_count="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' '$6 == "3" {n++} END {print n+0}')"
timeline_unexpected_playing_count=0
if (( expect_unexercised )); then
  timeline_unexpected_playing_count="$timeline_playing_count"
fi
timeline_bad_foreground_count="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' '$10 != "1" {n++} END {print n+0}')"
timeline_bad_large_comp_count="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' '$12 != "1" {n++} END {print n+0}')"
timeline_bad_verbose_log_count="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' '$13 != "0" {n++} END {print n+0}')"
timeline_bad_active_render_fps_count="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' '$14 !~ /^[0-9]+([.][0-9]+)?$/ || $14 >= 90 {n++} END {print n+0}')"
minimum_timeline_samples=$((elapsed_seconds / (sample_interval_seconds * 2)))
if (( minimum_timeline_samples < 2 )); then
  minimum_timeline_samples=2
fi
timeline_estimated_position_min="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' '$9 ~ /^[0-9]+$/ {if (!seen || $9 < min) min=$9; seen=1} END {if (seen) print min}')"
timeline_estimated_position_max="$(tail -n +2 "$artifact_dir/timeline.psv" | awk -F'|' '$9 ~ /^[0-9]+$/ {if (!seen || $9 > max) max=$9; seen=1} END {if (seen) print max}')"
media_position_delta=-1
if [[ "$timeline_estimated_position_min" =~ ^[0-9]+$ && \
      "$timeline_estimated_position_max" =~ ^[0-9]+$ ]]; then
  media_position_delta=$((timeline_estimated_position_max - timeline_estimated_position_min))
fi

active_render_fps_after_below_90=0
if [[ "$active_render_fps_after" =~ ^[0-9]+([.][0-9]+)?$ ]] && \
   awk -v fps="$active_render_fps_after" 'BEGIN {exit !(fps < 90)}'; then
  active_render_fps_after_below_90=1
fi

retry_cessation_invariant_failure_count=0
retry_cessation_pass=0
large_comp_enabled_at_composer_init_proven_by_prior_failure=0
if (( retry_cessation_enabled )) && [[ "$workload_hint_state" == "unexercised" ]]; then
  [[ "$reference_boot_id" == "$boot_id_before" && \
     "$boot_id_before" == "$boot_id_after" ]] || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  (( reference_failure_count >= 1 && reference_composer_pid_count == 1 )) || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  [[ "$reference_composer_pid" =~ ^[0-9]+$ && \
     "$reference_composer_pid" == "$composer_pid_before" && \
     "$composer_pid_before" == "$composer_pid_preflight_after" && \
     "$composer_pid_before" == "$composer_pid_after" ]] || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  (( timeline_composer_pid_count == 1 && timeline_bad_composer_pid_count == 0 )) || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  if [[ "$large_comp_enabled_before" == "1" && \
        "$large_comp_enabled_after" == "1" ]] && \
     (( timeline_bad_large_comp_count == 0 )); then
    # The recorded same-process failure can only be emitted after the cached
    # perf_hint_large_comp_cycle_ path was enabled during composer init.
    large_comp_enabled_at_composer_init_proven_by_prior_failure=1
  else
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  fi
  [[ "$verbose_log_enabled_before" == "0" && \
     "$verbose_log_enabled_after" == "0" ]] || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  (( timeline_bad_verbose_log_count == 0 )) || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  if ! [[ "$active_render_fps_before" =~ ^[0-9]+([.][0-9]+)?$ ]] || \
     ! awk -v fps="$active_render_fps_before" 'BEGIN {exit !(fps < 90)}'; then
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  fi
  (( active_render_fps_after_below_90 == 1 && \
     timeline_bad_active_render_fps_count == 0 )) || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  (( media_position_delta >= minimum_media_delta && \
     gfx_frame_delta >= minimum_gfx_frame_delta && \
     timeline_bad_media_state_count == 0 && timeline_bad_foreground_count == 0 )) || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  (( perf_absent_count == 0 && composer_hint_failure_count == 0 && \
     perf_target_init_incomplete_count == 0 && generic_cpu_hint_failure_count == 0 && \
     perf_abort_count == 0 && perf_linker_count == 0 && \
     perf_exit_restart_count == 0 && focused_perf_hal_avc_count == 0 )) || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  grep -Fq "Service $perf_instance: found" "$artifact_dir/perf_service_check_after.txt" || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  (( source_contract_match_count == 4 )) || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  (( reference_capture_epoch > 0 && reference_capture_epoch < gate_start_epoch )) || \
    retry_cessation_invariant_failure_count=$((retry_cessation_invariant_failure_count + 1))
  if (( retry_cessation_invariant_failure_count == 0 )); then
    retry_cessation_pass=1
    workload_hint_state="exercised_pass_by_retry_cessation"
  fi
fi

failures=0
(( elapsed_seconds >= duration_seconds )) || failures=$((failures + 1))
(( logcat_stream_alive_at_end == 1 )) || failures=$((failures + 1))
(( workload_log_line_count > 10 )) || failures=$((failures + 1))
[[ "$boot_id_before" == "$boot_id_after" ]] || failures=$((failures + 1))
[[ "$perf_pid_before" == "$perf_pid_after" ]] || failures=$((failures + 1))
[[ "$perf_init_after" == "running" ]] || failures=$((failures + 1))
if (( expect_unexercised )); then
  [[ "$media_state_after" != "3" ]] || failures=$((failures + 1))
else
  [[ "$media_state_after" == "3" ]] || failures=$((failures + 1))
  (( media_position_delta >= minimum_media_delta )) || failures=$((failures + 1))
fi
(( foreground_after_count > 0 )) || failures=$((failures + 1))
grep -Fq "Service $perf_instance: found" "$artifact_dir/perf_service_check_after.txt" || failures=$((failures + 1))
[[ "$(adb_value getprop ro.serialno)" == "$serial" ]] || failures=$((failures + 1))
[[ "$(adb_value getprop ro.boot.slot_suffix)" == "$expected_slot" ]] || failures=$((failures + 1))
[[ "$(adb_value getprop ro.vendor.build.fingerprint)" == "$expected_vendor_fingerprint" ]] || failures=$((failures + 1))
[[ "$candidate_vendor_sha256_after" == "$candidate_vendor_sha256" ]] || failures=$((failures + 1))
(( power_policy_after_expected_count == 10 )) || failures=$((failures + 1))
(( perf_absent_count == 0 )) || failures=$((failures + 1))
(( composer_hint_failure_count == 0 )) || failures=$((failures + 1))
(( perf_target_init_incomplete_count == 0 )) || failures=$((failures + 1))
(( generic_cpu_hint_failure_count == 0 )) || failures=$((failures + 1))
(( perf_abort_count == 0 )) || failures=$((failures + 1))
(( perf_linker_count == 0 )) || failures=$((failures + 1))
(( perf_exit_restart_count == 0 )) || failures=$((failures + 1))
(( focused_perf_hal_avc_count == 0 )) || failures=$((failures + 1))
(( timeline_sample_count >= minimum_timeline_samples )) || failures=$((failures + 1))
(( timeline_boot_id_count == 1 )) || failures=$((failures + 1))
(( timeline_perf_pid_count == 1 )) || failures=$((failures + 1))
(( timeline_bad_boot_id_count == 0 )) || failures=$((failures + 1))
(( timeline_bad_perf_pid_count == 0 )) || failures=$((failures + 1))
(( timeline_bad_init_count == 0 )) || failures=$((failures + 1))
(( timeline_bad_thermal_count == 0 )) || failures=$((failures + 1))
if (( expect_unexercised )); then
  (( timeline_unexpected_playing_count == 0 )) || failures=$((failures + 1))
  [[ "$workload_hint_state" == "unexercised" ]] || failures=$((failures + 1))
else
  (( timeline_bad_media_state_count == 0 )) || failures=$((failures + 1))
  case "$workload_hint_state" in
    exercised_pass)
      (( workload_tid_success_count > 0 )) || failures=$((failures + 1))
      ;;
    exercised_pass_by_retry_cessation)
      (( workload_tid_success_count == 0 && retry_cessation_pass == 1 && \
         retry_cessation_invariant_failure_count == 0 )) || \
        failures=$((failures + 1))
      ;;
    *)
      failures=$((failures + 1))
      ;;
  esac
fi
(( timeline_bad_foreground_count == 0 )) || failures=$((failures + 1))

observation_failure_count="$failures"
negative_control_observation_pass=0
if (( expect_unexercised && observation_failure_count == 0 )); then
  negative_control_observation_pass=1
  # A negative control is evidence that the ordinary gate fails closed. It
  # must never return success to a caller that expects positive PERF exercise.
  failures=$((failures + 1))
fi

{
  printf 'end=%s\n' "$(date -Is)"
  printf 'elapsed_seconds=%s\n' "$elapsed_seconds"
  printf 'logcat_stream_alive_at_end=%s\nworkload_log_line_count=%s\n' \
    "$logcat_stream_alive_at_end" "$workload_log_line_count"
  printf 'boot_id_before=%s\nboot_id_after=%s\n' "$boot_id_before" "$boot_id_after"
  printf 'perf_pid_before=%s\nperf_pid_after=%s\n' "$perf_pid_before" "$perf_pid_after"
  printf 'composer_pid_before=%s\ncomposer_pid_preflight_after=%s\ncomposer_pid_after=%s\n' \
    "$composer_pid_before" "$composer_pid_preflight_after" "$composer_pid_after"
  printf 'media_state_before=%s\nmedia_state_after=%s\n' "$media_state_before" "$media_state_after"
  printf 'media_position_before=%s\nmedia_position_after=%s\nmedia_position_delta=%s\nminimum_media_delta=%s\n' \
    "$media_position_before" "$media_position_after" "$media_position_delta" "$minimum_media_delta"
  printf 'timeline_estimated_position_min=%s\ntimeline_estimated_position_max=%s\n' \
    "${timeline_estimated_position_min:-missing}" "${timeline_estimated_position_max:-missing}"
  printf 'gfx_frames_before=%s\ngfx_frames_after=%s\ngfx_frame_delta=%s\nminimum_gfx_frame_delta=%s\n' \
    "${gfx_frames_before:-missing}" "${gfx_frames_after:-missing}" "$gfx_frame_delta" \
    "$minimum_gfx_frame_delta"
  printf 'boot_perf_tid_success_count=%s\nworkload_tid_success_count=%s\n' \
    "$boot_perf_tid_success_count" "$workload_tid_success_count"
  printf 'boot_hint_state=%s\nworkload_hint_state=%s\n' \
    "$boot_hint_state" "$workload_hint_state"
  printf 'boot_perf_target_init_incomplete_count=%s\nperf_target_init_incomplete_count=%s\n' \
    "$boot_perf_target_init_incomplete_count" "$perf_target_init_incomplete_count"
  printf 'boot_generic_cpu_hint_failure_count=%s\ngeneric_cpu_hint_failure_count=%s\n' \
    "$boot_generic_cpu_hint_failure_count" "$generic_cpu_hint_failure_count"
  printf 'boot_perf_abort_count=%s\nboot_perf_linker_count=%s\n' \
    "$boot_perf_abort_count" "$boot_perf_linker_count"
  printf 'boot_perf_exit_restart_count=%s\n' "$boot_perf_exit_restart_count"
  printf 'boot_focused_perf_hal_avc_count=%s\nfocused_perf_hal_avc_count=%s\n' \
    "$boot_focused_perf_hal_avc_count" "$focused_perf_hal_avc_count"
  printf 'boot_pasr_hal_missing_count=%s\npasr_hal_missing_count=%s\n' \
    "$boot_pasr_hal_missing_count" "$pasr_hal_missing_count"
  printf 'power_policy_before_expected_count=%s\npower_policy_after_expected_count=%s\n' \
    "$power_policy_before_expected_count" "$power_policy_after_expected_count"
  printf 'perf_absent_count=%s\ncomposer_hint_failure_count=%s\n' \
    "$perf_absent_count" "$composer_hint_failure_count"
  printf 'perf_abort_count=%s\nperf_linker_count=%s\nperf_exit_restart_count=%s\n' \
    "$perf_abort_count" "$perf_linker_count" "$perf_exit_restart_count"
  printf 'timeline_sample_count=%s\ntimeline_boot_id_count=%s\ntimeline_perf_pid_count=%s\n' \
    "$timeline_sample_count" "$timeline_boot_id_count" "$timeline_perf_pid_count"
  printf 'timeline_composer_pid_count=%s\ntimeline_bad_composer_pid_count=%s\n' \
    "$timeline_composer_pid_count" "$timeline_bad_composer_pid_count"
  printf 'minimum_timeline_samples=%s\n' "$minimum_timeline_samples"
  printf 'timeline_bad_boot_id_count=%s\ntimeline_bad_perf_pid_count=%s\n' \
    "$timeline_bad_boot_id_count" "$timeline_bad_perf_pid_count"
  printf 'timeline_bad_init_count=%s\ntimeline_bad_thermal_count=%s\n' \
    "$timeline_bad_init_count" "$timeline_bad_thermal_count"
  printf 'timeline_bad_media_state_count=%s\ntimeline_playing_count=%s\n' \
    "$timeline_bad_media_state_count" "$timeline_playing_count"
  printf 'timeline_unexpected_playing_count=%s\n' "$timeline_unexpected_playing_count"
  printf 'timeline_bad_foreground_count=%s\n' "$timeline_bad_foreground_count"
  printf 'large_comp_enabled_before=%s\nlarge_comp_enabled_after=%s\n' \
    "$large_comp_enabled_before" "$large_comp_enabled_after"
  printf 'timeline_bad_large_comp_count=%s\n' "$timeline_bad_large_comp_count"
  printf 'verbose_log_enabled=%s\nverbose_log_enabled_before=%s\nverbose_log_enabled_after=%s\n' \
    "$verbose_log_enabled_before" "$verbose_log_enabled_before" "$verbose_log_enabled_after"
  printf 'timeline_bad_verbose_log_count=%s\n' "$timeline_bad_verbose_log_count"
  printf 'active_render_fps_before=%s\nactive_render_fps_after=%s\n' \
    "${active_render_fps_before:-missing}" "${active_render_fps_after:-missing}"
  printf 'timeline_bad_active_render_fps_count=%s\n' \
    "$timeline_bad_active_render_fps_count"
  printf 'retry_cessation_enabled=%s\nretry_cessation_pass=%s\n' \
    "$retry_cessation_enabled" "$retry_cessation_pass"
  printf 'retry_cessation_invariant_failure_count=%s\n' \
    "$retry_cessation_invariant_failure_count"
  printf 'retry_cessation_startup_dir=%s\nreference_boot_id=%s\n' \
    "${retry_cessation_startup_dir:-missing}" "$reference_boot_id"
  printf 'reference_failure_count=%s\nreference_composer_pid=%s\n' \
    "$reference_failure_count" "$reference_composer_pid"
  printf 'reference_composer_pid_count=%s\nreference_failure_first_timestamp=%s\n' \
    "$reference_composer_pid_count" "$reference_failure_first_timestamp"
  printf 'reference_capture_timestamp=%s\n' "$reference_capture_timestamp"
  printf 'large_comp_enabled_at_composer_init_proven_by_prior_failure=%s\n' \
    "$large_comp_enabled_at_composer_init_proven_by_prior_failure"
  printf 'cpuhint_source_sha256=%s\nhwc_display_builtin_source_sha256=%s\n' \
    "$cpuhint_source_sha256" "$hwc_display_builtin_source_sha256"
  printf 'hwc_session_source_sha256=%s\ndebug_handler_source_sha256=%s\n' \
    "$hwc_session_source_sha256" "$debug_handler_source_sha256"
  printf 'source_contract_match_count=%s\n' "$source_contract_match_count"
  printf 'candidate_vendor_sha256_before=%s\ncandidate_vendor_sha256_after=%s\n' \
    "$candidate_vendor_sha256" "$candidate_vendor_sha256_after"
  printf 'expect_unexercised=%s\nnegative_control_observation_pass=%s\n' \
    "$expect_unexercised" "$negative_control_observation_pass"
  printf 'observation_failure_count=%s\n' "$observation_failure_count"
  printf 'failure_count=%s\n' "$failures"
  if (( negative_control_observation_pass )); then
    printf 'classification=tb321fu_perf_workload_gate_negative_control_unexercised_expected_fail\n'
  elif (( expect_unexercised )); then
    printf 'classification=tb321fu_perf_workload_gate_negative_control_fail\n'
  elif (( failures == 0 && retry_cessation_pass == 1 )); then
    printf 'classification=tb321fu_perf_workload_gate_pass_retry_cessation\n'
  elif (( failures == 0 )); then
    printf 'classification=tb321fu_perf_workload_gate_pass\n'
  else
    printf 'classification=tb321fu_perf_workload_gate_fail\n'
  fi
  printf 'scope=perf_operation_workload_only_consumer_and_human_gates_remain\n'
} > "$artifact_dir/summary.env"

final_summary_written=1
cat "$artifact_dir/summary.env"
(( failures == 0 ))
