<p align="center">
  <img src="docs/screenshots/app-icon.jpg" alt="KeePassApp" width="96" />
</p>

<h1 align="center">KeePassApp</h1>

<p align="center">
  <strong>开源、本地优先、仅依赖苹果原生框架的密码管理器</strong><br />
  一个 App 同时支持 iPhone、iPad、Mac 与 Apple Vision Pro
</p>

<p align="center">
  <!-- 下载 / 版本徽章，发布后替换为真实链接 -->
  <img alt="Platform" src="https://img.shields.io/badge/Platform-iOS%20%7C%20iPadOS%20%7C%20macOS%20%7C%20visionOS-lightgrey" />
  <img alt="Swift" src="https://img.shields.io/badge/Swift-5-orange" />
  <img alt="SwiftUI" src="https://img.shields.io/badge/UI-SwiftUI-blue" />
  <img alt="License" src="https://img.shields.io/badge/License-待添加-green" />
</p>

<p align="center">
  <a href="#-核心特性">特性</a> ·
  <a href="#-安全与隐私">安全</a> ·
  <a href="#-截图">截图</a> ·
  <a href="#-快速开始">快速开始</a> ·
  <a href="docs/faq.md">使用帮助 (FAQ)</a> ·
  <a href="#-路线图">路线图</a>
</p>

---

## 为什么选择 KeePassApp？

主流密码管理器要么按月订阅，要么把你的密码库托管在开发商服务器上——一旦服务停运、被攻击或涨价，你只能被动接受。

**KeePassApp 走了一条不同的路：**

- 🔐 **你的密码库只属于你。** 文件保存在你自己选择的位置：本地、iCloud，或你自己的 WebDAV 服务器（坚果云、Nextcloud、群晖 NAS 等）。开发者拿不到、也不想拿到你的任何数据。
- 🚫 **零追踪、零上报、零广告。** 没有分析 SDK、没有崩溃收集、不连接任何第三方服务器（你自己配置的 WebDAV 除外）。全程可审计。
- 🍎 **真正的原生 Apple 体验。** 100% SwiftUI 开发，一个目标同时跑在 iOS / iPadOS / macOS / visionOS 上，秒启动、低耗电、贴合系统设计语言。
- 🧩 **不依赖任何第三方库。** 加密全部走 Apple CryptoKit（PBKDF2-HMAC-SHA256 + ChaCha20-Poly1305），没有 npm / SPM 依赖黑洞。
- 🆓 **免费且开源。** 没有订阅，没有内购，没有"专业版"。

> ⚠️ 当前磁盘格式为应用自定义的 **KPX 加密容器**（扩展名为 `.kdbx`），尚未兼容标准 KeePass KDBX 格式。可通过 CSV 与 Bitwarden、1Password、Chrome 等互相迁移，详见 [FAQ](docs/faq.md)。

## ✨ 核心特性

|  |  |
|---|---|
| 🔑 **强加密** | PBKDF2-HMAC-SHA256（60 万次迭代）派生密钥 + ChaCha20-Poly1305 AEAD 认证加密，每个数据库独立随机 salt 与 nonce |
| ☁️ **自带云同步** | 原生 WebDAV 客户端，支持坚果云 / Nextcloud / 群晖 / 任意 WebDAV 服务；ETag + `If-Match` 乐观锁防止版本覆盖 |
| 📱 **动态口令 (TOTP)** | 内置 RFC 6238 TOTP 生成器，30 秒倒计时，可直接替代 Google Authenticator |
| 🎲 **密码生成器** | 可调长度、大小写、数字、符号，使用系统安全随机源 `SecRandomCopyBytes` |
| 🏷️ **标签与收藏** | 多标签分类、星标收藏、全文搜索，常用账号一键直达 |
| 📝 **自定义字段** | 每条账号可附加任意键值对，敏感字段支持受保护显示 |
| 🔒 **自动锁定** | 进入后台 1–60 分钟可配置自动锁定；macOS 支持 `⌘L` 手动锁定；锁定即清除内存中的主密码 |
| 📥 **CSV 导入导出** | 自动识别 Bitwarden / 1Password / Chrome / Edge 等常见字段名，支持 UTF-8 与 GBK 编码 |
| 🗂️ **多数据库** | 锁定页快速切换"最近数据库"，工作 / 个人密码库分离 |
| 🔑 **Keychain 集成** | WebDAV 密码保存在系统 Keychain，数据库主密码仅在解锁期间驻留内存 |
| 🥷 **隐私优先** | 无分析、无埋点、无崩溃上报、不请求任何与功能无关的权限 |

