#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_apply_runtime_fields_to_human_env.sh --human-env FILE [runtime source] [options]

Runtime source, choose one:
  --runtime-artifact DIR   Supported Prime watch/collector artifact directory.
  --runtime-summary FILE   Supported Prime collector summary.env.
  --runtime-fields FILE    Already extracted runtime_*_observed env file.

Options:
  --output FILE            Write merged env to FILE. Default: stdout.
  --in-place               Replace --human-env after a successful merge.
  --overwrite              Allow replacing an existing --output file.
  --allow-diagnostic       Allow non-pass runtime fields from the extractor.
  -h, --help               Show this help.

Merge Prime runtime evidence fields into a Prime
human_playback_result.env file while preserving the other human-observed fields.
Default runtime extraction refuses non-foreground, no-protected-layer, root, or
runtime-mismatch artifacts. Legacy M8.935 and strict M8.973 M8.952-watcher
summaries, M8.985 secure-exit summaries, and M9.010/M9.042/M9.053/M9.088 exact reproducer summaries
are supported without changing their actual collector classification.
USAGE
}

human_env=""
runtime_artifact=""
runtime_summary=""
runtime_fields=""
output_file=""
in_place=0
overwrite=0
allow_diagnostic=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --human-env)
      human_env="${2:?missing value for --human-env}"
      shift 2
      ;;
    --runtime-artifact)
      runtime_artifact="${2:?missing value for --runtime-artifact}"
      shift 2
      ;;
    --runtime-summary)
      runtime_summary="${2:?missing value for --runtime-summary}"
      shift 2
      ;;
    --runtime-fields)
      runtime_fields="${2:?missing value for --runtime-fields}"
      shift 2
      ;;
    --output)
      output_file="${2:?missing value for --output}"
      shift 2
      ;;
    --in-place)
      in_place=1
      shift
      ;;
    --overwrite)
      overwrite=1
      shift
      ;;
    --allow-diagnostic)
      allow_diagnostic=1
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

if [[ -z "${human_env}" ]]; then
  echo "--human-env is required" >&2
  usage >&2
  exit 2
fi

if [[ ! -f "${human_env}" ]]; then
  echo "human env file missing: ${human_env}" >&2
  exit 2
fi

source_count=0
[[ -n "${runtime_artifact}" ]] && source_count=$((source_count + 1))
[[ -n "${runtime_summary}" ]] && source_count=$((source_count + 1))
[[ -n "${runtime_fields}" ]] && source_count=$((source_count + 1))
if [[ "${source_count}" != "1" ]]; then
  echo "choose exactly one runtime source: --runtime-artifact, --runtime-summary, or --runtime-fields" >&2
  exit 2
fi

if [[ "${in_place}" == "1" && -n "${output_file}" ]]; then
  echo "use only one of --output or --in-place" >&2
  exit 2
fi

if [[ "${in_place}" != "1" && -n "${output_file}" && -e "${output_file}" && "${overwrite}" != "1" ]]; then
  echo "output exists; use --overwrite to replace: ${output_file}" >&2
  exit 2
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp_fields=""
tmp_output=""
runtime_source_description=""
runtime_extractor=""
cleanup() {
  [[ -n "${tmp_fields}" && -f "${tmp_fields}" ]] && rm -f "${tmp_fields}"
  [[ -n "${tmp_output}" && -f "${tmp_output}" ]] && rm -f "${tmp_output}"
  return 0
}
trap cleanup EXIT

if [[ -n "${runtime_fields}" ]]; then
  if [[ ! -f "${runtime_fields}" ]]; then
    echo "runtime fields file missing: ${runtime_fields}" >&2
    exit 2
  fi
  runtime_source_description="runtime_fields:${runtime_fields}"
