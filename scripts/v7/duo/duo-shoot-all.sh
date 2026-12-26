#!/bin/bash
# iPhone Duo 批量实拍（D7a，契约 §9）：稿图里带 `-duo-` 的 41 屏 × {zh,en} × {dark,light}，按屏号里的 out / inp / in-fold / in-split / split 摆姿态，
# 一张一张调 scripts/v7/duo/duo-shot.sh（整趟先拿 Duo 的锁，duo-shot 认得父进程的锁，嵌套不死锁）；拍完出对照报告（duo-report.py）。
# ⚠️ 这一份只在 D7a 写好、`--dry-run` 能列；**真拍归 D7b**（要 Mac 没锁屏、Device Hub 的窗口摸得到：FACTS §4）。
#
# 用法：bash scripts/v7/duo/duo-shoot-all.sh [选项] <out-dir> [id 或编号 …]
#   不给 id = design/v7-street/mockups/screens.html 里全部带 `-duo-` 的屏（去掉 `-ia` 宽板，共 41 屏）；给了只拍那几屏。
#   id 写全名（147-duo-out-street）或只写编号（147）；只认 `-duo-` 的屏，别的报错 exit 2（手机屏用 scripts/v7/shots/shoot-all.sh）。
# 选项：
#   --dry-run             只列清单：每个组合一行（待拍 <组合> <姿态>[ 变体][ 参数 <额外启动参数>]；已有的另计）、每屏查有没有接线 / 姿态对不对 / 变体在不在；不拿锁、不碰模拟器、不要求 .app
#   --force               已有的图也重拍（默认跳过已有 = 断点续拍）
#   --langs zh,en         只拍这些语言（默认 zh,en）
#   --themes dark,light   只拍这些主题（默认 dark,light）
#   --wait <秒>           App 启动后等几秒再截（= duo-shot.sh 的 V7_SHOT_WAIT，默认 9）
#   --no-report           拍完不出对照报告
#   --report-only         不拍，只从 <out-dir> 现有的图出报告（不拿锁、不碰模拟器）
#   --no-pose             安全拍法：**绝不按 Device Hub 的钮**（不开合、不转向，一次 duo-hub 都不调）。只认 Duo 此刻的姿态：这一趟的屏必须是同一种姿态、而且是 out / in-land / in-port 三种之一
#                         （别的姿态要读姿态钮才分得清），否则开拍前就 exit 2；开拍时每一张 duo-shot.sh 用 V7_DUO_NO_POSE=1 只读 devicectl（哪块屏在用 + 设备朝向）核对，
#                         现在不是要的姿态 ⇒ duo-shot exit 15、整趟停（已拍的留着）。拍外屏（147–153、182、183、230、230b、233）前：Duo 开机后确认外屏亮着、是合着的。
#   --keep-booted         收尾不关 Duo 那一台（默认真拍过就 simctl shutdown 它；⛔ 都不退出 Device Hub）
#   --variant-dd <路径>   多窗口变体的 DerivedData（默认 ~/Library/Developer/Xcode/DerivedData/v7-<worktree 名>-multiscene，由 build-multiscene-variant.sh 编）
#   --max-fail-streak <n> 连着失败 n 张就停（默认 6）
# 姿态（docs/v7/duo/D7a-NOTES.md ②，和 MockupScreensDuo.swift / matrix.py 同一条规则）：
#   `-duo-out-` → out；`-duo-inp-` → in-port；`-duo-in-fold` → half；`-duo-in-split` / `-duo-split-` → split-left；其余 `-duo-in-` → in-land。
#   ⛔ 认不出姿态的屏（带 -duo- 但不在上面几条里）一律报错 exit 2，不会悄悄漏拍（236-duo-split-ob-2 就是这样漏过）。
#   顺序：按姿态分组（out → in-land → half → in-port → split-left），同一姿态连着拍，少开合几次。
# 每屏额外的启动参数（见下面的 extra_args_of；拍的时候接在「等样子定了」那个参数后面传给 duo-shot.sh，--dry-run 行尾印出来）：
#   228 -v7U11Sheet currency；229 -v7U11Sheet replace；235 -v7U11Sheet failed（引导第 1 步上开弹层）；233 / 234 -v7ForceDegraded 1（账本打不开，只在调试构建里有）。
# 分屏（split-left：163、236）用多窗口变体：只有它们设 V7_DD_OVERRIDE=<变体 DerivedData>；变体的 .app 不在、或它 Info.plist 里 UIApplicationSupportsMultipleScenes 不是 true
#   ⇒ 这几屏记失败（原因「先跑 build-multiscene-variant.sh」，exit=14）、别的屏照拍；变体记录的提交（v7-variant.txt）和当前 HEAD 不同 ⇒ 印提醒。
# 「等族定了再跑 prepare」的启动参数见下面的 WAIT_FAMILY_ARGS（名字以 D4 为准）。
# 产出（都在 <out-dir>）：
#   <id>-<lang>-<theme>.png   实拍（尺寸按姿态：外屏 1398×2034，内屏 2853×2007 或 2007×2853）；先写 .partial/ 再挪过来，中断不会留下半张图被当成「已有」
#   failed.txt                现在仍然缺图的失败组合：<组合> TAB exit=<n> TAB 时刻 TAB 原因（拍成了会划掉）
#   shots.tsv                 每次尝试一行：时刻 / 组合 / ok|skip|fail / 秒数 / 备注
#   run-info.txt              每趟一段：开拍时刻、仓库头（HEAD 全 40 位）、App 构建时刻、变体信息、范围、收工数字
#   report.html + report-files/   对照报告（duo-report.py）：稿图和实拍并排，四个组合；稿图拷进 report-files/，文件夹拷走照样能看
# exit：0 全拍成；1 有失败 / 连着失败停了；2 参数 / 目录；3 没有 .app / 模拟器；9 摸不到 Device Hub（整趟停，已拍的留着）；15 --no-pose 下 Duo 现在不是这屏要的姿态（整趟停，已拍的留着）；130 被打断。
#   一张图的失败原因照 duo-shot.sh 的 exit 表（failed.txt 里写 exit=<它的 exit>），另加本脚本的 14 = 分屏那几屏（163 / 236）要的多窗口变体不在 / 没开多窗口。
#   3 还包括：这台机器上按名字找不到那台 iPhone Duo（scripts/v7/duo/duo.env；同名不止一台时 V7_DUO_SIM_UDID=<编号> 指定）；整趟开拍前就退，一张不碰。
# 自测口子：环境变量 DUO_SHOT_SCRIPT 换掉 duo-shot.sh（同 shoot-all.sh 的 V7_SHOT_SCRIPT，只给 duo-selftest.sh 用）；设了它时不查 .app、不碰 simctl、不关机。
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
# shellcheck source=duo-lib.sh
source "$HERE/duo-lib.sh"

