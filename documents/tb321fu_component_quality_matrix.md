# TB321FU component quality matrix

Last reviewed: 2026-08-13 JST

This matrix tracks the current `kirby` runtime rather than retaining a second
milestone history. Detailed chronology belongs in the linked milestone
documents and artifacts.

## Global invariants

- Scope every device command to `HA2C5K1V`.
- Preserve slot-B LineageOS Recovery as the safe path.
- Do not write userdata, metadata, pvmfw, slot B, or any boot-chain/AVB member
  without an explicit immutable manifest and authority for that exact scope.
- Before a coherent image transaction, run the applicable boot-chain,
  target-files/OTA, signing, and runtime-carrier gates. File presence alone is
  not consumer proof.
- Record durable state under `device/lenovo/kirby/documents/` and evidence
  under the named TB321FU artifact directory.

## Status key

- `positive`: the named current gate has direct positive evidence.
- `partial`: basic function is positive, but current or commercial-quality
  coverage remains incomplete.
- `open`: a present failure or missing basic implementation remains.
- `parked`: intentionally unsupported under the documented product boundary.

## Current baseline

The active tablet is the M9.709 FRP vendor/vbmeta carrier layered over the
M9.690 narrow UCSI vendor/ODM/vbmeta carrier, the M9.681 four-blob PERF
carrier, and the successful M9.677/M9.675 slot-A
`user` build. It has `ro.debuggable=0`,
uid-2000 non-root ADB, SELinux Enforcing, FBE encryption, setup complete, and
terminal Virtual A/B state `none`. This development-signing runtime is not a
commercial release. Official MindTheGapps remains a separate unchanged
package; its four system bases match exact anchors and updated Play/GMS remain
privileged system applications.

The M9.669 source-GKI component sanity and KeyMint gates report failures 0 /
pending 0 and pass 19 TEE samples, respectively; those broad gates have not
been repeated after the later M9.677 clean reinstall and M9.681 PERF carrier.
The three exact Stock kernel post-boot scripts remain packaged. M9.686 confirms
those values on M9.681. M9.704 independently confirms that the installed
M9.690 carrier still reaches four `walt` governors, minimum frequencies
556800/614400/499200/672000 kHz, Qualcomm LPM enabled, and `s2idle` before and
after its 75-second workload.

M9.672 closes the M9.650 power acceptance on the prior M9.669 runtime. Device history
shows 107m33s unplugged/folio-closed with 98.902% non-running suspend time,
96.867% full DeviceIdle, battery level 77% to 77%, no thermal event, stable
boot identity, and an empty crash buffer. The exact pre-unplug µAh value is not
available and is not inferred.

M9.674 restores and physically qualifies the M9.617/M9.634 Recovery A default-
off/manual-enable policy. Enable ADB and Apply update/sideload operate as
separate physical actions, sideload does not expose ordinary shell, cancel
returns to the menu without ADB, and Android returns non-root/Enforcing.
Recovery B remains preserved. M9.682 further closes the current Recovery-A
battery and fastbootd title regressions while retaining that security policy.

M9.683 proves the real M9.681 QTI perf2 provider remains registered and stable
over ten boots. M9.684 proves the operation gate fails closed on a paused
negative control. M9.686 then passes the reviewed same-process retry-cessation
proof over 75 seconds of foreground YouTube: 16/16 playing samples, 768 frame
progress, 60 Hz throughout, stable PERF/composer PIDs, power policy 10/10, and
zero provider, hint, target-init, fatal, restart, linker, thermal, or focused
AVC failure. M9.687 passes real camera still/video/preview retention and records
current-boot Prime streaming/downloaded plus L1/secure-codec evidence. M9.688
applies the human's explicit final Prime pass; the preceding non-root-boot
blackout remains a non-blocking recurrence observation. The saved M9.686
gfxinfo delta also closes bounded frame pacing, so `PERF-003` is closed.

