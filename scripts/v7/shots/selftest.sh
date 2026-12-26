#!/bin/bash
# v7 Q · 不碰模拟器的自测：用假 shot.sh + 假锁 / 假 UUID 把 shoot-all.sh 的分支走一遍，再让 compare.py / matrix.py 各跑一次；
#   再用假 xcrun 把真 shot.sh 的「等锁 / 排队」那一段走一遍。整个自测一次真的 xcrun 都不调（PATH 最前面放了假的，最后核它一笔都没记），
#   也不碰共享机的锁：假 shot.sh 算出来是 /tmp/v7-sim.lock 就 exit 99；其余锁都是假 UUID 的 /tmp/v7-sim-<假UUID>.lock 或 $T 下的假锁。
# 用法：bash scripts/v7/shots/selftest.sh        （约 1 分多钟：本机连跑实测 60–84 秒，机器忙时偏长；exit 0 = 全过）
# 覆盖：拍成 / 截到了但 App 已不在（exit 3，图进 rejected/）/ 起不来（exit 5）/ 卡死被看门狗杀（--hang-limit 4）/
#       失败记 failed.txt / 假锁放掉 / 再跑一遍跳过已有、failed.txt 不重复 / compare + matrix 不报错；
#       末尾（D7a）：不给 id 的 --dry-run 里没有 -duo- 屏、合计屏数对得上；matrix 单列「iPhone Duo 的屏」一节。
#       锁名函数（sim.env 的 v7_sim_lock / v7_sim_pick；共享机编号用假的 V7_SIM_SHARED_UDID）/ 找不到共享机或同名多台时的提示与五个调用方的 exit 2 / 两台机器各排各的队 / 看门狗认得出按机器算的锁 /
#       别的锁的排队票与锁外的 shot.sh 进程不拖慢这边的让一让、本锁自己的活票照样让 /
#       两台机器的图不许混进一个目录（--force 例外）/ 等锁超时重排保住位置（shoot-all 带 V7_SHOT_QUEUE_SINCE、真 shot.sh 的票名与超时那句话；
#       V7_SHOT_QUEUE_SINCE 只认 10 位数字；超时那句在 UTF-8 地区下照常印出 —— 抓「变量名后面紧跟全角字符」这类只在 UTF-8 下炸的写法）/
#       静态扫 scripts/v7/ 下所有 shell 脚本里这类写法 0 处 / 在 LC_ALL=en_US.UTF-8 下真跑 shoot-all（拍成、--dry-run、--max-fail-streak 1）与真 shot.sh（没有 .app）。
set -u
unset V7_SIM_OVERRIDE V7_DD_OVERRIDE V7_SHOT_QUEUE_SINCE V7_SHOT_LOCK_TIMEOUT   # 别被跑的人环境里带的值带偏
unset V7_SIM_LOCK V7_SHOT_SCRIPT V7_NO_YIELD V7_SIM_LIST_FILE
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
SIMENV="$REPO/scripts/v7/sim.env"
T=$(mktemp -d "${TMPDIR:-/tmp}/v7-q-selftest.XXXXXX") || exit 2
T_START=$(date +%s)
# 假机器的编号：UUID 的形状、每趟唯一（拼进了本进程号）。US 是假的「共享机」：export 给 V7_SIM_SHARED_UDID，sim.env 就直接用它、不去问真 xcrun（必须在任何 source "$SIMENV" 之前）
SUF=$(printf '%08X' "$$")
US="FA4E0000-5E1F-4A00-8000-${SUF}0000"
UA="FA4E0001-5E1F-4A00-8000-${SUF}0001"; UB="FA4E0002-5E1F-4A00-8000-${SUF}0002"; UC="FA4E0003-5E1F-4A00-8000-${SUF}0003"
export V7_SIM_SHARED_UDID="$US"
cleanup() {
  local p u
  for p in $(jobs -p 2>/dev/null); do pkill -P "$p" 2>/dev/null; kill "$p" 2>/dev/null; done   # 自己起的后台进程（含假主人 / 假等锁者 / 起着 sleep 的诱饵）
  for u in "$US" "$UA" "$UB" "$UC"; do
    case "$u" in FA4E000?-5E1F-4A00-8000-????????000?) rm -rf "/tmp/v7-sim-$u.lock" "/tmp/v7-sim-$u.lock.queue" ;; esac
  done
  if [ -n "${T:-}" ]; then rm -rf "$T"; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# ---------- 假环境 ----------
SHARED_UDID="$US"; SHARED_NAME=$(source "$SIMENV"; echo "$V7_SIM_NAME")
cat > "$T/simlist.txt" <<EOF
== Devices ==
-- iOS 27.2 --
    $SHARED_NAME ($SHARED_UDID) (Booted)
    Fake A ($UA) (Shutdown)
    Fake B ($UB) (Shutdown)
    Fake C ($UC) (Shutdown)
