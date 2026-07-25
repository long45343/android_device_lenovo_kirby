#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_finish_prime_gate.sh --artifact-dir DIR [options]

Finish a TB321FU Prime/Widevine non-root app gate, restore adb root through the
existing gate script, then write a Prime/Widevine classification summary into
the same artifact directory.

Options:
  --serial SERIAL              default: HA2C5K1V
  --artifact-dir DIR           required
  --watch-seconds N            pass through to finish collector
  --drminfo-launch             pass through to finish collector
  --allow-wifi-root-toggle     pass through to finish collector
EOF
}

serial="HA2C5K1V"
artifact_dir=""
watch_seconds=""
drminfo_launch="0"
allow_wifi_root_toggle="0"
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

mkdir -p "${artifact_dir}"

if [ ! -s "${artifact_dir}/session_context.txt" ] ||
   ! grep -q '^action=begin$' "${artifact_dir}/session_context.txt" 2>/dev/null; then
  {
    printf 'artifact_not_started_by_begin=1\n'
    printf 'artifact_dir=%s\n' "${artifact_dir}"
    printf 'missing_or_invalid=%s\n' "${artifact_dir}/session_context.txt"
    printf 'refusing_to_finish=1\n'
  } | tee "${artifact_dir}/prime_gate_finish_wrapper_refused.txt" >&2
  exit 3
fi

artifact_serial="$(sed -n 's/^serial=//p' "${artifact_dir}/session_context.txt" \
  2>/dev/null | head -n 1 || true)"
if [ -n "${artifact_serial}" ] && [ "${artifact_serial}" != "${serial}" ]; then
  {
    printf 'artifact_serial_mismatch=1\n'
    printf 'artifact_dir=%s\n' "${artifact_dir}"
    printf 'artifact_serial=%s\n' "${artifact_serial}"
    printf 'requested_serial=%s\n' "${serial}"
    printf 'refusing_to_finish=1\n'
  } | tee "${artifact_dir}/prime_gate_finish_wrapper_refused.txt" >&2
  exit 3
fi

if [ ! -s "${artifact_dir}/nonroot_state.txt" ] ||
   ! grep -q '^uid=2000(shell)' "${artifact_dir}/nonroot_state.txt" 2>/dev/null; then
  {
    printf 'artifact_nonroot_state_missing_or_unexpected=1\n'
    printf 'artifact_dir=%s\n' "${artifact_dir}"
    printf 'missing_or_invalid=%s\n' "${artifact_dir}/nonroot_state.txt"
    printf 'refusing_to_finish=1\n'
  } | tee "${artifact_dir}/prime_gate_finish_wrapper_refused.txt" >&2
  exit 3
fi

finish_args=(
  "${script_dir}/tb321fu_nonroot_app_gate_session.sh"
  finish
  --serial "${serial}"
  --artifact-dir "${artifact_dir}"
)

if [ -n "${watch_seconds}" ]; then
  finish_args+=(--watch-seconds "${watch_seconds}")
fi
if [ "${drminfo_launch}" = "1" ]; then
  finish_args+=(--drminfo-launch)
fi
if [ "${allow_wifi_root_toggle}" = "1" ]; then
  finish_args+=(--allow-wifi-root-toggle)
fi

set +e
"${finish_args[@]}" > "${artifact_dir}/prime_gate_finish_wrapper_finish_stdout.txt" \
  2> "${artifact_dir}/prime_gate_finish_wrapper_finish_stderr.txt"
finish_rc="$?"
set -e

set +e
"${script_dir}/tb321fu_summarize_prime_gate.sh" "${artifact_dir}" \
  > "${artifact_dir}/prime_gate_summary.txt" \
  2> "${artifact_dir}/prime_gate_summary.stderr.txt"
summary_rc="$?"
set -e

classification="$(sed -n 's/^classification=//p' "${artifact_dir}/prime_gate_summary.txt" \
  2>/dev/null | tail -n 1 || true)"
case "${classification}" in
  protected_video_reaches_hwc_but_secure_video_forcing_did_not_fire)
    next_action="fix secure/protected video classification before another playback gate"
    ;;
  secure_video_forced_but_sdm_resource_prepare_failed)
    next_action="continue at SDM strategy/resource assignment"
    ;;
  secure_video_forced_but_drm_hw_validate_failed)
    next_action="continue at DRM validate/plane programming"
    ;;
  secure_video_plane_programmed_but_secure_framebuffer_import_still_fails|\
  secure_video_postprepare_seen_but_secure_framebuffer_import_still_fails|\
  secure_video_preferred_but_secure_framebuffer_import_still_fails|\
  secure_video_forced_but_secure_framebuffer_import_still_fails|\
  protected_video_reaches_hwc_but_secure_framebuffer_import_still_fails|\
  secure_framebuffer_import_fails_without_video_import_in_captured_logs)
    next_action="continue at secure framebuffer import or protected client target removal"
    ;;
  secure_video_plane_programmed_without_known_framebuffer_import_failure)
    next_action="compare with human playback result and continue at DRM commit/presentation if still audio-only"
    ;;
  prime_secure_codec_seen_but_finish_snapshot_not_foreground_player)
    next_action="repeat the non-root Prime gate; finish only while PlayerActivity is still foreground/fullscreen"
    ;;
  prime_secure_codec_seen_but_display_capture_left_playback_context)
    next_action="repeat the non-root Prime gate with PlayerActivity kept foreground/fullscreen; do not press Home or Power during capture"
    ;;
  prime_secure_codec_seen_without_display_pipeline_signature)
    next_action="collect foreground playback with the PostPrepare/DRM-plane trace image before choosing a display or app/DRM branch"
    ;;
  secure_video_sde_preferred_no_framebuffer_import_failure_seen|\
  secure_video_preferred_without_known_framebuffer_import_failure|\
  secure_video_postprepare_seen_without_known_framebuffer_import_failure|\
  protected_video_reaches_hwc_without_known_framebuffer_import_failure|\
  no_prime_secure_video_display_failure_signature_in_captured_logs)
    next_action="compare with human playback result and inspect non-display DRM/app evidence"
    ;;
  "")
    next_action="classification missing; inspect prime_gate_summary.stderr.txt and raw logs"
    ;;
  *)
    next_action="classification unrecognized; inspect prime_gate_summary.txt"
    ;;
esac

{
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'serial=%s\n' "${serial}"
  printf 'finish_rc=%s\n' "${finish_rc}"
  printf 'summary_rc=%s\n' "${summary_rc}"
  printf 'summary_path=%s\n' "${artifact_dir}/prime_gate_summary.txt"
  printf 'classification=%s\n' "${classification}"
  printf 'next_action=%s\n' "${next_action}"
  printf '\n## summary\n'
  cat "${artifact_dir}/prime_gate_summary.txt" 2>/dev/null || true
  printf '\n## finish stdout tail\n'
  tail -n 120 "${artifact_dir}/prime_gate_finish_wrapper_finish_stdout.txt" 2>/dev/null || true
  printf '\n## finish stderr tail\n'
  tail -n 120 "${artifact_dir}/prime_gate_finish_wrapper_finish_stderr.txt" 2>/dev/null || true
} > "${artifact_dir}/prime_gate_finish_wrapper_summary.txt"

cat "${artifact_dir}/prime_gate_finish_wrapper_summary.txt"

if [ "${finish_rc}" -ne 0 ]; then
  exit "${finish_rc}"
fi
exit "${summary_rc}"
