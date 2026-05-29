# TB321FU post-M4-entry milestone review

## Result

Future milestones were reviewed with Claude after M4 entry preparation completed.

Review artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/post_m4_entry_milestone_review_20260530-055546
```

Claude review:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/post_m4_entry_milestone_review_20260530-055546/claude_review.txt
```

Claude returned rc 0.

## Review Inputs

M4 entry preparation completed in:

```text
device/lenovo/TB321FU/documents/20260530_m4_entry_prep.md
```

M4 entry artifact:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m4_entry_prep_20260530-054223
```

Current boundary:

```text
vendor.keymint-qti post-exec pre-publication block
```

Strict EBE remains unsupported and is parked conditionally. M4 is
instrumentation retirement/gating on the strict-off baseline only.

## Claude Recommendations

Claude agreed that the next milestone should be the first M4
retirement/gating batch. It did not recommend another review gate before the
first batch.

Claude recommended splitting M4 into:

1. `M4.1`: first pure-diagnostic, zero-behavior-impact instrumentation batch;
2. `M4.2`: gated or conditional diagnostics that touch control flow but are
   expected to be inert under strict-off;
3. `M4.3`: load-bearing bypass audit and documentation freeze.

Claude recommended keeping M6 after M4 rather than moving it earlier because
M4 scope excludes recovery, safe-path, AVB, and vendor-security behavior
changes.

Claude also suggested wording M5 as strict-EBE conditional re-entry. That
numbering is not adopted as-is because the existing roadmap already reserves
M5 for cleanup/hygiene. The useful part is adopted as an unpark condition for
strict EBE work, not as a renumbering of M5.

## Adopted Milestone Order

The adopted order is:

```text
M4.1 -> M4.2 -> M4.3 -> M5 cleanup/hygiene lanes and M6 recovery/failback refresh
```

M6 does not need to move before M4. M6 has no dependency on M5, but it is
required before:

- AVB restoration;
- safe-path or Recovery changes;
- recovery-shared sepolicy, ramdisk, or fastbootd changes;
- vendor-security behavior changes;
- any future strict-EBE flash attempt.

Strict EBE remains parked unless all of these are true:

- new vendor blobs, secure firmware, paired stock images, upstream KeyMint
  behavior, or equivalent evidence materially changes the KeyMint publication
  boundary;
- M3.5b `parked-conditional` status is explicitly unparked by human approval;
- the new evidence satisfies the documented stage-3b reopen criteria or creates
  a new reviewer-approved strict lane.

## Immediate Next Milestone: M4.1

M4.1 is the immediate next milestone.

Purpose:

Retire or gate only pure-diagnostic instrumentation whose removal has no
intentional runtime behavior change under strict-off.

Entry criteria:

- M4 entry preparation is complete.
- M4 entry strict-off health artifact is accepted.
- Candidate list is narrowed from the 94 active non-document files to a small
  first batch.
- Every candidate is classified before editing as:
  - pure output-only diagnostic;
  - touches no protected bypass or load-bearing path;
  - not vendor-wrapper-adjacent;
  - not sepolicy shrink;
  - not fstab, AVB, recovery, safe-path, slot, metadata, or vendor-security
    behavior.

Preferred first-batch candidate class:

- standalone M3.x probe output such as log, trace, printf, or echo emission in
  `system/core`, `system/security/keystore2`, or device debug/init helper
  scripts, where the line has no branch, wait, property, assignment, service
  start, or mount side effect.

Exit criteria:

- selected diff is archived with the M4.1 evidence;
- build succeeds for the changed artifacts;
- strict-off slot-A boot reaches `sys.boot_completed=1`;
- `service list` still includes KeyMint/default, KeyMint/strongbox,
  `android.security.maintenance`, keystore2, and GateKeeper services;
- `/data` is mounted and encrypted/file-backed; do not require a stable dm-N
  index such as `dm-42` across future boots;
- protected bypass behavior remains intact;
- no broad cleanup or unrelated file churn is included.

## Deferred From M4.1

M4.1 has now completed. See:

```text
device/lenovo/TB321FU/documents/20260530_m4.1_boringssl_bootmark_retire.md
```

It retired only TB321FU BoringSSL self-test kmsg bootmarks and preserved the
self-test `exec_start` actions.

Post-M4.1 review further split M4.2 into M4.2a/M4.2b. See:

```text
device/lenovo/TB321FU/documents/20260530_post_m4.1_milestone_review.md
```

The next milestone is M4.2a classification-only.

## Deferred To M4.2a / Later

Defer to M4.2a classification or later:

- instrumentation that gates or changes control flow;
- instrumentation involving waits, sleeps, retries, properties, service starts,
  mount behavior, class starts, or execution order;
- vendor wrappers and vendor-security process adjacency;
- device or platform sepolicy removal;
- display/composer diagnostics;
- helper scripts that are part of flash, repair, recovery, fixed-point, or
  failback workflows.

Still prohibited across M4:

- `VDC_EBE_EXEC_BYPASS_BY_DEBUGGABLE` removal or weakening;
- module-hash bypass/replay removal or weakening;
- post-mount `gatekeeperd` replay removal;
- fresh-data skeleton-dir replay removal;
- deferred real `/data` late-mount path changes;
- slot-B LineageOS Recovery safe-path changes;
- vendor blob modification;
- `fstab`, AVB topology, slot layout, boot-chain topology, preserved stock
  image, metadata key-state, wipe, or format changes.

## Caveats Adopted

- The 94-file M4 inventory is not a removal list. M4.1 must classify candidates
  by behavior before editing.
- Future health checks should verify `/data` mount and encryption state rather
  than depending on a specific `dm-N` number.
- M3.4b dormant status should be re-checked at M4.3 exit.
- The inventory is scoped to known TB321FU-token matches and should not be
  treated as proof that no other diagnostic artifacts exist.

## Not Performed

This review did not perform:

- build;
- flash;
- reboot;
- device operation;
- strict replay;
- wipe, format, or metadata operation;
- image, vendor blob, fstab, AVB, topology, recovery, or safe-path change;
- instrumentation retirement or gating;
- cleanup.
