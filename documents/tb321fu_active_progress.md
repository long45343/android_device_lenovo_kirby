# TB321FU Active Progress

Last updated: 2026-07-10 JST

This is the short handoff log for new sessions. Read `AGENTS.md` first, then
this file, then the referenced milestone documents and artifact directories.
Keep detailed logs in artifacts; keep this file focused on current state and
next work.

## Active Goal

Bring TB321FU LineageOS 23.2 to tablet-essential quality for speaker, Bluetooth,
power behavior, and external accessory support while preserving the slot-B
Recovery safe path.

## Current Runtime State

- Target device: `HA2C5K1V`.
- Active runtime lane: slot A LineageOS Android, strict EBE off.
- Safe path: slot-B LineageOS Recovery bundle
  `device_info/slot_b_lineage_recovery_battery_adb_20260708`.
- Normal Android has reached `sys.boot_completed=1` with human-observed
  full-screen display, touch, Wi-Fi connection, battery UI, camera preview and
  capture, screen-tap audio, MP4 playback audio, and Settings Bluetooth device
  visibility.
- Bluetooth headset routing is system-positive and human-audible: WH-1000XM6
  reaches active A2DP/HFP, AudioPolicy selects
  `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP` for media, A2DP offload is enabled from the
  ZUX stock vendor shape, and the user physically confirmed headset sound.
  Bluetooth OFF/ON reconnect, a 30-second screen-off route-retention check, and
  a normal full reboot reconnect are also system-positive.
- Current audio lane uses ZUX Android 16 stock-family HIDL/PAL blobs, not the
  older ROW/ZUI Android 14 family.
- Google Play app installation is system-positive after repairing the standard
  `/data/app*` directory set. YouTube and Gboard are installed with
  `installerPackageName=com.android.vending`, and a small slot-A `vendor_a`
  init guard now recreates/relabels the app install directories after
  `sys.boot_completed=1`.
- Local app-level hardware video decode is system-positive after adding the
  lazy QTI video Codec2 HAL. Glimpse playback of the local MP4 uses
  `c2.qti.avc.decoder` at 1920x1080 with ResourceManager reporting
  `VideoDec[ HW: 1 ]`.
- Play-installed YouTube playback is also system-positive on the same image:
  YouTube renders the Big Buck Bunny stream, uses `c2.qti.avc.decoder`, and
  reports speaker output with zero AudioTrack underruns.
- Sensor/folio recovery is system-positive after the M8.14 early-ADSP branch:
  ADSP reaches `running` before SensorService starts, SensorService exposes
  42 hardware sensors including both ROHM `bu52053nvx` Hall sensors, and
  `tb321fu_hall_lid_bridge` subscribes to the Hall wakeup sensor without a
  crash loop.
- Latest Bluetooth route regression note: after a framework boot-audio guard
  left AudioService in device-restore wait, connected A2DP devices were
  remembered but not published to AudioPolicy and media stayed on speaker. A
  TB321FU-only `AudioService.onAudioServerDied()` retry fix was pushed to the
  running slot-A system overlay and built into `system.img`. The follow-up boot
  reached `sys.boot_completed=1` with `sys.system_server.start_count=1`, and
  AudioService now runs `AudioDeviceInventory.onRestoreDevices` and clears
  `setWaitingForDeviceRestore false`. The WH-1000XM6 did not reconnect after
  that reboot, so physical A2DP media-route confirmation is pending until the
  headset is available again.

