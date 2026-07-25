#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_closure_packet_transfer.sh --packet-dir DIR [options]

Required:
  --packet-dir DIR
      Existing post-source-GKI human closure packet root.

Optional source files:
  --safe-path FILE
  --prime-streaming FILE
  --prime-downloaded FILE
  --drminfo FILE
  --location FILE
  --google-play FILE
  --power FILE
  --practical-apps FILE
  --gate7 FILE

Other options:
  --overwrite       Allow replacing an existing destination file.
  --dry-run         Print planned copies without writing files.
  -h, --help        Show this help.

Copy reviewed field-explicit env/output files into the generated closure packet
subdirectories. This helper does not run adb, fastboot, audits, apps, builds,
flashes, reboots, dry-run runtime tools, wipe data, modify metadata, or inspect
userdata. It only copies local files after packet/schema and source checks.
Normal mode writes transfer_manifest.tsv with source/destination SHA-256 values.
Dry-run prints the planned manifest to stdout, does not write the packet, and
uses destination_sha256=not_written.
USAGE
}

packet_dir=""
overwrite=0
dry_run=0

safe_path_src=""
prime_streaming_src=""
prime_downloaded_src=""
drminfo_src=""
location_src=""
google_play_src=""
power_src=""
practical_apps_src=""
gate7_src=""
preflight_only=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --packet-dir)
      packet_dir="${2:?missing value for --packet-dir}"
      shift 2
      ;;
    --safe-path)
      safe_path_src="${2:?missing value for --safe-path}"
      shift 2
      ;;
    --prime-streaming)
      prime_streaming_src="${2:?missing value for --prime-streaming}"
      shift 2
      ;;
    --prime-downloaded)
      prime_downloaded_src="${2:?missing value for --prime-downloaded}"
      shift 2
      ;;
    --drminfo)
      drminfo_src="${2:?missing value for --drminfo}"
      shift 2
      ;;
    --location)
      location_src="${2:?missing value for --location}"
      shift 2
      ;;
    --google-play)
      google_play_src="${2:?missing value for --google-play}"
      shift 2
      ;;
    --power)
      power_src="${2:?missing value for --power}"
      shift 2
      ;;
    --practical-apps)
      practical_apps_src="${2:?missing value for --practical-apps}"
      shift 2
      ;;
    --gate7)
      gate7_src="${2:?missing value for --gate7}"
      shift 2
      ;;
    --overwrite)
      overwrite=1
      shift
      ;;
    --dry-run)
      dry_run=1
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

if [[ -z "${packet_dir}" ]]; then
  echo "--packet-dir is required" >&2
  usage >&2
  exit 2
fi

expected_schema="post_source_gki_closure_packet_m8825"
schema_file="${packet_dir}/SCHEMA.md"

if [[ ! -d "${packet_dir}" ]]; then
  echo "packet directory missing: ${packet_dir}" >&2
  exit 2
fi

if [[ ! -f "${schema_file}" ]]; then
  echo "packet SCHEMA.md missing: ${schema_file}" >&2
  exit 2
fi

schema_value="$(sed -n 's/^schema=//p' "${schema_file}" | tail -n 1)"
if [[ "${schema_value}" != "${expected_schema}" ]]; then
  echo "unexpected packet schema: ${schema_value:-missing}; expected ${expected_schema}" >&2
  exit 2
fi

kv_value() {
  local key="$1"
  local src="$2"
  sed -n "s/^${key}=//p" "${src}" | tail -n 1
}

is_yes_value() {
  case "$1" in
    yes|YES|Yes|pass|PASS|Pass|1|true|TRUE) return 0 ;;
    *) return 1 ;;
  esac
}

is_no_value() {
  case "$1" in
    no|NO|No|0|false|FALSE|none|not_seen|not-seen|not_applicable) return 0 ;;
    *) return 1 ;;
  esac
}

root_disabled_value() {
  case "$1" in
    nonroot|non-root|unroot|unrooted|disabled|off|adb_unroot|adb-unroot|service.adb.root=0|0|false|FALSE|no|NO|No) return 0 ;;
    *) return 1 ;;
  esac
}

require_yes_key() {
  local label="$1"
  local src="$2"
  local key="$3"
  local value
  value="$(kv_value "${key}" "${src}")"
  if ! is_yes_value "${value}"; then
    echo "${label}: ${key} must be yes/pass/true/1, got '${value:-missing}' in ${src}" >&2
    exit 2
  fi
}

require_recorded_value_key() {
  local label="$1"
  local src="$2"
  local key="$3"
  local value
  value="$(kv_value "${key}" "${src}")"
  case "${value}" in
    ""|pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)
      echo "${label}: ${key} must contain the observed value, got '${value:-missing}' in ${src}" >&2
      exit 2
      ;;
  esac
}

require_positive_integer_key() {
  local label="$1"
  local src="$2"
  local key="$3"
  local value
  value="$(kv_value "${key}" "${src}")"
  if ! [[ "${value}" =~ ^[1-9][0-9]*$ ]]; then
    echo "${label}: ${key} must be a positive integer, got '${value:-missing}' in ${src}" >&2
    exit 2
  fi
}

require_nonnegative_integer_key() {
  local label="$1"
  local src="$2"
  local key="$3"
  local value
  value="$(kv_value "${key}" "${src}")"
  if ! [[ "${value}" =~ ^[0-9]+$ ]]; then
    echo "${label}: ${key} must be a nonnegative integer, got '${value:-missing}' in ${src}" >&2
    exit 2
  fi
}

require_integer_range_key() {
  local label="$1"
  local src="$2"
  local key="$3"
  local minimum="$4"
  local maximum="$5"
  local value
  value="$(kv_value "${key}" "${src}")"
  if ! [[ "${value}" =~ ^[0-9]+$ ]] ||
     ((value < minimum || value > maximum)); then
    echo "${label}: ${key} must be between ${minimum} and ${maximum}, got '${value:-missing}' in ${src}" >&2
    exit 2
  fi
}

require_two_csv_integers_range_key() {
  local label="$1"
  local src="$2"
  local key="$3"
  local minimum="$4"
  local maximum="$5"
  local value item
  local items=()
  value="$(kv_value "${key}" "${src}")"
  IFS=, read -r -a items <<<"${value}"
  if [[ "${#items[@]}" != "2" ]]; then
    echo "${label}: ${key} must contain two comma-separated integers, got '${value:-missing}' in ${src}" >&2
    exit 2
  fi
  for item in "${items[@]}"; do
    if ! [[ "${item}" =~ ^[0-9]+$ ]] ||
       ((item < minimum || item > maximum)); then
      echo "${label}: ${key} values must be between ${minimum} and ${maximum}, got '${value:-missing}' in ${src}" >&2
      exit 2
    fi
  done
}

