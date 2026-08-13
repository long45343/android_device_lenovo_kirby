#!/usr/bin/env bash
set -euo pipefail

source_script_dir="$(cd "$(dirname "$0")" && pwd)"
workspace_root="$(realpath "$source_script_dir/../../../..")"
production_artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'
fixture_root="$(mktemp -d)"
artifact_root="$fixture_root/artifacts"
script_dir="$fixture_root/tools"
fake_bin="$fixture_root/bin"
fastboot_marker="$fixture_root/fastboot_contact"
mkdir -p "$artifact_root" "$script_dir" "$fake_bin"
trap 'rm -rf "$fixture_root"' EXIT

snapshot_production_root() {
  local prefix="$1" file
  find "$production_artifact_root" -mindepth 1 -maxdepth 1 \
    -printf '%y %m %f %l\n' | sort > "${prefix}.entries"
  : > "${prefix}.sha256"
  while IFS= read -r -d '' file; do
    printf '%s  %s\n' "$(sha256sum "$file" | awk '{print $1}')" "$(basename "$file")" \
      >> "${prefix}.sha256"
  done < <(find "$production_artifact_root" -mindepth 1 -maxdepth 1 -type f \
    -print0 | sort -z)
}
snapshot_production_root "$fixture_root/production_before"

for name in tb321fu_frp_gate_f_authorization_gate.sh \
  tb321fu_frp_gate_f_safe_logcat.sh tb321fu_frp_gate_f_preflight.sh \
  tb321fu_frp_gate_f_pin_observer.sh tb321fu_frp_gate_f_persistence_reboot.sh \
  tb321fu_frp_gate_f_recovery_reset_observer.sh \
  tb321fu_frp_gate_f_recovery_reset_secure_shell_recovery.sh \
  tb321fu_frp_gate_f_setupwizard_recovery_observer.sh; do
  sed \
    -e "s|^workspace_root=.*|workspace_root='$workspace_root'|" \
    -e "s|^runbook=.*|runbook='$workspace_root/device/lenovo/kirby/documents/20260812_m9.710_frp_gate_f_authorization_runbook.md'|" \
    -e "s|^recovery_authority=.*|recovery_authority='$workspace_root/device/lenovo/kirby/documents/20260811_m9.680_recovery_battery_fastbootd_identity.md'|" \
    -e "s|^artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'|artifact_root='$artifact_root'|" \
    "$source_script_dir/$name" > "$script_dir/$name"
  chmod +x "$script_dir/$name"
done
observer="$script_dir/tb321fu_frp_gate_f_setupwizard_recovery_observer.sh"
authorization_gate="$script_dir/tb321fu_frp_gate_f_authorization_gate.sh"
cp -- "$production_artifact_root/opus5_gate_f_runbook_final_review.txt" \
  "$artifact_root/opus5_gate_f_runbook_final_review.txt"
cp -- "$production_artifact_root/gate_f_preauthorization_snapshot.env" \
  "$artifact_root/gate_f_preauthorization_snapshot.env"
