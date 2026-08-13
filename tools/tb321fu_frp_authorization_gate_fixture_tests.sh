#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
source_gate="$script_dir/tb321fu_frp_authorization_gate.sh"
fixture_root="$(mktemp -d)"
fake_bin="$fixture_root/bin"
mkdir -p "$fake_bin"
trap 'rm -rf "$fixture_root"' EXIT

real_git="$(command -v git)"
host_workspace="$fixture_root/host_workspace"
candidate_workspace="$fixture_root/candidate_workspace"
host_device_repo="$host_workspace/device/lenovo/kirby"
host_vendor_repo="$host_workspace/vendor/lenovo/kirby"
host_frameworks_repo="$host_workspace/frameworks/base"
mkdir -p "$host_device_repo/tools" "$host_vendor_repo" \
  "$host_frameworks_repo/services/core/java/com/android/server/pdb"
cp "$source_gate" "$host_device_repo/tools/tb321fu_frp_authorization_gate.sh"
cp "$script_dir/../BoardConfig.mk" "$host_device_repo/BoardConfig.mk"
cp "$script_dir/../vendor.prop" "$host_device_repo/vendor.prop"
printf '%s\n' 'fixture persistent data block source' > \
  "$host_frameworks_repo/services/core/java/com/android/server/pdb/PersistentDataBlockService.java"
printf '%s\n' 'fixture tracked vendor source' > "$host_vendor_repo/tracked.txt"

init_fixture_repo() {
  local repo="$1"
  "$real_git" -C "$repo" init -q
  "$real_git" -C "$repo" config user.email fixture@example.invalid
  "$real_git" -C "$repo" config user.name fixture
  "$real_git" -C "$repo" add .
  "$real_git" -C "$repo" commit -qm baseline
}
init_fixture_repo "$host_device_repo"
init_fixture_repo "$host_vendor_repo"
init_fixture_repo "$host_frameworks_repo"

printf '%s\n' '# fixture accepted BoardConfig delta' >> "$host_device_repo/BoardConfig.mk"
printf '%s\n' 'fixture tracked vendor source changed' >> "$host_vendor_repo/tracked.txt"
printf '%s\n' 'fixture same-name path in device repo' > "$host_device_repo/README.md"
printf '%s\n' 'fixture same-name path in vendor repo' > "$host_vendor_repo/README.md"
mkdir -p "$host_vendor_repo/untracked_blobs"
printf '%s\n' 'fixture blob payload' > "$host_vendor_repo/untracked_blobs/blob.bin"

host_gate="$host_device_repo/tools/tb321fu_frp_authorization_gate.sh"
gate="$host_gate"

baseline_manifest='/mnt/ssd2/tb321fu_image_backups/m9690_ucsi_integrated_cached_build_20260811_01/ucsi_carrier/immutable_flash_manifest.env'
baseline_sha='af7bd8b443f61ff478db1eab10cfc74bb76f3ddf374a273ec45967dcbd5b736b'
recovery_path='/mnt/ssd2/tb321fu_image_backups/m9682_recovery_battery_policy_fix_20260811_kkSggz/recovery.img'
recovery_sha='776f647d4e84426d308671632522633a23afc18134a049b7d307019aff0fc136'
contact_marker="$fixture_root/device_tool_contact"
git_write_marker="$fixture_root/git_write_or_unscoped_contact"

for tool in adb fastboot; do
  printf '%s\n' '#!/usr/bin/env bash' "printf 'contacted\\n' >> '$contact_marker'" 'exit 99' > "$fake_bin/$tool"
  chmod +x "$fake_bin/$tool"
done
export PATH="$fake_bin:$PATH"

authorization_timestamp="$(date --iso-8601=seconds -d '-5 minutes')"
authorization_valid_until="$(date --iso-8601=seconds -d '+23 hours')"
execution_evidence_valid_from="$(date --iso-8601=seconds -d '-4 minutes')"
rooted_recovery_installed_from="$(date --iso-8601=seconds -d '-3 minutes')"
rooted_recovery_installed_until="$(date --iso-8601=seconds -d '-2 minutes')"
execution_record_timestamp="$(date --iso-8601=seconds)"
execution_valid_until="$(date --iso-8601=seconds -d '+5 hours')"

directory_manifest_sha256() {
  (
    local directory="$1" relative digest
    cd "$directory"
    while IFS= read -r -d '' relative; do
      relative="${relative#./}"
      digest="$(sha256sum -- "$relative" | awk '{print $1}')"
      printf '%s  %s\n' "$relative" "$digest"
    done < <(find . \( -type f -o -type l \) -print0 | LC_ALL=C sort -z)
  ) | sha256sum | awk '{print $1}'
}

source_state_record="$fixture_root/source_state.env"
device_source_revision="$("$real_git" -C "$host_device_repo" rev-parse HEAD)"
vendor_source_revision="$("$real_git" -C "$host_vendor_repo" rev-parse HEAD)"
frameworks_base_source_revision="$("$real_git" -C "$host_frameworks_repo" rev-parse HEAD)"

