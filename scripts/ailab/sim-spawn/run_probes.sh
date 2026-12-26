#!/bin/zsh
# usage: run_probes.sh <udid> <bin> <ailab_root_copy> <logdir> <ref_commit> P1 [P2 ...]
#
# One `--only Pn --update-golden` run per probe inside the iOS simulator, against a COPY of scripts/ailab that lives
# outside this repo (and outside any git checkout), so each probe's golden lands as soon as it finishes; right after,
# that probe's body lines (lines not starting with `#`) are compared with <ref_commit>'s committed golden.
# Disk: needs >= 7.60 GiB free before each probe; a watchdog stops the probe if free space drops below 7.30 GiB.
# Why per probe, and how the binary is built: README.md next to this file.
set -u
if (( $# < 6 )); then
  echo "usage: ${0:t} <udid> <bin> <ailab_root_copy> <logdir> <ref_commit> P1 [P2 ...]" >&2
  exit 2
fi
UDID=$1; BIN=$2; ROOT=$3; LOGDIR=$4; REF=$5; shift 5
G=${0:A:h}
PY=${AILAB_PYTHON:-python3}

# The repo is wherever this script lives (any worktree of it).
REPO=$(git -C "$G" rev-parse --show-toplevel 2>/dev/null) || { echo "refusing: cannot find the git repo of $G" >&2; exit 8; }
REPO=${REPO:A}
[[ -x "$BIN" ]] || { echo "refusing: $BIN is not an executable" >&2; exit 8; }
[[ -d "$ROOT" ]] || { echo "refusing: root copy $ROOT does not exist" >&2; exit 8; }
ROOT=${ROOT:A}
# --update-golden writes into $ROOT/golden: never let it touch a tracked golden.
case "$ROOT/" in
  "$REPO/"*) echo "refusing: root copy $ROOT is inside the repo $REPO; copy scripts/ailab somewhere outside it" >&2; exit 8;;
esac
if [[ "$(git -C "$ROOT" rev-parse --is-inside-work-tree 2>/dev/null)" == "true" ]]; then
  echo "refusing: root copy $ROOT is inside a git checkout ($(git -C "$ROOT" rev-parse --show-toplevel)); use a plain copy" >&2
  exit 8
fi
[[ -d "$ROOT/golden" && -d "$ROOT/corpus" ]] || { echo "refusing: $ROOT has no golden/ or corpus/ (not a copy of scripts/ailab)" >&2; exit 8; }
git -C "$REPO" rev-parse --verify --quiet "$REF^{commit}" >/dev/null || { echo "refusing: $REF is not a commit in $REPO" >&2; exit 8; }

mkdir -p "$LOGDIR"
freegib() { "$PY" -c "import shutil;print(round(shutil.disk_usage('/').free/2**30,2))"; }
for P in "$@"; do
  f=$(freegib)
  "$PY" -c "import sys; sys.exit(0 if $f >= 7.6 else 1)" || { echo "$P: disk $f < 7.60, stopping" | tee -a "$LOGDIR/summary.txt"; exit 9; }
  LOG=$LOGDIR/$P.log
  m0=$(stat -f %m "$ROOT/golden/$P.txt" 2>/dev/null || echo none)
  echo "start $(date -u +%FT%TZ) $P udid=$UDID bin=$(shasum -a 256 "$BIN" | cut -c1-16) free=$f" > "$LOG"
  xcrun simctl spawn "$UDID" "$BIN" --root "$ROOT" --update-golden --only "$P" >> "$LOG" 2>&1 &
  pid=$!
  while kill -0 $pid 2>/dev/null; do
    f=$(freegib)
    if "$PY" -c "import sys; sys.exit(0 if $f < 7.3 else 1)"; then
      echo "watchdog: free $f < 7.30, killing $P" >> "$LOG"; pkill -TERM -f "$BIN"; kill $pid 2>/dev/null
    fi
    sleep 20
  done
  wait $pid; rc=$?
  n=$(grep -c '^USAGE' "$LOG")
  echo "end $(date -u +%FT%TZ) $P exit=$rc calls=$n" >> "$LOG"
  m1=$(stat -f %m "$ROOT/golden/$P.txt" 2>/dev/null || echo none)
  if [ "$m0" = "$m1" ]; then res="NOT WRITTEN (golden file unchanged)"; else
  res=$("$PY" - "$ROOT/golden/$P.txt" "$REPO" "$REF" "$P" <<'PY'
import sys, subprocess
p, repo, ref, pid = sys.argv[1:5]
def body(t):
    ls = t.split("\n")
    if ls and ls[-1] == "": ls.pop()
    return [l for l in ls if not l.startswith("#")]
old = subprocess.run(["git","-C",repo,"show",f"{ref}:scripts/ailab/golden/{pid}.txt"],capture_output=True,text=True,check=True).stdout
new = open(p, encoding="utf-8").read()
a, b = body(old), body(new)
if a == b: print(f"identical ({len(a)} body lines)")
else:
    import difflib
    d = [x for x in difflib.unified_diff(a, b, lineterm="", n=0) if x[:1] in "+-" and not x.startswith(("+++","---"))]
    print(f"DIFFERS ({len(d)} changed lines of {len(a)})")
PY
)
  fi
  echo "$P exit=$rc calls=$n $(sed -n 1p "$LOG" | awk '{print $2}') → $(date -u +%T) : $res" | tee -a "$LOGDIR/summary.txt"
done
