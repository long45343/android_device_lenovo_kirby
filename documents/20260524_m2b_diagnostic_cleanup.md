# TB321FU M2b diagnostic cleanup

Date: 2026-05-24

Target device: Lenovo TB321FU (`kirby`)

Required serial: `HA2C5K1V`

## Result

M2b is complete for the safe diagnostic-cleanup scope selected after M2a.

M2b removed two diagnostic-only (`DX`) surfaces:

```text
system/core debuggerd crash_dump TB321FU_CRASH_DUMP_SIGNAL marker
vendor tb321fu_h52_watcher standalone diagnostic watcher and its unused policy
```

M2b did not remove any M2a `LB` load-bearing or `BP` bypass rows.

## Commits

Repository-only readers should start from the explicit completion commit:

```text
device/lenovo/TB321FU bfc2ee2 TB321FU: complete M2b diagnostic cleanup
```

M2b implementation commits:

```text
system/core             4e1371154 TB321FU: complete M2b crash_dump DX cleanup
system/core             51c7d1323 TB321FU: keep USB helpers recovery-build clean
vendor/lenovo/TB321FU   2967f2f  TB321FU: remove M2b h52 watcher debug shim
device/lenovo/TB321FU   8e109b7  TB321FU: document M2b crash_dump DX cleanup
device/lenovo/TB321FU   2e5cf01  TB321FU: document M2b h52 watcher source cleanup
device/lenovo/TB321FU   01e6448  TB321FU: remove M2b h52 watcher policy
device/lenovo/TB321FU   5f66534  TB321FU: record M2b h52 runtime rollout
```

Supporting detailed documents:

```text
device/lenovo/TB321FU/documents/20260524_m2a_classification.md
device/lenovo/TB321FU/documents/20260524_m2b_crashdump_dx_cleanup.md
device/lenovo/TB321FU/documents/20260524_m2b_h52_watcher_source_cleanup.md
```

## M2b entry rules from M2a

M2b was constrained by the M2a `LB` / `DX` / `BP` classification:

| Class | M2b handling |
|---|---|
| `LB` | Do not remove. Current boot depends on it. |
| `DX` | May remove or gate only in coherent, validated batches. |
| `BP` | Do not clean up in M2b; defer to M3 or later. |

Hard M2b preservation rules:

```text
gatekeeperd post-mount replay remains LB
deferred late mount remains LB
USB/ADB readiness gating remains LB
G-ROOT adbroot bypass remains BP
KeyMint/FBE/vdc/init_user0 bypasses remain BP
audio/soundtrigger bypasses remain BP
AVB/vbmeta_system verification bypass remains BP
functional device/vendor security and display wiring remains in place
slot-B recovery path remains preserved
userdata and metadata are not wiped or formatted
```

## Batch 0: broad crash/tombstone cleanup rejected

The first attempted M2b cleanup was intentionally reverted.

Rejected scope:

```text
crash_dump marker cleanup
tombstoned metadata directory override cleanup
init /metadata/tb321fu_tombstones setup cleanup
matching system sepolicy cleanup
```

Reason:

```text
The broad batch did not return slot A to normal boot even after coherent logical image and vbmeta_system flashes.
```

Outcome:

```text
Treat broad crash/tombstone/init/sepolicy cleanup as blocked.
Do not retry it as one batch.
Split smaller and re-review before any future attempt.
```

## Batch 1: crash_dump marker cleanup

Removed from `system/core/debuggerd/crash_dump.cpp`:

```text
Tb321fuBootmark()
Tb321fuRegisterValue()
TB321FU_CRASH_DUMP_SIGNAL pid/tid/signo/code/fault/pc/lr/sp kmsg emission
```

Preserved:

```text
tombstoned metadata override
/metadata/tb321fu_tombstones init setup
matching tombstone/ANR sepolicy
all M2a LB and BP rows
slot B
userdata
metadata
boot/init_boot/vendor_boot/dtbo/vendor/odm/top-level vbmeta runtime images
```

Build:

```text
crash_dump systemimage
```

AVB/image coherence:

```text
device/lenovo/TB321FU/tools/generate_tb321fu_phase3_avb.sh --logical-source current
python3 tools/tb321fu/check_boot_chain.py --checks all --avb-dir out/target/product/TB321FU/phase3_avb
SUMMARY failures=0 warnings=0 checks=avb-metadata,baseline-hashes,board-config,build-outputs,kernel-config,partition-probe
```

Flashed slot-A logical set:

```text
product_a
system_ext_a
system_a
vbmeta_system_a
```

Flashed image hashes:

```text
5b265d3d331c776096d892c20164a74e4d79d903beb21ab22453fecf16783d3c  out/target/product/TB321FU/system.img
19999caf67fe0fa8e9a87ba04c1bf79c99dccf9397c540a67dc0bae086169fe5  out/target/product/TB321FU/product.img
a4878c0d1e849658494465566963c721859d754875677d4561a3271b7d8626e9  out/target/product/TB321FU/system_ext.img
8b07e17091a3c7e1c94d589f6ad8f1f779bcae505e7077eb1d9bc938979362a8  out/target/product/TB321FU/phase3_avb/vbmeta_system.img
```