M9.705 closes `SELINUX-UCSI-WAKEUP-001`. The stable UCSI2 wakeup prefix has
zero compiled numbered rules, passes 10/10 boots with one exact
`sysfs_wakeup` directory and mediated KWL row, and retains zero broad
`system_suspend -> generic sysfs` AVC. M9.698 screen, M9.701 folio and M9.702
USB interactions plus their explicit human observations pass. M9.704 also
closes the separate current-carrier PERF retention check without reopening
`PERF-003`.

M9.706 is the `SECURITY-FRP-001` root-cause/runbook authority. It confirms the exact
one-line Stock property omission and the existing node/policy/framework path,
but also proves that first startup may format FRP before service publication.
The qualified Recovery is uid 2000 Enforcing and cannot take a raw preimage.
M9.707 adds the Opus-5-approved host-only authorization consistency gate; its
7 positive and 52 negative fixtures prove phase/schema/drift separation and
zero `adb`/`fastboot` contact. It grants no authority. No FRP source, build,
raw-read or device action has occurred.
M9.708 supersedes its v1 schema after detecting the missing M9.706 boot-ID,
source-revision and complete dirty-state provenance. The v2 gate passes 7
positive and 75 negative throwaway-repo fixtures, including zero device-tool
and Git-write/unscoped contact, and has final Opus 5 approval. Human choices
were later supplied for the bounded M9.709 lane.

M9.709 restores the exact Stock property and passes the generated/live
property, exact node/context, three consecutive service-stable normal boots and
same-byte/version Finamp package-replace gate. All old missing-service/wrapper
messages, PDB E/F, focused AVC and install failures are zero. Exact AVB
reconstruction supersedes the frozen observer's mixed-child digest, and
INFO-priority first-secret absence is not misclassified as fatal. Opus 5
approves Gate E with zero blockers. This was direct candidate-positive evidence
but did not close `SECURITY-FRP-001` until the separately authorized M9.715
Gate F lifecycle below passed.

M9.710-M9.714 supply the reviewed one-reset Gate F contract and fail-closed
host observers. M9.715 consumed the exact human Choice-A authorization and
completed the real lifecycle. A private temporary PIN created the expected
LSKF/Gatekeeper FRP credential handle and survived one persistence reboot.
The human then performed exactly one qualified-Recovery factory reset,
observed `Data wipe complete`, LineageOS Recovery and plausible battery, and
enabled Recovery ADB only afterward. SetupWizard presented the explicit
previous-owner challenge, accepted one prior-account attempt, reached Home and
authenticated Play, and exactly one final normal reboot retained account count,
PDB, setup, user/debug-0/Enforcing/encrypted state and stable system_server.
No second reset, raw FRP access, fastboot, partition write, clean build or
ccache change occurred. Direct Recovery shell log access was denied by the
intended uid-2000 policy, so exact format counters are not inferred; the real
previous-owner challenge is the decisive product evidence. Current host tools
use adbd sync pull-to-stdout with exact transfer-summary removal and
pre-storage PII filtering, `/prop.default` for the manual-ADB policy, and exact
`stat` metadata for the FRP node.
`SECURITY-FRP-001` is closed at M9.715.

Primary evidence:

