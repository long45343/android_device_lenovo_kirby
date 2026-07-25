#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_prime_exact_reproducer_drive.sh --artifact-dir DIR [options]

Drive the Prime Video exact reproducer while PlayerActivity is already in the
foreground. The script performs, per cycle: show controls, 10s forward x3, 10s
backward x3, power sleep, power resume, then records the post-wake foreground.
It writes cycleN_operation.log files consumed by
tb321fu_prime_m8952_runtime_fields_from_summary.sh.

Options:
  --serial SERIAL          Default: HA2C5K1V.
  --artifact-dir DIR       Watcher artifact directory to receive cycle logs.
  --cycles N               Default: 2.
  --controls-x N           Default: 1024.
  --controls-y N           Default: 300.
  --forward-x N            Default: 1240.
  --forward-y N            Default: 624.
  --backward-x N           Default: 805.
  --backward-y N           Default: 624.
  --tap-delay SECONDS      Default: 0.45.
  --post-wake SECONDS      Default: 1.20.
  --between-cycles SECONDS Default: 4.00.
  -h, --help
EOF
}

serial="HA2C5K1V"
artifact_dir=""
cycles="2"
controls_x="1024"
controls_y="300"
forward_x="1240"
forward_y="624"
backward_x="805"
backward_y="624"
tap_delay="0.45"
post_wake="1.20"
between_cycles="4.00"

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
    --cycles)
      cycles="${2:?missing value for --cycles}"
      shift 2
      ;;
    --controls-x)
      controls_x="${2:?missing value for --controls-x}"
      shift 2
      ;;
    --controls-y)
      controls_y="${2:?missing value for --controls-y}"
      shift 2
      ;;
    --forward-x)
      forward_x="${2:?missing value for --forward-x}"
      shift 2
      ;;
    --forward-y)
      forward_y="${2:?missing value for --forward-y}"
      shift 2
      ;;
    --backward-x)
      backward_x="${2:?missing value for --backward-x}"
      shift 2
      ;;
    --backward-y)
      backward_y="${2:?missing value for --backward-y}"
      shift 2
      ;;
    --tap-delay)
      tap_delay="${2:?missing value for --tap-delay}"
      shift 2
      ;;
    --post-wake)
      post_wake="${2:?missing value for --post-wake}"
      shift 2
      ;;
    --between-cycles)
      between_cycles="${2:?missing value for --between-cycles}"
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

fail() {
  echo "$*" >&2
  exit 2
}

[[ -n "${artifact_dir}" ]] || fail "--artifact-dir is required"
[[ "${cycles}" =~ ^[1-9][0-9]*$ ]] || fail "--cycles must be a positive integer"
mkdir -p "${artifact_dir}"

adb_cmd() {
  adb -s "${serial}" "$@"
}

adb_shell() {
  adb_cmd shell "$@"
}

timestamp() {
  date -Is
}

tap() {
  local x="$1"
  local y="$2"
  adb_shell input tap "${x}" "${y}" >/dev/null
}

power_key() {
  adb_shell input keyevent KEYCODE_POWER >/dev/null
}

current_focus_line() {
  adb_shell dumpsys window 2>/dev/null |
    grep -m1 'mCurrentFocus=' |
    tr -d '\r' || true
}

require_player_foreground() {
  local focus
  focus="$(current_focus_line)"
  if [[ "${focus}" != *"com.amazon.avod.thirdpartyclient/com.amazon.avod.app.PlayerActivity"* ]]; then
    fail "PlayerActivity is not foreground: ${focus:-missing_focus}"
  fi
}

require_player_foreground

summary="${artifact_dir}/exact_reproducer_driver_summary.env"
{
  printf 'timestamp=%s\n' "$(timestamp)"
  printf 'classification=prime_exact_reproducer_drive_started\n'
  printf 'serial=%s\n' "${serial}"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'cycles=%s\n' "${cycles}"
  printf 'controls_coord=%s,%s\n' "${controls_x}" "${controls_y}"
  printf 'forward_coord=%s,%s\n' "${forward_x}" "${forward_y}"
  printf 'backward_coord=%s,%s\n' "${backward_x}" "${backward_y}"
  printf 'tap_delay_seconds=%s\n' "${tap_delay}"
  printf 'post_wake_seconds=%s\n' "${post_wake}"
  printf 'between_cycles_seconds=%s\n' "${between_cycles}"
} >"${summary}"

completed=0
for ((cycle = 1; cycle <= cycles; cycle++)); do
  operation_log="${artifact_dir}/cycle${cycle}_operation.log"
  {
    printf 'start=%s\n' "$(timestamp)"
  } >"${operation_log}"

  tap "${controls_x}" "${controls_y}"
  sleep "${tap_delay}"

  for step in 1 2 3; do
    tap "${forward_x}" "${forward_y}"
    printf 'forward_%s=%s\n' "${step}" "$(timestamp)" >>"${operation_log}"
    sleep "${tap_delay}"
  done

  for step in 1 2 3; do
    tap "${backward_x}" "${backward_y}"
    printf 'backward_%s=%s\n' "${step}" "$(timestamp)" >>"${operation_log}"
    sleep "${tap_delay}"
  done

  power_key
  printf 'power_off_send=%s\n' "$(timestamp)" >>"${operation_log}"
  sleep "${tap_delay}"

  power_key
  printf 'power_on_send=%s\n' "$(timestamp)" >>"${operation_log}"
  sleep "${post_wake}"

  printf 'post_wait=%s\n' "$(timestamp)" >>"${operation_log}"
  current_focus_line >>"${operation_log}"

  completed=$((completed + 1))
  if (( cycle < cycles )); then
    sleep "${between_cycles}"
    require_player_foreground
  fi
done

{
  printf 'timestamp=%s\n' "$(timestamp)"
  printf 'classification=prime_exact_reproducer_drive_pass\n'
  printf 'serial=%s\n' "${serial}"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'cycles_requested=%s\n' "${cycles}"
  printf 'cycles_completed=%s\n' "${completed}"
  printf 'device_operation=scoped_adb_input_prime_exact_reproducer_no_property_change_no_reboot_request\n'
} | tee "${summary}"
