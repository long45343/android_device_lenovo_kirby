#!/usr/bin/env bash
set -euo pipefail

source_script_dir="$(cd "$(dirname "$0")" && pwd)"
workspace_root="$(realpath "$source_script_dir/../../../..")"
production_artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'
fixture_root="$(mktemp -d)"
artifact_root="$fixture_root/artifacts"
script_dir="$fixture_root/tools"
fake_bin="$fixture_root/bin"
command_log="$fixture_root/adb_commands.txt"
fastboot_marker="$fixture_root/fastboot_contact"
mkdir -p "$artifact_root" "$script_dir" "$fake_bin"
trap 'rm -rf "$fixture_root"' EXIT

# Run derived copies rooted entirely under mktemp.  The source workspace anchor
# remains exact, but neither a forged review nor a synthetic preflight can ever
# occupy the production evidence root, even after SIGKILL or host power loss.
for name in tb321fu_frp_gate_f_authorization_gate.sh \
  tb321fu_frp_gate_f_safe_logcat.sh tb321fu_frp_gate_f_preflight.sh \
  tb321fu_frp_gate_f_pin_observer.sh; do
  sed \
    -e "s|^workspace_root=.*|workspace_root='$workspace_root'|" \
    -e "s|^artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'|artifact_root='$artifact_root'|" \
    "$source_script_dir/$name" > "$script_dir/$name"
  chmod +x "$script_dir/$name"
done
observer="$script_dir/tb321fu_frp_gate_f_pin_observer.sh"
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
pin_state="${FAKE_PIN_STATE:-false}"
printf '%q ' "$@" >> "${FAKE_ADB_COMMAND_LOG:?}"
printf '\n' >> "${FAKE_ADB_COMMAND_LOG:?}"
[[ "${1:-}" == -s && "${2:-}" == HA2C5K1V ]] || exit 97
command="${3:-}"
if [[ "$command" == get-state ]]; then
  [[ "$scenario" == adb_lost ]] && exit 1
  printf '%s\n' device
  exit 0
fi
if [[ "$command" == logcat ]]; then
  case "$scenario" in
    no_success) ;;
    log_failure)
      printf '%s\n' '08-12 22:00:00.000 5000 5001 E FactoryResetProtectionManager: Failed to set FRP secret'
      ;;
    accountless_clear)
      printf '%s\n' '08-12 22:00:00.000 5000 5001 I FactoryResetProtectionManager: No LSKF is set, clearing accounts for FRP'
      ;;
    log_pii)
      printf '%s\n' '08-12 22:00:00.000 5000 5001 I FactoryResetProtectionManager: Account {name=fixture@example.invalid, type=com.google}'
      ;;
    *)
      printf '%s\n' '08-12 22:00:00.000 5000 5001 I FactoryResetProtectionManager: harmless android.hardware.boot@1.2::IBootControl Object@1a2b3c'
      printf '%s\n' '08-12 22:00:00.000 5000 5001 I FactoryResetProtectionManager: Successfully wrote new FRP secret'
      ;;
  esac
  while :; do /bin/sleep 1; done
