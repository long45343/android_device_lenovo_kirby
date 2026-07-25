#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_post_source_gki_hardening_closure_audit.sh [options]

Options:
  --artifact-dir DIR              Output audit directory.
  --source-gki-promotion PATH     M8.601 promotion record file or directory.
  --safe-path-artifact DIR        Slot-B Recovery / boot-chain safe-path
                                  preservation artifact.
  --prime-artifact DIR            Prime post-source-GKI playback artifact.
                                  Repeat to cover streaming and downloaded.
  --drminfo-artifact DIR          DRM Info post-source-GKI visual artifact.
  --location-artifact DIR         GPS-less network/fused location artifact.
  --google-play-artifact DIR      Google Play language/install/update closure
                                  artifact.
  --power-artifact DIR            Power/thermal/charging/suspend artifact.
                                  Repeat for multiple scenarios.
  --practical-apps-artifact DIR   Practical-app post-source-GKI artifact.
                                  Repeat for multiple packages/scenarios.
  --gate7-artifact PATH           Final Gate 7 all-pass audit artifact.
  --dry-run                       Print the planned offline audit only.
  -h, --help                      Show this help.

This is an offline evidence-closure audit. It does not use adb, fastboot,
launch apps, build, flash, reboot, modify device state, wipe data, or inspect
userdata. Missing or indirect evidence is reported as pending, not pass.
USAGE
}

artifact_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_hardening_closure_audit_$(date +%Y%m%d_%H%M%S)"
source_gki_promotion="/mnt/ssd2/tb321fu_image_backups/source_gki_phase_command_plan_m8598_20260713_061344/phase1_pipeline_harness_retry2_20260713_105202/promotion_record_after_human/promotion.md"
expected_closure_schema="post_source_gki_closure_packet_m8825"
gate7_artifact=""
dry_run=0
prime_artifacts=()
safe_path_artifacts=()
drminfo_artifacts=()
location_artifacts=()
google_play_artifacts=()
power_artifacts=()
practical_apps_artifacts=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --source-gki-promotion)
      source_gki_promotion="${2:?missing value for --source-gki-promotion}"
      shift 2
      ;;
    --safe-path-artifact)
      safe_path_artifacts+=("${2:?missing value for --safe-path-artifact}")
      shift 2
      ;;
    --prime-artifact)
      prime_artifacts+=("${2:?missing value for --prime-artifact}")
      shift 2
      ;;
    --drminfo-artifact)
      drminfo_artifacts+=("${2:?missing value for --drminfo-artifact}")
      shift 2
      ;;
    --location-artifact)
      location_artifacts+=("${2:?missing value for --location-artifact}")
      shift 2
      ;;
    --google-play-artifact)
      google_play_artifacts+=("${2:?missing value for --google-play-artifact}")
      shift 2
      ;;
    --power-artifact)
      power_artifacts+=("${2:?missing value for --power-artifact}")
      shift 2
      ;;
    --practical-apps-artifact)
      practical_apps_artifacts+=("${2:?missing value for --practical-apps-artifact}")
      shift 2
      ;;
    --gate7-artifact)
      gate7_artifact="${2:?missing value for --gate7-artifact}"
      shift 2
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

if (( dry_run )); then
  cat <<EOF
dry_run=1
artifact_dir=${artifact_dir}
source_gki_promotion=${source_gki_promotion}
expected_closure_schema=${expected_closure_schema}
safe_path_artifacts=${#safe_path_artifacts[@]}
prime_artifacts=${#prime_artifacts[@]}
drminfo_artifacts=${#drminfo_artifacts[@]}
location_artifacts=${#location_artifacts[@]}
google_play_artifacts=${#google_play_artifacts[@]}
power_artifacts=${#power_artifacts[@]}
practical_apps_artifacts=${#practical_apps_artifacts[@]}
gate7_artifact=${gate7_artifact:-}
device_operation=none
EOF
  exit 0
fi

mkdir -p "${artifact_dir}"

requirements_tsv="${artifact_dir}/requirements.tsv"
summary_file="${artifact_dir}/summary.txt"
details_file="${artifact_dir}/audit_details.txt"
schema_roots_tsv="${artifact_dir}/schema_roots.tsv"
next_actions_tsv="${artifact_dir}/next_actions.tsv"
blocking_next_actions_tsv="${artifact_dir}/blocking_next_actions.tsv"

status_rank() {
  case "$1" in
    fail) printf '3\n' ;;
    pending) printf '2\n' ;;
    pass) printf '1\n' ;;
    *) printf '2\n' ;;
  esac
}

worst_status() {
  local current="pass"
  local next
  for next in "$@"; do
    if (( $(status_rank "${next}") > $(status_rank "${current}") )); then
      current="${next}"
    fi
  done
  printf '%s\n' "${current}"
}

record_req() {
  local item="$1"
  local status="$2"
  local evidence="$3"
  local note="$4"
  printf '%s\t%s\t%s\t%s\n' "${item}" "${status}" "${evidence}" "${note}" >>"${requirements_tsv}"
}

read_kv_from_files() {
  local key="$1"
  shift
  local file
  for file in "$@"; do
    if [[ -f "${file}" ]]; then
      sed -n "s/^${key}=//p" "${file}" | tail -n 1
    fi
  done | tail -n 1
}

collect_artifact_roots() {
  local seen="|"
  local artifact
  for artifact in \
    "${safe_path_artifacts[@]}" \
    "${prime_artifacts[@]}" \
    "${drminfo_artifacts[@]}" \
    "${location_artifacts[@]}" \
    "${google_play_artifacts[@]}" \
    "${power_artifacts[@]}" \
    "${practical_apps_artifacts[@]}" \
    "${gate7_artifact:-}"; do
    [[ -n "${artifact}" ]] || continue
    local root
    if [[ -d "${artifact}" ]]; then
      if [[ -f "${artifact}/SCHEMA.md" ]]; then
        root="${artifact}"
      elif [[ -f "$(dirname "${artifact}")/SCHEMA.md" ]]; then
        root="$(dirname "${artifact}")"
      else
        root="${artifact}"
      fi
    else
      root="$(dirname "${artifact}")"
    fi
    if [[ "${seen}" != *"|${root}|"* ]]; then
      printf '%s\n' "${root}"
      seen="${seen}${root}|"
    fi
  done
}

schema_root_statuses() {
  local root
  local first="1"
  while IFS= read -r root; do
    [[ -n "${root}" ]] || continue
    local schema_file="${root}/SCHEMA.md"
    local schema_value="missing"
    local schema_status="pending"
    if [[ -f "${schema_file}" ]]; then
      schema_value="$(sed -n 's/^schema=//p' "${schema_file}" | tail -n 1)"
      if [[ "${schema_value}" == "${expected_closure_schema}" ]]; then
        schema_status="pass"
      fi
    fi
    if [[ "${first}" != "1" ]]; then
      printf ','
    fi
    first="0"
    printf '%s:%s:%s' "${root}" "${schema_status}" "${schema_value}"
  done < <(collect_artifact_roots)
  printf '\n'
}

write_schema_roots_tsv() {
  {
    printf 'root\tstatus\tschema\tneeds_schema_file\n'
    local root
    while IFS= read -r root; do
      [[ -n "${root}" ]] || continue
      local schema_file="${root}/SCHEMA.md"
      local schema_value="missing"
      local schema_status="pending"
      if [[ -f "${schema_file}" ]]; then
        schema_value="$(sed -n 's/^schema=//p' "${schema_file}" | tail -n 1)"
        if [[ "${schema_value}" == "${expected_closure_schema}" ]]; then
          schema_status="pass"
        fi
      fi
      printf '%s\t%s\t%s\t1\n' "${root}" "${schema_status}" "${schema_value}"
    done < <(collect_artifact_roots)
  } >"${schema_roots_tsv}"
}

next_action_fields() {
  local item="$1"
  local section preferred action
  section="manual_review"
  preferred="review_requirements_tsv"
  action="review the requirement note and provide field-explicit closure evidence"

  case "${item}" in
    source_gki_baseline_promoted)
      section="external_baseline_decision"
      preferred="--source-gki-promotion"
      action="provide the M8.601 source-GKI promotion record or explicit baseline-decision artifact"
      ;;
    closure_packet_schema)
      section="packet_root"
      preferred="SCHEMA.md"
      action="use a current closure packet root with schema=post_source_gki_closure_packet_m8825"
      ;;
    slot_b_recovery_safe_path_preserved)
      section="safe_path/"
      preferred="human_safe_path_result.env"
      action="copy reviewed safe-path closure evidence into safe_path/"
      ;;
    prime_protected_playback_streaming|prime_streaming_*|prime_unknown_*|prime_artifact_exists)
      section="prime_streaming/"
      preferred="human_playback_result.env"
      action="provide non-root foreground HD-capable streaming Prime playback with visible video/audio and stable exit/navigation"
      ;;
    prime_protected_playback_downloaded|prime_downloaded_*|prime_new-download_*)
      section="prime_downloaded/"
      preferred="human_playback_result.env"
      action="provide non-root foreground downloaded or new-download Prime playback with visible video/audio and stable exit/navigation"
      ;;
    prime_protected_playback_overall)
      section="prime_streaming/ and prime_downloaded/"
      preferred="human_playback_result.env"
      action="make both Prime streaming and downloaded/new-download artifacts pass; every supplied Prime artifact must be complete"
      ;;
    drminfo_visual_report)
      section="drminfo/"
      preferred="human_visual_confirmation_template.env"
      action="copy reviewed DRM Info visual/report confirmation into drminfo/"
      ;;
    gpsless_network_fused_location)
      section="location/"
      preferred="human_location_closure_result.env"
      action="copy source-GKI GPS-less Maps/network/fused location closure evidence into location/"
      ;;
    google_play_language_install_update)
      section="google_play_language_install_update/"
      preferred="human_play_result_template.env"
      action="copy Google Play Japanese UI, new-install, and real installed-app update evidence into google_play_language_install_update/"
      ;;
    power_thermal_charging_suspend_resume)
      section="power_thermal/"
      preferred="human_closure_result.env"
      action="copy reviewed baseline, thermal, charging, suspend/resume, folio, and no-regression evidence into power_thermal/"
      ;;
    representative_practical_apps)
      section="practical_apps/"
      preferred="practical_apps_closure_result.env"
      action="copy reviewed representative practical-app, USB-DAC audio, USB mouse, USB keyboard, USB storage, Bluetooth HFP voice, and no-regression evidence into practical_apps/"
      ;;
    strict_gate7_all_pass)
      section="gate7/"
      preferred="Gate 7 all-pass auditor output or final_gate7_result.env"
      action="copy strict Gate 7 all-pass output with closure_status=pass, all_pass=yes, Bluetooth HFP/USB workflow fields, M8.813 observed-contract review fields, summary_failures=0, and summary_pending=0 into gate7/"
      ;;
  esac

  printf '%s\t%s\t%s\n' "${section}" "${preferred}" "${action}"
}

