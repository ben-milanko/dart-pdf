import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart'
    as fs;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dart_pdf_editor_app/document_tab.dart';
import 'package:dart_pdf_editor_app/editor_screen.dart';
import 'package:dart_pdf_editor_app/incoming_file.dart';
import 'package:dart_pdf_editor_app/ocr.dart';
import 'package:dart_pdf_editor_app/recent_thumbnails.dart';
import 'package:dart_pdf_editor_app/recents.dart';
import 'package:dart_pdf_editor_app/session_store.dart';
import 'package:dart_pdf_editor_app/unsaved_changes.dart';
import 'package:dart_pdf_editor_app/welcome_screen.dart';

import 'test_finders.dart';

class _FakeFileSelector extends fs.FileSelectorPlatform {
  _FakeFileSelector(this.files);

  final List<fs.XFile> files;
  bool openedMultiple = false;

  @override
  Future<List<fs.XFile>> openFiles({
    List<fs.XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    openedMultiple = true;
    return files;
  }
}

/// A picked file on a slow network share: its size and bytes arrive only when
/// the test releases [gate].
class _StalledXFile extends fs.XFile {
  _StalledXFile(super.path, this.gate);

  final Completer<void> gate;

  @override
  Future<int> length() async {
    await gate.future;
    return super.length();
  }

  @override
  Future<Uint8List> readAsBytes() async {
    await gate.future;
    return super.readAsBytes();
  }
}

class _DelayedRecoveryStore extends InMemoryUnsavedChangesStore {
  final gate = Completer<List<UnsavedRecord>>();

  /// What the store really holds, for completing [gate] with.
  Future<List<UnsavedRecord>> records() => super.list();

  @override
  Future<List<UnsavedRecord>> list() => gate.future;
}

/// An OCR job the last run left unfinished, which recovery completes once the
/// test releases [gate].
class _ResumedOcr extends OnDeviceOcr {
  final gate = Completer<void>();

