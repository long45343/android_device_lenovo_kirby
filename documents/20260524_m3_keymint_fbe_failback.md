# TB321FU M3 KeyMint/FBE failback record

## Result

M3 did not graduate the real KeyMint/FBE path. Removing the userdebug
`ro.debuggable` auto-bypass from the `vdc keymaster earlyBootEnded` and
`keystore.module_hash.sent` gates reproducibly caused transport-silent boot.

M3 is closed at the failback boundary:

- slot-A boots again with the debuggable bypass restored
- real-path markers remain in `init` for the next diagnostic attempt
- fresh-data skeleton gaps found during Stock ROM to LineageOS recovery are
  replayed by the TB321FU post-mount data-prep block
- slot-B LineageOS Recovery remains the safe path

## Scope

Changed code is limited to `system/core` userspace/init behavior.

No fstab, AVB topology, slot layout, preserved stock image, kernel, or vendor
KeyMint blob selection was changed for the final failback state.

## Real-path attempt

The first M3 target was `system/core/init/builtins.cpp`.

The attempted strictification removed the automatic userdebug skip from:

- `ShouldSkipTb321fuVdcEarlyBootEndedExec()`
- `ShouldSkipTb321fuKeystoreModuleWait()`

The explicit boot-property escapes were preserved:

- `ro.boot.tb321fu.skip_vdc_early_boot_ended=1`
- `ro.boot.tb321fu.skip_keystore_module_wait=1`

The strict build was flashed to slot A as `system_a` plus matching
`vbmeta_system_a`. After reboot, neither adb nor fastboot transport appeared
within the 60 second transport rule, and a later transport poll also stayed
silent. The device was recovered manually to bootloader fastboot, then slot A
was restored to the failback build.

## Markers kept for the next M3 iteration

The final source keeps extra markers without exercising the real path on
userdebug builds:

- `VDC_EBE_EXEC_REAL_ENTER`
- `VDC_EBE_EXEC_REAL_OK`
- `VDC_EBE_EXEC_REAL_FAIL code=%d status=%d`
- `SECOND_STAGE_KEYSTORE_MODULE_WAIT_REAL_ENTER`

With the failback active, runtime evidence shows:

- `VDC_EBE_EXEC_BYPASS`
- `SECOND_STAGE_KEYSTORE_MODULE_WAIT_BYPASS`

This preserves observability for the next smaller real-path diagnostic batch
without leaving slot A in a transport-silent state.

## Stock-to-Lineage recovery findings

After returning from Stock ROM, slot-A LineageOS recovery required the
documented repair order:

1. `userdata` recreation after `userdata-invalid` evidence
2. metadata encryption key-state removal only after `init_user0_failed=1`
3. framework boot skeleton repair after `/data` mounted and `init_user0_failed=0`

The final system image persists the framework skeleton repairs in the
TB321FU post-mount data-prep replay block:

- `/data/misc/adb 02750 system shell`
- `/data/misc/apexdata/com.android.tethering 0771 system system`
- `/data/misc/apexdata/com.android.tethering/netstats 0770 system system`
- `/data/misc/bootstat 0700 system log`
- `/data/misc/user 0771 root root`

These entries are intentionally limited to the TB321FU replay block, not the
common `post-fs-data` path.

## Final flashed state

Final slot-A failback flash:

- flashed: `vbmeta_system_a`, `system_a`
- preserved: slot B, userdata, metadata, top-level `vbmeta_a`, boot images,
  vendor images, dlkm images, and stock-preserved images

Final runtime state:

- `sys.boot_completed=1`
- `ro.boot.slot_suffix=_a`
- `/data` mounted on `dm-42`
- `sys.tb321fu.init_user0_failed=0`
- `sys.bootstat.first_boot_completed=1`
- `gatekeeperd`, `keystore2`, and `vold` running
- framework KeyMint and GateKeeper services registered
- `/data/misc/adb`, `/data/misc/bootstat`, `/data/misc/user`, and tethering
  netstats directories have the expected owner, mode, and SELinux label

## Evidence

Session artifact directories:

- `files/m3_userdata_repair_20260525-005200`
- `files/m3_metadata_repair_20260525-011500`
- `files/m3_adbdata_repair_20260525-013000`
- `files/m3_skeleton_persist_20260525-013800`
- `files/m3_bootstat_skeleton_flash_20260525-014500`
- `files/m3_realpath_retry_20260525-015000`
- `files/m3_final_failback_flash_20260525-020000`

The final boot-chain check for the failback image reported:

```text
SUMMARY failures=0 warnings=0 checks=avb-metadata,baseline-hashes,board-config,build-outputs,kernel-config,partition-probe
```

## Next boundary

The post-M3 plan is:

1. M3.1: freeze the final failback fixed point and classify the new post-mount
   skeleton dirs as load-bearing.
2. M3.1b: capture read-only stock-side KeyMint/init ordering for
   `earlyBootEnded` and `keystore.module_hash.sent`.
3. M3.2-pre: establish transport liveness on the frozen failback image set with
   bypasses intact.
4. M3.2: exercise one boot-property-controlled real gate per boot.

The next KeyMint/FBE milestone must not remove both userdebug skips as a single
action. If a single-gate attempt causes more than 60 seconds of transport
silence, fail back, preserve pstore/rawdump/minidump evidence, and require
review before any retry.
