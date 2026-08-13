# TB321FU source-tree cleanup and official-device integration model

Last reviewed against source: 2026-08-13 JST

## Purpose and current boundary

This document defines the desired ownership boundary for Lenovo TB321FU
(`kirby`) and describes the current exported source patch stack. It is a
current model, not the 2026-07-19 inventory. Historical deltas remain in
`20260719_m9.257_source_tree_delta_device_tree_migration_audit.md` and
`20260719_m9.269_source_patch_stack_export.md`.

The canonical current identities are:

```text
device_tree=device/lenovo/kirby
vendor_tree=vendor/lenovo/kirby
product_name=lineage_kirby
product_device=kirby
product_model=TB321FU
fastboot_product=kirby
source_patch_rows=25
```

The identity migration is complete; it is not queued work. M9.413 closed the
host identity/build gate and later release/runtime milestones use `kirby`.
Historical paths under `device/lenovo/TB321FU` are provenance only.

The current owned-tree source identity is the annotated
`tb321fu-m9.715-rc1-source` tag in both repositories. The vendor tag resolves
to `cad070d14a40506ad135547f9f29f205bd9b65b5`; the device tag resolves to the
commit containing this document, whose parent is
`c879dadaed616f9b55f18d0ebe6d72ad440e9ab9`. Shared Recovery/fastbootd and
SELinux work remains exported through patch rows 010, 120, and 125 rather than
committed into the platform worktrees. Therefore “current source” means the
two tagged owned trees plus the 25-row applied patch stack.

For the complete device/vendor/kernel tree map, exact input hashes, individual
parameter provenance, update procedures, and change-to-gate matrix, use
`20260810_m9.671_vendor_device_kernel_maintenance_guide.md`. This document
continues to own the narrower official-device/upstream disposition model.

## Official-device end state

An official-quality integration may use shared source changes, but it must not
depend on an undocumented private post-sync mutation. The desired workflow is:

```text
repo sync LineageOS lineage-23.2
resolve lineage.dependencies
select lineage_kirby-bp4a-userdebug or lineage_kirby-bp4a-user
build without a private apply step
```

Every implementation still needed by Kirby must ultimately live in one of:

1. a generic change merged into the corresponding LineageOS repository;
2. an OEM/SoC common repository selected by manifest dependencies;
3. a small device-owned module, shim, daemon, or HAL extension selected by a
   generic hook;
4. device configuration: BoardConfig, product makefiles, properties, RROs,
   init, VINTF, fstab, Recovery UI, or device SELinux policy;
5. device-owned extraction/fixup rules whose generated payload lives in the
   vendor repository.

`device/lenovo/kirby/source_patches/lineage-23.2` is the reproducible current
carrier and failback mechanism. It is not the desired final upstream boundary.

## Current 25-row patch disposition

`manifest.tsv` is authoritative for order, repository, base commit, patch,
and policy. On 2026-08-10 every row is applied and all three helper modes pass:

```text
tb321fu_source_patch_stack.sh status=pass_25_of_25
tb321fu_source_patch_stack.sh check=pass_25_of_25
tb321fu_source_patch_stack.sh reverse-check=pass_25_of_25
```

| Row | Current source responsibility | Intended permanent disposition |
| --- | --- | --- |
| 010 `bootable/recovery` | QTI DRM minui fixes, generic physical-enable ADB hook, device-opted verified non-A/B updater SELinux bracket, bounded output/error handling, guardian FD fix | Upstream generic Recovery/QTI hooks; keep selection, opt-in, USB activation, and policy in the device tree |
| 030 `build/soong` | Resolve prebuilt kernel headers for image-only source-GKI | Generalize and merge as build support |
| 040 `external/libdrm` | `libgbm` install hygiene | Merge as generic module hygiene or retire if upstream no longer needs it |
| 050 `frameworks/av` | CCodec null safety and Stock-generation Codec2 fence/BufferQueue ABI compatibility | Upstream safe generic fixes; retain ABI bridges only while curated Stock consumers require them |
| 060 `frameworks/base` | BP4A test min-SDK declarations and default-off primary-Home defer hook | Merge generic hook; keep enable value in device overlay |
| 070 `frameworks/native` | Linear/reused client-target compatibility and default-off protected-client display-heap hook | Upstream generic correctness/quirk hook; retain runtime gate for protected playback |
| 075 `hardware/qcom-caf/common` | Prebuilt MSM UAPI header selection for image-only GKI | Qualcomm common build fix; separately resolve the header archive provenance debt |
| 078 QTI audio graphservices | Export AudioReach GSL headers | Qualcomm common build fix |
| 080 QTI audio PAL | PAL header/build hygiene | Qualcomm common build fix |
| 085 QTI audio primary HAL | Stock audio-effect parameter declarations | Qualcomm common compatibility header fix |
| 090 QTI display | Protected-video transition, client-target split, secure exit, bounded PowerOn guard, present-fence behavior, and build hygiene | Split generic correctness from device policy, then merge into maintained QTI common source |
| 105 Glimpse | Tablet navigation/tappable inset correction | Upstream app UI fix |
| 106 SetupWizard | Lineage-owned and Google-caller flow compatibility | Upstream generic caller-metadata handling |
| 107 Wi-Fi | Overlay-controlled legacy APF clamp and software-PNO fallback | Merge generic hooks; retain Kirby values in RRO |
| 115 Bluetooth | Compatibility audio HAL AIDL/HIDL headers | Generic build fix |
| 120 `system/core` | Logical mount compatibility, mount-root re-anchor, APEX fallback, optional init guard, logical fetch, Recovery snapshot-device mapping, partition-size collision handling, explicit snapshot-finalize alias, optional F2FS probe reclassification | Upstream separable generic fixes; keep the fastbootd opt-in in BoardConfig and preserve strict runtime/readback gates |
| 125 `system/sepolicy` | Preserve global Android setenforce neverallow while allowing Recovery-only policy to grant the Recovery domain | Upstream a narrowly reviewed Recovery-policy exception model or replace the permissive installer design |
| 140 `vendor/lineage` | Image-only source-GKI kernel task | Merge as a LineageOS kernel build feature |
| 145 QTI `libvmmem` | Generated-header collision avoidance | Qualcomm common build fix; reevaluate source `libvmmem` only after UAPI provenance is fixed |
| 150 QTI composer interfaces | Composer3 AIDL install hygiene | Qualcomm common build fix |
| 151 `system/tools/hidl` | Propagate generated HIDL library installability | Upstream build fix |
| 152 QTI interfaces | Prevent source mapper HIDL packages from replacing Stock-owned anchors | Qualcomm compatibility packaging; remove only with a coherent source-owned family |
| 155 `system/tools/aidl` | Propagate per-backend native AIDL installability | Upstream build fix |
| 159 modules/common | Permit BP4A UprobeStats SDK-35 dependency variants | Upstream BP4A build contract |
| 160 UprobeStats | Align Rust/FFI/AIDL/flag modules to min SDK 35 | Upstream BP4A module contract |

