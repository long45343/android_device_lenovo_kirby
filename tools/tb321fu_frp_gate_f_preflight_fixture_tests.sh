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

# Run derived copies whose only semantic changes are the isolated artifact root
# and the source-workspace anchor.  A fixture crash can therefore leave no file
# that any production Gate F script will accept as authority or phase evidence.
for name in tb321fu_frp_gate_f_authorization_gate.sh \
  tb321fu_frp_gate_f_safe_logcat.sh tb321fu_frp_gate_f_preflight.sh \
  tb321fu_frp_gate_f_pin_observer.sh; do
  sed \
    -e "s|^workspace_root=.*|workspace_root='$workspace_root'|" \
    -e "s|^artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'|artifact_root='$artifact_root'|" \
    "$source_script_dir/$name" > "$script_dir/$name"
  chmod +x "$script_dir/$name"
done
preflight="$script_dir/tb321fu_frp_gate_f_preflight.sh"
authorization_gate="$script_dir/tb321fu_frp_gate_f_authorization_gate.sh"
cp -- "$production_artifact_root/opus5_gate_f_runbook_final_review.txt" \
  "$artifact_root/opus5_gate_f_runbook_final_review.txt"
cp -- "$production_artifact_root/gate_f_preauthorization_snapshot.env" \
  "$artifact_root/gate_f_preauthorization_snapshot.env"
cp -- "$production_artifact_root/frp_gate_e_result_manifest.env" \
  "$artifact_root/frp_gate_e_result_manifest.env"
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
command_log="${FAKE_ADB_COMMAND_LOG:?}"
state_root="${FAKE_ADB_STATE_ROOT:?}"
printf '%q ' "$@" >> "$command_log"
printf '\n' >> "$command_log"

[[ "${1:-}" == -s && "${2:-}" == HA2C5K1V ]] || exit 97
command="${3:-}"

if [[ "$command" == get-state ]]; then
  [[ "$scenario" == adb_unavailable ]] && exit 1
  printf '%s\n' device
  exit 0
fi

if [[ "$command" == logcat ]]; then
  if [[ "$scenario" == log_failure ]]; then
    printf '%s\n' '08-12 22:00:00.000  2001  2002 E PersistentDataBlockService: Failed to write FRP secret file'
  elif [[ "$scenario" == log_pii ]]; then
    printf '%s\n' '08-12 22:00:00.000  2001  2002 I FactoryResetProtectionManager: Account {name=fixture@example.invalid, type=com.google}'
  else
    printf '%s\n' '08-12 22:00:00.000  2001  2002 I PersistentDataBlockService: harmless android.hardware.boot@1.2::IBootControl Object@1a2b3c'
    printf '%s\n' '08-12 22:00:00.000  2001  2002 I PersistentDataBlockService: FRP secret matched, FRP deactivated.'
  fi
  exit 0
fi

[[ "$command" == shell ]] || exit 96
remote="${*:4}"