EOF
mkdir -p "$T/dd/Build/Products/Debug-iphonesimulator/smart tally.app" "$T/bin"   # 假的 .app：自测不依赖本工作树构建过
XLOG="$T/xcrun.log"; : > "$XLOG"
cat > "$T/bin/xcrun" <<'FAKE'
#!/bin/bash
echo "$*" >> "${FAKE_XCRUN_LOG:?}"
exit 1
FAKE
chmod +x "$T/bin/xcrun"
FAKE_DIR="$T/fake"; mkdir -p "$FAKE_DIR"
newdir() { FAKE_DIR="$T/f-$1"; mkdir -p "$FAKE_DIR"; export FAKE_DIR; }   # 每个用例一个记事目录（假 shot.sh 往里记）
cat > "$T/fake-shot.sh" <<'FAKE'
#!/bin/bash
# 假 shot.sh：$1=机器 $2=屏 id $3=lang $4=theme $5=out.png
LOCK="${V7_SIM_LOCK:-$(source "$FAKE_SIMENV"; v7_sim_lock "$1")}"
if [ "$LOCK" = /tmp/v7-sim.lock ]; then echo "fake-shot: 算出来是共享机的全局锁（机器 $1），自测里不许碰：保险 exit 99"; exit 99; fi
if [ "$2" = lockwait ]; then   # 前两次等锁超时（exit 6，只记收到的 V7_SHOT_QUEUE_SINCE），第三次往下走
  n=$(cat "$FAKE_DIR/lockwait.n" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$FAKE_DIR/lockwait.n"
  echo "${V7_SHOT_QUEUE_SINCE-}" >> "$FAKE_DIR/lockwait.since"
  if [ "$n" -le 2 ]; then echo "shot: 等锁 15 分钟，放弃（假的）"; exit 6; fi
fi
while ! mkdir "$LOCK" 2>/dev/null; do sleep 1; done
echo "$$ fake" > "$LOCK/owner"; trap 'rm -rf "$LOCK"' EXIT
echo "$2" >> "$FAKE_DIR/order.log"   # 谁在什么顺序拿到锁
case "$2" in
  hang)     sleep 40 ;;
  ok|ok2|o2|lockwait) cp "$FAKE_PNG" "$5"; echo "shot: $5" ;;
  o1)       cp "$FAKE_PNG" "$5"; echo "shot: $5"; : > "$FAKE_DIR/first-done" ;;
  slow)     echo "$1 start $(date +%s)" >> "$FAKE_DIR/slow.log"; sleep 4; cp "$FAKE_PNG" "$5"; echo "$1 end $(date +%s)" >> "$FAKE_DIR/slow.log"; echo "shot: $5" ;;
  crash)    cp "$FAKE_PNG" "$5"; echo "shot: $5"; exit 3 ;;
  nolaunch) echo "An error was encountered processing the command: No such process"; exit 5 ;;
esac
FAKE
chmod +x "$T/fake-shot.sh"
export V7_SHOT_SCRIPT="$T/fake-shot.sh" V7_SIM_LIST_FILE="$T/simlist.txt" V7_DD_OVERRIDE="$T/dd"
export FAKE_SIMENV="$SIMENV" FAKE_XCRUN_LOG="$XLOG" FAKE_DIR
export FAKE_PNG="$REPO/design/v7-street/mockups/png/01-street-dark.png"
export PATH="$T/bin:$PATH"
OUT="$T/out"; pass=0; failn=0
check() { if eval "$2"; then pass=$((pass+1)); echo "  ✓ $1"; else failn=$((failn+1)); echo "  ✗ $1"; fi; }
lock_of() { ( source "$SIMENV"; v7_sim_lock "$@" ); }
reap() { local p; for p in "$@"; do pkill -P "$p" 2>/dev/null; kill "$p" 2>/dev/null; { wait "$p"; } 2>/dev/null; done; }   # 收掉自己起的后台进程
# 原有 13 项用共享机 + 假锁（V7_SIM_LOCK 只在这几次调用上设）；新用例都走假 UUID、锁由函数算
sa_old() { V7_SIM_LOCK="$T/lock" V7_NO_YIELD=1 bash "$HERE/shoot-all.sh" --no-report --no-reboot --hang-limit 4 --langs zh --themes dark "$@"; }
sa() { bash "$HERE/shoot-all.sh" --no-report --no-reboot --langs zh --themes dark "$@"; }   # 新用例：不设 V7_SIM_LOCK

sa_old "$OUT" ok crash nolaunch hang > "$T/run1.log" 2>&1
code1=$?
echo "第一趟（exit ${code1}）："
check "有失败时 exit 1" '[ $code1 -eq 1 ]'
check "ok 出图" '[ -s "$OUT/ok-zh-dark.png" ]'
check "crash / nolaunch / hang 没出图" '[ ! -e "$OUT/crash-zh-dark.png" ] && [ ! -e "$OUT/nolaunch-zh-dark.png" ] && [ ! -e "$OUT/hang-zh-dark.png" ]'
check "failed.txt 三行" '[ "$(grep -c . "$OUT/failed.txt")" -eq 3 ]'
check "crash 记 exit=3、图进 rejected/" 'grep -q "^crash-zh-dark	exit=3	" "$OUT/failed.txt" && ls "$OUT/rejected/" | grep -q "^crash-zh-dark-"'
check "nolaunch 记 exit=5" 'grep -q "^nolaunch-zh-dark	exit=5	" "$OUT/failed.txt"'
check "hang 被看门狗杀" 'grep -q "^hang-zh-dark	.*看门狗" "$OUT/failed.txt"'
check "假锁已放" '[ ! -e "$T/lock" ]'
check ".partial 已清" '[ ! -e "$OUT/.partial" ]'
sa_old "$OUT" ok crash nolaunch > "$T/run2.log" 2>&1
echo "第二趟（续跑）："
check "ok 跳过" 'grep -q "	ok-zh-dark	skip	" "$OUT/shots.tsv"'
check "failed.txt 不重复（还是三行）" '[ "$(grep -c . "$OUT/failed.txt")" -eq 3 ]'
python3 -I "$HERE/compare.py" "$OUT" "$REPO/design/v7-street/mockups" "$OUT/report.html" > "$T/compare.log" 2>&1
check "compare.py 跑通" '[ $? -eq 0 ] && [ -s "$OUT/report.html" ] && [ -s "$OUT/summary.json" ]'
python3 -I "$HERE/matrix.py" "$OUT/summary.json" --out "$T/matrix.md" > "$T/matrix.log" 2>&1
mcode=$?
# 屏数现数（screens.html 里的 `S.push(['<id>'` 去掉两张 -ia 宽板）：原来写死 70，2026-11-11 稿图加了 73–92 之后是 90。
want=$(grep -o "S.push(\['[^']*'" "$REPO/design/v7-street/mockups/screens.html" | grep -vc -- "-ia'")
check "matrix.py 跑通、矩阵行数 = 稿图屏数（${want}）" '[ $mcode -eq 0 ] && [ "$(grep -c "^| [0-9]* | \`" "$T/matrix.md")" -eq "$want" ]'
check "matrix 列出拍失败" 'grep -q "crash" "$T/matrix.md"'
# —— D7a 追加：iPhone Duo 的屏（id 带 -duo-）不在这台拍、matrix 单列一节 ——
# 不给 id 的 --dry-run（真的 screens.html，不碰模拟器 / .app）：没有 -duo-；合计行的屏数 = 稿图屏数（去 -ia）− -duo- 屏数 − not-built.tsv 里非 Duo 且在稿图里的屏数（现算，不写死）
html_ids=$(grep -o "S.push(\['[^']*'" "$REPO/design/v7-street/mockups/screens.html" | sed "s/^S.push(\['//; s/'\$//" | grep -v -- '-ia$')
n_html=$(echo "$html_ids" | grep -c .)
n_duo=$(echo "$html_ids" | grep -c -- '-duo-')
nb_in=0
for id in $(awk -F'\t' '!/^#/ && $1 != "" && $1 !~ /-duo-/ { print $1 }' "$HERE/not-built.tsv"); do
  if echo "$html_ids" | grep -qx -- "$id"; then nb_in=$((nb_in+1)); fi
