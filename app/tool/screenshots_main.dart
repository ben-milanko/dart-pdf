// Self-driving build of the DartPDF app, used only to capture device
// screenshots of the real app: signing a lease, filling in a tax form and so
// on, over made-up documents (screenshots_documents.dart). It steps through a
// fixed list of scenes, holding each one still and printing a marker line the
// host capture tool watches for:
//
//   @@SHOT@@ <name>     a scene is settled and on screen - grab it now
//   @@SHOT_DONE@@       all scenes done - the host can quit `flutter run`
//
// tool/screenshots.sh (shared with the example) drives it; or run by hand
// once a device is booted:
//
//   fvm flutter run -d <device> -t tool/screenshots_main.dart
//
// It mirrors the real app shell (app/lib/app.dart) - a prefs-driven MaterialApp
// around EditorScreen - but starts from an isolated, empty preferences store so a
// developer's real saved settings never bleed into a marketing shot.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_tabs/dart_pdf_tabs.dart' show DocumentTabIconTheme;
import 'package:dart_pdf_editor_assets/dart_pdf_editor_assets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dart_pdf_editor_app/app.dart'
    show materialThemeMode, editorTheme;
import 'package:dart_pdf_editor_app/editor_screen.dart';
import 'package:dart_pdf_editor_app/keyboard_availability.dart';
import 'package:dart_pdf_editor_app/l10n/app_delegates.dart';
import 'package:dart_pdf_editor_app/l10n/app_localizations.dart';
import 'package:dart_pdf_editor_app/window_support.dart';
import 'package:dart_pdf_editor_app/windows_file_dialogs.dart';

import 'screenshots_documents.dart';

/// Milliseconds each scene is held on screen after its marker, giving the
/// host time to capture. Overridable: `--dart-define=SHOT_HOLD_MS=4000`.
const _holdMs = int.fromEnvironment('SHOT_HOLD_MS', defaultValue: 2600);
final _captureKey = GlobalKey();
final _signalDir = _desktopSignalDir();

String? _desktopSignalDir() {
  if (kIsWeb || !(Platform.isWindows || Platform.isMacOS)) return null;
  final path = Platform.environment['DARTPDF_SHOT_SIGNAL_DIR'];
  if (Platform.isMacOS && path == 'auto') {
    // Let the sandbox choose a writable location and tell the host where
    // to exchange signals and collect the PNGs.
    final dir = Directory.systemTemp.createTempSync('dartpdf-shots-');
    stdout.writeln('@@SHOT_DIR@@ ${dir.path}');
    return dir.path;
  }
  return path;
}

const _desktopSize = Size(1440, 1040);
const _captureRatio = 2.0;

Future<void> main() async {
  enableDartPdfWindowing();
  WidgetsFlutterBinding.ensureInitialized();
  WindowsFileDialogs.installIfNeeded();
  registerBundledEditorAssets();
  // Clean slate: ignore whatever the developer has persisted locally so the
  // scenes are deterministic (default panels, light theme to start). This is a
  // screenshot harness, so the test-only seeding API is the right tool.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues(<String, Object>{});
  runDartPdfApp(const AppScreenshots());
}

// Desktop CI acknowledges each native capture before the app changes scene.
// Other platforms retain the existing stdout-marker/hold-time protocol.
Future<void> _holdScene(String name) async {
  final signalDir = _signalDir;
  if (signalDir == null) {
    await Future<void>.delayed(Duration(milliseconds: _holdMs));
    return;
  }
  await File('$signalDir/$name.ready').writeAsString(name, flush: true);
  final request = File('$signalDir/$name.capture');
  final deadline = DateTime.now().add(const Duration(seconds: 90));
  while (!await request.exists()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Host did not capture $name');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  // Read the native engine's app surface before the preview scale. This
  // excludes window chrome and works even without a capturable monitor.
  await WidgetsBinding.instance.endOfFrame;
  await Future<void>.delayed(const Duration(seconds: 3));
  final boundary =
      _captureKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: _captureRatio);
  try {
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final output = Platform.isMacOS
        ? signalDir
        : Platform.environment['DARTPDF_SHOT_OUTPUT_DIR']!;
    await File('$output/$name.png').writeAsBytes(
      png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      flush: true,
    );
  } finally {
    image.dispose();
  }
  await File('$signalDir/$name.captured').writeAsString(name, flush: true);
}

class AppScreenshots extends StatefulWidget {
  const AppScreenshots({super.key});

  @override
  State<AppScreenshots> createState() => _AppScreenshotsState();
}

/// One store screenshot: a document, how the app shows it, and what has been
/// done to it. [arrange] edits through the app's own session, so what is on
/// screen is what the app draws after a user does the same.
class _Scene {
  const _Scene(
    this.name, {
    required this.title,
    required this.document,
    this.arrange,
    this.theme = PdfThemePreference.light,
    this.viewMode = PdfViewMode.pages,
  });