## Current Google Play Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/play_install_dirs_guard_20260709_1907
```

Milestone document:

```text
device/lenovo/TB321FU/documents/20260709_m8.11_play_store_install_dirs.md
```

Validated after flashing `vendor_a` only to slot A through fastbootd:

- `sys.boot_completed=1` and `init.svc.bootanim=stopped`.
- `/data/app`, `/data/app-private`, `/data/app-ephemeral`, `/data/app-asec`,
  `/data/app-lib`, and `/data/app-metadata` exist with expected labels and
  permissions.
- Direct APK install works after the directory repair; the AOSP
  `BluetoothSnippet.apk` helper was installed successfully.
- Google Play Store installed `com.google.android.youtube` and
  `com.google.android.inputmethod.latin`; both package records list
  `installerPackageName=com.android.vending`.
- Home screencap shows YouTube and Gboard icons.
- Bluetooth headset state after the user restarted the headset remains
  positive: WH-1000XM6 connected with A2DP/HFP active, AVRCP/HID connected, and
  media routes selecting BT A2DP.

Open in this lane:

- Clean-data proof for the app install directory default.
- Play-installed app media validation through YouTube/VLC or equivalent,
  including hardware-assisted decode/render/audio routing.
- Low-priority Play catalog compatibility triage for Google Photos: reproduce
  the Play Store search/listing behavior, capture PackageManager features and
  Play/GMS logs, then compare Google Photos app requirements against the
  current OS feature XML, permissions, SDK, screen, camera/media, and GMS
  configuration.

## Current App Media / Codec2 Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/app_media_qti_codec2_20260709_1952
```

Milestone document:

```text
device/lenovo/TB321FU/documents/20260709_m8.12_qti_codec2_video_decode.md
```

Validated after building `vendorimage`, checking the boot chain, and flashing
only `vendor_a` to slot A through the preserved slot-B userspace fastbootd
path:

- `sys.boot_completed=1`.
- `init.svc.vendor-qti-media-c2-hal-1-0=running`.
- `lshal` publishes QTI `IComponentStore/default` for media.c2 `@1.0`,
  `@1.1`, and `@1.2`; the AOSP software store remains separate.
- Local MP4 playback through `org.lineageos.glimpse` renders correctly in a
  screencap.
- During playback, ResourceManager records Glimpse using
  `c2.qti.avc.decoder` and `VideoDec[ HW: 1 ]`.
- Post-stop media metrics report `codec:c2.qti.avc.decoder`,
  `mime:video/avc`, `width:1920`, `height:1080`, and
  `playback_duration_seconds:300`.
- MediaProvider thumbnail generation also selected `c2.qti.hevc.decoder`.
- Audio routed to speaker in this M8.12 run because WH-1000XM6 was not
  connected. A Bluetooth OFF/ON reconnect attempt left the headset
  `STATE_DISCONNECTED`; previous M8.10 BT A2DP/HFP evidence remains valid but
  should be rechecked on this image once the headset is available.

Open in this lane:

- VLC or equivalent local media app playback on the same QTI Codec2 vendor
  image.
- BT A2DP media route validation on this image after WH-1000XM6 reconnects.
- Long playback/suspend/resume and thermal stability checks.

## Current YouTube App Playback Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/youtube_qti_codec2_20260709_2250
```

Milestone document:

```text
device/lenovo/TB321FU/documents/20260709_m8.13_youtube_qti_codec2_playback.md
```

Validated without building or flashing a new image:

- Wi-Fi default network was validated before launch.
- YouTube launched through an Android `VIEW` intent and rendered video content.
- ResourceManager recorded YouTube using `c2.qti.avc.decoder` and
  `VideoDec[ HW: 1 ]`.
- Post-stop media metrics reported YouTube `codec:c2.qti.avc.decoder`,
  `mime:video/avc`, `width:854`, `height:480`, and
  `playback_duration_seconds:67`.
- YouTube audio metrics reported `devices:SPEAKER`, `sample_rate:48000`,
  `encoding:PCM_16_BIT`, and `underrun_frames:0`.

Open in this lane:

- Bluetooth A2DP routing for YouTube on this same image.
- VLC or equivalent Play-installed app validation.
- Long playback plus screen-off/resume validation.

## Current Power/Folio Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/sensor_folio_early_adsp_vendor_20260710_010515
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/power_folio_diag_20260709_1700
```

Milestone document:

```text
device/lenovo/TB321FU/documents/20260710_m8.14_early_adsp_sensors_folio.md
device/lenovo/TB321FU/documents/20260709_m8.7_power_folio_lid_bridge.md
```

