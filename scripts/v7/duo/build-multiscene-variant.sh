#!/bin/bash
# 多窗口变体构建（D7a，契约 §8）：**只给 iPhone Duo 实拍的 163 / 236（分屏）用**，不进任何测试、不进手机实拍。
# 为什么要有它：G1-7（用户裁定「只开一个窗口」）之后默认构建的 Info.plist 里 UIApplicationSupportsMultipleScenes = false，
# duo-shot.sh 的 split-left / split-right 靠「App 自己要第二个窗口场景」摆分屏，在默认构建上会失败（exit 12）。
# 办法：命令行上把生成开关拨回 YES 另编一份（`INFOPLIST_KEY_UIApplicationSceneManifest_Generation=YES`，D0 编朝向变体时就是这样覆盖设置的），
# 工程文件（finance.xcodeproj/）和 finance/Info.plist 都不动，DerivedData 放在默认那份旁边：
#     ~/Library/Developer/Xcode/DerivedData/v7-<worktree 名>-multiscene
# 其余参数同 build-check.sh：scheme finance、Debug、generic/platform=iOS Simulator、-jobs ${V7_JOBS:-3}、CODE_SIGNING_ALLOWED=NO、-quiet。
#
# 用法：bash scripts/v7/duo/build-multiscene-variant.sh        （在 worktree 里跑；别和别的构建同时跑，机器内存紧）
# 用的人：duo-shoot-all.sh（163 / 236 设 V7_DD_OVERRIDE=<这份 DerivedData>），或手动：V7_DD_OVERRIDE=<这份> bash scripts/v7/duo/duo-shot.sh split-left 163-duo-in-split zh light <out.png>
#
# 做的事（按先后）：
#   1. 看磁盘：/System/Volumes/Data 可用 < 8 GiB ⇒ 不编、exit 3（环境变量 V7_MIN_FREE_GIB 只给自测改这个门槛）。
#   2. xcodebuild 编一份变体（失败 ⇒ exit 4）。
#   3. 用 plutil 读包里 Info.plist 的 UIApplicationSceneManifest.UIApplicationSupportsMultipleScenes：
#      读不到 ⇒ exit 5；**不是 true ⇒ exit 6 并印清楚**（契约 §8 写着「没核实：生成出来的清单会不会盖掉手写的 false」。
#      编出来要是盖不掉，这里不自己换别的办法 —— 停下来回报给领班，办法由领班定）。
#   4. 默认构建的包在的话，把两份 Info.plist 逐键比，印出不同的键（让人一眼看到变体除了多窗口还动了什么）。
#   5. 写 <变体 DerivedData>/v7-variant.txt：HEAD（40 位）、时刻、上面那一个键的值、finance/ 下有没有没提交的改动。duo-shoot-all.sh 拿它判「新不新」。
# exit：0 编出来了、多窗口读回 true；2 参数 / 目录；3 磁盘不够没编；4 xcodebuild 失败；5 读不到包里的 Info.plist / 那个键；6 读回的不是 true（生成的没盖掉手写的 false）。
set -u
cd "$(dirname "$0")/../../.." || exit 2
[ $# -eq 0 ] || { awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; exit 2; }
NAME="$(basename "$PWD")"
DD="$HOME/Library/Developer/Xcode/DerivedData/v7-$NAME-multiscene"
DEFAULT_APP="$HOME/Library/Developer/Xcode/DerivedData/v7-$NAME/Build/Products/Debug-iphonesimulator/smart tally.app"
APP="$DD/Build/Products/Debug-iphonesimulator/smart tally.app"
KEY=UIApplicationSceneManifest.UIApplicationSupportsMultipleScenes
echo "build-multiscene-variant: worktree=$NAME derivedData=$DD"

# 1) 磁盘
MIN_GIB="${V7_MIN_FREE_GIB:-8}"
FREE_KB=$(df -k /System/Volumes/Data | awk 'NR == 2 { print $4 }')
FREE_GIB=$(( FREE_KB / 1024 / 1024 ))
if [ "$FREE_KB" -lt $(( MIN_GIB * 1024 * 1024 )) ]; then
  echo "build-multiscene-variant: /System/Volumes/Data 可用只有 ${FREE_GIB} GiB（< ${MIN_GIB} GiB），不编"
  exit 3
fi
echo "build-multiscene-variant: 磁盘可用 ${FREE_GIB} GiB（门槛 ${MIN_GIB} GiB）"

# 2) 编
xcodebuild -project finance.xcodeproj -scheme finance -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" \
  -jobs "${V7_JOBS:-3}" CODE_SIGNING_ALLOWED=NO \
  INFOPLIST_KEY_UIApplicationSceneManifest_Generation=YES -quiet build
code=$?
if [ $code -ne 0 ]; then echo "build-multiscene-variant: xcodebuild 失败 exit=$code"; exit 4; fi

# 3) 读回多窗口那个键
if [ ! -f "$APP/Info.plist" ]; then echo "build-multiscene-variant: 编完了但找不到 $APP/Info.plist"; exit 5; fi
VALUE=$(plutil -extract "$KEY" raw -o - "$APP/Info.plist" 2>/dev/null)
if [ -z "$VALUE" ]; then
  echo "build-multiscene-variant: $APP/Info.plist 里读不到 ${KEY}（plutil -p 看一眼）"
  plutil -p "$APP/Info.plist" | grep -i -A6 "SceneManifest" || true
  exit 5
fi
echo "build-multiscene-variant: 变体包里 $KEY = $VALUE"

# 4) 和默认构建逐键比 Info.plist（默认构建不在就跳过）
if [ -f "$DEFAULT_APP/Info.plist" ]; then
  echo "build-multiscene-variant: 变体 vs 默认构建的 Info.plist 逐键比（只印不同的）："
  python3 -I - "$DEFAULT_APP/Info.plist" "$APP/Info.plist" <<'PY' || echo "  （逐键比失败：plutil 转 JSON 没成，手动 plutil -p 两份看）"
import json, subprocess, sys

def load(path):
    return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", path]))

def flat(node, prefix=""):
    # 空的字典 / 数组也记成一个叶子（值写 {} / []）：不记的话「变体多了一个空的 UISceneConfigurations」这种差别会在比较里消失
    out = {}
    if isinstance(node, dict) and node:
        for k, v in node.items():
            out.update(flat(v, f"{prefix}{k}."))
    elif isinstance(node, list) and node:
        for i, v in enumerate(node):
            out.update(flat(v, f"{prefix}{i}."))
    elif isinstance(node, dict):
        out[prefix[:-1]] = {}
    elif isinstance(node, list):
        out[prefix[:-1]] = []
    else:
        out[prefix[:-1]] = node
    return out

a, b = flat(load(sys.argv[1])), flat(load(sys.argv[2]))
diff = [k for k in sorted(set(a) | set(b)) if a.get(k, "<没有>") != b.get(k, "<没有>")]
for k in diff:
    print(f"  {k}: 默认={a.get(k, '<没有>')!r}  变体={b.get(k, '<没有>')!r}")
print(f"  共 {len(diff)} 个键不同")
PY
else
  echo "build-multiscene-variant: 默认构建的包不在（${DEFAULT_APP}），不逐键比"
fi

# 5) 记录这份变体是哪个提交编的（duo-shoot-all.sh 读 HEAD 那一行）
DIRTY=$(git status --porcelain -- finance 2>/dev/null | grep -c .)
{
  echo "HEAD: $(git rev-parse HEAD)"
  echo "时刻: $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo "$KEY: $VALUE"
  echo "finance/ 下没提交的改动: $DIRTY 个文件"
} > "$DD/v7-variant.txt"
echo "build-multiscene-variant: 写了 $DD/v7-variant.txt"
cat "$DD/v7-variant.txt"

if [ "$VALUE" != "true" ]; then
  echo "build-multiscene-variant: ⛔ 读回的不是 true：命令行上的 INFOPLIST_KEY_UIApplicationSceneManifest_Generation=YES 没能盖掉 finance/Info.plist 手写的 false。"
  echo "  契约 §8 写的「没核实」那一条成真了：这里不自己换办法，停下来回报给领班。"
  exit 6
fi
echo "build-multiscene-variant: 完（多窗口已开；这份只给 163 / 236 用：V7_DD_OVERRIDE=${DD}）"
exit 0