else
  tmp_fields="$(mktemp)"
  extractor_args=()
  if [[ -n "${runtime_artifact}" ]]; then
    extractor_args+=(--artifact "${runtime_artifact}")
    runtime_source_description="runtime_artifact:${runtime_artifact}"
  else
    extractor_args+=(--summary "${runtime_summary}")
    runtime_source_description="runtime_summary:${runtime_summary}"
  fi
  if [[ "${allow_diagnostic}" == "1" ]]; then
    extractor_args+=(--allow-diagnostic)
  fi

  summary_probe=""
  if [[ -n "${runtime_summary}" ]]; then
    summary_probe="${runtime_summary}"
  elif [[ -f "${runtime_artifact}" ]]; then
    summary_probe="${runtime_artifact}"
  elif [[ -f "${runtime_artifact}/summary.env" ]]; then
    summary_probe="${runtime_artifact}/summary.env"
  elif [[ -f "${runtime_artifact}/m8935_posttest_collect/summary.env" ]]; then
    summary_probe="${runtime_artifact}/m8935_posttest_collect/summary.env"
  fi

  runtime_classification_probe=""
  if [[ -n "${summary_probe}" && -f "${summary_probe}" ]]; then
    runtime_classification_probe="$(sed -n 's/^classification=//p' "${summary_probe}" | tail -n 1)"
  fi

  case "${runtime_classification_probe}" in
    prime_m8952_crash_watch_*)
      runtime_extractor="tb321fu_prime_m8952_runtime_fields_from_summary.sh"
      ;;
    *)
      runtime_extractor="tb321fu_prime_m8935_runtime_fields_from_summary.sh"
      ;;
  esac

  "${script_dir}/${runtime_extractor}" \
    "${extractor_args[@]}" \
    --output "${tmp_fields}" >/dev/null
  runtime_fields="${tmp_fields}"
fi

required_keys=(
  runtime_evidence_artifact_observed
  runtime_preflight_status_observed
  runtime_foreground_status_observed
  runtime_evidence_use_observed
  runtime_collector_classification_observed
  runtime_protected_layer_signal_count_observed
)

