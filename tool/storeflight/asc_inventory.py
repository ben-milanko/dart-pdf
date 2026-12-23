"""Read DartPDF inventory only. A completed read never authorizes release."""
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import time
from urllib.error import HTTPError
from urllib.request import HTTPRedirectHandler, Request, build_opener

APP = '6780083686'
ROOT = '/v1/apps/' + APP
PLATFORMS = ('IOS', 'MAC_OS')
LIMIT = '?limit=200'


def require(condition):
    if not condition:
        raise ValueError('incomplete inventory')


def target():
    text = Path('app/pubspec.yaml').read_text()
    version, = re.findall(r'^version: (\d+\.\d+\.\d+)\+([0-9]+)$', text, re.M | re.ASCII)
    return version


def token():
    import jwt
    now = int(time.time())
    return jwt.encode(
        {'iss': os.environ['ASC_API_ISSUER_ID'], 'iat': now, 'exp': now + 120,
         'aud': 'appstoreconnect-v1'},
        os.environ['ASC_API_KEY_P8'], algorithm='ES256',
        headers={'kid': os.environ['ASC_API_KEY_ID']},
    )


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        raise ValueError('redirect blocked')


def identifier(row):
    value = row['id']
    require(re.fullmatch('[A-Za-z0-9_-]{1,128}', value))
    return value


# Only local labels may reach failure output. Never format a URL, response,
# exception message, or a field taken from an Apple record.
RESOURCES = {
    'apps': 'app',
    'appInfos': 'app-info',
    'appStoreVersionExperiments': 'experiments',
    'reviewSubmissions': 'reviews',
    'appStoreVersions': 'versions',
    'builds': 'builds',
    'preReleaseVersions': 'build-train',
}
PHASES = frozenset(('target', 'auth', 'summary', 'inventory')) | {
    f'{resource}-{step}'
    for resource in (*RESOURCES.values(), 'selected-build')
    for step in ('request', 'shape')
}


class Diagnostic:
    phase = 'target'

    def failure(self, error):
        phase = self.phase if self.phase in PHASES else 'inventory'
        if phase.endswith('-request') and isinstance(error, HTTPError):
            code = error.code
            if type(code) is int and 400 <= code <= 599:
                return f'Apple inventory incomplete ({phase}, HTTP {code}). No release action taken.'
        return f'Apple inventory incomplete ({phase}). No release action taken.'


class Reader:
    """Only expand IDs obtained from this app's validated collections."""

    def __init__(self, number, diagnostic=None):
        self.diagnostic = diagnostic or Diagnostic()
        require(re.fullmatch('[0-9]+', number))
        self.allowed = {ROOT: ('apps', False)}
        self.builds = '/v1/builds?filter%5Bapp%5D=' + APP + '&filter%5Bversion%5D=' + number + '&limit=200'

    def read(self, path):
        require(path in self.allowed)
        kind, many = self.allowed.pop(path)
        label = 'selected-build' if kind == 'builds' and not many else RESOURCES[kind]
        self.diagnostic.phase = 'auth'
        bearer = token()
        self.diagnostic.phase = label + '-request'
        req = Request('https://api.appstoreconnect.apple.com' + path,
                      headers={'Authorization': 'Bearer ' + bearer}, method='GET')
        try:
            stream = build_opener(NoRedirect()).open(req, timeout=15)
        except HTTPError as error:
            # HTTPError owns a response stream even when open() raises.
            error.close()
            raise
        with stream as response:
            require(response.status == 200)
            raw = response.read(4_000_001)
            require(len(raw) <= 4_000_000)
            self.diagnostic.phase = label + '-shape'
            page = json.loads(raw)
        require('errors' not in page and isinstance(page['links'], dict))
        require(all(page['links'].get(key) is None for key in ('next', 'prev')))
        data = page['data']
        if many:
            total = page['meta']['paging']['total']
            require(isinstance(data, list) and type(total) is int and total == len(data) <= 200)
            require(len({identifier(r) for r in data}) == total)
        elif data is None and path.endswith('/build'):
            return None
        else:
            data = [data]
        for row in data:
            require(row['type'] == kind and identifier(row) and isinstance(row['attributes'], dict))
        if path == ROOT:
            require(identifier(data[0]) == APP and data[0]['attributes']['bundleId'] == 'dev.milanko.dartpdf')
            for relation, resource in [('appInfos', 'appInfos'), ('reviewSubmissions', 'reviewSubmissions'),
                                       ('appStoreVersions', 'appStoreVersions'),
                                       ('appStoreVersionExperimentsV2', 'appStoreVersionExperiments')]:
                self.allowed[ROOT + '/' + relation + LIMIT] = (resource, True)
            self.allowed[self.builds] = ('builds', True)
        elif path == self.builds:
            require(len(data) <= 2)
            for row in data:
                self.allowed['/v1/builds/' + identifier(row) + '/preReleaseVersion'] = ('preReleaseVersions', False)
        elif kind == 'appStoreVersions':
            for row in data:
                self.allowed['/v1/appStoreVersions/' + identifier(row) + '/build'] = ('builds', False)
        return data if many else data[0]

    def collection(self, relation):
        return self.read(ROOT + '/' + relation + LIMIT)


