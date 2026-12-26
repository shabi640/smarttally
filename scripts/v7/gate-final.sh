#!/bin/bash
# v7 · 最终门（在集成分支的最终头上跑；每一步的 exit 与实数落到 <out-dir>/gate.summary）
# 用法：bash scripts/v7/gate-final.sh <out-dir> [从第几步开始]
#   <out-dir> 放仓库外面（实拍和日志很大，别进 git）。中途断了可以从第 N 步接着跑：前面几步的结果留在 gate.summary 里。
# 七步：1 工作区与机检 · 2 构建（App / 小组件 / Release；Release 构建之后核产物里的转发服务地址）· 3 整套单测 · 4 界面测试（现找的每一类） · 5 转发服务（请求样本对拍 + npm test / typecheck / build）
#       · 6 全量实拍（稿图 screens.html 里的每一屏 × 中英 × 夜昼）· 7 类型深度（Debug 模拟器构建的 .o）。
# 第 6 步只拍不比：拍完用 scripts/v7/shots/compare.py 出对照、matrix.py 出矩阵（见 docs/v7/HANDOFF.md）。
# 看门狗（2026-11-12 加；本机没有 timeout，用 perl）：第 2–5 步每条命令都限时（`wd <秒> <命令…>`），到点把那条命令连同它的子进程
#   整组杀掉、那一行记 exit=124，门接着往下走。杀掉的若是测试，模拟器里可能还挂着半截，下一步之前先 bash scripts/v7/sim-reboot.sh。
#   第 6 步的实拍脚本自己带看门狗（shoot-all.sh --hang-limit），这里不再套一层。
# 第 4 步的界面测试类是从 financeUITests/V7/*.swift 里现找的（每个 XCTestCase 子类一趟，V7ScreenshotTests 除外：它是实拍夹具）；
#   开头先在锁里重启一次模拟器（整套单测刚跑完紧接着跑界面测试会整批红，见 sim-reboot.sh 的说明）。
# 来历：2026-11-11 AI 接口批收口时总控写在会话草稿目录里的，当晚按用户的意思收进仓库（docs/v7/ai/RULINGS.md F5-18）。
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO" || exit 2
# shellcheck source=sim.env
source scripts/v7/sim.env
OUT="$1"; FROM="${2:-1}"; mkdir -p "$OUT"
SUM="$OUT/gate.summary"
# 这一趟自己的目录（几个工作树同时跑门不能互相覆盖 / 互删）：
#   Release 构建目录按工作树命名；air3 样本目录放在 <out-dir> 里（绝对路径：OUT 可能是相对路径，相对仓库根解析 —— 脚本已 cd 进仓库）。
REL_DD="$HOME/Library/Developer/Xcode/DerivedData/v7-release-check-$(basename "$REPO")"
AIR3_DIR="$(unset CDPATH; cd "$OUT" >/dev/null && pwd)/air3-fixtures"   # unset CDPATH + >/dev/null：环境里导出了 CDPATH 时，cd 会换目录并把目录名印到标准输出
H=$(git rev-parse --short HEAD)
say() { echo "$@" | tee -a "$SUM"; }
[ "$FROM" -le 1 ] && : > "$SUM"
say "== 最终门 @ $H $(date '+%m-%d %H:%M:%S')（从第 $FROM 步）"
SIM_ID=$(v7_sim_pick) || exit 2
say "模拟器：${SIM_ID}（$([ -n "${V7_SIM_OVERRIDE:-}" ] && echo '来自 V7_SIM_OVERRIDE' || echo '默认共享机')）${V7_DD_OVERRIDE:+；V7_DD_OVERRIDE=$V7_DD_OVERRIDE}"
step() { [ "$1" -ge "$FROM" ]; }
# wd <秒> <命令…>：命令放进自己的进程组跑；超时 ⇒ 整组 TERM、5 秒后 KILL，exit 124。重定向照常写在调用处。
wd() {
  perl -e '
    my $secs = shift @ARGV;
    my $pid = fork(); die "fork: $!" unless defined $pid;
    if ($pid == 0) { setpgrp(0, 0); exec @ARGV; exit 127; }
    $SIG{ALRM} = sub { kill "TERM", -$pid; sleep 5; kill "KILL", -$pid; waitpid($pid, 0); exit 124; };
    alarm $secs;
    waitpid($pid, 0);
    exit(($? & 127) ? 128 + ($? & 127) : $? >> 8);
  ' "$@"
}