case "$remote" in
  'cat /proc/sys/kernel/random/boot_id')
    counter="$state_root/boot_count"
    count=0
    [[ -f "$counter" ]] && count="$(<"$counter")"
    count=$((count + 1))
    printf '%s' "$count" > "$counter"
    if [[ "$scenario" == boot_id_mismatch ]]; then
      printf '%s\n' fedcba98-7654-3210-fedc-ba9876543210
    elif [[ "$scenario" == boot_changed && "$count" -gt 1 ]]; then
      printf '%s\n' fedcba98-7654-3210-fedc-ba9876543210
    else
      printf '%s\n' 01234567-89ab-cdef-0123-456789abcdef
    fi
    ;;
  'pidof system_server')
    counter="$state_root/pid_count"
    count=0
    [[ -f "$counter" ]] && count="$(<"$counter")"
    count=$((count + 1))
    printf '%s' "$count" > "$counter"
    if [[ "$scenario" == pid_restarted && "$count" -gt 1 ]]; then
      printf '%s\n' 2002
    else
      printf '%s\n' 2001
    fi
    ;;
  'getprop ro.boot.slot_suffix') [[ "$scenario" == slot_b ]] && printf '%s\n' _b || printf '%s\n' _a ;;
  'getprop ro.product.device') [[ "$scenario" == wrong_product ]] && printf '%s\n' kirby || printf '%s\n' TB321FU ;;
  'getprop ro.product.system.device') printf '%s\n' kirby ;;
  'getprop ro.build.type') [[ "$scenario" == userdebug ]] && printf '%s\n' userdebug || printf '%s\n' user ;;
  'getprop ro.debuggable') [[ "$scenario" == debuggable ]] && printf '%s\n' 1 || printf '%s\n' 0 ;;
  'getenforce') [[ "$scenario" == permissive ]] && printf '%s\n' Permissive || printf '%s\n' Enforcing ;;
  'getprop ro.crypto.state') [[ "$scenario" == unencrypted ]] && printf '%s\n' unsupported || printf '%s\n' encrypted ;;
  'getprop sys.boot_completed') [[ "$scenario" == boot_incomplete ]] && printf '%s\n' 0 || printf '%s\n' 1 ;;
  'getprop ro.vendor.build.version.incremental') [[ "$scenario" == wrong_vendor ]] && printf '%s\n' 1 || printf '%s\n' 1786501616 ;;
  'getprop ro.frp.pst') [[ "$scenario" == wrong_property ]] && printf '%s\n' /wrong || printf '%s\n' /dev/block/bootdevice/by-name/frp ;;
  'getprop ro.boot.vbmeta.digest') [[ "$scenario" == wrong_vbmeta ]] && printf 'a%.0s' {1..64} || printf '%s\n' bb8bf60bf157bc8254d9faec1f5ab5adeea6346c3adb59fccf66305a30610234 ;;
  'getprop ro.boot.vbmeta.size') [[ "$scenario" == wrong_vbmeta_size ]] && printf '%s\n' 16895 || printf '%s\n' 16896 ;;
  'getprop ro.boot.verifiedbootstate') [[ "$scenario" == wrong_verified ]] && printf '%s\n' green || printf '%s\n' orange ;;
  'getprop ro.boot.vbmeta.device_state') [[ "$scenario" == locked_device_state ]] && printf '%s\n' locked || printf '%s\n' unlocked ;;
  'getprop ro.boot.flash.locked') [[ "$scenario" == flash_locked_nonempty ]] && printf '%s\n' 1 || true ;;
  'getprop ro.virtual_ab.snapshot_merge_status') [[ "$scenario" == snapshot_merging ]] && printf '%s\n' merging || true ;;
  'settings get secure user_setup_complete') [[ "$scenario" == setup_incomplete ]] && printf '%s\n' 0 || printf '%s\n' 1 ;;
  'settings get global device_provisioned') [[ "$scenario" == device_unprovisioned ]] && printf '%s\n' 0 || printf '%s\n' 1 ;;
  'settings get secure lockscreen.disabled') [[ "$scenario" == lockscreen_disabled ]] && printf '%s\n' 1 || printf '%s\n' 0 ;;
  'settings get global wifi_on') [[ "$scenario" == wifi_off ]] && printf '%s\n' 0 || printf '%s\n' 1 ;;
  *'dumpsys lock_settings'*'CredentialType:'*) [[ "$scenario" == already_secure ]] && printf '%s\n' PIN || printf '%s\n' NONE ;;
  *'dumpsys account'*'type=com.google'*) [[ "$scenario" == no_accounts ]] && printf '%s\n' 0 || printf '%s\n' 2 ;;
  *'dumpsys battery'*'level:'*) [[ "$scenario" == battery_low ]] && printf '%s\n' 49 || printf '%s\n' 95 ;;
  *'dumpsys battery'*'temperature:'*)
    [[ "$scenario" == battery_temperature_invalid ]] && printf '%s\n' unknown || printf '%s\n' 265 ;;
  *'dumpsys battery'*'USB powered:'*) [[ "$scenario" == unpowered ]] && printf '%s\n' false || printf '%s\n' true ;;
  *'dumpsys battery'*'AC powered:'*) printf '%s\n' false ;;
  *'dumpsys battery'*'Wireless powered:'*) printf '%s\n' false ;;
  'service check persistent_data_block') [[ "$scenario" == service_missing ]] && printf '%s\n' 'Service persistent_data_block: not found' || printf '%s\n' 'Service persistent_data_block: found' ;;
  'readlink -f /dev/block/bootdevice/by-name/frp') [[ "$scenario" == wrong_target ]] && printf '%s\n' /dev/block/sda8 || printf '%s\n' /dev/block/sda9 ;;
  *'ls -lZ "$target"'*)
    if [[ "$scenario" == wrong_label ]]; then
      printf '%s\n' 'brw-rw---- 1 root root u:object_r:block_device:s0 8, 9 2026-08-12 22:00 /dev/block/sda9'
    else
      printf '%s\n' 'brw------- 1 system system u:object_r:frp_block_device:s0 8, 9 2026-08-12 22:00 /dev/block/sda9'
    fi
    ;;
  *'dumpsys persistent_data_block'*'Has FRP credential handle:'*)
    [[ "$scenario" == pdb_active ]] && printf '%s\n' 'FRP state: true' || printf '%s\n' 'FRP state: false'
    [[ "$scenario" == pdb_file_missing ]] ||
      printf '%s\n' 'FRP secret file /data/system/frp_secret exists, contents omitted.'
    [[ "$scenario" == pdb_tmp_present ]] &&
      printf '%s\n' 'FRP secret file /data/system/frp_secret_tmp exists, contents omitted.'
    [[ "$scenario" == pdb_magic_missing ]] && printf '%s\n' 'FRP magic not found' || printf '%s\n' 'FRP secret present but omitted.'
    [[ "$scenario" == pdb_verified_green ]] && printf '%s\n' 'Verified boot state: green' || printf '%s\n' 'Verified boot state: orange'
    if [[ "$scenario" != pdb_handle_missing ]]; then
      [[ "$scenario" == pdb_handle_true ]] &&
        printf '%s\n' 'Has FRP credential handle: true' ||
        printf '%s\n' 'Has FRP credential handle: false'
    fi
    if [[ "$scenario" == pdb_duplicate ]]; then
      printf '%s\n' 'FRP secret present but omitted.'
    fi
    ;;
  *'pm path '*)
    if [[ "$scenario" == package_missing && "$remote" == *com.google.android.gsf* ]]; then
      true
    else
      printf '%s\n' '1'
    fi
    ;;
  *)
    printf 'unexpected fake adb shell command: %s\n' "$remote" >&2
    exit 95
    ;;