runtime_classification="$(sed -n 's/^runtime_collector_classification_observed=//p' "${runtime_fields}" | tail -n 1)"
if [[ "${runtime_classification}" == "prime_m8952_crash_watch_player_exit_live_collect" ]]; then
  runtime_expected="$(sed -n 's/^runtime_expected_runtime_observed=//p' "${runtime_fields}" | tail -n 1)"
  if [[ "${runtime_expected}" == "m9240" ]]; then
    echo "M9.240 runtime fields are diagnostic-only after the human-visible-video negative result; refusing to apply to Prime closure human env" >&2
    exit 2
  fi
  required_keys+=(
    runtime_expected_runtime_observed
    runtime_foreground_derivation_observed
    runtime_closure_acceptance_basis_observed
    runtime_adb_root_observed
    runtime_player_first_seen_time_observed
    runtime_player_last_seen_time_observed
    runtime_during_player_collected_observed
    runtime_exit_detected_time_observed
    runtime_video_layer_trace_signal_count_observed
    runtime_commit_before_signal_count_observed
    runtime_commit_after_signal_count_observed
    runtime_commit_pairing_observed
    runtime_machine_transition_classification_observed
    runtime_adb_loss_seen_observed
    runtime_boot_id_changed_observed
    runtime_surfaceflinger_pid_changed_observed
    runtime_composer_pid_changed_observed
    runtime_system_server_pid_changed_observed
    runtime_buffer_trace_observed
    runtime_secure_video_exempt_client_fallback_observed
    runtime_secure_video_exempt_signal_count_observed
  )
  if [[ "${runtime_expected}" == "m8985" ||
        "${runtime_expected}" == "m9010" ||
        "${runtime_expected}" == "m9042" ||
        "${runtime_expected}" == "m9053" ||
        "${runtime_expected}" == "m9088" ||
        "${runtime_expected}" == "m9240" ||
        "${runtime_expected}" == "m9245" ]]; then
    required_keys+=(
      runtime_secure_video_exit_target_guard_observed
      runtime_secure_exit_preclear_before_signal_count_observed
      runtime_secure_exit_preclear_after_signal_count_observed
      runtime_secure_exit_preclear_pairing_observed
      runtime_secure_exit_guard_clear_signal_count_observed
      runtime_secure_exit_guard_overrun_signal_count_observed
      runtime_drm_prime_fd_to_handle_failure_count_observed
      runtime_create_fb_id_failure_count_observed
      runtime_dma_buf_map_attachment_failure_count_observed
      runtime_atomic_commit_failure_count_observed
      runtime_secure_decoder_signal_count_observed
      runtime_widevine_l1_signal_count_observed
      runtime_fully_downloaded_signal_count_observed
      runtime_player_surface_signal_count_observed
    )
  fi
  if [[ "${runtime_expected}" == "m9010" || "${runtime_expected}" == "m9042" ||
        "${runtime_expected}" == "m9245" ]]; then
    required_keys+=(
      runtime_streaming_delivery_signal_count_observed
      runtime_poweron_guard_commit_admission_observed
      runtime_poweron_guard_max_suppressed_frames_observed
      runtime_poweron_guard_arm_signal_count_observed
      runtime_poweron_guard_suppress_signal_count_observed
      runtime_poweron_guard_clear_signal_count_observed
      runtime_poweron_guard_target_mismatch_signal_count_observed
      runtime_poweron_guard_target_phase_offset_signal_count_observed
      runtime_poweron_guard_security_mismatch_signal_count_observed
      runtime_poweron_guard_overrun_force_clear_signal_count_observed
      runtime_poweron_guard_completed_wake_count_observed
      runtime_poweron_guard_final_suppressed_frames_csv_observed
      runtime_poweron_guard_max_final_suppressed_frames_observed
      runtime_poweron_guard_clear_reasons_csv_observed
      runtime_poweron_guard_incomplete_arm_count_observed
      runtime_poweron_guard_metrics_derivation_observed
      runtime_authoritative_reboot_or_restart_detected_observed
      runtime_focused_fatal_reset_signal_count_observed
      runtime_exact_reproducer_completed_cycle_count_observed
      runtime_exact_reproducer_forward_seek_count_observed
      runtime_exact_reproducer_backward_seek_count_observed
      runtime_exact_reproducer_sleep_wake_count_observed
      runtime_exact_reproducer_player_focus_after_wake_count_observed
      runtime_exact_reproducer_ordered_operation_count_observed
      runtime_exact_reproducer_seek_position_count_observed
      runtime_exact_reproducer_seek_direction_pattern_count_observed
      runtime_exact_reproducer_forward_seek_label_count_observed
    )
  fi
  if [[ "${runtime_expected}" == "m9053" || "${runtime_expected}" == "m9088" ||
        "${runtime_expected}" == "m9240" || "${runtime_expected}" == "m9245" ]]; then
    required_keys+=(
      runtime_sf_disable_protected_client_target_observed
      runtime_suppress_protected_rgb_gpu_target_observed
      runtime_protected_rgb_gpu_target_suppression_signal_count_observed
    )
  fi
  if [[ "${runtime_expected}" == "m9245" ]]; then
    required_keys+=(
      runtime_prepare_trace_observed
      runtime_service_sf_present_timestamp_observed
      runtime_tb321fu_present_fence_unreliable_observed
      runtime_secure_video_gpu_only_sde_fallback_observed
      runtime_secure_video_rgb_hole_punch_hint_observed
      runtime_gpu_only_fallback_signal_count_observed
      runtime_resource_prepare_error14_count_observed
      runtime_invalid_present_fence_count_observed
      runtime_bad_display_signal_count_observed
    )
  fi
  if [[ "${runtime_expected}" == "m9240" ]]; then
    required_keys+=(
      runtime_prepare_trace_observed
      runtime_secure_video_gpu_only_sde_fallback_observed
      runtime_gpu_only_fallback_signal_count_observed
      runtime_resource_prepare_error14_count_observed
      runtime_resource_prepare_error0_hw1_count_observed
    )
  fi
  if [[ "${runtime_expected}" == "m9088" ]]; then
    required_keys+=(
      runtime_service_sf_present_timestamp_observed
      runtime_tb321fu_present_fence_unreliable_observed
      runtime_invalid_present_fence_count_observed
      runtime_bad_display_signal_count_observed
    )
  fi
  if [[ "${runtime_expected}" == "m9053" || "${runtime_expected}" == "m9088" ||
        "${runtime_expected}" == "m9240" || "${runtime_expected}" == "m9245" ]]; then
    required_keys+=(
      runtime_streaming_delivery_signal_count_observed
      runtime_poweron_guard_commit_admission_observed
      runtime_poweron_guard_max_suppressed_frames_observed
      runtime_poweron_guard_arm_signal_count_observed
      runtime_poweron_guard_suppress_signal_count_observed
      runtime_poweron_guard_clear_signal_count_observed
      runtime_poweron_guard_target_mismatch_signal_count_observed
      runtime_poweron_guard_target_phase_offset_signal_count_observed
      runtime_poweron_guard_security_mismatch_signal_count_observed
      runtime_poweron_guard_overrun_force_clear_signal_count_observed
      runtime_poweron_guard_completed_wake_count_observed
      runtime_poweron_guard_final_suppressed_frames_csv_observed
      runtime_poweron_guard_max_final_suppressed_frames_observed
      runtime_poweron_guard_clear_reasons_csv_observed
      runtime_poweron_guard_incomplete_arm_count_observed
      runtime_poweron_guard_metrics_derivation_observed
      runtime_authoritative_reboot_or_restart_detected_observed
      runtime_focused_fatal_reset_signal_count_observed
      runtime_exact_reproducer_completed_cycle_count_observed
      runtime_exact_reproducer_forward_seek_count_observed
      runtime_exact_reproducer_backward_seek_count_observed
      runtime_exact_reproducer_sleep_wake_count_observed
      runtime_exact_reproducer_player_focus_after_wake_count_observed
      runtime_exact_reproducer_ordered_operation_count_observed
      runtime_exact_reproducer_seek_position_count_observed
      runtime_exact_reproducer_seek_direction_pattern_count_observed
      runtime_exact_reproducer_forward_seek_label_count_observed
    )
  fi
