// A markup's replies and review states go where it goes: through cut and
// paste, and through a move to another page.

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

void main() {
  late PdfAnnotationSnapshotClipboard clipboard;
  late PdfEditingController editing;

  PdfEditingController open() {
    final controller = PdfEditingController(buildMarkedUpDrawing(),
        annotationClipboard: clipboard);
    addTearDown(controller.dispose);
    return controller;
  }

  List<PdfMarkup> rows([PdfEditingController? of]) =>
      PdfMarkup.of((of ?? editing).document);

  /// The rows of [type] with a discussion: page, replies, status.
  List<(int, int, PdfReviewState)> talked(String type,
          [PdfEditingController? of]) =>
      [
        for (final m in rows(of))
          if (m.type == type &&
              (m.replyCount > 0 || m.status != PdfReviewState.none))
            (m.pageIndex, m.replyCount, m.status),
      ];

  void expectNamesUnique([PdfEditingController? of]) {
    final names = [
      for (final page in (of ?? editing).document.pages)
        for (final a in page.annotations)
          if (a.name != null) a.name!,
    ];
    expect(names.toSet(), hasLength(names.length));
  }

  /// The page 1 cloud: two replies, one of them answered, and Accepted.
  const cloud = (0, 3, PdfReviewState.accepted);
  const callout = (0, 0, PdfReviewState.completed);

  setUp(() {
    clipboard = PdfAnnotationSnapshotClipboard();
    editing = open();
    final page = editing.document.page(0);
    final reply = page.annotations
        .firstWhere((a) => a.contents?.startsWith('Swing it.') ?? false);
    editing.apply((e) => e.replyToAnnotation(0, reply, 'Services agree.'));
  });

  /// Selects the page 1 rows of [types].
  void select(List<String> types) => editing.selectAnnotationSlots([
        for (final type in types)
          (
            0,
            rows().firstWhere((m) => m.type == type && m.pageIndex == 0).slot
          ),
      ]);

  void expectNested(int page) {
    final thread = PdfCommentThread.forPage(editing.document, page)
        .firstWhere((t) => t.replyCount == 3);
    expect(thread.root.replies, hasLength(2));
    expect(
        thread.root.replies
            .firstWhere((r) => r.text.startsWith('Swing it.'))
            .replies
            .single
            .text,
        'Services agree.');
  }

  group('cut and paste', () {
    test('brings the discussion back, and only once', () {
      expect(talked(PdfMarkup.cloud).first, cloud);
      final others = talked(PdfMarkup.cloud).skip(1).toList();
      select([PdfMarkup.cloud]);
      expect(editing.cutSelectedAnnotations(), 1);
      expect(rows(), hasLength(22));

      expect(editing.pasteAnnotations(0), isTrue);
      expect(rows(), hasLength(23));
      expect(talked(PdfMarkup.cloud), unorderedEquals([cloud, ...others]));
      expectNested(0);
      expect(editing.selectedAnnotationSlots, hasLength(1));
      expect(editing.selectedAnnotation?.subtype, isNot('Text'));

      expect(editing.pasteAnnotations(0), isTrue);
      expect(rows(), hasLength(24));
      expect(talked(PdfMarkup.cloud), unorderedEquals([cloud, ...others]));
      expectNamesUnique();
    });

    test('onto another page, with undo and redo', () {
      select([PdfMarkup.cloud]);
      editing
        ..cutSelectedAnnotations()
        ..pasteAnnotations(1);
      expect(
          talked(PdfMarkup.cloud), contains((1, 3, PdfReviewState.accepted)));
      expect(talked(PdfMarkup.cloud), isNot(contains(cloud)));
      expectNested(1);

      editing.undo();
      expect(rows(), hasLength(22));
      editing.redo();
      expect(rows(), hasLength(23));
      expectNested(1);
      // the first paste was taken back, so this is the first again
      editing
        ..undo()
        ..pasteAnnotations(2);
      expect(
          talked(PdfMarkup.cloud), contains((2, 3, PdfReviewState.accepted)));
      expectNamesUnique();
    });

    test('of several keeps each discussion with its own markup', () {
      select([PdfMarkup.callout, PdfMarkup.cloud]);
      expect(editing.cutSelectedAnnotations(), 2);
      expect(rows(), hasLength(21));
      editing.pasteAnnotations(1);
      expect(rows(), hasLength(23));
      expect(
          talked(PdfMarkup.cloud), contains((1, 3, PdfReviewState.accepted)));
      expect(talked(PdfMarkup.callout),
          contains((1, 0, PdfReviewState.completed)));
      expect(editing.selectedAnnotationSlots, hasLength(2));
      expectNested(1);
      expectNamesUnique();
    });

    test('goes to one document, not to each', () {
      final other = open();
      final before = talked(PdfMarkup.cloud, other);
      select([PdfMarkup.cloud]);
      editing.cutSelectedAnnotations();
      other.apply((e) {
        for (var i = 0; i < 4; i++) {
          e.removeAnnotations(i, e.document.page(i).annotations.toList());
        }
      });
      expect(before, isNotEmpty);
      other.pasteAnnotations(0);
      expect(talked(PdfMarkup.cloud, other), [cloud]);
      editing.pasteAnnotations(0);
      expect(talked(PdfMarkup.cloud), isNot(contains(cloud)));
    });

    test('after the cut is undone pastes a plain copy', () {
      select([PdfMarkup.cloud]);
      editing
        ..cutSelectedAnnotations()
        ..undo()
        ..pasteAnnotations(0);
      expect(rows(), hasLength(24));
      expect(talked(PdfMarkup.cloud).where((t) => t == cloud), hasLength(1));
      expectNamesUnique();
    });

    test('leaves a locked markup and its discussion alone', () {
      final slot = rows().firstWhere((m) => m.type == PdfMarkup.cloud).slot;
      editing.setAnnotationLocked(0, slot, true);
      select([PdfMarkup.cloud]);
      editing
        ..cutSelectedAnnotations()
        ..pasteAnnotations(1);
      expect(talked(PdfMarkup.cloud), contains(cloud));
      expect(talked(PdfMarkup.cloud),
          isNot(contains((1, 3, PdfReviewState.accepted))));
      expectNamesUnique();
    });

    test('a copy stays a fresh markup', () {
      select([PdfMarkup.cloud]);
      editing
        ..copySelectedAnnotations()
        ..pasteAnnotations(1);
      expect(rows(), hasLength(24));
      expect(talked(PdfMarkup.cloud), contains(cloud));
      expect(talked(PdfMarkup.cloud).where((t) => t.$1 == 1 && t.$2 == 3),
          isEmpty);
    });
  });

  group('a move to another page', () {
    test('takes the discussion, in one undo step', () {
      select([PdfMarkup.cloud]);
      final name = editing.selectedAnnotation!.name;
      expect(editing.moveSelectedToPage(1, 10, -10), isTrue);
      expect(rows(), hasLength(23));
      expect(
          talked(PdfMarkup.cloud), contains((1, 3, PdfReviewState.accepted)));
      expectNested(1);
      expect(editing.selectedAnnotation?.name, name);
      expectNamesUnique();

      editing.undo();
      expect(rows(), hasLength(23));
      expect(talked(PdfMarkup.cloud), contains(cloud));
      expect(talked(PdfMarkup.callout), contains(callout));
      expectNested(0);
      editing.redo();
      expect(
          talked(PdfMarkup.cloud), contains((1, 3, PdfReviewState.accepted)));
      // and back again
      expect(editing.moveSelectedToPage(0, 0, 0), isFalse,
          reason: 'redo leaves nothing selected');
      expectNamesUnique();
    });

    test('of a group takes the discussion of every member', () {
      select([PdfMarkup.callout, PdfMarkup.cloud]);
      expect(editing.groupSelectedAnnotations(), isTrue);
      final group = rows().firstWhere((m) => m.isGroup && m.replyCount == 3);
      expect(editing.moveSelectedToPage(1, 0, 0), isTrue);
      final moved = rows().firstWhere((m) => m.isGroup && m.replyCount == 3);
      expect((moved.pageIndex, moved.status), (1, group.status));
      expect(rows(), hasLength(22));
      expect(editing.selectedAnnotationSlots, hasLength(2));
      expectNamesUnique();
      editing.undo();
      expect(rows().firstWhere((m) => m.replyCount == 3).pageIndex, 0);
    });
  });
}
