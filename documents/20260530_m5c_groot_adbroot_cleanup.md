# TB321FU M5c G-ROOT adbroot cleanup

Date: 2026-05-30

Device: Lenovo TB321FU (`kirby`)

Status: source/build complete; runtime validation pending.

## Scope

M5c removes the temporary G-ROOT adbroot default-enable bypass from source and
device properties only.

Changed files:

```text
packages/modules/adb/root/adbroot_service.cpp
device/lenovo/TB321FU/vendor.prop
```

No image was flashed. No reboot was performed.

## Removed bypass

`ADBRootService` no longer initializes `enabled_` from:

```text
persist.service.adb.enable
```

The constructor now starts with `enabled_(false)`, matching the standard
non-root default until a supported persisted adbroot state overrides it.

The device property was also removed from `vendor.prop`:

```text
persist.service.adb.enable=1
```

This retires the bring-up behavior where debuggable builds defaulted to root
ADB without an operator-selected root state.

## Preserved behavior

The following paths remain intact:

```text
/data/adbroot/enabled
adb_root
adbd
adbd.recovery
persist.sys.usb.config=adb
slot-B LineageOS Recovery safe path
```

`/data/adbroot/enabled` is still read by `ADBRootService` and remains the
persisted Settings-controlled override path. USB transport configuration is not
changed by this cleanup.

## Verification

Build command:

```bash
source build/envsetup.sh
lunch lineage_TB321FU-bp4a-userdebug
ALLOW_MISSING_DEPENDENCIES=true SOONG_ALLOW_MISSING_DEPENDENCIES=true m adb_root adbd adbd.recovery vendorimage
```

Result:

```text
#### build completed successfully (14:25 (mm:ss)) ####
```

Static checks:

```bash
rg -n "persist.service.adb.enable|G-ROOT|enable root ADB unconditionally" \
  packages/modules/adb/root/adbroot_service.cpp \
  device/lenovo/TB321FU/vendor.prop
git -C packages/modules/adb diff --check
git -C device/lenovo/TB321FU diff --check
```

Results:

```text
No remaining target strings in the changed source/property files.
packages/modules/adb diff --check: pass
device/lenovo/TB321FU diff --check: pass
```

Claude external review:

```text
exit 0
No build blockers, no protected-path violations, no safety concerns.
Runtime caveat: fresh/default boots now start with non-root adb until the
Settings-controlled /data/adbroot/enabled path or an equivalent operator path is
validated.
```

## Runtime caveat

M5c was not flashed and was not runtime-tested. A fresh boot without an existing
`/data/adbroot/enabled` file is expected to default to non-root ADB. Do not
treat the G-ROOT bypass as runtime-retired until the operator can regain
`adb root` through Settings or another supported path without losing USB
transport.

M5a, M5b, and M5c all still require strict-off runtime validation.

## Safety

M5c did not touch:

```text
flash state
reboot state
slot state
userdata
metadata
metadata key state
AVB / boot-chain topology
fstab
SELinux / sepolicy
vendor-security blobs or service wiring
slot-B Recovery image contents
```