done
want_dry=$((n_html - n_duo - nb_in))
bash "$HERE/shoot-all.sh" --dry-run "$T/dry-all" > "$T/dry-all.log" 2>&1
dry_total=$(sed -n 's/^shoot-all: \([0-9]*\) 屏 × .*/\1/p' "$T/dry-all.log")
dry_notbuilt=$(sed -n 's/^shoot-all: 不做的屏 \([0-9]*\) 个不拍.*/\1/p' "$T/dry-all.log")
dry_duo=$(sed -n 's/^shoot-all: iPhone Duo 的屏 \([0-9]*\) 个不在这台拍.*/\1/p' "$T/dry-all.log")
echo "不给 id 的 --dry-run（稿图 $n_html 屏 · Duo $n_duo · 不做且非 Duo ${nb_in}）："
check "dry-run 列出来的组合里没有 -duo-" '[ "$(grep "^待拍 " "$T/dry-all.log" | grep -c -- "-duo-")" -eq 0 ] && [ "$(grep -c "^待拍 " "$T/dry-all.log")" -gt 0 ]'
check "dry-run 合计的屏数 = 稿图屏数 − Duo − 不做（${want_dry}）" '[ "$dry_total" = "$want_dry" ]'
check "dry-run 印了「Duo 的屏 $n_duo 个不在这台拍」、「不做的屏」只数非 Duo（${nb_in}）" '[ "$dry_duo" = "$n_duo" ] && [ "$dry_notbuilt" = "$nb_in" ]'
bash "$HERE/shoot-all.sh" --dry-run "$T/dry-named" 147-duo-out-street > "$T/dry-named.log" 2>&1
check "点名拍 -duo- 的屏：照列 4 个组合，并提醒「iPhone 上拍出来的不算数」" '[ "$(grep -c "^待拍 147-duo-out-street-" "$T/dry-named.log")" -eq 4 ] && grep -q "iPhone 上拍出来的不算数" "$T/dry-named.log"'
# 矩阵：有 Duo 那一节、行数 = 稿图里 -duo- 的屏数；主矩阵里没有 -duo-
duo_rows=$(awk '/^## iPhone Duo 的屏/ { on = 1; next } /^## / { on = 0 } on && /^\| [0-9]+ \| `/ { n++ } END { print n + 0 }' "$T/matrix.md")
main_duo=$(awk '/^## 矩阵/ { on = 1; next } /^## / { on = 0 } on && /-duo-/ { n++ } END { print n + 0 }' "$T/matrix.md")
check "matrix 有「iPhone Duo 的屏」一节、行数 = 稿图里 -duo- 的屏数（${n_duo}）" '[ "$(grep -c "^## iPhone Duo 的屏" "$T/matrix.md")" -eq 1 ] && [ "$duo_rows" = "$n_duo" ]'
check "matrix 主矩阵里没有 -duo-" '[ "$main_duo" = "0" ]'

