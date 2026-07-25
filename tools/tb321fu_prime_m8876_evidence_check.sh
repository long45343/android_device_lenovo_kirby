#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_prime_m8903_evidence_check.sh [options]

Options:
  --streaming FILE    Prime streaming human_playback_result.env.
  --downloaded FILE   Prime downloaded/new-download human_playback_result.env.
  -h, --help          Show this help.

Default files are the clean M8.861 closure-packet Prime evidence templates.

This checker validates pass-ready Prime evidence values for the current
post-source-GKI human retest gate. Runtime collector fields from either the
legacy M8.935/M8.940 path or the strict M8.973 paired watcher are required so a
human result cannot be accepted without matching non-root foreground protected
playback evidence. The M8.985 secure-exit target-guard contract is also
supported, as is the M9.010/M9.042/M9.053/M9.088 exact seek/sleep/wake
contract with bounded PowerOn commit admission and authoritative machine
continuity. M9.240 runtime fields are diagnostic-only after the
human-visible-video negative result and are rejected for closure. M9.245
protected-client-target rebaseline runtime fields are supported after the
human-visible-video restored result.
USAGE
}

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501"
streaming_file="${packet_dir}/prime_streaming/human_playback_result.env"
downloaded_file="${packet_dir}/prime_downloaded/human_playback_result.env"

while (($#)); do
  case "$1" in
    --streaming)
      streaming_file="${2:?missing --streaming value}"
      shift 2
      ;;
    --downloaded)
      downloaded_file="${2:?missing --downloaded value}"
      shift 2
      ;;
    -h|--help)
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

get_value() {
  local file="$1"
  local key="$2"
  awk -F= -v key="${key}" '
    $0 ~ /^[[:space:]]*#/ { next }
    $1 == key {
      sub(/^[^=]*=/, "")
      print
      found=1
      exit
    }
    END {
      if (!found) {
        exit 1
      }
    }
  ' "${file}" 2>/dev/null || true
}

is_yes() {
  case "$1" in
    yes|pass) return 0 ;;
    *) return 1 ;;
  esac
}

is_no() {
  case "$1" in
    no) return 0 ;;
    *) return 1 ;;
  esac
}

is_observed() {
  case "$1" in
    ""|pending|not_applicable) return 1 ;;
    *) return 0 ;;
  esac
}

