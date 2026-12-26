#!/bin/bash
# iPhone Duo 实拍一屏（D0）：摆姿态 → 装 App → 按 mockup id 启动 → 等 → 看 App 还在不在 → 截那一块屏。启动参数、限时、闪退判断照 scripts/v7/shot.sh。
# 用法：bash scripts/v7/duo/duo-shot.sh <姿态> <屏 id> <zh|en> <dark|light> <out.png> [额外启动参数…]
#       bash scripts/v7/duo/duo-shot.sh current <out.png>      只截当前画面（不重装、不重启、不摆姿态；见下面 current 一段）
#   姿态        摆法（Device Hub 姿态钮 + 朝向）              截哪块        出图（人看到的朝向，px）
#   out         合上 · 设备竖着                               外屏 --display=1   1398 × 2034
#   in-land     打开平放 · 设备竖着（内屏横着用）              内屏 --display=3   2853 × 2007
#   in-port     打开 · 设备横着 landscapeLeft（内屏竖着用）    内屏               2007 × 2853
#   half        半开（Device Hub「Partially Open」，128.6°）· 设备竖着   内屏    2853 × 2007
#   half-port   半开 · 设备横着 landscapeLeft（稿图 165 那种立着）       内屏    2007 × 2853
#   split-left  打开平放 + 分屏、我们在左半边（右半边盖「另一个 App」占位）   内屏   2853 × 2007（整块内屏）
#   split-right 同上、我们在右半边（左半边盖占位）
#     分屏的做法：拖 home 条做不了（D0-NOTES §2），改由 App 自己要第二个窗口场景（调试参数 `-v7DuoProbeNewScene prominent`，
#     系统把两个场景并排摆），再给另一半盖占位（`-v7DuoProbeCover left|right`）；成没成看 App 写的 Documents/duo-split.json。
#     ⚠️ 只在装了 D0 探针接线（AppDelegate 那一行，D0-NOTES §⑥）的调试构建上有效；没接 = exit 12。
#     ⚠️ 从 G1-7（用户裁定「只开一个窗口」）起默认构建不支持多窗口（Info.plist 里 UIApplicationSupportsMultipleScenes = false），
#        App 自己要第二个窗口这条退路在默认构建上会失败（exit 12）。要拍分屏得用一份「多窗口打开」的变体构建，
#        用 V7_DD_OVERRIDE 指过去（变体怎么编见 docs/v7/duo/CONTRACT.md）。
#   屏 id / 语言 / 主题 / 额外启动参数照 shot.sh（`-v7Fixture mockup -v7Screen <id> -v7Lang … -v7Theme … -v7Now 2026-11-24T09:41:00`）。
#   额外参数里有 `-v7DuoProbe 1` 时，截完把探针的 Documents/duo-probe.jsonl 拷到 <out 去掉 .png>.jsonl。
# ⚠️ 脚本开头那条 `simctl bootstatus -b` 在 Duo 那台没开机时会把它开起来（用完要关机，磁盘紧）。
# 环境变量：V7_SHOT_WAIT（启动后等几秒，默认 9）、V7_DD_OVERRIDE（同 shot.sh）、DUO_STATUS_TIME（状态栏时间，默认 9:41；给空串 = 不钉）、V7_DUO_SIM_UDID（手动指定 Duo 模拟器编号；不设 = 按名字「iPhone Duo」找）、
#   V7_DUO_NO_POSE_TRIES（--no-pose 下读不出姿态时重读几次、每次隔 2 秒，默认 10；只给自测调小）、
#   V7_DUO_NO_POSE=1（= duo-shoot-all.sh 的 --no-pose：**绝不按 Device Hub 的钮**。不调 duo-hub（不查窗口、不读姿态钮、不按姿态钮、不按 Rotate Right），只读 devicectl 看哪块屏在用 + 设备朝向，
#   现在不是这一屏要的姿态就 exit 15、不拍；只认 out / in-land / in-port 三种，别的姿态（half / half-port / split-*）要读姿态钮才分得清 ⇒ 也是 exit 15）。
#   不设这个变量时的老行为：Device Hub 摸得到就「姿态钮不是要的才按、朝向不是要的才按 Rotate Right」；朝向读不到（devicectl 偶尔空）也会被当成「不是要的」去按。
# exit：0 截成；2 参数 / 目录；3 没 .app；4 装不上；5 起不来；6 等锁 15 分钟；7 截图失败；8 截之前 App 已不在（闪退）；
#       9 要换姿态但摸不到 Device Hub（屏幕锁着 / 窗口在台前调度侧栏里）；10 按了姿态钮 / 转向但没变过去；11 截出来的尺寸不对（姿态没到位）；
#       15 V7_DUO_NO_POSE=1 下当前姿态不是这屏要的（或要的是 out / in-land / in-port 之外的姿态），没按任何钮；
#       12 分屏没成（duo-split.json 没写 / 没并排 / 没盖上占位；G1-7 起默认构建多半就是这一条，见上面 split-* 的说明）；13 模拟器没起来、或这台机器上按名字找不到那台 iPhone Duo（duo.env；
#       同名不止一台时用 V7_DUO_SIM_UDID=<编号> 指定；原因印在 stderr）；70 duo-hub 编不出来。失败一律不留图。
# 锁：/tmp/v7-duo-sim.lock（只管 Duo 这一台，和 shot.sh / test.sh 的 /tmp/v7-sim.lock 分开）。DUO_LOCK_HELD 存的是拿锁那个进程的 PID：
#     批量脚本先拿了锁、再一张一张调本脚本时，本脚本核对 PID 对得上就不再拿、退出时也不删锁；只有自己拿到锁的那一次才在退出时删（细节见 duo-lib.sh 的 duo_lock）。
# current（D7a；契约 §8 第 2 条：人在 Device Hub 里手动拖别的 App 进来分屏之后，截一张当前画面）：
#     拿 Duo 的锁（同上）；模拟器没开机 ⇒ 不去开它、exit 13（没东西可截）；看哪块屏在用（duo-lib 的 duo_active_display）：外屏 → --display=1、要 1398 × 2034，
#     内屏 → --display=3、要 2853 × 2007 或 2007 × 2853；我们的 App 不在跑 ⇒ exit 8；状态栏照 DUO_STATUS_TIME 钉；截到临时文件、尺寸对了再挪过去；末了印一行 duo_status。
#     ⛔ 不摆姿态、不转向、不改外观、不 terminate / install / launch、不重启任何东西。exit：0 截成；2 参数 / 目录；6 等锁；7 截图失败；8 App 不在跑；11 尺寸不对；13 模拟器没开机 / 读不到哪块屏在用 / 按名字找不到那台 iPhone Duo。
set -u
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$0")/../../.." || exit 2
# shellcheck source=duo-lib.sh
source scripts/v7/duo/duo-lib.sh
usage() { awk 'NR == 1 { next } /^#/ { print; next } { exit }' "$SELF"; }   # 整段文件头（到第一行非注释为止）