```text
device/lenovo/kirby/documents/20260806_m9.633_m9.634_camera_avc_fallback_final_release.md
device/lenovo/kirby/documents/20260809_m9.650_battery_drain_and_post_boot_power_regression.md
device/lenovo/kirby/documents/20260810_m9.666_guardian_status_pipe_inheritance_fix.md
device/lenovo/kirby/documents/20260810_m9.667_m9.669_snapshot_fetch_finalize_runtime_closure.md
device/lenovo/kirby/documents/20260810_m9.670_source_documentation_consistency_audit.md
device/lenovo/kirby/documents/20260810_m9.672_m9650_unplugged_screen_off_power_closure.md
device/lenovo/kirby/documents/20260810_m9.674_recovery_adb_default_off_physical_closure.md
device/lenovo/kirby/documents/20260811_m9.679_perf_ucsi_frp_implementation.md
device/lenovo/kirby/documents/20260811_m9.680_recovery_battery_fastbootd_identity.md
/mnt/ssd2/tb321fu_image_backups/m9669_snapshot_finalize_flash_20260810_hY0zoA
/mnt/ssd2/tb321fu_image_backups/m9686_perf_retry_cessation_playing_gate_20260811_01
device/lenovo/kirby/documents/20260811_m9.688_perf003_human_prime_closure.md
device/lenovo/kirby/documents/20260812_m9.709_frp_property_gate_e_candidate_positive.md
device/lenovo/kirby/documents/20260813_m9.715_frp_gate_f_runtime_closure.md
/mnt/ssd2/tb321fu_image_backups/m9688_perf003_human_prime_closure_20260811_01
device/lenovo/kirby/documents/20260812_m9.705_ucsi_wakeup_and_current_perf_retention_closure.md
device/lenovo/kirby/documents/20260812_m9.706_frp_dual_authorization_host_audit_and_runbook.md
device/lenovo/kirby/documents/20260812_m9.707_frp_authorization_gate.md
device/lenovo/kirby/documents/20260812_m9.708_frp_authorization_provenance_gate_v2.md
/mnt/ssd2/tb321fu_image_backups/m9702_ucsi_usb_strict_kwl_20260812_01
/mnt/ssd2/tb321fu_image_backups/m9704_m9690_perf_retry_cessation_workload_20260812_01
```

## Component matrix

