#!/usr/bin/env bash
# IPA 体检：判断一个 .ipa 是「未签名半成品」还是「已可安装」，并定位完整性校验失败的原因。
# 无需 Xcode；macOS / Linux 均可运行（macOS 上额外输出 codesign 详情）。
# 用法：bash scripts/check-ipa.sh /path/to/SlovnikApp-unsigned.ipa
set -uo pipefail

IPA="${1:-}"
if [ -z "$IPA" ] || [ ! -f "$IPA" ]; then
  echo "用法: bash scripts/check-ipa.sh <文件.ipa>"
  echo "提示: GitHub 下载的 Artifact 是 .zip，请先解压出里面的 .ipa 再体检。"
  exit 2
fi

echo "=== 体检对象 ==="
echo "文件: $IPA"
echo "大小: $(wc -c < "$IPA" | tr -d ' ') 字节"
echo "SHA256: $(shasum -a 256 "$IPA" 2>/dev/null | awk '{print $1}' || sha256sum "$IPA" | awk '{print $1}')"
echo ""

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. ZIP 完整性 ==="
if unzip -t -q "$IPA" >/dev/null 2>&1; then
  echo "OK   zip 结构完整，可正常解压"
else
  echo "FAIL zip 已损坏 —— 重新从 GitHub Artifact 下载（下载中断常导致此问题）"
  exit 1
fi
if ! unzip -q -o "$IPA" -d "$TMP" >/dev/null 2>&1; then
  echo "FAIL 解压失败"; exit 1
fi

echo ""
echo "=== 2. Payload 结构 ==="
if [ ! -d "$TMP/Payload" ]; then
  echo "FAIL 缺少顶层 Payload/ 目录 —— IPA 打包格式非法"
  exit 1
fi
APPS=()
while IFS= read -r d; do APPS+=("$d"); done < <(find "$TMP/Payload" -maxdepth 1 -name '*.app' -type d)
if [ "${#APPS[@]}" -ne 1 ]; then
  echo "FAIL Payload/ 下应有且仅有 1 个 .app，实际 ${#APPS[@]} 个"
  find "$TMP/Payload" -maxdepth 1 -print
  exit 1
fi
APP="${APPS[0]}"
echo "OK   Payload/$(basename "$APP")"

echo ""
echo "=== 3. Info.plist 与可执行文件 ==="
python3 - "$APP" <<'PY'
import os, sys, plistlib
app = sys.argv[1]
p = os.path.join(app, 'Info.plist')
if not os.path.isfile(p):
    print('FAIL 缺少 Info.plist'); sys.exit(1)
with open(p, 'rb') as f:
    d = plistlib.load(f)
keys = ['CFBundleIdentifier','CFBundleExecutable','CFBundleName','CFBundleDisplayName',
        'CFBundleShortVersionString','CFBundleVersion','MinimumOSVersion','CFBundlePackageType',
        'CFBundleSupportedPlatforms','UIRequiredDeviceCapabilities']
for k in keys:
    if k in d: print(f'  {k:34s} = {d[k]}')
bid = d.get('CFBundleIdentifier','')
exe = d.get('CFBundleExecutable','')
if '$(' in str(bid):
    print('FAIL CFBundleIdentifier 仍是未替换的构建变量 —— 工程配置有误')
if not exe or '$(' in str(exe):
    print('FAIL CFBundleExecutable 缺失或未替换'); sys.exit(1)
exepath = os.path.join(app, exe)
if not os.path.isfile(exepath):
    print(f'FAIL 可执行文件 {exe} 不存在于 .app 内'); sys.exit(1)
size = os.path.getsize(exepath)
with open(exepath,'rb') as f: magic = f.read(4)
arch = {b'\xcf\xfa\xed\xfe':'arm64 (Mach-O 64-bit, 真机可用)',
        b'\xce\xfa\xed\xfe':'i386/x86 (模拟器，不能装真机)',
        b'\xca\xfe\xba\xbe':'fat/universal'}.get(magic,'未知')
print(f'  {"可执行文件":34s} = {exe}  ({size} 字节, {arch})')
if magic == b'\xce\xfa\xed\xfe':
    print('FAIL 这是模拟器编译产物，装不到 iPhone'); sys.exit(1)
if 'MinimumOSVersion' not in d:
    print('WARN 无 MinimumOSVersion（部分安装器依赖此键；Sideloadly 会从 Mach-O 读取）')
PY

echo ""
echo "=== 4. 签名状态（决定能否安装） ==="
SIGNED=0
if [ -d "$APP/_CodeSignature" ]; then
  echo "  存在 _CodeSignature/ : $(ls -1 "$APP/_CodeSignature" | tr '\n' ' ')"
  SIGNED=1
else
  echo "  无 _CodeSignature/ —— 该 .app 未被签名"
fi
if [ -f "$APP/embedded.mobileprovision" ]; then
  echo "  存在 embedded.mobileprovision"
  SIGNED=1
else
  echo "  无 embedded.mobileprovision"
fi

if [ "$SIGNED" -eq 1 ] && command -v codesign >/dev/null 2>&1; then
  echo "  --- codesign -dv ---"
  codesign -dv --verbose=2 "$APP" 2>&1 | sed 's/^/  /'
  echo "  --- entitlements ---"
  codesign -d --entitlements :- "$APP" 2>/dev/null | sed 's/^/  /' || echo "  (无法读取 entitlements)"
  echo "  --- 校验 ---"
  codesign --verify --deep --strict --verbose=2 "$APP" 2>&1 | sed 's/^/  /' && echo "  OK 签名校验通过" || echo "  FAIL 签名校验不通过"
fi

echo ""
echo "=== 结论 ==="
if [ "$SIGNED" -eq 0 ]; then
  cat <<'EOF'
  这是【未签名 IPA】—— 结构正常，但 iOS 不允许直接安装。
  出现「无法安装，因为无法验证其完整性」是必然结果，原因不在文件损坏，而在缺少 Apple 签名。

  正确做法（必须有一台 Windows 或 Mac 电脑 + 数据线）：
    1. 安装最新版 Sideloadly（https://sideloadly.io），用数据线连接 iPhone；
    2. 填入你的免费 Apple ID，把这个 .ipa 拖进去，点 Start；
       Sideloadly 会重新签名并注入描述文件，然后直接装到手机；
    3. 首次打开前：iPhone「设置 → 通用 → VPN 与设备管理」信任该开发者。

  注意：把未签名 IPA 直接拖进 爱思助手 / Apple Configurator / TrollStore(巨魔) /
  轻松签 / ESign 等手机端或桌面端安装器，都会报「无法验证其完整性」。
EOF
else
  cat <<'EOF'
  这是【已签名 IPA】。若仍报「无法验证其完整性」，按以下顺序排查：
    1. 设备系统版本低于 MinimumOSVersion（本工程为 iOS 17.0，SwiftData 要求）；
    2. 描述文件未包含本机 UDID，或证书与描述文件不匹配 —— 用 Sideloadly 重签一次；
    3. 手机上已存在同 Bundle ID 但由另一证书签名的 App —— 先删除旧图标再装；
    4. 免费证书未被信任：设置 → 通用 → VPN 与设备管理 → 信任开发者；
    5. Sideloadly 版本过旧不支持当前 iOS 大版本 —— 升级到最新版后重签。
EOF
fi