# 「等样子定了再跑 prepare」的启动参数：D4 已在 financeApp 里接（契约 §2.2）—— startUp 等样子定了、壳把排法交给路由，最多 1 秒（DuoLaunchWait）。
# 变量名没改（还叫 WAIT_FAMILY_ARGS），值是正式名。每一张都传；手机的实拍（shot.sh / shoot-all.sh）不给它。
WAIT_FAMILY_ARGS=(-v7DuoWaitPosture 1)

DUO_SHOT="${DUO_SHOT_SCRIPT:-$HERE/duo-shot.sh}"
FAKE=0; [ -n "${DUO_SHOT_SCRIPT:-}" ] && FAKE=1
SCREENS_HTML="$REPO/design/v7-street/mockups/screens.html"
MOCKUPS="$REPO/design/v7-street/mockups"
FIXTURE_SWIFT="$REPO/finance/V7/Screens/Duo/MockupScreensDuo.swift"
DEFAULT_APP="${V7_DD_OVERRIDE:-$HOME/Library/Developer/Xcode/DerivedData/v7-$(basename "$REPO")}/Build/Products/Debug-iphonesimulator/smart tally.app"

usage() { awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"; }

FORCE=0; LANGS="zh,en"; THEMES="dark,light"; WAIT=""; REPORT=1; REPORT_ONLY=0; KEEP_BOOTED=0; DRY=0; MAX_STREAK=6; NO_POSE=0
VARIANT_DD=""; OUT=""; WANT=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --force) FORCE=1 ;;
    --langs) LANGS="${2:?--langs 要一个值}"; shift ;;
    --themes) THEMES="${2:?--themes 要一个值}"; shift ;;
    --wait) WAIT="${2:?--wait 要一个值}"; shift ;;
    --no-report) REPORT=0 ;;
    --report-only) REPORT_ONLY=1 ;;
    --keep-booted) KEEP_BOOTED=1 ;;
    --no-pose) NO_POSE=1 ;;
    --variant-dd) VARIANT_DD="${2:?--variant-dd 要一个值}"; shift ;;
    --max-fail-streak) MAX_STREAK="${2:?--max-fail-streak 要一个值}"; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "duo-shoot-all: 不认识的选项 $1（--help 看用法）"; exit 2 ;;
    *) if [ -z "$OUT" ]; then OUT="$1"; else WANT+=("$1"); fi ;;
  esac
  shift
