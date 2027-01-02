// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get layoutChoiceTitle =>
      'Elige la disposición de las barras de herramientas';

  @override
  String get layoutChoiceNew => 'Nueva disposición';

  @override
  String get layoutChoiceNewDescription =>
      'Todas las herramientas a la vista en barras fijas encima de la página.';

  @override
  String get layoutChoiceUseNew => 'Usar la nueva disposición';

  @override
  String get layoutChoiceOld => 'Disposición anterior';

  @override
  String get layoutChoiceOldDescription =>
      'Un grupo de herramientas a la vez en barras que flotan sobre la página.';

  @override
  String get layoutChoiceUseOld => 'Usar la disposición anterior';

  @override
  String layoutChoiceFooter(String setting) {
    return 'Puedes cambiarlo en Configuración: $setting';
  }

  @override
  String get updateSkipVersion => 'Omitir esta versión';

  @override
  String get settingsUpdateSkipped =>
      'Esta versión se ha omitido. No volverás a recibir avisos sobre ella, pero puedes instalarla aquí.';

  @override
  String get add => 'Añadir';

  @override
  String get appSigAddLogo => 'Añadir logotipo…';

  @override
  String appSigAllPages(int pageCount) {
    return 'Las $pageCount páginas';
  }

  @override
  String get appSigAppearance => 'Apariencia';

  @override
  String get appSigAppearanceDescription =>
      'La firma se dibuja donde la coloques. El nombre del firmante y los detalles siempre se muestran; puedes añadir una marca dibujada a mano y un logotipo de fondo.';

  @override
  String appSigApplyTo(String label) {
    return 'Aplicar a: $label';
  }

  @override
  String get appSigApplyToPages => 'Aplicar a páginas…';

  @override
  String get appSigChooseCertificate => 'Elegir archivo de certificado…';

  @override
  String get appSigChooseKeyDescription =>
      'Elige tu clave privada (RSA, PEM o DER) y su archivo de certificado. La clave solo se usa para firmar y nunca se guarda.';

  @override
  String get appSigChoosePngOrJpeg => 'Elige una imagen PNG o JPEG.';

  @override
  String get appSigChoosePrivateKey => 'Elegir clave privada…';

  @override
  String get appSigContactInfo => 'Información de contacto';

  @override
  String get appSigCouldNotCaptureSignature => 'No se pudo capturar la firma.';

  @override
  String appSigCouldNotReadCertificate(String error) {
    return 'No se pudo leer el certificado: $error';
  }

  @override
  String appSigCouldNotReadKey(String error) {
    return 'No se pudo leer la clave: $error';
  }

  @override
  String get appSigCreateOnDevice => 'Crear una firma en este dispositivo';

  @override
  String appSigDate(String date) {
    return 'Fecha: $date';
  }

  @override
  String get appSigDigitallySign => 'Firmar digitalmente';

  @override
  String get appSigDrawSignature => 'Dibujar firma…';

  @override
  String get appSigFieldHelper =>
      'Déjalo en blanco para crear un nuevo campo de firma.';

  @override
  String get appSigFieldLabel => 'Campo de firma existente (opcional)';

  @override
  String appSigIdentitySubtitle(
      int count, String validFrom, String validUntil) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count certificados',
      one: '1 certificado',
    );
    return '$_temp0 · válido del $validFrom al $validUntil';
  }

  @override
  String get appSigIntro =>
      'Una firma digital demuestra que firmaste este documento y que no se ha modificado desde entonces. Elige cómo quieres firmar.';

  @override
  String get appSigKeyOrCertUnreadable =>
      'No se pudo leer la clave o el certificado seleccionados.';

  @override
  String get appSigKeylessDescription =>
      'Lo más sencillo. Confirmamos que eres tú por correo electrónico y firmamos por ti, con una marca de tiempo de confianza. No hay nada que instalar ni configurar.';

  @override
  String get appSigKeylessIdentity => 'Identidad sin clave';

  @override
  String get appSigKeylessPublicLogNote =>
      'Tu dirección de correo electrónico se guardará en el PDF firmado y en el registro público permanente de Sigstore.';

  @override
  String get appSigKeylessSignInExpired =>
      'Tu sesión sin clave ha caducado. Vuelve a iniciar sesión.';

  @override
  String appSigKeylessSignInFailed(String failure) {
    return 'Error al iniciar sesión sin clave: $failure';
  }

  @override
  String get appSigKeylessSubtitle =>
      'Sin clave · con marca de tiempo · validez desconocida';

  @override
  String get appSigKeylessWebNote =>
      'Iniciar sesión con tu correo electrónico es la forma más sencilla: está disponible en las apps de escritorio y móviles de DartPDF. Por motivos de seguridad no puede ejecutarse en un navegador web.';

  @override
  String get appSigLocation => 'Ubicación';

  @override
  String get appSigLogoAdded => 'Logotipo añadido ✓';

  @override
  String appSigPagesRange(int start, int end) {
    return 'Páginas $start–$end';
  }

  @override
  String get appSigPreviewNote =>
      'Vista previa: el cuadro firmado puede diferir ligeramente.';

  @override
  String get appSigReason => 'Motivo';

  @override
  String appSigReasonLine(String reason) {
    return 'Motivo: $reason';
  }

  @override
  String get appSigRemoveLogo => 'Quitar logotipo';

  @override
  String get appSigRemoveSignature => 'Quitar firma';

  @override
  String get appSigSelfSignedDescription =>
      'No se necesita iniciar sesión ni archivos. Ideal para uso personal: se guarda en este dispositivo para la próxima vez. Algunos lectores de PDF la mostrarán como «firmada, validez desconocida», lo cual es normal para una firma que creas tú mismo.';

  @override
  String get appSigSelfSignedIdentity => 'Identidad autofirmada';

  @override
  String get appSigSelfSignedSubtitle => 'Autofirmada · validez desconocida';

  @override
  String get appSigShowSignatureOnPages => 'Mostrar la firma en las páginas';

  @override
  String get appSigSign => 'Firmar';

  @override
  String get appSigSignInWithEmail =>
      'Iniciar sesión con tu correo electrónico';

  @override
  String get appSigSignatureAdded => 'Firma añadida ✓';

  @override
  String appSigSignedBy(String signerName) {
    return 'Firmado digitalmente por $signerName';
  }

  @override
  String get appSigSigner => 'Firmante';

  @override
  String get appSigSigningYouIn => 'Iniciando tu sesión…';

  @override
  String get appSigThisPageOnly => 'Solo esta página';

  @override
  String get appSigUseOwnCertificate => 'Usar tu propio certificado';

  @override
  String get appSigUseOwnCertificateSubtitle =>
      'Para un certificado de firma de tu organización';

  @override
  String get appSigX509Signer => 'Firmante X.509';

  @override
  String get apply => 'Aplicar';

  @override
  String get cancel => 'Cancelar';

  @override
  String get clear => 'Borrar';

  @override
  String get close => 'Cerrar';

  @override
  String get copy => 'Copiar';

  @override
  String get cut => 'Cortar';

  @override
  String get delete => 'Eliminar';

  @override
  String get done => 'Listo';

  @override
  String get edit => 'Editar';

  @override
  String editorAddDroppedMessage(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '¿Abrir estos $count PDF en una pestaña nueva o insertar sus páginas en «$title»?',
      one:
          '¿Abrir este PDF en una pestaña nueva o insertar sus páginas en «$title»?',
    );
    return '$_temp0';
  }

  @override
  String editorAddDroppedTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Añadir PDF soltados',
      one: 'Añadir PDF soltado',
    );
    return '$_temp0';
  }

  @override
  String get editorAnnotationTextCopied => 'Texto de la anotación copiado';

  @override
  String get editorAppMenuTooltip => 'Menú de DartPDF';

  @override
  String get editorCancelOcr => 'Cancelar OCR';

  @override
  String get editorClearRecentFiles => 'Borrar archivos recientes';

  @override
  String get editorCloseAll => 'Cerrar todo';

  @override
  String get editorCloseOthers => 'Cerrar las demás';

  @override
  String get editorCloseTab => 'Cerrar pestaña';

  @override
  String get editorSortTabsByName => 'Ordenar pestañas por nombre';

  @override
  String get editorCloseTabsToRight => 'Cerrar pestañas a la derecha';

  @override
  String get editorCompareFailedTitle => 'Error en la comparación';

  @override
  String editorCompareTitle(String title) {
    return 'Comparar: $title';
  }

  @override
  String get editorCopiedToClipboard => 'Copiado al portapapeles';

  @override
  String get editorCopySelectedTextTooltip => 'Copiar texto seleccionado (⌘C)';

  @override
  String get editorCopyText => 'Copiar texto';

  @override
  String editorCouldNotExport(String title) {
    return 'No se pudo exportar $title';
  }

  @override
  String editorCouldNotImportStamps(String error) {
    return 'No se pudieron importar los sellos: $error';
  }

  @override
  String editorCouldNotInsertDropped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'No se pudieron insertar los PDF soltados',
      one: 'No se pudo insertar el PDF soltado',
    );
    return '$_temp0';
  }

  @override
  String get editorOpenNoSpace =>
      'No hay suficiente espacio libre en este dispositivo. Libera espacio e inténtalo de nuevo.';

  @override
  String get editorOpenUnreadable =>
      'DartPDF no pudo leer el archivo. Si está guardado en línea, comprueba tu conexión y vuelve a abrirlo o compartirlo.';

  @override
  String editorCouldNotOpenDetail(String title, String error) {
    return 'No se pudo abrir $title\n$error';
  }

  @override
  String get editorCouldNotOpenFolder =>
      'No se pudo abrir la carpeta contenedora';

  @override
  String editorCouldNotOpenSecond(String error) {
    return 'No se pudo abrir el segundo archivo\n$error';
  }

  @override
  String editorCouldNotOpenSelected(String error) {
    return 'No se pudo abrir el archivo seleccionado\n$error';
  }

  @override
  String editorCouldNotOpenUrl(String url) {
    return 'No se pudo abrir $url';
  }

  @override
  String editorCouldNotPrint(String title) {
    return 'No se pudo imprimir $title';
  }

  @override
  String editorCouldNotReopen(String title) {
    return 'No se pudo volver a abrir $title';
  }

  @override
  String editorReopenFilesUnavailable(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count documentos de tu última sesión ya no están disponibles. Puede que se hayan movido, renombrado o eliminado.',
      one:
          '$title ya no está disponible. Puede que se haya movido, renombrado o eliminado.',
    );
    return '$_temp0';
  }

  @override
  String editorSaveOriginUnavailable(String title) {
    return 'No se pudo guardar $title en su ubicación original. Puede que se haya movido o eliminado. Elige dónde guardarlo.';
  }

  @override
  String editorCouldNotSign(String error) {
    return 'No se pudo firmar digitalmente: $error';
  }

  @override
  String get editorDiscard => 'Descartar';

  @override
  String get editorDiscardChangesTitle => '¿Descartar cambios?';

  @override
  String get editorDocumentSigned => 'Documento firmado digitalmente';

  @override
  String get editorDownload => 'Descargar';

  @override
  String editorAddDroppedFileTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Añadir los archivos soltados',
      one: 'Añadir el archivo soltado',
    );
    return '$_temp0';
  }

  @override
  String editorAddDroppedFileMessage(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '¿Abrir estos $count archivos en pestañas nuevas o insertarlos en «$title»?',
      one: '¿Abrir este archivo en una pestaña nueva o insertarlo en «$title»?',
    );
    return '$_temp0';
  }

  @override
  String incomingMixedOpen(int count) {
    return 'Abrir $count archivos';
  }

  @override
  String incomingMixedCombine(int count) {
    return 'Combinar $count archivos';
  }

  @override
  String get fileTypePdfsAndPictures => 'PDF e imágenes';

  @override
  String get editorPictureUnreadable =>
      'DartPDF no pudo leer esta imagen. Puede que esté dañada.';

  @override
  String get editorDropToOpen => 'Suelta un PDF o una imagen para abrirlo';

  @override
  String get editorDropToOpenOrInsert =>
      'Suelta un PDF o una imagen para abrirlo o insertarlo';

  @override
  String get editorInsertPages => 'Insertar páginas';

  @override
  String editorInsertedButFailed(int count, String files) {
    return 'Se insertaron $count; no se pudieron leer $files';
  }

  @override
  String editorInsertedIntoTitle(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count PDF insertados en $title',
      one: 'Páginas insertadas en $title',
    );
    return '$_temp0';
  }

  @override
  String editorInvalidLink(String uri) {
    return 'Enlace no válido: $uri';
  }

  @override
  String get editorJavaScriptIgnored =>
      'Este documento intentó ejecutar JavaScript (ignorado)';

  @override
  String get editorLoadingFullDocument => 'Cargando el documento completo';

  @override
  String get editorMenuCompareWith => 'Comparar con…';

  @override
  String get editorMenuDigitallySign => 'Firmar digitalmente…';

  @override
  String get editorMenuDigitallySigning => 'Firmando digitalmente…';

  @override
  String get editorMenuExportImage => 'Exportar página como imagen…';

  @override
  String get editorMenuNewDocument => 'Nuevo documento…';

  @override
  String get editorMenuNewWindow => 'Nueva ventana';

  @override
  String get editorMoveToNewWindow => 'Mover a una ventana nueva';

  @override
  String get editorUnableToOpenNewWindow =>
      'No se pudo abrir una ventana nueva';

  @override
  String get editorMenuOcr => 'OCR…';

  @override
  String get editorMenuOpen => 'Abrir un PDF…';

  @override
  String get editorMenuPrint => 'Imprimir…';

  @override
  String get editorMenuSaveAs => 'Guardar como…';

  @override
  String get editorMenuScanDocument => 'Escanear a un nuevo documento…';

  @override
  String get editorMenuInsertDocument => 'Insertar documento…';

  @override
  String get editorMenuInsertScan => 'Insertar escaneo…';

  @override
  String get editorScanFailed => 'No se pudo escanear el documento.';

  @override
  String get editorInsertedScan => 'Páginas escaneadas insertadas.';

  @override
  String get editorMenuSettings => 'Configuración';

  @override
  String get editorMenuSectionFile => 'Archivo';

  @override
  String get editorMenuSectionDocument => 'Este documento';

  @override
  String get editorMenuSectionApp => 'Aplicación';

  @override
  String get editorMenuReadOnly => 'Solo lectura';

  @override
  String get editorMenuSearchActions => 'Buscar acciones…';

  @override
  String get paletteHint => 'Busca acciones, herramientas y paneles';

  @override
  String get paletteNoMatch => 'Ningún comando coincide';

  @override
  String get paletteKeyHints => '↑↓ mover · ⏎ ejecutar · esc cerrar';

  @override
  String paletteCount(int count) {
    return '$count comandos';
  }

  @override
  String paletteCountFiltered(int count, int total) {
    return '$count de $total';
  }

  @override
  String get paletteSourceMenu => 'Menú';

  @override
  String get paletteSourcePanel => 'Panel';

  @override
  String get paletteSourceView => 'Vista';

  @override
  String get paletteSourceFile => 'Archivo';

  @override
  String paletteSourceTool(String group) {
    return 'Herramienta $group';
  }

  @override
  String get paletteNeedsDocument => 'Requiere un documento abierto';

  @override
  String editorNamedAction(String name) {
    return 'Acción con nombre: $name';
  }

  @override
  String get editorNoRecentFiles => 'No hay archivos recientes';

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
      'Abre un documento antes de ejecutar el OCR';

  @override
  String get editorOpenFailedTitle => 'Error al abrir';

  @override
  String editorOpenInNewTab(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Abrir en pestañas nuevas',
      one: 'Abrir en pestaña nueva',
    );
    return '$_temp0';
  }

  @override
  String get editorOpenPdfNewTab => 'Abrir PDF en una pestaña nueva';

  @override
  String get editorOpenRecent => 'Abrir reciente';

  @override
  String get editorViewAllRecentFiles => 'Ver todos los archivos recientes…';

  @override
  String get editorOpenTabs => 'Pestañas abiertas';

  @override
  String get editorOpeningDocumentSemantic => 'Abriendo documento';

  @override
  String get editorOpeningPdf => 'Abriendo PDF…';

  @override
  String editorOpeningTitle(String title) {
    return 'Abriendo $title…';
  }

  @override
  String editorPageNumber(int number) {
    return 'Página $number';
  }

  @override
  String get editorPreviewComparison => 'Comparación';

  @override
  String get editorPreviewCouldNotOpen => 'No se pudo abrir';

  @override
  String get editorPreviewOpening => 'Abriendo';

  @override
  String get editorPreviewPdf => 'PDF';

  @override
  String editorRecoveredUnsavedChanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Se recuperaron los cambios sin guardar de $count documentos de la última sesión.',
      one: 'Se recuperaron los cambios sin guardar de la última sesión.',
    );
    return '$_temp0';
  }

  @override
  String get editorSignatureRemoved => 'Firma eliminada';

  @override
  String get editorSnapshotCopied => 'Captura copiada al portapapeles';

  @override
  String get editorSnapshotCopyFailed =>
      'No se pudo copiar la captura al portapapeles';

  @override
  String get editorSearchTabs => 'Buscar pestañas';

  @override
  String get editorClearTabSearch => 'Borrar búsqueda';

  @override
  String get editorNoMatchingTabs => 'No hay pestañas que coincidan';

  @override
  String get editorTabs => 'Pestañas';

  @override
  String editorTabsOpenCount(int count) {
    return '$count abiertas';
  }

  @override
  String get editorSelectTabs => 'Seleccionar pestañas';

  @override
  String get editorCloseSelectedTabs => 'Cerrar seleccionadas';

  @override
  String get editorSaveCopies => 'Guardar copias';

  @override
  String editorTabsNotShared(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'No se pudieron leer $count pestañas y se omitieron.',
      one: 'No se pudo leer 1 pestaña y se omitió.',
    );
    return '$_temp0';
  }

  @override
  String editorUnsavedChangesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count documentos tienen cambios sin guardar.',
      one: 'Un documento tiene cambios sin guardar.',
    );
    return '$_temp0';
  }

  @override
  String editorUnsupportedAction(String type) {
    return 'Acción no admitida: $type';
  }

  @override
  String get editorUntitled => 'Sin título';

  @override
  String editorUpdateAvailable(String version) {
    return 'DartPDF $version está disponible.';
  }

  @override
  String get editorUpdateLater => 'Más tarde';

  @override
  String get updateInstallNow => 'Actualizar ahora';

  @override
  String get updateDownloadingTitle => 'Descargando actualización';

  @override
  String get updatePreparing => 'Preparando…';

  @override
  String updateDownloadingPercent(int percent) {
    return 'Descargando… $percent%';
  }

  @override
  String get updateRestarting => 'Reiniciando para completar la actualización…';

  @override
  String get updateHandedOff =>
      'Actualización descargada. Abriendo el instalador…';

  @override
  String updateFailed(String error) {
    return 'Error en la actualización: $error';
  }

  @override
  String get editorViewAllTabs => 'Ver todas las pestañas';

  @override
  String imgExportDpiValue(int dpi) {
    return '$dpi ppp';
  }

  @override
  String get imgExportExport => 'Exportar';

  @override
  String get imgExportFormat => 'Formato';

  @override
  String get imgExportResolution => 'Resolución';

  @override
  String get imgExportTitle => 'Exportar página como imagen';

  @override
  String get newDocCreate => 'Crear';

  @override
  String get newDocLandscape => 'Horizontal';

  @override
  String get newDocOrientation => 'Orientación';

  @override
  String get newDocPageSize => 'Tamaño de página';

  @override
  String get newDocPortrait => 'Vertical';

  @override
  String get newDocTitle => 'Nuevo documento';

  @override
  String get none => 'Ninguno';

  @override
  String get ocrAlreadyRunning =>
      'El OCR ya se está ejecutando: espera a que termine o cancélalo';

  @override
  String get ocrBrowserInitFailed =>
      'No se pudo inicializar el OCR del navegador';

  @override
  String get ocrCancelled => 'OCR cancelado';

  @override
  String ocrCancelledAfterSpans(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'OCR cancelado tras $count fragmentos de texto',
      one: 'OCR cancelado tras 1 fragmento de texto',
    );
    return '$_temp0';
  }

  @override
  String get ocrDownload => 'Descargar';

  @override
  String ocrDownloadFailed(String error) {
    return 'No se pudo descargar el modelo de OCR: $error';
  }

  @override
  String ocrDownloadPromptBody(String size, String model) {
    return 'Añadir una capa de texto seleccionable requiere el modelo de OCR en el dispositivo$size. Se descarga una vez y luego funciona sin conexión.\n\nModelo: $model';
  }

  @override
  String get ocrDownloadPromptTitle => '¿Descargar el modelo de OCR?';

  @override
  String ocrFailed(String error) {
    return 'Error en el OCR: $error';
  }

  @override
  String ocrModelApproxSize(int mb) {
    return '(~$mb MB)';
  }

  @override
  String get ocrNotAvailable =>
      'El OCR en el dispositivo no está disponible en esta plataforma';

  @override
  String ocrResult(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'El OCR añadió $count fragmentos de texto: el texto de la página ahora se puede seleccionar',
      one:
          'El OCR añadió 1 fragmento de texto: el texto de la página ahora se puede seleccionar',
      zero: 'El OCR no encontró texto en estas páginas',
    );
    return '$_temp0';
  }

  @override
  String get ocrWebPromptBody =>
      'El OCR web descarga un pequeño modelo de reconocimiento de texto (PP-OCRv5, unos 21 MB) y lo ejecuta localmente con WebAssembly. Las páginas del PDF permanecen en este navegador; solo se descargan los archivos del modelo la primera vez.';

  @override
  String get ocrWebPromptTitle => '¿Ejecutar OCR con IA en este navegador?';

  @override
  String get ocrWebStart => 'Iniciar OCR';

  @override
  String get ok => 'Aceptar';

  @override
  String get paste => 'Pegar';

  @override
  String get printPreviewFrom => 'Desde';

  @override
  String get printPreviewTo => 'Hasta';

  @override
  String get redo => 'Rehacer';

  @override
  String get remove => 'Quitar';

  @override
  String get rename => 'Cambiar nombre';

  @override
  String get reset => 'Restablecer';

  @override
  String get save => 'Guardar';

  @override
  String get settingsAbout => 'Acerca de';

  @override
  String get settingsAppearance => 'Apariencia';

  @override
  String get settingsCheckNow => 'Comprobar ahora';

  @override
  String get settingsLanguage => 'Idioma';

  @override
  String get settingsLanguageSystem => 'Predeterminado del sistema';

  @override
  String get settingsCheckingForUpdates => 'Buscando actualizaciones…';

  @override
  String get settingsCouldNotOpenDownload => 'No se pudo abrir la descarga';

  @override
  String get settingsCouldNotOpenSystemSettings =>
      'No se pudo abrir la configuración del sistema';

  @override
  String get settingsDeveloperTools => 'Herramientas para desarrolladores';

  @override
  String get settingsDeveloperToolsSubtitle =>
      'Métricas, registros, modos de renderizado (F12)';

  @override
  String settingsDownloadVersion(String version) {
    return 'Descargar $version';
  }

  @override
  String get settingsOpenSettings => 'Abrir configuración';

  @override
  String settingsRecentCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recordados',
      one: '1 recordado',
      zero: 'No hay archivos recientes',
    );
    return '$_temp0';
  }

  @override
  String get settingsRecentFiles => 'Archivos recientes';

  @override
  String get settingsSetUpAsDefault =>
      'Configurar como aplicación predeterminada';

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
  String get settingsThemeDark => 'Oscuro';

  @override
  String get settingsThemeLight => 'Claro';

  @override
  String get settingsThemeSystem => 'Sistema';

  @override
  String get settingsTitle => 'Configuración';

  @override
  String settingsUpToDate(String version) {
    return 'Tienes la última versión ($version).';
  }

  @override
  String settingsUpdateAvailable(String version, String currentVersion) {
    return 'La versión $version está disponible (tienes la $currentVersion).';
  }

  @override
  String get settingsUpdateFailed =>
      'No se pudieron comprobar las actualizaciones. Inténtalo de nuevo más tarde.';

  @override
  String settingsUpdateIdle(String name, String version) {
    return 'Tienes $name $version.';
  }

  @override
  String get settingsNightlyUpdates => 'Actualizaciones nocturnas';

  @override
  String get settingsNightlyUpdatesSubtitle =>
      'Recibe notificaciones automáticas de actualizaciones para compilaciones de prueba de Windows/macOS sin firmar desde main.';

  @override
  String get settingsWebNightly => 'Probar la app web nightly';

  @override
  String get settingsWebNightlySubtitle =>
      'Abre una versión de prueba de la app web compilada cada noche desde main. Los archivos, documentos recientes y ajustes se guardan por separado en cada sitio.';

  @override
  String get settingsWebStable => 'Cambiar a la app web estable';

  @override
  String get settingsWebStableSubtitle =>
      'Abre la versión actual. Los archivos, documentos recientes y ajustes se guardan por separado en cada sitio.';

  @override
  String get settingsUpdates => 'Actualizaciones';

  @override
  String get settingsViewSource => 'Ver el código fuente en GitHub';

  @override
  String get settingsReportIssue => 'Informar de un problema en GitHub';

  @override
  String get settingsEmailFeedback => 'Enviar comentarios por correo';

  @override
  String get undo => 'Deshacer';

  @override
  String get welcomeCopyName => 'Copiar nombre';

  @override
  String get welcomeCopyPath => 'Copiar ruta';

  @override
  String get welcomeDropHeadline => 'Suelta un PDF aquí';

  @override
  String get welcomeHeadline => 'Abre o crea un PDF';

  @override
  String get welcomeNewDocument => 'Nuevo documento';

  @override
  String get welcomeOpen => 'Abrir';

  @override
  String get welcomeOpenInNewWindow => 'Abrir en una ventana nueva';

  @override
  String get welcomeOpenPdf => 'Abrir un PDF';

  @override
  String get welcomePickAgainToReopen =>
      'Selecciónalo de nuevo para volver a abrirlo';

  @override
  String get welcomePrivacy => 'Tus documentos nunca salen de tu dispositivo.';

  @override
  String get welcomeRecent => 'Recientes';

  @override
  String get welcomeSearchRecentFiles => 'Buscar en archivos recientes';

  @override
  String get welcomeNoMatchingRecentFiles =>
      'Ningún archivo reciente coincide con la búsqueda';

  @override
  String get welcomeRemoveFromRecent => 'Quitar de recientes';

  @override
  String get welcomeSubtitle =>
      'Anota, rellena formularios, firma y edita texto.';

  @override
  String get welcomeTapToReopen => 'Toca para volver a abrir';

  @override
  String get welcomeViewAsGrid => 'Vista de cuadrícula';

  @override
  String get welcomeViewAsList => 'Vista de lista';

  @override
  String settingsDefaultAppSubtitle(String platform) {
    String _temp0 = intl.Intl.selectLogic(
      platform,
      {
        'web':
            'Instala la aplicación web y luego elígela para los archivos PDF.',
        'windows':
            'Abre la configuración de aplicaciones predeterminadas de Windows para los PDF.',
        'macos': 'Sigue los pasos «Abrir siempre con» del Finder.',
        'linux':
            'Usa la configuración de aplicaciones predeterminadas de tu escritorio.',
        'android': 'Elige DartPDF al abrir un PDF y luego toca Siempre.',
        'ios':
            'Usa Compartir o Abrir en desde Archivos para enviar los PDF aquí.',
        'other': 'Configura el gestor de archivos PDF de tu sistema.',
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
            'Instala DartPDF desde tu navegador primero. Luego usa la configuración del gestor de archivos del navegador o del sistema operativo para asociar los archivos PDF con la aplicación instalada.',
        'windows':
            'La configuración de Windows se abrirá en Aplicaciones predeterminadas. Busca «.pdf» o «PDF», elige la aplicación de PDF actual y luego selecciona DartPDF.',
        'macos':
            'En el Finder, selecciona cualquier PDF, elige Archivo > Obtener información, expande «Abrir con», elige DartPDF y luego haz clic en «Cambiar todo…».',
        'linux':
            'Abre la configuración de tu escritorio para Aplicaciones predeterminadas, o haz clic derecho en un PDF en Archivos, elige Propiedades y establece DartPDF como predeterminada para los documentos PDF.',
        'android':
            'Abre un PDF desde Archivos o Descargas, elige DartPDF en el selector de aplicaciones y luego selecciona Siempre. Si otra aplicación ya abre los PDF, borra primero los valores predeterminados de esa aplicación en la configuración de Android.',
        'ios':
            'iOS no ofrece un editor de PDF predeterminado global. Usa Archivos > Compartir, o mantén pulsado un PDF y elige Compartir/Abrir en, luego selecciona DartPDF.',
        'other':
            'Usa la configuración del sistema para gestores de archivos y asociar los documentos PDF con DartPDF.',
      },
    );
    return '$_temp0';
  }

  @override
  String get ocrChipDownloadingModel => 'Descargando el modelo de OCR…';

  @override
  String ocrChipDownloadingModelPercent(int percent) {
    return 'Descargando el modelo $percent%';
  }

  @override
  String ocrChipRecognising(int page, int pageCount) {
    return 'OCR página $page de $pageCount';
  }

  @override
  String get ocrChipRecognisingText => 'Leyendo texto…';

  @override
  String get ocrChipPreparing => 'Cargando modelo OCR…';

  @override
  String get ocrChipFinishing => 'Finalizando el OCR…';

  @override
  String get fileTypePdf => 'Documentos PDF';

  @override
  String get fileTypeImages => 'Imágenes';

  @override
  String get fileTypeStampBundle => 'Sellos de DartPDF';

  @override
  String get appSigKeyFileType => 'Claves privadas RSA';

  @override
  String get appSigCertificateFileType => 'Certificados X.509';

  @override
  String get appSigErrorNoCertificateSelected =>
      'Selecciona al menos un certificado X.509.';

  @override
  String appSigErrorInvalidCertificate(int index) {
    return 'El certificado $index no es un X.509 válido.';
  }

  @override
  String get appSigErrorKeyCertificateMismatch =>
      'La clave privada no coincide con ningún certificado RSA seleccionado.';

  @override
  String get appSigErrorEncryptedKeyUnsupported =>
      'Las claves privadas cifradas no son compatibles. Elige una clave RSA PKCS#1 o PKCS#8 sin cifrar.';

  @override
  String get appSigErrorKeyNotRsa =>
      'La clave privada no es una clave RSA PKCS#1 o PKCS#8 sin cifrar.';

  @override
  String get appSigErrorNoCertificateFound =>
      'No se encontraron certificados X.509.';

  @override
  String get imageSourceTakePhoto => 'Hacer foto';

  @override
  String get imageSourceChooseFile => 'Elegir archivo';

  @override
  String get imageSourceCameraFailed => 'No se pudo hacer la foto';

  @override
  String get settingsCachedDocuments => 'Documentos en caché';

  @override
  String settingsCacheUsage(String used, String limit) {
    return '$used MiB de $limit MiB usados';
  }

  @override
  String settingsCacheExplanation(String limit) {
    return 'Los archivos de más de $limit MiB no se guardan en caché. Al borrar se conservan la lista de recientes, los documentos abiertos y los cambios sin guardar; tendrás que seleccionar de nuevo los archivos para abrirlos.';
  }

  @override
  String get settingsClearCachedDocuments => 'Borrar documentos en caché';

  @override
  String get settingsCacheUnavailable => 'Tamaño de caché no disponible';

  @override
  String get settingsCacheClearFailed =>
      'No se pudieron borrar los documentos en caché. Inténtalo de nuevo.';

  @override
  String get editorMenuReduceFileSize => 'Reducir tamaño del archivo…';

  @override
  String get reduceSizeEncrypted => 'Los PDF cifrados no se pueden optimizar.';

  @override
  String get reduceSizeIncomplete =>
      'Espera a que el documento termine de cargarse antes de reducir su tamaño.';

  @override
  String get lineArtSuggestion =>
      'Este PDF guarda dibujos escaneados como líneas vectoriales. Convertirlos en imágenes lo hace más pequeño y más rápido de abrir.';

  @override
  String get lineArtSuggestionAction => 'Reducir tamaño';

  @override
  String get whatsNew => 'Novedades';

  @override
  String get whatsNewInstalled => 'Instalada';

  @override
  String get whatsNewUnavailable =>
      'Las notas de la versión no están disponibles en esta compilación.';

  @override
  String whatsNewNightlyTickets(String version) {
    return 'Tickets desde $version';
  }

  @override
  String whatsNewNightlyNoTickets(String version) {
    return 'No hay tickets nuevos desde $version.';
  }

  @override
  String whatsNewNightlyNewer(String commit) {
    return 'De una compilación nocturna más reciente ($commit) que esta.';
  }

  @override
  String get whatsNewNightlyUnavailable =>
      'No se pudieron cargar los tickets de esta compilación nocturna. Comprueba tu conexión e inténtalo de nuevo.';

  @override
  String incomingFilesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Abrir $count PDF',
    );
    return '$_temp0';
  }

  @override
  String get incomingFilesMessage =>
      '¿Abrir cada archivo en su propia pestaña o combinarlos en un documento nuevo? Arrastra los archivos para elegir el orden.';

  @override
  String get incomingFilesCombine => 'Combinar';

  @override
  String incomingFilesCombineTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Combinar $count PDF',
    );
    return '$_temp0';
  }

  @override
  String get incomingFilesCombineMessage =>
      'Arrastra los archivos para elegir el orden en que se combinan.';

  @override
  String get appMenuNew => 'Nuevo';

  @override
  String get appMenuOpen => 'Abrir';

  @override
  String get appMenuPrint => 'Imprimir';

  @override
  String get appMenuSign => 'Firmar';

  @override
  String get appMenuRecent => 'Recientes';

  @override
  String get appMenuSeeAll => 'Ver todo';

  @override
  String get appMenuExport => 'Exportar';

  @override
  String get appMenuMoreTools => 'Más herramientas';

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
  String get launcherOfferTitle => '¿Añadir DartPDF a las aplicaciones?';

  @override
  String get launcherOfferBody =>
      'Configura un acceso para encontrar DartPDF en la búsqueda de aplicaciones. El lector PDF predeterminado no cambiará.';

  @override
  String get launcherOfferRegister => 'Configurar acceso';

  @override
  String get launcherOfferLater => 'Ahora no';

  @override
  String get launcherOfferNever => 'No volver a mostrar';

  @override
  String get launcherOfferError =>
      'No se pudo guardar este cambio. Inténtalo de nuevo o elige «Ahora no».';

  @override
  String get editorMenuImportFormData =>
      'Importar datos de formulario o comentarios…';

  @override
  String get editorMenuExportFdf => 'Exportar datos de formulario como FDF…';

  @override
  String get editorMenuExportXfdf => 'Exportar datos de formulario como XFDF…';

  @override
  String get editorMenuExportXdp => 'Exportar como XDP…';

  @override
  String get fileTypeFormData => 'Datos de formulario (FDF, XFDF, XDP)';

  @override
  String get fileTypeCsv => 'Hojas de cálculo CSV';

  @override
  String get fileTypeXdp => 'Paquetes de formulario XDP';

  @override
  String editorImportedFormData(int fields, int comments) {
    return 'Datos de formulario importados: campos: $fields, comentarios: $comments';
  }

  @override
  String get editorImportFormDataNothing =>
      'Nada de ese archivo coincide con este documento';

  @override
  String editorCouldNotImportFormData(String name, String error) {
    return 'No se pudo importar $name: $error';
  }

  @override
  String get editorMenuFormData => 'Datos de formulario y comentarios';

  @override
  String get paletteTermsReduceFileSize =>
      'comprimir;reducir;hacer más pequeño;comprimir PDF';

  @override
  String get paletteTermsAddText =>
      'añadir texto;agregar texto;escribir texto;cuadro de texto';

  @override
  String get paletteTermsMarkupsList =>
      'comentarios;revisión;registro;tabla;filtrar;exportar CSV;hoja de cálculo;Excel';

  @override
  String get paletteTermsSignature => 'firmar;dibujar firma;firma manuscrita';

  @override
  String get tiledPdfTitle => 'Exportar PDF dividido en hojas';

  @override
  String get tiledPdfMargin => 'Márgenes (mm)';

  @override
  String get tiledPdfOverlap => 'Solapamiento (mm)';

  @override
  String get tiledPdfSizeBy => 'Tamaño';

  @override
  String get tiledPdfSizeByScale => 'Fijar una escala';

  @override
  String get tiledPdfSizeBySheets => 'Ajustar a un número de hojas';

  @override
  String get tiledPdfSheetCount => 'Número de hojas';

  @override
  String get tiledPdfOrientationAuto => 'Ajuste óptimo';

  @override
  String tiledPdfLayout(int count, int columns, int rows, String scale) {
    return 'Hojas: $count ($columns a lo ancho × $rows a lo alto) al $scale %';
  }

  @override
  String get tiledPdfFlattened =>
      'Las anotaciones visibles se integran en la copia. El original sigue siendo editable.';

  @override
  String get tiledPdfInvalid =>
      'Comprueba la escala, los márgenes y el solapamiento. El plano puede ocupar hasta 999 hojas.';

  @override
  String get tiledPdfSourceUnsupported =>
      'Para dividir el plano, el PDF debe estar totalmente cargado y sin cifrar.';

  @override
  String get crashTitle => 'DartPDF falló la última vez';

  @override
  String get crashQuestion =>
      '¿Quieres enviar este informe para ayudar a solucionar el problema? Esto es todo lo que se enviará.';

  @override
  String get crashSend => 'Enviar';

  @override
  String get crashDecline => 'No enviar';

  @override
  String get crashSent => 'Informe de fallo enviado';

  @override
  String get crashFailure =>
      'No se pudo enviar el informe. Comprueba tu conexión y vuelve a intentarlo.';

  @override
  String get privacyPolicy => 'Política de privacidad';

  @override
  String get crashWebTitle => 'Se produjo un error en DartPDF la última vez';
}
