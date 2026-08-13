#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
gate="$script_dir/tb321fu_frp_gate_f_authorization_gate.sh"
workspace_root="$(realpath "$script_dir/../../../..")"
artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'
fixture_root="$(mktemp -d)"
fake_bin="$fixture_root/bin"
contact_marker="$fixture_root/device_tool_contact"
mkdir -p "$fake_bin"
trap 'rm -rf "$fixture_root"' EXIT

for tool in adb fastboot; do
  tool_path="$fake_bin/$tool"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf "printf 'contacted\\n' >> '%s'\n" "$contact_marker"
    printf '%s\n' 'exit 99'
  } > "$tool_path"
  chmod +x "$tool_path"
done
export PATH="$fake_bin:$PATH"

runbook="$workspace_root/device/lenovo/kirby/documents/20260812_m9.710_frp_gate_f_authorization_runbook.md"
runbook_sha='0fe0f695d31f899ed78e2b2e9da261420983dce8d25e5b05bbba27c07d202338'
runbook_review="$artifact_root/opus5_gate_f_runbook_final_review.txt"
runbook_review_sha='1feee5ddca2524f6bfe9ee95fac25eb4ca64db436b4f1a05afda5e8d3bf45ae2'
preauth_snapshot="$artifact_root/gate_f_preauthorization_snapshot.env"
preauth_snapshot_sha='b4cf25ee3d8c5c594fef766272de9ba5148c7bbe35ccca1649da6f98072730c8'
m9709_record="$workspace_root/device/lenovo/kirby/documents/20260812_m9.709_frp_property_gate_e_candidate_positive.md"
m9709_record_sha='1c5207f216396f703468887a56ba20d290e9c4a837630d30af62088325e450c3'
gate_sha="$(sha256sum "$gate" | awk '{print $1}')"
boot_id='01234567-89ab-cdef-0123-456789abcdef'

human_authorization_timestamp="$(date --iso-8601=seconds -d '-3 minutes')"
context_timestamp="$(date --iso-8601=seconds -d '-2 minutes')"
authorization_timestamp="$(date --iso-8601=seconds -d '-1 minute')"
authorization_valid_until="$(date --iso-8601=seconds -d '+4 hours')"

write_quote() {
  local path="$1"
  cat > "$path" <<'EOF'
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
}

write_authorization() {
  local path="$1" quote="$2" quote_sha
  quote_sha="$(sha256sum "$quote" | awk '{print $1}')"
  cat > "$path" <<EOF
schema=tb321fu_frp_gate_f_authorization_v1
serial=HA2C5K1V
authorization_context_boot_id=$boot_id
authorization_context_timestamp=$context_timestamp
human_authorization_timestamp=$human_authorization_timestamp
authorization_timestamp=$authorization_timestamp
authorization_valid_until=$authorization_valid_until
authorization_revoked=no
gate_path=$gate
gate_sha256=$gate_sha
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
}

write_review() {
  local path="$1" auth="$2" quote="$3" auth_sha quote_sha context_id
  auth_sha="$(sha256sum "$auth" | awk '{print $1}')"
  quote_sha="$(sha256sum "$quote" | awk '{print $1}')"
  context_id="$(sed -n 's/^authorization_context_boot_id=//p' "$auth")"
  cat > "$path" <<EOF
Fixture review. This file binds exact inputs; it grants no real authority.
VERDICT=APPROVE_GATE_F_AUTHORIZATION
BLOCKING_FINDINGS=0
MAPPED_AUTHORIZATION_SHA256=$auth_sha
MAPPED_HUMAN_QUOTE_SHA256=$quote_sha
MAPPED_RUNBOOK_SHA256=$runbook_sha
MAPPED_PREAUTH_SNAPSHOT_SHA256=$preauth_snapshot_sha
MAPPED_CONTEXT_BOOT_ID=$context_id
GATE_F_CHOICE=A
RAW_FRP_BOUNDARY=prohibited
CLEAN_BUILD_BOUNDARY=prohibited
EOF
}

