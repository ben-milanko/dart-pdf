"""Run the dispatch entry point against an in-memory Store."""
from contextlib import redirect_stderr, redirect_stdout
from copy import deepcopy
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlsplit
import xml.etree.ElementTree as ET
import zipfile

import submit_draft as api

TOKEN = 'private-access-sentinel'
SAS = 'https://example.blob.core.windows.net/upload?sig=private-sas-sentinel'


def http_error(status, code='Store.Invalid_1-2'):
    body = json.dumps({'code': code, 'message': 'Parameter rejected ' + TOKEN + ' ' + SAS}).encode()
    return HTTPError(SAS, status, 'private-body', {}, io.BytesIO(body))


def bundle(entries):
    file = io.BytesIO()
    with zipfile.ZipFile(file, 'w', zipfile.ZIP_DEFLATED) as archive:
        for name, data in entries.items():
            archive.writestr(name, data)
    return file.getvalue()


PACKAGE = {api.UPLOAD: b'original package bytes'}


class Blob:
    def __init__(self):
        self.data = bundle(PACKAGE)
        self.calls = []
        self.blocks = {}
        self.denied = False
        self.corrupt = None

    def open(self, request):
        self.calls.append(request.method)
        if request.has_header('Authorization'):
            raise AssertionError('Store token sent to blob')
        if request.method == 'GET':
            if self.denied:
                raise http_error(403, 'private-body')
            response = io.BytesIO(self.data)
            response.headers = {'ETag': '"original"'}
            return response
        query = parse_qs(urlsplit(request.full_url).query)
        if query['comp'] == ['block']:
            if len(request.data) > 4 * 1024**2:
                raise AssertionError('oversized block')
            self.blocks[query['blockid'][0]] = request.data
        elif (query['comp'] == ['blocklist'] and request.get_header('If-match') == '"original"'
              and request.get_header('X-ms-blob-content-type') == 'application/zip'):
            self.data = b''.join(self.blocks[node.text] for node in ET.fromstring(request.data))
            if self.corrupt:
                with zipfile.ZipFile(io.BytesIO(self.data)) as archive:
                    entries = {name: archive.read(name) for name in archive.namelist()}
                self.corrupt(entries)
                self.data = bundle(entries)
        else:
            raise AssertionError('unexpected blob write')
        return io.BytesIO()


