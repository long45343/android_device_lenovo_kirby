# TB321FU M7 runtime-validated usable strict-off baseline plan

Date: 2026-05-31

Device: Lenovo TB321FU (`kirby`)

Status: M7.11 is complete as a diagnostic SDM sequence trace. Slot A still
reaches Android framework boot and ADB-visible SetupWizard,
`display_aidl_service` runs in `hal_graphics_composer_default`, and
`vendor.lenovo.hardware.display.IDisplay/default` is registered. The physical
panel should still be treated as Lenovo-logo / non-presenting unless the human
observer reports otherwise. M7.9 removed early DSI/DRM sysfs pokes without
changing the failure, M7.10 proved the live path allocates DRM atomic requests
but never reaches per-frame atomic add/commit, and M7.11 proved the live SDM
boundary is `CommitOrPrepare -> kErrorNeedsCommit` followed by
`Commit -> SetUpCommit -> kErrorNotValidated`. The active frontier is now
M7.12 HWC/AIDL validate-present handoff tracing.

## Context

The M1-M6 bring-up and cleanup roadmap is closed for the current cycle:

- M1 reached slot-A LineageOS normal boot with host-visible ADB, real `/data`,
  `sys.boot_completed=1`, and framework GateKeeper service registration.
- M3/M3.2/M3.3 closed strict EBE as unsupported on current evidence. The current
  fault boundary remains `vendor.keymint-qti` post-exec pre-publication block.
- M4 closed instrumentation retirement/gating on the strict-off baseline.
- M6 revalidated slot-B LineageOS Recovery ADB and bootloader-mediated slot-B
  userspace fastbootd. Direct Recovery ADB to fastbootd is not reliable.
- M5a/M5b/M5c are source/build complete and M7.1 froze a full post-M5 build
  artifact set.
- M7.2 flashed that candidate to slot A and proved ADB transport returns, but
  the candidate regressed before framework boot because real `/data` was absent.
- M7.2a classified the `/data` failure as stale/cross-ROM metadata key state
  after Stock ROM use, not an M5 cleanup source regression.
- M7.2b used the approved Stock-ROM-to-Lineage `userdata`/`metadata`
  erase/recreate lane and restored encrypted real `/data`.
- M7.2c reintroduced TB321FU-scoped boot guards for the AudioService,
  SoundTrigger, volume-fixed, and background-user audio-policy sync points
  exposed by M5b cleanup.
- M7.2d installed the missing audio policy include XMLs into `/vendor/etc`.
  This removed the libxml/XInclude missing-file errors but did not publish
  native audio services or stop the SystemServer watchdog by itself.
- M7.2e added TB321FU-scoped boot-survival guards for the unavailable
  AudioPolicy path. Slot A now reaches `sys.boot_completed=1` with encrypted
  real `/data`, stable `system_server`, `bootanim=stopped`, and the framework
  `audio` service published. Native `media.audio_flinger` and
  `media.audio_policy` remain absent, and display/SurfaceFlinger
  `NOT_VALIDATED` is now the next frontier.
- M7.3 reached a host-observable visible UI after a runtime wake: display #0
  moved to ON, SetupWizard WelcomeActivity was focused, and screencap captured
  the LineageOS welcome screen. The remaining display risk is narrowed to the
  HWC/SDM validate-before-present path if the physical panel still shows the
  Lenovo logo.
- M7.3a tried the Opus-recommended runtime-only
  `vendor.display.disable_skip_validate=1` probe. Non-root `setprop` was
  rejected, `adb root` was disabled by system setting, `su` was unavailable,
  and the property stayed unset. The knob is deferred to a future persistent
  `vendor.prop` build/flash batch if physical-panel evidence keeps it on the
  critical path.
- The user then confirmed the physical panel still shows the Lenovo logo while
  ADB/screencap shows SetupWizard. This reclassified the HWC/SDM
  `NOT_VALIDATED` path as a critical physical-present blocker.
- M7.3b tested persistent `vendor.display.disable_skip_validate=1`,
  persistent `vendor.gralloc.disable_ubwc=1`, and the Stock
  `init.qti.display_boot` pineapple/577 property subset. All booted slot A back
  to ADB-visible SetupWizard, but none restored physical panel presentation.
  The stock display-boot property subset is kept as a source alignment
  improvement; the physical-present blocker is parked below property/config
  scope.
- M7.4 compared Stock-vs-Lineage display HAL/service wiring and collected live
  SurfaceFlinger, service-manager, present-failure, and partial kernel/sysfs
  evidence. It classified the remaining physical-present blocker as Class A:
  the Lenovo display AIDL service is declared but not registered/running,
  Lineage declares/provides `vendor.lenovo.hardware.display` V3 while the Stock
  ZUI vendor reference is V2, and HWC/SDM repeatedly fails the
  validate-before-present path with `NOT_VALIDATED`.
- M7.5 aligned the Lenovo display service to Stock V2 and tested three bounded
  slot-A candidates: V2 service/library/manifest, V2 plus AIDL interface
  declaration, and V2 plus interface plus explicit post-classpath start trigger.
  All returned to `sys.boot_completed=1`, but
  `vendor.lenovo.hardware.display.IDisplay/default` remained not found and
  `init.svc.display_aidl_service` remained absent. The next boundary is the
  service's init/SELinux execution path because the binary is still labeled
  `u:object_r:vendor_file:s0` and no Lenovo display service domain is present.
- M7.6 added the minimal display-service sepolicy context pair:
  `/vendor/bin/hw/vendor.lenovo.hardware.display-service` now labels as
  `hal_graphics_composer_default_exec`, and
  `vendor.lenovo.hardware.display.IDisplay/default` maps to
  `hal_graphics_composer_service`. Slot A returned to `sys.boot_completed=1`;
  `display_aidl_service` now runs in `hal_graphics_composer_default`, and the
  Lenovo display AIDL service is found. Fresh wake logs still show the
  `NOT_VALIDATED` / invalid-present-fence path, so the blocker moved to
  post-registration HWC validate/present sequencing.
- M7.7 completed the post-registration HWC/SDM validate/present classification.
  `presentOrValidate UNSUPPORTED` is a fast-path fallback symptom, not the root
  cause. The failing chain is now DRM/KMS panel PowerOn returning deferred,
  SDM leaving `pending_power_state_` at `kPowerStateOn`, vsync and brightness
  being deferred, and first commit/present looping through `kErrorNotValidated`.
  Opus agreed and corrected the wording away from TUI: `Request deferred TUI
  state 0` means TUI is not active, so M7.8 must focus on DRM panel power-on
  completion.
- M7.8 completed that DRM panel power-on diagnostic. Connector and mode
  enumeration are present from the framework/HWC view, but raw DRM/backlight
  nodes and dmesg remain unavailable to non-root shell. The strongest boundary is
  now post-enumeration and pre-first-retire-fence: `pending_power_state_` remains
  `kPowerStateOn`, no successful first commit/retire fence is observed, and the
  two remaining actionable suspects are early userspace DSI/DRM sysfs pokes plus
  missing visibility around the first atomic commit.
- M7.9 removed the early DSI/DRM userspace write pokes. Slot A still returned to
  `sys.boot_completed=1` and SetupWizard, but the same `SetUpCommit failed 17` /
  `NotValidated` loop remained. It also proved source-side SDM logging under
  `hardware/qcom-caf/sm8650/display` is not live for this device because the
  composer path uses prebuilt Stock display libraries.
