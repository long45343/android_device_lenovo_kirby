# TB321FU Lineage 23.2 Source Patch Stack

This directory captures the remaining non-device-tree source changes needed by
the current TB321FU build/runtime lane after the M9.257-M9.268 cleanup.

The long-term goal is still to remove these patches by migrating behavior into
`device/lenovo/kirby`, `vendor/lenovo/kirby`, upstreamable generic hooks, or
documented maintained patch sets. Until then, keeping the patch stack in the
device tree makes a source refresh reproducible.

Do not remove the applied stack as the first step of an upstream refresh.
First fetch only the network objects for the 26 manifested patch carriers,
then test the old patches against the new manifest targets in temporary Git
indexes. This discovers non-fast-forward movement, upstream/patch path overlap,
and patch conflicts without changing any project worktree:

```bash
repo sync -n -c --no-tags --no-clone-bundle --fail-fast -j4 \
  bootable/recovery build/soong external/libdrm frameworks/av \
  frameworks/base frameworks/native hardware/qcom-caf/common \
  hardware/qcom-caf/sm8650/audio/graphservices \
  hardware/qcom-caf/sm8650/audio/pal \
  hardware/qcom-caf/sm8650/audio/primary-hal \
  hardware/qcom-caf/sm8650/display \
  packages/apps/crDroidSettings packages/apps/Glimpse packages/apps/SetupWizard \
  packages/modules/Wifi packages/modules/Bluetooth \
  system/core system/sepolicy vendor/lineage \
  vendor/qcom/opensource/libvmmem \
  vendor/qcom/opensource/commonsys-intf/display \
  system/tools/hidl \
  vendor/qcom/opensource/interfaces \
  system/tools/aidl \
  packages/modules/common \
  packages/modules/UprobeStats

device/lenovo/kirby/tools/tb321fu_source_patch_upstream_preflight.sh
```

Stop before worktree sync if the preflight reports a non-fast-forward target,
an apply/diff/reverse-check failure, or an unreviewed overlapping path. An
overlap is not automatically a conflict: inspect both upstream and patch
semantics and record why the patch is still required, must be changed, or can
be retired. Rebase a failed patch in an isolated checkout or temporary index;
do not edit away a hunk merely to make `git apply` pass. Keep the candidate
outside this production patch directory at this stage: `prepare-sync` still
needs the exact old manifest and patch files to reverse the currently applied
stack. Do not replace either until guarded preparation has passed and the old
worktrees have been synced to their reviewed new targets.

After the preflight and every overlap/rebase review pass, use the guarded
preparation mode. It records every pre-sync HEAD under one timestamped backup
ref and refuses success unless all listed source repositories are clean. Then
sync only the same 26 projects:

```bash
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh prepare-sync

repo sync -c -d --no-tags --no-clone-bundle --fail-fast -j4 \
  bootable/recovery build/soong external/libdrm frameworks/av \
  frameworks/base frameworks/native hardware/qcom-caf/common \
  hardware/qcom-caf/sm8650/audio/graphservices \
  hardware/qcom-caf/sm8650/audio/pal \
  hardware/qcom-caf/sm8650/audio/primary-hal \
  hardware/qcom-caf/sm8650/display \
  packages/apps/crDroidSettings packages/apps/Glimpse packages/apps/SetupWizard \
  packages/modules/Wifi packages/modules/Bluetooth \
  system/core system/sepolicy vendor/lineage \
  vendor/qcom/opensource/libvmmem \
  vendor/qcom/opensource/commonsys-intf/display \
  system/tools/hidl \
  vendor/qcom/opensource/interfaces \
  system/tools/aidl \
  packages/modules/common \
  packages/modules/UprobeStats
```

Update each changed `manifest.tsv` base commit to the exact synced target,
install any independently reviewed semantic rebase, and validate and apply the
device-owned stack:

```bash
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh status
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh check
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh apply
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh reverse-check
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh refresh
```

Run status/check/reverse-check again after `refresh`, compare the refreshed
patch semantics with the pre-sync stack, and retain the timestamped backup
refs until build and runtime gates are complete. A passing patch application
or compile proves neither generated-image nor runtime equivalence. Follow the
change-to-gate matrix in the current maintenance guide before promotion. The
complete tested procedure and stop/failback rules are recorded in
`documents/20260825_m9.718_lineage_upstream_tracking_trial_and_runbook.md`.

