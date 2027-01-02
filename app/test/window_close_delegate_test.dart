// Exercise the actual delegate without creating a native window.
// ignore_for_file: implementation_imports, invalid_use_of_internal_member

import 'dart:async';

import 'package:dart_pdf_editor_app/window_support.dart';
import 'package:flutter/src/foundation/_features.dart' show isWindowingEnabled;
import 'package:flutter/src/widgets/_window.dart';
import 'package:flutter_test/flutter_test.dart';

class _Window extends Fake implements WindowController {
  final events = <String>[];

  @override
  void destroy() => events.add('destroy');
}

void main() {
  late _Window window;
  late WindowControllerDelegate delegate;
  late DartPdfWindowCloseCoordinator coordinator;

  void close() => delegate.onWindowCloseRequested(window);
  Future<void> nextTurn() => Future<void>.delayed(Duration.zero);

  setUp(() {
    final previous = isWindowingEnabled;
    isWindowingEnabled = true;
    addTearDown(() => isWindowingEnabled = previous);
    window = _Window();
    coordinator = DartPdfWindowCloseCoordinator();
    delegate = createWindowDelegateForTest(
      closeCoordinator: coordinator,
      onUnregister: () => window.events.add('unregister'),
      onDestroyed: () => window.events.add('destroyed'),
    );
  });

  test('close starts and destroys on separate turns without further input',
      () async {
    coordinator.register(window, () async {
      window.events.add('request');
      return true;
    });
    close();
    close();
    expect(window.events, isEmpty);
    await Future<void>.value();
    expect(window.events, isEmpty);
    await nextTurn();
    expect(window.events, ['request']);
    await nextTurn();
    expect(window.events, ['request', 'unregister', 'destroy']);
  });

  test(
      'dialog approval defers destruction past input microtasks and ignores another close',
      () async {
    final answer = Completer<bool>();
    coordinator.register(window, () {
      window.events.add('request');
      return answer.future;
    });
    close();
    await nextTurn();
    answer.complete(true);
    expect(window.events, ['request']);
    await Future<void>.value();
    close();
    expect(window.events, ['request']);
    await nextTurn();
    await nextTurn();
    expect(window.events, ['request', 'unregister', 'destroy']);
  });

  test('platform destruction cancels a queued handshake', () async {
    coordinator.register(window, () async {
      window.events.add('request');
      return true;
    });
    close();
    delegate.onWindowDestroyed();
    close();
    await nextTurn();
    expect(window.events, ['unregister', 'destroyed']);
  });

  test('platform destruction cancels a queued destroy', () async {
    close();
    await nextTurn();
    delegate.onWindowDestroyed();
    await nextTurn();
    expect(window.events, ['unregister', 'destroyed']);
  });

  test('refusal leaves the window registered and allows retry', () async {
    coordinator.register(window, () async => false);
    close();
    await nextTurn();
    await nextTurn();
    expect(window.events, isEmpty);
    coordinator.unregister(window);
    close();
    await nextTurn();
    await nextTurn();
    expect(window.events, ['unregister', 'destroy']);
  });
}
