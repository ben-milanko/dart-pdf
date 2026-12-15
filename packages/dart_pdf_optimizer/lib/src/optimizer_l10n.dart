import 'package:flutter/widgets.dart';

import '../l10n/dart_pdf_optimizer_localizations.dart';
import '../l10n/dart_pdf_optimizer_localizations_en.dart';

/// The optimiser UI's strings for [context], falling back to English when
/// the host has not registered [DartPdfOptimizerLocalizations.delegate], so
/// the dialog works in a bare app.
DartPdfOptimizerLocalizations optimizerL10n(BuildContext context) =>
    Localizations.of<DartPdfOptimizerLocalizations>(
        context, DartPdfOptimizerLocalizations) ??
    DartPdfOptimizerLocalizationsEn();
