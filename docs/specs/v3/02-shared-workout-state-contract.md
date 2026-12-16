# 共享运动状态契约

> **受保护的产品规则：** 修改共享运动状态语义前，必须先向产品负责人确认。不得通过 UI、传输适配层、持久化层或重构绕过本契约。工程层面的强制提醒见仓库根目录 [`AGENTS.md`](../../../AGENTS.md)。

## 目标

iPhone 与 Apple Watch 共同执行一场运动时，不论哪一端先开始、后加入、暂时断连或结束，系统都必须给出确定且可恢复的一致行为：

- 一场运动只有一个 `session id` 和一个 `record id`。
- 已在进行的运动只能被加入，不能被另一端的全新倒计时覆盖。
- 双方同时开始时有确定的收敛结果。
- 运动结束记录不能因断连、后台或重启而永久丢失。
- 音频和 HealthKit 归属始终唯一，不能因加入、重连或控制操作转移。

本文是实现与验收的唯一共享状态语义依据。`SharedWorkoutSync.swift` 顶部注释是本契约的代码入口提醒。

## 设备身份与归属

每个共享状态包含：

- `session.id`：一次共享运动的唯一标识。
- `session.recordID`：最终运动记录的唯一标识；所有端必须复用同一个 ID。
- `session.originatingDevice`：创建该 session 的设备，也是运动发起设备。
- `session.healthKitWriterDeviceID`：唯一允许写 HealthKit 的设备；固定等于运动发起设备。
- `sourceDevice`：最近一次产生状态变更的设备，只用于同步排序，不改变运动发起归属。

音频与 HealthKit 永远只归运动发起设备。另一端可以加入、查看、暂停、继续、调速和请求结束，但不得播放节拍器音频，也不得创建或写入本次 HealthKit Workout。

## 执行阶段

单个共享 session 只有以下阶段：

| 阶段 | 含义 | 允许进入的下一步 |
| --- | --- | --- |
| `countdown` | 3 秒倒计时中，尚未计入运动时长 | `playing`；并发冲突时被更早创建的 session 替代 |
| `playing` | 正在运动并累计时长 | `paused`、`ending` |
| `paused` | 暂停，时长冻结；任一端可调整 BPM | `playing`、`ending` |
| `ending` | 某一端已发起结束请求，等待该端最终确认 | `playing`/`paused`（仅请求端取消）、`ended`（仅请求端确认） |
| `ended` | 终态，记录已生成，不再接受控制 | 本地确认处理后回到本地空闲 |

除上述阶段外，还有两个本地内存状态，不写入共享状态：

- `no active state`：本端当前没有执行中的共享 session。
- `cached remote active`：Watch 已有活动 session，已缓存到 iPhone，等待 iPhone 点击开始时加入；该缓存不得因 iPhone 准备开始而被清掉。

## 开始与加入

### iPhone 点击开始

固定顺序：

1. iPhone 查询对端最新共享状态，传输层最长等待约 1 秒。
2. 如果 Watch 已有活动 session，iPhone 直接加入该 session。
   - 不新建 session。
   - 不重新开始倒计时。
   - 不把总时长、阶段或暂停状态归零。
   - 不转移音频与 HealthKit 归属。
   - 使用 Watch 已累计的时长和当前阶段。
3. 如果 Watch 没有活动 session，或 1 秒内查询不到，iPhone 创建新 session 并进入 3 秒倒计时。
4. 只有 iPhone 新建 session 成功后，才请求拉起 Watch App。查询并加入 Watch 的既有运动时，不重复拉起。
5. Watch 被拉起后，必须读取共享状态并加入同一 session；只唤起 App 而停在待机页视为失败。

### Watch 点击开始

- Watch 位于待机且没有已收到的 iPhone 活动 session 时，可以创建自己的 session 并进入倒计时。
- Watch 单独开始不主动唤起 iPhone；iPhone 之后打开或点击开始时，通过查询并加入该运动。
- 如果 Watch 已收到 iPhone 活动 session，则 UI 应直接进入已有运动，不能再发起第二个 session。

## 双方同时开始与冲突收敛

两端都已在本地创建倒计时且尚未收敛时：

1. 比较 `countdownStartedAt`，更早创建 session 的一端获胜。
2. 时间完全相同时，用稳定的 `session.id` 排序打破平局，确保两端得到同一结果。
3. 失败端丢弃自己的未确认倒计时，加入获胜 session；不得同时保留两场逻辑运动。
4. 已经进入 `playing` 的本端 session 不会被另一端的并发新建倒计时覆盖。

“先创建”指共享状态中的 `countdownStartedAt`，不是哪一端先点击、先完成 HealthKit 准备或先收到回调。

### 长期断连

如果两端在无法通信时分别持续运动很久，后来重连时不能仅因双方都有活动 session 就强制合并，也不能覆盖或删除任何一方已经产生的结束记录。自动合并只适用于尚未结束的并发倒计时冲突；已经形成独立运动历史的记录必须保留。

## 暂停、继续、调速与结束

### 暂停与继续

- `playing -> paused`：任一端可发起；另一端同步冻结同一累计时长。
- `paused -> playing`：任一端可继续；另一端从同一累计时长恢复。
- 暂停时两端都可调整 BPM。阶段训练只调整当前阶段对应的 BPM。

### 请求结束

- `playing` 或 `paused` 可进入 `ending`。
- 发起请求的一端记录 `endRequestedBy = 本端身份`。
- 只有发起请求的一端显示结束确认框；另一端进入等待状态，不重复弹框。
- 只有 `endRequestedBy` 指定的发起端可以：
  - 取消结束，恢复到请求前阶段；
  - 确认最终结束，进入 `ended`。
