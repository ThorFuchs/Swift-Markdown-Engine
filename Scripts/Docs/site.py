#!/usr/bin/env python3
"""Assembles the documentation site from DocC archives and the site inputs.

The site is one static directory, served below /<pathPrefix>/ (GitHub Pages of
a project repository):

    index.html, formats/, syntax/, themes/, gallery/   the pages, from Docs/Site
    <Module>/         one DocC archive per product
    files/<document>/<mode>/   every output of the example documents, to open or download
    wall/<theme>/<mode>/       the same document in every theme
    fonts/            the free fonts those files name, with their licences
    pictures/         photographs of the files, from Scripts/Docs/pictures.py
    assets/           banner and icon
    build-info.json   version, commits and every route

Every output, picture and message comes from the inputs that Scripts/Docs/inputs.py made
with the documented source. Something missing there is an error, never a gap on a page.
The page templates and styles come from the tooling checkout. Docs/DOCS-SITE.md explains it.

Adapted from Scripts/Docs/site.py of Swift Diagram Engine and Swift Math Engine (Apache-2.0).
"""
import argparse
import datetime
import glob
import html
import json
import os
import re
import shutil
import sys
import zipfile

MODES = ('light', 'dark')


class SiteError(Exception):
    pass


def read(path):
    try:
        with open(path, encoding='utf-8') as f:
            return f.read()
    except FileNotFoundError:
        raise SiteError(f'{path} is missing') from None


def read_json(path):
    return json.loads(read(path))


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)


def esc(text):
    return html.escape(str(text), quote=True)


def slug(text):
    return re.sub(r'[^a-z0-9]+', '-', text.lower()).strip('-')


def match_version(root, spec):
    found = re.search(spec['pattern'], read(os.path.join(root, spec['file'])))
    if not found:
        raise SiteError(f'{spec["file"]}: no match for {spec["pattern"]}')
    return found.group(1)


def inline_text(fragments):
    """Plain text of a DocC inline content list (abstracts)."""
    out = []
    for item in fragments or []:
        kind = item.get('type')
        if kind == 'text':
            out.append(item.get('text', ''))
        elif kind == 'codeVoice':
            out.append(item.get('code', ''))
        elif 'inlineContent' in item:
            out.append(inline_text(item['inlineContent']))
        elif kind == 'reference':
            out.append(item.get('overridingTitle') or item.get('identifier', '').rsplit('/', 1)[-1])
    return ''.join(out)


# ---------------------------------------------------------------------------
# Template: <!-- if:NAME --> … <!-- endif:NAME -->, <!-- if-not:NAME --> …
# <!-- endif-not:NAME -->, and {{placeholder}}. Blocks of different names may
# nest; an unknown placeholder or an unbalanced block is an error.

BLOCK = re.compile(r'[ \t]*<!-- (if|if-not):([^ ]+) -->\n?(.*?)[ \t]*<!-- end\1:\2 -->\n?', re.S)
PLACEHOLDER = re.compile(r'\{\{([^{}]+)\}\}')


def render_template(text, flags, resolve):
    while True:
        new = BLOCK.sub(lambda m: m.group(3) if (m.group(2) in flags) == (m.group(1) == 'if') else '', text)
        if new == text:
            break
        text = new
    left = re.search(r'<!-- (end)?(if|if-not)[:-][^>]*-->', text)
    if left:
        raise SiteError(f'unbalanced template block: {left.group(0)}')

    def substitute(m):
        value = resolve(m.group(1).strip())
        if value is None:
            raise SiteError(f'unknown placeholder {{{{{m.group(1)}}}}}')
        return value
    return PLACEHOLDER.sub(substitute, text)


def deep_merge(base, over):
    merged = dict(base)
    for key, value in over.items():
        merged[key] = deep_merge(merged[key], value) if isinstance(value, dict) and isinstance(merged.get(key), dict) else value
    return merged


def format_date(stamp):
    day = datetime.datetime.fromisoformat(stamp.replace('Z', '+00:00'))
    return f'{day.day} {day.strftime("%B %Y")}'