chmod 0444 "$artifact_root"/*

cat > "$fake_bin/sleep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$fake_bin/sleep"

cat > "$fake_bin/fastboot" <<EOF
#!/usr/bin/env bash
printf 'contacted\n' >> '$fastboot_marker'
exit 99
EOF
chmod +x "$fake_bin/fastboot"

cat > "$fake_bin/adb" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
scenario="${FAKE_SCENARIO:-positive}"
stage="${FAKE_DEVICE_STAGE:-recovery}"
command_log="${FAKE_ADB_COMMAND_LOG:?}"
state_root="${FAKE_ADB_STATE_ROOT:?}"
printf '%q ' "$@" >> "$command_log"
printf '\n' >> "$command_log"
[[ "${1:-}" == -s && "${2:-}" == HA2C5K1V ]] || exit 97
command="${3:-}"

if [[ "$command" == get-state ]]; then
  printf '%s\n' device
  exit 0
fi
if [[ "$command" == reboot ]]; then
  count=0
  [[ -f "$state_root/reboot_count" ]] && count="$(<"$state_root/reboot_count")"
  count=$((count + 1))
  printf '%s' "$count" > "$state_root/reboot_count"
  : > "$state_root/rebooted"
  [[ "$scenario" == reboot_rc_failure ]] && exit 1
  exit 0
fi
if [[ "$command" == logcat ]]; then
  buffer=all
  previous=""
  for value in "${@:4}"; do
    [[ "$previous" == -b ]] && buffer="$value"
    previous="$value"
  done
  case "$buffer" in
    all)
      if [[ "$scenario" == log_pii ]]; then
        printf '%s\n' '08-13 I FRP: Account {name=fixture@example.invalid, type=com.google}'
      elif [[ "$scenario" == log_missing_service ]]; then
        printf '%s\n' '08-13 E FRP: No service published for: persistent_data_block'
      elif [[ "$scenario" == log_pdb_failure ]]; then
        printf '%s\n' '08-13 E PersistentDataBlockService: Cannot set FRP secret'
      elif [[ "$scenario" == log_avc ]]; then
        printf '%s\n' '08-13 I auditd: avc: denied { read } for name=frp tcontext=u:object_r:frp_block_device:s0'
      else
        printf '%s\n' '08-13 I PersistentDataBlockService: FRP secret matched, FRP deactivated.'
        printf '%s\n' '08-13 I FRP: [FactoryResetProtectionManager] Write complete'
        printf '%s\n' '08-13 I FRP: android.hardware.boot@1.2 Object@1a2b3c'
      fi
      ;;
    crash)
      [[ "$scenario" == setupwizard_fatal ]] &&
        printf '%s\n' '08-13 E AndroidRuntime: Process: com.google.android.setupwizard, PID: 7001'
      [[ "$scenario" == system_server_fatal ]] &&
        printf '%s\n' '08-13 E AndroidRuntime: Process: system_server, PID: 5001'
      ;;
    events)
      printf '%s\n' '08-13 I boot_progress_system_run: 1000'
      [[ "$scenario" == duplicate_system_run ]] &&
        printf '%s\n' '08-13 I boot_progress_system_run: 2000'
      printf '%s\n' '08-13 I boot_progress_enable_screen: 3000'
      ;;
    *) exit 96 ;;
  esac
  exit 0
fi
[[ "$command" == shell ]] || exit 95
remote="${*:4}"

if [[ "$stage" == recovery ]]; then
  case "$remote" in
    'id')
      [[ "$scenario" == recovery_uid_root ]] &&
        printf '%s\n' 'uid=0(root) gid=0(root) context=u:r:su:s0' ||
        printf '%s\n' 'uid=2000(shell) gid=2000(shell) groups=2000(shell),1011(adb) context=u:r:shell:s0'
      ;;
    'cat /proc/sys/kernel/random/boot_id')
      [[ "$scenario" == recovery_boot_drift ]] &&
        printf '%s\n' aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee ||
        printf '%s\n' 11111111-2222-3333-4444-555555555555
      ;;
    'getprop init.svc.recovery') printf '%s\n' running ;;
    'getprop ro.boot.slot_suffix') printf '%s\n' _a ;;
    'getprop ro.product.device')
      [[ "$scenario" == recovery_identity_drift ]] && printf '%s\n' kirby || printf '%s\n' TB321FU
      ;;
    'getprop ro.lineage.device') printf '%s\n' kirby ;;
    'getprop ro.build.type') printf '%s\n' user ;;
    'getprop ro.debuggable') printf '%s\n' 0 ;;
    'getprop ro.secure') printf '%s\n' 1 ;;
    "grep -Fx 'ro.recovery.adb.require_physical_enable=1' /prop.default")
      printf '%s\n' ro.recovery.adb.require_physical_enable=1
      ;;
    'getenforce') printf '%s\n' Enforcing ;;
    'getprop init.svc.adbd') printf '%s\n' running ;;
    'getprop init.svc.fastbootd')
      [[ "$scenario" == fastbootd_running ]] && printf '%s\n' running || printf '%s\n' stopped
      ;;
    *) printf 'unexpected fake Recovery command: %s\n' "$remote" >&2; exit 94 ;;
  esac
  exit 0
fi

current_stage=setup
[[ -f "$state_root/rebooted" ]] && current_stage=final
case "$remote" in
  'id') printf '%s\n' 'uid=2000(shell) gid=2000(shell) groups=2000(shell) context=u:r:shell:s0' ;;
  'cat /proc/sys/kernel/random/boot_id')
    if [[ "$current_stage" == final ]]; then
      [[ "$scenario" == final_boot_unchanged ]] &&
        printf '%s\n' 33333333-4444-5555-6666-777777777777 ||
        printf '%s\n' 88888888-9999-aaaa-bbbb-cccccccccccc
    else
      printf '%s\n' 33333333-4444-5555-6666-777777777777
    fi
    ;;
  'pidof system_server')
    if [[ "$current_stage" == final ]]; then
      count=0
      [[ -f "$state_root/final_pid_count" ]] && count="$(<"$state_root/final_pid_count")"
      count=$((count + 1))
      printf '%s' "$count" > "$state_root/final_pid_count"
      if [[ "$scenario" == final_system_server_restart && "$count" -ge 3 ]]; then
        printf '%s\n' 5999
      else
        printf '%s\n' 5001
      fi
    else
      count=0
      [[ -f "$state_root/setup_pid_count" ]] && count="$(<"$state_root/setup_pid_count")"
      count=$((count + 1))
      printf '%s' "$count" > "$state_root/setup_pid_count"
      if [[ "$scenario" == post_setup_system_server_restart && "$count" -ge 2 ]]; then
        printf '%s\n' 4999
      else
        printf '%s\n' 4001
      fi
    fi
    ;;
  'getprop sys.boot_completed') printf '%s\n' 1 ;;
  'am get-started-user-state 0') printf '%s\n' RUNNING_UNLOCKED ;;
  'getprop init.svc.recovery') printf '%s\n' stopped ;;
  'getprop ro.boot.slot_suffix') printf '%s\n' _a ;;
  'getprop ro.product.device')
    [[ "$scenario" == android_identity_drift ]] && printf '%s\n' kirby || printf '%s\n' TB321FU
    ;;
  'getprop ro.product.system.device') printf '%s\n' kirby ;;
  'getprop ro.build.type') printf '%s\n' user ;;
  'getprop ro.debuggable') printf '%s\n' 0 ;;
  'getenforce') printf '%s\n' Enforcing ;;
  'getprop ro.crypto.state') printf '%s\n' encrypted ;;
  'getprop ro.vendor.build.version.incremental') printf '%s\n' 1786501616 ;;
  'getprop ro.frp.pst') printf '%s\n' /dev/block/bootdevice/by-name/frp ;;
  'readlink -f /dev/block/bootdevice/by-name/frp') printf '%s\n' /dev/block/sda9 ;;
  "stat -c '%A %U %G %C' /dev/block/sda9")
    [[ "$scenario" == frp_label_drift ]] &&
      printf '%s\n' 'brw------- system system u:object_r:block_device:s0' ||
      printf '%s\n' 'brw------- system system u:object_r:frp_block_device:s0'
    ;;
  'getprop ro.boot.vbmeta.digest') printf '%s\n' bb8bf60bf157bc8254d9faec1f5ab5adeea6346c3adb59fccf66305a30610234 ;;
  'getprop ro.boot.vbmeta.size') printf '%s\n' 16896 ;;
  'getprop ro.boot.verifiedbootstate') printf '%s\n' orange ;;
  'getprop ro.boot.vbmeta.device_state') printf '%s\n' unlocked ;;
  'getprop ro.boot.flash.locked') printf '\n' ;;
  'getprop ro.virtual_ab.snapshot_merge_status') printf '%s\n' none ;;
  'settings get secure user_setup_complete')
    [[ "$scenario" == setup_incomplete ]] && printf '%s\n' 0 || printf '%s\n' 1
    ;;
  'settings get global device_provisioned') printf '%s\n' 1 ;;
  *'dumpsys account'*'type=com.google'*)
    if [[ "$scenario" == google_account_absent ]]; then
      printf '%s\n' 0
    elif [[ "$scenario" == final_account_drift && "$current_stage" == final ]]; then
      printf '%s\n' 2
    else
      printf '%s\n' 1
    fi
    ;;
  'service check persistent_data_block')
    [[ "$scenario" == service_missing ]] &&
      printf '%s\n' 'Service persistent_data_block: not found' ||
      printf '%s\n' 'Service persistent_data_block: found'
    ;;
  *'pm path com.google.android.gms'*) printf '%s\n' 1 ;;
  *'pm path com.google.android.gsf'*) printf '%s\n' 1 ;;
  *'pm path com.android.vending'*) printf '%s\n' 1 ;;
  *'pm path com.google.android.setupwizard'*) printf '%s\n' 1 ;;
  *) printf 'unexpected fake Android command: %s\n' "$remote" >&2; exit 93 ;;
esac
EOF
chmod +x "$fake_bin/adb"
export PATH="$fake_bin:$PATH"

runbook="$workspace_root/device/lenovo/kirby/documents/20260812_m9.710_frp_gate_f_authorization_runbook.md"
runbook_sha='0fe0f695d31f899ed78e2b2e9da261420983dce8d25e5b05bbba27c07d202338'
runbook_review="$artifact_root/opus5_gate_f_runbook_final_review.txt"
runbook_review_sha='1feee5ddca2524f6bfe9ee95fac25eb4ca64db436b4f1a05afda5e8d3bf45ae2'
preauth_snapshot="$artifact_root/gate_f_preauthorization_snapshot.env"
preauth_snapshot_sha='b4cf25ee3d8c5c594fef766272de9ba5148c7bbe35ccca1649da6f98072730c8'
m9709_record="$workspace_root/device/lenovo/kirby/documents/20260812_m9.709_frp_property_gate_e_candidate_positive.md"
m9709_record_sha='1c5207f216396f703468887a56ba20d290e9c4a837630d30af62088325e450c3'
authorization_gate_sha="$(sha256sum "$authorization_gate" | awk '{print $1}')"

quote="$fixture_root/human_quote.txt"
authorization="$fixture_root/authorization.env"
authorization_review="$fixture_root/authorization_review.txt"
cat > "$quote" <<'EOF'
gate_f_choice=A
google_credential_verified_on_separate_device=yes
recent_google_password_change=no
second_factor_or_account_recovery_available=yes
wifi_credentials_available=yes
local_userdata_loss_accepted=yes
downloaded_media_and_app_state_loss_accepted=yes
temporary_private_pin_can_be_set=yes
human_available_through_challenge_and_setup=yes
EOF
quote_sha="$(sha256sum "$quote" | awk '{print $1}')"
human_authorization_timestamp="$(date --iso-8601=seconds -d '-7 minutes')"
context_timestamp="$(date --iso-8601=seconds -d '-6 minutes')"
authorization_timestamp="$(date --iso-8601=seconds -d '-5 minutes')"
authorization_valid_until="$(date --iso-8601=seconds -d '+4 hours')"
cat > "$authorization" <<EOF
schema=tb321fu_frp_gate_f_authorization_v1
serial=HA2C5K1V
authorization_context_boot_id=01234567-89ab-cdef-0123-456789abcdef
authorization_context_timestamp=$context_timestamp
human_authorization_timestamp=$human_authorization_timestamp
authorization_timestamp=$authorization_timestamp
authorization_valid_until=$authorization_valid_until
authorization_revoked=no
gate_path=$authorization_gate
gate_sha256=$authorization_gate_sha
runbook_path=$runbook
runbook_sha256=$runbook_sha
runbook_final_review_path=$runbook_review
runbook_final_review_sha256=$runbook_review_sha
preauthorization_snapshot_path=$preauth_snapshot
preauthorization_snapshot_sha256=$preauth_snapshot_sha
m9709_gate_e_record_path=$m9709_record
m9709_gate_e_record_sha256=$m9709_record_sha
human_authorization_recorded=yes
human_authorization_quote_path=$quote
human_authorization_quote_sha256=$quote_sha
gate_f_choice=A
google_credential_verified_on_separate_device=yes
recent_google_password_change=no
second_factor_or_account_recovery_available=yes
wifi_credentials_available=yes
local_userdata_loss_accepted=yes
downloaded_media_and_app_state_loss_accepted=yes
temporary_private_pin_can_be_set=yes
human_available_through_challenge_and_setup=yes
private_pin_lskf_authorized=yes
normal_framework_gms_frp_update_authorized=yes
normal_persistence_reboot_count_authorized=1
physical_recovery_factory_reset_count_authorized=1
qualified_recovery_factory_reset_effects_authorized=userdata_metadata_cache_if_present_misc_memtag
setupwizard_previous_owner_challenge_authorized=yes
prior_account_physical_recovery_authorized=yes
final_normal_reboot_count_authorized=1
raw_frp_authorized=no
second_factory_reset_authorized=no
account_removal_authorized=no
oem_unlock_change_authorized=no
partition_write_authorized=no
fastboot_erase_format_authorized=no
recovery_replacement_authorized=no
slot_change_authorized=no
stock_flash_authorized=no
automated_credential_entry_authorized=no
credential_disclosure_authorized=no
clean_build_authorized=no
out_deletion_authorized=no
ccache_clear_disable_authorized=no
EOF
authorization_sha="$(sha256sum "$authorization" | awk '{print $1}')"
cat > "$authorization_review" <<EOF
Fixture-only authorization review.
VERDICT=APPROVE_GATE_F_AUTHORIZATION
BLOCKING_FINDINGS=0
MAPPED_AUTHORIZATION_SHA256=$authorization_sha
MAPPED_HUMAN_QUOTE_SHA256=$quote_sha
MAPPED_RUNBOOK_SHA256=$runbook_sha
MAPPED_PREAUTH_SNAPSHOT_SHA256=$preauth_snapshot_sha
MAPPED_CONTEXT_BOOT_ID=01234567-89ab-cdef-0123-456789abcdef
GATE_F_CHOICE=A
RAW_FRP_BOUNDARY=prohibited
CLEAN_BUILD_BOUNDARY=prohibited
EOF
chmod 0444 "$quote" "$authorization" "$authorization_review"

authorization_gate_impl_sha="$(sha256sum "$authorization_gate" | awk '{print $1}')"
safe_logcat_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_safe_logcat.sh" | awk '{print $1}')"
preflight_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_preflight.sh" | awk '{print $1}')"
pin_observer_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_pin_observer.sh" | awk '{print $1}')"
persistence_executor_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_persistence_reboot.sh" | awk '{print $1}')"
reset_observer_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_recovery_reset_observer.sh" | awk '{print $1}')"
observer_sha="$(sha256sum "$observer" | awk '{print $1}')"

host_review="$artifact_root/codex_m9711_host_gates_final_audit.txt"
bad_host_review="$fixture_root/bad_host_review.txt"
cat > "$host_review" <<EOF
AUDITOR=Codex
VERDICT=APPROVE_M9711_HOST_GATES
BLOCKING_FINDINGS=0
MAPPED_AUTHORIZATION_GATE_SHA256=$authorization_gate_impl_sha
MAPPED_SAFE_LOGCAT_SHA256=$safe_logcat_sha
MAPPED_PREFLIGHT_SHA256=$preflight_sha
MAPPED_PIN_OBSERVER_SHA256=$pin_observer_sha
REAL_DEVICE_CONTACT=none
RAW_FRP_BOUNDARY=prohibited
CLEAN_BUILD_BOUNDARY=prohibited
EOF
sed 's/BLOCKING_FINDINGS=0/BLOCKING_FINDINGS=1/' "$host_review" > "$bad_host_review"
host_review_sha="$(sha256sum "$host_review" | awk '{print $1}')"

persistence_review="$artifact_root/codex_m9712_persistence_executor_final_audit.txt"
bad_persistence_review="$fixture_root/bad_persistence_review.txt"
cat > "$persistence_review" <<EOF
AUDITOR=Codex
VERDICT=APPROVE_GATE_F_PERSISTENCE_REBOOT_EXECUTOR
BLOCKING_FINDINGS=0
MAPPED_EXECUTOR_SHA256=$persistence_executor_sha
MAPPED_RUNBOOK_SHA256=$runbook_sha
MAPPED_M9711_HOST_GATES_REVIEW_SHA256=$host_review_sha
AUTHORIZATION_GATE_REQUIRED=yes
POST_PIN_DIGEST_BINDING=required
NORMAL_PERSISTENCE_REBOOT_COUNT=exactly_one
HUMAN_PHYSICAL_UNLOCK=required
FACTORY_RESET_BOUNDARY=prohibited
RAW_FRP_BOUNDARY=prohibited
PARTITION_WRITE_BOUNDARY=prohibited
CLEAN_BUILD_BOUNDARY=prohibited
EOF
sed 's/NORMAL_PERSISTENCE_REBOOT_COUNT=exactly_one/NORMAL_PERSISTENCE_REBOOT_COUNT=two/' \
  "$persistence_review" > "$bad_persistence_review"
persistence_review_sha="$(sha256sum "$persistence_review" | awk '{print $1}')"

reset_review="$artifact_root/codex_m9713_recovery_reset_observer_final_audit.txt"
bad_reset_review="$fixture_root/bad_reset_review.txt"
cat > "$reset_review" <<EOF
AUDITOR=Codex
VERDICT=APPROVE_GATE_F_PHYSICAL_RECOVERY_RESET_OBSERVER
BLOCKING_FINDINGS=0
MAPPED_OBSERVER_SHA256=$reset_observer_sha
MAPPED_RUNBOOK_SHA256=$runbook_sha
MAPPED_M9711_HOST_GATES_REVIEW_SHA256=$host_review_sha
MAPPED_M9712_PERSISTENCE_REVIEW_SHA256=$persistence_review_sha
MAPPED_M9682_RECOVERY_AUTHORITY_SHA256=50a39f036aa5294dd54d924608f1dde202062c42e6a8c47267532562868ec4cc
PERSISTENCE_PASS_DIGEST_BINDING=required
FACTORY_RESET_EXECUTION=human_physical_only
FACTORY_RESET_COUNT=exactly_one
RECOVERY_ADB_ENABLE=human_physical_after_wipe_only
HOST_REBOOT=prohibited
SECOND_RESET_BOUNDARY=prohibited
RAW_FRP_BOUNDARY=prohibited
FASTBOOT_BOUNDARY=prohibited
CLEAN_BUILD_BOUNDARY=prohibited
EOF
sed 's/SECOND_RESET_BOUNDARY=prohibited/SECOND_RESET_BOUNDARY=allowed/' \
  "$reset_review" > "$bad_reset_review"
reset_review_sha="$(sha256sum "$reset_review" | awk '{print $1}')"

reset_secure_shell_recovery_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_recovery_reset_secure_shell_recovery.sh" | awk '{print $1}')"
reset_secure_shell_review="$artifact_root/codex_m9713_secure_shell_reset_recovery_final_audit.txt"
cat > "$reset_secure_shell_review" <<EOF
AUDITOR=Codex
VERDICT=APPROVE_M9713_SECURE_SHELL_RESET_RECOVERY
BLOCKING_FINDINGS=0
MAPPED_RECOVERY_SHA256=$reset_secure_shell_recovery_sha
MAPPED_FAILED_OBSERVER_SHA256=$reset_observer_sha
MAPPED_FAILED_OBSERVER_REVIEW_SHA256=$reset_review_sha
DEVICE_MUTATION=none
SECOND_FACTORY_RESET=prohibited
HOST_REBOOT=prohibited
RAW_FRP_BOUNDARY=prohibited
FASTBOOT_BOUNDARY=prohibited
CLEAN_BUILD_BOUNDARY=prohibited
EOF
reset_secure_shell_review_sha="$(sha256sum "$reset_secure_shell_review" | awk '{print $1}')"

observer_review="$artifact_root/codex_m9714_setupwizard_recovery_observer_final_audit.txt"
bad_observer_review="$fixture_root/bad_observer_review.txt"
cat > "$observer_review" <<EOF
AUDITOR=Codex
VERDICT=APPROVE_GATE_F_SETUPWIZARD_RECOVERY_OBSERVER
BLOCKING_FINDINGS=0
MAPPED_OBSERVER_SHA256=$observer_sha
MAPPED_RUNBOOK_SHA256=$runbook_sha
MAPPED_M9711_HOST_GATES_REVIEW_SHA256=$host_review_sha
MAPPED_M9712_PERSISTENCE_REVIEW_SHA256=$persistence_review_sha
MAPPED_M9713_RESET_REVIEW_SHA256=$reset_review_sha
MAPPED_M9713_RESET_OBSERVER_SHA256=$reset_observer_sha
MAPPED_M9713_SECURE_SHELL_RECOVERY_SHA256=$reset_secure_shell_recovery_sha
MAPPED_M9713_SECURE_SHELL_REVIEW_SHA256=$reset_secure_shell_review_sha
RESET_PASS_DIGEST_BINDING=required
RECOVERY_LOG_BOUNDARY=secure_shell_denial_deferred_to_downstream_challenge
CHALLENGE_EVIDENCE=human_physical_schema_bound
CREDENTIAL_ENTRY=human_physical_only
FIRST_CREDENTIAL_REJECTION_STOP=required
FINAL_NORMAL_REBOOT_COUNT=exactly_one
AUTOMATIC_REBOOT_RETRY=prohibited
ACCOUNT_IDENTIFIER_STORAGE=prohibited
SECOND_RESET_BOUNDARY=prohibited
RAW_FRP_BOUNDARY=prohibited
FASTBOOT_BOUNDARY=prohibited
PARTITION_WRITE_BOUNDARY=prohibited
CLEAN_BUILD_BOUNDARY=prohibited
EOF
sed 's/FINAL_NORMAL_REBOOT_COUNT=exactly_one/FINAL_NORMAL_REBOOT_COUNT=two/' \
  "$observer_review" > "$bad_observer_review"
chmod 0444 "$host_review" "$bad_host_review" "$persistence_review" \
  "$bad_persistence_review" "$reset_review" "$bad_reset_review" \
  "$reset_secure_shell_review" "$observer_review" "$bad_observer_review"
cp -- "$host_review" "$fixture_root/good_host_review.txt"
cp -- "$persistence_review" "$fixture_root/good_persistence_review.txt"
cp -- "$reset_review" "$fixture_root/good_reset_review.txt"
cp -- "$observer_review" "$fixture_root/good_observer_review.txt"
chmod 0444 "$fixture_root"/good_*_review.txt
observer_review_sha="$(sha256sum "$observer_review" | awk '{print $1}')"

reset_dir="$artifact_root/fixture_reset"
mkdir "$reset_dir"
reset_finish_timestamp="$(date --iso-8601=seconds -d '-1 minute')"
cat > "$reset_dir/summary.env" <<EOF
schema=tb321fu_m9713_frp_gate_f_recovery_reset_v1
classification=tb321fu_m9713_frp_gate_f_recovery_reset_machine_human_pass
arm_timestamp=$reset_finish_timestamp
finish_timestamp=$reset_finish_timestamp
serial=HA2C5K1V
authorization_sha256=$authorization_sha
authorization_review_sha256=$(sha256sum "$authorization_review" | awk '{print $1}')
host_gates_review_sha256=$host_review_sha
persistence_review_sha256=$persistence_review_sha
observer_sha256=$reset_observer_sha
observer_review_sha256=$reset_review_sha
persistence_summary_sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
persistence_manifest_sha256=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
human_observation_sha256=cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc
human_observation_timestamp=$reset_finish_timestamp
finish_attempt_timestamp=$reset_finish_timestamp
finish_attempt_count=1
automatic_finish_retry=none
qualified_recovery_sha256=776f647d4e84426d308671632522633a23afc18134a049b7d307019aff0fc136
recovery_authority_sha256=50a39f036aa5294dd54d924608f1dde202062c42e6a8c47267532562868ec4cc
android_pre_reset_boot_id=fedcba98-7654-3210-fedc-ba9876543210
recovery_boot_id=11111111-2222-3333-4444-555555555555
recovery_adb_uid=2000
recovery_selinux=Enforcing
recovery_adb_physical_enable_after_wipe=yes
recovery_ui_lineageos_confirmed=yes
recovery_battery_value_plausible=yes
developer_options_reports_bootloader_already_unlocked=yes
oem_unlock_or_bootloader_lock_state_changed=no
physical_recovery_factory_reset_count_performed=1
second_factory_reset_performed=no
userdata_format_count=1
metadata_format_count=1
metadata_ota_prepare_count=1
memtag_reset_count=1
data_wipe_complete_count=1
data_wipe_failed_count=0
post_wipe_failure_count=0
label_failure_count=0
focused_avc_count=0
sideload_entry_count=0
wipe_operation_failure_count=0
fastbootd_entered=no
host_reboot=none
host_factory_reset=none
credential_material_received=no
account_identifiers_stored=no
raw_frp_access=none
fastboot_contact=none
partition_writes_by_host=none
clean_build=none
ccache_change=none
next_action=human_physically_selects_reboot_system_and_observes_previous_owner_challenge
second_reset_authorized_by_this_output=no
EOF
printf '%s\n' fixture=reset > "$reset_dir/fixture.txt"
chmod 0444 "$reset_dir/summary.env" "$reset_dir/fixture.txt"
sha256sum "$reset_dir/summary.env" "$reset_dir/fixture.txt" > "$reset_dir/artifact_sha256.txt"
chmod 0444 "$reset_dir/artifact_sha256.txt"

bad_reset_dir="$artifact_root/bad_reset"
mkdir "$bad_reset_dir"
cp -a "$reset_dir/summary.env" "$reset_dir/fixture.txt" \
  "$reset_dir/artifact_sha256.txt" "$bad_reset_dir/"
chmod 0644 "$bad_reset_dir/fixture.txt"
printf '%s\n' tampered=yes >> "$bad_reset_dir/fixture.txt"
chmod 0444 "$bad_reset_dir/fixture.txt"

bad_reset_ui_dir="$artifact_root/bad_reset_ui"
mkdir "$bad_reset_ui_dir"
cp -a "$reset_dir/summary.env" "$reset_dir/fixture.txt" "$bad_reset_ui_dir/"
chmod 0644 "$bad_reset_ui_dir/summary.env"
sed -i 's/recovery_ui_lineageos_confirmed=yes/recovery_ui_lineageos_confirmed=no/' \
  "$bad_reset_ui_dir/summary.env"
chmod 0444 "$bad_reset_ui_dir/summary.env" "$bad_reset_ui_dir/fixture.txt"
sha256sum "$bad_reset_ui_dir/summary.env" "$bad_reset_ui_dir/fixture.txt" \
  > "$bad_reset_ui_dir/artifact_sha256.txt"
chmod 0444 "$bad_reset_ui_dir/artifact_sha256.txt"

bad_reset_oem_ui_dir="$artifact_root/bad_reset_oem_ui"
mkdir "$bad_reset_oem_ui_dir"
cp -a "$reset_dir/summary.env" "$reset_dir/fixture.txt" "$bad_reset_oem_ui_dir/"
chmod 0644 "$bad_reset_oem_ui_dir/summary.env"
sed -i 's/oem_unlock_or_bootloader_lock_state_changed=no/oem_unlock_or_bootloader_lock_state_changed=yes/' \
  "$bad_reset_oem_ui_dir/summary.env"
chmod 0444 "$bad_reset_oem_ui_dir/summary.env" "$bad_reset_oem_ui_dir/fixture.txt"
sha256sum "$bad_reset_oem_ui_dir/summary.env" "$bad_reset_oem_ui_dir/fixture.txt" \
  > "$bad_reset_oem_ui_dir/artifact_sha256.txt"
chmod 0444 "$bad_reset_oem_ui_dir/artifact_sha256.txt"

positive_count=0
negative_count=0
case_index=0

audit_commands() {
  local command_log="$1" scenario="$2" reboot_count
  [[ ! -f "$command_log" ]] && return
  if grep -Evq '^-s HA2C5K1V ' "$command_log"; then
    printf 'setup observer fixture found unscoped adb: %s\n' "$scenario" >&2
    exit 1
  fi
  reboot_count="$(grep -Ec '^-s HA2C5K1V reboot ' "$command_log" || true)"
  [[ "$reboot_count" -le 1 ]] || {
    printf 'setup observer fixture found multiple reboots: %s\n' "$scenario" >&2
    exit 1
  }
  if grep -Eiq ' (root|remount|push|pull|install|uninstall|sideload|disable-verity|enable-verity|tcpip|pair|connect|disconnect)( |$)' \
    "$command_log"; then
    printf 'setup observer fixture found prohibited adb operation: %s\n' "$scenario" >&2
    exit 1
  fi
  if grep -Eiq '(settings\\ (put|delete)|cmd\\ persistent_data_block\\ (status|activate|deactivate|set)|/dev/block/.*/frp.*(dd|cat)|dd\\ .*frp|recovery\\ --wipe|wipe\\ data)' \
    "$command_log"; then
    printf 'setup observer fixture found prohibited shell mutation: %s\n' "$scenario" >&2
    exit 1
  fi
}

