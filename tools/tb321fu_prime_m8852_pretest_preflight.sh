#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m8852_pretest_preflight.sh [options]

Options:
  --serial SERIAL       target serial. default: HA2C5K1V
  --artifact-dir DIR    output directory
  -h, --help            show this help

Read-only preflight for the current M8.932 Prime Video human retest. This does
not launch apps, reboot, flash, change properties, or mutate device state.
USAGE
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/m8932_prime_pretest_preflight_$(date +%Y%m%d_%H%M%S)"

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

mkdir -p "${artifact_dir}"

summary="${artifact_dir}/prime_m8932_pretest_preflight_summary.env"
raw="${artifact_dir}/prime_m8932_pretest_preflight_raw.txt"

adb_state="$(adb -s "${serial}" get-state 2>&1 || true)"

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'serial=%s\n' "${serial}"
  printf 'adb_state=%s\n' "${adb_state}"
  if [[ "${adb_state}" == "device" ]]; then
    adb -s "${serial}" shell \
      'id; id -u; getprop sys.boot_completed; getprop ro.boot.slot_suffix; getprop debug.display.tb321fu_secure_video_fullscreen_only; getprop debug.display.tb321fu_secure_video_windowed_guard; getprop debug.display.tb321fu_secure_video_overlay_guard; getprop debug.display.tb321fu_secure_video_overlay_cover_percent; getprop debug.display.tb321fu_secure_video_overlay_hold_frames; getprop debug.display.tb321fu_secure_video_prepare_guard; getprop debug.display.tb321fu_secure_video_transition_validate; getprop debug.display.tb321fu_secure_video_enter_validate_frames; getprop debug.display.tb321fu_secure_video_exit_validate_frames; getprop debug.display.tb321fu_secure_video_exit_client_frames; getprop debug.display.tb321fu_poweroff_preclear_sync; getprop debug.display.tb321fu_poweroff_nullcommit_sync; pidof surfaceflinger; pidof system_server; pidof vendor.qti.hardware.display.composer-service; pidof android.hardware.graphics.composer3-service.sm8550' \
      2>&1 || true
  fi
} >"${raw}"

adb_getprop() {
  adb -s "${serial}" shell getprop "$1" 2>/dev/null | tr -d '\r' || true
}

adb_shell_one() {
  adb -s "${serial}" shell "$@" 2>/dev/null | tr -d '\r' || true
}

uid="missing"
boot_completed="missing"
slot="missing"
transition_validate="missing"
fullscreen_only="missing"
windowed_guard="missing"
overlay_guard="missing"
overlay_cover_percent="missing"
overlay_hold_frames="missing"
prepare_guard="missing"
enter_frames="missing"
exit_frames="missing"
exit_client_frames="missing"
poweroff_preclear_sync="missing"
poweroff_nullcommit_sync="missing"
surfaceflinger_pid="missing"
system_server_pid="missing"
composer_pid="missing"

if [[ "${adb_state}" == "device" ]]; then
  uid="$(adb_shell_one id -u)"
  boot_completed="$(adb_getprop sys.boot_completed)"
  slot="$(adb_getprop ro.boot.slot_suffix)"
  fullscreen_only="$(adb_getprop debug.display.tb321fu_secure_video_fullscreen_only)"
  windowed_guard="$(adb_getprop debug.display.tb321fu_secure_video_windowed_guard)"
  overlay_guard="$(adb_getprop debug.display.tb321fu_secure_video_overlay_guard)"
  overlay_cover_percent="$(adb_getprop debug.display.tb321fu_secure_video_overlay_cover_percent)"
  overlay_hold_frames="$(adb_getprop debug.display.tb321fu_secure_video_overlay_hold_frames)"
  prepare_guard="$(adb_getprop debug.display.tb321fu_secure_video_prepare_guard)"
  transition_validate="$(adb_getprop debug.display.tb321fu_secure_video_transition_validate)"
  enter_frames="$(adb_getprop debug.display.tb321fu_secure_video_enter_validate_frames)"
  exit_frames="$(adb_getprop debug.display.tb321fu_secure_video_exit_validate_frames)"
  exit_client_frames="$(adb_getprop debug.display.tb321fu_secure_video_exit_client_frames)"
  poweroff_preclear_sync="$(adb_getprop debug.display.tb321fu_poweroff_preclear_sync)"
  poweroff_nullcommit_sync="$(adb_getprop debug.display.tb321fu_poweroff_nullcommit_sync)"
  surfaceflinger_pid="$(adb_shell_one pidof surfaceflinger)"
  system_server_pid="$(adb_shell_one pidof system_server)"
  composer_pid="$(adb_shell_one 'pidof vendor.qti.hardware.display.composer-service || pidof android.hardware.graphics.composer3-service.sm8550')"
