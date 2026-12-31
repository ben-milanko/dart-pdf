import 'dart:async';

// The perf_log entry, NOT the package entry: main.dart runs before the
// deferred app.dart loading unit (the splash), and importing the entry here
// would drag the whole editor stack into the initial web download that the
// deferred split exists to keep small.
import 'package:dart_pdf_editor/perf_log.dart';
import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'l10n/app_delegates.dart';
import 'l10n/app_localizations.dart';

import 'app.dart' deferred as app;
import 'app_info.dart' deferred as app_info;
import 'render_diagnostics.dart';
import 'window_support.dart';
import 'windows_file_dialogs.dart';

/// The git commit this build was compiled from, or `unknown` for a build that
/// did not pass one. Supplied by the build scripts as
/// `--dart-define=PDF_BUILD_COMMIT=$(git rev-parse --short HEAD)`; a plain
/// `flutter run` leaves it unset, which is honest rather than misleading.
const kBuildCommit =
    String.fromEnvironment('PDF_BUILD_COMMIT', defaultValue: 'unknown');

/// On Windows and Linux the OS launches the app with the opened file as a
/// command-line argument; the Flutter runner forwards it here.
Future<void> main(List<String> args) async {
  // This must run before binding initialization: WidgetsFlutterBinding picks
  // its windowing owner in its constructor.
  enableDartPdfWindowing();

  // PackageInfo (loaded below) needs the binding; ensure it before awaiting.
  WidgetsFlutterBinding.ensureInitialized();

  // Windows only, and after the Dart plugin registrant has run so this wins:
  // the stock file_selector plugin dereferences a Flutter view the runner
  // never creates, so opening or saving a document would crash the process.
  WindowsFileDialogs.installIfNeeded();

  // macOS only: a frame watchdog and the Dart half of Help > Dump Render
  // State, so a window that stops painting leaves evidence in the unified log
  // (#1346). Installed before any view exists so the first frame is counted.
  RenderDiagnostics.installIfSupported();

  // Diagnostics: turn on the in-app performance trace (interpret times,
  // render-hold/scheduler transitions, prerender warms, and frame JANK,
  // streamed to the browser console) without a rebuild by opening the app
  // with `?perf=1`. Off otherwise - it's verbose and adds per-line print
  // overhead. `Uri.base` carries the page URL on web (and is harmless on
  // native, where there's no query string), so no `package:web` import.
  // Stamp the build unconditionally, so it is already set whichever way the
  // trace is later turned on - `?perf=1` here, or the devtools toggle, which
  // is how a trace is usually captured on a device. Setting it does nothing on
  // its own; PdfPerfLog emits it as the first line only once logging is on.
  PdfPerfLog.buildTag = 'commit=$kBuildCommit';
  if (Uri.base.queryParameters['perf'] == '1') {
    PdfPerfLog.enabled = true;
  }

  runDartPdfApp(_DeferredApp(launchArgs: args));

  // Do not block first paint or the initial loading unit on package metadata.
  // The About box refreshes from this best-effort value after the shell is
  // already on screen.
  unawaited(_loadAppInfo());
}

Future<void> _loadAppInfo() async {
  try {
    await app_info.loadLibrary();
    await app_info.AppInfo.load();
  } catch (_) {
    // Keep the fallback; the About box is non-critical.
  }
}

class _DeferredApp extends StatefulWidget {
  const _DeferredApp({required this.launchArgs});

  final List<String> launchArgs;

  @override
  State<_DeferredApp> createState() => _DeferredAppState();
}

class _DeferredAppState extends State<_DeferredApp> {
  Object? _error;
  Widget? _app;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await app.loadLibrary();
      final prepared = await app.prepareDartPdfApp(widget.launchArgs);
      if (mounted) setState(() => _app = prepared);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_app case final prepared?) return prepared;
    return MaterialApp(
      title: 'DartPDF',
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      home: Scaffold(
        body: Center(
          child: _error == null
              ? const _StartupIndicator()
              : _StartupError(error: _error!),
        ),
      ),
    );
  }
}

class _StartupIndicator extends StatelessWidget {
  const _StartupIndicator();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
            size: const Size.square(56), painter: _StartupMark(colors.primary)),
        const SizedBox(height: 24),
        const SizedBox(
          width: 32,
          height: 32,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
        const SizedBox(height: 16),
        Text(
          'Loading DartPDF…',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ],
    );
  }
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(
              size: const Size.square(48),
              painter: _StartupMark(colors.error, error: true)),
          const SizedBox(height: 16),
          Text(
            'DartPDF failed to load',
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            '$error',
            style: Theme.of(context).textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

// Keep the splash independent of the deferred editor and its icon library.
class _StartupMark extends CustomPainter {
  const _StartupMark(this.color, {this.error = false});
  final Color color;
  final bool error;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 32);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;
    if (error) {
      canvas.drawCircle(const Offset(16, 16), 13, pen);
      canvas.drawLine(const Offset(16, 9), const Offset(16, 18), pen);
      canvas.drawCircle(
          const Offset(16, 23), 1.5, pen..style = PaintingStyle.fill);
    } else {
      canvas.drawPath(
          Path()
            ..moveTo(6, 3)
            ..lineTo(19, 3)
            ..lineTo(26, 10)
            ..lineTo(26, 29)
            ..lineTo(6, 29)
            ..close()
            ..moveTo(19, 3)
            ..lineTo(19, 10)
            ..lineTo(26, 10),
          pen);
      canvas.drawLine(
          const Offset(10, 15),
          const Offset(20, 15),
          Paint()
            ..color = const Color(0xffffb043)
            ..strokeWidth = 3);
      canvas.drawPath(
          Path()
            ..moveTo(10, 24)
            ..quadraticBezierTo(16, 19, 22, 20),
          pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StartupMark old) =>
      old.color != color || old.error != error;
}
