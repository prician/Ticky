# 技术方案：中英双语基础与日韩可扩展架构

- **状态**：待实施
- **范围**：iPhone 与 Apple Watch 用户可见文案、HealthKit 权限说明、App 展示名的本地化基础
- **首版语言**：`en`、`zh-Hans`
- **开发语言/回退语言**：`en`
- **不在本期**：日文、韩文翻译，App 内语言切换

## 目标与结论

首版只声明英文和简体中文。iOS 根据用户的系统首选语言选择 App 语言；没有匹配语言时按 `CFBundleDevelopmentRegion` 回退到英文。因此日语、韩语及其他暂不支持的系统语言会显示英文，不需要按国家或地区做自定义判断。

```text
系统 zh-Hans                 -> 简体中文
系统 en / 其他暂未支持语言     -> 英文
系统 ja / ko                 -> 英文回退
```

未来新增日语、韩语时，只需在 String Catalog 增加 `ja`、`ko` 翻译并声明 target localization，不改变业务层和共享资源结构。

## 当前基线

- 项目没有 `.xcstrings`、`.strings` 或 `.stringsdict`。
- iPhone 和 Watch 仍有大量硬编码中文文案。
- `Sources/TickyCore` 中存在展示文案和用中文显示字符串判断记录类型的逻辑，需要收口。
- `Phone/Info.plist` 与 `App/Info.plist` 当前为 `CFBundleDevelopmentRegion = zh_CN`，应统一为 `en`。
- Xcode 工程已经是 `developmentRegion = en`；Watch 工程已有 `zh-Hans`，Phone 工程尚未声明。
- 当前存在未提交 UI 改动。本地化实施必须建立独立 worktree，避免覆盖现有工作。

## 资源架构

新增共享 Swift Package target：

```text
Sources/TickyLocalization/
  Resources/
    Localizable.xcstrings
  TickyLocalization.swift
```

各端独有文案留在各自 target：

```text
Phone/Resources/Localizable.xcstrings
Phone/Resources/InfoPlist.xcstrings

App/Resources/Localizable.xcstrings
App/Resources/InfoPlist.xcstrings
```

职责：

- 共享 `Sources/TickyLocalization/Resources/Localizable.xcstrings`：两端共用文案，如取消、完成、暂停、继续、结束、阶段、权限错误。
- `Phone/Resources/Localizable.xcstrings`：仅 iPhone 出现的首页、记录、阶段编辑、HealthKit 状态和弹窗文案。
- `App/Resources/Localizable.xcstrings`：仅 Watch 出现的表冠提示、小屏摘要、Watch 权限和运动页文案。
- `InfoPlist.xcstrings`：HealthKit 读写权限说明；App 展示名继续使用 `Ticky`，本期不新增翻译。
- `TickyLocalization` 只公开资源 bundle，不建立第二套字符串常量维护层。调用点保留字面量语义 Key，方便 Xcode 自动提取和检查。
- 共享 Package target 使用 `.process("Resources")`；`Package.swift` 增加 `TickyLocalization` library product，Phone/Watch target 增加对该 product 的依赖。

每个 bundle 使用自己的默认 `Localizable.xcstrings` table，互相不会冲突；查询两端独有文案时使用各自 app bundle，查询共享文案时使用 `TickyLocalization.bundle`。

建议的最小 API 只负责提供 bundle：

```swift
public enum TickyLocalization {
    public static let bundle = Bundle.module
}
```

UI 调用使用：

```swift
String(
    localized: "workout.pause",
    bundle: TickyLocalization.bundle
)
```

不推荐新增 `L10n.startWorkout` 一类静态字符串常量。它们会增加维护层，并可能降低 String Catalog 自动提取覆盖率。

## Key 规范

Key 表达语义，不绑定当前中文原文：

```text
common.cancel
common.done
common.retry
common.back

home.start_workout
home.fixed_cadence
stage.training_title
stage.add
stage.running_preset
stage.duration_minutes

workout.pause
workout.resume
workout.end
workout.end_and_save
workout.end_confirmation_title
workout.saved_toast
workout.countdown_seconds
workout.stage_progress

records.title
records.empty
records.count
records.restore_configuration
records.health_more_history

health.permission_denied
health.share_usage_description
health.update_usage_description
```

