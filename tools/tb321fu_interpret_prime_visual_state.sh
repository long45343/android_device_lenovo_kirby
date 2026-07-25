#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_interpret_prime_visual_state.sh --artifact-dir DIR

Read a tb321fu_collect_prime_visual_state.sh artifact and emit a concise Prime
visual-state interpretation. This helper is host-side only: it does not touch
the device.
EOF
}

artifact_dir=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --artifact-dir)
      artifact_dir="$2"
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

if [ -z "${artifact_dir}" ]; then
  echo "missing required --artifact-dir" >&2
  usage >&2
  exit 2
fi

summary="${artifact_dir}/summary.txt"
if [ ! -s "${summary}" ]; then
  echo "missing summary: ${summary}" >&2
  exit 3
fi

field() {
  local key="$1"
  sed -n "s/^${key}=//p" "${summary}" | tail -n 1
}

num_field() {
  local key="$1"
  local value
  value="$(field "${key}")"
  case "${value}" in
    ''|*[!0-9]*)
      printf '0\n'
      ;;
    *)
      printf '%s\n' "${value}"
      ;;
  esac
}

collector_classification="$(field classification)"
adb_root_enabled="$(num_field adb_root_enabled)"
prime_focus_count="$(num_field prime_focus_count)"
focus_null_count="$(num_field focus_null_count)"
colorfade_composition_count="$(num_field colorfade_composition_count)"
prime_secure_surface_count="$(num_field prime_secure_surface_count)"
prime_device_composition_count="$(num_field prime_device_composition_count)"
secure_codec_count="$(num_field secure_codec_count)"
widevine_count="$(num_field widevine_count)"

interpretation="prime_visual_interpretation_unclassified"
next_action="inspect artifact summary and raw dumpsys output"

if [ "${prime_focus_count}" = "0" ]; then
  interpretation="prime_not_foreground"
  next_action="repeat collection while Prime PlayerActivity is foreground and the visible symptom is still present"
elif [ "${adb_root_enabled}" != "0" ]; then
  interpretation="prime_invalid_adb_root_enabled"
  next_action="repeat Prime protected-playback validation after adb unroot; adb root is a known invalidating condition for Prime protected video"
elif [ "${focus_null_count}" != "0" ] || [ "${colorfade_composition_count}" != "0" ]; then
  interpretation="prime_display_transition_or_colorfade"
  next_action="do not change secure-video policy from this artifact alone; repeat after transition settles or capture pstore if reboot follows"
elif [ "${secure_codec_count}" = "0" ]; then
  interpretation="prime_no_secure_codec_evidence"
  next_action="continue at Prime app/Widevine session setup rather than display-plane policy"
elif [ "${prime_secure_surface_count}" = "0" ]; then
  interpretation="prime_secure_codec_without_secure_surface"
  next_action="continue at app SurfaceView creation or SurfaceFlinger layer publication"
elif [ "${prime_device_composition_count}" = "0" ]; then
  interpretation="prime_secure_surface_without_device_composition"
  next_action="continue at HWC/SDM layer selection and secure-video SDE-preferred policy"
elif [ "${prime_secure_surface_count}" != "0" ] &&
     [ "${prime_device_composition_count}" != "0" ] &&
     [ "${secure_codec_count}" != "0" ]; then
  interpretation="prime_secure_decode_surface_and_device_composition_present"
  next_action="if human still sees black video, continue at DRM plane commit/presentation, ColorFade/overlay, or panel presentation evidence; if video is visible, begin stability hardening"
fi

case "${collector_classification}" in
  prime_visual_state_focus_null_or_colorfade_present)
    interpretation="prime_display_transition_or_colorfade"
    next_action="repeat once transition settles; if reboot follows, collect pstore before further display-policy edits"
    ;;
  prime_visual_state_not_foreground)
    interpretation="prime_not_foreground"
    next_action="repeat collection while Prime PlayerActivity is foreground"
    ;;
  prime_visual_state_invalid_adb_root_enabled)
    interpretation="prime_invalid_adb_root_enabled"
    next_action="repeat Prime protected-playback validation after adb unroot; do not use this artifact as a display/DRM regression proof"
    ;;
esac

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'collector_classification=%s\n' "${collector_classification}"
  printf 'adb_root_enabled=%s\n' "${adb_root_enabled}"
  printf 'prime_focus_count=%s\n' "${prime_focus_count}"
  printf 'focus_null_count=%s\n' "${focus_null_count}"
  printf 'colorfade_composition_count=%s\n' "${colorfade_composition_count}"
  printf 'prime_secure_surface_count=%s\n' "${prime_secure_surface_count}"
  printf 'prime_device_composition_count=%s\n' "${prime_device_composition_count}"
  printf 'secure_codec_count=%s\n' "${secure_codec_count}"
  printf 'widevine_count=%s\n' "${widevine_count}"
  printf 'interpretation=%s\n' "${interpretation}"
  printf 'next_action=%s\n' "${next_action}"
} > "${artifact_dir}/prime_visual_interpretation.txt"

cat "${artifact_dir}/prime_visual_interpretation.txt"
