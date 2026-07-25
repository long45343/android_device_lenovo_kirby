# TB321FU Source-Tree Cleanup and Official Device Integration Model

Date: 2026-07-19 JST

## Purpose

This document defines the end state for the current TB321FU source-tree
cleanup. It complements the detailed delta inventory in
`20260719_m9.257_source_tree_delta_device_tree_migration_audit.md` and the
reproducible transition mechanism in
`20260719_m9.269_source_patch_stack_export.md`.

The M9.257-M9.269 work already reflects part of this model:

- checkout damage and host/test-only deltas are not device requirements;
- device values and runtime selectors belong in the device tree;
- active platform/HAL implementations cannot be moved into product
  configuration without an implementation hook;
- retained source deltas are captured in a bounded, reproducible patch stack.

What was not previously stated as one durable policy was the official-device
end state, the same-SoC reference pattern, and the intended disposition of
each retained patch. This document supplies that missing boundary.

## Official-Device End State

An official-quality result does not require that LineageOS have no shared
source changes. It requires that TB321FU have no private post-sync source
mutation step.

The target workflow is:

```text
repo sync LineageOS lineage-23.2
resolve device lineage.dependencies
select lineage_kirby-bp4a-userdebug
build without applying a TB321FU private patch stack
```

Any source implementation still required by TB321FU must reach one of these
maintained locations:

1. a generic change merged into the corresponding LineageOS platform, build,
   recovery, app, or Qualcomm HAL repository;
2. an OEM/SoC common repository selected through `lineage.dependencies`;
3. a small device-owned module, HAL extension, shim, or daemon selected by an
   existing generic hook;
4. device configuration such as BoardConfig, properties, RROs, init files,
   VINTF declarations, fstab, or SELinux policy;
5. a proprietary-blob compatibility fix in extraction tooling.

`device/lenovo/TB321FU/source_patches/lineage-23.2` is therefore a transition
and recovery mechanism. It is not the desired official integration boundary.

## Device Identity Migration Boundary

The official-device end state uses the Lenovo device/product codename `kirby`
as the LineageOS source identity and keeps `TB321FU` as the Lenovo model/SKU:

```text
device_tree=device/lenovo/kirby
vendor_tree=vendor/lenovo/kirby
product_name=lineage_kirby
product_device=kirby
product_model=TB321FU
```

This is queued as `IDENTITY-001`, coupled to `BUILD-001`, a fresh-output,
zero-ccache-reuse full `bp4a` build and runtime regression gate. It must be
performed after active functional candidates reach a named accepted or
rollback checkpoint, but before the next officialization/release baseline.
The first qualifying build must stay on recorded repository revisions; do not
mix rename diagnosis with `repo sync` or a security-patch rebase.

Detailed timing, rename scope, cache safety boundary, acceptance, and rollback:

```text
device/lenovo/TB321FU/documents/20260721_kirby_identity_clean_full_build_plan.md
```

The current `TB321FU` path and private patch-stack path remain valid until that
plan closes. Historical documents and artifacts are not bulk-renamed.

## Same-SoC Official Reference Pattern

The LineageOS official-device integration pattern for same-SoC products is
useful as a structural model, but TB321FU/Kirby must remain self-owned and must
not depend on unrelated external device trees. Relevant upstream device
repositories use the following pattern:

- device-specific product definitions remain in the leaf device tree;
- repeated SM8650/OEM behavior is placed in an OEM `sm8650-common` tree;
- kernel and OEM hardware repositories are declared as dependencies;
- framework and app resource differences use overlays;
- HAL differences use Soong configuration and small extension libraries;
- stock binary compatibility uses extraction-time blob fixups and shim
  libraries;
- source changes required by those devices are merged into tracked LineageOS
  repositories rather than applied by a device-local post-sync script.

The same-SoC official-device pattern demonstrates these mechanisms:

```text
lineage.dependencies=explicit OEM hardware/kernel repositories when truly owned
common.mk=PRODUCT_PACKAGES, overlays, properties, and soong_config_set calls
power/Android.bp=device-selected qtipower extension library
extract-files.py=add_needed, replace_needed, binary fixup, and shim handling
rootdir/=device/common init services and scripts
```

Primary public references:

- `https://github.com/LineageOS/hudson/blob/main/lineage-build-targets`

## TB321FU Patch Disposition