约束：

- 动态文案必须使用本地化插值和 String Catalog plural，不手写中文拼接。
- 时间、日期、距离、能量、配速优先使用 `FormatStyle` 或 `Measurement`。
- `spm` 在首版中英均保持 `spm`，作为步频单位，不翻译成 “steps per minute” 的长形式。
- Accessibility label 属于用户可见文案，同样本地化；UI 测试优先断言 `accessibilityIdentifier`，不直接绑定中文 label。

## 领域层与 UI 层边界

本地化不能继续依赖业务模型中的展示字符串。

必须完成以下语义收口：

1. `WorkoutExecutionSnapshot` 不再用 `recordTitle: String?` 作为业务判断依据。
2. 改用稳定枚举 `WorkoutRecordKind` 或等价的无语言标识表达 `fixedCadence`、`stageTraining`、`runningPreset`。
3. 兼容现有 Codable 数据：解码旧 `recordTitle` 或旧记录时映射到新枚举，避免用户升级后丢失记录。
4. `WorkoutRecord.title` 不再由 `TickyCore` 返回已翻译文本；Phone UI 根据 `kind`、BPM、阶段数量生成本地化标题。
5. `WorkoutRecordCopy` 中的中文展示文案移出 `TickyCore`；核心层继续返回状态和枚举，UI 映射成本地化文案。
6. 阶段名称、记录标题、错误提示和按钮文案都由 UI 使用语义 Key 生成。

这是本次唯一必要的领域层改动，不重构运动状态机、音频和同步协议。

## 项目配置

- `Phone/Info.plist`、`App/Info.plist` 的 `CFBundleDevelopmentRegion` 改为 `en`。
- Xcode 两个工程的 `developmentRegion` 保持 `en`。
- Phone 工程增加 `zh-Hans` known region；Watch 工程保留已有 `zh-Hans`。
- Phone/Watch 的 `InfoPlist.xcstrings` 加入对应 target 的 Resources build phase。
- `Phone/Resources/Localizable.xcstrings`、`App/Resources/Localizable.xcstrings` 分别加入对应 app target。
- `Localizable.xcstrings` 只存在于 `TickyLocalization` target，不在两个 app target 重复拷贝。
- 不配置国家或地区的自定义语言映射；系统语言和开发语言回退由 iOS 原生处理。

## 实施分片与并行边界

本需求作为一个纵向 ticket 实施，内部拆为三个阶段。公共接口和共享资源由主 agent 先完成，再并行接入两端。

### 阶段 A：基础与公共接口，主 agent 独占

交付：

- 新增 `TickyLocalization` target/product/bundle API。
- 新增 `Localizable.xcstrings`，建立共同 Key 集合。
- 完成 `Package.swift` 和 Xcode 工程配置。
- 完成 `TickyCore` 中记录标题和非语言化类型标识收口。
- 修正两个 Info.plist 的开发语言。
- 做一次最小构建验证，证明 Phone/Watch 都能读取共享资源。

完成条件：

- `TickyCoreTests` 通过。
- `TickyPhone` 与 `TickyWatch` 可编译。
- 两端至少各读取一条共享 Key，中文和英文 locale 都能得到预期结果。
- 旧记录 Codable 迁移测试通过。

### 阶段 B：Phone 与 Watch 并行，子 agent 写范围互斥

Phone agent：

- 只修改 `Phone/`、`PhoneUITests/` 中归属 Phone 的文件。
- 迁移 Phone 独有中文文案到 `Phone/Resources/Localizable.xcstrings`。
- 接入共享 `Localizable.xcstrings` Key。
- 本地化 `Phone/Info.plist` 的 HealthKit 文案。
- 更新必要测试查询方式；不新增大批截图测试。
- 不修改 `App/`、`Sources/TickyCore`、`Package.swift` 或 Xcode 工程公共配置。

Watch agent：

