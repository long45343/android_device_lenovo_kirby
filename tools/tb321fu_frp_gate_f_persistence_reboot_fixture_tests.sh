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
  tb321fu_frp_gate_f_pin_observer.sh tb321fu_frp_gate_f_persistence_reboot.sh; do
  sed \
    -e "s|^workspace_root=.*|workspace_root='$workspace_root'|" \
    -e "s|^runbook=.*|runbook='$workspace_root/device/lenovo/kirby/documents/20260812_m9.710_frp_gate_f_authorization_runbook.md'|" \
    -e "s|^artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'|artifact_root='$artifact_root'|" \
    "$source_script_dir/$name" > "$script_dir/$name"
  chmod +x "$script_dir/$name"
done
executor="$script_dir/tb321fu_frp_gate_f_persistence_reboot.sh"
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
state_file="${FAKE_STATE_FILE:?}"
command_log="${FAKE_ADB_COMMAND_LOG:?}"
printf '%q ' "$@" >> "$command_log"
printf '\n' >> "$command_log"
[[ "${1:-}" == -s && "${2:-}" == HA2C5K1V ]] || exit 97
command="${3:-}"
rebooted=no
[[ -f "$state_file" ]] && rebooted=yes

if [[ "$command" == get-state ]]; then
  printf '%s\n' device
  exit 0
fi
if [[ "$command" == reboot ]]; then
  [[ ! -f "$state_file" ]] || exit 94
  printf 'rebooted\n' > "$state_file"
  [[ "$scenario" == reboot_nonzero ]] && exit 1
  exit 0
fi
if [[ "$command" == logcat ]]; then
  case "$scenario" in
    post_log_failure)
      printf '%s\n' '08-12 23:10:00.000 3001 3010 E FactoryResetProtectionManager: Failed to set FRP secret'
      ;;
    post_accountless_clear)
      printf '%s\n' '08-12 23:10:00.000 3001 3010 I FactoryResetProtectionManager: No LSKF is set, clearing accounts for FRP'
      ;;
    post_pdb_error)
      printf '%s\n' '08-12 23:10:00.000 3001 3010 E PersistentDataBlockService: fixture failure'
      ;;
    post_avc)
      printf '%s\n' '08-12 23:10:00.000 3001 3010 E auditd: avc: denied { read } for path=/dev/block/sda9 tcontext=u:object_r:frp_block_device:s0'
      ;;
    post_pii)
      printf '%s\n' '08-12 23:10:00.000 3001 3010 I FactoryResetProtectionManager: Account {name=fixture@example.invalid, type=com.google}'
      ;;
    empty_log) ;;
    *)
      printf '%s\n' '08-12 23:09:59.000 3001 3010 I PersistentDataBlockService: service published'
      printf '%s\n' '08-12 23:10:00.000 3001 3010 I FactoryResetProtectionManager: Successfully wrote new FRP secret'
      ;;
  esac
  exit 0
