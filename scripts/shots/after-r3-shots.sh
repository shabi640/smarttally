#!/bin/zsh
# after-r3 实拍（2026-09-28 UI 简化第三轮）：ui-simplification worktree 的全套 AuditShotsUITests。
# 浅色 = 整个类；暗色 = 名字带 Dark 的 testD* + F3 新增的九条。导出 PNG，按 manifest 的
# suggestedHumanReadableName 去掉尾巴 _<n>_<UUID> 改名（.txt 附注同样改名）。
#
# ⚠️ 与「一次 xcodebuild test 跑整个类」的区别：**每条 test 之前都卸载 App**
#    （build-for-testing 一次 → test-without-building 逐条跑 → xcresulttool merge 成一个 bundle）。
#    理由都在 financeUITests/AuditShotsUITests.swift 的文件头：
#    ① 这套脚本的协议本来就是「外面每个 test 之前都把 App 卸掉再装」；
#    ② perf1000 写的「今天」行落在 8–19 点：过了午夜这些行都在 now 之后，下一次播种删不掉
#       ⇒ 不卸载的话之后每次启动多 2–3 条重复行（这一趟从 23:3x 开跑，一定跨午夜）；
#    ③ testX2_Empty 必须在刚卸载过的机上跑（before/70、after-codex/70 都继承了前面的种子）。
# ⚠️ rmModules 家族（launch(rmArgs) 的 14 条）多一步前奏：卸载后先跑一次 testX3_OverBudget
#    （perf1000，结果只留在 parts 里、不进合并包），**不卸载**再跑本条 —— rmModules 只清当月，
#    perf1000 的往月账留着。这就是「整类一次跑」时这 14 条拿到的数据（A 组先播过 perf1000），
#    before / after-codex 的 30 / 32 / 40 / 50c / 56d 都是这个状态（「比8月」那行、8月回顾行、
#    近 12 个月柱、‹ ›）。不加前奏的干净版留在 parts/{light,dark}/ 里，没导出。
# 用法：after-r3-shots.sh > <parts 目录以外>/progress.txt 2>&1   （约 50 分钟；产物 = after-r3{,-dark}{.xcresult,.log,/}）
# 默认每次从头（清掉 parts、重新构建）。断点续跑用 RESUME=1：已有 build.done / <part>.done 的步骤跳过
# ——⚠️ 只在同一趟、源码没动过时用，否则会拿旧二进制 / 旧截图冒充新的。
set -u
# 参数和临时目录由共享护栏核验；没有默认机器或默认工作树。
: "${TALLY_SHOT_ROOT:?set an isolated worktree}"
: "${TALLY_SHOT_UDID:?set a dedicated Codex Tally Shots simulator}"
: "${TALLY_SHOT_RUN:?set /private/tmp/tally-shots-<run>}"
python3 "${0:A:h}/guard.py" || exit 90
UDID=$TALLY_SHOT_UDID
BUNDLE=mingzhouli.paylog.personal.finance
ROOT=$TALLY_SHOT_ROOT
S=$TALLY_SHOT_RUN/output
DD=$TALLY_SHOT_RUN/DerivedData
PARTS=$TALLY_SHOT_RUN/parts
mkdir -p "$S"
T=financeUITests/AuditShotsUITests
SRC="$ROOT/financeUITests/AuditShotsUITests.swift"
F3_TESTS=(testA3b_AddFormMoreExpanded testA9_DetailAddMark testK1_Assistant testK2_Tutorial testK3_Recurring
          testK4_LibraryGuide testW1_WalletPerson testW2_WalletIOU testW3_WalletClaims)
PRELUDE=testX3_OverBudget   # perf1000 播种（rmModules 家族的前奏）
PER_TEST_LIMIT=900          # 单条看门狗（秒）

say() { print -r -- "[$(date +%H:%M:%S)] $*"; }
cd "$ROOT" || { say "NO ROOT"; exit 90; }
[[ ${RESUME:-0} == 1 ]] || rm -rf $PARTS
mkdir -p $PARTS/light $PARTS/dark $PARTS/light-rm $PARTS/dark-rm