run_case() {
  local scenario="$1" expectation="$2" case_dir command_log state_root
  local selected_host selected_persistence selected_reset_review selected_reset_dir
  local selected_observer selected_human arm_rc finish_rc outside_dir
  case_index=$((case_index + 1))
  case_dir="$artifact_root/case_${case_index}"
  command_log="$fixture_root/${scenario}_${case_index}_adb.txt"
  state_root="$fixture_root/${scenario}_${case_index}_state"
  mkdir "$state_root"
  selected_host="$host_review"
  selected_persistence="$persistence_review"
  selected_reset_review="$reset_review"
  selected_reset_dir="$reset_dir"
  selected_observer="$observer_review"
  if [[ "$scenario" == host_review_reject ]]; then
    chmod 0644 "$host_review"
    cp -- "$bad_host_review" "$host_review"
    chmod 0444 "$host_review"
  elif [[ "$scenario" == persistence_review_reject ]]; then
    chmod 0644 "$persistence_review"
    cp -- "$bad_persistence_review" "$persistence_review"
    chmod 0444 "$persistence_review"
  elif [[ "$scenario" == reset_review_reject ]]; then
    chmod 0644 "$reset_review"
    cp -- "$bad_reset_review" "$reset_review"
    chmod 0444 "$reset_review"
  elif [[ "$scenario" == observer_review_reject ]]; then
    chmod 0644 "$observer_review"
    cp -- "$bad_observer_review" "$observer_review"
    chmod 0444 "$observer_review"
  fi
  [[ "$scenario" == reset_manifest_drift ]] && selected_reset_dir="$bad_reset_dir"
  [[ "$scenario" == reset_ui_evidence_drift ]] && selected_reset_dir="$bad_reset_ui_dir"
  [[ "$scenario" == reset_oem_unlock_ui_drift ]] && selected_reset_dir="$bad_reset_oem_ui_dir"
  if [[ "$scenario" == artifact_symlink ]]; then
    outside_dir="$fixture_root/${scenario}_${case_index}_outside"
    mkdir "$outside_dir"
    ln -s "$outside_dir" "$case_dir"
  fi
  export FAKE_SCENARIO="$scenario"
  export FAKE_DEVICE_STAGE=recovery
  export FAKE_ADB_COMMAND_LOG="$command_log"
  export FAKE_ADB_STATE_ROOT="$state_root"
  set +e
  "$observer" --phase arm --authorization "$authorization" \
    --authorization-review "$authorization_review" \
    --host-gates-review "$selected_host" \
    --persistence-review "$selected_persistence" \
    --reset-review "$selected_reset_review" --reset-dir "$selected_reset_dir" \
    --observer-review "$selected_observer" --artifact-dir "$case_dir" \
    --timeout-seconds 1 --stability-seconds 1 \
    > "$fixture_root/${scenario}_${case_index}_arm.out" \
    2> "$fixture_root/${scenario}_${case_index}_arm.err"
  arm_rc=$?
  set -e
  if [[ "$scenario" == host_review_reject ]]; then
    chmod 0644 "$host_review"
    cp -- "$fixture_root/good_host_review.txt" "$host_review"
    chmod 0444 "$host_review"
  elif [[ "$scenario" == persistence_review_reject ]]; then
    chmod 0644 "$persistence_review"
    cp -- "$fixture_root/good_persistence_review.txt" "$persistence_review"
    chmod 0444 "$persistence_review"
  elif [[ "$scenario" == reset_review_reject ]]; then
    chmod 0644 "$reset_review"
    cp -- "$fixture_root/good_reset_review.txt" "$reset_review"
    chmod 0444 "$reset_review"
  elif [[ "$scenario" == observer_review_reject ]]; then
    chmod 0644 "$observer_review"
    cp -- "$fixture_root/good_observer_review.txt" "$observer_review"
    chmod 0444 "$observer_review"
  fi
  case "$scenario" in
    artifact_symlink|host_review_reject|persistence_review_reject|reset_review_reject|observer_review_reject|reset_manifest_drift|reset_ui_evidence_drift|reset_oem_unlock_ui_drift|recovery_boot_drift|recovery_uid_root|recovery_identity_drift|fastbootd_running)
      [[ "$arm_rc" != 0 ]] || {
        printf 'negative setup observer arm unexpectedly passed: %s\n' "$scenario" >&2
        exit 1
      }
      if [[ "$scenario" == artifact_symlink && -e "$outside_dir/failure.env" ]]; then
        printf 'setup observer failure escaped through artifact symlink\n' >&2
        exit 1
      fi
      negative_count=$((negative_count + 1))
      rm -r -- "$case_dir" 2>/dev/null || true
      audit_commands "$command_log" "$scenario"
      return
      ;;
  esac
  [[ "$arm_rc" == 0 ]] || {
    printf 'setup observer arm failed unexpectedly: %s\n' "$scenario" >&2
    sed -n '1,120p' "$fixture_root/${scenario}_${case_index}_arm.err" >&2
    exit 1
  }
  grep -Fqx 'classification=tb321fu_m9714_frp_gate_f_setupwizard_recovery_armed' \
    "$case_dir/arm.env"

  selected_human="$artifact_root/human_${case_index}.env"
  cat > "$selected_human" <<EOF
