#!/bin/bash
#
# ailab/trace —— 任意句子 → 生产 AI 链路全程 trace（Mac 命令行，2026-09-05 新增）
#
# 与 ../run.sh 同一配方：swiftc 直编生产源码本身（零复刻）。本工具不包含
# 依赖账本类型的 EntryRef / EntryEditSchema；单笔判据由 financeTests 回放。
# 它不判红、不录 golden；它只回答一个问题：**这句话在 App 里会走到哪、落成什么**。
#
# 用法：
#   scripts/ailab/trace/run.sh --text "我和李明洲在帝豪饭店吃了100，aa"
#   scripts/ailab/trace/run.sh --file corpus.json --out trace.jsonl
#   scripts/ailab/trace/run.sh --file lines.txt  --out trace.jsonl     # 每行一句
#   选项：--home GBP（主币种，默认 GBP）  --today 2026-09-05  --no-model（只跑代码侧判据）  --no-tags（contentTagging 弃权）
#         --keys <json>（默认候选全集从哪读；本脚本默认传 scripts/ailab/corpus/capability-route.json，2026-10-19 起）
#   语料里每一句可以自带 "today"（压过文件级 today / --today；只进查 / 改 / 配那几跳的 prompt，2026-10-19 起）。
#
# 不带 --no-model 时需要 Apple Intelligence 就绪；--no-model 只跑代码侧判据。
# 单笔回放范围见本目录 README.md。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$ROOT/../../.." && pwd)"
BUILD="$ROOT/.build"
BIN="$BUILD/trace"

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
  "$REPO/finance/Services/CurrencyMarks.swift"
  # ⚠️ 波 4 的单笔层（EntryRef / EntryEditSchema）**编不进来**：EntryRef.swift 虽只 import
  #    Foundation，却引用 Transaction / LedgerRowMatcher / MonthPeriod / LedgerPeriodResolver
  #    （全在 SwiftData 那棵树上）。⛔ 不写 shim（那就是复刻判据）。单笔那一跳的语料
  #    由 financeTests/SingleEntryCorpusReplayTests 直接读取 edit.zh/en.json 的
  #    expect.single 验证；不把批量 trace 的 PASS 算成单笔 PASS（见 README.md）。
)

for src in "${PRODUCTION_SOURCES[@]}"; do
  [[ -f "$src" ]] || { echo "✗ 找不到生产源码：$src"; exit 2; }
done

mkdir -p "$BUILD"
NEEDS_BUILD=0
if [[ ! -x "$BIN" || "${FORCE_REBUILD:-0}" == "1" ]]; then
  NEEDS_BUILD=1
else
  while IFS= read -r f; do
    [[ "$f" -nt "$BIN" ]] && NEEDS_BUILD=1 && break
  done < <(find "$ROOT/Sources" -name '*.swift'; printf '%s\n' "${PRODUCTION_SOURCES[@]}")
fi

if [[ $NEEDS_BUILD == 1 ]]; then
  echo "· swiftc 编译中（trace，含 ${#PRODUCTION_SOURCES[@]} 个生产源文件）…" >&2
  xcrun swiftc -O -target arm64-apple-macos26.0 \
    "$ROOT"/Sources/*.swift "${PRODUCTION_SOURCES[@]}" -o "$BIN"
fi

# ⭐ 2026-10-19（B059 · U50）：默认候选全集读能力路由语料的 allKeys（P6 / P10 / threadcheck 同一份，
#   碑在 Sources/main.swift 的 `loadDefaultAllKeys`）。写在 "$@" 前面：调用方再给 `--keys` 会覆盖它。
exec "$BIN" --keys "$REPO/scripts/ailab/corpus/capability-route.json" "$@"