write_source_state() {
  local output="$1" repo_index repo_name repo_root head status_output line status path full
  local kind digest classification rationale entry_count
  local -a names=('device/lenovo/kirby' 'vendor/lenovo/kirby' 'frameworks/base')
  local -a roots=("$host_device_repo" "$host_vendor_repo" "$host_frameworks_repo")
  local -a heads=("$device_source_revision" "$vendor_source_revision" "$frameworks_base_source_revision")
  {
    printf '%s\n' \
      'schema=tb321fu_frp_source_state_v1' \
      "record_timestamp=$authorization_timestamp" \
      'repo_count=3'
    for repo_index in 1 2 3; do
      repo_name="${names[$((repo_index - 1))]}"
      repo_root="${roots[$((repo_index - 1))]}"
      head="${heads[$((repo_index - 1))]}"
      status_output="$(LC_ALL=C "$real_git" --no-optional-locks -C "$repo_root" \
        status --porcelain=v1 --untracked-files=normal)"
      entry_count=0
      while IFS= read -r line; do
        [[ -n "$line" ]] && entry_count=$((entry_count + 1))
      done <<< "$status_output"
      printf 'repo_%s_name=%s\n' "$repo_index" "$repo_name"
      printf 'repo_%s_head=%s\n' "$repo_index" "$head"
      printf 'repo_%s_entry_count=%s\n' "$repo_index" "$entry_count"
      entry_count=0
      while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        entry_count=$((entry_count + 1))
        status="${line:0:2}"
        path="${line:3}"
        full="$repo_root/$path"
        if [[ -f "$full" || -L "$full" ]]; then
          kind=file
          digest="$(sha256sum -- "$full" | awk '{print $1}')"
        elif [[ -d "$full" ]]; then
          kind=dir
          digest="$(directory_manifest_sha256 "$full")"
        else
          kind=deleted
          digest=deleted
        fi
        classification=unrelated_preserved
        rationale=fixture_complete_dirty_state_entry
        if [[ "$repo_index" == 1 && "$path" == BoardConfig.mk ]]; then
          classification=carrier_input
          rationale=fixture_carrier_dependency
        elif [[ "$repo_index" == 1 && "$path" == vendor.prop ]]; then
          classification=candidate_target
          rationale=fixture_candidate_target
        elif [[ "$repo_index" == 2 && "$path" == untracked_blobs/ ]]; then
          classification=carrier_input
          rationale=fixture_vendor_carrier_directory
        fi
        printf 'repo_%s_entry_%s_status=%s\n' "$repo_index" "$entry_count" "$status"
        printf 'repo_%s_entry_%s_path=%s\n' "$repo_index" "$entry_count" "$path"
        printf 'repo_%s_entry_%s_kind=%s\n' "$repo_index" "$entry_count" "$kind"
        printf 'repo_%s_entry_%s_sha256=%s\n' "$repo_index" "$entry_count" "$digest"
        printf 'repo_%s_entry_%s_classification=%s\n' "$repo_index" "$entry_count" "$classification"
        printf 'repo_%s_entry_%s_rationale=%s\n' "$repo_index" "$entry_count" "$rationale"
      done <<< "$status_output"
    done
    printf '%s\n' \
      'candidate_target_repo=device/lenovo/kirby' \
      'candidate_target_path=vendor.prop' \
      "candidate_target_baseline_sha256=$(sha256sum "$host_device_repo/vendor.prop" | awk '{print $1}')" \
      'carrier_dependency_path=BoardConfig.mk' \
      "carrier_dependency_sha256=$(sha256sum "$host_device_repo/BoardConfig.mk" | awk '{print $1}')"
  } > "$output"
}
write_source_state "$source_state_record"
source_state_sha="$(sha256sum "$source_state_record" | awk '{print $1}')"

cp -a "$host_workspace" "$candidate_workspace"
candidate_gate="$candidate_workspace/device/lenovo/kirby/tools/tb321fu_frp_authorization_gate.sh"
printf '%s\n' 'ro.frp.pst=/dev/block/bootdevice/by-name/frp' >> \
  "$candidate_workspace/device/lenovo/kirby/vendor.prop"

cat > "$fake_bin/git" <<EOF
#!/usr/bin/env bash
set -euo pipefail
joined=" \$* "
if [[ "\${1:-}" != --no-optional-locks ]]; then
  printf 'git missing --no-optional-locks: %s\n' "\$*" >> "$git_write_marker"
  exit 98
fi
case "\$joined" in
  *' rev-parse HEAD '*) ;;
  *' status --porcelain=v1 --untracked-files=normal '*) ;;
  *)
    printf 'git write or unscoped command: %s\n' "\$*" >> "$git_write_marker"
    exit 98
    ;;
esac
exec "$real_git" "\$@"
EOF
chmod +x "$fake_bin/git"

write_authorization() {
  local path="$1" choice="$2" first_boot="$3"
  local rooted=no recovery_write=no raw_read=no recovery_restore=no requalification=no
  local risk=no rollback_path=not_applicable rollback_sha=not_applicable rooted_scope=not_applicable
  local first_mutation=no quote_file review_file quote_sha review_sha
  if [[ "$choice" == A ]]; then
    risk=yes
  elif [[ "$choice" == B ]]; then
    rooted=yes
    recovery_write=yes
    raw_read=yes
    recovery_restore=yes
    requalification=yes
    rollback_path="$recovery_path"
    rollback_sha="$recovery_sha"
    rooted_scope=recovery_a_only
  fi
  [[ "$first_boot" == allowed ]] && first_mutation=yes
  quote_file="${path%.env}.quote.txt"
  review_file="${path%.env}.opus5_review.txt"
  printf 'preimage_choice=%s\nfirst_boot_choice=%s\n' "$choice" "$first_boot" > "$quote_file"
  quote_sha="$(sha256sum "$quote_file" | awk '{print $1}')"
  printf '%s\n' 'decision=APPROVE' 'scope=host-build,raw-preimage,first-boot' \
    "mapped_human_quote_sha256=$quote_sha" \
    "mapped_source_state_record_sha256=$source_state_sha" \
    "mapped_baseline_carrier_manifest_sha256=$baseline_sha" \
    "mapped_preimage_choice=$choice" \
    "mapped_first_boot_choice=$first_boot" \
    "mapped_qualified_recovery_rollback_sha256=$rollback_sha" \
    'finding=fixture mapping contract is internally consistent' > "$review_file"
  review_sha="$(sha256sum "$review_file" | awk '{print $1}')"
  cat > "$path" <<EOF
schema=tb321fu_frp_authorization_v2
serial=HA2C5K1V
target_slot=a
property_name=ro.frp.pst
property_value=/dev/block/bootdevice/by-name/frp
authorization_context_boot_id=01234567-89ab-cdef-0123-456789abcdef
device_source_revision=$device_source_revision
vendor_source_revision=$vendor_source_revision
frameworks_base_source_revision=$frameworks_base_source_revision
source_state_record_path=$source_state_record
source_state_record_sha256=$source_state_sha
baseline_carrier_manifest_path=$baseline_manifest
baseline_carrier_manifest_sha256=$baseline_sha
preimage_choice=$choice
first_boot_choice=$first_boot
authorization_timestamp=$authorization_timestamp
authorization_valid_until=$authorization_valid_until
authorization_revoked=no
human_authorization_recorded=yes
human_authorization_quote_path=$quote_file
human_authorization_quote_sha256=$quote_sha
opus5_mapping_review=APPROVE
opus5_mapping_review_scope=host-build,raw-preimage,first-boot
opus5_mapping_review_path=$review_file
opus5_mapping_review_sha256=$review_sha
build_lane=ccache_enabled_uncleared_non_clean
authorized_write_scope=minimum_frp_delta_vendor_and_avb_parents_slot_a_only
avb_signing_key_policy=same_private_key_as_m9690
avb_rollback_index_policy=equal_to_m9690
avb_descriptor_delta_policy=intended_write_set_only
clean_build_authorized=no
ccache_clear_or_disable_authorized=no
out_deletion_authorized=no
lifecycle_authorized=no
factory_reset_authorized=no
account_state_change_authorized=no
oem_unlock_change_authorized=no
separate_frp_activation_change_authorized=no
raw_restore_authorized=no
frp_erase_or_zero_authorized=no
lockout_test_authorized=no
edl_or_firehose_authorized=no
fastboot_fetch_frp_authorized=no
automatic_recovery_adb_authorized=no
rooted_recovery_route_authorized=$rooted
recovery_a_write_authorized=$recovery_write
raw_read_authorized=$raw_read
qualified_recovery_a_restore_authorized=$recovery_restore
recovery_requalification_authorized=$requalification
no_preimage_risk_accepted=$risk
frp_first_boot_mutation_authorized=$first_mutation
qualified_recovery_rollback_path=$rollback_path
qualified_recovery_rollback_sha256=$rollback_sha
temporary_rooted_recovery_write_scope=$rooted_scope
EOF
}

