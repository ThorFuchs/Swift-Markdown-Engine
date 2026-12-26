#!/usr/bin/env python3
"""Photographs the files SiteGallery wrote, each in a program that opens its format.

    python3 Scripts/Docs/pictures.py RAW OUT [--chrome PATH]

RAW is the output directory of Examples/SiteGallery. OUT must not exist. Web pages and
e-books are shown by Chrome, PDF by Poppler, Word and OpenDocument files by LibreOffice.
All of them use the fonts in RAW/fonts and nothing is retouched. OUT gets WebP pictures
and pictures.json with the size of each.

Needs Chrome, poppler-utils, LibreOffice Writer and Math, and Pillow.
"""
import argparse
import concurrent.futures
import glob
import json
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile

from PIL import Image, ImageChops, ImageOps

MODES = ('light', 'dark')
PAGE_WIDTH = 900
SMALL_WIDTH = 480


class PictureError(Exception):
    pass


def run(command, **options):
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=240, **options)
    except FileNotFoundError:
        raise PictureError(f'{command[0]} is not installed') from None
    if result.returncode:
        raise PictureError(f'{" ".join(command)}\n{result.stdout[-2000:]}{result.stderr[-2000:]}')
    return result.stdout


def read_json(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)


class Studio:
    def __init__(self, raw, out, chrome):
        self.raw, self.out, self.chrome = os.path.abspath(raw), os.path.abspath(out), chrome
        self.work = tempfile.mkdtemp(prefix='site-pictures-')
        self.sizes = {}
        os.makedirs(self.out)
        # The same fonts for every program, without installing them.
        config = os.path.join(self.work, 'fonts.conf')
        with open(config, 'w', encoding='utf-8') as f:
            f.write('<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "fonts.dtd"><fontconfig>'
                    '<include ignore_missing="yes">/etc/fonts/fonts.conf</include>'
                    f'<dir>{self.raw}/fonts</dir><cachedir>{self.work}/fontcache</cachedir></fontconfig>')
        self.env = {**os.environ, 'FONTCONFIG_FILE': config}

    def save(self, image, name, width=None):
        image = image.convert('RGB')
        if width and image.width > width:
            image = image.resize((width, round(image.height * width / image.width)), Image.LANCZOS)
        path = os.path.join(self.out, f'{name}.webp')
        os.makedirs(os.path.dirname(path), exist_ok=True)
        image.save(path, quality=86, method=4)
        self.sizes[f'{name}.webp'] = image.size

    def shoot(self, page, size, dark=False, scale=1.5):
        """The top of a page in a window of one size."""
        with tempfile.TemporaryDirectory(dir=self.work) as folder:
            shot = os.path.join(folder, 'shot.png')
            run([self.chrome, '--headless', '--no-sandbox', '--disable-gpu', '--hide-scrollbars', '--allow-file-access-from-files',
                 f'--user-data-dir={folder}/profile', f'--force-device-scale-factor={scale}',
                 f'--blink-settings=preferredColorScheme={0 if dark else 1}', f'--window-size={size[0]},{size[1]}',
                 '--virtual-time-budget=4000', f'--screenshot={shot}', f'file://{page}'], env=self.env)
            with Image.open(shot) as image:
                return image.convert('RGB')

    def pages(self, pdf, dpi=120):
        with tempfile.TemporaryDirectory(dir=self.work) as folder:
            run(['pdftoppm', '-r', str(dpi), '-png', pdf, os.path.join(folder, 'page')], env=self.env)
            pages = []
            for path in sorted(glob.glob(os.path.join(folder, 'page*.png'))):
                with Image.open(path) as image:
                    pages.append(image.convert('RGB'))
            if not pages:
                raise PictureError(f'{pdf} has no pages')
            return pages

    # -- One job per picture ---------------------------------------------------
    def web(self, folder, name):
        self.save(self.shoot(os.path.join(folder, 'index.html'), (PAGE_WIDTH, 1220)), name, 1100)

    def book(self, file, name, dark):
        with tempfile.TemporaryDirectory(dir=self.work) as folder:
            with zipfile.ZipFile(file) as archive:
                archive.extractall(folder)
            chapters = [p for p in glob.glob(os.path.join(folder, '**', '*.xhtml'), recursive=True) if 'nav' not in os.path.basename(p)]
            if len(chapters) != 1:
                raise PictureError(f'{file} has {len(chapters)} chapters, the picture shows one')
            page = self.shoot(chapters[0], (480, 720), dark, 2)
            # The margin is the reading system's, not the book's.
            self.save(ImageOps.expand(page, 56, page.getpixel((0, 0))), name)

    def document(self, pdf, name):
        for number, page in enumerate(self.pages(pdf), 1):
            self.save(page, f'{name}-{number}')

    def first_page(self, pdf, name):
        self.save(self.pages(pdf, 96)[0], name, SMALL_WIDTH * 2)

    def snippet(self, folder, name):
        """A short page, cut below its last line."""
        image = self.shoot(os.path.join(folder, 'index.html'), (660, 1400), scale=2)
        empty = Image.new('RGB', image.size, image.getpixel((image.width - 1, image.height - 1)))
        box = ImageChops.difference(image, empty).getbbox()
        if not box:
            raise PictureError(f'{folder} shows nothing')
        self.save(image.crop((0, 0, image.width, min(image.height, box[3] + max(box[1], 40)))), name)

    def spread(self, pdf, name):
        """All pages of a short PDF side by side, for things only paper has."""
        pages = self.pages(pdf, 72)
        gap, height = 24, max(p.height for p in pages)
        sheet = Image.new('RGB', (sum(p.width for p in pages) + gap * (len(pages) + 1), height + 2 * gap), '#8b93a7')
        left = gap
        for page in pages:
            sheet.paste(page, (left, gap))
            left += page.width + gap
        self.save(sheet, name)

    def office(self, documents):
        """Word and OpenDocument files, converted by LibreOffice in one run."""
        folder, out = os.path.join(self.work, 'office'), os.path.join(self.work, 'office-pdf')
        os.makedirs(folder)
        files = []
        for name in documents:
            for mode in MODES:
                for kind in ('docx', 'odt'):
                    copy = os.path.join(folder, f'{name}-{mode}-{kind}.{kind}')
                    shutil.copyfile(os.path.join(self.raw, 'documents', name, mode, f'document.{kind}'), copy)
                    files.append(copy)
        run(['soffice', '--headless', f'-env:UserInstallation=file://{self.work}/office-profile', '--convert-to', 'pdf',
             '--outdir', out, *files], env=self.env)
        jobs = []
        for path in files:
            name, mode, kind = os.path.splitext(os.path.basename(path))[0].rsplit('-', 2)
            pdf = os.path.join(out, f'{name}-{mode}-{kind}.pdf')
            if not os.path.isfile(pdf):
                raise PictureError(f'LibreOffice did not open {name} as {kind}')
            jobs.append((self.document, pdf, f'documents/{name}/{mode}/{kind}'))
        return jobs

    def make(self):
        info = read_json(os.path.join(self.raw, 'info.json'))
        syntax = {i['id']: i for g in read_json(os.path.join(os.path.dirname(__file__), '../../Docs/Site/syntax.json'))['groups']
                  for i in g['items']}
        names = sorted({key.split('/')[0] for key in info['documents']})
        jobs = []
        for key in info['documents']:
            folder, target = os.path.join(self.raw, 'documents', key), f'documents/{key}'
            jobs += [(self.web, folder, f'{target}/html'), (self.document, os.path.join(folder, 'document.pdf'), f'{target}/pdf'),
                     (self.book, os.path.join(folder, 'document.epub'), f'{target}/epub', key.endswith('/dark'))]
        for key in info['wall']:
            jobs.append((self.first_page, os.path.join(self.raw, 'wall', key, 'document.pdf'), f'wall/{key}'))
        for key in info['syntax']:
            folder = os.path.join(self.raw, 'syntax', key)
            if syntax[key.split('/')[0]].get('picture') == 'pdf':
                jobs.append((self.spread, os.path.join(folder, 'document.pdf'), f'syntax/{key}'))
            else:
                jobs.append((self.snippet, folder, f'syntax/{key}'))
        for name in info['native']:
            jobs.append((self.native, os.path.join(self.raw, 'native', name), 'native/' + os.path.splitext(name)[0]))
        with concurrent.futures.ThreadPoolExecutor(max(2, os.cpu_count() or 2)) as pool:
            office = pool.submit(self.office, names)
            running = [pool.submit(job[0], *job[1:]) for job in jobs]
            running += [pool.submit(job[0], *job[1:]) for job in office.result()]
            for job in running:
                job.result()
        with open(os.path.join(self.out, 'pictures.json'), 'w', encoding='utf-8') as f:
            json.dump(dict(sorted(self.sizes.items())), f, indent=1)
            f.write('\n')
        shutil.rmtree(self.work, ignore_errors=True)

    def native(self, path, name):
        with Image.open(path) as image:
            self.save(image, name, 1400)


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('raw')
    parser.add_argument('out')
    parser.add_argument('--chrome', default=next(filter(None, map(shutil.which, (
        'google-chrome', 'chromium', 'chromium-browser'))), '/opt/pw-browsers/chromium'))
    args = parser.parse_args(argv)
    if os.path.exists(args.out):
        print(f'error: {args.out} exists', file=sys.stderr)
        return 1
    try:
        studio = Studio(args.raw, args.out, args.chrome)
        studio.make()
    except PictureError as error:
        print(f'error: {error}', file=sys.stderr)
        return 1
    print(f'{len(studio.sizes)} pictures in {args.out}')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