| Component | Current state | Required next evidence | Completion boundary |
| --- | --- | --- | --- |
| Display/composer | `positive on current PERF carrier`: M9.686 proves composer-to-perf2 operation with one stable composer PID and bounded frame pacing: 768 frames, 10 janky/deadline-missed (1.3021%), two legacy janky, zero new missed-vsync, unchanged 8/12/14/16 ms percentiles and 60 Hz throughout. M9.688 accepts Prime as human pass; the prior blackout remains recurrence-only history. | Reopen only on a fresh visible blackout/static/noise, reset, import/present/atomic failure, process continuity loss, or PERF regression; start a watcher before reboot when practical. | Ordinary UI and protected/local video survive rotation and sleep/wake without black/static/noise, reset, process continuity loss, or PERF hint failure. |
| Touch/input | `positive`: fresh-setup touch, rotation, sleep/wake, NVT input, and folio lid input have direct prior evidence; M9.669 component sanity retains the input path. | Reopen on a current input, wake, gesture, or orientation regression. | Touch and lid input remain stable across setup, apps, orientation, and sleep/wake. |
| Wi-Fi | `positive`: M9.517 provides the Stock-compatible APF-v4 clamp and software-PNO fallback; M9.528 passes 60/60 screen-off samples over 5h02m with address/router renewal evidence. M9.669 boots with component sanity 0/0. | Collect before reconnect only if stale IPv6/NDP or screen-off reconnect failure recurs. | Saved-network boot/reconnect, IPv4/IPv6, NDP renewal, PNO, reboot, and user-off/airplane intent remain reliable. |
| Location / Maps | `positive for the advertised network/fused product`: source-GKI network/fused delivery and human Maps location passed. GNSS is not advertised in the default runtime. | Reopen only if the product begins advertising GNSS or network/fused location regresses. | Advertised location providers work and unimplemented GNSS is not falsely published. |
| Bluetooth | `partial`: framework, A2DP media, pairing/reconnect/buttons and prior human audio are positive; current component sanity has no blocker. HFP microphone and long suspend/reconnect coverage remain limited. | Representative HFP microphone plus longer suspend/reconnect/coexistence observation. | Media, call-like input/output, controls, and reconnect behave reliably without service instability. |
| Speaker/audio | `positive`: both physical speakers, acceptable stereo perception, volume, and no obvious distortion are human-confirmed. M9.623 closes QTI audio Codec2 ABI startup and M9.669 component sanity passes. | Reopen on a route, distortion, service-start, suspend/resume, or accessory-coexistence regression. | Speaker and core audio services remain stable across reboot, playback, sleep/wake, and USB/Bluetooth routes. |
| Microphone/audio capture | `partial-positive`: Recorder capture is human-positive and M9.634 camera recording produced valid AAC 48 kHz audio. Broad HFP/call-like and noisy-environment coverage is not complete. | HFP/call-like capture and longer/noise/level sanity only if part of the product target. | Built-in and expected accessory microphones capture intelligible audio without route or service regression. |
| Camera still/video | `positive on current PERF carrier`: M9.687 contains a real Lenovo/TB321FU 4160x3120 JPEG and a valid 2.685-second H.264 1080x1898 plus AAC 48 kHz mono MP4; the human confirmed still/video capture and preview-app replay. Current provider processes are running and no PERF failure accompanies the evidence. | Camera retention no longer blocks `PERF-003`; reopen only on a real preview/capture/provider/encoder regression or a reproducible camera-to-protected-video sequence interaction. | Exposed still/video/microphone paths work repeatedly without provider restart, broken encoder allocation, fatal, invalid output, or PERF regression. |
| Battery/charging | `positive with candidate-specific split`: M9.672 gives the long prior-runtime unplugged acceptance; M9.682 restores exact Recovery battery reporting and plug-marker behavior; M9.704 retains thermal status 0 and the exact M9.690 power policy across its 75-second workload. The long unplugged gate was not repeated on M9.690. | Retain ordinary unplug/replug/charging behavior; reopen on implausible reporting, drain, heat, or charge failure. | Reporting, charging, discharge, temperature, and charge counter remain plausible across powered and suspended use. |
| Power/suspend/resume | `positive historical plus current short workload/interactions`: M9.672 proves 98.902% non-running suspend plus 96.867% full DeviceIdle on M9.669. M9.698/M9.701 pass current screen/folio sleep-wake, and M9.704 proves the M9.690 carrier retains the governor/minimum/LPM/s2idle 10/10 contract and thermal status 0 during active playback; these do not transfer the long suspend result. | Reopen only for a new suspend, wake, drain, thermal, continuity, or post-boot policy regression. | Real suspend occurs with no abnormal wake source, thermal event, reboot, unreasonable screen-off drain, or PERF policy loss. |
| Folio/Hall | `positive current`: native bridge, Hall wakeup registration and prior `SW_LID` evidence remain; M9.701 records exact `lid_switch`, same-boot sleep/wake progression and explicit human automatic-open wake across the required temporary USB disconnect. M9.672 separately retains the 107m33s historical closed-to-open pass. | Reopen only for lid detection, sleep/wake, display/input, or drain recurrence. | Folio close sleeps and open wakes reliably without input/display loss or abnormal drain. |
| USB host/accessory | `partial overall, UCSI interaction positive`: Port0 mouse, keyboard, storage, DAC and aggregate workflows are human-positive. M9.702 proves exact port0 partner detach/attach, sink/device role return and explicit human cable action with the stable UCSI label. Port1 non-recognition remains a specification/capability classification, not a hidden pass. | Determine intended Stock/board Port1 data-role capability before treating it as a defect. | Each physical port matches its intended role while preserving charging, UCSI, gadget, and audio behavior. |
| Google Play/GApps | `positive current Android install`: the M9.677/M9.675 clean reinstall has exact official bases for Play, GMS, GSF, and SetupWizard; Play/GMS updates remain privileged, setup/login/install are complete, and M9.686 YouTube playback is foreground-positive. | Reopen on real login/catalog/install/update or privileged-base regression. | Separate official GApps remains coherent across update/reboot and Play account/install/update workflows. |
| Representative apps | `positive on current carrier`: M9.686 YouTube passes 75 seconds with bounded pacing on M9.681; M9.704 adds 75 seconds, 16/16 PLAYING, 74790 ms progress and 881 frames with no PERF/thermal failure on M9.690. M9.687/M9.688 Prime streaming/downloaded is human-positive with secure-codec support, and the final human product judgment is pass. | Reopen on a reproduced application, frame-pacing, thermal, foreground/background, suspend, or PERF regression. | Representative apps survive normal foreground/background, network, suspend, and accessory use without PERF regression. |
| Media codecs/protected playback | `positive by machine support plus final human judgment`: M9.687 has human-visible Prime streaming/downloaded playback after reboot, 27 current-boot Widevine hardware-security-level session opens, and four secure QTI HEVC records up to 1920x1080 with zero scoped PERF/display/fatal failure. M9.688 records explicit human Prime pass; the prior blackout remains non-blocking recurrence history. | Preserve the seven-file QTI video contract and exact Stock gralloc/vmmem pair. Reopen on recurrence and collect before reboot when practical. | Local, camera, and protected media play/record without fallback-only breakage, fatal, reset, black video, DRM-grade, or PERF regression. |
| Recovery/safe path | `positive current Recovery A and preserved B`: M9.682 retains M9.674 default-off/manual enable and one-action sideload/menu/Android-return behavior, restores plausible battery and plug state, and shows `kirby (TB321FU)` in fastbootd. The verified installer/status-pipe path retains M9.666's real add-on pass. | Repeat for a new Recovery or full release candidate; otherwise reopen only on ADB, sideload, menu, battery, title, Enforcing, or safe-path regression. | Safe Recovery remains bootable and usable without automatic ADB, false battery/title state, or weakened Android/Recovery SELinux policy. |
| KeyMint/StrongBox | `positive on M9.669, not repeated on M9.681`: the 95-second gate passes TEE operations and continuity; unusable SPU StrongBox is not published. No M9.686 PERF failure implicates security services, but this does not transfer the full gate. | Repeat for a release candidate or on any TEE/service/StrongBox regression. | TEE KeyMint/Gatekeeper/Keystore2 work; unsupported StrongBox remains absent. |
| Strict EBE | `parked`: unsupported at the documented vendor KeyMint publication boundary. | Reopen only with a focused producer/publication design and safe rollback. | Not part of the supported strict-off product closure. |

