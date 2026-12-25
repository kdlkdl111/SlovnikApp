#!/usr/bin/env bash
# 在 GitHub 网页创建空仓库 kdlkdl111/SlovnikApp（Public，不要初始化 README）后运行本脚本。
# 推送会自动触发 .github/workflows/build-ipa.yml 云端编译，无需 token。
set -euo pipefail
cd "$(dirname "$0")/.."

git remote remove origin 2>/dev/null || true
git remote add origin git@github.com:kdlkdl111/SlovnikApp.git
git push -u origin main

echo ""
echo "推送完成，云编译已自动开始。"
echo "查看进度：https://github.com/kdlkdl111/SlovnikApp/actions"
echo "完成后在该次运行的 Artifacts 下载 SlovnikApp-unsigned-<编号>.zip，解压得到 .ipa。"