replace_field() {
  local file="$1" key="$2" value="$3"
  sed -i "s|^${key}=.*|${key}=${value}|" "$file"
}

rebind_quote() {
  local auth="$1" quote="$2"
  replace_field "$auth" human_authorization_quote_sha256 \
    "$(sha256sum "$quote" | awk '{print $1}')"
}

prepare_case() {
  local name="$1" dir
  dir="$fixture_root/$name"
  mkdir "$dir"
  case_quote="$dir/human_quote.txt"
  case_auth="$dir/authorization.env"
  case_review="$dir/opus_review.txt"
  write_quote "$case_quote"
  write_authorization "$case_auth" "$case_quote"
  write_review "$case_review" "$case_auth" "$case_quote"
}

positive_count=0
negative_count=0

prepare_case positive
positive_output="$fixture_root/positive.out"
chmod 0444 "$case_quote" "$case_auth" "$case_review"
"$gate" --authorization "$case_auth" --review "$case_review" > "$positive_output"
grep -Fqx 'classification=tb321fu_m9710_frp_gate_f_authorization_pass' "$positive_output"
grep -Fqx 'factory_reset_count_authorized=1' "$positive_output"
grep -Fqx 'raw_frp_boundary=prohibited' "$positive_output"
grep -Fqx 'device_contact=none' "$positive_output"
positive_count=$((positive_count + 1))

