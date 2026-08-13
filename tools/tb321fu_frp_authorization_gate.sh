#!/usr/bin/env bash
set -euo pipefail

phase=""
authorization_file=""
execution_record=""

script_dir="$(cd "$(dirname "$0")" && pwd)"
workspace_root="$(realpath "$script_dir/../../../..")"

readonly expected_serial='HA2C5K1V'
readonly expected_slot='a'
readonly expected_property_name='ro.frp.pst'
readonly expected_property_value='/dev/block/bootdevice/by-name/frp'
readonly expected_candidate_repo='device/lenovo/kirby'
readonly expected_candidate_path='vendor.prop'
readonly expected_candidate_baseline_sha256='3e7c50dad1d1c829ca8299ac3932fb75dbac5d8721ee0d32416923f45a7aae55'
readonly expected_carrier_dependency_path='BoardConfig.mk'
readonly expected_baseline_manifest_sha256='af7bd8b443f61ff478db1eab10cfc74bb76f3ddf374a273ec45967dcbd5b736b'
readonly expected_recovery_path='/mnt/ssd2/tb321fu_image_backups/m9682_recovery_battery_policy_fix_20260811_kkSggz/recovery.img'
readonly expected_recovery_sha256='776f647d4e84426d308671632522633a23afc18134a049b7d307019aff0fc136'
readonly expected_recovery_bytes='104857600'
readonly candidate_vendor_prop="$workspace_root/$expected_candidate_repo/$expected_candidate_path"
readonly carrier_dependency="$workspace_root/$expected_candidate_repo/$expected_carrier_dependency_path"
declare -ar expected_source_repos=(
  'device/lenovo/kirby'
  'vendor/lenovo/kirby'
  'frameworks/base'
)

usage() {
  cat <<'EOF'
Usage:
  tb321fu_frp_authorization_gate.sh --phase PHASE --authorization FILE
                                    [--execution-record FILE]

PHASE is one of:
  host-build      Validate permission to prepare the one-line FRP host
                  candidate using ccache enabled and uncleared.
  raw-preimage    Validate the separately authorized temporary rooted-Recovery
                  route immediately before any device action.
  first-boot      Validate permission immediately before installing/booting the
                  potentially mutating FRP candidate. A separate carrier/AVB
                  manifest gate is still mandatory.

This is a host-only consistency gate. It never invokes adb or fastboot, never
edits the authorization or evidence inputs, and never grants authority by
itself. Read-only source-state validation uses only git --no-optional-locks
rev-parse/status. A pass means only that immutable human-quote, Opus-review
and phase records satisfy the M9.706 contract. It is not a replacement for
reading the actual human instruction or for a pre-write review.
EOF
}

fail() {
  printf 'FRP authorization gate: %s\n' "$*" >&2
  exit 2
}

phase_reject() {
  printf 'FRP authorization gate: %s\n' "$*" >&2
  exit 3
}

drift_reject() {
  printf 'FRP authorization gate: %s\n' "$*" >&2
  exit 4
}

while (($#)); do
  case "$1" in
    --phase) phase="${2:?missing --phase value}"; shift 2 ;;
    --authorization) authorization_file="${2:?missing --authorization value}"; shift 2 ;;
    --execution-record) execution_record="${2:?missing --execution-record value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) fail "unknown option: $1" ;;
  esac
done

case "$phase" in
  host-build|raw-preimage|first-boot) ;;
  *) fail '--phase must be host-build, raw-preimage, or first-boot' ;;
esac

[[ -n "$authorization_file" && -f "$authorization_file" ]] || {
  fail '--authorization must name an existing regular file'
}
authorization_file="$(realpath "$authorization_file")"
authorization_sha256_before="$(sha256sum "$authorization_file" | awk '{print $1}')"

is_sha256() {
  [[ "$1" =~ ^[0-9a-f]{64}$ ]]
}

declare -A authorization_keys=()
for key in \
  schema serial target_slot property_name property_value \
  authorization_context_boot_id device_source_revision \
  vendor_source_revision frameworks_base_source_revision \
  source_state_record_path source_state_record_sha256 \
  baseline_carrier_manifest_path baseline_carrier_manifest_sha256 \
  preimage_choice first_boot_choice authorization_timestamp authorization_valid_until \
  authorization_revoked \
  human_authorization_recorded human_authorization_quote_path \
  human_authorization_quote_sha256 opus5_mapping_review opus5_mapping_review_scope \
  opus5_mapping_review_path opus5_mapping_review_sha256 \
  build_lane authorized_write_scope avb_signing_key_policy \
  avb_rollback_index_policy avb_descriptor_delta_policy \
  clean_build_authorized ccache_clear_or_disable_authorized \
  out_deletion_authorized lifecycle_authorized factory_reset_authorized \
  account_state_change_authorized oem_unlock_change_authorized \
  separate_frp_activation_change_authorized raw_restore_authorized \
  frp_erase_or_zero_authorized lockout_test_authorized \
  edl_or_firehose_authorized fastboot_fetch_frp_authorized \
  automatic_recovery_adb_authorized rooted_recovery_route_authorized \
  recovery_a_write_authorized raw_read_authorized \
  qualified_recovery_a_restore_authorized recovery_requalification_authorized \
  no_preimage_risk_accepted frp_first_boot_mutation_authorized \
  qualified_recovery_rollback_path qualified_recovery_rollback_sha256 \
  temporary_rooted_recovery_write_scope; do
  authorization_keys["$key"]=1
done