- 另一端不得确认、覆盖或绕过该请求。这里的“请求结束”和“确认结束”是两步，不能合并成任一端点击即强制结束。

## 结束记录的可靠投递

`ended` 是终态。每场运动只生成一条 `WorkoutRecord`，并以此规则同步：

1. 运动结束时生成唯一 `recordID`。
2. 结束状态写入持久化 outbox；不能只依赖当前可达的即时消息。
3. 优先通过即时通道发送；不可达、后台或失败时，保留待发状态。
4. WatchConnectivity 可靠排队通道和激活/可达性恢复都可用于补发。
5. 接收端按 `recordID` 去重；重复状态不得生成重复运动记录。
6. 发送端只有收到对端 ACK 后才能从 outbox 删除对应记录。
7. 接收端收到另一场 session 的结束记录时，只保存该记录，不打断本端当前正在进行的运动。
8. 手机重启、Watch 重启或重新配对可达后，仍应补发尚未 ACK 的结束状态。

## 同步排序规则

同一 session 内只接受复本优先级更高的状态：

1. 先比较 `revision`。
2. 再按状态更新时间与来源身份做稳定排序，避免同一 revision 的并发状态来回覆盖。
3. `ended` 到达后不再被旧 revision 的 `playing`/`paused`/`ending` 回退。
4. 结束记录发射按 `recordID` 去重，即使同一 ended 状态多次到达也只产生一次本地记录。

## 状态协同矩阵

| 本端状态 | 对端/收到事件 | 结果 |
| --- | --- | --- |
| 本地空闲 | iPhone 查询到 Watch 活动 | 缓存，iPhone 点击开始后加入；不新建 |
| 本地空闲 | iPhone 查询不到 Watch | iPhone 新建 `countdown` |
| 本地空闲 | 收到 Watch 活动（iPhone） | 缓存为可加入状态 |
| 本地空闲 | 收到 iPhone 活动（Watch） | 立即加入同一 session |
| 本地倒计时 | 收到另一场更早倒计时 | 丢弃本端倒计时，加入获胜 session |
| 本地倒计时 | 收到另一场更晚倒计时 | 保留本端；对端收敛后加入 |
| 本地播放中 | 收到另一场仍活动的状态 | 不强制合并；保持本端运动 |
| 本地任意活动/空闲 | 收到另一场 `ended` | 不打断本端；按 `recordID` 保存记录 |
| 同 session 播放中 | 任一端暂停 | 两端进入 `paused`，冻结同一时长 |
| 同 session 暂停中 | 任一端继续或改 BPM | 两端同步继续状态或新 BPM |
| 同 session 活动 | 任一端请求结束 | 两端进入 `ending`，仅请求端可确认或取消 |
| 同 session `ending` | 非请求端尝试确认 | 拒绝，状态保持 `ending` |
| 同 session `ending` | 请求端确认 | 两端进入 `ended`，只生成一条记录 |
| 同 session `ended` | 重复同步同一记录 | 按 `recordID` 去重 |
| 对端不可达 | 恢复可达/激活 | 重发本端最新状态并补发 ended outbox |

## 测试与验收接缝

### 核心单元测试

`SharedWorkoutSyncCore` 必须覆盖：

- iPhone 先查询 Watch，再决定加入或新建。
- 查询超时/失败后不阻塞本地开始。
- Watch 活动被 iPhone 加入后不归零、不接管音频和 HealthKit。
- 双端同时倒计时按 `countdownStartedAt` 收敛，平局稳定。
- 长期独立运动不强制合并。
- 另一场 ended 不打断当前运动，且按 `recordID` 去重。
- 非结束请求端不能确认结束；请求端可取消或确认。
- 暂停、继续、调速状态同步。
- outbox 持久化、重复更新、ACK 后删除。

### Coordinator 集成接缝

`SharedWorkoutSessionCoordinator` 必须覆盖：

- `beginIPhoneWorkoutAfterCheckingRemote(using:)` 只有在真正新建 session 时才请求拉起 Watch。
- 加入 Watch 运动时使用既有累计时长，且不重复登记 HealthKit 或音频起点。
- 收到当前 session 的 `ended` 时正常结束本地执行；收到其他 session 的 `ended` 时只回调远端记录。
- 重连恢复活动 session 后，音频和 HealthKit 归属仍只属于发起设备。

### 平台验收

- iPhone 点击开始时 Watch 正在运动：iPhone 加入，Watch 不重启。
- iPhone 新建运动时 Watch App 已关闭：Watch 被唤起并直接进入同一倒计时/运动，不只停在待机。
- 双端几乎同时点击开始：最终只剩一场逻辑运动。
- Watch 运动结束且当时 iPhone 不可达：恢复连接或重启后记录仍同步到 iPhone，且只有一条。
- 任一端暂停、继续、调速、请求结束均同步；结束确认框只出现在请求端。
- 任意时刻都只有运动发起设备播放音频并写 HealthKit。

## 修改流程

任何涉及上述语义的改动，在写代码前必须：

1. 指出要改的契约条目。
2. 说明现行为、拟改行为、受影响设备和记录风险。
3. 获得产品负责人明确确认。
4. 更新本规格、PRD 和相关测试后再实施。

禁止用“修复编译”“简化重构”“适配 UI”“传输层兼容”等理由悄悄改变契约。
