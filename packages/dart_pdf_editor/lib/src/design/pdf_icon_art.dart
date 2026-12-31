// Adapted for DartPDF from DartCAD (cad_icons.dart and cad_icon_art.dart).
// Copyright 2026 Ben Milanko. Licensed under the Apache License, Version 2.0.
// Modified to render the PDF editor's own vocabulary, themes and states.

part of 'pdf_icon.dart';

const _ink = _Ink.ink,
    _soft = _Ink.soft,
    _blue = _Ink.blue,
    _orange = _Ink.orange,
    _red = _Ink.red;

// The keys stay compatible with PdfCommand, PdfToolEntry, and host menus.
// No font outlines are used to draw these icons.
final Map<IconData, _Drawing> _art = {
  Icons.horizontal_rule: (p) {
    p
      ..line([6, 26, 26, 6], _blue)
      ..node(6, 26)
      ..node(26, 6);
  },
  for (final id in const [Icons.polyline, Icons.polyline_outlined])
    id: (p) {
      p.line([4, 25, 11, 9, 20, 21, 28, 7], _blue);
      for (final (x, y) in [
        (4.0, 25.0),
        (11.0, 9.0),
        (20.0, 21.0),
        (28.0, 7.0),
      ]) {
        p.node(x, y);
      }
    },
  Icons.rectangle_outlined: (p) {
    p
      ..shape([5, 8, 27, 8, 27, 24, 5, 24], _blue)
      ..node(5, 24)
      ..node(27, 8);
  },
  Icons.circle_outlined: (p) {
    p.oval(16, 16, 13, 8, _blue);
    if (p.big) p.dashes(16, 16, 28, 16);
    p
      ..node(16, 16)
      ..node(29, 16)
      ..node(16, 8);
  },
  Icons.pentagon_outlined: (p) => p
    ..shape([16, 4, 29, 13, 24, 27, 8, 27, 3, 13], _blue)
    ..node(16, 4),
  Icons.change_history: (p) {
    p
      ..shape([28, 16, 22, 26, 10, 26, 4, 16, 10, 6, 22, 6], _blue)
      ..node(16, 16);
  },
  Icons.cloud_outlined: (p) {
    p.path((q) {
      q.moveTo(8, 25);
      for (final (x, y) in [
        (5.0, 16.0),
        (10.0, 8.0),
        (20.0, 7.0),
        (27.0, 13.0),
        (26.0, 22.0),
        (17.0, 26.0),
        (8.0, 25.0),
      ]) {
        q.arcToPoint(Offset(x, y), radius: const Radius.circular(5.2));
      }
    }, _red);
  },
  Icons.rounded_corner: (p) {
    p
      ..arc(16, 22, 12, 180, 180, _blue)
      ..node(4, 22)
      ..node(16, 10)
      ..node(28, 22);
  },
  Icons.architecture: (p) {
    p
      ..line([26, 5, 5, 27, 29, 27])
      ..arc(5, 27, 16, -45, 45, _blue)
      ..node(5, 27);
  },
  for (final id in const [Icons.crop_din, Icons.crop_square])
    id: (p) {
      p
        ..fill([4, 27, 4, 11, 15, 5, 28, 12, 24, 27], _blue, 0.3)
        ..shape([4, 27, 4, 11, 15, 5, 28, 12, 24, 27], _blue);
      for (final (x, y) in [
        (4.0, 27.0),
        (4.0, 11.0),
        (15.0, 5.0),
        (28.0, 12.0),
        (24.0, 27.0),
      ]) {
        p.node(x, y);
      }
    },
  Icons.straighten: (p) {
    _dimension(p, 6, 26);
    p.line([5, 27, 27, 27]);
  },
  Icons.note_add_outlined: (p) {
    p
      ..page(4, 3, 18, 25)
      ..line([24, 18, 24, 30], _orange, 3)
      ..line([18, 24, 30, 24], _orange, 3);
  },
  for (final id in const [Icons.folder_open, Icons.folder_open_outlined])
    id: (p) {
      p
        ..line([4, 26, 4, 6, 12, 6, 15, 10, 25, 10, 25, 14])
        ..fill([9, 14, 30, 14, 25, 27, 4, 27], _orange, 0.45)
        ..shape([9, 14, 30, 14, 25, 27, 4, 27], _orange);
    },
  for (final id in const [Icons.save_alt, Icons.save_outlined])
    id: (p) {
      _disk(p, 4, 4, 24);
    },
  Icons.save_as_outlined: (p) {
    _disk(p, 3, 3, 21);
    _pencil(p);
  },
  Icons.print_outlined: (p) {
    p
      ..shape([9, 12, 9, 3, 23, 3, 23, 12])
      ..fill([3, 12, 29, 12, 29, 23, 3, 23], _soft, 0.45)
      ..shape([3, 12, 29, 12, 29, 23, 3, 23])
      ..fill([9, 19, 23, 19, 23, 29, 9, 29], _Ink.top)
      ..shape([9, 19, 23, 19, 23, 29, 9, 29], _blue);
  },
  Icons.reply: (p) => p
    ..path(
        (path) => path
          ..moveTo(28, 26)
          ..quadraticBezierTo(28, 12, 14, 12)
          ..lineTo(9, 12),
        _blue)
    ..head(3, 12, 180),
  Icons.undo: (p) {
    p
      ..arc(17, 19, 10, 205, 215, _blue)
      ..head(4, 19, 115);
  },
  Icons.redo: (p) {
    p
      ..arc(15, 19, 10, -25, -215, _blue)
      ..head(28, 19, 65);
  },
  Icons.content_cut: (p) {
    p
      ..line([9, 3, 21, 22])
      ..line([23, 3, 11, 22])
      ..circle(8, 25, 4.5, _blue)
      ..circle(24, 25, 4.5, _blue);
  },
  Icons.content_paste: (p) {
    p
      ..shape([5, 6, 21, 6, 21, 27, 5, 27])
      ..fill([9, 3, 17, 3, 17, 9, 9, 9], _ink)
      ..fill([13, 13, 28, 13, 28, 30, 13, 30], _Ink.top)
      ..shape([13, 13, 28, 13, 28, 30, 13, 30], _blue);
  },
  Icons.near_me: (p) {
    _cursor(p, 8, 3, 1);
  },
  Icons.pan_tool_alt: (p) {
    p.path(
      (q) => q
        ..moveTo(10, 19)
        ..lineTo(10, 8)
        ..arcToPoint(const Offset(14, 8), radius: const Radius.circular(2))
        ..lineTo(14, 5)
        ..arcToPoint(const Offset(18, 5), radius: const Radius.circular(2))
        ..lineTo(18, 7)
        ..arcToPoint(const Offset(22, 7), radius: const Radius.circular(2))
        ..lineTo(22, 11)
        ..arcToPoint(const Offset(26, 11), radius: const Radius.circular(2))
        ..lineTo(26, 21)
        ..cubicTo(26, 27, 22, 29, 18, 29)
        ..cubicTo(13, 29, 11, 27, 9, 24)
        ..lineTo(5, 18)
        ..cubicTo(4, 15, 7, 14, 10, 19)
        ..close(),
      _ink,
      _blue,
      0.2,
    );
    if (p.big) {
      p
        ..line([14, 8, 14, 15])
        ..line([18, 7, 18, 15])
        ..line([22, 11, 22, 16]);
    }
  },
  Icons.select_all: (p) {
    p
      ..dashes(3, 4, 29, 4, _blue)
      ..dashes(29, 4, 29, 28, _blue)
      ..dashes(29, 28, 3, 28, _blue)
      ..dashes(3, 28, 3, 4, _blue)
      ..fill([9, 10, 23, 10, 23, 22, 9, 22], _blue, 0.3)
      ..shape([9, 10, 23, 10, 23, 22, 9, 22]);
  },
  Icons.layers_outlined: (p) {
    _layer(p, 23, _soft, 0.35);
    _layer(p, 17, _soft, 0.6);
    _layer(p, 11, _blue, 0.5);
  },
  Icons.search: (p) {
    p
      ..letterA(8, 19, 11)
      ..circle(13, 14, 11, _blue)
      ..line([21, 22, 29, 30], _blue, 3.5);
  },
  Icons.zoom_in: (p) {
    p
      ..circle(13, 13, 10, _blue)
      ..line([20, 20, 29, 29], _blue, 3.5)
      ..plus(13, 13, 5, _ink);
  },
  Icons.info_outline: (p) {
    p
      ..circle(16, 16, 12, _blue)
      ..disc(16, 10, 2.2)
      ..line([16, 15, 16, 23], _blue, 3);
  },
  Icons.format_list_bulleted: (p) {
    for (final y in [7.0, 16.0, 25.0]) {
      p
        ..node(6, y, _blue)
        ..line([13, y, 28, y]);
    }
  },
  Icons.text_fields: (p) {
    p.letterA(6, 27, 22, _blue);
  },
  // Text selection, freehand drawing and callouts.
  Icons.border_color: (p) => p
    ..fill([2, 12, 30, 12, 30, 24, 2, 24], _orange, .65)
    ..letterA(8, 23, 18)
    ..line([4, 28, 28, 28], _orange, 3),
  Icons.format_underlined: (p) => p
    ..line([8, 4, 8, 15])
    ..arc(16, 15, 8, 0, 180)
    ..line([24, 4, 24, 15])
    ..line([4, 28, 28, 28], _blue, 3),
  Icons.format_strikethrough: (p) => p
    ..path((q) => q
      ..moveTo(23, 8)
      ..cubicTo(15, -2, 1, 12, 16, 16)
      ..cubicTo(32, 20, 17, 35, 8, 24))
    ..line([3, 16, 29, 16], _red, 3),
  Icons.gesture: (p) => p
    ..letterA(9, 19, 16)
    ..line([3, 27, 7, 23, 11, 27, 15, 23, 19, 27, 23, 23, 28, 27], _red, 2.5),
  Icons.draw: (p) => p
    ..path(
        (q) => q
          ..moveTo(3, 27)
          ..cubicTo(15, 19, 10, 32, 28, 25),
        _blue)
    ..fill([7, 21, 10, 14, 22, 2, 28, 8, 16, 20], _blue, .35)
    ..shape([7, 21, 10, 14, 22, 2, 28, 8, 16, 20], _blue)
    ..line([10, 14, 16, 20])
    ..line([19, 5, 25, 11]),
  Icons.highlight: (p) => p
    ..line([4, 27, 27, 27], _orange, 5)
    ..fill([4, 22, 9, 15, 16, 21], _orange)
    ..shape([8, 14, 20, 2, 29, 11, 17, 23])
    ..line([12, 10, 21, 19], _orange, 3),
  Icons.auto_fix_normal: (p) => p
    ..fill([4, 19, 12, 11, 23, 22, 17, 28, 13, 28], _red, .45)
    ..shape([3, 18, 18, 3, 29, 14, 15, 28, 13, 28])
    ..line([11, 10, 22, 21])
    ..line([15, 28, 29, 28], _soft),
  Icons.arrow_right_alt: (p) => p
    ..arrow(6, 26, 29, 3)
    ..node(6, 26),
  Icons.chat_bubble_outline: (p) => p
    ..shape([4, 4, 28, 4, 28, 21, 16, 21, 7, 29, 9, 21, 4, 21], _blue)
    ..line([9, 10, 23, 10])
    ..line([9, 15, 18, 15]),
  Icons.cloud_queue: (p) {
    _art[Icons.cloud_outlined]!(p);
    p
      ..line([16, 16, 6, 29], _blue)
      ..node(6, 29);
  },
  Icons.sticky_note_2_outlined: (p) => p
    ..fill([4, 4, 28, 4, 28, 19, 19, 28, 4, 28], _orange, .36)
    ..shape([4, 4, 28, 4, 28, 19, 19, 28, 4, 28], _orange)
    ..line([19, 28, 19, 19, 28, 19])
    ..line([9, 10, 22, 10])
    ..line([9, 15, 17, 15]),
  for (final id in const [Icons.approval, Icons.approval_outlined])
    id: (p) => p
      ..path(
          (q) => q
            ..moveTo(12, 17)
            ..lineTo(10, 9)
            ..cubicTo(8, 0, 24, 0, 22, 9)
            ..lineTo(20, 17)
            ..close(),
          _ink,
          _soft,
          .5)
      ..box(4, 17, 28, 23, _blue)
      ..line([6, 28, 26, 28], _red, 3),
  Icons.task_alt: (p) => p
    ..arc(16, 16, 12, -52, 304, _blue)
    ..line([10, 15, 16, 21, 29, 6], _orange, 3),
  Icons.image_outlined: (p) => p
    ..box(3, 5, 29, 27)
    ..fill([4, 25, 11, 15, 16, 21, 21, 13, 28, 25], _blue, .65)
    ..disc(10, 11, 3, _orange),
  for (final id in const [Icons.history_edu, Icons.draw_outlined])
    id: (p) {
      if (id == Icons.draw_outlined) {
        _corners(p, _ink);
      } else {
        p.line([3, 28, 29, 28], _soft);
      }
      p.path(
          (q) => q
            ..moveTo(4, 22)
            ..cubicTo(21, 9, 19, -2, 12, 10)
            ..cubicTo(6, 22, 12, 27, 18, 15)
            ..cubicTo(15, 27, 24, 15, 28, 20),
          _blue);
    },
  // Measurements, editing and forms.
  Icons.timeline: (p) => p
    ..line([5, 25, 5, 8, 27, 8, 27, 25], _blue)
    ..dashes(5, 25, 27, 25)
    ..node(5, 25)
    ..node(5, 8)
    ..node(27, 8)
    ..node(27, 25),
  Icons.view_in_ar: (p) => p.cube(16, 15, 12, 12),
  Icons.trending_up: (p) => p
    ..line([4, 25, 27, 25, 27, 6], _soft)
    ..arrow(4, 25, 27, 6)
    ..node(4, 25),
  Icons.edit_note: (p) {
    p
      ..line([4, 6, 24, 6])
      ..line([4, 13, 17, 13])
      ..line([4, 20, 12, 20]);
    _pencil(p);
  },
  Icons.format_shapes: (p) => p
    ..box(5, 5, 27, 27, _blue)
    ..letterA(10, 22, 13)
    ..node(5, 5)
    ..node(5, 27)
    ..node(27, 5)
    ..node(27, 27),
  Icons.ballot_outlined: (p) => p
    ..page()
    ..line([10, 11, 12, 13, 16, 8], _blue)
    ..line([18, 13, 22, 13])
    ..box(10, 18, 15, 23, _blue)
    ..line([18, 21, 22, 21]),
  Icons.dynamic_form_outlined: (p) {
    _art[Icons.ballot_outlined]!(p);
    p.fill([22, 13, 29, 13, 25, 20, 31, 20, 20, 31, 23, 23, 18, 23], _orange);
  },
  Icons.delete_sweep: (p) => p
    ..line([4, 6, 27, 6])
    ..line([4, 13, 20, 13])
    ..line([4, 20, 11, 20])
    ..line([17, 17, 28, 28], _red, 3)
    ..line([17, 28, 28, 17], _red, 3),
  Icons.gradient: (p) => p
    ..line([5, 6, 22, 6], _soft)
    ..fill([3, 11, 29, 11, 29, 21, 3, 21], _ink)
    ..line([5, 26, 27, 26], _red, 3),
  Icons.crop: (p) => p
    ..line([8, 3, 8, 24, 29, 24], _blue, 3)
    ..line([3, 8, 24, 8, 24, 29])
    ..dashes(12, 20, 29, 3),
  Icons.table_chart_outlined: (p) => p
    ..box(3, 5, 29, 27)
    ..line([4, 9, 28, 9], _blue, 6)
    ..line([12, 12, 12, 26])
    ..line([20, 12, 20, 26])
    ..line([4, 19, 28, 19]),
  Icons.functions: (p) =>
      p..line([26, 10, 26, 4, 7, 4, 17, 16, 7, 28, 26, 28, 26, 22], _blue, 3),
  Icons.square_foot: (p) {
    p.shape([4, 3, 4, 28, 29, 28, 29, 20, 12, 20, 12, 3], _orange);
    for (final i in [9.0, 15.0, 21.0]) {
      p
        ..line([4, i, 7, i])
        ..line([i, 28, i, 25]);
    }
  },
  Icons.layers_clear_outlined: (p) {
    _layer(p, 21, _soft, .35);
    _layer(p, 12, _blue, .3);
    p.slash();
  },
  for (final id in const [Icons.link, Icons.link_off])
    id: (p) {
      p
        ..arc(10, 16, 6, 90, 180, _blue)
        ..line([10, 10, 14, 10], _blue)
        ..line([10, 22, 14, 22], _blue)
        ..arc(22, 16, 6, -90, 180)
        ..line([22, 10, 18, 10])
        ..line([22, 22, 18, 22])
        ..line([11, 16, 21, 16], _blue, 3);
      if (id == Icons.link_off) p.slash();
    },
  for (final id in const [
    Icons.check_box_outline_blank,
    Icons.check_box_outlined
  ])
    id: (p) {
      p.box(5, 5, 27, 27);
      if (id == Icons.check_box_outlined) p.tick();
    },
  for (final id in const [
    Icons.radio_button_checked,
    Icons.radio_button_unchecked
  ])
    id: (p) {
      p.circle(16, 16, 12);
      if (id == Icons.radio_button_checked) p.disc(16, 16, 6);
    },
  Icons.smart_button: (p) {
    p.box(3, 7, 27, 21, _blue);
    _cursor(p, 17, 14, .6);
  },
  Icons.arrow_drop_down_circle_outlined: (p) => p
    ..circle(16, 16, 12)
    ..fill([9, 13, 23, 13, 16, 21]),
  for (final id in const [Icons.list_alt, Icons.list_alt_outlined])
    id: (p) => p
      ..box(3, 5, 29, 27)
      ..line([8, 11, 23, 11])
      ..line([8, 16, 23, 16], _blue, 3)
      ..line([8, 21, 18, 21]),
  // Navigation and window chrome.
  Icons.add: (p) => p.plus(16, 16, 10, _ink),
  Icons.remove: (p) => p.line([6, 16, 26, 16], _ink, 3),
  Icons.check: (p) => p.tick(16, 16, 1.25),
  Icons.close: (p) => p
    ..line([8, 8, 24, 24], _ink, 3)
    ..line([8, 24, 24, 8], _ink, 3),
  Icons.circle: (p) => p.disc(16, 16, 14, _ink),
  Icons.add_circle_outline: (p) => p
    ..circle(16, 16, 12, _blue)
    ..plus(16, 16),
  Icons.remove_circle_outline: (p) => p
    ..circle(16, 16, 12, _red)
    ..line([10, 16, 22, 16], _red, 3),
  Icons.block: (p) => p
    ..circle(16, 16, 12)
    ..line([8, 8, 24, 24], _red, 3),
  Icons.my_location: (p) => p
    ..circle(16, 16, 10, _blue)
    ..line([16, 2, 16, 9])
    ..line([16, 23, 16, 30])
    ..line([2, 16, 9, 16])
    ..line([23, 16, 30, 16])
    ..node(16, 16),
  Icons.arrow_drop_up: (p) => p.fill([7, 20, 25, 20, 16, 11], _ink),
  Icons.arrow_left: (p) => p.fill([20, 7, 11, 16, 20, 25], _ink),
  Icons.arrow_drop_down: (p) => p.fill([7, 12, 25, 12, 16, 21], _ink),
  Icons.arrow_right: (p) => p.fill([12, 7, 21, 16, 12, 25], _ink),
  for (final id in const [Icons.chevron_left, Icons.keyboard_arrow_left])
    id: (p) => p.line([20, 8, 12, 16, 20, 24], _ink, 3),
  for (final id in const [Icons.chevron_right, Icons.keyboard_arrow_right])
    id: (p) => p.line([12, 8, 20, 16, 12, 24], _ink, 3),
  for (final id in const [Icons.expand_less, Icons.keyboard_arrow_up])
    id: (p) => p.line([8, 20, 16, 12, 24, 20], _ink, 3),
  for (final id in const [Icons.expand_more, Icons.keyboard_arrow_down])
    id: (p) => p.line([8, 12, 16, 20, 24, 12], _ink, 3),
  Icons.unfold_less: (p) => p
    ..line([9, 5, 16, 12, 23, 5])
    ..line([9, 27, 16, 20, 23, 27]),
  Icons.unfold_more: (p) => p
    ..line([9, 11, 16, 4, 23, 11])
    ..line([9, 21, 16, 28, 23, 21]),
  Icons.east: (p) => p.arrow(4, 16, 28, 16),
  Icons.west: (p) => p.arrow(28, 16, 4, 16),
  for (final id in const [Icons.north, Icons.arrow_upward])
    id: (p) => p.arrow(16, 28, 16, 4),
  for (final id in const [Icons.south, Icons.arrow_downward])
    id: (p) => p.arrow(16, 4, 16, 28),
  Icons.call_made: (p) => p.arrow(5, 27, 27, 5),
  Icons.subdirectory_arrow_right: (p) => p
    ..line([6, 5, 6, 21], _blue)
    ..arrow(6, 21, 28, 21),
  Icons.more_horiz: (p) {
    for (final x in [6.0, 16.0, 26.0]) {
      p.disc(x, 16, 2.6, _ink);
    }
  },
  Icons.more_vert: (p) {
    for (final y in [6.0, 16.0, 26.0]) {
      p.disc(16, y, 2.6, _ink);
    }
  },
  Icons.drag_indicator: (p) {
    for (final y in [7.0, 16.0, 25.0]) {
      p
        ..disc(11, y, 2.5, _ink)
        ..disc(21, y, 2.5, _ink);
    }
  },
  Icons.drag_handle: (p) => p
    ..line([5, 12, 27, 12], _ink, 3)
    ..line([5, 20, 27, 20], _ink, 3),
  Icons.reorder: (p) => p
    ..line([4, 7, 28, 7])
    ..line([4, 16, 28, 16])
    ..line([4, 25, 28, 25]),
  Icons.clear_all: (p) => p
    ..line([9, 7, 29, 7])
    ..line([6, 16, 26, 16])
    ..line([3, 25, 23, 25], _red),
  Icons.swap_horiz: (p) => p
    ..arrow(4, 10, 28, 10)
    ..arrow(28, 22, 4, 22, _ink),
  for (final id in const [Icons.swap_vert, Icons.swap_vert_outlined])
    id: (p) => p
      ..arrow(10, 28, 10, 4)
      ..arrow(22, 4, 22, 28, _ink),
  Icons.compare_arrows: (p) => p
    ..arrow(2, 10, 18, 10)
    ..arrow(30, 22, 14, 22, _orange)
    ..dashes(16, 2, 16, 30),
  Icons.rotate_left: (p) => p
    ..arc(16, 16, 12, 0, 270, _blue)
    ..head(10, 4, 180)
    ..box(10, 12, 22, 20),
  Icons.rotate_right: (p) => p
    ..arc(16, 16, 12, -90, 270, _blue)
    ..head(22, 4, 0)
    ..box(10, 12, 22, 20),
  for (final id in const [Icons.refresh, Icons.restart_alt])
    id: (p) => p
      ..arc(16, 16, 11, -80, 285, _blue)
      ..head(22, 6, 15),
  Icons.cached: (p) => p
    ..arc(16, 16, 11, -165, 145, _blue)
    ..head(28, 16, 75)
    ..arc(16, 16, 11, 15, 145)
    ..head(4, 16, 255, _ink),
  for (final id in const [Icons.history, Icons.history_toggle_off])
    id: (p) {
      p
        ..arc(16, 16, 12, -150, 300)
        ..head(3, 15, 110, _ink)
        ..line([16, 9, 16, 16, 22, 20], _blue, 3);
      if (id == Icons.history_toggle_off) p.slash();
    },
  Icons.hourglass_empty: (p) => p
    ..shape([6, 4, 26, 4, 26, 8, 8, 24, 8, 28, 24, 28, 24, 24, 6, 8])
    ..fill([10, 9, 22, 9, 16, 15], _orange),
  // Files, pages and clipboard.
  for (final id in const [
    Icons.copy,
    Icons.copy_outlined,
    Icons.copy_all_outlined,
    Icons.file_copy_outlined
  ])
    id: (p) {
      p
        ..line([9, 22, 4, 22, 4, 4, 20, 4, 20, 8])
        ..box(11, 10, 27, 28, _blue);
      if (id == Icons.copy_all_outlined) p.plus(19, 19, 4);
    },
  Icons.delete_outline: (p) => p
    ..line([7, 8, 9, 28, 23, 28, 25, 8], _red)
    ..line([4, 8, 28, 8], _red, 3)
    ..line([12, 4, 20, 4], _red, 3)
    ..line([13, 13, 13, 22], _red)
    ..line([19, 13, 19, 22], _red),
  for (final id in const [
    Icons.edit,
    Icons.edit_outlined,
    Icons.edit_off,
    Icons.edit_off_outlined
  ])
    id: (p) {
      p
        ..shape([4, 28, 6, 20, 23, 3, 29, 9, 12, 26], _blue)
        ..line([6, 20, 12, 26])
        ..line([19, 7, 25, 13], _orange, 3);
      if (id == Icons.edit_off || id == Icons.edit_off_outlined) p.slash();
    },
  Icons.picture_as_pdf_outlined: (p) {
    p.page();
    _pdfMark(p);
  },
  Icons.description_outlined: (p) => p
    ..page()
    ..line([11, 14, 21, 14], _blue)
    ..line([11, 19, 21, 19])
    ..line([11, 24, 17, 24]),
  Icons.article_outlined: (p) => p
    ..box(4, 4, 28, 28)
    ..box(9, 9, 16, 16, _blue)
    ..line([20, 9, 24, 9])
    ..line([20, 15, 24, 15])
    ..line([9, 22, 24, 22]),
  Icons.file_open_outlined: (p) => p
    ..page(3, 3, 18, 25)
    ..arrow(13, 22, 29, 10),
  Icons.post_add_outlined: (p) => p
    ..page(4, 4, 18, 24)
    ..line([9, 14, 17, 14])
    ..line([9, 20, 17, 20])
    ..plus(24, 9, 5),
  Icons.drive_file_rename_outline: (p) {
    p.page(3, 3, 18, 24);
    _pencil(p);
  },
  Icons.drive_file_move_outline: (p) => p
    ..page(3, 3, 17, 24)
    ..arrow(12, 19, 30, 19),
  Icons.open_in_new: (p) => p
    ..line([14, 6, 5, 6, 5, 27, 26, 27, 26, 18])
    ..arrow(14, 18, 28, 4),
  for (final id in const [
    Icons.folder_outlined,
    Icons.folder_delete_outlined,
    Icons.folder_off_outlined,
    Icons.create_new_folder_outlined
  ])
    id: (p) {
      p
        ..shape([3, 26, 3, 6, 12, 6, 15, 10, 29, 10, 29, 26], _orange)
        ..line([3, 11, 16, 11], _orange);
      if (id == Icons.create_new_folder_outlined) p.plus(16, 18, 5);
      if (id == Icons.folder_delete_outlined) p.line([10, 18, 22, 18], _red, 3);
      if (id == Icons.folder_off_outlined) p.slash();
    },
  Icons.attach_file: (p) => p.path(
      (q) => q
        ..moveTo(23, 12)
        ..lineTo(23, 22)
        ..arcToPoint(const Offset(7, 22), radius: const Radius.circular(8))
        ..lineTo(7, 8)
        ..arcToPoint(const Offset(18, 8), radius: const Radius.circular(5.5))
        ..lineTo(18, 21)
        ..arcToPoint(const Offset(12, 21), radius: const Radius.circular(3))
        ..lineTo(12, 10),
      _blue),
  for (final id in const [
    Icons.file_download_outlined,
    Icons.download,
    Icons.download_outlined,
    Icons.file_upload_outlined,
    Icons.ios_share,
    Icons.ios_share_outlined
  ])
    id: (p) {
      p.line([5, 20, 5, 27, 27, 27, 27, 20]);
      if (id == Icons.file_upload_outlined ||
          id == Icons.ios_share ||
          id == Icons.ios_share_outlined) {
        p.arrow(16, 21, 16, 3);
      } else {
        p.arrow(16, 3, 16, 22);
      }
    },
  Icons.upload_file_outlined: (p) => p
    ..page()
    ..arrow(16, 24, 16, 10),
  Icons.cloud_download_outlined: (p) => p
    ..path((q) => q
      ..moveTo(10, 22)
      ..cubicTo(1, 22, 0, 12, 8, 11)
      ..cubicTo(9, 0, 23, 0, 24, 11)
      ..cubicTo(32, 12, 31, 22, 22, 22))
    ..arrow(16, 14, 16, 29),
  Icons.system_update_alt: (p) => p
    ..line([10, 6, 3, 6, 3, 26, 29, 26, 29, 6, 22, 6])
    ..arrow(16, 3, 16, 21),
  Icons.move_to_inbox_outlined: (p) => p
    ..shape([3, 18, 11, 18, 13, 22, 19, 22, 21, 18, 29, 18, 29, 28, 3, 28])
    ..arrow(16, 3, 16, 17),
  Icons.send: (p) => p
    ..shape([3, 4, 29, 16, 3, 28, 7, 16], _blue)
    ..line([7, 16, 26, 16], _blue),
  Icons.share_outlined: (p) => p
    ..line([24, 6, 7, 16, 24, 26])
    ..disc(7, 16, 4)
    ..disc(24, 6, 4)
    ..disc(24, 26, 4),
  Icons.input_outlined: (p) => p
    ..line([11, 11, 11, 4, 27, 4, 27, 28, 11, 28, 11, 21])
    ..arrow(2, 16, 21, 16),
  Icons.output_outlined: (p) => p
    ..line([21, 11, 21, 4, 5, 4, 5, 28, 21, 28, 21, 21])
    ..arrow(12, 16, 30, 16),
  Icons.compress_outlined: (p) => p
    ..arrow(16, 2, 16, 12)
    ..arrow(16, 30, 16, 20)
    ..line([5, 14, 27, 14])
    ..line([5, 18, 27, 18]),
  // Panels, reading and layout.
  for (final id in const [
    Icons.grid_view,
    Icons.grid_view_outlined,
    Icons.view_compact_outlined
  ])
    id: (p) {
      for (final x in [4.0, 18.0]) {
        for (final y in [4.0, 18.0]) {
          p.box(x, y, x + 10, y + 10, x == y ? _blue : _ink);
        }
      }
      if (id == Icons.view_compact_outlined) p.node(16, 16);
    },
  for (final id in const [Icons.grid_4x4, Icons.grid_on_outlined])
    id: (p) {
      p.box(4, 4, 28, 28);
      for (final i in [12.0, 20.0]) {
        p
          ..line([4, i, 28, i], _soft)
          ..line([i, 4, i, 28], _soft);
      }
      if (id == Icons.grid_on_outlined) p.node(20, 12);
    },
  Icons.view_quilt_outlined: (p) => p
    ..box(3, 5, 29, 27)
    ..line([13, 5, 13, 27])
    ..line([13, 16, 29, 16])
    ..box(3, 5, 13, 27, _blue),
  Icons.view_list_outlined: (p) => p
    ..box(3, 5, 29, 27)
    ..line([3, 12, 29, 12])
    ..line([3, 20, 29, 20])
    ..line([11, 5, 11, 27], _blue),
  Icons.view_day: (p) => p
    ..line([4, 4, 28, 4])
    ..box(4, 9, 28, 23, _blue)
    ..line([4, 28, 28, 28]),
  for (final id in const [Icons.view_column_outlined, Icons.view_column])
    id: (p) => p
      ..box(3, 5, 14, 27, _blue)
      ..box(18, 5, 29, 27),
  Icons.tab: (p) => p
    ..shape([3, 28, 3, 4, 15, 4, 17, 10, 29, 10, 29, 28])
    ..line([4, 10, 16, 10], _blue, 3),
  Icons.stay_current_portrait: (p) => p.box(7, 3, 25, 29, _blue),
  Icons.stay_current_landscape: (p) => p.box(3, 7, 29, 25, _blue),
  Icons.aspect_ratio: (p) => p
    ..box(3, 6, 29, 26)
    ..line([9, 17, 9, 11, 15, 11], _blue)
    ..line([17, 21, 23, 21, 23, 15], _blue),
  Icons.fit_screen: (p) {
    _corners(p, _ink);
    p.box(9, 11, 23, 21, _blue);
  },
  for (final id in const [
    Icons.photo_size_select_large,
    Icons.photo_size_select_small
  ])
    id: (p) {
      _corners(p, _ink);
      final end = id == Icons.photo_size_select_small ? 16.0 : 24.0;
      p.box(8, 32 - end, end, 24, _blue);
    },
  Icons.book_outlined: (p) => p
    ..box(6, 3, 26, 29)
    ..line([12, 3, 12, 29], _blue, 3)
    ..line([16, 9, 22, 9]),
  Icons.menu_book_outlined: (p) => p
    ..shape([3, 5, 16, 9, 29, 5, 29, 24, 16, 28, 3, 24])
    ..line([16, 9, 16, 28], _blue)
    ..line([7, 12, 12, 14], _soft)
    ..line([20, 14, 25, 12], _soft),
  Icons.bookmark_border: (p) =>
      p.shape([8, 4, 24, 4, 24, 28, 16, 22, 8, 28], _blue),
  Icons.bookmarks_outlined: (p) => p
    ..shape([5, 8, 21, 8, 21, 28, 13, 23, 5, 28], _blue)
    ..line([10, 3, 27, 3, 27, 23]),
  for (final id in const [
    Icons.collections_bookmark_outlined,
    Icons.library_books_outlined
  ])
    id: (p) {
      p
        ..line([4, 9, 4, 28, 23, 28])
        ..box(9, 4, 28, 23, _blue);
      if (id == Icons.collections_bookmark_outlined) {
        p.fill([15, 5, 22, 5, 22, 17, 18, 14, 15, 17], _orange);
      } else {
        p
          ..line([14, 10, 23, 10])
          ..line([14, 16, 20, 16]);
      }
    },
  Icons.toc: (p) {
    for (final y in [7.0, 16.0, 25.0]) {
      p
        ..line([4, y, 18, y])
        ..node(26, y, _blue);
    }
  },
  for (final id in const [
    Icons.visibility,
    Icons.visibility_outlined,
    Icons.visibility_off,
    Icons.visibility_off_outlined,
  ])
    id: (p) {
      _eye(p, _ink);
      if (id == Icons.visibility_off || id == Icons.visibility_off_outlined) {
        p.slash();
      } else {
        p.disc(16, 16, 4, _blue);
      }
    },
  Icons.manage_search: (p) => p
    ..line([3, 6, 24, 6])
    ..line([3, 13, 9, 13])
    ..line([3, 20, 8, 20])
    ..circle(19, 17, 7, _blue)
    ..line([24, 22, 29, 27], _blue, 3),
  Icons.search_off: (p) {
    _lens(p, 13, 13, 10);
    p.slash();
  },
  Icons.find_replace: (p) {
    _lens(p, 12, 12, 9);
    p.arrow(4, 26, 19, 26);
  },
  Icons.filter_list: (p) => p
    ..line([3, 7, 29, 7])
    ..line([8, 16, 24, 16])
    ..line([13, 25, 19, 25], _blue, 3),
  for (final id in const [
    Icons.filter_alt_outlined,
    Icons.filter_alt_off_outlined
  ])
    id: (p) {
      p.shape([3, 5, 29, 5, 19, 17, 19, 25, 13, 28, 13, 17], _blue);
      if (id == Icons.filter_alt_off_outlined) p.slash();
    },
  Icons.sort_by_alpha: (p) => p
    ..letterA(4, 17, 13)
    ..line([5, 21, 15, 21, 5, 28, 15, 28])
    ..arrow(24, 5, 24, 28),
  Icons.label_outline: (p) => _tag(p),
  Icons.tag: (p) => p
    ..line([12, 4, 8, 28], _blue)
    ..line([23, 4, 19, 28], _blue)
    ..line([5, 11, 28, 11])
    ..line([4, 21, 27, 21]),
  Icons.push_pin_outlined: (p) => p
    ..shape([10, 4, 22, 4, 20, 14, 26, 20, 6, 20, 12, 14], _blue)
    ..line([16, 20, 16, 29]),
  // Appearance and text properties.
  for (final id in const [Icons.color_lens_outlined, Icons.palette_outlined])
    id: (p) => p
      ..path((q) => q
        ..moveTo(18, 29)
        ..cubicTo(1, 29, -2, 6, 14, 3)
        ..cubicTo(29, 0, 35, 22, 24, 20)
        ..cubicTo(15, 17, 26, 29, 18, 29))
      ..disc(9, 15, 2.8, _orange)
      ..disc(15, 9, 2.8)
      ..disc(23, 12, 2.8, _red)
      ..disc(14, 22, 2, _ink),
  Icons.colorize: (p) => p
    ..shape([4, 28, 6, 20, 17, 9, 23, 15, 12, 26], _blue)
    ..line([14, 6, 26, 18])
    ..line([21, 11, 27, 5], _ink, 6),
  Icons.brush_outlined: (p) => p
    ..shape([10, 17, 24, 3, 29, 8, 15, 22], _blue)
    ..fill([4, 28, 7, 18, 14, 25], _orange)
    ..line([15, 12, 20, 17]),
  Icons.opacity: (p) => p
    ..path(
        (q) => q
          ..moveTo(16, 3)
          ..quadraticBezierTo(6, 14, 6, 19)
          ..arcToPoint(const Offset(26, 19),
              radius: const Radius.circular(10), clockwise: false)
          ..quadraticBezierTo(26, 14, 16, 3),
        _blue)
    ..fill([8, 19, 24, 19, 22, 25, 16, 28, 10, 25], _blue, .6),
  Icons.format_color_fill: (p) => p
    ..shape([4, 16, 14, 6, 25, 17, 15, 27])
    ..line([7, 3, 16, 12])
    ..fill([5, 16, 24, 16, 15, 26], _blue, .6)
    ..disc(26, 25, 3),
  Icons.format_color_reset_outlined: (p) {
    _art[Icons.opacity]!(p);
    p.slash();
  },
  Icons.format_color_text: (p) => p
    ..letterA(9, 22, 18)
    ..line([5, 28, 27, 28], _ink, 4),
  Icons.text_format: (p) => p
    ..letterA(9, 21, 17)
    ..line([5, 27, 27, 27], _blue, 3),
  Icons.font_download_outlined: (p) => p
    ..box(4, 4, 28, 28)
    ..letterA(9, 24, 17, _blue),
  Icons.title: (p) => p
    ..line([5, 6, 27, 6], _blue, 3)
    ..line([16, 6, 16, 27], _blue, 3),
  Icons.format_size: (p) => p
    ..letterA(2, 26, 11)
    ..letterA(12, 26, 21, _blue),
  for (final id in const [Icons.text_increase, Icons.text_decrease])
    id: (p) {
      p.letterA(3, 26, 18);
      if (id == Icons.text_increase) {
        p.plus(24, 10, 5);
      } else {
        p.line([19, 10, 29, 10], _blue, 3);
      }
    },
  Icons.wrap_text: (p) => p
    ..line([4, 6, 28, 6])
    ..line([4, 14, 22, 14], _blue)
    ..arc(22, 20, 6, -90, 180, _blue)
    ..arrow(22, 26, 10, 26),
  for (final id in const [
    Icons.format_align_left,
    Icons.format_align_right,
    Icons.format_align_center
  ])
    id: (p) {
      final x = id == Icons.format_align_left
          ? 4.0
          : id == Icons.format_align_right
              ? 14.0
              : 9.0;
      p
        ..line([4, 6, 28, 6])
        ..line([x, 13, x + 14, 13], _blue)
        ..line([4, 20, 28, 20])
        ..line([x, 27, x + 14, 27], _blue);
    },
  for (final pair in const [
    (Icons.align_horizontal_left, 0),
    (Icons.align_horizontal_right, 2),
    (Icons.align_horizontal_center, 1),
    (Icons.align_vertical_top, 0),
    (Icons.align_vertical_bottom, 2),
    (Icons.align_vertical_center, 1),
    (Icons.vertical_align_top, 0),
    (Icons.vertical_align_bottom, 2),
    (Icons.vertical_align_center, 1)
  ])
    pair.$1: (p) {
      if (const [
        Icons.align_horizontal_left,
        Icons.align_horizontal_right,
        Icons.align_horizontal_center
      ].contains(pair.$1)) {
        p.transpose();
      }
      final k = pair.$2;
      final y = 4.0 + 12 * k;
      p
        ..line([3, y, 29, y], _orange)
        ..box(7, 5.0 + 2 * k, 13, 23.0 + 2 * k, _blue)
        ..box(19, 5.0 + 6 * k, 25, 15.0 + 6 * k);
    },
  for (final id in const [
    Icons.horizontal_distribute,
    Icons.vertical_distribute
  ])
    id: (p) {
      if (id == Icons.vertical_distribute) p.transpose();
      p
        ..line([4, 4, 4, 28])
        ..line([28, 4, 28, 28])
        ..box(13, 8, 19, 24, _blue)
        ..node(8, 16)
        ..node(24, 16);
    },
  for (final id in const [Icons.flip_to_front, Icons.flip_to_back])
    id: (p) {
      final front = id == Icons.flip_to_front;
      p
        ..line([10, 20, 4, 20, 4, 4, 20, 4, 20, 10], front ? _soft : _blue)
        ..box(11, 11, 28, 28, front ? _blue : _ink);
    },
  for (final id in const [Icons.group_work_outlined, Icons.workspaces_outline])
    id: (p) {
      if (id == Icons.group_work_outlined) _corners(p, _ink);
      p
        ..circle(12, 12, 5, _blue)
        ..box(16, 16, 24, 24, _orange);
    },
  for (final id in const [
    Icons.add_location_alt_outlined,
    Icons.wrong_location_outlined
  ])
    id: (p) {
      p
        ..line([4, 7, 15, 22, 28, 13], _blue)
        ..node(15, 22);
      if (id == Icons.add_location_alt_outlined) {
        p.plus(21, 8, 5);
      } else {
        p
          ..line([17, 4, 25, 12], _red)
          ..line([17, 12, 25, 4], _red);
      }
    },
  // Tabs, settings, status and diagnostics.
  Icons.clear: (p) => _art[Icons.close]!(p),
  Icons.arrow_back: (p) => p
    ..line([5, 16, 28, 16], _ink, 3)
    ..line([15, 6, 5, 16, 15, 26], _ink, 3),
  Icons.tab_outlined: (p) => _art[Icons.tab]!(p),
  Icons.checklist: (p) => p
    ..tick(8, 9, .6)
    ..tick(8, 23, .6)
    ..line([18, 9, 28, 9])
    ..line([18, 23, 28, 23]),
  Icons.tune: (p) {
    for (final (x, y) in [(11.0, 6.0), (22.0, 16.0), (14.0, 26.0)]) {
      p
        ..line([4, y, 28, y])
        ..disc(x, y, 3.5);
    }
  },
  Icons.settings_outlined: (p) {
    p
      ..circle(16, 16, 10)
      ..circle(16, 16, 4, _blue);
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      p.line([
        16 + 10 * math.cos(a),
        16 + 10 * math.sin(a),
        16 + 13 * math.cos(a),
        16 + 13 * math.sin(a)
      ], _ink, 4);
    }
  },
  Icons.display_settings_outlined: (p) => p
    ..box(3, 4, 29, 23)
    ..line([10, 28, 22, 28])
    ..line([8, 10, 24, 10])
    ..line([8, 17, 24, 17])
    ..disc(12, 10, 3)
    ..disc(20, 17, 3),
  Icons.language: (p) => p
    ..circle(16, 16, 13)
    ..oval(16, 16, 6, 13, _blue)
    ..line([4, 12, 28, 12])
    ..line([4, 20, 28, 20]),
  Icons.light_mode: (p) {
    p.disc(16, 16, 7, _orange);
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      p.line([
        16 + 10 * math.cos(a),
        16 + 10 * math.sin(a),
        16 + 13 * math.cos(a),
        16 + 13 * math.sin(a)
      ], _orange, 2.5);
    }
  },
  Icons.dark_mode: (p) => p.path(
      (q) => q
        ..moveTo(13, 3)
        ..cubicTo(-12, 14, 16, 43, 29, 20)
        ..cubicTo(16, 24, 10, 15, 13, 3),
      _blue,
      _blue,
      .3),
  Icons.brightness_auto: (p) => p
    ..circle(16, 16, 13)
    ..letterA(10, 23, 15, _blue),
  Icons.help_outline: (p) => p
    ..circle(16, 16, 13)
    ..path(
        (q) => q
          ..moveTo(11, 12)
          ..cubicTo(11, 4, 24, 6, 20, 13)
          ..lineTo(16, 17)
          ..lineTo(16, 19),
        _blue)
    ..disc(16, 24, 1.8),
  Icons.error_outline: (p) => p
    ..circle(16, 16, 13, _red)
    ..line([16, 9, 16, 18], _red, 3)
    ..disc(16, 24, 2, _red),
  Icons.warning_amber_rounded: (p) => p
    ..shape([3, 27, 16, 4, 29, 27], _orange, 3)
    ..line([16, 13, 16, 18], _ink, 3)
    ..disc(16, 23, 1.7, _ink),
  Icons.new_releases_outlined: (p) => p
    ..shape([
      16,
      2,
      21,
      6,
      27,
      5,
      27,
      12,
      30,
      16,
      26,
      21,
      27,
      27,
      21,
      26,
      16,
      30,
      11,
      26,
      5,
      27,
      6,
      21,
      2,
      16,
      6,
      11,
      5,
      5,
      11,
      6
    ], _orange)
    ..line([16, 10, 16, 17], _ink, 3)
    ..disc(16, 22, 2, _ink),
  for (final id in const [
    Icons.touch_app,
    Icons.touch_app_outlined,
    Icons.do_not_touch
  ])
    id: (p) {
      p
        ..arc(12, 9, 6, 130, 280, _blue)
        ..shape([
          10,
          19,
          10,
          8,
          14,
          8,
          14,
          15,
          26,
          18,
          24,
          29,
          12,
          29,
          4,
          19,
          6,
          17,
          10,
          21
        ]);
      if (id == Icons.do_not_touch) p.slash();
    },
  Icons.ads_click: (p) {
    p
      ..arc(13, 13, 10, 80, 290, _blue)
      ..disc(13, 13, 4, _orange);
    _cursor(p, 16, 15, .56);
  },
  Icons.keyboard_outlined: (p) {
    p.box(2, 6, 30, 26);
    for (final x in [7.0, 13.0, 19.0, 25.0]) {
      p
        ..disc(x, 11, 1.8, _ink)
        ..disc(x, 16, 1.8, _ink);
    }
    p.line([10, 21, 22, 21], _blue, 3);
  },
  for (final id in const [Icons.build_outlined, Icons.handyman_outlined])
    id: (p) => p
      ..arc(21, 11, 8, -15, 300)
      ..line([23, 4, 18, 10, 22, 14, 29, 9])
      ..line([13, 13, 3, 24, 8, 29, 19, 19], _blue, 3),
  Icons.design_services: (p) => p
    ..shape([3, 23, 23, 3, 29, 9, 9, 29], _blue)
    ..line([7, 5, 27, 25], _orange, 4)
    ..line([20, 7, 24, 11]),
  Icons.science_outlined: (p) => p
    ..line([9, 4, 23, 4])
    ..line([12, 4, 12, 13, 4, 27, 28, 27, 20, 13, 20, 4])
    ..fill([10, 19, 22, 19, 26, 26, 6, 26], _blue, .6),
  Icons.auto_awesome: (p) => p
    ..fill(
        [12, 4, 15, 14, 24, 17, 15, 20, 12, 30, 9, 20, 1, 17, 9, 14], _orange)
    ..plus(25, 7, 4),
  Icons.bug_report_outlined: (p) {
    p
      ..oval(16, 18, 8, 10, _ink, _blue)
      ..line([11, 4, 16, 9, 21, 4])
      ..line([16, 16, 16, 27]);
    for (final y in [12.0, 18.0, 24.0]) {
      p
        ..line([4, y, 8, y])
        ..line([24, y, 28, y]);
    }
  },
  Icons.memory: (p) {
    p
      ..box(6, 6, 26, 26)
      ..box(11, 11, 21, 21, _blue);
    for (final i in [10.0, 16.0, 22.0]) {
      p
        ..line([i, 3, i, 6])
        ..line([i, 26, i, 29])
        ..line([3, i, 6, i])
        ..line([26, i, 29, i]);
    }
  },
  for (final id in const [Icons.code, Icons.data_object, Icons.developer_mode])
    id: (p) {
      p
        ..line([10, 8, 3, 16, 10, 24])
        ..line([22, 8, 29, 16, 22, 24]);
      if (id == Icons.data_object) {
        p.node(16, 16);
      } else {
        p.line([19, 5, 13, 27], _blue);
      }
    },
  Icons.inventory_2_outlined: (p) => p
    ..box(4, 11, 28, 27)
    ..box(3, 5, 29, 11, _blue)
    ..line([12, 16, 20, 16]),
  // Scanning, collaboration and digital signatures.
  Icons.document_scanner_outlined: (p) {
    _corners(p, _ink);
    p
      ..box(9, 8, 23, 24, _soft)
      ..line([4, 16, 28, 16], _blue, 3);
  },
  for (final id in const [
    Icons.photo_camera_outlined,
    Icons.add_a_photo_outlined
  ])
    id: (p) {
      p
        ..shape([3, 10, 9, 10, 12, 5, 20, 5, 23, 10, 29, 10, 29, 27, 3, 27])
        ..circle(16, 18, 6, _blue);
      if (id == Icons.add_a_photo_outlined) p.plus(25, 23, 5, _orange);
    },
  Icons.input: (p) => p
    ..box(3, 7, 29, 25)
    ..line([12, 10, 12, 22], _blue)
    ..line([9, 10, 15, 10], _blue)
    ..line([9, 22, 15, 22], _blue),
  for (final id in const [
    Icons.comment_outlined,
    Icons.feedback_outlined,
    Icons.forum_outlined
  ])
    id: (p) {
      p
        ..shape([4, 5, 27, 5, 27, 21, 13, 21, 6, 27, 6, 21, 4, 21])
        ..line([9, 11, 22, 11], _blue)
        ..line([9, 16, 17, 16], _blue);
      if (id == Icons.forum_outlined) {
        p.line([15, 25, 23, 25, 29, 29, 29, 16], _soft);
      }
    },
  Icons.person_outline: (p) => p
    ..circle(16, 10, 6, _blue)
    ..arc(16, 28, 12, 180, 180)
    ..line([4, 28, 28, 28]),
  Icons.badge_outlined: (p) => p
    ..box(3, 8, 29, 27)
    ..line([12, 4, 20, 4], _blue, 3)
    ..disc(11, 15, 3)
    ..arc(11, 23, 5, 180, 180, _blue)
    ..line([19, 15, 25, 15])
    ..line([19, 20, 23, 20]),
  for (final id in const [Icons.mail_outline, Icons.mail_lock_outlined])
    id: (p) {
      p
        ..box(3, 6, 29, 26)
        ..line([4, 7, 16, 17, 28, 7], _blue);
      if (id == Icons.mail_lock_outlined) {
        p
          ..arc(24, 21, 4, 180, 180)
          ..fill([18, 21, 30, 21, 30, 29, 18, 29], _orange);
      }
    },
  for (final id in const [
    Icons.lock,
    Icons.lock_outline,
    Icons.lock_open_outlined
  ])
    id: (p) {
      final open = id == Icons.lock_open_outlined;
      p
        ..box(6, 14, 26, 28, _blue)
        ..disc(16, 21, 2.5, _ink);
      if (open) {
        p
          ..arc(23, 9, 6, 180, 180)
          ..line([17, 9, 17, 14]);
      } else {
        p
          ..arc(16, 10, 6, 180, 180)
          ..line([10, 10, 10, 14])
          ..line([22, 10, 22, 14]);
      }
    },
  Icons.key_outlined: (p) => p
    ..circle(10, 13, 7, _orange)
    ..disc(10, 13, 2, _orange)
    ..line([16, 17, 27, 28, 30, 25], _blue, 3)
    ..line([22, 23, 26, 19], _blue, 3),
  Icons.assignment_turned_in_outlined: (p) => p
    ..box(6, 6, 26, 29)
    ..box(11, 3, 21, 9, _blue)
    ..tick(16, 19, .8),
  Icons.verified_user_outlined: (p) => p
    ..path((q) => q
      ..moveTo(4, 8)
      ..lineTo(16, 3)
      ..lineTo(28, 8)
      ..quadraticBezierTo(28, 24, 16, 29)
      ..quadraticBezierTo(4, 24, 4, 8))
    ..tick(16, 15, .8),
  Icons.verified_outlined: (p) => p
    ..circle(16, 16, 13)
    ..tick(),
  Icons.workspace_premium_outlined: (p) => p
    ..line([10, 18, 7, 29, 16, 25, 25, 29, 22, 18], _orange)
    ..circle(16, 12, 9)
    ..tick(16, 12, .65),
};