done
if [ -z "$OUT" ]; then usage; exit 2; fi
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
[ -n "$VARIANT_DD" ] || VARIANT_DD="$HOME/Library/Developer/Xcode/DerivedData/v7-$(basename "$REPO")-multiscene"
VARIANT_APP="$VARIANT_DD/Build/Products/Debug-iphonesimulator/smart tally.app"
case "$MAX_STREAK" in ''|*[!0-9]*) echo "duo-shoot-all: --max-fail-streak 要一个数字"; exit 2 ;; esac
LANG_LIST=$(echo "$LANGS" | tr ',' ' '); THEME_LIST=$(echo "$THEMES" | tr ',' ' ')
for l in $LANG_LIST; do case "$l" in zh|en) ;; *) echo "duo-shoot-all: 语言只认 zh / en：$l"; exit 2 ;; esac; done
for t in $THEME_LIST; do case "$t" in dark|light) ;; *) echo "duo-shoot-all: 主题只认 dark / light：$t"; exit 2 ;; esac; done
n_l=$(echo $LANG_LIST | wc -w | tr -d ' '); n_t=$(echo $THEME_LIST | wc -w | tr -d ' ')

# ---------- 屏号与姿态 ----------
[ -f "$SCREENS_HTML" ] || { echo "duo-shoot-all: 找不到 $SCREENS_HTML"; exit 2; }
# 稿图里全部带 -duo- 的屏（去掉 -ia 宽板），按文件里的顺序
ALL_DUO=$(grep -o "S\.push(\['[^']*'" "$SCREENS_HTML" | sed "s/^S\.push(\['//; s/'\$//" | grep -- '-duo-' | grep -v -- '-ia$')

# 姿态（docs/v7/duo/D7a-NOTES.md ②）
duo_pose_of() {
  case "$1" in
    *-duo-out-*) echo out ;;
    *-duo-inp-*) echo in-port ;;
    *-duo-in-fold*) echo half ;;
    *-duo-in-split*) echo split-left ;;
    *-duo-split-*) echo split-left ;;
    *-duo-in-*) echo in-land ;;
    *) echo "" ;;
  esac
}
# 每屏额外的启动参数（空 = 没有）。-v7U11Sheet 走 UserDefaults 参数域，OnboardingStartPage.openDebugSheet() 读（currency / replace / failed）；
# -v7ForceDegraded 1 只在调试构建里有（SharedModelContainer.swift：压过夹具 = 空内存库 + 降级）。其余屏不要额外参数。
extra_args_of() {
  case "$1" in
    228-*) echo "-v7U11Sheet currency" ;;
    229-*) echo "-v7U11Sheet replace" ;;
    235-*) echo "-v7U11Sheet failed" ;;
    233-*|234-*) echo "-v7ForceDegraded 1" ;;
    *) echo "" ;;
  esac
}
# 稿图 `{ duo: '…' }` 那一项的第一个词应该是：out ↔ out、inp ↔ in-port、其余 ↔ inl
duo_class_of_pose() {
  case "$1" in out) echo out ;; in-port) echo inp ;; *) echo inl ;; esac
}

