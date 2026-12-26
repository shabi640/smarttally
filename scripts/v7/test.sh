#!/bin/bash
# v7 跑测试：全局只有一台模拟器（scripts/v7/sim.env），这个脚本带锁，排队用。
# 用法：bash scripts/v7/test.sh financeTests/V7/StampEngineTests [financeTests/V7/XTests ...]
#       bash scripts/v7/test.sh            # 不带参数 = 全量（只给总控的门用）
# 时区钉 Europe/London（本机宿主在 Europe/Madrid，日期类测试会漂）。
# 连跑：V7_TEST_ITERATIONS=N bash scripts/v7/test.sh <套件…>   一张票里把同一条测试连跑 N 遍（给「时过时败」的测试在改动前后各跑一批来定性用）。
# ⚠️ 这个功能只拿来连跑界面测试（XCTest），别拿来连跑单测（Swift Testing）：样例实测 Swift Testing 的失败会漏记进 xcresult（原因见下面校验那段的注释）。
#   N 要是 ≥ 2 的整数（xcodebuild 不收 1），否则 exit 2（在编译之前就退）。N 遍要占着锁 N 倍久：别拿整套测试连跑，只跑要定性的那一两条。
#   只给 test-without-building 那一条补 -test-iterations N -test-repetition-relaunch-enabled YES；V7_TEST_RELAUNCH=NO 去掉后一个参数（只留 -test-iterations N）。
#   跑完在原有汇总之后多印逐遍结果（第 k 遍 过/败、每条败过的测试、总计）。exit：xcodebuild 非 0 ⇒ 用它的；xcodebuild 是 0 但逐遍里有败 ⇒ 1；
#   xcodebuild 是 0 但没法逐遍核对（xcresult 不在 / 解析失败 / 某条测试没有逐遍记录 / 遍数对不上 / 有一遍没跑）⇒ 也是 1（宁可误报失败，不把没核对过的当成通过）；
#   xcodebuild 非 0 而 xcresult 里每一遍都过 ⇒ 印「别信」、exit 仍是 xcodebuild 的非 0。不设 V7_TEST_ITERATIONS 时一切照旧。
set -u
cd "$(dirname "$0")/../.." || exit 2
# shellcheck source=sim.env
source scripts/v7/sim.env
# 机器和锁：export V7_SIM_OVERRIDE=<udid> 就改用那台（P2 屏幕组、第二台模拟器用），排那台自己的锁和队（/tmp/v7-sim-<UDID 大写>.lock）—— 仍然排队，
# 只是排的是那把锁的队，不跟共享机那边的人抢。填的要是共享机自己的编号（含小写 / 设备名 / booted），v7_sim_lock 给的还是全局锁，绕不过去。
# 不设 = 共享机 + 全局锁 /tmp/v7-sim.lock。
V7_SIM_UDID=$(v7_sim_pick) || exit 2
LOCK=$(v7_sim_lock "$V7_SIM_UDID")
if [ -n "${V7_SIM_OVERRIDE:-}" ]; then V7_SIM_NAME="override $V7_SIM_UDID"; fi
DD="${V7_DD_OVERRIDE:-$HOME/Library/Developer/Xcode/DerivedData/v7-$(basename "$PWD")}"   # V7_DD_OVERRIDE：全量实拍占着默认那份的 .app 时，测试另用一份 DerivedData（总控 11-09）
ONLY=()
for a in "$@"; do ONLY+=("-only-testing:$a"); done
# V7_SKIP="financeTests/A financeTests/B"：改成跳过这些（和 -only-testing 二选一）。⚠️ -only-testing 一次传几十个套件时 Swift Testing 一条都不跑、
# xcresult 是 total=0 / unknown 却 exit 0（T 与总控 11-09 各撞一次）——大子集用「全量 + 跳过」跑，别用长 -only-testing 列表。
if [ -n "${V7_SKIP:-}" ]; then ONLY=(); for a in $V7_SKIP; do ONLY+=("-skip-testing:$a"); done; fi
# V7_TEST_ITERATIONS=N / V7_TEST_RELAUNCH=NO（说明见文件头）。校验放在锁外编译之前：写错了马上 exit 2，不白编译、不白排队。
# ⚠️ 领班 2026-11-17 在本机 macOS 宿主上用一个小样例包实测（Xcode 27.2）：Swift Testing 的测试配 -test-repetition-relaunch-enabled YES 时，
#   样例里那条测试实际被执行了 9 次（-test-iterations 3；9 是计数文件的实数，为什么是 9 没查），第 3 次故意的失败没进 xcresult（xcresult 里 3 遍都记「过」），xcodebuild 却 exit 65；
#   不带 relaunch 时 xcresult 如实记第 3 遍败。XCTest 的测试两种都如实。所以这个功能只用来连跑界面测试（XCTest），别拿来连跑单测。
# ⚠️ 领班 2026-11-17 在本机（Xcode 27.2）同一个样例包上实测：-test-iterations 1 被 xcodebuild 直接拒绝，原话 `xcodebuild: error: Must specify -test-iterations with more than 1 iteration.`，
#   exit 64（带不带 relaunch 都一样）。所以 N 至少是 2。（真模拟器上连跑、参数化测试下的 Repetition 层级，都没验。）
ITER=""; ITER_ARGS=""; RELAUNCH=""   # 字符串而不是数组：macOS bash 3.2 + set -u 下空数组展开会炸
if [ -n "${V7_TEST_ITERATIONS:-}" ]; then
  case "$V7_TEST_ITERATIONS" in
    *[!0-9]*|0*) echo "test: V7_TEST_ITERATIONS 要是 ≥ 2 的整数，不是「${V7_TEST_ITERATIONS}」；没开始编译、没排队，exit 2"; exit 2 ;;
    1) echo "test: V7_TEST_ITERATIONS 至少是 2：xcodebuild 直接拒绝 -test-iterations 1（xcodebuild: error: Must specify -test-iterations with more than 1 iteration.，exit 64；领班 2026-11-17 本机 Xcode 27.2 实测）；只跑一遍就别设这个变量。没开始编译、没排队，exit 2"; exit 2 ;;
  esac
  ITER="$V7_TEST_ITERATIONS"; RELAUNCH=YES
  case "$(printf '%s' "${V7_TEST_RELAUNCH:-}" | tr '[:lower:]' '[:upper:]')" in
    ''|YES) ;;
    NO) RELAUNCH=NO ;;
    *) echo "test: V7_TEST_RELAUNCH 只认 NO（去掉 -test-repetition-relaunch-enabled）或不设，不是「${V7_TEST_RELAUNCH}」；没开始编译、没排队，exit 2"; exit 2 ;;
  esac
  ITER_ARGS="-test-iterations $ITER"
  if [ "$RELAUNCH" = YES ]; then ITER_ARGS="$ITER_ARGS -test-repetition-relaunch-enabled YES"; fi
