import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';

import 'package:dart_pdf_editor_app/recent_thumbnails.dart';
import 'package:dart_pdf_editor_app/recents.dart';

void main() {
  RecentFile entry({String? path, String title = 'a.pdf'}) =>
      RecentFile(title: title, path: path, openedAt: 0);

  testWidgets('renders a first-page PNG thumbnail from the entry bytes',
      (tester) async {
    final pdf = PdfBlankDocument.create();
    var reads = 0;
    final cache = RecentThumbnailCache(readBytes: (path, {bookmark}) async {
      reads++;
      return pdf;
    });

    RecentThumbnail? thumb;
    await tester.runAsync(() async {
      thumb = await cache.thumbnailFor(entry(path: '/a.pdf'));
    });

    expect(thumb, isNotNull);
    // PNG signature.
    expect(thumb!.pngBytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    // A blank page is portrait (taller than wide), so aspect < 1.
    expect(thumb!.aspectRatio, greaterThan(0));
    expect(thumb!.aspectRatio, lessThan(1));

    // A second request is served from the memo, not a fresh read/render.
    await tester.runAsync(() async {
      expect(await cache.thumbnailFor(entry(path: '/a.pdf')), same(thumb));
    });
    expect(reads, 1);

    cache.dispose();
  });

  testWidgets('evicts the least-recently-used entry past maxEntries',
      (tester) async {
    final pdf = PdfBlankDocument.create();
    final reads = <String>[];
    final cache = RecentThumbnailCache(
      maxEntries: 1,
      readBytes: (path, {bookmark}) async {
        reads.add(path);
        return pdf;
      },
    );

    await tester.runAsync(() async {
      await cache.thumbnailFor(entry(path: '/a.pdf'));
      await cache.thumbnailFor(entry(path: '/b.pdf')); // evicts /a.pdf
      await cache.thumbnailFor(entry(path: '/a.pdf')); // re-rendered
    });

    // /a.pdf was read twice: once before eviction, once after.
    expect(reads, ['/a.pdf', '/b.pdf', '/a.pdf']);

    cache.dispose();
  });

  testWidgets('an entry with no readable source resolves to null',
      (tester) async {
    final cache = RecentThumbnailCache(
        readBytes: (path, {bookmark}) async => fail('must not read'));
    await tester.runAsync(() async {
      // No path and no cache path: nothing to read.
      expect(await cache.thumbnailFor(entry(title: 'web.pdf')), isNull);
    });
  });

  testWidgets('a read failure resolves to null and is memoized',
      (tester) async {
    var reads = 0;
    final cache = RecentThumbnailCache(readBytes: (path, {bookmark}) async {
      reads++;
      throw StateError('file gone');
    });
    await tester.runAsync(() async {
      expect(await cache.thumbnailFor(entry(path: '/a.pdf')), isNull);
      expect(await cache.thumbnailFor(entry(path: '/a.pdf')), isNull);
    });
    expect(reads, 1);
  });

  testWidgets('persists a thumbnail across cache instances without rereading',
      (tester) async {
    final pdf = PdfBlankDocument.create();
    final stored = <String, Uint8List>{};
    var sourceReads = 0;

    RecentThumbnailCache buildCache() => RecentThumbnailCache(
          readBytes: (path, {bookmark}) async {
            sourceReads++;
            return pdf;
          },
          readStored: (key) async => stored[key],
          writeStored: (key, bytes) async {
            stored[key] = Uint8List.fromList(bytes);
          },
          pruneStored: (keep) async {
            stored.removeWhere((key, _) => !keep.contains(key));
          },
        );

    final firstCache = buildCache();
    late RecentThumbnail first;
    await tester.runAsync(() async {
      first = (await firstCache.thumbnailFor(entry(path: r'Z:\a.pdf')))!;
    });
    firstCache.dispose();
    expect(sourceReads, 1);
    expect(stored, hasLength(1));

    final secondCache = buildCache();
    addTearDown(secondCache.dispose);
    late RecentThumbnail second;
    await tester.runAsync(() async {
      second = (await secondCache.thumbnailFor(entry(path: r'Z:\a.pdf')))!;
    });

    expect(sourceReads, 1, reason: 'the network source must not be read again');
    expect(second.aspectRatio, first.aspectRatio);
    expect(second.pngBytes, first.pngBytes);
  });

  test('serializes thumbnail reads instead of hydrating recents together',
      () async {
    final first = Completer<Uint8List>();
    final second = Completer<Uint8List>();
    final reads = <String>[];
    final cache = RecentThumbnailCache(
        readBytes: (path, {bookmark}) {
          reads.add(path);
          return path == '/a.pdf' ? first.future : second.future;
        },
        readStored: (_) async => null);
    addTearDown(cache.dispose);

    final a = cache.thumbnailFor(entry(path: '/a.pdf'));
    final b = cache.thumbnailFor(entry(path: '/b.pdf'));
    await Future<void>.delayed(Duration.zero);

    expect(reads, ['/a.pdf']);

    // Invalid bytes make the first render resolve to the generic-icon fallback;
    // once it leaves the queue the second source is allowed to start.
    first.complete(Uint8List(0));
    expect(await a, isNull);
    await Future<void>.delayed(Duration.zero);
    expect(reads, ['/a.pdf', '/b.pdf']);

    second.complete(Uint8List(0));
    expect(await b, isNull);
  });

  testWidgets('renders a pathless entry from bytes the caller holds',
      (tester) async {
    final pdf = PdfBlankDocument.create();
    final cache = RecentThumbnailCache(
        readBytes: (path, {bookmark}) async => fail('must not read'));
    addTearDown(cache.dispose);
    await tester.runAsync(() async {
      // A miss without bytes memoizes null; bytes still get a render.
      expect(await cache.thumbnailFor(entry(title: 'web.pdf')), isNull);
      final thumb =
          await cache.thumbnailFor(entry(title: 'web.pdf'), bytes: pdf);
      expect(thumb, isNotNull);
      expect(thumb!.pngBytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    });
  });

  test('retention drops superseded thumbnails from memory too', () async {
    final cache = RecentThumbnailCache(
        readBytes: (_, {bookmark}) async => Uint8List(0),
        readStored: (_) async => null,
        writeStored: (_, bytes) async {},
        pruneStored: (_) async {});
    addTearDown(cache.dispose);
    final old = entry(path: 'old');
    final thumb = RecentThumbnail(pngBytes: Uint8List(1), aspectRatio: 1);
    await cache.put(old, thumb);
    await cache.retain([old]);
    expect(await cache.thumbnailFor(old), same(thumb));
    await cache.retain([]);
    expect(await cache.thumbnailFor(old), isNull);
  });

  test('put replaces and invalidate drops the stored thumbnail', () async {
    final stored = <String, Uint8List>{};
    var sourceReads = 0;
    RecentThumbnailCache buildCache() => RecentThumbnailCache(
          readBytes: (path, {bookmark}) async {
            sourceReads++;
            // Unrenderable: a source read resolves to null without a worker.
            return Uint8List(0);
          },
          readStored: (key) async => stored[key],
          writeStored: (key, bytes) async {
            stored[key] = Uint8List.fromList(bytes);
          },
          pruneStored: (keep) async {},
        );
    final cache = buildCache();
    addTearDown(cache.dispose);
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
    await cache.put(
        entry(path: '/a.pdf'), RecentThumbnail(pngBytes: png, aspectRatio: 2));
    expect((await cache.thumbnailFor(entry(path: '/a.pdf')))!.pngBytes, png);

    // A later launch reads what was put, without touching the source.
    final relaunched = buildCache();
    addTearDown(relaunched.dispose);
    final thumb = await relaunched.thumbnailFor(entry(path: '/a.pdf'));
    expect(thumb!.aspectRatio, 2);
    expect(thumb.pngBytes, png);
    expect(sourceReads, 0);

    // Invalidating drops both layers: the next request goes to the source.
    await cache.invalidate(entry(path: '/a.pdf'));
    expect(await cache.thumbnailFor(entry(path: '/a.pdf')), isNull);
    expect(sourceReads, 1);
    final third = buildCache();
    addTearDown(third.dispose);
    expect(await third.thumbnailFor(entry(path: '/a.pdf')), isNull);
    expect(sourceReads, 2);
  });
}