- M7.10 moved measurement into the already-loaded composer crash-capture shim.
  DRM interposition was live and logged `atomic_alloc`, but no per-frame
  `atomic_add` or `atomic_commit` occurred. The blocker is upstream of DRM
  commit.
- M7.11 added the Opus-approved six-symbol SDM call-sequence interposer. The
  live sequence repeatedly shows `CommitOrPrepare` returning `kErrorNeedsCommit`
  and the later `Commit -> SetUpCommit` path returning `kErrorNotValidated`,
  with no DRM atomic commit. The next boundary is HWC/AIDL validate-present
  handoff and client-target/accept-display-changes sequencing.
- The tablet had been returned to Stock ROM for charging before M7.2; any
  future flash or rollback must preserve the safe path and account for that
  Stock-ROM-for-charging state.

M7 therefore moves the project from an engineering ADB boot plus unflashed
source/build cleanup to a runtime-confirmed tablet baseline.

## Large Step Goal

M7: runtime-validated usable strict-off tablet baseline.

Goal statement:

Move from an engineering `adb`/`sys.boot_completed` fixed point plus unflashed
M5 source/build cleanups to a reproducible post-cleanup strict-off slot-A
runtime fixed point that is visibly and interactively usable, or has a single
evidenced display/UI blocker with a next action.

For M7, "usable" does not mean daily-driver complete. It means:

```text
ADB remains recoverable
/data remains mounted
core framework services are healthy
M5a/M5b/M5c cleanup is runtime validated or reverted/deferred with evidence
the local screen reaches lockscreen/launcher, or the display/UI blocker is classified
touch/display/audio/Wi-Fi/Bluetooth/battery/thermal/suspend sanity is measured where possible
the next blocker is named with evidence and ownership
```

A valid M7 success may be either a visible lockscreen/launcher baseline, or a
post-M5 runtime fixed point with the display/UI blocker classified and parked
for the next step.

## Safety Invariants

M7 keeps the existing safety rules:

```text
Use explicit serial: HA2C5K1V
Preserve slot-B LineageOS Recovery as the safe path
Do not wipe or format userdata or metadata, and do not change metadata key
  state by default
Exception: after Stock ROM restoration or Stock-ROM-for-charging use, returning
  to LineageOS development has standing approval for userdata/metadata
  erase/recreate, scoped to HA2C5K1V with slot-B Recovery preserved
Do not weaken the safe path
Do not modify vendor blobs outside an explicitly approved and reviewed milestone
  scope
Do not change fstab, AVB topology, slot layout, boot-chain topology,
  preserved stock images, or slot-B Recovery without explicit approval and
  reviewer/specialist involvement
```

M5d SELinux/sepolicy shrink and M5e AVB restoration stay outside M7 by default.
They may be cherry-picked into M7 only if runtime evidence proves a specific
item blocks the active M7 display/runtime milestone, and only with explicit
human approval, minimal scope, and reviewer/specialist involvement.

Strict EBE remains parked. M7 does not reopen M3.3 stage-3b unless new evidence
satisfies the documented reopen criteria.

## Milestones

| Step | Status | Risk | Batchable | Goal |
|---|---|---:|---:|---|
| M7.0 roadmap freeze and risk gate | complete | low | no | Create and review this M7 plan; update roadmap pointers; no behavior change. |
| M7.1 post-M5 build artifact freeze | complete | medium | yes | Built and archived a full post-M5 image/artifact set without flashing; archived hashes, repo heads, boot-chain report, build target list, and proposed flash/rollback recipe. |
| M7.2 controlled slot-A post-M5 runtime validation | complete-negative / candidate deferred | high | no | Slot-A flash succeeded and ADB returned, but `/data` did not mount, `sys.boot_completed` stayed unset, zygote/gatekeeperd restarted, and the post-M5 candidate is not accepted as the M7 runtime fixed point. |
| M7.2a `/data` late-mount regression triage | complete diagnostic-negative | medium/high | no | Classified the M7.2 `/data` failure as stale/cross-ROM metadata key state after Stock ROM use, not an M5 cleanup source regression. |
| M7.2b Stock-ROM-to-Lineage data-key recovery | complete-positive for data-key recovery | high | no | Recreated `metadata` and `userdata` as f2fs from slot-B LineageOS Recovery; slot A returned with encrypted real `/data`, `init_user0_failed=0`, and no key unwrap errors. |
| M7.2c AudioService/SystemServer watchdog triage | complete parked-negative for full boot | medium/high | no | Narrowly re-bypassed and classified the post-M5 AudioService watchdog sync points; SystemServer still restarts because audio policy/audioserver startup is not stable. |
| M7.2d AudioPolicy/audioserver startup stability triage | complete parked-positive | high | no | Fixed missing `/vendor/etc` audio policy include XML packaging; native audio services remain absent, so the remaining AudioPolicy/audioflinger blocker is parked after M7.2e boot survival. |
| M7.2e TB321FU audio-policy boot-survival guard | complete-positive | medium/high | no | Added TB321FU-scoped guards so SystemServer survives unavailable AudioPolicy during boot; slot A reached `sys.boot_completed=1`, `bootanim=stopped`, stable `system_server`, and framework `audio` service publication. |
| M7.3 display/UI visible-boot frontier | complete-limited for host-observable UI | medium/high | no | Reached SetupWizard welcome UI via ADB screencap after wake; later physical-panel report proves this is not tablet-visible UI success. |
| M7.3a disable-skip-validate runtime probe | complete-negative | low/medium | no | Runtime `vendor.display.disable_skip_validate=1` could not be injected because shell/root paths are unavailable; no persistent change made. |
| M7.3b physical panel present restoration | complete-negative / parked | medium/high | no | Tested persistent `disable_skip_validate`, `disable_ubwc`, and Stock `display_boot` property alignment; Android still reaches ADB-visible SetupWizard, but physical-present remains blocked by HWC/SDM `NOT_VALIDATED`. |
| M7.4 display HAL/blob/kernel boundary investigation | complete diagnostic | high | no | Classified the physical-present blocker as Class A Composer/HAL/service gap: Lenovo display AIDL service is declared but not running/registered, Stock is V2 while Lineage declares/provides V3, and HWC present remains `NOT_VALIDATED`. |
| M7.5 vendor display service startup restoration | complete-negative / narrowed | high | no | Stock V2 service/library/manifest and explicit rc start wiring were built/flashed, but `display_aidl_service` still remained absent; boundary moved to init/SELinux execution. |
| M7.6 display service init/SELinux execution boundary | complete-positive | high | no | Added the minimal file/service context pair; `display_aidl_service` now runs in `hal_graphics_composer_default` and `vendor.lenovo.hardware.display.IDisplay/default` registers. |
| M7.7 HWC validate/present sequencing after service registration | complete diagnostic-positive | high | no | Classified the post-registration present failure: SurfaceFlinger fast-path fallback is not root cause; SDM is stuck behind deferred DRM panel power-on completion and returns `NotValidated`. |
| M7.8 DRM panel power-on completion blocker | complete diagnostic | high | no | Classified the physical-present blocker as post-enumeration / pre-first-retire-fence: `pending_power_state_=kPowerStateOn` never clears because no successful first commit/retire fence is observed. |
| M7.9 first-retire-fence / pending-power completion probe | complete diagnostic-negative | high | no | Removed early DSI/DRM sysfs pokes; failure unchanged; source SDM instrumentation proved invalid because the live stack is prebuilt. |
| M7.10 DRM atomic trace | complete diagnostic | high | no | Composer shim interposition was live and logged `atomic_alloc`, but no per-frame DRM atomic add/commit occurred; blocker is upstream of DRM commit. |
| M7.11 SDM sequence trace | complete diagnostic | high | no | SDM interposition was live: `CommitOrPrepare` returns `kErrorNeedsCommit`, then `Commit -> SetUpCommit` returns `kErrorNotValidated`; no DRM commit. |
| M7.12 HWC/AIDL validate-present handoff trace | next | high | no | Trace the HWC/AIDL validate/present/accept/client-target handoff and locate where SDM validation state is rearmed or not acknowledged. |
| M7.13 ADB-measurable core subsystem sanity matrix | pending/deferred | medium | yes, by measurement only | Run the noninteractive subsystem matrix only after the physical-present path is restored or explicitly parked with the HWC/AIDL boundary named. |
| M7.14 remaining medium-risk M5a cleanup | pending/deferred | medium | small batches | Revisit security/vold/servicemanager DX cleanup only after M7 display and runtime fixed-point decisions; source/build first, then runtime validation. |
| M7.15 M7 fixed-point package and next-roadmap decision | pending | low | no | Archive the M7 fixed point, blockers, subsystem matrix, rollback notes, and decide the next roadmap branch. |

