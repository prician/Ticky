# iPhone 发起运动时启动 Apple Watch App

## 背景

iPhone 与 Apple Watch 两端都已安装 Ticky，但 iPhone 点击「开始」后，Watch App 只有在用户手动打开或已经处于前台时才能收到共享运动状态。

当前实现只通过 `WatchConnectivity` 同步运动状态。`applicationContext` 会暂存最新状态，但不会主动启动 Watch App，也不能保证把它的界面带出后台。因此需要补上 Apple 官方的 HealthKit 远程启动链路。

## 目标

- iPhone 成功创建运动后，主动启动配对 Apple Watch 上的 Ticky。
- Watch App 在未打开、后台或已打开时，都复用现有共享运动状态进入同一场运动。
- 严格遵守[共享运动状态契约](02-shared-workout-state-contract.md)，复用现有计时、阶段训练、音频归属和 HealthKit 写入归属。
- 不产生第二场逻辑运动，也不让 Watch 变成 HealthKit 写入方。
- Watch 启动失败不阻断 iPhone 运动；在 iPhone 上明确提示本次运动仍在继续。

## 非目标

- 不对抗 watchOS 对前台展示的最终控制；系统会将远程启动的 Watch App 作为运动 App 唤起。
- 不支持 iPhone 未配对、Watch App 未安装或 HealthKit 权限被系统拒绝时强制启动。
- 不新增后台常驻、推送通知或第三方通道。

## 方案

### 1. iPhone 发起顺序

点击「开始」后的顺序固定为：

1. 完成现有 HealthKit 权限准备并生成配置快照。
2. 调用 `SharedWorkoutSessionCoordinator.beginIPhoneWorkoutAfterCheckingRemote(using:)`，先查询 Watch 最新共享状态；传输层最长等待约 1 秒。
3. 如果 Watch 已有活动运动，iPhone 直接加入该 session：不新建倒计时、不请求拉起 Watch、不转移音频和 HealthKit 归属。
4. 如果 Watch 没有活动运动或查询超时，iPhone 才创建倒计时，并通过 `WatchConnectivity` 发布共享状态。
5. 只有第 4 步真正新建 session 成功后，才触发 iPhone 侧的 Watch 启动。
6. iPhone 继续进入现有倒计时与运动页面，不等待 Watch 启动结果。

新建 session 时先发布状态，再拉起 Watch。这样 Watch 激活 `WCSession` 后即可消费已缓存的最新 `applicationContext` 并进入同一场运动，不会因为先启动 App、后创建状态而停留在待机页。

### 2. Watch 启动通道

- iPhone 侧使用 `HKHealthStore.startWatchApp(toHandle:)`，传入与现有运动写入一致的 `HKWorkoutConfiguration`（跑步、户外）。
- Watch 侧通过 `@WKApplicationDelegateAdaptor` 接收 `handle(_ workoutConfiguration:)`。
- App 启动时安装一个主线程启动桥接器，记录“尚未安装处理器时到达的远程启动”；处理器只做幂等的 `WatchConnectivity.activate()`。
- Watch 不根据 `HKWorkoutConfiguration` 新造运动；真正的运动配置、倒计时、阶段与 BPM 仍以共享状态为准。
- 现有 `SharedWorkoutSyncCore.receiveRemoteState` 已支持 Watch 接管 iPhone 发起的运动；本改动不复制该逻辑。

### 3. 失败与重复触发

- `startWatchApp` 回调失败时显示共享文案「未能在 Apple Watch 上打开，本次运动继续」，本地运动不回滚。
- `WatchConnectivity.activate()` 保持幂等；Watch App 已在前台时不会重复建立会话。
- iPhone 现有 `isStartingWorkout` 继续阻止连续点击造成重复发起。
- Watch 已有活动运动时，iPhone 必须查询并加入该 session，不得覆盖或另起一场。
- 双端同时创建的倒计时、长期断连、暂停/结束确认和 ended 补发统一遵守[共享运动状态契约](02-shared-workout-state-contract.md)，不新增第二套冲突策略。

## 可维护性与扩展边界

- 启动能力封装在现有 `V3HealthKitWorkoutAdapter` 的 iOS 分支，不污染 SwiftPM 通用核心。
- “开始成功后需要拉起 Watch”由 `SharedWorkoutSessionCoordinator` 通过回调暴露，而不是把 HealthKit 依赖塞进核心。
- Watch 启动桥接器只负责传递系统启动事件，不持有业务状态。
- 新增用户可见文案进入共享本地化资源，同时提供英文和简体中文。

## 测试与验收

### 自动化测试接缝

公共接缝：`SharedWorkoutSessionCoordinator.beginIPhoneWorkoutAfterCheckingRemote(using:)`；同步新建接缝 `beginIPhoneWorkout(using:)` 仅用于不经过远端查询的已确定新建路径。

- 查询不到 Watch 活动并成功新建时，Watch 启动回调恰好触发一次。
- 查询到 Watch 活动并加入时，不触发 Watch 启动回调，不产生新 session。
- 无效快照不触发回调。
- Watch 本地开始不触发 iPhone 的远程 Watch 启动回调。
- 现有共享运动同步和音频归属测试保持通过。

平台适配层（`HKHealthStore`、`WKApplicationDelegate`、真实 `WCSession`）不在单元测试中伪造系统回调。

### 构建验证

- SwiftPM 全量测试通过。
- `TickyPhone` 与 `TickyWatch` 均可编译。

### 真机验收

1. Watch App 完全关闭且 Watch 没有运动，iPhone 发起运动：Watch App 自动打开并进入同一倒计时/运动页，不停在待机页。
2. Watch App 在后台且 Watch 正在运动，iPhone 点击开始：iPhone 先查询并加入同一场运动，不重新倒计时，不重复拉起 Watch。
3. Watch App 已在前台待机，iPhone 发起运动：不重复启动，直接进入运动。
4. 双端几乎同时开始：按更早创建的 session 收敛，最终只有一场逻辑运动。
5. 未配对或 Watch App 未安装：iPhone 运动正常继续，并出现失败提示。
6. 运动结束：只生成一条逻辑记录，只由运动发起设备写入 HealthKit。
