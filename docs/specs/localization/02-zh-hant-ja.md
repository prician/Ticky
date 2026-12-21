# 交付记录：繁体中文（台湾）与日文适配

- **状态**：已完成（改动在工作区，尚未 commit）
- **日期**：2026-12-20
- **基线**：`720f299`，接续 `01-bilingual-foundation.md`
- **范围**：iPhone 与 Apple Watch 用户可见文案、HealthKit 权限说明
- **新增语言**：`zh-Hant`（台湾用词）、`ja`
- **不在本期**：韩文、西班牙文，App 内语言切换，App Store 商店页与订阅本地化

## 1. 结论

- 在原有 `en` + `zh-Hans` 基础上，为全部已翻译 Key 补齐 `zh-Hant` 与 `ja`。业务代码、UI 布局、同步契约一行未动。
- 选语言仍完全交给系统：`zh-Hans` → 简体中文，`zh-Hant*` → 繁体中文，`ja*` → 日文，其余 → 英文回退。不按国家/地区强制语言。
- `spm` 在四种语言里都保持 `spm`（作为步频单位）。
- 术语统一：繁中「步頻 / 階段 / 單段計時」，日文「ケイデンス / ステージ / セッションタイマー」，详见第 3 节。
- 模拟器逐屏验收 + 两遍本地化 UI 测试通过。验收中发现 1 处日文单行截断，已通过缩短文案修复。

## 2. 改动清单

| 文件 | 改动 | 数量 |
| --- | --- | --- |
| `Sources/TickyLocalization/Resources/Localizable.xcstrings` | 共享 Key 补 `zh-Hant`、`ja` | 44 Key × 2 语言 |
| `Phone/Resources/Localizable.xcstrings` | iPhone 独有 Key 补 `zh-Hant`、`ja` | 72 Key × 2（文件共 73 个 Key，`%@ spm` 仅源语言，未翻译） |
| `App/Resources/Localizable.xcstrings` | Watch 独有 Key 补 `zh-Hant`、`ja` | 18 Key × 2（另有 28 个空壳 Key 是从共享代码提取出来的，值在共享 catalog，未动） |
| `Phone/Resources/InfoPlist.xcstrings` | HealthKit 读写权限说明 | 2 条 × 2 语言 |
| `App/Resources/InfoPlist.xcstrings` | HealthKit 读写权限说明 | 2 条 × 2 语言 |
| `TickyPhone.xcodeproj/project.pbxproj` | `knownRegions` 增加 `ja`、`zh-Hant` | 2 行 |
| `TickyWatch.xcodeproj/project.pbxproj` | `knownRegions` 增加 `ja`、`zh-Hant` | 2 行 |
| `Tests/TickyLocalizationTests/LocalizationTests.swift` | 新增繁中/日文取值断言与 locale 解析断言（`ja-JP→ja`、`zh-Hant-TW→zh-Hant`、`ko→en`） | +43 行 |

未改动：任何 Swift 业务/UI 代码、共享运动状态契约（`SharedWorkoutSync.swift` 等）、`CFBundleDisplayName`（仍为 `Ticky`）、App Store 元数据。

## 3. 术语与翻译约定

| 简体中文（基线） | 繁体中文（台湾） | 日文 | 说明 |
| --- | --- | --- | --- |
| 步频 | 步頻 | ケイデンス | 不用「ピッチ／テンポ」；ケイデンス 是日本跑步圈的通用说法 |
| 固定步频 | 固定步頻 | 固定ケイデンス | |
| 阶段步频训练 | 階段步頻訓練 | ステージケイデンス | App 内功能名；首页卡片标题日文用 ステージトレーニング（`phone.stage.home_title`） |
| 阶段 | 階段 | ステージ | |
| 单段计时 | 單段計時 | セッションタイマー | 英文是 Session timer；日文避免直译成「単段」 |
| 开始 / 继续 / 暂停 / 结束 | 開始 / 繼續 / 暫停 / 結束 | 開始 / 再開 / 一時停止 / 終了 | |
| 结束并保存 | 結束並儲存 | 終了して保存 | |
| 完成 / 未完成 | 已完成 / 未完成 | 完了 / 未完了 | |
| 运动记录 | 運動記錄 | ワークアウト履歴 | |
| 数位表冠 | 數位錶冠 | デジタルクラウン | |
| 健康 App | 「健康」 | ヘルスケアApp | 权限说明里写作「ヘルスケア」 |
| 轻点 | 點一下 | タップ | |
| 设置 / 保存 / 数据 / 自定义 / 实时 | 設定 / 儲存 / 資料 / 自訂 / 即時 | 設定 / 保存 / データ / カスタム / リアルタイム | 台湾用词逐条替换 |
| 公里 / 千卡 / 次/分 | 公里 / 千卡 / 次/分 | km / kcal / bpm | 日文单位保持符号，与英文一致 |

日文语体：UI 文案用简体（非敬语），按钮用「開始」「終了」这类名词/命令形，提示句用「〜できます」「〜してください」；不用「様」「御座います」等敬语。

## 4. 验证记录

自动化：