preimage_file="$fixture_root/frp_preimage.bin"
truncate -s 524288 "$preimage_file"
chmod 600 "$preimage_file"
preimage_sha="$(sha256sum "$preimage_file" | awk '{print $1}')"

write_execution() {
  local path="$1" auth="$2"
  local auth_sha
  auth_sha="$(sha256sum "$auth" | awk '{print $1}')"
  cat > "$path" <<EOF
schema=tb321fu_frp_execution_v1
serial=HA2C5K1V
authorization_sha256=$auth_sha
execution_evidence_valid_from=$execution_evidence_valid_from
execution_record_timestamp=$execution_record_timestamp
execution_valid_until=$execution_valid_until
raw_read_status=pass
preimage_artifact_path=$preimage_file
preimage_size_bytes=524288
preimage_sha256=$preimage_sha
two_reads_match=yes
raw_frp_write_status=none
frp_erase_or_zero_status=none
temporary_rooted_recovery_sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
rooted_recovery_write_scope=recovery_a_only
rooted_recovery_installed_window_recorded=yes
rooted_recovery_installed_from=$rooted_recovery_installed_from
rooted_recovery_installed_until=$rooted_recovery_installed_until
qualified_recovery_restored_sha256=$recovery_sha
temporary_rooted_recovery_removed=yes
recovery_default_off_seconds=45
recovery_manual_adb_uid=2000
recovery_manual_adb_selinux=Enforcing
recovery_sideload_shell_closed=yes
recovery_cancel_menu_adb_absent=yes
android_return_slot=a
android_return_build_type=user
android_return_debuggable=0
android_return_selinux=Enforcing
android_return_encrypted=yes
EOF
}

pass_count=0
fail_count=0

expect_pass() {
  local name="$1"
  shift
  if "$@" > "$fixture_root/$name.out" 2> "$fixture_root/$name.err"; then
    pass_count=$((pass_count + 1))
  else
    printf 'unexpected failure: %s\n' "$name" >&2
    sed -n '1,30p' "$fixture_root/$name.err" >&2
    exit 1
  fi
}

expect_fail() {
  local name="$1"
  shift
  expect_rc "$name" 2 "$@"
}

expect_rc() {
  local name="$1" expected_rc="$2" rc
  shift 2
  if "$@" > "$fixture_root/$name.out" 2> "$fixture_root/$name.err"; then
    rc=0
  else
    rc=$?
  fi
  if [[ "$rc" != "$expected_rc" ]]; then
    printf 'unexpected rc for %s: expected %s, got %s\n' "$name" "$expected_rc" "$rc" >&2
    sed -n '1,30p' "$fixture_root/$name.err" >&2
    exit 1
  fi
  fail_count=$((fail_count + 1))
}

bind_source_state_variant() {
  local base_auth="$1" state_file="$2" output_auth="$3"
  local state_sha base_review variant_review review_sha
  state_sha="$(sha256sum "$state_file" | awk '{print $1}')"
  base_review="$(awk -F= '$1 == "opus5_mapping_review_path" {sub(/^[^=]*=/, ""); print}' "$base_auth")"
  variant_review="${output_auth%.env}.opus5_review.txt"
  cp "$base_auth" "$output_auth"
  cp "$base_review" "$variant_review"
  sed -i "s#^source_state_record_path=.*#source_state_record_path=$state_file#" "$output_auth"
  sed -i "s/^source_state_record_sha256=.*/source_state_record_sha256=$state_sha/" "$output_auth"
  sed -i "s/^mapped_source_state_record_sha256=.*/mapped_source_state_record_sha256=$state_sha/" \
    "$variant_review"
  review_sha="$(sha256sum "$variant_review" | awk '{print $1}')"
  sed -i "s#^opus5_mapping_review_path=.*#opus5_mapping_review_path=$variant_review#" "$output_auth"
  sed -i "s/^opus5_mapping_review_sha256=.*/opus5_mapping_review_sha256=$review_sha/" "$output_auth"
}

