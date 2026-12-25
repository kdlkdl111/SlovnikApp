# 没有 Xcode，如何把 Словник 装到 iPhone / iPad

## 结论先行

iOS 的编译与签名是两件独立的事：**编译需要 Xcode 工具链**，**安装需要 Apple 签名**。
本机没有 Xcode 只影响第一件；编译可以移到云端完成，签名可以用免费 Apple ID 由侧载工具完成。
因此有四条可行路径，按门槛从低到高排列：

| 路径 | 需要 Xcode | 需要 Apple 账号 | 产物 | 主要限制 |
|---|---|---|---|---|
| A. PWA 添加到主屏幕 | 否 | 否 | 独立全屏图标与窗口 | 需一个 HTTPS 在线地址；不是 App Store 原生包 |
| B. GitHub Actions 云编译 + 侧载 | 否（云端有） | 免费 Apple ID | **真·原生 .ipa** | 免费签名 7 天有效，需每 7 天自动续签 |
| C. 在 Mac 上安装 Xcode | 是（免费安装） | 免费 Apple ID | **真·原生 .ipa** | 下载约 3–5 GB，需 macOS 空间 |
| D. 付费开发者账号 + 云编译签名 | 否（云端有） | $99/年 | 已签名 .ipa / TestFlight | 年费，签名 1 年有效 |

**当前阶段（自用与迭代）请直接看 `LOCAL-ITERATION.md`**：用免费 Apple ID + AltStore/AltServer 安装，边用边改，无需付费账号、无需 Sideloadly。`APPSTORE-READINESS.md` 是最后上架阶段才需要的清单。

**若要真正的原生 App 且完全不装 Xcode，选 B。**
**若目标是上线 App Store，见 `APPSTORE-READINESS.md`**：上线必需付费开发者账号（$99/年），而付费账号可直接走路径 D 的 `signed` 模式产出**已签名 IPA**，用 Finder / Apple Configurator / Transporter 安装或上传，完全绕开 Sideloadly、anisette 与免费签名 7 天限制。

工作流已经写进本工程，不需要你写任何编译命令。

---

## 路径 B：GitHub Actions 云端编译（推荐）

GitHub 的 macOS 托管 runner 预装完整 Xcode 与 iOS SDK，等于一台远程 Mac。

### 步骤

1. 在 https://github.com/new 新建空仓库 `SlovnikApp`，设为 **Public**（私有仓库 macOS runner 分钟数按 10 倍计费），**不要**勾选初始化 README / .gitignore / License。
2. 推送本 `ios/` 目录（已初始化好本地 Git 仓库，含 `.github/` 隐藏目录、remote 与两个提交）：
   ```bash
   cd ios
   bash scripts/push-to-github.sh
   ```
   该脚本用本机已认证的 SSH key 推送；推送完成即 **自动触发** 云编译，无需 token、无需在网页点击。
   > 若把整个解压目录作为仓库根也可以，工作流会自动探测 `ios/SlovnikApp.xcodeproj`。
3. 需要手动重跑或切换模式时：仓库 → **Actions** → 左侧 **Build Slovnik IPA** → **Run workflow**：
   - `build_mode` 选 `unsigned`（默认，零门槛）或 `signed`；
   - 需要模拟器版可勾选 `include_simulator`。
4. 工作流使用 `macos-15-intel`：arm64 runner（`macos-15`）在公开仓库常因容量排队 15 分钟后仍分配不到机器，Intel runner 实测约 2 分钟完成编译。在成功的运行页面底部 **Artifacts** 下载 `SlovnikApp-unsigned-<编号>.zip`（约 600 KB），解压得到 `SlovnikApp-unsigned.ipa`。**下载 Artifact 需要浏览器已登录 GitHub**，匿名请求返回 404。
5. 若失败，运行页面的 **Annotations** 会直接给出全部 xcodebuild 错误行（工作流已把 `build.log` 中的 `: error:` 行写成公开注解并附 Step Summary）。

### 已验证的编译结果

2026-12-25 在 `kdlkdl111/SlovnikApp` 上以 Xcode 16.4 / `macos-15-intel` 完整编译通过，产物 `SlovnikApp-unsigned-8`（sha256 `8d043b6e…`，600 KB）。过程中修复的实际缺陷：

