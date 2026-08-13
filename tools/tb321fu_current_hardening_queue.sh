#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
    tb321fu_current_hardening_queue.sh [--summary|--queue|--commands|--paths]

Print the current TB321FU hardening queue through the M9.716 RC source freeze.
This helper is local/read-only. It does not use adb, fastboot, launch apps,
run audits, reboot, flash, sideload, or mutate device state.
USAGE
}

mode="summary"
if [[ $# -gt 1 ]]; then
  usage >&2
  exit 2
fi

if [[ $# -eq 1 ]]; then
  case "$1" in
    --summary) mode="summary" ;;
    --queue) mode="queue" ;;
    --commands) mode="commands" ;;
    --paths) mode="paths" ;;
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
fi

print_paths() {
  cat <<'EOF'
active_progress=device/lenovo/kirby/documents/tb321fu_active_progress.md
current_todos=device/lenovo/kirby/documents/20260811_m9.678_post_play_runtime_implementation_todos.md
current_perf_ucsi_frp=device/lenovo/kirby/documents/20260811_m9.679_perf_ucsi_frp_implementation.md
current_perf_consumer=device/lenovo/kirby/documents/20260811_m9.687_perf_camera_prime_interboot_blackout.md
current_perf_closure=device/lenovo/kirby/documents/20260811_m9.688_perf003_human_prime_closure.md
current_perf_ucsi_frp_audit=device/lenovo/kirby/documents/20260812_m9.697_perf_ucsi_frp_completion_audit.md
current_ucsi_closure=device/lenovo/kirby/documents/20260812_m9.705_ucsi_wakeup_and_current_perf_retention_closure.md
current_frp_runbook=device/lenovo/kirby/documents/20260812_m9.706_frp_dual_authorization_host_audit_and_runbook.md
prior_frp_gate_doc=device/lenovo/kirby/documents/20260812_m9.707_frp_authorization_gate.md
current_frp_gate_doc=device/lenovo/kirby/documents/20260812_m9.708_frp_authorization_provenance_gate_v2.md
current_frp_candidate=device/lenovo/kirby/documents/20260812_m9.709_frp_property_gate_e_candidate_positive.md
current_frp_gate_f_runbook=device/lenovo/kirby/documents/20260812_m9.710_frp_gate_f_authorization_runbook.md
current_frp_gate_f_host_gates=device/lenovo/kirby/documents/20260812_m9.711_frp_gate_f_fail_closed_host_preparation.md
current_frp_gate_f_persistence_executor=device/lenovo/kirby/documents/20260812_m9.712_frp_gate_f_persistence_reboot_executor.md
current_frp_gate_f_preflight=device/lenovo/kirby/tools/tb321fu_frp_gate_f_preflight.sh
current_frp_gate_f_pin_observer=device/lenovo/kirby/tools/tb321fu_frp_gate_f_pin_observer.sh
current_frp_gate_f_persistence_reboot=device/lenovo/kirby/tools/tb321fu_frp_gate_f_persistence_reboot.sh
current_frp_gate_f_recovery_reset_observer_doc=device/lenovo/kirby/documents/20260812_m9.713_frp_gate_f_physical_recovery_reset_observer.md
current_frp_gate_f_recovery_reset_observer=device/lenovo/kirby/tools/tb321fu_frp_gate_f_recovery_reset_observer.sh
current_frp_gate_f_setupwizard_observer_doc=device/lenovo/kirby/documents/20260813_m9.714_frp_gate_f_setupwizard_recovery_observer.md
current_frp_gate_f_setupwizard_observer=device/lenovo/kirby/tools/tb321fu_frp_gate_f_setupwizard_recovery_observer.sh
current_frp_gate_f_closure=device/lenovo/kirby/documents/20260813_m9.715_frp_gate_f_runtime_closure.md
current_release_candidate=device/lenovo/kirby/documents/20260813_m9.716_release_candidate_source_commit.md
current_frp_gate=device/lenovo/kirby/tools/tb321fu_frp_authorization_gate.sh
current_frp_gate_fixtures=device/lenovo/kirby/tools/tb321fu_frp_authorization_gate_fixture_tests.sh
current_recovery_ui=device/lenovo/kirby/documents/20260811_m9.680_recovery_battery_fastbootd_identity.md
current_closure=device/lenovo/kirby/documents/20260811_m9.677_recovery_metadata_clean_reinstall.md
current_build=device/lenovo/kirby/documents/20260811_m9.675_clean_no_ccache_build_host_closure.md
current_source_doc_audit=device/lenovo/kirby/documents/20260810_m9.670_source_documentation_consistency_audit.md
power_closure=device/lenovo/kirby/documents/20260810_m9.672_m9650_unplugged_screen_off_power_closure.md
recovery_default_off_candidate=device/lenovo/kirby/documents/20260810_m9.673_recovery_adb_default_off_candidate.md
recovery_default_off_closure=device/lenovo/kirby/documents/20260810_m9.674_recovery_adb_default_off_physical_closure.md
maintenance_guide=device/lenovo/kirby/documents/20260810_m9.671_vendor_device_kernel_maintenance_guide.md
maintenance_review_prompts=device/lenovo/kirby/documents/20260810_m9.671_maintenance_guide_review_prompts.md
power_root_cause=device/lenovo/kirby/documents/20260809_m9.650_battery_drain_and_post_boot_power_regression.md
recovery_menu_fix=device/lenovo/kirby/documents/20260810_m9.666_guardian_status_pipe_inheritance_fix.md
component_matrix=device/lenovo/kirby/documents/tb321fu_component_quality_matrix.md
source_model=device/lenovo/kirby/documents/tb321fu_source_tree_cleanup_official_device_model.md
source_patch_manifest=device/lenovo/kirby/source_patches/lineage-23.2/manifest.tsv
current_artifact=/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T
current_ucsi_artifact=/mnt/ssd2/tb321fu_image_backups/m9702_ucsi_usb_strict_kwl_20260812_01
perf_consumer_artifact=/mnt/ssd2/tb321fu_image_backups/m9687_perf_consumer_human_closure_20260811_01
perf_core_artifact=/mnt/ssd2/tb321fu_image_backups/m9686_perf_retry_cessation_playing_gate_20260811_01
EOF
}