fi
[[ "$command" == shell ]] || exit 96
remote="${*:4}"
case "$remote" in
  'cat /proc/sys/kernel/random/boot_id')
    if [[ "$rebooted" == yes && "$scenario" != same_boot_timeout ]]; then
      printf '%s\n' fedcba98-7654-3210-fedc-ba9876543210
    else
      printf '%s\n' 01234567-89ab-cdef-0123-456789abcdef
    fi
    ;;
  'pidof system_server')
    if [[ "$rebooted" == yes && "$scenario" == post_pid_invalid ]]; then
      true
    elif [[ "$rebooted" == yes ]]; then
      printf '%s\n' 3001
    else
      printf '%s\n' 2001
    fi
    ;;
  'getprop sys.boot_completed') printf '%s\n' 1 ;;
  'getprop ro.boot.slot_suffix')
    [[ "$rebooted" == yes && "$scenario" == post_slot_drift ]] && printf '%s\n' _b || printf '%s\n' _a
    ;;
  'getprop ro.product.device') printf '%s\n' TB321FU ;;
  'getprop ro.product.system.device') printf '%s\n' kirby ;;
  'getprop ro.build.type') printf '%s\n' user ;;
  'getprop ro.debuggable') printf '%s\n' 0 ;;
  'getenforce') printf '%s\n' Enforcing ;;
  'getprop ro.crypto.state') printf '%s\n' encrypted ;;
  'getprop ro.vendor.build.version.incremental')
    [[ "$rebooted" == yes && "$scenario" == post_vendor_drift ]] && printf '%s\n' 1 || printf '%s\n' 1786501616
    ;;
  'getprop ro.frp.pst') printf '%s\n' /dev/block/bootdevice/by-name/frp ;;
  'readlink -f /dev/block/bootdevice/by-name/frp') printf '%s\n' /dev/block/sda9 ;;
  'getprop ro.boot.vbmeta.digest') printf '%s\n' bb8bf60bf157bc8254d9faec1f5ab5adeea6346c3adb59fccf66305a30610234 ;;
  'getprop ro.boot.vbmeta.size') printf '%s\n' 16896 ;;
  'getprop ro.boot.verifiedbootstate') printf '%s\n' orange ;;
  'getprop ro.boot.vbmeta.device_state') printf '%s\n' unlocked ;;
  'getprop ro.boot.flash.locked') ;;
  'getprop ro.virtual_ab.snapshot_merge_status') printf '%s\n' none ;;
  'settings get secure user_setup_complete') printf '%s\n' 1 ;;
  'settings get global device_provisioned') printf '%s\n' 1 ;;
  *'dumpsys lock_settings'*'CredentialType:'*)
    [[ "$rebooted" == yes && "$scenario" == post_secure_false ]] && printf '%s\n' NONE || printf '%s\n' PIN
    ;;
  *'dumpsys account'*'type=com.google'*)
    [[ "$rebooted" == yes && "$scenario" == post_account_drift ]] && printf '%s\n' 1 || printf '%s\n' 2
    ;;
  'service check persistent_data_block')
    [[ "$rebooted" == yes && "$scenario" == post_service_missing ]] &&
      printf '%s\n' 'Service persistent_data_block: not found' ||
      printf '%s\n' 'Service persistent_data_block: found'
    ;;
  'am get-started-user-state 0')
    [[ "$rebooted" == yes && "$scenario" == locked_timeout ]] &&
      printf '%s\n' RUNNING_LOCKED || printf '%s\n' RUNNING_UNLOCKED
    ;;
  *'dumpsys persistent_data_block'*'Has FRP credential handle:'*)
    if [[ "$rebooted" == yes && "$scenario" == post_pdb_active ]]; then
      printf '%s\n' 'FRP state: true'
    else
      printf '%s\n' 'FRP state: false'
    fi
    if [[ ! ( "$rebooted" == yes && "$scenario" == post_secret_file_missing ) ]]; then
      printf '%s\n' 'FRP secret file /data/system/frp_secret exists, contents omitted.'
    fi
    if [[ "$rebooted" == yes && "$scenario" == post_pdb_tmp_present ]]; then
      printf '%s\n' 'FRP secret file /data/system/frp_secret_tmp exists, contents omitted.'
    fi
    if [[ ! ( "$rebooted" == yes && "$scenario" == post_pdb_secret_missing ) ]]; then
      printf '%s\n' 'FRP secret present but omitted.'
    fi
    if [[ "$rebooted" == yes && "$scenario" == post_pdb_verified_green ]]; then
      printf '%s\n' 'Verified boot state: green'
    else
      printf '%s\n' 'Verified boot state: orange'
    fi
    if [[ "$rebooted" == yes && "$scenario" == post_handle_false ]]; then
      printf '%s\n' 'Has FRP credential handle: false'
    else
      printf '%s\n' 'Has FRP credential handle: true'
    fi
    if [[ "$rebooted" == yes && "$scenario" == post_pdb_duplicate ]]; then
      printf '%s\n' 'FRP secret present but omitted.'
    fi
    ;;
  *) printf 'unexpected fake adb shell command: %s\n' "$remote" >&2; exit 95 ;;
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
human_authorization_timestamp="$(date --iso-8601=seconds -d '-4 minutes')"
context_timestamp="$(date --iso-8601=seconds -d '-3 minutes')"
authorization_timestamp="$(date --iso-8601=seconds -d '-2 minutes')"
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
Fixture-only authorization mapping review.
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

