#!/usr/bin/env python3
"""用三张主题立绘(kImg*,与 FLWImages.h 内嵌 base64 完全一致)生成 App 图标。
图标 = 主题背景图本身，一一对应：晴绿/薄雾/樱白。
这样面板主题卡缩略图、系统切换弹窗、桌面图标三者完全一致。
"""
from PIL import Image, ImageDraw
import os

HERE = os.path.dirname(os.path.abspath(__file__))
# 主题 -> 立绘文件；脸部中心 x 比例（正方形裁剪时居中）
THEMES = {
    'Sunlit': ('kImgSunlit.jpg', 0.66),  # 晴绿
    'Mist':   ('kImgMist.jpg',   0.52),  # 薄雾
    'Sakura': ('kImgSakura.jpg', 0.72),  # 樱白
}


def squarify(im, face_ratio):
    w, h = im.size
    side = min(w, h)
    left = int(w * face_ratio - side / 2)
    left = max(0, min(w - side, left))
    top = max(0, min(h - side, int((h - side) / 2)))
    return im.crop((left, top, left + side, top + side))


def make(key, fn, ratio):
    im = Image.open(os.path.join(HERE, fn)).convert('RGB')
    sq = squarify(im, ratio)
    big = sq.resize((1024, 1024), Image.LANCZOS)
    small = sq.resize((180, 180), Image.LANCZOS)
    big.save(os.path.join(HERE, f'Icon-{key}-1024.png'), optimize=True)
    small.save(os.path.join(HERE, f'Icon-{key}-180.png'), optimize=True)
    print('生成图标', key, '<-', fn)


for k, (fn, r) in THEMES.items():
    make(k, fn, r)

# 默认图标 = 主题默认(樱白 theme=2)，与主图标一致
import shutil
shutil.copy(os.path.join(HERE, 'Icon-Sakura-1024.png'), os.path.join(HERE, 'AppIcon-1024.png'))
shutil.copy(os.path.join(HERE, 'Icon-Sakura-180.png'), os.path.join(HERE, 'AppIcon-180.png'))
print('默认图标 = Sakura；完成')
