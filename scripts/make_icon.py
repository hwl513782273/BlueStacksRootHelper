#!/usr/bin/env python3
# 用途：生成 App 图标（1024 源图 + 全尺寸 iconset），深蓝紫渐变圆角底 + 白色盾牌与锁孔
# 调用时机：build.sh 第 5 步自动调用；也可手动 python3 scripts/make_icon.py <输出目录>
import sys, os, math
from PIL import Image, ImageDraw, ImageFilter

S = 1024
OUT = sys.argv[1] if len(sys.argv) > 1 else "build"
os.makedirs(OUT, exist_ok=True)


def lerp(a, b, t):
    return a + (b - a) * t


def make_background():
    """垂直渐变底：上深蓝 → 下深紫"""
    top = (22, 32, 64)
    bot = (78, 30, 112)
    grad = Image.new("RGB", (1, S))
    for y in range(S):
        t = y / (S - 1)
        grad.putpixel((0, y), tuple(int(lerp(top[i], bot[i], t)) for i in range(3)))
    grad = grad.resize((S, S))

    mask = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle([0, 0, S - 1, S - 1], radius=224, fill=255)
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    img.paste(grad, (0, 0), mask)

    # 顶部一层很淡的高光，让圆角更有体积感
    hi = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    dh = ImageDraw.Draw(hi)
    dh.ellipse([-260, -620, S + 260, 420], fill=(255, 255, 255, 20))
    img = Image.alpha_composite(img, Image.composite(hi, Image.new("RGBA", (S, S), (0, 0, 0, 0)), mask))
    return img


def quad(p0, p1, p2, steps=60):
    """二次贝塞尔采样，用于画出平滑的盾牌侧边"""
    out = []
    for i in range(steps + 1):
        t = i / steps
        x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t ** 2 * p2[0]
        y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t ** 2 * p2[1]
        out.append((x, y))
    return out


def dedupe(pts, eps=0.6):
    """去掉相邻重合点与首尾重复点——零长度边会让法线变成 NaN，导致内缩出现缺口"""
    out = [pts[0]]
    for p in pts[1:]:
        if math.hypot(p[0] - out[-1][0], p[1] - out[-1][1]) > eps:
            out.append(p)
    while len(out) > 2 and math.hypot(out[0][0] - out[-1][0], out[0][1] - out[-1][1]) < eps:
        out.pop()
    return out


def shield_points():
    """盾牌轮廓：上方平边（顶角带小圆角）+ 两侧内收 + 底部尖角"""
    left, right = 344, 680
    top = 300
    r = 30  # 顶部两角的圆角半径

    pts = []
    # 左上圆角：从左竖直边起，绕到上边
    for i in range(13):
        a = math.pi + (math.pi / 2) * (i / 12)   # 180° → 270°
        pts.append((left + r + r * math.cos(a), top + r + r * math.sin(a)))
    # 上边 → 右上圆角
    for i in range(13):
        a = -math.pi / 2 + (math.pi / 2) * (i / 12)  # 270° → 360°
        pts.append((right - r + r * math.cos(a), top + r + r * math.sin(a)))

    # 右侧竖直段 + 收口 + 底部尖角（左右对称）
    pts += quad((right, top + r), (right, 560), (right, 620))[1:]
    pts += quad((right, 620), (right, 720), (512, 812))[1:]
    pts += quad((512, 812), (left, 720), (left, 620))[1:]
    pts += quad((left, 620), (left, 560), (left, top + r))[1:]
    return dedupe(pts)


def offset_polygon(pts, d):
    """把多边形按固定距离向内偏移（等宽描边用），带 miter 修正"""
    n = len(pts)
    out = []
    for i in range(n):
        p_prev, p, p_next = pts[(i - 1) % n], pts[i], pts[(i + 1) % n]

        def inward(a, b):
            dx, dy = b[0] - a[0], b[1] - a[1]
            L = math.hypot(dx, dy) or 1.0
            return (-dy / L, dx / L)   # 顺时针多边形（y 向下）的内法线

        n1, n2 = inward(p_prev, p), inward(p, p_next)
        nx, ny = n1[0] + n2[0], n1[1] + n2[1]
        L = math.hypot(nx, ny) or 1.0
        nx, ny = nx / L, ny / L
        cos_half = max(0.4, n1[0] * nx + n1[1] * ny)   # 尖角处限制外扩，避免拉出长刺
        out.append((p[0] + nx * d / cos_half, p[1] + ny * d / cos_half))
    return out


def draw_glyph(img):
    """画盾牌与锁孔：外轮廓实心 + 等宽内缩填充，避免折线接点毛刺
       4 倍超采样后 LANCZOS 缩小，边缘干净"""
    K = 4
    layer = Image.new("RGBA", (S * K, S * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    pts = shield_points()

    # 外层：白色实心（描边颜色）
    d.polygon([(x * K, y * K) for x, y in pts], fill=(255, 255, 255, 255))

    # 内层：等宽内缩 18px，填半透明白，留出均匀白边
    inner = offset_polygon(pts, 18)
    d.polygon([(x * K, y * K) for x, y in inner], fill=(255, 255, 255, 30))

    # 锁孔：圆 + 下方针颈
    kx, ky, r = 512 * K, 500 * K, 60 * K
    d.ellipse([kx - r, ky - r, kx + r, ky + r], fill=(255, 255, 255, 255))
    d.polygon([(kx - 30 * K, ky + 34 * K), (kx + 30 * K, ky + 34 * K),
               (kx + 17 * K, ky + 168 * K), (kx - 17 * K, ky + 168 * K)],
              fill=(255, 255, 255, 255))

    layer = layer.resize((S, S), Image.LANCZOS)
    return Image.alpha_composite(img, layer)


def main():
    img = make_background()
    img = draw_glyph(img)

    # 统一裁到圆角外透明，避免高光溢出圆角
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=224, fill=255)
    img.putalpha(mask)

    iconset = os.path.join(OUT, "AppIcon.iconset")
    os.makedirs(iconset, exist_ok=True)
    specs = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2),
             (256, 1), (256, 2), (512, 1), (512, 2)]
    for size, scale in specs:
        px = size * scale
        name = f"icon_{size}x{size}{'@2x' if scale == 2 else ''}.png"
        img.resize((px, px), Image.LANCZOS).save(os.path.join(iconset, name))
    img.save(os.path.join(OUT, "icon-1024.png"))
    print(f"图标已生成：{iconset}")


if __name__ == "__main__":
    main()
