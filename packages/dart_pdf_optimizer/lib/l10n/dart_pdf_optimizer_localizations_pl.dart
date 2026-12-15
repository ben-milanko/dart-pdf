// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_optimizer_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Polish (`pl`).
class DartPdfOptimizerLocalizationsPl extends DartPdfOptimizerLocalizations {
  DartPdfOptimizerLocalizationsPl([String locale = 'pl']) : super(locale);

  @override
  String get reduceSizeTitle => 'Zmniejsz rozmiar pliku';

  @override
  String get reduceSizeDescription =>
      'Zoptymalizuj bieżący dokument, sprawdź oszczędności i zapisz mniejszą kopię.';

  @override
  String get reduceSizePreset => 'Ustawienie wstępne';

  @override
  String get reduceSizeLossless => 'Bezstratnie — zachowaj jakość obrazów';

  @override
  String get reduceSizeScreen => 'Ekran — 72 DPI, jakość JPEG 60';

  @override
  String get reduceSizeEbook => 'eBook — 150 DPI, jakość JPEG 75';

  @override
  String get reduceSizePrinter => 'Druk — 300 DPI, jakość JPEG 90';

  @override
  String get reduceSizeLosslessHint =>
      'Rozdzielczość i jakość obrazów pozostają bez zmian.';

  @override
  String get reduceSizeLossyHint =>
      'Obrazy powyżej docelowej rozdzielczości mogą zostać zmniejszone i zapisane jako JPEG. Drobne szczegóły mogą zostać utracone; tekst i grafika wektorowa pozostają ostre.';

  @override
  String get reduceSizeAdvanced => 'Ustawienia zaawansowane';

  @override
  String get reduceSizeRecompress => 'Ponownie kompresuj strumienie';

  @override
  String get reduceSizeUnusedResources => 'Usuń nieużywane zasoby';

  @override
  String get reduceSizeDeduplicate => 'Połącz zduplikowane obiekty';

  @override
  String get reduceSizeSubsetFonts =>
      'Ogranicz osadzone czcionki do użytych glifów';

  @override
  String get reduceSizeDpi => 'Docelowa rozdzielczość obrazów';

  @override
  String get reduceSizeKeepImages => 'Zachowaj oryginalne obrazy (bezstratnie)';

  @override
  String reduceSizeJpegQuality(int quality) {
    return 'Jakość JPEG: $quality';
  }

  @override
  String get reduceSizeSignaturesNotice =>
      'Ponowny zapis tego podpisanego PDF unieważnia podpisy cyfrowe w zapisanej kopii.';

  @override
  String get reduceSizeInvalidateSignatures =>
      'Zezwól na unieważnienie podpisów w tej kopii';

  @override
  String get reduceSizeRun => 'Optymalizuj';

  @override
  String get reduceSizeRunning => 'Optymalizowanie dokumentu…';

  @override
  String reduceSizeFailed(String error) {
    return 'Nie udało się zoptymalizować tego PDF: $error';
  }

  @override
  String reduceSizeSaveFailed(String error) {
    return 'Nie udało się zapisać kopii: $error';
  }

  @override
  String get reduceSizeSaveCopy => 'Zapisz kopię…';

  @override
  String get reduceSizeChangeSettings => 'Zmień ustawienia';

  @override
  String get reduceSizeBefore => 'Rozmiar oryginału';

  @override
  String get reduceSizeAfter => 'Rozmiar po optymalizacji';

  @override
  String get reduceSizeSavings => 'Oszczędzone miejsce';

  @override
  String get reduceSizeNoSavings =>
      'Ten dokument jest już mały przy tych ustawieniach. Zachowano oryginalne dane.';

  @override
  String get reduceSizeReportHint =>
      'Bajty zaoszczędzone na każdym etapie optymalizacji:';

  @override
  String get reduceSizeStructure => 'Struktura dokumentu';

  @override
  String get reduceSizeResources => 'Nieużywane zasoby';

  @override
  String get reduceSizeFonts => 'Osadzone czcionki';

  @override
  String get reduceSizeImages => 'Obrazy';

  @override
  String get reduceSizeDuplicates => 'Zduplikowane obiekty';

  @override
  String get reduceSizeCustom => 'Ustawienia niestandardowe';

  @override
  String get reduceSizeCancel => 'Anuluj';

  @override
  String get reduceSizeClose => 'Zamknij';

  @override
  String reduceSizeDpiValue(int dpi) {
    return '$dpi dpi';
  }

  @override
  String get reduceSizeLineArt => 'Konwertuj zeskanowane rysunki na obrazy';

  @override
  String get reduceSizeLineArtStep => 'Zeskanowane rysunki';

  @override
  String reduceSizeLineArtFound(String strokes) {
    return 'Ten plik PDF przechowuje zeskanowane rysunki jako linie wektorowe ($strokes). Konwersja na obrazy znacznie zmniejszy plik i przyspieszy jego wyświetlanie.';
  }

  @override
  String get reduceSizeConvertLineArt => 'Konwertuj rysunki';
}
