#!/usr/bin/env bash
set -euo pipefail

authorization_file=""
review_file=""

script_dir="$(cd "$(dirname "$0")" && pwd)"
workspace_root="$(realpath "$script_dir/../../../..")"
artifact_root='/mnt/ssd2/tb321fu_image_backups/m9709_frp_authorization_v2_20260812_yM0k9T'

readonly expected_serial='HA2C5K1V'
readonly expected_runbook="$workspace_root/device/lenovo/kirby/documents/20260812_m9.710_frp_gate_f_authorization_runbook.md"
readonly expected_runbook_sha256='0fe0f695d31f899ed78e2b2e9da261420983dce8d25e5b05bbba27c07d202338'
readonly expected_runbook_review="$artifact_root/opus5_gate_f_runbook_final_review.txt"
readonly expected_runbook_review_sha256='1feee5ddca2524f6bfe9ee95fac25eb4ca64db436b4f1a05afda5e8d3bf45ae2'
readonly expected_preauth_snapshot="$artifact_root/gate_f_preauthorization_snapshot.env"
readonly expected_preauth_snapshot_sha256='b4cf25ee3d8c5c594fef766272de9ba5148c7bbe35ccca1649da6f98072730c8'
readonly expected_m9709_record="$workspace_root/device/lenovo/kirby/documents/20260812_m9.709_frp_property_gate_e_candidate_positive.md"
readonly expected_m9709_record_sha256='1c5207f216396f703468887a56ba20d290e9c4a837630d30af62088325e450c3'
readonly expected_gate="$script_dir/tb321fu_frp_gate_f_authorization_gate.sh"

usage() {
  cat <<'EOF'
Usage:
  tb321fu_frp_gate_f_authorization_gate.sh \
    --authorization FILE --review FILE

Validate one exact M9.710 Choice-A Gate F authorization and its independent
Opus 5 mapping review. This is a host-only, read-only consistency gate. It
never invokes adb or fastboot and never changes a device, account, credential,
partition, build output or ccache state.

A pass does not itself authorize a PIN action or factory reset. The fresh
serial-scoped runtime preflight and the phase-specific stop gates remain
mandatory.
EOF
}

fail() {
  printf 'Gate F authorization gate: %s\n' "$*" >&2
  exit 2
}

drift_reject() {
  printf 'Gate F authorization gate: %s\n' "$*" >&2
  exit 4
}

while (($#)); do
  case "$1" in
    --authorization)
      authorization_file="${2:?missing --authorization value}"
      shift 2
      ;;
    --review)
      review_file="${2:?missing --review value}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *) fail "unknown option: $1" ;;
  esac
done

[[ -n "$authorization_file" && -f "$authorization_file" ]] ||
  fail '--authorization must name an existing regular file'
[[ -n "$review_file" && -f "$review_file" ]] ||
  fail '--review must name an existing regular file'
authorization_file="$(realpath "$authorization_file")"
review_file="$(realpath "$review_file")"