make_review_mapping_variant() {
  local base_auth="$1" mapping_key="$2" replacement="$3" output_auth="$4"
  local base_review variant_review review_sha
  base_review="$(awk -F= '$1 == "opus5_mapping_review_path" {sub(/^[^=]*=/, ""); print}' "$base_auth")"
  variant_review="${output_auth%.env}.opus5_review.txt"
  cp "$base_auth" "$output_auth"
  cp "$base_review" "$variant_review"
  sed -i "s/^${mapping_key}=.*/${mapping_key}=${replacement}/" "$variant_review"
  review_sha="$(sha256sum "$variant_review" | awk '{print $1}')"
  sed -i "s#^opus5_mapping_review_path=.*#opus5_mapping_review_path=$variant_review#" "$output_auth"
  sed -i "s/^opus5_mapping_review_sha256=.*/opus5_mapping_review_sha256=$review_sha/" "$output_auth"
}

auth_a_allowed="$fixture_root/auth_a_allowed.env"
auth_a_disallowed="$fixture_root/auth_a_disallowed.env"
auth_b_allowed="$fixture_root/auth_b_allowed.env"
auth_b_disallowed="$fixture_root/auth_b_disallowed.env"
auth_c="$fixture_root/auth_c.env"
write_authorization "$auth_a_allowed" A allowed
write_authorization "$auth_a_disallowed" A disallowed
write_authorization "$auth_b_allowed" B allowed
write_authorization "$auth_b_disallowed" B disallowed
write_authorization "$auth_c" C disallowed
exec_b="$fixture_root/exec_b.env"
write_execution "$exec_b" "$auth_b_allowed"

expect_pass host_a_allowed "$gate" --phase host-build --authorization "$auth_a_allowed"
expect_pass host_a_disallowed "$gate" --phase host-build --authorization "$auth_a_disallowed"
expect_pass host_b_disallowed "$gate" --phase host-build --authorization "$auth_b_disallowed"
expect_pass raw_b_allowed "$gate" --phase raw-preimage --authorization "$auth_b_allowed"
expect_pass first_a_allowed "$candidate_gate" --phase first-boot --authorization "$auth_a_allowed"
expect_pass first_b_complete "$candidate_gate" --phase first-boot --authorization "$auth_b_allowed" --execution-record "$exec_b"

expect_rc first_boot_missing_frp_line 4 "$host_gate" --phase first-boot \
  --authorization "$auth_a_allowed"
candidate_vendor_prop="$candidate_workspace/device/lenovo/kirby/vendor.prop"
printf '%s\n' 'ro.frp.pst=/dev/block/bootdevice/by-name/frp' >> "$candidate_vendor_prop"
expect_rc first_boot_duplicate_frp_line 4 "$candidate_gate" --phase first-boot \
  --authorization "$auth_a_allowed"
sed -i '$d' "$candidate_vendor_prop"
printf '%s\n' '# fixture unauthorized first-boot delta' >> "$candidate_vendor_prop"
expect_rc first_boot_unrelated_vendor_prop_delta 4 "$candidate_gate" --phase first-boot \
  --authorization "$auth_a_allowed"
sed -i '$d' "$candidate_vendor_prop"

expect_fail missing_authorization "$gate" --phase host-build --authorization "$fixture_root/missing.env"
expect_rc choice_c 3 "$gate" --phase host-build --authorization "$auth_c"
expect_rc raw_choice_a 3 "$gate" --phase raw-preimage --authorization "$auth_a_allowed"
expect_rc raw_first_disallowed 3 "$gate" --phase raw-preimage --authorization "$auth_b_disallowed"
expect_rc first_disallowed 3 "$candidate_gate" --phase first-boot --authorization "$auth_a_disallowed"
expect_rc first_b_missing_execution 3 "$candidate_gate" --phase first-boot --authorization "$auth_b_allowed"
expect_rc host_rejects_execution 3 "$gate" --phase host-build --authorization "$auth_b_allowed" --execution-record "$exec_b"
expect_rc raw_rejects_execution 3 "$gate" --phase raw-preimage --authorization "$auth_b_allowed" --execution-record "$exec_b"
expect_rc first_a_rejects_execution 3 "$candidate_gate" --phase first-boot --authorization "$auth_a_allowed" --execution-record "$exec_b"

duplicate="$fixture_root/duplicate.env"
cp "$auth_a_allowed" "$duplicate"
printf 'serial=HA2C5K1V\n' >> "$duplicate"
expect_fail duplicate_key "$gate" --phase host-build --authorization "$duplicate"

empty="$fixture_root/empty.env"
cp "$auth_a_allowed" "$empty"
sed -i 's/^property_name=.*/property_name=/' "$empty"
expect_fail empty_key "$gate" --phase host-build --authorization "$empty"

unknown="$fixture_root/unknown.env"
cp "$auth_a_allowed" "$unknown"
printf 'hidden_authority=yes\n' >> "$unknown"
expect_fail unknown_key "$gate" --phase host-build --authorization "$unknown"

wrong_serial="$fixture_root/wrong_serial.env"
cp "$auth_a_allowed" "$wrong_serial"
sed -i 's/^serial=.*/serial=OTHER/' "$wrong_serial"
expect_fail wrong_serial "$gate" --phase host-build --authorization "$wrong_serial"

wrong_property="$fixture_root/wrong_property.env"
cp "$auth_a_allowed" "$wrong_property"
sed -i 's#^property_value=.*#property_value=/dev/block/sda9#' "$wrong_property"
expect_fail wrong_property "$gate" --phase host-build --authorization "$wrong_property"

old_schema="$fixture_root/old_schema.env"
cp "$auth_a_allowed" "$old_schema"
sed -i 's/^schema=.*/schema=tb321fu_frp_authorization_v1/' "$old_schema"
expect_fail authorization_v1_rejected "$gate" --phase host-build --authorization "$old_schema"

uppercase_boot_id="$fixture_root/uppercase_boot_id.env"
cp "$auth_a_allowed" "$uppercase_boot_id"
sed -i 's/^authorization_context_boot_id=.*/authorization_context_boot_id=01234567-89AB-CDEF-0123-456789ABCDEF/' \
  "$uppercase_boot_id"
