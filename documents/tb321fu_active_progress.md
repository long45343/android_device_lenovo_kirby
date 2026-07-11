# TB321FU Active Progress

Last updated: 2026-07-11 JST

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
- Google Photos basic post-permission launch, media-access, account/sync
  framework health, and user-side operation are PASS. M8.93 records explicit
  human confirmation on 2026-07-10 JST that Google Photos works, with
  supporting read-only evidence that Photos remains installed, account-visible,
  media-permissioned, networked, and crash-free. Notification, camera, backup
  preference, and cloud-side account behavior are user-choice follow-ups, not
  current platform blockers.
- Current Wi-Fi transport has a fresh M8.119 post-restore live check:
  `wirelesscable_24` is connected, `wlan0` has IPv4 `192.168.200.205/24`,
  the tablet can ping gateway `192.168.200.1`, the host can ping
  `192.168.200.205`, and TCP ADB 5555 is closed by refusal. The user-reported
  Wi-Fi regression still makes Wi-Fi ADB fixed-port and external-accessory
  cable-swap transport worth validating before relying on that lane, but the
  current runtime is not missing IPv4 connectivity.
- M8.126 closes the current QTI c2audio publication gap. Stock ROW/ZUI
  `libqc2audio*` dependencies, c2audio seccomp policies, and
  `c2_manifest_vendor_audio.xml` were packaged into the current `vendor_a`
  lane. The first `vendor_a` flash fixed the missing
  `libqc2audio_base.so` linker crash and brought
  `vendor-qti-media-c2audio-hal-1-0` to `running`; the second `vendor_a`
  flash published `android.hardware.media.c2@1.0::IComponentStore/default2`.
  Final M8.127 collector evidence shows QTI audio codecs in
  `dumpsys media.player` with `owner: "codec2::default2"`, c2audio strict
  filter count 0, Bluetooth ON/crash 0, Wi-Fi routable, battery 99, and
  slot-B Recovery untouched. No active WH-1000XM6 playback/LDAC negotiation
  or Dolby support is claimed by this pass. See
  `device/lenovo/TB321FU/documents/20260711_m8.126_c2audio_default2_publication.md`.
- M8.128 completes the first direct QTI audio Codec2 AAC smoke after the
  default2 publication. `c2.qti.aac.hw.decoder` is creatable for both MP4
  AAC-LC and ADTS AAC-LC, PAL opens, and
  `/vendor/dsp/adsp/./aac_dec_module.so.1` is found, but input queueing then
  fails through the PAL/DSP path with `pal_stream_write` status `-12`,
  `qc2status=0xc`, MediaCodec `UNKNOWN_ERROR` in STARTED state, and process
  rc `137`. The same MP4 input passes through `c2.android.aac.decoder`
  (`output_buffers=188`, `output_bytes=770048`, EOS true), so the boundary is
  QTI AAC hardware decode rather than the harness or input file. Temporary
  root ADB was used only for the harness path and was restored to shell/non-root
  at cleanup; slot-B Recovery was untouched. See
  `device/lenovo/TB321FU/documents/20260711_m8.128_qti_audio_codec2_aac_direct_smoke.md`.
- M8.129 checks and rejects the focused ZUX qc2audio generation candidate for
  the M8.128 QTI AAC boundary. The live DSP `aac_dec_module.so.1` already
  matched ZUX stock, while the current six `libqc2audio_*` runtime libraries
  matched ROW/ZUI. Replacing those six libraries with ZUX stock, rebuilding,
  and flashing only active `vendor_a` kept c2audio/default2 published but did
  not improve direct AAC: QTI MP4 AAC-LC and ADTS AAC-LC still exited rc 137,
  while the AOSP MP4 AAC control passed. The candidate was then reverted:
  the six source blobs were restored to ROW/ZUI/HEAD hashes, `vendor.img` was
  rebuilt, `vendor_a` was restored through fastbootd, and final live hashes
  match ROW/ZUI with slot `_a`, `sys.boot_completed=1`, c2audio running,
  shell/non-root ADB, and slot-B Recovery untouched. Do not repeat the
  six-library ZUX qc2audio swap by default; the next QTI AAC work should target
  PAL/GSL/RFSA/shared-memory or stock-runtime comparison. See
  `device/lenovo/TB321FU/documents/20260711_m8.129_qti_audio_zux_qc2audio_generation.md`.
- M8.130 hardens app-level AAC decode by disabling the known-broken
  `c2.qti.aac.hw.decoder` entry in `media_codecs_c2_audio.xml`. This is not a
  QTI AAC hardware fix: a fresh direct QTI AAC reproduction still failed at
  the AudioReach PAL/GSL shared-memory boundary with `ar_shmem_map failed with
  error 18`, `gsl_graph_write` rc `18`, and `pal_stream_write` status `-12`.
  Static review showed that this boundary is in `libar-gsl.so`, which already
  matches the ZUX AudioReach generation; a display/GPU `libgsl.so`-only swap
  was therefore rejected. After flashing only active `vendor_a`, runtime XML
  carries `enabled="false"`, `dumpsys media.player` no longer lists
  `c2.qti.aac.hw.decoder`, and automatic AAC decode selects
  `c2.android.aac.decoder` and passes the AAC-LC MP4 smoke
  (`output_buffers=188`, `output_bytes=770048`, EOS true). Final state is
  slot `_a`, `sys.boot_completed=1`, c2audio running, shell/non-root ADB, and
  slot-B Recovery untouched. See
  `device/lenovo/TB321FU/documents/20260711_m8.130_qti_aac_decoder_disable_hardening.md`.
- M8.131 hardens app-level FLAC decode by disabling the broken
  `c2.qti.flac.sw.decoder` entry in `media_codecs_c2_audio.xml`. A valid
  Matroska FLAC input selected `c2.android.flac.decoder` and decoded to EOS
  in both auto and direct AOSP paths (`output_buffers=42`,
  `output_bytes=768000`), while direct QTI FLAC selected
  `c2.qti.flac.sw.decoder` but failed during STARTING with
  `QC2AudioComp: [flacSwD_34] failed to init codec !` and MediaCodec
  `UNKNOWN_ERROR`. After flashing only active `vendor_a`, runtime XML hash is
  `d6ea65f3f152c8607053fb5fe82503765c161a2962c86873b90b5e0f2d9f9948`,
  `dumpsys media.player` lists only `c2.android.flac.decoder` for
  `audio/flac`, auto FLAC still decodes to EOS, and by-name QTI FLAC creation
  reports `NAME_NOT_FOUND` in logcat. Final state is slot `_a`,
  `sys.boot_completed=1`, c2audio running, shell/non-root ADB, and slot-B
  Recovery untouched. See
  `device/lenovo/TB321FU/documents/20260711_m8.131_qti_flac_decoder_disable_hardening.md`.
- M8.132 refreshes the AWINIC speaker static comparison after the media/audio
  hardening work without touching the device. The collector now records
  current/built/stock ACF and `aw882xx_cali` identity groups, and extracts the
  built `vendor_dlkm.img` EROFS image to compare `aw882xx_dlkm.ko` when the
  unpacked module path is absent. The refreshed artifact shows current/built
  active AWINIC DTBO nodes still match stock ZUI/ZUX for `0x34`/GPIO120 and
  `0x37`/GPIO128; current/built ACF matches ROW/ZUX; current/built
  `aw882xx_cali` matches all reviewed stock baselines; and the built AWINIC
  module matches stock ROW, with focused executable/data sections matching
  ROW/ZUX. This keeps ACF replacement, `aw882xx_cali`, a simple module
  generation swap, and broad audio policy changes as weak next moves. The next
  speaker branch should be stock runtime GPIO/pinctrl/early-log comparison or
  deliberate cold-probe reset instrumentation, not post-boot unbind/rebind.
  See
  `device/lenovo/TB321FU/documents/20260711_m8.132_awinic_static_refresh.md`.
- M8.133 prepares the next Lineage-side AWINIC cold-probe instrumentation
  candidate without applying it to the vendor tree or touching the device. The
  new host-side generator emits a candidate `tb321fu_awinic_boot_trace.sh`
  plus init/Android.bp/product-package patches for a temporary reviewed
  `vendor_a` diagnostic lane. The candidate fixes the weak shape of the
  failed M8.113/M8.119 boot hooks by running before vendor module loading,
  appending deferred `aw882xx_dlkm:SYMBOL` kprobes with `>>`, logging every
  tracefs operation return code to `/dev/kmsg` under the `tb321fu_awtrace`
  prefix, and snapshotting trace/state at `vendor.all.modules.ready=1` and
  `sys.boot_completed=1` with optional `/metadata` files. Validation covered
  `py_compile`, `sh -n`, `patch --dry-run -p1`, and a temp Android.bp apply
  inspection. Next live use still requires review, boot-chain check, a scoped
  active `vendor_a` flash, and immediate post-boot capture; stock runtime
  comparison remains the other valid speaker path. See
  `device/lenovo/TB321FU/documents/20260711_m8.133_awinic_boot_trace_candidate.md`.
- M8.134 reviews and hardens the M8.133 AWINIC boot-trace candidate before
  live use. Static SELinux/init review found that the M8.133 shape was likely
  SELinux-negative if flashed as-is: the helper runs under
  `vendor_qti_init_shell` and `vendor_qti_init_shell_bg`, but the TB321FU-local
  policy only added configfs access to `vendor_qti_init_shell`, not tracefs,
  kmsg, or metadata writes for either QTI init shell domain. The generator now
  emits a M8.134 candidate that removes `/metadata` helper writes, keeps compact
  operation/state logging in `/dev/kmsg`, leaves `/sys/kernel/tracing/trace`
  intact for immediate post-boot root ADB capture, and adds a temporary
  `userdebug_or_eng` sepolicy patch for both QTI init shell domains covering
  tracefs/kmsg only. Validation covered `py_compile`, `sh -n`, all patch
  dry-runs including the sepolicy patch, temp Android.bp/sepolicy apply
  inspection, and a negative grep for helper-side `/metadata` paths. M8.134
  supersedes M8.133 for any future live candidate, but still does not apply
  patches, build, flash, reboot, or prove AWINIC reset/probe behavior. See
  `device/lenovo/TB321FU/documents/20260711_m8.134_awinic_boot_trace_selinux_hardening.md`.
- M8.135 live-tests the M8.134 AWINIC cold-probe trace candidate and then
  restores a hook-free active `vendor_a`. The diagnostic trace did not overrun
  (`168/168`) and captured `aw882xx_dlkm` module load, `aw882xx_i2c_probe`,
  `aw882xx_hw_reset`, and the first I2C write/read transactions for both
  `4-0034` and `4-0037`; both probe-time I2C read transactions completed with
  `ret=2`. This proves the current Lineage speaker boundary is later than
  cold probe/reset entry and initial I2C reachability for the `0x34` side.
  The post-boot boundary remains: both nodes are bound, GPIO120 is still
  AWINIC-owned active-high but `out low`, GPIO128 is AWINIC-owned active-high
  and `out high`, and the later `4-0034` path still falls into I2C `-107`.
  GPIO value/direction trace events were not retained for GPIO120/GPIO128, so
  the actual reset-line transition is still unproven. The temporary helper and
  trace sepolicy were removed, a hook-free cleanup `vendor_a` was flashed, and
  final state is slot `_a`, `sys.boot_completed=1`, shell/non-root ADB, helper
  absent, and slot-B Recovery untouched. See
  `device/lenovo/TB321FU/documents/20260711_m8.135_awinic_cold_probe_trace.md`.
- M8.137 closes the Lineage-side post-probe software-actor boundary with a
  continuous, non-overrun (`791/791`) trace. AWINIC requests global GPIO359 /
  local GPIO120 as `"aw882xx_rst"`, drives descriptor
  `0xffffff8035bdd680` low then high in `aw882xx_hw_reset()`, returns reset rc
  `0`, and completes its first `0x34` I2C transaction with `ret=2`.
  `ucsi_glink` later drives that same descriptor low from
  `ucsi_callback+0x570`; the first `0x34` I2C `-107` follows, while the paired
  `0x37` transaction returns `ret=2`. Source and disassembly map this to the
  Kirby-only `SWITCH_DPMD_GPIO 359` legacy write, which requests no GPIO and
  has no DT property. This proves the software actor and ordering, not
  physical voltage, necessary-and-sufficient causality, or final stereo
  quality. See
  `device/lenovo/TB321FU/documents/20260711_m8.137_awinic_ucsi_gpio120_actor.md`.
- M8.138 removes the temporary M8.137 helper, init hooks, and trace sepolicy
  and restores hook-free active `vendor_a`. Source hashes match the recorded
  pre-apply state; the extracted image and live runtime contain no diagnostic
  hook; tracefs ends with tracing off, zero kprobe events, and no AW event
  directory; and pre/post boot-chain checks report zero failures and warnings.
  The default 60-second ADB watch remained negative, while the separate normal
  reboot returned during the extended check at uptime 67.32 seconds with
  `sys.boot_completed=1`, consistent with the earlier M8.116 hook-free
  boundary. Final state is slot `_a`, shell/non-root ADB, Wi-Fi and Bluetooth
  enabled, TCP ADB closed, slot A successful/bootable, slot B bootable, and
  slot-B Recovery untouched. The durable host-side generator remains only for
  reproducibility. See
  `device/lenovo/TB321FU/documents/20260711_m8.138_awinic_ucsi_trace_cleanup.md`.
- M8.139 establishes a no-flash build-ownership boundary for the UCSI
  correction. The stock/current vendor-ramdisk `ucsi_glink.ko` is clang-17,
  modversions-enabled, and belongs to `vendor_boot`; the product forces
  prebuilt kernel/module packaging, top-level vbmeta hashes `vendor_boot`, and
  `kernel/lenovo/TB321FU` is neither a Git repository nor a manifest project.
  The exact stock clang r487747c was not found in the active checkout during
  that pass. An existing clang-20 prepared output matches all 47 stock UCSI
  imported symbol CRCs (41 kernel, 6 module; zero mismatch/missing), which made
  a host diagnostic control plausible but did not close compiler/CFI or source
  reproducibility. No module was built or flashed. See
  `device/lenovo/TB321FU/documents/20260711_m8.139_ucsi_module_build_ownership_boundary.md`.
- M8.140 closes the host-build part of that gate with a clean Akarin source pin
  independently matched for the selected UCSI/config control set against the
  Lenovo source-drop inner kernel archive and an exact clean AOSP
  `clang-r487747c` 17.0.2 pin found elsewhere on the host. The default build
  correctly failed parity because the source Makefile disables stack
  protection and omitted stock import `__stack_chk_fail`. A full strict
  `KCFLAGS=-fstack-protector-strong modules` control then completed with no
  modpost error/warning. The final unchanged UCSI control matches all 47 stock
  imports, all 6 exports, normalized modinfo/compiler identity, KCFI/PAC/stack
  flags, section shapes, and stock/unstripped/stripped production depmod and
  load-order output. The only differing named-section payloads are build ID
  and raw `.BTF`; the complete ELF files are not byte-identical. No Android
  image was built and no device/module/flash state changed. See
  `device/lenovo/TB321FU/documents/20260711_m8.140_ucsi_r487_unchanged_source_control.md`.
- M8.141 pins the BTF comparison to the exact running GKI. The active
  device-tree `prebuilt/Image` is byte-identical to official Google build
  12592111; matching official vmlinux, symvers, manifest/build metadata, and
  in-toto subject hashes are retained. Its symvers matches all 41 GKI-provided
  UCSI imports, with the expected six PMIC GLINK/QCOM IPC logging imports
  supplied by vendor modules. Stock UCSI split BTF fails host decoding against
  the exact GKI, local stock-vendor, and strict-control bases, while the running
  config has `CONFIG_MODULE_ALLOW_BTF_MISMATCH=y`. Exact GKI Kconfig/source
  therefore classifies the mismatch as unavailable module BTF debug info
  rather than a load refusal. The `ucsi_glink` module name is loaded and the
  packaged prebuilt is stock-identical, but live module bytes were not read.
  This is not raw BTF parity and not a flash admission. Only scoped read-only
  commands were issued to `HA2C5K1V`; no root, image, module load, reboot,
  flash, or device write was used. See
  `device/lenovo/TB321FU/documents/20260711_m8.141_ucsi_gki_btf_boundary.md`.
- M8.109 applies the tracefs GPIO/I2C method to a deliberate muted VLC
  speaker-start stimulus. The first GPIO/I2C run captured an AWINIC
  `5-0034`/I2C address `0x34` failure flood with `ret=-107` and
  `aw882xx_start_pa: start failed`, but the trace buffer was overwritten
  (`1058/9337`) so GPIO absence in that run is inconclusive. A second
  GPIO-only run launched VLC directly, again reached VLC audio focus /
  AudioTrack state and reproduced the `5-0034` dmesg failure, while the
  non-overrun trace (`44/44`, zero overrun/drop) had no GPIO120/GPIO128
  gpiolib value/direction events. This narrows the speaker boundary to a
  pre-existing/non-gpiolib reset state or lower supply/probe dependency before
  the `5-0034` transaction, not a speaker-start gpiolib toggle during the
  observed window. The run restored HOME, MUSIC volume 8, tracefs disabled
  with filters `none`, shell/non-root ADB, and TCP ADB closed. See
  `device/lenovo/TB321FU/documents/20260711_m8.109_awinic_speaker_start_trace.md`.
- M8.110 adds a temporary tracefs kprobe speaker-start boundary on top of
  M8.109. The current kernel accepted AWINIC kprobes for `aw882xx_start_pa`,
  `aw882xx_device_start`, `aw882xx_device_stop`, and `aw882xx_hw_reset`; it did
  not accept direct `aw_dev_pwd` or `gpio_set_value_cansleep` probes. During a
  muted VLC speaker-start run, the non-overrun trace (`52/52`, zero
  overrun/drop) recorded two `aw882xx_start_pa` hits and six
  `aw882xx_device_start` hits. It recorded no `aw882xx_hw_reset`, no
  `aw882xx_device_stop`, and no GPIO120/GPIO128 value/direction events, while
  dmesg again showed the `5-0034` I2C failure and `aw882xx_start_pa: start
  failed, cnt:4`. This moves the default speaker investigation earlier than
  playback start: boot/probe reset observation, stock runtime comparison, or
  `5-0034` supply/enable asymmetry. The run deleted kprobe events, cleared
  tracefs filters, restored HOME and MUSIC volume 8, returned to shell ADB, and
  kept TCP ADB closed. See
  `device/lenovo/TB321FU/documents/20260711_m8.110_awinic_speaker_kprobe_boundary.md`.
- M8.111 closes the current static AWINIC supply/enable branch for the residual
  `5-0034` / GPIO120-low speaker boundary. The reviewed AWINIC reference
  source, stock module strings, live merged FDT, and active current/built/stock
  DTBO `entry.dtb.36` nodes do not expose an AWINIC Linux regulator,
  `*-supply`, `vdd`, `vcc`, or `enable-gpio` hook. The active AWINIC node
  property set is limited to status, calibration bounds/mode, rename/sync
  flags, `sound-channel`, `one_rst_flag`, `reset-gpio`, `reg`, and
  `compatible`. `power_supply_get_by_name` / `power_supply_get_property`
  appear only in the AWINIC monitor path and do not represent a regulator
  enable path in the reviewed source. This does not prove the physical
  `5-0034` rail is healthy, but it makes an AWINIC `*-supply` DT patch an
  unsupported default next move. See
  `device/lenovo/TB321FU/documents/20260711_m8.111_awinic_supply_enable_static_boundary.md`.
- M8.112 checks the current AWINIC cold boot/probe evidence boundary without
  rebooting, rebinding, unloading modules, or writing GPIO/I2C state. Current
  root/debugfs capture still shows both AWINIC nodes bound and both reset lines
  requested as `"aw882xx_rst"` active-high outputs, with GPIO120 `out low`,
  GPIO128 `out high`, and both pins mux-unclaimed. Retained dmesg/logcat
  buffers do not include cold-probe `aw882xx_i2c_probe()`,
  `aw882xx_hw_reset()`, reset-gpio/one_rst parsing, chip-id, or device-init
  lines; they do retain prior speaker-start era `5-0034` I2C `-107` failures
  and no retained `5-0037` `-107` failure. Source review shows
  `aw882xx_i2c_probe()` does call parse-DT, GPIO request, `aw882xx_hw_reset()`,
  chip-id read, init, IRQ, and codec registration, but `one_rst_dts[]`,
  `one_rst_request[]`, and `one_rst_hw[]` are module-static globals not cleared
  by `aw882xx_i2c_remove()`. A post-boot sysfs unbind/bind is therefore not
  cold-probe proof and was not run. See
  `device/lenovo/TB321FU/documents/20260711_m8.112_awinic_boot_probe_retention_boundary.md`.
- M8.113 makes one slot-A `vendor_a` diagnostic flash from the full current
  dirty vendor baseline plus a temporary AWINIC boot tracefs init hook. The
  trace branch is negative/inconclusive: only
  `tb321fu_awinic_boot_trace_start` was retained, no useful GPIO/I2C/module
  events were captured, and the later `vendor.all.modules.ready=1` marker write
  failed with `Bad file descriptor`. The same boot did retain AWINIC cold-probe
  logs and moves the active devices to I2C bus 4 under the current full vendor
  baseline. Both `4-0034` and `4-0037` reached ACF parse success,
  `aw_dev_soft_reset: soft reset done`, and `aw882xx_device_init: init done`.
  The later control/read path remains asymmetric: `4-0034` repeatedly reports
  I2C `error=-107` and voltage offset `0`, while `4-0037` returns voltage
  offset `6` without retained `-107`. Follow-up root/debugfs capture confirms
  both nodes bound, live FDT maps `4-0034` to channel 0 / `one_rst_flag=1` /
  GPIO120 and `4-0037` to channel 1 / `one_rst_flag=2` / GPIO128, both reset
  lines are AWINIC-owned active-high outputs, GPIO120 is still `out low`, and
  GPIO128 is `out high`. This narrows the speaker boundary to post-probe or
  post-init behavior on the `0x34` side; it still does not prove the actual
  reset GPIO transition. The current runtime is diagnostic and still contains
  the temporary failed trace hook; remove or replace it before the next steady
  vendor flash. See
  `device/lenovo/TB321FU/documents/20260711_m8.113_awinic_cold_probe_trace_boundary.md`.
- M8.114 removes the failed temporary M8.113 AWINIC boot tracefs init hook and
  flashes a hook-free `vendor_a` image built from the same full current dirty
  vendor baseline. The built `vendor.img` hash is
  `31e4d4c4b53db93f707f92dfd5c130343f6068d38e9254a6a1351e49a3fd4e71`; the
  built and runtime `/vendor/etc/init/hw/init.qti.kernel.rc` hash is
  `bf94f9a83f9281f446a190623f81a046bfb21edaf51467e2466e9971a6a4855c`, and
  the runtime rc no longer contains `tb321fu_awinic` or the temporary trace
  markers/filters. Pre- and post-build boot-chain checks reported zero
  failures/warnings, only `vendor_a` was flashed, and slot A returned to
  `sys.boot_completed=1` with `system_server.start_count=1`. Follow-up
  read-only AWINIC root/debugfs capture shows the boundary is unchanged after
  cleanup: both `4-0034` and `4-0037` remain bound, both reset lines are
  AWINIC-owned active-high outputs, GPIO120 is still `out low`, and GPIO128 is
  `out high`. Final state is shell/non-root ADB, Wi-Fi `192.168.200.205`
  routable, TCP ADB 5555/37099 closed, and slot-B Recovery untouched. See
  `device/lenovo/TB321FU/documents/20260711_m8.114_awinic_trace_hook_removed_vendor.md`.
- M8.115 applies the temporary tracefs/kprobe speaker-start method to the
  hook-free M8.114 runtime and corrects the I2C target to bus 4. A muted VLC
  silent-WAV run reached audio focus, an AudioTrack, `PLAYING`, and speaker
  routing. The trace did not overrun (`9334/9334`) and recorded two
  `aw882xx_start_pa` hits plus initial `aw882xx_device_start` hits for both
  channels. Immediately after start, `4-0034` transactions on bus 4 returned
  `ret=-107`, while adjacent `4-0037` reads/writes returned normal success
  values; the failing side then retried `aw882xx_device_start` four more
  times. The same trace recorded no `aw882xx_hw_reset()` hit and no
  GPIO120/GPIO128 `gpio_value` or `gpio_direction` event during the
  speaker-start window. Cleanup restored HOME, MUSIC volume 8, tracefs filters
  `none`, deleted kprobe events, shell/non-root ADB, Wi-Fi
  `192.168.200.205`, TCP ADB 5555/37099 closed, and slot-B Recovery untouched.
  The next speaker branch should be stock runtime comparison, corrected
  cold-probe/module instrumentation with bus-4 retention proof, or lower
  physical/electrical/power/I2C investigation for `4-0034`, not playback-start
  reset, ACF replacement, broad audio policy swaps, or unsupported AWINIC
  `*-supply` patches. See
  `device/lenovo/TB321FU/documents/20260711_m8.115_awinic_bus4_speaker_start_trace.md`.
- M8.116 performs a normal hook-free slot-A reboot after M8.115 and captures
  fresh AWINIC early-boot evidence without source/build/flash changes. The
  default 60-second transport watch did not see scoped ADB, but the extended
  watch saw ADB at 2026-07-11 03:00:25 JST; early capture began at uptime
  about 58-60 seconds before `sys.boot_completed` flipped to `1` at
  03:00:31 JST. The early `logcat -b kernel` buffer retains both AWINIC
  devices as `5-0034` and `5-0037` on the same stable
  `8c0000.qcom,qupv3_2_geni_se/880000.i2c` controller path. This differs from
  M8.115's `4-0034`/`4-0037` trace, so future AWINIC trace tooling must
  auto-detect the live adapter number instead of hardcoding bus 4 or 5. Both
  devices reached codec probe, ACF parse success, soft reset done, and
  `aw882xx_device_init: init done`; later control reads reproduced the same
  asymmetry with `5-0034` `error=-107` / voltage offset 0 and `5-0037`
  voltage offset 6. The lower reset details remain missing: no retained
  `aw882xx_i2c_probe()`, reset-gpio/`one_rst`, or `aw882xx_hw_reset()` marker.
  Runtime read-only debugfs after reboot still shows GPIO120/GPIO128
  AWINIC-owned active-high reset lines with GPIO120 `out low`, GPIO128
  `out high`, and both pins mux-unclaimed. A follow-up explicit `adb unroot`
  restored shell/non-root ADB; final state is boot-complete, Wi-Fi
  `192.168.200.205`, MUSIC volume 8, TCP ADB 5555/37099 closed, and slot-B
  Recovery untouched. See
  `device/lenovo/TB321FU/documents/20260711_m8.116_awinic_hookfree_reboot_coldprobe.md`.