write_next_actions_tsv() {
  {
    printf 'item\tstatus\tpacket_section\tpreferred_transfer\tnext_action\n'
    local item status evidence note fields
    while IFS=$'\t' read -r item status evidence note; do
      [[ "${item}" != "item" ]] || continue
      fields="$(next_action_fields "${item}")"
      printf '%s\t%s\t%s\n' "${item}" "${status}" "${fields}"
    done <"${requirements_tsv}"
  } >"${next_actions_tsv}"
}

write_blocking_next_actions_tsv() {
  {
    printf 'item\tstatus\tpacket_section\tpreferred_transfer\tnext_action\n'
    local item status section preferred action
    while IFS=$'\t' read -r item status section preferred action; do
      [[ "${item}" != "item" ]] || continue
      case "${status}" in
        pending|fail)
          printf '%s\t%s\t%s\t%s\t%s\n' "${item}" "${status}" "${section}" "${preferred}" "${action}"
          ;;
      esac
    done <"${next_actions_tsv}"
  } >"${blocking_next_actions_tsv}"
}

find_first_file() {
  local dir="$1"
  local name="$2"
  if [[ -d "${dir}" ]]; then
    find "${dir}" -maxdepth 5 -type f -name "${name}" 2>/dev/null | sort | head -n 1
  fi
}

find_summary_files() {
  local dir="$1"
  if [[ -d "${dir}" ]]; then
    find "${dir}" -maxdepth 5 -type f \
      \( -name 'summary.txt' -o -name '*summary*.txt' -o -name '*result*.env' -o -name '*template*.env' -o -name '*template*.txt' \) \
      2>/dev/null | sort
  fi
}

is_yes() {
  case "$1" in
    yes|YES|Yes|pass|PASS|Pass|1|true|TRUE)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_no() {
  case "$1" in
    no|NO|No|0|false|FALSE|none|not_seen|not-seen)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_positive_integer() {
  [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

is_nonnegative_integer() {
  [[ "$1" =~ ^[0-9]+$ ]]
}

is_integer_range() {
  local value="$1"
  local minimum="$2"
  local maximum="$3"
  [[ "${value}" =~ ^[0-9]+$ ]] &&
    ((value >= minimum && value <= maximum))
}

is_two_csv_integers_range() {
  local value="$1"
  local minimum="$2"
  local maximum="$3"
  local item
  local items=()
  IFS=, read -r -a items <<<"${value}"
  [[ "${#items[@]}" == "2" ]] || return 1
  for item in "${items[@]}"; do
    is_integer_range "${item}" "${minimum}" "${maximum}" || return 1
  done
}

is_two_supported_guard_clear_reasons() {
  local value="$1"
  local reason
  local reasons=()
  IFS=, read -r -a reasons <<<"${value}"
  [[ "${#reasons[@]}" == "2" ]] || return 1
  for reason in "${reasons[@]}"; do
    case "${reason}" in
      consistent_fresh_protected_pipeline|unprotected_target) ;;
      *) return 1 ;;
    esac
  done
}

is_observed_value() {
  [[ -n "$1" ]] &&
    [[ ! "$1" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]]
}

root_enabled_value() {
  case "$1" in
    root|rooted|enabled|on|adb_root|adb-root|service.adb.root=1|1|true|TRUE|yes|YES|Yes)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

root_disabled_value() {
  case "$1" in
    nonroot|non-root|unroot|unrooted|disabled|off|adb_unroot|adb-unroot|service.adb.root=0|0|false|FALSE|no|NO|No)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

