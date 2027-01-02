"""Exercise draft and publication retries without a repository or network."""
import copy
import hashlib
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import desktop_release as desk


class DesktopTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        for name in desk.NAMES:
            (self.folder / name).write_bytes(name.encode())
        self.plan = desk.Release('1.2.3', 'a' * 40, 'DartPDF 1.2.3\n\nTest')
        self.remote = None
        self.writes = []
        self.uploads = []
        self.start = self.plan.sha
        self.fail = None
        for mocked in [patch.object(desk, 'api', side_effect=self.api),
                       patch.object(desk, 'lookup', side_effect=lambda tag: copy.deepcopy(self.remote)),
                       patch.object(desk, 'gh', side_effect=self.upload),
                       patch.dict(os.environ, GITHUB_REPOSITORY='example/test')]:
            mocked.start()
            self.addCleanup(mocked.stop)

    def api(self, path, method='GET', **data):
        if path == 'git/ref/tags/app-v1.2.3':
            return {'object': {'sha': self.start, 'type': 'commit'}}
        if path == 'releases/assets/456':
            if method == 'DELETE':
                self.remote['assets'].pop()
                return
            return self.remote['assets'][-1]
        if method != 'GET':
            self.writes.append((method, data))
        if method == 'POST':
            self.assertEqual(path, 'releases')
            self.assertTrue(data['draft'])
            self.remote = dict(data, assets=[], prerelease=False, id=123)
        else:
            self.assertEqual(path, 'releases/123')
            self.remote.update(data)
        return copy.deepcopy(self.remote)

    def upload(self, *args):
        self.assertEqual(args[:3], ('release', 'upload', self.plan.tag))
        self.assertNotIn('--clobber', args)
        path = Path(args[3])
        if path.name == self.fail:
            raise TimeoutError
        self.uploads.append(path.name)
        self.remote['assets'].append(dict(name=path.name, size=path.stat().st_size, state='uploaded',
                                          digest='sha256:' + desk.digest(path)))

    def test_draft_promote_and_retry(self):
        self.plan.reconcile('draft', self.folder)
        self.assertEqual(self.uploads, desk.NAMES + ['SHA256SUMS'])
        self.assertTrue(self.remote['draft'])
        self.assertEqual((self.folder / desk.SUMS).read_text(), ''.join(
            hashlib.sha256(n.encode()).hexdigest() + '  ' + n + '\n' for n in desk.NAMES))
        for name in desk.NAMES:
            (self.folder / name).unlink()
        self.plan.reconcile('publish', self.folder)
        self.plan.reconcile('publish', self.folder)
        self.assertEqual(len(self.uploads), 7)
        self.assertEqual(len(self.writes), 2)
        self.assertEqual(self.writes[-1], ('PATCH', {'draft': False}))

    def test_partial_upload_and_nondeterministic_rebuild(self):
        self.fail = desk.NAMES[2]
        with self.assertRaises(TimeoutError):
            self.plan.reconcile('publish', self.folder)
        self.assertTrue(self.remote['draft'])
        first = copy.deepcopy(self.remote['assets'])
        for path in self.folder.iterdir():
            path.write_bytes(b'rebuilt')
        self.remote['assets'].append(dict(name=self.fail, state='starter', size=0, id=456))
        self.fail = None
        self.plan.reconcile('publish', self.folder)
        self.assertEqual(self.uploads, desk.NAMES + [desk.SUMS])
        self.assertEqual(self.remote['assets'][:2], first)
        self.assertEqual(self.plan.inspect(self.remote)[desk.NAMES[2]],
                         hashlib.sha256(b'rebuilt').hexdigest())

    def test_wrong_tag_or_changed_asset_never_publishes(self):
        self.start = 'b' * 40
        with self.assertRaises(ValueError):
            self.plan.reconcile('publish', self.folder)
        self.assertFalse(self.writes)
        self.start = self.plan.sha
        self.plan.reconcile('draft', self.folder)
        original = copy.deepcopy(self.remote)
        for change in [dict(size=0), dict(digest='sha256:' + '0' * 64), dict(state='new'),
                       dict(name='extra')]:
            self.remote = copy.deepcopy(original)
            self.remote['assets'][0].update(change)
            with self.assertRaises(ValueError):
                self.plan.reconcile('publish', self.folder)
        self.remote = original
        self.remote['target_commitish'] = 'main'
        with self.assertRaises(ValueError):
            self.plan.reconcile('publish', self.folder)
        self.assertEqual(len(self.writes), 1)

    def test_check_is_offline_and_version_is_required(self):
        version = Path('app/pubspec.yaml').read_text().split('\nversion: ')[1].split('+')[0]
        output = self.folder / 'output'
        with patch.dict(os.environ, VERSION=version, LEVEL='check', GITHUB_SHA=self.plan.sha,
                        GITHUB_OUTPUT=str(output)):
            desk.main('plan')
            self.assertFalse(desk.lookup.called)
            self.assertFalse(desk.api.called)
            self.assertFalse(desk.gh.called)
            self.assertEqual(output.read_text().count('=true'), 3)
        for value in ('', version + '\n', 'main', version + '+1'):
            with self.assertRaises(ValueError):
                desk.target(value)

    def test_linux_version_is_first_release(self):
        path = self.folder / 'meta.xml'
        path.write_text('<component><id>dev.milanko.dartpdf</id><releases>'
                        '<release version="2.0.0"/><release version="1.0.0"/></releases></component>')
        desk.linux_version(path, '2.0.0')
        with self.assertRaises(ValueError):
            desk.linux_version(path, '1.0.0')

    def test_flatpak_retry(self):
        for status, conclusion, send in [('queued', None, False), ('completed', 'success', False),
                                         ('completed', 'failure', True)]:
            with patch.object(desk, 'api', return_value={'workflow_runs': [
                    dict(display_title='Flatpak 1.2.3', status=status, conclusion=conclusion)]}) as api:
                desk.dispatch_flatpak('1.2.3')
                self.assertEqual(api.call_count, 2 if send else 1)
                if send:
                    api.assert_called_with('actions/workflows/publish-flatpak.yml/dispatches',
                                           'POST', ref='main', inputs={'version': '1.2.3'})
