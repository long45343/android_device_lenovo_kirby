# TB321FU (`kirby`) device / kernel / vendor 設計根拠

Date: 2026-08-09 JST
対象 source HEAD: `device/lenovo/kirby` `8fad8e4a24582bfec3fc6bf4387fb1341bd417a4`、`vendor/lenovo/kirby` `b5ae0e0b5e712d59da550313170926e822402728`
昇格済み release source: `tb321fu-m9.634-release-source`（device `08395783634e476e5269a85e7ac813dc15d4029c`、vendor `d8daa8715db6033e41e224081523ba816ec50645`）

## 2026-08-10 current-source addendum

The body below is the reviewed 2026-08-09 M9.645 design snapshot. The
following facts supersede every use of “current” in that body; historical
M9.634/M9.645 evidence remains valid only at its stated boundary.

| Boundary | Current fact |
|---|---|
| Device/vendor HEAD | device `ca9faeca09adc41c68c9f6ee97a892a491924f1c`; vendor `61ccb91d810e8be005df7df6ee87dee6ef456960` |
| Post-M9.645 device commits | M9.646 records the clean release build; M9.648 adds the default-off secure client-target display-heap compatibility branch to row 070 and pins the unchanged official GApps package; M9.650 declares the three post-boot blobs and extends the vendor payload static check. Later device HEAD commits refine only the M9.650 chronology/classification documents. |
| Applied source stack | 25 rows, not 24. New row 125 is `system/sepolicy`; `status`, forward `check`, and `reverse-check` pass 25/25 on 2026-08-10. |
| Worktree boundary | Recovery rows 010/125, system/core row 120, `BoardConfig.mk`, `product.prop`, `recovery_ui.cpp`, Recovery init, and device Recovery policy contain the post-HEAD M9.659–M9.669 worktree changes exported by the 25-row stack. Do not describe current source as clean HEAD-only state. |
| Power payload | Device `proprietary-files.txt` and its static validator require the three scripts; vendor HEAD `61ccb91` packages the exact Stock payload. The old statement that they are absent applies only through M9.648/M9.654. |
| Vendor static preflight | Strict mode finds every named key payload and inspects 750 staged ELFs, but is not green: the generated vendor makefile has two identical audio XML copy destinations, and four unresolved DT_NEEDED names belong to staged GNSS/XTRA/LOWI blobs not selected by current build files. Treat these as generated-source/checker-scope debt, not M9.669 runtime failures. |
| Recovery behavior | Current bring-up source deliberately sets `ro.recovery.adb.require_physical_enable=0` and starts uid-2000 shell adbd at boot under the operator's temporary unattended-work authorization. This supersedes the M9.634 release default-off statement for the working Recovery A only; it does not change the desired release policy or preserved Recovery B. |
| Recovery updater | Row 010 now includes the device-opted whole-file-verified non-A/B SELinux bracket, bounded stdout/stderr capture, fatal-output override, and guardian status-pipe FD closure. Top-level `Apply update` maps directly to ADB sideload in the device UI. |
| fastbootd/fs_mgr | Row 120 now includes the six-name logical fetch path, Recovery snapshot-device setup, mapped partition-size handling, the explicit `snapshot-finalize-*` write alias, and absent-optional-F2FS-`linear_lookup` ENOENT reclassification. |
| Finalized runtime | M9.669/M9.658 boots twice on slot A as `user`, debug 0, nonroot, Enforcing and encrypted; snapshot merge is terminal `none`, official GApps bases are coherent, and post-boot power reaches four `walt` governors, Stock minima, LPM enabled, and `s2idle`. |
| Remaining acceptance | Only the 60–90 minute unplugged screen-off drain/suspend observation remains. A ccache-disabled clean build is not authorized by this addendum. |

The `snapshot-finalize-*` name must also be read precisely. Source requires an
exact HAL `SNAPSHOTTED` state and successful creation of Recovery's complete
logical/snapshot device set, then opens `/dev/block/mapper/<partition>` without
calling ordinary fastboot snapshot cancellation. It does not independently
inspect that partition's dm target type. M9.658's three actual targets are
proven snapshot views by full pre/post readback hashes; future callers must
retain the same OTA-manifest and readback boundary.

Current detailed evidence:

```text
device/lenovo/kirby/documents/20260809_m9.650_battery_drain_and_post_boot_power_regression.md
device/lenovo/kirby/documents/20260810_m9.659_production_recovery_verified_addon_sideload_fix.md
device/lenovo/kirby/documents/20260810_m9.666_guardian_status_pipe_inheritance_fix.md
device/lenovo/kirby/documents/20260810_m9.667_m9.669_snapshot_fetch_finalize_runtime_closure.md
/mnt/ssd2/tb321fu_image_backups/m9669_snapshot_finalize_flash_20260810_hY0zoA
```

## 1. この文書の目的、範囲、読み方

この文書は、Lenovo TB321FU（LineageOS device codename / fastboot product:
`kirby`）向け LineageOS 23.2 の現行 device、kernel、vendor 構成を、将来の
保守担当者が「何がどの層の責務で、なぜ現在の形なのか」まで遡れるようにした
設計書である。ファイル一覧や milestone の時系列転載ではなく、現行 source を
起点に、commit、最新 milestone、要約 artifact を順に照合した。

対象は次の通りである。

- `device/lenovo/kirby` と `vendor/lenovo/kirby`。
- `lineage_kirby-bp4a-{userdebug,user}` が実際に継承する LineageOS / Qualcomm
  共通実装と、device tree が管理する 24-repository source patch stack。
- 通常ビルドが参照する source GKI、Stock DTB/DTBO、vendor ramdisk modules、
  `system_dlkm` / `vendor_dlkm`、由来未確定の QTI MSM UAPI header archive。
- vendor-ramdisk override の生成来歴に使われた Lenovo 6.1.68 kernel source。
- Wi-Fi、display、media/Codec2、camera、DRM/Widevine、audio、security、Recovery、
  USB/folio の tree 横断 ownership。

対象外は、全 milestone の再録、巨大 raw log の転載、private signing key の内容、
Stock blob の再配布可否判断、実機の新規検証、公式 LineageOS device 申請そのもの
である。本調査では build、ADB、fastboot、flash、wipe を実行していない。

非自明な記述は原則として `file:line`、commit、milestone、または summary artifact
を併記する。行番号はこの文書作成時の source HEAD に対するものであり、rebase 後は
再確認すること。明示的に「推論」と書かれていない記述は、現行 source または記録
から直接確認した事実である。

Path は checkout root 相対を原則とする。節内で `BoardConfig.mk`、`device.mk`、
`vendor.prop`、`extract-files.py` のように短縮した場合は
`device/lenovo/kirby/` 相対、`Android.bp` や `stock-vendor.mk` は明示がない限り
`vendor/lenovo/kirby/` 相対である。kernel source は曖昧さを避けるため root 相対で
記す。再入場時はまず `AGENTS.md` の安全規則を読み、状態については M9.634 で止まる
同 file の snapshot より `device/lenovo/kirby/documents/tb321fu_active_progress.md`
冒頭の後続 M9.645 状態を優先する。

## 2. 状態境界: 「昇格 release」と「現在の source」は同一ではない

設計判断を読む際の最重要境界は次である。

| 境界 | 状態 | 根拠 |
|---|---|---|
| 昇格済み private release | M9.634。empty-`out` / ccache disabled build、owner signing、production 158/158、OTA 14/14、実機 runtime を完了 | `20260806_m9.633_m9.634_camera_avc_fallback_final_release.md`; artifact `m9634_owner_signed_release_build_20260806_DOkEu0`; final pass は `production_host_gate_retry2/summary.env` |
| release 固定 source | device `0839578`、vendor `d8daa87`。1,166個の `<project>` 要素を持つ manifest にこの2 revision を記録。後続 device commit `457e33d` はpromotion文書のみでbuild sourceは変えない | M9.634 artifact `repo_manifest.xml:308-309`; `rg -c '<project ' repo_manifest.xml` = 1166; tag `tb321fu-m9.634-release-source`; `git show --stat 457e33d` |
| 現在の device HEAD | `8fad8e4`。M9.635 の device ownership 縮小と M9.645 の Stock SKU identity / validator 更新を含む | `git log`; commits `95dcd09`, `a5777ef`, `8fad8e4` |
| 現在の vendor HEAD | `b5ae0e0`。accepted M9.245 と同一の Stock `libgralloccore.so` / `libvmmem.so` pair を選択 | `vendor/lenovo/kirby/Android.bp:3597-3611`; `20260809_m9.645_prime_release_stabilization_rebaseline.md` |
| 現在の source qualification | 文書作成開始直前はdevice/vendor/kernel-prebuiltsのrelevant repoがclean。24-row patch stackは本調査で`status`/`check`/`reverse-check` pass。ただしM9.645 HEADのclean full build/production gateとoperator quality observationは未完了 | 本調査時点のread-only `git status --short` と `tools/tb321fu_source_patch_stack.sh {status,check,reverse-check}` 観測（独立artifact未保存）; active progressのM9.645「Remaining release work」 |