IDS=()
add_id() { local x; for x in ${IDS[@]+"${IDS[@]}"}; do [ "$x" = "$1" ] && return 0; done; IDS+=("$1"); }
if [ ${#WANT[@]} -eq 0 ]; then
  for id in $ALL_DUO; do add_id "$id"; done
else
  for w in "${WANT[@]}"; do
    hit=0
    for id in $ALL_DUO; do [ "$id" = "$w" ] && { add_id "$id"; hit=1; }; done
    if [ $hit -eq 0 ]; then for id in $ALL_DUO; do case "$id" in "$w"-*) add_id "$id"; hit=1 ;; esac; done; fi
    if [ $hit -eq 0 ]; then
      echo "duo-shoot-all: 「${w}」不是 Duo 的屏（只认 screens.html 里带 -duo- 的屏号；手机屏用 scripts/v7/shots/shoot-all.sh）"; exit 2
    fi
  done
fi
[ ${#IDS[@]} -gt 0 ] || { echo "duo-shoot-all: 稿图里一屏带 -duo- 的都没有（${SCREENS_HTML}）"; exit 2; }
# 认不出姿态的屏：报错退出（下面按姿态分组只收认得的，不拦的话它就悄悄没了）
UNKNOWN_POSE=""
for id in "${IDS[@]}"; do [ -n "$(duo_pose_of "$id")" ] || UNKNOWN_POSE="$UNKNOWN_POSE $id"; done
if [ -n "$UNKNOWN_POSE" ]; then
  echo "duo-shoot-all: 认不出姿态的屏：${UNKNOWN_POSE}（屏号要带 -duo-out- / -duo-inp- / -duo-in-… / -duo-split-…；新的写法先在 duo_pose_of 里加一条，再同步 duo-report.py / matrix.py / MockupScreensDuo.swift）"; exit 2
fi
# 按姿态分组：out → in-land → half → in-port → split-left（同一姿态连着拍；组内照稿图顺序）
ORDERED=()
for rank_pose in out in-land half in-port split-left; do
  for id in "${IDS[@]}"; do
    [ "$(duo_pose_of "$id")" = "$rank_pose" ] && ORDERED+=("$id")
  done
done
[ ${#ORDERED[@]} -eq ${#IDS[@]} ] || { echo "duo-shoot-all: 内部不一致：${#IDS[@]} 屏里只有 ${#ORDERED[@]} 屏排进了姿态分组（duo_pose_of 给了 rank_pose 列表里没有的姿态）"; exit 2; }
# --no-pose：只认当前姿态，所以这一趟的屏要是同一种姿态、而且是脚本不按钮也核得清的三种（out / in-land / in-port）
if [ $NO_POSE -eq 1 ]; then
  NP_POSES=""
  for id in "${ORDERED[@]}"; do
    p=$(duo_pose_of "$id")
    case "$p" in out|in-land|in-port) ;; *) echo "duo-shoot-all: --no-pose 只认 out / in-land / in-port 三种姿态（$id 是 $p：打开 / 半开 / 分屏要读姿态钮才分得清）；把它去掉、或不加 --no-pose"; exit 2 ;; esac
    case " $NP_POSES " in *" $p "*) ;; *) NP_POSES="$NP_POSES $p" ;; esac
  done
  if [ "$(echo $NP_POSES | wc -w | tr -d ' ')" -ne 1 ]; then
    echo "duo-shoot-all: --no-pose 一趟只能拍一种姿态（现在选了：${NP_POSES# }）；分开点名拍（先摆好姿态再拍，摆姿态不归这个脚本）"; exit 2
  fi
  NP_POSE="${NP_POSES# }"
fi
TOTAL=$(( ${#ORDERED[@]} * n_l * n_t ))
FAILED="$OUT/failed.txt"; TSV="$OUT/shots.tsv"

is_png() { [ -s "$1" ] && [ "$(head -c 8 "$1" | od -An -tx1 | tr -d ' \n')" = "89504e470d0a1a0a" ]; }
unfail() {  # failed.txt 里划掉这一组合
  local tmp="$FAILED.tmp.$$"
  [ -f "$FAILED" ] || return 0
  awk -F'\t' -v n="$1" '$1 != n' "$FAILED" > "$tmp" && mv -f "$tmp" "$FAILED"
}

# ---------- 多窗口变体（只给 split-left 的屏 = 163、236）----------
# 印原因；空 = 变体可用
variant_problem() {
  local v
  [ -d "$VARIANT_APP" ] || { echo "多窗口变体不在（${VARIANT_APP}）：先跑 scripts/v7/duo/build-multiscene-variant.sh"; return; }
  v=$(plutil -extract UIApplicationSceneManifest.UIApplicationSupportsMultipleScenes raw -o - "$VARIANT_APP/Info.plist" 2>/dev/null)
  [ "$v" = "true" ] || echo "多窗口变体里 UIApplicationSupportsMultipleScenes 不是 true（读到「${v:-空}」）：先跑 scripts/v7/duo/build-multiscene-variant.sh"
}
# 变体记录的提交（build-multiscene-variant.sh 写在 <变体 DerivedData>/v7-variant.txt 的 `HEAD: <40 位>` 一行）
variant_recorded_head() { awk -F': ' '$1 == "HEAD" { print $2; exit }' "$VARIANT_DD/v7-variant.txt" 2>/dev/null; }
variant_head_note() {  # 印提醒；空 = 没有要提醒的
  local rec cur
  cur=$(git -C "$REPO" rev-parse HEAD 2>/dev/null)
  rec=$(variant_recorded_head)
  if [ -z "$rec" ]; then echo "变体里没有 v7-variant.txt / 没记提交：不知道它是哪个提交编的，分屏那几屏（163 / 236）的图可能不是这一版代码（重跑 build-multiscene-variant.sh）"
  elif [ "$rec" != "$cur" ]; then echo "变体编的是 ${rec:0:8}，当前 HEAD 是 ${cur:0:8}：分屏那几屏（163 / 236）的图可能不是这一版代码（重跑 build-multiscene-variant.sh）"
  fi
}
any_variant=0
for id in "${ORDERED[@]}"; do [ "$(duo_pose_of "$id")" = "split-left" ] && any_variant=1; done

# 稿图里每屏 `{ duo: '…' }` 那一项（用来核姿态规则）：<id>\t<值>
annotations() {
  python3 -I - "$SCREENS_HTML" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
pos = [(m.start(), m.group(1)) for m in re.finditer(r"S\.push\(\['([^']+)'", text)]
for i, (start, sid) in enumerate(pos):
    end = pos[i + 1][0] if i + 1 < len(pos) else len(text)
    m = re.search(r"\{\s*duo:\s*'([^']*)'\s*\}", text[start:end])
    if m and "-duo-" in sid:
        print(sid + "\t" + m.group(1))
PY
}
ANNOT=$(annotations)
# 对不上的屏印提醒（姿态规则 ↔ 稿图 duo: 那一项）
check_poses() {
  local id pose cls ann
  for id in "${ORDERED[@]}"; do
    pose=$(duo_pose_of "$id"); cls=$(duo_class_of_pose "$pose")
    ann=$(printf '%s\n' "$ANNOT" | awk -F'\t' -v i="$id" '$1 == i { print $2; exit }')
    if [ -z "$ann" ]; then echo "duo-shoot-all: ⚠️ ${id}：screens.html 里没找到 { duo: … } 那一项，姿态 $pose 没法核对"
    elif [ "${ann%% *}" != "$cls" ]; then echo "duo-shoot-all: ⚠️ ${id}：按屏号摆 ${pose}（对应 duo: '$cls …'），稿图写的是 duo: '$ann'，对不上"
    fi
  done
}

# ---------- 只出报告 ----------
run_report() {
  python3 -I "$HERE/duo-report.py" "$OUT" "$MOCKUPS" "$OUT/report.html" --langs "$LANGS" --themes "$THEMES" || echo "duo-shoot-all: duo-report.py 失败（exit $?）"
}
if [ $REPORT_ONLY -eq 1 ]; then
  [ -d "$OUT" ] || { echo "duo-shoot-all: --report-only 要 <out-dir> 已经存在：$OUT"; exit 2; }
  run_report
  exit 0
fi

# ---------- 只列清单 ----------
if [ $DRY -eq 1 ]; then
  have=0; todo=0; unwired=0
  check_poses
  for id in "${ORDERED[@]}"; do
    pose=$(duo_pose_of "$id"); tag=""; [ "$pose" = "split-left" ] && tag=" 变体"
    xtra=$(extra_args_of "$id"); [ -n "$xtra" ] && tag="$tag 参数 $xtra"
    if ! grep -qF "\"$id\"" "$FIXTURE_SWIFT" 2>/dev/null; then
      echo "未接线 ${id}（$FIXTURE_SWIFT 里没有这个 id 的字面量）"; unwired=$((unwired+1))
    fi
    for lang in $LANG_LIST; do for theme in $THEME_LIST; do
      f="$OUT/$id-$lang-$theme.png"
      if [ $FORCE -eq 0 ] && is_png "$f"; then have=$((have+1)); else todo=$((todo+1)); echo "待拍 $id-$lang-$theme $pose$tag"; fi
    done; done
  done
  if [ $any_variant -eq 1 ]; then
    vp=$(variant_problem)
    if [ -n "$vp" ]; then echo "duo-shoot-all: ⚠️ $vp"; else echo "duo-shoot-all: 变体在：$VARIANT_APP"; vn=$(variant_head_note); [ -n "$vn" ] && echo "duo-shoot-all: ⚠️ $vn"; fi
  fi
  [ $NO_POSE -eq 1 ] && echo "duo-shoot-all: --no-pose：只认 Duo 此刻的姿态（要 $NP_POSE），绝不按 Device Hub 的钮；开拍时现在不是这个姿态就 exit 15 停"
  [ $unwired -gt 0 ] && echo "duo-shoot-all: 未接线 $unwired 屏"
  echo "duo-shoot-all: ${#ORDERED[@]} 屏 × $n_l 语言 × $n_t 主题 = $TOTAL 组合；已有 ${have}、待拍 ${todo}（--dry-run，什么都没拍）"
  exit 0
fi

# ---------- 跑之前的检查 ----------
[ -f "$DUO_SHOT" ] || { echo "duo-shoot-all: 找不到 $DUO_SHOT"; exit 2; }
STALE=""
if [ $FAKE -eq 0 ]; then
  need_default=0
  for id in "${ORDERED[@]}"; do [ "$(duo_pose_of "$id")" != "split-left" ] && need_default=1; done
  if [ $need_default -eq 1 ] && [ ! -d "$DEFAULT_APP" ]; then echo "duo-shoot-all: 找不到 $DEFAULT_APP —— 先在 $REPO 跑 bash scripts/v7/build-check.sh"; exit 3; fi
  duo_need_sim || exit 3   # 空编号时下面那句 grep -qF "" 恒真，查不出「没找到」：先判空
  if ! xcrun simctl list devices 2>/dev/null | grep -qF "$DUO_SIM_UDID"; then echo "duo-shoot-all: Duo 模拟器 $DUO_SIM_UDID 不存在（V7_DUO_SIM_UDID 手动指定的编号这台机器上没有？）"; exit 3; fi
  if [ -d "$DEFAULT_APP" ]; then
    APP_T=$(stat -f '%m' "$DEFAULT_APP"); SRC_T=$(git -C "$REPO" log -1 --format=%ct -- finance PayLogWidget 2>/dev/null)
    if [ -n "$SRC_T" ] && [ "$APP_T" -lt "$SRC_T" ]; then
      STALE="⚠️ App（$(date -r "$APP_T" '+%m-%d %H:%M')）比最后一个改 finance/ 的提交（$(date -r "$SRC_T" '+%m-%d %H:%M')）旧：先 bash scripts/v7/build-check.sh"
      echo "duo-shoot-all: $STALE"
    fi
  fi
fi
check_poses
VARIANT_PROBLEM=""
if [ $any_variant -eq 1 ]; then
  VARIANT_PROBLEM=$(variant_problem)
  if [ -n "$VARIANT_PROBLEM" ]; then echo "duo-shoot-all: ⚠️ ${VARIANT_PROBLEM}（split-left 的屏 163 / 236 会记失败，别的屏照拍）"
  else vn=$(variant_head_note); [ -n "$vn" ] && echo "duo-shoot-all: ⚠️ $vn"; fi
fi
mkdir -p "$OUT/.partial" || exit 2
touch "$FAILED"
[ -f "$TSV" ] || printf 'time\tname\tresult\tseconds\tnote\n' > "$TSV"
duo_lock "duo-shoot-all" || exit 6   # 整趟拿 Duo 的锁（嵌套：duo-shot.sh 认得 DUO_LOCK_HELD）

ok=0; skip=0; fail=0; streak=0; attempted=0; STOP_REASON=""; STOP_CODE=0; k=0; T0=$(date +%s)
{
  echo "== $(date '+%Y-%m-%d %H:%M:%S') 开拍"
  echo "repo: $REPO @ $(git -C "$REPO" rev-parse HEAD 2>/dev/null) ($(git -C "$REPO" branch --show-current 2>/dev/null))"
  if [ $FAKE -eq 1 ]; then echo "app: （自测：DUO_SHOT_SCRIPT 换了 duo-shot，不查 .app）"
  elif [ -d "$DEFAULT_APP" ]; then echo "app: $(stat -f '%Sm' -t '%Y-%m-%d %H:%M:%S' "$DEFAULT_APP") 构建${STALE:+ $STALE}"
  else echo "app: 没有默认构建（只拍变体）"; fi
  if [ $any_variant -eq 1 ]; then
    echo "variant: $VARIANT_DD · ${VARIANT_PROBLEM:-可用} · 记录的提交 $(variant_recorded_head)"
  else echo "variant: 这趟没有分屏那一屏，不用"; fi
  echo "sim: Duo ${DUO_SIM_UDID:-（自测：不用模拟器）}"
  echo "scope: ${#ORDERED[@]} 屏 × [$LANG_LIST] × [$THEME_LIST] = ${TOTAL}；force=$FORCE wait=${WAIT:-9} max-fail-streak=$MAX_STREAK wait-family-args=${WAIT_FAMILY_ARGS[*]} no-pose=$NO_POSE${NP_POSE:+（只认 $NP_POSE，不按任何钮）}"
} >> "$OUT/run-info.txt"

finish() {
  rm -rf "$OUT/.partial"
  if [ "${DUO_LOCK_MINE:-}" = "1" ]; then rm -rf "$DUO_LOCK"; fi
}
trap finish EXIT
on_interrupt() {
  echo; echo "duo-shoot-all: 被打断（已拍的都留着，原命令再跑一遍从断点接着拍）"
  echo "== $(date '+%Y-%m-%d %H:%M:%S') 被打断：ok=$ok skip=$skip fail=$fail" >> "$OUT/run-info.txt"
  exit 130
}
trap on_interrupt INT TERM

# 失败原因（人话）
explain() {  # <code> <log>
  local last
  last=$(printf '%s' "$2" | grep -v '^$' | tail -1 | tr '\t\n' '  ')
  case "$1" in
    0) echo "duo-shot 没报错但没出图：$last" ;;
    3) echo "没有 .app（先 build-check.sh）：$last" ;;
    4) echo "装不上 App：$last" ;;
    5) echo "起不来 App（simctl launch）：$last" ;;
    6) echo "等 Duo 的锁超时：$last" ;;
    7) echo "截图失败：$last" ;;
    8) echo "截之前 App 已不在（闪退 / 没起来）：$last" ;;
    9) echo "摸不到 Device Hub（Mac 锁屏 / 窗口不在台前调度当前组）：$last" ;;
    10) echo "按了姿态钮 / 转向但没变过去：$last" ;;
    11) echo "截出来的尺寸不对（姿态没到位）：$last" ;;
    12) echo "分屏没成（多窗口变体没开 / 没并排 / 没盖上占位）：$last" ;;
    13) echo "Duo 模拟器没起来：$last" ;;
    15) echo "--no-pose：Duo 现在不是这屏要的姿态（没按任何钮、没拍）：$last" ;;
    70) echo "duo-hub 编不出来：$last" ;;
    *) echo "exit $1：$last" ;;
  esac
}
record_fail() {  # <name> <code> <reason>
  unfail "$1"
  printf '%s\t%s\t%s\t%s\n' "$1" "exit=$2" "$(date '+%Y-%m-%d %H:%M:%S')" "$3" >> "$FAILED"
}