The production stack no longer contains the old build/make, adb, Aperture,
vold, or large diagnostic init/rawdump patches. Their retained provenance is
under `source_patches/lineage-23.2/diagnostic/` and is not applied by the
manifest helper.

## Exact M9.669 fastbootd boundary

Row 120 allows read-only fetch of only system/system_ext/product A/B plus the
existing vendor_boot fetch names. It retains fastbootd's unlocked-device
requirement and reports either `recovery-snapshot` or
`base-no-active-snapshot`.

The synthetic `snapshot-finalize-<partition>` alias accepts only the six
system/system_ext/product slot names, requires HAL merge status exactly
`SNAPSHOTTED`, requires successful creation of Recovery's complete
logical/snapshot device set, and bypasses ordinary fastboot's
`CancelPartitionSnapshot()` path. It then opens
`/dev/block/mapper/<partition>`.

The alias does not independently call libsnapshot's private
`IsSnapshotDevice()` classifier. `RecoveryCreateSnapshotDevices()` may map a
partition linearly when that partition has no live snapshot. Therefore the
alias must be limited to a transaction whose OTA manifest proves the selected
partition is snapshotted, and the complete result must be read back and
hashed. M9.658/M9.669 meets that boundary for system, system_ext, and product;
this is runtime proof, not a stronger source guarantee.

## Device/source ownership after M9.669

Device-owned values and glue include:

- `lineage_kirby` identity and the `TB321FU` model/SKU boundary;
- Virtual A/B and the 14-partition OTA contract, exact DLKM/pvmfw retention,
  and AVB/signing policy;
- source-GKI selection, Stock DTB/DTBO, vendor-ramdisk modules, and prebuilt
  DLKM images;
- QTI/Lineage Soong selectors, RRO values, init/fstab, VINTF, Recovery UI,
  properties, and device SELinux policy;
- proprietary extraction/fixup rules and the three exact Stock kernel
  post-boot scripts;
- Recovery A default-off/manual-ADB policy
  (`ro.recovery.adb.require_physical_enable=1`), independently qualified with
  direct one-action sideload, menu return and Android return at M9.674/M9.682;
  Recovery B remains the preserved fallback.

Shared-source responsibilities are implementation hooks and correctness/ABI
fixes that cannot be represented by product values alone. Vendor owns the
generated Stock payload and private ABI families; device owns how those files
are selected, fixed up, and validated.

## Cleanup and acceptance rules

Use this order:

1. Preserve the current 25-row exported fixed point and its passing
   status/check/reverse-check result.
2. Split generic build fixes from runtime compatibility changes.
3. Upstream generic changes or move SoC-shared behavior into a maintained
   common repository.
4. Keep device values in the device tree; never replace missing implementation
   with a property that no consumer reads.
5. For every runtime patch removal, rebuild the real carrier and repeat its
   relevant device/human regression gate.
6. Rebase to a clean LineageOS source baseline and prove the build no longer
   requires `tb321fu_source_patch_stack.sh apply`.

Final source-integration closure requires:

```text
private_post_sync_patch_count=0
unbounded_historical_diagnostics=0
device_values_owned_by_device_tree=yes
shared_implementations_merged_or_dependency_tracked=yes
clean_lineage_sync_build=pass
slot_a_runtime_regression=pass
slot_b_recovery_safe_path=pass
```

Passing a build with all 25 patches proves reproducibility, not official
integration closure. Removing a patch without its generated-output, AVB,
runtime-consumer, and regression evidence proves nothing about whether it was
needed.

## Current static-preflight debt

The strict vendor-payload helper is not presently a clean gate. On 2026-08-10
it found all required key payloads and inspected 750 staged ELFs, but reported:

- duplicate `PRODUCT_COPY_FILES` destinations for
  `audio_effects.xml` and `mixer_paths_pineapple_qrd.xml` in
  `vendor/lenovo/kirby/kirby-vendor.mk`; each pair uses the same source;
- four unresolved DT_NEEDED names belonging to staged GNSS/XTRA/LOWI blobs
  that are not selected by current vendor/device build files.

The first class is real generated-source hygiene debt. The second is a
staged-tree-versus-selected-image scope debt in the checker and must not be
reported as an M9.669 runtime linker failure without image-selection evidence.
A future source-integration change should remove the duplicate generated copy
block through its owning generation path and make the helper classify only
selected modules (or label staged-only findings separately), then rerun strict
mode. This documentation audit does not authorize or perform that source
change.
