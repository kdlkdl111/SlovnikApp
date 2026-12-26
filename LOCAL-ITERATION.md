# 当前阶段：自用、修改与迭代（上架留到最后）

## 定位

上架 App Store 是**最后阶段**才做的事，现在不需要付费账号。当前阶段只需要**普通免费 Apple ID**（就是你 iPhone 上登录的那个），用 **AltStore + AltServer** 免费签名安装，边用边改。

> **若本机 macOS 26.4 上 AltServer 菜单栏图标始终不出现**：该环境的 StatusKit 从未注册 AltServer 的状态项，菜单栏路径实测无法打通（详见文末诊断结论）。此时**先走「立即可用：局域网 PWA」**——不需要签名、Apple ID、菜单栏或任何桌面工具，iPhone 上即可得到独立全屏图标并联网查词，且改代码后刷新即生效，最适合当前「自用 + 补充修改」阶段。原生 `.ipa` 路线可留到换一台电脑或系统更新后再走，工程与 CI 产物都保留着。

`Sideloadly` 官网 CDN 在本环境实测下载为 0 字节，已放弃。改用 **AltStore 官方 CDN**（`cdn.altstore.io`，Backblaze + Cloudflare），实测 13.9 MB / 2.7 秒完成，客户端是官方 Developer ID 签名且**已公证**：

| 项 | 值 |
|---|---|
| 客户端 | AltServer 1.8.7（build 106），2026-12-18 构建 |
| 签名 | `Developer ID Application: Yvette Testut (6XVY5G3U44)`，`Notarization Ticket=stapled` |
| 架构 | universal（x86_64 + arm64），Intel / Apple Silicon 均可 |
| 系统要求 | macOS 12.0+ |
| 本机位置 | `tools/AltServer.app`（已解压，可直接双击）、`tools/altserver.zip`（原始包） |

这是官方原包，`codesign --verify --deep --strict` 通过，Gatekeeper 不会拦截。**我未替你安装或运行它**，由你双击启动。

## 立即可用：局域网 PWA（无需签名，推荐先用）

当 macOS 26 菜单栏路径不通时，这是唯一**不依赖任何 GUI 点击**的可用路径。服务端同源代理负责联网查词，iPhone 上的界面与原生 App 功能一致。

1. Mac 上启动服务（工作区已配置好，监听 `PORT`、绑定 `0.0.0.0`）：
   ```bash
   cd /Users/kongdelong/WorkBuddy/2026-12-25-16-44-50/pwa
   PORT=8765 HOST=0.0.0.0 node server.js
   ```
2. 查本机局域网 IP：`ipconfig getifaddr en0`（实测为 `192.168.0.39`；换 Wi-Fi 后会变，需重新查）。
3. **iPhone 与 Mac 连同一 Wi-Fi**，Safari 打开 `http://<Mac 的 IP>:8765`。
4. Safari「分享」→ **添加到主屏幕** → 命名 Словник → 添加。桌面出现独立图标，打开后全屏无浏览器地址栏（`apple-mobile-web-app-capable` 已配置）。
5. 改代码后直接在主屏幕图标里下拉刷新即可，无需重新编译、无需云编译、无需签名。**迭代速度远快于原生 IPA**。

验证过的实测结果（2026-12-26）：`/`、`manifest.webmanifest`、`sw.js`、`icon-180.png` 均 HTTP 200；`/api/health` 返回 `{"ok":true,"app":"Словник","cached":0,"sourceCount":3}`；查 `договор` 返回中文释义「契约，合同，条约，协定」、3 条义项、搭配例句、重音 `догово́р` 与维基语法信息，`dabkrs` 与 `wiktionary` 两个数据源均 `ok:true`。

> 限制：HTTP 局域网下 Service Worker 不注册（非安全上下文），因此**无离线缓存**；词典查询本身走服务端，功能不受影响。若要离线与真正 PWA 能力，需发布到 HTTPS 域名（属发布动作，另行决定）。Mac 关机或换网络后该地址失效；原生 `.ipa` 装好后则完全不依赖电脑。

## 新增功能：文件上传、单词书、分课学习

> 本次改动落在 `pwa/`（当前唯一可运行、可迭代的界面）。原生 SwiftUI 工程是另一套代码，**本轮未同步**。

### 1. 录词页的文件上传通道

「速记入库 → **文件上传**」标签页：拖入或一次选择多个文件 → 选定目标单词书 → 预览并逐条修改 → 全部入库。