require_two_guard_clear_reasons_key() {
  local label="$1"
  local src="$2"
  local key="$3"
  local value reason
  local reasons=()
  value="$(kv_value "${key}" "${src}")"
  IFS=, read -r -a reasons <<<"${value}"
  if [[ "${#reasons[@]}" != "2" ]]; then
    echo "${label}: ${key} must contain two supported reasons, got '${value:-missing}' in ${src}" >&2
    exit 2
  fi
  for reason in "${reasons[@]}"; do
    case "${reason}" in
      consistent_fresh_protected_pipeline|unprotected_target) ;;
      *)
        echo "${label}: ${key} contains unsupported reason '${reason}' in ${src}" >&2
        exit 2
        ;;
    esac
  done
}

require_matching_positive_integer_keys() {
  local label="$1"
  local src="$2"
  local left_key="$3"
  local right_key="$4"
  local left right
  left="$(kv_value "${left_key}" "${src}")"
  right="$(kv_value "${right_key}" "${src}")"
  if ! [[ "${left}" =~ ^[1-9][0-9]*$ ]] ||
     ! [[ "${right}" =~ ^[1-9][0-9]*$ ]] ||
     [[ "${left}" != "${right}" ]]; then
    echo "${label}: ${left_key} and ${right_key} must be matching positive integers, got '${left:-missing}' and '${right:-missing}' in ${src}" >&2
    exit 2
  fi
}

require_no_key() {
  local label="$1"
  local src="$2"
  local key="$3"
  local value
  value="$(kv_value "${key}" "${src}")"
  if ! is_no_value "${value}"; then
    echo "${label}: ${key} must be no/false/0/not_seen/not_applicable, got '${value:-missing}' in ${src}" >&2
    exit 2
  fi
}

require_exact_key() {
  local label="$1"
  local src="$2"
  local key="$3"
  local expected="$4"
  local value
  value="$(kv_value "${key}" "${src}")"
  if [[ "${value}" != "${expected}" ]]; then
    echo "${label}: ${key} must be '${expected}', got '${value:-missing}' in ${src}" >&2
    exit 2
  fi
}

require_one_of_key() {
  local label="$1"
  local src="$2"
  local key="$3"
  shift 3
  local value="$1"
  local actual
  actual="$(kv_value "${key}" "${src}")"
  local expected
  for expected in "${@}"; do
    if [[ "${actual}" == "${expected}" ]]; then
      return 0
    fi
  done
  echo "${label}: ${key} must be one of '${*}', got '${actual:-missing}' in ${src}" >&2
  exit 2
}

require_root_disabled_key() {
  local label="$1"
  local src="$2"
  local key="$3"
  local value
  value="$(kv_value "${key}" "${src}")"
  if ! root_disabled_value "${value}"; then
    echo "${label}: ${key} must show non-root/adb-root-disabled playback, got '${value:-missing}' in ${src}" >&2
    exit 2
  fi
}

