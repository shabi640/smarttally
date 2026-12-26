#!/bin/bash
# v7 AI 第四轮 W9b：eval-run.sh 的令牌守护自检（不上模拟器、不构建，几秒跑完）。
# 背景：经 TEST_RUNNER_ 交给测试进程的环境变量会被 xcodebuild 写进 xcresult（总控 11-13 核实），所以 eval-run.sh 导出的
#       TEST_RUNNER_* 里绝不能有令牌本身。这里用一个每次现编的假令牌把几条路都走一遍：
#   ① 环境里有 ST_RELAY_DEV_BYPASS_TOKEN ⇒ 脚本必须停（exit ≠ 0），输出里不许出现那个值；
#   ② ST_EVAL_UPSTREAM=relay ⇒ 必须停，并说清「会被写进 xcresult」；
#   ③ 终端里已经有名字像令牌的 TEST_RUNNER_ 变量 ⇒ 必须停，输出里不许出现值；
#   ④ 正常的 dry run（script / refuse / bridge + 共用世界），终端里另放一个无关的 *_TOKEN 变量 ⇒ 列出来的 TEST_RUNNER_* 里
#      没有名字像令牌的、没有任何一个值等于假令牌；
#   ⑤ 静态：eval-run.sh 里每一句 `export TEST_RUNNER_…` 的名字都不像令牌。
# 用法：bash scripts/v7/ai/eval-tasks/check-no-token.sh   （全过 exit 0；任何一条不过 exit 1）
set -u
cd "$(dirname "$0")/../../../.." || exit 2
RUN=${CHECK_EVAL_RUN:-scripts/v7/ai/eval-run.sh}     # CHECK_EVAL_RUN：换一份脚本来验这个自检本身会不会红
FAKE="fake-not-a-token-$(date +%s)-$$-$RANDOM"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/w9-check-no-token.XXXXXX") || exit 2
trap 'rm -rf "$TMP"' EXIT
printf '{"id": "check", "steps": [{"wait": 1}]}\n' > "$TMP/tasks.jsonl"
mkdir -p "$TMP/bridge"
fail=0
ok() { echo "check-no-token: ok  $1"; }
bad() { echo "check-no-token: BAD $1"; fail=1; }
NAMES='TOKEN|SECRET|API_?KEY|BEARER|PASSWORD|AUTH'

# ①
out=$(env -i PATH="$PATH" HOME="$HOME" ST_RELAY_DEV_BYPASS_TOKEN="$FAKE" ST_EVAL_DRY_RUN=1 bash "$RUN" "$TMP/tasks.jsonl" "$TMP/out.jsonl" 2>&1); code=$?
if [ $code -ne 0 ] && ! printf '%s' "$out" | grep -qF "$FAKE" && printf '%s' "$out" | grep -q 'xcresult'; then ok "① 环境里有旁路令牌 ⇒ 停下、不报值"; else bad "① exit=$code"; fi
# ②
out=$(env -i PATH="$PATH" HOME="$HOME" ST_EVAL_UPSTREAM=relay ST_EVAL_DRY_RUN=1 bash "$RUN" "$TMP/tasks.jsonl" "$TMP/out.jsonl" 2>&1); code=$?
if [ $code -ne 0 ] && printf '%s' "$out" | grep -q 'xcresult'; then ok "② relay 已去掉 ⇒ 停下、说清原因"; else bad "② exit=$code"; fi
# ③
out=$(env -i PATH="$PATH" HOME="$HOME" TEST_RUNNER_ST_RELAY_DEV_BYPASS_TOKEN="$FAKE" ST_EVAL_DRY_RUN=1 bash "$RUN" "$TMP/tasks.jsonl" "$TMP/out.jsonl" 2>&1); code=$?
if [ $code -ne 0 ] && ! printf '%s' "$out" | grep -qF "$FAKE"; then ok "③ 已有像令牌的 TEST_RUNNER_ 变量 ⇒ 停下、不报值"; else bad "③ exit=$code"; fi
# ④
for up in script refuse bridge; do
  out=$(env -i PATH="$PATH" HOME="$HOME" UNRELATED_TOKEN="$FAKE" ST_EVAL_UPSTREAM=$up ST_EVAL_BRIDGE_DIR="$TMP/bridge" ST_EVAL_SHARED_WORLD=1 \
        ST_EVAL_DRY_RUN=1 bash "$RUN" "$TMP/tasks.jsonl" "$TMP/out.jsonl" 2>&1); code=$?
  listed=$(printf '%s\n' "$out" | grep -E '^ST_EVAL_[A-Z_]+=' || true)
  if [ $code -eq 0 ] && [ -n "$listed" ] && ! printf '%s' "$out" | grep -qF "$FAKE" \
     && ! printf '%s\n' "$listed" | cut -d= -f1 | grep -Eqi "$NAMES" \
     && printf '%s\n' "$listed" | grep -q "^ST_EVAL_UPSTREAM=$up\$"; then
    ok "④ dry run（${up}）：$(printf '%s\n' "$listed" | cut -d= -f1 | tr '\n' ' ')"
  else
    bad "④ dry run（${up}）exit=$code"
  fi
done
# ⑤
exported=$(grep -o 'export TEST_RUNNER_[A-Za-z0-9_]*' "$RUN" | sed 's/^export //' | sort -u)
if [ -n "$exported" ] && ! printf '%s\n' "$exported" | grep -Eqi "$NAMES"; then
  ok "⑤ 脚本里导出的名字：$(printf '%s\n' "$exported" | sort -u | tr '\n' ' ')"
else
  bad "⑤ 脚本里导出了名字像令牌的 TEST_RUNNER_ 变量：$(printf '%s\n' "$exported" | grep -Ei "$NAMES" | tr '\n' ' ')"
fi
if [ $fail -eq 0 ]; then echo "check-no-token: 全过"; else echo "check-no-token: 有不过的"; fi
exit $fail
