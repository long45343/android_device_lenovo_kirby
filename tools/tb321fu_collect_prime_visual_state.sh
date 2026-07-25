#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_collect_prime_visual_state.sh [options]

Options:
  --serial SERIAL              default: HA2C5K1V
  --artifact-dir DIR           default: /mnt/ssd2/tb321fu_image_backups/...
  --watch-seconds N            optional read-only delay before a second snapshot

Collect read-only Prime Video visual/display state. This helper does not launch
or stop apps, toggle root, change properties, reboot, or flash. Use it while
Prime playback is active to capture whether black video correlates with
ColorFade/focus-null, secure SurfaceView presence, HWC device composition,
Widevine secure codec activity, or display trace properties.
EOF
}

serial="HA2C5K1V"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/prime_visual_state_$(date +%Y%m%d_%H%M%S)"
watch_seconds="0"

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

capture_shell() {
  local name="$1"
  shift
  {
    printf '# %s\n' "${name}"
    printf '# %s\n\n' "$(date -Is)"
    adb_shell "$@" 2>&1 || true
  } > "${artifact_dir}/${name}.txt"
}

capture_host() {
  local name="$1"
  shift
  {
    printf '# %s\n' "${name}"
    printf '# %s\n\n' "$(date -Is)"
    "$@"
  } > "${artifact_dir}/${name}.txt" 2>&1 || true
}

capture_snapshot() {
  local prefix="$1"
  capture_shell "${prefix}_state" '
printf "boot=%s\n" "$(getprop sys.boot_completed)"
printf "slot=%s\n" "$(getprop ro.boot.slot_suffix)"
printf "verified=%s\n" "$(getprop ro.boot.verifiedbootstate)"
printf "root=%s\n" "$(getprop service.adb.root)"
printf "drm_trace=%s\n" "$(getprop debug.tb321fu.drm_trace)"
printf "secure_fullscreen_only=%s\n" "$(getprop debug.display.tb321fu_secure_video_fullscreen_only)"
printf "buffer_trace=%s\n" "$(getprop debug.display.tb321fu_buffer_trace)"
printf "prepare_trace=%s\n" "$(getprop debug.display.tb321fu_prepare_trace)"
printf "force_split_trace=%s\n" "$(getprop debug.display.tb321fu_force_split_trace)"
printf "focus=\n"
dumpsys window | grep -E "mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState" | head -n 30 || true
printf "activity=\n"
dumpsys activity activities | grep -E "topResumedActivity|ResumedActivity|mResumedActivity" | head -n 30 || true
'
  capture_shell "${prefix}_window" 'dumpsys window'
  capture_shell "${prefix}_activity_activities" 'dumpsys activity activities'
  capture_shell "${prefix}_surfaceflinger" 'dumpsys SurfaceFlinger'
  capture_shell "${prefix}_display" 'dumpsys display'
  capture_shell "${prefix}_media_metrics" 'dumpsys media.metrics'
}

capture_host adb_state adb_cmd get-state
capture_snapshot initial

if [ "${watch_seconds}" != "0" ]; then
  sleep "${watch_seconds}"
  capture_snapshot "post_watch"
fi

adb_cmd logcat -d -v threadtime -b main,system,crash \
  > "${artifact_dir}/logcat_threadtime.txt" 2>&1 || true

sf="${artifact_dir}/initial_surfaceflinger.txt"
state="${artifact_dir}/initial_state.txt"
metrics="${artifact_dir}/initial_media_metrics.txt"
logcat_file="${artifact_dir}/logcat_threadtime.txt"

grep -aEi 'ColorFade|SurfaceView\[com\.amazon\.avod|PlayerActivity#|Display .*HWC layers|Output Layer|displayFrame=|composition=|isEnabled=|usesDeviceComposition|secure:' "${sf}" \
  > "${artifact_dir}/surfaceflinger_prime_visual_focus.txt" 2>/dev/null || true

prime_focus_count="$(grep -aEc 'com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity' "${state}" 2>/dev/null || true)"
adb_root_enabled="$(sed -n 's/^root=//p' "${state}" 2>/dev/null | tail -n 1)"
case "${adb_root_enabled}" in
  1|true|y|yes)
    adb_root_enabled="1"
    ;;
  *)
    adb_root_enabled="0"
    ;;
esac
focus_null_count="$(grep -aEc 'mCurrentFocus=null' "${state}" 2>/dev/null || true)"
colorfade_count="$(grep -aEc 'ColorFade' "${sf}" 2>/dev/null || true)"
colorfade_composition_count="$(awk '
  /Composition list \(top to bottom\)/ { in_composition = 1; next }
  /^Layer Hierarchy/ { in_composition = 0 }
  in_composition && /Layer \[[0-9]+\].*ColorFade/ { count++ }
  END { print count + 0 }
