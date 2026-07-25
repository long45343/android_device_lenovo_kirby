#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_nonroot_visual_session.sh [options]

Options:
  --serial SERIAL              default: HA2C5K1V
  --artifact-dir DIR           default: /mnt/ssd2/tb321fu_image_backups/...
  --timeout-seconds N          Prime foreground wait timeout. Default: 600
  --interval-seconds N         Prime foreground poll interval. Default: 2
  --watch-seconds N            pass through to the visual gate
  --no-restore-root            leave adb non-root after collection/timeout
  --allow-wifi-root-toggle     allow adb root/unroot over TCP transport

Flow:
  1. Capture initial adb/root state.
  2. Run adb unroot.
  3. Wait for the tester to bring Prime Video foreground.
  4. Run the read-only Prime visual gate.
  5. Restore adb root unless --no-restore-root was passed.

Do not use this while preserving an already-visible Prime failure. Use it before
reproducing the Prime protected-playback state under non-root adb.
USAGE
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/prime_nonroot_visual_session_$(date +%Y%m%d_%H%M%S)"
timeout_seconds="600"
interval_seconds="2"
watch_seconds=""
restore_root="1"
allow_wifi_root_toggle="0"
unroot_started="0"
restore_attempted="0"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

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
    --interval-seconds)
      interval_seconds="${2:?missing value for --interval-seconds}"
      shift 2
      ;;
    --watch-seconds)
      watch_seconds="${2:?missing value for --watch-seconds}"
      shift 2
      ;;
    --no-restore-root)
      restore_root="0"
      shift
      ;;
    --allow-wifi-root-toggle)
      allow_wifi_root_toggle="1"
      shift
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

adb_cmd() {
  adb -s "${serial}" "$@"
}

adb_shell() {
  adb_cmd shell "$@" | tr -d '\r'
}

maybe_connect_tcp() {
  case "${serial}" in
    *:*)
      adb connect "${serial}" >/dev/null 2>&1 || true
      ;;
  esac
}

wait_for_device() {
  local timeout="${1:-60}"
  local deadline=$((SECONDS + timeout))
  while [[ "${SECONDS}" -lt "${deadline}" ]]; do
    maybe_connect_tcp
    if [[ "$(adb_cmd get-state 2>/dev/null || true)" == "device" ]]; then
      return 0
    fi
    sleep 2
  done
  return 1
}

capture_state() {
  local name="$1"
  {
    printf '# %s\n' "${name}"
    printf '# %s\n\n' "$(date -Is)"
    adb_shell '
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "service.adb.root=%s\n" "$(getprop service.adb.root)"
printf "service.adb.tcp.port=%s\n" "$(getprop service.adb.tcp.port)"
id
dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp" | head -20 || true
' 2>&1 || true
  } >"${artifact_dir}/${name}.txt"
}

restore_root_best_effort() {
  if [[ "${restore_attempted}" = "1" ]]; then
    return 0
  fi
  if [[ "${restore_root}" != "1" ]]; then
    return 0
  fi
  if [[ "${unroot_started}" != "1" ]]; then
    return 0
  fi
  restore_attempted="1"
  {
    printf '# restore adb root\n'
    printf '# %s\n\n' "$(date -Is)"
    adb_cmd root 2>&1 || true
    sleep 2
    wait_for_device 60 || true
    printf '\n# post-root state\n'
    adb_shell 'printf "service.adb.root=%s\n" "$(getprop service.adb.root)"; id' 2>&1 || true
  } >"${artifact_dir}/restore_adb_root.txt" 2>&1 || true
}

trap restore_root_best_effort EXIT

if [[ "${serial}" == *:* ]] && [[ "${allow_wifi_root_toggle}" != "1" ]]; then
  {
    printf 'classification=prime_nonroot_visual_refused_wifi_root_toggle\n'
    printf 'serial=%s\n' "${serial}"
    printf 'reason=adb root/unroot restarts adbd and may drop Wi-Fi ADB without wired fallback\n'
    printf 'next_action=use wired serial HA2C5K1V or pass --allow-wifi-root-toggle when transport loss is acceptable\n'
  } | tee "${artifact_dir}/summary.txt"
  exit 3
fi

wait_for_device 60
capture_state "initial_state"

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'timeout_seconds=%s\n' "${timeout_seconds}"
  printf 'interval_seconds=%s\n' "${interval_seconds}"
  printf 'watch_seconds=%s\n' "${watch_seconds:-0}"
  printf 'restore_root=%s\n' "${restore_root}"
  printf 'start_time=%s\n' "$(date -Is)"
} >"${artifact_dir}/session_context.txt"

set +e
{
  printf '# adb unroot\n'
  printf '# %s\n\n' "$(date -Is)"
  unroot_started="1"
  adb_cmd unroot 2>&1
} >"${artifact_dir}/adb_unroot.txt" 2>&1
unroot_rc="$?"
set -e

sleep 2
wait_for_device 60
capture_state "nonroot_state"

gate_args=(
  "${script_dir}/tb321fu_wait_prime_foreground_visual_gate.sh"
  --serial "${serial}"
  --artifact-dir "${artifact_dir}/prime_visual_gate"
  --timeout-seconds "${timeout_seconds}"
  --interval-seconds "${interval_seconds}"
)
if [[ -n "${watch_seconds}" ]]; then
  gate_args+=(--watch-seconds "${watch_seconds}")
fi

set +e
"${gate_args[@]}" >"${artifact_dir}/prime_visual_gate_stdout.txt" \
  2>"${artifact_dir}/prime_visual_gate_stderr.txt"
gate_rc="$?"
set -e

restore_root_best_effort
capture_state "final_state"

classification="$(sed -n 's/^interpretation=//p; s/^classification=//p' \
  "${artifact_dir}/prime_visual_gate/prime_visual_interpretation.txt" \
  "${artifact_dir}/prime_visual_gate/prime_visual_gate_summary.txt" \
  2>/dev/null | tail -n 1 || true)"
if [[ -z "${classification}" ]]; then
  case "${gate_rc}" in
    124)
      classification="prime_nonroot_visual_timeout_no_foreground"
      ;;
    21)
      classification="prime_nonroot_visual_unexpected_root_enabled"
      ;;
    *)
      classification="prime_nonroot_visual_gate_rc_${gate_rc}"
      ;;
  esac
fi

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'unroot_rc=%s\n' "${unroot_rc}"
  printf 'gate_rc=%s\n' "${gate_rc}"
  printf 'classification=%s\n' "${classification}"
  printf 'restore_root=%s\n' "${restore_root}"
  printf '\n## initial state\n'
  cat "${artifact_dir}/initial_state.txt" 2>/dev/null || true
  printf '\n## nonroot state\n'
  cat "${artifact_dir}/nonroot_state.txt" 2>/dev/null || true
  printf '\n## prime visual gate summary\n'
  cat "${artifact_dir}/prime_visual_gate/prime_visual_gate_summary.txt" 2>/dev/null || true
  printf '\n## restore root\n'
  cat "${artifact_dir}/restore_adb_root.txt" 2>/dev/null || true
  printf '\n## final state\n'
  cat "${artifact_dir}/final_state.txt" 2>/dev/null || true
} >"${artifact_dir}/summary.txt"

cat "${artifact_dir}/summary.txt"
exit "${gate_rc}"
