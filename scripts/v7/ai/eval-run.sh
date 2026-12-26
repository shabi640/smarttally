#!/bin/bash
# v7 AI 第四轮 W9 / W9b：评测驱动（审查清单 F1；对方 WIN-019）—— 读任务文件，在 scripts/v7/sim.env 那一台模拟器的单测宿主里一题一题跑，结果写 JSONL。
# 用法：bash scripts/v7/ai/eval-run.sh <tasks.jsonl> <out.jsonl>
#   上游（在你自己的终端里 export，再跑本脚本）：
#     ST_EVAL_UPSTREAM=script   默认：每题自带的 upstream_script（不连网）
#     ST_EVAL_UPSTREAM=refuse   只过闸：每次模型调用立刻回「连不上」，看 route.decision / reason / path（对方请求一）
#     ST_EVAL_UPSTREAM=bridge   文件桥：ST_EVAL_BRIDGE_DIR=<共享目录>（可选 ST_EVAL_BRIDGE_TIMEOUT=120、ST_EVAL_BRIDGE_ALIVE_WAIT=15、ST_EVAL_BRIDGE_STALE_AFTER=60）
#   ST_EVAL_SHARED_WORLD=1      不带种子、不带变体的题共用一个世界、每题只换会话（只对不写库的题安全，见 W9-NOTES）
#   ST_EVAL_DRY_RUN=1           只打印要交给测试进程的 TEST_RUNNER_* 变量、不跑（scripts/v7/ai/eval-tasks/check-no-token.sh 用它自检）
# ⛔ 没有直连转发服务那一档了（第一批的 relay）：经 TEST_RUNNER_ 交给测试进程的环境变量会被 xcodebuild 写进 xcresult（总控 11-13 核实），
#    令牌不能走这条路。环境里有 ST_RELAY_DEV_BYPASS_TOKEN、或已经有名字像令牌的 TEST_RUNNER_* 变量 ⇒ 本脚本直接停（只报名字、不报值）。
# 结果文件是追加写：第一行（每跑一次一行）是运行信息 {"run": …}；里面已有的 id 跳过（续跑）；文件桥超时的题在 <out>.unfinished.jsonl。
# 任务与结果的形状：docs/v7/ai/W9-NOTES.md。排队、构建、xcresult 都照 scripts/v7/test.sh（本脚本只是给它加环境变量）。
set -u
cd "$(dirname "$0")/../../.." || exit 2
if [ $# -ne 2 ]; then echo "用法：bash scripts/v7/ai/eval-run.sh <tasks.jsonl> <out.jsonl>"; exit 2; fi

# ---- 令牌守护（先于一切；只报变量名）----
if [ -n "${ST_RELAY_DEV_BYPASS_TOKEN:-}" ]; then
  echo "eval-run: 环境里有 ST_RELAY_DEV_BYPASS_TOKEN —— 评测驱动不需要任何令牌，经 TEST_RUNNER_ 传给测试进程的变量会被 xcodebuild 写进 xcresult。"
  echo "eval-run: 先在这个终端里 unset ST_RELAY_DEV_BYPASS_TOKEN 再跑；要接真上游用文件桥（ST_EVAL_UPSTREAM=bridge），令牌只放在对面那台机器上。"
  exit 2
fi
leaky=$(env | sed -n 's/^\(TEST_RUNNER_[A-Za-z0-9_]*\)=.*/\1/p' | grep -Ei 'TOKEN|SECRET|API_?KEY|BEARER|PASSWORD|AUTH' || true)
if [ -n "$leaky" ]; then
  echo "eval-run: 终端里已经有名字像令牌的 TEST_RUNNER_ 变量（会被转给测试进程、写进 xcresult）：$(echo $leaky | tr '\n' ' ')"
  echo "eval-run: 先 unset 它们再跑。"
  exit 2
fi
UPSTREAM="${ST_EVAL_UPSTREAM:-script}"
case "$UPSTREAM" in
  script|refuse|bridge) ;;
  relay)
    echo "eval-run: ST_EVAL_UPSTREAM=relay 已去掉 —— 令牌经 TEST_RUNNER_ 环境变量交给测试进程会被写进 xcresult。"
    echo "eval-run: 要接真上游用文件桥：ST_EVAL_UPSTREAM=bridge ST_EVAL_BRIDGE_DIR=<共享目录>（令牌只在对面那台机器上）。"
    exit 2 ;;
  *) echo "eval-run: ST_EVAL_UPSTREAM 不认识：${UPSTREAM}（script | refuse | bridge）"; exit 2 ;;
esac

