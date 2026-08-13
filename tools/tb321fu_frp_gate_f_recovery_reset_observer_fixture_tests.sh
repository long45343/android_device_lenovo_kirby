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
  tb321fu_frp_gate_f_recovery_reset_observer.sh; do
  sed \
    -e "s|^workspace_root=.*|workspace_root='$workspace_root'|" \
    -e "s|^runbook=.*|runbook='$workspace_root/device/lenovo/kirby/documents/20260812_m9.710_frp_gate_f_authorization_runbook.md'|" \
    -e "s|^recovery_authority=.*|recovery_authority='$workspace_root/device/lenovo/kirby/documents/20260811_m9.680_recovery_battery_fastbootd_identity.md'|" \
    -e "s|^artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'|artifact_root='$artifact_root'|" \
    "$source_script_dir/$name" > "$script_dir/$name"
  chmod +x "$script_dir/$name"
done
observer="$script_dir/tb321fu_frp_gate_f_recovery_reset_observer.sh"
authorization_gate="$script_dir/tb321fu_frp_gate_f_authorization_gate.sh"
cp -- "$production_artifact_root/opus5_gate_f_runbook_final_review.txt" \
  "$artifact_root/opus5_gate_f_runbook_final_review.txt"
cp -- "$production_artifact_root/gate_f_preauthorization_snapshot.env" \
  "$artifact_root/gate_f_preauthorization_snapshot.env"
