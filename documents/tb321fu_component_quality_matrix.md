# TB321FU component quality matrix

This matrix tracks the path from bring-up positives to tablet/commercial-quality
behavior. A component is not complete just because one smoke lane is positive.
Completion requires repeatable evidence, negative-case coverage where relevant,
and no known regression against the safe path.

## Global invariants

- Scope all device commands to `HA2C5K1V`.
- Preserve slot-B LineageOS Recovery as the safe path.
- Do not change `userdata`, `metadata`, AVB topology, slot layout, `fstab`, or
  boot-chain images without explicit approval.
- Before high-risk image changes or regression investigations, run
  `python3 tools/tb321fu/check_boot_chain.py --checks all`.
- Record evidence under the TB321FU session artifact root and durable state
  under `device/lenovo/TB321FU/documents/`.

## Status key

- `positive`: strong evidence for the named gate.
- `partial`: basic function works, but commercial-quality coverage is missing.
- `open`: no current positive evidence or a known unresolved issue remains.
- `parked`: intentionally unsupported on current evidence.

## Feature implementation vs hardening

Classify open work by capability state. A catalog/spec-expected capability that
does not currently work on TB321FU LineageOS is feature implementation. Once the
capability works at a basic functional level, repeated validation, soak,
suspend/resume retention, transition checks, and regression resistance are
hardening.

Prioritize feature implementation before hardening. Hardening infrastructure is
useful only after it does not hide an unimplemented catalog-level capability.
Exception: if the only remaining feature implementation work requires human
physical operation or human confirmation, no human response is available, and no
other feature implementation item remains, hardening may proceed while that
feature lane remains explicitly open.

## Evidence boundary

M8.159-M8.167 wrappers, validation plans, preflight, command-plan capture,
gatecheck, report generation, and the human-observation worksheet are execution
infrastructure. They do not advance a component from `open` or `partial` to
`positive` until the corresponding runtime artifacts and human observations are
collected and reviewed. Treat missing, indirect, or `PASS_CANDIDATE` gatecheck
output as unproven, not complete.

## Current baseline after M8.601

M8.600/M8.601 promote the source-built GKI candidate as the active kernel
baseline for continued hardening. Automated source-GKI post-flash watch,
three-cycle reboot soak, and component sanity passed with zero failures, and
the human Gate 7 spot check found no regressions for home display, touch,
Wi-Fi traffic, speaker audio, camera photo/video smoke, abnormal heat/reboot/
noise-screen/blackout, folio sleep/wake, and USB accessory smoke. M8.651 and
M8.675 reconfirmed the same basic tablet smoke lane as human-positive.

The source-GKI promotion did not itself close Prime Video. Subsequent M8.985 /
M8.986 work fixed the tested downloaded protected-video display and Back-exit
boundary; M8.991 aligns its closure checkers. M8.990 also passes the 1802-second
machine-observed awake USB charging/thermal interval. Remaining final closure
work includes Prime audio/size/streaming fields, source-GKI GPS-less location,
Google Play real-update evidence, suspend/resume and repeated folio evidence,
representative-app/accessory human workflows after the M8.994 machine baseline,
and strict Gate 7 all-pass.

M9.039 records a new current Prime load failure where YouTube playback works
but Prime does not load video. The evidence is pre-player: Prime stays in
`MainActivity`, no `PlayerActivity`/codec/secure-video trace appears, Widevine
sessions still open, and Amazon/A2Z resolver checks return loopback or
unresolved answers for blocked-looking endpoints. Treat DNS/API filtering as
the next isolation step before reopening display/composer or DRM source work
for this specific symptom.

M9.041 then captured a different current regression after the player reached
secure playback: visible video was audio-only because protected RGB
client-target import failed (`drmPrimeFDToHandle` / `CreateFbId` /
`HandlePrepareError`). M9.042 flashes the single Fable5-reviewed branch that
exempts secure video from client-fallback suppression while keeping protected
client target enabled, and M9.046 records the user's report that Prime Video
now plays properly again on that runtime. This is a positive human observation,
not final packet closure, because no live `PlayerActivity` watcher artifact was
captured during the restored playback.

M8.997 restarted `vendor.camera-provider` with SIGPIPE before the next shutter.
M8.998 introduced the minimal DT_NEEDED constructor guard; M8.999 adds one
801930-byte rear JPEG and one graceful Back with full PID continuity and a
clean post-Back watch. The later M9.010 Prime vendor-only flash temporarily
overwrote that guard on the active runtime, so M9.034 rebuilds and flashes a
current `vendor_a` that keeps the M9.010 Prime/display properties while
restoring the guard. Post-flash runtime proves the SIGPIPE ignore bit
`SigIgn=0000002000001000`, guard hash, stable provider/cameraserver PIDs, two
cameras, idle CPU 0, and strict log 0. This advances the stop to a current
guard-restored one-run diagnostic positive, but does not prove the forced-
client-death trigger, repeatability, the remaining matrix, or camera closure.

## Component matrix