- 只修改 `App/` 中归属 Watch 的文件。
- 迁移 Watch 独有中文文案到 `App/Resources/Localizable.xcstrings`。
- 接入共享 `Localizable.xcstrings` Key。
- 本地化 `App/Info.plist` 的 HealthKit 文案。
- 检查 40mm 小屏上的英文长文案。
- 不修改 `Phone/`、`Sources/TickyCore`、`Package.swift` 或 Xcode 工程公共配置。

并行约束：

- 两端 agent 都不得编辑共享 `Sources/TickyLocalization/Resources/Localizable.xcstrings`。
- 缺少共享 Key 时，由主 agent 统一补入 `Sources/TickyLocalization/Resources/Localizable.xcstrings`。
- 两端 agent 各自只新增或修改自己的 target String Catalog。
- 主 agent 负责最终 Xcode 工程引用、公共接口冲突、Core 修改和合并。

### 阶段 C：主 agent 集成与验收

交付：

- 合并两端改动，补齐全量中英文翻译。
- 统一术语、标点和英文大小写。
- 检查 Phone/Watch 所有 String Catalog 缺失项。
- 检查英文长文案布局和 Dynamic Type。
- 运行 iPhone/Watch 编译与最小自动化测试。
- 记录真机验收项。

## 测试策略

### 自动化最小预算

1. 共享本地化资源测试：
   - 公共 Key 在 `en`、`zh-Hans` 中均能返回非 Key 值。
   - 缺失翻译时回退行为符合预期。
2. Core 迁移测试：
   - 旧 `recordTitle` 数据可解码为新记录类型。
   - 固定步频、阶段训练、跑步预设记录标题的语义类型不丢失。
3. Phone UI 冒烟一次：
   - 中文系统下开始、暂停、继续、结束、保存 Toast。
   - 英文系统下同一路径一次。
4. Watch 构建和最小运行验证：
   - 待机页、阶段摘要、运动中、暂停页文案不截断。
5. Watch/Phone 均编译通过。

不新增大批截图测试。Watch 分页、表冠、触感、后台音频和双端连接继续按真机验收，不因本地化重复测试。

### 真机与人工验收

- 中文系统 iPhone + Watch 完整核心流程一次。
- 英文系统 iPhone + Watch 完整核心流程一次。
- 40mm Watch：首页、阶段训练摘要、运动中、暂停结束页无英文截断。
- iPhone：记录列表、阶段设置、结束确认、Toast、HealthKit 权限弹窗无英文溢出。
- 日文系统设备：确认 App 自动显示英文。
- 韩文系统设备：确认 App 自动显示英文。
- 中文系统设备：确认 App 显示简体中文。

## 时间估算

- 阶段 A：0.5–0.75 个开发日
- 阶段 B 并行：0.5–1 个开发日
- 阶段 C 集成、翻译、布局和测试：0.5–0.75 个开发日
- 单人串行总计：约 1.5–2.5 个开发日
- 两个子 agent 按 Phone/Watch 并行且接口无返工：目标约 1–1.5 个开发日

未来新增语言：

- 日语：约 0.5–1 个开发日
- 韩语：约 0.5–1 个开发日
- App 内语言切换：额外约 0.5–1 个开发日，本期不做

## 验收标准

- Phone 与 Watch 在简体中文系统显示简体中文。
- Phone 与 Watch 在英文系统显示英文。
- 日语、韩语及其他未支持系统语言显示英文。
- App 不使用国家/地区判断语言。
- 所有用户可见文案来自 String Catalog，不再新增硬编码中文。
- HealthKit 权限说明随系统语言变化。
- 旧运动记录可迁移并可读取，不因 `recordTitle` 改造丢失。
- iPhone 与 Watch 均编译通过。
- 现有核心自动化测试通过。
- 英文长文案在 40mm Watch 和 iPhone 主要页面不截断。

## Out of Scope

- 日文、韩文翻译。
- App 内手动语言切换。
- 繁体中文 `zh-Hant`。如后续需要港台繁体中文，单独增加 `zh-Hant` 资源。
- App Store 元数据、营销文案和商店截图本地化。
- 音色、固定两拍行为、运动状态机、同步协议和音频路由调整。
- 与本需求无关的 UI 重设计和文案改写。
