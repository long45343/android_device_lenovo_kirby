#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  tb321fu_collect_nonroot_app_gates.sh [options]

Options:
  --serial SERIAL              default: HA2C5K1V
  --artifact-dir DIR           default: timestamped M8.446 artifact dir
  --watch-seconds N            media/audio watch seconds
  --drminfo-launch             launch DRM Info during collection; refused if
                                Prime PlayerActivity is foreground
  --allow-wifi-root-toggle     allow adb root/unroot over TCP transport
  --already-nonroot            skip adb unroot; caller already made adb non-root
  --no-restore-root            do not restore adb root before exit

Standalone use:
  Runs adb unroot, collects Play/Widevine/media/DRM evidence, then restores adb root.

Nested two-stage use:
  Prefer tb321fu_nonroot_app_gate_session.sh when human app operation must happen
  between adb unroot and final collection.
EOF
}

serial="HA2C5K1V"
artifact_dir="/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m8446_nonroot_app_gates_$(date +%Y%m%d_%H%M%S)"
watch_seconds="0"
drminfo_launch="0"
restore_done="0"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
allow_wifi_root_toggle="0"
unroot_started="0"
restore_root_on_exit="1"
already_nonroot="0"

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
    --watch-seconds)
      watch_seconds="$2"
      shift 2
      ;;
    --drminfo-launch)
      drminfo_launch="1"
      shift
      ;;
    --allow-wifi-root-toggle)
      allow_wifi_root_toggle="1"
      shift
      ;;
    --no-restore-root)
      restore_root_on_exit="0"
      shift
      ;;
    --already-nonroot)
      already_nonroot="1"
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
  while [ "${SECONDS}" -lt "${deadline}" ]; do
    maybe_connect_tcp
    if [ "$(adb_cmd get-state 2>/dev/null || true)" = "device" ]; then
      return 0
    fi
    sleep 2
  done
  return 1
}

capture_shell() {
  local name="$1"
  shift
  {
    printf '# %s\n' "${name}"
    printf '# %s\n\n' "$(date -Is)"
    adb_shell "$@" 2>&1 || true
  } > "${artifact_dir}/${name}.txt"
}

run_step() {
  local name="$1"
  shift
  set +e
  {
    printf '# %s\n' "${name}"
    printf '# %s\n' "$(date -Is)"
    printf '#'
    printf ' %q' "$@"
    printf '\n\n'
    "$@"
  } > "${artifact_dir}/${name}.stdout" 2> "${artifact_dir}/${name}.stderr"
  local rc="$?"
  set -e
  printf '%s=%s\n' "${name}" "${rc}" >> "${artifact_dir}/step_status.txt"
  return 0
}

restore_root() {
  if [ "${restore_done}" = "1" ]; then
    return 0
  fi
  if [ "${restore_root_on_exit}" != "1" ]; then
    return 0
  fi
  if [ "${unroot_started}" != "1" ] && [ "${already_nonroot}" != "1" ]; then
    return 0
  fi
  restore_done="1"
  {
    printf '# restore adb root\n'
    printf '# %s\n' "$(date -Is)"
    adb_cmd root 2>&1 || true
    sleep 2
    wait_for_device 60 || true
    printf '\n# post-restore state\n'
    adb_shell 'printf "service.adb.root=%s\n" "$(getprop service.adb.root)"; id' 2>&1 || true
    printf '\n# display trace cleanup\n'
    adb_shell 'setprop debug.display.tb321fu_buffer_trace 0; setprop debug.display.tb321fu_prepare_trace 0; setprop debug.display.tb321fu_force_split_trace 0; printf "debug.display.tb321fu_buffer_trace=%s\n" "$(getprop debug.display.tb321fu_buffer_trace)"; printf "debug.display.tb321fu_prepare_trace=%s\n" "$(getprop debug.display.tb321fu_prepare_trace)"; printf "debug.display.tb321fu_force_split_trace=%s\n" "$(getprop debug.display.tb321fu_force_split_trace)"' 2>&1 || true
  } > "${artifact_dir}/restore_adb_root.txt" 2>&1 || true
}

trap restore_root EXIT

: > "${artifact_dir}/step_status.txt"

{
  printf 'serial=%s\n' "${serial}"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'date=%s\n' "$(date -Is)"
} > "${artifact_dir}/run_context.txt"

wait_for_device 60

capture_shell initial_state '
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "service.adb.root=%s\n" "$(getprop service.adb.root)"
printf "service.adb.tcp.port=%s\n" "$(getprop service.adb.tcp.port)"
id
'