if step 1; then
  say "-- 1 工作区"
  say "git status（应为空）：[$(git status --short | wc -l | tr -d ' ') 行]"
  python3 -I scripts/v7/ai/build-tools.py --check >> "$SUM" 2>&1; say "build-tools --check exit=$?"
  python3 -I scripts/v7/ai/build-help.py --check >> "$SUM" 2>&1; say "build-help --check exit=$?"
  python3 -I scripts/check-privacy-manifest.py > "$OUT/privacy.log" 2>&1; say "check-privacy-manifest exit=$? · $(tail -1 "$OUT/privacy.log" | cut -c1-160)"
  python3 -I scripts/check-privacy-manifest.py --self-test > "$OUT/privacy-selftest.log" 2>&1; say "check-privacy-manifest --self-test exit=$? · $(grep -E '个变异' "$OUT/privacy-selftest.log" | tail -1 | cut -c1-120)"
fi
if step 2; then
  say "-- 2 构建"
  touch finance/V7/Shell/StreetShell.swift finance/App/financeApp.swift
  wd 2400 bash scripts/v7/build-check.sh > "$OUT/build-app.log" 2>&1; say "App build-check exit=$?"
  wd 1800 bash scripts/v7/build-check.sh widget > "$OUT/build-widget.log" 2>&1; say "小组件 build-check exit=$?"
  wd 2400 xcodebuild -project finance.xcodeproj -scheme finance -configuration Release -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$REL_DD" -jobs 4 CODE_SIGNING_ALLOWED=NO -quiet build > "$OUT/build-release.log" 2>&1
  say "Release 构建 exit=$?"
  python3 -I scripts/v7/check-relay-url.py "$REL_DD/Build/Products/Release-iphonesimulator/smart tally.app" > "$OUT/relay-url.log" 2>&1
  say "转发服务地址（Release 产物）exit=$? · $(tail -1 "$OUT/relay-url.log" | cut -c1-160)"
  python3 -I scripts/v7/check-relay-url.py --self-test > "$OUT/relay-url-selftest.log" 2>&1
  say "转发服务地址机检 --self-test exit=$? · $(tail -1 "$OUT/relay-url-selftest.log" | cut -c1-160)"
  rm -rf "$REL_DD"   # 只为验一次 Release 能编过，产物不留（REL_DD 一定带着工作树名，不会是空值或别人的目录）
fi
if step 3; then
  say "-- 3 整套单测（financeTests）"
  # air3 样本：测试（AIR3Support.swift 读环境变量 AIR3_FIXTURE_DIR，空则 /tmp/air3-fixtures）把请求样本写到这一趟自己的目录；
  #   xcodebuild 把 TEST_RUNNER_ 前缀的环境变量去掉前缀传给测试进程。开跑前先删旧的，免得第 5 步对拍到上一趟的残留。
  case "$AIR3_DIR" in /?*/air3-fixtures) rm -rf "$AIR3_DIR" ;; esac
  wd 5400 env V7_JOBS=4 TEST_RUNNER_AIR3_FIXTURE_DIR="$AIR3_DIR" bash scripts/v7/test.sh financeTests > "$OUT/unit-full.log" 2>&1; say "exit=$?"
  grep -E "^test: (result|FAILED|xcresult)" "$OUT/unit-full.log" | cut -c1-300 >> "$SUM"