host_gates_review="$artifact_root/codex_m9711_host_gates_final_audit.txt"
bad_host_gates_review="$fixture_root/bad_host_gates_review.txt"
authorization_gate_sha="$(sha256sum "$authorization_gate" | awk '{print $1}')"
safe_logcat_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_safe_logcat.sh" | awk '{print $1}')"
preflight_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_preflight.sh" | awk '{print $1}')"
pin_observer_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_pin_observer.sh" | awk '{print $1}')"
cat > "$host_gates_review" <<EOF
Fixture-only M9.711 host-gates review.
AUDITOR=Codex
VERDICT=APPROVE_M9711_HOST_GATES
BLOCKING_FINDINGS=0
MAPPED_AUTHORIZATION_GATE_SHA256=$authorization_gate_sha
MAPPED_SAFE_LOGCAT_SHA256=$safe_logcat_sha
MAPPED_PREFLIGHT_SHA256=$preflight_sha
MAPPED_PIN_OBSERVER_SHA256=$pin_observer_sha
REAL_DEVICE_CONTACT=none
RAW_FRP_BOUNDARY=prohibited
CLEAN_BUILD_BOUNDARY=prohibited
EOF
sed 's/MAPPED_PIN_OBSERVER_SHA256=.*/MAPPED_PIN_OBSERVER_SHA256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' \
  "$host_gates_review" > "$bad_host_gates_review"
chmod 0444 "$host_gates_review" "$bad_host_gates_review"
cp -- "$host_gates_review" "$fixture_root/good_host_gates_review.txt"
chmod 0444 "$fixture_root/good_host_gates_review.txt"

post_pin_dir="$artifact_root/fixture_post_pin"
mkdir "$post_pin_dir"
post_pin_finish_timestamp="$(date --iso-8601=seconds -d '-1 minute')"
cat > "$post_pin_dir/human_preflight_observation.env" <<EOF
schema=tb321fu_m9711_frp_gate_f_oem_unlock_ui_preflight_v1
observation_timestamp=$post_pin_finish_timestamp
preflight_summary_sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
developer_options_reports_bootloader_already_unlocked=yes
oem_unlock_or_bootloader_lock_state_changed=no
EOF
human_preflight_observation_sha="$(sha256sum "$post_pin_dir/human_preflight_observation.env" | awk '{print $1}')"
cat > "$post_pin_dir/summary.env" <<EOF
schema=tb321fu_m9711_frp_gate_f_post_pin_v1
classification=tb321fu_m9711_frp_gate_f_post_pin_machine_pass
finish_timestamp=$post_pin_finish_timestamp
serial=HA2C5K1V
authorization_sha256=$authorization_sha
authorization_review_sha256=$(sha256sum "$authorization_review" | awk '{print $1}')
implementation_review_sha256=$(sha256sum "$host_gates_review" | awk '{print $1}')
authorization_gate_sha256=$authorization_gate_sha
safe_logcat_sha256=$safe_logcat_sha
preflight_sha256=$preflight_sha
pin_observer_sha256=$pin_observer_sha
preflight_summary_sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
human_preflight_observation_sha256=$human_preflight_observation_sha
developer_options_reports_bootloader_already_unlocked=yes
oem_unlock_or_bootloader_lock_state_changed=no
arm_record_sha256=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
boot_id=01234567-89ab-cdef-0123-456789abcdef
system_server_pid=2001
google_account_count=2
account_identifiers_stored=no
has_secure_screen_lock=true
frp_secret_write_success_count=1
frp_secret_file_presence_without_contents=yes
frp_secret_pdb_presence_without_contents=yes
frp_secret_tmp_present=no
frp_credential_handle_present=yes
frp_state_before_reset=inactive_normal_runtime
failed_set_count=0
accountless_clear_count=0
pdb_error_fatal_count=0
focused_avc_count=0
credential_material_received=no
raw_frp_access=none
factory_reset=none
partition_writes=none
clean_build=none
ccache_change=none
persistence_reboot_authorized_by_this_output=no
factory_reset_authorized_by_this_output=no
EOF
printf '%s\n' fixture=post_pin > "$post_pin_dir/fixture.txt"
chmod 0444 "$post_pin_dir/summary.env" "$post_pin_dir/human_preflight_observation.env" \
  "$post_pin_dir/fixture.txt"