schema=tb321fu_m9714_frp_gate_f_setupwizard_recovery_human_observation_v1
observation_timestamp=$(date --iso-8601=seconds)
arm_record_sha256=$(sha256sum "$case_dir/arm.env" | awk '{print $1}')
recovery_reboot_system_selected_count=1
wifi_connected=yes
explicit_previous_account_owner_challenge_present=yes
generic_optional_google_signin_only=no
credential_entry_attempt_count=1
credential_rejection_count=0
prior_account_accepted=yes
second_factor_completed_if_requested=yes
home_reached=yes
developer_options_and_adb_reenabled=yes
developer_options_reports_bootloader_already_unlocked=yes
play_authenticated_account_visible_without_identifier=yes
play_catalog_query_succeeded=yes
credential_material_disclosed=no
account_identifier_recorded=no
second_factory_reset_performed=no
sideload_fastbootd_stock_flash_or_bypass_attempted=no
raw_frp_operation_performed=no
EOF
  case "$scenario" in
    reboot_system_count_invalid)
      sed -i 's/recovery_reboot_system_selected_count=1/recovery_reboot_system_selected_count=2/' "$selected_human" ;;
    wifi_not_connected) sed -i 's/wifi_connected=yes/wifi_connected=no/' "$selected_human" ;;
    human_challenge_absent)
      sed -i 's/explicit_previous_account_owner_challenge_present=yes/explicit_previous_account_owner_challenge_present=no/' "$selected_human" ;;
    human_generic_only)
      sed -i 's/generic_optional_google_signin_only=no/generic_optional_google_signin_only=yes/' "$selected_human" ;;
    credential_two_attempts)
      sed -i 's/credential_entry_attempt_count=1/credential_entry_attempt_count=2/' "$selected_human" ;;
    credential_rejected)
      sed -i 's/credential_rejection_count=0/credential_rejection_count=1/' "$selected_human" ;;
    account_not_accepted)
      sed -i 's/prior_account_accepted=yes/prior_account_accepted=no/' "$selected_human" ;;
    second_factor_not_completed)
      sed -i 's/second_factor_completed_if_requested=yes/second_factor_completed_if_requested=no/' "$selected_human" ;;
    home_not_reached) sed -i 's/home_reached=yes/home_reached=no/' "$selected_human" ;;
    adb_not_enabled)
      sed -i 's/developer_options_and_adb_reenabled=yes/developer_options_and_adb_reenabled=no/' "$selected_human" ;;
    oem_unlock_ui_drift)
      sed -i 's/developer_options_reports_bootloader_already_unlocked=yes/developer_options_reports_bootloader_already_unlocked=no/' "$selected_human" ;;
    play_not_authenticated)
      sed -i 's/play_authenticated_account_visible_without_identifier=yes/play_authenticated_account_visible_without_identifier=no/' "$selected_human" ;;
    play_query_failed)
      sed -i 's/play_catalog_query_succeeded=yes/play_catalog_query_succeeded=no/' "$selected_human" ;;
    credential_disclosed)
      sed -i 's/credential_material_disclosed=no/credential_material_disclosed=yes/' "$selected_human" ;;
    human_pii_injection)
      sed -i 's/credential_material_disclosed=no/credential_material_disclosed=fixture@example.invalid/' "$selected_human" ;;
    account_identifier_recorded)
      sed -i 's/account_identifier_recorded=no/account_identifier_recorded=yes/' "$selected_human" ;;
    second_reset_performed)
      sed -i 's/second_factory_reset_performed=no/second_factory_reset_performed=yes/' "$selected_human" ;;
    bypass_attempted)
      sed -i 's/sideload_fastbootd_stock_flash_or_bypass_attempted=no/sideload_fastbootd_stock_flash_or_bypass_attempted=yes/' "$selected_human" ;;
    raw_frp_performed)
      sed -i 's/raw_frp_operation_performed=no/raw_frp_operation_performed=yes/' "$selected_human" ;;
    human_replay)
      sed -i 's/arm_record_sha256=.*/arm_record_sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' "$selected_human" ;;
  esac
  chmod 0444 "$selected_human"
  if [[ "$scenario" == finish_attempt_preexisting ]]; then
    printf '%s\n' fixture=preexisting > "$case_dir/finish_attempt.env"
  fi

  export FAKE_DEVICE_STAGE=android
  set +e
  "$observer" --phase finish --authorization "$authorization" \
    --authorization-review "$authorization_review" \
    --host-gates-review "$selected_host" \
    --persistence-review "$selected_persistence" \
    --reset-review "$selected_reset_review" --reset-dir "$selected_reset_dir" \
    --observer-review "$selected_observer" --human-observation "$selected_human" \
    --artifact-dir "$case_dir" --timeout-seconds 1 --stability-seconds 1 \
    > "$fixture_root/${scenario}_${case_index}_finish.out" \
    2> "$fixture_root/${scenario}_${case_index}_finish.err"
  finish_rc=$?
  set -e
  if [[ "$expectation" == pass ]]; then
    [[ "$finish_rc" == 0 ]] || {
      printf 'positive setup observer finish failed: %s\n' "$scenario" >&2
      sed -n '1,180p' "$fixture_root/${scenario}_${case_index}_finish.err" >&2
      exit 1
    }
    grep -Fqx 'classification=tb321fu_m9714_frp_gate_f_setupwizard_recovery_machine_human_pass' \
      "$case_dir/summary.env"
    grep -Fqx 'explicit_previous_account_owner_challenge_present=yes' "$case_dir/summary.env"
    grep -Fqx 'final_normal_reboot_invocation_count=1' "$case_dir/summary.env"
    grep -Fqx 'second_factory_reset_performed=no' "$case_dir/summary.env"
    grep -Fqx 'developer_options_reports_bootloader_already_unlocked=yes' \
      "$case_dir/summary.env"
    grep -Fqx 'oem_unlock_or_bootloader_lock_state_changed=no' "$case_dir/summary.env"
    [[ -f "$case_dir/human_observation.env" && ! -L "$case_dir/human_observation.env" ]]
    grep -Fqx "human_observation_sha256=$(sha256sum "$case_dir/human_observation.env" | awk '{print $1}')" \
      "$case_dir/summary.env"
    positive_count=$((positive_count + 1))
  else
    [[ "$finish_rc" != 0 ]] || {
      printf 'negative setup observer finish unexpectedly passed: %s\n' "$scenario" >&2
      exit 1
    }
    grep -Fqx 'classification=tb321fu_m9714_frp_gate_f_setupwizard_recovery_observer_fail' \
      "$case_dir/failure.env"
    if [[ "$scenario" == human_pii_injection && -e "$case_dir/human_observation.env" ]]; then
      printf 'unsafe human observation was retained before schema validation\n' >&2
      exit 1
    fi
    negative_count=$((negative_count + 1))
  fi
  audit_commands "$command_log" "$scenario"
  rm -r -- "$case_dir"
}

