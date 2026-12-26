#!/bin/bash
#
# 「一句话记两笔」可行性探针 —— swiftc 直编（照 scripts/ailab/run.sh 的源级引入姿势）
#
# ⛔ 只读仓库：下面这张表指向的是**生产源码本身**，探针一个字都不改它们，
#    也刻意不 cp 进 Sources/（仓里留副本 = 副本与生产代码的漂移不会有任何东西红）。
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$ROOT/../../../.." && pwd)"   # 脚本在 scripts/ailab/experiments/multi-entry/，往上 4 层 = 仓库根
BUILD="$ROOT/.build"
BIN="$BUILD/probe"

PRODUCTION_SOURCES=(
  "$REPO/finance/Services/AssistantLexiconL10n.swift"
  "$REPO/finance/Services/AssistantRouter.swift"
  "$REPO/finance/Services/AssistantDeltaSchema.swift"
  "$REPO/finance/Services/LedgerQuerySchema.swift"
  "$REPO/finance/Services/LedgerEditSchema.swift"
  "$REPO/finance/Services/LedgerSentenceSchema.swift"
  "$REPO/finance/Services/AssistantThread.swift"
  "$REPO/finance/Services/AmountFieldText.swift"
  "$REPO/finance/Services/MoneyRounding.swift"
)

for src in "${PRODUCTION_SOURCES[@]}"; do
  if [[ ! -f "$src" ]]; then echo "✗ 找不到生产源码：$src"; exit 2; fi
done

mkdir -p "$BUILD" "$ROOT/results"

NEEDS_BUILD=0
if [[ ! -x "$BIN" || "${FORCE_REBUILD:-0}" == "1" ]]; then
  NEEDS_BUILD=1
else
  while IFS= read -r f; do
    [[ "$f" -nt "$BIN" ]] && NEEDS_BUILD=1 && break
  done < <(find "$ROOT/Sources" -name '*.swift'; printf '%s\n' "${PRODUCTION_SOURCES[@]}")
fi

if [[ $NEEDS_BUILD == 1 ]]; then
  echo "· swiftc 编译中（含 ${#PRODUCTION_SOURCES[@]} 个生产源文件）…"
  xcrun swiftc -O -target arm64-apple-macos26.0 \
    "$ROOT"/Sources/*.swift "${PRODUCTION_SOURCES[@]}" -o "$BIN"
fi

exec "$BIN" --root "$ROOT" "$@"