prime_runtime_contract_pass() {
  local files=("$@")
  local artifact preflight foreground evidence_use classification protected_count
  local expected_runtime foreground_derivation acceptance_basis adb_root
  local player_first player_last during_player exit_time video_count
  local commit_before commit_after commit_pairing machine_transition adb_loss
  local boot_changed sf_changed composer_changed system_server_changed
  local buffer_trace exemption_enabled exemption_count
  local exit_guard preclear_before preclear_after preclear_pairing guard_clear guard_overrun
  local drm_import_fail create_fb_fail dma_map_fail atomic_fail
  local secure_decoder_count widevine_l1_count player_surface_count
  local fully_downloaded_count streaming_delivery_count playback_mode
  local poweron_commit_admission poweron_max_suppressed poweron_arm poweron_suppress
  local poweron_clear poweron_target_mismatch poweron_phase_offset poweron_security_mismatch
  local poweron_overrun poweron_completed poweron_frames poweron_max_final
  local poweron_reasons poweron_incomplete poweron_derivation authoritative_restart
  local focused_fatal_reset exact_cycles exact_forward exact_backward exact_sleep_wake
  local exact_player_focus exact_ordered exact_seek_positions exact_seek_patterns
  local exact_forward_labels

  artifact="$(read_kv_from_files runtime_evidence_artifact_observed "${files[@]}")"
  preflight="$(read_kv_from_files runtime_preflight_status_observed "${files[@]}")"
  foreground="$(read_kv_from_files runtime_foreground_status_observed "${files[@]}")"
  evidence_use="$(read_kv_from_files runtime_evidence_use_observed "${files[@]}")"
  classification="$(read_kv_from_files runtime_collector_classification_observed "${files[@]}")"
  protected_count="$(read_kv_from_files runtime_protected_layer_signal_count_observed "${files[@]}")"

  is_observed_value "${artifact}" || return 1
  [[ "${preflight}" == "pass" ]] || return 1
  [[ "${foreground}" == "prime_foreground" ]] || return 1

  case "${classification}" in
    prime_m8935_posttest_collect_prime_foreground_protected_layer_signal_present)
      [[ "${evidence_use}" == "human_playback_diagnostic_candidate" ]] &&
        is_positive_integer "${protected_count}"
      ;;
    prime_m8952_crash_watch_player_exit_live_collect)
      expected_runtime="$(read_kv_from_files runtime_expected_runtime_observed "${files[@]}")"
      foreground_derivation="$(read_kv_from_files runtime_foreground_derivation_observed "${files[@]}")"
      acceptance_basis="$(read_kv_from_files runtime_closure_acceptance_basis_observed "${files[@]}")"
      adb_root="$(read_kv_from_files runtime_adb_root_observed "${files[@]}")"
      player_first="$(read_kv_from_files runtime_player_first_seen_time_observed "${files[@]}")"
      player_last="$(read_kv_from_files runtime_player_last_seen_time_observed "${files[@]}")"
      during_player="$(read_kv_from_files runtime_during_player_collected_observed "${files[@]}")"
      exit_time="$(read_kv_from_files runtime_exit_detected_time_observed "${files[@]}")"
      video_count="$(read_kv_from_files runtime_video_layer_trace_signal_count_observed "${files[@]}")"
      commit_before="$(read_kv_from_files runtime_commit_before_signal_count_observed "${files[@]}")"
      commit_after="$(read_kv_from_files runtime_commit_after_signal_count_observed "${files[@]}")"
      commit_pairing="$(read_kv_from_files runtime_commit_pairing_observed "${files[@]}")"
      machine_transition="$(read_kv_from_files runtime_machine_transition_classification_observed "${files[@]}")"
      adb_loss="$(read_kv_from_files runtime_adb_loss_seen_observed "${files[@]}")"
      boot_changed="$(read_kv_from_files runtime_boot_id_changed_observed "${files[@]}")"
      sf_changed="$(read_kv_from_files runtime_surfaceflinger_pid_changed_observed "${files[@]}")"
      composer_changed="$(read_kv_from_files runtime_composer_pid_changed_observed "${files[@]}")"
      system_server_changed="$(read_kv_from_files runtime_system_server_pid_changed_observed "${files[@]}")"
      buffer_trace="$(read_kv_from_files runtime_buffer_trace_observed "${files[@]}")"
      exemption_enabled="$(read_kv_from_files runtime_secure_video_exempt_client_fallback_observed "${files[@]}")"
      exemption_count="$(read_kv_from_files runtime_secure_video_exempt_signal_count_observed "${files[@]}")"

      [[ "${evidence_use}" == "diagnostic_crash_rootcause_only" ]] &&
        [[ "${foreground_derivation}" == "m8952_player_seen_during_player_and_clean_exit" ]] &&
        [[ "${adb_root}" == "disabled" ]] &&
        is_observed_value "${player_first}" &&
        is_observed_value "${player_last}" &&
        [[ "${during_player}" == "1" ]] &&
        is_observed_value "${exit_time}" &&
        [[ "${adb_loss}" == "0" ]] &&
        [[ "${boot_changed}" == "0" ]] &&
        [[ "${sf_changed}" == "0" ]] &&
        [[ "${composer_changed}" == "0" ]] &&
        [[ "${system_server_changed}" == "0" ]] || return 1

      if [[ "${expected_runtime}" == "m9010" ||
            "${expected_runtime}" == "m9042" ||
            "${expected_runtime}" == "m9053" ||
            "${expected_runtime}" == "m9088" ||
            "${expected_runtime}" == "m9245" ]]; then
        [[ "${machine_transition}" == "display_power_transition_without_detected_restart" ]] || return 1
      else
        [[ "${machine_transition}" == "no_reboot_restart_or_display_poweroff_signal" ]] || return 1
      fi

      case "${expected_runtime}" in
        m8973)
          [[ "${acceptance_basis}" == "m8973_paired_watch_invariants" ]] &&
            is_positive_integer "${protected_count}" &&
            is_positive_integer "${video_count}" &&
            is_positive_integer "${commit_before}" &&
            [[ "${commit_before}" == "${commit_after}" ]] &&
            [[ "${commit_pairing}" == "matched_positive" ]] &&
            [[ "${buffer_trace}" == "1" ]] &&
            [[ "${exemption_enabled}" == "1" ]] &&
            is_nonnegative_integer "${exemption_count}"
          ;;
        m8985)
          exit_guard="$(read_kv_from_files runtime_secure_video_exit_target_guard_observed "${files[@]}")"
          preclear_before="$(read_kv_from_files runtime_secure_exit_preclear_before_signal_count_observed "${files[@]}")"
          preclear_after="$(read_kv_from_files runtime_secure_exit_preclear_after_signal_count_observed "${files[@]}")"
          preclear_pairing="$(read_kv_from_files runtime_secure_exit_preclear_pairing_observed "${files[@]}")"
          guard_clear="$(read_kv_from_files runtime_secure_exit_guard_clear_signal_count_observed "${files[@]}")"
          guard_overrun="$(read_kv_from_files runtime_secure_exit_guard_overrun_signal_count_observed "${files[@]}")"
          drm_import_fail="$(read_kv_from_files runtime_drm_prime_fd_to_handle_failure_count_observed "${files[@]}")"
          create_fb_fail="$(read_kv_from_files runtime_create_fb_id_failure_count_observed "${files[@]}")"
          dma_map_fail="$(read_kv_from_files runtime_dma_buf_map_attachment_failure_count_observed "${files[@]}")"
          atomic_fail="$(read_kv_from_files runtime_atomic_commit_failure_count_observed "${files[@]}")"
          secure_decoder_count="$(read_kv_from_files runtime_secure_decoder_signal_count_observed "${files[@]}")"
          widevine_l1_count="$(read_kv_from_files runtime_widevine_l1_signal_count_observed "${files[@]}")"
          player_surface_count="$(read_kv_from_files runtime_player_surface_signal_count_observed "${files[@]}")"
          fully_downloaded_count="$(read_kv_from_files runtime_fully_downloaded_signal_count_observed "${files[@]}")"
          playback_mode="$(read_kv_from_files playback_mode "${files[@]}")"

          [[ "${acceptance_basis}" == "m8985_secure_exit_guard_invariants" ]] &&
            [[ "${protected_count}" == "0" ]] &&
            [[ "${video_count}" == "0" ]] &&
            [[ "${buffer_trace}" == "0" ]] &&
            [[ "${exemption_enabled}" == "0" ]] &&
            [[ "${exit_guard}" == "1" ]] &&
            is_positive_integer "${preclear_before}" &&
            [[ "${preclear_before}" == "${preclear_after}" ]] &&
            [[ "${preclear_pairing}" == "matched_positive" ]] &&
            is_positive_integer "${guard_clear}" &&
            [[ "${guard_overrun}" == "0" ]] &&
            [[ "${drm_import_fail}" == "0" ]] &&
            [[ "${create_fb_fail}" == "0" ]] &&
            [[ "${dma_map_fail}" == "0" ]] &&
            [[ "${atomic_fail}" == "0" ]] &&
            is_positive_integer "${secure_decoder_count}" &&
            is_positive_integer "${widevine_l1_count}" &&
            is_positive_integer "${player_surface_count}" || return 1

          case "${playback_mode}" in
            downloaded|new-download)
              is_positive_integer "${fully_downloaded_count}"
              ;;
            streaming)
              [[ "${fully_downloaded_count}" == "0" ]]
              ;;
            *)
              return 1
              ;;
          esac
          ;;
        m9010|m9042|m9053|m9088|m9245)
          local expected_acceptance_basis expected_exemption_enabled
          local security_mismatch_max final_frame_max
          local sf_disable suppress_protected_rgb protected_rgb_suppression
          local service_sf_present_timestamp tb321fu_present_fence_unreliable
          local invalid_present_fence_count bad_display_signal_count
          local prepare_trace gpu_only_fallback rgb_hole_punch gpu_only_count
          local resource_prepare_error14

          exit_guard="$(read_kv_from_files runtime_secure_video_exit_target_guard_observed "${files[@]}")"
          preclear_before="$(read_kv_from_files runtime_secure_exit_preclear_before_signal_count_observed "${files[@]}")"
          preclear_after="$(read_kv_from_files runtime_secure_exit_preclear_after_signal_count_observed "${files[@]}")"
          preclear_pairing="$(read_kv_from_files runtime_secure_exit_preclear_pairing_observed "${files[@]}")"
          guard_clear="$(read_kv_from_files runtime_secure_exit_guard_clear_signal_count_observed "${files[@]}")"
          guard_overrun="$(read_kv_from_files runtime_secure_exit_guard_overrun_signal_count_observed "${files[@]}")"
          drm_import_fail="$(read_kv_from_files runtime_drm_prime_fd_to_handle_failure_count_observed "${files[@]}")"
          create_fb_fail="$(read_kv_from_files runtime_create_fb_id_failure_count_observed "${files[@]}")"
          dma_map_fail="$(read_kv_from_files runtime_dma_buf_map_attachment_failure_count_observed "${files[@]}")"
          atomic_fail="$(read_kv_from_files runtime_atomic_commit_failure_count_observed "${files[@]}")"
          secure_decoder_count="$(read_kv_from_files runtime_secure_decoder_signal_count_observed "${files[@]}")"
          widevine_l1_count="$(read_kv_from_files runtime_widevine_l1_signal_count_observed "${files[@]}")"
          player_surface_count="$(read_kv_from_files runtime_player_surface_signal_count_observed "${files[@]}")"
          fully_downloaded_count="$(read_kv_from_files runtime_fully_downloaded_signal_count_observed "${files[@]}")"
          streaming_delivery_count="$(read_kv_from_files runtime_streaming_delivery_signal_count_observed "${files[@]}")"
          playback_mode="$(read_kv_from_files playback_mode "${files[@]}")"
          poweron_commit_admission="$(read_kv_from_files runtime_poweron_guard_commit_admission_observed "${files[@]}")"
          poweron_max_suppressed="$(read_kv_from_files runtime_poweron_guard_max_suppressed_frames_observed "${files[@]}")"
          poweron_arm="$(read_kv_from_files runtime_poweron_guard_arm_signal_count_observed "${files[@]}")"
          poweron_suppress="$(read_kv_from_files runtime_poweron_guard_suppress_signal_count_observed "${files[@]}")"
          poweron_clear="$(read_kv_from_files runtime_poweron_guard_clear_signal_count_observed "${files[@]}")"
          poweron_target_mismatch="$(read_kv_from_files runtime_poweron_guard_target_mismatch_signal_count_observed "${files[@]}")"
          poweron_phase_offset="$(read_kv_from_files runtime_poweron_guard_target_phase_offset_signal_count_observed "${files[@]}")"
          poweron_security_mismatch="$(read_kv_from_files runtime_poweron_guard_security_mismatch_signal_count_observed "${files[@]}")"
          poweron_overrun="$(read_kv_from_files runtime_poweron_guard_overrun_force_clear_signal_count_observed "${files[@]}")"
          poweron_completed="$(read_kv_from_files runtime_poweron_guard_completed_wake_count_observed "${files[@]}")"
          poweron_frames="$(read_kv_from_files runtime_poweron_guard_final_suppressed_frames_csv_observed "${files[@]}")"
          poweron_max_final="$(read_kv_from_files runtime_poweron_guard_max_final_suppressed_frames_observed "${files[@]}")"
          poweron_reasons="$(read_kv_from_files runtime_poweron_guard_clear_reasons_csv_observed "${files[@]}")"
          poweron_incomplete="$(read_kv_from_files runtime_poweron_guard_incomplete_arm_count_observed "${files[@]}")"
          poweron_derivation="$(read_kv_from_files runtime_poweron_guard_metrics_derivation_observed "${files[@]}")"
          authoritative_restart="$(read_kv_from_files runtime_authoritative_reboot_or_restart_detected_observed "${files[@]}")"
          focused_fatal_reset="$(read_kv_from_files runtime_focused_fatal_reset_signal_count_observed "${files[@]}")"
          exact_cycles="$(read_kv_from_files runtime_exact_reproducer_completed_cycle_count_observed "${files[@]}")"
          exact_forward="$(read_kv_from_files runtime_exact_reproducer_forward_seek_count_observed "${files[@]}")"
          exact_backward="$(read_kv_from_files runtime_exact_reproducer_backward_seek_count_observed "${files[@]}")"
          exact_sleep_wake="$(read_kv_from_files runtime_exact_reproducer_sleep_wake_count_observed "${files[@]}")"
          exact_player_focus="$(read_kv_from_files runtime_exact_reproducer_player_focus_after_wake_count_observed "${files[@]}")"
          exact_ordered="$(read_kv_from_files runtime_exact_reproducer_ordered_operation_count_observed "${files[@]}")"
          exact_seek_positions="$(read_kv_from_files runtime_exact_reproducer_seek_position_count_observed "${files[@]}")"
          exact_seek_patterns="$(read_kv_from_files runtime_exact_reproducer_seek_direction_pattern_count_observed "${files[@]}")"
          exact_forward_labels="$(read_kv_from_files runtime_exact_reproducer_forward_seek_label_count_observed "${files[@]}")"

          expected_acceptance_basis="m9010_poweron_commit_admission_exact_x2_invariants"
          expected_exemption_enabled="0"
          security_mismatch_max=2
          final_frame_max=4
          case "${expected_runtime}" in
            m9042)
              expected_acceptance_basis="m9042_poweron_commit_admission_secure_video_exempt_client_fallback_exact_x2_invariants"
              expected_exemption_enabled="1"
              ;;
            m9053)
              expected_acceptance_basis="m9053_protected_rgb_gpu_target_suppression_poweron_exact_x2_invariants"
              expected_exemption_enabled="1"
              security_mismatch_max=36
              final_frame_max=18
              ;;
            m9088)
              expected_acceptance_basis="m9088_present_fence_disabled_protected_rgb_gpu_target_suppression_poweron_exact_x2_invariants"
              expected_exemption_enabled="1"
              security_mismatch_max=36
              final_frame_max=18
              ;;
            m9245)
              expected_acceptance_basis="m9245_protected_client_target_rebaseline_poweron_exact_x2_invariants"
              expected_exemption_enabled="1"
              security_mismatch_max=36
              final_frame_max=18
              ;;
          esac

          if [[ "${expected_runtime}" == "m9053" || "${expected_runtime}" == "m9088" ]]; then
            sf_disable="$(read_kv_from_files runtime_sf_disable_protected_client_target_observed "${files[@]}")"
            suppress_protected_rgb="$(read_kv_from_files runtime_suppress_protected_rgb_gpu_target_observed "${files[@]}")"
            protected_rgb_suppression="$(read_kv_from_files runtime_protected_rgb_gpu_target_suppression_signal_count_observed "${files[@]}")"
            [[ "${sf_disable}" == "1" ]] &&
              [[ "${suppress_protected_rgb}" == "1" ]] || return 1
            if [[ "${expected_runtime}" == "m9053" ]]; then
              is_positive_integer "${protected_rgb_suppression}" || return 1
            else
              is_nonnegative_integer "${protected_rgb_suppression}" || return 1
            fi
          fi

          if [[ "${expected_runtime}" == "m9245" ]]; then
            sf_disable="$(read_kv_from_files runtime_sf_disable_protected_client_target_observed "${files[@]}")"
            suppress_protected_rgb="$(read_kv_from_files runtime_suppress_protected_rgb_gpu_target_observed "${files[@]}")"
            protected_rgb_suppression="$(read_kv_from_files runtime_protected_rgb_gpu_target_suppression_signal_count_observed "${files[@]}")"
            service_sf_present_timestamp="$(read_kv_from_files runtime_service_sf_present_timestamp_observed "${files[@]}")"
            tb321fu_present_fence_unreliable="$(read_kv_from_files runtime_tb321fu_present_fence_unreliable_observed "${files[@]}")"
            prepare_trace="$(read_kv_from_files runtime_prepare_trace_observed "${files[@]}")"
            gpu_only_fallback="$(read_kv_from_files runtime_secure_video_gpu_only_sde_fallback_observed "${files[@]}")"
            rgb_hole_punch="$(read_kv_from_files runtime_secure_video_rgb_hole_punch_hint_observed "${files[@]}")"
            gpu_only_count="$(read_kv_from_files runtime_gpu_only_fallback_signal_count_observed "${files[@]}")"
            resource_prepare_error14="$(read_kv_from_files runtime_resource_prepare_error14_count_observed "${files[@]}")"
            invalid_present_fence_count="$(read_kv_from_files runtime_invalid_present_fence_count_observed "${files[@]}")"
            bad_display_signal_count="$(read_kv_from_files runtime_bad_display_signal_count_observed "${files[@]}")"
            [[ "${sf_disable}" == "0" ]] &&
              [[ "${suppress_protected_rgb}" == "0" ]] &&
              [[ "${protected_rgb_suppression}" == "0" ]] &&
              [[ "${service_sf_present_timestamp}" == "0" ]] &&
              [[ "${tb321fu_present_fence_unreliable}" == "1" ]] &&
              [[ "${prepare_trace}" == "0" ]] &&
              [[ "${gpu_only_fallback}" == "0" ]] &&
              [[ "${rgb_hole_punch}" == "0" ]] &&
              [[ "${gpu_only_count}" == "0" ]] &&
              [[ "${resource_prepare_error14}" == "0" ]] &&
              [[ "${invalid_present_fence_count}" == "0" ]] &&
              [[ "${bad_display_signal_count}" == "0" ]] || return 1
          fi

          if [[ "${expected_runtime}" == "m9088" ]]; then
            service_sf_present_timestamp="$(read_kv_from_files runtime_service_sf_present_timestamp_observed "${files[@]}")"
            tb321fu_present_fence_unreliable="$(read_kv_from_files runtime_tb321fu_present_fence_unreliable_observed "${files[@]}")"
            invalid_present_fence_count="$(read_kv_from_files runtime_invalid_present_fence_count_observed "${files[@]}")"
            bad_display_signal_count="$(read_kv_from_files runtime_bad_display_signal_count_observed "${files[@]}")"
            [[ "${service_sf_present_timestamp}" == "0" ]] &&
              [[ "${tb321fu_present_fence_unreliable}" == "1" ]] &&
              [[ "${invalid_present_fence_count}" == "0" ]] &&
              [[ "${bad_display_signal_count}" == "0" ]] || return 1
          fi

          [[ "${acceptance_basis}" == "${expected_acceptance_basis}" ]] &&
            [[ "${protected_count}" == "0" ]] &&
            [[ "${video_count}" == "0" ]] &&
            [[ "${commit_before}" == "0" ]] &&
            [[ "${commit_after}" == "0" ]] &&
            [[ "${commit_pairing}" == "diagnostic_not_matched" ]] &&
            [[ "${buffer_trace}" == "0" ]] &&
            [[ "${exemption_enabled}" == "${expected_exemption_enabled}" ]] &&
            [[ "${exit_guard}" == "1" ]] &&
            is_positive_integer "${preclear_before}" &&
            [[ "${preclear_before}" == "${preclear_after}" ]] &&
            [[ "${preclear_pairing}" == "matched_positive" ]] &&
            is_positive_integer "${guard_clear}" &&
            [[ "${guard_overrun}" == "0" ]] &&
            [[ "${drm_import_fail}" == "0" ]] &&
            [[ "${create_fb_fail}" == "0" ]] &&
            [[ "${dma_map_fail}" == "0" ]] &&
            [[ "${atomic_fail}" == "0" ]] &&
            is_positive_integer "${secure_decoder_count}" &&
            is_positive_integer "${player_surface_count}" &&
            [[ "${poweron_commit_admission}" == "1" ]] &&
            [[ "${poweron_max_suppressed}" == "18" ]] &&
            [[ "${poweron_arm}" == "2" ]] &&
            [[ "${poweron_clear}" == "2" ]] &&
            [[ "${poweron_target_mismatch}" == "0" ]] &&
            is_positive_integer "${poweron_phase_offset}" &&
            is_integer_range "${poweron_security_mismatch}" 0 "${security_mismatch_max}" &&
            [[ "${poweron_overrun}" == "0" ]] &&
            [[ "${poweron_completed}" == "2" ]] &&
            [[ "${poweron_incomplete}" == "0" ]] &&
            is_observed_value "${poweron_derivation}" &&
            [[ "${authoritative_restart}" == "0" ]] &&
            [[ "${focused_fatal_reset}" == "0" ]] &&
            [[ "${exact_cycles}" == "2" ]] &&
            [[ "${exact_forward}" == "6" ]] &&
            [[ "${exact_backward}" == "6" ]] &&
            [[ "${exact_sleep_wake}" == "2" ]] &&
            [[ "${exact_player_focus}" == "2" ]] &&
            [[ "${exact_ordered}" == "2" ]] || return 1

          if [[ "${expected_runtime}" == "m9245" ]]; then
            [[ "${poweron_suppress}" == "0" ]] &&
              [[ "${poweron_frames}" == "0,0" ]] &&
              [[ "${poweron_max_final}" == "0" ]] &&
              [[ "${poweron_reasons}" == "unprotected_target,unprotected_target" ]] || return 1
          else
            is_positive_integer "${poweron_suppress}" &&
              is_two_csv_integers_range "${poweron_frames}" 1 "${final_frame_max}" &&
              is_integer_range "${poweron_max_final}" 1 "${final_frame_max}" &&
              is_two_supported_guard_clear_reasons "${poweron_reasons}" &&
              [[ "${exact_seek_positions}" == "12" ]] &&
              [[ "${exact_seek_patterns}" == "2" ]] &&
              [[ "${exact_forward_labels}" == "6" ]] || return 1
          fi

          if [[ "${expected_exemption_enabled}" == "1" ]]; then
            is_nonnegative_integer "${exemption_count}" || return 1
          else
            [[ "${exemption_count}" == "0" ]] || return 1
          fi

          case "${playback_mode}" in
            downloaded|new-download)
              is_positive_integer "${widevine_l1_count}" &&
                is_positive_integer "${fully_downloaded_count}" &&
                [[ "${streaming_delivery_count}" == "0" ]]
              ;;
            streaming)
              is_nonnegative_integer "${widevine_l1_count}" &&
                [[ "${fully_downloaded_count}" == "0" ]] &&
                is_positive_integer "${streaming_delivery_count}"
              ;;
            *)
              return 1
              ;;
          esac
          ;;
        *)
          return 1
          ;;
      esac
      ;;
    *)
      return 1
      ;;
  esac
}

