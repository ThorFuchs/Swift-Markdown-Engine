#!/usr/bin/env python3
"""Decides what the documentation workflow builds, and whether it may publish.

    python3 Scripts/Docs/resolve-release.py            in GitHub Actions: decide
    python3 Scripts/Docs/resolve-release.py --recheck TAG SHA
                                                       before deploying: is TAG at SHA
                                                       still the documented release?

Only one release is ever published, the documented release:

  pull_request       preview of the pull request's head commit; never published.
  release            only if the published release is the documented release.
                     Any other tag or a draft builds nothing.
  workflow_dispatch  only from the default branch: rebuilds the documented release
                     (for the first setup, or to restore the live site).
                     Any other ref fails.

The documented release is the highest stable version from 1.0.0 on. Older ones lack
what the examples use. Until 1.0.0 is out it is the newest release candidate
(1.0.0-rc.5), and the pages say so. Drafts never count. The commit is the one the tag
points to now (annotated tags are followed).

Outputs (GITHUB_OUTPUT): build, deploy, mode, ref, sha, tag, release_url,
release_date and reason. Uses GITHUB_TOKEN, GITHUB_REPOSITORY,
GITHUB_API_URL, GITHUB_EVENT_NAME, GITHUB_EVENT_PATH and GITHUB_REF.

Adapted from Scripts/Docs/resolve-release.py of Swift Diagram Engine and Swift Math Engine (Apache-2.0).
"""
import json
import os
import re
import sys
import urllib.parse
import urllib.request

STABLE = re.compile(r'^v?(\d+)\.(\d+)\.(\d+)$')
CANDIDATE = re.compile(r'^v?(\d+)\.(\d+)\.(\d+)-rc\.(\d+)$')
# The first version that the examples of the site can be built with.
FIRST = (1, 0, 0)


class Rejected(Exception):
    """The event must not publish; `fatal` says whether the run should fail."""

    def __init__(self, reason, fatal=False):
        super().__init__(reason)
        self.fatal = fatal


def version_in(pattern, tag):
    found = pattern.match(tag or '')
    return tuple(int(x) for x in found.groups()) if found else None


def documented_release(releases):
    """The highest stable release from FIRST on, or else the newest candidate from there on."""
    for pattern, prerelease in ((STABLE, False), (CANDIDATE, True)):
        found = [(version, r) for r in releases if not r.get('draft') and bool(r.get('prerelease')) == prerelease
                 for version in [version_in(pattern, r.get('tag_name'))] if version and version[:3] >= FIRST]
        if found:
            return max(found, key=lambda pair: pair[0])[1]
    return None


def release_plan(release, sha):
    return {
        'build': True, 'deploy': True, 'mode': 'release', 'ref': release['tag_name'], 'sha': sha,
        'tag': release['tag_name'], 'release_url': release['html_url'],
        'release_date': release.get('published_at') or '',
    }


def decide(event_name, event, ref, default_branch, releases, tag_sha):
    """What to build for an event. `tag_sha(tag)` gives a tag's commit."""
    if event_name == 'pull_request':
        head = event['pull_request']['head']
        return {'build': True, 'deploy': False, 'mode': 'preview', 'ref': head['sha'], 'sha': head['sha'],
                'tag': '', 'release_url': '', 'release_date': '',
                'reason': f'preview of pull request #{event["pull_request"]["number"]}, not published'}
    if event_name == 'release':
        release = event.get('release') or {}
        tag = release.get('tag_name', '')
        if event.get('action') != 'published':
            raise Rejected(f'release {tag} was {event.get("action")}, not published')
        if release.get('draft'):
            raise Rejected(f'release {tag} is a draft')
        current = documented_release(releases)
        if not current or current['tag_name'] != tag:
            newest = current['tag_name'] if current else 'none'
            raise Rejected(f'release {tag} is not the documented release ({newest})')
        plan = release_plan(current, tag_sha(tag))
        plan['reason'] = f'published release {tag}'
        return plan
    if event_name == 'workflow_dispatch':
        if ref != f'refs/heads/{default_branch}':
            raise Rejected(f'a manual rebuild runs only from {default_branch}, not {ref}', fatal=True)
        current = documented_release(releases)
        if not current:
            raise Rejected('there is no release to publish', fatal=True)
        plan = release_plan(current, tag_sha(current['tag_name']))
        plan['reason'] = f'manual rebuild of the documented release {current["tag_name"]}'
        return plan
    raise Rejected(f'event {event_name} does not build the site', fatal=True)


def recheck(tag, sha, releases, tag_sha):
    current = documented_release(releases)
    if not current or current['tag_name'] != tag:
        raise Rejected(f'{tag} is no longer the documented release '
                       f'({current["tag_name"] if current else "none"}); not publishing a stale build', fatal=True)
    now = tag_sha(tag)
    if now != sha:
        raise Rejected(f'tag {tag} moved from {sha} to {now} during the build; not publishing', fatal=True)


# -- GitHub API -----------------------------------------------------------------

def api(path):
    base = os.environ.get('GITHUB_API_URL', 'https://api.github.com')
    request = urllib.request.Request(f'{base}/repos/{os.environ["GITHUB_REPOSITORY"]}/{path}', headers={
        'Accept': 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28',
        **({'Authorization': f'Bearer {os.environ["GITHUB_TOKEN"]}'} if os.environ.get('GITHUB_TOKEN') else {}),
    })
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def all_releases():
    releases, page = [], 1
    while True:
        batch = api(f'releases?per_page=100&page={page}')
        releases += batch
        if len(batch) < 100:
            return releases
        page += 1


def tag_commit(tag):
    return api(f'commits/{urllib.parse.quote(tag, safe="")}')['sha']


def output(values):
    lines = [f'{key}={str(value).lower() if isinstance(value, bool) else value}' for key, value in values.items()]
    print('\n'.join(lines))
    if os.environ.get('GITHUB_OUTPUT'):
        with open(os.environ['GITHUB_OUTPUT'], 'a') as f:
            f.write('\n'.join(lines) + '\n')


def summary(text):
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as f:
            f.write(text + '\n')


def main(argv):
    if argv[:1] == ['--recheck'] and len(argv) == 3:
        try:
            recheck(argv[1], argv[2], all_releases(), tag_commit)
        except Rejected as rejected:
            print(f'::error::{rejected}')
            return 1
        print(f'{argv[1]} at {argv[2]} is still the documented release')
        return 0
    event_name = os.environ['GITHUB_EVENT_NAME']
    event = json.load(open(os.environ['GITHUB_EVENT_PATH']))
    default_branch = (event.get('repository') or {}).get('default_branch', 'main')
    try:
        releases = [] if event_name == 'pull_request' else all_releases()
        plan = decide(event_name, event, os.environ.get('GITHUB_REF', ''), default_branch, releases, tag_commit)
    except Rejected as rejected:
        print(f'::{"error" if rejected.fatal else "notice"}::{rejected}')
        summary(f'**Documentation site:** nothing built. {rejected}.')
        output({'build': False, 'deploy': False, 'reason': str(rejected)})
        return 1 if rejected.fatal else 0
    summary(f'**Documentation site:** {plan["reason"]}, commit `{plan["sha"]}`.')
    output(plan)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
