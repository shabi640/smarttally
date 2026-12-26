#!/bin/zsh
# 账单页样板实拍：在 ui-simplification worktree 上构建并截账单页（浅色 / 暗色 / 紧凑 / AX5 / 空账本）。
# 用法：ledger-shots.sh <输出目录>      （输出 <目录>/{light,dark}/*.png；约 5–15 分钟，首次构建更久）
set -u
: "${TALLY_SHOT_ROOT:?set an isolated worktree}"
: "${TALLY_SHOT_UDID:?set a dedicated Codex Tally Shots simulator}"
: "${TALLY_SHOT_RUN:?set /private/tmp/tally-shots-<run>}"
python3 "${0:A:h}/guard.py" || exit 90
OUT=$TALLY_SHOT_RUN/output
ROOT=$TALLY_SHOT_ROOT
UDID=$TALLY_SHOT_UDID
DD=$TALLY_SHOT_RUN/DerivedData
mkdir -p "$OUT"
xcrun simctl boot $UDID 2>/dev/null; xcrun simctl bootstatus $UDID -b >/dev/null 2>&1
xcrun simctl status_bar $UDID override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
T=financeUITests/AuditShotsUITests
rc=0
for mode in light dark; do
  xcrun simctl ui $UDID appearance $mode
  R="$OUT/$mode.xcresult"; rm -rf "$R"
  cd "$ROOT" && xcodebuild test -project finance.xcodeproj -scheme finance -destination "id=$UDID" \
    -derivedDataPath $DD -parallel-testing-enabled NO \
    -only-testing:$T/testA1_LedgerTop -only-testing:$T/testX1_Compact -only-testing:$T/testG1_AX5Ledger \
    -only-testing:$T/testX2_Empty -only-testing:$T/testB1_Modules \
    -resultBundlePath "$R" > "$OUT/$mode.log" 2>&1
  r=$?; [[ $r -ne 0 ]] && rc=$r
  mkdir -p "$OUT/$mode"; rm -f "$OUT/$mode"/*.png
  xcrun xcresulttool export attachments --path "$R" --output-path "$OUT/$mode" >/dev/null 2>&1
  python3 - "$OUT/$mode" <<'PY'
import json,os,re,sys
d=sys.argv[1]
m=json.load(open(os.path.join(d,"manifest.json")))
for t in m:
    for a in t["attachments"]:
        s=a["exportedFileName"]
        if s.endswith(".png"):
            os.rename(os.path.join(d,s), os.path.join(d, re.sub(r"_\d+_[0-9A-F-]+\.png$",".png",a["suggestedHumanReadableName"])))
PY
  grep -E "error:|\*\* TEST" "$OUT/$mode.log" | tail -3
done
xcrun simctl ui $UDID appearance light
ls "$OUT"/light "$OUT"/dark 2>/dev/null
print -r -- "LEDGER_SHOTS_EXIT=$rc"
exit $rc