したがって、M9.634 は現在も昇格済み release の正本である一方、以下の「現行実装」
は 2026-08-09 の source HEAD を指す。post-release HEAD の挙動を M9.634 の 158/158
結果だけで証明してはならない。

## 3. 現行アーキテクチャの要約

```text
LineageOS 23.2 bp4a common product / framework / apps
             + Qualcomm common + SM8650 source HALs
                              |
                     lineage_kirby.mk
                              |
    +-------------------------+--------------------------+
    |                         |                          |
device/lenovo/kirby   vendor/lenovo/kirby     24-repo maintained patches
 product/BoardConfig   generated Stock data      generic hooks/ABI/correctness
 init/RRO/VINTF        + curated supplements     (device tree owns export)
 extract/fixup rules   service/config/VINTF
 SELinux/packaging     private ABI families
    |                         |
    +------------- boot/vendor/product images -----------+
                              |
    source-built GKI 6.1.112 Image only
      + Stock DTB/DTBO
      + Stock 6.1.68-generation vendor ramdisk modules
        (3 device-selected overrides)
      + exact Stock system_dlkm/vendor_dlkm images
```

中心原則は「Android common kernel core は official GKI source から再現し、SoC/OEM
固有の device description と modules は動作確認済み Stock 世代を保つ」である。
完全な source kernel port ではない。GKI core、DTB/DTBO、vendor modules の責務を
分離した段階的移行であり、混成を曖昧にしないことが保守上の要点である。

## 4. 実際に参照される repository、継承、依存方向

### 4.1 Product と manifest の入口

`AndroidProducts.mk:7-12` は `lineage_kirby.mk` と bp4a の `userdebug` / `user`
lunch choice だけを公開する。`lineage_kirby.mk:7-15` は順に AOSP
`core_64_bit_only.mk`、`full_base.mk`、device `device.mk`、LineageOS
`common_full_tablet_wifionly.mk` を継承する。`device.mk:8-12` は Qualcomm common と
standard updatable APEX wiring、`device.mk:290-292` は vendor tree を継承する。

`.repo/local_manifests/device.xml:3-10` が manifest に追加する leaf repo は
`android_device_lenovo_kirby` と `android_vendor_lenovo_kirby` の2つだけである。
`device.xml` に Sony/Xperia、別 device tree、`sm8650-common`、kernel project はない。
さらに local manifest、product/BoardConfig、source-patch manifest、vendor build files
に対する current-text search で `sony` / `xperia` の build reference は0件だった。
検索範囲は `.repo/local_manifests/`、上記 product/BoardConfig、24-row manifest と
`vendor/lenovo/kirby/{Android.bp,*-vendor.mk}`、pattern は case-insensitive
`sony|xperia` である。履歴文書や blob 文字列は build dependency 判定から除外した。

### 4.2 Kernel 関連入力は3種類であり、manifest 状態も異なる

| Path / artifact | 通常ビルドでの役割 | Version / provenance | Manifest / Git 状態 |
|---|---|---|---|
| `kernel/google/android14-6.1-2024-11_r1` | `TARGET_KERNEL_SOURCE`; `Image` のみを build | official Android common tag `android14-6.1-2024-11_r1`, kernel 6.1.112 | `.repo` manifest 外、展開 tree は非Git。保存 tar SHA-256 `40ebede3...1f24`; source URL は artifact `m8541_source_gki_tree_20260713_032727/source_url.txt` |
| `kernel/prebuilts/msm_uapi_headers.tar.gz` | QTI userspace / image-only build の互換 UAPI | SHA-256 `a3f89322...de14`; 生成元不明 | root にad-hoc Git repo HEAD `5744e704...` があるがcommit messageは`Initial commit`のみ。root repoはmanifest管理下の18 AOSP prebuilt projectをgitlinkとして内包し、archive自体はactive manifest外 |
| `kernel/lenovo/TB321FU` | normal `TARGET_KERNEL_SOURCE` ではない。vendor-ramdisk override `.ko` の生成・調査 provenance | Lenovo 6.1.68 source drop / AkarinServer pin `124f2c1`, inner tree `34958d1`; exact r487747c control | manifest 外、現在の展開 tree は非Git。M8.140 が source/drop/toolchain provenance を保存 |

`BoardConfig.mk:115-133` が第1・第2行を実際に選び、`TARGET_KERNEL_IMAGE_ONLY :=
true` と `TARGET_KERNEL_SKIP_DTBS := true` を設定する。release artifact の1,166個の
`<project>` 要素を持つmanifestはdevice/vendor revisionをpinするが、上表3 pathのうちstandard AOSP
kernel-prebuilt subprojects以外の local inputは記録しない。このため manifest 単体を
完全な kernel-source bill of materials と扱ってはならない。

### 4.3 共通 source に残る 24 repository patch

現行 checkout では `device/lenovo/kirby/source_patches/lineage-23.2/manifest.tsv`
全24行が `applied` であり、2026-08-09 の read-only `status`、`check`、
`reverse-check` はすべて pass した。これは hidden worktree edit ではなく device tree
内に export された再現用 stack だが、official integration の最終形でもない。

| Row / repository | 現在残す責務 | 分類 / 移行条件 |
|---|---|---|
| 010 `bootable/recovery` | QTI DRM minui plane/geometry/commit、generic physical-enable ADB policy hook | Qualcomm共通実装 + upstream候補。selector、USB gadget、device UI SELinux は device に移管済み |
| 030 `build/soong` | image-only kernel の `TARGET_PREBUILT_KERNEL_HEADERS` 伝搬 | upstream/LineageOS標準へ一般化すべき build fix |
| 040 `external/libdrm` | `libgbm` install hygiene | generic build fix |
| 050 `frameworks/av` | CCodec null safety、legacy C2 fence、BufferQueue 2.0 ABI | 互換性workaround。Stock QTI/Dolby importer が不要になるまで維持 |
| 060 `frameworks/base` | CE unlock 後 Home launch hook、BP4A test SDK declarations | generic hook。value は device overlay 所有 |
| 070 `frameworks/native` | linear/reused client-target compatibility | 互換性workaround。Prime/display power gateなしに除去不可 |
| 075 `hardware/qcom-caf/common` | image-only GKI 時のprebuilt MSM UAPI header選択 | Qualcomm共通実装 / build fix。archive由来は別途未確認 |
| 078 `.../audio/graphservices` | AudioReach GSL exported header module | Qualcomm共通実装 / build fix |
| 080 `.../audio/pal` | PAL header/build hygiene | Qualcomm共通実装 / build fix |
| 085 `.../audio/primary-hal` | Stock effect parameter declarations | Qualcomm共通実装 / compatibility header |
| 090 `.../display` | protected video、client-target split、secure exit、PowerOn guard、present fence | Qualcomm共通実装 + TB321FU選択 policy。runtime correctness のため shared HAL に残る |
| 105 `packages/apps/Glimpse` | tablet navigation inset correction | upstream候補 UI fix |
| 106 `packages/apps/SetupWizard` | Lineage/Google SetupWizard caller metadata compatibility | generic compatibility hook |
| 107 `packages/modules/Wifi` | APF version overlay hook、software-PNO opt-in | generic hook。APF4/PNO値は device RRO 所有 |
| 115 `packages/modules/Bluetooth` | compatibility audio HAL 向け AIDL/HIDL headers | generic build fix |
| 120 `system/core` | logical mapping、mount-root re-anchor、APEX dir fallback、optional `init_dev_config` guard | runtime compatibility。旧FBE/USB/rawdump traceは除去済み |
| 140 `vendor/lineage` | image-only source-GKI kernel task | LineageOS generic build feature候補 |
| 145 `vendor/qcom/opensource/libvmmem` | generated header collision回避 | generic build fix。M9.645 runtimeでは Stock prebuiltが優先 |
| 150 `vendor/qcom/opensource/commonsys-intf/display` | Composer3 AIDL install hygiene | Qualcomm共通実装 / build fix |
| 151 `system/tools/hidl` | generated HIDL libraryの installable 伝搬 | upstream build fix |
| 152 `vendor/qcom/opensource/interfaces` | Stock mapper anchor と source-generated HIDL の install衝突回避 | Qualcomm共通実装 / compatibility packaging |
| 155 `system/tools/aidl` | backend別 installable 伝搬 | upstream build fix |
| 159 `packages/modules/common` | BP4A UprobeStats SDK35 dependency allow-list | BP4A build contract |
| 160 `packages/modules/UprobeStats` | Rust/FFI/AIDL/flags の min SDK35 | BP4A build contract |

詳細な base commit、patch filename、policy は `manifest.tsv:1-25` が正本である。
M9.635 の source inventory は `24 repositories / 82 files / +1383/-124` で、
`build/make` は clean base に戻った。旧設計文書にある15-patch表や旧
`device/lenovo/TB321FU` path は歴史記録であり、現行24-row manifestが後続状態である。