# ---------- current：只截当前画面（不重装、不重启、不摆姿态）----------
if [ "${1:-}" = "current" ]; then
  [ $# -eq 2 ] || { usage; exit 2; }
  OUT=$2
  [ -d "$(dirname "$OUT")" ] || { echo "duo-shot: 输出目录不在：$(dirname "$OUT")"; exit 2; }
  BUNDLE=mingzhouli.paylog.personal.finance
  duo_need_sim || exit $?
  U="$DUO_SIM_UDID"
  duo_lock "duo-shot current" || exit 6
  TMP="$OUT.tmp-$$.png"
  trap 'rm -f "$TMP"; if [ "${DUO_LOCK_MINE:-}" = "1" ]; then rm -rf "$DUO_LOCK"; fi' EXIT
  # 没开机就不去开它（别的姿态的实拍开头那条 bootstatus -b 会把它开起来；这里没有东西可截就直接退出）
  if ! duo_t 20 xcrun simctl list devices booted 2>/dev/null | grep -q "$U"; then
    echo "duo-shot: current：模拟器（${U}）没开机，不去开它（没有东西可截）"; exit 13
  fi
  case "$(duo_active_display)" in
    outer) DISP=1; WANT_SIZES="1398x2034" ;;
    inner) DISP=3; WANT_SIZES="2853x2007 2007x2853" ;;
    *) echo "duo-shot: current：读不到哪块屏在用（devicectl device info displays）"; exit 13 ;;
  esac
  if ! duo_t 20 xcrun simctl spawn "$U" launchctl list 2>/dev/null | awk -v b="UIKitApplication:$BUNDLE[" 'index($3, b) == 1 && $1 ~ /^[0-9]+$/ { ok = 1 } END { exit !ok }'; then
    echo "duo-shot: current：我们的 App 不在跑（${BUNDLE}），不截"; exit 8
  fi
  if [ -n "${DUO_STATUS_TIME-9:41}" ]; then duo_t 20 xcrun simctl status_bar "$U" override --time "${DUO_STATUS_TIME-9:41}" >/dev/null 2>&1; fi
  duo_t 30 xcrun simctl io "$U" screenshot --display="$DISP" "$TMP" >/dev/null 2>&1 || { echo "duo-shot: current：截图失败"; exit 7; }
  GOT_W=$(sips -g pixelWidth "$TMP" 2>/dev/null | awk '/pixelWidth/ { print $2 }')
  GOT_H=$(sips -g pixelHeight "$TMP" 2>/dev/null | awk '/pixelHeight/ { print $2 }')
  case " $WANT_SIZES " in
    *" ${GOT_W}x${GOT_H} "*) ;;
    *) echo "duo-shot: current：截出来 ${GOT_W}×${GOT_H}，--display=$DISP 应该是 ${WANT_SIZES}（$(duo_status)），不留图"; exit 11 ;;
  esac
  mv -f "$TMP" "$OUT"
  echo "duo-shot: ${OUT}（current ${GOT_W}×${GOT_H}；$(duo_status)）"
  exit 0
