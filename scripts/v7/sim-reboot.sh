#!/bin/bash
# v7 · 在那台模拟器自己的锁里重启它：默认是共享机（scripts/v7/sim.env）；设了 V7_SIM_OVERRIDE（第二台模拟器）就是那台、拿它自己的锁。
# 用法：bash scripts/v7/sim-reboot.sh
# 什么时候用：界面测试整批红、日志里是 kAXErrorAPIDisabled（模拟器的无障碍接口坏了，2026-11-12 撞过：连已知是好的那一类也红），
#   或者整套单测刚跑完紧接着要跑界面测试（最终门第 4 步开头会调一次）。重启之后那一类 7 / 7 过。
# 拿锁的办法和 scripts/v7/shots/shoot-all.sh 的 sim_reboot 一样：mkdir 那台机器的锁（共享机 /tmp/v7-sim.lock；别的机器 /tmp/v7-sim-<UDID 大写>.lock，
#   算法见 sim.env 的 v7_sim_lock），主人不在了的锁直接清掉；最多等 40 分钟。
# ⚠️ 它不排 test.sh 的先来后到队（直接抢锁）：别在几路 agent 同时排队的时候拿它插队，那时候让排着的先跑完。
# 本机没有 timeout：限时用 perl 的 alarm（到点 SIGALRM，exit 142）。
set -u
cd "$(dirname "$0")/../.." || exit 2
# shellcheck source=sim.env
source scripts/v7/sim.env
V7_SIM_UDID=$(v7_sim_pick) || exit 2
LOCK=$(v7_sim_lock "$V7_SIM_UDID")
if [ -n "${V7_SIM_OVERRIDE:-}" ]; then V7_SIM_NAME="override $V7_SIM_UDID"; fi
t() { perl -e 'alarm shift; exec @ARGV' "$@"; }
waited=0
while ! mkdir "$LOCK" 2>/dev/null; do
  owner_pid=$(cut -d' ' -f1 "$LOCK/owner" 2>/dev/null)
  if [ -n "${owner_pid:-}" ] && ! kill -0 "$owner_pid" 2>/dev/null; then rm -rf "$LOCK"; continue; fi
  sleep 3; waited=$((waited+3))
  if [ $waited -ge 2400 ]; then echo "sim-reboot: 等锁 40 分钟没等到（$(cat "$LOCK/owner" 2>/dev/null)），放弃"; exit 6; fi
done
echo "$$ sim-reboot $(date '+%H:%M:%S')" > "$LOCK/owner"
trap 'rm -rf "$LOCK"' EXIT
echo "sim-reboot: 拿到锁（等了 ${waited}s），重启 $V7_SIM_NAME $(date '+%H:%M:%S')"
t 90 xcrun simctl shutdown "$V7_SIM_UDID" >/dev/null 2>&1; echo "sim-reboot: shutdown rc=$?"
t 90 xcrun simctl boot "$V7_SIM_UDID" >/dev/null 2>&1; echo "sim-reboot: boot rc=$?"
t 240 xcrun simctl bootstatus "$V7_SIM_UDID" -b >/dev/null 2>&1; rc=$?
echo "sim-reboot: bootstatus rc=$rc $(date '+%H:%M:%S')"
# 开机后关掉 CoreSimulator 挂上的虚拟硬件键盘（不关就没有屏幕键盘；原因见 sim-hwkbd.sh）。它坏了只打一行警告、exit 0，不改这个脚本的退出码（仍是 bootstatus 的）
bash scripts/v7/sim-hwkbd.sh "$V7_SIM_UDID" off
exit $rc
