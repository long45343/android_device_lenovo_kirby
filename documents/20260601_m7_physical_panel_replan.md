# TB321FU M7 physical-panel replan

Date: 2026-06-01

Device: Lenovo TB321FU (`kirby`)

Status: M7 roadmap revised; M7.3b physical panel present restoration is next and
M7.4 is blocked until the panel shows Android UI or the blocker is parked after
bounded experiments.

## Trigger

After M7.3 and M7.3a, the user confirmed that the physical tablet screen still
shows the Lenovo logo. This changes the interpretation of the M7.3 evidence.

M7.3 remains valid as a host-observable UI result:

```text
sys.boot_completed=1
init.svc.bootanim=stopped
DisplayManager reports Built-in Screen ON
WindowManager focuses org.lineageos.setupwizard/.WelcomeActivity
screencap returns the LineageOS SetupWizard welcome frame
```

However, that is not enough for a tablet-visible UI baseline. The local panel is
not receiving the composed frame.

## Artifact

Evidence and Opus review:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m7_physical_panel_replan_20260601-095315
```

Opus result:

```text
opus/opus_m7_physical_panel_replan.txt
exit 0
```

## Current Evidence

Fresh state after runtime wake:

```text
adb_state=device
slot=_a
sys.boot_completed=1
init.svc.bootanim=stopped
ro.crypto.state=encrypted
mWakefulness=Awake
DisplayDeviceInfo Built-in Screen state ON committedState ON
Display mode 1600x2560@60Hz
BrightnessEvent brt=0.39763778(83.0%) policy=BRIGHT
mCurrentFocus=org.lineageos.setupwizard/.WelcomeActivity
screencap sha256=0fb34043926e1a91dab37ff4ee2454fc2f800adfa22660fc01c189ad48349ee1
```

SurfaceFlinger state:

```text
Display 4630946359962947715 (HWC display 0)
Composition Display State isEnabled=true isSecure=true
usesDeviceComposition=false
usesClientComposition=true
active layers include SetupWizard, StatusBar, Taskbar, ScreenDecor
h/w composer state: No hardware layers programmed
```

Failure signature:

```text
DisplayBase::SetUpCommit: Commit: Corresponding Prepare() is not called
DisplayBase::CommitLocked: SetUpCommit failed 17
executePresentDisplay: error: NotValidated
presentAndGetReleaseFences: present failed ... NOT_VALIDATED (7)
trackPendingFrame: Invalid present fence
```

The post-wake log tail contained 65 matches for the `NOT_VALIDATED` /
`Prepare()` / invalid-fence signature.

## Reanalysis

The current boundary is not:

```text
boot stall
framework service failure
SetupWizard failure
brightness zero
panel power-off
```

The current boundary is:

```text
SurfaceFlinger has a composed client target, but QTI SDM/HWC does not validate
and present it to the physical panel.
```

Because the panel still displays the bootloader splash, `NOT_VALIDATED` is no
longer treated as cosmetic log noise. It is the primary physical-present
candidate.

## Revised Milestones

| Step | Status | Goal |
|---|---|---|
| M7.3 host-observable display/UI frontier | complete-limited | Keep the screencap/SetupWizard evidence, but do not count it as physical UI success. |
| M7.3a runtime disable-skip-validate probe | complete-negative | Runtime property injection is unavailable; no behavior change tested. |
| M7.3b physical panel present restoration | next | Make the physical panel show any Android UI frame, or exhaust bounded display-present experiments with evidence. |
| M7.4 core tablet subsystem sanity matrix | blocked/deferred | Resume only after physical UI works, or after M7.3b parks the display-present blocker and defines an ADB-only matrix. |

## M7.3b Plan

Purpose:

Restore physical panel presentation without changing fstab, AVB topology, slot
layout, recovery, userdata, metadata, or vendor blobs.

First flash cycle, single isolated property:

```text
vendor.display.disable_skip_validate=1
```

Rationale:

QCOM display source maps this property to `DISABLE_SKIP_VALIDATE_PROP`.
`HWCSession::GetCapabilities()` omits `Capability::SKIP_VALIDATE` when the
property is set. That directly targets the observed present-without-prepare
signature.

Second flash cycle, only if the first fails:

```text
vendor.gralloc.disable_ubwc=1
```

Optionally batch only closely related low-risk display composition properties
after Opus/human review. Keep the first cycle isolated to preserve signal.

Parallel read-only work:

```text
capture current Lineage display/gralloc/SF props and vendor display config
compare against available stock image/vendor config if readable offline
focus on UBWC, SDM feature flags, display config XML, and gralloc/composer blobs
```

## M7.3b Exit Criteria

M7.3b exits positive when:

```text
physical panel shows any Android UI frame beyond the Lenovo boot splash
screencap and physical display are consistent enough for human confirmation
SurfaceFlinger/HWC present errors disappear or are no longer continuous
slot-B Recovery and rollback path remain preserved
```

M7.3b exits parked when:

```text
disable_skip_validate persistent test is negative
UBWC/client-target persistent test is negative
read-only stock-vs-Lineage display config diff finds no low-risk config fix
remaining candidates require vendor blob swaps, kernel DRM/panel timing, or
  other approval-gated work
```

## Safety

Allowed by this replan:

```text
read-only ADB evidence collection
read-only offline stock-vs-Lineage display config comparison
single-purpose vendor.prop display-property builds
slot-A flash only after explicit approval
```

Not allowed without explicit approval:

```text
userdata or metadata erase
slot-B Recovery modification
fstab, AVB, slot layout, or boot-chain topology change
vendor blob replacement
kernel/DT/panel timing change
```
