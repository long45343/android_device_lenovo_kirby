# TB321FU M5a adbd rawdump sink cleanup

## Result

M5a cleanup has started with the `packages/modules/adb` rawdump sink. This batch
is source/build complete, but it has not been flashed or runtime-validated on the
tablet.

This batch only disables adbd's TB321FU-specific rawdump block-device writes:

```text
packages/modules/adb/daemon/main.cpp
```

It does not complete all M5 cleanup, and it does not make the device tablet-ready.
Display/HWC/UI readiness remains a separate future milestone.

## Scope

Removed from `daemon/main.cpp`:

- rawdump block-device open/write path;
- `/dev/block/by-name/rawdump` and `/dev/block/sda14` probe targets;
- `BLKGETSIZE64` size check;
- hashed rawdump offset helper;
- `adb_pwrite()`/`fsync()` rawdump probe writer;
- now-unused `fcntl.h`, `linux/fs.h`, and `sys/ioctl.h` includes.

Preserved:

- `sys.usb.ffs.ready` ordering in `daemon/usb_ffs.cpp`;
- `sys.usb.ffs.tb321fu.marker=ADBD_USB_FFS_READY_SET`;
- USB endpoint open and descriptor flow;
- `adb root` / G-ROOT behavior in `root/adbroot_service.cpp`;
- adbd kmsg/log diagnostic markers via `TB321FU_FRESH_DIAG`;
- early trace fd byte markers;
- the weak no-op `WriteTb321fuAdbdProbe()` fallback in `daemon/usb_ffs.cpp`;
- slot-B LineageOS Recovery safe path;
- fstab, AVB topology, ramdisk, recovery, fastbootd, sepolicy, vendor blobs, and
  vendor-security behavior.

`WriteTb321fuAdbdProbe()` is intentionally left as a no-op so existing adbd and
USB FFS call sites remain compile-stable while rawdump side effects are removed.

## Verification

Direct search after the edit found no adbd rawdump block-device sink left in the
edited adbd files:

```text
rg -n "TB321FU_RAWDUMP_PROBE|/dev/block/by-name/rawdump|/dev/block/sda14|BLKGETSIZE64|TryWriteTb321fuAdbdProbe|GetTb321fuAdbdProbeOffset" \
  packages/modules/adb/daemon/main.cpp \
  packages/modules/adb/daemon/usb_ffs.cpp
```

Result: no matches.

The first plain module build attempt failed during Soong graph generation because
the current workspace still has known CTS/MTS defaults missing:

```text
source build/envsetup.sh
lunch lineage_TB321FU-bp2a-userdebug
m adbd adbd.recovery
```

Representative unrelated errors:

```text
"StatsdAtomStormApp" depends on undefined module "cts_defaults"
"NetworkSecurityUnitTests" depends on undefined module "mts-target-sdk-version-current"
```

The build was rerun using the workspace's known missing-dependency mode:

```text
source build/envsetup.sh
lunch lineage_TB321FU-bp2a-userdebug
ALLOW_MISSING_DEPENDENCIES=true m adbd adbd.recovery
```

Result:

```text
#### build completed successfully (07:56 (mm:ss)) ####
```

The successful build compiled and installed:

```text
out/target/product/TB321FU/apex/com.android.adbd/bin/adbd
out/target/product/TB321FU/recovery/root/system/bin/adbd
```

Claude external review was available and returned rc `0`. Verdict: clear to
commit as source/build complete with runtime validation pending. No M5d/M5e or
high-risk boundary was identified. Claude noted that the forward declaration for
`WriteTb321fuAdbdProbe()` is now only a future tidy candidate, not a blocker.

## Runtime Status

No image was flashed. No device reboot was performed. No slot was changed. No
userdata or metadata operation was performed.

Because this batch was not flashed, M5a runtime closure remains pending. A future
runtime validation must explicitly check the strict-off boot baseline and ADB
transport after flashing the relevant image/APEX path.

## Next Step

Continue M5 with either:

- M5a runtime validation for this adbd rawdump sink cleanup; or
- another medium-risk M5a/M5b/M5c cleanup batch that avoids the high-risk
  approval-gated areas.

M5d SELinux/sepolicy shrink and M5e AVB restoration remain approval-gated and
must not be batched with this cleanup.
