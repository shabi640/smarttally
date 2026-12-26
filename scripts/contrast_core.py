#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
PayLog「静墨 Ink & Sage」换肤 —— 对比度实算内核。

只做四件事，别的都不做：
  1. oklch <-> sRGB（CSS Color 4 / Björn Ottosson 原版矩阵，D65，无色适应）
  2. WCAG 2.x 相对亮度 + 对比度
  3. sRGB（gamma 空间）alpha 合成 —— iOS 就是这么合成的
     （校准：白 8% 压 #1C1C1E == #2E2E30，与 DesignSystem.swift:272 注释逐位对上）
  4. Oklab 混色 —— 复现 SwiftUI `Color.mix(with:by:in: .perceptual)`
     （校准：#0088FF 按 deepen .22 / lighten .46 跑出 #0060B7 / #0074DB / #0088FF /
       #58A6FF / #8DC2FF，与 DesignSystem.swift:428-430 注释逐位对上）

用法（在仓库根）：python3 -c "import sys; sys.path.insert(0, 'scripts'); from contrast_core import contrast; print(contrast('#BAFFEA', '#2D8562'))"
数值校准：上述示例为 4.001743053524568；本文件不读取截图或工程，也不作为上架门。

另附 ΔE：Oklab 欧氏距离（×100）与 CIEDE2000，两把尺子交叉验退款绿与 accent 的可分度。
"""

import math

# ---------- sRGB <-> linear ----------

def _s2l(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

def _l2s(c):
    return c * 12.92 if c <= 0.0031308 else 1.055 * (c ** (1 / 2.4)) - 0.055


# ---------- hex <-> rgb ----------

def hex2rgb(h):
    h = h.strip().lstrip('#')
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))

def rgb2hex(rgb):
    # ⚠️ 刻意 floor(x+0.5) 而不是 round()：Python 的 round() 是 banker's rounding
    # （44.5 -> 44），而 CoreGraphics / 设计工具量化 8bit 用的是 half-up（44.5 -> 45）。
    # 差一位在 hero 渐变中点上就把 #C02D35 算成了 #C02C34。
    return '#%02X%02X%02X' % tuple(max(0, min(255, math.floor(c + 0.5))) for c in rgb)


# ---------- Oklab <-> linear sRGB (Ottosson) ----------

def lin2oklab(r, g, b):
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l_, m_, s_ = (math.copysign(abs(v) ** (1 / 3), v) for v in (l, m, s))
    return (0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
            1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
            0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_)

def oklab2lin(L, a, b):
    l_ = L + 0.3963377774 * a + 0.2158037573 * b
    m_ = L - 0.1055613458 * a - 0.0638541728 * b
    s_ = L - 0.0894841775 * a - 1.2914855480 * b
    l, m, s = (v ** 3 for v in (l_, m_, s_))
    return (+4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)


def hex2oklab(h):
    r, g, b = (v / 255 for v in hex2rgb(h))
    return lin2oklab(_s2l(r), _s2l(g), _s2l(b))

def oklab2hex(L, a, b, clamp=True):
    lr, lg, lb = oklab2lin(L, a, b)
    out, clipped = [], False
    for v in (lr, lg, lb):
        s = _l2s(max(0.0, min(1.0, v)))
        if v < -1e-6 or v > 1 + 1e-6:
            clipped = True
        out.append(s * 255)
    h = rgb2hex(out)
    return (h, clipped) if not clamp else h

def oklch2hex(L, C, h_deg, report=False):
    a = C * math.cos(math.radians(h_deg))
    b = C * math.sin(math.radians(h_deg))
    lr, lg, lb = oklab2lin(L, a, b)
    clipped = any(v < -1e-6 or v > 1 + 1e-6 for v in (lr, lg, lb))
    hx = rgb2hex([_l2s(max(0.0, min(1.0, v))) * 255 for v in (lr, lg, lb)])
    return (hx, clipped) if report else hx

def hex2oklch(h):
    L, a, b = hex2oklab(h)
    C = math.hypot(a, b)
    hd = math.degrees(math.atan2(b, a)) % 360
    return (L, C, hd)


# ---------- WCAG ----------

def luminance(h):
    r, g, b = (v / 255 for v in hex2rgb(h))
    return 0.2126 * _s2l(r) + 0.7152 * _s2l(g) + 0.0722 * _s2l(b)

def contrast(fg, bg):
    a, b = luminance(fg), luminance(bg)
    hi, lo = max(a, b), min(a, b)
    return (hi + 0.05) / (lo + 0.05)


# ---------- alpha 合成（sRGB gamma 空间，iOS 就是这么做的） ----------

def over(fg, alpha, bg):
    f, b = hex2rgb(fg), hex2rgb(bg)
    return rgb2hex([alpha * f[i] + (1 - alpha) * b[i] for i in range(3)])


# ---------- 线性渐变取样（sRGB gamma 空间线性插值，与现 hero 注释同源） ----------

def lerp_hex(a, b, t):
    x, y = hex2rgb(a), hex2rgb(b)
    return rgb2hex([x[i] + t * (y[i] - x[i]) for i in range(3)])


# ---------- SwiftUI Color.mix(..., in: .perceptual) ----------

def mix_perceptual(base_hex, other_hex, by):
    """在 Oklab 里线性插值。by=0 全 base，by=1 全 other。"""
    L1, a1, b1 = hex2oklab(base_hex)
    L2, a2, b2 = hex2oklab(other_hex)
    return oklab2hex(L1 + by * (L2 - L1), a1 + by * (a2 - a1), b1 + by * (b2 - b1))


def ds_ramp(base_hex, n=5, deepen=0.22, lighten=0.46):
    """逐字复刻 DS.Chart.ramp(_:) 的算法（DesignSystem.swift:436-453）。"""
    out = []
    for i in range(n):
        t = 0.0 if n == 1 else i / (n - 1)
        if t < 0.5:
            out.append(mix_perceptual(base_hex, '#000000', (0.5 - t) * 2 * deepen))
        else:
            out.append(mix_perceptual(base_hex, '#FFFFFF', (t - 0.5) * 2 * lighten))
    return out


# ---------- ΔE ----------

def de_ok(h1, h2):
    """Oklab 欧氏距离 ×100（Ottosson 的 ΔEok；~2.0 约合一个明显可分档）。"""
    a, b = hex2oklab(h1), hex2oklab(h2)
    return 100 * math.sqrt(sum((a[i] - b[i]) ** 2 for i in range(3)))


def _lab(h):
    """sRGB -> CIELAB D65。"""
    r, g, b = (_s2l(v / 255) for v in hex2rgb(h))
    X = 0.4124564 * r + 0.3575761 * g + 0.1804375 * b
    Y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
    Z = 0.0193339 * r + 0.1191920 * g + 0.9503041 * b
    Xn, Yn, Zn = 0.95047, 1.0, 1.08883
    def f(t):
        return t ** (1 / 3) if t > (6 / 29) ** 3 else t / (3 * (6 / 29) ** 2) + 4 / 29
    fx, fy, fz = f(X / Xn), f(Y / Yn), f(Z / Zn)
    return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))


def de2000(h1, h2):
    L1, a1, b1 = _lab(h1)
    L2, a2, b2 = _lab(h2)
    kL = kC = kH = 1.0
    C1, C2 = math.hypot(a1, b1), math.hypot(a2, b2)
    Cb = (C1 + C2) / 2
    G = 0.5 * (1 - math.sqrt(Cb ** 7 / (Cb ** 7 + 25 ** 7))) if Cb > 0 else 0.5
    a1p, a2p = (1 + G) * a1, (1 + G) * a2
    C1p, C2p = math.hypot(a1p, b1), math.hypot(a2p, b2)
    h1p = math.degrees(math.atan2(b1, a1p)) % 360 if (a1p or b1) else 0.0
    h2p = math.degrees(math.atan2(b2, a2p)) % 360 if (a2p or b2) else 0.0
    dLp = L2 - L1
    dCp = C2p - C1p
    if C1p * C2p == 0:
        dhp = 0.0
    else:
        dh = h2p - h1p
        dhp = dh - 360 if dh > 180 else (dh + 360 if dh < -180 else dh)
    dHp = 2 * math.sqrt(C1p * C2p) * math.sin(math.radians(dhp) / 2)
    Lbp = (L1 + L2) / 2
    Cbp = (C1p + C2p) / 2
    if C1p * C2p == 0:
        hbp = h1p + h2p
    else:
        s = h1p + h2p
        hbp = (s + 360) / 2 if abs(h1p - h2p) > 180 and s < 360 else \
              ((s - 360) / 2 if abs(h1p - h2p) > 180 else s / 2)
    T = (1 - 0.17 * math.cos(math.radians(hbp - 30))
           + 0.24 * math.cos(math.radians(2 * hbp))
           + 0.32 * math.cos(math.radians(3 * hbp + 6))
           - 0.20 * math.cos(math.radians(4 * hbp - 63)))
    dTh = 30 * math.exp(-(((hbp - 275) / 25) ** 2))
    Rc = 2 * math.sqrt(Cbp ** 7 / (Cbp ** 7 + 25 ** 7)) if Cbp > 0 else 0
    Sl = 1 + (0.015 * (Lbp - 50) ** 2) / math.sqrt(20 + (Lbp - 50) ** 2)
    Sc = 1 + 0.045 * Cbp
    Sh = 1 + 0.015 * Cbp * T
    Rt = -math.sin(math.radians(2 * dTh)) * Rc
    return math.sqrt((dLp / (kL * Sl)) ** 2 + (dCp / (kC * Sc)) ** 2 + (dHp / (kH * Sh)) ** 2
                     + Rt * (dCp / (kC * Sc)) * (dHp / (kH * Sh)))


def verdict(ratio, threshold):
    return 'PASS' if ratio + 1e-9 >= threshold else 'FAIL'
