#!/bin/bash
# duo-lib.sh —— iPhone Duo 模拟器的姿态控制（D0）。duo-pose.sh / duo-shot.sh 都 source 它，别单独跑。
#
# 开合 / 半开 / 转向走 Device Hub 窗口里设备下面那一排钮（Apple 文档「Interacting with your app in Device Hub」写的那条路），
# 由 duo-hub（同目录 duo-hub.swift，macOS 无障碍接口 AXPress）在后台按，不抢前台、不动鼠标。读回：
#   姿态 = duo-hub pose（哪颗姿态钮亮着）；哪块屏在用 = devicectl device info displays；朝向 = devicectl device orientation get。
# 2026-11-13 实测的几件事（FACTS.md §6–§7）：
#   · 「Rotate Right」每按一下设备顺时针转 90°：portrait → landscapeRight → portraitUpsideDown → landscapeLeft → portrait；
#     连按太快会丢（转的动画没完），所以一下一下按、每下等 2 秒再读。
#   · Device Hub 开着时 `devicectl device orientation set` 报成功、几秒后又回到 Device Hub 那边的朝向（它一直在推姿态数据），所以不用它。
#   · 屏幕锁着、或 Device Hub 的窗口在台前调度侧栏里时，AX 摸不到窗口 → 这里返回 9，别去把 Device Hub 叫到前台。

DUO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=duo.env
source "$DUO_DIR/duo.env"
DUO_LOCK="${V7_DUO_LOCK:-/tmp/v7-duo-sim.lock}"   # 只管 Duo 这一台；和 /tmp/v7-sim.lock（iPhone 17 Pro 那台）分开。V7_DUO_LOCK 只给自测换临时锁用（duo-selftest.sh），平时别设
DUO_HUB_BIN="$HOME/Library/Caches/v7-duo/duo-hub"
# 最后一次由脚本摆成功的姿态（"Closed" / "Partially Open" / "Open"）。只在摸不到 Device Hub 时拿来区分「打开」和「半开」
# （两者都是内屏在用，devicectl 分不出来）；人在 Device Hub 里手动按过就不准了，所以用到它时脚本会印一句提醒。
DUO_POSE_STATE=/tmp/v7-duo-pose.state

# 每条外部命令都限时：本机没有 timeout，用 perl 的 alarm（到点 SIGALRM，exit 142）
duo_t() { perl -e 'alarm shift; exec @ARGV' "$@"; }

# 要用到 Duo 那台模拟器的脚本先调它：duo.env 按名字没找到 / 同名不止一台时 DUO_SIM_UDID 是空的，空编号往下走会悄悄变成「对任何设备都成立」
# （例如 `grep -qF ""` 恒真、`devicectl --device ""` 读不出东西被当成「没有屏在用」）。有编号 ⇒ return 0；空 ⇒ 往 stderr 印原因、return 13（= duo-shot.sh 的「模拟器没有 / 没起来」）。
duo_need_sim() {
  [ -n "${DUO_SIM_UDID:-}" ] && return 0
  if [ -n "${DUO_SIM_DUPES:-}" ]; then
    echo "duo: 这台机器上有不止一台叫「${DUO_SIM_NAME}」的模拟器（${DUO_SIM_DUPES}），用 V7_DUO_SIM_UDID=<编号> 指定一台（或删掉多余的）再重跑。" >&2
  else
    echo "duo: 这台机器上没有叫「${DUO_SIM_NAME}」的可用模拟器（xcrun simctl list devices 里找不到）：先建一台（Xcode 的 Devices and Simulators 里选 iPhone Duo），或用 V7_DUO_SIM_UDID=<编号> 指定。" >&2
  fi
  return 13
}

