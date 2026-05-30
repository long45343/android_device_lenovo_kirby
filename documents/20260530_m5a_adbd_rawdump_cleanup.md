# TB321FU M5a adbd rawdump cleanup

## Result

M5a cleanup has started with the `packages/modules/adb` rawdump probe path. This
batch is source/build complete through rawdump sink and no-op call-site cleanup,
but it has not been flashed or runtime-validated on the tablet.

This batch removes adbd's TB321FU-specific rawdump block-device writes and the
now-unused no-op rawdump probe call sites:

```text
packages/modules/adb/daemon/main.cpp
packages/modules/adb/daemon/usb_ffs.cpp
```

It does not complete all M5 cleanup, and it does not make the device tablet-ready.
Display/HWC/UI readiness remains a separate future milestone.

## Scope

Initial sink cleanup removed from `daemon/main.cpp`:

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
- slot-B LineageOS Recovery safe path;
- fstab, AVB topology, ramdisk, recovery, fastbootd, sepolicy, vendor blobs, and
  vendor-security behavior.

Follow-up call-site cleanup removed:

- `WriteTb321fuAdbdProbe()` declaration and no-op definition from
  `daemon/main.cpp`;
- the weak no-op `WriteTb321fuAdbdProbe()` fallback from `daemon/usb_ffs.cpp`;
- no-op `WriteTb321fuAdbdProbe(...)` calls around USB FFS endpoint open,
  descriptor/string writes, and ready marker property results;
- the now-unused `<string>` include from `daemon/usb_ffs.cpp`.

`TB321FU_FRESH_DIAG` log markers and early trace fd byte markers remain in
`daemon/main.cpp`. The USB FFS ready and TB321FU marker properties are still set
after bulk endpoint open.

## Verification

Direct search after the edit found no adbd rawdump block-device sink left in the
edited adbd files:

```text
rg -n "TB321FU_RAWDUMP_PROBE|/dev/block/by-name/rawdump|/dev/block/sda14|BLKGETSIZE64|TryWriteTb321fuAdbdProbe|GetTb321fuAdbdProbeOffset" \
  packages/modules/adb/daemon/main.cpp \
  packages/modules/adb/daemon/usb_ffs.cpp
```

Result: no matches.

After the follow-up call-site cleanup, a full `packages/modules/adb` sweep found
no remaining rawdump probe symbol or USB FFS rawdump marker:

```text
rg -n "WriteTb321fuAdbdProbe|ADBD_FFS_|TB321FU_RAWDUMP_PROBE|/dev/block/by-name/rawdump|/dev/block/sda14|BLKGETSIZE64" \
  packages/modules/adb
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

The follow-up call-site cleanup was then built with:

```text
source build/envsetup.sh
lunch lineage_TB321FU-bp2a-userdebug
ALLOW_MISSING_DEPENDENCIES=true m adbd adbd.recovery
```

Result:

```text
#### build completed successfully (13 seconds) ####
```

Initial Claude external review for the rawdump sink no-op batch returned rc `0`
with no blockers. Follow-up Claude review for no-op call-site cleanup also
returned rc `0`. Verdict: clear to commit as source/build complete with runtime
validation pending. No M5d/M5e or high-risk boundary was identified.

Claude requested a direct check for remaining `std::string` usage in
`daemon/usb_ffs.cpp` after the `<string>` include removal. The check found only
plain "string" comments/type names from USB descriptor structures, not
`std::string` usage.

## Runtime Status

No image was flashed. No device reboot was performed. No slot was changed. No
userdata or metadata operation was performed.

Because this batch was not flashed, M5a runtime closure remains pending. A future
runtime validation must explicitly check the strict-off boot baseline and ADB
transport after flashing the relevant image/APEX path.

## Next Step

Continue M5 with either:

- M5a runtime validation for this adbd rawdump cleanup; or
- another medium-risk M5a/M5b/M5c cleanup batch that avoids the high-risk
  approval-gated areas.

M5d SELinux/sepolicy shrink and M5e AVB restoration remain approval-gated and
must not be batched with this cleanup.
