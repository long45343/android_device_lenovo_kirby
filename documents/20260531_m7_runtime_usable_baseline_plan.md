# TB321FU M7 runtime-validated usable strict-off baseline plan

Date: 2026-05-31

Device: Lenovo TB321FU (`kirby`)

Status: M7.2 complete-negative; M7.2a `/data` late-mount regression triage is next.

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
  the candidate regresses before framework boot because real `/data` is absent.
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
Do not wipe userdata
Do not wipe metadata
Do not change metadata key state
Do not weaken the safe path
Do not modify vendor blobs
Do not change fstab, AVB topology, slot layout, boot-chain topology,
  preserved stock images, or slot-B Recovery without explicit approval and
  reviewer/specialist involvement
```

M5d SELinux/sepolicy shrink and M5e AVB restoration stay outside M7 by default.
They may be cherry-picked into M7 only if runtime evidence proves a specific
item blocks M7.3 or M7.4, and only with explicit human approval, minimal scope,
and reviewer/specialist involvement.

Strict EBE remains parked. M7 does not reopen M3.3 stage-3b unless new evidence
satisfies the documented reopen criteria.

## Milestones

| Step | Status | Risk | Batchable | Goal |
|---|---|---:|---:|---|
| M7.0 roadmap freeze and risk gate | complete | low | no | Create and review this M7 plan; update roadmap pointers; no behavior change. |
| M7.1 post-M5 build artifact freeze | complete | medium | yes | Built and archived a full post-M5 image/artifact set without flashing; archived hashes, repo heads, boot-chain report, build target list, and proposed flash/rollback recipe. |
| M7.2 controlled slot-A post-M5 runtime validation | complete-negative / candidate deferred | high | no | Slot-A flash succeeded and ADB returned, but `/data` did not mount, `sys.boot_completed` stayed unset, zygote/gatekeeperd restarted, and the post-M5 candidate is not accepted as the M7 runtime fixed point. |
| M7.2a `/data` late-mount regression triage | next | medium/high | no | Determine why M7.2 timed out/failbacked without real `/data` after the Stock-ROM-for-charging cycle and decide whether to split, revert, or patch the post-M5 candidate. |
| M7.3 display/UI visible-boot frontier | blocked by M7.2a | medium/high | no | Resolve or classify the Lenovo-logo/stuck-screen concern only after M7.2 again reaches a runtime fixed point with `/data` mounted and framework boot at a later frontier. |
| M7.4 core tablet subsystem sanity matrix | pending | medium | yes, by measurement only | Measure core tablet subsystems on the M7 runtime fixed point; full matrix only if visible UI works, otherwise ADB-measurable subset only. |
| M7.5 remaining medium-risk M5a cleanup | pending | medium | small batches | Revisit security/vold/servicemanager DX cleanup only after M7.2/M7.3 fixed point; source/build first, then runtime validation. |
| M7.6 M7 fixed-point package and next-roadmap decision | pending | low | no | Archive the M7 fixed point, blockers, subsystem matrix, rollback notes, and decide the next roadmap branch. |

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
next action.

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

M7.2 exited via the regression/defer path. M7.3 is blocked until M7.2a restores
or re-establishes a runtime fixed point.

## M7.2a: `/data` late-mount regression triage

Purpose:

Classify and fix, split, or defer the M7.2 regression where ADB returns but real
`/data` is absent and zygote/system_server never survive.

Initial evidence:

```text
sys.tb321fu.deferred_late_mount_done=true
sys.tb321fu.deferred_late_mount_timeout=1
sys.tb321fu.failback_started=true
sys.tb321fu.init_user0_failed=1
vold: Failed to prepare /data/data: Read-only file system
zygote: Error creating cache dir /data/dalvik-cache/arm64 : No such file or directory
```

Rules:

```text
do not wipe userdata or metadata by default
do not proceed to M7.3 until /data and framework boot reach a later frontier
prefer read-only host/device evidence first
if a source change is needed, keep it scoped to the /data late-mount regression
```

Exit criteria:

- Root cause or next bounded hypothesis is documented, and
- the post-M5 candidate is split, reverted, patched, or explicitly deferred
  with evidence, and
- either M7.2 is rerun to a runtime fixed point or the roadmap records why it
  cannot proceed.

## M7.3: display/UI visible-boot frontier

Purpose:

Turn the user-visible Lenovo-logo/stuck-screen concern into either a working
visible UI baseline or a classified display/UI blocker.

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
beyond bounded init/config/product wiring, M7.3 may close by parking that
blocker with evidence and proceeding to M7.4 in ADB-measurable-only mode.

Exit criteria:

- Local screen reaches lockscreen/launcher, or
- a single evidenced display/UI blocker is named with next action and parking
  rationale.

## M7.4: core tablet subsystem sanity matrix

Purpose:

Measure practical tablet readiness on the M7 runtime fixed point without
batching broad fixes into the measurement step.

If M7.3 achieved visible UI, measure:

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

If M7.3 did not achieve visible UI, restrict M7.4 to ADB-measurable items:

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

## M7.5: remaining medium-risk M5a cleanup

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

## M7.6: fixed-point package and next-roadmap decision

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
- M7.4 now has a conditional full-matrix versus ADB-measurable-only gate.
- M7.5 now caps cleanup validation cycles at three service-level changes.
- M7.0 now allows M5d/M5e cherry-picks only if runtime evidence proves they
  block M7.3/M7.4 and explicit approval is granted.
- The goal statement now allows "display blocker classified with next action" as
  a valid M7 success state.