require_prime_runtime_contract() {
  local label="$1"
  local src="$2"
  local classification expected_runtime

  require_recorded_value_key "${label}" "${src}" runtime_evidence_artifact_observed
  require_exact_key "${label}" "${src}" runtime_preflight_status_observed pass
  require_exact_key "${label}" "${src}" runtime_foreground_status_observed prime_foreground

  classification="$(kv_value runtime_collector_classification_observed "${src}")"
  case "${classification}" in
    prime_m8935_posttest_collect_prime_foreground_protected_layer_signal_present)
      require_positive_integer_key "${label}" "${src}" runtime_protected_layer_signal_count_observed
      require_exact_key "${label}" "${src}" runtime_evidence_use_observed \
        human_playback_diagnostic_candidate
      ;;
    prime_m8952_crash_watch_player_exit_live_collect)
      require_exact_key "${label}" "${src}" runtime_evidence_use_observed \
        diagnostic_crash_rootcause_only
      require_exact_key "${label}" "${src}" runtime_foreground_derivation_observed \
        m8952_player_seen_during_player_and_clean_exit
      require_exact_key "${label}" "${src}" runtime_adb_root_observed disabled
      require_recorded_value_key "${label}" "${src}" runtime_player_first_seen_time_observed
      require_recorded_value_key "${label}" "${src}" runtime_player_last_seen_time_observed
      require_exact_key "${label}" "${src}" runtime_during_player_collected_observed 1
      require_recorded_value_key "${label}" "${src}" runtime_exit_detected_time_observed
      expected_runtime="$(kv_value runtime_expected_runtime_observed "${src}")"
      if [[ "${expected_runtime}" == "m9240" ]]; then
        echo "${label}: M9.240 runtime fields are diagnostic-only after the human-visible-video negative result; refusing Prime closure transfer from ${src}" >&2
        exit 2
      fi
      if [[ "${expected_runtime}" == "m9010" ||
            "${expected_runtime}" == "m9042" ||
            "${expected_runtime}" == "m9053" ||
            "${expected_runtime}" == "m9088" ||
            "${expected_runtime}" == "m9240" ||
            "${expected_runtime}" == "m9245" ]]; then
        require_exact_key "${label}" "${src}" runtime_machine_transition_classification_observed \
          display_power_transition_without_detected_restart
      else
        require_exact_key "${label}" "${src}" runtime_machine_transition_classification_observed \
          no_reboot_restart_or_display_poweroff_signal
      fi
      require_exact_key "${label}" "${src}" runtime_adb_loss_seen_observed 0
      require_exact_key "${label}" "${src}" runtime_boot_id_changed_observed 0
      require_exact_key "${label}" "${src}" runtime_surfaceflinger_pid_changed_observed 0
      require_exact_key "${label}" "${src}" runtime_composer_pid_changed_observed 0
      require_exact_key "${label}" "${src}" runtime_system_server_pid_changed_observed 0
      case "${expected_runtime}" in
        m8973)
          require_exact_key "${label}" "${src}" runtime_closure_acceptance_basis_observed \
            m8973_paired_watch_invariants
          require_positive_integer_key "${label}" "${src}" runtime_protected_layer_signal_count_observed
          require_positive_integer_key "${label}" "${src}" runtime_video_layer_trace_signal_count_observed
          require_positive_integer_key "${label}" "${src}" runtime_commit_before_signal_count_observed
          require_positive_integer_key "${label}" "${src}" runtime_commit_after_signal_count_observed
          require_matching_positive_integer_keys "${label}" "${src}" \
            runtime_commit_before_signal_count_observed runtime_commit_after_signal_count_observed
          require_exact_key "${label}" "${src}" runtime_commit_pairing_observed matched_positive
          require_exact_key "${label}" "${src}" runtime_buffer_trace_observed 1
          require_exact_key "${label}" "${src}" runtime_secure_video_exempt_client_fallback_observed 1
          require_nonnegative_integer_key "${label}" "${src}" runtime_secure_video_exempt_signal_count_observed
          ;;
        m8985)
          require_exact_key "${label}" "${src}" runtime_closure_acceptance_basis_observed \
            m8985_secure_exit_guard_invariants
          require_exact_key "${label}" "${src}" runtime_protected_layer_signal_count_observed 0
          require_exact_key "${label}" "${src}" runtime_video_layer_trace_signal_count_observed 0
          require_exact_key "${label}" "${src}" runtime_buffer_trace_observed 0
          require_exact_key "${label}" "${src}" runtime_secure_video_exempt_client_fallback_observed 0
          require_exact_key "${label}" "${src}" runtime_secure_video_exit_target_guard_observed 1
          require_positive_integer_key "${label}" "${src}" runtime_secure_exit_preclear_before_signal_count_observed
          require_positive_integer_key "${label}" "${src}" runtime_secure_exit_preclear_after_signal_count_observed
          require_matching_positive_integer_keys "${label}" "${src}" \
            runtime_secure_exit_preclear_before_signal_count_observed \
            runtime_secure_exit_preclear_after_signal_count_observed
          require_exact_key "${label}" "${src}" runtime_secure_exit_preclear_pairing_observed matched_positive
          require_positive_integer_key "${label}" "${src}" runtime_secure_exit_guard_clear_signal_count_observed
          require_exact_key "${label}" "${src}" runtime_secure_exit_guard_overrun_signal_count_observed 0
          require_exact_key "${label}" "${src}" runtime_drm_prime_fd_to_handle_failure_count_observed 0
          require_exact_key "${label}" "${src}" runtime_create_fb_id_failure_count_observed 0
          require_exact_key "${label}" "${src}" runtime_dma_buf_map_attachment_failure_count_observed 0
          require_exact_key "${label}" "${src}" runtime_atomic_commit_failure_count_observed 0
          require_positive_integer_key "${label}" "${src}" runtime_secure_decoder_signal_count_observed
          require_positive_integer_key "${label}" "${src}" runtime_widevine_l1_signal_count_observed
          require_positive_integer_key "${label}" "${src}" runtime_player_surface_signal_count_observed
          case "${label}" in
            prime_downloaded)
              require_positive_integer_key "${label}" "${src}" runtime_fully_downloaded_signal_count_observed
              ;;
            prime_streaming)
              require_exact_key "${label}" "${src}" runtime_fully_downloaded_signal_count_observed 0
              ;;
          esac
          ;;
        m9010|m9042|m9053|m9088|m9240|m9245)
          if [[ "${expected_runtime}" == "m9088" ]]; then
            require_exact_key "${label}" "${src}" runtime_closure_acceptance_basis_observed \
              m9088_present_fence_disabled_protected_rgb_gpu_target_suppression_poweron_exact_x2_invariants
          elif [[ "${expected_runtime}" == "m9240" ]]; then
            require_exact_key "${label}" "${src}" runtime_closure_acceptance_basis_observed \
              m9240_gpu_only_secure_video_default_poweron_exact_x2_bounded_overrun_invariants
          elif [[ "${expected_runtime}" == "m9245" ]]; then
            require_exact_key "${label}" "${src}" runtime_closure_acceptance_basis_observed \
              m9245_protected_client_target_rebaseline_poweron_exact_x2_invariants
          elif [[ "${expected_runtime}" == "m9053" ]]; then
            require_exact_key "${label}" "${src}" runtime_closure_acceptance_basis_observed \
              m9053_protected_rgb_gpu_target_suppression_poweron_exact_x2_invariants
          elif [[ "${expected_runtime}" == "m9042" ]]; then
            require_exact_key "${label}" "${src}" runtime_closure_acceptance_basis_observed \
              m9042_poweron_commit_admission_secure_video_exempt_client_fallback_exact_x2_invariants
          else
            require_exact_key "${label}" "${src}" runtime_closure_acceptance_basis_observed \
              m9010_poweron_commit_admission_exact_x2_invariants
          fi
          if [[ "${expected_runtime}" == "m9240" ]]; then
            require_positive_integer_key "${label}" "${src}" runtime_protected_layer_signal_count_observed
          else
            require_exact_key "${label}" "${src}" runtime_protected_layer_signal_count_observed 0
          fi
          require_exact_key "${label}" "${src}" runtime_video_layer_trace_signal_count_observed 0
          require_exact_key "${label}" "${src}" runtime_commit_before_signal_count_observed 0
          require_exact_key "${label}" "${src}" runtime_commit_after_signal_count_observed 0
          require_exact_key "${label}" "${src}" runtime_commit_pairing_observed diagnostic_not_matched
          require_exact_key "${label}" "${src}" runtime_buffer_trace_observed 0
          if [[ "${expected_runtime}" == "m9042" || "${expected_runtime}" == "m9053" ||
                "${expected_runtime}" == "m9088" || "${expected_runtime}" == "m9240" ||
                "${expected_runtime}" == "m9245" ]]; then
            require_exact_key "${label}" "${src}" runtime_secure_video_exempt_client_fallback_observed 1
            require_nonnegative_integer_key "${label}" "${src}" runtime_secure_video_exempt_signal_count_observed
          else
            require_exact_key "${label}" "${src}" runtime_secure_video_exempt_client_fallback_observed 0
            require_exact_key "${label}" "${src}" runtime_secure_video_exempt_signal_count_observed 0
          fi
          if [[ "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
                "${expected_runtime}" == "m9240" ]]; then
            require_exact_key "${label}" "${src}" runtime_sf_disable_protected_client_target_observed 1
            require_exact_key "${label}" "${src}" runtime_suppress_protected_rgb_gpu_target_observed 1
          fi
          if [[ "${expected_runtime}" == "m9245" ]]; then
            require_exact_key "${label}" "${src}" runtime_sf_disable_protected_client_target_observed 0
            require_exact_key "${label}" "${src}" runtime_suppress_protected_rgb_gpu_target_observed 0
            require_exact_key "${label}" "${src}" runtime_protected_rgb_gpu_target_suppression_signal_count_observed 0
          fi
          if [[ "${expected_runtime}" == "m9053" ]]; then
            require_positive_integer_key "${label}" "${src}" runtime_protected_rgb_gpu_target_suppression_signal_count_observed
          elif [[ "${expected_runtime}" == "m9088" ]]; then
            require_nonnegative_integer_key "${label}" "${src}" runtime_protected_rgb_gpu_target_suppression_signal_count_observed
          fi
          if [[ "${expected_runtime}" == "m9088" ]]; then
            require_exact_key "${label}" "${src}" runtime_service_sf_present_timestamp_observed 0
            require_exact_key "${label}" "${src}" runtime_tb321fu_present_fence_unreliable_observed 1
            require_exact_key "${label}" "${src}" runtime_invalid_present_fence_count_observed 0
            require_exact_key "${label}" "${src}" runtime_bad_display_signal_count_observed 0
          fi
          if [[ "${expected_runtime}" == "m9245" ]]; then
            require_exact_key "${label}" "${src}" runtime_service_sf_present_timestamp_observed 0
            require_exact_key "${label}" "${src}" runtime_tb321fu_present_fence_unreliable_observed 1
            require_exact_key "${label}" "${src}" runtime_prepare_trace_observed 0
            require_exact_key "${label}" "${src}" runtime_secure_video_gpu_only_sde_fallback_observed 0
            require_exact_key "${label}" "${src}" runtime_secure_video_rgb_hole_punch_hint_observed 0
            require_exact_key "${label}" "${src}" runtime_gpu_only_fallback_signal_count_observed 0
            require_exact_key "${label}" "${src}" runtime_resource_prepare_error14_count_observed 0
            require_exact_key "${label}" "${src}" runtime_invalid_present_fence_count_observed 0
            require_exact_key "${label}" "${src}" runtime_bad_display_signal_count_observed 0
          fi
          if [[ "${expected_runtime}" == "m9240" ]]; then
            require_exact_key "${label}" "${src}" runtime_service_sf_present_timestamp_observed 0
            require_exact_key "${label}" "${src}" runtime_tb321fu_present_fence_unreliable_observed 1
            require_exact_key "${label}" "${src}" runtime_prepare_trace_observed 0
            require_exact_key "${label}" "${src}" runtime_secure_video_gpu_only_sde_fallback_observed 1
            require_positive_integer_key "${label}" "${src}" runtime_gpu_only_fallback_signal_count_observed
            require_exact_key "${label}" "${src}" runtime_resource_prepare_error14_count_observed 0
            require_exact_key "${label}" "${src}" runtime_protected_rgb_gpu_target_suppression_signal_count_observed 0
            require_exact_key "${label}" "${src}" runtime_invalid_present_fence_count_observed 0
            require_exact_key "${label}" "${src}" runtime_bad_display_signal_count_observed 0
          fi
          require_exact_key "${label}" "${src}" runtime_secure_video_exit_target_guard_observed 1
          require_positive_integer_key "${label}" "${src}" runtime_secure_exit_preclear_before_signal_count_observed
          require_positive_integer_key "${label}" "${src}" runtime_secure_exit_preclear_after_signal_count_observed
          require_matching_positive_integer_keys "${label}" "${src}" \
            runtime_secure_exit_preclear_before_signal_count_observed \
            runtime_secure_exit_preclear_after_signal_count_observed
          require_exact_key "${label}" "${src}" runtime_secure_exit_preclear_pairing_observed matched_positive
          require_positive_integer_key "${label}" "${src}" runtime_secure_exit_guard_clear_signal_count_observed
          require_exact_key "${label}" "${src}" runtime_secure_exit_guard_overrun_signal_count_observed 0
          require_exact_key "${label}" "${src}" runtime_drm_prime_fd_to_handle_failure_count_observed 0
          require_exact_key "${label}" "${src}" runtime_create_fb_id_failure_count_observed 0
          require_exact_key "${label}" "${src}" runtime_dma_buf_map_attachment_failure_count_observed 0
          require_exact_key "${label}" "${src}" runtime_atomic_commit_failure_count_observed 0
          require_positive_integer_key "${label}" "${src}" runtime_secure_decoder_signal_count_observed
          require_positive_integer_key "${label}" "${src}" runtime_player_surface_signal_count_observed
          require_exact_key "${label}" "${src}" runtime_poweron_guard_commit_admission_observed 1
          require_exact_key "${label}" "${src}" runtime_poweron_guard_max_suppressed_frames_observed 18
          require_exact_key "${label}" "${src}" runtime_poweron_guard_arm_signal_count_observed 2
          if [[ "${expected_runtime}" == "m9245" ]]; then
            require_exact_key "${label}" "${src}" runtime_poweron_guard_suppress_signal_count_observed 0
          else
            require_positive_integer_key "${label}" "${src}" runtime_poweron_guard_suppress_signal_count_observed
          fi
          require_exact_key "${label}" "${src}" runtime_poweron_guard_clear_signal_count_observed 2
          require_exact_key "${label}" "${src}" runtime_poweron_guard_target_mismatch_signal_count_observed 0
          require_positive_integer_key "${label}" "${src}" runtime_poweron_guard_target_phase_offset_signal_count_observed
          if [[ "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
                "${expected_runtime}" == "m9240" || "${expected_runtime}" == "m9245" ]]; then
            require_integer_range_key "${label}" "${src}" runtime_poweron_guard_security_mismatch_signal_count_observed 0 36
          else
            require_integer_range_key "${label}" "${src}" runtime_poweron_guard_security_mismatch_signal_count_observed 0 2
          fi
          if [[ "${expected_runtime}" == "m9240" ]]; then
            require_exact_key "${label}" "${src}" runtime_poweron_guard_overrun_force_clear_signal_count_observed 2
          else
            require_exact_key "${label}" "${src}" runtime_poweron_guard_overrun_force_clear_signal_count_observed 0
          fi
          require_exact_key "${label}" "${src}" runtime_poweron_guard_completed_wake_count_observed 2
          if [[ "${expected_runtime}" == "m9245" ]]; then
            require_exact_key "${label}" "${src}" runtime_poweron_guard_final_suppressed_frames_csv_observed 0,0
            require_exact_key "${label}" "${src}" runtime_poweron_guard_max_final_suppressed_frames_observed 0
          elif [[ "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ||
                "${expected_runtime}" == "m9240" ]]; then
            require_two_csv_integers_range_key "${label}" "${src}" runtime_poweron_guard_final_suppressed_frames_csv_observed 1 18
            require_integer_range_key "${label}" "${src}" runtime_poweron_guard_max_final_suppressed_frames_observed 1 18
          else
            require_two_csv_integers_range_key "${label}" "${src}" runtime_poweron_guard_final_suppressed_frames_csv_observed 1 4
            require_integer_range_key "${label}" "${src}" runtime_poweron_guard_max_final_suppressed_frames_observed 1 4
          fi
          if [[ "${expected_runtime}" == "m9240" ]]; then
            require_exact_key "${label}" "${src}" runtime_poweron_guard_final_suppressed_frames_csv_observed 18,18
            require_exact_key "${label}" "${src}" runtime_poweron_guard_clear_reasons_csv_observed guard_overrun_force_clear,guard_overrun_force_clear
          elif [[ "${expected_runtime}" == "m9245" ]]; then
            require_exact_key "${label}" "${src}" runtime_poweron_guard_clear_reasons_csv_observed unprotected_target,unprotected_target
          else
            require_two_guard_clear_reasons_key "${label}" "${src}" runtime_poweron_guard_clear_reasons_csv_observed
          fi
          require_recorded_value_key "${label}" "${src}" runtime_poweron_guard_metrics_derivation_observed
          require_exact_key "${label}" "${src}" runtime_poweron_guard_incomplete_arm_count_observed 0
          require_exact_key "${label}" "${src}" runtime_authoritative_reboot_or_restart_detected_observed 0
          require_exact_key "${label}" "${src}" runtime_focused_fatal_reset_signal_count_observed 0
          require_exact_key "${label}" "${src}" runtime_exact_reproducer_completed_cycle_count_observed 2
          require_exact_key "${label}" "${src}" runtime_exact_reproducer_forward_seek_count_observed 6
          require_exact_key "${label}" "${src}" runtime_exact_reproducer_backward_seek_count_observed 6
          require_exact_key "${label}" "${src}" runtime_exact_reproducer_sleep_wake_count_observed 2
          require_exact_key "${label}" "${src}" runtime_exact_reproducer_player_focus_after_wake_count_observed 2
          require_exact_key "${label}" "${src}" runtime_exact_reproducer_ordered_operation_count_observed 2
          if [[ "${expected_runtime}" != "m9240" && "${expected_runtime}" != "m9245" ]]; then
            require_exact_key "${label}" "${src}" runtime_exact_reproducer_seek_position_count_observed 12
            require_exact_key "${label}" "${src}" runtime_exact_reproducer_seek_direction_pattern_count_observed 2
            require_exact_key "${label}" "${src}" runtime_exact_reproducer_forward_seek_label_count_observed 6
          fi
          case "${label}" in
            prime_downloaded)
              require_positive_integer_key "${label}" "${src}" runtime_widevine_l1_signal_count_observed
              require_positive_integer_key "${label}" "${src}" runtime_fully_downloaded_signal_count_observed
              require_exact_key "${label}" "${src}" runtime_streaming_delivery_signal_count_observed 0
              ;;
            prime_streaming)
              require_nonnegative_integer_key "${label}" "${src}" runtime_widevine_l1_signal_count_observed
              require_exact_key "${label}" "${src}" runtime_fully_downloaded_signal_count_observed 0
              require_positive_integer_key "${label}" "${src}" runtime_streaming_delivery_signal_count_observed
              ;;
          esac
          ;;
        *)
          echo "${label}: unsupported runtime_expected_runtime_observed in ${src}" >&2
          exit 2
          ;;
      esac
      ;;
    *)
      echo "${label}: unsupported runtime_collector_classification_observed '${classification:-missing}' in ${src}" >&2
      exit 2
      ;;
  esac
}