run_negative() {
  local name="$1" mutation="$2" rc
  prepare_case "$name"
  case "$mutation" in
    quote_choice_c)
      replace_field "$case_quote" gate_f_choice C
      rebind_quote "$case_auth" "$case_quote"
      replace_field "$case_auth" gate_f_choice C
      write_review "$case_review" "$case_auth" "$case_quote"
      replace_field "$case_review" GATE_F_CHOICE C
      ;;
    quote_recent_yes)
      replace_field "$case_quote" recent_google_password_change yes
      rebind_quote "$case_auth" "$case_quote"
      replace_field "$case_auth" recent_google_password_change yes
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    quote_missing)
      sed -i '/^wifi_credentials_available=/d' "$case_quote"
      rebind_quote "$case_auth" "$case_quote"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    quote_duplicate)
      printf '%s\n' 'gate_f_choice=A' >> "$case_quote"
      rebind_quote "$case_auth" "$case_quote"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    quote_unknown)
      printf '%s\n' 'free_form_yes=yes' >> "$case_quote"
      rebind_quote "$case_auth" "$case_quote"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    quote_free_text)
      printf '%s\n' 'yes please proceed' >> "$case_quote"
      rebind_quote "$case_auth" "$case_quote"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    authorization_missing)
      sed -i '/^raw_frp_authorized=/d' "$case_auth"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    authorization_duplicate)
      printf '%s\n' 'raw_frp_authorized=no' >> "$case_auth"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    authorization_unknown)
      printf '%s\n' 'new_authority=yes' >> "$case_auth"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    bad_serial)
      replace_field "$case_auth" serial WRONG
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    bad_boot_id)
      replace_field "$case_auth" authorization_context_boot_id BAD
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    old_context)
      replace_field "$case_auth" human_authorization_timestamp \
        "$(date --iso-8601=seconds -d '-20 minutes')"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    context_before_human)
      replace_field "$case_auth" human_authorization_timestamp \
        "$(date --iso-8601=seconds -d '-1 minute')"
      replace_field "$case_auth" authorization_context_timestamp \
        "$(date --iso-8601=seconds -d '-2 minutes')"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    record_late)
      replace_field "$case_auth" authorization_context_timestamp \
        "$(date --iso-8601=seconds -d '-10 minutes')"
      replace_field "$case_auth" human_authorization_timestamp \
        "$(date --iso-8601=seconds -d '-11 minutes')"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    old_authorization)
      replace_field "$case_auth" authorization_context_timestamp \
        "$(date --iso-8601=seconds -d '-3 hours - 5 minutes')"
      replace_field "$case_auth" authorization_timestamp \
        "$(date --iso-8601=seconds -d '-3 hours')"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    expired)
      replace_field "$case_auth" authorization_valid_until \
        "$(date --iso-8601=seconds -d '-1 minute')"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    validity_too_long)
      replace_field "$case_auth" authorization_valid_until \
        "$(date --iso-8601=seconds -d '+9 hours')"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    empty_validity)
      replace_field "$case_auth" authorization_valid_until \
        "$(sed -n 's/^authorization_timestamp=//p' "$case_auth")"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    future_human_timestamp)
      replace_field "$case_auth" human_authorization_timestamp \
        "$(date --iso-8601=seconds -d '+10 minutes')"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    revoked)
      replace_field "$case_auth" authorization_revoked yes
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    wrong_gate_hash)
      replace_field "$case_auth" gate_sha256 "$(printf 'a%.0s' {1..64})"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    wrong_runbook_hash)
      replace_field "$case_auth" runbook_sha256 "$(printf 'a%.0s' {1..64})"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    wrong_quote_hash)
      replace_field "$case_auth" human_authorization_quote_sha256 \
        "$(printf 'a%.0s' {1..64})"
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    scope_*)
      key="${mutation#scope_}"
      replace_field "$case_auth" "$key" yes
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    private_pin_no)
      replace_field "$case_auth" private_pin_lskf_authorized no
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    gms_update_no)
      replace_field "$case_auth" normal_framework_gms_frp_update_authorized no
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    persistence_reboot_two)
      replace_field "$case_auth" normal_persistence_reboot_count_authorized 2
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    reset_count_two)
      replace_field "$case_auth" physical_recovery_factory_reset_count_authorized 2
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    wrong_reset_effects)
      replace_field "$case_auth" qualified_recovery_factory_reset_effects_authorized userdata_only
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    setupwizard_no)
      replace_field "$case_auth" setupwizard_previous_owner_challenge_authorized no
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    prior_account_no)
      replace_field "$case_auth" prior_account_physical_recovery_authorized no
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    final_reboot_two)
      replace_field "$case_auth" final_normal_reboot_count_authorized 2
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    human_recorded_no)
      replace_field "$case_auth" human_authorization_recorded no
      write_review "$case_review" "$case_auth" "$case_quote"
      ;;
    authorization_group_writable|review_group_writable|quote_group_writable)
      ;;
    review_reject)
      replace_field "$case_review" VERDICT REJECT_GATE_F_AUTHORIZATION
      ;;
    review_blocker)
      replace_field "$case_review" BLOCKING_FINDINGS 1
      ;;
    review_auth_map)
      replace_field "$case_review" MAPPED_AUTHORIZATION_SHA256 "$(printf 'b%.0s' {1..64})"
      ;;
    review_quote_map)
      replace_field "$case_review" MAPPED_HUMAN_QUOTE_SHA256 "$(printf 'b%.0s' {1..64})"
      ;;
    review_runbook_map)
      replace_field "$case_review" MAPPED_RUNBOOK_SHA256 "$(printf 'b%.0s' {1..64})"
      ;;
    review_snapshot_map)
      replace_field "$case_review" MAPPED_PREAUTH_SNAPSHOT_SHA256 "$(printf 'b%.0s' {1..64})"
      ;;
    review_boot_map)
      replace_field "$case_review" MAPPED_CONTEXT_BOOT_ID fedcba98-7654-3210-fedc-ba9876543210
      ;;
    review_raw_boundary)
      replace_field "$case_review" RAW_FRP_BOUNDARY allowed
      ;;
    review_clean_boundary)
      replace_field "$case_review" CLEAN_BUILD_BOUNDARY allowed
      ;;
    review_duplicate)
      printf '%s\n' 'VERDICT=APPROVE_GATE_F_AUTHORIZATION' >> "$case_review"
      ;;
    *) printf 'unknown fixture mutation: %s\n' "$mutation" >&2; exit 99 ;;
  esac
  chmod 0444 "$case_quote" "$case_auth" "$case_review"
  case "$mutation" in
    authorization_group_writable) chmod 0664 "$case_auth" ;;
    review_group_writable) chmod 0664 "$case_review" ;;
    quote_group_writable) chmod 0664 "$case_quote" ;;
  esac
  set +e
  "$gate" --authorization "$case_auth" --review "$case_review" \
    > "$fixture_root/$name.out" 2> "$fixture_root/$name.err"
  rc=$?
  set -e
  [[ "$rc" != 0 ]] || {
    printf 'negative fixture unexpectedly passed: %s\n' "$name" >&2
    exit 1
  }
  negative_count=$((negative_count + 1))
}