Post-flash result:

```text
sys.boot_completed=1
ro.boot.slot_suffix=_a
tombstoned=running
gatekeeperd=running
/dev/block/dm-42 on /data
android.hardware.gatekeeper.IGatekeeper/default present
android.service.gatekeeper.IGateKeeperService present
runtime crash_dump64 no longer contains TB321FU_CRASH_DUMP_SIGNAL
```

## Batch 2: h52 watcher cleanup

Removed from future vendor builds and runtime:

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
functional vendor security/display wiring
slot B
userdata
metadata
system_dlkm_a
vendor_dlkm_a
```

`libtb321fu_qseecomd_trace` was deliberately not removed because
`system/core/init` and vendor init still reference the trace library/path.

Build:

```text
vendorimage
```

Build hygiene fix:

```text
system/core/init/init.cpp
```

Two TB321FU USB helper functions were marked `[[maybe_unused]]` so recovery
`libinit` builds during vendorimage refresh. This does not change normal
non-recovery init behavior; the helpers remain used by the existing late USB
polling path.

Static result:

```text
out/target/product/TB321FU/vendor/bin/tb321fu_h52_watcher absent
out/target/product/TB321FU/vendor/etc/init/tb321fu_h52_watcher.rc absent
vendor image strings for tb321fu_h52_watcher absent
```

Vendor image hash:

```text
f03c55dae8b339a43c4c2c84a5a3dac04e41948b93f0523b82826da160c0844f  out/target/product/TB321FU/vendor.img
```

## H52 runtime flash

`vendor.img` is covered by top-level `vbmeta_a`, not `vbmeta_system_a`.
Therefore M2b did not use a `vendor_a`-only flash.

After explicit flash authorization, M2b used the reviewer-approved coherent
slot-A development flash path:

```text
device/lenovo/TB321FU/tools/generate_tb321fu_phase3_avb.sh --logical-source current
device/lenovo/TB321FU/tools/flash_tb321fu_slot_a_development.sh --serial HA2C5K1V --product-out out/target/product/TB321FU --stock-work-dir /tmp/tb321fu_stock_full_rom
```

Preflight slot state:

```text
current-slot: a
slot-count: 2
slot-unbootable:a: no
slot-unbootable:b: no
```

Phase 3 AVB hashes:

```text
0849e06fa7c3d63bc11392c2fee186057374cad04484a4c0c50f4733676fafc3  out/target/product/TB321FU/phase3_avb/vbmeta.img
8b07e17091a3c7e1c94d589f6ad8f1f779bcae505e7077eb1d9bc938979362a8  out/target/product/TB321FU/phase3_avb/vbmeta_system.img
```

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

Preserved during runtime flash:

```text
slot B
userdata
metadata
system_dlkm_a
vendor_dlkm_a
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

## Evidence directories

Persistent artifact directories:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m2b_crashdump_dx_20260524-184000
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m2b_h52_watcher_source_cleanup_20260524-192200
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m2b_h52_runtime_flash_20260524-203400
```

Important evidence files:

```text
diff_system_core_crash_dump_marker_removed.patch
diff_vendor_h52_watcher_removed.patch
diff_system_core_init_maybe_unused.patch
vendorimage_build_success.log
check_boot_chain.txt
check_boot_chain_phase3.txt
flash_hashes.txt
preflight_adb_state.txt
preflight_fastboot_vars.txt
flash_slot_a_development.log
live_state_after_flash.txt
post_flash_live_state.txt
post_flash_live_state_final.txt
post_flash_process_state.txt
```

## M2b completion boundary

M2b is complete because:

```text
only reviewed DX surfaces were removed
all M2a LB and BP rows were preserved
crash_dump cleanup was built, flashed, and boot-validated
h52 watcher cleanup and policy cleanup were built, coherently flashed, and boot-validated
slot B recovery path was preserved
userdata and metadata were not wiped or formatted
system_dlkm_a and vendor_dlkm_a were preserved during the vendor/AVB rollout
post-flash slot A reached sys.boot_completed=1
GateKeeper, tombstoned, /data, and core services remained healthy
removed runtime artifacts are absent
```

Remaining diagnostic surfaces are intentionally not M2b work unless a later
milestone supplies new evidence or a narrower reviewed batch:

```text
qseecomd/keymint traces
composer crash capture and composer anchor
servicemanager/security registration probes
fs_mgr/vold/keystore2/init rawdump/kmsg/pmsg probes
tombstoned metadata path and related init/sepolicy cleanup
```

The tombstoned/init/sepolicy crash cleanup is specifically blocked by the failed
broad batch and must not be retried without splitting smaller and reviewing again.