## M7.1: post-M5 build artifact freeze

Purpose:

Create an auditable post-M5 candidate without changing device state.

Completion record:

```text
device/lenovo/TB321FU/documents/20260531_m7.1_post_m5_build_artifact_freeze.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_1_post_m5_build_20260531-033544
```

Result:

```text
build completed successfully (02:45:55)
check_boot_chain.py: failures=0 warnings=0
no flash, reboot, slot switch, wipe, userdata/metadata, AVB topology, fstab,
  vendor-security, or recovery change
```

The M7.1 build command explicitly set missing-dependency flags but did not
explicitly set `USE_CCACHE`/`CCACHE_EXEC`; this is recorded in the completion
document and artifact `build_targets.txt`.

Required outputs:

```text
artifact directory under session-state files/
repo heads for changed and relevant repos
build command log
image list and hashes
check_boot_chain.py --checks all output
proposed flash recipe
rollback recipe referencing the known safe path
```

Exit criteria:

- Full candidate artifacts are built or a build blocker is documented.
- No flash, reboot, slot switch, userdata, metadata, AVB, fstab, or safe-path
  change is made.
- The candidate is either approved for M7.2 consideration or rejected with a
  concrete reason.

## M7.2: controlled slot-A post-M5 runtime validation

Purpose:

Validate the M5a/M5b/M5c source/build cleanup as a runtime candidate.

Completion record:

```text
device/lenovo/TB321FU/documents/20260531_m7.2_post_m5_runtime_validation.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_2_runtime_validation_20260531-101903
```

Result:

```text
slot-A flash succeeded
ADB returned
default ADB was non-root: uid=2000(shell)
sys.boot_completed did not become 1
/data was not mounted
sys.tb321fu.deferred_late_mount_timeout=1
sys.tb321fu.init_user0_failed=1
zygote abort: Error creating cache dir /data/dalvik-cache/arm64 : No such file or directory
gatekeeperd restarting/exited status 1
adb root regain failed because adbroot_service was unavailable
```

Disposition:

M7.2 is complete-negative. The post-M5 candidate is deferred and is not the M7
runtime fixed point. Opus result review agreed there is no blocker to this
disposition and that M7.2a `/data` late-mount regression triage is the correct
next action. M7.2a and M7.2b are now complete and are recorded below.

Entry criteria:

- M7.1 artifact freeze is complete.
- `check_boot_chain.py --checks all` has passed for the candidate, or any
  exception is explicitly reviewed.
- If the tablet was returned to Stock ROM for charging, restore the LineageOS
  development/validation environment and safe path according to `AGENTS.md` and
  `.github` instructions before any flash.
- Rollback coverage is selected and frozen for every partition that will be
  flashed.
- The user explicitly approves the flash.

Runtime validation order:

```text
1. ADB transport and recovery path visibility
2. /data mount and core boot state
3. sys.boot_completed and service health
4. M5c non-root default adb behavior and supported adb-root regain path
5. M5b audio/soundtrigger startup side effects
6. M5a adbd/apexd cleanup side effects
```

Required health checks:

```text
ADB transport remains available or failure is bounded and evidenced
/data mounted
sys.boot_completed=1, or boot failure classified
gatekeeperd running
android.service.gatekeeper.IGateKeeperService registered
zygote/system_server/surfaceflinger/keystore2/vold/netd running where applicable
adbd default-root behavior matches M5c expectations
audio/soundtrigger service startup no longer depends on removed bypasses
```

Explicit recovery path:

```text
slot-B LineageOS Recovery -> bootloader-mediated fastbootd -> reflash slot-A
from the last known-good pre-M7 artifact
```

Direct Recovery ADB to fastbootd is not the sole fallback path because M6 found
it unreliable.

Exit criteria:

- Pass/fail evidence bundle exists.
- If the post-M5 candidate boots, it becomes the M7 runtime fixed point for
  M7.3.
- If it regresses, evidence is preserved and the candidate is reverted, split,
  or deferred before proceeding.

M7.2 exited via the regression/defer path. M7.2a and M7.2b moved the frontier
forward from missing `/data` to an AudioService/SystemServer watchdog. M7.2c
classified and narrowed that watchdog frontier. M7.2d fixed the missing audio
policy XML packaging error, and M7.2e made framework boot survive unavailable
AudioPolicy. M7.3 is now open on the display/UI visible-boot frontier.

## M7.2a: `/data` late-mount regression triage

Purpose:

Classify the M7.2 regression where ADB returned but real `/data` was absent and
zygote/system_server never survived.

Completion record:

```text
device/lenovo/TB321FU/documents/20260531_m7.2a_data_late_mount_triage.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_2a_data_late_mount_triage_20260531-104130
```

Result:

```text
sys.tb321fu.deferred_late_mount_done=true
sys.tb321fu.deferred_late_mount_timeout=1
sys.tb321fu.init_user0_failed=1
vold: KEY_REQUIRES_UPGRADE
keystore2: Error::Km(INVALID_ARGUMENT)
vold: decryptWithKeystoreKey failed
vold: read_key failed in mountFstab
zygote: Error creating cache dir /data/dalvik-cache/arm64 : No such file or directory
```

Disposition:

M7.2a is complete as a diagnostic-negative milestone. It classified the failure
as stale/cross-ROM metadata key state after Stock ROM use, not an M5 cleanup
source regression. Opus review returned rc `0`.

## M7.2b: Stock-ROM-to-Lineage data-key recovery

Purpose:

Recover from the M7.2a stale metadata key state by recreating LineageOS
`metadata` and `userdata` under the user-approved Stock-ROM-to-Lineage recovery
lane.

