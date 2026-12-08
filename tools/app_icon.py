"""Makes the app icon: 부기 hugging a heart (assets/boogi/love.png) on sky blue.

The picture itself is not changed: it is only scaled and placed on the
background, with 부기's feet running off the bottom edge.

    python3 tools/app_icon.py              # Android, from the repository root
    python3 tools/app_icon.py --ios DIR    # also iOS: DIR is AppIcon.appiconset
    python3 tools/app_icon.py --store FILE # a 512x512 store icon

Needs Pillow.
"""

import argparse
import json
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PICTURE = os.path.join(ROOT, 'assets', 'boogi', 'love.png')
SKY = (182, 226, 255, 255)
SKY_HEX = '#B6E2FF'

# The part of the picture that fills the icon, from its top (0) to 78% of
# its height, so the hearts, face and big heart show and the feet run off.
SHOWN_BOTTOM = .78
FILL = .88  # of the icon's height
MARGIN = .07  # space above the hearts
MAX_WIDTH = .94

DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}


def _place(canvas, visible, offset):
    """Draws 부기 on [canvas] so it fills a visible square of [visible] px
    whose top-left corner is at ([offset], [offset])."""
    picture = Image.open(PICTURE).convert('RGBA')
    picture = picture.crop(picture.getbbox())
    scale = min(FILL * visible / (picture.height * SHOWN_BOTTOM),
                MAX_WIDTH * visible / picture.width)
    width, height = round(picture.width * scale), round(picture.height * scale)
    picture = picture.resize((width, height), Image.LANCZOS)
    canvas.alpha_composite(
        picture, (round(offset + (visible - width) / 2), round(offset + MARGIN * visible)))


def foreground(px):
    """부기 on a transparent adaptive-icon canvas: 108 units, 72 of them show."""
    out = Image.new('RGBA', (px, px), (0, 0, 0, 0))
    visible = px * 72 / 108
    _place(out, visible, (px - visible) / 2)
    return out


def square(px):
    """The icon on sky blue, edge to edge, with no transparency."""
    canvas = Image.new('RGBA', (px, px), SKY)
    _place(canvas, px, 0)
    return canvas.convert('RGB')


def rounded(px):
    """For launchers older than adaptive icons: a rounded square."""
    from PIL import ImageDraw

    mask = Image.new('L', (px * 4, px * 4), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, px * 4 - 1, px * 4 - 1), radius=px, fill=255)
    out = square(px).convert('RGBA')
    out.putalpha(mask.resize((px, px), Image.LANCZOS))
    return out


def android():
    res = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res')
    for name, scale in DENSITIES.items():
        folder = os.path.join(res, f'mipmap-{name}')
        os.makedirs(folder, exist_ok=True)
        rounded(round(48 * scale)).save(os.path.join(folder, 'ic_launcher.png'), optimize=True)
        foreground(round(108 * scale)).save(
            os.path.join(folder, 'ic_launcher_foreground.png'), optimize=True)
    adaptive = os.path.join(res, 'mipmap-anydpi-v26')
    os.makedirs(adaptive, exist_ok=True)
    with open(os.path.join(adaptive, 'ic_launcher.xml'), 'w', encoding='utf-8') as file:
        file.write(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <background android:drawable="@color/ic_launcher_background"/>\n'
            '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
            '</adaptive-icon>\n')
    with open(os.path.join(res, 'values', 'ic_launcher_background.xml'), 'w', encoding='utf-8') as file:
        file.write(
            '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
            f'    <color name="ic_launcher_background">{SKY_HEX}</color>\n</resources>\n')


def ios(folder):
    with open(os.path.join(folder, 'Contents.json'), encoding='utf-8') as file:
        images = json.load(file)['images']
    for image in images:
        size = float(image['size'].split('x')[0])
        scale = int(image['scale'].rstrip('x'))
        square(round(size * scale)).save(os.path.join(folder, image['filename']), optimize=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--ios', help='the AppIcon.appiconset folder to fill')
    parser.add_argument('--store', help='where to save a 512x512 store icon')
    args = parser.parse_args()
    android()
    if args.ios:
        ios(args.ios)
    if args.store:
        square(512).save(args.store, optimize=True)


if __name__ == '__main__':
    main()