is_positive_integer() {
  [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

fail_count=0
pending_count=0

record_fail() {
  local section="$1"
  local key="$2"
  local value="$3"
  local expected="$4"
  fail_count=$((fail_count + 1))
  printf 'FAIL\t%s\t%s\tvalue=%s\texpected=%s\n' "${section}" "${key}" "${value}" "${expected}"
}

record_pending() {
  local section="$1"
  local key="$2"
  pending_count=$((pending_count + 1))
  printf 'PENDING\t%s\t%s\n' "${section}" "${key}"
}

require_value() {
  local section="$1"
  local file="$2"
  local key="$3"
  local expected="$4"
  local value
  value="$(get_value "${file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${section}" "${key}"
    return
  fi
  if [[ "${value}" != "${expected}" ]]; then
    record_fail "${section}" "${key}" "${value}" "${expected}"
  fi
}

require_yes() {
  local section="$1"
  local file="$2"
  local key="$3"
  local value
  value="$(get_value "${file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${section}" "${key}"
    return
  fi
  if ! is_yes "${value}"; then
    record_fail "${section}" "${key}" "${value}" "yes_or_pass"
  fi
}

require_no() {
  local section="$1"
  local file="$2"
  local key="$3"
  local value
  value="$(get_value "${file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${section}" "${key}"
    return
  fi
  if ! is_no "${value}"; then
    record_fail "${section}" "${key}" "${value}" "no"
  fi
}

require_observed() {
  local section="$1"
  local file="$2"
  local key="$3"
  local value
  value="$(get_value "${file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${section}" "${key}"
    return
  fi
  if ! is_observed "${value}"; then
    record_fail "${section}" "${key}" "${value}" "observed_non_empty_value"
  fi
}

require_positive_integer() {
  local section="$1"
  local file="$2"
  local key="$3"
  local value
  value="$(get_value "${file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${section}" "${key}"
    return
  fi
  if ! is_positive_integer "${value}"; then
    record_fail "${section}" "${key}" "${value}" "positive_integer"
  fi
}

require_nonnegative_integer() {
  local section="$1"
  local file="$2"
  local key="$3"
  local value
  value="$(get_value "${file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${section}" "${key}"
    return
  fi
  if ! [[ "${value}" =~ ^[0-9]+$ ]]; then
    record_fail "${section}" "${key}" "${value}" "nonnegative_integer"
  fi
}

require_integer_range() {
  local section="$1"
  local file="$2"
  local key="$3"
  local minimum="$4"
  local maximum="$5"
  local value
  value="$(get_value "${file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${section}" "${key}"
    return
  fi
  if ! [[ "${value}" =~ ^[0-9]+$ ]] ||
     ((value < minimum || value > maximum)); then
    record_fail "${section}" "${key}" "${value}" "integer_${minimum}_through_${maximum}"
  fi
}

require_two_csv_integers_range() {
  local section="$1"
  local file="$2"
  local key="$3"
  local minimum="$4"
  local maximum="$5"
  local value item
  local items=()
  value="$(get_value "${file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${section}" "${key}"
    return
  fi
  IFS=, read -r -a items <<<"${value}"
  if [[ "${#items[@]}" != "2" ]]; then
    record_fail "${section}" "${key}" "${value}" "two_csv_integers_${minimum}_through_${maximum}"
    return
  fi
  for item in "${items[@]}"; do
    if ! [[ "${item}" =~ ^[0-9]+$ ]] ||
       ((item < minimum || item > maximum)); then
      record_fail "${section}" "${key}" "${value}" "two_csv_integers_${minimum}_through_${maximum}"
      return
    fi
  done
}

require_two_guard_clear_reasons() {
  local section="$1"
  local file="$2"
  local key="$3"
  local value reason
  local reasons=()
  value="$(get_value "${file}" "${key}")"
  if [[ -z "${value}" || "${value}" == "pending" ]]; then
    record_pending "${section}" "${key}"
    return
  fi
  IFS=, read -r -a reasons <<<"${value}"
  if [[ "${#reasons[@]}" != "2" ]]; then
    record_fail "${section}" "${key}" "${value}" "two_supported_guard_clear_reasons"
    return
  fi
  for reason in "${reasons[@]}"; do
    case "${reason}" in
      consistent_fresh_protected_pipeline|unprotected_target) ;;
      *)
        record_fail "${section}" "${key}" "${value}" "two_supported_guard_clear_reasons"
        return
        ;;
    esac
  done
}

require_matching_positive_integers() {
  local section="$1"
  local file="$2"
  local left_key="$3"
  local right_key="$4"
  local left right
  left="$(get_value "${file}" "${left_key}")"
  right="$(get_value "${file}" "${right_key}")"
  if ! is_positive_integer "${left}" || ! is_positive_integer "${right}" ||
     [[ "${left}" != "${right}" ]]; then
    record_fail "${section}" "${left_key}_to_${right_key}" \
      "${left:-missing}_to_${right:-missing}" "matching_positive_integers"
  fi
}

check_runtime_evidence_contract() {
  local section="$1"
  local file="$2"
  local classification

  require_observed "${section}" "${file}" "runtime_evidence_artifact_observed"
  require_value "${section}" "${file}" "runtime_preflight_status_observed" "pass"
  require_value "${section}" "${file}" "runtime_foreground_status_observed" "prime_foreground"

  classification="$(get_value "${file}" "runtime_collector_classification_observed")"
  case "${classification}" in
    prime_m8935_posttest_collect_prime_foreground_protected_layer_signal_present)
      require_positive_integer "${section}" "${file}" \
        "runtime_protected_layer_signal_count_observed"
      require_value "${section}" "${file}" "runtime_evidence_use_observed" \
        "human_playback_diagnostic_candidate"
      ;;
    prime_m8952_crash_watch_player_exit_live_collect)
      local expected_runtime
      expected_runtime="$(get_value "${file}" "runtime_expected_runtime_observed")"
      if [[ "${expected_runtime}" == "m9240" ]]; then
        record_fail "${section}" "runtime_expected_runtime_observed" \
          "${expected_runtime}" "diagnostic_only_after_human_video_negative_M9.242"
        return
      fi
      require_value "${section}" "${file}" "runtime_evidence_use_observed" \
        "diagnostic_crash_rootcause_only"
      require_value "${section}" "${file}" "runtime_foreground_derivation_observed" \
        "m8952_player_seen_during_player_and_clean_exit"
      require_value "${section}" "${file}" "runtime_adb_root_observed" "disabled"
      require_observed "${section}" "${file}" "runtime_player_first_seen_time_observed"
      require_observed "${section}" "${file}" "runtime_player_last_seen_time_observed"
      require_value "${section}" "${file}" "runtime_during_player_collected_observed" "1"
      require_observed "${section}" "${file}" "runtime_exit_detected_time_observed"
      if [[ "${expected_runtime}" == "m9010" || "${expected_runtime}" == "m9042" ||
            "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
            "${expected_runtime}" == "m9240" || "${expected_runtime}" == "m9245" ]]; then
        require_value "${section}" "${file}" "runtime_machine_transition_classification_observed" \
          "display_power_transition_without_detected_restart"
      else
        require_value "${section}" "${file}" "runtime_machine_transition_classification_observed" \
          "no_reboot_restart_or_display_poweroff_signal"
      fi
      require_value "${section}" "${file}" "runtime_adb_loss_seen_observed" "0"
      require_value "${section}" "${file}" "runtime_boot_id_changed_observed" "0"
      require_value "${section}" "${file}" "runtime_surfaceflinger_pid_changed_observed" "0"
      require_value "${section}" "${file}" "runtime_composer_pid_changed_observed" "0"
      require_value "${section}" "${file}" "runtime_system_server_pid_changed_observed" "0"
      case "${expected_runtime}" in
        m8973)
          require_value "${section}" "${file}" \
            "runtime_closure_acceptance_basis_observed" \
            "m8973_paired_watch_invariants"
          require_positive_integer "${section}" "${file}" \
            "runtime_protected_layer_signal_count_observed"
          require_positive_integer "${section}" "${file}" \
            "runtime_video_layer_trace_signal_count_observed"
          require_positive_integer "${section}" "${file}" \
            "runtime_commit_before_signal_count_observed"
          require_positive_integer "${section}" "${file}" \
            "runtime_commit_after_signal_count_observed"
          require_matching_positive_integers "${section}" "${file}" \
            "runtime_commit_before_signal_count_observed" \
            "runtime_commit_after_signal_count_observed"
          require_value "${section}" "${file}" \
            "runtime_commit_pairing_observed" "matched_positive"
          require_value "${section}" "${file}" "runtime_buffer_trace_observed" "1"
          require_value "${section}" "${file}" \
            "runtime_secure_video_exempt_client_fallback_observed" "1"
          require_nonnegative_integer "${section}" "${file}" \
            "runtime_secure_video_exempt_signal_count_observed"
          ;;
        m8985)
          require_value "${section}" "${file}" \
            "runtime_closure_acceptance_basis_observed" \
            "m8985_secure_exit_guard_invariants"
          require_value "${section}" "${file}" \
            "runtime_protected_layer_signal_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_video_layer_trace_signal_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_commit_before_signal_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_commit_after_signal_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_commit_pairing_observed" "diagnostic_not_matched"
          require_value "${section}" "${file}" "runtime_buffer_trace_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_secure_video_exempt_client_fallback_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_secure_video_exempt_signal_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_secure_video_exit_target_guard_observed" "1"
          require_positive_integer "${section}" "${file}" \
            "runtime_secure_exit_preclear_before_signal_count_observed"
          require_positive_integer "${section}" "${file}" \
            "runtime_secure_exit_preclear_after_signal_count_observed"
          require_matching_positive_integers "${section}" "${file}" \
            "runtime_secure_exit_preclear_before_signal_count_observed" \
            "runtime_secure_exit_preclear_after_signal_count_observed"
          require_value "${section}" "${file}" \
            "runtime_secure_exit_preclear_pairing_observed" "matched_positive"
          require_positive_integer "${section}" "${file}" \
            "runtime_secure_exit_guard_clear_signal_count_observed"
          require_value "${section}" "${file}" \
            "runtime_secure_exit_guard_overrun_signal_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_drm_prime_fd_to_handle_failure_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_create_fb_id_failure_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_dma_buf_map_attachment_failure_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_atomic_commit_failure_count_observed" "0"
          require_positive_integer "${section}" "${file}" \
            "runtime_secure_decoder_signal_count_observed"
          require_positive_integer "${section}" "${file}" \
            "runtime_widevine_l1_signal_count_observed"
          require_positive_integer "${section}" "${file}" \
            "runtime_player_surface_signal_count_observed"
          case "${section}" in
            prime_downloaded)
              require_positive_integer "${section}" "${file}" \
                "runtime_fully_downloaded_signal_count_observed"
              ;;
            prime_streaming)
              require_value "${section}" "${file}" \
                "runtime_fully_downloaded_signal_count_observed" "0"
              ;;
            *)
              require_nonnegative_integer "${section}" "${file}" \
                "runtime_fully_downloaded_signal_count_observed"
              ;;
          esac
          ;;
        m9010|m9042|m9053|m9088|m9240|m9245)
          if [[ "${expected_runtime}" == "m9088" ]]; then
            require_value "${section}" "${file}" \
              "runtime_closure_acceptance_basis_observed" \
              "m9088_present_fence_disabled_protected_rgb_gpu_target_suppression_poweron_exact_x2_invariants"
          elif [[ "${expected_runtime}" == "m9240" ]]; then
            require_value "${section}" "${file}" \
              "runtime_closure_acceptance_basis_observed" \
              "m9240_gpu_only_secure_video_default_poweron_exact_x2_bounded_overrun_invariants"
          elif [[ "${expected_runtime}" == "m9245" ]]; then
            require_value "${section}" "${file}" \
              "runtime_closure_acceptance_basis_observed" \
              "m9245_protected_client_target_rebaseline_poweron_exact_x2_invariants"
          elif [[ "${expected_runtime}" == "m9053" ]]; then
            require_value "${section}" "${file}" \
              "runtime_closure_acceptance_basis_observed" \
              "m9053_protected_rgb_gpu_target_suppression_poweron_exact_x2_invariants"
          elif [[ "${expected_runtime}" == "m9042" ]]; then
            require_value "${section}" "${file}" \
              "runtime_closure_acceptance_basis_observed" \
              "m9042_poweron_commit_admission_secure_video_exempt_client_fallback_exact_x2_invariants"
          else
            require_value "${section}" "${file}" \
              "runtime_closure_acceptance_basis_observed" \
              "m9010_poweron_commit_admission_exact_x2_invariants"
          fi
          if [[ "${expected_runtime}" == "m9240" ]]; then
            require_positive_integer "${section}" "${file}" \
              "runtime_protected_layer_signal_count_observed"
          else
            require_value "${section}" "${file}" \
              "runtime_protected_layer_signal_count_observed" "0"
          fi
          require_value "${section}" "${file}" \
            "runtime_video_layer_trace_signal_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_commit_before_signal_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_commit_after_signal_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_commit_pairing_observed" "diagnostic_not_matched"
          require_value "${section}" "${file}" "runtime_buffer_trace_observed" "0"
          if [[ "${expected_runtime}" == "m9042" || "${expected_runtime}" == "m9053" ||
                "${expected_runtime}" == "m9088" || "${expected_runtime}" == "m9240" ||
                "${expected_runtime}" == "m9245" ]]; then
            require_value "${section}" "${file}" \
              "runtime_secure_video_exempt_client_fallback_observed" "1"
            require_nonnegative_integer "${section}" "${file}" \
              "runtime_secure_video_exempt_signal_count_observed"
          else
            require_value "${section}" "${file}" \
              "runtime_secure_video_exempt_client_fallback_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_secure_video_exempt_signal_count_observed" "0"
          fi
          if [[ "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
                "${expected_runtime}" == "m9240" ]]; then
            require_value "${section}" "${file}" \
              "runtime_sf_disable_protected_client_target_observed" "1"
            require_value "${section}" "${file}" \
              "runtime_suppress_protected_rgb_gpu_target_observed" "1"
          fi
          if [[ "${expected_runtime}" == "m9245" ]]; then
            require_value "${section}" "${file}" \
              "runtime_sf_disable_protected_client_target_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_suppress_protected_rgb_gpu_target_observed" "0"
          fi
          if [[ "${expected_runtime}" == "m9053" ]]; then
            require_positive_integer "${section}" "${file}" \
              "runtime_protected_rgb_gpu_target_suppression_signal_count_observed"
          elif [[ "${expected_runtime}" == "m9088" ]]; then
            require_nonnegative_integer "${section}" "${file}" \
              "runtime_protected_rgb_gpu_target_suppression_signal_count_observed"
          fi
          if [[ "${expected_runtime}" == "m9088" ]]; then
            require_value "${section}" "${file}" \
              "runtime_service_sf_present_timestamp_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_tb321fu_present_fence_unreliable_observed" "1"
            require_value "${section}" "${file}" \
              "runtime_invalid_present_fence_count_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_bad_display_signal_count_observed" "0"
          fi
          if [[ "${expected_runtime}" == "m9245" ]]; then
            require_value "${section}" "${file}" \
              "runtime_service_sf_present_timestamp_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_tb321fu_present_fence_unreliable_observed" "1"
            require_value "${section}" "${file}" \
              "runtime_prepare_trace_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_secure_video_gpu_only_sde_fallback_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_secure_video_rgb_hole_punch_hint_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_gpu_only_fallback_signal_count_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_resource_prepare_error14_count_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_protected_rgb_gpu_target_suppression_signal_count_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_invalid_present_fence_count_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_bad_display_signal_count_observed" "0"
          fi
          if [[ "${expected_runtime}" == "m9240" ]]; then
            require_value "${section}" "${file}" \
              "runtime_service_sf_present_timestamp_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_tb321fu_present_fence_unreliable_observed" "1"
            require_value "${section}" "${file}" \
              "runtime_prepare_trace_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_secure_video_gpu_only_sde_fallback_observed" "1"
            require_positive_integer "${section}" "${file}" \
              "runtime_gpu_only_fallback_signal_count_observed"
            require_value "${section}" "${file}" \
              "runtime_resource_prepare_error14_count_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_protected_rgb_gpu_target_suppression_signal_count_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_invalid_present_fence_count_observed" "0"
            require_value "${section}" "${file}" \
              "runtime_bad_display_signal_count_observed" "0"
          fi
          require_value "${section}" "${file}" \
            "runtime_secure_video_exit_target_guard_observed" "1"
          require_positive_integer "${section}" "${file}" \
            "runtime_secure_exit_preclear_before_signal_count_observed"
          require_positive_integer "${section}" "${file}" \
            "runtime_secure_exit_preclear_after_signal_count_observed"
          require_matching_positive_integers "${section}" "${file}" \
            "runtime_secure_exit_preclear_before_signal_count_observed" \
            "runtime_secure_exit_preclear_after_signal_count_observed"
          require_value "${section}" "${file}" \
            "runtime_secure_exit_preclear_pairing_observed" "matched_positive"
          require_positive_integer "${section}" "${file}" \
            "runtime_secure_exit_guard_clear_signal_count_observed"
          require_value "${section}" "${file}" \
            "runtime_secure_exit_guard_overrun_signal_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_drm_prime_fd_to_handle_failure_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_create_fb_id_failure_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_dma_buf_map_attachment_failure_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_atomic_commit_failure_count_observed" "0"
          require_positive_integer "${section}" "${file}" \
            "runtime_secure_decoder_signal_count_observed"
          require_positive_integer "${section}" "${file}" \
            "runtime_player_surface_signal_count_observed"
          require_value "${section}" "${file}" \
            "runtime_poweron_guard_commit_admission_observed" "1"
          require_value "${section}" "${file}" \
            "runtime_poweron_guard_max_suppressed_frames_observed" "18"
          require_value "${section}" "${file}" \
            "runtime_poweron_guard_arm_signal_count_observed" "2"
          if [[ "${expected_runtime}" == "m9245" ]]; then
            require_value "${section}" "${file}" \
              "runtime_poweron_guard_suppress_signal_count_observed" "0"
          else
            require_positive_integer "${section}" "${file}" \
              "runtime_poweron_guard_suppress_signal_count_observed"
          fi
          require_value "${section}" "${file}" \
            "runtime_poweron_guard_clear_signal_count_observed" "2"
          require_value "${section}" "${file}" \
            "runtime_poweron_guard_target_mismatch_signal_count_observed" "0"
          require_positive_integer "${section}" "${file}" \
            "runtime_poweron_guard_target_phase_offset_signal_count_observed"
          if [[ "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
                "${expected_runtime}" == "m9240" || "${expected_runtime}" == "m9245" ]]; then
            require_integer_range "${section}" "${file}" \
              "runtime_poweron_guard_security_mismatch_signal_count_observed" 0 36
          else
            require_integer_range "${section}" "${file}" \
              "runtime_poweron_guard_security_mismatch_signal_count_observed" 0 2
          fi
          if [[ "${expected_runtime}" == "m9240" ]]; then
            require_value "${section}" "${file}" \
              "runtime_poweron_guard_overrun_force_clear_signal_count_observed" "2"
          else
            require_value "${section}" "${file}" \
              "runtime_poweron_guard_overrun_force_clear_signal_count_observed" "0"
          fi
          require_value "${section}" "${file}" \
            "runtime_poweron_guard_completed_wake_count_observed" "2"
          if [[ "${expected_runtime}" == "m9245" ]]; then
            require_value "${section}" "${file}" \
              "runtime_poweron_guard_final_suppressed_frames_csv_observed" "0,0"
            require_value "${section}" "${file}" \
              "runtime_poweron_guard_max_final_suppressed_frames_observed" "0"
          elif [[ "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
                "${expected_runtime}" == "m9240" ]]; then
            require_two_csv_integers_range "${section}" "${file}" \
              "runtime_poweron_guard_final_suppressed_frames_csv_observed" 1 18
            require_integer_range "${section}" "${file}" \
              "runtime_poweron_guard_max_final_suppressed_frames_observed" 1 18
          else
            require_two_csv_integers_range "${section}" "${file}" \
              "runtime_poweron_guard_final_suppressed_frames_csv_observed" 1 4
            require_integer_range "${section}" "${file}" \
              "runtime_poweron_guard_max_final_suppressed_frames_observed" 1 4
          fi
          if [[ "${expected_runtime}" == "m9240" ]]; then
            require_value "${section}" "${file}" \
              "runtime_poweron_guard_final_suppressed_frames_csv_observed" "18,18"
            require_value "${section}" "${file}" \
              "runtime_poweron_guard_clear_reasons_csv_observed" \
              "guard_overrun_force_clear,guard_overrun_force_clear"
          elif [[ "${expected_runtime}" == "m9245" ]]; then
            require_value "${section}" "${file}" \
              "runtime_poweron_guard_clear_reasons_csv_observed" \
              "unprotected_target,unprotected_target"
          else
            require_two_guard_clear_reasons "${section}" "${file}" \
              "runtime_poweron_guard_clear_reasons_csv_observed"
          fi
          require_value "${section}" "${file}" \
            "runtime_poweron_guard_incomplete_arm_count_observed" "0"
          require_observed "${section}" "${file}" \
            "runtime_poweron_guard_metrics_derivation_observed"
          require_value "${section}" "${file}" \
            "runtime_authoritative_reboot_or_restart_detected_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_focused_fatal_reset_signal_count_observed" "0"
          require_value "${section}" "${file}" \
            "runtime_exact_reproducer_completed_cycle_count_observed" "2"
          require_value "${section}" "${file}" \
            "runtime_exact_reproducer_forward_seek_count_observed" "6"
          require_value "${section}" "${file}" \
            "runtime_exact_reproducer_backward_seek_count_observed" "6"
          require_value "${section}" "${file}" \
            "runtime_exact_reproducer_sleep_wake_count_observed" "2"
          require_value "${section}" "${file}" \
            "runtime_exact_reproducer_player_focus_after_wake_count_observed" "2"
          require_value "${section}" "${file}" \
            "runtime_exact_reproducer_ordered_operation_count_observed" "2"
          if [[ "${expected_runtime}" != "m9240" && "${expected_runtime}" != "m9245" ]]; then
            require_value "${section}" "${file}" \
              "runtime_exact_reproducer_seek_position_count_observed" "12"
            require_value "${section}" "${file}" \
              "runtime_exact_reproducer_seek_direction_pattern_count_observed" "2"
            require_value "${section}" "${file}" \
              "runtime_exact_reproducer_forward_seek_label_count_observed" "6"
          fi
          case "${section}" in
            prime_downloaded)
              require_positive_integer "${section}" "${file}" \
                "runtime_widevine_l1_signal_count_observed"
              require_positive_integer "${section}" "${file}" \
                "runtime_fully_downloaded_signal_count_observed"
              require_value "${section}" "${file}" \
                "runtime_streaming_delivery_signal_count_observed" "0"
              ;;
            prime_streaming)
              require_nonnegative_integer "${section}" "${file}" \
                "runtime_widevine_l1_signal_count_observed"
              require_value "${section}" "${file}" \
                "runtime_fully_downloaded_signal_count_observed" "0"
              require_positive_integer "${section}" "${file}" \
                "runtime_streaming_delivery_signal_count_observed"
              ;;
          esac
          ;;
        ""|pending)
          record_pending "${section}" "runtime_expected_runtime_observed"
          ;;
        *)
          record_fail "${section}" "runtime_expected_runtime_observed" \
            "${expected_runtime}" "m8973_m8985_m9010_m9042_m9053_m9088_m9240_or_m9245"
          ;;
      esac
      ;;
    ""|pending)
      record_pending "${section}" "runtime_collector_classification_observed"
      ;;
    *)
      record_fail "${section}" "runtime_collector_classification_observed" \
        "${classification}" "supported_m8935_m8973_m8985_m9010_m9042_m9053_m9088_m9240_or_m9245_classification"
      ;;
  esac
}

