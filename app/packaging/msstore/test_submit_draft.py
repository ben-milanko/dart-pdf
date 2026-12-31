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

import submit_draft as api

TOKEN = 'private-access-sentinel'
SAS = 'https://example.invalid/upload?sig=private-sas-sentinel'


def http_error(status, code='Store.Invalid_1-2'):
    body = json.dumps({'code': code, 'message': 'private-body' + TOKEN + SAS}).encode()
    return HTTPError(SAS, status, 'private-body', {}, io.BytesIO(body))


class DraftTests(unittest.TestCase):
    def setUp(self):
        self.version, self.notes = api.checked_notes(api.APP)
        self.description = json.loads(api.LISTING.read_text(encoding='utf-8'))['description']
        self.app = {'id': api.read.PRODUCT, 'pendingApplicationSubmission': {'id': '123'},
                    'lastPublishedApplicationSubmission': {'id': '122'}}
        self.draft = {
            'id': '123', 'status': 'PendingCommit', 'fileUploadUrl': SAS, 'statusDetails': {},
            'pricing': {'isAdvancedPricingModel': False, 'sales': [], 'priceId': 'private-price'},
            'packageDeliveryOptions': {'packageRollout': {'packageRolloutStatus': 'default',
                                                         'isPackageRollout': False}},
            'listings': {'en-us': {'baseListing': {'releaseNotes': self.notes, 'websiteUrl': '',
                                                   'title': 'private-title'}},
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
        self.calls.append((method, url))
        if method == 'PUT':
            self.body = json.loads(request.data)
            api.english(self.draft).update(api.english(self.body))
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
                         'notes match True', 'Other changed fields pricing</pre>'):
            self.assertIn(expected, text)
        self.assertEqual([m for m, _ in self.calls], ['GET'] * 3)

    def test_wrong_version_id_and_confirmation(self):
        self.dispatch(VERSION='invalid', success=False)
        self.assertFalse(self.calls)
        for action in ('save-notes', 'save-description', 'submit'):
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
                for action in ('check', 'save-notes', 'save-description', 'submit'):
                    with self.subTest(change=change, action=action):
                        self.dispatch(action, success=False)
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
        expected = api.writable(self.draft)
        api.english(expected)['description'] = self.description
        text = self.dispatch('save-description')
        self.assertIn('Saved description verified', text)
        self.assertEqual(self.body, expected)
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

    def test_only_notes_are_edited(self):
        api.english(self.draft).update(releaseNotes='old', description='Keep existing copy')
        self.draft['newSetting'] = {'keep': True}
        def defaults():
            api.english(self.draft).update(supportContact='default', releaseNotes=self.notes.replace('\n', '\r\n'))
            self.draft['applicationPackages'][0]['minimumDirectXVersion'] = 'None'
        self.mutate = defaults
        self.dispatch('save-notes')
        url = api.submission_url('123')
        self.assertEqual(self.calls[3:], [('PUT', url), ('GET', url)])
        self.assertEqual(self.body, {
            'pricing': {'priceId': 'private-price'}, 'newSetting': {'keep': True},
            'packageDeliveryOptions': {'packageRollout': {'isPackageRollout': False}},
            'listings': {'en-us': {'baseListing': {'releaseNotes': self.notes, 'title': 'private-title',
                                                   'description': 'Keep existing copy'}},
                         'fr-fr': {'baseListing': {'releaseNotes': 'private-copy'}}},
            'applicationPackages': [
                dict(fileName=name, fileStatus=status, minimumDirectXVersion='None', minimumSystemRam='None')
                for name, status in [(api.UPLOAD, 'PendingUpload'), ('previous.msix', 'PendingDelete')]],
        })

    def test_readback_rejects_drift(self):
        for obj, change in [(self.draft['pricing'], {'priceId': 'changed'}),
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

    def test_http_error_only_reports_safe_code(self):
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
