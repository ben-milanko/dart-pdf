"""Submit only an existing App Store version with its already selected build."""
import hashlib
import json
import os
from pathlib import Path
import re
import sys
from urllib.error import HTTPError
from urllib.parse import quote
from urllib.request import Request, build_opener

if __name__ == '__main__' and sys.flags.isolated:
    sys.path.append(str(Path(__file__).resolve().parent))
import asc_inventory as asc

PLATFORMS = {'ios': 'IOS', 'macos': 'MAC_OS'}
EDITABLE = ('PREPARE_FOR_SUBMISSION', 'READY_FOR_REVIEW')
VERSION_FIELDS = ('description', 'keywords', 'marketingUrl', 'promotionalText', 'supportUrl', 'whatsNew')
INFO_FIELDS = ('name', 'subtitle', 'privacyPolicyUrl', 'privacyChoicesUrl', 'privacyPolicyText')


class Blocked(Exception):
    """Only fixed diagnostics, validated enum values and locales are public."""


def require(ok, message='Incomplete or ambiguous Apple response.'):
    if not ok:
        raise Blocked(message)


def label(value):
    require(re.fullmatch('[A-Z_]{1,64}', value))
    return value


def exchange(path, method='GET', data=None):
    request = Request('https://api.appstoreconnect.apple.com' + quote(path, safe='/?&=,'),
                      data=json.dumps({'data': data}).encode() if data else None,
                      headers={'Authorization': 'Bearer ' + asc.token(),
                               'Content-Type': 'application/json'}, method=method)
    try:
        with build_opener(asc.NoRedirect()).open(request, timeout=30) as response:
            raw = response.read(4_000_001)
            require(len(raw) <= 4_000_000)
            page = json.loads(raw)
    except HTTPError as error:
        # Provider text can contain URLs, identifiers or private listing content.
        with error:
            raw = error.read(65536).lower()
        reasons = [reason for key, reason in (
            (b'agreement', 'agreement'), (b'contract', 'contract'),
            (b'question', 'questionnaire'), (b'age rating', 'age rating'),
            (b'encryption', 'export compliance'), (b'privacy', 'privacy'),
            (b'whatsnew', "What’s New"), (b'screenshot', 'screenshots'),
        ) if key in raw]
        raise Blocked(f'Apple rejected {method} (HTTP {error.code}). ' +
                      ', '.join(reasons) + ' Run check again before retrying.') from None
    require('errors' not in page and not page['links'].get('next') and not page['links'].get('prev'))
    return page


def resource(row, kind):
    require(row['type'] == kind and asc.identifier(row) and isinstance(row['attributes'], dict))
    return row


def one(path, kind, optional=False):
    row = exchange(path)['data']
    return None if optional and row is None else resource(row, kind)


def many(path, kind, query=''):
    page = exchange(path + asc.LIMIT + query)
    rows = page['data']
    require(isinstance(rows, list) and page['meta']['paging']['total'] == len(rows) <= 200
            and len({asc.identifier(r) for r in rows}) == len(rows), 'Partial Apple collection.')
    return [resource(row, kind) for row in rows]


def single(rows, message):
    require(len(rows) == 1, message)
    return rows[0]


def localized(parent, kind):
    result = {}
    version = kind == 'appStoreVersions'
    relation = 'appStoreVersionLocalizations' if version else 'appInfoLocalizations'
    path = f'/v1/{kind}/{asc.identifier(parent)}/{relation}'
    query = ('&include=appScreenshotSets,appPreviewSets'
             '&limit[appScreenshotSets]=50&limit[appPreviewSets]=50') if version else ''
    for row in many(path, relation, query):
        attrs = row['attributes']
        locale = attrs['locale']
        require(re.fullmatch('[a-z]{2,3}(?:-[A-Za-z0-9]{2,8}){0,2}', locale)
                and locale not in result)
        values = {k: attrs.get(k) for k in (VERSION_FIELDS if version else INFO_FIELDS)}
        require(all(v is None or isinstance(v, str) for v in values.values()))
        if version:
            for sets, children in [('appScreenshotSets', 'appScreenshots'), ('appPreviewSets', 'appPreviews')]:
                links = row['relationships'][sets]
                require(links['meta']['paging']['total'] == len(links['data']))
                media = {}
                for link in links['data']:
                    require(link['type'] == sets)
                    key = asc.identifier(link)
                    items = many(f'/v1/{sets}/{key}/{children}', children,
                                 f'&fields[{children}]=sourceFileChecksum,assetDeliveryState')
                    media[key] = [(r['id'], r['attributes']['sourceFileChecksum'],
                                   r['attributes']['assetDeliveryState']['state']) for r in items]
                values[sets] = media
        result[locale] = values
    require(result, 'Missing listing localizations.')
    return result