check_common_prime_pass() {
  local section="$1"
  local file="$2"

  if [[ ! -f "${file}" ]]; then
    record_fail "${section}" "file" "${file}" "existing_env_file"
    return
  fi

  require_value "${section}" "${file}" "source_gki_baseline" "M8.601"
  require_value "${section}" "${file}" "title_class" "hd-capable"
  require_value "${section}" "${file}" "adb_root_state_at_playback" "disabled"
  require_yes "${section}" "${file}" "prime_restarted_after_debug_state_change"
  require_yes "${section}" "${file}" "prime_foreground_playback"
  require_yes "${section}" "${file}" "video_visible"
  require_yes "${section}" "${file}" "audio_present"
  require_observed "${section}" "${file}" "playback_quality_observed"
  require_no "${section}" "${file}" "black_screen_seen"
  require_no "${section}" "${file}" "noise_or_static_seen"
  require_no "${section}" "${file}" "hang_or_reboot_seen"
  require_no "${section}" "${file}" "abnormal_heat_seen"
  require_yes "${section}" "${file}" "exit_navigation_tested"
  require_observed "${section}" "${file}" "exit_navigation_method_observed"
  require_observed "${section}" "${file}" "exit_navigation_result_observed"
  require_no "${section}" "${file}" "exit_navigation_black_screen_seen"
  require_no "${section}" "${file}" "exit_navigation_noise_or_static_seen"
  require_no "${section}" "${file}" "exit_navigation_display_corruption_seen"
  require_no "${section}" "${file}" "exit_navigation_hang_or_reboot_seen"
  require_no "${section}" "${file}" "exit_navigation_abnormal_heat_seen"
  check_runtime_evidence_contract "${section}" "${file}"
}

