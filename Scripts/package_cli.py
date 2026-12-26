#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Adapted from Swift-JSON's package_cli.py; Copyright 2026 Thor Fuchs.
"""Build `mdc` for this machine and pack it for people without Swift.

The archive holds the program, the resource bundles it reads beside itself and the licenses
of the packages it is built from.

On Linux the program is linked completely statically and runs on any distribution. This
needs the static Linux SDK of the same Swift release (`swift sdk install`). No diagram engine
runs on Linux, so it is built without the trait `Diagrams`, whose graph needs system libraries.
"""
import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
# The program's name in its macOS code signature.
IDENTIFIER = 'io.github.thorfuchs.swift-markdown'
LICENSE_FILE = re.compile(r'(?i)[^/]*(licen[cs]e|notice|copying|copyright|third[-_ ]?party|ofl)[^/]*(\.(txt|md|rst|html))?')
LICENSE_DIRECTORIES = {'licenses', 'notices'}
# Parts of a package that are not in the program.
UNUSED_DIRECTORIES = {'tests', 'scripts', 'tools', 'docs', 'documentation', 'examples', '.github', '.git'}


def target():
    system = {'Darwin': 'macos', 'Linux': 'linux'}[platform.system()]
    return system, {'aarch64': 'arm64'}.get(platform.machine(), platform.machine())


def package_options(system, scratch):
    """The options that select what is built; dependency queries need the same ones."""
    return ['--scratch-path', str(scratch), '--force-resolved-versions',
            *(['--traits', 'Math,Highlighting,PDF'] if system == 'linux' else [])]


def build(system, scratch):
    command = ['swift', 'build', '-c', 'release', '--product', 'mdc', *package_options(system, scratch),
               # Assertions in C code name their file. Keep the path of this checkout out of the program.
               '-Xcc', f'-ffile-prefix-map={scratch}=.']
    if system == 'linux':
        command += ['--swift-sdk', f'{platform.machine()}-swift-linux-musl']
    subprocess.run(command, cwd=ROOT, check=True)
    return Path(subprocess.check_output([*command, '--show-bin-path'], cwd=ROOT, text=True).strip())


def release_version(program):
    return json.loads(subprocess.check_output([str(program), '--version', '--json'], text=True))['version']


def packages(system, scratch):
    """The checkouts of every package in the program's graph."""
    text = subprocess.check_output(['swift', 'package', *package_options(system, scratch), 'show-dependencies',
                                    '--format', 'json'], cwd=ROOT, text=True)
    found = {}

    def visit(package):
        for dependency in package['dependencies']:
            found[dependency['identity']] = Path(dependency['path'])
            visit(dependency)
    visit(json.loads(text))
    return [found[identity] for identity in sorted(found)]


def copy_licenses(package, destination):
    """Copy every license and notice, at its path in the package, as notices refer to these paths."""
    count = 0
    for path in sorted(package.rglob('*')):
        relative = path.relative_to(package)
        parents = {part.lower() for part in relative.parts[:-1]}
        if not path.is_file() or path.is_symlink() or parents & UNUSED_DIRECTORIES:
            continue
        if parents & LICENSE_DIRECTORIES or LICENSE_FILE.fullmatch(path.name):
            (destination / relative).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, destination / relative)
            count += 1
    if not count:
        raise SystemExit(f'{package.name} has no license file')


def stage(system, products, scratch, directory):
    """Lay out the archive and return facts about the program."""
    program = directory / 'bin/mdc'
    program.parent.mkdir(parents=True)
    shutil.copy2(products / 'mdc', program)
    # The program finds its resource bundles beside itself.
    bundles = sorted(products.glob('*.bundle'))
    for bundle in bundles:
        shutil.copytree(bundle, program.parent / bundle.name)
    subprocess.run(['strip', *(['-x'] if system == 'macos' else []), str(program)], check=True)
    facts = {'programBytes': program.stat().st_size, 'bundles': [bundle.name for bundle in bundles]}
    if system == 'macos':
        # strip invalidates the linker's ad hoc signature, without which arm64 refuses to run it.
        # The hardened runtime is what notarization requires, so the install test covers it.
        subprocess.run(['codesign', '--force', '--sign', '-', '--identifier', IDENTIFIER,
                        '--options', 'runtime', str(program)], check=True)
        facts['signature'] = 'ad hoc; Scripts/notarize_cli.py signs it for a release'
        libraries = subprocess.check_output(['otool', '-L', str(program)], text=True).splitlines()[1:]
        foreign = [line.strip() for line in libraries if not line.startswith(('\t/usr/lib/', '\t/System/Library/'))]
        if foreign:
            raise SystemExit('The program needs libraries that macOS does not have: ' + ', '.join(foreign))
    elif 'INTERP' in subprocess.check_output(['readelf', '--program-headers', str(program)], text=True):
        raise SystemExit('The program is not linked statically')
    if f'{ROOT}/'.encode() in program.read_bytes():
        raise SystemExit('The program contains the path of this checkout')
    for name in ['LICENSE', 'NOTICE']:
        shutil.copyfile(ROOT / name, directory / name)
    licenses = directory / 'Licenses'
    if system == 'linux':  # The Swift runtime, Foundation and the C library are linked in.
        shutil.copytree(ROOT / 'ThirdPartyLicenses/StaticLinux', licenses / 'StaticLinux')
    for package in packages(system, scratch):
        copy_licenses(package, licenses / package.name)
    return facts


def archive(directory, destination):
    """The same files always give the same bytes: sorted, without times or owners."""
    program = directory / 'bin/mdc'
    with destination.open('wb') as stream, \
            gzip.GzipFile(fileobj=stream, mode='wb', filename='', mtime=0, compresslevel=9) as zipped, \
            tarfile.open(fileobj=zipped, mode='w', format=tarfile.GNU_FORMAT) as tar:
        for path in sorted(directory.rglob('*')):
            if path.is_symlink():
                raise SystemExit('Unexpected link ' + str(path))
            if not path.is_file():
                continue
            data = path.read_bytes()
            entry = tarfile.TarInfo(directory.name + '/' + path.relative_to(directory).as_posix())
            entry.size, entry.mode = len(data), 0o755 if path == program else 0o644
            tar.addfile(entry, io.BytesIO(data))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--output', type=Path, default=ROOT / '.build/cli-programs')
    parser.add_argument('--scratch-path', type=Path, default=ROOT / '.build/cli-program-build')
    arguments = parser.parse_args()
    system, architecture = target()
    scratch = arguments.scratch_path.resolve()
    arguments.output.mkdir(parents=True, exist_ok=True)
    products = build(system, scratch)
    with tempfile.TemporaryDirectory(prefix='swift-markdown-package-') as temporary:
        name = f"swift-markdown-{release_version(products / 'mdc')}-{system}-{architecture}"
        directory = Path(temporary) / name
        facts = stage(system, products, scratch, directory)
        destination = arguments.output / (name + '.tar.gz')
        archive(directory, destination)
    digest = hashlib.sha256(destination.read_bytes()).hexdigest()
    (arguments.output / (name + '.tar.gz.sha256')).write_text(digest + '  ' + destination.name + '\n')
    print(json.dumps({'archive': destination.name, 'sha256': digest, 'bytes': destination.stat().st_size, **facts}, indent=2))


if __name__ == '__main__':
    main()
