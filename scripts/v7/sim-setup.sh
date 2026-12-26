#!/bin/bash
# v7 · 备好测试 / 实拍用的那台模拟器（iPhone 17 Pro · iOS 27.2）。名字取自 scripts/v7/sim.env；这台机器上已经有就只印编号，没有就建一台。可重复跑；不开机。
# 用法：bash scripts/v7/sim-setup.sh      → 标准输出只有那台的编号（说明走标准错误）
# 环境变量：V7_SIM_RUNTIME 换 runtime（默认 com.apple.CoreSimulator.SimRuntime.iOS-27-2；别用 Duo 专用的那份 …iOS-27-2-iPhone19-4）。
# exit：0 有了（已有或新建）；2 进不了仓库；3 同名不止一台（不建新的）；4 runtime 不存在；5 设备类型不存在；6 建失败。
set -u
cd "$(dirname "$0")/../.." || exit 2
unset V7_SIM_SHARED_UDID   # 这里要看这台机器上的真实情况，不吃自测用的假编号
# shellcheck source=sim.env
source scripts/v7/sim.env
DEVICETYPE=com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro
RUNTIME="${V7_SIM_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-27-2}"

if [ -n "$_V7_SHARED_UDID" ]; then
  echo "sim-setup: 已有「${_V7_SHARED_NAME}」，不用建" >&2
  echo "$_V7_SHARED_UDID"
  exit 0
fi
if [ -n "$_V7_SHARED_DUPES" ]; then
  echo "sim-setup: 这台机器上有不止一台叫「${_V7_SHARED_NAME}」的模拟器（${_V7_SHARED_DUPES}），不建新的。挑一台留下、把多余的删掉（xcrun simctl delete <多余的编号>），再重跑。" >&2
  exit 3
fi

# ids_of <runtimes|devicetypes>：每行「identifier<TAB>名字」，只列可用的
ids_of() {
  xcrun simctl list "$1" -j 2>/dev/null | python3 -I -c '
import json, sys
try:
    for x in json.load(sys.stdin)[sys.argv[1]]:
        if x.get("isAvailable", True):
            print(x["identifier"] + "\t" + x.get("name", ""))
except Exception:
    pass
' "$1"
}
RT_LIST=$(ids_of runtimes)
DT_LIST=$(ids_of devicetypes)
if ! printf '%s\n' "$RT_LIST" | cut -f1 | grep -qxF "$RUNTIME"; then
  echo "sim-setup: 这台机器上没有 runtime ${RUNTIME}。可用的 runtime：" >&2
  if [ -n "$RT_LIST" ]; then printf '%s\n' "$RT_LIST" | sed 's/^/  /' >&2; else echo "  （一个都没有，xcrun / simctl 不可用？）" >&2; fi
  echo "sim-setup: 要用别的就 export V7_SIM_RUNTIME=<上面的编号> 再重跑；没有 iOS 27.2 就先在 Xcode 的 Settings → Components 里装。" >&2
  exit 4
fi
if ! printf '%s\n' "$DT_LIST" | cut -f1 | grep -qxF "$DEVICETYPE"; then
  echo "sim-setup: 这台机器上没有设备类型 ${DEVICETYPE}。可用的设备类型：" >&2
  if [ -n "$DT_LIST" ]; then printf '%s\n' "$DT_LIST" | sed 's/^/  /' >&2; else echo "  （一个都没有，xcrun / simctl 不可用？）" >&2; fi
  exit 5
fi

NEW=$(xcrun simctl create "$_V7_SHARED_NAME" "$DEVICETYPE" "$RUNTIME")
rc=$?
if [ $rc -ne 0 ] || [ -z "$NEW" ]; then
  echo "sim-setup: 建「${_V7_SHARED_NAME}」失败（simctl create exit ${rc}）：${NEW}" >&2
  exit 6
fi
echo "sim-setup: 新建了「${_V7_SHARED_NAME}」（${DEVICETYPE} · ${RUNTIME}），没开机" >&2
echo "$NEW"