audit_source_gki() {
  local baseline_marker_regex
  baseline_marker_regex='source-GKI|source_gki|acceptance.*promotable|source_gki_acceptance_promotable|closure_baseline_promoted[[:space:]]*=[[:space:]]*(pass|yes|true|1)|baseline_closure_decision[[:space:]]*=[[:space:]]*(pass|yes|true|1)|commercial_quality_baseline_decision[[:space:]]*=[[:space:]]*(pass|yes|true|1)|baseline_decision[[:space:]]*=[[:space:]]*(pass|yes|true|1)'

  if [[ -f "${source_gki_promotion}" ]]; then
    if grep -Eiq "${baseline_marker_regex}" "${source_gki_promotion}"; then
      record_req "source_gki_baseline_promoted" "pass" "${source_gki_promotion}" "source-GKI promotion or explicit baseline decision marker exists"
    else
      record_req "source_gki_baseline_promoted" "pending" "${source_gki_promotion}" "promotion/decision file exists but expected marker was not found"
    fi
  elif [[ -d "${source_gki_promotion}" ]]; then
    if grep -RsiEq "${baseline_marker_regex}" "${source_gki_promotion}"; then
      record_req "source_gki_baseline_promoted" "pass" "${source_gki_promotion}" "source-GKI promotion directory or explicit baseline decision marker exists"
    else
      record_req "source_gki_baseline_promoted" "pending" "${source_gki_promotion}" "promotion/decision directory exists but expected marker was not found"
    fi
  else
    record_req "source_gki_baseline_promoted" "pending" "${source_gki_promotion}" "promotion evidence path is missing"
  fi
}

audit_packet_schema() {
  local roots=()
  local root schema_file schema_value status="pass" artifact_status
  mapfile -t roots < <(collect_artifact_roots)
  if [[ "${#roots[@]}" -eq 0 ]]; then
    record_req "closure_packet_schema" "pending" "" "no closure artifacts supplied"
    return
  fi
  for root in "${roots[@]}"; do
    artifact_status="pending"
    schema_file="${root}/SCHEMA.md"
    if [[ -f "${schema_file}" ]]; then
      schema_value="$(sed -n 's/^schema=//p' "${schema_file}" | tail -n 1)"
      if [[ "${schema_value}" == "${expected_closure_schema}" ]]; then
        artifact_status="pass"
      fi
    fi
    status="$(worst_status "${status}" "${artifact_status}")"
  done
  record_req "closure_packet_schema" "${status}" "${roots[*]}" "requires supplied closure packet roots to carry the expected schema marker when using packet-style artifacts"
}