fi
echo "test: worktree=$(basename "$PWD") sim=$V7_SIM_NAME only=${*:-ALL}${V7_SKIP:+ skip=$V7_SKIP}${ITER:+ iterations=$ITER relaunch=$RELAUNCH}"
mkdir -p /tmp/v7-results
XR="/tmp/v7-results/$(basename "$PWD")-$(date '+%H%M%S').xcresult"
QUIET=-quiet; if [ -n "${V7_VERBOSE:-}" ]; then QUIET=; fi   # V7_VERBOSE=1：不加 -quiet，排「0 条测试却 exit 0」这类怪事用（macOS bash 3.2 + set -u 下空数组会炸，所以用字符串）
# 2026-11-11 总控：先在**锁外** build-for-testing（各 worktree 自己的 DerivedData，互不相干），拿到锁只跑测试。
# 原来整条 `xcodebuild test`（含编译）都攥着锁：六七路并行时别人的编译把模拟器白白占住，排队比跑测试还久。
# V7_NO_PREBUILD=1：跳过锁外那一步（已经自己 build-for-testing 过、只想重跑时用）。
if [ -z "${V7_NO_PREBUILD:-}" ]; then
  xcodebuild -project finance.xcodeproj -scheme finance -configuration Debug \
    -destination "platform=iOS Simulator,id=$V7_SIM_UDID" -derivedDataPath "$DD" \
    -jobs "${V7_JOBS:-3}" CODE_SIGNING_ALLOWED=NO $QUIET build-for-testing
  bcode=$?
  if [ $bcode -ne 0 ]; then echo "test: build-for-testing 失败（没开始跑测试）exit=$bcode"; exit $bcode; fi