def changes(live, draft, report):
    for locale in sorted(live.keys() | draft.keys()):
        a, b = live.get(locale, {}), draft.get(locale, {})
        if not a or not b:
            report(locale + (' added' if b else ' removed'))
        else:
            # Apple may copy identical media to new resource IDs on a new version.
            def content(value):
                if isinstance(value, dict):
                    return sorted(tuple((checksum, state) for _, checksum, state in items)
                                  for items in value.values())
                return value
            fields = sorted(k for k in a if content(a[k]) != content(b[k]))
            if fields:
                report(locale + ' changed ' + ', '.join(fields))


def review(platform, version_id):
    opened = [r for r in many(asc.ROOT + '/reviewSubmissions', 'reviewSubmissions',
                              '&filter[platform]=' + platform)
              if r['attributes']['state'] != 'COMPLETE']
    if not opened:
        return None, None
    row = single(opened, 'Multiple open reviews.')
    require(row['attributes']['platform'] == platform)
    state = label(row['attributes']['state'])
    require(state == 'READY_FOR_REVIEW', 'Existing review blocks submission (' + state + ').')
    rid = asc.identifier(row)
    items = many(f'/v1/reviewSubmissions/{rid}/items', 'reviewSubmissionItems',
                 '&include=appStoreVersion')
    if not items:
        return rid, None
    item = single(items, 'Review contains other items.')
    require(item['attributes']['state'] == 'READY_FOR_REVIEW' and
            item['relationships'].get('appStoreVersion', {}).get('data') ==
            {'type': 'appStoreVersions', 'id': version_id}, 'Unrelated or unready review item.')
    return rid, asc.identifier(item)


def snapshot(platform, version, number, report):
    app = one(asc.ROOT, 'apps')
    require(app['id'] == asc.APP and app['attributes']['bundleId'] == 'dev.milanko.dartpdf')
    blockers = []

    def check(ok, why):
        if not ok:
            report('Blocked — ' + why)
            blockers.append(why)

    versions = many(asc.ROOT + '/appStoreVersions', 'appStoreVersions', '&filter[platform]=' + platform)
    require(all(r['attributes']['platform'] == platform for r in versions))
    draft = single([r for r in versions if r['attributes']['versionString'] == version],
                   'Expected exactly one target version.')
    attrs = draft['attributes']
    vid = asc.identifier(draft)
    state = label(attrs['appVersionState'])
    report(f'{platform} {version} ({state}), expected build {number}')
    check(state in EDITABLE, 'Version is not editable.')
    check(attrs.get('appStoreState') != 'PENDING_CONTRACT', 'Pending contract.')
    check(attrs['releaseType'] == 'AFTER_APPROVAL', 'Expected automatic release after approval.')
    check(bool(app['attributes'].get('contentRightsDeclaration')), 'Content rights unanswered.')
    build = one(f'/v1/appStoreVersions/{vid}/build', 'builds', optional=True)
    check(build is not None, 'No build selected.')
    if build:
        bid = asc.identifier(build)
        ba = build['attributes']
        actual = ba['version']
        require(re.fullmatch('[0-9.]{1,32}', actual))
        processing = label(ba['processingState'])
        report(f'Selected build {actual}, processing {processing}')
        train = one(f'/v1/builds/{bid}/preReleaseVersion', 'preReleaseVersions')['attributes']
        check(actual == number and train['platform'] == platform and train['version'] == version,
              'Wrong build, platform or version.')
        check(processing == 'VALID' and ba['expired'] is False, 'Build invalid, expired or processing.')
        encryption = ba.get('usesNonExemptEncryption')
        check(type(encryption) is bool, 'Unanswered export compliance question.')
        if encryption is True:
            declaration = one(f'/v1/builds/{bid}/appEncryptionDeclaration',
                              'appEncryptionDeclarations', optional=True)
            check(declaration and declaration['attributes']['appEncryptionDeclarationState'] == 'APPROVED',
                  'Encryption declaration missing or not approved.')

    live = single([r for r in versions if r['attributes']['appVersionState'] == 'READY_FOR_DISTRIBUTION'],
                  'Expected one live version.')
    before = localized(live, 'appStoreVersions')
    after = localized(draft, 'appStoreVersions')
    report('Version listing differences from live')
    changes(before, after, report)
    for locale, values in sorted(after.items()):
        check((values['whatsNew'] or '').strip(), locale + ' missing What’s New.')
        for media in (values['appScreenshotSets'], values['appPreviewSets']):
            check(all(state == 'COMPLETE' and checksum for items in media.values()
                      for _, checksum, state in items), locale + ' media incomplete.')

    infos = many(asc.ROOT + '/appInfos', 'appInfos')
    check(all(r['attributes'].get('appStoreState') != 'PENDING_CONTRACT' for r in infos),
          'Pending app agreement.')
    current = single([r for r in infos if r['attributes']['state'] == 'READY_FOR_DISTRIBUTION'],
                     'Expected one live app information record.')
    editable = [r for r in infos if r['attributes']['state'] in EDITABLE]
    info = single(editable, 'Ambiguous shared app information.') if editable else current
    shared = localized(info, 'appInfos')
    if editable:
        report('Shared listing differences from live')
        changes(localized(current, 'appInfos'), shared, report)
    rating = one('/v1/appInfos/' + asc.identifier(info) + '/ageRatingDeclaration',
                 'ageRatingDeclarations', optional=True)
    check(rating is not None, 'Missing age rating declaration.')
    if rating:
        questions = ('advertising', 'gambling', 'messagingAndChat', 'parentalControls',
                     'unrestrictedWebAccess', 'userGeneratedContent')
        for field in questions:
            if field in rating['attributes']:
                check(rating['attributes'][field] is not None, 'Unanswered age rating question ' + field)
    experiments = many(asc.ROOT + '/appStoreVersionExperimentsV2', 'appStoreVersionExperiments')
    active = [r for r in experiments if r['attributes']['state'] not in ('STOPPED', 'COMPLETED')]
    report(f'Unfinished product page tests {len(active)}. No experiment changes requested.')
    rid, item = review(platform, vid)
    report('Review contains the target only.' if item else 'The version needs adding to review.')
    require(not blockers, 'Resolve blockers before submitting.')
    # Adding an item moves the version to READY_FOR_REVIEW. No other
    # version, build, metadata or experiment change is authorized.
    identity = [platform, version, number, vid, bid, encryption, app['attributes']['contentRightsDeclaration'],
                {k: v for k, v in attrs.items() if k not in ('appVersionState', 'appStoreState')},
                before, after, info['id'], shared, rating['attributes'], asc.fingerprint(active)]
    digest = hashlib.sha256(json.dumps(identity, sort_keys=True).encode()).hexdigest()
    proof = hashlib.sha256(json.dumps([digest, state, rid, item]).encode()).hexdigest()
    return vid, rid, item, digest, f'DARTPDF:{platform}:{version}+{number}:{proof}'


