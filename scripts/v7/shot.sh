#!/bin/bash
# v7 实拍一屏：装 App → 按 mockup id 启动 → 等 → 截图。模拟器是共享的，脚本自己排队（锁按 udid）。
# 用法：bash scripts/v7/shot.sh <sim-udid|default> <screen-id> <zh|en> <dark|light> <out.png> [额外启动参数…]
# exit：0 截成；2 参数 / 目录；3 没 .app；4 装不上；5 起不来；6 等锁 15 分钟；7 截图失败；8 截之前 App 已不在（闪退）
#   default = scripts/v7/sim.env 里那台共享机；设了 V7_SIM_OVERRIDE（第二台模拟器）就是那台，排它自己的锁和队（见 sim.env 的 v7_sim_pick / v7_sim_lock）。
# 环境变量（都可不设）：V7_DD_OVERRIDE 换 DerivedData；V7_SHOT_WAIT 启动后等几秒（默认 9）；
#   V7_SHOT_QUEUE_SINCE=<到达秒数>：排队的票名用这个时刻（见下面排队那一段）；V7_SHOT_LOCK_TIMEOUT=<秒>：等锁多久放弃，默认 900，只给自测用。
# 前提：已经 bash scripts/v7/build-check.sh 构建过（取同一 worktree 的 DerivedData 里的 .app）。
# 截图尺寸：iPhone 17 Pro 1206×2622 @3x；稿图是 804×1750 @2x（402×874pt），对照时按比例缩。
set -u
cd "$(dirname "$0")/../.." || exit 2
UDID=$1; SCREEN=$2; LANG_=$3; THEME=$4; OUT=$5; shift 5
# shellcheck source=sim.env
source scripts/v7/sim.env
if [ "$UDID" = "default" ]; then UDID=$(v7_sim_pick) || exit 2; fi
APP="${V7_DD_OVERRIDE:-$HOME/Library/Developer/Xcode/DerivedData/v7-$(basename "$PWD")}/Build/Products/Debug-iphonesimulator/smart tally.app"   # V7_DD_OVERRIDE：同 test.sh，全量实拍占着默认那份时用另一份
BUNDLE=mingzhouli.paylog.personal.finance
if [ ! -d "$APP" ]; then echo "shot: 找不到 ${APP}，先跑 build-check.sh"; exit 3; fi
LOCK=$(v7_sim_lock "$UDID"); waited=0   # 锁按机器：共享机（含小写 UDID / 设备名 / booted）= /tmp/v7-sim.lock，和 test.sh 同一把：截图和测试不能同时用这台模拟器（U4 撞过：拍成了别人的包）
# 2026-11-11 总控：排队改成先来后到。原来谁的 mkdir 先撞上谁拿锁，六七路并行时有一路干等了 40 分钟。
# 做法：每个等锁的进程在 "$LOCK.queue/" 里放一张票（文件名 = 到达秒数-pid）；只有最老的那张（主人还活着）才去抢锁。
# V7_SHOT_QUEUE_SINCE：等锁超时（exit 6）后接着排，票名要沿用第一次的到达时刻才保得住原来的位置：shoot-all 重排时就传这个；
#   手动重跑想保住位置，带上次超时那句话里印的到达时刻也行。只认恰好 10 位数字（首位非 0；date +%s 的位数，到 2286 年都是 10 位）且不晚于现在，
#   否则照旧用现在：票是按文件名字典序排的，位数不同（如 9-123 与 1794889041-456）会排错。
ARRIVE=$(date +%s)
case "${V7_SHOT_QUEUE_SINCE:-}" in
  [1-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]) if [ "$V7_SHOT_QUEUE_SINCE" -le "$ARRIVE" ]; then ARRIVE=$V7_SHOT_QUEUE_SINCE; fi ;;
