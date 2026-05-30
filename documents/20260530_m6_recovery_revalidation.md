# TB321FU M6 read-only Recovery revalidation

## Result

M6 is complete as a read-only slot-B LineageOS Recovery and fastbootd
revalidation milestone, with one documented caveat.

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m6_recovery_revalidation_20260530-115000
```

M6 did not build, flash, wipe, format, mount metadata read-write, alter
recovery, alter fastbootd, alter ramdisk, alter sepolicy, alter AVB/fstab,
alter vendor-security behavior, or modify slot-B image contents.

M6 temporarily changed the active slot to `b` to boot the preserved slot-B
Recovery and restored the active slot to `a` before exit.

Next milestone: M5 cleanup/hygiene lanes, with M6 now satisfied as the
precondition for any recovery-shared, AVB, safe-path, or vendor-security work.

## Entry State

M4.3 was complete and committed:

```text
device/lenovo/TB321FU/documents/20260530_m4.3_bypass_audit_freeze.md
```

Initial target state, captured from `HA2C5K1V`:

```text
adb_state=device
slot=_a
bootmode=unknown
sys.boot_completed=1
lineage=23.2-20260528-UNOFFICIAL-TB321FU
verifiedbootstate=orange
```

Initial security service presence included:

```text
android.hardware.security.keymint.IKeyMintDevice/default
android.hardware.security.keymint.IKeyMintDevice/strongbox
android.service.gatekeeper.IGateKeeperService
android.system.keystore2.IKeystoreService/default
```

Bootloader precheck:

```text
product: kirby
current-slot: a
slot-unbootable:a: no
slot-unbootable:b: no
```

Another fastboot device was visible during the run, so all device operations
used explicit serial selection:

```text
adb -s HA2C5K1V ...
fastboot -s HA2C5K1V ...
```

## Slot-B Recovery Revalidation

The active slot was set to `b`, then recovery was booted.

Recovery ADB returned within the bounded wait:

```text
adb_state=recovery
slot=_b
bootmode=unknown
lineage=23.2-20260524-UNOFFICIAL-TB321FU
verifiedbootstate=orange
product=TB321FU
recovery_api=36
```

Recovery identity and evidence checks:

```text
/etc/recovery.fstab present
/tmp/recovery.log present and pulled
/sys/fs/pstore empty
/dev/block/by-name/metadata -> /dev/block/sda13
/dev/block/by-name/rawdump -> /dev/block/sda14
```

The recovery fstab header identified the TB321FU LineageOS recovery fstab:

```text
Android fstab for Lenovo LEGION Tab Y700 Gen3 (TB321FU)
SoC: Qualcomm Snapdragon 8 Gen 3 (pineapple / SM8650P)
A/B device with dedicated recovery partition and init_boot.
```

The recovery log recorded recovery USB/ADB properties including:

```text
ro.recovery.usb.adb.pid=D001
ro.recovery.usb.fastboot.pid=4EE0
sys.tb321fu.recovery_usb_boot=1
sys.usb.state=adb
sys.usb.config=adb
sys.usb.controller=a600000.dwc3
```

## Fastbootd Revalidation

The direct recovery-ADB transition to fastbootd was attempted:

```text
adb -s HA2C5K1V reboot fastboot
```

Result:

```text
HA2C5K1V disappeared from both adb and fastboot polling.
Physical bootloader recovery was required.
```

This direct transition is therefore not treated as a reliable recovery action
for future high-risk work.

After physical bootloader recovery, the device was visible as bootloader
fastboot:

```text
product: kirby
current-slot: b
is-userspace: no
```

With slot `b` still active, userspace fastbootd was then verified from the
bootloader:

```text
fastboot -s HA2C5K1V reboot fastboot
is-userspace: yes
current-slot: b
product: TB321FU
```

Fastbootd was then returned to bootloader fastboot:

```text
fastboot -s HA2C5K1V reboot bootloader
is-userspace: no
current-slot: b
```

M6 conclusion for fastbootd:

- slot-B userspace fastbootd is reachable from bootloader fastboot;
- direct `adb reboot fastboot` from Recovery is not reliable on this state;
- future high-risk plans must not depend on the direct Recovery ADB to fastbootd
  transition as the sole fallback path;
- the preserved fallback sequence remains physical bootloader access, slot-B
  Recovery ADB for evidence, and bootloader-mediated fastbootd when needed.

## Restore To Slot-A Baseline

The active slot was restored to `a` and the device was rebooted normally.

Final target state:

```text
slot=_a
bootmode=unknown
sys.boot_completed=1
lineage=23.2-20260528-UNOFFICIAL-TB321FU
verifiedbootstate=orange
```

Final security service presence included:

```text
android.hardware.security.keymint.IKeyMintDevice/default
android.hardware.security.keymint.IKeyMintDevice/strongbox
android.service.gatekeeper.IGateKeeperService
android.system.keystore2.IKeystoreService/default
```

Final core process presence included:

```text
adbd
vold
keystore2
gatekeeperd
surfaceflinger
zygote64
```

No `HA2C5K1V` fastboot device remained visible after slot-A restore. The target
was back in normal ADB `device` state.

## Exit State

M6 exit criteria are satisfied with the caveat above:

- slot-B LineageOS Recovery ADB was revalidated;
- slot-B Recovery identity was confirmed as LineageOS/TB321FU recovery;
- `/tmp/recovery.log` was captured;
- pstore was checked and was empty;
- rawdump and metadata block-node availability were checked read-only;
- slot-B userspace fastbootd was revalidated from bootloader fastboot;
- slot-B image contents were not modified;
- no build, flash, wipe, format, metadata operation, AVB/fstab/topology,
  recovery, fastbootd, ramdisk, recovery-shared sepolicy, or vendor-security
  behavior change was made;
- active slot was restored to `a`;
- slot-A normal boot returned to `sys.boot_completed=1` with KeyMint,
  GateKeeper, and keystore2 services present.

## Future Gate

M5 may start after this milestone.

For future high-risk work:

- M6 no longer blocks entry into M5;
- M5d sepolicy shrink and M5e AVB restoration still require per-item human
  approval and reviewer involvement;
- direct Recovery ADB to fastbootd must not be assumed reliable;
- if fastbootd is required after a bad slot-A boot, use physical bootloader
  recovery first, then bootloader-mediated fastbootd;
- preserve slot-B Recovery as the safe path and do not modify it without a new
  explicit approval gate.

## External Review

Claude review is recorded in:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m6_recovery_revalidation_20260530-115000/claude_review.txt
```

Claude returned rc 0 and reported no blockers for M6 closure.