fi

for key in "${required_keys[@]}"; do
  if ! grep -q "^${key}=" "${runtime_fields}"; then
    echo "runtime fields missing key '${key}': ${runtime_fields}" >&2
    exit 2
  fi
done

if ! grep -q '^playback_mode=' "${human_env}"; then
  echo "human env does not look like a Prime playback result: missing playback_mode" >&2
  exit 2
fi

key_order="$(IFS=,; printf '%s' "${required_keys[*]}")"
merge_to() {
  local dest="$1"
  awk -F= -v order="${key_order}" '
    BEGIN {
      n = split(order, ordered, ",")
      for (i = 1; i <= n; i++) {
        runtime_key[ordered[i]] = 1
      }
    }
    NR == FNR {
      if ($0 ~ /^[[:space:]]*#/ || index($0, "=") == 0) {
        next
      }
      key = substr($0, 1, index($0, "=") - 1)
      value = substr($0, index($0, "=") + 1)
      if (key in runtime_key) {
        runtime_value[key] = value
      }
      next
    }
    {
      if ($0 !~ /^[[:space:]]*#/ && index($0, "=") > 0) {
        key = substr($0, 1, index($0, "=") - 1)
        if (key in runtime_key && key in runtime_value) {
          print key "=" runtime_value[key]
          seen[key] = 1
          next
        }
      }
      print
    }
    END {
      for (i = 1; i <= n; i++) {
        key = ordered[i]
        if ((key in runtime_value) && !(key in seen)) {
          print key "=" runtime_value[key]
        }
      }
    }
  ' "${runtime_fields}" "${human_env}" >"${dest}"
}

if [[ "${in_place}" == "1" ]]; then
  tmp_output="$(mktemp)"
  merge_to "${tmp_output}"
  if ! bash -n "${tmp_output}" >/dev/null 2>&1; then
    echo "merged env is not shell-parseable; refusing in-place update" >&2
    exit 2
  fi
  mv "${tmp_output}" "${human_env}"
  tmp_output=""
  cat <<EOF
classification=prime_human_env_runtime_fields_applied
mode=in_place
human_env=${human_env}
runtime_fields=${runtime_fields}
runtime_source=${runtime_source_description}
runtime_extractor=${runtime_extractor:-pre_extracted_fields}
device_operation=none
EOF
elif [[ -n "${output_file}" ]]; then
  merge_to "${output_file}"
  cat <<EOF
classification=prime_human_env_runtime_fields_applied
mode=output
human_env=${human_env}
output=${output_file}
runtime_fields=${runtime_fields}
runtime_source=${runtime_source_description}
runtime_extractor=${runtime_extractor:-pre_extracted_fields}
device_operation=none
EOF
else
  tmp_output="$(mktemp)"
  merge_to "${tmp_output}"
  cat "${tmp_output}"
fi
