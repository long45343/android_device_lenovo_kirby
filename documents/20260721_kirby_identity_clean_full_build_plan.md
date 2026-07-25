# Kirby Identity Migration And Clean Full-Build Plan

Date: 2026-07-21 JST

## Status

This document defines two coupled ToDos. M9.413 completes the identity migration
and qualifying host build; runtime acceptance remains pending:

```text
IDENTITY-001=lineage_device_identity_TB321FU_to_kirby
BUILD-001=post_identity_cache_clean_full_build
status=M9.413_host_pass_runtime_pending
current_closure_blocker=no
dependency=BUILD-001_after_IDENTITY-001_in_the_same_maintenance_window
```

Host evidence:

```text
device/lenovo/kirby/documents/20260721_m9.413_kirby_identity_clean_build_host_pass.md
/mnt/ssd2/tb321fu_image_backups/m9413_kirby_identity_clean_full_build_20260721_145716
```

Lenovo's SKU/model is `TB321FU`; the device/product codename is `kirby`.
LineageOS source ownership should therefore converge on `kirby`, while the
human-visible model, Stock fingerprint, Stock build description, OTA model,
and historical evidence continue to use the appropriate `TB321FU` values.

The target product mapping is:

```make
PRODUCT_NAME := lineage_kirby
PRODUCT_DEVICE := kirby
PRODUCT_MODEL := TB321FU
PRODUCT_MANUFACTURER := Lenovo
```

Target repository and path names are:

```text
device/lenovo/kirby
vendor/lenovo/kirby
android_device_lenovo_kirby
android_vendor_lenovo_kirby
lineage_kirby-bp4a-userdebug
```

## When To Execute

Do not perform the rename during an active runtime diagnosis or while a
runtime-affecting candidate is awaiting acceptance or rollback. In particular,
first close or explicitly park the current `DEV-001` and `DEV-002` work and
return the source and slot-A runtime to one named, reproducible checkpoint.
M9.411 satisfies that prerequisite; its closure document and artifact are the
named checkpoint. The remaining maintenance-window conditions below still
apply.

Execute `IDENTITY-001` and `BUILD-001` together at the next source-maintenance
window that satisfies all of these conditions:

1. no build, flash, soak, or evidence collector is running;
2. the latest accepted slot-A images and the slot-B Recovery safe path have a
   recorded rollback location and SHA-256 values;
3. every affected repository has a recorded revision and bounded dirty-state
   inventory, with unrelated user work left untouched;
4. no unrelated platform, blob, kernel, or functional change is included in
   the rename change set;
5. enough uninterrupted host time and disk space are available for a genuinely
   fresh `bp4a` full build and Phase3 validation.

This should happen after the current functional frontier, but before any of the
following:

- publishing or submitting the device as an official-style LineageOS target;
- creating the next release/distribution baseline;
- moving more tools, dependencies, or patch ownership onto the old
  `device/lenovo/TB321FU` path;
- treating another incremental build as proof of clean reproducibility.

Do not combine the first rename build with `repo sync` or an Android security-
patch rebase. Build first from the recorded current revisions so a failure can
be attributed to the identity migration. A separate sync/reapply round trip may
follow after the renamed clean build and runtime gate pass.

## IDENTITY-001 Scope

Rename active source ownership atomically:

- `device/lenovo/TB321FU` to `device/lenovo/kirby`;
- `vendor/lenovo/TB321FU` to `vendor/lenovo/kirby`;
- `lineage_TB321FU.mk` to `lineage_kirby.mk`;
- `lineage_TB321FU-*` lunch choices to `lineage_kirby-*`;
- `PRODUCT_DEVICE`, `PRODUCT_NAME`, `DEVICE_PATH`, product makefile imports,
  Soong namespaces, `lineage.dependencies`, local manifests, CI/build helpers,
  AVB helpers, extraction paths, and active validation tools to the new path;
- Android/OTA/recovery device aliases so `kirby` is canonical while any
  required Stock `TB321FU` compatibility assertion remains explicit;
- `AGENTS.md`, the identity source of truth, current state pointers, and active
  operator commands after the source rename is proven.