copy_checked() {
  local label="$1"
  local src="$2"
  local subdir="$3"
  local dest_name="$4"
  shift 4
  local required_keys=("$@")

  [[ -n "${src}" ]] || return 0
  if [[ ! -f "${src}" ]]; then
    echo "${label}: source file missing: ${src}" >&2
    exit 2
  fi

  local target_dir="${packet_dir}/${subdir}"
  if [[ ! -d "${target_dir}" ]]; then
    echo "${label}: packet subdirectory missing: ${target_dir}" >&2
    exit 2
  fi

  local key
  for key in "${required_keys[@]}"; do
    if ! grep -q "^${key}=" "${src}"; then
      echo "${label}: missing required key '${key}' in ${src}" >&2
      exit 2
    fi
  done

  case "${label}" in
    safe_path)
      require_exact_key "${label}" "${src}" closure_status pass
      require_recorded_value_key "${label}" "${src}" safe_path_bundle_observed
      require_yes_key "${label}" "${src}" slot_b_recovery_bootable
      require_recorded_value_key "${label}" "${src}" slot_b_recovery_slot_observed
      require_yes_key "${label}" "${src}" recovery_adb_accessible
      require_recorded_value_key "${label}" "${src}" recovery_adb_serial_observed
      require_yes_key "${label}" "${src}" recovery_battery_visible
      require_recorded_value_key "${label}" "${src}" recovery_battery_state_observed
      require_yes_key "${label}" "${src}" slot_a_android_bootable
      require_recorded_value_key "${label}" "${src}" slot_a_android_slot_observed
      require_recorded_value_key "${label}" "${src}" slot_a_android_transport_observed
      require_yes_key "${label}" "${src}" userdata_metadata_untouched_or_explicitly_approved
      require_recorded_value_key "${label}" "${src}" userdata_metadata_state_observed
      require_yes_key "${label}" "${src}" no_boot_chain_topology_change
      require_recorded_value_key "${label}" "${src}" boot_chain_topology_check_observed
      require_yes_key "${label}" "${src}" no_unapproved_slot_b_recovery_mutation
      require_recorded_value_key "${label}" "${src}" slot_b_recovery_mutation_review_observed
      ;;
    prime_streaming)
      require_exact_key "${label}" "${src}" playback_mode streaming
      require_exact_key "${label}" "${src}" title_class hd-capable
      require_root_disabled_key "${label}" "${src}" adb_root_state_at_playback
      require_yes_key "${label}" "${src}" prime_restarted_after_debug_state_change
      require_yes_key "${label}" "${src}" prime_foreground_playback
      require_yes_key "${label}" "${src}" video_visible
      require_yes_key "${label}" "${src}" audio_present
      require_recorded_value_key "${label}" "${src}" playback_quality_observed
      require_no_key "${label}" "${src}" black_screen_seen
      require_no_key "${label}" "${src}" noise_or_static_seen
      require_no_key "${label}" "${src}" hang_or_reboot_seen
      require_no_key "${label}" "${src}" abnormal_heat_seen
      require_yes_key "${label}" "${src}" exit_navigation_tested
      require_recorded_value_key "${label}" "${src}" exit_navigation_method_observed
      require_recorded_value_key "${label}" "${src}" exit_navigation_result_observed
      require_no_key "${label}" "${src}" exit_navigation_black_screen_seen
      require_no_key "${label}" "${src}" exit_navigation_noise_or_static_seen
      require_no_key "${label}" "${src}" exit_navigation_display_corruption_seen
      require_no_key "${label}" "${src}" exit_navigation_hang_or_reboot_seen
      require_no_key "${label}" "${src}" exit_navigation_abnormal_heat_seen
      require_prime_runtime_contract "${label}" "${src}"
      ;;
    prime_downloaded)
      require_one_of_key "${label}" "${src}" playback_mode downloaded new-download
      require_root_disabled_key "${label}" "${src}" adb_root_state_at_playback
      require_yes_key "${label}" "${src}" prime_restarted_after_debug_state_change
      require_yes_key "${label}" "${src}" prime_foreground_playback
      require_yes_key "${label}" "${src}" video_visible
      require_yes_key "${label}" "${src}" audio_present
      require_recorded_value_key "${label}" "${src}" playback_quality_observed
      require_recorded_value_key "${label}" "${src}" download_quality_setting_observed
      require_recorded_value_key "${label}" "${src}" download_size_observed
      require_no_key "${label}" "${src}" black_screen_seen
      require_no_key "${label}" "${src}" noise_or_static_seen
      require_no_key "${label}" "${src}" hang_or_reboot_seen
      require_no_key "${label}" "${src}" abnormal_heat_seen
      require_yes_key "${label}" "${src}" exit_navigation_tested
      require_recorded_value_key "${label}" "${src}" exit_navigation_method_observed
      require_recorded_value_key "${label}" "${src}" exit_navigation_result_observed
      require_no_key "${label}" "${src}" exit_navigation_black_screen_seen
      require_no_key "${label}" "${src}" exit_navigation_noise_or_static_seen
      require_no_key "${label}" "${src}" exit_navigation_display_corruption_seen
      require_no_key "${label}" "${src}" exit_navigation_hang_or_reboot_seen
      require_no_key "${label}" "${src}" exit_navigation_abnormal_heat_seen
      require_prime_runtime_contract "${label}" "${src}"
      ;;
    drminfo)
      require_yes_key "${label}" "${src}" drminfo_app_visible
      require_yes_key "${label}" "${src}" widevine_entry_visible
      require_yes_key "${label}" "${src}" security_level_recorded
      require_recorded_value_key "${label}" "${src}" widevine_security_level_value
      require_yes_key "${label}" "${src}" hdcp_info_recorded
      require_recorded_value_key "${label}" "${src}" hdcp_level_value
      require_yes_key "${label}" "${src}" no_blank_or_broken_ui
      ;;
    location)
      require_exact_key "${label}" "${src}" closure_status pass
      require_yes_key "${label}" "${src}" source_gki_recheck_positive
      require_yes_key "${label}" "${src}" google_maps_current_marker_visible
      require_recorded_value_key "${label}" "${src}" google_maps_marker_observed
      require_yes_key "${label}" "${src}" network_provider_positive
      require_recorded_value_key "${label}" "${src}" network_provider_state_observed
      require_yes_key "${label}" "${src}" fused_provider_positive
      require_recorded_value_key "${label}" "${src}" fused_provider_state_observed
      require_no_key "${label}" "${src}" gps_satellite_fix_required
      require_yes_key "${label}" "${src}" no_gps_feature_expected
      require_recorded_value_key "${label}" "${src}" gps_feature_absence_observed
      require_recorded_value_key "${label}" "${src}" location_permission_state_observed
      require_yes_key "${label}" "${src}" no_location_regression
      ;;
    google_play)
      require_yes_key "${label}" "${src}" system_language_japanese
      require_yes_key "${label}" "${src}" play_store_ui_japanese
      require_yes_key "${label}" "${src}" new_install_attempted
      require_yes_key "${label}" "${src}" new_install_result
      require_recorded_value_key "${label}" "${src}" new_install_package_observed
      require_yes_key "${label}" "${src}" real_update_available
      require_yes_key "${label}" "${src}" update_attempted
      require_yes_key "${label}" "${src}" update_result
      require_recorded_value_key "${label}" "${src}" updated_package_observed
      require_recorded_value_key "${label}" "${src}" update_version_before_observed
      require_recorded_value_key "${label}" "${src}" update_version_after_observed
      ;;
    power)
      require_exact_key "${label}" "${src}" closure_status pass
      require_yes_key "${label}" "${src}" baseline_snapshot_positive
      require_recorded_value_key "${label}" "${src}" baseline_duration_observed
      require_yes_key "${label}" "${src}" thermal_watch_positive
      require_recorded_value_key "${label}" "${src}" thermal_watch_duration_observed
      require_recorded_value_key "${label}" "${src}" thermal_state_observed
      require_yes_key "${label}" "${src}" charging_observation_positive
      require_recorded_value_key "${label}" "${src}" charging_duration_observed
      require_recorded_value_key "${label}" "${src}" battery_delta_observed
      require_yes_key "${label}" "${src}" suspend_resume_positive
      require_recorded_value_key "${label}" "${src}" suspend_resume_cycle_count_observed
      require_yes_key "${label}" "${src}" folio_repeated_close_open_positive
      require_recorded_value_key "${label}" "${src}" folio_close_open_cycle_count_observed
      require_yes_key "${label}" "${src}" no_abnormal_heat
      require_yes_key "${label}" "${src}" no_unexpected_reboot
      require_yes_key "${label}" "${src}" no_static_or_blackout
      ;;
    practical_apps)
      require_exact_key "${label}" "${src}" closure_status pass
      require_recorded_value_key "${label}" "${src}" practical_app_package_versions_observed
      require_yes_key "${label}" "${src}" onepassword_workflow_positive
      require_recorded_value_key "${label}" "${src}" onepassword_workflow_observed
      require_yes_key "${label}" "${src}" firefox_workflow_positive
      require_recorded_value_key "${label}" "${src}" firefox_workflow_observed
      require_yes_key "${label}" "${src}" adguard_workflow_positive
      require_recorded_value_key "${label}" "${src}" adguard_workflow_observed
      require_yes_key "${label}" "${src}" kindle_workflow_positive
      require_recorded_value_key "${label}" "${src}" kindle_workflow_observed
      require_yes_key "${label}" "${src}" prime_non_protected_ui_positive
      require_recorded_value_key "${label}" "${src}" prime_non_protected_ui_observed
      require_yes_key "${label}" "${src}" notifications_or_background_resume_positive
      require_recorded_value_key "${label}" "${src}" notifications_or_background_resume_observed
      require_yes_key "${label}" "${src}" network_transition_positive
      require_recorded_value_key "${label}" "${src}" network_transition_observed
      require_yes_key "${label}" "${src}" usb_accessory_workflows_positive
      require_recorded_value_key "${label}" "${src}" usb_accessory_workflows_observed
      require_yes_key "${label}" "${src}" usb_dac_audio_workflow_positive
      require_recorded_value_key "${label}" "${src}" usb_dac_audio_workflow_observed
      require_yes_key "${label}" "${src}" usb_mouse_workflow_positive
      require_recorded_value_key "${label}" "${src}" usb_mouse_workflow_observed
      require_yes_key "${label}" "${src}" usb_keyboard_workflow_positive
      require_recorded_value_key "${label}" "${src}" usb_keyboard_workflow_observed
      require_yes_key "${label}" "${src}" usb_storage_workflow_positive
      require_recorded_value_key "${label}" "${src}" usb_storage_workflow_observed
      require_yes_key "${label}" "${src}" bluetooth_hfp_voice_workflow_positive
      require_recorded_value_key "${label}" "${src}" bluetooth_hfp_voice_workflow_observed
      require_yes_key "${label}" "${src}" no_app_specific_regression
      ;;
    gate7)
      if grep -Eq '^classification=.*(fail|pending|blocked|refused|invalid)|^summary_failures=[1-9][0-9]*$|^summary_pending=[1-9][0-9]*$|^all_pass=(no|false|0)$' "${src}"; then
        echo "gate7: refusing to copy non-all-pass Gate 7 source: ${src}" >&2
        exit 2
      fi
      require_exact_key "${label}" "${src}" closure_status pass
      require_yes_key "${label}" "${src}" all_pass
      require_yes_key "${label}" "${src}" camera
      require_recorded_value_key "${label}" "${src}" camera_observed_detail
      require_yes_key "${label}" "${src}" speaker
      require_recorded_value_key "${label}" "${src}" speaker_observed_detail
      require_yes_key "${label}" "${src}" bluetooth
      require_recorded_value_key "${label}" "${src}" bluetooth_observed_detail
      require_yes_key "${label}" "${src}" usb
      require_recorded_value_key "${label}" "${src}" usb_observed_detail
      require_yes_key "${label}" "${src}" folio
      require_recorded_value_key "${label}" "${src}" folio_observed_detail
      require_yes_key "${label}" "${src}" bluetooth_hfp_voice_workflow
      require_yes_key "${label}" "${src}" usb_accessory_workflows
      require_yes_key "${label}" "${src}" usb_dac_audio_workflow
      require_yes_key "${label}" "${src}" usb_mouse_workflow
      require_yes_key "${label}" "${src}" usb_keyboard_workflow
      require_yes_key "${label}" "${src}" usb_storage_workflow
      require_yes_key "${label}" "${src}" observed_field_contracts_reviewed
      require_yes_key "${label}" "${src}" drminfo_observed_values_reviewed
      require_yes_key "${label}" "${src}" prime_observed_quality_reviewed
      require_yes_key "${label}" "${src}" google_play_observed_package_versions_reviewed
      require_yes_key "${label}" "${src}" location_observed_network_fused_reviewed
      require_yes_key "${label}" "${src}" power_observed_duration_cycle_reviewed
      require_yes_key "${label}" "${src}" practical_apps_observed_workflows_reviewed
      require_yes_key "${label}" "${src}" safe_path_observed_invariants_reviewed
      require_exact_key "${label}" "${src}" summary_failures 0
      require_exact_key "${label}" "${src}" summary_pending 0
      ;;
  esac

  local dest="${target_dir}/${dest_name}"
  local replace_state="new"
  if [[ -e "${dest}" ]]; then
    replace_state="would_replace"
  fi
  if [[ -e "${dest}" && "${overwrite}" != "1" ]]; then
    if [[ "${dry_run}" == "1" ]]; then
      replace_state="would_require_overwrite"
    else
      echo "${label}: destination exists; use --overwrite to replace: ${dest}" >&2
      exit 2
    fi
  fi

  local source_sha256
  local destination_sha256="not_written"
  source_sha256="$(sha256sum "${src}" | awk '{print $1}')"
  if [[ "${dry_run}" != "1" && "${preflight_only}" != "1" ]]; then
    cp "${src}" "${dest}"
    destination_sha256="$(sha256sum "${dest}" | awk '{print $1}')"
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "${label}" "${src}" "${dest}" "${replace_state}" "${source_sha256}" "${destination_sha256}"
}

