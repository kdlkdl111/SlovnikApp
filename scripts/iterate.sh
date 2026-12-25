#!/usr/bin/env bash
# 自用迭代一键流程：本地校验 → 提交 → 推送 → 云编译自动出包。
# 用法：bash scripts/iterate.sh "修改说明"
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/.." && pwd)"; cd "$ROOT"
MSG="${1:-迭代更新}"

echo "[1/5] Swift 语法快速校验（swiftc -parse，不做类型检查）"
if ! swiftc -parse SlovnikApp/*.swift SlovnikApp/Views/*.swift > /tmp/slovnik-parse.log 2>&1; then
  cat /tmp/slovnik-parse.log; echo "错误：语法校验未通过，已中止推送"; exit 1
fi
echo "     OK：$(find SlovnikApp -name '*.swift' | wc -l | tr -d ' ') 个 Swift 文件解析通过"

echo "[2/5] 配置文件校验"
plutil -lint SlovnikApp/Info.plist >/dev/null
ruby -e "require 'yaml'; YAML.load_file('.github/workflows/build-ipa.yml')" >/dev/null 2>&1 || true
python3 - <<'PY'
import json, glob
for p in glob.glob('SlovnikApp/Assets.xcassets/**/Contents.json', recursive=True):
    json.load(open(p))
print('     OK：plist / asset catalog JSON')
PY

echo "[3/5] 上架就绪检查（当前阶段仅作参考，不阻断）"
bash scripts/check-appstore-readiness.sh > /tmp/slovnik-readiness.log 2>&1 || true
tail -3 /tmp/slovnik-readiness.log | sed 's/^/     /'

echo "[4/5] 提交并推送"
git add -A
if git diff --cached --quiet; then echo "     无改动，跳过提交"; else
  git commit -m "$MSG"
  git push origin main
fi

echo "[5/5] 完成"
echo "     云编译已由 push 自动触发（约 2 分钟）："
echo "     https://github.com/kdlkdl111/SlovnikApp/actions"
echo "     下载最新 Artifact → 解压出 .ipa → 用 AltStore 的 + 导入覆盖安装。"
echo "     装前可先体检：bash scripts/check-ipa.sh <文件.ipa>"