print_summary() {
  cat <<'EOF'
current_queue_version=M9.716
runtime_checkpoint=m9715_frp_gate_f_machine_human_pass_slot_a
current_queue_classification=m9716_m9715_release_candidate_source_rc1
live_slot=a
live_build_variant=user
live_adb_uid=2000
live_debuggable=0
live_selinux=Enforcing
live_encryption=encrypted
live_snapshot_update_status=none
live_slot_successful=yes
gapps_state=official_separate_exact_bases_and_privileged_updates_coherent
power_post_boot_state=four_walt_stock_minima_lpm_s2idle_pass
prior_runtime_power_unplugged_state=m9669_107m33s_suspend_98.902pct_full_idle_96.867pct_level_77_to_77
component_sanity=perf_consumer_camera_prime_youtube_frame_pacing_ucsi_interactions_pass
keymint_state=not_repeated_on_m9681_perf_carrier
recovery_a_state=m9682_battery_title_default_off_sideload_menu_android_return_pass
recovery_b_state=m9675_default_off_manual_enable_verified_gapps_sideload_pass
source_patch_stack=25_of_25_status_check_reverse_check_pass
vendor_payload_static_check=not_green_2_duplicate_destinations_4_staged_unselected_dt_needed
active_runtime_gate=frp_m9715_explicit_owner_challenge_recovery_final_persistence_pass
exact_unplug_charge_counter=unavailable_do_not_infer
release_source_followup=default_off_source_and_runtime_gate_closed
clean_build_state=m9675_empty_out_ccache_disabled_pass
release_candidate_tag=tb321fu-m9.715-rc1-source
exact_rc_clean_build=not_performed
next_clean_build_authorization=prohibited_until_new_explicit_human_permission
device_write_pending=no_m9715_gate_f_complete
closed_implementation_todos=PERF-003,SELINUX-UCSI-WAKEUP-001,SECURITY-FRP-001
open_implementation_todos=none
EOF
}