esac
# V7_SHOT_LOCK_TIMEOUT：等锁多少秒放弃，默认 900；只给自测用（让它几秒就走到超时那条路）。
LOCK_TIMEOUT=900; LOCK_TIMEOUT_MSG="等锁 15 分钟，放弃"
case "${V7_SHOT_LOCK_TIMEOUT:-}" in ''|*[!0-9]*) ;; *) LOCK_TIMEOUT=$V7_SHOT_LOCK_TIMEOUT; LOCK_TIMEOUT_MSG="等锁 ${LOCK_TIMEOUT} 秒（V7_SHOT_LOCK_TIMEOUT），放弃" ;; esac
QUEUE="$LOCK.queue"; mkdir -p "$QUEUE"
TICKET="$QUEUE/$ARRIVE-$$"; : > "$TICKET"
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
while ! { v7_my_turn && mkdir "$LOCK" 2>/dev/null; }; do
  owner_pid=$(cut -d' ' -f1 "$LOCK/owner" 2>/dev/null)
  if [ -n "${owner_pid:-}" ] && ! kill -0 "$owner_pid" 2>/dev/null; then rm -rf "$LOCK"; continue; fi
  sleep 3; waited=$((waited+3))
  # ⚠️ 变量后面紧跟全角字符一律写 ${…}：bash 3.2 在 UTF-8 地区下会把全角字符的首字节当成变量名的一部分（set -u 下报 unbound variable、不是 exit 6）
  if [ $waited -ge $LOCK_TIMEOUT ]; then echo "shot: ${LOCK_TIMEOUT_MSG}（到达时刻 ${ARRIVE}；接着排要保住位置就带 V7_SHOT_QUEUE_SINCE=${ARRIVE}）"; exit 6; fi
done
echo "$$ $(basename "$PWD")" > "$LOCK/owner"; rm -f "$TICKET"; trap 'rm -rf "$LOCK"' EXIT
# 每条 simctl 都限时（本机没有 timeout，用 perl alarm）：11-09 07:14 simctl launch 挂死过，挂着锁所有组一起停（Q 实测）
t() { perl -e 'alarm shift; exec @ARGV' "$@"; }
t 120 xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1
bash scripts/v7/sim-hwkbd.sh "$UDID" off >/dev/null   # bootstatus -b 会顺手开机，开了就挂虚拟硬件键盘（不关就没有屏幕键盘）；已编好时 ~0.1 秒；坏了警告走 stderr、exit 0。成功那行不印（shoot-all 逐张调这里）
t 20 xcrun simctl ui "$UDID" appearance "$THEME" >/dev/null 2>&1
t 20 xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1
t 90 xcrun simctl install "$UDID" "$APP" || exit 4
t 60 xcrun simctl launch "$UDID" "$BUNDLE" -v7Fixture mockup -v7Screen "$SCREEN" -v7Lang "$LANG_" -v7Theme "$THEME" -v7Now 2026-11-24T09:41:00 "$@" >/dev/null || exit 5
sleep "${V7_SHOT_WAIT:-9}"   # 负载高时 App 8 秒还在 dyld 里（U2 实测），默认等 9 秒
# 截之前看 App 还在不在（闪退了截到的是主屏）：模拟器里 launchctl 那一行第一列是 pid，死了是「-」
if ! t 20 xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | awk -v b="UIKitApplication:$BUNDLE[" 'index($3, b) == 1 && $1 ~ /^[0-9]+$/ { ok = 1 } END { exit !ok }'; then
  echo "shot: App 不在了（闪退 / 没起来；看 ~/Library/Logs/DiagnosticReports/smart tally-*.ips），不截"; exit 8
fi
t 30 xcrun simctl io "$UDID" screenshot "$OUT" >/dev/null 2>&1 || { echo "shot: 截图失败"; t 20 xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1; exit 7; }
echo "shot: $OUT"
t 20 xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1
exit 0   # 截成了就是 0（原来 exit 是最后一条 terminate 的）
