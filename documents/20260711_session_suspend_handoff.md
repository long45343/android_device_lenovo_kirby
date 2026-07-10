# TB321FU Session Suspend Handoff

Date: 2026-07-11 JST

## Why This Exists

The user paused active bring-up work to update/restart Codex and switch to the
next model. This document is the short restart landing page for the next
session. Read it after `AGENTS.md`, then read the referenced active progress
and milestone files before touching the device or source.

## Stop Point

No build, flash, long-running test, or background dev server is intentionally
left running by this suspend point.

The last technical work was M8.128:

```text
device/lenovo/TB321FU/documents/20260711_m8.128_qti_audio_codec2_aac_direct_smoke.md
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/qti_audio_mediacodec_aac_direct_m8128_20260711_0520
```

Boundary:

- M8.126/M8.127: QTI audio Codec2 service/publication is positive under
  `codec2::default2`.
- M8.128: direct `c2.qti.aac.hw.decoder` is negative for MP4 AAC-LC and ADTS
  AAC-LC at the PAL/DSP input-queue path.
- AOSP `c2.android.aac.decoder` passes on the same MP4 input, so the failure is
  scoped to the QTI AAC hardware path.
- Temporary root ADB used for the harness was cleaned up; final ADB is
  shell/non-root.

## Last Known Runtime State

From `cleanup_unroot_final_state.txt` and a final live scoped ADB check:

```text
device serial: HA2C5K1V
slot: _a
sys.boot_completed: 1
system_server_start_count: 1
c2audio service: running
ADB uid: shell
service.adb.root: 0
service.adb.tcp.port: empty / 0
wifi framework: ON
bluetooth framework: ON
```

Slot-B LineageOS Recovery safe path was untouched.

## Git / Tree Notes

- Device repo has new documentation for M8.128 and this suspend handoff.
- Plan repo should mirror the suspend/M8.128 update.
- Vendor repo has pre-existing unrelated dirty/untracked work from earlier
  bring-up branches. Do not clean, revert, or commit unrelated vendor changes
  as part of restart.
- Top-level `/mnt/ssd2/lineage-23-TB321FU` is a multi-repo workspace, not a
  single Git repository.

## Do Not Do On Restart

- Do not run unscoped `adb` or `fastboot`; always use `-s HA2C5K1V`.
- Do not touch slot-B Recovery or the safe-path bundle.
- Do not modify `fstab.qcom`, AVB topology, slot layout, boot-chain topology,
  `userdata`, or `metadata`.
- Do not start a flash or destructive data operation until the new session has
  read `AGENTS.md`, `tb321fu_active_progress.md`, this file, and the relevant
  milestone document.
- Do not repeat the M8.128 QTI AAC direct smoke as a first move; it is already
  documented. Reopen only if a changed image/config is being tested or stock
  runtime comparison is selected.

## Practical Restart Sequence

1. Read:

   ```text
   AGENTS.md
   device/lenovo/TB321FU/documents/tb321fu_active_progress.md
   device/lenovo/TB321FU/documents/20260711_session_suspend_handoff.md
   device/lenovo/TB321FU/documents/20260711_m8.126_c2audio_default2_publication.md
   device/lenovo/TB321FU/documents/20260711_m8.128_qti_audio_codec2_aac_direct_smoke.md
   plan/plan.md
   ```

2. Confirm state without changing it:

   ```bash
   git -C device/lenovo/TB321FU status --short
   git -C vendor/lenovo/TB321FU status --short
   git -C plan status --short
   adb -s HA2C5K1V get-state
   adb -s HA2C5K1V shell 'id; getprop ro.boot.slot_suffix; getprop sys.boot_completed; getprop init.svc.vendor-qti-media-c2audio-hal-1-0; getprop service.adb.root; getprop service.adb.tcp.port'
   ```

3. If resuming technical work, choose the next lane explicitly:

   - QTI audio lane: stock/current c2audio, PAL, RFSA, DSP module,
     XML/property/seccomp/config comparison around `aac_dec_module.so.1`.
   - External accessory lane: reopen the M8.123 Wi-Fi ADB accessory-watch path
     only with human-ready physical timing, then test HID and mass storage in
     separate confirmed windows.
   - Speaker lane: prefer stock runtime comparison or deliberate lower-level
     instrumentation for the AWINIC `0x34`/GPIO120-low boundary; avoid casual
     unbind/rebind.

## Prompt For The Next Session

Paste the prompt below into the next Codex session after the model update:

```text
AGENTS.md を読んで、/mnt/ssd2/lineage-23-TB321FU の TB321FU LineageOS 23 bring-up を再開してください。

まず次の引き継ぎ資料を読んでから、まだ実装・flash・adb root・長時間試験は開始せず、現在状態と次に着手すべき候補を短く報告してください。

- device/lenovo/TB321FU/documents/tb321fu_active_progress.md
- device/lenovo/TB321FU/documents/20260711_session_suspend_handoff.md
- device/lenovo/TB321FU/documents/20260711_m8.126_c2audio_default2_publication.md
- device/lenovo/TB321FU/documents/20260711_m8.128_qti_audio_codec2_aac_direct_smoke.md
- plan/plan.md

重要条件:
- adb/fastboot は必ず `-s HA2C5K1V` を付ける。
- slot-B LineageOS Recovery safe path を絶対に弱めない。
- fstab/AVB/slot layout/boot chain/userdata/metadata は触らない。
- vendor repo の既存 dirty/untracked 差分は勝手に戻さない。
- M8.126/M8.127 で QTI audio Codec2 publication は positive、M8.128 で QTI AAC 直接 decode は PAL/DSP input-queue path negative。AOSP AAC control は PASS。
- Google Photos は user-confirmed PASS。

状態確認だけなら以下を scoped で実行して構いません:
`git -C device/lenovo/TB321FU status --short`
`git -C vendor/lenovo/TB321FU status --short`
`git -C plan status --short`
`adb -s HA2C5K1V get-state`
`adb -s HA2C5K1V shell 'id; getprop ro.boot.slot_suffix; getprop sys.boot_completed; getprop init.svc.vendor-qti-media-c2audio-hal-1-0; getprop service.adb.root; getprop service.adb.tcp.port'`
```