Current validated state after the M8.14 early-ADSP branch:

- `sys.boot_completed=1`, `sys.system_server.start_count=1`.
- `TB321FU_EARLY_ADSP_BOOT_BEGIN` runs before SensorService; ADSP is up before
  `StartSensorService`.
- SensorService reports `Total 42 h/w sensors`.
- Both `bu52053nvx Hall Effect Sensor Non-wakeup` and
  `bu52053nvx Hall Effect Sensor Wakeup` are present.
- `tb321fu_hall_lid_bridge` remains running and has an active registration
  against the Hall wakeup sensor.
- The 5-minute stability watch preserved system_server, SystemUI, Launcher,
  bridge PID, and the 42-sensor state.

Validated after flashing `system_ext_a` and `vendor_a` only to slot A through
the preserved slot-B userspace fastbootd path:

- `sys.boot_completed=1`, `ro.boot.slot_suffix=_a`.
- `init.svc.tb321fu_hall_lid_bridge=running`.
- The bridge runs as `u:r:tb321fu_hall_lid_bridge:s0`.
- `/proc/bus/input/devices` exposes `TB321FU Folio Lid` with `SW_LID`.
- Final idle check shows `mWakefulness=Asleep`,
  `mHalAutoSuspendModeEnabled=true`, `mHalInteractiveModeEnabled=false`,
  `mStayOn=false`, and `mHoldingDisplaySuspendBlocker=false`.
- Manual `SW_LID` close injection and forced bridge inversion both produced
  `mLastSleepReason=lid_switch`.
- Sensor diagnostics identify `bu52053nvx Hall Effect Sensor` as type
  `33171002`; current no-cover state reads `1.0`, so the bridge maps
  `>0.5` to open and `<=0.5` to closed.

Open in this lane:

- Physical folio close/open validation is still needed when the user can check
  the tablet.
- Existing userdata has diagnostic `lid_behavior=1`; the framework overlay now
  sets `config_lidControlsSleep=true`, but a clean-data default proof remains
  useful later.
- The service deliberately starts at `sys.boot_completed=1` to avoid stale early
  SensorManager state; pre-boot folio state is not handled yet.

## Current Bluetooth Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bluetooth_hci_hal_20260709_1600
```

Follow-up scan artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bluetooth_physical_followup_20260709_1700
```

Headset routing artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bluetooth_headset_routing_20260709_1800
```

Headset reconnect/screen-off artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bluetooth_reconnect_20260709_1730
```

Headset full-reboot reconnect artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bluetooth_reboot_reconnect_20260709_1740
```

A2DP offload / physical headset sound artifact directories:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bt_a2dp_offload_flash_20260709_175011
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bt_a2dp_offload_runtime_20260709_175717
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bt_a2dp_physical_confirm_20260709_180058
```

Post-GApps Bluetooth audio quality artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bt_post_gapps_quality_20260709_184347
```

Bluetooth AudioService restore-retry artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bluetooth_audio_restore_retry_system_20260710_005041
```

Milestone document:

```text
device/lenovo/TB321FU/documents/20260709_m8.6_bluetooth_hci_ssg.md
device/lenovo/TB321FU/documents/20260709_m8.8_bluetooth_headset_audio_routing.md
device/lenovo/TB321FU/documents/20260709_m8.10_bluetooth_post_gapps_audio_quality.md
```

Validated after flashing `vendor_a` only to slot A through the preserved
slot-B userspace fastbootd path:

- `sys.boot_completed=1`, `ro.boot.slot_suffix=_a`.
- `vendor.qcom.bluetooth.soc=hastings` in the final vendor image.
- `init.svc.vendor.ssgtzd=running`.
- `init.svc.ssgqmigd=running`.
- `init.svc.vendor.bluetooth-1-1-qti=running`.
- `/vendor/bt_firmware` mounts from the stock bluetooth partition
  `/dev/block/sde7`.