- M8.117 adds `tools/tb321fu_awinic_speaker_trace.py`, a guarded host-side
  speaker-start trace helper that auto-detects the live AWINIC I2C adapter
  from sysfs before applying tracefs I2C filters. The helper requires explicit
  root/tracefs/volume/playback flags, configures GPIO120/GPIO128, I2C, and
  AWINIC kprobe events, mutes `STREAM_MUSIC`, starts the existing VLC silent
  WAV, captures trace/log/audio focus evidence, then stops VLC, restores the
  original MUSIC volume, clears filters/kprobes/tracefs state, runs
  `adb unroot`, and records final TCP ADB probes. A first helper trial exposed
  a tool bug and is not conclusion evidence; the corrected final run
  auto-detected `5-0034`/`5-0037` on adapter 5 and retained a non-overrun
  trace (`9378/9378`) with `aw_start_pa=2`, `aw_dev_start=6`,
  `aw_hw_reset=0`, `aw_dev_stop=2`, `gpio_value=0`, `gpio_direction=0`,
  `i2c-5_ret_minus_107=3080`, `i2c-5_addr_034=6160`, and
  `i2c-5_addr_037=52`. The trace reproduces the M8.115 boundary without a
  hardcoded bus-4 assumption: speaker-start enters both AWINIC start paths,
  `0x34` immediately returns `ret=-107`, `0x37` responds normally, and no
  `aw882xx_hw_reset()` or GPIO120/GPIO128 gpiolib transition appears in the
  window. Final state is shell/non-root ADB, Wi-Fi `192.168.200.205`, MUSIC
  volume 8, TCP ADB 5555/37099 closed, and slot-B Recovery untouched. See
  `device/lenovo/TB321FU/documents/20260711_m8.117_awinic_autobus_speaker_trace_tool.md`.
- M8.118/M8.119 confirms that runtime AWINIC kprobes and
  `aw882xx_dlkm:SYMBOL` module-qualified kprobe syntax are accepted, then
  tests a temporary vendor init early-boot hook intended to retain AWINIC
  cold-probe/reset tracefs evidence. The diagnostic hook was present in the
  built and flashed runtime, but post-boot capture showed `kprobe_events=`,
  GPIO/I2C filters `none`, event enables `0`, no `tb321fu_awboot` event
  directories, and trace `entries-in-buffer/entries-written: 0/0`. The same
  boot still retained AWINIC bus-4 init logs for both `4-0034` and `4-0037`,
  with the later asymmetric `4-0034` I2C `error=-107` behavior reproduced.
  This means the vendor init hook lane is negative/inconclusive and must not
  be treated as proof that reset/probe/GPIO events did not occur. The
  temporary hook was removed, a hook-free `vendor.img`
  (`9d11e2893a7c5f89b316e58abb565f54301beb2a2aa7b095bc7a9b3e7fe54471`) was
  rebuilt, boot-chain checks passed, only `vendor_a` was reflashed, and slot A
  returned to `sys.boot_completed=1` with shell/non-root ADB and TCP ADB
  properties unset. A follow-up live Wi-Fi check in the restore artifact shows
  `wirelesscable_24` connected, IPv4 `192.168.200.205/24`, successful
  tablet-to-gateway and host-to-tablet ping, and TCP ADB 5555 closed by
  refusal. See
  `device/lenovo/TB321FU/documents/20260711_m8.118_awinic_module_kprobe_boot_hook_boundary.md`.
- M8.120 revalidates the current IPv4-only root Wi-Fi ADB observation lane and
  attempts two USB HID watch windows. The Wi-Fi ADB lane is positive:
  `192.168.200.205:37099` opened as root with IPv6 disabled/flushed, host TCP
  connected, and cleanup restored shell/non-root USB ADB with TCP ADB 37099
  and 5555 closed. The HID window is no-event/pending, not a platform-negative
  accessory conclusion: pre-swap baseline and both 180-sample/150-sample watch
  windows stayed at `current_mode=ufp`, `power_role=sink`, `data_role=device`,
  `host_connected=false`, `num_connects=0`, with no downstream VID/PID,
  `/dev/bus/usb`, `/dev/hidraw*`, or USB mouse/input device. The evidence is
  consistent with the USB ADB cable remaining attached or the physical swap
  missing the watch window. Future accessory work should use the same Wi-Fi
  lane but wait for explicit human readiness before starting the HID or mass
  storage watch. See
  `device/lenovo/TB321FU/documents/20260711_m8.120_wifi_adb_hid_observation_window.md`.
- M8.121 attempts a no-image-change AWINIC module reload trace to capture
  lower cold-probe/reset evidence, but the run blocks at the first sysfs
  unbind: `echo 5-0034 > /sys/bus/i2c/drivers/aw882xx_smartpa/unbind`.
  Separate root capture shows the writing shell in `Ds` state, `5-0034`
  absent from the driver directory but still present as an I2C device node,
  `5-0037` still bound, and `aw882xx_dlkm` still live with refcnt `2`.
  The deferred kprobe reload phase was never reached, so this is not
  cold-probe reset evidence. It is a new boundary that post-boot unbind/rebind
  or module reload is not a safe default investigation path for the `0x34`
  side. Tracefs was stopped and a normal reboot restored both AWINIC nodes,
  shell/non-root ADB, Wi-Fi IPv4 `192.168.200.205/24`, and TCP ADB closed.
  See
  `device/lenovo/TB321FU/documents/20260711_m8.121_awinic_5_0034_unbind_hang_boundary.md`.
- M8.122 reviews the AWINIC remove/stop/workqueue source path after the M8.121
  unbind hang without touching the device. The static review does not prove a
  single blocked call because M8.121 missed the D-state stack, but it explains
  why post-boot unbind/rebind is a poor default path: `aw882xx_i2c_remove()`
  removes IRQ/sysfs, calls `aw882xx_device_remove()`, then unregisters the
  codec without first running the normal locked `aw882xx_device_stop()` path;
  `aw882xx_device_remove()` only deinitializes monitor/cali/auth state; codec
  remove destroys the shared `aw882xx` workqueue after profile deinit without
  visible explicit cancellation of all delayed works; and monitor deinit can
  wait in `cancel_delayed_work_sync()` while monitor/start/interrupt/stop
  paths can issue I2C against the same client. The normal shutdown path does
  call locked `aw882xx_device_stop()`, matching the fact that reboot recovered
  while sysfs unbind blocked. Next AWINIC work should prefer stock runtime
  comparison or a deliberate vendor_dlkm/kernel instrumentation branch, not a
  repeated casual `5-0034` unbind. See
  `device/lenovo/TB321FU/documents/20260711_m8.122_awinic_remove_path_static_boundary.md`.
- M8.123 adds `tools/tb321fu_usb_accessory_wifi_watch.py`, a gated helper for
  the next human-confirmed physical USB accessory window. The helper opens a
  temporary IPv4-only root Wi-Fi ADB lane on `192.168.200.205:37099`, samples
  USB/Type-C/HID/input/storage state over the TCP target, captures focused
  log tails, then unroots over TCP before switching ADB back to USB mode. Two
  no-accessory smoke runs verified that the helper opens the lane, collects
  samples, and closes cleanup back to shell/non-root USB ADB with TCP ADB
  37099/5555 refused. This is not a new physical accessory result; it is the
  reproducible watch path for the next HID or mass-storage attempt. The final
  runtime has `service.adb.root=0`, `service.adb.tcp.port=0`, USB ADB present,
  Wi-Fi IPv4 `192.168.200.205/24`, TCP ADB closed, and IPv6 disabled on the
  current runtime Wi-Fi lane. See
  `device/lenovo/TB321FU/documents/20260711_m8.123_usb_accessory_wifi_watch_tool.md`.
- M8.31 external accessory read-only baseline captured that the proprietary
  QTI USB HAL and gadget HAL blobs/rc/VINTF in the vendor tree match stock ZUX,
  the ADB peripheral lane is coherent on `a600000.dwc3`, `card0-DP-1` is
  exposed, and stock-equivalent `/storage/usbotg` fstab remains. At that
  boundary, PackageManager did not advertise `android.hardware.usb.host` or
  `android.hardware.usb.accessory`, and current ueventd/vendor packaging was
  missing several stock Type-C/USB/HID accessory declarations. Physical
  accessories are not validated by this baseline. M8.52 later distinguishes
  those stock-matching proprietary blobs from the currently built USB HAL
  output. See
  `device/lenovo/TB321FU/documents/20260710_m8.31_external_accessory_readonly_baseline.md`.
- M8.33 closes the app-visible USB host/accessory feature declaration gap from
  M8.31: standard AOSP `android.hardware.usb.host.xml` and
  `android.hardware.usb.accessory.xml`, matching stock ZUX hashes, are now
  packaged into vendor permissions. After `vendorimage`, boot-chain checks, and
  a `vendor_a`-only flash, PackageManager advertises both
  `android.hardware.usb.host` and `android.hardware.usb.accessory`, `cmd package
  has-feature` returns `true` for both, on-device XML hashes match stock/AOSP,
  Wi-Fi remains connected/routable, Photos permissions are preserved, Bluetooth
  is ON, and Hall bridge/SensorService remain healthy. Physical USB/Type-C/DP
  accessories remain unvalidated.
- M8.34 validates the post-M8.33 Bluetooth headset route after the user
  connected WH-1000XM6. Read-only state showed A2DP/HFP active, HID Host
  connected, A2DP offload enabled, and LDAC selected. A short VLC playback of
  the existing silent audio file entered `PLAYING`; Bluetooth manager recorded
  A2DP stream started/offloaded events; AudioPolicy exposed `BT A2DP Out` for
  WH-1000XM6; and AudioFlinger reported one active VLC track on
  `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP`. Playback was paused at the end. Final
  health kept slot A boot-complete, system_server start count 1, USB
  host/accessory features true, Hall bridge running, WH-1000XM6 connected, and
  Wi-Fi connected/routable. This is a system route/offload smoke gate, not a
  new physical audibility or long-playback closure. See
  `device/lenovo/TB321FU/documents/20260710_m8.34_bluetooth_headset_post_usb_feature_validation.md`.
- M8.35 is negative for the first physical USB HID mouse observation with the
  user's setup: one USB-C port connected for ADB and the other connected to an
  Apple USB-C adapter with a USB mouse. The Type-C/USB port layer sees `port1`
  connected as `dfp/source/host`, but `UsbHostManager` reports
  `num_connects=0`, descriptor dumps say no USB devices have been connected,
  `/sys/bus/usb/devices` is empty, `/dev/bus/usb` does not exist, and
  `getevent`/`dumpsys input` show no USB mouse/HID input device. This places
  the current failure below Android InputReader and below USB host device
  enumeration, not at PackageManager feature declaration. The user's follow-up
  configurations, `port0` adapter mouse plus ADB coexisting and `port0` mouse
  with `port1` ADB, both made ADB unobservable; after ADB returned, retained
  logs showed only transient xHCI root-hub registration/removal and no
  downstream mouse enumeration. Per user instruction on 2026-07-10 JST, wired
  accessory validation is now pending additional physical preparation and must
  not continue by default. See
  `device/lenovo/TB321FU/documents/20260710_m8.35_usb_hid_mouse_current_observation.md`.
- M8.36 adds an autonomous post-M8.35 normal reboot check of the Wi-Fi boot
  guard. A scoped `adb -s HA2C5K1V reboot` did not return inside the default
  60-second transport watch, matching the existing M8.27/M8.28 timing
  boundary, but later ADB returned. `/proc/uptime` and boot reason
  `reboot,shell` validate a fresh normal reboot. The guard logged
  `recovered attempt=1`, final Wi-Fi was enabled, connected to
  `wirelesscable_24`, ConnectivityService-validated, and pings to `8.8.8.8`
  and `google.com` had `0%` loss. Bluetooth stayed ON with zero crashes,
  SensorService still exposed both ROHM Hall sensors, and `getevent -lp` still
  exposed `TB321FU Folio Lid` / `SW_LID`. No source, build, flash, partition,
  AVB, `fstab.qcom`, userdata, metadata, runtime USB role, or slot-B Recovery
  state changed. See
  `device/lenovo/TB321FU/documents/20260710_m8.36_wifi_guard_post_usb_normal_reboot.md`.
- M8.37 is positive for an autonomous 20-minute current-lane watch after
  M8.36. The pass sent one sleep keyevent, sampled every two minutes, then sent
  one wake keyevent and final pings. Sample 0 reached Dozing; samples 1-10
  stayed Asleep. ADB remained available, Android stayed boot-complete with
  system_server start count 1, Wi-Fi stayed enabled/connected to
  `wirelesscable_24` with each sample pinging `8.8.8.8` at `0%` loss,
  Bluetooth stayed ON with zero crashes, SensorService kept 42 hardware sensors
  including both ROHM Hall sensors, and `getevent -lp` kept
  `TB321FU Folio Lid` / `SW_LID`. Final wake restored Awake state, final Wi-Fi
  remained ConnectivityService-validated, and pings to `8.8.8.8` and
  `google.com` had `0%` loss. This is USB-powered/ADB-attached sleep
  retention, not unplugged suspend, overnight drain, physical folio, or
  headset route retention. See
  `device/lenovo/TB321FU/documents/20260710_m8.37_current_lane_20min_watch.md`.
- M8.38 is positive for four consecutive autonomous screen-on VLC local MP4
  playback cycles on the current QTI Codec2 image. VLC 3.7.1 launched the
  existing `/sdcard/Movies/BEATMANIAIIDX-20260414-2145.mp4` as four cold
  starts and each cycle reached a complete `c2.qti.avc.decoder` 1920x1080 AVC
  metric with 149 seconds of playback and 8998 frames. Representative
  screenshots show rendered MP4 frames; final runtime stayed boot-complete with
  system_server start count 1, Wi-Fi connected/validated/routable, Bluetooth
  ON with zero crashes, and Hall/folio exposure preserved. This strengthens the
  screen-on app-media decode/render path, but it is not an audio-quality
  closure: each cycle still reported one speaker xrun at file-end teardown, and
  VLC raised speaker MUSIC volume from 0 to 3 during cycle 2. The pass restored
  current and persistent speaker MUSIC volume to 0 afterward. See
  `device/lenovo/TB321FU/documents/20260710_m8.38_vlc_repeated_screenon_playback.md`.
- M8.39 completes a read-only media codec and advanced-audio inventory. Runtime
  `dumpsys media.player` advertises 49 codecs, including 16 QTI hardware
  Codec2 entries: AV1/AVC/HEVC/VP9 decoders in normal, low-latency, and secure
  variants plus HEIC/AVC/HEVC/HEVC-CQ encoders. AOSP `codec2::software` still
  supplies 20 software decoders and 13 software encoders. The current runtime
  XML is a 29-component QTI subset of the 73-component stock ZUX/ROW XML, but
  the missing stock Google XML includes do not remove runtime AOSP software
  codecs. QTI audio Codec2 remains unadvertised/unwired in the current
  runtime despite the XML include. LDAC is already system-positive at the basic
  WH-1000XM6 route/offload level, but deeper LDAC/AAC/aptX codec-quality gates
  remain open. Dolby Atmos / DAX / Dolby Vision / Dolby media C2 are not
  supported by current runtime evidence; stock ZUX contains the broader Dolby
  stack, so track Dolby as a reviewed feature-parity ToDo, not an immediate
  default branch. See
  `device/lenovo/TB321FU/documents/20260710_m8.39_media_codec_inventory_advanced_audio.md`.
- M8.40 adds a short autonomous VLC non-AVC local playback smoke. Synthetic
  640x360 4-second HEVC, VP9, and AV1 clips were pushed under
  `/sdcard/Movies/TB321FU_CODEC_TESTS/`. VLC launched all three successfully
  and screenshots show rendered frames. MediaCodec metrics prove HEVC through
  `c2.qti.hevc.decoder` and VP9 through `c2.qti.vp9.decoder`, each with 120
  input frames and about 3 seconds of playback. AV1 rendered in VLC, but this
  pass did not produce a `c2.qti.av1.decoder` metric; VLC logcat shows the
  AV1 decoder module as `dav1d`, so AV1 is display-positive but not QTI
  MediaCodec/hardware-decoder-positive at this boundary. Speaker MUSIC volume
  was kept/restored to 0, final Wi-Fi stayed connected/routable, Bluetooth
  stayed ON with zero crashes, and Hall sensors remained exposed. No source,
  build, flash, partition, AVB, `fstab.qcom`, userdata, metadata, runtime USB
  role, or slot-B Recovery state changed. See
  `device/lenovo/TB321FU/documents/20260710_m8.40_vlc_non_avc_codec_smoke.md`.
- M8.41 closes the targeted AV1 QTI component smoke left open by M8.40. A
  diagnostic `MediaExtractor`/`MediaCodec` harness explicitly requested
  `c2.qti.av1.decoder` for the existing 640x360 4-second AV1 clip; Android
  created `c2.qti.av1.decoder`, decoded to ByteBuffer output, queued 120 input
  frames / 260025 bytes, produced 120 output frames, saw input and output EOS,
  and exited rc 0 in 101 ms. This proves direct QTI AV1 component allocation
  and decode, but not VLC app selection, visual Surface rendering, secure /
  low-latency / HDR / 10-bit / high-resolution cases, or long playback. A
  non-fatal firmware `AV1 ERROR code 8a000000 obu_error 0` line appeared
  despite successful EOS, and root `app_process` media metrics self-recording
  failed, so harness stdout and CCodec logcat are the primary evidence. The
  pass temporarily restarted `adbd` as root only for classpath and
  `/data/local/tmp` harness access; the temporary jars were removed and `adbd`
  was restored to `uid=2000(shell)` before final health capture. Final state
  kept slot A boot-complete, system_server start count 1, speaker MUSIC volume
  0, Wi-Fi connected/routable, Bluetooth ON with zero crashes, and Hall/folio
  exposure preserved. No source, build, flash, partition, AVB, `fstab.qcom`,
  userdata erase, metadata, vendor blob, runtime USB role, or slot-B Recovery
  state changed. See
  `device/lenovo/TB321FU/documents/20260710_m8.41_av1_mediacodec_direct_smoke.md`.
- M8.42 records the current Bluetooth advanced-audio boundary after the user's
  headset-connect FYI. The capture was read-only and did not attempt playback,
  connection, volume changes, reboot, build, flash, or USB-role changes. At
  capture time Bluetooth was ON with zero crashes and WH-1000XM6 remained a
  bonded Sony headset with A2DP/HEADSET/HID_HOST policy 100 and optional codec
  support enabled, but A2DP reported `Connected: 0`, A2dpService
  `mCurrentDevice: null`, WH-1000XM6 `NotConnected`, and `Offload started
  handle: 0`. This is not an active LDAC playback/offload validation. It does
  confirm that the framework and AudioPolicy still advertise advanced A2DP:
  A2DP offload enabled, codec priorities SBC/AAC/aptX/aptX HD/LDAC, and BT
  A2DP encoded formats LDAC/APTX/APTX_HD/AAC/SBC. Final state kept slot A
  boot-complete, system_server count 1, Wi-Fi connected/routable, Bluetooth
  ON, and Hall/folio exposure preserved. See
  `device/lenovo/TB321FU/documents/20260710_m8.42_bluetooth_advanced_audio_current_boundary.md`.
- M8.43 extends the AV1 QTI component smoke from M8.41 to a Surface consumer.
  A diagnostic `MediaExtractor`/`MediaCodec` harness explicitly requested
  `c2.qti.av1.decoder`, configured an `ImageReader` `ImageFormat.PRIVATE`
  Surface, released each non-EOS output buffer with render=true, and acquired
  120 images from the ImageReader. The run queued 120 input frames / 260025
  bytes, rendered 120 Surface output buffers, acquired 120 Surface images,
  saw input and output EOS, and exited rc 0 in 102 ms. This proves QTI AV1
  ByteBuffer and Surface smoke, but not VLC app selection, physical display
  presentation, secure / low-latency / HDR / 10-bit / high-resolution cases,
  or long playback. The same non-fatal firmware `AV1 ERROR code 8a000000
  obu_error 0` and root `app_process` media metrics self-record caveat remain.
  The pass temporarily used `adbd root` only for classpath and
  `/data/local/tmp` harness access; the jar was removed and `adbd` was restored
  to `uid=2000(shell)`. Final state kept slot A boot-complete, system_server
  count 1, speaker MUSIC volume 0, Wi-Fi connected/routable, Bluetooth ON with
  zero crashes, and Hall/folio exposure preserved. See
  `device/lenovo/TB321FU/documents/20260710_m8.43_av1_mediacodec_surface_smoke.md`.
- M8.44 is positive for a 60-minute USB-powered, ADB-attached explicit
  screen-off retention watch. The pass sent one sleep keyevent, sampled every
  five minutes from 13:36:06 to 14:36:58 JST, then sent one wake keyevent and
  captured final awake state at 14:37:23 JST. All 13 sleep samples stayed
  `mWakefulness=Asleep` with `mHoldingDisplaySuspendBlocker=false`; final
  awake returned to `mWakefulness=Awake`. Across pre, sleep samples, and final
  awake, ADB stayed available, Android stayed boot-complete with system_server
  start count 1, Wi-Fi stayed connected to `wirelesscable_24`,
  ConnectivityService-validated, and routable with `0%` packet loss to
  `8.8.8.8` and `google.com`, Bluetooth stayed ON with zero crashes, and both
  ROHM Hall sensors plus `TB321FU Folio Lid` / `SW_LID` stayed exposed. Battery
  level rose from 84 to 89 under USB power. No source, build, flash,
  partition, AVB, `fstab.qcom`, userdata, metadata, vendor blob, runtime USB
  role, or slot-B Recovery state changed. This strengthens USB/ADB-attached
  current-lane retention evidence but does not close unplugged suspend,
  overnight drain, physical folio close/open, or headset route retention. See
  `device/lenovo/TB321FU/documents/20260710_m8.44_power_wifi_bt_hall_60min_watch.md`.
- M8.45 is positive for five consecutive normal slot-A Android reboots after
  the M8.44 60-minute screen-off watch, followed by a scoped bootloader
  slot-health check and return to Android. Pre, cycles 1-5, and the final
  post-bootloader runtime all reached `sys.boot_completed=1` on slot A with
  system_server start count 1. Each runtime kept Wi-Fi enabled, connected to
  `wirelesscable_24`, ConnectivityService-validated, and externally routable
  with `0%` packet loss to `8.8.8.8` and `google.com`; Bluetooth stayed ON
  with zero crashes; Hall sensors plus `TB321FU Folio Lid` / `SW_LID` stayed
  exposed; PackageManager USB host/accessory features remained `true true`;
  Google Photos remained installed; and speaker MUSIC volume stayed 0. The
  bootloader check reported `product: kirby`, `current-slot: a`,
  `slot-successful:a: yes`, `slot-retry-count:a: 5`, and
  `slot-unbootable:a: no`, then `fastboot reboot` returned to healthy Android.
  No source, build, flash, partition, AVB, `fstab.qcom`, userdata, metadata,
  vendor blob, runtime USB role, or slot-B Recovery state changed. This
  strengthens current-lane reboot and A/B slot-successful evidence after M8.44
  but does not close flash/dirty boot, unplugged/overnight power, physical
  folio, headset route retention, Google Photos account/sync behavior, or
  physical USB accessory validation. See
  `device/lenovo/TB321FU/documents/20260710_m8.45_normal_reboot_soak_post_m844.md`.
- M8.46 is positive for Google Photos explicit HomeActivity launch and
  two-minute foreground stability after the M8.45 reboot soak. A scoped
  `am start -W -n com.google.android.apps.photos/.home.HomeActivity` returned
  `Status: ok` for `com.google.android.apps.photos/.home.HomeActivity` with
  `LaunchState: WARM`, `TotalTime: 200`, and `WaitTime: 201`. Focus moved from
  Launcher to Photos by the 15-second sample and stayed on Photos through 30,
  60, 120 seconds, and final capture. The Photos package stayed installed at
  version `7.82.0.937646388`, the same Photos process stayed alive,
  user-selected media permissions/appops remained granted/allowed for images,
  video, selected visual media, and media location, and Photos-scoped logcat
  had no fatal exception, ANR, crash, process-death, or force-finish
  indicator. Wi-Fi stayed connected, validated, and routable; Bluetooth stayed
  ON with zero crashes; speaker MUSIC volume stayed 0. An earlier `monkey`
  launch attempt is classified as an invalid harness result because
  `monkey`/`app_process` crashed with rc 134 while focus stayed on Launcher
  and the Photos process stayed alive. This pass does not add new MediaStore
  row evidence because a shell `content query` probe aborted; M8.32 remains
  the media-access baseline. No account, backup, sync, permission, source,
  build, flash, partition, userdata, metadata, runtime USB, or slot-B Recovery
  state changed. See
  `device/lenovo/TB321FU/documents/20260710_m8.46_google_photos_post_m845_launch.md`.
- M8.47 completes a read-only Dolby feature-parity static scope check. Current
  runtime remains Dolby-negative for media/playback support: no Dolby/DMS/DVS
  properties, init services, service-list entries, HAL publications, VINTF
  files, Dolby service binaries, `c2.dolby*` libraries, `libcodec2_store_dolby`,
  or Dolby MediaCodec entries are present; only
  `/vendor/lib64/libdolbyottcameracontrol.so` is present, matching the existing
  camera-vendor residue boundary. The current source/vendor tree has only five
  Dolby-named fragments: DMS/DVS/Dolby C2 VINTF XML plus
  `libdolbyeglcore.so` and `libdolbyottcameracontrol.so`; current packaging
  wires QTI media C2 services, not Dolby services. Stock ZUX and ROW have a
  much broader stack, including DMS/DVS services, Dolby media C2 audio/vision
  services, DAX config/version properties, Dolby Vision config, Dolby audio
  codec XML, `c2.dolby*` libraries, `libcodec2_store_dolby.so`, and sepolicy
  contexts. Treat Dolby Atmos / DAX / Dolby Vision / Dolby media C2 as a
  reviewed feature-parity branch, not an immediate default implementation. No
  source, build, flash, partition, userdata, metadata, runtime USB, or slot-B
  Recovery state changed. See
  `device/lenovo/TB321FU/documents/20260710_m8.47_dolby_feature_parity_static_scope.md`.
- M8.48 is positive for a Google Photos foreground to explicit screen-off
  30-minute retention watch. A scoped `am start -W` delivered Photos
  HomeActivity to the already top-most Photos instance, then one sleep keyevent
  moved the device from Photos foreground/`mWakefulness=Awake` into
  `mWakefulness=Asleep`. Samples `sleep_00..sleep_06` from 15:21:20 to
  15:51:47 JST all stayed `mWakefulness=Asleep` with
  `mHoldingDisplaySuspendBlocker=false`; the Photos process PID stayed alive
  throughout, with `mCurrentFocus=null` while screen-off. One wake keyevent
  returned to `mWakefulness=Awake`, `mHoldingDisplaySuspendBlocker=true`, and
  Photos HomeActivity foreground at 15:51:57 JST. Across all samples, slot A
  stayed boot-complete with system_server count 1, Wi-Fi stayed enabled,
  connected to `wirelesscable_24`, ConnectivityService-validated, and
  externally routable with `0%` packet loss to `8.8.8.8` and `google.com`;
  Bluetooth stayed ON with zero crashes; speaker MUSIC volume stayed 0; and
  Photos media permissions/appops stayed granted/allowed for images, video,
  selected visual media, and media location. The broad Photos log grep caught
  `AnrTimerService` warning lines because the service name contains `Anr`, but
  the stricter fatal/`am_crash`/`am_anr`/Photos process-death/force-finish
  filter is empty. This is USB-powered/ADB-attached Photos screen-off
  retention, not unplugged drain, overnight idle, account/sync behavior,
  physical folio validation, or headset route retention. No source, build,
  flash, partition, userdata, metadata, runtime USB, or slot-B Recovery state
  changed. See
  `device/lenovo/TB321FU/documents/20260710_m8.48_photos_foreground_screenoff_30min.md`.