| Component | Current state | Required next evidence | Completion boundary |
| --- | --- | --- | --- |
| Display/composer | `partial`: physical boot/setup/home display is human-observed positive; historical Direct-KMS evidence exists. M9.037 adds a current read-only M9.034 baseline with display ON, 1600x2560/400 dpi, secure/protected-buffer internal panel flags, and no preflight crash/restart. | M8.166 rotation and sleep-wake-display artifacts; reopen M7 display only if physical display regresses. | Normal boot display, touch interaction, rotation/display state, suspend/resume, and no recurring composer/display fatal regressions across ordinary tablet use. |
| Touch/input | `partial`: touch is working in tablet essentials, with human-confirmed rotation following, pinch/multitouch, and edge gestures. M9.037 confirms the current read-only baseline still exposes `NVTCapacitiveTouchScreen` and `TB321FU Folio Lid` input. | M8.166 touch-interaction artifact plus suspend/resume and longer setup/home/app use evidence. | Touch remains stable across orientation, sleep/wake, and representative apps. |
| Wi-Fi | `partial`: boot auto-enable guard, user-off negative, reboot soak, and airplane negative are positive. M9.037 adds a current read-only baseline with Wi-Fi enabled/connected/validated and 2/2 pings to both 8.8.8.8 and google.com, with non-root ADB preserved. | M8.163 manual-toggle, reconnect, ADB-coexistence, and screenoff-retention artifacts; longer guard flash/dirty cases and roam checks. | Wi-Fi state respects user intent, survives reboots, reconnects reliably, and does not regress ADB/Wi-Fi coexistence. |
| Location / Maps network-fused | `pass-ready current closure gate`: M8.992 is machine-positive on source-GKI for network/fused providers/deliveries, Maps/GMS permissions, Wi-Fi, expected no-GPS/GNSS feature/provider, and hashes. M9.003 records the human source-GKI blue marker near the expected Wi-Fi/network-derived location; the active packet location checker passes pending=0/fail=0. GNSS fix/TTFF is not a default-runtime requirement. | Preserve the packet pass; add Maps-specific suspend/resume/network-transition soak only when materially extending commercial hardening or triaging a regression. | Google Maps current-location works through network/fused providers, no GPS feature is advertised by default, and location behavior survives ordinary app, suspend/resume, and network transitions. |
| Bluetooth framework | `partial`: framework ON; headset media output is system-positive and human-audible; human confirmation covers pairing, reconnect, media audio, and accessory buttons. M9.037 confirms current Bluetooth ON, crash count 0, A2DP offload enabled, declared Bluetooth/A2DP/HFP/HID services, and known headset metadata, but no accessory was connected during this baseline. | M8.161 Bluetooth A2DP/HFP accessory lane plus suspend/resume and longer reconnect soak. | Representative Bluetooth accessories behave like stock for media and controls without framework instability. |
| Speaker/audio | `positive`: speaker output exists, and M8.284 human confirmation proves both physical speakers output sound with acceptable left/right and up/down perception, volume, and no obvious distortion. M9.037 read-only baseline shows current speaker route, active media AudioTrack routed to speaker, audio services running, and strict speaker-audio filter empty. The M8.237 UCSI GPIO359 override remains the current preservation boundary for USB-C interaction. | Hardening: long playback, suspend/resume, repeated reboot, accessory coexistence, and regression checks after future UCSI/audio changes. | Speaker path remains stable, stereo quality stays acceptable, and USB-C paths are preserved. |
| Microphone/audio capture | `partial`: LineageOS Recorder app microphone capture is human-confirmed with no obvious quality issue. | M8.161 mic-capture lane, camera-video mic capture and playback, permission behavior, noise/level sanity, and call-like/HFP paths if expected. | Built-in mic captures intelligible audio in recorder/video/call-like paths without routing regressions. |
| Camera still / QR camera / video | `partial`: historical human front/rear photo, 1Password QR, and tested Aperture video paths remain positive. M9.034 restores the provider SIGPIPE guard on the current M9.010-derived vendor runtime with `SigIgn=0000002000001000`, provider PID 3500, cameraserver 1803, guard hash `daed6b6cf2044de42e0568462d063021eaa5538b95cb3e04d1eab378aa858baa`, error/strict zero, and idle CPU 0. M8.999 remains the only guarded one-rear-still/Back diagnostic with an 801930-byte JPEG. | Separately review whether to exercise the exact forced-client-death trigger or proceed one scenario at a time. Rear repeatability, front/wide/video/third-party, image quality, thermal, and stress remain unproven; never force-stop a live client outside an explicit diagnostic. | Front/rear still, exposed lenses, video, microphone-through-video, and representative third-party camera paths work repeatedly without provider restart, ERROR residue, or forced-client teardown dependency. |
| Camera matrix | `partial`, current guard-restored one-run diagnostic positive: M8.997 is the historical provider SIGPIPE stop. M8.998/M8.999 established the guard design and one rear-still/Back run; M9.034 restores the guard to the active current vendor image after the M9.010 overwrite and passes the read-only runtime check with stable PIDs, two cameras, no error residue, and no CPU spin. The exact M8.997 live-client-death trigger was not reproduced. | Keep broad M8.159 execution paused. A separate reviewed one-run decision must choose either a controlled trigger reproduction with crash capture/failback or the next single matrix scenario. Do not run loops or infer repeatability from M8.999/M9.034. | Camera behaves acceptably across exposed lenses, still/video, orientation, and representative third-party apps with no provider/cameraserver restart or CamX/CHI fatal/runtime error. |
| Battery/charging | `partial`: Android and Recovery reporting are complete-positive. M8.990 passes a 1802-second awake USB charging watch with 58/58 valid samples, continuous charging, 99-to-99 percent battery, 29.1-30.1 C battery temperature, thermal status 0, and stable machine identity. M9.037 adds a current read-only USB-powered baseline at level 100, battery temperature 33.9 C, Hall bridge running, and empty strict crash/ANR filter. | Unplug/replug and discharge behavior, suspended charging, longer practical-load charging, and suspend/resume validation. | Battery level/charging state is accurate in Android/Recovery and remains stable through sleep/wake and longer charge cycles. |
| Power/suspend/resume | `pass-ready current closure gate with observed power-off ToDo`: M8.990 validates a 1802-second awake USB charging/thermal interval with 58/58 samples, thermal status 0, 29.1-30.1 C battery, and stable machine identity. M9.003 records repeated folio close/open suspend/resume with no black/static/noise, abnormal heat, or reboot; the active packet power checker passes pending=0/fail=0. M9.047 observes `POWER-001`: Android power-menu shutdown reached low-level shutdown, ADB disappeared, and the device returned with a new boot ID and `boot_reason=shutdown,userrequested`; the user also observed Port0 power in the powered-off/apparently-off state appearing to trigger OS or debug-mode boot. | Preserve the charging/thermal/suspend pass; keep `POWER-001` open for an A/B physical matrix: shutdown with no new cable/power change versus shutdown followed by Port0 power application, plus root/recovery pstore or bootloader reason if available. Extend unplugged practical-load/drain and longer normal-use coverage as soak evidence, not as a reason to discard the current gate. | Tablet sleeps/wakes reliably, powers off from Android UI, powers back on normally, preserves user-visible component state, and does not introduce abnormal drain. |
| Folio/Hall | `partial`: native bridge, Hall wakeup registration, generated `SW_LID` input, and M8.651 physical close/open sleep/wake behavior are positive. | Longer/repeated folio close-open soak plus post-resume component snapshots. | Physical folio behavior matches expected tablet UX without blocking input or wake. |
| USB host/accessory | `partial with Port0-positive current gate`: M9.003 records human-positive Port0 aggregate/accessory, USB DAC/audio, mouse, keyboard, and storage workflows; the practical-app packet checker passes. Port1 did not recognize the tested accessory and remains an explicit low-priority specification/platform investigation rather than being silently treated as positive. | Determine stock/board-intended Port1 data-role capability, then classify non-recognition as expected hardware behavior or fix it. Preserve Port0/UCSI/AWINIC/charging coexistence behavior. | USB-C host/accessory behavior works with representative peripherals while preserving charging/audio constraints; every physical port matches its intended stock capability. |
| Google Play/app installs | `pass-ready current closure gate`: prior GMS/Play permission and target-SDK 37 foreground-service fixes remain positive. M9.003 records Japanese system/Play UI, a new Chrome install, a real Prime update from 3.0.462.2647 to 3.0.462.2847, and successful offered updates for ChatGPT, Google Photos, and Maps; packet-side Play evidence passes pending=0/fail=0. | Preserve repeated install/update behavior and revisit only on a real Play/catalog/provisioning regression or clean-data qualification run. | Play installs, updates, permissions, and account-backed app features work consistently beyond the now-closed Google Photos-specific sync/backup gate. |
| Representative practical apps | `pass-ready current closure gate`: M9.012 refreshes package/version/integration state on M9.010 for 1Password, Prime, Firefox, AdGuard, and Kindle; all-five launcher/HOME/resume focus and PID continuity pass with zero retries. Firefox survives Wi-Fi loss/validated recovery with positive RX deltas, machine identity is stable, strict/fatal/privacy/hash gates pass, and Fable5 returned NO-BLOCK. M9.003 supplies direct human UI, Port0 USB, and Discord HFP observations; packet-side evidence passes pending=0/fail=0. | Preserve normal-use soak and reopen only for an app-specific crash, hang, thermal, permission, background, network, or integration regression. Actual notification delivery and non-Wi-Fi transitions were not claimed by this gate. | Representative apps and external workflows remain positive across foreground/background, network, suspend/resume, and accessory use with no app-specific crash, hang, thermal, permission, or integration regression. |
| Media codecs/playback | `partial, active M9.042 M9.010-family candidate`: QTI Codec2/audio and WFD HDCP publication remain positive, and Prime opens hardware-secure Widevine sessions. M9.010 fixes the deterministic protected seek/sleep/wake reset with Commit-side post-PowerOn target admission. Streaming x2/downloaded x2 exact runs keep machine identity, clear in 2-4 frames, and show zero overrun; one downloaded cycle safely suppresses the exact old kill signature. M9.041 later captured an audio-only secure-player regression from protected RGB client-target import failure. M9.042 adds the single secure-video client-fallback exemption while keeping protected client target enabled; M9.044 flashes it to `vendor_a` with non-root preflight pass, M9.046 records the user's report that Prime now plays properly again, and M9.048 maps the helper/checker path for M9.042 runtime fields. | Collect a live M9.042 real-title `PlayerActivity` watcher artifact, then complete explicit real streaming/downloaded human video/audio/no-black/no-static/no-hang/no-heat/exit fields. Use the M9.048-capable helper/checker path before packet transfer, then finish varied wake, ten-minute stream, Back-exit, human latency, and approximately 24-hour soak promotion gates. Synthetic M9.013/M9.048 fixtures are not closure evidence, and M9.046 alone is not packet closure. | Common media formats and protected playback paths play/record without fallback-only behavior, crashes, severe quality issues, static/noise/reboot on exit, or unexpected DRM-grade regression from the Stock ROM bootloader-unlocked baseline. |
| Recovery/safe path | `positive`: slot-B LineageOS Recovery battery+ADB safe path is known-good. | Keep untouched during ordinary bring-up; refresh only with explicit safe-path work. | Recovery remains bootable, ADB-accessible, and battery-visible as the failback path. |
| Strict EBE | `parked`: unsupported on current evidence at `vendor.keymint-qti` publication boundary. | Reopen only with a focused KeyMint/publication plan. | Not part of current strict-off tablet-quality closure. |

