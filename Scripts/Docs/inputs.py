#!/usr/bin/env python3
"""Runs every example of the documentation site against one source checkout.

    python3 Scripts/Docs/inputs.py --out DIR [--source DIR] [--scratch-path DIR]

DIR must not exist or be empty. Nothing on the site is made in any other way:

    inputs.json   the documented commit, the platform and the toolchain
    raw/          what Examples/SiteGallery wrote: documents, themes, syntax, session
    quickstart/   what the programs of Examples/QuickStart wrote and printed
    commands/     each command of Docs/Site/site.json with its output

On macOS the diagrams are drawn and the SwiftUI views photographed. On Linux both are
missing, which is enough to work on the pages. The example packages come from this
checkout and are built against --source with the dependency versions of its
Package.resolved.

Adapted from Scripts/Docs/inputs.py of Swift Diagram Engine (Apache-2.0).
"""
import argparse
import json
import os
import platform
import shlex
import shutil
import subprocess
import sys
import tempfile

TOOLING = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
BUILT_FROM = ['Package.swift', 'Sources', 'Examples', 'Docs/Site']


class InputError(Exception):
    pass


def read_json(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)


def run(command, cwd=None, status=0):
    result = subprocess.run(command, cwd=cwd, capture_output=True, text=True, encoding='utf-8')
    if result.returncode != status:
        raise InputError(f'{" ".join(command)}\nexit status {result.returncode}, expected {status}\n'
                         f'{result.stdout[-6000:]}{result.stderr[-6000:]}')
    return result


class Inputs:
    def __init__(self, source, out, scratch=None):
        self.source, self.out = os.path.abspath(source), os.path.abspath(out)
        if os.path.exists(self.out) and os.listdir(self.out):
            raise InputError(f'{self.out} is not empty')
        self.config = read_json(os.path.join(TOOLING, 'Docs/Site/site.json'))
        self.work = tempfile.mkdtemp(prefix='site-clients-', dir=os.environ.get('RUNNER_TEMP'))
        self.scratch = os.path.abspath(scratch or os.path.join(self.work, 'build'))

    def build(self, client):
        """Builds an example package outside the checkout and returns the folder of its programs."""
        package = os.path.join(self.work, os.path.basename(client))
        shutil.copytree(os.path.join(TOOLING, client), package, ignore=shutil.ignore_patterns('.build', 'Package.resolved'))
        manifest = os.path.join(package, 'Package.swift')
        with open(manifest, encoding='utf-8') as f:
            text = f.read()
        if text.count('path: "../.."') != 1:
            raise InputError(f'{client} must depend on the package by path: "../.."')
        write(manifest, text.replace('path: "../.."', f'path: {json.dumps(self.source)}'))
        shutil.copyfile(os.path.join(self.source, 'Package.resolved'), os.path.join(package, 'Package.resolved'))
        command = ['swift', 'build', '--package-path', package, '--scratch-path', self.scratch]
        run(command)
        return run([*command, '--show-bin-path']).stdout.strip()

    def gallery(self):
        print('== Gallery, themes, syntax and session', flush=True)
        programs = self.build('Examples/SiteGallery')
        print(run([os.path.join(programs, 'SiteGallery'), TOOLING, os.path.join(self.out, 'raw')]).stdout, end='', flush=True)

    def quickstart(self):
        print('== Quick start', flush=True)
        programs, folder = self.build(self.config['quickStart']), os.path.join(self.out, 'quickstart')
        os.makedirs(folder)
        for program in ('BuildDocument', 'LiveDocument', 'ThemedDocument'):
            write(os.path.join(folder, f'{program}.txt'), run([os.path.join(programs, program)], cwd=folder).stdout)

    def commands(self):
        print('== Commands', flush=True)
        build = ['swift', 'build', '--package-path', self.source, '--scratch-path', self.scratch, '--product', 'mdc']
        run(build)
        tool = os.path.join(run([*build, '--show-bin-path']).stdout.strip(), 'mdc')
        folder, results = os.path.join(self.out, 'commands'), []
        shutil.copytree(os.path.join(TOOLING, 'Docs/Site/documents'), folder, ignore=shutil.ignore_patterns('README.md'))
        for command in self.config['commands']:
            words = shlex.split(command['run'])
            if words[0] != 'mdc':
                raise InputError(f'{command["id"]}: not an mdc command')
            result = run([tool, *words[1:]], cwd=folder, status=command.get('status', 0))
            target = words[words.index('-o') + 1] if '-o' in words else None
            files = sorted(os.listdir(os.path.join(folder, target))) if target and os.path.isdir(os.path.join(folder, target)) else []
            if bool(files) != (target is not None and result.returncode == 0):
                raise InputError(f'{command["id"]} left {files or "nothing"} in {target}')
            results.append({'id': command['id'], 'run': command['run'], 'status': result.returncode, 'stdout': result.stdout,
                            'stderr': result.stderr, 'files': files})
            print(f'   {command["id"]}: exit status {result.returncode}', flush=True)
        write(os.path.join(folder, 'commands.json'), json.dumps(results, indent=2, ensure_ascii=False) + '\n')

    def info(self):
        changed = run(['git', '-C', self.source, 'status', '--porcelain', '--', *BUILT_FROM]).stdout.splitlines()
        if changed:
            print('changed in the source: ' + ', '.join(line[3:] for line in changed), flush=True)
        mac = platform.mac_ver()[0]
        write(os.path.join(self.out, 'inputs.json'), json.dumps({
            'commit': run(['git', '-C', self.source, 'rev-parse', 'HEAD']).stdout.strip(), 'modified': bool(changed),
            'platform': f'macOS {mac}' if mac else platform.system(),
            'swift': run(['swift', '--version']).stdout.splitlines()[0],
            'dependencies': {pin['identity']: pin['state'].get('version') or pin['state']['revision']
                             for pin in read_json(os.path.join(self.source, 'Package.resolved'))['pins']},
        }, indent=2) + '\n')

    def make(self):
        self.gallery()
        self.quickstart()
        self.commands()
        self.info()


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--out', required=True)
    parser.add_argument('--source', default=TOOLING)
    parser.add_argument('--scratch-path', help='a build directory to keep between runs')
    args = parser.parse_args(argv)
    try:
        Inputs(args.source, args.out, args.scratch_path).make()
    except InputError as error:
        print(f'error: {error}', file=sys.stderr)
        return 1
    print(f'site inputs in {args.out}')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