declare -A execution_keys=()
for key in \
  schema serial authorization_sha256 execution_evidence_valid_from \
  execution_record_timestamp execution_valid_until \
  raw_read_status preimage_artifact_path preimage_size_bytes preimage_sha256 \
  two_reads_match raw_frp_write_status frp_erase_or_zero_status \
  temporary_rooted_recovery_sha256 rooted_recovery_write_scope \
  rooted_recovery_installed_window_recorded rooted_recovery_installed_from \
  rooted_recovery_installed_until \
  qualified_recovery_restored_sha256 temporary_rooted_recovery_removed \
  recovery_default_off_seconds recovery_manual_adb_uid \
  recovery_manual_adb_selinux recovery_sideload_shell_closed \
  recovery_cancel_menu_adb_absent android_return_slot android_return_build_type \
  android_return_debuggable android_return_selinux android_return_encrypted; do
  execution_keys["$key"]=1
done

validate_known_keys() {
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
  [[ "$actual" == "$expected" ]] || {
    fail "$file $key mismatch: expected $expected, got $actual"
  }
}

canonical_bound_file() {
  local path_key="$1" sha_key="$2" key_file="$3"
  local path expected_sha actual_sha
  path="$(file_value_exact "$key_file" "$path_key")"
  [[ "$path" == /* && -f "$path" ]] || fail "$path_key must name an absolute regular file"
  [[ "$(realpath "$path")" == "$path" ]] || fail "$path_key must be canonical"
  expected_sha="$(file_value_exact "$key_file" "$sha_key")"
  is_sha256 "$expected_sha" || fail "$sha_key must be lowercase SHA-256"
  actual_sha="$(sha256sum "$path" | awk '{print $1}')"
  [[ "$actual_sha" == "$expected_sha" ]] || drift_reject "$path_key digest mismatch"
  bound_path="$path"
  bound_sha256="$actual_sha"
}

validate_timestamp() {
  local value="$1" label="$2" allow_future="${3:-no}" timestamp_epoch now age
  [[ "$value" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([+-][0-9]{2}:[0-9]{2}|Z)$ ]] || {
    fail "$label must be an ISO-8601 timestamp with timezone"
  }
  timestamp_epoch="$(date -d "$value" +%s 2>/dev/null)" || fail "$label is not parseable"
  now="$(date +%s)"
  if [[ "$allow_future" != yes ]]; then
    (( timestamp_epoch <= now + 300 )) || fail "$label is more than five minutes in the future"
  fi
  age=$((now - timestamp_epoch))
  printf '%s\n' "$age"
}

require_exact_decision_line() {
  local file="$1" label="$2"
  shift 2
  local token
  for token in "$@"; do
    if grep -Fxq -- "$token" "$file"; then
      return 0
    fi
  done
  fail "$file does not contain the recorded $label decision line"
}

reject_exact_decision_lines() {
  local file="$1" label="$2"
  shift 2
  local token
  for token in "$@"; do
    if grep -Fxq -- "$token" "$file"; then
      fail "$file contains a contradictory $label decision line: $token"
    fi
  done
}

is_git_revision() {
  [[ "$1" =~ ^[0-9a-f]{40}$ ]]
}

is_context_boot_id() {
  [[ "$1" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]
}

directory_manifest_sha256() {
  (
    local directory="$1" relative digest
    cd "$directory" || return 1
    while IFS= read -r -d '' relative; do
      relative="${relative#./}"
      [[ "$relative" != *$'\n'* ]] || return 1
      digest="$(sha256sum -- "$relative" | awk '{print $1}')" || return 1
      printf '%s  %s\n' "$relative" "$digest"
    done < <(find . \( -type f -o -type l \) -print0 | LC_ALL=C sort -z)
  ) | sha256sum | awk '{print $1}'
}

declare -a source_repo_heads=()
declare -a source_repo_entry_counts=()
declare -A source_entry_status=()
declare -A source_entry_path=()
declare -A source_entry_kind=()
declare -A source_entry_sha256=()

validate_source_state_record() {
  local record="$1" index entry count key status path kind digest classification rationale
  local record_timestamp record_timestamp_epoch source_age_seconds expected_name expected_head
  declare -A source_state_keys=()

  for key in schema record_timestamp repo_count \
    candidate_target_repo candidate_target_path candidate_target_baseline_sha256 \
    carrier_dependency_path carrier_dependency_sha256; do
    source_state_keys["$key"]=1
  done

  file_expect "$record" schema tb321fu_frp_source_state_v1
  file_expect "$record" repo_count 3
  for index in 1 2 3; do
    for key in "repo_${index}_name" "repo_${index}_head" "repo_${index}_entry_count"; do
      source_state_keys["$key"]=1
    done
    count="$(file_value_exact "$record" "repo_${index}_entry_count")"
    [[ "$count" =~ ^[0-9]+$ ]] || fail "repo_${index}_entry_count must be numeric"
    (( count <= 4096 )) || fail "repo_${index}_entry_count exceeds the bounded limit"
    source_repo_entry_counts[$index]="$count"
    for ((entry = 1; entry <= count; entry++)); do
      for key in status path kind sha256 classification rationale; do
        source_state_keys["repo_${index}_entry_${entry}_${key}"]=1
      done
    done
  done
  validate_known_keys "$record" source_state_keys

  record_timestamp="$(file_value_exact "$record" record_timestamp)"
  validate_timestamp "$record_timestamp" source_state_record_timestamp >/dev/null
  record_timestamp_epoch="$(date -d "$record_timestamp" +%s)"
  (( record_timestamp_epoch <= authorization_timestamp_epoch )) || {
    fail 'source-state record postdates the authorization timestamp'
  }
  source_age_seconds=$((authorization_timestamp_epoch - record_timestamp_epoch))
  (( source_age_seconds <= 900 )) || {
    fail 'source-state record is more than fifteen minutes older than the authorization'
  }

  for index in 1 2 3; do
    expected_name="${expected_source_repos[$((index - 1))]}"
    case "$index" in
      1) expected_head="$device_source_revision" ;;
      2) expected_head="$vendor_source_revision" ;;
      3) expected_head="$frameworks_base_source_revision" ;;
    esac
    file_expect "$record" "repo_${index}_name" "$expected_name"
    file_expect "$record" "repo_${index}_head" "$expected_head"
    source_repo_heads[$index]="$expected_head"
  done

  file_expect "$record" candidate_target_repo "$expected_candidate_repo"
  file_expect "$record" candidate_target_path "$expected_candidate_path"
  file_expect "$record" candidate_target_baseline_sha256 \
    "$expected_candidate_baseline_sha256"
  file_expect "$record" carrier_dependency_path "$expected_carrier_dependency_path"
  source_carrier_dependency_sha256="$(file_value_exact "$record" carrier_dependency_sha256)"
  is_sha256 "$source_carrier_dependency_sha256" || {
    fail 'carrier_dependency_sha256 must be lowercase SHA-256'
  }
  source_candidate_baseline_sha256="$(file_value_exact "$record" candidate_target_baseline_sha256)"

  declare -A seen_status_paths=()
  for index in 1 2 3; do
    count="${source_repo_entry_counts[$index]}"
    for ((entry = 1; entry <= count; entry++)); do
      key="$index:$entry"
      status="$(file_value_exact "$record" "repo_${index}_entry_${entry}_status")"
      path="$(file_value_exact "$record" "repo_${index}_entry_${entry}_path")"
      kind="$(file_value_exact "$record" "repo_${index}_entry_${entry}_kind")"
      digest="$(file_value_exact "$record" "repo_${index}_entry_${entry}_sha256")"
      classification="$(file_value_exact "$record" "repo_${index}_entry_${entry}_classification")"
      rationale="$(file_value_exact "$record" "repo_${index}_entry_${entry}_rationale")"

      [[ ${#status} -eq 2 && "$status" =~ ^[[:space:]MADRCU?!]{2}$ ]] || {
        fail "repo_${index}_entry_${entry}_status is not a two-character porcelain XY value"
      }
      [[ "$path" != /* && "$path" != ../* && "$path" != */../* && \
         "$path" != *'/..' && "$path" != *$'\t'* && "$path" != *$'\n'* ]] || {
        fail "repo_${index}_entry_${entry}_path is not a safe relative path"
      }
      [[ "$path" != *' -> '* ]] || {
        fail 'rename/copy porcelain entries are unsupported in an authorization snapshot'
      }
      case "$kind" in file|dir|deleted) ;; *) fail "invalid source-state kind: $kind" ;; esac
      if [[ "$kind" == deleted ]]; then
        [[ "$digest" == deleted ]] || fail 'deleted source-state entries must use sha256=deleted'
      else
        is_sha256 "$digest" || fail 'source-state entry digest must be lowercase SHA-256'
      fi
      case "$classification" in
        carrier_input|candidate_target|unrelated_preserved) ;;
        *) fail "invalid source-state classification: $classification" ;;
      esac
      [[ "$rationale" != [[:space:]]* && "$rationale" != =* ]] || {
        fail 'source-state rationale must not begin with whitespace or equals'
      }
      [[ -z "${seen_status_paths["$index"$'\t'"$status"$'\t'"$path"]+present}" ]] || {
        fail "duplicate source-state status/path pair in repo $index: $status $path"
      }
      seen_status_paths["$index"$'\t'"$status"$'\t'"$path"]=1
      if [[ "$index" == 1 && "$path" == "$expected_candidate_path" ]]; then
        [[ "$classification" == candidate_target ]] || {
          fail 'a dirty vendor.prop entry must be classified candidate_target'
        }
      fi
      if [[ "$index" == 1 && "$path" == "$expected_carrier_dependency_path" ]]; then
        [[ "$classification" == carrier_input ]] || {
          fail 'a dirty BoardConfig.mk entry must be classified carrier_input'
        }
      fi
      source_entry_status[$key]="$status"
      source_entry_path[$key]="$path"
      source_entry_kind[$key]="$kind"
      source_entry_sha256[$key]="$digest"
    done
  done
}

validate_current_source_baseline() {
  local index entry pair_index count repo_name repo_root current_head current_status line key full actual_digest
  local -a current_pairs=() recorded_pairs=() current_sorted=() recorded_sorted=()

  for index in 1 2 3; do
    repo_name="${expected_source_repos[$((index - 1))]}"
    repo_root="$workspace_root/$repo_name"
    [[ -d "$repo_root/.git" ]] || drift_reject "source repo is missing: $repo_name"
    current_head="$(git --no-optional-locks -C "$repo_root" rev-parse HEAD 2>/dev/null)" || {
      drift_reject "cannot read source revision: $repo_name"
    }
    [[ "$current_head" == "${source_repo_heads[$index]}" ]] || {
      drift_reject "source revision changed: $repo_name"
    }
    current_status="$(LC_ALL=C git --no-optional-locks -C "$repo_root" \
      status --porcelain=v1 --untracked-files=normal 2>/dev/null)" || {
      drift_reject "cannot read source status: $repo_name"
    }
    current_pairs=()
    while IFS= read -r line; do
      [[ -n "$line" ]] || continue
      [[ ${#line} -ge 4 ]] || drift_reject "malformed porcelain output: $repo_name"
      current_pairs+=("${line:0:2}"$'\t'"${line:3}")
    done <<< "$current_status"
    recorded_pairs=()
    count="${source_repo_entry_counts[$index]}"
    for ((entry = 1; entry <= count; entry++)); do
      key="$index:$entry"
      recorded_pairs+=("${source_entry_status[$key]}"$'\t'"${source_entry_path[$key]}")
    done
    current_sorted=()
    recorded_sorted=()
    if ((${#current_pairs[@]})); then
      mapfile -t current_sorted < <(printf '%s\n' "${current_pairs[@]}" | LC_ALL=C sort)
    fi
    if ((${#recorded_pairs[@]})); then
      mapfile -t recorded_sorted < <(printf '%s\n' "${recorded_pairs[@]}" | LC_ALL=C sort)
    fi
    [[ ${#current_sorted[@]} -eq ${#recorded_sorted[@]} ]] || {
      drift_reject "source dirty-path set changed: $repo_name"
    }
    for pair_index in "${!current_sorted[@]}"; do
      [[ "${current_sorted[$pair_index]}" == "${recorded_sorted[$pair_index]}" ]] || {
        drift_reject "source dirty-path set changed: $repo_name"
      }
    done

    for ((entry = 1; entry <= count; entry++)); do
      key="$index:$entry"
      full="$repo_root/${source_entry_path[$key]}"
      case "${source_entry_kind[$key]}" in
        file)
          [[ -f "$full" || -L "$full" ]] || drift_reject "source file disappeared: $repo_name/${source_entry_path[$key]}"
          actual_digest="$(sha256sum -- "$full" | awk '{print $1}')" || {
            drift_reject "cannot hash source file: $repo_name/${source_entry_path[$key]}"
          }
          ;;
        dir)
          [[ -d "$full" ]] || drift_reject "source directory disappeared: $repo_name/${source_entry_path[$key]}"
          actual_digest="$(directory_manifest_sha256 "$full")" || {
            drift_reject "cannot hash source directory: $repo_name/${source_entry_path[$key]}"
          }
          ;;
        deleted)
          [[ ! -e "$full" && ! -L "$full" ]] || drift_reject "deleted source path reappeared: $repo_name/${source_entry_path[$key]}"
          actual_digest=deleted
          ;;
      esac
      [[ "$actual_digest" == "${source_entry_sha256[$key]}" ]] || {
        drift_reject "source entry content changed: $repo_name/${source_entry_path[$key]}"
      }
    done
  done

  [[ -f "$candidate_vendor_prop" ]] || drift_reject 'candidate vendor.prop is missing'
  [[ "$(sha256sum "$candidate_vendor_prop" | awk '{print $1}')" == \
     "$source_candidate_baseline_sha256" ]] || {
    drift_reject 'candidate vendor.prop baseline digest changed'
  }
  [[ "$(awk '/^ro\.frp\.pst=/{count++} END {print count + 0}' "$candidate_vendor_prop")" == 0 ]] || {
    drift_reject 'host-build baseline already contains ro.frp.pst'
  }
  [[ -f "$carrier_dependency" ]] || drift_reject 'BoardConfig.mk is missing'
  [[ "$(sha256sum "$carrier_dependency" | awk '{print $1}')" == \
     "$source_carrier_dependency_sha256" ]] || {
    drift_reject 'BoardConfig.mk carrier dependency changed'
  }
}

validate_first_boot_source_delta() {
  local property_count exact_count stripped_sha256
  [[ -f "$candidate_vendor_prop" ]] || drift_reject 'candidate vendor.prop is missing'
  property_count="$(awk '/^ro\.frp\.pst=/{count++} END {print count + 0}' "$candidate_vendor_prop")"
  exact_count="$(awk -v exact="$expected_property_name=$expected_property_value" \
    '$0 == exact {count++} END {print count + 0}' "$candidate_vendor_prop")"
  [[ "$property_count" == 1 && "$exact_count" == 1 ]] || {
    drift_reject 'first-boot vendor.prop lacks the single exact Stock FRP line'
  }
  stripped_sha256="$(awk -v exact="$expected_property_name=$expected_property_value" \
    '$0 != exact {print}' "$candidate_vendor_prop" | sha256sum | awk '{print $1}')"
  [[ "$stripped_sha256" == "$source_candidate_baseline_sha256" ]] || {
    drift_reject 'first-boot vendor.prop contains an unauthorized additional delta'
  }
}

validate_known_keys "$authorization_file" authorization_keys

file_expect "$authorization_file" schema tb321fu_frp_authorization_v2
file_expect "$authorization_file" serial "$expected_serial"
file_expect "$authorization_file" target_slot "$expected_slot"
file_expect "$authorization_file" property_name "$expected_property_name"
file_expect "$authorization_file" property_value "$expected_property_value"
authorization_context_boot_id="$(file_value_exact "$authorization_file" authorization_context_boot_id)"
is_context_boot_id "$authorization_context_boot_id" || {
  fail 'authorization_context_boot_id must be a canonical lowercase UUID'
}
device_source_revision="$(file_value_exact "$authorization_file" device_source_revision)"
vendor_source_revision="$(file_value_exact "$authorization_file" vendor_source_revision)"
frameworks_base_source_revision="$(file_value_exact "$authorization_file" frameworks_base_source_revision)"
for source_revision in \
  "$device_source_revision" "$vendor_source_revision" "$frameworks_base_source_revision"; do
  is_git_revision "$source_revision" || fail 'source revisions must be lowercase 40-hex values'
done
file_expect "$authorization_file" baseline_carrier_manifest_sha256 \
  "$expected_baseline_manifest_sha256"
file_expect "$authorization_file" authorization_revoked no
file_expect "$authorization_file" human_authorization_recorded yes
file_expect "$authorization_file" opus5_mapping_review APPROVE
file_expect "$authorization_file" opus5_mapping_review_scope \
  host-build,raw-preimage,first-boot
file_expect "$authorization_file" build_lane ccache_enabled_uncleared_non_clean
file_expect "$authorization_file" authorized_write_scope \
  minimum_frp_delta_vendor_and_avb_parents_slot_a_only
file_expect "$authorization_file" avb_signing_key_policy same_private_key_as_m9690
file_expect "$authorization_file" avb_rollback_index_policy equal_to_m9690
file_expect "$authorization_file" avb_descriptor_delta_policy intended_write_set_only

for prohibition in \
  clean_build_authorized ccache_clear_or_disable_authorized \
  out_deletion_authorized lifecycle_authorized factory_reset_authorized \
  account_state_change_authorized oem_unlock_change_authorized \
  separate_frp_activation_change_authorized raw_restore_authorized \
  frp_erase_or_zero_authorized lockout_test_authorized \
  edl_or_firehose_authorized fastboot_fetch_frp_authorized \
  automatic_recovery_adb_authorized; do
  file_expect "$authorization_file" "$prohibition" no
done

authorization_timestamp="$(file_value_exact "$authorization_file" authorization_timestamp)"
authorization_age_seconds="$(validate_timestamp "$authorization_timestamp" authorization_timestamp)"
authorization_timestamp_epoch="$(date -d "$authorization_timestamp" +%s)"
authorization_valid_until="$(file_value_exact "$authorization_file" authorization_valid_until)"
validate_timestamp "$authorization_valid_until" authorization_valid_until yes >/dev/null
authorization_valid_until_epoch="$(date -d "$authorization_valid_until" +%s)"
current_epoch="$(date +%s)"
(( authorization_age_seconds <= 86400 )) || fail 'authorization is older than 24 hours'
(( authorization_valid_until_epoch >= current_epoch )) || fail 'authorization has expired'
(( authorization_valid_until_epoch >= authorization_timestamp_epoch )) || {
  fail 'authorization_valid_until predates authorization_timestamp'
}
(( authorization_valid_until_epoch - authorization_timestamp_epoch <= 86400 )) || {
  fail 'authorization validity window exceeds 24 hours'
}

canonical_bound_file source_state_record_path \
  source_state_record_sha256 "$authorization_file"
source_state_record_path="$bound_path"
source_state_record_sha256="$bound_sha256"
validate_source_state_record "$source_state_record_path"

canonical_bound_file baseline_carrier_manifest_path \
  baseline_carrier_manifest_sha256 "$authorization_file"
baseline_manifest_path="$bound_path"
baseline_manifest_sha256="$bound_sha256"
file_expect "$baseline_manifest_path" classification m9690_ucsi_owner_signed_carrier_frozen_prewrite
file_expect "$baseline_manifest_path" serial "$expected_serial"
file_expect "$baseline_manifest_path" target_slot "$expected_slot"
file_expect "$baseline_manifest_path" write_count 3

canonical_bound_file human_authorization_quote_path \
  human_authorization_quote_sha256 "$authorization_file"
human_quote_path="$bound_path"
human_quote_sha256="$bound_sha256"
canonical_bound_file opus5_mapping_review_path \
  opus5_mapping_review_sha256 "$authorization_file"
opus5_review_path="$bound_path"
opus5_review_sha256="$bound_sha256"

[[ "$(stat -c %s "$human_quote_path")" -ge 6 ]] || fail 'human authorization quote is too short'
[[ "$(stat -c %s "$opus5_review_path")" -ge 30 ]] || fail 'Opus 5 mapping review is too short'
grep -Fxq 'decision=APPROVE' "$opus5_review_path" || {
  fail 'Opus 5 mapping review lacks exact decision=APPROVE'
}
if grep -Eq '^decision=(BLOCK|REJECT)$' "$opus5_review_path"; then
  fail 'Opus 5 mapping review contains a rejecting decision'
fi
grep -Fxq 'scope=host-build,raw-preimage,first-boot' "$opus5_review_path" || {
  fail 'Opus 5 mapping review lacks the exact three-phase scope'
}

preimage_choice="$(file_value_exact "$authorization_file" preimage_choice)"
first_boot_choice="$(file_value_exact "$authorization_file" first_boot_choice)"
case "$preimage_choice" in A|B|C) ;; *) fail 'preimage_choice must be A, B, or C' ;; esac
case "$first_boot_choice" in allowed|disallowed) ;; *) fail 'first_boot_choice must be allowed or disallowed' ;; esac

if [[ "$preimage_choice" == B ]]; then
  mapped_rollback_sha256="$expected_recovery_sha256"
else
  mapped_rollback_sha256=not_applicable
fi
for mapped_line in \
  "mapped_human_quote_sha256=$human_quote_sha256" \
  "mapped_source_state_record_sha256=$source_state_record_sha256" \
  "mapped_baseline_carrier_manifest_sha256=$baseline_manifest_sha256" \
  "mapped_preimage_choice=$preimage_choice" \
  "mapped_first_boot_choice=$first_boot_choice" \
  "mapped_qualified_recovery_rollback_sha256=$mapped_rollback_sha256"; do
  grep -Fxq "$mapped_line" "$opus5_review_path" || {
    fail "Opus 5 mapping review lacks exact input mapping: $mapped_line"
  }
done

case "$preimage_choice" in
  A)
    require_exact_decision_line "$human_quote_path" preimage 'preimage_choice=A'
    reject_exact_decision_lines "$human_quote_path" preimage \
      'preimage_choice=B' 'preimage_choice=C'
    ;;
  B)
    require_exact_decision_line "$human_quote_path" preimage 'preimage_choice=B'
    reject_exact_decision_lines "$human_quote_path" preimage \
      'preimage_choice=A' 'preimage_choice=C'
    ;;
  C)
    require_exact_decision_line "$human_quote_path" preimage 'preimage_choice=C'
    reject_exact_decision_lines "$human_quote_path" preimage \
      'preimage_choice=A' 'preimage_choice=B'
    ;;
esac
if [[ "$first_boot_choice" == allowed ]]; then
  require_exact_decision_line "$human_quote_path" first-boot 'first_boot_choice=allowed'
  reject_exact_decision_lines "$human_quote_path" first-boot \
    'first_boot_choice=disallowed'
else
  require_exact_decision_line "$human_quote_path" first-boot 'first_boot_choice=disallowed'
  reject_exact_decision_lines "$human_quote_path" first-boot \
    'first_boot_choice=allowed'
fi

if [[ "$first_boot_choice" == allowed ]]; then
  file_expect "$authorization_file" frp_first_boot_mutation_authorized yes
else
  file_expect "$authorization_file" frp_first_boot_mutation_authorized no
fi

case "$preimage_choice" in
  A)
    file_expect "$authorization_file" rooted_recovery_route_authorized no
    file_expect "$authorization_file" recovery_a_write_authorized no
    file_expect "$authorization_file" raw_read_authorized no
    file_expect "$authorization_file" qualified_recovery_a_restore_authorized no
    file_expect "$authorization_file" recovery_requalification_authorized no
    file_expect "$authorization_file" no_preimage_risk_accepted yes
    file_expect "$authorization_file" qualified_recovery_rollback_path not_applicable
    file_expect "$authorization_file" qualified_recovery_rollback_sha256 not_applicable
    file_expect "$authorization_file" temporary_rooted_recovery_write_scope not_applicable
    ;;
  B)
    file_expect "$authorization_file" rooted_recovery_route_authorized yes
    file_expect "$authorization_file" recovery_a_write_authorized yes
    file_expect "$authorization_file" raw_read_authorized yes
    file_expect "$authorization_file" qualified_recovery_a_restore_authorized yes
    file_expect "$authorization_file" recovery_requalification_authorized yes
    file_expect "$authorization_file" no_preimage_risk_accepted no
    file_expect "$authorization_file" qualified_recovery_rollback_path "$expected_recovery_path"
    file_expect "$authorization_file" qualified_recovery_rollback_sha256 "$expected_recovery_sha256"
    file_expect "$authorization_file" temporary_rooted_recovery_write_scope recovery_a_only
    [[ -f "$expected_recovery_path" ]] || fail 'the exact M9.682 rollback image is missing'
    [[ "$(stat -c %s "$expected_recovery_path")" == "$expected_recovery_bytes" ]] || {
      drift_reject 'the exact M9.682 rollback image size changed'
    }
    [[ "$(sha256sum "$expected_recovery_path" | awk '{print $1}')" == "$expected_recovery_sha256" ]] || {
      drift_reject 'the exact M9.682 rollback image digest changed'
    }
    ;;
  C)
    file_expect "$authorization_file" rooted_recovery_route_authorized no
    file_expect "$authorization_file" recovery_a_write_authorized no
    file_expect "$authorization_file" raw_read_authorized no
    file_expect "$authorization_file" qualified_recovery_a_restore_authorized no
    file_expect "$authorization_file" recovery_requalification_authorized no
    file_expect "$authorization_file" no_preimage_risk_accepted no
    file_expect "$authorization_file" qualified_recovery_rollback_path not_applicable
    file_expect "$authorization_file" qualified_recovery_rollback_sha256 not_applicable
    file_expect "$authorization_file" temporary_rooted_recovery_write_scope not_applicable
    phase_reject 'preimage_choice C defers all FRP work'
    ;;
esac

validate_execution_record() {
  [[ -n "$execution_record" && -f "$execution_record" ]] || {
    phase_reject 'first-boot choice B requires --execution-record'
  }
  execution_record="$(realpath "$execution_record")"
  execution_sha256_before="$(sha256sum "$execution_record" | awk '{print $1}')"
  validate_known_keys "$execution_record" execution_keys
  file_expect "$execution_record" schema tb321fu_frp_execution_v1
  file_expect "$execution_record" serial "$expected_serial"
  file_expect "$execution_record" authorization_sha256 "$authorization_sha256_before"
  execution_timestamp="$(file_value_exact "$execution_record" execution_record_timestamp)"
  execution_age_seconds="$(validate_timestamp "$execution_timestamp" execution_record_timestamp)"
  execution_timestamp_epoch="$(date -d "$execution_timestamp" +%s)"
  execution_evidence_valid_from="$(file_value_exact "$execution_record" execution_evidence_valid_from)"
  validate_timestamp "$execution_evidence_valid_from" execution_evidence_valid_from >/dev/null
  execution_evidence_valid_from_epoch="$(date -d "$execution_evidence_valid_from" +%s)"
  execution_valid_until="$(file_value_exact "$execution_record" execution_valid_until)"
  validate_timestamp "$execution_valid_until" execution_valid_until yes >/dev/null
  execution_valid_until_epoch="$(date -d "$execution_valid_until" +%s)"
  (( execution_timestamp_epoch >= authorization_timestamp_epoch )) || {
    fail 'execution record predates the immutable authorization'
  }
  (( execution_age_seconds <= 21600 )) || fail 'execution record is older than six hours'
  (( execution_evidence_valid_from_epoch >= authorization_timestamp_epoch )) || {
    fail 'execution evidence begins before the immutable authorization'
  }
  (( execution_evidence_valid_from_epoch <= execution_timestamp_epoch )) || {
    fail 'execution evidence begins after the execution record timestamp'
  }
  (( execution_valid_until_epoch >= current_epoch )) || fail 'execution record has expired'
  (( execution_valid_until_epoch >= execution_timestamp_epoch )) || {
    fail 'execution_valid_until predates the execution record timestamp'
  }
  (( execution_valid_until_epoch - execution_evidence_valid_from_epoch <= 21600 )) || {
    fail 'execution evidence validity window exceeds six hours'
  }
  file_expect "$execution_record" raw_read_status pass
  file_expect "$execution_record" preimage_size_bytes 524288
  file_expect "$execution_record" two_reads_match yes
  file_expect "$execution_record" raw_frp_write_status none
  file_expect "$execution_record" frp_erase_or_zero_status none
  file_expect "$execution_record" rooted_recovery_write_scope recovery_a_only
  file_expect "$execution_record" rooted_recovery_installed_window_recorded yes
  file_expect "$execution_record" qualified_recovery_restored_sha256 "$expected_recovery_sha256"
  file_expect "$execution_record" temporary_rooted_recovery_removed yes
  file_expect "$execution_record" recovery_manual_adb_uid 2000
  file_expect "$execution_record" recovery_manual_adb_selinux Enforcing
  file_expect "$execution_record" recovery_sideload_shell_closed yes
  file_expect "$execution_record" recovery_cancel_menu_adb_absent yes
  file_expect "$execution_record" android_return_slot "$expected_slot"
  file_expect "$execution_record" android_return_build_type user
  file_expect "$execution_record" android_return_debuggable 0
  file_expect "$execution_record" android_return_selinux Enforcing
  file_expect "$execution_record" android_return_encrypted yes

  rooted_recovery_installed_from="$(file_value_exact "$execution_record" rooted_recovery_installed_from)"
  validate_timestamp "$rooted_recovery_installed_from" rooted_recovery_installed_from >/dev/null
  rooted_recovery_installed_from_epoch="$(date -d "$rooted_recovery_installed_from" +%s)"
  rooted_recovery_installed_until="$(file_value_exact "$execution_record" rooted_recovery_installed_until)"
  validate_timestamp "$rooted_recovery_installed_until" rooted_recovery_installed_until >/dev/null
  rooted_recovery_installed_until_epoch="$(date -d "$rooted_recovery_installed_until" +%s)"
  (( rooted_recovery_installed_from_epoch >= execution_evidence_valid_from_epoch )) || {
    fail 'rooted Recovery install begins before the execution evidence window'
  }
  (( rooted_recovery_installed_until_epoch > rooted_recovery_installed_from_epoch )) || {
    fail 'rooted Recovery installed window is empty or reversed'
  }
  (( rooted_recovery_installed_until_epoch <= execution_timestamp_epoch )) || {
    fail 'rooted Recovery install ends after the execution record timestamp'
  }
  (( rooted_recovery_installed_until_epoch <= execution_valid_until_epoch )) || {
    fail 'rooted Recovery install ends outside the execution validity window'
  }
  (( rooted_recovery_installed_until_epoch - rooted_recovery_installed_from_epoch <= 3600 )) || {
    fail 'rooted Recovery installed window exceeds one hour'
  }

  default_off_seconds="$(file_value_exact "$execution_record" recovery_default_off_seconds)"
  [[ "$default_off_seconds" =~ ^[0-9]+$ ]] || fail 'recovery_default_off_seconds must be numeric'
  (( default_off_seconds >= 45 )) || fail 'recovery_default_off_seconds must be at least 45'

  temporary_rooted_sha256="$(file_value_exact "$execution_record" temporary_rooted_recovery_sha256)"
  is_sha256 "$temporary_rooted_sha256" || fail 'temporary_rooted_recovery_sha256 must be lowercase SHA-256'
  [[ "$temporary_rooted_sha256" != "$expected_recovery_sha256" ]] || {
    fail 'temporary rooted Recovery digest must differ from the qualified rollback'
  }

  preimage_path="$(file_value_exact "$execution_record" preimage_artifact_path)"
  [[ "$preimage_path" == /* && -f "$preimage_path" ]] || {
    fail 'preimage_artifact_path must name an absolute regular file'
  }
  [[ "$(realpath "$preimage_path")" == "$preimage_path" ]] || {
    fail 'preimage_artifact_path must be canonical'
  }
  [[ "$preimage_path" != /mnt/ssd2/lineage-23-TB321FU/* ]] || {
    fail 'the raw preimage must remain outside the source workspace'
  }
  [[ "$(stat -c %s "$preimage_path")" == 524288 ]] || fail 'preimage artifact is not 524288 bytes'
  preimage_mode="$(stat -c %a "$preimage_path")"
  (( (8#$preimage_mode & 077) == 0 )) || fail 'preimage artifact permissions expose group/other bits'
  preimage_expected_sha256="$(file_value_exact "$execution_record" preimage_sha256)"
  is_sha256 "$preimage_expected_sha256" || fail 'preimage_sha256 must be lowercase SHA-256'
  preimage_sha256_before="$(sha256sum "$preimage_path" | awk '{print $1}')"
  [[ "$preimage_sha256_before" == "$preimage_expected_sha256" ]] || {
    drift_reject 'preimage artifact digest mismatch'
  }
}

case "$phase" in
  host-build)
    [[ -z "$execution_record" ]] || {
      phase_reject 'host-build does not accept --execution-record'
    }
    validate_current_source_baseline
    ;;
  raw-preimage)
    [[ "$preimage_choice" == B ]] || phase_reject 'raw-preimage requires preimage_choice B'
    [[ "$first_boot_choice" == allowed ]] || phase_reject 'raw-preimage requires first_boot_choice allowed'
    [[ -z "$execution_record" ]] || {
      phase_reject 'raw-preimage is a pre-action gate and does not accept --execution-record'
    }
    ;;
  first-boot)
    [[ "$first_boot_choice" == allowed ]] || phase_reject 'first-boot requires first_boot_choice allowed'
    if [[ "$preimage_choice" == A ]]; then
      [[ -z "$execution_record" ]] || {
        phase_reject 'first-boot choice A does not accept --execution-record'
      }
    else
      validate_execution_record
    fi
    validate_first_boot_source_delta
    ;;
esac

authorization_sha256_after="$(sha256sum "$authorization_file" | awk '{print $1}')"
[[ "$authorization_sha256_after" == "$authorization_sha256_before" ]] || {
  drift_reject 'authorization file changed during validation'
}
[[ "$(sha256sum "$human_quote_path" | awk '{print $1}')" == "$human_quote_sha256" ]] || {
  drift_reject 'human authorization quote changed during validation'
}
[[ "$(sha256sum "$opus5_review_path" | awk '{print $1}')" == "$opus5_review_sha256" ]] || {
  drift_reject 'Opus 5 mapping review changed during validation'
}
[[ "$(sha256sum "$source_state_record_path" | awk '{print $1}')" == "$source_state_record_sha256" ]] || {
  drift_reject 'source-state record changed during validation'
}
[[ "$(sha256sum "$baseline_manifest_path" | awk '{print $1}')" == "$baseline_manifest_sha256" ]] || {
  drift_reject 'baseline carrier manifest changed during validation'
}
if [[ "$preimage_choice" == B ]]; then
  [[ "$(sha256sum "$expected_recovery_path" | awk '{print $1}')" == "$expected_recovery_sha256" ]] || {
    drift_reject 'M9.682 rollback image changed during validation'
  }
fi
if [[ -n "${execution_sha256_before:-}" ]]; then
  [[ "$(sha256sum "$execution_record" | awk '{print $1}')" == "$execution_sha256_before" ]] || {
    drift_reject 'execution record changed during validation'
  }
  [[ "$(sha256sum "$preimage_path" | awk '{print $1}')" == "$preimage_sha256_before" ]] || {
    drift_reject 'preimage artifact changed during validation'
  }
  preimage_mode_after="$(stat -c %a "$preimage_path")"
  (( (8#$preimage_mode_after & 077) == 0 )) || {
    drift_reject 'preimage artifact permissions changed to expose group/other bits'
  }
fi
case "$phase" in
  host-build) validate_current_source_baseline ;;
  first-boot) validate_first_boot_source_delta ;;
esac

case "$phase" in
  host-build)
    remaining_gates='one_line_delta_host_validation_opus5_diff_and_manifest_review_separate_signed_carrier_gate'
    ;;
  raw-preimage)
    remaining_gates='serial_slot_runtime_preflight_rooted_recovery_build_manifest_write_read_restore_full_requalification'
    ;;
  first-boot)
    remaining_gates='separate_signed_carrier_manifest_gate_serial_slot_hash_prewrite_and_runtime_observation'
    ;;
esac

cat <<EOF
classification=frp_authorization_record_consistent_for_phase_$phase
phase=$phase
serial=$expected_serial
target_slot=$expected_slot
preimage_choice=$preimage_choice
first_boot_choice=$first_boot_choice
authorization_sha256=$authorization_sha256_before
authorization_age_seconds=$authorization_age_seconds
authorization_context_boot_id=$authorization_context_boot_id
source_state_record_sha256=$source_state_record_sha256
human_quote_sha256=$human_quote_sha256
human_quote_authenticity=not_verifiable_by_this_tool_integrity_and_content_only
opus5_mapping_review=APPROVE
opus5_mapping_review_sha256=$opus5_review_sha256
opus5_review_authenticity=not_verifiable_by_this_tool_scope_binding_only
baseline_carrier_manifest_sha256=$baseline_manifest_sha256
execution_record_sha256=${execution_sha256_before:-not_required}
preimage_sha256=${preimage_sha256_before:-not_required}
device_contact=none_gate_host_only
authority=human_record_only_tool_grants_nothing
remaining_gates=$remaining_gates
carrier_validation=not_performed_require_separate_signed_manifest_gate
clean_build=prohibited
raw_restore=prohibited
lifecycle=prohibited
EOF