fi

if [ $# -lt 5 ]; then usage; exit 2; fi
POSTURE=$1; SCREEN=$2; LANG_=$3; THEME=$4; OUT=$5; shift 5
case "$LANG_" in zh|en) ;; *) echo "duo-shot: 语言只认 zh / en"; exit 2 ;; esac
case "$THEME" in dark|light) ;; *) echo "duo-shot: 主题只认 dark / light"; exit 2 ;; esac
[ -d "$(dirname "$OUT")" ] || { echo "duo-shot: 输出目录不在：$(dirname "$OUT")"; exit 2; }
SPLIT_ARGS=()
case "$POSTURE" in
  out)         POSE=closed; ORIENT=portrait;      DISPLAY=1; W=1398; H=2034 ;;
  in-land)     POSE=open;   ORIENT=portrait;      DISPLAY=3; W=2853; H=2007 ;;
  in-port)     POSE=open;   ORIENT=landscapeLeft; DISPLAY=3; W=2007; H=2853 ;;
  half)        POSE=half;   ORIENT=portrait;      DISPLAY=3; W=2853; H=2007 ;;
  half-port)   POSE=half;   ORIENT=landscapeLeft; DISPLAY=3; W=2007; H=2853 ;;
  split-left)  POSE=open;   ORIENT=portrait;      DISPLAY=3; W=2853; H=2007; SPLIT_ARGS=(-v7DuoProbeNewScene prominent -v7DuoProbeCover right) ;;
  split-right) POSE=open;   ORIENT=portrait;      DISPLAY=3; W=2853; H=2007; SPLIT_ARGS=(-v7DuoProbeNewScene prominent -v7DuoProbeCover left) ;;
  *) echo "duo-shot: 不认识的姿态 ${POSTURE}（out / in-land / in-port / half / half-port / split-left / split-right）"; exit 2 ;;
esac
APP="${V7_DD_OVERRIDE:-$HOME/Library/Developer/Xcode/DerivedData/v7-$(basename "$PWD")}/Build/Products/Debug-iphonesimulator/smart tally.app"
BUNDLE=mingzhouli.paylog.personal.finance
[ -d "$APP" ] || { echo "duo-shot: 找不到 ${APP}，先跑 scripts/v7/build-check.sh"; exit 3; }
duo_need_sim || exit $?
U="$DUO_SIM_UDID"

duo_lock "duo-shot $POSTURE $SCREEN" || exit 6
duo_t 120 xcrun simctl bootstatus "$U" -b >/dev/null 2>&1 || { echo "duo-shot: 模拟器没起来（${U}）"; exit 13; }