def number_word(n):
    words = ['no', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve']
    return words[n] if n < len(words) else str(n)


# ---------------------------------------------------------------------------
# What a writer made of the text, without the page around it

def html_body(text):
    found = re.search(r'<main>\n(.*)</main>', text, re.S)
    if not found:
        raise SiteError('an HTML output has no <main>')
    return found.group(1).strip()


def typst_body(text):
    """After the last definition of the prelude."""
    found = list(re.finditer(r'^#let .*?^\}\n', text, re.S | re.M))
    if not found:
        raise SiteError('a Typst output has no prelude')
    return text[found[-1].end():].strip()


def latex_body(text):
    found = re.search(r'\\begin\{document\}\n(?:\\maketitle\n)?(.*)\\end\{document\}', text, re.S)
    if not found:
        raise SiteError('a LaTeX output has no document')
    return found.group(1).strip()


def word_equation(archive):
    """The equation with a fraction and Greek letters: α = λ / (ρ c_p)."""
    with zipfile.ZipFile(archive) as docx:
        document = docx.read('word/document.xml').decode()
    for equation in re.findall(r'<m:oMath>.*?</m:oMath>', document, re.S):
        if 'α' in equation and '<m:f>' in equation and '∂' not in equation:
            return equation
    raise SiteError('document.docx has no native equation for the diffusivity')


def excerpt(text, lines, width=0):
    kept = text.splitlines()
    more = len(kept) > lines
    kept = [line if not width or len(line) <= width else line[:width] + ' …' for line in kept[:lines]]
    return '\n'.join(kept + (['…'] if more else []))


# ---------------------------------------------------------------------------

class Site:
    def __init__(self, args):
        self.args = args
        self.tooling, self.source = os.path.abspath(args.tooling), os.path.abspath(args.source)
        self.inputs, self.out = os.path.abspath(args.inputs), os.path.abspath(args.out)
        self.config = read_json(self.tool('Docs/Site/site.json'))
        self.gallery = read_json(self.tool('Docs/Site/gallery.json'))
        self.syntax = read_json(self.tool('Docs/Site/syntax.json'))['groups']
        spec = read_json(self.tool('Docs/Site/formats.json'))
        self.formats, self.formula = spec['formats'], spec['formula']
        self.prefix = '/' + self.config['pathPrefix'].strip('/') + '/'
        self.repo_url = f'https://github.com/{self.config["repository"]}'
        self.version = match_version(self.source, self.config['version'])
        self.flags = {args.mode}
        self.routes, self.root, self.page, self.written = {}, '', '', []

    def tool(self, path):
        return os.path.join(self.tooling, path)

    def raw(self, *path):
        return os.path.join(self.inputs, 'raw', *path)

    # -- Inputs ---------------------------------------------------------------
    def load_inputs(self):
        self.info = read_json(os.path.join(self.inputs, 'inputs.json'))
        if self.info['commit'] != self.args.sha or self.info['modified']:
            message = (f'the inputs belong to {self.info["commit"][:7]}{" with changes" if self.info["modified"] else ""}, '
                       f'the source is {self.args.sha[:7]}')
            if self.args.mode == 'release':
                raise SiteError(message)
            print(f'warning: {message}', file=sys.stderr)
        self.made, self.session = read_json(self.raw('info.json')), read_json(self.raw('session.json'))
        self.sizes = read_json(os.path.join(self.inputs, 'pictures', 'pictures.json'))
        self.commands = {c['id']: c for c in read_json(os.path.join(self.inputs, 'commands', 'commands.json'))}
        for name, there in (('diagrams', self.made['diagrams']), ('native', bool(self.made['native']))):
            if there:
                self.flags.add(name)
            elif self.args.mode == 'release':
                raise SiteError(f'the inputs have no {name}: a release needs inputs made on macOS')
        for document in self.gallery['documents']:
            document['source'] = read(self.tool(document['file']))

    def copy_files(self):
        for asset in self.config['assets']:
            shutil.copy2(self.tool(asset), self.out)
        for entry in self.config['toolingFiles']:
            target = os.path.join(self.out, entry['to'])
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copy2(self.tool(entry['from']), target)
        shutil.copytree(self.raw('documents'), os.path.join(self.out, 'files'))
        shutil.copytree(self.raw('wall'), os.path.join(self.out, 'wall'))
        shutil.copytree(self.raw('fonts'), os.path.join(self.out, 'fonts'))
        shutil.copytree(os.path.join(self.inputs, 'pictures'), os.path.join(self.out, 'pictures'))
        # Typst and LaTeX need several files, so they are also offered as one archive.
        for document in self.gallery['documents']:
            for mode in MODES:
                folder = os.path.join(self.out, 'files', document['id'], mode)
                for name, main in (('typst', 'main.typ'), ('latex', 'document.tex')):
                    self.archive(folder, f'{document["id"]}-{name}', main)

    def archive(self, folder, name, main):
        text = read(os.path.join(folder, main))
        parts = [main, *('theme.typ',) * (main == 'main.typ'), *('theme.sty',) * (main == 'document.tex')]
        for path in sorted(glob.glob(os.path.join(folder, '*', '*'))):
            relative = os.path.relpath(path, folder)
            if relative in text:
                parts.append(relative)
        with zipfile.ZipFile(os.path.join(folder, f'{name}.zip'), 'w', zipfile.ZIP_DEFLATED) as zipped:
            for part in parts:
                entry = zipfile.ZipInfo(f'{name}/{part}', (1980, 1, 1, 0, 0, 0))
                entry.compress_type, entry.external_attr = zipfile.ZIP_DEFLATED, 0o644 << 16
                with open(os.path.join(folder, part), 'rb') as f:
                    zipped.writestr(entry, f.read())

    # -- DocC archives --------------------------------------------------------
    def docc(self):
        built = read(os.path.join(self.args.archives, 'modules.txt')).split()
        theme = read_json(self.tool(self.config['docc']['theme']))
        header = read(self.tool(self.config['docc']['header']))
        self.modules = []
        for group in self.config['modules']:
            for module in group['items']:
                name = module['name']
                if name not in built:
                    continue
                target = os.path.join(self.out, name)
                shutil.copytree(os.path.join(self.args.archives, f'{name}.doccarchive'), target)
                if f'var baseUrl = "{self.prefix}{name}/"' not in read(os.path.join(target, 'index.html')):
                    raise SiteError(f'{name}: archive is not built for {self.prefix}{name}/ (docc.py needs --hosting-base)')
                # The site's colours and quick navigation, over the catalog's own theme.
                theme_path = os.path.join(target, 'theme-settings.json')
                own = read_json(theme_path) if os.path.exists(theme_path) else {}
                write(theme_path, json.dumps(deep_merge(own, theme), indent=2) + '\n')
                # A bar above DocC's navigation that leads back to the landing page.
                template = f'<template id="custom-header">{render_template(header, self.flags, self.value)}</template>'
                for path in glob.glob(os.path.join(target, '**', '*.html'), recursive=True):
                    page = read(path)
                    if 'id="custom-header"' not in page:
                        write(path, re.sub(r'(<body[^>]*>)', lambda m: m.group(1) + template, page, count=1))
                self.link_dependencies(target)
                page = read_json(os.path.join(target, 'data', 'documentation', f'{name.lower()}.json'))
                route = f'{name}/documentation/{name.lower()}/'
                if not os.path.exists(os.path.join(self.out, route, 'index.html')):
                    raise SiteError(f'{route} has no static index.html')
                self.routes[name] = route
                self.modules.append({**module, 'group': group['title'], 'route': route, 'abstract': inline_text(page.get('abstract'))})
        if not self.modules:
            raise SiteError('no DocC archive was built')
        self.missing = [m['name'] for g in self.config['modules'] for m in g['items'] if m['name'] not in built]
        if self.missing:
            self.flags.add('missing-modules')

    def link_dependencies(self, archive):
        """Source links into a package checkout lead to that package's repository."""
        pins = {}
        for pin in read_json(os.path.join(self.source, 'Package.resolved'))['pins']:
            location = re.sub(r'\.git$', '', pin['location'])
            pins[location.rsplit('/', 1)[-1]] = f'{location}/blob/{pin["state"]["revision"]}/'
        pattern = re.compile(re.escape(f'{self.repo_url}/blob/{self.args.sha}/.build/checkouts/') + r'([^/"]+)/')
        for path in glob.glob(os.path.join(archive, 'data', '**', '*.json'), recursive=True):
            text = read(path)
            plain = text.replace('\\/', '/')
            if '.build/checkouts/' in plain:
                write(path, pattern.sub(lambda m: pins[m.group(1)], plain))

    # -- Markup ---------------------------------------------------------------
    def picture(self, path, alt, lazy=True, link=None):
        """A light and a dark photograph; `path` holds {mode}."""
        # LibreOffice sets the formulas of a Word file in black, whatever the paper. Word pictures
        # therefore show the light file on a dark page too; formats.json says so.
        modes = ('light', 'light') if '/docx-' in path else MODES
        light, dark = (path.format(mode=mode) + '.webp' for mode in modes)
        for name in (light, dark):
            if name not in self.sizes:
                raise SiteError(f'the picture {name} is missing')
        width, height = self.sizes[light]
        base, loading = f'{self.root}pictures/', ' loading="lazy"' if lazy else ''
        other = self.sizes[dark]
        inner = (f'<picture><source media="(prefers-color-scheme: dark)" srcset="{base}{dark}" width="{other[0]}" height="{other[1]}">'
                 f'<img src="{base}{light}" width="{width}" height="{height}" alt="{esc(alt)}"{loading}></picture>')
        return f'<a href="{esc(link)}">{inner}</a>' if link else inner

    def one_picture(self, name, alt):
        width, height = self.sizes[f'{name}.webp']
        return f'<img src="{self.root}pictures/{name}.webp" width="{width}" height="{height}" alt="{esc(alt)}" loading="lazy">'

    def code(self, text, label=None, copy=None, wraps=False):
        button = f'<button class="copy" type="button" data-copy="{copy}">Copy</button>' if copy else ''
        attributes = (f' id="{copy}"' if copy else '') + (f' aria-label="{esc(label)}"' if label else '') + (' class="wraps"' if wraps else '')
        return f'<div class="code">{button}<pre{attributes}><code>{esc(text)}</code></pre></div>'

    def document(self, name):
        return next(d for d in self.gallery['documents'] if d['id'] == name)

    def output(self, document, file, mode='light'):
        return self.raw('documents', document, mode, file)

    # -- Index ----------------------------------------------------------------
    def showcase(self):
        """One document in four formats."""
        document, parts = self.document('plate'), []
        for kind, label in (('html', 'Web page'), ('pdf-1', 'PDF'), ('docx-1', 'Word'), ('epub', 'E-book')):
            target = {'html': 'html', 'pdf-1': 'pdf', 'docx-1': 'docx', 'epub': 'epub'}[kind]
            parts.append(f'      <li class="{target}"><a href="formats/{target}/">{self.picture(f"documents/plate/{{mode}}/{kind}", document["alt"] + f", as {label}", lazy=False)}'
                         f'<span>{label}</span></a></li>')
        return '\n'.join(parts)

    def formula_forms(self):
        """The same formula as every format holds it."""
        page = html_body(read(self.output('plate', 'index.html')))
        maths = next((m for m in re.findall(r'<math.*?</math>', page, re.S) if '<mi>α</mi>' in m and '<mfrac' in m and '∂' not in m), None)
        if not maths:
            raise SiteError('index.html has no MathML for the diffusivity')
        typst = next((m for m in re.findall(r'\$[^$]+\$', typst_body(read(self.output('plate', 'main.typ')))) if 'frac' in m and 'α' in m), None)
        latex = next((m for m in re.findall(r'\\docmath\{.*?\}(?=[:.,\s])', read(self.output('plate', 'document.tex'))) if '\\alpha' in m), None)
        if not typst or not latex:
            raise SiteError('the Typst or LaTeX output lacks the diffusivity')
        # Without the TeX that travels along as an annotation, the classes and the empty spaces.
        plain = re.sub(r'<annotation.*?</annotation>|</?semantics>|<mspace[^>]*></mspace>', '', maths, flags=re.S)
        plain = re.sub(r' (?:class|xmlns|display|data-[\w-]+)="[^"]*"', '', plain)
        shown = [('TeX, in the source', self.formula), ('Typst and PDF', typst), ('LaTeX', latex),
                 ('HTML and EPUB: MathML', plain),
                 ('Word: Office Math', word_equation(self.output('plate', 'document.docx')))]
        if self.formula not in self.document('plate')['source']:
            raise SiteError('formats.json shows a formula that the document lacks')
        return '\n'.join(f'        <div><dt>{esc(label)}</dt><dd>{self.code(text, label, wraps=True)}</dd></div>' for label, text in shown)

    def session_blocks(self):
        rows = []
        names = {'heading': 'Heading', 'paragraph': 'Paragraph', 'math': 'Formula', 'alert': 'Alert', 'table': 'Table', 'code': 'Code',
                 'list': 'List', 'footnote-definition': 'Footnote'}
        for block in self.session['blocks']:
            text = block['text']
            if block['kind'] == 'math':
                text = 'Display formula'
            state = {'kept': 'kept', 'changed': 'changed', 'inserted': 'new'}[block['state']]
            kind = names.get(block['kind'], block['kind'].capitalize())
            rows.append(f'        <li class="{state}"><span class="kind">{esc(kind)}</span><span class="text">{esc(text)}</span>'
                        f'<span class="tag">{state}</span></li>')
        return '\n'.join(rows)

    def stream_chart(self):
        """How many blocks a reader sees after each piece of a stream."""
        previews = self.session['previews']
        top, step = max(p['blocks'] for p in previews), 100 / len(previews)
        bars = ''.join(f'<rect x="{i * step + step * .12:.2f}" y="{40 - 38 * p["blocks"] / top:.2f}" width="{step * .76:.2f}" '
                       f'height="{38 * p["blocks"] / top:.2f}" rx=".6"/>' for i, p in enumerate(previews))
        return (f'<svg class="stream" viewBox="0 0 100 40" role="img" aria-label="After {len(previews)} pieces of {self.session["chunk"]} bytes '
                f'the document grows from {previews[0]["blocks"]} to {previews[-1]["blocks"]} blocks">{bars}</svg>')

    def format_table(self):
        head = ''.join(f'<th scope="col">{x}</th>' for x in ('Format', 'Formulas', 'Diagrams', 'Footnotes', 'Theme', 'Made on'))
        rows = ''.join(
            f'<tr><th scope="row"><a href="{self.root}formats/{f["id"]}/">{esc(f["title"])}</a><small><code>{esc(f["file"])}</code></small></th>'
            + ''.join(f'<td>{esc(f[k])}</td>' for k in ('formulas', 'diagrams', 'footnotes', 'look', 'platforms')) + '</tr>\n' for f in self.formats)
        return f'<table class="capabilities"><thead><tr>{head}</tr></thead><tbody>\n{rows}</tbody></table>'

    def module_groups(self):
        parts = []
        for group in self.config['modules']:
            cards = [f'      <li><a href="{self.root}{m["route"]}"><strong>{esc(m["name"])}</strong><span class="abstract">{esc(m["abstract"])}</span>'
                     f'<span class="meta">{esc(m["platforms"])} · <code>{esc(m["entry"])}</code></span></a></li>'
                     for m in self.modules if m['group'] == group['title']]
            if cards:
                parts.append(f'    <h3 class="sub">{esc(group["title"])}</h3>\n    <p class="note">{esc(group["text"])}</p>\n'
                             '    <ul class="modules">\n' + '\n'.join(cards) + '\n    </ul>')
        return '\n'.join(parts)

    # -- Formats --------------------------------------------------------------
    def format_cards(self):
        parts = []
        for entry in self.formats:
            if entry.get('picture'):
                art = self.picture(f'documents/plate/{{mode}}/{entry["picture"]}', '')
            else:
                art = f'<span class="source" aria-hidden="true">{esc(self.format_source(entry, 13))}</span>'
            parts.append(f'      <li><a href="{self.root}formats/{entry["id"]}/"><span class="crop">{art}</span>'
                         f'<span class="label"><strong>{esc(entry["title"])}</strong><span class="abstract">{esc(entry["summary"])}</span></span></a></li>')
        return '\n'.join(parts)

    def format_source(self, entry, lines, document='plate'):
        text = read(self.output(document, entry['file']))
        body = {'typst': typst_body, 'latex': latex_body}.get(entry['id'], str.strip)(text)
        return excerpt(body, lines, 150)

    def reports(self, name):
        """The list items for what a build reported, each with the formats that reported it."""
        notes = self.made[name.split('/')[0]][name.split('/', 1)[1]]['notes']
        titles = {f['id']: f['title'] for f in self.formats}
        items = []
        for note in notes:
            formats = [titles[t] for t in note['targets'] if t in titles]
            where = 'Every format' if len(formats) >= len(self.written_formats(name)) else ', '.join(formats)
            items.append(f'<li><strong>{esc(where)}:</strong> {esc(note["message"])} <code>{esc(note["code"])}</code></li>')
        return ''.join(items)

    def written_formats(self, name):
        """The formats that the build `name` wrote."""
        files = self.made[name.split('/')[0]][name.split('/', 1)[1]]['files']
        return [f['id'] for f in self.formats if f['file'] in files]

    def downloads(self, document, entry):
        file = entry['file']
        links = []
        for mode in MODES:
            if entry['look'] in ('None', 'Light and dark') and mode == 'dark':
                continue
            base = f'{self.root}files/{document["id"]}/{mode}/'
            name = f'{document["id"]}-{entry["id"]}.zip' if entry.get('archive') else file
            label = {'Light or dark': mode.capitalize()}.get(entry['look'], 'File')
            save = '' if entry['id'] in ('html', 'pdf', 'text') else ' download'
            links.append(f'<a href="{base}{name}"{save}>{label}</a>')
        return f'<span class="downloads">{" · ".join(links)}</span>'

    def format_page(self, entry):
        place = self.formats.index(entry)
        if entry.get('picture'):
            pictures = []
            for document in self.gallery['documents']:
                pictures.append(f'      <figure class="page {entry["id"]}">{self.picture("documents/" + document["id"] + "/{mode}/" + entry["picture"], document["alt"])}'
                                f'<figcaption><strong>{esc(document["title"])}</strong>{self.downloads(document, entry)}</figcaption></figure>')
            examples = '    <div class="sheets">\n' + '\n'.join(pictures) + '\n    </div>'
        else:
            rows = ''.join(f'<li><strong>{esc(d["title"])}</strong> {self.downloads(d, entry)}</li>' for d in self.gallery['documents'])
            examples = (f'    {self.code(self.format_source(entry, 60), entry["title"] + " output")}\n'
                        f'    <ul class="files">{rows}</ul>')
        command = {'html': 'html', 'text': 'text'}.get(entry['id'], entry['id'])
        module = self.routes.get(entry['module'])
        near = [f'<a href="../{f["id"]}/">{label} {esc(f["title"])}</a>' for f, label in
                ((self.formats[place - 1], 'Previous:'), (self.formats[(place + 1) % len(self.formats)], 'Next:'))]
        return {
            'format_title': esc(entry['title']), 'format_id': entry['id'], 'format_lead': esc(entry['lead']), 'format_summary': esc(entry['summary']),
            'format_file': esc(entry['file']), 'format_formulas': esc(entry['formulas']), 'format_diagrams': esc(entry['diagrams']),
            'format_footnotes': esc(entry['footnotes']), 'format_look': esc(entry['look']), 'format_platforms': esc(entry['platforms']),
            'format_facts': ''.join(f'<li>{esc(x)}</li>' for x in entry['facts']),
            'format_limits': ('<h3>Good to know</h3><ul>' + ''.join(f'<li>{esc(x)}</li>' for x in entry['limits']) + '</ul>') if entry['limits'] else '',
            'format_examples': examples, 'format_near': ' · '.join(near), 'format_command': esc(f'mdc build note.md -o Note --target {command}'),
            'format_module': f'<a href="{self.root}{module}">{entry["module"]}</a>' if module else f'<code>{entry["module"]}</code>',
            'format_art': self.picture(f'documents/plate/{{mode}}/{entry["picture"]}', self.document('plate')['alt'], lazy=False)
            if entry.get('picture') else self.code(self.format_source(entry, 18), entry['title'] + ' excerpt'),
        }

    # -- Syntax ---------------------------------------------------------------
    def syntax_jump(self):
        return ''.join(f'<li><a href="{self.root}syntax/#{g["id"]}">{esc(g["title"])}</a></li>' for g in self.syntax)

    def syntax_groups(self):
        parts = []
        for group in self.syntax:
            items = '\n'.join(self.syntax_item(item) for item in group['items'])
            parts.append(f'''<section id="{group["id"]}" class="band{" alt" if self.syntax.index(group) % 2 else ""}" aria-labelledby="{group["id"]}-title">
  <div class="wrap">
    <h2 id="{group["id"]}-title">{esc(group["title"])}</h2>
    <p class="section-lead">{esc(group["summary"])}</p>
{items}
  </div>
</section>''')
        return '\n'.join(parts)

    def syntax_item(self, item):
        name, folder = item['id'], self.raw('syntax', item['id'], 'light')
        source = read(self.tool(f'{self.gallery["syntax"]["directory"]}/{name}.md')).strip('\n')
        shown = [('HTML', html_body(read(os.path.join(folder, 'index.html')))), ('Typst', typst_body(read(os.path.join(folder, 'main.typ')))),
                 ('LaTeX', latex_body(read(os.path.join(folder, 'document.tex')))), ('Text', read(os.path.join(folder, 'document.txt')).strip('\n'))]
        outputs = ''.join(f'<details name="{name}-output"><summary>{label}</summary>{self.code(excerpt(text, 40, 400), f"{item["title"]} as {label}")}</details>'
                          for label, text in shown)
        notes = self.reports(f'syntax/{name}/light')
        messages = f'\n        <div class="messages"><strong>The build reports</strong><ul>{notes}</ul></div>' if notes else ''
        width, height = self.sizes[f'syntax/{name}/light.webp']
        paper = ' paper' if item.get('picture') and height > width else ''
        return f'''    <article class="syntax" id="{name}" aria-labelledby="{name}-title">
      <div>
        <h3 id="{name}-title">{esc(item["title"])}</h3>
        <p>{esc(item["note"])}</p>
        {self.code(source, copy=f"md-{name}", wraps=True)}
      </div>
      <div>
        <div class="result{paper}">{self.picture(f"syntax/{name}/{{mode}}", f"{item['title']}, rendered")}</div>
        <div class="outputs">{outputs}</div>{messages}
      </div>
    </article>'''

    def syntax_strip(self):
        parts = []
        for name in ('alerts', 'tables', 'math-matrix', 'code'):
            item = next(i for g in self.syntax for i in g['items'] if i['id'] == name)
            parts.append(f'      <li><a href="syntax/#{name}"><span class="crop{" centre" if name.startswith("math") else ""}">{self.picture(f"syntax/{name}/{{mode}}", item["title"] + ", rendered")}</span>'
                         f'<span class="label"><strong>{esc(item["title"])}</strong></span></a></li>')
        return '\n'.join(parts)

    # -- Themes ---------------------------------------------------------------
    def theme_cards(self):
        parts, document = [], self.document(self.gallery['wall']['document'])
        for name in self.gallery['wall']['themes']:
            key, sides = slug(name), []
            for mode in MODES:
                base = f'{self.root}wall/{key}/{mode}/'
                sides.append(f'<figure><a href="{base}index.html">{self.one_picture(f"wall/{key}/{mode}", f"{document['title']} in the theme {name}, {mode}")}</a>'
                             f'<figcaption>{mode.capitalize()}: <a href="{base}index.html">web page</a>, <a href="{base}document.pdf">PDF</a></figcaption></figure>')
            parts.append(f'    <article class="theme" id="{key}" aria-labelledby="{key}-title"><h3 id="{key}-title">{esc(name)}</h3><div class="pair">{"".join(sides)}</div></article>')
        return '\n'.join(parts)

    def theme_strip(self):
        parts = []
        for name, mode in (('Petrol', 'light'), ('Graphite Study', 'dark'), ('Linen Editorial', 'light'), ('Editorial', 'dark'), ('Ocean Notes', 'light'), ('Sage Modern', 'dark')):
            parts.append(f'        <a href="themes/#{slug(name)}">{self.one_picture(f"wall/{slug(name)}/{mode}", f"The theme {name}, {mode}")}</a>')
        return '\n'.join(parts)

    # -- Gallery --------------------------------------------------------------
    def gallery_cards(self):
        return '\n'.join(
            f'      <li><a href="{self.root}gallery/#{d["id"]}"><span class="crop">{self.picture("documents/" + d["id"] + "/{mode}/pdf-1", d["alt"])}</span>'
            f'<span class="label"><strong>{esc(d["title"])}</strong><span class="abstract">{esc(d["summary"])}</span></span></a></li>'
            for d in self.gallery['documents'])

    def gallery_views(self, document):
        views = [('pdf', 'PDF'), ('html', 'Web page'), ('epub', 'E-book'), ('docx', 'Word'), ('odt', 'OpenDocument')]
        if 'native' in self.flags and document.get('native', True):
            views.insert(1, ('native', 'SwiftUI view'))
        return views

    def gallery_documents(self):
        parts = []
        for place, document in enumerate(self.gallery['documents']):
            name, panels = document['id'], []
            for view, label in self.gallery_views(document):
                if view == 'native':
                    pages = [f'native/{name}-{{mode}}']
                else:
                    pages = [f'documents/{name}/{{mode}}/{view}'] if view in ('html', 'epub') else [
                        f'documents/{name}/{{mode}}/{view}-{n}' for n in range(1, 9) if f'documents/{name}/light/{view}-{n}.webp' in self.sizes
                        and f'documents/{name}/dark/{view}-{n}.webp' in self.sizes]
                shots = ''.join(f'<li>{self.picture(p, document["alt"] if i == 0 else f"{document["title"]}, page {i + 1}")}</li>' for i, p in enumerate(pages))
                panels.append(f'      <div class="view {view}" data-view="{view}"><h4>{label}</h4><ul class="pages" tabindex="0" aria-label="{esc(document["title"])} as {label}">{shots}</ul></div>')
            choices = ''.join(f'<label><input type="radio" name="view-{name}" value="{view}"{" checked" if i == 0 else ""}>{label}</label>'
                              for i, (view, label) in enumerate(self.gallery_views(document)))
            files = ''.join(f'<li><strong>{esc(f["title"])}</strong> {self.downloads(document, f)}</li>' for f in self.formats)
            notes = self.reports(f'documents/{name}/light')
            messages = ''
            if notes:
                messages = '\n      <details><summary>What the build reports</summary><ul class="reports">' + notes + '</ul></details>'
            parts.append(f'''<section id="{name}" class="band{" alt" if place % 2 else ""} specimen" aria-labelledby="{name}-title">
  <div class="wrap">
    <p class="eyebrow">{esc(document["kind"])} · theme {esc(document["theme"])}</p>
    <h2 id="{name}-title">{esc(document["title"])}</h2>
    <p class="section-lead">{esc(document["summary"])}</p>
    <fieldset class="chooser" hidden><legend>Show as</legend><div class="segments">{choices}</div></fieldset>
{chr(10).join(panels)}
    <div class="below">
      <div><h3>Files</h3><ul class="files">{files}</ul></div>
      <div><h3>Source</h3>
      <details><summary>Show the Markdown</summary>{self.code(document["source"].strip(), copy=f"source-{name}")}</details>{messages}</div>
    </div>
  </div>
</section>''')
        return '\n'.join(parts)

    # -- Values for the templates ---------------------------------------------
    def command(self, name):
        if name not in self.commands:
            raise SiteError(f'no command {name} in the inputs')
        return self.commands[name]

    def value(self, key):
        if key in self.values:
            return self.values[key]
        kind, _, name = key.partition(':')
        if kind == 'doc':
            if name not in self.routes:
                if self.args.mode == 'release' and name not in self.missing:
                    raise SiteError(f'{{{{{key}}}}}: {name} is not part of this build')
                return f'{self.root}#reference'
            return self.root + self.routes[name]
        if kind == 'command_lines':
            return esc('\n'.join('swift run ' + self.command(x)['run'] for x in name.split(',')))
        if kind == 'command_output':
            command = self.command(name)
            text = command['stderr'] if command['status'] else command['stdout']
            return esc(excerpt(re.sub(r'^(options|counters) .*\n?', '', text, flags=re.M).strip(), 14, 150))
        if kind == 'command_files':
            return ', '.join(f'<code>{esc(f)}</code>' for f in self.command(name)['files'])
        if kind == 'program':
            return esc(read(self.tool(f'{self.config["quickStart"]}/Sources/{name}/main.swift')).rstrip())
        if kind == 'program_output':
            return esc(read(os.path.join(self.inputs, 'quickstart', f'{name}.txt')).rstrip())
        if kind == 'include':
            return read(self.tool(f'Docs/Site/{name}')).rstrip()
        if kind == 'syntax_output':
            item, _, form = name.partition('/')
            text = read(self.raw('syntax', item, 'light', {'html': 'index.html'}[form]))
            return esc(html_body(text))
        if kind == 'syntax_source':
            return esc(read(self.tool(f'Docs/Site/syntax/{name}.md')).strip())
        if kind == 'native_picture':
            return self.picture(f'native/{name}-{{mode}}', self.document(name)['alt'] + ', in a SwiftUI view')
        makers = {'site_header': self.site_header, 'site_footer': self.site_footer, 'preview_banner': self.preview_banner,
                  'showcase': self.showcase, 'formula_forms': self.formula_forms, 'session_blocks': self.session_blocks,
                  'stream_chart': self.stream_chart, 'format_table': self.format_table, 'module_groups': self.module_groups,
                  'format_cards': self.format_cards, 'syntax_groups': self.syntax_groups, 'syntax_strip': self.syntax_strip, 'syntax_jump': self.syntax_jump,
                  'theme_cards': self.theme_cards, 'theme_strip': self.theme_strip, 'gallery_cards': self.gallery_cards,
                  'gallery_documents': self.gallery_documents}
        return makers[key]() if key in makers else None

    @property
    def candidate(self):
        return self.args.mode == 'release' and '-' in self.version

    def base_values(self):
        a = self.args
        line = f'from: "{self.version}"' if a.mode == 'release' else f'revision: "{a.sha}"'
        self.values = {
            'title': esc(self.config['title']), 'repo_url': self.repo_url,
            # A preview shows the revision it documents next to the version it carries.
            'version': esc(self.version if a.mode == 'release' else f'{self.version}+{a.sha[:7]}'),
            'package_version': esc(self.version), 'sha': a.sha, 'sha_short': a.sha[:7],
            'source_tree': f'{self.repo_url}/tree/{a.sha}', 'source_blob': f'{self.repo_url}/blob/{a.sha}',
            'tooling_blob': f'{self.repo_url}/blob/{a.tooling_sha}',
            'release_url': esc(a.release_url or f'{self.repo_url}/tree/{a.sha}'),
            'release_date': esc(format_date(a.release_date)) if a.release_date else '',
            'build_date': format_date(a.build_time), 'site_root': self.prefix,
            'preview_note': ' (preview of an unreleased revision)' if a.mode == 'preview' else ' (release candidate)' if self.candidate else '',
            'package_line': esc(f'.package(url: "{self.repo_url}.git", {line})'),
        }

    def input_values(self):
        s, strict = self.session, self.made['strict']
        if s['late'] != 'refused' or strict['files']:
            raise SiteError('a late result was accepted, or a strict build wrote files')
        self.values.update({
            'format_count': number_word(len(self.formats)), 'Format_count': number_word(len(self.formats)).capitalize(),
            'theme_count': number_word(len(self.gallery['wall']['themes'])), 'Theme_count': number_word(len(self.gallery['wall']['themes'])).capitalize(),
            'syntax_count': str(sum(len(g['items']) for g in self.syntax)), 'module_count': str(len(self.modules)),
            'session_document': esc(s['document']), 'session_total': str(len(s['blocks'])), 'session_changed': number_word(s['changed']),
            'session_changed_blocks': 'block' if s['changed'] == 1 else 'blocks', 'session_kept': str(s['kept']),
            'session_artwork': str(s['artwork']), 'session_redrawn': number_word(s['redrawn']),
            'session_find': esc(s['find']), 'session_replace': esc(s['replace']), 'session_chunk': str(s['chunk']),
            'session_previews': str(len(s['previews'])), 'session_moved': number_word(s['move']['moved']),
            'made_on': esc(self.info['platform']), 'missing_modules': ', '.join(f'<code>{m}</code>' for m in self.missing),
        })

    # -- Shared page parts ----------------------------------------------------
    def site_header(self):
        r = self.root

        def link(folder, text):
            current = ' aria-current="page"' if self.page.startswith(folder) else ''
            return f'<a href="{r}{folder}"{current}>{text}</a>'
        return f'''<header class="top">
  <div class="wrap top-row">
    <a class="brand" href="{r or './'}" aria-label="{self.values["title"]}, home">
      <img class="brand-mark" src="{r}assets/favicon.svg" width="32" height="32" alt="">
      <span class="brand-name">Swift Markdown <span>Engine</span></span>
    </a>
    <button class="nav-toggle" type="button" aria-expanded="false" aria-controls="site-nav">Menu</button>
    <nav id="site-nav" class="site-nav" aria-label="Site">
      <a href="{r}#get-started">Get started</a>
      <a href="{r}#capabilities">Capabilities</a>
      {link("formats/", "Formats")}
      {link("syntax/", "Syntax")}
      {link("themes/", "Themes")}
      {link("gallery/", "Gallery")}
      <a href="{r}#reference">API reference</a>
      <a href="{self.repo_url}">GitHub</a>
    </nav>
  </div>
</header>'''

    def preview_banner(self):
        v = self.values
        if self.candidate:
            return (f'<aside class="preview-banner candidate" aria-label="Release candidate">\n  <div class="wrap"><strong>Release candidate.</strong> This site documents '
                    f'<a href="{v["release_url"]}">{v["version"]}</a>. Details can still change before {v["version"].split("-")[0]}.</div>\n</aside>')
        if self.args.mode != 'preview':
            return ''
        return (f'<aside class="preview-banner" aria-label="Preview">\n  <div class="wrap"><strong>Preview.</strong> This site documents revision '
                f'<a href="{v["source_tree"]}"><code>{v["sha_short"]}</code></a>, which is not a published release.</div>\n</aside>')

    def site_footer(self):
        v = self.values
        return f'''<footer class="foot">
  <div class="wrap foot-grid">
    <p>Documentation for {v["title"]} <a href="{v["release_url"]}">{v["version"]}</a>, built from <a href="{v["source_tree"]}"><code>{v["sha_short"]}</code></a> on {v["build_date"]}. Released under the <a href="{v["source_blob"]}/LICENSE">Apache License 2.0</a>. The example files use free fonts under the <a href="{self.root}fonts/inter-OFL.txt">SIL Open Font License</a>.</p>
    <p><a href="{self.repo_url}">Source</a> · <a href="{self.repo_url}/releases">Releases</a> · <a href="{v["source_blob"]}/CHANGELOG.md">Changelog</a> · <a href="{self.root}build-info.json">Build information</a></p>
  </div>
</footer>'''

    # -- Build ----------------------------------------------------------------
    def build(self):
        if os.path.isdir(self.out) and os.listdir(self.out):
            raise SiteError(f'{self.out} is not empty')
        os.makedirs(self.out, exist_ok=True)
        self.base_values()
        self.load_inputs()
        self.copy_files()
        self.docc()
        self.input_values()
        for target, template in self.config['pages'].items():
            self.make_page(target, template, {})
        for entry in self.formats:
            self.root = '../../'
            self.make_page(f'formats/{entry["id"]}/index.html', 'Docs/Site/format.html', self.format_page(entry))
        self.root, self.page = self.prefix, ''
        write(os.path.join(self.out, '404.html'), self.not_found_page())
        self.record()

    def make_page(self, target, template, values):
        self.root, self.page = '../' * target.count('/'), target
        page = render_template(read(self.tool(template)), self.flags, lambda key: values[key] if key in values else self.value(key))
        # Code that is wider than the page scrolls; the keyboard must reach it.
        write(os.path.join(self.out, target), re.sub(r'<pre(?![^>]*tabindex)', '<pre tabindex="0"', page))
        self.written.append(target)

    def record(self):
        a = self.args
        write(os.path.join(self.out, 'build-info.json'), json.dumps({
            'project': self.config['title'], 'repository': self.config['repository'], 'mode': a.mode,
            'version': self.version, 'tag': a.tag or None, 'commit': a.sha, 'releaseURL': a.release_url or None,
            'releaseDate': a.release_date or None, 'toolingCommit': a.tooling_sha, 'examplesCommit': self.info['commit'],
            'examplesMadeOn': self.info['platform'], 'swift': self.info['swift'], 'diagrams': self.made['diagrams'],
            'nativeViews': bool(self.made['native']), 'built': a.build_time, 'pathPrefix': self.prefix, 'pages': self.written,
            'modules': {m['name']: m['route'] for m in self.modules}, 'missingModules': self.missing,
            'documents': {d['id']: {mode: self.made['documents'][f'{d["id"]}/{mode}']['files'] for mode in MODES} for d in self.gallery['documents']},
            'themes': [slug(name) for name in self.gallery['wall']['themes']],
            'dependencies': self.info['dependencies'],
        }, indent=2) + '\n')

    def not_found_page(self):
        v = self.values
        return f'''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Page not found · {v["title"]}</title>
<link rel="stylesheet" href="{self.prefix}site.css"><link rel="icon" href="{self.prefix}assets/favicon.svg" type="image/svg+xml">
<script src="{self.prefix}site.js" defer></script></head>
<body>{self.site_header()}<main id="main" class="band"><div class="wrap">
<h1>Page not found</h1>
<p class="lead">This address is not part of the documentation for {v["title"]} {v["version"]}. A page may have moved between versions.</p>
<p class="actions"><a class="button primary" href="{self.prefix}">Home</a> <a class="button" href="{self.prefix}#reference">API reference</a></p>
</div></main></body></html>
'''


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--tooling', required=True, help='checkout with Docs/Site and this script')
    parser.add_argument('--tooling-sha', required=True)
    parser.add_argument('--source', required=True, help='checkout that was documented')
    parser.add_argument('--sha', required=True, help='commit of the source checkout')
    parser.add_argument('--archives', required=True, help='output directory of docc.py')
    parser.add_argument('--inputs', required=True, help='output directory of inputs.py, with the pictures')
    parser.add_argument('--out', required=True)
    parser.add_argument('--mode', choices=['release', 'preview'], required=True)
    parser.add_argument('--tag', default='')
    parser.add_argument('--release-url', default='')
    parser.add_argument('--release-date', default='')
    parser.add_argument('--build-time', default=datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'))
    args = parser.parse_args(argv)
    if args.mode == 'release' and not (args.tag and args.release_url and args.release_date):
        parser.error('--mode release needs --tag, --release-url and --release-date')
    try:
        site = Site(args)
        if args.mode == 'release' and site.version != args.tag.removeprefix('v'):
            raise SiteError(f'the source says version {site.version}, but the release is {args.tag}')
        site.build()
    except SiteError as error:
        print(f'error: {error}', file=sys.stderr)
        return 1
    print(f'site for {site.version} ({args.mode}, {args.sha[:7]}) in {args.out}: '
          f'{len(site.written)} pages, {len(site.modules)} modules, {len(site.sizes)} pictures')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