- M8.49 adds a higher-priority external-accessory prerequisite: before
  reopening physical USB/Type-C accessory validation, stabilize the observation
  transport by pinning the Wi-Fi address and selecting a deterministic Wi-Fi
  ADB port/path. The read-only capture found slot A boot-complete with Wi-Fi
  connected to `wirelesscable_24` on `wlan0`, MAC `20:36:d0:4e:0f:e3`,
  IPv4 `192.168.200.205/24`, ConnectivityService `VALIDATED`, and the saved
  Wi-Fi config still using `IP assignment: DHCP`. Host ADB currently sees
  `HA2C5K1V` over USB only; `service.adb.tcp.port`,
  `persist.adb.tcp.port`, and `persist.sys.adb.tcp.port` are empty, and no
  ADB TCP listener was observed. Preferred low-risk address pinning is a
  router/DHCP reservation for the observed MAC; Android static-IP UI and
  persistent `persist.adb.tcp.port` remain reviewed choices because either can
  break or expose remote transport if configured incorrectly. No runtime Wi-Fi
  setting, ADB property, source, build, flash, partition, userdata, metadata,
  runtime USB role, or slot-B Recovery state changed. See
  `device/lenovo/TB321FU/documents/20260710_m8.49_wifi_adb_transport_prereq.md`.
- M8.50 advances the Wi-Fi ADB prerequisite with a read-only host reachability
  check. The build host has `enp0s31f6` on `192.168.200.18/24`; route to the
  tablet's current Wi-Fi IP `192.168.200.205` is direct through that interface;
  host ping returned 4/4 replies with `0%` packet loss; and host neighbor
  cache resolves `192.168.200.205` to `20:36:d0:4e:0f:e3`, matching the tablet
  `wlan0` MAC. Tablet Wi-Fi remained connected to `wirelesscable_24` and
  ConnectivityService-validated. ADB TCP remains intentionally disabled:
  host ADB sees USB transport only, selected ADB TCP/TLS properties are empty,
  on-device sockets show no TCP ADB listener, and host probes to ports `5555`
  and `37099` returned connection refused from the reachable tablet IP. This
  proves the current LAN path is suitable for a future runtime-only Wi-Fi ADB
  proof, but does not yet open ADB on the LAN. Because current runtime has
  `ro.adb.secure=0`, enabling ADB TCP remains security-sensitive and should be
  explicit, runtime-only first, and done while USB fallback is still attached.
  No runtime Wi-Fi setting, ADB property, source, build, flash, partition,
  userdata, metadata, runtime USB role, or slot-B Recovery state changed. See
  `device/lenovo/TB321FU/documents/20260710_m8.50_wifi_adb_host_reachability.md`.
- M8.51 records the current Bluetooth advanced-audio boundary after the M8.49
  / M8.50 external-accessory transport work. Bluetooth is still ON, WH-1000XM6
  remains the only bonded device with A2DP/HEADSET/HID_HOST policy `100` and
  optional codec support enabled, A2DP offload remains enabled, A2DP codec
  priorities still include SBC/AAC/aptX/aptX HD/LDAC, and AudioPolicy still
  advertises BT A2DP encoded formats LDAC/APTX/APTX_HD/AAC/SBC. The current
  headset state is disconnected rather than active: adapter connection state is
  `STATE_DISCONNECTED`, A2DP connected count is `0`, A2DP active device is
  `null`, HFP connected count is `0`, HID Host is `HIDH_DEV_NO_CONN`, native
  A2DP reports connected audio channels `0` and offload started handle `0`,
  and AVRCP volume memory marks WH-1000XM6 `NotConnected`. AudioPolicy selects
  speaker for MUSIC, AudioFlinger has no active output tracks, MUSIC volume is
  `0`, and no Bluetooth/audio tombstone or recent crash-buffer evidence was
  found. No connection attempt, playback, volume change, reboot, source, build,
  flash, partition, userdata, metadata, runtime USB, ADB TCP, or slot-B
  Recovery state changed. See
  `device/lenovo/TB321FU/documents/20260710_m8.51_bluetooth_advanced_audio_current_disconnected.md`.
- M8.52 completes a read-only post-M8.35 external-accessory static parity
  review. Current build output still packages the M8.33 USB host/accessory
  feature XML, system `com.android.future.usb.accessory`, `lsusb`, and the
  stock-equivalent `/storage/usbotg` fstab path. Current ueventd already keeps
  the QVR `/dev/bus/usb/*` and `/dev/hidraw*` rules, so those are not missing
  parity items. Remaining static gaps are narrower: current Type-C ueventd
  still lacks stock `system usb` role ownership, `port_type`,
  partner `accessory_mode`, and `port1` rules; stock Lenovo/Olympia keyboard
  LED rules are absent; the stock-matching proprietary USB HAL blobs are
  present in the vendor tree but the current `out/vendor/bin/hw` uses
  source-built `vendor/qcom/opensource/usb/hal` modules from `device.mk`; and
  external-accessory-related modules are packaged in `vendor_ramdisk` with
  hashes differing from ZUX/ROW stock `vendor_dlkm` references. No root cause,
  new accessory positive, software fix, runtime USB role change, ADB TCP
  enablement, build, flash, partition, userdata, metadata, AVB, or slot-B
  Recovery change was made. The next autonomous branch should start with a
  reviewed device-owned Type-C ueventd parity change; USB HAL packaging and
  module/vendor_dlkm work require stronger review. See
  `device/lenovo/TB321FU/documents/20260710_m8.52_external_accessory_static_parity_after_m835.md`.
- M8.53 closes that first device-owned Type-C ueventd parity branch. Only
  `device/lenovo/TB321FU/rootdir/etc/ueventd.qcom.rc` changed: `port0` and
  `port1` now both carry stock-shaped `data_role`, `power_role`, `port_type`,
  and partner `accessory_mode` permissions with group `usb`. `vendorimage`
  built successfully, `tools/tb321fu/check_boot_chain.py --checks all` passed
  with `failures=0 warnings=0`, and only `vendor_a` was flashed through
  userspace fastbootd while slot A stayed current. Slot A returned to
  boot-complete in 80 seconds with `sys.system_server.start_count=1`; runtime
  `/vendor/etc/ueventd.rc` hash
  `fad21d085550973730a363b5631f837be2e1601174b151d75735582ce2a5cbcd` matches
  the built/source file and contains the new Type-C rules; USB host/accessory
  features remain true. The immediate post-boot sample briefly caught Wi-Fi
  disabled before the existing guard completed, then the guard logged
  `recovered attempt=1` and final Wi-Fi was connected/validated/routable with
  `0%` loss to `8.8.8.8` and `google.com`. Bluetooth stayed ON. Current USB is
  still no-accessory ADB peripheral state: `port0` `ufp/sink/device`, `port1`
  disconnected, `UsbHostManager num_connects=0`. No boot/init/vendor_boot,
  dtbo, vbmeta, fstab, userdata, metadata, slot-B Recovery, vendor blob, USB
  HAL, or kernel-module change was made. Physical accessory behavior remains
  unvalidated. See
  `device/lenovo/TB321FU/documents/20260710_m8.53_typec_ueventd_parity.md`.
- M8.54 confirms M8.53 survives one normal Android reboot. A scoped
  `adb -s HA2C5K1V reboot` returned to slot-A boot-complete in 78 seconds with
  `sys.system_server.start_count=1`. Runtime `/vendor/etc/ueventd.rc` kept
  hash `fad21d085550973730a363b5631f837be2e1601174b151d75735582ce2a5cbcd` and
  the M8.53 `port0`/`port1` Type-C rules; USB host/accessory features stayed
  true. The Wi-Fi boot guard again did real recovery work and logged
  `recovered attempt=1`; final Wi-Fi was connected/validated/routable with
  `0%` loss to `8.8.8.8` and `google.com`. Bluetooth stayed ON. USB remained
  no-accessory ADB peripheral state with `port0` `ufp/sink/device`, `port1`
  disconnected, and `UsbHostManager num_connects=0`. No build, flash,
  partition, userdata, metadata, fstab, AVB, slot-B Recovery, ADB TCP, or
  physical accessory action was made in this pass. See
  `device/lenovo/TB321FU/documents/20260710_m8.54_post_typec_ueventd_normal_reboot.md`.
- M8.55 closes the root cause of the repeated post-boot Wi-Fi guard recovery
  path. Read-only pre-fix logs showed the first framework/HAL Wi-Fi start
  racing ahead of `wificond`: `dumpsys wifi` recorded
  `CMD_STA_START_FAILURE` and
  `numSetupClientInterfaceFailureDueToWificond=1`, while init only started
  `wificond` after the failed first start and the TB321FU data-prep triggers
  ran even later. `device/lenovo/TB321FU/init/tb321fu_wifi_init.rc` now adds an
  early `post-fs-data` block that writes `cnss/fs_ready`,
  creates/relabels the Wi-Fi data/log directories, and starts `wificond`
  before the framework's first boot Wi-Fi enable attempt. `vendorimage` built,
  boot-chain checks passed, and only active-slot `vendor_a` was flashed.
  Post-flash runtime returned to slot-A boot-complete with system_server count
  1, the runtime init file hash
  `cf3cceb31c0acb162fb54367617305119c04f7cdd6d468e33699eeec43c42f9f`
  matched source/out, `dumpsys wifi` had no `CMD_STA_START_FAILURE` and zero
  HAL/wificond/supplicant setup-interface failures, the first Settings Wi-Fi
  start reached `WIFI_ENABLED` / `CMD_IP_CONFIGURATION_SUCCESSFUL`, and the
  guard logged `ok attempt=1` rather than `recovered attempt=1`. Final Wi-Fi
  was connected/validated/routable with `0%` loss to `8.8.8.8` and
  `google.com`; Bluetooth stayed ON and USB host/accessory features stayed
  true. The guard remains as a fail-safe. No boot/init/vendor_boot, dtbo,
  vbmeta, fstab, userdata, metadata, slot-B Recovery, vendor blob, USB HAL,
  kernel-module, ADB TCP, or physical-accessory change was made. See
  `device/lenovo/TB321FU/documents/20260710_m8.55_wifi_wificond_earlyprep.md`.
- M8.56 confirms M8.55 survives one normal Android reboot without falling back
  to guard recovery. A scoped `adb -s HA2C5K1V reboot` returned to slot-A
  boot-complete at `2026-07-10T17:05:53+09:00`, about 79 seconds after the
  reboot command, with `sys.system_server.start_count=1`. Runtime
  `/vendor/etc/init/tb321fu_wifi_init.rc` hash stayed
  `cf3cceb31c0acb162fb54367617305119c04f7cdd6d468e33699eeec43c42f9f`.
  Post-reboot `dumpsys wifi` again had no `CMD_STA_START_FAILURE`, all
  HAL/wificond/supplicant setup-interface failure counters were 0, the first
  Settings Wi-Fi start reached `WIFI_ENABLED` /
  `CMD_IP_CONFIGURATION_SUCCESSFUL`, and the guard logged
  `ok attempt=1` rather than `recovered attempt=1`. Final Wi-Fi was connected
  to `wirelesscable_24` at `192.168.200.205`, ConnectivityService-validated,
  and externally routable with `0%` packet loss to `8.8.8.8` and `google.com`.
  Bluetooth stayed ON with zero framework crashes, USB host/accessory features
  stayed true, Google Photos remained installed, and ADB TCP remained disabled.
  No source, build, flash, partition, userdata, metadata, fstab, AVB,
  slot-B Recovery, slot, ADB TCP, or physical-accessory action was made. See
  `device/lenovo/TB321FU/documents/20260710_m8.56_wifi_earlyprep_normal_reboot.md`.
- M8.57 adds two more normal Android reboot cycles on the M8.55 early-prep
  image, making the current proof three consecutive normal reboot validations
  when combined with M8.56. Cycle 1 boot-completed at
  `2026-07-10T17:12:15+09:00`; cycle 2 boot-completed at
  `2026-07-10T17:14:09+09:00`. Both cycles stayed slot A with
  `sys.system_server.start_count=1`, connected Wi-Fi to `wirelesscable_24` at
  `192.168.200.205`, passed pings to `8.8.8.8` and `google.com` with `0%`
  loss, had no `CMD_STA_START_FAILURE`, kept HAL/wificond/supplicant
  setup-interface failure counters at 0, and logged
  `TB321FU_WIFI_BOOT_GUARD: ok attempt=1 status=Wifi is enabled` rather than
  recovery. Final runtime kept the M8.55 init hash
  `cf3cceb31c0acb162fb54367617305119c04f7cdd6d468e33699eeec43c42f9f`,
  Bluetooth ON with zero crashes, USB host/accessory features true, Google
  Photos installed, and ADB TCP disabled. No source, build, flash, partition,
  userdata, metadata, fstab, AVB, slot-B Recovery, slot, ADB TCP, or
  physical-accessory action was made. See
  `device/lenovo/TB321FU/documents/20260710_m8.57_wifi_earlyprep_reboot_soak.md`.
- M8.58 refines the higher-priority Wi-Fi ADB transport prerequisite without
  changing runtime configuration. Current state remains USB-only ADB, Wi-Fi on
  `wirelesscable_24` at `192.168.200.205/24`, MAC `20:36:d0:4e:0f:e3`, host
  `enp0s31f6` on `192.168.200.18/24`, direct host route, ARP/neighbor match,
  and host ping `0%` loss. Saved Wi-Fi config is still DHCP; `cmd wifi` has no
  static-IP option; framework Wi-Fi config XML supports static
  `IpConfiguration` only through a framework/API/UI or elevated data-store
  path. Raw ADB TCP remains closed on `:5555` and `:37099`;
  `service.adb.tcp.port` and `persist.adb.tcp.port` are empty. Wireless
  Debugging/TLS support is present (`cmd adb is-wifi-supported=true`,
  `is-wifi-qr-supported=true`) but disabled (`adb_wifi_enabled=0`,
  empty `service.adb.tls.port`). Because `ro.adb.secure=0`, raw
  `adb tcpip <port>` must remain an explicitly approved, runtime-only proof
  with USB fallback and immediate `adb usb` close verification; persistent
  `persist.adb.tcp.port` remains not default. Preferred address pinning is
  router/DHCP reservation for MAC `20:36:d0:4e:0f:e3`, ideally retaining
  `192.168.200.205`. See
  `device/lenovo/TB321FU/documents/20260710_m8.58_wifi_adb_transport_method.md`.
- M8.59 is positive for a post-M8.55 20-minute USB-powered, ADB-attached
  explicit screen-off watch. The pass started slot A boot-complete with
  system_server count 1, Wi-Fi connected to `wirelesscable_24` at
  `192.168.200.205`, Bluetooth ON, battery level 92 on USB power, ROHM Hall
  sensors present, `tb321fu_hall_lid_bridge=running`, and `TB321FU Folio Lid`
  / `SW_LID` exposed. After `KEYCODE_SLEEP`, samples 0-10 from
  `2026-07-10T17:24:14+09:00` through `17:44:17+09:00` all kept ADB `device`,
  `sys.boot_completed=1`, `sys.system_server.start_count=1`,
  `mWakefulness=Asleep`, Wi-Fi connected to `wirelesscable_24` at
  `192.168.200.205`, `wificond=running`, Bluetooth ON, Hall bridge running,
  and `0%` loss to `8.8.8.8`; battery rose from 92 to 94 while charging. Wake
  returned Android to `mWakefulness=Awake`; post-wake pings to `8.8.8.8` and
  `google.com` both had `0%` loss, Bluetooth still had zero framework crashes,
  the Hall input was still exposed, USB host/accessory features stayed true,
  Google Photos remained installed, and post-watch `dumpsys wifi` kept
  `EnabledState` with all HAL/wificond/supplicant setup-interface failure
  counters at 0. No source, build, flash, partition, userdata, metadata, fstab,
  AVB, slot-B Recovery, slot, ADB TCP, Wi-Fi setting, or physical-accessory
  action was made. See
  `device/lenovo/TB321FU/documents/20260710_m8.59_post_wifi_earlyprep_power_watch.md`.
- M8.60 records the post-M8.59 Bluetooth/A2DP current boundary without changing
  runtime state. Bluetooth remains ON with zero framework crashes; WH-1000XM6
  remains bonded with A2DP/HEADSET/HID_HOST policy `100` and optional codec
  support enabled; A2DP offload remains enabled; A2DP codec priorities and
  selectable configs still include SBC/AAC/aptX/aptX HD/LDAC; AudioPolicy
  still advertises BT A2DP encoded formats LDAC/APTX/APTX_HD/AAC/SBC; and VLC
  plus the known local media files remain present for the next proof. The
  current headset state is disconnected rather than active:
  `ConnectionState=STATE_DISCONNECTED`, A2DP/HFP connected counts are `0`,
  A2DP active device is `null`, AVRCP marks WH-1000XM6 `NotConnected`, HID
  Host is `HIDH_DEV_NO_CONN`, native A2DP connected audio channels are `0`,
  `Offload started handle: 0`, and AudioFlinger is speaker-only with no active
  A2DP track. No connection attempt, playback, volume change, source, build,
  flash, ADB TCP, USB role, or physical-accessory action was made. See
  `device/lenovo/TB321FU/documents/20260710_m8.60_bluetooth_a2dp_current_boundary.md`.
- M8.61 adds five more scoped normal Android reboot cycles on the M8.55 Wi-Fi
  early-prep image without source/build/flash/config changes. All five cycles
  reached slot-A boot-complete in 79-80 seconds with system_server count 1.
  Cycle 1 sampled network too early: immediately after boot-complete Wi-Fi was
  enabled but not yet connected and ping failed, but a late settle check on the
  same boot showed `wirelesscable_24` at `192.168.200.205` with `0%` loss to
  both `8.8.8.8` and `google.com`. Cycles 2-5 used an explicit Wi-Fi settle
  wait and were positive: Wi-Fi wait was 1/0/19/1 seconds, both ping targets
  had `0%` loss, and setup failure counters stayed 0. Artifact search found no
  `CMD_STA_START_FAILURE`, non-zero setup failure counter, Wi-Fi wait failure,
  ping failure, or boot timeout. Final state kept Wi-Fi connected, Bluetooth
  ON with zero crashes, ADB TCP disabled, USB host/accessory features true, and
  Google Photos installed from Play with media permissions granted. See
  `device/lenovo/TB321FU/documents/20260710_m8.61_wifi_earlyprep_additional_reboot_soak.md`.
- M8.62 refreshes the speaker/AWINIC current boundary after M8.61 without
  source/build/flash/config, playback, volume, GPIO, raw I2C, reset, USB role,
  or vendor blob changes. `adbd` was temporarily restarted as root for
  read-only sysfs/gpio/debugfs capture, debugfs was mounted read-only and
  unmounted, and final state restored `uid=2000(shell)` with
  `service.adb.root=0`. The boundary is unchanged: `5-0034` and `5-0037`
  still bind to `aw882xx_smartpa` on `i2c-5`; `5-0034` is channel 0 /
  `one_rst_flag=1` / reset GPIO120 and returns all-zero registers with repeated
  I2C `-107`; `5-0037` is channel 1 / `one_rst_flag=2` / reset GPIO128 and
  returns chip register `0x2308` with no focused `-107` lines. `gpioinfo`
  still shows GPIO120/GPIO128 owned by `"aw882xx_rst"`, debugfs still shows
  GPIO120 `out low` and GPIO128 `out high`, and AudioPolicy still advertises
  stereo speaker-capable primary/deep-buffer routes. `voltage_offset` is not a
  useful discriminator in this pass because both nodes returned 0 / DSP read
  `-22`. See
  `device/lenovo/TB321FU/documents/20260710_m8.62_speaker_awinic_current_after_m861.md`.
- M8.63 refreshes the Google Photos baseline after the user handled the
  post-launch question screen. No source/build/flash/config, account choice,
  permission choice, UI tap, screenshot, UI hierarchy dump, ADB TCP, Wi-Fi
  setting, or USB role change was made. Google Photos still resolves to
  `com.google.android.apps.photos/.home.HomeActivity`, remains installed from
  Play, and keeps media appops allowed for current basic use. An explicit
  `am start -W` returned `Status: ok` / `LaunchState: WARM`; after 60 seconds
  `topResumedActivity`, `ResumedActivity`, and `mCurrentFocus` all remained on
  Photos HomeActivity; the Photos process stayed alive; the strict crash/ANR/
  process-death filter had zero lines; and pings to `8.8.8.8` and
  `google.com` both had `0%` loss. Runtime stayed slot A boot-complete,
  non-root `adbd`, Wi-Fi on `wirelesscable_24`, Bluetooth ON, and ADB TCP
  disabled. See
  `device/lenovo/TB321FU/documents/20260710_m8.63_google_photos_post_human_prompt_current.md`.
- M8.64 adds a bounded 60-minute USB-powered/ADB-attached screen-off watch
  after M8.63, without source/build/flash/config, account, permission, UI tap,
  screenshot/UI dump, ADB TCP, Wi-Fi setting, Bluetooth connection, or USB role
  changes. Thirteen samples from `18:23:25` through `19:23:28` JST all kept
  `sys.boot_completed=1`, `sys.system_server.start_count=1`,
  `mWakefulness=Asleep`, `mHoldingDisplaySuspendBlocker=false`, Wi-Fi connected
  to `wirelesscable_24` with `0%` loss to `8.8.8.8`, Bluetooth ON with zero
  crashes, `tb321fu_hall_lid_bridge=running`, and USB-powered battery rising
  from 93 to 98. Wake returned to `mWakefulness=Awake`; Google Photos
  HomeActivity was again focused/resumed; post-wake pings to `8.8.8.8` and
  `google.com` had `0%` loss; Wi-Fi setup failure counters remained 0; final
  runtime stayed non-root `adbd` with ADB TCP disabled. Boundary: Photos
  process retention is not fully positive because logcat recorded
  `Process com.google.android.apps.photos (pid 4278) has died: fg TPSL` at
  `19:00:08`, followed by top-activity restart as pid `10884`; the fatal/ANR
  filter itself was empty. Per user direction, no >60-minute extension was
  run. See
  `device/lenovo/TB321FU/documents/20260710_m8.64_photos_power_wifi_bt_hall_60min.md`.
- M8.65 implements deterministic Wi-Fi ADB transport tooling for the
  external-accessory prerequisite:
  `device/lenovo/TB321FU/tools/tb321fu_wifi_adb_transport.py`. The default
  `preflight` path is read-only and captures scoped USB ADB state, Wi-Fi
  IP/MAC, Wireless Debugging capability/state, host route/neighbor/ping, raw
  TCP port probes, and a method verdict. The optional `raw-tcp-proof` path is
  gated by `--allow-raw-tcp`; on the current `ro.adb.secure=0` runtime it also
  requires `--ack-insecure-ro-adb-secure0`, supports `--expected-ip`, verifies
  `ro.boot.serialno` over TCP, closes with `adb usb`, and never writes
  persistent ADB TCP properties. `py_compile` and `diff --check` passed. A
  read-only preflight confirmed current Wi-Fi `192.168.200.205` / MAC
  `20:36:d0:4e:0f:e3`, host ping `0%` loss, Wireless Debugging supported but
  disabled, raw TCP `37099` and `5555` closed, and ADB TCP/TLS properties
  empty. A guard run without `--allow-raw-tcp` failed before opening TCP, and
  post-guard properties stayed empty. This does not pin the address or run the
  raw TCP proof yet. See
  `device/lenovo/TB321FU/documents/20260710_m8.65_wifi_adb_transport_tooling.md`.
- M8.66 adds a read-only USB/Type-C/HID accessory state collector:
  `device/lenovo/TB321FU/tools/tb321fu_usb_accessory_collect.py`. The tool
  scopes ADB to `HA2C5K1V`, writes an explicit artifact directory, and captures
  current Android state, `dumpsys usb`, USB feature declarations/properties,
  `cmd usb`, Type-C sysfs visibility, USB bus/device nodes, UDC/configfs,
  `lsusb`, input-device state, Bluetooth/Wi-Fi heads, and USB-focused logcat.
  It does not root `adbd`, switch USB roles, open ADB TCP, or change Wi-Fi,
  Bluetooth, userdata, metadata, partition, image, AVB, `fstab.qcom`, vendor
  blob, or slot-B Recovery state. `py_compile`, `--help`, and `diff --check`
  passed. A no-accessory baseline completed with `rc=0`: USB host/accessory
  features are true; `dumpsys usb` shows the current ADB peripheral state with
  `port0` `ufp/sink/device`, `port1` disconnected, `num_connects=0`,
  `host_connected=false`, `source_power=false`, and `sink_power=true`;
  `/sys/bus/usb/devices` is empty; `/dev/bus/usb` and `/dev/hidraw*` are
  absent; `lsusb` shows no devices; shell is denied for `/sys/class/typec` and
  `/proc/bus/input/devices`. This is tooling plus no-accessory baseline only,
  not a physical accessory positive. See
  `device/lenovo/TB321FU/documents/20260710_m8.66_usb_accessory_collector.md`.
- M8.67 checks the deferred Settings Accessibility crash report on the current
  runtime and does not reproduce it. Direct
  `android.settings.ACCESSIBILITY_SETTINGS` launch returned `Status: ok`,
  focused `com.android.settings/.Settings$AccessibilitySettingsActivity`, and
  kept Settings alive. The top-level Settings tap path also stayed positive:
  UIAutomator found the Japanese `ユーザー補助` row after one scroll, a tap at
  `800,2319` opened `com.android.settings/.SubSettings`, logcat showed
  `AccessibilitySettings` fragment launch and fully drawn reporting, and
  Settings stayed alive as pid `2662`. Strict crash/ANR/process-death filters
  for the direct launch and tap windows both had 0 lines. No source/build/
  flash/config, root, ADB TCP, USB role, Wi-Fi, Bluetooth, userdata, metadata,
  partition, AVB, `fstab.qcom`, vendor blob, or slot-B Recovery state changed.
  Treat the old report as non-reproducible unless a fresh human-observed path
  and Settings fatal/ANR/process-death trace appears. See
  `device/lenovo/TB321FU/documents/20260710_m8.67_settings_accessibility_current.md`.
- M8.68 adds a read-only media/advanced-audio collector and narrows a QTI
  c2audio packaging bug. The collector
  `device/lenovo/TB321FU/tools/tb321fu_media_audio_collect.py` scopes ADB to
  `HA2C5K1V` and captures media/audio services, properties, codec publication,
  AudioPolicy/AudioFlinger, Bluetooth codec/offload state, Dolby runtime
  evidence, QTI c2audio runtime evidence, package features, Wi-Fi head, and
  focused logcat without root, playback, volume, Bluetooth connection, USB
  role, ADB TCP, reboot, flash, or settings changes. The current baseline
  keeps QTI video Codec2 entries for AV1/AVC/HEVC/VP9 plus encoders, but QTI
  audio Codec2 is not advertised; Dolby/DAX/DMS/DVS runtime support is absent;
  WH-1000XM6 is bonded but disconnected while LDAC/APTX/APTX_HD/AAC/SBC A2DP
  formats remain advertised. Runtime c2audio is misinstalled at
  `/vendor/bin/vendor.qti.media.c2audio@1.0-service` while its rc starts
  `/vendor/bin/hw/vendor.qti.media.c2audio@1.0-service`, so
  `vendor-qti-media-c2audio-hal-1-0` is not running. A vendor Soong packaging
  fix adds `relative_install_path: "hw"` for that prebuilt; `m vendorimage`
  succeeds, the built binary lands under `/vendor/bin/hw`, the old `/vendor/bin`
  path is absent, the binary hash matches the proprietary source, and
  `tools/tb321fu/check_boot_chain.py --checks all` passed. No flash was done
  because the vendor tree contains unrelated dirty/untracked work, so the
  running slot-A image still has the old c2audio path and QTI audio Codec2 is
  not runtime-positive. See
  `device/lenovo/TB321FU/documents/20260710_m8.68_media_audio_collector_c2audio_path.md`.