audit_safe_path() {
  local artifact files closure bundle slot_b_bootable slot_b_slot recovery_adb recovery_adb_serial recovery_battery recovery_battery_state slot_a_boot slot_a_slot slot_a_transport userdata_metadata userdata_metadata_state boot_chain boot_chain_observed slot_b_mutation slot_b_mutation_review status="pass" artifact_status
  if [[ "${#safe_path_artifacts[@]}" -eq 0 ]]; then
    record_req "slot_b_recovery_safe_path_preserved" "pending" "" "no safe-path artifact supplied"
    return
  fi

  for artifact in "${safe_path_artifacts[@]}"; do
    artifact_status="pending"
    if [[ ! -d "${artifact}" ]]; then
      record_req "slot_b_recovery_safe_path_preserved" "fail" "${artifact}" "artifact directory missing"
      return
    fi
    mapfile -t files < <(find_summary_files "${artifact}")
    closure="$(read_kv_from_files closure_status "${files[@]}")"
    bundle="$(read_kv_from_files safe_path_bundle_observed "${files[@]}")"
    slot_b_bootable="$(read_kv_from_files slot_b_recovery_bootable "${files[@]}")"
    slot_b_slot="$(read_kv_from_files slot_b_recovery_slot_observed "${files[@]}")"
    recovery_adb="$(read_kv_from_files recovery_adb_accessible "${files[@]}")"
    recovery_adb_serial="$(read_kv_from_files recovery_adb_serial_observed "${files[@]}")"
    recovery_battery="$(read_kv_from_files recovery_battery_visible "${files[@]}")"
    recovery_battery_state="$(read_kv_from_files recovery_battery_state_observed "${files[@]}")"
    slot_a_boot="$(read_kv_from_files slot_a_android_bootable "${files[@]}")"
    slot_a_slot="$(read_kv_from_files slot_a_android_slot_observed "${files[@]}")"
    slot_a_transport="$(read_kv_from_files slot_a_android_transport_observed "${files[@]}")"
    userdata_metadata="$(read_kv_from_files userdata_metadata_untouched_or_explicitly_approved "${files[@]}")"
    userdata_metadata_state="$(read_kv_from_files userdata_metadata_state_observed "${files[@]}")"
    boot_chain="$(read_kv_from_files no_boot_chain_topology_change "${files[@]}")"
    boot_chain_observed="$(read_kv_from_files boot_chain_topology_check_observed "${files[@]}")"
    slot_b_mutation="$(read_kv_from_files no_unapproved_slot_b_recovery_mutation "${files[@]}")"
    slot_b_mutation_review="$(read_kv_from_files slot_b_recovery_mutation_review_observed "${files[@]}")"
    if [[ "${closure}" == "pass" ]] &&
       [[ -n "${bundle}" ]] &&
       [[ ! "${bundle}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${slot_b_bootable}" &&
       [[ -n "${slot_b_slot}" ]] &&
       [[ ! "${slot_b_slot}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${recovery_adb}" &&
       [[ -n "${recovery_adb_serial}" ]] &&
       [[ ! "${recovery_adb_serial}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${recovery_battery}" &&
       [[ -n "${recovery_battery_state}" ]] &&
       [[ ! "${recovery_battery_state}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${slot_a_boot}" &&
       [[ -n "${slot_a_slot}" ]] &&
       [[ ! "${slot_a_slot}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       [[ -n "${slot_a_transport}" ]] &&
       [[ ! "${slot_a_transport}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${userdata_metadata}" &&
       [[ -n "${userdata_metadata_state}" ]] &&
       [[ ! "${userdata_metadata_state}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${boot_chain}" &&
       [[ -n "${boot_chain_observed}" ]] &&
       [[ ! "${boot_chain_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${slot_b_mutation}" &&
       [[ -n "${slot_b_mutation_review}" ]] &&
       [[ ! "${slot_b_mutation_review}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]]; then
      artifact_status="pass"
    fi
    status="$(worst_status "${status}" "${artifact_status}")"
  done
  record_req "slot_b_recovery_safe_path_preserved" "${status}" "${safe_path_artifacts[*]}" "requires every supplied safe-path artifact to explicitly prove slot-B Recovery, ADB, battery, slot-A boot, userdata/metadata, boot-chain preservation, and observed bundle/slot/transport/battery/invariant values"
}

audit_prime() {
  local streaming="pending"
  local downloaded="pending"
  local all_artifacts_status="pass"
  local any_fail="pass"
  local artifact files playback_mode title_class adb_root restart foreground video audio
  local playback_quality download_quality download_size black noise reboot heat
  local exit_tested exit_method exit_result exit_black exit_noise exit_corruption
  local exit_reboot exit_heat artifact_status

  if [[ "${#prime_artifacts[@]}" -eq 0 ]]; then
    record_req "prime_protected_playback_streaming" "pending" "" "no Prime artifact supplied"
    record_req "prime_protected_playback_downloaded" "pending" "" "no Prime artifact supplied"
    record_req "prime_protected_playback_overall" "pending" "" "no Prime artifact supplied"
    return
  fi

  for artifact in "${prime_artifacts[@]}"; do
    artifact_status="pending"
    if [[ ! -d "${artifact}" ]]; then
      any_fail="fail"
      all_artifacts_status="$(worst_status "${all_artifacts_status}" "fail")"
      record_req "prime_artifact_exists" "fail" "${artifact}" "artifact directory missing"
      continue
    fi
    mapfile -t files < <(find_summary_files "${artifact}")
    playback_mode="$(read_kv_from_files playback_mode "${files[@]}")"
    title_class="$(read_kv_from_files title_class "${files[@]}")"
    adb_root="$(read_kv_from_files adb_root_state_at_playback "${files[@]}")"
    restart="$(read_kv_from_files prime_restarted_after_debug_state_change "${files[@]}")"
    foreground="$(read_kv_from_files prime_foreground_playback "${files[@]}")"
    video="$(read_kv_from_files video_visible "${files[@]}")"
    audio="$(read_kv_from_files audio_present "${files[@]}")"
    playback_quality="$(read_kv_from_files playback_quality_observed "${files[@]}")"
    download_quality="$(read_kv_from_files download_quality_setting_observed "${files[@]}")"
    download_size="$(read_kv_from_files download_size_observed "${files[@]}")"
    black="$(read_kv_from_files black_screen_seen "${files[@]}")"
    noise="$(read_kv_from_files noise_or_static_seen "${files[@]}")"
    reboot="$(read_kv_from_files hang_or_reboot_seen "${files[@]}")"
    heat="$(read_kv_from_files abnormal_heat_seen "${files[@]}")"
    exit_tested="$(read_kv_from_files exit_navigation_tested "${files[@]}")"
    exit_method="$(read_kv_from_files exit_navigation_method_observed "${files[@]}")"
    exit_result="$(read_kv_from_files exit_navigation_result_observed "${files[@]}")"
    exit_black="$(read_kv_from_files exit_navigation_black_screen_seen "${files[@]}")"
    exit_noise="$(read_kv_from_files exit_navigation_noise_or_static_seen "${files[@]}")"
    exit_corruption="$(read_kv_from_files exit_navigation_display_corruption_seen "${files[@]}")"
    exit_reboot="$(read_kv_from_files exit_navigation_hang_or_reboot_seen "${files[@]}")"
    exit_heat="$(read_kv_from_files exit_navigation_abnormal_heat_seen "${files[@]}")"
    if root_enabled_value "${adb_root}"; then
      any_fail="fail"
      all_artifacts_status="$(worst_status "${all_artifacts_status}" "fail")"
      record_req "prime_${playback_mode:-unknown}_root_state" "fail" "${artifact}" "adb root enabled evidence is invalid"
      continue
    fi

    if root_disabled_value "${adb_root}" &&
       is_yes "${restart}" && is_yes "${foreground}" && is_yes "${video}" && is_yes "${audio}" &&
       [[ -n "${playback_quality}" && ! "${playback_quality}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_no "${black}" && is_no "${noise}" && is_no "${reboot}" && is_no "${heat}" &&
       is_yes "${exit_tested}" &&
       [[ -n "${exit_method}" && ! "${exit_method}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       [[ -n "${exit_result}" && ! "${exit_result}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_no "${exit_black}" && is_no "${exit_noise}" && is_no "${exit_corruption}" &&
       is_no "${exit_reboot}" && is_no "${exit_heat}" &&
       prime_runtime_contract_pass "${files[@]}"; then
      case "${playback_mode}" in
        streaming)
          if [[ "${title_class}" == "hd-capable" ]]; then
            streaming="pass"
            artifact_status="pass"
            record_req "prime_${playback_mode:-unknown}_artifact" "pass" "${artifact}" "HD-capable streaming artifact indicates visible video/audio and stable exit/navigation"
          else
            record_req "prime_${playback_mode:-unknown}_artifact" "pending" "${artifact}" "streaming artifact is not marked hd-capable"
          fi
          ;;
        downloaded|new-download)
          if [[ -n "${download_quality}" && ! "${download_quality}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
             [[ -n "${download_size}" && ! "${download_size}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]]; then
            downloaded="pass"
            artifact_status="pass"
            record_req "prime_${playback_mode:-unknown}_artifact" "pass" "${artifact}" "downloaded protected playback artifact indicates visible video/audio, recorded quality/size observations, and stable exit/navigation"
          else
            record_req "prime_${playback_mode:-unknown}_artifact" "pending" "${artifact}" "downloaded artifact is missing observed quality setting or download size"
          fi
          ;;
        *)
          record_req "prime_${playback_mode:-unknown}_artifact" "pending" "${artifact}" "playback_mode is not a closure-required Prime path"
          ;;
      esac
    else
      record_req "prime_${playback_mode:-unknown}_artifact" "pending" "${artifact}" "human template is missing non-root, positive playback, no-regression, exit/navigation stability, or a supported paired runtime evidence contract"
    fi
    all_artifacts_status="$(worst_status "${all_artifacts_status}" "${artifact_status}")"
  done

  record_req "prime_protected_playback_streaming" "${streaming}" "${prime_artifacts[*]}" "requires HD-capable streaming visible video/audio and stable exit/navigation under non-root adb"
  record_req "prime_protected_playback_downloaded" "${downloaded}" "${prime_artifacts[*]}" "requires downloaded or newly downloaded protected title visible video/audio and stable exit/navigation"
  if [[ "${any_fail}" == "fail" ]]; then
    record_req "prime_protected_playback_overall" "fail" "${prime_artifacts[*]}" "one or more Prime artifacts are invalid"
  else
    record_req "prime_protected_playback_overall" "$(worst_status "${streaming}" "${downloaded}" "${all_artifacts_status}")" "${prime_artifacts[*]}" "streaming and downloaded paths must both pass, and every supplied Prime artifact must be complete"
  fi
}

audit_drminfo() {
  local artifact files visible widevine security security_value hdcp hdcp_value ui status="pass" artifact_status
  if [[ "${#drminfo_artifacts[@]}" -eq 0 ]]; then
    record_req "drminfo_visual_report" "pending" "" "no DRM Info artifact supplied"
    return
  fi

  for artifact in "${drminfo_artifacts[@]}"; do
    artifact_status="pending"
    if [[ ! -d "${artifact}" ]]; then
      record_req "drminfo_visual_report" "fail" "${artifact}" "artifact directory missing"
      return
    fi
    mapfile -t files < <(find_summary_files "${artifact}")
    visible="$(read_kv_from_files drminfo_app_visible "${files[@]}")"
    widevine="$(read_kv_from_files widevine_entry_visible "${files[@]}")"
    security="$(read_kv_from_files security_level_recorded "${files[@]}")"
    security_value="$(read_kv_from_files widevine_security_level_value "${files[@]}")"
    hdcp="$(read_kv_from_files hdcp_info_recorded "${files[@]}")"
    hdcp_value="$(read_kv_from_files hdcp_level_value "${files[@]}")"
    ui="$(read_kv_from_files no_blank_or_broken_ui "${files[@]}")"
    if is_yes "${visible}" &&
       is_yes "${widevine}" &&
       is_yes "${security}" &&
       [[ -n "${security_value}" && ! "${security_value}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${hdcp}" &&
       [[ -n "${hdcp_value}" && ! "${hdcp_value}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${ui}"; then
      artifact_status="pass"
    fi
    status="$(worst_status "${status}" "${artifact_status}")"
  done
  record_req "drminfo_visual_report" "${status}" "${drminfo_artifacts[*]}" "requires every supplied DRM Info artifact to confirm usable UI, Widevine entry, observed Widevine security level value, observed HDCP value, and no blank/broken UI"
}

audit_location() {
  local artifact files closure source_gki_recheck maps_marker maps_marker_observed network_provider network_provider_observed fused_provider fused_provider_observed gps_required no_gps_expected gps_absence permission_state no_regression status="pass" artifact_status
  if [[ "${#location_artifacts[@]}" -eq 0 ]]; then
    record_req "gpsless_network_fused_location" "pending" "" "no GPS-less location artifact supplied"
    return
  fi

  for artifact in "${location_artifacts[@]}"; do
    artifact_status="pending"
    if [[ ! -d "${artifact}" ]]; then
      record_req "gpsless_network_fused_location" "fail" "${artifact}" "artifact directory missing"
      return
    fi
    mapfile -t files < <(find_summary_files "${artifact}")
    closure="$(read_kv_from_files closure_status "${files[@]}")"
    source_gki_recheck="$(read_kv_from_files source_gki_recheck_positive "${files[@]}")"
    maps_marker="$(read_kv_from_files google_maps_current_marker_visible "${files[@]}")"
    maps_marker_observed="$(read_kv_from_files google_maps_marker_observed "${files[@]}")"
    network_provider="$(read_kv_from_files network_provider_positive "${files[@]}")"
    network_provider_observed="$(read_kv_from_files network_provider_state_observed "${files[@]}")"
    fused_provider="$(read_kv_from_files fused_provider_positive "${files[@]}")"
    fused_provider_observed="$(read_kv_from_files fused_provider_state_observed "${files[@]}")"
    gps_required="$(read_kv_from_files gps_satellite_fix_required "${files[@]}")"
    no_gps_expected="$(read_kv_from_files no_gps_feature_expected "${files[@]}")"
    gps_absence="$(read_kv_from_files gps_feature_absence_observed "${files[@]}")"
    permission_state="$(read_kv_from_files location_permission_state_observed "${files[@]}")"
    no_regression="$(read_kv_from_files no_location_regression "${files[@]}")"
    if [[ "${closure}" == "pass" ]] &&
       is_yes "${source_gki_recheck}" &&
       is_yes "${maps_marker}" &&
       [[ -n "${maps_marker_observed}" ]] &&
       [[ ! "${maps_marker_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${network_provider}" &&
       [[ -n "${network_provider_observed}" ]] &&
       [[ ! "${network_provider_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${fused_provider}" &&
       [[ -n "${fused_provider_observed}" ]] &&
       [[ ! "${fused_provider_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       [[ "${gps_required}" =~ ^(no|No|NO|false|FALSE|0|not_applicable)$ ]] &&
       is_yes "${no_gps_expected}" &&
       [[ -n "${gps_absence}" ]] &&
       [[ ! "${gps_absence}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       [[ -n "${permission_state}" ]] &&
       [[ ! "${permission_state}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${no_regression}"; then
      artifact_status="pass"
    fi
    status="$(worst_status "${status}" "${artifact_status}")"
  done
  record_req "gpsless_network_fused_location" "${status}" "${location_artifacts[*]}" "requires every supplied GPS-less location artifact to prove source-GKI Maps marker, network/fused providers, no GPS requirement, observed Maps/provider/permission/no-GPS facts, and no location regression"
}

audit_google_play() {
  local artifact files language ui install_attempted install_result install_package update_available update_attempted update_result update_package version_before version_after status="pass" artifact_status
  if [[ "${#google_play_artifacts[@]}" -eq 0 ]]; then
    record_req "google_play_language_install_update" "pending" "" "no Google Play language/install/update artifact supplied"
    return
  fi

  for artifact in "${google_play_artifacts[@]}"; do
    artifact_status="pending"
    if [[ ! -d "${artifact}" ]]; then
      record_req "google_play_language_install_update" "fail" "${artifact}" "artifact directory missing"
      return
    fi
    mapfile -t files < <(find_summary_files "${artifact}")
    language="$(read_kv_from_files system_language_japanese "${files[@]}")"
    ui="$(read_kv_from_files play_store_ui_japanese "${files[@]}")"
    install_attempted="$(read_kv_from_files new_install_attempted "${files[@]}")"
    install_result="$(read_kv_from_files new_install_result "${files[@]}")"
    install_package="$(read_kv_from_files new_install_package_observed "${files[@]}")"
    update_available="$(read_kv_from_files real_update_available "${files[@]}")"
    update_attempted="$(read_kv_from_files update_attempted "${files[@]}")"
    update_result="$(read_kv_from_files update_result "${files[@]}")"
    update_package="$(read_kv_from_files updated_package_observed "${files[@]}")"
    version_before="$(read_kv_from_files update_version_before_observed "${files[@]}")"
    version_after="$(read_kv_from_files update_version_after_observed "${files[@]}")"
    if is_yes "${language}" &&
       is_yes "${ui}" &&
       is_yes "${install_attempted}" &&
       is_yes "${install_result}" &&
       [[ -n "${install_package}" ]] &&
       [[ ! "${install_package}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${update_available}" &&
       is_yes "${update_attempted}" &&
       is_yes "${update_result}" &&
       [[ -n "${update_package}" ]] &&
       [[ ! "${update_package}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       [[ -n "${version_before}" ]] &&
       [[ ! "${version_before}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       [[ -n "${version_after}" ]] &&
       [[ ! "${version_after}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]]; then
      artifact_status="pass"
    fi
    status="$(worst_status "${status}" "${artifact_status}")"
  done
  record_req "google_play_language_install_update" "${status}" "${google_play_artifacts[*]}" "requires every supplied Google Play artifact to prove Japanese language/UI, successful new install with observed package, and real successful update flow with observed package and before/after versions"
}

audit_power_thermal() {
  local artifact files closure baseline baseline_duration thermal thermal_duration thermal_state charging charging_duration battery_delta suspend suspend_cycles folio folio_cycles no_heat no_reboot no_display status="pass" artifact_status
  if [[ "${#power_artifacts[@]}" -eq 0 ]]; then
    record_req "power_thermal_charging_suspend_resume" "pending" "" "no power/thermal artifact supplied"
    return
  fi

  for artifact in "${power_artifacts[@]}"; do
    artifact_status="pending"
    if [[ ! -d "${artifact}" ]]; then
      record_req "power_thermal_charging_suspend_resume" "fail" "${artifact}" "artifact directory missing"
      return
    fi
    if grep -RqsE 'classification=.*(fail|fatal|invalid|blocked|refused|regression)|status=.*fail' "${artifact}" 2>/dev/null; then
      record_req "power_thermal_charging_suspend_resume" "fail" "${artifact}" "failure marker found"
      return
    fi
    mapfile -t files < <(find_summary_files "${artifact}")
    closure="$(read_kv_from_files closure_status "${files[@]}")"
    baseline="$(read_kv_from_files baseline_snapshot_positive "${files[@]}")"
    baseline_duration="$(read_kv_from_files baseline_duration_observed "${files[@]}")"
    thermal="$(read_kv_from_files thermal_watch_positive "${files[@]}")"
    thermal_duration="$(read_kv_from_files thermal_watch_duration_observed "${files[@]}")"
    thermal_state="$(read_kv_from_files thermal_state_observed "${files[@]}")"
    charging="$(read_kv_from_files charging_observation_positive "${files[@]}")"
    charging_duration="$(read_kv_from_files charging_duration_observed "${files[@]}")"
    battery_delta="$(read_kv_from_files battery_delta_observed "${files[@]}")"
    suspend="$(read_kv_from_files suspend_resume_positive "${files[@]}")"
    suspend_cycles="$(read_kv_from_files suspend_resume_cycle_count_observed "${files[@]}")"
    folio="$(read_kv_from_files folio_repeated_close_open_positive "${files[@]}")"
    folio_cycles="$(read_kv_from_files folio_close_open_cycle_count_observed "${files[@]}")"
    no_heat="$(read_kv_from_files no_abnormal_heat "${files[@]}")"
    no_reboot="$(read_kv_from_files no_unexpected_reboot "${files[@]}")"
    no_display="$(read_kv_from_files no_static_or_blackout "${files[@]}")"
    if [[ "${closure}" == "pass" ]] &&
       is_yes "${baseline}" &&
       [[ -n "${baseline_duration}" ]] &&
       [[ ! "${baseline_duration}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${thermal}" &&
       [[ -n "${thermal_duration}" ]] &&
       [[ ! "${thermal_duration}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       [[ -n "${thermal_state}" ]] &&
       [[ ! "${thermal_state}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${charging}" &&
       [[ -n "${charging_duration}" ]] &&
       [[ ! "${charging_duration}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       [[ -n "${battery_delta}" ]] &&
       [[ ! "${battery_delta}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${suspend}" &&
       [[ -n "${suspend_cycles}" ]] &&
       [[ ! "${suspend_cycles}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${folio}" &&
       [[ -n "${folio_cycles}" ]] &&
       [[ ! "${folio_cycles}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${no_heat}" &&
       is_yes "${no_reboot}" &&
       is_yes "${no_display}"; then
      artifact_status="pass"
    fi
    status="$(worst_status "${status}" "${artifact_status}")"
  done
  record_req "power_thermal_charging_suspend_resume" "${status}" "${power_artifacts[*]}" "requires every supplied power/thermal artifact to explicitly prove baseline, thermal, charging, suspend/resume, folio, no-regression fields, and observed duration/thermal/battery/cycle values"
}

audit_practical_apps() {
  local artifact files closure package_versions onepassword onepassword_observed firefox firefox_observed adguard adguard_observed kindle kindle_observed prime_ui prime_ui_observed background background_observed network network_observed usb_accessory usb_accessory_observed usb_dac usb_dac_observed usb_mouse usb_mouse_observed usb_keyboard usb_keyboard_observed usb_storage usb_storage_observed bluetooth_hfp bluetooth_hfp_observed no_regression status="pass" artifact_status
  if [[ "${#practical_apps_artifacts[@]}" -eq 0 ]]; then
    record_req "representative_practical_apps" "pending" "" "no practical-app artifact supplied"
    return
  fi

  for artifact in "${practical_apps_artifacts[@]}"; do
    artifact_status="pending"
    if [[ ! -d "${artifact}" ]]; then
      record_req "representative_practical_apps" "fail" "${artifact}" "artifact directory missing"
      return
    fi
    if grep -RqsE 'classification=.*(fail|fatal|invalid|blocked|refused|regression)|status=.*fail' "${artifact}" 2>/dev/null; then
      record_req "representative_practical_apps" "fail" "${artifact}" "failure marker found"
      return
    fi
    mapfile -t files < <(find_summary_files "${artifact}")
    closure="$(read_kv_from_files closure_status "${files[@]}")"
    package_versions="$(read_kv_from_files practical_app_package_versions_observed "${files[@]}")"
    onepassword="$(read_kv_from_files onepassword_workflow_positive "${files[@]}")"
    onepassword_observed="$(read_kv_from_files onepassword_workflow_observed "${files[@]}")"
    firefox="$(read_kv_from_files firefox_workflow_positive "${files[@]}")"
    firefox_observed="$(read_kv_from_files firefox_workflow_observed "${files[@]}")"
    adguard="$(read_kv_from_files adguard_workflow_positive "${files[@]}")"
    adguard_observed="$(read_kv_from_files adguard_workflow_observed "${files[@]}")"
    kindle="$(read_kv_from_files kindle_workflow_positive "${files[@]}")"
    kindle_observed="$(read_kv_from_files kindle_workflow_observed "${files[@]}")"
    prime_ui="$(read_kv_from_files prime_non_protected_ui_positive "${files[@]}")"
    prime_ui_observed="$(read_kv_from_files prime_non_protected_ui_observed "${files[@]}")"
    background="$(read_kv_from_files notifications_or_background_resume_positive "${files[@]}")"
    background_observed="$(read_kv_from_files notifications_or_background_resume_observed "${files[@]}")"
    network="$(read_kv_from_files network_transition_positive "${files[@]}")"
    network_observed="$(read_kv_from_files network_transition_observed "${files[@]}")"
    usb_accessory="$(read_kv_from_files usb_accessory_workflows_positive "${files[@]}")"
    usb_accessory_observed="$(read_kv_from_files usb_accessory_workflows_observed "${files[@]}")"
    usb_dac="$(read_kv_from_files usb_dac_audio_workflow_positive "${files[@]}")"
    usb_dac_observed="$(read_kv_from_files usb_dac_audio_workflow_observed "${files[@]}")"
    usb_mouse="$(read_kv_from_files usb_mouse_workflow_positive "${files[@]}")"
    usb_mouse_observed="$(read_kv_from_files usb_mouse_workflow_observed "${files[@]}")"
    usb_keyboard="$(read_kv_from_files usb_keyboard_workflow_positive "${files[@]}")"
    usb_keyboard_observed="$(read_kv_from_files usb_keyboard_workflow_observed "${files[@]}")"
    usb_storage="$(read_kv_from_files usb_storage_workflow_positive "${files[@]}")"
    usb_storage_observed="$(read_kv_from_files usb_storage_workflow_observed "${files[@]}")"
    bluetooth_hfp="$(read_kv_from_files bluetooth_hfp_voice_workflow_positive "${files[@]}")"
    bluetooth_hfp_observed="$(read_kv_from_files bluetooth_hfp_voice_workflow_observed "${files[@]}")"
    no_regression="$(read_kv_from_files no_app_specific_regression "${files[@]}")"
    if [[ "${closure}" == "pass" ]] &&
       [[ -n "${package_versions}" ]] &&
       [[ ! "${package_versions}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${onepassword}" &&
       [[ -n "${onepassword_observed}" ]] &&
       [[ ! "${onepassword_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${firefox}" &&
       [[ -n "${firefox_observed}" ]] &&
       [[ ! "${firefox_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${adguard}" &&
       [[ -n "${adguard_observed}" ]] &&
       [[ ! "${adguard_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${kindle}" &&
       [[ -n "${kindle_observed}" ]] &&
       [[ ! "${kindle_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${prime_ui}" &&
       [[ -n "${prime_ui_observed}" ]] &&
       [[ ! "${prime_ui_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${background}" &&
       [[ -n "${background_observed}" ]] &&
       [[ ! "${background_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${network}" &&
       [[ -n "${network_observed}" ]] &&
       [[ ! "${network_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${usb_accessory}" &&
       [[ -n "${usb_accessory_observed}" ]] &&
       [[ ! "${usb_accessory_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${usb_dac}" &&
       [[ -n "${usb_dac_observed}" ]] &&
       [[ ! "${usb_dac_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${usb_mouse}" &&
       [[ -n "${usb_mouse_observed}" ]] &&
       [[ ! "${usb_mouse_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${usb_keyboard}" &&
       [[ -n "${usb_keyboard_observed}" ]] &&
       [[ ! "${usb_keyboard_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${usb_storage}" &&
       [[ -n "${usb_storage_observed}" ]] &&
       [[ ! "${usb_storage_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${bluetooth_hfp}" &&
       [[ -n "${bluetooth_hfp_observed}" ]] &&
       [[ ! "${bluetooth_hfp_observed}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${no_regression}"; then
      artifact_status="pass"
    fi
    status="$(worst_status "${status}" "${artifact_status}")"
  done
  record_req "representative_practical_apps" "${status}" "${practical_apps_artifacts[*]}" "requires every supplied practical-app artifact to explicitly prove each representative app workflow, package/version observations, USB accessory subflow observations, Bluetooth HFP voice observation, and no app-specific regression"
}

audit_generic_artifact_set() {
  local item="$1"
  local note="$2"
  shift 2
  local artifacts=("$@")
  local artifact status="pass" artifact_status
  if [[ "${#artifacts[@]}" -eq 0 ]]; then
    record_req "${item}" "pending" "" "no artifact supplied; ${note}"
    return
  fi
  for artifact in "${artifacts[@]}"; do
    artifact_status="pending"
    if [[ ! -e "${artifact}" ]]; then
      record_req "${item}" "fail" "${artifact}" "artifact path missing"
      return
    fi
    if grep -RqsE 'classification=.*(fail|fatal|invalid|blocked|refused|regression)|status=.*fail' "${artifact}" 2>/dev/null; then
      record_req "${item}" "fail" "${artifact}" "failure marker found"
      return
    fi
    if grep -RqsE '^(classification=.*(positive|pass|complete)|closure_status=pass|overall_result=pass|status=pass)$' "${artifact}" 2>/dev/null; then
      artifact_status="pass"
    fi
    status="$(worst_status "${status}" "${artifact_status}")"
  done
  record_req "${item}" "${status}" "${artifacts[*]}" "${note}"
}

audit_gate7() {
  local files=()
  local closure all_pass camera camera_detail speaker speaker_detail bluetooth bluetooth_detail usb usb_detail folio folio_detail bluetooth_hfp_voice usb_accessory usb_dac usb_mouse usb_keyboard usb_storage observed_contracts drminfo_review prime_review google_play_review location_review power_review practical_review safe_path_review summary_failures summary_pending
  if [[ -z "${gate7_artifact}" ]]; then
    record_req "strict_gate7_all_pass" "pending" "" "no final Gate 7 artifact supplied"
  elif [[ ! -e "${gate7_artifact}" ]]; then
    record_req "strict_gate7_all_pass" "fail" "${gate7_artifact}" "Gate 7 artifact path missing"
  else
    if [[ -d "${gate7_artifact}" ]]; then
      mapfile -t files < <(find_summary_files "${gate7_artifact}")
    else
      files=("${gate7_artifact}")
    fi
    closure="$(read_kv_from_files closure_status "${files[@]}")"
    all_pass="$(read_kv_from_files all_pass "${files[@]}")"
    camera="$(read_kv_from_files camera "${files[@]}")"
    camera_detail="$(read_kv_from_files camera_observed_detail "${files[@]}")"
    speaker="$(read_kv_from_files speaker "${files[@]}")"
    speaker_detail="$(read_kv_from_files speaker_observed_detail "${files[@]}")"
    bluetooth="$(read_kv_from_files bluetooth "${files[@]}")"
    bluetooth_detail="$(read_kv_from_files bluetooth_observed_detail "${files[@]}")"
    usb="$(read_kv_from_files usb "${files[@]}")"
    usb_detail="$(read_kv_from_files usb_observed_detail "${files[@]}")"
    folio="$(read_kv_from_files folio "${files[@]}")"
    folio_detail="$(read_kv_from_files folio_observed_detail "${files[@]}")"
    bluetooth_hfp_voice="$(read_kv_from_files bluetooth_hfp_voice_workflow "${files[@]}")"
    usb_accessory="$(read_kv_from_files usb_accessory_workflows "${files[@]}")"
    usb_dac="$(read_kv_from_files usb_dac_audio_workflow "${files[@]}")"
    usb_mouse="$(read_kv_from_files usb_mouse_workflow "${files[@]}")"
    usb_keyboard="$(read_kv_from_files usb_keyboard_workflow "${files[@]}")"
    usb_storage="$(read_kv_from_files usb_storage_workflow "${files[@]}")"
    observed_contracts="$(read_kv_from_files observed_field_contracts_reviewed "${files[@]}")"
    drminfo_review="$(read_kv_from_files drminfo_observed_values_reviewed "${files[@]}")"
    prime_review="$(read_kv_from_files prime_observed_quality_reviewed "${files[@]}")"
    google_play_review="$(read_kv_from_files google_play_observed_package_versions_reviewed "${files[@]}")"
    location_review="$(read_kv_from_files location_observed_network_fused_reviewed "${files[@]}")"
    power_review="$(read_kv_from_files power_observed_duration_cycle_reviewed "${files[@]}")"
    practical_review="$(read_kv_from_files practical_apps_observed_workflows_reviewed "${files[@]}")"
    safe_path_review="$(read_kv_from_files safe_path_observed_invariants_reviewed "${files[@]}")"
    summary_failures="$(read_kv_from_files summary_failures "${files[@]}")"
    summary_pending="$(read_kv_from_files summary_pending "${files[@]}")"
    if [[ "${closure}" == "pass" ]] &&
       is_yes "${all_pass}" &&
       is_yes "${camera}" &&
       [[ -n "${camera_detail}" ]] &&
       [[ ! "${camera_detail}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${speaker}" &&
       [[ -n "${speaker_detail}" ]] &&
       [[ ! "${speaker_detail}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${bluetooth}" &&
       [[ -n "${bluetooth_detail}" ]] &&
       [[ ! "${bluetooth_detail}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${usb}" &&
       [[ -n "${usb_detail}" ]] &&
       [[ ! "${usb_detail}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${folio}" &&
       [[ -n "${folio_detail}" ]] &&
       [[ ! "${folio_detail}" =~ ^(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$ ]] &&
       is_yes "${bluetooth_hfp_voice}" &&
       is_yes "${usb_accessory}" &&
       is_yes "${usb_dac}" &&
       is_yes "${usb_mouse}" &&
       is_yes "${usb_keyboard}" &&
       is_yes "${usb_storage}" &&
       is_yes "${observed_contracts}" &&
       is_yes "${drminfo_review}" &&
       is_yes "${prime_review}" &&
       is_yes "${google_play_review}" &&
       is_yes "${location_review}" &&
       is_yes "${power_review}" &&
       is_yes "${practical_review}" &&
       is_yes "${safe_path_review}" &&
       [[ "${summary_failures}" == "0" ]] &&
       [[ "${summary_pending}" == "0" ]]; then
      record_req "strict_gate7_all_pass" "pass" "${gate7_artifact}" "Gate 7 packet fields indicate all-pass"
    elif grep -RqsE '^classification=(source_gki_gate7_all_pass_pass|strict_gate7_all_pass_pass)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^closure_status=pass$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^all_pass=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^camera=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^camera_observed_detail=.+$' "${gate7_artifact}" 2>/dev/null &&
         ! grep -RqsE '^camera_observed_detail=(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^speaker=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^speaker_observed_detail=.+$' "${gate7_artifact}" 2>/dev/null &&
         ! grep -RqsE '^speaker_observed_detail=(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^bluetooth=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^bluetooth_observed_detail=.+$' "${gate7_artifact}" 2>/dev/null &&
         ! grep -RqsE '^bluetooth_observed_detail=(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^usb=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^usb_observed_detail=.+$' "${gate7_artifact}" 2>/dev/null &&
         ! grep -RqsE '^usb_observed_detail=(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^folio=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^folio_observed_detail=.+$' "${gate7_artifact}" 2>/dev/null &&
         ! grep -RqsE '^folio_observed_detail=(pending|PENDING|missing|MISSING|unknown|UNKNOWN|none|NONE|not_applicable|n/a|N/A)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^summary_failures=0$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^summary_pending=0$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^bluetooth_hfp_voice_workflow=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^usb_accessory_workflows=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^usb_dac_audio_workflow=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^usb_mouse_workflow=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^usb_keyboard_workflow=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^usb_storage_workflow=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^observed_field_contracts_reviewed=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^drminfo_observed_values_reviewed=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^prime_observed_quality_reviewed=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^google_play_observed_package_versions_reviewed=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^location_observed_network_fused_reviewed=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^power_observed_duration_cycle_reviewed=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^practical_apps_observed_workflows_reviewed=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         grep -RqsE '^safe_path_observed_invariants_reviewed=(yes|pass|true|1)$' "${gate7_artifact}" 2>/dev/null &&
         ! grep -RqsE '^classification=.*(fail|pending|blocked|refused|invalid)|^summary_failures=[1-9][0-9]*$|^summary_pending=[1-9][0-9]*$' "${gate7_artifact}" 2>/dev/null; then
      record_req "strict_gate7_all_pass" "pass" "${gate7_artifact}" "all-pass marker found"
    elif grep -RqsE 'fail|pending|blocked' "${gate7_artifact}" 2>/dev/null; then
      record_req "strict_gate7_all_pass" "pending" "${gate7_artifact}" "Gate 7 artifact exists but is not all-pass"
    else
      record_req "strict_gate7_all_pass" "pending" "${gate7_artifact}" "Gate 7 artifact exists but expected all-pass marker was not found"
    fi
  fi
}

{
  printf 'item\tstatus\tevidence\tnote\n'
} >"${requirements_tsv}"

write_schema_roots_tsv

{
  printf '# TB321FU post-source-GKI hardening closure audit\n'
  printf '# %s\n\n' "$(date -Is)"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'expected_closure_schema=%s\n' "${expected_closure_schema}"
  printf 'source_gki_promotion=%s\n' "${source_gki_promotion}"
  printf 'schema_roots_excludes_source_gki_promotion=1\n'
  printf 'schema_roots=%s\n' "$(collect_artifact_roots | paste -sd, -)"
  printf 'schema_root_statuses=%s\n' "$(schema_root_statuses)"
  printf 'schema_roots_tsv=%s\n' "${schema_roots_tsv}"
  printf 'next_actions=%s\n' "${next_actions_tsv}"
  printf 'blocking_next_actions=%s\n' "${blocking_next_actions_tsv}"
  printf 'safe_path_artifacts=%s\n' "${safe_path_artifacts[*]:-}"
  printf 'prime_artifacts=%s\n' "${prime_artifacts[*]:-}"
  printf 'drminfo_artifacts=%s\n' "${drminfo_artifacts[*]:-}"
  printf 'location_artifacts=%s\n' "${location_artifacts[*]:-}"
  printf 'google_play_artifacts=%s\n' "${google_play_artifacts[*]:-}"
  printf 'power_artifacts=%s\n' "${power_artifacts[*]:-}"
  printf 'practical_apps_artifacts=%s\n' "${practical_apps_artifacts[*]:-}"
  printf 'gate7_artifact=%s\n' "${gate7_artifact:-}"
} >"${details_file}"

audit_source_gki
audit_packet_schema
audit_safe_path
audit_prime
audit_drminfo
audit_location
audit_google_play
audit_power_thermal
audit_practical_apps
audit_gate7
write_next_actions_tsv
write_blocking_next_actions_tsv

pass_count="$(awk -F '\t' 'NR > 1 && $2 == "pass" { c++ } END { print c + 0 }' "${requirements_tsv}")"
pending_count="$(awk -F '\t' 'NR > 1 && $2 == "pending" { c++ } END { print c + 0 }' "${requirements_tsv}")"
fail_count="$(awk -F '\t' 'NR > 1 && $2 == "fail" { c++ } END { print c + 0 }' "${requirements_tsv}")"
first_blocking_item="$(awk -F '\t' 'NR > 1 { print $1; exit }' "${blocking_next_actions_tsv}")"
first_blocking_status="$(awk -F '\t' 'NR > 1 { print $2; exit }' "${blocking_next_actions_tsv}")"
first_blocking_section="$(awk -F '\t' 'NR > 1 { print $3; exit }' "${blocking_next_actions_tsv}")"
first_blocking_preferred_transfer="$(awk -F '\t' 'NR > 1 { print $4; exit }' "${blocking_next_actions_tsv}")"
first_blocking_next_action="$(awk -F '\t' 'NR > 1 { print $5; exit }' "${blocking_next_actions_tsv}")"

first_blocking_item="${first_blocking_item:-none}"
first_blocking_status="${first_blocking_status:-none}"
first_blocking_section="${first_blocking_section:-none}"
first_blocking_preferred_transfer="${first_blocking_preferred_transfer:-none}"
first_blocking_next_action="${first_blocking_next_action:-none}"

classification="post_source_gki_hardening_closure_pending"
if [[ "${fail_count}" != "0" ]]; then
  classification="post_source_gki_hardening_closure_failed"
elif [[ "${pending_count}" == "0" ]]; then
  classification="post_source_gki_hardening_closure_pass"
fi

final_closure_complete="no"
if [[ "${classification}" == "post_source_gki_hardening_closure_pass" ]] &&
   [[ "${pending_count}" == "0" ]] &&
   [[ "${fail_count}" == "0" ]]; then
  final_closure_complete="yes"
fi

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'classification=%s\n' "${classification}"
  printf 'final_closure_complete=%s\n' "${final_closure_complete}"
  printf 'completion_condition=classification=post_source_gki_hardening_closure_pass,pending_count=0,fail_count=0\n'
  printf 'expected_closure_schema=%s\n' "${expected_closure_schema}"
  printf 'artifact_dir=%s\n' "${artifact_dir}"
  printf 'requirements=%s\n' "${requirements_tsv}"
  printf 'schema_roots_tsv=%s\n' "${schema_roots_tsv}"
  printf 'next_actions=%s\n' "${next_actions_tsv}"
  printf 'blocking_next_actions=%s\n' "${blocking_next_actions_tsv}"
  printf 'active_waitlist=%s\n' "${blocking_next_actions_tsv}"
  printf 'first_blocking_item=%s\n' "${first_blocking_item}"
  printf 'first_blocking_status=%s\n' "${first_blocking_status}"
  printf 'first_blocking_section=%s\n' "${first_blocking_section}"
  printf 'first_blocking_preferred_transfer=%s\n' "${first_blocking_preferred_transfer}"
  printf 'first_blocking_next_action=%s\n' "${first_blocking_next_action}"
  printf 'pass_count=%s\n' "${pass_count}"
  printf 'pending_count=%s\n' "${pending_count}"
  printf 'fail_count=%s\n' "${fail_count}"
  printf 'device_operation=none\n'
} >"${summary_file}"

cat "${summary_file}"

case "${classification}" in
  post_source_gki_hardening_closure_pass)
    exit 0
    ;;
  post_source_gki_hardening_closure_pending)
    exit 10
    ;;
  *)
    exit 1
    ;;
esac
