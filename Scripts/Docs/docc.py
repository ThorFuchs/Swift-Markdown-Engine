#!/usr/bin/env python3
"""Builds one DocC archive per product for the documentation site.

    python3 Scripts/Docs/docc.py OUT [--source DIR] [--graphs DIR] [--hosting-base PATH] [--source-url URL]

OUT must not have a modules.txt yet; it gets <Module>.doccarchive and modules.txt.

--graphs       public symbol graphs from native.py, made on a Mac. Without them this script builds
               the package and documents what the machine it runs on can build: on Linux
               everything except the four SwiftUI modules.
--hosting-base the site's path prefix; an archive is then served from <prefix>/<Module>/.
--source-url   a GitHub blob URL of the documented commit; symbols then link to their declaration.

A warning in a catalog (Sources/<Module>/<Module>.docc) fails the build, for example a link to a
symbol that is gone. Warnings in source comments are counted and printed.
"""
import argparse
import concurrent.futures
import glob
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile

TOOLING = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))


class DocsError(Exception):
    pass


def symbol_graphs(source, out, scratch):
    """Builds the package and writes the public symbol graph of every module to OUT."""
    # `swift package dump-symbol-graph` also asks for the graphs of the tests and the command line.
    flags = [x for flag in ('-emit-symbol-graph', '-emit-symbol-graph-dir', out, '-symbol-graph-minimum-access-level', 'public',
                            '-emit-extension-block-symbols') for x in ('-Xswiftc', flag)]
    os.makedirs(out, exist_ok=True)
    result = subprocess.run(['swift', 'build', '--package-path', source, '--scratch-path', scratch, *flags],
                            capture_output=True, text=True)
    if result.returncode:
        raise DocsError(f'the package does not build:\n{(result.stdout + result.stderr)[-6000:]}')


def graphs_of(module, folder):
    return [path for path in [os.path.join(folder, f'{module}.symbols.json'),
                              *sorted(glob.glob(os.path.join(folder, f'{module}@*.symbols.json')))] if os.path.exists(path)]


def convert(module, args, graphs, work, out):
    catalog = os.path.join(args.source, 'Sources', module, f'{module}.docc')
    own, diagnostics = os.path.join(work, module), os.path.join(work, f'{module}.json')
    os.makedirs(own)
    for path in graphs_of(module, graphs):
        shutil.copy2(path, own)
    command = [*(['xcrun'] if platform.system() == 'Darwin' else []), 'docc', 'convert', catalog,
               '--fallback-display-name', module, '--fallback-bundle-identifier', f'swift-markdown-engine.{module}',
               '--additional-symbol-graph-dir', own, '--output-path', os.path.join(out, f'{module}.doccarchive'),
               '--diagnostics-file', diagnostics]
    if args.hosting_base:
        command += ['--transform-for-static-hosting', '--hosting-base-path', f'{args.hosting_base}/{module}']
    if args.source_url:
        command += ['--source-service', 'github', '--source-service-base-url', args.source_url, '--checkout-path', args.source]
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode:
        raise DocsError(f'{module}: {(result.stdout + result.stderr)[-3000:]}')
    with open(diagnostics, encoding='utf-8') as f:
        found = [d for d in json.load(f)['diagnostics'] if d['severity'] in ('error', 'warning')]
    problems = []
    for diagnostic in found:
        source = diagnostic.get('source') or ''
        if not source or '.docc/' in source:
            line = diagnostic.get('range', {}).get('start', {}).get('line', '')
            problems.append(f'{os.path.basename(source)}:{line}: {diagnostic["summary"]}')
    return problems, len(found) - len(problems)


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('out')
    parser.add_argument('--source', default=TOOLING)
    parser.add_argument('--graphs')
    parser.add_argument('--scratch-path')
    parser.add_argument('--hosting-base', default='')
    parser.add_argument('--source-url', default='')
    args = parser.parse_args(argv)
    args.source, out = os.path.realpath(args.source), os.path.abspath(args.out)
    if os.path.exists(os.path.join(out, 'modules.txt')):
        print(f'error: {out} already holds documentation; choose a new directory', file=sys.stderr)
        return 1
    os.makedirs(out, exist_ok=True)
    try:
        with tempfile.TemporaryDirectory(prefix='site-docc-') as work, open(os.path.join(TOOLING, 'Docs/Site/site.json'), encoding='utf-8') as f:
            config = json.load(f)
            graphs = args.graphs
            if not graphs:
                graphs = os.path.join(work, 'graphs')
                symbol_graphs(args.source, graphs, args.scratch_path or os.path.join(work, 'build'))
            modules, skipped = [], []
            for module in (m['name'] for group in config['modules'] for m in group['items']):
                has_catalog = os.path.isdir(os.path.join(args.source, 'Sources', module, f'{module}.docc'))
                (modules if has_catalog and graphs_of(module, graphs) else skipped).append(module)
            with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as pool:
                results = list(pool.map(lambda m: convert(m, args, graphs, work, out), modules))
    except DocsError as error:
        print(f'error: {error}', file=sys.stderr)
        return 1
    failed = False
    for module, (problems, elsewhere) in zip(modules, results):
        print(f'{module}: {f"{elsewhere} warnings in source comments" if elsewhere else "no warnings"}')
        for problem in problems:
            failed = True
            print(f'  error: {problem}', file=sys.stderr)
    if skipped:
        print(f'not in this build: {", ".join(skipped)}')
    if failed or not modules:
        print('error: a documentation catalog has problems', file=sys.stderr)
        return 1
    with open(os.path.join(out, 'modules.txt'), 'w', encoding='utf-8') as f:
        f.write('\n'.join(modules) + '\n')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
