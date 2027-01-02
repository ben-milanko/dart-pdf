// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get layoutChoiceTitle => '选择工具栏布局';

  @override
  String get layoutChoiceNew => '新布局';

  @override
  String get layoutChoiceNewDescription => '所有工具都显示在页面上方的固定工具栏中。';

  @override
  String get layoutChoiceUseNew => '使用新布局';

  @override
  String get layoutChoiceOld => '旧布局';

  @override
  String get layoutChoiceOldDescription => '工具栏浮动在页面上，每次显示一组工具。';

  @override
  String get layoutChoiceUseOld => '使用旧布局';

  @override
  String layoutChoiceFooter(String setting) {
    return '你可以在“设置”中更改此选项：$setting';
  }

  @override
  String get updateSkipVersion => '跳过此版本';

  @override
  String get settingsUpdateSkipped => '已跳过此版本。你不会再收到此版本的通知，但仍可在此安装。';

  @override
  String get add => '添加';

  @override
  String get appSigAddLogo => '添加徽标…';

  @override
  String appSigAllPages(int pageCount) {
    return '全部 $pageCount 页';
  }

  @override
  String get appSigAppearance => '外观';

  @override
  String get appSigAppearanceDescription =>
      '签名将绘制在您放置的位置。签名者姓名和详细信息始终显示；您可以添加手绘签名和徽标背景。';

  @override
  String appSigApplyTo(String label) {
    return '应用到：$label';
  }

  @override
  String get appSigApplyToPages => '应用到页面…';

  @override
  String get appSigChooseCertificate => '选择证书文件…';

  @override
  String get appSigChooseKeyDescription =>
      '选择您的私钥（RSA、PEM 或 DER）及其证书文件。密钥仅用于签名，绝不会被保存。';

  @override
  String get appSigChoosePngOrJpeg => '请选择 PNG 或 JPEG 图像。';

  @override
  String get appSigChoosePrivateKey => '选择私钥…';

  @override
  String get appSigContactInfo => '联系信息';

  @override
  String get appSigCouldNotCaptureSignature => '无法捕获签名。';

  @override
  String appSigCouldNotReadCertificate(String error) {
    return '无法读取证书：$error';
  }

  @override
  String appSigCouldNotReadKey(String error) {
    return '无法读取密钥：$error';
  }

  @override
  String get appSigCreateOnDevice => '在此设备上创建签名';

  @override
  String appSigDate(String date) {
    return '日期：$date';
  }

  @override
  String get appSigDigitallySign => '数字签名';

  @override
  String get appSigDrawSignature => '绘制签名…';

  @override
  String get appSigFieldHelper => '留空以创建新的签名字段。';

  @override
  String get appSigFieldLabel => '现有签名字段（可选）';

  @override
  String appSigIdentitySubtitle(
      int count, String validFrom, String validUntil) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个证书',
      one: '1 个证书',
    );
    return '$_temp0 · 有效期 $validFrom 至 $validUntil';
  }

  @override
  String get appSigIntro => '数字签名可证明您签署了此文档，且此后未被更改。请选择您的签名方式。';

  @override
  String get appSigKeyOrCertUnreadable => '无法读取所选的密钥或证书。';

  @override
  String get appSigKeylessDescription =>
      '最简单。我们通过电子邮件确认您的身份并为您签名，并附带受信任的时间戳。无需安装或设置。';

  @override
  String get appSigKeylessIdentity => '无密钥身份';

  @override
  String get appSigKeylessPublicLogNote =>
      '您的电子邮件地址将保存在已签名的 PDF 和 Sigstore 的永久公开日志中。';

  @override
  String get appSigKeylessSignInExpired => '您的无密钥登录已过期。请重新登录。';

  @override
  String appSigKeylessSignInFailed(String failure) {
    return '无密钥登录失败：$failure';
  }

  @override
  String get appSigKeylessSubtitle => '无密钥 · 已加时间戳 · 有效性未知';

  @override
  String get appSigKeylessWebNote =>
      '使用电子邮件登录是最简单的签名方式——它在 DartPDF 桌面和移动应用中可用。出于安全原因，它无法在网页浏览器中运行。';

  @override
  String get appSigLocation => '位置';

  @override
  String get appSigLogoAdded => '已添加徽标 ✓';

  @override
  String appSigPagesRange(int start, int end) {
    return '第 $start–$end 页';
  }

  @override
  String get appSigPreviewNote => '预览 - 签名后的签名框可能略有不同。';

  @override
  String get appSigReason => '原因';

  @override
  String appSigReasonLine(String reason) {
    return '原因：$reason';
  }

  @override
  String get appSigRemoveLogo => '移除徽标';

  @override
  String get appSigRemoveSignature => '移除签名';

  @override
  String get appSigSelfSignedDescription =>
      '无需登录或文件。最适合个人使用——它会保存在此设备上以备下次使用。某些 PDF 阅读器会将其显示为“已签名，有效性未知”，对于您自己创建的签名，这是正常现象。';

  @override
  String get appSigSelfSignedIdentity => '自签名身份';

  @override
  String get appSigSelfSignedSubtitle => '自签名 · 有效性未知';

  @override
  String get appSigShowSignatureOnPages => '在页面上显示签名';

  @override
  String get appSigSign => '签名';

  @override
  String get appSigSignInWithEmail => '使用您的电子邮件登录';

  @override
  String get appSigSignatureAdded => '已添加签名 ✓';

  @override
  String appSigSignedBy(String signerName) {
    return '由 $signerName 数字签名';
  }

  @override
  String get appSigSigner => '签名者';

  @override
  String get appSigSigningYouIn => '正在为您登录…';

  @override
  String get appSigThisPageOnly => '仅此页面';

  @override
  String get appSigUseOwnCertificate => '使用您自己的证书';

  @override
  String get appSigUseOwnCertificateSubtitle => '适用于来自您组织的签名证书';

  @override
  String get appSigX509Signer => 'X.509 签名者';

  @override
  String get apply => '应用';

  @override
  String get cancel => '取消';

  @override
  String get clear => '清除';

  @override
  String get close => '关闭';

  @override
  String get copy => '复制';

  @override
  String get cut => '剪切';

  @override
  String get delete => '删除';

  @override
  String get done => '完成';

  @override
  String get edit => '编辑';

  @override
  String editorAddDroppedMessage(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '在新标签页中打开这 $count 个 PDF，还是将它们的页面插入到“$title”中？',
      one: '在新标签页中打开此 PDF，还是将其页面插入到“$title”中？',
    );
    return '$_temp0';
  }

  @override
  String editorAddDroppedTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '添加拖入的 PDF',
      one: '添加拖入的 PDF',
    );
    return '$_temp0';
  }

  @override
  String get editorAnnotationTextCopied => '已复制注释文本';

  @override
  String get editorAppMenuTooltip => 'DartPDF 菜单';

  @override
  String get editorCancelOcr => '取消 OCR';

  @override
  String get editorClearRecentFiles => '清除最近文件';

  @override
  String get editorCloseAll => '全部关闭';

  @override
  String get editorCloseOthers => '关闭其他';

  @override
  String get editorCloseTab => '关闭标签页';

  @override
  String get editorSortTabsByName => '按名称排序标签页';

  @override
  String get editorCloseTabsToRight => '关闭右侧标签页';

  @override
  String get editorCompareFailedTitle => '比较失败';

  @override
  String editorCompareTitle(String title) {
    return '比较：$title';
  }

  @override
  String get editorCopiedToClipboard => '已复制到剪贴板';

  @override
  String get editorCopySelectedTextTooltip => '复制所选文本 (⌘C)';

  @override
  String get editorCopyText => '复制文本';

  @override
  String editorCouldNotExport(String title) {
    return '无法导出 $title';
  }

  @override
  String editorCouldNotImportStamps(String error) {
    return '无法导入图章：$error';
  }

  @override
  String editorCouldNotInsertDropped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '无法插入拖入的 PDF',
      one: '无法插入拖入的 PDF',
    );
    return '$_temp0';
  }

  @override
  String get editorOpenNoSpace => '此设备的可用存储空间不足。请释放一些空间，然后重试。';

  @override
  String get editorOpenUnreadable =>
      'DartPDF 无法读取该文件。如果文件存储在网上，请检查网络连接，然后重新打开或分享。';

  @override
  String editorCouldNotOpenDetail(String title, String error) {
    return '无法打开 $title\n$error';
  }

  @override
  String get editorCouldNotOpenFolder => '无法打开所在文件夹';

  @override
  String editorCouldNotOpenSecond(String error) {
    return '无法打开第二个文件\n$error';
  }

  @override
  String editorCouldNotOpenSelected(String error) {
    return '无法打开所选文件\n$error';
  }

  @override
  String editorCouldNotOpenUrl(String url) {
    return '无法打开 $url';
  }

  @override
  String editorCouldNotPrint(String title) {
    return '无法打印 $title';
  }

  @override
  String editorCouldNotReopen(String title) {
    return '无法重新打开 $title';
  }

  @override
  String editorReopenFilesUnavailable(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '上次会话中的 $count 个文档已不可用，可能已被移动、重命名或删除。',
      one: '$title 已不可用，可能已被移动、重命名或删除。',
    );
    return '$_temp0';
  }

  @override
  String editorSaveOriginUnavailable(String title) {
    return '无法将 $title 保存到原位置，它可能已被移动或删除。请选择保存位置。';
  }

  @override
  String editorCouldNotSign(String error) {
    return '无法进行数字签名：$error';
  }

  @override
  String get editorDiscard => '放弃';

  @override
  String get editorDiscardChangesTitle => '放弃更改？';

  @override
  String get editorDocumentSigned => '文档已进行数字签名';

  @override
  String get editorDownload => '下载';

  @override
  String editorAddDroppedFileTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '添加拖放的文件',
      one: '添加拖放的文件',
    );
    return '$_temp0';
  }

  @override
  String editorAddDroppedFileMessage(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '在新标签页中分别打开这 $count 个文件，还是将它们插入“$title”？',
      one: '在新标签页中打开此文件，还是将其插入“$title”？',
    );
    return '$_temp0';
  }

  @override
  String incomingMixedOpen(int count) {
    return '打开 $count 个文件';
  }

  @override
  String incomingMixedCombine(int count) {
    return '合并 $count 个文件';
  }

  @override
  String get fileTypePdfsAndPictures => 'PDF 和图片';

  @override
  String get editorPictureUnreadable => 'DartPDF 无法读取此图片。图片可能已损坏。';

  @override
  String get editorDropToOpen => '拖放 PDF 或图片以打开';

  @override
  String get editorDropToOpenOrInsert => '拖放 PDF 或图片以打开或插入';

  @override
  String get editorInsertPages => '插入页面';

  @override
  String editorInsertedButFailed(int count, String files) {
    return '已插入 $count 个；无法读取 $files';
  }

  @override
  String editorInsertedIntoTitle(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已将 $count 个 PDF 插入到 $title',
      one: '已将页面插入到 $title',
    );
    return '$_temp0';
  }

  @override
  String editorInvalidLink(String uri) {
    return '无效链接：$uri';
  }

  @override
  String get editorJavaScriptIgnored => '此文档尝试运行 JavaScript（已忽略）';

  @override
  String get editorLoadingFullDocument => '正在加载完整文档';

  @override
  String get editorMenuCompareWith => '与…比较';

  @override
  String get editorMenuDigitallySign => '数字签名…';

  @override
  String get editorMenuDigitallySigning => '正在数字签名…';

  @override
  String get editorMenuExportImage => '将页面导出为图像…';

  @override
  String get editorMenuNewDocument => '新建文档…';

  @override
  String get editorMenuNewWindow => '新建窗口';

  @override
  String get editorMoveToNewWindow => '移至新窗口';

  @override
  String get editorUnableToOpenNewWindow => '无法打开新窗口';

  @override
  String get editorMenuOcr => 'OCR…';

  @override
  String get editorMenuOpen => '打开 PDF…';

  @override
  String get editorMenuPrint => '打印…';

  @override
  String get editorMenuSaveAs => '另存为…';

  @override
  String get editorMenuScanDocument => '扫描为新文档…';

  @override
  String get editorMenuInsertDocument => '插入文档…';

  @override
  String get editorMenuInsertScan => '插入扫描件…';

  @override
  String get editorScanFailed => '无法扫描文档。';

  @override
  String get editorInsertedScan => '已插入扫描的页面。';

  @override
  String get editorMenuSettings => '设置';

  @override
  String get editorMenuSectionFile => '文件';

  @override
  String get editorMenuSectionDocument => '此文档';

  @override
  String get editorMenuSectionApp => '应用';

  @override
  String get editorMenuReadOnly => '只读';

  @override
  String get editorMenuSearchActions => '搜索操作…';

  @override
  String get paletteHint => '搜索操作、工具和面板';

  @override
  String get paletteNoMatch => '没有匹配的命令';

  @override
  String get paletteKeyHints => '↑↓ 移动 · ⏎ 执行 · esc 关闭';

  @override
  String paletteCount(int count) {
    return '$count 个命令';
  }

  @override
  String paletteCountFiltered(int count, int total) {
    return '$total 个中的 $count 个';
  }

  @override
  String get paletteSourceMenu => '菜单';

  @override
  String get paletteSourcePanel => '面板';

  @override
  String get paletteSourceView => '视图';

  @override
  String get paletteSourceFile => '文件';

  @override
  String paletteSourceTool(String group) {
    return '$group工具';
  }

  @override
  String get paletteNeedsDocument => '需要打开文档';

  @override
  String editorNamedAction(String name) {
    return '命名动作：$name';
  }

  @override
  String get editorNoRecentFiles => '无最近文件';

  @override
  String editorOcrTitle(String title) {
    return '$title（OCR）';
  }

  @override
  String editorOcrTooltip(String title) {
    return 'OCR · $title';
  }

  @override
  String get editorOpenDocBeforeOcr => '运行 OCR 前请先打开文档';

  @override
  String get editorOpenFailedTitle => '打开失败';

  @override
  String editorOpenInNewTab(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '在新标签页中打开',
      one: '在新标签页中打开',
    );
    return '$_temp0';
  }

  @override
  String get editorOpenPdfNewTab => '在新标签页中打开 PDF';

  @override
  String get editorOpenRecent => '打开最近';

  @override
  String get editorViewAllRecentFiles => '查看所有最近文件…';

  @override
  String get editorOpenTabs => '打开的标签页';

  @override
  String get editorOpeningDocumentSemantic => '正在打开文档';

  @override
  String get editorOpeningPdf => '正在打开 PDF…';

  @override
  String editorOpeningTitle(String title) {
    return '正在打开 $title…';
  }

  @override
  String editorPageNumber(int number) {
    return '第 $number 页';
  }

  @override
  String get editorPreviewComparison => '比较';

  @override
  String get editorPreviewCouldNotOpen => '无法打开';

  @override
  String get editorPreviewOpening => '正在打开';

  @override
  String get editorPreviewPdf => 'PDF';

  @override
  String editorRecoveredUnsavedChanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已恢复上次会话中 $count 个文档的未保存更改。',
      one: '已恢复上次会话中未保存的更改。',
    );
    return '$_temp0';
  }

  @override
  String get editorSignatureRemoved => '已移除签名';

  @override
  String get editorSnapshotCopied => '快照已复制到剪贴板';

  @override
  String get editorSnapshotCopyFailed => '无法将快照复制到剪贴板';

  @override
  String get editorSearchTabs => '搜索标签页';

  @override
  String get editorClearTabSearch => '清除搜索';

  @override
  String get editorNoMatchingTabs => '没有匹配的标签页';

  @override
  String get editorTabs => '标签页';

  @override
  String editorTabsOpenCount(int count) {
    return '$count 个已打开';
  }

  @override
  String get editorSelectTabs => '选择标签页';

  @override
  String get editorCloseSelectedTabs => '关闭所选';

  @override
  String get editorSaveCopies => '保存副本';

  @override
  String editorTabsNotShared(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '有 $count 个标签页无法读取，已略过。',
    );
    return '$_temp0';
  }

  @override
  String editorUnsavedChangesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个文档有未保存的更改。',
      one: '一个文档有未保存的更改。',
    );
    return '$_temp0';
  }

  @override
  String editorUnsupportedAction(String type) {
    return '不支持的动作：$type';
  }

  @override
  String get editorUntitled => '无标题';

  @override
  String editorUpdateAvailable(String version) {
    return 'DartPDF $version 已可用。';
  }

  @override
  String get editorUpdateLater => '稍后';

  @override
  String get updateInstallNow => '立即更新';

  @override
  String get updateDownloadingTitle => '正在下载更新';

  @override
  String get updatePreparing => '正在准备…';

  @override
  String updateDownloadingPercent(int percent) {
    return '正在下载… $percent%';
  }

  @override
  String get updateRestarting => '正在重启以完成更新…';

  @override
  String get updateHandedOff => '更新已下载。正在打开安装程序…';

  @override
  String updateFailed(String error) {
    return '更新失败：$error';
  }

  @override
  String get editorViewAllTabs => '查看所有标签页';

  @override
  String imgExportDpiValue(int dpi) {
    return '$dpi dpi';
  }

  @override
  String get imgExportExport => '导出';

  @override
  String get imgExportFormat => '格式';

  @override
  String get imgExportResolution => '分辨率';

  @override
  String get imgExportTitle => '将页面导出为图像';

  @override
  String get newDocCreate => '创建';

  @override
  String get newDocLandscape => '横向';

  @override
  String get newDocOrientation => '方向';

  @override
  String get newDocPageSize => '页面大小';

  @override
  String get newDocPortrait => '纵向';

  @override
  String get newDocTitle => '新建文档';

  @override
  String get none => '无';

  @override
  String get ocrAlreadyRunning => 'OCR 正在运行 - 请等待其完成或取消';

  @override
  String get ocrBrowserInitFailed => '浏览器 OCR 初始化失败';

  @override
  String get ocrCancelled => 'OCR 已取消';

  @override
  String ocrCancelledAfterSpans(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '在处理 $count 个文本段后取消了 OCR',
      one: '在处理 1 个文本段后取消了 OCR',
    );
    return '$_temp0';
  }

  @override
  String get ocrDownload => '下载';

  @override
  String ocrDownloadFailed(String error) {
    return '无法下载 OCR 模型：$error';
  }

  @override
  String ocrDownloadPromptBody(String size, String model) {
    return '添加可选文本层需要设备端 OCR 模型$size。它只需下载一次，之后即可离线运行。\n\n模型：$model';
  }

  @override
  String get ocrDownloadPromptTitle => '下载 OCR 模型？';

  @override
  String ocrFailed(String error) {
    return 'OCR 失败：$error';
  }

  @override
  String ocrModelApproxSize(int mb) {
    return '(~$mb MB)';
  }

  @override
  String get ocrNotAvailable => '此平台不支持设备端 OCR';

  @override
  String ocrResult(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'OCR 添加了 $count 个文本段 - 现在可以选择页面文本了',
      one: 'OCR 添加了 1 个文本段 - 现在可以选择页面文本了',
      zero: 'OCR 未在这些页面上找到文本',
    );
    return '$_temp0';
  }

  @override
  String get ocrWebPromptBody =>
      '网页 OCR 会下载一个小型文字识别模型（PP-OCRv5，约 21 MB），并通过 WebAssembly 在本地运行。PDF 页面保留在此浏览器中；仅在首次使用时获取模型文件。';

  @override
  String get ocrWebPromptTitle => '在此浏览器中运行 AI OCR？';

  @override
  String get ocrWebStart => '开始 OCR';

  @override
  String get ok => '确定';

  @override
  String get paste => '粘贴';

  @override
  String get printPreviewFrom => '起始';

  @override
  String get printPreviewTo => '结束';

  @override
  String get redo => '重做';

  @override
  String get remove => '移除';

  @override
  String get rename => '重命名';

  @override
  String get reset => '重置';

  @override
  String get save => '保存';

  @override
  String get settingsAbout => '关于';

  @override
  String get settingsAppearance => '外观';

  @override
  String get settingsCheckNow => '立即检查';

  @override
  String get settingsLanguage => '语言';

  @override
  String get settingsLanguageSystem => '系统默认';

  @override
  String get settingsCheckingForUpdates => '正在检查更新…';

  @override
  String get settingsCouldNotOpenDownload => '无法打开下载';

  @override
  String get settingsCouldNotOpenSystemSettings => '无法打开系统设置';

  @override
  String get settingsDeveloperTools => '开发者工具';

  @override
  String get settingsDeveloperToolsSubtitle => '指标、日志、渲染模式 (F12)';

  @override
  String settingsDownloadVersion(String version) {
    return '下载 $version';
  }

  @override
  String get settingsOpenSettings => '打开设置';

  @override
  String settingsRecentCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已记住 $count 个',
      one: '已记住 1 个',
      zero: '无最近文件',
    );
    return '$_temp0';
  }

  @override
  String get settingsRecentFiles => '最近文件';

  @override
  String get settingsSetUpAsDefault => '设为默认应用';

  @override
  String get settingsSystem => '系统';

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
  String get settingsThemeDark => '深色';

  @override
  String get settingsThemeLight => '浅色';

  @override
  String get settingsThemeSystem => '系统';

  @override
  String get settingsTitle => '设置';

  @override
  String settingsUpToDate(String version) {
    return '您使用的是最新版本（$version）。';
  }

  @override
  String settingsUpdateAvailable(String version, String currentVersion) {
    return '版本 $version 已可用（您当前为 $currentVersion）。';
  }

  @override
  String get settingsUpdateFailed => '无法检查更新。请稍后再试。';

  @override
  String settingsUpdateIdle(String name, String version) {
    return '您当前使用 $name $version。';
  }

  @override
  String get settingsNightlyUpdates => '夜间更新';

  @override
  String get settingsNightlyUpdatesSubtitle =>
      '自动接收来自 main 的未签名 Windows/macOS 测试版本更新通知。';

  @override
  String get settingsWebNightly => '试用每夜构建版网页应用';

  @override
  String get settingsWebNightlySubtitle =>
      '打开每晚从 main 构建的网页应用测试版。文件、最近文档和设置在每个站点分别保存。';

  @override
  String get settingsWebStable => '切换到稳定版网页应用';

  @override
  String get settingsWebStableSubtitle => '打开当前发布版本。文件、最近文档和设置在每个站点分别保存。';

  @override
  String get settingsUpdates => '更新';

  @override
  String get settingsViewSource => '在 GitHub 上查看源代码';

  @override
  String get settingsReportIssue => '在 GitHub 上报告问题';

  @override
  String get settingsEmailFeedback => '通过电子邮件发送反馈';

  @override
  String get undo => '撤销';

  @override
  String get welcomeCopyName => '复制名称';

  @override
  String get welcomeCopyPath => '复制路径';

  @override
  String get welcomeDropHeadline => '将 PDF 拖放到此处';

  @override
  String get welcomeHeadline => '打开或创建 PDF';

  @override
  String get welcomeNewDocument => '新建文档';

  @override
  String get welcomeOpen => '打开';

  @override
  String get welcomeOpenInNewWindow => '在新窗口中打开';

  @override
  String get welcomeOpenPdf => '打开 PDF';

  @override
  String get welcomePickAgainToReopen => '重新选择以打开';

  @override
  String get welcomePrivacy => '您的文档绝不离开您的设备。';

  @override
  String get welcomeRecent => '最近';

  @override
  String get welcomeSearchRecentFiles => '搜索最近文件';

  @override
  String get welcomeNoMatchingRecentFiles => '没有与搜索匹配的最近文件';

  @override
  String get welcomeRemoveFromRecent => '从最近中移除';

  @override
  String get welcomeSubtitle => '批注、填写表单、签名和编辑文本。';

  @override
  String get welcomeTapToReopen => '点按以重新打开';

  @override
  String get welcomeViewAsGrid => '网格视图';

  @override
  String get welcomeViewAsList => '列表视图';

  @override
  String settingsDefaultAppSubtitle(String platform) {
    String _temp0 = intl.Intl.selectLogic(
      platform,
      {
        'web': '安装网页应用，然后将其选为 PDF 文件的打开方式。',
        'windows': '打开 Windows 的 PDF 默认应用设置。',
        'macos': '按照访达的“始终打开方式”步骤操作。',
        'linux': '使用桌面环境的默认应用程序设置。',
        'android': '打开 PDF 时选择 DartPDF，然后点按“始终”。',
        'ios': '在“文件”中使用“共享”或“打开方式”将 PDF 发送到此处。',
        'other': '配置系统的 PDF 文件处理程序。',
      },
    );
    return '$_temp0';
  }

  @override
  String settingsDefaultAppInstructions(String platform) {
    String _temp0 = intl.Intl.selectLogic(
      platform,
      {
        'web': '请先从浏览器安装 DartPDF。然后使用浏览器或操作系统的文件处理程序设置，将 PDF 文件关联到已安装的应用。',
        'windows':
            'Windows 设置将打开到“默认应用”。搜索“.pdf”或“PDF”，选择当前的 PDF 应用，然后选择 DartPDF。',
        'macos': '在访达中，选择任意 PDF，选择“文件”>“显示简介”，展开“打开方式”，选择 DartPDF，然后点按“全部更改…”。',
        'linux':
            '打开桌面环境的“默认应用程序”设置，或在“文件”中右键单击某个 PDF，选择“属性”，并将 DartPDF 设为 PDF 文档的默认应用。',
        'android':
            '从“文件”或“下载”中打开 PDF，在应用选择器中选择 DartPDF，然后选择“始终”。如果已有其他应用打开 PDF，请先在 Android 设置中清除该应用的默认设置。',
        'ios':
            'iOS 不提供全局默认 PDF 编辑器。请使用“文件”>“共享”，或长按 PDF 并选择“共享/打开方式”，然后选择 DartPDF。',
        'other': '使用系统的文件处理程序设置，将 PDF 文档关联到 DartPDF。',
      },
    );
    return '$_temp0';
  }

  @override
  String get ocrChipDownloadingModel => '正在下载 OCR 模型…';

  @override
  String ocrChipDownloadingModelPercent(int percent) {
    return '正在下载模型 $percent%';
  }

  @override
  String ocrChipRecognising(int page, int pageCount) {
    return 'OCR 第 $page/$pageCount 页';
  }

  @override
  String get ocrChipRecognisingText => '正在识别文本…';

  @override
  String get ocrChipPreparing => '正在加载 OCR 模型…';

  @override
  String get ocrChipFinishing => '正在完成 OCR…';

  @override
  String get fileTypePdf => 'PDF 文档';

  @override
  String get fileTypeImages => '图像';

  @override
  String get fileTypeStampBundle => 'DartPDF 图章';

  @override
  String get appSigKeyFileType => 'RSA 私钥';

  @override
  String get appSigCertificateFileType => 'X.509 证书';

  @override
  String get appSigErrorNoCertificateSelected => '请至少选择一个 X.509 证书。';

  @override
  String appSigErrorInvalidCertificate(int index) {
    return '证书 $index 不是有效的 X.509。';
  }

  @override
  String get appSigErrorKeyCertificateMismatch => '私钥与所选的任何 RSA 证书都不匹配。';

  @override
  String get appSigErrorEncryptedKeyUnsupported =>
      '不支持加密的私钥。请选择未加密的 RSA PKCS#1 或 PKCS#8 密钥。';

  @override
  String get appSigErrorKeyNotRsa => '私钥不是未加密的 RSA PKCS#1 或 PKCS#8 密钥。';

  @override
  String get appSigErrorNoCertificateFound => '未找到 X.509 证书。';

  @override
  String get imageSourceTakePhoto => '拍照';

  @override
  String get imageSourceChooseFile => '选择文件';

  @override
  String get imageSourceCameraFailed => '无法拍照';

  @override
  String get settingsCachedDocuments => '缓存的文档';

  @override
  String settingsCacheUsage(String used, String limit) {
    return '已使用 $used MiB，共 $limit MiB';
  }

  @override
  String settingsCacheExplanation(String limit) {
    return '超过 $limit MiB 的文件不会缓存。清除后会保留最近文件列表、打开的文档和未保存的更改；要重新打开缓存的文件，需要再次选择文件。';
  }

  @override
  String get settingsClearCachedDocuments => '清除缓存的文档';

  @override
  String get settingsCacheUnavailable => '无法获取缓存大小';

  @override
  String get settingsCacheClearFailed => '无法清除缓存的文档。请重试。';

  @override
  String get editorMenuReduceFileSize => '减小文件大小…';

  @override
  String get reduceSizeEncrypted => '无法优化加密的 PDF。';

  @override
  String get reduceSizeIncomplete => '请等待文档加载完成后再减小其大小。';

  @override
  String get lineArtSuggestion => '此 PDF 将扫描的图纸存储为矢量线条。将其转换为图像可减小文件并加快打开速度。';

  @override
  String get lineArtSuggestionAction => '减小大小';

  @override
  String get whatsNew => '新增功能';

  @override
  String get whatsNewInstalled => '已安装';

  @override
  String get whatsNewUnavailable => '此版本不提供发行说明。';

  @override
  String whatsNewNightlyTickets(String version) {
    return '自 $version 以来的工单';
  }

  @override
  String whatsNewNightlyNoTickets(String version) {
    return '自 $version 以来没有新工单。';
  }

  @override
  String whatsNewNightlyNewer(String commit) {
    return '来自比此版本更新的每夜版（$commit）。';
  }

  @override
  String get whatsNewNightlyUnavailable => '无法加载此每夜版的工单。请检查网络连接后重试。';

  @override
  String incomingFilesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '打开 $count 个 PDF',
    );
    return '$_temp0';
  }

  @override
  String get incomingFilesMessage =>
      '在各自的标签页中打开每个文件,还是将它们合并为一个新文档?拖动文件可设置合并顺序。';

  @override
  String get incomingFilesCombine => '合并';

  @override
  String incomingFilesCombineTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '合并 $count 个 PDF',
    );
    return '$_temp0';
  }

  @override
  String get incomingFilesCombineMessage => '拖动文件可设置合并顺序。';

  @override
  String get appMenuNew => '新建';

  @override
  String get appMenuOpen => '打开';

  @override
  String get appMenuPrint => '打印';

  @override
  String get appMenuSign => '签名';

  @override
  String get appMenuRecent => '最近';

  @override
  String get appMenuSeeAll => '查看全部';

  @override
  String get appMenuExport => '导出';

  @override
  String get appMenuMoreTools => '更多工具';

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
  String get launcherOfferTitle => '将 DartPDF 添加到应用程序？';

  @override
  String get launcherOfferBody => '设置启动器，以便在应用搜索中找到 DartPDF。默认 PDF 阅读器不会更改。';

  @override
  String get launcherOfferRegister => '设置启动器';

  @override
  String get launcherOfferLater => '暂不';

  @override
  String get launcherOfferNever => '不再显示';

  @override
  String get launcherOfferError => '无法保存此更改。请重试或选择“暂不”。';

  @override
  String get editorMenuImportFormData => '导入表单数据或注释…';

  @override
  String get editorMenuExportFdf => '将表单数据导出为 FDF…';

  @override
  String get editorMenuExportXfdf => '将表单数据导出为 XFDF…';

  @override
  String get editorMenuExportXdp => '导出为 XDP…';

  @override
  String get fileTypeFormData => '表单数据（FDF、XFDF、XDP）';

  @override
  String get fileTypeCsv => 'CSV 电子表格';

  @override
  String get fileTypeXdp => 'XDP 表单包';

  @override
  String editorImportedFormData(int fields, int comments) {
    return '已导入表单数据 - 字段：$fields，注释：$comments';
  }

  @override
  String get editorImportFormDataNothing => '该文件中没有与此文档匹配的内容';

  @override
  String editorCouldNotImportFormData(String name, String error) {
    return '无法导入 $name：$error';
  }

  @override
  String get editorMenuFormData => '表单数据和注释';

  @override
  String get paletteTermsReduceFileSize => '压缩;缩小;减小大小;压缩PDF';

  @override
  String get paletteTermsAddText => '添加文本;输入文字;文本框';

  @override
  String get paletteTermsMarkupsList => '评论;审阅;登记表;表格;筛选;导出 CSV;电子表格;Excel';

  @override
  String get paletteTermsSignature => '签名;绘制签名;手写签名';

  @override
  String get tiledPdfTitle => '导出分幅 PDF';

  @override
  String get tiledPdfMargin => '页边距（毫米）';

  @override
  String get tiledPdfOverlap => '重叠（毫米）';

  @override
  String get tiledPdfSizeBy => '大小';

  @override
  String get tiledPdfSizeByScale => '设置比例';

  @override
  String get tiledPdfSizeBySheets => '适合指定张数';

  @override
  String get tiledPdfSheetCount => '张数';

  @override
  String get tiledPdfOrientationAuto => '自动';

  @override
  String tiledPdfLayout(int count, int columns, int rows, String scale) {
    return '张数：$count（横 $columns × 纵 $rows），比例 $scale%';
  }

  @override
  String get tiledPdfFlattened => '可见批注会合并到副本中，原文件仍可编辑。';

  @override
  String get tiledPdfInvalid => '请检查缩放比例、页边距和重叠值。每张图纸最多可分为 999 张。';

  @override
  String get tiledPdfSourceUnsupported => '仅支持对已完全加载且未加密的 PDF 进行分幅。';

  @override
  String get crashTitle => 'DartPDF 上次崩溃了';

  @override
  String get crashQuestion => '是否发送这份报告，帮助解决问题？只会发送以下内容。';

  @override
  String get crashSend => '发送';

  @override
  String get crashDecline => '不发送';

  @override
  String get crashSent => '已发送崩溃报告';

  @override
  String get crashFailure => '无法发送报告。请检查网络连接后重试。';

  @override
  String get privacyPolicy => '隐私政策';

  @override
  String get crashWebTitle => '上次使用 DartPDF 时发生了错误';
}

