import unittest

from ci_scope import in_scope

BOTH = {'gpu': True, 'print': True}
NEITHER = {'gpu': False, 'print': False}
GPU = {'gpu': True, 'print': False}
PRINT = {'gpu': False, 'print': True}


class CiScopeTest(unittest.TestCase):
    def check(self, expected, *paths):
        for path in paths:
            with self.subTest(path=path):
                self.assertEqual(in_scope([path]), expected)

    def test_docs_site_and_app_code_need_neither(self):
        self.assertEqual(
            in_scope([
                'app/PRIVACY.md',
                'app/RELEASING.md',
                'doc/dev-log/2026-12-22-privacy-and-speed-claims.md',
                'site/i18n/de.json',
                'site/privacy.html',
                'site/sitemap.xml',
            ]), NEITHER)
        self.check(NEITHER, 'app/lib/digital_signature.dart',
                   'packages/dart_pdf_editor/README.md',
                   'packages/dart_pdf_tabs/lib/dart_pdf_tabs.dart')
        self.assertEqual(in_scope([]), NEITHER)

    def test_shared_code_needs_both(self):
        self.check(BOTH, 'packages/pdf_cos/lib/pdf_cos.dart',
                   'packages/pdf_graphics/lib/src/interpreter.dart',
                   'packages/dart_pdf_editor/lib/src/pdf_viewer.dart',
                   'packages/dart_pdf_editor_assets/lib/x.dart',
                   'packages/pdf_test_fixtures/lib/x.dart')

    def test_dependencies_and_the_job_definitions_need_both(self):
        self.check(BOTH, 'pubspec.yaml', 'pubspec.lock', 'app/pubspec.yaml',
                   '.github/workflows/ci.yml', '.fvmrc', 'tool/ci_scope.py')

    def test_each_jobs_own_code(self):
        self.check(GPU, 'packages/dart_pdf_editor_flutter_gpu/lib/x.dart',
                   'test_corpora/ghent/x.pdf', 'tool/gpu_corpus_summary.dart',
                   'app/macos/Runner/SnapshotClipboard.swift',
                   'app/tool/test_snapshot_clipboard.swift')
        self.check(PRINT, 'packages/dart_pdf_printing/windows/plugin.cpp',
                   'tool/test_print_plugin.sh',
                   '.github/scripts/flutter-unzip.sh')

    def test_one_relevant_path_among_many_is_enough(self):
        self.assertEqual(
            in_scope(['site/x.html', 'packages/pdf_cos/lib/a.dart']), BOTH)


if __name__ == '__main__':
    unittest.main()
