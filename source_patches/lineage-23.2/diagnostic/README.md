# TB321FU diagnostic source patches

Patches in this directory are excluded from the production
`manifest.tsv` and from `tb321fu_source_patch_stack.sh`.

Apply one only for a bounded investigation, record the exact candidate and
runtime evidence, and reverse it before producing a normal build.

Current archive:

- `060-frameworks_base_audio_soundtrigger_bringup_bypasses.patch`: exact
  pre-M9.558 framework patch with the old AudioService, audio-policy, background
  user sound, and SoundTrigger boot bypasses. Every bypass was gated on
  `ro.product.device=TB321FU`; the official identity has returned `kirby` since
  M9.416, so accepted Kirby runtime evidence already ran without them.
  Production 060 retains only three BP4A APEX test min-SDK corrections.
- `010-bootable_recovery_qti_drm_file_trace.patch`: exact pre-M9.555 QTI
  Recovery minui patch with `/tmp/tb321fu_qti_drm_status` file output and
  success-path plane/blank/framebuffer update traces. Production 010 retains
  the functional compatible-plane selection, split geometry, and atomic
  commit fixes without persistent or per-frame diagnostics.
- `070-frameworks_native_full_trace.patch`: pre-M9.539 SurfaceFlinger
  client-target, validate, and present-or-validate trace branches. The
  production patch retains the protected-video and composer compatibility
  paths but excludes these per-frame diagnostics.
- `090-hardware_qcom-caf_sm8650_display_full_trace.patch`: pre-M9.541 QTI
  display patch containing prepare/buffer/client-target/commit/split traces,
  per-frame PowerOn/secure-exit logs, and the disabled GPU-only, RGB hint,
  pair/anchor/band, zero-attempt, resource-fallback, identity-transform, and
  force-full-prepare comparison paths. Production 090 retains the active
  client-target split, secure-exit, bounded PowerOn guard, protected-video,
  and present-fence behavior.
- `120-system_core_full_bringup_trace.patch`: exact pre-M9.542 `system/core`
  patch with the complete rawdump/bootmark lifecycle instrumentation, early
  metadata tombstone redirection, ADB transport marker/panic actions, and
  service/action/reboot/ueventd call-site probes. Production 120 first removes
  the unambiguous peripheral call sites while preserving deferred-data, FBE,
  classpath replay, class start, KeyMint sequencing, and USB control behavior.
  M9.543 additionally restores `fs_mgr.cpp`, `first_stage_init.cpp`, and
  `selinux.cpp` to base while retaining functional logical-mapping and
  mount-namespace changes in their separate files. M9.544 then removes the
  trace portions from those two retained mount files, leaving only the
  logical-map, metadata-failure, and namespace-root behavior. M9.545 removes
  the APEX/namespace exec probes, boot markers, and boot-property-selected
  BPF/KeyMint bypasses from `builtins.cpp`, retaining only deferred-data/FBE
  and USB compatibility behavior. M9.546 removes the matching passive marker,
  persistent metadata-trace, and background stall-watcher actions from the
  production platform and device init rc paths.
- `120-system_core_service_full_trace.patch`: exact pre-M9.547
  `init/service.cpp` and `service.h` branch with APEX/adbd/KeyMint/ueventd
  lifecycle tracing, proc/fd/syscall/Binder watchers, rawdump collectors,
  panic injection, and boot-property-selected exec/linker comparison paths.
  Production uses the recorded LineageOS service implementation.
- `120-system_core_init_full_usb_rawdump.patch`: exact pre-M9.548
  `init/init.cpp` and `init.h` branch with USB enumeration polling/rebind,
  persistent boot/rawdump collection, proc/fd/syscall watchers, panic
  injection, and boot-property-selected exec experiments. Production uses the
  recorded LineageOS init main-loop implementation.
- `120-system_core_util_property_full_rawdump.patch`: exact pre-M9.548
  `init/util.cpp`, `util.h`, and `property_service.cpp` rawdump marker maps,
  persistent trace helpers, and property trace hooks. Production uses the
  recorded LineageOS implementations.
- `130-system_vold.patch`: historical KeyMint, FBE, rawdump, metadata, and
  `vdc` timing probes. It also contains two unused `vdc volume` convenience
  commands. No production consumer was found when it was retired at M9.537.
