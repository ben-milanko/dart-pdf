import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'update_distribution_stub.dart'
    if (dart.library.io) 'update_distribution_io.dart';

/// Asks for a store rating after a task has just gone well.
///
/// A win is a completed save, which is also how signing and redacting finish.
/// The first [winsBeforeAsking] wins are needed before the first request, and
/// again after each one, at least [minimumInterval] apart. Nothing here runs at
/// launch: only [recordWin] can lead to a request.
///
/// The dialog belongs to the store. It decides whether to show anything (Apple
/// shows it at most three times a year) and never reports what the user did, so
/// a request that shows nothing still counts as asked.
class RatingPrompt {
  RatingPrompt({
    Future<bool> Function()? isAvailable,
    Future<void> Function()? requestReview,
    DateTime Function()? now,
  })  : _isAvailable = isAvailable ?? _storeCanAsk,
        _requestReview = requestReview ?? InAppReview.instance.requestReview,
        _now = now ?? DateTime.now;

  final Future<bool> Function() _isAvailable;
  final Future<void> Function() _requestReview;
  final DateTime Function() _now;

  static const winsBeforeAsking = 3;
  static const minimumInterval = Duration(days: 120);

  /// Lets the "Saved" message be read before the store's dialog covers it.
  static const settleDelay = Duration(seconds: 3);

  static const winsKey = 'dartpdf.rating.wins';
  static const askedAtKey = 'dartpdf.rating.askedAt';

  Timer? _pending;

  /// Counts a win and, when one is due, asks for a rating after [delay].
  ///
  /// [canInterrupt] is read at that moment. When it says no (a dialog is open,
  /// the app is in the background), the next win tries again.
  Future<void> recordWin({
    required bool Function() canInterrupt,
    Duration delay = settleDelay,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final wins = (prefs.getInt(winsKey) ?? 0) + 1;
      await prefs.setInt(winsKey, wins);
      if (wins < winsBeforeAsking || !_intervalPassed(prefs)) return;
      _pending?.cancel();
      _pending = Timer(delay, () => unawaited(_ask(prefs, canInterrupt)));
    } catch (_) {
      // A rating request must never get in the way of a save.
    }
  }

  bool _intervalPassed(SharedPreferences prefs) {
    final askedAt = prefs.getInt(askedAtKey);
    if (askedAt == null) return true;
    final since =
        _now().difference(DateTime.fromMillisecondsSinceEpoch(askedAt));
    // A clock set back would otherwise hold requests off indefinitely.
    return since.isNegative || since >= minimumInterval;
  }

  Future<void> _ask(
      SharedPreferences prefs, bool Function() canInterrupt) async {
    try {
      if (!canInterrupt() || !await _isAvailable() || !canInterrupt()) return;
      await prefs.setInt(askedAtKey, _now().millisecondsSinceEpoch);
      await prefs.setInt(winsKey, 0);
      await _requestReview();
    } catch (_) {
      // No store on this device, or it refused.
    }
  }

  /// Drops a request that is waiting out its delay. The win still counts.
  void cancelPending() => _pending?.cancel();

  /// iOS and Android ask through their stores. On a Mac only the App Store
  /// build may: a downloaded build has no listing to rate.
  static Future<bool> _storeCanAsk() async {
    if (kIsWeb) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS ||
      TargetPlatform.android =>
        InAppReview.instance.isAvailable(),
      TargetPlatform.macOS => defaultStoreManagedUpdateChannel &&
          await InAppReview.instance.isAvailable(),
      _ => false,
    };
  }
}