esac
EOF
chmod +x "$fake_bin/adb"
export PATH="$fake_bin:$PATH"
export FAKE_ADB_COMMAND_LOG="$command_log"
export FAKE_ADB_STATE_ROOT="$fixture_root/state"
mkdir -p "$FAKE_ADB_STATE_ROOT"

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
preflight_sha="$(sha256sum "$preflight" | awk '{print $1}')"
pin_observer_sha="$(sha256sum "$script_dir/tb321fu_frp_gate_f_pin_observer.sh" | awk '{print $1}')"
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
sed 's/MAPPED_PREFLIGHT_SHA256=.*/MAPPED_PREFLIGHT_SHA256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' \
  "$implementation_review" > "$bad_implementation_review"
chmod 0444 "$implementation_review" "$bad_implementation_review"
cp -- "$implementation_review" "$good_implementation_review"
chmod 0444 "$good_implementation_review"

positive_count=0
negative_count=0
case_index=0

run_case() {
  local scenario="$1" expectation="$2" rc output_dir selected_implementation_review
  case_index=$((case_index + 1))
  output_dir="$artifact_root/case_${case_index}"
  if [[ "$scenario" == artifact_symlink ]]; then
    outside_dir="$fixture_root/preflight_symlink_outside_${case_index}"
    mkdir "$outside_dir"
    ln -s "$outside_dir" "$output_dir"
  fi
  rm -rf -- "$FAKE_ADB_STATE_ROOT"
  mkdir -p "$FAKE_ADB_STATE_ROOT"
  export FAKE_SCENARIO="$scenario"
  selected_implementation_review="$implementation_review"
  if [[ "$scenario" == implementation_review_reject ]]; then
    chmod 0644 "$implementation_review"
    cp -- "$bad_implementation_review" "$implementation_review"
    chmod 0444 "$implementation_review"
  elif [[ "$scenario" == implementation_review_wrong_name ]]; then
    selected_implementation_review="$bad_implementation_review"
  fi
  set +e
  "$preflight" --authorization "$authorization" --review "$review" \
    --implementation-review "$selected_implementation_review" \
    --artifact-dir "$output_dir" > "$fixture_root/$scenario.out" \
    2> "$fixture_root/$scenario.err"
  rc=$?
  set -e
  if [[ "$scenario" == implementation_review_reject ]]; then
    chmod 0644 "$implementation_review"
    cp -- "$good_implementation_review" "$implementation_review"
    chmod 0444 "$implementation_review"
  fi
  if [[ "$expectation" == pass ]]; then
    [[ "$rc" == 0 ]] || {
      printf 'positive preflight fixture failed: %s\n' "$scenario" >&2
      sed -n '1,80p' "$fixture_root/$scenario.err" >&2
      tail -n 20 "$command_log" >&2 || true
      exit 1
    }
    grep -Fqx 'classification=tb321fu_m9711_frp_gate_f_preflight_pass' "$output_dir/summary.env"
    grep -Fqx 'account_identifiers_stored=no' "$output_dir/summary.env"
    grep -Fqx "implementation_review_sha256=$(sha256sum "$implementation_review" | awk '{print $1}')" \
      "$output_dir/summary.env"
    grep -Fqx 'pin_action_authorized_by_this_output=no' "$output_dir/summary.env"
    grep -Fqx 'factory_reset_authorized_by_this_output=no' "$output_dir/summary.env"
    positive_count=$((positive_count + 1))
  else
    [[ "$rc" != 0 ]] || {
      printf 'negative preflight fixture unexpectedly passed: %s\n' "$scenario" >&2
      exit 1
    }
    if [[ "$scenario" == artifact_symlink ]]; then
      [[ ! -e "$outside_dir/summary.env" ]] || {
        printf 'preflight failure escaped through an artifact symlink\n' >&2
        exit 1
      }
    elif [[ "$scenario" == implementation_review_wrong_name ]]; then
      [[ ! -e "$output_dir" ]] || {
        printf 'preflight created output before canonical review-name validation\n' >&2
        exit 1
      }
    else
      grep -Fqx 'classification=tb321fu_m9711_frp_gate_f_preflight_fail' "$output_dir/summary.env"
    fi
    if [[ "$scenario" == log_pii ]]; then
      [[ ! -s "$output_dir/frp_filtered_logcat.txt" ]] || {
        printf 'PII fixture line reached the preflight log artifact\n' >&2
        exit 1
      }
      grep -Fqx 'pii_detected=yes' "$output_dir/frp_filtered_logcat_pii.env"
    fi
    negative_count=$((negative_count + 1))
  fi
  [[ ! -e "$output_dir" && ! -L "$output_dir" ]] || rm -r -- "$output_dir"
}