The current 15-patch export contains active runtime behavior, generic build
integration, and historical bring-up instrumentation. Treating all 15 as
permanent device requirements would preserve the wrong boundary.

| Patch | Current role | Intended permanent disposition |
| --- | --- | --- |
| `010 bootable/recovery` | QTI DRM minui plane and geometry implementation | Generalize and merge as a recovery QTI DRM backend; keep only BoardConfig selection in TB321FU. |
| `020 build/make` | Exports `TARGET_RECOVERY_USES_QTI_DRM` to Soong | Merge as the generic recovery build hook together with `010`. |
| `030 build/soong` | Raises javac, Error Prone, D8, and R8 heaps to 16 GiB | Retire from the device patch set; use supported host/build resource configuration if the default is insufficient. |
| `040 external/libdrm` | Marks `libgbm` non-installable | Upstream as generic module-install hygiene if required by clean builds; otherwise retire. |
| `050 frameworks/av` | Camera persistent-input-surface and OMX fallback | Convert to a generic codec/camera quirk or guarded capability hook; retire after camera video passes without it. |
| `060 frameworks/base` | Audio-policy and SoundTrigger boot-survival tolerances | Priority retirement candidate; validate clean boot, speaker, HFP, and protected playback before removal. |
| `070 frameworks/native` | SurfaceFlinger/QTI Composer protected-client behavior plus older traces | Separate active protected-display behavior from KeyMint/servicemanager and tracing history; upstream only the generic composer behavior. |
| `080 QTI audio PAL` | Header selection and installability fixes | Merge into the shared SM8650 PAL repository as generic build integration. |
| `090 QTI display` | Protected video, client-target split, power-cycle guard, present-fence behavior, and build fixes | Split correctness fixes from diagnostics; place generic behavior in the shared QTI display HAL and select any necessary policy through a generic property or extension hook. |
| `100 Aperture` | HD-first video selection, camera thermal release, and diagnostics | Express as a generic camera quirk where possible; otherwise use a maintained device-selected app module. Remove device debug-file behavior from production. |
| `110 modules/adb` | Historical rawdump and FunctionFS diagnostics | Retire after normal ADB and recovery transport validation; adbroot enable-file ownership already belongs to device init. |
| `120 system/core` | Large init/APEX/FBE/USB diagnostic stack and host-role behavior | Retire boot/rawdump instrumentation. If host-role synchronization is still required, isolate it in a small vendor daemon or a reviewed generic USB hook. |
| `130 system/vold` | Historical FBE, KeyMint, vdc, and rawdump diagnostics | Retire after source-clean encrypted boot validation; do not preserve as a permanent device patch. |
| `140 vendor/lineage` | Image-only source-GKI kernel build support | Generalize names and merge as a Lineage kernel build feature; retain kernel values only in BoardConfig. |
| `150 QTI composer interfaces` | Composer3 AIDL installability declarations | Merge as generic interface build/install hygiene. |

The `020` manifest description currently says `AVB rollback-location export`,
but the exported patch actually adds the recovery QTI DRM Soong boolean. The
patch content is authoritative until that metadata is corrected.

## Cleanup Priorities

Use this order so source cleanup does not confuse instrumentation with runtime
requirements:

1. Complete a build from the currently captured stack so the transition
   baseline is reproducible.
2. Retire host-only and diagnostic-only changes first: `030`, historical parts
   of `060`, `070`, `110`, `120`, and `130`.
3. Split active behavior from traces in `070` and `090`; revalidate Prime Video
   protected playback, display power transitions, and present-fence behavior.
4. Revalidate camera video while narrowing `050` and `100` into a generic
   capability/quirk contract.
5. Upstream or move generic build fixes: `010`, `020`, `040`, `080`, `140`,
   and `150`.
6. Rebase onto a clean LineageOS baseline and prove the build no longer
   requires `tb321fu_source_patch_stack.sh apply`.

## Acceptance Criteria

Source-tree cleanup is complete only when all of the following are true:

```text
private_post_sync_patch_count=0
unbounded_historical_boot_or_rawdump_instrumentation=0
device_values_owned_by_device_tree=yes
shared_implementations_merged_or_dependency_tracked=yes
clean_lineage_sync_build=pass
slot_A_runtime_regression=pass
slot_B_recovery_safe_path=pass
```

A successful build with all 15 patches proves reproducibility, not completion
of this cleanup. Conversely, removing a patch without the relevant clean-build
and runtime gate does not prove that the behavior was unnecessary.
