// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_optimizer_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class DartPdfOptimizerLocalizationsDe extends DartPdfOptimizerLocalizations {
  DartPdfOptimizerLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get reduceSizeTitle => 'Dateigröße reduzieren';

  @override
  String get reduceSizeDescription =>
      'Optimieren Sie das aktuelle Dokument, prüfen Sie die Einsparung und speichern Sie eine kleinere Kopie.';

  @override
  String get reduceSizePreset => 'Voreinstellung';

  @override
  String get reduceSizeLossless => 'Verlustfrei — Bildqualität beibehalten';

  @override
  String get reduceSizeScreen => 'Bildschirm — 72 DPI, JPEG-Qualität 60';

  @override
  String get reduceSizeEbook => 'eBook — 150 DPI, JPEG-Qualität 75';

  @override
  String get reduceSizePrinter => 'Druck — 300 DPI, JPEG-Qualität 90';

  @override
  String get reduceSizeLosslessHint =>
      'Bildauflösung und Qualität bleiben gleich.';

  @override
  String get reduceSizeLossyHint =>
      'Bilder über der Zielauflösung können verkleinert und als JPEG kodiert werden. Feine Bilddetails können verloren gehen; Text und Vektorgrafiken bleiben scharf.';

  @override
  String get reduceSizeAdvanced => 'Erweiterte Einstellungen';

  @override
  String get reduceSizeRecompress => 'Datenströme neu komprimieren';

  @override
  String get reduceSizeUnusedResources => 'Unbenutzte Ressourcen entfernen';

  @override
  String get reduceSizeDeduplicate => 'Doppelte Objekte zusammenführen';

  @override
  String get reduceSizeSubsetFonts => 'Eingebettete Schriftarten reduzieren';

  @override
  String get reduceSizeDpi => 'Zielauflösung für Bilder';

  @override
  String get reduceSizeKeepImages => 'Originalbilder beibehalten (verlustfrei)';

  @override
  String reduceSizeJpegQuality(int quality) {
    return 'JPEG-Qualität: $quality';
  }

  @override
  String get reduceSizeSignaturesNotice =>
      'Das Neuschreiben dieser signierten PDF macht ihre digitalen Signaturen in der gespeicherten Kopie ungültig.';

  @override
  String get reduceSizeInvalidateSignatures =>
      'Signaturen in dieser Kopie ungültig machen erlauben';

  @override
  String get reduceSizeRun => 'Optimieren';

  @override
  String get reduceSizeRunning => 'Dokument wird optimiert…';

  @override
  String reduceSizeFailed(String error) {
    return 'Diese PDF konnte nicht optimiert werden: $error';
  }

  @override
  String reduceSizeSaveFailed(String error) {
    return 'Kopie konnte nicht gespeichert werden: $error';
  }

  @override
  String get reduceSizeSaveCopy => 'Kopie speichern…';

  @override
  String get reduceSizeChangeSettings => 'Einstellungen ändern';

  @override
  String get reduceSizeBefore => 'Originalgröße';

  @override
  String get reduceSizeAfter => 'Optimierte Größe';

  @override
  String get reduceSizeSavings => 'Eingesparter Speicherplatz';

  @override
  String get reduceSizeNoSavings =>
      'Dieses Dokument ist mit diesen Einstellungen bereits kompakt. Die Originaldaten wurden beibehalten.';

  @override
  String get reduceSizeReportHint =>
      'Eingesparte Bytes je Optimierungsschritt:';

  @override
  String get reduceSizeStructure => 'Dokumentstruktur';

  @override
  String get reduceSizeResources => 'Unbenutzte Ressourcen';

  @override
  String get reduceSizeFonts => 'Eingebettete Schriftarten';

  @override
  String get reduceSizeImages => 'Bilder';

  @override
  String get reduceSizeDuplicates => 'Doppelte Objekte';

  @override
  String get reduceSizeCustom => 'Benutzerdefinierte Einstellungen';

  @override
  String get reduceSizeCancel => 'Abbrechen';

  @override
  String get reduceSizeClose => 'Schließen';

  @override
  String reduceSizeDpiValue(int dpi) {
    return '$dpi dpi';
  }

  @override
  String get reduceSizeLineArt =>
      'Gescannte Strichzeichnungen in Bilder umwandeln';

  @override
  String get reduceSizeLineArtStep => 'Gescannte Strichzeichnungen';

  @override
  String reduceSizeLineArtFound(String strokes) {
    return 'Dieses PDF speichert gescannte Zeichnungen als $strokes Vektorstriche. Die Umwandlung in Bilder macht die Datei deutlich kleiner und schneller in der Anzeige.';
  }

  @override
  String get reduceSizeConvertLineArt => 'Strichzeichnungen umwandeln';
}