# 拿锁（$1 = 谁在用，写进 owner）。主人进程不在了的锁直接清；建了目录却没写 owner 超过 1 分钟的也清。最多等 15 分钟。
# 嵌套（G1-7 后修）：拿到锁的进程把自己的 PID 导出在 DUO_LOCK_HELD（不是 1）。子进程（例如批量脚本一张一张调 duo-shot.sh）进来先核对：
#   DUO_LOCK_HELD 有值 + 锁目录在 + 锁目录里 owner 文件第一列等于它 + 那个 PID 还活着 ⇒ 确是父进程在持锁，直接返回 0、不设 trap；
#   核对不上（例如从无关环境继承来一个 DUO_LOCK_HELD=1）一律当没有锁，照常去拿。
# 释放：只有自己拿到锁的进程（DUO_LOCK_MINE=1，不 export，不会传给子进程）退出时才删锁目录；duo-shot.sh 换 trap 时也照这条。
duo_lock() {
  local waited=0 owner held
  if [ -n "${DUO_LOCK_HELD:-}" ] && [ -d "$DUO_LOCK" ]; then
    held=$(cut -d' ' -f1 "$DUO_LOCK/owner" 2>/dev/null)
    if [ "$held" = "$DUO_LOCK_HELD" ] && kill -0 "$held" 2>/dev/null; then
      # 锁是父进程拿的就让本进程的 EXIT 别删；就是本进程自己拿的（同一进程里再进一次）则保持原样
      [ "$held" = "$$" ] || { DUO_LOCK_MINE=0; export -n DUO_LOCK_MINE; }
      return 0
    fi
  fi
  DUO_LOCK_MINE=0; export -n DUO_LOCK_MINE   # 先清掉可能从环境继承来的值；拿到锁之后才置 1
  while ! mkdir "$DUO_LOCK" 2>/dev/null; do
    owner=$(cut -d' ' -f1 "$DUO_LOCK/owner" 2>/dev/null)
    if [ -n "$owner" ] && ! kill -0 "$owner" 2>/dev/null; then rm -rf "$DUO_LOCK"; continue; fi
    if [ -z "$owner" ] && [ -n "$(find "$DUO_LOCK" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then rm -rf "$DUO_LOCK"; continue; fi
    sleep 2; waited=$((waited + 2))
    if [ $waited -ge 900 ]; then echo "duo: 等锁 15 分钟没等到（$(cat "$DUO_LOCK/owner" 2>/dev/null)）" >&2; return 1; fi
  done
  echo "$$ $1 $(date '+%H:%M:%S')" > "$DUO_LOCK/owner"
  DUO_LOCK_MINE=1                             # 不 export
  export DUO_LOCK_HELD=$$
  trap 'if [ "${DUO_LOCK_MINE:-}" = "1" ]; then rm -rf "$DUO_LOCK"; fi' EXIT
}

# duo-hub 子命令透传；没编过或源文件更新了就先编（编到 ~/Library/Caches/v7-duo/，不进仓库）
duo_hub() {
  local src="$DUO_DIR/duo-hub.swift"
  if [ ! -x "$DUO_HUB_BIN" ] || [ "$src" -nt "$DUO_HUB_BIN" ]; then
    mkdir -p "$(dirname "$DUO_HUB_BIN")"
    duo_t 300 swiftc -O -o "$DUO_HUB_BIN" "$src" >/dev/null 2>&1 || { echo "duo: duo-hub 编译失败" >&2; return 70; }
  fi
  duo_t 30 "$DUO_HUB_BIN" "$@"
}

# 哪块屏在用：outer（外屏 LCD）/ inner（内屏 LCD-1）/ none
duo_active_display() {
  local out
  out=$(duo_t 20 xcrun devicectl device info displays --device "$DUO_SIM_UDID" 2>/dev/null) || { echo none; return; }
  if echo "$out" | grep -q "LCD-1 (active)"; then echo inner
  elif echo "$out" | grep -q "LCD (primary) (active)"; then echo outer
  else echo none; fi
}

# 设备朝向：portrait / landscapeLeft / landscapeRight / portraitUpsideDown（读不到印空）
duo_orientation() {
  duo_t 20 xcrun devicectl device orientation get --device "$DUO_SIM_UDID" 2>/dev/null | sed -n 's/^Current Device Orientation: //p' | tail -1
}

duo_status() {
  local hub pose
  if duo_hub check >/dev/null 2>&1; then hub=ok; pose=$(duo_hub pose 2>/dev/null); else hub=unreachable; pose=unknown; fi
  echo "hub=$hub pose=${pose:-unknown} active=$(duo_active_display) orientation=$(duo_orientation)"
}

# ---------- 不按钮的读法（--no-pose / V7_DUO_NO_POSE=1 用；2026-12-10 加）----------
# 只读 devicectl（哪块屏在用、设备朝向），一次 duo-hub 都不调：不查 Device Hub 在不在、不读姿态钮、不按任何钮。
# devicectl 只分得出「外屏 / 内屏」和「竖 / 横」，分不出内屏的「打开」和「半开」，也认不出分屏，所以只认下面三种：
#   外屏 + 竖着 → out；内屏 + 竖着 → in-land（内屏横着用）；内屏 + landscapeLeft → in-port（内屏竖着用）；别的（含读不到）→ unknown。
duo_pose_readonly() {
  case "$(duo_active_display):$(duo_orientation)" in
    outer:portrait) echo out ;;
    inner:portrait) echo in-land ;;
    inner:landscapeLeft) echo in-port ;;
    *) echo unknown ;;
  esac
}
duo_status_readonly() { echo "active=$(duo_active_display) orientation=$(duo_orientation)（只读 devicectl，没碰 Device Hub）"; }