`manifest.tsv` のpolicyと本書の8分類は軸が異なり、1対1対応ではない。

| Manifest policy | 運用上の意味 | 本書の分類との関係 |
|---|---|---|
| `keep_patch` | 現行source stackに残す基盤契約 | Qualcomm共通実装、upstream候補、deviceへ移管済み部分を併記し得る |
| `generic_patch` | generic build/ownership修正 | 主にupstream/LineageOS標準またはQualcomm共通実装。device値を含めない |
| `runtime_patch` | runtime挙動を変え、実機gateが必要 | 互換性workaroundまたは共通hook。値は可能な限りdevice側に置く |

個々のrowの正確なpolicyは表へ複製せず `manifest.tsv` を参照する。policy変更時は
同file、patch、上のcrosswalkを同時に監査し、本書の説明だけを先行更新しない。

## 5. device / kernel / vendor の責務分界

### 5.1 主要責務表

| 領域 | 所有ツリー | 現行実装 | 採用理由 | 根拠 | upstream時の注意 |
|---|---|---|---|---|---|
| Product identity / inheritance | device | `lineage_kirby`, `PRODUCT_DEVICE=kirby`, app-visible Stock SKU `TB321FU` | Lineage/bootloader codename と Stock app allowlist identity を分離 | `lineage_kirby.mk:7-44`; commit `8fad8e4`; M9.645 | `DeviceName/Product` を `kirby` に一括変更すると Prime HD/L1 が SD/L3 に退行した |
| Partition / OTA topology | device | Virtual A/B、14 OTA partitions、7 dynamic logical partitions、dedicated Recovery | Stock topologyとupdate_engineを維持し、DLKM消失を防ぐ | `BoardConfig.mk:9-31,135-177`; M9.625/M9.626 | OTA payload、target-files、AVB graphを必ず同時更新 |
| GKI core Image | official Android common source + device config | 6.1.112 Image-only、`gki_defconfig` + `CONFIG_RFKILL=y` | upstream GKI coreを再現しつつ Stock module ABIを維持 | `BoardConfig.mk:115-129`; `source_gki_tb321fu.config:1-9`; M8.600/M8.601 | tag uprevはKMI/module/Wi-Fi/boot/Prime全gate対象。source treeをmanifest化する |
| DTB / DTBO | device prebuilt, Lenovo Stock由来 | exact Stock DTB / full DTBO | DTS ownershipがなく、board wiringを推測で再作成しない | `BoardConfig.mk:89-132`; M8.540 | source化までは同世代pairを崩さない。hashとStock packageを記録 |
| Vendor ramdisk modules | device prebuilt + 3 overrides | 289 Stock 6.1.68-generation modules、same-name override hook | SoC/OEM modulesはStock ABIに固定 | `BoardConfig.mk:72-87`; `modules.load`; override README | override追加時はKMI/CRC/load order/vendor_boot/AVBを一体検証 |
| System/vendor DLKM | device prebuilt, Lenovo Stock由来 | exact ZUI 16.1.11.187 images | source GKIでもvendor modulesはStock世代。欠落はtarget slotを削除する | `BoardConfig.mk:172-177`; M9.625/M9.626 | 14/14 OTA coherenceと両image hashを必須化 |
| Qualcomm common HAL | Lineage/CAF source | common.mk、SM8650 audio/display/USB/power等 | generic interface/build behaviorはshared ownerに置く | `device.mk:8-9,190-215`; patch rows 075-090 | device propertyで実装不在を隠さない。generic修正としてupstream |
| Proprietary services / libs | vendor | generated prebuilts + curated camera/sensor/stock supplements | Lenovo/QTI/Dolby/Widevine implementation source非公開、Stock ABI必須 | `kirby-vendor.mk:8-14`; `stock-vendor.mk`; `camera-vendor.mk` | 単一blob更新で世代混在を増やさずELF/VINTF/runtime ownerを検証 |
| Device policy / glue | device | RRO、init、fstab、properties、small shim/daemon、SELinux | TB321FU固有値をshared sourceから隔離 | `device.mk:113-185`; `BoardConfig.mk:206-221`; M9.635 | hookがgenericなら値だけdeviceに残す |
| Vendor ABI isolation | vendor extraction/build | `.qti.so`、`.dolby.so` family、unique Stock module names | public Lineage ABIを置換せずStock consumer process内だけ固定 | `extract-files.py:62-212`; `Android.bp:5411-5477`; M9.627 | rename edge全体を一世代で更新。public libへの再統合禁止 |
| AVB / release signing | device build contract + private owner input | flags 0、4 AVB roles、Stock rollback floor、production fail-closed checks | unlocked bootloaderでも整合したchainとprivate release identityを維持 | `BoardConfig.mk:227-320`; M9.634 artifact retry2 | public AOSP key fallbackはdevelopment限定。private keyをtreeへ入れない |
| VINTF | device + vendor fragments | level 8 device manifest、QTI common matrix、optional Lenovo/Dolby matrix、prebuilt fragments | framework/vendor世代境界を明示 | `BoardConfig.mk:217-221`; `configs/vintf/*`; vendor prebuilt modules | 「optional」を実装済みと誤認しない。service/package/runtimeを三点照合 |
| SELinux | QCOM vendor policy + device vendor/system_ext policy | Enforcing、device type/allowを限定追加 | Stock servicesを動かしつつplatform policy汚染を抑える | `BoardConfig.mk:212-215,338-344`; M9.634 runtime | denialを消すための広域allow禁止。API/genfs versionを同時確認 |

### 5.2 Device tree が所有すべきもの

`BoardConfig.mk`、product makefile、`proprietary-files.txt` / `extract-files.py` の
抽出・fixup定義、RRO、init/fstab、property、VINTF、SELinux、
Recovery UI、folio bridge、camera SIGPIPE guardのような小さなdevice-selected module、
package/AVB/release gateを device tree に置く。M9.635 は Recovery Soong selector、
manual ADB gadget transition、Recovery UIの `libselinux` linkage、display boot propertyを
shared sourceからこの境界へ移した。これは今後の cleanup の模範である。

### 5.3 Kernel が所有すべきもの

generic scheduler/mm/fs/security/network coreは official GKI sourceに任せる。hardware
description、Qualcomm/Lenovo drivers、vendor module ABIは現時点でStock世代である。
TB321FU固有 kernel source変更を generic GKI treeへ混入させない。例外はGKI built-in
`CONFIG_RFKILL=y` で、Stock WLAN moduleがimportする `rfkill_*` をmodule追加なしで
解決するための最小compatibility fragmentである。

### 5.4 Vendor tree が所有すべきもの

Stock payload、extract後のrenamed private ABI family、init/VINTF fragment、Stock config
とfirmwareを vendor tree に閉じ込める。extract-time ELF dependency rewriteの定義は
device treeが所有し、その生成結果をvendor treeへ出す。source implementationが
availableでbyte-exact contractを満たす場合はsourceを優先し、Stock-only payloadは
unique prebuilt名で競合を避ける（`stock-vendor.mk:1-3`）。M9.645の `libvmmem` は
現行source-GKI header setでbuildしたsource版が `MEM_BUF_IOC_EXCLUSIVE_OWNER` を欠き、
ownership queryを `-ENOTTY` にするため、この原則の明示的例外としてStock prebuiltを
`prefer: true` で選ぶ（`vendor/lenovo/kirby/Android.bp:3597-3611`）。UAPI header setを
正しくpin/修正できた場合はsource版を再評価でき、恒久的なsource実装欠陥とは断定しない。

## 6. Product、partition、boot chain、AVB、VINTF、SELinux の構成理由

### 6.1 Identity と product

- canonical source/output/OTA identityは `kirby`、human modelとStock SKUは
  `TB321FU`、SoCは `pineapple`。`pineapple` やStock package family `Lanai` をdevice
  codenameに使わない（`.github/instructions/tb321fu-device-identity.md`）。
- `PRODUCT_MANUFACTURER=LENOVO`、brand `Lenovo`、model `TB321FU` と Stock fingerprint /
  build descriptionをapp-visible partitionへ出す（`lineage_kirby.mk:17-44`）。
- Recovery assertionだけは `kirby|TB321FU` を受ける。app-facing product resolutionで
  `ro.product.device=TB321FU` になっても同一端末のOTAを拒否しないためである
  （`BoardConfig.mk:12-15`）。
- GAppsはreleaseへbundleしない。official MindTheGappsは別ZIPで、Recovery trust key
  だけを登録する（`lineage_kirby.mk:27-31`; M9.634 GApps boundary）。

### 6.2 Partition と boot image

- A/B payloadは `boot, dtbo, init_boot, odm, product, recovery, system,
  system_dlkm, system_ext, vbmeta, vbmeta_system, vendor, vendor_dlkm,
  vendor_boot` の14 partition（`BoardConfig.mk:17-31`）。
