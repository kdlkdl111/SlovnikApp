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

xcodebuild -project SlovnikApp.xcodeproj \
  -target SlovnikApp \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  -quiet

APP="build/Build/Products/Release-iphoneos/SlovnikApp.app"
if [ ! -d "$APP" ]; then echo "错误：未生成 .app"; exit 1; fi

mkdir -p out/Payload
rm -rf out/Payload/SlovnikApp.app
cp -R "$APP" out/Payload/
(cd out && zip -q -r SlovnikApp-unsigned.ipa Payload)

echo ""
echo "完成：$ROOT/out/SlovnikApp-unsigned.ipa"
echo "下一步：用 Sideloadly 或 AltStore 以免费 Apple ID 签名后安装到 iPhone（7 天有效期，可自动续签）。"