run_case positive pass
for scenario in artifact_symlink implementation_review_reject implementation_review_wrong_name \
  adb_unavailable boot_id_mismatch slot_b wrong_product userdebug \
  debuggable permissive unencrypted boot_incomplete wrong_vendor wrong_property \
  wrong_vbmeta wrong_vbmeta_size wrong_verified locked_device_state \
  flash_locked_nonempty snapshot_merging setup_incomplete device_unprovisioned \
  wifi_off lockscreen_disabled already_secure no_accounts \
  battery_low battery_temperature_invalid unpowered service_missing wrong_target wrong_label pdb_active \
  pdb_magic_missing pdb_file_missing pdb_handle_missing pdb_handle_true \
  pdb_verified_green pdb_duplicate pdb_tmp_present package_missing log_failure log_pii \
  pid_restarted boot_changed; do
  run_case "$scenario" fail
done

[[ ! -e "$fastboot_marker" ]] || {
  printf 'preflight fixture contacted fastboot\n' >&2
  exit 1
}
[[ -s "$command_log" ]] || {
  printf 'preflight fixture recorded no adb commands\n' >&2
  exit 1
}
if grep -Evq '^-s HA2C5K1V ' "$command_log"; then
  printf 'preflight fixture found an unscoped adb command\n' >&2
  exit 1
fi
if grep -Eiq ' (reboot|root|remount|push|pull|install|uninstall|sideload|disable-verity|enable-verity|tcpip|pair|connect|disconnect)( |$)' "$command_log"; then
  printf 'preflight fixture found a mutating adb command\n' >&2
  exit 1
fi
if grep -Eiq '(settings\\ (put|delete)|cmd\\ persistent_data_block\\ (activate|deactivate|set)|/dev/block/.*/frp.*(dd|cat)|dd\\ .*frp|wm\\ data|recovery\\ --wipe)' "$command_log"; then
  printf 'preflight fixture found a prohibited shell command\n' >&2
  exit 1
fi
if find "$production_artifact_root" -maxdepth 1 -name 'fixture_gate_f_preflight_*' \
  -print -quit | grep -q .; then
  printf 'preflight fixture contaminated the production artifact root\n' >&2
  exit 1
fi

cat <<EOF
classification=tb321fu_frp_gate_f_preflight_fixtures_pass
positive_cases=$positive_count
negative_cases=$negative_count
adb_scope=serial_HA2C5K1V_only
adb_operations=get_state_shell_reads_filtered_logcat_only
fastboot_contact=none
account_identifiers_stored=none
raw_frp_access=none
lifecycle_actions=none
factory_reset=none
partition_writes=none
clean_build=none
ccache_change=none
fixture_authority_root=isolated_mktemp_only
production_artifact_root_write=none
EOF