# 1) 姿态：摸得到 Device Hub 就摆；摸不到但现在已经是要的样子就照拍（提醒一句），否则 9
#    V7_DUO_NO_POSE=1：不碰 Device Hub（一次 duo-hub 都不调），只读 devicectl，现在不是要的姿态就 15
NO_POSE="${V7_DUO_NO_POSE:-0}"
status_str() { if [ "$NO_POSE" = "1" ]; then duo_status_readonly; else duo_status; fi; }
if [ "$NO_POSE" = "1" ]; then
  case "$POSTURE" in
    out|in-land|in-port) ;;
    *) echo "duo-shot: V7_DUO_NO_POSE=1 只认 out / in-land / in-port（$POSTURE 要分打开 / 半开 / 分屏，得读 Device Hub 的姿态钮），不拍、没按任何钮"; exit 15 ;;
  esac
  # 刚 boot 完的头十几秒 devicectl 还读不出哪块屏亮着（2026-12-10 实测：bootstatus 先报 Data Migration Failed，约 15 秒后才出 `LCD (primary) (active)`），
  # 所以读不出（unknown）时每 2 秒再读一次、最多 V7_DUO_NO_POSE_TRIES 次（默认 10 = 20 秒）；读得出但不是要的姿态就不等、直接 15。
  NOW_POSE=unknown
  for _try in $(seq 1 "${V7_DUO_NO_POSE_TRIES:-10}"); do
    NOW_POSE=$(duo_pose_readonly)
    [ "$NOW_POSE" != unknown ] && break
    sleep 2
  done
  if [ "$NOW_POSE" != "$POSTURE" ]; then
    echo "duo-shot: V7_DUO_NO_POSE=1：现在是 ${NOW_POSE}（$(duo_status_readonly)），这屏要 ${POSTURE}；不按任何钮、不拍"; exit 15
  fi
elif duo_hub check >/dev/null 2>&1; then
  duo_set_pose "$POSE"; rc=$?
  [ $rc -eq 0 ] || { echo "duo-shot: 摆 $POSE 失败 rc=${rc}（$(duo_status)）"; exit $rc; }
  duo_set_orientation "$ORIENT"; rc=$?
  [ $rc -eq 0 ] || { echo "duo-shot: 转到 $ORIENT 失败 rc=${rc}（$(duo_status)）"; exit $rc; }
elif duo_already "$POSE" "$ORIENT"; then
  echo "duo-shot: ⚠️ 摸不到 Device Hub（屏幕锁着 / 窗口不在台前调度当前组），按「屏 + 朝向 + 上次脚本摆的姿态 $(cat "$DUO_POSE_STATE" 2>/dev/null)」判断已经是 ${POSTURE}，照拍"
else
  echo "duo-shot: 要摆 $POSTURE 但摸不到 Device Hub（$(duo_status)）"; exit 9
fi

# 2) 外观 + 状态栏时间
duo_t 20 xcrun simctl ui "$U" appearance "$THEME" >/dev/null 2>&1
if [ -n "${DUO_STATUS_TIME-9:41}" ]; then duo_t 20 xcrun simctl status_bar "$U" override --time "${DUO_STATUS_TIME-9:41}" >/dev/null 2>&1; fi

# 3) 装、起（每条 simctl 都限时：shot.sh 11-09 撞过 launch 挂死）
duo_t 20 xcrun simctl terminate "$U" "$BUNDLE" >/dev/null 2>&1
duo_t 90 xcrun simctl install "$U" "$APP" || exit 4
CONTAINER=$(duo_t 20 xcrun simctl get_app_container "$U" "$BUNDLE" data 2>/dev/null)
[ -n "$CONTAINER" ] && rm -f "$CONTAINER/Documents/duo-split.json"   # 上一趟的分屏状态别骗了这一趟
duo_t 60 xcrun simctl launch "$U" "$BUNDLE" -v7Fixture mockup -v7Screen "$SCREEN" -v7Lang "$LANG_" -v7Theme "$THEME" -v7Now 2026-11-24T09:41:00 \
  ${SPLIT_ARGS[@]+"${SPLIT_ARGS[@]}"} "$@" >/dev/null || exit 5