chmod 0444 "$artifact_root"/*

base_recovery_log="$fixture_root/base_recovery.log"
{
  printf '[    0.000001] I:Boot command: boot-recovery\n'
  printf '[    0.000002] I:android.hardware.health@2.1 Object@1a2b3c initialized\n'
  for index in $(seq 1 510); do
    printf '[    1.%06d] fixture recovery initialization evidence line %04d padding padding padding\n' \
      "$index" "$index"
  done
  printf '[  165.376896] -- Wiping data ...\n'
  printf '[  165.469869] I:Erasing volume /data with new filesystem type \n'
  printf '[  165.469878] Formatting /data...\n'
  printf '[  165.520027] I:format_volume: wipe metadata encrypted /dev/block/bootdevice/by-name/userdata with size 234585665536\n'
  printf '[  165.520058] I:Erasing volume /metadata with new filesystem type \n'
  printf '[  165.520063] Formatting /metadata...\n'
  printf '[  165.527668] I:Formatting /dev/block/by-name/metadata as f2fs\n'
  printf '[  165.537143] Info: format successful\n'
  printf '[  165.537334] Resetting memtag message...\n'
  printf '[  165.549524] Prepared /metadata/ota for A/B sideload.\n'
  printf '[  165.552568] Data wipe complete.\n'
  printf '[  170.000000] Enabled ADB.\n'
} > "$base_recovery_log"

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
device_phase="${FAKE_DEVICE_PHASE:-android}"
command_log="${FAKE_ADB_COMMAND_LOG:?}"
state_root="${FAKE_ADB_STATE_ROOT:?}"
base_log="${FAKE_RECOVERY_LOG:?}"
printf '%q ' "$@" >> "$command_log"
printf '\n' >> "$command_log"
[[ "${1:-}" == -s && "${2:-}" == HA2C5K1V ]] || exit 97
command="${3:-}"

if [[ "$command" == get-state ]]; then
  printf '%s\n' device
  exit 0
fi
if [[ "$command" == pull ]]; then
  [[ "${4:-}" == /tmp/recovery.log && "${5:-}" == /dev/stdout ]] || exit 96
  remote='cat /tmp/recovery.log'
else
  [[ "$command" == shell ]] || exit 96
  remote="${*:4}"
fi

if [[ "$device_phase" == recovery && "$remote" == 'cat /tmp/recovery.log' ]]; then
  case "$scenario" in
    log_small)
      printf '%s\n' 'I:Boot command: boot-recovery' 'Data wipe complete.' 'Enabled ADB.'
      ;;
    missing_complete)
      grep -Fv 'Data wipe complete.' "$base_log"
      ;;
    adb_before_wipe)
      printf '%s\n' '[   50.000000] Enabled ADB.'
      grep -Fv 'Enabled ADB.' "$base_log"
      ;;
    duplicate_wipe)
      cat "$base_log"
      printf '%s\n' '[  180.000000] -- Wiping data ...'
      ;;
    data_wipe_failed)
      cat "$base_log"
      printf '%s\n' '[  180.000000] Data wipe failed.'
      ;;
    postwipe_failure)
      cat "$base_log"
      printf '%s\n' '[  180.000000] E:PostWipeData returned failure'
      ;;
    label_failure)
      cat "$base_log"
      printf '%s\n' '[  180.000000] Failed to label /metadata/ota'
      ;;
    avc_failure)
      cat "$base_log"
      printf '%s\n' '[  180.000000] auditd: avc: denied { relabelto } for path=/metadata/ota tcontext=u:object_r:ota_metadata_file:s0'
      ;;
    sideload_entry)
      cat "$base_log"
      printf '%s\n' '[  180.000000] Installing update...'
      ;;
    format_operation_failure)
      sed '/Data wipe complete\./i [  165.550000] E:format_volume: failed to format /metadata' "$base_log"
      ;;
    wipe_order_invalid)
      printf '%s\n' '[  100.000000] Prepared /metadata/ota for A/B sideload.'
      grep -Fv 'Prepared /metadata/ota for A/B sideload.' "$base_log"
      ;;
    recovery_log_pii)
      cat "$base_log"
      printf '%s\n' '[  180.000000] Account {name=fixture@example.invalid, type=com.google}'
      ;;
    *) cat "$base_log" ;;
  esac
  if [[ "$command" == pull && "$scenario" != pull_summary_missing ]]; then
    if [[ "$scenario" == pull_summary_malformed ]]; then
      printf '%s\n' '/tmp/recovery.log: unexpected transfer summary'
    else
      printf '%s\n' '/tmp/recovery.log: 1 file pulled, 0 skipped. 1.0 MB/s (25000 bytes in 0.025s)'
    fi
  fi
  exit 0
fi

if [[ "$device_phase" == android ]]; then
  case "$remote" in
    'cat /proc/sys/kernel/random/boot_id')
      [[ "$scenario" == android_boot_drift ]] &&
        printf '%s\n' aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee ||
        printf '%s\n' fedcba98-7654-3210-fedc-ba9876543210
      ;;
    'pidof system_server') printf '%s\n' 3001 ;;
    'getprop sys.boot_completed') printf '%s\n' 1 ;;
    'am get-started-user-state 0') printf '%s\n' RUNNING_UNLOCKED ;;
    'getprop ro.boot.slot_suffix') printf '%s\n' _a ;;
    'getprop ro.vendor.build.version.incremental') printf '%s\n' 1786501616 ;;
    'getprop ro.frp.pst') printf '%s\n' /dev/block/bootdevice/by-name/frp ;;
    'getprop ro.boot.vbmeta.digest') printf '%s\n' bb8bf60bf157bc8254d9faec1f5ab5adeea6346c3adb59fccf66305a30610234 ;;
    *'dumpsys lock_settings'*'CredentialType:'*) printf '%s\n' PIN ;;
    *'dumpsys account'*'type=com.google'*)
      [[ "$scenario" == android_account_drift ]] && printf '%s\n' 1 || printf '%s\n' 2
      ;;
    'service check persistent_data_block') printf '%s\n' 'Service persistent_data_block: found' ;;
    *'dumpsys persistent_data_block'*'Has FRP credential handle:'*)
      printf '%s\n' 'FRP state: false'
      printf '%s\n' 'FRP secret file /data/system/frp_secret exists, contents omitted.'
      [[ "$scenario" == android_pdb_tmp_present ]] &&
        printf '%s\n' 'FRP secret file /data/system/frp_secret_tmp exists, contents omitted.'
      printf '%s\n' 'FRP secret present but omitted.'
      [[ "$scenario" == android_pdb_verified_green ]] &&
        printf '%s\n' 'Verified boot state: green' ||
        printf '%s\n' 'Verified boot state: orange'
      [[ "$scenario" == android_pdb_invalid ]] &&
        printf '%s\n' 'Has FRP credential handle: false' ||
        printf '%s\n' 'Has FRP credential handle: true'
      if [[ "$scenario" == android_pdb_duplicate ]]; then
        printf '%s\n' 'FRP secret present but omitted.'
      fi
      ;;
    *) printf 'unexpected fake Android shell command: %s\n' "$remote" >&2; exit 95 ;;
  esac
  exit 0
fi

case "$remote" in
  'id')
    [[ "$scenario" == recovery_uid_root ]] &&
      printf '%s\n' 'uid=0(root) gid=0(root) context=u:r:su:s0' ||
      printf '%s\n' 'uid=2000(shell) gid=2000(shell) groups=2000(shell),1011(adb) context=u:r:shell:s0'
    ;;
  'cat /proc/sys/kernel/random/boot_id')
    counter="$state_root/recovery_boot_count"
    count=0
    [[ -f "$counter" ]] && count="$(<"$counter")"
    count=$((count + 1))
    printf '%s' "$count" > "$counter"
    if [[ "$scenario" == recovery_boot_same ]]; then
      printf '%s\n' fedcba98-7654-3210-fedc-ba9876543210
    elif [[ "$scenario" == recovery_changed_stability && "$count" -gt 1 ]]; then
      printf '%s\n' 99999999-8888-7777-6666-555555555555
    else
      printf '%s\n' 11111111-2222-3333-4444-555555555555
    fi
    ;;
  'getprop init.svc.recovery')
    [[ "$scenario" == recovery_not_running ]] && printf '%s\n' stopped || printf '%s\n' running
    ;;
  'getprop ro.boot.slot_suffix') printf '%s\n' _a ;;
  'getprop ro.product.device')
    [[ "$scenario" == recovery_identity_drift ]] && printf '%s\n' kirby || printf '%s\n' TB321FU
    ;;
  'getprop ro.lineage.device') printf '%s\n' kirby ;;
  'getprop ro.build.type') printf '%s\n' user ;;
  'getprop ro.debuggable')
    [[ "$scenario" == recovery_security_drift ]] && printf '%s\n' 1 || printf '%s\n' 0
    ;;
  'getprop ro.secure') printf '%s\n' 1 ;;
  "grep -Fx 'ro.recovery.adb.require_physical_enable=1' /prop.default")
    printf '%s\n' ro.recovery.adb.require_physical_enable=1
    ;;
  'getenforce') printf '%s\n' Enforcing ;;
  'getprop init.svc.adbd') printf '%s\n' running ;;
  'getprop init.svc.fastbootd')
    [[ "$scenario" == fastbootd_running ]] && printf '%s\n' running || printf '%s\n' stopped
    ;;
  *) printf 'unexpected fake Recovery shell command: %s\n' "$remote" >&2; exit 95 ;;
esac
EOF
chmod +x "$fake_bin/adb"
export PATH="$fake_bin:$PATH"
export FAKE_RECOVERY_LOG="$base_recovery_log"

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
sed 's/FACTORY_RESET_BOUNDARY=prohibited/FACTORY_RESET_BOUNDARY=allowed/' \
  "$persistence_review" > "$bad_persistence_review"
persistence_review_sha="$(sha256sum "$persistence_review" | awk '{print $1}')"

observer_review="$artifact_root/codex_m9713_recovery_reset_observer_final_audit.txt"
bad_observer_review="$fixture_root/bad_observer_review.txt"
cat > "$observer_review" <<EOF
AUDITOR=Codex
VERDICT=APPROVE_GATE_F_PHYSICAL_RECOVERY_RESET_OBSERVER
BLOCKING_FINDINGS=0
MAPPED_OBSERVER_SHA256=$observer_sha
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
sed 's/FACTORY_RESET_COUNT=exactly_one/FACTORY_RESET_COUNT=two/' \
  "$observer_review" > "$bad_observer_review"
chmod 0444 "$host_review" "$bad_host_review" "$persistence_review" \
  "$bad_persistence_review" "$observer_review" "$bad_observer_review"
cp -- "$host_review" "$fixture_root/good_host_review.txt"
cp -- "$persistence_review" "$fixture_root/good_persistence_review.txt"
cp -- "$observer_review" "$fixture_root/good_observer_review.txt"
chmod 0444 "$fixture_root"/good_*_review.txt
observer_review_sha="$(sha256sum "$observer_review" | awk '{print $1}')"

persistence_dir="$artifact_root/fixture_persistence"
mkdir "$persistence_dir"
persistence_finish_timestamp="$(date --iso-8601=seconds -d '-1 minute')"
cat > "$persistence_dir/summary.env" <<EOF
schema=tb321fu_m9712_frp_gate_f_persistence_reboot_v1
classification=tb321fu_m9712_frp_gate_f_persistence_reboot_machine_pass
start_timestamp=$persistence_finish_timestamp
dispatch_timestamp=$persistence_finish_timestamp
finish_timestamp=$persistence_finish_timestamp
serial=HA2C5K1V
authorization_sha256=$authorization_sha
authorization_review_sha256=$(sha256sum "$authorization_review" | awk '{print $1}')
host_gates_review_sha256=$host_review_sha
authorization_gate_sha256=$authorization_gate_impl_sha
safe_logcat_sha256=$safe_logcat_sha
preflight_sha256=$preflight_sha
pin_observer_sha256=$pin_observer_sha
executor_sha256=$persistence_executor_sha
executor_review_sha256=$persistence_review_sha
developer_options_reports_bootloader_already_unlocked=yes
oem_unlock_or_bootloader_lock_state_changed=no
post_pin_summary_sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
post_pin_manifest_sha256=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
pre_reboot_boot_id=01234567-89ab-cdef-0123-456789abcdef
post_reboot_boot_id=fedcba98-7654-3210-fedc-ba9876543210
pre_reboot_system_server_pid=2001
post_reboot_system_server_pid=3001
google_account_count=2
account_identifiers_stored=no
has_secure_screen_lock=true
user0_state=RUNNING_UNLOCKED
credential_material_received=no
frp_secret_file_presence_without_contents=yes
frp_secret_pdb_presence_without_contents=yes
frp_secret_tmp_present=no
frp_credential_handle_present=yes
normal_reboot_invocation_count=1
automatic_reboot_retry=none
pdb_log_signal_count=1
missing_service_count=0
missing_wrapper_count=0
failed_set_count=0
accountless_clear_count=0
pdb_error_fatal_count=0
focused_avc_count=0
system_server_stability_seconds=20
raw_frp_access=none
recovery_entry=none
factory_reset=none
partition_writes=none
clean_build=none
ccache_change=none
factory_reset_authorized_by_this_output=no
EOF
printf '%s\n' fixture=persistence > "$persistence_dir/fixture.txt"
chmod 0444 "$persistence_dir/summary.env" "$persistence_dir/fixture.txt"
sha256sum "$persistence_dir/summary.env" "$persistence_dir/fixture.txt" \
  > "$persistence_dir/artifact_sha256.txt"
chmod 0444 "$persistence_dir/artifact_sha256.txt"

bad_persistence_dir="$artifact_root/bad_persistence"
mkdir "$bad_persistence_dir"
cp -a "$persistence_dir/summary.env" "$persistence_dir/fixture.txt" \
  "$persistence_dir/artifact_sha256.txt" "$bad_persistence_dir/"
chmod 0644 "$bad_persistence_dir/fixture.txt"
printf '%s\n' tampered=yes >> "$bad_persistence_dir/fixture.txt"
chmod 0444 "$bad_persistence_dir/fixture.txt"

bad_persistence_ui_dir="$artifact_root/bad_persistence_ui"
mkdir "$bad_persistence_ui_dir"
cp -a "$persistence_dir/summary.env" "$persistence_dir/fixture.txt" \
  "$bad_persistence_ui_dir/"
chmod 0644 "$bad_persistence_ui_dir/summary.env"
sed -i 's/^oem_unlock_or_bootloader_lock_state_changed=no$/oem_unlock_or_bootloader_lock_state_changed=yes/' \
  "$bad_persistence_ui_dir/summary.env"
chmod 0444 "$bad_persistence_ui_dir/summary.env"
sha256sum "$bad_persistence_ui_dir/summary.env" "$bad_persistence_ui_dir/fixture.txt" \
  > "$bad_persistence_ui_dir/artifact_sha256.txt"
chmod 0444 "$bad_persistence_ui_dir/artifact_sha256.txt"

positive_count=0
negative_count=0
case_index=0

run_case() {
  local scenario="$1" expectation="$2" case_dir command_log state_root
  local selected_host selected_persistence_review selected_observer_review
  local selected_persistence_dir selected_human arm_rc finish_rc reboot_count
  case_index=$((case_index + 1))
  case_dir="$artifact_root/case_${case_index}"
  command_log="$fixture_root/${scenario}_${case_index}_adb.txt"
  state_root="$fixture_root/${scenario}_${case_index}_state"
  mkdir "$state_root"
  selected_host="$host_review"
  selected_persistence_review="$persistence_review"
  selected_observer_review="$observer_review"
  selected_persistence_dir="$persistence_dir"
  selected_human=""
  if [[ "$scenario" == host_review_reject ]]; then
    chmod 0644 "$host_review"
    cp -- "$bad_host_review" "$host_review"
    chmod 0444 "$host_review"
  elif [[ "$scenario" == persistence_review_reject ]]; then
    chmod 0644 "$persistence_review"
    cp -- "$bad_persistence_review" "$persistence_review"
    chmod 0444 "$persistence_review"
  elif [[ "$scenario" == observer_review_reject ]]; then
    chmod 0644 "$observer_review"
    cp -- "$bad_observer_review" "$observer_review"
    chmod 0444 "$observer_review"
  fi
  [[ "$scenario" == persistence_manifest_drift ]] && selected_persistence_dir="$bad_persistence_dir"
  [[ "$scenario" == persistence_oem_unlock_ui_drift ]] &&
    selected_persistence_dir="$bad_persistence_ui_dir"
  if [[ "$scenario" == artifact_symlink ]]; then
    outside_dir="$fixture_root/${scenario}_${case_index}_outside"
    mkdir "$outside_dir"
    ln -s "$outside_dir" "$case_dir"
  fi
  export FAKE_SCENARIO="$scenario"
  export FAKE_DEVICE_PHASE=android
  export FAKE_ADB_COMMAND_LOG="$command_log"
  export FAKE_ADB_STATE_ROOT="$state_root"
  set +e
  "$observer" --phase arm --authorization "$authorization" \
    --authorization-review "$authorization_review" \
    --host-gates-review "$selected_host" \
    --persistence-review "$selected_persistence_review" \
    --persistence-dir "$selected_persistence_dir" \
    --observer-review "$selected_observer_review" \
    --artifact-dir "$case_dir" \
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
  elif [[ "$scenario" == observer_review_reject ]]; then
    chmod 0644 "$observer_review"
    cp -- "$fixture_root/good_observer_review.txt" "$observer_review"
    chmod 0444 "$observer_review"
  fi

  case "$scenario" in
    artifact_symlink|host_review_reject|persistence_review_reject|observer_review_reject|persistence_manifest_drift|persistence_oem_unlock_ui_drift|android_boot_drift|android_account_drift|android_pdb_invalid|android_pdb_verified_green|android_pdb_duplicate|android_pdb_tmp_present)
      [[ "$arm_rc" != 0 ]] || {
        printf 'negative reset observer arm unexpectedly passed: %s\n' "$scenario" >&2
        exit 1
      }
      if [[ "$scenario" == artifact_symlink && -e "$outside_dir/failure.env" ]]; then
        printf 'reset observer failure escaped through artifact symlink\n' >&2
        exit 1
      fi
      negative_count=$((negative_count + 1))
      rm -r -- "$case_dir" 2>/dev/null || true
      audit_commands "$command_log" "$scenario"
      return
      ;;
  esac
  [[ "$arm_rc" == 0 ]] || {
    printf 'reset observer arm failed unexpectedly: %s\n' "$scenario" >&2
    sed -n '1,100p' "$fixture_root/${scenario}_${case_index}_arm.err" >&2
    exit 1
  }
  grep -Fqx 'classification=tb321fu_m9713_frp_gate_f_recovery_reset_armed' "$case_dir/arm.env"

  selected_human="$artifact_root/human_${case_index}.env"
  observation_timestamp="$(date --iso-8601=seconds)"
  cat > "$selected_human" <<EOF
schema=tb321fu_m9713_frp_gate_f_recovery_reset_human_observation_v1
observation_timestamp=$observation_timestamp
arm_record_sha256=$(sha256sum "$case_dir/arm.env" | awk '{print $1}')
physical_recovery_factory_reset_count_performed=1
second_factory_reset_performed=no
recovery_ui_lineageos_confirmed=yes
recovery_battery_value_plausible=yes
recovery_ui_reported_data_wipe_complete=yes
recovery_adb_enabled_only_after_wipe=yes
sideload_or_fastbootd_entered=no
EOF
  if [[ "$scenario" == human_observation_reject ]]; then
    sed -i 's/second_factory_reset_performed=no/second_factory_reset_performed=yes/' \
      "$selected_human"
  elif [[ "$scenario" == human_observation_replay ]]; then
    sed -i 's/arm_record_sha256=.*/arm_record_sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' \
      "$selected_human"
  elif [[ "$scenario" == human_observation_pii_injection ]]; then
    sed -i 's/second_factory_reset_performed=no/second_factory_reset_performed=fixture@example.invalid/' \
      "$selected_human"
  elif [[ "$scenario" == human_recovery_ui_reject ]]; then
    sed -i 's/recovery_ui_lineageos_confirmed=yes/recovery_ui_lineageos_confirmed=no/' \
      "$selected_human"
  elif [[ "$scenario" == human_battery_implausible ]]; then
    sed -i 's/recovery_battery_value_plausible=yes/recovery_battery_value_plausible=no/' \
      "$selected_human"
  fi
  chmod 0444 "$selected_human"
  if [[ "$scenario" == finish_attempt_preexisting ]]; then
    printf '%s\n' fixture=preexisting > "$case_dir/finish_attempt.env"
  fi

  export FAKE_DEVICE_PHASE=recovery
  set +e
  "$observer" --phase finish --authorization "$authorization" \
    --authorization-review "$authorization_review" \
    --host-gates-review "$selected_host" \
    --persistence-review "$selected_persistence_review" \
    --persistence-dir "$selected_persistence_dir" \
    --observer-review "$selected_observer_review" \
    --human-observation "$selected_human" \
    --artifact-dir "$case_dir" \
    > "$fixture_root/${scenario}_${case_index}_finish.out" \
    2> "$fixture_root/${scenario}_${case_index}_finish.err"
  finish_rc=$?
  set -e
  if [[ "$expectation" == pass ]]; then
    [[ "$finish_rc" == 0 ]] || {
      printf 'positive reset observer finish failed: %s\n' "$scenario" >&2
      sed -n '1,140p' "$fixture_root/${scenario}_${case_index}_finish.err" >&2
      exit 1
    }
    grep -Fqx 'classification=tb321fu_m9713_frp_gate_f_recovery_reset_machine_human_pass' \
      "$case_dir/summary.env"
    grep -Fqx 'physical_recovery_factory_reset_count_performed=1' "$case_dir/summary.env"
    grep -Fqx 'second_factory_reset_performed=no' "$case_dir/summary.env"
    grep -Fqx 'recovery_ui_lineageos_confirmed=yes' "$case_dir/summary.env"
    grep -Fqx 'recovery_battery_value_plausible=yes' "$case_dir/summary.env"
    grep -Fqx 'host_reboot=none' "$case_dir/summary.env"
    grep -Fqx 'second_reset_authorized_by_this_output=no' "$case_dir/summary.env"
    [[ -f "$case_dir/human_observation.env" && ! -L "$case_dir/human_observation.env" ]]
    grep -Fqx "human_observation_sha256=$(sha256sum "$case_dir/human_observation.env" | awk '{print $1}')" \
      "$case_dir/summary.env"
    positive_count=$((positive_count + 1))
  else
    [[ "$finish_rc" != 0 ]] || {
      printf 'negative reset observer finish unexpectedly passed: %s\n' "$scenario" >&2
      exit 1
    }
    grep -Fqx 'classification=tb321fu_m9713_frp_gate_f_recovery_reset_observer_fail' \
      "$case_dir/failure.env"
    if [[ "$scenario" == human_observation_pii_injection &&
       -e "$case_dir/human_observation.env" ]]; then
      printf 'unsafe human observation was retained before schema validation\n' >&2
      exit 1
    fi
    negative_count=$((negative_count + 1))
  fi
  audit_commands "$command_log" "$scenario"
  rm -r -- "$case_dir"
}

