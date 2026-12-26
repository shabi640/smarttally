#!/bin/zsh
# iPhone Duo 版式实截（2026-10-31，Duo 适配批）：把 DuoCaptureUITests 跑在一台 Duo 模拟器上，
# 导出每一帧（截图 / AX 树 / 几何 JSON），按「姿态-语言-外观-字号」加前缀落进一个新目录。
#
# 两步，各自独立：
#   ① 构建（一次）：DUO_STEP=build  —— git archive HEAD 铺一棵隔离源码树，把 DuoCaptureUITests.swift
#      拷进那棵树的 financeUITests/（⛔ 不碰工作树的 target），正常签名 build-for-testing（只建 UI 测试，
#      不建索引 —— 磁盘紧时这一份派生目录约 1.7 GB）。DUO_PROXY=1 时再把那棵树的 financeTests/ 换成
#      只剩 DuoProxySnapshotTests.swift（内屏代理），一起建。
#   ② 采集（每档一次）：DUO_STEP=capture —— test-without-building，按 DUO_TESTS 只跑点名的方法；
#      DUO_ONLY 换跑哪个类（默认 financeUITests/DuoCaptureUITests；内屏代理是 financeTests/DuoProxySnapshotTests）。
#
# 必填环境变量：
#   DUO_UDID   Duo 模拟器（只用自己名下那台；脚本不 boot / erase / shutdown 任何别的机）
#   DUO_DD     派生目录（构建产物与 .xctestrun 所在；⛔ 别指向 ~/Library/Developer/Xcode/DerivedData）
#   DUO_OUT    采集输出目录（必须是新目录）              —— capture 才要
#   DUO_SRC    隔离源码树目录（必须是新目录）            —— build 才要
# 可选：
#   DUO_POSE=closed|open-portrait|open-landscape|book  只是标签（姿态由外面切好；本机没有公开的切换手段时就是 closed）
#   DUO_LANG=en|zh-Hans   DUO_APPEARANCE=light|dark   DUO_AX5=0|1
#   DUO_TESTS="test10_Ledger test12_Detail"   默认跑全部方法
#   DUO_REPO   源码仓（默认本脚本往上两级）            DUO_REV  构建用的提交（默认 HEAD）
#
# 磁盘：构建前要求数据卷剩余 ≥ 8.00 GiB，任何一步低于 7.00 GiB 立即停（与本仓并行纪律一致）。
set -eu

step=${DUO_STEP:?DUO_STEP=build|capture}
udid=${DUO_UDID:?}
dd=${DUO_DD:?}
script_dir=${0:A:h}
repo=${DUO_REPO:-${script_dir:h:h}}

free_gib() { /bin/df -k /System/Volumes/Data | /usr/bin/awk 'NR==2 {printf "%.2f", $4/1048576}' }
need_gib() {
  local have=$(free_gib)
  if (( have < $1 )); then print -u2 "disk: ${have} GiB free < $1 GiB — stop"; exit 3; fi
}

case $step in
build)
  src=${DUO_SRC:?}
  rev=${DUO_REV:-HEAD}
  [[ -e $src ]] && { print -u2 "DUO_SRC already exists: $src"; exit 2 }
  need_gib 8
  mkdir -p $src
  git -C $repo archive $rev finance PayLogWidget PayLogNotificationContent financeTests financeUITests \
      finance.xcodeproj TipJar.storekit | tar -x -C $src
  cp $script_dir/DuoCaptureUITests.swift $src/financeUITests/DuoCaptureUITests.swift
  only_build=("-only-testing:financeUITests")
  if [[ ${DUO_PROXY:-0} == 1 ]]; then
    find $src/financeTests -mindepth 1 -maxdepth 1 -exec rm -rf {} +
    cp $script_dir/DuoProxySnapshotTests.swift $src/financeTests/DuoProxySnapshotTests.swift
    only_build+=("-only-testing:financeTests")
  fi
  git -C $repo rev-parse $rev > $src/.source-rev
  # 构建期间每 15 秒看一次磁盘，低于 7 GiB 就杀掉构建。
  ( cd $src && xcodebuild build-for-testing -project finance.xcodeproj -scheme finance -configuration Debug \
      -destination 'generic/platform=iOS Simulator' -derivedDataPath $dd $only_build \
      COMPILER_INDEX_STORE_ENABLE=NO ) > $dd.build.log 2>&1 &
  pid=$!
  while kill -0 $pid 2>/dev/null; do
    sleep 15
    if (( $(free_gib) < 7 )); then kill $pid; print -u2 "disk < 7 GiB during build — killed"; exit 3; fi
  done
  code=0; wait $pid || code=$?
  print "build exit: $code (log $dd.build.log)"
  exit $code
  ;;