/// The translations for Chinese, using the Han script (`zh_Hant`).
class AppLocalizationsZhHant extends AppLocalizationsZh {
  AppLocalizationsZhHant() : super('zh_Hant');

  @override
  String get layoutChoiceTitle => '選擇工具列配置';

  @override
  String get layoutChoiceNew => '新配置';

  @override
  String get layoutChoiceNewDescription => '所有工具都顯示在頁面上方的固定工具列中。';

  @override
  String get layoutChoiceUseNew => '使用新配置';

  @override
  String get layoutChoiceOld => '舊配置';

  @override
  String get layoutChoiceOldDescription => '工具列浮動在頁面上，每次顯示一組工具。';

  @override
  String get layoutChoiceUseOld => '使用舊配置';

  @override
  String layoutChoiceFooter(String setting) {
    return '你可以在「設定」中更改此選項：$setting';
  }

  @override
  String get updateSkipVersion => '略過此版本';

  @override
  String get settingsUpdateSkipped => '已略過此版本。你不會再收到此版本的通知，但仍可在此安裝。';

  @override
  String get add => '新增';

  @override
  String get appSigAddLogo => '新增標誌…';

  @override
  String appSigAllPages(int pageCount) {
    return '全部 $pageCount 頁';
  }

  @override
  String get appSigAppearance => '外觀';