fi
if step 4; then
  say "-- 4 界面冒烟"
  bash scripts/v7/sim-reboot.sh > "$OUT/sim-reboot.log" 2>&1; say "重启模拟器 exit=$?"
  UI_CLASSES=$(grep -hoE "class [A-Za-z0-9_]+ *: *XCTestCase" financeUITests/V7/*.swift | awk '{print $2}' | tr -d ':' | grep -v '^V7ScreenshotTests$' | sort)
  say "界面测试类（$(echo "$UI_CLASSES" | wc -l | tr -d ' ') 个）：$(echo $UI_CLASSES)"
  for c in $UI_CLASSES; do
    wd 2700 env V7_NO_PREBUILD=1 bash scripts/v7/test.sh "financeUITests/$c" > "$OUT/ui-$c.log" 2>&1; say "$c exit=$?"
    grep -E "^test: (result|FAILED|xcresult)" "$OUT/ui-$c.log" | cut -c1-300 >> "$SUM"
  done
fi
if step 5; then
  say "-- 5 转发服务"
  if [ -d "$AIR3_DIR" ]; then
    python3 -I - "$AIR3_DIR" >> "$SUM" 2>&1 <<'PY'
import json,os,sys
new=sys.argv[1]; old=os.path.join(os.getcwd(),"relay/test/review2/fixtures")
def norm(x):
    if isinstance(x,dict):
        return {k:("<id>" if k=="conversation_id" else norm(v)) for k,v in x.items()}
    if isinstance(x,list): return [norm(v) for v in x]
    if isinstance(x,str) and x.startswith('{"categories"'):
        try:
            d=json.loads(x); d["categories"]=sorted(d.get("categories",[])); return json.dumps(d,ensure_ascii=False,sort_keys=True)
        except Exception: return x
    return x
diff=[]
for f in sorted(os.listdir(new)):
    a=os.path.join(new,f); b=os.path.join(old,f)
    if not os.path.exists(b): diff.append(f+"（仓库里没有）"); continue
    try:
        if norm(json.load(open(a,encoding="utf-8")))!=norm(json.load(open(b,encoding="utf-8"))): diff.append(f)
    except Exception as e: diff.append(f+" "+str(e)[:60])
print("对拍样本（本趟单测现生成的 vs 仓库里的，忽略 conversation_id 与 categories 的先后）：", "逐份相同" if not diff else "不同：" + ", ".join(diff))
PY
  else say "⚠️ $AIR3_DIR 不在（单测没跑到 AIR3RelayFixtureTests？）"; fi
  (cd relay && wd 1200 npm test > "$OUT/relay-test.log" 2>&1); say "relay npm test exit=$? · $(grep -E 'Tests ' "$OUT/relay-test.log" | tail -1 | sed 's/\x1b\[[0-9;]*m//g' | cut -c1-80)"
  (cd relay && wd 600 npm run typecheck > "$OUT/relay-typecheck.log" 2>&1); say "relay typecheck exit=$?"
  (cd relay && wd 600 npm run build > "$OUT/relay-build.log" 2>&1); say "relay build exit=$?"
fi
if step 6; then
  say "-- 6 全量实拍"
  bash scripts/v7/shots/shoot-all.sh --statusbar "$OUT/shots" > "$OUT/shots.log" 2>&1; say "shoot-all exit=$?"
  tail -3 "$OUT/shots.log" | cut -c1-240 >> "$SUM"
fi
if step 7; then
  say "-- 7 类型深度（Debug 模拟器构建的 arm64 .o）"
  OBJ="$HOME/Library/Developer/Xcode/DerivedData/v7-$(basename "$REPO")/Build/Intermediates.noindex/finance.build/Debug-iphonesimulator/finance.build/Objects-normal/arm64"
  for f in "$OBJ"/*.o; do python3 -I scripts/measure-type-depth.py "$f" 2>/dev/null; done > "$OUT/type-depth.txt"
  python3 -I - "$OUT/type-depth.txt" >> "$SUM" <<'PY'
import re,sys
rows=[]
for line in open(sys.argv[1],encoding='utf-8'):
    m=re.match(r"(\S+): Md符号 (\d+) · genD=(\d+) opqD=(\d+) · 峰值 (\d+) B",line)
    if m: rows.append((int(m.group(5)),m.group(1),int(m.group(3)),int(m.group(4))))
rows.sort(reverse=True)
print("量了",len(rows),"个 .o；最深 8 个：")
for peak,name,g,o in rows[:8]: print("  %7d B  genD=%-3d opqD=%-3d %s"%(peak,g,o,name))
PY
fi
say "== 门跑完 $(date '+%m-%d %H:%M:%S')"
