#!/bin/bash
#
# ailab —— PayLog 端侧 AI 评测台（Mac 命令行）
#
# swiftc 直编，无 SwiftPM、无 Xcode 工程（照 OPTIMIZATION.md §0.12 amountlab 的配方）。
# 产物落 scripts/ailab/.build/，已进 .gitignore。
#
# ⭐⭐ **它编译的是生产源码本身，不是复刻品**（2026-08-17 轮 R-C 换源）：
#   finance/Services/AssistantRouter.swift        —— 五动词路由的三张表 + 三票合成 + 两跳
#   finance/Services/AssistantDeltaSchema.swift   —— delta 的字段清单、schema、prompt、解码
#   finance/Services/LedgerQuerySchema.swift      —— 查询参数的两张封闭词表、先验、拒绝边界（R-D）
#   finance/Services/LedgerEditSchema.swift       —— 批量操作参数的封闭词表、闸门、安全咽喉（R-E）
#   finance/Services/AssistantThread.swift        —— 有界多轮的状态机（R-O）
# 这几个文件刻意零 App 依赖（只 Foundation + FoundationModels），所以能被单独编译。
# ⛔ **刻意不 cp 进 Sources/**：仓里留一份副本 = 副本与生产代码的漂移不会有任何东西红，
#    而那正是 R-A 那份「复刻品」要还的债。直接编真身，漂移在结构上不可能发生。
#
# 用法：
#   scripts/ailab/run.sh                      跑全部探针，只打报告
#   scripts/ailab/run.sh --check              与 golden 逐字节比对，不一致 exit 1
#   scripts/ailab/run.sh --update-golden      重录 golden
#   scripts/ailab/run.sh --only P4 --check    只跑一个探针
#   FORCE_REBUILD=1 scripts/ailab/run.sh …    强制重编
#
# ⚠️ 只在 **Apple Intelligence 就绪的 Mac** 上有意义。模型跑不起来时它 exit 3 并说清原因，
#    ⛔ 不会「跳过所以全绿」。
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$ROOT/../.." && pwd)"
# Explicit backend dispatch; no automatic Mac-to-simulator fallback.
AILAB_BACKEND=macos
AILAB_FORWARDED=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --backend)
      if [[ $# -lt 2 ]]; then echo "缺 --backend 值" >&2; exit 2; fi
      AILAB_BACKEND="$2"; shift 2 ;;
    *) AILAB_FORWARDED+=("$1"); shift ;;
  esac
done
set -- ${AILAB_FORWARDED[@]+"${AILAB_FORWARDED[@]}"}
case "$AILAB_BACKEND" in
  macos) ;;
  ios-simulator)
    exec "${AILAB_PYTHON:-python3}" "$ROOT/sim-golden/backend.py" run -- "$@" ;;
  *) echo "未知 ailab backend: $AILAB_BACKEND" >&2; exit 2 ;;
esac

BUILD="$ROOT/.build"
BIN="$BUILD/ailab"

# ⭐ 源级引入的生产文件。加一个就在这里加一行 —— ⚠️ 它必须是**零 App 依赖**的
#    （import 只有 Foundation / FoundationModels），否则会把整棵 SwiftData 依赖树拖进来。
PRODUCTION_SOURCES=(
  # ⭐ 五张判据词表族的 fr/de/es/pt 半边（R-Q）。它零 App 依赖（只 Foundation），
  #   而上面每一张表都从它取词 —— ⛔ 漏了它下面全部 `cannot find in scope`。
  "$REPO/finance/Services/AssistantLexiconL10n.swift"
  "$REPO/finance/Services/AssistantRouter.swift"
  "$REPO/finance/Services/AssistantDeltaSchema.swift"
  "$REPO/finance/Services/LedgerQuerySchema.swift"
  "$REPO/finance/Services/LedgerEditSchema.swift"
  "$REPO/finance/Services/LedgerSentenceSchema.swift"
  # ⭐ 有界多轮的状态机（R-O）。它只 import Foundation —— 全部判据都是纯函数，
  #   P10 直接驱动它跑多轮语料。⛔ 别在评测台里另写一份「这一句是不是跟进」。
  "$REPO/finance/Services/AssistantThread.swift"
  # ⭐ 下面两个不是 schema，是 `LedgerSentenceRules` 真正用来读金额的那份口径
  #   （`AmountFieldText.parse` = 全 App 唯一一份「输入框里那串字怎么读回一个数」，
  #    它又要 `MoneyRounding.minorUnits` 定小数位）。两者本来就是纯 Foundation。
  #   ⛔ 别在评测台里另写一个金额解析器 —— 那就是「两份判据各自漂移」的第一步。
  "$REPO/finance/Services/AmountFieldText.swift"
  "$REPO/finance/Services/MoneyRounding.swift"
  "$REPO/finance/Services/CurrencyMarks.swift"
)

for src in "${PRODUCTION_SOURCES[@]}"; do
  if [[ ! -f "$src" ]]; then
    echo "✗ 找不到生产源码：$src"
    echo "  评测台是**直接编译生产文件**的（见本文件头）。文件改名/搬家了就把上面那张表改掉。"
    exit 2
  fi
done

mkdir -p "$BUILD"

# 增量：任一源码（含生产源码）比产物新就重编（源码少，全量编译只要几秒）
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
  # -target 显式钉住 macOS 26：FoundationModels 的 @available 是 macOS 26.0，
  #  不钉住的话在别的机器上会因为默认 deployment target 偏低而整片报 availability 错。
  xcrun swiftc -O -target arm64-apple-macos26.0 \
    "$ROOT"/Sources/*.swift "${PRODUCTION_SOURCES[@]}" -o "$BIN"
fi

exec "$BIN" --root "$ROOT" "$@"