  @override
  String get appSigAppearanceDescription =>
      '簽名會繪製在您放置的位置。簽署者名稱與詳細資料一律顯示；您可以加上手繪標記與標誌背景。';

  @override
  String appSigApplyTo(String label) {
    return '套用至：$label';
  }

  @override
  String get appSigApplyToPages => '套用至頁面…';

  @override
  String get appSigChooseCertificate => '選擇憑證檔案…';

  @override
  String get appSigChooseKeyDescription =>
      '選擇您的私密金鑰（RSA、PEM 或 DER）及其憑證檔案。金鑰僅用於簽署，絕不會儲存。';

  @override
  String get appSigChoosePngOrJpeg => '請選擇 PNG 或 JPEG 影像。';

  @override
  String get appSigChoosePrivateKey => '選擇私密金鑰…';

  @override
  String get appSigContactInfo => '聯絡資訊';

  @override
  String get appSigCouldNotCaptureSignature => '無法擷取簽名。';

  @override
  String appSigCouldNotReadCertificate(String error) {
    return '無法讀取憑證：$error';
  }

  @override
  String appSigCouldNotReadKey(String error) {
    return '無法讀取金鑰：$error';
  }

  @override
  String get appSigCreateOnDevice => '在此裝置上建立簽名';

  @override
  String appSigDate(String date) {
    return '日期：$date';
  }