abs() { (cd "$(dirname "$1")" 2>/dev/null && printf '%s/%s\n' "$(pwd)" "$(basename "$1")"); }
TASKS=$(abs "$1"); OUT=$(abs "$2")
if [ -z "$TASKS" ] || [ ! -f "$TASKS" ]; then echo "eval-run: 任务文件不存在：$1"; exit 2; fi
if [ -z "$OUT" ]; then echo "eval-run: 结果文件所在的目录不存在：$2"; exit 2; fi

# ---- 交给测试进程的变量（xcodebuild 把 TEST_RUNNER_ 前缀去掉转给它；⛔ 这里只放路径、开关、提交号，不放任何令牌）----
export TEST_RUNNER_ST_EVAL_TASKS="$TASKS"
export TEST_RUNNER_ST_EVAL_OUT="$OUT"
export TEST_RUNNER_ST_EVAL_UPSTREAM="$UPSTREAM"
commit=$(git rev-parse --short=12 HEAD 2>/dev/null || echo unknown)
if [ -n "$(git status --porcelain -- finance 2>/dev/null)" ]; then commit="$commit-dirty"; fi
export TEST_RUNNER_ST_EVAL_APP_COMMIT="$commit"
fixture=$(git log -1 --format=%h -- finance/V7/Fixture 2>/dev/null); fixture=${fixture:-unknown}
if [ -n "$(git status --porcelain -- finance/V7/Fixture 2>/dev/null)" ]; then fixture="$fixture-dirty"; fi
export TEST_RUNNER_ST_EVAL_FIXTURE_VERSION="$fixture"
if [ "$UPSTREAM" = "bridge" ]; then
  if [ -z "${ST_EVAL_BRIDGE_DIR:-}" ] || [ ! -d "${ST_EVAL_BRIDGE_DIR:-}" ]; then
    echo "eval-run: ST_EVAL_UPSTREAM=bridge 要先 export ST_EVAL_BRIDGE_DIR=<共享目录>（目录要已经在）"; exit 2
  fi
  export TEST_RUNNER_ST_EVAL_BRIDGE_DIR="$(cd "$ST_EVAL_BRIDGE_DIR" && pwd)"
  if [ -n "${ST_EVAL_BRIDGE_TIMEOUT:-}" ]; then export TEST_RUNNER_ST_EVAL_BRIDGE_TIMEOUT="$ST_EVAL_BRIDGE_TIMEOUT"; fi
  if [ -n "${ST_EVAL_BRIDGE_ALIVE_WAIT:-}" ]; then export TEST_RUNNER_ST_EVAL_BRIDGE_ALIVE_WAIT="$ST_EVAL_BRIDGE_ALIVE_WAIT"; fi
  if [ -n "${ST_EVAL_BRIDGE_STALE_AFTER:-}" ]; then export TEST_RUNNER_ST_EVAL_BRIDGE_STALE_AFTER="$ST_EVAL_BRIDGE_STALE_AFTER"; fi
fi
if [ "${ST_EVAL_SHARED_WORLD:-}" = "1" ]; then export TEST_RUNNER_ST_EVAL_SHARED_WORLD=1; fi

if [ "${ST_EVAL_DRY_RUN:-}" = "1" ]; then
  echo "eval-run: dry run —— 会交给测试进程的变量（去掉 TEST_RUNNER_ 前缀之后的名字=值）："
  env | grep '^TEST_RUNNER_' | sed 's/^TEST_RUNNER_//' | sort
  exit 0
fi

echo "eval-run: tasks=$TASKS out=$OUT upstream=$UPSTREAM app=$commit fixture=$fixture${ST_EVAL_SHARED_WORLD:+ shared_world=$ST_EVAL_SHARED_WORLD}"
bash scripts/v7/test.sh "financeTests/W9EvalDriverTests/runTaskFile()"
code=$?
if [ -f "$OUT" ]; then
  python3 -I -c '
import json,os,sys
n=ok=runs=0
for line in open(sys.argv[1],encoding="utf-8"):
    line=line.strip()
    if not line: continue
    try: d=json.loads(line)
    except Exception: n+=1; continue
    if "run" in d: runs+=1; continue
    n+=1
    ok+= 1 if d.get("harness_ok") else 0
side=sys.argv[1]+".unfinished.jsonl"
u=sum(1 for l in open(side,encoding="utf-8") if l.strip()) if os.path.exists(side) else 0
print("eval-run: 结果文件里 %d 题，驱动跑通 %d 题（harness_ok）；跑过 %d 次；文件桥没办成待补 %d 题（超时 / bridge_error）；结果在 %s" % (n, ok, runs, u, sys.argv[1]))
' "$OUT"
fi
exit $code