print_queue() {
  cat <<'EOF'
# TB321FU current hardening queue through M9.716

## Source release candidate

The current device/vendor source is frozen as
`tb321fu-m9.715-rc1-source`. This is a source RC backed by the M9.675 clean
base and the later narrow runtime gates through M9.715; it is not a new
exact-tag build, OTA, owner-signed release, or commercial promotion.

## Current runtime

The M9.709 FRP vendor/vbmeta carrier is booted over the M9.690 narrow UCSI
carrier, M9.681 PERF carrier and
M9.677/M9.675 successful slot-A development-signing `user` build: uid-2000
non-root ADB, debug 0,
Enforcing, encrypted, setup complete,
and Virtual A/B terminal `none`. The unchanged official MindTheGapps package
is separate, AVB/FEC-finalized and coherent with the preserved updates. Fresh
setup, a normal second boot, Play/GMS processes, four exact bases, empty crash
buffers and zero strict AVB/verity/FEC errors pass. The post-boot scripts drive
all four clusters to `walt` and exact Stock minimum frequencies. M9.675 remains
commercially ineligible because its APK/APEX/platform/OTA signing is public
AOSP development signing.

## Implementation tickets

M9.678 registered three evidence-backed source ToDos. M9.688 closes
`PERF-003`, M9.705 closes `SELINUX-UCSI-WAKEUP-001`, and M9.715 closes
`SECURITY-FRP-001`; none remains open:

- `SECURITY-FRP-001`: restore the exact Stock `ro.frp.pst` contract and
  `persistent_data_block`. M9.709 restores the exact property, passes three
  consecutive service-stable normal boots and the same-byte/version Finamp
  package-replace gate, and has final Opus 5 approval with zero blockers. It is
  candidate-positive at Gate E and is closed by M9.715's separately authorized
  Gate F factory-reset/FRP lifecycle and recoverability pass. M9.706 proves normal
  Recovery cannot take a raw
  preimage and requires A/no preimage, B/an explicitly authorized temporary
  rooted-Recovery lane, or C/defer, independently from first-boot permission;
  destructive lifecycle validation required separate authority later supplied
  and consumed by M9.715. M9.708
  supersedes M9.707 with the Opus-5-approved v2 host gate: authorization boot
  context, three source revisions, complete dirty-state/content binding and
  exact review mappings. It grants no authority; throwaway-repo fixtures pass
  7 positive and 75 negative cases with no device-tool or Git-write contact.
  The selected human choice was A/no preimage with first boot allowed; no raw
  equality or no-mutation claim is made.
  M9.710 freezes the exact one-reset Choice-A lifecycle/recoverability
  runbook and has final Opus 5 approval with zero blockers. At that milestone
  it granted no authority until every canonical field was supplied exactly;
  M9.715 later consumed those fields without reusing the earlier
  preimage/first-boot choices.
  M9.711 adds a fail-closed authorization/preflight/PIN observation chain with
  exact implementation-review provenance, physical Settings OEM-unlock UI
  evidence, exact-five-line PDB status and 3 positive/131 negative host
  fixtures. M9.712 adds a separate exactly-one persistence-reboot
  executor with retained Settings-evidence binding and 1 positive/29 negative
  fake-device fixtures. M9.711 and hardened M9.712 retain final zero-blocker
  Opus approval. After the user waived further Claude review, M9.713-M9.714
  received final zero-blocker exact-hash Codex audits. M9.713 adds a
  human-physical one-reset observer with strict
  arm binding, one-shot finish, PII-before-storage filtering, exact Recovery
  identity, physical UI/battery confirmation and wipe-signal ordering;
  fixtures pass 1 positive/37 negative.
  M9.714 completes the host chain with the SetupWizard previous-owner
  challenge/recovery and final-persistence observer. It binds the exact M9.713
  result and physical observation, stops on a first credential rejection, and
  permits one nonretrying final normal reboot only after full post-setup
  validation plus matching post-reset Settings bootloader-unlocked UI;
  fixtures pass 1 positive/50 negative. M9.715 then completes the real
  one-reset lifecycle: private PIN persistence, explicit previous-owner
  challenge, one accepted prior-account attempt, Home/authenticated Play and
  exactly one final normal reboot all pass. Final Android is slot A,
  user/debug-0/Enforcing/encrypted with PDB found and one Google account by
  count only. No credential identifier, second reset, raw FRP access,
  fastboot, partition write, clean build or ccache change occurred. The
  complete host fixture chain remains historical preparation; M9.715 is the
  runtime closure authority.
- `SELINUX-UCSI-WAKEUP-001` is closed: the stable UCSI2 wakeup prefix passes
  compiled semantics, ten boots, screen/folio/USB interactions, explicit human
  observation, zero broad AVC and current-carrier PERF retention.
Use the M9.678-M9.710 documents printed by `--paths` for cause boundaries,
prohibited shortcuts and closure criteria. `VENDOR-GEN-001` and
`VENDOR-CHECK-001` remain existing maintenance debt and are not duplicated by
these tickets.

## Power gate closed

M9.672 proved 107m33s unplugged and folio-closed on the prior M9.669/M9.658
runtime with 98.902% non-running
suspend, 96.867% full DeviceIdle, battery level 77% to 77%, no thermal event,
stable boot identity, and no crash. The exact pre-unplug µAh counter was not
available and is not inferred. That long power gate and the full KeyMint,
folio and human matrix have not been repeated on the M9.681 carrier; do not
transfer them as current-candidate acceptance. M9.687 separately closes camera
retention and leaves protected playback open as documented below.

## Recovery UI and security closure

M9.674 closed the restored M9.617/M9.634 default-off Recovery-A policy.
No ADB before action, physical Enable ADB alone, fresh-boot reset, Apply update
alone with sideload-only/shell-closed transport, cancel/menu without ADB, and
Android non-root/Enforcing return all pass. M9.675 Recovery B independently
passed one-action verified GApps sideload, menu return, physical Enable ADB,
uid-2000 shell and Enforcing restoration.

M9.682 closes both reopened UI tickets on the exact new Recovery A. The missing
Stock-compatible 202504 deepest-file proc genfs label had prevented Recovery
init from enabling ADSP sysfs firmware fallback, so PMIC GLINK never published
power supplies. The narrow exact-file label restores the existing allow
without generic proc write access or a genfs-version bump. Warm Recovery showed
`95+`; a fully powered-off cold Recovery showed `94%+`, with `+` disappearing
unplugged and returning after reconnection. Android BatteryService then matched
at level 94. Fastbootd visibly showed `kirby (TB321FU)`. Default-off, physical
uid-2000 Enforcing ADB, Apply-update-only sideload with ordinary shell closed,
cancel/menu without ADB, and Android user/debug-0/Enforcing/encrypted return all
pass. `RECOVERY-BATTERY-001` and `RECOVERY-FASTBOOTD-TITLE-001` are closed.

The exact M9.681 four-blob Stock closure remains the PERF payload base under
the installed M9.690 UCSI vendor/ODM/vbmeta carrier. M9.683
proves registration and process stability over ten boots. M9.684 proves the
workload gate fails closed on a real paused foreground negative control.
M9.685 exposes that the success line is verbose-only while failure is
unconditional and retries every sub-90-Hz commit until the composer latches a
successful call. M9.686's reviewed fail-closed retry-cessation lane passes a
75-second playing workload with continuous media/frame progress, one stable
boot/PERF/composer process, 60 Hz throughout, the large-composition path live,
verbose logging disabled, exact source/candidate hashes, and zero provider,
target-init, composer hint, fatal or focused-AVC failures. An ordinary quiet
window without the explicit same-process prior failure remains `unexercised`
and fails. PASR remains parked and unselected because it is proven non-blocking
for this CPUHint path; only a measured workload-scale deficiency attributable
to PASR or a required memory-offline feature can reopen it. M9.687 closes the
camera still/video/preview retention row and records the prior-boot Prime
blackout plus the replacement boot's human-visible streaming/downloaded and
machine Widevine/secure-HEVC evidence. M9.688 applies the human's explicit
final Prime pass. The previous blackout stays as a truthful non-blocking
observation rather than receiving an invented cause. The preserved M9.686
gfxinfo additionally proves 768 frames with 10 janky/deadline-missed frames
(1.3021%), two legacy janky frames, zero missed-vsync increase, and unchanged
8/12/14/16 ms percentiles. Registration, ten-boot stability, real hint
operation, power, thermal, camera, protected playback, practical apps, frame
pacing, provenance and failback all pass; `PERF-003` is closed. M9.705 closes
`SELINUX-UCSI-WAKEUP-001` after the narrow stable-prefix policy passes ten
boots, screen/folio/USB interactions, explicit human observations, zero broad
AVC, and M9.704 current-carrier PERF retention. M9.706 kept FRP fully
untouched while replacing the unavailable normal-Recovery backup assumption with
the explicit A/no-preimage, B/temporary-rooted-Recovery, or C/defer decision,
independent of the potentially mutating first boot. M9.708 supplies the
superseding fail-closed v2 host-only consistency gate for those records.
M9.709 consumes Choice A plus allowed first boot, passes Gate E and leaves
Gate F separately unauthorized. M9.710 supplies its final reviewed exact
authorization contract. M9.711's fail-closed preflight/PIN chain and M9.712's
persistence executor are host-fixture-positive and Opus-approved. M9.713-M9.714
add Codex-audited physical-reset and SetupWizard/final-persistence observation
machinery, but no canonical
human authorization has been received and no lifecycle action has run. A wider release
qualification or private production signing remains separately scoped work.

Do not start another clean build, delete `out`, or clear/disable ccache until
the human gives a new explicit authorization. Runtime and read-only host gates
may continue; this restriction supersedes any older automatic final-build
instruction.

The strict vendor-payload helper is also not green: the generated vendor make
file has two identical audio XML copy destinations, while four unresolved
DT_NEEDED names belong to staged GNSS/XTRA/LOWI blobs not selected by current
build files. Treat the first as generated-source hygiene and the second as
checker scope debt; neither is direct evidence of an M9.677 runtime linker
failure. Resolve them through a separately reviewed source change before using
that helper as a future promotion gate.

The current device/vendor/kernel maintenance guide and the separate read-only
Codex/Claude review prompts are printed by `--paths`. Independent review is
documentation follow-up and does not authorize source edits, a build, or any
device contact.
EOF
}

print_commands() {
  cat <<'EOF'
# Safe host-only source checks; these do not contact the tablet.
cd /mnt/ssd2/lineage-23-TB321FU
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh status
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh check
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh reverse-check

# Runtime scripts are intentionally not printed here: carrier installation must
# use a reviewed, signed manifest and serial-scoped commands. The raw FRP
# partition remains outside every carrier.
EOF
}

case "$mode" in
  summary) print_paths; print_summary ;;
  paths) print_paths ;;
  queue) print_queue ;;
  commands) print_commands ;;
esac