- dynamic group `qti_dynamic_partitions` は `odm/product/system/system_dlkm/
  system_ext/vendor/vendor_dlkm` の7 logical partition（同:162-177）。
- `boot.img` は source-built GKI `Image` と Stock DTBを持つ。DTBOはbuildせず、
  `TARGET_NEEDS_DTBOIMAGE=false` と `BOARD_PREBUILT_DTBOIMAGE=.../dtbo_full.img` で
  exact prebuiltをpartition imageとして使う。`BOARD_INCLUDE_DTB_IN_BOOTIMG=true`、
  `TARGET_PREBUILT_DTB`、`BOARD_MKBOOTIMG_ARGS += --dtb`、
  `BOARD_KERNEL_SEPARATED_DTBO=false` はこの混成契約の一部である
  （`BoardConfig.mk:89-91,130-133`）。`vendor_boot` はStock-derived vendor ramdisk
  modulesを持つ。
- A/B端末だが専用Recovery partitionがある。buildはRecovery専用kernelを含めず、
  device-specific QTI DRM UI、filtered fstab、必要なaudio firmware modulesを組み込む
  （同:135-146; `Android.bp:7-36`; `init.recovery.qcom.rc:6-64`）。
- `pvmfw` はStock partitionを保存し、unsigned raw prebuiltをroot vbmetaへ誤って
  descriptor追加しないため通常buildしない（`device.mk:166-177`）。

M9.625でDLKMをOTAから省いた際、releasetoolsはtarget slotから両logical partitionを
削除した。exact Stock pairを戻すとbootが回復したため、両imageは「fallback」ではなく
boot contractの必須構成である。

### 6.3 AVB

AVBはenable、top vbmetaはflags 0。developmentではAOSP test key fallbackを許すが、
production profileはprivate config marker、4 key path、存在、許可algorithmをmake parse
時にfail-closed検証する（`BoardConfig.mk:227-294`）。boot、recovery、vbmeta_systemの
rollback indexはStock floor `1762300800`、locationsはそれぞれ3、1、2。bootloaderが
first-stage init前に低いrollback indexを拒否し得るためである（同:299-320）。

`vbmeta_system` は system/system_ext/productをchainし、top vbmetaはboot/recovery/
vendor_boot/dtboおよびlogical partition graphと整合させる。M9.634 final artifactは
flags zero、4 owner AVB roles、OTA/target-files 14/14、2,381 operation gap/overlap 0を
記録する。最終pass summaryは `production_host_gate_retry2/summary.env` であり、同artifact
直下の最初の `production_host_gate/summary.env` は失敗retryなので正本にしない。

### 6.4 VINTF

device manifestはtarget level 8で、audio 7.1/effect 7.0、Bluetooth、Gatekeeper、
QTI AGM/PAL/SPU/secureprocessor等の契約を記す（`configs/vintf/manifest.xml`）。framework
matrixはDolby、Lenovo battery/display/misc/performance/touch、QTI optional HALを補う
（`compatibility_matrix.xml`）。多数のcamera/display/Codec2/DRM fragmentはvendor
prebuilt moduleの `vintf_fragments` から追加されるため、device manifestだけをruntime
service一覧と見なしてはならない。

M9.629は実装不能なSPU StrongBox KeyMint/RKPだけをpublicationから除外し、TEE
KeyMint、default RKP、SecureClock、SharedSecret、Gatekeeper、QSEECom、SPU management
を残した。M9.634 runtimeはStrongBox service/feature/process absent、TEE temporary key
operation pass、95秒fatal 0を確認した。この「advertise only usable HAL」原則を守る。

### 6.5 SELinux

`device/qcom/sepolicy_vndr/SEPolicy.mk` を基礎に、deviceは
`sepolicy/system_ext/private` と `sepolicy/vendor` のみ追加する
（`BoardConfig.mk:212-215`）。主なdevice-specific policyはRecovery manual ADB property /
log、folio bridge、camera Stock property、KeyMint firmware search、USB role sysfs、Wi-Fi
boot guard file typeである。`BOARD_GENFS_LABELS_VERSION=202504` はAPI34 Stock QTI policy
の `/class/typec` ownershipと202604 platform labelの衝突を避けるため固定する
（同:338-344）。M9.634はEnforcingであり、policyをpermissiveにする設計ではない。

## 7. Kernel / prebuilt の使い分けと来歴

### 7.1 Asset ledger

| Asset | 現行値 / hash | 分類 | 理由と更新境界 |
|---|---|---|---|
| GKI `Image` | source tag `android14-6.1-2024-11_r1`, 6.1.112; current task compiler `clang-r563880c` | upstream/LineageOS標準 + TB321FU fragment | Android common coreをsource再現。M8.600/M8.601でboot/reboot/component/human gate昇格。standalone `Image` hashはrelease BOM未収録 |
| `source_gki_tb321fu.config` | `CONFIG_RFKILL=y` | TB321FU固有の必須実装 | Stock WLAN modulesのunresolved rfkill symbolsをbuilt-inで満たす |
| DTB | `009d9860...a88ab` | Lenovo Stock由来 | board topology/DTS source ownership未完了。GKI uprevと独立に固定 |
| DTBO | `f5a3d30d...ca534` | Lenovo Stock由来 | panel/board overlaysをexact Stock binaryで維持 |
| vendor ramdisk modules | 289 `.ko`, Stock 6.1.68 generation | Lenovo Stock由来 | Qualcomm/Lenovo driver ABIをpreserve |
| `ucsi_glink.ko` override | unstripped `14b4a040...14ff` | TB321FU固有の必須実装 + 互換性workaround | legacy GPIO359 writeをdefault-offにしspeaker/USB coexistenceを維持 |
| `msm_geni_serial.ko` override | unstripped `b82f8a12...f8bf7` | TB321FU固有の必須実装 | nested runtime-PM resumeを除きBluetooth shutdown/deep-sleep hangを閉じる（M9.392） |
| `dwc3-msm.ko` override | `0be57fee...994d9` | 互換性workaround / 過去bring-up由来 | M8.365 binary patch。HOSTを通しstale DEVICE bounceをdropしてport0 accessoryを成立 |
| `system_dlkm` | `52bf52be...a745` | Lenovo Stock由来 | ZUI 16.1.11.187 / 6.1.68 exact image。OTA必須 |
| `vendor_dlkm` | `3bd3a7e6...c81` | Lenovo Stock由来 | 同上 |
| Stock `libgralloccore.so` | `4103dc83...76b7a` | Lenovo Stock由来 | M9.245 accepted protected-video pair。`libvmmem`とpair単位でのみ差し替える |
| Stock `libvmmem.so` | `3112ecaa...d92b1` | Lenovo Stock由来 + 互換性workaround | 現行header setで欠けるsecure-owner ioctlを提供。M9.245 accepted pair |
| MSM UAPI archive | `a3f89322...de14` | 根拠不足・追加調査対象 | QTI userspace header collisionを避けるが、生成手順、source revision、Stock packageとの対応がrepo内にない |

### 7.2 Source GKI provenance

source treeは Android common archive の
`refs/tags/android14-6.1-2024-11_r1.tar.gz` から取得し、完全な取得URLは
M8.541 artifact `source_url.txt` に保存した。archive SHA-256は
`40ebede3b535b6db6ee1ab9e0cb5292049895d2ad9c57abcdb320bf749db1f24`。
現行 `Makefile:2-4` は6.1.112。source-GKI taskもrow140により
`prebuilts/clang/.../clang-r563880c`を選ぶ。M8.540は同compilerでStock prebuiltとのbyte
equivalenceではなくboot equivalenceを証明し、M8.600/M8.601が最終source-GKI baselineを
昇格した。DTB/DTBO/module source ownershipはその昇格のnon-goalだった。M8.540が記録する
hashはassembled `boot.img`でありstandalone `Image`ではないため、後者のrelease BOM化は
KERN-PROV-001として未完了である。

### 7.3 Lenovo 6.1.68 source tree と override

`kernel/lenovo/TB321FU` は Lenovo source dropとAkarinServer treeを照合したvendor
kernel workspaceで、通常Android buildのkernel sourceではない。M8.140は remote
`AkarinServer/Y700-Gen3-Droidian` commit `124f2c154...`, inner tree `34958d161...`、
Lenovo archive `legion_tab_y700(tb321fu)_opensource_16.1.02.082.tar.gz`、exact clang
r487747cのcontrolを記録した。現在のtreeは非Git・manifest外なので、それ自体を
reproducible source of truthと呼べない。

current sourceにはUCSI GPIO guard
（`kernel/lenovo/TB321FU/drivers/usb/typec/ucsi/ucsi_glink.c:46-55,331-363`）と
Bluetooth UART runtime-PM fix
（`kernel/lenovo/TB321FU/drivers/tty/serial/msm_geni_serial.c:4343-4392`）が残る。UCSI/DWC3には
`[TB321FU_USB_ROLE]` diagnostic logも残るが、normal productはこのtree全体をbuildせず、
device repo内にstage済みの3 `.ko` だけをsame-name overrideとしてpackageする。

