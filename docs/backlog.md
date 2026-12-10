# 二期规划（Backlog）

MVP 不做的、留到二期的事，集中记在这里，避免遗忘。按「用户已确认」与「需求自带」标注来源。

## 已确认的二期项

### 1. 震动节拍（Haptic metronome）
- **来源**：Round 1 · Q3，用户确认「不进 MVP，留二期」。
- **内容**：Apple Watch 用触感（震动）按 BPM 提示节拍，作为声音之外/替代的通道。
- **要点**：垂腕 + 熄屏场景下，触感是最省电、最不易被系统干扰的通道，但后台 haptic 有系统限制（涉及 `WKExtendedRuntimeSession` 的时长上限与审核风险、以及与其他健身 App 的会话冲突），实现前需先做一轮技术验证。

### 2. 边听歌/播客边听节拍（音频共存）
- **来源**：Round 1 · Q8，用户确认「MVP 不做，二期落文档」。
- **内容**：音频会话增加 `.mixWithOthers` / `.duckOthers`，让节拍与音乐、播客等其它 App 音频共存。

### 3. iPhone 超慢跑音频播放模块
- **来源**：用户需求第 5 条（MVP 预留、暂不实现）。
- **内容**：实现 MVP 预留的 `AudioPlaybackService`（protocol），在 iPhone 端按 BPM 播放声音节拍。