- `-derivedDataPath` 与 `-target` 不兼容（xcodebuild 要求同时给出 `-scheme`）→ 改用 `SYMROOT`/`OBJROOT`。
- `@StateObject` 的 wrappedValue 不可重新赋值 → 为 `CaptureDraft` 增加 `reset()`。
- SwiftData 模型不适用 `@ObservedObject` → 改 `@Bindable`。
- `InsightsView` 单个 ViewBuilder 表达式过大导致类型检查超时，且把计算属性 `activityDates` 误当函数调用 → 拆分为 5 个视图属性并修正。
- `ReviewView.gradeButton` 内引用了作用域外的 `e` → 改用 `current?`。
- `TagView(text:)`、`DetailBlock(title:content:)` 参数标签不一致 → 统一调用。

工作流每次打包后会运行 `scripts/check-ipa.sh` 做结构自检，结论写入运行页 Step Summary，并附 `<包名>-check.txt` 到 Artifact。

### 侧载安装（不可跳过的步骤）

未签名 `.ipa` **不能直接安装**。iOS 在安装时会校验 Apple 签名，只有 Sideloadly / AltStore / Xcode 用你的 Apple ID 补签后才能通过。

1. 在 Windows 或 Mac 上安装 **Sideloadly**（https://sideloadly.io，或 **AltStore + AltServer**），用数据线连接 iPhone 并解锁、点「信任此电脑」。
2. 填入你的**免费 Apple ID**，把 `.ipa` 拖入 Sideloadly，点击 **Start**。工具会自动注册设备 UDID、生成描述文件、重签并直接安装到手机。
3. 首次打开前，在 iPhone「设置 → 通用 → VPN 与设备管理」中信任该开发者。
4. 完成。桌面出现 Словник 图标；联网查词由 App 内 `URLSession` 直连数据源，不依赖任何后台服务。

> 免费 Apple ID 签名有效期 7 天。Sideloadly 开启自动续签、或 AltStore 在同一 Wi-Fi 下后台刷新，即可长期免手动干预。

### 安装失败：无法验证其完整性

这条报错（英文 *Unable to install because its integrity could not be verified*）的含义是**安装时签名校验失败**，不等于文件损坏。先运行体检脚本定位：

```bash
cd ios && bash scripts/check-ipa.sh ~/Downloads/SlovnikApp-unsigned.ipa
```

脚本会检查 zip 完整性、`Payload/` 结构、Info.plist 关键键、Mach-O 架构、`_CodeSignature` 与 `embedded.mobileprovision`，并给出对应结论。

按概率排序的原因与处置：

| 原因 | 判断方式 | 处置 |
|---|---|---|
| 把**未签名 IPA** 直接交给安装器 | 体检结论为「未签名 IPA」 | 用 Sideloadly / AltStore 重签；未签名 IPA 拖进爱思助手、Apple Configurator、TrollStore（巨魔）、轻松签、ESign 等必然报此错 |
| 手机端工具（巨魔/轻松签/ESign）直接装 | 无电脑、在 iPhone 上操作 | 这类工具需要 CoreTrust 绕过或自带证书签名，普通 unsigned IPA 不适用；改用 Sideloadly（需电脑），或走路径 A 的 PWA |
| Sideloadly 版本过旧，不支持当前 iOS 大版本 | 签名看似成功但安装被拒 | 升级 Sideloadly 到最新版后重签 |
| 设备上已有同 Bundle ID、由另一证书签名的残留 App | 之前装过 | 删除旧图标再装；必要时在 Sideloadly 高级选项里换一个 Bundle ID |
| 证书/描述文件与设备 UDID 不匹配 | 体检显示已签名但 codesign 校验异常 | 重新用 Sideloadly 完整签名一次，不要复用旧的签名产物 |
| 设备系统低于 iOS 17.0 | 「设置 → 通用 → 关于本机」 | 升级系统；SwiftData 要求 iOS 17+，无法下调部署目标 |
| Artifact 下载不完整 | 体检第 1 步报 zip 损坏 | 重新从 GitHub 下载（需浏览器已登录） |

