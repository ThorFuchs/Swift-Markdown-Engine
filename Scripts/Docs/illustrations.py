#!/usr/bin/env python3
"""Computes and draws the pictures of the example documents.

    python3 Scripts/Docs/illustrations.py [--chrome PATH]

Writes the PNG files in Docs/Site/documents/images. They are part of the
examples' input, like a photo beside a Markdown file, and therefore checked in.
The curves are computed here from the formulas in the documents. Needs a
Chromium or Chrome, which turns the SVG written here into pixels.
"""
import argparse
import math
import os
import shutil
import subprocess
import sys
import tempfile

FOLDER = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', 'Docs/Site/documents/images'))
INK, GRID = '#1d2433', '#cfd6e4'
FONT = 'font-family="IBM Plex Sans, Inter, Helvetica, Arial, sans-serif"'


def svg(width, height, body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">'
            f'<rect width="{width}" height="{height}" fill="#fff"/>{body}</svg>')


def text(x, y, content, size=15, anchor='start', color=INK, weight=400):
    return (f'<text x="{x:.1f}" y="{y:.1f}" {FONT} font-size="{size}" text-anchor="{anchor}" fill="{color}" '
            f'font-weight="{weight}">{content}</text>')


def path(points, color, width=3):
    line = 'M' + 'L'.join(f'{x:.2f} {y:.2f}' for x, y in points)
    return f'<path d="{line}" fill="none" stroke="{color}" stroke-width="{width}" stroke-linejoin="round" stroke-linecap="round"/>'


def plate():
    """The series solution for a plate that starts at one temperature: b_n = 4/(nπ) for odd n."""
    left, top, width, height = 70, 34, 560, 230
    parts = [f'<path d="M{left} {top + height * i / 4}H{left + width}" stroke="{GRID}"/>' for i in range(5)]
    # Times as multiples of the slowest decay time, d²/(απ²).
    label = 0
    for time, color in [(0.02, '#c43d2b'), (0.25, '#e07b39'), (0.8, '#7a86d8'), (1.8, '#354caa')]:
        points = []
        for step in range(161):
            x = step / 160
            u = sum(4 / (n * math.pi) * math.sin(n * math.pi * x) * math.exp(-n * n * time) for n in range(1, 60, 2))
            points.append((left + width * x, top + height * (1 - min(u, 1))))
        parts.append(path(points, color, 3.5))
        label = max(points[80][1], label + 20)  # two curves start close together
        parts.append(text(left + width + 12, label + 5, f't = {time:g} τ', 15, color=color, weight=600))
    for i, degrees in enumerate(['80 °C', '65 °C', '50 °C', '35 °C', '20 °C']):
        parts.append(text(left - 10, top + height * i / 4 + 5, degrees, 14, 'end'))
    parts += [text(left, top + height + 28, 'x = 0'), text(left + width, top + height + 28, 'x = d', anchor='end'),
              text(left + width / 2, top + height + 28, 'Position in the plate', anchor='middle')]
    return svg(740, 316, ''.join(parts))


def square_wave():
    left, top, width, height = 60, 26, 620, 230
    def place(x, y):
        return left + width * (x + math.pi) / (2 * math.pi), top + height * (1 - (y + 1.3) / 2.6)
    parts = [f'<path d="M{left} {place(0, y)[1]}H{left + width}" stroke="{GRID}"/>' for y in (-1, 0, 1)]
    corners = [(-math.pi, -1), (0, -1), (0, 1), (math.pi, 1)]
    parts.append(path([place(*c) for c in corners], '#9aa4b8', 2))
    for terms, color in [(1, '#e07b39'), (3, '#7a86d8'), (15, '#354caa')]:
        points = []
        for step in range(801):
            x = -math.pi + 2 * math.pi * step / 800
            points.append(place(x, 4 / math.pi * sum(math.sin((2 * k + 1) * x) / (2 * k + 1) for k in range(terms))))
        parts.append(path(points, color, 2.6))
    for x, label in [(-math.pi, '−π'), (0, '0'), (math.pi, 'π')]:
        parts.append(text(place(x, 0)[0], top + height + 24, label, anchor='middle'))
    for y, label in [(-1, '−1'), (0, '0'), (1, '1')]:
        parts.append(text(left - 10, place(0, y)[1] + 5, label, 14, 'end'))
    for i, (label, color) in enumerate([('1 term', '#e07b39'), ('3 terms', '#7a86d8'), ('15 terms', '#354caa')]):
        parts.append(text(left + 24 + 90 * i, top + 14, label, 15, color=color, weight=600))
    return svg(720, 290, ''.join(parts))


def loaves():
    def loaf(cx, cuts, name):
        clip = f'clip{cx}'
        return (f'<clipPath id="{clip}"><ellipse cx="{cx}" cy="120" rx="98" ry="72"/></clipPath>'
                f'<ellipse cx="{cx}" cy="128" rx="102" ry="74" fill="#d9c8b4"/>'
                f'<ellipse cx="{cx}" cy="120" rx="98" ry="72" fill="#b87a45"/>'
                f'<ellipse cx="{cx - 14}" cy="104" rx="70" ry="44" fill="#c98f58" opacity=".7"/>'
                f'<g clip-path="url(#{clip})" fill="none" stroke="#f6e6cc" stroke-width="9" stroke-linecap="round">{cuts}</g>'
                + text(cx, 232, name, 17, 'middle', '#49382f', 600))
    cross = '<path d="M130 82V158M92 120H168"/>'
    leaf = ('<path d="M370 62V178"/>' + ''.join(
        f'<path d="M370 {y}q-22 -4 -38 -22M370 {y}q22 -4 38 -22"/>' for y in (108, 134, 160)))
    slashes = ''.join(f'<path d="M{x} 166q14 -44 40 -88"/>' for x in (540, 578, 616, 654))
    return svg(740, 256, loaf(130, cross, 'Cross') + loaf(370, leaf, 'Leaf') + loaf(610, slashes, 'Slashes'))


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--chrome', default=next(filter(None, map(shutil.which, (
        'google-chrome', 'chromium', 'chromium-browser'))), None))
    args = parser.parse_args(argv)
    if not args.chrome:
        parser.error('no Chrome found, pass --chrome')
    for name, picture in {'plate': plate(), 'square-wave': square_wave(), 'loaves': loaves()}.items():
        width, height = picture.split('width="', 1)[1].split('"')[0], picture.split('height="', 1)[1].split('"')[0]
        with tempfile.TemporaryDirectory() as work:
            page = os.path.join(work, 'page.html')
            with open(page, 'w', encoding='utf-8') as f:
                f.write(f'<!doctype html><meta charset="utf-8"><style>body{{margin:0}}svg{{display:block}}</style>{picture}')
            subprocess.run([args.chrome, '--headless', '--no-sandbox', '--hide-scrollbars', '--force-device-scale-factor=2',
                            f'--window-size={width},{height}', f'--screenshot={os.path.join(FOLDER, name + ".png")}',
                            f'file://{page}'], check=True, capture_output=True)
        print(f'{name}.png  {width} × {height} at 2×')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