fi
[[ "$command" == shell ]] || exit 96
remote="${*:4}"
case "$remote" in
  'cat /proc/sys/kernel/random/boot_id')
    [[ "$scenario" == boot_changed && "$pin_state" == true ]] &&
      printf '%s\n' fedcba98-7654-3210-fedc-ba9876543210 ||
      printf '%s\n' 01234567-89ab-cdef-0123-456789abcdef
    ;;
  'pidof system_server')
    [[ "$scenario" == pid_restarted && "$pin_state" == true ]] && printf '%s\n' 2002 || printf '%s\n' 2001
    ;;
  'getprop ro.boot.slot_suffix') printf '%s\n' _a ;;
  'getprop ro.frp.pst') printf '%s\n' /dev/block/bootdevice/by-name/frp ;;
  'getprop ro.boot.vbmeta.digest') printf '%s\n' bb8bf60bf157bc8254d9faec1f5ab5adeea6346c3adb59fccf66305a30610234 ;;
  'service check persistent_data_block')
    [[ "$scenario" == service_missing ]] && printf '%s\n' 'Service persistent_data_block: not found' || printf '%s\n' 'Service persistent_data_block: found'
    ;;
  *'dumpsys account'*'type=com.google'*)
    [[ "$scenario" == accounts_changed && "$pin_state" == true ]] && printf '%s\n' 1 || printf '%s\n' 2
    ;;
  *'dumpsys lock_settings'*'CredentialType:'*)
    if [[ "$scenario" == already_secure ]]; then
      printf '%s\n' PIN
    elif [[ "$scenario" == secure_false ]]; then
      printf '%s\n' NONE
    else
      [[ "$pin_state" == true ]] && printf '%s\n' PIN || printf '%s\n' NONE
    fi
    ;;
  *'dumpsys persistent_data_block'*'Has FRP credential handle:'*)
    [[ "$scenario" == pdb_active ]] && printf '%s\n' 'FRP state: true' || printf '%s\n' 'FRP state: false'
    if [[ "$scenario" != secret_file_missing && "$pin_state" == true ]]; then
      printf '%s\n' 'FRP secret file /data/system/frp_secret exists, contents omitted.'
    fi
    if [[ "$scenario" == pdb_tmp_present && "$pin_state" == true ]]; then
      printf '%s\n' 'FRP secret file /data/system/frp_secret_tmp exists, contents omitted.'
    fi
    printf '%s\n' 'FRP secret present but omitted.'
    [[ "$scenario" == pdb_verified_green ]] &&
      printf '%s\n' 'Verified boot state: green' ||
      printf '%s\n' 'Verified boot state: orange'
    if [[ "$scenario" == handle_false || "$pin_state" != true ]]; then
      printf '%s\n' 'Has FRP credential handle: false'
    else
      printf '%s\n' 'Has FRP credential handle: true'
    fi
    if [[ "$scenario" == pdb_duplicate ]]; then
      printf '%s\n' 'FRP secret present but omitted.'
    fi
    ;;
  *) printf 'unexpected fake adb shell command: %s\n' "$remote" >&2; exit 95 ;;
esac
EOF
chmod +x "$fake_bin/adb"
export PATH="$fake_bin:$PATH"
export FAKE_ADB_COMMAND_LOG="$command_log"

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
review="$fixture_root/opus_review.txt"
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
human_authorization_timestamp="$(date --iso-8601=seconds -d '-3 minutes')"
context_timestamp="$(date --iso-8601=seconds -d '-2 minutes')"
authorization_timestamp="$(date --iso-8601=seconds -d '-1 minute')"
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
cat > "$review" <<EOF
Fixture-only mapping review.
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
chmod 0444 "$quote" "$authorization" "$review"

implementation_review="$artifact_root/codex_m9711_host_gates_final_audit.txt"
good_implementation_review="$fixture_root/good_implementation_review.txt"
bad_implementation_review="$fixture_root/bad_implementation_review.txt"
authorization_gate_sha="$(sha256sum "$authorization_gate" | awk '{print $1}')"
safe_logcat_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_safe_logcat.sh" | awk '{print $1}')"
preflight_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_preflight.sh" | awk '{print $1}')"
pin_observer_sha="$(sha256sum "$observer" | awk '{print $1}')"
cat > "$implementation_review" <<EOF
Fixture-only M9.711 implementation review.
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
  "$implementation_review" > "$bad_implementation_review"
chmod 0444 "$implementation_review" "$bad_implementation_review"
cp -- "$implementation_review" "$good_implementation_review"
chmod 0444 "$good_implementation_review"