sha256sum "$post_pin_dir/summary.env" "$post_pin_dir/human_preflight_observation.env" \
  "$post_pin_dir/fixture.txt" > "$post_pin_dir/artifact_sha256.txt"
chmod 0444 "$post_pin_dir/artifact_sha256.txt"

executor_review="$artifact_root/codex_m9712_persistence_executor_final_audit.txt"
bad_executor_review="$fixture_root/bad_executor_review.txt"
executor_sha="$(sha256sum "$executor" | awk '{print $1}')"
host_gates_review_sha="$(sha256sum "$host_gates_review" | awk '{print $1}')"
cat > "$executor_review" <<EOF
Fixture-only static executor review.
AUDITOR=Codex
VERDICT=APPROVE_GATE_F_PERSISTENCE_REBOOT_EXECUTOR
BLOCKING_FINDINGS=0
MAPPED_EXECUTOR_SHA256=$executor_sha
MAPPED_RUNBOOK_SHA256=$runbook_sha
MAPPED_M9711_HOST_GATES_REVIEW_SHA256=$host_gates_review_sha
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
  "$executor_review" > "$bad_executor_review"
chmod 0444 "$executor_review" "$bad_executor_review"
cp -- "$executor_review" "$fixture_root/good_executor_review.txt"
chmod 0444 "$fixture_root/good_executor_review.txt"

positive_count=0
negative_count=0
case_index=0

