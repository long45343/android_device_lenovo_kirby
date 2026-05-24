# TB321FU M2b h52 watcher source cleanup

Date: 2026-05-24

Target device: Lenovo TB321FU (`kirby`)

Required serial: `HA2C5K1V`

## Result

M2b h52 watcher source cleanup is complete, but runtime flash is deferred.

Vendor source commit:

```text
2967f2f TB321FU: remove M2b h52 watcher debug shim
```

Related build hygiene commit:

```text
51c7d1323 TB321FU: keep USB helpers recovery-build clean
```

Verdict:

```text
tb321fu_h52_watcher is removable DX in source, but vendor.img runtime rollout must wait for a coherent top-level vbmeta_a batch.
```

## Scope

Removed from the vendor build:

```text
vendor/lenovo/TB321FU/debug/tb321fu_h52_watcher.cpp
vendor/lenovo/TB321FU/debug/tb321fu_h52_watcher.rc
vendor/lenovo/TB321FU/Android.bp cc_binary tb321fu_h52_watcher
vendor/lenovo/TB321FU/TB321FU-vendor.mk PRODUCT_PACKAGES entry
```

Preserved:

```text
libtb321fu_qseecomd_trace
libtb321fu_keymint_trace
libtb321fu_composer_crash_capture
tb321fu_composer3_v2_vendor_anchor
all device/vendor functional security and display wiring
device sepolicy for this watcher, pending a later sepolicy-only cleanup
slot-B recovery path
userdata and metadata contents
boot/init_boot/vendor_boot/dtbo/odm/top-level vbmeta runtime images
```

`libtb321fu_qseecomd_trace` was excluded because `system/core/init` and vendor
init still reference the trace library/path. Removing it would not be an
isolated DX cleanup.

## Evidence directory

Persistent artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m2b_h52_watcher_source_cleanup_20260524-192200
```

Important files:

```text
diff_vendor_h52_watcher_removed.patch
diff_system_core_init_maybe_unused.patch
vendorimage_build_success.log
check_boot_chain.txt
vendor_image_hash.txt
static_absence_check.txt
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

Post-build static checks:

```text
out/target/product/TB321FU/vendor/bin/tb321fu_h52_watcher absent
out/target/product/TB321FU/vendor/etc/init/tb321fu_h52_watcher.rc absent
```

New vendor image hash:

```text
8130e1f2c918d2977bdb796b831d69c3212d1986f8211b94f8303f09b24fad8a  out/target/product/TB321FU/vendor.img
```

Boot-chain check summary:

```text
SUMMARY failures=0 warnings=0 checks=avb-metadata,baseline-hashes,board-config,build-outputs,kernel-config,partition-probe
```

## Runtime flash decision

The changed artifact is `vendor.img`. On TB321FU, `vendor` is described by the
top-level `vbmeta_a`, not by `vbmeta_system_a`. Therefore a standalone
`vendor_a` flash would risk a descriptor/hash mismatch.

Reviewed decision:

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
Fold this source cleanup into the next reviewer-approved Phase3 vendor/AVB batch that already has a reason to regenerate and flash top-level vbmeta_a.
```

## Safety and next gate

This source cleanup is low-risk because it removes only a standalone
vendor-private diagnostic watcher from future vendor builds. The runtime image
was not flashed, so slot B, userdata, metadata, static boot-chain images, and
top-level `vbmeta_a` on the device remain unchanged.

Remaining M2b diagnostic cleanup candidates are gated by M3 evidence or AVB
scope:

```text
qseecomd/keymint traces: keep until KeyMint/FBE failure boundary is closed
composer crash capture/anchor: keep until display/composer failure boundary is closed
servicemanager/security registration probes: keep until M3 security-service evidence is sufficient
fs_mgr/vold/keystore2/init rawdump/kmsg/pmsg probes: keep because they are still active evidence channels
tombstoned/init/sepolicy crash cleanup: blocked until split smaller than the failed broad batch
```