- **按文件自动建课**（默认勾选）：每个文件在所选单词书下创建一门课（课名 = 文件名去扩展名），该文件解析出的词条自动归入该课；同名课已存在则复用，不会重复创建。关闭该开关时，改用「目标课程」下拉指定的课。
- 可同时指定统一行业领域、统一标签；可勾选「入库后联网补全空释义」（最多 40 条）。
- 解析结果在预览区可改俄语 / 中文、删行；入库按「归一化俄语 + 释义」去重。
- 单条精录表单也新增「所属单词书 / 所属课程」两个下拉。

支持格式与解析方式：

| 格式 | 实现 | 说明 |
|---|---|---|
| `.docx` | 服务端零依赖 ZIP + `word/document.xml` 提取 | 段落→行、制表符→列，Word 表格「俄语 \t 中文」可正确切分 |
| `.pdf` | macOS PDFKit helper（`pwa/bin/pdftext`，已编译）优先，纯 Node 兜底 | 支持西里尔与中文；扫描件 / 无 Unicode 映射的嵌入字体会给出明确警告，建议转存 docx/txt |
| `.txt` / `.md` / `.html` | 文本解码（UTF-8 / UTF-16 BOM） | HTML 去标签 |
| `.csv` / `.tsv` | 前端 `parseCSV` 按列名取 word / meaning | 支持 BOM 与引号转义 |
| `.json` | 本应用导出的备份 | 直接取 `entries`，并合并 `books` |
| `.doc`（旧二进制） | 不支持 | 明确提示另存为 .docx |

#### 智能提取（重写，针对单词书 / 教材词表）

上传的任何文本都会先经过 `pwa/textanalyze.js` 的**结构化词条分析**（服务端与前端共用同一套规则，`/api/parse-file` 返回 `analysis`），不再逐行「含西里尔就收」。

**① 只提单词，目录不入选。** 以下行被判为 `noise` 并排除，且在「已排除」面板中列出原因：

| 类别 | 判定 |
|---|---|
| 目录 | `Оглавление` / `Содержание` / `目录` 标题及其后带点线引导或页码结尾的行 |
| 页码 / 页眉 | `- 5 -`、`Стр. 104 …`、重复出现的短行 |
| 章节 / 栏目 | `Урок N`、`Раздел`、`Глава`、`第N课`、`语法`、`练习`、`生词表` 等标题；全大写西里尔横幅 |
| 出版信息 | `ISBN`、`Санкт-Петербург`、`Златоуст`、`издание` 等 |

**② 区分词条与扩展内容，中文与俄语严格分离。** `word` 只取行首连续西里尔段，`meaning` 只取中文段，其余一律进 `notes` / `examples`：

| 类型 | 处理 |
|---|---|
| `entry` 单词 / `phrase` 词组 | 默认入选；词组可单独关闭 |
| `grammar` 语法 / 接格 | `читать (что)` 中括号标注从词头剥离进备注；`читать что, кого-что; читать о ком-чём` 之类的接格清单判为扩展，不入库 |
| `aspect` 动词体对 | `познако́миться / знако́миться` 判为扩展，只保留第一个动词为候选 |
| `example` 例句 | `例如：Я читаю книгу. — 我在读书。` 判为扩展 |
| `annotation` 中文说明 | 用户自己写的「动词接格大集合（必背）」「注意：动词变位与重音」「词组」「意义」等纯中文行判为扩展，**绝不混进俄语词条** |
| 上下行 / 双列表格 | 教材「词组 / 意义」表格中 `история любви` 与下一行 `爱情故事` 自动配成一条词组词条，中文行标记为已合并 |

界面新增两个开关：**「词组 / 动词短语作为词条」**（默认开）、**「把扩展内容也选入」**（默认关）。预览区新增**「已排除 N 条」**折叠面板，逐条显示类别、原文与排除原因，可点「加入」恢复；预览行也标注 `词组` / `含语法标注` 等类别。

支持的分隔符仍为 `— / | / Tab / ： / : / , / 空格` 与 CSV 列；自动去行首编号。仅写俄语也可先入库，随后勾选「入库后联网补全空释义」。

### 2. 独立的单词书页面

左侧导航「**单词书 / 分课**」：

- **左栏**：单词书列表（教材名 / 领域名），显示课数、词数、已掌握进度条；可新建、编辑、删除。
- **右栏**：所选书的课程列表，每课显示词数、掌握数、备注；可添加 / 重命名 / 删除课程，或点「词表」查看。
- **下方**：本课单词表（词、释义、词性、掌握等级），点任一词条打开详情；可导出本课 CSV。
- **学习本课**：把背诵范围锁定为该课词表，切到「背诵复习」并开始一轮（默认俄→中）。复习页顶部会显示「当前学习范围：书 · 课」与「清除范围」，也可用复习页新增的「课程」下拉自行切换。