run_case() {
  local scenario="$1" expectation="$2" case_dir state_file command_log rc reboot_count
  local selected_host_review selected_executor_review selected_post_pin_dir bad_post_pin_dir
  case_index=$((case_index + 1))
  case_dir="$artifact_root/case_${case_index}"
  if [[ "$scenario" == artifact_symlink ]]; then
    outside_dir="$fixture_root/persist_symlink_outside_${case_index}"
    mkdir "$outside_dir"
    ln -s "$outside_dir" "$case_dir"
  fi
  state_file="$fixture_root/${scenario}_${case_index}.state"
  command_log="$fixture_root/${scenario}_${case_index}_adb.txt"
  export FAKE_SCENARIO="$scenario"
  export FAKE_STATE_FILE="$state_file"
  export FAKE_ADB_COMMAND_LOG="$command_log"
  selected_host_review="$host_gates_review"
  selected_executor_review="$executor_review"
  selected_post_pin_dir="$post_pin_dir"
  if [[ "$scenario" == host_review_reject ]]; then
    chmod 0644 "$host_gates_review"
    cp -- "$bad_host_gates_review" "$host_gates_review"
    chmod 0444 "$host_gates_review"
  elif [[ "$scenario" == executor_review_reject ]]; then
    chmod 0644 "$executor_review"
    cp -- "$bad_executor_review" "$executor_review"
    chmod 0444 "$executor_review"
  fi
  case "$scenario" in
    post_pin_oem_unlock_state_changed|post_pin_human_evidence_tampered|post_pin_human_evidence_missing|post_pin_preflight_binding_missing)
      bad_post_pin_dir="$artifact_root/bad_post_pin_${case_index}"
      cp -a "$post_pin_dir" "$bad_post_pin_dir"
      chmod u+w "$bad_post_pin_dir/summary.env" \
        "$bad_post_pin_dir/human_preflight_observation.env" \
        "$bad_post_pin_dir/artifact_sha256.txt"
      case "$scenario" in
        post_pin_oem_unlock_state_changed)
          sed -i 's/^oem_unlock_or_bootloader_lock_state_changed=no$/oem_unlock_or_bootloader_lock_state_changed=yes/' \
            "$bad_post_pin_dir/summary.env"
          ;;
        post_pin_human_evidence_tampered)
          sed -i 's/^oem_unlock_or_bootloader_lock_state_changed=no$/oem_unlock_or_bootloader_lock_state_changed=yes/' \
            "$bad_post_pin_dir/human_preflight_observation.env"
          ;;
        post_pin_human_evidence_missing)
          rm -- "$bad_post_pin_dir/human_preflight_observation.env"
          ;;
        post_pin_preflight_binding_missing)
          sed -i '/^preflight_summary_sha256=/d' "$bad_post_pin_dir/summary.env"
          sed -i '/^preflight_summary_sha256=/d' \
            "$bad_post_pin_dir/human_preflight_observation.env"
          ;;
      esac
      if [[ -f "$bad_post_pin_dir/human_preflight_observation.env" ]]; then
        sha256sum "$bad_post_pin_dir"/summary.env \
          "$bad_post_pin_dir"/human_preflight_observation.env \
          "$bad_post_pin_dir"/fixture.txt > "$bad_post_pin_dir/artifact_sha256.txt"
      else
        sha256sum "$bad_post_pin_dir"/summary.env "$bad_post_pin_dir"/fixture.txt \
          > "$bad_post_pin_dir/artifact_sha256.txt"
      fi
      chmod 0444 "$bad_post_pin_dir"/*
      selected_post_pin_dir="$bad_post_pin_dir"
      ;;
  esac
  set +e
  "$executor" --authorization "$authorization" \
    --authorization-review "$authorization_review" \
    --host-gates-review "$selected_host_review" \
    --executor-review "$selected_executor_review" --post-pin-dir "$selected_post_pin_dir" \
    --artifact-dir "$case_dir" --timeout-seconds 1 --stability-seconds 1 \
    > "$fixture_root/${scenario}_${case_index}.out" \
    2> "$fixture_root/${scenario}_${case_index}.err"
  rc=$?
  set -e
  if [[ "$scenario" == host_review_reject ]]; then
    chmod 0644 "$host_gates_review"
    cp -- "$fixture_root/good_host_gates_review.txt" "$host_gates_review"
    chmod 0444 "$host_gates_review"
  elif [[ "$scenario" == executor_review_reject ]]; then
    chmod 0644 "$executor_review"
    cp -- "$fixture_root/good_executor_review.txt" "$executor_review"
    chmod 0444 "$executor_review"
  fi
  if [[ "$expectation" == pass ]]; then
    [[ "$rc" == 0 ]] || {
      printf 'positive persistence fixture failed: %s\n' "$scenario" >&2
      sed -n '1,120p' "$fixture_root/${scenario}_${case_index}.err" >&2
      exit 1
    }
    grep -Fqx 'classification=tb321fu_m9712_frp_gate_f_persistence_reboot_machine_pass' \
      "$case_dir/summary.env"
    grep -Fqx 'normal_reboot_invocation_count=1' "$case_dir/summary.env"
    grep -Fqx 'user0_state=RUNNING_UNLOCKED' "$case_dir/summary.env"
    grep -Fqx 'developer_options_reports_bootloader_already_unlocked=yes' \
      "$case_dir/summary.env"
    grep -Fqx 'oem_unlock_or_bootloader_lock_state_changed=no' "$case_dir/summary.env"
    grep -Fqx 'frp_secret_tmp_present=no' "$case_dir/summary.env"
    grep -Fqx 'out_deletion=none' "$case_dir/summary.env"
    grep -Fqx 'factory_reset_authorized_by_this_output=no' "$case_dir/summary.env"
    positive_count=$((positive_count + 1))
  else
    [[ "$rc" != 0 ]] || {
      printf 'negative persistence fixture unexpectedly passed: %s\n' "$scenario" >&2
      exit 1
    }
    if [[ "$scenario" == artifact_symlink ]]; then
      [[ ! -e "$outside_dir/failure.env" ]] || {
        printf 'persistence failure escaped through an artifact symlink\n' >&2
        exit 1
      }
    else
      grep -Fqx 'classification=tb321fu_m9712_frp_gate_f_persistence_reboot_fail' \
        "$case_dir/failure.env"
    fi
    if [[ "$scenario" == post_pii ]]; then
      [[ ! -s "$case_dir/frp_filtered_logcat.txt" ]] || {
        printf 'PII persistence fixture log was not empty\n' >&2
        exit 1
      }
    fi
    negative_count=$((negative_count + 1))
  fi
  reboot_count=0
  if [[ -f "$command_log" ]]; then
    reboot_count="$(awk '$3 == "reboot" {count++} END {print count + 0}' "$command_log")"
  fi
  (( reboot_count <= 1 )) || {
    printf 'fixture dispatched more than one reboot: %s\n' "$scenario" >&2
    exit 1
  }
  if [[ -f "$command_log" ]] && grep -Evq '^-s HA2C5K1V ' "$command_log"; then
    printf 'fixture found an unscoped adb command: %s\n' "$scenario" >&2
    exit 1
  fi
  if [[ -f "$command_log" ]] && grep -Eiq ' (root|remount|push|pull|install|uninstall|sideload|disable-verity|enable-verity|tcpip|pair|connect|disconnect)( |$)' \
    "$command_log"; then
    printf 'fixture found a prohibited adb operation: %s\n' "$scenario" >&2
    exit 1
  fi
  if [[ -f "$command_log" ]] && grep -Eiq '(settings\\ (put|delete)|cmd\\ persistent_data_block\\ (status|activate|deactivate|set)|/dev/block/.*/frp.*(dd|cat)|dd\\ .*frp)' \
    "$command_log"; then
    printf 'fixture found a prohibited shell command: %s\n' "$scenario" >&2
    exit 1
  fi
  if [[ -n "${bad_post_pin_dir:-}" && -d "$bad_post_pin_dir" ]]; then
    rm -r -- "$bad_post_pin_dir"
  fi
  rm -r -- "$case_dir"
}

