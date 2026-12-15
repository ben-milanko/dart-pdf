import 'dart:async';

import 'package:flutter/foundation.dart';

/// Lets the caller stop a desktop print job (Windows/Linux) early.
///
/// While preparing sheets the caller stops waiting for the in-flight sheet
/// and nothing is submitted. Once the sheets are with the native backend, a
/// runner that spools off its UI thread (Windows) abandons the job at the next
/// sheet boundary and deletes it from the print queue. A runner that is
/// stuck inside a printer driver call can't be interrupted; the caller stops
/// waiting for it instead (see [printDocumentPages]'s `cancelGrace`).
class PrintJobCancellation {
  final _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;

  /// Completes when [cancel] is first called.
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }
}

/// Where a desktop print job's hand-off to the printer stands, once every
/// sheet has been prepared and the native backend is sending them on.
@immutable
class PrintSpoolProgress {
  const PrintSpoolProgress({
    required this.total,
    this.sent,
    this.stalled = false,
  });

  /// Physical sheets in the job, copies and blank backs included.
  final int total;

  /// Sheets the printer driver has finished, or null when the runner does
  /// not report it (it then spools in a single step).
  final int? sent;

  /// Whether the backend has made no progress for longer than the job's
  /// stall threshold: a printer driver that may never return.
  final bool stalled;

  @override
  bool operator ==(Object other) =>
      other is PrintSpoolProgress &&
      other.total == total &&
      other.sent == sent &&
      other.stalled == stalled;

  @override
  int get hashCode => Object.hash(total, sent, stalled);

  @override
  String toString() =>
      'PrintSpoolProgress(${sent ?? '?'}/$total${stalled ? ', stalled' : ''})';
}

/// The [PlatformException] code [printDocumentPages] throws when a cancelled
/// job's native backend did not stop within the grace period. The job may
/// still be in the operating system's print queue.
const printNotRespondingCode = 'print_not_responding';