host上には `kernel/lenovo/out/{msm-kernel-kirby-gki,
msm-kernel-kirby-r487-control,msm-kernel-kirby-r487-fullcontrol,
msm-kernel-kirby-r487-m9392}` が残り、末尾のlaneはM9.392 serial候補に対応する。ただし
これらはuntracked build outputで、source/build recipeの正本ではない。UCSI/serialの
staged moduleがunstrippedである理由も現行記録から確定できないため、stripや再生成を
行う前にsymbol/KMI/hash/sizeとruntime gateを再確立する。

特に `dwc3-msm.ko` はsource buildではなくStock ELFへのinstruction/relocation patchで
ある。generator `tb321fu_m8365_make_dwc3_drop_device_bounce_candidate.py:1-16,26-54`
が機構を記録する。override READMEは「supported」としてUCSI/serialの2つしか挙げない
一方、directoryにはDWC3を含む3つがあり、BoardConfig wildcardは3つすべてをpackage
する。この不一致は既知の文書・再現性 debtである。

## 8. Proprietary blob の由来、抽出、build integration

### 8.1 抽出契約

`device/lenovo/kirby/proprietary-files.txt` がpartition pathを列挙し、
`extract-files.py` がLineageOS `extract-utils`を用いて `kirby/lenovo` moduleを生成する
（同:230-240）。`namespace_imports` はdevice、SM8650、WLAN、QTI display/dataservicesを
明示する（同:20-27）。fixupは、必要library suffix、DT_NEEDED追加/置換、SONAME修正、
init/config修正を抽出時に行う。特にCodec2の `.qti.so` / `.dolby.so` family rewriteは
`extract-files.py:62-212` に閉じ込められている。

生成された `vendor/lenovo/kirby/Android.bp` / `kirby-vendor.mk` に、手動curatedな
`camera/`, `sensors/`, `audio/`, `stock-vendor.mk` を継承する。`PRODUCT_PACKAGES` は
prebuilt moduleを、`PRODUCT_COPY_FILES` はconfig/firmware/initを各partitionへ配置する。
binaryを直接makefileで無名copyするだけでなく、unique Soong module、`prefer`、
`overrides`、`stem`、`vintf_fragments` を使ってsource moduleとのownershipを明示する。

### 8.2 混成 Stock generation

| Component set | 記録された主な抽出世代 | 注意 |
|---|---|---|
| Display base | ROW ZUI 16.1.10.147 / vendor Android 14 | `proprietary-files.txt:1-2`; M9.245 accepted Stock gralloc/vmmem pair |
| Camera / sensor / audio supplements | ZUX/ZUI 17.5 1.5.10.106 | `camera-vendor.mk:1-3`, `sensors-vendor.mk:1-2`, `audio-vendor.mk:1-3` |
| QTI video Codec2 private HIDL | ZUI 16.1.11.187 family | `Android.bp:5411-5467`; M9.627 |
| vendor ramdisk / DLKM | ZUI 16.1.11.187, kernel 6.1.68 generation | BoardConfig comments; M9.625/M9.626 |
| Widevine/OEMCrypto/Dolby/HDCP | Lenovo Stock curated payload | `stock-vendor.mk:5-75`; exact per-file source generationは一元表がない |

この混成は無作為ではなく、componentごとにruntime acceptanceを得た世代を固定した
結果である。ただし `proprietary-files.txt` 冒頭だけでは全blobの個別source packageを
復元できない。新規抽出では「このfileはどのStock package/hashから来たか」をmanifest
化し、既存の曖昧さを増やさないこと。

## 9. Tree 横断 component ownership

### 9.1 Wi-Fi

- framework service、hostapd、supplicantはLineage/Qualcomm source
  （`device.mk:273-285`; `BoardConfig.mk:322-336`）。
- driver/module、firmware、WCNSS config、legacy HALはStock vendor generation。
- source GKIはdriverをbuildせず、`RFKILL=y` だけをcoreにbuilt-inする。
- `packages/modules/Wifi` row107はgeneric overlay hookを提供し、device RROが
  APF v4とsoftware PNOを選ぶ（`WifiResOverlay.../config.xml:8-16`）。

旧HALが数値6000をlegacy semanticsで扱う一方、Lineage NetworkStackはAPF v6と解釈
したためIPv6/NDPがstaleになった。APF kill-switchは診断だけで削除済み。hardware PNO
は`not supported`を返すためsoftware PNOを明示する（M9.517）。Stock module/config pair、
APF4、software PNOは一つの互換契約として更新する。

### 9.2 Display / protected media

- SurfaceFlinger compatibilityは`frameworks/native` row070。
- protected-video transition、secure exit、PowerOn guard、present fence実装はshared
  QTI SM8650 display row090。
- common/Stock-orientedなSurfaceFlinger/QTI/gralloc値は
  `vendor.prop:59-76,78-143,165-168`、TB321FU固有runtime selectorは
  `debug.display.tb321fu_*` の`vendor.prop:77,144-164`である。後者は`debug.*`という
  名前でもtrace enableではなくQTI HALの挙動選択で、Android `ro.debuggable`とは
  無関係。前者までTB321FU selectorと一括分類しない。
- composer/allocator/color/demura serviceと多くのdisplay ABIはvendor prebuilt/source
  mixed。Stock `libgralloccore`とM9.645 `libvmmem`はsecure-buffer contractのanchor。

現行の可視Prime経路はM9.245型protected client targetで、secure videoを強制SDEに
する設計ではない。M9.240のgpu-only SDEとM9.244のRGB hole-punchはpanel blackを生じ、
M9.643/M9.644のsource-gralloc protected heapはbuffer leakまたはSMMU/display-reset
stormを生じた。M9.645でexact Stock pairへ戻した。

### 9.3 Media / Codec2

- framework側はsoftware fallbackとCCodec/C2 legacy ABI bridge（`device.mk:86-92`,
  patch row050）。
- vendor側はQTI audio `default2`、QTI video `default`、Dolby/Vision、software storeを
  processごとに所有させる。
- QTI video serviceはStock 264-byte `ComponentStore` allocationを持つため、新しい
  Lineage HIDL 1.2 constructor（280 bytes必要）と混ぜると16-byte overflowする。
  `.qti.so` 6-library familyをprocess-privateに固定し、public Lineage familyとDolby
  familyを置換しない（M9.627; `Android.bp:5411-5477`）。

このfamilyは6 libraries + 1 `vendor.qti.media.c2@1.0-service` binary、計7 runtime
files / 9 storesのhash・PID/owner contractとして検証する。
init restartでstartup crashを隠す案は不採用である。

### 9.4 Camera

camera provider、CamX/CHI、DSP/RFS、sensor/eeprom modulesは主にZUX/ZUI 17.5
1.5.10.106 Stock blobs（`vendor/lenovo/kirby/camera/camera-vendor.mk`）。deviceはsmall constructor library
`libtb321fu_camera_sigpipe_guard`を供給し、extract fixupでproviderにDT_NEEDED追加する
（`extract-files.py:88-89`; guard source `init/tb321fu_camera_sigpipe_guard.c:11-17`）。
これはproviderがclient teardownのSIGPIPEで落ちる互換性対策である。

QTI AVC encoderのsurface-input pathはcamera recordingでallocation/finalizeに失敗した。
source `vendor/lenovo/kirby/proprietary/vendor/etc/media_codecs.xml:285-306`
（runtime `/vendor/etc/media_codecs.xml`）はQTI AVC encoderをdisableし、software
`c2.android.avc.encoder`を先に公開する。M9.634は実ファイルとruntime hash、H.264/AAC
recordingを検証した。QTI encoderが直るまではtemporary performance debtだが、無条件
framework retryやcrash suppressionより故障範囲を1つのvendor configへ閉じ込めている。
ただしこれは抽出済みfileへのcurated手編集で、`proprietary-files.txt:426` は同fileを
再抽出対象にする一方、`extract-files.py` に再適用fixupがない。現状のまま再抽出すると
fallbackが消え得るため、再抽出前後の保全手順を必須とし、最終的にはdeterministic
blob fixupまたはoverlay可能なsource configへ移す。

### 9.5 DRM / Widevine

Stock Widevine non-updatable APEX、OEMCrypto、DRM/CAS、HDCPはvendor `stock-vendor.mk`
所有。`zz-tb321fu-drm-widevine-lazy-override.rc:1-22` はStock serviceをearly eager start
させずAIDL request時に起動する。protected playbackはさらにStock identity、private
Codec2、display secure-buffer、Stock gralloc/vmmemの全契約に依存する。