# ---------- a. 锁名函数 ----------
echo "a. 锁名与选机（sim.env）："
SHARED_LC=$(printf '%s' "$SHARED_UDID" | tr '[:upper:]' '[:lower:]'); UA_LC=$(printf '%s' "$UA" | tr '[:upper:]' '[:lower:]')
a_global=1
for x in "$SHARED_UDID" "$SHARED_LC" "" "$SHARED_NAME" booted BOOTED Booted; do [ "$(lock_of "$x")" = /tmp/v7-sim.lock ] || a_global=0; done
check "共享机 UDID / 它的小写 / 空 / 设备名 / booted → 全局锁 /tmp/v7-sim.lock" '[ $a_global -eq 1 ]'
check "假 UUID 与它的小写 → /tmp/v7-sim-<大写>.lock" '[ "$(lock_of "$UA")" = "/tmp/v7-sim-$UA.lock" ] && [ "$(lock_of "$UA_LC")" = "/tmp/v7-sim-$UA.lock" ]'
lock_after_rewrite() { ( source "$SIMENV"; V7_SIM_UDID="$UA"; V7_SIM_NAME=override; echo "$(v7_sim_lock "$SHARED_UDID") $(v7_sim_lock "$UA")" ); }
check "脚本把 V7_SIM_UDID / V7_SIM_NAME 改写成别的之后，算出来的锁不变" '[ "$(lock_after_rewrite)" = "/tmp/v7-sim.lock /tmp/v7-sim-$UA.lock" ]'
pick_default=$( ( unset V7_SIM_OVERRIDE; source "$SIMENV"; v7_sim_pick ) )
pick_override=$( ( V7_SIM_OVERRIDE="$UA"; source "$SIMENV"; v7_sim_pick ) )
check "v7_sim_pick：不设 = 共享机，设了 = V7_SIM_OVERRIDE" '[ "$pick_default" = "$SHARED_UDID" ] && [ "$pick_override" = "$UA" ]'
sim_udid_var=$( ( source "$SIMENV"; echo "$V7_SIM_UDID" ) )
sim_lc_lock=$( ( V7_SIM_SHARED_UDID="$SHARED_LC"; source "$SIMENV"; echo "$(v7_sim_lock "$SHARED_UDID") $(v7_sim_pick)" ) )
check "V7_SIM_UDID = 共享机编号；V7_SIM_SHARED_UDID 写成小写也转大写、照样归全局锁" '[ "$sim_udid_var" = "$SHARED_UDID" ] && [ "$sim_lc_lock" = "/tmp/v7-sim.lock $SHARED_UDID" ]'
if command -v zsh >/dev/null 2>&1; then
  zsh_out=$(zsh -c 'source "$1"; echo "$(v7_sim_lock "$2") $(v7_sim_lock "$3") $(v7_sim_lock "$4")"' x "$SIMENV" "$SHARED_LC" "$UA_LC" "$SHARED_NAME" 2>&1)
  check "zsh 里 source 也能算对锁名" '[ "$zsh_out" = "/tmp/v7-sim.lock /tmp/v7-sim-$UA.lock /tmp/v7-sim.lock" ]'
fi

# ---------- a2. 找不到共享机 ----------
# V7_SIM_SHARED_UDID 不设，PATH 最前面放另一只假 xcrun（只回空设备列表 / 两台同名，只记一行日志到自己的文件，不进 XLOG）：一次真 xcrun 都不调。
echo "a2. 找不到共享机 / 同名多台（假 xcrun 回空列表 / 两台同名；一次真 xcrun 都不调）："
mkdir -p "$T/bin-empty" "$T/bin-dupe"
cat > "$T/bin-empty/xcrun" <<'FAKE'
#!/bin/bash
echo "$*" >> "${FAKE_XCRUN2_LOG:?}"
echo '{"devices":{}}'
FAKE
cat > "$T/bin-dupe/xcrun" <<'FAKE'
#!/bin/bash
echo "$*" >> "${FAKE_XCRUN2_LOG:?}"
cat <<'J'
{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-27-2":[
{"name":"ST v7 iPhone 17 Pro","udid":"DDDD0001-0000-4000-8000-000000000001","isAvailable":true},
{"name":"ST v7 iPhone 17 Pro","udid":"DDDD0002-0000-4000-8000-000000000002","isAvailable":true},
{"name":"ST v7 iPhone 17 Pro B","udid":"DDDD0003-0000-4000-8000-000000000003","isAvailable":true}]}}
J
FAKE
chmod +x "$T/bin-empty/xcrun" "$T/bin-dupe/xcrun"
X2LOG="$T/xcrun2.log"; : > "$X2LOG"; export FAKE_XCRUN2_LOG="$X2LOG"
nf_err=$( ( unset V7_SIM_SHARED_UDID; PATH="$T/bin-empty:$PATH"; source "$SIMENV"; v7_sim_pick ) 2>&1 >"$T/nf.out" ); nf_rc=$?
check "没有这台名字的模拟器：v7_sim_pick return 1、标准输出空、提示里有 sim-setup.sh" '[ "$nf_rc" = 1 ] && [ ! -s "$T/nf.out" ] && printf "%s" "$nf_err" | grep -q "sim-setup.sh"'
nf_locks=$( ( unset V7_SIM_SHARED_UDID; PATH="$T/bin-empty:$PATH"; source "$SIMENV"; echo "$(v7_sim_lock "$UA") $(v7_sim_lock "") $(v7_sim_lock booted) $(v7_sim_lock "$SHARED_NAME")" ) )
check "共享机编号为空时：空值不误配（假 UUID 照样是自己的锁；空串 / booted / 名字仍是全局锁）" '[ "$nf_locks" = "/tmp/v7-sim-$UA.lock /tmp/v7-sim.lock /tmp/v7-sim.lock /tmp/v7-sim.lock" ]'
dp_err=$( ( unset V7_SIM_SHARED_UDID; PATH="$T/bin-dupe:$PATH"; source "$SIMENV"; v7_sim_pick ) 2>&1 >/dev/null ); dp_rc=$?
check "同名两台（前缀相同的「… B」不算）：return 1、提示列出那两个编号、不含「B」那台、说怎么删" '[ "$dp_rc" = 1 ] && printf "%s" "$dp_err" | grep -q "DDDD0001-0000-4000-8000-000000000001" && printf "%s" "$dp_err" | grep -q "DDDD0002-0000-4000-8000-000000000002" && ! printf "%s" "$dp_err" | grep -q "DDDD0003" && printf "%s" "$dp_err" | grep -q "simctl delete"'
if command -v zsh >/dev/null 2>&1; then
  zsh_nf=$(unset V7_SIM_SHARED_UDID; PATH="$T/bin-empty:$PATH" zsh -c 'source "$1"; v7_sim_pick; echo "rc=$?"' x "$SIMENV" 2>&1)
  check "zsh 里找不到共享机也是 rc=1 + 提示" 'printf "%s" "$zsh_nf" | grep -q "sim-setup.sh" && printf "%s" "$zsh_nf" | tail -1 | grep -qx "rc=1"'