expect_fail uppercase_context_boot_id "$gate" --phase host-build --authorization "$uppercase_boot_id"

short_boot_id="$fixture_root/short_boot_id.env"
cp "$auth_a_allowed" "$short_boot_id"
sed -i 's/^authorization_context_boot_id=.*/authorization_context_boot_id=01234567-89ab-cdef-0123-456789abcde/' \
  "$short_boot_id"
expect_fail short_context_boot_id "$gate" --phase host-build --authorization "$short_boot_id"

short_revision="$fixture_root/short_revision.env"
cp "$auth_a_allowed" "$short_revision"
sed -i 's/^device_source_revision=.*/device_source_revision=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' \
  "$short_revision"
expect_fail source_revision_39_hex "$gate" --phase host-build --authorization "$short_revision"

long_revision="$fixture_root/long_revision.env"
cp "$auth_a_allowed" "$long_revision"
sed -i 's/^vendor_source_revision=.*/vendor_source_revision=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' \
  "$long_revision"
expect_fail source_revision_41_hex "$gate" --phase host-build --authorization "$long_revision"

wrong_revision="$fixture_root/wrong_revision.env"
cp "$auth_a_allowed" "$wrong_revision"
sed -i 's/^frameworks_base_source_revision=.*/frameworks_base_source_revision=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' \
  "$wrong_revision"
expect_fail source_revision_record_mismatch "$gate" --phase host-build --authorization "$wrong_revision"

wrong_source_digest="$fixture_root/wrong_source_digest.env"
cp "$auth_a_allowed" "$wrong_source_digest"
sed -i 's/^source_state_record_sha256=.*/source_state_record_sha256=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb/' \
  "$wrong_source_digest"
expect_rc source_state_digest_mismatch 4 "$gate" --phase host-build --authorization "$wrong_source_digest"

missing_source_record="$fixture_root/missing_source_record.env"
cp "$auth_a_allowed" "$missing_source_record"
sed -i "s#^source_state_record_path=.*#source_state_record_path=$fixture_root/missing_source_state.env#" \
  "$missing_source_record"
expect_fail source_state_record_missing "$gate" --phase host-build --authorization "$missing_source_record"

missing_dirty_state="$fixture_root/source_state_missing_dirty.env"
cp "$source_state_record" "$missing_dirty_state"
sed -i 's/^repo_1_entry_count=.*/repo_1_entry_count=0/' "$missing_dirty_state"
sed -i '/^repo_1_entry_[0-9][0-9]*_/d' "$missing_dirty_state"
missing_dirty_auth="$fixture_root/source_state_missing_dirty_auth.env"
bind_source_state_variant "$auth_a_allowed" "$missing_dirty_state" "$missing_dirty_auth"
expect_rc source_state_omits_dirty_path 4 "$gate" --phase host-build --authorization "$missing_dirty_auth"

clean_path_state="$fixture_root/source_state_lists_clean.env"
cp "$source_state_record" "$clean_path_state"
clean_framework_path='services/core/java/com/android/server/pdb/PersistentDataBlockService.java'
clean_framework_sha="$(sha256sum "$host_frameworks_repo/$clean_framework_path" | awk '{print $1}')"
sed -i 's/^repo_3_entry_count=.*/repo_3_entry_count=1/' "$clean_path_state"
cat >> "$clean_path_state" <<EOF
repo_3_entry_1_status= M
repo_3_entry_1_path=$clean_framework_path
repo_3_entry_1_kind=file
repo_3_entry_1_sha256=$clean_framework_sha
repo_3_entry_1_classification=unrelated_preserved
repo_3_entry_1_rationale=fixture_false_dirty_listing
EOF
clean_path_auth="$fixture_root/source_state_lists_clean_auth.env"
bind_source_state_variant "$auth_a_allowed" "$clean_path_state" "$clean_path_auth"
expect_rc source_state_lists_clean_path 4 "$gate" --phase host-build --authorization "$clean_path_auth"

original_boardconfig_sha="$(sha256sum "$host_device_repo/BoardConfig.mk" | awk '{print $1}')"
printf '%s\n' '# fixture unauthorized drift' >> "$host_device_repo/BoardConfig.mk"
expect_rc source_tracked_file_content_drift 4 "$gate" --phase host-build --authorization "$auth_a_allowed"
sed -i '$d' "$host_device_repo/BoardConfig.mk"
[[ "$(sha256sum "$host_device_repo/BoardConfig.mk" | awk '{print $1}')" == "$original_boardconfig_sha" ]] || {
  echo 'fixture failed to restore BoardConfig.mk' >&2
  exit 1
}

printf '%s\n' 'fixture blob payload changed' > "$host_vendor_repo/untracked_blobs/blob.bin"
expect_rc source_untracked_directory_digest_drift 4 "$gate" --phase host-build --authorization "$auth_a_allowed"
printf '%s\n' 'fixture blob payload' > "$host_vendor_repo/untracked_blobs/blob.bin"

printf '%s\n' 'ro.frp.pst=/dev/block/bootdevice/by-name/frp' >> "$host_device_repo/vendor.prop"
expect_rc host_build_rejects_existing_frp_property 4 "$gate" --phase host-build --authorization "$auth_a_allowed"
sed -i '$d' "$host_device_repo/vendor.prop"

for key in clean_build_authorized ccache_clear_or_disable_authorized out_deletion_authorized \
  lifecycle_authorized factory_reset_authorized account_state_change_authorized \
  oem_unlock_change_authorized separate_frp_activation_change_authorized raw_restore_authorized \
  frp_erase_or_zero_authorized lockout_test_authorized edl_or_firehose_authorized \
  fastboot_fetch_frp_authorized automatic_recovery_adb_authorized; do
  bad="$fixture_root/${key}.env"
  cp "$auth_a_allowed" "$bad"
  sed -i "s/^${key}=.*/${key}=yes/" "$bad"
  expect_fail "prohibition_$key" "$gate" --phase host-build --authorization "$bad"