void _dimension(_Pen p, double x0, double x1, {double y = 13}) {
  final wide = x1 - x0 > 16;
  p
    ..line([x0, y - 6, x0, y + 9], _soft)
    ..line([x1, y - 6, x1, y + 9], _soft)
    ..line([x0 + 3, y, x1 - 3, y], _blue);
  if (wide || p.big) {
    p
      ..head(x0, y, 180)
      ..head(x1, y, 0);
  }
}

/// A pencil in the bottom right corner: the tool changes something.
void _pencil(_Pen p) => p
  ..fill([26, 13, 31, 18, 20, 29, 14, 30, 15, 24], _orange)
  ..line([24, 15, 29, 20], _ink, 1.5);

void _tag(_Pen p, {double top = 7, double bottom = 25}) {
  final m = (top + bottom) / 2;
  p
    ..fill([11, top, 29, top, 29, bottom, 11, bottom, 3, m], _blue, 0.2)
    ..shape([11, top, 29, top, 29, bottom, 11, bottom, 3, m], _blue);
  if (p.big) p.disc(9.5, m, 1.8, _ink);
}

void _pdfMark(_Pen p) => p
  ..fill([3, 11, 19, 11, 19, 20, 3, 20], _red)
  ..line(p.small ? [7, 15.5, 15, 15.5] : [6, 15.5, 16, 15.5], _Ink.top);