# ---------- 逐张拍 ----------
for id in "${ORDERED[@]}"; do
  pose=$(duo_pose_of "$id"); is_variant=0; [ "$pose" = "split-left" ] && is_variant=1
  EXTRA_ARGS=(); read -r -a EXTRA_ARGS <<< "$(extra_args_of "$id")"   # 这一屏额外的启动参数（多数屏是空）
  for lang in $LANG_LIST; do
    for theme in $THEME_LIST; do
      k=$((k+1)); name="$id-$lang-$theme"; dest="$OUT/$name.png"
      if [ $FORCE -eq 0 ] && is_png "$dest"; then
        skip=$((skip+1)); unfail "$name"
        printf '%s\t%s\tskip\t0\t\n' "$(date '+%H:%M:%S')" "$name" >> "$TSV"
        continue
      fi
      if [ $is_variant -eq 1 ] && [ -n "$VARIANT_PROBLEM" ]; then
        # 前提不在：不是模拟器的毛病，不算进「连着失败」
        fail=$((fail+1)); record_fail "$name" 14 "$VARIANT_PROBLEM"
        printf '%s\t%s\tfail\t0\texit=14 %s\n' "$(date '+%H:%M:%S')" "$name" "$VARIANT_PROBLEM" >> "$TSV"
        echo "duo-shoot-all: [$k/$TOTAL] $name 失败 exit=14 —— $VARIANT_PROBLEM"
        continue
      fi
      tmp="$OUT/.partial/$name.png"; logf="$OUT/.partial/$name.log"
      rm -f "$tmp" "$logf"
      envp=()
      [ -n "$WAIT" ] && envp+=("V7_SHOT_WAIT=$WAIT")
      [ $is_variant -eq 1 ] && envp+=("V7_DD_OVERRIDE=$VARIANT_DD")
      [ $NO_POSE -eq 1 ] && envp+=("V7_DUO_NO_POSE=1")
      attempted=$((attempted+1)); t0=$(date +%s)
      env ${envp[@]+"${envp[@]}"} bash "$DUO_SHOT" "$pose" "$id" "$lang" "$theme" "$tmp" "${WAIT_FAMILY_ARGS[@]}" ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"} > "$logf" 2>&1
      code=$?
      dt=$(( $(date +%s) - t0 )); log=$(cat "$logf" 2>/dev/null); rm -f "$logf"
      if [ "$code" -eq 0 ] && is_png "$tmp"; then
        mv -f "$tmp" "$dest"; ok=$((ok+1)); streak=0; unfail "$name"
        dims=$(sips -g pixelWidth -g pixelHeight "$dest" 2>/dev/null | awk '/pixelWidth/{w=$2} /pixelHeight/{h=$2} END{print w"x"h}')
        printf '%s\t%s\tok\t%s\t%s %s\n' "$(date '+%H:%M:%S')" "$name" "$dt" "$pose" "$dims" >> "$TSV"
        echo "duo-shoot-all: [$k/$TOTAL] $name ok ${dt}s（$pose ${dims}）"
        continue
      fi
      rm -f "$tmp"; fail=$((fail+1)); streak=$((streak+1))
      reason=$(explain "$code" "$log")
      record_fail "$name" "$code" "$reason"
      printf '%s\t%s\tfail\t%s\texit=%s %s\n' "$(date '+%H:%M:%S')" "$name" "$dt" "$code" "$reason" >> "$TSV"
      echo "duo-shoot-all: [$k/$TOTAL] $name 失败 exit=$code —— $reason"
      if [ "$code" -eq 9 ]; then
        STOP_REASON="摸不到 Device Hub（exit 9）：整趟停，已拍的留着。要 Mac 没锁屏、Device Hub 的窗口在台前调度当前组里（FACTS §4）；好了以后原命令再跑一遍接着拍"
        STOP_CODE=9; break 3
      fi
      if [ "$code" -eq 15 ]; then
        STOP_REASON="--no-pose：Duo 现在不是这屏要的姿态（exit 15）：整趟停，已拍的留着，没按任何钮。把 Duo 摆成要的姿态（摆姿态不归这个脚本），原命令再跑一遍接着拍"
        STOP_CODE=15; break 3
      fi
      if [ "$streak" -ge "$MAX_STREAK" ]; then
        STOP_REASON="连着失败 $streak 张，停（看 ${FAILED}；模拟器 / 构建好了以后原命令再跑一遍接着拍）"
        STOP_CODE=1; break 3
      fi
    done
  done
