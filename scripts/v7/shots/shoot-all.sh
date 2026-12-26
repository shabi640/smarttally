#!/bin/bash
# v7 Q · 逐屏实拍：稿图 id × {zh,en} × {dark,light}，一张一张调 scripts/v7/shot.sh（它自己排队拿那台机器的锁：共享机 /tmp/v7-sim.lock，
# 和 test.sh 同一把锁；别的机器是 /tmp/v7-sim-<UDID 大写>.lock，算法见 sim.env 的 v7_sim_lock；每两张之间别的组能插进来，不会饿死别人）。
# 拍完默认接着出对照报告和屏幕矩阵。
#
# 用法：bash scripts/v7/shots/shoot-all.sh [选项] <out-dir> [id 或编号 …] [-- 额外启动参数 …]
#   不给 id = design/v7-street/mockups/screens.html 里全部 `S.push(['<id>'`，去掉 `-ia` 宽板，先去掉 id 里带 `-duo-` 的
#   （iPhone Duo 的屏，在 Duo 那台上拍：scripts/v7/duo/duo-shoot-all.sh；这一道不靠 not-built.tsv），再去掉 not-built.tsv 里的
#   （稿图里有、App 里不做的屏：苹果的系统弹层等，原因写在那份表里；点名要拍的 id 不受这份表管）。
#   点名的 id 是 `-duo-` 的：照拍（只在「不给 id」时过滤），但会印一句提醒 —— iPhone 上拍出来的 Duo 屏不算数。
#   id 写全名（10-ledger）或只写编号（10 / 16b：匹配「编号-」开头的那一个）；稿图里没有的 id（如 10-ledger-day）原样拍、报告里只放实拍。
#   `--` 后面的参数原样追加给每一张的 App 启动（shot.sh 的「额外启动参数」，例如 -v7OpenURL paylog://bank/ious）。
#   位数多的钱：`-- -STLongSum KRW|VND|JPY|GBPP`（调试工具，见 finance/V7/Fixture/MockupLongSum.swift 开头：整套夹具的钱按币种放大，看数字会不会被切 / 版面会不会撑宽；只在 DEBUG 构建里认）。
# 选项：
#   --force               已有的图也重拍（默认跳过已有的 = 断点续跑；中断后原命令再跑一遍即可）
#   --langs zh,en         只拍这些语言（默认 zh,en）
#   --themes dark,light   只拍这些主题（默认 dark,light）
#   --udid <udid|default> 默认 default = scripts/v7/sim.env 那台共享机；设了 V7_SIM_OVERRIDE（第二台模拟器）就是那台。
#                         锁按机器编号：这一趟用哪把锁、让一让看哪个队，都跟着它走（和 shot.sh 对同一个编号算出的锁一致）。
#                         ⚠️ 两台机器的图不许混进一个输出目录：目录里上一趟（run-info.txt 最后一条 sim:）是另一台 ⇒ 拒绝（exit 2）、什么都不写；
#                         要么换一个输出目录，要么加 --force 全部重拍。没有 run-info.txt 的老目录不查。
#   --wait <秒>           App 启动后等几秒再截（= shot.sh 的 V7_SHOT_WAIT，默认 9）
#   --statusbar           把模拟器状态栏钉成稿图的 9:41 / 满格 / 满电，跑完 clear（原来就有覆盖的不动）
#   --hang-limit <秒>     看门狗：一张 shot.sh 拿着锁超过这么久（默认 max(120, wait+90)）就杀掉它卡住的 simctl，
#                         让 shot.sh 按失败退出、自己放锁 —— 11-09 实测 simctl launch 能挂死，挂着锁所有组一起停
#   --no-reboot           连着两张失败（或一张卡死）时别重启模拟器（默认会：在锁里 shutdown + boot，一趟最多 2 次，然后重拍那一张）
#   --lock-retries <n>    shot.sh 等锁 15 分钟放弃（exit 6）时再排几次队（默认 4）；重排沿用第一次的到达时刻（V7_SHOT_QUEUE_SINCE），不会插到别人后面去
#   --max-fail-streak <n> 连着失败 n 张就停（默认 8：模拟器坏了别空转一个半小时）
#   （每拍完一张，看到这把锁的排队目录里有主人还活着的票就先让它们拿到锁再接着拍，最多停 25 秒：不饿死别人；别的机器的队、锁外在编译的进程不算）
#   --no-report           拍完不跑 compare.py / matrix.py
#   --dry-run             只列出要拍的组合和已有 / 待拍，不拍
# 产出（都在 <out-dir>）：
#   <id>-<lang>-<theme>.png   实拍（@3x 1206×2622）；先写 .partial/ 再挪过来，中断不会留下半张图被当成「已有」
#   failed.txt                现在仍然缺图的失败组合，一行一个：<id>-<lang>-<theme> TAB exit TAB 时刻 TAB 原因（拍成了会自动划掉）
#   shots.tsv                 每次尝试一行：时刻 / 组合 / ok|skip|fail|reboot / 秒数（含排队）/ 备注
#   run-info.txt              每趟一段：开始时刻、仓库头、App 构建时刻、模拟器、收工数字
#   rejected/                 截到了但作废的图（<组合>-<时分秒>.png）：App 截图时已不在等，留着查原因
#   report.html + summary.json + report-files/   对照报告（compare.py）；docs/v7/SCREEN-MATRIX.md（matrix.py）
# 前提：本 worktree 已 bash scripts/v7/build-check.sh（shot.sh 取 DerivedData/v7-<worktree 名> 里的 .app）。
# shot.sh 的 exit：3 = 没 .app（开拍前就查）或「截到了图但 terminate 说 App 已不在」（闪退 / 没起来，图作废）；
#   4 = 装不上；5 = 起不来；6 = 等锁 15 分钟；0 但没出图 = 截图失败。⚠️ 它的 exit 是最后一条 terminate 的，不能单信，所以每张都验 PNG 头。
# ⚠️ 不在锁外 `simctl terminate`：shot.sh 截完已经在锁里 terminate 过；锁外再杀同一个 bundle id 会误杀下一个拿到锁的组刚启动的 App。
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
SHOT="${V7_SHOT_SCRIPT:-$REPO/scripts/v7/shot.sh}"   # V7_SHOT_SCRIPT 只给自测换假 shot.sh 用（Q-NOTES ④）
SCREENS_HTML="$REPO/design/v7-street/mockups/screens.html"
MOCKUPS="$REPO/design/v7-street/mockups"
APP="${V7_DD_OVERRIDE:-$HOME/Library/Developer/Xcode/DerivedData/v7-$(basename "$REPO")}/Build/Products/Debug-iphonesimulator/smart tally.app"   # V7_DD_OVERRIDE：同 shot.sh / test.sh
# shellcheck source=../sim.env
source "$REPO/scripts/v7/sim.env"