preflight_dir="$artifact_root/fixture_preflight"
mkdir "$preflight_dir"
preflight_finish_timestamp="$(date --iso-8601=seconds -d '-1 minute')"
cat > "$preflight_dir/summary.env" <<EOF
schema=tb321fu_m9711_frp_gate_f_preflight_v1
classification=tb321fu_m9711_frp_gate_f_preflight_pass
start_timestamp=$preflight_finish_timestamp
finish_timestamp=$preflight_finish_timestamp
serial=HA2C5K1V
authorization_sha256=$authorization_sha
authorization_review_sha256=$(sha256sum "$review" | awk '{print $1}')
implementation_review_sha256=$(sha256sum "$implementation_review" | awk '{print $1}')
authorization_gate_sha256=$authorization_gate_sha
safe_logcat_sha256=$safe_logcat_sha
preflight_sha256=$preflight_sha
pin_observer_sha256=$pin_observer_sha
authorization_context_boot_id=01234567-89ab-cdef-0123-456789abcdef
boot_id=01234567-89ab-cdef-0123-456789abcdef
system_server_pid=2001
slot=_a
product_device=TB321FU
system_product_device=kirby
build_type=user
debuggable=0
selinux=Enforcing
crypto_state=encrypted
setup_complete=1
device_provisioned=1
google_account_count=2
account_identifiers_stored=no
has_secure_screen_lock=false
lockscreen_disabled=false
persistent_data_block_service=found
raw_frp_access=none
factory_reset=none
partition_writes=none
pin_action_authorized_by_this_output=no
factory_reset_authorized_by_this_output=no
EOF
printf '%s\n' 'fixture=preflight' > "$preflight_dir/fixture.txt"
chmod 0444 "$preflight_dir/summary.env" "$preflight_dir/fixture.txt"
sha256sum "$preflight_dir/summary.env" "$preflight_dir/fixture.txt" > "$preflight_dir/artifact_sha256.txt"
chmod 0444 "$preflight_dir/artifact_sha256.txt"

positive_count=0
negative_count=0
case_index=0