WAIT="${V7_SHOT_WAIT:-9}"
if [ ${#SPLIT_ARGS[@]} -gt 0 ] && [ "$WAIT" -lt 13 ]; then WAIT=13; fi   # 分屏：启动 2 秒后才要第二个场景，系统摆好再等几秒
sleep "$WAIT"

# 4) 截之前看 App 还在不在（闪退了截到的是主屏）：launchctl 那一行第一列是 pid，死了是「-」
if ! duo_t 20 xcrun simctl spawn "$U" launchctl list 2>/dev/null | awk -v b="UIKitApplication:$BUNDLE[" 'index($3, b) == 1 && $1 ~ /^[0-9]+$/ { ok = 1 } END { exit !ok }'; then
  echo "duo-shot: App 不在了（闪退 / 没起来；看 ~/Library/Logs/DiagnosticReports/smart tally-*.ips），不截"; exit 8
fi
if [ ${#SPLIT_ARGS[@]} -gt 0 ]; then
  SPLIT_JSON=$(cat "$CONTAINER/Documents/duo-split.json" 2>/dev/null)
  if ! echo "$SPLIT_JSON" | grep -q '"sideBySide":true' || echo "$SPLIT_JSON" | grep -q '"coveredScene":null'; then
    echo "duo-shot: 分屏没成（duo-split.json：${SPLIT_JSON:-没写；这份构建可能没接 D0 探针}），不截。G1-7 起默认构建不支持多窗口，App 自己要第二个窗口这条退路会失败；要拍分屏得用「多窗口打开」的变体构建，用 V7_DD_OVERRIDE 指过去（见 docs/v7/duo/CONTRACT.md）"
    duo_t 20 xcrun simctl terminate "$U" "$BUNDLE" >/dev/null 2>&1; exit 12
  fi
fi

# 5) 截：先写临时文件，尺寸对了再挪过去（失败不留半张图）。simctl 出的 PNG 已经是人看到的朝向（实测：内屏横着 2853 × 2007、竖着 2007 × 2853）
TMP="$OUT.tmp-$$.png"
trap 'rm -f "$TMP"; if [ "${DUO_LOCK_MINE:-}" = "1" ]; then rm -rf "$DUO_LOCK"; fi' EXIT   # 锁只在本进程自己拿的时候才删（父进程持锁时别删它的）
duo_t 30 xcrun simctl io "$U" screenshot --display="$DISPLAY" "$TMP" >/dev/null 2>&1 || { echo "duo-shot: 截图失败"; duo_t 20 xcrun simctl terminate "$U" "$BUNDLE" >/dev/null 2>&1; exit 7; }
GOT_W=$(sips -g pixelWidth "$TMP" 2>/dev/null | awk '/pixelWidth/ { print $2 }')
GOT_H=$(sips -g pixelHeight "$TMP" 2>/dev/null | awk '/pixelHeight/ { print $2 }')
if [ "$GOT_W" != "$W" ] || [ "$GOT_H" != "$H" ]; then
  echo "duo-shot: 截出来 ${GOT_W}×${GOT_H}，$POSTURE 应该是 ${W}×${H}（姿态没到位？$(status_str)），不留图"
  duo_t 20 xcrun simctl terminate "$U" "$BUNDLE" >/dev/null 2>&1; exit 11
fi
mv -f "$TMP" "$OUT"
echo "duo-shot: ${OUT}（$POSTURE ${W}×${H}）"

# 6) 探针：拷 JSON
case " $* " in
  *" -v7DuoProbe "*)
    C=$(duo_t 20 xcrun simctl get_app_container "$U" "$BUNDLE" data 2>/dev/null)
    if [ -n "$C" ] && [ -f "$C/Documents/duo-probe.jsonl" ]; then cp "$C/Documents/duo-probe.jsonl" "${OUT%.png}.jsonl" && echo "duo-shot: ${OUT%.png}.jsonl"; else echo "duo-shot: ⚠️ 没找到探针 JSON"; fi
    ;;
esac
duo_t 20 xcrun simctl terminate "$U" "$BUNDLE" >/dev/null 2>&1
exit 0
