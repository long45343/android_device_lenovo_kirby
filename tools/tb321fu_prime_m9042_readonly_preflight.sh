#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m9042_readonly_preflight.sh [--serial SERIAL] [--artifact-dir DIR] [--timeout-seconds N]

Run the Prime M9.042 crash watcher as a no-player, read-only preflight and
normalize the expected "no PlayerActivity foreground" timeout into a pass when
the M9.042 runtime preflight itself is clean.

This helper does not launch apps, press keys, stop apps, toggle adb root, clear
logcat, build, flash, reboot, wipe data, transfer packet evidence, or run the
final closure audit.

Options:
  --serial SERIAL       Default: HA2C5K1V.
  --artifact-dir DIR    Default: /mnt/ssd2/tb321fu_image_backups/m9042_prime_readonly_preflight_<timestamp>.
  --timeout-seconds N   Default: 1.
  -h, --help
USAGE
}

serial="HA2C5K1V"
artifact_dir=""
timeout_seconds="1"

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
    --timeout-seconds)
      timeout_seconds="${2:?missing value for --timeout-seconds}"
      shift 2
      ;;
    -h|--help|help)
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

if ! [[ "${timeout_seconds}" =~ ^[1-9][0-9]*$ ]]; then
  echo "--timeout-seconds must be a positive integer" >&2
  exit 2
fi

if [[ -z "${artifact_dir}" ]]; then
  artifact_dir="/mnt/ssd2/tb321fu_image_backups/m9042_prime_readonly_preflight_$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "${artifact_dir}"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
raw_dir="${artifact_dir}/watcher"
raw_stdout="${artifact_dir}/watcher_stdout.txt"
raw_stderr="${artifact_dir}/watcher_stderr.txt"
raw_summary="${raw_dir}/summary.env"
summary="${artifact_dir}/summary.env"

set +e
"${script_dir}/tb321fu_prime_m8952_crash_watch_collect.sh" \
  --serial "${serial}" \
  --expected-runtime m9042 \
  --timeout-seconds "${timeout_seconds}" \
  --interval-seconds 1 \
  --artifact-dir "${raw_dir}" \
  >"${raw_stdout}" 2>"${raw_stderr}"
watcher_rc="$?"
set -e

get_key() {
  local key="$1"
  local file="$2"
  awk -F= -v key="${key}" '$1 == key { print substr($0, length(key) + 2); exit }' "${file}" 2>/dev/null || true
}

fail_reasons=()
raw_classification="missing_summary"
expected_runtime="missing"
runtime_preflight_status="missing"
runtime_preflight_fail_count="missing"
adb_state="missing"
adb_shell_uid="missing"
sys_boot_completed="missing"
slot="missing"
adb_root="missing"
kernel_release="missing"
secure_video_exempt_client_fallback="missing"
sf_disable_protected_client_target="missing"
poweron_guard_commit_admission="missing"
poweron_guard_max_suppressed_frames="missing"
authoritative_reboot_or_restart_detected="missing"
machine_transition_classification="missing"
player_seen="missing"
prime_app_seen="missing"

if [[ -f "${raw_summary}" ]]; then
  raw_classification="$(get_key classification "${raw_summary}")"
  expected_runtime="$(get_key expected_runtime "${raw_summary}")"
  runtime_preflight_status="$(get_key runtime_preflight_status "${raw_summary}")"
  runtime_preflight_fail_count="$(get_key runtime_preflight_fail_count "${raw_summary}")"
  adb_state="$(get_key adb_state "${raw_summary}")"
  adb_shell_uid="$(get_key adb_shell_uid "${raw_summary}")"
  sys_boot_completed="$(get_key sys_boot_completed "${raw_summary}")"
  slot="$(get_key slot "${raw_summary}")"
  adb_root="$(get_key adb_root "${raw_summary}")"
  kernel_release="$(get_key kernel_release "${raw_summary}")"
  secure_video_exempt_client_fallback="$(get_key secure_video_exempt_client_fallback "${raw_summary}")"
  sf_disable_protected_client_target="$(get_key sf_disable_protected_client_target "${raw_summary}")"
  poweron_guard_commit_admission="$(get_key poweron_guard_commit_admission "${raw_summary}")"
  poweron_guard_max_suppressed_frames="$(get_key poweron_guard_max_suppressed_frames "${raw_summary}")"
  authoritative_reboot_or_restart_detected="$(get_key authoritative_reboot_or_restart_detected "${raw_summary}")"
  machine_transition_classification="$(get_key machine_transition_classification "${raw_summary}")"
  player_seen="$(get_key player_seen "${raw_summary}")"
  prime_app_seen="$(get_key prime_app_seen "${raw_summary}")"
else
  fail_reasons+=("missing_raw_summary")
fi

case "${raw_classification}" in
  prime_m8952_crash_watch_timeout_no_player_foreground|\
  prime_m8952_crash_watch_timeout_prime_app_seen_no_player)
    ;;
  *)
    fail_reasons+=("unexpected_raw_classification_${raw_classification}")
    ;;
esac

