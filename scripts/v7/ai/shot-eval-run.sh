#!/bin/bash
# 截图记账「交给掌柜 AI 读」的评测入口（跑题入口）—— 读一个题目文件夹，在 scripts/v7/sim.env 那一台模拟器的单测宿主里一题一题跑，
# 每题 3 次掌柜 AI + 1 次本机草稿，结果写进输出文件夹（results.jsonl / errors.jsonl / run.json）。入口在 finance/V7/Domain/Engines/ScreenshotRead/ScreenshotEvalDriver.swift
# （只在调试构建里），单测 target 里的开关是 financeTests/V7/ScreenshotRead/ShotEvalDriverTests.swift。
#
# 用法：bash scripts/v7/ai/shot-eval-run.sh <题目文件夹> <输出文件夹>
#   上游（在你自己的终端里 export，再跑本脚本）：
#     ST_SHOT_EVAL_UPSTREAM=sheet    默认：假传输按「答卷」回话，不连网、不花钱（三道自检用）
#       ST_SHOT_EVAL_SHEET=perfect|blank|wrong   必给。perfect = 把期望当回话；blank = 每题金额 none；wrong = 金额取最大候选、商家取第一行、店取名单第一家
#     ST_SHOT_EVAL_UPSTREAM=bridge   文件桥（真模型那一遍用；令牌只在对面那台机器上，见 scripts/v7/ai/shot-bridge.py）
#       ST_SHOT_EVAL_BRIDGE_DIR=<桥目录>   必给，目录要已经在、对面的桥要已经开着（也认 ST_EVAL_BRIDGE_DIR，shot-bridge.py 文件头用的是这个名字）
#       可选：ST_SHOT_EVAL_BRIDGE_TIMEOUT=120（一次请求等回复最多几秒）、ST_SHOT_EVAL_BRIDGE_ALIVE_WAIT=15、ST_SHOT_EVAL_BRIDGE_STALE_AFTER=60
#   ST_SHOT_EVAL_DRY_RUN=1           只打印要交给测试进程的变量（名字=值，值只有路径、档位、提交号）、不跑
#
# ⛔ 没有直连转发服务那一档：经 TEST_RUNNER_ 交给测试进程的环境变量会被 xcodebuild 写进 xcresult，令牌不能走这条路（同 eval-run.sh）。
#    环境里有 ST_RELAY_DEV_BYPASS_TOKEN、或已经有名字像令牌的 TEST_RUNNER_* 变量 ⇒ 本脚本直接停（只报名字、不报值）。
# ⛔ 题目文件夹 / 输出文件夹路径里带 held-out / heldout 的一律拒绝（这一轮不跑留出那份）；输出文件夹里已经有 results.jsonl / errors.jsonl / run.json 就停（不覆盖）。
#
# 结果放哪：1.1-材料/截图识别发Claude/评测/runs/<UTC 时刻>-<名字>/（仓库外，题目和结果永远不进仓库）。
#
# 例子（在 smart-tally-1.1/ 里；E = 评测目录）：
#   E="$(cd .. && pwd)/1.1-材料/截图识别发Claude/评测"; T=$(date -u +%Y%m%dT%H%M%SZ)
#   1) 三道不花钱的自检（dev 题；三趟各占一次模拟器，依次跑）：
#      for s in perfect blank wrong; do
#        ST_SHOT_EVAL_SHEET=$s bash scripts/v7/ai/shot-eval-run.sh "$E/dev" "$E/runs/$T-selfcheck-$s" || break
#      done
#      python3 -I "$E/工具/score.py" "$E/dev" --selfcheck "$E/runs/$T-selfcheck-perfect" "$E/runs/$T-selfcheck-blank" "$E/runs/$T-selfcheck-wrong" --out "$E/runs/$T-selfcheck.md"
#      （只跑一份答卷时：ST_SHOT_EVAL_SHEET=perfect bash scripts/v7/ai/shot-eval-run.sh "$E/dev" "$E/runs/$T-selfcheck-perfect"）
#   2) 真模型那一遍（要先让所有者在他自己的终端里开着 shot-bridge.py；这一轮不跑；开跑前先跟他说）：
#      ST_SHOT_EVAL_UPSTREAM=bridge ST_SHOT_EVAL_BRIDGE_DIR=<桥目录> bash scripts/v7/ai/shot-eval-run.sh "$E/dev" "$E/runs/$T-dev-haiku"
#   判一趟：python3 -I "$E/工具/score.py" "$E/dev" "$E/runs/$T-dev-haiku" --out "$E/runs/$T-dev-haiku/报告.md"
#   （score.py 只读题目和结果；用 python3 -I，免得读到当前目录里别的 .py。）
#
# 退出码：测试进程的退出码（入口没跑通 / errors.jsonl 非空 ⇒ 测试红 ⇒ 非 0）；用法错、令牌守护、路径拒绝 ⇒ 2。排队、构建、xcresult 都照 scripts/v7/test.sh。
set -u
ORIG_PWD="$PWD"
cd "$(dirname "$0")/../../.." || exit 2
if [ $# -ne 2 ]; then echo "用法：bash scripts/v7/ai/shot-eval-run.sh <题目文件夹> <输出文件夹>"; exit 2; fi
# 两个路径先按「你敲命令时所在的目录」转成绝对的（上面已经 cd 到仓库根了，相对路径不先转就会按仓库根算）
case "$1" in /*) Q_ARG="$1" ;; *) Q_ARG="$ORIG_PWD/$1" ;; esac
case "$2" in /*) O_ARG="$2" ;; *) O_ARG="$ORIG_PWD/$2" ;; esac

# ---- 令牌守护（先于一切；只报变量名）----
if [ -n "${ST_RELAY_DEV_BYPASS_TOKEN:-}" ]; then
  echo "shot-eval-run: 环境里有 ST_RELAY_DEV_BYPASS_TOKEN —— 跑题入口不需要任何令牌，经 TEST_RUNNER_ 传给测试进程的变量会被 xcodebuild 写进 xcresult。"
  echo "shot-eval-run: 先在这个终端里 unset ST_RELAY_DEV_BYPASS_TOKEN 再跑；要接真上游用文件桥（ST_SHOT_EVAL_UPSTREAM=bridge），令牌只放在对面那台机器上。"
  exit 2
fi
leaky=$(env | sed -n 's/^\(TEST_RUNNER_[A-Za-z0-9_]*\)=.*/\1/p' | grep -Ei 'TOKEN|SECRET|API_?KEY|BEARER|PASSWORD|AUTH' || true)
if [ -n "$leaky" ]; then
  echo "shot-eval-run: 终端里已经有名字像令牌的 TEST_RUNNER_ 变量（会被转给测试进程、写进 xcresult）：$(echo $leaky | tr '\n' ' ')"
  echo "shot-eval-run: 先 unset 它们再跑。"
  exit 2
fi

UPSTREAM="${ST_SHOT_EVAL_UPSTREAM:-sheet}"
SHEET="${ST_SHOT_EVAL_SHEET:-}"
case "$UPSTREAM" in
  sheet)
    case "$SHEET" in
      perfect|blank|wrong) ;;
      "") echo "shot-eval-run: sheet 档要给答卷：ST_SHOT_EVAL_SHEET=perfect|blank|wrong"; exit 2 ;;
      *) echo "shot-eval-run: ST_SHOT_EVAL_SHEET 不认识：${SHEET}（perfect | blank | wrong）"; exit 2 ;;
    esac ;;
  bridge) ;;
  relay|direct)
    echo "shot-eval-run: ST_SHOT_EVAL_UPSTREAM=${UPSTREAM} 没有 —— 令牌经 TEST_RUNNER_ 环境变量交给测试进程会被写进 xcresult。"
    echo "shot-eval-run: 要接真上游用文件桥：ST_SHOT_EVAL_UPSTREAM=bridge ST_SHOT_EVAL_BRIDGE_DIR=<桥目录>（令牌只在对面那台机器上）。"
    exit 2 ;;
  *) echo "shot-eval-run: ST_SHOT_EVAL_UPSTREAM 不认识：${UPSTREAM}（sheet | bridge）"; exit 2 ;;
