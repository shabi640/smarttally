#!/usr/bin/env python3
# 类型深度量具（照 memory paylog-swiftui-type-depth-crash 第 1 条）：
#   nm -a <View>.o → `Md` 符号 → swift-demangle --expand → 缩进树
#   genD = 根到叶路径上 BoundGeneric* / OpaqueType / Tuple / FunctionType 的最大嵌套数
#   opqD = 同路径上 OpaqueType 的最大嵌套数
#   峰值 ≈ genD*1216 + opqD*7184
import subprocess, sys, re, os

GEN = ("BoundGeneric", "OpaqueType", "Tuple", "FunctionType")

def symbols(objpath):
    out = subprocess.run(["nm", "-a", objpath], capture_output=True, text=True).stdout
    syms = set()
    for line in out.split("\n"):
        parts = line.split()
        if not parts: continue
        s = parts[-1]
        if s.startswith("_$s") and s.endswith("Md"):
            syms.add(s[1:])
    return sorted(syms)

def demangle(syms):
    p = subprocess.run(["xcrun", "swift-demangle", "--expand"],
                       input="\n".join(syms), capture_output=True, text=True)
    return p.stdout

def measure(text):
    best = (0, 0, 0, None)   # peak, genD, opqD, symbol
    cur_sym = None
    stack = []   # (indent, gen_count, opq_count)
    local_best = (0, 0)
    def flush():
        nonlocal best, local_best, cur_sym
        if cur_sym is None: return
        g, o = local_best
        peak = g * 1216 + o * 7184
        if peak > best[0]:
            best_ = (peak, g, o, cur_sym)
            return best_
        return None
    results = []
    for line in text.split("\n"):
        if line.startswith("Demangling for "):
            r = flush()
            if r: best = r
            cur_sym = line[len("Demangling for "):].strip()
            stack = []
            local_best = (0, 0)
            continue
        m = re.match(r"^(\s*)kind=(\w+)", line)
        if not m:
            continue
        indent = len(m.group(1))
        kind = m.group(2)
        while stack and stack[-1][0] >= indent:
            stack.pop()
        pg, po = (stack[-1][1], stack[-1][2]) if stack else (0, 0)
        g = pg + (1 if kind.startswith(GEN) else 0)
        o = po + (1 if kind == "OpaqueType" else 0)
        stack.append((indent, g, o))
        if g * 1216 + o * 7184 > local_best[0] * 1216 + local_best[1] * 7184:
            local_best = (g, o)
    r = flush()
    if r: best = r
    return best

if __name__ == "__main__":
    obj = sys.argv[1]
    syms = symbols(obj)
    txt = demangle(syms)
    peak, g, o, sym = measure(txt)
    nodes = txt.count("kind=")
    print(f"{os.path.basename(obj)}: Md符号 {len(syms)} · genD={g} opqD={o} · 峰值 {peak} B = {round(peak/1024)} KB · 解码节点 {nodes}")