Widevine L1/HDのためにframeworkへ端末固有DRM bypassを入れない。M9.645で一時的に
見えたL3は失敗実験後のPrime `DrmFallbackLevel=L3` persisted stateであり、OS Widevine
downgradeではなかった。app dataの一般消去を設計手順にしてはならない。

### 9.6 Audio / Bluetooth audio

Audio framework、HIDL interface wrapper、CAF PAL/primary HAL sourceと、Stock
`audio.primary.pineapple`、PAL/AGM/ACDB/mixer/firmwareを組み合わせる
（`BoardConfig.mk:40-58`; `device.mk:55-84`; `audio-vendor.mk:1-33`）。Stock
sound-trigger blobをsource STHALがshadowしないよう
`BOARD_SUPPORTS_OPENSOURCE_STHAL=false`。Bluetooth A2DP offloadはvendor QTI backend、
UART deep-sleep correctnessはsource-built `msm_geni_serial.ko` overrideが担う。

QTI audio/Dolby storeはROW 1.0 private pair、QTI videoだけはZUI .187 full familyであり、
「Codec2 HIDLを全部同一世代へ統一」してはならない。

### 9.7 Recovery、USB、folio

RecoveryのQTI DRM selection、UI、filtered fstab、firmware/audio module load、manual ADB
gadget transitionはdevice-owned。ADBは `Advanced -> Enable ADB` の物理操作までdefault
off（`product.prop:5-6`; `init.recovery.qcom.rc:52-55`）。

USB hostはStock UCSI/DWC3に3 module overrideとgeneric system/core compatibilityが重なる。
Port0 accessoryのpositive evidenceはあるが、DWC3 binary patchは長期source ownership
ではない。folioはdevice small daemon + standard `SW_LID`/framework overlayに閉じ込め、
Lenovo private framework改変を避ける。

## 10. 変更分類 inventory

| 分類 | 現行の代表例 | 保守方針 |
|---|---|---|
| upstream/LineageOS標準 | core/full tablet product、A/B update_engine、GKI common source、framework software codecs | local forkを作らず通常syncを基準にする |
| Qualcomm共通実装 | CAF common、SM8650 audio/display/USB/power、QTI sepolicy/VINTF matrix | generic correctness/build fixとしてupstreamし、device値を混ぜない |
| Lenovo Stock由来 | DTB/DTBO、vendor modules/DLKM、camera/audio/display/DRM blobs、Stock identity | 世代、hash、extraction source、ABI pairを固定 |
| TB321FU固有の必須実装 | RFKILL built-in、RRO/init/fstab/SELinux、Recovery UI/manual ADB、folio bridge、UCSI/serial fixes | device/kernel vendor boundaryへ限定しgateを付ける |
| 互換性workaround | APF4/software PNO、private C2 family、camera SIGPIPE、software AVC、Stock libvmmem、DWC3 binary patch、display selectors | root cause/removal conditionを保持し、upstream更新で自動削除しない |
| 過去のbring-up用または診断用 | `source_patches/.../diagnostic/`、local Lenovo kernelのUSB trace、旧rawdump/watch tools | production manifestへ戻さず、bounded investigation時だけ明示選択 |
| 撤回済み・再導入禁止 | M9.643/644 protected heap、M9.240 gpu-only、M9.244 hole-punch、M8.354 force-HOST、auto Recovery ADB、DLKM omission、StrongBox false publication | 新しい独立仮説・rollback・full qualificationなしに復活させない |
| 根拠不足・追加調査対象 | source GKIとMSM UAPIのmanifest pin、非Git Lenovo kernel tree、per-blob source manifest、DWC3 source replacement、DT/DTS ownership | 技術的負債として下記手順で閉じる |

## 11. Decision ledger

| 判断 | 採用案 | 退けた案 | 理由 | 根拠commit/milestone | 現在も有効か |
|---|---|---|---|---|---|
| Kernel core | official 6.1.112 GKI Image-only + Stock peripherals | full Stock prebuilt Image継続、または一度にfull source kernel移行 | common core再現性を得つつDT/module riskを分離 | M8.540-M8.601; device `8fdbb00` | 有効 |
| WLAN rfkill | GKI built-in `CONFIG_RFKILL=y` | missing `rfkill.ko`のまま、vendor cfg80211 source化 | Stock WLAN importsを最小変更で満たす | M8.543; config fragment | 有効 |
| DT/module ownership | exact Stock binaryを保持 | guessed DTS/DTBO/source module一括移行 | source/KMI/board evidence不足 | M8.540/M8.601 boundary | 暫定（KERN-DT-001） |
| DLKM OTA | exact両imageを14-partition contractへ含める | 12-partition OTAで省略 | omissionがtarget slotから両partitionを削除しboot不能化 | device `b4dc42a`; M9.625/626 | 必須 |
| Product identity | source codename `kirby` + app SKU `TB321FU` | app-facing `kirby`へ統一 | Prime HD/L1 allowlistがSD/L3へ退行 | device `8fad8e4`; M9.645 | 有効 |
| Wi-Fi APF | APF v4 clamp + software PNO | vendor report 6000をAPF6として使用、HW PNO retry | IPv6/NDP staleとPNO not-supportedを再現 | M9.517; row107 | 有効 |
| QTI video C2 ABI | private Stock `.qti.so` six-lib family | public current Lineage HIDL family | 264-byte allocationに280-byte constructorを書き16-byte overflow | vendor `1c38863`; M9.627 | 必須 |
| Camera AVC | software `c2.android.avc.encoder` fallback | broken QTI AVCをadvertise、framework retry loop | exact final recordingでQTI allocation failure、software pass | vendor `d8daa87`; M9.633/634 | 暫定（MEDIA-CAMERA-001） |
| Protected video composition | M9.245 protected client-target path | gpu-only SDE、RGB hole-punch、protected RGB suppression | rejected lanesはphysical black、accepted pathはvisible/continuous | M9.245/M9.634 | 有効 |
| Secure buffer implementation | 現行source-GKI header setではexact Stock gralloc/vmmem pair | source gralloc qcom-display heap、allocator allow、DMA32 secure heap | source libvmmemは現行header setでioctlを欠く。KERN-PROV-002解消後にsource版を再評価する。代替heap案はleak、SMMU fault、display reset。kernel案はflash前撤回 | vendor `b5ae0e0`; M9.645 | 必須 |
| StrongBox | publicationしない、TEE KeyMintを維持 | unusable SPU StrongBox serviceをadvertise | `SB KM is unavailable` deterministic abort、featureもfalse | M9.629/M9.634 | 有効 |
| Recovery ADB | physical menuまでdefault off | boot時root ADB auto-start | release hardening/security contract | M9.617/M9.635; product/init policy | 有効 |
| UCSI GPIO | legacy GPIO359 path default off | hard-coded global GPIO writeを常時使用 | speaker/USB actor collision | M8.237; override hash | 有効 |
| Bluetooth UART | nested PM voteを除くsource module | Stock serial module | D-state/shutdown hangをrawdumpで特定、stress pass | M9.392 | 有効 |
| USB DWC3 | M8.365 bounded binary patch | M8.354 force-HOST、unmodified stale bounce | force-HOSTはtransport loss、M8.365はaccessory positive | M8.355/M8.365/M8.388 | 暫定（KERN-USB-001） |
| Shared source ownership | generic implementationだけ24-row stackに保持、value/glueはdeviceへ | hidden post-sync edits、全実装をproperty化 | implementation hookの有無に沿い再現性とupstream性を両立 | device `95dcd09`; M9.635 | 暫定（SOURCE-UPSTREAM-001） |

この列の語彙は、現行契約から外せない`必須`、現行判断として再評価条件のない`有効`、
debt IDの閉鎖時に再評価する`暫定（ID）`の3値とする。`撤回済み`はledgerへactive案として
置かず、次節の禁止一覧で管理する。

## 12. 撤回済み方式と再導入禁止条件

1. **M9.643/M9.644 protected-buffer heap実験**: source grallocが
   `qcom,display` bufferをsecure SDEへ貸し、permissionなしでは164 MiB leak、permission
   追加後はSMMU faultと6回のdisplay resetを起こした。`GFP_DMA32` CP_PIXEL案もpackage/
   flash前にreverse済み。release fixとして再導入しない。
2. **M9.240 gpu-only secure SDE / M9.244 RGB hole-punch**: composition acceptedでもpanel
   black。M9.245 protected client targetが後続正本。
3. **M8.354 DWC3 force-HOST**: normal gadget transportを失いphysical fastboot rollbackを
   要した。現行M8.365 patchと混同しない。
4. **Public Lineage Codec2 HIDLをStock QTI serviceへ戻すこと**: deterministic object
   overflowを再導入する。service restartやfatal suppressionはfixではない。
5. **DLKMをOTAから外すこと**: releasetoolsがlogical partitionを削除する。
6. **SPU StrongBoxをfeature/backend確認なしに再publicationすること**: old 87秒abortを
   再導入する。Stock kernel/SPU laneで実装を先に証明する。