run_negative quote_choice_c quote_choice_c
run_negative quote_recent_yes quote_recent_yes
run_negative quote_missing quote_missing
run_negative quote_duplicate quote_duplicate
run_negative quote_unknown quote_unknown
run_negative quote_free_text quote_free_text
run_negative authorization_missing authorization_missing
run_negative authorization_duplicate authorization_duplicate
run_negative authorization_unknown authorization_unknown
run_negative bad_serial bad_serial
run_negative bad_boot_id bad_boot_id
run_negative old_context old_context
run_negative context_before_human context_before_human
run_negative record_late record_late
run_negative old_authorization old_authorization
run_negative expired expired
run_negative validity_too_long validity_too_long
run_negative empty_validity empty_validity
run_negative future_human_timestamp future_human_timestamp
run_negative revoked revoked
run_negative wrong_gate_hash wrong_gate_hash
run_negative wrong_runbook_hash wrong_runbook_hash
run_negative wrong_quote_hash wrong_quote_hash
run_negative private_pin_no private_pin_no
run_negative gms_update_no gms_update_no
run_negative persistence_reboot_two persistence_reboot_two
run_negative reset_count_two reset_count_two
run_negative wrong_reset_effects wrong_reset_effects
run_negative setupwizard_no setupwizard_no
run_negative prior_account_no prior_account_no
run_negative final_reboot_two final_reboot_two
run_negative human_recorded_no human_recorded_no
run_negative authorization_group_writable authorization_group_writable
run_negative review_group_writable review_group_writable
run_negative quote_group_writable quote_group_writable

for key in raw_frp_authorized second_factory_reset_authorized \
  account_removal_authorized oem_unlock_change_authorized \
  partition_write_authorized fastboot_erase_format_authorized \
  recovery_replacement_authorized slot_change_authorized stock_flash_authorized \
  automated_credential_entry_authorized credential_disclosure_authorized \
  clean_build_authorized out_deletion_authorized ccache_clear_disable_authorized; do
  run_negative "scope_$key" "scope_$key"
done

run_negative review_reject review_reject
run_negative review_blocker review_blocker
run_negative review_auth_map review_auth_map
run_negative review_quote_map review_quote_map
run_negative review_runbook_map review_runbook_map
run_negative review_snapshot_map review_snapshot_map
run_negative review_boot_map review_boot_map
run_negative review_raw_boundary review_raw_boundary
run_negative review_clean_boundary review_clean_boundary
run_negative review_duplicate review_duplicate

[[ ! -e "$contact_marker" ]] || {
  printf 'fixture contacted adb or fastboot\n' >&2
  exit 1
}

cat <<EOF
classification=tb321fu_frp_gate_f_authorization_gate_fixtures_pass
positive_cases=$positive_count
negative_cases=$negative_count
device_tool_contact=none
raw_frp_access=none
factory_reset=none
clean_build=none
ccache_change=none
EOF