def fingerprint(rows):
    # Do not publish localized copy, asset URLs, app identifiers or individual records.
    values = sorted((identifier(r), r['attributes']) for r in rows)
    return hashlib.sha256(json.dumps(values, sort_keys=True).encode()).hexdigest()


def inventory(version, number, diagnostic=None):
    reader = Reader(number, diagnostic)
    reader.read(ROOT)
    infos = reader.collection('appInfos')
    require(infos)
    info_rows = {hashlib.sha256(identifier(r).encode()).hexdigest(): fingerprint([r])
                 for r in infos}
    tests = reader.collection('appStoreVersionExperimentsV2')
    reviews = reader.collection('reviewSubmissions')
    versions = reader.collection('appStoreVersions')
    reader.diagnostic.phase = 'experiments-shape'
    result = {'version': version, 'build': number, 'app_info_count': len(infos),
              'app_info_rows': info_rows, 'experiment_digest': fingerprint(tests),
              'open_experiments': sum(r['attributes']['state'] not in ('COMPLETED', 'STOPPED')
                                      for r in tests)}
    reader.diagnostic.phase = 'reviews-shape'
    result['open_reviews'] = sum(r['attributes']['state'] != 'COMPLETE' for r in reviews)
    builds = {}
    for row in reader.read(reader.builds):
        train = reader.read('/v1/builds/' + identifier(row) + '/preReleaseVersion')['attributes']
        platform = train['platform']
        require(platform in PLATFORMS and platform not in builds)
        require(train['version'] == version and row['attributes']['version'] == number)
        builds[platform] = row
    for platform in PLATFORMS:
        reader.diagnostic.phase = 'versions-shape'
        rows = [r for r in versions if r['attributes']['platform'] == platform]
        live, = [r for r in rows if r['attributes']['appVersionState'] == 'READY_FOR_DISTRIBUTION']
        previous = live['attributes']['versionString']
        require(re.fullmatch(r'[0-9]+(?:\.[0-9]+){0,2}', previous))
        matches = [r for r in rows if r['attributes']['versionString'] == version]
        require(len(matches) <= 1)
        other = sum(r['attributes']['appVersionState'] not in
                    ('READY_FOR_DISTRIBUTION', 'REPLACED_WITH_NEW_VERSION') and r not in matches
                    for r in rows)
        build = builds.get(platform)
        reader.diagnostic.phase = 'builds-shape'
        summary = {'live': previous, 'other_open_versions': other, 'target_exists': bool(matches),
                   'uploaded': bool(build), 'valid': bool(build and
                       build['attributes']['processingState'] == 'VALID' and build['attributes']['expired'] is False)}
        if matches:
            item = matches[0]
            linked = reader.read('/v1/appStoreVersions/' + identifier(item) + '/build')
            reader.diagnostic.phase = 'versions-shape'
            state = item['attributes']['appVersionState']
            require(re.fullmatch('[A-Z_]{1,64}', state))
            summary.update(state=state, draft=state == 'PREPARE_FOR_SUBMISSION',
                           automatic=item['attributes']['releaseType'] == 'AFTER_APPROVAL',
                           selected=linked is not None,
                           exact_build=bool(linked and build and identifier(linked) == identifier(build)))
        result[platform] = summary
    return result


def main():
    diagnostic = Diagnostic()
    try:
        report = inventory(*target(), diagnostic=diagnostic)
        diagnostic.phase = 'summary'
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as output:
            print('### Apple inventory (observation only)\n', file=output)
            print('    ' + json.dumps(report, sort_keys=True), file=output)
    except Exception as error:
        sys.exit(diagnostic.failure(error))


if __name__ == '__main__':
    main()