usage() { awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; }

FORCE=0; LANGS="zh,en"; THEMES="dark,light"; UDID_ARG=default; WAIT=""; STATUSBAR=0; HANG_LIMIT=""
REBOOT=1; MAX_REBOOTS=2; LOCK_RETRIES=4; MAX_STREAK=8; REPORT=1; DRY=0
OUT=""; WANT=(); EXTRA=()
while [ $# -gt 0 ]; do
  case "$1" in
    --force) FORCE=1 ;;
    --langs) LANGS="${2:?--langs 要一个值}"; shift ;;
    --themes) THEMES="${2:?--themes 要一个值}"; shift ;;
    --udid) UDID_ARG="${2:?--udid 要一个值}"; shift ;;
    --wait) WAIT="${2:?--wait 要一个值}"; shift ;;
    --statusbar) STATUSBAR=1 ;;
    --hang-limit) HANG_LIMIT="${2:?}"; shift ;;
    --no-reboot) REBOOT=0 ;;
    --lock-retries) LOCK_RETRIES="${2:?}"; shift ;;
    --max-fail-streak) MAX_STREAK="${2:?}"; shift ;;
    --no-report) REPORT=0 ;;
    --dry-run) DRY=1 ;;
    -h|--help) usage; exit 0 ;;
    --) shift; EXTRA=("$@"); break ;;
    -*) echo "shoot-all: 不认识的选项 $1（--help 看用法）"; exit 2 ;;
    *) if [ -z "$OUT" ]; then OUT="$1"; else WANT+=("$1"); fi ;;
  esac
  shift