## Immediate priority

1. Preserve slot-B Recovery and safe-path invariants for all feature work.
2. Treat source-GKI as the active hardening baseline after M8.601. Do not
   reopen baseline promotion unless a new kernel regression appears.
3. Preserve M9.042 as the active Prime protected-playback candidate. It keeps
   the M9.010 PowerOn guard contract, adds only the secure-video client-
   fallback exemption, and has a human restored-playback report in M9.046. The
   exact former reproducer remains machine-positive on streaming and downloaded
   paths, but real Prime closure still needs a live M9.042 `PlayerActivity`
   watcher plus explicit streaming and downloaded/new-download human video/
   audio/no-black/no-static/no-hang/no-heat/exit env fields, the M9.048-capable
   helper/checker path, and the promotion matrix. Do not make more display/composer or DRM source changes for Prime
   unless the audio-only/no-player symptom recurs under captured M9.042
   evidence.
4. While the remaining Prime closure fields are pending, continue
   hardening from the clean M8.861 `HARDENING_QUEUE.md` or
   `tb321fu_current_hardening_queue.sh --queue`: DRM Info/Widevine app behavior,
   GPS-less network/fused Maps location, Google Play update when a real update
   exists, the `POWER-001` shutdown/Port0 power-trigger A/B matrix after the
   M9.047 observation, remaining power suspend/resume/folio/load coverage after
   the M8.990 awake charging pass, human practical-app/accessory workflows after the
   M8.994 machine baseline, safe-path
   closure, and strict Gate 7 all-pass preparation.
