#!/bin/bash
#
# round3「提示工程对照」—— swiftc 直编（照 run.sh 的源级引入姿势）
#
# ⛔ 只读仓库：下面这张表指向的是**生产源码本身**（含 R-V 的两条修复），
#    探针一个字都不改它们，也不 cp 进 Sources3/。
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$ROOT/../../../.." && pwd)"   # 脚本在 scripts/ailab/experiments/multi-entry/，往上 4 层 = 仓库根
BUILD="$ROOT/.build3"
BIN="$BUILD/probe3"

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

# ⭐ 开跑前四条机检（冻结语料 / 判分器切片 / 下游逐字 / few-shot 防污染）
python3 "$ROOT/build-arms3.py"
python3 "$ROOT/verify-round3.py"

# ⭐ round2 那三个**冻结**文件原地引用，⛔ 不往 Sources3/ 里拷副本
#    （仓里留副本 = 副本与冻结源码的漂移不会有任何东西红，同 run.sh 那条碑）。
#    ⚠️ Sources/Main.swift 刻意不进来 —— 它带 @main，判分器那一半已由
#    Sources3/Judge.swift（它的行号切片）提供。
FROZEN_SOURCES=(
  "$ROOT/Sources/Arms.swift"
  "$ROOT/Sources/Corpus.swift"
  "$ROOT/Sources/Splitter.swift"
)

NEEDS_BUILD=0
if [[ ! -x "$BIN" || "${FORCE_REBUILD:-0}" == "1" ]]; then
  NEEDS_BUILD=1
else
  while IFS= read -r f; do
    [[ "$f" -nt "$BIN" ]] && NEEDS_BUILD=1 && break
  done < <(find "$ROOT/Sources3" -name '*.swift'; printf '%s\n' "${FROZEN_SOURCES[@]}" "${PRODUCTION_SOURCES[@]}")
fi

if [[ $NEEDS_BUILD == 1 ]]; then
  echo "· swiftc 编译中（含 ${#PRODUCTION_SOURCES[@]} 个生产源文件 + ${#FROZEN_SOURCES[@]} 个 round2 冻结文件）…"
  xcrun swiftc -O -target arm64-apple-macos26.0 \
    "$ROOT"/Sources3/*.swift "${FROZEN_SOURCES[@]}" "${PRODUCTION_SOURCES[@]}" -o "$BIN"
fi

exec "$BIN" --root "$ROOT" "$@"
