import unittest
from pathlib import Path

from ci_scope import PERF_SCOPES, SCOPES, in_scope

BOTH = {'gpu': True, 'print': True}
NEITHER = {'gpu': False, 'print': False}
GPU = {'gpu': True, 'print': False}
PRINT = {'gpu': False, 'print': True}




def jobs(paths):
    """The GPU and print jobs only; the other scopes have their own tests."""
    scopes = in_scope(paths)
    return {name: scopes[name] for name in ('gpu', 'print')}


class CiScopeTest(unittest.TestCase):
    def check(self, expected, *paths):
        for path in paths:
            with self.subTest(path=path):
                self.assertEqual(jobs([path]), expected)

    def test_docs_site_and_app_code_need_neither(self):
        self.assertEqual(
            jobs([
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
        self.assertEqual(jobs([]), NEITHER)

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
            jobs(['site/x.html', 'packages/pdf_cos/lib/a.dart']), GPU)
        self.assertEqual(
            jobs([
                'packages/pdf_cos/lib/a.dart',
                'packages/dart_pdf_printing/linux/CMakeLists.txt',
            ]), BOTH)


class WindowsAppScopeTest(unittest.TestCase):
    def test_runner_bootstrap_dependencies_and_check(self):
        for path in ('app/windows/runner/main.cpp', 'app/windows/CMakeLists.txt',
                     'app/native/windowing_bootstrap.h', 'app/lib/main.dart',
                     'app/lib/window_support.dart', 'app/pubspec.yaml',
                     'pubspec.lock', '.fvmrc', 'app/tool/windows_close_check.ps1',
                     'tool/ci_scope.py', '.github/workflows/ci.yml'):
            with self.subTest(path=path):
                self.assertTrue(in_scope([path])['windows_app'])

    def test_unrelated_changes_skip_windows_app(self):
        self.assertFalse(in_scope([
            'app/windows/README.md', 'app/lib/editor.dart', 'app/macos/main.mm',
            'app/tool/other.ps1', 'pubspec.yaml', 'packages/pdf_cos/pubspec.yaml',
            'packages/dart_pdf_printing/windows/plugin.cpp',
        ])['windows_app'])


PERF = tuple(PERF_SCOPES)


class PatrolAndTimingScopeTest(unittest.TestCase):
    def check(self, expected, *paths):
        """`expected` names every Patrol or timing scope that must be true."""
        for path in paths:
            with self.subTest(path=path):
                scopes = in_scope([path])
                self.assertEqual(
                    {n for n in ('e2e', *PERF) if scopes[n]}, set(expected))

    def test_docs_site_and_app_code_need_none(self):
        self.check((), 'site/privacy.html', 'doc/dev-log/x.md',
                   'app/lib/main.dart', 'app/ios/Runner/Info.plist',
                   'packages/dart_pdf_editor/README.md',
                   'packages/dart_pdf_tabs/lib/dart_pdf_tabs.dart',
                   'packages/dart_pdf_editor/test/viewer_test.dart')

    def test_rendering_code_is_timed_everywhere(self):
        self.check(('e2e', *PERF),
                   'packages/pdf_cos/lib/src/filters/flate.dart',
                   'packages/pdf_document/lib/src/page.dart',
                   'packages/pdf_graphics/lib/src/interpreter.dart',
                   'packages/dart_pdf_editor/lib/src/pdf_viewer.dart',
                   'packages/dart_pdf_editor/lib/src/tile_store.dart',
                   'packages/dart_pdf_editor/shaders/pdf_strips.frag',
                   'packages/dart_pdf_editor_flutter_gpu/lib/src/x.dart',
                   'pubspec.lock')

    def test_an_unlisted_editor_file_is_timed(self):
        self.check(('e2e', *PERF),
                   'packages/dart_pdf_editor/lib/src/brand_new.dart')

    def test_chrome_tools_and_writers_run_the_journeys_untimed(self):
        self.check(('e2e',),
                   'packages/dart_pdf_editor/lib/l10n/dart_pdf_editor_ko.arb',
                   'packages/dart_pdf_editor/lib/src/editing/editing_tools.dart',
                   'packages/dart_pdf_editor/lib/src/shell_chrome.dart',
                   'packages/dart_pdf_editor/lib/src/split_dialog.dart',
                   'packages/dart_pdf_editor/lib/src/comparison/x.dart',
                   'packages/dart_pdf_editor/example/lib/main.dart',
                   'packages/pdf_document/lib/src/editor.dart',
                   'packages/pdf_document/lib/src/form_editor.dart',
                   'packages/pdf_cos/lib/src/crypto/cms.dart',
                   'packages/pdf_cos/pubspec.yaml', 'app/pubspec.yaml')

    def test_the_browser_timings_also_drive_the_editor_view(self):
        self.check(('e2e', 'web_perf'),
                   'packages/dart_pdf_editor/lib/src/pdf_editor_view.dart',
                   'packages/dart_pdf_editor/lib/src/editing/'
                   'editing_thumbnails.dart')

    def test_each_workflow_and_its_own_scripts(self):
        self.check(('gpu_perf',), '.github/workflows/ci.yml',
                   'packages/dart_pdf_editor_flutter_gpu/test/x_test.dart')
        self.check(('e2e', 'native_perf'), '.github/workflows/patrol-e2e.yml',
                   'tool/run_ios_patrol_ci.sh')
        self.check(('web_perf',), '.github/workflows/preview-demo-web.yml')

    def test_listed_files_exist(self):
        # A renamed file must not silently leave the untimed list.
        root = Path(__file__).resolve().parent.parent
        for path in ('packages/dart_pdf_editor/lib/src/pdf_editor_view.dart',
                     'packages/dart_pdf_editor/lib/src/pdf_reader.dart',
                     'packages/dart_pdf_editor/lib/src/pdf_reflow_view.dart',
                     'packages/dart_pdf_editor/lib/src/editing',
                     'packages/pdf_document/lib/src/editor.dart',
                     'packages/pdf_cos/lib/src/crypto',
                     'packages/dart_pdf_editor/example/patrol_test'):
            with self.subTest(path=path):
                self.assertTrue((root / path).exists())

    def test_scope_names_do_not_collide(self):
        self.assertFalse(set(SCOPES) & set(PERF_SCOPES))


if __name__ == '__main__':
    unittest.main()
