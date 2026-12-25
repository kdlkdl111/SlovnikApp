# 上架 App Store：现状、已修复项与待办清单

> **这是最后阶段的文档。** 当前阶段（自用、修改与迭代）见 `LOCAL-ITERATION.md`：只需普通免费 Apple ID 与 AltStore/AltServer，不需要付费账号，也不需要先读本文。

## 关键结论

**上线 App Store 必须有 Apple Developer Program 付费账号（$99/年）**，这不是可选项：App Store Connect、App Store distribution 描述文件、TestFlight 都绑定付费账号。

这个前提同时消除了你当前的障碍。有了付费账号后，不再需要 Sideloadly、anisette、免费签名 7 天限制，也不必下载任何侧载工具：

- 云编译走 `build_mode = signed`，用 **App Store distribution** 描述文件产出**已签名** `SlovnikApp-signed.ipa`；
- 该 IPA 可用 Finder / Apple Configurator 直接安装到真机，或用 **Transporter** 上传到 App Store Connect；
- 免费侧载（路径 B）只适合上架前的临时验证。

## 工程侧已修复的上架阻断项

本轮检查发现并修复了若干「编译不报错、但上传或审核会被拒」的静默缺陷：

| 项 | 修复前 | 修复后 |
|---|---|---|
| **App 图标** | `AppIcon.appiconset` 只有 `Contents.json`，**没有任何图片** | 新增 `AppIcon-1024.png`（1024×1024、RGB、**无 alpha 通道**），并在 `Contents.json` 中引用；附 `scripts/gen-appicon.swift` 可重新生成 |
| ATS | `NSAllowsArbitraryLoads = true` 全局关闭（审核常见拒绝点） | 已删除。三个数据源 `dabkrs.com`、`bkrs.info`、`ru.wiktionary.org` **全部 HTTPS**，无需例外 |
| 出口合规 | 未声明，上传时反复询问 | `ITSAppUsesNonExemptEncryption = false` |
| 启动屏 | `UILaunchScreen` 为空字典 | 配置 `UIColorName = AccentColor`，并补齐缺失的 `AccentColor.colorset` |
| 版本 | `MARKETING_VERSION = 1.0`、`CURRENT_PROJECT_VERSION = 1` | 已存在，无需改动；上架前按需要递增 `CURRENT_PROJECT_VERSION`（每次上传必须比上次大） |

CI 每次编译都会运行 `scripts/check-appstore-readiness.sh`，结论写入 Step Summary 并附 `appstore-readiness.txt` 到 Artifact。本地随时可自查：

```bash
cd ios && bash scripts/check-appstore-readiness.sh
```

当前结果：**工程侧上架就绪**，唯一 WARN 是 `DEVELOPMENT_TEAM` 为空（需填你的 10 位 Team ID 或用 CI Secret 提供）。

## 需要你补齐的部分

### 1. 账号与签名资料（一次性）

在 developer.apple.com 加入付费计划后，取得：

| Secret（仓库 Settings → Secrets and variables → Actions） | 内容 |
|---|---|
| `IOS_CERT_P12_BASE64` | `iPhone Distribution` 证书导出 `.p12` 后 `base64 -i cert.p12` 的输出 |
| `IOS_CERT_PASSWORD` | 导出 `.p12` 时设的密码 |
| `IOS_PROVISION_PROFILE_BASE64` | **App Store distribution** 描述文件（不是 Ad Hoc）的 base64，App ID 为 `com.slovnik.ios` |
| `IOS_TEAM_ID` | 10 位 Team ID |

然后在 Actions → **Build Slovnik IPA** → **Run workflow** 选 `build_mode = signed`，产出 `SlovnikApp-signed.ipa`。

> 若希望本机直接 Archive：把 `project.pbxproj` 中两处 `DEVELOPMENT_TEAM = ""` 改成你的 Team ID，用 Xcode 打开工程 → Product → Archive → Distribute to App Store Connect。这是官方路径，上传元数据最省事。

### 2. App Store Connect 元数据

- 创建 App 记录：名称 `Словник`（或含中文副标题）、主语言、Bundle ID `com.slovnik.ios`、SKU。
- **截图**：6.9″（iPhone 16 Pro Max 等）与 13″ iPad 各至少 1 组；本工程 `TARGETED_DEVICE_FAMILY = 1,2`，iPad 版需一并准备。
- 描述、关键词、支持 URL、**隐私政策 URL**（必需）、年龄分级、审核联系人与演示账号（本 App 无登录，注明「无需登录」）。
- **App 隐私问卷**：App 会向 `dabkrs.com`、`bkrs.info`、`ru.wiktionary.org` 发起网络请求；如实声明「不收集/不与身份关联」或按实际情况填写。`NSMicrophoneUsageDescription` 已声明，但若实际未用麦克风权限，建议在提交说明中注明，避免审核员质疑用途与代码不符。

### 3. 建议的提交顺序

1. 先用 `signed` 模式产出 IPA，Finder 安装到真机自测（绕开 Sideloadly）。
2. 在 App Store Connect 建好记录，用 **Transporter**（Mac App Store 免费）上传 IPA。
3. 先走 **TestFlight 内部测试**，确认联网查词、SwiftData 词库、俄语语音在真机正常。
4. 再提交审核。

## 已知风险（提交前评估）

1. **第三方词典内容合规**：App 运行时抓取 `dabkrs.com` / `bkrs.info` 的释义与例句，以及 Викисловарь 的 API 数据。上架属于商业分发，需评估内容使用授权；维基词典内容为 CC BY-SA，需按要求署名。被判「抓取第三方内容再分发」可能触发 Guideline 5.2 / 版权问询，建议提前准备授权说明或改为仅提供跳转链接。
2. **最低系统 iOS 17.0**（SwiftData 要求），会排除 iOS 16 及以下设备；这是框架约束，无法下调。
3. **Bundle ID 冲突**：若你之前用免费账号侧载过 `com.slovnik.ios`，该 App ID 可能已占用在免费账号下；付费账号下需在 Certificates, Identifiers & Profiles 确认可创建同名 App ID，必要时改为 `com.<你的域名>.slovnik`（同步改 `project.pbxproj` 两处 `PRODUCT_BUNDLE_IDENTIFIER` 与描述文件）。
4. **隐私清单 / 所需理由 API**：iOS 17+ 对部分 API 要求声明 `PrivacyInfo.xcprivacy`；本工程未使用 `UserDefaults` 以外的高风险 API，若后续加入需补齐。

---

## 一句话路径

**付费账号 → 4 个 Secrets → `build_mode = signed` → 已签名 IPA（可直接安装 / Transporter 上传）→ TestFlight → 提交审核。** 工程侧已按 App Store 要求加固，Sideloadly 不再是必要条件。