  @override
  String get appSigDigitallySign => '數位簽署';

  @override
  String get appSigDrawSignature => '繪製簽名…';

  @override
  String get appSigFieldHelper => '留空以建立新的簽章欄位。';

  @override
  String get appSigFieldLabel => '現有的簽章欄位（選填）';

  @override
  String appSigIdentitySubtitle(
      int count, String validFrom, String validUntil) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 個憑證',
      one: '1 個憑證',
    );
    return '$_temp0 · 有效期 $validFrom 至 $validUntil';
  }

  @override
  String get appSigIntro => '數位簽章證明您簽署了此文件，且文件自簽署後未經變更。請選擇您想要的簽署方式。';

  @override
  String get appSigKeyOrCertUnreadable => '無法讀取所選的金鑰或憑證。';

  @override
  String get appSigKeylessDescription =>
      '最簡單。我們透過電子郵件確認您的身分並為您簽署，附上受信任的時間戳記。無需安裝或設定。';

  @override
  String get appSigKeylessIdentity => '無金鑰身分';

  @override
  String get appSigKeylessPublicLogNote =>
      '您的電子郵件地址將儲存在已簽署的 PDF 和 Sigstore 的永久公開記錄中。';

  @override
  String get appSigKeylessSignInExpired => '您的無金鑰登入已過期。請重新登入。';

  @override
  String appSigKeylessSignInFailed(String failure) {
    return '無金鑰登入失敗：$failure';
  }

  @override
  String get appSigKeylessSubtitle => '無金鑰 · 已加時間戳記 · 有效性未知';

  @override
  String get appSigKeylessWebNote =>
      '使用電子郵件登入是最簡單的方式 — 可在 DartPDF 桌面版與行動版應用程式中使用。基於安全考量，它無法在網頁瀏覽器中執行。';

  @override
  String get appSigLocation => '位置';

  @override
  String get appSigLogoAdded => '已新增標誌 ✓';

  @override
  String appSigPagesRange(int start, int end) {
    return '第 $start–$end 頁';
  }

  @override
  String get appSigPreviewNote => '預覽 - 簽署後的方塊可能略有不同。';

  @override
  String get appSigReason => '原因';

  @override
  String appSigReasonLine(String reason) {
    return '原因：$reason';
  }

  @override
  String get appSigRemoveLogo => '移除標誌';

  @override
  String get appSigRemoveSignature => '移除簽名';

  @override
  String get appSigSelfSignedDescription =>
      '無需登入或檔案。最適合個人使用 — 會儲存在此裝置上供下次使用。某些 PDF 閱讀器會顯示為「已簽署，有效性未知」，這對於您自己建立的簽章是正常的。';

  @override
  String get appSigSelfSignedIdentity => '自我簽署身分';

  @override
  String get appSigSelfSignedSubtitle => '自我簽署 · 有效性未知';

  @override
  String get appSigShowSignatureOnPages => '在頁面上顯示簽名';

  @override
  String get appSigSign => '簽署';

  @override
  String get appSigSignInWithEmail => '使用電子郵件登入';

  @override
  String get appSigSignatureAdded => '已新增簽名 ✓';

  @override
  String appSigSignedBy(String signerName) {
    return '由 $signerName 數位簽署';
  }

  @override
  String get appSigSigner => '簽署者';

  @override
  String get appSigSigningYouIn => '正在為您登入…';

  @override
  String get appSigThisPageOnly => '僅此頁面';

  @override
  String get appSigUseOwnCertificate => '使用您自己的憑證';

  @override
  String get appSigUseOwnCertificateSubtitle => '適用於來自您組織的簽署憑證';

  @override
  String get appSigX509Signer => 'X.509 簽署者';

  @override
  String get apply => '套用';

  @override
  String get cancel => '取消';

  @override
  String get clear => '清除';

  @override
  String get close => '關閉';

  @override
  String get copy => '複製';

  @override
  String get cut => '剪下';

  @override
  String get delete => '刪除';

  @override
  String get done => '完成';

  @override
  String get edit => '編輯';

  @override
  String editorAddDroppedMessage(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '在新分頁中開啟這 $count 個 PDF，或將它們的頁面插入「$title」？',
      one: '在新分頁中開啟此 PDF，或將其頁面插入「$title」？',
    );
    return '$_temp0';
  }

  @override
  String editorAddDroppedTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '新增拖放的 PDF',
      one: '新增拖放的 PDF',
    );
    return '$_temp0';
  }

  @override
  String get editorAnnotationTextCopied => '已複製註解文字';

  @override
  String get editorAppMenuTooltip => 'DartPDF 選單';

  @override
  String get editorCancelOcr => '取消 OCR';

  @override
  String get editorClearRecentFiles => '清除最近使用的檔案';

  @override
  String get editorCloseAll => '全部關閉';

  @override
  String get editorCloseOthers => '關閉其他';

  @override
  String get editorCloseTab => '關閉分頁';

  @override
  String get editorSortTabsByName => '依名稱排序分頁';

  @override
  String get editorCloseTabsToRight => '關閉右側分頁';

  @override
  String get editorCompareFailedTitle => '比較失敗';

  @override
  String editorCompareTitle(String title) {
    return '比較：$title';
  }

  @override
  String get editorCopiedToClipboard => '已複製到剪貼簿';

  @override
  String get editorCopySelectedTextTooltip => '複製選取的文字 (⌘C)';

  @override
  String get editorCopyText => '複製文字';

  @override
  String editorCouldNotExport(String title) {
    return '無法匯出 $title';
  }

  @override
  String editorCouldNotImportStamps(String error) {
    return '無法匯入戳記：$error';
  }

  @override
  String editorCouldNotInsertDropped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '無法插入拖放的 PDF',
      one: '無法插入拖放的 PDF',
    );
    return '$_temp0';
  }

  @override
  String get editorOpenNoSpace => '此裝置的可用儲存空間不足。請釋出一些空間，然後再試一次。';

  @override
  String get editorOpenUnreadable =>
      'DartPDF 無法讀取該檔案。如果檔案儲存在線上，請檢查網路連線，然後重新開啟或分享。';

  @override
  String editorCouldNotOpenDetail(String title, String error) {
    return '無法開啟 $title\n$error';
  }

  @override
  String get editorCouldNotOpenFolder => '無法開啟所在資料夾';

  @override
  String editorCouldNotOpenSecond(String error) {
    return '無法開啟第二個檔案\n$error';
  }

  @override
  String editorCouldNotOpenSelected(String error) {
    return '無法開啟選取的檔案\n$error';
  }

  @override
  String editorCouldNotOpenUrl(String url) {
    return '無法開啟 $url';
  }

  @override
  String editorCouldNotPrint(String title) {
    return '無法列印 $title';
  }

  @override
  String editorCouldNotReopen(String title) {
    return '無法重新開啟 $title';
  }

  @override
  String editorReopenFilesUnavailable(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '上次工作階段中的 $count 份文件已無法使用，可能已被移動、重新命名或刪除。',
      one: '$title 已無法使用，可能已被移動、重新命名或刪除。',
    );
    return '$_temp0';
  }

  @override
  String editorSaveOriginUnavailable(String title) {
    return '無法將 $title 儲存到原位置，它可能已被移動或刪除。請選擇儲存位置。';
  }

  @override
  String editorCouldNotSign(String error) {
    return '無法數位簽署：$error';
  }

  @override
  String get editorDiscard => '捨棄';

  @override
  String get editorDiscardChangesTitle => '捨棄變更？';

  @override
  String get editorDocumentSigned => '文件已數位簽署';

  @override
  String get editorDownload => '下載';

  @override
  String editorAddDroppedFileTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '新增拖放的檔案',
      one: '新增拖放的檔案',
    );
    return '$_temp0';
  }

  @override
  String editorAddDroppedFileMessage(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '要在新分頁中分別開啟這 $count 個檔案，還是將它們插入「$title」？',
      one: '要在新分頁中開啟此檔案，還是將它插入「$title」？',
    );
    return '$_temp0';
  }

  @override
  String incomingMixedOpen(int count) {
    return '開啟 $count 個檔案';
  }

  @override
  String incomingMixedCombine(int count) {
    return '合併 $count 個檔案';
  }

  @override
  String get fileTypePdfsAndPictures => 'PDF 和圖片';

  @override
  String get editorPictureUnreadable => 'DartPDF 無法讀取此圖片。圖片可能已損毀。';

  @override
  String get editorDropToOpen => '拖放 PDF 或圖片以開啟';

  @override
  String get editorDropToOpenOrInsert => '拖放 PDF 或圖片以開啟或插入';

  @override
  String get editorInsertPages => '插入頁面';

  @override
  String editorInsertedButFailed(int count, String files) {
    return '已插入 $count；無法讀取 $files';
  }

  @override
  String editorInsertedIntoTitle(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已將 $count 個 PDF 插入 $title',
      one: '已將頁面插入 $title',
    );
    return '$_temp0';
  }

  @override
  String editorInvalidLink(String uri) {
    return '無效的連結：$uri';
  }

  @override
  String get editorJavaScriptIgnored => '此文件嘗試執行 JavaScript（已忽略）';

  @override
  String get editorLoadingFullDocument => '正在載入完整文件';

  @override
  String get editorMenuCompareWith => '與…比較';

  @override
  String get editorMenuDigitallySign => '數位簽署…';

  @override
  String get editorMenuDigitallySigning => '正在數位簽署…';

  @override
  String get editorMenuExportImage => '將頁面匯出為影像…';

  @override
  String get editorMenuNewDocument => '新文件…';

  @override
  String get editorMenuNewWindow => '新增視窗';

  @override
  String get editorMoveToNewWindow => '移至新視窗';

  @override
  String get editorUnableToOpenNewWindow => '無法開啟新視窗';

  @override
  String get editorMenuOcr => 'OCR…';

  @override
  String get editorMenuOpen => '開啟 PDF…';

  @override
  String get editorMenuPrint => '列印…';

  @override
  String get editorMenuSaveAs => '另存新檔…';

  @override
  String get editorMenuScanDocument => '掃描為新文件…';

  @override
  String get editorMenuInsertDocument => '插入文件…';

  @override
  String get editorMenuInsertScan => '插入掃描件…';

  @override
  String get editorScanFailed => '無法掃描文件。';

  @override
  String get editorInsertedScan => '已插入掃描的頁面。';

  @override
  String get editorMenuSettings => '設定';

  @override
  String get editorMenuSectionFile => '檔案';

  @override
  String get editorMenuSectionDocument => '此文件';

  @override
  String get editorMenuSectionApp => '應用程式';

  @override
  String get editorMenuReadOnly => '唯讀';

  @override
  String get editorMenuSearchActions => '搜尋操作…';

  @override
  String get paletteHint => '搜尋操作、工具和面板';

  @override
  String get paletteNoMatch => '沒有相符的命令';

  @override
  String get paletteKeyHints => '↑↓ 移動 · ⏎ 執行 · esc 關閉';

  @override
  String paletteCount(int count) {
    return '$count 個命令';
  }

  @override
  String paletteCountFiltered(int count, int total) {
    return '$total 個中的 $count 個';
  }

  @override
  String get paletteSourceMenu => '選單';

  @override
  String get paletteSourcePanel => '面板';

  @override
  String get paletteSourceView => '檢視';

  @override
  String get paletteSourceFile => '檔案';

  @override
  String paletteSourceTool(String group) {
    return '$group工具';
  }

  @override
  String get paletteNeedsDocument => '需要開啟文件';

  @override
  String editorNamedAction(String name) {
    return '具名動作：$name';
  }

  @override
  String get editorNoRecentFiles => '沒有最近使用的檔案';

  @override
  String editorOcrTitle(String title) {
    return '$title（OCR）';
  }

  @override
  String editorOcrTooltip(String title) {
    return 'OCR · $title';
  }

  @override
  String get editorOpenDocBeforeOcr => '執行 OCR 前請先開啟文件';

  @override
  String get editorOpenFailedTitle => '開啟失敗';

  @override
  String editorOpenInNewTab(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '在新分頁中開啟',
      one: '在新分頁中開啟',
    );
    return '$_temp0';
  }

  @override
  String get editorOpenPdfNewTab => '在新分頁中開啟 PDF';

  @override
  String get editorOpenRecent => '開啟最近使用';

  @override
  String get editorViewAllRecentFiles => '查看所有最近使用的檔案…';

  @override
  String get editorOpenTabs => '開啟的分頁';

  @override
  String get editorOpeningDocumentSemantic => '正在開啟文件';

  @override
  String get editorOpeningPdf => '正在開啟 PDF…';

  @override
  String editorOpeningTitle(String title) {
    return '正在開啟 $title…';
  }

  @override
  String editorPageNumber(int number) {
    return '第 $number 頁';
  }

  @override
  String get editorPreviewComparison => '比較';

  @override
  String get editorPreviewCouldNotOpen => '無法開啟';

  @override
  String get editorPreviewOpening => '正在開啟';

  @override
  String get editorPreviewPdf => 'PDF';

  @override
  String editorRecoveredUnsavedChanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已復原上次工作階段中 $count 份文件的未儲存變更。',
      one: '已復原上次工作階段中未儲存的變更。',
    );
    return '$_temp0';
  }

  @override
  String get editorSignatureRemoved => '已移除簽名';

  @override
  String get editorSnapshotCopied => '已將快照複製到剪貼簿';

  @override
  String get editorSnapshotCopyFailed => '無法將快照複製到剪貼簿';

  @override
  String get editorSearchTabs => '搜尋分頁';

  @override
  String get editorClearTabSearch => '清除搜尋';

  @override
  String get editorNoMatchingTabs => '沒有相符的分頁';

  @override
  String get editorTabs => '分頁';

  @override
  String editorTabsOpenCount(int count) {
    return '已開啟 $count 個';
  }

  @override
  String get editorSelectTabs => '選取分頁';

  @override
  String get editorCloseSelectedTabs => '關閉所選';

  @override
  String get editorSaveCopies => '儲存副本';

  @override
  String editorTabsNotShared(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '有 $count 個分頁無法讀取，已略過。',
    );
    return '$_temp0';
  }

  @override
  String editorUnsavedChangesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '有 $count 份文件有未儲存的變更。',
      one: '有一份文件有未儲存的變更。',
    );
    return '$_temp0';
  }

  @override
  String editorUnsupportedAction(String type) {
    return '不支援的動作：$type';
  }

  @override
  String get editorUntitled => '未命名';

  @override
  String editorUpdateAvailable(String version) {
    return 'DartPDF $version 已可使用。';
  }

  @override
  String get editorUpdateLater => '稍後';

  @override
  String get updateInstallNow => '立即更新';

  @override
  String get updateDownloadingTitle => '正在下載更新';

  @override
  String get updatePreparing => '正在準備…';

  @override
  String updateDownloadingPercent(int percent) {
    return '正在下載… $percent%';
  }

  @override
  String get updateRestarting => '正在重新啟動以完成更新…';

  @override
  String get updateHandedOff => '更新已下載。正在開啟安裝程式…';

  @override
  String updateFailed(String error) {
    return '更新失敗：$error';
  }

  @override
  String get editorViewAllTabs => '檢視所有分頁';

  @override
  String imgExportDpiValue(int dpi) {
    return '$dpi dpi';
  }

  @override
  String get imgExportExport => '匯出';

  @override
  String get imgExportFormat => '格式';

  @override
  String get imgExportResolution => '解析度';

  @override
  String get imgExportTitle => '將頁面匯出為影像';

  @override
  String get newDocCreate => '建立';

  @override
  String get newDocLandscape => '橫向';

  @override
  String get newDocOrientation => '方向';

  @override
  String get newDocPageSize => '頁面大小';

  @override
  String get newDocPortrait => '直向';

  @override
  String get newDocTitle => '新文件';

  @override
  String get none => '無';

  @override
  String get ocrAlreadyRunning => 'OCR 已在執行中 - 請等待其完成或取消它';

  @override
  String get ocrBrowserInitFailed => '瀏覽器 OCR 初始化失敗';

  @override
  String get ocrCancelled => '已取消 OCR';

  @override
  String ocrCancelledAfterSpans(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已在 $count 個文字範圍後取消 OCR',
      one: '已在 1 個文字範圍後取消 OCR',
    );
    return '$_temp0';
  }

  @override
  String get ocrDownload => '下載';

  @override
  String ocrDownloadFailed(String error) {
    return '無法下載 OCR 模型：$error';
  }

  @override
  String ocrDownloadPromptBody(String size, String model) {
    return '新增可選取的文字圖層需要裝置端 OCR 模型$size。它只會下載一次，之後便可離線執行。\n\n模型：$model';
  }

  @override
  String get ocrDownloadPromptTitle => '下載 OCR 模型？';

  @override
  String ocrFailed(String error) {
    return 'OCR 失敗：$error';
  }

  @override
  String ocrModelApproxSize(int mb) {
    return '(~$mb MB)';
  }

  @override
  String get ocrNotAvailable => '此平台不支援裝置端 OCR';

  @override
  String ocrResult(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'OCR 新增了 $count 個文字範圍 - 現在可選取頁面文字',
      one: 'OCR 新增了 1 個文字範圍 - 現在可選取頁面文字',
      zero: 'OCR 在這些頁面上找不到文字',
    );
    return '$_temp0';
  }

  @override
  String get ocrWebPromptBody =>
      '網頁 OCR 會下載一個小型文字辨識模型（PP-OCRv5，約 21 MB），並透過 WebAssembly 在本機執行。PDF 頁面會留在此瀏覽器中；只在首次使用時取得模型檔案。';

  @override
  String get ocrWebPromptTitle => '在此瀏覽器中執行 AI OCR？';

  @override
  String get ocrWebStart => '開始 OCR';

  @override
  String get ok => '確定';

  @override
  String get paste => '貼上';

  @override
  String get printPreviewFrom => '起始';

  @override
  String get printPreviewTo => '結束';

  @override
  String get redo => '重做';

  @override
  String get remove => '移除';

  @override
  String get rename => '重新命名';

  @override
  String get reset => '重設';

  @override
  String get save => '儲存';

  @override
  String get settingsAbout => '關於';

  @override
  String get settingsAppearance => '外觀';

  @override
  String get settingsCheckNow => '立即檢查';

  @override
  String get settingsLanguage => '語言';

  @override
  String get settingsLanguageSystem => '系統預設';

  @override
  String get settingsCheckingForUpdates => '正在檢查更新…';

  @override
  String get settingsCouldNotOpenDownload => '無法開啟下載';

  @override
  String get settingsCouldNotOpenSystemSettings => '無法開啟系統設定';

  @override
  String get settingsDeveloperTools => '開發者工具';

  @override
  String get settingsDeveloperToolsSubtitle => '指標、記錄、算繪模式 (F12)';

  @override
  String settingsDownloadVersion(String version) {
    return '下載 $version';
  }

  @override
  String get settingsOpenSettings => '開啟設定';

  @override
  String settingsRecentCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已記住 $count 個',
      one: '已記住 1 個',
      zero: '沒有最近使用的檔案',
    );
    return '$_temp0';
  }

  @override
  String get settingsRecentFiles => '最近使用的檔案';

  @override
  String get settingsSetUpAsDefault => '設定為預設應用程式';

  @override
  String get settingsSystem => '系統';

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
  String get settingsThemeDark => '深色';

  @override
  String get settingsThemeLight => '淺色';

  @override
  String get settingsThemeSystem => '系統';

  @override
  String get settingsTitle => '設定';

  @override
  String settingsUpToDate(String version) {
    return '您使用的是最新版本 ($version)。';
  }

  @override
  String settingsUpdateAvailable(String version, String currentVersion) {
    return '版本 $version 已可使用（您目前為 $currentVersion）。';
  }

  @override
  String get settingsUpdateFailed => '無法檢查更新。請稍後再試。';

  @override
  String settingsUpdateIdle(String name, String version) {
    return '您使用的是 $name $version。';
  }

  @override
  String get settingsNightlyUpdates => 'Nightly 更新';

  @override
  String get settingsNightlyUpdatesSubtitle =>
      '自動接收來自 main 的未簽署 Windows/macOS 測試版本更新通知。';

  @override
  String get settingsWebNightly => '試用每夜建置版網頁應用程式';

  @override
  String get settingsWebNightlySubtitle =>
      '開啟每晚從 main 建置的網頁應用程式測試版。檔案、最近的文件和設定會在各網站分別儲存。';

  @override
  String get settingsWebStable => '切換到穩定版網頁應用程式';

  @override
  String get settingsWebStableSubtitle => '開啟目前的發行版本。檔案、最近的文件和設定會在各網站分別儲存。';

  @override
  String get settingsUpdates => '更新';

  @override
  String get settingsViewSource => '在 GitHub 上檢視原始碼';

  @override
  String get settingsReportIssue => '在 GitHub 上回報問題';

  @override
  String get settingsEmailFeedback => '透過電子郵件傳送意見回饋';

  @override
  String get undo => '復原';

  @override
  String get welcomeCopyName => '複製名稱';

  @override
  String get welcomeCopyPath => '複製路徑';

  @override
  String get welcomeDropHeadline => '將 PDF 拖放到這裡';

  @override
  String get welcomeHeadline => '開啟或建立 PDF';

  @override
  String get welcomeNewDocument => '新增文件';

  @override
  String get welcomeOpen => '開啟';

  @override
  String get welcomeOpenInNewWindow => '在新視窗中開啟';

  @override
  String get welcomeOpenPdf => '開啟 PDF';

  @override
  String get welcomePickAgainToReopen => '再次選取以重新開啟';

  @override
  String get welcomePrivacy => '您的文件永遠不會離開您的裝置。';

  @override
  String get welcomeRecent => '最近使用';

  @override
  String get welcomeSearchRecentFiles => '搜尋最近使用的檔案';

  @override
  String get welcomeNoMatchingRecentFiles => '沒有符合搜尋條件的最近使用檔案';

  @override
  String get welcomeRemoveFromRecent => '從最近使用中移除';

  @override
  String get welcomeSubtitle => '註解、填寫表單、簽署及編輯文字。';

  @override
  String get welcomeTapToReopen => '點一下以重新開啟';

  @override
  String get welcomeViewAsGrid => '網格檢視';

  @override
  String get welcomeViewAsList => '清單檢視';

  @override
  String settingsDefaultAppSubtitle(String platform) {
    String _temp0 = intl.Intl.selectLogic(
      platform,
      {
        'web': '安裝網頁應用程式，然後將其選為 PDF 檔案的開啟方式。',
        'windows': '開啟 Windows 的 PDF 預設應用程式設定。',
        'macos': '依照 Finder 的「永遠以此開啟」步驟操作。',
        'linux': '使用您桌面環境的預設應用程式設定。',
        'android': '開啟 PDF 時選擇 DartPDF，然後點選「一律」。',
        'ios': '使用「檔案」中的「分享」或「開啟方式」將 PDF 傳送至此。',
        'other': '設定您系統的 PDF 檔案處理程式。',
      },
    );
    return '$_temp0';
  }

  @override
  String settingsDefaultAppInstructions(String platform) {
    String _temp0 = intl.Intl.selectLogic(
      platform,
      {
        'web': '先從瀏覽器安裝 DartPDF。然後使用瀏覽器或作業系統的檔案處理程式設定，將 PDF 檔案關聯至已安裝的應用程式。',
        'windows':
            'Windows 設定會開啟至「預設應用程式」。搜尋「.pdf」或「PDF」，選擇目前的 PDF 應用程式，然後選取 DartPDF。',
        'macos':
            '在 Finder 中選取任一 PDF，選擇「檔案」>「取得資訊」，展開「打開檔案的應用程式」，選擇 DartPDF，然後按一下「全部更改…」。',
        'linux':
            '開啟桌面環境的「預設應用程式」設定，或在「檔案」中的 PDF 上按一下右鍵，選擇「內容」，並將 DartPDF 設為 PDF 文件的預設值。',
        'android':
            '從「檔案」或「下載」開啟 PDF，在應用程式選擇器中選擇 DartPDF，然後選取「一律」。如果已有其他應用程式開啟 PDF，請先在 Android 設定中清除該應用程式的預設值。',
        'ios':
            'iOS 不提供全域預設 PDF 編輯器。請使用「檔案」>「分享」，或長按 PDF 並選擇「分享/開啟方式」，然後選擇 DartPDF。',
        'other': '使用系統的檔案處理程式設定，將 PDF 文件關聯至 DartPDF。',
      },
    );
    return '$_temp0';
  }

  @override
  String get ocrChipDownloadingModel => '正在下載 OCR 模型…';

  @override
  String ocrChipDownloadingModelPercent(int percent) {
    return '正在下載模型 $percent%';
  }

  @override
  String ocrChipRecognising(int page, int pageCount) {
    return 'OCR 第 $page/$pageCount 頁';
  }

  @override
  String get ocrChipRecognisingText => '正在辨識文字…';

  @override
  String get ocrChipPreparing => '正在載入 OCR 模型…';

  @override
  String get ocrChipFinishing => '正在完成 OCR…';

  @override
  String get fileTypePdf => 'PDF 文件';

  @override
  String get fileTypeImages => '影像';

  @override
  String get fileTypeStampBundle => 'DartPDF 戳記';

  @override
  String get appSigKeyFileType => 'RSA 私密金鑰';

  @override
  String get appSigCertificateFileType => 'X.509 憑證';

  @override
  String get appSigErrorNoCertificateSelected => '請至少選擇一個 X.509 憑證。';

  @override
  String appSigErrorInvalidCertificate(int index) {
    return '憑證 $index 不是有效的 X.509。';
  }

  @override
  String get appSigErrorKeyCertificateMismatch => '私密金鑰與任何選取的 RSA 憑證都不相符。';

  @override
  String get appSigErrorEncryptedKeyUnsupported =>
      '不支援加密的私密金鑰。請選擇未加密的 RSA PKCS#1 或 PKCS#8 金鑰。';

  @override
  String get appSigErrorKeyNotRsa => '私密金鑰不是未加密的 RSA PKCS#1 或 PKCS#8 金鑰。';

  @override
  String get appSigErrorNoCertificateFound => '找不到 X.509 憑證。';

  @override
  String get imageSourceTakePhoto => '拍照';

  @override
  String get imageSourceChooseFile => '選擇檔案';

  @override
  String get imageSourceCameraFailed => '無法拍照';

  @override
  String get settingsCachedDocuments => '快取的文件';

  @override
  String settingsCacheUsage(String used, String limit) {
    return '已使用 $used MiB，共 $limit MiB';
  }

  @override
  String settingsCacheExplanation(String limit) {
    return '超過 $limit MiB 的檔案不會快取。清除後會保留最近使用的檔案清單、開啟的文件和未儲存的變更；若要重新開啟快取的檔案，需再次選取檔案。';
  }

  @override
  String get settingsClearCachedDocuments => '清除快取的文件';

  @override
  String get settingsCacheUnavailable => '無法取得快取大小';

  @override
  String get settingsCacheClearFailed => '無法清除快取的文件。請重試。';

  @override
  String get editorMenuReduceFileSize => '縮小檔案大小…';

  @override
  String get reduceSizeEncrypted => '無法最佳化加密的 PDF。';

  @override
  String get reduceSizeIncomplete => '請等待文件載入完成後再縮小其大小。';

  @override
  String get lineArtSuggestion => '此 PDF 將掃描的圖紙儲存為向量線條。將其轉換為影像可縮小檔案並加快開啟速度。';

  @override
  String get lineArtSuggestionAction => '縮小大小';

  @override
  String get whatsNew => '新功能';

  @override
  String get whatsNewInstalled => '已安裝';

  @override
  String get whatsNewUnavailable => '此版本未提供版本資訊。';

  @override
  String whatsNewNightlyTickets(String version) {
    return '自 $version 以來的工單';
  }

  @override
  String whatsNewNightlyNoTickets(String version) {
    return '自 $version 以來沒有新工單。';
  }

  @override
  String whatsNewNightlyNewer(String commit) {
    return '來自比此版本更新的每夜版（$commit）。';
  }

  @override
  String get whatsNewNightlyUnavailable => '無法載入此每夜版的工單。請檢查網路連線後再試一次。';

  @override
  String incomingFilesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '開啟 $count 個 PDF',
    );
    return '$_temp0';
  }

  @override
  String get incomingFilesMessage =>
      '要在各自的分頁中開啟每個檔案,還是將它們合併成一份新文件?拖曳檔案即可設定合併順序。';

  @override
  String get incomingFilesCombine => '合併';

  @override
  String incomingFilesCombineTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '合併 $count 個 PDF',
    );
    return '$_temp0';
  }

  @override
  String get incomingFilesCombineMessage => '拖曳檔案即可設定合併順序。';

  @override
  String get appMenuNew => '新增';

  @override
  String get appMenuOpen => '開啟';

  @override
  String get appMenuPrint => '列印';

  @override
  String get appMenuSign => '簽署';

  @override
  String get appMenuRecent => '最近';

  @override
  String get appMenuSeeAll => '查看全部';

  @override
  String get appMenuExport => '匯出';

  @override
  String get appMenuMoreTools => '更多工具';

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
  String get launcherOfferTitle => '將 DartPDF 加入應用程式？';

  @override
  String get launcherOfferBody => '設定啟動器，以便在應用程式搜尋中找到 DartPDF。預設 PDF 閱讀器不會變更。';

  @override
  String get launcherOfferRegister => '設定啟動器';

  @override
  String get launcherOfferLater => '稍後再說';

  @override
  String get launcherOfferNever => '不再顯示';

  @override
  String get launcherOfferError => '無法儲存此變更。請重試或選擇「稍後再說」。';

  @override
  String get editorMenuImportFormData => '匯入表單資料或註解…';

  @override
  String get editorMenuExportFdf => '將表單資料匯出為 FDF…';

  @override
  String get editorMenuExportXfdf => '將表單資料匯出為 XFDF…';

  @override
  String get editorMenuExportXdp => '匯出為 XDP…';

  @override
  String get fileTypeFormData => '表單資料（FDF、XFDF、XDP）';

  @override
  String get fileTypeCsv => 'CSV 試算表';

  @override
  String get fileTypeXdp => 'XDP 表單套件';

  @override
  String editorImportedFormData(int fields, int comments) {
    return '已匯入表單資料 - 欄位：$fields，註解：$comments';
  }

  @override
  String get editorImportFormDataNothing => '該檔案中沒有與此文件相符的內容';

  @override
  String editorCouldNotImportFormData(String name, String error) {
    return '無法匯入 $name：$error';
  }

  @override
  String get editorMenuFormData => '表單資料和註解';

  @override
  String get paletteTermsReduceFileSize => '壓縮;縮小;減小大小;壓縮PDF';

  @override
  String get paletteTermsAddText => '新增文字;輸入文字;文字方塊';

  @override
  String get paletteTermsMarkupsList => '評論;審閱;登記表;表格;篩選;匯出 CSV;試算表;Excel';

  @override
  String get paletteTermsSignature => '簽名;繪製簽名;手寫簽名';

  @override
  String get tiledPdfTitle => '匯出分幅 PDF';

  @override
  String get tiledPdfMargin => '邊界（毫米）';

  @override
  String get tiledPdfOverlap => '重疊（毫米）';

  @override
  String get tiledPdfSizeBy => '大小';

  @override
  String get tiledPdfSizeByScale => '設定比例';

  @override
  String get tiledPdfSizeBySheets => '符合指定張數';

  @override
  String get tiledPdfSheetCount => '張數';

  @override
  String get tiledPdfOrientationAuto => '自動';

  @override
  String tiledPdfLayout(int count, int columns, int rows, String scale) {
    return '張數：$count（橫 $columns × 縱 $rows），比例 $scale%';
  }

  @override
  String get tiledPdfFlattened => '可見註解會合併到副本中，原始檔仍可編輯。';

  @override
  String get tiledPdfInvalid => '請檢查縮放比例、邊界和重疊值。每張圖面最多可分為 999 張。';

  @override
  String get tiledPdfSourceUnsupported => '僅支援對已完整載入且未加密的 PDF 進行分幅。';

  @override
  String get crashTitle => 'DartPDF 上次當機了';

  @override
  String get crashQuestion => '要傳送這份報告來協助解決問題嗎？只會傳送以下內容。';

  @override
  String get crashSend => '傳送';

  @override
  String get crashDecline => '不傳送';

  @override
  String get crashSent => '已傳送當機報告';

  @override
  String get crashFailure => '無法傳送報告。請檢查網路連線後再試一次。';

  @override
  String get privacyPolicy => '隱私權政策';

  @override
  String get crashWebTitle => '上次使用 DartPDF 時發生錯誤';
}