**关键结论**：CI 产物结构经自检无误时，问题一定在签名与信任环节，重新编译或重新下载 IPA 不会改变结果。

#### 官网打不开时：官方下载入口

`sideloadly.io` 由 Cloudflare 承载，2026-12-25 实测本机 `HTTP 200` 可达。若你的网络打不开，按优先级使用官方入口（**不要用第三方"镜像/破解版"聚合站**）：

| 入口 | 地址 |
|---|---|
| 官方 GitHub 下载仓库（推荐，含全部直链） | https://github.com/SideloadlyiOS/Sideloadly-Download |
| Windows 64 位安装包直链 | https://sideloadly.io/SideloadlySetup64.exe |
| macOS 安装包直链 | https://sideloadly.io/SideloadlySetup.dmg |
| winget / Scoop | `winget install iOSGods.Sideloadly`；`scoop install winapps/sideloadly` |

直链实测返回 `200`（文件约 50 MB / 40 MB）。若网页能开但点下载无效，多半是广告拦截插件挡住了下载页的验证框；换 DNS（如 1.1.1.1）、关拦截插件，或把链接复制到电脑浏览器打开。

#### Sideloadly 已装且仍报此错：按顺序执行

先确认一个常被误解的点：**「设置 → 通用 → VPN 与设备管理 → 信任开发者」对这条报错无效**。这条报错发生在**安装阶段**，App 根本没装上，此时没有可信任的证书条目；信任只在安装成功后首次打开时才有意义。同理「开发者模式」也救不了安装阶段。

1. **升到 v0.80.0 或更新**。当前最新版 v0.80.0 用 Rust 重写核心，修复了 2FA 登录、Apple 破坏 Xcode client identity 导致的登录失败、iTunes Anisette 的 503，并新增 IPA 预检（架构 / dylib 问题会在安装失败时给出告警）。旧版在 2026 年的 Apple 服务端策略下大概率直接签不出有效描述文件。
2. **检查 anisette 设置**：Advanced Options 里先试 **Local / Fake Anisette**，再试 Remote。2026-09 起 Apple 拒绝以 Xcode 名义发来的请求，2026-11-20 起拒绝标记为 `macOS;` 的身份，默认 `ani.sidestore.io` 已在被拒之列。换服务器后重置 `adi.pb` 再重新登录；报 503 是 Apple 限流，等 5–15 分钟，不要连点。Windows 还可清理 `C:\ProgramData\Apple Computer\iTunes\adi` 后重试。
3. **Windows 必须用非商店版 iTunes + iCloud**：若 iTunes 来自 Microsoft Store，先卸载，改从 Apple 官网下载独立安装包，连接设备并在 iTunes 里点一次「信任」，重启电脑后再开 Sideloadly。商店版会导致 `NP_E_CONN_FAILED`、`AFC_E_MUX_ERROR` 或签名产出无效。
4. **把签名结果拿出来看**：Sideloadly 的 **Export** 可导出已签名 IPA，对本工程的体检脚本跑一次：
   ```bash
   bash scripts/check-ipa.sh ~/Downloads/SlovnikApp-signed-by-sideloadly.ipa
   ```
   - 若结论是「未签名 IPA」→ Sideloadly 根本没签成功，问题在第 1–3 步（登录 / anisette / iTunes）；
   - 若结论是「已签名 IPA」且 `codesign --verify` 通过 → 签名没问题，转向设备侧：UDID 登记、日期时间、3 App 上限；
   - 若 `codesign --verify` 失败 → 签名产物损坏，换最新 Sideloadly 重签。
5. **设备侧三项**：设置 → 通用 → 日期与时间 → 打开「自动设置」（时钟不准会让有效证书被判为过期）；关闭可能拦截 `https://ppq.apple.com` 的 VPN / DNS 过滤；删除主屏幕上灰色或半安装的图标。免费账号同时最多 **3 个**侧载 App、每 7 天最多 **10 个 App ID**，超限时新安装会失败。
6. **要详细错误码**（可选）：在 Mac 上 `brew install libimobiledevice usbmuxd` 后执行 `ideviceinstaller -i <已签名.ipa>`，会比 iPhone 弹窗给出更具体的拒绝原因（profile / entitlements / 文件）。
7. **仍然失败**：改用 **AltStore + AltServer** 或 **SideStore** 作为第二套签名工具；若两者都失败，说明是该 Apple ID / 设备组合被 Apple 侧限制，换一个专门注册的免费 Apple ID（不要用主号）再试。