- `dumpsys bluetooth_manager` reports `enabled: true`, `state: ON`, and
  `Bluetooth crashed 0 times`.
- Human physical confirmation: the Settings Bluetooth screen shows nearby
  Bluetooth devices.
- `dumpsys bluetooth_manager` follow-up shows `Discovering: true`,
  `Other devices: 35`, repeated successful LE/classic inquiry cycles, and a
  successful BR/EDR remote-name resolution for `Panasonic DIGA`.
- `lshal` publishes `android.hardware.bluetooth@1.0` and `@1.1`
  `IBluetoothHci/default`, plus the QTI Bluetooth SAR instances.
- `pm list features` exposes `android.hardware.bluetooth` and
  `android.hardware.bluetooth_le`.
- Product profile properties enable A2DP source, AVRCP target, HFP AG, HID
  host, OPP, PAN, PBAP, GATT, and BAS before the Bluetooth process starts.
- With WH-1000XM6 connected, `dumpsys bluetooth_manager` reports A2DP and HFP
  connected/active, `A2dpStateMachine state=Connected`, and LDAC negotiation.
- `dumpsys media.audio_policy` lists `BT A2DP Out` for WH-1000XM6 and selects
  `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP` for `STRATEGY_MEDIA`.
- After `cmd bluetooth_manager disable`/`enable`, WH-1000XM6 returned to
  A2DP/HFP active at the first successful 2-second poll and AudioPolicy selected
  BT A2DP for media again.
- During a 30-second screen-off window, PowerManager reached
  `mWakefulness=Asleep`, `mHalAutoSuspendModeEnabled=true`, and
  `mHoldingDisplaySuspendBlocker=false`; WH-1000XM6 stayed A2DP/HFP active and
  media stayed routed to BT A2DP both while asleep and after wake.
- After a normal slot-A full reboot, WH-1000XM6 returned to A2DP/HFP active at
  Bluetooth poll 3, AudioPolicy again selected BT A2DP for media, and the
  Bluetooth dump also reported HID Host connected for the headset.
- After the A2DP offload vendor follow-up, `A2dpOffloadEnabled=true`,
  `mA2dpOffloadEnabled=true`, and LDAC remained negotiated. The previous PAL
  `a2dp handle is not identified` / `stream start failed -38` signature was not
  present in the focused playback log.
- Human physical confirmation: Bluetooth headset audio is audible from the
  connected WH-1000XM6.
- Post-GApps follow-up kept the same media baseline. Local MP4 playback created
  an active `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP` AudioFlinger output thread, the
  old A2DP PAL failure signatures were absent, and a 90-second screen-off check
  reached PowerManager `mWakefulness=Asleep` while BT stayed connected and
  AudioPolicy still selected BT A2DP.
- HFP/SCO route activation is system-positive through the built AOSP
  `BluetoothSnippet` helper: `audioSetRouteSco(null)` succeeded, HFP AG
  returned audio state `12`, Bluetooth logged SCO connection success,
  AudioService reached `mScoAudioState=SCO_STATE_ACTIVE_INTERNAL`, and
  AudioPolicy selected `AUDIO_DEVICE_OUT_BLUETOOTH_SCO_HEADSET`.
- After the SCO follow-up the headset stopped/disconnected; the user restarted
  it, and the tablet returned to A2DP/HFP active with AVRCP/HID connected and
  media routed to BT A2DP.

Resolved in this lane:

- Added ZUX Android 16 HCI service
  `android.hardware.bluetooth@1.1-service-qti`.
- Added `vendor.qti.hardware.btconfigstore@1.0-impl` and `libbt-hidlclient`.
- Added ZUX SSG TrustZone daemons/config and their dependency closure,
  including vendor `libnetutils` for `ssgtzd`.
- Created the generated `/vendor/bt_firmware` mount point.
- Rejected the `kiwi` Bluetooth SoC branch; `hastings` is the working SoC
  selector for TB321FU Bluetooth.