' "${sf}" 2>/dev/null || true)"
prime_surface_count="$(grep -aEc 'SurfaceView\[com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity\]' "${sf}" 2>/dev/null || true)"
prime_secure_surface_count="$(grep -aEc 'SurfaceView\[com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity\].*secure: 1|\(Secure\).*SurfaceView\[com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity\]' "${sf}" 2>/dev/null || true)"
prime_device_composition_count="$(awk '
  /Output Layer .*SurfaceView\[com\.amazon\.avod\.thirdpartyclient\/com\.amazon\.avod\.app\.PlayerActivity\]/ { in_prime = 1; next }
  /^  - Output Layer/ { in_prime = 0 }
  in_prime && /hwc: layer=.*composition=DEVICE/ { count++; in_prime = 0 }
  END { print count + 0 }
' "${sf}" 2>/dev/null || true)"
prime_display_frame_lines="$(grep -aE 'Output Layer .*SurfaceView\[com\.amazon\.avod\.thirdpartyclient/com\.amazon\.avod\.app\.PlayerActivity\]|displayFrame=\[' "${artifact_dir}/surfaceflinger_prime_visual_focus.txt" 2>/dev/null | head -n 20 || true)"
secure_codec_count="$(grep -aEic 'c2\.qti\..*\.secure|secure.*decoder|decoder.*secure' "${metrics}" 2>/dev/null || true)"
widevine_count="$(grep -aEic 'widevine|oemcrypto|WVCdm|QCOM-OEMCrypto' "${metrics}" "${logcat_file}" 2>/dev/null |
  awk -F: '{ if (NF == 1) { sum += $1 } else { sum += $NF } } END { print sum + 0 }')"

classification="prime_visual_state_unclassified"
if [ "${prime_focus_count}" = "0" ]; then
  classification="prime_visual_state_not_foreground"
elif [ "${adb_root_enabled}" = "1" ]; then
  classification="prime_visual_state_invalid_adb_root_enabled"
elif [ "${focus_null_count}" != "0" ] || [ "${colorfade_composition_count}" != "0" ]; then
  classification="prime_visual_state_focus_null_or_colorfade_present"
elif [ "${prime_secure_surface_count}" != "0" ] && [ "${prime_device_composition_count}" != "0" ] &&
     [ "${secure_codec_count}" != "0" ]; then
  classification="prime_visual_state_secure_surface_device_composition_and_secure_codec_seen"
elif [ "${prime_secure_surface_count}" != "0" ] && [ "${secure_codec_count}" != "0" ]; then
  classification="prime_visual_state_secure_surface_and_secure_codec_seen"
elif [ "${prime_surface_count}" != "0" ]; then
  classification="prime_visual_state_prime_surface_seen_without_secure_codec"
fi

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'watch_seconds=%s\n' "${watch_seconds}"
  printf 'adb_root_enabled=%s\n' "${adb_root_enabled}"
  printf 'prime_focus_count=%s\n' "${prime_focus_count}"
  printf 'focus_null_count=%s\n' "${focus_null_count}"
  printf 'colorfade_count=%s\n' "${colorfade_count}"
  printf 'colorfade_composition_count=%s\n' "${colorfade_composition_count}"
  printf 'prime_surface_count=%s\n' "${prime_surface_count}"
  printf 'prime_secure_surface_count=%s\n' "${prime_secure_surface_count}"
  printf 'prime_device_composition_count=%s\n' "${prime_device_composition_count}"
  printf 'secure_codec_count=%s\n' "${secure_codec_count}"
  printf 'widevine_count=%s\n' "${widevine_count}"
  printf 'classification=%s\n' "${classification}"
  printf '\n## state\n'
  cat "${state}" 2>/dev/null || true
  printf '\n## Prime SurfaceFlinger focus\n'
  head -n 260 "${artifact_dir}/surfaceflinger_prime_visual_focus.txt" 2>/dev/null || true
  printf '\n## Prime display frame lines\n'
  printf '%s\n' "${prime_display_frame_lines}"
  printf '\n## secure codec / Widevine focus\n'
  grep -aEi 'c2\.qti\..*\.secure|secure.*decoder|decoder.*secure|widevine|oemcrypto|WVCdm|QCOM-OEMCrypto|com\.amazon\.avod|AmazonVideo' "${metrics}" "${logcat_file}" \
    | tail -n 220 || true
} > "${artifact_dir}/summary.txt"

cat "${artifact_dir}/summary.txt"
