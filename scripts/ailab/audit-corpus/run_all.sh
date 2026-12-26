#!/bin/bash
# 集中串行实跑全部审计语料：run_all.sh <仓库根> <输出目录> [文件名过滤]
# 语料与本脚本同目录（2026-09-06 从 scratchpad 搬进仓：scratchpad 被清空过）。
# 端侧模型串行化，⛔ 别并发多份；每个语料文件一份 JSONL；modelError 句事后用 --text 补跑。
set -uo pipefail
TREE="$1"; OUT="$2"; FILTER="${3:-}"
AUDIT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mkdir -p "$OUT"
for f in "$AUDIT"/*.json; do
  b=$(basename "$f" .json)
  # ⚠️ 多轮那一份是 P10 的 ThreadCorpus 格式（一条 case 是一段 turns[]、没有顶层 text）——
  #    `trace/run.sh --file` 对它解出 0 句，而 `len(cases)=88 > 0 行` 会让它**每轮都重跑**。
  #    跑法见 README「三十秒上手」那段（盖到 scripts/ailab/corpus/ 上走 `run.sh --only P10`）。
  case "$b" in gen_*|thread-*) continue;; esac
  [[ -n "$FILTER" && "$b" != *$FILTER* ]] && continue
  if [[ -s "$OUT/$b.jsonl" ]]; then
    have=$(wc -l < "$OUT/$b.jsonl"); want=$(python3 -c "import json;print(len(json.load(open('$f')).get('cases',[])))")
    [[ "$have" -ge "$want" ]] && { echo "skip $b ($have/$want)"; continue; }
  fi
  echo "=== $b $(date +%H:%M:%S) ==="
  "$TREE/scripts/ailab/trace/run.sh" --file "$f" --out "$OUT/$b.jsonl" > "$OUT/$b.stdout" 2> "$OUT/$b.stderr"
  echo "exit=$? lines=$(wc -l < "$OUT/$b.jsonl")"
done
echo "ALL DONE $(date +%H:%M:%S)"