[[ "${expected_runtime}" == "m9042" ]] || fail_reasons+=("expected_runtime_${expected_runtime}")
[[ "${runtime_preflight_status}" == "pass" ]] || fail_reasons+=("runtime_preflight_status_${runtime_preflight_status}")
[[ "${runtime_preflight_fail_count}" == "0" ]] || fail_reasons+=("runtime_preflight_fail_count_${runtime_preflight_fail_count}")
[[ "${adb_state}" == "device" ]] || fail_reasons+=("adb_state_${adb_state}")
[[ "${adb_shell_uid}" == "2000" ]] || fail_reasons+=("adb_shell_uid_${adb_shell_uid}")
[[ "${sys_boot_completed}" == "1" ]] || fail_reasons+=("sys_boot_completed_${sys_boot_completed}")
[[ "${slot}" == "_a" ]] || fail_reasons+=("slot_${slot}")
case "${adb_root}" in
  ""|0|false|False) ;;
  *) fail_reasons+=("adb_root_${adb_root}") ;;
esac
[[ "${kernel_release}" == "6.1.112" ]] || fail_reasons+=("kernel_release_${kernel_release}")
[[ "${secure_video_exempt_client_fallback}" == "1" ]] || fail_reasons+=("secure_video_exempt_client_fallback_${secure_video_exempt_client_fallback}")
[[ "${sf_disable_protected_client_target}" == "0" ]] || fail_reasons+=("sf_disable_protected_client_target_${sf_disable_protected_client_target}")
[[ "${poweron_guard_commit_admission}" == "1" ]] || fail_reasons+=("poweron_guard_commit_admission_${poweron_guard_commit_admission}")
[[ "${poweron_guard_max_suppressed_frames}" == "18" ]] || fail_reasons+=("poweron_guard_max_suppressed_frames_${poweron_guard_max_suppressed_frames}")
[[ "${authoritative_reboot_or_restart_detected}" == "0" ]] || fail_reasons+=("authoritative_reboot_or_restart_detected_${authoritative_reboot_or_restart_detected}")
[[ "${player_seen}" == "0" ]] || fail_reasons+=("player_seen_${player_seen}")

classification="prime_m9042_readonly_preflight_pass"
preflight_ready="yes"
fail_reason_text="none"
if [[ "${#fail_reasons[@]}" -gt 0 ]]; then
  classification="prime_m9042_readonly_preflight_fail"
  preflight_ready="no"
  fail_reason_text="$(IFS=,; printf '%s' "${fail_reasons[*]}")"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'preflight_ready=%s\n' "${preflight_ready}"
  printf 'fail_reasons=%s\n' "${fail_reason_text}"
  printf 'artifact=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'watcher_rc=%s\n' "${watcher_rc}"
  printf 'watcher_artifact=%s\n' "${raw_dir}"
  printf 'watcher_summary=%s\n' "${raw_summary}"
  printf 'watcher_stdout=%s\n' "${raw_stdout}"
  printf 'watcher_stderr=%s\n' "${raw_stderr}"
  printf 'raw_classification=%s\n' "${raw_classification}"
  printf 'expected_runtime=%s\n' "${expected_runtime}"
  printf 'runtime_preflight_status=%s\n' "${runtime_preflight_status}"
  printf 'runtime_preflight_fail_count=%s\n' "${runtime_preflight_fail_count}"
  printf 'adb_state=%s\n' "${adb_state}"
  printf 'adb_shell_uid=%s\n' "${adb_shell_uid}"
  printf 'sys_boot_completed=%s\n' "${sys_boot_completed}"
  printf 'slot=%s\n' "${slot}"
  printf 'adb_root=%s\n' "${adb_root}"
  printf 'kernel_release=%s\n' "${kernel_release}"
  printf 'secure_video_exempt_client_fallback=%s\n' "${secure_video_exempt_client_fallback}"
  printf 'sf_disable_protected_client_target=%s\n' "${sf_disable_protected_client_target}"
  printf 'poweron_guard_commit_admission=%s\n' "${poweron_guard_commit_admission}"
  printf 'poweron_guard_max_suppressed_frames=%s\n' "${poweron_guard_max_suppressed_frames}"
  printf 'authoritative_reboot_or_restart_detected=%s\n' "${authoritative_reboot_or_restart_detected}"
  printf 'machine_transition_classification=%s\n' "${machine_transition_classification}"
  printf 'player_seen=%s\n' "${player_seen}"
  printf 'prime_app_seen=%s\n' "${prime_app_seen}"
  printf 'expected_no_player_timeout_normalized=%s\n' "yes"
  printf 'device_operation=scoped_adb_readonly_preflight_no_app_control_no_reboot_no_flash_no_property_change\n'
  printf 'adb_root_operation=none\n'
  printf 'logcat_clear_operation=none\n'
  printf 'packet_write=none\n'
} | tee "${summary}"

find "${artifact_dir}" -type f ! -name sha256.txt -print0 | sort -z | xargs -0 sha256sum >"${artifact_dir}/sha256.txt"

if [[ "${preflight_ready}" != "yes" ]]; then
  exit 10
fi