The helper prints only patch state, not patch contents. It treats an already
applied patch as acceptable for `check` and skips it during `apply`. The
`refresh` mode regenerates patches against their recorded base commits. To
avoid silently dropping additions, it carries forward untracked paths already
listed by the existing patch; unrelated untracked paths are not added. The
`prepare-sync` mode keeps the current HEAD when reverse application already
leaves it clean. It uses `git reset --mixed` only when the worktree exactly
matches the row's recorded base commit, never removes untracked files, and stops
if any change remains outside the exported patch.

Historical diagnostics retired from the production stack remain under
`diagnostic/`. They are not listed in `manifest.tsv`, are not applied by the
helper, and must be selected explicitly for a bounded investigation. The
archive currently holds the pre-cleanup SurfaceFlinger trace patch, the
pre-cleanup QTI display trace/experiment patch, the pre-M9.542 full
`system/core` bring-up patch, and the retired KeyMint/FBE/rawdump vold patch.
Production 070/090 retain only the selected protected-playback behavior.
Production 120 has completed staged trace retirement. It retains only APEX
directory-type fallback, logical-partition mapping, mount-namespace root
re-anchoring, the optional `init_dev_config` guard, the unlocked fastbootd
logical-fetch allowlist with fail-closed active-snapshot mapping, explicit
snapshot/base view reporting, and a `snapshotted`-only finalize-write alias
which opens the Recovery-created mapper without cancelling snapshot state,
plus informational handling for an
absent optional F2FS `linear_lookup` node. Deferred-data/FBE, classpath,
FunctionFS, USB, service, rawdump, watcher, exec/panic, and other bring-up
experiments are diagnostic-only or retired. Production vold stays at its
recorded LineageOS base commit.
Production frameworks/av row 050 no longer carries the obsolete exact
`TB321FU` product-identity branch or the unused forced-OMX diagnostic
property. Its retained changes are null safety, the compatible CCodec fallback,
Codec2 fence compatibility, and the BufferQueue 2.0 bridge.
Recovery row 010 contains the QTI DRM backend corrections, the generic
default-off physical-ADB policy hook, and the generic device-opted bracket for
a whole-file-signature-verified non-A/B updater. The bracket restores
Enforcing through both the parent and a guardian, verifies the final state,
and treats known permission/write failures as installation failure even when
the child exits zero. Kirby publishes the QTI Soong boolean directly from
`BoardConfig.mk`, translates the manual-enable state to its configfs USB gadget
in `init.recovery.qcom.rc`, owns the opt-in and Recovery policy grant, and
carries the device UI's SELinux implementation dependency in
`librecovery_ui_tb321fu`; the former `build/make` export and shared Recovery
linkage edits are retired. Row 125 preserves the platform-wide Android
`setenforce` neverallow while permitting only Recovery policy to grant the
`recovery` domain the capability used by that bracket. Row 120 additionally
provides a device-opted production-fastbootd path for this unlocked bring-up
target to fetch only `system`, `system_ext`, and `product` slot images. Fetch
remains read-only, retains the upstream unlocked-device requirement, and
avoids root Recovery ADB while giving host AVB/FEC finalization exact
post-addon snapshot bytes. The same opt-in accepts
`snapshot-finalize-<partition>` only for those six allowlisted slot names,
only while the HAL reports exactly `snapshotted`, and only after successfully
creating Recovery's logical/snapshot device set; ordinary `fastboot flash`
retains its upstream snapshot-cancellation behavior. The alias does not call
libsnapshot's private per-partition snapshot-target classifier, so callers
must constrain it to OTA partitions known to have a live snapshot and verify
the resulting full readback, as the M9.658 transaction did. It also treats a missing optional F2FS
`linear_lookup` sysfs feature as the normal default-fsck path instead of
emitting a misleading `No such file` error.
The QTI display row no longer modifies the shared display boot script. Kirby's
screen-decorator setting remains in `vendor.prop`, while unrelated Qualcomm
SoC IDs and script metadata remain upstream-owned.
The UprobeStats SDK 35 production contract is a two-row unit: row 159 carries
the corresponding mainline dependency allow-list and row 160 carries the APEX
module min-SDK declarations.
The former Aperture row 100 is also retired from production: all functional
branches required the obsolete exact `Build.DEVICE=TB321FU` identity, while
the only remaining behavior was verbose finalize logging. The unchanged old
patch is retained in `diagnostic/` for provenance only.

Current identity and baseline:

```text
base_ref=per-repository manifest.tsv base_commit
initial_export_date=2026-07-19
last_validated=2026-12-04
product_device=kirby
runtime_sku=TB321FU
current_manifest_rows=27
last_upstream_tracking_trial=M9.718
```

Not included:

```text
art=clean_after_M9.268
cts=checkout_damage_restored_after_M9.267
```