- Added product Bluetooth profile properties so Android 16's Bluetooth module
  starts classic audio/accessory profile services instead of defaulting them
  off.
- Added stock ZUX A2DP offload properties and the missing QTI Bluetooth audio
  policy/module closure for `audio.bluetooth_qti.default` and
  `vendor.qti.hardware.bluetooth_audio@2.0-impl`.

Open in this lane:

- Reconnect WH-1000XM6 after the AudioService restore-retry fix, then validate
  that AudioPolicy lists the active A2DP device as available and selects
  `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP` for media. The current post-reboot state has
  Bluetooth enabled and bonded but `A2DP Connected: 0`.
- Deeper/longer suspend/resume beyond the 90-second screen-off check, headset
  buttons/AVRCP, headset microphone call/loopback quality, broader codec/device
  coverage, longer A2DP offload playback stability, and the SCO-clear
  disconnect behavior still need follow-up validation.
- A future clean-data proof should verify the image default independently of
  the diagnostic `persist.vendor.qcom.bluetooth.soc=hastings` setting.

## Current Audio Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/audio_adsprpcd_vendor_20260709_1408
```

Milestone document:

```text
device/lenovo/TB321FU/documents/20260709_m8.5_speaker_audioadsprpcd.md
```

Validated after flashing `vendor_a` only to slot A through the preserved
slot-B userspace fastbootd path:

- `sys.boot_completed=1`, `ro.boot.slot_suffix=_a`.
- `init.svc.audioserver=running`.
- `init.svc.vendor.audio-hal=running`.
- `init.svc.vendor.audioadsprpcd_audiopd=running`.
- `/vendor/bin/audioadsprpcd` is present and labeled
  `u:object_r:vendor_audioadsprpcd_exec:s0`.
- The `audioadsprpcd` process runs as `u:r:vendor_audioadsprpcd:s0`.
- `lshal` registers:
  - `android.hardware.audio@7.0::IDevicesFactory/default`
  - `android.hardware.audio@7.1::IDevicesFactory/default`
  - `android.hardware.audio.effect@7.0::IEffectsFactory/default`
  - `vendor.qti.hardware.AGMIPC@1.0::IAGM/default`
  - `vendor.qti.hardware.pal@1.0::IPAL/default`
- `cmd audio get-supported-output-devices` includes `BUILTIN_SPEAKER`.
- `dumpsys media.audio_policy` shows primary output and speaker route.
- `dumpsys media.audio_flinger` shows media playback on speaker with
  advancing frames and no fast-mixer write errors/underruns in the captured
  output.
- Human physical confirmation: screen taps and the user's MP4 playback under
  `/sdcard/Movies` produced audible sound.

Resolved in this lane:

- Primary audio no longer fails on missing `vendor.qti.hardware.pal` VINTF
  declaration.
- AWINIC calibration file access is fixed. The file labels as
  `u:object_r:vendor_awinic_audio_persist_file:s0`, and PAL reads the stored
  speaker resistance values.
- The active `status -131` blocker is fixed by adding the CAF sm8650
  `audioadsprpcd` package with the stock-matching
  `vendor.qti.audio-adsprpc-service.rc`. The previous
  `amp_pcm_tag_info_get -22`, `aw_ar_dsp_get_miid`, and `get pcm id failed`
  signatures no longer appear in the focused playback log after the fix.
- Vendor-only flashing must not include `vbmeta_a` for this lane. Claude/Opus
  review called out that flashing vbmeta with a vendor-only audio image repeats
  an earlier bad branch.

Open in this lane:

- Primary speaker output is positive, but commercial-quality speaker work is
  not complete. Logs still show repeated AWINIC I2C failures for address
  `5-0034` and `aw882xx_start_pa: start failed`, while sound is audible. Treat
  this as a residual stereo/secondary-amplifier quality issue until left/right
  output and all smartpa devices are validated.
- User observation on 2026-07-10 JST: TB321FU has stereo speakers, but current
  playback sounds mono. Add an explicit stereo-speaker investigation covering
  left/right channel separation, mixer path routing, AWINIC secondary amplifier
  state, ACDB/PAL speaker device selection, and media-policy channel masks.
- `aw882xx_cali get_spkr_st` currently segfaults after the audioadsprpcd fix.
  Do not use that tool alone as the speaker health gate.
- AGM still logs ATS/DIAG initialization retry failures. These did not block
  normal speaker output in the successful run, but should be classified before
  declaring audio stack complete.
- Sound trigger still has a separate stock TensorFlow Lite symbol issue:
  `TfLiteXNNPackDelegateCreate` missing for stock `libVoiceSdk.so`. Do not mix
  that with primary speaker causality unless logs prove it blocks normal output.

## Current Source Checkpoints

Validated audio source changes:

- `vendor/lenovo/TB321FU/audio/audio-vendor.mk`
  - packages `audioadsprpcd`
  - packages `aw882xx_cali`
  - copies `aw882xx_acf.bin` to `vendor/firmware`
- `vendor/lenovo/TB321FU/Android.bp`
  - adds `cc_prebuilt_binary { name: "aw882xx_cali" }`
- `device/lenovo/TB321FU/init/init.target.rc`
  - restores stock smartpa calibration permissions
- `device/lenovo/TB321FU/rootdir/etc/ueventd.qcom.rc`
  - adds `/vendor/firmware/` firmware search path
- `device/lenovo/TB321FU/proprietary-files.txt`
  - records AWINIC smart speaker files for future extraction
- `device/lenovo/TB321FU/sepolicy/vendor/file.te`
  - defines `vendor_awinic_audio_persist_file`
- `device/lenovo/TB321FU/sepolicy/vendor/file_contexts`
  - attempts to label `/mnt/vendor/persist/factory/audio`
- `device/lenovo/TB321FU/sepolicy/vendor/hal_audio_default.te`
  - allows `hal_audio_default` to read the AWINIC calibration file type

Validated power/folio source changes:

- `device/lenovo/TB321FU/folio/`
  - adds the `tb321fu_hall_lid_bridge` system_ext binary
- `device/lenovo/TB321FU/init/tb321fu_folio_init.rc`
  - starts the bridge after `sys.boot_completed=1`
- `device/lenovo/TB321FU/overlay/FrameworksResOverlayTB321FU/res/values/config.xml`
  - sets `config_lidControlsSleep=true`
- `device/lenovo/TB321FU/sepolicy/system_ext/private/`
  - labels and confines the bridge domain
- `device/lenovo/TB321FU/BoardConfig.mk`
  - includes the system_ext private policy directory

Validated Bluetooth headset routing source changes:

- `device/lenovo/TB321FU/product.prop`
  - enables the Android 16 Bluetooth module's A2DP source, AVRCP target,
    HFP AG, HID host, OPP, PAN, PBAP, GATT, BAS, and AVRCP 1.6 profile
    properties at product-image startup
- `device/lenovo/TB321FU/vendor.prop`
  - enables stock ZUX A2DP offload properties consumed by QTI PAL/Bluetooth
- `device/lenovo/TB321FU/device.mk`
  - installs the QTI Bluetooth audio policy XML into vendor
- `device/lenovo/TB321FU/proprietary-files.txt`
  - records the missing QTI Bluetooth audio HAL prebuilts from stock ZUX
- `vendor/lenovo/TB321FU/Android.bp`
  - defines `audio.bluetooth_qti.default` and
    `vendor.qti.hardware.bluetooth_audio@2.0-impl` prebuilts
- `vendor/lenovo/TB321FU/TB321FU-vendor.mk`
  - includes the new QTI Bluetooth audio prebuilts in the vendor image

Validated GApps/headroom source changes:

- `device/lenovo/TB321FU/BoardConfig.mk`
  - sets explicit slot-A-sized ext4 image sizes for future builds:
    `BOARD_SYSTEMIMAGE_PARTITION_SIZE=1258291200`,
    `BOARD_PRODUCTIMAGE_PARTITION_SIZE=1610612736`, and
    `BOARD_SYSTEM_EXTIMAGE_PARTITION_SIZE=671088640`
  - these values match the runtime fastbootd resize used to install
    `MindTheGapps-16.0.0-arm64-20260409_073023.zip` on slot A

## Next Steps

1. Preserve the `audioadsprpcd` vendor-only fix as the current speaker baseline.
2. Preserve the M8.7 power/folio bridge as the current system-side
   suspend/lid-switch baseline.
3. Preserve the M8.8 Bluetooth profile + A2DP offload route as the current
   headset media baseline, then validate deeper/longer suspend/resume route
   retention, AVRCP buttons, SCO microphone behavior, and additional codecs or
   headset models.
4. Preserve the M8.11 Play Store app-install baseline, then prove the
   `/data/app*` init guard on clean userdata and continue app-level catalog
   compatibility checks such as VLC and Google Photos.
5. Investigate the residual AWINIC `5-0034` I2C/start failure with narrow
   diagnostics first: sysfs/i2c inventory, mixer path left/right mapping,
   stock ZUX smartpa init expectations, and physical left/right sound checks
   when the user is available.
6. Classify the `aw882xx_cali get_spkr_st` segfault before using Awinic's tool
   output as validation evidence.
7. Validate physical folio close/open mapping, then continue camera and
   external-accessory polish.

## Deferred Low-Priority Queue

- Settings crash: opening Settings -> Accessibility currently crashes Settings.
  Investigate with focused `logcat` around the click path and fix after higher
  priority speaker/Bluetooth/power/accessory work is stable.
- Hardware-assisted media playback: implement and validate video and audio
  hardware decode/offload support after the primary speaker/Bluetooth/power and
  external accessory paths are stable. Use the MP4 files placed under
  `/sdcard/Movies` as local playback evidence when this item is promoted.
- App-level hardware media acceleration: after Google Play app installs work,
  install YouTube, VLC, or equivalent real-world media apps and validate/fix
  hardware decode, render, and audio offload behavior from those apps. Keep
  this separate from local `/sdcard/Movies` playback so app framework,
  codec-selection, DRM/non-DRM, and network-streaming issues are not hidden by
  the simpler local-file path.
- Google Photos Play visibility: after the current Play compatibility branch is
  stable, investigate why searching Google Play on this device does not expose
  Google Photos as an install target. Capture Play Store/GMS compatibility logs
  and `pm list features`, then compare against Google Photos requirements and
  the device OS declarations for camera, media, screen, SDK, form factor, and
  GMS components.
- Stereo speaker separation: investigate the user-observed mono-like speaker
  output on a stereo TB321FU. Validate left/right channel separation with test
  media, inspect AudioPolicy channel masks and PAL/ACDB speaker device routing,
  and confirm both AWINIC smart-amplifier paths are initialized.

## Reference Milestones

- `device/lenovo/TB321FU/documents/20260708_m8.1_usable_display_touch_wifi.md`
- `device/lenovo/TB321FU/documents/20260708_m8.2_recovery_battery_adb.md`
- `device/lenovo/TB321FU/documents/20260708_m8.3_android_battery.md`
- `device/lenovo/TB321FU/documents/20260708_m8.4_camera_preview_capture.md`
- `device/lenovo/TB321FU/documents/20260709_m8.5_speaker_audioadsprpcd.md`
- `device/lenovo/TB321FU/documents/20260709_m8.6_bluetooth_hci_ssg.md`
- `device/lenovo/TB321FU/documents/20260709_m8.7_power_folio_lid_bridge.md`
- `device/lenovo/TB321FU/documents/20260709_m8.8_bluetooth_headset_audio_routing.md`
- `device/lenovo/TB321FU/documents/20260709_m8.9_gapps_partition_headroom.md`
- `device/lenovo/TB321FU/documents/20260709_m8.10_bluetooth_post_gapps_audio_quality.md`