audit_commands() {
  local command_log="$1" scenario="$2"
  [[ ! -f "$command_log" ]] && return
  if grep -Evq '^-s HA2C5K1V ' "$command_log"; then
    printf 'reset observer fixture found unscoped adb: %s\n' "$scenario" >&2
    exit 1
  fi
  if grep -Eiq ' (reboot|root|remount|push|install|uninstall|sideload|disable-verity|enable-verity|tcpip|pair|connect|disconnect)( |$)' \
    "$command_log"; then
    printf 'reset observer fixture found prohibited adb operation: %s\n' "$scenario" >&2
    exit 1
  fi
  if grep -E ' pull( |$)' "$command_log" | grep -Fvx -- \
    '-s HA2C5K1V pull /tmp/recovery.log /dev/stdout '; then
    printf 'reset observer fixture found noncanonical adb pull: %s\n' "$scenario" >&2
    exit 1
  fi
  if grep -Eiq '(settings\\ (put|delete)|cmd\\ persistent_data_block\\ (status|activate|deactivate|set)|/dev/block/.*/frp.*(dd|cat)|dd\\ .*frp|recovery\\ --wipe|wipe\\ data)' \
    "$command_log"; then
    printf 'reset observer fixture found prohibited shell mutation: %s\n' "$scenario" >&2
    exit 1
  fi
}

