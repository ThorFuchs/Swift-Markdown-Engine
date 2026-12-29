#!/usr/bin/env python3
"""Checks a built documentation site before it is published.

    python3 Scripts/Docs/check-site.py SITE [--source DIR] [--expect-modules A,B]
                                            [--expect-version V] [--expect-sha SHA]
                                            [--external] [--report FILE]

SITE is the output of Scripts/Docs/site.py. The checks:

  structure   the pages, the 404 page and build-info.json exist; every module's
              route, data file and navigator index exist and its archive is
              built for <prefix>/<Module>/.
  links       every href, src and srcset of every HTML page resolves to a file
              of the site, stays below the path prefix, and every #fragment of
              a page exists. Every image has an alternative text and a size.
  docc        every local reference in the DocC render JSON (topics, images,
              downloads, videos) resolves inside its archive.
  version     the pages, the DocC header bar and build-info.json state
              the same version and commit, and the expected ones if given.
  documents   every example file of build-info.json exists and is what its name says:
              the archives open, a PDF is a PDF. An example page is well-formed, runs
              no script and loads nothing from outside; so does every SVG.
  pictures    every picture is a WebP image, and every example has one.
  leaks       no page names the build machine's checkout paths.
  external    with --external: every https link of the pages answers. Links to a
              path of the documented commit are looked up in --source instead.

Exit status 1 lists every problem; 0 prints a summary.

Adapted from Scripts/Docs/check-site.py of Swift Diagram Engine and Swift Math Engine (Apache-2.0).
"""
import argparse
import glob
import html.parser
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree
import zipfile


