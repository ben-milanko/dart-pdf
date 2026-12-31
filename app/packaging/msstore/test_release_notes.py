"""Offline policy regression tests; never use a Store credential."""
import json
from pathlib import Path
import re
import tempfile
import unittest

from check_release_notes import APP, checked_notes

ROOT = APP.parent


class ReleaseNotesTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.app = Path(temporary.name)
        self.notes = self.app / 'release-notes/42.1.0-stores.txt'
        self.listing = self.app / 'packaging/msstore/listing/en-US.json'
        self.notes.parent.mkdir()
        self.listing.parent.mkdir(parents=True)
        (self.app / 'pubspec.yaml').write_text('version: 42.1.0+7\n')
        self.expected = 'DartPDF 42.1.0\n\nOpen large documents faster.'
        self.notes.write_text(self.expected)
        self.listing.write_text(json.dumps({'releaseNotes': self.expected}))

    def test_accept_current_copy(self):
        self.assertEqual(checked_notes(self.app), ('42.1.0', self.expected))
        self.assertEqual(checked_notes(APP)[0], re.search(
            r'^version: ([^+]+)\+', (APP / 'pubspec.yaml').read_text(), re.M)[1])

    def test_reject_stale_notes_missing_notes_and_wrong_version(self):
        with self.assertRaises(ValueError):
            checked_notes(self.app, '42.0.0')
        for stale in ['DartPDF 42.0.0\n\nOld release', '']:
            with self.subTest(stale=stale):
                self.listing.write_text(json.dumps({'releaseNotes': stale}))
                with self.assertRaises(ValueError):
                    checked_notes(self.app)
        self.notes.unlink()
        with self.assertRaises(FileNotFoundError):
            checked_notes(self.app)

    def test_reject_title_without_user_facing_notes(self):
        self.notes.write_text('DartPDF 42.1.0')
        self.listing.write_text(json.dumps({'releaseNotes': 'DartPDF 42.1.0'}))
        with self.assertRaises(ValueError):
            checked_notes(self.app)

    def test_windows_store_upload_includes_symbols_and_replaces_packages(self):
        config = (ROOT / 'storeflight.yaml').read_text()
        windows = config.split('\n    windows:\n')[1].split('\n    snap:\n')[0]
        self.assertRegex(windows, (
            r'(?m)^      artifact: build/windows/msstore/upload/'
            r'dartpdf-windows-store\.msixupload$'
        ))
        store = config.split('      microsoft_store:\n')[1].split('      snap:\n')[0]
        self.assertRegex(store, r'(?m)^        replace_packages: true$')
        workflow = (ROOT / '.github/workflows/storeflight.yml').read_text()
        job = workflow.split('\n  microsoft_store:\n')[1].split('\n  snap:\n')[0]
        self.assertIn('ref: d8c52c6dfaaa8285eed492294e2901e18122d0a2', job)
        self.assertIn(
            'uses: microsoft/microsoft-store-apppublisher@v1.4\n'
            '        with:\n          version: v0.4.5\n', job,
        )
        manual = (APP / 'packaging/msstore/publish-msix.ps1').read_text()
        self.assertIn("$CliVersion = 'v0.4.5'", manual)
        self.assertIn("$publishArgs += '--replacePackages'", manual)

    def test_public_workflows_only_stage_drafts(self):
        workflows = ROOT / '.github/workflows'
        for workflow in ['storeflight.yml', 'release-windows-store.yml']:
            text = (workflows / workflow).read_text()
            if workflow == 'storeflight.yml':
                text = text.split('\n  microsoft_store:\n')[1].split('\n  snap:\n')[0]
                self.assertIn('--until "$WINDOWS_STOP_AT"', text)
                self.assertIn("inputs.until == 'build' && 'build' || 'upload'", text)
                self.assertNotIn('--until "${{ inputs.until }}"', text)
                self.assertNotIn('storeflight:storeflight resume', text)
            else:
                self.assertNotIn("['Commit']", text)
            self.assertIn('check_release_notes.py', text)
        profile = (ROOT / 'storeflight.yaml').read_text().split('      microsoft_store:\n')[1]
        self.assertIn('submit_for_review: false', profile.split('      snap:\n')[0])
        powershell = (APP / 'packaging/msstore/publish-msix.ps1').read_text()
        self.assertIn("$publishArgs += '--noCommit'", powershell)
        self.assertLess(powershell.index('if ($Commit -or'), powershell.index('& $msstore'))


if __name__ == '__main__':
    unittest.main()
