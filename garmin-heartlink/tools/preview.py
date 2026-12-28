"""Draws the preview images and the launcher icons from the watch source. Needs Pillow and Node.

The screens are what the real code draws on a simulated watch (preview.js). Only Garmin's own font
is replaced by a similar one, and the position of the menu rows is a guess.
"""

# Standard Library
import json
import pathlib
import re
import subprocess
import sys

# Third Party
from PIL import Image, ImageChops, ImageDraw, ImageFont


ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / 'watch' / 'source'
COLUMNS = 3
GAP = 26
CAPTION = 40


def rgb(color):
    return color >> 16 & 255, color >> 8 & 255, color & 255


def draw_screen(draws, width):
    screen = Image.new('RGB', (width, width))
    pen = ImageDraw.Draw(screen)
    for item in draws:
        if item[0] == 'rect':
            _, x, y, w, h, color = item
            if w and h:
                pen.rectangle((x, y, x + w - 1, y + h - 1), fill=rgb(color))
        else:
            _, x, y, height, text, color, centered = item
            font = ImageFont.load_default(int(height * 0.8))
            y = y if centered else y + height / 2
            pen.text((x, y), text, font=font, fill=rgb(color), anchor='mm')
    return screen


def count_hidden(screen):
    """Pixels that are drawn where the round watch has no screen."""
    mask = Image.new('L', screen.size, 255)
    ImageDraw.Draw(mask).ellipse((0, 0, screen.width - 1, screen.width - 1), fill=0)
    outside = ImageChops.multiply(screen.convert('L'), mask)
    return sum(outside.histogram()[1:])


def in_watch(screen):
    """Cut to the round glass and add a rim."""
    width = screen.width
    rim = width // 24
    mask = Image.new('L', (width * 4, width * 4))
    ImageDraw.Draw(mask).ellipse((0, 0, width * 4 - 1, width * 4 - 1), fill=255)
    size = width + 2 * rim
    body = Image.new('L', (size * 4, size * 4))
    ImageDraw.Draw(body).ellipse((0, 0, size * 4 - 1, size * 4 - 1), fill=255)
    watch = Image.new('RGBA', (size, size))
    watch.paste((58, 62, 58, 255), mask=body.resize((size, size), Image.LANCZOS))
    watch.paste(screen, (rim, rim), mask.resize((width, width), Image.LANCZOS))
    return watch


def draw_sheet(shots, width, path):
    screens = [draw_screen(shot['draws'], width) for shot in shots]
    for screen, shot in zip(screens, shots):
        if hidden := count_hidden(screen):
            print(f'{shot["caption"]}: {hidden} pixels outside of the round screen')
    watches = [in_watch(screen) for screen in screens]
    size = watches[0].width
    rows = -(-len(watches) // COLUMNS)
    sheet = Image.new(
        'RGB', (GAP + COLUMNS * (size + GAP), GAP + rows * (size + CAPTION + GAP)), (232, 236, 224)
    )
    pen = ImageDraw.Draw(sheet)
    font = ImageFont.load_default(28)
    for i, (watch, shot) in enumerate(zip(watches, shots)):
        x = GAP + i % COLUMNS * (size + GAP)
        y = GAP + i // COLUMNS * (size + CAPTION + GAP)
        sheet.paste(watch, (x, y), watch)
        pen.text(
            (x + size // 2, y + size + CAPTION // 2), shot['caption'], (36, 71, 31), font, 'mm'
        )
    sheet.save(path, optimize=True)


def constants(name):
    """The four numbers of a color list in Palette.mc"""
    text = (SOURCE / 'Palette.mc').read_text()
    return [int(x, 16) for x in re.search(rf'{name} = \[(0x.*?)\]', text)[1].split(',')]


def draw_icon(size, path):
    """The heart in a green handheld frame."""
    grid = re.findall(r'"([.hbsd]{22})"', (SOURCE / 'HeartArt.mc').read_text())
    icon = Image.new('RGBA', (size, size))
    pen = ImageDraw.Draw(icon)
    pen.ellipse((0, 0, size - 1, size - 1), fill=(0x16, 0x30, 0x1A))
    cell = size * 3 // 4 // 22
    left, top = (size - 22 * cell) // 2, (size - 20 * cell) // 2 + 1
    colors = dict(zip('hbsd', constants('MINE')))
    for row, line in enumerate(grid):
        for col, pixel in enumerate(line):
            if pixel != '.':
                x, y = left + col * cell, top + row * cell
                pen.rectangle((x, y, x + cell - 1, y + cell - 1), fill=rgb(colors[pixel]))
    icon.save(path, optimize=True)


def main():
    """Optional arguments: the screen width in pixels (390 or 454) and a folder for the images"""
    width = sys.argv[1] if len(sys.argv) > 1 else '390'
    folder = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT
    output = subprocess.run(
        ['node', str(ROOT / 'tools' / 'preview.js'), width], stdout=subprocess.PIPE, check=True
    )
    data = json.loads(output.stdout)
    for name, shots in data['sheets'].items():
        draw_sheet(shots, data['width'], folder / f'preview-{name}.png')
    for size, device in ((54, 'venu441mm'), (65, 'venu445mm')):
        draw_icon(size, ROOT / 'watch' / f'resources-{device}' / 'drawables' / 'launcher.png')


if __name__ == '__main__':
    main()