Completion record:

```text
device/lenovo/TB321FU/documents/20260531_m7.2b_data_key_recovery.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_2b_data_key_recovery_20260531-104423
```

Result:

```text
fastboot erase userdata/metadata succeeded but left empty filesystems
slot-B LineageOS Recovery ADB was used for make_f2fs + fsck.f2fs
ro.crypto.state=encrypted
ro.crypto.type=file
/data=/dev/block/dm-42:f2fs
sys.tb321fu.init_user0_failed=0
GateKeeper/keystore2/vold framework services registered
post-format key unwrap errors: 0
sys.boot_completed remained unset
```

Disposition:

M7.2b is complete-positive for data-key recovery, but the post-M5 candidate is
still not accepted as the M7 runtime fixed point. Opus review returned rc `0`
and agreed that `sys.boot_completed=1` belongs to later runtime acceptance, not
the M7.2b key-state recovery boundary.

## M7.2c: AudioService/SystemServer watchdog triage

Purpose:

Classify and fix, revert, or narrowly re-bypass the post-M5 runtime frontier
where `system_server` is killed by Watchdog while blocked in AudioService
startup.

Initial evidence:

```text
Watchdog: *** WATCHDOG KILLING SYSTEM PROCESS: Blocked in handler on main thread for 65s
android.media.AudioSystem.setLowRamDevice(Native Method)
com.android.server.audio.AudioService.readAndSetLowRamDevice(AudioService.java:13700)
com.android.server.audio.AudioService.<init>
com.android.server.SystemServer.startOtherServices
AS.AudioService: AudioService.onAudioServerDied
```

Rules:

```text
prefer read-only evidence first: logcat, tombstones, audioserver state, service
  list, dumpsys audio if reachable, audio HAL/vendor service state
do not treat display UNKNOWN / SurfaceFlinger NOT_VALIDATED as primary until
  SystemServer survives AudioService startup
if a source change is needed, keep it scoped to AudioService/audioserver and
  preserve slot-B Recovery
do not touch fstab, AVB topology, slot layout, vendor blobs, preserved stock
  images, or slot-B Recovery content
```

Exit criteria:

- The AudioService/SystemServer watchdog is fixed, reverted, narrowly
  re-bypassed, or explicitly parked with evidence; and
- post-M5 runtime validation is rerun far enough to decide whether M7.3
  display/UI work is unblocked.

Completion record:

```text
device/lenovo/TB321FU/documents/20260531_m7.2c_audio_watchdog_triage.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_2c_audio_watchdog_triage_20260531-232551
```

Result:

M7.2c is complete as a narrowed re-bypass and parked-negative full-boot result.
It restored TB321FU-scoped guards for the boot-blocking AudioService,
SoundTrigger, `isVolumeFixed()`, and background-user audio-policy sync points
that M5b cleanup exposed. `m services`, `m snod`, and boot-chain checks passed,
then slot A was flashed with `vbmeta_system_a` and `system_a` only.

Runtime validation showed encrypted real `/data` remained healthy and
`init_user0_failed=0`, but `sys.boot_completed` stayed unset. The original
`AudioSystem.setLowRamDevice()` and `registerPolicyMixes` watchdog frontiers
were advanced, yet `AudioService` still took about 85 seconds, logged
`AudioPolicy not available on AudioService start!`, did not reliably publish
the `audio` binder service, and `system_server` continued to restart. M7.3 is
therefore not unblocked.

## M7.2d: AudioPolicy/audioserver startup stability triage

Purpose:

Classify the remaining post-M7.2c framework restart loop around audio policy
and audioserver startup.

Initial evidence:

```text
StartAudioService took to complete: about 85011ms to 85012ms
AS.AudioService: AudioPolicy not available on AudioService start!
AS.AudioService: AudioService.onAudioServerDied
Service audio: not found
system_server PID changed during the live watch
Watchdog: *** WATCHDOG KILLING SYSTEM PROCESS: Blocked in handler on main thread (main) for 65s
```

Rules:

```text
prefer read-only evidence first: logcat, dumpsys if reachable, service list,
  audioserver/audio HAL process state, binder state, vendor service state,
  tombstones, and dmesg
do not treat SurfaceFlinger NOT_VALIDATED or Display UNKNOWN as the primary
  blocker until SystemServer survives audio startup
keep any source change TB321FU-scoped and narrowly tied to a proven boot-blocking
  audio policy/HAL call path
preserve slot-B Recovery and do not touch userdata/metadata unless returning
  from Stock ROM state requires the already-approved erase/recreate lane
do not touch fstab, AVB topology, slot layout, vendor blobs, preserved stock
  images, or slot-B Recovery content without explicit approval
```

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.2d_m7.2e_audio_boot_survival.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_2d_audiopolicy_startup_20260601-013553
```

Result:

M7.2d is complete as a parked-positive XML packaging fix. Opus reviewed the
milestone and the exact XML-copy fix. The slot-A runtime fault included missing
absolute XIncludes from
`/vendor/etc/audio/sku_pineapple/audio_policy_configuration.xml` to:

```text
/vendor/etc/r_submix_audio_policy_configuration.xml
/vendor/etc/bluetooth_qti_hearing_aid_audio_policy_configuration.xml
/vendor/etc/default_volume_tables.xml
```

`device.mk` now installs those files into `/vendor/etc`. `m vendorimage`,
Phase3 AVB generation, and `check_boot_chain.py --checks all` passed. Slot A
was flashed with `vbmeta_a` and `vendor_a` only.

Runtime validation confirmed the three XML files were present and the
libxml/XInclude missing-file errors disappeared. Native audio services still
did not publish and `system_server` still hit the AudioService watchdog:

```text
sys.boot_completed: unset
Service audio: not found
Service media.audio_flinger: not found
Service media.audio_policy: not found
Watchdog: *** GOODBYE!
```

The remaining blocker was therefore parked as native audio publication plus
framework retry behavior, and M7.2e was opened to make framework boot survive
that condition.

Exit criteria:

- SystemServer survives the audio startup path long enough to reach a stable
  later framework frontier; or
- the remaining audio policy/audioserver blocker is explicitly parked with
  evidence and M7 is intentionally redirected to an ADB-measurable-only branch.

## M7.2e: TB321FU audio-policy boot-survival guard

Purpose:

Let SystemServer survive early boot while native audio policy/audioflinger
services remain unavailable, so M7 can advance to the next non-audio runtime
frontier.

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.2d_m7.2e_audio_boot_survival.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_2d_audiopolicy_startup_20260601-013553
```

Result:

M7.2e is complete-positive for framework boot survival. Opus agreed that
`sys.boot_completed=1` was the gating success signal and that native audio
remaining absent was acceptable for this milestone.

Implementation added TB321FU-scoped guards in `AudioService` and
`AudioSystemAdapter` so pre-system-ready AudioService retries are parked while
audio policy is unavailable, `updateAudioHalPids()` is skipped during the same
early-boot condition, and empty product strategies are returned before boot
complete only while `media.audio_policy` is absent. The empty fallback path does
not populate the product-strategy cache.

`m services`, `m snod`, Phase3 AVB generation, and `check_boot_chain.py
--checks all` passed. Slot A was flashed with `vbmeta_a`, `vbmeta_system_a`,
and `system_a` only.