fi
# 2026-11-11 总控：排队改成先来后到。原来谁的 mkdir 先撞上谁拿锁，六七路并行时有一路干等了 40 分钟。
# 做法：每个等锁的进程在 "$LOCK.queue/" 里放一张票（文件名 = 到达秒数-pid）；只有最老的那张（主人还活着）才去抢锁。
QUEUE="$LOCK.queue"; mkdir -p "$QUEUE"
TICKET="$QUEUE/$(date +%s)-$$"; : > "$TICKET"
trap 'rm -f "$TICKET"' EXIT
v7_my_turn() {
  local t pid
  for t in $(ls "$QUEUE" 2>/dev/null | sort); do
    pid=${t##*-}
    if kill -0 "$pid" 2>/dev/null; then [ "$QUEUE/$t" = "$TICKET" ]; return; fi
    rm -f "$QUEUE/$t"   # 主人已经不在的票
  done
  return 0
}
waited=0
while ! { v7_my_turn && mkdir "$LOCK" 2>/dev/null; }; do
  owner_pid=$(cut -d' ' -f1 "$LOCK/owner" 2>/dev/null)
  if [ -n "${owner_pid:-}" ] && ! kill -0 "$owner_pid" 2>/dev/null; then
    echo "test: 清掉失效的锁（pid $owner_pid 已不在）"; rm -rf "$LOCK"; continue
  fi
  if [ $waited -eq 0 ]; then echo "test: 模拟器被 $(cat "$LOCK/owner" 2>/dev/null) 占着，排队…"; fi
  sleep 3; waited=$((waited+3))   # 和 shot.sh 一样 3 秒看一次锁（20 秒会让测试永远排不上——U11 实测）
  if [ $waited -ge 5400 ]; then echo "test: 等锁超过 90 分钟，放弃"; exit 3; fi
done
echo "$$ $(basename "$PWD") $(date '+%H:%M:%S')" > "$LOCK/owner"
rm -f "$TICKET"   # 拿到锁就退票
trap 'rm -rf "$LOCK"' EXIT
xcrun simctl bootstatus "$V7_SIM_UDID" -b >/dev/null 2>&1
bash scripts/v7/sim-hwkbd.sh "$V7_SIM_UDID" off   # bootstatus -b 会顺手开机，开了就挂虚拟硬件键盘（不关就没有屏幕键盘，界面测试要碰运气）；坏了只打一行警告、exit 0
TEST_RUNNER_TZ=Europe/London xcodebuild -project finance.xcodeproj -scheme finance -configuration Debug \
  -destination "platform=iOS Simulator,id=$V7_SIM_UDID" -derivedDataPath "$DD" -resultBundlePath "$XR" \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO $QUIET $ITER_ARGS test-without-building "${ONLY[@]}"
code=$?
# -quiet 下 xcodebuild 不打印逐条结果，数字从 xcresult 读（这几行才是你报告里该写的数）
if [ -d "$XR" ]; then
  xcrun xcresulttool get test-results summary --path "$XR" 2>/dev/null | python3 -I -c '
import json,sys
d=json.load(sys.stdin)
print("test: result=%s total=%s passed=%s failed=%s skipped=%s" % (d.get("result"),d.get("totalTestCount"),d.get("passedTests"),d.get("failedTests"),d.get("skippedTests")))
for f in d.get("testFailures",[])[:40]:
    print("test: FAILED %s — %s" % (f.get("testIdentifier"), (f.get("failureText") or "")[:160].replace("\n"," ")))
' 2>/dev/null
  echo "test: xcresult=$XR"
  if [ -n "$ITER" ]; then
    # 逐遍结果：从 tests 树里取（summary 里的 total / passed / failed 数的是测试条数，不是遍数：实测 3 遍里 1 遍败的那条，summary 是 total=3 passed=2 failed=1，三条测试）。
    # 结构（领班 2026-11-17 实测）：testNodes → Test Plan → 测试包 → Test Suite → Test Case → nodeType "Repetition"（name "Repetition 2"、nodeIdentifier "2"、result Passed / Failed / Skipped…）；
    # 为稳妥，每个 Test Case 下面任意深度都找 Repetition（参数化测试、真机 / 模拟器上可能多一层，没验过），同一遍有多个就合并（有败算败）。
    # python 的 exit：0 = 每一遍都过且记录齐；10 = 有一遍败（或有测试总结果 Failed）；11 = 没法逐遍核对（记录不全 / 没有逐遍记录 / 遍数对不上 / 有一遍没跑 / 解析不了），
    #   这种情况它会先印一句「没法逐遍核对（原因）」。
    xcrun xcresulttool get test-results tests --path "$XR" 2>/dev/null | python3 -I -c '
import json,re,sys
n=int(sys.argv[1])
def out(s): print("test: "+s)
def short(ids,lim=200):
    s=", ".join(ids)
    return s if len(s)<=lim else s[:lim]+"…（共 %d 条）"%len(ids)
def rep_index(r):
    s=str(r.get("nodeIdentifier") or "")
    if s.isdigit(): return int(s)
    m=re.search(r"(\d+)\s*$",r.get("name") or "")
    return int(m.group(1)) if m else None
def reps_under(node,acc):
    for c in node.get("children") or []:
        if c.get("nodeType")=="Repetition": acc.append(c)
        reps_under(c,acc)
def main():
    try:
        d=json.load(sys.stdin)
    except Exception as e:
        out("⚠️ 没法解析 xcresult 里的逐遍记录（xcresulttool get test-results tests）：%s" % str(e)[:120]); out("没法逐遍核对（解析失败）"); return 11
    cases=[]
    def walk(node):
        if node.get("nodeType")=="Test Case":
            acc=[]; reps_under(node,acc)
            cases.append((node.get("nodeIdentifier") or node.get("name") or "?", node.get("result") or "?", acc)); return
        for c in node.get("children") or []: walk(c)
    for t in d.get("testNodes") or []: walk(t)
    if not cases:
        out("⚠️ xcresult 里没有任何测试，没有逐遍结果"); out("没法逐遍核对（xcresult 里没有任何测试）"); return 11
    PASS=("Passed","Expected Failure")
    per_iter={}   # 遍 -> {"fail":[id…],"pass":条数,"other":条数}
    per_case=[]   # (id, 总结果, {遍: 结果})
    warn=[]; reasons=[]; no_rec=short_rec=0
    for cid,res,acc in cases:
        m={}
        for r in acc:
            k=rep_index(r)
            if k is None: continue
            x=r.get("result") or "?"
            old=m.get(k)
            if old=="Failed": continue
            if x=="Failed" or old is None or (old not in PASS and x in PASS): m[k]=x
        per_case.append((cid,res,m))
        if not m:
            warn.append("⚠️ %s 没有逐遍记录（总结果 %s）" % (cid,res)); no_rec+=1; continue
        if len(m)!=n:
            warn.append("⚠️ %s 只有 %d 遍记录（要的是 %d 遍）" % (cid,len(m),n)); short_rec+=1
        for k,x in m.items():
            e=per_iter.setdefault(k,{"fail":[],"pass":0,"other":0})
            if x=="Failed": e["fail"].append(cid)
            elif x in PASS: e["pass"]+=1
            else: e["other"]+=1
    ks=sorted(per_iter)
    ok_n=bad_n=idle_n=0
    for k in ks:
        e=per_iter[k]
        if e["fail"]: bad_n+=1; out("第 %d 遍 败：%s" % (k,short(e["fail"])))
        elif e["pass"]>0: ok_n+=1; out("第 %d 遍 过" % k)
        else: idle_n+=1; out("第 %d 遍 没跑（全是跳过或没记录，不算过）" % k)
    any_bad=bad_n>0
    for cid,res,m in per_case:
        bad=sorted(k for k,x in m.items() if x=="Failed")
        if bad: out("%s 败 %d / %d 遍（第 %s 遍）" % (cid,len(bad),n,"、".join(str(k) for k in bad)))
        if res=="Failed":
            any_bad=True
            if not bad: warn.append("⚠️ %s 总结果 Failed，但逐遍记录里没有败的一遍" % cid)
    out("连跑 %d 遍：过 %d 遍 · 败 %d 遍%s（xcresult 里看到 %d 遍）" % (n,ok_n,bad_n,(" · 没跑 %d 遍" % idle_n) if idle_n else "",len(ks)))
    out("注意：上面 total / passed / failed 数的是测试条数，不是遍数")
    if len(ks)!=n: warn.append("⚠️ xcresult 里看到 %d 遍、要的是 %d 遍" % (len(ks),n)); reasons.append("看到 %d 遍、要的是 %d 遍" % (len(ks),n))
    if idle_n: reasons.append("有 %d 遍没跑" % idle_n)
    if no_rec: reasons.append("%d 条测试没有逐遍记录" % no_rec)
    if short_rec: reasons.append("%d 条测试的记录遍数不是 %d" % (short_rec,n))
    for w in warn: out(w)
    if any_bad: return 10
    if reasons: out("没法逐遍核对（%s）" % "；".join(reasons)); return 11
    return 0
try:
    rc=main()
except Exception as e:
    out("⚠️ 逐遍汇总出错了：%s" % str(e)[:120]); out("没法逐遍核对（汇总出错）"); rc=11
sys.exit(rc)
' "$ITER"
    itcode=$?
    if [ $itcode -eq 0 ] && [ $code -ne 0 ]; then
      echo "test: ⚠️ xcodebuild 说有失败（exit=${code}）、xcresult 里每一遍都过：别信这份逐遍结果。已知情况：Swift Testing 的测试配 -test-repetition-relaunch-enabled YES 时 xcresult 会漏记失败；这个功能只用来连跑界面测试（XCTest），别拿来连跑单测"
    elif [ $itcode -eq 10 ] && [ $code -eq 0 ]; then
      echo "test: xcodebuild exit 0，但逐遍结果里有败：按失败处理，exit=1"; code=1
    elif [ $itcode -eq 11 ] && [ $code -eq 0 ]; then
      echo "test: xcodebuild exit 0，但没法逐遍核对（原因见上一行）：宁可误报失败，不把没核对过的当成通过，按失败处理，exit=1"; code=1
    fi
  fi
elif [ -n "$ITER" ]; then
  if [ $code -eq 0 ]; then
    echo "test: ⚠️ xcresult 不在（${XR}），没法逐遍核对：宁可误报失败，不把没核对过的当成通过，按失败处理，exit=1"; code=1
  else
    echo "test: ⚠️ xcresult 不在（${XR}），没有逐遍结果；exit 照 xcodebuild 的"
  fi
fi
echo "test: exit=$code"
exit $code