void _layer(_Pen p, double y, _Ink ink, double alpha) => p
  ..fill([16, y - 7, 29, y, 16, y + 7, 3, y], ink, alpha)
  ..shape([16, y - 7, 29, y, 16, y + 7, 3, y], ink);

void _cursor(_Pen p, double x, double y, double s) {
  final xy = [
    for (final (i, v) in [
      0.0, 0.0, 0.0, 23.0, 5.5, 18.0, 9.5, 27.0, //
      13.5, 25.0, 9.5, 16.5, 17.0, 16.0,
    ].indexed)
      (i.isEven ? x : y) + v * s,
  ];
  p
    ..fill(xy, _Ink.top)
    ..shape(xy);
}

void _corners(_Pen p, _Ink ink) => p
  ..line([4, 10, 4, 4, 10, 4], ink)
  ..line([22, 4, 28, 4, 28, 10], ink)
  ..line([28, 22, 28, 28, 22, 28], ink)
  ..line([10, 28, 4, 28, 4, 22], ink);

void _eye(_Pen p, _Ink ink) => p
  ..path(
    (q) => q
      ..moveTo(3, 16)
      ..quadraticBezierTo(16, 1, 29, 16)
      ..quadraticBezierTo(16, 31, 3, 16)
      ..close(),
    ink,
  )
  ..disc(16, 16, 4.5, ink);

