"""Synthetic App Store Connect responses. No network or signing material."""
import json
import unittest
from unittest.mock import patch
import asc_inventory as asc


def row(kind, key, **attrs):
    return dict(type=kind, id=key, attributes=attrs)


def fixture():
    data = {asc.ROOT: row('apps', asc.APP, bundleId='dev.milanko.dartpdf')}
    versions = [row('appStoreVersions', p, platform=p, versionString='16.5.2',
                    appVersionState='READY_FOR_DISTRIBUTION') for p in asc.PLATFORMS]
    versions.append(row('appStoreVersions', 'draft', platform='IOS', versionString='16.6.0',
                        appVersionState='PREPARE_FOR_SUBMISSION', releaseType='AFTER_APPROVAL'))
    for relation, rows in {
        'appInfos': [row('appInfos', 'live', state='READY_FOR_DISTRIBUTION')],
        'reviewSubmissions': [row('reviewSubmissions', 'old', state='COMPLETE')],
        'appStoreVersions': versions,
        'appStoreVersionExperimentsV2': [row('appStoreVersionExperiments', 'experiment',
                                            state='APPROVED', name='private', trafficProportion=50)]
    }.items():
        data[asc.ROOT + '/' + relation + asc.LIMIT] = rows
    data[asc.Reader('63').builds] = [row('builds', 'uploaded', version='63',
                                       processingState='VALID', expired=False)]
    data['/v1/builds/uploaded/preReleaseVersion'] = row('preReleaseVersions', 'train',
                                                       platform='IOS', version='16.6.0')
    data['/v1/appStoreVersions/draft/build'] = None
    return data


