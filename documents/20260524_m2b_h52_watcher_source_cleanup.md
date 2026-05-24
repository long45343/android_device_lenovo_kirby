# TB321FU M2b h52 watcher source cleanup

Date: 2026-05-24

Target device: Lenovo TB321FU (`kirby`)

Required serial: `HA2C5K1V`

## Result

M2b h52 watcher source cleanup and explicit runtime rollout are complete.

Vendor source commit:

```text
2967f2f TB321FU: remove M2b h52 watcher debug shim
```

Related build hygiene commit:

```text
51c7d1323 TB321FU: keep USB helpers recovery-build clean
```

Updated verdict:

```text
tb321fu_h52_watcher is removable DX and may be rolled out with a coherent slot-A top-level vbmeta_a flash when explicitly authorized.
```

## Scope

Removed from the vendor build:

```text
vendor/lenovo/TB321FU/debug/tb321fu_h52_watcher.cpp
vendor/lenovo/TB321FU/debug/tb321fu_h52_watcher.rc
vendor/lenovo/TB321FU/Android.bp cc_binary tb321fu_h52_watcher
vendor/lenovo/TB321FU/TB321FU-vendor.mk PRODUCT_PACKAGES entry
device/lenovo/TB321FU/sepolicy/vendor/tb321fu_h52_watcher.te
device/lenovo/TB321FU/sepolicy/vendor/file_contexts watcher entry
```

Preserved:

```text
libtb321fu_qseecomd_trace
libtb321fu_keymint_trace
libtb321fu_composer_crash_capture
tb321fu_composer3_v2_vendor_anchor
all device/vendor functional security and display wiring
slot-B recovery path
userdata and metadata contents
slot-B images
```

`libtb321fu_qseecomd_trace` was excluded because `system/core/init` and vendor
init still reference the trace library/path. Removing it would not be an
isolated DX cleanup.

## Evidence directory

Persistent artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m2b_h52_watcher_source_cleanup_20260524-192200
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m2b_h52_runtime_flash_20260524-203400
```

Important files:

```text
diff_vendor_h52_watcher_removed.patch
diff_system_core_init_maybe_unused.patch
vendorimage_build_success.log
check_boot_chain.txt
vendor_image_hash.txt
static_absence_check.txt
phase3_avb_paths.txt
check_boot_chain_phase3.txt
flash_hashes.txt
preflight_adb_state.txt
preflight_fastboot_vars.txt
flash_slot_a_development.log
post_flash_live_state.txt
post_flash_live_state_final.txt
post_flash_process_state.txt
```

## Build result

Built target:

```text
vendorimage
```

Build blocker found and fixed:

```text
system/core/init/init.cpp recovery libinit treated two TB321FU USB helpers as unused.
```

The fix marks the two helper functions `[[maybe_unused]]`. This is compile
hygiene only: they remain used in normal non-recovery init through the existing
late USB polling path.

Post-build static checks before the explicit flash authorization:

```text
out/target/product/TB321FU/vendor/bin/tb321fu_h52_watcher absent
out/target/product/TB321FU/vendor/etc/init/tb321fu_h52_watcher.rc absent
```

Updated vendor image hash after removing the unused watcher sepolicy:

```text
f03c55dae8b339a43c4c2c84a5a3dac04e41948b93f0523b82826da160c0844f  out/target/product/TB321FU/vendor.img
```

Boot-chain check summary:

```text
SUMMARY failures=0 warnings=0 checks=avb-metadata,baseline-hashes,board-config,build-outputs,kernel-config,partition-probe
```

## Runtime flash decision

The changed artifact is `vendor.img`. On TB321FU, `vendor` is described by the
top-level `vbmeta_a`, not by `vbmeta_system_a`. Therefore a standalone
`vendor_a` flash would risk a descriptor/hash mismatch.

Initial reviewed decision before explicit flash authorization:

```text
Do not flash this vendor-side M2b cleanup as a standalone batch.
```

Rejected lanes:

```text
vendor_a only: likely AVB mismatch against top-level vbmeta_a
vendor_a + vbmeta_a: technically coherent, but too much AVB/topology risk for one debug watcher cleanup
larger logical set: unnecessary scope expansion
```

Rollout rule:

```text
Only flash this cleanup as a coherent slot-A vendor/AVB batch that includes top-level vbmeta_a.
```

Flash authorization was later given explicitly. The accepted runtime lane is the
reviewer-approved coherent slot-A development flash path: regenerate Phase 3 AVB
from the current logical images, preserve slot B, and flash the slot-A static
and logical development set without touching userdata or metadata.

Flashed slot-A set:

```text
boot_a
init_boot_a
vendor_boot_a
dtbo_a
vbmeta_a
vbmeta_system_a
odm_a
product_a
system_a
system_ext_a
vendor_a
```

Preserved:

```text
slot B
userdata
metadata
system_dlkm_a
vendor_dlkm_a
```

Phase 3 AVB and vendor hashes:

```text
0849e06fa7c3d63bc11392c2fee186057374cad04484a4c0c50f4733676fafc3  out/target/product/TB321FU/phase3_avb/vbmeta.img
8b07e17091a3c7e1c94d589f6ad8f1f779bcae505e7077eb1d9bc938979362a8  out/target/product/TB321FU/phase3_avb/vbmeta_system.img
f03c55dae8b339a43c4c2c84a5a3dac04e41948b93f0523b82826da160c0844f  out/target/product/TB321FU/vendor.img
```

Post-flash runtime result:

```text
sys.boot_completed=1
ro.boot.slot_suffix=_a
ro.boot.verifiedbootstate=orange
tombstoned=running
gatekeeperd=running
zygote=running
surfaceflinger=running
keystore2=running
vold=running
netd=running
system_server pid present
/dev/block/dm-42 on /data
android.hardware.gatekeeper.IGatekeeper/default present
android.service.gatekeeper.IGateKeeperService present
/vendor/bin/tb321fu_h52_watcher absent
/vendor/etc/init/tb321fu_h52_watcher.rc absent
tb321fu_h52_watcher process absent
```

## Safety and next gate

This cleanup is complete because the source cleanup, matching policy cleanup,
coherent slot-A AVB/runtime flash, and post-flash M1.1-equivalent boot checks all
passed while preserving slot B, userdata, metadata, `system_dlkm_a`, and
`vendor_dlkm_a`.

Remaining M2b diagnostic cleanup candidates are gated by M3 evidence or AVB
scope:

```text
qseecomd/keymint traces: keep until KeyMint/FBE failure boundary is closed
composer crash capture/anchor: keep until display/composer failure boundary is closed
servicemanager/security registration probes: keep until M3 security-service evidence is sufficient
fs_mgr/vold/keystore2/init rawdump/kmsg/pmsg probes: keep because they are still active evidence channels
tombstoned/init/sepolicy crash cleanup: blocked until split smaller than the failed broad batch
```
