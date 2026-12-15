// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_optimizer_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Ukrainian (`uk`).
class DartPdfOptimizerLocalizationsUk extends DartPdfOptimizerLocalizations {
  DartPdfOptimizerLocalizationsUk([String locale = 'uk']) : super(locale);

  @override
  String get reduceSizeTitle => 'Зменшити розмір файлу';

  @override
  String get reduceSizeDescription =>
      'Оптимізуйте поточний документ, перегляньте економію та збережіть меншу копію.';

  @override
  String get reduceSizePreset => 'Набір налаштувань';

  @override
  String get reduceSizeLossless => 'Без втрат — зберегти якість зображень';

  @override
  String get reduceSizeScreen => 'Екран — 72 DPI, якість JPEG 60';

  @override
  String get reduceSizeEbook => 'eBook — 150 DPI, якість JPEG 75';

  @override
  String get reduceSizePrinter => 'Друк — 300 DPI, якість JPEG 90';

  @override
  String get reduceSizeLosslessHint =>
      'Роздільна здатність і якість зображень не змінюються.';

  @override
  String get reduceSizeLossyHint =>
      'Зображення з вищою за цільову роздільною здатністю можна зменшити та закодувати в JPEG. Дрібні деталі можуть втратитися; текст і векторна графіка залишаться чіткими.';

  @override
  String get reduceSizeAdvanced => 'Додаткові налаштування';

  @override
  String get reduceSizeRecompress => 'Повторно стиснути потоки';

  @override
  String get reduceSizeUnusedResources => 'Видалити невикористані ресурси';

  @override
  String get reduceSizeDeduplicate => 'Об’єднати дубльовані об’єкти';

  @override
  String get reduceSizeSubsetFonts =>
      'Залишити в шрифтах лише використані гліфи';

  @override
  String get reduceSizeDpi => 'Цільова роздільна здатність зображень';

  @override
  String get reduceSizeKeepImages =>
      'Зберегти оригінальні зображення (без втрат)';

  @override
  String reduceSizeJpegQuality(int quality) {
    return 'Якість JPEG: $quality';
  }

  @override
  String get reduceSizeSignaturesNotice =>
      'Перезапис цього підписаного PDF зробить цифрові підписи у збереженій копії недійсними.';

  @override
  String get reduceSizeInvalidateSignatures =>
      'Дозволити анулювання підписів у цій копії';

  @override
  String get reduceSizeRun => 'Оптимізувати';

  @override
  String get reduceSizeRunning => 'Оптимізація документа…';

  @override
  String reduceSizeFailed(String error) {
    return 'Не вдалося оптимізувати PDF: $error';
  }

  @override
  String reduceSizeSaveFailed(String error) {
    return 'Не вдалося зберегти копію: $error';
  }

  @override
  String get reduceSizeSaveCopy => 'Зберегти копію…';

  @override
  String get reduceSizeChangeSettings => 'Змінити налаштування';

  @override
  String get reduceSizeBefore => 'Початковий розмір';

  @override
  String get reduceSizeAfter => 'Оптимізований розмір';

  @override
  String get reduceSizeSavings => 'Заощаджено місця';

  @override
  String get reduceSizeNoSavings =>
      'Документ уже компактний із цими налаштуваннями. Початкові дані збережено.';

  @override
  String get reduceSizeReportHint =>
      'Байтів заощаджено на кожному етапі оптимізації:';

  @override
  String get reduceSizeStructure => 'Структура документа';

  @override
  String get reduceSizeResources => 'Невикористані ресурси';

  @override
  String get reduceSizeFonts => 'Вбудовані шрифти';

  @override
  String get reduceSizeImages => 'Зображення';

  @override
  String get reduceSizeDuplicates => 'Дубльовані об’єкти';

  @override
  String get reduceSizeCustom => 'Власні налаштування';

  @override
  String get reduceSizeCancel => 'Скасувати';

  @override
  String get reduceSizeClose => 'Закрити';

  @override
  String reduceSizeDpiValue(int dpi) {
    return '$dpi dpi';
  }

  @override
  String get reduceSizeLineArt =>
      'Перетворити скановані креслення на зображення';

  @override
  String get reduceSizeLineArtStep => 'Скановані креслення';

  @override
  String reduceSizeLineArtFound(String strokes) {
    return 'У цьому PDF скановані креслення зберігаються як векторні штрихи ($strokes). Перетворення на зображення значно зменшить файл і пришвидшить його відображення.';
  }

  @override
  String get reduceSizeConvertLineArt => 'Перетворити креслення';
}
