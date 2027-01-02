// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String get layoutChoiceTitle =>
      'Escolha a disposição das barras de ferramentas';

  @override
  String get layoutChoiceNew => 'Nova disposição';

  @override
  String get layoutChoiceNewDescription =>
      'Todas as ferramentas à vista em barras fixas acima da página.';

  @override
  String get layoutChoiceUseNew => 'Usar a nova disposição';

  @override
  String get layoutChoiceOld => 'Disposição anterior';

  @override
  String get layoutChoiceOldDescription =>
      'Um grupo de ferramentas por vez em barras flutuantes sobre a página.';

  @override
  String get layoutChoiceUseOld => 'Usar a disposição anterior';

  @override
  String layoutChoiceFooter(String setting) {
    return 'Você pode mudar isso em Configurações: $setting';
  }

  @override
  String get updateSkipVersion => 'Pular esta versão';

  @override
  String get settingsUpdateSkipped =>
      'Esta versão foi ignorada. Você não receberá mais notificações sobre ela, mas ainda poderá instalá-la aqui.';

  @override
  String get add => 'Adicionar';

  @override
  String get appSigAddLogo => 'Adicionar logotipo…';

  @override
  String appSigAllPages(int pageCount) {
    return 'Todas as $pageCount páginas';
  }

  @override
  String get appSigAppearance => 'Aparência';

  @override
  String get appSigAppearanceDescription =>
      'A assinatura é desenhada onde você a posicionou. O nome do signatário e os detalhes são sempre exibidos; você pode adicionar uma marca desenhada à mão e um logotipo de fundo.';

  @override
  String appSigApplyTo(String label) {
    return 'Aplicar a: $label';
  }

  @override
  String get appSigApplyToPages => 'Aplicar às páginas…';

  @override
  String get appSigChooseCertificate => 'Escolher arquivo de certificado…';

  @override
  String get appSigChooseKeyDescription =>
      'Escolha sua chave privada (RSA, PEM ou DER) e seu arquivo de certificado. A chave é usada apenas para assinar e nunca é salva.';

  @override
  String get appSigChoosePngOrJpeg => 'Escolha uma imagem PNG ou JPEG.';

  @override
  String get appSigChoosePrivateKey => 'Escolher chave privada…';

  @override
  String get appSigContactInfo => 'Informações de contato';

  @override
  String get appSigCouldNotCaptureSignature =>
      'Não foi possível capturar a assinatura.';

  @override
  String appSigCouldNotReadCertificate(String error) {
    return 'Não foi possível ler o certificado: $error';
  }

  @override
  String appSigCouldNotReadKey(String error) {
    return 'Não foi possível ler a chave: $error';
  }

  @override
  String get appSigCreateOnDevice => 'Criar uma assinatura neste dispositivo';

  @override
  String appSigDate(String date) {
    return 'Data: $date';
  }

  @override
  String get appSigDigitallySign => 'Assinar digitalmente';

  @override
  String get appSigDrawSignature => 'Desenhar assinatura…';

  @override
  String get appSigFieldHelper =>
      'Deixe em branco para criar um novo campo de assinatura.';

  @override
  String get appSigFieldLabel => 'Campo de assinatura existente (opcional)';

  @override
  String appSigIdentitySubtitle(
      int count, String validFrom, String validUntil) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count certificados',
      one: '1 certificado',
    );
    return '$_temp0 · válido de $validFrom a $validUntil';
  }

  @override
  String get appSigIntro =>
      'Uma assinatura digital comprova que você assinou este documento e que ele não foi alterado desde então. Escolha como deseja assinar.';

  @override
  String get appSigKeyOrCertUnreadable =>
      'Não foi possível ler a chave ou o certificado selecionado.';

  @override
  String get appSigKeylessDescription =>
      'Mais fácil. Confirmamos que é você por e-mail e assinamos por você, com um carimbo de tempo confiável. Nada para instalar ou configurar.';

  @override
  String get appSigKeylessIdentity => 'Identidade sem chave';

  @override
  String get appSigKeylessPublicLogNote =>
      'Seu endereço de e-mail será salvo no PDF assinado e no registro público permanente do Sigstore.';

  @override
  String get appSigKeylessSignInExpired =>
      'Seu login sem chave expirou. Faça login novamente.';

  @override
  String appSigKeylessSignInFailed(String failure) {
    return 'Falha no login sem chave: $failure';
  }

  @override
  String get appSigKeylessSubtitle =>
      'Sem chave · com carimbo de tempo · validade desconhecida';

  @override
  String get appSigKeylessWebNote =>
      'Entrar com seu e-mail é a forma mais fácil — está disponível nos aplicativos DartPDF para desktop e celular. Por motivos de segurança, não é possível executá-lo em um navegador web.';

  @override
  String get appSigLocation => 'Local';

  @override
  String get appSigLogoAdded => 'Logotipo adicionado ✓';

  @override
  String appSigPagesRange(int start, int end) {
    return 'Páginas $start–$end';
  }

  @override
  String get appSigPreviewNote =>
      'Prévia - a caixa assinada pode ficar um pouco diferente.';

  @override
  String get appSigReason => 'Motivo';

  @override
  String appSigReasonLine(String reason) {
    return 'Motivo: $reason';
  }

  @override
  String get appSigRemoveLogo => 'Remover logotipo';

  @override
  String get appSigRemoveSignature => 'Remover assinatura';

  @override
  String get appSigSelfSignedDescription =>
      'Sem necessidade de login ou arquivos. Ideal para uso pessoal — fica salvo neste dispositivo para a próxima vez. Alguns leitores de PDF a mostrarão como \"assinado, validade desconhecida\", o que é normal para uma assinatura feita por você mesmo.';

  @override
  String get appSigSelfSignedIdentity => 'Identidade autoassinada';

  @override
  String get appSigSelfSignedSubtitle => 'Autoassinada · validade desconhecida';

  @override
  String get appSigShowSignatureOnPages => 'Mostrar a assinatura nas páginas';

  @override
  String get appSigSign => 'Assinar';

  @override
  String get appSigSignInWithEmail => 'Entrar com seu e-mail';

  @override
  String get appSigSignatureAdded => 'Assinatura adicionada ✓';

  @override
  String appSigSignedBy(String signerName) {
    return 'Assinado digitalmente por $signerName';
  }

  @override
  String get appSigSigner => 'Signatário';

  @override
  String get appSigSigningYouIn => 'Fazendo seu login…';

  @override
  String get appSigThisPageOnly => 'Somente esta página';

  @override
  String get appSigUseOwnCertificate => 'Usar seu próprio certificado';

  @override
  String get appSigUseOwnCertificateSubtitle =>
      'Para um certificado de assinatura da sua organização';

  @override
  String get appSigX509Signer => 'Signatário X.509';

  @override
  String get apply => 'Aplicar';

  @override
  String get cancel => 'Cancelar';

  @override
  String get clear => 'Limpar';

  @override
  String get close => 'Fechar';

  @override
  String get copy => 'Copiar';

  @override
  String get cut => 'Recortar';

  @override
  String get delete => 'Excluir';

  @override
  String get done => 'Concluído';

  @override
  String get edit => 'Editar';

  @override
  String editorAddDroppedMessage(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Abrir estes $count PDFs em uma nova aba ou inserir suas páginas em \"$title\"?',
      one:
          'Abrir este PDF em uma nova aba ou inserir suas páginas em \"$title\"?',
    );
    return '$_temp0';
  }

  @override
  String editorAddDroppedTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Adicionar PDFs soltos',
      one: 'Adicionar PDF solto',
    );
    return '$_temp0';
  }

  @override
  String get editorAnnotationTextCopied => 'Texto da anotação copiado';

  @override
  String get editorAppMenuTooltip => 'Menu do DartPDF';

  @override
  String get editorCancelOcr => 'Cancelar OCR';

  @override
  String get editorClearRecentFiles => 'Limpar arquivos recentes';

  @override
  String get editorCloseAll => 'Fechar tudo';

  @override
  String get editorCloseOthers => 'Fechar as outras';

  @override
  String get editorCloseTab => 'Fechar aba';

  @override
  String get editorSortTabsByName => 'Ordenar abas por nome';

  @override
  String get editorCloseTabsToRight => 'Fechar abas à direita';

  @override
  String get editorCompareFailedTitle => 'Falha na comparação';

  @override
  String editorCompareTitle(String title) {
    return 'Comparar: $title';
  }

  @override
  String get editorCopiedToClipboard => 'Copiado para a área de transferência';

  @override
  String get editorCopySelectedTextTooltip => 'Copiar texto selecionado (⌘C)';

  @override
  String get editorCopyText => 'Copiar texto';

  @override
  String editorCouldNotExport(String title) {
    return 'Não foi possível exportar $title';
  }

  @override
  String editorCouldNotImportStamps(String error) {
    return 'Não foi possível importar carimbos: $error';
  }

  @override
  String editorCouldNotInsertDropped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Não foi possível inserir os PDFs soltos',
      one: 'Não foi possível inserir o PDF solto',
    );
    return '$_temp0';
  }

  @override
  String get editorOpenNoSpace =>
      'Não há espaço livre suficiente neste dispositivo. Libere espaço e tente novamente.';

  @override
  String get editorOpenUnreadable =>
      'O DartPDF não conseguiu ler o arquivo. Se ele estiver armazenado on-line, verifique sua conexão e abra ou compartilhe novamente.';

  @override
  String editorCouldNotOpenDetail(String title, String error) {
    return 'Não foi possível abrir $title\n$error';
  }

  @override
  String get editorCouldNotOpenFolder =>
      'Não foi possível abrir a pasta que contém o arquivo';

  @override
  String editorCouldNotOpenSecond(String error) {
    return 'Não foi possível abrir o segundo arquivo\n$error';
  }

  @override
  String editorCouldNotOpenSelected(String error) {
    return 'Não foi possível abrir o arquivo selecionado\n$error';
  }

  @override
  String editorCouldNotOpenUrl(String url) {
    return 'Não foi possível abrir $url';
  }

  @override
  String editorCouldNotPrint(String title) {
    return 'Não foi possível imprimir $title';
  }

  @override
  String editorCouldNotReopen(String title) {
    return 'Não foi possível reabrir $title';
  }

  @override
  String editorReopenFilesUnavailable(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count documentos da sua última sessão não estão mais disponíveis. Podem ter sido movidos, renomeados ou excluídos.',
      one:
          '$title não está mais disponível. Pode ter sido movido, renomeado ou excluído.',
    );
    return '$_temp0';
  }

  @override
  String editorSaveOriginUnavailable(String title) {
    return 'Não foi possível salvar $title no local original. Pode ter sido movido ou excluído. Escolha onde salvar.';
  }

  @override
  String editorCouldNotSign(String error) {
    return 'Não foi possível assinar digitalmente: $error';
  }

  @override
  String get editorDiscard => 'Descartar';

  @override
  String get editorDiscardChangesTitle => 'Descartar alterações?';

  @override
  String get editorDocumentSigned => 'Documento assinado digitalmente';

  @override
  String get editorDownload => 'Baixar';

  @override
  String editorAddDroppedFileTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Adicionar arquivos soltos',
      one: 'Adicionar arquivo solto',
    );
    return '$_temp0';
  }

  @override
  String editorAddDroppedFileMessage(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Abrir estes $count arquivos em novas guias ou inseri-los em “$title”?',
      one: 'Abrir este arquivo em uma nova guia ou inseri-lo em “$title”?',
    );
    return '$_temp0';
  }

  @override
  String incomingMixedOpen(int count) {
    return 'Abrir $count arquivos';
  }

  @override
  String incomingMixedCombine(int count) {
    return 'Combinar $count arquivos';
  }

  @override
  String get fileTypePdfsAndPictures => 'PDFs e imagens';

  @override
  String get editorPictureUnreadable =>
      'O DartPDF não conseguiu ler esta imagem. Ela pode estar danificada.';

  @override
  String get editorDropToOpen => 'Solte um PDF ou uma imagem para abrir';

  @override
  String get editorDropToOpenOrInsert =>
      'Solte um PDF ou uma imagem para abrir ou inserir';

  @override
  String get editorInsertPages => 'Inserir páginas';

  @override
  String editorInsertedButFailed(int count, String files) {
    return 'Inseridos $count; não foi possível ler $files';
  }

  @override
  String editorInsertedIntoTitle(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count PDFs inseridos em $title',
      one: 'Páginas inseridas em $title',
    );
    return '$_temp0';
  }

  @override
  String editorInvalidLink(String uri) {
    return 'Link inválido: $uri';
  }

  @override
  String get editorJavaScriptIgnored =>
      'Este documento tentou executar JavaScript (ignorado)';

  @override
  String get editorLoadingFullDocument => 'Carregando o documento completo';

  @override
  String get editorMenuCompareWith => 'Comparar com…';

  @override
  String get editorMenuDigitallySign => 'Assinar digitalmente…';

  @override
  String get editorMenuDigitallySigning => 'Assinando digitalmente…';

  @override
  String get editorMenuExportImage => 'Exportar página como imagem…';

  @override
  String get editorMenuNewDocument => 'Novo documento…';

  @override
  String get editorMenuNewWindow => 'Nova janela';

  @override
  String get editorMoveToNewWindow => 'Mover para uma nova janela';

  @override
  String get editorUnableToOpenNewWindow =>
      'Não foi possível abrir uma nova janela';

  @override
  String get editorMenuOcr => 'OCR…';

  @override
  String get editorMenuOpen => 'Abrir um PDF…';

  @override
  String get editorMenuPrint => 'Imprimir…';

  @override
  String get editorMenuSaveAs => 'Salvar como…';

  @override
  String get editorMenuScanDocument => 'Digitalizar para novo documento…';

  @override
  String get editorMenuInsertDocument => 'Inserir documento…';

  @override
  String get editorMenuInsertScan => 'Inserir digitalização…';

  @override
  String get editorScanFailed => 'Não foi possível digitalizar o documento.';

  @override
  String get editorInsertedScan => 'Páginas digitalizadas inseridas.';

  @override
  String get editorMenuSettings => 'Configurações';

  @override
  String get editorMenuSectionFile => 'Arquivo';

  @override
  String get editorMenuSectionDocument => 'Este documento';

  @override
  String get editorMenuSectionApp => 'Aplicativo';

  @override
  String get editorMenuReadOnly => 'Somente leitura';

  @override
  String get editorMenuSearchActions => 'Pesquisar ações…';

  @override
  String get paletteHint => 'Pesquisar ações, ferramentas e painéis';

  @override
  String get paletteNoMatch => 'Nenhum comando corresponde';

  @override
  String get paletteKeyHints => '↑↓ mover · ⏎ executar · esc fechar';

  @override
  String paletteCount(int count) {
    return '$count comandos';
  }

  @override
  String paletteCountFiltered(int count, int total) {
    return '$count de $total';
  }

  @override
  String get paletteSourceMenu => 'Menu';

  @override
  String get paletteSourcePanel => 'Painel';

  @override
  String get paletteSourceView => 'Exibição';

  @override
  String get paletteSourceFile => 'Arquivo';

  @override
  String paletteSourceTool(String group) {
    return 'Ferramenta $group';
  }

  @override
  String get paletteNeedsDocument => 'Requer um documento aberto';

  @override
  String editorNamedAction(String name) {
    return 'Ação nomeada: $name';
  }

  @override
  String get editorNoRecentFiles => 'Nenhum arquivo recente';

  @override
  String editorOcrTitle(String title) {
    return '$title (OCR)';
  }

  @override
  String editorOcrTooltip(String title) {
    return 'OCR · $title';
  }

  @override
  String get editorOpenDocBeforeOcr =>
      'Abra um documento antes de executar o OCR';

  @override
  String get editorOpenFailedTitle => 'Falha ao abrir';

  @override
  String editorOpenInNewTab(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Abrir em novas abas',
      one: 'Abrir em nova aba',
    );
    return '$_temp0';
  }

  @override
  String get editorOpenPdfNewTab => 'Abrir PDF em uma nova aba';

  @override
  String get editorOpenRecent => 'Abrir recentes';

  @override
  String get editorViewAllRecentFiles => 'Ver todos os arquivos recentes…';

  @override
  String get editorOpenTabs => 'Abas abertas';

  @override
  String get editorOpeningDocumentSemantic => 'Abrindo documento';

  @override
  String get editorOpeningPdf => 'Abrindo PDF…';

  @override
  String editorOpeningTitle(String title) {
    return 'Abrindo $title…';
  }

  @override
  String editorPageNumber(int number) {
    return 'Página $number';
  }

  @override
  String get editorPreviewComparison => 'Comparação';

  @override
  String get editorPreviewCouldNotOpen => 'Não foi possível abrir';

  @override
  String get editorPreviewOpening => 'Abrindo';

  @override
  String get editorPreviewPdf => 'PDF';

  @override
  String editorRecoveredUnsavedChanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Alterações não guardadas em $count documentos da última sessão recuperadas.',
      one: 'Alterações não guardadas da última sessão recuperadas.',
    );
    return '$_temp0';
  }

  @override
  String get editorSignatureRemoved => 'Assinatura removida';

  @override
  String get editorSnapshotCopied =>
      'Instantâneo copiado para a área de transferência';

  @override
  String get editorSnapshotCopyFailed =>
      'Não foi possível copiar o instantâneo para a área de transferência';

  @override
  String get editorSearchTabs => 'Pesquisar abas';

  @override
  String get editorClearTabSearch => 'Limpar pesquisa';

  @override
  String get editorNoMatchingTabs => 'Nenhuma aba correspondente';

  @override
  String get editorTabs => 'Abas';

  @override
  String editorTabsOpenCount(int count) {
    return '$count abertas';
  }

  @override
  String get editorSelectTabs => 'Selecionar abas';

  @override
  String get editorCloseSelectedTabs => 'Fechar selecionadas';

  @override
  String get editorSaveCopies => 'Salvar cópias';

  @override
  String editorTabsNotShared(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Não foi possível ler $count abas, que foram deixadas de fora.',
      one: 'Não foi possível ler 1 aba, que foi deixada de fora.',
    );
    return '$_temp0';
  }

  @override
  String editorUnsavedChangesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count documentos têm alterações não salvas.',
      one: 'Um documento tem alterações não salvas.',
    );
    return '$_temp0';
  }

  @override
  String editorUnsupportedAction(String type) {
    return 'Ação não suportada: $type';
  }

  @override
  String get editorUntitled => 'Sem título';

  @override
  String editorUpdateAvailable(String version) {
    return 'O DartPDF $version está disponível.';
  }

  @override
  String get editorUpdateLater => 'Depois';

  @override
  String get updateInstallNow => 'Atualizar agora';

  @override
  String get updateDownloadingTitle => 'Baixando atualização';

  @override
  String get updatePreparing => 'Preparando…';

  @override
  String updateDownloadingPercent(int percent) {
    return 'Baixando… $percent%';
  }

  @override
  String get updateRestarting => 'Reiniciando para concluir a atualização…';

  @override
  String get updateHandedOff => 'Atualização baixada. Abrindo o instalador…';

  @override
  String updateFailed(String error) {
    return 'Falha na atualização: $error';
  }

  @override
  String get editorViewAllTabs => 'Ver todas as abas';

  @override
  String imgExportDpiValue(int dpi) {
    return '$dpi dpi';
  }

  @override
  String get imgExportExport => 'Exportar';

  @override
  String get imgExportFormat => 'Formato';

  @override
  String get imgExportResolution => 'Resolução';

  @override
  String get imgExportTitle => 'Exportar página como imagem';

  @override
  String get newDocCreate => 'Criar';

  @override
  String get newDocLandscape => 'Paisagem';

  @override
  String get newDocOrientation => 'Orientação';

  @override
  String get newDocPageSize => 'Tamanho da página';

  @override
  String get newDocPortrait => 'Retrato';

  @override
  String get newDocTitle => 'Novo documento';

  @override
  String get none => 'Nenhum';

  @override
  String get ocrAlreadyRunning =>
      'O OCR já está em execução - aguarde a conclusão ou cancele-o';

  @override
  String get ocrBrowserInitFailed => 'Falha ao inicializar o OCR do navegador';

  @override
  String get ocrCancelled => 'OCR cancelado';

  @override
  String ocrCancelledAfterSpans(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'OCR cancelado após $count trechos de texto',
      one: 'OCR cancelado após 1 trecho de texto',
    );
    return '$_temp0';
  }

  @override
  String get ocrDownload => 'Baixar';

  @override
  String ocrDownloadFailed(String error) {
    return 'Não foi possível baixar o modelo de OCR: $error';
  }

  @override
  String ocrDownloadPromptBody(String size, String model) {
    return 'Adicionar uma camada de texto selecionável requer o modelo de OCR no dispositivo$size. Ele é baixado uma vez e depois funciona offline.\n\nModelo: $model';
  }

  @override
  String get ocrDownloadPromptTitle => 'Baixar modelo de OCR?';

  @override
  String ocrFailed(String error) {
    return 'OCR falhou: $error';
  }

  @override
  String ocrModelApproxSize(int mb) {
    return '(~$mb MB)';
  }

  @override
  String get ocrNotAvailable =>
      'O OCR no dispositivo não está disponível nesta plataforma';

  @override
  String ocrResult(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'O OCR adicionou $count trechos de texto - o texto da página agora é selecionável',
      one:
          'O OCR adicionou 1 trecho de texto - o texto da página agora é selecionável',
      zero: 'O OCR não encontrou texto nessas páginas',
    );
    return '$_temp0';
  }

  @override
  String get ocrWebPromptBody =>
      'O OCR web descarrega um pequeno modelo de reconhecimento de texto (PP-OCRv5, cerca de 21 MB) e executa-o localmente com WebAssembly. As páginas do PDF ficam neste navegador; apenas os ficheiros do modelo são obtidos, na primeira utilização.';

  @override
  String get ocrWebPromptTitle => 'Executar OCR com IA neste navegador?';

  @override
  String get ocrWebStart => 'Iniciar OCR';

  @override
  String get ok => 'OK';

  @override
  String get paste => 'Colar';

  @override
  String get printPreviewFrom => 'De';

  @override
  String get printPreviewTo => 'Até';

  @override
  String get redo => 'Refazer';

  @override
  String get remove => 'Remover';

  @override
  String get rename => 'Renomear';

  @override
  String get reset => 'Redefinir';

  @override
  String get save => 'Salvar';

  @override
  String get settingsAbout => 'Sobre';

  @override
  String get settingsAppearance => 'Aparência';

  @override
  String get settingsCheckNow => 'Verificar agora';

  @override
  String get settingsLanguage => 'Idioma';

  @override
  String get settingsLanguageSystem => 'Padrão do sistema';

  @override
  String get settingsCheckingForUpdates => 'Verificando atualizações…';

  @override
  String get settingsCouldNotOpenDownload =>
      'Não foi possível abrir o download';

  @override
  String get settingsCouldNotOpenSystemSettings =>
      'Não foi possível abrir as configurações do sistema';

  @override
  String get settingsDeveloperTools => 'Ferramentas de desenvolvedor';

  @override
  String get settingsDeveloperToolsSubtitle =>
      'Métricas, logs, modos de renderização (F12)';

  @override
  String settingsDownloadVersion(String version) {
    return 'Baixar $version';
  }

  @override
  String get settingsOpenSettings => 'Abrir configurações';

  @override
  String settingsRecentCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lembrados',
      one: '1 lembrado',
      zero: 'Nenhum arquivo recente',
    );
    return '$_temp0';
  }

  @override
  String get settingsRecentFiles => 'Arquivos recentes';

  @override
  String get settingsSetUpAsDefault => 'Definir como aplicativo padrão';

  @override
  String get settingsSystem => 'Sistema';

  @override
  String get settingsSignatures => 'Signatures';

  @override
  String get settingsAatlTitle => 'Trust Adobe Approved Trust List';

  @override
  String get settingsAatlSubtitle =>
      'Downloads Adobe\'s list of trusted signing authorities from Adobe and checks for updates weekly. Nothing about your documents is sent.';

  @override
  String get signatureTrustAatlAction => 'Trust Adobe Approved Trust List';

  @override
  String get signatureTrustAatlExplanation =>
      'Downloads Adobe\'s list of trusted signing authorities from Adobe. Nothing about this document is sent.';

  @override
  String get settingsThemeDark => 'Escuro';

  @override
  String get settingsThemeLight => 'Claro';

  @override
  String get settingsThemeSystem => 'Sistema';

  @override
  String get settingsTitle => 'Configurações';

  @override
  String settingsUpToDate(String version) {
    return 'Você está na versão mais recente ($version).';
  }

  @override
  String settingsUpdateAvailable(String version, String currentVersion) {
    return 'A versão $version está disponível (você tem a $currentVersion).';
  }

  @override
  String get settingsUpdateFailed =>
      'Não foi possível verificar atualizações. Tente novamente mais tarde.';

  @override
  String settingsUpdateIdle(String name, String version) {
    return 'Você tem o $name $version.';
  }

  @override
  String get settingsNightlyUpdates => 'Atualizações noturnas';

  @override
  String get settingsNightlyUpdatesSubtitle =>
      'Receba notificações automáticas para compilações de teste do Windows/macOS não assinadas da main.';

  @override
  String get settingsWebNightly => 'Experimentar a app web nightly';

  @override
  String get settingsWebNightlySubtitle =>
      'Abre uma versão de teste da app web gerada todas as noites a partir de main. Arquivos, documentos recentes e configurações ficam separados em cada site.';

  @override
  String get settingsWebStable => 'Mudar para a app web estável';

  @override
  String get settingsWebStableSubtitle =>
      'Abre a versão atual. Arquivos, documentos recentes e configurações ficam separados em cada site.';

  @override
  String get settingsUpdates => 'Atualizações';

  @override
  String get settingsViewSource => 'Ver código-fonte no GitHub';

  @override
  String get settingsReportIssue => 'Relatar um problema no GitHub';

  @override
  String get settingsEmailFeedback => 'Enviar feedback por e-mail';

  @override
  String get undo => 'Desfazer';

  @override
  String get welcomeCopyName => 'Copiar nome';

  @override
  String get welcomeCopyPath => 'Copiar caminho';

  @override
  String get welcomeDropHeadline => 'Solte um PDF aqui';

  @override
  String get welcomeHeadline => 'Abra ou crie um PDF';

  @override
  String get welcomeNewDocument => 'Novo documento';

  @override
  String get welcomeOpen => 'Abrir';

  @override
  String get welcomeOpenInNewWindow => 'Abrir em uma nova janela';

  @override
  String get welcomeOpenPdf => 'Abrir um PDF';

  @override
  String get welcomePickAgainToReopen => 'Selecione novamente para reabrir';

  @override
  String get welcomePrivacy => 'Seus documentos nunca saem do seu dispositivo.';

  @override
  String get welcomeRecent => 'Recentes';

  @override
  String get welcomeSearchRecentFiles => 'Pesquisar arquivos recentes';

  @override
  String get welcomeNoMatchingRecentFiles =>
      'Nenhum arquivo recente corresponde à pesquisa';

  @override
  String get welcomeRemoveFromRecent => 'Remover dos recentes';

  @override
  String get welcomeSubtitle =>
      'Anote, preencha formulários, assine e edite texto.';

  @override
  String get welcomeTapToReopen => 'Toque para reabrir';

  @override
  String get welcomeViewAsGrid => 'Visualização em grade';

  @override
  String get welcomeViewAsList => 'Visualização em lista';

  @override
  String settingsDefaultAppSubtitle(String platform) {
    String _temp0 = intl.Intl.selectLogic(
      platform,
      {
        'web': 'Instale o aplicativo web e depois escolha-o para arquivos PDF.',
        'windows':
            'Abra as configurações de aplicativos padrão do Windows para PDFs.',
        'macos': 'Siga as etapas “Sempre abrir com” do Finder.',
        'linux':
            'Use as configurações de aplicativos padrão da sua área de trabalho.',
        'android':
            'Escolha o DartPDF ao abrir um PDF e depois toque em Sempre.',
        'ios':
            'Use Compartilhar ou Abrir em, no app Arquivos, para enviar PDFs para cá.',
        'other': 'Configure o manipulador de arquivos PDF do seu sistema.',
      },
    );
    return '$_temp0';
  }

  @override
  String settingsDefaultAppInstructions(String platform) {
    String _temp0 = intl.Intl.selectLogic(
      platform,
      {
        'web':
            'Instale o DartPDF pelo seu navegador primeiro. Depois use as configurações de manipulador de arquivos do navegador ou do sistema operacional para associar arquivos PDF ao aplicativo instalado.',
        'windows':
            'As Configurações do Windows abrirão em Aplicativos padrão. Pesquise por “.pdf” ou “PDF”, escolha o app de PDF atual e depois selecione o DartPDF.',
        'macos':
            'No Finder, selecione qualquer PDF, escolha Arquivo > Obter informações, expanda “Abrir com”, escolha o DartPDF e depois clique em “Alterar tudo…”.',
        'linux':
            'Abra as configurações de Aplicativos padrão da sua área de trabalho ou clique com o botão direito em um PDF no Arquivos, escolha Propriedades e defina o DartPDF como padrão para documentos PDF.',
        'android':
            'Abra um PDF pelo Arquivos ou Downloads, escolha o DartPDF no seletor de apps e depois selecione Sempre. Se outro app já abrir PDFs, limpe primeiro os padrões desse app nas Configurações do Android.',
        'ios':
            'O iOS não oferece um editor de PDF padrão global. Use Arquivos > Compartilhar ou pressione e segure um PDF e escolha Compartilhar/Abrir em, depois selecione o DartPDF.',
        'other':
            'Use as configurações do sistema para manipuladores de arquivos para associar documentos PDF ao DartPDF.',
      },
    );
    return '$_temp0';
  }

  @override
  String get ocrChipDownloadingModel => 'Baixando modelo de OCR…';

  @override
  String ocrChipDownloadingModelPercent(int percent) {
    return 'Baixando modelo $percent%';
  }

  @override
  String ocrChipRecognising(int page, int pageCount) {
    return 'OCR página $page de $pageCount';
  }

  @override
  String get ocrChipRecognisingText => 'Lendo texto…';

  @override
  String get ocrChipPreparing => 'Carregando modelo de OCR…';

  @override
  String get ocrChipFinishing => 'Concluindo OCR…';

  @override
  String get fileTypePdf => 'Documentos PDF';

  @override
  String get fileTypeImages => 'Imagens';

  @override
  String get fileTypeStampBundle => 'Carimbos do DartPDF';

  @override
  String get appSigKeyFileType => 'Chaves privadas RSA';

  @override
  String get appSigCertificateFileType => 'Certificados X.509';

  @override
  String get appSigErrorNoCertificateSelected =>
      'Selecione pelo menos um certificado X.509.';

  @override
  String appSigErrorInvalidCertificate(int index) {
    return 'O certificado $index não é um X.509 válido.';
  }

  @override
  String get appSigErrorKeyCertificateMismatch =>
      'A chave privada não corresponde a nenhum certificado RSA selecionado.';

  @override
  String get appSigErrorEncryptedKeyUnsupported =>
      'Chaves privadas criptografadas não são suportadas. Escolha uma chave RSA PKCS#1 ou PKCS#8 não criptografada.';

  @override
  String get appSigErrorKeyNotRsa =>
      'A chave privada não é uma chave RSA PKCS#1 ou PKCS#8 não criptografada.';

  @override
  String get appSigErrorNoCertificateFound =>
      'Nenhum certificado X.509 foi encontrado.';

  @override
  String get imageSourceTakePhoto => 'Tirar foto';

  @override
  String get imageSourceChooseFile => 'Escolher arquivo';

  @override
  String get imageSourceCameraFailed => 'Não foi possível tirar a foto';

  @override
  String get settingsCachedDocuments => 'Documentos em cache';

  @override
  String settingsCacheUsage(String used, String limit) {
    return '$used MiB de $limit MiB usados';
  }

  @override
  String settingsCacheExplanation(String limit) {
    return 'Arquivos maiores que $limit MiB não são armazenados em cache. A limpeza mantém a lista de recentes, os documentos abertos e as alterações não salvas; os arquivos em cache devem ser selecionados novamente para reabrir.';
  }

  @override
  String get settingsClearCachedDocuments => 'Limpar documentos em cache';

  @override
  String get settingsCacheUnavailable => 'Tamanho do cache indisponível';

  @override
  String get settingsCacheClearFailed =>
      'Não foi possível limpar os documentos em cache. Tente novamente.';

  @override
  String get editorMenuReduceFileSize => 'Reduzir tamanho do ficheiro…';

  @override
  String get reduceSizeEncrypted =>
      'Os PDF encriptados não podem ser otimizados.';

  @override
  String get reduceSizeIncomplete =>
      'Aguarde que o documento termine de carregar antes de reduzir o seu tamanho.';

  @override
  String get lineArtSuggestion =>
      'Este PDF guarda desenhos digitalizados como linhas vetoriais. Convertê-los em imagens torna-o mais pequeno e mais rápido de abrir.';

  @override
  String get lineArtSuggestionAction => 'Reduzir tamanho';

  @override
  String get whatsNew => 'Novidades';

  @override
  String get whatsNewInstalled => 'Instalada';

  @override
  String get whatsNewUnavailable =>
      'As notas de versão não estão disponíveis nesta compilação.';

  @override
  String whatsNewNightlyTickets(String version) {
    return 'Tickets desde a $version';
  }

  @override
  String whatsNewNightlyNoTickets(String version) {
    return 'Nenhum ticket novo desde a $version.';
  }

  @override
  String whatsNewNightlyNewer(String commit) {
    return 'De uma compilação noturna mais recente ($commit) do que esta.';
  }

  @override
  String get whatsNewNightlyUnavailable =>
      'Não foi possível carregar os tickets desta compilação noturna. Verifique sua conexão e tente novamente.';

  @override
  String incomingFilesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Abrir $count PDFs',
    );
    return '$_temp0';
  }

  @override
  String get incomingFilesMessage =>
      'Abrir cada arquivo em sua própria aba ou combiná-los em um novo documento? Arraste os arquivos para definir a ordem.';

  @override
  String get incomingFilesCombine => 'Combinar';

  @override
  String incomingFilesCombineTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Combinar $count PDFs',
    );
    return '$_temp0';
  }

  @override
  String get incomingFilesCombineMessage =>
      'Arraste os arquivos para definir a ordem da combinação.';

  @override
  String get appMenuNew => 'Novo';

  @override
  String get appMenuOpen => 'Abrir';

  @override
  String get appMenuPrint => 'Imprimir';

  @override
  String get appMenuSign => 'Assinar';

  @override
  String get appMenuRecent => 'Recentes';

  @override
  String get appMenuSeeAll => 'Ver tudo';

  @override
  String get appMenuExport => 'Exportar';

  @override
  String get appMenuMoreTools => 'Mais ferramentas';

  @override
  String get settingsTextRecognition => 'Text recognition';

  @override
  String get settingsAutoOcrTitle => 'Automatically OCR scans';

  @override
  String get settingsAutoOcrSubtitle =>
      'Adds a selectable, searchable text layer when you open a scanned document. Text is recognized on this device.';

  @override
  String get ocrAutoResult =>
      'Text recognized - this scan is now searchable and selectable. Automatic OCR can be turned off in Settings.';

  @override
  String get ocrAutoDocumentChanged =>
      'The pages changed while OCR was running, so no text layer was added. Choose OCR… from the menu to run it again.';

  @override
  String get ocrAutoOfferTitle => 'Keep automatic OCR on?';

  @override
  String get ocrAutoOfferMessage =>
      'This scan is now searchable and selectable. DartPDF can do this for every scanned document you open - text is recognized on this device. You can change this later in Settings.';

  @override
  String get ocrAutoOfferKeepOn => 'Keep on';

  @override
  String get ocrAutoOfferTurnOff => 'Turn off';

  @override
  String get ocrAutoTurnedOff =>
      'Automatic OCR is off. Choose OCR… from the menu to recognize text in a scan, or turn it back on in Settings.';

  @override
  String get launcherOfferTitle => 'Adicionar DartPDF aos aplicativos?';

  @override
  String get launcherOfferBody =>
      'Configure um atalho para encontrar o DartPDF na busca de aplicativos. O leitor de PDF padrão não será alterado.';

  @override
  String get launcherOfferRegister => 'Configurar atalho';

  @override
  String get launcherOfferLater => 'Agora não';

  @override
  String get launcherOfferNever => 'Não mostrar novamente';

  @override
  String get launcherOfferError =>
      'Não foi possível salvar a alteração. Tente novamente ou escolha “Agora não”.';

  @override
  String get editorMenuImportFormData =>
      'Importar dados de formulário ou comentários…';

  @override
  String get editorMenuExportFdf => 'Exportar dados de formulário como FDF…';

  @override
  String get editorMenuExportXfdf => 'Exportar dados de formulário como XFDF…';

  @override
  String get editorMenuExportXdp => 'Exportar como XDP…';

  @override
  String get fileTypeFormData => 'Dados de formulário (FDF, XFDF, XDP)';

  @override
  String get fileTypeCsv => 'Planilhas CSV';

  @override
  String get fileTypeXdp => 'Pacotes de formulário XDP';

  @override
  String editorImportedFormData(int fields, int comments) {
    return 'Dados de formulário importados – campos: $fields, comentários: $comments';
  }

  @override
  String get editorImportFormDataNothing =>
      'Nada nesse arquivo corresponde a este documento';

  @override
  String editorCouldNotImportFormData(String name, String error) {
    return 'Não foi possível importar $name: $error';
  }

  @override
  String get editorMenuFormData => 'Dados de formulário e comentários';

  @override
  String get paletteTermsReduceFileSize =>
      'comprimir;reduzir;diminuir tamanho;comprimir PDF';

  @override
  String get paletteTermsAddText =>
      'adicionar texto;digitar texto;caixa de texto';

  @override
  String get paletteTermsMarkupsList =>
      'comentários;revisão;registro;tabela;filtrar;exportar CSV;planilha;Excel';

  @override
  String get paletteTermsSignature =>
      'assinar;desenhar assinatura;assinatura manuscrita';

  @override
  String get tiledPdfTitle => 'Exportar PDF dividido em folhas';

  @override
  String get tiledPdfMargin => 'Margens (mm)';

  @override
  String get tiledPdfOverlap => 'Sobreposição (mm)';

  @override
  String get tiledPdfSizeBy => 'Tamanho';

  @override
  String get tiledPdfSizeByScale => 'Definir uma escala';

  @override
  String get tiledPdfSizeBySheets => 'Ajustar a um número de folhas';

  @override
  String get tiledPdfSheetCount => 'Número de folhas';

  @override
  String get tiledPdfOrientationAuto => 'Melhor ajuste';

  @override
  String tiledPdfLayout(int count, int columns, int rows, String scale) {
    return 'Folhas: $count ($columns na largura × $rows na altura) a $scale%';
  }

  @override
  String get tiledPdfFlattened =>
      'As anotações visíveis são incorporadas à cópia. O original continua editável.';

  @override
  String get tiledPdfInvalid =>
      'Confira a escala, as margens e a sobreposição. Um desenho pode ocupar até 999 folhas.';

  @override
  String get tiledPdfSourceUnsupported =>
      'Para dividir o desenho, o PDF deve estar totalmente carregado e sem criptografia.';

  @override
  String get crashTitle => 'O DartPDF falhou da última vez';

  @override
  String get crashQuestion =>
      'Enviar este relatório para ajudar a corrigir o problema? Só estas informações serão enviadas.';

  @override
  String get crashSend => 'Enviar';

  @override
  String get crashDecline => 'Não enviar';

  @override
  String get crashSent => 'Relatório de falha enviado';

  @override
  String get crashFailure =>
      'Não foi possível enviar o relatório. Verifique sua conexão e tente de novo.';

  @override
  String get privacyPolicy => 'Política de privacidade';

  @override
  String get crashWebTitle => 'Ocorreu um erro no DartPDF da última vez';
}
