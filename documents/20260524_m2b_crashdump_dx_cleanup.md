# TB321FU M2b crash_dump DX cleanup

Date: 2026-05-24

Target device: Lenovo TB321FU (`kirby`)

Required serial: `HA2C5K1V`

## Result

M2b crash_dump-only diagnostic cleanup is complete.

Source commit:

```text
4e1371154 TB321FU: complete M2b crash_dump DX cleanup
```

Verdict:

```text
The debuggerd crash_dump TB321FU_CRASH_DUMP_SIGNAL kmsg marker is removable DX.
```

This is a deliberately narrow M2b batch. A broader crash/tombstone cleanup that
also touched tombstoned metadata paths, init metadata directory setup, and
matching sepolicy was not accepted as a coherent safe batch because slot-A did
not return to normal boot after the flash. That broader cleanup remains blocked
pending a smaller subsystem split and reviewer pass.

## Scope

Removed from `system/core/debuggerd/crash_dump.cpp`:

```text
Tb321fuBootmark()
Tb321fuRegisterValue()
TB321FU_CRASH_DUMP_SIGNAL pid/tid/signo/code/fault/pc/lr/sp kmsg emission
```

Preserved in this M2b batch:

```text
system/core/debuggerd/tombstoned/tombstoned.cpp metadata tombstone override
system/core/rootdir/init.rc /metadata/tb321fu_tombstones setup
system/sepolicy TB321FU metadata tombstone/ANR labels and allows
all LB and BP rows from the M2a classification
slot-B recovery path
userdata and metadata contents
boot/init_boot/vendor_boot/dtbo/vendor/odm/top-level vbmeta images
```

## Evidence directory

Persistent artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m2b_crashdump_dx_20260524-184000
```

Important files:

```text
diff_system_core_crash_dump_marker_removed.patch
check_boot_chain.txt
avb_paths.txt
flashed_image_hashes.txt
live_state_after_flash.txt
```

## Build and flash

Built target set:

```text
crash_dump systemimage
```

AVB/image coherence was maintained by regenerating the Phase 3 AVB bundle:

```text
device/lenovo/TB321FU/tools/generate_tb321fu_phase3_avb.sh --logical-source current
python3 tools/tb321fu/check_boot_chain.py --checks all --avb-dir out/target/product/TB321FU/phase3_avb
```

Boot-chain check summary:

```text
SUMMARY failures=0 warnings=0 checks=avb-metadata,baseline-hashes,board-config,build-outputs,kernel-config,partition-probe
```

Flashed slot-A logical set:

```text
fastboot -s HA2C5K1V flash product_a out/target/product/TB321FU/product.img
fastboot -s HA2C5K1V flash system_ext_a out/target/product/TB321FU/system_ext.img
fastboot -s HA2C5K1V flash system_a out/target/product/TB321FU/system.img
fastboot -s HA2C5K1V flash vbmeta_system_a out/target/product/TB321FU/phase3_avb/vbmeta_system.img
```

No slot-B, userdata, metadata, boot-chain static image, top-level `vbmeta_a`,
vendor, or odm partition was flashed.

Flashed image hashes:

```text
5b265d3d331c776096d892c20164a74e4d79d903beb21ab22453fecf16783d3c  out/target/product/TB321FU/system.img
19999caf67fe0fa8e9a87ba04c1bf79c99dccf9397c540a67dc0bae086169fe5  out/target/product/TB321FU/product.img
a4878c0d1e849658494465566963c721859d754875677d4561a3271b7d8626e9  out/target/product/TB321FU/system_ext.img
8b07e17091a3c7e1c94d589f6ad8f1f779bcae505e7077eb1d9bc938979362a8  out/target/product/TB321FU/phase3_avb/vbmeta_system.img
```

## Runtime result

Post-flash live state:

```text
sys.boot_completed=1
ro.boot.slot_suffix=_a
init.svc.tombstoned=running
init.svc.gatekeeperd=running
/dev/block/dm-42 on /data
android.hardware.gatekeeper.IGatekeeper/default present
android.service.gatekeeper.IGateKeeperService present
```

The runtime `crash_dump64` binary no longer contains
`TB321FU_CRASH_DUMP_SIGNAL`.

## Safety and next gate

This batch is low-risk because it removes only a userspace diagnostic kmsg
emission from `crash_dump`; it does not alter boot chain, AVB topology, fstab,
mount ordering, service ordering, sepolicy, userdata, metadata, or slot-B.

Next M2b work should not retry the previous broad crash/tombstone batch as-is.
Continue with one isolated DX group at a time, preserving the M2a rule that no
`LB` or `BP` row is removed in M2b.
