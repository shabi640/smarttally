#!/bin/bash
# 总控用：给一个 subagent 开稀疏 worktree（没有 docs/validation 那 3 GB）。
# 用法：bash scripts/v7/new-worktree.sh <编号> [基准提交]   → 打印 worktree 路径
# 结果：jizhangapp/v7-<编号>/，分支 v7/<编号>
set -eu
ID=$1
BASE=${2:-HEAD}
ROOT=$(dirname "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")   # 公共 .git 在主工作副本里（…/jizhangapp/finance/.git），往上两层 = …/jizhangapp
WT="$ROOT/v7-$ID"
if [ -e "$WT" ]; then echo "已存在：$WT" >&2; exit 1; fi
git worktree add --no-checkout "$WT" -b "v7/$ID" "$BASE" >/dev/null
git -C "$WT" sparse-checkout init --cone >/dev/null
git -C "$WT" sparse-checkout set finance financeTests financeUITests PayLogWidget finance.xcodeproj scripts design docs/v7 >/dev/null
git -C "$WT" checkout -q
echo "$WT"