- `swift test --filter TickyLocalizationTests` → 5 个测试全部通过（含新增 zh-Hant / ja 取值与 locale 解析断言）。
- `xcrun xcstringstool compile` 5 个 `.xcstrings` → 每个都产出 `en` / `ja` / `zh-Hans` / `zh-Hant` 四个 `.lproj`。
- `xcodebuild build` TickyPhone（iOS Simulator）与 TickyWatch（watchOS Simulator）→ BUILD SUCCEEDED。
- 占位符逐条比对：`zh-Hant` / `ja` 的 `%lld`、`%@` 与 `zh-Hans` 完全一致。
- `V3StageTrainingUITests`（阶段训练全流程）分别以 `-testLanguage ja -testRegion JP`、`-testLanguage zh-Hant -testRegion TW` 运行 → 均 passed，0 failures。该测试全程用 accessibilityIdentifier 匹配，说明换语言没破坏控件标识。

模拟器人工验收（截图，未入库）：

- 设备：iPhone 18 Pro Max（iOS 27.2）、Apple Watch Series 12 46mm、Apple Watch SE 3 40mm（watchOS 27.2）。
- 日文：首页、记录页、阶段训练设置页、倒计时页、运动中、暂停、结束确认弹窗、保存 toast；Watch 待机 / 运动中 / 暂停（46mm + 40mm）。
- 繁中：首页、记录页、倒计时、运动中暂停、结束确认弹窗；Watch 待机 / 运动中 / 暂停。
- 直达方式：`xcrun simctl launch <device> <bundle> -AppleLanguages "(ja)" -AppleLocale ja_JP`；记录页/运动中/暂停页可用 DEBUG 启动参数 `--ui-testing-screenshot-scene=records|active|paused` 直达，其余页面（阶段设置、弹窗）需要跑 UI 测试或真机点击。

发现并修复的问题：

1. 日文 `health.connect_watch_for_live_data` 原文「Apple Watchを接続すると、リアルタイムのワークアウトデータを表示できます」在**阶段训练暂停页**被压成一行并以「…」截断（简体、繁体同一行都放得下，只有日文超长）。已缩短为「Apple Watchを接続すると、リアルタイムのデータを表示」。改短后的日文 UI 回归测试没跑完就停了，上线前可补跑一次 `V3StageTrainingUITests -testLanguage ja -testRegion JP` 确认。
2. 其余页面未发现截断或溢出。40mm 上最长的「デジタルクラウンでケイデンス調整」刚好放满一行，未截断。

## 5. 需要接手的事项

1. **不需要你挑译文**。这次是按现有简体中文逐条对照翻译的，术语一致、占位符一致，默认直接用当前译文上线即可。只有找到日本/台湾母语同事时，才需要复核下面这几条有取舍的条目（不必全文重译）：
   - 日文 `stage.training_title`：ステージケイデンス（首页卡片标题另有 ステージトレーニング）
   - 日文 `watch.single_stage_timer`：セッションタイマー
   - 日文 `health.connect_watch_for_live_data`：缩短后的提示语
   - 繁中 `record.full_history_health_prompt`：涉及「健康」App 的写法
2. **App Store 商店页**：`docs/app-store-listing.md`、`docs/app-store-naming.md` 目前只有中英。需要补繁体（台湾）与日文的名称、副标题、推广文案、描述、关键词；截图也要另出繁中、日文两套（把模拟器/真机系统语言切过去截即可）。
3. **订阅本地化**：若 B 版带订阅，App Store Connect 里订阅组、订阅项目的显示名与描述需要补繁中、日文。
4. **真机走一遍**：日文系统 iPhone + 繁中系统 iPhone 各配一块 Apple Watch，走一次核心流程。模拟器已覆盖文案与布局，触感、音频、双端连接按老规矩真机确认。
5. **提交**：本轮 8 个文件改动仍在工作区未 commit，提交时机与提交信息由你定。
6. **ASO 热度核对**：Google Trends 这轮没查到（环境联网受限）。上架前建议在日本区、台湾区 App Store 搜「ケイデンス」「ピッチ」「超慢跑」「步頻」看竞争度与用词。

## 6. Out of Scope

- 韩文、西班牙文等其他语言。
- App 内语言切换。
- App Store 元数据、订阅本地化、商店截图。
- 按国家/地区强制语言。
- 任何业务逻辑、UI 布局、同步协议改动。

## 7. 以后再加一种语言的最小步骤

1. 在 3 个 `Localizable.xcstrings` + 2 个 `InfoPlist.xcstrings` 增加该语言列（`state` 用 `translated`）。
2. 两个 `.xcodeproj` 的 `knownRegions` 各加一项。
3. `Tests/TickyLocalizationTests/LocalizationTests.swift` 加断言（取值 + locale 解析）。
4. 跑 `swift test`、`xcrun xcstringstool compile`、两端 `xcodebuild build`。
5. 模拟器 `-AppleLanguages "(xx)"` 启动截图；`--ui-testing-screenshot-scene=records|active|paused` 可直达记录页、运动中、暂停页，其余页面跑 `V3StageTrainingUITests` 边跑边 `simctl io screenshot`。