fi

fail_count=0
failure_reasons=""

check_eq() {
  local name="$1"
  local actual="$2"
  local expected="$3"
  if [[ "${actual}" != "${expected}" ]]; then
    fail_count=$((fail_count + 1))
    failure_reasons="${failure_reasons}${name}:expected_${expected}_actual_${actual};"
  fi
}

check_nonempty() {
  local name="$1"
  local actual="$2"
  if [[ -z "${actual}" || "${actual}" == "missing" ]]; then
    fail_count=$((fail_count + 1))
    failure_reasons="${failure_reasons}${name}:missing;"
  fi
}

check_eq adb_state "${adb_state}" device
check_eq adb_shell_uid "${uid}" 2000
check_eq sys_boot_completed "${boot_completed}" 1
check_eq slot "${slot}" _a
check_eq fullscreen_only "${fullscreen_only}" 0
check_eq windowed_guard "${windowed_guard}" 1
check_eq overlay_guard "${overlay_guard}" 1
check_eq overlay_cover_percent "${overlay_cover_percent}" 1
check_eq overlay_hold_frames "${overlay_hold_frames}" 45
check_eq prepare_guard "${prepare_guard}" 1
check_eq transition_validate "${transition_validate}" 1
check_eq enter_frames "${enter_frames}" 2
check_eq exit_frames "${exit_frames}" 8
check_eq exit_client_frames "${exit_client_frames}" 0
check_eq poweroff_preclear_sync "${poweroff_preclear_sync}" 1
check_eq poweroff_nullcommit_sync "${poweroff_nullcommit_sync}" 1
check_nonempty surfaceflinger_pid "${surfaceflinger_pid}"
check_nonempty system_server_pid "${system_server_pid}"
check_nonempty composer_pid "${composer_pid}"

classification=prime_m8932_pretest_preflight_pass
if [[ "${fail_count}" -ne 0 ]]; then
  classification=prime_m8932_pretest_preflight_fail
fi

cat >"${summary}" <<SUMMARY
timestamp=$(date -Is)
classification=${classification}
serial=${serial}
device_operation=scoped_adb_readonly_pretest_preflight
adb_state=${adb_state}
adb_shell_uid=${uid}
sys_boot_completed=${boot_completed}
slot=${slot}
fullscreen_only=${fullscreen_only}
windowed_guard=${windowed_guard}
overlay_guard=${overlay_guard}
overlay_cover_percent=${overlay_cover_percent}
overlay_hold_frames=${overlay_hold_frames}
prepare_guard=${prepare_guard}
transition_validate=${transition_validate}
enter_frames=${enter_frames}
exit_frames=${exit_frames}
exit_client_frames=${exit_client_frames}
poweroff_preclear_sync=${poweroff_preclear_sync}
poweroff_nullcommit_sync=${poweroff_nullcommit_sync}
surfaceflinger_pid=${surfaceflinger_pid}
system_server_pid=${system_server_pid}
composer_pid=${composer_pid}
fail_count=${fail_count}
failure_reasons=${failure_reasons}
raw_capture=${raw}
SUMMARY

cat "${summary}"

if [[ "${fail_count}" -ne 0 ]]; then
  exit 1
fi
