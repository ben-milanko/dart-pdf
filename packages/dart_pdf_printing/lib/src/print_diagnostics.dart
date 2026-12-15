import 'package:flutter/services.dart';

const _channel = MethodChannel('dev.milanko.dart_pdf_printing');

/// How a recorded print job ended. [active] means it had not ended when the
/// record was last written: either it is still running in this process, or
/// the process recording it died mid-job.
enum PrintJobState { active, printed, cancelled, failed }

/// One print job's crash-durable breadcrumb from the Windows print backend.
///
/// The backend writes the job's current [stage] to the registry before the
/// work it names starts, so after a native crash (a printer or graphics
/// driver taking the process down, #1353) the record still says where the
/// job was. It carries no document name, path, printer name or page content.
///
/// Stages, in order: `begin`, `configurePrinter` (direct jobs),
/// `receiving` ([page] sheets have arrived and the app is preparing the next),
/// `submitted` (every sheet arrived; native spooling starts), `systemDialog`
/// (the Windows print dialog, legacy jobs), `createDC`, `resetDC`, `startDoc`,
/// then per sheet `decodePage` (raster jobs), `startPage`, `drawPage`,
/// `endPage`, and finally `endDoc` (or `abortDoc`) and `deleteDC` (cleanup).
class PrintJobTrace {
  const PrintJobTrace({
    required this.state,
    required this.stage,
    this.page = 0,
    this.pages = 0,
    this.route = '',
    this.format = '',
    this.started,
    this.submitted,
    this.updated,
  });

  final PrintJobState state;

  /// The last stage the job reached (see the class comment).
  final String stage;

  /// 1-based sheet the stage applies to; the received count for `receiving`;
  /// 0 when the stage is not about one sheet.
  final int page;

  /// Sheets in the job, known from `submitted` on; 0 before that.
  final int pages;

  /// `direct` (the app's own print options chose the queue) or
  /// `systemDialog` (the Windows print dialog).
  final String route;

  /// `vector` or `raster`; empty before `submitted`.
  final String format;

  final DateTime? started;

  /// When every sheet had reached the backend and native spooling began
  /// (#1377): [started] to here is the app preparing sheets, here to
  /// [updated] is the Windows print APIs. Null before `submitted`, and in
  /// records from older builds.
  final DateTime? submitted;

  final DateTime? updated;

  bool get finished => state != PrintJobState.active;

  /// Whether native submission had started: every sheet reached the backend
  /// and the Windows print APIs were being driven. Before that the app itself
  /// was still preparing sheets.
  bool get reachedNativeSubmission =>
      !const {'begin', 'configurePrinter', 'receiving'}.contains(stage);

  /// Parses the backend's `v1;key=value;...` record. Returns null for a
  /// record from an unknown version or without a state and stage.
  static PrintJobTrace? parse(String? record) {
    if (record == null) return null;
    final fields = record.split(';');
    if (fields.isEmpty || fields.first != 'v1') return null;
    final values = <String, String>{};
    for (final field in fields.skip(1)) {
      final split = field.indexOf('=');
      if (split > 0) {
        values[field.substring(0, split)] = field.substring(split + 1);
      }
    }
    final state = PrintJobState.values
        .where((value) => value.name == values['state'])
        .firstOrNull;
    final stage = values['stage'];
    if (state == null || stage == null || stage.isEmpty) return null;
    DateTime? time(String key) {
      final millis = int.tryParse(values[key] ?? '');
      return millis == null || millis <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
    }

    return PrintJobTrace(
      state: state,
      stage: stage,
      page: int.tryParse(values['page'] ?? '') ?? 0,
      pages: int.tryParse(values['pages'] ?? '') ?? 0,
      route: values['route'] ?? '',
      format: values['format'] ?? '',
      started: time('started'),
      submitted: time('submitted'),
      updated: time('updated'),
    );
  }

  /// A one-line English summary for diagnostics (not localized).
  String describe() {
    final where = switch (stage) {
      'receiving' => 'preparing sheet ${page + 1} in the app '
          '($page received)',
      'submitted' => 'handing $pages sheet(s) to Windows',
      _ when page > 0 =>
        '$stage on sheet $page${pages > 0 ? ' of $pages' : ''}',
      _ => stage,
    };
    final elapsed = started != null && updated != null
        ? ' after ${updated!.difference(started!).inMilliseconds} ms'
        : '';
    final split = started != null && submitted != null && updated != null
        ? ' (${submitted!.difference(started!).inMilliseconds} ms preparing, '
            '${updated!.difference(submitted!).inMilliseconds} ms spooling)'
        : '';
    final kind = [route, format].where((part) => part.isNotEmpty).join(', ');
    return '${state.name} at $where$elapsed$split'
        '${kind.isEmpty ? '' : ' ($kind)'}';
  }

  Map<String, Object?> toJson() => {
        'state': state.name,
        'stage': stage,
        'page': page,
        'pages': pages,
        'route': route,
        'format': format,
        'started': started?.toIso8601String(),
        'submitted': submitted?.toIso8601String(),
        'updated': updated?.toIso8601String(),
      };
}

/// The Windows print backend's breadcrumbs: the latest job and the last one
/// a crash cut short.
class PrintJobDiagnostics {
  const PrintJobDiagnostics({this.last, this.previousInterrupted, this.active});

  /// The most recent job, finished or not.
  final PrintJobTrace? last;

  /// The last job found still [PrintJobState.active] when a later job began:
  /// the process recording it died before the job ended.
  final PrintJobTrace? previousInterrupted;

  /// Whether this process has a print job under way. Null when unknown.
  final bool? active;

  /// The most recent job a crash cut short: [last] itself when it never
  /// ended and this process is not running it, else [previousInterrupted].
  PrintJobTrace? get interrupted {
    final latest = last;
    if (latest != null && !latest.finished && active == false) return latest;
    return previousInterrupted;
  }

  Map<String, Object?> toJson() => {
        'last': last?.toJson(),
        'interrupted': interrupted?.toJson(),
        'active': active,
      };
}

/// Reads the print backend's stage breadcrumbs (#1353), or null where the
/// platform keeps none (everything but Windows) or the read fails.
/// [channel] is a test seam.
Future<PrintJobDiagnostics?> printJobDiagnostics(
    {MethodChannel channel = _channel}) async {
  try {
    final map =
        await channel.invokeMapMethod<String, dynamic>('printJobDiagnostics');
    if (map == null) return null;
    return PrintJobDiagnostics(
      last: PrintJobTrace.parse(map['last'] as String?),
      previousInterrupted: PrintJobTrace.parse(map['interrupted'] as String?),
      active: map['active'] as bool?,
    );
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}