write_transfer_manifest() {
  printf 'label\tsource\tdestination\treplace_state\tsource_sha256\tdestination_sha256\n'
  copy_checked safe_path "${safe_path_src}" safe_path human_safe_path_result.env \
    closure_status safe_path_bundle_observed slot_b_recovery_bootable slot_b_recovery_slot_observed recovery_adb_accessible recovery_adb_serial_observed recovery_battery_visible recovery_battery_state_observed slot_a_android_bootable slot_a_android_slot_observed slot_a_android_transport_observed userdata_metadata_untouched_or_explicitly_approved userdata_metadata_state_observed no_boot_chain_topology_change boot_chain_topology_check_observed no_unapproved_slot_b_recovery_mutation slot_b_recovery_mutation_review_observed
  copy_checked prime_streaming "${prime_streaming_src}" prime_streaming human_playback_result.env \
    playback_mode title_class adb_root_state_at_playback prime_restarted_after_debug_state_change prime_foreground_playback video_visible audio_present playback_quality_observed black_screen_seen noise_or_static_seen hang_or_reboot_seen abnormal_heat_seen exit_navigation_tested exit_navigation_method_observed exit_navigation_result_observed exit_navigation_black_screen_seen exit_navigation_noise_or_static_seen exit_navigation_display_corruption_seen exit_navigation_hang_or_reboot_seen exit_navigation_abnormal_heat_seen runtime_evidence_artifact_observed runtime_preflight_status_observed runtime_foreground_status_observed runtime_evidence_use_observed runtime_collector_classification_observed runtime_protected_layer_signal_count_observed
  copy_checked prime_downloaded "${prime_downloaded_src}" prime_downloaded human_playback_result.env \
    playback_mode adb_root_state_at_playback prime_restarted_after_debug_state_change prime_foreground_playback video_visible audio_present playback_quality_observed download_quality_setting_observed download_size_observed black_screen_seen noise_or_static_seen hang_or_reboot_seen abnormal_heat_seen exit_navigation_tested exit_navigation_method_observed exit_navigation_result_observed exit_navigation_black_screen_seen exit_navigation_noise_or_static_seen exit_navigation_display_corruption_seen exit_navigation_hang_or_reboot_seen exit_navigation_abnormal_heat_seen runtime_evidence_artifact_observed runtime_preflight_status_observed runtime_foreground_status_observed runtime_evidence_use_observed runtime_collector_classification_observed runtime_protected_layer_signal_count_observed
  copy_checked drminfo "${drminfo_src}" drminfo human_visual_confirmation_template.env \
    drminfo_app_visible widevine_entry_visible security_level_recorded widevine_security_level_value hdcp_info_recorded hdcp_level_value no_blank_or_broken_ui
  copy_checked location "${location_src}" location human_location_closure_result.env \
    closure_status source_gki_recheck_positive google_maps_current_marker_visible google_maps_marker_observed network_provider_positive network_provider_state_observed fused_provider_positive fused_provider_state_observed gps_satellite_fix_required no_gps_feature_expected gps_feature_absence_observed location_permission_state_observed no_location_regression
  copy_checked google_play "${google_play_src}" google_play_language_install_update human_play_result_template.env \
    system_language_japanese play_store_ui_japanese new_install_attempted new_install_result new_install_package_observed real_update_available update_attempted update_result updated_package_observed update_version_before_observed update_version_after_observed
  copy_checked power "${power_src}" power_thermal human_closure_result.env \
    closure_status baseline_snapshot_positive baseline_duration_observed thermal_watch_positive thermal_watch_duration_observed thermal_state_observed charging_observation_positive charging_duration_observed battery_delta_observed suspend_resume_positive suspend_resume_cycle_count_observed folio_repeated_close_open_positive folio_close_open_cycle_count_observed no_abnormal_heat no_unexpected_reboot no_static_or_blackout
  copy_checked practical_apps "${practical_apps_src}" practical_apps practical_apps_closure_result.env \
    closure_status practical_app_package_versions_observed onepassword_workflow_positive onepassword_workflow_observed firefox_workflow_positive firefox_workflow_observed adguard_workflow_positive adguard_workflow_observed kindle_workflow_positive kindle_workflow_observed prime_non_protected_ui_positive prime_non_protected_ui_observed notifications_or_background_resume_positive notifications_or_background_resume_observed network_transition_positive network_transition_observed usb_accessory_workflows_positive usb_accessory_workflows_observed usb_dac_audio_workflow_positive usb_dac_audio_workflow_observed usb_mouse_workflow_positive usb_mouse_workflow_observed usb_keyboard_workflow_positive usb_keyboard_workflow_observed usb_storage_workflow_positive usb_storage_workflow_observed bluetooth_hfp_voice_workflow_positive bluetooth_hfp_voice_workflow_observed no_app_specific_regression
  copy_checked gate7 "${gate7_src}" gate7 final_gate7_result.env \
    closure_status all_pass camera camera_observed_detail speaker speaker_observed_detail bluetooth bluetooth_observed_detail usb usb_observed_detail folio folio_observed_detail bluetooth_hfp_voice_workflow usb_accessory_workflows usb_dac_audio_workflow usb_mouse_workflow usb_keyboard_workflow usb_storage_workflow observed_field_contracts_reviewed drminfo_observed_values_reviewed prime_observed_quality_reviewed google_play_observed_package_versions_reviewed location_observed_network_fused_reviewed power_observed_duration_cycle_reviewed practical_apps_observed_workflows_reviewed safe_path_observed_invariants_reviewed summary_failures summary_pending
}