run_pair() {
  local scenario="$1" expectation="$2" rc pin_dir selected_implementation_review
  local selected_human
  case_index=$((case_index + 1))
  pin_dir="$artifact_root/case_${case_index}"
  if [[ "$scenario" == artifact_symlink ]]; then
    outside_dir="$fixture_root/pin_symlink_outside_${case_index}"
    mkdir "$outside_dir"
    ln -s "$outside_dir" "$pin_dir"
  fi
  export FAKE_SCENARIO="$scenario"
  export FAKE_PIN_STATE=false
  selected_implementation_review="$implementation_review"
  if [[ "$scenario" == implementation_review_reject ]]; then
    chmod 0644 "$implementation_review"
    cp -- "$bad_implementation_review" "$implementation_review"
    chmod 0444 "$implementation_review"
  elif [[ "$scenario" == implementation_review_wrong_name ]]; then
    selected_implementation_review="$bad_implementation_review"
  fi
  selected_human="$artifact_root/human_${case_index}.env"
  cat > "$selected_human" <<EOF
schema=tb321fu_m9711_frp_gate_f_oem_unlock_ui_preflight_v1
observation_timestamp=$(date --iso-8601=seconds)
preflight_summary_sha256=$(sha256sum "$preflight_dir/summary.env" | awk '{print $1}')
developer_options_reports_bootloader_already_unlocked=yes
oem_unlock_or_bootloader_lock_state_changed=no
EOF
  case "$scenario" in
    human_oem_unlock_summary_missing)
      sed -i 's/developer_options_reports_bootloader_already_unlocked=yes/developer_options_reports_bootloader_already_unlocked=no/' "$selected_human" ;;
    human_oem_unlock_state_changed)
      sed -i 's/oem_unlock_or_bootloader_lock_state_changed=no/oem_unlock_or_bootloader_lock_state_changed=yes/' "$selected_human" ;;
    human_preflight_replay)
      sed -i 's/preflight_summary_sha256=.*/preflight_summary_sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' "$selected_human" ;;
    human_preflight_pii)
      sed -i 's/oem_unlock_or_bootloader_lock_state_changed=no/oem_unlock_or_bootloader_lock_state_changed=fixture@example.invalid/' "$selected_human" ;;
  esac
  chmod 0444 "$selected_human"
  set +e
  "$observer" --phase arm --authorization "$authorization" --review "$review" \
    --implementation-review "$selected_implementation_review" \
    --preflight-dir "$preflight_dir" --human-preflight-observation "$selected_human" \
    --artifact-dir "$pin_dir" --timeout-seconds 1 \
    > "$fixture_root/${scenario}_arm.out" 2> "$fixture_root/${scenario}_arm.err"
  arm_rc=$?
  set -e
  if [[ "$scenario" == implementation_review_reject ]]; then
    chmod 0644 "$implementation_review"
    cp -- "$good_implementation_review" "$implementation_review"
    chmod 0444 "$implementation_review"
  fi
  if [[ "$scenario" == artifact_symlink || "$scenario" == implementation_review_reject || "$scenario" == implementation_review_wrong_name || "$scenario" == already_secure || "$scenario" == service_missing ||
        "$scenario" == human_oem_unlock_summary_missing ||
        "$scenario" == human_oem_unlock_state_changed ||
        "$scenario" == human_preflight_replay ||
        "$scenario" == human_preflight_pii ||
        "$scenario" == accounts_changed || "$scenario" == boot_changed ||
        "$scenario" == pid_restarted || "$scenario" == adb_lost ]]; then
    if [[ "$scenario" == accounts_changed || "$scenario" == boot_changed ||
          "$scenario" == pid_restarted ]]; then
      # These scenarios change only after the PIN state flips, so arm must pass.
      :
    else
      [[ "$arm_rc" != 0 ]] || {
        printf 'negative arm fixture unexpectedly passed: %s\n' "$scenario" >&2
        exit 1
      }
      negative_count=$((negative_count + 1))
      if [[ "$scenario" == artifact_symlink && -e "$outside_dir/failure.env" ]]; then
        printf 'PIN observer failure escaped through an artifact symlink\n' >&2
        exit 1
      fi
      if [[ "$scenario" == human_preflight_pii &&
         -e "$pin_dir/human_preflight_observation.env" ]]; then
        printf 'unsafe OEM-unlock UI preflight observation was retained\n' >&2
        exit 1
      fi
      rm -r -- "$pin_dir"
      return
    fi
  fi
  [[ "$arm_rc" == 0 ]] || {
    printf 'PIN observer arm failed unexpectedly: %s\n' "$scenario" >&2
    sed -n '1,80p' "$fixture_root/${scenario}_arm.err" >&2
    exit 1
  }
  grep -Fqx 'classification=tb321fu_m9711_frp_gate_f_pin_observer_armed' "$pin_dir/arm.env"
  if [[ "$scenario" == observer_killed ]]; then
    kill -KILL "$(sed -n 's/^observer_pid=//p' "$pin_dir/arm.env")" 2>/dev/null || true
    /bin/sleep 0.2
  elif [[ "$scenario" == observer_start_ticks_drift ]]; then
    sed -i 's/^observer_start_ticks=.*/observer_start_ticks=1/' "$pin_dir/arm.env"
    chmod 0444 "$pin_dir/arm.env"
  elif [[ "$scenario" == retained_human_missing ]]; then
    rm -f -- "$pin_dir/human_preflight_observation.env"
  fi
  export FAKE_PIN_STATE=true
  set +e
  "$observer" --phase finish --authorization "$authorization" --review "$review" \
    --implementation-review "$selected_implementation_review" \
    --preflight-dir "$preflight_dir" --artifact-dir "$pin_dir" --timeout-seconds 1 \
    > "$fixture_root/${scenario}_finish.out" 2> "$fixture_root/${scenario}_finish.err"
  rc=$?
  set -e
  if [[ "$expectation" == pass ]]; then
    [[ "$rc" == 0 ]] || {
      printf 'positive PIN observer finish failed: %s\n' "$scenario" >&2
      sed -n '1,100p' "$fixture_root/${scenario}_finish.err" >&2
      exit 1
    }
    grep -Fqx 'classification=tb321fu_m9711_frp_gate_f_post_pin_machine_pass' "$pin_dir/summary.env"
    grep -Fqx 'credential_material_received=no' "$pin_dir/summary.env"
    grep -Fqx 'account_identifiers_stored=no' "$pin_dir/summary.env"
    grep -Fqx 'developer_options_reports_bootloader_already_unlocked=yes' \
      "$pin_dir/summary.env"
    grep -Fqx 'oem_unlock_or_bootloader_lock_state_changed=no' "$pin_dir/summary.env"
    [[ -f "$pin_dir/human_preflight_observation.env" &&
       ! -L "$pin_dir/human_preflight_observation.env" ]]
    grep -Fqx "implementation_review_sha256=$(sha256sum "$implementation_review" | awk '{print $1}')" \
      "$pin_dir/summary.env"
    grep -Fqx 'persistence_reboot_authorized_by_this_output=no' "$pin_dir/summary.env"
    grep -Fqx 'factory_reset_authorized_by_this_output=no' "$pin_dir/summary.env"
    positive_count=$((positive_count + 1))
  else
    [[ "$rc" != 0 ]] || {
      printf 'negative PIN observer fixture unexpectedly passed: %s\n' "$scenario" >&2
      exit 1
    }
    grep -Fqx 'classification=tb321fu_m9711_frp_gate_f_pin_observer_fail' "$pin_dir/failure.env"
    if [[ "$scenario" == log_pii ]]; then
      [[ ! -s "$pin_dir/pin_filtered_logcat.txt" ]] || {
        printf 'PII fixture log was not purged\n' >&2
        exit 1
      }
    fi
    negative_count=$((negative_count + 1))
  fi
  rm -r -- "$pin_dir"
}

