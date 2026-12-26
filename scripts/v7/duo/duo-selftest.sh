#!/bin/bash
# iPhone Duo 批量实拍脚本的自测（D7a）：不碰任何模拟器、不碰 Device Hub、不编任何东西。
# 做法：用假的 duo-shot（DUO_SHOT_SCRIPT：把稿图拷出来当实拍）和临时锁（V7_DUO_LOCK）把 duo-shoot-all.sh 走一遍，再让 duo-report.py 出一份报告。
# 用法：bash scripts/v7/duo/duo-selftest.sh        （约 1 分钟；exit 0 = 全过；写法照 scripts/v7/shots/selftest.sh）
# 覆盖：
#   · --dry-run：41 × 4 = 164 个组合、姿态映射对（out / in-land / half / in-port / split-left；236 的 -duo-split- 也是 split-left）、163 / 236 标「变体」、每屏额外启动参数（228 / 229 / 235 的 -v7U11Sheet、233 / 234 的 -v7ForceDegraded）印在行尾、
#     按姿态分组的先后、已有的另计、点名只认 -duo-、认不出姿态的屏报错 exit 2；
#   · 假拍几屏：出图、run-info（HEAD 40 位）、锁在拍的时候被持着（子进程拿到 DUO_LOCK_HELD）、收尾放掉、.partial 清掉、report.html 出来（只用相对路径）、额外启动参数真传给 duo-shot；
#   · 假 exit 9 ⇒ 整趟停（后面的屏一张没碰）；假失败记 failed.txt、连着失败到点停、再跑一遍续拍跳过已有、failed.txt 不重复；
#   · 多窗口变体：不在 / 没开多窗口 ⇒ 163 记 exit=14、别的屏照拍；在且开着 ⇒ 只有 163 / 236 收到 V7_DD_OVERRIDE；记录的提交和 HEAD 不同 ⇒ 印提醒；
#   · 按名字找 Duo 模拟器（duo.env）：假 xcrun（只吐 JSON，不碰任何设备）下找不到 / 同名两台 ⇒ duo_need_sim 返回 13 并印原因，duo-shoot-all 开拍前就 exit 3；
#   · --no-pose（安全拍法，绝不按 Device Hub 的钮）：开拍前的静态检查（只认 out / in-land / in-port、一趟一种姿态，不对 ⇒ exit 2）、--dry-run 印说明、
#     真拍时每张都收到 V7_DUO_NO_POSE=1（不加 --no-pose 时没有）、假 exit 15 ⇒ 整趟停；duo-shot.sh 本体用假 xcrun（只答 devicectl 的屏 / 朝向、simctl 的几条）+ 假 duo-hub（只记调用）
#     走一遍：姿态对 ⇒ 拍成、duo-hub 一次都没被调；姿态不对 ⇒ exit 15、duo-hub 一次都没被调、没装 App；半开 / 分屏 ⇒ exit 15；对照：不设 V7_DUO_NO_POSE 时同样的状态 duo-hub 被调了（按了「Closed」）；
#   · duo-lib 的 V7_DUO_LOCK、duo-shot.sh 的 current 用法错误（不碰模拟器就退）、build-multiscene-variant.sh 的磁盘门槛（不编）与参数错误；
#   · 每个 .sh `bash -n`、duo-report.py 语法。
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
SHOOT="$HERE/duo-shoot-all.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/v7-duo-selftest.XXXXXX") || exit 2
trap 'rm -rf "$T"' EXIT
MOCKUPS="$REPO/design/v7-street/mockups"
export V7_DUO_LOCK="$T/lock" DUO_SHOT_SCRIPT="$T/fake-duo-shot.sh" FAKE_CALLS="$T/calls.log" FAKE_MOCKUPS="$MOCKUPS"
unset V7_DD_OVERRIDE V7_SHOT_WAIT FAKE_HUB9 FAKE_POSE15 FAKE_FAIL FAKE_FAIL_ALL V7_DUO_NO_POSE

cat > "$T/fake-duo-shot.sh" <<'FAKE'
#!/bin/bash
# 假 duo-shot：<姿态> <id> <lang> <theme> <out.png> [额外启动参数…]。每次调用记一行到 $FAKE_CALLS，再按环境变量决定怎么收场。
POSE=$1; ID=$2; LANG_=$3; THEME=$4; OUT=$5; shift 5
held=no; [ -d "${V7_DUO_LOCK:-}" ] && held=yes
echo "pose=$POSE id=$ID lang=$LANG_ theme=$THEME dd=${V7_DD_OVERRIDE:-none} wait=${V7_SHOT_WAIT:-none} held=$held holder=${DUO_LOCK_HELD:-none} nopose=${V7_DUO_NO_POSE:-0} extra=$*" >> "${FAKE_CALLS:?}"
[ -n "${FAKE_FAIL_ALL:-}" ] && { echo "fake: App 不在了"; exit 8; }
case "${FAKE_HUB9:-}" in "$ID") echo "fake: 摸不到 Device Hub"; exit 9 ;; esac
case "${FAKE_POSE15:-}" in "$ID") echo "fake: 现在不是这屏要的姿态"; exit 15 ;; esac
case "${FAKE_FAIL:-}" in "$ID") echo "fake: App 不在了"; exit 8 ;; esac
cp "${FAKE_MOCKUPS:?}/png/$ID-$THEME.png" "$OUT" || exit 7
echo "fake: $OUT"
FAKE
chmod +x "$T/fake-duo-shot.sh"

