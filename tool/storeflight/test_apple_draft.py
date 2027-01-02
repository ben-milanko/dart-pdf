"""Offline App Store Connect responses and an exact allowlist of expected writes."""
import io
import json
from unittest import TestCase
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.parse import urlsplit

import apple_draft as apple
from asc_inventory import APP, ROOT


def row(kind, key, **attrs):
    return dict(type=kind, id=key, attributes=attrs)


def listing(key, text):
    data = row('appStoreVersionLocalizations', key, locale='en-US', description=text, whatsNew='Update')
    data['relationships'] = {name: dict(meta={'paging': {'total': 0}}, data=[])
                             for name in ('appScreenshotSets', 'appPreviewSets')}
    return data


class AppleTest(TestCase):
    def setUp(self):
        self.platform = 'IOS'
        self.summary = []
        self.writes = []
        self.rows = {
            ROOT: row('apps', APP, bundleId='dev.milanko.dartpdf',
                      contentRightsDeclaration='DOES_NOT_USE_THIRD_PARTY_CONTENT'),
            ROOT + '/appStoreVersions': [
                row('appStoreVersions', 'live', versionString='1.0.0', platform='IOS',
                    appVersionState='READY_FOR_DISTRIBUTION'),
                row('appStoreVersions', 'target', versionString='1.2.3', platform='IOS',
                    appVersionState='PREPARE_FOR_SUBMISSION', releaseType='AFTER_APPROVAL')],
            '/v1/appStoreVersions/target/build': row('builds', 'binary', version='42', expired=False,
                                                     processingState='VALID', usesNonExemptEncryption=False),
            '/v1/builds/binary/preReleaseVersion': row('preReleaseVersions', 'train', platform='IOS',
                                                       version='1.2.3'),
            '/v1/appStoreVersions/live/appStoreVersionLocalizations': [listing('a', 'private-before')],
            '/v1/appStoreVersions/target/appStoreVersionLocalizations': [listing('b', 'private-after')],
            ROOT + '/appInfos': [row('appInfos', 'info', state='READY_FOR_DISTRIBUTION')],
            '/v1/appInfos/info/appInfoLocalizations': [
                row('appInfoLocalizations', 'name', locale='en-US', name='private-name')],
            '/v1/appInfos/info/ageRatingDeclaration': row('ageRatingDeclarations', 'rating'),
            ROOT + '/reviewSubmissions': [],
            ROOT + '/appStoreVersionExperimentsV2': [],
            '/v1/reviewSubmissions/review/items': [],
        }
        self.draft = self.rows['/v1/appStoreVersions/target/appStoreVersionLocalizations'][0]['attributes']
        self.build = self.rows['/v1/appStoreVersions/target/build']['attributes']
        self.drift = False
        self.partial = False
        for mock in [patch.object(apple.asc, 'token', return_value='fixture'),
                     patch.object(apple, 'build_opener')]:
            value = mock.start()
            self.addCleanup(mock.stop)
        value.return_value.open.side_effect = self.respond

    def respond(self, request, timeout):
        self.assertEqual(request.host, 'api.appstoreconnect.apple.com')
        path = urlsplit(request.full_url).path
        method = request.get_method()
        if method == 'GET':
            data = self.rows[path]
        else:
            payload = json.loads(request.data)['data']
            self.writes.append((method, path, payload))
            if method == 'POST' and path == '/v1/reviewSubmissions':
                self.assertEqual(payload['relationships'], {'app': {'data': {'type': 'apps', 'id': APP}}})
                self.assertEqual(payload['attributes'], {'platform': self.platform})
                data = row('reviewSubmissions', 'review', platform=self.platform, state='READY_FOR_REVIEW')
                self.rows[ROOT + '/reviewSubmissions'].append(data)
            elif method == 'POST' and path == '/v1/reviewSubmissionItems':
                self.assertEqual(payload['relationships'], {
                    'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': 'target'}},
                    'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': 'review'}}})
                data = row('reviewSubmissionItems', 'item', state='READY_FOR_REVIEW')
                data['relationships'] = payload['relationships']
                self.rows['/v1/reviewSubmissions/review/items'].append(data)
                self.rows[ROOT + '/appStoreVersions'][1]['attributes']['appVersionState'] = 'READY_FOR_REVIEW'
                if self.drift:
                    self.draft['keywords'] = 'private-drift'
            else:
                self.assertEqual((method, path), ('PATCH', '/v1/reviewSubmissions/review'))
                self.assertEqual(payload, dict(type='reviewSubmissions', id='review', attributes={'submitted': True}))
                data = row('reviewSubmissions', 'review', state='WAITING_FOR_REVIEW')
                self.rows[ROOT + '/reviewSubmissions'][0] = data
        page = dict(data=data, links={})
        if isinstance(data, list):
            page['meta'] = {'paging': {'total': len(data) + int(self.partial)}}
        return io.BytesIO(json.dumps(page).encode())

    def exercise(self, confirm=None):
        apple.run(self.platform, '1.2.3', '42', 'check' if confirm is None else 'submit',
                  confirm, self.summary.append)
        self.assertNotIn('private-', str(self.summary))
        return self.summary[-1].removeprefix('Confirmation ')

    def test_check_then_submit_one_existing_version(self):
        proof = self.exercise()
        self.assertIn('en-US changed description', self.summary)
        self.assertIn('Selected build 42, processing VALID', self.summary)
        self.assertFalse(self.writes)
        self.exercise(proof)
        self.assertEqual([w[0] for w in self.writes], ['POST', 'POST', 'PATCH'])

    def test_mac_and_stale_confirmation(self):
        ios = self.exercise()
        self.platform = 'MAC_OS'
        for version in self.rows[ROOT + '/appStoreVersions'] + [self.rows['/v1/builds/binary/preReleaseVersion']]:
            version['attributes']['platform'] = self.platform
        with self.assertRaises(apple.Blocked):
            self.exercise(ios)
        proof = self.exercise()
        self.draft['description'] = 'private-revised'
        with self.assertRaises(apple.Blocked):
            self.exercise(proof)
        self.assertFalse(self.writes)
        self.exercise(self.exercise())
        self.assertEqual(len(self.writes), 3)

    def test_changed_after_attach_stops_then_reuses_review(self):
        self.drift = True
        with self.assertRaises(apple.Blocked):
            self.exercise(self.exercise())
        self.assertEqual(len(self.writes), 2)
        self.exercise(self.exercise())
        self.assertEqual(len(self.writes), 3)

    def test_no_submission_for_unrelated_item_or_open_review(self):
        self.rows[ROOT + '/reviewSubmissions'].append(
            row('reviewSubmissions', 'review', state='IN_REVIEW', platform='IOS'))
        with self.assertRaises(apple.Blocked):
            self.exercise()
        self.rows[ROOT + '/reviewSubmissions'][0]['attributes']['state'] = 'READY_FOR_REVIEW'
        self.rows['/v1/reviewSubmissions/review/items'].append(
            dict(row('reviewSubmissionItems', 'item', state='READY_FOR_REVIEW'), relationships={}))
        with self.assertRaises(apple.Blocked):
            self.exercise()
        self.assertFalse(self.writes)

    def test_unready_or_incomplete(self):
        proof = self.exercise()
        for attrs in [dict(expired=True), dict(version='41'), dict(processingState='PROCESSING'),
                      dict(usesNonExemptEncryption=None)]:
            with patch.dict(self.build, attrs), self.assertRaises(apple.Blocked):
                self.exercise(proof)
        self.draft['whatsNew'] = ' '
        with self.assertRaises(apple.Blocked):
            self.exercise(proof)
        self.assertIn('Blocked — en-US missing What’s New.', self.summary)
        self.partial = True
        with self.assertRaises(apple.Blocked):
            self.exercise()
        self.assertFalse(self.writes)

    def test_shared_edits_and_media_are_bound_to_confirmation(self):
        self.rows[ROOT + '/appInfos'].append(row('appInfos', 'edit', state='PREPARE_FOR_SUBMISSION'))
        self.rows['/v1/appInfos/edit/ageRatingDeclaration'] = row('ageRatingDeclarations', 'age')
        self.rows['/v1/appInfos/edit/appInfoLocalizations'] = [
            row('appInfoLocalizations', 'new', locale='en-US', name='private-new')]
        media = self.rows['/v1/appStoreVersions/target/appStoreVersionLocalizations'][0]['relationships']
        media['appScreenshotSets'] = dict(meta={'paging': {'total': 1}},
                                          data=[dict(type='appScreenshotSets', id='set')])
        shot = row('appScreenshots', 'shot', sourceFileChecksum='abc', assetDeliveryState={'state': 'COMPLETE'})
        self.rows['/v1/appScreenshotSets/set/appScreenshots'] = [shot]
        proof = self.exercise()
        self.assertIn('en-US changed name', self.summary)
        self.assertIn('en-US changed appScreenshotSets, description', self.summary)
        shot['attributes']['sourceFileChecksum'] = 'def'
        with self.assertRaises(apple.Blocked):
            self.exercise(proof)
        self.assertFalse(self.writes)

    def test_questions_and_contract_stop_submission(self):
        self.rows['/v1/appInfos/info/ageRatingDeclaration']['attributes']['advertising'] = None
        self.rows[ROOT + '/appStoreVersions'][1]['attributes']['appStoreState'] = 'PENDING_CONTRACT'
        with self.assertRaises(apple.Blocked):
            self.exercise()
        self.assertIn('Blocked — Unanswered age rating question advertising', self.summary)
        self.assertIn('Blocked — Pending contract.', self.summary)
        self.assertFalse(self.writes)

    def test_apple_diagnostics_do_not_echo_provider_text(self):
        error = HTTPError('https://example.invalid', 409, '', {},
                          io.BytesIO(b'Agreement and questions https://example.invalid/?sig=private'))
        with patch.object(apple, 'build_opener') as opener, self.assertRaises(apple.Blocked) as result:
            opener.return_value.open.side_effect = error
            self.exercise()
        self.assertIn('agreement, questionnaire', str(result.exception))
        self.assertNotIn('private', str(result.exception))