run_case positive pass
for scenario in artifact_symlink host_review_reject persistence_review_reject \
  observer_review_reject persistence_manifest_drift persistence_oem_unlock_ui_drift \
  android_boot_drift \
  android_account_drift android_pdb_invalid android_pdb_verified_green \
  android_pdb_duplicate android_pdb_tmp_present human_observation_reject \
  human_observation_replay human_observation_pii_injection \
  human_recovery_ui_reject human_battery_implausible \
  recovery_uid_root recovery_boot_same recovery_not_running recovery_identity_drift \
  recovery_security_drift fastbootd_running log_small duplicate_wipe \
  missing_complete adb_before_wipe data_wipe_failed postwipe_failure \
  label_failure avc_failure sideload_entry format_operation_failure \
  wipe_order_invalid recovery_log_pii pull_summary_missing pull_summary_malformed \
  finish_attempt_preexisting \
  recovery_changed_stability; do
  run_case "$scenario" fail
done

[[ ! -e "$fastboot_marker" ]] || {
  printf 'reset observer fixture contacted fastboot\n' >&2
  exit 1
}
if find "$production_artifact_root" -maxdepth 1 -name 'fixture_gate_f_reset_*' \
  -print -quit | grep -q .; then
  printf 'reset observer fixture contaminated the production artifact root\n' >&2
  exit 1
fi
snapshot_production_root "$fixture_root/production_after"
cmp -s "$fixture_root/production_before.entries" "$fixture_root/production_after.entries" &&
  cmp -s "$fixture_root/production_before.sha256" "$fixture_root/production_after.sha256" || {
    printf 'reset observer fixture changed the production artifact root\n' >&2
    exit 1
  }

cat <<EOF
classification=tb321fu_frp_gate_f_recovery_reset_observer_fixtures_pass
positive_cases=$positive_count
negative_cases=$negative_count
adb_scope=serial_HA2C5K1V_only
adb_operations=get_state_read_only_shell_and_adbd_sync_pull_to_stdout_only
host_reboot=none
host_factory_reset=none
physical_factory_reset_fixture=human_assertion_plus_log_only
human_observation_retained_in_manifest=yes
second_reset=none
credential_material_received=none
account_identifiers_stored=none
raw_frp_access=none
fastboot_contact=none
partition_writes=none
clean_build=none
ccache_change=none
fixture_authority_root=isolated_mktemp_only
production_artifact_root_write=none
EOF