  final String name;
  final String title;
  final Uint8List Function() document;
  final Future<void> Function(PdfEditingController session)? arrange;
  final PdfThemePreference theme;
  final PdfViewMode viewMode;
}

const _blue = Color(0xFF1A3E8C);
const _red = Color(0xFFD03B2F);

// The file names are the store order. The captions for each are in
// compose_marketing.dart and doc/screenshots/captions/.
final _scenes = <_Scene>[
  const _Scene('01-free',
      title: 'Lease.pdf', document: buildLease, arrange: _signed),
  const _Scene('02-private',
      title: 'Test results.pdf',
      document: buildTestResults,
      arrange: _annotatedResults),
  const _Scene('03-sign',
      title: 'Lease.pdf', document: buildLease, arrange: _signing),
  const _Scene('04-fill',
      title: 'Tax return.pdf', document: buildTaxForm, arrange: _filled),
  const _Scene('05-redact',
      title: 'Bank statement.pdf',
      document: buildBankStatement,
      arrange: _redacted),
  const _Scene('06-merge',
      title: 'Lease and report.pdf',
      document: buildLease,
      arrange: _merged,
      viewMode: PdfViewMode.pageGrid),
  const _Scene('07-markup',
      title: 'Floor plan.pdf', document: buildFloorPlan, arrange: _markedUp),
  const _Scene('08-dark',
      title: 'Lease.pdf',
      document: buildLease,
      arrange: _signed,
      theme: PdfThemePreference.dark),
];

Future<void> _signed(PdfEditingController session) async {
  _placeSignature(session);
  session
    ..preferences.fontSize = 14
    ..color = _blue
    ..addFreeText(0, ShotLayout.leaseDate, '12 January 2027')
    ..selectAnnotationSlots(const []);
}

/// Signed and still selected, with its handles, as it is just after placing.
Future<void> _signing(PdfEditingController session) async {
  await _signed(session);
  session
    ..tool = PdfEditTool.select
    ..selectAnnotation(0, 0);
}

void _placeSignature(PdfEditingController session) {
  final strokes = [
    for (final stroke in signatureStrokes())
      [for (final (x, y) in stroke) Offset(x, y)],
  ];
  session
    ..addSavedSignature(PdfInkSignature.fromPad(
        strokes, [for (final _ in strokes) null], _blue)!)
    ..placeSignature(
        0, ShotLayout.leaseSignature.x, ShotLayout.leaseSignature.y);
}

Future<void> _annotatedResults(PdfEditingController session) async {
  session
    ..color = const Color(0xFFFFD23F)
    ..addMarkup(PdfMarkupKind.highlight, {
      0: const [PdfRect(70, 445, 440, 463)],
    })
    ..color = _red
    ..addNote(0, 520, 470, 'Ask about supplements')
    ..selectAnnotationSlots(const []);
}

Future<void> _filled(PdfEditingController session) async {
  for (final (name, value) in taxFormAnswers) {
    session.setFormFieldText(name, value);
  }
  taxFormTicks.forEach(session.toggleFormCheckBox);
}

Future<void> _redacted(PdfEditingController session) async {
  for (final rect in ShotLayout.statementRedactions) {
    session.addRedaction(0, rect);
  }
  session.applyRedactions();
}

Future<void> _merged(PdfEditingController session) async =>
    session.insertPagesFromBytes(buildConditionReport());

Future<void> _markedUp(PdfEditingController session) async {
  session
    ..color = const Color(0xFFFFD23F)
    ..addMarkup(PdfMarkupKind.highlight, {
      0: const [PdfRect(70, 150, 296, 168)],
    })
    ..preferences.strokeWidth = 2.5
    ..color = _red
    ..addEllipse(0, const PdfRect(436, 290, 516, 414))
    ..preferences.fontSize = 14
    ..preferences.textFillColor = const Color(0xFFFFFFFF)
    ..preferences.textAlign = PdfTextAlign.center
    ..preferences.textVerticalAlign = PdfTextVerticalAlign.center
    ..preferences.textBorderColor = _red
    ..addCallout(0, const PdfRect(382, 152, 540, 184), 'Tap drips. Fix first.',
        (476, 288))
    ..preferences.textFillColor = null
    ..preferences.textBorderColor = null
    ..preferences.textAlign = PdfTextAlign.left
    ..preferences.textVerticalAlign = PdfTextVerticalAlign.top
    ..color = _blue
    ..addStamp(0, const PdfRect(392, 700, 540, 744), 'REVIEWED')
    ..selectAnnotationSlots(const []);
}

