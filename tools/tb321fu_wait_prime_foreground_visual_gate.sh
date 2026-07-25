#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_wait_prime_foreground_visual_gate.sh [options]

Options:
  --serial SERIAL              default: HA2C5K1V
  --artifact-dir DIR           default: /mnt/ssd2/tb321fu_image_backups/...
  --timeout-seconds N          default: 600
  --interval-seconds N         default: 2
  --watch-seconds N            pass through to tb321fu_prime_visual_gate.sh
  --allow-adb-root-invalid-capture
                             run the visual gate even if adb root is enabled

Wait until Prime Video appears to be the foreground playback app, then run the
read-only Prime visual-state gate. This script does not launch or stop apps,
toggle root, set properties, reboot, build, flash, or modify device data.

Keep the reported visual failure visible while this waits. By default, the
wrapper refuses a foreground Prime capture while adb root is enabled because
that runtime state is a known invalidating condition for Prime protected video.
EOF
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/prime_wait_foreground_visual_gate_$(date +%Y%m%d_%H%M%S)"
timeout_seconds=600
interval_seconds=2
watch_seconds=""
allow_adb_root_invalid_capture=0
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --serial)
      serial="$2"
      shift 2
      ;;
    --artifact-dir)
      artifact_dir="$2"
      shift 2
      ;;
    --timeout-seconds)
      timeout_seconds="$2"
      shift 2
      ;;
    --interval-seconds)
      interval_seconds="$2"
      shift 2
      ;;
    --watch-seconds)
      watch_seconds="$2"
      shift 2
      ;;
    --allow-adb-root-invalid-capture)
      allow_adb_root_invalid_capture=1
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

adb_cmd=(adb -s "${serial}")
focus_log="${artifact_dir}/prime_foreground_wait.log"
focus_last="${artifact_dir}/prime_foreground_last_state.txt"
gate_stdout="${artifact_dir}/wait_prime_visual_gate_stdout.txt"
gate_stderr="${artifact_dir}/wait_prime_visual_gate_stderr.txt"
status_file="${artifact_dir}/wait_prime_visual_gate_status.txt"

is_prime_foreground() {
  local focus_text="$1"

  if grep -Eq 'com\.amazon\.avod\.thirdpartyclient' <<<"${focus_text}"; then
    return 0
  fi

  return 1
}

capture_focus_state() {
  "${adb_cmd[@]}" shell '
    {
      dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" || true
      dumpsys activity activities 2>/dev/null | grep -E "topResumedActivity|ResumedActivity" || true
    } | head -n 80
  ' | tr -d '\r'
}

adb_root_enabled() {
  local root_value
  root_value="$("${adb_cmd[@]}" shell 'getprop service.adb.root' 2>/dev/null | tr -d '\r' | tail -n 1 || true)"
  case "${root_value}" in
    1|true|y|yes)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

start_epoch="$(date +%s)"
deadline=$((start_epoch + timeout_seconds))

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'timeout_seconds=%s\n' "${timeout_seconds}"
  printf 'interval_seconds=%s\n' "${interval_seconds}"
  printf 'watch_seconds=%s\n' "${watch_seconds:-0}"
  printf 'allow_adb_root_invalid_capture=%s\n' "${allow_adb_root_invalid_capture}"
  printf 'start_time=%s\n' "$(date --iso-8601=seconds)"
} > "${status_file}"

while true; do
  now="$(date +%s)"
  focus_state="$(capture_focus_state || true)"
  {
    printf '\n# %s elapsed=%ss\n' "$(date --iso-8601=seconds)" "$((now - start_epoch))"
    printf '%s\n' "${focus_state}"
  } >> "${focus_log}"
  printf '%s\n' "${focus_state}" > "${focus_last}"

  if is_prime_foreground "${focus_state}"; then
    root_enabled=0
    if adb_root_enabled; then
      root_enabled=1
    fi
    {
      printf 'foreground_detected=1\n'
      printf 'foreground_time=%s\n' "$(date --iso-8601=seconds)"
      printf 'adb_root_enabled_at_foreground=%s\n' "${root_enabled}"
    } >> "${status_file}"

    if [ "${root_enabled}" = "1" ] && [ "${allow_adb_root_invalid_capture}" != "1" ]; then
      {
        printf 'gate_refused=1\n'
        printf 'classification=prime_wait_refused_adb_root_enabled\n'
        printf 'next_action=run adb unroot, reproduce Prime foreground playback again, then rerun this wrapper\n'
      } >> "${status_file}"
      {
        printf 'artifact_dir=%s\n' "${artifact_dir}"
        printf 'serial=%s\n' "${serial}"
        printf 'foreground_detected=1\n'
        printf 'adb_root_enabled_at_foreground=1\n'
        printf 'classification=prime_wait_refused_adb_root_enabled\n'
        printf 'next_action=run adb unroot, reproduce Prime foreground playback again, then rerun this wrapper\n'
      } > "${artifact_dir}/prime_visual_gate_summary.txt"
      cat "${artifact_dir}/prime_visual_gate_summary.txt"
      exit 21
    fi

    gate_args=(
      "${script_dir}/tb321fu_prime_visual_gate.sh"
      --serial "${serial}"
      --artifact-dir "${artifact_dir}"
    )
    if [ -n "${watch_seconds}" ]; then
      gate_args+=(--watch-seconds "${watch_seconds}")
    fi

    set +e
    "${gate_args[@]}" > "${gate_stdout}" 2> "${gate_stderr}"
    gate_rc="$?"
    set -e

    printf 'gate_rc=%s\n' "${gate_rc}" >> "${status_file}"
    cat "${gate_stdout}"
    exit "${gate_rc}"
  fi

  if [ "${now}" -ge "${deadline}" ]; then
    {
      printf 'foreground_detected=0\n'
      printf 'timeout_time=%s\n' "$(date --iso-8601=seconds)"
    } >> "${status_file}"
    echo "Prime foreground was not detected before timeout." >&2
    echo "artifact_dir=${artifact_dir}" >&2
    exit 124
  fi

  sleep "${interval_seconds}"
done