fi
# 调用方：拿不到编号就 exit 2、提示指向 sim-setup.sh；都在问编号那一步就退，不碰 xcodebuild / 锁 / 模拟器
callers_ok=1; callers_bad=""
for c in test.sh sim-reboot.sh "shot.sh default x zh dark $T/nf.png" "shots/shoot-all.sh --no-report --udid default $T/outnf ok" "gate-final.sh $T/gate-nf"; do
  set -- $c; script=$1; shift
  ( unset V7_SIM_SHARED_UDID; PATH="$T/bin-empty:$PATH"; bash "$REPO/scripts/v7/$script" "$@" > "$T/nf-caller.log" 2>&1 ); crc=$?
  if [ $crc -ne 2 ] || ! grep -q "sim-setup.sh" "$T/nf-caller.log"; then callers_ok=0; callers_bad="$callers_bad $script(exit $crc)"; fi
done
check "test.sh / sim-reboot.sh / shot.sh default / shoot-all.sh --udid default / gate-final.sh：拿不到编号都 exit 2 并印 sim-setup.sh 提示${callers_bad}" '[ $callers_ok -eq 1 ]'
check "这几次只问过 xcrun simctl list devices -j（别的 xcrun 调用一个都没有）" '[ -s "$X2LOG" ] && [ "$(sort -u "$X2LOG")" = "simctl list devices -j" ]'

# ---------- b. 两把锁互不相干 ----------
echo "b. 两台机器各排各的队（假机器 A / B 各起一趟，各拍一张 slow = 拿着自己的锁 4 秒）："
newdir b
sa --udid "$UA" "$T/outb-a" slow > "$T/b-a.log" 2>&1 & pa=$!
sa --udid "$UB" "$T/outb-b" slow > "$T/b-b.log" 2>&1 & pb=$!
wait "$pa"; ba=$?; wait "$pb"; bb=$?
sa_t=$(awk -v u="$UA" '$1 == u && $2 == "start" { print $3 }' "$FAKE_DIR/slow.log"); ea_t=$(awk -v u="$UA" '$1 == u && $2 == "end" { print $3 }' "$FAKE_DIR/slow.log")
sb_t=$(awk -v u="$UB" '$1 == u && $2 == "start" { print $3 }' "$FAKE_DIR/slow.log"); eb_t=$(awk -v u="$UB" '$1 == u && $2 == "end" { print $3 }' "$FAKE_DIR/slow.log")
check "两趟都成、各出一张图" '[ $ba -eq 0 ] && [ $bb -eq 0 ] && [ -s "$T/outb-a/slow-zh-dark.png" ] && [ -s "$T/outb-b/slow-zh-dark.png" ]'
check "两段持锁时间有重叠（A ${sa_t}–${ea_t} · B ${sb_t}–${eb_t}）" '[ -n "$sa_t" ] && [ -n "$sb_t" ] && [ "$sb_t" -lt "$ea_t" ] && [ "$sa_t" -lt "$eb_t" ]'
check "跑完两把假锁都放了" '[ ! -e "/tmp/v7-sim-$UA.lock" ] && [ ! -e "/tmp/v7-sim-$UB.lock" ]'
echo "b3. 看门狗认得出按机器算的锁（假机器 A 上 hang，--hang-limit 4）："
sa --hang-limit 4 --udid "$UA" "$T/outb3" hang > "$T/b3.log" 2>&1
b3code=$?
check "hang 被看门狗杀、exit 1、锁放了" '[ $b3code -eq 1 ] && grep -q "^hang-zh-dark	.*看门狗" "$T/outb3/failed.txt" && [ ! -e "/tmp/v7-sim-$UA.lock" ]'

# ---------- c. 让一让只看本锁的队 ----------
echo "c. 别的锁的排队票、锁外的 shot.sh 进程不拖慢这边（不设 V7_NO_YIELD）："
newdir c
LA=$(lock_of "$UA")
mkdir "$LA" && mkdir -p "$LA.queue"
sleep 300 & ownerA=$!; echo "$ownerA fake" > "$LA/owner"
sleep 300 & tkA=$!; TA="$LA.queue/$(( $(date +%s) - 5 ))-$tkA"; : > "$TA"
mkdir -p "$T/scripts/v7"; printf 'exec 2>/dev/null\nsleep 300\n' > "$T/scripts/v7/shot.sh"   # exec 2>/dev/null：收掉它时别让 bash 打印「Terminated」
bash "$T/scripts/v7/shot.sh" & decoy=$!   # 命令行 = bash <…>/scripts/v7/shot.sh：旧代码的 pgrep 正则会把它当成等锁的人
sleep 1
OLD_WAITER_RE='^(/bin/)?bash .*scripts/v7/(shot|test)\.sh'
check "（前提）诱饵进程的命令行能被旧 pgrep 正则匹配到" 'pgrep -f "$OLD_WAITER_RE" | grep -qx "$decoy"'
c0=$(date +%s)
sa --udid "$UB" "$T/outc" ok ok2 > "$T/c.log" 2>&1
ccode=$?; c_dt=$(( $(date +%s) - c0 ))
check "B 上拍两张都成" '[ $ccode -eq 0 ] && [ -s "$T/outc/ok-zh-dark.png" ] && [ -s "$T/outc/ok2-zh-dark.png" ]'
check "用时 ${c_dt}s < 15（旧代码每张拍完要白等满 25 秒）" '[ $c_dt -lt 15 ]'
check "A 的锁和排队票原样还在" '[ -d "$LA" ] && [ "$(cut -d" " -f1 "$LA/owner")" = "$ownerA" ] && [ -e "$TA" ]'
reap "$ownerA" "$tkA" "$decoy"; rm -rf "$LA" "$LA.queue" "$T/scripts"

