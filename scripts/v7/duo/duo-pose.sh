#!/bin/bash
# iPhone Duo 模拟器的姿态：读 / 摆（D0）。走 Device Hub 的姿态钮（后台按，不抢前台），细节见 duo-lib.sh 文件头。
# 用法：bash scripts/v7/duo/duo-pose.sh status
#         → hub=ok|unreachable pose=Closed|Partially Open|Open|unknown active=outer|inner|none orientation=portrait|landscapeLeft|…
#       bash scripts/v7/duo/duo-pose.sh set <closed|open|half> [portrait|landscapeLeft|landscapeRight|portraitUpsideDown]
#         → 先摆开合，再转朝向；成了印一行 status
# exit：0 成；2 参数；6 等锁 15 分钟；9 摸不到 Device Hub 的窗口（屏幕锁着 / 窗口在台前调度侧栏里）；10 按了没变过去；
#       13 找不到那台 iPhone Duo 模拟器（duo.env 按名字找；同名不止一台时用 V7_DUO_SIM_UDID=<编号> 指定）；70 duo-hub 编不出来
set -u
# shellcheck source=duo-lib.sh
source "$(dirname "$0")/duo-lib.sh"
case "${1:-}" in
  status)
    duo_need_sim || exit $?
    duo_status
    ;;
  set)
    [ -n "${2:-}" ] || { echo "用法：duo-pose.sh set <closed|open|half> [朝向]"; exit 2; }
    duo_need_sim || exit $?
    duo_lock "pose" || exit 6
    duo_set_pose "$2"; rc=$?
    if [ $rc -ne 0 ]; then echo "duo-pose: 摆 $2 失败 rc=${rc}（$(duo_status)）"; exit $rc; fi
    if [ -n "${3:-}" ]; then
      duo_set_orientation "$3"; rc=$?
      if [ $rc -ne 0 ]; then echo "duo-pose: 转到 $3 失败 rc=${rc}（$(duo_status)）"; exit $rc; fi
    fi
    duo_status
    ;;
  *)
    echo "用法：duo-pose.sh status | set <closed|open|half> [portrait|landscapeLeft|landscapeRight|portraitUpsideDown]"
    exit 2
    ;;
esac
