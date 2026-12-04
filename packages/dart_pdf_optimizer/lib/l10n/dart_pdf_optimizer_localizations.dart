// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'dart_pdf_optimizer_localizations_ar.dart';
import 'dart_pdf_optimizer_localizations_de.dart';
import 'dart_pdf_optimizer_localizations_en.dart';
import 'dart_pdf_optimizer_localizations_es.dart';
import 'dart_pdf_optimizer_localizations_fr.dart';
import 'dart_pdf_optimizer_localizations_hi.dart';
import 'dart_pdf_optimizer_localizations_id.dart';
import 'dart_pdf_optimizer_localizations_it.dart';
import 'dart_pdf_optimizer_localizations_ja.dart';
import 'dart_pdf_optimizer_localizations_ko.dart';
import 'dart_pdf_optimizer_localizations_nl.dart';
import 'dart_pdf_optimizer_localizations_pl.dart';
import 'dart_pdf_optimizer_localizations_pt.dart';
import 'dart_pdf_optimizer_localizations_ru.dart';
import 'dart_pdf_optimizer_localizations_th.dart';
import 'dart_pdf_optimizer_localizations_tr.dart';
import 'dart_pdf_optimizer_localizations_uk.dart';
import 'dart_pdf_optimizer_localizations_vi.dart';
import 'dart_pdf_optimizer_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of DartPdfOptimizerLocalizations
/// returned by `DartPdfOptimizerLocalizations.of(context)`.
///
/// Applications need to include `DartPdfOptimizerLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/dart_pdf_optimizer_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: DartPdfOptimizerLocalizations.localizationsDelegates,
///   supportedLocales: DartPdfOptimizerLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the DartPdfOptimizerLocalizations.supportedLocales
/// property.
abstract class DartPdfOptimizerLocalizations {
  DartPdfOptimizerLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static DartPdfOptimizerLocalizations? of(BuildContext context) {
    return Localizations.of<DartPdfOptimizerLocalizations>(
        context, DartPdfOptimizerLocalizations);
  }

  static const LocalizationsDelegate<DartPdfOptimizerLocalizations> delegate =
      _DartPdfOptimizerLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('de'),
    Locale('en'),
    Locale('en', 'AU'),
    Locale('en', 'GB'),
    Locale('es'),
    Locale('fr'),
    Locale('hi'),
    Locale('id'),
    Locale('it'),
    Locale('ja'),
    Locale('ko'),
    Locale('nl'),
    Locale('pl'),
    Locale('pt'),
    Locale('ru'),
    Locale('th'),
    Locale('tr'),
    Locale('uk'),
    Locale('vi'),
    Locale('zh'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')
  ];

  /// Title of the PDF optimization dialog.
  ///
  /// In en, this message translates to:
  /// **'Reduce file size'**
  String get reduceSizeTitle;

  /// Explanation of the optimization and save-copy workflow.
  ///
  /// In en, this message translates to:
  /// **'Optimize the current document, review the savings, then save a smaller copy.'**
  String get reduceSizeDescription;

  /// Label for the compression preset picker.
  ///
  /// In en, this message translates to:
  /// **'Preset'**
  String get reduceSizePreset;

  /// Default preset that preserves image quality.
  ///
  /// In en, this message translates to:
  /// **'Lossless — preserve image quality'**
  String get reduceSizeLossless;

  /// Low-resolution compression preset, describes its image quality.
  ///
  /// In en, this message translates to:
  /// **'Screen — 72 DPI, JPEG quality 60'**
  String get reduceSizeScreen;

  /// Medium-resolution compression preset, describes its image quality.
  ///
  /// In en, this message translates to:
  /// **'eBook — 150 DPI, JPEG quality 75'**
  String get reduceSizeEbook;

  /// High-resolution compression preset, describes its image quality.
  ///
  /// In en, this message translates to:
  /// **'Print — 300 DPI, JPEG quality 90'**
  String get reduceSizePrinter;

  /// Description shown when lossy image processing is disabled.
  ///
  /// In en, this message translates to:
  /// **'Image resolution and quality stay the same.'**
  String get reduceSizeLosslessHint;

  /// Describes the quality tradeoff when image downsampling is enabled.
  ///
  /// In en, this message translates to:
  /// **'Images above the target resolution may be reduced and JPEG-encoded. Fine image detail can be lost; text and vector graphics stay sharp.'**
  String get reduceSizeLossyHint;