# 假 xcrun（只吐 simctl list devices -j 那种 JSON；给「按名字找 Duo 模拟器」的几条用，不碰任何真设备）
mkdir -p "$T/fakexc-none" "$T/fakexc-dupes" "$T/fakedd/Build/Products/Debug-iphonesimulator/smart tally.app"
cat > "$T/fakexc-none/xcrun" <<'XC'
#!/bin/bash
echo '{"devices":{"rt":[{"name":"iPhone 17 Pro","udid":"AAAA","isAvailable":true},{"name":"iPhone Duo","udid":"GONE","isAvailable":false}]}}'
XC
cat > "$T/fakexc-dupes/xcrun" <<'XC'
#!/bin/bash
echo '{"devices":{"rt":[{"name":"iPhone Duo","udid":"2222","isAvailable":true},{"name":"iPhone Duo","udid":"1111","isAvailable":true},{"name":"iPhone Duo 2","udid":"3333","isAvailable":true}]}}'
XC
chmod +x "$T/fakexc-none/xcrun" "$T/fakexc-dupes/xcrun"

pass=0; failn=0
check() { if eval "$2"; then pass=$((pass+1)); echo "  ✓ $1"; else failn=$((failn+1)); echo "  ✗ $1"; fi; }
calls() { local n; n=$(grep -c . "$FAKE_CALLS" 2>/dev/null); echo "${n:-0}"; }

# ---------- 语法 ----------
echo "语法："
for f in duo-shoot-all.sh duo-shot.sh duo-lib.sh duo-pose.sh build-multiscene-variant.sh duo-selftest.sh; do
  check "bash -n $f" 'bash -n "$HERE/$f"'
done
check "duo-report.py 语法（ast.parse，不留 __pycache__）" 'python3 -I -c "import ast,sys; ast.parse(open(sys.argv[1], encoding=\"utf-8\").read())" "$HERE/duo-report.py"'

# ---------- 锁路径可换 ----------
echo "锁："
check "V7_DUO_LOCK 换得掉" '[ "$(V7_DUO_LOCK="$T/x.lock" bash -c "source \"$HERE/duo-lib.sh\"; echo \$DUO_LOCK")" = "$T/x.lock" ]'
check "不设时还是 /tmp/v7-duo-sim.lock" '[ "$(env -u V7_DUO_LOCK bash -c "source \"$HERE/duo-lib.sh\"; echo \$DUO_LOCK")" = "/tmp/v7-duo-sim.lock" ]'

# ---------- 按名字找 Duo 模拟器 ----------
echo "按名字找 Duo 模拟器（假 xcrun）："
check "V7_DUO_SIM_UDID 手动指定 ⇒ 转大写、duo_need_sim 过" '[ "$(V7_DUO_SIM_UDID=abc-1 bash -c "source \"$HERE/duo-lib.sh\"; duo_need_sim && echo \$DUO_SIM_UDID")" = "ABC-1" ]'
check "按名字没找到（另一台同名但 isAvailable=false 不算）⇒ DUO_SIM_UDID 空、duo_need_sim 返回 13、印「没有叫」" 'out=$(PATH="$T/fakexc-none:$PATH" bash -c "source \"$HERE/duo-lib.sh\"; [ -z \"\$DUO_SIM_UDID\" ]; duo_need_sim" 2>&1); rc=$?; [ $rc -eq 13 ] && echo "$out" | grep -q "没有叫「iPhone Duo」"'
check "同名两台（「iPhone Duo 2」不算）⇒ DUO_SIM_UDID 空、DUPES = 1111 2222、duo_need_sim 返回 13、印「不止一台」" 'out=$(PATH="$T/fakexc-dupes:$PATH" bash -c "source \"$HERE/duo-lib.sh\"; [ -z \"\$DUO_SIM_UDID\" ] && [ \"\$DUO_SIM_DUPES\" = \"1111 2222\" ]; duo_need_sim" 2>&1); rc=$?; [ $rc -eq 13 ] && echo "$out" | grep -q "不止一台"'
check "duo-pose.sh status 找不到模拟器 ⇒ exit 13、不碰设备" 'PATH="$T/fakexc-none:$PATH" bash "$HERE/duo-pose.sh" status >/dev/null 2>&1; [ $? -eq 13 ]'
check "duo-shot.sh current 找不到模拟器 ⇒ exit 13、没留锁" 'PATH="$T/fakexc-dupes:$PATH" bash "$HERE/duo-shot.sh" current "$T/x.png" >/dev/null 2>&1; [ $? -eq 13 ] && [ ! -e "$T/lock" ]'
check "duo-shoot-all 真拍前找不到模拟器 ⇒ exit 3、没建 out-dir、没拿锁" 'env -u DUO_SHOT_SCRIPT PATH="$T/fakexc-none:$PATH" V7_DD_OVERRIDE="$T/fakedd" bash "$SHOOT" "$T/nosim" 147 >/dev/null 2>&1; [ $? -eq 3 ] && [ ! -e "$T/nosim" ] && [ ! -e "$T/lock" ]'
check "duo-shoot-all 手动指定的编号这台机器上没有 ⇒ exit 3（不是 grep -qF 空串恒真那样放过去）" 'env -u DUO_SHOT_SCRIPT PATH="$T/fakexc-none:$PATH" V7_DUO_SIM_UDID=NOPE V7_DD_OVERRIDE="$T/fakedd" bash "$SHOOT" "$T/nosim" 147 2>&1 | grep -q "不存在"'