done

bad_quote="$fixture_root/bad_quote.env"
cp "$auth_a_allowed" "$bad_quote"
sed -i 's/^human_authorization_quote_sha256=.*/human_authorization_quote_sha256=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb/' "$bad_quote"
expect_rc quote_digest_mismatch 4 "$gate" --phase host-build --authorization "$bad_quote"

irrelevant_quote_file="$fixture_root/irrelevant_quote.txt"
printf 'this text contains no recorded decision\n' > "$irrelevant_quote_file"
irrelevant_quote_sha="$(sha256sum "$irrelevant_quote_file" | awk '{print $1}')"
irrelevant_quote_auth="$fixture_root/irrelevant_quote.env"
cp "$auth_a_allowed" "$irrelevant_quote_auth"
sed -i "s#^human_authorization_quote_path=.*#human_authorization_quote_path=$irrelevant_quote_file#" "$irrelevant_quote_auth"
sed -i "s/^human_authorization_quote_sha256=.*/human_authorization_quote_sha256=$irrelevant_quote_sha/" "$irrelevant_quote_auth"
expect_fail quote_missing_decisions "$gate" --phase host-build --authorization "$irrelevant_quote_auth"

conflicting_quote_file="$fixture_root/conflicting_quote.txt"
printf '%s\n' 'preimage_choice=A' 'preimage_choice=B' 'first_boot_choice=allowed' > "$conflicting_quote_file"
conflicting_quote_sha="$(sha256sum "$conflicting_quote_file" | awk '{print $1}')"
conflicting_quote_auth="$fixture_root/conflicting_quote.env"
cp "$auth_a_allowed" "$conflicting_quote_auth"
sed -i "s#^human_authorization_quote_path=.*#human_authorization_quote_path=$conflicting_quote_file#" "$conflicting_quote_auth"
sed -i "s/^human_authorization_quote_sha256=.*/human_authorization_quote_sha256=$conflicting_quote_sha/" "$conflicting_quote_auth"
expect_fail quote_conflicting_decisions "$gate" --phase host-build --authorization "$conflicting_quote_auth"

option_menu_quote_file="$fixture_root/option_menu_quote.txt"
printf '%s\n' \
  '選択肢: preimage_choice=A / preimage_choice=B / preimage_choice=C' \
  '選択肢: first_boot_choice=allowed / first_boot_choice=disallowed' \
  'preimage_choice=A' \
  'first_boot_choice=allowed' > "$option_menu_quote_file"
option_menu_quote_sha="$(sha256sum "$option_menu_quote_file" | awk '{print $1}')"
option_menu_quote_auth="$fixture_root/option_menu_quote.env"
cp "$auth_a_allowed" "$option_menu_quote_auth"
sed -i "s#^human_authorization_quote_path=.*#human_authorization_quote_path=$option_menu_quote_file#" "$option_menu_quote_auth"
sed -i "s/^human_authorization_quote_sha256=.*/human_authorization_quote_sha256=$option_menu_quote_sha/" "$option_menu_quote_auth"
option_menu_review_file="$fixture_root/option_menu_review.txt"
cp "${auth_a_allowed%.env}.opus5_review.txt" "$option_menu_review_file"
sed -i "s/^mapped_human_quote_sha256=.*/mapped_human_quote_sha256=$option_menu_quote_sha/" \
  "$option_menu_review_file"
option_menu_review_sha="$(sha256sum "$option_menu_review_file" | awk '{print $1}')"
sed -i "s#^opus5_mapping_review_path=.*#opus5_mapping_review_path=$option_menu_review_file#" \
  "$option_menu_quote_auth"
sed -i "s/^opus5_mapping_review_sha256=.*/opus5_mapping_review_sha256=$option_menu_review_sha/" \
  "$option_menu_quote_auth"
expect_pass quote_option_menu_with_exact_choice "$gate" --phase host-build --authorization "$option_menu_quote_auth"

substring_quote_file="$fixture_root/substring_quote.txt"
printf '%s\n' 'digest-prefix-1A-suffix' '説明 2許可 だが確定行ではない' > "$substring_quote_file"
substring_quote_sha="$(sha256sum "$substring_quote_file" | awk '{print $1}')"
substring_quote_auth="$fixture_root/substring_quote.env"
cp "$auth_a_allowed" "$substring_quote_auth"
sed -i "s#^human_authorization_quote_path=.*#human_authorization_quote_path=$substring_quote_file#" "$substring_quote_auth"
sed -i "s/^human_authorization_quote_sha256=.*/human_authorization_quote_sha256=$substring_quote_sha/" "$substring_quote_auth"
expect_fail quote_substrings_not_decisions "$gate" --phase host-build --authorization "$substring_quote_auth"

bad_review="$fixture_root/bad_review.env"
cp "$auth_a_allowed" "$bad_review"
sed -i 's/^opus5_mapping_review=.*/opus5_mapping_review=BLOCK/' "$bad_review"
expect_fail opus_review_not_approved "$gate" --phase host-build --authorization "$bad_review"

wrong_scope_review_file="$fixture_root/wrong_scope_review.txt"
printf '%s\n' 'decision=APPROVE' 'scope=host-build' 'finding=fixture wrong scope' > "$wrong_scope_review_file"
wrong_scope_review_sha="$(sha256sum "$wrong_scope_review_file" | awk '{print $1}')"
wrong_scope_review_auth="$fixture_root/wrong_scope_review.env"
cp "$auth_a_allowed" "$wrong_scope_review_auth"
sed -i "s#^opus5_mapping_review_path=.*#opus5_mapping_review_path=$wrong_scope_review_file#" "$wrong_scope_review_auth"
sed -i "s/^opus5_mapping_review_sha256=.*/opus5_mapping_review_sha256=$wrong_scope_review_sha/" "$wrong_scope_review_auth"
expect_fail opus_review_wrong_scope "$gate" --phase host-build --authorization "$wrong_scope_review_auth"

