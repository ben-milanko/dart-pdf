// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_optimizer_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class DartPdfOptimizerLocalizationsFr extends DartPdfOptimizerLocalizations {
  DartPdfOptimizerLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get reduceSizeTitle => 'Réduire la taille du fichier';

  @override
  String get reduceSizeDescription =>
      'Optimisez le document actuel, examinez le gain, puis enregistrez une copie plus petite.';

  @override
  String get reduceSizePreset => 'Préréglage';

  @override
  String get reduceSizeLossless =>
      'Sans perte — préserver la qualité des images';

  @override
  String get reduceSizeScreen => 'Écran — 72 PPP, qualité JPEG 60';

  @override
  String get reduceSizeEbook => 'eBook — 150 PPP, qualité JPEG 75';

  @override
  String get reduceSizePrinter => 'Impression — 300 PPP, qualité JPEG 90';

  @override
  String get reduceSizeLosslessHint =>
      'La résolution et la qualité des images restent identiques.';

  @override
  String get reduceSizeLossyHint =>
      'Les images dépassant la résolution cible peuvent être réduites et encodées en JPEG. Les détails fins peuvent être perdus ; le texte et les graphiques vectoriels restent nets.';

  @override
  String get reduceSizeAdvanced => 'Paramètres avancés';

  @override
  String get reduceSizeRecompress => 'Recompresser les flux';

  @override
  String get reduceSizeUnusedResources =>
      'Supprimer les ressources inutilisées';

  @override
  String get reduceSizeDeduplicate => 'Fusionner les objets en double';

  @override
  String get reduceSizeSubsetFonts =>
      'Réduire les polices intégrées aux glyphes utilisés';

  @override
  String get reduceSizeDpi => 'Résolution cible des images';

  @override
  String get reduceSizeKeepImages =>
      'Conserver les images originales (sans perte)';

  @override
  String reduceSizeJpegQuality(int quality) {
    return 'Qualité JPEG : $quality';
  }

  @override
  String get reduceSizeSignaturesNotice =>
      'Réécrire ce PDF signé invalide ses signatures numériques dans la copie enregistrée.';

  @override
  String get reduceSizeInvalidateSignatures =>
      'Autoriser l’invalidation des signatures dans cette copie';

  @override
  String get reduceSizeRun => 'Optimiser';

  @override
  String get reduceSizeRunning => 'Optimisation du document…';

  @override
  String reduceSizeFailed(String error) {
    return 'Impossible d’optimiser ce PDF : $error';
  }

  @override
  String reduceSizeSaveFailed(String error) {
    return 'Impossible d’enregistrer la copie : $error';
  }

  @override
  String get reduceSizeSaveCopy => 'Enregistrer une copie…';

  @override
  String get reduceSizeChangeSettings => 'Modifier les paramètres';

  @override
  String get reduceSizeBefore => 'Taille originale';

  @override
  String get reduceSizeAfter => 'Taille optimisée';

  @override
  String get reduceSizeSavings => 'Espace économisé';

  @override
  String get reduceSizeNoSavings =>
      'Ce document est déjà compact avec ces paramètres. Les données originales ont été conservées.';

  @override
  String get reduceSizeReportHint =>
      'Octets économisés à chaque étape d’optimisation :';

  @override
  String get reduceSizeStructure => 'Structure du document';

  @override
  String get reduceSizeResources => 'Ressources inutilisées';

  @override
  String get reduceSizeFonts => 'Polices intégrées';

  @override
  String get reduceSizeImages => 'Images';

  @override
  String get reduceSizeDuplicates => 'Objets en double';

  @override
  String get reduceSizeCustom => 'Paramètres personnalisés';

  @override
  String get reduceSizeCancel => 'Annuler';

  @override
  String get reduceSizeClose => 'Fermer';

  @override
  String reduceSizeDpiValue(int dpi) {
    return '$dpi ppp';
  }

  @override
  String get reduceSizeLineArt => 'Convertir les dessins numérisés en images';

  @override
  String get reduceSizeLineArtStep => 'Dessins numérisés';

  @override
  String reduceSizeLineArtFound(String strokes) {
    return 'Ce PDF stocke des dessins numérisés sous forme de $strokes traits vectoriels. Les convertir en images rend le fichier beaucoup plus léger et plus rapide à afficher.';
  }

  @override
  String get reduceSizeConvertLineArt => 'Convertir les dessins';
}
