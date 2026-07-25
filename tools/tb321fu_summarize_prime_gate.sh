#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: tb321fu_summarize_prime_gate.sh ARTIFACT_DIR

Summarize a TB321FU Prime/Widevine non-root app-gate artifact.
This is read-only and does not talk to the device.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" || $# -ne 1 ]]; then
  usage
  exit $([[ $# -eq 1 ]] && [[ "${1:-}" =~ ^(-h|--help)$ ]] && echo 0 || echo 2)
fi

artifact_dir="$1"
if [[ ! -d "$artifact_dir" ]]; then
  echo "artifact_dir_missing=$artifact_dir" >&2
  exit 1
fi

grep_count() {
  local pattern="$1"
  { grep -R -h -E "$pattern" "$artifact_dir" 2>/dev/null || true; } | wc -l | tr -d ' '
}

first_match() {
  local pattern="$1"
  { grep -R -h -m 1 -E "$pattern" "$artifact_dir" 2>/dev/null || true; } | head -1
}

echo "# TB321FU Prime/Widevine gate summary"
echo "artifact_dir=$artifact_dir"

echo
echo "## Session state"
first_match '^service\.adb\.root='
first_match '^uid='
first_match '^slot='
first_match '^boot_completed='
first_match '^verifiedbootstate='

echo
echo "## Focused counts"
secure_video_imports=$(grep_count 'TB321FU_BUFTRACE import .*sdm_fmt=Y_CBCR_420.*buffer_type=1')
secure_video_forced=$(grep_count 'TB321FU_SECURE_VIDEO forcing protected video layer')
secure_video_preferred=$(grep_count 'TB321FU_SECURE_VIDEO preferred')
secure_video_postprepare=$(grep_count 'TB321FU_SECURE_VIDEO postprepare')
secure_video_plane=$(grep_count 'TB321FU_SECURE_VIDEO plane')
prepare_trace_hits=$(grep_count 'TB321FU_PTRACE')
comp_trace_hits=$(grep_count 'TB321FU_CMPTRACE')
resource_prepare_errors=$(grep_count 'TB321FU_CMPTRACE attempt .*ResourcePrepare .*error=-?[1-9][0-9]*')
hw_validate_errors=$(grep_count 'TB321FU_PTRACE hw Validate .*error=-?[1-9][0-9]*|failed with error -?[1-9][0-9]* for .*DRM')
framebuffer_secure_maps=$(grep_count 'TB321FU_BUFTRACE mapfb .*name=FramebufferSurface .*secure_present=1')
framebuffer_createfb_fails=$(grep_count 'CreateFbId failed.*format: RGBA_8888.*error 22')
prime_fd_fails=$(grep_count 'drmPrimeFDToHandle failed')
oemcrypto_errors=$(grep_count 'QCOM-OEMCrypto: Error')
resfallback_hits=$(grep_count 'TB321FU_RESFALLBACK')
prime_secure_codec_reports=$(grep_count 'com.amazon.avod.thirdpartyclient.*codec=c2\.qti\..*\.decoder\.secure|codec=c2\.qti\..*\.decoder\.secure.*com.amazon.avod.thirdpartyclient')
prime_pip_events=$(grep_count 'PICTURE_IN_PICTURE_ENTER.*com.amazon.avod.thirdpartyclient|type = PIP.*com.amazon.avod.thirdpartyclient|PipTransition.*com.amazon.avod.thirdpartyclient')
prime_home_events=$(grep_count 'android.intent.category.HOME.*QuickstepLauncher|QuickstepLauncher.*android.intent.category.HOME')
prime_display_off_events=$(grep_count 'Add SleepToken: tag=Display-off|Layerstack set to -1|state OFF, committedState OFF')
prime_player_foreground_focus=$(grep_count 'topResumedActivity=.*com.amazon.avod.thirdpartyclient/com.amazon.avod.app.PlayerActivity|mCurrentFocus=.*com.amazon.avod.thirdpartyclient/com.amazon.avod.app.PlayerActivity|mFocusedWindow=.*com.amazon.avod.thirdpartyclient/com.amazon.avod.app.PlayerActivity')
launcher_foreground_focus=$(grep_count 'topResumedActivity=.*QuickstepLauncher|mCurrentFocus=.*QuickstepLauncher|mFocusedWindow=.*QuickstepLauncher')
display_off_current_state=$(grep_count 'state OFF, committedState OFF')

echo "secure_video_imports=$secure_video_imports"
echo "secure_video_forced=$secure_video_forced"
echo "secure_video_preferred=$secure_video_preferred"
echo "secure_video_postprepare=$secure_video_postprepare"
echo "secure_video_plane=$secure_video_plane"
echo "tb321fu_prepare_trace_hits=$prepare_trace_hits"
echo "tb321fu_comp_trace_hits=$comp_trace_hits"
echo "resource_prepare_errors=$resource_prepare_errors"
echo "hw_validate_errors=$hw_validate_errors"
echo "framebuffer_secure_maps=$framebuffer_secure_maps"
echo "framebuffer_createfb_fails=$framebuffer_createfb_fails"
echo "drmPrimeFDToHandle_fails=$prime_fd_fails"
echo "qcom_oemcrypto_errors=$oemcrypto_errors"
echo "tb321fu_resfallback_hits=$resfallback_hits"
echo "prime_secure_codec_reports=$prime_secure_codec_reports"
echo "prime_pip_events=$prime_pip_events"
echo "prime_home_events=$prime_home_events"
echo "prime_display_off_events=$prime_display_off_events"
echo "prime_player_foreground_focus=$prime_player_foreground_focus"
echo "launcher_foreground_focus=$launcher_foreground_focus"
echo "display_off_current_state=$display_off_current_state"

echo
echo "## Unique HWC video imports"
grep -R -h -E 'TB321FU_BUFTRACE import .*sdm_fmt=Y_CBCR_420.*buffer_type=1' "$artifact_dir" \
  2>/dev/null \
  | sed -E 's/.*layer=([0-9]+) comp=([0-9]+).*sdm_fmt=([^ ]+).*aligned=([^ ]+) unaligned=([^ ]+).*usage=([^ ]+) buffer_type=([^ ]+).*/layer=\1 comp=\2 fmt=\3 aligned=\4 unaligned=\5 usage=\6 type=\7/' \
  | sort | uniq -c | head -20 || true

echo
echo "## Unique secure framebuffer maps"
grep -R -h -E 'TB321FU_BUFTRACE mapfb .*name=FramebufferSurface .*secure_present=1' "$artifact_dir" \
  2>/dev/null \
  | sed -E 's/.*name=([^ ]+) comp=([0-9]+).*fmt=([^ ]+) size=([^ ]+).*usage=([^ ]+) secure_present=([0-9]).*/name=\1 comp=\2 fmt=\3 size=\4 usage=\5 secure=\6/' \
  | sort | uniq -c | head -20 || true

echo
echo "## Prepare/resource trace samples"
grep -R -h -E 'TB321FU_SECURE_VIDEO|TB321FU_PTRACE|TB321FU_CMPTRACE' "$artifact_dir" \
  2>/dev/null \
  | head -80 || true

echo
echo "## Classification"
if [[ "$secure_video_imports" -gt 0 && "$secure_video_forced" -eq 0 && "$secure_video_preferred" -eq 0 ]]; then
  echo "classification=protected_video_reaches_hwc_but_secure_video_forcing_did_not_fire"
elif [[ "$secure_video_plane" -gt 0 && "$framebuffer_createfb_fails" -gt 0 ]]; then
  echo "classification=secure_video_plane_programmed_but_secure_framebuffer_import_still_fails"
elif [[ "$secure_video_plane" -gt 0 ]]; then
  echo "classification=secure_video_plane_programmed_without_known_framebuffer_import_failure"
elif [[ "$secure_video_forced" -gt 0 && "$secure_video_postprepare" -gt 0 && "$framebuffer_createfb_fails" -gt 0 ]]; then
  echo "classification=secure_video_postprepare_seen_but_secure_framebuffer_import_still_fails"
elif [[ "$secure_video_forced" -gt 0 && "$secure_video_postprepare" -gt 0 ]]; then
  echo "classification=secure_video_postprepare_seen_without_known_framebuffer_import_failure"
elif [[ "$secure_video_forced" -gt 0 && "$resource_prepare_errors" -gt 0 ]]; then
  echo "classification=secure_video_forced_but_sdm_resource_prepare_failed"
elif [[ "$secure_video_forced" -gt 0 && "$hw_validate_errors" -gt 0 ]]; then
  echo "classification=secure_video_forced_but_drm_hw_validate_failed"
elif [[ "$secure_video_forced" -gt 0 && "$framebuffer_createfb_fails" -gt 0 ]]; then
  echo "classification=secure_video_forced_but_secure_framebuffer_import_still_fails"
elif [[ "$secure_video_forced" -gt 0 && "$framebuffer_createfb_fails" -eq 0 ]]; then
  echo "classification=secure_video_sde_preferred_no_framebuffer_import_failure_seen"
elif [[ "$secure_video_preferred" -gt 0 && "$framebuffer_createfb_fails" -gt 0 ]]; then
  echo "classification=secure_video_preferred_but_secure_framebuffer_import_still_fails"
elif [[ "$secure_video_preferred" -gt 0 && "$framebuffer_createfb_fails" -eq 0 ]]; then
  echo "classification=secure_video_preferred_without_known_framebuffer_import_failure"
elif [[ "$secure_video_imports" -gt 0 && "$framebuffer_createfb_fails" -gt 0 ]]; then
  echo "classification=protected_video_reaches_hwc_but_secure_framebuffer_import_still_fails"
elif [[ "$secure_video_imports" -gt 0 ]]; then
  echo "classification=protected_video_reaches_hwc_without_known_framebuffer_import_failure"
elif [[ "$framebuffer_createfb_fails" -gt 0 ]]; then
  echo "classification=secure_framebuffer_import_fails_without_video_import_in_captured_logs"
elif [[ "$prime_secure_codec_reports" -gt 0 &&
        "$secure_video_imports" -eq 0 &&
        "$secure_video_forced" -eq 0 &&
        "$secure_video_preferred" -eq 0 &&
        "$secure_video_postprepare" -eq 0 &&
        "$secure_video_plane" -eq 0 &&
        "$framebuffer_createfb_fails" -eq 0 ]] &&
     [[ "$launcher_foreground_focus" -gt 0 || "$display_off_current_state" -gt 0 ]]; then
  echo "classification=prime_secure_codec_seen_but_finish_snapshot_not_foreground_player"
elif [[ "$prime_secure_codec_reports" -gt 0 &&
        "$secure_video_imports" -eq 0 &&
        "$secure_video_forced" -eq 0 &&
        "$secure_video_preferred" -eq 0 &&
        "$secure_video_postprepare" -eq 0 &&
        "$secure_video_plane" -eq 0 &&
        "$framebuffer_createfb_fails" -eq 0 ]] &&
     [[ "$prime_pip_events" -gt 0 || "$prime_home_events" -gt 0 || "$prime_display_off_events" -gt 0 ]]; then
  echo "classification=prime_secure_codec_seen_but_display_capture_left_playback_context"
elif [[ "$prime_secure_codec_reports" -gt 0 &&
        "$secure_video_imports" -eq 0 &&
        "$secure_video_forced" -eq 0 &&
        "$secure_video_preferred" -eq 0 &&
        "$secure_video_postprepare" -eq 0 &&
        "$secure_video_plane" -eq 0 &&
        "$framebuffer_createfb_fails" -eq 0 ]]; then
  echo "classification=prime_secure_codec_seen_without_display_pipeline_signature"
else
  echo "classification=no_prime_secure_video_display_failure_signature_in_captured_logs"
fi