Runtime validation reached:

```text
sys.boot_completed=1
init.svc.bootanim=stopped
ro.crypto.state=encrypted
sys.tb321fu.init_user0_failed=0
zygote=running
audioserver=running
Service audio: found
Service media.audio_flinger: not found
Service media.audio_policy: not found
Watchdog kill count: 0
SystemUI and launcher processes present
```

Native audio is not fixed and remains parked. The next observed blocker is the
display/UI path, with repeated SurfaceFlinger `NOT_VALIDATED (7)` and invalid
present fence logs after `boot_progress_enable_screen`.

## M7.3: display/UI visible-boot frontier

Purpose:

Turn the user-visible Lenovo-logo/stuck-screen concern into either a working
visible UI baseline or a classified display/UI blocker.

Entry is open after M7.2e. SystemServer now survives the audio-policy startup
frontier and reaches `sys.boot_completed=1`; native audio remains parked, but
display/UI is the next evidenced blocker.

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.3_display_ui_frontier.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_3_display_ui_frontier_20260601-061524
```

Result:

```text
sys.boot_completed=1
init.svc.bootanim=stopped
mWakefulness=Awake after runtime wake
Display{#0 state=ON size=1600x2560 ROTATION_0}
mCurrentFocus=org.lineageos.setupwizard/.WelcomeActivity
screencap: Welcome to LineageOS SetupWizard
sha256: 0fb34043926e1a91dab37ff4ee2454fc2f800adfa22660fc01c189ad48349ee1
```

M7.3 is complete only for host-observable visible UI. It proves a composed
SetupWizard frame exists for `screencap`, but it does not prove physical panel
presentation. The later human observation moved the residual display risk to
M7.3b. The signature is:

```text
DisplayBase::SetUpCommit: Corresponding Prepare() is not called
executePresentDisplay: error: NotValidated
presentAndGetReleaseFences ... NOT_VALIDATED (7)
Invalid present fence
```

Opus initially agreed that M7.3 was closeable for host-observable UI and
recommended one narrow M7.3a runtime property probe. After the physical panel
report, the roadmap was revised in M7.3b.

Classify the frontier as one of:

```text
true boot stall
bootanimation/display pipeline issue
SurfaceFlinger/HWC/composer issue
lockscreen/launcher issue
brightness/backlight issue
touch/input issue
host-observable boot with local display failure
```

When ADB is available, capture:

```text
dumpsys SurfaceFlinger
dumpsys display
dumpsys window
dumpsys input
bootanimation state
logcat -b all
dmesg
service list
process list
relevant vendor display state
```

Parking criterion:

If the blocker requires kernel, DTS, proprietary vendor-display, or other work
beyond bounded init/config/product wiring, close the bounded display-present
milestone by parking that blocker with evidence and proceed to the display
HAL/blob/kernel boundary investigation before broad subsystem measurement.

Exit criteria:

- Local screen reaches lockscreen/launcher, or
- a single evidenced display/UI blocker is named with next action and parking
  rationale.

## M7.3a: disable-skip-validate runtime probe

Purpose:

Test the Opus-recommended runtime-only `vendor.display.disable_skip_validate=1`
knob against the HWC/SDM validate-before-present signature without flashing or
making a persistent source/property change.

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.3a_disable_skip_validate_probe.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_3a_disable_skip_validate_probe_20260601-062455
```

Result:

```text
non-root setprop: rejected, setprop_rc=1
adb root: disabled by system setting
su 0: inaccessible or not found, rc=127
vendor.display.disable_skip_validate remained unset
final re-wake: sys.boot_completed=1, bootanim=stopped, SetupWizard focused
final screencap sha256: 0fb34043926e1a91dab37ff4ee2454fc2f800adfa22660fc01c189ad48349ee1
```

M7.3a is complete-negative. The property exists in the QCOM display source and
remains a plausible build-time experiment, but it cannot be injected at runtime
on the current build. Because the physical panel is confirmed stuck on the
Lenovo logo, the persistent test is moved into M7.3b.

## M7.3b: physical panel present restoration

Purpose:

Make the physical panel show any Android UI frame, not just the host-side
`screencap` buffer.

Completion/replan record:

```text
device/lenovo/TB321FU/documents/20260601_m7_physical_panel_replan.md
device/lenovo/TB321FU/documents/20260601_m7.3b_physical_panel_present_restoration.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_3b_disable_skip_validate_20260601-100759
```

Final classification:

```text
Android framework: working
SurfaceFlinger/client composition: working
screencap: SetupWizard welcome frame
physical panel: not restored by bounded property/config experiments
HWC/SDM present path: NOT_VALIDATED / prepare-before-present failure persists
```

Completed bounded experiments:

```text
vendor.display.disable_skip_validate=1
vendor.display.disable_skip_validate=1 + vendor.gralloc.disable_ubwc=1
Stock init.qti.display_boot pineapple/soc_id 577 property subset in vendor.prop
```

All three built successfully, passed `check_boot_chain.py --checks all`, and
flashed only `vbmeta_a` plus `vendor_a` on slot A. All returned to
`sys.boot_completed=1`, `bootanim=stopped`, encrypted real `/data`, and
SetupWizard focus from the framework view. None removed the
SurfaceFlinger/HWC `NOT_VALIDATED` / invalid-present-fence failure signature or
produced accepted physical-present success.

Kept source alignment:

```text
vendor.gralloc.disable_ubwc=0
vendor.display.target.version=4
vendor.gralloc.use_dma_buf_heaps=1
vendor.display.enable_fb_scaling=0
vendor.display.enable_spec_fence=1
vendor.gralloc.hw_supports_ubwcp=0
plus the remaining Stock display_boot pineapple/577 property subset
```

Rejected/not kept as fixes:

```text
vendor.display.disable_skip_validate=1
vendor.gralloc.disable_ubwc=1
```

Exit result:

- The bounded property/config layer is exhausted.
- The remaining blocker is parked as requiring display HAL blob/service wiring,
  proper Stock display init-service evaluation, kernel DRM/DSI/panel handoff
  evidence, or other approval-gated work.

## M7.4: display HAL/blob/kernel boundary investigation

Purpose:

Move below the exhausted property/config layer and identify why HWC/SDM never
gets the physical panel past the bootloader splash even though framework display
state and screencap show SetupWizard.

Entry evidence:

```text
M7.3b completed-negative / parked
Stock displayconfig XML matches Lineage
Stock init.qti.graphics.rc matches Lineage
Stock init.qti.display_boot properties are now mirrored in vendor.prop
HWC/SDM NOT_VALIDATED / invalid-present-fence path persists
```

Investigation targets:

```text
Stock-vs-Lineage display HAL binary versions and patched shims
composer, allocator, mapper, Lenovo display service, and demura service wiring
whether Stock init.qti.display_boot rc/script must be installed as services
dmesg kernel DRM/MSM/DSI/panel/continuous-splash handoff evidence
SurfaceFlinger/HWC transaction and present-fence logs around boot and wake
```

Exit criteria:

- The physical panel presents Android UI, or
- the remaining fault is narrowed to a specific blob/service/kernel boundary
  with a next implementation or escalation milestone.

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.4_display_hal_kernel_boundary.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_4_display_hal_kernel_20260601-115241
```

Result:

```text
complete diagnostic
primary classification: Class A Composer/HAL/service gap
service check vendor.lenovo.hardware.display.IDisplay/default: not found
init.svc.display_aidl_service: absent
Stock Lenovo display AIDL: V2
Lineage Lenovo display AIDL: V3
HWC/SDM present failure: NOT_VALIDATED / invalid present fence
```

M7.4 made no flash, wipe, slot, recovery, fstab, AVB, metadata, userdata, or
vendor-blob replacement change. Kernel/backlight evidence remains partially
blocked by non-root shell permissions, but SurfaceFlinger display enumeration
plus the service/version mismatch is sufficient to park Class B/C as secondary
until M7.5 restores service registration or produces a narrower failure.

## M7.5: vendor display service startup restoration

Purpose:

Restore the declared Lenovo display AIDL service startup in the narrowest
reversible candidate so the HWC/SDM validate-before-present path can be tested
with stock-consistent service wiring.

Primary hypothesis:

```text
Lineage currently declares/provides vendor.lenovo.hardware.display V3.
Stock ZUI vendor reference declares/provides vendor.lenovo.hardware.display V2.
display_aidl_service is declared in rc but is not running or registered.
The missing Lenovo display service leaves panel/power/config hooks unavailable,
and HWC present loops as NOT_VALIDATED before first physical frame.
```

Scope:

```text
source/build candidate first
one display-service wiring change per flash candidate
preserve slot-B Recovery and ADB-auto-start Recovery artifact policy
do not touch userdata/metadata
do not touch fstab, AVB, slot layout, recovery, or boot-chain topology
do not perform broad vendor blob replacement
```

Candidate order:

```text
1. Make the Lenovo display AIDL manifest/library installation stock-consistent
   enough for the service to register as V2, then build and inspect vendorimage.
2. Flash only the minimal approved slot-A image set required for the vendor
   candidate.
3. Verify service registration:
   service check vendor.lenovo.hardware.display.IDisplay/default
   getprop init.svc.display_aidl_service
4. Verify HWC present behavior:
   logcat present failure signature
   dumpsys SurfaceFlinger --latency
   dumpsys SurfaceFlinger display state
5. If the service registers but physical present still fails, classify the new
   boundary before changing additional blobs.
```

Exit criteria:

- `vendor.lenovo.hardware.display.IDisplay/default` is found and
  `display_aidl_service` is running, followed by either restored frame present
  or a newly narrowed failure, or
- the V2/V3 service alignment candidate is rejected with build/runtime evidence
  and a more precise next implementation/escalation milestone.

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.5_display_service_startup.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_5_display_service_startup_20260601-172113
```

Result:

```text
complete-negative / narrowed
Stock V2 display service binary, V2 NDK library, and V2 manifest are installed
rc contains the AIDL interface line and an explicit post-classpath start trigger
slot A returns to sys.boot_completed=1 and bootanim=stopped
vendor.lenovo.hardware.display.IDisplay/default: not found
init.svc.display_aidl_service: absent
Lenovo display process: absent
service binary label: u:object_r:vendor_file:s0
no Lenovo display service file_context/domain is present in device sepolicy
```

M7.5 kept the Stock V2 display-service alignment but did not restore physical
panel presentation. The boundary is now init/SELinux execution for the Lenovo
display service, not the AIDL V2/V3 packaging mismatch.

## M7.6: display service init/SELinux execution boundary

Purpose:

Make init either start `display_aidl_service` or emit a concrete, auditable
refusal for that service.

Entry facts:

```text
V2 service/library/manifest are live on slot A
rc declares interface aidl vendor.lenovo.hardware.display.IDisplay/default
rc has an explicit start trigger after sys.tb321fu.classpath_replay_done=true
trigger properties are true at runtime
init.svc.display_aidl_service is still absent
/vendor/bin/hw/vendor.lenovo.hardware.display-service is labeled vendor_file
device sepolicy has no Lenovo display service file_context/domain
```

Scope:

```text
source/build candidate first
only the narrowest display-service execution labeling/domain change
prefer existing display HAL domain patterns when valid
do not change userdata/metadata, fstab, AVB topology, slot layout, recovery, or
  boot-chain topology
do not broaden into QTI display blob replacement or unrelated sepolicy shrink
```

Candidate order:

```text
1. Add or reuse a minimal executable label/domain mapping for
   /vendor/bin/hw/vendor.lenovo.hardware.display-service.
2. Build the required sepolicy/vendor image set and run boot-chain checks.
3. Flash only the minimal coherent slot-A set.
4. Verify:
   getprop init.svc.display_aidl_service
   ps -AZ | grep vendor.lenovo.hardware.display-service
   service check vendor.lenovo.hardware.display.IDisplay/default
   init/audit logs for display_aidl_service
   SurfaceFlinger latency/display state if the service starts
```

Exit criteria:

- `display_aidl_service` reaches an observable init state or process state, and
  the AIDL service either registers or produces a new concrete failure, or
- init/audit evidence proves a specific execution/domain denial that needs a
  follow-up patch, or
- the minimal label/domain path is rejected with build/runtime evidence and the
  next escalation point is named.

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.6_display_service_selinux.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_6_display_service_selinux_20260601-184838
```

Result:

```text
complete-positive for display service execution and registration
init.svc.display_aidl_service=running
ps -AZ: u:r:hal_graphics_composer_default:s0 ... vendor.lenovo.hardware.display-service
service check vendor.lenovo.hardware.display.IDisplay/default: found
service list includes vendor.lenovo.hardware.display.IDisplay/default
fresh wake logs still show SDM NotValidated / SurfaceFlinger NOT_VALIDATED
```

M7.6 moved the blocker past Lenovo display service startup. The remaining
physical-present failure is now post-registration HWC validate/present
sequencing.

## M7.7: HWC validate/present sequencing after service registration

Purpose:

Pinpoint where the SurfaceFlinger/HWC3 validate/present contract breaks now
that the Lenovo display service is running and registered.

Entry facts:

```text
sys.boot_completed=1
bootanim=stopped
display_aidl_service=running
vendor.lenovo.hardware.display.IDisplay/default: found
SurfaceFlinger internal display: present, 1600x2560 modes enumerated
fresh wake log: presentOrValidate UNSUPPORTED once, then repeated
  executePresentDisplay NotValidated, SurfaceFlinger NOT_VALIDATED (7), and
  invalid present fence
latency dump: only refresh period, no completed present timestamps
```

Scope:

```text
diagnostic first
no broad subsystem sanity
no userdata/metadata, fstab, AVB topology, recovery, slot-B, or broad display
  blob replacement
only compare or change Stock-vs-Lineage SDM/display property/config files after
  validate/power sequencing evidence points there
```

Initial checks:

```text
capture the full validateDisplay return path across boot and wake
confirm whether SurfaceFlinger issues a standalone validateDisplay after
  presentOrValidate returns UNSUPPORTED
check setPowerMode(ON), setActiveConfig, color mode, brightness, and panel-ready
  ordering immediately before the NotValidated loop
compare Stock-vs-Lineage panel/display config files if the logs point to missing
  panel configuration or failed power sequencing
```

Exit criteria:

- at least one successful validate -> present -> valid present-fence cycle is
  observed, or
- the precise failing layer is named with evidence: SurfaceFlinger fallback,
  QTI HWC HAL, SDM/DPU panel init, or missing panel/config asset, and the next
  implementation milestone is scoped from that evidence.

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.7_hwc_validate_present.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_7_hwc_validate_present_20260601-191315
```

Result:

```text
complete diagnostic-positive
sys.boot_completed=1
bootanim=stopped
display_aidl_service=running
vendor.lenovo.hardware.display.IDisplay/default: found
dumpsys display: internal display 0 ON
SurfaceFlinger latency: only refresh period, no completed present timestamps
fresh wake log:
  SetPowerMode(ON)
  HWPeripheralDRM::PowerOn: Request deferred TUI state 0
  pending_power_state_ 2
  Can't enable vsync when display is powered off or SecureDisplay/TUI in progress
  SetPanelBrightness: Power state 2 pending!! Skip for now
  SetUpCommit failed 17
  executePresentDisplay: NotValidated
  SurfaceFlinger present failed: NOT_VALIDATED
```

M7.7 closed as diagnostic-positive, not as a physical panel fix. The root cause
is not Lenovo display service startup and not SurfaceFlinger
`presentOrValidate` fallback. Opus result review returned `exit 0` and agreed
that the upper blocker is DRM/KMS panel power-on completion not clearing SDM
`pending_power_state_`; it also corrected the wording to avoid blaming TUI,
because `Request deferred TUI state 0` means TUI is not active.

## M7.8: DRM panel power-on completion blocker

Purpose:

Determine why SDM enters `pending_power_state_=kPowerStateOn` after
`SetPowerMode(ON)` and never reaches a successful first commit/retire-fence path
that clears it.

Scope:

```text
read-only first
ADB-scoped only
no userdata/metadata, fstab, AVB topology, recovery, slot-B, broad display blob
  replacement, or source behavior change by default
no broad subsystem sanity until M7.8 either fixes or parks the physical-present
  blocker
```

Initial checks:

```text
cat /sys/class/drm/card0-*/status and enabled
cat /sys/class/drm/card0-*/dpms if present
cat /sys/kernel/debug/dri/0/state if debugfs is available
dmesg grep for dsi, panel, drm, mdss
logcat focus on HWDeviceDRM::PowerOn, DRMAtomicReq::Commit, SetDisplayState,
  pending_power_state, ResetPendingPowerState, and retire fence completion
Stock-vs-Lineage display/panel property comparison
```

Exit criteria:

- DRM/KMS panel power-on is proven complete, shifting the next branch to SDM
  state-machine or first-retire-fence sequencing; or
- DRM/KMS panel power-on is proven incomplete, shifting the next branch to
  DT/panel-driver/DSI-link or missing panel/display config; or
- a bounded reversible property/config probe restores a valid first
  validate/present/fence cycle and the exact change is documented.

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.8_drm_panel_power_completion.md
```

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_8_drm_panel_power_20260601-202641
```

Result:

```text
complete diagnostic, not fixed
slot A: sys.boot_completed=1, bootanim=stopped, SetupWizard focused
display_aidl_service=running
internal display 0: ON, 1600x2560 modes enumerated
DRM sysfs/backlight/dmesg raw state: blocked by non-root permission denials
cmdline panel: qcom,mdss_dsi_kirby_nt36523_csot_dsc_vid
strongest boundary: post-enumeration / pre-first-retire-fence
pending_power_state_ 2 = kPowerStateOn
no ResetPendingPowerState, successful AtomicCommit, or retire fence observed
```

M7.8 closes as Branch C-like. Branch A is unlikely because HWC/framework expose
an internal display and full mode set. Branch B cannot be proven because
backlight and dmesg are denied, but SDM logs brightness as deferred by pending
power. Branch D is secondary because there is no successful first present/retire
fence. Branch E is not supported for the Stock `display_boot`
`vendor.display.*`/`vendor.gralloc.*` subset because those properties are already
mirrored in source and live props.

Opus scope and result reviews both returned `exit 0`. Opus approved closing M7.8
as diagnostic-complete and recommended M7.9 combine the primary fix candidate
with ride-along instrumentation in one build/flash cycle.

## M7.9: first-retire-fence / pending-power completion probe

Purpose:

Break or classify the first-commit deadlock by removing the most suspicious
early userspace DSI/DRM sysfs pokes while adding just enough SDM logging to tell
whether the first atomic commit and retire fence are reached.

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.9_first_retire_probe.md
```

Result:

```text
complete diagnostic-negative, not fixed
early init.target.rc DSI dpms-on write removed
early init.qcom.early_boot.sh DSI status=detect write removed
slot A returned to sys.boot_completed=1 and SetupWizard
failure remained SetUpCommit failed 17 / NotValidated
hardware/qcom SDM source logs were not live because the display stack is prebuilt
```

M7.9 retired the early write-poke suspect and moved instrumentation to the
prebuilt process boundary for M7.10.

## M7.10: DRM atomic trace

Purpose:

Determine whether the first present attempt reaches DRM atomic add/commit from
the live composer process.

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.10_drm_atomic_trace.md
```

Result:

```text
complete diagnostic, not fixed
libtb321fu_composer_crash_capture interposition is live
TB321FU_DRM ctor-ready logs observed
drmModeAtomicAlloc observed twice
drmModeAtomicAddProperty observed 0 times
drmModeAtomicCommit observed 0 times
failure remained SetUpCommit failed 17 / NotValidated
```

M7.10 proved the blocker is upstream of per-frame DRM atomic commit.

## M7.11: SDM sequence trace

Purpose:

Trace the narrow SDM validate/commit sequence in the live prebuilt display stack
without replacing blobs or broadening into power-state lifecycle wrappers.

Completion record:

```text
device/lenovo/TB321FU/documents/20260601_m7.11_sdm_sequence_trace.md
```

Result:

```text
complete diagnostic, not fixed
CommitOrPrepare entry/result observed 342 times
Commit entry/result observed 342 times
SetUpCommit entry/result observed 340 times
DisplayBase::Prepare wrapper observed 0 times
DRM atomic add/commit observed 0 times
main sequence: CommitOrPrepare ret=22, then Commit -> SetUpCommit ret=17
```

Return mapping:

```text
ret=22 -> kErrorNeedsCommit
ret=17 -> kErrorNotValidated
```

M7.11 moved the active boundary to the HWC/AIDL validate-present handoff. The
external sequence reaches a validated/needs-commit result, but the later present
path still sees validation required and aborts before DRM commit.

## M7.12: HWC/AIDL validate-present handoff trace

Purpose:

Locate where the validated state from `CommitOrPrepare` is lost, rearmed, or not
acknowledged before the later `presentDisplay` path calls into SDM `Commit`.

Scope:

```text
review with Opus before broadening beyond trace-only wrappers
reuse the live composer shim where symbol interposition is practical
trace HWC/AIDL-facing validate, accept, present, and client-target handoff
do not alter display behavior in the first candidate
do not touch userdata/metadata, fstab, AVB topology, recovery, slot-B, or broad blobs
```

Candidate targets:

```text
vendor.qti.hardware.display.composer validateDisplay / presentDisplay boundaries
presentOrValidate fallback path
acceptDisplayChanges / validate-done equivalent path
client target and layer stack state before CommitOrPrepare and before Commit
the point where SDM needs_validate_ or equivalent state is rearmed
```

Exit criteria:

- The handoff is proven coherent and the next branch moves deeper into SDM state
  rearm or power/first-cycle internals; or
- the HWC/AIDL sequence is proven incomplete, missing, or misordered, producing a
  bounded implementation candidate; or
- tracing is blocked by non-interposable symbols, and the next action is a
  specific alternate trace method.

## M7.13: ADB-measurable core subsystem sanity matrix

Purpose:

Measure practical tablet readiness only after the display frontier is restored
or explicitly parked with the HWC/AIDL boundary named.

If the physical panel is showing SetupWizard or later UI, run the full
interactive matrix:

```text
display brightness
display rotation
touch
Wi-Fi
Bluetooth
audio playback
audio record
USB/MTP
sensors
battery/charging
thermal
suspend/resume
camera, informational only
```

If physical display remains parked, run only the explicit ADB-measurable matrix:

```text
Wi-Fi service state where measurable
Bluetooth service state where measurable
audio service and HAL state
battery/charging
thermal
suspend/resume attempt only if transport recovery risk is acceptable
sensors service state
USB mode/ADB stability
```

Exit criteria:

- Pass/fail/defer matrix exists with logs and ownership.
- Any fix work is split into later scoped milestones instead of mixed into the
  measurement bundle.

## M7.14: remaining medium-risk M5a cleanup

Purpose:

Revisit security/vold/servicemanager diagnostic cleanup only after the M7
runtime fixed point is known.

Rules:

```text
source/build-only first
runtime validation after each batch
maximum 3 service-level changes per validation cycle
do not touch sepolicy shrink, AVB restoration, fstab, vendor-security, or strict EBE
do not remove active evidence channels needed for an unresolved M7 blocker
```

Exit criteria:

- A scoped cleanup batch lands with build/runtime evidence, or
- the remaining M5a cleanup is explicitly deferred with rationale.

## M7.15: fixed-point package and next-roadmap decision

Purpose:

Close M7 with a reusable fixed point and decide the next branch.

Required outputs:

```text
M7 fixed-point document
artifact hashes
flash and rollback recipes
runtime evidence bundle references
display/UI frontier result
subsystem sanity matrix
known blockers and owners
decision record for next roadmap branch
```

Possible next branches:

```text
M8 user-facing subsystem bring-up
M8/M9 approval-gated SELinux or AVB debt, formerly M5d/M5e
specialist-driven strict EBE reopen, only if new evidence justifies it
```

## Opus Review

Opus was invoked as a read-only external reviewer with `--model opus`. It did
not edit files. Review result:

```text
exit 0
Approve with revisions.
```

Accepted Opus revisions:

- M7.2 now names the explicit slot-B Recovery to bootloader-mediated fastbootd
  recovery path.
- M7.3 now has a parking criterion for unbounded vendor-display/kernel work.
- The original M7.4 subsystem matrix was split into a full-matrix versus
  ADB-measurable-only gate; after M7.4, that matrix is deferred to M7.6 because
  the display-service blocker remains more valuable than broad subsystem
  measurement.
- M7.3a was added after the M7.3 result review, completed as a runtime
  property-injection negative, and does not block M7.4.
- After the human physical-panel report, M7.3b was inserted before M7.4 and
  completed negative after three bounded property/config experiments.
- After M7.3b closure review, M7.4 was retargeted from broad subsystem sanity
  to display HAL/blob/kernel boundary investigation. The ADB-measurable
  subsystem matrix moved to M7.5, and cleanup/package milestones shifted to
  M7.6/M7.7.
- After M7.4 closure review, M7.5 was retargeted to vendor display service
  startup restoration, the ADB-measurable subsystem matrix moved to M7.6, and
  cleanup/package milestones shifted to M7.7/M7.8.
- M7.5 Opus scope/result/replan reviews were attempted, but all produced no
  content because the Claude/Opus command timed out. Per the project flow, the
  unavailability was recorded and did not block completion.
- After M7.5 completion, M7.6 was retargeted to display service init/SELinux
  execution boundary, the ADB-measurable subsystem matrix moved to M7.7, and
  cleanup/package milestones shifted to M7.8/M7.9.
- M7.6 Opus scope review returned `exit 0` and approved reusing
  `hal_graphics_composer_default_exec` as the first minimal execution-label
  candidate, with the added check that the Lenovo AIDL instance also needs a
  service context.
- M7.6 Opus result review returned `exit 0`, classified M7.6 as
  complete-positive for service execution/registration, and recommended moving
  M7.7 to HWC validate/present sequencing instead of broad subsystem sanity.
- After M7.6 completion, the ADB-measurable subsystem matrix moved to M7.8, and
  cleanup/package milestones shifted to M7.9/M7.10.
- M7.7 Opus scope review returned `exit 0` and confirmed that
  `presentOrValidate UNSUPPORTED` should be treated as a fallback symptom while
  `presentDisplay NOT_VALIDATED` is the real failure.
- M7.7 Opus result review returned `exit 0`, agreed with diagnostic-positive
  closure, and corrected the next scope to DRM panel power-on completion rather
  than TUI.
- After M7.7 completion, the ADB-measurable subsystem matrix moved to M7.9, and
  cleanup/package milestones shifted to M7.10/M7.11.
- M7.8 Opus scope and result reviews returned `exit 0`. Opus agreed that the
  strongest classification is post-enumeration / pre-first-retire-fence,
  approved M7.8 diagnostic closure, and recommended a combined M7.9 candidate:
  gate early DSI/DRM sysfs pokes while adding minimal SDM first-commit
  instrumentation.
- After M7.8 completion, the ADB-measurable subsystem matrix moved to M7.10, and
  cleanup/package milestones shifted to M7.11/M7.12.
- M7.9 Opus scope review returned `exit 0` and approved removing/gating early
  DSI/DRM sysfs pokes while adding minimal first-cycle visibility. M7.9 runtime
  review returned `exit 0`, accepted that the early pokes were not the root
  cause, and identified the source SDM logging path as non-live because the
  display stack is prebuilt.
- M7.10 was retargeted from subsystem sanity to DRM atomic interposition through
  the existing composer crash-capture shim. M7.10 completed diagnostic-positive
  for the trace path and diagnostic-negative for a DRM commit boundary: only
  `atomic_alloc` appeared, with no per-frame atomic add/commit.
- M7.11 was retargeted to Opus-approved SDM call-sequence interposition. It
  completed diagnostic-positive for the trace path and moved the active boundary
  to HWC/AIDL validate-present handoff: `CommitOrPrepare` returns
  `kErrorNeedsCommit`, then `Commit -> SetUpCommit` returns
  `kErrorNotValidated`.
- After M7.11 completion, the active next milestone is M7.12 HWC/AIDL
  validate-present handoff tracing. The ADB-measurable subsystem matrix moved to
  M7.13, cleanup moved to M7.14, and fixed-point packaging moved to M7.15.
- M7.14 now caps cleanup validation cycles at three service-level changes.
- M7.0 now allows M5d/M5e cherry-picks only if runtime evidence proves they
  block the active M7 display/runtime milestone and explicit approval is
  granted.
- The goal statement now allows "display blocker classified with next action" as
  a valid M7 success state.