5. Preserve M9.034 as the current camera guard-restored runtime baseline,
   with M8.999 as the only guarded rear-still/Back one-run diagnostic. Broad
   matrix execution remains paused. Before another runtime camera action, make
   a separate reviewed one-run decision between controlled M8.997-trigger
   reproduction and the next single matrix scenario; do not jump to loops,
   thermal/stress, or repeated recording.
6. Continue hardening only after the corresponding feature path works at a basic
   functional level.

## Evidence discipline

Every matrix update must name:

- artifact directory;
- build or runtime image state;
- slot state and safe-path state;
- positive evidence;
- negative/failback wording;
- remaining unproven gates.

## 2026-07-11 M8.203 GNSS/GPS quality note

GNSS/GPS is not commercial-quality or complete. Stock/reference payloads declare
location/GPS capability and current vendor packaging now stages the GPS
permission XML plus `gps_diag.cfg`, but the runtime provider path is still not
identified or published. Treat GPS as a feature implementation gap requiring
reviewed implementation and runtime validation, not as a hardening-only item.

M8.240 supersedes the implementation boundary: GPS permission XML and
`gps_diag.cfg` are now staged, but runtime still has no GNSS provider. A
Y700-style source-built QTI HIDL 2.1 GNSS service builds but crashes in
`Gnss::Gnss()` and blocks boot completion; it was rolled back. Do not repeat
that source HAL enablement blindly.

## 2026-07-11 M8.204 quality matrix update

- Microphone: basic Recorder-app recording is positive with normal observed
  quality. Bluetooth HFP microphone remains unconfirmed.
- Speaker: not commercial-quality complete. Audio quality is normal, but only
  the lower speaker in portrait orientation outputs; second-speaker/stereo path
  remains feature implementation.
- Prime Video/Widevine: app operation is positive, but HD-quality/DRM behavior
  is not commercial-quality complete because download-quality capacity indicates
  SD-class behavior.
- USB: corrected by M8.207 as unconfirmed. USB-C hub, mouse/keyboard, storage,
  and USB audio physical recognition remain feature implementation /
  human-runtime validation gates, not hardening-only.
- Bluetooth: pairing, reconnect, media audio, and buttons are positive. HFP mic
  remains open.
- Display/touch: rotation, pinch/multitouch, and edge gestures are positive;
  longer daily-use soak remains hardening.

## 2026-07-11 M8.208/M8.209 quality matrix update

Vendor config/payload staging is now more aggressive per user direction:

- Camera video/media: Stock media codec/performance XMLs are staged and
  packaged; M8.235 proves the tested Aperture video immediate-stop path after
  the CCodec persistent input-surface fix, while front/rear video coverage,
  video audio playback, exposed lens modes, and third-party camera lanes remain.
- Audio/Bluetooth/USB audio: full staged `sku_pineapple` audio mixer/resource
  config surface is packaged but speaker second-channel, Bluetooth HFP mic, and
  USB audio remain unverified.
- Prime Video/Widevine: Stock Widevine/DRM/CAS payloads are staged and packaged
  but HD/L1-equivalent behavior remains unverified.

## 2026-07-11 M8.210 GNSS/GPS quality update

GNSS/GPS is still not commercial-quality complete. Stock GPS permission/config/
library payloads are staged and packaged, but there is no runtime evidence yet
for GPS provider publication or a real GNSS fix. Treat this as feature
implementation pending build/flash/runtime validation.

## 2026-07-11 M8.211 quality gate update

Commercial-quality completion is still unproven. The next quality gate is a
vendor-only image carrying the staged media/audio/DRM/GPS payloads, followed by
post-flash evidence collection and human validation. Speaker second-channel may
remain open after this gate because the active UCSI GPIO359 source fix still
requires a separately staged source-built `ucsi_glink.ko` override.

## 2026-07-11 M8.212 quality update

Reference-derived property brush-ups are staged for HFP, USB audio, speaker
protection/VBAT/HIFI behavior, camera behavior, and volume-step polish. This is
not runtime proof; commercial-quality completion still requires the next image
and validation.

## 2026-07-11 M8.236/M8.237 quality update

- Camera video: the tested Aperture video path is now runtime-positive and
  human-confirmed. The follow-up camera-provider thermal runaway was mitigated
  at runtime and now has a TB321FU Aperture severe-thermal release guard. Treat
  camera as coverage/hardening unless a new feature regression appears.
- Speaker/AWINIC: the identified UCSI GPIO359 actor is gated off in the
  flashed runtime (`legacy_dpdm_gpio_switch_enabled=N`), and AWINIC `5-0034`
  plus `5-0037` are both bound with GPIO120/GPIO128 high. Speaker completion
  still requires human physical stereo confirmation and USB-C regression
  checks.

## 2026-07-11 M8.238/M8.239 quality update

- Google Play services / Play Store: current data updates now inherit product
  privileged system-app status from Google-signed base APK anchors, and the
  observed privileged-permission crash is fixed in the short post-flash check.
  Clean-userdata GApps provisioning and Play update soak remain open.
- M8.281: a later Play Store target-SDK 37 install regression is fixed by a
  product sysconfig `bg-restriction-exemption` scoped to `com.android.vending`.
  The post-flash evidence includes `product_a` boot completion and
  `com.openai.chatgpt` installed by `com.android.vending`.
