// Exercise the same event-to-note conversion as the application without
// building Flutter or resolving any packages.
import 'dart:io';

// ignore: avoid_relative_lib_imports
import '../../lib/crash_note_event.dart';

void main(List<String> args) {
  final text = windowsEventNote(args, 'Direct download',
      'System: Windows 10.0.26100.1, x64\nGraphics: unknown');
  if (text != null) stdout.write(text);
}
