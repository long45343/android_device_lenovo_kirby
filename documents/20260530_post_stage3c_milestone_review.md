# TB321FU post-M3.3 stage-3c milestone review

## Result

The milestone order was reviewed after M3.3 stage-3c closed negative.

Adopted order:

```text
M3.5a evidence package assembly
-> M3.5b handoff / park disposition
-> M4 instrumentation retirement
-> M5 cleanup and hygiene
-> M6 recovery/failback refresh
```

M3.4b remains dormant and conditional. It is not a root-cause milestone and is
not next.

## Current boundary

Strict EBE remains unsupported on the current evidence.

The closed stage-3 boundary is:

```text
vendor.keymint-qti post-exec pre-publication block
```

The producer remains alive with coherent init-observable metadata, but does not
publish:

```text
android.hardware.security.keymint.IKeyMintDevice/default
```

No safe init/service/property/SELinux/rc or stock-vs-Lineage fix lane remains
open on the current evidence.

## External review

External Claude review was used as a read-only reviewer.

The first invocation did not return a usable review body. A shorter retry
produced the adopted review.

Usable review artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/post_stage3c_milestone_review_retry_20260530-001602/claude_review.txt
```

Reviewer conclusions adopted:

- `M3.5 -> M4 -> M5 -> M6` is sound after stage-3c.
- M3.5 should be split into package assembly and handoff/park disposition.
- M4 must not begin until M3.5b records a disposition and strict-off health is
  rechecked at M4 entry.
- Wording that implies strict EBE is an active reachable target, or that
  stage-3a/stage-3b-dx/stage-3c remain open, should be retired or explicitly
  superseded.
- Immediate next action should be M3.5a evidence package assembly with no new
  diagnostics.

## M3.5a gate

M3.5a is evidence package assembly. It is not investigation and not a fix lane.

Entry criteria:

- M3.3 stage-3c negative closure is recorded.
- Existing M3.2/M3.3/M3.4 artifact paths are known or discoverable.
- The current supported strict-off runtime state is recorded or can be
  referenced from the stage-3c runtime artifact.

Exit criteria:

- A single self-contained artifact directory or archive exists.
- It contains or indexes:
  - the stage-3c closure rationale;
  - producer lifecycle evidence;
  - post-exec producer evidence;
  - binder/proc block-site evidence;
  - servicemanager and keystore2 evidence;
  - strict transport evidence;
  - stock-vs-Lineage KeyMint/QSEE/SPU evidence;
  - secure firmware and relevant file hashes;
  - image hashes, flash recipes, slot state, safe-path state, and current
    strict-off runtime baseline;
  - a summary of what was ruled out and why;
  - exact stage-3b reopen criteria and known non-candidates.
- No new strict replay, behavior change, cleanup, flash, or device-tree fix is
  performed as part of M3.5a.

## M3.5b gate

M3.5b is handoff / park disposition.

Entry criteria:

- M3.5a package exists and is self-contained enough to resume without oral
  context.

Exit criteria:

- A written disposition records one of:
  - `specialist-handoff-open`: the package is ready for a vendor/TZ/KeyMint
    specialist and follow-up ownership is explicit;
  - `parked-complete`: strict EBE remains a known unsupported configuration for
    the current vendor blob set, the evidence package is the terminal
    deliverable, and no further strict work is planned;
  - `parked-conditional`: strict work is parked, with explicit reopen
    conditions such as new vendor blobs, upstream KeyMint HAL changes, new
    paired-lane AVC evidence, or new stock-vs-Lineage ordering evidence.
- M4 entry is explicitly opened or remains blocked.

## M4 entry conditions

M4 must not begin until all of the following are true:

- M3.5b disposition exists and is recorded.
- M3.4b dormant status is explicitly acknowledged.
- Strict-off runtime is freshly verified at M4 entry, including boot completion,
  KeyMint service publication, and basic keystore health.
- Every instrumentation artifact is enumerated before removal or gating begins.
- M4 scope exclusions are written down:
  - no SELinux policy shrink;
  - no AVB restoration;
  - no safe-path or recovery re-exploration;
  - no vendor-security behavior changes;
  - no removal of load-bearing strict-off bypasses;
  - no broad cleanup outside instrumentation retirement/gating.

## Obsolete wording to retire

After stage-3c, roadmap text must not imply that strict EBE is still an active
reachable target for the current vendor blob set. It must not describe
init/service/property/SELinux/rc fixes as current candidates.

Stage-3a, stage-3b-dx, and stage-3c are closed. M3.4b is dormant/conditional,
not queued as the next milestone.

## Next action

Historical next action was M3.5a evidence package assembly. It completed on
2026-05-30; see:

```text
device/lenovo/TB321FU/documents/20260530_m3.5a_evidence_package.md
```

Historical next action was M3.5b handoff / park disposition. It completed on
2026-05-30 with `parked-conditional` disposition; see:

```text
device/lenovo/TB321FU/documents/20260530_m3.5b_park_disposition.md
```

M4 is now the next milestone, but only as entry-gated instrumentation
retirement/gating on the strict-off baseline.

Post-M3.5a review update, now superseded by the M3.5b result above:

- M3.5b was the immediate next milestone after M3.5a completion.
- Default M3.5b disposition was `parked-conditional` unless a real specialist
  handoff owner or explicit terminal user decision existed.
- M4 is instrumentation retirement/gating on the strict-off baseline, not
  functional strict-EBE boot.
- M4 entry requires a timestamped strict-off health artifact and a committed
  instrumentation inventory before removal or gating begins.

See:

```text
device/lenovo/TB321FU/documents/20260530_post_m3.5a_milestone_review.md
```
