#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""色觉障碍下的 accent / refund 可分度（Viénot–Brettel–Mollon 1999 二色觉模拟）。

运行：python3 scripts/cvd.py（只打印文件底部那组历史候选；不是当前全 App 的像素验收）。

⚠️ 这是**近似**，不是医学结论；用它只做一件事：给三个候选排个序。
退款的第一通道**永远**是 `+` 号（宪章⑨ 双编码），这一节只回答
「颜色这条第二通道在色觉障碍下还剩多少」。
"""

from contrast_core import (_s2l, _l2s, hex2rgb, rgb2hex, de2000, de_ok, contrast)

M_RGB2LMS = [[17.8824, 43.5161, 4.11935],
             [3.45565, 27.1554, 3.86714],
             [0.0299566, 0.184309, 1.46709]]

# 上面矩阵的逆
M_LMS2RGB = [[0.0809444479, -0.130504409, 0.116721066],
             [-0.0102485335, 0.0540193266, -0.113614708],
             [-0.000365296938, -0.00412161469, 0.693511405]]

SIM = {
    'protan': [[0, 2.02344, -2.52581], [0, 1, 0], [0, 0, 1]],
    'deutan': [[1, 0, 0], [0.494207, 0, 1.24827], [0, 0, 1]],
    'tritan': [[1, 0, 0], [0, 1, 0], [-0.395913, 0.801109, 0]],
}


def _mul(m, v):
    return [sum(m[i][j] * v[j] for j in range(3)) for i in range(3)]


def simulate(hex_color, kind):
    lin = [_s2l(c / 255) * 255 for c in hex2rgb(hex_color)]
    lms = _mul(M_RGB2LMS, lin)
    lms2 = _mul(SIM[kind], lms)
    out = _mul(M_LMS2RGB, lms2)
    return rgb2hex([_l2s(max(0.0, min(1.0, v / 255))) * 255 for v in out])


if __name__ == '__main__':
    ACC_L, ACC_D = '#0E6244', '#64B893'
    CANDS = [('R1 新叶绿', '#0B7900', '#6FDE68'),
             ('R1b 翠叶绿', '#027824', '#60E071'),
             ('R2 湖青',   '#00717C', '#5ED1DE'),
             ('R3 现状',   '#147A3D', '#30D158')]

    for kind in ('deutan', 'protan', 'tritan'):
        print('=' * 84)
        print(f'{kind}（正常视觉下 accent 浅 {ACC_L} / 暗 {ACC_D}）')
        al, ad = simulate(ACC_L, kind), simulate(ACC_D, kind)
        print(f'  accent 模拟后：浅 {al}  暗 {ad}')
        for name, fl, fd in CANDS:
            sl, sd = simulate(fl, kind), simulate(fd, kind)
            print(f'  {name:10} 浅 {fl}→{sl}  ΔE00 {de2000(sl, al):5.2f} '
                  f'(正常 {de2000(fl, ACC_L):5.2f})   ‖ '
                  f'暗 {fd}→{sd}  ΔE00 {de2000(sd, ad):5.2f} '
                  f'(正常 {de2000(fd, ACC_D):5.2f})')
        print()