esac

# ---- 路径：先拒留出那份，再转成绝对路径 ----
is_held_out() { printf '%s' "$1" | grep -Eiq 'held[-_ ]?out'; }
abs_any() {   # 目录（可以还不存在，但上一级要在）→ 绝对路径（解开符号链接）
  if [ -d "$1" ]; then (cd "$1" && pwd -P); return; fi
  local parent; parent=$(dirname "$1")
  if [ -d "$parent" ]; then printf '%s/%s\n' "$(cd "$parent" && pwd -P)" "$(basename "$1")"; return; fi
  return 1
}
refuse_held_out() {   # $1 = 路径的名字（给报错用），$2 = 路径
  if is_held_out "$2"; then
    echo "shot-eval-run: ${1}路径里带 held-out / heldout：这一轮不跑留出那份，拒绝。（$2）"
    exit 2
  fi
}
refuse_held_out "题目文件夹" "$Q_ARG"
refuse_held_out "输出文件夹" "$O_ARG"
if [ ! -d "$Q_ARG" ]; then echo "shot-eval-run: 题目文件夹不存在：$Q_ARG"; exit 2; fi
QUESTIONS=$(abs_any "$Q_ARG")
refuse_held_out "题目文件夹（解开符号链接之后）" "$QUESTIONS"
if ! ls "$QUESTIONS"/*.jsonl >/dev/null 2>&1; then echo "shot-eval-run: 题目文件夹里没有 *.jsonl：$QUESTIONS"; exit 2; fi
if [ "${ST_SHOT_EVAL_DRY_RUN:-}" = "1" ]; then
  OUT=$(abs_any "$O_ARG") || OUT="$O_ARG"
else
  mkdir -p "$O_ARG" || { echo "shot-eval-run: 建不了输出文件夹：$O_ARG"; exit 2; }
  OUT=$(abs_any "$O_ARG") || { echo "shot-eval-run: 输出文件夹不可用：$O_ARG"; exit 2; }
fi
refuse_held_out "输出文件夹（解开符号链接之后）" "$OUT"
for f in results.jsonl errors.jsonl run.json; do
  if [ -e "$OUT/$f" ]; then
    echo "shot-eval-run: 输出文件夹里已经有 $f：不覆盖。换一个新文件夹（比如 .../runs/\$(date -u +%Y%m%dT%H%M%SZ)-<名字>）。（$OUT）"
    exit 2
  fi
done

# ---- 交给测试进程的变量（xcodebuild 把 TEST_RUNNER_ 前缀去掉转给它；⛔ 这里只放路径、档位、提交号，不放任何令牌）----
export TEST_RUNNER_ST_SHOT_EVAL_DIR="$QUESTIONS"
export TEST_RUNNER_ST_SHOT_EVAL_OUT="$OUT"
export TEST_RUNNER_ST_SHOT_EVAL_UPSTREAM="$UPSTREAM"
commit=$(git rev-parse --short=12 HEAD 2>/dev/null || echo unknown)
if [ -n "$(git status --porcelain -- finance financeTests 2>/dev/null)" ]; then commit="$commit-dirty"; fi
export TEST_RUNNER_ST_SHOT_EVAL_APP_COMMIT="$commit"
if [ "$UPSTREAM" = "sheet" ]; then
  export TEST_RUNNER_ST_SHOT_EVAL_SHEET="$SHEET"
else
  BRIDGE_DIR="${ST_SHOT_EVAL_BRIDGE_DIR:-${ST_EVAL_BRIDGE_DIR:-}}"
  if [ -z "$BRIDGE_DIR" ] || [ ! -d "$BRIDGE_DIR" ]; then
    echo "shot-eval-run: ST_SHOT_EVAL_UPSTREAM=bridge 要先 export ST_SHOT_EVAL_BRIDGE_DIR=<桥目录>（目录要已经在，对面的 shot-bridge.py 要已经开着）"; exit 2
  fi
  export TEST_RUNNER_ST_SHOT_EVAL_BRIDGE_DIR="$(cd "$BRIDGE_DIR" && pwd -P)"
  BRIDGE_TIMEOUT="${ST_SHOT_EVAL_BRIDGE_TIMEOUT:-${ST_EVAL_BRIDGE_TIMEOUT:-}}"
  BRIDGE_ALIVE_WAIT="${ST_SHOT_EVAL_BRIDGE_ALIVE_WAIT:-${ST_EVAL_BRIDGE_ALIVE_WAIT:-}}"
  BRIDGE_STALE_AFTER="${ST_SHOT_EVAL_BRIDGE_STALE_AFTER:-${ST_EVAL_BRIDGE_STALE_AFTER:-}}"
  if [ -n "$BRIDGE_TIMEOUT" ]; then export TEST_RUNNER_ST_SHOT_EVAL_BRIDGE_TIMEOUT="$BRIDGE_TIMEOUT"; fi
  if [ -n "$BRIDGE_ALIVE_WAIT" ]; then export TEST_RUNNER_ST_SHOT_EVAL_BRIDGE_ALIVE_WAIT="$BRIDGE_ALIVE_WAIT"; fi
  if [ -n "$BRIDGE_STALE_AFTER" ]; then export TEST_RUNNER_ST_SHOT_EVAL_BRIDGE_STALE_AFTER="$BRIDGE_STALE_AFTER"; fi
fi

if [ "${ST_SHOT_EVAL_DRY_RUN:-}" = "1" ]; then
  echo "shot-eval-run: dry run —— 会交给测试进程的变量（去掉 TEST_RUNNER_ 前缀之后的名字=值）："
  env | grep '^TEST_RUNNER_' | sed 's/^TEST_RUNNER_//' | sort
  exit 0
fi

echo "shot-eval-run: questions=$QUESTIONS out=$OUT upstream=$UPSTREAM${SHEET:+ sheet=$SHEET} app=$commit"
bash scripts/v7/test.sh financeTests/ShotEvalDriverTests
code=$?

if [ -f "$OUT/results.jsonl" ]; then
  python3 -I - "$OUT" <<'PY'
import collections, json, os, sys
out = sys.argv[1]
status = collections.Counter()
rows = 0
for line in open(os.path.join(out, "results.jsonl"), encoding="utf-8"):
    line = line.strip()
    if not line:
        continue
    try:
        d = json.loads(line)
    except ValueError:
        status["（读不懂的行）"] += 1
        continue
    rows += 1
    key = str(d.get("status"))
    if d.get("reason"):
        key += "/" + str(d.get("reason"))
    status[key] += 1
errors = 0
reasons = collections.Counter()
epath = os.path.join(out, "errors.jsonl")
if os.path.isfile(epath):
    for line in open(epath, encoding="utf-8"):
        line = line.strip()
        if not line:
            continue
        errors += 1
        try:
            reasons[str(json.loads(line).get("reason") or json.loads(line).get("error"))] += 1
        except ValueError:
            reasons["（读不懂的行）"] += 1
print("shot-eval-run: results.jsonl %d 行：%s" % (rows, "；".join("%s %d" % kv for kv in sorted(status.items())) or "（空）"))
print("shot-eval-run: errors.jsonl %d 条%s" % (errors, ("：" + "；".join("%s %d" % kv for kv in sorted(reasons.items()))) if errors else "（没有，或没有这个文件）"))
rpath = os.path.join(out, "run.json")
if os.path.isfile(rpath):
    try:
        info = json.load(open(rpath, encoding="utf-8"))
    except ValueError:
        info = {}
    for key, label in (("perfect_amount_not_listed", "满分答卷里期望金额不在候选里的题"),
                       ("reject_gate_hits", "会被生产的拒绝闸门拦下的题"),
                       ("sent_differs_from_local", "掌柜 AI 那几次发出去的和本机那次「本来会发」的不一样的题"),
                       ("aborted", "中途停了")):
        v = info.get(key)
        if v:
            print("shot-eval-run: run.json · %s：%s" % (label, ("%d 道 %s" % (len(v), v[:10])) if isinstance(v, list) else v))
    print("shot-eval-run: run.json · 开始 %s，结束 %s" % (info.get("started_at"), info.get("finished_at")))
PY
else
  echo "shot-eval-run: 输出文件夹里没有 results.jsonl（入口没跑到写结果那一步；看上面测试的输出）：$OUT"
fi
echo "shot-eval-run: 判分：python3 -I <评测>/工具/score.py $QUESTIONS $OUT --out $OUT/报告.md"
exit $code