# ---------- --dry-run ----------
echo "--dry-run（真的 screens.html）："
bash "$SHOOT" --dry-run "$T/dry" > "$T/dry.log" 2>&1; code=$?
check "exit 0、不拿锁、不建 out-dir" '[ $code -eq 0 ] && [ ! -e "$T/lock" ] && [ ! -e "$T/dry" ]'
check "待拍 164 行 = 41 屏 × 2 × 2" '[ "$(grep -c "^待拍 " "$T/dry.log")" -eq 164 ]'
check "合计行「41 屏 × 2 语言 × 2 主题 = 164 组合；已有 0、待拍 164」" 'tail -1 "$T/dry.log" | grep -q "41 屏 × 2 语言 × 2 主题 = 164 组合；已有 0、待拍 164"'
check "姿态映射：out / in-land / half / in-port" 'grep -q "^待拍 147-duo-out-street-zh-dark out$" "$T/dry.log" && grep -q "^待拍 154-duo-in-street-en-light in-land$" "$T/dry.log" && grep -q "^待拍 162-duo-in-fold-zh-dark half$" "$T/dry.log" && grep -q "^待拍 165-duo-inp-street-zh-light in-port$" "$T/dry.log" && grep -q "^待拍 182-duo-out-after-close-zh-dark out$" "$T/dry.log" && grep -q "^待拍 184-duo-inp-sheet-zh-dark in-port$" "$T/dry.log" && grep -q "^待拍 179-duo-in-keyboard-zh-dark in-land$" "$T/dry.log"'
check "163 标 split-left 和「变体」；236（屏号 -duo-split-，原来认不出姿态、悄悄漏拍）也认得、也标变体；只有这两屏" 'grep -q "^待拍 163-duo-in-split-zh-dark split-left 变体$" "$T/dry.log" && grep -q "^待拍 236-duo-split-ob-2-zh-dark split-left 变体$" "$T/dry.log" && grep -q "^待拍 236-duo-split-ob-2-en-light split-left 变体$" "$T/dry.log" && [ "$(grep -c " 变体$" "$T/dry.log")" -eq 8 ]'
check "按姿态分组（out → in-land → half → in-port → split-left，不回头）" '[ "$(grep "^待拍 " "$T/dry.log" | awk "{ r = (\$3 == \"out\") ? 1 : (\$3 == \"in-land\") ? 2 : (\$3 == \"half\") ? 3 : (\$3 == \"in-port\") ? 4 : 5; if (r < last) bad++; last = r } END { print bad + 0 }")" = "0" ]'
check "12 屏新稿图（226–236）的姿态：226 227 228 229 231 234 235 in-land、230 230b 233 out、232 in-port" '( for x in 226-duo-in-ob-3-slip:in-land 227-duo-in-ob-4-power:in-land 228-duo-in-ob-1-currency:in-land 229-duo-in-ob-1-replace:in-land 231-duo-in-ob-2-ask:in-land 234-duo-in-ledger-down:in-land 235-duo-in-ob-1-failed:in-land 230-duo-out-ob-2:out 230b-duo-out-ob-2-end:out 233-duo-out-ledger-down:out 232-duo-inp-ob-2-ask:in-port; do grep -q "^待拍 ${x%%:*}-zh-dark ${x##*:}\( 参数 .*\)\{0,1\}$" "$T/dry.log" || exit 1; done )'
check "每屏额外启动参数印在行尾：228 / 229 / 235 带 -v7U11Sheet、233 / 234 带 -v7ForceDegraded 1，别的屏没有「参数」" 'grep -q "^待拍 228-duo-in-ob-1-currency-zh-dark in-land 参数 -v7U11Sheet currency$" "$T/dry.log" && grep -q "^待拍 229-duo-in-ob-1-replace-en-light in-land 参数 -v7U11Sheet replace$" "$T/dry.log" && grep -q "^待拍 235-duo-in-ob-1-failed-zh-dark in-land 参数 -v7U11Sheet failed$" "$T/dry.log" && grep -q "^待拍 233-duo-out-ledger-down-zh-dark out 参数 -v7ForceDegraded 1$" "$T/dry.log" && grep -q "^待拍 234-duo-in-ledger-down-zh-dark in-land 参数 -v7ForceDegraded 1$" "$T/dry.log" && [ "$(grep -c " 参数 " "$T/dry.log")" -eq 20 ]'
check "每屏都接线、姿态和稿图 duo: 对得上（没有「未接线」「对不上」）" '! grep -q "^未接线" "$T/dry.log" && ! grep -q "对不上" "$T/dry.log" && ! grep -q "没找到 { duo:" "$T/dry.log"'
check "变体不在时 dry-run 印提醒（先跑 build-multiscene-variant.sh）" 'bash "$SHOOT" --dry-run --variant-dd "$T/nope" "$T/dry" 163 2>&1 | grep -q "先跑 scripts/v7/duo/build-multiscene-variant.sh"'
mkdir -p "$T/dry-have"; cp "$MOCKUPS/png/147-duo-out-street-dark.png" "$T/dry-have/147-duo-out-street-zh-dark.png"
check "已有的另计（已有 1、待拍 163）" 'bash "$SHOOT" --dry-run "$T/dry-have" 2>&1 | tail -1 | grep -q "已有 1、待拍 163"'
check "点名：编号、全名都认，只拍那几屏（147 + 163 = 8 个；230 只点到 230 不带出 230b，230b 要写全）" '[ "$(bash "$SHOOT" --dry-run "$T/dry" 147 163-duo-in-split 2>&1 | grep -c "^待拍 ")" -eq 8 ] && [ "$(bash "$SHOOT" --dry-run "$T/dry" 230 2>&1 | grep -c "^待拍 230-duo-out-ob-2-")" -eq 4 ] && [ "$(bash "$SHOOT" --dry-run "$T/dry" 230 2>&1 | grep -c "230b")" -eq 0 ] && [ "$(bash "$SHOOT" --dry-run "$T/dry" 230b-duo-out-ob-2-end 2>&1 | grep -c "^待拍 230b-")" -eq 4 ]'
bash "$SHOOT" --dry-run "$T/dry" 01-street > "$T/dry-bad.log" 2>&1; code=$?
check "手机屏的屏号 ⇒ exit 2" '[ $code -eq 2 ] && grep -q "不是 Duo 的屏" "$T/dry-bad.log"'
bash "$SHOOT" --dry-run --langs fr "$T/dry" > /dev/null 2>&1; code=$?
check "语言只认 zh / en ⇒ exit 2" '[ $code -eq 2 ]'
# 认不出姿态的屏：拷一份仓库骨架（脚本 + screens.html），在 236 前面插一屏「999-duo-weird-x」
FR="$T/fakerepo"; mkdir -p "$FR/scripts/v7/duo" "$FR/design/v7-street/mockups"
cp "$HERE"/*.sh "$HERE/duo.env" "$FR/scripts/v7/duo/"; cp "$MOCKUPS/screens.html" "$FR/design/v7-street/mockups/screens.html"
python3 -I -c "
import sys
p = sys.argv[1]; s = open(p, encoding='utf-8').read()
i = s.index(\"S.push(['236-duo-split-ob-2'\")
open(p, 'w', encoding='utf-8').write(s[:i] + \"S.push(['999-duo-weird-x', 'x', { duo: 'inl' }]);\\n\" + s[i:])
" "$FR/design/v7-street/mockups/screens.html"
bash "$FR/scripts/v7/duo/duo-shoot-all.sh" --dry-run "$T/dry" > "$T/dry-unknown.log" 2>&1; code=$?
check "稿图里有认不出姿态的 -duo- 屏 ⇒ exit 2、点名那一屏、不悄悄漏拍" '[ $code -eq 2 ] && grep -q "认不出姿态的屏： 999-duo-weird-x" "$T/dry-unknown.log" && ! grep -q "^待拍 " "$T/dry-unknown.log"'

# ---------- 假拍几屏 ----------
echo "假拍 147 / 154 / 165："
OUT="$T/out1"; : > "$FAKE_CALLS"
bash "$SHOOT" --wait 1 --langs zh --themes dark --no-report "$OUT" 165 147 154 > "$T/run1.log" 2>&1; code=$?
check "exit 0" '[ $code -eq 0 ]'
check "三张都出了图（稿图拷来当实拍）" '[ -s "$OUT/147-duo-out-street-zh-dark.png" ] && [ -s "$OUT/154-duo-in-street-zh-dark.png" ] && [ -s "$OUT/165-duo-inp-street-zh-dark.png" ]'
check "调了三次、按姿态分组的先后（out → in-land → in-port，不管命令行里怎么写）" '[ "$(calls)" -eq 3 ] && [ "$(awk "{ print \$1 }" "$FAKE_CALLS" | tr "\n" " ")" = "pose=out pose=in-land pose=in-port " ]'
check "每次调用都带「等族定了」的启动参数、--wait 传成 V7_SHOT_WAIT、没有 V7_DD_OVERRIDE" '[ "$(grep -c "extra=-v7DuoWaitPosture 1" "$FAKE_CALLS")" -eq 3 ] && [ "$(grep -c "wait=1 " "$FAKE_CALLS")" -eq 3 ] && ! grep -q "dd=/" "$FAKE_CALLS"'
check "拍的时候 Duo 的锁被持着（子进程拿到 DUO_LOCK_HELD），收尾放掉" '[ "$(grep -c "held=yes holder=[0-9]" "$FAKE_CALLS")" -eq 3 ] && [ ! -e "$T/lock" ]'
check ".partial 清掉；failed.txt 空；shots.tsv 三行 ok" '[ ! -e "$OUT/.partial" ] && [ ! -s "$OUT/failed.txt" ] && [ "$(grep -c "	ok	" "$OUT/shots.tsv")" -eq 3 ]'
check "run-info.txt：开拍时刻、HEAD 40 位、范围" 'grep -q "开拍" "$OUT/run-info.txt" && grep -qE "^repo: .* @ [0-9a-f]{40} " "$OUT/run-info.txt" && grep -q "^scope: 3 屏" "$OUT/run-info.txt" && grep -q "^variant: 这趟没有分屏那一屏" "$OUT/run-info.txt"'
: > "$FAKE_CALLS"
bash "$SHOOT" --wait 1 --langs zh --themes dark --no-report "$OUT" 165 147 154 > "$T/run1b.log" 2>&1; code=$?
check "再跑一遍：全部跳过已有、一次都没调假 duo-shot" '[ $code -eq 0 ] && [ "$(calls)" -eq 0 ] && [ "$(grep -c "	skip	" "$OUT/shots.tsv")" -eq 3 ]'
bash "$SHOOT" --report-only "$OUT" > "$T/report.log" 2>&1; code=$?
check "--report-only：不拿锁、出 report.html + report-files/，41 屏各一段" '[ $code -eq 0 ] && [ -s "$OUT/report.html" ] && [ -d "$OUT/report-files/mock" ] && [ "$(grep -o "<section class=.screen." "$OUT/report.html" | wc -l | tr -d " ")" -eq 41 ] && [ ! -e "$T/lock" ]'
check "报告里引用的图都是相对路径" '[ "$(grep -oE "(src|href)=.[^ >]*" "$OUT/report.html" | grep -cE "=.(/|file:|https?:)")" -eq 0 ] && [ -s "$OUT/report-files/shot/147-duo-out-street-zh-dark.png" ]'
check "报告标出尺寸不对（假图是稿图的尺寸）、不算差异分数" 'grep -q "尺寸不对" "$OUT/report.html" && ! grep -q "强差异" "$OUT/report.html"'
check "跑完后自己出报告（不加 --no-report）" 'bash "$SHOOT" --langs zh --themes dark "$OUT" 147 > "$T/run1c.log" 2>&1 && grep -q "^duo-report: " "$T/run1c.log"'

# ---------- 额外启动参数真传给 duo-shot ----------
echo "假拍 228 / 233 / 235（额外启动参数）："
OUT="$T/outx"; : > "$FAKE_CALLS"
bash "$SHOOT" --langs zh --themes dark --no-report "$OUT" 228 229 233 234 235 230b 147 > "$T/runx.log" 2>&1; code=$?
check "exit 0、七张都拍了" '[ $code -eq 0 ] && [ "$(calls)" -eq 7 ]'
check "228 / 229 / 235 收到 -v7U11Sheet currency / replace / failed，233 / 234 收到 -v7ForceDegraded 1，都接在 -v7DuoWaitPosture 1 后面" 'grep "id=228-" "$FAKE_CALLS" | grep -q "pose=in-land .*extra=-v7DuoWaitPosture 1 -v7U11Sheet currency$" && grep "id=229-" "$FAKE_CALLS" | grep -q "extra=-v7DuoWaitPosture 1 -v7U11Sheet replace$" && grep "id=235-" "$FAKE_CALLS" | grep -q "extra=-v7DuoWaitPosture 1 -v7U11Sheet failed$" && grep "id=233-" "$FAKE_CALLS" | grep -q "pose=out .*extra=-v7DuoWaitPosture 1 -v7ForceDegraded 1$" && grep "id=234-" "$FAKE_CALLS" | grep -q "pose=in-land .*extra=-v7DuoWaitPosture 1 -v7ForceDegraded 1$"'
check "230b、147 没有额外参数（extra= 后面只有 -v7DuoWaitPosture 1）" 'grep "id=230b-" "$FAKE_CALLS" | grep -q "extra=-v7DuoWaitPosture 1$" && grep "id=147-" "$FAKE_CALLS" | grep -q "extra=-v7DuoWaitPosture 1$"'

# ---------- 假 exit 9 ⇒ 整趟停 ----------
echo "假 exit 9（165）："
OUT="$T/out9"; : > "$FAKE_CALLS"
FAKE_HUB9=165-duo-inp-street bash "$SHOOT" --langs zh --themes dark --no-report "$OUT" 147 154 165 163 --variant-dd "$T/nope" > "$T/run9.log" 2>&1; code=$?
check "exit 9、印原因" '[ $code -eq 9 ] && grep -q "摸不到 Device Hub" "$T/run9.log"'
check "已拍的留着（147、154），165 没图、后面的 163 一张都没碰" '[ -s "$OUT/147-duo-out-street-zh-dark.png" ] && [ -s "$OUT/154-duo-in-street-zh-dark.png" ] && [ ! -e "$OUT/165-duo-inp-street-zh-dark.png" ] && ! grep -q "id=163" "$FAKE_CALLS" && ! grep -q "^163" "$OUT/failed.txt"'
check "failed.txt 记 165 exit=9；锁放掉、.partial 清掉" 'grep -q "^165-duo-inp-street-zh-dark	exit=9	" "$OUT/failed.txt" && [ ! -e "$T/lock" ] && [ ! -e "$OUT/.partial" ]'

# ---------- --no-pose：绝不按 Device Hub 的钮 ----------
echo "--no-pose（安全拍法）："
bash "$SHOOT" --no-pose --dry-run "$T/dry" 233 230 230b > "$T/np-dry.log" 2>&1; code=$?
check "--no-pose --dry-run（只外屏三屏）⇒ exit 0、12 组合、印「只认 Duo 此刻的姿态（要 out）…绝不按 Device Hub 的钮」" '[ $code -eq 0 ] && [ "$(grep -c "^待拍 " "$T/np-dry.log")" -eq 12 ] && grep -q "^duo-shoot-all: --no-pose：只认 Duo 此刻的姿态（要 out），绝不按 Device Hub 的钮" "$T/np-dry.log"'
bash "$SHOOT" --no-pose --dry-run "$T/dry" 147 154 > "$T/np-mixed.log" 2>&1; code=$?
check "--no-pose 一趟选了两种姿态（147 out + 154 in-land）⇒ exit 2、说「一趟只能拍一种姿态」、不列待拍" '[ $code -eq 2 ] && grep -q "一趟只能拍一种姿态" "$T/np-mixed.log" && ! grep -q "^待拍 " "$T/np-mixed.log"'
bash "$SHOOT" --no-pose --dry-run "$T/dry" 162 > "$T/np-half.log" 2>&1; code=$?
check "--no-pose 选了半开（162）⇒ exit 2、说只认 out / in-land / in-port" '[ $code -eq 2 ] && grep -q "只认 out / in-land / in-port 三种姿态（162-duo-in-fold 是 half" "$T/np-half.log"'
bash "$SHOOT" --no-pose --dry-run "$T/dry" 236 > "$T/np-split.log" 2>&1; code=$?
check "--no-pose 选了分屏（236）⇒ exit 2" '[ $code -eq 2 ] && grep -q "236-duo-split-ob-2 是 split-left" "$T/np-split.log"'
OUT="$T/outnp"; : > "$FAKE_CALLS"
bash "$SHOOT" --no-pose --wait 1 --langs zh --themes dark --no-report "$OUT" 230 233 > "$T/np-run.log" 2>&1; code=$?
check "--no-pose 假拍 230 / 233 ⇒ exit 0、两张都拍了、每张都收到 V7_DUO_NO_POSE=1" '[ $code -eq 0 ] && [ "$(calls)" -eq 2 ] && [ "$(grep -c "nopose=1 " "$FAKE_CALLS")" -eq 2 ] && [ -s "$OUT/230-duo-out-ob-2-zh-dark.png" ] && [ -s "$OUT/233-duo-out-ledger-down-zh-dark.png" ]'
check "run-info 记下 no-pose=1（只认 out，不按任何钮）" 'grep -q "no-pose=1（只认 out，不按任何钮）" "$OUT/run-info.txt"'
: > "$FAKE_CALLS"
bash "$SHOOT" --wait 1 --langs zh --themes dark --no-report "$T/outnp0" 230 > "$T/np-run0.log" 2>&1
check "不加 --no-pose ⇒ duo-shot 收到的是 nopose=0（老行为不变）" '[ "$(grep -c "nopose=0 " "$FAKE_CALLS")" -eq 1 ]'
OUT="$T/outnp15"; : > "$FAKE_CALLS"
FAKE_POSE15=233-duo-out-ledger-down bash "$SHOOT" --no-pose --langs zh --themes dark --no-report "$OUT" 230 233 230b > "$T/np-15.log" 2>&1; code=$?
check "假 exit 15（233 时 Duo 不是外屏了）⇒ exit 15、印原因、整趟停（后面的 230b 一张没碰）、已拍的 230 留着、failed.txt 记 exit=15" '[ $code -eq 15 ] && grep -q "现在不是这屏要的姿态" "$T/np-15.log" && [ -s "$OUT/230-duo-out-ob-2-zh-dark.png" ] && ! grep -q "id=230b" "$FAKE_CALLS" && grep -q "^233-duo-out-ledger-down-zh-dark	exit=15	" "$OUT/failed.txt" && [ ! -e "$T/lock" ]'

# duo-shot.sh 本体（假 xcrun + 假 duo-hub，HOME 指到临时目录：不碰真设备、不编 duo-hub、不写 /tmp 的姿态记录）
echo "duo-shot.sh 在 V7_DUO_NO_POSE=1 下（假 xcrun / 假 duo-hub）："
NPH="$T/nphome"; mkdir -p "$NPH/Library/Caches/v7-duo" "$T/fakexc-np" "$T/np-container/Documents"
HUBLOG="$T/hub.log"; XCLOG="$T/xc.log"
cat > "$NPH/Library/Caches/v7-duo/duo-hub" <<'HUB'
#!/bin/bash
echo "$*" >> "${FAKE_HUB_LOG:?}"
case "$1" in
  check) echo "ok window=fake buttons=4" ;;
  pose) echo "${FAKE_HUB_POSE:-Closed}" ;;
  press) echo "pressed $2" ;;
esac
HUB
chmod +x "$NPH/Library/Caches/v7-duo/duo-hub"; touch "$NPH/Library/Caches/v7-duo/duo-hub"
cat > "$T/fakexc-np/xcrun" <<'XC'
#!/bin/bash
# 假 xcrun：只答 devicectl 的屏 / 朝向、simctl 的 bootstatus / spawn launchctl / io screenshot / get_app_container；别的 simctl 一律 exit 0。每次调用记一行。
echo "$*" >> "${FAKE_XC_LOG:?}"
case "$1 $2" in
  "devicectl device")
    case "$3" in
      info) if [ "${FAKE_ACTIVE:-outer}" = outer ]; then printf 'LCD (primary) (active)\nLCD-1\n'; else printf 'LCD (primary)\nLCD-1 (active)\n'; fi ;;
      orientation) echo "Current Device Orientation: ${FAKE_ORIENT-portrait}" ;;   # 不带冒号：设成空串 = 读不到朝向
    esac ;;
  "simctl spawn") printf '123\t0\tUIKitApplication:mingzhouli.paylog.personal.finance[abcd]\n' ;;
  "simctl io") cp "${FAKE_PNG:?}" "${@: -1}" ;;
  "simctl get_app_container") echo "${FAKE_CONTAINER:-}" ;;
esac
exit 0
XC
chmod +x "$T/fakexc-np/xcrun"
sips -z 2034 1398 "$MOCKUPS/png/147-duo-out-street-dark.png" --out "$T/fake-1398x2034.png" >/dev/null 2>&1
np_shot() {  # <FAKE_ACTIVE> <FAKE_ORIENT> <姿态> [额外环境…]：拍一张，退出码留在 $?，日志在 $T/np-shot.log
  local act=$1 ori=$2 pose=$3; shift 3
  : > "$HUBLOG"; : > "$XCLOG"
  env HOME="$NPH" PATH="$T/fakexc-np:$PATH" V7_DUO_NO_POSE_TRIES=1 V7_DUO_SIM_UDID=FAKE-DUO V7_DD_OVERRIDE="$T/fakedd" V7_SHOT_WAIT=0 DUO_STATUS_TIME="" \
    FAKE_HUB_LOG="$HUBLOG" FAKE_XC_LOG="$XCLOG" FAKE_ACTIVE="$act" FAKE_ORIENT="$ori" FAKE_PNG="$T/fake-1398x2034.png" FAKE_CONTAINER="$T/np-container" "$@" \
    bash "$HERE/duo-shot.sh" "$pose" 233-duo-out-ledger-down zh light "$T/np-shot.png" > "$T/np-shot.log" 2>&1
}
rm -f "$T/np-shot.png"
np_shot outer portrait out V7_DUO_NO_POSE=1; code=$?
check "姿态对（外屏 + 竖着 = out）⇒ exit 0、出了 1398×2034 的图、duo-hub 一次都没被调、没有 Rotate" '[ $code -eq 0 ] && [ -s "$T/np-shot.png" ] && [ ! -s "$HUBLOG" ] && ! grep -qi "rotate" "$XCLOG" && [ ! -e "$T/lock" ]'
rm -f "$T/np-shot.png"
np_shot inner portrait out V7_DUO_NO_POSE=1; code=$?
check "姿态不对（现在是内屏，要 out）⇒ exit 15、印「现在是 in-land…不按任何钮、不拍」、duo-hub 一次都没被调、没装 App、没留图、没留锁" '[ $code -eq 15 ] && grep -q "现在是 in-land" "$T/np-shot.log" && grep -q "不按任何钮、不拍" "$T/np-shot.log" && [ ! -s "$HUBLOG" ] && ! grep -q "simctl install" "$XCLOG" && [ ! -e "$T/np-shot.png" ] && [ ! -e "$T/lock" ]'
np_shot outer "" out V7_DUO_NO_POSE=1; code=$?
check "朝向读不到（devicectl 偶尔空）⇒ 也是 exit 15（读不出就不拍），duo-hub 一次都没被调" '[ $code -eq 15 ] && grep -q "现在是 unknown" "$T/np-shot.log" && [ ! -s "$HUBLOG" ]'
np_shot inner portrait half V7_DUO_NO_POSE=1; code=$?
check "要半开（half）⇒ exit 15（分不清打开 / 半开）、duo-hub 一次都没被调" '[ $code -eq 15 ] && grep -q "只认 out / in-land / in-port" "$T/np-shot.log" && [ ! -s "$HUBLOG" ]'
np_shot inner portrait split-left V7_DUO_NO_POSE=1; code=$?
check "要分屏（split-left）⇒ exit 15、duo-hub 一次都没被调" '[ $code -eq 15 ] && [ ! -s "$HUBLOG" ]'
rm -f "$T/np-shot.png"
np_shot inner landscapeLeft in-port V7_DUO_NO_POSE=1; code=$?
check "内屏 + landscapeLeft = in-port ⇒ 姿态对（过了姿态这一关；这里假图不是 2007×2853，所以在尺寸那一关 exit 11 收场）、duo-hub 一次都没被调" '[ $code -eq 11 ] && [ ! -s "$HUBLOG" ]'
# 对照：不设 V7_DUO_NO_POSE，Device Hub 摸得到（假的）而且读回的姿态不是 Closed ⇒ 老行为会去按「Closed」
np_shot outer portrait out FAKE_HUB_POSE=Open; code=$?
check "对照：不设 V7_DUO_NO_POSE、假 duo-hub 说现在是 Open ⇒ 老行为去按了「Closed」（这就是 --no-pose 要避开的）" 'grep -q "^press Closed$" "$HUBLOG"'
np_shot outer portrait out V7_DUO_NO_POSE=1 FAKE_HUB_POSE=Open; code=$?
check "同一个状态（假 duo-hub 说 Open）加 V7_DUO_NO_POSE=1 ⇒ 不问 duo-hub、一次都没被调，按 devicectl 看是外屏 + 竖着 ⇒ 拍成" '[ $code -eq 0 ] && [ ! -s "$HUBLOG" ]'
check "duo-lib：duo_pose_readonly 的三种读法（外屏竖 / 内屏竖 / 内屏 landscapeLeft）" '[ "$(env HOME="$NPH" PATH="$T/fakexc-np:$PATH" V7_DUO_SIM_UDID=X FAKE_XC_LOG="$XCLOG" FAKE_ACTIVE=outer FAKE_ORIENT=portrait bash -c "source \"$HERE/duo-lib.sh\"; duo_pose_readonly")" = out ] && [ "$(env HOME="$NPH" PATH="$T/fakexc-np:$PATH" V7_DUO_SIM_UDID=X FAKE_XC_LOG="$XCLOG" FAKE_ACTIVE=inner FAKE_ORIENT=portrait bash -c "source \"$HERE/duo-lib.sh\"; duo_pose_readonly")" = in-land ] && [ "$(env HOME="$NPH" PATH="$T/fakexc-np:$PATH" V7_DUO_SIM_UDID=X FAKE_XC_LOG="$XCLOG" FAKE_ACTIVE=inner FAKE_ORIENT=landscapeLeft bash -c "source \"$HERE/duo-lib.sh\"; duo_pose_readonly")" = in-port ]'

# ---------- 假失败、连着失败、续拍 ----------
echo "假失败 / 续拍："
OUT="$T/outf"; : > "$FAKE_CALLS"
FAKE_FAIL=154-duo-in-street bash "$SHOOT" --langs zh --themes dark --no-report "$OUT" 147 154 165 > "$T/runf1.log" 2>&1; code=$?
check "有失败 ⇒ exit 1，别的屏照拍" '[ $code -eq 1 ] && [ -s "$OUT/147-duo-out-street-zh-dark.png" ] && [ -s "$OUT/165-duo-inp-street-zh-dark.png" ] && [ ! -e "$OUT/154-duo-in-street-zh-dark.png" ]'
check "failed.txt 一行：组合 TAB exit=8 TAB 时刻 TAB 原因" '[ "$(grep -c . "$OUT/failed.txt")" -eq 1 ] && awk -F"\t" "\$1 == \"154-duo-in-street-zh-dark\" && \$2 == \"exit=8\" && \$3 ~ /^20[0-9][0-9]-/ && \$4 != \"\" { ok = 1 } END { exit !ok }" "$OUT/failed.txt"'
: > "$FAKE_CALLS"
FAKE_FAIL=154-duo-in-street bash "$SHOOT" --langs zh --themes dark --no-report "$OUT" 147 154 165 > "$T/runf2.log" 2>&1
check "再失败一次：failed.txt 不重复（还是一行），只重试失败的那一张" '[ "$(grep -c . "$OUT/failed.txt")" -eq 1 ] && [ "$(calls)" -eq 1 ] && grep -q "id=154" "$FAKE_CALLS"'
: > "$FAKE_CALLS"
bash "$SHOOT" --langs zh --themes dark --no-report "$OUT" 147 154 165 > "$T/runf3.log" 2>&1; code=$?
check "好了以后续拍：只补 154，failed.txt 划掉，exit 0" '[ $code -eq 0 ] && [ "$(calls)" -eq 1 ] && [ -s "$OUT/154-duo-in-street-zh-dark.png" ] && [ ! -s "$OUT/failed.txt" ]'
OUT="$T/outs"; : > "$FAKE_CALLS"
FAKE_FAIL_ALL=1 bash "$SHOOT" --max-fail-streak 3 --langs zh --themes dark --no-report "$OUT" > "$T/runs.log" 2>&1; code=$?
check "连着失败 3 张就停（只调了 3 次）、exit 1" '[ $code -eq 1 ] && [ "$(calls)" -eq 3 ] && grep -q "连着失败 3 张" "$T/runs.log"'

# ---------- 多窗口变体 ----------
echo "多窗口变体（163）："
OUT="$T/outv"; : > "$FAKE_CALLS"
bash "$SHOOT" --langs zh --themes dark --no-report --variant-dd "$T/no-variant" "$OUT" 147 163 236 > "$T/runv1.log" 2>&1; code=$?
check "变体不在 ⇒ 163 和 236 都记失败 exit=14（原因写「先跑 build-multiscene-variant.sh」），147 照拍" '[ $code -eq 1 ] && [ -s "$OUT/147-duo-out-street-zh-dark.png" ] && [ ! -e "$OUT/163-duo-in-split-zh-dark.png" ] && [ ! -e "$OUT/236-duo-split-ob-2-zh-dark.png" ] && grep -q "^163-duo-in-split-zh-dark	exit=14	.*先跑 scripts/v7/duo/build-multiscene-variant.sh" "$OUT/failed.txt" && grep -q "^236-duo-split-ob-2-zh-dark	exit=14	.*先跑 scripts/v7/duo/build-multiscene-variant.sh" "$OUT/failed.txt" && ! grep -q "id=163" "$FAKE_CALLS" && ! grep -q "id=236" "$FAKE_CALLS"'
VAPP="$T/variant/Build/Products/Debug-iphonesimulator/smart tally.app"
mkdir -p "$VAPP"; plutil -create xml1 "$VAPP/Info.plist"
plutil -insert UIApplicationSceneManifest -json '{"UIApplicationSupportsMultipleScenes": false}' "$VAPP/Info.plist"
: > "$FAKE_CALLS"; rm -rf "$OUT"
bash "$SHOOT" --langs zh --themes dark --no-report --variant-dd "$T/variant" "$OUT" 163 > "$T/runv2.log" 2>&1; code=$?
check "变体在、但 UIApplicationSupportsMultipleScenes 是 false ⇒ 163 记失败 exit=14（原因写「不是 true」）" '[ $code -eq 1 ] && grep -q "^163-duo-in-split-zh-dark	exit=14	.*不是 true" "$OUT/failed.txt" && [ "$(calls)" -eq 0 ]'
plutil -replace UIApplicationSceneManifest.UIApplicationSupportsMultipleScenes -bool true "$VAPP/Info.plist"
echo "HEAD: $(git -C "$REPO" rev-parse HEAD)" > "$T/variant/v7-variant.txt"
: > "$FAKE_CALLS"; rm -rf "$OUT"
bash "$SHOOT" --langs zh --themes dark --no-report --variant-dd "$T/variant" "$OUT" 147 163 236 > "$T/runv3.log" 2>&1; code=$?
check "变体开着 ⇒ 163 和 236 拍成，只有它们收到 V7_DD_OVERRIDE=<变体>，147 没有" '[ $code -eq 0 ] && [ -s "$OUT/163-duo-in-split-zh-dark.png" ] && [ -s "$OUT/236-duo-split-ob-2-zh-dark.png" ] && grep "id=163" "$FAKE_CALLS" | grep -q "pose=split-left .* dd=$T/variant " && grep "id=236" "$FAKE_CALLS" | grep -q "pose=split-left .* dd=$T/variant " && grep "id=147" "$FAKE_CALLS" | grep -q "dd=none"'
check "变体记录的提交 = 当前 HEAD ⇒ 不提醒" '! grep -q "变体编的是" "$T/runv3.log" && ! grep -q "变体里没有 v7-variant.txt" "$T/runv3.log"'
echo "HEAD: 0000000000000000000000000000000000000000" > "$T/variant/v7-variant.txt"
check "变体记录的提交和当前 HEAD 不同 ⇒ 印提醒" 'bash "$SHOOT" --dry-run --variant-dd "$T/variant" "$T/dry" 163 2>&1 | grep -q "变体编的是 00000000"'
check "变体里没有 v7-variant.txt ⇒ 也提醒" 'rm -f "$T/variant/v7-variant.txt"; bash "$SHOOT" --dry-run --variant-dd "$T/variant" "$T/dry" 163 2>&1 | grep -q "没有 v7-variant.txt"'

# ---------- duo-shot.sh current：用法错误不碰模拟器 ----------
echo "duo-shot.sh current（只验参数错误，不碰模拟器）："
bash "$HERE/duo-shot.sh" current > "$T/cur1.log" 2>&1; code=$?
check "少参数 ⇒ exit 2、印用法（含 current 一段）" '[ $code -eq 2 ] && grep -q "current <out.png>" "$T/cur1.log"'
bash "$HERE/duo-shot.sh" current "$T/no-such-dir/x.png" > "$T/cur2.log" 2>&1; code=$?
check "输出目录不在 ⇒ exit 2" '[ $code -eq 2 ] && grep -q "输出目录不在" "$T/cur2.log"'
bash "$HERE/duo-shot.sh" out 01 zh > /dev/null 2>&1; code=$?
check "原来的用法检查没变：参数不够 ⇒ exit 2" '[ $code -eq 2 ]'
check "current 之后没留下锁" '[ ! -e "$T/lock" ]'

# ---------- build-multiscene-variant.sh：不编 ----------
echo "build-multiscene-variant.sh（只验不编的两条路）："
V7_MIN_FREE_GIB=99999999 bash "$HERE/build-multiscene-variant.sh" > "$T/bv1.log" 2>&1; code=$?
check "磁盘不到门槛 ⇒ exit 3、没开始编（日志里没有 xcodebuild）" '[ $code -eq 3 ] && grep -q "不编" "$T/bv1.log" && ! grep -qi "xcodebuild" "$T/bv1.log"'
bash "$HERE/build-multiscene-variant.sh" 参数 > /dev/null 2>&1; code=$?
check "多给参数 ⇒ exit 2" '[ $code -eq 2 ]'

echo "duo-selftest: 过 $pass · 挂 $failn"
if [ $failn -gt 0 ]; then for f in dry run1 run9 runf1 runv1 runv3; do echo "--- $f.log"; cat "$T/$f.log" 2>/dev/null | head -40; done; fi
[ $failn -eq 0 ]