def run(platform, version, number, action, confirm, report):
    require(action in ('check', 'submit') and platform in asc.PLATFORMS)
    report('Apple may only flag pending agreements or further questions at submission.')
    vid, rid, item, digest, expected = snapshot(platform, version, number, report)
    if action == 'check':
        report('Confirmation ' + expected)
        return
    require(confirm == expected, 'Draft or confirmation changed. Run check again.')
    if not rid:
        created = exchange('/v1/reviewSubmissions', 'POST', {
            'type': 'reviewSubmissions', 'attributes': {'platform': platform},
            'relationships': {'app': {'data': {'type': 'apps', 'id': asc.APP}}}})
        rid = asc.identifier(resource(created['data'], 'reviewSubmissions'))
        require(review(platform, vid) == (rid, None), 'Review changed after creation.')
    if not item:
        added = exchange('/v1/reviewSubmissionItems', 'POST', {
            'type': 'reviewSubmissionItems', 'relationships': {
                'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': rid}},
                'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': vid}}}})
        item = asc.identifier(resource(added['data'], 'reviewSubmissionItems'))
    fresh = snapshot(platform, version, number, lambda _: None)
    require(fresh[:4] == (vid, rid, item, digest), 'Draft changed before submission. Run check again.')
    sent = exchange('/v1/reviewSubmissions/' + rid, 'PATCH', {
        'type': 'reviewSubmissions', 'id': rid, 'attributes': {'submitted': True}})
    result = resource(sent['data'], 'reviewSubmissions')
    require(result['id'] == rid and result['attributes']['state'] in ('WAITING_FOR_REVIEW', 'IN_REVIEW'),
            'Submission not confirmed. Check again before retrying.')
    report('Apple confirmed submission.')


def main():
    try:
        version, number = asc.target()
        require(os.environ['VERSION'] == version, 'Version must match app/pubspec.yaml.')
        if sys.argv[1:] == ['version']:
            return
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a', encoding='utf-8') as out:
            run(PLATFORMS[os.environ['PLATFORM']], version, number, os.environ['ACTION'],
                os.environ.get('CONFIRM', ''), lambda line: print('    ' + line, file=out, flush=True))
    except Blocked as error:
        sys.exit(str(error))
    except Exception:
        sys.exit('Apple response or request could not be verified. Run check again before retrying.')


if __name__ == '__main__':
    main()
