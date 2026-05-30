# TB321FU M2a TB321FU-specific hunk classification

Date: 2026-05-24

Target device: Lenovo TB321FU (`kirby`)

Required serial: `HA2C5K1V`

## Result

M2a is complete.

Verdict:

```text
TB321FU-specific hunks are classified as LB / DX / BP; no source behavior was changed.
```

M2a is a paper classification gate only. It did not build, flash, change slots,
touch userdata/metadata, touch fstab, touch AVB, or modify boot-chain topology.

## Classification keys

| Key | Meaning | M2b handling |
|---|---|---|
| `LB` | Load-bearing for the current M1/M1.1 boot path. Removal is expected to break normal boot, ADB transport, `/data`, or framework boot completion. | Do not remove in M2b unless a replacement path is proven in the same batch. |
| `DX` | Diagnostic-only instrumentation or evidence capture. | M2b may remove or gate by coherent subsystem batch after preserving enough evidence. |
| `BP` | Bypass, temporary compatibility path, or safety/failback divergence. | Do not treat as general cleanup. Removal belongs to M3 or later with focused validation. |

Hard rule inherited from the post-M1 milestone map and reaffirmed after M3:

```text
gatekeeperd post-mount replay and TB321FU post-mount skeleton dirs are LB until
M3.2 proves the real KeyMint/FBE path on a transport-preserving lane.
```

## Evidence directory

Persistent artifact directory:

```text
/home/romanov/.copilot/session-state/882a75e5-bf85-4c59-9caf-8788633d2130/files/m2a_classification_20260524-175402
```

Important inventory files:

```text
tb321fu_commits_by_repo.txt
changed_files_by_tb_commits_filtered.txt
diff_system_core_dd7aa146b9d3___dd7aa146b9d3.patch
diff_system_core_52211b176c63___52211b176c63.patch
diff_packages_modules_adb_400767e5458e___400767e5458e.patch
diff_packages_modules_adb_848ca5f899d2___848ca5f899d2.patch
diff_system_security_322c25be4299___322c25be4299.patch
diff_system_vold_0cb05071f8c2___0cb05071f8c2.patch
diff_frameworks_base_7f4379811496___7f4379811496.patch
diff_frameworks_native_3623403aee87___3623403aee87.patch
diff_vendor_lenovo_TB321FU_cd00b8a99627___cd00b8a99627.patch
```

## Classification table

