#!/bin/bash
# v7 · 关 / 开一台模拟器的「硬件键盘」（让屏幕键盘照常弹出来）：现编 sim-hwkbd.m，再用它调 CoreSimulator 的私有方法。
# 用法：bash scripts/v7/sim-hwkbd.sh <UDID> [off|on|info]      （默认 off；info 只读、打印机器名和状态）
# 为什么：模拟器每次开机 CoreSimulator 都往里挂一个虚拟外接键盘，iOS 就不画屏幕键盘（带键盘的图拍不出键盘、有的界面测试要碰运气）。
#   原因和证据见 docs/v7/page-map/README.md「已知的坑」里键盘那一条；源码文件头有更细的说明。
# 谁在调：开机之后的几个脚本（sim-reboot.sh、shots/shoot-all.sh 的 sim_reboot、shot.sh、test.sh、page-map/tools/shoot.sh）。必须在模拟器开机完成（bootstatus）之后调。
# 退出码：0 = 做成了，或者没做成但已经打了一行警告（⚠️ 这个工具坏了不许拖累开机 / 拍图 / 测试：编不过、找不到 clang、私有接口没了、
#   找不到机器、调用失败、超时，都只打一行中文警告然后 exit 0）；64 = 参数不对（只有这一种非 0）。
# 编译：${TMPDIR:-/tmp}/v7-sim-hwkbd/<源码 sha256 前 12 位>/hwkbd，已有就不重编（源码一变换目录）；不往仓库里放编出来的东西。编 60 秒、跑 30 秒封顶。
# 不靠 PATH 里的 xcrun（scripts/v7/shots/selftest.sh 会在 PATH 最前放假 xcrun 并核它的调用记录）：clang 用 /usr/bin/clang，Developer 目录用 /usr/bin/xcode-select -p。
# 私有 API 随 Xcode 升级可能失效；失效时这一步只会打警告，要修的话改 sim-hwkbd.m。
set -u
UDID="${1:-}"; MODE="${2:-off}"
case "$MODE" in off|on|info) ;; *) UDID="" ;; esac
if [ -z "$UDID" ] || [ $# -gt 2 ]; then
  echo "用法：bash scripts/v7/sim-hwkbd.sh <UDID> [off|on|info]（默认 off）" >&2
  exit 64
fi

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/sim-hwkbd.m"
t() { perl -e 'alarm shift; exec @ARGV' "$@"; }   # 本机没有 timeout：到点 SIGALRM，exit 142
case "$MODE" in off) WHAT="关掉硬件键盘" ;; on) WHAT="打开硬件键盘" ;; *) WHAT="读硬件键盘的状态" ;; esac

# 一行警告：把换行压成空格、截到 200 字符（字符不是字节，免得切坏中文）；然后 exit 0
warn() {
  local why
  why=$(printf '%s' "$1" | tr '\n\r' '  ' | LC_ALL=en_US.UTF-8 cut -c1-200)
  echo "sim-hwkbd: 没能${WHAT}（${why}），照常往下走；带键盘的图可能拍不出屏幕键盘" >&2
  exit 0
}

[ -f "$SRC" ] || warn "找不到源码 $SRC"
SUM=$(/usr/bin/shasum -a 256 "$SRC" 2>/dev/null | cut -c1-12)
[ -n "$SUM" ] || warn "算不出源码的 sha256"
TD="${TMPDIR:-/tmp}"; TD="${TD%/}"
DIR="$TD/v7-sim-hwkbd/$SUM"
BIN="$DIR/hwkbd"
if [ ! -x "$BIN" ]; then
  [ -x /usr/bin/clang ] || warn "找不到 /usr/bin/clang"
  mkdir -p "$DIR" 2>/dev/null || warn "建不了 $DIR"
  TMPBIN="$DIR/hwkbd.$$"
  CERR=$(t 60 /usr/bin/clang -fobjc-arc -framework Foundation -o "$TMPBIN" "$SRC" 2>&1); crc=$?
  if [ $crc -ne 0 ] || [ ! -x "$TMPBIN" ]; then
    rm -f "$TMPBIN"
    if [ $crc -eq 142 ]; then warn "编译超过 60 秒"; fi
    warn "编译失败 exit ${crc}：$(printf '%s' "$CERR" | grep -m1 -E 'error|fatal' || printf '%s' "$CERR" | head -n 1)"
  fi
  mv -f "$TMPBIN" "$BIN" 2>/dev/null || { rm -f "$TMPBIN"; warn "放不进 $BIN"; }
fi

DEVDIR=$(/usr/bin/xcode-select -p 2>/dev/null) || DEVDIR=""   # 拿不到就传空串，让它自己回落
OUTF=$(mktemp "$TD/v7-sim-hwkbd.out.XXXXXX" 2>/dev/null) || warn "建不了临时文件"
ERRF=$(mktemp "$TD/v7-sim-hwkbd.err.XXXXXX" 2>/dev/null) || { rm -f "$OUTF"; warn "建不了临时文件"; }
t 30 "$BIN" "$UDID" "$MODE" "$DEVDIR" > "$OUTF" 2> "$ERRF"; rc=$?
OUT=$(head -n 1 "$OUTF"); ERR=$(head -n 1 "$ERRF"); rm -f "$OUTF" "$ERRF"
if [ $rc -eq 0 ]; then
  echo "sim-hwkbd: $OUT"
  exit 0
fi
case $rc in
  142) warn "超过 30 秒没返回" ;;
  127) warn "起不来 $BIN" ;;
  *)   warn "exit ${rc}：${ERR:-没有说明}" ;;
esac