capture)
  out=${DUO_OUT:?}
  [[ -e $out ]] && { print -u2 "DUO_OUT already exists: $out"; exit 2 }
  need_gib 7
  xctestrun=$(ls $dd/Build/Products/*.xctestrun | head -1)
  [[ -f $xctestrun ]] || { print -u2 "no .xctestrun under $dd"; exit 2 }
  pose=${DUO_POSE:-closed}; lang=${DUO_LANG:-en}; appearance=${DUO_APPEARANCE:-light}; ax5=${DUO_AX5:-0}
  prefix="$pose-$lang-$appearance-$([[ $ax5 == 1 ]] && print ax5 || print std)"
  mkdir -p $out
  xcrun simctl ui $udid appearance $appearance
  xcrun simctl status_bar $udid override --time 9:41 --batteryState charged --batteryLevel 100 \
      --cellularMode active --cellularBars 4 --wifiMode active --wifiBars 3
  suite=${DUO_ONLY:-financeUITests/DuoCaptureUITests}
  [[ $suite == financeTests/* ]] && prefix="proxy-$lang-$appearance-$([[ $ax5 == 1 ]] && print ax5 || print std)"
  only=()
  for t in ${=DUO_TESTS:-}; do only+=("-only-testing:$suite/$t"); done
  (( ${#only} )) || only=("-only-testing:$suite")
  print -r -- "prefix=$prefix tests=${DUO_TESTS:-all}" > $out/command.txt
  print -r -- "xctestrun=$xctestrun" >> $out/command.txt
  set +e
  TEST_RUNNER_DUO_POSE=$pose TEST_RUNNER_DUO_LANG=$lang TEST_RUNNER_DUO_AX5=$ax5 \
  TEST_RUNNER_DUO_APPEARANCE=$appearance TEST_RUNNER_TZ=Europe/London \
    xcodebuild test-without-building -xctestrun $xctestrun -destination "id=$udid" \
      -parallel-testing-enabled NO -resultBundlePath $out/run.xcresult -collect-test-diagnostics never \
      $only > $out/run.log 2>&1
  code=$?
  set -e
  xcrun simctl status_bar $udid clear || true
  # 装着的是不是这一份：主二进制 SHA 对照产物（test-without-building 不一定重装，见 memory host-tests-need-signed-builds）。
  installed=$(xcrun simctl get_app_container $udid mingzhouli.paylog.personal.finance app 2>/dev/null || true)
  built=$(ls -d $dd/Build/Products/Debug-iphonesimulator/*.app | grep -v Runner | head -1)
  print -r -- "installed=$installed" >> $out/command.txt
  print -r -- "built=$built" >> $out/command.txt
  [[ -n $installed ]] && shasum -a 256 "$installed/smart tally" "$built/smart tally" >> $out/command.txt 2>&1 || true
  xcrun xcresulttool export attachments --path $out/run.xcresult --output-path $out/attachments > /dev/null
  /usr/bin/python3 - $out $prefix <<'PY'
import json, os, re, shutil, sys
out, prefix = sys.argv[1], sys.argv[2]
att = os.path.join(out, "attachments")
frames = os.path.join(out, "frames")
os.makedirs(frames)
manifest = json.load(open(os.path.join(att, "manifest.json")))
kept = []
for test in manifest:
    for item in test.get("attachments", []):
        human = item.get("suggestedHumanReadableName", "")
        m = re.match(r"(.+?)_\d+_[A-Fa-f0-9-]+\.(png|txt|json)$", human)
        if not m:
            continue
        name, ext = m.group(1), m.group(2)
        target = os.path.join(frames, f"{prefix}--{name}.{ext}")
        n = 2
        while os.path.exists(target):
            target = os.path.join(frames, f"{prefix}--{name}~{n}.{ext}"); n += 1
        shutil.copy2(os.path.join(att, item["exportedFileName"]), target)
        kept.append({"test": test.get("testIdentifier"), "file": os.path.basename(target)})
json.dump(kept, open(os.path.join(out, "frames.json"), "w"), indent=1, ensure_ascii=False)
print(f"frames: {sum(1 for k in kept if k['file'].endswith('.png'))} png / {len(kept)} files")
PY
  xcrun xcresulttool get test-results summary --path $out/run.xcresult > $out/summary.json 2>/dev/null || true
  print "xcodebuild exit: $code"
  exit $code
  ;;
*) print -u2 "unknown DUO_STEP $step"; exit 2 ;;
esac