7. **Recovery ADBのboot自動start**: releaseのphysical-enable contractを破る。
8. **retired rawdump/FBE/classpath/USB/per-frame traceをproduction patchへ戻すこと**:
   `source_patches/.../diagnostic/` はexplicit diagnosticのみ。現行 vold はbase commit。
9. **app-visible identityを一律`kirby`にすること**: source ownership renameとStock DRM
   identityは別問題である。

禁止条件は文章確認だけにせず、変更時に次のstatic/runtime detectorへ対応付ける。

| 禁止対象 | Static detector / marker | 再調査時に必須のruntime gate |
|---|---|---|
| M9.643/644 protected heap | Stock gralloc/vmmem 2 hash、active patchに`qcom,display` heap permissionや`GFP_DMA32`追加がないこと | SMMU/reset/leak監視 + Prime stream/download + sleep/wake |
| M9.240/M9.244 composition | gpu-only/hole-punch propertyまたはbranchがactive sourceにないこと、M9.245 selector値 | visible protected video、seek/sleep/wake、SF/composer continuity |
| M8.354 force-HOST | staged `dwc3-msm.ko` exact hashとM8.365 generator、force-HOST diff不在 | Port0/Port1、gadget、accessory、charging |
| public C2 HIDL family | `vendor/lenovo/kirby/Android.bp:5411-5477` の6+1 private family | component preflight 7/7 + 9/9、ten boot、VTS、camera/Prime |
| DLKM omission | `AB_OTA_PARTITIONS` 14件とdynamic list内の両DLKM、2 prebuilt image hash | target-files/OTA 14/14 coherenceとboot |
| StrongBox再publication | StrongBox HAL/feature/process不在、`tools/tb321fu_release_keymint_nonpublication_gate.sh` | TEE key operationと95秒fatal window |
| Recovery ADB autostart | `product.prop:5-6` と `init/init.recovery.qcom.rc:52-55` | boot時ADB不在、物理Enable後だけADB、Android復帰 |
| retired diagnostic patch | `manifest.tsv` にdiagnostic file不在、patch `check` / `reverse-check` | 対応component reproducer。診断をproduction baselineへ昇格しない |
| app-visible all-`kirby` | `lineage_kirby.mk:17-44` とproduction host gateのpartition identity checks | Prime HD/L1/default security request |

## 13. 現行 release / build で守る不変条件

- canonical device/lunch/outputは`kirby`、model/app SKUは`TB321FU`、fastboot productも
  `kirby`。
- source GKIは6.1.112 Image-only、`RFKILL=y`。DTB/DTBO、vendor modules、両DLKMは
  accepted Stock generationを維持する。
- A/B OTAはexact 14 partitions、dynamic partitionは7、両DLKMは存在しhash一致。
- current boot/vendor SPLは`2025-11-05`、shipping API levelは34。Stock世代を変える際は
  gate期待値も同じ判断で更新し、単なる日付上書きにしない（`BoardConfig.mk:224-225,344`）。
- AVB flags 0、Stock rollback floor、productionはprivate 4-role keyと全container/APEX/
  OTA attestationを通す。public AOSP keysはproduction不可。
- `userdebug`でも`ro.debuggable=0`, `ro.adb.secure=1`, SELinux Enforcing、FBE encrypted。
- Recovery ADBはphysical enableまでoff。GAppsは別のofficial ZIPでreleaseにbundleしない。
- StrongBoxをadvertiseせずTEE KeyMintを保つ。
- Codec2はQTI video7-file exact family、9-store ownership、Dolby/ROW family分離。
- Cameraはprovider SIGPIPE guardとsoftware AVC fallbackを維持。
- Protected playbackはM9.245 policy + accepted Stock gralloc/vmmem pair。M9.643/644 heap
  branchを含めない。
- Wi-Fiはexact ZUI module/config + APF4 + software PNO。DeviceConfig kill-switchを
  persisted workaroundにしない。
- slot/partition imageを更新する際はmatching vbmeta graphを更新し、unrelated slot、
  userdata/metadata、safe Recoveryを暗黙に触らない。

## 14. 既知の技術的負債、暫定実装、未確認事項

| ID | 状態 | 影響 / 閉じ方 |
|---|---|---|
| KERN-PROV-001 | source GKI directoryがmanifest外・非Git、standalone release `Image` hashがBOMにない | official tag URL/archive SHAとcompilerは判明するが`repo sync`だけで復元不能。pinned manifest projectまたはverified fetch ruleにし、各releaseのstandalone `Image` hashも記録 |
| KERN-PROV-002 | MSM UAPI archiveの生成元不明。root ad-hoc repoがmanifest管理下の18 nested prebuilt projectをgitlinkで包む | repo sync/ownership衝突を避けるためarchiveをdevice treeまたは独立manifest projectへ移し、source revision/生成command/hashを記録してroot `.git`を解体 |
| KERN-VENDOR-001 | `kernel/lenovo/TB321FU` が非Git・manifest外、`kernel/lenovo/out/*`の保全方針もない | override source revisionをcommit可能なprojectへ移し、current modificationsとbuild recipeをclean patch化。out-treeを正本にしない |
| KERN-MOD-001 | UCSI/serial staged `.ko` がunstrippedで、保持理由が未記録 | 再生成前にsymbol/KMI/hash/sizeをbaseline化し、strip方針と再現commandを記録 |
| KERN-USB-001 | DWC3はStock ELF binary patch | source equivalentをr487/KMI contractでbuildし、Port0/Port1/gadget/accessory/charging regressionを通して置換 |
| KERN-USB-002 | override READMEは2 moduleだけだが実際は3 module package | README/build verifierをactual wildcard resultへ一致させる |
| KERN-DT-001 | DTS/DTBO source ownershipなし | Stock update時はbinary hash固定。source移行は別phaseでdtc diffと全hardware gateが必要 |
| KERN-DT-002 | unreferenced `prebuilt/dtbo.img` がactive `dtbo_full.img` とbyte同一で重複 | dead assetかfallbackかを履歴で確定し、別source changeで削除または用途を明文化。更新時はactive fileを取り違えない |
| BLOB-PROV-001 | blobごとのsource package/hash表が一元化されていない | extraction manifestにStock build、partition、input hash、fixup、output hashを追加 |
| MEDIA-CAMERA-001 | QTI AVC encoderをdisableしsoftware fallback。抽出済みXMLへの手編集で再適用fixup未実装 | performance/powerと再抽出耐性のdebt。deterministic fixup/source config化し、vendor surface-input fix後にのみ再enableしてcamera/third-party/thermalを再検証 |
| SOURCE-UPSTREAM-001 | 24 shared repo patchが残る | generic changeをupstream/maintained common repoへ移し、private post-sync patch count 0を目標 |
| RELEASE-HEAD-001 | current M9.645 HEADはM9.634後続でclean production qualification未完了 | operator quality、empty-output/ccache-disabled full build、production gate、source tagを完了するまでM9.634をpromoted releaseとする |
| VINTF-AUDIT-001 | device manifestにWi-Fi-only tabletでは非中核のlegacy QTI/IMS/ANT declarationもある | vendor fragment/runtime serviceとの対応を更新時に監査。optional/宣言をfeature supportと扱わない |
| DRM-PROV-001 | Widevine/Dolby/HDCPの個別Stock generationが一元表で不明 | 公開可否を含むrelease BOMを作る。推測でbase generationを割り当てない |
| DOC-STATE-001 | root `AGENTS.md` snapshotはM9.634止まりでactive progressのM9.645より古い | 安全規則はAGENTSを正本としつつ、次回許可された文書更新でsnapshotを最新frontierへ短く更新する |

推論: source GKI、Stock 6.1.68 modules、複数Stock vendor generationの混成は現在の
runtime evidenceでは成立しているが、将来の大幅なGKI/KMIまたはvendor ABI更新では
偶然の互換性に依存する箇所が増える。したがって一括uprevよりcomponent単位のpair
更新とfailbackが安全である。この推論は、現行混成が将来も互換であるという保証ではない。

## 15. 更新時の影響確認手順

### 15.1 LineageOS / upstream sync

1. `source_patches/lineage-23.2/manifest.tsv` の24 base commitと対象repoを固定する。
2. `tb321fu_source_patch_stack.sh prepare-sync` のguarded flowでexport済み変更だけを
   外し、backup refとclean stateを確認する。unrelated dirty stateを混ぜない。
3. bounded `repo sync`後、各patchを意味単位でrebaseする。obsolete patchをbuildが通る
   だけの理由で保持しない。
4. `status/check/apply/reverse-check`を通し、generic hook/value ownershipを再監査する。
5. affected narrow target、fresh-output full build、VINTF、SELinux、AVB/OTA、component
   runtimeの順に検証する。row050/070/090を触る場合はcamera/Prime/sleep-wakeが必須。

### 15.2 GKI tag更新

