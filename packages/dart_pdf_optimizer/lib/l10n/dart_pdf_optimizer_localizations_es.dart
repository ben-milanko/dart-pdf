// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_optimizer_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class DartPdfOptimizerLocalizationsEs extends DartPdfOptimizerLocalizations {
  DartPdfOptimizerLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get reduceSizeTitle => 'Reducir tamaño del archivo';

  @override
  String get reduceSizeDescription =>
      'Optimiza el documento actual, revisa el ahorro y guarda una copia más pequeña.';

  @override
  String get reduceSizePreset => 'Preajuste';

  @override
  String get reduceSizeLossless => 'Sin pérdida — conservar calidad de imagen';

  @override
  String get reduceSizeScreen => 'Pantalla — 72 PPP, calidad JPEG 60';

  @override
  String get reduceSizeEbook => 'eBook — 150 PPP, calidad JPEG 75';

  @override
  String get reduceSizePrinter => 'Impresión — 300 PPP, calidad JPEG 90';

  @override
  String get reduceSizeLosslessHint =>
      'La resolución y la calidad de las imágenes se mantienen.';

  @override
  String get reduceSizeLossyHint =>
      'Las imágenes que superen la resolución objetivo pueden reducirse y codificarse en JPEG. Pueden perderse detalles finos; el texto y los gráficos vectoriales se mantienen nítidos.';

  @override
  String get reduceSizeAdvanced => 'Ajustes avanzados';

  @override
  String get reduceSizeRecompress => 'Recomprimir flujos';

  @override
  String get reduceSizeUnusedResources => 'Eliminar recursos no utilizados';

  @override
  String get reduceSizeDeduplicate => 'Combinar objetos duplicados';

  @override
  String get reduceSizeSubsetFonts =>
      'Reducir fuentes incrustadas a los glifos usados';

  @override
  String get reduceSizeDpi => 'Resolución objetivo de las imágenes';

  @override
  String get reduceSizeKeepImages =>
      'Conservar imágenes originales (sin pérdida)';

  @override
  String reduceSizeJpegQuality(int quality) {
    return 'Calidad JPEG: $quality';
  }

  @override
  String get reduceSizeSignaturesNotice =>
      'Reescribir este PDF firmado invalida sus firmas digitales en la copia guardada.';

  @override
  String get reduceSizeInvalidateSignatures =>
      'Permitir invalidar las firmas de esta copia';

  @override
  String get reduceSizeRun => 'Optimizar';

  @override
  String get reduceSizeRunning => 'Optimizando documento…';

  @override
  String reduceSizeFailed(String error) {
    return 'No se pudo optimizar este PDF: $error';
  }

  @override
  String reduceSizeSaveFailed(String error) {
    return 'No se pudo guardar la copia: $error';
  }

  @override
  String get reduceSizeSaveCopy => 'Guardar copia…';

  @override
  String get reduceSizeChangeSettings => 'Cambiar ajustes';

  @override
  String get reduceSizeBefore => 'Tamaño original';

  @override
  String get reduceSizeAfter => 'Tamaño optimizado';

  @override
  String get reduceSizeSavings => 'Espacio ahorrado';

  @override
  String get reduceSizeNoSavings =>
      'Este documento ya es compacto con estos ajustes. Se conservaron los datos originales.';

  @override
  String get reduceSizeReportHint =>
      'Bytes ahorrados en cada paso de optimización:';

  @override
  String get reduceSizeStructure => 'Estructura del documento';

  @override
  String get reduceSizeResources => 'Recursos no utilizados';

  @override
  String get reduceSizeFonts => 'Fuentes incrustadas';

  @override
  String get reduceSizeImages => 'Imágenes';

  @override
  String get reduceSizeDuplicates => 'Objetos duplicados';

  @override
  String get reduceSizeCustom => 'Ajustes personalizados';

  @override
  String get reduceSizeCancel => 'Cancelar';

  @override
  String get reduceSizeClose => 'Cerrar';

  @override
  String reduceSizeDpiValue(int dpi) {
    return '$dpi ppp';
  }

  @override
  String get reduceSizeLineArt => 'Convertir dibujos escaneados en imágenes';

  @override
  String get reduceSizeLineArtStep => 'Dibujos escaneados';

  @override
  String reduceSizeLineArtFound(String strokes) {
    return 'Este PDF guarda dibujos escaneados como $strokes trazos vectoriales. Convertirlos en imágenes hace que el archivo sea mucho más pequeño y se muestre más rápido.';
  }

  @override
  String get reduceSizeConvertLineArt => 'Convertir dibujos';
}