class Links(html.parser.HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.urls = []
        self.ids = set()
        self.images = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if 'id' in attrs:
            self.ids.add(attrs['id'])
        if tag == 'img':
            self.images.append(attrs)
        for name in ('href', 'src'):
            if attrs.get(name):
                self.urls.append((tag, attrs[name]))
        if attrs.get('srcset'):
            for part in attrs['srcset'].split(','):
                if part.strip():
                    self.urls.append((tag, part.strip().split()[0]))


def read(path):
    with open(path, encoding='utf-8', errors='replace') as f:
        return f.read()


def parse(path):
    parser = Links()
    parser.feed(read(path))
    return parser


class Checker:
    def __init__(self, args):
        self.args = args
        self.site = os.path.abspath(args.site)
        self.problems = []
        self.counts = {}
        info_path = os.path.join(self.site, 'build-info.json')
        if not os.path.exists(info_path):
            self.fail('structure', 'build-info.json is missing')
            self.info = {}
        else:
            self.info = json.loads(read(info_path))
        self.prefix = self.info.get('pathPrefix', '/')

    def fail(self, area, message):
        self.problems.append(f'[{area}] {message}')

    def count(self, area, n=1):
        self.counts[area] = self.counts.get(area, 0) + n

    def local_file(self, path):
        """The file that a site path (below the prefix) serves, or None."""
        path = urllib.parse.unquote(path)
        full = os.path.normpath(os.path.join(self.site, path.lstrip('/')))
        if not (full == self.site or full.startswith(self.site + os.sep)):
            return None
        if os.path.isdir(full):
            full = os.path.join(full, 'index.html')
        return full if os.path.isfile(full) else None

    # -------------------------------------------------------------------
    def structure(self):
        for name in [*self.info.get('pages', ['index.html']), '404.html', 'build-info.json']:
            if not os.path.isfile(os.path.join(self.site, name)):
                self.fail('structure', f'{name} is missing')
        modules = self.info.get('modules', {})
        if not modules:
            self.fail('structure', 'build-info.json lists no modules')
        if self.args.expect_modules:
            expected = set(self.args.expect_modules.split(','))
            if set(modules) != expected:
                self.fail('structure', f'modules {sorted(modules)} differ from the expected {sorted(expected)}')
        for name, route in modules.items():
            found = re.fullmatch(rf'{re.escape(name)}/documentation/([^/]+)/', route)
            lower = found.group(1) if found else name.lower()
            if not found:
                self.fail('structure', f'{name}: unexpected route {route}')
            for needed in (f'{route}index.html', f'{name}/data/documentation/{lower}.json',
                           f'{name}/index/index.json', f'{name}/index.html', f'{name}/theme-settings.json'):
                if not os.path.isfile(os.path.join(self.site, needed)):
                    self.fail('structure', f'{name}: {needed} is missing')
            shell = os.path.join(self.site, name, 'index.html')
            if os.path.isfile(shell):
                text = read(shell)
                if f'var baseUrl = "{self.prefix}{name}/"' not in text:
                    self.fail('structure', f'{name}: index.html is not built for {self.prefix}{name}/')
            self.count('modules')

    # -------------------------------------------------------------------
    def links(self):
        pages = {}
        for page in sorted(glob.glob(os.path.join(self.site, '**', '*.html'), recursive=True)):
            relative = os.path.relpath(page, self.site)
            top = relative.split(os.sep, 1)[0]
            # The DocC route pages are copies of one shell: check one per archive.
            if top in self.info.get('modules', {}) and relative != os.path.join(top, 'index.html'):
                continue
            pages[relative] = parse(page)
        self.ids = {os.path.join(self.site, page): parsed.ids for page, parsed in pages.items()}
        for page, parsed in pages.items():
            page_dir = '/' + os.path.dirname(page).replace(os.sep, '/')
            for tag, url in parsed.urls:
                self.check_url(page, page_dir, url, parsed.ids)
            # The engine writes the example pages; here only their links are checked.
            for image in parsed.images if top_folder(page) not in EXAMPLES else ():
                if 'alt' not in image:
                    self.fail('links', f'{page}: {image.get("src")} has no alternative text')
                if not (image.get('width') and image.get('height')):
                    self.fail('links', f'{page}: {image.get("src")} has no size')
            self.count('pages')

    def check_url(self, page, page_dir, url, ids):
        parts = urllib.parse.urlsplit(url)
        if parts.scheme in ('http', 'https'):
            if parts.scheme == 'http':
                self.fail('links', f'{page}: insecure link {url}')
            self.external.add(url.split('#')[0])
            return
        if parts.scheme in ('mailto', 'data') or url.startswith('javascript:'):
            return
        if parts.scheme or parts.netloc:
            self.fail('links', f'{page}: unexpected link {url}')
            return
        if not parts.path:
            if parts.fragment and parts.fragment not in ids:
                self.fail('links', f'{page}: no element with id "{parts.fragment}"')
            self.count('links')
            return
        if parts.path.startswith('/'):
            if not parts.path.startswith(self.prefix):
                self.fail('links', f'{page}: {url} escapes the prefix {self.prefix}')
                return
            path = parts.path[len(self.prefix):]
        else:
            path = os.path.normpath(os.path.join(page_dir, parts.path)).lstrip('/')
            if path.startswith('..'):
                self.fail('links', f'{page}: {url} leaves the site')
                return
        target = self.local_file(path)
        if not target:
            self.fail('links', f'{page}: {url} does not resolve')
        elif parts.fragment and target in self.ids:
            if parts.fragment not in self.ids[target]:
                self.fail('links', f'{page}: {url}: no element with id "{parts.fragment}"')
        self.count('links')

    # -------------------------------------------------------------------
    def docc(self):
        for name in self.info.get('modules', {}):
            root = os.path.join(self.site, name)
            for path in glob.glob(os.path.join(root, 'data', '**', '*.json'), recursive=True):
                data = json.loads(read(path))
                for key, ref in (data.get('references') or {}).items():
                    for url in reference_urls(ref):
                        self.check_docc_url(name, os.path.relpath(path, self.site), url)
                self.count('docc pages')

    def check_docc_url(self, module, page, url):
        parts = urllib.parse.urlsplit(url)
        if parts.scheme or parts.netloc or not parts.path.startswith('/'):
            return
        path = urllib.parse.unquote(parts.path)
        root = os.path.join(self.site, module)
        candidates = [root + path, root + '/data' + path.rstrip('/') + '.json', os.path.join(root + path, 'index.html')]
        if not any(os.path.isfile(c) for c in candidates):
            self.fail('docc', f'{page}: {url} does not resolve in {module}')
        self.count('docc references')

    # -------------------------------------------------------------------
    def version(self):
        version, commit = self.info.get('version'), self.info.get('commit')
        if self.args.expect_version and version != self.args.expect_version:
            self.fail('version', f'build-info.json says {version}, expected {self.args.expect_version}')
        if self.args.expect_sha and commit != self.args.expect_sha:
            self.fail('version', f'build-info.json says commit {commit}, expected {self.args.expect_sha}')
        if self.info.get('mode') == 'release':
            if (self.info.get('tag') or '').lstrip('v') != version:
                self.fail('version', f'release tag {self.info.get("tag")} does not match version {version}')
        elif self.info.get('mode') != 'preview':
            self.fail('version', f'unknown mode {self.info.get("mode")}')
        pages = self.info.get('pages', ['index.html'])
        for page in pages:
            path = os.path.join(self.site, page)
            if not os.path.isfile(path):
                continue
            text = read(path)
            if f'<meta name="swift-markdown-docs:version" content="{version}">' not in text:
                self.fail('version', f'{page} states another version')
            if f'<meta name="swift-markdown-docs:commit" content="{commit}">' not in text:
                self.fail('version', f'{page} states another commit')
            if self.info.get('mode') == 'preview' and 'class="preview-banner"' not in text:
                self.fail('version', f'{page}: a preview lacks its preview banner')
            if self.info.get('mode') == 'release' and 'class="preview-banner"' in text:
                self.fail('version', f'{page}: a release shows the preview banner')
            candidate = self.info.get('mode') == 'release' and '-' in (version or '')
            if candidate != ('class="preview-banner candidate"' in text):
                self.fail('version', f'{page}: the note about a release candidate is ' + ('missing' if candidate else 'wrong here'))
            if page == 'index.html':
                line = f'from: "{version}")' if self.info.get('mode') == 'release' else f'revision: "{commit}")'
                if line not in text.replace('&quot;', '"'):
                    self.fail('version', f'the package line does not say {line[:-1]}')
        for name in self.info.get('modules', {}):
            shell = os.path.join(self.site, name, 'index.html')
            if os.path.isfile(shell) and f'Documentation for {version}' not in read(shell):
                self.fail('version', f'{name}: the header bar does not state {version}')
        self.count('version checks')

    # -------------------------------------------------------------------
    # -------------------------------------------------------------------
    def documents(self):
        folders = [f'files/{name}/{mode}' for name, modes in self.info.get('documents', {}).items() for mode in modes]
        folders += [f'wall/{name}/{mode}' for name in self.info.get('themes', []) for mode in ('light', 'dark')]
        if not folders:
            self.fail('documents', 'build-info.json lists no example documents')
        for folder in folders:
            files = DOCUMENT_FILES if folder.startswith('files/') else ('index.html', 'document.pdf')
            for name in files:
                for problem in file_problems(os.path.join(self.site, folder, name)):
                    self.fail('documents', f'{folder}/{name}: {problem}')
                self.count('example files')
            archives = glob.glob(os.path.join(self.site, folder, '*.zip'))
            if len(archives) != 2 * folder.startswith('files/'):
                self.fail('documents', f'{folder} has {len(archives)} source archives')
            for archive in archives:
                for problem in file_problems(archive):
                    self.fail('documents', f'{os.path.relpath(archive, self.site)}: {problem}')
        for path in glob.glob(os.path.join(self.site, 'files', '**', '*.svg'), recursive=True):
            for problem in svg_problems(read(path)):
                self.fail('documents', f'{os.path.relpath(path, self.site)} {problem}')

    def pictures(self):
        folder = os.path.join(self.site, 'pictures')
        listed = os.path.join(folder, 'pictures.json')
        names = json.loads(read(listed)) if os.path.isfile(listed) else {}
        for name in names:
            path = os.path.join(folder, name)
            if not os.path.isfile(path) or not is_webp(path):
                self.fail('pictures', f'{name} is missing or not a WebP image')
            self.count('pictures')
        for document in self.info.get('documents', {}):
            for view in ('html', 'epub', 'pdf-1', 'docx-1', 'odt-1'):
                for mode in ('light', 'dark'):
                    if f'documents/{document}/{mode}/{view}.webp' not in names:
                        self.fail('pictures', f'{document} has no {mode} picture as {view}')

    # -------------------------------------------------------------------
    def leaks(self):
        needles = [p for p in (self.args.source and os.path.abspath(self.args.source),
                               os.environ.get('RUNNER_TEMP'), os.environ.get('GITHUB_WORKSPACE')) if p]
        needles += ['/Users/runner/', '/home/runner/', 'file://']
        for path in glob.glob(os.path.join(self.site, '**', '*'), recursive=True):
            if not path.endswith(('.html', '.json', '.css', '.js', '.svg')):
                continue
            # DocC's shells and render JSON are checked one archive at a time.
            text = read(path)
            for needle in needles:
                if needle in text:
                    self.fail('leaks', f'{os.path.relpath(path, self.site)} contains {needle}')
                    break
            self.count('files scanned')

    # -------------------------------------------------------------------
    def external_links(self):
        own = f'https://github.com/{self.info.get("repository")}/blob/{self.info.get("commit")}/'
        for url in sorted(self.external):
            if self.args.source and url.startswith(own):
                file = urllib.parse.unquote(url[len(own):])
                if not os.path.exists(os.path.join(self.args.source, file)):
                    self.fail('external', f'{url}: no such path in the documented commit')
                self.count('links into the documented commit')
                continue
            status = None
            for attempt in range(3):
                try:
                    request = urllib.request.Request(url, method='GET', headers={'User-Agent': 'docs-site-check'})
                    with urllib.request.urlopen(request, timeout=20) as response:
                        status = response.status
                    break
                except urllib.error.HTTPError as error:
                    status = error.code
                    if error.code not in (429, 500, 502, 503, 504):
                        break
                except (urllib.error.URLError, TimeoutError) as error:
                    status = str(error)
                time.sleep(2 * (attempt + 1))
            if status != 200:
                self.fail('external', f'{url}: {status}')
            self.count('external links')

    def run(self):
        self.external = set()
        self.structure()
        self.links()
        self.docc()
        self.version()
        self.documents()
        self.pictures()
        self.leaks()
        if self.args.external:
            self.external_links()
        return not self.problems


# ---------------------------------------------------------------------------
# Example files

EXAMPLES = {'files', 'wall'}
DOCUMENT_FILES = ('index.html', 'document.pdf', 'document.epub', 'document.docx', 'document.odt', 'main.typ', 'theme.typ',
                  'document.tex', 'theme.sty', 'document.txt')


def top_folder(page):
    return page.split(os.sep, 1)[0]


def is_webp(path):
    with open(path, 'rb') as f:
        head = f.read(12)
    return head[:4] == b'RIFF' and head[8:] == b'WEBP'


def file_problems(path):
    """Why an example file is not what its name says."""
    if not os.path.isfile(path):
        return ['is missing']
    if path.endswith(('.epub', '.docx', '.odt', '.zip')):
        try:
            with zipfile.ZipFile(path) as archive:
                broken = archive.testzip()
        except zipfile.BadZipFile:
            return ['is not an archive']
        return [f'{broken} is damaged'] if broken else []
    if path.endswith('.pdf'):
        with open(path, 'rb') as f:
            return [] if f.read(5) == b'%PDF-' else ['is not a PDF']
    text = read(path)
    if path.endswith('.html'):
        return page_problems(path, text)
    return [] if text.strip() else ['is empty']


def page_problems(path, text):
    try:
        root = xml.etree.ElementTree.fromstring(re.sub(r'^<!DOCTYPE html>', '', text, flags=re.I))
    except xml.etree.ElementTree.ParseError as error:
        return [f'is not well-formed: {error}']
    problems = []
    for element in root.iter():
        name = element.tag.rsplit('}', 1)[-1].lower() if isinstance(element.tag, str) else ''
        if name in ('script', 'iframe', 'object', 'embed', 'form', 'base'):
            problems.append(f'contains <{name}>')
        if name in ('img', 'image', 'source', 'link'):
            address = element.get('src') or element.get('srcset') or element.get('href') or ''
            if re.match(r'(https?:)?//', address):
                problems.append(f'loads {address[:60]}')
        problems += [f'has the event handler {key}' for key in element.attrib if key.lower().startswith('on')]
        if name == 'style':
            for url in re.findall(r'url\(\s*["\']?([^)"\']+)', element.text or ''):
                if not url.startswith(('#', 'data:')) and not os.path.isfile(os.path.join(os.path.dirname(path), url)):
                    problems.append(f'names {url[:60]}, which is not on the site')
    return problems


# ---------------------------------------------------------------------------
# Drawings

ACTIVE = {'script', 'iframe', 'object', 'embed', 'audio', 'video', 'form', 'input', 'link', 'meta', 'base'}


def svg_problems(text):
    """Why an SVG must not be published: broken, active or dependent on other files."""
    if '<!DOCTYPE' in text or '<!ENTITY' in text:
        return ['declares a document type or entities']
    try:
        root = xml.etree.ElementTree.fromstring(text)
    except xml.etree.ElementTree.ParseError as error:
        return [f'is not well-formed XML: {error}']
    problems = []
    if root.tag != '{http://www.w3.org/2000/svg}svg':
        problems.append(f'is a {root.tag}, not an SVG')
    for element in root.iter():
        if not isinstance(element.tag, str):
            continue
        name = element.tag.rsplit('}', 1)[-1].lower()
        if name in ACTIVE:
            problems.append(f'contains <{name}>')
        if name == 'style':
            problems += css_problems(element.text or '')
        for key, value in element.attrib.items():
            key = key.rsplit('}', 1)[-1].lower()
            if key.startswith('on'):
                problems.append(f'has the event handler {key}')
            elif key in ('href', 'src') and not re.match(r'#|data:image/(png|jpeg|gif|webp);', value.strip()):
                problems.append(f'refers to {value[:60]}')
            else:
                problems += css_problems(value)
    return problems


def css_problems(css):
    found = ['imports a style sheet'] if '@import' in css else []
    for url in re.findall(r'url\(\s*["\']?([^)"\']+)', css):
        if not url.startswith(('#', 'data:')):
            found.append(f'loads {url[:60]}')
    return found


def reference_urls(ref):
    if isinstance(ref.get('url'), str):
        yield ref['url']
    for variant in ref.get('variants') or []:
        if isinstance(variant.get('url'), str):
            yield variant['url']
    poster = ref.get('poster')
    if isinstance(poster, str) and poster.startswith('/'):
        yield poster


def main(argv):
    parser = argparse.ArgumentParser(description='Checks a built documentation site.')
    parser.add_argument('site')
    parser.add_argument('--source', help='the documented checkout, whose path no page may name')
    parser.add_argument('--expect-modules', help='comma-separated modules the site must document')
    parser.add_argument('--expect-version')
    parser.add_argument('--expect-sha')
    parser.add_argument('--external', action='store_true', help='also request every https link of the pages')
    parser.add_argument('--report', help='write the summary as Markdown to this file')
    args = parser.parse_args(argv)
    checker = Checker(args)
    ok = checker.run()
    info = checker.info
    lines = [f'Site {info.get("version")} ({info.get("mode")}) at {str(info.get("commit"))[:7]}, prefix {checker.prefix}',
             '', '| Check | Count |', '| --- | --- |']
    lines += [f'| {k} | {v:,} |' for k, v in checker.counts.items()]
    lines += ['', f'Modules: {", ".join(info.get("modules", {}))}']
    if checker.problems:
        lines += ['', f'{len(checker.problems)} problems:'] + [f'- {p}' for p in checker.problems]
    else:
        lines += ['', 'No problems.']
    report = '\n'.join(lines)
    print(report)
    if args.report:
        with open(args.report, 'a', encoding='utf-8') as f:
            f.write(report + '\n')
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
