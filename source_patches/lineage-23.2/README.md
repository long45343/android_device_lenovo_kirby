# TB321FU Lineage 23.2 Source Patch Stack

This directory captures the remaining non-device-tree source changes needed by
the current TB321FU build/runtime lane after the M9.257-M9.268 cleanup.

The long-term goal is still to remove these patches by migrating behavior into
`device/lenovo/kirby`, `vendor/lenovo/kirby`, upstreamable generic hooks, or
documented maintained patch sets. Until then, keeping the patch stack in the
device tree makes a source refresh reproducible.

Before syncing an already-patched checkout, remove the exported changes and
local source commits with the guarded preparation mode. It records every
pre-sync HEAD under the same timestamped backup ref and refuses to report
success unless all listed source repositories are clean. Each manifest row records
the exact source commit against which its patch was last generated, including
projects such as `external/libdrm` which track a platform tag instead of the
Lineage branch:

```bash
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh prepare-sync
repo sync -c -d --no-tags --no-clone-bundle \
  bootable/recovery build/soong external/libdrm frameworks/av \
  frameworks/base frameworks/native hardware/qcom-caf/common \
  hardware/qcom-caf/sm8650/audio/graphservices \
  hardware/qcom-caf/sm8650/audio/pal \
  hardware/qcom-caf/sm8650/audio/primary-hal \
  hardware/qcom-caf/sm8650/display \
  packages/apps/Glimpse packages/apps/SetupWizard \
  packages/modules/Wifi packages/modules/Bluetooth \
  system/core vendor/lineage \
  vendor/qcom/opensource/libvmmem \
  vendor/qcom/opensource/commonsys-intf/display \
  system/tools/hidl \
  vendor/qcom/opensource/interfaces \
  system/tools/aidl \
  packages/modules/common \
  packages/modules/UprobeStats
```

Then validate and apply the device-owned stack:

```bash
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh status
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh check
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh apply
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh reverse-check
device/lenovo/kirby/tools/tb321fu_source_patch_stack.sh refresh
```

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
re-anchoring, and the optional `init_dev_config` guard. Deferred-data/FBE,
classpath, FunctionFS, USB, service, rawdump, watcher, exec/panic, and other
bring-up experiments are diagnostic-only or retired. Production vold stays at
its recorded LineageOS base commit.
Production frameworks/av row 050 no longer carries the obsolete exact
`TB321FU` product-identity branch or the unused forced-OMX diagnostic
property. Its retained changes are null safety, the compatible CCodec fallback,
Codec2 fence compatibility, and the BufferQueue 2.0 bridge.
Recovery row 010 now contains only the QTI DRM backend corrections and the
generic default-off physical-ADB policy hook. Kirby publishes the QTI Soong
boolean directly from `BoardConfig.mk`, translates the manual-enable state to
its configfs USB gadget in `init.recovery.qcom.rc`, and carries the device UI's
SELinux implementation dependency in `librecovery_ui_tb321fu`; the former
`build/make` export and shared Recovery linkage edits are retired.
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

Baseline:

```text
base_ref=per-repository manifest.tsv base_commit
device=TB321FU
date=2026-07-19
```

Not included:

```text
art=clean_after_M9.268
cts=checkout_damage_restored_after_M9.267
```