  @override
  Future<void> recover(
    BuildContext context, {
    required void Function(String) onToast,
    required void Function(Uint8List, String) onComplete,
    bool Function()? automaticEnabled,
  }) async {
    await gate.future;
    onComplete(Uint8List.fromList(buildClassicPdf()), 'scan.pdf');
  }
}

void main() {
  late PdfEditingPreferences prefs;
  late Directory tempDir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    prefs = PdfEditingPreferences();
    tempDir = Directory.systemTemp.createTempSync('dartpdf_session_test');
  });

  tearDown(() {
    prefs.dispose();
    tempDir.deleteSync(recursive: true);
  });

  // Writes a real PDF on disk so restore can read it back through the same
  // path-based opener the desktop file pickers use.
  String seedFile(String name) {
    final path = '${tempDir.path}/$name';
    File(path).writeAsBytesSync(Uint8List.fromList(buildClassicPdf()));
    return path;
  }

  void seedSession(List<({String title, String path})> docs) {
    SharedPreferences.setMockInitialValues({
      'dart_pdf_editor_app.session': jsonEncode([
        for (final d in docs) {'t': d.title, 'p': d.path}
      ]),
    });
  }

  // A mobile pick has no durable path; the session tracks its private byte
  // snapshot ('c') instead. Reuse a real on-disk file as that snapshot so
  // restore can read it back through the same path-based opener.
  void seedCacheSession(List<({String title, String cachePath})> docs) {
    SharedPreferences.setMockInitialValues({
      'dart_pdf_editor_app.session': jsonEncode([
        for (final d in docs) {'t': d.title, 'p': '', 'c': d.cachePath}
      ]),
    });
  }

  Finder tabTitle(String name) => find.descendant(
        of: find.byKey(const ValueKey('tab-strip')),
        matching: findMiddleEllipsisText(name),
      );

  // The editor never settles (it keeps rasterizing), and restore performs real
  // file I/O - which only progresses under runAsync. Pump a handful of real
  // frames so each read can complete and swap its loading placeholder.
  Future<void> pumpEditor(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: EditorScreen(prefs: prefs)));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();
  }

  // Real frames: restore and the progressive opener both do file I/O, which
  // only progresses under runAsync.
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  // Hands the app a file the way a native runner does - the macOS
  // `application(_:open:)` payload is a path (plus a security bookmark), no
  // bytes. Call inside runAsync.
  Future<void> deliverOpenFile(WidgetTester tester,
      {required String name, required String path}) async {
    const codec = StandardMethodCodec();
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      IncomingFileService.channelName,
      codec.encodeMethodCall(MethodCall('openFile', {
        'name': name,
        'path': path,
      })),
      (_) {},
    );
  }

  testWidgets('re-opens the documents from the last session on startup',
      (tester) async {
    final a = seedFile('a.pdf');
    final b = seedFile('b.pdf');
    seedSession([(title: 'a.pdf', path: a), (title: 'b.pdf', path: b)]);

    await pumpEditor(tester);

    expect(tabTitle('a.pdf'), findsOneWidget);
    expect(tabTitle('b.pdf'), findsOneWidget);
  });

  testWidgets('does not start recent thumbnails during transient restore frame',
      (tester) async {
    final restored = seedFile('restored.pdf');
    final recent = seedFile('recent.pdf');
    SharedPreferences.setMockInitialValues({
      'dart_pdf_editor_app.session': jsonEncode([
        {'t': 'restored.pdf', 'p': restored}
      ]),
      'dart_pdf_editor_app.recents': jsonEncode([
        {
          't': 'recent.pdf',
          'p': recent,
          'o': DateTime.now().millisecondsSinceEpoch,
        }
      ]),
    });
    final recovery = _DelayedRecoveryStore();

    await tester.pumpWidget(MaterialApp(
      home: EditorScreen(prefs: prefs, unsavedChangesStore: recovery),
    ));
    await tester.pump();

    // Recents may already be visible, but their expensive renderer stays
    // detached until session restore has decided there is no document to show.
    final welcome = tester.widget<WelcomeScreen>(find.byType(WelcomeScreen));
    expect(welcome.thumbnails, isNull);

    recovery.gate.complete(const []);
    await tester.runAsync(() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();

    expect(find.byType(WelcomeScreen), findsNothing);
    expect(tabTitle('restored.pdf'), findsOneWidget);
  });

  testWidgets('restores a mobile document from its private snapshot',
      (tester) async {
    // No reusable path (mobile), only a cached copy of the bytes.
    final snapshot = seedFile('snapshot.pdf');
    seedCacheSession([(title: 'shared.pdf', cachePath: snapshot)]);

    await pumpEditor(tester);

    expect(tabTitle('shared.pdf'), findsOneWidget);
  });

  testWidgets('drops a session document whose file is gone, no error tab',
      (tester) async {
    seedSession([(title: 'missing.pdf', path: '${tempDir.path}/missing.pdf')]);

    await pumpEditor(tester);

    // Nothing opened - we land back on the welcome screen, no error placeholder.
    expect(tabTitle('missing.pdf'), findsNothing);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('welcome-open-pdf')),
            matching: find.text('Open a PDF')),
        findsOneWidget);
  });

  testWidgets('skips restore when launched to open a specific document',
      (tester) async {
    final a = seedFile('a.pdf');
    seedSession([(title: 'a.pdf', path: a)]);

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: EditorScreen(
          prefs: prefs,
          initialDocument: (
            bytes: Uint8List.fromList(buildClassicPdf()),
            title: 'launched.pdf',
          ),
        ),
      ));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();

    expect(tabTitle('launched.pdf'), findsOneWidget);
    expect(tabTitle('a.pdf'), findsNothing);
  });

  testWidgets('records the open documents so the next launch can restore them',
      (tester) async {
    // Start with no prior session, then open a file-backed document the way the
    // OS hands one over. The open set should be persisted for next time.
    final path = '${tempDir.path}/opened.pdf';
    await pumpEditor(tester); // empty session: enables persistence

    const codec = StandardMethodCodec();
    final message = codec.encodeMethodCall(MethodCall('openFile', {
      'name': 'opened.pdf',
      'bytes': buildClassicPdf(),
      'path': path,
      'bookmark': 'bookmark-data',
    }));
    await tester.runAsync(() async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        IncomingFileService.channelName,
        message,
        (_) {},
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();

    expect(tabTitle('opened.pdf'), findsOneWidget);
    final persisted = await SessionStore().load();
    expect(persisted.map((d) => d.path), [path]);
    expect(persisted.map((d) => d.bookmark), ['bookmark-data']);
  });

  testWidgets('Open button opens every PDF selected in the picker',
      (tester) async {
    final a = seedFile('picker-a.pdf');
    final b = seedFile('picker-b.pdf');
    await pumpEditor(tester);

    final original = fs.FileSelectorPlatform.instance;
    final fake = _FakeFileSelector([fs.XFile(a), fs.XFile(b)]);
    fs.FileSelectorPlatform.instance = fake;
    addTearDown(() => fs.FileSelectorPlatform.instance = original);

    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('welcome-open-pdf')),
        matching: find.text('Open a PDF')));
    await tester.runAsync(() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();

    expect(fake.openedMultiple, isTrue);
    expect(tabTitle('picker-a.pdf'), findsOneWidget);
    expect(tabTitle('picker-b.pdf'), findsOneWidget);
  });

  testWidgets(
      'a multi-file pick shows every placeholder before any file is read',
      (tester) async {
    final a = seedFile('slow-a.pdf');
    final b = seedFile('slow-b.pdf');
    await pumpEditor(tester);

    final gate = Completer<void>();
    final original = fs.FileSelectorPlatform.instance;
    fs.FileSelectorPlatform.instance =
        _FakeFileSelector([_StalledXFile(a, gate), _StalledXFile(b, gate)]);
    addTearDown(() => fs.FileSelectorPlatform.instance = original);

    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('welcome-open-pdf')),
        matching: find.text('Open a PDF')));
    // Real frames: the picker plumbing hops through platform channels.
    await tester.runAsync(() => pumpFrames(tester));
    await tester.pump();

    // Nothing has been read yet, but the welcome screen is gone and both
    // documents already have a tab.
    expect(find.byType(WelcomeScreen), findsNothing);
    expect(tabTitle('slow-a.pdf'), findsOneWidget);
    expect(tabTitle('slow-b.pdf'), findsOneWidget);

    await tester.runAsync(() async {
      gate.complete();
      await pumpFrames(tester);
    });
    await tester.pump();

    expect(find.textContaining('Could not open'), findsNothing);
    expect(tabTitle('slow-a.pdf'), findsOneWidget);
    expect(tabTitle('slow-b.pdf'), findsOneWidget);
  });

  testWidgets('an unopened restored tab shows its stored thumbnail',
      (tester) async {
    final a = seedFile('a.pdf');
    final b = seedFile('b.pdf');
    seedSession([(title: 'a.pdf', path: a), (title: 'b.pdf', path: b)]);
    // The device store already holds a.pdf's first page from an earlier
    // launch (a 1x1 PNG stands in for it); nothing is read from the source.
    final stored = <String, Uint8List>{};
    final thumbnails = RecentThumbnailCache(
      readBytes: (path, {bookmark}) async => fail('must not read $path'),
      readStored: (key) async => stored[key],
      writeStored: (key, bytes) async => stored[key] = bytes,
      pruneStored: (_) async {},
    );
    addTearDown(thumbnails.dispose);
    await tester.runAsync(() => thumbnails.put(
        RecentFile(title: 'a.pdf', path: a, openedAt: 0),
        RecentThumbnail(pngBytes: _onePixelPng, aspectRatio: 0.75)));

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
          home: EditorScreen(prefs: prefs, recentThumbnails: thumbnails)));
      await pumpFrames(tester);
    });
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('desktop-tabs-button')));
    await tester.runAsync(() => pumpFrames(tester));
    await tester.pump();

    final tile = find.ancestor(
      of: find.descendant(
        of: find.byKey(const ValueKey('desktop-tabs-grid')),
        matching: findMiddleEllipsisText('a.pdf'),
      ),
      matching: find.byKey(const ValueKey('mobile-tab-tile')),
    );
    expect(tile, findsOneWidget);
    final image = find.descendant(
      of: tile,
      matching: find.byKey(const ValueKey('mobile-tab-preview-image')),
    );
    expect(image, findsOneWidget);
    expect(tester.widget<Image>(image).image, isA<MemoryImage>());
    // No generic "PDF" placeholder for the unopened tab.
    expect(find.descendant(of: tile, matching: find.text('PDF')), findsNothing);
  });

  testWidgets('a restored tab left unparsed opens when it is activated',
      (tester) async {
    // Two-document session: the last restored tab is active and parsed; the
    // first is deferred (its bytes held, not yet opened). Activating it must
    // materialize a working editor - proving deferral doesn't strand a tab.
    final a = seedFile('a.pdf');
    final b = seedFile('b.pdf');
    seedSession([(title: 'a.pdf', path: a), (title: 'b.pdf', path: b)]);

    await pumpEditor(tester);
    expect(tabTitle('a.pdf'), findsOneWidget);
    expect(tabTitle('b.pdf'), findsOneWidget);

    // Switch to the deferred tab; it should parse on demand, not error out.
    await tester.runAsync(() async {
      await tester.tap(tabTitle('a.pdf'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();

    expect(find.textContaining('Could not open'), findsNothing);
    expect(tabTitle('a.pdf'), findsOneWidget);
    expect(find.byType(PdfEditorView), findsOneWidget);
  });

  testWidgets('an OS file-open beats session restore to the end of the strip',
      (tester) async {
    final a = seedFile('a.pdf');
    final b = seedFile('b.pdf');
    seedSession([(title: 'a.pdf', path: a), (title: 'b.pdf', path: b)]);
    final clicked = seedFile('clicked.pdf');
    // Hold restore at its first await so the OS file-open lands first. That is
    // the macOS "open with" shape: the runner builds its payload off the
    // AppKit thread and pushes it whenever it is ready, which can be before
    // the stored session has even been read back.
    final recovery = _DelayedRecoveryStore();

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: EditorScreen(prefs: prefs, unsavedChangesStore: recovery),
      ));
      await tester.pump();
      await deliverOpenFile(tester, name: 'clicked.pdf', path: clicked);
      await pumpFrames(tester);
      recovery.gate.complete(const []);
      await pumpFrames(tester);
    });
    await tester.pump();

    expect(tabTitle('a.pdf'), findsOneWidget);
    expect(tabTitle('b.pdf'), findsOneWidget);
    // The restored session slots in ahead of the clicked document, which keeps
    // the end of the strip...
    expect(tester.getCenter(tabTitle('a.pdf')).dx,
        lessThan(tester.getCenter(tabTitle('b.pdf')).dx));
    expect(tester.getCenter(tabTitle('b.pdf')).dx,
        lessThan(tester.getCenter(tabTitle('clicked.pdf')).dx));
    // ...and stays the document on screen.
    expect(
        tester
            .widget<MiddleEllipsisText>(tabTitle('clicked.pdf'))
            .style
            ?.fontWeight,
        FontWeight.w600);
    expect(
        tester.widget<MiddleEllipsisText>(tabTitle('b.pdf')).style?.fontWeight,
        FontWeight.normal);
  });

  testWidgets('an OS file-open of an already-restored document moves it last',
      (tester) async {
    final a = seedFile('a.pdf');
    final b = seedFile('b.pdf');
    seedSession([(title: 'a.pdf', path: a), (title: 'b.pdf', path: b)]);

    // Restore runs to completion first, then the OS hands over one of the very
    // files it just restored. Focusing it in place would leave it buried
    // mid-strip - the same double-click has to land the same way whichever
    // side wins the race.
    await pumpEditor(tester);
    await tester.runAsync(() async {
      await deliverOpenFile(tester, name: 'a.pdf', path: a);
      await pumpFrames(tester);
    });
    await tester.pump();

    expect(find.byTooltip('Close tab'), findsNWidgets(2)); // no duplicate tab
    expect(tester.getCenter(tabTitle('b.pdf')).dx,
        lessThan(tester.getCenter(tabTitle('a.pdf')).dx));
    expect(
        tester.widget<MiddleEllipsisText>(tabTitle('a.pdf')).style?.fontWeight,
        FontWeight.w600);
  });

  // A store holding one document whose edits a previous run lost, exactly as
  // a crash mid-edit leaves it.
  Future<T> withLostWork<T extends InMemoryUnsavedChangesStore>(
      T store, String originPath) async {
    final tab = DocumentTab.document(
      title: 'unsaved.pdf',
      bytes: Uint8List.fromList(buildClassicPdf()),
      preferences: prefs,
      originPath: originPath,
    );
    expect(tab.session!.addBookmark('work in progress'), isTrue);
    await store.write(
      UnsavedRecord(
        id: 'lost-1',
        title: 'unsaved.pdf',
        length: tab.session!.bytes.length,
        originPath: originPath,
        savedLength: tab.savedLength,
      ),
      tab.session!.bytes,
    );
    tab.dispose();
    return store;
  }

  FontWeight? weightOf(WidgetTester tester, String title) =>
      tester.widget<MiddleEllipsisText>(tabTitle(title)).style?.fontWeight;

  for (final osFirst in [true, false]) {
    testWidgets(
        'recovered unsaved work does not take focus from an OS file-open '
        '(${osFirst ? 'file arrives first' : 'recovery finishes first'})',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final unsaved = seedFile('unsaved.pdf');
      final clicked = seedFile('clicked.pdf');
      final recovery = _DelayedRecoveryStore();
      await withLostWork(recovery, unsaved);

      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          home: EditorScreen(prefs: prefs, unsavedChangesStore: recovery),
        ));
        await tester.pump();
        if (osFirst) {
          await deliverOpenFile(tester, name: 'clicked.pdf', path: clicked);
          await pumpFrames(tester);
          recovery.gate.complete(recovery.records());
          await pumpFrames(tester);
        } else {
          recovery.gate.complete(recovery.records());
          await pumpFrames(tester);
          await deliverOpenFile(tester, name: 'clicked.pdf', path: clicked);
          await pumpFrames(tester);
        }
      });
      await tester.pump();
      debugDefaultTargetPlatformOverride = null;

      expect(tabTitle('unsaved.pdf'), findsOneWidget);
      expect(tabTitle('clicked.pdf'), findsOneWidget);
      expect(weightOf(tester, 'clicked.pdf'), FontWeight.w600);
      expect(weightOf(tester, 'unsaved.pdf'), FontWeight.normal);
    });
  }

  // Windows: the double-clicked file is on the command line *and* answered by
  // `getInitialFiles`, which the runner holds back ~500 ms for other processes
  // of a multi-file launch to forward theirs.
  for (final withSession in [false, true]) {
    testWidgets(
        'Windows: recovered unsaved work does not take focus from the '
        'double-clicked file${withSession ? ' (with a stored session)' : ''}',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final unsaved = seedFile('unsaved.pdf');
      final other = seedFile('other.pdf');
      final clicked = seedFile('clicked.pdf');
      if (withSession) {
        seedSession([
          (title: 'unsaved.pdf', path: unsaved),
          (title: 'other.pdf', path: other),
        ]);
      }
      final store = await withLostWork(InMemoryUnsavedChangesStore(), unsaved);
      final initial = Completer<Object?>();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(IncomingFileService.channelName), (call) async {
        if (call.method == 'getInitialFiles') return initial.future;
        return null;
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          home: EditorScreen(
            prefs: prefs,
            unsavedChangesStore: store,
            launchArgs: [clicked],
          ),
        ));
        await pumpFrames(tester);
        initial.complete([
          {'name': 'clicked.pdf', 'path': clicked}
        ]);
        await pumpFrames(tester);
        await pumpFrames(tester);
      });
      await tester.pump();
      debugDefaultTargetPlatformOverride = null;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(IncomingFileService.channelName), null);

      expect(tabTitle('unsaved.pdf'), findsOneWidget);
      expect(tabTitle('clicked.pdf'), findsOneWidget);
      expect(weightOf(tester, 'clicked.pdf'), FontWeight.w600);
      expect(weightOf(tester, 'unsaved.pdf'), FontWeight.normal);
    });
  }

  testWidgets('a resumed OCR job opens its result behind the clicked file',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final clicked = seedFile('clicked.pdf');
    final ocr = _ResumedOcr();

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: EditorScreen(prefs: prefs, ocr: ocr, launchArgs: [clicked]),
      ));
      await pumpFrames(tester);
      await deliverOpenFile(tester, name: 'clicked.pdf', path: clicked);
      await pumpFrames(tester);
      // The job finishes while the user is already reading their file.
      ocr.gate.complete();
      await pumpFrames(tester);
    });
    await tester.pump();
    debugDefaultTargetPlatformOverride = null;

    final resultTab = find.descendant(
        of: find.byKey(const ValueKey('tab-strip')),
        matching: find.byWidgetPredicate(
            (w) => w is MiddleEllipsisText && w.data.startsWith('scan')));
    expect(resultTab, findsOneWidget);
    expect(weightOf(tester, 'clicked.pdf'), FontWeight.w600);
    expect(tester.widget<MiddleEllipsisText>(resultTab).style?.fontWeight,
        FontWeight.normal);
    // In the strip after the clicked file, as a background tab.
    expect(tester.getCenter(tabTitle('clicked.pdf')).dx,
        lessThan(tester.getCenter(resultTab).dx));
  });
}

final _onePixelPng = Uint8List.fromList([
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 2, 0, 0, 0, 144, 119, 83, 222, 0, 0, 0, 12, 73, 68, 65, //
  84, 120, 156, 99, 248, 207, 192, 0, 0, 3, 1, 1, 0, 201, 254, 146, 239, 0, //
  0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130, //
]);
