#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_post_source_gki_protected_playback_session.sh [options]

Options:
  --scenario NAME             plan | nonroot-visual | preserve-visible | template
                              default: plan
  --serial SERIAL             default: HA2C5K1V
  --artifact-dir DIR          default: /mnt/ssd2/tb321fu_image_backups/...
  --timeout-seconds N         Prime foreground wait timeout. Default: 600
  --interval-seconds N        Prime foreground poll interval. Default: 2
  --watch-seconds N           pass through to the visual gate
  --playback-mode MODE        unknown | streaming | downloaded | new-download
  --title-class CLASS         unknown | hd-capable | sd-only
  --no-restore-root           pass through for nonroot-visual
  --allow-wifi-root-toggle    pass through for nonroot-visual
  --allow-adb-root-invalid-capture
                              pass through for preserve-visible only

Scenarios:
  plan
    Write the source-GKI Prime protected-playback plan and human result
    template only. No ADB/device operation is performed.

  template
    Write only the human result template. No ADB/device operation is performed.

  nonroot-visual
    Start a fresh confirmation session. Delegates to
    tb321fu_prime_nonroot_visual_session.sh, which runs adb unroot, waits for
    the tester to bring Prime Video foreground, runs the read-only visual gate,
    and restores adb root by default.

  preserve-visible
    Preserve an already-visible Prime failure without toggling root. Delegates
    to tb321fu_wait_prime_foreground_visual_gate.sh. By default that lower-level
    wrapper refuses an adb-root-enabled capture because root invalidates Prime
    protected-playback evidence.

This wrapper does not launch or stop Prime Video, clear app data, set display
properties, reboot, build, flash, wipe, or modify userdata/metadata. It only
coordinates the already-scoped Prime visual gates and records the source-GKI
post-promotion evidence contract.
USAGE
}

serial="HA2C5K1V"
scenario="plan"
artifact_dir="/mnt/ssd2/tb321fu_image_backups/prime_post_source_gki_playback_$(date +%Y%m%d_%H%M%S)"
timeout_seconds="600"
interval_seconds="2"
watch_seconds=""
playback_mode="unknown"
title_class="unknown"
restore_root="1"
allow_wifi_root_toggle="0"
allow_adb_root_invalid_capture="0"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --scenario)
      scenario="${2:?missing value for --scenario}"
      shift 2
      ;;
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
    --playback-mode)
      playback_mode="${2:?missing value for --playback-mode}"
      shift 2
      ;;
    --title-class)
      title_class="${2:?missing value for --title-class}"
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
    --allow-adb-root-invalid-capture)
      allow_adb_root_invalid_capture="1"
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

case "${scenario}" in
  plan|template|nonroot-visual|preserve-visible)
    ;;
  *)
    echo "unknown scenario: ${scenario}" >&2
    usage >&2
    exit 2
    ;;
esac

case "${playback_mode}" in
  unknown|streaming|downloaded|new-download)
    ;;
  *)
    echo "unknown playback mode: ${playback_mode}" >&2
    exit 2
    ;;
esac

case "${title_class}" in
  unknown|hd-capable|sd-only)
    ;;
  *)
    echo "unknown title class: ${title_class}" >&2
    exit 2
    ;;
esac

mkdir -p "${artifact_dir}"

write_context() {
  cat >"${artifact_dir}/session_context.txt" <<EOF
artifact_dir=${artifact_dir}
serial=${serial}
scenario=${scenario}
source_gki_baseline=M8.601
prime_blocker_runbook=device/lenovo/kirby/documents/20260713_m8.592_prime_video_protected_playback_blocked_runbook.md
playback_mode=${playback_mode}
title_class=${title_class}
timeout_seconds=${timeout_seconds}
interval_seconds=${interval_seconds}
watch_seconds=${watch_seconds:-0}
restore_root=${restore_root}
allow_wifi_root_toggle=${allow_wifi_root_toggle}
allow_adb_root_invalid_capture=${allow_adb_root_invalid_capture}
start_time=$(date -Is)
EOF
}