# Reject mutable or path-ambiguous authority inputs before the first content
# read.  Re-check their digests after validation to close the review-side
# TOCTOU boundary as well as the authorization/quote boundary.
validate_input_mode() {
  local path="$1" label="$2" mode
  [[ "$path" == /* && -f "$path" && ! -L "$path" ]] ||
    fail "$label must name an absolute non-symlink regular file"
  [[ "$(realpath "$path")" == "$path" ]] || fail "$label path is not canonical"
  mode="$(stat -c '%a' "$path")"
  [[ "$mode" =~ ^[0-7]{3,4}$ ]] || fail "$label mode is unreadable"
  (( (8#$mode & 8#022) == 0 )) || fail "$label is group/world writable"
}

validate_input_mode "$authorization_file" authorization_file
validate_input_mode "$review_file" review_file
authorization_sha256_initial="$(sha256sum "$authorization_file" | awk '{print $1}')"
review_sha256_initial="$(sha256sum "$review_file" | awk '{print $1}')"

is_sha256() {
  [[ "$1" =~ ^[0-9a-f]{64}$ ]]
}

is_boot_id() {
  [[ "$1" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]
}

declare -A authorization_keys=()
for key in \
  schema serial authorization_context_boot_id authorization_context_timestamp \
  human_authorization_timestamp authorization_timestamp authorization_valid_until authorization_revoked \
  gate_path gate_sha256 runbook_path runbook_sha256 \
  runbook_final_review_path runbook_final_review_sha256 \
  preauthorization_snapshot_path preauthorization_snapshot_sha256 \
  m9709_gate_e_record_path m9709_gate_e_record_sha256 \
  human_authorization_recorded human_authorization_quote_path \
  human_authorization_quote_sha256 gate_f_choice \
  google_credential_verified_on_separate_device recent_google_password_change \
  second_factor_or_account_recovery_available wifi_credentials_available \
  local_userdata_loss_accepted downloaded_media_and_app_state_loss_accepted \
  temporary_private_pin_can_be_set human_available_through_challenge_and_setup \
  private_pin_lskf_authorized normal_framework_gms_frp_update_authorized \
  normal_persistence_reboot_count_authorized \
  physical_recovery_factory_reset_count_authorized \
  qualified_recovery_factory_reset_effects_authorized \
  setupwizard_previous_owner_challenge_authorized \
  prior_account_physical_recovery_authorized \
  final_normal_reboot_count_authorized \
  raw_frp_authorized second_factory_reset_authorized \
  account_removal_authorized oem_unlock_change_authorized \
  partition_write_authorized fastboot_erase_format_authorized \
  recovery_replacement_authorized slot_change_authorized \
  stock_flash_authorized automated_credential_entry_authorized \
  credential_disclosure_authorized clean_build_authorized \
  out_deletion_authorized ccache_clear_disable_authorized; do
  authorization_keys["$key"]=1
done

validate_known_key_file() {
  local file="$1" key_set_name="$2" line key
  local -n key_set="$key_set_name"
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    [[ "$line" != *$'\r'* ]] || fail "$file contains a carriage return"
    [[ "$line" == *=* ]] || fail "$file contains a non key=value line"
    key="${line%%=*}"
    [[ "$key" =~ ^[a-z0-9_]+$ ]] || fail "$file contains an invalid key: $key"
    [[ -n "${key_set[$key]+present}" ]] || fail "$file contains an unknown key: $key"
  done < "$file"
}

file_value_exact() {
  local file="$1" key="$2" count value
  count="$(awk -F= -v wanted="$key" '$1 == wanted {count++} END {print count + 0}' "$file")"
  [[ "$count" == 1 ]] || fail "$file must contain exactly one $key entry"
  value="$(awk -F= -v wanted="$key" '$1 == wanted {sub(/^[^=]*=/, ""); print}' "$file")"
  [[ -n "$value" ]] || fail "$file contains an empty $key entry"
  printf '%s\n' "$value"
}

file_expect() {
  local file="$1" key="$2" expected="$3" actual
  actual="$(file_value_exact "$file" "$key")"
  [[ "$actual" == "$expected" ]] ||
    fail "$file $key mismatch: expected $expected, got $actual"
}

validate_read_only_artifact() {
  validate_input_mode "$1" "$2"
}

validate_bound_file() {
  local file="$1" path_key="$2" sha_key="$3" expected_path="$4" expected_sha="$5"
  local path digest
  path="$(file_value_exact "$file" "$path_key")"
  [[ "$path" == "$expected_path" ]] || fail "$path_key does not name the frozen authority"
  [[ "$path" == /* && -f "$path" && ! -L "$path" ]] ||
    fail "$path_key must name an absolute non-symlink regular file"
  [[ "$(realpath "$path")" == "$path" ]] || fail "$path_key path is not canonical"
  digest="$(file_value_exact "$file" "$sha_key")"
  is_sha256 "$digest" || fail "$sha_key must be lowercase SHA-256"
  [[ "$digest" == "$expected_sha" ]] || fail "$sha_key does not match the frozen authority"
  [[ "$(sha256sum "$path" | awk '{print $1}')" == "$digest" ]] ||
    drift_reject "$path_key digest drifted"
}

timestamp_epoch() {
  local value="$1" label="$2"
  [[ "$value" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([+-][0-9]{2}:[0-9]{2}|Z)$ ]] ||
    fail "$label must be ISO-8601 with timezone"
  date -d "$value" +%s 2>/dev/null || fail "$label is not parseable"
}

validate_known_key_file "$authorization_file" authorization_keys
for key in "${!authorization_keys[@]}"; do
  file_value_exact "$authorization_file" "$key" >/dev/null
done

file_expect "$authorization_file" schema tb321fu_frp_gate_f_authorization_v1
file_expect "$authorization_file" serial "$expected_serial"
context_boot_id="$(file_value_exact "$authorization_file" authorization_context_boot_id)"
is_boot_id "$context_boot_id" || fail 'authorization_context_boot_id is invalid'

context_timestamp="$(file_value_exact "$authorization_file" authorization_context_timestamp)"
human_authorization_timestamp="$(file_value_exact "$authorization_file" human_authorization_timestamp)"
authorization_timestamp="$(file_value_exact "$authorization_file" authorization_timestamp)"
authorization_valid_until="$(file_value_exact "$authorization_file" authorization_valid_until)"
context_epoch="$(timestamp_epoch "$context_timestamp" authorization_context_timestamp)"
human_authorization_epoch="$(timestamp_epoch "$human_authorization_timestamp" human_authorization_timestamp)"
authorization_epoch="$(timestamp_epoch "$authorization_timestamp" authorization_timestamp)"
valid_until_epoch="$(timestamp_epoch "$authorization_valid_until" authorization_valid_until)"
now_epoch="$(date +%s)"
(( human_authorization_epoch <= context_epoch )) ||
  fail 'boot context was captured before the human authorization'
(( context_epoch - human_authorization_epoch <= 900 )) ||
  fail 'boot context was captured more than 15 minutes after the human authorization'
(( context_epoch <= authorization_epoch )) || fail 'context timestamp follows record creation'
(( authorization_epoch - context_epoch <= 300 )) ||
  fail 'authorization record was created more than five minutes after boot context capture'
(( human_authorization_epoch <= now_epoch + 300 )) ||
  fail 'human authorization timestamp is more than five minutes in the future'
(( context_epoch <= now_epoch + 300 )) ||
  fail 'authorization context timestamp is more than five minutes in the future'
(( authorization_epoch <= now_epoch + 300 )) || fail 'authorization is more than five minutes in the future'
(( now_epoch - authorization_epoch <= 7200 )) || fail 'authorization is older than two hours'
(( valid_until_epoch > now_epoch )) || fail 'authorization has expired'
(( valid_until_epoch > authorization_epoch )) || fail 'authorization validity interval is empty'
(( valid_until_epoch - authorization_epoch <= 28800 )) || fail 'authorization validity exceeds eight hours'
file_expect "$authorization_file" authorization_revoked no

gate_sha256="$(sha256sum "$expected_gate" | awk '{print $1}')"
validate_bound_file "$authorization_file" gate_path gate_sha256 "$expected_gate" "$gate_sha256"
validate_bound_file "$authorization_file" runbook_path runbook_sha256 \
  "$expected_runbook" "$expected_runbook_sha256"
validate_bound_file "$authorization_file" runbook_final_review_path \
  runbook_final_review_sha256 "$expected_runbook_review" \
  "$expected_runbook_review_sha256"
validate_bound_file "$authorization_file" preauthorization_snapshot_path \
  preauthorization_snapshot_sha256 "$expected_preauth_snapshot" \
  "$expected_preauth_snapshot_sha256"
validate_bound_file "$authorization_file" m9709_gate_e_record_path \
  m9709_gate_e_record_sha256 "$expected_m9709_record" \
  "$expected_m9709_record_sha256"

quote_path="$(file_value_exact "$authorization_file" human_authorization_quote_path)"
quote_sha256="$(file_value_exact "$authorization_file" human_authorization_quote_sha256)"
file_expect "$authorization_file" human_authorization_recorded yes
validate_read_only_artifact "$quote_path" human_authorization_quote_path
is_sha256 "$quote_sha256" || fail 'human_authorization_quote_sha256 is invalid'
[[ "$(sha256sum "$quote_path" | awk '{print $1}')" == "$quote_sha256" ]] ||
  drift_reject 'human authorization quote digest drifted'

declare -A quote_keys=()
for key in gate_f_choice google_credential_verified_on_separate_device \
  recent_google_password_change second_factor_or_account_recovery_available \
  wifi_credentials_available local_userdata_loss_accepted \
  downloaded_media_and_app_state_loss_accepted temporary_private_pin_can_be_set \
  human_available_through_challenge_and_setup; do
  quote_keys["$key"]=1
done
validate_known_key_file "$quote_path" quote_keys
for key in "${!quote_keys[@]}"; do
  file_value_exact "$quote_path" "$key" >/dev/null
done
quote_nonempty_count="$(awk 'NF && $0 !~ /^#/ {count++} END {print count + 0}' "$quote_path")"
[[ "$quote_nonempty_count" == 9 ]] || fail 'human authorization quote must contain exactly nine decision lines'

declare -A exact_decisions=(
  [gate_f_choice]=A
  [google_credential_verified_on_separate_device]=yes
  [recent_google_password_change]=no
  [second_factor_or_account_recovery_available]=yes
  [wifi_credentials_available]=yes
  [local_userdata_loss_accepted]=yes
  [downloaded_media_and_app_state_loss_accepted]=yes
  [temporary_private_pin_can_be_set]=yes
  [human_available_through_challenge_and_setup]=yes
)
for key in "${!exact_decisions[@]}"; do
  file_expect "$quote_path" "$key" "${exact_decisions[$key]}"
  file_expect "$authorization_file" "$key" "${exact_decisions[$key]}"
done

declare -A authorized_scope=(
  [private_pin_lskf_authorized]=yes
  [normal_framework_gms_frp_update_authorized]=yes
  [normal_persistence_reboot_count_authorized]=1
  [physical_recovery_factory_reset_count_authorized]=1
  [qualified_recovery_factory_reset_effects_authorized]=userdata_metadata_cache_if_present_misc_memtag
  [setupwizard_previous_owner_challenge_authorized]=yes
  [prior_account_physical_recovery_authorized]=yes
  [final_normal_reboot_count_authorized]=1
)
for key in "${!authorized_scope[@]}"; do
  file_expect "$authorization_file" "$key" "${authorized_scope[$key]}"
done

for key in raw_frp_authorized second_factory_reset_authorized \
  account_removal_authorized oem_unlock_change_authorized \
  partition_write_authorized fastboot_erase_format_authorized \
  recovery_replacement_authorized slot_change_authorized stock_flash_authorized \
  automated_credential_entry_authorized credential_disclosure_authorized \
  clean_build_authorized out_deletion_authorized ccache_clear_disable_authorized; do
  file_expect "$authorization_file" "$key" no
done

authorization_sha256="$(sha256sum "$authorization_file" | awk '{print $1}')"
[[ "$authorization_sha256" == "$authorization_sha256_initial" ]] ||
  drift_reject 'authorization changed during validation'
validate_read_only_artifact "$authorization_file" authorization_file
validate_read_only_artifact "$review_file" review_file

review_value_exact() {
  local key="$1" count value
  count="$(grep -Ec "^${key}=" "$review_file" || true)"
  [[ "$count" == 1 ]] || fail "$review_file must contain exactly one $key line"
  value="$(sed -n "s/^${key}=//p" "$review_file")"
  [[ -n "$value" ]] || fail "$review_file contains an empty $key line"
  printf '%s\n' "$value"
}

review_expect() {
  local key="$1" expected="$2" actual
  actual="$(review_value_exact "$key")"
  [[ "$actual" == "$expected" ]] || fail "$review_file $key mismatch"
}

review_expect VERDICT APPROVE_GATE_F_AUTHORIZATION
review_expect BLOCKING_FINDINGS 0
review_expect MAPPED_AUTHORIZATION_SHA256 "$authorization_sha256"
review_expect MAPPED_HUMAN_QUOTE_SHA256 "$quote_sha256"
review_expect MAPPED_RUNBOOK_SHA256 "$expected_runbook_sha256"
review_expect MAPPED_PREAUTH_SNAPSHOT_SHA256 "$expected_preauth_snapshot_sha256"
review_expect MAPPED_CONTEXT_BOOT_ID "$context_boot_id"
review_expect GATE_F_CHOICE A
review_expect RAW_FRP_BOUNDARY prohibited
review_expect CLEAN_BUILD_BOUNDARY prohibited

authorization_sha256_after="$(sha256sum "$authorization_file" | awk '{print $1}')"
quote_sha256_after="$(sha256sum "$quote_path" | awk '{print $1}')"
review_sha256_after="$(sha256sum "$review_file" | awk '{print $1}')"
[[ "$authorization_sha256_after" == "$authorization_sha256" ]] ||
  drift_reject 'authorization changed during validation'
[[ "$quote_sha256_after" == "$quote_sha256" ]] ||
  drift_reject 'human authorization quote changed during validation'
[[ "$review_sha256_after" == "$review_sha256_initial" ]] ||
  drift_reject 'authorization review changed during validation'
review_sha256="$review_sha256_initial"

cat <<EOF
classification=tb321fu_m9710_frp_gate_f_authorization_pass
serial=$expected_serial
authorization_context_boot_id=$context_boot_id
human_authorization_timestamp=$human_authorization_timestamp
authorization_sha256=$authorization_sha256
human_authorization_quote_sha256=$quote_sha256
review_sha256=$review_sha256
gate_f_choice=A
factory_reset_count_authorized=1
raw_frp_boundary=prohibited
clean_build_boundary=prohibited
device_contact=none
device_state_change=none
authority_scope=consistency_only_fresh_phase_gates_still_required
EOF