class InventoryTest(unittest.TestCase):
    def setUp(self):
        self.data = fixture()
        self.overrides = {}
        self.requests = []
        # The fixture describes this release, whatever app/pubspec.yaml says now.
        for name, kwargs in [('target', dict(return_value=('16.6.0', '63'))),
                             ('token', dict(return_value='fixture')), ('build_opener', {})]:
            mocked = patch.object(asc, name, **kwargs)
            self.addCleanup(mocked.stop)
            self.mock = mocked.start()
        self.mock.return_value.open.side_effect = self.respond

    def respond(self, request, timeout):
        from unittest.mock import MagicMock
        self.requests.append(request)
        self.assertEqual(request.get_method(), 'GET')
        self.assertEqual(request.host, 'api.appstoreconnect.apple.com')
        self.assertIsNone(request.data)
        self.assertEqual(timeout, 15)
        data = self.data[request.selector]
        page = dict(links={}, data=data)
        if isinstance(data, list):
            page['meta'] = {'paging': {'total': len(data)}}
            page.update(self.overrides)
        response = MagicMock()
        response.__enter__.return_value.status = 200
        response.__enter__.return_value.read.return_value = json.dumps(page).encode()
        return response

    def read(self):
        return asc.inventory('16.6.0', '63')

    def test_observed_draft(self):
        report = self.read()
        self.assertTrue(report['IOS']['draft'] and report['IOS']['valid'])
        self.assertFalse(report['IOS']['selected'] or report['MAC_OS']['uploaded'])
        self.assertEqual(report['open_experiments'], 1)
        self.assertNotIn('private', json.dumps(report))
        self.assertEqual(len(self.requests), 8)

    def test_pre_upload(self):
        self.data[asc.Reader('63').builds] = []
        self.data[asc.ROOT+'/appStoreVersions'+asc.LIMIT].pop()
        self.assertFalse(self.read()['IOS']['target_exists'])

    def test_selection(self):
        for key in ('different', 'uploaded'):
            self.data['/v1/appStoreVersions/draft/build'] = row('builds', key)
            self.assertEqual(self.read()['IOS']['exact_build'], key == 'uploaded')

    def test_changes(self):
        before = self.read()
        infos = self.data[asc.ROOT+'/appInfos'+asc.LIMIT]
        infos.append(row('appInfos', 'draft', state='PREPARE_FOR_SUBMISSION'))
        self.assertEqual(self.read()['app_info_count'], 2)
        infos.pop()
        infos[0]['attributes']['state'] = 'IN_REVIEW'
        self.assertNotEqual(before['app_info_rows'], self.read()['app_info_rows'])
        self.data[asc.ROOT+'/appStoreVersionExperimentsV2'+asc.LIMIT][0]['attributes']['trafficProportion'] = 5
        self.assertNotEqual(before['experiment_digest'], self.read()['experiment_digest'])

    def test_paging(self):
        for changes in [{'links': {'next': 'https://example.org'}}, {'links': None},
                        {'meta': {'paging': {'total': True}}}, {'meta': {'paging': {'total': 2}}}]:
            self.overrides = changes
            self.assertRaises(ValueError, self.read)

    def test_scope(self):
        reader = asc.Reader('63')
        for path in ['/v1/apps/1', asc.ROOT+'/appInfos'+asc.LIMIT, 'https://example.org',
                     '/v1/builds/foreign/preReleaseVersion', asc.ROOT+'/../apps']:
            self.assertRaises(ValueError, reader.read, path)
        self.assertFalse(self.requests)
        self.data[asc.ROOT]['attributes']['bundleId'] = 'other'
        self.assertRaises(ValueError, self.read)
        self.assertEqual(len(self.requests), 1)

    def test_redirect(self):
        self.assertRaises(ValueError, asc.NoRedirect().redirect_request)

    def test_wrong_train_and_unsafe_id(self):
        self.data['/v1/builds/uploaded/preReleaseVersion']['attributes']['version'] = '16.5.2'
        self.assertRaises(ValueError, self.read)
        self.data[asc.Reader('63').builds][0]['id'] = '../other'
        self.assertRaises(ValueError, self.read)

    def test_two_platforms(self):
        self.data[asc.Reader('63').builds].append(row('builds', 'mac', version='63',
                                                     processingState='PROCESSING', expired=False))
        self.data['/v1/builds/mac/preReleaseVersion'] = row('preReleaseVersions', 'mac-train',
                                                          platform='MAC_OS', version='16.6.0')
        report = self.read()
        self.assertTrue(report['MAC_OS']['uploaded'])
        self.assertFalse(report['MAC_OS']['valid'])
        self.assertTrue(report['IOS']['valid'])

    def test_review_and_malformed_response(self):
        self.data[asc.ROOT+'/reviewSubmissions'+asc.LIMIT][0]['attributes']['state'] = 'IN_REVIEW'
        self.assertEqual(self.read()['open_reviews'], 1)
        self.overrides = {'errors': []}
        self.assertRaises(ValueError, self.read)

    def assert_blocked(self, phase):
        import contextlib
        import io
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            with self.assertRaises(SystemExit) as blocked:
                asc.main()
        self.assertEqual(blocked.exception.code,
                         f'Apple inventory incomplete ({phase}). No release action taken.')
        self.assertEqual(output.getvalue(), '')

    def test_http_diagnostics(self):
        from urllib.error import HTTPError
        for code in (400, 401, 403, 404, 429, 500, 599, 600, 399, True, '401 private'):
            with self.subTest(code=code):
                error = HTTPError(
                    'https://example.org/private', code, 'private', {'X-Test': 'private'}, None)
                self.mock.return_value.open.side_effect = error
                suffix = f', HTTP {code}' if type(code) is int and 400 <= code <= 599 else ''
                self.assert_blocked('app-request' + suffix)
                self.assertTrue(error.closed)

    def test_auth_and_transport(self):
        with patch.object(asc, 'token', side_effect=ValueError('private')):
            self.assert_blocked('auth')
        self.assertFalse(self.requests)
        self.mock.return_value.open.side_effect = TimeoutError('private')
        self.assert_blocked('app-request')

    def test_late_authorization_failure(self):
        from urllib.error import HTTPError

        def respond(req, timeout):
            if req.selector.endswith('/build'):
                raise HTTPError(req.full_url, 403, 'private', {}, None)
            return self.respond(req, timeout)

        self.mock.return_value.open.side_effect = respond
        self.assert_blocked('selected-build-request, HTTP 403')

    def test_malformed_resources(self):
        for relation, phase in [('appInfos', 'app-info'), ('reviewSubmissions', 'reviews'),
                                ('appStoreVersionExperimentsV2', 'experiments'),
                                ('appStoreVersions', 'versions')]:
            with self.subTest(relation=relation):
                self.data = fixture()
                self.data[asc.ROOT + '/' + relation + asc.LIMIT][0]['type'] = 'private'
                self.assert_blocked(phase + '-shape')

    def test_missing_attributes_and_paging(self):
        version = self.data[asc.ROOT + '/appStoreVersions' + asc.LIMIT][0]['attributes']
        version['appStoreState'] = version.pop('appVersionState')
        self.assert_blocked('versions-shape')
        self.data = fixture()
        self.data[asc.ROOT + '/reviewSubmissions' + asc.LIMIT][0]['attributes'].clear()
        self.assert_blocked('reviews-shape')
        self.overrides = {'links': {'next': 'https://example.org/private'}}
        self.assert_blocked('app-info-shape')

    def test_unknown_label_does_not_escape(self):
        diagnostic = asc.Diagnostic()
        diagnostic.phase = 'private-request'
        self.assertEqual(diagnostic.failure(Exception('private')),
                         'Apple inventory incomplete (inventory). No release action taken.')