if [[ "${serial}" == *:* ]] &&
   [ "${allow_wifi_root_toggle}" != "1" ] &&
   { [ "${already_nonroot}" != "1" ] || [ "${restore_root_on_exit}" = "1" ]; }; then
  {
    printf 'Refusing adb root/unroot toggle over TCP transport by default.\n'
    printf 'serial=%s\n' "${serial}"
    printf 'Reason: adbd restarts during unroot/root and may drop Wi-Fi ADB with no wired fallback.\n'
    printf 'Use wired serial HA2C5K1V, or pass --allow-wifi-root-toggle when TCP transport loss is acceptable.\n'
  } > "${artifact_dir}/refused_wifi_root_toggle.txt"
  cat "${artifact_dir}/refused_wifi_root_toggle.txt"
  exit 3
fi

if [ "${already_nonroot}" = "1" ]; then
  {
    printf '# adb unroot\n'
    printf '# %s\n' "$(date -Is)"
    printf 'skipped: already_nonroot=1\n'
  } > "${artifact_dir}/adb_unroot.txt" 2>&1
else
  {
    printf '# adb unroot\n'
    printf '# %s\n' "$(date -Is)"
    adb_cmd unroot 2>&1 || true
  } > "${artifact_dir}/adb_unroot.txt" 2>&1
  unroot_started="1"

  sleep 2
  wait_for_device 60
fi

capture_shell nonroot_state '
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "boot_completed=%s\n" "$(getprop sys.boot_completed)"
printf "verifiedbootstate=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "service.adb.root=%s\n" "$(getprop service.adb.root)"
printf "service.adb.tcp.port=%s\n" "$(getprop service.adb.tcp.port)"
id
'

capture_shell prime_play_package_state '
for p in com.amazon.avod.thirdpartyclient com.android.vending com.google.android.gms com.google.android.gsf com.android.packageinstaller com.google.android.packageinstaller; do
  echo "== $p =="
  pm path "$p" 2>/dev/null || true
  dumpsys package "$p" 2>/dev/null | grep -E "versionName=|versionCode=|targetSdk=|pkgFlags=|privateFlags=|installerPackageName=|firstInstallTime=|lastUpdateTime=|User 0:|enabled=|hidden=|suspended=|stopped=" | head -180 || true
done
'

run_step play_install_state \
  "${script_dir}/tb321fu_collect_play_install_state.sh" \
  "${serial}" \
  "${artifact_dir}/play_install_state"

run_step widevine_drm \
  python3 "${script_dir}/tb321fu_widevine_drm_collect.py" \
  --serial "${serial}" \
  --artifact-dir "${artifact_dir}/widevine_drm"

run_step media_playback_audio_state \
  "${script_dir}/tb321fu_collect_media_playback_audio_state.sh" \
  "${serial}" \
  "${artifact_dir}/media_playback_audio_state" \
  "${watch_seconds}"

if [ "${drminfo_launch}" = "1" ]; then
  run_step drminfo_ads_dynamite \
    "${script_dir}/tb321fu_collect_drminfo_ads_dynamite.sh" \
    --launch \
    "${serial}" \
    "${artifact_dir}/drminfo_ads_dynamite"
else
  run_step drminfo_ads_dynamite \
    "${script_dir}/tb321fu_collect_drminfo_ads_dynamite.sh" \
    "${serial}" \
    "${artifact_dir}/drminfo_ads_dynamite"
fi

adb_cmd logcat -d -v threadtime -b main,system,crash > "${artifact_dir}/nonroot_app_logcat.txt" 2>&1 || true
rg -i 'prime|amazon|avod|widevine|wvcdm|oemcrypto|mediadrm|media\.drm|drm|finsky|phonesky|vending|packageinstaller|install_failed|androidruntime|fatal exception|anr in' \
  "${artifact_dir}/nonroot_app_logcat.txt" > "${artifact_dir}/nonroot_app_logcat_focus.txt" 2>/dev/null || true

restore_root
trap - EXIT

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf '\n## nonroot state\n'
  cat "${artifact_dir}/nonroot_state.txt" 2>/dev/null || true
  printf '\n## step status\n'
  cat "${artifact_dir}/step_status.txt" 2>/dev/null || true
  printf '\n## restore state\n'
  if [ "${restore_root_on_exit}" = "1" ]; then
    cat "${artifact_dir}/restore_adb_root.txt" 2>/dev/null || true
  else
    printf 'restore_root_on_exit=0\n'
  fi
  printf '\n## Prime/Play package focus\n'
  cat "${artifact_dir}/prime_play_package_state.txt" 2>/dev/null || true
  printf '\n## focused nonroot app log tail\n'
  tail -n 240 "${artifact_dir}/nonroot_app_logcat_focus.txt" 2>/dev/null || true
} > "${artifact_dir}/summary.txt"

cat "${artifact_dir}/summary.txt"
