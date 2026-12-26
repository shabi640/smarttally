#!/bin/bash
# v7 构建检查：在自己的 worktree 根目录下跑，不开模拟器，每个 worktree 自己一份 DerivedData。
# 用法：bash scripts/v7/build-check.sh            # 主 App（scheme finance，Debug）
#       bash scripts/v7/build-check.sh widget     # 小组件（scheme PayLogWidgetExtension）
# exit code 就是 xcodebuild 的 exit code；别在后面接 | tail。
set -u
cd "$(dirname "$0")/../.." || exit 2
SCHEME=finance
if [ "${1:-}" = "widget" ]; then SCHEME=PayLogWidgetExtension; fi
DD="$HOME/Library/Developer/Xcode/DerivedData/v7-$(basename "$PWD")"
echo "build-check: scheme=$SCHEME worktree=$(basename "$PWD") derivedData=$DD"
# -jobs 3：这台 Mac 只有 8 核 24 GB，同时有四五个 worktree 在编，每人限 3 个并行任务才不互相饿死
xcodebuild -project finance.xcodeproj -scheme "$SCHEME" -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" \
  -jobs "${V7_JOBS:-3}" CODE_SIGNING_ALLOWED=NO -quiet build
code=$?
echo "build-check: scheme=$SCHEME exit=$code"
exit $code
