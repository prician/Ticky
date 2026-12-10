# 后台节拍用「音频后台模式 + longFormAudio 音频会话」保活

核心验收标准要求「垂腕 + 熄屏后节拍稳定播放」。watchOS 在 App 进入后台后会激进挂起，Timer/DispatchSource 计时不可靠。决定：开 Audio Background Mode（`UIBackgroundModes = audio`）+ `AVAudioSession` 配 `.playback` / `.longFormAudio` 并在前台激活一次，用 `AVAudioEngine` 按样本级时间预排节拍，两拍之间用一条连续近静音音频保持会话活跃。

**Considered Options**：
- `WKExtendedRuntimeSession`（self-care）：10 分钟上限，且非自护场景有 App Review 风险 → 弃用。
- `HKWorkoutSession`：与其他健身 App 互斥、会被顶掉 → 弃用。
- `Timer` / `DispatchSource` 计时：后台被挂起 → 弃用。

**Consequences**：
- 必须在真机验证，模拟器比真机宽容。
- 音频会话只在 App 前台激活一次；避免反复 `activate`，否则后台授权可能被破坏。
