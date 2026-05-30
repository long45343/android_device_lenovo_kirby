# TB321FU M5b audio/soundtrigger cleanup

Date: 2026-05-30

Milestone: M5b

Status: source/build complete; runtime validation pending

Risk: medium

## Scope

M5b removes TB321FU-specific audio and SoundTrigger bring-up bypasses from
`frameworks/base` only. This is a source/build cleanup batch on the strict-off
baseline.

No flash, reboot, slot change, userdata wipe, metadata format, metadata key-state
change, recovery change, AVB change, `fstab` change, vendor-security change,
vendor blob change, or SELinux/sepolicy shrink was performed.

## Source changes

The cleanup removed the TB321FU product-gated skip paths from:

- `frameworks/base/services/core/java/com/android/server/audio/AudioDeviceBroker.java`
- `frameworks/base/services/core/java/com/android/server/audio/AudioService.java`
- `frameworks/base/services/core/java/com/android/server/pm/BackgroundUserSoundNotifier.java`
- `frameworks/base/services/java/com/android/server/SystemServer.java`
- `frameworks/base/services/voiceinteraction/java/com/android/server/soundtrigger_middleware/DefaultHalFactory.java`

Restored normal code paths:

- early audio HAL state synchronization and product-strategy initialization;
- AudioService constructor, persisted-setting, restart, low-RAM, call-screening,
  absolute-volume, RTT, dock, surround, mono, and balance synchronization;
- background-user audio focus policy setup;
- `SoundTriggerMiddlewareService` and `SoundTriggerService` startup from
  `SystemServer`;
- `ExternalCaptureStateTracker` use in `DefaultHalFactory`.

## Verification

Build target:

```text
source build/envsetup.sh
lunch lineage_TB321FU-bp4a-userdebug
ALLOW_MISSING_DEPENDENCIES=true m services
```

Result:

```text
#### build completed successfully (20:03 (mm:ss)) ####
```

Static checks:

```text
rg -n "TB321FU|tb321fu|TB321FU_SKIP|bring-up: skipping|no-op sound trigger capture" frameworks/base/services -g '!*.md'
```

No matches.

```text
git -C frameworks/base diff --check
```

No errors.

## External review

Claude was used as a read-only external reviewer for the diff and verification
summary. The review returned rc `0` and reported no source/build blockers, no
unsafe source behavior beyond the intended bypass removal, and no protected-path
violations.

Runtime concerns noted by the reviewer remain future validation items: the Audio
HAL, SoundTrigger HAL, and capture-state tracker must behave at boot without the
bring-up skips. These are runtime validation questions, not source/build
blockers.

## Runtime status

This batch was not flashed and no device runtime validation was performed. It
does not prove the tablet is generally usable and does not change the current
bring-up baseline by itself.

The next valid follow-up is strict-off runtime validation of M5a/M5b or another
medium-risk M5a/M5c source/build cleanup batch. M5d SELinux shrink and M5e AVB
restoration remain approval-gated.
