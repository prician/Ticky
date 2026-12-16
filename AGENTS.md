# Ticky 工程规则

## 共享运动状态契约：受保护的产品规则

修改以下共享运动状态相关实现前，必须先阅读：

- [共享运动状态契约](docs/specs/v3/02-shared-workout-state-contract.md)
- [iPhone 发起运动时启动 Apple Watch App](docs/specs/v3/01-iphone-launches-watch-workout.md)

受保护范围包括但不限于：

- `Sources/TickyCore/SharedWorkoutSync.swift`
- `Sources/TickyCore/SharedWorkoutSessionCoordinator.swift`
- `Sources/TickyCore/WatchConnectivityWorkoutSyncTransport.swift`
- `Sources/TickyCore/SharedWorkoutEndedOutbox.swift`
- 对应共享运动同步测试

共享运动状态语义是产品契约，不是实现细节。以下内容**不允许**在未得到产品负责人明确确认时修改：

1. 任一端已有运动会话时，另一端点击开始必须加入该会话，不得用一次全新倒计时覆盖。
2. iPhone 点击开始前必须先查询 Watch 状态；查询最多等待约 1 秒，查不到才在本地新建。
3. 双端同时开始倒计时时，以先创建 session 的一端为准；同时间用稳定规则打破平局。
4. 双端长期断连后各自完成运动，不强制合并、不误删任一方的结束记录。
5. 任一端都可以暂停、继续、请求结束和调整暂停时的 BPM；只有发起结束请求的一端可以确认最终结束。
6. 音频播放和 HealthKit 写入只归运动发起设备；另一端加入后不得接管这两项归属。
7. 结束状态必须能跨断连、后台和重启补发到对端；持久化 outbox 只能在收到 ACK 后移除，记录按 record ID 去重。
8. 不得通过 UI、WatchConnectivity 适配层、持久化层或重构绕过以上规则。

如果任务要求改动上述任何语义，必须先向产品负责人说明现行为、拟改行为和影响范围，得到明确确认后才能改。不得仅因测试、设计稿或代码看起来“更简单”就自行修改。常规编译修复或命名调整也不得改变这些语义。