done
if [ -z "$OUT" ]; then usage; exit 2; fi
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
if [ -z "$HANG_LIMIT" ]; then HANG_LIMIT=$(( ${WAIT:-9} + 90 )); [ "$HANG_LIMIT" -ge 120 ] || HANG_LIMIT=120; fi

# ---------- 要拍哪些 id ----------
if [ ! -f "$SCREENS_HTML" ]; then echo "shoot-all: 找不到 $SCREENS_HTML"; exit 2; fi
ALL_IDS=$(grep -o "S\.push(\['[^']*'" "$SCREENS_HTML" | sed "s/^S\.push(\['//; s/'\$//" | grep -v -- '-ia$')
# 不做的屏（not-built.tsv：<id><TAB><原因>，# 开头是注释）：不点名时不拍
NOT_BUILT_TSV="$HERE/not-built.tsv"
NOT_BUILT=""
if [ -f "$NOT_BUILT_TSV" ]; then NOT_BUILT=$(awk -F'\t' '!/^#/ && NF >= 1 && $1 != "" { print $1 }' "$NOT_BUILT_TSV"); fi
is_not_built() { local x; for x in $NOT_BUILT; do [ "$x" = "$1" ] && return 0; done; return 1; }
IDS=()
add_id() {  # 去重、保持顺序
  local x
  for x in ${IDS[@]+"${IDS[@]}"}; do [ "$x" = "$1" ] && return 0; done
  IDS+=("$1")
}
N_SKIPPED_NOT_BUILT=0; N_SKIPPED_DUO=0
if [ ${#WANT[@]} -eq 0 ]; then
  for id in $ALL_IDS; do
    # iPhone Duo 的屏（id 带 -duo-）先去掉，不靠 not-built.tsv（那张表里的 Duo 行只是让 compare / matrix 不把它们算进 iPhone 的合计）
    case "$id" in *-duo-*) N_SKIPPED_DUO=$((N_SKIPPED_DUO+1)); continue ;; esac
    if is_not_built "$id"; then N_SKIPPED_NOT_BUILT=$((N_SKIPPED_NOT_BUILT+1)); continue; fi
    add_id "$id"
  done
  [ $N_SKIPPED_DUO -gt 0 ] && echo "shoot-all: iPhone Duo 的屏 $N_SKIPPED_DUO 个不在这台拍（在 Duo 那台上拍：scripts/v7/duo/duo-shoot-all.sh）"
  [ $N_SKIPPED_NOT_BUILT -gt 0 ] && echo "shoot-all: 不做的屏 $N_SKIPPED_NOT_BUILT 个不拍（scripts/v7/shots/not-built.tsv）"
else
  for w in "${WANT[@]}"; do
    hit=0
    for id in $ALL_IDS; do
      if [ "$id" = "$w" ]; then add_id "$id"; hit=1; fi
    done
    if [ $hit -eq 0 ]; then
      for id in $ALL_IDS; do
        case "$id" in "$w"-*) add_id "$id"; hit=1 ;; esac
      done
    fi
    if [ $hit -eq 0 ]; then
      echo "shoot-all: 「${w}」稿图里没有，原样拍（报告里只有实拍、不对照）"
      add_id "$w"
    fi
  done
  # 点名了 Duo 的屏：照拍（契约只说「不给屏号时」过滤），但 iPhone 上拍出来的不算数
  DUO_NAMED=""
  for id in ${IDS[@]+"${IDS[@]}"}; do case "$id" in *-duo-*) DUO_NAMED="$DUO_NAMED $id" ;; esac; done
  [ -n "$DUO_NAMED" ] && echo "shoot-all: ⚠️ 点名的屏里有 iPhone Duo 的屏（$DUO_NAMED ）：这是 Duo 的屏，iPhone 上拍出来的不算数（Duo 的屏在 Duo 那台上拍：scripts/v7/duo/duo-shoot-all.sh）"