# 转到某个朝向（$1）。返回 0 到了；9 摸不到 Device Hub；10 转了 5 下还没到。
# 按钮失败时先等一下再按一次，第二次还失败才算摸不到（11-16 实测：合上之后紧接着转向，第一下按钮失败）。
duo_set_orientation() {
  local want=$1 i
  for i in 1 2 3 4 5; do
    [ "$(duo_orientation)" = "$want" ] && return 0
    if ! duo_hub press "Rotate Right" >/dev/null 2>&1; then
      sleep 2
      duo_hub press "Rotate Right" >/dev/null 2>&1 || return 9
    fi
    sleep 2
  done
  [ "$(duo_orientation)" = "$want" ] && return 0
  return 10
}

# 摆姿态（$1 = closed / open / half）。返回 0 到了；2 参数；9 摸不到 Device Hub；10 按了但屏 / 姿态钮没变过去。
duo_set_pose() {
  local btn want i
  case "$1" in
    closed) btn="Closed"; want=outer ;;
    open) btn="Open"; want=inner ;;
    half) btn="Partially Open"; want=inner ;;
    *) return 2 ;;
  esac
  duo_hub check >/dev/null 2>&1 || return 9
  if [ "$(duo_hub pose 2>/dev/null)" != "$btn" ]; then
    duo_hub press "$btn" >/dev/null 2>&1 || return 9
    sleep 1
  fi
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    [ "$(duo_active_display)" = "$want" ] && break
    sleep 1
  done
  [ "$(duo_active_display)" = "$want" ] || return 10
  [ "$(duo_hub pose 2>/dev/null)" = "$btn" ] || return 10
  echo "$btn" > "$DUO_POSE_STATE"
  sleep 2   # 铰链动画落定 + 系统换屏（探针实测：合 → 开约 0.7 秒落定，开 → 半开约 0.6 秒）
  return 0
}

# 摸不到 Device Hub 时的退路：现在的样子是不是已经就是要的（$1 姿态 closed/open/half，$2 朝向）。
# 合上看「外屏在用」；打开 / 半开看「内屏在用」+ 上一次脚本摆成功的记录（DUO_POSE_STATE）。返回 0 = 已经是了。
duo_already() {
  local btn want
  case "$1" in
    closed) btn="Closed"; want=outer ;;
    open) btn="Open"; want=inner ;;
    half) btn="Partially Open"; want=inner ;;
    *) return 2 ;;
  esac
  [ "$(duo_active_display)" = "$want" ] || return 1
  [ "$(duo_orientation)" = "$2" ] || return 1
  if [ "$1" != "closed" ]; then [ "$(cat "$DUO_POSE_STATE" 2>/dev/null)" = "$btn" ] || return 1; fi
  return 0
}