check_common_prime_pass "prime_streaming" "${streaming_file}"
require_value "prime_streaming" "${streaming_file}" "playback_mode" "streaming"
require_value "prime_streaming" "${streaming_file}" "download_quality_label" "not_applicable"
require_value "prime_streaming" "${streaming_file}" "download_size_observed" "not_applicable"

check_common_prime_pass "prime_downloaded" "${downloaded_file}"
downloaded_mode="$(get_value "${downloaded_file}" "playback_mode")"
case "${downloaded_mode}" in
  downloaded|new-download) ;;
  ""|pending)
    record_pending "prime_downloaded" "playback_mode"
    ;;
  *)
    record_fail "prime_downloaded" "playback_mode" "${downloaded_mode}" "downloaded_or_new-download"
    ;;
esac
if [[ "${downloaded_mode}" == "downloaded" ]]; then
  require_observed "prime_downloaded" "${downloaded_file}" "download_quality_setting_observed"
  require_observed "prime_downloaded" "${downloaded_file}" "download_size_observed"
fi

classification="prime_m8903_evidence_check_pass"
if ((fail_count > 0 || pending_count > 0)); then
  classification="prime_m8903_evidence_check_fail"
fi

cat <<EOF
classification=${classification}
streaming_file=${streaming_file}
downloaded_file=${downloaded_file}
fail_count=${fail_count}
pending_count=${pending_count}
runtime_evidence_required=legacy_M8.935_M8.973_strict_paired_M8.985_secure_exit_M9.010_exact_poweron_guard_M9.042_secure_video_exempt_M9.053_protected_rgb_target_suppression_M9.088_present_fence_disabled_or_M9.245_protected_client_rebaseline_artifact
current_operator_runbook=device/lenovo/kirby/documents/20260718_m9.245_prime_protected_client_rebaseline_video_restored.md
EOF

if ((fail_count > 0 || pending_count > 0)); then
  exit 1
fi
