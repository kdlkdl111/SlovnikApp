#!/usr/bin/env bash
# App Store 上架就绪检查：验证那些「不报错但会被审核/上传拒绝」的静默缺陷。
# 用法：bash scripts/check-appstore-readiness.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/.." && pwd)"; cd "$ROOT"

PLIST="SlovnikApp/Info.plist"
ICON="SlovnikApp/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
PBX="SlovnikApp.xcodeproj/project.pbxproj"
FAIL=0

ok()   { printf '  OK   %s\n' "$1"; }
bad()  { printf '  FAIL %s\n' "$1"; FAIL=1; }
warn() { printf '  WARN %s\n' "$1"; }

echo "=== App Store 上架就绪检查 ==="

echo "[1] 图标"
if [ ! -f "$ICON" ]; then bad "缺少 1024x1024 图标 $ICON（App Store 上传会被拒）"; else
python3 - "$ICON" <<'PY'
import struct, sys, os
p = sys.argv[1]
d = open(p, 'rb').read()
w, h = struct.unpack('>II', d[16:24])
ct = d[25]
if w != 1024 or h != 1024: print(f'  FAIL 图标尺寸 {w}x{h}，应为 1024x1024')
elif ct != 2: print(f'  FAIL PNG colortype={ct}，必须为 2 (RGB 无 alpha 通道)')
else: print(f'  OK   图标 1024x1024 RGB 无 alpha，{os.path.getsize(p)} 字节')
PY
fi
grep -q '"filename"' SlovnikApp/Assets.xcassets/AppIcon.appiconset/Contents.json \
  && ok "AppIcon Contents.json 已引用图标文件" || bad "AppIcon Contents.json 未引用 filename"

echo "[2] 网络与加密合规"
if grep -q 'NSAllowsArbitraryLoads' "$PLIST"; then
  bad "Info.plist 仍含 NSAllowsArbitraryLoads（ATS 全局关闭是审核常见拒绝点；数据源均为 HTTPS，无需开启）"
else ok "未滥用 ATS 全局例外"; fi
if grep -q 'ITSAppUsesNonExemptEncryption' "$PLIST"; then
  ok "已声明 ITSAppUsesNonExemptEncryption（上传时不再反复询问出口合规）"
else warn "未声明 ITSAppUsesNonExemptEncryption"; fi

echo "[3] 版本与标识"
for k in MARKETING_VERSION CURRENT_PROJECT_VERSION PRODUCT_BUNDLE_IDENTIFIER; do
  if grep -q "$k" "$PBX"; then ok "$k 已在工程配置"; else bad "缺少 $k"; fi
done
grep -q 'DEVELOPMENT_TEAM = ""' "$PBX" \
  && warn "DEVELOPMENT_TEAM 为空 —— 上架前需填你的 10 位 Team ID（或用 CI 的 IOS_TEAM_ID Secret）" \
  || ok "DEVELOPMENT_TEAM 已配置"

echo "[4] 权限描述"
python3 - "$PLIST" <<'PY'
import plistlib, sys
d = plistlib.load(open(sys.argv[1], 'rb'))
ns = [k for k in d if k.startswith('NS') and k.endswith('UsageDescription')]
for k in ns: print(f'  OK   {k}: {d[k]}')
if not ns: print('  OK   未声明敏感权限')
PY

echo ""
if [ "$FAIL" -eq 0 ]; then
  echo "结论：工程侧上架就绪（账号、证书、描述文件与 App Store Connect 元数据仍需你补齐）。"
else
  echo "结论：存在必须修复的缺陷（见上方 FAIL）。"
fi
exit "$FAIL"