write_plan() {
  cat >"${artifact_dir}/prime_post_source_gki_plan.md" <<'EOF'
# Prime Video protected playback post-source-GKI evidence plan

## Baseline

The source-GKI kernel baseline was promoted after M8.600/M8.601. Prime Video
protected playback remains a blocked feature item and is not proven by source-
GKI promotion, DRM Info success, download-size labels, or audio-only playback.

## Evidence contract

A positive Prime protected-playback result requires:

- adb root disabled for the confirmation window.
- Prime Video restarted after any debug-state change.
- Prime Video foreground playback, not Launcher or another Amazon app.
- at least one HD-capable streaming title with visible video and audio.
- at least one downloaded protected title with visible video and audio.
- no black frame, static/noise frame, abnormal heat, hang, or reboot in the
  observed playback window.
- immediate return/back navigation after visible playback does not produce a
  black frame, static/noise frame, display corruption, abnormal heat, hang, or
  reboot.
- runtime collector evidence records M8.935/M8.940
  runtime_preflight_status=pass, Prime foreground, human playback diagnostic
  candidate, and a positive protected-layer signal count.
- artifact records playback mode, title class, adb root state, visible result,
  audio result, playback quality, exit/navigation result, downloaded-title
  quality setting/size when applicable, runtime evidence fields, and human
  notes.

## Correct scenario choice

Use `nonroot-visual` when starting a fresh reproduction and adb root may be
toggled before Prime playback starts.

Use `preserve-visible` only when the failing Prime screen is already visible and
must not be disturbed. This path does not toggle root. If adb root is enabled,
the lower-level gate refuses the capture unless the invalid-capture override is
explicitly passed.

Do not clear Prime data, clear all GMS data, change display properties, broaden
DRM/vendor blobs, or reboot before preserving the current foreground playback
state.

## Closure packet transfer

Run and fill two separate artifacts before final closure:

```text
streaming path:
  --playback-mode streaming --title-class hd-capable
  copy/fill human_playback_result.env into <closure_packet>/prime_streaming/

downloaded path:
  --playback-mode downloaded
  or --playback-mode new-download
  copy/fill human_playback_result.env into <closure_packet>/prime_downloaded/
```

Do not use one passing path to close the other. Final closure requires both
HD-capable streaming and downloaded/new-download protected playback to show
visible video and audio under non-root adb with no black frame, static/noise,
abnormal heat, hang, or reboot during playback or the immediate exit/navigation
transition. The final audit consumes the canonical field names
`playback_quality_observed`, `download_quality_setting_observed`, and
`download_size_observed`; it also requires the runtime evidence fields from the
M8.935/M8.940 collector. Keep them non-empty and non-pending for the relevant
path.
EOF
}

write_human_template() {
  cat >"${artifact_dir}/human_playback_result.env" <<EOF
# Fill this in after the Prime playback window.
# This file can be copied into the final closure packet's prime_streaming/ or
# prime_downloaded/ directory after the human observation is complete.

source_gki_baseline=M8.601
playback_mode=${playback_mode}
title_class=${title_class}
adb_root_state_at_playback=unknown
prime_restarted_after_debug_state_change=unknown
prime_foreground_playback=unknown
video_visible=unknown
audio_present=unknown
playback_quality_observed=
black_screen_seen=unknown
noise_or_static_seen=unknown
hang_or_reboot_seen=unknown
abnormal_heat_seen=unknown
exit_navigation_tested=unknown
exit_navigation_method_observed=
exit_navigation_result_observed=
exit_navigation_black_screen_seen=unknown
exit_navigation_noise_or_static_seen=unknown
exit_navigation_display_corruption_seen=unknown
exit_navigation_hang_or_reboot_seen=unknown
exit_navigation_abnormal_heat_seen=unknown
runtime_evidence_artifact_observed=
runtime_preflight_status_observed=
runtime_foreground_status_observed=
runtime_evidence_use_observed=
runtime_collector_classification_observed=
runtime_protected_layer_signal_count_observed=
download_quality_setting_observed=
download_quality_label=
download_size_observed=
title_or_content_class_notes=
human_notes=

# Valid short answers for unknown fields: yes, no, unknown, not_applicable.
# Keep exact observations. Do not convert audio-only playback into success.
EOF
  cp "${artifact_dir}/human_playback_result.env" "${artifact_dir}/human_playback_result_template.txt"
}

extract_nested_classification() {
  local found=""
  while IFS= read -r file; do
    found="$(sed -n 's/^interpretation=//p; s/^classification=//p' "${file}" 2>/dev/null | tail -n 1 || true)"
    if [[ -n "${found}" ]]; then
      printf '%s\n' "${found}"
    fi
  done < <(
    find "${artifact_dir}" -maxdepth 5 -type f \
      \( -name 'prime_visual_interpretation.txt' -o -name 'prime_visual_gate_summary.txt' -o -name 'summary.txt' \) \
      2>/dev/null | sort
  )
}