- M8.69 continues the external-accessory lane with a read-only USB HAL
  packaging static review, without physical USB attach, role switch, ADB TCP,
  root, build, flash, reboot, or vendor blob changes. Current `device.mk`
  explicitly packages source-built QCOM USB HAL modules and init scripts from
  `vendor/qcom/opensource/usb`; the stock ZUX-matching USB HAL/gadget binaries,
  service rc files, and VINTF fragments exist under
  `vendor/lenovo/TB321FU/proprietary`, but current vendor Soong definitions do
  not define prebuilt modules for them. Output USB HAL hashes therefore differ
  from stock/proprietary, while direct `NEEDED` libraries match. The source-vs-
  stock differences are real: host HAL strings differ around host restart,
  analog audio, USB PD, UDC, autosuspend, and controller handling; gadget and
  `init.qcom.usb.rc/sh` differences are larger and mostly composition/ReadyFor/
  UVC/AOA/VID/PID/QVR-related. Current output and vendor proprietary tree are
  also missing stock `usb_compositions.conf`, USB audio policy, and QVR USB/HID
  list files. This makes stock USB HAL prebuilt packaging a well-defined future
  build-only branch, but still not proven as the direct fix for the M8.35
  generic HID mouse no-enumeration symptom. A follow-up M8.35 layer read found
  that the initial 11:41 host-role window had no host-restart, DWC3 host, xHCI,
  root-hub, downstream VID/PID, HID, or VBUS kernel evidence, while the later
  11:48-11:49 replug window showed only transient xHCI/root-hub registration
  and immediate removal, with no downstream mouse enumeration. This makes the
  next physical capture target DWC3/xHCI lifetime, VBUS/source power, root hubs,
  downstream VID/PID, hidraw, and InputReader together. Claude read-only review
  agreed that host HAL prebuilt packaging is plausible but premature while
  physical validation is paused; if attempted later, scope it to host HAL plus
  reviewed rc alignment on a clean isolated vendor image. No dirty vendor image
  should be flashed for this evidence. See
  `device/lenovo/TB321FU/documents/20260710_m8.69_usb_hal_packaging_static_review.md`.
- M8.70 closes the first-pass USB/eUSB2/SSUSB/repeater module static review
  without physical USB attach, role switch, ADB TCP, root, build, flash, reboot,
  vendor blob edit, partition, AVB, `fstab.qcom`, userdata, metadata, long test,
  slot, or slot-B Recovery change. Reviewed host/accessory path modules in
  device prebuilt and current output match each other and stock
  ZUI 16.1.11.187 by size, SHA-256, `modinfo` name, `depends`, and `vermagic`
  for the selected module set: `dwc3-msm`, `phy-msm-snps-eusb2`,
  `phy-msm-ssusb-qmp`, `ucsi_glink`, `repeater`, both eUSB2 repeater modules,
  `redriver`, `ps5169`, both FSA4480 modules, `altmode-glink`,
  USB function modules, and `snd-usb-audio-qmi`. They intentionally differ
  from older ZUX/ROW hashes, so this is a baseline-version difference rather
  than a missing-package finding. The focused `modules.load` order matches the
  ZUI selected baseline, and current runtime already has the lower-layer
  modules loaded in `/proc/modules`. The current no-accessory state still has
  empty `/sys/bus/usb/devices`, port0 ADB peripheral, port1 disconnected, and
  non-root `dmesg` permission denied. Therefore a broad USB module swap is not
  the next default branch; remaining M8.35 classes stay host-mode lifetime,
  VBUS/source power, HAL role orchestration, adapter timing, and possibly
  DT/controller state. See
  `device/lenovo/TB321FU/documents/20260710_m8.70_usb_module_static_review.md`.
- Latest Wi-Fi regression note: the user reported Wi-Fi not working on
  2026-07-10 JST. Runtime triage found Wi-Fi disabled with
  `wlan.driver.status=unloaded` after an earlier boot/start
  `CMD_STA_START_FAILURE`, not a persistent missing-interface state. A single
  normal `svc wifi enable` restored Wi-Fi: `wlan.driver.status=ok`,
  `wifi.active.interface=wlan0`, connection to `wirelesscable_24`, validated
  default network, and successful ping to `8.8.8.8` and `google.com`. A
  follow-up normal slot-A reboot did not reproduce the failure: Wi-Fi
  auto-started, connected, validated, and passed the same ping checks before
  any manual post-reboot enable. A later read-only current-state capture also
  did not reproduce it: without another Wi-Fi enable/disable or reboot,
  `wlan.driver.status=ok`, `wifi.active.interface=wlan0`,
  `cmd wifi status` reported `wlan0` connected to `wirelesscable_24` with
  `192.168.200.205`, ConnectivityService kept Wi-Fi `VALIDATED`, and pings to
  `8.8.8.8` and `google.com` again had `0%` packet loss. Treat the issue as a
  transient disabled/start-failure until a fresh `CMD_STA_START_FAILURE`
  reproduction appears. After a later user report that Wi-Fi was again not
  working, a 2026-07-10 05:03 JST scoped read-only capture still did not
  reproduce the failure: Wi-Fi was already enabled, connected, validated, and
  externally routable, with no fresh HAL/wificond/supplicant crash or setup
  failure counters. A later 10-minute explicit screen-off/resume pass resumed
  with Wi-Fi still enabled/validated/routable, and a 05:32-05:37 JST
  read-only Wi-Fi watch took ten samples with no enable/disable or reboot; all
  samples kept `wlan.driver.status=ok`, `wifi.active.interface=wlan0`,
  `wirelesscable_24`, `VALIDATED`, and `0%` ping loss to both `8.8.8.8` and
  `google.com`. A later 20-minute power/Wi-Fi/sensor watch also did not
  reproduce Wi-Fi failure: Wi-Fi stayed `ok` on `wlan0` through the samples and
  post-wake pings to `8.8.8.8` and `google.com` again had `0%` loss. A
  subsequent no-touch 20-minute USB-attached explicit sleep watch stayed asleep
  for the full window, kept Wi-Fi `ok` on `wlan0`, and again resumed with
  validated connectivity plus `0%` ping loss to both targets. M8.24 later
  reproduced a narrower reboot/flash boundary: after two `vendor_a`
  flash/reboot cycles, Android booted with `settings_wifi_on=1` but
  `cmd wifi status` reported `Wifi is disabled`; a scoped `svc wifi enable`
  quickly reconnected to `wirelesscable_24`. M8.25 reproduced that boundary
  under a controlled normal slot-A reboot and narrowed it to
  `CMD_STA_START_FAILURE` leaving SettingsStore at `WifiState 1` while
  WifiController fell to `DisabledState`. A TB321FU-local one-shot vendor boot
  guard now runs after `sys.boot_completed=1`, waits for the boot window to
  settle, and invokes `svc wifi enable` only when `wifi_on=1` and Android still
  reports `Wifi is disabled`. After a valid userspace-fastbootd `vendor_a`
  flash, the guard recovered Wi-Fi on attempt 1, exited, connected to
  `wirelesscable_24`, and passed pings to `8.8.8.8` and `google.com` with
  `0%` loss. Treat the immediate Wi-Fi boot auto-enable hardening as
  positive, but not as a lower-layer root-cause fix. M8.26 validated the first
  negative case: after `svc wifi disable`, a normal reboot preserved
  `wifi_on=0` / `WifiState 0`, the guard logged `skip attempt=1 wifi_on=0`,
  Wi-Fi stayed disabled, and a final `svc wifi enable` restored connection and
  pings. M8.27 then ran three normal slot-A reboot cycles with no build or
  flash. All three returned to boot-complete Android with system_server start
  count 1, guard stopped, Wi-Fi connected to `wirelesscable_24`, and pings to
  `8.8.8.8` and `google.com` at `0%` loss. Cycle 1 hit the guard `ok` path;
  cycles 2 and 3 reproduced the `CMD_STA_START_FAILURE` / `WifiState 1`
  boundary and recovered on guard attempt 1. M8.28 validated the airplane-mode
  negative case: airplane mode set `wifi_on=3`, disabled Wi-Fi and Bluetooth,
  survived a normal reboot, and the guard logged
  `skip attempt=1 wifi_on=3` without re-enabling Wi-Fi. Disabling airplane mode
  restored Wi-Fi and Bluetooth through normal framework paths, with final pings
  at `0%` loss. A later longer Wi-Fi/Bluetooth/Hall reboot soak exposed a
  separate A/B boot-successful regression: cycle 2 landed in bootloader
  fastboot with slot A retry-exhausted (`slot-successful:a: no`,
  `slot-retry-count:a: 0`, `slot-unbootable:a: yes`). M8.30 packages the
  normal Android QTI boot HAL, `update_verifier`, and `bootctl`, then flashes
  only active-slot `system_a` and `vendor_a`. Post-fix root `bootctl` reports
  slot 0 current/successful/bootable, final bootloader fastboot reports
  `slot-successful:a: yes` and `slot-unbootable:a: no` after two normal
  reboots, and final runtime keeps Wi-Fi connected/routable, Bluetooth ON,
  Hall bridge running, and Google Photos installed. Treat the retry-exhaustion
  failure as closed for the current slot-A lane; longer dirty boot and broader
  flash/reboot soak remain open.
- Latest speaker/AWINIC note: residual speaker output is human-audible but
  stereo quality is not closed. The `0x34` AWINIC side repeatedly fails I2C
  reads and returns all-zero registers, while the `0x37` side responds with
  chip register `0x00=0x2308`. After a normal reboot the pair appeared as
  `5-0034` / `5-0037`; preserved kernel logcat shows `5-0034` reached
  `aw882xx_device_init: init done` before later I2C failures. `gpioinfo` shows
  GPIO120 and GPIO128 are both AWINIC-owned `"aw882xx_rst"` outputs, but GPIO120
  for `0x34` stays low while GPIO128 for `0x37` stays high. Follow-up
  read-only module control-flow evidence found reset GPIO writes only in
  probe-time `aw882xx_hw_reset`, not in normal start/stop/shutdown paths. The
  latest normal slot-A reboot captured early AWINIC logs: `5-0034` reaches
  soft reset and `device_init: init done`, then the first captured I2C `-107`
  appears about 4.6 seconds later during userspace/control reads; post-boot
  GPIO120 is still low, GPIO128 is high, `5-0034` registers are all zero, and
  `5-0037` remains valid. Static/live correlation shows `5-0034` and `5-0037`
  use different `one_rst_flag` indexes and no other live I2C node exposes
  `one_rst_flag=1`, so ordinary one_rst sharing does not explain only GPIO120
  being low. A follow-up current/stock DTBO and init static pass found matching
  AWINIC smartpa node tables, found exact GPIO120 use only on the live-pair
  `aw882xx_smartpa@34` reset GPIO, and found no named `gpio120` pinctrl node,
  alternate static GPIO120 owner, or init/sysfs GPIO120 writer. The remaining
  comparison that avoids direct GPIO/I2C writes is stock GPIO120/GPIO128 state
  capture before any explicit GPIO toggle, raw I2C write, reset
  instrumentation, or vendor module lane. A read-only search across existing
  stock/ZUX-related artifacts did not find a usable stock `gpioinfo` or
  `/sys/kernel/debug/gpio` snapshot for the AWINIC reset lines, so this
  comparison still requires a fresh stock runtime capture.
- A post-M8.30 read-only current check, performed while preserving the Google
  Photos permission dialog, confirmed the speaker boundary has not moved:
  `5-0034` and `5-0037` still bind to `aw882xx_smartpa` with the same
  `one_rst_flag`/`reset-gpio` mapping, GPIO120 is still `out low`, GPIO128 is
  still `out high`, `gpioinfo` still shows both lines owned by
  `"aw882xx_rst"`, and logcat still shows repeated `5-0034` I2C `-107` while
  `5-0037` reports voltage offset `6`. No GPIO/I2C writes, playback, reboot,
  flash, or image change was made; debugfs was mounted read-only for the
  diagnostic and unmounted afterward.
- A follow-up static `aw882xx_cali` comparison classified the prior
  `get_spkr_st` segfault without touching the device: current, ZUX
  1.5.10.106, ZUI 16.1.11.187, and ROW ZUI 16.1.10.147 binaries are
  byte-identical with SHA256
  `43d36efe45664ba3601f6c035749746552fce54e899a5c6f995083dfadb58c9c`,
  size `49432`, and BuildID `104f5b9f53a30d17aba5172476a70c21`. The tool's
  usage strings require `[dev_name] cmd`; historical single/unsupported
  invocations crash in `aw_ar_cali_exe_get_cmd_type`, while correctly shaped
  per-device `get_spkr_st` calls fail with Awinic status/DSP errors rather
  than segfaulting. Treat the old crash as stock-identical argument-parser
  fragility, not Lineage binary drift, and do not use `aw882xx_cali` output as
  positive speaker validation while the `0x34`/GPIO120-low boundary remains.
- A static reset-source narrowing pass also avoided the device: the reviewed
  AWINIC probe path requests reset GPIOs as `GPIOF_OUT_INIT_LOW`, then
  `aw882xx_hw_reset()` drives low then high before chip-id read and device init.
  With `5-0034` already known to reach `aw882xx_device_init: init done`,
  post-boot `GPIO120 out low` is not explained by the normal reset helper, the
  active current/stock DT node table, or a `aw882xx_cali` binary mismatch. The
  remaining low-risk comparison is still stock runtime GPIO120/GPIO128
  gpioinfo/debugfs and early AWINIC logs before any manual GPIO/I2C
  manipulation.
- A post-M8.30 static/read-only stereo route refresh kept the Google Photos
  permission dialog foreground and confirmed the active `pineapple` audio
  policy and mixer files are byte-identical to stock ZUX. AudioPolicy still
  exposes `Speaker`, `primary output`, and `deep_buffer` as stereo. The active
  mixer file maps `left-speaker` to `aw_dev_0_switch` and `right-speaker` to
  `aw_dev_1_switch`, matching stock. The mono-like physical report is therefore
  not explained by current-vs-stock active audio XML drift or framework speaker
  channel-mask collapse; it remains aligned with the failed `aw_dev_0` /
  channel-0 / `0x34` side.
- Bluetooth headset routing is system-positive and human-audible: WH-1000XM6
  reaches active A2DP/HFP, AudioPolicy selects
  `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP` for media, A2DP offload is enabled from the
  ZUX stock vendor shape, and the user physically confirmed headset sound.
  Bluetooth OFF/ON reconnect, a 30-second screen-off route-retention check, and
  a normal full reboot reconnect are also system-positive.
- Advanced Bluetooth codec support is only partially closed: LDAC has been
  selected with WH-1000XM6 and A2DP offload, while longer codec-quality,
  reconnect-persistence, codec-switch, UI/developer-option, AAC, aptX, and
  aptX HD validation remains open. M8.60 confirms the current disconnected
  state still advertises LDAC/AAC/aptX/aptX HD, but it is not active playback
  evidence.
- Dolby Atmos / DAX / Dolby Vision / Dolby media C2 are now explicitly tracked
  as a feature-parity ToDo. Current runtime evidence has no Dolby package,
  on-device service wiring, Dolby C2 library, or Dolby MediaCodec entry; stock
  ZUX has the relevant Dolby services/config/libraries.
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
- A read-only M8.39 inventory shows the current MediaCodecList exposes QTI
  hardware AV1/AVC/HEVC/VP9 decode variants and HEIC/AVC/HEVC encode variants,
  plus AOSP software codecs. It does not yet prove representative playback for
  every advertised class, and QTI audio Codec2 is not advertised in the current
  runtime.
- Play-installed YouTube playback is also system-positive on the same image:
  YouTube renders the Big Buck Bunny stream, uses `c2.qti.avc.decoder`, and
  reports speaker output with zero AudioTrack underruns.
- Play-installed VLC local playback is system-positive for the short first
  app-media gate on the same QTI Codec2 image: VLC renders the local MP4,
  ResourceManager reports `c2.qti.avc.decoder` with `VideoDec[ HW: 1 ]`, and a
  non-muted speaker pass reports `PCM_16_BIT` / 48000 Hz / `DEEP_BUFFER` /
  `devices:SPEAKER` with `xruns:0`. A later 5-minute explicit screen-off VLC
  video probe was negative for continuous playback: VLC stopped/abandoned audio
  focus immediately after sleep, kept its process alive while Android stayed
  asleep, then returned to a paused UI at the same 0:15 position after wake.
  Treat this as an app-policy/retention boundary, not a platform codec crash.
  A later screen-on VLC full-file pass is positive for QTI AVC decode/render:
  it ran the local MP4 to the file end with `c2.qti.avc.decoder`,
  `playback-duration-sec=149`, visible frame screenshots at 10/60 seconds, and
  stable system/Wi-Fi state. It is still partial for audio quality because the
  preserved speaker volume was 0 and file-end teardown reported
  `underrun=1` / `xruns:1`. A later audio-focused VLC pass is positive for the
  bounded 5-minute screen-off background-audio gate over BT A2DP: WH-1000XM6
  was connected/active, AudioPolicy selected `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP`,
  VLC's MediaSession stayed `PLAYING`, AudioFlinger kept one active VLC track
  on A2DP, Android stayed asleep, system_server stayed at start count 1, and
  Wi-Fi stayed `ok` on `wlan0`. That run intentionally used silent audio, so it
  does not add a new physical audibility claim. Longer app-media playback,
  non-silent acoustic quality, and broader app/codec/device coverage remain
  open.
- Sensor/folio recovery is system-positive after the M8.14 early-ADSP branch:
  ADSP reaches `running` before SensorService starts, SensorService exposes
  42 hardware sensors including both ROHM `bu52053nvx` Hall sensors, and
  `tb321fu_hall_lid_bridge` subscribes to the Hall wakeup sensor without a
  crash loop. A follow-up 10-minute explicit screen-off/resume pass kept
  system_server at start count 1, held `tb321fu_hall_lid_bridge` running,
  resumed with SensorService still exposing 42 sensors, and preserved the Hall
  wakeup connection. A later 20-minute USB-attached power/Wi-Fi/sensor watch is
  partial rather than complete-positive: the tablet stayed asleep at the
  5-minute and 10-minute samples, then woke at 06:10:56 JST from
  `WAKE_REASON_POWER_BUTTON` / `android.policy:POWER`. The user later confirmed
  this was a human power-button press to look at the screen. System_server,
  Wi-Fi, SensorService, Hall bridge, battery, and thermal state stayed healthy,
  but that run did not close uninterrupted 20-minute screen-off retention. A
  follow-up no-touch 20-minute USB-attached explicit sleep watch did close that
  bounded gap: every one-minute sample through minute 20 stayed
  `mWakefulness=Asleep`, system_server start count stayed `1`, Hall bridge and
  Wi-Fi stayed running, post-wake SensorService still exposed 42 hardware
  sensors, and post-wake Wi-Fi/ping checks remained positive. A later
  post-M8.28 read-only health check confirmed there was no folio/Hall regression
  from the Google Photos and Wi-Fi guard/airplane work: the native bridge was
  still `running` as `u:r:tb321fu_hall_lid_bridge:s0`, SensorService still
  exposed 42 sensors with the Hall wakeup connection owned by bridge PID 3146,
  and `getevent -lp` still exposed `TB321FU Folio Lid` with `SW_LID`.
  Unplugged, overnight, battery-drain, and physical folio validation remain
  open.
- Latest Bluetooth route regression note: after a framework boot-audio guard
  left AudioService in device-restore wait, connected A2DP devices were
  remembered but not published to AudioPolicy and media stayed on speaker. A
  TB321FU-only `AudioService.onAudioServerDied()` retry fix was pushed to the
  running slot-A system overlay and built into `system.img`. The follow-up boot
  reached `sys.boot_completed=1` with `sys.system_server.start_count=1`, and
  AudioService now runs `AudioDeviceInventory.onRestoreDevices` and clears
  `setWaitingForDeviceRestore false`. WH-1000XM6 initially remained bonded but
  disconnected after that reboot, then later became available again without a
  new image flash. The M8.23 VLC audio run confirms the repaired lane can reach
  A2DP connected/active again, publish WH-1000XM6 to AudioPolicy, select
  `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP` for media, and retain a VLC audio track on
  BT A2DP through a 5-minute explicit screen-off window. M8.34 then confirms
  the same route remains healthy after the post-USB-feature image and a fresh
  user headset connection: VLC reaches `PLAYING`, Bluetooth records A2DP stream
  started/offloaded, and AudioFlinger shows an active VLC track on
  `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP`. Longer A2DP playback, AVRCP buttons, HFP
  microphone quality, broader codec/device coverage, and physical audibility
  for these silent runs remain open.

## Current Google Play Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/play_install_dirs_guard_20260709_1907
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/google_photos_play_visibility_20260710_072419
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/google_photos_permission_pending_20260710_1026
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/health_watch_photos_permission_pending_20260710_1030
```

Milestone documents:

```text
device/lenovo/TB321FU/documents/20260709_m8.11_play_store_install_dirs.md
device/lenovo/TB321FU/documents/20260710_m8.24_google_photos_play_store_support.md
```

M8.11 validated the Play app-install directory repair after flashing `vendor_a`
only to slot A through fastbootd:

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

M8.24 validates Google Photos Play Store support on the current slot-A lane:

- Initial Google Photos listing showed
  `This app is available only for your other devices`, and
  `com.google.android.apps.photos` was not installed.
- A TB321FU non-Telecom core feature XML is now copied into
  `/vendor/etc/permissions/`; it declares runtime-backed tablet/core features
  while still omitting `android.software.telecom`,
  `android.hardware.location.gps`, telephony, and low-latency audio.
- The final `pm list features` includes location/network location, microphone,
  accelerometer, compass, gyroscope, light, proximity, and expected tablet
  software features.
- `check_boot_chain.py --checks all` passed before flashing the final
  `vendor_a`.
- After GMS check-in refresh and Play Store restart, the Google Photos listing
  changed to an `Install` button for the tablet.
- Play Store installed Google Photos:
  `versionName=7.82.0.937646388`,
  `versionCode=51926932`,
  `installerPackageName=com.android.vending`.
- Explicit launch reached Google Photos first-run UI and the Android
  photos/videos permission dialog. Automation stopped there because permission
  scope is a user privacy choice.
- A follow-up preflight after M8.30 preserved that boundary: Google Photos
  still resolves to `.home.HomeActivity`, remains installed from Play Store,
  and the foreground window is still Android PermissionController's
  `GrantPermissionsActivity`. `READ_MEDIA_IMAGES`,
  `READ_MEDIA_VIDEO`, `READ_MEDIA_VISUAL_USER_SELECTED`, and
  `ACCESS_MEDIA_LOCATION` are still ungranted. Wi-Fi is connected and routable,
  so the next Photos gate is strictly the user permission choice, not network
  availability.
- While waiting for that user choice, a no-touch 5-minute health watch kept the
  permission dialog foreground, slot-A Android boot-complete, system_server
  start count `1`, Wi-Fi enabled and connected to `wirelesscable_24`,
  Bluetooth Manager ON, `tb321fu_hall_lid_bridge=running`, SensorService at
  42 hardware sensors, and ThermalService status `0`. Start and end pings to
  both `8.8.8.8` and `google.com` had `0%` loss. This is a short stability
  checkpoint only; it does not replace the user permission-dependent Photos
  workflow validation.
- M8.32 validates the basic post-permission Photos workflow after the
  user-selected permission state was present. PermissionController was no
  longer foreground and Launcher was focused before validation; Codex did not
  send a tap or permission choice. `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`,
  `READ_MEDIA_VISUAL_USER_SELECTED`, and `ACCESS_MEDIA_LOCATION` were
  user-set/granted, and AppOps showed those operations as `allow`. Launching
  `com.google.android.apps.photos/.home.HomeActivity` succeeded with
  `Status: ok` / `LaunchState: HOT`; Photos stayed focused through four
  15-second samples and final capture, Photos and its media metadata process
  remained alive, MediaStore exposed existing image/video rows by ID only,
  system_server stayed at start count `1`, Wi-Fi stayed connected/routable,
  and Photos-focused logcat had no fatal exception, ANR, or process death.
  Evidence and document:

  ```text
  /home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/google_photos_post_permission_basic_20260710_111013
  device/lenovo/TB321FU/documents/20260710_m8.32_google_photos_post_permission_basic.md
  ```
- M8.63 refreshes the same Google Photos baseline after the user handled the
  post-launch question screen. Codex did not tap, choose account/sync options,
  change permissions, take screenshots, or dump UI hierarchy. Photos still
  resolves to `.home.HomeActivity`, remains installed from Play, keeps
  `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`,
  `READ_MEDIA_VISUAL_USER_SELECTED`, and `ACCESS_MEDIA_LOCATION` appops
  allowed, and an explicit `am start -W` returned `Status: ok`. After 60
  seconds, `topResumedActivity`, `ResumedActivity`, and `mCurrentFocus` still
  pointed at Photos HomeActivity, the Photos process remained alive, the
  strict crash/ANR/process-death filter was empty, Wi-Fi pings had `0%` loss,
  and ADB TCP remained disabled. Evidence and document:

  ```text
  /home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/photos_post_human_prompt_current_20260710_181804
  device/lenovo/TB321FU/documents/20260710_m8.63_google_photos_post_human_prompt_current.md
  ```
- M8.64 adds a bounded 60-minute screen-off watch from Photos foreground after
  M8.63. Codex did not run a >60-minute test and did not automate account or
  permission choices. The system-side lane is positive: every sample kept
  Android asleep, system_server count 1, Wi-Fi connected/ping-positive,
  Bluetooth ON/zero crashes, Hall bridge running, and USB-powered battery
  charging from 93 to 98; wake returned Photos HomeActivity to foreground and
  post-wake pings stayed `0%` loss. The Photos app-process lane is only
  partial: pid 4278 died at 19:00:08 JST and Photos was restarted as top
  activity with pid 10884; there was no `FATAL EXCEPTION`, `am_crash`,
  `am_anr`, Photos ANR, or force-finish evidence. Evidence and document:

  ```text
  /home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/photos_power_wifi_bt_hall_60min_after_m863_20260710_182317
  device/lenovo/TB321FU/documents/20260710_m8.64_photos_power_wifi_bt_hall_60min.md
  ```

Open in this lane:

- Google Photos backup/sync completion, account-dependent behavior,
  notification/camera permissions, manual browsing gestures, and long-duration
  background sync remain open. Do not automate user/account choices. Do not
  run >60-minute/overnight Photos or power tests until the user asks for them.
- Google Photos process-retention across screen-off remains open after M8.64
  because the process died/restarted once during the 60-minute watch, even
  though foreground recovery after wake was positive.
- Clean-data proof for the app install directory default.
- Longer Wi-Fi guard soak and negative-case validation for dirty boot and
  repeated flash/reboot cycles.
- Longer and broader Play-installed app media validation, including
  suspend/resume, Bluetooth routing, and additional file/codec coverage if
  required.

## Current Wi-Fi Boot Guard Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/wifi_boot_autoenable_20260710_080450
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/wifi_guard_user_off_negative_20260710_084126
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/wifi_guard_reboot_soak_20260710_085237
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/wifi_guard_airplane_negative_20260710_090537
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/wifi_boot_wificond_race_readonly_20260710_164256
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/wifi_earlyprep_normal_reboot_20260710_1709
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/wifi_earlyprep_reboot_soak_20260710_1711
```

