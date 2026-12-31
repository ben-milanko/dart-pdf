import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../tool/capture_macos_screenshots.dart';

void main() {
  test('Mac capture rejects wrong sizes, blank and repeated frames', () {
    final hashes = <String>{};
    final small = img.Image(width: 1440, height: 1040);
    expect(() => checkFrame('small', img.encodePng(small), hashes),
        throwsStateError);
    final frame = img.Image(width: 2880, height: 2080);
    expect(() => checkFrame('blank', img.encodePng(frame), hashes),
        throwsStateError);
    for (var i = 1; i <= 20; i++) {
      frame.setPixelRgb(i * 20, 40, i, 0, 0);
    }
    final bytes = img.encodePng(frame);
    checkFrame('first', bytes, hashes);
    expect(() => checkFrame('repeat', bytes, hashes), throwsStateError);
  });
}