| Repo | Hunk group | Class | Rationale | Removal owner / milestone | Do-not-remove condition |
|---|---|---:|---|---|---|
| `system/core` | `rootdir/init.rc` deferred late mount trigger path: USB/ADB-bound trigger, `tb321fu-deferred-late-mount`, early/late `mount_all`, security-service start order, keystore2 single start, and post-mount continuation | `LB` | Current M1 boot depends on deferring real late mount until USB/ADB is stable, then replaying the late-mount sequence in a deterministic order. Removing this path risks losing `/data`, framework boot, or transport. | M3.2/M4 after the standard mount path is restored or a cleaner device-local replacement is proven | `sys.boot_completed=1`, `/data` on dm, root/non-root ADB transport, keystore2/vold, and framework GateKeeper must all remain healthy without the deferred path. |
| `system/core` | `rootdir/init.rc` post-mount data-prep replay: `/data` ownership, `installkey`, `/data/misc/*`, fresh-data skeleton dirs (`/data/misc/adb`, `/data/misc/apexdata/com.android.tethering`, `/data/misc/apexdata/com.android.tethering/netstats`, `/data/misc/bootstat`, `/data/misc/user`), `keystore.boot_level`, `vdc keymaster earlyBootEnded`, classpath replay, ART boot, odsign, class starts, and composer restart | `LB` | Standard `post-fs-data` ran before real `/data` in the TB321FU path. The replay supplies responsibilities needed before zygote/system_server. M3 proved the fresh-data skeleton dirs are required after Stock ROM to LineageOS recovery. | M3.2/M4 in small batches after real FBE/keymint ordering is fixed | Do not remove while the deferred mount path is active and standard post-fs-data has not been proven to run against real `/data`. The listed skeleton dirs are LB until an equivalent fresh-data boot reaches `sys.boot_completed=1` without replay. |
| `system/core` | `gatekeeperd/gatekeeperd.rc` disabled service plus explicit post-mount `start gatekeeperd` | `LB` | This is the final M1 load-bearing fix. It creates the framework GateKeeper service bridge after real `/data` exists. The `disabled` service declaration and post-mount start are a paired hunk. | M3.2/M4 only after real KeyMint/FBE path proves it redundant | `android.service.gatekeeper.IGateKeeperService` must be present and system_server must not crash at GateKeeper initialization without the replay. Remove only as a coupled pair; dropping one side can either prevent gatekeeperd from starting or restart the pre-real-`/data` failure mode. |
| `system/core` | USB direct bind, controller backfill, FFS-ready latching, and deferred-late-mount queue logic in `init/init.cpp` | `LB` | This logic turns USB/ADB readiness into the safe trigger for the current boot path. It is coupled to transport preservation and deferred late mount. | M4 after M3.2, or earlier only with a reviewer-approved replacement transport/mount trigger | Do not remove if boot still depends on USB-bound gating to reach real `/data`. |
| `packages/modules/adb` | `daemon/usb_ffs.cpp` moving `sys.usb.ffs.ready=1` until after bulk endpoints open | `LB` | Prevents init from trusting descriptor-only readiness; the current deferred mount path requires real ADB transport readiness. | M4 after M3.2 and USB bring-up normalization | Do not remove if `sys.usb.ffs.ready` is still used as a gate for deferred mount or transport preservation. |
| `packages/modules/adb` | `root/adbroot_service.cpp` default-enabling ADB root from `persist.service.adb.enable=1` on debuggable builds | `BP` | This is the G-ROOT capability bypass for an unusable Settings UI. It intentionally changes default root policy, but remains debuggable-gated and preserves `/data/adbroot/enabled` override. | M5c/G-ROOT cleanup after Settings UI or another supported root-toggle path is reliable | M5c source/build cleanup removed this on 2026-05-30; do not treat it as runtime-retired until an operator can regain `adb root` through Settings or `/data/adbroot/enabled` without losing transport. |
| `system/core` | `init/builtins.cpp` TB321FU `init_user0` failure handling that suppresses recovery reboot and records `sys.tb321fu.init_user0_failed` | `BP` | This keeps the device in a debuggable state when user-0/FBE work fails. It is not a final behavior. Removal restores the stock recovery-on-`init_user0`-failure mode, which changes failure-mode transport and recovery behavior. | M3.2/M4 after FBE/user-0 path is fixed, with reviewer sign-off | Do not remove while `init_user0` can still fail on the current path and trigger recovery reboot before evidence capture. Revalidate that the operator intentionally wants the restored recovery-bounce behavior for regression cases. |
| `system/core` | `init/builtins.cpp` optional debug skips for `vdc keymaster earlyBootEnded`, keystore module wait, and bpfloader | `BP` | These are temporary bring-up bypass hooks around KeyMint/FBE/module-hash boot ordering. M3 tried removing the two KeyMint/FBE skips together and closed negative/failback after transport-silent boot. | M3.2 for one-gate-at-a-time KeyMint/FBE diagnosis, M4 for remaining init cleanup | Do not remove until the underlying real path is validated with the bypass disabled on a transport-preserving lane. |
| `frameworks/base` | AudioService / AudioDeviceBroker / BackgroundUserSoundNotifier early Audio HAL and audio-policy skips | `BP` | These avoid early synchronous Audio HAL/policy interactions during boot. They trade functionality for boot progress. | M5b audio bring-up cleanup | M5b source/build cleanup removed this on 2026-05-30; do not treat it as runtime-retired until audio policy/HAL calls are proven non-blocking and non-crashing during boot and audioserver restart. |
| `frameworks/base` | SystemServer skipping SoundTrigger services and DefaultHalFactory no-op capture-state notifier | `BP` | SoundTrigger startup is bypassed to keep framework boot progressing while the audio path is incomplete. | M5b audio/soundtrigger cleanup | M5b source/build cleanup removed this on 2026-05-30; do not treat it as runtime-retired until soundtrigger HAL/service startup is proven safe. |
| `frameworks/native` | `surfaceflinger.rc` adding `interface aidl SurfaceFlingerAIDL` | `LB` | This is service registration/compatibility wiring, not instrumentation. Removing it risks framework/display service lookup regressions. | M4 after M3.2 only if a stock/Lineage-equivalent declaration supersedes it | Do not remove while display/framework boot depends on the AIDL service declaration. |
| `vendor/lenovo/TB321FU` | Proprietary display stack wiring: stock display mapper/mapperextensions/config/demura/composer modules, composer init/manifest, allocator init/manifest, stock DRM/SDM libraries, and graphics firmware additions | `LB` | These are functional vendor compatibility shims and blobs used by the current boot/display stack. | Later display bring-up, not M2b instrumentation cleanup | Do not remove unless a replacement display stack is proven to boot and render. |
| `vendor/lenovo/TB321FU` | KeyMint/GateKeeper/QSEE/SPU proprietary service and library wiring: Lenovo V2/V3 KeyMint blobs, QTI/SPU keymint/gatekeeper services, SPU support libraries, qseecomd wiring | `LB` | These are functional security-service dependencies for the current M1/M3 investigation path. | M3.3 only if M3.2 implicates vendor security blobs or HAL/service ordering | Do not remove while KeyMint/GateKeeper real-path work is unresolved. |
| `device/lenovo/TB321FU` | Board/device/product/vendor property, init, sepolicy, module, flash/recovery helper, and rootdir wiring from the M1 boot stack, excluding the AVB-disable bypass row below | `LB` | This is the functional device tree boot stack that produced M1. It includes safe-path tooling and partition/image wiring. | Not an M2b cleanup target; review per subsystem | Do not remove unless the exact subsystem replacement has an M1.1-equivalent fixed-point and safe fallback. |
| `device/lenovo/TB321FU` | AVB bypass/export wiring: disabled `vbmeta_system` verification path, `vbmeta_system_disabled.img` export, and related helper makefile/script behavior | `BP` | This is a temporary boot-chain verification bypass/safe-path divergence, not functional device wiring. It must be retired deliberately when the real AVB chain can be restored. | M5e AVB restoration with reviewer/specialist review and M6 refresh first | Do not remove until `check_boot_chain.py --checks all` passes without the disabled artifact path, the generated descriptor set is coherent, and slot-B recovery remains the preserved safe path. |
| `system/security` | keystore2 early markers, rawdump/metadata trace file, connection-stage tracing, module-info tracing, shared-secret tracing, key operation logging, init-array markers | `DX` | These emit evidence but mostly preserve control flow. The keyblob helper currently returns the same parameter list and does not change upgrade semantics. | M5a security-diagnostics batch after M3.2 evidence is captured or if log volume becomes harmful | Do not remove before M3.2 has enough KeyMint/FBE connection evidence, especially for `getHardwareInfo`, shared secret, and storage-key operation failures. |
| `system/vold` | `Tb321fuDebug.h` and vold/key-storage/metadata-crypt/vdc probes | `DX` | These mark FBE/metadata-key/vold stages and errors for rawdump/kmsg correlation. They do not intentionally bypass storage behavior. | M5a vold-diagnostics batch after M3.2 evidence is captured | Do not remove before reproducing the real KeyMint/FBE path with enough vold-stage visibility. |
| `system/core` | debuggerd/crash_dump, tombstoned metadata directory override, fs_mgr `Tb321fuFsMgrProbe` and `call_vdc` cryptfs traces, pstore/ramoops/kmsg/pmsg/rawdump markers, init action/action-manager probes, service lifecycle probes, SELinux/init/apex/first-stage probes | `DX` | Evidence capture for crash timing, rawdump, pstore, fs_mgr/VDC cryptfs flow, APEX/init ordering, service actions, and boot markers. | M5a diagnostics batches by subsystem after M3.2: crash/tombstone, first-stage, init-action, service, fs_mgr/vold, SELinux | Do not remove markers that are the only evidence source for an active crash/hang or FBE/cryptfs investigation. Pair fs_mgr/VDC probe cleanup with the vold diagnostics batch. |
| `frameworks/native` | servicemanager security-service registration probes and `servicemanager.rc` kmsg property triggers | `DX` | Observes KeyMint/SecureClock/SharedSecret/RKP registration timing. | M5a servicemanager-diagnostics batch after M3.2 security-service evidence is captured | Do not remove before M3.2 can prove service registration order without these markers. |
| `vendor/lenovo/TB321FU` | `libtb321fu_qseecomd_trace`, `libtb321fu_keymint_trace`, `libtb321fu_composer_crash_capture`, `tb321fu_h52_watcher`, composer/keymint trace maps and anchors | `DX` | Vendor-side LD/preload-style tracing and watchdog artifacts collect QSEE/KeyMint/display/hang evidence. Some are intrusive but are not intended as final functionality. | M5a/M5b by subsystem after corresponding M3.2/M4 evidence is no longer needed | Do not remove before QSEE/KeyMint/display failure boundaries are understood. |
| `system/sepolicy` | TB321FU debug rawdump sink, metadata tombstone/keystore trace labels, shell read access, tombstoned/crash_dump/init/keystore permissions, TB321FU property contexts | `DX` | These mostly grant access for the diagnostic files/properties above. They should shrink with diagnostic removal. | M5 paired with removal of the corresponding diagnostic producers | Do not remove a label/allow rule while the producing service or init action still needs that path/property. |

