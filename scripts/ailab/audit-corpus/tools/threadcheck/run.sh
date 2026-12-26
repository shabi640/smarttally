#!/bin/bash
# threadcheck —— 多轮语料（P10 格式）代码侧自检。用法：run.sh --file <corpus.json> [--out <jsonl>]
# 与 scripts/ailab/trace/run.sh 同一份生产源文件清单 + scripts/ailab/Sources/Corpus.swift（语料解码器本尊）。
# ⭐ 2026-10-19（B059 · U50）：
#   · 仓库根改成**相对本脚本**推出来（原来写死主仓绝对路径 ⇒ 在任何 worktree 里跑，编的都是主仓那份生产源码，
#     改前改后对拍会静默对着同一份代码 —— 与 ../../run.sh、../../../trace/run.sh 同一种写法）；
#   · 候选全集改读 `scripts/ailab/corpus/capability-route.json` 的 allKeys（`--keys`，P6 / P10 同一份），
#     原来 main.swift 里那份 24 条复刻名单已删。
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../../../.." && pwd)"
BUILD="$HERE/.build"; BIN="$BUILD/threadcheck"
SOURCES=(
  "$REPO/finance/Services/AssistantLexiconL10n.swift"
  "$REPO/finance/Services/AssistantRouter.swift"
  "$REPO/finance/Services/AssistantDeltaSchema.swift"
  "$REPO/finance/Services/LedgerQuerySchema.swift"
  "$REPO/finance/Services/LedgerEditSchema.swift"
  "$REPO/finance/Services/LedgerSentenceSchema.swift"
  "$REPO/finance/Services/AssistantThread.swift"
  "$REPO/finance/Services/AmountFieldText.swift"
  "$REPO/finance/Services/MoneyRounding.swift"
  "$REPO/scripts/ailab/Sources/Corpus.swift"
)
mkdir -p "$BUILD"
NEEDS=0
if [[ ! -x "$BIN" || "${FORCE_REBUILD:-0}" == "1" ]]; then NEEDS=1; else
  for f in "$HERE/main.swift" "${SOURCES[@]}"; do [[ "$f" -nt "$BIN" ]] && NEEDS=1 && break; done
fi
if [[ $NEEDS == 1 ]]; then
  echo "· swiftc 编译中（threadcheck，${#SOURCES[@]} 个源文件）…" >&2
  xcrun swiftc -O -target arm64-apple-macos26.0 "$HERE/main.swift" "${SOURCES[@]}" -o "$BIN"
fi
# ⚠️ `--keys` 写在 "$@" 前面：调用方再给一个 `--keys` 会覆盖它（后出现的赢，同 ../../run.sh 的 `--root`）。
exec "$BIN" --keys "$REPO/scripts/ailab/corpus/capability-route.json" "$@"
