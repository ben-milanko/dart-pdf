#!/usr/bin/env python3
"""Decide which expensive CI jobs and timings a pull request can affect.

Reads changed paths (one per line) on stdin and prints `name=true|false` lines
for $GITHUB_OUTPUT. A job is in scope when a path can change its result: the
code it tests, what that code depends on, or the job's own definition. Markdown
is never in scope: no job reads it.
"""

import re
import sys

# Code that a rendering or tile benchmark can time.
_RENDERING = [
    r'^packages/(pdf_cos|pdf_document|pdf_graphics|dart_pdf_editor)/lib/',
    r'^packages/dart_pdf_editor/shaders/',
    r'^packages/dart_pdf_editor_flutter_gpu/(lib|shaders|assets|hook|tool)/',
    # Versions of the packages it runs on. Release bumps change neither file.
    r'^pubspec\.(yaml|lock)$',
    r'^tool/patrol_perf_summary\.dart$',
]

# Parts of the packages above that no benchmark times: writing and signing
# files, and the editor's chrome, dialogs, tools and translations. Leave a file
# out of here when in doubt, so a new one is measured until somebody lists it.
_NOT_TIMED = [
    r'^packages/pdf_cos/lib/src/'
    r'(crypto/|(serializer|builder|updater|xref_writer|compactor)\.dart$)',
    r'^packages/pdf_document/lib/'
    r'(trust_lists\.dart$|src/trust_lists/|src/(\w+_)?editor(_\w+)?\.dart$)',
    r'^packages/dart_pdf_editor/lib/(l10n/|dart_pdf_editor\.dart$)',
    r'^packages/dart_pdf_editor/lib/src/'
    r'(comparison|design|editing|l10n|legacy)/',
    r'^packages/dart_pdf_editor/lib/src/'
    r'(pdf_editor_view|pdf_reader|pdf_reflow_view|shell_\w+|search_\w+'
    r'|\w+_dialog)\.dart$',
]

SCOPES = {
    'windows_app': [
        r'^app/(windows|native)/',
        r'^app/lib/(window_support|main)\.dart$',
        r'^app/pubspec\.yaml$',
        r'^pubspec\.lock$',
        r'^\.fvmrc$',
        r'^app/tool/windows_close_check\.ps1$',
        r'^tool/ci_scope\.py$',
        r'^\.github/workflows/ci\.yml$',
    ],
    # flutter-gpu-smoke, which also runs the macOS snapshot clipboard test.
    # It renders pages, so it builds every package under the renderer, and all
    # pubspecs count because `flutter pub get` resolves the whole workspace.
    'gpu': [
        r'^packages/(pdf_cos|pdf_document|pdf_graphics|dart_pdf_editor)/',
        r'^packages/(dart_pdf_editor_assets|pdf_test_fixtures)/',
        r'(^|/)pubspec(_overrides)?\.(yaml|lock)$',
        r'^\.github/workflows/ci\.yml$',
        r'^\.fvmrc$',
        r'^tool/ci_scope\.py$',
        r'^packages/dart_pdf_editor_flutter_gpu/',
        r'^test_corpora/',
        r'^tool/(gpu_corpus_summary|patrol_perf_summary)\.dart$',
        r'^app/macos/Runner/SnapshotClipboard\.swift$',
        r'^app/tool/test_snapshot_clipboard\.swift$',
    ],
    # Print plugin / macos, windows and linux. They build a fresh app around the
    # printing plugin and call its native side. The test never imports the
    # editor or the packages under it, so their Dart code is not in that build.
    # Their pubspecs do reach it: a dependency can add native code to every
    # host, and the Linux job proves that one still builds without libsecret.
    'print': [
        r'^packages/dart_pdf_printing/',
        r'^packages/(pdf_cos|pdf_document|pdf_graphics|dart_pdf_editor)/'
        r'pubspec\.yaml$',
        r'^tool/test_print_plugin\.sh$',
        r'^\.github/scripts/flutter-unzip\.sh$',
        r'^\.github/workflows/ci\.yml$',
    ],
    # The Patrol journeys on Android, iOS and macOS (patrol-e2e.yml). They
    # drive the example app, so only what that app is built from counts. The
    # DartPDF app is not part of it.
    'e2e': [
        r'^packages/(pdf_cos|pdf_document|pdf_graphics|dart_pdf_editor)/'
        r'(?!test/|tool/)',
        r'^packages/dart_pdf_editor_(assets|flutter_gpu|secure_storage)/'
        r'(?!test/|tool/)',
        r'^packages/(pdf_ocr_vlm|pdf_test_fixtures)/(?!test/|tool/)',
        r'(^|/)pubspec(_overrides)?\.(yaml|lock)$',
        r'^tool/(run_(android|ios)_patrol_ci\.sh|patrol_\w+\.dart)$',
        r'^tool/android_patrol_vulkan_manifest\.xml$',
        r'^\.github/workflows/patrol-e2e\.yml$',
    ],
}

# Repeated timing runs inside jobs that also test behaviour. Out of scope, the
# job skips the timings and still runs its tests.
PERF_SCOPES = {
    # The warm-up and first-tile comparison in flutter-gpu-smoke.
    'gpu_perf': [
        r'^packages/dart_pdf_editor_flutter_gpu/test/',
        r'^test_corpora/',
        r'^\.github/workflows/ci\.yml$',
    ],
    # The native tile timings on Android and iOS.
    'native_perf': [
        r'^packages/dart_pdf_editor/example/patrol_test/',
        r'^tool/run_(android|ios)_patrol_ci\.sh$',
        r'^tool/patrol_attempt_triage\.dart$',
        r'^tool/android_patrol_vulkan_manifest\.xml$',
        r'^\.github/workflows/patrol-e2e\.yml$',
    ],
    # The browser timings in the demo preview. They also drive the editor view
    # and its thumbnails.
    'web_perf': [
        r'^packages/dart_pdf_editor/lib/src/pdf_editor_view\.dart$',
        r'^packages/dart_pdf_editor/lib/src/editing/editing_thumbnail\w*\.dart$',
        r'^packages/dart_pdf_editor/example/patrol_test/',
        r'^packages/dart_pdf_editor_assets/(lib|assets)/',
        r'^\.github/workflows/preview-demo-web\.yml$',
    ],
}


def _matches(patterns, path):
    return any(re.search(pattern, path) for pattern in patterns)


def in_scope(paths):
    paths = [p for p in paths if p and not p.endswith('.md')]
    timed = any(
        _matches(_RENDERING, p) and not _matches(_NOT_TIMED, p) for p in paths)
    scopes = {
        name: any(_matches(patterns, p) for p in paths)
        for name, patterns in SCOPES.items()
    }
    for name, patterns in PERF_SCOPES.items():
        scopes[name] = timed or any(_matches(patterns, p) for p in paths)
    return scopes


if __name__ == '__main__':
    for scope, needed in in_scope(sys.stdin.read().splitlines()).items():
        print(f'{scope}={str(needed).lower()}')