echo "c2. 本锁自己的活票还是要让（B 的队里有一张活票，它的主人等第一张拍完再来抢锁）："
newdir c2
LB=$(lock_of "$UB")
mkdir -p "$LB.queue"
cat > "$T/waiter.sh" <<'W'
#!/bin/bash
# 假的等锁者：第一张拍完（first-done 出现）后再等 3 秒（盖住 shoot-all 每 2 秒才看一次 shot.sh 退没退的空档），然后每 2 秒试一次拿锁，拿到记一笔、拿 1 秒再放
exec 2>/dev/null   # 被收掉时别让 bash 打印「Terminated」
LOCK=$1
while [ ! -e "$FAKE_DIR/first-done" ]; do sleep 0.5; done
sleep 3
while ! mkdir "$LOCK" 2>/dev/null; do sleep 2; done
echo "$$ waiter" > "$LOCK/owner"; echo waiter >> "$FAKE_DIR/order.log"
sleep 1; rm -rf "$LOCK"
W
bash "$T/waiter.sh" "$LB" & wp=$!   # bash 3.2 没有 ${BASHPID}：票里的 pid 用这个单独进程自己的 pid
: > "$LB.queue/$(date +%s)-$wp"
sa --udid "$UB" "$T/outc2" o1 o2 > "$T/c2.log" 2>&1
c2code=$?
order=$(tr '\n' ' ' < "$FAKE_DIR/order.log")
check "拿锁先后 = 第一张、那位、第二张（实际：${order}）" '[ $c2code -eq 0 ] && [ "$order" = "o1 waiter o2 " ]'
reap "$wp"; rm -rf "$LB" "$LB.queue"   # 等锁者被收掉时可能正拿着锁（没有让一让的旧行为下就会）：连锁一起清，别让后面用 B 的用例卡死

# ---------- d. 两台的图不混 ----------
echo "d. 两台机器的图不许混进一个目录："
newdir d
OUTD="$T/outd"
sa --udid "$UA" "$OUTD" ok > "$T/d1.log" 2>&1; d1=$?
check "A 拍进 OUT 成、run-info 最后一行 sim: 是 A" '[ $d1 -eq 0 ] && [ -s "$OUTD/ok-zh-dark.png" ] && grep "^sim: " "$OUTD/run-info.txt" | tail -1 | grep -q "$UA"'
ri_sum=$(cksum < "$OUTD/run-info.txt"); tsv_sum=$(cksum < "$OUTD/shots.tsv"); fl_sum=$(cksum < "$OUTD/failed.txt")
sa --udid "$UB" "$OUTD" ok2 > "$T/d2.log" 2>&1; d2=$?
check "B 不加 --force 拍进同一目录：exit 2、有拒绝的话、没有新图" '[ $d2 -eq 2 ] && grep -q -- "--force" "$T/d2.log" && [ ! -e "$OUTD/ok2-zh-dark.png" ] && [ ! -e "$OUTD/.partial" ]'
check "被拒绝时 run-info / shots.tsv / failed.txt 一个字节没动，run-info 最后一行 sim: 还是 A" '[ "$(cksum < "$OUTD/run-info.txt")" = "$ri_sum" ] && [ "$(cksum < "$OUTD/shots.tsv")" = "$tsv_sum" ] && [ "$(cksum < "$OUTD/failed.txt")" = "$fl_sum" ] && grep "^sim: " "$OUTD/run-info.txt" | tail -1 | grep -q "$UA"'
sa --force --udid "$UB" "$OUTD" ok2 > "$T/d3.log" 2>&1; d3=$?
check "B 加 --force：exit 0、出图、run-info 最后一行 sim: 是 B" '[ $d3 -eq 0 ] && [ -s "$OUTD/ok2-zh-dark.png" ] && grep "^sim: " "$OUTD/run-info.txt" | tail -1 | grep -q "$UB"'
mkdir -p "$T/outd2"; echo "sim: 老格式没有编号" > "$T/outd2/run-info.txt"
sa --udid "$UB" "$T/outd2" ok > "$T/d4.log" 2>&1; d4=$?
check "没有 UUID 的老 run-info 不查" '[ $d4 -eq 0 ] && [ -s "$T/outd2/ok-zh-dark.png" ]'
UB_LC=$(printf '%s' "$UB" | tr '[:upper:]' '[:lower:]'); sed "s/$UB/$UB_LC/g" "$OUTD/run-info.txt" > "$T/ri.tmp" && mv -f "$T/ri.tmp" "$OUTD/run-info.txt"
sa --udid "$UB" "$OUTD" ok2 > "$T/d5.log" 2>&1; d5=$?
check "run-info 里的编号是小写、这一趟是大写：同一台，不拒绝" '[ $d5 -eq 0 ] && ! grep -q -- "--force" "$T/d5.log"'

