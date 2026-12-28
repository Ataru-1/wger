"""Draws the launcher icons and ../preview.png from the grid, colors and layout in the watch code.

Needs Pillow. The heart and positions are exact; the fonts only approximate the watch's own.
"""

# Standard Library
import re
from pathlib import Path

# Third Party
from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).resolve().parent.parent
ART = (ROOT / 'watch/source/HeartArt.mc').read_text()
VIEW = (ROOT / 'watch/source/MainView.mc').read_text()

GRID = re.findall(r'"([.hbsd]+)"', ART)
COLORS = {
    name: ['#' + c for c in re.findall(r'0x([0-9A-F]{6})', values)]
    for name, values in re.findall(r'const (MINE|FRIEND|GRAY) = \[(.*?)\]', ART)
}
L = {name: float(value) for name, value in re.findall(r'const (\w+) = ([\d.]+);', VIEW)}
COLS, ROWS = len(GRID[0]), len(GRID)
assert (COLS, ROWS) == (16, 14) and all(len(row) == COLS for row in GRID)
MINE, FRIEND, GRAY = COLORS['MINE'], COLORS['FRIEND'], COLORS['GRAY']

FONT = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
# Estimated character size as a share of the screen width
SIZES = {
    'xtiny': 0.062,
    'tiny': 0.072,
    'small': 0.082,
    'large': 0.11,
    'mild': 0.13,
    'medium': 0.175,
}
SMALL, TIME, NUMBER = (
    ['small', 'tiny', 'xtiny'],
    ['mild', 'large', 'small'],
    ['medium', 'mild', 'large', 'small'],
)


def heart(draw, cx, cy, cell, colors):
    left, top = cx - COLS * cell // 2, cy - ROWS * cell // 2
    for r, row in enumerate(GRID):
        for c, pixel in enumerate(row):
            if pixel != '.':
                x, y = left + c * cell, top + r * cell
                draw.rectangle((x, y, x + cell - 1, y + cell - 1), fill=colors['hbsd'.index(pixel)])


class Screen:
    def __init__(self, width):
        self.w = width
        self.image = Image.new('RGB', (width, width), 'black')
        self.draw = ImageDraw.Draw(self.image)

    def heart(self, x, y, size, colors, frame=0):
        cell = int(self.w * size / COLS + 0.5) + frame
        heart(self.draw, int(self.w * x), int(self.w * y), cell, colors)

    def text(self, x, y, max_width, fonts, value, color='white'):
        for name in fonts:
            font = ImageFont.truetype(FONT, int(self.w * SIZES[name]))
            if font.getlength(value) <= self.w * max_width:
                break
        self.draw.text((self.w * x, self.w * y), value, color, font, anchor='mm')

    def main(self, title, bpm, colors, other, other_color, status, frame):
        self.text(0.5, L['TITLE_Y'], 0.60, SMALL, title, colors[1])
        self.heart(0.5, L['HEART_Y'], L['HEART_SIZE'], colors, frame)
        self.text(0.5, L['HEART_BPM_Y'], 0.36, NUMBER, bpm)
        self.text(0.5, L['FRIEND_Y'], 0.70, SMALL, other, other_color)
        return self.finish(status)

    def run(self, time, people, distance, status):
        self.text(0.5, L['RUN_TIME_Y'], 0.55, TIME, time)
        for x, (name, bpm, colors, frame) in zip((L['RUN_LEFT_X'], L['RUN_RIGHT_X']), people):
            self.heart(
                x,
                L['RUN_HEART_Y'],
                L['RUN_HEART_SIZE'],
                colors if bpm != '--' else GRAY,
                frame // 2,
            )
            self.text(x, L['RUN_NAME_Y'], 0.42, ['xtiny'], name, colors[1])
            self.text(x, L['RUN_BPM_Y'], 0.38, NUMBER, bpm)
        self.text(0.5, L['RUN_DISTANCE_Y'], 0.70, SMALL, distance)
        return self.finish(status)

    def finish(self, status):
        self.text(0.5, L['STATUS_Y'], 0.52, ['xtiny'], status, '#AAAAAA')
        # Round screen: everything outside the circle is not visible
        out = Image.new('RGB', self.image.size, '#3a3f47')
        mask = Image.new('L', self.image.size, 0)
        ImageDraw.Draw(mask).ellipse((0, 0, self.w - 1, self.w - 1), fill=255)
        out.paste(self.image, mask=mask)
        return out


def screens(width):
    return [
        Screen(width).main('My pulse', '72', MINE, 'Alex 132', FRIEND[1], 'Tap to send', 0),
        Screen(width).main('Pulse: Alex', '132', FRIEND, 'Me 72', MINE[1], 'Tap to send', 2),
        Screen(width).run(
            '24:07', [('Me', '148', MINE, 2), ('Alex', '156', FRIEND, 0)], '4.32 km', 'Tap to send'
        ),
        Screen(width).run(
            '1:02:45',
            [('Me', '188', MINE, 0), ('Maximilian12', '--', FRIEND, 0)],
            '10.51 km',
            'Friend lost',
        ),
    ]


def preview():
    gap, head = 24, 44
    titles = ['Normal', "Receiving a friend's pulse", 'Run', 'Run, friend out of reach']
    sheet = Image.new('RGB', (4 * 454 + 5 * gap, 454 + 390 + 2 * head + 3 * gap), '#3a3f47')
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.truetype(FONT, 22)
    top = gap
    for width, label in ((454, 'Venu 4 45mm'), (390, 'Venu 4 41mm')):
        for i, image in enumerate(screens(width)):
            x = gap + i * (454 + gap)
            draw.text((x + 227, top + 14), f'{titles[i]} ({label})', 'white', font, anchor='mm')
            sheet.paste(image, (x + (454 - width) // 2, top + head))
        top += head + width + gap
    sheet.save(ROOT / 'preview.png')


def icons():
    for device, size in (('venu441mm', 54), ('venu445mm', 65)):
        image = Image.new('RGBA', (size, size))
        heart(ImageDraw.Draw(image), size // 2, size // 2, size // COLS, MINE)
        image.save(ROOT / f'watch/resources-{device}/drawables/launcher.png')


if __name__ == '__main__':
    icons()
    preview()
