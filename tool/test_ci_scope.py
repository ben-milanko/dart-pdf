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

    def test_editor_and_engine_code_needs_only_the_gpu_job(self):
        self.check(GPU, 'packages/pdf_cos/lib/pdf_cos.dart',
                   'packages/pdf_document/lib/src/form.dart',
                   'packages/pdf_graphics/lib/src/interpreter.dart',
                   'packages/dart_pdf_editor/lib/src/pdf_viewer.dart',
                   'packages/dart_pdf_editor/example/pubspec.yaml',
                   'packages/dart_pdf_editor_assets/lib/x.dart',
                   'packages/pdf_test_fixtures/lib/x.dart')

    def test_dependencies_of_the_print_host_need_both(self):
        self.check(BOTH, 'packages/pdf_cos/pubspec.yaml',
                   'packages/pdf_document/pubspec.yaml',
                   'packages/pdf_graphics/pubspec.yaml',
                   'packages/dart_pdf_editor/pubspec.yaml',
                   'packages/dart_pdf_printing/pubspec.yaml')

    def test_other_dependencies_need_only_the_gpu_job(self):
        # The print host is a separate app outside the workspace, so neither
        # the lock file nor another member's pubspec reaches it.
        self.check(GPU, 'pubspec.yaml', 'pubspec.lock', 'app/pubspec.yaml',
                   'packages/dart_pdf_tabs/pubspec.yaml')

    def test_the_job_definitions(self):
        self.check(BOTH, '.github/workflows/ci.yml')
        self.check(GPU, '.fvmrc', 'tool/ci_scope.py')

    def test_each_jobs_own_code(self):
        self.check(GPU, 'packages/dart_pdf_editor_flutter_gpu/lib/x.dart',
                   'test_corpora/ghent/x.pdf', 'tool/gpu_corpus_summary.dart',
                   'app/macos/Runner/SnapshotClipboard.swift',
                   'app/tool/test_snapshot_clipboard.swift')
        self.check(PRINT, 'packages/dart_pdf_printing/windows/plugin.cpp',
                   'packages/dart_pdf_printing/lib/src/print_flow.dart',
                   'packages/dart_pdf_printing/example/integration_test/x.dart',
                   'tool/test_print_plugin.sh',
                   '.github/scripts/flutter-unzip.sh')

    def test_one_relevant_path_among_many_is_enough(self):
        self.assertEqual(
            in_scope(['site/x.html', 'packages/pdf_cos/lib/a.dart']), GPU)
        self.assertEqual(
            in_scope([
                'packages/pdf_cos/lib/a.dart',
                'packages/dart_pdf_printing/linux/CMakeLists.txt',
            ]), BOTH)


if __name__ == '__main__':
    unittest.main()