run_case positive pass
for scenario in artifact_symlink host_review_reject executor_review_reject \
  post_pin_oem_unlock_state_changed post_pin_human_evidence_tampered \
  post_pin_human_evidence_missing post_pin_preflight_binding_missing \
  reboot_nonzero same_boot_timeout locked_timeout post_pid_invalid \
  post_slot_drift post_vendor_drift post_secure_false post_account_drift \
  post_service_missing post_pdb_active post_secret_file_missing \
  post_pdb_secret_missing post_handle_false post_pdb_verified_green \
  post_pdb_duplicate post_pdb_tmp_present post_log_failure \
  post_accountless_clear post_pdb_error post_avc post_pii empty_log; do
  run_case "$scenario" fail
done

[[ ! -e "$fastboot_marker" ]] || {
  printf 'persistence fixture contacted fastboot\n' >&2
  exit 1
}
if find "$production_artifact_root" -maxdepth 1 -name 'fixture_gate_f_persist_*' \
  -print -quit | grep -q .; then
  printf 'persistence fixture contaminated the production artifact root\n' >&2
  exit 1
fi
snapshot_production_root "$fixture_root/production_after"
cmp -s "$fixture_root/production_before.entries" "$fixture_root/production_after.entries" &&
  cmp -s "$fixture_root/production_before.sha256" "$fixture_root/production_after.sha256" || {
    printf 'persistence fixture changed the production artifact root\n' >&2
    exit 1
  }

cat <<EOF
classification=tb321fu_frp_gate_f_persistence_reboot_fixtures_pass
positive_cases=$positive_count
negative_cases=$negative_count
adb_scope=serial_HA2C5K1V_only
normal_reboot_max_per_case=1
automatic_reboot_retry=none
credential_material_received=none
account_identifiers_stored=none
physical_unlock_required=yes
raw_frp_access=none
recovery_entry=none
factory_reset=none
partition_writes=none
clean_build=none
ccache_change=none
fixture_authority_root=isolated_mktemp_only
production_artifact_root_write=none
EOF