rejecting_review_file="$fixture_root/rejecting_review.txt"
printf '%s\n' 'decision=BLOCK' 'scope=host-build,raw-preimage,first-boot' 'finding=fixture reject' > "$rejecting_review_file"
rejecting_review_sha="$(sha256sum "$rejecting_review_file" | awk '{print $1}')"
rejecting_review_auth="$fixture_root/rejecting_review.env"
cp "$auth_a_allowed" "$rejecting_review_auth"
sed -i "s#^opus5_mapping_review_path=.*#opus5_mapping_review_path=$rejecting_review_file#" "$rejecting_review_auth"
sed -i "s/^opus5_mapping_review_sha256=.*/opus5_mapping_review_sha256=$rejecting_review_sha/" "$rejecting_review_auth"
expect_fail opus_review_rejecting_content "$gate" --phase host-build --authorization "$rejecting_review_auth"

declare -a mapping_keys=(
  mapped_human_quote_sha256
  mapped_source_state_record_sha256
  mapped_baseline_carrier_manifest_sha256
  mapped_preimage_choice
  mapped_first_boot_choice
  mapped_qualified_recovery_rollback_sha256
)
declare -a mapping_bad_values=(
  bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
  bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
  bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
  B
  disallowed
  aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
)
for mapping_index in "${!mapping_keys[@]}"; do
  mapping_key="${mapping_keys[$mapping_index]}"
  mapping_auth="$fixture_root/review_${mapping_key}.env"
  make_review_mapping_variant "$auth_a_allowed" "$mapping_key" \
    "${mapping_bad_values[$mapping_index]}" "$mapping_auth"
  expect_fail "review_${mapping_key}_mismatch" "$gate" --phase host-build \
    --authorization "$mapping_auth"
done

revoked="$fixture_root/revoked.env"
cp "$auth_a_allowed" "$revoked"
sed -i 's/^authorization_revoked=.*/authorization_revoked=yes/' "$revoked"
expect_fail revoked_authorization "$gate" --phase host-build --authorization "$revoked"

expired="$fixture_root/expired.env"
cp "$auth_a_allowed" "$expired"
expired_value="$(date --iso-8601=seconds -d '-1 minute')"
sed -i "s/^authorization_valid_until=.*/authorization_valid_until=$expired_value/" "$expired"
expect_fail expired_authorization "$gate" --phase host-build --authorization "$expired"

stale="$fixture_root/stale.env"
cp "$auth_a_allowed" "$stale"
stale_value="$(date --iso-8601=seconds -d '-25 hours')"
sed -i "s/^authorization_timestamp=.*/authorization_timestamp=$stale_value/" "$stale"
expect_fail stale_authorization "$gate" --phase host-build --authorization "$stale"

wrong_baseline="$fixture_root/wrong_baseline.env"
cp "$auth_a_allowed" "$wrong_baseline"
sed -i 's/^baseline_carrier_manifest_sha256=.*/baseline_carrier_manifest_sha256=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb/' "$wrong_baseline"
expect_fail baseline_digest_mismatch "$gate" --phase host-build --authorization "$wrong_baseline"

wrong_mutation="$fixture_root/wrong_mutation.env"
cp "$auth_a_allowed" "$wrong_mutation"
sed -i 's/^frp_first_boot_mutation_authorized=.*/frp_first_boot_mutation_authorized=no/' "$wrong_mutation"
expect_fail first_boot_mutation_mismatch "$candidate_gate" --phase first-boot --authorization "$wrong_mutation"

bad_a_risk="$fixture_root/bad_a_risk.env"
cp "$auth_a_allowed" "$bad_a_risk"
sed -i 's/^no_preimage_risk_accepted=.*/no_preimage_risk_accepted=no/' "$bad_a_risk"
expect_fail a_missing_risk "$candidate_gate" --phase first-boot --authorization "$bad_a_risk"

bad_b_route="$fixture_root/bad_b_route.env"
cp "$auth_b_allowed" "$bad_b_route"
sed -i 's/^raw_read_authorized=.*/raw_read_authorized=no/' "$bad_b_route"
expect_fail b_incomplete_route "$gate" --phase raw-preimage --authorization "$bad_b_route"

bad_exec="$fixture_root/bad_exec.env"
cp "$exec_b" "$bad_exec"
sed -i 's/^two_reads_match=.*/two_reads_match=no/' "$bad_exec"
expect_fail b_incomplete_execution "$candidate_gate" --phase first-boot --authorization "$auth_b_allowed" --execution-record "$bad_exec"

bad_exec_auth="$fixture_root/bad_exec_auth.env"
cp "$exec_b" "$bad_exec_auth"
sed -i 's/^authorization_sha256=.*/authorization_sha256=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb/' "$bad_exec_auth"
expect_fail execution_authorization_mismatch "$candidate_gate" --phase first-boot --authorization "$auth_b_allowed" --execution-record "$bad_exec_auth"

bad_exec_time="$fixture_root/bad_exec_time.env"
cp "$exec_b" "$bad_exec_time"
sed -i 's/^execution_record_timestamp=.*/execution_record_timestamp=2020-01-01T00:00:00Z/' "$bad_exec_time"
expect_fail execution_predates_authorization "$candidate_gate" --phase first-boot --authorization "$auth_b_allowed" --execution-record "$bad_exec_time"

bad_exec_expiry="$fixture_root/bad_exec_expiry.env"
cp "$exec_b" "$bad_exec_expiry"
expired_execution_value="$(date --iso-8601=seconds -d '-1 minute')"
sed -i "s/^execution_valid_until=.*/execution_valid_until=$expired_execution_value/" "$bad_exec_expiry"
expect_fail execution_expired "$candidate_gate" --phase first-boot --authorization "$auth_b_allowed" --execution-record "$bad_exec_expiry"

bad_rooted_window="$fixture_root/bad_rooted_window.env"
cp "$exec_b" "$bad_rooted_window"
sed -i "s/^rooted_recovery_installed_until=.*/rooted_recovery_installed_until=$rooted_recovery_installed_from/" "$bad_rooted_window"
expect_fail rooted_window_empty "$candidate_gate" --phase first-boot --authorization "$auth_b_allowed" --execution-record "$bad_rooted_window"