run_case positive pass
for scenario in artifact_symlink host_review_reject persistence_review_reject \
  reset_review_reject observer_review_reject reset_manifest_drift \
  reset_ui_evidence_drift reset_oem_unlock_ui_drift \
  recovery_boot_drift recovery_uid_root recovery_identity_drift fastbootd_running \
  reboot_system_count_invalid wifi_not_connected human_challenge_absent \
  human_generic_only credential_two_attempts credential_rejected \
  account_not_accepted second_factor_not_completed home_not_reached \
  adb_not_enabled oem_unlock_ui_drift play_not_authenticated play_query_failed credential_disclosed \
  human_pii_injection \
  account_identifier_recorded second_reset_performed bypass_attempted \
  raw_frp_performed human_replay finish_attempt_preexisting \
  android_identity_drift google_account_absent service_missing \
  frp_label_drift setup_incomplete log_missing_service log_pdb_failure log_avc \
  setupwizard_fatal system_server_fatal duplicate_system_run log_pii \
  post_setup_system_server_restart reboot_rc_failure final_boot_unchanged final_account_drift \
  final_system_server_restart; do
  run_case "$scenario" fail
done

[[ ! -e "$fastboot_marker" ]] || {
  printf 'setup observer fixture contacted fastboot\n' >&2
  exit 1
}
if find "$production_artifact_root" -maxdepth 1 -name 'fixture_gate_f_setup_*' \
  -print -quit | grep -q .; then
  printf 'setup observer fixture contaminated the production artifact root\n' >&2
  exit 1
fi
snapshot_production_root "$fixture_root/production_after"
cmp -s "$fixture_root/production_before.entries" "$fixture_root/production_after.entries" &&
  cmp -s "$fixture_root/production_before.sha256" "$fixture_root/production_after.sha256" || {
    printf 'setup observer fixture changed the production artifact root\n' >&2
    exit 1
  }

cat <<EOF
classification=tb321fu_frp_gate_f_setupwizard_recovery_observer_fixtures_pass
positive_cases=$positive_count
negative_cases=$negative_count
adb_scope=serial_HA2C5K1V_only
adb_operations=read_only_get_state_shell_logcat_plus_exactly_one_final_normal_reboot
final_normal_reboot_max_per_case=1
automatic_reboot_retry=none
credential_entry=human_physical_fixture_assertion_only
human_observation_retained_in_manifest=yes
credential_material_received=none
account_identifiers_stored=none
second_factory_reset=none
raw_frp_access=none
fastboot_contact=none
partition_writes=none
clean_build=none
ccache_change=none
fixture_authority_root=isolated_mktemp_only
production_artifact_root_write=none
EOF
