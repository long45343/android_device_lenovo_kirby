#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  tb321fu_final_closure_local_command_plan.sh --artifact-dir DIR [--serial SERIAL]

Write a local-only final closure command plan covering packet generation,
reviewed-evidence transfer, closure audit, and summary reading. This helper
does not run adb, fastboot, packet generation, transfer helpers, audits,
summary readers, app launches, builds, flashes, reboots, wipes, runtime
validation, or device-state mutation.
USAGE
}

artifact_dir=""
serial="HA2C5K1V"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact-dir)
      artifact_dir="${2:?missing value for --artifact-dir}"
      shift 2
      ;;
    --serial)
      serial="${2:?missing value for --serial}"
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

if [[ -z "${artifact_dir}" ]]; then
  echo "--artifact-dir is required" >&2
  usage >&2
  exit 2
fi

mkdir -p "${artifact_dir}"

commands_file="${artifact_dir}/final_closure_local_commands.sh"
packet_only_commands_file="${artifact_dir}/packet_only_commands.sh"
summary_file="${artifact_dir}/summary.txt"

cat >"${commands_file}" <<EOF
#!/usr/bin/env bash
set -euo pipefail

plan_artifact_dir="${artifact_dir}"
packet_generation_log="${artifact_dir}/packet_generation_summary.txt"
matrix_pretransfer_log="${artifact_dir}/requirement_matrix_pretransfer_output.txt"
transfer_dry_run_log="${artifact_dir}/transfer_dry_run_output.txt"
transfer_apply_log="${artifact_dir}/transfer_apply_summary.txt"
matrix_posttransfer_log="${artifact_dir}/requirement_matrix_posttransfer_output.txt"
matrix_pair_reader_log="${artifact_dir}/requirement_matrix_pair_reader_output.txt"
evidence_check_log="${artifact_dir}/closure_packet_evidence_check_output.txt"
closure_audit_log="${artifact_dir}/closure_audit_output.txt"
summary_reader_log="${artifact_dir}/summary_reader_output.txt"

# Fill these paths after the corresponding reviewed evidence exists.
packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_\$(date +%Y%m%d_%H%M%S)"
audit_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_hardening_closure_audit_\$(date +%Y%m%d_%H%M%S)"
safe_path_env="/path/to/human_safe_path_result.env"
prime_streaming_env="/path/to/streaming/human_playback_result.env"
prime_downloaded_env="/path/to/downloaded_or_new_download/human_playback_result.env"
drminfo_env="/path/to/human_visual_confirmation_template.env"
location_env="/path/to/human_location_closure_result.env"
google_play_env="/path/to/human_play_result_template.env"
power_env="/path/to/human_closure_result.env"
practical_apps_env="/path/to/practical_apps_closure_result.env"
gate7_env="/path/to/final_gate7_result.env"

# External workflow rows required by final commercial closure:
# practical_apps_env must include usb_accessory_workflows_positive=yes,
# usb_dac_audio_workflow_positive=yes, usb_mouse_workflow_positive=yes,
# usb_keyboard_workflow_positive=yes, usb_storage_workflow_positive=yes, and
# bluetooth_hfp_voice_workflow_positive=yes.
# gate7_env must include bluetooth_hfp_voice_workflow=yes and
# usb_accessory_workflows=yes, usb_dac_audio_workflow=yes,
# usb_mouse_workflow=yes, usb_keyboard_workflow=yes, and
# usb_storage_workflow=yes.
# gate7_env must include camera/speaker/Bluetooth/USB/folio pass fields plus
# camera_observed_detail=, speaker_observed_detail=,
# bluetooth_observed_detail=, usb_observed_detail=, and
# folio_observed_detail= with concrete observations.
# gate7_env must also include observed_field_contracts_reviewed=yes,
# drminfo_observed_values_reviewed=yes, prime_observed_quality_reviewed=yes,
# google_play_observed_package_versions_reviewed=yes,
# location_observed_network_fused_reviewed=yes,
# power_observed_duration_cycle_reviewed=yes,
# practical_apps_observed_workflows_reviewed=yes, and
# safe_path_observed_invariants_reviewed=yes.
# Prime streaming/downloaded env files must include exit_navigation_tested=yes,
# concrete exit_navigation_method_observed= and exit_navigation_result_observed=
# values, and all exit_navigation_*_seen negative fields set to no.