- Widevine/DRM: CAS, `IDrmFactory/widevine`, and `IDrmFactory/wfdhdcp` are now
  published together after the WFD HDCP vendor payload import. This does not
  yet prove Prime Video HD/L1-equivalent playback; keep that as feature
  validation.
## 2026-07-12 M8.243 GNSS/GPS quality update

GNSS/GPS remains not commercial-quality complete and not implemented. The
current active runtime has no GNSS HAL/provider, process, device node, or
PackageManager GPS feature. Current DTB/DTBO surfaces do not show a GNSS device.
Stock/current `vendor_boot.img` `gnss_adc*` strings are from common pinctrl
modules, not a provider path. The next GNSS gate requires a real
TB321FU/SM8650-compatible provider stack or Stock runtime proof before another
implementation attempt.
## 2026-07-12 M8.245 Widevine/Prime Video quality update

Widevine/Prime Video HD remains not commercial-quality complete. Exact ZUX Stock
`qseecomd` is now active and the diagnostic qseecomd trace shim is no longer in
the executed path, but Widevine still falls back to L3 with
`USING_L3_BAD_KEYBOX` / `Bad Level 1 Root of Trust`. The remaining gap is
root-of-trust/keybox validation, not stale `liboemcrypto.so` or qseecomd trace
instrumentation.

## M8.246 StrongBox RKP

- Status: system-positive after Stock-equivalent `vendor.spu.rkp_enabled=true`.
- Evidence: `device/lenovo/TB321FU/documents/20260712_m8.246_strongbox_rkp_enable_property.md` and runtime artifact `/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/strongbox_rkp_property_runtime_20260712_005231`.
- Boundary: StrongBox RKP service publication is fixed; Widevine remains L3 and is tracked separately under media DRM/root-of-trust.

## M8.247 Widevine Stock properties

- Status: runtime-positive for Stock property implementation and app-triggered HAL marker improvement; human validation pending for Prime Video HD/download quality.
- Evidence: `device/lenovo/TB321FU/documents/20260712_m8.247_widevine_stock_props.md` and runtime artifact `/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/widevine_stock_props_runtime_20260712_010057`.
- Boundary: prior root-of-trust fallback marker is absent in DRM Info-triggered capture; Prime Video decisive L1/HD result is not yet proven.

## M8.248 Speaker AudioTrack channel probe

- Status: runtime-positive for software stereo route reaching both AWINIC smart amps; physical stereo audibility still human-gated.
- Evidence: `device/lenovo/TB321FU/documents/20260712_m8.248_speaker_audiotrack_channel_probe.md` and artifact `/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_audiotrack_channel_probe_20260712_011232`.
- Boundary: AudioPolicy/AudioFlinger/PAL/AWINIC driver path is not currently mono-collapsed. If the human still hears only one speaker, continue with AWINIC profile/calibration, physical mapping, or Stock runtime register/profile comparison.

## 2026-07-12 M8.249 practical app integration update

- Camera video recording: human-positive after the Aperture fix. Treat as
  feature-complete for current camera video scope unless a fresh regression is
  reported; longer soak belongs to hardening.
- Thermal after camera video: workaround/root-cause branch is currently
  positive. Follow-up artifact
  `/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/thermal_after_practical_collect_20260712_012650`
  shows thermal status 0 and no runaway process.
- Practical apps: read-only platform integration is system-positive for
  1Password, Prime Video, Firefox, AdGuard, and Kindle. Interactive account/app
  behavior remains human-gated and should not be counted complete until the user
  confirms the specific workflows.

## 2026-07-12 M8.250 Widevine update

- Widevine implementation boundary: system-positive after replacing active
  `liboemcrypto.so` with the TB321FU ZUI/ROW stock blob. Prime Video and Kindle
  both reach MediaDrm `opened_security_level=5` after requesting level 6.
- Prime Video app-quality boundary: still human-gated. The user must re-check
  HD/download-quality UI after M8.250. If still SD, the next branch is not basic
  L1 session open, because that is now positive.
- Thermal after M8.250: status 0 after flash and Prime launch; no runaway process
  observed.

## 2026-07-12 M8.251 build-output hygiene update

- Build/release image hygiene: root `vbmeta.img` is now valid after disabling
  product-out pvmfw image generation for the preserved stock pvmfw partition.
- Boot-chain preflight: `check_boot_chain.py --checks all` is fully positive
  again with zero failures and zero warnings. No flash was performed for this
  fix.

## M8.252 human-gate collector update

Camera video recording is human-positive after the prior recording-release fix,
and the current baseline thermal snapshot is normal with no sustained runaway
process visible. The new read-only collector records system-side evidence for
Prime Video, speaker, USB host/accessory, Bluetooth HFP, folio, practical apps,
and thermal/core state. It does not by itself close physical or account-dependent
gates. Remaining human gates are Prime HD/download quality, physical speaker
stereo, USB host/accessory devices, Bluetooth HFP mic, folio close/open, and
interactive practical-app workflows.

## M8.254 speaker update

Speaker system-side stereo routing is positive on the active image. The
AudioTrack physical probe completed left/right/both playback, with AudioFlinger
stereo speaker routing and channel-selective AWINIC activation: left activates
`5-0034`, right activates `5-0037`, and both activates both. Thermal state stayed
normal. Speaker remains feature-implementation pending only the human physical
audibility result; if both portrait speakers were heard, move it to hardening.

## M8.255 Widevine/Prime update

App-visible build tags now align with the stock release-key fingerprint:
`ro.build.tags`, system/product/system_ext/vendor/odm partition tags are all
`release-keys` on the active image. The device remains `userdebug`, debuggable,
and bootloader-unlocked/orange for bring-up safety. Widevine secure-session
runtime remains positive for Prime Video and Kindle with `opened_security_level=5`.
Prime Video HD/download quality is still not closed until human app observation
confirms the quality selector/playback behavior.