Do not mechanically rewrite historical milestone documents or artifact names.
They describe builds produced under the historical `TB321FU` tree and must
remain stable evidence. Add an identity mapping note instead. Likewise, retain
`TB321FU`, `TB321FU_PRC`, and `TB321FU_CN` where they are model, Stock product,
fingerprint, build-description, blob-compatibility, or OTA-model data rather
than LineageOS source identifiers.

Do not create `kirby-common` until a second real SKU or hardware variant needs
a leaf/common split. One supported device family should initially use one
`kirby` tree.

## BUILD-001 Cache Boundary

`m installclean` is not sufficient evidence. The post-rename build must start
without reusable Soong/Ninja/product output and without ccache hits.

Use a bounded, recoverable cache transition:

1. verify the exact workspace path is
   `/mnt/ssd2/lineage-23-TB321FU` and that no build process is active;
2. record sizes and hashes needed from the current `out` baseline;
3. move the exact workspace `out/` to a dated backup under
   `/mnt/ssd2/tb321fu_image_backups/` or otherwise remove only that validated
   `out/` after its rollback value is reviewed;
4. build into a newly created empty `out/`;
5. disable ccache for the qualifying build, or use a newly created dedicated
   empty `CCACHE_DIR` whose exact path is recorded;
6. never clear a shared global ccache blindly, and never remove `.repo`, source
   repositories, proprietary blobs, the workspace root, or unrelated output.

The qualifying command environment must select:

```text
TARGET_PRODUCT=lineage_kirby
TARGET_RELEASE=bp4a
TARGET_BUILD_VARIANT=userdebug
ccache_hits=0
fresh_out=yes
```

Run the complete Lineage build target (`m bacon`, or the then-current
documented equivalent), not only `systemimage`, `vendorimage`, or `bootimage`.
Archive the command environment, elapsed time, image list, image sizes, and
SHA-256 values.

## Static And Build Acceptance

The rename and clean build pass only if all of the following are true:

```text
lineage_kirby_lunch_target=present
lineage_TB321FU_lunch_target=absent
PRODUCT_DEVICE=kirby
PRODUCT_MODEL=TB321FU
active_source_old_path_references=0_except_reviewed_model_stock_or_history
fresh_out=yes
ccache_hits=0
full_build=pass
expected_partition_images=present
phase3_boot_chain_failures=0
phase3_boot_chain_warnings=0
patch_stack_forward_check=pass
patch_stack_reverse_check=pass
```

At minimum, verify coherent boot, init_boot, vendor_boot, DTBO, recovery,
vbmeta, vbmeta_system, system, system_ext, product, vendor, ODM, and applicable
DLKM images. Also inspect target-files/OTA metadata so the canonical device is
`kirby` and the displayed model remains `TB321FU`.

## Runtime Acceptance

Do not promote the clean build from host evidence alone. Use the preserved
slot-B Recovery path and a rollback-ready slot-A flash plan. Preserve userdata,
metadata, and slot-B Recovery unless a separately approved test requires
otherwise.

The post-flash gate must confirm:

```text
fastboot_product=kirby
android_product_device=kirby
android_product_model=TB321FU
slot_A_boot_complete=yes
userdata_encryption_and_user0_unlock=pass
slot_B_recovery_safe_path=pass
three_reboot_soak=pass
component_sanity_failures=0
focused_crash_regressions=0
```

Re-run the current source-GKI, display/touch, Wi-Fi, Bluetooth, audio, camera,
media/Dolby, suspend/resume, USB Port0, and ADB regression gates in proportion
to the partitions written. The rename is closed only after both the fresh full
build and this runtime identity/regression gate pass.

## Rollback And Closure

Rollback is the pre-rename per-repository revision set plus the last accepted
coherent slot-A image set and Phase3 vbmeta. A failure in rename parsing,
building, AVB, OTA identity, Recovery, or runtime identity returns to that
checkpoint before unrelated debugging continues.

On closure:

- mark `IDENTITY-001` and `BUILD-001` closed together;
- update current paths in `AGENTS.md` and active operator tools;
- update the identity guide so `kirby` is current rather than target state;
- retain this document and pre-rename artifacts as the audit trail;
- do not rewrite historical M8/M9 evidence paths.