class _AppScreenshotsState extends State<AppScreenshots> {
  // Fit the first page with the same panel layout as every later scene.
  // Hiding thumbnails after the initial fit can crop the signature label.
  final _prefs = PdfEditingPreferences()..showThumbnailSidebar = false;

  _Scene _scene = _scenes.first;

  /// The scene's document as the editor opened it. Built once per scene: a
  /// new instance would make the editor open it again.
  late var _document = (bytes: _scene.document(), title: _scene.title);

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  @override
  void dispose() {
    _prefs.dispose();
    super.dispose();
  }

  Future<void> _settle({bool heavy = false}) async {
    for (var i = 0; i < 3; i++) {
      await WidgetsBinding.instance.endOfFrame;
    }
    await Future<void>.delayed(Duration(milliseconds: heavy ? 2400 : 1300));
  }

  Future<void> _run() async {
    // Let the first frame, the preferences load, and the document open + render.
    await Future<void>.delayed(const Duration(milliseconds: 2000));
    for (final scene in _scenes) {
      // Set the prefs first, THEN rebuild the editor under a per-scene key: it
      // reads the panels and the view mode once, at init.
      _prefs
        ..themePreference = scene.theme
        ..viewMode = scene.viewMode
        ..thumbnailViewTileWidth = _isWide ? 230 : null;
      if (mounted) {
        setState(() {
          _scene = scene;
          _document = (bytes: scene.document(), title: scene.title);
        });
      }
      await _settle();
      await scene.arrange?.call(_session);
      if (scene.viewMode == PdfViewMode.pages) {
        // Tool selection can change the ribbon height. Wait for the final
        // viewport before fitting, including on the already-open first tab.
        await _settle();
        await _fitFirstPage();
      }
      await _settle(heavy: true);
      debugPrint('@@SHOT@@ ${scene.name}');
      await _holdScene(scene.name);
    }
    debugPrint('@@SHOT_DONE@@');
  }

  Future<void> _fitFirstPage() async {
    final editor = _editor;
    final viewer = editor.viewerController!;
    final page = editor.controller!.pageAt(0).cropBox;
    Size? viewport;
    void visit(Element element) {
      final widget = element.widget;
      if (widget is PdfViewer && widget.controller == viewer) {
        viewport = element.size;
      } else if (viewport == null) {
        element.visitChildren(visit);
      }
    }

    context.visitChildElements(visit);
    final size = viewport ?? (throw StateError('no viewer on screen'));
    viewer
        .setZoom(math.min(size.width / page.width, size.height / page.height));
    // Zoom preserves the previous focal point until the next layout.
    await WidgetsBinding.instance.endOfFrame;
    viewer.jumpToNormalized(0);
  }

  bool get _isWide {
    final size = _signalDir != null ? _desktopSize : MediaQuery.sizeOf(context);
    return size.width > size.height;
  }

  /// The open tab's edit session.
  PdfEditingController get _session => _editor.controller!;

  PdfEditorView get _editor {
    PdfEditorView? found;
    void visit(Element e) {
      final w = e.widget;
      if (w is PdfEditorView && w.controller != null) found ??= w;
      if (found == null) e.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return found ?? (throw StateError('no editor on screen'));
  }

  @override
  Widget build(BuildContext context) {
    // ListenableBuilder mirrors app/lib/app.dart so the MaterialApp re-themes
    // the instant a scene flips the persisted theme mode. The editor is keyed
    // per scene so each one re-reads its panel-visibility prefs at init (and the
    // document reopens fresh, landing on page 1).
    final app = IgnorePointer(
      child: ListenableBuilder(
        listenable: _prefs,
        builder: (context, _) => MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'DartPDF',
          builder: (context, child) => KeyboardAvailability(
              child: DocumentTabIconTheme(builder: PdfIcon.new, child: child!)),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          theme: editorTheme(Brightness.light),
          darkTheme: editorTheme(Brightness.dark),
          themeMode: materialThemeMode(_prefs.themePreference),
          home: EditorScreen(
            key: ObjectKey(_document.bytes),
            prefs: _prefs,
            initialDocument: _document,
            ownsApplicationSession: false,
          ),
        ),
      ),
    );
    if (_signalDir == null) return app;

    // The hosted desktop can be smaller than the intended window. Scale only
    // the preview, keeping the capture layer and the editor's layout intact.
    return FittedBox(
      child: RepaintBoundary(
        key: _captureKey,
        child: SizedBox.fromSize(
          size: _desktopSize,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              size: _desktopSize,
              devicePixelRatio: _captureRatio,
              padding: EdgeInsets.zero,
              viewPadding: EdgeInsets.zero,
              viewInsets: EdgeInsets.zero,
            ),
            child: app,
          ),
        ),
      ),
    );
  }
}
