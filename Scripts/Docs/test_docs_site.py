#!/usr/bin/env python3
"""Tests of the documentation site's release decisions, pages and checks.

    python3 Scripts/Docs/test_docs_site.py

Adapted from Scripts/Docs/test_docs_site.py of Swift Diagram Engine and Swift Math Engine (Apache-2.0).
"""
import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, file))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


resolve = load('resolve_release', 'resolve-release.py')
native = load('native_inputs', 'native.py')
site = load('site', 'site.py')
check = load('check_site', 'check-site.py')


def release(tag, draft=False, prerelease=False):
    return {'tag_name': tag, 'draft': draft, 'prerelease': prerelease,
            'html_url': f'https://github.com/o/r/releases/tag/{tag}', 'published_at': '2026-12-18T14:28:30Z'}


RELEASES = [release('1.1.0-rc.1', prerelease=True), release('1.0.1'), release('1.0.0'),
            release('1.0.0-rc.3', prerelease=True), release('2.0.0', draft=True)]
SHAS = {'1.0.1': 'a' * 40, '1.0.0': 'b' * 40, '1.1.0': 'c' * 40}


def published(tag, **flags):
    return {'action': 'published', 'release': release(tag, **flags)}


class NativeInputs(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.source, self.bundle = Path(temp.name) / 'source', Path(temp.name) / 'native'
        (self.source / 'Docs/Site').mkdir(parents=True)
        (self.source / 'Sources').mkdir()
        (self.bundle / 'inputs').mkdir(parents=True)
        self.git('init', '-q')
        self.edit('Sources/Sample.swift', 'public struct Sample {}')

    def git(self, *args):
        subprocess.run(['git', '-c', 'user.name=Tester', '-c', 'user.email=test@example.com', '-c', 'commit.gpgsign=false',
                        *args], cwd=self.source, check=True)

    def edit(self, path, text):
        (self.source / path).write_text(text)
        self.git('add', path)
        self.git('commit', '-qm', path)

    def test_only_what_the_mac_reads_changes_the_key(self):
        before = native.key(self.source, self.source)
        self.edit('Docs/Site/site.css', 'body { color: red }')
        self.assertEqual(native.key(self.source, self.source), before)
        for path in ('Docs/Site/gallery.json', 'Sources/Sample.swift', 'Package.resolved'):
            self.edit(path, 'changed')
            self.assertNotEqual(native.key(self.source, self.source), before)
            before = native.key(self.source, self.source)

    def test_identity_and_source_link(self):
        (self.bundle / 'key').write_text('k')
        (self.bundle / 'inputs/inputs.json').write_text('{"modified":false,"commit":"original"}')
        with self.assertRaisesRegex(ValueError, 'another release'):
            native.prepare(self.source, self.bundle, 'k', 'release', 'different')
        with self.assertRaisesRegex(ValueError, 'do not match'):
            native.prepare(self.source, self.bundle, 'wrong-key', 'preview', 'original')
        (self.bundle / 'checkout-uri').write_text('file:///old')
        (self.bundle / 'graphs').mkdir()
        graph = self.bundle / 'graphs/SwiftUIMD.symbols.json'
        graph.write_text('{"symbols":[{"location":{"uri":"file:///old/Sources/Sample.swift"}},{}]}')
        native.prepare(self.source, self.bundle, 'k', 'release', 'original')
        self.assertEqual(json.loads(graph.read_text())['symbols'][0]['location']['uri'], (self.source / 'Sources/Sample.swift').as_uri())


class ReleaseDecisions(unittest.TestCase):
    def decide(self, name, event, ref='refs/tags/x', releases=RELEASES):
        return resolve.decide(name, event, ref, 'main', releases, SHAS.__getitem__)

    def test_newest_stable_release_is_published(self):
        plan = self.decide('release', published('1.0.1'))
        self.assertEqual((plan['deploy'], plan['mode'], plan['tag'], plan['sha']), (True, 'release', '1.0.1', 'a' * 40))

    def test_older_tag_is_not_published(self):
        with self.assertRaisesRegex(resolve.Rejected, 'not the documented release'):
            self.decide('release', published('1.0.0'))

    def test_prerelease_and_draft_are_not_published(self):
        with self.assertRaisesRegex(resolve.Rejected, 'not the documented release'):
            self.decide('release', published('1.1.0-rc.1', prerelease=True))
        with self.assertRaisesRegex(resolve.Rejected, 'draft'):
            self.decide('release', published('2.0.0', draft=True))

    def test_prerelease_version_without_flag_is_not_published(self):
        with self.assertRaisesRegex(resolve.Rejected, 'not the documented release'):
            self.decide('release', published('1.1.0-rc.1'))

    def test_edited_release_is_not_published(self):
        with self.assertRaisesRegex(resolve.Rejected, 'not published'):
            self.decide('release', {'action': 'edited', 'release': release('1.0.1')})

    def test_rejections_of_releases_do_not_fail_the_run(self):
        try:
            self.decide('release', published('1.0.0'))
        except resolve.Rejected as rejected:
            self.assertFalse(rejected.fatal)

    def test_manual_rebuild_resolves_current_stable_release(self):
        plan = self.decide('workflow_dispatch', {}, ref='refs/heads/main')
        self.assertEqual((plan['deploy'], plan['tag'], plan['sha']), (True, '1.0.1', 'a' * 40))

    def test_manual_rebuild_from_other_ref_fails(self):
        for ref in ('refs/heads/feature', 'refs/tags/1.0.0'):
            with self.assertRaises(resolve.Rejected) as context:
                self.decide('workflow_dispatch', {}, ref=ref)
            self.assertTrue(context.exception.fatal)

    def test_manual_rebuild_without_stable_release_fails(self):
        with self.assertRaisesRegex(resolve.Rejected, 'no release'):
            self.decide('workflow_dispatch', {}, ref='refs/heads/main', releases=[release('0.5.1'), release('0.6.0-rc.1', prerelease=True)])

    def test_newest_candidate_is_documented_until_the_first_stable_release(self):
        candidates = [release('0.5.1'), release('1.0.0-rc.9', prerelease=True), release('1.0.0-rc.10', prerelease=True),
                      release('1.0.0-rc.11', draft=True, prerelease=True)]
        self.assertEqual(resolve.documented_release(candidates)['tag_name'], '1.0.0-rc.10')
        plan = resolve.decide('release', published('1.0.0-rc.10', prerelease=True), 'x', 'main', candidates, lambda tag: 'd' * 40)
        self.assertEqual((plan['deploy'], plan['mode'], plan['tag']), (True, 'release', '1.0.0-rc.10'))
        with self.assertRaisesRegex(resolve.Rejected, 'not the documented release'):
            self.decide('release', published('0.5.1'), releases=candidates)
        stable = candidates + [release('1.0.0'), release('1.1.0-rc.1', prerelease=True)]
        self.assertEqual(resolve.documented_release(stable)['tag_name'], '1.0.0')
        with self.assertRaisesRegex(resolve.Rejected, 'no longer the documented release'):
            resolve.recheck('1.0.0-rc.10', 'd' * 40, stable, lambda tag: 'd' * 40)

    def test_pull_request_is_a_preview(self):
        event = {'pull_request': {'number': 7, 'head': {'sha': 'd' * 40}}}
        plan = self.decide('pull_request', event)
        self.assertEqual((plan['build'], plan['deploy'], plan['mode'], plan['sha']), (True, False, 'preview', 'd' * 40))

    def test_highest_version_wins_over_list_order(self):
        newer = [release('1.0.10'), release('1.0.9'), release('1.0.2')]
        self.assertEqual(resolve.documented_release(newer)['tag_name'], '1.0.10')

    def test_recheck_refuses_stale_builds(self):
        resolve.recheck('1.0.1', 'a' * 40, RELEASES, SHAS.__getitem__)
        with self.assertRaisesRegex(resolve.Rejected, 'no longer the documented release'):
            resolve.recheck('1.0.1', 'a' * 40, RELEASES + [release('1.1.0')], SHAS.__getitem__)
        with self.assertRaisesRegex(resolve.Rejected, 'moved'):
            resolve.recheck('1.0.1', 'e' * 40, RELEASES, SHAS.__getitem__)


class Template(unittest.TestCase):
    def render(self, text, flags=(), values=None):
        return site.render_template(text, set(flags), (values or {}).get)

    def test_blocks_and_placeholders(self):
        text = 'a<!-- if:x -->X{{v}}<!-- endif:x -->b<!-- if-not:x -->N<!-- endif-not:x -->c'
        self.assertEqual(self.render(text, {'x'}, {'v': '1'}), 'aX1bc')
        self.assertEqual(self.render(text, set(), {'v': '1'}), 'abNc')

    def test_nested_blocks(self):
        text = '<!-- if:a -->A<!-- if:b -->B<!-- endif:b --><!-- endif:a -->'
        self.assertEqual(self.render(text, {'a'}), 'A')
        self.assertEqual(self.render(text, {'a', 'b'}), 'AB')
        self.assertEqual(self.render(text, {'b'}), '')

    def test_unknown_placeholder_and_unbalanced_block_fail(self):
        with self.assertRaises(site.SiteError):
            self.render('{{nope}}')
        with self.assertRaises(site.SiteError):
            self.render('<!-- if:a -->open')

    def test_source_text_is_escaped(self):
        self.assertEqual(site.esc('A["<b>x</b>"] --> B'), 'A[&quot;&lt;b&gt;x&lt;/b&gt;&quot;] --&gt; B')


class Drawings(unittest.TestCase):
    def problems(self, body):
        return check.svg_problems(f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">{body}</svg>')

    def test_plain_svg_passes(self):
        self.assertEqual(self.problems('<style>.a{fill:url(#g)}</style><use xlink:href="#a"/><image href="data:image/png;base64,AA"/>'), [])

    def test_active_and_external_content_fails(self):
        for body in ('<script>1</script>', '<g onclick="x()"/>', '<image href="https://example.invalid/a.png"/>',
                     '<style>@import "a.css";</style>', '<rect fill="url(https://example.invalid/#g)"/>',
                     '<a href="javascript:x()"/>', '<foreignObject><iframe xmlns="http://www.w3.org/1999/xhtml"/></foreignObject>'):
            self.assertTrue(self.problems(body), body)
        self.assertTrue(check.svg_problems('<!DOCTYPE svg><svg/>'))
        self.assertTrue(check.svg_problems('<svg'))

class Pages(unittest.TestCase):
    """What the pages take out of the files that the writers made."""

    def test_bodies_without_the_page_around_them(self):
        self.assertEqual(site.html_body('<body><main>\n<p>x</p>\n</main></body>'), '<p>x</p>')
        self.assertEqual(site.latex_body('\\begin{document}\n\\maketitle\nText\n\\end{document}\n'), 'Text')
        self.assertEqual(site.latex_body('\\begin{document}\nText\n\\end{document}\n'), 'Text')
        self.assertEqual(site.typst_body('#let a(x) = {\n  x\n}\n#let b(x) = {\n  x\n}\n\n= Title\n'), '= Title')
        for body in (site.html_body, site.latex_body, site.typst_body):
            with self.assertRaises(site.SiteError):
                body('nothing')

    def test_excerpt_says_that_it_ends_early(self):
        self.assertEqual(site.excerpt('a\nb\nc', 2), 'a\nb\n…')
        self.assertEqual(site.excerpt('a\nb', 2), 'a\nb')

    def test_every_format_has_its_facts(self):
        folder = Path(HERE).parents[1] / 'Docs/Site'
        formats = json.loads((folder / 'formats.json').read_text(encoding='utf-8'))['formats']
        self.assertEqual(sorted(f['file'] for f in formats), sorted(set(check.DOCUMENT_FILES) - {'theme.typ', 'theme.sty'} | {'document.epub'}))
        for entry in formats:
            self.assertTrue(entry['facts'] and entry['lead'] and entry['summary'], entry['id'])

    def test_every_syntax_example_is_on_the_page(self):
        folder = Path(HERE).parents[1] / 'Docs/Site'
        groups = json.loads((folder / 'syntax.json').read_text(encoding='utf-8'))['groups']
        self.assertEqual(sorted(i['id'] for g in groups for i in g['items']), sorted(p.stem for p in (folder / 'syntax').glob('*.md')))


PICTURES = [f'documents/one/{mode}/{view}.webp' for view in ('html', 'epub', 'pdf-1', 'docx-1', 'odt-1') for mode in ('light', 'dark')]


def example(name):
    """The smallest file that is what its name says."""
    if name.endswith(('.epub', '.docx', '.odt', '.zip')):
        packed = io.BytesIO()
        with zipfile.ZipFile(packed, 'w') as archive:
            archive.writestr('a', 'a')
        return packed.getvalue()
    return {'.pdf': '%PDF-1.7', '.html': '<!DOCTYPE html><html><body><p>x</p></body></html>'}.get(os.path.splitext(name)[1], 'text')


class Checks(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.site = os.path.join(self.dir, 'site')
        route = 'M/documentation/m/'
        meta = ('<meta name="swift-markdown-docs:version" content="1.0.0"><meta name="swift-markdown-docs:commit" '
                f'content="{"a" * 40}">')
        self.files = {
            'index.html': f'{meta}<a href="#x">x</a><p id="x">from: &quot;1.0.0&quot;)</p>'
                          f'<a href="{route}">M</a><a href="gallery/#g">g</a>'
                          f'<a href="https://github.com/o/r/blob/{"a" * 40}/one">s</a><img src="pic.svg" alt="" width="1" height="1">',
            'gallery/index.html': f'{meta}<p id="g"><a href="../#x">x</a>',
            '404.html': '<a href="/P/">home</a>', 'pic.svg': '<svg/>',
            'pictures/pictures.json': json.dumps({name: [1, 1] for name in PICTURES}), **{f'pictures/{name}': 'RIFF0000WEBP' for name in PICTURES},
            **{f'files/one/{mode}/{name}': example(name) for mode in ('light', 'dark') for name in [*check.DOCUMENT_FILES, 'one-typst.zip', 'one-latex.zip']},
            **{f'wall/petrol/{mode}/{name}': example(name) for mode in ('light', 'dark') for name in ('index.html', 'document.pdf')},
            'M/index.html': '<script>var baseUrl = "/P/M/"</script><template id="custom-header">Documentation for 1.0.0</template>'
                            '<script src="/P/M/js/a.js"></script>',
            'M/js/a.js': '', 'M/theme-settings.json': '{}', 'M/index/index.json': '{}',
            f'{route}index.html': '<script>var baseUrl = "/P/M/"</script>Documentation for 1.0.0',
            'M/data/documentation/m.json': json.dumps({'references': {
                'doc://m/a': {'url': '/documentation/m/a'}, 'img': {'variants': [{'url': '/images/m/i.png'}]}}}),
            'M/data/documentation/m/a.json': '{}', 'M/images/m/i.png': '',
        }
        for name, text in self.files.items():
            self.put(name, text)
        self.info = {'mode': 'release', 'tag': '1.0.0', 'version': '1.0.0', 'commit': 'a' * 40, 'pathPrefix': '/P/',
                     'pages': ['index.html', 'gallery/index.html'], 'modules': {'M': route}, 'repository': 'o/r',
                     'documents': {'one': {'light': [], 'dark': []}}, 'themes': ['petrol']}
        self.write_info()

    def tearDown(self):
        shutil.rmtree(self.dir)

    def put(self, name, text):
        path = os.path.join(self.site, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'wb') as f:
            f.write(text if isinstance(text, bytes) else text.encode())

    def write_info(self):
        self.put('build-info.json', json.dumps(self.info))

    def run_check(self, *extra):
        with contextlib.redirect_stdout(io.StringIO()) as output:
            status = check.main([self.site, *extra])
        self.output = output.getvalue()
        return status

    def assertFails(self, text, *extra):
        self.assertEqual(self.run_check(*extra), 1)
        self.assertIn(text, self.output)

    def test_clean_site_passes(self):
        self.assertEqual(self.run_check('--expect-version', '1.0.0', '--expect-modules', 'M'), 0, self.output)

    def test_candidate_must_be_marked(self):
        self.info.update(tag='1.0.0-rc.1', version='1.0.0-rc.1')
        self.write_info()
        self.assertFails('the note about a release candidate is missing')

    def test_stable_release_must_not_be_marked_as_candidate(self):
        self.put('index.html', self.files['index.html'] + '<aside class="preview-banner candidate"></aside>')
        self.assertFails('the note about a release candidate is wrong here')

    def test_missing_asset_fails(self):
        os.remove(os.path.join(self.site, 'pic.svg'))
        self.assertFails('pic.svg does not resolve')

    def test_missing_anchor_on_another_page_fails(self):
        self.put('gallery/index.html', self.files['gallery/index.html'].replace('id="g"', ''))
        self.assertFails('no element with id "g"')

    def test_link_escaping_prefix_fails(self):
        self.put('404.html', '<a href="/other/">x</a>')
        self.assertFails('escapes the prefix')

    def test_broken_docc_reference_fails(self):
        os.remove(os.path.join(self.site, 'M/images/m/i.png'))
        self.assertFails('does not resolve in M')

    def test_wrong_version_fails(self):
        self.assertFails('expected 1.0.1', '--expect-version', '1.0.1')
        self.info['tag'] = '1.0.1'
        self.write_info()
        self.assertFails('does not match version')

    def test_preview_without_banner_or_revision_fails(self):
        self.info['mode'] = 'preview'
        self.write_info()
        self.assertFails('lacks its preview banner')
        self.assertIn('the package line does not say revision', self.output)

    def test_missing_module_fails(self):
        self.assertFails('differ from the expected', '--expect-modules', 'M,N')

    def test_missing_or_damaged_example_fails(self):
        os.remove(os.path.join(self.site, 'files/one/dark/document.pdf'))
        self.put('files/one/light/document.docx', 'text')
        self.assertFails('files/one/dark/document.pdf: is missing')
        self.assertIn('files/one/light/document.docx: is not an archive', self.output)

    def test_example_page_that_runs_or_loads_something_fails(self):
        for body, message in (('<script>1</script>', 'contains <script>'), ('<p onclick="x()">a</p>', 'event handler onclick'),
                              ('<img src="https://example.invalid/a.png" />', 'loads https://example.invalid'), ('<p>', 'not well-formed'),
                              ('<style>a { src: url("no.ttf") }</style>', 'names no.ttf')):
            self.put('wall/petrol/light/index.html', f'<!DOCTYPE html><html><body>{body}</body></html>')
            self.assertFails(message)

    def test_missing_picture_fails(self):
        self.put('pictures/pictures.json', json.dumps({name: [1, 1] for name in PICTURES[1:]}))
        self.assertFails('one has no light picture as html')

    def test_link_to_a_source_the_commit_lacks_fails(self):
        source = os.path.join(self.dir, 'source')
        os.makedirs(source)
        self.assertFails('no such path in the documented commit', '--external', '--source', source)
        open(os.path.join(source, 'one'), 'w').close()
        self.assertEqual(self.run_check('--external', '--source', source), 0, self.output)
        # In a release the tooling is the documented commit, so its folders are linked too.
        os.remove(os.path.join(source, 'one'))
        os.mkdir(os.path.join(source, 'one'))
        self.assertEqual(self.run_check('--external', '--source', source), 0, self.output)


if __name__ == '__main__':
    unittest.main(verbosity=2)