> 补充：若你有付费开发者账号（$99/年），直接走本文件「路径 D」的 `build_mode = signed`，CI 产出**已签名** IPA，可用 Finder / Apple Configurator 直接安装，完全绕开 Sideloadly、anisette 与 7 天限制。

### 有付费开发者账号时（路径 D）

在仓库 **Settings → Secrets and variables → Actions** 添加 4 个 Secret：

| Secret | 内容 |
|---|---|
| `IOS_CERT_P12_BASE64` | `iPhone Distribution` 证书导出为 `.p12` 后 `base64 -i cert.p12` 的输出 |
| `IOS_CERT_PASSWORD` | 导出 `.p12` 时设置的密码 |
| `IOS_PROVISION_PROFILE_BASE64` | 对应 `com.slovnik.ios` 的 Ad Hoc / App Store 描述文件的 base64 |
| `IOS_TEAM_ID` | 开发者账号 Team ID（10 位） |

再以 `build_mode = signed` 运行，直接产出**已签名** `SlovnikApp-signed.ipa`，可用 Finder / Apple Configurator 安装，或上传 TestFlight，无需侧载工具、无 7 天限制。

### 本机已有 Xcode 时

```bash
cd ios && bash scripts/build-unsigned-ipa.sh
```
产出 `ios/out/SlovnikApp-unsigned.ipa`，同样交给 Sideloadly 签名安装。

---

## 路径 A：PWA 添加到主屏幕（零门槛，最快可用）

工作区 `pwa/` 已备好可部署版本：服务端同源提供联网查词代理（规避 Safari 的 CORS 限制），前端带 Web App Manifest、Service Worker 与 Apple 全屏元信息。

在 iPhone Safari 打开部署后的 HTTPS 地址 → **分享 → 添加到主屏幕**，即得到独立图标、无浏览器地址栏的全屏窗口，数据与词库存于本机浏览器。
这一步不需要 Xcode、不需要 Apple ID、不需要签名；代价是它不是 App Store 原生包，且需要在线地址常驻。

> 当前 `pwa/` 已完成本地改造，尚未发布上线；需要在线地址时再执行发布即可。

---

## 路径 C：安装 Xcode

App Store 搜索 Xcode 免费安装（约 3–5 GB），双击 `SlovnikApp.xcodeproj` → Signing & Capabilities 选择个人 Team → 选真机 → Run。
这是官方路径，调试最方便，但需要下载体积与磁盘空间。

---

## 路径 E：iPad 上的 Swift Playgrounds（补充，不推荐用于本工程）

Swift Playgrounds 4 可在 iPad 上编译 SwiftUI 应用，但本项目含 13 个 Swift 文件、SwiftData 与自定义资源目录，需重构为 `.swiftpm` 包，且真机分发仍需开发者账号。仅作概念备选。

---

## 关键约束（务必了解）

1. **任何路径都绕不开签名**：iOS 不允许安装未经 Apple 签名的应用。未签名 .ipa 只是"半成品"，必须由 Sideloadly / AltStore / Xcode 用 Apple ID 补签。
2. **免费签名 7 天，付费签名 1 年**；免费签名同时最多 3 个 App、需真机 UDID 注册（侧载工具自动完成）。
3. **Bundle ID** 为 `com.slovnik.ios`；若与你的账号下已有 App 冲突，改 `project.pbxproj` 中两处 `PRODUCT_BUNDLE_IDENTIFIER`，并同步更新描述文件。
4. **最低系统 iOS 17.0**（SwiftData 要求），iPhone / iPad 通用（`TARGETED_DEVICE_FAMILY = 1,2`）。
5. 云端 runner 的 macOS 版本随 GitHub 更新，工作流已固定 `macos-15` 并自动选择最新 Xcode，避免未来版本漂移导致编译失败。
