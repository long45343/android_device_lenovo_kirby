# TB321FU device / kernel / vendor 設計書 Opus 5 review

Date: 2026-08-09 JST
Reviewer: Claude Opus 5, high effort, Plan mode
Session: `tb321fu_claude_opus5_docreview`
Reviewed draft: `20260809_tb321fu_device_kernel_vendor_design_rationale.md`
Review boundary: read-only。file編集、build、ADB、fastboot、flash、wipe、commitなし。
Completion marker: `OPUS5_REVIEW_COMPLETE`

> Current note (2026-08-10): this is a historical review of the 24-row M9.645
> snapshot. The reviewed findings and their disposition remain valid at that
> boundary, but the current source has 25 rows and the M9.659–M9.669 Recovery,
> system/core, system/sepolicy, fastbootd/fs_mgr, and temporary Recovery-ADB
> changes summarized in the current-source addendum at the top of
> `20260809_tb321fu_device_kernel_vendor_design_rationale.md`.

tmux表示では長い回答の前半がfield形式、後半がtable形式になったため、以下は内容を
欠落させず指定の5列へ正規化したもの。重要度と主張は変更していない。

## Opus 5 指摘

| 重要度 | 対象節 | 指摘 | 根拠 | 推奨修正 |
|---|---|---|---|---|
| Critical | §9.4 / §15.3 / MEDIA-CAMERA-001 | O-01: QTI AVC disableは抽出済みStock XMLへの手編集で、再抽出すると消えてcamera recordingが退行し得る | `proprietary-files.txt:426`は`media_codecs.xml`を抽出対象にするが、`extract-files.py`のfixupはpineapple側だけ。編集はvendor commit `1c38863`とsource XML:285-306にある | 手編集と再抽出リスクを明記し、再抽出時の保全、再適用またはdeterministic fixup化を手順/debtへ追加 |
| High | §2 / §4.2 | O-02: M9.634 manifestの「1,158 projects」は誤り | artifact `repo_manifest.xml`の`project`要素は1,166。production gateのcheck数は158 | 両箇所を1,166へ訂正し、数え方を記す |
| High | §5.4 / §11 | O-03: source `libvmmem`がsecure-owner ioctlを欠くとの説明は恒久欠陥に読めるが、現行source-GKI header set下の条件付き事象 | vendor `Android.bp:3597-3601`はheader setにより`MEM_BUF_IOC_EXCLUSIVE_OWNER`が欠け`-ENOTTY`になると記す | 条件を明記し、KERN-PROV-002とsource版再評価条件へ接続 |
| High | §3 / §5.2 | O-04: architecture図の「vendor = Stock blobs + fixups」はfixup定義のownerを誤らせる | `proprietary-files.txt`と`extract-files.py:62-212`はdevice tree、vendor treeは生成物側 | 図を生成物/curated supplementへ修正し、device owner一覧へ抽出定義を追加 |
| High | §7.1 | O-05: protected playbackのanchorであるStock gralloc/vmmem pairのhashがasset ledgerにない | 実測gralloc `4103dc83...76b7a`、vmmem `3112ecaa...d92b1`。M9.645記録と一致 | ledgerへ2 assetを追加し、pair更新境界を明記 |
| Medium | §9.2 | O-06: `vendor.prop:58-168`全体をTB321FU runtime selectorとする説明は誤り | `debug.sf.*`などcommon値と`debug.display.tb321fu_*`が混在。Opusは後者のうち160-164を例示 | common値とTB321FU selectorの範囲/分類を分離 |
| Medium | §4.2 / §7.1 | O-07: MSM UAPIを「Lenovo Stock由来相当」とするのは無印の推論で、根拠不足分類と矛盾 | archive内headerの生成元対応がなく、commit `5744e70`も`Initial commit`のみ | Stock由来表現を外し、生成元不明とする |
| Medium | §4.2 / KERN-PROV-002 | O-08: `kernel/prebuilts` root repoがmanifest管理のnested AOSP projectを包むrepo-sync hazardが未記載 | default manifestはnested projectsを宣言し、root `.git`はそれらをgitlinkとarchiveとともに追跡 | archiveをdevice/独立projectへ移し、root ad-hoc repo解体をdebtに追加 |
| Medium | §2 / §17 | O-09: release tag後のdevice commit `457e33d`が説明されず、build影響を判断しにくい | tagは`0839578`、`457e33d`のstatはdocuments 5 filesだけ | docs-only promotion commitであることを状態表とcommit indexへ追加 |
| Medium | §7.3 / KERN-VENDOR-001 | O-10: source-built overrideの生成に関係したout-tree pathがなく、再現来歴を辿れない | `kernel/lenovo/out/`にgki、r487-control、fullcontrol、m9392の4 dirがある | lane対応とout-tree保全方針を記載 |
| Medium | §6.2 / §15.2 | O-11: GKI uprev静的checkにDTB/DTBOを決めるBoardConfig変数群がない | `BoardConfig.mk:90-91,130-133`のDTB-in-boot、DTBO false、prebuilt paths、`--dtb`、separated-DTBO false | partition説明とGKI uprev checkへ5変数と`--dtb`を追加 |
| Medium | §13 / §15.3 | O-12: release gateがassertするSPLとshipping API levelがinvariantにない | `BoardConfig.mk:224-225`は`2025-11-05`、`:344`はAPI 34。production summaryもvendor SPLを確認 | invariantとStock更新入力へ追加 |
| Medium | §7.1 / §14 | O-13: unreferenced `prebuilt/dtbo.img`がactive `dtbo_full.img`とbyte同一のdead-asset候補 | 両者のhash/sizeは同一、BoardConfigは`dtbo_full.img`だけ参照 | 重複assetをdebt化し、削除は別変更で判断 |
| Medium | §4.3 | O-14: 文書の8分類と`manifest.tsv` policyが別語彙でcrosswalkがなく、二重管理になる | TSVは`keep_patch`、`generic_patch`、`runtime_patch`、本文はownership/変更分類 | policy列またはcrosswalkを追加 |
| Medium | §2 | O-15: source qualificationのclean/check結果をactive progress冒頭で根拠付けているが、そこに記録がない | active progress冒頭はruntime stateで、repo clean/patch command結果ではない | 実行commandと保存先を記すか、本調査時観測と明示 |
| Medium | 全節 / §1 | O-16: bare file名が複数treeにあり、§1の`file:line`規則だけでは辿りにくい | Recovery rc、camera/vendor mk、kernel driver、Widevine rc、media XMLなどの実pathが異なる | checkout-root相対full pathへ統一 |
| Medium | §7.1 / KERN-PROV-001 | O-17: non-Git/non-manifest GKIなのにstandalone `Image` hashと現行compilerがledgerにない | treeは非Git、Makefileは6.1.112。M8.540のhashはboot imageでstandalone Imageではない | release Image hashとcurrent compilerをBOM/ledgerへ追加 |
| Medium | §18 | O-18: root `AGENTS.md` snapshotがM9.634止まりなのに更新対象に含まれない | AGENTSにM9.635/M9.643/M9.644/M9.645がなく、active progressはM9.645 | 読み順とupdate conditionへAGENTS snapshotを追加 |
| Low | §9.3 / §13 / §15.4 | O-19: six-library familyと7-file contractの差が説明されない | `Android.bp:5428-5468`に6 libs、`:5470-5477`に1 service binary | 6 libraries + 1 service = 7 filesと明記 |
| Low | §11 | O-20: 「現在も有効か」列の語彙が未定義で再評価triggerを読み取れない | `有効`、`必須`、`暫定`等の複数表現 | 3-4値へ固定し、暫定をdebt/removal conditionへ接続 |
| Low | §12 | O-21: 再導入禁止項目に検出手段がなく、どのgateで捕捉するか不明 | §12と§16は確認要求だけで、static marker/check対応がない | 各禁止案へgate/check名またはgrep可能markerを追加 |
| Low | §4.1 | O-22: Sony/Xperia 0件の検索範囲とpatternがなく再現できない | 本レビューでも主要manifest/product/build fileにcase-insensitive 0件を確認 | 対象pathとpatternを記録 |
| Low | §7.1 | O-23: UCSI/serial moduleをunstrippedと記すが、その理由やDWC3との差が不明 | 2 moduleはunstripped、DWC3はStock ELF patch。3 hashは文書と一致 | 保持理由またはstrip予定を記載 |