Milestone document:

```text
device/lenovo/TB321FU/documents/20260710_m8.25_wifi_boot_enable_guard.md
device/lenovo/TB321FU/documents/20260710_m8.26_wifi_guard_user_off_negative.md
device/lenovo/TB321FU/documents/20260710_m8.27_wifi_guard_reboot_soak.md
device/lenovo/TB321FU/documents/20260710_m8.28_wifi_guard_airplane_negative.md
device/lenovo/TB321FU/documents/20260710_m8.55_wifi_wificond_earlyprep.md
device/lenovo/TB321FU/documents/20260710_m8.56_wifi_earlyprep_normal_reboot.md
device/lenovo/TB321FU/documents/20260710_m8.57_wifi_earlyprep_reboot_soak.md
```

M8.25 validated a TB321FU-local one-shot boot guard for the post-reboot
Wi-Fi-disabled boundary exposed during the Google Photos `vendor_a`
flash/reboot work:

- Before the fix, a controlled normal slot-A reboot reached
  `sys.boot_completed=1` with `settings_wifi_on=1` but `cmd wifi status`
  reported `Wifi is disabled`.
- `dumpsys wifi` showed `SettingsStore: WifiState 1`,
  `Current wifi mode: DisabledState`, and
  `what=CMD_STA_START_FAILURE` from the boot-time Settings Wi-Fi start.
- A normal `svc wifi enable` recovered Wi-Fi and reconnected to
  `wirelesscable_24`, proving the lower interface path was recoverable.
- The persistent fix adds `tb321fu_wifi_boot_enable_guard.sh` under
  `/vendor/bin` and starts it from `tb321fu_wifi_init.rc` after
  `sys.boot_completed=1`.
- After the valid userspace-fastbootd `vendor_a` flash, the guard recovered on
  attempt 1, exited, and final state was Wi-Fi enabled/connected with `0%`
  ping loss to both `8.8.8.8` and `google.com`.
- M8.26 validated the user-off negative case: after `svc wifi disable`,
  `wifi_on=0` persisted across a normal reboot, the guard logged
  `skip attempt=1 wifi_on=0`, Wi-Fi remained disabled, and final manual
  restoration reconnected to `wirelesscable_24` with `0%` ping loss to both
  targets.
- M8.27 validated a short three-cycle normal reboot soak. Cycle 1 logged guard
  `ok attempt=1`; cycles 2 and 3 reproduced the start race and logged
  `recovered attempt=1`. All three ended boot-complete with system_server start
  count 1, guard stopped, Wi-Fi connected, and `0%` ping loss to both targets.
- M8.28 validated airplane-mode behavior: `cmd connectivity airplane-mode
  enable` changed `wifi_on` to `3`, disabled Wi-Fi and Bluetooth, survived a
  normal reboot, and the guard skipped without overriding airplane mode.
  `cmd connectivity airplane-mode disable` restored Wi-Fi and Bluetooth without
  manual `svc` fallback.
- The branch flashed only active-slot `vendor_a`; slot-B Recovery, userdata,
  metadata, AVB, `fstab.qcom`, boot-chain images, slot layout, preserved stock
  images, and vendor blobs were not changed. The M8.26-M8.28 runtime
  validations made no source, build, or flash change.
- M8.55 then fixed the lower-layer boot ordering cause for the repeated
  `recovered attempt=1` path: `wificond` and TB321FU Wi-Fi data prep now run
  at `post-fs-data` before the framework first starts Wi-Fi. After rebuilding
  and flashing only active-slot `vendor_a`, `dumpsys wifi` recorded no
  `CMD_STA_START_FAILURE`, all HAL/wificond/supplicant setup-interface failure
  counters stayed 0, the first Settings-requested start connected, and the
  guard logged `ok attempt=1 status=Wifi is enabled`. The guard remains as a
  fail-safe rather than being removed immediately.
- M8.56 validated one normal Android reboot on the M8.55 image. Boot returned
  in about 79 seconds, Wi-Fi connected and validated, `dumpsys wifi` again had
  no `CMD_STA_START_FAILURE`, all setup-interface failure counters stayed 0,
  and the guard again logged `ok attempt=1` rather than recovery.
- M8.57 added two more normal reboot cycles. Both repeated the M8.56 result,
  giving three consecutive normal reboot validations on the early-prep image
  with no guard recovery and no Wi-Fi setup-interface failures.

Open in this lane:

- Longer high-cycle/overnight reboot and flash-including soak on the
  early-prep image.
- Negative validation for dirty boot.
- New lower-layer root-cause work only if the guard again performs real
  recovery or fresh logs prove a different HAL/framework fault.

## Current A/B Boot Successful Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/wifi_bt_hall_reboot_soak_20260710_092516
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m8.30_ab_boot_successful_fix_20260710_100000
```

Milestone document:

```text
device/lenovo/TB321FU/documents/20260710_m8.30_ab_boot_successful_path.md
```

M8.30 is positive for the current slot-A A/B boot-successful path:

- The longer Wi-Fi/Bluetooth/Hall reboot soak exposed a separate slot-health
  failure: Android had been booting without slot A marked successful, and the
  next reboot stayed in bootloader fastboot with `slot-successful:a: no`,
  `slot-retry-count:a: 0`, and `slot-unbootable:a: yes`.
- The slot was recovered with scoped `fastboot -s HA2C5K1V --set-active=a`.
- Normal Android now packages `android.hardware.boot-service.qti`,
  `update_verifier`, and `bootctl`.
- `vendorimage systemimage` built successfully, image contents were checked,
  and `check_boot_chain.py --checks all` passed before flash.
- Only active-slot `system_a` and `vendor_a` were flashed through userspace
  fastbootd.
- Post-fix root `bootctl` reports slot 0 current/successful/bootable.
- Final bootloader fastboot after two normal reboots reports
  `slot-successful:a: yes`, `slot-retry-count:a: 5`, and
  `slot-unbootable:a: no`.
- Final runtime remains boot-complete with Wi-Fi connected/routable, Bluetooth
  ON, Hall bridge running, and Google Photos installed.

Do not deliberately clear the slot successful bit or mutate slot metadata for a
forced unmarked-slot simulation without explicit approval.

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

- BT A2DP media route validation on this image after WH-1000XM6 reconnects.
- Long playback/suspend/resume and thermal stability checks.

## Current VLC App Playback Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/vlc_qti_codec2_playback_20260710_051051
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/vlc_screenon_fullfile_20260710_20260710_062450
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bt_a2dp_vlc_audio_screenoff_retention_20260710_070623
```

Milestone document:

```text
device/lenovo/TB321FU/documents/20260710_m8.17_vlc_qti_codec2_playback.md
device/lenovo/TB321FU/documents/20260710_m8.21_vlc_screenon_fullfile_playback.md
device/lenovo/TB321FU/documents/20260710_m8.23_bt_a2dp_vlc_audio_screenoff_retention.md
```

Validated without building or flashing a new image:

- VLC `org.videolan.vlc` is Play-installed with
  `installerPackageName=com.android.vending`, version `3.7.1`.
- The local MP4 `/sdcard/Movies/BEATMANIAIIDX-20260414-2145.mp4` launched
  through `org.videolan.vlc/.gui.video.VideoPlayerActivity`.
- Screencaps show VLC rendering the MP4 content.
- ResourceManager recorded `c2.qti.avc.decoder` and
  `Current Codec Usage: { VideoDec[ HW: 1 ] }` for VLC at 1920x1080.
- VLC created a MUSIC AudioTrack at 48000 Hz, stereo `PCM_16_BIT`,
  `DEEP_BUFFER`, routed to `AUDIO_DEVICE_OUT_SPEAKER`.
- The first pass inherited MUSIC speaker volume 0, so a second pass briefly
  set MUSIC speaker volume to 5, captured non-muted speaker metrics, and
  restored the original volume 0.
- The non-muted pass reported `devices:SPEAKER`, `device_volume:0.022422`,
  and `xruns:0`.
- A screen-on full-file VLC pass later ran the same local MP4 to the file end
  with visible frames at 10 and 60 seconds, `c2.qti.avc.decoder`,
  `playback-duration-sec=149`, and stable system/Wi-Fi state. It is partial for
  audio quality because the preserved speaker volume stayed 0 and file-end
  teardown reported `underrun=1` / `xruns:1`.
- An audio-focused VLC pass later played a generated silent 7-minute AAC/M4A
  file over WH-1000XM6. During a 5-minute explicit screen-off window,
  AudioPolicy selected `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP`, AudioFlinger kept one
  active VLC track on the A2DP output, VLC MediaSession stayed `PLAYING`,
  Android stayed asleep, system_server start count stayed 1, Wi-Fi stayed
  `ok` on `wlan0`, and post-wake pings returned `0%` packet loss.

Open in this lane:

- Longer/looped playback and broader app/codec coverage.
- Non-silent acoustic quality and physical speaker/headset observation when
  desired.
- Physical acoustic quality and left/right speaker validation remain part of
  the M8.15 speaker/AWINIC lane, not this app-media proof.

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
- Long playback plus screen-off/resume validation.

## Current Power/Folio Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/sensor_folio_early_adsp_vendor_20260710_010515
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/power_folio_diag_20260709_1700
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/power_wifi_sensor_screenoff_20260710_051916
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/power_wifi_sensor_20min_uninterrupted_20260710_063604
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/folio_hall_current_readonly_20260710_091822
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/power_wifi_bt_hall_post_wifi_earlyprep_20260710_1722
```

Milestone document:

```text
device/lenovo/TB321FU/documents/20260710_m8.14_early_adsp_sensors_folio.md
device/lenovo/TB321FU/documents/20260709_m8.7_power_folio_lid_bridge.md
device/lenovo/TB321FU/documents/20260710_m8.18_screenoff_wifi_sensor_resume.md
device/lenovo/TB321FU/documents/20260710_m8.22_power_wifi_sensor_20min_uninterrupted.md
device/lenovo/TB321FU/documents/20260710_m8.29_folio_hall_current_health.md
device/lenovo/TB321FU/documents/20260710_m8.59_post_wifi_earlyprep_power_watch.md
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
- A 10-minute USB-attached explicit screen-off/resume pass preserved
  system_server, Wi-Fi, SensorService, and the Hall bridge, then resumed with
  validated Wi-Fi and `0%` ping loss.
- A later no-touch 20-minute USB-attached explicit sleep pass stayed asleep for
  every one-minute sample through minute 20, then resumed with system_server
  start count `1`, `tb321fu_hall_lid_bridge=running`, Wi-Fi `ok` on `wlan0`,
  SensorService still exposing 42 hardware sensors, battery level `81`,
  temperature 28.5 C, and Thermal Status `0`.
- A post-M8.28 current read-only health check found the bridge still running as
  PID `3146` in `u:r:tb321fu_hall_lid_bridge:s0`, SensorService still exposing
  the ROHM Hall wakeup/non-wakeup sensors, active Hall wakeup connection
  `0x000003fe` owned by PID `3146`, and `getevent -lp` still exposing
  `TB321FU Folio Lid` with `SW_LID`. This check made no source, build, flash,
  or partition change.
- M8.59 adds a post-M8.55 Wi-Fi early-prep regression watch: 20 minutes
  USB-powered/ADB-attached explicit screen-off, all samples asleep with ADB,
  Wi-Fi, Bluetooth, Hall bridge, and `SW_LID` exposure preserved, then a clean
  wake with Wi-Fi pings at `0%` loss. This is still USB-powered and
  ADB-attached, not unplugged/overnight validation.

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
- Unplugged suspend, overnight idle, and battery-drain validation remain open;
  the current 20-minute proof is USB-attached.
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

BT A2DP VLC audio screen-off artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bt_a2dp_vlc_audio_screenoff_retention_20260710_070623
```

Post-M8.59 Bluetooth/A2DP current boundary artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/bluetooth_a2dp_current_after_m859_20260710_1748
```

Milestone document:

```text
device/lenovo/TB321FU/documents/20260709_m8.6_bluetooth_hci_ssg.md
device/lenovo/TB321FU/documents/20260709_m8.8_bluetooth_headset_audio_routing.md
device/lenovo/TB321FU/documents/20260709_m8.10_bluetooth_post_gapps_audio_quality.md
device/lenovo/TB321FU/documents/20260710_m8.23_bt_a2dp_vlc_audio_screenoff_retention.md
device/lenovo/TB321FU/documents/20260710_m8.34_bluetooth_headset_post_usb_feature_validation.md
device/lenovo/TB321FU/documents/20260710_m8.51_bluetooth_advanced_audio_current_disconnected.md
device/lenovo/TB321FU/documents/20260710_m8.60_bluetooth_a2dp_current_boundary.md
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
- After the AudioService restore-retry follow-up, WH-1000XM6 was initially
  bonded but disconnected, then later became available again. The M8.23 VLC
  audio run confirmed `A2DP Connected: 1`, WH-1000XM6 active, AudioPolicy
  selecting `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP`, and one active VLC AudioFlinger
  track retained on BT A2DP through a 5-minute explicit screen-off window.
- M8.34 reconfirmed the active route after the post-USB-feature image and a
  user headset connection: A2DP/HFP were active, LDAC/offload remained
  selected, VLC reached `PLAYING`, Bluetooth recorded A2DP stream
  started/offloaded, and AudioFlinger showed an active VLC track on
  `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP`.
- M8.60 is the latest current-state boundary: Bluetooth remains ON with zero
  crashes and advanced A2DP advertisement intact, but WH-1000XM6 is currently
  disconnected (`STATE_DISCONNECTED`, A2DP/HFP connected counts `0`, A2DP
  active device `null`, AVRCP `NotConnected`, HID Host `HIDH_DEV_NO_CONN`, and
  `Offload started handle: 0`). It is not active LDAC playback evidence.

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

- Deeper/longer suspend/resume beyond the 90-second screen-off check, headset
  buttons/AVRCP, headset microphone call/loopback quality, broader codec/device
  coverage, longer A2DP offload playback stability, and the SCO-clear
  disconnect behavior still need follow-up validation. The next active
  LDAC/A2DP proof should wait for a physically connected headset or explicit
  approval to initiate reconnect.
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
  `0x34` (seen as `4-0034` before the latest reboot and `5-0034` after it)
  and `aw882xx_start_pa: start failed`, while sound is audible. Treat this as
  a residual stereo/secondary-amplifier quality issue until left/right output
  and all smartpa devices are validated.
- User observation on 2026-07-10 JST: TB321FU has stereo speakers, but current
  playback sounds mono. Add an explicit stereo-speaker investigation covering
  left/right channel separation, mixer path routing, AWINIC secondary amplifier
  state, ACDB/PAL speaker device selection, and media-policy channel masks.
- A later static/current-history pass classified the old segfault as
  stock-identical vendor-tool argument-parser fragility: the binary requires
  `[dev_name] cmd`, and correctly shaped per-device `get_spkr_st` calls fail
  with Awinic status/DSP collection errors instead of segfaulting. Do not use
  that tool alone as the speaker health gate.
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

1. Preserve the Google Photos PASS baseline: post-permission launch,
   media-access, post-human-prompt explicit launch, short foreground
   stability, account/sync-framework health, 60-minute screen-off system
   retention, and 2026-07-10 JST human-confirmed app operation are positive.
   Notification, camera, backup preference, and cloud-side account behavior are
   user-choice follow-ups and must not be automated; >60-minute/overnight tests
   wait for explicit user timing.
2. Preserve the `audioadsprpcd` vendor-only fix as the current speaker baseline.
3. Preserve the M8.7/M8.29 power/folio bridge as the current system-side
   suspend/lid-switch baseline; M8.29 confirms the bridge, Hall wakeup
   registration, and generated `SW_LID` input survived the later Google Photos
   and Wi-Fi guard work. M8.59 confirms the same lane also survives the M8.55
   Wi-Fi early-prep vendor image through a 20-minute USB-powered/ADB-attached
   screen-off watch.
4. Preserve the M8.8 Bluetooth profile + A2DP offload route as the current
   headset media baseline; M8.23 closes the immediate 5-minute VLC audio over
   BT A2DP screen-off gate, while deeper/longer route retention, AVRCP buttons,
   SCO microphone behavior, and additional codecs or headset models remain.
   M8.60 confirms the current framework/codec advertisement is still healthy,
   but WH-1000XM6 is presently disconnected; the next active LDAC/A2DP proof
   should wait for a connected headset or explicit approval to initiate a
   connection attempt.
5. Preserve the M8.24/M8.32/M8.63/M8.64/M8.93 Google Photos baseline: Play
   Store install and first launch are positive, post-permission basic Photos
   operation is positive, post-human-prompt explicit launch holds Photos
   foreground for 60 seconds, a bounded 60-minute screen-off system watch is
   positive on the current slot-A lane, and the user has confirmed current
   Google Photos behavior as PASS. Reopen Photos only for concrete regression
   reports or explicit user/account/backup/notification/camera validation.
6. Preserve the M8.30 A/B boot-successful baseline: normal Android packages the
   QTI boot HAL, `update_verifier`, and `bootctl`; slot A is successful and not
   unbootable from bootloader fastboot after two normal reboots.
7. Preserve the M8.11 Play Store app-install baseline, then prove the
   `/data/app*` init guard on clean userdata when safe to do so.
8. Explain and correct the M8.137 UCSI/AWINIC reset-descriptor collision.
   AWINIC cold probe drives local GPIO120/global GPIO359 high and reaches
   `0x34` I2C `ret=2`; `ucsi_glink` later drives the same descriptor low from
   `ucsi_callback+0x570`, followed by `0x34` I2C `-107`, while `0x37` remains
   responsive. The matching Kirby source hardcodes global GPIO359 without
   acquiring it or reading a DT property, and the actual DP/DM selector pin is
   unknown. M8.140 closes the exact-r487 unchanged-source host ABI/CFI/PAC/
   stack-protector and depmod control; M8.141 pins the exact running GKI and
   classifies the stock split-BTF mismatch as non-load-blocking under the
   running config. The branch remains no-flash until the clean source pin is
   owned by the active manifest, a TB321FU-owned source-built module override
   preserves the original module and load order, and a reviewed unchanged
   control is packaged with matching active-slot `vendor_boot_a`/`vbmeta_a`
   plus byte-for-byte failback. Prove that unchanged control on the device
   before testing the smallest correction that preserves USB-C behavior. Do
   not broadly disable UCSI, guess a replacement GPIO, write GPIO120 manually,
   move the AWINIC reset DT pin, or modify a vendor module blob without the
   required approval and review.
9. Preserve the M8.55 early `wificond`/Wi-Fi data-prep fix and keep the guard
   as a fail-safe. M8.56/M8.57 add three consecutive normal reboot proofs, and
   M8.61 adds five more normal reboots. M8.61 also records that network checks
   must wait for Wi-Fi settle after `sys.boot_completed=1`: one immediate
   sample was too early, while the bounded settle path was positive. Remaining
   Wi-Fi hardening is dirty boot, longer high-cycle/overnight reboot,
   flash-including soak, and any fresh `CMD_STA_START_FAILURE` recurrence.
10. Keep `aw882xx_cali` out of positive speaker validation until the
    `0x34`/GPIO120-low boundary is fixed or stock runtime behavior is captured:
    the old segfault is classified as stock-identical parser fragility, and
    correctly shaped per-device `get_spkr_st` still fails inside Awinic
    status/DSP collection.
11. Before reopening physical external-accessory validation, establish the
    M8.49/M8.58 transport prerequisite: pin the Wi-Fi address, select a
    deterministic Wi-Fi ADB port/path, prove Wi-Fi ADB while USB ADB is still
    available, and document whether the path survives reboot or requires a
    deterministic USB re-enable recipe. M8.50 proves host-to-tablet IP
    reachability on the current DHCP address; M8.58 narrows the safe method to
    router/DHCP reservation first, Wireless Debugging/TLS as the safer
    longer-lived option when pairing is available, and explicitly approved
    runtime-only raw `adb tcpip <port>` only for short fixed-port proof with
    USB fallback and an immediate `adb usb` close check. Persistent raw ADB TCP
    remains not default on the current `ro.adb.secure=0` runtime. M8.65 adds
    the helper tool for read-only preflight and later explicitly approved
    runtime-only raw TCP proof; the current preflight keeps raw TCP closed and
    confirms port `37099` / `5555` are refused. This transport-prerequisite
    item is intentionally prioritized just above physical external-accessory
    attach validation so cable/role experiments do not remove the only
    observation path.
12. Preserve the M8.31/M8.52/M8.53 external-accessory baselines, then validate
    physical folio close/open mapping and continue camera/external-accessory
    polish. M8.33 closes USB host/accessory feature parity; M8.35 shows the
    first mouse attempt reached Type-C host role but not downstream USB/HID
    enumeration; M8.53 closes the device-owned Type-C ueventd permission
    parity gap; M8.66 adds a reusable read-only USB/Type-C/HID collector and
    no-accessory baseline for the next reopened physical attempt. M8.69 narrows
    USB HAL packaging: stock ZUX-matching HAL prebuilts are present but not
    selected by Soong, current output is source-built, and missing stock USB
    composition/QVR files are a separate extraction/package branch. M8.35
    layer-read evidence now narrows the observed failure to initial host role
    without xHCI/root-hub activation, followed later by transient xHCI/root
    hubs with no downstream mouse VID/PID and no VBUS evidence. M8.70 shows
    the selected USB/eUSB/SSUSB/repeater module set is packaged, loaded, and
    ZUI 16.1.11.187-matching, so a broad module swap is not the next default
    branch. The remaining reviewed software branch is host USB HAL prebuilt
    packaging if the host-restart hypothesis is selected; physical attach tests
    still need simultaneous Type-C role, DWC3/xHCI lifetime, VBUS, root-hub,
    downstream VID/PID, hidraw, and InputReader evidence.
    Physical attach tests stay pending until the Wi-Fi ADB transport
    prerequisite and physical preparation are satisfied.
13. Preserve the M8.126/M8.128 media/audio boundary: QTI video Codec2 remains
    runtime-positive, and QTI audio Codec2 is now service/publication-positive
    under `codec2::default2`, but direct QTI AAC hardware decode is negative at
    the PAL/DSP input-queue path. Dolby/DAX/DMS/DVS remains unsupported by
    current runtime evidence. The next QTI audio gate should be a stock/current
    runtime or static dependency comparison around c2audio, PAL, RFSA, DSP
    modules, XML/properties, and seccomp/config before any broad blob swap.

## Deferred Low-Priority Queue

- Hardware-assisted media playback: implement and validate video and audio
  hardware decode/offload support after the primary speaker/Bluetooth/power and
  external accessory paths are stable. Use the MP4 files placed under
  `/sdcard/Movies` as local playback evidence when this item is promoted.
  Include a comprehensive SoC codec-capability matrix: enumerate the hardware
  codecs exposed by current/stock media codec and Codec2 configuration, record
  supported MIME/profile/level/resolution/bit-depth/rate boundaries, then
  validate representative local playback for every supported hardware decode
  class. Record expected software fallback or rejection for formats outside
  the SoC capability set instead of treating fallback as a hardware-positive
  result.
- Advanced audio feature parity: Dolby Atmos / DAX / Dolby Vision / Dolby
  media C2 are not supported by the current runtime evidence and should be
  handled only as a reviewed feature branch. M8.68 confirms the runtime had no
  Dolby package/service/property/codec support beyond an unrelated
  `libdolbyottcameracontrol.so`; M8.126/M8.127 subsequently made QTI audio
  Codec2 service/publication positive under `codec2::default2`, but M8.128
  shows direct `c2.qti.aac.hw.decoder` AAC decode is still negative at the
  PAL/DSP input-queue path. LDAC is basically route-positive, but longer
  LDAC/AAC/aptX/aptX HD codec-quality, reconnect-persistence, codec-switch,
  and UI/developer-option validation remains open.
- Stock Lenovo power/performance app parity: add a low-priority reviewed
  branch to identify and, if useful, port the Stock ROM USB bypass-power
  feature (direct SoC supply without routing through the battery) and the
  stock automatic clock-adjustment feature/APK. Treat this as post-tablet-
  essentials polish. Do not install privileged APKs, copy proprietary
  framework hooks, change charging/power HAL behavior, tune clocks, or ship
  thermal/performance policy changes until the stock package/service/property
  dependencies and safety impact are reviewed.
- Display feature parity: track HDR10 support, Dolby Vision display support,
  165 Hz panel drive, and a user-facing display refresh-rate/drive-speed
  switching menu as low-priority post-essentials work. Treat this as a
  reviewed display/HWC/SurfaceFlinger/panel-policy branch, not a cosmetic
  Settings-only item. Do not advertise HDR/Dolby Vision capabilities, add
  high-refresh modes, alter panel timing, or expose a refresh-rate menu until
  stock mode tables, DRM/display modes, color/HDR metadata paths,
  SurfaceFlinger configuration, thermal/power impact, and fallback behavior
  are understood.
- App-level hardware media acceleration: after Google Play app installs work,
  install YouTube, VLC, or equivalent real-world media apps and validate/fix
  hardware decode, render, and audio offload behavior from those apps. Keep
  this separate from local `/sdcard/Movies` playback so app framework,
  codec-selection, DRM/non-DRM, and network-streaming issues are not hidden by
  the simpler local-file path. When promoted, carry the same SoC codec matrix
  through app-level validation so AVC-only success does not mask missing HEVC,
  VP9, AV1, HDR, 10-bit, high-resolution, or rate-limit coverage where the SoC
  advertises support.
- Stereo speaker separation: investigate the user-observed mono-like speaker
  output on a stereo TB321FU. Validate left/right channel separation with test
  media, inspect AudioPolicy channel masks and PAL/ACDB speaker device routing,
  and confirm both AWINIC smart-amplifier paths are initialized.

## Current Wi-Fi Regression Checkpoint

Artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/wifi_regression_20260710_034635
```

Milestone/narrowing document:

```text
device/lenovo/TB321FU/documents/20260710_m8.16_wifi_transient_disabled_recovery.md
```

Validated during the 2026-07-10 regression triage:

- Pre-triage state had slot A booted with `sys.boot_completed=1`, but Wi-Fi was
  disabled and `wlan.driver.status=unloaded`.
- `dumpsys wifi` preserved an earlier `CMD_STA_START_FAILURE` that left
  `WifiController` in `DisabledState` after a Settings-requested primary STA
  start.
- A single normal runtime `svc wifi enable` restored the path; no image,
  source, partition, AVB, fstab, userdata, metadata, or slot-B Recovery state
  changed.
- Post-enable state is system-positive: `wlan.driver.status=ok`,
  `wifi.active.interface=wlan0`, `wlan0` is up with `192.168.200.205`,
  ConnectivityService reports Wi-Fi as active default network with
  `VALIDATED`, and `ping` to both `8.8.8.8` and `google.com` had `0%` packet
  loss.
- Follow-up normal slot-A reboot did not reproduce the issue. ADB returned just
  after the default 60-second watch window, Android reached
  `sys.boot_completed=1`, Wi-Fi auto-started without manual post-reboot enable,
  `dumpsys wifi` reached `EnabledState` / `L3ConnectedState`, and ping to both
  `8.8.8.8` and `google.com` again had `0%` packet loss.
