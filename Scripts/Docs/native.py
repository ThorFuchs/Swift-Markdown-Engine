#!/usr/bin/env python3
"""Shares what only a Mac can make between runs of the site workflow.

    python3 Scripts/Docs/native.py key SOURCE                  names the inputs of a Mac run
    python3 Scripts/Docs/native.py graphs SOURCE OUT BUILD     public symbol graphs of every product
    python3 Scripts/Docs/native.py prepare SOURCE BUNDLE KEY MODE SHA
                                                               checks a bundle and moves its links

A bundle holds inputs/ from inputs.py, graphs/, checkout-uri and key. Changing a template,
a style or a script that runs on Linux leaves the key as it is, so the Mac isn't needed again.

Adapted from Scripts/Docs/native.py of Swift Diagram Engine (Apache-2.0).
"""
import glob
import hashlib
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

TOOLING = Path(__file__).resolve().parents[2]
SOURCE_INPUTS = ['Package.swift', 'Package.resolved', 'VERSION', 'Sources']
TOOL_INPUTS = ['Scripts/Docs/inputs.py', 'Scripts/Docs/native.py', 'Scripts/Docs/docc.py', 'Examples/QuickStart', 'Examples/SiteGallery',
               'Docs/Site/site.json', 'Docs/Site/gallery.json', 'Docs/Site/syntax.json', 'Docs/Site/documents', 'Docs/Site/syntax']


def key(source, tooling):
    digest = hashlib.sha256()
    for repository, paths in ((source, SOURCE_INPUTS), (tooling, TOOL_INPUTS)):
        digest.update(subprocess.check_output(['git', 'ls-tree', '-r', '-z', 'HEAD', '--', *paths], cwd=repository))
    return 'markdown-native-v1-xcode27.2-' + digest.hexdigest()


def graphs(source, out, build):
    spec = importlib.util.spec_from_file_location('docc', TOOLING / 'Scripts/Docs/docc.py')
    docc = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(docc)
    config = json.loads((TOOLING / 'Docs/Site/site.json').read_text(encoding='utf-8'))
    with tempfile.TemporaryDirectory() as everything:
        docc.symbol_graphs(str(source), everything, str(build))
        out.mkdir(parents=True)
        for module in (m['name'] for group in config['modules'] for m in group['items']):
            found = docc.graphs_of(module, everything)
            if not found:
                raise ValueError(f'no symbol graph for {module}')
            for path in found:
                shutil.copy2(path, out)
    (out.parent / 'checkout-uri').write_text(source.resolve().as_uri())


def prepare(source, bundle, expected, mode, sha):
    info = json.loads((bundle / 'inputs/inputs.json').read_text(encoding='utf-8'))
    if (bundle / 'key').read_text().strip() != expected or info['modified']:
        raise ValueError('the native inputs do not match the requested build')
    if mode == 'release' and info['commit'] != sha:
        raise ValueError('the native inputs are from another release commit')
    old, new = (bundle / 'checkout-uri').read_text() + '/', source.resolve().as_uri() + '/'
    for name in glob.glob(str(bundle / 'graphs/*.symbols.json')):
        path = Path(name)
        graph = json.loads(path.read_text(encoding='utf-8'))
        for symbol in graph['symbols']:
            location = symbol.get('location')
            if location and location['uri'].startswith(old):
                location['uri'] = new + location['uri'][len(old):]
        path.write_text(json.dumps(graph, ensure_ascii=False), encoding='utf-8')


def main(argv):
    if len(argv) == 2 and argv[0] == 'key':
        print(key(argv[1], TOOLING))
    elif len(argv) == 4 and argv[0] == 'graphs':
        graphs(*map(Path, argv[1:]))
    elif len(argv) == 6 and argv[0] == 'prepare':
        prepare(Path(argv[1]), Path(argv[2]), *argv[3:])
    else:
        sys.exit('usage: native.py key SOURCE | graphs SOURCE OUT BUILD | prepare SOURCE BUNDLE KEY MODE SHA')


if __name__ == '__main__':
    main(sys.argv[1:])
