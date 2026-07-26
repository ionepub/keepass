# CLAUDE.md

本文件为 Claude Code（claude.ai/code）在此代码仓库中工作时提供指导。

## 项目概述

KeePassApp 是一款使用原生 SwiftUI 构建的密码管理器，由同一个 Xcode 应用目标支持 macOS 和 iOS。项目使用 Swift 5、Xcode 26.6、文件系统同步源代码组，并且仅依赖 Apple 框架，不包含第三方软件包。应用目标默认启用 MainActor 隔离。

尽管数据库文件使用 `.kdbx` 扩展名，当前磁盘格式实际上是应用自定义的加密 `KPX` 容器，而不是标准 KeePass KDBX 格式。不要因为扩展名或当前未使用的 KDBX/XML 辅助类型而假定应用与标准 KDBX 兼容。

## 常用命令

打开项目进行交互式开发：

```bash
open KeePassApp.xcodeproj
```

查看可用目标、构建配置和 Scheme：

```bash
xcodebuild -project KeePassApp.xcodeproj -list
```

构建 macOS 应用（主要的命令行验证方式）：

```bash
xcodebuild \
  -project KeePassApp.xcodeproj \
  -scheme KeePassApp \
  -configuration Debug \
  -destination 'platform=macOS' \
  build
```

为通用 iOS 模拟器构建，避免依赖本地特定名称的模拟器：

```bash
xcodebuild \
  -project KeePassApp.xcodeproj \
  -scheme KeePassApp \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  build
```

如需发布构建，可在以上任一构建命令中使用 `-configuration Release`。

项目目前没有单元测试或 UI 测试目标，因此没有全量测试或单项测试命令，也没有配置代码检查器或格式化工具。

## 架构

### 应用与 UI 协调

- `KeePassApp/KeePassApp.swift` 是 `@main` 入口。它持有并注入进程级的 `AppState` 和 `AutoLockService` 环境对象，并将自动锁定通知转换为数据库锁定操作。
- `KeePassApp/ContentView.swift` 是根导航协调器。其 `NavigationSplitView` 在锁定时显示 `LockView`，解锁后根据侧边栏选择展示条目列表、TOTP 和设置页面。条目新建、编辑、详情和帮助等应用级 Sheet 均由 `AppState` 驱动。
- `KeePassApp/Features/` 包含各项 SwiftUI 功能界面。视图通常持有临时展示状态，而已解锁数据库状态和跨功能工作流应由 `AppState` 管理。
- 平台差异通过条件编译和 `KeePassApp/Shared/Platform.swift` 中的共享类型别名处理。修改共享 UI 时需同时保留 macOS 和 iOS 路径。

### 状态、模型与持久化

- `KeePassApp/Shared/AppState.swift` 是核心协调对象，持有已解密的 `KPXDatabase`、当前文件 URL、内存中的主密码、锁定状态、选择与 Sheet 状态、Toast，以及 WebDAV 同步状态。
- 领域值类型（`KPXDatabase`、`KPXEntry`、`KPXGroup` 和元数据）位于 `KeePassApp/Core/DatabaseModel.swift`。功能代码通常重新构建并赋值数据库值，而不是通过仓储层进行修改。
- 重新赋值 `AppState.database` 会触发持久化：Combine 订阅对变更进行两秒防抖，通过 `KDBXManager` 加密并写入当前本地文件，然后在已配置 WebDAV 时尝试上传。普通编辑不应在功能视图中增加另一条直接保存路径。
- `KeePassApp/Services/DatabaseRegistry.swift` 独立管理最近使用的数据库记录、当前数据库 ID、安全作用域书签、每个数据库的 WebDAV 元数据与 ETag，以及由 Keychain 支持的 WebDAV 密码缓存。它使用 `UserDefaults` 持久化注册表元数据，并管理 `startAccessingSecurityScopedResource()` 的生命周期。
- 锁定操作必须清除已解密数据库和主密码、停止访问当前安全作用域 URL、清除选择与编辑器状态，并使缓存的 WebDAV 凭据失效。这些职责应继续集中在 `AppState.lockDatabase()` 中。

主要本地数据生命周期如下：

```text
LockView 导入或创建文件
  -> DatabaseRegistry 创建书签并选择数据库
  -> KDBXManager 解密或加密
  -> AppState.database
  -> 功能视图替换数据库值
  -> 防抖后加密并保存本地文件
```

### 加密边界

- `KeePassApp/Core/KDBXManager.swift` 通过内部 `JSONDatabase` 序列化模型，使用 PBKDF2-HMAC-SHA256 派生密钥，并通过 ChaCha20-Poly1305 加密。新文件使用 600,000 次 PBKDF2 迭代。
- 加密文件由带长度前缀的 JSON 头部（`magic: "KPX"`、版本、KDF 参数、盐、Nonce 和认证标签）及其后的密文组成。`decryptDatabase` 也接受旧版明文 `JSONDatabase` 数据。
- `KeePassApp/Core/CryptoProvider.swift` 包含 PBKDF2 和随机字节原语。修改这些文件会影响格式兼容性以及现有用户解密数据库的能力。
- `KDBXManager.saveDatabase` 有意避免原子写入，因为 macOS 安全作用域权限只授予用户选中的文件，而不授予其所在目录。
- `KeePassApp/Core/KeePassXMLParser.swift` 和 KDBX 辅助类型不属于当前实际保存与加载路径，也不提供标准 KDBX 兼容能力。

### WebDAV 同步

- `KeePassApp/Services/WebDAVService.swift` 是网络边界，使用 HTTP Basic 认证执行 `PROPFIND`、`HEAD`、`GET`、`PUT` 和尽力而为的 `MKCOL` 请求。
- WebDAV 是当前加密本地文件之上的同步层，而不是另一套数据源。下载内容在替换 `AppState.database` 前通过 `KDBXManager` 解密；上传内容则是已加密的本地文件字节。
- `AppState` 协调解锁时拉取和保存后上传，`DatabaseRegistry` 保存每个数据库最后一次同步的 ETag。
- 上传并发控制对已知远程版本使用 `If-Match`，首次上传使用 `If-None-Match: *`。HTTP 412 会转为需要用户处理的冲突；明确选择“本地优先”时，上传不携带前置条件。
- `KeePassApp/Features/Home/WebDAVOpenView.swift` 负责打开远程文件并保存到本地；`KeePassApp/Features/Settings/WebDAVSettingsView.swift` 负责配置和冲突处理。

### 独立的数据路径

- `KeePassApp/Features/TOTP/TOTPView.swift` 中的 TOTP 记录以 JSON 形式单独存储在 `UserDefaults` 中。它们不属于 `KPXDatabase`，也不参与数据库加密、锁定、CSV 导入导出或 WebDAV 同步。
- CSV 导入导出由 `KeePassApp/Core/JSONDatabase.swift` 中的 `CSVTool` 和文档包装类型实现，并通过 `SettingsView` 提供界面。导入会向 `AppState.database` 追加条目，并依赖正常的自动保存流程；导出会有意写出包含凭据的明文文件。
- WebDAV 密码由 `KeychainService` 保存；数据库主密码仅在解锁期间存在于 `AppState` 内存中。数据库书签和非敏感 WebDAV 元数据存储在 `UserDefaults` 中。
- 面向用户的帮助内容位于 `docs/faq.md`，并由 FAQ 功能界面展示。