## M8.256 Prime Video logspam thermal update

Camera video recording is human-positive. The new abnormal heat report did not
show an active camera/media/system CPU runaway when sampled; thermal status was
0 and current temperatures had normalized. Recent logcat instead showed
Prime Video app-level `getAccessToken` warning spam while
`com.amazon.avod.thirdpartyclient` was running. The workaround force-stopped only
Prime Video, after which the process was gone, CPU was idle, and thermal status
remained normal.

`tb321fu_app_compat_collect.py` now detects package-local repeated log messages
through logcat PID mapping and records them in `logspam_app_compat_redacted.txt`.
The post-workaround M8.255 representative-app/Play collection has empty strict
fatal/ANR/native-crash filters for 1Password, Prime Video, Firefox, AdGuard,
Kindle, Play Store, GMS, and GSF. This is a practical-app hardening/watch item
unless recurrence blocks normal use or reveals a platform integration failure.
Prime Video HD/download quality remains a separate feature gate.

## 2026-07-12 M8.257 GNSS/GPS quality update

GNSS/GPS remains not commercial-quality complete and not implemented. M8.257
stages an SM8650 QTI AIDL GNSS payload and closes its immediate runtime linker
dependencies (`android.hardware.gnss-V3-ndk` plus Health HIDL/AIDL libs), but
service startup still crashes in
`android::hardware::gnss::aidl::implementation::Gnss::Gnss()+984`. The final
active image intentionally does not publish a GNSS VINTF fragment or init AIDL
interface, so Android boots normally and no GNSS provider or GPS feature is
visible. Treat GNSS as feature implementation blocked on the constructor crash
and TB321FU-compatible GNSS runtime assumptions.

## 2026-07-12 GNSS / camera / thermal delta

- Camera video recording: human-positive. The earlier LineageOS camera video
  failure is no longer an open feature implementation item.
- GNSS/GPS: system-positive after M8.258. `gnss_service` runs, GNSS AIDL is
  VINTF/service-manager visible, and `android.hardware.location.gps` is
  PackageManager-positive. Remaining quality gate is physical satellite fix,
  TTFF, and production treatment for disabled `loc_launcher`.
- Thermal/runaway: Prime Video token/logspam was handled earlier by runtime
  force-stop and app-compat logspam collection. After the final GNSS image,
  sampled CPU top entries were idle and thermal status was 0; no `loc_launcher`
  crash loop remained.

## 2026-07-12 GNSS companion daemon delta after M8.259

- GNSS/GPS remains system-positive: `gnss_service` is running, GNSS AIDL is
  registered, and GPS is PackageManager-positive.
- `mlid` is now packaged and running.
- `slim_daemon` is packaged but not yet proven active through `loc_launcher`.
- `loc_launcher` no longer has the `libsqlite.so` linker failure, but still is
  not production-persistent.
- Remaining GNSS implementation gates are `lowi-server`/`libwpa_client.so`,
  `xtra-daemon` dependency closure, `loc_launcher` persistence, and physical
  satellite fix/TTFF validation.

## 2026-07-12 M8.260 matrix update

- GNSS/location: system-positive through QTI AIDL publication and companion
  layer. `gnss_service`, `loc_launcher`, `mlid`, `lowi-server`, `xtra-daemon`,
  and `slim_daemon` all run after boot, and `android.hardware.location.gps` is
  PackageManager-positive. Remaining gate: physical satellite acquisition,
  TTFF, fix quality, and field stability.
- Thermal/practical apps: M8.256 Prime Video workaround remains effective on the
  M8.260 lane; final samples report `Thermal Status: 0` and no process runaway.
## 2026-07-12 M8.261/M8.262 addendum

- Camera video: human-confirmed normal. Keep as feature-complete; continue only
  hardening/regression checks.
- Speaker/AWINIC: M8.261 packages TB321FU Kirby `aw882xx_acf.bin` and stock MTP
  ACDB. Runtime boot/AWINIC parse is positive. Physical stereo audibility is
  still pending human confirmation with the staged left/right WAV probe.
- Widevine/Prime Video: M8.262 packages the remaining stock HDCP
  provisioning/manager payloads and preserves Widevine/wfdhdcp publication.
  Prime Video HD/download-quality remains pending human app validation.
- Thermal/practical apps: after the HDCP flash, the initial post-boot app
  restore spike settled without intervention. Delayed sample was
  `Thermal Status: 0`, `800%cpu` mostly idle, and Prime Video at 0% CPU.

## 2026-07-12 M8.263 addendum

- Practical apps: non-interactive package/process/log smoke found no target-app
  crash/native-crash/ANR evidence. 1Password/Firefox credential lower layers and
  AdGuard VPN lower layers are present. Interactive account/UI workflows remain
  human gates.

## 2026-07-12 M8.264 addendum

- Current-state hardening: after the latest vendor flashes, ADB, boot-complete,
  thermal status, Widevine/wfdhdcp/CAS service publication, GNSS service
  publication, USB/Bluetooth/audio service-manager presence, feature
  declarations, and AWINIC dual-address visibility remain positive in a
  no-reboot snapshot.
## 2026-07-12 M8.265 addendum

- Reboot hardening: one normal Android reboot after the recent vendor changes
  returned to boot-complete in the 90-second window and preserved DRM/CAS,
  GNSS, USB, Bluetooth audio, audio framework, feature declarations, and AWINIC
  dual-address visibility. Transient post-boot app/thermal load settled without
  workaround.
## 2026-07-12 M8.266 addendum

- Power/idle hardening: a 90-second screen-off idle window retained ADB, boot
  state, battery/USB charging reporting, thermal status, service-manager
  visibility, and low post-wake CPU load. Longer suspend/charging/battery-drain
  validation remains open.
