#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Adapted from Swift-JSON's notarize_cli.py; Copyright 2026 Thor Fuchs.
"""Sign a packaged macOS `mdc` with a Developer ID and have Apple notarize it.

Run it on a Mac with Xcode. It needs a "Developer ID Application" certificate in the
keychain and a stored notary login; neither leaves the Mac:

    xcrun notarytool store-credentials swift-markdown-notary

It writes an archive of the same name, with the signed program, to --output. Apple keeps
the ticket online: a ticket cannot be attached ("stapled") to a program that is not an app.
"""
import argparse, hashlib, json, pathlib, re, subprocess, tarfile, tempfile

from package_cli import IDENTIFIER, archive

CERTIFICATE = 'Developer ID Application'


def signature(program):
    """The team that signed the program; refuses what the notary service would refuse."""
    subprocess.run(['codesign', '--verify', '--strict', str(program)], check=True)
    details = subprocess.run(['codesign', '--display', '--verbose=4', str(program)], check=True,
                             capture_output=True, text=True).stderr
    team = re.search(r'^TeamIdentifier=([A-Z0-9]{10})$', details, re.MULTILINE)
    if not team or f'Authority={CERTIFICATE}: ' not in details:
        raise SystemExit(f'The program is not signed with a "{CERTIFICATE}" certificate')
    if not re.search(r'^Timestamp=', details, re.MULTILINE) or not re.search(r'flags=\S*\bruntime\b', details):
        raise SystemExit('The signature lacks a secure timestamp or the hardened runtime')
    return team[1]


def notarize(program, profile, scratch):
    """Wait for Apple's answer; print the log of a refusal."""
    upload = scratch / 'upload.zip'
    subprocess.run(['ditto', '-c', '-k', '--keepParent', str(program), str(upload)], check=True)
    login = ['--keychain-profile', profile]
    result = subprocess.run(['xcrun', 'notarytool', 'submit', str(upload), *login, '--wait', '--output-format', 'json'],
                            stdout=subprocess.PIPE, text=True)
    try:
        answer = json.loads(result.stdout)
    except ValueError:
        answer = {}
    if result.returncode or answer.get('status') != 'Accepted':
        if 'id' in answer:
            subprocess.run(['xcrun', 'notarytool', 'log', answer['id'], *login])
        raise SystemExit(f'Apple did not notarize the program: {answer.get("status", "no answer")}')
    return answer['id']


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('archive', type=pathlib.Path)
    parser.add_argument('--output', type=pathlib.Path, required=True)
    parser.add_argument('--identity', default=CERTIFICATE, help='certificate name or SHA-1, if there are several')
    parser.add_argument('--keychain-profile', default='swift-markdown-notary')
    arguments = parser.parse_args()
    if not re.fullmatch(r'swift-markdown-.+-macos-[a-z0-9_]+\.tar\.gz', arguments.archive.name):
        raise SystemExit('Only macOS archives are notarized')
    destination = arguments.output / arguments.archive.name
    if destination.exists():
        raise SystemExit(f'{destination} exists')
    arguments.output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='swift-markdown-notarize-') as temporary:
        scratch = pathlib.Path(temporary)
        with tarfile.open(arguments.archive) as tar:
            # Python 3.9 of the Xcode tools has no filter yet.
            tar.extractall(scratch, **({'filter': 'data'} if hasattr(tarfile, 'data_filter') else {}))
        directory = scratch / arguments.archive.name.removesuffix('.tar.gz')
        program = directory / 'bin/mdc'
        subprocess.run(['codesign', '--force', '--sign', arguments.identity, '--identifier', IDENTIFIER,
                        '--options', 'runtime', '--timestamp', str(program)], check=True)
        team = signature(program)
        submission = notarize(program, arguments.keychain_profile, scratch)
        archive(directory, destination)
    digest = hashlib.sha256(destination.read_bytes()).hexdigest()
    (arguments.output / (destination.name + '.sha256')).write_text(digest + '  ' + destination.name + '\n')
    print(json.dumps({'archive': destination.name, 'sha256': digest, 'team': team, 'submission': submission}, indent=2))


if __name__ == '__main__':
    main()
