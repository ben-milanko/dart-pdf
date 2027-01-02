"""Reconcile a single desktop release. Never overwrite uploaded bytes."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

FILES = {
    'linux': ('dartpdf-linux-x64.tar.gz', 'dartpdf-linux-x86_64.AppImage'),
    'macos': ('dartpdf-macos.dmg',),
    'windows': ('dartpdf-windows-installer.exe', 'dartpdf-windows-portable.exe',
                'dartpdf-windows-x64.zip'),
}
NAMES = sorted(name for names in FILES.values() for name in names)
SUMS = 'SHA256SUMS'


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def target(value):
    pair, = re.findall(r'^version: ([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)$',
                          Path('app/pubspec.yaml').read_text(), re.M)
    require(value == pair[0], 'Expected the exact version in app/pubspec.yaml')
    return pair


def linux_version(path, version):
    root = ET.parse(path).getroot()
    require(root.findtext('id') == 'dev.milanko.dartpdf' and
            root.find('releases/release').get('version') == version,
            'Wrong packaged Linux AppStream version')


def gh(*args, data=None):
    # Never forward provider error bodies or redirect destinations to logs.
    return subprocess.run(['gh', *args], input=data, capture_output=True,
                          check=True).stdout


def api(path, method='GET', **body):
    args = ['api', 'repos/' + os.environ['GITHUB_REPOSITORY'] + '/' + path, '-X', method]
    if body:
        args.extend(['--input', '-'])
    result = gh(*args, data=json.dumps(body).encode() if body else None)
    return json.loads(result) if result else None


def lookup(tag):
    # The release-by-tag endpoint only promises published releases.
    pages = gh('api', '--paginate', 'repos/' + os.environ['GITHUB_REPOSITORY'] +
               '/releases?per_page=100', '--jq', '.[] | select(.tag_name == "' + tag + '") | @json')
    matches = [json.loads(line) for line in pages.splitlines()]
    require(len(matches) <= 1, 'Ambiguous release')
    return matches[0] if matches else None


def checksum_text(hashes):
    return ''.join(f'{hashes[name]}  {name}\n' for name in NAMES).encode()


def digest(path):
    require(path.is_file() and path.stat().st_size > 0, 'Missing or empty desktop package')
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def manifest(hashes):
    require(sorted(hashes) == NAMES and
            all(re.fullmatch('[a-f0-9]{64}', h) for h in hashes.values()),
            'Invalid desktop manifest')
    return json.dumps(hashes, sort_keys=True)


class Release:
    def __init__(self, version, sha, notes):
        self.tag = 'app-v' + version
        self.sha = sha
        self.title = 'DartPDF ' + version
        self.notes = notes
        require(notes.startswith(self.title + '\n'), 'Missing versioned release notes')

    def body(self, hashes):
        # Persist the verified build hashes *before* uploading. Rebuilding
        # archives can change bytes, even from the very same source commit.
        return self.notes + '\n\n<!-- desktop ' + manifest(hashes) + ' -->'

    def inspect(self, release):
        if not release:
            return {}
        require(release['tag_name'] == self.tag and release['target_commitish'] == self.sha
                and not release['prerelease'] and release['name'] == self.title,
                'Release belongs to another build')
        body = release['body'].replace('\r\n', '\n')
        hashes = json.loads(body.split('<!-- desktop ')[-1].removesuffix(' -->'))
        require(body == self.body(hashes), 'Unrecognized release notes or manifest')
        expected = hashes | {SUMS: hashlib.sha256(checksum_text(hashes)).hexdigest()}
        found = {}
        seen = set()
        for asset in release['assets']:
            name = asset['name']
            require(name in expected and name not in seen, 'Unexpected or duplicate release asset')
            seen.add(name)
            if release['draft'] and asset['state'] == 'starter' and asset['size'] == 0:
                continue  # GitHub can leave an empty placeholder after an upload returns 502.
            require(asset['state'] == 'uploaded' and asset['size'] > 0
                    and asset['digest'] == 'sha256:' + expected[name],
                    'Unexpected, incomplete or conflicting release asset')
            found[name] = expected[name]
        if SUMS in found or not release['draft']:
            require(found == expected, 'Incomplete release with final checksums')
        return found

    def verify_tag(self):
        ref = api('git/ref/tags/' + self.tag)
        require(ref['object']['type'] == 'commit' and ref['object']['sha'] == self.sha,
                'Tag does not identify this workflow commit')

    def reconcile(self, level, folder):
        require(level in ('draft', 'publish'), 'Invalid write level')
        self.verify_tag()
        release = lookup(self.tag)
        found = self.inspect(release)
        hashes = {name: found[name] if name in found else digest(folder / name)
                  for name in NAMES}
        body = self.body(hashes)
        if release is None:
            release = api('releases', 'POST', tag_name=self.tag, target_commitish=self.sha,
                          draft=True, name=self.title, body=body)
        endpoint = 'releases/' + str(release['id'])
        if not release['draft']:
            require(level == 'publish', 'Already published')
            return
        if release['body'].replace('\r\n', '\n') != body:
            # Only hashes for still absent files may change.
            release = api(endpoint, 'PATCH', body=body)
        require(self.inspect(release) == found, 'Draft changed during reconciliation')
        for asset in release['assets']:
            if asset['state'] == 'starter':
                # Only discard a failed, still-empty upload on this draft.
                path = 'releases/assets/' + str(asset['id'])
                current = api(path)
                require(current['state'] == 'starter' and current['size'] == 0
                        and current['name'] == asset['name'], 'Upload changed during retry')
                api(path, 'DELETE')
        (folder / SUMS).write_bytes(checksum_text(hashes))
        for name in [*NAMES, SUMS]:
            if name not in found:
                gh('release', 'upload', self.tag, str(folder / name),
                   '--repo', os.environ['GITHUB_REPOSITORY'])
        self.verify_tag()
        saved = api(endpoint)
        require(saved['draft'] and self.inspect(saved) == hashes | {
            SUMS: hashlib.sha256(checksum_text(hashes)).hexdigest()},
            'Draft did not verify')
        if level == 'publish':
            public = api(endpoint, 'PATCH', draft=False)
            require(not public['draft'] and self.inspect(public) == self.inspect(saved),
                    'Publication did not verify')


def dispatch_flatpak(version):
    workflow = 'actions/workflows/publish-flatpak.yml'
    runs = api(workflow + '/runs?event=workflow_dispatch&branch=main&per_page=100')
    for run in runs['workflow_runs']:
        if (run['display_title'] == 'Flatpak ' + version and
                (run['status'] != 'completed' or run['conclusion'] == 'success')):
            print('Flatpak already started or complete')
            return
    api(workflow + '/dispatches', 'POST', ref='main', inputs={'version': version})


def main(command):
    version, number = target(os.environ['VERSION'])
    if command == 'linux':
        require(len(sys.argv) == 4, 'Expected both packaged metadata files')
        for path in sys.argv[2:]:
            linux_version(path, version)
        return
    if command == 'flatpak':
        dispatch_flatpak(version)
        return
    level = os.environ['LEVEL']
    require(level in ('check', 'draft', 'publish'), 'Invalid level')
    notes = Path(f'app/release-notes/{version}-stores.txt').read_text().strip()
    release = Release(version, os.environ['GITHUB_SHA'], notes)
    if command == 'plan':
        found = {}
        if level != 'check':
            previous = lookup(release.tag)
            found = release.inspect(previous)
            if previous:
                release.verify_tag()
        with open(os.environ['GITHUB_OUTPUT'], 'a') as out:
            print('version=' + version, file=out)
            print('build_number=' + number, file=out)
            for platform, names in FILES.items():
                print(platform + '=' + str(not set(names).issubset(found)).lower(), file=out)
    elif command == 'release':
        release.reconcile(level, Path('artifacts'))
    else:
        raise ValueError('Unknown command')


if __name__ == '__main__':
    try:
        main(sys.argv[1])
    except subprocess.CalledProcessError as error:
        sys.exit(f'GitHub operation failed (exit {error.returncode}). Check the tag and run again.')
