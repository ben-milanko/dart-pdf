// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_optimizer_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class DartPdfOptimizerLocalizationsPt extends DartPdfOptimizerLocalizations {
  DartPdfOptimizerLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String get reduceSizeTitle => 'Reduzir tamanho do ficheiro';

  @override
  String get reduceSizeDescription =>
      'Otimize o documento atual, reveja a redução e guarde uma cópia mais pequena.';

  @override
  String get reduceSizePreset => 'Predefinição';

  @override
  String get reduceSizeLossless =>
      'Sem perdas — preservar a qualidade das imagens';

  @override
  String get reduceSizeScreen => 'Ecrã — 72 PPP, qualidade JPEG 60';

  @override
  String get reduceSizeEbook => 'eBook — 150 PPP, qualidade JPEG 75';

  @override
  String get reduceSizePrinter => 'Impressão — 300 PPP, qualidade JPEG 90';

  @override
  String get reduceSizeLosslessHint =>
      'A resolução e a qualidade das imagens mantêm-se.';

  @override
  String get reduceSizeLossyHint =>
      'As imagens acima da resolução alvo podem ser reduzidas e codificadas em JPEG. Os detalhes finos podem perder-se; o texto e os gráficos vetoriais mantêm-se nítidos.';

  @override
  String get reduceSizeAdvanced => 'Definições avançadas';

  @override
  String get reduceSizeRecompress => 'Recomprimir fluxos';

  @override
  String get reduceSizeUnusedResources => 'Remover recursos não utilizados';

  @override
  String get reduceSizeDeduplicate => 'Combinar objetos duplicados';

  @override
  String get reduceSizeSubsetFonts =>
      'Reduzir fontes incorporadas aos glifos usados';

  @override
  String get reduceSizeDpi => 'Resolução alvo das imagens';

  @override
  String get reduceSizeKeepImages => 'Manter imagens originais (sem perdas)';

  @override
  String reduceSizeJpegQuality(int quality) {
    return 'Qualidade JPEG: $quality';
  }

  @override
  String get reduceSizeSignaturesNotice =>
      'Reescrever este PDF assinado invalida as assinaturas digitais na cópia guardada.';

  @override
  String get reduceSizeInvalidateSignatures =>
      'Permitir invalidar assinaturas nesta cópia';

  @override
  String get reduceSizeRun => 'Otimizar';

  @override
  String get reduceSizeRunning => 'A otimizar o documento…';

  @override
  String reduceSizeFailed(String error) {
    return 'Não foi possível otimizar este PDF: $error';
  }

  @override
  String reduceSizeSaveFailed(String error) {
    return 'Não foi possível guardar a cópia: $error';
  }

  @override
  String get reduceSizeSaveCopy => 'Guardar cópia…';

  @override
  String get reduceSizeChangeSettings => 'Alterar definições';

  @override
  String get reduceSizeBefore => 'Tamanho original';

  @override
  String get reduceSizeAfter => 'Tamanho otimizado';

  @override
  String get reduceSizeSavings => 'Espaço poupado';

  @override
  String get reduceSizeNoSavings =>
      'Este documento já é compacto com estas definições. Os dados originais foram mantidos.';

  @override
  String get reduceSizeReportHint =>
      'Bytes poupados em cada etapa de otimização:';

  @override
  String get reduceSizeStructure => 'Estrutura do documento';

  @override
  String get reduceSizeResources => 'Recursos não utilizados';

  @override
  String get reduceSizeFonts => 'Fontes incorporadas';

  @override
  String get reduceSizeImages => 'Imagens';

  @override
  String get reduceSizeDuplicates => 'Objetos duplicados';

  @override
  String get reduceSizeCustom => 'Definições personalizadas';

  @override
  String get reduceSizeCancel => 'Cancelar';

  @override
  String get reduceSizeClose => 'Fechar';

  @override
  String reduceSizeDpiValue(int dpi) {
    return '$dpi dpi';
  }

  @override
  String get reduceSizeLineArt => 'Converter desenhos digitalizados em imagens';

  @override
  String get reduceSizeLineArtStep => 'Desenhos digitalizados';

  @override
  String reduceSizeLineArtFound(String strokes) {
    return 'Este PDF armazena desenhos digitalizados como $strokes traços vetoriais. Convertê-los em imagens torna o arquivo muito menor e mais rápido de exibir.';
  }

  @override
  String get reduceSizeConvertLineArt => 'Converter desenhos';
}