- The usual direct firmware reads from `/vendor/firmware_mnt` still show
  `error -13` before ueventd's sysfs fallback supplies the kiwi firmware. This
  same pattern appears on the successful enable path, so those lines alone are
  not treated as the regression cause.

Next Wi-Fi work is only needed if the failure recurs. If Wi-Fi again lands in
`DisabledState` with `CMD_STA_START_FAILURE`, inspect the HAL stop path, early
user-unlock timing, and the TB321FU Wi-Fi data-prep guard before adding an
automatic restart or policy workaround.

## Current Speaker Stereo / AWINIC Checkpoint

Artifact directories:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_stereo_awinic_diag_20260710_030040
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_audio_feature_props_recovery_20260710_031852
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_awinic_5_0034_narrow_20260710_032808
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_awinic_route_mapping_20260710_033647
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_awinic_gpio_power_readonly_20260710_034117
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_awinic_post_reboot_reset_20260710_035420
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_awinic_gpio120_owner_20260710_040351
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_awinic_module_reset_readonly_20260710_041040
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_awinic_onerst_reset_readonly_20260710_041619
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_awinic_earlyboot_resetlog_20260710_042549
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_awinic_onerst_static_20260710_043836
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_awinic_current_readonly_after_m830_20260710_1038
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_stereo_route_static_after_m830_20260710_1120
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/speaker_awinic_current_after_m861_20260710_181023
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/awinic_boot_trace_live_m8135_20260711_064229
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/awinic_gapless_trace_live_m8137_20260711_075250
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/awinic_trace_hook_cleanup_m8138_20260711_080915
```

Milestone/narrowing document:

```text
device/lenovo/TB321FU/documents/20260710_m8.15_speaker_awinic_i2c_narrow.md
device/lenovo/TB321FU/documents/20260710_m8.62_speaker_awinic_current_after_m861.md
device/lenovo/TB321FU/documents/20260711_m8.135_awinic_cold_probe_trace.md
device/lenovo/TB321FU/documents/20260711_m8.137_awinic_ucsi_gpio120_actor.md
device/lenovo/TB321FU/documents/20260711_m8.138_awinic_ucsi_trace_cleanup.md
```

Validated/rejected during the 2026-07-10 speaker stereo follow-up:

- AudioPolicy exposes speaker as stereo; the mono-like physical report is not
  explained by a simple framework channel-mask collapse.
- A post-M8.30 refresh confirms the active `pineapple`
  `audio_policy_configuration.xml` and `mixer_paths_pineapple_qrd.xml` are
  byte-identical to stock ZUX. This further rejects active audio XML drift as
  the mono-like output cause.
- Runtime mixer paths are ZUX stock-family `sku_pineapple` paths using AWINIC
  `left-speaker` / `right-speaker` custom controls, not the stock `qrd_sku2`
  WSA speaker path.
- Before the latest reboot, runtime probed the AWINIC speaker pair as
  `4-0034` and `4-0037` under `i2c-4`. After the normal reboot used for Wi-Fi
  triage, the same nodes appeared as `5-0034` and `5-0037` under `i2c-5`.
  The bus number changed, but the failure stayed on address `0x34`: `0x37`
  returns chip register `0x2308`, while `0x34` is bound but register reads
  return all zeroes and kernel/logcat repeat I2C `-107` failures.
- Preserved kernel logcat shows `5-0034` does reach `aw882xx_codec_probe`,
  ACF parse success, `aw_dev_soft_reset`, register update, stop, and
  `aw882xx_device_init: init done` during early boot. The current boundary is
  therefore post-init reset/power/I2C state, not missing initial bind/probe.
- M8.135 supersedes the earlier inconclusive boot-hook attempts for
  Lineage-side cold-probe tracing. A non-overrun trace captured
  `aw882xx_i2c_probe()`, `aw882xx_hw_reset()`, and a successful probe-time
  I2C write/read transaction (`ret=2`) for both `4-0034` and `4-0037`. The
  remaining speaker boundary is therefore later than cold probe/reset entry
  and initial I2C reachability. M8.135 did not capture GPIO120/GPIO128
  `gpio_value` or `gpio_direction` events, so the actual reset-line
  transition remains unproven.
- M8.137 closes the transition left open by M8.135. The gapless trace records
  AWINIC raising global GPIO359/local GPIO120 and communicating with `0x34`,
  then records `ucsi_callback+0x570` driving the exact AWINIC descriptor low
  four times before the first `0x34/-107`; the next `0x37` transaction on the
  same adapter still succeeds. The matching source uses the unowned hardcoded
  global integer `SWITCH_DPMD_GPIO 359`. M8.138 removes all runtime diagnostic
  hooks and restores hook-free `vendor_a`.
- Current DTBO and stock ZUX DTBO AWINIC speaker nodes are identical:
  `0x34` is `sound-channel=<0>`, `one_rst_flag=<1>`, reset GPIO 120; `0x37`
  is `sound-channel=<1>`, `one_rst_flag=<2>`, reset GPIO 128.
- Runtime debugfs read-only inspection shows `gpio120 : out low` for the
  failing `0x34` active-high reset line, while `gpio128 : out high` for the
  responding `0x37` side. This persisted after the reboot. Pinctrl reports
  both GPIO120 and GPIO128 present but mux-unclaimed. `gpioinfo` reports both
  reset lines as AWINIC-owned `"aw882xx_rst"` outputs, so GPIO120 is not
  ownerless; the narrow question is why the driver-owned `0x34` reset line
  remains low after init while the driver-owned `0x37` reset line is high.
  This makes post-init reset sequencing/state the top speaker hypothesis.
- The extracted current DTS shows the AWINIC nodes have only `reset-gpio`,
  not an AWINIC-specific `pinctrl-*` reference. The nearby `spkr_2_sd_n`
  pinctrl is GPIO76 and is not the `0x34`/`0x37` reset line. No named
  `gpio120` pinctrl node was found in the extracted DTS; named `gpio128`
  pinctrl entries appear under the touchscreen reset/int group but are not
  referenced from the AWINIC speaker nodes.
- A separate `7-0034` node exists after reboot, but it is `qcom,smb1396` /
  `qcom,i2c-pmic` under PMIC GLINK debug, not an AWINIC smartpa.
- `aw882xx_acf.bin` is identical between current vendor, stock ZUX, and stock
  ROW. Runtime `aw882xx_dlkm.ko` matches the ROW module hash, while stock ZUX
  has a different AWINIC module; a ZUX module lane is therefore a reviewed
  `vendor_dlkm_a`/kernel-module risk branch, not a casual userspace swap.
- Follow-up read-only module comparison weakens a ZUX module lane further:
  ROW and ZUX `aw882xx_dlkm.ko` differ in whole-file hash, vermagic/scmversion,
  BTF, modinfo, and build-id, but their `.text`, `.rodata`, `.rodata.str1.1`,
  `.data`, and `__versions` sections match. The reset-focused symbol diff is
  empty. A ZUX AWINIC blob swap is therefore unlikely to change reset/control
  behavior on this evidence.
- Follow-up module-wide control-flow inspection found reset GPIO writes only in
  probe-time `aw882xx_hw_reset`, which is called from `aw882xx_i2c_probe`.
  Captured `aw882xx_device_start` and `aw882xx_shutdown` paths do not show
  reset GPIO writes, so normal playback start/stop/shutdown is not a good
  explanation for GPIO120 being low after boot. The reset/one_rst strings are
  present in the module, but the current runtime log ring no longer preserves
  the early reset/one_rst messages.
- A fresh normal slot-A reboot captured early AWINIC logs before ring
  overwrite. In that same boot, `5-0034` logs `soft reset done` and
  `aw882xx_device_init: init done`, then the first captured `5-0034` I2C
  `-107` appears about 4.6 seconds later during userspace/control reads.
  `5-0037` also reaches soft reset/init and reports voltage offset `6` in the
  same read window. Focused full-log searches still found zero explicit
  `one_rst` or reset-gpio request/status lines. After the reboot, GPIO120 is
  still low, GPIO128 is high, `5-0034` register dump is all zeroes, and
  `5-0037` register `0x00=0x2308` remains valid.
- Static/live correlation of `aw882xx_dlkm.ko` shows `one_rst_hw`,
  `one_rst_dts`, and `one_rst_request` are separate 4-entry `.bss` arrays keyed
  by `one_rst_flag`. Probe requests reset GPIO with flags `0`, which is
  `GPIOF_OUT_INIT_LOW` in the local kernel, then `aw882xx_hw_reset` is expected
  to drive raw low then raw high unless `one_rst_hw[flag]` was already set.
  Live sysfs shows only the two AWINIC speaker nodes have `one_rst_flag`:
  `5-0034` uses flag `1` / GPIO120 and `5-0037` uses flag `2` / GPIO128. No
  other live I2C node currently exposes `one_rst_flag=1`, so ordinary one_rst
  sharing does not explain only the `0x34` reset side remaining low.
- A post-M8.30 read-only refresh kept the same boundary without disturbing the
  Google Photos permission dialog: `5-0034` and `5-0037` still bind to
  `aw882xx_smartpa` with the same DT mapping, `7-0034` is still the separate
  PMIC GLINK debug node, `gpioinfo` still shows GPIO120/GPIO128 requested by
  `"aw882xx_rst"`, debugfs read-only inspection still shows
  `gpio120 : out low` and `gpio128 : out high`, and focused logcat still shows
  repeated `5-0034` I2C `-107` with `5-0037` voltage offset `6`. The probe used
  no GPIO/I2C writes, no raw I2C register dump, no playback, no reboot, and no
  flash; diagnostic debugfs was mounted read-only and unmounted afterward.
- M8.62 refreshes the same boundary after the M8.61 Wi-Fi reboot soak:
  `5-0034` and `5-0037` still bind to `aw882xx_smartpa` on `i2c-5` with the
  same channel/reset mapping; `5-0034` still returns all-zero registers and
  repeated I2C `-107`, while `5-0037` still returns chip register `0x2308`
  with no focused `-107` lines. GPIO120/GPIO128 remain owned by
  `"aw882xx_rst"`; debugfs still shows GPIO120 low and GPIO128 high. The pass
  used only read-only sysfs/gpio/debugfs/log capture, restored non-root adbd,
  and made no playback, GPIO, I2C, source, build, flash, or vendor blob
  change. `voltage_offset` was not used as positive evidence in this pass
  because both nodes returned 0 / DSP read `-22`.
- The `aw_int` GPIO88/GPIO92 consumers map to `aw_haptic` interrupts in
  `/proc/interrupts`, and the AWINIC speaker nodes do not expose `irq-gpio` in
  the captured `of_node` dump. Do not treat those interrupt lines as speaker
  reset/I2C evidence.
- Stock Android 16 logcat has Awinic calibration for both channel 0 and channel
  1, with dev0 offset `26` and dev1 offset `6`. Current Lineage maps dev1 /
  channel 1 to the responding `0x37` side with voltage offset `6`, while
  dev0 / channel 0 maps to the failed `0x34` side. This supports the failed
  channel-0 path being a real stock-used speaker path. The available stock
  deep artifact did not capture useful GPIO120/GPIO128 gpioinfo/debugfs state.
- Mixer path evidence matches stock ZUX: `left-speaker` enables
  `aw_dev_0_switch`, while `right-speaker` enables `aw_dev_1_switch`. Combined
  with DT `sound-channel=<0>` on `0x34` and `sound-channel=<1>` on `0x37`,
  this strongly maps the failing `0x34` side to `aw_dev_0` / left speaker in
  software, pending physical acoustic confirmation.
- `out/target/product/TB321FU/vendor_dlkm.img` is byte-identical to the
  preserved ROW `vendor_dlkm` prebuilt. A ZUX AWINIC module test would modify
  vendor blob content and `vendor_dlkm_a`; do not start that branch without
  explicit human approval and risk review.
- External read-only review recommended checking reset GPIO, power/regulator,
  I2C presence, and probe logs before a module swap. Given GPIO120 low versus
  GPIO128 high, a ZUX module lane is not the first branch.
- `aw882xx_cali get_spkr_st` now fails with Awinic get-status failure rather
  than the earlier segfault in this run, so its output still should not be used
  as positive speaker validation.
- M8.71 classifies the current `aw882xx_cali` boundary more precisely:
  current non-root shell cannot execute `/vendor/bin/aw882xx_cali`
  (`Permission denied`, exit 126), while prior executable-state evidence shows
  the binary is stock-identical and correctly shaped read-only commands reach
  AGM card 100. `get_re_range` returns the broad `4000..30000 mOhms` range,
  malformed commands can crash in stock-identical parser code, and
  `get_spkr_st` fails with DSP/control status errors plus the existing
  `0x34` I2C `-107` path. Treat `get_re_range` only as a weak path-alive
  check and keep `get_spkr_st` out of positive speaker validation while the
  `0x34` / channel-0 / GPIO120-low boundary remains unresolved. Do not run
  `cali`, `cali_re`, `cali_f0`, `cali_f0_q`, `cali_all`, or `set_cali_re`
  without explicit approval because those paths may write DSP/calibration or
  persist/factory state.
- A broad stock audio feature property restoration branch was rejected. Adding
  stock-style `custom_stereo`, `spkr_prot`, `vbat`, `wsa=false`, and stereo
  voicecall props to `device/lenovo/TB321FU/vendor.prop`, then overlay-pushing
  the generated `/vendor/build.prop`, led slot A back to bootloader fastboot
  after the overlay file mode/label were corrected.
- Recovery from that rejected branch rebuilt `vendorimage` after reverting only
  the experimental `vendor.prop` changes, passed
  `tools/tb321fu/check_boot_chain.py --checks all`, flashed only `vendor_a`
  through the preserved slot-B userspace fastbootd path, restored slot A, and
  reached `sys.boot_completed=1`.
- Final slot-A state after a second reboot: `/vendor` is the flashed EROFS
  image, `sys.boot_completed=1`, `ro.boot.slot_suffix=_a`,
  `/vendor/build.prop` hash
  `a8bf4cc2daa5352d50eb93f9c557035b2067e3248b438e5ca5bfbde5d2671589`,
  existing `vendor.audio.feature.a2dp_offload.enable=true` and fluence props
  are present, and the rejected broad speaker/stereo/protection props are not
  present at runtime.

M8.72 adds `device/lenovo/TB321FU/tools/tb321fu_codec_matrix_collect.py`, a
reusable read-only MediaCodec matrix collector. It captures `dumpsys
media.player`, `dumpsys media.codec`, media C2 `lshal`, current media-codec
XML inventory, and readable media XML files, then writes `codec_inventory.tsv`,
`mime_matrix.tsv`, and `summary.txt`. Offline parser validation against the
M8.39 `dumpsys media.player` artifact reproduced the known counts
(`total_codecs=49`, `qti_codecs=16`, `software_codecs=33`). A fresh current
non-root slot-A collection kept `sys.boot_completed=1`,
`sys.system_server.start_count=1`, ADB TCP/TLS empty, and reproduced the same
runtime publication: QTI video Codec2 for AV1/AVC/HEVC/VP9 normal,
low-latency, and secure decoders plus HEIC/AVC/HEVC encoders; still no
`c2.qti.*` audio entries and no Dolby codec entries. The current readable
media XML inventory now includes Google/vendor audio XML fragments, but XML
presence alone is not runtime support; QTI audio Codec2 still waits for the
separate c2audio service path image lane and post-flash publication evidence.
This pass made no playback, root, build, flash, settings, USB role, ADB TCP,
partition, userdata, metadata, AVB, fstab, vendor blob, or slot-B Recovery
change.

M8.73 adds `device/lenovo/TB321FU/tools/tb321fu_google_photos_collect.py`, a
reusable read-only Google Photos health collector. It does not launch Photos,
tap UI, take screenshots, dump UI hierarchy, change permissions/settings, use
root, open ADB TCP, build, flash, or touch partitions. A current short
collection at `20:40 JST` kept slot A boot-complete, system_server start count
1, non-root `adbd`, ADB TCP/TLS empty, Wi-Fi ON, and Bluetooth ON. Photos
remained foreground as HomeActivity, Play-installed with
`versionName=7.82.0.937646388` / `installer=com.android.vending`, and alive as
pid `14973`. Appops remained allowed for `READ_MEDIA_IMAGES`,
`READ_MEDIA_VIDEO`, `READ_MEDIA_VISUAL_USER_SELECTED`, and
`ACCESS_MEDIA_LOCATION`; runtime permissions match the current user-choice
boundary with images/video/selected-media/media-location granted while camera,
notifications, and audio media are not granted. MediaStore image/video probes
returned rows, `/sdcard/DCIM`, `/sdcard/Pictures`, and `/sdcard/Movies` were
present, and pings to `8.8.8.8` plus `google.com` were `0%` loss. The logcat
strict filter still contains historical Photos process deaths at `19:00:08`
(`fg TPSL`) and `19:40:22` (`prev LAST`), so process retention remains open;
no fatal exception or ANR is concluded from this pass.

M8.74 adds `device/lenovo/TB321FU/tools/tb321fu_power_hall_collect.py`, a
reusable read-only power, battery, Hall, and folio current-state collector. It
does not sleep/wake the device, use root, change settings, open ADB TCP,
change USB role, build, flash, or touch partitions. A current short collection
at `20:48 JST` kept slot A boot-complete, system_server start count 1,
non-root `adbd`, ADB TCP/TLS empty, Wi-Fi ON, and Bluetooth ON. PowerManager
reported the current awake USB-powered state (`mWakefulness=Awake`,
`mIsPowered=true`, `mPlugType=2`, `mBatteryLevel=99`, `mStayOn=true`);
battery was USB powered/charging at 99%, health 2, 4417 mV, and 29.3 C.
`tb321fu_hall_lid_bridge` stayed `running` and was visible as
`u:r:tb321fu_hall_lid_bridge:s0`; SensorService exposed both ROHM
`bu52053nvx` Hall sensors, with the wakeup Hall sensor active for
`unknown_package_pid_3042` / uid 1000. InputReader/EventHub exposed
`TB321FU Folio Lid` on `/dev/input/event10` as an enabled `SWITCH` device with
`SW_LID` and `SwState (pressed): <none>`. Wi-Fi stayed connected to
`wirelesscable_24` at `192.168.200.205` with `0%` loss to `8.8.8.8` and
`google.com`; Bluetooth stayed ON with zero crashes, while WH-1000XM6 was
bonded but disconnected. ThermalService status remained 0, and the strict
crash/ANR filter had line count 0. This is a current awake snapshot, not a
sleep/resume, unplugged suspend, long-duration power, physical folio, headset
retention, or external-accessory validation.

M8.75 adds `device/lenovo/TB321FU/tools/tb321fu_google_photos_watch.py`, a
bounded passive Google Photos process/power watch. It enforces
`--duration-seconds <= 3600` and does not launch Photos, tap UI, sleep/wake the
device, clear logcat, change permissions/settings, use root, open ADB TCP,
change USB role, build, flash, or touch partitions. The tool records a watch
start epoch, static Photos/runtime/MediaStore state, sampled boot/process/
focus/power/Wi-Fi ping state, `samples.tsv`, and logcat `-v epoch` entries at
or after the watch start. A 60-second smoke at `20:53-20:54 JST` kept slot A
boot-complete, system_server start count 1, non-root `adbd`, ADB TCP/TLS
empty, and Photos Play-installed at `versionName=7.82.0.937646388`. Samples
at 0/30/60 seconds all kept Photos pid `14973`, `focus_has_photos=1`,
`mWakefulness=Awake`, Wi-Fi connected, and `0%` ping loss to `8.8.8.8`.
MediaStore image/video probes returned rows and the watch-window strict Photos
crash/ANR/process-death filter had line count 0. This is a short awake smoke
for the new tool, not backup/sync, account-dependent behavior, manual
browsing, screen-off long retention, or a >60-minute test. The M8.64 longer
Photos process-retention boundary remains open.

M8.76 adds `device/lenovo/TB321FU/tools/tb321fu_camera_health_collect.py`, a
reusable read-only camera service/capability health collector. It does not
launch a camera app, capture photo/video, change permissions/settings, use
root, open ADB TCP, change USB role, build, flash, or touch partitions. A
current idle-state collection at `21:01 JST` kept slot A boot-complete,
system_server start count 1, non-root `adbd`, and ADB TCP/TLS empty.
PackageManager and `cmd package has-feature` expose camera, any, front,
autofocus, flash, concurrent, full, raw, manual-sensor, and
manual-post-processing features. Camera services publish
CameraService/default, `android.hardware.camera.provider.ICameraProvider/
vendor_qti/0`, `media.camera`, `media.camera.proxy`, AON, and offline-camera
services. Processes show `cameraserver`, MediaProvider, and
`vendor.qti.camera.provider-service_64` alive, with the provider running under
`u:r:hal_camera_default:s0` from
`/vendor/bin/hw/vendor.qti.camera.provider-service_64`. `dumpsys
media.camera` reports two normal/public devices: device 0 back-facing,
flash-capable, orientation 90; device 1 front-facing, no-flash, orientation
270. The M8.4 qseg/BitML closure remains present with 100 `bm*.bin` models and
matching selected BitML/NSP hashes; the M8.4 JPEG remains visible in
MediaStore under `DCIM/Camera`. The collection-window strict camera crash/
fatal/qseg regression filter had line count 0. This is idle service/capability
health, not a new front-camera, video, torch/flash, long-duration, Photos
camera-permission, or capture validation.

M8.77 adds `device/lenovo/TB321FU/tools/tb321fu_speaker_route_collect.py`, a
reusable read-only speaker/stereo-route/AWINIC current-state collector. It
does not play audio, change volume, execute AWINIC calibration commands, use
root, write GPIO/I2C/reset state, open ADB TCP, change USB role, build, flash,
or touch partitions. A current idle-state collection at `21:06 JST` kept slot
A boot-complete, system_server start count 1, non-root `adbd`, and ADB
TCP/TLS empty. Audio services publish `audio`, `media.aaudio`,
`media.audio_flinger`, `media.audio_policy`, and Bluetooth audio provider
factory. Audio processes are alive: `audioadsprpcd`, `adsprpcd`, `cdsprpcd`,
`sscrpcd`, `audioserver`, and `android.hardware.audio.service_64`. `dumpsys
audio` keeps local streams routed to speaker, with `STREAM_MUSIC` on speaker
at volume index 0 and `mMusicActiveMs=0`. AudioPolicy still advertises
speaker-capable primary/deep-buffer output routes with stereo channel mask
`0x0003`; AudioFlinger is idle/standby with no active speaker playback and
focused mixer underrun counters at zero. Current shell cannot access `tinymix`
or `/proc/asound/cards`, which is recorded as an observation boundary. Runtime
modules include `aw882xx_dlkm` use count 2, AWINIC i2c driver symlinks still
bind `5-0034` and `5-0037`, `/vendor/bin/aw882xx_cali` keeps the known
stock-matching SHA-256, and `aw882xx_dlkm.ko` keeps the known hash; non-root
shell is denied direct `aw882xx_acf.bin` hash. Wi-Fi stayed connected and
Bluetooth stayed ON with zero crashes. The collection-window strict
speaker/audio/AWINIC filter had line count 0. This is idle route health, not
physical stereo separation, playback, `get_spkr_st`, stock GPIO120 behavior,
or a fix for the existing `0x34` / channel-0 / GPIO120-low boundary.

M8.78 adds `device/lenovo/TB321FU/tools/tb321fu_bluetooth_audio_collect.py`, a
reusable read-only Bluetooth and advanced-audio current-state collector. It
does not enable/disable Bluetooth, initiate pairing or connection, disconnect
devices, start playback, change volume/settings, use root, open ADB TCP,
change USB role, build, flash, or touch partitions. A current collection at
`21:13 JST` kept slot A boot-complete, system_server start count 1, non-root
`adbd`, ADB TCP/TLS empty, Wi-Fi ON, and Bluetooth ON. Bluetooth/audio service
publication remained present, including
`android.hardware.bluetooth.audio.IBluetoothAudioProviderFactory/default`,
`bluetooth_manager`, `media.audio_flinger`, `media.audio_policy`,
`audioadsprpcd`, `android.hardware.bluetooth@1.1-service-qti`, `audioserver`,
`android.hardware.audio.service_64`, and `com.android.bluetooth`. Bluetooth
reported `enabled: true`, `state: ON`, and `Bluetooth crashed 0 times`.
WH-1000XM6 remains bonded with normal A2DP/HEADSET/HID_HOST policy 100 and
optional codec support enabled, but it is currently not connected:
`A2DP Connected: 0`, `HFP Connected: 0`, `mCurrentDevice: null`, and
`Offload started handle: 0`. Advanced A2DP advertisement remains present:
`A2dpOffloadEnabled: true`, codec priorities for SBC/AAC/aptX/aptX HD/LDAC,
and AudioPolicy BT A2DP encoded formats LDAC/APTX/APTX_HD/AAC/SBC. Current
Dolby/DAX/DMS/DVS runtime evidence remains negative for media/audio feature
support; keep Dolby as a reviewed feature-parity ToDo. Wi-Fi pings to
`8.8.8.8` and `google.com` were `0%` loss, and the collection-window strict
Bluetooth/audio filter line count was 0. This is tooling plus current boundary
evidence, not an active headset route, live LDAC playback/offload, codec
switching, AVRCP/HFP, long playback, or Dolby implementation validation.

M8.79 strengthens the existing
`device/lenovo/TB321FU/tools/tb321fu_wifi_adb_transport.py` helper for the
external-accessory observation prerequisite. The default `preflight` path now
writes focused device IP state, ConnectivityService Wi-Fi link properties,
Wi-Fi DHCP/config focus, ADB manager state, `summary.txt`, and
`file_manifest.txt` alongside `preflight.txt`. The path remains read-only and
does not set static IP, enable Wireless Debugging, open raw ADB TCP, set ADB
TCP/TLS properties, change Wi-Fi config/settings, use root, change USB role,
build, flash, or touch partitions. A current preflight at `21:19 JST` kept
slot A boot-complete, system_server count 1, non-root `adbd`,
`ro.adb.secure=0`, ADB TCP/TLS props empty, `adb_wifi_enabled=0`, Wi-Fi ON,
and Bluetooth ON. Wi-Fi remained connected to `wirelesscable_24` on `wlan0`
with MAC `20:36:d0:4e:0f:e3`, IPv4 `192.168.200.205/24`, gateway
`192.168.200.1`, DNS `192.168.200.10` and `192.168.200.1`, DHCP server
`192.168.200.2`, `IP assignment: DHCP`, `Proxy settings: NONE`, and
ConnectivityService `VALIDATED` default network `100`. The host routes to
`192.168.200.205` via `enp0s31f6`, neighbor cache maps to the tablet MAC, and
host ping had `0%` loss. Raw TCP ports `192.168.200.205:37099` and `:5555`
were closed-refused. The helper verdict keeps router/DHCP reservation as the
preferred address-pinning method and records
`20:36:d0:4e:0f:e3->192.168.200.205` as the reservation candidate. A guard
check without `--allow-raw-tcp` failed before opening TCP with
`ERROR: raw TCP proof requires --allow-raw-tcp`. This is preflight/tooling,
not a completed router reservation, Android static IP, Wi-Fi ADB session,
persistent fixed port, Wireless Debugging pairing, or physical accessory
validation.

M8.80 adds
`device/lenovo/TB321FU/tools/tb321fu_awinic_static_collect.py`, a reusable
offline/static AWINIC reset/DT/module evidence collector. It does not issue
ADB, fastboot, GPIO, I2C, reset, playback, root, build, flash, partition,
USB-role, userdata, metadata, AVB, `fstab.qcom`, vendor blob, or slot-B
Recovery commands. `py_compile` passed, and the final host-only artifact at
`/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/awinic_static_current_20260710_213130`
contains focused DTBO node tables, AWINIC GPIO hit focus, stock module
metadata/section hashes, source focus, prior/current log focus, and manifest.
Current prebuilt DTBO and stock ZUX DTBO still match for the active AWINIC
pair: `@34` channel 0 / `one_rst_flag <0x1>` / reset GPIO `0x78`
(GPIO120), and `@37` channel 1 / `one_rst_flag <0x2>` / reset GPIO `0x80`
(GPIO128). The alternate AWINIC DTBO entry also matches current-vs-stock ZUX.
Focused module section hashes show stock ROW and ZUX matching across
`.text`, `.rodata`, `.rodata.str1.1`, `.data`, and `__versions`, while stock
ZUI differs in `.text`, `.data`, and `.rodata.str1.1`. The log focus preserves
older positive `[4-0034]`/`[4-0037]` chip-ID/voltage evidence separately from
current Lineage evidence where `[5-0034]` and `[5-0037]` reach soft-reset/init,
then `[5-0034]` gets I2C `error=-107`, with final GPIO120 low and GPIO128
high. This strengthens the boundary that the `0x34` / channel-0 /
GPIO120-low issue is not a simple current-vs-stock-ZUX AWINIC DTBO mismatch
or ROW-vs-ZUX AWINIC module executable-code mismatch. It is not stock runtime
GPIO proof, a reset/I2C/playback/calibration run, or an image-lane change.

M8.81 validates the temporary Wi-Fi root ADB observation lane for physical
external-accessory tests, then closes it again. Per explicit user approval,
IPv6 was runtime-disabled/flushed for `wlan0`, `adbd` was restarted as root,
and raw IPv4 ADB TCP was opened on `192.168.200.205:37099`; final cleanup ran
`adb usb`, disconnected the Wi-Fi transport, and host `nc -4` reported
`tcp_37099_closed`. The physical accessory result is negative below
downstream USB enumeration: direct USB-C audio, reversed USB-C audio, Apple
USB-C adapter plus HID mouse, and Apple USB-C adapter plus mass storage all
reach some combination of Type-C `dfp/source/host` and source-power/VBUS
evidence, but `UsbHostManager` remains `num_connects=0`. Kernel logs show
transient xHCI root buses and only Linux root hubs `1d6b:0002` / `1d6b:0003`,
then host-to-device role collapse and xHCI bus deregistration. No USB audio
card, `snd-usb-audio` bind, HID/input node, downstream mouse VID/PID,
external storage VID/PID, `usb-storage`/`uas`/SCSI disk, public vold disk, or
removable external block device was captured. The user's mass-storage LED
being lit is consistent with VBUS/source-power being present, but not enough
for enumeration. This places the next wired-accessory branch below app,
InputReader, AudioPolicy, and vold, focused on role-switch/UCSI/DWC3/xHCI/
redriver/eUSB2/SSPHY lifetime. No source, build, flash, partition, AVB,
`fstab.qcom`, userdata, metadata, vendor blob, preserved stock image, or
slot-B Recovery state changed. See
`device/lenovo/TB321FU/documents/20260710_m8.81_wifi_adb_external_accessories.md`.

M8.82 narrows the post-M8.81 external-accessory failure to a stronger
role/lifetime suspect. After the user reported the USB mass-storage LED lit, a
live focused capture still showed no downstream storage enumeration and, at
that capture instant, Android had returned to `port0` `ufp/sink/device` with
`host_connected=false`, `source_power=false`, `UsbHostManager num_connects=0`,
no public vold disk, no downstream USB descriptors, and no removable external
block device. Temporary root ADB was used only for the capture and was restored
to `uid=2000(shell)`; raw TCP `192.168.200.205:37099` remained closed. Static
source review found that current TB321FU `system/core/init` direct USB code
and device rc/helper paths repeatedly write `a600000.ssusb/mode=peripheral`
for the ADB gadget lane, including on `sys.usb.ffs.ready=1` /
`sys.usb.config` ADB property transitions. M8.81 logs correlate
`INIT_USB_DIRECT_MODE_PERIPHERAL_SET` with host-to-device role collapse and
xHCI root-bus deregistration after only Linux root hubs appeared. Stock
ZUX/ROW `init.qcom.usb.sh` only writes `peripheral` for Automotive `SA` and
only from mode `none`, so the current repeated tablet peripheral forcing is a
local bring-up behavior. This is not root-cause proof, but the next first
branch should be a reviewed, build-only guard that skips TB321FU peripheral
forcing while Type-C/USB is already in host/source/DFP accessory mode, while
preserving normal no-accessory USB ADB. See
`device/lenovo/TB321FU/documents/20260710_m8.82_usb_peripheral_force_boundary.md`.

M8.83 implements the first narrow software branch from M8.82 as a build-only
`system/core/init` guard. Commit `011eba2d1` changes only
`system/core/init/init.cpp` and `system/core/init/util.cpp`: direct-FFS
readonly paths skip writing `a600000.ssusb/mode=peripheral` only when a live
`/sys/class/typec/portN-partner` exists and that same port's current
`data_role` token is `host` / `[host]`. Non-direct boot/ADB fallback paths
still write peripheral mode, preserving normal no-accessory USB ADB. The new
marker is `INIT_USB_DIRECT_MODE_PERIPHERAL_SKIP_HOST`. `m init` completed
successfully and the built `out/target/product/TB321FU/system/bin/init` hash is
`326546e2337d53c07da64c56848a53dd47e1558d190a4ebb9c3f9bfbabc7cfd8`; `strings`
contains the new skip marker. This pass did not flash, reboot, open ADB TCP,
change runtime USB role, or touch partitions, AVB, `fstab.qcom`,
userdata/metadata, vendor blobs, preserved stock images, or slot-B Recovery.
Final runtime remained shell USB ADB with TCP closed. Runtime validation
requires a clean isolated `system_a` image and same-session Wi-Fi observation
plus physical accessory test. See
`device/lenovo/TB321FU/documents/20260710_m8.83_usb_direct_host_guard_build.md`.

M8.84 adds
`device/lenovo/TB321FU/tools/tb321fu_awinic_runtime_collect.py`, a reusable
current-runtime AWINIC reset/GPIO/I2C/log collector. The default mode is
non-root; `--allow-root` may temporarily restart adbd as root for read-only
debugfs/dmesg visibility and then restores shell adbd. `py_compile` passed.
The current run used `--allow-root`, started from `uid=2000(shell)` with
`service.adb.root=0` and `service.adb.tcp.port=0`, collected, then restored
`uid=2000(shell)`, `service.adb.root=0`, `service.adb.tcp.port=0`,
`sys.boot_completed=1`, and `sys.system_server.start_count=1`. Runtime still
binds `5-0034` and `5-0037` under
`/sys/bus/i2c/drivers/aw882xx_smartpa`; live OF-node data matches the M8.80
static table with `5-0034` as `reg 0x34` / channel 0 / `one_rst_flag 1` /
GPIO120 and `5-0037` as `reg 0x37` / channel 1 / `one_rst_flag 2` / GPIO128.
`gpioinfo` sees both reset lines as `"aw882xx_rst"` active-high outputs.
Because this tool deliberately does not mount debugfs, this pass does not
recapture GPIO120/GPIO128 high/low levels; it captures ownership only. No GPIO
write/export, AWINIC register `rw` sysfs read, raw I2C, calibration, playback,
volume, ADB TCP, USB-role, build, flash, partition, AVB, `fstab.qcom`,
userdata/metadata, vendor blob, preserved stock image, or slot-B Recovery state
changed. See
`device/lenovo/TB321FU/documents/20260710_m8.84_awinic_runtime_collector.md`.

M8.85 adds
`device/lenovo/TB321FU/tools/tb321fu_usb_host_guard_image_preflight.py`, a
host-side preflight for the M8.83 USB host-role guard runtime gate. It
sparse-converts `system.img`, extracts `/system/bin/init` with `debugfs`, and
compares the extracted binary against the standalone M8.83 `m init` output and
required `INIT_USB_DIRECT_MODE_PERIPHERAL_SKIP_HOST` marker. It also records
focused git status, image stats, boot-chain sanity, and scoped read-only device
state. Current verdict is `flash_candidate_ready=0`: `system/core` is dirty,
the device tree has image-affecting dirty paths, the current `system.img` is
older than the standalone M8.83 init, the extracted `/system/bin/init` hash is
`702b02f3ec1feeb813ef17ffdd5a51ee0a961be26e55deff15975e0aaf85aa02`, and the
skip marker is absent from that extracted binary. The standalone built init is
still marker-positive with hash
`326546e2337d53c07da64c56848a53dd47e1558d190a4ebb9c3f9bfbabc7cfd8`.
Boot-chain sanity remains `failures=0 warnings=0`, and final device state
remained shell USB ADB with TCP closed, boot-complete, and system_server start
count 1. No flash, reboot, ADB TCP, USB-role, partition, AVB, `fstab.qcom`,
userdata/metadata, vendor blob, preserved stock image, or slot-B Recovery state
changed. Do not flash a `system_a` candidate for M8.83 until this preflight
returns `flash_candidate_ready=1` or an explicit reviewer-approved exception is
made. See
`device/lenovo/TB321FU/documents/20260710_m8.85_usb_host_guard_image_preflight.md`.

M8.86 adds
`device/lenovo/TB321FU/tools/tb321fu_google_photos_sync_collect.py`, a
reusable read-only Google Photos account/sync collector with redaction for
email-like strings, account names, and token-like values. `py_compile` passed
and the final artifact grep found no raw email pattern. The current collection
kept slot A boot-complete, system_server count 1, non-root `adbd`, ADB TCP
closed, Wi-Fi ON, Bluetooth ON, and strict Photos crash/ANR/process-death line
count 0 for the collection window. Photos remains Play-installed at
`versionName=7.82.0.937646388` with media images/video/selected-media and
media-location permissions/appops allowed; `POST_NOTIFICATIONS`, `CAMERA`, and
`READ_MEDIA_AUDIO` remain not granted. AccountManager has one redacted
`com.google` account visible to Photos. ContentService reports `Auto sync:
u0=true`, no active or pending sync, and 10 periodic Google sync jobs with
recent successful GMS sync history, but no explicit Photos ContentSync
authority or cloud upload completion is proven. JobScheduler exposes
`Media Cloud Providers: {0=com.google.android.apps.photos}` and Photos
schedule/timeout counters. Notification state exposes the remaining
user-choice boundary: `AppSettings: com.google.android.apps.photos ...
importance=NONE userSet=true`, while Photos backup notification channels are
present. This pass did not launch Photos, tap UI, change account/sync/
permission/settings state, use root, open ADB TCP, change USB role, build,
flash, or touch partitions, AVB, `fstab.qcom`, userdata, metadata, vendor
blobs, preserved stock images, or slot-B Recovery. See
`device/lenovo/TB321FU/documents/20260710_m8.86_google_photos_sync_account_collector.md`.

M8.87 records a host-side, read-only AWINIC reset source/evidence correlation
for the residual `0x34` / GPIO120-low speaker boundary. The open reference
AWINIC driver source matches the earlier module-disassembly model:
`one_rst_request`, `one_rst_dts`, and `one_rst_hw` are separate four-entry
arrays keyed by `one_rst_flag`; `one_rst_flag` is copied directly into each
device's `rst_flag`; reset GPIO request uses `GPIOF_OUT_INIT_LOW` and consumer
name `"aw882xx_rst"`; probe then calls `aw882xx_hw_reset()`, which writes the
reset GPIO low then high and sets `one_rst_hw[rst_flag]` for nonzero flags.
`aw_dev_soft_reset: soft reset done` is a later AWINIC register-level reset in
`aw882xx_device_init()`, not proof that the GPIO reset line remained high. The
active nodes still use different reset-sharing indexes: `5-0034` is channel 0
/ `one_rst_flag=1` / GPIO120, while `5-0037` is channel 1 /
`one_rst_flag=2` / GPIO128. This strengthens the conclusion that ordinary
one_rst sharing between the active nodes does not explain only GPIO120 being
low. No ADB, fastboot, GPIO, I2C, reset, playback, root, build, flash,
partition, USB-role, AVB, `fstab.qcom`, userdata/metadata, vendor blob,
preserved stock image, or slot-B Recovery command was issued. See
`device/lenovo/TB321FU/documents/20260710_m8.87_awinic_reset_code_analysis.md`.

M8.88 refreshes the current Bluetooth advanced-audio boundary with the
existing read-only collector. Bluetooth remains ON and crash-free with
`A2dpOffloadEnabled: true`, WH-1000XM6 remains bonded with normal
A2DP/HEADSET/HID_HOST policy and optional codec support enabled, and
AudioPolicy still advertises BT A2DP encoded formats LDAC/APTX/APTX_HD/AAC/SBC.
At capture time WH-1000XM6 was not actively connected: A2DP connected 0,
HFP connected 0, `mCurrentDevice: null`, `NotConnected`, and offload handle 0.
Therefore this is not live LDAC playback/offload evidence and not a reconnect
or retention proof. Current Dolby/DAX/DMS/DVS runtime evidence remains
negative for media/audio support: no package, feature, service, or property
was published; only `/vendor/lib64/libdolbyottcameracontrol.so` and an
unrelated Vim `dax.vim` syntax file matched the broad filename search. Wi-Fi
remained connected/validated on `192.168.200.205`, pings to `8.8.8.8` and
`google.com` had `0%` loss, the strict Bluetooth/audio filter was empty, and
the final post-capture state stayed shell ADB, TCP closed, boot-complete,
system_server count 1, Wi-Fi ON, and Bluetooth ON. No connection attempt,
playback, volume/setting change, root, ADB TCP, USB-role, build, flash,
partition, AVB, `fstab.qcom`, userdata/metadata, vendor blob, preserved stock
image, or slot-B Recovery state changed. See
`device/lenovo/TB321FU/documents/20260710_m8.88_bluetooth_advanced_audio_current_refresh.md`.

M8.89 reruns the read-only `system_a` preflight for the M8.83 USB host-role
guard. The result remains `flash_candidate_ready=0` with five failures:
`system/core` is dirty, the device repo has image-affecting dirty paths, the
current `system.img` extracted `/system/bin/init` lacks
`INIT_USB_DIRECT_MODE_PERIPHERAL_SKIP_HOST`, the extracted init hash does not
match the standalone marker-positive built init, and `system.img` is older than
the standalone built init. The standalone `out/.../system/bin/init` remains
marker-positive with hash
`326546e2337d53c07da64c56848a53dd47e1558d190a4ebb9c3f9bfbabc7cfd8`, while
the extracted `system.img` init remains
`702b02f3ec1feeb813ef17ffdd5a51ee0a961be26e55deff15975e0aaf85aa02`.
Boot-chain sanity still passes with `failures=0 warnings=0`, and final scoped
device state stayed shell ADB, TCP closed, boot-complete, system_server count
1, and USB ADB peripheral. No build, flash, reboot, ADB TCP, USB-role,
partition, AVB, `fstab.qcom`, userdata/metadata, vendor blob, preserved stock
image, or slot-B Recovery state changed. Do not flash `system_a` for M8.83
until a clean isolated `system.img` passes this preflight or a reviewer-approved
exception explicitly accepts the mixed dirty/stale-image risk. See
`device/lenovo/TB321FU/documents/20260710_m8.89_usb_host_guard_preflight_refresh.md`.

M8.90 refreshes the current idle camera-service boundary with the existing
read-only camera health collector. `py_compile` passed. The current capture
kept slot A boot-complete with system_server count 1, shell/non-root ADB, ADB
TCP closed, Wi-Fi ON, and Bluetooth ON. PackageManager and `cmd package
has-feature` still expose camera, front camera, autofocus, flash, concurrent,
full-level, raw, manual sensor, and manual post-processing features.
`cameraserver` is running, QTI camera provider / media.camera /
media.camera.proxy / AON / offline-camera services are published, and the QTI
provider process is alive as
`/vendor/bin/hw/vendor.qti.camera.provider-service_64` under
`u:r:hal_camera_default:s0`. `dumpsys media.camera` still reports two
normal/public camera devices: device 0 back-facing, flash-capable,
orientation 90, and device 1 front-facing, no-flash, orientation 270, both
with Camera2 stream/FPS/zoom/capability/hardware-level metadata. The prior
M8.4 still image remains MediaStore-visible under `DCIM/Camera`, and the
collection-window strict camera crash/fatal/qseg filter had line count 0.
This pass did not launch a camera app, capture media, change permissions or
settings, use root, open ADB TCP, change USB role, build, flash, or touch
partitions, AVB, `fstab.qcom`, userdata/metadata, vendor blobs, preserved
stock images, or slot-B Recovery. See
`device/lenovo/TB321FU/documents/20260710_m8.90_camera_health_current_refresh.md`.

M8.91 refreshes the current awake USB-powered power/Hall/folio boundary with
the existing read-only collector. `py_compile` passed. The capture kept slot A
boot-complete with system_server count 1, shell/non-root ADB, ADB TCP closed,
Wi-Fi ON, and Bluetooth ON. PowerManager reported `mWakefulness=Awake`,
USB power, battery level 98, `mStayOn=true`, autosuspend support present, HAL
autosuspend disabled while interactive, and display suspend blocker held.
Battery service reported USB powered, charging status 2, health 2, voltage
4409 mV, and temperature 29.7 C. `tb321fu_hall_lid_bridge` remains running as
`u:r:tb321fu_hall_lid_bridge:s0`, SensorService still exposes both ROHM
`bu52053nvx` Hall sensors with the wakeup sensor active for the bridge, and
InputReader/EventHub still exposes `TB321FU Folio Lid` on `/dev/input/event10`
with `SW_LID` enabled and current pressed state none. Wi-Fi stayed connected
to `wirelesscable_24` at `192.168.200.205` with pings to `8.8.8.8` and
`google.com` at `0%` loss, Bluetooth stayed ON with zero crashes, Thermal
Status remained 0, and the strict crash/ANR filter had line count 0. This pass
did not sleep/wake the device, validate physical folio close/open, use root,
change settings, open ADB TCP, change USB role, build, flash, reboot, or touch
partitions, AVB, `fstab.qcom`, userdata/metadata, vendor blobs, preserved
stock images, or slot-B Recovery. See
`device/lenovo/TB321FU/documents/20260710_m8.91_power_hall_current_refresh.md`.

M8.92 refreshes the current idle speaker/audio/AWINIC boundary with the
existing read-only speaker-route collector. `py_compile` passed. The capture
kept slot A boot-complete with system_server count 1, shell/non-root ADB, ADB
TCP closed, Wi-Fi ON, and Bluetooth ON. Audio service publication remains
healthy for Bluetooth audio provider factory, `audio`, `media.aaudio`,
`media.audio_flinger`, and `media.audio_policy`; audioadsprpcd, sscrpcd,
adsprpcd, cdsprpcd, audioserver, and
`android.hardware.audio.service_64` remain alive. `STREAM_MUSIC` is routed to
speaker, the `AUDIO_STREAM_MUSIC` volume group records speaker index 0, and
`mMusicActiveMs=0`; AudioFlinger speaker output threads are in standby with no
active playback tracks. AudioPolicy still exposes `Speaker` and
`Speaker Safe` ports plus speaker-capable primary/deep-buffer routes with
stereo channel mask `0x0003`. Runtime modules include `aw882xx_dlkm` with use
count 2, and the AWINIC driver still binds `5-0034` and `5-0037`. The readable
runtime hashes are unchanged for `/vendor/bin/aw882xx_cali`
`43d36efe45664ba3601f6c035749746552fce54e899a5c6f995083dfadb58c9c` and
`/vendor_dlkm/lib/modules/aw882xx_dlkm.ko`
`1dd815cd42e32280b534d1cd58dc16910e1701815c81dad776589b77ddbc4e3c`;
`/vendor/firmware/aw882xx_acf.bin` remains permission-denied to shell in this
non-root pass. Wi-Fi stayed connected to `wirelesscable_24` at
`192.168.200.205`, Bluetooth stayed ON with zero crashes, WH-1000XM6 remained
bonded but disconnected, and the strict speaker/audio/AWINIC filter had line
count 0. The collector did not start playback or change volume; older 22:04
JST volume-raise events in the audio dump are historical relative to this
M8.92 read-only capture. This pass does not close physical speaker quality,
stereo separation, channel balance, long playback, or the residual
`5-0034`/GPIO120-low boundary. It did not use root, run calibration, read/write
raw I2C, toggle GPIO/reset, change settings, open ADB TCP, change USB role,
build, flash, reboot, or touch partitions, AVB, `fstab.qcom`,
userdata/metadata, vendor blobs, preserved stock images, or slot-B Recovery.
See
`device/lenovo/TB321FU/documents/20260710_m8.92_speaker_route_current_refresh.md`.

M8.93 closes the current Google Photos app-use gate as PASS based on explicit
human confirmation on 2026-07-10 JST that Google Photos works from the user
side. The supporting read-only redacting collector also passed `py_compile`,
and a host-side email-pattern grep over the artifact returned no raw email
matches. The capture kept slot A boot-complete with system_server count 1,
shell/non-root ADB, ADB TCP closed, Wi-Fi ON, and Bluetooth ON. Photos remains
Play-installed from `com.android.vending` at
`versionName=7.82.0.937646388` and alive as pid 14973. Media permissions and
appops remain suitable for current Photos browsing: `READ_MEDIA_IMAGES`,
`READ_MEDIA_VIDEO`, `READ_MEDIA_VISUAL_USER_SELECTED`, and
`ACCESS_MEDIA_LOCATION` are granted/allowed; `POST_NOTIFICATIONS`, `CAMERA`,
and `READ_MEDIA_AUDIO` remain user-choice/not-granted boundaries rather than
platform blockers. AccountManager still exposes one redacted `com.google`
account with Photos visibility `2`; ContentService has `Auto sync: u0=true`,
no active syncs, no pending syncs, and 10 periodic Google sync jobs. Recent
Google/GMS sync history is still successful for multiple authorities, with the
latest captured chromesync success at 2026-07-10 20:10:48 JST. JobScheduler
still lists `Media Cloud Providers: {0=com.google.android.apps.photos}` and
Photos schedule/timeout counters. MediaStore image/video rows, `/sdcard/DCIM`,
`/sdcard/Pictures`, and `/sdcard/Movies` remain visible; Wi-Fi stayed
connected to `wirelesscable_24`, ConnectivityService-validated, and routable
to `8.8.8.8` and `google.com` with 0% packet loss. The strict Photos
crash/ANR/process-death filter had line count 0. This pass did not launch
Photos, tap UI, dump UI hierarchy, take screenshots, change account/sync/
permission/settings state, use root, open ADB TCP, change USB role, build,
flash, reboot, or touch partitions, AVB, `fstab.qcom`, userdata/metadata,
vendor blobs, preserved stock images, or slot-B Recovery. The document
intentionally does not record private cloud content; future Photos work should
reopen only for a concrete app regression or explicit user request around
notification, camera, backup preference, or cloud-side account behavior. See
`device/lenovo/TB321FU/documents/20260710_m8.93_google_photos_sync_current_refresh.md`.

M8.94 refreshes the read-only Wi-Fi ADB transport prerequisite after M8.93.
`py_compile` passed, and the preflight path did not open raw TCP ADB or change
transport settings. The current slot-A runtime stayed boot-complete with
system_server count 1, shell/non-root USB ADB, ADB TCP closed, ADB TLS empty,
Wi-Fi ON, and Bluetooth ON. Wi-Fi remains connected to `wirelesscable_24` with
MAC `20:36:d0:4e:0f:e3` and IPv4 `192.168.200.205/24`; DHCP still comes from
`192.168.200.2` / `home-router`, gateway is `192.168.200.1`, and DNS is
`192.168.200.10` plus `192.168.200.1`. ConnectivityService keeps Wi-Fi as the
validated default network, host route/neighbor lookup still reaches the tablet
from `192.168.200.18`, and host ping to `192.168.200.205` had 0% loss.
Wireless Debugging capability probes return true, but `adb_wifi_enabled=0`,
`dumpsys adb` shows only `connected_to_adb=true`, and host TCP probes report
`192.168.200.205:37099 closed-refused` and
`192.168.200.205:5555 closed-refused`. The current reservation candidate
remains `20:36:d0:4e:0f:e3 -> 192.168.200.205`; router/DHCP reservation stays
preferred before future accessory tests consume USB ADB. Because this runtime
has `ro.adb.secure=0`, any raw TCP proof remains a deliberate short
observation lane with explicit acknowledgement, USB fallback still attached,
and immediate `adb usb` closure. See
`device/lenovo/TB321FU/documents/20260710_m8.94_wifi_adb_transport_preflight_refresh.md`.

M8.95 refreshes the current no-accessory USB/Type-C baseline with the existing
read-only accessory collector. `py_compile` passed. The current slot-A runtime
stayed boot-complete with system_server count 1, shell/non-root USB ADB, ADB
TCP closed, Wi-Fi ON, and Bluetooth ON. PackageManager still advertises
`android.hardware.usb.host` and `android.hardware.usb.accessory`, while
`com.android.future.usb.accessory` remains false. `dumpsys usb` shows the
current physical state as ADB peripheral/no-accessory: connected/configured,
`host_connected=false`, `audio_accessory_connected=false`,
`source_power=false`, `sink_power=true`, `num_connects=0`, and USB HAL AIDL
version 20. `port0` is connected as `ufp/sink/device`; `port1` is disconnected
as `none/no-power/no-data`. `/sys/class/typec` remains permission-denied to
shell, which is a valid boundary for this non-root pass. `/sys/bus/usb/devices`
is empty; `/dev/bus/usb` now exists with empty `001` and `002` bus
directories; `/dev/hidraw*` is absent; `lsusb` prints no devices; and
InputReader/EventHub show no USB mouse/HID input device. The `/dev/bus/usb`
presence differs from the older M8.66 absence, but downstream accessory
enumeration is still negative because the bus directories, sysfs, `lsusb`, and
input surfaces remain empty for USB devices. This pass did not connect or
validate a physical accessory, change USB role, open Wi-Fi ADB, run
`adb tcpip`, use root, change settings, build, flash, reboot, or touch
partitions, AVB, `fstab.qcom`, userdata/metadata, vendor blobs, preserved
stock images, or slot-B Recovery. See
`device/lenovo/TB321FU/documents/20260710_m8.95_usb_accessory_no_accessory_refresh.md`.

M8.96 extends the Wi-Fi ADB transport helper with a deterministic
`ipv4-root-proof` subcommand for the already-approved IPv4-only root ADB
observation lane. The new path remains gated by explicit flags:
`--allow-raw-tcp`, `--allow-root`, `--allow-disable-ipv6`, and
`--ack-insecure-ro-adb-secure0`; default `preflight` remains read-only, and
the older `raw-tcp-proof` remains non-root. `py_compile`, `diff --check`, and
subcommand help passed. A current proof on expected IP `192.168.200.205`
started from shell/non-root USB ADB with `service.adb.tcp.port=0`, Wi-Fi ON,
Bluetooth ON, and host probes showing `192.168.200.205:37099` and `:5555`
closed-refused. The helper temporarily restarted `adbd` as root, set/flushed
IPv6 for `all/default/wlan0`, opened raw IPv4 ADB TCP on `37099`, verified the
TCP target's `ro.boot.serialno=HA2C5K1V`, `uid=0(root)`, `root=1`,
`tcp=37099`, no `wlan0` IPv6 address lines, and `LISTEN *:37099`; the host
IPv4 TCP probe reported `open`. Cleanup then ran `adb usb`, verified
`37099 closed-refused`, ran `adb unroot`, and ended at `uid=2000(shell)`,
`root=0`, `tcp=0`, `tls=`, boot-complete, system_server count 1, Wi-Fi ON, and
Bluetooth ON. Final host probes confirmed both `37099` and `5555`
closed-refused. This is a reproducible self-closing observation-lane proof,
not a physical accessory validation and not a persistent ADB/IP setting. IPv6
remains runtime-disabled for the current IPv4-only lane as previously approved.
See
`device/lenovo/TB321FU/documents/20260710_m8.96_wifi_adb_ipv4_root_proof_helper.md`.

M8.97 builds `systemimage` from the current mixed worktree to separate the
stale-image failure from the remaining clean-isolation blockers for the M8.83
USB host-role guard. `m systemimage` completed successfully in 03:05. The
post-build preflight improved from the M8.89 five failures to two:
`flash_candidate_ready=0`, `failure_count=2`, with only
`system_core_clean` and `device_repo_image_affecting_clean` still failing.
The stale image failures are now resolved for the mixed output:
`system.img` exists with SHA-256
`403f4d15d49f92e8a8eb9aa3e11fc01ce6edba2029f3fbce87f39b7e39cb9450`, the
extracted `/system/bin/init` from `system.img` has SHA-256
`326546e2337d53c07da64c56848a53dd47e1558d190a4ebb9c3f9bfbabc7cfd8`, matches
the standalone built init hash, contains
`INIT_USB_DIRECT_MODE_PERIPHERAL_SKIP_HOST`, and is not older than the built
init. Boot-chain sanity passed with `failures=0 warnings=0`, and final scoped
device state stayed shell USB ADB, TCP closed, boot-complete, system_server
count 1, `sys.usb.config=adb`, and `sys.usb.state=adb`. This output remains
not flashable by default because the `system/core` APEX/deferred-post-mount
dirty changes and the device repo image-affecting dirty paths are still mixed
into or adjacent to the candidate. See
`device/lenovo/TB321FU/documents/20260710_m8.97_usb_host_guard_mixed_systemimage_preflight.md`.

M8.98 commits the unrelated `system/core` APEX/deferred-post-mount replay
change as its own build/static-validated lane at
`17406a39f init: replay APEX config after TB321FU data mount`. The change
adds `perform_apex_config` to the TB321FU deferred post-mount replay after
real `/data` and `/data/misc/apexdata` are available, wraps it with
`TB321FU_POST_MOUNT_APEX_CONFIG_BEGIN/DONE` bootmarks, widens the replay
`restorecon_recursive` to `/data/misc/apexdata`, and makes
`GetApexListFrom()` handle `DT_UNKNOWN` real directories via
`fstatat(..., AT_SYMLINK_NOFOLLOW)` while preserving symlink-skip semantics.
Validation passed for `check_boot_chain.py --checks all`, `git diff --check`,
`m systemimage` from the same source diff, and `m init CtsInitTestCases`.
External read-only review classified the change as coherent and separate from
M8.83, with the explicit caveat that runtime is unvalidated. This removes the
`system/core` source dirty blocker from the M8.97 state, but it does not make
the mixed `system.img` flashable: the device repo still has image-affecting
dirty paths, and APEX replay needs a clean system flash/boot gate before being
trusted. See
`device/lenovo/TB321FU/documents/20260710_m8.98_apex_postmount_replay_candidate.md`.

M8.99 fixes the USB host-guard image preflight's `system/core` commit check
after M8.98. The M8.83 guard commit `011eba2d1 init: guard TB321FU USB
peripheral force in host role` is now an ancestor of HEAD rather than HEAD
itself, so `tb321fu_usb_host_guard_image_preflight.py` now checks required
commit ancestry instead of exact HEAD prefix. The old
`--expected-system-core-commit` argument remains as a compatibility alias for
`--required-system-core-commit`. `py_compile` and `git diff --check` passed.
A post-fix read-only preflight reduced the current M8.83 flash-candidate
failures from two to one: `system_core_required_commit`, `system_core_clean`,
the marker-positive built/extracted init, image freshness, and boot-chain
checks all pass; only `device_repo_image_affecting_clean` remains failing.
This did not build, flash, reboot, open Wi-Fi ADB, change USB role, or touch
safe-path state. See
`device/lenovo/TB321FU/documents/20260710_m8.99_usb_host_guard_preflight_ancestry.md`.

M8.100 hardens the same preflight against protected AVB/pvmfw/DLKM topology
mixing. The tool now fails `protected_avb_dlkm_topology_absent` if the M8.83
USB host-role candidate contains current parked markers such as pvmfw AVB
footer wiring, pvmfw in `BOARD_AVB_VBMETA_SYSTEM`,
`BOARD_PVMFWIMAGE_PARTITION_SIZE`, `BOARD_PREBUILT_SYSTEM_DLKMIMAGE`,
`BOARD_PREBUILT_VENDOR_DLKMIMAGE`, or the three current pvmfw/system_dlkm/
vendor_dlkm prebuilt images. A post-change preflight correctly stays
`flash_candidate_ready=0`: system/core ancestry, cleanliness, init marker,
image freshness, and boot-chain checks pass, while
`device_repo_image_affecting_clean` and
`protected_avb_dlkm_topology_absent` fail. Claude read-only ToDo ordering
review agreed that AVB/pvmfw/DLKM should be parked behind explicit review and
kept out of M8.83, camera/DSP/sensor work should be separate, and sepolicy /
CDSP ordering needs individual review. M8.100 did not move, stash, revert, or
commit the existing mixed image-affecting dirty changes. See
`device/lenovo/TB321FU/documents/20260710_m8.100_usb_host_guard_protected_topology.md`.

M8.101 completes a read-only synthesis of the existing M8.35/M8.81/M8.82
external-accessory evidence. Across direct USB-C audio, reversed USB-C audio,
Apple adapter HID mouse, and Apple adapter mass-storage attempts, Type-C/UCSI
repeatedly reaches HOST, xHCI starts, and only Linux root hubs
`1d6b:0002` / `1d6b:0003` appear before `HOST -> DEVICE`,
xHCI bus deregistration, and `INIT_USB_DIRECT_MODE_PERIPHERAL_SET` in the same
collapse window. A host search found no downstream `idVendor=` entries beyond
the root hubs in those four physical-accessory logs. The later mass-storage LED
live recheck still ended at `port0` `ufp/sink/device`,
`UsbHostManager num_connects=0`, no public vold disk, no downstream USB
descriptors, and no removable external block device, while class-driver module
entries for `snd-usb-audio`, `usbhid`, and `usb-storage` existed. This keeps
the strongest current boundary below app/InputReader/AudioPolicy/vold and
prioritizes USB role/controller lifetime. It is not proof that init peripheral
forcing is the sole root cause, but it makes the existing M8.83 host-role guard
the correct first runtime validation branch after source isolation. M8.101 made
no state-changing runtime, source, build, flash, transport, partition, AVB,
`fstab.qcom`, userdata/metadata, vendor blob, or slot-B Recovery change; a
final scoped read-only health check observed shell ADB, Wi-Fi enabled, and
Bluetooth ON with zero crashes. See
`device/lenovo/TB321FU/documents/20260711_m8.101_usb_host_layer_synthesis.md`.

M8.102 updates the AWINIC runtime collector with an explicit
`--allow-debugfs-mount-ro` option gated by `--allow-root`, then uses it for a
current LineageOS read-only GPIO level refresh. The tool records debugfs mount
state, mounts debugfs read-only only if absent, captures the existing
GPIO/pinctrl views, and unmounts debugfs again if the tool mounted it. The run
started from shell adbd, temporarily used root adbd, and restored shell adbd;
debugfs was absent before and after the run. Current evidence reproduces the
speaker reset asymmetry: `5-0034` and `5-0037` still bind to
`aw882xx_smartpa`, GPIO120/GPIO128 are both AWINIC-owned
`"aw882xx_rst"` active-high outputs, debugfs shows `gpio120 : out low` and
`gpio128 : out high`, and pinctrl shows both GPIO120/GPIO128 mux-unclaimed.
The focused kernel log ring again contains `5-0034` I2C `-107` and
`aw882xx_start_pa: start failed` evidence, but the run did not deliberately
start playback or change volume, so those lines are current failure evidence
only, not a playback-quality result. M8.102 made no GPIO writes/exports, raw
I2C access, AWINIC `rw` sysfs access, calibration run, build, flash, reboot,
USB-role, partition, AVB, `fstab.qcom`, userdata/metadata, vendor blob, or
slot-B Recovery change. See
`device/lenovo/TB321FU/documents/20260711_m8.102_awinic_gpio_level_collector.md`.

M8.103 refreshes the current Bluetooth/advanced-audio boundary after the M8.102
temporary root/debugfs AWINIC capture. The existing read-only Bluetooth
collector keeps slot A boot-complete with shell ADB, Wi-Fi ON, and Bluetooth
ON. Bluetooth remains enabled and crash-free with A2DP offload advertisement
enabled. WH-1000XM6 remains bonded with A2DP/HEADSET/HID_HOST policy `100` and
optional codec support enabled, but it is still not actively connected:
`ConnectionState: STATE_DISCONNECTED`, A2DP/HFP connected counts `0`,
`mActiveDevice: null`, `WH-1000XM6: NotConnected`, and `Offload started
handle: 0`. LDAC/AAC/aptX/aptX HD/SBC capability advertisement and AudioPolicy
BT A2DP encoded formats remain present. Dolby/DAX/DMS/DVS runtime evidence
remains negative except for non-feature files
`/vendor/lib64/libdolbyottcameracontrol.so` and
`/system_ext/usr/share/vim/syntax/dax.vim`. The collection-window strict
Bluetooth/audio filter was empty, and Wi-Fi pings to `8.8.8.8` and
`google.com` had `0%` loss. M8.103 did not enable/disable Bluetooth, initiate
connection, start playback, change volume/settings, use root, open ADB TCP,
change USB role, build, flash, reboot, or touch partitions, AVB, `fstab.qcom`,
userdata/metadata, vendor blobs, or slot-B Recovery. See
`device/lenovo/TB321FU/documents/20260711_m8.103_bluetooth_current_after_awinic_debugfs.md`.

M8.108 validates a narrow tracefs GPIO/I2C observation path and applies it to
the camera-open path. The run temporarily enabled tracefs filters for
GPIO120/GPIO128 value/direction events and I2C bus 5 address `0x34`/`0x37`
events, briefly launched Aperture, then force-stopped Aperture and restored
HOME. Filter configuration succeeded, but the filtered trace buffer stayed
empty (`entries-in-buffer/entries-written: 0/0`). This means the current
camera-open path did not write GPIO120/GPIO128 or issue I2C traffic to AWINIC
`5-0034`/`5-0037` during that window. Tracefs tracing/events were disabled,
filters cleared to `none`, the trace buffer cleared, and adbd restored to
shell/non-root with TCP ADB closed. This does not exercise speaker playback,
but it provides the bounded tracefs pattern for a later speaker-start trace.
See
`device/lenovo/TB321FU/documents/20260711_m8.108_tracefs_gpio_i2c_camera.md`.

M8.107 briefly launched Aperture to test whether current camera open causes
CCI2 or camera pinctrl to claim AWINIC GPIO120. With
`org.lineageos.aperture/.CameraActivity` foregrounded and camera services
active, debugfs pinmux showed CCI0 using GPIO113/GPIO114 plus primary camera
GPIO11/GPIO100, and CCI1 using GPIO117/GPIO118. GPIO119 was owned by `4-005b`
as a GPIO. GPIO120 and GPIO128 both remained `(MUX UNCLAIMED)`, and GPIO debugfs
still showed `gpio120 : out low` / `gpio128 : out high`. Aperture was
force-stopped and HOME restored after the capture. The run mounted debugfs
read-only only during the camera-open capture and ended shell/non-root with TCP
ADB closed and debugfs unmounted. M8.107 makes the CCI2/GPIO120 static overlap
even less likely as the current Lineage camera-open explanation for AWINIC
GPIO120 low. See
`device/lenovo/TB321FU/documents/20260711_m8.107_camera_open_gpio120_pinctrl.md`.

M8.106 checks the live-FDT CCI2/GPIO120 static overlap against current runtime
debugfs pinctrl. The live FDT does define `qcom,cci2@ac17000` M1 pinctrl
states using `cci_i2c_scl5` on GPIO120, and CCI2 is bound at runtime. However,
the completed read-only capture shows current pinmux ownership only for CCI0
GPIO115/GPIO116 and CCI1 GPIO117/GPIO118; GPIO120 and GPIO128 both remain
`(MUX UNCLAIMED)`. GPIO debugfs still shows `gpio120 : out low` and
`gpio128 : out high`. This keeps CCI2 as a static overlap to remember, but not
as the current owner holding AWINIC reset GPIO120 low. A first capture attempt
aborted after `adb root` because a zero-line debugfs mount grep was treated as
fatal; TCP ADB stayed closed, debugfs was not mounted, and shell adbd was
immediately restored before the completed rerun. The completed run mounted
debugfs read-only only for capture and ended shell/non-root with TCP ADB
closed and debugfs unmounted. See
`device/lenovo/TB321FU/documents/20260711_m8.106_awinic_gpio120_cci2_pinctrl.md`.

M8.112 checks the current AWINIC cold boot/probe evidence boundary without
rebooting, rebinding, unloading modules, or writing GPIO/I2C state. Current
root/debugfs capture still shows both AWINIC nodes bound and both reset lines
requested as `"aw882xx_rst"` active-high outputs, with GPIO120 `out low`,
GPIO128 `out high`, and both pins mux-unclaimed. Retained buffers have no
cold-probe `aw882xx_i2c_probe()`, `aw882xx_hw_reset()`, reset-gpio/one_rst
parsing, chip-id, or device-init lines; they only retain prior speaker-start
era `5-0034` I2C `-107` failures and no retained `5-0037` `-107` failure.
Source review confirms cold probe calls parse-DT, GPIO request,
`aw882xx_hw_reset()`, chip-id read, init, IRQ, and codec registration, but
`one_rst_dts[]`, `one_rst_request[]`, and `one_rst_hw[]` are module-static
globals not cleared by `aw882xx_i2c_remove()`. A post-boot sysfs unbind/bind is
therefore not cold-probe proof and was not run. M8.112 made no reboot,
source/build/flash, TCP ADB, module unload/reload, I2C unbind/bind,
GPIO/export/write, AWINIC `rw` sysfs, raw I2C, calibration, playback, volume,
USB-role, partition, AVB, `fstab.qcom`, userdata/metadata, vendor blob, or
slot-B Recovery change. See
`device/lenovo/TB321FU/documents/20260711_m8.112_awinic_boot_probe_retention_boundary.md`.

M8.111 closes the current static AWINIC supply/enable branch for the residual
speaker problem. The reviewed AWINIC reference source, stock module strings,
live merged FDT, and active current/built/stock DTBO nodes do not expose an
AWINIC Linux regulator, `*-supply`, `vdd`, `vcc`, or `enable-gpio` hook. The
source and module do include `power_supply_get_by_name` /
`power_supply_get_property`, but only through the AWINIC monitor path rather
than a PA rail enable path. This does not prove a physical board-level supply
asymmetry is impossible, but it does make an AWINIC supply DT patch an
unsupported next default branch. M8.111 made no source/build/flash/reboot/root,
USB-role, partition, AVB, `fstab.qcom`, userdata/metadata, vendor blob, module
state, or slot-B Recovery change. See
`device/lenovo/TB321FU/documents/20260711_m8.111_awinic_supply_enable_static_boundary.md`.

M8.105 extends the AWINIC static/runtime collectors and closes the current
non-mutating static/blob-selection branch for the residual speaker problem.
Current, built, stock ZUX, and stock ZUI DTBO AWINIC nodes are equivalent for
the active two-speaker entry; the built `vendor_boot` base DTB matches stock
ZUI; and the live merged FDT maps `5-0034` to GPIO120 and `5-0037` to GPIO128
as expected. Runtime ACF is the ROW/ZUX `e68eaaa7...` file, while stock ZUI ACF
differs; runtime `aw882xx_dlkm.ko` matches stock ROW. The current runtime still
shows both AWINIC I2C nodes bound and both reset lines requested as
`"aw882xx_rst"` active-high outputs, but GPIO120 remains `out low` while
GPIO128 remains `out high`; pinctrl reports both mux-unclaimed. The live
AWINIC nodes do not expose explicit `*-supply` regulator properties, and the
focused regulator capture does not show an AWINIC-named consumer; this does not
prove the physical `0x34` rail is healthy. Claude read-only review agreed to
defer both the stock ZUI ACF branch and module/vendor_dlkm swap because the
observed failure is below ACF tuning and channel 1 already works with the
current module. M8.105 made no GPIO writes/exports, raw I2C access, AWINIC
`rw` sysfs access, calibration run, playback/volume change, build, flash,
reboot, USB-role, partition, AVB, `fstab.qcom`, userdata/metadata, vendor blob,
or slot-B Recovery change. See
`device/lenovo/TB321FU/documents/20260711_m8.105_awinic_static_acf_gpio_boundary.md`.

M8.104 cleanly isolates, preflights, flashes, and boots the M8.83 USB
host-role guard as a `system_a`-only runtime branch. The previous mixed
device dirty state was parked in a stash, the minimal build-unblock commit
`28b0c4e device: use stock sound trigger prebuilt` was made, `m systemimage`
produced `system.img` SHA-256
`cca614f5d5f23d2594d771de91fdb0d69bfdb571aab531b3120f9fe709e86742`, and the
clean preflight reported `flash_candidate_ready=1` / `failure_count=0`.
`tools/tb321fu/check_boot_chain.py --checks all` passed with zero failures and
warnings; the image-extracted `/system/bin/init` hash
`326546e2337d53c07da64c56848a53dd47e1558d190a4ebb9c3f9bfbabc7cfd8` matched the
built init and contains `INIT_USB_DIRECT_MODE_PERIPHERAL_SKIP_HOST`. Only
active-slot `system_a` was flashed; slot A returned to ADB at 55 seconds and
boot-complete with system_server count 1, verified boot orange, Wi-Fi
connected to `wirelesscable_24` at `192.168.200.205`, and the runtime init hash
and marker verified under root. A temporary approved IPv4-only root Wi-Fi ADB
observation lane was opened on `192.168.200.205:37099` with IPv6
disabled/flushed for `all/default/wlan0`. No physical accessory event arrived
during the bounded wait, so the lane was closed: final state is shell/non-root
USB ADB, `service.adb.tcp.port=0`, and host probes show `37099` and `5555`
closed. The current post-flash no-accessory baseline was captured while port0
still had the USB ADB cable: USB host/accessory features are true, but
`UsbHostManager num_connects=0`, `/sys/bus/usb/devices` is empty,
`/dev/bus/usb` and `/dev/hidraw*` are absent, and no USB input device is
present. `INIT_USB_DIRECT_MODE_PERIPHERAL_SET` in that baseline is expected
for USB ADB device-role operation; the real gate is to reopen the short-lived
Wi-Fi ADB lane when the user is ready for the physical swap to Apple USB-C
adapter plus HID mouse. No boot,
init_boot, vendor_boot, dtbo, vbmeta, vbmeta_system, vendor, product,
system_ext, odm, DLKM, pvmfw, userdata, metadata, `fstab.qcom`, AVB topology,
slot layout, preserved stock image, or slot-B Recovery change was made. See
`device/lenovo/TB321FU/documents/20260711_m8.104_usb_host_guard_clean_flash.md`.

Next speaker work should stay on the M8.137 UCSI collision. The remaining
engineering question is no longer which post-probe software actor lowers
GPIO120: the trace identifies the Kirby UCSI hardcoded global-GPIO write. The
exact-r487 unchanged-source host control and running-GKI/BTF classification are
now complete in M8.140-M8.141. The next gate is not another host ABI build: it
is active-manifest ownership of the clean source pin, a TB321FU-owned module
build/override, reviewed matching `vendor_boot_a`/`vbmeta_a` packaging with
byte-for-byte failback, and a device runtime test of the unchanged control.
Only after that positive control should a single-variable counterfactual
prevent the unsupported literal-359 access without removing the C1/C2 state
exports. The actual DP/DM mux pin must be established before a
descriptor-backed DT property is added. Acceptance must cover both AWINIC
channels and both USB-C ports. Do not spend the next speaker iteration on more
observation-only boot traces, broad audio properties, ACF or AWINIC module
swaps, AWINIC supply properties, post-boot unbind/rebind, moving the AWINIC
reset DT pin, guessing another global GPIO, or forcing GPIO120 high.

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
- `device/lenovo/TB321FU/documents/20260710_m8.15_speaker_awinic_i2c_narrow.md`
- `device/lenovo/TB321FU/documents/20260710_m8.16_wifi_transient_disabled_recovery.md`
- `device/lenovo/TB321FU/documents/20260710_m8.71_aw882xx_cali_boundary.md`
- `device/lenovo/TB321FU/documents/20260710_m8.72_codec_matrix_tool.md`
- `device/lenovo/TB321FU/documents/20260710_m8.73_google_photos_health_collector.md`
- `device/lenovo/TB321FU/documents/20260710_m8.74_power_hall_collector.md`
- `device/lenovo/TB321FU/documents/20260710_m8.75_google_photos_passive_watch.md`
- `device/lenovo/TB321FU/documents/20260710_m8.76_camera_health_collector.md`
- `device/lenovo/TB321FU/documents/20260710_m8.77_speaker_route_collector.md`
- `device/lenovo/TB321FU/documents/20260710_m8.78_bluetooth_audio_collector.md`
- `device/lenovo/TB321FU/documents/20260710_m8.79_wifi_adb_transport_preflight.md`
- `device/lenovo/TB321FU/documents/20260710_m8.80_awinic_static_collector.md`
- `device/lenovo/TB321FU/documents/20260710_m8.81_wifi_adb_external_accessories.md`
- `device/lenovo/TB321FU/documents/20260710_m8.82_usb_peripheral_force_boundary.md`
- `device/lenovo/TB321FU/documents/20260710_m8.83_usb_direct_host_guard_build.md`
- `device/lenovo/TB321FU/documents/20260710_m8.84_awinic_runtime_collector.md`
- `device/lenovo/TB321FU/documents/20260710_m8.85_usb_host_guard_image_preflight.md`
- `device/lenovo/TB321FU/documents/20260710_m8.86_google_photos_sync_account_collector.md`
- `device/lenovo/TB321FU/documents/20260710_m8.87_awinic_reset_code_analysis.md`
- `device/lenovo/TB321FU/documents/20260710_m8.88_bluetooth_advanced_audio_current_refresh.md`
- `device/lenovo/TB321FU/documents/20260710_m8.89_usb_host_guard_preflight_refresh.md`
- `device/lenovo/TB321FU/documents/20260710_m8.90_camera_health_current_refresh.md`
- `device/lenovo/TB321FU/documents/20260710_m8.91_power_hall_current_refresh.md`
- `device/lenovo/TB321FU/documents/20260710_m8.92_speaker_route_current_refresh.md`
- `device/lenovo/TB321FU/documents/20260710_m8.93_google_photos_sync_current_refresh.md`
- `device/lenovo/TB321FU/documents/20260710_m8.94_wifi_adb_transport_preflight_refresh.md`
- `device/lenovo/TB321FU/documents/20260710_m8.95_usb_accessory_no_accessory_refresh.md`
- `device/lenovo/TB321FU/documents/20260710_m8.96_wifi_adb_ipv4_root_proof_helper.md`
- `device/lenovo/TB321FU/documents/20260710_m8.97_usb_host_guard_mixed_systemimage_preflight.md`
- `device/lenovo/TB321FU/documents/20260710_m8.98_apex_postmount_replay_candidate.md`
- `device/lenovo/TB321FU/documents/20260710_m8.99_usb_host_guard_preflight_ancestry.md`
- `device/lenovo/TB321FU/documents/20260710_m8.100_usb_host_guard_protected_topology.md`
- `device/lenovo/TB321FU/documents/20260711_m8.101_usb_host_layer_synthesis.md`
- `device/lenovo/TB321FU/documents/20260711_m8.102_awinic_gpio_level_collector.md`
- `device/lenovo/TB321FU/documents/20260711_m8.103_bluetooth_current_after_awinic_debugfs.md`
- `device/lenovo/TB321FU/documents/20260711_m8.104_usb_host_guard_clean_flash.md`
- `device/lenovo/TB321FU/documents/20260711_m8.105_awinic_static_acf_gpio_boundary.md`
- `device/lenovo/TB321FU/documents/20260711_m8.106_awinic_gpio120_cci2_pinctrl.md`
- `device/lenovo/TB321FU/documents/20260711_m8.107_camera_open_gpio120_pinctrl.md`
- `device/lenovo/TB321FU/documents/20260711_m8.108_tracefs_gpio_i2c_camera.md`
- `device/lenovo/TB321FU/documents/20260711_m8.109_awinic_speaker_start_trace.md`
- `device/lenovo/TB321FU/documents/20260711_m8.110_awinic_speaker_kprobe_boundary.md`
- `device/lenovo/TB321FU/documents/20260711_m8.111_awinic_supply_enable_static_boundary.md`
- `device/lenovo/TB321FU/documents/20260711_m8.112_awinic_boot_probe_retention_boundary.md`
- `device/lenovo/TB321FU/documents/20260711_m8.113_awinic_cold_probe_trace_boundary.md`
- `device/lenovo/TB321FU/documents/20260711_m8.114_awinic_trace_hook_removed_vendor.md`
- `device/lenovo/TB321FU/documents/20260711_m8.115_awinic_bus4_speaker_start_trace.md`
- `device/lenovo/TB321FU/documents/20260711_m8.116_awinic_hookfree_reboot_coldprobe.md`
- `device/lenovo/TB321FU/documents/20260711_m8.117_awinic_autobus_speaker_trace_tool.md`
- `device/lenovo/TB321FU/documents/20260711_m8.118_awinic_module_kprobe_boot_hook_boundary.md`
- `device/lenovo/TB321FU/documents/20260711_m8.120_wifi_adb_hid_observation_window.md`
- `device/lenovo/TB321FU/documents/20260711_m8.121_awinic_5_0034_unbind_hang_boundary.md`
- `device/lenovo/TB321FU/documents/20260711_m8.122_awinic_remove_path_static_boundary.md`
- `device/lenovo/TB321FU/documents/20260711_m8.123_usb_accessory_wifi_watch_tool.md`
- `device/lenovo/TB321FU/documents/20260711_m8.126_c2audio_default2_publication.md`
- `device/lenovo/TB321FU/documents/20260711_m8.135_awinic_cold_probe_trace.md`
- `device/lenovo/TB321FU/documents/20260711_m8.137_awinic_ucsi_gpio120_actor.md`
- `device/lenovo/TB321FU/documents/20260711_m8.138_awinic_ucsi_trace_cleanup.md`
- `device/lenovo/TB321FU/documents/20260711_m8.139_ucsi_module_build_ownership_boundary.md`
- `device/lenovo/TB321FU/documents/20260711_m8.140_ucsi_r487_unchanged_source_control.md`
- `device/lenovo/TB321FU/documents/20260711_m8.141_ucsi_gki_btf_boundary.md`
