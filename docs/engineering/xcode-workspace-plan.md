# Ticky Xcode Workspace 技术方案

- **状态**：提议，未实施
- **目标**：增加一个顶层 `Ticky.xcworkspace`，让 iPhone 与 Watch 两个 Xcode 工程在同一个 Xcode 容器中统一打开、构建和测试。
- **非目标**：合并两个 `.xcodeproj`，修改 App Target，修改业务代码，修改 Watch 嵌入关系，修改签名或 App Store 分发配置。

## 结论

采用“薄 workspace”方案：

```text
Ticky.xcworkspace
├── TickyPhone.xcodeproj
└── TickyWatch.xcodeproj
```

保留现有的 `TickyPhone.xcodeproj -> TickyWatch.xcodeproj` project reference、Watch target dependency 和 `Embed Watch Content` 拷贝阶段。

Workspace 只解决工程组织和统一构建入口。它不替代 Watch App 嵌入关系，也不改变运行时行为。

## 当前状态

- 仓库根目录没有顶层 `.xcworkspace`。
- `TickyPhone.xcodeproj` 已通过 `projectReferences` 引用 `TickyWatch.xcodeproj`。
- `TickyPhone` target 依赖 Watch target，并通过 `Embed Watch Content` 将 `Ticky.app` 嵌入 `$(CONTENTS_FOLDER_PATH)/Watch`。
- 两个工程已有各自共享 scheme：
  - `TickyPhone.xcodeproj/xcshareddata/xcschemes/TickyPhone.xcscheme`
  - `TickyWatch.xcodeproj/xcshareddata/xcschemes/TickyWatch.xcscheme`
- 当前 iPhone 与 Watch 工程可分别构建；模拟器产物中已验证存在 `TickyPhone.app/Watch/Ticky.app`。

## 方案设计

### 1. 新增顶层 workspace

新增文件：

```text
Ticky.xcworkspace/contents.xcworkspacedata
```

内容等价于：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<Workspace version="1.0">
   <FileRef location="group:TickyPhone.xcodeproj"/>
   <FileRef location="group:TickyWatch.xcodeproj"/>
</Workspace>
```

workspace 名称使用 `Ticky.xcworkspace`，与项目根目录一致。

### 2. 保留两个工程边界

以下内容保持不变：

- `TickyPhone.xcodeproj/project.pbxproj`
- `TickyWatch.xcodeproj/project.pbxproj`
- Phone 工程对 Watch 工程的 project reference
- Watch target dependency
- `Embed Watch Content` 拷贝阶段
- 两个工程现有的共享 scheme

不要在 workspace 中创建产品 Target，也不要复制 scheme 或构建配置。

### 3. Workspace 与 project reference 并存

workspace 同时引用两个工程，Phone 工程内部仍引用 Watch 工程。这是预期结构：

- workspace 决定 Xcode 同时展示哪些工程。
- project reference 决定 Phone target 如何依赖并嵌入 Watch 产品。

两者职责不同，不能互相替代。

### 4. 不新增 workspace 级 scheme

优先直接使用两个工程已有的共享 scheme。通过 workspace 打开后，`TickyPhone` 与 `TickyWatch` scheme 应均可选择。

只有在工作区实际无法稳定发现工程 scheme 时，才单独评估 workspace 级 scheme；该评估不属于本方案默认范围。

## 实施步骤

1. 创建 `Ticky.xcworkspace/contents.xcworkspacedata`，只引用两个既有 `.xcodeproj`。
2. 用 Xcode 打开 `Ticky.xcworkspace`，确认两个工程和两个共享 scheme 可见。
3. 确认 `TickyPhone.xcodeproj` 内的 project reference、target dependency、`Embed Watch Content` 未被改写。
4. 通过 workspace 构建 `TickyPhone` scheme，确认 Watch target 被依赖构建并嵌入。
5. 通过 workspace 独立构建 `TickyWatch` scheme。
6. 运行现有 SwiftPM 测试和 iPhone UI 测试，确认无行为回归。
7. 检查 `git diff`，确认变更仅包含 workspace 容器文件，以及必要且明确批准的工作区元数据。

每个步骤完成后再进入下一步，不修改无关工程配置。

## 验证清单

### 工程发现

```sh
xcrun xcodebuild -workspace Ticky.xcworkspace -list
```

通过标准：

- 输出中包含 `TickyPhone` scheme。
- 输出中包含 `TickyWatch` scheme。
- workspace 解析到仓库根目录下两个既有工程。

### Phone 构建

```sh
xcrun xcodebuild build \
  -workspace Ticky.xcworkspace \
  -scheme TickyPhone \
  -destination 'generic/platform=iOS Simulator'
```

通过标准：

- `BUILD SUCCEEDED`。
- 构建产物中存在 `TickyPhone.app/Watch/Ticky.app`。

### Watch 构建

```sh
xcrun xcodebuild build \
  -workspace Ticky.xcworkspace \
  -scheme TickyWatch \
  -destination 'generic/platform=watchOS Simulator'
```

通过标准：

- `BUILD SUCCEEDED`。

### 自动化回归

```sh
xcrun swift test
```

以及现有 iPhone UI 测试命令。

通过标准：

- `TickyCoreTests`、`TickyPhoneTests` 全部通过。
- iPhone UI 测试全部通过。
- 测试结果与增加 workspace 前一致。

### Diff 检查

```sh
git diff --check
git status --short
```

通过标准：

- 没有空白字符错误。
- 没有意外生成的 `xcuserdata`、DerivedData、归档中间产物或结果包进入提交范围。
- 除明确批准的 workspace 文件外，不包含 `.pbxproj`、业务代码、测试代码或 scheme 改动。

## 风险与回滚

### 风险

- Xcode 可能自动生成用户级 workspace 元数据，例如 `xcuserdata`。这些文件属于本机状态，不应提交。
- 如果实施者误删 Phone 工程内的 project reference，workspace 单独存在不能保证 Watch App 被依赖构建或嵌入。
- 如果 workspace 与工程内 scheme 同时维护命名冲突的 scheme，会增加选择成本。本方案通过复用现有共享 scheme 避免该问题。
- workspace 只能改善工程入口，不能解决 `DEVELOPMENT_TEAM` 未固化、证书、Provisioning、App Store 分发和真机安装验收问题。

### 回滚

删除 `Ticky.xcworkspace` 即可回到当前双工程独立打开的工作方式。由于本方案不要求改写两个 `.pbxproj`，回滚成本低。

## 验收标准

- 顶层存在 `Ticky.xcworkspace`。
- workspace 同时引用 `TickyPhone.xcodeproj` 与 `TickyWatch.xcodeproj`。
- Xcode 通过 workspace 可看到 `TickyPhone` 与 `TickyWatch` 两个共享 scheme。
- 通过 workspace 可构建 iPhone App 与 Watch App。
- iPhone 构建产物仍包含 `Watch/Ticky.app`。
- 现有 SwiftPM 测试和 UI 测试保持通过。
- 产品代码、测试代码、Watch 嵌入关系和签名配置没有无关改动。

## 范围外事项

- 不合并 `.xcodeproj`。
- 不新增或删除产品 Target。
- 不修改 BPM、音频、WatchConnectivity 或 UI 行为。
- 不修改 Team、证书、Provisioning Profile、App Store Connect 配置。
- 不提交、不推送、不创建 PR，除非用户明确要求。
- 工程变更不替代 Apple Watch 与 iPhone 的真机验收。