done

# ---------- 收尾 ----------
mins=$(( ($(date +%s) - T0 + 59) / 60 ))
nf=$(grep -c . "$FAILED" 2>/dev/null); nf=${nf:-0}
[ -n "$STOP_REASON" ] && echo "duo-shoot-all: $STOP_REASON"
# 真拍过的话把 Duo 那一台关机（--keep-booted 不关）；⛔ 不退出 Device Hub。自测口子（DUO_SHOT_SCRIPT）不碰 simctl
if [ $FAKE -eq 0 ] && [ $attempted -gt 0 ] && [ $KEEP_BOOTED -eq 0 ]; then
  duo_t 90 xcrun simctl shutdown "$DUO_SIM_UDID" >/dev/null 2>&1 && echo "duo-shoot-all: Duo 模拟器已关机（--keep-booted 可留着；Device Hub 没动）"
fi
echo "duo-shoot-all: 完 —— 拍成 $ok · 跳过已有 $skip · 失败 ${fail}（共 $TOTAL 组合，用时约 $mins 分）；failed.txt 现有 $nf 行$([ "$nf" -gt 0 ] && echo '（原命令再跑一遍只补拍缺的）')"
echo "== $(date '+%Y-%m-%d %H:%M:%S') 收工：ok=$ok skip=$skip fail=${fail}（约 $mins 分）${STOP_REASON:+ · 提前停：$STOP_REASON}" >> "$OUT/run-info.txt"
if [ $REPORT -eq 1 ]; then run_report; fi
[ "$STOP_CODE" -ne 0 ] && exit "$STOP_CODE"
[ "$fail" -eq 0 ]