LIGHT=($(grep -oE "func test[A-Za-z0-9_]+\(\)" "$SRC" | sed -E 's/func (test[A-Za-z0-9_]+)\(\)/\1/' | LC_ALL=C sort))
DARK=($( { print -l $LIGHT | grep Dark; print -l $F3_TESTS; } | LC_ALL=C sort -u))
RM=($(awk '/func test[A-Za-z0-9_]+\(\)/{match($0,/test[A-Za-z0-9_]+/); cur=substr($0,RSTART,RLENGTH)}
           /launch\(rmArgs/{if(cur!="") print cur}' "$SRC" | LC_ALL=C sort -u))
for f in $F3_TESTS $PRELUDE; do (( ${LIGHT[(Ie)$f]} )) || { say "test $f not in class"; exit 91; }; done
say "PLAN light=${#LIGHT} dark=${#DARK} rm=${#RM}"

# ── 0. 机器 ─────────────────────────────────────────────
xcrun simctl boot $UDID 2>/dev/null
xcrun simctl bootstatus $UDID -b >/dev/null 2>&1
xcrun simctl status_bar $UDID override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl uninstall $UDID $BUNDLE 2>/dev/null
xcrun simctl ui $UDID appearance light
say "BOOTED appearance=$(xcrun simctl ui $UDID appearance)"

# ── 1. 构建（一次）───────────────────────────────────────
if [[ ! -f $PARTS/build.done ]]; then
  xcodebuild build-for-testing -project finance.xcodeproj -scheme finance -destination "id=$UDID" \
    -derivedDataPath $DD > $PARTS/build.log 2>&1
  rc=$?
  say "BUILD exit=$rc"
  if [[ $rc -ne 0 ]]; then grep -E "error:" $PARTS/build.log | head -20; say "BUILD FAILED"; exit 1; fi
  touch $PARTS/build.done
fi

# ── 2. 逐条跑（每条之前卸载）──────────────────────────────
part_dir() { (( ${RM[(Ie)$2]} )) && print -r -- $PARTS/$1-rm || print -r -- $PARTS/$1; }   # $1 mode $2 test

xcb_one() {   # $1 = test  $2 = xcresult  $3 = log   → 返回 xcodebuild 的 exit
  local t=$1 R=$2 L=$3 pid waited=0
  rm -rf "$R"
  xcodebuild test-without-building -project finance.xcodeproj -scheme finance -destination "id=$UDID" \
    -derivedDataPath $DD -parallel-testing-enabled NO -only-testing:$T/$t -resultBundlePath "$R" > "$L" 2>&1 &
  pid=$!
  while kill -0 $pid 2>/dev/null; do
    if (( waited >= PER_TEST_LIMIT )); then
      say "WATCHDOG $t killed after ${waited}s"; print -r -- "WATCHDOG: killed after ${waited}s" >> "$L"
      kill -TERM $pid 2>/dev/null; sleep 10; kill -KILL $pid 2>/dev/null; break
    fi
    sleep 5; (( waited += 5 ))
  done
  wait $pid
}

run_one() {   # $1 = light|dark  $2 = test 名
  local mode=$1 t=$2 dir=$(part_dir $1 $2)
  local R=$dir/$t.xcresult L=$dir/$t.log
  [[ -f $dir/$t.done ]] && { say "SKIP $mode $t (done)"; return; }
  local attempt rc=0 start=$(date +%s) pre=""
  for attempt in 1 2; do
    xcrun simctl terminate $UDID $BUNDLE >/dev/null 2>&1
    xcrun simctl uninstall $UDID $BUNDLE >/dev/null 2>&1
    start=$(date +%s)
    if [[ $dir == *-rm ]]; then
      xcb_one $PRELUDE $dir/_prelude-$t.xcresult $dir/_prelude-$t.log
      pre=" prelude=$(grep -oE "Test Case '-\[financeUITests.AuditShotsUITests $PRELUDE\]' (passed|failed)" $dir/_prelude-$t.log | awk '{print $NF}' | tail -1)"
      xcrun simctl terminate $UDID $BUNDLE >/dev/null 2>&1
    fi
    xcb_one $t "$R" "$L"; rc=$?
    grep -q "Test Case '-\[financeUITests.AuditShotsUITests $t\]' started" "$L" && break
    say "RETRY $mode $t (attempt $attempt rc=$rc: test never started)"
  done
  local secs=$(( $(date +%s) - start ))
  local verdict=$(grep -oE "Test Case '-\[financeUITests.AuditShotsUITests $t\]' (passed|failed)" "$L" | awk '{print $NF}' | tail -1)
  local crash=$(grep -iE "crash|unexpected exit|lost connection|exited unexpectedly|is not running|WATCHDOG" "$L" | grep -vc "mysterious crashes")
  print -r -- "$t rc=$rc secs=$secs result=${verdict:-none} crashlines=$crash$pre" >> $dir/status.txt
  touch $dir/$t.done
  say "DONE $mode $t result=${verdict:-none} secs=$secs crashlines=$crash$pre"
}

merge_pass() {   # $1 = mode  $2 = 合并后的 bundle  $3 = 合并后的日志  其余 = test 名
  local mode=$1 out=$2 log=$3 t dir
  shift 3
  local tests=("$@") parts=()
  if [[ $mode == light ]]; then cp $PARTS/build.log "$log"; else : > "$log"; fi
  for t in $tests; do
    dir=$(part_dir $mode $t)
    [[ -d $dir/$t.xcresult ]] && parts+=($dir/$t.xcresult)
    [[ -f $dir/$t.log ]] && cat $dir/$t.log >> "$log"
  done
  rm -rf "$out"
  local rc
  if (( ${#parts} >= 2 )); then
    xcrun xcresulttool merge --output-path "$out" $parts > $PARTS/merge-$mode.log 2>&1; rc=$?
  else
    cp -R $parts[1] "$out"; rc=$?
  fi
  say "MERGE $mode exit=$rc parts=${#parts}"
  return $rc
}

export_pass() {   # $1 = bundle  $2 = 输出目录
  rm -rf "$2"; mkdir -p "$2"
  xcrun xcresulttool export attachments --path "$1" --output-path "$2" > $PARTS/export-$(basename $2).log 2>&1
  local rc=$?
  python3 - "$2" <<'PY'
import json, os, re, sys
d = sys.argv[1]
m = json.load(open(os.path.join(d, "manifest.json")))
used = set(os.listdir(d))
for t in m:
    for a in t.get("attachments", []):
        src = a["exportedFileName"]
        ext = os.path.splitext(src)[1]
        if ext.lower() not in (".png", ".txt") or not os.path.exists(os.path.join(d, src)):
            continue
        clean = re.sub(r"_\d+_[0-9A-Fa-f-]+(\.\w+)$", r"\1", a.get("suggestedHumanReadableName", src))
        if not clean.endswith(ext):
            clean += ext
        dst, k = clean, 2
        while dst in used and dst != src:
            base, e = os.path.splitext(clean)
            dst, k = f"{base}__{k}{e}", k + 1
        os.rename(os.path.join(d, src), os.path.join(d, dst))
        used.discard(src); used.add(dst)
PY
  say "EXPORT $(basename $2) exit=$rc png=$(ls "$2"/*.png 2>/dev/null | wc -l | tr -d ' ')"
}

say "LIGHT PASS start"
xcrun simctl ui $UDID appearance light
for t in $LIGHT; do run_one light $t; done
merge_pass light "$S/after-r3.xcresult" "$S/after-r3.log" $LIGHT

say "DARK PASS start"
xcrun simctl ui $UDID appearance dark
for t in $DARK; do run_one dark $t; done
xcrun simctl ui $UDID appearance light
merge_pass dark "$S/after-r3-dark.xcresult" "$S/after-r3-dark.log" $DARK
say "appearance now $(xcrun simctl ui $UDID appearance)"

export_pass "$S/after-r3.xcresult" "$S/after-r3"
export_pass "$S/after-r3-dark.xcresult" "$S/after-r3-dark"
if rg -q 'rc=[1-9]|result=(failed|none)' "$PARTS"/*/status.txt; then
  say "CAPTURE FAILED: inspect status files and logs"
  exit 1
fi
say "ALL DONE"