fi
LANG_LIST=$(echo "$LANGS" | tr ',' ' '); THEME_LIST=$(echo "$THEMES" | tr ',' ' ')
for l in $LANG_LIST; do case "$l" in zh|en) ;; *) echo "shoot-all: 语言只认 zh / en：$l"; exit 2 ;; esac; done
for t in $THEME_LIST; do case "$t" in dark|light) ;; *) echo "shoot-all: 主题只认 dark / light：$t"; exit 2 ;; esac; done
n_l=$(echo $LANG_LIST | wc -w | tr -d ' '); n_t=$(echo $THEME_LIST | wc -w | tr -d ' ')
TOTAL=$(( ${#IDS[@]} * n_l * n_t ))
FAILED="$OUT/failed.txt"; TSV="$OUT/shots.tsv"

is_png() {  # 存在、非空、PNG 文件头
  [ -s "$1" ] || return 1
  [ "$(head -c 8 "$1" | od -An -tx1 | tr -d ' \n')" = "89504e470d0a1a0a" ]
}
unfail() {  # failed.txt 里划掉这一组合
  local tmp="$FAILED.tmp.$$"
  awk -F'\t' -v n="$1" '$1 != n' "$FAILED" > "$tmp" && mv -f "$tmp" "$FAILED"
}

# ---------- 只列清单 ----------
if [ $DRY -eq 1 ]; then
  have=0; todo=0
  for id in "${IDS[@]}"; do for lang in $LANG_LIST; do for theme in $THEME_LIST; do
    f="$OUT/$id-$lang-$theme.png"
    if [ $FORCE -eq 0 ] && is_png "$f"; then have=$((have+1)); else todo=$((todo+1)); echo "待拍 $id-$lang-$theme"; fi
  done; done; done
  echo "shoot-all: ${#IDS[@]} 屏 × $n_l 语言 × $n_t 主题 = $TOTAL 组合；已有 ${have}、待拍 ${todo}（--dry-run，什么都没拍）"
  exit 0
fi

# ---------- 跑之前的检查 ----------
if [ ! -f "$SHOT" ]; then echo "shoot-all: 找不到 $SHOT"; exit 2; fi
if [ ! -d "$APP" ]; then echo "shoot-all: 找不到 $APP —— 先在 $REPO 跑 bash scripts/v7/build-check.sh"; exit 3; fi
if [ "$UDID_ARG" = "default" ]; then UDID=$(v7_sim_pick) || exit 2; else UDID="$UDID_ARG"; fi
# 锁按机器编号算，和 shot.sh 对同一个编号（我们传给它的就是这里解析后的 UDID）算出的一致；看门狗、sim_reboot、让一让都用它。
SIMLOCK="${V7_SIM_LOCK:-$(v7_sim_lock "$UDID")}"   # V7_SIM_LOCK 只给自测换假锁用
sim_list() {  # V7_SIM_LIST_FILE：只给自测用，拿这个文件的内容代替 xcrun simctl list devices（自测一次 xcrun 都不调）
  if [ -n "${V7_SIM_LIST_FILE:-}" ]; then cat "$V7_SIM_LIST_FILE"; else xcrun simctl list devices 2>/dev/null; fi
}
SIM_LINE=$(sim_list | grep -F "$UDID" | head -1 | sed 's/^ *//')
if [ -z "$SIM_LINE" ]; then echo "shoot-all: 模拟器 $UDID 不存在"; exit 3; fi
# 两台机器的图不许混进一个目录：上一趟（run-info.txt 最后一条 sim: 里的 UUID）和这一趟不是同一台（不分大小写）、又没加 --force ⇒ 在写任何东西之前就退。
UUID_RE='[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}'
SIM_NOW=$(printf '%s\n' "$SIM_LINE" | grep -oE "$UUID_RE" | head -1); SIM_NOW=${SIM_NOW:-$UDID}
SIM_PREV=""
if [ -f "$OUT/run-info.txt" ]; then SIM_PREV=$(grep '^sim: ' "$OUT/run-info.txt" | tail -1 | grep -oE "$UUID_RE" | head -1); fi
if [ $FORCE -eq 0 ] && [ -n "$SIM_PREV" ] && [ -n "$SIM_NOW" ] \
   && [ "$(printf '%s' "$SIM_PREV" | tr '[:lower:]' '[:upper:]')" != "$(printf '%s' "$SIM_NOW" | tr '[:lower:]' '[:upper:]')" ]; then
  echo "shoot-all: $OUT 里上一趟拍的是另一台模拟器（上一趟 ${SIM_PREV}，这一趟 ${SIM_NOW}），两台的图混在一个目录里分不清。"
  echo "shoot-all: 换一个输出目录，或加 --force 全部重拍（什么都没写）"
  exit 2
fi
# App 比最后一次改 App 源码的提交还旧 ⇒ 拍的是旧包（合流后忘了 build-check）。只警告不拦：工作区里没提交的改动它看不见。
APP_T=$(stat -f '%m' "$APP"); SRC_T=$(git -C "$REPO" log -1 --format=%ct -- finance PayLogWidget 2>/dev/null)
STALE=""
if [ -n "$SRC_T" ] && [ "$APP_T" -lt "$SRC_T" ]; then
  STALE="⚠️ App（$(date -r "$APP_T" '+%m-%d %H:%M')）比最后一个改 finance/ 的提交（$(date -r "$SRC_T" '+%m-%d %H:%M')）旧：先 bash scripts/v7/build-check.sh"
  echo "shoot-all: $STALE"
fi
mkdir -p "$OUT/.partial" || exit 2
touch "$FAILED"
[ -f "$TSV" ] || printf 'time\tname\tresult\tseconds\tnote\n' > "$TSV"
{
  echo "== $(date '+%Y-%m-%d %H:%M:%S') 开拍"
  echo "repo: $REPO @ $(git -C "$REPO" rev-parse --short HEAD 2>/dev/null) ($(git -C "$REPO" branch --show-current 2>/dev/null))"
  echo "app: $(stat -f '%Sm' -t '%Y-%m-%d %H:%M:%S' "$APP") 构建${STALE:+ $STALE}"
  echo "sim: $SIM_LINE"
  echo "scope: ${#IDS[@]} 屏 × [$LANG_LIST] × [$THEME_LIST] = ${TOTAL}；force=$FORCE wait=${WAIT:-9} hang-limit=${HANG_LIMIT}s reboot=$REBOOT extra=${EXTRA[*]+${EXTRA[*]}}"
} >> "$OUT/run-info.txt"

pin_statusbar() {
  xcrun simctl status_bar "$UDID" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --operatorName '' --batteryState charged --batteryLevel 100 >/dev/null 2>&1
}
SB_RESTORE=0
if [ $STATUSBAR -eq 1 ]; then
  if ! xcrun simctl status_bar "$UDID" list 2>/dev/null | grep -q -i -E 'time|battery|network|bars'; then SB_RESTORE=1; fi
  pin_statusbar && echo "shoot-all: 状态栏已钉成 9:41（跑完$( [ $SB_RESTORE -eq 1 ] && echo ' clear' || echo '保留原来的覆盖')）"
fi
finish() {
  if [ $SB_RESTORE -eq 1 ]; then xcrun simctl status_bar "$UDID" clear >/dev/null 2>&1; fi
  rm -rf "$OUT/.partial"
}
trap finish EXIT
CUR_SPID=""
# 后台的 shot.sh 收不到终端的 Ctrl-C（非交互 bash 里 & 起的子进程忽略 SIGINT），这里替它发 TERM：它的 trap 会放锁
on_interrupt() {
  echo; echo "shoot-all: 被打断（已拍的都留着，原命令再跑一遍从断点接着拍）"
  [ -n "$CUR_SPID" ] && kill "$CUR_SPID" 2>/dev/null
  echo "== $(date '+%Y-%m-%d %H:%M:%S') 被打断：ok=${ok:-0} skip=${skip:-0} fail=${fail:-0} reboot=${REBOOTS:-0}" >> "$OUT/run-info.txt"
  exit 130
}
trap on_interrupt INT TERM

# ---------- 一张：后台跑 shot.sh + 看门狗 ----------
# 出参：SHOT_CODE、SHOT_LOG、SHOT_HUNG（1 = 看门狗动过手）
run_shot() {  # <name> <id> <lang> <theme> <tmp.png> <到达时刻>
  local logf="$OUT/.partial/$1.log" spid held=0 killed=0 owner
  rm -f "$logf"
  (
    if [ -n "$WAIT" ]; then export V7_SHOT_WAIT="$WAIT"; fi
    export V7_SHOT_QUEUE_SINCE="$6"   # 只在这个子 shell 里：shot.sh 等锁超时后重排时票名沿用它，保住原来的位置
    exec bash "$SHOT" "$UDID" "$2" "$3" "$4" "$5" ${EXTRA[@]+"${EXTRA[@]}"}
  ) > "$logf" 2>&1 &
  spid=$!; CUR_SPID=$spid
  while kill -0 "$spid" 2>/dev/null; do
    sleep 2
    owner=$(cut -d' ' -f1 "$SIMLOCK/owner" 2>/dev/null)
    if [ "$owner" = "$spid" ]; then held=$((held+2)); else held=0; fi
    if [ $killed -eq 0 ] && [ $held -ge "$HANG_LIMIT" ]; then
      killed=1
      echo "shoot-all: $1 拿着锁 ${held}s 还没完，看门狗杀掉它卡住的 simctl"
      pkill -P "$spid" 2>/dev/null
    elif [ $killed -eq 1 ] && [ $held -ge $((HANG_LIMIT + 30)) ]; then
      killed=2   # shot.sh 自己也不退：硬杀，替它放锁（SIGKILL 不走它的 trap）
      pkill -9 -P "$spid" 2>/dev/null; kill -9 "$spid" 2>/dev/null
      [ "$(cut -d' ' -f1 "$SIMLOCK/owner" 2>/dev/null)" = "$spid" ] && rm -rf "$SIMLOCK"
    fi
  done
  wait "$spid"; SHOT_CODE=$?; CUR_SPID=""
  SHOT_LOG=$(cat "$logf" 2>/dev/null); rm -f "$logf"
  SHOT_HUNG=$([ $killed -gt 0 ] && echo 1 || echo 0)
}

# 失败原因（人话）
explain() {  # <code> <hung> <log>
  local last
  last=$(printf '%s' "$3" | grep -v '^$' | tail -1 | tr '\t\n' '  ')
  if [ "$2" = "1" ]; then echo "卡住 ${HANG_LIMIT}s 被看门狗杀掉（模拟器可能要重启）：$last"; return; fi
  case "$1" in
    0) echo "shot.sh 没报错但没出图：$last" ;;
    3) if printf '%s' "$3" | grep -q '^shot: /'; then echo "截到了图，但 terminate 说 App 已不在（闪退 / 没起来，图作废；看 ~/Library/Logs/DiagnosticReports/smart tally-*.ips）"
       else echo "$last"; fi ;;
    4) echo "装不上 App：$last" ;;
    5) echo "起不来 App（simctl launch）：$last" ;;
    6) echo "等锁超时：$last" ;;
    *) echo "exit $1：$last" ;;
  esac
}