run_pair positive pass
for scenario in artifact_symlink implementation_review_reject implementation_review_wrong_name \
  already_secure service_missing \
  human_oem_unlock_summary_missing human_oem_unlock_state_changed \
  human_preflight_replay human_preflight_pii adb_lost secure_false handle_false \
  secret_file_missing pdb_active pdb_verified_green pdb_duplicate no_success \
  pdb_tmp_present log_failure accountless_clear log_pii observer_killed \
  observer_start_ticks_drift retained_human_missing \
  accounts_changed pid_restarted boot_changed; do
  run_pair "$scenario" fail
done

[[ ! -e "$fastboot_marker" ]] || {
  printf 'PIN observer fixture contacted fastboot\n' >&2
  exit 1
}
[[ -s "$command_log" ]] || {
  printf 'PIN observer fixture recorded no adb commands\n' >&2
  exit 1
}
if grep -Evq '^-s HA2C5K1V ' "$command_log"; then
  printf 'PIN observer fixture found an unscoped adb command\n' >&2
  exit 1
fi
if grep -Eiq ' (reboot|root|remount|push|pull|install|uninstall|sideload|disable-verity|enable-verity|tcpip|pair|connect|disconnect)( |$)' "$command_log"; then
  printf 'PIN observer fixture found a mutating adb command\n' >&2
  exit 1
fi
if grep -Eiq '(settings\\ (put|delete)|cmd\\ persistent_data_block\\ (activate|deactivate|set)|/dev/block/.*/frp.*(dd|cat)|dd\\ .*frp)' "$command_log"; then
  printf 'PIN observer fixture found a prohibited shell command\n' >&2
  exit 1
fi
if find "$production_artifact_root" -maxdepth 1 -name 'fixture_gate_f_pin_*' \
  -print -quit | grep -q .; then
  printf 'PIN observer fixture contaminated the production artifact root\n' >&2
  exit 1
fi

cat <<EOF
classification=tb321fu_frp_gate_f_pin_observer_fixtures_pass
positive_cases=$positive_count
negative_cases=$negative_count
adb_scope=serial_HA2C5K1V_only
adb_operations=get_state_shell_reads_filtered_logcat_only
fastboot_contact=none
credential_material_received=none
account_identifiers_stored=none
raw_frp_access=none
reboot=none
factory_reset=none
partition_writes=none
clean_build=none
ccache_change=none
fixture_authority_root=isolated_mktemp_only
production_artifact_root_write=none
EOF