void _lens(_Pen p, double x, double y, double r) => p
  ..disc(x, y, r, _blue, 0.15)
  ..circle(x, y, r)
  ..line([x + r * 0.75, y + r * 0.75, 29, 29], _ink, 3.5);

void _disk(_Pen p, double x, double y, double s) {
  final r = x + s, b = y + s;
  p
    ..fill([x, y, r - 5, y, r, y + 5, r, b, x, b], _blue, 0.3)
    ..shape([x, y, r - 5, y, r, y + 5, r, b, x, b], _blue)
    ..fill([x + 6, y, r - 7, y, r - 7, y + 7, x + 6, y + 7], _blue)
    ..fill([x + 5, b - 10, r - 5, b - 10, r - 5, b, x + 5, b], _Ink.top);
}

extension _Symbols on _Pen {
  void transpose() {
    canvas.translate(32, 0);
    canvas.rotate(math.pi / 2);
  }

  void box(double l, double t, double r, double b, [_Ink ink = _ink]) =>
      shape([l, t, r, t, r, b, l, b], ink);
  void slash() => line([4, 4, 28, 28], _red, 3);
  void tick([double x = 16, double y = 16, double s = 1]) => line(
      [x - 8 * s, y, x - 2 * s, y + 6 * s, x + 9 * s, y - 6 * s], _blue, 3);
  void plus(double x, double y, [double r = 6, _Ink ink = _blue]) {
    line([x - r, y, x + r, y], ink, 3);
    line([x, y - r, x, y + r], ink, 3);
  }
}
