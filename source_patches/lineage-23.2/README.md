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
  bootable/recovery build/make build/soong external/libdrm frameworks/av \
  frameworks/base frameworks/native hardware/qcom-caf/common \
  hardware/qcom-caf/sm8650/audio/pal \
  hardware/qcom-caf/sm8650/audio/primary-hal \
  hardware/qcom-caf/sm8650/display packages/apps/Aperture \
  packages/apps/SetupWizard \
  packages/modules/Wifi packages/modules/adb packages/modules/Bluetooth \
  system/core system/vold vendor/lineage \
  vendor/qcom/opensource/libvmmem \
  vendor/qcom/opensource/commonsys-intf/display \
  system/tools/hidl \
  vendor/qcom/opensource/interfaces \
  system/tools/aidl \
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