删除书或课程时**只解除归属、不删除词条**，词库中全部保留。

### 3. 数据与备份

- 书 / 课元数据存 `localStorage`（`slovnik_settings_v1_books`），词条归属存于 IndexedDB 词条对象的 `bookId` / `lessonId` 字段。
- 导出 JSON 升级为 `version: 2`，含 `books`；导入时按 id 合并书与课，不会覆盖已有内容。
- CSV 全量导出新增 `book` / `lesson` 两列（写名称，便于 Excel 核对）。

> 已知限制：旧 `.doc` 与扫描版 PDF 无法解析；局域网 HTTP 下 Service Worker 不注册，仍无离线缓存；按文件自动建课时同名课会被复用（若想每份文件独立成课，先改名或手动添加课程）。智能提取是**基于规则的启发式判定**，遇到非常规排版可能误排，请先看「已排除」面板核对并用「加入」恢复，或用两个范围开关调整；分析引擎 `pwa/textanalyze.js` 是服务端与前端共用的单份规则，改它即可全局生效。

## 首次安装（一次性）

1. 双击 **`/Applications/AltServer.app`** 启动（已从 `tools/` 安装到官方推荐路径），菜单栏出现 AltServer 图标。

> **macOS 26 Tahoe 特别注意（已实测）**：系统用 **StatusKit** 按「启动该 App 的进程」归因第三方菜单栏项。若从终端 `open -a` 或脚本启动，图标会被归到终端名下；而终端的「允许在菜单栏显示」若关闭，状态项会被**静默拦截**——App 进程在跑、偏好已写、更新已检查，但菜单栏永远不绘制图标，看起来像"双击没反应"。
> 判定证据：`defaults read com.apple.controlcenter` 中 `HasAttemptedMenuBarWorkflowMigration=1`、`NSStatusItem Visible Item-0..10` 全为 `false`；`CGWindowListCopyWindowInfo` 里没有 AltServer 的状态项窗口。
> 处置顺序：**① 必须从 Finder 双击启动**（LaunchServices，脱离终端进程树）→ ② 系统设置 → 菜单栏 →「允许在菜单栏显示」打开 AltServer → ③ `killall SystemUIServer` 刷新菜单栏 → ④ 刘海机型腾空间（⌘ 拖动图标靠近时钟、关掉不用的控制中心项，或装 Ice / Hidden Bar）。本工作区已执行 ③ 并把 App 安装到 `/Applications`。
> **但本机这四步全部试过后仍未出现图标**，说明不只是归因问题，见文末「macOS 26 菜单栏路径最终诊断结论」。此时直接改用上面的「局域网 PWA」，不要继续在菜单栏上消耗时间。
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

---

## 附录：macOS 26 菜单栏路径最终诊断结论（2026-12-26）

**结论：本机 macOS 26.4 上 AltServer 1.8.7 的状态项从未被系统注册，菜单栏路径无法打通，属系统/应用兼容层问题，不是操作步骤错误。** 继续双击、重启、点「允许在菜单栏显示」都不会改变结果。

| 证据 | 结果 |
|---|---|
| 从 Finder 双击 `/Applications/AltServer.app` | 进程 `84412` 正常运行 |
| `CGWindowListCopyWindowInfo` | 仅一个 0×0 的 layer-1000 窗口；layer-25 状态项窗口**全部 owner=控制中心**，无 AltServer |
| `~/Library/StatusKit` | **空目录** —— StatusKit 从未持久化任何第三方状态项注册 |
| `com.apple.StatusKitAgent` 偏好 | 仅 CloudKit / 启动时间数据，无「允许在菜单栏显示」列表 |
| 强制写 `NSStatusItem Visible Item-0..10 = true` + 重启 ControlCenter | layer-25 窗口 11 → 18，仍全部归「控制中心」；**阴性，已用备份回滚** |
| 签名/公证/架构/Gatekeeper/quarantine | 全部通过 |

另受当前执行环境限制：agent shell **无屏幕录制权限**（`screencapture` 报 `could not create image from display`）、**无辅助功能与自动化权限**（`osascript` 对 System Events / Finder 均 `-10004`），因此无法代为截图确认或点击菜单项。可行观测手段仅为 `CGWindowListCopyWindowInfo` 窗口元数据与 `defaults read`。

**替代与后续**：① 当前阶段先用「局域网 PWA」自用与迭代；② 需要真机原生包时，换一台 Windows/Mac 运行 AltServer（Windows 版无 StatusKit 问题）或等 macOS / AltServer 更新；③ CI 产物 `SlovnikApp-unsigned-10`、Xcode 工程与全部脚本均保留，随时可继续。
