#!/bin/bash
#
# 月回顾 AI 短评输出闸实测（B059 · U53，2026-10-19）。只量不改。
# 用法：scripts/ailab/experiments/review-remark-afm3-2026-10-19/run.sh <输出目录> [重复次数=5]
#   产物：<输出目录>/raw.jsonl（每次生成一行）· summary.json · summary.txt；编译产物放 /private/tmp（⛔ 不进仓）。
# ⚠️ 带模型、默认采样：同一格多跑几次结果不同（这正是要量的）。⛔ 别与别的模型活并发。
# ⚠️ 直编生产 finance/Services/ReviewRemark.swift（它只 import Foundation + FoundationModels）。
#
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../../.." && pwd)"
OUT="${1:?需要输出目录}"
REPEATS="${2:-5}"
BUILD="/private/tmp/claude-review-remark-bench"
mkdir -p "$BUILD" "$OUT"
xcrun swiftc -parse-as-library -O -target arm64-apple-macos26.0 \
  "$HERE/Bench.swift" "$REPO/finance/Services/ReviewRemark.swift" -o "$BUILD/bench"
shasum -a 256 "$HERE/Bench.swift" "$REPO/finance/Services/ReviewRemark.swift" > "$OUT/inputs.sha256"
"$BUILD/bench" "$OUT/raw.jsonl" "$REPEATS"
python3 -I "$HERE/summarize.py" "$OUT/raw.jsonl" "$OUT/summary.json" > "$OUT/summary.txt"
cat "$OUT/summary.txt"