## Codexによる独立再検証

現行source、各repoのGit object、M9.634 `repo_manifest.xml` / production summary、
M9.645、M9.627、M9.540系文書、prebuilt実hashを再照合した。source patch stackは
`status`、`check`、`reverse-check`をread-onlyで実行し24/24 pass。Opusの指摘を
そのままsource変更へ広げず、許可された2文書内だけで処理した。

## Disposition

| 指摘 | 採否 | 対応内容 | 採用しなかった理由または残課題 |
|---|---|---|---|
| O-01 camera XML再抽出耐性 | 採用 | §9.4、MEDIA-CAMERA-001、§15.3へ手編集、消失条件、fail-closed保全/fixup化を追記 | source fixup実装は今回の許可範囲外 |
| O-02 manifest件数 | 採用 | §2/§4.2を`<project>`要素1,166へ修正しcount commandを記載 | なし |
| O-03 libvmmem条件 | 採用 | §5.4/ledgerを現行header set依存の`-ENOTTY`へ限定し、KERN-PROV-002後の再評価を記載 | なし |
| O-04 extraction owner | 採用 | architecture図、§5.2/§5.4をdevice-owned fixup definition / vendor-generated resultへ修正 | なし |
| O-05 Stock pair hash | 採用 | §7.1にgralloc/vmmem 2 hashとpair更新境界を追加 | なし |
| O-06 display property分類 | 一部採用 | common値とTB321FU selectorを分離。実sourceに合わせ固有範囲を`:77,144-164`とした | Opus推奨の`:160-164`だけでは`:77,144-159`の固有selectorを漏らす |
| O-07 MSM UAPI由来 | 採用 | Stock由来表現を削除し生成元不明へ変更 | なし |
| O-08 nested prebuilt repo | 採用 | §4.2/KERN-PROV-002へ18 gitlink、sync hazard、移設/解体案を追記 | 実移設はsource変更のため未実施 |
| O-09 promotion commit | 採用 | §2/§17へ`457e33d`がtag後docs-onlyであることを追加 | なし |
| O-10 kernel out-tree | 一部採用 | §7.3/KERN-VENDOR-001へ4 dirを「観測された非正本output」として記載 | M9.392以外のlane対応は裏付け不足。out-treeを再現正本とは扱わない |
| O-11 DTB/DTBO変数 | 採用 | §6.2/§15.2へ5変数と`--dtb`整合checkを追加 | なし |
| O-12 SPL/API invariants | 採用 | §13/§15.3へSPL `2025-11-05`とshipping API 34を追加 | なし |
| O-13 duplicate DTBO | 採用 | KERN-DT-002としてhash/size同一、参照なし、別変更での整理を記録 | 今回は文書以外を削除しない |
| O-14 patch policy crosswalk | 一部採用 | §4.3に3 policyと8分類のcrosswalkを追加 | rowごとのpolicy複製は二重管理になるためTSVを正本のまま維持 |
| O-15 qualification根拠 | 採用 | §2を本調査時のread-only観測と明記し、実行commandとartifact未保存を記載 | なし |
| O-16 path解決 | 一部採用 | §1へpath conventionを追加し、camera XML/kernel driver等の重要な曖昧参照をfull path化 | 全bare nameの機械置換は可読性を落とすため、明示的な相対root規則で解決 |
| O-17 GKI Image/compiler | 一部採用 | §7.1/§7.2/KERN-PROV-001へcurrent compilerとstandalone Image hash未収録を追記 | 既存M8.540 hashはassembled boot.imgで、Image hashを創作できない |
| O-18 AGENTS snapshot | 一部採用 | §1/§18/DOC-STATE-001へactive progress優先と将来更新条件を追加 | 作業規則が今回編集を2成果物だけに限定するためAGENTS自体は未変更 |
| O-19 C2 file数 | 採用 | §9.3を6 libraries + 1 service binary = 7 filesへ明確化 | なし |
| O-20 ledger語彙 | 採用 | `必須`/`有効`/`暫定（debt ID）`の3値を定義し既存rowを正規化 | なし |
| O-21 禁止案detector | 採用 | §12に9案のstatic markerとruntime gate対応表を追加 | なし |
| O-22 Sony検索 | 採用 | §4.1へ検索範囲、case-insensitive pattern、除外範囲を追加 | なし |
| O-23 unstripped module | 一部採用 | §7.3/KERN-MOD-001へ理由不明、再生成前のsymbol/KMI/hash/size確認を追加 | 根拠がないため意図やstrip予定は推測しなかった |

採否集計: 採用16、一部採用7、不採用0、合計23。