## M2b removal order

M2b is complete for the accepted crash-dump and h52 watcher DX batches. After
the M3 negative/failback result, residual security/vold/servicemanager/crash/
tombstone DX is frozen because those channels are now evidence for M3.2.

Only newly found, clearly orthogonal DX may be removed before M3.2, and only
after a fresh M2a classification entry proves it is not part of the
KeyMint/FBE, transport-loss, or recovery evidence path.

M2b must not remove:

```text
gatekeeperd post-mount replay
deferred-late-mount boot path
USB/ADB readiness gating used by deferred mount
G-ROOT adbroot bypass outside the M5c source/build cleanup record
KeyMint/FBE/vdc/init_user0 bypasses
audio/soundtrigger boot bypasses outside the M5b source/build cleanup record
AVB/vbmeta_system verification bypasses
device/vendor functional blob wiring
safe-path flash/recovery tooling
security/vold/servicemanager/crash/tombstone DX needed by M3.2
```

## Next gate

Proceed to M3.1 fixed-point freeze and M3.1b stock-side KeyMint/init trace.
Do not resume residual M2b cleanup until M3.2 closes, except for newly
classified orthogonal DX as described above.

Any future diagnostic-only (`DX`) cleanup must still be done in coherent
batches with an M1.1-equivalent cold-boot result after each batch:

```text
sys.boot_completed=1
/data mounted
gatekeeperd=running
android.service.gatekeeper.IGateKeeperService registered
zygote/system_server/surfaceflinger/keystore2/vold/netd running
ADB transport remains available
```