  /// Expansion title for individual optimization settings.
  ///
  /// In en, this message translates to:
  /// **'Advanced settings'**
  String get reduceSizeAdvanced;

  /// Option to apply lossless compression to PDF streams.
  ///
  /// In en, this message translates to:
  /// **'Recompress streams'**
  String get reduceSizeRecompress;

  /// Option to remove resources that page content does not use.
  ///
  /// In en, this message translates to:
  /// **'Remove unused resources'**
  String get reduceSizeUnusedResources;

  /// Option to share identical PDF objects.
  ///
  /// In en, this message translates to:
  /// **'Merge duplicate objects'**
  String get reduceSizeDeduplicate;

  /// Option to remove unused embedded font glyphs when supported.
  ///
  /// In en, this message translates to:
  /// **'Subset embedded fonts'**
  String get reduceSizeSubsetFonts;

  /// Label for image target DPI control.
  ///
  /// In en, this message translates to:
  /// **'Image target resolution'**
  String get reduceSizeDpi;

  /// Image resolution choice that disables lossy processing.
  ///
  /// In en, this message translates to:
  /// **'Keep original images (lossless)'**
  String get reduceSizeKeepImages;

  /// Image encoder quality, from 10 to 100.
  ///
  /// In en, this message translates to:
  /// **'JPEG quality: {quality}'**
  String reduceSizeJpegQuality(int quality);

  /// Warning shown only for a document containing digital signatures.
  ///
  /// In en, this message translates to:
  /// **'Rewriting this signed PDF invalidates its digital signatures in the saved copy.'**
  String get reduceSizeSignaturesNotice;

  /// Explicit consent checkbox required before optimizing a signed file.
  ///
  /// In en, this message translates to:
  /// **'Allow invalidating signatures in this copy'**
  String get reduceSizeInvalidateSignatures;

  /// Button that runs the selected optimizations.
  ///
  /// In en, this message translates to:
  /// **'Optimize'**
  String get reduceSizeRun;

  /// Indeterminate progress status while the compression worker is running.
  ///
  /// In en, this message translates to:
  /// **'Optimizing document…'**
  String get reduceSizeRunning;

  /// An error returned by the PDF optimizer.
  ///
  /// In en, this message translates to:
  /// **'Could not optimize this PDF: {error}'**
  String reduceSizeFailed(String error);

  /// An error raised while saving an optimized copy.
  ///
  /// In en, this message translates to:
  /// **'Could not save the copy: {error}'**
  String reduceSizeSaveFailed(String error);

  /// Opens the save dialog for the optimized PDF.
  ///
  /// In en, this message translates to:
  /// **'Save copy…'**
  String get reduceSizeSaveCopy;

  /// Returns from the optimization report to its settings.
  ///
  /// In en, this message translates to:
  /// **'Change settings'**
  String get reduceSizeChangeSettings;

  /// Original file size in the optimization report.
  ///
  /// In en, this message translates to:
  /// **'Original size'**
  String get reduceSizeBefore;

  /// Resulting file size in the optimization report.
  ///
  /// In en, this message translates to:
  /// **'Optimized size'**
  String get reduceSizeAfter;

  /// Bytes and percentage saved by optimization.
  ///
  /// In en, this message translates to:
  /// **'Space saved'**
  String get reduceSizeSavings;

  /// Explains a result that could not reduce the file size.
  ///
  /// In en, this message translates to:
  /// **'This document is already compact with these settings. The original bytes were kept.'**
  String get reduceSizeNoSavings;

  /// Labels the sequential contribution of each compression category.
  ///
  /// In en, this message translates to:
  /// **'Bytes saved by each optimization step:'**
  String get reduceSizeReportHint;

  /// Report category for compaction and stream compression.
  ///
  /// In en, this message translates to:
  /// **'Document structure'**
  String get reduceSizeStructure;

  /// Report category for unused-resource removal.
  ///
  /// In en, this message translates to:
  /// **'Unused resources'**
  String get reduceSizeResources;

  /// Report category for font subsetting.
  ///
  /// In en, this message translates to:
  /// **'Embedded fonts'**
  String get reduceSizeFonts;

  /// Report category for image processing.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get reduceSizeImages;

  /// Report category for identical-object sharing.
  ///
  /// In en, this message translates to:
  /// **'Duplicate objects'**
  String get reduceSizeDuplicates;

