#!/usr/bin/env bash
# 在任何装有 Xcode 的 Mac 上一键产出未签名 .ipa（无需 Apple 账号）。
# 用法：bash scripts/build-unsigned-ipa.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
cd "$ROOT"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "错误：本机未安装 Xcode（仅 Command Line Tools 无法编译 iOS 应用）。"
  echo "请改用 .github/workflows/build-ipa.yml 在 GitHub Actions 云端编译。"
  exit 1
fi

echo "Xcode: $(xcodebuild -version | tr '\n' ' ')"
echo "工程: $ROOT/SlovnikApp.xcodeproj"

# 注意：xcodebuild 指定 -derivedDataPath 时必须同时有 -scheme；
# 本工程用 -target，故以 SYMROOT/OBJROOT 指定输出目录。
xcodebuild -project SlovnikApp.xcodeproj \
  -target SlovnikApp \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  SYMROOT="$PWD/build/Products" \
  OBJROOT="$PWD/build/Intermediates" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  -quiet

APP="build/Products/Release-iphoneos/SlovnikApp.app"
if [ ! -d "$APP" ]; then echo "错误：未生成 .app"; exit 1; fi

mkdir -p out/Payload
rm -rf out/Payload/SlovnikApp.app
cp -R "$APP" out/Payload/
(cd out && zip -q -r -X SlovnikApp-unsigned.ipa Payload)

echo ""
echo "完成：$ROOT/out/SlovnikApp-unsigned.ipa"
echo "下一步：用 Sideloadly 或 AltStore 以免费 Apple ID 签名后安装到 iPhone（7 天有效期，可自动续签）。"
