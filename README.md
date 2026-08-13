# Lenovo TB321FU (`kirby`) device tree

This directory owns the LineageOS device configuration for Lenovo TB321FU.
It is one part of a multi-repository checkout. Do not infer the current source,
runtime, or promoted release from this Git HEAD alone.

## Read first

Read these in order before changing, building, or operating the device:

1. [Workspace operating rules](../../../AGENTS.md)
2. [Current handoff and active state](documents/tb321fu_active_progress.md)
3. [Current device/vendor/kernel maintenance guide](documents/20260810_m9.671_vendor_device_kernel_maintenance_guide.md)
4. [M9.715 RC1 source and test ledger](documents/20260813_m9.716_release_candidate_source_commit.md)

The maintenance guide owns current values, hashes, source boundaries, and
change-to-gate requirements. Historical milestone documents are evidence for
their named boundary, not a replacement for the current guide.

## Task-specific references

| Topic | Read before work |
| --- | --- |
| Device identity and command scoping | [Device identity](../../../.github/instructions/tb321fu-device-identity.md), [development policy](../../../.github/instructions/tb321fu-development-policy.md) |
| Current runtime and Recovery | [M9.715 FRP/runtime closure](documents/20260813_m9.715_frp_gate_f_runtime_closure.md), [M9.682 Recovery closure](documents/20260811_m9.680_recovery_battery_fastbootd_identity.md) |
| Current component status | [Component quality matrix](documents/tb321fu_component_quality_matrix.md) |
| Current source release candidate | [M9.715 RC1 source and test ledger](documents/20260813_m9.716_release_candidate_source_commit.md) |
| Current promoted release | [M9.634 private release](documents/20260806_m9.633_m9.634_camera_avc_fallback_final_release.md) |
| Source ownership and upstreaming | [Official-device integration model](documents/tb321fu_source_tree_cleanup_official_device_model.md) |
| Shared source patches | [Patch-stack README](source_patches/lineage-23.2/README.md), [manifest](source_patches/lineage-23.2/manifest.tsv) |
| Stock inputs and failback | [Stock baseline and fallback rules](../../../.github/instructions/tb321fu-stock-baseline-and-fallbacks.md), [fixed-point process](../../../.github/instructions/bringup-fixed-point-and-failback.md) |
| Build, artifact, and transaction safety | [Rework-prevention contract](../../../agent-instructions/rework-prevention.md), [image sanity checklist](../../../.github/instructions/tb321fu-generated-image-sanity-checklist.md) |
| Architecture chronology | [Device/kernel/vendor design rationale](documents/20260809_tb321fu_device_kernel_vendor_design_rationale.md). Read its current-source addendum and treat the older body as historical. |

## Directory orientation

- `BoardConfig.mk`, product makefiles, properties, overlays, init, fstab,
  VINTF, Recovery UI, and SELinux policy select device behavior.
- `source_patches/lineage-23.2/` exports the current 25-row cross-repository
  patch stack. Its `manifest.tsv` owns row order and base commits.
- `prebuilt/` contains selected kernel, DT, module, and DLKM inputs. Presence
  does not prove selection; use the maintenance guide and build graph.
- `tools/` contains bring-up, validation, and release helpers. Read the owning
  milestone or runbook before execution.
- `documents/` contains current state records and historical evidence. Start
  from the three documents listed under "Read first" rather than scanning it
  wholesale.

## Safety boundary

- Scope every device command explicitly to serial `HA2C5K1V`.
- Do not wipe userdata or metadata, broaden a partition transaction, or replace
  the elected fallback Recovery/slot without exact authorization.
- Current owned source is tagged `tb321fu-m9.715-rc1-source`; the shared-source
  contract additionally requires the applied 25-row patch stack. Reproduce
  both from the maintenance guide before a build.
- Check, diff, and commit `device/lenovo/kirby` separately from the vendor and
  other repositories.
