# TB321FU M4 entry preparation

## Result

M4 entry preparation is complete.

This opens only the M4 instrumentation retirement/gating lane. It does not
complete M4 itself, and it does not authorize broad cleanup.

No instrumentation was removed or gated by this entry-preparation step. The next
M4 action is to select one bounded retirement/gating batch, validate it against
the strict-off baseline, and keep load-bearing bypasses intact.

## Inputs

M3.5b disposition:

```text
device/lenovo/TB321FU/documents/20260530_m3.5b_park_disposition.md
```

M3.5b recorded:

```text
parked-conditional
```

Strict EBE remains unsupported for the current vendor blob set. The parked
strict boundary remains:

```text
vendor.keymint-qti post-exec pre-publication block
```

M4 entry-preparation artifacts:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m4_entry_prep_20260530-054223
```

## M3.4b Status

M3.4b is acknowledged as dormant / conditional.

It was not activated for M4 entry. M3.4b should still be activated only if a
future strict-EBE iteration is blocked by repeated physical fastboot plus
slot-B Recovery cycles or by unsafe repetition. Because strict work is parked
conditionally, M4 proceeds on the strict-off baseline.

## Strict-Off Health Artifact

Health summary:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m4_entry_prep_20260530-054223/health_summary.md
```

Host timestamps:

```text
local: 2026-05-30T05:43:33+0900
UTC:   2026-05-29T20:43:33Z
```

All device commands were scoped to:

```text
adb -s HA2C5K1V
```

M4-entry strict-off health check passed.

Observed state:

- slot suffix: `_a`;
- `adb get-state`: `device`;
- `sys.boot_completed=1`;
- `init.svc.adbd=running`;
- `sys.usb.state=adb`;
- `sys.usb.config=adb`;
- `servicemanager.tb321fu.keymint_registered=true`;
- strict EBE bootprop capture was empty;
- crypto state/type: `encrypted` / `file`;
- `/data` mounted from `/dev/block/dm-42` as `f2fs`;
- `service list` included:
  - `android.hardware.security.keymint.IKeyMintDevice/default`;
  - `android.hardware.security.keymint.IKeyMintDevice/strongbox`;
  - `android.security.maintenance`;
  - `android.system.keystore2.IKeystoreService/default`;
  - `android.hardware.gatekeeper.IGatekeeper/default`;
  - `android.service.gatekeeper.IGateKeeperService`;
- `ps -A` included QSEE/SPU/KeyMint/keystore2/gatekeeperd processes.

`service check android.hardware.security.keymint.IKeyMintDevice/default`
returned `not found` while `service list` listed the service. For this AIDL HAL
name, the entry artifact treats `service list` as the accepted publication
evidence.

`dumpsys android.security.keystore2` returned "Can't find service" and
`dumpsys android.system.keystore2.IKeystoreService/default` returned no body
with rc 0. Basic keystore health for M4 entry is therefore based on
`service list`, `cmd -l`, and process presence rather than dumpsys output.

## Inventory Artifacts

Full inventory files:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m4_entry_prep_20260530-054223/inventory_tb321fu_matches.txt
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m4_entry_prep_20260530-054223/inventory_file_list.txt
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m4_entry_prep_20260530-054223/inventory_active_file_list.txt
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m4_entry_prep_20260530-054223/inventory_file_hit_counts.txt
```

Inventory scope:

```text
system/core
system/sepolicy
system/security/keystore2
system/vold
device/lenovo/TB321FU
vendor/lenovo/TB321FU
```

Counts:

```text
1959 TB321FU-token matches
 147 files with TB321FU-token matches
  94 active non-document files with TB321FU-token matches