1. source URL/tag/archive SHA、kernel version、compiler、configをmanifest/BOMへpinする。
2. `Image-only`、`SKIP_DTBS`、prebuilt header、RFKILL fragmentに加え、
   `BOARD_INCLUDE_DTB_IN_BOOTIMG`、`TARGET_NEEDS_DTBOIMAGE`、`TARGET_PREBUILT_DTB`、
   `BOARD_PREBUILT_DTBOIMAGE`、`BOARD_KERNEL_SEPARATED_DTBO` と`--dtb`引数の整合を
   静的checkする。
3. Stock vendor-ramdisk/DLKM全moduleのKMI/import、load order、unknown symbolを比較。
4. DTB/DTBO/DLKMは同時にuprevしない。first candidateはGKI Imageだけを変えて差分を
   一変数にする。
5. boot-chain、boot timing、3-cycle reboot、Wi-Fi、audio、camera、USB、folio、
   Codec2/Prime/KeyMintを再実行する。新しいregressionなしにbaselineを更新しない。

### 15.3 Stock ROM / DTB / module / blob更新

1. exact Stock build identity、boot/vendor SPL、shipping API level、archive/partition/file
   input hashを記録する。
2. DTB/DTBO、vendor ramdisk、system/vendor DLKM、WCNSS/firmwareの世代pairを作り、
   cross-generation substitutionを明示する。
3. 再抽出前にcurated生成物の手編集一覧を固定する。特に
   `vendor/lenovo/kirby/proprietary/vendor/etc/media_codecs.xml:285-306` は現在
   `extract-files.py` fixupで再生されないため、消失をfail-closed検出し、同じ変更で
   deterministic fixup/source config化するか明示的に再適用する。その後
   `proprietary-files.txt`を再抽出し、ELF DT_NEEDED/SONAME、VINTF fragment、init service、
   SELinux label、public library collision、module `prefer/overrides` をdiffする。
4. private Codec2はprocess family単位、displayはgralloc/vmmem/mapper/composer単位、audioは
   primary/PAL/AGM/config単位、cameraはprovider/CamX/DSP/config単位で更新する。
5. target-filesから実image/hash/ownerを確認し、14/14 OTA、AVB flags/rollback、full
   production signing gateを通す。timestampだけで採用しない。

### 15.4 Blob単体更新のcomponent gate

- Wi-Fi: module/config/firmware hash、APF report=4、software PNO、IPv4/IPv6/NDP、screen-off。
- Display/DRM: Stock pair hash、HD/L1/default security request、stream/download、exact seek/
  sleep/wake、boot/SF/composer PID、SMMU/reset/import/fence counters。
- Codec2: 7/7 file hash、9/9 owner、ten-boot first PID、official VTS、local/camera/Prime。
- Camera: provider guard、front/rear、photo/video、H.264/AAC、third-party、PID/fatal/thermal。
- Audio: service publication、speaker/stereo、mic、A2DP/HFP、USB audio、suspend/reboot。
- Security: no false StrongBox、TEE key operation、Gatekeeper/Keystore PID、95秒fatal window。

## 16. 新任保守担当者向け変更判断フロー

1. **正本を決める**: source HEADを直すのか、promoted M9.634 releaseを再現するのかを
   最初に宣言する。両者のrevisionを混ぜない。
2. **ownerを決める**: device value/config、shared generic implementation、Stock binary
   ABI、kernel hardware behaviorのどれかに分類する。
3. **現行contractを列挙する**: file/module/service/VINTF/property/SELinux/partition/hashと、
   それを消費するprocessを特定する。
4. **既知の撤回案を検索する**: decision ledgerと「再導入禁止」を確認し、同じ方式なら
   新しい反証と独立rollbackなしに進めない。
5. **最小の正しい層で直す**: existing generic hookがあればvalueをdeviceへ置く。hookが
   なければgeneric implementationをshared repoに置き、TB321FU hard-codeを避ける。
   Stock consumer ABIならextract-time private rename/shimを優先する。
6. **一変数candidateにする**: kernel/DT/module、display/DRM、Codec2 family、partition/AVBを
   無関係に束ねない。
7. **host evidenceを先に作る**: build graph、ELF/KMI、VINTF、SELinux、image content、
   AVB/OTA coherence、rollback imageを確認する。
8. **risk相応のruntime gateを選ぶ**: shared/display/kernel/boot変更はsmokeだけでなく既知
   reproducerとPID/hash continuityを要求する。
9. **採用/撤回をsourceへ反映する**: rejected candidateをactive override/property/patchに
   残さない。diagnosticはmanifest外archiveへ移す。
10. **BOMと文書を更新する**: source revision、Stock generation、hash、artifact、removal
    condition、未確認事項を更新してからbaseline/tagを動かす。

## 17. 根拠 index

### Current source / commits

- `device/lenovo/kirby/BoardConfig.mk`, `device.mk`, `lineage_kirby.mk`,
  `source_patches/lineage-23.2/{README.md,manifest.tsv}`。
- `vendor/lenovo/kirby/{Android.bp,kirby-vendor.mk,stock-vendor.mk}`、
  `device/lenovo/kirby/{proprietary-files.txt,extract-files.py}`。
- device commits: `8fdbb00`（現行tree集約）、`b4dc42a`（DLKM/release source）、
  `0839578`（M9.634 tag）、`457e33d`（tag後のpromotion文書のみ）、`95dcd09`
  （ownership縮小）、`8fad8e4`（identity/validation）。
- vendor commits: `1c38863`（curated Stock payload/private C2）、`d8daa87`（M9.634 camera
  fallback tag）、`b5ae0e0`（Stock libvmmem）。

### Design / milestone

- `20260713_m8.540_source_built_gki_first_boot.md`
- `20260713_m8.600_source_gki_phase1_runtime_validation.md`
- `20260713_m8.601_source_gki_gate7_promotion.md`
- `20260720_m9.392_msm_geni_bluetooth_shutdown_fix.md`
- `20260725_m9.517_zui_wifi_apf_v4_compat.md`
- `20260802_m9.625_m9.626_clean_recovery_install_dlkm_ota_fix.md`
- `20260805_m9.627_qti_c2video_stock_hidl_abi_closure.md`
- `20260805_m9.629_strongbox_nonpublication_release_fix.md`
- `20260806_m9.633_m9.634_camera_avc_fallback_final_release.md`
- `20260806_m9.635_source_tree_device_ownership_reduction.md`
- `20260809_m9.645_prime_release_stabilization_rebaseline.md`

### Artifact summaries

- source archive/provenance:
  `/mnt/ssd2/tb321fu_image_backups/m8541_source_gki_tree_20260713_032727/summary.txt`
- source-GKI promotion:
  `/mnt/ssd2/tb321fu_image_backups/source_gki_phase_command_plan_m8598_20260713_061344/phase1_pipeline_harness_retry2_20260713_105202/promotion_record_after_human/promotion.md`
- M9.627 component ownership/VTS/ten-boot summaries:
  `/mnt/ssd2/tb321fu_image_backups/m9627_media_c2video_fixed_candidate_20260803_7kZy5J/`
- M9.634 release final pass:
  `/mnt/ssd2/tb321fu_image_backups/m9634_owner_signed_release_build_20260806_DOkEu0/production_host_gate_retry2/summary.env`
- M9.634 OTA coherence:
  `/mnt/ssd2/tb321fu_image_backups/m9634_owner_signed_release_build_20260806_DOkEu0/ota_target_files_coherence_final/summary.env`
- M9.634 KeyMint/Codec2 runtime:
  `.../final_ota_keymint_nonpublication_20260806_102851/summary.env`,
  `.../final_ota_codec2_root_exact_20260806_103412/summary.env`
- M9.645 rejected kernel scope and accepted pair:
  `/mnt/ssd2/tb321fu_image_backups/m9645_rejected_dma32_kernel_scope_20260808`,
  `/mnt/ssd2/tb321fu_image_backups/m9645_prime_m9245_binary_rebaseline_20260808`

## 18. 文書自身の更新条件

次のいずれかが変わったら、本書のsource HEAD、asset ledger、decision ledger、debt、
invariantを同じchangeで更新する。

- promoted release/tag、product identity、partition/AVB/OTA contract。
- GKI tag/config/compiler、DTB/DTBO、vendor ramdisk override、DLKM hash。
- Stock extraction package、private Codec2 family、camera/audio/display/DRM ownership。
- 24-row patch stackの追加・upstream・削除。
- M9.645後続のclean production qualification、またはrejected designの再調査開始。
- root `AGENTS.md` のCurrent Working Snapshotとactive progressのfrontier不一致。今回の
  編集許可は2成果物だけなのでAGENTS自体は変更せず、DOC-STATE-001として残す。

古いmilestoneは削除せず、その時点の事実として残す。ただし現在の判断は必ず現行
sourceと後続commitを優先し、古い`pending`/旧path/旧patch countを現行状態へ持ち込まない。