if [[ "${dry_run}" == "1" ]]; then
  write_transfer_manifest
else
  preflight_only=1
  write_transfer_manifest >/dev/null
  preflight_only=0
  write_transfer_manifest | tee "${packet_dir}/transfer_manifest.tsv"
fi

if [[ "${dry_run}" == "1" ]]; then
  printf 'classification=closure_packet_transfer_dry_run\n'
  printf 'transfer_manifest=stdout\n'
  printf 'transfer_manifest_written=0\n'
else
  printf 'classification=closure_packet_transfer_complete\n'
  printf 'transfer_manifest=%s\n' "${packet_dir}/transfer_manifest.tsv"
  printf 'transfer_manifest_written=1\n'
fi
printf 'packet_dir=%s\n' "${packet_dir}"
if [[ -f "${packet_dir}/closure_audit_command.sh" ]]; then
  printf 'closure_audit_command=%s\n' "${packet_dir}/closure_audit_command.sh"
fi
if [[ -f "${packet_dir}/PASS_READY_ENV_TEMPLATES.md" ]]; then
  printf 'pass_ready_env_templates=%s\n' "${packet_dir}/PASS_READY_ENV_TEMPLATES.md"
fi
if [[ -f "${packet_dir}/POST_AUDIT_GUIDE.md" ]]; then
  printf 'post_audit_guide=%s\n' "${packet_dir}/POST_AUDIT_GUIDE.md"
fi
if [[ -x "device/lenovo/kirby/tools/tb321fu_closure_audit_summary_reader.sh" ]]; then
  printf 'audit_summary_reader=device/lenovo/kirby/tools/tb321fu_closure_audit_summary_reader.sh\n'
fi
printf 'device_operation=none\n'