# ---------- e. 等锁超时重排 ----------
echo "e1. 等锁超时重排保住位置（shoot-all：lockwait 前两次 exit 6、第三次成）："
newdir e1
e1_t0=$(date +%s)
sa --udid "$UB" "$T/oute1" lockwait > "$T/e1.log" 2>&1; e1code=$?
e1_now=$(date +%s)
since_n=$(grep -c . "$FAKE_DIR/lockwait.since" 2>/dev/null); since_u=$(sort -u "$FAKE_DIR/lockwait.since" 2>/dev/null | grep -c .); since_v=$(head -1 "$FAKE_DIR/lockwait.since" 2>/dev/null)
check "重排后成功、出图" '[ $e1code -eq 0 ] && [ -s "$T/oute1/lockwait-zh-dark.png" ]'
check "三次收到的 V7_SHOT_QUEUE_SINCE 相同、非空、不早于这趟开始（${since_v}）" '[ "${since_n:-0}" -eq 3 ] && [ "$since_u" -eq 1 ] && [ -n "$since_v" ] && [ "$since_v" -ge "$e1_t0" ] && [ "$since_v" -le "$e1_now" ]'

echo "e2. 真 shot.sh 的等锁排队（假 xcrun 在 PATH 里、假机器 C 的锁被活着的假主人占着；真 shot.sh 的三次调用同时排，其中一次在 UTF-8 地区下跑）："
newdir e2
LC=$(lock_of "$UC")
check "（前提）C 的锁不是全局锁" '[ "$LC" = "/tmp/v7-sim-$UC.lock" ] && [ "$LC" != /tmp/v7-sim.lock ]'
now=$(date +%s)
mkdir "$LC" && mkdir -p "$LC.queue"
sleep 300 & ownerC=$!; echo "$ownerC fake" > "$LC/owner"
sleep 300 & compC=$!; TCOMP="$LC.queue/$((now-50))-$compC"; : > "$TCOMP"   # 竞争者：50 秒前到的、主人活着
x0=$(wc -l < "$XLOG")
V7_SHOT_LOCK_TIMEOUT=6 V7_SHOT_QUEUE_SINCE=$((now-100)) bash "$REPO/scripts/v7/shot.sh" "$UC" x zh dark "$T/e2-a.png" > "$T/e2-a.log" 2>&1 & p1=$!   # 带上次的到达时刻：100 秒前
LC_ALL=en_US.UTF-8 V7_SHOT_LOCK_TIMEOUT=6 bash "$REPO/scripts/v7/shot.sh" "$UC" x zh dark "$T/e2-b.png" > "$T/e2-b.log" 2>&1 & p2=$!   # 对照：不带 = 现在到；UTF-8 地区下跑（bash 3.2 会把「变量名后紧跟全角字符」当成变量名，set -u 下炸成 unbound variable、不是 exit 6）
V7_SHOT_LOCK_TIMEOUT=6 V7_SHOT_QUEUE_SINCE=100 bash "$REPO/scripts/v7/shot.sh" "$UC" x zh dark "$T/e2-c.png" > "$T/e2-c.log" 2>&1 & p3=$!   # 位数不对（不是 10 位）的 since：不认，票名用现在
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do   # 等三张票都落下（最多约 4 秒，要早于 6 秒的超时）；机器忙的时候 bash 起得慢
  [ "$(ls "$LC.queue" | wc -l | tr -d ' ')" -ge 4 ] && break; sleep 0.2
done
q_sorted=$(ls "$LC.queue" | sort | tr '\n' ' ')
want_q="$((now-100))-$p1 $((now-50))-$compC "
check "等锁期间排队目录排序后：带 since 的那张在最前、竞争者第二（${q_sorted}）" '[ "$(echo "$q_sorted" | cut -d" " -f1,2) " = "$want_q" ]'
check "不带的（p2）、带了位数不对的 since 的（p3）都排在竞争者后面，票名是现在的 10 位时刻、没有 100- 开头" '[ "$(echo "$q_sorted" | wc -w | tr -d " ")" -eq 4 ] && [ "$(printf "%s\n" $q_sorted | tail -2 | grep -cE "^[0-9]{10}-($p2|$p3)$")" -eq 2 ] && ! printf "%s\n" $q_sorted | grep -q "^100-"'
wait "$p1"; r1=$?; wait "$p2"; r2=$?; wait "$p3"; r3=$?
check "三次都 exit 6（含 UTF-8 地区下那次）" '[ $r1 -eq 6 ] && [ $r2 -eq 6 ] && [ $r3 -eq 6 ]'
check "超时那句同一行带到达时刻和 V7_SHOT_QUEUE_SINCE 提示" 'grep -q "^shot: .*V7_SHOT_QUEUE_SINCE=$((now-100))" "$T/e2-a.log" && [ "$(grep -c . "$T/e2-a.log")" -eq 1 ]'
check "UTF-8 地区下超时那句照常印出（不是 unbound variable）" '[ "$(grep -c . "$T/e2-b.log")" -eq 1 ] && grep -qE "^shot: 等锁 6 秒（V7_SHOT_LOCK_TIMEOUT），放弃（到达时刻 [0-9]{10}；接着排要保住位置就带 V7_SHOT_QUEUE_SINCE=[0-9]{10}）$" "$T/e2-b.log"'
check "退出后它们的票没了、竞争者的票和假主人的锁还在" '[ "$(ls "$LC.queue" | tr "\n" " ")" = "$((now-50))-$compC " ] && [ -e "$TCOMP" ] && [ "$(cut -d" " -f1 "$LC/owner")" = "$ownerC" ]'
check "假 xcrun 一次都没被调（没走过锁）" '[ "$(wc -l < "$XLOG")" -eq "$x0" ]'
reap "$ownerC" "$compC"; rm -rf "$LC" "$LC.queue"