## 2026-07-12 M8.267 addendum

- Battery/charging hardening: a 5-minute USB-powered screen-off idle soak kept
  ADB, boot-complete, USB-powered charging telemetry, thermal status, low CPU
  load, and key service-manager visibility. Battery level advanced from 38% to
  39%; battery temperature decreased. Longer charging and unplug/replug
  validation remain open.

## M8.268 DRM/CAS lazy startup and thermal delta

- Camera video recording: feature-complete by human confirmation; remaining work
  is hardening only.
- Widevine/DRM: post-M8.268 runtime reports L1, HDCP 2.3 max, production-ready,
  and lazy startup without the previous Widevine add-factory boot abort.
- CAS: converted from non-lazy APEX startup to lazy service; explicit
  `ctl.interface_start aidl/android.hardware.cas.IMediaCasService/default`
  publishes `IMediaCasService/default`.
- Thermal/practical apps: Prime Video was force-stopped as immediate workaround;
  no runaway process remained in final samples and `Thermal Status` was 0.
- Residual risk: Dolby C2 tombstone remains separate hardening if user-visible
  media playback/recording impact appears.

## M8.269 DRM/CAS reboot persistence delta

- DRM/CAS lazy startup survived one normal reboot.
- Widevine starts through the lazy AIDL path after reboot and republishes
  `IDrmFactory/widevine`.
- CAS starts through the lazy AIDL path after reboot and republishes
  `IMediaCasService/default`.
- No CAS/Widevine boot abort recurrence in the M8.269 reboot sample.
- Boot-immediate practical-app CPU load settled after 90 seconds; final state was
  idle with `Thermal Status=0`.

## 2026-07-12 M8.270 updates

- Camera video recording: feature-positive by human confirmation. Remaining camera items are hardening only.
- Boot/runtime heat: improved to positive for the observed runaway boundary. Early zygote Required-key abort is absent after the system-side `disabled` zygote fix; post-fix thermal status is 0 and 60-second idle skin is 37.916 C.
- Boot sequencing debt: system/core zygote disabled patch is narrow and effective, but remains platform patch debt for later ownership review.

## 2026-07-12 M8.271/M8.272 matrix update

- Camera video: human-positive for LineageOS camera recording start/stop. Treat camera feature implementation as complete; remaining camera items are hardening unless a fresh regression appears.
- Thermal/runaway: M8.270 zygote deferred-start fix prevents the observed early app_process64 dalvik-cache key abort loop. Immediate post-fix and idle thermal state are non-critical. Track longer power/idle checks as hardening.
- Speaker/AWINIC: UCSI GPIO359 actor is currently gated off and both AWINIC I2C nodes are bound. Physical stereo quality remains human-pending; if still one-sided, investigate audio routing/PAL/resource-manager/ACDB/channel mapping next.
- Widevine/Prime Video: Widevine framework metrics show hardware-secure-all session capability. Prime Video SD-like quality remains unresolved and needs Prime-specific evidence before changing DRM blobs or production/security profile.

## 2026-07-12 M8.273 matrix update

- Speaker/AWINIC: resource-manager config now matches the active ZUX stock generation for Pineapple MTP. Runtime speaker route remains stereo at AudioFlinger/AudioPolicy level. Physical stereo confirmation remains pending.

## 2026-07-12 M8.274 matrix update

- Prime Video / Widevine: production-profile `user` lane is implemented but not
  yet runtime-positive. The first `user` flash lost host-visible transport; the
  identified cause was debug-only TB321FU USB gadget setup, not a DRM blob
  failure. Corrected `vendor.img` is built and awaits flash after physical
  transport recovery.
- ADB/USB peripheral: secure ADB on `user` is now a specific feature gate. USB
  gadget/configfs setup must run independently of `ro.debuggable`; only root ADB
  enablement remains debug-only.

## 2026-07-12 M8.275 matrix update

- Speaker/AWINIC: Y700 reference static comparison shows the active Pineapple
  MTP mixer file is already identical. TB321FU now also carries the Y700-aligned
  `vendor.audio.feature.external_speaker.enable=false`,
  `vendor.audio.feature.external_speaker_tfa.enable=false`, and
  `vendor.audio.feature.wsa.enable=false` properties for the AWINIC SmartPA
  path. Runtime physical stereo remains unproven until the pending `vendor_a`
  flash can be applied.

## 2026-07-12 M8.276 matrix update

- Audio/app compatibility: TB321FU now packages the Y700-aligned standard
  `android.hardware.audio.low_latency` vendor feature XML. Runtime
  PackageManager confirmation is pending the next `vendor_a` flash.
- Bluetooth HFP: static HFP/SCO mixer and resource-manager paths are present;
  microphone/HFP behavior still requires human interactive validation.

## 2026-07-12 M8.277 component matrix update

- Boot / A-B recovery: slot-A userdebug development lane restored positive after
  production-profile user build hang. Slot A is Android-boot-positive and marked
  successful through the AIDL boot HAL; slot-B Recovery remains preserved.
- Prime Video / Widevine: app-level SD-quality symptom remains unresolved. The
  attempted `user` production-profile lane is now a parked failure boundary until
  targeted evidence is available.
- Build process: future image builds must back up the previous flashable image
  generation before start; see `AGENTS.md` and M8.277.

## 2026-07-12 M8.278-M8.279 component matrix update

- Speaker/AWINIC: UCSI GPIO359 mitigation is active in the loaded override module;
  framework policy remains stereo-capable. Status is software-positive / physical
  stereo human-pending.
- Boot / user production profile: added no-USB timeout trigger for deferred
  late-mount to address the parked `user` build Lenovo-logo hang. Status is
  userdebug no-regression positive; `user` build still unproven.
- Build process: M8.279 confirms the new previous-generation image backup rule was
  followed before a generated image was overwritten.