```

The active file list is a candidate inventory, not a removal list. Many entries
are product identity, build wiring, flash tooling, or load-bearing bring-up
state and must not be swept into M4 cleanup.

## Active Candidate File Inventory

Device tree and tools:

```text
device/lenovo/TB321FU/Android.bp
device/lenovo/TB321FU/AndroidProducts.mk
device/lenovo/TB321FU/BoardConfig.mk
device/lenovo/TB321FU/BoardConfig.mk.v2_post_diff
device/lenovo/TB321FU/configs/config.fs
device/lenovo/TB321FU/debug/tb321fu_keymint_ready_gate.sh
device/lenovo/TB321FU/debug/tb321fu_stall_watch.sh
device/lenovo/TB321FU/device.mk
device/lenovo/TB321FU/extract-files.py
device/lenovo/TB321FU/init/fstab.qcom
device/lenovo/TB321FU/init/fstab.qcom.v2_post_diff
device/lenovo/TB321FU/init/init.recovery.qcom.rc
device/lenovo/TB321FU/init/init.target.rc
device/lenovo/TB321FU/init/tb321fu_usb_bind_helper.sh
device/lenovo/TB321FU/init/tb321fu_usb_bind_helper_native.cpp
device/lenovo/TB321FU/lineage.dependencies
device/lenovo/TB321FU/lineage_TB321FU.mk
device/lenovo/TB321FU/overlay/FrameworksResOverlayTB321FU/Android.bp
device/lenovo/TB321FU/overlay/FrameworksResOverlayTB321FU/AndroidManifest.xml
device/lenovo/TB321FU/product.prop
device/lenovo/TB321FU/proprietary-files.txt
device/lenovo/TB321FU/rootdir/etc/init.qcom.rc
device/lenovo/TB321FU/rootdir/etc/ueventd.qcom.rc
device/lenovo/TB321FU/tools/diagnose_tb321fu_first_boot_state.sh
device/lenovo/TB321FU/tools/flash_tb321fu_full_stock_rom.sh
device/lenovo/TB321FU/tools/flash_tb321fu_slot_a_development.sh
device/lenovo/TB321FU/tools/flash_tb321fu_slot_a_static_chain_only.sh
device/lenovo/TB321FU/tools/flash_tb321fu_slot_b_bundle.sh
device/lenovo/TB321FU/tools/flash_tb321fu_slot_b_lineage_recovery_working.sh
device/lenovo/TB321FU/tools/flash_tb321fu_slot_b_stock_safe_recovery.sh
device/lenovo/TB321FU/tools/generate_tb321fu_phase3_avb.sh
device/lenovo/TB321FU/tools/make_stock_layout_init_boot_bundle.py
device/lenovo/TB321FU/tools/repack_tb321fu_vendor_boot.py
device/lenovo/TB321FU/tools/repair_tb321fu_first_boot_state.sh
device/lenovo/TB321FU/tools/restore_lineage_recovery_slot_b_from_stock.py
device/lenovo/TB321FU/tools/run_tb321fu_deterministic_boot_attempt.sh
device/lenovo/TB321FU/vendor.prop
```

Device vendor sepolicy:

```text
device/lenovo/TB321FU/sepolicy/vendor/file.te
device/lenovo/TB321FU/sepolicy/vendor/file_contexts
device/lenovo/TB321FU/sepolicy/vendor/hal_graphics_composer_default.te
device/lenovo/TB321FU/sepolicy/vendor/hal_keymint_qti.te
device/lenovo/TB321FU/sepolicy/vendor/init.te
device/lenovo/TB321FU/sepolicy/vendor/servicemanager.te
device/lenovo/TB321FU/sepolicy/vendor/shell.te
device/lenovo/TB321FU/sepolicy/vendor/tee.te
```

System core:

```text
system/core/debuggerd/tombstoned/tombstoned.cpp
system/core/fs_mgr/fs_mgr.cpp
system/core/init/action.cpp
system/core/init/builtins.cpp
system/core/init/first_stage_init.cpp
system/core/init/first_stage_mount.cpp
system/core/init/init.cpp
system/core/init/main.cpp
system/core/init/mount_namespace.cpp
system/core/init/property_service.cpp
system/core/init/reboot.cpp
system/core/init/reboot_utils.cpp
system/core/init/selinux.cpp
system/core/init/service.cpp
system/core/init/service.h
system/core/init/util.cpp
system/core/rootdir/init.boringssl.zygote64.rc
system/core/rootdir/init.boringssl.zygote64_32.rc
system/core/rootdir/init.rc
```

Keystore2 / security:

```text
system/security/keystore2/Android.bp
system/security/keystore2/src/globals.rs
system/security/keystore2/src/keystore2_main.rs
system/security/keystore2/src/lib.rs
system/security/keystore2/src/maintenance.rs
system/security/keystore2/src/security_level.rs
system/security/keystore2/src/shared_secret_negotiation.rs
system/security/keystore2/src/tb321fu_debug.rs
system/security/keystore2/src/tb321fu_initarray_marker.c
system/security/keystore2/src/utils.rs
```

Platform sepolicy:

```text
system/sepolicy/contexts/file_contexts_test_data
system/sepolicy/private/crash_dump.te
system/sepolicy/private/file.te
system/sepolicy/private/file_contexts
system/sepolicy/private/init.te
system/sepolicy/private/keystore.te
system/sepolicy/private/property_contexts
system/sepolicy/private/servicemanager.te
system/sepolicy/private/shell.te
system/sepolicy/private/tb321fu_debug_rawdump_sink.te
system/sepolicy/private/tombstoned.te
```

Vold:

```text
system/vold/Tb321fuDebug.h
```

Vendor tree:

```text
vendor/lenovo/TB321FU/Android.bp
vendor/lenovo/TB321FU/TB321FU-vendor.mk
vendor/lenovo/TB321FU/debug/libtb321fu_composer_crash_capture.cpp
vendor/lenovo/TB321FU/debug/libtb321fu_keymint_trace.cpp
vendor/lenovo/TB321FU/debug/libtb321fu_qseecomd_trace.cpp
vendor/lenovo/TB321FU/debug/tb321fu_composer3_v2_vendor_anchor.cpp
vendor/lenovo/TB321FU/proprietary/vendor/etc/init/hw/init.qti.kernel.rc
vendor/lenovo/TB321FU/proprietary/vendor/etc/init/vendor.qti.hardware.display.composer-service.rc
```

## Instrumentation Groups

Load-bearing or protected from M4 removal:

- `VDC_EBE_EXEC_BYPASS_BY_DEBUGGABLE` and related strict-off VDC EBE bypass
  behavior;
- `keystore.module_hash.sent` bypass / replay behavior;
- post-mount `gatekeeperd` replay;
- fresh `/data` skeleton-directory replay;
- deferred real `/data` late-mount path;
- slot-B LineageOS Recovery safe path;
- `fstab`, AVB topology, slot layout, boot-chain topology, preserved stock
  images, and metadata key state.

Core init / rootdir instrumentation candidates:

- `system/core/init/builtins.cpp`: strict VDC EBE skip/strict bootprop handling,
  VDC EBE and second-stage keystore markers, module-wait bypass markers.
- `system/core/rootdir/init.rc`: M3.2b metadata gate traces, VDC EBE markers,
  persistent trace-file initialization, pre-producer trace files, and
  second-stage keystore module markers.
- `system/core/init/service.cpp`: M3.3 lifecycle, M3.3 stage-2/stage-3a proc
  trace, and M3.4a transport trace emitters.
- `system/core/init/util.cpp`: marker offset tables, rawdump resolver, and
  first-stage probe logging.
- `system/core/fs_mgr/fs_mgr.cpp`: VDC cryptfs and late-mount probe logging.

Keystore2 instrumentation candidates:

- `system/security/keystore2/Android.bp`: `libtb321fu_keystore2_initarray_marker`
  wiring.
- `system/security/keystore2/src/tb321fu_debug.rs` and
  `src/tb321fu_initarray_marker.c`: metadata/rawdump/earliest-post-exec trace
  emitters.
- `system/security/keystore2/src/keystore2_main.rs`, `globals.rs`,
  `maintenance.rs`, `security_level.rs`, `shared_secret_negotiation.rs`, and
  `utils.rs`: KeyMint retry, operation, maintenance, and shared-secret markers.

Vold instrumentation candidates:

- `system/vold/Tb321fuDebug.h`: shared rawdump/kmsg/metadata trace helpers.
- Vold call sites recorded by the full inventory include VDC client,
  maintenance, EBE, metadata-key, and metadata-crypt marker paths.

Policy candidates:

- `system/sepolicy/private/file_contexts`, `file.te`, `init.te`,
  `keystore.te`, `servicemanager.te`, `shell.te`, and matching test data define
  and permit platform trace files.
- Device vendor sepolicy defines or permits `/dev/tb321fu_kmtrace.log`,
  `/dev/tb321fu_qseecomd_trace.log`, `/mnt/vendor/persist/kmlog`, and related
  vendor trace access.
- M4 entry does not authorize SELinux shrink. Policy removal must follow emitter
  gating/removal and strict-off validation, or move to M5d with explicit human
  approval if it becomes policy shrink.

Device debug helper candidates:

- `device/lenovo/TB321FU/debug/tb321fu_keymint_ready_gate.sh` is a strict-only
  KeyMint readiness gate helper.
- `device/lenovo/TB321FU/debug/tb321fu_stall_watch.sh` is a stall watcher for
  rawdump/kmsg markers.
- `device/lenovo/TB321FU/Android.bp` and `device.mk` wire these helpers into
  the build.

Vendor wrapper candidates:

- `vendor/lenovo/TB321FU/debug/libtb321fu_keymint_trace.cpp` and
  `debug/libtb321fu_qseecomd_trace.cpp` are diagnostic wrappers around vendor
  security processes.
- `vendor/lenovo/TB321FU/Android.bp`,
  `vendor/lenovo/TB321FU/TB321FU-vendor.mk`, and
  `proprietary/vendor/etc/init/hw/init.qti.kernel.rc` contain associated build
  and runtime wiring.
- These are not first-choice M4 removals because they touch vendor security
  process environment and persistent vendor logging paths.

Display/composer diagnostic candidates:

- `vendor/lenovo/TB321FU/debug/libtb321fu_composer_crash_capture.cpp`,
  `debug/tb321fu_composer3_v2_vendor_anchor.cpp`, and
  `proprietary/vendor/etc/init/vendor.qti.hardware.display.composer-service.rc`
  are outside the KeyMint strict-EBE handoff boundary. Keep them for a later
  display/M5 cleanup decision unless a specific M4 batch owns them.

## M4 Scope Exclusions

M4 must not include:

- SELinux policy shrink as an independent goal;
- AVB restoration;
- safe-path or Recovery re-exploration;
- vendor-security behavior changes;
- vendor blob modification;
- `fstab` changes;
- metadata operation or metadata key-state change;
- slot layout, boot-chain topology, or preserved stock-image changes;
- load-bearing strict-off bypass removal;
- broad cleanup outside instrumentation retirement/gating.

## Next M4 Action

Post-M4-entry review completed after this document was written. See:

```text
device/lenovo/TB321FU/documents/20260530_post_m4_entry_milestone_review.md
```

M4.1 has now completed. See:

```text
device/lenovo/TB321FU/documents/20260530_m4.1_boringssl_bootmark_retire.md
```

Post-M4.1 milestone review further split M4.2. See:

```text
device/lenovo/TB321FU/documents/20260530_post_m4.1_milestone_review.md
```

The next action is M4.2a: classification-only review of gated or conditional
diagnostics that touch control flow but should be inert under strict-off.

Recommended constraints for M4.2a:

- classify candidates before editing;
- prefer diagnostics that are gated or conditional but inert under strict-off;
- avoid vendor wrappers, `fstab`, AVB, recovery, slot, metadata, sepolicy shrink,
  and load-bearing strict-off bypasses;
- keep a dormant/restorable strict re-entry harness;
- do not build, flash, reboot, or make implementation changes in M4.2a.

Claude review is optional for low-risk diagnostic-only gating. If Claude quota,
auth, or timeout prevents review, record review unavailability and continue with
the local AGENTS.md flow.

## Not Performed

M4 entry preparation did not perform:

- build;
- flash;
- reboot;
- strict replay;
- wipe, format, or metadata operation;
- slot change;
- image, vendor blob, fstab, AVB, topology, recovery, or safe-path change;
- behavior change;
- instrumentation retirement or gating;
- cleanup.
