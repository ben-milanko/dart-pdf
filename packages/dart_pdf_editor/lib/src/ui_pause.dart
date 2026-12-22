import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

/// Pauses long work on the UI thread so frames and input run in between.
///
/// Call it between steps and await what it returns, if anything: it is null
/// until the work has held the thread for [slice].
class PdfUiPause {
  PdfUiPause() : _clock = Stopwatch()..start();

  final Stopwatch _clock;

  /// How long one slice of work may hold the UI thread.
  static Duration get slice => debugSlice ?? const Duration(milliseconds: 30);

  /// Overrides [slice]; zero pauses at every step.
  @visibleForTesting
  static Duration? debugSlice;

  Future<void>? call() {
    if (_clock.elapsed < slice) return null;
    // In the root zone, so that a widget test which leaves mid-work is not
    // left with a pending fake timer.
    return Zone.root
        .run(() => Future<void>.delayed(Duration.zero))
        .then((_) => _clock.reset());
  }
}
