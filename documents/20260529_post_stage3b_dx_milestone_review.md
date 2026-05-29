# TB321FU post-M3.3 stage-3b-dx milestone review

## Result

The milestone order was reviewed after M3.3 stage-3b-dx completed
diagnostic-negative.

Reviewed order:

```text
M3.3 stage-3c -> M3.5 evidence package -> M4 -> M5 -> M6
```

M3.4b remains dormant and conditional. It is not on the root-cause critical
path. Activate it only if future strict work is blocked by repeated physical
fastboot plus slot-B Recovery cycles or by unsafe repetition.

## Current boundary

Strict EBE is not a supported boot path.

The current fault boundary remains:

```text
vendor.keymint-qti post-exec pre-publication block
```

`vendor.keymint-qti` starts, forks, reaches post-exec, remains alive with
coherent init-observable metadata, but never publishes:

```text
android.hardware.security.keymint.IKeyMintDevice/default
```

M3.3 stage-3a found no safe init/service/property/SELinux/rc fix candidate.
M3.3 stage-3b-dx then found no new addressable stock-vs-Lineage mismatch beyond
already-tested rc/prestart differences and known diagnostic/shim vendor binary
state.

## External review

External Claude review was used as a read-only reviewer.

Artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/post_stage3b_dx_milestone_review_20260529-235632
```

Reviewer conclusions adopted:

- the `stage-3c -> M3.5 -> M4 -> M5 -> M6` order is sound;
- stage-3c must not produce a fix;
- M3.5 must produce a self-contained evidence package before M4;
- the specialist response may be deferred as `parked-complete`, but evidence
  completeness is not optional;
- M4 must stay limited to instrumentation retirement/gating;
- M5 high-risk items require per-item human approval and reviewer involvement.

## M3.3 stage-3c gate

Entry criteria:

- M3.3 stage-3a and M3.3 stage-3b-dx are complete diagnostic-negative.
- No stage-3b reopen criterion is currently satisfied.
- The current supported runtime remains strict-off slot-A boot with
  `sys.boot_completed=1`, `/data` mounted, and KeyMint/default present.

Exit criteria:

- Record strict-on as unsupported on the current evidence, or record new
  evidence that formally reopens stage-3b.
- Include the negative boundary, exact stage-3b reopen criteria, preserved
  safe-path state, and M3.5 evidence checklist.
- Do not make a behavior change, service-order change, vendor blob change,
  AVB/fstab/topology change, metadata operation, cleanup, or flash as part of
  stage-3c closure.

If a concrete fix candidate appears during stage-3c, stop and formally reopen
stage-3b with a new testable hypothesis, human approval, and reviewer
involvement before changing behavior.

## M3.5 gate

M3.5 is an evidence-package and specialist-handoff gate, not a device-tree fix
lane.

The package must be self-contained enough that a vendor/TZ/KeyMint specialist
can resume without oral context.

Required contents:

- producer lifecycle evidence;
- binder/proc block-site evidence;
- servicemanager and keystore2 evidence;
- strict transport evidence;
- stock-vs-Lineage KeyMint/QSEE/SPU comparison;
- secure firmware and relevant file hashes;
- image, flash, slot, and safe-path state;
- current strict-off runtime state;
- exact stage-3b reopen criteria and known non-candidates.

M4 may not start until M3.5 is either specialist-handoff-open or explicitly
`parked-complete`.

## M4 gate

M4 may start only after stage-3c closure and M3.5 package completion or
`parked-complete` status.

M4 scope is limited to retiring or gating instrumentation on the strict-off
supported baseline. M4 must preserve:

- `VDC_EBE_EXEC_BYPASS_BY_DEBUGGABLE`;
- the module-hash bypass;
- gatekeeperd post-mount replay;
- fresh-data skeleton dirs;
- a dormant/restorable strict re-entry harness.

M4 must not include SELinux policy shrink, AVB restoration, safe-path changes,
vendor-security behavior changes, or cleanup outside instrumentation gating.

## M5 and M6 gates

M5 runs after M4 under the strict-off baseline unless stage-3 creates a
strict-on supported baseline.

Risk split:

- M5a/M5b/M5c: medium-risk cleanup grouped by ownership and validated with
  strict-off boot.
- M5d: SELinux/sepolicy shrink; high risk, no unrelated batching, per-item
  human approval plus reviewer involvement.
- M5e: AVB verification restoration; high risk, reviewer/specialist gated, and
  dependent on M6.

M6 refreshes and verifies slot-B recovery/failback before any safe-path,
recovery, AVB, vendor-security, or recovery-shared sepolicy/ramdisk/fastbootd
change.

## Next action

Historical next action was M3.3 stage-3c close. It completed negative on
2026-05-30; see:

```text
device/lenovo/TB321FU/documents/20260530_m3.3_stage3c_close.md
```

Do not start M4 from intent alone. M3.5 evidence package completion or
`parked-complete` status is the cleanup gate.