# ---------- s. 静态：「变量名后紧跟全角字符」 ----------
# bash 3.2 在 UTF-8 地区（用户自己的终端有 LANG）下，会把紧跟在变量名后面的任何一个 ≥0x80 的字节（全角标点、汉字、· × … 都算）当成变量名的一部分，
# set -u 下就是 unbound variable（美元符号后面直接是汉字也一样）。LANG 不设时一切正常，所以只在 UTF-8 下才炸。写法一律是 ${变量}。
# 这里扫 scripts/v7/ 下所有 shell 脚本（*.sh、*.env 与首行是 shell 的无扩展名文件）的非整行注释的行；行尾注释里写这种写法也会被扫到（改写法就行）。
echo "s. 静态：scripts/v7/ 下的 shell 脚本里没有「变量名后紧跟全角字符」的写法（整行注释除外）："
static_hits=""
while IFS= read -r f; do
  case "$f" in
    *.sh|*.env) ;;
    *) case "$(head -1 "$f" 2>/dev/null)" in '#!'*sh*) ;; *) continue ;; esac ;;
  esac
  static_hits="$static_hits$(perl -ne 'next if /^\s*#/; while (/\$[A-Za-z_][A-Za-z0-9_]*(?=[\x80-\xff])|\$(?=[\x80-\xff])/g) { print "$ARGV:$.: $&\n" }' "$f")
"
done < <(find "$REPO/scripts/v7" -type f 2>/dev/null)
static_n=$(printf '%s' "$static_hits" | grep -c .)
check "命中 ${static_n} 处（要 0）$(printf '%s' "$static_hits" | grep . | sed "s#^$REPO/##" | head -3 | tr '\n' ' ')" '[ "$static_n" -eq 0 ]'

# ---------- u. UTF-8 地区下真跑 ----------
# 静态那条看不见的路径靠真跑：LC_ALL=en_US.UTF-8 下把带这类变量的几句话各走一遍，要退出码对、整句印出、没有 unbound variable。
# （shoot-all 的「重启」那句要调 xcrun 才走得到，不跑，只靠静态那条。）
echo "u. UTF-8 地区下真跑（LC_ALL=en_US.UTF-8）："
newdir u
UTF=en_US.UTF-8
LC_ALL=$UTF bash "$HERE/shoot-all.sh" --no-report --no-reboot --langs zh --themes dark --udid "$UB" "$T/outu1" ok > "$T/u1.log" 2>&1; u1=$?
check "shoot-all 拍一张成功：exit 0" '[ $u1 -eq 0 ] && [ -s "$T/outu1/ok-zh-dark.png" ]'
check "「稿图里没有，原样拍」整句印出" 'grep -qxF "shoot-all: 「ok」稿图里没有，原样拍（报告里只有实拍、不对照）" "$T/u1.log"'
check "尺寸提示整句印出（假图不是 1206x2622）" 'grep -qF "⚠️ 尺寸 804x1750（不是 iPhone 17 Pro 的 1206x2622）" "$T/u1.log"'
check "run-info 里 scope 那句（… = 1；force=0 …）与收工那句（…reboot=0（约 …）完整" 'grep -qE "^scope: 1 屏 × \[zh\] × \[dark\] = 1；force=0 " "$T/outu1/run-info.txt" && grep -qE "收工：ok=1 skip=0 fail=0 reboot=0（约 [0-9]+ 分；平均 [0-9]+s/张）$" "$T/outu1/run-info.txt"'
LC_ALL=$UTF bash "$HERE/shoot-all.sh" --dry-run --langs zh --themes dark "$T/outu2" ok > "$T/u2.log" 2>&1; u2=$?
check "--dry-run：exit 0、清单那句整句印出" '[ $u2 -eq 0 ] && grep -qxF "shoot-all: 1 屏 × 1 语言 × 1 主题 = 1 组合；已有 0、待拍 1（--dry-run，什么都没拍）" "$T/u2.log"'
LC_ALL=$UTF bash "$HERE/shoot-all.sh" --no-report --no-reboot --max-fail-streak 1 --langs zh --themes dark --udid "$UB" "$T/outu3" crash ok2 > "$T/u3.log" 2>&1; u3=$?
check "--max-fail-streak 1 配会失败的假屏：exit 1、「连着失败…停」那句整句印出" '[ $u3 -eq 1 ] && grep -qxF "shoot-all: 连着失败 1 张，停（看 $T/outu3/failed.txt；模拟器 / 构建好了以后原命令再跑一遍接着拍）" "$T/u3.log"'
LC_ALL=$UTF V7_DD_OVERRIDE="$T/no-such-dd" bash "$REPO/scripts/v7/shot.sh" "$UC" x zh dark "$T/u4.png" > "$T/u4.log" 2>&1; u4=$?
check "真 shot.sh 指向没有 .app 的目录：exit 3、「找不到…先跑 build-check.sh」整句印出（走不到锁）" '[ $u4 -eq 3 ] && grep -qxF "shot: 找不到 $T/no-such-dd/Build/Products/Debug-iphonesimulator/smart tally.app，先跑 build-check.sh" "$T/u4.log"'
check "这几趟的输出里都没有 unbound variable" '! grep -q "unbound variable" "$T/u1.log" "$T/u2.log" "$T/u3.log" "$T/u4.log"'

check "整个自测一次 xcrun 都没调过（假 xcrun 没记任何一笔）" '[ ! -s "$XLOG" ]'
echo "selftest: 过 $pass · 挂 $failn · 用时 $(( $(date +%s) - T_START )) 秒"
if [ $failn -gt 0 ]; then
  echo "--- run1.log"; cat "$T/run1.log"; echo "--- compare.log"; cat "$T/compare.log"
  for f in b-a b-b b3 c c2 d2 d3 d5 e1 e2-a e2-b e2-c u1 u2 u3 u4 dry-all dry-named; do echo "--- $f.log"; cat "$T/$f.log" 2>/dev/null; done
fi
[ $failn -eq 0 ]
