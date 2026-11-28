#!/usr/bin/env python3
"""Generate HarmonyOS layered app icons for Telegram Desktop.

Reads the official 1024x1024 Telegram icon (play store artwork) and produces
the two layers required by HarmonyOS:
  background.png  1024x1024, opaque vertical gradient (no transparency)
  foreground.png  1024x1024, transparent layer with the paper plane
The foreground artwork keeps the optical centering of the original icon and
fits the HarmonyOS recommended 450x450 content box.
"""

import json
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SOURCE = os.path.join(ROOT, 'Telegram', 'Resources', 'art', 'icon512@2x.png')
ENTRY_MEDIA = os.path.join(ROOT, 'harmonyos', 'entry', 'src', 'main',
                           'resources', 'base', 'media')
APP_MEDIA = os.path.join(ROOT, 'harmonyos', 'AppScope', 'resources', 'base', 'media')

SIZE = 1024
CIRCLE_CENTER = 516.0
CIRCLE_RADIUS = 462.0
ARTWORK = (220, 326, 734, 754)

FOREGROUND_WIDTH = 512
FOREGROUND_CENTER = (477, 542)

START_ICON_SIZE = 288
START_ICON_RADIUS = 63

TRAY_ICON_SIZE = 96
TRAY_ICON_ARTWORK = 72


def gradient_samples(pixels):
    rows = list(range(70, 330, 5)) + list(range(760, 950, 5))
    return [(y, pixels[SIZE // 2, y]) for y in rows]


def fit_channel(samples, channel):
    count = len(samples)
    total_x = sum(sample[0] for sample in samples)
    total_y = sum(sample[1][channel] for sample in samples)
    total_xx = sum(sample[0] * sample[0] for sample in samples)
    total_xy = sum(sample[0] * sample[1][channel] for sample in samples)
    slope = (count * total_xy - total_x * total_y) / (count * total_xx - total_x * total_x)
    return slope, (total_y - slope * total_x) / count


def build_gradient(samples):
    fits = [fit_channel(samples, channel) for channel in range(3)]

    def color_at(y):
        return tuple(
            max(0, min(255, int(round(fit[0] * y + fit[1]))))
            for fit in fits)

    return color_at


def build_background(color_at):
    background = Image.new('RGB', (SIZE, SIZE))
    pixels = background.load()
    scale = SIZE / (CIRCLE_RADIUS * 2)
    for y in range(SIZE):
        color = color_at(CIRCLE_CENTER - CIRCLE_RADIUS + y / scale)
        for x in range(SIZE):
            pixels[x, y] = color
    return background


def extract_plane(pixels, color_at):
    left, top, right, bottom = ARTWORK
    plane = Image.new('RGBA', (right - left, bottom - top))
    target = plane.load()
    for y in range(top, bottom):
        base = color_at(y)[0]
        for x in range(left, right):
            red = pixels[x, y][0]
            alpha = max(0.0, min(1.0, (red - base) / float(255 - base)))
            if alpha > 0.002:
                target[x - left, y - top] = (255, 255, 255, int(round(alpha * 255)))
    box = plane.getbbox()
    return plane.crop(box), (left + box[0], top + box[1])


def build_foreground(plane, size, width, center):
    ratio = width / plane.width
    scaled = plane.resize(
        (width, int(round(plane.height * ratio))),
        Image.LANCZOS)
    canvas = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    left = int(round(center[0] * size / SIZE - scaled.width / 2))
    top = int(round(center[1] * size / SIZE - scaled.height / 2))
    canvas.alpha_composite(scaled, (left, top))
    return canvas


def build_start_icon(background, foreground):
    mask = Image.new('L', (START_ICON_SIZE, START_ICON_SIZE), 0)
    from PIL import ImageDraw
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, START_ICON_SIZE - 1, START_ICON_SIZE - 1),
        radius=START_ICON_RADIUS,
        fill=255)
    tile = background.resize((START_ICON_SIZE, START_ICON_SIZE), Image.LANCZOS)
    tile = tile.convert('RGBA')
    tile.alpha_composite(foreground.resize((START_ICON_SIZE, START_ICON_SIZE), Image.LANCZOS))
    tile.putalpha(mask)
    return tile


def build_tray_icons(plane):
    ratio = TRAY_ICON_ARTWORK / plane.width
    scaled = plane.resize(
        (TRAY_ICON_ARTWORK, int(round(plane.height * ratio))),
        Image.LANCZOS)
    result = []
    for color in ((255, 255, 255), (0, 0, 0)):
        canvas = Image.new('RGBA', (TRAY_ICON_SIZE, TRAY_ICON_SIZE), (0, 0, 0, 0))
        solid = Image.new('RGBA', scaled.size, color + (255,))
        solid.putalpha(scaled.split()[3])
        canvas.alpha_composite(
            solid,
            ((TRAY_ICON_SIZE - scaled.width) // 2,
             (TRAY_ICON_SIZE - scaled.height) // 2))
        result.append(canvas)
    return result


def main():
    source = Image.open(SOURCE).convert('RGBA')
    pixels = source.load()
    color_at = build_gradient(gradient_samples(pixels))
    background = build_background(color_at)
    plane, _ = extract_plane(pixels, color_at)
    foreground = build_foreground(plane, SIZE, FOREGROUND_WIDTH, FOREGROUND_CENTER)
    start_icon = build_start_icon(background, foreground)

    layered = json.dumps({
        'layered-image': {
            'background': '$media:background',
            'foreground': '$media:foreground',
        },
    }, indent=2) + '\n'

    for media in (ENTRY_MEDIA, APP_MEDIA):
        background.save(os.path.join(media, 'background.png'))
        foreground.save(os.path.join(media, 'foreground.png'))
        with open(os.path.join(media, 'layered_image.json'), 'w') as file:
            file.write(layered)

    start_icon.save(os.path.join(ENTRY_MEDIA, 'startIcon.png'))

    white, black = build_tray_icons(plane)
    white.save(os.path.join(ENTRY_MEDIA, 'tray_white.png'))
    black.save(os.path.join(ENTRY_MEDIA, 'tray_black.png'))

    print('foreground artwork', plane.size, 'placed at', FOREGROUND_CENTER)


if __name__ == '__main__':
    main()
