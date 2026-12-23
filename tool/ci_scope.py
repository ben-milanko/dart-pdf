#!/usr/bin/env python3
"""Decide which expensive CI jobs a pull request can affect.

Reads changed paths (one per line) on stdin and prints `name=true|false` lines
for $GITHUB_OUTPUT. A job is in scope when a path belongs to the code it tests,
to a package that code depends on, or to the job's own definition. Markdown is
never in scope: neither job reads it.
"""

import re
import sys

# What both jobs build: the packages they share, and every pubspec, because
# `flutter pub get` resolves the whole workspace.
_SHARED = [
    r'^packages/(pdf_cos|pdf_document|pdf_graphics|dart_pdf_editor)/',
    r'^packages/(dart_pdf_editor_assets|pdf_test_fixtures)/',
    r'(^|/)pubspec(_overrides)?\.(yaml|lock)$',
    r'^\.github/workflows/ci\.yml$',
    r'^\.fvmrc$',
    r'^tool/ci_scope\.py$',
]

SCOPES = {
    # flutter-gpu-smoke, which also runs the macOS snapshot clipboard test.
    'gpu': _SHARED + [
        r'^packages/dart_pdf_editor_flutter_gpu/',
        r'^test_corpora/',
        r'^tool/(gpu_corpus_summary|patrol_perf_summary)\.dart$',
        r'^app/macos/Runner/SnapshotClipboard\.swift$',
        r'^app/tool/test_snapshot_clipboard\.swift$',
    ],
    # Print plugin / macos, windows and linux.
    'print': _SHARED + [
        r'^packages/dart_pdf_printing/',
        r'^tool/test_print_plugin\.sh$',
        r'^\.github/scripts/flutter-unzip\.sh$',
    ],
}


def in_scope(paths):
    paths = [p for p in paths if p and not p.endswith('.md')]
    return {
        name: any(re.search(pattern, p) for pattern in patterns for p in paths)
        for name, patterns in SCOPES.items()
    }


if __name__ == '__main__':
    for scope, needed in in_scope(sys.stdin.read().splitlines()).items():
        print(f'{scope}={str(needed).lower()}')