  /// Preset label shown after any individual compression setting is changed.
  ///
  /// In en, this message translates to:
  /// **'Custom settings'**
  String get reduceSizeCustom;

  /// Button that dismisses a dialog without applying.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get reduceSizeCancel;

  /// Generic button/tooltip that closes a panel or dialog.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get reduceSizeClose;

  /// A resolution option expressed in dots per inch.
  ///
  /// In en, this message translates to:
  /// **'{dpi} dpi'**
  String reduceSizeDpiValue(int dpi);

  /// Advanced option: rebuild scanned drawings stored as vector strokes as 1-bit images.
  ///
  /// In en, this message translates to:
  /// **'Convert scanned line art to images'**
  String get reduceSizeLineArt;

  /// Report row: bytes saved by converting scanned line art.
  ///
  /// In en, this message translates to:
  /// **'Scanned line art'**
  String get reduceSizeLineArtStep;

  /// Report hint when scanned drawings were found but left as vectors. strokes is a formatted count.
  ///
  /// In en, this message translates to:
  /// **'This PDF stores scanned drawings as {strokes} vector strokes. Converting them to images makes the file much smaller and faster to display.'**
  String reduceSizeLineArtFound(String strokes);

  /// Button that re-runs the optimisation with scanned line-art conversion on.
  ///
  /// In en, this message translates to:
  /// **'Convert line art'**
  String get reduceSizeConvertLineArt;
}

class _DartPdfOptimizerLocalizationsDelegate
    extends LocalizationsDelegate<DartPdfOptimizerLocalizations> {
  const _DartPdfOptimizerLocalizationsDelegate();

  @override
  Future<DartPdfOptimizerLocalizations> load(Locale locale) {
    return SynchronousFuture<DartPdfOptimizerLocalizations>(
        lookupDartPdfOptimizerLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
        'ar',
        'de',
        'en',
        'es',
        'fr',
        'hi',
        'id',
        'it',
        'ja',
        'ko',
        'nl',
        'pl',
        'pt',
        'ru',
        'th',
        'tr',
        'uk',
        'vi',
        'zh'
      ].contains(locale.languageCode);

  @override
  bool shouldReload(_DartPdfOptimizerLocalizationsDelegate old) => false;
}

DartPdfOptimizerLocalizations lookupDartPdfOptimizerLocalizations(
    Locale locale) {
  // Lookup logic when language+script codes are specified.
  switch (locale.languageCode) {
    case 'zh':
      {
        switch (locale.scriptCode) {
          case 'Hant':
            return DartPdfOptimizerLocalizationsZhHant();
        }
        break;
      }
  }

  // Lookup logic when language+country codes are specified.
  switch (locale.languageCode) {
    case 'en':
      {
        switch (locale.countryCode) {
          case 'AU':
            return DartPdfOptimizerLocalizationsEnAu();
          case 'GB':
            return DartPdfOptimizerLocalizationsEnGb();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return DartPdfOptimizerLocalizationsAr();
    case 'de':
      return DartPdfOptimizerLocalizationsDe();
    case 'en':
      return DartPdfOptimizerLocalizationsEn();
    case 'es':
      return DartPdfOptimizerLocalizationsEs();
    case 'fr':
      return DartPdfOptimizerLocalizationsFr();
    case 'hi':
      return DartPdfOptimizerLocalizationsHi();
    case 'id':
      return DartPdfOptimizerLocalizationsId();
    case 'it':
      return DartPdfOptimizerLocalizationsIt();
    case 'ja':
      return DartPdfOptimizerLocalizationsJa();
    case 'ko':
      return DartPdfOptimizerLocalizationsKo();
    case 'nl':
      return DartPdfOptimizerLocalizationsNl();
    case 'pl':
      return DartPdfOptimizerLocalizationsPl();
    case 'pt':
      return DartPdfOptimizerLocalizationsPt();
    case 'ru':
      return DartPdfOptimizerLocalizationsRu();
    case 'th':
      return DartPdfOptimizerLocalizationsTh();
    case 'tr':
      return DartPdfOptimizerLocalizationsTr();
    case 'uk':
      return DartPdfOptimizerLocalizationsUk();
    case 'vi':
      return DartPdfOptimizerLocalizationsVi();
    case 'zh':
      return DartPdfOptimizerLocalizationsZh();
  }

  throw FlutterError(
      'DartPdfOptimizerLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
