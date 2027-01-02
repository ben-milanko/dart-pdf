import 'dart:async';
import 'dart:convert' show base64UrlEncode;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show Sha256;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart' show PdfTextMatch;

import '../page_geometry.dart';
import '../renderer.dart';
import '../text_selection_geometry.dart';
import 'digital_signature.dart';
import 'edit_history.dart';
import 'editing_annotation_clipboard.dart';
import 'editing_page_clipboard.dart';
import 'editing_mode.dart';
import 'editing_preferences.dart';
import 'editing_snapshot_clipboard.dart';
import 'editing_tool_behavior.dart';
import 'form_secret_store.dart';
import 'ink_draft.dart';
import 'line_style.dart';
import 'models/custom_stamp.dart';
import 'models/ink_signature.dart';
import 'models/measurement_scale.dart';
import 'models/prompts.dart';
import 'page_currency.dart';
import 'paste_routing.dart';
import 'saved_annotation.dart';
import 'selection_manipulation.dart';
import 'signature_validation_worker.dart';
import 'text_edit_session.dart';
import 'thumbnail_cache.dart';

PdfEmbeddableImage _decodeEmbeddableImage(Uint8List bytes) =>
    PdfEmbeddableImage.decode(bytes);

Map<String, Object?> _replaceDocumentColorsOnWorker(
  Map<String, Object?> message,
) {
  final document = PdfDocument.open(
    message['bytes']! as Uint8List,
    password: message['password']! as String,
  );
  final editor = PdfEditor(document);
  var count = message['includePageContent'] == false
      ? 0
      : editor.replaceColorsOnPages(
          (message['pages']! as List).cast<int>(),
          finds: (message['finds']! as List).cast<int>(),
          replace: message['replace']! as int,
          tolerance: message['tolerance']! as int,
          fill: message['fill']! as bool,
          stroke: message['stroke']! as bool,
          transparent: message['transparent']! as bool,
        );
  for (final slot in (message['annotations'] as List? ?? const [])) {
    final page = (slot as List)[0] as int;
    final annotation = document.page(page).annotations[slot[1] as int];
    count += editor.replaceAnnotationColors(
      page,
      annotation,
      finds: (message['finds']! as List).cast<int>(),
      replace: message['replace']! as int,
      tolerance: message['tolerance']! as int,
      fill: message['fill']! as bool,
      stroke: message['stroke']! as bool,
      transparent: message['transparent']! as bool,
    );
  }
  if (count == 0 || !editor.hasChanges) {
    return const {'count': 0};
  }
  return {
    'count': count,
    'bytes': editor.save(),
    'visualPages': editor.impact.visualPages?.toList(),
    'contentPages': editor.impact.contentPages?.toList(),
    'annotationPages': editor.impact.annotationPages?.toList(),
    'pageStructureChanged': editor.impact.pageStructureChanged,
    'destructive': editor.impact.destructive,
  };
}

Map<String, String> _normalizeStampTemplateValues(Map<String, String> values) {
  final normalized = <String, String>{};
  for (final entry in values.entries) {
    final key = entry.key.trim().toLowerCase();
    if (key.isEmpty) continue;
    normalized[key] = entry.value;
  }
  return Map.unmodifiable(normalized);
}

String _nextSavedName(
    String? requested, String fallback, Iterable<String> existing) {
  final trimmed = requested?.trim() ?? '';
  if (trimmed.isNotEmpty) return trimmed;
  final used = existing.toSet();
  var number = 1;
  while (used.contains('$fallback $number')) {
    number++;
  }
  return '$fallback $number';
}

/// The text formats toggled by Ctrl/⌘+B, I, and U.
enum PdfTextFormatting { bold, italic, underline }

/// The pivot used when rotating an annotation selection.
enum PdfAnnotationRotationMode { selectionCenter, individualCenters }

/// The annotation tools a [PdfEditingController] can arm.
///
/// Text markups (highlight, underline, strike-out, squiggly) are not
/// tools - they act on the viewer's current text selection through
/// [PdfEditingController.addMarkup]. [highlight] is the Draw group's
/// freehand highlighter.
enum PdfEditTool {
  /// Tap to select an annotation; drag it to move, drag its handles to
  /// resize.
  select,

  /// Freehand drawing. Strokes accumulate in the controller until
  /// [PdfEditingController.finishInk] commits them as one Ink annotation.
  ink,

  /// Freehand highlight. Like [ink], but with a separate highlighter style
  /// scope so it defaults to a broad translucent yellow stroke and remembers
  /// later user changes independently of the pen.
  highlight,

  /// Drag (or tap) over ink strokes to delete them. Whole-annotation:
  /// every Ink annotation the pointer crosses is removed; one swipe is
  /// one undo step. Pointer-kind rules mirror the ink tool's
  /// ([PdfEditingController.fingerDrawsInk]): in stylus mode only the
  /// pen erases and fingers keep scrolling.
  eraser,

  /// Drag out a rectangle (/Square) annotation.
  rectangle,

  /// Drag out an ellipse (/Circle) annotation.
  ellipse,

  /// Drag a straight line (/Line) annotation.
  line,

  /// Drag a straight line with a closed arrow ending (/Line /LE).
  arrow,

  /// Drag to create a sampled multi-segment /PolyLine annotation.
  polyline,

  /// Drag to create a sampled closed /Polygon annotation.
  polygon,

  /// Drag out a rectangular cloudy /Polygon annotation.
  cloudPolygon,

  /// Drag a straight segment whose real-world length is shown live and
  /// stamped as a /Line measurement (§12.9). Needs an active
  /// [PdfEditingController.measurementScale].
  measureDistance,

  /// Place a multi-segment /PolyLine measurement whose running real-world
  /// perimeter (sum of segment lengths) is shown live.
  measurePerimeter,

  /// Place a closed /Polygon measurement whose real-world area is shown
  /// live.
  measureArea,

  /// Drag a straight segment read as a slope (rise/run): the inclination
  /// above horizontal, in degrees, is shown live and stamped as a /Line
  /// takeoff measurement.
  measureSlope,

  /// Click three points - arm end, vertex, arm end - to measure the
  /// interior angle (degrees) at the middle vertex. Auto-finishes on the
  /// third click; stamped as a /PolyLine takeoff measurement.
  measureAngle,

  /// Click three points on a circular arc - start, a point on the arc, end
  /// - to measure its swept length. Auto-finishes on the third click;
  /// stamped as a /PolyLine takeoff measurement.
  measureArc,

  /// Place a closed /Polygon, then enter a depth, to measure a volume
  /// (area × depth). Stamped as a /Polygon takeoff measurement carrying the
  /// depth.
  measureVolume,

  /// Drag a dimension line, then type the value it reads - `12'-6"`,
  /// `3.2 m`, `TYP.` - instead of the one computed from the scale. Stamped
  /// as a /Line measurement whose caption is that value (kept in /Takeoff
  /// /Value), so it works on an uncalibrated sheet and totals like any
  /// other measurement. With a [PdfEditingController.measurementScale] the
  /// prompt starts at the scaled length.
  measureCustom,

  /// Drag a straight segment of known real-world length to calibrate the
  /// [PdfEditingController.measurementScale]. On release the editor asks
  /// how long the drawn segment is and derives the scale from it (the
  /// "two-point calibration" flow); nothing is stamped on the page.
  calibrate,

  /// Drag out a box, then type the text shown inside it (/FreeText).
  freeText,

  /// Drag from the terminus you're pointing at to where the text box goes,
  /// then type the text (a /FreeText callout with a leader line and arrow,
  /// like Bluebeam's Callout tool).
  callout,

  /// Drag a revision cloud around the area to mark, then type the note
  /// (Bluebeam's Cloud+): one callout whose leader runs from the note to the
  /// cloud. Scallops are sized by [PdfEditingPreferences.lineScale]; the
  /// properties panel switches the cloud to a plain polygon (and dashes it)
  /// and back. Drag the note to move it alone, the cloud to move both.
  cloudCallout,

  /// Tap to place a sticky note (/Text).
  note,

  /// Rubber stamps (/Stamp). With a [PdfEditingController.activeStamp]
  /// a tap places it; otherwise drag out a box and type the caption.
  stamp,

  /// Tap to drop a check-mark and keep a running tally, like Bluebeam's
  /// count tool. Each tap places a /Stamp check-mark annotation (so it can
  /// be moved, resized, and deleted); [PdfEditingController.checkMarkCount]
  /// is the live total.
  count,

  /// Tap to place the saved hand-drawn signature
  /// ([PdfEditingPreferences.signature]) as an Ink annotation.
  signature,

  /// Insert a raster image (PNG or JPEG). Tapping places it at a default
  /// size; dragging out a box fits it within the box. The picked image
  /// comes from [PdfViewer.imagePicker] - **that callback must be wired**
  /// for this tool to do anything. Without it the stock [PdfEditingToolbar]
  /// hides the tool, and arming it directly is a no-op on tap/drag.
  /// The image becomes a /Stamp annotation, so it can be moved, resized,
  /// rotated, and deleted like any other annotation.
  image,

  /// Tap to select a page content element (text run, path, image); the
  /// selection can be deleted, text can be rewritten, and images can be
  /// replaced. Edits remove from the page's content stream itself; replacement
  /// images are inserted as movable image stamps.
  content,

  /// Delete page content inside a region, like Bluebeam's
  /// content erase/delete tool. A drag rubber-bands a rectangle; a tap starts
  /// (and each further tap extends) a free-form polygon lasso, finished by a
  /// double-tap. This edits the page's content stream directly and ignores
  /// annotations.
  contentDelete,

  /// Interactive forms: tap a field widget to fill it (text fields open
  /// an inline editor, check boxes and radio buttons toggle, choice
  /// fields offer their options), drag on empty page area to add a new
  /// field of [PdfEditingController.newFormFieldKind], right-click a
  /// widget for rename/convert/delete.
  form,

  /// Mark regions for redaction. Drag out a rectangle (mouse from empty
  /// page area; touch long-press-drag) to mark a /Redact region, or use
  /// [PdfEditingController.addRedactionQuads] to mark the current text
  /// selection. Marks render as a hatched preview until burned with
  /// [PdfEditingController.applyRedactions], which is irreversible.
  redact,

  /// Drag out a rectangle - or tap out a polygon, double-tapping to finish,
  /// like the cloud tool - to capture that region of the page as a raster
  /// image, like Bluebeam's Snapshot. A traced polygon cuts the capture to
  /// its shape ([PdfSnapshot.pagePolygon]). The captured PNG is rendered through
  /// [PdfEditingController.captureSnapshot] and handed to
  /// [PdfViewer.onSnapshot] - typically to copy it to the clipboard, save,
  /// or share it; with no handler the tool does nothing. It only reads the
  /// page: no annotation or page content is written.
  snapshot,

  /// Drag out a rectangle to place a **visible digital-signature** box, the
  /// way Acrobat and Bluebeam let you draw where the signature appears. On
  /// release the host's [PdfViewer.onPlaceSignature] handler runs with the
  /// page and the box (in PDF user space) to collect an identity/appearance
  /// and cryptographically sign into that rectangle
  /// (via [PdfEditingController.addKeylessSignature] et al. with a
  /// [PdfSignatureAppearance]). With no handler the tool does nothing.
  signatureBox,

  /// Drag out a rectangle (or use the current text selection) to add a
  /// hyperlink. On release the Add-link dialog collects the target - an
  /// external URL or a page in this same document - and a /Link annotation
  /// is created over the region ([PdfEditingController.addLink]).
  link,
}

/// Text-markup tools for [PdfEditingController.markupTool] and
/// [PdfEditingController.addMarkup].
enum PdfMarkupKind { highlight, underline, strikeOut, squiggly }

/// Where a hyperlink created by the link tool points: either an external
/// [PdfLinkTarget.uri] (a web address, `mailto:`, or app scheme) or an
/// in-document jump to a [PdfLinkTarget.page] (a whole-page fit) or a more
/// specific [PdfLinkTarget.destination] (a position, zoom, or rectangle).
///
/// Consumed by [PdfEditingController.addLink] and
/// [PdfEditingController.addLinkToSelection]; produced by the Add-link dialog
/// ([showPdfAddLinkDialog]).
class PdfLinkTarget {
  const PdfLinkTarget._(this.uri, this.page, this.destination);

  /// An external link to [uri].
  const PdfLinkTarget.uri(String uri) : this._(uri, null, null);

  /// An internal link to the top of [page] (zero-based), fit to the window.
  const PdfLinkTarget.page(int page) : this._(null, page, null);

  /// An internal link to an explicit [destination] (a specific view).
  const PdfLinkTarget.destination(PdfExplicitDestination destination)
      : this._(null, null, destination);

  /// The external URI, or null for an internal link.
  final String? uri;

  /// The zero-based target page for a whole-page internal link, or null.
  final int? page;

  /// The explicit destination for a precise internal link, or null.
  final PdfExplicitDestination? destination;

  /// Whether this points outside the document (a [uri]).
  bool get isExternal => uri != null;
}

/// Host veto over which annotations the editing UI may change - see
/// [PdfEditingController.canEditAnnotation].
typedef PdfAnnotationEditPredicate = bool Function(PdfAnnotation annotation);

/// The field kinds the form tool can create (and convert fields to) -
/// every [PdfFieldType] with creation support in [PdfEditor].
enum PdfFormFieldKind {
  text,
  checkBox,
  pushButton,

  /// A radio group; the form tool creates it with one button and
  /// [PdfEditingController.addFormRadioButton] adds the rest.
  radioGroup,

  /// A drop-down; options are edited with
  /// [PdfEditingController.setFormFieldOptions].
  comboBox,

  /// A scrolling list; options are edited with
  /// [PdfEditingController.setFormFieldOptions].
  listBox,

  /// An empty signature field, placed for someone to sign later.
  signature;

  /// The [PdfFieldType] this kind creates.
  PdfFieldType get fieldType => switch (this) {
        text => PdfFieldType.text,
        checkBox => PdfFieldType.checkBox,
        pushButton => PdfFieldType.pushButton,
        radioGroup => PdfFieldType.radioGroup,
        comboBox => PdfFieldType.comboBox,
        listBox => PdfFieldType.listBox,
        signature => PdfFieldType.signature,
      };

  /// The kind creating [type], or null for [PdfFieldType.unknown].
  static PdfFormFieldKind? of(PdfFieldType type) {
    for (final kind in values) {
      if (kind.fieldType == type) return kind;
    }
    return null;
  }
}

/// The text styling of a form text field, read from its /DA, /Q and /Ff -
/// what the form-field style controls reflect and edit
/// ([PdfEditingController.selectedFormFieldStyle]).
class PdfFormFieldStyle {
  const PdfFormFieldStyle({
    required this.font,
    required this.size,
    required this.autoSize,
    required this.color,
    required this.align,
    required this.multiline,
    this.supportsMultiline = true,
    this.fontDisplayName,
  });

  /// The nearest base-14 face, resolved through /DR when available.
  /// Carries the bold/italic state used by the standard style toggles;
  /// it is not necessarily the actual font used by the field.
  final PdfStandardFont font;

  /// The actual non-standard font name from /DR, without a PDF subset tag.
  /// Null for standard fonts, whose controls use the usual family label.
  final String? fontDisplayName;

  /// The field's font label, not the standard-face fallback for custom fonts.
  String get fontLabel => fontDisplayName ?? font.family.label;

  /// The /DA font size in points; when [autoSize] this is a readable
  /// stand-in (the stored size is 0).
  final double size;

  /// Whether the field auto-sizes its text (the /DA size is 0).
  final bool autoSize;

  /// The /DA text colour (opaque).
  final Color color;

  /// The /Q alignment.
  final PdfTextAlign align;

  /// Whether the field wraps over multiple lines (/Ff multiline flag).
  final bool multiline;

  /// Whether [multiline] applies - true for a text field, false for a
  /// choice field (dropdown or list box), whose styling is the /DA and /Q
  /// only.
  final bool supportsMultiline;

  /// Reads [field]'s style from its /DA, /Q and /Ff.
  factory PdfFormFieldStyle.of(PdfFormField field) {
    final name = RegExp(r'/(\S+)\s+[\d.]+\s+Tf')
            .firstMatch(field.defaultAppearance ?? '')
            ?.group(1) ??
        'Helv';
    final cos = field.form.document.cos;
    final fonts = cos.resolve(field.form.defaultResources?['Font']);
    final resource = fonts is CosDictionary ? cos.resolve(fonts[name]) : null;
    final baseFont =
        resource is CosDictionary ? cos.resolve(resource['BaseFont']) : null;
    // /DA names resource keys (often F0/F1), not font families. Follow /DR
    // before choosing a label or interpreting bold/italic. Metadata is enough:
    // rebuilding the controls must not decode and parse entire font programs.
    final actualName = (baseFont is CosName ? baseFont.value : name)
        .replaceFirst(RegExp(r'^[A-Z]{6}\+'), '');
    final standard = PdfStandardFont.fromName(actualName);
    final isStandard = baseFont is CosName
        ? PdfStandardFont.values.any((f) => f.baseFont == actualName)
        : PdfStandardFont.tryFromName(actualName) != null;
    final size = field.appearanceFontSize;
    return PdfFormFieldStyle(
      font: standard,
      fontDisplayName: isStandard ? null : actualName,
      size: size == 0 ? 12 : size,
      autoSize: size == 0,
      color: Color(0xFF000000 | (field.appearanceColor ?? 0)),
      align: PdfTextAlign.values.firstWhere(
        (a) => a.quadding == field.quadding,
        orElse: () => PdfTextAlign.left,
      ),
      multiline: field.isMultiline,
      supportsMultiline: field.type == PdfFieldType.text,
    );
  }
}

/// The byte-level shape of one editor revision transition (an edit, undo, or
/// redo), consumed by the shell to feed the render worker's incremental
/// in-place update instead of restarting it. See
/// [PdfEditingController.lastRevisionDelta].
class PdfWorkerRevisionDelta {
  const PdfWorkerRevisionDelta({
    required this.baseLength,
    required this.newLength,
    required this.changedPages,
    this.impact,
  });

  /// Byte length of the prefix shared with the previous revision. Revisions are
  /// prefixes of one growing buffer, so the worker keeps its buffer up to here
  /// and appends the `newLength - baseLength` bytes that follow. A pure undo
  /// (shrinking to an earlier prefix) has [baseLength] == [newLength].
  final int baseLength;

  /// Byte length of the revision after the transition.
  final int newLength;

  /// Pages whose rendering the transition changed, or null when every page may
  /// have (the worker then clears its per-page caches).
  final Set<int>? changedPages;

  /// The semantic invalidation reported by the editor transaction that
  /// produced this revision. Null only for legacy/external delta producers.
  ///
  /// The render worker needs [changedPages] alone; the viewer consumes the
  /// richer lanes to reconcile page geometry and derived caches incrementally.
  final PdfEditImpact? impact;
}

/// An editing session over a PDF document: applies edits through
/// [PdfEditor], owns the resulting document revisions, and carries the
/// UI state of the editing tools (active tool, color, pending ink
/// strokes, selected annotation).
///
/// Every edit is saved as an incremental update, so each revision's bytes
/// are a strict prefix of the next. Undo and redo therefore cost nothing:
/// the controller keeps one byte buffer and a stack of revision lengths,
/// and undoing just reopens the document on a shorter view of the same
/// bytes.
///
/// Pass the controller to [PdfViewer.editing] and rebuild the viewer with
/// [document] when this controller notifies (the document object changes
/// identity on every edit):
///
/// ```dart
/// ListenableBuilder(
///   listenable: editing,
///   builder: (context, _) => PdfViewer(
///     document: editing.document,
///     controller: viewerController,
///     editing: editing,
///   ),
/// )
/// ```
class PdfEditingController extends ChangeNotifier {
  /// Field names that the stamp editor offers by default for `{{field}}`
  /// placeholders. Apps can add more names with [stampTemplateValues].
  static const stampTemplateBuiltinFields = [
    'date',
    'time',
    'datetime',
    'username',
  ];

  PdfEditingController(
    Uint8List bytes, {
    String password = '',
    PdfEditingPreferences? preferences,
    PdfPageClipboard? pageClipboard,
    PdfSnapshotClipboard? snapshotClipboard,
    PdfAnnotationSnapshotClipboard? annotationClipboard,
    PdfTrustStore? trustStore,
    PdfRevocationClient? revocationClient,
    this.formSecretStore,
  })  : _bytes = bytes,
        _used = bytes.length,
        _password = password,
        _history = PdfEditHistory(bytes.length),
        _document = PdfDocument.open(bytes, password: password),
        _trustStore = trustStore,
        _revocationClient = revocationClient,
        preferences = preferences ?? PdfEditingPreferences(),
        pageClipboard = pageClipboard ?? PdfPageClipboard.instance,
        snapshotClipboard = snapshotClipboard ?? PdfSnapshotClipboard.instance,
        annotationClipboard =
            annotationClipboard ?? PdfAnnotationSnapshotClipboard.instance {
    _history.pushDraft(_inkDraft, _inkDraft);
    this.preferences.addListener(notifyListeners);
    // an open inline text editor previews the panel's live edits
    addListener(_followTextEditSession);
    // rebuild paste affordances live as the shared page clipboard fills or
    // clears - from this controller or from another document tab sharing it
    this.pageClipboard.addListener(notifyListeners);
    // same for the shared snapshot clipboard, so a region captured in one tab
    // lights up Paste-as-vector in every tab
    this.snapshotClipboard.addListener(notifyListeners);
    // and for the shared annotation clipboard, so annotations copied in one
    // tab light up Paste in every tab
    this.annotationClipboard.addListener(notifyListeners);
    if (formSecretStore != null) {
      // the identity of the document as opened: /ID[0], or the SHA-256 of
      // these bytes (written as /ID by the first withheld fill, so a saved
      // copy answers to the same key). /ID[0] is a trailer lookup; the hash
      // is O(file) - ~8 ms/MB on the UI isolate - so it waits for the first
      // thing filed or read under it ([_resolveFormSecretId]).
      _formSecretIdBytes = pdfTrailerPermanentId(_document);
      _openFormSecrets();
    } else {
      _formSecretsRead.complete();
    }
  }

  /// Where password-field values live instead of the PDF (§12.7.4.3), or
  /// null to keep the library default of writing them to /V.
  ///
  /// With a store, [setFormFieldText] on a password field withholds the
  /// value from the file ([PdfFormFilling.setPasswordValue]: no /V, a
  /// fixed-length mask as the appearance) and files it here under
  /// [formSecretDocumentId] + the field name; opening the same document
  /// again restores it for [formFieldTextValue] (the inline editor's
  /// prefill) without touching the document. The store follows the
  /// current revision: undo/redo write the value that revision had.
  final PdfFormSecretStore? formSecretStore;

  /// The opened file's /ID[0], or its fallback identity once
  /// [_resolveFormSecretId] has hashed it.
  Uint8List? _formSecretIdBytes;

  /// The [PdfFormSecretStore] key of this document ([pdfFormSecretDocumentId]
  /// of its trailer /ID, or of the SHA-256 of the opened bytes), or null
  /// without a [formSecretStore]. For a file without /ID the first read
  /// hashes the opened bytes.
  String? get formSecretDocumentId {
    final id = _resolveFormSecretId();
    return id == null ? null : pdfFormSecretDocumentId(id);
  }

  /// The form-secret identity bytes (null without a store), hashing the
  /// bytes as opened ([pdfFallbackDocumentId]) the first time a file without
  /// a trailer /ID needs them - a withheld fill, [forgetFormSecrets], an
  /// undo/redo that moves a stored value, or a store read.
  ///
  /// The hash covers the opened prefix, never the current revision: every
  /// revision appends to that prefix, and the first withheld fill writes
  /// this value as the file's /ID, so later edits must not move it.
  Uint8List? _resolveFormSecretId() {
    if (formSecretStore == null) return null;
    return _formSecretIdBytes ??= pdfFallbackDocumentId(_openedBytes);
  }

  /// Decides at open whether this document's stored values need reading
  /// ([_loadFormSecrets]): only a field the opened file shows as
  /// withheld-and-filled takes one ([_holdsWithheldValue]).
  ///
  /// No /AcroForm: nothing to restore into, decided in O(1). With a trailer
  /// /ID the store is read now, as it always was - the id is free, and the
  /// load parses the form only if the store holds something for it. Without
  /// one, reading the store means hashing the file first, so the decision
  /// waits for the first read of the form's fields ([_decideFormSecretsOn]):
  /// the form layer reads them anyway once a page showing a widget attaches,
  /// or a fill looks a field up, and a password field's prefill needs them
  /// too. The open itself then touches no field, whatever the form holds.
  void _openFormSecrets() {
    _formSecretsPending = _formSecretIdBytes == null;
    final PdfAcroForm? form;
    try {
      form = acroForm;
    } catch (_) {
      // a catalog too broken to read: leave it to the load, as before
      _settleFormSecrets(load: true);
      return;
    }
    if (form == null) {
      _settleFormSecrets(load: false);
    } else if (!_formSecretsPending) {
      _settleFormSecrets(load: true);
    }
  }

  /// Whether this no-/ID document still waits for the first read of its
  /// form fields to decide whether its stored values need reading.
  bool _formSecretsPending = false;

  final Completer<void> _formSecretsRead = Completer<void>();

  /// Ends the open-time decision: reads the store ([_loadFormSecrets]) when
  /// [load], and completes [formSecretsLoaded] either way.
  void _settleFormSecrets({required bool load}) {
    _formSecretsPending = false;
    _formSecretsRead.complete(load ? _loadFormSecrets() : null);
  }

  /// The hook [acroForm] hands [PdfAcroForm.of] while a no-/ID decision is
  /// pending: settles it off the first read of that form's fields.
  ///
  /// [opened] says whether the form is revision 0 - the file as opened, or
  /// as a redaction burn ([_resetTo], which starts a fresh history) left it,
  /// the same bytes [_loadFormSecrets] filters against. Only then do its
  /// fields answer exactly: [fields]`.any(`[_holdsWithheldValue]`)` is the
  /// very test the load applies, orphan widgets the form reconciles
  /// included, and it costs one pass over a list the read just built. A form
  /// read first at a later revision may have lost a field revision 0
  /// withheld (a Flatten from a cover page; undo brings it back), so it
  /// falls back to the eager open's load: the hash and the store read, paid
  /// then rather than at open. Reading revision 0's fields instead would
  /// skip the hash, but on a small file whose bytes are mostly form that
  /// read costs several times the hash it saves.
  void Function(List<PdfFormField>) _decideFormSecretsOn({
    required bool opened,
  }) =>
      (fields) {
        if (!_formSecretsPending) return;
        var load = true;
        if (opened) {
          try {
            load = fields.any(_holdsWithheldValue);
          } catch (_) {
            // a field too broken to read: leave it to the load
          }
        }
        _settleFormSecrets(load: load);
      };

  /// Revision 0's bytes: the file as opened, or as a redaction burn left it.
  Uint8List get _openedBytes =>
      Uint8List.sublistView(_bytes, 0, _history.opened.length);

  /// Settles a pending no-/ID decision now: reads the current revision's
  /// form fields, which runs [_decideFormSecretsOn]. For a caller that needs
  /// the stored values without waiting for the form layer - the
  /// [formSecretsLoaded] getter, a prefill of a field from another
  /// [PdfAcroForm].
  void _settleFormSecretsNow() {
    if (!_formSecretsPending) return;
    try {
      acroForm?.fields;
    } catch (_) {
      // settled below
    }
    if (_formSecretsPending) _settleFormSecrets(load: true);
  }

  /// A password field whose value the file withholds
  /// ([PdfFormFilling.passwordWithheldKey]) - the only kind of field a
  /// [formSecretStore] value is restored into.
  ///
  /// The marker goes first: it is one lookup in the field's own dictionary
  /// (the filler writes it there and nowhere else), while `isPassword` and
  /// `value` resolve inheritable entries up the /Parent chain. Run over
  /// every field of a deep hierarchy (/FT on a root hundreds of levels up),
  /// the other order cost O(fields x depth) - more than the whole-file hash
  /// the no-/ID decision replaced.
  static bool _holdsWithheldValue(PdfFormField field) =>
      field.dict[PdfFormFilling.passwordWithheldKey] ==
          const CosBoolean(true) &&
      field.isPassword &&
      field.value == null;

  /// Whether the form-secret identity has been resolved: at construction
  /// for a file with a trailer /ID, and only on first need for one without.
  @visibleForTesting
  bool get debugFormSecretIdResolved => _formSecretIdBytes != null;

  /// Completes once the [formSecretStore]'s values for this document have
  /// been read (immediately without a store, or when the opened file
  /// withholds no password value).
  ///
  /// A file without a trailer /ID reads the store only once something reads
  /// its form fields - the form layer does as soon as a page showing a
  /// widget attaches. Asking for this future reads them then and there if
  /// nothing has yet.
  Future<void> get formSecretsLoaded {
    _settleFormSecretsNow();
    return _formSecretsRead.future;
  }

  /// The map the next committed revision records, set around a password
  /// fill so [_finishRevision] picks it up.
  Map<String, String>? _pendingSecrets;

  /// Serialises store writes so they land in commit order.
  Future<void> _secretWrites = Future<void>.value();

  /// Completes when every store write issued so far has finished.
  Future<void> get formSecretsSettled => _secretWrites;

  Future<void> _loadFormSecrets() async {
    final store = formSecretStore!;
    Map<String, String> loaded;
    try {
      loaded = await store.readAll(formSecretDocumentId!);
    } catch (_) {
      return; // an unreadable keychain must not break opening the file
    }
    if (_disposed || loaded.isEmpty) return;
    // only fields the file still shows as withheld-and-filled take a value:
    // a stale entry (the field was cleared or refilled elsewhere) is ignored.
    // Revision 0 reopens with the authenticated keys, as an undo does
    final form = PdfAcroForm.of(_openRevision(_openedBytes));
    final usable = <String, String>{};
    loaded.forEach((name, value) {
      final field = form?.fieldNamed(name);
      if (field != null && _holdsWithheldValue(field)) usable[name] = value;
    });
    if (usable.isEmpty) return;
    // names no revision has set; a revision's own value wins
    _history.updateSecrets((secrets) => {...usable, ...secrets});
    notifyListeners();
  }

  /// A text field's value as the editing UI should show it: for a password
  /// field whose value is withheld in the [formSecretStore], the stored
  /// value; otherwise [PdfFormField.value].
  String? formFieldTextValue(PdfFormField field) {
    if (formSecretStore != null && field.isPassword) {
      // a field read off another PdfAcroForm than [acroForm]
      _settleFormSecretsNow();
      final secret = _history.current.secrets[field.name];
      if (secret != null) return secret;
    }
    return field.value;
  }

  /// What a password field's appearance shows once [value] commits - the
  /// same mask [PdfFormFilling] draws, for UI stand-ins such as the
  /// afterimage painted until the new raster lands.
  String formPasswordMask(String value) => formSecretStore == null
      ? PdfFormFilling.maskedPasswordText(value)
      : value.isEmpty
          ? ''
          : '*' * PdfFormFilling.withheldPasswordMaskLength;

  /// Forgets every password value the [formSecretStore] holds for this
  /// document. The file keeps its masked appearances; the editor just no
  /// longer knows the values behind them.
  Future<void> forgetFormSecrets() async {
    final store = formSecretStore;
    if (store == null) return;
    // nothing left to read back
    if (_formSecretsPending) _settleFormSecrets(load: false);
    _history.updateSecrets((_) => const {});
    _queueSecretWrite(() => store.clearDocument(formSecretDocumentId!));
    notifyListeners();
    await _secretWrites;
  }

  void _queueSecretWrite(Future<void> Function() write) {
    _secretWrites = _secretWrites.then((_) async {
      try {
        await write();
      } catch (_) {
        // a failing keychain loses the remembered value, never the edit
      }
    });
  }

  /// Brings the store in line with a move from revision secrets [from] to
  /// [to] (undo/redo).
  void _syncFormSecrets(Map<String, String> from, Map<String, String> to) {
    final store = formSecretStore;
    if (store == null || identical(from, to)) return;
    final id = formSecretDocumentId!;
    for (final name in {...from.keys, ...to.keys}) {
      final value = to[name] ?? '';
      if ((from[name] ?? '') == value) continue;
      _queueSecretWrite(() => value.isEmpty
          ? store.remove(id, name)
          : store.write(id, name, value));
    }
  }

  /// The persisted UI preferences that own the tool styles (stroke width,
  /// font size, opacity, colour, the stylus [PdfEditingPreferences.fingerDrawsInk]
  /// mode, and so on). Read and write them directly - `controller.preferences.
  /// strokeWidth` - since the controller no longer mirrors them. Every change
  /// is saved to the local device and restored on the next session. Pass one
  /// in to share it with the host's chrome (the sidebar-visibility flags live
  /// there too).
  final PdfEditingPreferences preferences;

  /// The clipboard whole copied/cut pages live in, shared across document
  /// tabs so pages copied from one document paste into another. Defaults to
  /// the process-wide [PdfPageClipboard.instance]; pass a private one to
  /// isolate a session. See [copyPages], [cutPages], and [pastePages].
  final PdfPageClipboard pageClipboard;

  /// The clipboard the Snapshot tool's captured vector region lives in, shared
  /// across document tabs so a region captured in one document pastes back as
  /// vector into another (rather than falling back to the raster the capture
  /// also drops on the system clipboard). Defaults to the process-wide
  /// [PdfSnapshotClipboard.instance]; pass a private one to isolate a session.
  /// See [copyVectorSnapshot] and [pasteSnapshot].
  final PdfSnapshotClipboard snapshotClipboard;

  /// The clipboard copied/cut annotations live in, shared across document tabs
  /// so annotations copied in one document paste into another (PDF annotations
  /// don't round-trip the OS clipboard, so nothing else carries them between
  /// tabs). Defaults to the process-wide
  /// [PdfAnnotationSnapshotClipboard.instance]; pass a private one to isolate
  /// a session. See [copySelectedAnnotations], [cutSelectedAnnotations], and
  /// [pasteAnnotations].
  final PdfAnnotationSnapshotClipboard annotationClipboard;

  /// [snapshotClipboard] and [annotationClipboard] as one exclusive pair:
  /// every copy goes through it so the most recent one wins Paste.
  late final PdfInAppClipboard _clipboard =
      PdfInAppClipboard(snapshotClipboard, annotationClipboard);

  /// What an in-app Paste would place - [PdfPasteSource.snapshot] or
  /// [PdfPasteSource.annotations] - or null when neither clipboard holds
  /// anything. [PdfPasteRouter] owns the full order, system clipboard
  /// included.
  PdfPasteSource? get inAppPasteSource => _clipboard.next;

  /// The session's shared page-thumbnail cache (and its viewport-ordered
  /// render queue). Every thumbnail surface - the docked strip, the
  /// full-area page grid - draws from this one cache, so a page rendered for
  /// one is reused by the other and survives a tile scrolling out of view
  /// and back. Lives as long as the session; a new session brings a fresh,
  /// empty cache (render stamps restart at zero, so stale keys can't collide
  /// across sessions). See [PdfThumbnailCache].
  final PdfThumbnailCache thumbnailCache = PdfThumbnailCache();

  bool _notificationPending = false;
  bool _disposed = false;

  /// Page lifecycle callbacks can change editing state while the lazy viewer
  /// is building or laying out (for example, closing an off-screen editor).
  /// Keep the state change immediate, but deliver its UI notification after
  /// that frame so listeners cannot dirty a partially rebuilt page subtree.
  /// Normal input and headless controller use retain synchronous delivery.
  @override
  void notifyListeners() {
    SchedulerBinding? scheduler;
    try {
      scheduler = SchedulerBinding.instance;
    } catch (_) {
      // A controller can be used without installing a Flutter binding.
    }
    if (!_disposed &&
        scheduler?.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      if (_notificationPending) return;
      _notificationPending = true;
      scheduler!.addPostFrameCallback((_) {
        if (_disposed || !_notificationPending) return;
        _notificationPending = false;
        super.notifyListeners();
      });
      return;
    }
    _notificationPending = false;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _notificationPending = false;
    _settlePick(null);
    _inkTimer?.cancel();
    _flashTimer?.cancel();
    pageCurrency.clear();
    _changeFeed?.close();
    thumbnailCache.dispose();
    preferences.removeListener(notifyListeners);
    pageClipboard.removeListener(notifyListeners);
    snapshotClipboard.removeListener(notifyListeners);
    annotationClipboard.removeListener(notifyListeners);
    super.dispose();
  }

  final String _password;

  /// The full byte buffer; revisions are prefixes of it.
  Uint8List _bytes;

  /// Bytes of [_bytes] that hold document data. The buffer may be larger:
  /// [_commitSavedTail] over-allocates so appends amortise, so `_bytes.length`
  /// is capacity, not content.
  int _used;

  /// One record per revision (byte length, impact, form secrets), the undo
  /// floor a remote replay raises, and the draft layers - buffered ink, a
  /// placement in progress - that undo consumes before the byte history.
  final PdfEditHistory _history;

  /// Render stamps: how many times each page's rendering has changed.
  /// [_renderStampEpoch] counts the all-pages bumps (structural edits,
  /// unknown-page edits) so they don't iterate a large document.
  final Map<Object, int> _renderStamps = {};
  int _renderStampEpoch = 0;

  /// Counts revisions (commits, undos, redos) that moved pages between
  /// indices. A pure reorder reports no visual pages - every page still
  /// renders the same - so it leaves the render stamps alone, but anything
  /// keyed by page *index* (the disk thumbnail tier) is wrong past one.
  int _pageStructureEpoch = 0;
  final Map<Object, int> _contentRenderStamps = {};
  int _contentRenderStampEpoch = 0;

  Object _pageStampKey(int pageIndex) {
    final page = _page(pageIndex);
    final ref = _document.cos.referenceTo(page.dict);
    return ref == null
        ? ('page-slot', pageIndex)
        : (ref.objectNumber, ref.generation);
  }

  /// Advances the render stamps for a revision with [impact] landing or
  /// being reverted.
  /// Pending visual results of committed revisions - the editing overlay's
  /// afterimages and the committed-ink run - and when each retires. The
  /// viewer reports page readiness to it and asks it whether a page still
  /// needs its overlay mounted.
  final PdfPageCurrency pageCurrency = PdfPageCurrency();

  /// The pages the revision being committed changes on screen (null: all),
  /// handed to [pageCurrency] once it lands.
  Set<int>? _currencyChanged = {};

  /// Set while [finishInk] commits, so the ink run survives the move.
  bool _committingInk = false;

  void _noteCurrencyChange(Set<int>? pages) {
    final changed = _currencyChanged;
    if (changed == null) return;
    if (pages == null) {
      _currencyChanged = null;
    } else {
      changed.addAll(pages);
    }
  }

  void _reportDocumentMove() {
    pageCurrency.documentAt(_revisionId,
        changedPages: _currencyChanged, extendsRun: _committingInk);
    _currencyChanged = {};
  }

  void _bumpStampsFor(PdfEditImpact impact) {
    _noteCurrencyChange(impact.visualPages);
    _noteCurrencyChange(impact.annotationPages);
    _bumpRenderStamps(impact.visualPages);
    _bumpContentRenderStamps(impact.contentPages);
    if (impact.pageStructureChanged) _pageStructureEpoch++;
  }

  void _bumpRenderStamps(Set<int>? pages) {
    if (pages == null) {
      _renderStampEpoch++;
    } else {
      for (final page in pages) {
        final key = _pageStampKey(page);
        _renderStamps[key] = (_renderStamps[key] ?? 0) + 1;
      }
    }
  }

  void _bumpContentRenderStamps(Set<int>? pages) {
    if (pages == null) {
      _contentRenderStampEpoch++;
    } else {
      for (final page in pages) {
        final key = _pageStampKey(page);
        _contentRenderStamps[key] = (_contentRenderStamps[key] ?? 0) + 1;
      }
    }
  }

  /// A value that changes whenever [pageIndex]'s rendering may have
  /// changed - and stays put across edits, undo, and redo that touched
  /// other pages only. Thumbnails key their raster caches on it instead
  /// of re-rendering every page on every revision.
  int pageRenderStamp(int pageIndex) =>
      _renderStampEpoch + (_renderStamps[_pageStampKey(pageIndex)] ?? 0);

  /// A value that changes whenever the page at [pageIndex] may hold different
  /// annotations: an edit, undo or redo touched them, or moved pages. Unlike
  /// [pageRenderStamp] it also counts replies and review states, which change
  /// nothing on the page, and it is safe to key by index.
  (int, int) pageAnnotationStamp(int pageIndex) =>
      (pageCurrency.changedAt(pageIndex), _pageStructureEpoch);

  /// The identity of the page at [pageIndex]: its indirect reference, which
  /// follows the page through a reorder. [pageRenderStamp] counts changes to
  /// *this* page, so a cache keyed on a stamp must key on this too - two
  /// pages swapping places can carry equal stamps.
  Object pageRenderIdentity(int pageIndex) => _pageStampKey(pageIndex);

  /// Whether the page at [pageIndex] is exactly what the opened file has at
  /// that index: never re-rendered this session and no page moved. Caches
  /// keyed by document + page index (the disk tier) are only valid then.
  bool pageMatchesOpenedFile(int pageIndex) =>
      _pageStructureEpoch == 0 && pageRenderStamp(pageIndex) == 0;

  /// A value that changes only when [pageIndex]'s base page content image
  /// changed. Annotation-only edits leave it stable: the viewer paints those
  /// appearances in an overlay while thumbnails still use [pageRenderStamp].
  int pageContentRenderStamp(int pageIndex) =>
      _contentRenderStampEpoch +
      (_contentRenderStamps[_pageStampKey(pageIndex)] ?? 0);

  /// Destructive-render epoch: bumped only by edits that *remove* existing
  /// page content (a redaction burn), as opposed to the additive ones (ink,
  /// highlights, shapes, fills) that merely lay new marks on top. The viewer
  /// keeps the on-screen raster painted across an additive edit - so a heavy
  /// page never flashes blank while the new render lands - but must drop it
  /// on a destructive one, so the removed content can't linger on screen (or
  /// in a fast-scroll preview) for even a frame. A burn recompacts the whole
  /// file (every page may have changed), so this is a single all-pages
  /// counter rather than a per-page map.
  int _destructiveStampEpoch = 0;

  /// A value that changes whenever content was *removed* from any page (see
  /// [_destructiveStampEpoch]); stable across additive edits, undo, and redo.
  /// The viewer uses it to decide whether to blank the held raster
  /// (destructive) or keep it up until the re-render lands (additive). Takes
  /// a page index to mirror [pageRenderStamp]'s shape, though the burn that
  /// drives it is always document-wide.
  int pageDestructiveStamp(int pageIndex) => _destructiveStampEpoch;

  PdfDocument _document;
  int _revisionId = 0;

  /// The document at the current revision.
  ///
  /// Do NOT use `identical(document, ...)` as a "did a revision land?" signal -
  /// compare [revisionId] instead. That the wrapper's identity happens to
  /// change on every commit today is an implementation convenience of
  /// [PdfDocument.withIncrementalUpdate], not a contract: applying a revision in
  /// place would keep the same object and silently break every such check (this
  /// is exactly what bit #395). See #414.
  PdfDocument get document => _document;

  /// Monotonic id of the current revision, bumped whenever a commit, undo, or
  /// redo lands (i.e. whenever [document] moves to a different revision - even an
  /// undo-then-redo back to the same undo cursor). Compare this rather than
  /// `identical(document, ...)` to ask "did anything commit?".
  int get revisionId => _revisionId;

  PdfWorkerRevisionDelta? _lastRevisionDelta;
  PdfEditImpact? _lastRevisionImpact;

  /// The byte-level shape of the most recent revision transition (edit, undo,
  /// redo) for the render worker's incremental update path, or null when the
  /// last transition cannot be applied incrementally (the initial open, a page
  /// structure change, or a redaction burn that replaced the buffer). Only
  /// meaningful the moment [document]'s identity changes; the shell reads it
  /// then and ignores it otherwise.
  PdfWorkerRevisionDelta? get lastRevisionDelta => _lastRevisionDelta;

  /// The semantic impact of the most recent revision transition.
  ///
  /// Unlike [lastRevisionDelta], this remains available for structural edits
  /// which require a render-worker restart but can still be reconciled by the
  /// viewer using stable page identities.
  PdfEditImpact? get lastRevisionImpact => _lastRevisionImpact;

  Uint8List? _bytesViewSource;
  int _bytesViewLength = -1;
  Uint8List? _bytesView;

  /// The current revision's bytes - what "save to disk" should write.
  ///
  /// The returned view is cached for the active backing buffer and revision
  /// length so repeated reads between edits (such as
  /// `PdfReader(bytes: controller.bytes)` across widget rebuilds) return an
  /// `identical` instance without allocating a fresh `Uint8List.sublistView`.
  Uint8List get bytes {
    final length = _history.current.length;
    final cached = _bytesView;
    if (cached != null &&
        identical(_bytesViewSource, _bytes) &&
        _bytesViewLength == length) {
      return cached;
    }
    final view = Uint8List.sublistView(_bytes, 0, length);
    _bytesViewSource = _bytes;
    _bytesViewLength = length;
    _bytesView = view;
    return view;
  }

  /// Set once a redaction burn replaces the byte buffer: the undo history
  /// is reset to a single revision, so the cursor no longer reflects that
  /// the document differs from the original.
  bool _hardModified = false;

  /// Whether the document or its visible draft ink differs from the opened one.
  bool get isModified => hasPendingInk || _history.cursor > 0 || _hardModified;

  bool get canUndo => hasPlacementDraft || _history.canUndo;
  bool get canRedo => _history.canRedo;

  /// Diagnostics: how many revisions the session buffer retains (every one is
  /// a byte prefix of the same grow-only buffer, so this is the undo/redo
  /// history length, not extra copies).
  int get revisionCount => _history.length;

  /// Diagnostics: total bytes retained by the session's grow-only buffer -
  /// the whole edit history, of which [bytes] is the current revision's
  /// prefix view. This only ever grows within a session (see the memory
  /// audit notes); watch it when chasing memory growth during editing.
  int get sessionBufferBytes => _used;

  /// The step-back for a multi-click placement still in progress - a
  /// polyline or polygon whose vertices are on screen but not committed yet.
  /// [undo] calls it first, so Ctrl+Z drops the last placed vertex instead
  /// of reverting a document revision the user isn't looking at. The page
  /// overlay that owns the draft registers it ([setPlacementDraftUndo]) and
  /// clears it once the draft commits or is dropped.
  Object? _placementDraftOwner;

  /// Whether a multi-click placement draft is in progress ([undo] steps it
  /// back before the document history).
  bool get hasPlacementDraft =>
      _placementDraftOwner != null && _history.hasDraft(_placementDraftOwner!);

  /// Registers [undo] as [owner]'s in-progress placement draft, or - with a
  /// null [undo] - clears it if [owner] still holds it. [undo] returns
  /// whether it stepped anything back.
  void setPlacementDraftUndo(Object owner, bool Function()? undo) {
    if (undo != null) {
      final previous = _placementDraftOwner;
      if (previous != null) _history.removeDraft(previous);
      _placementDraftOwner = owner;
      _history.pushDraft(owner, _PlacementDraft(undo));
    } else if (identical(_placementDraftOwner, owner)) {
      _placementDraftOwner = null;
      _history.removeDraft(owner);
    }
  }

  void undo() {
    final step = _history.undo();
    switch (step) {
      case null:
        return;
      case PdfDraftStep(:final draft):
        if (identical(draft, _inkDraft)) {
          _inkTimer?.cancel();
          _inkTimer = null;
          notifyListeners();
        }
      case PdfRevisionStep():
        _applyRevisionStep(step);
    }
  }

  void redo() {
    final step = _history.redo();
    switch (step) {
      case null:
        return;
      case PdfDraftStep(:final draft):
        if (identical(draft, _inkDraft)) {
          // Keep a partial redo reversible. Once all strokes are back,
          // restore the normal auto-commit so visible ink does not stay a
          // draft forever.
          if (!_inkDraft.hasUndone) cancelInkStroke();
          notifyListeners();
        }
      case PdfRevisionStep():
        _applyRevisionStep(step);
    }
  }

  /// Moves the open document to [step]'s revision and fans out its impact.
  void _applyRevisionStep(PdfRevisionStep step) {
    final impact = step.impact;
    // reverting revision N un-renders exactly the pages N touched, and
    // replaying it re-renders them
    _bumpStampsFor(impact);
    _syncFormSecrets(step.from.secrets, step.to.secrets);
    _lastRevisionImpact = impact;
    // Undo: the worker keeps the shared prefix and re-reads it - no bytes to
    // append. Redo: the redone revision's bytes already sit in the buffer as
    // a prefix, so the worker re-appends bytes it may already hold.
    _lastRevisionDelta = impact.pageStructureChanged
        ? null
        : PdfWorkerRevisionDelta(
            baseLength: step.forward ? step.from.length : step.to.length,
            newLength: step.to.length,
            changedPages: impact.visualPages,
            impact: impact,
          );
    // redo re-extends to a revision already in the buffer: an append
    _reopen(grew: step.forward);
    _emitAnnotationChanges(impact.annotationPages);
  }

  void _reopen({bool grew = false}) {
    _reloadDocument(grew: grew);
    // the same /Annots slot may hold a different annotation now
    _selected.clear();
    // undoing a paste/insert (or redoing a removal) can leave the page
    // selection pointing at pages that are gone or shifted
    if (_lastRevisionImpact?.pageStructureChanged ?? false) {
      _selectedPages.clear();
      _pageSelectionAnchor = null;
    }
    _invalidateElements();
    notifyListeners();
  }

  /// Points [_document] at the current [bytes].
  ///
  /// Every edit is an incremental save, so a commit - and a redo, which
  /// re-extends to a revision already sitting in the buffer - only ever
  /// *appends* to what the open document already holds. Reopening from
  /// scratch there re-walks the whole `/Prev` chain, so a session of N
  /// revisions costs O(N^2) xref work and gets visibly slower the longer you
  /// edit. [CosDocument.applyIncrementalUpdate] instead stops the walk at the
  /// previous startxref and evicts only the objects the revision redefined.
  ///
  /// [grew] must be true only when [bytes] extends the currently open
  /// document. Undo shrinks the buffer and [_resetTo] replaces it outright,
  /// and neither is an append - those reopen ([_openRevision]).
  void _reloadDocument({required bool grew}) {
    if (grew && _tryApplyIncrementalUpdate()) return;
    final revision = bytes;
    // An undo lands on a shorter prefix: cores of signatures past it belong
    // to history that the next edit may overwrite.
    _dropSignatureCores(beyond: revision.length);
    _document = _openRevision(revision);
    _revisionId++;
    _reportDocumentMove();
  }

  /// Opens [bytes] - another revision of this session's file - with the
  /// current document's already-authenticated security handler when that
  /// revision declares the same, unchanged /Encrypt dictionary, else by
  /// authenticating [_password] like a fresh open.
  ///
  /// Every undo target is a byte prefix of the same session buffer, so it
  /// normally qualifies (same /Encrypt): an undo on an AES-256 file no longer
  /// re-runs the password hash (Algorithm 2.B - ~10 ms native, ~75 ms web -
  /// on the UI isolate). A revision that rewrote /Encrypt under the same
  /// object number does not; it authenticates [_password] like a fresh open.
  /// See [PdfDocument.openAppended].
  PdfDocument _openRevision(Uint8List bytes) =>
      _document.openAppended(bytes, password: _password);

  /// Debug-only sanity check behind the assert in [_tryApplyIncrementalUpdate].
  ///
  /// Every revision reaching that method is an append *by construction*: the
  /// updater writes "whole current file, then the appended objects" and the
  /// editor that produced it was built from [_document], while redo just
  /// lengthens a view over the same buffer. This guards against a *future*
  /// call site breaking that, which would silently graft one document's xref
  /// onto another's bytes ([CosDocument.applyIncrementalUpdate] only checks
  /// the length, not the content).
  ///
  /// It deliberately samples rather than comparing the whole prefix: this runs
  /// on every commit in debug builds - which is how the app is developed - and
  /// a full memcmp of a 40 MB drawing per ink stroke is exactly the cost this
  /// change set out to remove. A wrong-document mix-up differs in the header
  /// and around the previous revision's tail; a byte-identical head, tail and
  /// length is not a case any realistic bug produces.
  bool _looksLikeAppend() {
    final next = bytes;
    final current = _document.cos.bytes;
    if (next.length <= current.length) return false;
    // Views over one buffer (the redo path) are provably a prefix - no compare.
    if (identical(next.buffer, current.buffer) &&
        next.offsetInBytes == current.offsetInBytes) {
      return true;
    }
    const window = 4096;
    bool sameRange(int from, int to) {
      for (var i = from; i < to; i++) {
        if (next[i] != current[i]) return false;
      }
      return true;
    }

    final headEnd = current.length < window ? current.length : window;
    final tailStart =
        current.length - window < headEnd ? headEnd : current.length - window;
    return sameRange(0, headEnd) && sameRange(tailStart, current.length);
  }

  /// Folds the appended revision into the open document. False when it can't
  /// be done incrementally (the document was opened through xref recovery,
  /// or the appended xref chain is malformed), leaving [_document] untouched
  /// for the caller to reopen from scratch.
  bool _tryApplyIncrementalUpdate() {
    assert(_looksLikeAppend(),
        'incremental revision is not an append of the open document');
    try {
      // Reuse the same COS layer (the parse does not repeat), wrapped fresh
      // only as a convenience - [revisionId] is now the "did a revision land?"
      // signal, so the wrapper identity no longer has to change (#414).
      _document = _document.withIncrementalUpdate(bytes);
      _revisionId++;
      _reportDocumentMove();
      return true;
    } on CosParseException {
      return false;
    }
  }

  /// Runs [edit] against the current document and commits the result as a
  /// new revision. Returns false (and changes nothing) if [edit] staged no
  /// changes. Redoable revisions are discarded, like any editor's redo
  /// stack on a fresh edit.
  ///
  /// The [PdfEditor] mutation reports its own [PdfEditor.impact], so callers
  /// do not need to coordinate render caches, annotation sync, or structural
  /// selection invalidation. [pages] and [contentPages] remain only for
  /// source compatibility with older custom callers; package mutations do
  /// not use them.
  bool apply(
    void Function(PdfEditor editor) edit, {
    Iterable<int>? pages,
    Iterable<int>? contentPages,
  }) {
    final editor = PdfEditor(_document);
    edit(editor);
    if (!editor.hasChanges) return false;
    final impact = pages != null || contentPages != null
        ? PdfEditImpact.legacy(pages: pages, contentPages: contentPages)
        : editor.impact;
    final beforeLength = _history.current.length;
    // Append-only: the editor hands back just the incremental update and it
    // lands in the session buffer we already own. `save()` would rebuild the
    // whole file here, so a long session re-copied O(file x revisions) bytes
    // into short-lived garbage - and `file` grows with every revision (#413).
    final tail = editor.saveTail();
    _commitSavedTail(
      tail,
      beforeLength: beforeLength,
      impact: impact,
    );
    return true;
  }

  /// Commits a revision delivered as the appended tail only, growing the
  /// session buffer in place.
  void _commitSavedTail(
    Uint8List tail, {
    required int beforeLength,
    required PdfEditImpact impact,
  }) {
    final newLength = beforeLength + tail.length;
    if (newLength > _bytes.length) {
      // Small buffers double for amortised O(log n) reallocs; large PDFs
      // (>= 8 MiB) grow with bounded slack (at most 9 MiB) instead of doubling
      // a 200 MiB drawing set to 400 MiB on the first ink stroke.
      const maxHeadroom = 8 << 20;
      final int capacity;
      if (_bytes.isEmpty) {
        capacity = newLength;
      } else if (_bytes.length < maxHeadroom) {
        var doubled = _bytes.length;
        while (doubled < newLength) {
          doubled *= 2;
        }
        capacity = doubled;
      } else {
        final slack = math.min(newLength >> 4, maxHeadroom) + (1 << 20);
        capacity = newLength + slack;
      }
      final grown = Uint8List(capacity)..setRange(0, beforeLength, _bytes);
      _bytes = grown;
    }
    _bytes.setRange(beforeLength, newLength, tail);
    _used = newLength;
    _finishRevision(
      newLength: newLength,
      beforeLength: beforeLength,
      impact: impact,
    );
  }

  /// Commits a revision delivered as a complete file (signing, and the worker
  /// batch paths, which build their own buffer).
  void _commitSavedRevision(
    Uint8List saved, {
    required int beforeLength,
    required PdfEditImpact impact,
  }) {
    _bytes = saved;
    _used = saved.length;
    _finishRevision(
      newLength: saved.length,
      beforeLength: beforeLength,
      impact: impact,
    );
  }

  void _finishRevision({
    required int newLength,
    required int beforeLength,
    required PdfEditImpact impact,
  }) {
    // Everything past [beforeLength] was just written - after an undo, over
    // bytes a signature further along the old history may have covered.
    _dropSignatureCores(beyond: beforeLength);
    final secrets = _pendingSecrets ?? _history.current.secrets;
    _pendingSecrets = null;
    _history.commit(
      PdfRevisionRecord(length: newLength, impact: impact, secrets: secrets),
      remote: _committingRemoteRevision,
    );
    _bumpStampsFor(impact);
    if (impact.destructive) _destructiveStampEpoch++;
    _lastRevisionImpact = impact;
    // The incremental save appended to the previous revision, so its bytes are
    // that revision's prefix plus the new tail: the worker keeps the first
    // [beforeLength] bytes and appends the rest. A structural edit can shift
    // page indices, so fall back to a full worker restart there.
    _lastRevisionDelta = impact.pageStructureChanged
        ? null
        : PdfWorkerRevisionDelta(
            baseLength: beforeLength,
            newLength: newLength,
            changedPages: impact.visualPages,
            impact: impact,
          );
    final selected = List.of(_selected);
    // the incremental save appended to the previous revision
    _reloadDocument(grew: true);
    // Existing controller mutations remap slots before committing when an
    // /Annots edit shifts them. The transaction validates that post-mutation
    // selection against the reopened revision in one place.
    _selected.clear();
    if (!impact.pageStructureChanged) {
      _selected.addAll([
        for (final slot in selected)
          if (_annotationAt(slot) != null) slot,
      ]);
    } else {
      _selectedPages.clear();
      _pageSelectionAnchor = null;
    }
    _invalidateElements();
    _emitAnnotationChanges(impact.annotationPages);
    notifyListeners();
  }

  /// Adds a certificate-backed PAdES B-B digital signature as a new editor
  /// revision.
  ///
  /// This is distinct from the hand-drawn [preferences.signature] annotation tool. The
  /// returned revision cryptographically covers every byte in the current
  /// document and embeds [identity]'s X.509 chain. It is validated before it
  /// joins the undo stack; malformed, non-matching, or non-covering output is
  /// rejected. Undo removes the signature revision and redo restores it.
  ///
  /// Further edits are legal PDF incremental revisions and leave the
  /// signature cryptographically intact, but it will then cover the signed
  /// revision rather than the new whole file.
  Future<bool> addDigitalSignature(
    PdfDigitalSignatureIdentity identity, {
    String? fieldName,
    String? signerName,
    String? reason,
    String? location,
    String? contactInfo,
    DateTime? signingTime,
    PdfSignatureAppearance? appearance,
  }) async {
    final before = bytes;
    final signed = await identity.sign(
      before,
      password: _password,
      fieldName: fieldName,
      signerName: signerName,
      reason: reason,
      location: location,
      contactInfo: contactInfo,
      signingTime: signingTime,
      appearance: appearance,
    );
    return _adoptDigitalSignature(
      signed,
      before: before,
      appearance: appearance,
    );
  }

  /// Like [addDigitalSignature] but signs with a one-tap self-signed
  /// [PdfSigningIdentity] (ECDSA over SHA-256), typically minted by
  /// [PdfSigningIdentity.generate]. Produces an `adbe.pkcs7.detached`
  /// signature and goes through the same validation and undo integration.
  Future<bool> addSelfSignedSignature(
    PdfSigningIdentity identity, {
    String? fieldName,
    String? reason,
    String? location,
    String? contactInfo,
    DateTime? signingTime,
    PdfSignatureAppearance? appearance,
  }) async {
    final before = bytes;
    final signed =
        PdfEditor(PdfDocument.open(before, password: _password)).saveSelfSigned(
      identity: identity,
      fieldName: fieldName,
      reason: reason,
      location: location,
      contactInfo: contactInfo,
      signingTime: signingTime,
      appearance: appearance,
    );
    return _adoptDigitalSignature(
      signed,
      before: before,
      appearance: appearance,
    );
  }

  /// Signs with a **keyless** [PdfSigningIdentity] - a short-lived
  /// Sigstore/Fulcio identity minted from an OIDC-verified email (see
  /// `fulcioSigningIdentity`). Because that certificate expires within minutes,
  /// this always produces a PAdES **B-T** signature: [timestampClient] fetches a
  /// trusted RFC 3161 timestamp so the signing time is preserved after the
  /// certificate lapses. Otherwise identical to [addSelfSignedSignature] -
  /// same validation and undo integration.
  Future<bool> addKeylessSignature(
    PdfSigningIdentity identity, {
    required PdfTimestampClient timestampClient,
    String? fieldName,
    String? reason,
    String? location,
    String? contactInfo,
    DateTime? signingTime,
    PdfSignatureAppearance? appearance,
  }) async {
    final before = bytes;
    final signed =
        await PdfEditor(PdfDocument.open(before, password: _password))
            .saveSelfSignedPades(
      identity: identity,
      level: PdfPadesLevel.bT,
      timestampClient: timestampClient,
      fieldName: fieldName,
      reason: reason,
      location: location,
      contactInfo: contactInfo,
      signingTime: signingTime,
      appearance: appearance,
    );
    return _adoptDigitalSignature(
      signed,
      before: before,
      appearance: appearance,
    );
  }

  bool _adoptDigitalSignature(
    Uint8List signed, {
    required Uint8List before,
    PdfSignatureAppearance? appearance,
  }) {
    if (signed.length <= before.length) {
      throw const FormatException(
        'The signer did not return a new incremental PDF revision.',
      );
    }
    if (!_isPrefix(before, signed)) {
      throw const FormatException(
        'The signed PDF rewrote the current document instead of appending '
        'an incremental signature revision.',
      );
    }
    final existingCount = PdfSignature.of(_document).length;
    final candidate = PdfDocument.open(signed, password: _password);
    final signatures = PdfSignature.of(candidate);
    if (signatures.length <= existingCount) {
      throw const FormatException('The signed PDF has no new signature.');
    }
    // The candidate is exactly the revision about to be committed, so the
    // crypto cores this validation computes hold for it (and every append
    // after it): keep them, and the signature panel hashes nothing more.
    final computed = <String, PdfSignatureCryptoCore>{};
    final validation = signatures.last.validate(
      cores: (signature, compute) => computed[signature.field.name] = compute(),
    );
    if (!validation.intact || !validation.coversWholeDocument) {
      throw FormatException(
        validation.problems.isEmpty
            ? 'The new digital signature did not validate.'
            : 'The new digital signature did not validate: '
                '${validation.problems.join('; ')}',
      );
    }
    final signature = signatures.last;
    final visualPages = <int>{
      for (var i = 0; i < signature.field.widgets.length; i++)
        if (signature.field.widgetPageIndex(i) case final page when page >= 0)
          page,
      if (appearance != null)
        for (final page in appearance.repeatPages)
          if (page >= 0 && page < candidate.pageCount) page,
    };
    _commitSavedRevision(
      signed,
      beforeLength: before.length,
      // A signature is an annotation-only edit, but it is still visible: its
      // widget gains an /AP and apply-to-pages boxes add Stamp annotations.
      // Reporting no impact retains the old PdfPage wrapper in the viewer's
      // incremental reconcile, so its annotation layer never discovers the
      // new appearance until an unrelated refresh.
      impact: PdfEditImpact.reported(
        visualPages: visualPages,
        contentPages: const <int>[],
        annotationPages: visualPages,
      ),
    );
    // after the commit, which drops cores past the signed-over length
    _signatureCores.addAll(computed);
    return true;
  }

  /// Whether [prefix] is a byte prefix of [bytes], compared a 32-bit word at a
  /// time when both views are 4-byte aligned (the session buffer's revisions
  /// and a freshly saved file are).
  static bool _isPrefix(Uint8List prefix, Uint8List bytes) {
    final length = prefix.length;
    if (bytes.length < length) return false;
    var i = 0;
    if (prefix.offsetInBytes % 4 == 0 && bytes.offsetInBytes % 4 == 0) {
      final words = length >> 2;
      final a = Uint32List.view(prefix.buffer, prefix.offsetInBytes, words);
      final b = Uint32List.view(bytes.buffer, bytes.offsetInBytes, words);
      for (; i < words; i++) {
        if (a[i] != b[i]) return false;
      }
      i = words << 2;
    }
    for (; i < length; i++) {
      if (prefix[i] != bytes[i]) return false;
    }
    return true;
  }

  /// The signatures present in the current revision (`PdfSignature.of`).
  ///
  /// This recomputes the AcroForm walk on every read; to look one up by field
  /// name repeatedly (e.g. per annotation row), use [signatureByFieldName],
  /// which caches the map for the current revision.
  List<PdfSignature> get signatures => PdfSignature.of(_document);

  Map<String, PdfSignature>? _signaturesByField;
  int _signaturesByFieldRevision = -1;

  /// The current revision's signatures keyed by their field's fully qualified
  /// name, computed once per revision. Avoids re-walking the whole AcroForm for
  /// every annotation the sidebar lists (which is quadratic on a form-heavy
  /// document).
  Map<String, PdfSignature> get signatureByFieldName {
    if (_signaturesByFieldRevision != _revisionId) {
      _signaturesByFieldRevision = _revisionId;
      _signaturesByField = {
        for (final signature in PdfSignature.of(_document))
          signature.field.name: signature,
      };
    }
    return _signaturesByField!;
  }

  PdfTrustStore? _trustStore;

  /// The trust anchors [validationFor] chains signer certificates up to, so a
  /// signature can read as "trusted" rather than "validity unknown". The
  /// library ships no built-in roots; a host supplies an EU trusted list /
  /// AATL bundle (`package:pdf_document/trust_lists.dart`) or an
  /// organisation bundle (e.g. `PdfTrustStore.trusting([...])`). Null leaves
  /// every signature's [PdfSignatureValidation.chainTrusted] null - crypto is
  /// still checked, but the signer is never vouched for.
  ///
  /// Setting it re-validates on the next read (the cache is dropped) and
  /// notifies listeners, so a bundle loaded asynchronously lights up the
  /// signature panel when it arrives.
  PdfTrustStore? get trustStore => _trustStore;

  set trustStore(PdfTrustStore? store) {
    if (identical(store, _trustStore)) return;
    _trustStore = store;
    _invalidateValidations();
  }

  PdfRevocationClient? _revocationClient;

  /// The transport [validationFor] checks certificate revocation through
  /// (typically `pdfOnlineRevocationClient` over the host's HTTP client).
  /// When set, each signature is validated with
  /// [PdfSignature.validateOnline] - OCSP/CRL for the signer and every
  /// intermediate, next to the document's embedded /DSS - so a certificate
  /// revoked since signing reads as revoked. Null checks only the embedded
  /// material. Setting it re-validates, like [trustStore].
  PdfRevocationClient? get revocationClient => _revocationClient;

  set revocationClient(PdfRevocationClient? client) {
    if (identical(client, _revocationClient)) return;
    _revocationClient = client;
    _invalidateValidations();
  }

  PdfSignatureTrustAction? _signatureTrustAction;

  /// A host-supplied way to establish trust for a signer the panel can't
  /// vouch for - e.g. "load a trust list". When set, the signature panel
  /// offers it under an intact signature whose signer is neither trusted,
  /// self-signed, nor revoked. The library attaches no policy of its own;
  /// the host decides what the action does (and clears it when it no longer
  /// applies). Changes notify listeners so the panel updates.
  PdfSignatureTrustAction? get signatureTrustAction => _signatureTrustAction;

  set signatureTrustAction(PdfSignatureTrustAction? action) {
    if (identical(action, _signatureTrustAction)) return;
    _signatureTrustAction = action;
    notifyListeners();
  }

  void _invalidateValidations() {
    _validationCache.clear();
    _validating.clear();
    // A validation already in flight belongs to the old settings.
    _validationGeneration++;
    notifyListeners();
  }

  int _validationGeneration = 0;

  /// [validationFor] results for the current revision, keyed by the signature
  /// field's fully qualified name. Dropped whenever the revision moves (or the
  /// trust store changes) so it never reports a stale verdict.
  final Map<String, PdfSignatureValidation> _validationCache = {};

  /// Field names whose validation is in flight, so it is scheduled only once.
  final Set<String> _validating = {};
  int _validationCacheRevision = -1;

  void _dropStaleValidations() {
    if (_validationCacheRevision != _revisionId) {
      _validationCacheRevision = _revisionId;
      _validationCache.clear();
      _validating.clear();
    }
  }

  /// The validation for [signature] at the current revision, or null when it
  /// hasn't been computed yet. Validation walks the CMS/certificate crypto,
  /// which can be slow, so it never runs on the caller's frame: when the
  /// result isn't cached this schedules it off the current event-loop turn and
  /// [notifyListeners] once it lands (the sidebar shows a "checking" state
  /// until then). The result is cached per (revision, field), so repeated
  /// reads while the panel rebuilds are free.
  ///
  /// The expensive, revision-independent part - hashing the signed bytes and
  /// verifying the signature ([PdfSignatureCryptoCore]) - is kept across
  /// revisions, so an edit re-validates without re-hashing; on native it is
  /// computed on a helper isolate when a large document misses it. Chain
  /// building, revocation and everything a revision can change are always
  /// redone.
  ///
  /// Pass `schedule: false` to peek at the cache without kicking off work.
  PdfSignatureValidation? validationFor(PdfSignature signature,
      {bool schedule = true}) {
    _dropStaleValidations();
    final key = signature.field.name;
    final cached = _validationCache[key];
    if (cached != null) return cached;
    if (schedule && _validating.add(key)) {
      final revision = _revisionId;
      final generation = _validationGeneration;
      final store = _trustStore;
      final revocation = _revocationClient;
      // (a closed tab counts: the helper isolate or the network may answer
      // after dispose)
      bool stale() =>
          _disposed ||
          _revisionId != revision ||
          _validationGeneration != generation;
      // Off the current frame: opening the panel stays instant even when the
      // signer's certificate chain is expensive to verify (or, with a
      // revocation client, waits on the network).
      Future(() async {
        // The document may have moved on while this was queued.
        if (stale()) {
          if (_revisionId != revision) _validating.remove(key);
          return;
        }
        PdfSignatureValidation? result;
        try {
          await _ensureSignatureCores();
          if (stale()) {
            if (_revisionId != revision) _validating.remove(key);
            return;
          }
          final cores = identical(signature.document, _document)
              ? _resolveSignatureCore
              : null;
          result = revocation == null
              ? signature.validate(trustStore: store, cores: cores)
              : await signature.validateOnline(
                  trustStore: store,
                  revocationClient: revocation,
                  cores: cores);
        } catch (_) {
          // A signature we can't validate simply stays "checking"-free; the
          // panel falls back to showing it without a verdict.
        }
        if (stale()) return;
        _validating.remove(key);
        if (result == null) return;
        _validationCache[key] = result;
        notifyListeners();
      });
    }
    return null;
  }

  /// Signed-bytes crypto ([PdfSignatureCryptoCore]) by signature field name,
  /// reused across revisions: every revision appends to the same buffer, so
  /// the bytes a signature covers never change - except where a revision
  /// rewrites them, which is exactly where [_dropSignatureCores] runs (a new
  /// edit over an undone tail, an undo, a redaction burn, a whole-buffer
  /// commit). An entry is used only while it still
  /// [PdfSignatureCryptoCore.describes] the signature dictionary. Never the
  /// whole verdict: coverage, PAdES level, /DSS revocation, the chain and live
  /// revocation are recomputed per revision.
  final Map<String, PdfSignatureCryptoCore> _signatureCores = {};

  /// The core computation running on a helper isolate, if any. At most one
  /// runs at a time.
  _SignatureCoreJob? _signatureCoreJob;

  /// The revision [_ensureSignatureCores] last settled: it checked every kept
  /// core against that revision's signatures (dropping the ones that no longer
  /// describe theirs) and offered the missing ones to a helper isolate once.
  /// While it is current, [_resolveSignatureCore] trusts a kept core without
  /// comparing it again, and no validation of the revision starts another job.
  int _signatureCoresRevision = -1;

  /// The /ByteRange of each signature a helper isolate was asked for and
  /// could not compute a core for (its computation throws, or the whole job
  /// failed), by field name. Such a signature is not sent again while its
  /// range and covered bytes stand: validation computes its core inline
  /// instead (and keeps it, when that works).
  final Map<String, List<int>> _signatureCoresUnavailable = {};

  int _signatureCoreJobCount = 0;

  /// How many signature cores are kept for reuse across revisions.
  @visibleForTesting
  int get debugSignatureCoreCount => _signatureCores.length;

  /// How many signature-core computations have been started on a helper
  /// isolate, each with a copy of the revision.
  @visibleForTesting
  int get debugSignatureCoreJobCount => _signatureCoreJobCount;

  /// Covered bytes from which [validationFor] computes missing signature cores
  /// on a helper isolate (native only) instead of inline: below it the hash
  /// costs less than copying the revision out and reopening it there.
  @visibleForTesting
  static int signatureCoreOffloadBytes = 512 << 10;

  /// [PdfSignatureCoreResolver] over [_signatureCores]; a miss is computed
  /// inline against the current revision and kept.
  PdfSignatureCryptoCore _resolveSignatureCore(
      PdfSignature signature, PdfSignatureCryptoCore Function() compute) {
    final name = signature.field.name;
    final cached = _signatureCores[name];
    // Once this revision is settled every kept core describes its signature
    // (the settle dropped the rest, and anything added since was computed for
    // this revision); PdfSignature checks the one it is handed regardless.
    if (cached != null &&
        (_signatureCoresRevision == _revisionId ||
            cached.describes(signature))) {
      return cached;
    }
    return _signatureCores[name] = compute();
  }

  /// Computes, on a helper isolate, the cores the current revision's
  /// signatures lack - all of them in one pass over one copy of the bytes, so
  /// the validation that follows hashes nothing on this isolate. Chain
  /// building, revocation and the network stay here: a trust store is large
  /// to send and a host revocation client may not be sendable. A no-op on the
  /// web and below [signatureCoreOffloadBytes].
  ///
  /// Settles each revision once ([_signatureCoresRevision]): every signature
  /// row awaits the same job, and a signature that job could not fill is not
  /// sent again - a helper isolate gets a copy of the whole revision, so one
  /// per row per edit is the cost this exists to avoid.
  Future<void> _ensureSignatureCores() async {
    if (!signatureCoresOffThread) return;
    // Every row re-reads the slot after its wait, so a job another row
    // started meanwhile is awaited too rather than doubled.
    for (var running = _signatureCoreJob;
        running != null;
        running = _signatureCoreJob) {
      await running.done.future;
    }
    if (_disposed || _signatureCoresRevision == _revisionId) return;
    _signatureCoresRevision = _revisionId;
    final missing = <String, List<int>>{};
    var covered = 0;
    for (final signature in signatureByFieldName.values) {
      final name = signature.field.name;
      final cached = _signatureCores[name];
      if (cached != null) {
        if (cached.describes(signature)) continue;
        _signatureCores.remove(name);
      }
      // Nothing to hash at this revision - a malformed /ByteRange, or a
      // signature that came in with another file's pages and kept that file's
      // offsets. Validation reports why without hashing anything.
      if (!signature.hasSignableByteRange) continue;
      final ranges = signature.byteRange;
      final tried = _signatureCoresUnavailable[name];
      if (tried != null && listEquals(tried, ranges)) continue;
      missing[name] = ranges;
      covered += ranges[1] + ranges[3];
    }
    if (missing.isEmpty || covered < signatureCoreOffloadBytes) return;
    final revision = bytes;
    final job = _SignatureCoreJob(revision.length);
    _signatureCoreJob = job;
    _signatureCoreJobCount++;
    var cores = const <String, PdfSignatureCryptoCore>{};
    try {
      cores = await computeSignatureCores(revision,
          password: _password, fieldNames: missing.keys.toList());
    } catch (_) {
      // whatever is missing is computed inline by the validation itself
    } finally {
      if (job.valid && !_disposed) {
        _signatureCores.addAll(cores);
        for (final MapEntry(key: name, value: ranges) in missing.entries) {
          if (!cores.containsKey(name)) {
            _signatureCoresUnavailable[name] = ranges;
          }
        }
      }
      if (identical(_signatureCoreJob, job)) _signatureCoreJob = null;
      job.done.complete();
    }
  }

  /// Forgets the cores whose signed bytes may have been rewritten: all of
  /// them, or those covering bytes past [beyond]. A computation in flight over
  /// such bytes is discarded when it lands.
  void _dropSignatureCores({int? beyond}) {
    if (beyond == null) {
      _signatureCores.clear();
      _signatureCoresUnavailable.clear();
    } else {
      _signatureCores.removeWhere((_, core) => core.coveredEnd > beyond);
      _signatureCoresUnavailable
          .removeWhere((_, ranges) => ranges[2] + ranges[3] > beyond);
    }
    _signatureCoresRevision = -1;
    final job = _signatureCoreJob;
    if (job != null && (beyond == null || job.length > beyond)) {
      job.valid = false;
    }
  }

  /// Removes a digital signature as one undoable revision: drops its signature
  /// field (and its widget) and every "apply to pages" appearance copy - the
  /// /Stamp annotations that share the signature's appearance stream. Use to
  /// delete a signature placed by accident; undo restores it.
  ///
  /// The signature's own signed bytes stay in the file history (they can't be
  /// scrubbed), but the signature is no longer an active field, so it stops
  /// being listed or shown. Returns false if the field can't be resolved.
  bool removeSignature(PdfSignature signature) {
    final fieldName = signature.field.name;
    // The appearance stream object shared by the widget and its repeat stamps.
    final apObjectNumber = _appearanceObjectNumber(signature.field.widgets);
    return _removeFormFieldsAndSignatureCopies(
      {fieldName},
      {if (apObjectNumber != null) apObjectNumber},
    );
  }

  bool _removeFormFieldsAndSignatureCopies(
    Set<String> fieldNames,
    Set<int> signatureAppearanceObjectNumbers,
  ) {
    clearAnnotationSelection();
    return apply((editor) {
      for (final fieldName in fieldNames) {
        final field = editor.acroForm?.fieldNamed(fieldName);
        if (field != null) editor.removeField(field);
      }
      if (signatureAppearanceObjectNumbers.isEmpty) return;
      for (var page = 0; page < editor.document.pageCount; page++) {
        final copies = [
          for (final annotation in editor.document.page(page).annotations)
            if (annotation.subtype == 'Stamp' &&
                signatureAppearanceObjectNumbers
                    .contains(_appearanceObjectNumber([annotation.dict])))
              annotation,
        ];
        if (copies.isNotEmpty) editor.removeAnnotations(page, copies);
      }
    });
  }

  /// The object number of the /AP /N appearance shared by [dicts] (the first
  /// that has one), used to match a signature's repeat stamps to its widget.
  int? _appearanceObjectNumber(List<CosDictionary> dicts) {
    for (final dict in dicts) {
      final ap = _document.cos.resolve(dict['AP']);
      final n = ap is CosDictionary ? ap['N'] : null;
      if (n is CosReference) return n.objectNumber;
    }
    return null;
  }

  // ---------------------------------------------------------------------
  // document outline / bookmarks

  /// The current document outline (`/Outlines`) as nested bookmark items.
  PdfOutline get outline => PdfOutline.of(_document);

  /// Adds a PDF bookmark pointing at [pageIndex], or the first page when no
  /// page is supplied. [parentPath] identifies the parent outline item; null
  /// adds a top-level bookmark. Returns false when the title/page/path is
  /// invalid or the edit stages no PDF changes.
  bool addBookmark(
    String title, {
    int? pageIndex,
    List<int>? parentPath,
    int? index,
    bool open = true,
  }) {
    final text = title.trim();
    if (text.isEmpty) return false;
    final page = (pageIndex ?? 0);
    if (page < 0 || page >= _document.pageCount) return false;
    var resolvedParent = true;
    final changed = apply(
      (editor) {
        final parent = parentPath == null
            ? null
            : _outlineRefAt(editor.document, parentPath);
        if (parentPath != null && parent == null) {
          resolvedParent = false;
          return;
        }
        editor.addOutlineItem(
          text,
          pageIndex: page,
          parent: parent,
          index: index,
          open: open,
        );
      },
    );
    return resolvedParent && changed;
  }

  /// Edits an existing bookmark addressed by [path]. A null field is left
  /// unchanged. Page destinations are written as explicit `/Fit` destinations.
  bool editBookmark(
    List<int> path, {
    String? title,
    int? pageIndex,
    bool? open,
  }) {
    final text = title?.trim();
    if (text != null && text.isEmpty) return false;
    if (pageIndex != null &&
        (pageIndex < 0 || pageIndex >= _document.pageCount)) {
      return false;
    }
    if (text == null && pageIndex == null && open == null) return false;
    var resolved = true;
    final changed = apply(
      (editor) {
        final item = _outlineRefAt(editor.document, path);
        if (item == null) {
          resolved = false;
          return;
        }
        if (text != null) editor.setOutlineTitle(item, text);
        if (pageIndex != null) {
          editor.setOutlineDestination(
            item,
            PdfExplicitDestination.fit(pageIndex),
          );
        }
        if (open != null) editor.setOutlineStyle(item, open: open);
      },
    );
    return resolved && changed;
  }

  /// Deletes the bookmark at [path], including its child bookmark subtree.
  bool deleteBookmark(List<int> path) {
    var resolved = true;
    final changed = apply(
      (editor) {
        final item = _outlineRefAt(editor.document, path);
        if (item == null) {
          resolved = false;
          return;
        }
        editor.removeOutlineItem(item);
      },
    );
    return resolved && changed;
  }

  static CosReference? _outlineRefAt(PdfDocument document, List<int> path) {
    if (path.isEmpty) return null;
    final cos = document.cos;
    final root = cos.resolve(document.catalog['Outlines']);
    if (root is! CosDictionary) return null;
    var parent = root;
    CosReference? foundRef;
    for (final index in path) {
      if (index < 0) return null;
      var cur = parent['First'];
      var i = 0;
      final seen = <int>{};
      CosDictionary? foundDict;
      while (cur is CosReference && seen.add(cur.objectNumber)) {
        final dict = cos.resolve(cur);
        if (dict is! CosDictionary) return null;
        if (i == index) {
          foundRef = cur;
          foundDict = dict;
          break;
        }
        i++;
        cur = dict['Next'];
      }
      if (foundDict == null) return null;
      parent = foundDict;
    }
    return foundRef;
  }

  // ---------------------------------------------------------------------
  // annotation sync (the change feed and its replay half)

  StreamController<List<PdfAnnotationChange>>? _changeFeed;
  bool _applyingRemote = false;
  bool _committingRemoteRevision = false;

  /// A live feed of annotation diffs: after every edit, undo, and redo,
  /// one batch of [PdfAnnotationChange]s describing what happened to the
  /// document's annotations, keyed on their /NM identity
  /// ([PdfAnnotation.name]). Nothing is computed while nobody listens.
  ///
  /// This is the outbound half of annotation sync: serialize each
  /// change's snapshot ([PdfAnnotationSnapshot.toJson]) into your store
  /// (Firestore, a server, ...) and replay batches from other devices
  /// through [applyRemoteChange] - remote applies don't re-emit, so
  /// there is no echo to suppress.
  ///
  /// Caveat: open pre-existing documents with [ensureAnnotationNames] +
  /// [annotationBaseline] so every annotation has a durable identity first.
  /// A successful remote apply becomes a non-crossable undo checkpoint:
  /// local edits made afterward can still be undone, while older local
  /// history remains in the document below that checkpoint.
  Stream<List<PdfAnnotationChange>> get annotationChanges =>
      (_changeFeed ??= StreamController.broadcast(
        // Seed the diff baseline from the clean current document the moment a
        // listener attaches, and drop it when the last one leaves. Every emit
        // then diffs against this cached state instead of re-opening the
        // pre-edit bytes into a second full document (#416).
        onListen: () =>
            _annotationBaseline = pdfCollectAnnotationStates(_document),
        onCancel: () => _annotationBaseline = null,
      ))
          .stream;

  /// The annotation states of [_document] as of the last emit, kept live only
  /// while [annotationChanges] has a listener. The pre-edit side of each diff,
  /// so no second [PdfDocument.open] is needed per commit (#416).
  PdfAnnotationStates? _annotationBaseline;

  /// Diffs the current document's annotations against the cached pre-edit
  /// baseline and emits the result, then advances the baseline.
  ///
  /// [annotationPages] limits the walk to the pages an edit touched (null for
  /// structural edits, which can move any annotation). The pre-edit side comes
  /// from [_annotationBaseline] — seeded when a listener attaches and advanced
  /// here every revision — so this pays no second [PdfDocument.open] (#416).
  /// A remote apply still advances the baseline (so its change is not echoed
  /// back on the next local edit) but emits nothing.
  void _emitAnnotationChanges(Iterable<int>? annotationPages) {
    final feed = _changeFeed;
    if (feed == null || !feed.hasListener) return;
    if (annotationPages != null && annotationPages.isEmpty) return;
    final baseline = _annotationBaseline;
    if (baseline == null) return; // no listener was attached at seed time

    final pages = annotationPages?.toSet();
    final after = pdfCollectAnnotationStates(_document, pages: pages);
    final before = pages == null ? baseline : baseline.restrictedTo(pages);
    _annotationBaseline =
        pages == null ? after : baseline.withPagesReplaced(pages, after);

    if (_applyingRemote) {
      return; // baseline advanced; don't echo the remote edit
    }
    final changes = pdfDiffAnnotationStates(before, after);
    if (changes.isNotEmpty) feed.add(changes);
  }

  /// Replays one change from another device or session: upserts the
  /// snapshot of a created/modified change, removes by name for a
  /// removed one. Returns whether the document changed.
  ///
  /// The edit is a normal rendering/thumbnail revision but is never
  /// re-emitted on [annotationChanges] and cannot itself be undone locally.
  /// It establishes a new undo checkpoint, sealing any earlier local history;
  /// edits made after it remain undoable down to that checkpoint.
  bool applyRemoteChange(PdfAnnotationChange change) {
    final snapshot = change.snapshot;
    _applyingRemote = true;
    _committingRemoteRevision = true;
    try {
      switch (change.kind) {
        case PdfAnnotationChangeKind.created:
        case PdfAnnotationChangeKind.modified:
          final name = snapshot?.name;
          if (snapshot == null || name == null) return false;
          if (change.pageIndex < 0 || change.pageIndex >= _document.pageCount) {
            return false;
          }
          // the upsert may also remove the annotation's previous
          // incarnation from the page it used to live on
          final existing = findAnnotationByName(name);
          final touched = {change.pageIndex, if (existing != null) existing.$1};
          // slots on the touched pages shift under the remove + append
          _selected.removeWhere((slot) => touched.contains(slot.$1));
          return apply(
            (e) => e.upsertAnnotation(change.pageIndex, snapshot),
          );
        case PdfAnnotationChangeKind.removed:
          final name = change.name;
          if (name == null) return false;
          final existing = findAnnotationByName(name);
          if (existing == null) return false;
          _selected.removeWhere((slot) => slot.$1 == existing.$1);
          return apply(
            (e) {
              e.removeAnnotation(existing.$1, existing.$2);
            },
          );
      }
    } finally {
      _committingRemoteRevision = false;
      _applyingRemote = false;
    }
  }

  /// Replays a batch of [changes] from another device or session in a **single**
  /// PDF revision, a single undo checkpoint, a single worker delta, and a
  /// single annotation-baseline advance.
  ///
  /// Equivalent to calling [applyRemoteChange] for each entry in order, without
  /// paying O(N × pages) whole-document scans or N separate incremental saves
  /// when hydrating or toggling dozens/hundreds of marks on a large drawing.
  /// Returns whether the document changed.
  bool applyRemoteChanges(List<PdfAnnotationChange> changes) {
    if (changes.isEmpty) return false;
    if (changes.length == 1) return applyRemoteChange(changes.single);

    _applyingRemote = true;
    _committingRemoteRevision = true;
    try {
      final pageCount = _document.pageCount;
      // Locate every named annotation in one walk so both removals and upserts
      // avoid O(pages) scans per change.
      final existingByName = <String, List<(int, PdfAnnotation)>>{};
      for (var pageIndex = 0; pageIndex < pageCount; pageIndex++) {
        for (final annotation in _page(pageIndex).annotations) {
          final name = annotation.name;
          if (name != null) {
            (existingByName[name] ??= []).add((pageIndex, annotation));
          }
        }
      }

      final touchedPages = <int>{};
      final mutatedNames = <String>{};
      final pendingRemovals = <int, List<PdfAnnotation>>{};

      void flushRemovals(PdfEditor editor) {
        if (pendingRemovals.isEmpty) return;
        pendingRemovals.forEach(editor.removeAnnotations);
        pendingRemovals.clear();
      }

      final changed = apply((editor) {
        for (final change in changes) {
          switch (change.kind) {
            case PdfAnnotationChangeKind.created:
            case PdfAnnotationChangeKind.modified:
              final snapshot = change.snapshot;
              final name = snapshot?.name;
              if (snapshot == null || name == null) continue;
              if (change.pageIndex < 0 || change.pageIndex >= pageCount) {
                continue;
              }
              touchedPages.add(change.pageIndex);
              final existing = existingByName[name];
              if (existing != null) {
                for (final loc in existing) {
                  touchedPages.add(loc.$1);
                }
              }
              if (!mutatedNames.add(name)) {
                // Same /NM touched earlier in this batch: flush and fall back
                // to upsertAnnotation so exact sequential semantics hold.
                flushRemovals(editor);
                editor.upsertAnnotation(change.pageIndex, snapshot);
              } else if (existing != null) {
                for (final loc in existing) {
                  (pendingRemovals[loc.$1] ??= []).add(loc.$2);
                }
                flushRemovals(editor);
                editor.pasteAnnotation(change.pageIndex, snapshot);
              } else {
                flushRemovals(editor);
                editor.pasteAnnotation(change.pageIndex, snapshot);
              }
            case PdfAnnotationChangeKind.removed:
              final name = change.name;
              if (name == null) continue;
              if (!mutatedNames.add(name)) {
                flushRemovals(editor);
                editor.removeAnnotationByName(name);
              } else {
                final existing = existingByName[name];
                if (existing == null) continue;
                for (final loc in existing) {
                  touchedPages.add(loc.$1);
                  (pendingRemovals[loc.$1] ??= []).add(loc.$2);
                }
              }
          }
        }
        flushRemovals(editor);
      });

      if (changed && touchedPages.isNotEmpty) {
        _selected.removeWhere((slot) => touchedPages.contains(slot.$1));
      }
      return changed;
    } finally {
      _committingRemoteRevision = false;
      _applyingRemote = false;
    }
  }

  /// Stamps a generated /NM on every annotation that lacks one (see
  /// [PdfAnnotationEditing.nameAnnotations]) - run once when opening a
  /// document for sync, before [annotationBaseline]. Returns how many
  /// were named. Emits nothing: the baseline is the explicit hand-off.
  int ensureAnnotationNames() {
    var named = 0;
    _applyingRemote = true; // names are identity, not an annotation edit
    try {
      apply((e) => named = e.nameAnnotations());
    } finally {
      _applyingRemote = false;
    }
    return named;
  }

  /// The current document's whole annotation state as created-changes -
  /// what a sync layer uploads to seed its store when a document joins
  /// sync. Annotations without /NM (call [ensureAnnotationNames] first)
  /// and non-captureable subtypes (popups, links, widgets) are skipped.
  List<PdfAnnotationChange> annotationBaseline() {
    final changes = <PdfAnnotationChange>[];
    for (var pageIndex = 0; pageIndex < _document.pageCount; pageIndex++) {
      for (final annotation in _page(pageIndex).annotations) {
        if (annotation.name == null) continue;
        final snapshot = PdfAnnotationSnapshot.capture(
          _document,
          annotation,
          keepName: true,
          sourcePageRotation: _page(pageIndex).rotation,
        );
        if (snapshot == null) continue;
        changes.add(
          PdfAnnotationChange(
            kind: PdfAnnotationChangeKind.created,
            pageIndex: pageIndex,
            name: annotation.name,
            snapshot: snapshot,
          ),
        );
      }
    }
    return changes;
  }

  /// Finds the annotation whose /NM is [name] in the current revision,
  /// or null. Pair with [PdfViewerController.showRect] to navigate to a
  /// synced annotation.
  (int pageIndex, PdfAnnotation annotation)? findAnnotationByName(String name) {
    for (var pageIndex = 0; pageIndex < _document.pageCount; pageIndex++) {
      for (final annotation in _page(pageIndex).annotations) {
        if (annotation.name == name) return (pageIndex, annotation);
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------
  // tool state

  /// The one interaction mode; [_enterMode] is its only writer.
  PdfEditingMode _mode = const PdfReaderMode();

  PdfEditTool? get _tool => _mode.tool;
  PdfMarkupKind? get _markupTool => _mode.markup;
  bool get _handMode => _mode is PdfHandMode;
  String? get _activeSavedAnnotationId => switch (_mode) {
        PdfSavedAnnotationMode(:final id) => id,
        _ => null,
      };

  bool _colorLocked = false;

  /// What pointer input does now: reader, hand, a tool, a text markup, or
  /// placing a saved annotation - exactly one at a time.
  PdfEditingMode get mode => _mode;

  /// Changes [mode] - the single transition point. Leaving a mode commits
  /// what it buffered (ink; switching straight to the eraser defers that
  /// commit a turn so the eraser arms at once), the outgoing style scope is
  /// saved and the incoming one restored, and a selection the new mode
  /// can't act on is dropped. A no-op when [next] is already the mode.
  void _enterMode(PdfEditingMode next) {
    final previous = _mode;
    if (next == previous) return;
    preferences.snapshotActiveStyleScope(lockedFields: _lockedStyleFields);
    // leaving an ink-like tool commits the drawing, like lifting the pen.
    //
    // Switching directly from ink to the eraser is the latency-sensitive
    // path used by Apple Pencil double-tap.  A pending ink commit can rewrite
    // the PDF and trigger a raster refresh, which made the eraser button feel
    // sticky.  Arm the eraser and repaint the toolbar/cursor first, then let
    // the commit run in the next event-loop turn; the stroke is still committed
    // before any subsequent pointer event can erase it.
    final leavingInkTool =
        _buffersInk(previous.tool) && next.tool != previous.tool;
    final deferInkCommit =
        leavingInkTool && next.tool == PdfEditTool.eraser && hasPendingInk;
    if (leavingInkTool && !deferInkCommit) {
      finishInk();
    }
    // arming anything but the eraser by other means breaks the pencil
    // double-tap pairing (see [togglePencilEraser]) - the remembered tool
    // is only valid while the eraser stays the toggled-on partner
    if (next.tool != PdfEditTool.eraser) _eraserToggledOn = false;
    _rememberToolLeft(next.tool);
    if (next.tool != PdfEditTool.calibrate) _calibrateAllUnscaled = false;
    _mode = next;
    if (next is PdfHandMode || next.armsSelect) _navigationMode = next;
    if (next.tool != PdfEditTool.select) _selected.clear();
    if (next.tool != PdfEditTool.content) _selectedElement = null;
    _cropModeArmed = false;
    _cropDraft = null;
    if (next is PdfMarkupMode) {
      useMarkupStyleScope();
    } else {
      // each annotation tool remembers its own colour, stroke, opacity, … -
      // arming one restores its saved style and routes further style changes
      // back into its slot (see [PdfEditingPreferences.beginStyleScope])
      preferences.beginStyleScope(
        _styleScopeKey(next.tool),
        _styleScopeFields(next.tool),
        defaults: _styleScopeDefaults(next.tool),
        lockedFields: _lockedStyleFields,
      );
    }
    notifyListeners();
    if (deferInkCommit) Timer.run(finishInk);
  }

  // the last of Hand or Select entered; see [navigationMode]
  PdfEditingMode? _navigationMode;

  /// The navigation mode used most recently - [PdfHandMode] or Select
  /// ([PdfToolMode] with [PdfEditTool.select]) - which Escape returns to
  /// from an armed tool, a markup kind or a saved-annotation placement
  /// ([returnToNavigationMode]). Plain [PdfReaderMode] until either has
  /// been entered, so a host that never offers them keeps backing out to
  /// the reader.
  PdfEditingMode get navigationMode => _navigationMode ?? const PdfReaderMode();

  /// Backs out of whatever is armed to [navigationMode]. Leaving an ink
  /// tool commits its pending stroke, as any mode change does.
  void returnToNavigationMode() => _enterMode(navigationMode);

  /// Whether a press on an annotation selects it: the Select tool, or a
  /// default-mode annotation selection already in play.
  bool get selectsAnnotations =>
      _tool == PdfEditTool.select || (_tool == null && hasAnnotationSelection);

  /// Whether page presses belong to the editing overlay's gestures rather
  /// than the viewer's reader gestures (scrolling, text selection, links).
  bool get acceptsEditingGestures =>
      _tool != null || selectsAnnotations || activeSavedAnnotation != null;

  /// Whether pages need their editing overlay mounted for the session's own
  /// state: an armed tool, the eyedropper, a saved-annotation placement, an
  /// annotation selection, a pending attention flash, or the cursor guides,
  /// rulers and snap grid. (Results still painting after a commit are
  /// [pageCurrency]'s answer.)
  bool get wantsPageOverlays =>
      _tool != null ||
      isPickingColor ||
      activeSavedAnnotation != null ||
      hasAnnotationSelection ||
      pendingFlash != null ||
      preferences.showVerticalCursorGuide ||
      preferences.showHorizontalCursorGuide ||
      preferences.showPageRulers ||
      preferences.showSnapGrid;

  static const Set<String> _colorLockedFields = {'color'};

  /// The armed tool, or null when the viewer behaves as a plain reader.
  ///
  /// Text-markup tools are exposed separately through [markupTool]. They
  /// leave this value null so normal text-selection gestures remain active.
  PdfEditTool? get tool => _tool;

  /// The tool armed most recently before the current one, skipping Select -
  /// what [PdfArmLastToolIntent] (X by default) re-arms. Finishing a shape
  /// and dropping back to Select leaves that shape's tool here; from another
  /// tool it is the one armed before it, so the key flips between two
  /// tools. Null until a second tool has been armed.
  PdfEditTool? get lastUsedTool =>
      _recentTool != _tool ? _recentTool : _olderTool;

  // the last two distinct non-Select tools left, newest first
  PdfEditTool? _recentTool;
  PdfEditTool? _olderTool;

  void _rememberToolLeft(PdfEditTool? next) {
    final left = _tool;
    if (left == null || left == PdfEditTool.select || left == next) return;
    if (left != _recentTool) {
      _olderTool = _recentTool;
      _recentTool = left;
    }
  }

  set tool(PdfEditTool? value) =>
      _enterMode(value == null ? const PdfReaderMode() : PdfToolMode(value));

  /// Whether the viewer is in explicit Hand mode.
  ///
  /// Hand mode differs from the ordinary tool-free reader state: mouse
  /// drags always pan and touch long-presses do not select text. Links and
  /// form controls remain interactive. Assigning [tool] (including null) or
  /// arming a markup leaves Hand mode. Hand is a navigation mode: Escape
  /// from a tool armed after it comes back here ([navigationMode]).
  bool get isHandMode => _handMode;

  /// Disarms editing and markup tools and enters explicit Hand mode.
  void activateHandMode() => _enterMode(const PdfHandMode());

  /// The armed text-markup tool, or null when text selections should remain
  /// ordinary selections.
  ///
  /// Markup is kept separate from [tool] because it uses the viewer's native
  /// text-selection gestures. Once armed, completing a mouse drag, mouse
  /// double-click, or touch long-press selection creates the corresponding
  /// markup and leaves the tool armed for the next selection.
  PdfMarkupKind? get markupTool => _markupTool;

  set markupTool(PdfMarkupKind? value) {
    // clearing the markup tool leaves the other modes alone
    if (value == null && _markupTool == null) return;
    _enterMode(value == null ? const PdfReaderMode() : PdfMarkupMode(value));
  }

  Set<String> get _lockedStyleFields =>
      _colorLocked ? _colorLockedFields : const {};

  /// Whether tool style scopes are allowed to change [color].
  ///
  /// Hosts use this for color-locked sessions: the current creation color is
  /// still usable and can be changed programmatically, but arming another
  /// tool does not restore that tool's saved color. Stroke width, opacity,
  /// font, fill, and the other style fields keep their normal per-tool memory.
  bool get colorLocked => _colorLocked;

  set colorLocked(bool value) {
    if (value == _colorLocked) return;
    preferences.snapshotActiveStyleScope(lockedFields: _lockedStyleFields);
    _colorLocked = value;
    if (_markupTool != null) {
      useMarkupStyleScope(forceRestore: true);
    } else {
      preferences.beginStyleScope(
        _styleScopeKey(_tool),
        _styleScopeFields(_tool),
        defaults: _styleScopeDefaults(_tool),
        lockedFields: _lockedStyleFields,
        forceRestore: true,
      );
    }
    notifyListeners();
  }

  // Apple Pencil double-tap eraser toggle: the tool that was armed when the
  // eraser was toggled on, and whether the current eraser arming came from a
  // toggle (so toggling off restores exactly what was there - reader mode
  // included - rather than a guessed default).
  PdfEditTool? _toolBeforeEraserToggle;
  bool _eraserToggledOn = false;

  /// Toggles the eraser the way the Apple Pencil's hardware double-tap does
  /// in drawing apps: the first call arms [PdfEditTool.eraser] remembering
  /// whatever tool was active, and the next restores it (reader mode
  /// included). Double-tapping while the eraser was armed by hand - never
  /// paired through this method - falls back to [PdfEditTool.ink] so the
  /// gesture always returns to drawing.
  ///
  /// Flutter exposes no framework event for the pencil's double-tap (or the
  /// Pencil Pro squeeze), so a host wires the native iOS gesture to this; see
  /// [PdfPencilInteraction], which the editor shells attach automatically.
  void togglePencilEraser() {
    if (_tool == PdfEditTool.eraser) {
      tool = _eraserToggledOn ? _toolBeforeEraserToggle : PdfEditTool.ink;
      _eraserToggledOn = false;
      _toolBeforeEraserToggle = null;
    } else {
      _toolBeforeEraserToggle = _tool;
      tool = PdfEditTool.eraser;
      _eraserToggledOn = true; // set after the setter, which clears it
    }
  }

  static bool _buffersInk(PdfEditTool? tool) =>
      PdfEditToolBehavior.maybeOf(tool)?.buffersInk ?? false;

  /// The persisted-style scope key for [tool] - a stable slot name for the
  /// tools that create styled annotations, null for the others (select,
  /// content, form, redact, signature, image, snapshot, calibrate). Owned by
  /// [PdfEditToolBehavior]. See [preferences].
  static String? _styleScopeKey(PdfEditTool? tool) =>
      PdfEditToolBehavior.maybeOf(tool)?.styleScopeKey;

  /// The style fields [tool] remembers - mirrors the controls its toolbar
  /// strip exposes, so a rectangle keeps its fill but not a font, ink keeps
  /// its stroke but not line endings, and so on. Owned by
  /// [PdfEditToolBehavior].
  static Set<String> _styleScopeFields(PdfEditTool? tool) =>
      PdfEditToolBehavior.maybeOf(tool)?.styleScopeFields ?? const {};

  static Map<String, Object?> _styleScopeDefaults(PdfEditTool? tool) =>
      PdfEditToolBehavior.maybeOf(tool)?.styleScopeDefaults ?? const {};

  /// Activates the text-markup style scope (highlight / underline / strike
  /// out / squiggly), giving markup its own remembered colour and opacity
  /// (the classic yellow highlighter that stays yellow). See [preferences].
  void useMarkupStyleScope({bool forceRestore = false}) =>
      preferences.beginStyleScope(
        'markup',
        const {
          'color',
          'opacity',
        },
        lockedFields: _lockedStyleFields,
        forceRestore: forceRestore,
      );

  /// Whether the armed [tool] creates annotations that carry a colour the
  /// toolbar can offer - i.e. the tool's style scope remembers `color`.
  /// False for tools that ignore colour (select, eraser, content, form,
  /// redact, signature), so the colour swatches aren't shown beside them.
  bool get toolUsesColor =>
      markupTool != null || _styleScopeFields(tool).contains('color');

  /// The color new annotations are created with. Persisted in [preferences].
  ///
  /// Kept on the controller (unlike the other style properties, which are
  /// read straight off [preferences]) because the setter has editing-side
  /// effects: it honours the [colorLocked] guard and recolours the active
  /// stamp under the stamp tool.
  Color get color => preferences.color;

  set color(Color value) {
    preferences.setColor(value, recordStyleScope: !_colorLocked);
    if (_tool == PdfEditTool.stamp) _recolorActiveStamp(value);
  }

  /// Font family for free-text annotations - one of the standard PDF
  /// text fonts (sans-serif, serif, monospace). Persisted. Selecting a
  /// standard family also clears any [activeFont] (back to base-14).
  PdfStandardFont get fontFamily => preferences.fontFamily;

  set fontFamily(PdfStandardFont value) {
    preferences.embeddedFont = null;
    preferences.fontFamily = value;
  }

  double _lineSpacing = kPdfFreeTextDefaultLineSpacing;
  double _charSpacing = 0;
  double _fontWidth = kPdfFreeTextDefaultHorizontalScale;
  bool _textUnderline = false;

  /// The line-height multiplier new free-text boxes are created with
  /// (baseline-to-baseline distance is `fontSize * lineSpacing`). Session
  /// state (not persisted).
  double get lineSpacing => _lineSpacing;

  set lineSpacing(double value) {
    if (value == _lineSpacing) return;
    _lineSpacing = value;
    notifyListeners();
  }

  /// The character spacing (extra points after each glyph) new free-text
  /// boxes are created with. Session state (not persisted).
  double get charSpacing => _charSpacing;

  set charSpacing(double value) {
    if (value == _charSpacing) return;
    _charSpacing = value;
    notifyListeners();
  }

  /// The horizontal glyph scaling (per cent, 100 = natural width) new
  /// free-text boxes are created with. Session state (not persisted).
  double get fontWidth => _fontWidth;

  set fontWidth(double value) {
    if (value == _fontWidth) return;
    _fontWidth = value;
    notifyListeners();
  }

  /// Whether new free-text boxes are created underlined. Session state.
  bool get textUnderline => _textUnderline;

  set textUnderline(bool value) {
    if (value == _textUnderline) return;
    _textUnderline = value;
    notifyListeners();
  }

  /// An embedded TrueType/OpenType font selected for new free text, taking
  /// precedence over [fontFamily] so authored text can use any font (not
  /// just the base-14 faces). Null means a standard family.
  ///
  /// Persisted with [preferences] as a compressed font program, so new
  /// documents and app sessions keep the chosen face. Selecting a standard
  /// [fontFamily] clears this embedded default.
  PdfEmbeddedFont? get activeFont => preferences.embeddedFont;

  set activeFont(PdfEmbeddedFont? value) {
    preferences.embeddedFont = value;
  }

  /// A human label for the font the font controls currently target - a
  /// selected measurement's caption face, else the font new free text will
  /// be written in (the embedded font's family, or the standard family).
  String get activeFontLabel =>
      selectedMeasurementCaptionStyle?.font.family.label ??
      activeFont?.displayName ??
      preferences.fontFamily.family.label;

  /// Parses [bytes] as a TrueType (.ttf) or OpenType (.otf) font and
  /// selects it for new free text via [activeFont]. Returns false when the
  /// bytes aren't a usable font (and leaves the selection unchanged).
  bool setCustomFont(Uint8List bytes) {
    try {
      activeFont = PdfEmbeddedFont.parse(bytes);
      return true;
    } catch (_) {
      return false;
    }
  }

  int? _documentFontsForRevision;
  List<PdfEmbeddedFont>? _documentFontsCache;

  /// The embeddable fonts the current document already uses (see
  /// [PdfEmbeddedFont.usedIn]) - offered in the font menu so new free text
  /// can reuse a face the file already carries. Parsed once per revision
  /// and cached; the list is empty when nothing embeddable is found.
  List<PdfEmbeddedFont> get documentFonts {
    if (_documentFontsForRevision != _revisionId ||
        _documentFontsCache == null) {
      _documentFontsForRevision = _revisionId;
      _documentFontsCache = PdfEmbeddedFont.usedIn(_document);
    }
    return _documentFontsCache!;
  }

  /// Whether new annotations are non-solid - the legacy boolean view of
  /// [preferences.lineStyle] (kept for the drag previews that only show
  /// dashed/solid).
  bool get dashedStroke => preferences.lineStyle != PdfLineStyle.solid;

  set dashedStroke(bool value) =>
      preferences.lineStyle = value ? PdfLineStyle.dashed : PdfLineStyle.solid;

  /// The `/BS /D` dash array new annotations get, for the current
  /// [preferences.lineStyle] at the current [preferences.strokeWidth], sized
  /// by [preferences.lineScale] - null for a solid border.
  List<double>? get _lineDashPattern => preferences.lineStyle
      .dashArray(preferences.strokeWidth, scale: preferences.lineScale);

  int get _colorValue => preferences.color.toARGB32() & 0xFFFFFF;

  static int? _rgbOf(Color? color) =>
      color == null ? null : color.toARGB32() & 0xFFFFFF;

  Map<String, String> _stampTemplateValues = const {};

  /// App-supplied values for `{{field}}` placeholders in saved stamp
  /// templates. Keys are normalized to lowercase, matched case-insensitively,
  /// and are not persisted: they describe the current app/session data rather
  /// than the saved stamp design.
  ///
  /// Built-ins are added at placement time: `date`, `time`, `datetime`, and
  /// `username` (which defaults to [preferences.author]). Entries here override
  /// those
  /// built-ins, so a host can provide its own date formatting or user label.
  Map<String, String> get stampTemplateValues => _stampTemplateValues;

  set stampTemplateValues(Map<String, String> value) {
    final normalized = _normalizeStampTemplateValues(value);
    if (mapEquals(_stampTemplateValues, normalized)) return;
    _stampTemplateValues = normalized;
    notifyListeners();
  }

  /// Clock used for the built-in `date`, `time`, and `datetime` stamp
  /// placeholders. Override in tests or when a host app needs a fixed clock.
  DateTime Function() stampTemplateClock = DateTime.now;

  /// The UI locale used to localize the built-in `date`/`datetime` stamp
  /// fields (month names, AM/PM). Kept fresh by the editing overlay from its
  /// ambient [Localizations]; falls back to [PdfEditingPreferences.locale]
  /// (the persisted Settings choice) and finally English. Purely an output
  /// detail of the resolved stamp text - setting it never notifies listeners.
  ui.Locale? uiLocale;

  String? get _stampLocaleName => (uiLocale ?? preferences.locale)?.toString();

  /// Field names the stamp editor should offer for insertion.
  ///
  /// This includes the built-ins plus the current custom value keys.
  List<String> get stampTemplateFieldNames => [
        ...stampTemplateBuiltinFields,
        for (final key in _stampTemplateValues.keys)
          if (!stampTemplateBuiltinFields.contains(key)) key,
      ];

  /// The actual values used for the next stamp placement.
  Map<String, String> get resolvedStampTemplateValues =>
      _resolvedStampTemplateValues();

  /// Sets or removes one custom stamp-template value.
  void setStampTemplateValue(String name, String? value) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return;
    final next = {..._stampTemplateValues};
    if (value == null) {
      next.remove(key);
    } else {
      next[key] = value;
    }
    stampTemplateValues = next;
  }

  Map<String, String> _resolvedStampTemplateValues() {
    final now = stampTemplateClock();
    final localeName = _stampLocaleName;
    final date =
        preferences.stampDateFormat.format(now, localeName: localeName);
    final time =
        preferences.stampTimeFormat.format(now, localeName: localeName);
    return {
      'date': date,
      'time': time,
      'datetime': '$date $time',
      'username': preferences.author ?? '',
      ..._stampTemplateValues,
    };
  }

  String _resolveStampText(String text) =>
      pdfResolveStampTemplateText(text, _resolvedStampTemplateValues());

  // ---------------------------------------------------------------------
  // in-place text editing

  PdfTextEditSession? _textEditSession;
  final Map<int, void Function()> _inlineTextEditOpeners = {};

  /// The open inline text editor (free text, callout or cloud-callout note),
  /// or null. The toolbar and properties panel restyle it directly; the page
  /// overlay hosts its field.
  PdfTextEditSession? get textEditSession => _textEditSession;

  /// Whether an in-place text editor (the free-text tool's box) is open
  /// on a page. While it is, the viewer releases its keyboard shortcuts -
  /// backspace must delete characters, not the annotation.
  bool get isEditingText => _textEditSession != null || _editingFieldText;

  bool _editingFieldText = false;

  /// Marks another in-place text field (a form field's fill editor) open or
  /// closed, for [isEditingText]. The annotation text editor is a
  /// [PdfTextEditSession] instead ([beginTextEdit]).
  void setEditingText(bool value) {
    if (value == _editingFieldText) return;
    _editingFieldText = value;
    notifyListeners();
  }

  bool get hasEditingTextSelection => _textEditSession?.hasSelection ?? false;

  /// Opens an inline text editor for [target] over [rect] (page space),
  /// seeded from the selected annotation when the target is existing and
  /// from the creation defaults otherwise. [rotation] is the box's resting
  /// view-space rotation. [buffer] lets the host keep one text controller
  /// across sessions; [holdsFrom] carries an editor's focus holds into the
  /// one reopened from it.
  PdfTextEditSession beginTextEdit(
    PdfTextEditTarget target, {
    required PdfRect rect,
    double rotation = 0,
    PdfTextEditBuffer? buffer,
    PdfTextEditSession? holdsFrom,
  }) {
    final existing = target.isExisting;
    final style = existing ? selectedTextStyle : null;
    // /DA carries the text color; /C is the box background for free text
    final annotation = existing ? selectedAnnotation : null;
    final parsed = annotation?.behavior.style.freeText;
    final annotationColor = annotation?.behavior.style.color;
    // an existing box's real face: its embedded font recovered from the
    // appearance when it has one, else the base-14 face its /DA names
    final font = existing
        ? (selectedTextFont ?? style?.font ?? fontFamily)
        : (activeFont ?? fontFamily);
    final typing = PdfTextEditStyle(
      font: font,
      size: style?.size ?? preferences.fontSize,
      color: annotationColor != null
          ? ui.Color(0xFF000000 | annotationColor)
          : color,
      underline: existing ? (parsed?.underline ?? false) : textUnderline,
    );
    final layout = existing
        ? PdfTextEditLayout(
            align: parsed?.alignment,
            verticalAlign:
                parsed?.verticalAlignment ?? PdfTextVerticalAlign.top,
            lineSpacing: parsed?.lineSpacing ?? kPdfFreeTextDefaultLineSpacing,
            charSpacing: parsed?.charSpacing ?? 0,
            fill: parsed?.fillColor != null
                ? ui.Color(0xFF000000 | parsed!.fillColor!)
                : null,
            opacity: annotation?.appearanceOpacity ?? 1,
            rotation: rotation,
          )
        : PdfTextEditLayout(
            align: preferences.textAlign,
            verticalAlign: preferences.textVerticalAlign,
            lineSpacing: lineSpacing,
            charSpacing: charSpacing,
            fill: preferences.textFillColor,
            opacity: preferences.opacity,
            rotation: rotation,
          );
    final session = PdfTextEditSession(
      target: target,
      rect: rect,
      style: typing,
      layout: layout,
      text: existing ? (selectedText ?? '') : '',
      runs: existing ? selectedRichRuns : null,
      standardFace: font is PdfStandardFont ? font : fontFamily,
      tool: tool,
      buffer: buffer,
      holdsFrom: holdsFrom,
    )..onSelectionPresenceChanged = notifyListeners;
    _textEditSession?.close();
    _textEditSession = session;
    notifyListeners();
    return session;
  }

  /// Closes [session] without writing anything.
  void endTextEdit(PdfTextEditSession session) {
    session.close();
    if (!identical(_textEditSession, session)) return;
    _textEditSession = null;
    notifyListeners();
  }

  /// Writes what [PdfTextEditSession.decide] decided.
  void applyTextEditCommit(PdfTextEditCommit commit) {
    switch (commit) {
      case PdfTextEditNoChange():
        break;
      case PdfTextEditSetRichText(:final runs):
        setSelectedRichText(runs);
      case PdfTextEditRestyle(
          :final text,
          :final font,
          :final size,
          :final color,
          :final underline
        ):
        setSelectedText(text,
            font: font, size: size, color: color, underline: underline);
      case PdfTextEditSetText(:final text):
        setSelectedText(text);
      case PdfTextEditAdd(:final target, :final rect, :final text, :final runs):
        switch (target) {
          case PdfNewCloudCallout(:final page, :final region):
            addCloudCallout(page, region, rect, text);
          case PdfNewCallout(:final page, :final terminus):
            addCallout(page, rect, text, terminus);
          case PdfNewTextBox(:final page):
            if (runs != null) {
              addFreeTextRich(page, rect, runs);
            } else {
              addFreeText(page, rect, text);
            }
          case PdfExistingTextBox():
            break; // decide() never adds over an existing box
        }
    }
  }

  /// Keeps the open editor's preview on the defaults and appearance the
  /// panel edits while it is open.
  void _followTextEditSession() {
    final session = _textEditSession;
    if (session == null) return;
    final target = session.target;
    if (target is PdfExistingTextBox) {
      // The opacity control restyles the selected annotation in place while
      // its inline editor stays open. Follow the new appearance alpha so the
      // live glyphs do not remain opaque and make the control look inert.
      session.followAppearance(
        opacity: selectedAnnotationSlot == target.slot
            ? selectedAnnotation?.appearanceOpacity
            : null,
        verticalAlign: selectedTextVerticalAlign,
      );
    } else {
      // a new box in flight follows the tune popup's box-level defaults live
      // (alignment, spacing, underline) instead of only picking them up on
      // open
      session.adoptBoxDefaults(
        align: preferences.textAlign,
        verticalAlign: preferences.textVerticalAlign,
        lineSpacing: lineSpacing,
        charSpacing: charSpacing,
        opacity: preferences.opacity,
        underline: textUnderline,
      );
    }
  }

  /// Restyles the open in-place text editor: the selected run when text is
  /// selected, otherwise the whole box (and what is typed next) - so a colour
  /// or font picked mid-edit with just a caret takes effect instead of being
  /// lost. Returns false when no editor is open.
  bool restyleEditingTextSelection({
    PdfTextFont? font,
    double? size,
    int? color,
    bool? underline,
  }) {
    final session = _textEditSession;
    if (session == null) return false;
    session.restyle(font: font, size: size, color: color, underline: underline);
    return true;
  }

  /// Registers how page [page]'s overlay opens its inline editor on the
  /// selected free text ([requestEditSelectedTextInline]). Returns a
  /// callback that unregisters it.
  VoidCallback registerInlineTextEditOpener(int page, void Function() open) {
    _inlineTextEditOpeners[page] = open;
    return () {
      if (identical(_inlineTextEditOpeners[page], open)) {
        _inlineTextEditOpeners.remove(page);
      }
    };
  }

  /// Opens the selected free-text box in its page's inline editor.
  bool requestEditSelectedTextInline() {
    if (_selected.length != 1 ||
        selectedAnnotation?.subtype != 'FreeText' ||
        selectedAnnotation?.isLockedContents == true) {
      return false;
    }
    final page = selectedAnnotationSlot?.$1;
    if (page != null) _inlineTextEditOpeners[page]?.call();
    return true;
  }

  // ---------------------------------------------------------------------
  // eyedropper

  bool _pickingColor = false;

  /// Set while the eyedropper is serving a [pickColorFromPage] caller, which
  /// wants the sample handed back rather than adopted as [color].
  Completer<Color?>? _pickCompleter;

  /// Whether the eyedropper is armed: the next tap on a page samples the
  /// rendered color there and becomes [color].
  bool get isPickingColor => _pickingColor;

  /// Arms the eyedropper. The viewer's page overlays take the next tap.
  void startColorPick() {
    if (_pickingColor) return;
    _pickingColor = true;
    notifyListeners();
  }

  void cancelColorPick() {
    if (!_pickingColor) return;
    _pickingColor = false;
    _settlePick(null);
    notifyListeners();
  }

  /// Disarms the eyedropper and adopts [picked] (forced opaque - alpha is
  /// [preferences.opacity]'s job) as the annotation [color].
  ///
  /// A sample a [pickColorFromPage] caller is waiting on goes to that caller
  /// instead: it opened the eyedropper to fill in a colour of its own (a
  /// dialog's swatch, a form field's border), and silently repainting the
  /// annotation tool with it would be a second, unasked-for edit.
  void finishColorPick(Color picked) {
    _pickingColor = false;
    final opaque = Color(0xFF000000 | (picked.toARGB32() & 0xFFFFFF));
    if (!_settlePick(opaque)) color = opaque;
    notifyListeners();
  }

  /// Arms the eyedropper and resolves with the colour the next page tap
  /// samples, or null if the pick is cancelled (Escape, the toolbar button,
  /// another caller arming it). Unlike the toolbar's own eyedropper this
  /// does *not* adopt the sample as [color] - the caller decides what the
  /// colour is for. This is the seam the colour dialog's "pick from page"
  /// button uses, so sampling off the page is available anywhere a colour is
  /// chosen and not only from the toolbar.
  Future<Color?> pickColorFromPage() {
    _settlePick(null); // a second caller supersedes the first
    final completer = Completer<Color?>();
    _pickCompleter = completer;
    _pickingColor = true;
    notifyListeners();
    return completer.future;
  }

  /// Hands [color] to a waiting [pickColorFromPage] caller. Returns whether
  /// there was one.
  bool _settlePick(Color? color) {
    final completer = _pickCompleter;
    if (completer == null) return false;
    _pickCompleter = null;
    if (!completer.isCompleted) completer.complete(color);
    return true;
  }

  // ---------------------------------------------------------------------
  // ink

  /// The buffered strokes: a draft layer of [_history], so undo takes them
  /// back one at a time before any revision.
  late final PdfInkDraft _inkDraft = PdfInkDraft();
  Timer? _inkTimer;

  /// How long after the last stroke the buffer auto-commits as one Ink
  /// annotation - strokes drawn within the window aggregate (dotting an
  /// i, crossing a t), so a multi-stroke drawing still lands as a single
  /// annotation and a single undo step. Null restores fully manual
  /// commits ([finishInk] - the toolbar shows its confirm buttons then).
  Duration? inkCommitDelay = const Duration(milliseconds: 800);

  /// Whether drawn strokes commit on their own ([inkCommitDelay] is set).
  bool get inkAutoCommits => inkCommitDelay != null;

  /// Holds the auto-commit while a stroke is in flight, so a slow
  /// drawing isn't split mid-stroke. The page overlay calls this on
  /// pen-down; the stroke's [addInkStroke] re-arms the timer.
  void beginInkStroke() {
    _inkTimer?.cancel();
    _inkTimer = null;
  }

  /// Releases a [beginInkStroke] hold without adding a stroke - the
  /// gesture was aborted (a second finger landed, the pointer was
  /// canceled). Earlier strokes waiting in the buffer get their
  /// auto-commit timer back; without this they'd sit uncommitted until
  /// the next stroke or tool switch.
  void cancelInkStroke() {
    if (_inkTimer != null || !hasPendingInk || _inkDraft.hasUndone) return;
    final delay = inkCommitDelay;
    if (delay != null) _inkTimer = Timer(delay, finishInk);
  }

  /// The strokes of the recent ink commits, oldest first, while [document]
  /// is still the revision the newest one landed in - the page overlay keeps
  /// painting them until the page's raster (and annotation layer) is on
  /// screen, so the drawing doesn't blink out for the render's duration.
  ///
  /// Back-to-back commits accumulate: the next stroke can commit before the
  /// previous one has rendered (a slow or held render, quick handwriting), and
  /// the new revision restarts that render. Keeping only the latest commit
  /// made every earlier stroke vanish until the page caught up. Held as a run
  /// in [pageCurrency], which retires a page's entries once that page is
  /// current again; any other revision (an undo, another edit) ends the run.
  List<
      ({
        List<List<(double, double)>> strokes,
        List<List<double>?> pressures,
        Color color,
        double strokeWidth,
      })> committedInksOn(
          int pageIndex) =>
      pageCurrency.allHeldOn<_CommittedInk>(pageIndex, _committedInkSlot);

  /// The most recent ink commit on [pageIndex] (the last of
  /// [committedInksOn]), or null once the document has moved past the
  /// committing revision.
  ({
    List<List<(double, double)>> strokes,
    List<List<double>?> pressures,
    Color color,
    double strokeWidth,
  })? committedInkOn(int pageIndex) {
    final committed = committedInksOn(pageIndex);
    return committed.isEmpty ? null : committed.last;
  }

  /// Forgets the committed ink on [pageIndex] from revisions up to
  /// [throughRevision] ([revisionId] values): the page now shows a revision
  /// at least that new, so the overlay stops carrying strokes the page now
  /// draws itself. Does not notify - the overlay only paints this ink while
  /// the page is behind. The viewer reports page readiness to
  /// [pageCurrency] instead, which retires this ink with everything else.
  void retireCommittedInk(int pageIndex, {required int throughRevision}) =>
      pageCurrency.retireThrough(pageIndex, throughRevision,
          slot: _committedInkSlot);

  /// Whether touch input is in play this session: always true on
  /// touch-first platforms (iOS/Android/Fuchsia), and flipped on by the
  /// first touch pointer the viewer or toolbar sees elsewhere (a
  /// touchscreen laptop, say). The stock toolbar hides the finger-draws
  /// toggle until this is true - on a mouse-only desktop the control
  /// has nothing to control.
  bool get hasTouchInput =>
      _touchSeen ||
      switch (defaultTargetPlatform) {
        TargetPlatform.iOS ||
        TargetPlatform.android ||
        TargetPlatform.fuchsia =>
          true,
        _ => false,
      };
  bool _touchSeen = false;

  /// Records that a touch pointer was seen, revealing touch-only chrome
  /// ([hasTouchInput]). The viewer and toolbar call this from their raw
  /// pointer-down listeners; not persisted - a session without touch
  /// starts clean.
  void noteTouchInput() {
    if (_touchSeen) return;
    _touchSeen = true;
    notifyListeners();
  }

  /// Drawn-but-uncommitted ink strokes on [pageIndex], in page space.
  List<List<(double, double)>> strokesOn(int pageIndex) =>
      _inkDraft.strokesOn(pageIndex);

  /// Per-point normalized pressures paralleling [strokesOn] - null for
  /// strokes drawn without pressure (finger, mouse).
  List<List<double>?> strokePressuresOn(int pageIndex) =>
      _inkDraft.pressuresOn(pageIndex);

  bool get hasPendingInk => _inkDraft.isNotEmpty;

  /// Buffers one drawn stroke; the buffer commits on its own after
  /// [inkCommitDelay], or through [finishInk].
  /// [pressures], when given, must hold one 0–1 value per stroke point.
  void addInkStroke(
    int pageIndex,
    List<(double, double)> stroke, {
    List<double>? pressures,
  }) {
    if (stroke.isEmpty) return;
    assert(pressures == null || pressures.length == stroke.length);
    // Drawing is a fresh edit, even before its delayed PDF commit. Otherwise
    // redo can resurrect the abandoned document branch ahead of this stroke.
    _history.dropRedo();
    _inkDraft.add(pageIndex, stroke, pressures: pressures);
    _inkTimer?.cancel();
    final delay = inkCommitDelay;
    _inkTimer = delay == null ? null : Timer(delay, finishInk);
    notifyListeners();
  }

  /// Commits the buffered strokes as one Ink annotation per page.
  void finishInk() {
    _inkTimer?.cancel();
    _inkTimer = null;
    if (!hasPendingInk) return;
    final (:strokes, :pressures) = _inkDraft.take();
    final bool committed;
    _committingInk = true;
    try {
      committed = apply(
        (editor) {
          strokes.forEach((page, pageStrokes) {
            if (pageStrokes.isNotEmpty) {
              editor.addInk(
                page,
                pageStrokes,
                color: _colorValue,
                strokeWidth: preferences.strokeWidth,
                opacity: preferences.opacity,
                pressures: pressures[page],
                author: preferences.author,
              );
            }
          });
        },
      );
    } finally {
      _committingInk = false;
    }
    if (!committed) return;
    final color = preferences.color.withValues(
      alpha: preferences.opacity.clamp(0.0, 1.0),
    );
    strokes.forEach((page, pageStrokes) {
      if (pageStrokes.isEmpty) return;
      final _CommittedInk ink = (
        strokes: pageStrokes,
        pressures: pressures[page] ??
            List<List<double>?>.filled(pageStrokes.length, null),
        color: color,
        strokeWidth: preferences.strokeWidth,
      );
      pageCurrency.hold(page, _committedInkSlot, ink,
          revision: _revisionId, run: true);
    });
  }

  /// Throws away the buffered strokes.
  void discardInk() {
    _inkTimer?.cancel();
    _inkTimer = null;
    if (_inkDraft.discard()) notifyListeners();
  }

  // ---------------------------------------------------------------------
  // creation

  /// Adds a text markup of [kind] over [quadsByPage] (page index → quad
  /// rects, e.g. from [PdfViewerController.selectionRectsOn]).
  void addMarkup(PdfMarkupKind kind, Map<int, List<PdfRect>> quadsByPage) {
    final linesByPage = <int, List<PdfRect>>{};
    quadsByPage.forEach((page, quads) {
      final lines = normalizeTextSelectionRects(quads);
      if (lines.isNotEmpty) linesByPage[page] = lines;
    });
    if (linesByPage.isEmpty) return;
    apply(
      (editor) {
        linesByPage.forEach((page, quads) {
          switch (kind) {
            case PdfMarkupKind.highlight:
              editor.addHighlight(
                page,
                quads,
                color: _colorValue,
                opacity: preferences.opacity,
                author: preferences.author,
              );
            case PdfMarkupKind.underline:
              editor.addUnderline(
                page,
                quads,
                color: _colorValue,
                opacity: preferences.opacity,
                author: preferences.author,
              );
            case PdfMarkupKind.strikeOut:
              editor.addStrikeOut(
                page,
                quads,
                color: _colorValue,
                opacity: preferences.opacity,
                author: preferences.author,
              );
            case PdfMarkupKind.squiggly:
              editor.addSquiggly(
                page,
                quads,
                color: _colorValue,
                opacity: preferences.opacity,
                author: preferences.author,
              );
          }
        });
      },
    );
  }

  void addRectangle(int pageIndex, PdfRect rect) => apply(
        (e) => e.addSquare(
          pageIndex,
          rect,
          strokeColor: _colorValue,
          strokeWidth: preferences.strokeWidth,
          fillColor: _rgbOf(preferences.shapeFillColor),
          opacity: preferences.opacity,
          dashPattern: _lineDashPattern,
          cornerRadius: preferences.cornerRadius,
          author: preferences.author,
        ),
      );

  // ---------------------------------------------------------------------
  // redaction

  /// Marks a single rectangular region for redaction (a /Redact
  /// annotation, fill black). This is the MARK phase - nothing is removed
  /// until [applyRedactions]. Undoable like any other edit until burned.
  void addRedaction(int pageIndex, PdfRect rect) => apply(
        (e) => e.addRedaction(pageIndex, [rect], author: preferences.author),
      );

  /// Marks the text runs in [quadsByPage] for redaction (one /Redact
  /// annotation per page, fill black), e.g. from a text selection. Mirrors
  /// [addMarkup].
  void addRedactionQuads(Map<int, List<PdfRect>> quadsByPage) {
    if (quadsByPage.values.every((quads) => quads.isEmpty)) return;
    apply(
      (editor) {
        quadsByPage.forEach((page, quads) {
          if (quads.isNotEmpty) {
            editor.addRedaction(page, quads, author: preferences.author);
          }
        });
      },
    );
  }

  /// Marks each search hit in [matches] for redaction - one /Redact
  /// annotation per hit (fill black), so every mark can be reviewed on the
  /// page, and a false positive deleted, before [applyRedactions] burns
  /// them. Find-to-redact (#1160): the search panel's "Mark all" hands it
  /// [PdfViewerController.searchResults]' page-text hits.
  ///
  /// A hit already covered by a /Redact mark - from an earlier pass, or an
  /// overlapping hit earlier in [matches] - is skipped, so marking the same
  /// search twice adds nothing. Everything lands as one undo step. Returns
  /// how many marks were added.
  int markMatchesForRedaction(Iterable<PdfTextMatch> matches) {
    final covered = <int, List<PdfRect>>{};
    List<PdfRect> coveredOn(int page) => covered.putIfAbsent(
          page,
          () => [
            for (final a in pageAt(page).annotations)
              if (a.subtype == 'Redact') a.rect,
          ],
        );
    final marks = <({int page, List<PdfRect> rects})>[];
    for (final match in matches) {
      if (match.rects.isEmpty) continue;
      if (match.pageIndex < 0 || match.pageIndex >= _document.pageCount) {
        continue;
      }
      final existing = coveredOn(match.pageIndex);
      if (match.rects.every((r) => existing.any((c) => _covers(c, r)))) {
        continue;
      }
      marks.add((page: match.pageIndex, rects: match.rects));
      existing.add(_boundsOfRects(match.rects));
    }
    if (marks.isEmpty) return 0;
    final applied = apply((editor) {
      for (final mark in marks) {
        editor.addRedaction(mark.page, mark.rects, author: preferences.author);
      }
    });
    return applied ? marks.length : 0;
  }

  /// Whether every run of [match] already sits under a /Redact mark on its
  /// page - what the search panel shows beside a hit that "Mark" would skip.
  bool isMarkedForRedaction(PdfTextMatch match) {
    if (match.rects.isEmpty) return false;
    if (match.pageIndex < 0 || match.pageIndex >= _document.pageCount) {
      return false;
    }
    final marks = [
      for (final a in pageAt(match.pageIndex).annotations)
        if (a.subtype == 'Redact') a.rect,
    ];
    return match.rects.every((r) => marks.any((c) => _covers(c, r)));
  }

  /// Whether [outer] contains [inner], give or take half a point of
  /// rounding in the stored /Rect.
  static bool _covers(PdfRect outer, PdfRect inner) =>
      inner.left >= outer.left - 0.5 &&
      inner.bottom >= outer.bottom - 0.5 &&
      inner.right <= outer.right + 0.5 &&
      inner.top <= outer.top + 0.5;

  static PdfRect _boundsOfRects(List<PdfRect> rects) => PdfRect(
        rects.map((r) => r.left).reduce(math.min),
        rects.map((r) => r.bottom).reduce(math.min),
        rects.map((r) => r.right).reduce(math.max),
        rects.map((r) => r.top).reduce(math.max),
      );

  // ---------------------------------------------------------------------
  // links

  /// Adds a hyperlink over [quads] on [pageIndex] pointing at [target] - an
  /// external URI or an in-document jump (see [PdfLinkTarget]). [quads] is
  /// one rectangle per line of a text run, or a single box.
  ///
  /// By default a link over a dragged box is drawn with a visible border and
  /// a chain-link badge in its corner, so it reads as a link rather than an
  /// empty rectangle, while a link over selected text is drawn with a subtle
  /// underline; override with [borderColor] / [underlineColor] /
  /// [iconColor] (pass a negative value to suppress that decoration and
  /// leave the region invisible, the Acrobat convention for linking existing
  /// text).
  void addLink(
    int pageIndex,
    List<PdfRect> quads,
    PdfLinkTarget target, {
    int? borderColor,
    int? underlineColor,
    int? iconColor,
  }) {
    if (quads.isEmpty) return;
    apply((e) => _emitLink(
          e,
          pageIndex,
          quads,
          target,
          borderColor: borderColor,
          underlineColor: underlineColor,
          iconColor: iconColor,
        ));
  }

  /// Adds one hyperlink per page in [quadsByPage] pointing at [target],
  /// e.g. from a multi-page text selection. Mirrors [addMarkup]; links over
  /// selected text default to an underline decoration.
  void addLinkToSelection(
    Map<int, List<PdfRect>> quadsByPage,
    PdfLinkTarget target, {
    int? underlineColor,
    int? borderColor,
  }) {
    if (quadsByPage.values.every((quads) => quads.isEmpty)) return;
    apply((editor) {
      quadsByPage.forEach((page, quads) {
        if (quads.isEmpty) return;
        _emitLink(
          editor,
          page,
          quads,
          target,
          underlineColor:
              underlineColor ?? PdfAnnotationEditing.defaultLinkColor,
          borderColor: borderColor,
        );
      });
    });
  }

  /// The topmost editable /Link annotation under ([x], [y]) on [pageIndex],
  /// with its /Annots slot - the hit test behind the context menu's "Edit
  /// link" and "Remove link". Links aren't selectable (a click follows
  /// them), so this is their way in. It tests /Rect, as the viewer's
  /// click-to-follow does. Skips hidden links and ones
  /// the host or the /F flags protect ([isAnnotationEditable]).
  (int index, PdfLinkAnnotation)? linkAnnotationAt(
    int pageIndex,
    double x,
    double y,
  ) {
    final annotations = _page(pageIndex).annotations;
    for (var i = annotations.length - 1; i >= 0; i--) {
      final annotation = annotations[i];
      if (annotation is! PdfLinkAnnotation ||
          annotation.isHidden ||
          _hiddenFromDisplay(annotation) ||
          !isAnnotationEditable(annotation) ||
          !annotation.rect.contains(x, y)) {
        continue;
      }
      return (i, annotation);
    }
    return null;
  }

  /// The [PdfLinkTarget] the /Link in slot [index] of [pageIndex] points
  /// at - what an Edit-link dialog pre-fills - or null when the slot isn't
  /// a link, or its action is neither a /URI nor a /GoTo in this document
  /// (a launch, a remote go-to, a named or script action).
  PdfLinkTarget? linkTargetAt(int pageIndex, int index) {
    final annotation = _annotationAt((pageIndex, index));
    if (annotation is! PdfLinkAnnotation) return null;
    return switch (annotation.action) {
      PdfUriAction(:final uri) => PdfLinkTarget.uri(uri),
      PdfGoToAction(:final destination) =>
        PdfLinkTarget.page(destination.pageIndex),
      _ => null,
    };
  }

  /// Re-points the existing /Link in slot [index] of [pageIndex] at
  /// [target], keeping its region and decoration - a link's appearance
  /// doesn't depend on where it goes. Returns false (and changes nothing)
  /// when the slot isn't an editable link.
  bool editLink(int pageIndex, int index, PdfLinkTarget target) {
    final annotation = _annotationAt((pageIndex, index));
    if (annotation is! PdfLinkAnnotation || !isAnnotationEditable(annotation)) {
      return false;
    }
    final uri = target.uri;
    if (uri != null && uri.isEmpty) return false;
    apply((e) {
      if (uri != null) {
        e.setLinkUri(pageIndex, annotation, uri);
      } else {
        e.setLinkDestination(
            pageIndex,
            annotation,
            target.destination ??
                PdfExplicitDestination.fit(target.page ?? pageIndex));
      }
    });
    return true;
  }

  /// Emits one link annotation for [target] over [quads]. When no
  /// decoration is specified a border and a link badge are drawn (so a bare
  /// box link is visible and recognisable); a negative colour clears that
  /// decoration.
  void _emitLink(
    PdfEditor editor,
    int pageIndex,
    List<PdfRect> quads,
    PdfLinkTarget target, {
    int? borderColor,
    int? underlineColor,
    int? iconColor,
  }) {
    final bare =
        borderColor == null && underlineColor == null && iconColor == null;
    final resolvedBorder = bare
        ? PdfAnnotationEditing.defaultLinkColor
        : (borderColor != null && borderColor >= 0 ? borderColor : null);
    final resolvedUnderline =
        underlineColor != null && underlineColor >= 0 ? underlineColor : null;
    final resolvedIcon = bare
        ? PdfAnnotationEditing.defaultLinkColor
        : (iconColor != null && iconColor >= 0 ? iconColor : null);
    final uri = target.uri;
    if (uri != null) {
      editor.addLinkToUri(
        pageIndex,
        quads,
        uri: uri,
        borderColor: resolvedBorder,
        underlineColor: resolvedUnderline,
        iconColor: resolvedIcon,
      );
      return;
    }
    final destination = target.destination ??
        PdfExplicitDestination.fit(target.page ?? pageIndex);
    editor.addLinkToDestination(
      pageIndex,
      quads,
      destination: destination,
      borderColor: resolvedBorder,
      underlineColor: resolvedUnderline,
      iconColor: resolvedIcon,
    );
  }

  /// Whether any page carries a marked (unburned) /Redact annotation.
  bool get hasRedactionMarks {
    for (var i = 0; i < _document.pageCount; i++) {
      if (pageAt(i).annotations.any((a) => a.subtype == 'Redact')) return true;
    }
    return false;
  }

  /// Burns every marked redaction across the document, irreversibly -
  /// covered text and images are removed from the content-stream bytes,
  /// the fill is painted, and the /Redact marks are deleted.
  ///
  /// Returns whether anything was burned. This RESETS the undo history:
  /// redaction cannot be undone (bringing the content back would defeat
  /// it), and the burned file is a fresh compaction, not a byte-prefix of
  /// the prior revision, so the prefix-based revision stack cannot hold it.
  bool applyRedactions() {
    if (!hasRedactionMarks) return false;
    final editor = PdfEditor(_document);
    final burned = editor.applyRedactions();
    _resetTo(burned, impact: editor.impact);
    return true;
  }

  /// Applies the redactions and then replaces every page that had a mark
  /// with a picture of itself, rendered at [dpi] - the strongest redaction:
  /// those pages keep no text, fonts, positions or annotations, only the
  /// pixels. Their text can no longer be selected or searched, and the file
  /// grows. Returns false when there was nothing to apply. Irreversible,
  /// like [applyRedactions].
  ///
  /// Pages are rendered as displayed (crop box and rotation applied,
  /// annotations drawn) by [render], [PdfPageRenderer.renderImage] unless a
  /// host or test supplies another.
  Future<bool> applyRedactionsAsImages({
    double dpi = 200,
    Future<PdfPageRaster> Function(PdfPage page, double pixelRatio)? render,
  }) async {
    if (!hasRedactionMarks) return false;
    final marked = [
      for (var i = 0; i < _document.pageCount; i++)
        if (_document.page(i).annotations.any((a) => a.subtype == 'Redact')) i,
    ];
    // burn a private copy: a burn edits the document it is given in place,
    // and the open one must stay as it is while the pages render
    final revision = _revisionId;
    final editor = PdfEditor(PdfDocument.open(Uint8List.fromList(bytes)));
    final burned = PdfDocument.open(editor.applyRedactions());
    final rasters = <int, PdfPageRaster>{};
    for (final i in marked) {
      final page = burned.page(i);
      // a huge page at full resolution would not fit in memory: past
      // [_maxRedactionRasterPixels] the resolution drops instead
      final area = page.cropBox.width * page.cropBox.height;
      var ratio = dpi / 72;
      if (area > 0 && area * ratio * ratio > _maxRedactionRasterPixels) {
        ratio = math.sqrt(_maxRedactionRasterPixels / area);
      }
      rasters[i] = await (render ?? _renderPageRaster)(page, ratio);
    }
    // edited meanwhile: applying now would drop that edit - leave the
    // marks for another try
    if (_revisionId != revision) return false;
    final flattened = PdfEditor(burned).replacePagesWithImages(rasters);
    _resetTo(flattened, impact: editor.impact);
    return true;
  }

  /// The most pixels [applyRedactionsAsImages] renders a page at (about
  /// 200 MB of RGBA).
  static const _maxRedactionRasterPixels = 50e6;

  static Future<PdfPageRaster> _renderPageRaster(
      PdfPage page, double pixelRatio) async {
    final image =
        await PdfPageRenderer.renderImage(page, pixelRatio: pixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) throw StateError('page could not be rendered');
      return PdfPageRaster(
        width: image.width,
        height: image.height,
        rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  }

  /// Replaces the byte buffer with [bytes] as a fresh single revision,
  /// discarding undo history. Used by [applyRedactions] (the burned file
  /// is not a prefix of the prior buffer).
  void _resetTo(Uint8List bytes, {required PdfEditImpact impact}) {
    // a file without /ID keeps filing its secrets under the hash of the bytes
    // as opened - take it before they are replaced (the burn is O(file) too)
    _resolveFormSecretId();
    final secrets = _history.current.secrets;
    _bytes = bytes;
    _used = bytes.length;
    // a burn rewrites the whole file, signed bytes included
    _dropSignatureCores();
    _history.resetTo(PdfRevisionRecord(length: bytes.length, secrets: secrets));
    _hardModified = true;
    // A burn recompacts the whole file: the new buffer is not a prefix-append
    // of the prior one, so the worker cannot update in place and must restart.
    _lastRevisionDelta = null;
    _lastRevisionImpact = impact;
    _selected.clear();
    _bumpStampsFor(impact);
    // a burn removes content irreversibly - mark it destructive so the
    // viewer blanks each page's raster instead of holding the (now
    // un-redacted) one up while the fresh render lands
    if (impact.destructive) _destructiveStampEpoch++;
    // the compaction refuses an encrypted file, so a burned file opens plainly
    // and keys are donated only when nothing burned and the editor saved an
    // ordinary incremental update
    _document = _openRevision(bytes);
    _revisionId++;
    _invalidateElements();
    notifyListeners();
  }

  void addEllipse(int pageIndex, PdfRect rect) => apply(
        (e) => e.addCircle(
          pageIndex,
          rect,
          strokeColor: _colorValue,
          strokeWidth: preferences.strokeWidth,
          fillColor: _rgbOf(preferences.shapeFillColor),
          opacity: preferences.opacity,
          dashPattern: _lineDashPattern,
          author: preferences.author,
        ),
      );

  /// Adds a line from [start] to [end]. With [arrow] the end carries a
  /// closed arrowhead (the dedicated arrow tool); otherwise the start and
  /// end endings come from the persisted [PdfEditingPreferences]
  /// ([preferences.lineStartEnding] / [preferences.lineEndEnding]).
  void addLine(
    int pageIndex,
    (double, double) start,
    (double, double) end, {
    bool arrow = false,
  }) =>
      apply(
        (e) => e.addLine(
          pageIndex,
          start,
          end,
          strokeColor: _colorValue,
          strokeWidth: preferences.strokeWidth,
          opacity: preferences.opacity,
          dashPattern: _lineDashPattern,
          startEnding: arrow ? PdfLineEnding.none : preferences.lineStartEnding,
          endEnding:
              arrow ? PdfLineEnding.closedArrow : preferences.lineEndEnding,
          author: preferences.author,
        ),
      );

  void addPolyLine(int pageIndex, List<(double, double)> points) => apply(
        (e) => e.addPolyLine(
          pageIndex,
          points,
          strokeColor: _colorValue,
          strokeWidth: preferences.strokeWidth,
          opacity: preferences.opacity,
          dashPattern: _lineDashPattern,
          startEnding: preferences.lineStartEnding,
          endEnding: preferences.lineEndEnding,
          author: preferences.author,
        ),
      );

  void addPolygon(int pageIndex, List<(double, double)> points) => apply(
        (e) => e.addPolygon(
          pageIndex,
          points,
          strokeColor: _colorValue,
          strokeWidth: preferences.strokeWidth,
          fillColor: _rgbOf(preferences.shapeFillColor),
          opacity: preferences.opacity,
          dashPattern: _lineDashPattern,
          author: preferences.author,
        ),
      );

  /// Drag out a rectangular cloudy /Polygon from an axis-aligned [rect].
  void addCloudPolygon(int pageIndex, PdfRect rect) =>
      addCloudPolygonPoints(pageIndex, [
        (rect.left, rect.bottom),
        (rect.right, rect.bottom),
        (rect.right, rect.top),
        (rect.left, rect.top),
      ]);

  /// Click out a cloudy /Polygon from an arbitrary vertex list (3+ points).
  void addCloudPolygonPoints(int pageIndex, List<(double, double)> points) =>
      apply(
        (e) => e.addPolygon(
          pageIndex,
          points,
          strokeColor: _colorValue,
          strokeWidth: preferences.strokeWidth,
          fillColor: _rgbOf(preferences.shapeFillColor),
          opacity: preferences.opacity,
          dashPattern: _lineDashPattern,
          cloudy: true,
          cloudScale: preferences.lineScale,
          author: preferences.author,
        ),
      );

  // ---------------------------------------------------------------------
  // measurements (§12.9)

  /// Whether the first page has a scale.
  bool get hasMeasurementScale => measurementScale != null;

  /// The first page's calibration. Setting it is an undoable PDF edit on
  /// unsigned documents that allow modification. Multi-page hosts should
  /// use [measurementScaleFor] and [setMeasurementScale] with the target page.
  PdfMeasurementScale? get measurementScale => measurementScaleFor(0);

  set measurementScale(PdfMeasurementScale? value) =>
      setMeasurementScale(0, value);

  // A signature identifies the drawing across later incremental saves. Keep
  // calibration out of the PDF entirely, even for certification signatures.
  String? _localScaleKey;
  String get _scaleKey => _localScaleKey ??= _resolveScaleKey();

  String _resolveScaleKey() {
    final signed = signatures;
    if (signed.isNotEmpty) {
      final contents = signed.first.contents;
      return base64UrlEncode(Sha256.of(contents.isEmpty ? bytes : contents));
    }
    final cos = _document.cos;
    if (cos.isEncrypted) {
      // A viewport changes the page dictionary. Annotation permission
      // alone does not grant the general modification bit (/P bit 4).
      final encryption = cos.resolve(cos.trailer['Encrypt']);
      final flags =
          encryption is CosDictionary ? cos.resolve(encryption['P']) : null;
      if (flags is! CosInteger || (flags.value & 8) == 0) {
        return 'restricted.${base64UrlEncode(pdfPermanentDocumentId(_document))}';
      }
    }
    return '';
  }

  String _pageScaleKey(int index) =>
      '$_scaleKey.${_document.cos.referenceTo(_page(index).dict) ?? index}';

  /// The scale on this page of the current revision. A different page's
  /// viewport and the last-used dialog value are never fallbacks.
  PdfMeasurementScale? measurementScaleFor(int pageIndex) {
    final measure = _measureFor(pageIndex);
    return measure == null ? null : PdfMeasurementScale.fromMeasure(measure);
  }

  PdfMeasure? _measureFor(int index) {
    if (index < 0 || index >= _document.pageCount) return null;
    return _localPageScale(index)?.toMeasure() ??
        pdfPageMeasureForEditing(_page(index));
  }

  PdfMeasurementScale? _localPageScale(int index) => _scaleKey.isEmpty
      ? null
      : preferences.localPageScale(_pageScaleKey(index));

  bool _calibrateAllUnscaled = false;

  /// Scope of the current reference-line gesture. Leaving the tool resets it.
  bool get calibrateAllUnscaled => _calibrateAllUnscaled;

  void beginCalibration({bool allUnscaled = false}) {
    _calibrateAllUnscaled = allUnscaled;
    tool = PdfEditTool.calibrate;
  }

  /// Calibrates [pageIndex], or only pages without a scale when [allUnscaled]
  /// is true. Signed and modification-restricted PDFs keep local overrides.
  void setMeasurementScale(int pageIndex, PdfMeasurementScale? scale,
      {bool allUnscaled = false}) {
    RangeError.checkValidIndex(
        pageIndex, _document, 'pageIndex', _document.pageCount);
    final List<int> targets;
    if (allUnscaled) {
      if (scale == null) return;
      // One tree walk primes page lookup for both the scan and the edit.
      final pages = _document.pages;
      targets = [
        for (var i = 0; i < pages.length; i++)
          // A sheet with conflicting scales requires an explicit choice.
          // Only fill pages that have no embedded or local scale at all.
          if (pages[i].measure == null && _localPageScale(i) == null) i
      ];
      if (targets.isEmpty) return;
    } else {
      if (scale == measurementScaleFor(pageIndex)) return;
      targets = [pageIndex];
    }
    if (_scaleKey.isNotEmpty) {
      for (final i in targets) {
        preferences.setLocalPageScale(_pageScaleKey(i), scale);
      }
      notifyListeners();
    } else {
      final measure = scale?.toMeasure();
      apply((editor) {
        for (final i in targets) {
          if (measure == null) {
            editor.clearPageMeasurementScale(i);
          } else {
            editor.setPageMeasurementScale(i, measure);
          }
        }
      }, pages: const []);
    }
    if (scale != null) preferences.measurementScale = scale;
  }

  /// Calibrates the drawing from a reference segment between
  /// [start] and [end] (page-space points) that represents [realLength]
  /// [unitLabel]s. The classic "two-point calibration" flow.
  void calibrateScale(
    (double, double) start,
    (double, double) end,
    double realLength,
    String unitLabel, {
    int pageIndex = 0,
    bool allUnscaled = false,
    String pageUnitLabel = 'in',
    String? areaUnitLabel,
    int precision = 100,
  }) {
    final dx = end.$1 - start.$1;
    final dy = end.$2 - start.$2;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length <= 0 || realLength <= 0) return;
    setMeasurementScale(
        pageIndex,
        PdfMeasurementScale.fromReference(
          pointLength: length,
          realLength: realLength,
          unitLabel: unitLabel,
          pageUnitLabel: pageUnitLabel,
          areaUnitLabel: areaUnitLabel,
          precision: precision,
        ),
        allUnscaled: allUnscaled);
  }

  /// The live distance readout for a segment from [start] to [end]
  /// (page-space points), or null without a scale.
  String? measuredDistance((double, double) start, (double, double) end,
      {int pageIndex = 0}) {
    final scale = _measureFor(pageIndex);
    if (scale == null) return null;
    final dx = end.$1 - start.$1;
    final dy = end.$2 - start.$2;
    return scale.formatDistance(math.sqrt(dx * dx + dy * dy));
  }

  /// The live perimeter readout (sum of segment lengths) for a page-space
  /// polyline through [points], or null without a scale.
  String? measuredPerimeter(List<(double, double)> points,
      {int pageIndex = 0}) {
    final scale = _measureFor(pageIndex);
    if (scale == null || points.length < 2) return null;
    var total = 0.0;
    for (var i = 0; i + 1 < points.length; i++) {
      final dx = points[i + 1].$1 - points[i].$1;
      final dy = points[i + 1].$2 - points[i].$2;
      total += math.sqrt(dx * dx + dy * dy);
    }
    return scale.formatDistance(total);
  }

  /// The live area readout (shoelace) for a page-space polygon through
  /// [points], or null without a scale or fewer than three points.
  String? measuredArea(List<(double, double)> points, {int pageIndex = 0}) {
    final scale = _measureFor(pageIndex);
    if (scale == null || points.length < 3) return null;
    return scale.formatArea(pdfShoelaceArea(points));
  }

  /// The live net-area readout (outer shoelace minus [holes]) for a
  /// page-space polygon, or null without a scale or fewer than three points.
  String? measuredNetArea(
    List<(double, double)> points, [
    List<List<(double, double)>> holes = const [],
    int pageIndex = 0,
  ]) {
    final scale = _measureFor(pageIndex);
    if (scale == null || points.length < 3) return null;
    return scale.formatArea(pdfNetPolygonArea(points, holes));
  }

  /// The live volume readout (area × [depth], depth in the scale's unit)
  /// for a page-space polygon, or null without a scale.
  String? measuredVolume(List<(double, double)> points, double depth,
      {int pageIndex = 0}) {
    final scale = _measureFor(pageIndex);
    if (scale == null || points.length < 3) return null;
    return scale.formatVolume(pdfShoelaceArea(points), depth);
  }

  /// The live angle readout (degrees at the middle vertex) for the three
  /// page-space [points], or null with fewer than three. Needs no scale -
  /// an angle is unit-free.
  String? measuredAngle(List<(double, double)> points, {int pageIndex = 0}) {
    if (points.length < 3) return null;
    return (_measureFor(pageIndex) ??
            PdfMeasure.scale(unitsPerPoint: 1, unitLabel: ''))
        .formatAngle(pdfMeasurementAngle(points));
  }

  /// The live slope readout (inclination above horizontal, degrees) for a
  /// segment from [start] to [end]. Needs no scale.
  String? measuredSlope((double, double) start, (double, double) end,
      {int pageIndex = 0}) {
    return (_measureFor(pageIndex) ??
            PdfMeasure.scale(unitsPerPoint: 1, unitLabel: ''))
        .formatAngle(pdfSlopeDegrees(start, end));
  }

  /// The live arc-length readout for the three page-space [points] (start,
  /// mid, end on the arc), or null without a scale or fewer than three.
  String? measuredArc(List<(double, double)> points, {int pageIndex = 0}) {
    final scale = _measureFor(pageIndex);
    if (scale == null || points.length < 3) return null;
    final metrics = pdfArcMetrics(points[0], points[1], points[2]);
    final len = metrics?.length ?? pdfPolylineLength(points);
    return scale.formatDistance(len);
  }

  /// Adds a measurement annotation of [kind] through [points] using the
  /// page scale (count needs none). [depth] feeds a volume,
  /// [holes] cut a net-area polygon, [label] buckets the running total.
  /// [valueText] is a value the user wrote, shown and totalled in place of
  /// the computed one ([PdfEditTool.measureCustom]); it needs no scale.
  /// A no-op for a scaled kind with neither a scale nor a written value.
  void addMeasurement(
    int pageIndex,
    PdfMeasurementKind kind,
    List<(double, double)> points, {
    double? depth,
    List<List<(double, double)>> holes = const [],
    String? label,
    String? valueText,
  }) {
    final scale = _measureFor(pageIndex);
    final written = valueText?.trim() ?? '';
    if (scale == null && written.isEmpty && kind != PdfMeasurementKind.count) {
      return;
    }
    apply(
      (e) => e.addMeasurement(
        pageIndex,
        kind,
        points,
        measure: scale,
        depth: depth,
        holes: holes,
        label: label,
        valueText: written.isEmpty ? null : written,
        strokeColor: _colorValue,
        strokeWidth: preferences.strokeWidth,
        fillColor: _rgbOf(preferences.shapeFillColor),
        opacity: preferences.opacity,
        dashPattern: _lineDashPattern,
        // the caption is base-14 text; an embedded selection falls back
        // to the active standard family
        captionFont: preferences.fontFamily,
        captionSize: preferences.fontSize,
        startEnding: preferences.lineStartEnding,
        endEnding: preferences.lineEndEnding,
        author: preferences.author,
      ),
    );
  }

  /// Drops a single count marker at the page-space [point], tagged [label]
  /// so the running total tallies it with its siblings.
  void addCountMark(int pageIndex, (double, double) point, {String? label}) =>
      addMeasurement(
          pageIndex,
          PdfMeasurementKind.count,
          [
            point,
          ],
          label: label);

  /// The per-tool running totals over the live document - the takeoff
  /// register's data source. Rebuilt on demand (cheap: a single annotation
  /// walk), so callers refresh it whenever the controller notifies.
  PdfTakeoffSummary get takeoffSummary => PdfTakeoffSummary.of(_document);

  /// Calibration now persists at the point of editing. Kept for hosts
  /// that explicitly requested persistence after setting the scale.
  @Deprecated(
      'Scales persist automatically. Use setMeasurementScale for a page.')
  void persistScaleToDocument({int? pageIndex}) {}

  /// Page scales are adopted on demand. Reports whether page one has one.
  bool adoptDocumentScale() => hasMeasurementScale;

  bool _pageIsSideways(int pageIndex) {
    final r = _page(pageIndex).rotation % 360;
    return r == 90 || r == 270;
  }

  double _visualPageWidth(int pageIndex) {
    final box = _page(pageIndex).cropBox;
    return _pageIsSideways(pageIndex) ? box.height : box.width;
  }

  double _visualPageHeight(int pageIndex) {
    final box = _page(pageIndex).cropBox;
    return _pageIsSideways(pageIndex) ? box.width : box.height;
  }

  ({double width, double height}) _visualSizeOfPageRect(
    int pageIndex,
    PdfRect rect,
  ) {
    return _pageIsSideways(pageIndex)
        ? (width: rect.height, height: rect.width)
        : (width: rect.width, height: rect.height);
  }

  /// A page-space rect of the given *visual* size - the size the reader
  /// sees, so a sideways page swaps the axes - centered on ([x], [y]).
  ///
  /// The centre is taken as given. A placement near (or past) the page edge
  /// keeps the point the user picked and lets the annotation hang off the
  /// paper; the renderer clips it against the page the way any conforming
  /// viewer does, so what is committed is what the preview showed. Only
  /// placements with no user-chosen point - the paste cascade - stay
  /// tethered to the page ([_tetherShift]).
  PdfRect _pageRectForVisualSize(
    int pageIndex,
    double x,
    double y, {
    required double width,
    required double height,
  }) {
    final sideways = _pageIsSideways(pageIndex);
    final pageW = sideways ? height : width;
    final pageH = sideways ? width : height;
    return PdfRect(
      x - pageW / 2,
      y - pageH / 2,
      x + pageW / 2,
      y + pageH / 2,
    );
  }

  void addFreeText(int pageIndex, PdfRect rect, String text) => apply(
        (e) => e.addFreeText(
          pageIndex,
          rect,
          text,
          fontSize: preferences.fontSize,
          font: activeFont ?? preferences.fontFamily,
          align: preferences.textAlign,
          verticalAlign: preferences.textVerticalAlign,
          color: _colorValue,
          fillColor: _rgbOf(preferences.textFillColor),
          borderColor: _rgbOf(preferences.textBorderColor),
          borderWidth: preferences.strokeWidth,
          opacity: preferences.opacity,
          lineSpacing: _lineSpacing,
          charSpacing: _charSpacing,
          horizontalScale: _fontWidth,
          underline: _textUnderline,
          pageRotation: _page(pageIndex).rotation,
          author: preferences.author,
        ),
      );

  /// Places a callout: a [text] box at [rect] with a leader line pointing at
  /// [target] on the page (both in page space). Mirrors [addFreeText] for the
  /// box styling and points the arrow with the tool's stroke color/width.
  void addCallout(
    int pageIndex,
    PdfRect rect,
    String text,
    (double, double) target,
  ) =>
      apply(
        (e) => e.addCallout(
          pageIndex,
          rect,
          text,
          target,
          fontSize: preferences.fontSize,
          font: activeFont ?? preferences.fontFamily,
          align: preferences.textAlign,
          verticalAlign: preferences.textVerticalAlign,
          color: _colorValue,
          fillColor: _rgbOf(preferences.textFillColor),
          // the box outline and leader share one stroke; fall back to the
          // text color so the arrow always has a definite color/width
          strokeColor: _rgbOf(preferences.textBorderColor) ?? _colorValue,
          strokeWidth: preferences.strokeWidth,
          opacity: preferences.opacity,
          pageRotation: _page(pageIndex).rotation,
          author: preferences.author,
        ),
      );

  /// Places a cloud callout ([PdfEditTool.cloudCallout]): a revision cloud
  /// around [region] and the [text] note at [rect], joined by a plain leader
  /// from the note to the cloud (all page space). The note is borderless
  /// text in the tool's colour, over [PdfEditingPreferences.textFillColor];
  /// the cloud and leader share the stroke ([PdfEditingPreferences.
  /// textBorderColor], else the text colour) and the scallops follow
  /// [PdfEditingPreferences.lineScale].
  void addCloudCallout(
    int pageIndex,
    PdfRect region,
    PdfRect rect,
    String text,
  ) =>
      apply(
        (e) => e.addCallout(
          pageIndex,
          rect,
          text,
          (region.left, region.top),
          region:
              PdfCalloutRegion.rect(region, cloudScale: preferences.lineScale),
          fontSize: preferences.fontSize,
          font: activeFont ?? preferences.fontFamily,
          align: preferences.textAlign,
          verticalAlign: preferences.textVerticalAlign,
          color: _colorValue,
          fillColor: _rgbOf(preferences.textFillColor),
          strokeColor: _rgbOf(preferences.textBorderColor) ?? _colorValue,
          strokeWidth: preferences.strokeWidth,
          outlineColor: (null,),
          ending: PdfLineEnding.none,
          opacity: preferences.opacity,
          pageRotation: _page(pageIndex).rotation,
          author: preferences.author,
        ),
      );

  void addFreeTextRich(
    int pageIndex,
    PdfRect rect,
    List<PdfFreeTextRun> runs,
  ) =>
      apply(
        (e) => e.addFreeTextRich(
          pageIndex,
          rect,
          runs,
          align: preferences.textAlign,
          verticalAlign: preferences.textVerticalAlign,
          fillColor: _rgbOf(preferences.textFillColor),
          borderColor: _rgbOf(preferences.textBorderColor),
          borderWidth: preferences.strokeWidth,
          opacity: preferences.opacity,
          lineSpacing: _lineSpacing,
          charSpacing: _charSpacing,
          horizontalScale: _fontWidth,
          pageRotation: _page(pageIndex).rotation,
          author: preferences.author,
        ),
      );

  /// Places [text] as a default-sized FreeText annotation centered on
  /// ([x], [y]) in page space. This is used by keyboard paste from the
  /// system text clipboard, so the text lands under the cursor like
  /// annotation paste. The box is clamped into the page's crop box and
  /// the new annotation is selected.
  bool placeFreeText(
    int pageIndex,
    double x,
    double y,
    String text, {
    double width = 220,
  }) {
    if (text.contains('\t')) {
      try {
        return placeTable(pageIndex, x, y, PdfTableData.fromTsv(text));
      } on FormatException {
        return false;
      }
    }
    final value = text.trimRight();
    if (value.trim().isEmpty) return false;
    if (pageIndex < 0 || pageIndex >= _document.pageCount) return false;
    final fontSize = preferences.fontSize;
    final lineHeight = fontSize * 1.2;
    final lines = value.split('\n').length.clamp(1, 12);
    final w = width.clamp(48.0, _visualPageWidth(pageIndex) * 0.9);
    final h = (lineHeight * lines + fontSize).clamp(
      24.0,
      _visualPageHeight(pageIndex) * 0.9,
    );
    final rect = _pageRectForVisualSize(pageIndex, x, y, width: w, height: h);
    final pasted = apply(
      (e) => e.addFreeText(
        pageIndex,
        rect,
        value,
        fontSize: fontSize,
        font: activeFont ?? preferences.fontFamily,
        align: preferences.textAlign,
        verticalAlign: preferences.textVerticalAlign,
        color: _colorValue,
        fillColor: _rgbOf(preferences.textFillColor),
        borderColor: _rgbOf(preferences.textBorderColor),
        borderWidth: preferences.strokeWidth,
        opacity: preferences.opacity,
        pageRotation: _page(pageIndex).rotation,
        author: preferences.author,
      ),
    );
    if (!pasted) return false;
    tool = PdfEditTool.select;
    final total = _page(pageIndex).annotations.length;
    _selected
      ..clear()
      ..add((pageIndex, total - 1));
    notifyListeners();
    return true;
  }

  /// Copies cell values for Excel. Old PDF-specific clipboards must not win
  /// over this newer text copy when Paste returns to a PDF page.
  Future<void> copyTableCellsText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    _clipboard.clear();
    pageClipboard.clear();
  }

  /// Inserts one movable, resizable table annotation. Cell values remain
  /// editable after saving and reopening; ordinary viewers see its vector AP.
  bool placeTable(int pageIndex, double x, double y, PdfTableData table) {
    if (_disposed || pageIndex < 0 || pageIndex >= _document.pageCount) {
      return false;
    }
    final scale = math.min(
        1.0,
        math.min(_visualPageWidth(pageIndex) * .9 / table.width,
            _visualPageHeight(pageIndex) * .9 / table.height));
    final rect = _pageRectForVisualSize(pageIndex, x, y,
        width: table.width * scale, height: table.height * scale);
    if (!apply((e) =>
        e.addTable(pageIndex, rect, table, author: preferences.author))) {
      return false;
    }
    tool = PdfEditTool.select;
    _selected
      ..clear()
      ..add((pageIndex, _page(pageIndex).annotations.length - 1));
    notifyListeners();
    return true;
  }

  bool updateTable(int pageIndex, int slot, PdfTableData table,
      {required int expectedRevision}) {
    if (_disposed || expectedRevision != revisionId) return false;
    final annotation = annotationAt(pageIndex, slot);
    if (annotation == null ||
        !isAnnotationEditable(annotation) ||
        annotation.isLockedContents) {
      return false;
    }
    return apply((e) => e.updateTable(pageIndex, annotation, table));
  }

  void addStamp(int pageIndex, PdfRect rect, String text, {int? color}) =>
      apply(
        (e) => e.addStamp(
          pageIndex,
          rect,
          text,
          color: color ?? _colorValue,
          opacity: preferences.opacity,
          pageRotation: _page(pageIndex).rotation,
          author: preferences.author,
        ),
      );

  void addCustomStamp(int pageIndex, PdfRect rect, PdfCustomStamp stamp) =>
      apply(
        (e) {
          final templateValues = _resolvedStampTemplateValues();
          final text = pdfResolveStampTemplateText(stamp.text, templateValues);
          final template = stamp.template;
          if (template == null) {
            e.addStamp(
              pageIndex,
              rect,
              text,
              color: stamp.color,
              opacity: preferences.opacity,
              pageRotation: _page(pageIndex).rotation,
              author: preferences.author,
              stampType: stamp.type,
              stampTags: stamp.tags,
            );
          } else {
            e.addTemplateStamp(
              pageIndex,
              rect,
              template,
              contents: text,
              color: stamp.color,
              opacity: preferences.opacity,
              pageRotation: _page(pageIndex).rotation,
              author: preferences.author,
              stampType: stamp.type,
              stampTags: stamp.tags,
              templateValues: templateValues,
            );
          }
        },
      );

  /// Places [imageBytes] (PNG or JPEG) centered on ([x], [y]) in page
  /// space, [maxSize] points on its longest side, preserving the image's
  /// aspect ratio and capped at 90% of the page so it is never larger than
  /// the paper. The centre is the point given, so an image dropped at the
  /// edge hangs off the page rather than jumping inward.
  /// Returns false when the bytes aren't a decodable PNG or JPEG.
  bool placeImage(
    int pageIndex,
    double x,
    double y,
    Uint8List imageBytes, {
    double maxSize = 200,
  }) {
    final PdfEmbeddableImage image;
    try {
      image = PdfEmbeddableImage.decode(imageBytes);
    } catch (_) {
      return false;
    }
    return _placeDecodedImage(pageIndex, x, y, image, maxSize: maxSize);
  }

  /// Async counterpart to [placeImage]. PNG preparation can be CPU-heavy for
  /// large images, so the built-in UI uses this worker-backed path.
  Future<bool> placeImageAsync(
    int pageIndex,
    double x,
    double y,
    Uint8List imageBytes, {
    double maxSize = 200,
  }) async {
    final revision = _revisionId;
    final image = await _decodeEmbeddableImageAsync(imageBytes);
    if (image == null ||
        _disposed ||
        _revisionId != revision ||
        pageIndex < 0 ||
        pageIndex >= _document.pageCount) {
      return false;
    }
    return _placeDecodedImage(pageIndex, x, y, image, maxSize: maxSize);
  }

  /// Inserts [imageBytes] (PNG or JPEG) fitted within [box] (page space),
  /// centered and preserving the image's aspect ratio. The drag-out
  /// counterpart of [placeImage]. Returns false when the bytes aren't a
  /// decodable PNG or JPEG, or [box] is degenerate.
  bool addImageInRect(int pageIndex, PdfRect box, Uint8List imageBytes) {
    if (box.width <= 0 || box.height <= 0) return false;
    final PdfEmbeddableImage image;
    try {
      image = PdfEmbeddableImage.decode(imageBytes);
    } catch (_) {
      return false;
    }
    return _addDecodedImageInRect(pageIndex, box, image);
  }

  /// Async counterpart to [addImageInRect]. See [placeImageAsync].
  Future<bool> addImageInRectAsync(
    int pageIndex,
    PdfRect box,
    Uint8List imageBytes,
  ) async {
    if (box.width <= 0 || box.height <= 0) return false;
    final revision = _revisionId;
    final image = await _decodeEmbeddableImageAsync(imageBytes);
    if (image == null ||
        _disposed ||
        _revisionId != revision ||
        pageIndex < 0 ||
        pageIndex >= _document.pageCount) {
      return false;
    }
    return _addDecodedImageInRect(pageIndex, box, image);
  }

  Future<PdfEmbeddableImage?> _decodeEmbeddableImageAsync(
    Uint8List imageBytes,
  ) async {
    try {
      return await compute(
        _decodeEmbeddableImage,
        imageBytes,
        debugLabel: 'pdf-image-embed',
      );
    } catch (_) {
      return null;
    }
  }

  bool _placeDecodedImage(
    int pageIndex,
    double x,
    double y,
    PdfEmbeddableImage image, {
    required double maxSize,
  }) {
    final aspect = image.height == 0 ? 1.0 : image.width / image.height;
    var w = aspect >= 1 ? maxSize : maxSize * aspect;
    var h = aspect >= 1 ? maxSize / aspect : maxSize;
    final maxW = _visualPageWidth(pageIndex) * 0.9;
    final maxH = _visualPageHeight(pageIndex) * 0.9;
    if (w > maxW) (w, h) = (maxW, h * maxW / w);
    if (h > maxH) (w, h) = (w * maxH / h, maxH);
    return _addImageStamp(
      pageIndex,
      _pageRectForVisualSize(pageIndex, x, y, width: w, height: h),
      image,
    );
  }

  bool _addDecodedImageInRect(
    int pageIndex,
    PdfRect box,
    PdfEmbeddableImage image,
  ) {
    if (box.width <= 0 || box.height <= 0) return false;
    final aspect = image.height == 0 ? 1.0 : image.width / image.height;
    var (width: w, height: h) = _visualSizeOfPageRect(pageIndex, box);
    if (w / h > aspect) {
      w = h * aspect;
    } else {
      h = w / aspect;
    }
    final cx = (box.left + box.right) / 2, cy = (box.bottom + box.top) / 2;
    return _addImageStamp(
      pageIndex,
      _pageRectForVisualSize(pageIndex, cx, cy, width: w, height: h),
      image,
    );
  }

  bool _addImageStamp(int pageIndex, PdfRect rect, PdfEmbeddableImage image) {
    final added = apply(
      (e) => e.addImageStamp(
        pageIndex,
        rect,
        image,
        opacity: preferences.opacity,
        pageRotation: _page(pageIndex).rotation,
        author: preferences.author,
      ),
    );
    if (!added) return false;
    tool = PdfEditTool.select;
    final total = _page(pageIndex).annotations.length;
    _selected
      ..clear()
      ..add((pageIndex, total - 1));
    notifyListeners();
    return true;
  }

  /// Adds a sticky note with its top-left corner at ([x], [y]).
  void addNote(int pageIndex, double x, double y, String text) => apply(
        (e) => e.addNote(
          pageIndex,
          x,
          y,
          text,
          color: _colorValue,
          pageRotation: _page(pageIndex).rotation,
          author: preferences.author,
        ),
      );

  // ---------------------------------------------------------------------
  // signature

  /// The user's persisted signature library.
  List<PdfSavedSignature> get savedSignatures => preferences.savedSignatures;

  /// The signature currently used by [placeSignature].
  PdfSavedSignature? get activeSavedSignature =>
      preferences.activeSavedSignature;

  /// Selects [signature] for repeated placement. The creation colour and pen
  /// follow the signature's saved drawing style, and remain editable through
  /// the normal toolbar controls afterwards.
  void selectSavedSignature(PdfSavedSignature signature) {
    final index =
        savedSignatures.indexWhere((entry) => entry.id == signature.id);
    if (index == -1) return;
    final current = savedSignatures[index];
    preferences.activeSavedSignature = current;
    color = Color(0xFF000000 | current.signature.color);
    preferences.strokeWidth = current.signature.strokeWidth;
  }

  /// Adds [signature] to the library and makes it active.
  PdfSavedSignature addSavedSignature(PdfInkSignature signature,
      {String? name}) {
    final entry = PdfSavedSignature.create(
      name: _nextSavedName(
          name, 'Signature', savedSignatures.map((entry) => entry.name)),
      signature: signature,
    );
    preferences.savedSignatures = [...savedSignatures, entry];
    selectSavedSignature(entry);
    return entry;
  }

  /// Renames a saved signature without changing its active identity.
  bool renameSavedSignature(PdfSavedSignature signature, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    final index =
        savedSignatures.indexWhere((entry) => entry.id == signature.id);
    if (index == -1) return false;
    final next = savedSignatures[index].copyWith(name: trimmed);
    preferences.savedSignatures = [
      for (var i = 0; i < savedSignatures.length; i++)
        i == index ? next : savedSignatures[i],
    ];
    return true;
  }

  /// Replaces a saved signature's drawing while retaining its name and id.
  bool redrawSavedSignature(
      PdfSavedSignature signature, PdfInkSignature drawing) {
    final index =
        savedSignatures.indexWhere((entry) => entry.id == signature.id);
    if (index == -1) return false;
    final next = savedSignatures[index].copyWith(signature: drawing);
    preferences.savedSignatures = [
      for (var i = 0; i < savedSignatures.length; i++)
        i == index ? next : savedSignatures[i],
    ];
    if (preferences.activeSavedSignature?.id == signature.id) {
      selectSavedSignature(next);
    }
    return true;
  }

  /// Removes a saved signature. If it was active, the next remaining entry
  /// becomes active automatically.
  void removeSavedSignature(PdfSavedSignature signature) {
    final wasActive = activeSavedSignature?.id == signature.id;
    preferences.savedSignatures = [
      for (final entry in savedSignatures)
        if (entry.id != signature.id) entry,
    ];
    // Preferences chooses the replacement identity. Seed the creation style
    // as well, just as an explicit picker selection does, so deleting the
    // active row cannot leave the next signature using the deleted ink style.
    final replacement = activeSavedSignature;
    if (wasActive && replacement != null) selectSavedSignature(replacement);
  }

  /// The layout [placeSignature] would commit for a tap at ([x], [y]):
  /// the page-space strokes, pressures, ink color, and stroke width -
  /// what the signature tool's live preview paints under the pointer.
  /// The ink and the pen both follow the tool's current [color] and
  /// [PdfEditingPreferences.strokeWidth] (not the colour and pen the
  /// signature was drawn in - drawing one only seeds them), so retuning
  /// the toolbar retunes the signature without a redraw. Null when no
  /// signature is saved.
  ({
    List<List<(double, double)>> strokes,
    List<List<double>?> pressures,
    int color,
    double strokeWidth,
  })? signaturePlacement(int pageIndex, double x, double y,
      {double width = PdfInkSignature.referenceWidth}) {
    final signature = preferences.signature;
    if (signature == null) return null;
    final box = _page(pageIndex).cropBox;
    final aspect = signature.aspect > 0 ? signature.aspect : 2.0;
    var w = width.clamp(8.0, box.width * 0.9);
    var h = w / aspect;
    if (h > box.height * 0.9) {
      h = box.height * 0.9;
      w = h * aspect;
    }
    // the tap is authoritative: a signature dropped at the edge hangs off
    // the page rather than jumping back onto it
    final left = x - w / 2, top = y + h / 2;
    return (
      strokes: [
        for (final stroke in signature.strokes)
          [
            // normalized pad space is y-down; page space is y-up
            for (final (nx, ny) in stroke) (left + nx * w, top - ny * h),
          ],
      ],
      pressures: signature.pressures,
      // follow the selected toolbar colour, like every other tool
      color: _colorValue,
      // and the tool's pen width, quoted at the default size and scaled
      // with the size actually placed, so a signature squeezed onto a
      // small page keeps its proportions
      strokeWidth: math.max(
          0.1, preferences.strokeWidth * w / PdfInkSignature.referenceWidth),
    );
  }

  /// Stamps [preferences.signature] as an Ink annotation centered on ([x], [y]) in
  /// page space, [width] points wide (capped at 90% of the page so a
  /// signature is never wider than the paper it sits on; the centre is
  /// taken as given, so one dropped at the edge hangs off it). Keeps the
  /// signature's pen pressures; the ink colour and pen width come from the
  /// tool - see [signaturePlacement]. Returns false when none is saved.
  bool placeSignature(int pageIndex, double x, double y,
      {double width = PdfInkSignature.referenceWidth}) {
    final placement = signaturePlacement(pageIndex, x, y, width: width);
    if (placement == null) return false;
    return apply(
      (e) => e.addInk(
        pageIndex,
        placement.strokes,
        color: placement.color,
        strokeWidth: placement.strokeWidth,
        opacity: 1,
        pressures: placement.pressures,
        author: preferences.author,
      ),
    );
  }

  // ---------------------------------------------------------------------
  // custom stamps

  List<PdfCustomStamp> _providedCustomStamps = const [];

  /// Stamps supplied by the host app for this editing session.
  ///
  /// They are shown alongside [savedCustomStamps] in the picker but are not
  /// written to [preferences]. Use this for organization/workflow stamps
  /// managed by the Flutter app.
  List<PdfCustomStamp> get providedCustomStamps => _providedCustomStamps;

  set providedCustomStamps(List<PdfCustomStamp> value) {
    final next = List<PdfCustomStamp>.unmodifiable(value);
    if (listEquals(next, _providedCustomStamps)) return;
    _providedCustomStamps = next;
    final active = _activeStamp;
    if (active != null &&
        !next.contains(active) &&
        !preferences.customStamps.contains(active)) {
      _activeStamp = null;
    }
    notifyListeners();
  }

  /// User-authored custom stamps persisted on this device.
  List<PdfCustomStamp> get savedCustomStamps => preferences.customStamps;

  /// The user's saved custom stamps. Persisted with the other
  /// [preferences], so they survive app restarts. Created in
  /// [showPdfStampEditor] (usually via the picker, [showPdfStampPicker]).
  ///
  /// This combines [providedCustomStamps] and [savedCustomStamps].
  List<PdfCustomStamp> get customStamps => List.unmodifiable([
        ..._providedCustomStamps,
        ...preferences.customStamps,
      ]);

  /// Whether [stamp] is one of the user's saved, removable stamps.
  bool isSavedCustomStamp(PdfCustomStamp stamp) =>
      preferences.customStamps.contains(stamp);

  /// Appends [stamp] to the saved list.
  void saveCustomStamp(PdfCustomStamp stamp) =>
      preferences.customStamps = [...preferences.customStamps, stamp];

  /// Saves an independent copy of a library stamp, preserving its artwork,
  /// fields and metadata, and selects the copy for placement.
  PdfCustomStamp duplicateCustomStamp(PdfCustomStamp stamp) {
    final detached = PdfCustomStamp.decode(stamp.encode())!;
    final copy = PdfCustomStamp(
      id: 'copy-${DateTime.now().microsecondsSinceEpoch}-${_stampCopySequence++}',
      text: detached.text,
      color: detached.color,
      template: detached.template,
      type: detached.type,
      tags: detached.tags,
    );
    saveCustomStamp(copy);
    activeStamp = copy;
    return copy;
  }

  static int _stampCopySequence = 0;

  /// Replaces a user-saved stamp with [next]. If [stamp] is active, the
  /// edited stamp remains active. Returns false for app-supplied stamps.
  bool replaceCustomStamp(PdfCustomStamp stamp, PdfCustomStamp next) {
    final saved = preferences.customStamps;
    final index = saved.indexOf(stamp);
    if (index == -1) return false;
    if (_activeStamp == stamp) _activeStamp = next;
    preferences.customStamps = [
      for (var i = 0; i < saved.length; i++) i == index ? next : saved[i],
    ];
    return true;
  }

  /// Removes [stamp] from the saved list. If it was the active stamp,
  /// the stamp tool falls back to prompting for text.
  void removeCustomStamp(PdfCustomStamp stamp) {
    preferences.customStamps = [
      for (final saved in preferences.customStamps)
        if (saved != stamp) saved,
    ];
    if (_activeStamp == stamp) {
      _activeStamp = null;
      notifyListeners();
    }
  }

  /// The reusable stamp [annotation] can go back into the collection as, or
  /// null when it carries no design worth saving.
  ///
  /// A stamp this editor placed from a template comes back exactly: the
  /// design travels with the annotation ([PdfAnnotation.stampTemplate]) with
  /// its `{{field}}` placeholders unresolved, so a stamp saved off the page
  /// keeps filling in today's date on future placements. Any other stamp -
  /// a legacy text stamp, or one from another producer - is recovered as a
  /// text stamp from its caption and colour, the classic look the stamp tool
  /// draws. Stamps with neither (count check-marks, pasted vector snapshots,
  /// pictures, and templates too large to have been recorded) yield null.
  PdfCustomStamp? customStampOf(PdfAnnotation annotation) {
    if (annotation.subtype != 'Stamp' || annotation.isCheckMark) return null;
    final color = annotation.color ?? 0xC03030;
    final contents = annotation.contents?.trim() ?? '';
    final template = annotation.stampTemplate;
    if (template != null && template.isValid) {
      return PdfCustomStamp(
        // The unresolved caption, so the saved stamp reads like its design
        // rather than like the day it was placed.
        text: _stampTemplateCaption(template) ?? contents,
        color: color,
        template: template,
        type: annotation.stampType,
        tags: annotation.stampTags,
      );
    }
    if (annotation.isImageStamp || contents.isEmpty) return null;
    if (PdfEditor(_document).isVectorSnapshotStamp(annotation)) return null;
    return PdfCustomStamp(
      text: contents,
      color: color,
      type: annotation.stampType,
      tags: annotation.stampTags,
    );
  }

  /// The caption of [template]: its first non-empty text component, as
  /// written. Null for a design made only of shapes or pictures.
  static String? _stampTemplateCaption(PdfStampTemplate template) {
    for (final component in template.components) {
      if (component.type == PdfStampTemplateComponentType.text &&
          component.text.trim().isNotEmpty) {
        return component.text.trim();
      }
    }
    return null;
  }

  /// Whether [saveSelectedAsCustomStamp] has something to save: exactly one
  /// stamp annotation is selected and [customStampOf] can recover it.
  bool get canSaveSelectedAsCustomStamp {
    if (_selected.length != 1) return false;
    final annotation = selectedAnnotation;
    return annotation != null && customStampOf(annotation) != null;
  }

  /// Saves the selected stamp annotation into the user's stamp collection
  /// and makes it the [activeStamp], so the next tap of the stamp tool
  /// places it again. The right-click "Save to stamps" action.
  ///
  /// Saving a stamp that is already in the collection (a re-save, or a
  /// second copy of one already placed) doesn't duplicate the entry - it
  /// just becomes active. Returns the saved stamp, or null when the
  /// selection has no recoverable design ([canSaveSelectedAsCustomStamp]).
  PdfCustomStamp? saveSelectedAsCustomStamp() {
    if (_selected.length != 1) return null;
    final annotation = selectedAnnotation;
    if (annotation == null) return null;
    final stamp = customStampOf(annotation);
    if (stamp == null) return null;
    if (!customStamps.contains(stamp)) saveCustomStamp(stamp);
    activeStamp = stamp;
    return stamp;
  }

  PdfCustomStamp? _activeStamp;

  /// The custom stamp the stamp tool places on tap. Null means the
  /// classic flow: drag out a box and type the caption. Not persisted -
  /// each session starts in the classic flow.
  PdfCustomStamp? get activeStamp => _activeStamp;

  set activeStamp(PdfCustomStamp? value) {
    if (value == _activeStamp) return;
    _activeStamp = value;
    notifyListeners();
  }

  void _recolorActiveStamp(Color color) {
    final active = _activeStamp;
    if (active == null) return;
    final rgb = color.toARGB32() & 0xFFFFFF;
    final next = PdfCustomStamp(
      id: active.id,
      text: active.text,
      color: rgb,
      template: active.template == null
          ? null
          : PdfStampTemplate(
              width: active.template!.width,
              height: active.template!.height,
              components: [
                for (final component in active.template!.components)
                  component.type == PdfStampTemplateComponentType.image
                      ? component
                      : component.copyWith(color: rgb),
              ],
            ),
      type: active.type,
      tags: active.tags,
    );
    if (next == active) return;
    _activeStamp = next;
    final saved = preferences.customStamps;
    final savedIndex = saved.indexOf(active);
    if (savedIndex == -1) {
      notifyListeners();
      return;
    }
    preferences.customStamps = [
      for (var i = 0; i < saved.length; i++) i == savedIndex ? next : saved[i],
    ];
  }

  /// Places [activeStamp] centered on ([x], [y]) in page space. Text-only
  /// stamps default to 40 points tall and auto-size from their caption;
  /// template stamps default to the template's own width/height. Passing
  /// [height] keeps the old explicit-height behavior for either kind. The
  /// stamp is never sized past 90% of the page, but the centre is the point
  /// given, so one dropped at the edge hangs off the page.
  /// Returns false when no stamp is active.
  bool placeStamp(int pageIndex, double x, double y, {double? height}) {
    final stamp = _activeStamp;
    if (stamp == null) return false;
    final template = stamp.template;
    if (template != null) {
      final rect = _stampTemplatePlacement(
        pageIndex,
        x,
        y,
        template,
        height: height,
      );
      if (rect == null) return false;
      return apply(
        (e) {
          final templateValues = _resolvedStampTemplateValues();
          e.addTemplateStamp(
            pageIndex,
            rect,
            template,
            contents: pdfResolveStampTemplateText(stamp.text, templateValues),
            color: stamp.color,
            opacity: preferences.opacity,
            pageRotation: _page(pageIndex).rotation,
            author: preferences.author,
            stampType: stamp.type,
            stampTags: stamp.tags,
            templateValues: templateValues,
          );
        },
      );
    }
    return placeTextStamp(
      pageIndex,
      x,
      y,
      _resolveStampText(stamp.text),
      height: height ?? 40,
      color: stamp.color,
      stampType: stamp.type,
      stampTags: stamp.tags,
    );
  }

  /// The page-space rect [placeStamp] would use for the current
  /// [activeStamp]. Null when no stamp is active or its template is invalid.
  PdfRect? stampPlacement(int pageIndex, double x, double y, {double? height}) {
    final stamp = _activeStamp;
    if (stamp == null) return null;
    final template = stamp.template;
    return template == null
        ? textStampPlacement(
            pageIndex,
            x,
            y,
            _resolveStampText(stamp.text),
            height: height ?? 40,
          )
        : _stampTemplatePlacement(pageIndex, x, y, template, height: height);
  }

  PdfRect? _stampTemplatePlacement(
    int pageIndex,
    double x,
    double y,
    PdfStampTemplate template, {
    double? height,
  }) {
    if (!template.isValid) return null;
    final h = (height ?? template.height).clamp(
      8.0,
      _visualPageHeight(pageIndex) * 0.9,
    );
    final aspect = template.width / template.height;
    var w = h * aspect;
    final maxW = _visualPageWidth(pageIndex) * 0.9;
    final maxH = _visualPageHeight(pageIndex) * 0.9;
    var fittedH = h;
    if (w > maxW) {
      w = maxW;
      fittedH = w / aspect;
    }
    if (fittedH > maxH) {
      fittedH = maxH;
      w = fittedH * aspect;
    }
    return _pageRectForVisualSize(pageIndex, x, y, width: w, height: fittedH);
  }

  /// Places a default-sized stamp captioned [text], centered on ([x], [y])
  /// in page space and auto-sized from the caption (like [placeStamp], but
  /// with arbitrary text/colour). This is the stamp tool's tap-to-place:
  /// tapping without dragging out a box drops a stamp at a sensible size.
  /// [color] null uses the selected toolbar colour.
  bool placeTextStamp(
    int pageIndex,
    double x,
    double y,
    String text, {
    double height = 40,
    int? color,
    String? stampType,
    Iterable<String> stampTags = const [],
  }) {
    final rect = textStampPlacement(pageIndex, x, y, text, height: height);
    return apply(
      (e) => e.addStamp(
        pageIndex,
        rect,
        text,
        color: color ?? _colorValue,
        opacity: preferences.opacity,
        pageRotation: _page(pageIndex).rotation,
        author: preferences.author,
        stampType: stampType,
        stampTags: stampTags,
      ),
    );
  }

  /// The page-space rect [placeTextStamp] would use. The box is centered on
  /// the tap - off the page edge when that is where the tap was - but never
  /// sized past 90% of the page.
  PdfRect textStampPlacement(
    int pageIndex,
    double x,
    double y,
    String text, {
    double height = 40,
  }) {
    final h = height.clamp(8.0, _visualPageHeight(pageIndex) * 0.9);
    // mirror addStamp's appearance math (6pt padding, text 72% of the
    // height) so the caption fills the box without shrinking
    final fontSize = (h - 12) * 0.72;
    // a stamp is at least as wide as it is tall, but the page cap wins:
    // on a page shorter than it is wide, a tall stamp would otherwise ask
    // for a floor above the ceiling
    final maxW = _visualPageWidth(pageIndex) * 0.9;
    final w = (measureHelvetica(text, fontSize, bold: true) + 24)
        .clamp(math.min(h, maxW), maxW)
        .toDouble();
    return _pageRectForVisualSize(pageIndex, x, y, width: w, height: h);
  }

  // ---------------------------------------------------------------------
  // count tool (check-marks)

  /// The default check-mark side length, in PDF points. A tap with the
  /// count tool drops a mark this big centered on the pointer.
  static const double checkMarkSize = 18.0;

  /// The page-space rect [placeCheckMark] would use for a tap at ([x], [y]).
  ///
  /// [size] is capped at 90% of the page's shorter side - a mark is never
  /// bigger than the paper - but the centre is the tap, so a mark dropped
  /// at the edge hangs off the page instead of jumping inward. The count
  /// tool's hover preview draws this same rect, so preview and commit
  /// cannot drift apart.
  PdfRect checkMarkPlacement(
    int pageIndex,
    double x,
    double y, {
    double size = checkMarkSize,
  }) {
    final box = _page(pageIndex).cropBox;
    final s = size.clamp(4.0, math.min(box.width, box.height) * 0.9);
    return PdfRect(x - s / 2, y - s / 2, x + s / 2, y + s / 2);
  }

  /// Drops a check-mark centered on ([x], [y]) in page space, [size] points
  /// per side (see [checkMarkPlacement] for the sizing). The mark follows
  /// the selected toolbar [color] and [preferences.opacity] and
  /// is a real /Stamp annotation, so it can be moved, resized, and deleted
  /// like any other. This is the count tool's tap-to-place - repeated taps
  /// build the tally exposed by [checkMarkCount], Bluebeam-style.
  bool placeCheckMark(
    int pageIndex,
    double x,
    double y, {
    double size = checkMarkSize,
  }) {
    return apply(
      (e) => e.addCheckMark(
        pageIndex,
        checkMarkPlacement(pageIndex, x, y, size: size),
        color: _colorValue,
        opacity: preferences.opacity,
        pageRotation: _page(pageIndex).rotation,
        author: preferences.author,
      ),
    );
  }

  int? _checkMarkCount;

  /// The live count of check-marks ([PdfAnnotation.isCheckMark]) across the
  /// whole document - the count tool's running tally. Recomputed per
  /// revision (so undo, delete, and remote edits keep it accurate) and
  /// cached. Walking the pages is cheap (counts are small) and only happens
  /// on demand, when the count UI reads it.
  int get checkMarkCount => _checkMarkCount ??= _countCheckMarks();

  int _countCheckMarks() {
    var total = 0;
    for (var i = 0; i < _document.pageCount; i++) {
      for (final annotation in _page(i).annotations) {
        if (annotation.isCheckMark) total++;
      }
    }
    return total;
  }

  /// Bakes every page's annotation appearances into its content and
  /// removes the annotations. Returns whether anything was flattened
  /// (false when no page carried a flattenable annotation).
  bool flattenAllAnnotations() => apply((editor) {
        for (var i = 0; i < _document.pageCount; i++) {
          editor.flattenAnnotations(i);
        }
      });

  /// Bakes every form-field widget and other annotation appearance into the
  /// page content, then removes their interactive dictionaries. The whole
  /// document is flattened in one revision so a single undo restores it.
  ///
  /// Forms are flattened first because [PdfEditor.flattenForm] materializes
  /// missing appearances for untouched empty fields before removing them.
  bool flattenDocument() => apply((editor) {
        editor.flattenForm();
        for (var i = 0; i < _document.pageCount; i++) {
          editor.flattenAnnotations(i);
        }
      });

  /// Whether the selection contains an annotation whose visible appearance
  /// can be baked into page content. Form widgets are excluded: flattening a
  /// lone widget without removing its AcroForm field would leave a dangling
  /// field; use [flattenFormFields] for those.
  bool get canFlattenSelectedAnnotations => _selected.any((slot) {
        final annotation = _annotationAt(slot);
        return annotation != null &&
            annotation.subtype != 'Widget' &&
            annotation.subtype != 'Popup' &&
            !annotation.isHidden &&
            !annotation.isNoView &&
            annotation.normalAppearance != null;
      });

  /// Bakes the selected annotations into their pages in one undoable
  /// revision. Eligible selections may span pages; annotations without a
  /// paintable appearance are left untouched. Returns whether anything was
  /// flattened.
  bool flattenSelectedAnnotations() {
    if (!canFlattenSelectedAnnotations) return false;
    final byPage = <int, List<PdfAnnotation>>{};
    for (final slot in _selected) {
      final annotation = _annotationAt(slot);
      if (annotation == null ||
          annotation.subtype == 'Widget' ||
          annotation.subtype == 'Popup' ||
          annotation.isHidden ||
          annotation.isNoView ||
          annotation.normalAppearance == null) {
        continue;
      }
      (byPage[slot.$1] ??= []).add(annotation);
    }
    if (byPage.isEmpty) return false;
    final oldSelection = List<(int, int)>.of(_selected);
    _selected.clear();
    final changed = apply((editor) {
      for (final entry in byPage.entries) {
        editor.flattenAnnotations(entry.key, annotations: entry.value);
      }
    });
    if (!changed) {
      _selected.addAll(oldSelection);
    }
    return changed;
  }

  // ---------------------------------------------------------------------
  // pages

  /// Moves the page at [from] so it ends up at index [to]. When [from] is
  /// part of a multi-page selection, the whole selection moves with it,
  /// preserving the selected pages' document order. The dragged page lands
  /// at [to] whenever the block fits there; at either document edge the block
  /// is clamped as a unit.
  ///
  /// Structural page edits shift page indices, so the annotation selection
  /// (a page-indexed slot) is cleared first. A moved page selection follows
  /// the pages to their new contiguous positions.
  void movePage(int from, int to) {
    if (from == to) return;
    final moving = selectedPages;
    if (moving.length > 1 && moving.contains(from)) {
      // Dropping anywhere inside the selection is not a move. This also
      // prevents a discontiguous selection from unexpectedly compacting when
      // one of its own tiles is used as the drop target.
      if (moving.contains(to)) return;
      final draggedOffset = moving.indexOf(from);
      final remaining = _document.pageCount - moving.length;
      _moveSelectionTo(
          moving, (to - draggedOffset).clamp(0, remaining), draggedOffset);
      return;
    }
    _selected.clear();
    _selectedPages.clear();
    _pageSelectionAnchor = null;
    apply((e) => e.movePage(from, to));
  }

  /// Moves the page at [from] into insertion slot [slot] (0..pageCount):
  /// the gap before page [slot] in the current order, or past the end. When
  /// [from] is part of a multi-page selection, the whole selection lands in
  /// that gap, in document order. Unlike [movePage]'s destination index, a
  /// slot names the same gap whichever direction the pages travel, which is
  /// what a drop indicator painted between two tiles means. Returns whether
  /// the order changed - a slot touching the moving pages is a no-op.
  bool movePageToSlot(int from, int slot) {
    final moving = pagesMovingWith(from);
    final start = _slotStart(moving, slot);
    if (start == null) return false;
    if (moving.length == 1) {
      _selected.clear();
      _selectedPages.clear();
      _pageSelectionAnchor = null;
      return apply((e) => e.movePage(from, start));
    }
    return _moveSelectionTo(moving, start, moving.indexOf(from));
  }

  /// Whether [movePageToSlot] with these arguments would change the page
  /// order - lets a drag indicator stay hidden over the gaps that would not
  /// move anything.
  bool pageSlotMoves(int from, int slot) =>
      _slotStart(pagesMovingWith(from), slot) != null;

  /// The page order [movePageToSlot] would produce - entry `i` is the current
  /// index of the page that would end up at index `i` - or null when it would
  /// change nothing. Lets a page panel animate each tile from where it was to
  /// where it lands.
  List<int>? pageSlotOrder(int from, int slot) {
    final moving = pagesMovingWith(from);
    final start = _slotStart(moving, slot);
    if (start == null) return null;
    return [
      for (var i = 0; i < _document.pageCount; i++)
        if (!moving.contains(i)) i,
    ]..insertAll(start, moving);
  }

  /// The pages (sorted) a drag of [from] carries: the whole selection when
  /// [from] is part of a multi-page one, else [from] alone.
  List<int> pagesMovingWith(int from) {
    final selection = selectedPages;
    return selection.length > 1 && selection.contains(from)
        ? selection
        : [from];
  }

  /// Where in the remaining (unmoved) pages a block of [moving] pages
  /// dropped into [slot] starts, or null when that leaves the order as is.
  int? _slotStart(List<int> moving, int slot) {
    final count = _document.pageCount;
    if (moving.isEmpty || moving.first < 0 || moving.last >= count) {
      return null;
    }
    final clamped = slot.clamp(0, count);
    final start = clamped - moving.where((p) => p < clamped).length;
    // the order is unchanged exactly when the block is already contiguous
    // and sits at [start]
    final contiguous = moving.last - moving.first == moving.length - 1;
    if (contiguous && moving.first == start) return null;
    return start;
  }

  /// Reorders so the selected [moving] pages (sorted) sit contiguously from
  /// index [start] among the rest, then re-selects them there with the
  /// anchor on the dragged page ([draggedOffset] into [moving]).
  bool _moveSelectionTo(List<int> moving, int start, int draggedOffset) {
    final remaining = [
      for (var i = 0; i < _document.pageCount; i++)
        if (!moving.contains(i)) i,
    ];
    final order = List<int>.of(remaining)..insertAll(start, moving);

    _selected.clear();
    final changed = apply((e) => e.reorderPages(order));
    if (!changed) return false;
    _selectedPages.addAll([
      for (var i = 0; i < moving.length; i++) start + i,
    ]);
    _pageSelectionAnchor = start + draggedOffset;
    notifyListeners();
    return true;
  }

  /// Rearranges the pages at [indices] within the positions they occupy -
  /// reversed, interleaved or separated (see [PdfPageArrangement]) - in one
  /// edit (one undo). Every other page stays put. Returns false, committing
  /// nothing, when no valid index is given or the arrangement would leave
  /// the order unchanged.
  ///
  /// The arranged positions are the same set before and after, so a page
  /// selection over exactly those pages survives - the arrangement can be
  /// re-applied, or followed by another, without re-selecting. Any other
  /// page selection is cleared.
  bool arrangePages(Iterable<int> indices, PdfPageArrangement arrangement) {
    final slots = indices
        .where((i) => i >= 0 && i < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (!arrangement.changes(slots.length)) return false;
    final keepSelection = _selectedPages.length == slots.length &&
        _selectedPages.containsAll(slots);
    final anchor = _pageSelectionAnchor;
    _selected.clear();
    _selectedPages.clear();
    _pageSelectionAnchor = null;
    final changed = apply((e) => e.arrangePages(slots, arrangement));
    if (keepSelection) {
      // the commit drops the page selection on any structural edit; the
      // arranged slots are the same set, so put it back
      _selectedPages.addAll(slots);
      _pageSelectionAnchor = anchor;
      notifyListeners();
    }
    return changed;
  }

  /// [arrangePages] over the strip's selected pages.
  bool arrangeSelectedPages(PdfPageArrangement arrangement) =>
      arrangePages(selectedPages, arrangement);

  /// Removes the page at [index]. Refused (a no-op) on the last page -
  /// a document must keep at least one.
  void removePage(int index) {
    if (_document.pageCount <= 1) return;
    _selected.clear();
    _selectedPages.clear();
    _pageSelectionAnchor = null;
    apply((e) => e.removePage(index));
  }

  /// Inserts a new blank page at [at] (default: appended at the end),
  /// sized [width] × [height] points. When neither dimension is given the
  /// page matches its neighbour's size (the page before [at], else the
  /// last page) so the blank page fits the document instead of jumping to
  /// Letter. Structural page edits shift indices, so the annotation
  /// selection is cleared first.
  void addBlankPage({double? width, double? height, int? at}) {
    _selected.clear();
    _selectedPages.clear();
    _pageSelectionAnchor = null;
    final insertAt = at ?? _document.pageCount;
    if (width == null && height == null && _document.pageCount > 0) {
      final neighbour = (insertAt > 0 ? insertAt - 1 : 0).clamp(
        0,
        _document.pageCount - 1,
      );
      final box = _document.page(neighbour).mediaBox;
      width = box.width;
      height = box.height;
    }
    apply((e) => e.insertBlankPage(width: width, height: height, at: at));
  }

  /// Inserts pages from another open [source] document at [at] (default:
  /// appended at the end). [indices] picks a subset of [source] (default:
  /// all of it, in order). Everything each page references - content,
  /// resources, fonts, images, annotations - is deep-copied across.
  void insertPagesFrom(PdfDocument source, {List<int>? indices, int? at}) {
    _selected.clear();
    _selectedPages.clear();
    _pageSelectionAnchor = null;
    apply((e) => e.appendPagesFrom(source, indices: indices, at: at));
  }

  /// Inserts pages from the PDF in [bytes] (opened with [password] when
  /// encrypted) at [at]. Convenience over [insertPagesFrom] for a file a
  /// host just read off disk.
  void insertPagesFromBytes(
    Uint8List bytes, {
    String password = '',
    List<int>? indices,
    int? at,
  }) {
    insertPagesFrom(
      PdfDocument.open(bytes, password: password),
      indices: indices,
      at: at,
    );
  }

  /// Inserts pages from several open documents in one edit (one undo):
  /// as a block at [at] (default: appended at the end), or woven into the
  /// existing pages with [interleave]. See [PdfPageInsertion.insertPages]
  /// for [bookmarks] and per-source page choices. Returns the final indices
  /// of the inserted pages (empty, with nothing committed, when no source
  /// contributes a page). Structural page edits shift indices, so the
  /// annotation and page selections are cleared first.
  List<int> insertPages(
    List<PdfPageInsertSource> sources, {
    int? at,
    PdfPageInterleave? interleave,
    bool bookmarks = true,
  }) {
    _selected.clear();
    _selectedPages.clear();
    _pageSelectionAnchor = null;
    var positions = const <int>[];
    apply((e) => positions = e.insertPages(sources,
        at: at, interleave: interleave, bookmarks: bookmarks));
    return positions;
  }

  /// Duplicates [indices] (deep-copying each page and everything it
  /// references), inserting the copies as one contiguous block right
  /// after the last of them and preserving their order. Returns false (a
  /// no-op) when nothing valid is given. Structural page edits shift
  /// indices, so the page selection is cleared first.
  bool duplicatePages(Iterable<int> indices) {
    final targets = indices
        .where((i) => i >= 0 && i < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (targets.isEmpty) return false;
    _selected.clear();
    _selectedPages.clear();
    _pageSelectionAnchor = null;
    // appendPagesFrom refuses a page's own document object; reopening the
    // current bytes gives a separate source, so a page can be copied back
    // into the file it came from.
    final source = PdfDocument.open(bytes, password: _password);
    return apply(
      (e) => e.appendPagesFrom(source, indices: targets, at: targets.last + 1),
    );
  }

  /// Exports [indices] (in that order) as a fresh standalone PDF, leaving
  /// this document untouched. See [PdfPageExtraction.extractPages].
  Uint8List exportPages(List<int> indices) => _document.extractPages(indices);

  /// Exports pages [start] through [end] inclusive as a standalone PDF.
  Uint8List exportPageRange(int start, int end) =>
      _document.extractPageRange(start, end);

  /// Exports one standalone PDF per zero-based inclusive range, without an
  /// edit or undo entry. See [PdfSplitter] for the extraction semantics.
  List<Uint8List> exportPageRanges(List<PdfPageRange> ranges) =>
      _document.extractPageRanges(ranges);

  // ---------------------------------------------------------------------
  // page selection (the thumbnail strip's multi-select)

  /// The set of selected page indices - the thumbnail strip's
  /// click/shift-click/⌘-click selection. Distinct from the annotation
  /// selection; it drives bulk page operations (delete, export). Any
  /// structural page edit (move/remove/insert) shifts indices, so it is
  /// cleared by those.
  final Set<int> _selectedPages = {};

  /// The anchor a shift-click extends a range from - the last page
  /// clicked without shift (a plain or ⌘ click).
  int? _pageSelectionAnchor;

  /// The selected page indices, ascending. Empty when nothing is
  /// selected in the strip.
  List<int> get selectedPages => _selectedPages.toList()..sort();

  bool get hasPageSelection => _selectedPages.isNotEmpty;

  /// How many pages are selected in the strip.
  int get selectedPageCount => _selectedPages.length;

  bool isPageSelected(int index) => _selectedPages.contains(index);

  /// Selects exactly [index] (clearing any previous selection) and makes
  /// it the anchor for a subsequent [selectPageRange]. The plain-click
  /// gesture.
  void selectPage(int index) {
    _pageSelectionAnchor = index;
    if (_selectedPages.length == 1 && _selectedPages.contains(index)) return;
    _selectedPages
      ..clear()
      ..add(index);
    notifyListeners();
  }

  /// Toggles [index] in the selection (the ⌘/Ctrl-click gesture) and
  /// re-anchors there so a following shift-click extends from it.
  void togglePageSelection(int index) {
    if (!_selectedPages.remove(index)) _selectedPages.add(index);
    _pageSelectionAnchor = index;
    notifyListeners();
  }

  /// The page a shift-click extends a range from, or null when nothing
  /// has anchored it yet - the strip reads it to preview the range while
  /// Shift is held.
  int? get pageSelectionAnchor => _pageSelectionAnchor;

  /// The pages a shift-click on [index] would select right now: the
  /// contiguous run from the current anchor to [index] (ascending), or
  /// just [index] with no anchor yet. The live preview the strip paints
  /// while Shift is held - mirrors [selectPageRange] without committing.
  List<int> pageRangePreviewTo(int index) {
    final anchor = _pageSelectionAnchor ?? index;
    final lo = math.min(anchor, index);
    final hi = math.max(anchor, index);
    return [for (var i = lo; i <= hi; i++) i];
  }

  /// Selects the contiguous range from the current anchor to [index]
  /// (the shift-click gesture), replacing the selection. With no anchor
  /// yet, behaves like [selectPage]. The anchor stays put, so a further
  /// shift-click re-extends from the same origin.
  void selectPageRange(int index) {
    final anchor = _pageSelectionAnchor ?? index;
    final lo = math.min(anchor, index);
    final hi = math.max(anchor, index);
    _pageSelectionAnchor = anchor;
    _selectedPages
      ..clear()
      ..addAll([for (var i = lo; i <= hi; i++) i]);
    notifyListeners();
  }

  /// Selects every page.
  void selectAllPages() {
    final all = {for (var i = 0; i < _document.pageCount; i++) i};
    if (_selectedPages.length == all.length) return;
    _selectedPages
      ..clear()
      ..addAll(all);
    _pageSelectionAnchor = 0;
    notifyListeners();
  }

  /// Clears the page selection.
  void clearPageSelection() {
    if (_selectedPages.isEmpty) return;
    _selectedPages.clear();
    _pageSelectionAnchor = null;
    notifyListeners();
  }

  /// Removes the selected pages in one edit (one undo). Refused (a no-op,
  /// returns false) when nothing is selected or the selection would empty
  /// the document - at least one page must remain. Clears the selection.
  bool removeSelectedPages() {
    final doomed =
        _selectedPages.where((i) => i >= 0 && i < _document.pageCount).toList();
    if (doomed.isEmpty || doomed.length >= _document.pageCount) return false;
    _selected.clear();
    _selectedPages.clear();
    _pageSelectionAnchor = null;
    return apply((e) => e.removePages(doomed));
  }

  /// Removes [indices] in one edit (one undo). Refused (returns false) when
  /// nothing valid is given or the removal would empty the document - at
  /// least one page must remain. Clears the page selection, like
  /// [removeSelectedPages].
  bool removePages(Iterable<int> indices) {
    final doomed = indices
        .where((i) => i >= 0 && i < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (doomed.isEmpty || doomed.length >= _document.pageCount) return false;
    _selected.clear();
    _selectedPages.clear();
    _pageSelectionAnchor = null;
    return apply((e) => e.removePages(doomed));
  }

  /// Exports the selected pages (ascending) as a fresh standalone PDF,
  /// leaving this document untouched. Null when nothing is selected.
  Uint8List? exportSelectedPages() =>
      _selectedPages.isEmpty ? null : exportPages(selectedPages);

  // ---------------------------------------------------------------------
  // page clipboard (copy / cut / paste, shared across document tabs)

  /// Whether [pastePages] has pages waiting on the shared [pageClipboard].
  bool get hasPageClipboard => pageClipboard.isNotEmpty;

  /// Copies [indices] (de-duplicated, ascending) onto the shared
  /// [pageClipboard] as a self-contained PDF, leaving this document
  /// untouched. Because the clipboard is shared, the copy can then be
  /// pasted into this document or a different open document tab. Returns
  /// false (a no-op) when no valid page is given.
  bool copyPages(Iterable<int> indices) {
    final targets = indices
        .where((i) => i >= 0 && i < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (targets.isEmpty) return false;
    pageClipboard.setPages(exportPages(targets), targets.length);
    return true;
  }

  /// Copies the strip's selected pages onto the shared [pageClipboard].
  /// A no-op (returns false) when nothing is selected.
  bool copySelectedPages() => copyPages(selectedPages);

  /// Copies [indices] onto the shared [pageClipboard] and removes them in
  /// one edit (one undo) - copy + delete. Refused (nothing copied, nothing
  /// removed, returns false) when the pages would empty the document; at
  /// least one page must remain. Clears the page selection, like
  /// [removeSelectedPages].
  bool cutPages(Iterable<int> indices) {
    final targets = indices
        .where((i) => i >= 0 && i < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (targets.isEmpty || targets.length >= _document.pageCount) return false;
    pageClipboard.setPages(exportPages(targets), targets.length);
    _selected.clear();
    _selectedPages.clear();
    _pageSelectionAnchor = null;
    return apply((e) => e.removePages(targets));
  }

  /// Cuts the strip's selected pages onto the shared [pageClipboard].
  /// A no-op (returns false) when nothing is selected or the cut would
  /// empty the document.
  bool cutSelectedPages() => cutPages(selectedPages);

  /// Inserts the shared [pageClipboard]'s pages at [at] (default: appended
  /// at the end) and selects the pasted block. Because the clipboard is
  /// shared across tabs, this pastes pages copied from any document.
  /// Returns false (a no-op) when the clipboard is empty. The paste is one
  /// undoable edit.
  bool pastePages({int? at}) {
    final bytes = pageClipboard.bytes;
    if (bytes == null) return false;
    final count = pageClipboard.pageCount;
    final insertAt = (at ?? _document.pageCount).clamp(0, _document.pageCount);
    insertPagesFromBytes(bytes, at: insertAt);
    // surface what landed: select the pasted run so the strip highlights it
    _selectedPages
      ..clear()
      ..addAll([for (var i = insertAt; i < insertAt + count; i++) i]);
    _pageSelectionAnchor = insertAt;
    notifyListeners();
    return true;
  }

  /// Rotates [indices] clockwise by [degrees] (a multiple of 90; negative
  /// turns counterclockwise) in one edit (one undo). Rotation is a visual
  /// change that does not shift page indices, so the page selection is
  /// preserved. Returns false (a no-op) when nothing is given or the
  /// rotation is a full turn.
  bool rotatePages(Iterable<int> indices, int degrees) {
    final targets = indices
        .where((i) => i >= 0 && i < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (targets.isEmpty || degrees % 360 == 0) return false;
    return apply((e) => e.rotatePages(targets, degrees));
  }

  /// Whether any of [indices] carries something [flattenPages] would bake
  /// in: a visible annotation with an appearance, or a form-field widget
  /// (whose appearance flattening generates when it is missing).
  bool canFlattenPages(Iterable<int> indices) => indices.any((i) {
        if (i < 0 || i >= _document.pageCount) return false;
        return _page(i).annotations.any((annotation) =>
            annotation.subtype != 'Popup' &&
            !annotation.isHidden &&
            !annotation.isNoView &&
            (annotation.subtype == 'Widget' ||
                annotation.normalAppearance != null));
      });

  /// Flattens [indices] in one edit (one undo): every annotation and form
  /// field on those pages is baked into the page content and removed
  /// ([PdfFormAdmin.flattenPages]); other pages keep theirs, and a field
  /// that also shows on another page stays interactive there. Page indices
  /// do not shift, so the page selection is preserved, but the slot-based
  /// annotation selection is cleared because annotations were removed from
  /// under it. Returns false (a no-op) when nothing valid is given or there
  /// was nothing to flatten.
  bool flattenPages(Iterable<int> indices) {
    final targets = indices
        .where((i) => i >= 0 && i < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (targets.isEmpty) return false;
    final oldSelection = List<(int, int)>.of(_selected);
    _selected.clear();
    final changed = apply((e) => e.flattenPages(targets));
    if (!changed) _selected.addAll(oldSelection);
    return changed;
  }

  /// Flattens the pages selected in the strip ([flattenPages]). A no-op
  /// (returns false) when nothing is selected.
  bool flattenSelectedPages() => flattenPages(selectedPages);

  /// Rotates the selected pages clockwise by [degrees] (default: 90; pass
  /// -90 to turn counterclockwise) in one edit. A no-op (returns false)
  /// when nothing is selected in the strip. The page selection is
  /// preserved.
  bool rotateSelectedPages([int degrees = 90]) =>
      rotatePages(selectedPages, degrees);

  /// Resizes [indices] to [width] × [height] points as displayed (see
  /// [PdfPageResizing.resizePages]) in one edit (one undo), fitting each
  /// page's content by [mode]. Annotations follow the content. Resizing
  /// does not shift page indices, so the page selection is preserved, but
  /// the slot-based annotation selection is cleared because its geometry
  /// moved under it. Returns false (a no-op) when nothing valid is given
  /// or every page already has that size.
  bool resizePages(
    Iterable<int> indices,
    double width,
    double height, {
    PdfPageResizeMode mode = PdfPageResizeMode.scaleToFit,
  }) {
    final targets = indices
        .where((i) => i >= 0 && i < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (targets.isEmpty || !(width > 0) || !(height > 0)) return false;
    if (!width.isFinite || !height.isFinite) return false;
    final changed =
        apply((e) => e.resizePages(targets, width, height, mode: mode));
    if (changed && _selected.isNotEmpty) {
      _selected.clear();
      notifyListeners();
    }
    return changed;
  }

  /// Matches a displayed dimension without changing each page's own
  /// aspect ratio. All selected pages change in one undoable revision.
  bool normalizePageDimension(
      Iterable<int> indices, PdfPageDimension dimension, double points) {
    final targets = indices
        .where((i) => i >= 0 && i < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (targets.isEmpty || !points.isFinite || points <= 0) return false;
    final changed =
        apply((e) => e.normalizePageDimension(targets, dimension, points));
    if (changed && _selected.isNotEmpty) {
      _selected.clear();
      notifyListeners();
    }
    return changed;
  }

  /// Returns explicit page-content colors across [pages], or the whole
  /// document when [pages] is null.
  ///
  /// The list is sorted by frequency descending. It scans content-stream
  /// color operators, not raster image pixels, annotations, shadings,
  /// patterns, form XObjects, or implicit default black.
  List<Color> documentContentColors({
    Iterable<int>? pages,
    bool fill = true,
    bool stroke = true,
    bool includePageContent = true,
    bool includeAnnotations = false,
    Iterable<(int, int)>? annotationSlots,
  }) {
    final targets = (pages ?? Iterable<int>.generate(_document.pageCount))
        .where((i) => i >= 0 && i < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    final editor = PdfEditor(_document);
    final slots = includeAnnotations
        ? _colorProcessingSlots(targets, annotationSlots)
        : <(int, int)>[];
    final counts = <int, int>{};
    for (final page in targets) {
      final colors = [
        if (includePageContent)
          ...editor.contentColors(page, fill: fill, stroke: stroke),
        for (final slot in slots.where((s) => s.$1 == page))
          ...editor.annotationColors(page, _annotationAt(slot)!,
              fill: fill, stroke: stroke),
      ];
      for (final color in colors) {
        counts.update(color.rgb, (n) => n + color.uses,
            ifAbsent: () => color.uses);
      }
    }
    final entries = counts.entries.toList()
      ..sort((a, b) {
        final uses = b.value.compareTo(a.value);
        return uses != 0 ? uses : a.key.compareTo(b.key);
      });
    return [for (final entry in entries) Color(0xFF000000 | entry.key)];
  }

  List<(int, int)> _colorProcessingSlots(
          List<int> pages, Iterable<(int, int)>? slots) =>
      [
        for (final slot in (slots ??
                [
                  for (final page in pages)
                    for (var i = 0; i < _page(page).annotations.length; i++)
                      (page, i),
                ])
            .toSet())
          if (pages.contains(slot.$1))
            if (_annotationAt(slot) case final a?
                when isAnnotationEditable(a) &&
                    !a.isLockedContents &&
                    !const ['Widget', 'Popup', 'Link'].contains(a.subtype))
              slot,
      ];

  /// Asynchronously scans page-content colors, yielding between pages.
  ///
  /// This is intended for UI previews over large documents: [yieldAfterPage]
  /// gives the caller a chance to paint progress between pages, [onProgress]
  /// reports completed pages, and [isCancelled] lets newer scans supersede
  /// older ones.
  Future<List<Color>> documentContentColorsAsync({
    Iterable<int>? pages,
    bool fill = true,
    bool stroke = true,
    bool includePageContent = true,
    bool includeAnnotations = false,
    Iterable<(int, int)>? annotationSlots,
    bool Function()? isCancelled,
    void Function(int completed, int total)? onProgress,
    Future<void> Function()? yieldAfterPage,
  }) async {
    final targets = (pages ??
            Iterable<int>.generate(_document.pageCount, (index) => index))
        .where((index) => index >= 0 && index < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (targets.isEmpty || (!fill && !stroke)) return const [];
    final editor = PdfEditor(_document);
    final slots = includeAnnotations
        ? _colorProcessingSlots(targets, annotationSlots)
        : <(int, int)>[];
    final annotations = {for (final slot in slots) slot: _annotationAt(slot)!};
    final uses = <int, List<int>>{};
    for (var i = 0; i < targets.length; i++) {
      if (isCancelled?.call() ?? false) return const [];
      final pageColors = [
        if (includePageContent)
          ...editor.contentColors(targets[i], fill: fill, stroke: stroke),
        for (final entry
            in annotations.entries.where((e) => e.key.$1 == targets[i]))
          ...editor.annotationColors(targets[i], entry.value,
              fill: fill, stroke: stroke),
      ];
      for (final color in pageColors) {
        final counts = uses.putIfAbsent(color.rgb, () => [0, 0]);
        counts[0] += color.fillUses;
        counts[1] += color.strokeUses;
      }
      onProgress?.call(i + 1, targets.length);
      if (i < targets.length - 1 && yieldAfterPage != null) {
        await yieldAfterPage();
      }
    }
    final entries = uses.entries.toList()
      ..sort((a, b) {
        final aUses = a.value[0] + a.value[1];
        final bUses = b.value[0] + b.value[1];
        final byUses = bUses.compareTo(aUses);
        return byUses != 0 ? byUses : a.key.compareTo(b.key);
      });
    return [for (final entry in entries) Color(0xFF000000 | entry.key)];
  }

  /// The colours already used by the document's annotations - each
  /// annotation's /C stroke colour and /IC interior fill - as opaque
  /// Flutter colours, most-frequent first and deduplicated by RGB.
  ///
  /// Cheap and synchronous (a dictionary read per annotation, no content
  /// stream scan), so it is the "In document" quick-pick grid the colour
  /// picker shows while styling annotations. Capped at [limit] entries.
  List<Color> documentAnnotationColors({int limit = 24}) {
    final counts = <int, int>{};
    for (var pageIndex = 0; pageIndex < _document.pageCount; pageIndex++) {
      for (final annotation in _page(pageIndex).annotations) {
        for (final rgb in [annotation.color, annotation.interiorColor]) {
          if (rgb == null) continue;
          counts.update(rgb & 0xFFFFFF, (n) => n + 1, ifAbsent: () => 1);
        }
      }
    }
    final entries = counts.entries.toList()
      ..sort((a, b) {
        final byUses = b.value.compareTo(a.value);
        return byUses != 0 ? byUses : a.key.compareTo(b.key);
      });
    return [
      for (final entry in entries.take(limit)) Color(0xFF000000 | entry.key),
    ];
  }

  /// Replaces matching page-content colors across [pages], or the whole
  /// document when [pages] is null. Returns the number of color-setting
  /// operators rewritten, or the number of paint sides suppressed when
  /// [transparent] is true.
  ///
  /// [find], [findColors], and [replace] are opaque Flutter colors; alpha is
  /// ignored. Pass [findColors] to replace several source colors in one pass.
  /// [replace] may be omitted only when [transparent] is true. [tolerance] is
  /// an 8-bit per-channel tolerance. This is an undoable edit over page
  /// content streams (text/vector colors), optionally including annotation
  /// styles and appearances with [includeAnnotations]. Raster pixels are not
  /// edited. [annotationSlots] limits annotation processing to those slots;
  /// protected annotations are always skipped.
  int replaceDocumentColors({
    Color? find,
    Iterable<Color>? findColors,
    Color? replace,
    Iterable<int>? pages,
    int tolerance = 0,
    bool fill = true,
    bool stroke = true,
    bool transparent = false,
    bool includePageContent = true,
    bool includeAnnotations = false,
    Iterable<(int, int)>? annotationSlots,
  }) {
    final targets = (pages ??
            Iterable<int>.generate(_document.pageCount, (index) => index))
        .where((index) => index >= 0 && index < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (targets.isEmpty || (!fill && !stroke)) return 0;
    final finds = {
      if (find != null) find.toARGB32() & 0xFFFFFF,
      if (findColors != null)
        for (final color in findColors) color.toARGB32() & 0xFFFFFF,
    }.toList()
      ..sort();
    if (finds.isEmpty) return 0;
    if (!transparent && replace == null) {
      throw ArgumentError.notNull('replace');
    }
    final slots = includeAnnotations
        ? _colorProcessingSlots(targets, annotationSlots)
        : <(int, int)>[];
    var count = 0;
    final changed = apply((editor) {
      count = !includePageContent
          ? 0
          : editor.replaceColorsOnPages(
              targets,
              finds: finds,
              replace: replace?.toARGB32() ?? 0,
              tolerance: tolerance,
              fill: fill,
              stroke: stroke,
              transparent: transparent,
            );
      for (final slot in slots) {
        count += editor.replaceAnnotationColors(slot.$1, _annotationAt(slot)!,
            finds: finds,
            replace: replace?.toARGB32() ?? 0,
            tolerance: tolerance,
            fill: fill,
            stroke: stroke,
            transparent: transparent);
      }
    });
    return changed ? count : 0;
  }

  /// Background version of [replaceDocumentColors].
  ///
  /// The replacement work runs against a reopened copy of the current bytes in
  /// a background worker where Flutter supports one, then commits the returned
  /// file as one undoable revision. This keeps large whole-document jobs from
  /// blocking pointer/paint events in the UI isolate on desktop/mobile. If
  /// another edit lands before the worker returns, the stale result is ignored
  /// and zero is returned.
  Future<int> replaceDocumentColorsAsync({
    Color? find,
    Iterable<Color>? findColors,
    Color? replace,
    Iterable<int>? pages,
    int tolerance = 0,
    bool fill = true,
    bool stroke = true,
    bool transparent = false,
    bool includePageContent = true,
    bool includeAnnotations = false,
    Iterable<(int, int)>? annotationSlots,
  }) async {
    final targets = (pages ??
            Iterable<int>.generate(_document.pageCount, (index) => index))
        .where((index) => index >= 0 && index < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (targets.isEmpty || (!fill && !stroke)) return 0;
    final finds = {
      if (find != null) find.toARGB32() & 0xFFFFFF,
      if (findColors != null)
        for (final color in findColors) color.toARGB32() & 0xFFFFFF,
    }.toList()
      ..sort();
    if (finds.isEmpty) return 0;
    if (!transparent && replace == null) {
      throw ArgumentError.notNull('replace');
    }

    final slots = includeAnnotations
        ? _colorProcessingSlots(targets, annotationSlots)
        : <(int, int)>[];
    final beforeRevision = _revisionId;
    final beforePredicate = _canEditAnnotation;
    final beforeCursor = _history.cursor;
    final beforeLength = _history.current.length;
    final result = await compute<Map<String, Object?>, Map<String, Object?>>(
      _replaceDocumentColorsOnWorker,
      {
        'bytes': bytes,
        'password': _password,
        'pages': targets,
        'finds': finds,
        'replace': replace?.toARGB32() ?? 0,
        'tolerance': tolerance,
        'fill': fill,
        'stroke': stroke,
        'transparent': transparent,
        'includePageContent': includePageContent,
        'annotations': [
          for (final slot in slots) [slot.$1, slot.$2]
        ],
      },
      debugLabel: 'PDF color processing',
    );
    final count = result['count'] as int? ?? 0;
    final saved = result['bytes'] as Uint8List?;
    if (count == 0 || saved == null) return 0;
    if (_disposed ||
        _revisionId != beforeRevision ||
        _colorProcessingSlots(targets, slots).length != slots.length ||
        !identical(_canEditAnnotation, beforePredicate) ||
        _history.cursor != beforeCursor ||
        _history.current.length != beforeLength) {
      return 0;
    }

    List<int>? pagesFrom(String key) {
      final value = result[key];
      return value == null ? null : (value as List).cast<int>();
    }

    final impact = PdfEditImpact.reported(
      visualPages: pagesFrom('visualPages'),
      contentPages: pagesFrom('contentPages'),
      annotationPages: pagesFrom('annotationPages'),
      pageStructureChanged: result['pageStructureChanged'] as bool? ?? false,
      destructive: result['destructive'] as bool? ?? false,
    );
    // The worker rebuilt the whole file, and nothing checks that it kept the
    // previous revision as a byte prefix: no signed bytes are known intact.
    _dropSignatureCores();
    _commitSavedRevision(
      saved,
      beforeLength: beforeLength,
      impact: impact,
    );
    return count;
  }

  /// Replaces colors on the thumbnail-strip page selection. Returns zero
  /// when no pages are selected.
  int replaceSelectedPageColors({
    Color? find,
    Iterable<Color>? findColors,
    Color? replace,
    int tolerance = 0,
    bool fill = true,
    bool stroke = true,
    bool transparent = false,
  }) =>
      _selectedPages.isEmpty
          ? 0
          : replaceDocumentColors(
              pages: selectedPages,
              find: find,
              findColors: findColors,
              replace: replace,
              tolerance: tolerance,
              fill: fill,
              stroke: stroke,
              transparent: transparent,
            );

  // ---------------------------------------------------------------------
  // selection

  PdfAnnotationEditPredicate? _canEditAnnotation;

  /// Host veto over which annotations the editing UI may change.
  ///
  /// Consulted (alongside the document's own /F ReadOnly and Locked
  /// flags) by every mutating path: hit-test selection, the marquee,
  /// ⌘A, the sidebar's select, delete, and the eraser. An annotation
  /// the predicate rejects still renders, lists, zooms-to, and flashes -
  /// it just can't be selected for editing or destroyed.
  ///
  /// The typical multi-user host allows only the current user's own
  /// annotations:
  ///
  /// ```dart
  /// editing.canEditAnnotation = (a) => a.author == currentUserName;
  /// ```
  ///
  /// Null (the default) allows everything the flags allow. Changing the
  /// predicate drops newly ineligible annotations from the selection.
  PdfAnnotationEditPredicate? get canEditAnnotation => _canEditAnnotation;

  set canEditAnnotation(PdfAnnotationEditPredicate? value) {
    if (identical(value, _canEditAnnotation)) return;
    _canEditAnnotation = value;
    _selected.removeWhere((slot) {
      final annotation = _annotationAt(slot);
      return annotation == null ||
          !isAnnotationEditable(annotation) ||
          (annotation.behavior.selectable &&
              _annotationSelectionSlots(slot).isEmpty);
    });
    notifyListeners();
  }

  /// Whether the editing UI may change [annotation]: the document's own
  /// /F ReadOnly and Locked flags (§12.5.3) first, then the host's
  /// [canEditAnnotation] predicate. Display is unaffected either way.
  bool isAnnotationEditable(PdfAnnotation annotation) =>
      !annotation.isReadOnly &&
      !annotation.isLocked &&
      (_canEditAnnotation?.call(annotation) ?? true);

  /// The /F Locked flag (§12.5.3 bit 8): the annotation may not be moved,
  /// resized, or deleted. The bit conforming viewers - Acrobat, Bluebeam
  /// Revu - set when a markup is locked.
  static const int _annotationLockedFlag = 1 << 7; // 128

  /// The /F LockedContents flag (§12.5.3 bit 10): the annotation's
  /// contents may not change. [lockAnnotation] sets it alongside Locked so
  /// a locked markup can't be retyped either, matching Acrobat/Bluebeam.
  static const int _annotationLockedContentsFlag = 1 << 9; // 512

  /// Whether the lock state of [annotation] may be toggled - the way in to
  /// *unlock* it, which [isAnnotationEditable] itself forbids (a locked
  /// annotation is by definition not editable, so unlocking can't route
  /// through the normal edit gate). Only selectable markup annotations
  /// qualify; the document's /F ReadOnly flag and the host's
  /// [canEditAnnotation] predicate still veto it, but the Locked flag
  /// deliberately does not, so a lock can always be lifted.
  bool isAnnotationLockManageable(PdfAnnotation annotation) =>
      annotation.behavior.selectable &&
      !annotation.isReadOnly &&
      (_canEditAnnotation?.call(annotation) ?? true);

  /// Selected (page, /Annots slot) pairs in selection order; the last
  /// one is the primary selection (the one handles and text edits act
  /// on when exactly one is selected).
  final List<(int page, int index)> _selected = [];

  /// True while the interactive image-crop tool is armed on the selection.
  /// See [beginImageCrop].
  bool _cropModeArmed = false;

  /// The pending crop rectangle (page space) the crop overlay is dragging,
  /// or null when not cropping. Always a sub-rectangle of the selected image
  /// stamp's /Rect.
  PdfRect? _cropDraft;

  /// Pages cached per revision: [PdfDocument.page] rebuilds the page
  /// (and its lazily parsed annotation list) on every call, and the
  /// selection hit tests run per pointer event.
  final Map<int, PdfPage> _pageCache = {};
  final Map<int, PdfAnnotationGroups> _annotationGroupCache = {};

  PdfAnnotationGroups _annotationGroups(int page) => _annotationGroupCache
      .putIfAbsent(page, () => PdfAnnotationGroups.ofPage(_page(page)));

  /// Expands a markup hit to its whole group, keeping the hit primary.
  /// A protected member protects the group from partial editing.
  List<(int, int)> _annotationSelectionSlots((int, int) slot) {
    final annotation = _annotationAt(slot);
    if (annotation == null ||
        !annotation.behavior.selectable ||
        !isAnnotationEditable(annotation)) {
      return const [];
    }
    final members = _annotationGroups(slot.$1).slotsFor(slot.$2);
    if (members.any(
        (index) => !isAnnotationEditable(_page(slot.$1).annotations[index]))) {
      return const [];
    }
    return [
      for (final index in members)
        if (index != slot.$2) (slot.$1, index),
      slot,
    ];
  }

  void _selectAnnotationGroup((int, int) slot, {bool toggle = false}) {
    final members = _annotationSelectionSlots(slot);
    if (members.isEmpty) return;
    final remove = toggle && _selected.contains(slot);
    final next = [
      if (toggle)
        for (final selected in _selected)
          if (!members.contains(selected)) selected,
      if (!remove) ...members,
    ];
    if (listEquals(next, _selected)) return;
    _selected
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  /// Whether the selection can become one group. Groups are page-local;
  /// selecting an existing group alone is already grouped and changes nothing.
  bool get canGroupSelectedAnnotations {
    if (_selected.length < 2) return false;
    final page = _selected.first.$1;
    if (_selected.any((slot) => slot.$1 != page)) return false;
    final invalid = _selected.any((slot) {
      final annotation = _annotationAt(slot);
      return annotation == null ||
          !pdfCanGroupAnnotation(annotation) ||
          _annotationSelectionSlots(slot).isEmpty;
    });
    if (invalid) return false;
    final existing = _annotationGroups(page).slotsFor(_selected.first.$2);
    return _selected.any((slot) => !existing.contains(slot.$2));
  }

  /// Makes the selected markups one persistent group in one undo step.
  bool groupSelectedAnnotations() {
    if (!canGroupSelectedAnnotations) return false;
    final page = _selected.first.$1;
    return apply((e) => e.groupAnnotations(page, [
          for (final slot in _selected) _annotationAt(slot)!,
        ]));
  }

  /// Whether any selected markup belongs to an editable group.
  bool get canUngroupSelectedAnnotations => _selected.any((slot) =>
      _annotationGroups(slot.$1).slotsFor(slot.$2).length > 1 &&
      _annotationSelectionSlots(slot).isNotEmpty);

  /// Dissolves the selected groups in one undo step, keeping all markups
  /// selected so they can immediately be arranged or edited separately.
  bool ungroupSelectedAnnotations() {
    if (!canUngroupSelectedAnnotations) return false;
    final byPage = <int, List<PdfAnnotation>>{};
    for (final slot in _selected) {
      if (_annotationGroups(slot.$1).slotsFor(slot.$2).length < 2 ||
          _annotationSelectionSlots(slot).isEmpty) {
        continue;
      }
      (byPage[slot.$1] ??= []).add(_annotationAt(slot)!);
    }
    return apply((e) {
      for (final entry in byPage.entries) {
        e.ungroupAnnotations(entry.key, entry.value);
      }
    });
  }

  PdfPage _page(int index) =>
      _pageCache.putIfAbsent(index, () => _document.page(index));

  /// The page at [index], cached for the current revision.
  /// [PdfDocument.page] re-walks the page tree and re-parses /Annots on
  /// every call - UI that reads pages per frame (sidebars, hit tests)
  /// should come through here.
  PdfPage pageAt(int index) => _page(index);

  /// Renders [region] of page [pageIndex] to PNG bytes - the capture
  /// behind the Snapshot tool ([PdfEditTool.snapshot]).
  ///
  /// [region] is page raster space: points with y down, after /Rotate -
  /// i.e. a view position divided by the view scale (`PdfPageGeometry`).
  /// The overlay therefore passes the dragged box straight through.
  /// [pixelRatio] scales the output resolution (2 keeps a snapshot crisp
  /// at 100% zoom). [pageColor] and [annotations] should match how the
  /// page is displayed, so the snapshot looks like what's on screen.
  /// [clip], a polygon in the same raster space, cuts the capture to that
  /// traced shape: everything outside it comes out transparent.
  /// Returns null for a degenerate (sub-pixel) region.
  Future<Uint8List?> captureSnapshot(
    int pageIndex,
    Rect region, {
    double pixelRatio = 2,
    Color pageColor = const Color(0xFFFFFFFF),
    bool annotations = true,
    List<ui.Offset>? clip,
  }) async {
    if (region.width < 1 || region.height < 1) return null;
    var picture = await PdfPageRenderer.renderPicture(
      pageAt(pageIndex),
      pageColor: pageColor,
      annotations: annotations,
      devicePixelRatio: pixelRatio,
    );
    if (clip != null && clip.length >= 3) {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..clipPath(ui.Path()..addPolygon(clip, true))
        ..drawPicture(picture);
      picture.dispose();
      picture = recorder.endRecording();
    }
    try {
      final image = await PdfPageRenderer.rasterizeRegion(
        picture,
        region,
        pixelRatio,
      );
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  PdfAnnotation? _annotationAt((int, int) selected) {
    final (page, index) = selected;
    if (page < 0 || page >= _document.pageCount) return null;
    final annotations = _page(page).annotations;
    return index < annotations.length ? annotations[index] : null;
  }

  /// The annotation in slot [index] of [pageIndex]'s /Annots at the
  /// current revision, or null for invalid slots.
  PdfAnnotation? annotationAt(int pageIndex, int index) =>
      _annotationAt((pageIndex, index));

  /// The selected annotation, resolved against the current revision.
  /// With several selected, the primary (most recently selected) one.
  PdfAnnotation? get selectedAnnotation =>
      _selected.isEmpty ? null : _annotationAt(_selected.last);

  /// The page the (primary) selected annotation lives on.
  int? get selectedPage =>
      selectedAnnotation == null ? null : _selected.last.$1;

  /// (pageIndex, /Annots slot) of the primary selected annotation, for
  /// comparing against a list position (the annotation sidebar's
  /// selected tile).
  (int page, int index)? get selectedAnnotationSlot =>
      selectedAnnotation == null ? null : _selected.last;

  /// Every selected (pageIndex, /Annots slot), in selection order.
  /// Whether ([x], [y]) in [pageIndex]'s page space lands on the current
  /// annotation selection - its body, or the ring of chrome around it
  /// (resize handles, the rotate knob), whose width the caller passes as
  /// [margin] in page points.
  ///
  /// The viewer asks this about points *outside* the page. A selection that
  /// hangs off the paper has to stay grabbable out there, but the rest of
  /// the canvas beside a page belongs to scrolling - a thumb landing in the
  /// margin of a phone-sized page still has to scroll it. This is the line
  /// between the two.
  ///
  /// The rects match the chrome the overlay draws: a text markup's first
  /// quad, a callout's text box, otherwise /Rect.
  bool selectionGrabAt(int pageIndex, double x, double y, {double margin = 0}) {
    final group = primarySelectedGroupQuad;
    if (selectedPage == pageIndex && selectedIsSingleGroup && group != null) {
      final angle = primarySelectedGroupRotation;
      final c = math.cos(angle), s = math.sin(angle);
      final local = boundsOfPoints([
        for (final (px, py) in group) (c * px + s * py, -s * px + c * py),
      ])!;
      final lx = c * x + s * y, ly = -s * x + c * y;
      return lx >= local.left - margin &&
          lx <= local.right + margin &&
          ly >= local.bottom - margin &&
          ly <= local.top + margin;
    }
    for (final slot in _selected) {
      if (slot.$1 != pageIndex) continue;
      final annotation = _annotationAt(slot);
      if (annotation == null) continue;
      final quads = annotation.behavior.markupQuads;
      final rect = quads != null && quads.isNotEmpty
          ? quads.first
          : (annotation.calloutBox ?? annotation.rect);
      if (x >= rect.left - margin &&
          x <= rect.right + margin &&
          y >= rect.bottom - margin &&
          y <= rect.top + margin) {
        return true;
      }
    }
    return false;
  }

  List<(int page, int index)> get selectedAnnotationSlots =>
      List.unmodifiable(_selected);

  /// Whether the complete selection is one persistent annotation group.
  bool get selectedIsSingleGroup {
    if (_selected.length < 2) return false;
    final page = _selected.first.$1;
    final members = _annotationGroups(page).slotsFor(_selected.first.$2);
    return members.length == _selected.length &&
        _selected.every((s) => s.$1 == page && members.contains(s.$2));
  }

  /// The complete artwork bounds of a selected group, including leaders.
  PdfRect? get selectedGroupBounds {
    if (!selectedIsSingleGroup) return null;
    return primarySelectedGroupBounds;
  }

  /// The primary group's bounds, including in a mixed selection.
  PdfRect? get primarySelectedGroupBounds => _selected.isEmpty
      ? null
      : annotationGroupBounds(_selected.last.$1, _selected.last.$2);

  /// The primary group's oriented selection frame, including in a mixed
  /// selection. Its edge lengths remain constant when the group rotates.
  List<(double, double)>? get primarySelectedGroupQuad => _selected.isEmpty
      ? null
      : annotationGroupSelectionQuad(_selected.last.$1, _selected.last.$2);

  List<(double, double)>? annotationGroupSelectionQuad(int page, int index) =>
      _annotationGroups(page).selectionQuadFor(index);

  double get primarySelectedGroupRotation => _selected.isEmpty
      ? 0
      : _annotationGroups(_selected.last.$1).rotationFor(_selected.last.$2);

  List<int> annotationGroupSlots(int page, int index) =>
      _annotationGroups(page).slotsFor(index);

  /// Artwork bounds of a group, or null for an ungrouped annotation.
  PdfRect? annotationGroupBounds(int page, int index) {
    final members = annotationGroupSlots(page, index);
    if (members.length < 2) return null;
    return members.map((i) => _page(page).annotations[i].rect).reduce((a, b) =>
        PdfRect(math.min(a.left, b.left), math.min(a.bottom, b.bottom),
            math.max(a.right, b.right), math.max(a.top, b.top)));
  }

  bool get _canTransformSelectedGroup =>
      selectedIsSingleGroup &&
      _selected.every((s) {
        final a = _annotationAt(s)!;
        return isAnnotationEditable(a) &&
            a.rect.width > 0 &&
            a.rect.height > 0 &&
            a.rect.width.isFinite &&
            a.rect.height.isFinite &&
            a.appearanceQuad != null;
      });

  bool get hasAnnotationSelection => selectedAnnotation != null;

  /// Whether the annotation in slot [index] of [pageIndex]'s /Annots is
  /// part of the selection.
  bool isAnnotationSelected(int pageIndex, int index) =>
      _selected.contains((pageIndex, index));

  /// A single annotation or one complete group has resize handles.
  /// Form-field widgets resize too while the form tool is armed (the
  /// editor regenerates their appearance at the new size).
  bool get canResizeSelected =>
      _canTransformSelectedGroup ||
      _selected.length == 1 &&
          (selectedAnnotation?.behavior.resizable == true ||
              (tool == PdfEditTool.form &&
                  selectedAnnotation?.subtype == 'Widget'));

  /// Rotation rides the appearance stream's /Matrix, so it needs one.
  bool get canRotateSelected =>
      _canTransformSelectedGroup ||
      _selected.isNotEmpty &&
          _selected.every((slot) {
            final a = _annotationAt(slot);
            return a != null &&
                isAnnotationEditable(a) &&
                (a.behavior.rotatable ||
                    (_annotationGroups(slot.$1).slotsFor(slot.$2).length > 1 &&
                        a.rect.width > 0 &&
                        a.rect.height > 0 &&
                        a.rect.width.isFinite &&
                        a.rect.height.isFinite &&
                        a.appearanceQuad != null));
          });

  bool get canEditSelectedText =>
      _selected.length == 1 &&
      selectedAnnotation?.behavior.textEditable == true &&
      selectedAnnotation?.isLockedContents != true;

  /// Whether the selection is a single upright image stamp or pasted vector
  /// snapshot that the crop tool can operate on. Rotated stamps are excluded:
  /// cropping shrinks the box to an axis-aligned sub-rectangle, which cannot
  /// describe a rotated frame.
  bool get canCropSelected {
    final annotation = selectedAnnotation;
    if (_selected.length != 1 ||
        annotation == null ||
        !(annotation.isImageStamp ||
            PdfEditor(_document).isVectorSnapshotStamp(annotation)) ||
        annotation.normalAppearance == null) {
      return false;
    }
    final quad = annotation.appearanceQuad;
    if (quad == null || quad.length < 2) return true;
    final (x0, y0) = quad[0];
    final (x1, y1) = quad[1];
    // Upright when the picture's bottom edge is horizontal.
    return (y1 - y0).abs() <= 1e-3 * math.max(1.0, (x1 - x0).abs());
  }

  /// Whether [annotation]'s subtype is hidden by the display-only filter
  /// ([PdfEditingPreferences.hiddenAnnotationSubtypes]). Such an annotation
  /// isn't drawn, so the on-page hit tests below don't reach it either.
  bool _hiddenFromDisplay(PdfAnnotation annotation) =>
      preferences.hiddenAnnotationSubtypes.contains(annotation.subtype);

  /// Whether [annotation] is comment-thread content - a reply or a review
  /// state (§12.5.6.2). The renderer never paints those (they live in the
  /// thread, the way Acrobat shows them), and Acrobat stacks a reply on its
  /// parent's /Rect, so an on-page hit test that reached one would pick an
  /// invisible reply over the note the user actually tapped.
  static bool _isThreadContent(PdfAnnotation annotation) =>
      annotation.isReply || annotation.isStateAnnotation;

  static bool _rectContainsPadded(
      PdfRect rect, double x, double y, double pad) {
    final minX = rect.left < rect.right ? rect.left : rect.right;
    final maxX = rect.left < rect.right ? rect.right : rect.left;
    final minY = rect.bottom < rect.top ? rect.bottom : rect.top;
    final maxY = rect.bottom < rect.top ? rect.top : rect.bottom;
    return x >= minX - pad &&
        x <= maxX + pad &&
        y >= minY - pad &&
        y <= maxY + pad;
  }

  /// Conservative O(1) expansion beyond `/Rect` for subtypes whose stroke,
  /// line-ending, cloud scallop, or callout geometry can legally hit slightly
  /// outside `/Rect`.
  static double _hitRectPad(PdfAnnotation annotation) {
    switch (annotation.subtype) {
      case 'Highlight' || 'Underline' || 'StrikeOut' || 'Squiggly':
        return 2.0;
      case 'PolyLine':
        final width = annotation.borderWidth ?? 1;
        return _strokeHitTolerance + width / 2 + math.max(10.0, width * 5);
      case 'Polygon':
        final width = annotation.borderWidth ?? 1;
        final reach = _strokeHitTolerance + width / 2;
        return annotation.hasCloudyBorder
            ? reach +
                math.max(width * 4.0, 12.0 * annotation.cloudBorderScale) * 1.15
            : reach;
      case 'FreeText' when annotation.isCallout:
        final width =
            annotation.calloutLeaderStyle?.width ?? annotation.borderWidth ?? 1;
        final reach = _strokeHitTolerance + width / 2;
        var pad = reach + math.max(10.0, width * 5);
        if (annotation.calloutRegion case final region?
            when region.shape == PdfCalloutRegionShape.cloud) {
          pad = math.max(
            pad,
            reach + math.max(width * 4.0, 12.0 * region.cloudScale) * 1.15,
          );
        }
        return pad;
      default:
        return 0.0;
    }
  }

  /// The topmost selectable annotation under ([x], [y]) on [pageIndex],
  /// with its /Annots slot - the select tool's hit test (later entries
  /// draw on top, so they win). Subtypes hidden by
  /// [PdfEditingPreferences.hiddenAnnotationSubtypes] are skipped.
  (int index, PdfAnnotation)? selectableAnnotationAt(
    int pageIndex,
    double x,
    double y,
  ) {
    final annotations = _page(pageIndex).annotations;
    for (var i = annotations.length - 1; i >= 0; i--) {
      final annotation = annotations[i];
      // O(1) /Rect pre-reject before resolving behavior/quads/stroke geometry.
      final rect = annotation.rect;
      if (!_rectContainsPadded(rect, x, y, 0.0)) {
        final pad = _hitRectPad(annotation);
        if (pad == 0.0 || !_rectContainsPadded(rect, x, y, pad)) {
          continue;
        }
      }
      // replies and review-state records share their root's /Rect but are
      // never painted: a click on a note must select the note, not the
      // invisible reply stacked over it
      if (annotation.isHidden ||
          annotation.isReply ||
          annotation.isStateAnnotation ||
          _hiddenFromDisplay(annotation) ||
          _isThreadContent(annotation) ||
          !annotation.behavior.selectable ||
          !isAnnotationEditable(annotation)) {
        continue;
      }
      // For text-markups (Highlight / Underline / StrikeOut /
      // Squiggly) the click must land on a /QuadPoints quad - a
      // markup's bounding /Rect spans every line of the marked text
      // (including the gap at line breaks) and so swallows clicks
      // meant for an annotation behind it. The quads are what the user
      // sees as their color swatches; hit-test those, never /Rect.
      final quads = annotation.behavior.markupQuads;
      if (quads != null && quads.isNotEmpty) {
        for (final q in quads) {
          if (q.contains(x, y)) return (i, annotation);
        }
        continue;
      }
      // Line work (polylines, unfilled polygons, callout leaders) is hit on
      // its stroke, not its /Rect - the bounding box of a diagonal or
      // open shape is mostly empty page that belongs to whatever is behind.
      if (_strokeHit(annotation, x, y) case final hit?) {
        if (hit) return (i, annotation);
        continue;
      }
      if (rect.contains(x, y)) return (i, annotation);
    }
    for (final slot in _selected.reversed) {
      if (slot.$1 != pageIndex) continue;
      final bounds = annotationGroupBounds(slot.$1, slot.$2);
      if (bounds?.contains(x, y) == true) {
        return (slot.$2, _annotationAt(slot)!);
      }
    }
    return null;
  }

  /// The topmost *locked* lock-manageable annotation under ([x], [y]) on
  /// [pageIndex], with its /Annots slot - the right-click "Unlock" hit
  /// test. Unlike [selectableAnnotationAt] it deliberately reaches locked
  /// annotations (which can't be selected), so a mouse user can lift the
  /// lock the same way the sidebar row's button does. Skips hidden ones.
  (int index, PdfAnnotation)? lockedAnnotationAt(
    int pageIndex,
    double x,
    double y,
  ) {
    final annotations = _page(pageIndex).annotations;
    for (var i = annotations.length - 1; i >= 0; i--) {
      final annotation = annotations[i];
      if (annotation.isHidden ||
          _hiddenFromDisplay(annotation) ||
          _isThreadContent(annotation) ||
          !annotation.isLocked ||
          !isAnnotationLockManageable(annotation)) {
        continue;
      }
      if (annotation.rect.contains(x, y)) return (i, annotation);
    }
    return null;
  }

  /// The topmost form-field widget under ([x], [y]) on [pageIndex] with
  /// its /Annots slot - the form tool's selection hit test (later
  /// entries draw on top, so they win). Skips hidden widgets and ones
  /// the host or /F Locked flag protects ([isAnnotationEditable]); a
  /// read-only field (one whose *value* can't change) is still
  /// selectable for move/resize/rename. A signed signature widget is also
  /// selectable even when protected, so its dedicated remove action remains
  /// reachable (matching the annotation sidebar). Null when nothing is hit.
  (int index, PdfAnnotation)? selectableWidgetAt(
    int pageIndex,
    double x,
    double y,
  ) {
    final annotations = _page(pageIndex).annotations;
    for (var i = annotations.length - 1; i >= 0; i--) {
      final annotation = annotations[i];
      if (annotation.subtype != 'Widget' ||
          annotation.isHidden ||
          _hiddenFromDisplay(annotation) ||
          (!isAnnotationEditable(annotation) &&
              !_isSignedSignatureWidget(annotation))) {
        continue;
      }
      if (annotation.rect.contains(x, y)) return (i, annotation);
    }
    return null;
  }

  bool _isSignedSignatureWidget(PdfAnnotation annotation) =>
      annotation is PdfWidgetAnnotation &&
      annotation.fieldType == 'Sig' &&
      annotation.fieldName != null &&
      signatureByFieldName.containsKey(annotation.fieldName);

  /// Selects the topmost form-field widget under ([x], [y]) on
  /// [pageIndex] for manipulation (move/resize/toolbar controls) - the form tool's
  /// tap. Clears the selection when nothing is hit. With [toggle]
  /// (shift/⌘-click) the hit is added to or removed from the selection
  /// and a miss leaves the selection alone. The form tool stays armed.
  /// Returns whether a widget was hit.
  bool selectFormWidgetAt(
    int pageIndex,
    double x,
    double y, {
    bool toggle = false,
  }) {
    final hit = selectableWidgetAt(pageIndex, x, y);
    if (hit == null) {
      if (!toggle) clearAnnotationSelection();
      return false;
    }
    final slot = (pageIndex, hit.$1);
    if (toggle) {
      if (!_selected.remove(slot)) _selected.add(slot);
    } else {
      _selected
        ..clear()
        ..add(slot);
    }
    notifyListeners();
    return true;
  }

  /// The topmost Ink annotation whose strokes pass within [tolerance]
  /// page units of ([x], [y]) on [pageIndex], with its /Annots slot -
  /// the eraser's hit test. Precise: the point must be near the inked
  /// centerline (padded by half the pen width), not merely inside the
  /// bounding rect, so crossing strokes don't erase together. An Ink
  /// annotation without a usable /InkList falls back to its rect.
  (int index, PdfAnnotation)? inkAnnotationAt(
    int pageIndex,
    double x,
    double y, {
    double tolerance = 4,
  }) {
    final annotations = _page(pageIndex).annotations;
    for (var i = annotations.length - 1; i >= 0; i--) {
      final annotation = annotations[i];
      if (annotation.subtype != 'Ink' ||
          annotation.isHidden ||
          _hiddenFromDisplay(annotation) ||
          !isAnnotationEditable(annotation)) {
        continue;
      }
      final rect = annotation.rect;
      final reach = tolerance + (annotation.borderWidth ?? 1) / 2;
      if (x < rect.left - reach ||
          x > rect.right + reach ||
          y < rect.bottom - reach ||
          y > rect.top + reach) {
        continue;
      }
      final strokes = annotation.inkList;
      if (strokes == null) return (i, annotation); // rect is all we have
      for (final stroke in strokes) {
        if (stroke.length == 1) {
          final (px, py) = stroke.single;
          if (_distanceSquared(x, y, px, py) <= reach * reach) {
            return (i, annotation);
          }
          continue;
        }
        for (var p = 0; p + 1 < stroke.length; p++) {
          if (_segmentDistanceSquared(x, y, stroke[p], stroke[p + 1]) <=
              reach * reach) {
            return (i, annotation);
          }
        }
      }
    }
    return null;
  }

  /// How far (page units) past a drawn stroke's edge a select-tool press
  /// still lands on it.
  static const double _strokeHitTolerance = 4;

  /// The select tool's precise hit test for annotations drawn as lines:
  /// whether ([x], [y]) lands on a /PolyLine's segments, an unfilled
  /// /Polygon's outline (inside it too when filled), or a callout's text
  /// box, leaders, or marked region. Null when [annotation] isn't
  /// one of those shapes (or lacks usable geometry), so the caller falls
  /// back to /Rect. Measurements keep the /Rect hit: their caption is
  /// drawn off the line and has to stay clickable.
  bool? _strokeHit(PdfAnnotation annotation, double x, double y) {
    final width = annotation.borderWidth ?? 1;
    final reach = _strokeHitTolerance + width / 2;
    switch (annotation.subtype) {
      case 'PolyLine' || 'Polygon':
        if (annotation.measure != null ||
            annotation.takeoff?.valueText != null) {
          return null;
        }
        final points = annotation.vertices;
        if (points == null || points.isEmpty) return null;
        final closed = annotation.subtype == 'Polygon';
        if (closed &&
            annotation.interiorColor != null &&
            _polygonContains(points, x, y)) {
          return true;
        }
        // cloud scallops stand out past the polygon edge
        final outline = closed && annotation.hasCloudyBorder
            ? reach +
                math.max(width * 4.0, 12.0 * annotation.cloudBorderScale) * 1.15
            : reach;
        if (_nearPolyline(points, x, y, outline, closed: closed)) return true;
        return !closed &&
            _hasLineEnding(annotation) &&
            _nearEndpoints(points, x, y, reach + math.max(10.0, width * 5));
      case 'FreeText' when annotation.isCallout:
        final leaders = annotation.calloutLeaders;
        if (leaders == null) return null;
        if ((annotation.calloutBox ?? annotation.rect).contains(x, y)) {
          return true;
        }
        final style = annotation.calloutLeaderStyle;
        final leaderReach = _strokeHitTolerance + (style?.width ?? width) / 2;
        final tip = _hasLineEnding(annotation)
            ? leaderReach + math.max(10.0, (style?.width ?? width) * 5)
            : leaderReach;
        for (final leader in leaders) {
          if (_nearPolyline(leader, x, y, leaderReach)) return true;
          final (tx, ty) = leader.first;
          if (_distanceSquared(x, y, tx, ty) <= tip * tip) return true;
        }
        if (annotation.calloutRegion case final region?) {
          final outline = region.shape == PdfCalloutRegionShape.cloud
              ? leaderReach +
                  math.max((style?.width ?? width) * 4.0,
                          12.0 * region.cloudScale) *
                      1.15
              : leaderReach;
          // the marked area is grabbed whole, the way the cloud is dragged
          if (_polygonContains(region.vertices, x, y) ||
              _nearPolyline(region.vertices, x, y, outline, closed: true)) {
            return true;
          }
        }
        return false;
    }
    return null;
  }

  /// Whether [annotation]'s /LE names any ending other than /None - its
  /// arrowheads (or squares, circles, ...) are hit as part of the stroke.
  static bool _hasLineEnding(PdfAnnotation annotation) {
    final cos = annotation.document.cos;
    final le = cos.resolve(annotation.dict['LE']);
    bool drawn(CosObject? o) => o is CosName && o.value != 'None';
    if (le is CosArray) return le.items.any((o) => drawn(cos.resolve(o)));
    return drawn(le);
  }

  /// Whether ([x], [y]) is within [reach] of the path through [points]
  /// (closing back to the first point when [closed]).
  static bool _nearPolyline(
    List<(double, double)> points,
    double x,
    double y,
    double reach, {
    bool closed = false,
  }) {
    final r2 = reach * reach;
    if (points.length == 1) {
      final (px, py) = points.single;
      return _distanceSquared(x, y, px, py) <= r2;
    }
    final segments = closed ? points.length : points.length - 1;
    for (var p = 0; p < segments; p++) {
      final a = points[p], b = points[(p + 1) % points.length];
      if (_segmentDistanceSquared(x, y, a, b) <= r2) return true;
    }
    return false;
  }

  static bool _nearEndpoints(
    List<(double, double)> points,
    double x,
    double y,
    double reach,
  ) =>
      [points.first, points.last]
          .any((p) => _distanceSquared(x, y, p.$1, p.$2) <= reach * reach);

  /// Even-odd point-in-polygon test.
  static bool _polygonContains(
      List<(double, double)> points, double x, double y) {
    var inside = false;
    for (var i = 0, j = points.length - 1; i < points.length; j = i++) {
      final (xi, yi) = points[i];
      final (xj, yj) = points[j];
      if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) {
        inside = !inside;
      }
    }
    return inside;
  }

  static double _distanceSquared(double x, double y, double px, double py) {
    final dx = x - px, dy = y - py;
    return dx * dx + dy * dy;
  }

  /// Squared distance from ([x], [y]) to the segment [a]–[b].
  static double _segmentDistanceSquared(
    double x,
    double y,
    (double, double) a,
    (double, double) b,
  ) {
    final (ax, ay) = a;
    final (bx, by) = b;
    final dx = bx - ax, dy = by - ay;
    final lengthSquared = dx * dx + dy * dy;
    if (lengthSquared == 0) return _distanceSquared(x, y, ax, ay);
    final t = (((x - ax) * dx + (y - ay) * dy) / lengthSquared).clamp(0.0, 1.0);
    return _distanceSquared(x, y, ax + t * dx, ay + t * dy);
  }

  /// Selects the topmost selectable annotation under ([x], [y]) on
  /// [pageIndex]; clears the selection when nothing is hit. With
  /// [toggle] (shift/⌘-click) the hit is added to or removed from the
  /// selection instead, and a miss leaves the selection alone. Returns
  /// whether an annotation was hit. A grouped hit selects or toggles its whole
  /// group, keeping the hit as the primary annotation.
  bool selectAnnotationAt(
    int pageIndex,
    double x,
    double y, {
    bool toggle = false,
  }) {
    final hit = selectableAnnotationAt(pageIndex, x, y);
    if (hit == null) {
      if (!toggle) clearAnnotationSelection();
      return false;
    }
    final slot = (pageIndex, hit.$1);
    if (_annotationSelectionSlots(slot).isEmpty) {
      if (!toggle) clearAnnotationSelection();
      return false;
    }
    _selectAnnotationGroup(slot, toggle: toggle);
    return true;
  }

  /// Selects every selectable annotation on [pageIndex] whose rect
  /// intersects [rect] (page space) - the select tool's rubber band.
  /// With [add] the hits join the existing selection instead of
  /// replacing it. Hitting one group member includes its whole group. Returns
  /// how many annotations were hit, including the expanded group members.
  int selectAnnotationsIn(int pageIndex, PdfRect rect, {bool add = false}) {
    final annotations = _page(pageIndex).annotations;
    final hits = <(int, int)>[];
    for (var i = 0; i < annotations.length; i++) {
      final annotation = annotations[i];
      if (annotation.isHidden ||
          _hiddenFromDisplay(annotation) ||
          _isThreadContent(annotation) ||
          !annotation.behavior.selectable ||
          !isAnnotationEditable(annotation)) {
        continue;
      }
      final r = annotation.rect;
      if (r.left <= rect.right &&
          r.right >= rect.left &&
          r.bottom <= rect.top &&
          r.top >= rect.bottom) {
        hits.add((pageIndex, i));
      }
    }
    final expanded = <(int, int)>{
      for (final hit in hits) ..._annotationSelectionSlots(hit),
    };
    final next = [
      if (add) ..._selected,
      for (final hit in expanded)
        if (!add || !_selected.contains(hit)) hit,
    ];
    if (!listEquals(next, _selected)) {
      _selected
        ..clear()
        ..addAll(next);
      notifyListeners();
    }
    return expanded.length;
  }

  /// Selects every selectable annotation on [pageIndex] (⌘A). Returns
  /// how many are selected afterwards.
  int selectAllAnnotationsOn(int pageIndex) {
    final box = _page(pageIndex).cropBox;
    return selectAnnotationsIn(
      pageIndex,
      PdfRect(box.left - 1e6, box.bottom - 1e6, box.right + 1e6, box.top + 1e6),
    );
  }

  /// Selects the annotation in slot [index] of [pageIndex]'s /Annots
  /// (the position in [PdfPage.annotations]), arming the select tool so
  /// the viewer shows the selection. Group members are selected together.
  /// Used by the annotation sidebar.
  /// Returns false for invalid slots, unselectable subtypes, and
  /// annotations the host or /F flags lock ([isAnnotationEditable]).
  bool selectAnnotation(int pageIndex, int index) {
    final slot = (pageIndex, index);
    if (_annotationSelectionSlots(slot).isEmpty) return false;
    tool = PdfEditTool.select;
    _selectAnnotationGroup(slot);
    return true;
  }

  /// Adds or removes the annotation in slot [index] of [pageIndex]'s
  /// /Annots from the selection - the annotation sidebar's ⌘/Ctrl-click.
  /// Arms the select tool and keeps any other selected annotations. An
  /// already-selected slot is deselected; a slot that can't be selected
  /// (invalid, unselectable subtype, or locked) is ignored when it isn't
  /// already in the selection. Returns whether the annotation is selected
  /// afterwards.
  bool toggleAnnotationSelection(int pageIndex, int index) {
    final slot = (pageIndex, index);
    if (_annotationSelectionSlots(slot).isEmpty) return false;
    tool = PdfEditTool.select;
    _selectAnnotationGroup(slot, toggle: true);
    return _selected.contains(slot);
  }

  /// Replaces the annotation selection with [slots] (in the given order,
  /// dropping duplicates and any that are invalid, unselectable, or
  /// locked) and arms the select tool - the annotation sidebar's
  /// shift-click range select. Returns how many are selected afterwards.
  int selectAnnotationSlots(Iterable<(int page, int index)> slots) {
    final next = <(int, int)>[];
    for (final slot in slots) {
      for (final member in _annotationSelectionSlots(slot)) {
        if (!next.contains(member)) next.add(member);
      }
    }
    tool = PdfEditTool.select;
    if (!listEquals(next, _selected)) {
      _selected
        ..clear()
        ..addAll(next);
      notifyListeners();
    }
    return next.length;
  }

  /// Removes the annotation in slot [index] of [pageIndex]'s /Annots
  /// without going through the selection, and its replies and review states
  /// with it.
  void deleteAnnotation(int pageIndex, int index) {
    final annotation = _annotationAt((pageIndex, index));
    if (annotation == null || !isAnnotationEditable(annotation)) return;
    final removed = _withReplies(pageIndex, [annotation]);
    // every /Annots entry that goes shifts the slots after it down by one
    final dicts = Set<CosDictionary>.identity();
    for (final a in removed) {
      dicts.add(a.dict);
      final popup = _document.cos.resolve(a.dict['Popup']);
      if (popup is CosDictionary) dicts.add(popup);
    }
    final annotations = _page(pageIndex).annotations;
    final gone = [
      for (var i = 0; i < annotations.length; i++)
        if (dicts.contains(annotations[i].dict)) i,
    ];
    final kept = [
      for (final (page, slot) in _selected)
        if (page != pageIndex)
          (page, slot)
        else if (!gone.contains(slot))
          (page, slot - gone.where((g) => g < slot).length),
    ];
    _selected
      ..clear()
      ..addAll(kept);
    apply((e) => e.removeAnnotations(pageIndex, removed));
  }

  /// [annotations] and the thread hanging off each: replies and review states
  /// say nothing once what they answer is gone, and left behind they would
  /// surface as notes of their own. A reply that may not be deleted stays.
  List<PdfAnnotation> _withReplies(
          int pageIndex, List<PdfAnnotation> annotations) =>
      [
        ...annotations,
        for (final (reply, _)
            in PdfCommentThread.repliesTo(_document, pageIndex, annotations))
          if (_goesWithItsComment(reply)) reply,
      ];

  bool _goesWithItsComment(PdfAnnotation reply) =>
      reply.isStateAnnotation || isAnnotationEditable(reply);

  /// Removes several annotations - (pageIndex, /Annots slot) pairs - in
  /// one revision, with their replies and review states, so a single undo
  /// restores them all. Invalid slots are
  /// skipped. Used by the annotation sidebar's multi-select delete.
  void deleteAnnotations(Iterable<(int page, int index)> slots) {
    // resolve every slot before the first removal shifts the others
    final targets = <(int, PdfAnnotation)>[
      for (final slot in slots)
        if (_annotationAt(slot) case final annotation?
            when isAnnotationEditable(annotation))
          (slot.$1, annotation),
    ];
    if (targets.isEmpty) return;
    // surviving annotations may land in different slots
    _selected.clear();
    apply(
      (e) {
        final byPage = <int, List<PdfAnnotation>>{};
        for (final (page, annotation) in targets) {
          (byPage[page] ??= []).add(annotation);
        }
        for (final entry in byPage.entries) {
          e.removeAnnotations(entry.key, _withReplies(entry.key, entry.value));
        }
      },
    );
  }

  // ---------------------------------------------------------------------
  // locking (§12.5.3 /F Locked + LockedContents)

  /// Sets or clears the lock on the annotation in slot [index] of
  /// [pageIndex]'s /Annots.
  ///
  /// Locking sets the /F Locked (bit 8) and LockedContents (bit 10) flags
  /// (§12.5.3) together - the same pair Acrobat and Bluebeam Revu write
  /// when a markup is locked - so conforming viewers refuse to move,
  /// resize, delete, or retype it. Unlocking clears just those two bits,
  /// leaving Print/Hidden/NoView and any other flag untouched.
  ///
  /// This is the *unlock* entry point: it bypasses [isAnnotationEditable]
  /// (a locked annotation is never editable, so it could otherwise never
  /// be reached) but still honours [isAnnotationLockManageable]. Locking
  /// drops the annotation from the selection, since it's no longer
  /// editable. Returns whether the flag word changed.
  bool setAnnotationLocked(int pageIndex, int index, bool locked) {
    final annotation = _annotationAt((pageIndex, index));
    if (annotation == null || !isAnnotationLockManageable(annotation)) {
      return false;
    }
    const lockBits = _annotationLockedFlag | _annotationLockedContentsFlag;
    final next =
        locked ? annotation.flags | lockBits : annotation.flags & ~lockBits;
    if (next == annotation.flags) return false;
    // A locked annotation is no longer selectable; drop it so stale
    // resize/rotate handles don't linger over it (resizable is a
    // capability, not a permission, so the overlay wouldn't hide them).
    if (locked) {
      final members = _annotationGroups(pageIndex).slotsFor(index);
      _selected.removeWhere(
          (slot) => slot.$1 == pageIndex && members.contains(slot.$2));
    }
    return apply((e) => e.setAnnotationFlags(pageIndex, annotation, next));
  }

  /// Flips the lock on the annotation in slot [index] of [pageIndex]'s
  /// /Annots - the annotation sidebar's per-row lock button, and the
  /// reliable way to unlock (a locked annotation can't be selected).
  /// Returns the lock state it was set to, or the unchanged state when
  /// the annotation isn't lock-manageable.
  bool toggleAnnotationLock(int pageIndex, int index) {
    final annotation = _annotationAt((pageIndex, index));
    if (annotation == null) return false;
    final target = !annotation.isLocked;
    return setAnnotationLocked(pageIndex, index, target)
        ? target
        : annotation.isLocked;
  }

  /// Whether [lockSelectedAnnotations] would lock anything: something is
  /// selected and every selected slot is an unlocked, lock-manageable
  /// markup annotation.
  bool get canLockSelected =>
      _selected.isNotEmpty &&
      _selected.every((slot) {
        final annotation = _annotationAt(slot);
        return annotation != null &&
            !annotation.isLocked &&
            isAnnotationLockManageable(annotation);
      });

  /// Locks every selected annotation (see [setAnnotationLocked]) as one
  /// revision, then clears the selection since a locked annotation is no
  /// longer editable - the context menu's Lock action. Already-locked or
  /// non-lock-manageable members are skipped; a no-op when none qualify.
  void lockSelectedAnnotations() {
    final targets = <(int, PdfAnnotation)>[
      for (final slot in _selected)
        if (_annotationAt(slot) case final annotation?
            when !annotation.isLocked && isAnnotationLockManageable(annotation))
          (slot.$1, annotation),
    ];
    if (targets.isEmpty) return;
    _selected.clear();
    const lockBits = _annotationLockedFlag | _annotationLockedContentsFlag;
    apply((e) {
      for (final (page, annotation) in targets) {
        e.setAnnotationFlags(page, annotation, annotation.flags | lockBits);
      }
    });
  }

  // ---------------------------------------------------------------------
  // comment threads (§12.5.6.x)

  /// Replies to [target] on [pageIndex] with [contents], stamping the
  /// controller's [preferences.author]. The reply is appearance-less thread
  /// content
  /// (it does not repaint the page); one revision, emitted on
  /// [annotationChanges] so it syncs. Returns whether it was added (a
  /// blank [contents] adds nothing).
  bool replyToAnnotation(int pageIndex, PdfAnnotation target, String contents) {
    if (contents.trim().isEmpty) return false;
    // a thread edit changes no page graphics: const [] skips re-raster
    // while still diffing for the change feed (see apply's pages contract)
    return apply(
      (e) => e.replyToAnnotation(pageIndex, target, contents,
          author: preferences.author),
    );
  }

  /// Records review [state] on [target]'s thread (a state reply). One
  /// revision, emitted on [annotationChanges]. Returns whether it changed.
  bool setReviewState(
    int pageIndex,
    PdfAnnotation target,
    PdfReviewState state,
  ) =>
      apply(
        (e) => e.setReviewState(pageIndex, target, state,
            author: preferences.author),
      );

  /// Records review [state] on the thread of every annotation in [slots], as
  /// one revision. An annotation written inline in its page is skipped: a
  /// state reply has no way to point at it. Returns whether it changed.
  bool setReviewStates(
    Iterable<(int page, int index)> slots,
    PdfReviewState state,
  ) {
    final targets = [
      for (final (page, index) in slots)
        if (annotationAt(page, index) case final annotation?
            when _document.cos.referenceTo(annotation.dict) != null)
          (page, annotation),
    ];
    if (targets.isEmpty) return false;
    return apply((e) {
      for (final (page, annotation) in targets) {
        e.setReviewState(page, annotation, state, author: preferences.author);
      }
    });
  }

  /// Marks [target]'s thread resolved (review state `Completed`).
  bool resolveThread(int pageIndex, PdfAnnotation target) => apply(
        (e) => e.resolveThread(pageIndex, target, author: preferences.author),
      );

  /// Reopens [target]'s thread (review state `None`).
  bool reopenThread(int pageIndex, PdfAnnotation target) => apply(
        (e) => e.reopenThread(pageIndex, target, author: preferences.author),
      );

  /// The reply threads on [pageIndex] (read-only model), assembled from
  /// the current revision's annotations. Mirrors
  /// [PdfCommentThread.forPage] against the controller's live document.
  List<PdfCommentThread> commentThreads(int pageIndex) =>
      PdfCommentThread.forPage(_document, pageIndex);

  /// Erases along [path] (page space) with the circle eraser: every
  /// ink annotation on [pageIndex] is sliced where the swept circle of
  /// [preferences.eraserRadius] crosses its strokes - strokes split, the rest
  /// survives - in one revision, so a single undo restores the whole
  /// swipe. Ink annotations without a usable /InkList can't be sliced
  /// and are deleted whole when the path reaches their rect. Returns
  /// whether anything changed.
  bool sliceErase(int pageIndex, List<(double, double)> path) {
    if (path.isEmpty) return false;
    final radius = preferences.eraserRadius;
    // resolve every target up front: removals shift /Annots slots, but
    // the editor works by dictionary identity
    final targets = [
      for (final annotation in _page(pageIndex).annotations)
        if (annotation.subtype == 'Ink' &&
            !annotation.isHidden &&
            isAnnotationEditable(annotation))
          annotation,
    ];
    if (targets.isEmpty) return false;
    return apply(
      (editor) {
        var changed = false;
        for (final annotation in targets) {
          if (annotation.inkList == null) {
            // no centerline to slice - the rect is all we have
            if (_pathTouchesRect(path, annotation.rect, radius)) {
              editor.removeAnnotation(pageIndex, annotation);
              changed = true;
            }
          } else if (editor.sliceInk(pageIndex, annotation, path, radius)) {
            changed = true;
          }
        }
        // slots may shift under the survivors
        if (changed) _selected.clear();
      },
    );
  }

  static bool _pathTouchesRect(
    List<(double, double)> path,
    PdfRect rect,
    double radius,
  ) {
    for (final (x, y) in path) {
      if (x >= rect.left - radius &&
          x <= rect.right + radius &&
          y >= rect.bottom - radius &&
          y <= rect.top + radius) {
        return true;
      }
    }
    return false;
  }

  /// Whether [bringSelectedToFront] would change anything: some selected
  /// annotation has another one above it in its page's /Annots order.
  bool get canBringSelectedToFront => _reorderChangesSlots(toFront: true);

  /// Whether [sendSelectedToBack] would change anything.
  bool get canSendSelectedToBack => _reorderChangesSlots(toFront: false);

  /// Moves the selected annotations to the top of their pages' z-order
  /// (the end of /Annots - later entries paint on top), preserving their
  /// relative order. One revision, one undo; the selection follows the
  /// annotations to their new slots.
  void bringSelectedToFront() => _reorderSelected(toFront: true);

  /// Moves the selected annotations behind everything else on their
  /// pages (the start of /Annots).
  void sendSelectedToBack() => _reorderSelected(toFront: false);

  /// Simulates the /Annots reorder slot-by-slot: unmoved entries keep
  /// their relative order, the moved block lands at the top or bottom -
  /// exactly what the editor does to the array, expressed on slots.
  Map<(int, int), (int, int)> _reorderRemap({required bool toFront}) {
    final remap = <(int, int), (int, int)>{};
    final byPage = <int, Set<int>>{};
    for (final (page, slot) in _selected) {
      byPage.putIfAbsent(page, () => {}).add(slot);
    }
    for (final MapEntry(key: page, value: moving) in byPage.entries) {
      final count = _page(page).annotations.length;
      final rest = [
        for (var i = 0; i < count; i++)
          if (!moving.contains(i)) i,
      ];
      final block = [
        for (var i = 0; i < count; i++)
          if (moving.contains(i)) i,
      ];
      final order = toFront ? [...rest, ...block] : [...block, ...rest];
      for (var newSlot = 0; newSlot < order.length; newSlot++) {
        remap[(page, order[newSlot])] = (page, newSlot);
      }
    }
    return remap;
  }

  bool _reorderChangesSlots({required bool toFront}) {
    if (_selected.isEmpty) return false;
    return _reorderRemap(
      toFront: toFront,
    ).entries.any((entry) => entry.key != entry.value);
  }

  void _reorderSelected({required bool toFront}) {
    if (!_reorderChangesSlots(toFront: toFront)) return;
    final remap = _reorderRemap(toFront: toFront);
    // resolve everything before the edit, grouped per page
    final byPage = <int, List<PdfAnnotation>>{};
    for (final slot in _selected) {
      final annotation = _annotationAt(slot);
      if (annotation != null) {
        byPage.putIfAbsent(slot.$1, () => []).add(annotation);
      }
    }
    if (byPage.isEmpty) return;
    // remap before apply: its post-save validation reads these slots
    for (var i = 0; i < _selected.length; i++) {
      _selected[i] = remap[_selected[i]] ?? _selected[i];
    }
    apply(
      (e) {
        for (final MapEntry(key: page, value: annotations) in byPage.entries) {
          toFront
              ? e.bringAnnotationsToFront(page, annotations)
              : e.sendAnnotationsToBack(page, annotations);
        }
      },
    );
  }

  void clearAnnotationSelection() {
    if (_selected.isEmpty) return;
    _selected.clear();
    notifyListeners();
  }

  // ---------------------------------------------------------------------
  // clipboard

  /// The persisted reusable-annotation library shared through
  /// [preferences].
  List<PdfSavedAnnotation> get savedAnnotations => preferences.savedAnnotations;

  /// The library item currently riding the pointer, ready to drop onto a
  /// page. It resolves by id on every read so renames/group moves update in
  /// place and deleting the item cancels placement automatically.
  PdfSavedAnnotation? get activeSavedAnnotation {
    final id = _activeSavedAnnotationId;
    if (id == null) return null;
    for (final entry in savedAnnotations) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  /// Distinct, alphabetized group names currently used by library items.
  List<String> get savedAnnotationGroups {
    final groups = <String>{
      for (final entry in savedAnnotations)
        if (entry.group != null) entry.group!,
    }.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return List.unmodifiable(groups);
  }

  /// Whether the single selected annotation can be captured into the
  /// reusable library. Links, widgets, and popups are intentionally excluded
  /// because their targets belong to the source document.
  bool get canSaveSelectedAnnotation {
    if (_selected.length != 1) return false;
    final annotation = selectedAnnotation;
    return annotation != null &&
        !const {'Link', 'Widget', 'Popup'}.contains(annotation.subtype);
  }

  /// Captures the selected annotation into the device-side library.
  /// Returns null when the selection is unsupported.
  PdfSavedAnnotation? saveSelectedAnnotation(String name) {
    if (!canSaveSelectedAnnotation) return null;
    final slot = _selected.single;
    final annotation = _annotationAt(slot);
    if (annotation == null) return null;
    final snapshot = PdfAnnotationSnapshot.capture(
      _document,
      annotation,
      sourcePageRotation: _page(slot.$1).rotation,
    );
    if (snapshot == null) return null;
    final entry = PdfSavedAnnotation.create(
      name: _nextSavedName(
        name,
        annotation.subtype,
        savedAnnotations.map((entry) => entry.name),
      ),
      snapshot: snapshot,
    );
    preferences.savedAnnotations = [...savedAnnotations, entry];
    return entry;
  }

  /// Renames a library item. Returns false for stale entries or blank names.
  bool renameSavedAnnotation(PdfSavedAnnotation annotation, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    final index =
        savedAnnotations.indexWhere((entry) => entry.id == annotation.id);
    if (index == -1) return false;
    preferences.savedAnnotations = [
      for (var i = 0; i < savedAnnotations.length; i++)
        i == index
            ? savedAnnotations[index].copyWith(name: trimmed)
            : savedAnnotations[i],
    ];
    return true;
  }

  /// Moves a library item into [group], or to Ungrouped when null/blank.
  /// Returns false for a stale item.
  bool groupSavedAnnotation(PdfSavedAnnotation annotation, String? group) {
    final index =
        savedAnnotations.indexWhere((entry) => entry.id == annotation.id);
    if (index == -1) return false;
    final normalized = group?.trim();
    final nextGroup =
        normalized == null || normalized.isEmpty ? null : normalized;
    if (savedAnnotations[index].group == nextGroup) return true;
    preferences.savedAnnotations = [
      for (var i = 0; i < savedAnnotations.length; i++)
        i == index
            ? savedAnnotations[index].copyWith(group: (nextGroup,))
            : savedAnnotations[i],
    ];
    return true;
  }

  /// Renames a group across all of its entries. Renaming to an existing
  /// group merges them; a blank name is rejected.
  bool renameSavedAnnotationGroup(String group, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    if (!savedAnnotations.any((entry) => entry.group == group)) return false;
    final next = [
      for (final entry in savedAnnotations)
        if (entry.group == group) ...[
          entry.copyWith(group: (trimmed,)),
        ] else ...[
          entry,
        ],
    ];
    preferences.savedAnnotations = next;
    return true;
  }

  /// Removes a group without deleting its annotations; its entries become
  /// ungrouped.
  bool removeSavedAnnotationGroup(String group) {
    if (!savedAnnotations.any((entry) => entry.group == group)) return false;
    preferences.savedAnnotations = [
      for (final entry in savedAnnotations)
        entry.group == group ? entry.copyWith(group: (null,)) : entry,
    ];
    return true;
  }

  /// Deletes a library item without touching annotations already placed in a
  /// document.
  void removeSavedAnnotation(PdfSavedAnnotation annotation) {
    if (_activeSavedAnnotationId == annotation.id) {
      _enterMode(const PdfReaderMode());
    }
    preferences.savedAnnotations = [
      for (final entry in savedAnnotations)
        if (entry.id != annotation.id) entry,
    ];
  }

  /// Arms a reusable annotation as a placement tool. The snapshot also fills
  /// the ordinary annotation clipboard, so keyboard/menu Paste remains an
  /// alternative and works across document tabs.
  bool beginSavedAnnotationPlacement(PdfSavedAnnotation annotation) {
    final current = savedAnnotations
        .where((entry) => entry.id == annotation.id)
        .firstOrNull;
    if (current == null) return false;
    // A library placement is its own mutually-exclusive interaction mode:
    // entering it commits pending ink and clears markup, hand mode,
    // selections, and any previously active library item.
    clearAnnotationSelection();
    clearElementSelection();
    _enterMode(PdfSavedAnnotationMode(current.id));
    _clipboard.holdAnnotations(
      [current.snapshot],
      owner: current,
      sourcePage: -1,
    );
    notifyListeners();
    return true;
  }

  /// Cancels the pointer-following library placement mode.
  void cancelSavedAnnotationPlacement() {
    if (_activeSavedAnnotationId == null) return;
    returnToNavigationMode();
  }

  /// Drops the active library item centered on ([x], [y]) and keeps it armed
  /// for repeat placement until Escape or another tool is chosen.
  bool placeActiveSavedAnnotation(int pageIndex, double x, double y) {
    final annotation = activeSavedAnnotation;
    if (annotation == null) {
      cancelSavedAnnotationPlacement();
      return false;
    }
    // Refill defensively: another tab may have replaced the shared clipboard
    // since this item was armed.
    _clipboard.holdAnnotations(
      [annotation.snapshot],
      owner: annotation,
      sourcePage: -1,
    );
    return pasteAnnotations(pageIndex, at: (x, y), selectPasted: false);
  }

  /// Loads [annotation] into the ordinary annotation clipboard. The existing
  /// Paste command can then place it repeatedly in this or another document.
  bool activateSavedAnnotation(PdfSavedAnnotation annotation) {
    if (!savedAnnotations.any((entry) => entry.id == annotation.id)) {
      return false;
    }
    _clipboard.holdAnnotations(
      [annotation.snapshot],
      owner: annotation,
      sourcePage: -1,
    );
    notifyListeners();
    return true;
  }

  /// Places one saved item and leaves it on the clipboard for repeat Paste.
  /// Every call materializes a new snapshot and therefore gets a fresh /NM.
  bool placeSavedAnnotation(
    PdfSavedAnnotation annotation,
    int pageIndex, {
    (double, double)? at,
  }) {
    if (!activateSavedAnnotation(annotation)) return false;
    return pasteAnnotations(pageIndex, at: at);
  }

  /// Whether [pasteAnnotations] has anything to paste - including a copy
  /// made in another document tab, since [annotationClipboard] is shared.
  bool get hasAnnotationClipboard => annotationClipboard.isNotEmpty;

  /// Copies the selected annotations to the in-app [annotationClipboard]
  /// as detached snapshots - they survive edits, undo, and closing the
  /// document they came from, and because the clipboard is shared they
  /// paste into any open tab. Popups, links, and form widgets never copy
  /// (they can't be selected either). Returns how many were copied; the
  /// document is untouched.
  int copySelectedAnnotations() => _holdSelected(cut: false);

  int _holdSelected({required bool cut}) {
    final snapshots = <PdfAnnotationSnapshot>[];
    final sourceSlots = <(int, int)>[];
    for (final slot in _selected) {
      final annotation = _annotationAt(slot);
      if (annotation == null) continue;
      final snapshot = PdfAnnotationSnapshot.capture(_document, annotation,
          sourcePageRotation: _page(slot.$1).rotation);
      if (snapshot != null) {
        snapshots.add(snapshot);
        sourceSlots.add(slot);
      }
    }
    if (snapshots.isEmpty) return 0;
    // the most recent copy wins ⌘V (see [copyVectorSnapshot])
    _clipboard.holdAnnotations(snapshots,
        owner: this,
        sourcePage: _selected.last.$1,
        groups: _snapshotGroups(sourceSlots),
        discussions: cut ? _discussionsOf(sourceSlots) : const []);
    notifyListeners();
    return snapshots.length;
  }

  /// What a delete of [slots] takes with them, per page.
  List<PdfDiscussionSnapshot> _discussionsOf(List<(int, int)> slots) => [
        for (final page in {for (final slot in slots) slot.$1})
          PdfDiscussionSnapshot.capture(
            _document,
            page,
            [
              for (final slot in slots)
                if (_annotationAt(slot) case final annotation?
                    when slot.$1 == page && isAnnotationEditable(annotation))
                  annotation
                else
                  null, // not on this page, or it stays, and its replies too
            ],
            where: _goesWithItsComment,
          ),
      ].where((discussion) => !discussion.isEmpty).toList();

  /// The discussions to paste: those cut with the clipboard's annotations,
  /// unless the document that last held them still does, or this one does.
  List<PdfDiscussionSnapshot> _discussionsToPaste() {
    final discussions = annotationClipboard.discussions;
    final holder = annotationClipboard.discussionHolder;
    final held = discussions.any((discussion) =>
        discussion.isIn(_document) ||
        (holder is PdfEditingController && discussion.isIn(holder._document)));
    return held ? const [] : discussions;
  }

  List<List<int>> _snapshotGroups(List<(int, int)> sourceSlots) {
    final groups = <(int, int), List<int>>{};
    for (var i = 0; i < sourceSlots.length; i++) {
      final (page, slot) = sourceSlots[i];
      final members = _annotationGroups(page).slotsFor(slot);
      if (members.length < 2) continue;
      (groups[(page, members.first)] ??= []).add(i);
    }
    return [
      for (final group in groups.values)
        if (group.length > 1) group
    ];
  }

  void _restorePastedGroups(PdfEditor editor, int page, List<List<int>> groups,
      Map<int, int> pastedSlots,
      {List<double>? rotations}) {
    final annotations = editor.document.page(page).annotations;
    for (var i = 0; i < groups.length; i++) {
      final group = groups[i];
      final members = [
        for (final index in group)
          if (pastedSlots[index] case final slot?) annotations[slot],
      ];
      if (members.length > 1) {
        if (rotations != null) {
          for (final member in members) {
            member.dict[kPdfAnnotationGroupRotationKey] = CosReal(rotations[i]);
          }
        }
        editor.groupAnnotations(page, members, preserveRotation: true);
      }
    }
  }

  /// Copy + delete in one gesture (⌘X). The deletion is a single undo
  /// step; the clipboard itself is not part of document history, so
  /// undoing a cut leaves the clipboard filled. Replies and review states
  /// go too, and come back with the first paste.
  int cutSelectedAnnotations() {
    final copied = _holdSelected(cut: true);
    if (copied > 0) deleteSelected();
    return copied;
  }

  /// Pastes the clipboard onto [pageIndex] and selects the pasted
  /// annotations (one revision - one undo removes them all). The clipboard
  /// is shared across tabs, so what pastes may have been copied from
  /// another document.
  ///
  /// With [at] the group centers on that page point (the context menu
  /// pastes where the right-click landed). Without it the group keeps
  /// its position, shifted 12pt down-right per repeat paste - and per
  /// the first paste too when it would sit exactly on the source (the
  /// page it was copied from, in the document it was copied from). A
  /// paste at a point lands there even when the group then hangs off the
  /// page; the cascade, which has no point the user aimed at, stays
  /// tethered to the page ([_tetherShift]). Returns whether anything was
  /// pasted.
  bool pasteAnnotations(
    int pageIndex, {
    (double, double)? at,
    bool selectPasted = true,
  }) {
    final clipboard = annotationClipboard.snapshots;
    if (clipboard.isEmpty) return false;
    if (pageIndex < 0 || pageIndex >= _document.pageCount) return false;
    var left = double.infinity, bottom = double.infinity;
    var right = double.negativeInfinity, top = double.negativeInfinity;
    for (final snapshot in clipboard) {
      final r = snapshot.rect;
      if (r.left < left) left = r.left;
      if (r.bottom < bottom) bottom = r.bottom;
      if (r.right > right) right = r.right;
      if (r.top > top) top = r.top;
    }
    double dx, dy;
    if (at != null) {
      dx = at.$1 - (left + right) / 2;
      dy = at.$2 - (bottom + top) / 2;
    } else {
      final steps = annotationClipboard.pasteCount +
          (annotationClipboard.isSource(this, pageIndex) ? 1 : 0);
      final cascade = 12.0 * steps;
      dx = cascade;
      dy = -cascade;
    }
    if (at == null) {
      // Only the cascade needs a rail. A paste *at* a point keeps that
      // point - edge or not - but a repeat paste has no point the user
      // aimed at, so without this it would walk the copies clean off the
      // paper and out of sight.
      final box = _page(pageIndex).cropBox;
      dx += _tetherShift(left + dx, right + dx, box.left, box.right);
      dy += _tetherShift(bottom + dy, top + dy, box.bottom, box.top);
    }
    final count = clipboard.length;
    final discussions = _discussionsToPaste();
    final firstPasted = _page(pageIndex).annotations.length;
    final pasted = apply(
      (e) {
        final templateValues = _resolvedStampTemplateValues();
        final firstSlot = e.document.page(pageIndex).annotations.length;
        for (final snapshot in clipboard) {
          if (_pasteRestampedTemplate(
              e, pageIndex, snapshot, dx, dy, templateValues)) {
            continue;
          }
          e.pasteAnnotation(pageIndex, snapshot, dx: dx, dy: dy);
        }
        _restorePastedGroups(e, pageIndex, annotationClipboard.groups, {
          for (var i = 0; i < count; i++) i: firstSlot + i,
        });
        if (discussions.isEmpty) return;
        final roots = e.document
            .page(pageIndex)
            .annotations
            .skip(firstSlot)
            .take(count)
            .toList();
        for (final discussion in discussions) {
          e.pasteDiscussion(pageIndex, discussion, roots, dx: dx, dy: dy);
        }
      },
    );
    if (!pasted) return false;
    annotationClipboard.markPasted();
    if (discussions.isNotEmpty) annotationClipboard.discussionsPastedInto(this);
    if (selectPasted) {
      // pasted entries appended to /Annots, ahead of any replies - select
      // them, like any editor
      tool = PdfEditTool.select;
      _selected
        ..clear()
        ..addAll([
          for (var i = 0; i < count; i++) (pageIndex, firstPasted + i),
        ]);
      notifyListeners();
    }
    return true;
  }

  /// Pastes [snapshot] as a freshly placed stamp when it is a template stamp
  /// with `{{field}}` placeholders, so a pasted `{{date}}` stamp reads today's
  /// date (and the current user) instead of the day the original was placed -
  /// pasting a stamp is placing it again. The copy keeps the original's
  /// position, size, colour, opacity, type and tags.
  ///
  /// Returns false, leaving the verbatim [PdfAnnotationClipboard.pasteAnnotation]
  /// to the caller, for anything else: non-stamps, stamps without a recorded
  /// template or without placeholders (a re-render would change nothing), and
  /// stamps the user rotated, whose turned appearance a re-render would lose.
  bool _pasteRestampedTemplate(
    PdfEditor e,
    int pageIndex,
    PdfAnnotationSnapshot snapshot,
    double dx,
    double dy,
    Map<String, String> templateValues,
  ) {
    if (snapshot.subtype != 'Stamp') return false;
    // the copy as it would land here: re-oriented for the destination page's
    // /Rotate, which also turns its /Rect to match
    final source = snapshot.annotationForPreview(_document, pageIndex);
    final template = source.stampTemplate;
    if (template == null || !template.isValid) return false;
    final hasFields = template.components.any((c) =>
        c.type == PdfStampTemplateComponentType.text && c.text.contains('{{'));
    if (!hasFields) return false;
    final pageRotation = _page(pageIndex).rotation;
    if (!_appearanceTurnedBy(source, pageRotation - snapshot.sourceRotation)) {
      return false;
    }
    final r = source.rect;
    e.addTemplateStamp(
      pageIndex,
      PdfRect(r.left + dx, r.bottom + dy, r.right + dx, r.top + dy),
      template,
      contents: _stampTemplateCaption(template) ?? source.contents,
      color: source.color ?? 0xC03030,
      opacity: _number(source.document.cos.resolve(source.dict['CA'])) ?? 1,
      pageRotation: pageRotation,
      author: preferences.author,
      stampType: source.stampType,
      stampTags: source.stampTags,
      templateValues: templateValues,
    );
    return true;
  }

  /// Whether [annotation]'s appearance is turned by exactly [degrees]
  /// (counterclockwise, modulo 360) - the rotation a paste folds in for a
  /// differently rotated page. Anything more is a rotation the user gave it.
  static bool _appearanceTurnedBy(PdfAnnotation annotation, int degrees) {
    final form = annotation.normalAppearance;
    if (form == null) return false;
    final cos = annotation.document.cos;
    final matrix = cos.resolve(form.dictionary['Matrix']);
    var turned = 0.0;
    if (matrix is CosArray && matrix.items.length == 6) {
      final a = _number(cos.resolve(matrix.items[0]));
      final b = _number(cos.resolve(matrix.items[1]));
      if (a == null || b == null) return false;
      turned = math.atan2(b, a) * 180 / math.pi;
    }
    final off = ((turned - degrees) % 360 + 360) % 360;
    return off < 0.5 || off > 359.5;
  }

  static double? _number(CosObject? value) => switch (value) {
        CosInteger(:final value) => value.toDouble(),
        CosReal(:final value) => value,
        _ => null,
      };

  /// Copies the current annotation selection to every page in [pageIndices],
  /// preserving each annotation's page coordinates.
  ///
  /// Source pages are skipped for their own annotations, so applying a
  /// selection to the whole document does not duplicate it on the page where
  /// it already lives. Returns the number of annotations created. The edit is
  /// a single undoable revision.
  int applySelectedAnnotationsToPages(Iterable<int> pageIndices) {
    final snapshots = <({int page, PdfAnnotationSnapshot snapshot})>[];
    final sourceSlots = <(int, int)>[];
    for (final slot in _selected) {
      final annotation = _annotationAt(slot);
      if (annotation == null) continue;
      final snapshot = PdfAnnotationSnapshot.capture(_document, annotation,
          sourcePageRotation: _page(slot.$1).rotation);
      if (snapshot != null) {
        snapshots.add((page: slot.$1, snapshot: snapshot));
        sourceSlots.add(slot);
      }
    }
    if (snapshots.isEmpty) return 0;

    final targets = pageIndices
        .where((index) => index >= 0 && index < _document.pageCount)
        .toSet()
        .toList()
      ..sort();
    if (targets.isEmpty) return 0;

    final touched = <int>{};
    var count = 0;
    for (final page in targets) {
      var pageCount = 0;
      for (final item in snapshots) {
        if (item.page == page) continue;
        pageCount++;
      }
      if (pageCount == 0) continue;
      touched.add(page);
      count += pageCount;
    }
    if (count == 0) return 0;
    final groups = _snapshotGroups(sourceSlots);

    final changed = apply(
      (e) {
        for (final page in targets) {
          var nextSlot = e.document.page(page).annotations.length;
          final pastedSlots = <int, int>{};
          for (var i = 0; i < snapshots.length; i++) {
            final item = snapshots[i];
            if (item.page == page) continue;
            e.pasteAnnotation(page, item.snapshot);
            pastedSlots[i] = nextSlot++;
          }
          _restorePastedGroups(e, page, groups, pastedSlots);
        }
      },
    );
    return changed ? count : 0;
  }

  // ---------------------------------------------------------------------
  // snapshot clipboard (the Snapshot tool's vector paste)

  int _snapshotPasteCount = 0;

  /// The object number of the captured form materialized by the last paste
  /// of the active snapshot into the current document - reused so repeat
  /// pastes share one XObject instead of re-embedding the page content.
  /// Reset whenever a different snapshot becomes active.
  int? _snapshotCapturedRef;

  /// Which snapshot [_snapshotCapturedRef] / [_snapshotPasteCount] belong to.
  /// The shared [snapshotClipboard] can change under this controller (a
  /// recapture here, or a capture in another tab), so paste keys its
  /// per-document bookkeeping to the snapshot identity and resets when it
  /// differs.
  PdfVectorSnapshot? _snapshotPasteAnchor;

  /// Whether [pasteSnapshot] has a captured region to paste.
  bool get hasSnapshotClipboard => snapshotClipboard.isNotEmpty;

  Uint8List? _importedSnapshotBytes;
  PdfVectorSnapshot? _importedSnapshot;

  /// Imports the first page of [pdfBytes] as a vector snapshot and pastes it.
  /// The page's crop box and rotation determine the natural paste size.
  /// Invalid bytes or a missing target page leave both clipboards unchanged.
  /// A successful import becomes the shared snapshot for repeat pastes.
  bool pasteSnapshotBytes(Uint8List pdfBytes, int pageIndex,
      {(double, double)? at}) {
    if (pageIndex < 0 || pageIndex >= _document.pageCount) return false;
    if (identical(snapshotClipboard.snapshot, _importedSnapshot) &&
        _importedSnapshot != null &&
        listEquals(pdfBytes, _importedSnapshotBytes)) {
      return pasteSnapshot(pageIndex, at: at);
    }
    final PdfVectorSnapshot snapshot;
    try {
      snapshot = PdfVectorSnapshot.fromPdfBytes(pdfBytes);
    } catch (_) {
      return false;
    }
    _importedSnapshotBytes = Uint8List.fromList(pdfBytes);
    _importedSnapshot = snapshot;
    _clipboard.holdSnapshot(snapshot);
    return pasteSnapshot(pageIndex, at: at);
  }

  /// Captures [region] (PDF user space) of [pageIndex] as a detached
  /// vector snapshot - the page graphics under the region, copied inline,
  /// with the page's /Rotate baked in. Read-only: the document is
  /// untouched. [annotations] includes the page's un-flattened annotations
  /// over the region (pass the viewer's annotation visibility so the
  /// capture matches the screen). [clip] cuts the capture to a traced
  /// polygon (PDF user space) inside [region]. See
  /// [PdfVectorSnapshotEditing.captureVectorSnapshot].
  PdfVectorSnapshot captureVectorSnapshot(int pageIndex, PdfRect region,
          {bool annotations = true, List<(double, double)>? clip}) =>
      PdfEditor(_document).captureVectorSnapshot(pageIndex, region,
          annotations: annotations, clip: clip);

  /// Captures [region] of [pageIndex] and keeps it on the snapshot
  /// clipboard for [pasteSnapshot] - the copy half of the Snapshot tool.
  /// The most recent copy wins, so this also drops the annotation
  /// clipboard. [clip] cuts the capture to a traced polygon (the Snapshot
  /// tool's tap path). Returns the captured snapshot.
  PdfVectorSnapshot copyVectorSnapshot(int pageIndex, PdfRect region,
      {bool annotations = true, List<(double, double)>? clip}) {
    final snapshot = captureVectorSnapshot(pageIndex, region,
        annotations: annotations, clip: clip);
    // publish to the shared clipboard; paste resets its per-document
    // bookkeeping when it sees this new snapshot (identity differs from the
    // anchor).
    _clipboard.holdSnapshot(snapshot);
    notifyListeners();
    return snapshot;
  }

  /// Pastes the snapshot clipboard onto [pageIndex] as a vector /Stamp
  /// annotation (movable / resizable / deletable), preserving the captured
  /// graphics as vectors.
  ///
  /// With [at] the region centers on that page point (a right-click /
  /// ⌘V at the cursor), even when it then hangs off the page. Without it
  /// the paste keeps the captured position, cascading 12pt down-right per
  /// repeat and staying tethered to the page ([_tetherShift]). Returns
  /// whether anything was pasted.
  bool pasteSnapshot(int pageIndex, {(double, double)? at}) {
    final snapshot = snapshotClipboard.snapshot;
    if (snapshot == null) return false;
    if (pageIndex < 0 || pageIndex >= _document.pageCount) return false;
    // The shared clipboard may hold a different snapshot than the one this
    // controller last pasted (recaptured here, or captured in another tab).
    // Restart the position cascade and drop the captured-form ref, which was
    // materialized from the previous snapshot into this document.
    if (!identical(snapshot, _snapshotPasteAnchor)) {
      _snapshotPasteAnchor = snapshot;
      _snapshotPasteCount = 0;
      _snapshotCapturedRef = null;
    }
    final w = snapshot.displayWidth, h = snapshot.displayHeight;
    if (w <= 0 || h <= 0) return false;
    final page = _page(pageIndex);
    final geometry = PdfPageGeometry(
      cropBox: page.cropBox,
      rotation: page.rotation,
      viewSize:
          ui.Size(_visualPageWidth(pageIndex), _visualPageHeight(pageIndex)),
    );
    final ui.Rect visualTarget;
    if (at != null) {
      visualTarget = ui.Rect.fromCenter(
        center: geometry.toViewOffset(at.$1, at.$2),
        width: w,
        height: h,
      );
    } else {
      final cascade = 12.0 * _snapshotPasteCount;
      final anchor = geometry.toViewRect(snapshot.region).topLeft;
      visualTarget =
          ui.Rect.fromLTWH(anchor.dx + cascade, anchor.dy + cascade, w, h);
    }
    final pageTarget = geometry.toPageRect(visualTarget);
    var left = pageTarget.left, bottom = pageTarget.bottom;
    if (at == null) {
      // as in [pasteAnnotations]: only the point-less cascade is tethered
      final box = page.cropBox;
      left += _tetherShift(left, left + pageTarget.width, box.left, box.right);
      bottom +=
          _tetherShift(bottom, bottom + pageTarget.height, box.bottom, box.top);
    }
    final target = PdfRect(
        left, bottom, left + pageTarget.width, bottom + pageTarget.height);
    int? captured;
    final pasted = apply(
      (e) {
        captured = e.pasteVectorSnapshot(
          pageIndex,
          target,
          snapshot,
          author: preferences.author,
          sharedObject: _snapshotCapturedRef,
        );
      },
    );
    if (!pasted) return false;
    // remember the shared captured form so repeat pastes reuse it
    _snapshotCapturedRef = captured;
    _snapshotPasteCount++;
    tool = PdfEditTool.select;
    final total = _page(pageIndex).annotations.length;
    _selected
      ..clear()
      ..add((pageIndex, total - 1));
    notifyListeners();
    return true;
  }

  /// How much of an annotation a tether keeps over the page, in points.
  ///
  /// Annotation geometry is free to run past the page edge - that is what
  /// the renderer's page clip is for. The tether exists only where no
  /// user-chosen point justifies the position (the paste cascade): it
  /// keeps a strip this wide on the paper so repeats can never march the
  /// copies out of sight.
  static const double pageTether = pdfPageTether;

  /// How far to move the interval [lo, hi] so at least [pageTether] of it
  /// stays inside [min, max] - the whole interval when it is shorter than
  /// the tether, and the whole of [min, max] when the page is shorter
  /// still. Already-tethered intervals do not move, so an interval that
  /// hangs off the edge keeps hanging off it.
  static double _tetherShift(double lo, double hi, double min, double max) =>
      pdfTetherShift(lo, hi, min, max);

  // ---------------------------------------------------------------------
  // restyle

  /// Whether [restyleSelected] can restyle at least one selected annotation
  /// in place (see [pdfCanRestyleAnnotation] for the per-subtype conditions).
  ///
  /// A mixed selection is intentionally permissive: each property applies to
  /// the compatible annotations and leaves the rest untouched.
  bool get canRestyleSelected =>
      _selected.isNotEmpty &&
      _selected.any((slot) {
        final annotation = _annotationAt(slot);
        return annotation?.behavior.canRestyle == true;
      });

  /// The primary selected annotation's current style, for style controls
  /// to display: its main color (the text color for free text), border
  /// width (null for subtypes without one), and baked-in opacity. Null
  /// without a selection.
  ({Color color, double? strokeWidth, double opacity})?
      get selectedAnnotationStyle {
    final annotation = selectedAnnotation;
    if (annotation == null) return null;
    final style = annotation.behavior.style;
    return (
      color: Color(0xFF000000 | (style.color ?? 0)),
      strokeWidth: style.strokeWidth,
      opacity: style.opacity,
    );
  }

  /// The colour the style controls should show: with a selection they
  /// recolour ([canRestyleSelected]), the primary selected annotation's own
  /// colour rather than [color], the last-used creation colour - a swatch
  /// row is a readout of what the next tap changes, so it has to follow the
  /// selection the way the stroke/opacity controls already do.
  ///
  /// Falls back to [color] when nothing restylable is selected, or when the
  /// annotation carries no colour of its own (an image stamp, a shape with
  /// no /C) - showing black there would be a lie about the annotation.
  Color get displayColor {
    if (!canRestyleSelected) return color;
    final rgb = selectedAnnotation?.behavior.style.color;
    return rgb == null ? color : Color(0xFF000000 | rgb);
  }

  /// Whether [restyleSelected]'s `fill` parameter applies to at least one
  /// selected annotation (shapes and FreeText boxes).
  bool get canFillSelected =>
      canRestyleSelected &&
      _selected.any((slot) {
        final behavior = _annotationAt(slot)?.behavior;
        return behavior?.canRestyle == true && behavior?.supportsFill == true;
      });

  /// The primary selected annotation's interior/background fill, or null
  /// when it has none. For the fill control to display.
  Color? get selectedShapeFill {
    final rgb = selectedAnnotation?.behavior.style.fillColor;
    return rgb == null ? null : Color(0xFF000000 | rgb);
  }

  /// Whether at least one selected annotation takes a border line style -
  /// shapes and the line family - so [restyleSelected]'s `lineStyle` applies.
  bool get canSetLineStyleSelected =>
      canRestyleSelected &&
      _selected.any((slot) {
        final behavior = _annotationAt(slot)?.behavior;
        return behavior?.canRestyle == true &&
            behavior?.supportsLineStyle == true;
      });

  /// The primary selected annotation's border line style (for the line-type
  /// control to display), or null when it isn't a line/shape.
  PdfLineStyle? get selectedLineStyle {
    final annotation = selectedAnnotation;
    if (annotation == null) return null;
    if (!annotation.behavior.supportsLineStyle) return null;
    return PdfLineStyle.ofDashArray(annotation.borderDash);
  }

  /// The primary selected cloudy /Polygon's scallop scale (its `/BE /I`),
  /// for the pattern-scale control to display, or null when the selection
  /// isn't a cloud - other shapes bake their pattern scale into the stored
  /// dash array rather than a readable field, so the control falls back to
  /// the creation default [preferences.lineScale] for them.
  double? get selectedLineScale {
    final annotation = selectedAnnotation;
    if (annotation == null) return null;
    if (annotation.calloutRegion case final region?) return region.cloudScale;
    return annotation.hasCloudyBorder ? annotation.cloudBorderScale : null;
  }

  // ---------------------------------------------------------------------
  // Set-as-default: seed a creation tool's remembered style from an
  // existing annotation (the right-click "Set as default" action).

  /// The creation tool that draws [annotation]'s subtype, or null when no
  /// tool authors it (links, widgets, popups, and the appearance-only
  /// subtypes). Used to pick which persisted style scope "set as default"
  /// writes into.
  static PdfEditTool? _creatingToolFor(PdfAnnotation annotation) {
    switch (annotation.subtype) {
      case 'Square':
        return PdfEditTool.rectangle;
      case 'Circle':
        return PdfEditTool.ellipse;
      case 'Line':
        final endings = pdfLineEndings(annotation);
        const arrows = {
          PdfLineEnding.openArrow,
          PdfLineEnding.closedArrow,
          PdfLineEnding.rOpenArrow,
          PdfLineEnding.rClosedArrow,
        };
        final isArrow = endings != null &&
            (arrows.contains(endings.$1) || arrows.contains(endings.$2));
        return isArrow ? PdfEditTool.arrow : PdfEditTool.line;
      case 'PolyLine':
        return PdfEditTool.polyline;
      case 'Polygon':
        return annotation.hasCloudyBorder
            ? PdfEditTool.cloudPolygon
            : PdfEditTool.polygon;
      case 'Ink':
        return PdfEditTool.ink;
      case 'FreeText':
        if (!annotation.isCallout) return PdfEditTool.freeText;
        return annotation.calloutRegion != null
            ? PdfEditTool.cloudCallout
            : PdfEditTool.callout;
      case 'Text':
        return PdfEditTool.note;
      case 'Stamp':
        return PdfEditTool.stamp;
      default:
        return null;
    }
  }

  /// The persisted style scope "set as default" would write [annotation]'s
  /// style into, and the fields that scope remembers, or null when the
  /// subtype has no creation default to seed. Text markup (highlight /
  /// underline / strike-out / squiggly) acts on a text selection rather than
  /// arming a tool, so it maps to its own shared `markup` scope.
  static ({String scope, Set<String> fields})? _defaultStyleTargetFor(
      PdfAnnotation annotation) {
    switch (annotation.subtype) {
      case 'Highlight' || 'Underline' || 'StrikeOut' || 'Squiggly':
        return (scope: 'markup', fields: const {'color', 'opacity'});
    }
    final tool = _creatingToolFor(annotation);
    if (tool == null) return null;
    final behavior = PdfEditToolBehavior.of(tool);
    final scope = behavior.styleScopeKey;
    final fields = behavior.styleScopeFields;
    if (scope == null || fields.isEmpty) return null;
    return (scope: scope, fields: fields);
  }

  /// The full set of captured style values for [annotation], keyed by the
  /// same field names the persisted style scopes use.
  /// [PdfEditingPreferences.writeScopedStyle] keeps only the fields the
  /// target scope actually remembers.
  Map<String, Object?> _capturedStyleOf(PdfAnnotation annotation) {
    final style = annotation.behavior.style;
    final endings = pdfLineEndings(annotation);
    int? argb(int? rgb) => rgb == null ? null : 0xFF000000 | rgb;
    final values = <String, Object?>{
      if (style.color != null) 'color': argb(style.color),
      if (style.strokeWidth != null) 'strokeWidth': style.strokeWidth,
      'opacity': style.opacity,
      'lineStyle': PdfLineStyle.ofDashArray(annotation.borderDash).name,
      // shapes bake their pattern scale into the dash array; only a cloud
      // exposes a readable scallop scale to seed
      if (annotation.hasCloudyBorder) 'lineScale': annotation.cloudBorderScale,
      if (annotation.calloutRegion case final region?)
        'lineScale': region.cloudScale,
      'shapeFillColor': argb(style.fillColor),
      if (endings != null) 'lineStartEnding': endings.$1.name,
      if (endings != null) 'lineEndEnding': endings.$2.name,
    };
    if (annotation.subtype == 'FreeText') {
      final text = _freeTextStyleOf(annotation);
      values['fontSize'] = text.size;
      values['fontFamily'] = text.font.name;
      final align = annotation.freeTextStyle?.alignment;
      values['textAlign'] = align?.name;
      values['textVerticalAlign'] =
          annotation.freeTextStyle?.verticalAlignment.name;
      // for a text box /C is the background and /DA border colour is separate;
      // the box's tint is its text colour, already captured as `color`
      values['textFillColor'] = argb(style.fillColor);
      values['textBorderColor'] = argb(style.borderColor);
    }
    return values;
  }

  /// Whether the primary selected annotation has a creation style that
  /// [applySelectedStyleAsDefault] can capture as the default for new
  /// annotations of its kind.
  bool get canApplySelectedStyleAsDefault {
    final annotation = selectedAnnotation;
    return annotation != null && _defaultStyleTargetFor(annotation) != null;
  }

  /// Captures the primary selected annotation's appearance (colour, stroke
  /// width, opacity, fill, line style, and - for free text - font, size,
  /// and alignment) as the creation default for the tool that draws its
  /// subtype, so subsequent annotations of that kind inherit it. The
  /// right-click "Set as default" action. Returns whether a default was
  /// captured.
  bool applySelectedStyleAsDefault() {
    final annotation = selectedAnnotation;
    if (annotation == null) return false;
    final target = _defaultStyleTargetFor(annotation);
    if (target == null) return false;
    if (annotation.subtype == 'FreeText') {
      preferences.embeddedFont = PdfEmbeddedFont.fromFreeText(annotation);
    }
    preferences.writeScopedStyle(
        target.scope, target.fields, _capturedStyleOf(annotation));
    notifyListeners();
    return true;
  }

  /// Restyles every compatible selected annotation in place - one revision,
  /// one undo, and the selection survives (annotations keep their /Annots
  /// slots). Parameters follow [PdfEditor.restyleAnnotation]: [color] is the
  /// stroke/tint (free text's *text* color), [fill] the shape interior or
  /// text-box background (`(null,)` clears it). In a mixed selection each
  /// property applies only to subtypes that support it. Returns whether
  /// anything changed.
  bool restyleSelected({
    Color? color,
    (Color?,)? fill,
    double? strokeWidth,
    double? opacity,
    PdfLineStyle? lineStyle,
    double? cornerRadius,
    double? scale,
  }) {
    if (color == null &&
        fill == null &&
        strokeWidth == null &&
        opacity == null &&
        lineStyle == null &&
        cornerRadius == null &&
        scale == null) {
      return false;
    }
    if (!canRestyleSelected) return false;
    bool applies(PdfAnnotation annotation) {
      final behavior = annotation.behavior;
      if (!behavior.canRestyle) return false;
      return (color != null && behavior.supportsColor) ||
          (fill != null && behavior.supportsFill) ||
          (strokeWidth != null && behavior.supportsStrokeWidth) ||
          (opacity != null && behavior.supportsOpacity) ||
          (lineStyle != null && behavior.supportsLineStyle) ||
          (scale != null && behavior.supportsLineStyle) ||
          (cornerRadius != null && annotation.subtype == 'Square');
    }

    final targets = <(int, PdfAnnotation)>[
      for (final slot in _selected)
        if (_annotationAt(slot) case final annotation?)
          if (applies(annotation)) (slot.$1, annotation),
    ];
    if (targets.isEmpty) return false;
    return apply(
      (e) {
        for (final (page, annotation) in targets) {
          final width = strokeWidth ?? annotation.borderWidth ?? 1;
          // Recompute the dash array when the line style *or* the pattern
          // scale changes - both size it, and the scale is otherwise baked
          // into the stored array with no readable field. A pen-width change
          // alone no longer resizes it: thickness and pattern are separate.
          final style =
              lineStyle ?? PdfLineStyle.ofDashArray(annotation.borderDash);
          final recomputeDash = lineStyle != null || scale != null;
          e.restyleAnnotation(
            page,
            annotation,
            color: _rgbOf(color),
            fillColor: fill == null ? null : (_rgbOf(fill.$1),),
            strokeWidth: strokeWidth,
            opacity: opacity,
            dashPattern: recomputeDash
                ? (
                    style.dashArray(width,
                        scale: scale ?? preferences.lineScale),
                  )
                : null,
            cloudScale: scale,
            // rounding only lands on /Square rectangles; other subtypes
            // ignore it, so a mixed selection is safe to pass through
            cornerRadius: cornerRadius,
            pageRotation: _page(page).rotation,
          );
        }
      },
    );
  }

  /// Whether [restyleSelected]'s `cornerRadius` applies to at least one
  /// selected restylable /Square rectangle (the only subtype that rounds its
  /// corners). Other selected annotations are left untouched.
  bool get canRoundSelectedCorners =>
      canRestyleSelected &&
      _selected.any((slot) {
        final annotation = _annotationAt(slot);
        return annotation?.subtype == 'Square' &&
            annotation?.behavior.canRestyle == true;
      });

  /// The primary selected rectangle's current corner radius (page points),
  /// or null when the selection isn't a roundable /Square - for the corner
  /// radius control to display.
  double? get selectedCornerRadius {
    final annotation = selectedAnnotation;
    if (annotation == null || annotation.subtype != 'Square') return null;
    return annotation.cornerRadius;
  }

  // ---------------------------------------------------------------------
  // vector snapshot recolour

  /// Whether every selected annotation is a pasted vector snapshot, so
  /// [recolorSnapshotSelected] can retint them as vectors. Vector snapshots
  /// keep the captured page's own colours, which the generic restyle path
  /// ([canRestyleSelected]) can't rewrite, so they get their own recolour.
  bool get canRecolorSnapshotSelected {
    if (_selected.isEmpty) return false;
    final editor = PdfEditor(_document);
    return _selected.every((slot) {
      final annotation = _annotationAt(slot);
      return annotation != null && editor.isVectorSnapshotStamp(annotation);
    });
  }

  /// Recolours every selected vector snapshot to [color] in one revision
  /// (one undo), keeping the selection. The captured graphics are rewritten
  /// to a single ink - see [PdfVectorSnapshotEditing.recolorVectorSnapshot].
  /// Returns whether anything changed.
  bool recolorSnapshotSelected(Color color) {
    if (!canRecolorSnapshotSelected) return false;
    final rgb = _rgbOf(color);
    if (rgb == null) return false;
    final targets = <(int, PdfAnnotation)>[
      for (final slot in _selected)
        if (_annotationAt(slot) case final annotation?) (slot.$1, annotation),
    ];
    if (targets.isEmpty) return false;
    return apply(
      (e) {
        for (final (page, annotation) in targets) {
          e.recolorVectorSnapshot(page, annotation, rgb);
        }
      },
    );
  }

  /// Whether exactly one annotation is selected and it is a pasted vector
  /// snapshot, so [exportSelectedSnapshotImage] can save it as a picture.
  bool get canExportSelectedSnapshotImage {
    if (_selected.length != 1) return false;
    final annotation = _annotationAt(_selected.single);
    return annotation != null &&
        PdfEditor(_document).isVectorSnapshotStamp(annotation);
  }

  /// Renders the selected vector snapshot to a standalone PNG - the
  /// annotation's own appearance alone (its crop, recolour and rotation
  /// included) on a transparent background, at [dpi]. Being vector, the
  /// snapshot is re-rasterized at that resolution rather than reusing the
  /// screen pixels, so the image stays sharp however it was zoomed.
  ///
  /// The whole /Rect is exported even where it hangs past the page edge:
  /// the snapshot is the subject here, not the page. Returns null when the
  /// selection isn't a single vector snapshot, its rect is degenerate, or
  /// the document changed while it rendered.
  Future<PdfSelectedContentImage?> exportSelectedSnapshotImage({
    double dpi = 300,
  }) async {
    if (dpi <= 0) throw ArgumentError.value(dpi, 'dpi', 'must be positive');
    if (!canExportSelectedSnapshotImage) return null;
    final selected = _selected.single;
    final annotation = _annotationAt(selected)!;
    final rect = annotation.rect;
    if (rect.width <= 0 || rect.height <= 0) return null;

    final revisionAtStart = _revisionId;
    final page = _page(selected.$1);
    final geometry = PdfPageGeometry(
      cropBox: page.cropBox,
      rotation: page.rotation,
      viewSize: PdfPageRenderer.pageSize(page, rotation: page.rotation),
    );
    final region = geometry.toViewRect(rect);
    final maxSideRatio = 8192 / math.max(region.width, region.height);
    final pixelRatio = (dpi / 72).clamp(0.0, maxSideRatio).toDouble();
    if (region.width * pixelRatio < 1 || region.height * pixelRatio < 1) {
      return null;
    }

    final picture = await PdfPageRenderer.renderAnnotationPicture(
      page,
      annotation,
      rotation: page.rotation,
    );
    if (picture == null) return null;
    ui.Image? image;
    try {
      image = await PdfPageRenderer.rasterizeRegion(
        picture,
        region,
        pixelRatio,
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || revisionAtStart != _revisionId) return null;
      return PdfSelectedContentImage(
        pageIndex: selected.$1,
        pageRect: rect,
        pngBytes: Uint8List.fromList(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        ),
      );
    } finally {
      image?.dispose();
      picture.dispose();
    }
  }

  // ---------------------------------------------------------------------
  // attention flash

  ({int revisionId, int page, int slot})? _flash;
  int _flashSequence = 0;
  Timer? _flashTimer;

  /// How long a [flashAnnotation] pulse stays pending before it expires
  /// on its own (the overlay's animation is shorter).
  static const flashLifetime = Duration(milliseconds: 1600);

  /// Fires a brief attention pulse around the annotation in slot
  /// [index] of [pageIndex]'s /Annots - the page overlay animates it.
  /// The annotation sidebar calls this when a tile zooms the viewer to
  /// its annotation, so the eye lands on the right spot.
  void flashAnnotation(int pageIndex, int index) {
    if (annotationAt(pageIndex, index) == null) return;
    _flash = (revisionId: _revisionId, page: pageIndex, slot: index);
    _flashSequence++;
    _flashTimer?.cancel();
    _flashTimer = Timer(flashLifetime, () {
      _flash = null;
      notifyListeners();
    });
    notifyListeners();
  }

  /// The attention pulse in flight, or null. [sequence] distinguishes
  /// consecutive flashes of the same annotation. Expires when the
  /// overlay finishes the pulse ([expireFlash]), after [flashLifetime]
  /// as the backstop, and with any edit (the slot may mean something
  /// else now).
  ({int page, int slot, int sequence})? get pendingFlash {
    final flash = _flash;
    if (flash == null || flash.revisionId != _revisionId) return null;
    return (page: flash.page, slot: flash.slot, sequence: _flashSequence);
  }

  /// Clears [pendingFlash] once its pulse has run - the page overlay
  /// calls this when the animation completes. The [flashLifetime] timer
  /// stays as the backstop for a flash no overlay ever picked up.
  void expireFlash(int sequence) {
    if (_flash == null || sequence != _flashSequence) return;
    _flashTimer?.cancel();
    _flashTimer = null;
    _flash = null;
    notifyListeners();
  }

  /// Translates every selected annotation by ([dx], [dy]) in page space,
  /// as one revision. The selection survives: annotations keep their
  /// /Annots slots across a move.
  ///
  /// A callout moves only its text box (see [_moveAnnotationIn]) unless
  /// [wholeCallout] - a cloud callout dragged by its cloud moves note, leader
  /// and cloud together.
  void moveSelected(double dx, double dy, {bool wholeCallout = false}) {
    final targets = <(int, PdfAnnotation, bool)>[
      for (final slot in _selected)
        if (_annotationAt(slot) case final annotation?)
          (
            slot.$1,
            annotation,
            wholeCallout ||
                _annotationGroups(slot.$1).slotsFor(slot.$2).length > 1
          ),
    ];
    if (targets.isEmpty) return;
    apply(
      (e) {
        for (final (page, annotation, grouped) in targets) {
          if (grouped) {
            e.moveAnnotation(page, annotation, dx, dy);
          } else {
            _moveAnnotationIn(e, page, annotation, dx, dy);
          }
        }
      },
    );
  }

  /// Translates [annotation] by ([dx], [dy]) inside an [apply] edit. A
  /// callout moves only its text box: every arrow keeps pointing where the
  /// user aimed it and the leaders stretch to follow (Bluebeam's model) -
  /// dragging a callout to tidy its label must not re-aim it. A rotated
  /// callout, or one the editor can't regenerate, translates whole.
  static void _moveAnnotationIn(
    PdfEditor e,
    int page,
    PdfAnnotation annotation,
    double dx,
    double dy,
  ) {
    final box = annotation.calloutBox;
    if (box != null &&
        annotation.appearanceRotation == 0 &&
        e.reshapeCallout(page, annotation,
            box: PdfRect(box.left + dx, box.bottom + dy, box.right + dx,
                box.top + dy))) {
      return;
    }
    e.moveAnnotation(page, annotation, dx, dy);
  }

  /// Nudges the selection by ([screenDx], [screenDy]) view-space units - the
  /// way the arrow keys point on screen, with y running *down* as the reader
  /// sees the page. The delta is translated through the primary selected
  /// page's /Rotate so the selection always slides the direction the key
  /// points regardless of how the page is turned, then handed to
  /// [moveSelected] (one revision; the selection survives). A no-op with
  /// nothing selected.
  ///
  /// With no annotation selected this nudges the selected *page-content*
  /// element instead ([moveSelectedElement]), so a logo or a line of text
  /// answers the arrow keys exactly like a stamp does.
  void nudgeSelected(double screenDx, double screenDy) {
    final annotationPage = selectedPage;
    final page = annotationPage ?? selectedElementPage;
    if (page == null) return;
    // view y is down and /Rotate turns the page clockwise: the same
    // mapping the drag preview and commit use
    final (dx, dy) =
        pdfViewDeltaToPage(_page(page).rotation, screenDx, screenDy);
    if (annotationPage != null) {
      moveSelected(dx, dy);
    } else {
      moveSelectedElement(dx, dy);
    }
  }

  /// The selected annotations that share the primary selection's page, in
  /// selection order - the candidates an alignment acts on. Aligning across
  /// pages has no geometric meaning, so the primary page wins and other
  /// pages' selections are left alone.
  List<List<PdfAnnotation>> _alignmentTargets() =>
      selectedPage == null ? const [] : _selectedUnitsOn(selectedPage!);

  List<List<PdfAnnotation>> _selectedUnitsOn(int page) {
    final out = <List<PdfAnnotation>>[];
    final seen = <int>{};
    for (final slot in _selected) {
      if (slot.$1 != page) continue;
      final annotation = _annotationAt(slot);
      if (annotation == null) continue;
      final members = _annotationGroups(page).slotsFor(slot.$2);
      if (seen.add(members.first)) {
        out.add([for (final index in members) _page(page).annotations[index]]);
      }
    }
    return out;
  }

  /// Whether [alignSelected] can line the selection up: two or more
  /// annotations selected on the primary selection's page.
  bool get canAlignSelected => _alignmentTargets().length >= 2;

  /// Whether [alignSelected] can distribute the selection: three or more
  /// annotations on the primary page (the extremes anchor, so distribution
  /// only moves anything with a rect in between).
  bool get canDistributeSelected => _alignmentTargets().length >= 3;

  /// Lines up (or spreads out) the selected annotations on the primary
  /// page per [alignment], as one revision. Needs two annotations to align
  /// and three to distribute; a no-op below that, or when the selection is
  /// already aligned (nothing would move). The selection survives - a move
  /// keeps each annotation's /Annots slot.
  void alignSelected(PdfAlignment alignment) {
    final page = selectedPage;
    if (page == null) return;
    final targets = _alignmentTargets();
    if (targets.length < alignment.minimumCount) return;
    // a callout lines up by its text box (its arrows stay where they point)
    final offsets = alignmentOffsets([
      for (final unit in targets)
        if (unit.length == 1)
          unit.single.calloutBox ?? unit.single.rect
        else
          unit.map((a) => a.rect).reduce((a, b) => PdfRect(
              math.min(a.left, b.left),
              math.min(a.bottom, b.bottom),
              math.max(a.right, b.right),
              math.max(a.top, b.top))),
    ], alignment);
    final moves = <(List<PdfAnnotation>, double, double)>[];
    for (var i = 0; i < targets.length; i++) {
      final (:dx, :dy) = offsets[i];
      if (dx != 0 || dy != 0) moves.add((targets[i], dx, dy));
    }
    if (moves.isEmpty) return;
    apply(
      (e) {
        for (final (unit, dx, dy) in moves) {
          for (final annotation in unit) {
            if (unit.length > 1) {
              e.moveAnnotation(page, annotation, dx, dy);
            } else {
              _moveAnnotationIn(e, page, annotation, dx, dy);
            }
          }
        }
      },
    );
  }

  /// Re-homes a selected annotation or group onto [targetPage], shifted
  /// by ([dx], [dy]) in page space - what a move drag dropped over a
  /// *different* page produces. The annotation leaves its source page and
  /// is appended to the target page's /Annots, so it draws on top instead
  /// of staying on its old page (off the crop box, behind the neighbour).
  /// Its appearance and /NM identity survive (the snapshot keeps them), and
  /// its replies and review states move with it.
  /// One revision; the re-homed annotation becomes the selection. Returns
  /// whether it moved. A same-page target falls back to [moveSelected].
  bool moveSelectedToPage(int targetPage, double dx, double dy) {
    if (targetPage < 0 || targetPage >= _document.pageCount) return false;
    if (selectedIsSingleGroup) {
      final source = selectedPage!;
      if (source == targetPage) {
        moveSelected(dx, dy);
        return true;
      }
      final slots = List.of(_selected)..sort((a, b) => a.$2.compareTo(b.$2));
      final annotations = [for (final slot in slots) _annotationAt(slot)!];
      if (annotations.any((a) => !isAnnotationEditable(a))) return false;
      final snapshots = [
        for (final a in annotations)
          PdfAnnotationSnapshot.capture(_document, a,
              keepName: true, sourcePageRotation: _page(source).rotation)
      ];
      if (snapshots.any((s) => s == null)) return false;
      final first = _page(targetPage).annotations.length;
      final primary = slots.indexOf(_selected.last);
      final discussion =
          PdfDiscussionSnapshot.capture(_document, source, annotations);
      final replies =
          PdfCommentThread.repliesTo(_document, source, annotations);
      if (!apply((e) {
        e.removeAnnotations(
            source, [...annotations, for (final (reply, _) in replies) reply]);
        for (final snapshot in snapshots) {
          e.pasteAnnotation(targetPage, snapshot!, dx: dx, dy: dy);
        }
        e.groupAnnotations(
            targetPage, e.document.page(targetPage).annotations.skip(first),
            preserveRotation: true);
        e.pasteDiscussion(targetPage, discussion,
            e.document.page(targetPage).annotations.skip(first).toList(),
            dx: dx, dy: dy);
      })) {
        return false;
      }
      _selected
        ..clear()
        ..addAll([
          for (var i = 0; i < slots.length; i++)
            if (i != primary) (targetPage, first + i),
          (targetPage, first + primary),
        ]);
      notifyListeners();
      return true;
    }
    if (_selected.length != 1) return false;
    final slot = _selected.single;
    if (slot.$1 == targetPage) {
      moveSelected(dx, dy);
      return true;
    }
    final annotation = _annotationAt(slot);
    if (annotation == null || !isAnnotationEditable(annotation)) return false;
    final snapshot = PdfAnnotationSnapshot.capture(
      _document,
      annotation,
      keepName: true,
      sourcePageRotation: _page(slot.$1).rotation,
    );
    if (snapshot == null) return false; // links/widgets/popups don't move
    final source = slot.$1;
    final first = _page(targetPage).annotations.length;
    final discussion =
        PdfDiscussionSnapshot.capture(_document, source, [annotation]);
    final replies = PdfCommentThread.repliesTo(_document, source, [annotation]);
    final moved = apply(
      (e) {
        e.removeAnnotations(
            source, [annotation, for (final (reply, _) in replies) reply]);
        e.pasteAnnotation(targetPage, snapshot, dx: dx, dy: dy);
        e.pasteDiscussion(targetPage, discussion,
            [e.document.page(targetPage).annotations[first]],
            dx: dx, dy: dy);
      },
    );
    if (!moved) return false;
    _selected
      ..clear()
      ..add((targetPage, first));
    notifyListeners();
    return true;
  }

  /// Resizes an annotation or scales a group's combined artwork to [to].
  ///
  /// [flipX]/[flipY] mirror the artwork - what a resize handle dragged
  /// past the opposite edge produces.
  void resizeSelected(PdfRect to, {bool flipX = false, bool flipY = false}) {
    if (selectedIsSingleGroup) {
      final from = selectedGroupBounds!;
      if (!canResizeSelected ||
          to.width < 1 ||
          to.height < 1 ||
          !to.width.isFinite ||
          !to.height.isFinite) {
        return;
      }
      if (to == from && !flipX && !flipY) return;
      final sx = to.width / from.width * (flipX ? -1 : 1);
      final sy = to.height / from.height * (flipY ? -1 : 1);
      final matrix = PdfMatrix(
          sx,
          0,
          0,
          sy,
          to.left - sx * from.left + (flipX ? to.width : 0),
          to.bottom - sy * from.bottom + (flipY ? to.height : 0));
      final page = _selected.first.$1;
      final targets = [for (final s in _selected) _annotationAt(s)!];
      apply((e) => e.transformAnnotations(page, targets, matrix,
          preserveGroupRotation: primarySelectedGroupRotation.abs() < 1e-7));
      return;
    }
    final annotation = selectedAnnotation;
    if (annotation == null || !canResizeSelected) return;
    if (to.width < 1 || to.height < 1) return;
    if (annotation.subtype == 'Widget') {
      _resizeWidget(_selected.last, to);
      return;
    }
    if (annotation.isCallout) {
      // a callout's resize handles size the text box; the terminus stays
      // put and the leader stretches (Bluebeam's model)
      apply(
        (e) => e.reshapeCallout(_selected.last.$1, annotation, box: to),
      );
      return;
    }
    apply(
      (e) => e.resizeAnnotation(
        _selected.last.$1,
        annotation,
        to,
        flipX: flipX,
        flipY: flipY,
        pageRotation: _page(_selected.last.$1).rotation,
      ),
    );
  }

  /// The crop applied to [annotation] - an image stamp's
  /// [PdfAnnotation.imageStampCrop] or a vector snapshot's
  /// [PdfVectorSnapshotEditing.vectorSnapshotCrop] - or null when it shows
  /// its whole picture.
  PdfRect? _cropOf(PdfAnnotation annotation) => annotation.isImageStamp
      ? annotation.imageStampCrop
      : PdfEditor(_document).vectorSnapshotCrop(annotation);

  /// Whether the selected croppable stamp currently has a crop applied, so
  /// [resetSelectedImageCrop] has something to undo.
  bool get selectedHasCrop {
    final annotation = selectedAnnotation;
    return annotation != null && canCropSelected && _cropOf(annotation) != null;
  }

  /// Applies [crop] (normalized against the source picture or capture) and
  /// the new box [rect] to the selected croppable stamp.
  void _applyCrop(PdfAnnotation annotation, PdfRect crop, PdfRect rect) {
    final page = _selected.last.$1;
    apply(
      (e) => annotation.isImageStamp
          ? e.cropImageStamp(page, annotation, crop: crop, rect: rect)
          : e.cropVectorSnapshot(page, annotation, crop: crop, rect: rect),
    );
  }

  /// Crops the selected image stamp so only the picture currently shown
  /// inside [visibleRect] (page space) survives, shrinking the annotation's
  /// box to that rectangle. [visibleRect] is clamped to the current box, and
  /// the crop composes with any crop already applied, so it always narrows
  /// towards the source picture. A no-op unless [canCropSelected].
  void cropSelectedImage(PdfRect visibleRect) {
    final annotation = selectedAnnotation;
    if (annotation == null || !canCropSelected) return;
    final rect = annotation.rect;
    if (rect.width <= 0 || rect.height <= 0) return;
    final v = visibleRect.intersect(rect);
    if (v.width < 1 || v.height < 1) return;
    // Untouched box → nothing to crop.
    if ((v.left - rect.left).abs() < 0.5 &&
        (v.bottom - rect.bottom).abs() < 0.5 &&
        (v.right - rect.right).abs() < 0.5 &&
        (v.top - rect.top).abs() < 0.5) {
      return;
    }
    final current = _cropOf(annotation) ?? const PdfRect(0, 0, 1, 1);
    // Fractions of the current box the visible rect covers, composed into the
    // source picture's normalized coordinates.
    final fx0 = (v.left - rect.left) / rect.width;
    final fx1 = (v.right - rect.left) / rect.width;
    final fy0 = (v.bottom - rect.bottom) / rect.height;
    final fy1 = (v.top - rect.bottom) / rect.height;
    final crop = PdfRect(
      current.left + fx0 * current.width,
      current.bottom + fy0 * current.height,
      current.left + fx1 * current.width,
      current.bottom + fy1 * current.height,
    );
    _applyCrop(annotation, crop, v);
  }

  /// Removes any crop from the selected image stamp, restoring the whole
  /// picture. The box grows back to the picture's full extent at the current
  /// scale. A no-op unless [canCropSelected] and a crop is applied.
  void resetSelectedImageCrop() {
    final annotation = selectedAnnotation;
    if (annotation == null || !canCropSelected) return;
    final current = _cropOf(annotation);
    if (current == null) return;
    // Grow the box back so the retained pixels keep their scale: the current
    // box shows `current`, so the full picture spans box / current.
    final rect = annotation.rect;
    final fullWidth = rect.width / current.width;
    final fullHeight = rect.height / current.height;
    final left = rect.left - current.left * fullWidth;
    final bottom = rect.bottom - current.bottom * fullHeight;
    final full = PdfRect(left, bottom, left + fullWidth, bottom + fullHeight);
    _applyCrop(annotation, const PdfRect(0, 0, 1, 1), full);
  }

  /// Whether the interactive image-crop tool is armed. The overlay renders
  /// its crop rectangle and handles while this is true, absorbing gestures;
  /// the toolbar shows Done/Cancel. Auto-clears if the selection stops being
  /// a croppable image stamp.
  bool get isCroppingImage => _cropModeArmed && canCropSelected;

  /// The crop rectangle the overlay is currently dragging (page space), or
  /// null when [isCroppingImage] is false. Sub-rectangle of the selected
  /// image stamp's /Rect.
  PdfRect? get imageCropDraft => isCroppingImage ? _cropDraft : null;

  /// Arms the interactive crop tool on the selected image stamp, seeding the
  /// crop rectangle to the whole picture. A no-op unless [canCropSelected].
  void beginImageCrop() {
    final annotation = selectedAnnotation;
    if (annotation == null || !canCropSelected) return;
    _cropModeArmed = true;
    _cropDraft = annotation.rect;
    notifyListeners();
  }

  /// Updates the pending crop rectangle as the overlay drags a handle,
  /// clamped to the selected image stamp's /Rect. A no-op unless cropping.
  void updateImageCropDraft(PdfRect draft) {
    if (!isCroppingImage) return;
    final rect = selectedAnnotation!.rect;
    final clamped = draft.intersect(rect);
    if (clamped.width < 1 || clamped.height < 1) return;
    if (clamped == _cropDraft) return;
    _cropDraft = clamped;
    notifyListeners();
  }

  /// Applies the pending crop and disarms the tool. A no-op (just disarms)
  /// when the draft still covers the whole picture.
  void commitImageCrop() {
    final region = imageCropDraft;
    _cropModeArmed = false;
    _cropDraft = null;
    if (region != null) cropSelectedImage(region);
    // cropSelectedImage may no-op (unchanged box); repaint either way so the
    // crop chrome disappears.
    notifyListeners();
  }

  /// Disarms the crop tool, discarding the pending crop.
  void cancelImageCrop() {
    if (!_cropModeArmed && _cropDraft == null) return;
    _cropModeArmed = false;
    _cropDraft = null;
    notifyListeners();
  }

  /// Moves a selected callout's arrow terminus to [target] (page space),
  /// leaving the text box where it is - the leader stretches to follow.
  /// A no-op unless a single callout is selected.
  ///
  /// [leader] picks which arrow of a multi-leader callout (0 is the first).
  void reshapeSelectedCalloutTarget((double, double) target, {int leader = 0}) {
    final annotation = selectedAnnotation;
    if (annotation == null || !annotation.isCallout) return;
    apply(
      (e) => e.reshapeCallout(_selected.last.$1, annotation,
          target: target, leader: leader),
    );
  }

  /// Moves a selected callout's arrow base (where the leader meets the text
  /// box) to [attach], snapped to the box perimeter. The box and terminus
  /// stay put. A no-op unless a single callout is selected. [leader] picks
  /// which arrow of a multi-leader callout (0 is the first).
  void reshapeSelectedCalloutBase((double, double) attach, {int leader = 0}) {
    final annotation = selectedAnnotation;
    if (annotation == null || !annotation.isCallout) return;
    apply(
      (e) => e.reshapeCallout(_selected.last.$1, annotation,
          attach: attach, leader: leader),
    );
  }

  /// The selected callout's leaders (page space, arrow tip first), or null
  /// unless exactly one callout is selected.
  List<List<(double, double)>>? get selectedCalloutLeaders {
    if (_selected.length != 1) return null;
    return selectedAnnotation?.calloutLeaders;
  }

  /// Styles the leaders of selected callouts independently of their outlines.
  /// Compatible callouts in a mixed selection update together in one revision.
  bool restyleSelectedCalloutLeader(
      {Color? color,
      double? width,
      PdfLineStyle? lineStyle,
      PdfLineEnding? ending}) {
    final targets = [
      for (final slot in _selected)
        if (_annotationAt(slot) case final a?
            when a.isCallout && isAnnotationEditable(a))
          (slot.$1, a),
    ];
    if (targets.isEmpty) return false;
    return apply((e) {
      for (final (page, a) in targets) {
        final style = a.calloutLeaderStyle!;
        e.restyleCalloutLeader(page, a,
            color: _rgbOf(color),
            width: width,
            ending: ending,
            dash: lineStyle == null
                ? null
                : (lineStyle.dashArray(width ?? style.width, scale: 1),));
      }
    });
  }

  /// Restyles the marked region of every selected cloud callout: [shape]
  /// switches between the revision cloud and the plain polygon, [lineStyle]
  /// dashes its outline, and [cloudScale] resizes the cloud's scallops. One
  /// revision, one undo. Returns whether anything changed.
  bool restyleSelectedCalloutRegion({
    PdfCalloutRegionShape? shape,
    PdfLineStyle? lineStyle,
    double? cloudScale,
  }) {
    if (shape == null && lineStyle == null && cloudScale == null) return false;
    final targets = [
      for (final slot in _selected)
        if (_annotationAt(slot) case final a?
            when a.calloutRegion != null && isAnnotationEditable(a))
          (slot.$1, a),
    ];
    if (targets.isEmpty) return false;
    return apply((e) {
      for (final (page, a) in targets) {
        final width = a.calloutLeaderStyle?.width ?? 1;
        e.restyleCalloutRegion(page, a,
            shape: shape,
            cloudScale: cloudScale,
            dash: lineStyle == null
                ? null
                : (lineStyle.dashArray(width, scale: 1),));
      }
    });
  }

  /// Gives the selected cloud callout's region new corners (page space) - a
  /// dragged vertex handle. The note stays and the leader follows. A no-op
  /// unless one cloud callout is selected.
  void reshapeSelectedCalloutRegion(List<(double, double)> vertices) {
    final annotation = selectedAnnotation;
    if (annotation == null || annotation.calloutRegion == null) return;
    apply(
      (e) => e.reshapeCallout(_selected.last.$1, annotation, region: vertices),
    );
  }

  /// Whether [addSelectedCalloutLeader] can act: one editable callout is
  /// selected.
  bool get canAddSelectedCalloutLeader {
    final annotation = selectedAnnotation;
    return _selected.length == 1 &&
        annotation != null &&
        annotation.isCallout &&
        isAnnotationEditable(annotation);
  }

  /// Whether [removeSelectedCalloutLeader] can act: one editable callout
  /// with more than one leader is selected (a callout keeps at least one).
  bool get canRemoveSelectedCalloutLeader =>
      canAddSelectedCalloutLeader && (selectedCalloutLeaders?.length ?? 0) > 1;

  /// Adds another arrow to the selected callout, pointing at [target] (page
  /// space). Without a target it is aimed just outside the box, on the side
  /// farthest from the existing arrows, ready to be dragged by its terminus
  /// handle. The box and the other leaders stay put; one revision. Returns
  /// whether a leader was added.
  bool addSelectedCalloutLeader([(double, double)? target]) {
    if (!canAddSelectedCalloutLeader) return false;
    final annotation = selectedAnnotation!;
    final box = annotation.calloutBox!;
    final aim = target ?? _freeCalloutTarget(box, annotation.calloutLeaders!);
    return apply(
      (e) => e.addCalloutLeader(_selected.last.$1, annotation, aim),
    );
  }

  /// Removes leader [leader] from the selected callout (the last one when
  /// omitted). Refused for the only leader. Returns whether one was removed.
  bool removeSelectedCalloutLeader([int? leader]) {
    if (!canRemoveSelectedCalloutLeader) return false;
    final annotation = selectedAnnotation!;
    final index = leader ?? annotation.calloutLeaders!.length - 1;
    return apply(
      (e) => e.removeCalloutLeader(_selected.last.$1, annotation, index),
    );
  }

  /// The index of the selected callout's leader closest to [point] (page
  /// space) - measured to the whole leader polyline, so a right-click on the
  /// line or near its arrow both pick it. Null without a selected callout.
  int? selectedCalloutLeaderNear((double, double) point) {
    final leaders = selectedCalloutLeaders;
    if (leaders == null || leaders.isEmpty) return null;
    var best = 0;
    var bestDistance = double.infinity;
    for (var i = 0; i < leaders.length; i++) {
      final line = leaders[i];
      for (var j = 0; j + 1 < line.length; j++) {
        final d = _segmentDistance(point, line[j], line[j + 1]);
        if (d < bestDistance) {
          bestDistance = d;
          best = i;
        }
      }
    }
    return best;
  }

  static double _segmentDistance(
      (double, double) p, (double, double) a, (double, double) b) {
    final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
    final lengthSquared = dx * dx + dy * dy;
    final t = lengthSquared == 0
        ? 0.0
        : (((p.$1 - a.$1) * dx + (p.$2 - a.$2) * dy) / lengthSquared)
            .clamp(0.0, 1.0);
    final x = a.$1 + dx * t - p.$1, y = a.$2 + dy * t - p.$2;
    return math.sqrt(x * x + y * y);
  }

  /// Where a new callout arrow points by default: a spot 48pt
  /// outside [box] (off an edge middle or a corner), picking the one farthest
  /// from every existing arrow tip so a fresh leader never lands on top of
  /// one already there.
  static (double, double) _freeCalloutTarget(
      PdfRect box, List<List<(double, double)>> leaders) {
    const reach = 48.0;
    final cx = (box.left + box.right) / 2, cy = (box.bottom + box.top) / 2;
    final candidates = <(double, double)>[
      (box.left - reach, cy),
      (cx, box.bottom - reach),
      (box.right + reach, cy),
      (cx, box.top + reach),
      (box.left - reach, box.bottom - reach),
      (box.right + reach, box.bottom - reach),
      (box.right + reach, box.top + reach),
      (box.left - reach, box.top + reach),
    ];
    var best = candidates.first;
    var bestDistance = -1.0;
    for (final c in candidates) {
      var nearest = double.infinity;
      for (final line in leaders) {
        final (tx, ty) = line.first;
        final d =
            math.sqrt((c.$1 - tx) * (c.$1 - tx) + (c.$2 - ty) * (c.$2 - ty));
        if (d < nearest) nearest = d;
      }
      if (nearest > bestDistance + 1e-9) {
        bestDistance = nearest;
        best = c;
      }
    }
    return best;
  }

  /// Resizes the selected form-field [widget] so its /Rect becomes [to],
  /// regenerating the field's appearance ([PdfEditor.resizeFormWidget]).
  /// The field is re-resolved by name inside the save (fields die with
  /// every revision); a no-op when the slot isn't a form widget.
  void _resizeWidget((int, int) slot, PdfRect to) {
    final field = _widgetFieldForSlot(slot);
    if (field == null) return;
    final (name, widgetIndex) = field;
    apply(
      (e) => e.resizeFormWidget(name, widgetIndex, to),
    );
  }

  /// The (field name, widget index) for the Widget annotation in [slot],
  /// or null when it isn't a form-field widget.
  (String name, int widgetIndex)? _widgetFieldForSlot((int, int) slot) {
    final annotation = _annotationAt(slot);
    final form = acroForm;
    if (annotation == null || form == null) return null;
    for (final field in form.fields) {
      final widgets = field.widgets;
      for (var w = 0; w < widgets.length; w++) {
        if (identical(widgets[w], annotation.dict)) return (field.name, w);
      }
    }
    return null;
  }

  /// Resizes the selected annotation in its own (unrotated) frame:
  /// [localTo] rotated by the annotation's resting angle about its
  /// center is where the artwork lands - how the overlay resizes a
  /// rotated selection without shearing it.
  ///
  /// [flipX]/[flipY] mirror the artwork along the local axes.
  void resizeSelectedLocal(
    PdfRect localTo, {
    bool flipX = false,
    bool flipY = false,
  }) {
    if (selectedIsSingleGroup) {
      if (!canResizeSelected ||
          localTo.width < 1 ||
          localTo.height < 1 ||
          !localTo.width.isFinite ||
          !localTo.height.isFinite) {
        return;
      }
      final quad = primarySelectedGroupQuad!;
      final cx = (quad[0].$1 + quad[2].$1) / 2;
      final cy = (quad[0].$2 + quad[2].$2) / 2;
      double length((double, double) a, (double, double) b) =>
          math.sqrt(math.pow(a.$1 - b.$1, 2) + math.pow(a.$2 - b.$2, 2));
      final sx = localTo.width / length(quad[0], quad[1]) * (flipX ? -1 : 1);
      final sy = localTo.height / length(quad[0], quad[3]) * (flipY ? -1 : 1);
      final angle = primarySelectedGroupRotation;
      final c = math.cos(angle), s = math.sin(angle);
      final transform = PdfMatrix.translation(-cx, -cy)
          .concat(PdfMatrix(c, -s, s, c, 0, 0))
          .concat(PdfMatrix.scaled(sx, sy))
          .concat(PdfMatrix(c, s, -s, c, 0, 0))
          .concat(PdfMatrix.translation((localTo.left + localTo.right) / 2,
              (localTo.bottom + localTo.top) / 2));
      final page = _selected.first.$1;
      final targets = [for (final slot in _selected) _annotationAt(slot)!];
      apply((e) => e.transformAnnotations(page, targets, transform,
          preserveGroupRotation: true));
      return;
    }
    final annotation = selectedAnnotation;
    if (annotation == null || !canResizeSelected) return;
    if (localTo.width < 1 || localTo.height < 1) return;
    if (annotation.subtype == 'Widget') {
      // widgets never rotate, so the local frame is the rect itself
      _resizeWidget(_selected.last, localTo);
      return;
    }
    if (annotation.isCallout) {
      apply(
        (e) => e.reshapeCallout(_selected.last.$1, annotation, box: localTo),
      );
      return;
    }
    apply(
      (e) => e.resizeAnnotationLocal(
        _selected.last.$1,
        annotation,
        localTo,
        flipX: flipX,
        flipY: flipY,
        pageRotation: _page(_selected.last.$1).rotation,
      ),
    );
  }

  /// Commits a selection drag ([PdfSelectionDrag]'s commit): the one place
  /// a drag's page-space result becomes an edit.
  void applySelectionEdit(PdfSelectionEdit edit) {
    switch (edit) {
      case PdfMoveEdit(:final dx, :final dy, :final wholeCallout):
        moveSelected(dx, dy, wholeCallout: wholeCallout);
      case PdfRehomeEdit(:final page, :final dx, :final dy):
        moveSelectedToPage(page, dx, dy);
      case PdfElementMoveEdit(:final dx, :final dy):
        moveSelectedElement(dx, dy);
      case PdfElementRehomeEdit(
          :final page,
          :final sourceX,
          :final sourceY,
          :final targetX,
          :final targetY
        ):
        moveSelectedElementToPage(page,
            sourceX: sourceX,
            sourceY: sourceY,
            targetX: targetX,
            targetY: targetY);
      case PdfResizeEdit(:final rect, :final local, :final flipX, :final flipY):
        if (local) {
          resizeSelectedLocal(rect, flipX: flipX, flipY: flipY);
        } else {
          resizeSelected(rect, flipX: flipX, flipY: flipY);
        }
      case PdfRotateEdit(:final degrees):
        rotateSelected(degrees);
      case PdfReshapeEdit(:final handle, :final points):
        switch (handle) {
          case PdfCloudRegionHandle():
            reshapeSelectedCalloutRegion(points);
          case PdfCalloutTerminusHandle(:final leader):
            reshapeSelectedCalloutTarget(edit.moved, leader: leader);
          case PdfCalloutBaseHandle(:final leader):
            reshapeSelectedCalloutBase(edit.moved, leader: leader);
          case PdfLineVertexHandle():
            reshapeSelectedLine(points);
        }
    }
  }

  /// Replaces the defining vertices of the selected Line, PolyLine, or
  /// Polygon annotation. The selection keeps its /Annots slot.
  void reshapeSelectedLine(List<(double, double)> points) {
    final annotation = selectedAnnotation;
    if (annotation == null || !annotation.behavior.lineFamily) {
      return;
    }
    apply(
      (e) => e.reshapeLineAnnotation(_selected.last.$1, annotation, points),
    );
  }

  /// The single selected /PolyLine or /Polygon whose vertices can be edited
  /// by adding or removing nodes. A /Line is fixed at two points, so it is
  /// excluded. Null unless exactly one such annotation is selected.
  PdfAnnotation? get _editableVertexAnnotation {
    if (_selected.length != 1) return null;
    final annotation = selectedAnnotation;
    if (annotation == null) return null;
    final subtype = annotation.subtype;
    if (subtype != 'PolyLine' && subtype != 'Polygon') return null;
    return annotation.vertices == null ? null : annotation;
  }

  /// Whether a node can be added to the selected /PolyLine or /Polygon.
  bool get canAddSelectedVertex => _editableVertexAnnotation != null;

  /// Whether a node can be removed from the selected /PolyLine or /Polygon -
  /// true only when removing one still leaves a valid shape (2+ vertices for
  /// a polyline, 3+ for a polygon).
  bool get canRemoveSelectedVertex {
    final annotation = _editableVertexAnnotation;
    final vertices = annotation?.vertices;
    if (annotation == null || vertices == null) return false;
    final min = annotation.subtype == 'Polygon' ? 3 : 2;
    return vertices.length > min;
  }

  /// Adds a node to the selected /PolyLine or /Polygon at [at] (page space),
  /// splicing it into the edge nearest the point so the shape grows a vertex
  /// there. No-op unless a single editable poly is selected.
  void addSelectedVertexAt((double, double) at) {
    final annotation = _editableVertexAnnotation;
    final vertices = annotation?.vertices;
    if (annotation == null || vertices == null || vertices.length < 2) return;
    final insertAt = _nearestEdgeInsertIndex(
      vertices,
      at,
      closed: annotation.subtype == 'Polygon',
    );
    final points = List<(double, double)>.of(vertices)..insert(insertAt, at);
    apply(
      (e) => e.reshapeLineAnnotation(_selected.last.$1, annotation, points),
    );
  }

  /// Removes the node of the selected /PolyLine or /Polygon nearest [near]
  /// (page space). No-op when removing would drop below the subtype minimum
  /// (see [canRemoveSelectedVertex]) or nothing editable is selected.
  void removeSelectedVertexNear((double, double) near) {
    if (!canRemoveSelectedVertex) return;
    final annotation = _editableVertexAnnotation!;
    final vertices = annotation.vertices!;
    final index = _nearestVertexIndex(vertices, near);
    final points = List<(double, double)>.of(vertices)..removeAt(index);
    apply(
      (e) => e.reshapeLineAnnotation(_selected.last.$1, annotation, points),
    );
  }

  /// Index of the vertex in [pts] closest to [p] (page space).
  static int _nearestVertexIndex(
      List<(double, double)> pts, (double, double) p) {
    var best = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < pts.length; i++) {
      final dx = pts[i].$1 - p.$1, dy = pts[i].$2 - p.$2;
      final dist = dx * dx + dy * dy;
      if (dist < bestDist) {
        bestDist = dist;
        best = i;
      }
    }
    return best;
  }

  /// The list index at which inserting [p] lands it on the edge of [pts]
  /// nearest the point. A [closed] polygon also weighs the wrap-around edge
  /// (last→first), for which the insertion index is the list end.
  static int _nearestEdgeInsertIndex(
    List<(double, double)> pts,
    (double, double) p, {
    required bool closed,
  }) {
    var best = pts.length; // append if nothing beats it
    var bestDist = double.infinity;
    final segments = closed ? pts.length : pts.length - 1;
    for (var i = 0; i < segments; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      final dist = _segmentDistanceSq(p, a, b);
      if (dist < bestDist) {
        bestDist = dist;
        best = i + 1;
      }
    }
    return best;
  }

  /// Squared distance from point [p] to the segment [a]–[b] (page space).
  static double _segmentDistanceSq(
    (double, double) p,
    (double, double) a,
    (double, double) b,
  ) {
    final abx = b.$1 - a.$1, aby = b.$2 - a.$2;
    final apx = p.$1 - a.$1, apy = p.$2 - a.$2;
    final len2 = abx * abx + aby * aby;
    var t = len2 == 0 ? 0.0 : (apx * abx + apy * aby) / len2;
    t = t.clamp(0.0, 1.0);
    final cx = a.$1 + t * abx, cy = a.$2 + t * aby;
    final dx = p.$1 - cx, dy = p.$2 - cy;
    return dx * dx + dy * dy;
  }

  /// Whether at least one selected annotation is a /Line or /PolyLine whose
  /// endings can be set ([setSelectedLineEndings]). Other selected subtypes
  /// are ignored.
  bool get canSetLineEndings {
    return _selected.isNotEmpty &&
        _selected.any((slot) {
          final annotation = _annotationAt(slot);
          return annotation != null &&
              annotation.behavior.supportsLineEndings &&
              annotation.normalAppearance != null;
        });
  }

  PdfAnnotation? get _selectedLineEndingAnnotation {
    for (final slot in _selected.reversed) {
      final annotation = _annotationAt(slot);
      if (annotation != null &&
          annotation.behavior.supportsLineEndings &&
          annotation.normalAppearance != null) {
        return annotation;
      }
    }
    return null;
  }

  /// The most recently selected compatible /Line or /PolyLine's start/end
  /// endings, or null when the selection cannot edit line endings.
  /// Multi-selection UIs may compare each compatible annotation when they
  /// need a mixed-value indicator.
  (PdfLineEnding, PdfLineEnding)? get selectedLineEndings {
    final annotation = _selectedLineEndingAnnotation;
    if (annotation == null || !canSetLineEndings) return null;
    return pdfLineEndings(annotation);
  }

  /// Swaps the start and/or end ending of every selected /Line or /PolyLine
  /// in place - one revision, one undo, and the annotations keep their
  /// /Annots slots and object numbers. Pass null for an axis to leave it
  /// unchanged.
  void setSelectedLineEndings({PdfLineEnding? start, PdfLineEnding? end}) {
    if (!canSetLineEndings) return;
    final targets = <(int, PdfAnnotation)>[
      for (final slot in _selected)
        if (_annotationAt(slot) case final annotation?)
          if (annotation.behavior.supportsLineEndings &&
              annotation.normalAppearance != null)
            (slot.$1, annotation),
    ];
    apply((e) {
      for (final (page, annotation) in targets) {
        e.setLineEndings(
          page,
          annotation,
          startEnding: start,
          endEnding: end,
        );
      }
    });
  }

  /// Whether the single selected annotation is a measurement (a /Line,
  /// /PolyLine, or /Polygon carrying a /Measure or a written value) whose
  /// caption font and size can be restyled in place
  /// ([setSelectedMeasurementCaption]).
  bool get canRestyleMeasurementCaption {
    final annotation = selectedAnnotation;
    return _selected.length == 1 &&
        annotation != null &&
        (annotation.measure != null || annotation.takeoff?.valueText != null) &&
        annotation.normalAppearance != null &&
        const {'Line', 'PolyLine', 'Polygon'}.contains(annotation.subtype);
  }

  /// The selected measurement caption's font and size, parsed from its
  /// /DA, or null when no single measurement is selected - for the font
  /// controls to reflect the current caption.
  ({PdfStandardFont font, double size})? get selectedMeasurementCaptionStyle {
    if (!canRestyleMeasurementCaption) return null;
    return _freeTextStyleOf(selectedAnnotation!);
  }

  /// Whether the single selected annotation is a measurement whose value
  /// can be written over ([setSelectedMeasurementValue]): a /Line,
  /// /PolyLine, or /Polygon that reads as a measurement, not a count marker.
  bool get canEditSelectedMeasurementValue {
    final annotation = selectedAnnotation;
    if (_selected.length != 1 || annotation == null) return false;
    if (annotation.isLocked || annotation.normalAppearance == null) {
      return false;
    }
    final kind = annotation.measurementKind;
    return kind != null &&
        kind != PdfMeasurementKind.count &&
        const {'Line', 'PolyLine', 'Polygon'}.contains(annotation.subtype);
  }

  /// The value the selected measurement shows - the one the user wrote,
  /// else the computed one - or null when [canEditSelectedMeasurementValue]
  /// is false. What a value prompt starts from.
  String? get selectedMeasurementValue {
    if (!canEditSelectedMeasurementValue) return null;
    return selectedAnnotation!.measurementText;
  }

  /// Whether the selected measurement's value was written by the user
  /// rather than computed from the scale.
  bool get selectedMeasurementValueIsCustom =>
      canEditSelectedMeasurementValue &&
      selectedAnnotation!.takeoff?.valueText != null;

  /// Writes [valueText] as the selected measurement's value - its caption
  /// and total then read that instead of the computed value - in place: one
  /// revision, one undo, same /Annots slot. Null or blank goes back to the
  /// computed value, which only a measurement with its own scale (/Measure)
  /// has; for one without, that is a no-op.
  void setSelectedMeasurementValue(String? valueText) {
    final annotation = selectedAnnotation;
    if (annotation == null || !canEditSelectedMeasurementValue) return;
    final page = _selected.last.$1;
    final written = valueText?.trim() ?? '';
    final current = annotation.takeoff?.valueText;
    if ((written.isEmpty ? null : written) == current) return;
    if (written.isEmpty && annotation.measure == null) return;
    apply((e) => e.setMeasurementValue(page, annotation, written));
  }

  /// Restyles the selected measurement's caption font and/or size in
  /// place - one revision, one undo, and the annotation keeps its /Annots
  /// slot and object number. Pass null for an axis to leave it unchanged.
  void setSelectedMeasurementCaption({PdfStandardFont? font, double? size}) {
    final annotation = selectedAnnotation;
    if (annotation == null || !canRestyleMeasurementCaption) return;
    apply(
      (e) => e.setMeasurementCaptionStyle(
        _selected.last.$1,
        annotation,
        font: font,
        size: size,
      ),
    );
  }

  /// Rotates the selected annotations by [degrees] counterclockwise in page
  /// space, around shared bounds or each selected object's center. Persistent
  /// groups remain one object in either mode.
  /// A selection spanning pages uses a separate shared center on each page.
  /// All rotations commit in one revision and keep their /Annots slots.
  void rotateSelected(
    double degrees, {
    PdfAnnotationRotationMode mode = PdfAnnotationRotationMode.selectionCenter,
  }) {
    if (!canRotateSelected || !degrees.isFinite || degrees.abs() < 0.01) return;
    final byPage = <int, List<PdfAnnotation>>{};
    for (final slot in _selected) {
      (byPage[slot.$1] ??= []).add(_annotationAt(slot)!);
    }
    final angle = degrees * math.pi / 180;
    final c = math.cos(angle), s = math.sin(angle);
    if (selectedIsSingleGroup) {
      final quad = primarySelectedGroupQuad!;
      final cx = (quad[0].$1 + quad[2].$1) / 2;
      final cy = (quad[0].$2 + quad[2].$2) / 2;
      final transform =
          PdfMatrix(c, s, -s, c, cx - c * cx + s * cy, cy - s * cx - c * cy);
      final page = _selected.first.$1;
      apply((e) => e.transformAnnotations(page, byPage[page]!, transform));
      return;
    }
    apply((e) {
      for (final entry in byPage.entries) {
        if (mode == PdfAnnotationRotationMode.individualCenters) {
          for (final unit in _selectedUnitsOn(entry.key)) {
            if (unit.length == 1) {
              e.rotateAnnotation(entry.key, unit.single, degrees);
            } else {
              final slot = _page(entry.key)
                  .annotations
                  .indexWhere((a) => identical(a.dict, unit.first.dict));
              final quad = _annotationGroups(entry.key).selectionQuadFor(slot)!;
              final cx = (quad[0].$1 + quad[2].$1) / 2;
              final cy = (quad[0].$2 + quad[2].$2) / 2;
              e.transformAnnotations(
                  entry.key,
                  unit,
                  PdfMatrix(
                      c, s, -s, c, cx - c * cx + s * cy, cy - s * cx - c * cy));
            }
          }
          continue;
        }
        final bounds = entry.value.map((a) => a.rect).reduce((a, b) => PdfRect(
            math.min(a.left, b.left),
            math.min(a.bottom, b.bottom),
            math.max(a.right, b.right),
            math.max(a.top, b.top)));
        final cx = (bounds.left + bounds.right) / 2;
        final cy = (bounds.bottom + bounds.top) / 2;
        for (final unit in _selectedUnitsOn(entry.key)) {
          if (unit.length > 1) {
            e.transformAnnotations(
                entry.key,
                unit,
                PdfMatrix(
                    c, s, -s, c, cx - c * cx + s * cy, cy - s * cx - c * cy));
            continue;
          }
          final a = unit.single;
          final ax = (a.rect.left + a.rect.right) / 2;
          final ay = (a.rect.bottom + a.rect.top) / 2;
          e.rotateAnnotation(entry.key, a, degrees);
          if (mode == PdfAnnotationRotationMode.selectionCenter) {
            final dx = ax - cx, dy = ay - cy;
            // Re-wrap the edited dictionary: PdfAnnotation.rect is parsed
            // once and the rotate has already changed it in this transaction.
            e.moveAnnotation(
                entry.key,
                PdfAnnotation.fromDict(e.document, a.dict),
                cx + c * dx - s * dy - ax,
                cy + s * dx + c * dy - ay);
          }
        }
      }
    });
  }

  /// Deletes whatever is selected: the content element when the content
  /// tool has one, otherwise every selected annotation (one revision, so
  /// a single undo restores them all).
  void deleteSelected() {
    if (_selectedElement != null) {
      deleteSelectedElement();
      return;
    }
    if (_selected.isEmpty) return;
    // A field can now be selected from normal/select mode as well as the
    // form tool (including by right-click). Dropping only its /Annots entry
    // would leave /AcroForm /Fields dangling, so remove the whole field
    // regardless of which tool happened to make the selection.
    final fieldNames = <String>{};
    for (final slot in _selected) {
      final field = _widgetFieldForSlot(slot);
      if (field != null) fieldNames.add(field.$1);
    }
    if (fieldNames.isNotEmpty) {
      final signatureAppearances = <int>{};
      for (final name in fieldNames) {
        final signature = signatureByFieldName[name];
        if (signature == null) continue;
        final objectNumber = _appearanceObjectNumber(signature.field.widgets);
        if (objectNumber != null) signatureAppearances.add(objectNumber);
      }
      _removeFormFieldsAndSignatureCopies(fieldNames, signatureAppearances);
      return;
    }
    deleteAnnotations(List.of(_selected));
  }

  /// The selected annotation's text, for pre-filling an edit prompt.
  String? get selectedText {
    final annotation = selectedAnnotation;
    final text = annotation?.contents;
    return annotation?.subtype == 'FreeText' && text != null
        ? pdfNormalizeLineEndings(text)
        : text;
  }

  /// Parses a free-text annotation's /DA: the font it was written with
  /// and its size, falling back to the current preferences.
  ({PdfStandardFont font, double size}) _freeTextStyleOf(
    PdfAnnotation annotation,
  ) {
    final tf = RegExp(
      r'/(\S+)\s+(\d+(?:\.\d+)?)\s+Tf',
    ).firstMatch(annotation.defaultAppearance ?? '');
    return (
      font: tf == null
          ? preferences.fontFamily
          : PdfStandardFont.fromName(tf.group(1)!),
      size: double.tryParse(tf?.group(2) ?? '') ?? preferences.fontSize,
    );
  }

  /// The font a free-text annotation should be re-created with on a text
  /// or size edit: its embedded font recovered from the appearance when
  /// present (so editing an embedded-font box keeps its font rather than
  /// reverting to Helvetica), else the base-14 face parsed from /DA.
  ({PdfTextFont font, double size}) _freeTextFontOf(PdfAnnotation annotation) {
    final standard = _freeTextStyleOf(annotation);
    final embedded = PdfEmbeddedFont.fromFreeText(annotation);
    return (font: embedded ?? standard.font, size: standard.size);
  }

  PdfAnnotation? get _selectedFreeTextAnnotation {
    for (final slot in _selected.reversed) {
      final annotation = _annotationAt(slot);
      if (annotation?.subtype == 'FreeText') return annotation;
    }
    return null;
  }

  List<({int page, int slot, PdfAnnotation annotation})>
      get _selectedFreeTextAnnotations => [
            for (final slot in _selected)
              if (_annotationAt(slot) case final annotation?)
                if (annotation.subtype == 'FreeText')
                  (page: slot.$1, slot: slot.$2, annotation: annotation),
          ];

  /// Whether at least one selected free-text annotation can have its font,
  /// size, alignment, or box text style changed.
  ///
  /// Mixed selections are supported: text properties apply to every selected
  /// free-text box and leave lines, shapes, and other annotations untouched.
  bool get canRestyleSelectedText => _selectedFreeTextAnnotation != null;

  /// The selected free-text annotation's font and size (parsed from its
  /// /DA), or null when the selection contains no free text. With a mixed
  /// selection this is the most recently selected free-text box.
  ({PdfStandardFont font, double size})? get selectedTextStyle {
    final annotation = _selectedFreeTextAnnotation;
    return annotation == null ? null : _freeTextStyleOf(annotation);
  }

  /// The selected free-text annotation's per-run rich styling, parsed
  /// from its /RC (§12.7.3.4) with any missing attribute defaulted from
  /// the flat /DA. Null when the box carries no /RC (plain free text, or
  /// authored before rich styling) so the editor falls back to seeding a
  /// single uniform style. Lets reopening a mixed-format box rebuild its
  /// bold/italic/colour runs instead of collapsing to one style.
  List<PdfFreeTextRun>? get selectedRichRuns {
    final annotation = selectedAnnotation;
    if (annotation == null || annotation.subtype != 'FreeText') return null;
    return _richRunsOf(annotation);
  }

  List<PdfFreeTextRun>? _richRunsOf(PdfAnnotation annotation) {
    final rc = annotation.richContent;
    if (rc == null) return null;
    final style = _freeTextStyleOf(annotation);
    final runs = PdfAnnotationEditing.parseFreeTextRichContent(
      rc,
      fallbackFont: style.font,
      fallbackSize: style.size,
    );
    return runs.isEmpty ? null : runs;
  }

  /// The selected free-text annotation's horizontal alignment (its /Q
  /// quadding), or null when the selection contains no free-text box.
  PdfTextAlign? get selectedTextAlign {
    final annotation = _selectedFreeTextAnnotation;
    if (annotation == null) return null;
    return annotation.freeTextStyle?.alignment ?? PdfTextAlign.left;
  }

  /// The actual font of the selected free-text box - its embedded font
  /// recovered from the appearance when present, else the base-14 face from
  /// /DA. Unlike [selectedTextStyle] (which only parses a standard family)
  /// this reports the real face, so the font picker shows a bundled/custom
  /// font's own name instead of collapsing to "Sans".
  PdfTextFont? get selectedTextFont {
    final annotation = _selectedFreeTextAnnotation;
    if (annotation == null) return null;
    return _freeTextFontOf(annotation).font;
  }

  /// The selected free-text box's full parsed style (spacing, underline,
  /// alignment, colours), or null when the selection contains no free-text
  /// box. With a mixed selection this is the most recently selected box.
  PdfFreeTextStyle? get selectedFreeTextStyle {
    final annotation = _selectedFreeTextAnnotation;
    if (annotation == null) return null;
    return annotation.freeTextStyle;
  }

  /// Sets box-level free-text styling (line spacing, character spacing,
  /// horizontal glyph width, whole-box underline) on the selected box,
  /// regenerating its appearance and preserving any per-run styling. Each
  /// value also becomes the creation default. Omitted values are left as-is.
  /// In a mixed selection this updates every selected free-text box and leaves
  /// the other annotations untouched.
  void setSelectedTextBoxStyle({
    double? lineSpacing,
    double? charSpacing,
    double? fontWidth,
    bool? underline,
  }) {
    if (lineSpacing != null) this.lineSpacing = lineSpacing;
    if (charSpacing != null) this.charSpacing = charSpacing;
    if (fontWidth != null) this.fontWidth = fontWidth;
    if (underline != null) textUnderline = underline;
    // while the inline editor owns the box, rewriting the annotation would
    // swap the document under it - the change rides the creation defaults
    // and lands when the edit commits instead
    if (isEditingText) return;
    _restyleSelectedFreeText(
      lineSpacing: lineSpacing,
      charSpacing: charSpacing,
      fontWidth: fontWidth,
      underline: underline,
    );
  }

  PdfRect _autosizeTextRect(
    PdfAnnotation annotation,
    String text, {
    required PdfTextFont font,
    required double size,
    required double lineSpacing,
    required double charSpacing,
    required double horizontalScale,
  }) {
    const pad = 3.0;
    double measure(String line) => _freeTextAdvance(
          font,
          line,
          size,
          charSpacing: charSpacing,
          horizontalScale: horizontalScale,
        );
    final normalized = pdfNormalizeLineEndings(text);
    // a callout autosizes its text box, not the /Rect that also spans the
    // leader + arrow: anchor at the box's top-left so the arrow stays put.
    // The anchor is where the user left the box, so a box sitting at (or
    // over) the page edge grows from there rather than sliding inward.
    // Measure and anchor in displayed page points: /Rotate 90 and 270 swap
    // the text box's width/height, and 180 reverses its top-left corner.
    final page = _page(_selected.last.$1);
    final geometry = PdfPageGeometry(
      cropBox: page.cropBox,
      rotation: page.rotation,
      viewSize: PdfPageRenderer.pageSize(page),
    );
    final anchor =
        geometry.toViewRect(annotation.calloutBox ?? annotation.rect);
    var lines = normalized.split('\n');
    final double width;
    // Text that already wraps inside the box is a paragraph laid out at the
    // width the user chose: keep that width and fit the height to the
    // wrapped lines, rather than unwrapping it onto one long line. A box too
    // narrow for one of its words isn't a deliberate column - that falls
    // back to the natural width.
    final available = anchor.width - 2 * pad;
    final wrapped = available > 0
        ? pdfWrapText(normalized, available, measure, tolerance: 1e-6)
        : null;
    if (wrapped != null &&
        wrapped.length > lines.length &&
        wrapped.every((line) => measure(line) <= available + 1e-6)) {
      lines = wrapped;
      width = anchor.width;
    } else {
      final maxLineWidth = lines.fold<double>(0, (max, line) {
        final w = measure(line);
        return w > max ? w : max;
      });
      width = math.max(1.0, maxLineWidth + 2 * pad);
    }
    // Only the gaps BETWEEN baselines consume line-height. The old
    // `lineCount * lineHeight` formula reserved a complete extra leading
    // interval under the final line, which is the empty band Alt+Z left at
    // the bottom of every box. Use the font's ascent/descent for the first
    // and last line and the box's own spacing between them.
    final height = math.max(
      1.0,
      2 * pad +
          size * (_freeTextAscent(font) + _freeTextDescent(font)) / 1000 +
          math.max(0, lines.length - 1) * size * lineSpacing,
    );
    return geometry
        .toPageRect(ui.Rect.fromLTWH(anchor.left, anchor.top, width, height));
  }

  /// Shrinks or grows the selected free-text annotation to the natural
  /// bounds of its contents. Explicit newlines are preserved and the box is
  /// anchored at its current visible top-left corner, including on rotated
  /// pages - it grows off the page edge
  /// rather than sliding inward to fit. Text that already wraps at the box's
  /// width keeps that width and only the height is fitted to the wrapped
  /// lines; otherwise the box takes the width of its longest line.
  void autosizeSelectedTextBox() {
    final annotation = selectedAnnotation;
    if (_selected.length != 1 ||
        annotation == null ||
        annotation.subtype != 'FreeText') {
      return;
    }
    final font = _freeTextFontOf(annotation);
    final style = annotation.freeTextStyle;
    final rect = _autosizeTextRect(
      annotation,
      annotation.contents ?? '',
      font: font.font,
      size: font.size,
      lineSpacing: style?.lineSpacing ?? kPdfFreeTextDefaultLineSpacing,
      charSpacing: style?.charSpacing ?? 0,
      horizontalScale:
          style?.horizontalScale ?? kPdfFreeTextDefaultHorizontalScale,
    );
    resizeSelected(rect);
  }

  /// Whether a single ordinary free-text box is selected and its font can be
  /// fitted to the box. Rich-text and callout boxes keep their independent
  /// run/leader geometry and are therefore excluded from this uniform-font
  /// action.
  bool get canAutosizeSelectedTextFont {
    final annotation = selectedAnnotation;
    return _selected.length == 1 &&
        annotation?.subtype == 'FreeText' &&
        annotation?.isCallout != true &&
        _richRunsOf(annotation!) == null;
  }

  /// Fits the selected free-text annotation's font to its existing box,
  /// growing or shrinking it until the wrapped text occupies the largest
  /// size that fits both dimensions. The box itself stays fixed.
  ///
  /// Returns false when no compatible box is selected or the fitted size is
  /// already in use.
  bool autosizeSelectedTextFont() {
    if (!canAutosizeSelectedTextFont) return false;
    final annotation = selectedAnnotation!;
    final text = pdfNormalizeLineEndings(annotation.contents ?? '');
    if (text.isEmpty) return false;
    final box = annotation.appearanceRotation == 0
        ? annotation.rect
        : _localFrameOf(annotation);
    const pad = 3.0;
    final availableWidth = box.width - 2 * pad;
    final availableHeight = box.height - 2 * pad;
    if (availableWidth <= 0 || availableHeight <= 0) return false;

    final current = _freeTextFontOf(annotation);
    final style = annotation.freeTextStyle;
    final lineSpacing = style?.lineSpacing ?? kPdfFreeTextDefaultLineSpacing;
    final charSpacing = style?.charSpacing ?? 0;
    final horizontalScale =
        style?.horizontalScale ?? kPdfFreeTextDefaultHorizontalScale;

    bool fits(double size) {
      double measure(String value) => _freeTextAdvance(
            current.font,
            value,
            size,
            charSpacing: charSpacing,
            horizontalScale: horizontalScale,
          );

      final lines = pdfWrapText(text, availableWidth, measure, tolerance: 1e-6);
      if (lines.any((line) => measure(line) > availableWidth + 1e-6)) {
        return false; // an unbreakable word still has to fit horizontally
      }
      final height = size *
              (_freeTextAscent(current.font) + _freeTextDescent(current.font)) /
              1000 +
          math.max(0, lines.length - 1) * size * lineSpacing;
      return height <= availableHeight + 1e-6;
    }

    // Font controls accept up to 1000pt. Binary search gives a stable fit
    // even though the wrapped line count changes discontinuously with size.
    var low = 0.1;
    var high = 1000.0;
    if (!fits(low)) return false;
    for (var i = 0; i < 40; i++) {
      final mid = (low + high) / 2;
      if (fits(mid)) {
        low = mid;
      } else {
        high = mid;
      }
    }
    // Round down (never up) so decimal serialization cannot make the final
    // appearance cross the fit boundary by a floating-point hair.
    final fitted = math.max(0.1, (low * 10).floor() / 10);
    if ((fitted - current.size).abs() < 0.05) return false;
    return _restyleSelectedFreeText(size: fitted);
  }

  static double _freeTextAdvance(
    PdfTextFont font,
    String text,
    double size, {
    required double charSpacing,
    required double horizontalScale,
  }) =>
      (font.measure(text, size) + charSpacing * text.runes.length) *
      horizontalScale /
      100;

  static int _freeTextAscent(PdfTextFont font) => math.max(0, font.ascent);

  static int _freeTextDescent(PdfTextFont font) {
    if (font is PdfEmbeddedFont) return math.max(0, -font.descent);
    if (font is PdfStandardFont) {
      return switch (font.family) {
        PdfStandardFontFamily.sans => 207,
        PdfStandardFontFamily.serif => 217,
        PdfStandardFontFamily.mono => 157,
      };
    }
    // A custom PdfTextFont only promises an ascent. Fall back to the rest of
    // its em so fitting remains safe without extending that public contract.
    return math.max(0, 1000 - font.ascent);
  }

  /// Rewrites every selected free-text annotation with a new [font] and/or
  /// [size], keeping each box's text, place, color, and author. Other selected
  /// annotation subtypes are left untouched. The whole change is one undo
  /// step and the selection survives.
  ///
  /// [fill] and [border] change the box's background and border color:
  /// the single-field record distinguishes "set to this RGB" - including
  /// `(null,)`, removing the fill/border - from an omitted parameter,
  /// which leaves the annotation's own style alone. A border set without
  /// [borderWidth] keeps the annotation's width (or 1pt when it had no
  /// border to keep).
  void restyleSelectedText({
    PdfStandardFont? font,
    double? size,
    PdfTextAlign? align,
    PdfTextVerticalAlign? verticalAlign,
    (int?,)? fill,
    (int?,)? border,
    double? borderWidth,
  }) {
    _restyleSelectedFreeText(
      font: font,
      size: size,
      align: align,
      verticalAlign: verticalAlign,
      fill: fill,
      border: border,
      borderWidth: borderWidth,
    );
  }

  /// Toggles one format across the selected text boxes, preserving other run
  /// styles. A mixed selection turns the format on; a uniformly styled one
  /// turns it off. One command creates one undo step.
  bool toggleSelectedTextFormatting(PdfTextFormatting format) {
    final targets = _selectedFreeTextAnnotations;
    if (targets.isEmpty) return false;
    bool styled(PdfTextFont font) {
      final base = _standardFormattingFont(font);
      return format == PdfTextFormatting.bold ? base.isBold : base.isItalic;
    }

    bool allStyled(PdfAnnotation annotation) {
      final runs = _richRunsOf(annotation);
      if (runs != null && runs.isNotEmpty) {
        return runs.every((run) => format == PdfTextFormatting.underline
            ? run.underline
            : styled(run.font));
      }
      return format == PdfTextFormatting.underline
          ? annotation.freeTextStyle?.underline == true
          : styled(_freeTextFontOf(annotation).font);
    }

    final enable = !targets.every((target) => allStyled(target.annotation));

    return switch (format) {
      PdfTextFormatting.bold => _restyleSelectedFreeText(bold: enable),
      PdfTextFormatting.italic => _restyleSelectedFreeText(italic: enable),
      PdfTextFormatting.underline =>
        _restyleSelectedFreeText(underline: enable),
    };
  }

  static PdfStandardFont _standardFormattingFont(PdfTextFont font) => font
          is PdfStandardFont
      ? font
      : PdfStandardFont.fromName(
          font is PdfEmbeddedFont ? font.postScriptName : font.resourceName);

  bool _restyleSelectedFreeText({
    PdfTextFont? font,
    double? size,
    PdfTextAlign? align,
    PdfTextVerticalAlign? verticalAlign,
    (int?,)? fill,
    (int?,)? border,
    double? borderWidth,
    double? lineSpacing,
    double? charSpacing,
    double? fontWidth,
    bool? underline,
    bool? bold,
    bool? italic,
  }) {
    if (font == null &&
        size == null &&
        align == null &&
        verticalAlign == null &&
        fill == null &&
        border == null &&
        borderWidth == null &&
        lineSpacing == null &&
        charSpacing == null &&
        fontWidth == null &&
        underline == null &&
        bold == null &&
        italic == null) {
      return false;
    }
    final targets = _selectedFreeTextAnnotations;
    if (targets.isEmpty) return false;

    // Capture every source before the editor mutates /Annots. Text rewrites
    // remove and re-add their annotation so a newly chosen embedded font can
    // install its own resources; remap the complete mixed selection to the
    // survivor slots and appended replacement slots up front.
    final specs = targets.map((target) {
      final frame = _freeTextAppearanceFrame(target.annotation);
      final source = frame?.annotation ?? target.annotation;
      return (
        page: target.page,
        slot: target.slot,
        annotation: target.annotation,
        rect: source.appearanceRotation == 0 || frame != null
            ? source.rect
            : _localFrameOf(source),
        rotation: frame != null ? 0.0 : source.appearanceRotation,
        transform: frame?.transform,
        pageRotation: _page(target.page).rotation,
        textFont: _freeTextFontOf(target.annotation),
        parsed: target.annotation.freeTextStyle,
        richRuns: _richRunsOf(target.annotation),
        callout: _calloutShapeOf(source),
      );
    }).toList();
    final removedByPage = <int, List<int>>{};
    final pageCounts = <int, int>{};
    for (final spec in specs) {
      (removedByPage[spec.page] ??= []).add(spec.slot);
      pageCounts.putIfAbsent(
          spec.page, () => _page(spec.page).annotations.length);
    }
    for (final slots in removedByPage.values) {
      slots.sort();
    }
    final replacementSlots = <(int, int), (int, int)>{};
    final pageOrdinals = <int, int>{};
    for (final spec in specs) {
      final ordinal = pageOrdinals[spec.page] ?? 0;
      pageOrdinals[spec.page] = ordinal + 1;
      final survivorCount =
          pageCounts[spec.page]! - removedByPage[spec.page]!.length;
      replacementSlots[(spec.page, spec.slot)] =
          (spec.page, survivorCount + ordinal);
    }
    final oldSelection = List<(int, int)>.of(_selected);
    final selectedGroups = _snapshotGroups(oldSelection);
    final selectedGroupRotations = [
      for (final group in selectedGroups)
        _annotationGroups(oldSelection[group.first].$1)
            .rotationFor(oldSelection[group.first].$2),
    ];
    final nextSelection = <(int, int)>[];
    for (final slot in oldSelection) {
      final replacement = replacementSlots[slot];
      if (replacement != null) {
        nextSelection.add(replacement);
        continue;
      }
      final removed = removedByPage[slot.$1];
      if (removed == null) {
        nextSelection.add(slot);
        continue;
      }
      final shift = removed.where((index) => index < slot.$2).length;
      nextSelection.add((slot.$1, slot.$2 - shift));
    }
    _selected
      ..clear()
      ..addAll(nextSelection);

    final changed = apply((e) {
      PdfTextFont styledFont(PdfTextFont existing) {
        final chosen = font ?? existing;
        if (bold == null && italic == null) return chosen;
        final base = _standardFormattingFont(chosen);
        return PdfStandardFont.styled(base.family,
            bold: bold ?? base.isBold, italic: italic ?? base.isItalic);
      }

      for (final spec in specs) {
        e.removeAnnotation(spec.page, spec.annotation);
      }
      for (final spec in specs) {
        final annotation = spec.annotation;
        final parsed = spec.parsed;
        final effectiveFill = fill != null ? fill.$1 : parsed?.fillColor;
        final effectiveBorder =
            border != null ? border.$1 : parsed?.borderColor;
        final effectiveBorderWidth = borderWidth ??
            (border != null &&
                    border.$1 != null &&
                    (parsed?.borderWidth ?? 0) <= 0
                ? 1
                : parsed?.borderWidth ?? 1);
        final effectiveAlign = align ?? parsed?.alignment ?? PdfTextAlign.left;
        final effectiveLineSpacing = lineSpacing ??
            parsed?.lineSpacing ??
            kPdfFreeTextDefaultLineSpacing;
        final effectiveCharSpacing = charSpacing ?? parsed?.charSpacing ?? 0;
        final effectiveFontWidth = fontWidth ??
            parsed?.horizontalScale ??
            kPdfFreeTextDefaultHorizontalScale;
        final runs = spec.richRuns;
        if (spec.callout case final callout?) {
          _addCalloutLike(
            e,
            spec.page,
            callout,
            annotation.contents ?? '',
            fontSize: size ?? spec.textFont.size,
            font: styledFont(spec.textFont.font),
            align: effectiveAlign,
            verticalAlign: verticalAlign ??
                parsed?.verticalAlignment ??
                PdfTextVerticalAlign.top,
            color: parsed?.color ?? annotation.color ?? 0x000000,
            fillColor: effectiveFill,
            borderColor: effectiveBorder,
            borderWidth: effectiveBorderWidth,
            opacity: annotation.appearanceOpacity,
            lineSpacing: effectiveLineSpacing,
            charSpacing: effectiveCharSpacing,
            horizontalScale: effectiveFontWidth,
            underline: underline ?? parsed?.underline ?? false,
            pageRotation: spec.pageRotation,
            author: annotation.author,
            name: annotation.name,
          );
        } else if (runs != null && runs.isNotEmpty) {
          e.addFreeTextRich(
            spec.page,
            spec.rect,
            [
              for (final run in runs)
                PdfFreeTextRun(
                  run.text,
                  font: styledFont(run.font),
                  fontSize: size ?? run.fontSize,
                  color: run.color,
                  underline: underline ?? run.underline,
                ),
            ],
            align: effectiveAlign,
            verticalAlign: verticalAlign ??
                parsed?.verticalAlignment ??
                PdfTextVerticalAlign.top,
            fillColor: effectiveFill,
            borderColor: effectiveBorder,
            borderWidth: effectiveBorderWidth,
            opacity: annotation.appearanceOpacity,
            lineSpacing: effectiveLineSpacing,
            charSpacing: effectiveCharSpacing,
            horizontalScale: effectiveFontWidth,
            pageRotation: spec.pageRotation,
            author: annotation.author,
            name: annotation.name,
          );
        } else {
          e.addFreeText(
            spec.page,
            spec.rect,
            annotation.contents ?? '',
            fontSize: size ?? spec.textFont.size,
            font: styledFont(spec.textFont.font),
            align: effectiveAlign,
            verticalAlign: verticalAlign ??
                parsed?.verticalAlignment ??
                PdfTextVerticalAlign.top,
            color: parsed?.color ?? annotation.color ?? 0x000000,
            fillColor: effectiveFill,
            borderColor: effectiveBorder,
            borderWidth: effectiveBorderWidth,
            opacity: annotation.appearanceOpacity,
            lineSpacing: effectiveLineSpacing,
            charSpacing: effectiveCharSpacing,
            horizontalScale: effectiveFontWidth,
            underline: underline ?? parsed?.underline ?? false,
            pageRotation: spec.pageRotation,
            author: annotation.author,
            name: annotation.name,
          );
        }
        if (spec.transform case final transform?) {
          e.transformAnnotations(spec.page,
              [e.document.page(spec.page).annotations.last], transform);
        } else if (spec.rotation != 0) {
          final annotations = _document.page(spec.page).annotations;
          if (annotations.isNotEmpty) {
            e.rotateAnnotation(
              spec.page,
              annotations.last,
              spec.rotation * 180 / math.pi,
            );
          }
        }
      }
      for (final page in oldSelection.map((slot) => slot.$1).toSet()) {
        _restorePastedGroups(
            e,
            page,
            selectedGroups,
            {
              for (var i = 0; i < oldSelection.length; i++)
                if (oldSelection[i].$1 == page) i: nextSelection[i].$2,
            },
            rotations: selectedGroupRotations);
      }
    });
    if (!changed) {
      _selected
        ..clear()
        ..addAll(oldSelection);
    }
    return changed;
  }

  /// Sets the horizontal alignment of the selected free-text box (its /Q
  /// quadding), regenerating its appearance, and makes it the default for
  /// new boxes. In a mixed selection every free-text box is updated.
  void setSelectedTextAlign(PdfTextAlign align) {
    preferences.textAlign = align; // the new default either way
    if (canRestyleSelectedText) restyleSelectedText(align: align);
  }

  /// The selected text box's vertical placement, or null without a text box.
  PdfTextVerticalAlign? get selectedTextVerticalAlign =>
      selectedFreeTextStyle?.verticalAlignment;

  /// Applies vertical placement to selected text boxes in one undo step and
  /// remembers it for new boxes. Horizontal alignment is unchanged.
  void setSelectedTextVerticalAlign(PdfTextVerticalAlign align) {
    preferences.textVerticalAlign = align;
    if (canRestyleSelectedText) restyleSelectedText(verticalAlign: align);
  }

  /// Rewrites every selected free-text annotation in [font] - a base-14 face
  /// or an embedded TrueType/OpenType font - keeping its text, size, place,
  /// color, and author. Other selected subtypes are ignored. Unlike
  /// [restyleSelectedText] (which only takes the standard families) this can
  /// switch boxes to any embedded font.
  void restyleSelectedFont(PdfTextFont font) {
    _restyleSelectedFreeText(font: font);
  }

  /// Applies font, size, and/or text color to a substring of the selected
  /// FreeText annotation, leaving the rest of the annotation in its current
  /// style. [start] and [end] are UTF-16 string offsets, matching Flutter's
  /// [TextSelection] offsets.
  bool restyleSelectedTextRange(
    int start,
    int end, {
    PdfTextFont? font,
    double? size,
    int? color,
  }) {
    final annotation = selectedAnnotation;
    if (_selected.length != 1 ||
        annotation == null ||
        annotation.subtype != 'FreeText') {
      return false;
    }
    final text = annotation.contents ?? '';
    final from = math.max(0, math.min(start, end)).clamp(0, text.length);
    final to = math.min(text.length, math.max(start, end));
    if (from == to) return false;
    final base = _freeTextFontOf(annotation);
    final parsed = annotation.freeTextStyle;
    final baseColor = parsed?.color ?? annotation.color ?? _colorValue;
    final target = PdfFreeTextRun(
      text.substring(from, to),
      font: font ?? base.font,
      fontSize: size ?? base.size,
      color: color ?? baseColor,
    );
    final runs = <PdfFreeTextRun>[
      if (from > 0)
        PdfFreeTextRun(
          text.substring(0, from),
          font: base.font,
          fontSize: base.size,
          color: baseColor,
        ),
      target,
      if (to < text.length)
        PdfFreeTextRun(
          text.substring(to),
          font: base.font,
          fontSize: base.size,
          color: baseColor,
        ),
    ];
    return _rewriteSelectedRich(annotation, runs);
  }

  /// Rewrites the selected annotation's text: same place, same style, new
  /// text. Implemented as remove + re-add, which regenerates the
  /// appearance stream.
  ///
  /// [font], [size], [color] (0xRRGGBB) and [underline] restyle a free-text
  /// box's whole text in the same revision - the inline editor's commit after
  /// a mid-edit restyle with no text selected.
  void setSelectedText(
    String text, {
    PdfTextFont? font,
    double? size,
    int? color,
    bool? underline,
  }) {
    final annotation = selectedAnnotation;
    if (annotation == null || !canEditSelectedText) return;
    _rewriteSelected(annotation, text,
        font: font, size: size, textColor: color, underline: underline);
  }

  bool setSelectedRichText(List<PdfFreeTextRun> runs) {
    final annotation = selectedAnnotation;
    if (annotation == null || !canEditSelectedText) return false;
    return _rewriteSelectedRich(annotation, runs);
  }

  /// Whether /Contents can be assigned to the whole selection without
  /// changing visible annotation text. Free-text boxes and caption stamps
  /// need their appearances rebuilt individually, so bulk contents editing
  /// deliberately stands down for a selection containing either subtype.
  bool get canSetSelectedContents =>
      _selected.isNotEmpty &&
      _selected.every((slot) {
        final annotation = _annotationAt(slot);
        return annotation != null &&
            annotation.subtype != 'Widget' &&
            annotation.subtype != 'FreeText' &&
            annotation.subtype != 'Stamp' &&
            !annotation.isLockedContents;
      });

  /// Sets the selected annotation's /Contents. For a single subtype whose
  /// contents are displayed text (free text, stamps, notes), this rewrites
  /// the annotation so the page matches. Other annotations receive a
  /// metadata-only comment edit. A bulk-safe selection is updated in one
  /// revision. Returns whether anything changed.
  bool setSelectedContents(String text) {
    final annotation = selectedAnnotation;
    if (annotation == null) return false;
    if (_selected.length == 1) {
      if (annotation.isLockedContents) return false;
      if ((annotation.contents ?? '') == text) return false;
      if (canEditSelectedText) {
        setSelectedText(text);
        return true;
      }
      final page = _selected.last.$1;
      return apply(
        (e) => e.setAnnotationContents(page, annotation, text),
      );
    }
    if (!canSetSelectedContents) return false;
    final targets = <(int, PdfAnnotation)>[
      for (final slot in _selected)
        if (_annotationAt(slot) case final target?) (slot.$1, target),
    ];
    if (targets.every((target) => (target.$2.contents ?? '') == text)) {
      return false;
    }
    // Tooltip/comment edits change no page rendering.
    return apply((e) {
      for (final (page, target) in targets) {
        e.setAnnotationContents(page, target, text);
      }
    });
  }

  /// Whether /T is an author property for every selected annotation. Form
  /// widgets use /T as their field name and therefore cannot participate.
  bool get canSetSelectedAuthor =>
      _selected.isNotEmpty &&
      _selected.every((slot) {
        final annotation = _annotationAt(slot);
        return annotation != null && annotation.subtype != 'Widget';
      });

  /// Sets the author (/T) on every selected annotation - one revision,
  /// one undo. Null or empty removes it. Returns whether anything
  /// changed.
  bool setSelectedAuthor(String? author) {
    if (!canSetSelectedAuthor) return false;
    final value = (author != null && author.isEmpty) ? null : author;
    final targets = <(int, PdfAnnotation)>[
      for (final slot in _selected)
        if (_annotationAt(slot) case final annotation?) (slot.$1, annotation),
    ];
    if (targets.isEmpty) return false;
    if (targets.every((t) => t.$2.author == value)) return false;
    return apply((e) {
      for (final (page, annotation) in targets) {
        e.setAnnotationAuthor(page, annotation, value);
      }
    });
  }

  /// What it takes to re-add [annotation] as the callout it is - text box,
  /// leaders, arrow style - or null when it isn't one. Text and font
  /// rewrites remove a box and add it back; without this a callout came
  /// back as a plain box stretched over its whole /Rect, leaders gone.
  ({PdfAnnotation annotation, PdfMatrix transform})? _freeTextAppearanceFrame(
      PdfAnnotation annotation) {
    final form = annotation.normalAppearance;
    final bbox = form == null
        ? null
        : pdfRectFrom(_document.cos, form.dictionary['BBox']);
    final quad = annotation.appearanceQuad;
    if (bbox == null || bbox.width <= 0 || bbox.height <= 0 || quad == null) {
      return null;
    }
    final a = (quad[1].$1 - quad[0].$1) / bbox.width;
    final b = (quad[1].$2 - quad[0].$2) / bbox.width;
    final c = (quad[3].$1 - quad[0].$1) / bbox.height;
    final d = (quad[3].$2 - quad[0].$2) / bbox.height;
    final transform = PdfMatrix(
        a,
        b,
        c,
        d,
        quad[0].$1 - a * bbox.left - c * bbox.bottom,
        quad[0].$2 - b * bbox.left - d * bbox.bottom);
    final inverse = transform.inverted();
    if (inverse == null) return null;
    if (transform == PdfMatrix.identity) return null;
    final dict = CosDictionary({...annotation.dict.entries})
      ..entries.remove(kPdfCalloutRDFrameKey)
      ..['Rect'] = CosArray([
        for (final n in [bbox.left, bbox.bottom, bbox.right, bbox.top])
          CosReal(n)
      ]);
    if (annotation.dict[kPdfCalloutLocalRDKey] case final localRd?) {
      dict['RD'] = localRd;
    }
    if (annotation.calloutLeaders case final lines?) {
      CosArray local(List<(double, double)> line) => CosArray([
            for (final p in line) ...[
              CosReal(inverse.transformX(p.$1, p.$2)),
              CosReal(inverse.transformY(p.$1, p.$2)),
            ],
          ]);
      dict['CL'] = local(lines.first);
      if (lines.length > 1) {
        dict[kPdfCalloutLeadersKey] =
            CosArray([for (final line in lines.skip(1)) local(line)]);
      }
      if (annotation.calloutRegion case final region?) {
        dict[kPdfCalloutRegionKey] = local(region.vertices);
      }
    }
    return (
      annotation: PdfAnnotation.fromDict(_document, dict),
      transform: transform
    );
  }

  static ({
    PdfRect box,
    List<PdfCalloutLeader> leaders,
    PdfLineEnding ending,
    PdfCalloutLeaderStyle style,
    List<double>? outlineDash,
    PdfCalloutRegion? region
  })? _calloutShapeOf(PdfAnnotation annotation) {
    final box = annotation.calloutBox;
    final lines = annotation.calloutLeaders;
    if (box == null || lines == null || lines.isEmpty) return null;
    final le = annotation.document.cos.resolve(annotation.dict['LE']);
    return (
      box: box,
      leaders: [
        for (final line in lines) (target: line.first, attach: line.last),
      ],
      style: annotation.calloutLeaderStyle!,
      outlineDash: annotation.borderDash,
      region: annotation.calloutRegion,
      ending: le is CosName
          ? PdfLineEnding.fromName(le.value)
          : PdfLineEnding.openArrow,
    );
  }

  /// Re-adds a rewritten callout [shape] with [text] in the given style - the
  /// callout arm of the remove-and-re-add rewrites. The box outline and the
  /// leaders share one stroke, so a box without a border keeps its arrows in
  /// the text color.
  static void _addCalloutLike(
    PdfEditor e,
    int page,
    ({
      PdfRect box,
      List<PdfCalloutLeader> leaders,
      PdfLineEnding ending,
      PdfCalloutLeaderStyle style,
      List<double>? outlineDash,
      PdfCalloutRegion? region
    }) shape,
    String text, {
    required double fontSize,
    required PdfTextFont font,
    required PdfTextAlign align,
    PdfTextVerticalAlign verticalAlign = PdfTextVerticalAlign.top,
    required int color,
    required int? fillColor,
    required int? borderColor,
    required double borderWidth,
    required double opacity,
    required double lineSpacing,
    required double charSpacing,
    required double horizontalScale,
    required bool underline,
    required int pageRotation,
    String? author,
    String? name,
  }) {
    e.addCallout(
      page,
      shape.box,
      text,
      shape.leaders.first.target,
      attach: shape.leaders.first.attach,
      extraLeaders: shape.leaders.sublist(1),
      fontSize: fontSize,
      font: font,
      align: align,
      verticalAlign: verticalAlign,
      color: color,
      fillColor: fillColor,
      strokeColor: shape.style.color,
      strokeWidth: shape.style.width,
      leaderDash: shape.style.dash,
      outlineColor: (borderColor,),
      outlineWidth: borderWidth,
      outlineDash: shape.outlineDash,
      region: shape.region,
      opacity: opacity,
      ending: shape.ending,
      lineSpacing: lineSpacing,
      charSpacing: charSpacing,
      horizontalScale: horizontalScale,
      underline: underline,
      pageRotation: pageRotation,
      author: author,
      name: name,
    );
  }

  void _rewriteSelected(
    PdfAnnotation annotation,
    String text, {
    PdfTextFont? font,
    double? size,
    PdfTextAlign? align,
    (int?,)? fill,
    (int?,)? border,
    double? borderWidth,
    double? lineSpacing,
    double? charSpacing,
    double? fontWidth,
    bool? underline,
    int? textColor,
  }) {
    if (_selected.isEmpty) return;
    final rewrittenText =
        annotation.subtype == 'FreeText' ? pdfNormalizeLineEndings(text) : text;
    final page = _selected.last.$1;
    // a rotated text box flattens to horizontal under plain remove +
    // re-add (addFreeText/addStamp/addNote bake a horizontal matrix), so
    // re-create it in its un-rotated local frame and re-apply the resting
    // rotation afterwards - the same shape resizeAnnotationLocal uses.
    final rotation = annotation.appearanceRotation;
    final rect = rotation == 0 ? annotation.rect : _localFrameOf(annotation);
    final color = annotation.color;
    final by = annotation.author; // a text edit doesn't change ownership
    final nm = annotation.name; // ... nor identity (sync tracks /NM)
    final callout = _calloutShapeOf(annotation);
    _selected.clear();
    apply(
      (e) {
        e.removeAnnotation(page, annotation);
        switch (annotation.subtype) {
          case 'FreeText' when callout != null:
            final style = _freeTextFontOf(annotation);
            final parsed = annotation.freeTextStyle;
            _addCalloutLike(
              e,
              page,
              callout,
              rewrittenText,
              fontSize: size ?? style.size,
              font: font ?? style.font,
              align: align ?? parsed?.alignment ?? PdfTextAlign.left,
              verticalAlign:
                  parsed?.verticalAlignment ?? PdfTextVerticalAlign.top,
              color: textColor ?? parsed?.color ?? color ?? 0x000000,
              fillColor: fill != null ? fill.$1 : parsed?.fillColor,
              borderColor: border != null ? border.$1 : parsed?.borderColor,
              borderWidth: borderWidth ??
                  (border != null &&
                          border.$1 != null &&
                          (parsed?.borderWidth ?? 0) <= 0
                      ? 1
                      : parsed?.borderWidth ?? 1),
              opacity: annotation.appearanceOpacity,
              lineSpacing: lineSpacing ??
                  parsed?.lineSpacing ??
                  kPdfFreeTextDefaultLineSpacing,
              charSpacing: charSpacing ?? parsed?.charSpacing ?? 0,
              horizontalScale: fontWidth ??
                  parsed?.horizontalScale ??
                  kPdfFreeTextDefaultHorizontalScale,
              underline: underline ?? parsed?.underline ?? false,
              pageRotation: _page(page).rotation,
              author: by,
              name: nm,
            );
          case 'FreeText':
            final style = _freeTextFontOf(annotation);
            // the parsed style carries what /C alone can't: the text color
            // (from /DA) plus any background fill and border; a wrapped
            // [fill]/[border] overrides it (see restyleSelectedText)
            final parsed = annotation.freeTextStyle;
            e.addFreeText(
              page,
              rect,
              rewrittenText,
              fontSize: size ?? style.size,
              font: font ?? style.font,
              // keep the box's own alignment unless this edit changes it
              align: align ?? parsed?.alignment ?? PdfTextAlign.left,
              verticalAlign:
                  parsed?.verticalAlignment ?? PdfTextVerticalAlign.top,
              color: textColor ?? parsed?.color ?? color ?? 0x000000,
              fillColor: fill != null ? fill.$1 : parsed?.fillColor,
              borderColor: border != null ? border.$1 : parsed?.borderColor,
              borderWidth: borderWidth ??
                  (border != null &&
                          border.$1 != null &&
                          (parsed?.borderWidth ?? 0) <= 0
                      ? 1
                      : parsed?.borderWidth ?? 1),
              opacity: annotation.appearanceOpacity,
              // keep the box's own spacing/decoration unless changed
              lineSpacing: lineSpacing ??
                  parsed?.lineSpacing ??
                  kPdfFreeTextDefaultLineSpacing,
              charSpacing: charSpacing ?? parsed?.charSpacing ?? 0,
              horizontalScale: fontWidth ??
                  parsed?.horizontalScale ??
                  kPdfFreeTextDefaultHorizontalScale,
              underline: underline ?? parsed?.underline ?? false,
              pageRotation: _page(page).rotation,
              author: by,
              name: nm,
            );
          case 'Stamp':
            e.addStamp(
              page,
              rect,
              rewrittenText,
              color: color ?? 0xC03030,
              pageRotation: _page(page).rotation,
              author: by,
              name: nm,
            );
          default: // 'Text'
            e.addNote(
              page,
              rect.left,
              rect.top,
              rewrittenText,
              color: color ?? 0xFFD100,
              pageRotation: _page(page).rotation,
              author: by,
              name: nm,
            );
        }
        // spin the freshly horizontal box back onto the resting rotation:
        // the just-added annotation is the last /Annots entry
        if (rotation != 0) {
          final added = _document.page(page).annotations;
          if (added.isNotEmpty) {
            e.rotateAnnotation(page, added.last, rotation * 180 / math.pi);
          }
        }
      },
    );
    // the rewritten annotation lands in the last /Annots slot - keep it
    // selected so consecutive restyles (a settings popup) stay anchored
    final annotations = _page(page).annotations;
    if (annotations.isNotEmpty) {
      _selected
        ..clear()
        ..add((page, annotations.length - 1));
      notifyListeners();
    }
  }

  bool _rewriteSelectedRich(
    PdfAnnotation annotation,
    List<PdfFreeTextRun> runs, {
    double? lineSpacing,
    double? charSpacing,
    double? fontWidth,
    PdfTextAlign? align,
  }) {
    if (_selected.isEmpty || annotation.subtype != 'FreeText') return false;
    final page = _selected.last.$1;
    final rotation = annotation.appearanceRotation;
    final rect = rotation == 0 ? annotation.rect : _localFrameOf(annotation);
    final by = annotation.author;
    final nm = annotation.name;
    final parsed = annotation.freeTextStyle;
    final callout = _calloutShapeOf(annotation);
    _selected.clear();
    final changed = apply(
      (e) {
        e.removeAnnotation(page, annotation);
        if (callout != null && runs.isNotEmpty) {
          // a callout's appearance carries one text style: keep it a callout
          // (its leaders matter more than per-run formatting), styled by the
          // first run
          final first = runs.first;
          _addCalloutLike(
            e,
            page,
            callout,
            runs.map((r) => r.text).join(),
            fontSize: first.fontSize,
            font: first.font,
            align: align ?? parsed?.alignment ?? PdfTextAlign.left,
            verticalAlign:
                parsed?.verticalAlignment ?? PdfTextVerticalAlign.top,
            color: first.color,
            fillColor: parsed?.fillColor,
            borderColor: parsed?.borderColor,
            borderWidth: parsed?.borderWidth ?? 1,
            opacity: annotation.appearanceOpacity,
            lineSpacing: lineSpacing ??
                parsed?.lineSpacing ??
                kPdfFreeTextDefaultLineSpacing,
            charSpacing: charSpacing ?? parsed?.charSpacing ?? 0,
            horizontalScale: fontWidth ??
                parsed?.horizontalScale ??
                kPdfFreeTextDefaultHorizontalScale,
            underline: first.underline || (parsed?.underline ?? false),
            pageRotation: _page(page).rotation,
            author: by,
            name: nm,
          );
          return;
        }
        e.addFreeTextRich(
          page,
          rect,
          runs,
          align: align ?? parsed?.alignment ?? PdfTextAlign.left,
          verticalAlign: parsed?.verticalAlignment ?? PdfTextVerticalAlign.top,
          fillColor: parsed?.fillColor,
          borderColor: parsed?.borderColor,
          borderWidth: parsed?.borderWidth ?? 1,
          opacity: annotation.appearanceOpacity,
          lineSpacing: lineSpacing ??
              parsed?.lineSpacing ??
              kPdfFreeTextDefaultLineSpacing,
          charSpacing: charSpacing ?? parsed?.charSpacing ?? 0,
          horizontalScale: fontWidth ??
              parsed?.horizontalScale ??
              kPdfFreeTextDefaultHorizontalScale,
          pageRotation: _page(page).rotation,
          author: by,
          name: nm,
        );
        if (rotation != 0) {
          final added = _document.page(page).annotations;
          if (added.isNotEmpty) {
            e.rotateAnnotation(page, added.last, rotation * 180 / math.pi);
          }
        }
      },
    );
    final annotations = _page(page).annotations;
    if (annotations.isNotEmpty) {
      _selected
        ..clear()
        ..add((page, annotations.length - 1));
      notifyListeners();
    }
    return changed;
  }

  /// The un-rotated local box of a rotated [annotation]: its appearance
  /// quad's edge lengths about the quad center - the frame the text is
  /// re-created in before [PdfEditor.rotateAnnotation] spins it back.
  static PdfRect _localFrameOf(PdfAnnotation annotation) {
    final quad = annotation.appearanceQuad!;
    final (llx, lly) = quad[0];
    final (lrx, lry) = quad[1];
    final (urx, ury) = quad[2];
    final (ulx, uly) = quad[3];
    final cx = (llx + urx) / 2, cy = (lly + ury) / 2;
    final w = math.sqrt((lrx - llx) * (lrx - llx) + (lry - lly) * (lry - lly));
    final h = math.sqrt((ulx - llx) * (ulx - llx) + (uly - lly) * (uly - lly));
    return PdfRect(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2);
  }

  // ---------------------------------------------------------------------
  // content elements

  /// Parsed page elements, cached per page for the current revision.
  final Map<int, PdfPageElements> _elements = {};

  /// (pageIndex, element id) of the selected content element. Element ids
  /// only mean anything within one revision, so any edit clears this.
  (int page, int id)? _selectedElement;

  void _invalidateElements() {
    _localScaleKey = null;
    _elements.clear();
    _pageCache.clear();
    _annotationGroupCache.clear();
    _selectedElement = null;
    _form = null;
    _formResolved = false;
    _checkMarkCount = null;
  }

  /// The content elements of [pageIndex] at the current revision.
  PdfPageElements elementsOn(int pageIndex) => _elements.putIfAbsent(
        pageIndex,
        () => PdfPageElements.of(_document, pageIndex),
      );

  /// The selected content element, or null.
  PdfContentElement? get selectedElement {
    final selected = _selectedElement;
    if (selected == null) return null;
    final elements = elementsOn(selected.$1).elements;
    return selected.$2 < elements.length ? elements[selected.$2] : null;
  }

  /// The page the selected content element lives on.
  int? get selectedElementPage =>
      selectedElement == null ? null : _selectedElement!.$1;

  /// Whether the selected element is a text run whose characters the
  /// controller can rewrite.
  bool get canEditSelectedElementText =>
      selectedElement?.kind == PdfElementKind.text &&
      (selectedElement?.text?.isNotEmpty ?? false);

  /// The text elements that together draw the word the selected content
  /// element belongs to, in content order. Usually just the element itself;
  /// a page that draws a word as several show operators - one per glyph is
  /// common in generated PDFs - yields all of them, so a tap on one letter
  /// still edits the whole word. Empty when no text element is selected.
  List<PdfContentElement> get selectedElementWord {
    final selected = _selectedElement;
    final element = selectedElement;
    if (selected == null || element == null || !canEditSelectedElementText) {
      return const [];
    }
    return _textWordAround(elementsOn(selected.$1).elements, element);
  }

  /// The text the content tool's text edits start from: the whole
  /// [selectedElementWord], or null when no text element is selected.
  String? get selectedElementEditText {
    final word = selectedElementWord;
    return word.isEmpty ? null : word.map((e) => e.text!).join();
  }

  /// The page-space box of [selectedElementWord] when it spans more than the
  /// selected element - painted so the user sees what a text edit covers.
  PdfRect? get selectedElementWordBounds {
    final word = selectedElementWord;
    if (word.length < 2) return null;
    PdfRect? box;
    for (final element in word) {
      final b = element.bounds;
      if (b == null) continue;
      box = box == null
          ? b
          : PdfRect(math.min(box.left, b.left), math.min(box.bottom, b.bottom),
              math.max(box.right, b.right), math.max(box.top, b.top));
    }
    return box;
  }

  /// Resolves a viewer text selection to the one editable page-content text
  /// element underneath all of its [rects]. Returns null for multi-run text,
  /// text inside a Form XObject, or ambiguous overlapping text layers.
  ///
  /// Keeping this conservative lets the selection menu promise that an edit
  /// changes exactly the occurrence the user selected. Broader paragraph and
  /// Form-XObject edits continue to use their dedicated content workflows.
  PdfContentElement? textElementForSelection(
    int pageIndex,
    List<PdfRect> rects,
    String text,
  ) {
    if (text.isEmpty || rects.isEmpty || text.contains('\n')) return null;
    final candidates = elementsOn(pageIndex).elements.where((element) {
      final bounds = element.bounds;
      final elementText = element.text;
      if (element.kind != PdfElementKind.text ||
          bounds == null ||
          elementText == null) {
        return false;
      }
      final occurrence = elementText.indexOf(text);
      if (occurrence < 0 ||
          elementText.indexOf(text, occurrence + text.length) >= 0) {
        return false;
      }
      return rects.every((rect) {
        final overlap = bounds.intersect(rect);
        return overlap.width > 0 && overlap.height > 0;
      });
    }).toList(growable: false);
    return candidates.length == 1 ? candidates.single : null;
  }

  /// Resolves a single-line viewer text selection to the page-content text
  /// it covers, as one `(element, find)` part per show operator: the
  /// [textElementForSelection] run when one run holds it all, otherwise the
  /// consecutive runs the selected word or phrase is split across (a page
  /// that draws text a glyph or a fragment at a time). Each part's `find` is
  /// the slice of the selection that element draws. Whitespace in [text]
  /// may be absent from the runs - such pages usually space words by
  /// positioning, not by a space glyph.
  ///
  /// Returns null when the selection cannot be pinned to exactly one
  /// stretch of runs, or a slice occurs twice in its run - the same
  /// conservative promise as [textElementForSelection]: an edit changes the
  /// text the user selected or nothing.
  List<PdfContentTextPart>? textPartsForSelection(
    int pageIndex,
    List<PdfRect> rects,
    String text,
  ) {
    final single = textElementForSelection(pageIndex, rects, text);
    if (single != null) return [(element: single, find: text)];
    if (text.trim().isEmpty || rects.isEmpty || text.contains('\n')) {
      return null;
    }
    final touched = [
      for (final element in elementsOn(pageIndex).elements)
        if (element.kind == PdfElementKind.text &&
            (element.text?.isNotEmpty ?? false) &&
            element.bounds != null &&
            rects.any((rect) {
              final overlap = element.bounds!.intersect(rect);
              return overlap.width > 0 && overlap.height > 0;
            }))
          element,
    ];
    if (touched.length < 2 || touched.length > _maxSelectionParts) return null;
    final joined = StringBuffer();
    final owner = <int>[];
    for (var i = 0; i < touched.length; i++) {
      final t = touched[i].text!;
      joined.write(t);
      owner.addAll(List.filled(t.length, i));
    }
    final haystack = joined.toString();
    (int, int)? match;
    for (var start = 0; start < haystack.length; start++) {
      final end = _alignSelection(haystack, start, text);
      if (end == null) continue;
      if (match != null) return null; // ambiguous
      match = (start, end);
    }
    if (match == null) return null;
    final parts = <PdfContentTextPart>[];
    var from = match.$1;
    while (from < match.$2) {
      var to = from;
      while (to < match.$2 && owner[to] == owner[from]) {
        to++;
      }
      final element = touched[owner[from]];
      final find = haystack.substring(from, to);
      final t = element.text!;
      if (t.indexOf(find) != t.lastIndexOf(find)) return null;
      parts.add((element: element, find: find));
      from = to;
    }
    return parts;
  }

  static const int _maxSelectionParts = 256;

  /// Where [text] ends when laid over [haystack] from [start], or null when it
  /// doesn't fit there. A space in [text] may be missing from [haystack]
  /// (word gaps drawn by positioning); every other character must match.
  static int? _alignSelection(String haystack, int start, String text) {
    var i = start;
    var j = 0;
    while (j < text.length) {
      if (i < haystack.length && haystack.codeUnitAt(i) == text.codeUnitAt(j)) {
        i++;
        j++;
      } else if (i > start && _isSpaceUnit(text.codeUnitAt(j))) {
        j++;
      } else {
        return null;
      }
    }
    return i > start ? i : null;
  }

  static bool _isSpaceUnit(int unit) =>
      unit == 0x20 || unit == 0x09 || unit == 0xA0;

  /// Replaces the text [parts] (from [textPartsForSelection] or
  /// [selectedElementWord], all on [pageIndex] and from the current
  /// revision's elements) with [replace] as one undoable edit: the first part
  /// takes the whole replacement, styled with [style], and the rest of the
  /// parts are removed. Following text holds its position, as with any
  /// in-line replacement. Returns how many runs changed - 0 when the first
  /// run's font cannot draw [replace], in which case nothing is touched.
  int replaceTextInParts(
    int pageIndex,
    List<PdfContentTextPart> parts,
    String replace, {
    PdfTextStyle? style,
    List<PdfEmbeddedFont> fallbackFonts = const [],
  }) {
    if (parts.isEmpty) return 0;
    final snapshot = elementsOn(pageIndex);
    for (final part in parts) {
      final id = part.element.id;
      if (id < 0 ||
          id >= snapshot.elements.length ||
          !identical(snapshot.elements[id], part.element)) {
        return 0;
      }
    }
    var count = 0;
    apply((editor) {
      final first = parts.first;
      // read before the edit: rewriting a run can splice the snapshot's own
      // operation list in place
      final opsBefore = snapshot.operations.length;
      count = editor.replaceElementText(
        snapshot,
        first.element,
        first.find,
        replace,
        fallbackFonts: fallbackFonts,
        style: style,
      );
      if (count == 0 || parts.length == 1) return;
      // The rewrite of the first run may change how many operations it
      // takes; everything after it shifts by that much. Remove the other
      // slices last-first, so each removal leaves the ranges of the ones
      // still to come untouched.
      final after = PdfPageElements.of(editor.document, pageIndex);
      final shift = after.operations.length - opsBefore;
      final byStart = {
        for (final element in after.elements)
          if (element.kind == PdfElementKind.text) element.start: element,
      };
      for (final part in parts.skip(1).toList().reversed) {
        final moved = byStart[part.element.start + shift];
        if (moved == null || moved.text != part.element.text) continue;
        count += editor.replaceElementText(after, moved, part.find, '');
      }
    });
    return count;
  }

  /// Whether [element]'s current font can accept rich style overrides.
  /// Composite text requires Identity-H and a ToUnicode mapping so the
  /// formatter can preserve the unselected surrounding glyphs.
  bool canStyleContentText(int pageIndex, PdfContentElement element) {
    if (element.kind != PdfElementKind.text) return false;
    final name = element.resourceName;
    if (name == null) return true;
    final cos = _document.cos;
    final fonts = cos.resolve(pageAt(pageIndex).resources['Font']);
    if (fonts is! CosDictionary) return true;
    final font = cos.resolve(fonts[name]);
    if (font is! CosDictionary) return true;
    final subtype = cos.resolve(font['Subtype']);
    if (subtype is! CosName || subtype.value != 'Type0') return true;
    final encoding = cos.resolve(font['Encoding']);
    return encoding is CosName &&
        encoding.value == 'Identity-H' &&
        cos.resolve(font['ToUnicode']) is CosStream;
  }

  /// Whether the selected element is an image-like content draw that can be
  /// removed from the page stream and replaced by an image stamp in the same
  /// bounds.
  bool get canReplaceSelectedElementImage {
    return _isReplaceableImageElement(selectedElement);
  }

  /// Whether the selected content element can be exported as a PNG image.
  bool get canExportSelectedElementImage {
    return _isReplaceableImageElement(selectedElement);
  }

  bool _isReplaceableImageElement(PdfContentElement? element) {
    return element?.bounds != null &&
        (element?.kind == PdfElementKind.image ||
            element?.kind == PdfElementKind.inlineImage);
  }

  /// Selects the topmost content element whose bounds contain ([x], [y])
  /// on [pageIndex]; clears the selection when nothing is hit. Bounds are
  /// approximate (see [PdfContentElement.bounds]).
  bool selectElementAt(int pageIndex, double x, double y) {
    final hits = elementsOn(pageIndex).elementsAt(x, y);
    if (hits.isEmpty) {
      clearElementSelection();
      return false;
    }
    final hit = (pageIndex, hits.first.id);
    if (_selectedElement != hit) {
      _selectedElement = hit;
      notifyListeners();
    }
    return true;
  }

  void clearElementSelection() {
    if (_selectedElement == null) return;
    _selectedElement = null;
    notifyListeners();
  }

  /// Erases bounded page graphics inside [rect], clipping crossing vectors
  /// and images at the boundary. Text glyphs are deleted when their centres
  /// fall inside it.
  /// Unbounded elements are left alone because there is no reliable hit box
  /// for a region delete. Returns the number of elements affected.
  int deleteElementsInRect(int pageIndex, PdfRect rect) {
    final elements = elementsOn(pageIndex);
    var count = 0;
    apply((e) => count = e.deleteElementsInRect(elements, rect),
        pages: [pageIndex]);
    return count;
  }

  /// Erases bounded page graphics inside the closed [polygon] (page space),
  /// like [deleteElementsInRect]. Graphics
  /// crossing its boundary retain their outside portions.
  /// Text runs are sliced to the glyphs whose centres land inside it. Returns
  /// the number of elements affected; a degenerate polygon is a no-op.
  int deleteElementsInPolygon(int pageIndex, List<(double, double)> polygon) {
    if (polygon.length < 3) return 0;
    final elements = elementsOn(pageIndex);
    var count = 0;
    // A no-op edit leaves the editor unchanged, so apply() adds no revision.
    apply((e) => count = e.deleteElementsInPolygon(elements, polygon),
        pages: [pageIndex]);
    return count;
  }

  /// Deletes the selected content element from its page's content stream.
  void deleteSelectedElement() {
    final selected = _selectedElement;
    final element = selectedElement;
    if (selected == null || element == null) return;
    apply(
      (e) => e.deleteElements(elementsOn(selected.$1), [element.id]),
    );
  }

  /// Whether the selected content element can be repositioned on the page.
  ///
  /// Everything the content tool can select moves except a path that also
  /// establishes a clip and text drawn at size 0 - see
  /// [PdfContentEditing.moveElements].
  bool get canMoveSelectedElement {
    final selected = _selectedElement;
    final element = selectedElement;
    if (selected == null || element == null) return false;
    if (element.ctm.inverted() == null) return false;
    if (element.kind == PdfElementKind.text) {
      final placement = element.textPlacement;
      return placement != null && placement.fontSize > 0;
    }
    final operations = elementsOn(selected.$1).operations;
    for (var i = element.start; i < element.end; i++) {
      final operator = operations[i].operator;
      if (operator == 'W' || operator == 'W*') return false;
    }
    return true;
  }

  /// Shifts the selected content element by [dx], [dy] page points and
  /// keeps it selected. Returns whether the page changed.
  ///
  /// This repositions the drawing itself - a text run, a logo, a placed
  /// image, a filled path - not an annotation on top of it. The element
  /// survives the rewrite with its id intact (the splices are transform
  /// operators, not drawings), so the selection can carry straight over into
  /// the next drag.
  bool moveSelectedElement(double dx, double dy) {
    final selected = _selectedElement;
    final element = selectedElement;
    if (selected == null || element == null) return false;
    if (!canMoveSelectedElement) return false;
    // A drawing dragged off the paper is lost: the renderer's page clip
    // hides it, and unlike an annotation nothing reaches past the edge to
    // pick it up again ([PdfEditingReach] works on the annotation
    // selection, and hit-testing an element needs bounds under the
    // pointer). So a same-page move that ends outside every page parks the
    // element at this page's edge with a strip still on the paper, rather
    // than committing it out of sight. A drop resolved onto a different page
    // takes the dedicated [moveSelectedElementToPage] path instead.
    final bounds = element.bounds;
    if (bounds != null) {
      (dx, dy) = pdfTetheredDelta(bounds, dx, dy, _page(selected.$1).cropBox);
      if (dx == 0 && dy == 0) return false;
    }
    var moved = 0;
    final changed = apply((e) => moved = e.moveElements(
          elementsOn(selected.$1),
          [element.id],
          dx: dx,
          dy: dy,
        ));
    if (!changed || moved == 0) return false;
    // the rewrite splices only transform operators, so paint order - and
    // with it every element id - is exactly what it was
    _selectedElement = selected;
    notifyListeners();
    return true;
  }

  /// Re-homes the selected page-content element onto [targetPage].
  ///
  /// [sourceX], [sourceY] are the point where the drag started in the source
  /// page's user space; [targetX], [targetY] are the drop point in the target
  /// page's user space. Mapping the two anchors through each page's /Rotate
  /// keeps the drawing under the pointer and preserves its displayed
  /// orientation even when the pages have different rotations.
  ///
  /// The element's original content operators and resources move to the
  /// target page, so text remains editable text and images remain replaceable
  /// images. One revision; the moved element stays selected. A same-page
  /// target falls back to [moveSelectedElement].
  bool moveSelectedElementToPage(
    int targetPage, {
    required double sourceX,
    required double sourceY,
    required double targetX,
    required double targetY,
  }) {
    if (targetPage < 0 || targetPage >= _document.pageCount) return false;
    final selected = _selectedElement;
    final element = selectedElement;
    if (selected == null || element == null || !canMoveSelectedElement) {
      return false;
    }
    if (selected.$1 == targetPage) {
      return moveSelectedElement(targetX - sourceX, targetY - sourceY);
    }

    final transform = _elementPageTransform(
      selected.$1,
      targetPage,
      sourceX: sourceX,
      sourceY: sourceY,
      targetX: targetX,
      targetY: targetY,
    );
    final elements = elementsOn(selected.$1);
    var moved = 0;
    final changed = apply(
      (editor) => moved = editor.moveElementsToPage(
        elements,
        [element.id],
        targetPage,
        transform: transform,
      ),
    );
    if (!changed || moved == 0) return false;
    final targetElements = elementsOn(targetPage).elements;
    if (targetElements.isEmpty) return true;
    // The moved operators append to the target page, so their one drawing is
    // the last content element there. Keep it live for a follow-up nudge,
    // retype, image replacement, or another drag.
    _selectedElement = (targetPage, targetElements.length - 1);
    notifyListeners();
    return true;
  }

  /// Source page user space -> target page user space, preserving the
  /// direction the drawing has on screen and pinning the drag anchors.
  PdfMatrix _elementPageTransform(
    int sourcePage,
    int targetPage, {
    required double sourceX,
    required double sourceY,
    required double targetX,
    required double targetY,
  }) {
    PdfPageGeometry geometry(int pageIndex) {
      final page = _page(pageIndex);
      return PdfPageGeometry(
        cropBox: page.cropBox,
        rotation: page.rotation,
        viewSize: ui.Size(
          _visualPageWidth(pageIndex),
          _visualPageHeight(pageIndex),
        ),
      );
    }

    final source = geometry(sourcePage);
    final target = geometry(targetPage);
    final sourceAnchor = source.toViewOffset(sourceX, sourceY);
    final targetAnchor = target.toViewOffset(targetX, targetY);
    (double, double) map(double x, double y) {
      final displayed = source.toViewOffset(x, y) - sourceAnchor + targetAnchor;
      return target.toPagePoint(displayed);
    }

    final origin = map(0, 0);
    final xAxis = map(1, 0);
    final yAxis = map(0, 1);
    return PdfMatrix(
      xAxis.$1 - origin.$1,
      xAxis.$2 - origin.$2,
      yAxis.$1 - origin.$1,
      yAxis.$2 - origin.$2,
      origin.$1,
      origin.$2,
    );
  }

  /// Rewrites the selected text element's characters to [text] and
  /// returns how many text runs changed.
  ///
  /// Built on [PdfEditor.replaceElementText], so the rewrite lands on the
  /// occurrence the user selected and nowhere else - a page whose header and
  /// footer both read "Date:" keeps the one that was not selected. Matches do
  /// not cross a line break, and replacements are re-measured so the rest of
  /// the line keeps its position. Composite (/Type0) text is handled;
  /// [fallbackFonts] (the bundled DejaVu trio, see `loadFallbackFonts`) draw
  /// any character the document's own font can't, so typing outside its
  /// subset still works.
  int replaceSelectedElementText(
    String text, {
    List<PdfEmbeddedFont> fallbackFonts = const [],
  }) =>
      _replaceSelectedElementText(text, null, fallbackFonts);

  /// Like [replaceSelectedElementText] but restyles the replacement with
  /// [style] (fill colour, size, bold, italic).
  ///
  /// Styling lands on simple-font and supported Identity-H composite runs.
  /// Returns how many runs changed.
  int replaceStyledSelectedElementText(
    String text,
    PdfTextStyle style, {
    List<PdfEmbeddedFont> fallbackFonts = const [],
  }) =>
      _replaceSelectedElementText(text, style, fallbackFonts);

  int _replaceSelectedElementText(
    String text,
    PdfTextStyle? style,
    List<PdfEmbeddedFont> fallbackFonts,
  ) {
    final selected = _selectedElement;
    final element = selectedElement;
    if (selected == null || element == null || !canEditSelectedElementText) {
      return 0;
    }
    final elements = elementsOn(selected.$1);
    // [selectedElement] resolves through this same snapshot, so the element
    // is current; guard anyway rather than throw if that ever changes.
    if (element.id >= elements.elements.length ||
        !identical(elements.elements[element.id], element)) {
      return 0;
    }
    final word = _textWordAround(elements.elements, element);
    return replaceTextInParts(
      selected.$1,
      [for (final e in word) (element: e, find: e.text!)],
      text,
      style: style,
      fallbackFonts: fallbackFonts,
    );
  }

  /// Rewrites [find] only inside [element], the occurrence resolved from a
  /// viewer text selection. Returns zero if the selection became stale while
  /// a prompt was open or if the PDF font cannot safely draw [text].
  int replaceTextInElement(
    int pageIndex,
    PdfContentElement element,
    String find,
    String text,
    PdfTextStyle style, {
    List<PdfEmbeddedFont> fallbackFonts = const [],
  }) {
    final elements = elementsOn(pageIndex);
    if (element.id < 0 ||
        element.id >= elements.elements.length ||
        !identical(elements.elements[element.id], element)) {
      return 0;
    }
    var count = 0;
    apply(
      (editor) => count = editor.replaceElementText(
        elements,
        element,
        find,
        text,
        fallbackFonts: fallbackFonts,
        style: style,
      ),
    );
    return count;
  }

  /// Replaces one search hit - the occurrence of [find] covered by [rects] on
  /// [pageIndex] - with [replace], leaving identical text elsewhere alone.
  ///
  /// Backs the search panel's single "Replace". Returns the number of runs
  /// rewritten, which is 0 when the hit cannot be pinned to one stretch of
  /// content runs (a hit inside a Form XObject, overlapping text layers) or
  /// when the run's font cannot draw [replace] - the same conservative gate
  /// [textPartsForSelection] applies to the
  /// selection menu, so a replace either lands on the hit the user is looking
  /// at or does nothing at all.
  int replaceMatchText(
    int pageIndex,
    List<PdfRect> rects,
    String find,
    String replace, {
    List<PdfEmbeddedFont> fallbackFonts = const [],
  }) {
    final parts = textPartsForSelection(pageIndex, rects, find);
    if (parts == null) return 0;
    return replaceTextInParts(
      pageIndex,
      parts,
      replace,
      fallbackFonts: fallbackFonts,
    );
  }

  /// Replaces every occurrence of [find] with [replace] across [pages], as
  /// one undoable edit.
  ///
  /// Backs the search panel's "Replace all". Unlike [replaceMatchText] this
  /// is deliberately page-wide: the user asked for every hit. Returns the
  /// number of runs rewritten across all of [pages].
  int replaceTextOnPages(
    Iterable<int> pages,
    String find,
    String replace, {
    List<PdfEmbeddedFont> fallbackFonts = const [],
  }) {
    if (find.isEmpty) return 0;
    final targets = pages.toSet().toList()..sort();
    if (targets.isEmpty) return 0;
    var count = 0;
    apply((editor) {
      for (final page in targets) {
        count += editor.replaceText(
          page,
          find,
          replace,
          fallbackFonts: fallbackFonts,
        );
      }
    });
    return count;
  }

  /// Replaces the selected page-content image with [imageBytes] (PNG or JPEG).
  ///
  /// The original image draw is removed from the content stream and the new
  /// image is inserted as a stamp annotation fitted into the same page-space
  /// bounds. This keeps the replacement movable/resizable while ensuring the
  /// old baked-in image is not left underneath it. Returns false when the
  /// selection is not a replaceable image or [imageBytes] cannot be decoded.
  bool replaceSelectedElementImage(Uint8List imageBytes) {
    final selected = _selectedElement;
    final element = selectedElement;
    final bounds = element?.bounds;
    if (selected == null ||
        element == null ||
        bounds == null ||
        !_isReplaceableImageElement(element) ||
        bounds.width <= 0 ||
        bounds.height <= 0) {
      return false;
    }
    final PdfEmbeddableImage image;
    try {
      image = PdfEmbeddableImage.decode(imageBytes);
    } catch (_) {
      return false;
    }
    return _replaceElementImage(selected, element, bounds, image);
  }

  /// Async counterpart to [replaceSelectedElementImage]. The built-in toolbar
  /// uses this so large PNG replacement does its decode/compress work off the
  /// UI isolate before the PDF revision is committed.
  Future<bool> replaceSelectedElementImageAsync(Uint8List imageBytes) async {
    final selected = _selectedElement;
    final element = selectedElement;
    final bounds = element?.bounds;
    if (selected == null ||
        element == null ||
        bounds == null ||
        !_isReplaceableImageElement(element) ||
        bounds.width <= 0 ||
        bounds.height <= 0) {
      return false;
    }
    final image = await _decodeEmbeddableImageAsync(imageBytes);
    if (image == null || _selectedElement != selected) return false;
    final current = selectedElement;
    final currentBounds = current?.bounds;
    if (current == null ||
        currentBounds == null ||
        current.id != element.id ||
        !_isReplaceableImageElement(current) ||
        currentBounds.width <= 0 ||
        currentBounds.height <= 0) {
      return false;
    }
    return _replaceElementImage(selected, current, currentBounds, image);
  }

  bool _replaceElementImage(
    (int page, int id) selected,
    PdfContentElement element,
    PdfRect bounds,
    PdfEmbeddableImage image,
  ) {
    final aspect = image.height == 0 ? 1.0 : image.width / image.height;
    var (width: w, height: h) = _visualSizeOfPageRect(selected.$1, bounds);
    if (w / h > aspect) {
      w = h * aspect;
    } else {
      h = w / aspect;
    }
    final cx = (bounds.left + bounds.right) / 2;
    final cy = (bounds.bottom + bounds.top) / 2;
    final elements = elementsOn(selected.$1);
    return apply(
      (e) => e
        ..deleteElements(elements, [element.id])
        ..addImageStamp(
          selected.$1,
          _pageRectForVisualSize(selected.$1, cx, cy, width: w, height: h),
          image,
          opacity: preferences.opacity,
          pageRotation: _page(selected.$1).rotation,
          author: preferences.author,
        ),
    );
  }

  /// Renders the selected page-content image element to a standalone PNG.
  ///
  /// This exports the selected element's page bounds as they render in the
  /// document. Image pixels are sampled from the clean page content only:
  /// annotations are omitted. Returns null when the current selection is not an
  /// image-like content element or the crop is degenerate.
  Future<PdfSelectedContentImage?> exportSelectedElementImage({
    double dpi = 150,
    Color pageColor = const Color(0xFFFFFFFF),
  }) async {
    if (dpi <= 0) throw ArgumentError.value(dpi, 'dpi', 'must be positive');
    final selected = _selectedElement;
    final element = selectedElement;
    final bounds = element?.bounds;
    if (selected == null ||
        element == null ||
        bounds == null ||
        !_isReplaceableImageElement(element) ||
        bounds.width <= 0 ||
        bounds.height <= 0) {
      return null;
    }

    final revisionAtStart = _revisionId;
    final page = _page(selected.$1);
    final size = PdfPageRenderer.pageSize(page, rotation: page.rotation);
    final geometry = PdfPageGeometry(
      cropBox: page.cropBox,
      rotation: page.rotation,
      viewSize: size,
    );
    final pageRegion = Offset.zero & size;
    final region = geometry.toViewRect(bounds).intersect(pageRegion);
    if (region.width <= 0 || region.height <= 0) return null;

    final nativeRatio = _nativeImagePixelRatio(element, region);
    final requestedRatio = math.max(dpi / 72, nativeRatio);
    final maxSideRatio = 8192 / math.max(region.width, region.height);
    final pixelRatio =
        requestedRatio.clamp(1.0, math.max(1.0, maxSideRatio)).toDouble();

    final picture = await PdfPageRenderer.renderPicture(
      page,
      pageColor: pageColor,
      annotations: false,
      rotation: page.rotation,
      devicePixelRatio: pixelRatio,
    );
    ui.Image? image;
    try {
      image = await PdfPageRenderer.rasterizeRegion(
        picture,
        region,
        pixelRatio,
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null ||
          revisionAtStart != _revisionId ||
          _selectedElement != selected) {
        return null;
      }
      return PdfSelectedContentImage(
        pageIndex: selected.$1,
        pageRect: bounds,
        pngBytes: Uint8List.fromList(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        ),
      );
    } finally {
      image?.dispose();
      picture.dispose();
    }
  }

  double _nativeImagePixelRatio(PdfContentElement element, Rect region) {
    final width = element.imageWidth;
    final height = element.imageHeight;
    if (width == null || height == null || width <= 0 || height <= 0) {
      return 1;
    }
    return math.max(width / region.width, height / region.height);
  }

  /// Edits the selected text element and re-flows its whole paragraph via
  /// [PdfEditor.reflowText]: when the replacement changes the paragraph's
  /// line count, the paragraph re-wraps at its right margin and the lines
  /// that follow it cascade up or down so nothing overlaps.
  ///
  /// Returns true when a paragraph was reflowed, false (nothing changed)
  /// when the selection isn't part of a reflowable paragraph - single
  /// column, left aligned, one font/size, regular leading (see
  /// [PdfParagraphReflow]); the caller can fall back to
  /// [replaceSelectedElementText] for an in-line correction.
  bool reflowSelectedElementText(String text) {
    final selected = _selectedElement;
    final element = selectedElement;
    if (selected == null || element == null || !canEditSelectedElementText) {
      return false;
    }
    var reflowed = false;
    apply(
      (e) => reflowed = e.reflowText(selected.$1, element.text!, text),
    );
    return reflowed;
  }

  /// Converts the selected page-content text into a free-text annotation:
  /// the [selectedElementWord] runs are removed from the content stream and
  /// a FreeText box carrying the same characters is placed over where they
  /// drew, as one undoable edit.
  ///
  /// The box keeps the text's apparent size (`Tf` scaled through the text
  /// and transformation matrices), a fill colour read from the content
  /// stream (DeviceGray/RGB/CMYK, black otherwise) and the closest
  /// base-14 family to the run's /BaseFont, with bold/italic recovered from
  /// the name. It is widened when that face measures wider than the
  /// original so the line never wraps. The box is transparent and
  /// borderless, so the page reads the same; the text is now an
  /// annotation the user can move, restyle and retype.
  ///
  /// On success the content selection is cleared, the tool switches to
  /// select and the new annotation is selected. Returns false when nothing
  /// convertible is selected.
  bool convertSelectedElementTextToFreeText() {
    final selected = _selectedElement;
    final element = selectedElement;
    if (selected == null || element == null || !canEditSelectedElementText) {
      return false;
    }
    final pageIndex = selected.$1;
    final elements = elementsOn(pageIndex);
    if (element.id >= elements.elements.length ||
        !identical(elements.elements[element.id], element)) {
      return false;
    }
    final word = _textWordAround(elements.elements, element);
    final text = word.map((e) => e.text ?? '').join().trim();
    if (text.isEmpty) return false;
    PdfRect? bounds;
    for (final e in word) {
      final b = e.bounds;
      if (b == null) continue;
      bounds = bounds == null
          ? b
          : PdfRect(
              math.min(bounds.left, b.left),
              math.min(bounds.bottom, b.bottom),
              math.max(bounds.right, b.right),
              math.max(bounds.top, b.top),
            );
    }
    if (bounds == null) return false;

    final fontSize = _apparentFontSize(element);
    final font = _standardFontFor(pageIndex, element);
    final color = _fillColorBefore(elements.operations, word.first.start);
    final rect = _freeTextRectOver(pageIndex, bounds, text, font, fontSize);

    final page = _page(pageIndex);
    final before = page.annotations.length;
    final converted = apply(
      (e) => e
        ..deleteElements(elements, [for (final w in word) w.id])
        ..addFreeText(
          pageIndex,
          rect,
          text,
          fontSize: fontSize,
          font: font,
          verticalAlign: PdfTextVerticalAlign.center,
          color: color,
          borderWidth: 0,
          pageRotation: page.rotation,
          author: preferences.author,
        ),
    );
    if (!converted) return false;
    _selectedElement = null;
    tool = PdfEditTool.select;
    final total = _page(pageIndex).annotations.length;
    _selected.clear();
    if (total > before) _selected.add((pageIndex, total - 1));
    notifyListeners();
    return true;
  }

  /// The size [element]'s glyphs appear at on the page: `Tf` scaled by the
  /// vertical axis of the text matrix composed with the CTM. Clamped to a
  /// range the free-text controls accept.
  static double _apparentFontSize(PdfContentElement element) {
    final placement = element.textPlacement;
    if (placement == null) return 12;
    final m = placement.matrix.concat(element.ctm);
    final scale = math.sqrt(m.c * m.c + m.d * m.d);
    final size = placement.fontSize.abs() * scale;
    if (!size.isFinite || size <= 0) return 12;
    return ((size * 10).round() / 10).clamp(1.0, 1000.0);
  }

  /// The base-14 face closest to the /BaseFont behind [element]'s /Font
  /// resource: the matching family when the name says so (Arial, Times,
  /// Courier ...), Helvetica otherwise, keeping bold/italic either way.
  PdfStandardFont _standardFontFor(int pageIndex, PdfContentElement element) {
    final resource = element.resourceName;
    var name = resource ?? '';
    if (resource != null) {
      final cos = _document.cos;
      final fonts = cos.resolve(_page(pageIndex).resources['Font']);
      final dict = fonts is CosDictionary ? cos.resolve(fonts[resource]) : null;
      final base = dict is CosDictionary ? cos.resolve(dict['BaseFont']) : null;
      if (base is CosName) name = base.value;
    }
    final known = PdfStandardFont.tryFromName(name);
    if (known != null) return known;
    final n = name.toLowerCase();
    return PdfStandardFont.styled(
      PdfStandardFontFamily.sans,
      bold: n.contains('bold') || n.contains('black') || n.contains('heavy'),
      italic: n.contains('italic') || n.contains('oblique'),
    );
  }

  /// The non-stroking colour in effect at operation [end], following
  /// `q`/`Q` nesting and the device colour operators (`g`, `rg`, `k`, plus
  /// `sc`/`scn` with 1, 3 or 4 numeric operands). Black when unknown.
  static int _fillColorBefore(List<ContentOperation> operations, int end) {
    var color = 0x000000;
    final stack = <int>[];
    int channel(double v) => (v.clamp(0.0, 1.0) * 255).round();
    int? fromComponents(List<double> c) => switch (c.length) {
          1 => channel(c[0]) * 0x010101,
          3 => (channel(c[0]) << 16) | (channel(c[1]) << 8) | channel(c[2]),
          4 => (channel((1 - c[0]) * (1 - c[3])) << 16) |
              (channel((1 - c[1]) * (1 - c[3])) << 8) |
              channel((1 - c[2]) * (1 - c[3])),
          _ => null,
        };
    List<double>? numbers(ContentOperation op) {
      final out = <double>[];
      for (final operand in op.operands) {
        if (operand is CosInteger) {
          out.add(operand.value.toDouble());
        } else if (operand is CosReal) {
          out.add(operand.value);
        } else {
          return null; // a pattern name: not a flat colour
        }
      }
      return out;
    }

    for (var i = 0; i < end && i < operations.length; i++) {
      final op = operations[i];
      switch (op.operator) {
        case 'q':
          stack.add(color);
        case 'Q':
          if (stack.isNotEmpty) color = stack.removeLast();
        case 'g' || 'rg' || 'k' || 'sc' || 'scn':
          final values = numbers(op);
          final next = values == null ? null : fromComponents(values);
          if (next != null) color = next;
      }
    }
    return color;
  }

  /// A page-space box over [bounds] that a FreeText appearance draws [text]
  /// into on one line: padded by the appearance's inset and widened (to the
  /// right as the page is viewed) when [font] measures wider than the
  /// original run.
  PdfRect _freeTextRectOver(
    int pageIndex,
    PdfRect bounds,
    String text,
    PdfTextFont font,
    double fontSize,
  ) {
    const pad = 3.0;
    final page = _page(pageIndex);
    final geometry = PdfPageGeometry(
      cropBox: page.cropBox,
      rotation: page.rotation,
      viewSize: ui.Size(
        _visualPageWidth(pageIndex),
        _visualPageHeight(pageIndex),
      ),
    );
    final view = geometry.toViewRect(bounds);
    final needWidth = font.measure(text, fontSize) + 1;
    final width = math.max(view.width, needWidth) + 2 * pad;
    final lineHeight =
        fontSize * (kPdfFreeTextDefaultLineSpacing + 0.1).clamp(1.2, 2.0);
    final height = math.max(view.height, lineHeight) + 2 * pad;
    final centerY = view.center.dy;
    return geometry.toPageRect(Rect.fromLTRB(
      view.left - pad,
      centerY - height / 2,
      view.left - pad + width,
      centerY + height / 2,
    ));
  }

  // ---------------------------------------------------------------------
  // forms

  PdfAcroForm? _form;
  bool _formResolved = false;

  /// The document's interactive form at the current revision, or null
  /// when it has none. Cached per revision - enumerating fields walks
  /// the whole field tree, and the form tool's hit tests run per
  /// pointer event.
  PdfAcroForm? get acroForm {
    if (!_formResolved) {
      _form = PdfAcroForm.of(_document,
          onFields: _formSecretsPending
              ? _decideFormSecretsOn(opened: _history.cursor == 0)
              : null);
      _formResolved = true;
    }
    return _form;
  }

  /// The topmost visible form-field widget under ([x], [y]) on
  /// [pageIndex], with the hit widget's index within its field - for a
  /// radio group that index says which button was tapped
  /// ([PdfFormField.widgetOnState]). Null when nothing is hit.
  (PdfFormField field, int widgetIndex)? formFieldAt(
    int pageIndex,
    double x,
    double y,
  ) {
    final form = acroForm;
    if (form == null) return null;
    final annotations = _page(pageIndex).annotations;
    // later /Annots entries paint on top, so they win the hit test
    for (var i = annotations.length - 1; i >= 0; i--) {
      final annotation = annotations[i];
      if (annotation.subtype != 'Widget' || annotation.isHidden) continue;
      if (!annotation.rect.contains(x, y)) continue;
      for (final field in form.fields) {
        final widgets = field.widgets;
        for (var w = 0; w < widgets.length; w++) {
          if (identical(widgets[w], annotation.dict)) return (field, w);
        }
      }
    }
    return null;
  }

  /// Every visible form-field widget shown on [pageIndex], paired with
  /// its field and the widget's index within that field (a radio group
  /// has one entry per button, and [PdfFormField.widgetOnState] says
  /// which state each selects). The reader's interactive form layer
  /// places a tap target over each entry's [PdfAnnotation.rect].
  ///
  /// Hidden / no-view widgets are skipped - they don't render, so they
  /// take no taps. Resolved against the per-revision page cache and
  /// [acroForm]; the returned fields die with the next revision.
  List<(PdfFormField field, int widgetIndex, PdfAnnotation widget)>
      formWidgetsOn(int pageIndex) {
    final form = acroForm;
    if (form == null) return const [];
    final annotations = _page(pageIndex).annotations;
    final result = <(PdfFormField, int, PdfAnnotation)>[];
    for (final annotation in annotations) {
      if (annotation.subtype != 'Widget' ||
          annotation.isHidden ||
          annotation.isNoView) {
        continue;
      }
      for (final field in form.fields) {
        final widgets = field.widgets;
        for (var w = 0; w < widgets.length; w++) {
          if (identical(widgets[w], annotation.dict)) {
            result.add((field, w, annotation));
          }
        }
      }
    }
    return result;
  }

  bool _setWithheldPassword(PdfFormField field, String value) {
    final name = field.name;
    value = PdfFormFilling.truncateToMaxLength(value, field.maxLength);
    final current = _history.current.secrets;
    // unchanged - unless the file still carries a /V (a legacy fill) that
    // committing should move out of it
    if ((current[name] ?? '') == value && field.value == null) return false;
    _pendingSecrets = {...current, name: value};
    final bool committed;
    try {
      // always the id the store files under - never null, which would make
      // setPasswordValue hash the *current* revision for a file without /ID
      committed = _fillField(
          name,
          const {PdfFieldType.text},
          (e, f) =>
              e.setPasswordValue(f, value, documentId: _resolveFormSecretId()));
    } finally {
      _pendingSecrets = null;
    }
    if (committed) {
      final store = formSecretStore!;
      final id = formSecretDocumentId!;
      _queueSecretWrite(() => value.isEmpty
          ? store.remove(id, name)
          : store.write(id, name, value));
    }
    return committed;
  }

  /// Shared fill plumbing: resolves the field by [name] (fields die with
  /// every revision, so names are the stable handle), guards type and
  /// read-only, and turns editor complaints into a false return - a UI
  /// tap must never crash on a quirky field.
  bool _fillField(
    String name,
    Set<PdfFieldType> types,
    void Function(PdfEditor e, PdfFormField f) fill,
  ) {
    final field = acroForm?.fieldNamed(name);
    if (field == null || field.isReadOnly || !types.contains(field.type)) {
      return false;
    }
    try {
      return apply(
        (e) {
          final f = e.acroForm?.fieldNamed(name);
          if (f != null) fill(e, f);
        },
      );
    } on ArgumentError {
      return false;
    } on StateError {
      return false;
    }
  }

  /// Sets the text field [name]'s value as user entry, regenerating its
  /// appearance and re-running the form's calculations
  /// ([PdfFormScriptFilling.enterTextValue]): a recognised keystroke or
  /// validate script may normalise the value or refuse it. Returns false
  /// for missing/read-only fields, unchanged values, and refused values -
  /// call [checkFormFieldText] first to learn why a value is refused.
  ///
  /// With a [formSecretStore], a password field's (checked) value goes to
  /// the store and never into the file - see [formSecretStore].
  bool setFormFieldText(String name, String value) {
    final field = acroForm?.fieldNamed(name);
    if (field != null) {
      // keystroke/validate apply to password fields too, before the value
      // is routed anywhere
      final check = field.checkInput(value);
      if (!check.isValid) return false;
      if (field.isPassword && formSecretStore != null) {
        return _setWithheldPassword(field, check.value);
      }
      if ((field.value ?? '') == check.value) return false;
    }
    return _fillField(
        name,
        const {
          PdfFieldType.text,
        },
        (e, f) => e.enterTextValue(f, value));
  }

  /// Checks [value] against the text field [name]'s keystroke and validate
  /// scripts (AFNumber_Keystroke, AFDate_KeystrokeEx, AFRange_Validate, ...)
  /// without editing: the value [setFormFieldText] would store, or the
  /// message to show when it would refuse it. Valid for fields without
  /// recognised scripts and for unknown names.
  PdfFieldInputResult checkFormFieldText(String name, String value) =>
      acroForm?.fieldNamed(name)?.checkInput(value) ??
      PdfFieldInputResult.valid(value);

  /// Toggles the check box [name].
  bool toggleFormCheckBox(String name) => _fillField(
      name,
      const {
        PdfFieldType.checkBox,
      },
      (e, f) => e.setCheckBoxValue(f, !f.isChecked));

  /// Selects [onState] in the radio group [name] (the tapped widget's
  /// [PdfFormField.widgetOnState]).
  bool setFormRadioValue(String name, String onState) {
    final field = acroForm?.fieldNamed(name);
    if (field != null && field.value == onState) return false;
    return _fillField(
        name,
        const {
          PdfFieldType.radioGroup,
        },
        (e, f) => e.setRadioValue(f, onState));
  }

  /// Sets the choice field [name] to [value] (an export or display
  /// value, per [PdfEditor.setChoiceValue]).
  bool setFormChoiceValue(String name, String value) => _fillField(
      name,
      const {
        PdfFieldType.comboBox,
        PdfFieldType.listBox,
      },
      (e, f) => e.setChoiceValue(f, value));

  /// Sets the choice field [name] to every option in [values] (export or
  /// display values, per [PdfEditor.setChoiceValues]) - the multi-select
  /// list box fill. Returns false for missing/read-only fields, a
  /// selection the field can't hold, and an unchanged selection.
  bool setFormChoiceValues(String name, List<String> values) {
    final field = acroForm?.fieldNamed(name);
    if (field != null) {
      final current = field.values.toSet();
      final next = {
        for (final v in values)
          field.options.where((o) => o.$1 == v || o.$2 == v).firstOrNull?.$1 ??
              v,
      };
      if (current.length == next.length && current.containsAll(next)) {
        return false;
      }
    }
    return _fillField(
        name,
        const {
          PdfFieldType.comboBox,
          PdfFieldType.listBox,
        },
        (e, f) => e.setChoiceValues(f, values));
  }

  /// Picks option [export] from the choice field [name]: a multi-select
  /// list box toggles it in or out of the selection, any other choice
  /// field selects it alone. What the editor's option menus call.
  bool pickFormChoiceOption(String name, String export) {
    final field = acroForm?.fieldNamed(name);
    if (field == null || !field.isMultiSelect) {
      return setFormChoiceValue(name, export);
    }
    final current = field.values;
    return setFormChoiceValues(name, [
      for (final v in current)
        if (v != export) v,
      if (!current.contains(export)) export,
    ]);
  }

  /// Fills the push button [name] with [imageBytes] (PNG or JPEG),
  /// aspect-fit - signature and logo fields in template pipelines.
  bool setFormButtonImage(String name, Uint8List imageBytes) {
    final PdfEmbeddableImage image;
    try {
      image = PdfEmbeddableImage.decode(imageBytes);
    } catch (_) {
      return false;
    }
    return _fillField(
        name,
        const {
          PdfFieldType.pushButton,
        },
        (e, f) => e.setButtonImage(f, image));
  }

  /// Async counterpart to [setFormButtonImage]. See [placeImageAsync].
  Future<bool> setFormButtonImageAsync(
    String name,
    Uint8List imageBytes,
  ) async {
    final image = await _decodeEmbeddableImageAsync(imageBytes);
    if (image == null) return false;
    return _fillField(
        name,
        const {
          PdfFieldType.pushButton,
        },
        (e, f) => e.setButtonImage(f, image));
  }

  PdfFormFieldKind _newFormFieldKind = PdfFormFieldKind.text;

  /// The kind of field a form-tool drag on empty page area creates.
  /// Not persisted - each session starts adding text fields.
  PdfFormFieldKind get newFormFieldKind => _newFormFieldKind;

  set newFormFieldKind(PdfFormFieldKind value) {
    if (value == _newFormFieldKind) return;
    _newFormFieldKind = value;
    notifyListeners();
  }

  /// Adds a new [kind] field covering [rect] on [pageIndex], creating
  /// the document's /AcroForm when it has none. The name is generated
  /// ('Field 1', 'Field 2', …); rename it via [renameFormField].
  /// Returns the new field's name, or null when nothing was added.
  ///
  /// A radio group starts with a single button (on-state 'Choice1') -
  /// grow it with [addFormRadioButton]; combo and list boxes start with
  /// no options - fill them with [setFormFieldOptions]; a signature field
  /// is left unsigned for someone to sign later.
  String? addFormField(PdfFormFieldKind kind, int pageIndex, PdfRect rect) {
    var i = 1;
    while (acroForm?.fieldNamed('Field $i') != null) {
      i++;
    }
    final name = 'Field $i';
    final added = apply(
      (e) {
        switch (kind) {
          case PdfFormFieldKind.text:
            e.addTextField(pageIndex, name, rect);
          case PdfFormFieldKind.checkBox:
            e.addCheckBoxField(pageIndex, name, rect);
          case PdfFormFieldKind.pushButton:
            e.addPushButtonField(pageIndex, name, rect);
          case PdfFormFieldKind.radioGroup:
            e.addRadioGroup(pageIndex, name, [(rect, 'Choice1')]);
          case PdfFormFieldKind.comboBox:
            e.addComboBoxField(pageIndex, name, rect, const []);
          case PdfFormFieldKind.listBox:
            e.addListBoxField(pageIndex, name, rect, const []);
          case PdfFormFieldKind.signature:
            e.addSignatureField(pageIndex, name, rect);
        }
      },
    );
    return added ? name : null;
  }

  /// Adds another button to the radio group [name]
  /// ([PdfEditor.addRadioButton]) - by default the same size as the
  /// group's last button, one button-height and a half below it (or
  /// beside it when that would leave the page), with the next free
  /// 'ChoiceN' on-state. Pass [pageIndex]/[rect]/[onState] to place it
  /// exactly. The new button is selected so it can be dragged into place.
  /// Returns its on-state, or null when [name] is not an extensible radio
  /// group.
  String? addFormRadioButton(
    String name, {
    int? pageIndex,
    PdfRect? rect,
    String? onState,
  }) {
    final field = acroForm?.fieldNamed(name);
    if (field == null || field.type != PdfFieldType.radioGroup) return null;
    final last = field.widgets.length - 1;
    final page = pageIndex ?? field.widgetPageIndex(last);
    final anchor = field.widgetRect(last);
    if (page < 0 || (rect == null && anchor == null)) return null;
    final PdfRect target;
    if (rect != null) {
      target = rect;
    } else {
      final a = anchor!;
      final gap = a.height / 2;
      final below =
          PdfRect(a.left, a.bottom - gap - a.height, a.right, a.bottom - gap);
      final pageBox = _page(page).cropBox;
      target = below.bottom >= pageBox.bottom
          ? below
          : PdfRect(a.right + gap, a.bottom, a.right + gap + a.width, a.top);
    }
    final taken = field.onStates.toSet();
    var state = onState;
    if (state == null) {
      var n = field.widgets.length + 1;
      while (taken.contains('Choice$n')) {
        n++;
      }
      state = 'Choice$n';
    }
    final chosen = state;
    try {
      final added = apply((e) {
        final f = e.acroForm?.fieldNamed(name);
        if (f != null) e.addRadioButton(f, page, target, chosen);
      });
      if (!added) return null;
    } on ArgumentError {
      return null;
    } on StateError {
      return null;
    }
    selectFormWidgetAt(
      page,
      (target.left + target.right) / 2,
      (target.bottom + target.top) / 2,
    );
    return chosen;
  }

  /// Replaces the combo or list box [name]'s options with [options]
  /// (export value, display text) pairs, and its Edit ([editable]) and
  /// MultiSelect ([multiSelect]) flags when given
  /// ([PdfEditor.setChoiceOptions]). Returns false when [name] is not a
  /// choice field or nothing changed.
  bool setFormFieldOptions(
    String name,
    List<(String, String)> options, {
    bool? editable,
    bool? multiSelect,
  }) {
    final field = acroForm?.fieldNamed(name);
    if (field == null ||
        (field.type != PdfFieldType.comboBox &&
            field.type != PdfFieldType.listBox)) {
      return false;
    }
    final flags = field.flags;
    final sameOptions = listEquals(field.options, options);
    final sameEditable = editable == null ||
        field.type != PdfFieldType.comboBox ||
        (flags & PdfFormField.editFlag != 0) == editable;
    final sameMulti = multiSelect == null ||
        field.type != PdfFieldType.listBox ||
        (flags & PdfFormField.multiSelectFlag != 0) == multiSelect;
    if (sameOptions && sameEditable && sameMulti) return false;
    try {
      return apply((e) {
        final f = e.acroForm?.fieldNamed(name);
        if (f != null) {
          e.setChoiceOptions(f, options,
              editable: editable, multiSelect: multiSelect);
        }
      });
    } on ArgumentError {
      return false;
    }
  }

  /// Renames the field [name] to [newName]. Returns false when the
  /// field is missing, [newName] is empty, or another field already
  /// carries it.
  bool renameFormField(String name, String newName) {
    if (acroForm?.fieldNamed(name) == null) return false;
    try {
      // a rename changes no page's rendering
      return apply((e) {
        final f = e.acroForm?.fieldNamed(name);
        if (f != null) e.renameField(f, newName);
      });
    } on ArgumentError {
      return false;
    }
  }

  /// Removes the field [name] and its widgets.
  bool removeFormField(String name) {
    if (acroForm?.fieldNamed(name) == null) return false;
    return apply(
      (e) {
        final f = e.acroForm?.fieldNamed(name);
        if (f != null) e.removeField(f);
      },
    );
  }

  /// Rebuilds the field [name] as [kind] at its first widget's place,
  /// keeping the name ([PdfEditor.changeFieldType]). Returns false when
  /// the field is missing, already that kind, or unrebuildable.
  bool changeFormFieldKind(String name, PdfFormFieldKind kind) {
    final field = acroForm?.fieldNamed(name);
    if (field == null) return false;
    final type = kind.fieldType;
    if (field.type == type) return false;
    final reselect = selectedWidgetFieldName == name;
    try {
      final changed = apply(
        (e) {
          final f = e.acroForm?.fieldNamed(name);
          if (f != null) e.changeFieldType(f, type);
        },
      );
      // A conversion removes the old widget and appends a rebuilt one, so
      // its /Annots slot is not a stable selection handle. Follow the field
      // name (which changeFieldType preserves) to keep the contextual
      // toolbar and properties panel anchored on the converted field.
      if (changed && reselect) selectFormFieldByName(name);
      return changed;
    } on ArgumentError {
      return false;
    } on StateError {
      return false;
    }
  }

  /// Flattens the interactive form: bakes every widget's appearance
  /// into its page and removes all fields ([PdfEditor.flattenForm]).
  bool flattenFormFields() => apply((e) => e.flattenForm());

  /// The field types whose text the form-field style controls restyle:
  /// text fields plus choice fields (dropdowns and list boxes), which share
  /// a text field's /DA font, size and colour and its /Q alignment.
  static const _styleableFieldTypes = {
    PdfFieldType.text,
    PdfFieldType.comboBox,
    PdfFieldType.listBox,
  };

  /// The selected styleable field (name + field), or null unless exactly
  /// one such widget is selected - the single-field name handle.
  (String name, PdfFormField field)? get _selectedFormStyleField {
    if (_selected.length != 1) return null;
    final fields = _selectedFormStyleFields;
    return fields.length == 1 ? fields.single : null;
  }

  /// Every distinct text or choice field with a widget in the selection,
  /// primary (most recently selected) first - the targets of the bulk
  /// form-field style controls. Other annotations and other field types in
  /// the selection are skipped; a field with several selected widgets is
  /// listed once.
  List<(String name, PdfFormField field)> get _selectedFormStyleFields {
    final form = acroForm;
    if (form == null || _selected.isEmpty) return const [];
    final seen = <String>{};
    final out = <(String, PdfFormField)>[];
    for (final slot in _selected.reversed) {
      if (_annotationAt(slot)?.subtype != 'Widget') continue;
      final ref = _widgetFieldForSlot(slot);
      if (ref == null || !seen.add(ref.$1)) continue;
      final field = form.fieldNamed(ref.$1);
      if (field == null || !_styleableFieldTypes.contains(field.type)) {
        continue;
      }
      out.add((ref.$1, field));
    }
    return out;
  }

  /// Whether at least one text-field or choice-field (dropdown / list box)
  /// widget is selected, so text styling (font, size, colour, alignment,
  /// auto-size, and for text fields multiline) can be changed via
  /// [setSelectedFormFieldStyle] / [selectedFormFieldStyle]. With several
  /// selected, the edit applies to every selected field.
  bool get canStyleSelectedFormField => _selectedFormStyleFields.isNotEmpty;

  /// The name of the selected text or choice field, or null unless exactly
  /// one is selected - the handle for single-field calls to
  /// [setFormFieldStyle].
  String? get selectedFormFieldName => _selectedFormStyleField?.$1;

  /// The names of every selected text or choice field (see
  /// [canStyleSelectedFormField]), primary first.
  List<String> get selectedFormStyleFieldNames => [
        for (final (name, _) in _selectedFormStyleFields) name,
      ];

  /// The 8.0.0 name of [selectedFormStyleFieldNames], from before choice
  /// fields joined the style targets - it now lists them too.
  @Deprecated('Use selectedFormStyleFieldNames')
  List<String> get selectedFormTextFieldNames => selectedFormStyleFieldNames;

  /// How many form-field widgets are selected - more than one means the
  /// form-field controls act on a group (bulk style and size edits).
  int get selectedFormWidgetCount => _selectedWidgetSlots.length;

  /// The selected slots holding form-field widgets, in selection order.
  List<(int, int)> get _selectedWidgetSlots => [
        for (final slot in _selected)
          if (_annotationAt(slot)?.subtype == 'Widget' &&
              _widgetFieldForSlot(slot) != null)
            slot,
      ];

  /// The field name of the selected form widget of any field type (text,
  /// check box, radio, button, …), or null unless exactly one form widget
  /// is selected - for the properties panel's field-name row.
  String? get selectedWidgetFieldName {
    if (_selected.length != 1 || selectedAnnotation?.subtype != 'Widget') {
      return null;
    }
    return _widgetFieldForSlot(_selected.last)?.$1;
  }

  /// The type of the selected form widget's field, or null unless exactly
  /// one widget belonging to a resolvable field is selected.
  PdfFieldType? get selectedWidgetFieldType {
    final name = selectedWidgetFieldName;
    return name == null ? null : acroForm?.fieldNamed(name)?.type;
  }

  /// Converts the single selected form widget's field to [kind], preserving
  /// its name, first-widget rectangle, and selection. Returns false when no
  /// field widget is selected, it already has that kind, or it cannot be
  /// rebuilt.
  bool changeSelectedFormFieldKind(PdfFormFieldKind kind) {
    final name = selectedWidgetFieldName;
    return name != null && changeFormFieldKind(name, kind);
  }

  /// Selects the field [name]'s first widget (so the style controls and
  /// move/resize act on it) by hit-testing its rectangle's centre. Returns
  /// false when the field or its first widget's page/rect can't be found.
  bool selectFormFieldByName(String name) {
    final field = acroForm?.fieldNamed(name);
    if (field == null) return false;
    final page = field.widgetPageIndex(0);
    final rect = field.widgetRect(0);
    if (page < 0 || rect == null) return false;
    return selectFormWidgetAt(
      page,
      (rect.left + rect.right) / 2,
      (rect.bottom + rect.top) / 2,
    );
  }

  /// The primary selected text or choice field's current style, or null
  /// when none is selected - drives the form-field style controls. With several
  /// selected, compare against [selectedFormFieldStyles] to tell which
  /// properties vary.
  PdfFormFieldStyle? get selectedFormFieldStyle {
    final fields = _selectedFormStyleFields;
    return fields.isEmpty ? null : PdfFormFieldStyle.of(fields.first.$2);
  }

  /// The style of every selected text or choice field, primary first (empty when none
  /// is selected) - so the controls can show "Varies" for mixed values.
  List<PdfFormFieldStyle> get selectedFormFieldStyles => [
        for (final (_, field) in _selectedFormStyleFields)
          PdfFormFieldStyle.of(field),
      ];

  /// Restyles every selected text and choice field at once - the bulk form
  /// of [setFormFieldStyle], committed as one revision (so one undo step).
  /// Read-only fields are skipped, and [multiline] reaches text fields
  /// only. Returns whether anything changed.
  bool setSelectedFormFieldStyle({
    PdfTextFont? font,
    double? fontSize,
    bool? autoSize,
    int? color,
    PdfTextAlign? align,
    bool? multiline,
  }) {
    final names = [
      for (final (name, field) in _selectedFormStyleFields)
        if (!field.isReadOnly) name,
    ];
    if (names.isEmpty) return false;
    try {
      return apply((e) {
        for (final name in names) {
          final f = e.acroForm?.fieldNamed(name);
          if (f == null) continue;
          _styleFormField(
            e,
            f,
            font: font,
            fontSize: fontSize,
            autoSize: autoSize,
            color: color,
            align: align,
            multiline: multiline,
          );
        }
      });
    } on ArgumentError {
      return false;
    } on StateError {
      return false;
    }
  }

  /// Sets the width and/or height (page points) of every selected form-field
  /// widget at once, as one revision. Each widget keeps its top-left corner,
  /// so a column of fields keeps its top edges where they were; a null
  /// dimension is left as it is. Sizes under 1pt are refused. Returns
  /// whether anything changed.
  bool resizeSelectedFormWidgets({double? width, double? height}) {
    if ((width == null && height == null) ||
        (width != null && width < 1) ||
        (height != null && height < 1)) {
      return false;
    }
    final targets = <(String, int, PdfRect)>[];
    for (final slot in _selectedWidgetSlots) {
      final annotation = _annotationAt(slot)!;
      if (!isAnnotationEditable(annotation)) continue;
      final (name, widgetIndex) = _widgetFieldForSlot(slot)!;
      final r = annotation.rect;
      final w = width ?? r.width;
      final h = height ?? r.height;
      if ((w - r.width).abs() < 1e-6 && (h - r.height).abs() < 1e-6) continue;
      targets.add(
          (name, widgetIndex, PdfRect(r.left, r.top - h, r.left + w, r.top)));
    }
    if (targets.isEmpty) return false;
    return apply((e) {
      for (final (name, widgetIndex, to) in targets) {
        e.resizeFormWidget(name, widgetIndex, to);
      }
    });
  }

  /// Selects every form-field widget on [pageIndex] whose rectangle meets
  /// [rect] (page space) - the form tool's rubber band. With [add] the hits
  /// join the existing selection. Widgets [selectableWidgetAt] would skip
  /// (hidden or protected) are skipped here too. Returns how many it hit.
  int selectFormWidgetsIn(int pageIndex, PdfRect rect, {bool add = false}) {
    final annotations = _page(pageIndex).annotations;
    final hits = <(int, int)>[];
    for (var i = 0; i < annotations.length; i++) {
      final annotation = annotations[i];
      if (annotation.subtype != 'Widget' ||
          annotation.isHidden ||
          _hiddenFromDisplay(annotation) ||
          !isAnnotationEditable(annotation)) {
        continue;
      }
      final r = annotation.rect;
      if (r.left <= rect.right &&
          r.right >= rect.left &&
          r.bottom <= rect.top &&
          r.top >= rect.bottom) {
        hits.add((pageIndex, i));
      }
    }
    final next = [
      if (add) ..._selected,
      for (final hit in hits)
        if (!add || !_selected.contains(hit)) hit,
    ];
    if (!listEquals(next, _selected)) {
      _selected
        ..clear()
        ..addAll(next);
      notifyListeners();
    }
    return hits.length;
  }

  /// Restyles the text or choice field [name] ([PdfEditor.setTextFieldStyle]
  /// / [PdfEditor.setChoiceFieldStyle]): each non-null argument is applied.
  /// [font] may be a base-14 [PdfStandardFont] or an embedded
  /// [PdfEmbeddedFont]; [autoSize] true (or [preferences.fontSize] 0) fits
  /// the text to the box; [color] is 0xRRGGBB; [multiline] applies to a
  /// text field only. Returns false for a missing or read-only field, or one
  /// that is neither a text nor a choice field.
  bool setFormFieldStyle(
    String name, {
    PdfTextFont? font,
    double? fontSize,
    bool? autoSize,
    int? color,
    PdfTextAlign? align,
    bool? multiline,
  }) {
    final field = acroForm?.fieldNamed(name);
    if (field == null ||
        field.isReadOnly ||
        !_styleableFieldTypes.contains(field.type)) {
      return false;
    }
    try {
      return apply(
        (e) {
          final f = e.acroForm?.fieldNamed(name);
          if (f != null) {
            _styleFormField(
              e,
              f,
              font: font,
              fontSize: fontSize,
              autoSize: autoSize,
              color: color,
              align: align,
              multiline: multiline,
            );
          }
        },
      );
    } on ArgumentError {
      return false;
    } on StateError {
      return false;
    }
  }

  /// Restyles [field] through the editor call for its type: a text field
  /// takes every argument, a choice field all but [multiline] - and is left
  /// untouched when nothing else is given, so a multiline-only edit doesn't
  /// regenerate a dropdown for nothing. Other field types are skipped.
  static void _styleFormField(
    PdfEditor e,
    PdfFormField field, {
    PdfTextFont? font,
    double? fontSize,
    bool? autoSize,
    int? color,
    PdfTextAlign? align,
    bool? multiline,
  }) {
    switch (field.type) {
      case PdfFieldType.text:
        e.setTextFieldStyle(
          field,
          font: font,
          fontSize: fontSize,
          autoSize: autoSize,
          color: color,
          align: align,
          multiline: multiline,
        );
      case PdfFieldType.comboBox || PdfFieldType.listBox:
        if (font == null &&
            fontSize == null &&
            autoSize == null &&
            color == null &&
            align == null) {
          return;
        }
        e.setChoiceFieldStyle(
          field,
          font: font,
          fontSize: fontSize,
          autoSize: autoSize,
          color: color,
          align: align,
        );
      default:
        return;
    }
  }
}

/// An action the signature panel can offer for an intact signature whose
/// signer isn't trusted (see [PdfEditingController.signatureTrustAction]).
/// [label] and [explanation] take a context so the host can localize them.
class PdfSignatureTrustAction {
  const PdfSignatureTrustAction({
    required this.label,
    required this.onPressed,
    this.explanation,
  });

  /// The button text, e.g. "Trust Adobe Approved Trust List".
  final String Function(BuildContext context) label;

  /// A short line under the button saying what the action does.
  final String Function(BuildContext context)? explanation;

  /// Runs the action. The host re-validates by updating the controller's
  /// [PdfEditingController.trustStore] once the new anchors are in.
  final Future<void> Function() onPressed;
}

/// A [PdfEditingController] signature-core computation on a helper isolate,
/// over the first [length] bytes of the session buffer. [valid] drops when a
/// revision rewrites any of those bytes, and the result is then discarded.
class _SignatureCoreJob {
  _SignatureCoreJob(this.length);

  final int length;
  bool valid = true;
  final Completer<void> done = Completer<void>();
}

/// One slice of a text edit: the [find] text that page-content text
/// [element] draws. See [PdfEditingController.textPartsForSelection].
typedef PdfContentTextPart = ({PdfContentElement element, String find});

/// The run of text [elements] that draws the word [element] is part of, in
/// content order: [element] plus any neighbouring show operators that sit on
/// the same line and butt up against it with no space glyph or word gap
/// between them. Pages that place each glyph (or a few) with its own
/// operator draw words this way; anywhere else this is just `[element]`.
List<PdfContentElement> _textWordAround(
  List<PdfContentElement> elements,
  PdfContentElement element,
) {
  final id = element.id;
  if (id < 0 || id >= elements.length || !identical(elements[id], element)) {
    return [element];
  }
  var first = id;
  var last = id;
  while (first > 0 &&
      last - first < _maxWordElements &&
      _textJoins(elements[first - 1], elements[first])) {
    first--;
  }
  while (last + 1 < elements.length &&
      last - first < _maxWordElements &&
      _textJoins(elements[last], elements[last + 1])) {
    last++;
  }
  return elements.sublist(first, last + 1);
}

const int _maxWordElements = 64;

/// Whether text element [b] continues the word [a] ends, on the page: both
/// text, no whitespace at the seam, on one line, [b] starting where [a] ends
/// (a gap well under a word space, or a slight kerned overlap).
bool _textJoins(PdfContentElement a, PdfContentElement b) {
  final at = a.text;
  final bt = b.text;
  final ab = a.bounds;
  final bb = b.bounds;
  if (a.kind != PdfElementKind.text ||
      b.kind != PdfElementKind.text ||
      at == null ||
      bt == null ||
      at.isEmpty ||
      bt.isEmpty ||
      ab == null ||
      bb == null) {
    return false;
  }
  bool space(int unit) =>
      unit == 0x20 || unit == 0x09 || unit == 0xA0 || unit == 0x0A;
  if (space(at.codeUnitAt(at.length - 1)) || space(bt.codeUnitAt(0))) {
    return false;
  }
  final height = math.min(ab.height, bb.height);
  if (height <= 0) return false;
  final overlap = math.min(ab.top, bb.top) - math.max(ab.bottom, bb.bottom);
  if (overlap < height * 0.6) return false;
  final gap = bb.left - ab.right;
  return bb.left > ab.left && gap > -height * 0.3 && gap < height * 0.15;
}

/// A multi-click placement's step-back, as a draft layer of the history.
class _PlacementDraft implements PdfHistoryDraft {
  _PlacementDraft(this._undo);

  final bool Function() _undo;

  @override
  bool get canUndo => true;

  @override
  bool get canRedo => false;

  @override
  bool undo() => _undo();

  @override
  bool redo() => false;

  @override
  void dropRedo() {}
}

/// [PdfPageCurrency]'s slot for the committed-ink run.
const _committedInkSlot = #pdfCommittedInk;

typedef _CommittedInk = ({
  List<List<(double, double)>> strokes,
  List<List<double>?> pressures,
  Color color,
  double strokeWidth,
});