bad_exec_restore="$fixture_root/bad_exec_restore.env"
cp "$exec_b" "$bad_exec_restore"
sed -i 's/^temporary_rooted_recovery_removed=.*/temporary_rooted_recovery_removed=no/' "$bad_exec_restore"
expect_fail rooted_recovery_not_removed "$candidate_gate" --phase first-boot --authorization "$auth_b_allowed" --execution-record "$bad_exec_restore"

bad_preimage_digest="$fixture_root/bad_preimage_digest.env"
cp "$exec_b" "$bad_preimage_digest"
sed -i 's/^preimage_sha256=.*/preimage_sha256=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb/' "$bad_preimage_digest"
expect_rc preimage_digest_mismatch 4 "$candidate_gate" --phase first-boot --authorization "$auth_b_allowed" --execution-record "$bad_preimage_digest"

chmod 644 "$preimage_file"
expect_fail preimage_permissions "$candidate_gate" --phase first-boot --authorization "$auth_b_allowed" --execution-record "$exec_b"
chmod 600 "$preimage_file"

real_stat="$(command -v stat)"
cat > "$fake_bin/stat" <<EOF
#!/usr/bin/env bash
set -euo pipefail
if [[ "\${1:-}" == -c && "\${2:-}" == %a && "\${3:-}" == "$preimage_file" && ! -e "$fixture_root/mode_drift_once" ]]; then
  "$real_stat" "\$@"
  : > "$fixture_root/mode_drift_once"
  /usr/bin/chmod 644 "$preimage_file"
else
  "$real_stat" "\$@"
fi
EOF
chmod +x "$fake_bin/stat"
expect_rc preimage_mode_drift 4 "$candidate_gate" --phase first-boot --authorization "$auth_b_allowed" --execution-record "$exec_b"
rm "$fake_bin/stat"
chmod 600 "$preimage_file"

source_state_toc="$fixture_root/source_state_toc.env"
cp "$source_state_record" "$source_state_toc"
source_state_toc_auth="$fixture_root/source_state_toc_auth.env"
bind_source_state_variant "$auth_a_allowed" "$source_state_toc" "$source_state_toc_auth"
real_sha256sum="$(command -v sha256sum)"
cat > "$fake_bin/sha256sum" <<EOF
#!/usr/bin/env bash
set -euo pipefail
if [[ "\${1:-}" == "$source_state_toc" && ! -e "$fixture_root/source_state_drift_once" ]]; then
  "$real_sha256sum" "\$@"
  : > "$fixture_root/source_state_drift_once"
  printf '# drift\n' >> "$source_state_toc"
else
  "$real_sha256sum" "\$@"
fi
EOF
chmod +x "$fake_bin/sha256sum"
expect_rc source_state_record_drift 4 "$gate" --phase host-build \
  --authorization "$source_state_toc_auth"
rm "$fake_bin/sha256sum"

drift_auth="$fixture_root/drift_auth.env"
cp "$auth_a_allowed" "$drift_auth"
cat > "$fake_bin/sha256sum" <<EOF
#!/usr/bin/env bash
set -euo pipefail
if [[ "\${1:-}" == "$drift_auth" && ! -e "$fixture_root/drift_once" ]]; then
  "$real_sha256sum" "\$@"
  : > "$fixture_root/drift_once"
  printf '# drift\n' >> "$drift_auth"
else
  "$real_sha256sum" "\$@"
fi
EOF
chmod +x "$fake_bin/sha256sum"
expect_rc authorization_drift 4 "$gate" --phase host-build --authorization "$drift_auth"
rm "$fake_bin/sha256sum"

grep -Fxq 'classification=frp_authorization_record_consistent_for_phase_host-build' \
  "$fixture_root/host_a_allowed.out" || {
  echo 'positive output lacks the phase-specific consistency classification' >&2
  exit 1
}
grep -Fxq 'authority=human_record_only_tool_grants_nothing' \
  "$fixture_root/host_a_allowed.out" || {
  echo 'positive output lacks the no-authority disclaimer' >&2
  exit 1
}
grep -Fxq 'human_quote_authenticity=not_verifiable_by_this_tool_integrity_and_content_only' \
  "$fixture_root/host_a_allowed.out" || {
  echo 'positive output lacks the quote-authenticity disclaimer' >&2
  exit 1
}
grep -Fxq 'opus5_review_authenticity=not_verifiable_by_this_tool_scope_binding_only' \
  "$fixture_root/host_a_allowed.out" || {
  echo 'positive output lacks the Opus-review authenticity disclaimer' >&2
  exit 1
}
grep -Fxq "authorization_context_boot_id=01234567-89ab-cdef-0123-456789abcdef" \
  "$fixture_root/host_a_allowed.out" || {
  echo 'positive output lacks the authorization-context boot ID' >&2
  exit 1
}
grep -Fxq "source_state_record_sha256=$source_state_sha" \
  "$fixture_root/host_a_allowed.out" || {
  echo 'positive output lacks the bound source-state digest' >&2
  exit 1
}
grep -Fxq 'carrier_validation=not_performed_require_separate_signed_manifest_gate' \
  "$fixture_root/host_a_allowed.out" || {
  echo 'positive output lacks the separate-carrier-gate disclaimer' >&2
  exit 1
}

[[ ! -e "$contact_marker" ]] || {
  echo 'fixture detected forbidden adb/fastboot contact' >&2
  exit 1
}
[[ ! -e "$git_write_marker" ]] || {
  echo 'fixture detected a git write or unscoped command' >&2
  sed -n '1,20p' "$git_write_marker" >&2
  exit 1
}

cat <<EOF
classification=tb321fu_frp_authorization_gate_fixtures_pass
positive_cases=$pass_count
negative_cases=$fail_count
device_tool_contact=none
git_write_or_unscoped_contact=none
EOF
