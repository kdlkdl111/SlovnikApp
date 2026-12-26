# 当前阶段：自用、修改与迭代（上架留到最后）

## 定位

上架 App Store 是**最后阶段**才做的事，现在不需要付费账号。当前阶段只需要**普通免费 Apple ID**（就是你 iPhone 上登录的那个），用 **AltStore + AltServer** 免费签名安装，边用边改。

`Sideloadly` 官网 CDN 在本环境实测下载为 0 字节，已放弃。改用 **AltStore 官方 CDN**（`cdn.altstore.io`，Backblaze + Cloudflare），实测 13.9 MB / 2.7 秒完成，客户端是官方 Developer ID 签名且**已公证**：

| 项 | 值 |
|---|---|
| 客户端 | AltServer 1.8.7（build 106），2026-12-18 构建 |
| 签名 | `Developer ID Application: Yvette Testut (6XVY5G3U44)`，`Notarization Ticket=stapled` |
| 架构 | universal（x86_64 + arm64），Intel / Apple Silicon 均可 |
| 系统要求 | macOS 12.0+ |
| 本机位置 | `tools/AltServer.app`（已解压，可直接双击）、`tools/altserver.zip`（原始包） |

这是官方原包，`codesign --verify --deep --strict` 通过，Gatekeeper 不会拦截。**我未替你安装或运行它**，由你双击启动。

## 首次安装（一次性）

1. 双击 **`/Applications/AltServer.app`** 启动（已从 `tools/` 安装到官方推荐路径），菜单栏出现 AltServer 图标。

> **macOS 26 Tahoe 特别注意（已实测）**：系统用 **StatusKit** 按「启动该 App 的进程」归因第三方菜单栏项。若从终端 `open -a` 或脚本启动，图标会被归到终端名下；而终端的「允许在菜单栏显示」若关闭，状态项会被**静默拦截**——App 进程在跑、偏好已写、更新已检查，但菜单栏永远不绘制图标，看起来像"双击没反应"。
> 判定证据：`defaults read com.apple.controlcenter` 中 `HasAttemptedMenuBarWorkflowMigration=1`、`NSStatusItem Visible Item-0..10` 全为 `false`；`CGWindowListCopyWindowInfo` 里没有 AltServer 的状态项窗口。
> 处置顺序：**① 必须从 Finder 双击启动**（LaunchServices，脱离终端进程树）→ ② 系统设置 → 菜单栏 →「允许在菜单栏显示」打开 AltServer → ③ `killall SystemUIServer` 刷新菜单栏 → ④ 刘海机型腾空间（⌘ 拖动图标靠近时钟、关掉不用的控制中心项，或装 Ice / Hidden Bar）。本工作区已执行 ③ 并把 App 安装到 `/Applications`。
2. **首次需装 Mail 插件**（提供 anisette 数据）：菜单栏 AltServer → **Install/Update Mail Plug-in**；然后打开「邮件」App → 设置 → 通用 → **管理插件** → 勾选 `AltPlugin` → 重启邮件 App。macOS 较新版本若 AltServer 不提示插件，可跳过。
3. 数据线连接 iPhone，解锁并点「信任此电脑」。
4. 菜单栏 AltServer → **Install AltStore** → 选择你的设备 → 输入**免费 Apple ID** 及密码（建议专门注册一个小号，不用主号）。AltStore 会自动装到手机。
5. 手机上「设置 → 通用 → VPN 与设备管理」信任该开发者。

> 免费账号限制：同时最多 3 个侧载 App、每 7 天最多 10 个 App ID、签名 7 天有效。AltServer 常驻 Mac 且手机与 Mac 在同一 Wi-Fi 时，AltStore 会**后台自动续签**，无需每周手动操作。

## 把 Словник 装进手机

1. 在 `https://github.com/kdlkdl111/SlovnikApp/actions` 打开最新成功运行，下载 Artifact 并解压出 `SlovnikApp-unsigned-<编号>.ipa`。
2. 用 AirDrop、iCloud 文件或数据线把 `.ipa` 放到 iPhone 的「文件」App 里。
3. 打开手机上的 **AltStore** → **My Apps** → 右上角 **+** → 选择该 `.ipa`。AltStore 会用你的免费 Apple ID 重新签名并安装。
4. 桌面出现 Словник 图标。联网查词由 App 内 `URLSession` 直连 `dabkrs.com` / `bkrs.info` / `ru.wiktionary.org`，**不依赖任何后台服务、不需要电脑常开**（只有 7 天续签需要 AltServer 在线）。

> 若安装时报「无法验证其完整性」，先用 `bash scripts/check-ipa.sh <文件.ipa>` 体检；未签名 IPA 是正常的，交给 AltStore 签名即可，**不要**直接拖进 Finder/其他安装器。

## 边用边改的循环

```bash
cd ios
# 改代码后一键：语法校验 → 提交 → 推送 → 云编译自动出包
bash scripts/iterate.sh "修改说明"
```

`iterate.sh` 依次做：`swiftc -parse` 全量 Swift 语法校验 → plist / asset JSON 校验 → 上架就绪检查（仅提示，不阻断）→ `git add/commit/push` → 输出 Actions 链接。推送会自动触发云编译，约 2 分钟出新 IPA。

出新包后：下载 → AltStore `+` 导入（同 Bundle ID 会覆盖升级，词库数据保留在设备本地 SwiftData 中）。

### 常见修改点对照

| 想改什么 | 改哪里 |
|---|---|
| 查词数据源、字段解析规则 | `SlovnikApp/DictionaryEngine.swift`（`DefaultSources.config`、`FieldRule`、各适配器） |
| HTML 选择器 / 表格 / 重音提取 | `SlovnikApp/HTMLKit.swift` |
| 词条模型、中俄切分、文本清洗 | `SlovnikApp/Models.swift` |
| 速记录入、自动查词填入 | `Views/CaptureView.swift`、`AutoFill.swift` |
| 词库、示例数据、导入导出、设置 | `SlovnikApp/Store.swift`、`Views/SettingsView.swift`、`Views/LexiconView.swift` |
| 归纳统计、背诵 SRS | `Views/InsightsView.swift`、`Views/ReviewView.swift` |
| 朗读语音 | `SlovnikApp/Speech.swift` |
| 图标 | 改 `scripts/gen-appicon.swift` 后重跑生成 1024 PNG |
| 版本、Bundle ID、最低系统 | `SlovnikApp.xcodeproj/project.pbxproj` |

### 不装手机也能验证

- `bash scripts/check-ipa.sh <ipa>`：IPA 结构与签名状态体检。
- `bash scripts/check-appstore-readiness.sh`：上架就绪检查。
- `cd ../pwa && PORT=8765 HOST=127.0.0.1 node server.js`：本机浏览器打开 `http://127.0.0.1:8765`，可快速验证三个数据源的查词返回（服务端同源代理）。注意 PWA 前端与原生 SwiftUI 是两套代码，改 PWA 不等于改原生 App；此处只用来验证**数据源与解析结果**。

## 与上架阶段的关系

当前所有改动都在 `main` 分支，云编译默认 `unsigned` 模式（免费侧载用）。等最后要上架时：

1. 加入 Apple Developer Program（$99/年）；
2. 按 `APPSTORE-READINESS.md` 填 4 个 Secret，`build_mode` 选 `signed` 产出已签名 IPA；
3. 上传 App Store Connect → TestFlight → 提交审核。

工程已按 App Store 要求加固（合规图标、无 ATS 全局例外、出口合规声明、启动屏），**现在不需要动这些**，也不影响当前侧载使用。
