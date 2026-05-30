# TB321FU M5a apexd rawdump/log cleanup

## Result

This M5a cleanup batch removes the TB321FU-specific `apexd` rawdump
block-device sink. A follow-up cleanup also removes the remaining log-only
`TB321FU_FRESH_DIAG` markers from `apexd_main.cpp`. It is source/build complete,
but it has not been flashed or runtime-validated on the tablet.

The edited file is:

```text
system/apex/apexd/apexd_main.cpp
```

This does not complete all M5 cleanup, and it does not make the device
tablet-ready. Display/HWC/UI readiness remains a separate future milestone.

## Scope

Initial rawdump sink cleanup removed from `apexd_main.cpp`:

- rawdump block-device open/write path;
- `/dev/block/by-name/rawdump` and `/dev/block/sda14` probe targets;
- `BLKGETSIZE64` size check;
- hashed rawdump offset helper;
- `pwrite()`/`fsync()` rawdump probe writer;
- now-unused `fcntl.h`, `linux/fs.h`, and `sys/ioctl.h` includes.

Follow-up log cleanup removed:

- `EmitTb321fuApexdFreshDiag()` helper;
- `APEXD_FRESH_DIAG_A1_MAIN_ENTER`;
- `APEXD_FRESH_DIAG_A1_BOOTSTRAP_ENTER`;
- `APEXD_FRESH_DIAG_A1_BOOTSTRAP_RET_<rc>`;
- now-unused `android-base/stringprintf.h` include.

Preserved:

- apexd bootstrap, subcommand, lifecycle, binder, and package activation flow;
- adbd USB ready ordering and TB321FU USB marker property;
- G-ROOT behavior;
- slot-B LineageOS Recovery safe path;
- fstab, AVB topology, ramdisk, recovery, fastbootd, sepolicy, vendor blobs, and
  vendor-security behavior.

## Verification

Direct search after the edit found no apexd rawdump block-device sink left in
the edited file:

```text
rg -n "WriteTb321fuApexdProbe|TryWriteTb321fuApexdProbe|GetTb321fuApexdProbeOffset|TB321FU_RAWDUMP_PROBE|/dev/block/by-name/rawdump|/dev/block/sda14|BLKGETSIZE64|pwrite\\(|fsync\\(|ioctl\\(" \
  system/apex/apexd/apexd_main.cpp
```

Result: no matches.

Claude requested a follow-up tree-wide check for removed apexd rawdump symbols.
The check found no remaining references under `system/apex`, and the broader
workspace check only matched this documentation file:

```text
rg -n "WriteTb321fuApexdProbe|TryWriteTb321fuApexdProbe|GetTb321fuApexdProbeOffset|kTb321fuApexdProbe|TB321FU_RAWDUMP_PROBE|/dev/block/by-name/rawdump|/dev/block/sda14|BLKGETSIZE64" \
  system/apex
```

Result: no matches.

The target build was:

```text
source build/envsetup.sh
lunch lineage_TB321FU-bp2a-userdebug
ALLOW_MISSING_DEPENDENCIES=true m apexd
```

Result:

```text
#### build completed successfully (04:38 (mm:ss)) ####
```

The build installed:

```text
out/target/product/TB321FU/system/bin/apexd
```

Warnings observed during the build were pre-existing AIDL/proto/deprecation
warnings outside the edited rawdump sink path.

Claude external review returned rc `0` with no blockers. Verdict: safe to commit
as source/build complete with runtime validation pending. The only suggestion was
the tree-wide symbol check above, which passed for `system/apex`.

The follow-up log cleanup was then built with:

```text
source build/envsetup.sh
lunch lineage_TB321FU-bp2a-userdebug
ALLOW_MISSING_DEPENDENCIES=true m apexd
```

Result:

```text
#### build completed successfully (11 seconds) ####
```

After the follow-up cleanup, a direct source sweep found no remaining TB321FU,
rawdump, or FRESH_DIAG marker in `system/apex/apexd` non-documentation sources:

```text
rg -n "TB321FU|tb321fu|FRESH_DIAG|RAWDUMP_PROBE|/dev/block/by-name/rawdump|/dev/block/sda14|BLKGETSIZE64" \
  system/apex/apexd -g '!*.md'
```

Result: no matches.

Claude external review for the follow-up log cleanup returned rc `0` with no
blockers. It noted that the `OnBootstrap()` return propagation is unchanged and
the removed code was pure logging side effect. The requested direct check for
remaining `StringPrintf` / `stringprintf` / TB321FU / FRESH_DIAG use in
`apexd_main.cpp` also returned no matches.

## Runtime Status

No image was flashed. No device reboot was performed. No slot was changed. No
userdata or metadata operation was performed.

Because this batch was not flashed, M5a runtime closure remains pending. A future
runtime validation must explicitly check the strict-off boot baseline and ADB
transport after flashing the relevant system image/APEX path.

## Next Step

Continue M5 with either:

- runtime validation for the M5a source/build cleanup batches; or
- another medium-risk M5a/M5b/M5c cleanup batch that avoids the high-risk
  approval-gated areas.

M5d SELinux/sepolicy shrink and M5e AVB restoration remain approval-gated and
must not be batched with this cleanup.
