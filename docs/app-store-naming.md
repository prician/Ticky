# App Store 命名与 ASO

- **状态**：已确认（2026-12-18）
- **适用范围**：App Store 商店页文案（美区 / 简体中文）
- **取代**：[MVP PRD](prd/mvp.md) 中「产品名中不使用连字符 `-`」的旧约束；商店页名称以本文为准。

## 已确认的商店页命名

| 字段 | 值 | 字符数 / 上限 |
| --- | --- | --- |
| Title（English U.S.） | `Ticky - Running Metronome` | 25 / 30 |
| Subtitle（English U.S.） | `Slow Jogging Cadence Trainer` | 28 / 30 |
| Title（简体中文） | `Ticky - 超慢跑步频节拍器` | 16 / 30 |
| Subtitle（简体中文） | 待定 | - |
| Keywords（简体中文） | `慢跑,跑步,节拍,步频训练,配速,心率,运动,健身,watch,间歇跑,有氧,马拉松,夜跑,减脂,燃脂,训练计划,跑步机,步频器,体能训练,骑行` | 72 / 100 |
| Keywords（English U.S.） | `bpm,spm,treadmill,interval,workout,fitness,watch,heart rate,zone,tempo,pace,outdoor,marathon,step` | 97 / 100 |

- 分隔符统一用 `-`（不用冒号 `：` / `:`）。
- 桌面图标名由 `CFBundleDisplayName` 决定，当前为 `Ticky`，与商店页标题互相独立。
- 名称全球唯一：`Ticky - 超慢跑节拍器` 在 App Store Connect 已被占用（在架搜不到，应为他人草稿或下架保留），已改用 `Ticky - 超慢跑步频节拍器` 并成功保存（2026-12-18）。

## 备选 Title（English U.S.，按顺序退）

1. `Ticky - Running Metronome BPM`（29）
2. `Ticky - Run Metronome`（21）
3. `Ticky - Running Cadence SPM`（27）

## 理由

- `metronome` 是美区搜索量最大的词根，`running metronome` 是其跑步向组合词，放 Title。
- `cadence` 是跑步场景的高意向词，`slow jogging` 是细分品类词，一起放 Subtitle。
- `spm`（App 内实际使用的步频单位）在美区搜索量低，不进 Title/Subtitle，只在 Keywords 兜底；`bpm` 同样是搜索词，放 Keywords。
- Keywords 不重复 Title / Subtitle 已出现的词。
- 不在名称里使用 `Apple Watch` 等 Apple 商标，`watch` 只放 Keywords。

## 备注

- Title、Subtitle 各上限 30 字符，Keywords 上限 100 字符，均在 App Store Connect → App 本地化（English U.S.）里填写。
- App 处于「准备提交」前可改名称；被占用时 App Store Connect 会即时提示。
- 日韩本地化名称未定，后续补充。