## 🛡️ 安全与隐私

KeePassApp 的安全模型建立在"主密码是唯一秘密"之上——**没有后门，没有密码找回**。

```
主密码 ──► PBKDF2-HMAC-SHA256 (600,000 iterations, random salt)
              │
              ▼
        256-bit 对称密钥
              │
              ▼
        ChaCha20-Poly1305 AEAD 加密 / 认证
              │
              ▼
        .kdbx 文件（你选择存放的位置）
```

**数据存储位置：**

- 加密密码库 → 你选择的文件位置（本地 / iCloud / WebDAV）
- WebDAV 密码 → 系统 Keychain
- 数据库列表、最近记录等非敏感元数据 → 本地 `UserDefaults`
- 主密码 → **仅在解锁期间存在于内存**，锁定时立即清除，不写入磁盘、不进入日志

**网络边界：** 应用只在你配置了 WebDAV 同步时才发起网络请求，且目标是你自己填写的服务器。代码中不存在任何硬编码的遥测 / 授权 / 统计域名。

## 📸 截图

> 以下为截图占位，提交截图后替换对应的 `docs/screenshots/*.png` 即可。

### iPhone

<p align="center">
  <img src="docs/screenshots/ios-lock.png" width="220" alt="锁定页" />
  <img src="docs/screenshots/ios-list.png" width="220" alt="账号列表" />
  <img src="docs/screenshots/ios-detail.png" width="220" alt="账号详情" />
  <img src="docs/screenshots/ios-totp.png" width="220" alt="动态密码" />
</p>

### iPad / Mac

<p align="center">
  <img src="docs/screenshots/macos-main.png" width="640" alt="macOS 主界面" />
</p>

<p align="center">
  <img src="docs/screenshots/macos-editor.png" width="320" alt="条目编辑" />
  <img src="docs/screenshots/macos-webdav.png" width="320" alt="WebDAV 设置" />
</p>

## 🚀 快速开始

### 环境要求

- Xcode 16+（项目使用 Xcode 26.6 开发）
- iOS 26 / iPadOS 26 / macOS 26 / visionOS 26 及以上
- 无第三方依赖，无需 `pod install` / `swift package resolve`

### 构建运行

```bash
# 克隆仓库
git clone https://github.com/ionepub/keepass.git
cd keepass

# 直接打开
open KeePassApp.xcodeproj
```

在 Xcode 中选择目标设备（iPhone / Mac / Apple Vision Pro），按 `⌘R` 运行即可。

命令行构建 macOS 版本：

```bash
xcodebuild \
  -project KeePassApp.xcodeproj \
  -scheme KeePassApp \
  -configuration Debug \
  -destination 'platform=macOS' \
  build
```

### 创建你的第一个密码库

1. 启动 App，点击 **"创建新数据库"**。
2. 设置主密码——**这是唯一能打开密码库的密码，忘记后无法找回**。
3. 选择保存位置（建议 iCloud Drive 或开启 WebDAV 同步的目录）。
4. 开始添加账号，或从其他密码管理器导出 CSV 后导入。

## 📖 使用帮助

常见问题（主密码找回、WebDAV 配置、CSV 迁移、权限问题等）见：

👉 **[docs/faq.md](docs/faq.md)** （也可在 App 内"设置 → 使用帮助"查看）

## 🗺️ 路线图

- [ ] 标准 KeePass KDBX 格式读写（兼容现有 KeePass 生态）
- [ ] 多数据库同时打开
- [ ] Touch ID / Face ID 解锁
- [ ] 密码强度评估与泄露检查（本地计算）
- [ ] Safari 扩展填充
- [ ] 自动清理剪贴板
- [ ] 数据库附件 / 图标

欢迎通过 Issue 投票或提 PR。

## 🤝 贡献

欢迎提交 Issue、Bug 报告、功能建议和 Pull Request。

由于这是一个安全敏感类应用，涉及加密、认证、文件格式的改动请：

- 在 PR 中说明对兼容性的影响
- 保留旧版本数据库的解密能力
- 避免引入新的第三方网络 / 统计依赖

## 📄 开源协议

本项目开源。（协议文件待补充——建议在发布前选择 MIT 或 Apache-2.0 等宽松协议，并添加 `LICENSE` 文件。）

---

<p align="center">
  如果这个项目对你有用，欢迎给一个 ⭐ Star 支持
</p>