## 2026-07-12 M8.284 speaker / Prime Video quality update

- Speaker/AWINIC: physical stereo is human-positive. Both speakers output sound;
  left/right and up/down perception, volume, and obvious distortion are
  acceptable. Remaining speaker work is hardening/regression.
- Prime Video / Widevine: practical HD-quality behavior is human-positive for
  current evidence. Some titles show highest quality around `1.5GB`. Remaining
  protected-media work is hardening/regression and title/account variability.

## 2026-07-12 M8.285 DRM Info hardening update

- DRM Info app compatibility: `com.androidfung.drminfo` crashes on start in
  `MobileActivity.onCreate` with a Google Mobile Ads null-object path. DRM
  factories remain service-manager visible, and prior M8.282 Widevine
  hardware-secure Prime evidence still stands. Track this as DRM/Widevine
  practical-app hardening, not as a protected-playback feature regression.

## 2026-07-12 M8.286 Maps network-location update

- Location: TB321FU is now treated as GPS-less. Previous GNSS/GPS publication is
  superseded for the default runtime because Google Maps has location permission
  and GMS network/fused providers register, but all providers report
  `last location=null` and Maps sends high-accuracy GPS requests to a dead
  satellite provider. Default vendor packaging now disables GPS feature/GNSS AIDL
  publication unless `TB321FU_ENABLE_GNSS_STACK=true` is explicitly set. Current
  feature gate is Wi-Fi/network/fused current-location in Google Maps.

## 2026-07-13 M8.612 GPS-less location closure boundary

- The default commercial-quality requirement is GPS-less network/fused
  location, not physical GNSS satellite acquisition. Earlier GNSS/GPS
  implementation experiments remain useful history, but they are superseded
  for final default-runtime closure by the TB321FU hardware boundary and
  M8.286/M8.390 Maps network-location evidence.
- Google Maps current-location UI was human-positive before source-GKI. Final
  post-source-GKI closure still needs a source-GKI recheck or strict Gate 7
  location pass, but a missing GNSS satellite fix/TTFF must not be used as a
  blocker unless the product target is explicitly changed to the opt-in GNSS
  reference lane.

## 2026-07-12 M8.287 USB external accessory interim update

- USB host/accessory remains feature implementation, not hardening. Physical
  direct USB-C audio and USB-A mouse through an Apple USB-C adapter both failed
  to enumerate as real USB devices even though `port0` reported `dfp`/`host`.
- The failure boundary is before USB audio, HID/input, or storage class handling:
  `/sys/bus/usb/devices`, `/dev/bus/usb`, ALSA cards, and input devices did not
  gain an external device.
- USB mass-storage is still pending. If it also fails to enumerate, the next
  implementation branch should focus on Type-C/UCSI/DWC3/xHCI/VBUS/role-policy
  and gadget/host coexistence.
- Evidence: `device/lenovo/TB321FU/documents/20260712_m8.287_usb_external_accessory_interim.md`.

## 2026-07-12 M8.287 USB storage addendum

- USB storage also fails before external device enumeration. `port0` reports
  host/DFP, but there is no USB device node, no external removable block device,
  and no vold public volume.
- With USB audio, HID mouse, and storage all failing at the same layer, USB
  host/accessory is an active feature implementation failure. Next work should
  target shared Type-C/UCSI/DWC3/xHCI/VBUS/role retention and gadget/host
  coexistence.

## 2026-07-12 M8.288 Folio/Hall update

- Folio/Hall remains feature implementation. The virtual `TB321FU Folio Lid`
  input device and `SW_LID` capability exist, and framework policy is
  `LID_BEHAVIOR_SLEEP`, but physical close did not produce a pressed/closed lid
  state, no controlled `getevent` transition was captured, and the device stayed
  awake with display on.
- Next fix should target the Folio/Hall bridge or Hall input source, not the
  framework lid-sleep policy.

## 2026-07-13 M8.600/M8.601 source-GKI baseline update

- Source-GKI is promoted as the active hardening baseline. The final Phase 1
  artifact is
  `/mnt/ssd2/tb321fu_image_backups/source_gki_phase_command_plan_m8598_20260713_061344/phase1_pipeline_harness_retry2_20260713_105202`,
  and the promotion record is
  `/mnt/ssd2/tb321fu_image_backups/source_gki_phase_command_plan_m8598_20260713_061344/phase1_pipeline_harness_retry2_20260713_105202/promotion_record_after_human/promotion.md`.
- Human post-source-GKI smoke checks are positive for home display, touch,
  Wi-Fi traffic, speaker audio, camera photo/video, no abnormal heat/reboot/
  noise-screen/blackout, folio sleep/wake, and USB accessory smoke.
- Prime Video protected playback remains blocked and is not solved by the
  kernel baseline change.
- Final commercial-quality closure still requires DRM Info app behavior,
  Google Play update availability, long-run power/thermal/charging/
  suspend-resume, representative practical-app workflows, and strict Gate 7
  all-pass evidence.

## 2026-07-13 M8.865 Prime/queue matrix sync

- Prime Video protected playback remains the active feature blocker. The current
  retest target is the M8.851 slot-A `vendor_a` runtime with secure-video
  transition validation enabled, entry=2 frames, exit=8 frames, and exit
  client-composition guard=30 frames. Use the M8.852 human retest packet and
  non-root ADB preflight before playback.
- The media/protected-playback row is downgraded from `positive-basic` to
  `partial-blocked` because M8.841 showed visible protected playback but still
  reproduced static/noise plus reboot on 3-button/back exit.
- The current hardening execution entry is the clean M8.861 queue:
  `/mnt/ssd2/tb321fu_image_backups/post_source_gki_human_closure_packet_m8861_clean_20260713_184501/HARDENING_QUEUE.md`.
- The queue can be rediscovered with:
  `device/lenovo/TB321FU/tools/tb321fu_current_hardening_queue.sh --queue`.