require_reviewed_env_path() {
  local label="\$1"
  local path="\$2"
  if [[ -z "\${path}" || "\${path}" == /path/to/* ]]; then
    echo "\${label}: replace placeholder evidence path before running transfer: \${path}" >&2
    exit 2
  fi
  if [[ ! -f "\${path}" ]]; then
    echo "\${label}: reviewed evidence file missing: \${path}" >&2
    exit 2
  fi
}

require_reviewed_env_path safe_path_env "\${safe_path_env}"
require_reviewed_env_path prime_streaming_env "\${prime_streaming_env}"
require_reviewed_env_path prime_downloaded_env "\${prime_downloaded_env}"
require_reviewed_env_path drminfo_env "\${drminfo_env}"
require_reviewed_env_path location_env "\${location_env}"
require_reviewed_env_path google_play_env "\${google_play_env}"
require_reviewed_env_path power_env "\${power_env}"
require_reviewed_env_path practical_apps_env "\${practical_apps_env}"
require_reviewed_env_path gate7_env "\${gate7_env}"

# 1. Generate a current closure packet.
device/lenovo/kirby/tools/tb321fu_post_source_gki_human_closure_packet.sh \\
  --serial '${serial}' \\
  --artifact-dir "\${packet_dir}" | tee "\${packet_generation_log}"
printf 'packet_generation_log=%s\n' "\${packet_generation_log}"

# 2. Verify the generated packet schema and required env-slot presence before
# transferring reviewed evidence. This does not validate env values.
device/lenovo/kirby/tools/tb321fu_final_closure_requirement_matrix.sh \\
  --packet-dir "\${packet_dir}" \\
  --require-packet-ready | tee "\${matrix_pretransfer_log}"
printf 'requirement_matrix_pretransfer_log=%s\n' "\${matrix_pretransfer_log}"

# 3. Dry-run the reviewed pass-ready evidence transfer before writing packet files.
device/lenovo/kirby/tools/tb321fu_closure_packet_transfer.sh \\
  --packet-dir "\${packet_dir}" \\
  --safe-path "\${safe_path_env}" \\
  --prime-streaming "\${prime_streaming_env}" \\
  --prime-downloaded "\${prime_downloaded_env}" \\
  --drminfo "\${drminfo_env}" \\
  --location "\${location_env}" \\
  --google-play "\${google_play_env}" \\
  --power "\${power_env}" \\
  --practical-apps "\${practical_apps_env}" \\
  --gate7 "\${gate7_env}" \\
  --dry-run | tee "\${transfer_dry_run_log}"
printf 'transfer_dry_run_log=%s\n' "\${transfer_dry_run_log}"

# 4. Copy only reviewed pass-ready evidence into the packet.
device/lenovo/kirby/tools/tb321fu_closure_packet_transfer.sh \\
  --packet-dir "\${packet_dir}" \\
  --safe-path "\${safe_path_env}" \\
  --prime-streaming "\${prime_streaming_env}" \\
  --prime-downloaded "\${prime_downloaded_env}" \\
  --drminfo "\${drminfo_env}" \\
  --location "\${location_env}" \\
  --google-play "\${google_play_env}" \\
  --power "\${power_env}" \\
  --practical-apps "\${practical_apps_env}" \\
  --gate7 "\${gate7_env}" \\
  --overwrite | tee "\${transfer_apply_log}"
printf 'transfer_apply_log=%s\n' "\${transfer_apply_log}"

# 5. Snapshot packet schema and required env-slot presence after transfer and
# before final closure audit. This does not validate env values.
device/lenovo/kirby/tools/tb321fu_final_closure_requirement_matrix.sh \\
  --packet-dir "\${packet_dir}" \\
  --require-packet-ready | tee "\${matrix_posttransfer_log}"
printf 'requirement_matrix_posttransfer_log=%s\n' "\${matrix_posttransfer_log}"

# 6. Verify the pre-transfer and post-transfer matrix logs describe the same
# ready packet before final closure audit. This does not validate env values.
device/lenovo/kirby/tools/tb321fu_final_closure_matrix_log_pair_reader.sh \\
  --pre-log "\${matrix_pretransfer_log}" \\
  --post-log "\${matrix_posttransfer_log}" \\
  --require-ready | tee "\${matrix_pair_reader_log}"
printf 'requirement_matrix_pair_reader_log=%s\n' "\${matrix_pair_reader_log}"

# 7. Run the aggregate packet evidence checker before the final closure audit.
# This validates env values and observed-field readiness. Preserve status, but
# still run the final closure audit so the audit summary remains authoritative.
evidence_check_status=0
device/lenovo/kirby/tools/tb321fu_closure_packet_evidence_check.sh \\
  --packet-dir "\${packet_dir}" 2>&1 | tee "\${evidence_check_log}" || evidence_check_status="\$?"
printf 'closure_packet_evidence_check_log=%s\n' "\${evidence_check_log}"
printf 'closure_packet_evidence_check_exit_status=%s\n' "\${evidence_check_status}"

# 8. Run the final closure audit over the packet.
# The audit intentionally exits non-zero for pending/fail states. Preserve that
# status, but still continue to the summary reader so the active waitlist and
# first blocking item are printed.
audit_status=0
device/lenovo/kirby/tools/tb321fu_post_source_gki_hardening_closure_audit.sh \\
  --artifact-dir "\${audit_dir}" \\
  --safe-path-artifact "\${packet_dir}/safe_path" \\
  --prime-artifact "\${packet_dir}/prime_streaming" \\
  --prime-artifact "\${packet_dir}/prime_downloaded" \\
  --drminfo-artifact "\${packet_dir}/drminfo" \\
  --location-artifact "\${packet_dir}/location" \\
  --google-play-artifact "\${packet_dir}/google_play_language_install_update" \\
  --power-artifact "\${packet_dir}/power_thermal" \\
  --practical-apps-artifact "\${packet_dir}/practical_apps" \\
  --gate7-artifact "\${packet_dir}/gate7" 2>&1 | tee "\${closure_audit_log}" || audit_status="\$?"
printf 'closure_audit_log=%s\n' "\${closure_audit_log}"
printf 'closure_audit_exit_status=%s\n' "\${audit_status}"

# 9. Summarize the audit and fail automation unless final closure is complete.
summary_reader_status=0
device/lenovo/kirby/tools/tb321fu_closure_audit_summary_reader.sh \\
  --audit-dir "\${audit_dir}" \\
  --matrix-pair-log "\${matrix_pair_reader_log}" \\
  --require-matrix-pair-ready \\
  --require-complete 2>&1 | tee "\${summary_reader_log}" || summary_reader_status="\$?"
printf 'summary_reader_log=%s\n' "\${summary_reader_log}"
printf 'summary_reader_exit_status=%s\n' "\${summary_reader_status}"
exit "\${summary_reader_status}"
EOF

chmod +x "${commands_file}"

cat >"${packet_only_commands_file}" <<EOF
#!/usr/bin/env bash
set -euo pipefail

packet_dir="/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_\$(date +%Y%m%d_%H%M%S)"

device/lenovo/kirby/tools/tb321fu_post_source_gki_human_closure_packet.sh \\
  --serial '${serial}' \\
  --artifact-dir "\${packet_dir}"
EOF

chmod +x "${packet_only_commands_file}"

cat >"${artifact_dir}/README.md" <<EOF
# TB321FU final closure local command plan

This directory contains a local-only command plan for final commercial-quality
closure. Review and edit placeholder evidence paths in:

\`\`\`text
${commands_file}
\`\`\`

This generated command plan is for the final end-to-end closure sequence after
all reviewed pass-ready evidence exists. If the immediate goal is only to create
an empty/current closure packet, run the packet generator directly instead of
this final sequence plan, or use:

\`\`\`text
${packet_only_commands_file}
\`\`\`

Do not run the transfer step with pending, blocked, root-enabled Prime,
ambiguous, audio-only, update-unavailable, or failed env files. Leave packet
placeholders pending until evidence is complete.

External accessory and HFP evidence must be explicit in reviewed env files:

\`\`\`text
practical_apps_closure_result.env -> usb_accessory_workflows_positive=yes
practical_apps_closure_result.env -> usb_dac_audio_workflow_positive=yes
practical_apps_closure_result.env -> usb_mouse_workflow_positive=yes
practical_apps_closure_result.env -> usb_keyboard_workflow_positive=yes
practical_apps_closure_result.env -> usb_storage_workflow_positive=yes
practical_apps_closure_result.env -> bluetooth_hfp_voice_workflow_positive=yes
final_gate7_result.env -> bluetooth_hfp_voice_workflow=yes
final_gate7_result.env -> usb_accessory_workflows=yes
final_gate7_result.env -> usb_dac_audio_workflow=yes
final_gate7_result.env -> usb_mouse_workflow=yes
final_gate7_result.env -> usb_keyboard_workflow=yes
final_gate7_result.env -> usb_storage_workflow=yes
final_gate7_result.env -> observed_field_contracts_reviewed=yes
final_gate7_result.env -> drminfo_observed_values_reviewed=yes
final_gate7_result.env -> prime_observed_quality_reviewed=yes
final_gate7_result.env -> google_play_observed_package_versions_reviewed=yes
final_gate7_result.env -> location_observed_network_fused_reviewed=yes
final_gate7_result.env -> power_observed_duration_cycle_reviewed=yes
final_gate7_result.env -> practical_apps_observed_workflows_reviewed=yes
final_gate7_result.env -> safe_path_observed_invariants_reviewed=yes
\`\`\`

Generated command plans refuse to continue if any reviewed-evidence path still
uses a /path/to/... placeholder or points to a missing local file. The transfer
helper still validates pass-ready env values.

The transfer dry-run output is saved as:

\`\`\`text
${artifact_dir}/transfer_dry_run_output.txt
\`\`\`

The actual transfer summary output is saved as:

\`\`\`text
${artifact_dir}/transfer_apply_summary.txt
\`\`\`

Packet generation, closure audit, and summary-reader stdout are saved as:

\`\`\`text
${artifact_dir}/packet_generation_summary.txt
${artifact_dir}/requirement_matrix_pretransfer_output.txt
${artifact_dir}/requirement_matrix_posttransfer_output.txt
${artifact_dir}/requirement_matrix_pair_reader_output.txt
${artifact_dir}/closure_audit_output.txt
${artifact_dir}/summary_reader_output.txt
\`\`\`

Main saved logs:

\`\`\`text
packet_generation=${artifact_dir}/packet_generation_summary.txt
requirement_matrix_pretransfer=${artifact_dir}/requirement_matrix_pretransfer_output.txt
transfer_dry_run=${artifact_dir}/transfer_dry_run_output.txt
transfer_apply=${artifact_dir}/transfer_apply_summary.txt
requirement_matrix_posttransfer=${artifact_dir}/requirement_matrix_posttransfer_output.txt
requirement_matrix_log_pair=${artifact_dir}/requirement_matrix_pretransfer_output.txt,${artifact_dir}/requirement_matrix_posttransfer_output.txt
requirement_matrix_pair_reader=${artifact_dir}/requirement_matrix_pair_reader_output.txt
closure_audit=${artifact_dir}/closure_audit_output.txt
summary_reader=${artifact_dir}/summary_reader_output.txt
\`\`\`

Closure decision logs:

\`\`\`text
requirement_matrix_pair_reader=${artifact_dir}/requirement_matrix_pair_reader_output.txt
closure_audit=${artifact_dir}/closure_audit_output.txt
summary_reader=${artifact_dir}/summary_reader_output.txt
\`\`\`

The final automation gate is:

\`\`\`text
final_closure_complete=yes
\`\`\`

Before running the final command plan, check local command files and helper
toolchain readiness with:

\`\`\`text
device/lenovo/kirby/tools/tb321fu_final_closure_command_plan_reader.sh --artifact-dir ${artifact_dir} --require-local-ready
\`\`\`

After running the final command plan, check the executed artifact's decision
logs and saved final summary with:

\`\`\`text
device/lenovo/kirby/tools/tb321fu_final_closure_command_plan_reader.sh --artifact-dir ${artifact_dir} --require-executed-complete
\`\`\`

For the strict local artifact-level check, including command files and helper
toolchain readiness, use:

\`\`\`text
device/lenovo/kirby/tools/tb321fu_final_closure_command_plan_reader.sh --artifact-dir ${artifact_dir} --require-artifact-complete
\`\`\`

Recommended check policy:

\`\`\`text
pre_run: use --require-local-ready before running final_closure_local_commands.sh
post_run_final_claim: use --require-artifact-complete before claiming final closure
post_run_failure_triage: use --require-decision-logs, then inspect summary fields
\`\`\`

Failure triage check:

\`\`\`text
device/lenovo/kirby/tools/tb321fu_final_closure_command_plan_reader.sh --artifact-dir ${artifact_dir} --require-decision-logs
\`\`\`

Command-plan reader require-option exit codes:

\`\`\`text
2=require-files
3=require-helpers
4=require-toolchain
5=require-local-ready
6=require-decision-logs
7=require-final-summary-pass
8=require-executed-complete
9=require-artifact-complete
\`\`\`

Before editing transfer paths, the local requirement matrix can be printed with:

\`\`\`text
device/lenovo/kirby/tools/tb321fu_final_closure_requirement_matrix.sh
device/lenovo/kirby/tools/tb321fu_final_closure_requirement_matrix.sh --packet-dir <packet-dir>
device/lenovo/kirby/tools/tb321fu_final_closure_requirement_matrix.sh --packet-dir <packet-dir> --require-present
device/lenovo/kirby/tools/tb321fu_final_closure_requirement_matrix.sh --packet-dir <packet-dir> --require-present --require-schema
device/lenovo/kirby/tools/tb321fu_final_closure_requirement_matrix.sh --packet-dir <packet-dir> --require-packet-ready
device/lenovo/kirby/tools/tb321fu_final_closure_matrix_log_pair_reader.sh --artifact-dir <command-plan-artifact>
\`\`\`
EOF

cat >"${summary_file}" <<EOF
timestamp=$(date -Is)
classification=post_source_gki_final_closure_local_command_plan_written
artifact_dir=${artifact_dir}
commands=${commands_file}
packet_only_commands=${packet_only_commands_file}
serial=${serial}
device_operation=none
packet_generation=planned_not_run
packet_only_generation=planned_not_run
packet_generation_log=${artifact_dir}/packet_generation_summary.txt
requirement_matrix_pretransfer=planned_not_run
requirement_matrix_pretransfer_log=${artifact_dir}/requirement_matrix_pretransfer_output.txt
transfer=planned_not_run
transfer_dry_run=planned_not_run
transfer_dry_run_log=${artifact_dir}/transfer_dry_run_output.txt
transfer_apply_log=${artifact_dir}/transfer_apply_summary.txt
transfer_log_pair=${artifact_dir}/transfer_dry_run_output.txt,${artifact_dir}/transfer_apply_summary.txt
requirement_matrix_posttransfer=planned_not_run
requirement_matrix_posttransfer_log=${artifact_dir}/requirement_matrix_posttransfer_output.txt
requirement_matrix_log_pair=${artifact_dir}/requirement_matrix_pretransfer_output.txt,${artifact_dir}/requirement_matrix_posttransfer_output.txt
requirement_matrix_pair_reader=planned_not_run
requirement_matrix_pair_reader_log=${artifact_dir}/requirement_matrix_pair_reader_output.txt
closure_packet_evidence_check=planned_not_run
closure_packet_evidence_check_log=${artifact_dir}/closure_packet_evidence_check_output.txt
closure_audit=planned_not_run
closure_audit_log=${artifact_dir}/closure_audit_output.txt
summary_reader=planned_not_run
summary_reader_log=${artifact_dir}/summary_reader_output.txt
summary_reader_matrix_pair_requirement=--require-matrix-pair-ready
command_plan_log_set=${artifact_dir}/packet_generation_summary.txt,${artifact_dir}/requirement_matrix_pretransfer_output.txt,${artifact_dir}/transfer_dry_run_output.txt,${artifact_dir}/transfer_apply_summary.txt,${artifact_dir}/requirement_matrix_posttransfer_output.txt,${artifact_dir}/requirement_matrix_pair_reader_output.txt,${artifact_dir}/closure_packet_evidence_check_output.txt,${artifact_dir}/closure_audit_output.txt,${artifact_dir}/summary_reader_output.txt
closure_decision_log_set=${artifact_dir}/requirement_matrix_pair_reader_output.txt,${artifact_dir}/closure_packet_evidence_check_output.txt,${artifact_dir}/closure_audit_output.txt,${artifact_dir}/summary_reader_output.txt
final_closure_complete_required=final_closure_complete=yes
required_external_workflows=usb_accessory_workflows,usb_dac_audio_workflow,usb_mouse_workflow,usb_keyboard_workflow,usb_storage_workflow,bluetooth_hfp_voice_workflow
drminfo_required_observed_fields=widevine_security_level_value,hdcp_level_value
prime_streaming_required_observed_fields=playback_quality_observed,exit_navigation_method_observed,exit_navigation_result_observed
prime_download_required_observed_fields=playback_quality_observed,download_quality_setting_observed,download_size_observed,exit_navigation_method_observed,exit_navigation_result_observed
location_required_observed_fields=google_maps_marker_observed,network_provider_state_observed,fused_provider_state_observed,gps_feature_absence_observed,location_permission_state_observed
google_play_required_observed_fields=new_install_package_observed,updated_package_observed,update_version_before_observed,update_version_after_observed
power_required_observed_fields=baseline_duration_observed,thermal_watch_duration_observed,thermal_state_observed,charging_duration_observed,battery_delta_observed,suspend_resume_cycle_count_observed,folio_close_open_cycle_count_observed
practical_apps_required_external_fields=usb_accessory_workflows_positive,usb_dac_audio_workflow_positive,usb_mouse_workflow_positive,usb_keyboard_workflow_positive,usb_storage_workflow_positive,bluetooth_hfp_voice_workflow_positive
practical_apps_required_observed_fields=practical_app_package_versions_observed,onepassword_workflow_observed,firefox_workflow_observed,adguard_workflow_observed,kindle_workflow_observed,prime_non_protected_ui_observed,notifications_or_background_resume_observed,network_transition_observed,usb_accessory_workflows_observed,usb_dac_audio_workflow_observed,usb_mouse_workflow_observed,usb_keyboard_workflow_observed,usb_storage_workflow_observed,bluetooth_hfp_voice_workflow_observed
safe_path_required_observed_fields=safe_path_bundle_observed,slot_b_recovery_slot_observed,recovery_adb_serial_observed,recovery_battery_state_observed,slot_a_android_slot_observed,slot_a_android_transport_observed,userdata_metadata_state_observed,boot_chain_topology_check_observed,slot_b_recovery_mutation_review_observed
gate7_required_external_fields=bluetooth_hfp_voice_workflow,usb_accessory_workflows,usb_dac_audio_workflow,usb_mouse_workflow,usb_keyboard_workflow,usb_storage_workflow
gate7_required_core_observed_fields=camera,camera_observed_detail,speaker,speaker_observed_detail,bluetooth,bluetooth_observed_detail,usb,usb_observed_detail,folio,folio_observed_detail
gate7_required_observed_contract_review_fields=observed_field_contracts_reviewed,drminfo_observed_values_reviewed,prime_observed_quality_reviewed,google_play_observed_package_versions_reviewed,location_observed_network_fused_reviewed,power_observed_duration_cycle_reviewed,practical_apps_observed_workflows_reviewed,safe_path_observed_invariants_reviewed
command_plan_reader_require_helpers_arg=--require-helpers
command_plan_reader_require_toolchain_arg=--require-toolchain
command_plan_reader_require_local_ready_arg=--require-local-ready
command_plan_reader_require_decision_logs_arg=--require-decision-logs
command_plan_reader_require_final_summary_pass_arg=--require-final-summary-pass
command_plan_reader_require_executed_complete_arg=--require-executed-complete
command_plan_reader_require_artifact_complete_arg=--require-artifact-complete
recommended_pre_run_check=device/lenovo/kirby/tools/tb321fu_final_closure_command_plan_reader.sh --artifact-dir ${artifact_dir} --require-local-ready
recommended_post_run_check=device/lenovo/kirby/tools/tb321fu_final_closure_command_plan_reader.sh --artifact-dir ${artifact_dir} --require-artifact-complete
recommended_failure_triage_check=device/lenovo/kirby/tools/tb321fu_final_closure_command_plan_reader.sh --artifact-dir ${artifact_dir} --require-decision-logs
recommended_check_sequence=pre_run:device/lenovo/kirby/tools/tb321fu_final_closure_command_plan_reader.sh --artifact-dir ${artifact_dir} --require-local-ready,post_run:device/lenovo/kirby/tools/tb321fu_final_closure_command_plan_reader.sh --artifact-dir ${artifact_dir} --require-artifact-complete
recommended_check_policy=pre_run_use_require_local_ready;post_run_final_claim_use_require_artifact_complete;post_run_failure_triage_use_require_decision_logs_then_summary_fields
artifact_completion_fields=artifact_complete,artifact_completion_blocker,artifact_completion_next_step,artifact_completion_next_command
command_plan_reader_exit_code_map=2=require-files,3=require-helpers,4=require-toolchain,5=require-local-ready,6=require-decision-logs,7=require-final-summary-pass,8=require-executed-complete,9=require-artifact-complete
packet_generator_helper=device/lenovo/kirby/tools/tb321fu_post_source_gki_human_closure_packet.sh
closure_packet_transfer_helper=device/lenovo/kirby/tools/tb321fu_closure_packet_transfer.sh
closure_audit_helper=device/lenovo/kirby/tools/tb321fu_post_source_gki_hardening_closure_audit.sh
closure_packet_evidence_check_helper=device/lenovo/kirby/tools/tb321fu_closure_packet_evidence_check.sh
closure_summary_reader_helper=device/lenovo/kirby/tools/tb321fu_closure_audit_summary_reader.sh
requirement_matrix_helper=device/lenovo/kirby/tools/tb321fu_final_closure_requirement_matrix.sh
requirement_matrix_packet_arg=--packet-dir
requirement_matrix_require_present_arg=--require-present
requirement_matrix_require_schema_arg=--require-schema
requirement_matrix_require_packet_ready_arg=--require-packet-ready
requirement_matrix_status_fields=packet_ready_status,next_step,packet_schema_status,packet_schema_value,expected_closure_schema,missing_required_packet_env_count,first_blocking_item,first_blocking_status,first_blocking_packet_file,first_blocking_next_action
requirement_matrix_pair_identity_fields=matrix_log_pair_same_packet_dir,matrix_log_pair_same_schema
requirement_matrix_log_pair_reader=device/lenovo/kirby/tools/tb321fu_final_closure_matrix_log_pair_reader.sh
requirement_matrix_log_pair_reader_require_ready_arg=--require-ready
toolchain_helper_set=device/lenovo/kirby/tools/tb321fu_post_source_gki_human_closure_packet.sh,device/lenovo/kirby/tools/tb321fu_closure_packet_transfer.sh,device/lenovo/kirby/tools/tb321fu_post_source_gki_hardening_closure_audit.sh,device/lenovo/kirby/tools/tb321fu_closure_packet_evidence_check.sh,device/lenovo/kirby/tools/tb321fu_closure_audit_summary_reader.sh,device/lenovo/kirby/tools/tb321fu_final_closure_requirement_matrix.sh,device/lenovo/kirby/tools/tb321fu_final_closure_matrix_log_pair_reader.sh
plan_scope=final_end_to_end_closure_after_reviewed_evidence_exists
packet_only_alternative=device/lenovo/kirby/tools/tb321fu_post_source_gki_human_closure_packet.sh
EOF

cat "${summary_file}"