write_wrapper_summary() {
  local rc="$1"
  local nested_classification
  nested_classification="$(extract_nested_classification | tail -n 1 || true)"
  {
    printf 'artifact_dir=%s\n' "${artifact_dir}"
    printf 'serial=%s\n' "${serial}"
    printf 'scenario=%s\n' "${scenario}"
    printf 'source_gki_baseline=M8.601\n'
    printf 'playback_mode=%s\n' "${playback_mode}"
    printf 'title_class=%s\n' "${title_class}"
    printf 'delegate_rc=%s\n' "${rc}"
    printf 'nested_classification=%s\n' "${nested_classification:-unknown}"
    case "${nested_classification}" in
      prime_visual_positive*|prime_protected_playback_positive*)
        printf 'classification=prime_post_source_gki_positive_candidate_needs_human_template\n'
        ;;
      prime_wait_refused_adb_root_enabled|prime_invalid_adb_root_enabled)
        printf 'classification=prime_post_source_gki_invalid_adb_root_enabled\n'
        ;;
      prime_nonroot_visual_timeout_no_foreground)
        printf 'classification=prime_post_source_gki_timeout_no_foreground\n'
        ;;
      "")
        printf 'classification=prime_post_source_gki_delegate_no_classification\n'
        ;;
      *)
        printf 'classification=prime_post_source_gki_delegate_%s\n' "${nested_classification}"
        ;;
    esac
    printf 'human_result_template=%s\n' "${artifact_dir}/human_playback_result_template.txt"
    printf 'human_result_env=%s\n' "${artifact_dir}/human_playback_result.env"
    printf 'end_time=%s\n' "$(date -Is)"
  } >"${artifact_dir}/prime_post_source_gki_summary.txt"
  cat "${artifact_dir}/prime_post_source_gki_summary.txt"
}

write_context

case "${scenario}" in
  plan)
    write_plan
    write_human_template
    {
      printf 'artifact_dir=%s\n' "${artifact_dir}"
      printf 'classification=prime_post_source_gki_plan_written\n'
      printf 'plan=%s\n' "${artifact_dir}/prime_post_source_gki_plan.md"
      printf 'human_result_template=%s\n' "${artifact_dir}/human_playback_result_template.txt"
      printf 'human_result_env=%s\n' "${artifact_dir}/human_playback_result.env"
    } | tee "${artifact_dir}/prime_post_source_gki_summary.txt"
    ;;
  template)
    write_human_template
    {
      printf 'artifact_dir=%s\n' "${artifact_dir}"
      printf 'classification=prime_post_source_gki_template_written\n'
      printf 'human_result_template=%s\n' "${artifact_dir}/human_playback_result_template.txt"
      printf 'human_result_env=%s\n' "${artifact_dir}/human_playback_result.env"
    } | tee "${artifact_dir}/prime_post_source_gki_summary.txt"
    ;;
  nonroot-visual)
    write_plan
    write_human_template
    delegate_args=(
      "${script_dir}/tb321fu_prime_nonroot_visual_session.sh"
      --serial "${serial}"
      --artifact-dir "${artifact_dir}/nonroot_visual_session"
      --timeout-seconds "${timeout_seconds}"
      --interval-seconds "${interval_seconds}"
    )
    if [[ -n "${watch_seconds}" ]]; then
      delegate_args+=(--watch-seconds "${watch_seconds}")
    fi
    if [[ "${restore_root}" != "1" ]]; then
      delegate_args+=(--no-restore-root)
    fi
    if [[ "${allow_wifi_root_toggle}" = "1" ]]; then
      delegate_args+=(--allow-wifi-root-toggle)
    fi
    set +e
    "${delegate_args[@]}" >"${artifact_dir}/delegate_stdout.txt" \
      2>"${artifact_dir}/delegate_stderr.txt"
    delegate_rc="$?"
    set -e
    write_wrapper_summary "${delegate_rc}"
    exit "${delegate_rc}"
    ;;
  preserve-visible)
    write_plan
    write_human_template
    delegate_args=(
      "${script_dir}/tb321fu_wait_prime_foreground_visual_gate.sh"
      --serial "${serial}"
      --artifact-dir "${artifact_dir}/preserve_visible_visual_gate"
      --timeout-seconds "${timeout_seconds}"
      --interval-seconds "${interval_seconds}"
    )
    if [[ -n "${watch_seconds}" ]]; then
      delegate_args+=(--watch-seconds "${watch_seconds}")
    fi
    if [[ "${allow_adb_root_invalid_capture}" = "1" ]]; then
      delegate_args+=(--allow-adb-root-invalid-capture)
    fi
    set +e
    "${delegate_args[@]}" >"${artifact_dir}/delegate_stdout.txt" \
      2>"${artifact_dir}/delegate_stderr.txt"
    delegate_rc="$?"
    set -e
    write_wrapper_summary "${delegate_rc}"
    exit "${delegate_rc}"
    ;;
esac
