#!/usr/bin/env python3
"""逐像素对比两组页面实拍，判定一次重构有没有改动屏幕。

用法：
    python3 scripts/compare-screens.py <before目录> <after目录>

两个目录里放同名 PNG（例如 settings.png / add-form.png），脚本按文件名配对，
逐像素比对并报告：完全相同 / 有差异（差异像素数、最大通道差、差异包围盒）。

⚠️ 判据纪律（2026-09-09 类型深度收敛批立，⛔ 第一版写错了、当场被实测打脸）：

· 这类重构（`some View` 链收进 `ViewModifier`）**理论上**不改变渲染，但
  「理论上」不是证据 —— 必须逐像素比过才算数。

· ⛔⛔ **判据不是「差异必须为零」** —— 第一版这么写，实测当场证伪：
  **同一份代码、只是重启 app 重走一遍，差异就有 16630 像素（0.53%）、通道差 26**
  （病灶是 sheet 那层渐变模糊背景，每次呈现的采样都不一样）。
  ⇒ 正确判据是 **跨版本差异必须 ≤ 同版本噪声基线**，而基线**每次都要现测**：
    ① 同一版本、同一页面、连拍 3-4 张两两比 → 拿到「静态噪声」（本仓实测：
       记一笔页有个闪烁光标，762 像素 / 5×126 的竖线 / 包围盒 (508,501,513,627)）
    ② 同一版本**重启 app** 重走同样路径再比 → 拿到「重启噪声」（本仓实测 16630 像素）
    ③ 然后才比跨版本。本批实测跨版本 7210 像素 / 通道差 10，**只有重启噪声的一半** ⇒ 判过。
  ⚠️ 光看「差异百分比」会骗人：面积大而通道差小（≤10）通常是模糊层采样；
     面积小而通道差大（≥170）通常是光标/动画相位。**要连包围盒一起读。**

· 截图必须在**同一台模拟器、同一份数据、同一个亮暗档、同一字号**下拍。
  ⭐ **状态栏必须先钉死**，否则时钟一跳就把真信号淹了：
    xcrun simctl status_bar <UDID> override --time "09:41" --batteryState charged \
      --batteryLevel 100 --wifiBars 3 --cellularBars 4 --dataNetwork wifi
  ⭐ 装新版本用 **install 覆盖、⛔ 别 uninstall**，否则数据容器被清空，比的就不是同一份数据。
  ⭐ sheet / 转场类页面要**等动画停稳再拍**：本批第一次没等，差异 14095 像素，
     等稳之后同样两版只剩 7210。

退出码：0 = 全部逐像素相同；1 = 有差异；2 = 用法/文件错误。
"""
import sys
import os
import struct
import zlib


def read_png(path):
    """最小 PNG 解码器：只处理 8-bit RGB/RGBA、非隔行。返回 (宽, 高, 每像素字节数, 像素bytes)。"""
    with open(path, 'rb') as f:
        data = f.read()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError(f'{path}: 不是 PNG')
    pos = 8
    width = height = bitd = colort = interlace = None
    idat = bytearray()
    while pos < len(data):
        ln = struct.unpack('>I', data[pos:pos + 4])[0]
        typ = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + ln]
        if typ == b'IHDR':
            width, height, bitd, colort, _, _, interlace = struct.unpack('>IIBBBBB', body)
        elif typ == b'IDAT':
            idat += body
        elif typ == b'IEND':
            break
        pos += 12 + ln
    if bitd != 8 or colort not in (2, 6) or interlace != 0:
        raise ValueError(f'{path}: 只支持 8-bit 非隔行 RGB/RGBA（实为 bitd={bitd} colort={colort} interlace={interlace}）')
    bpp = 3 if colort == 2 else 4
    raw = zlib.decompress(bytes(idat))
    stride = width * bpp
    out = bytearray(height * stride)
    prev = bytearray(stride)
    p = 0
    for y in range(height):
        ft = raw[p]; p += 1
        line = bytearray(raw[p:p + stride]); p += stride
        if ft == 1:
            for i in range(bpp, stride):
                line[i] = (line[i] + line[i - bpp]) & 0xFF
        elif ft == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 0xFF
        elif ft == 3:
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + ((a + prev[i]) >> 1)) & 0xFF
        elif ft == 4:
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 0xFF
        elif ft != 0:
            raise ValueError(f'{path}: 未知 filter {ft}')
        out[y * stride:(y + 1) * stride] = line
        prev = line
    return width, height, bpp, bytes(out)


def compare(a_path, b_path):
    aw, ah, abpp, a = read_png(a_path)
    bw, bh, bbpp, b = read_png(b_path)
    if (aw, ah) != (bw, bh):
        return {'same': False, 'reason': f'尺寸不同 {aw}x{ah} vs {bw}x{bh}'}
    if a == b and abpp == bbpp:
        return {'same': True, 'w': aw, 'h': ah}
    diff = 0
    maxd = 0
    x0 = y0 = 10 ** 9
    x1 = y1 = -1
    for y in range(ah):
        ra = y * aw * abpp
        rb = y * bw * bbpp
        for x in range(aw):
            pa = a[ra + x * abpp: ra + x * abpp + 3]
            pb = b[rb + x * bbpp: rb + x * bbpp + 3]
            if pa != pb:
                diff += 1
                d = max(abs(pa[i] - pb[i]) for i in range(3))
                if d > maxd:
                    maxd = d
                if x < x0: x0 = x
                if x > x1: x1 = x
                if y < y0: y0 = y
                if y > y1: y1 = y
    return {'same': False, 'w': aw, 'h': ah, 'diff_px': diff,
            'pct': 100.0 * diff / (aw * ah), 'max_channel_delta': maxd,
            'bbox': (x0, y0, x1, y1)}


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    before, after = sys.argv[1], sys.argv[2]
    names = sorted(set(os.listdir(before)) & set(os.listdir(after)))
    names = [n for n in names if n.lower().endswith('.png')]
    if not names:
        print('两个目录里没有同名 PNG')
        return 2
    bad = 0
    print(f'{"页面":28} {"结果"}')
    print('─' * 78)
    for n in names:
        try:
            r = compare(os.path.join(before, n), os.path.join(after, n))
        except Exception as e:
            print(f'{n:28} ⚠️ 读取失败：{e}')
            bad += 1
            continue
        if r['same']:
            print(f'{n:28} ✅ 逐像素完全相同 ({r["w"]}x{r["h"]})')
        else:
            bad += 1
            if 'reason' in r:
                print(f'{n:28} ❌ {r["reason"]}')
            else:
                x0, y0, x1, y1 = r['bbox']
                print(f'{n:28} ❌ 差异 {r["diff_px"]} 像素 ({r["pct"]:.4f}%)，'
                      f'最大通道差 {r["max_channel_delta"]}，包围盒 ({x0},{y0})-({x1},{y1})')
    print('─' * 78)
    print(f'{len(names)} 张，{len(names) - bad} 张完全相同，{bad} 张有差异')
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