# 让一让：锁是 mkdir 抢的，test.sh / shot.sh 等锁时都是每 3 秒试一次；这边一张接一张地拍，放锁后立刻又抢，
# 别的组就一直抢不到（11-09 实测：U9 / U10 连拍时这边一张等了好几分钟，反过来也一样）。
# 所以每拍完一张，看到**这把锁**的排队目录（"$SIMLOCK.queue"）里有主人还活着的票，就停下来等到锁被别人拿走（最多 25 秒，够它们 3 秒一轮抢到）。
# 只看这把锁的队：原来 pgrep 全机的 shot.sh / test.sh，别人在锁外编译、或排的是另一台机器的队，都会被误当成在等这把锁，每张白等最多 25 秒。
# 票的文件名是 <到达秒数>-<pid>（shot.sh / test.sh 放的）；名字不合格或主人已不在的忽略；别人的票只读，不删。
live_waiters() {
  local t pid sec
  for t in $(ls "$SIMLOCK.queue" 2>/dev/null); do
    pid=${t##*-}; sec=${t%-*}
    [ -n "$sec" ] && [ -n "$pid" ] || continue
    case "$sec$pid" in *[!0-9]*) continue ;; esac
    [ "$sec-$pid" = "$t" ] && [ ${#pid} -le 9 ] && [ "$pid" -gt 0 ] || continue   # 恰好 <数字>-<数字>；pid 0 会被 kill -0 当成「整个进程组」，不算
    if kill -0 "$pid" 2>/dev/null; then return 0; fi
  done
  return 1
}
yield_to_waiters() {
  local i=0 owner
  [ -n "${V7_NO_YIELD:-}" ] && return 0   # 只给 selftest.sh 用（假锁没人来拿，别白等）
  live_waiters || return 0
  while [ $i -lt 25 ]; do
    owner=$(cut -d' ' -f1 "$SIMLOCK/owner" 2>/dev/null)
    if [ -n "$owner" ]; then return 0; fi
    live_waiters || return 0
    sleep 1; i=$((i+1))
  done
}

# 限时跑一条命令（本机没有 timeout；perl alarm 到点发 SIGALRM，exit 142）
t() { perl -e 'alarm shift; exec @ARGV' "$@"; }

# 在锁里重启模拟器（和 shot.sh 同一套拿锁法）；每步都限时，CoreSimulator 自己卡死时别把锁一起挂住
REBOOTS=0
sim_reboot() {
  local waited=0 owner_pid rc
  while ! mkdir "$SIMLOCK" 2>/dev/null; do
    owner_pid=$(cut -d' ' -f1 "$SIMLOCK/owner" 2>/dev/null)
    if [ -n "${owner_pid:-}" ] && ! kill -0 "$owner_pid" 2>/dev/null; then rm -rf "$SIMLOCK"; continue; fi
    sleep 3; waited=$((waited+3)); if [ $waited -ge 900 ]; then return 1; fi
  done
  echo "$$ $(basename "$REPO") shoot-all 重启模拟器 $(date '+%H:%M:%S')" > "$SIMLOCK/owner"
  t 90 xcrun simctl shutdown "$UDID" >/dev/null 2>&1
  t 90 xcrun simctl boot "$UDID" >/dev/null 2>&1
  t 240 xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1; rc=$?
  bash "$REPO/scripts/v7/sim-hwkbd.sh" "$UDID" off   # 开机后关掉虚拟硬件键盘（不关就没有屏幕键盘）；坏了只打一行警告、exit 0，不影响 rc
  if [ $STATUSBAR -eq 1 ]; then pin_statusbar; fi
  rm -rf "$SIMLOCK"
  return $rc
}

# ---------- 逐张拍 ----------
k=0; ok=0; skip=0; fail=0; streak=0; shot_secs=0; shot_n=0; T0=$(date +%s)
for id in "${IDS[@]}"; do
  for lang in $LANG_LIST; do
    for theme in $THEME_LIST; do
      k=$((k+1)); name="$id-$lang-$theme"; dest="$OUT/$name.png"
      if [ $FORCE -eq 0 ] && is_png "$dest"; then
        skip=$((skip+1)); unfail "$name"
        printf '%s\t%s\tskip\t0\t\n' "$(date '+%H:%M:%S')" "$name" >> "$TSV"
        continue
      fi
      tmp="$OUT/.partial/$name.png"
      attempt=0
      while :; do
        attempt=$((attempt+1)); rm -f "$tmp"; t0=$(date +%s); tries=0
        # 到达时刻：等锁超时（exit 6）后接着排的几次都带同一个，保住原来的位置；这一次拿到过锁（不是 exit 6）、走重启重拍时，下一轮按那时的时刻重记。
        since=$t0
        while :; do
          run_shot "$name" "$id" "$lang" "$theme" "$tmp" "$since"
          if [ "$SHOT_CODE" -eq 6 ] && [ $tries -lt "$LOCK_RETRIES" ]; then
            tries=$((tries+1)); echo "shoot-all: $name 等锁 15 分钟没等到（第 $tries 次），接着排队"; continue
          fi
          break
        done
        dt=$(( $(date +%s) - t0 ))
        if [ "$SHOT_CODE" -eq 0 ] && [ "$SHOT_HUNG" = "0" ] && is_png "$tmp"; then
          mv -f "$tmp" "$dest"; ok=$((ok+1)); streak=0; unfail "$name"
          shot_secs=$((shot_secs+dt)); shot_n=$((shot_n+1))
          dims=$(sips -g pixelWidth -g pixelHeight "$dest" 2>/dev/null | awk '/pixelWidth/{w=$2} /pixelHeight/{h=$2} END{print w"x"h}')
          note=""; [ "$dims" = "1206x2622" ] || note="尺寸 ${dims}（不是 iPhone 17 Pro 的 1206x2622）"
          printf '%s\t%s\tok\t%s\t%s\n' "$(date '+%H:%M:%S')" "$name" "$dt" "$note" >> "$TSV"
          avg=$(( shot_secs / shot_n )); left=$(( TOTAL - k ))
          echo "shoot-all: [$k/$TOTAL] $name ok ${dt}s（均 ${avg}s/张；剩 $left 组合，全要拍约 $(( (left*avg + 59) / 60 )) 分）${note:+ ⚠️ $note}"
          break
        fi
        # 作废的图留一份到 rejected/（看截到的是主屏还是那一屏，判断是闪退还是被别人在锁外杀掉）
        if is_png "$tmp"; then mkdir -p "$OUT/rejected" && mv -f "$tmp" "$OUT/rejected/$name-$(date '+%H%M%S').png"; fi
        rm -f "$tmp"; streak=$((streak+1))
        reason=$(explain "$SHOT_CODE" "$SHOT_HUNG" "$SHOT_LOG")
        printf '%s\t%s\tfail\t%s\texit=%s %s\n' "$(date '+%H:%M:%S')" "$name" "$dt" "$SHOT_CODE" "$reason" >> "$TSV"
        echo "shoot-all: [$k/$TOTAL] $name 失败 exit=$SHOT_CODE —— $reason"
        # 连着两张失败、或者这一张卡死被看门狗杀了：在锁里重启模拟器，重拍这一张（一趟最多 MAX_REBOOTS 次）
        if [ $REBOOT -eq 1 ] && { [ $streak -ge 2 ] || [ "$SHOT_HUNG" = "1" ]; } && [ $REBOOTS -lt $MAX_REBOOTS ] \
           && [ $attempt -eq 1 ] && [ "$SHOT_CODE" -ne 6 ]; then
          REBOOTS=$((REBOOTS+1)); rt0=$(date +%s)
          echo "shoot-all: 连着 $streak 张失败，重启模拟器（本趟第 $REBOOTS 次）…"
          if sim_reboot; then r="ok"; else r="fail"; fi
          printf '%s\t%s\treboot\t%s\t%s\n' "$(date '+%H:%M:%S')" "$name" "$(( $(date +%s) - rt0 ))" "$r" >> "$TSV"
          echo "shoot-all: 重启 ${r}（$(( $(date +%s) - rt0 ))s），重拍 $name"
          continue
        fi
        fail=$((fail+1)); unfail "$name"
        printf '%s\t%s\t%s\t%s\n' "$name" "exit=$SHOT_CODE" "$(date '+%Y-%m-%d %H:%M:%S')" "$reason" >> "$FAILED"
        break
      done
      yield_to_waiters
      if [ "$streak" -ge "$MAX_STREAK" ]; then
        echo "shoot-all: 连着失败 $streak 张，停（看 ${FAILED}；模拟器 / 构建好了以后原命令再跑一遍接着拍）"
        break 3
      fi
    done
  done
done
mins=$(( ($(date +%s) - T0 + 59) / 60 ))
nf=$(grep -c . "$FAILED" 2>/dev/null); nf=${nf:-0}
echo "shoot-all: 完 —— 拍成 $ok · 跳过已有 $skip · 失败 $fail · 重启模拟器 $REBOOTS 次（共 $TOTAL 组合，用时约 $mins 分）；failed.txt 现有 $nf 行$([ "$nf" -gt 0 ] && echo '（原命令再跑一遍只补拍缺的）')"
echo "== $(date '+%Y-%m-%d %H:%M:%S') 收工：ok=$ok skip=$skip fail=$fail reboot=${REBOOTS}（约 $mins 分；平均 $([ $shot_n -gt 0 ] && echo $((shot_secs / shot_n)) || echo -)s/张）" >> "$OUT/run-info.txt"

# ---------- 对照报告 + 屏幕矩阵 ----------
if [ $REPORT -eq 1 ]; then
  python3 -I "$HERE/compare.py" "$OUT" "$MOCKUPS" "$OUT/report.html" || echo "shoot-all: compare.py 失败（exit $?）"
  if [ -f "$OUT/summary.json" ]; then
    python3 -I "$HERE/matrix.py" "$OUT/summary.json" || echo "shoot-all: matrix.py 失败（exit $?）"
  fi
fi
[ "$fail" -eq 0 ]