class DraftTests(unittest.TestCase):
    def setUp(self):
        self.version, self.notes = api.checked_notes(api.APP)
        listing = json.loads(api.LISTING.read_text(encoding='utf-8'))
        self.title = listing['productName']
        self.description = listing['description']
        self.app = {'id': api.read.PRODUCT, 'pendingApplicationSubmission': {'id': '123'},
                    'lastPublishedApplicationSubmission': {'id': '122'}}
        self.draft = {
            'id': '123', 'status': 'PendingCommit', 'fileUploadUrl': SAS, 'statusDetails': {},
            'pricing': {'isAdvancedPricingModel': False, 'sales': [], 'priceId': 'private-price'},
            'packageDeliveryOptions': {'packageRollout': {'packageRolloutStatus': 'default',
                                                         'isPackageRollout': False}},
            'listings': {'en-us': {'baseListing': {'releaseNotes': self.notes, 'websiteUrl': '',
                                                   'title': self.title}},
                         'fr-fr': {'baseListing': {'releaseNotes': 'private-copy'}}},
            'applicationPackages': [
                {'fileStatus': 'PendingUpload', 'fileName': 'dartpdf-windows-store.msixupload'},
                {'fileStatus': 'PendingDelete', 'fileName': 'previous.msix', 'version': '1.0.0.0',
                 'id': '456', 'minimumSystemRam': 'None'}],
        }
        self.live = deepcopy(self.draft)
        self.live.update(id='122', status='Published', applicationPackages=[])
        self.live['pricing']['priceId'] = 'different'
        api.english(self.live)['releaseNotes'] = 'previous'
        self.calls = []
        self.states = [{'status': 'PreProcessing'}]
        self.blob = Blob()
        self.put_error = None
        self.token_error = None
        self.failures = {}
        self.timeout = False
        self.mutate = lambda: None

    def get(self, url, headers):
        self.calls.append(('GET', url))
        if len(self.calls) in self.failures:
            raise self.failures[len(self.calls)]
        return deepcopy({api.PRODUCT_URL: self.app, api.submission_url('123'): self.draft,
                         api.submission_url('122'): self.live}[url])

    def open(self, request, timeout):
        method, url = request.method, request.full_url
        if url.startswith(SAS):
            return self.blob.open(request)
        self.calls.append((method, url))
        if method == 'PUT':
            if self.put_error:
                raise self.put_error
            self.body = json.loads(request.data)
            self.content_type = request.get_header('Content-type')
            base = self.body['Listings']['en-us']['BaseListing']
            saved = {k[0].lower() + k[1:]: v for k, v in base.items() if v is not None}
            if 'images' in saved:
                saved['images'] = [{k[0].lower() + k[1:]: v for k, v in row.items() if v is not None}
                                   for row in saved['images']]
            for index, image in enumerate(saved.get('images', [])):
                if image['fileStatus'] == 'PendingUpload' and 'id' not in image:
                    image.update(id=str(index + 100), description=None)
            api.english(self.draft).update(saved)
            self.mutate()
        if method == 'POST' and self.timeout:
            raise TimeoutError(SAS + TOKEN)
        result = self.states.pop(0) if method == 'GET' else {}
        if isinstance(result, Exception):
            raise result
        return io.BytesIO(json.dumps(result).encode())

    def dispatch(self, action='check', success=True, **inputs):
        self.calls.clear()
        output = io.StringIO()
        with tempfile.TemporaryDirectory() as temp:
            summary = Path(temp) / 'summary'
            env = dict(ACTION=action, VERSION=self.version, SUBMISSION_ID='123',
                       CONFIRM=f'DARTPDF:{self.version}.0:123:{action}', GITHUB_STEP_SUMMARY=str(summary))
            env.update(inputs)
            with (patch.dict(os.environ, env), redirect_stdout(output), redirect_stderr(output),
                  patch.object(api.read, 'token_for_store', return_value=TOKEN, side_effect=self.token_error),
                  patch.object(api.read, 'request', side_effect=self.get),
                  patch.object(api.urllib.request, 'build_opener') as opener,
                  patch.object(api.time, 'sleep')):
                opener.return_value.open.side_effect = self.open
                result = api.main()
                for call in opener.call_args_list:
                    self.assertEqual(call.args, (api.read.NoRedirect,))
            text = summary.read_text()
        for secret in (TOKEN, 'private-sas-sentinel', 'fileUploadUrl', 'private-price',
                       'private-title', 'private-copy', 'private-body', self.notes):
            self.assertNotIn(secret, output.getvalue() + text)
        self.assertEqual(result, 0 if success else 1, text)
        return text

    def test_check_reports_only_public_fields(self):
        text = self.dispatch(CONFIRM='')
        for expected in ('123 PendingCommit', 'previous.msix PendingDelete 1.0.0.0',
                         'dartpdf-windows-store.msixupload PendingUpload', 'en-us, fr-fr',
                         'en-us title matches True', 'notes match True', 'Other changed fields pricing</pre>'):
            self.assertIn(expected, text)
        self.assertEqual([m for m, _ in self.calls], ['GET'] * 3)

    def test_check_detects_package_name_instead_of_reserved_title(self):
        api.english(self.draft)['title'] = 'DartPDF'
        self.assertIn('en-us title matches False', self.dispatch())
        self.assertEqual([m for m, _ in self.calls], ['GET'] * 3)

    def test_wrong_version_id_and_confirmation(self):
        self.dispatch(VERSION='invalid', success=False)
        self.assertFalse(self.calls)
        for action in ('save-title', 'save-notes', 'save-description', 'save-pictures', 'submit'):
            self.dispatch(action, success=False, CONFIRM='DARTPDF:wrong')
            self.assertFalse(self.calls)
        self.app['pendingApplicationSubmission']['id'] = '124'
        self.dispatch('submit', success=False)
        self.assertEqual(self.calls, [('GET', api.PRODUCT_URL)])

    def test_guards_apply_to_every_action(self):
        first, second = self.draft['applicationPackages']
        for obj, change in [(first, {'fileName': 'dartpdf-windows-store.msix'}),
                            (first, {'version': 'invalid'}), (second, {'fileStatus': 'Uploaded'}),
                            (second, {'fileStatus': 'PendingUpload'}), (self.draft, {'status': 'Published'})]:
            with patch.dict(obj, change):
                for action in ('check', 'save-title', 'save-notes', 'save-description', 'save-pictures', 'submit'):
                    with self.subTest(change=change, action=action):
                        self.dispatch(action, success=False)
                        self.assertTrue(all(m == 'GET' for m, _ in self.calls))

    def test_save_pictures_preserves_package_and_other_listings(self):
        old = dict(imageType='Screenshot', fileStatus='Uploaded', fileName='old.png', caption='old')
        logo = dict(imageType='Logo', fileStatus='None', fileName='logo.png')
        api.english(self.draft)['images'] = [old, logo]
        self.draft['listings']['fr-fr']['baseListing']['images'] = [old]
        expected = deepcopy(self.draft)
        files = {'en-us/Screenshot_' + p.name: p.read_bytes()
                 for p in sorted(api.PICTURES.glob('*.png'))}
        api.english(expected)['images'] = [dict(old, fileStatus='PendingDelete'), logo] + [
            dict(fileName=name, fileStatus='PendingUpload', imageType='Screenshot') for name in files]
        with patch.object(api, 'BLOCK', 256 * 1024):
            self.assertIn('Saved pictures verified', self.dispatch('save-pictures'))
        self.assertGreater(len(self.blob.blocks), 1)
        self.assertEqual(self.body, api.writable(expected))
        with zipfile.ZipFile(io.BytesIO(self.blob.data)) as archive:
            self.assertEqual(archive.namelist(), [api.UPLOAD, *files])
            self.assertEqual({name: archive.read(name) for name in archive.namelist()}, PACKAGE | files)
        self.blob.calls.clear()
        text = self.dispatch()
        self.assertIn('Screenshot PendingUpload ' + str(len(files)), text)
        self.assertIn('Screenshot Uploaded 1', text)
        self.assertIn('Screenshot PendingDelete 1', text)
        self.assertIn('Logo None 1', text)
        self.assertIn('readable True matches draft True', text)
        self.assertEqual(self.blob.calls, ['GET'])
        self.dispatch('submit')
        self.assertEqual(self.blob.calls, ['GET', 'GET'])
        self.assertIn(('POST', api.submission_url('123') + '/commit'), self.calls)

    def test_provider_echo_of_signature_alone_is_redacted(self):
        self.states = [{'status': 'CommitFailed', 'statusDetails': {
            'errors': [{'code': 'InvalidPackage', 'details': 'Bad signature private-sas-sentinel'}]}}]
        self.assertIn('Bad signature [redacted]', self.dispatch('submit', success=False))

    def test_unreadable_blob_changes_nothing(self):
        self.blob.denied = True
        self.assertIn('readable False matches draft False', self.dispatch())
        self.assertIn('Cannot read staged ZIP', self.dispatch('save-pictures', success=False))
        self.assertEqual(self.blob.calls, ['GET', 'GET'])
        self.assertTrue(all(method == 'GET' for method, _ in self.calls))
        self.dispatch('submit')
        self.assertEqual(len(self.blob.calls), 2)

    def test_rejects_wrong_blob_origin_and_oversized_download(self):
        for url in (SAS.replace('https:', 'http:'), SAS.replace('.net/', '.net.evil/'),
                    SAS.replace('example.', 'private@example.'), SAS.replace('.net/', '.net@evil/')):
            with patch.dict(self.draft, fileUploadUrl=url):
                self.assertIn('Expected a signed HTTPS', self.dispatch('save-pictures', success=False))
        self.assertFalse(self.blob.calls)
        with patch.object(api, 'LIMIT', 100), patch.object(api, 'BLOCK', 32):
            self.assertIn('size limit', self.dispatch('save-pictures', success=False))
        self.assertEqual(self.blob.calls, ['GET'])

    def test_rejects_corrupt_or_unexpected_zip_before_writes(self):
        corrupt = bytearray(bundle(PACKAGE))
        corrupt[corrupt.index(b'PK\x01\x02') - 3] ^= 1  # Bad compressed data, intact directory.
        for data in (b'bad zip', corrupt, bundle({'wrong': b'pkg'}),
                     bundle(PACKAGE | {'extra': b'unknown'})):
            self.blob.data = data
            self.assertIn('matches draft False', self.dispatch())
            self.dispatch('save-pictures', success=False)
            self.assertTrue(all(method == 'GET' for method, _ in self.calls))
            self.assertEqual(set(self.blob.calls), {'GET'})

    def test_refuses_missing_or_changed_bytes_after_upload(self):
        for corrupt in (lambda entries: entries.pop(api.UPLOAD),
                        lambda entries: entries.update({api.UPLOAD: b'different'}),
                        lambda entries: entries.update({next(reversed(entries)): b'different'})):
            self.blob = Blob()
            self.blob.corrupt = corrupt
            text = self.dispatch('save-pictures', success=False)
            self.assertIn('Uploaded ZIP verification failed', text)
            self.assertTrue(all(method == 'GET' for method, _ in self.calls))

    def test_retry_after_put_failure_and_success(self):
        self.put_error = http_error(409)
        self.assertIn('Failed during save pictures', self.dispatch('save-pictures', success=False))
        self.assertNotIn('images', api.english(self.draft))
        with zipfile.ZipFile(io.BytesIO(self.blob.data)) as archive:
            self.assertEqual(archive.read(api.UPLOAD), PACKAGE[api.UPLOAD])
        self.dispatch('submit')  # The original package-only draft still works.
        self.put_error = None
        self.blob.calls.clear()
        self.assertIn('Saved pictures verified', self.dispatch('save-pictures'))
        saved = deepcopy(self.draft)
        self.assertIn('already saved', self.dispatch('save-pictures'))
        self.assertEqual(self.blob.calls, ['GET', 'GET'])
        self.assertTrue(all(method == 'GET' for method, _ in self.calls))
        self.assertEqual(self.draft, saved)

    def test_retry_rejects_unrecognized_picture_bytes(self):
        self.put_error = http_error(409)
        self.dispatch('save-pictures', success=False)
        with zipfile.ZipFile(io.BytesIO(self.blob.data)) as archive:
            entries = {name: archive.read(name) for name in archive.namelist()}
        entries[next(reversed(entries))] = b'different'
        self.blob.data = bundle(entries)
        self.blob.calls.clear()
        self.put_error = None
        self.assertIn('Unexpected staged', self.dispatch('save-pictures', success=False))
        self.assertEqual(self.blob.calls, ['GET'])
        self.assertTrue(all(method == 'GET' for method, _ in self.calls))

    def test_reordered_pictures_reported_without_repeating_put(self):
        def reorder():
            rows = api.english(self.draft)['images']
            rows.reverse()
            for image in rows:
                image.update(fileName=image['fileName'].replace('/', '\\'), description='')
        self.mutate = reorder
        self.assertIn('Screenshot order differs', self.dispatch('save-pictures'))
        text = self.dispatch('save-pictures')
        self.assertIn('Screenshot order differs', text)
        self.assertIn('already saved', text)
        self.assertTrue(all(method == 'GET' for method, _ in self.calls))

    def test_store_can_drop_deleted_screenshot_immediately(self):
        api.english(self.draft)['images'] = [
            dict(imageType='Screenshot', fileName='old.png', fileStatus='Uploaded', id='old'),
            dict(imageType='Logo', fileName='logo.png', fileStatus='Uploaded', id='logo')]
        def remove():
            rows = api.english(self.draft)['images']
            rows.pop(0)
            rows[0].pop('id')
            rows[0]['description'] = ''
        self.mutate = remove
        self.assertIn('Saved pictures verified', self.dispatch('save-pictures'))
        self.assertIn('already saved', self.dispatch('save-pictures'))

    def test_other_listing_images_keep_ids_and_normalize_paths(self):
        listing = self.draft['listings']['fr-fr']
        logo = dict(fileName='fr-fr/logo.png', imageType='Logo', fileStatus='Uploaded', id='logo')
        listing['platformOverrides'] = {'Desktop': {'images': [logo]}}
        def normalize():
            logo.update(fileName=r'fr-fr\logo.png', description=None)
        self.mutate = normalize
        self.assertIn('Saved pictures verified', self.dispatch('save-pictures'))

    def test_picture_save_readback_rejects_drift(self):
        def rows():
            return api.english(self.draft)['images']

        api.english(self.draft)['images'] = [
            dict(imageType='Logo', fileName='logo.png', fileStatus='Uploaded', id='logo')]
        self.draft['listings']['fr-fr']['baseListing']['images'] = deepcopy(rows())
        original = deepcopy(self.draft)
        for reason, mutate in {
            'missing': lambda: rows().pop(),
            'extra': lambda: rows().append(rows()[-1].copy()),
            'description': lambda: rows()[-1].update(description='unexpected'),
            'logo': lambda: rows()[0].update(fileName='changed.png'),
            'logo id': lambda: rows()[0].update(id='changed'),
            'French logo id': lambda: self.draft['listings']['fr-fr']['baseListing']['images'][0].update(id='other'),
            'package': lambda: self.draft['applicationPackages'][1].update(id='789'),
        }.items():
            with self.subTest(reason=reason):
                self.draft = deepcopy(original)
                self.mutate = mutate
                self.assertIn('Failed during read back', self.dispatch('save-pictures', success=False))

    def test_submit_checks_all_pending_images(self):
        self.draft['listings']['fr-fr']['platformOverrides'] = {'Desktop': {'images': [
            dict(imageType='Logo', fileStatus='PendingUpload', fileName='fr-fr/logo.png')]}}
        logo = {'fr-fr/logo.png': b'logo'}
        for entries in (PACKAGE, logo):
            self.blob.data = bundle(entries)
            self.dispatch('submit', success=False)
            self.assertTrue(all(method == 'GET' for method, _ in self.calls))
        self.blob.data = bundle(PACKAGE | logo)
        self.dispatch('submit')

    def test_invalid_pictures_never_touch_blob(self):
        png = next(api.PICTURES.glob('*.png')).read_bytes()
        with tempfile.TemporaryDirectory() as temp, patch.object(api, 'PICTURES', Path(temp)):
            self.dispatch('save-pictures', success=False)
            for data in (b'not png', png[:-1], png[:16] + bytes(8) + png[24:]):
                (Path(temp) / 'a.png').write_bytes(data)
                self.dispatch('save-pictures', success=False)
            for i in range(10):
                (Path(temp) / f'{i}.png').touch()
            self.assertIn('1 to 10', self.dispatch('save-pictures', success=False))
        self.assertFalse(self.blob.calls)

    def test_missing_product_name(self):
        for fields in ({}, {'productName': ''}, {'productName': '   '}):
            with patch.object(api, 'LISTING') as listing:
                listing.read_text.return_value = json.dumps(dict(description=self.description, **fields))
                self.assertIn('Missing English productName.', self.dispatch(success=False))
                self.assertFalse(self.calls)

    def test_save_title_only_and_verify_readback(self):
        api.english(self.draft)['title'] = 'private-title'
        expected = deepcopy(self.draft)
        api.english(expected)['title'] = self.title
        self.assertIn('Saved title verified.', self.dispatch('save-title'))
        self.assertEqual(self.body, api.writable(expected))
        url = api.submission_url('123')
        self.assertEqual(self.calls[3:], [('PUT', url), ('GET', url)])
        self.mutate = lambda: api.english(self.draft).update(title='private-title')
        self.assertIn('Saved title did not match.', self.dispatch('save-title', success=False))

    def staged_package(self, *, name=None, tile='DartPDF', version=None, preamble='',
                       manifests=1, extra=None):
        xml = f"""{preamble}<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
            xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10">
          <Identity Version="{version or self.version + '.0'}"/>
          <Properties><DisplayName>{name or self.title}</DisplayName></Properties>
          <Applications><Application><uap:VisualElements DisplayName="{tile}"/>
          </Application></Applications>
        </Package>"""
        package = io.BytesIO()
        with zipfile.ZipFile(package, 'w', zipfile.ZIP_DEFLATED) as msix:
            msix.writestr('app.exe', b'app')
            for _ in range(manifests):
                msix.writestr('AppxManifest.xml', xml)
        upload = {'app.msix': package.getvalue(), 'app.appxsym': b'symbols'}
        return {api.UPLOAD: bundle(upload | (extra or {}))}

    def test_submit_short_title_with_reserved_package_name(self):
        api.english(self.draft)['title'] = 'DartPDF'
        self.blob.data = bundle(self.staged_package())
        self.dispatch('submit')
        self.assertEqual(self.blob.calls, ['GET'])
        self.assertEqual([m for m, _ in self.calls], ['GET'] * 3 + ['POST', 'GET'])

    def test_submit_full_title_without_blob_access(self):
        self.blob.denied = True
        self.dispatch('submit')
        self.assertFalse(self.blob.calls)
        self.assertEqual([m for m, _ in self.calls].count('POST'), 1)

    def assert_submit_refused(self):
        text = self.dispatch('submit', success=False)
        self.assertTrue(all(method == 'GET' for method, _ in self.calls))
        self.assertTrue(all(method == 'GET' for method in self.blob.calls))
        return text

    def test_submit_other_title_even_with_reserved_package_name(self):
        self.blob.data = bundle(self.staged_package())
        for title in ('private-title', 'DartPDF ', 'dartpdf'):
            api.english(self.draft)['title'] = title
            self.assert_submit_refused()
        self.assertFalse(self.blob.calls)

    def test_submit_short_title_requires_verified_manifest(self):
        api.english(self.draft)['title'] = 'DartPDF'
        for changes in (dict(name='private-title'), dict(tile=self.title), dict(version='0.0.0.0'),
                        dict(manifests=0), dict(extra={'other.msix': b'other'}),
                        dict(extra={'unexpected': b'extra'}), dict(preamble='<!DOCTYPE Package>'),
                        dict(preamble='<!DOCTYPE Package [<!ENTITY x "private-body">]>'),
                        dict(preamble=' ' * api.MANIFEST_LIMIT)):
            with self.subTest(changes=list(changes)):
                self.blob.data = bundle(self.staged_package(**changes))
                self.assertIn('Cannot verify the staged package', self.assert_submit_refused())

    def test_submit_short_title_rejects_duplicate_manifest(self):
        api.english(self.draft)['title'] = 'DartPDF'
        with self.assertWarns(UserWarning):
            self.blob.data = bundle(self.staged_package(manifests=2))
        self.assert_submit_refused()

    def test_submit_short_title_requires_readable_matching_zip(self):
        api.english(self.draft)['title'] = 'DartPDF'
        package = self.staged_package()
        self.blob.data = bundle(package)
        self.blob.denied = True
        self.assertIn('Cannot verify the staged ZIP', self.assert_submit_refused())
        self.blob.denied = False
        self.blob.data = bundle(package | {'extra': b'extra'})
        self.assert_submit_refused()
        api.english(self.draft)['images'] = [
            dict(imageType='Logo', fileStatus='PendingUpload', fileName='logo.png')]
        self.blob.data = bundle(package)
        self.assert_submit_refused()
        self.blob.data = bundle(package | {'logo.png': b'logo'})
        self.blob.calls.clear()
        self.dispatch('submit')
        self.assertEqual(self.blob.calls, ['GET'])

    def test_check_reports_staged_package_name(self):
        api.english(self.draft)['title'] = 'DartPDF'
        self.blob.data = bundle(self.staged_package())
        self.assertIn('Staged package name matches True', self.dispatch())
        self.blob.data = bundle(self.staged_package(name='private-title'))
        self.assertIn('Staged package name matches False', self.dispatch())
        self.blob.denied = True
        self.assertIn('Staged package name matches False', self.dispatch())
        self.assertEqual(self.blob.calls, ['GET'] * 3)

    def test_submit_requires_saved_title(self):
        api.english(self.draft)['title'] = 'private-title'
        text = self.dispatch('submit', success=False)
        self.assertIn('en-us title matches False', text)
        self.assertIn('Save and verify the English title before submission.', text)
        self.assertTrue(all(m == 'GET' for m, _ in self.calls))

    def test_submit_requires_saved_notes(self):
        api.english(self.draft)['releaseNotes'] = 'old'
        self.dispatch('submit', success=False)
        self.assertTrue(all(m == 'GET' for m, _ in self.calls))

    def test_store_description_length(self):
        # https://learn.microsoft.com/windows/apps/publish/publish-your-app/add-and-edit-store-listing-info
        self.assertTrue(self.description.strip())
        self.assertLessEqual(len(self.description), 10_000)

    def test_description_diff_is_short_and_redacted(self):
        api.english(self.draft)['description'] = (
            f'Old copy https://dart-pdf.com/help {SAS} {TOKEN} <tag>\n' + 'x' * 3000)
        text = self.dispatch()
        self.assertIn('en-us description matches False', text)
        self.assertIn('--- draft\n+++ repository\n@@', text)
        self.assertIn('-Old copy [link] [redacted] [redacted] &lt;tag&gt;', text)
        self.assertIn('diff truncated', text)
        self.assertLess(len(text), 3000)

    def test_description_match_ignores_windows_line_endings(self):
        api.english(self.draft)['description'] = self.description.replace('\n', '\r\n')
        text = self.dispatch()
        self.assertIn('en-us description matches True', text)
        self.assertNotIn('--- draft', text)

    def test_submit_reports_but_allows_description_difference(self):
        api.english(self.draft)['description'] = 'Keep existing copy'
        text = self.dispatch('submit')
        self.assertIn('en-us description matches False', text)
        self.assertIn('-Keep existing copy', text)
        self.assertIn('+' + api.html.escape(self.description.splitlines()[0]), text)
        self.assertEqual([m for m, _ in self.calls if m != 'GET'], ['POST'])

    def test_save_description_preserves_even_stale_notes(self):
        api.english(self.draft).update(description='Old copy', releaseNotes='private-copy')
        expected = deepcopy(self.draft)
        api.english(expected)['description'] = self.description
        text = self.dispatch('save-description')
        self.assertIn('Saved description verified', text)
        self.assertEqual(self.body, api.writable(expected))
        url = api.submission_url('123')
        self.assertEqual(self.calls[3:], [('PUT', url), ('GET', url)])

    def test_description_readback_rejects_drift(self):
        for obj, change in [(api.english(self.draft), {'description': 'wrong'}),
                            (api.english(self.draft), {'releaseNotes': 'private-copy'}),
                            (self.draft['pricing'], {'priceId': 'private-body'}),
                            (self.draft['applicationPackages'][1], {'id': '789'})]:
            with self.subTest(change=change), patch.dict(obj):
                self.mutate = lambda: obj.update(change)
                text = self.dispatch('save-description', success=False)
                self.assertIn('Failed during read back', text)

    def test_packaged_submission_wire_model(self):
        self.draft.update(targetPublishMode='Manual', targetPublishDate='1601-01-01T00:00:00Z',
                          gamingOptions=[], trailers=[], allowTargetFutureDeviceFamilies={'Desktop': False})
        self.draft['pricing'].update(trialPeriod='OneDay', isAdvancedPricingModel=True,
                                     marketSpecificPricings={'gb': 'Tier5'})
        upload, deleted = self.draft['applicationPackages']
        upload.update(capabilities=[], languages=[], targetDeviceFamilies=[])
        deleted.update(architecture='X64', capabilities=['example'], languages=['en-US'],
                       targetDeviceFamilies=['example'], minimumDirectXVersion='None')
        api.english(self.draft)['images'] = [
            dict(fileName='a.png', fileStatus='Uploaded', imageType='Logo', id='42', description='')]
        body = api.writable(self.draft)
        self.assertEqual(body['Pricing'], dict(TrialPeriod='OneDay', IsAdvancedPricingModel=True,
                                              PriceId='private-price', MarketSpecificPricings={'gb': 'Tier5'}))
        self.assertEqual(body['ApplicationPackages'], [
            dict(FileName=api.UPLOAD, FileStatus='PendingUpload', Id=None, Version=None,
                 Architecture=None, Languages=[], Capabilities=[], MinimumDirectXVersion=None,
                 MinimumSystemRam=None),
            dict(FileName='previous.msix', FileStatus='PendingDelete', Id='456', Version='1.0.0.0',
                 Architecture='X64', Languages=['en-US'], Capabilities=['example'],
                 MinimumDirectXVersion='None', MinimumSystemRam='None')])
        base = body['Listings']['en-us']['BaseListing']
        self.assertEqual(base['Images'], [dict(FileName='a.png', FileStatus='Uploaded',
                                               ImageType='Logo', Id='42')])
        self.assertNotIn('WebsiteUrl', base)
        self.assertIsNone(base['VoiceTitle'])
        self.assertEqual(body['TargetPublishMode'], 'Manual')
        self.assertEqual(body['TargetPublishDate'], '1601-01-01T00:00:00Z')
        self.assertFalse(body['AllowTargetFutureDeviceFamilies']['Desktop'])
        self.assertEqual(body['PackageDeliveryOptions']['PackageRollout']['PackageRolloutStatus'], 'default')
        self.assertEqual(body['Trailers'], [])
        self.assertEqual(body['GamingOptions'], [])
        self.assertEqual(body['Id'], '123')
        self.assertEqual(body['FileUploadUrl'], SAS)

    def test_http_parameter_diagnostics(self):
        error = dict(code='InvalidParameterValue', target='pricing',
                     details=[dict(code='InvalidTier', target='priceId', message='private-body')],
                     message=f'Bad parameter {TOKEN} {SAS} sig=other-signature ' + 'x' * 500)
        self.put_error = HTTPError(SAS, 400, '', {}, io.BytesIO(json.dumps(error).encode()))
        text = self.dispatch('save-notes', success=False)
        self.assertIn('pricing', text)
        self.assertIn('InvalidTier', text)
        self.assertIn('priceId', text)
        self.assertIn('Bad parameter [redacted]', text)
        self.assertNotIn('other-signature', text)
        self.assertNotIn('x' * 300, text)

    def test_refuse_unusable_price_before_put(self):
        for price in ('Base', '', None):
            self.draft['pricing']['priceId'] = price
            self.assertIn('Cannot preserve the draft price.', self.dispatch('save-notes', success=False))
            self.assertTrue(all(m == 'GET' for m, _ in self.calls))

    def test_image_descriptions(self):
        image = dict(fileName='logo.png', fileStatus='Uploaded', imageType='Logo', description=None)
        api.english(self.draft)['images'] = [image]
        self.dispatch('save-notes')
        api.english(self.draft)['images'][0]['description'] = 'Keep this caption'
        self.assertIn('Cannot preserve', self.dispatch('save-pictures', success=False))
        self.assertFalse(self.blob.calls)
        self.assertTrue(all(m == 'GET' for m, _ in self.calls))

    def test_only_notes_are_edited(self):
        api.english(self.draft).update(releaseNotes='old', description='Keep existing copy')
        expected = deepcopy(self.draft)
        api.english(expected)['releaseNotes'] = self.notes
        def defaults():
            api.english(self.draft).update(supportContact='default', releaseNotes=self.notes.replace('\n', '\r\n'))
            self.draft['applicationPackages'][0]['minimumDirectXVersion'] = 'None'
        self.mutate = defaults
        self.dispatch('save-notes')
        url = api.submission_url('123')
        self.assertEqual(self.calls[3:], [('PUT', url), ('GET', url)])
        self.assertEqual(self.content_type, 'application/json; charset=utf-8')
        self.assertEqual(self.body, api.writable(expected))

    def test_readback_rejects_drift(self):
        for obj, change in [(self.draft['pricing'], {'priceId': 'changed'}),
                            (self.draft, {'newSetting': 'changed'}),
                            (self.draft['applicationPackages'][1], {'targetDeviceFamilies': ['other']}),
                            (self.draft['applicationPackages'][1], {'minimumSystemRam': 'Memory2GB'}),
                            (self.draft['applicationPackages'][1], {'id': '789'}),
                            (api.english(self.draft), {'releaseNotes': 'old'}),
                            (self.draft['listings']['fr-fr']['baseListing'], {'releaseNotes': 'other'})]:
            with self.subTest(change=change):
                with patch.dict(obj):
                    self.mutate = lambda: obj.update(change)
                    self.dispatch('save-notes', success=False)

    def test_failure_phases_and_exception_class_only(self):
        self.token_error = KeyError(TOKEN + SAS)
        self.assertIn('Failed during token - KeyError</pre>', self.dispatch(success=False))
        self.token_error = None
        for call, phase in [(1, 'read app'), (2, 'read draft'), (3, 'read published'), (5, 'read back')]:
            with self.subTest(phase=phase):
                self.failures = {call: ValueError('private-body' + TOKEN)}
                text = self.dispatch('save-notes', success=False)
                self.assertIn(f'Failed during {phase} - ValueError</pre>', text)
        self.failures.clear()
        del self.live['listings']
        self.assertIn('Failed during compare - KeyError</pre>', self.dispatch(success=False))

    def test_http_error_filters_top_level_code(self):
        for code in ('Store.Invalid_1-2', 'X' * 60, 'X' * 61, 'private-body!', None, 123, TOKEN):
            with self.subTest(code=code):
                self.mutate = Mock(side_effect=http_error(409, code))
                text = self.dispatch('save-notes', success=False)
                expected = {TOKEN: ' [redacted]', 'Store.Invalid_1-2': ' Store.Invalid_1-2',
                            'X' * 60: ' ' + 'X' * 60}.get(code, '')
                self.assertIn(f'Failed during save notes - HTTP 409{expected}</pre>', text)
        self.token_error = HTTPError(SAS, 401, TOKEN, {}, io.BytesIO(b'private-body'))
        self.assertIn('Failed during token - HTTP 401</pre>', self.dispatch(success=False))

    def test_readback_names_only_changed_top_level_fields(self):
        def drift():
            self.draft['pricing']['priceId'] = 'private-body'
            self.draft['applicationPackages'][0]['fileStatus'] = 'Uploaded'
            api.english(self.draft)['title'] = 'private-body'
        self.mutate = drift
        text = self.dispatch('save-notes', success=False)
        self.assertIn('Other changed fields applicationPackages, listings, pricing</pre>', text)
        self.assertIn('Failed during read back', text)
        self.assertNotIn('priceId', text)

    def test_transient_status_failures_recover_without_reposting(self):
        self.states = [http_error(503), http_error(429), TimeoutError(TOKEN),
                       URLError(TimeoutError(SAS)), {'status': 'PreProcessing'}]
        text = self.dispatch('submit')
        for reason in ('HTTP 503 Store.Invalid_1-2', 'HTTP 429', 'TimeoutError', 'URLError'):
            self.assertIn('Failed during status - ' + reason, text)
        self.assertIn('PreProcessing', text)
        self.assertEqual(sum(m == 'POST' for m, _ in self.calls), 1)

    def test_status_poll_limit_and_permanent_failure(self):
        for status, count in [(500, 21), (403, 1)]:
            self.states = [http_error(status) for _ in range(21)]
            text = self.dispatch('submit', success=False)
            self.assertEqual(text.count(f'Failed during status - HTTP {status}'), count)
            self.assertEqual(sum(m == 'POST' for m, _ in self.calls), 1)
            self.assertEqual(len(self.states), 21 - count)
            for unused in self.states:
                unused.close()

    def test_commit_timeout_polls_without_reposting(self):
        self.timeout = True
        self.states.insert(0, {'status': 'CommitStarted'})
        text = self.dispatch('submit')
        url = api.submission_url('123')
        self.assertEqual(self.calls[3:], [('POST', url + '/commit')] + [('GET', url + '/status')] * 2)
        self.assertIn('PreProcessing', text)
        self.assertIn('Failed during commit - TimeoutError', text)

    def test_unconfirmed_commit_fails_without_retry(self):
        for state in ('PendingCommit', 'CommitStarted'):
            self.states = [{'status': state}] * 21
            self.dispatch('submit', success=False)
            self.assertEqual(sum(m == 'POST' for m, _ in self.calls), 1)

    def test_failed_commit_reports_safe_details(self):
        self.states = [{'status': 'CommitFailed', 'statusDetails': {
            'errors': [{'code': 'InvalidPackage', 'details': f'Bad package {SAS} {TOKEN}'}],
            'warnings': [{'code': 'Warning', 'message': 'Review metadata'}]}}]
        text = self.dispatch('submit', success=False)
        self.assertIn('CommitFailed', text)
        self.assertIn('InvalidPackage Bad package', text)
        self.assertIn('Warning Review metadata', text)


if __name__ == '__main__':
    unittest.main()