## Immediate priority

1. Keep `PERF-003` closed at M9.688. Retain the previous Prime blackout as a
   recurrence-only observation; reopen only on new evidence and collect before
   reboot when practical.
2. Keep the five-file PASR provider parked and unselected unless a measured
   workload-scale target-init defect attributable to PASR or a required
   memory-offline feature appears.
3. Keep `SELINUX-UCSI-WAKEUP-001` closed at M9.705. Preserve the stable-prefix
   rule, narrow compiled-policy scope, M9.701 citation correction, M9.702
   old-fail/addendum pairing and fixed interaction collectors.
4. Keep `SECURITY-FRP-001` closed at M9.715. Preserve the exact Stock property,
   PDB publication, one-reset challenge/recovery evidence, no-raw-FRP boundary,
   and the repaired observer transport/metadata checks. Reopen only on missing
   service/property, wrong node/label, SetupWizard owner-challenge failure,
   unrecoverable account acceptance, or post-reset persistence regression.
5. Do not start a clean build, delete `out`, or clear/disable ccache until the
   human gives new explicit authorization. No current PERF result grants that
   authorization.
6. Before treating the vendor-payload static helper as a promotion gate, remove
   its two identical audio copy-destination duplicates through the owning
   generation path and separate four staged-only GNSS/XTRA/LOWI DT_NEEDED
   findings from selected-image dependencies. These host findings are not an
   observed M9.681 component failure.

## Evidence discipline

Every promotion update must name the artifact, build/runtime image state,
slot and safe-path state, direct positive evidence, negative/failback wording,
and remaining unproven gates. Historical success does not silently prove a
new carrier, and current source behavior must not be described more strongly
than its actual checks.
