// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_editor_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Turkish (`tr`).
class DartPdfEditorLocalizationsTr extends DartPdfEditorLocalizations {
  DartPdfEditorLocalizationsTr([String locale = 'tr']) : super(locale);

  @override
  String get textVerticalAlign => 'Dikey hizalama';

  @override
  String get textAlignTop => 'Metni üste hizala';

  @override
  String get textAlignMiddle => 'Metni dikey ortala';

  @override
  String get textAlignBottom => 'Metni alta hizala';

  @override
  String get add => 'Ekle';

  @override
  String get annotCaret => 'Şapka işareti';

  @override
  String get annotCircle => 'Daire';

  @override
  String get annotFileAttachment => 'Dosya eki';

  @override
  String get annotFreeText => 'Metin kutusu';

  @override
  String get annotHighlight => 'Vurgu';

  @override
  String get annotInk => 'Kalem';

  @override
  String get annotLine => 'Çizgi';

  @override
  String get annotLink => 'Bağlantı';

  @override
  String get annotPolygon => 'Çokgen';

  @override
  String get annotPolyline => 'Çoklu çizgi';

  @override
  String get annotRedact => 'Karartma';

  @override
  String get annotSquare => 'Kare';

  @override
  String get annotSquiggly => 'Dalgalı';

  @override
  String get annotStamp => 'Damga';

  @override
  String get annotStrikeOut => 'Üstü çizili';

  @override
  String get annotText => 'Not';

  @override
  String get notePopupKeepOpen => 'Açık tut';

  @override
  String get annotUnderline => 'Altı çizili';

  @override
  String get annotWidget => 'Form alanı';

  @override
  String get apply => 'Uygula';

  @override
  String get bookmarkAdd => 'Yer imi ekle';

  @override
  String get bookmarkAddChild => 'Alt yer imi ekle';

  @override
  String get bookmarkCollapse => 'Daralt';

  @override
  String get bookmarkDelete => 'Yer imini sil';

  @override
  String get bookmarkEdit => 'Yer imini düzenle';

  @override
  String get bookmarkEmpty => 'Yer imi yok';

  @override
  String get bookmarkExpand => 'Genişlet';

  @override
  String get bookmarkExpandedByDefault => 'Varsayılan olarak genişletilmiş';

  @override
  String get bookmarkNoDestination => 'Hedef yok';

  @override
  String get bookmarkPageFieldLabel => 'Sayfa';

  @override
  String bookmarkPageLabel(int number) {
    return 'Sayfa $number';
  }

  @override
  String bookmarkPageRangeHint(int count) {
    return '1-$count';
  }

  @override
  String get bookmarkTitle => 'Yer imleri';

  @override
  String get bookmarkTitleLabel => 'Başlık';

  @override
  String get bookmarkUntitled => 'Başlıksız';

  @override
  String get cancel => 'İptal';

  @override
  String get clear => 'Temizle';

  @override
  String get close => 'Kapat';

  @override
  String get colorApplyingChanges => 'Renk değişiklikleri uygulanıyor…';

  @override
  String get colorColorFormat => 'Renk biçimi';

  @override
  String get colorColorTitle => 'Renk';

  @override
  String colorColorsSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count renk seçildi',
      one: '$count renk seçildi',
    );
    return '$_temp0';
  }

  @override
  String get colorDocumentColors => 'Belge renkleri';

  @override
  String get colorFillColors => 'Dolgu renkleri';

  @override
  String get colorFind => 'Bul';

  @override
  String get colorInDocument => 'Belgede';

  @override
  String get colorNoColorsFound => 'Henüz renk bulunamadı';

  @override
  String get colorNoPageContentColors => 'Sayfa içeriği rengi bulunamadı';

  @override
  String get colorPalette => 'Palet';

  @override
  String get colorPickColor => 'Renk seç';

  @override
  String get colorProcessingTitle => 'Renk işleme';

  @override
  String get colorRecent => 'Son kullanılanlar';

  @override
  String get colorReplace => 'Değiştir';

  @override
  String get colorReplaceWithTransparent => 'Saydamla değiştir';

  @override
  String get colorScanning => 'Taranıyor…';

  @override
  String colorScanningProgress(int progress, int total) {
    return 'Taranıyor $progress / $total';
  }

  @override
  String colorSelectedPages(int count) {
    return 'Seçili sayfalar ($count)';
  }

  @override
  String get colorStrokeColors => 'Çizgi renkleri';

  @override
  String get colorTolerance => 'Tolerans';

  @override
  String get colorTransparent => 'Saydam';

  @override
  String get colorWholeDocument => 'Tüm belge';

  @override
  String get compareAdded => 'Eklendi';

  @override
  String get compareAfter => 'Sonra';

  @override
  String get compareAlignAllPages => 'Tüm sayfalarda kullan';

  @override
  String get compareAlignAutomatic => 'Otomatik';

  @override
  String compareAlignDetail(double scale, double distance) {
    final intl.NumberFormat scaleNumberFormat =
        intl.NumberFormat.decimalPatternDigits(
            locale: localeName, decimalDigits: 1);
    final String scaleString = scaleNumberFormat.format(scale);
    final intl.NumberFormat distanceNumberFormat =
        intl.NumberFormat.decimalPatternDigits(
            locale: localeName, decimalDigits: 1);
    final String distanceString = distanceNumberFormat.format(distance);

    return 'Boyut %$scaleString, $distanceString mm kaydırıldı';
  }

  @override
  String get compareAllHidden => 'Tüm değişiklikler gizli';

  @override
  String get compareBefore => 'Önce';

  @override
  String compareChangeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count değişiklik',
      one: '1 değişiklik',
    );
    return '$_temp0';
  }

  @override
  String get compareChanged => 'Değişti';

  @override
  String get compareChangeList => 'Değişiklik listesi';

  @override
  String compareChangePosition(int current, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count değişiklik',
      one: '1 değişiklik',
    );
    return '$current / $_temp0';
  }

  @override
  String get compareComparing => 'Karşılaştırılıyor…';

  @override
  String get compareEmptyLabel => '(boş)';

  @override
  String compareFailedPage(int page) {
    return 'Sayfa $page karşılaştırılamadı';
  }

  @override
  String get compareLineUp => 'Paftaları hizala';

  @override
  String get compareMoveLeft => 'Sola taşı';

  @override
  String get compareMoveRight => 'Sağa taşı';

  @override
  String get compareNextChange => 'Sonraki değişiklik';

  @override
  String get compareNoChanges => 'Değişiklik yok';

  @override
  String get compareNoDifferences => 'İki belge arasında fark yok';

  @override
  String get compareOverlay => 'Bindirme';

  @override
  String comparePageAdded(int page) {
    return 'Sayfa $page eklendi';
  }

  @override
  String comparePageHeader(int page) {
    return 'Sayfa $page';
  }

  @override
  String comparePageOnlyBefore(int page) {
    return 'Sayfa $page yalnızca “Önce” belgesinde var';
  }

  @override
  String comparePageRemoved(int page) {
    return 'Sayfa $page kaldırıldı';
  }

  @override
  String comparePickNew(int number) {
    return 'Nokta $number/2: “Sonra” bölmesinde aynı köşeye dokunun';
  }

  @override
  String comparePickOld(int number) {
    return 'Nokta $number/2: “Önce” bölmesinde belirgin bir köşeye dokunun';
  }

  @override
  String get comparePickPoints => 'İki nokta seç';

  @override
  String get comparePointsDoNotFit =>
      'Bu noktalar sayfaları hizalamıyor. Her iki sayfada da birbirinden uzak aynı iki yeri seçin.';

  @override
  String get comparePreviousChange => 'Önceki değişiklik';

  @override
  String get compareRemoved => 'Kaldırıldı';

  @override
  String get compareSideBySide => 'Yan yana';

  @override
  String get compareSwap => 'Önce ve sonrayı değiştir';

  @override
  String get compareUnchanged => 'Değişmedi';

  @override
  String get copy => 'Kopyala';

  @override
  String get cut => 'Kes';

  @override
  String get delete => 'Sil';

  @override
  String get done => 'Bitti';

  @override
  String get edit => 'Düzenle';

  @override
  String get editorViewAuthorNameTitle => 'Yazar adı';

  @override
  String get lineStyleDashDot => 'Çizgi-nokta';

  @override
  String get lineStyleDashed => 'Kesikli';

  @override
  String get lineStyleDotted => 'Noktalı';

  @override
  String get lineStyleSolid => 'Düz';

  @override
  String get measCalibrate => 'Kalibre et';

  @override
  String get measCalibrateScale => 'Ölçeği kalibre et';

  @override
  String get measDepthLabel => 'Derinlik: ';

  @override
  String get measKindAngle => 'Açı';

  @override
  String get measKindArc => 'Yay';

  @override
  String get measKindArea => 'Alan';

  @override
  String get measKindCount => 'Sayım';

  @override
  String get measKindLength => 'Uzunluk';

  @override
  String get measKindNetArea => 'Net alan';

  @override
  String get measKindPerimeter => 'Çevre';

  @override
  String get measKindSlope => 'Eğim';

  @override
  String get measKindVolume => 'Hacim';

  @override
  String get measLineRepresents => 'Çizdiğiniz çizgi şunu temsil ediyor:';

  @override
  String get measMeasure => 'Ölç';

  @override
  String get measThisPage => 'Bu sayfa';

  @override
  String get measAllUnscaled => 'Ölçeği olmayan tüm sayfalar';

  @override
  String get measSetScale => 'Ölçüm ölçeğini ayarla';

  @override
  String get measSetScaleButton => 'Ölçeği ayarla';

  @override
  String get measVolumeDepth => 'Hacim derinliği';

  @override
  String get measCustomValueTitle => 'Ölçü değeri';

  @override
  String get menuAddNode => 'Düğüm ekle';

  @override
  String get menuEditMeasurementValue => 'Ölçü değerini düzenle';

  @override
  String get menuAddLeader => 'Gösterge çizgisi ekle';

  @override
  String menuApplyAnnotationsToPagesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ek açıklamaları sayfalara uygula',
      one: 'Ek açıklamayı sayfalara uygula',
    );
    return '$_temp0';
  }

  @override
  String get menuApplyToPages => 'Sayfalara uygula…';

  @override
  String get propLeader => 'Kılavuz çizgisi';

  @override
  String get propOutlineWidth => 'Anahat kalınlığı';

  @override
  String get menuRotateSelection => 'Seçimin merkezi etrafında döndür…';

  @override
  String get menuRotateEach => 'Her açıklamayı döndür…';

  @override
  String get rotationAngleTitle => 'Döndürme (derece, saat yönünün tersine)';

  @override
  String get menuGroup => 'Grupla';

  @override
  String get menuUngroup => 'Grubu çöz';

  @override
  String get menuBringToFront => 'Öne getir';

  @override
  String get menuCheck => 'İşaretle';

  @override
  String get menuChooseValue => 'Değer seç…';

  @override
  String get menuClearCheck => 'İşareti kaldır';

  @override
  String get menuConvertToCheckBox => 'Onay kutusuna dönüştür';

  @override
  String get menuConvertToImageButton => 'Görsel düğmesine dönüştür';

  @override
  String get menuConvertToTextField => 'Metin alanına dönüştür';

  @override
  String get menuDeleteField => 'Alanı sil';

  @override
  String get menuEditValue => 'Değeri düzenle…';

  @override
  String get menuFieldName => 'Alan adı';

  @override
  String get menuFieldValue => 'Alan değeri';

  @override
  String get menuFlattenForm => 'Formu düzleştir';

  @override
  String get menuLock => 'Kilitle';

  @override
  String get menuUnlock => 'Kilidi aç';

  @override
  String get menuRecolour => 'Yeniden renklendir…';

  @override
  String get menuSaveAsImage => 'Görsel olarak kaydet…';

  @override
  String get menuRemoveNode => 'Düğümü kaldır';

  @override
  String get menuRemoveLeader => 'Gösterge çizgisini kaldır';

  @override
  String get menuAddNoteHere => 'Buraya not ekle';

  @override
  String get menuEditLink => 'Bağlantıyı düzenle…';

  @override
  String get menuRemoveLink => 'Bağlantıyı kaldır';

  @override
  String get linkEditDialogTitle => 'Bağlantıyı düzenle';

  @override
  String get menuSaveToStamps => 'Damgalara kaydet';

  @override
  String get menuSetAsDefaultStyle => 'Varsayılan stil olarak ayarla';

  @override
  String get menuRename => 'Yeniden adlandır…';

  @override
  String get menuSelectOption => 'Seçeneği seç';

  @override
  String get menuSendToBack => 'Arkaya gönder';

  @override
  String get menuSetImage => 'Görsel ayarla…';

  @override
  String get menuTextStyle => 'Metin stili…';

  @override
  String get none => 'Yok';

  @override
  String get ok => 'Tamam';

  @override
  String get overlayColor => 'Renk';

  @override
  String get overlayEditText => 'Metni düzenle';

  @override
  String get overlayFont => 'Yazı tipi';

  @override
  String get overlayLarger => 'Daha büyük';

  @override
  String get overlayMore => 'Daha fazla';

  @override
  String get overlayNote => 'Not';

  @override
  String get overlaySmaller => 'Daha küçük';

  @override
  String get overlayStampText => 'Damga metni';

  @override
  String get linkDialogTitle => 'Bağlantı ekle';

  @override
  String get linkKindWeb => 'Web adresi';

  @override
  String get linkKindPage => 'Belgedeki sayfa';

  @override
  String get linkUrlLabel => 'URL';

  @override
  String get linkPageLabel => 'Sayfa numarası';

  @override
  String get toolLink => 'Bağlantı';

  @override
  String get overlayUnderline => 'Altı çizili';

  @override
  String pageRangeErrorBounds(int count) {
    return '1 ile $count arasında sayfalar girin.';
  }

  @override
  String get pageRangeErrorOrder => 'Son sayfa ilk sayfadan önce olamaz.';

  @override
  String get pageRangeFrom => 'Başlangıç';

  @override
  String pageRangePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfa',
      one: '1 sayfa',
    );
    return '$_temp0';
  }

  @override
  String get pageRangeTo => 'Bitiş';

  @override
  String get panelDragToMovePanel => 'Paneli taşımak için sürükleyin';

  @override
  String get paste => 'Yapıştır';

  @override
  String get propAlign => 'Hizala';

  @override
  String get propAlignCenter => 'Ortala';

  @override
  String get propAlignLeft => 'Sola hizala';

  @override
  String get propAlignRight => 'Sağa hizala';

  @override
  String propAnnotationCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ek açıklama',
      one: '$count ek açıklama',
    );
    return '$_temp0';
  }

  @override
  String get propAuthor => 'Yazar';

  @override
  String get propAutoSize => 'Otomatik boyut';

  @override
  String get propBold => 'Kalın';

  @override
  String get propBoldLetter => 'B';

  @override
  String get propBundledFont => 'Paketlenmiş yazı tipi';

  @override
  String get propCallout => 'Belirtme çizgisi';

  @override
  String get propCharSpacing => 'Karakter aralığı';

  @override
  String get propColor => 'Renk';

  @override
  String get propColour => 'Renk';

  @override
  String get propContents => 'İçerik';

  @override
  String get propCornerRadius => 'Köşe yarıçapı';

  @override
  String get propEditsApplyToAll =>
      'Düzenlemeler tüm uyumlu ek açıklamalara uygulanır';

  @override
  String get propFieldName => 'Alan adı';

  @override
  String get propFieldTypeCheckBox => 'Onay kutusu';

  @override
  String get propFieldTypeComboBox => 'Açılır kutu';

  @override
  String get propFieldTypeImageButton => 'Görsel düğmesi';

  @override
  String get propFieldTypeListBox => 'Liste kutusu';

  @override
  String get propFieldTypeRadioGroup => 'Radyo grubu';

  @override
  String get propFieldTypeSignature => 'İmza';

  @override
  String get propFieldTypeText => 'Metin alanı';

  @override
  String propFieldTypeTooltip(String type) {
    return 'Alan türü: $type';
  }

  @override
  String get propFieldTypeUnknown => 'Bilinmeyen alan';

  @override
  String get propFill => 'Dolgu';

  @override
  String get propFont => 'Yazı tipi';

  @override
  String get propFontSubsetTooltip =>
      'Bu yazı tipi alt kümedir - yalnızca belgede zaten kullanılan karakterler yazılabilir.';

  @override
  String get propFontWidth => 'Yazı tipi genişliği';

  @override
  String get propGeometryHeight => 'Y';

  @override
  String get propGeometryWidth => 'G';

  @override
  String get propGeometryX => 'X';

  @override
  String get propGeometryY => 'Y';

  @override
  String get propItalic => 'İtalik';

  @override
  String get propItalicLetter => 'I';

  @override
  String get propLimitedCharacters => 'Sınırlı karakterler';

  @override
  String get propLineEnd => 'Çizgi sonu';

  @override
  String get propLineEndingButt => 'Düz uç';

  @override
  String get propLineEndingCircle => 'Daire';

  @override
  String get propLineEndingClosedArrow => 'Kapalı ok';

  @override
  String get propLineEndingClosedArrowRev => 'Kapalı ok (ters)';

  @override
  String get propLineEndingDiamond => 'Elmas';

  @override
  String get propLineEndingOpenArrow => 'Açık ok';

  @override
  String get propLineEndingOpenArrowRev => 'Açık ok (ters)';

  @override
  String get propLineEndingSlash => 'Eğik çizgi';

  @override
  String get propLineEndingSquare => 'Kare';

  @override
  String get propLineSpacing => 'Satır aralığı';

  @override
  String get propLineStart => 'Çizgi başı';

  @override
  String get propLineType => 'Çizgi türü';

  @override
  String get propRegion => 'İşaretli alan';

  @override
  String get propRegionPolygon => 'Çokgen';

  @override
  String get propRegionCloud => 'Bulut';

  @override
  String get propLoadFont => 'Yazı tipi yükle…';

  @override
  String get propLoadFontSubtitle => 'TTF veya OTF dosyası';

  @override
  String get propMoreColors => 'Daha fazla renk…';

  @override
  String get propMultiline => 'Çok satırlı';

  @override
  String get propNoFill => 'Dolgu yok';

  @override
  String get propNoFontsFound => 'Yazı tipi bulunamadı';

  @override
  String get propNoOutline => 'Ana hat yok';

  @override
  String get propOpacity => 'Opaklık';

  @override
  String get propOutline => 'Ana hat';

  @override
  String get propPageLabel => 'Sayfa';

  @override
  String propPageNumber(int number) {
    return 'Sayfa $number';
  }

  @override
  String get propPropertiesTitle => 'Özellikler';

  @override
  String get propRecentlyUsed => 'Son kullanılanlar';

  @override
  String get propScale => 'Ölçek';

  @override
  String get propSearchFonts => 'Yazı tiplerini ara';

  @override
  String get propSectionAllFonts => 'Tüm yazı tipleri';

  @override
  String get propSectionAppearance => 'Görünüm';

  @override
  String get propSectionContent => 'İçerik';

  @override
  String get propSectionComments => 'Yorumlar';

  @override
  String get propSectionFormField => 'Form alanı';

  @override
  String get propSectionInThisDocument => 'Bu belgede';

  @override
  String get propSectionPositionSize => 'Konum ve boyut (pt)';

  @override
  String get propSectionSelection => 'Seçim';

  @override
  String get propSectionText => 'Metin';

  @override
  String get propSelectAnnotationPrompt =>
      'Özelliklerini görmek için bir ek açıklama seçin';

  @override
  String get propSize => 'Boyut';

  @override
  String get propStandardPdfFont => 'Standart PDF yazı tipi';

  @override
  String get propStroke => 'Çizgi';

  @override
  String get propStyle => 'Stil';

  @override
  String get propSystemFont => 'Sistem yazı tipi';

  @override
  String get propType => 'Tür';

  @override
  String get propUnderline => 'Altı çizili';

  @override
  String get propVaries => 'Değişken';

  @override
  String get redo => 'Yinele';

  @override
  String get reflowNoContent => 'Çıkarılabilir içerik yok';

  @override
  String reflowPageLabel(int number) {
    return 'Sayfa $number';
  }

  @override
  String get reflowSaveOrShare => 'Kaydet veya paylaş';

  @override
  String get reflowViewFigure => 'Şekli görüntüle';

  @override
  String get remove => 'Kaldır';

  @override
  String get rename => 'Yeniden adlandır';

  @override
  String get reset => 'Sıfırla';

  @override
  String get save => 'Kaydet';

  @override
  String get sbarActionJavaScript => 'JavaScript';

  @override
  String sbarActionPage(int page) {
    return 'Sayfa $page';
  }

  @override
  String get sbarCallout => 'Belirtme çizgisi';

  @override
  String get sbarFieldButton => 'Düğme alanı';

  @override
  String get sbarFieldChoice => 'Seçim alanı';

  @override
  String get sbarFieldGeneric => 'Form alanı';

  @override
  String get sbarFieldSignature => 'İmza alanı';

  @override
  String get sbarFieldText => 'Metin alanı';

  @override
  String get sbarStateAccepted => 'Kabul edildi';

  @override
  String get sbarStateCancelled => 'İptal edildi';

  @override
  String get sbarStateMarked => 'İşaretlendi';

  @override
  String get sbarStateRejected => 'Reddedildi';

  @override
  String get sbarStateResolved => 'Çözüldü';

  @override
  String get sbarStateUnmarked => 'İşareti kaldırıldı';

  @override
  String get searchAnnotations => 'Ek açıklamalarda ara';

  @override
  String get searchClearSearch => 'Aramayı temizle';

  @override
  String get searchEmptyHint =>
      'Her eşleşmeyi burada listelemek için belgede arama yapın';

  @override
  String get searchMatchCase => 'Büyük/küçük harf eşleştir';

  @override
  String searchMatchCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count eşleşme',
      one: '1 eşleşme',
    );
    return '$_temp0';
  }

  @override
  String get searchNextMatch => 'Sonraki eşleşme';

  @override
  String searchNoMatches(String query) {
    return '“$query” için eşleşme yok';
  }

  @override
  String searchPageHeader(int page) {
    return 'Sayfa $page';
  }

  @override
  String get searchPreviousMatch => 'Önceki eşleşme';

  @override
  String get searchRegex => 'Düzenli ifade';

  @override
  String get searchReplace => 'Değiştir';

  @override
  String get searchReplaceAll => 'Tümünü değiştir';

  @override
  String get searchReplaceHint => 'Şununla değiştir';

  @override
  String get searchReplaceNotTargetable =>
      'Bu eşleşme tek başına değiştirilemez — “Tümünü değiştir” seçeneğini kullanın veya içerik aracıyla düzenleyin';

  @override
  String searchReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count eşleşme değiştirildi',
      one: '1 eşleşme değiştirildi',
      zero: 'Hiçbir şey değiştirilmedi',
    );
    return '$_temp0';
  }

  @override
  String get searchRedact => 'Karartma için işaretle';

  @override
  String get searchRedactMark => 'İşaretle';

  @override
  String get searchRedactMarkAll => 'Tümünü işaretle';

  @override
  String get searchRedactHint =>
      'İşaretler, karartmaları uygulayana kadar gözden geçirilebilir';

  @override
  String searchRedactMarked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count eşleşme karartma için işaretlendi',
      one: '1 eşleşme karartma için işaretlendi',
      zero: 'Zaten işaretli',
    );
    return '$_temp0';
  }

  @override
  String get searchResultsTitle => 'Arama sonuçları';

  @override
  String get searchWholeWord => 'Tam sözcük';

  @override
  String get shellControls => 'Denetimler';

  @override
  String get shellDefaultAuthor => 'Varsayılan yazar…';

  @override
  String get formXfaUnsupportedNotice =>
      'Bu form XFA kullanıyor ve burada doldurulamıyor, bu yüzden alanları görünmüyor. Doldurmak için XFA formlarını destekleyen bir uygulamada açın.';

  @override
  String get shellHighlightFormFields => 'Form alanlarını vurgula';

  @override
  String get shellKeyboardShortcutsMenu => 'Klavye kısayolları…';

  @override
  String get shellKeyboardShortcutsTitle => 'Klavye kısayolları';

  @override
  String get shellShortcutsSearchHint => 'Kısayolları ara';

  @override
  String shellShortcutsNoMatches(String query) {
    return '“$query” ile eşleşen kısayol yok';
  }

  @override
  String get shellShortcutGroupSelect => 'Seç';

  @override
  String get shellShortcutGroupMarkup => 'İşaretleme';

  @override
  String get shellShortcutGroupDraw => 'Çiz';

  @override
  String get shellShortcutGroupShapes => 'Şekiller';

  @override
  String get shellShortcutGroupInsert => 'Ekle';

  @override
  String get shellShortcutGroupMeasure => 'Ölç';

  @override
  String get shellShortcutGroupEdit => 'Düzenle';

  @override
  String get shellNotSet => 'Ayarlanmadı';

  @override
  String get shellPageColor => 'Sayfa rengi…';

  @override
  String get shellPageGrid => 'Sayfa ızgarası';

  @override
  String get shellViewPages => 'Sayfalar';

  @override
  String get shellPanelAnnotations => 'Ek açıklamalar';

  @override
  String get shellPanelBookmarks => 'Yer imleri';

  @override
  String get shellPanelPages => 'Sayfalar';

  @override
  String get shellPanelProperties => 'Özellikler';

  @override
  String get shellPanelSearchResults => 'Arama sonuçları';

  @override
  String get shellPanels => 'Paneller';

  @override
  String get shellPressAKey => 'Bir tuşa basın';

  @override
  String get shellPressLetterKeyHint =>
      'Bir harf tuşuna basın veya temizlemek için Delete tuşuna basın.';

  @override
  String get shellReflow => 'Yeniden akıt';

  @override
  String get shellReflowText => 'Metni yeniden akıt';

  @override
  String get shellResetZoom => 'Yakınlaştırmayı sıfırla';

  @override
  String get shellSectionShell => 'Kabuk';

  @override
  String get shellSectionView => 'Görünüm';

  @override
  String get shellSettings => 'Ayarlar';

  @override
  String get shellShowAnnotations => 'Ek açıklamaları göster';

  @override
  String get shellShowScrollbarChapters =>
      'Kaydırma çubuğunda bölümleri göster';

  @override
  String get shellTwoPageView => 'İki sayfa görünümü';

  @override
  String get shellTwoPageCover => 'Kapak sayfasını ayrı göster';

  @override
  String get shellTabHere => 'Buraya sekmele';

  @override
  String get shellUnbound => 'Atanmamış';

  @override
  String get shellZoom => 'Yakınlaştırma';

  @override
  String sidebarByAuthor(String author) {
    return '$author tarafından';
  }

  @override
  String get sidebarCancelSelection => 'Seçimi iptal et';

  @override
  String get sidebarClearSearch => 'Aramayı temizle';

  @override
  String get sidebarFilter => 'Ek açıklamaları filtrele';

  @override
  String get sidebarFilterType => 'Tür';

  @override
  String get sidebarFilterAuthor => 'Yazar';

  @override
  String get sidebarFilterClear => 'Filtreleri temizle';

  @override
  String get sidebarDeleteSelected => 'Seçilenleri sil';

  @override
  String get sidebarDeleteSignature => 'İmzayı sil';

  @override
  String get sidebarLockAnnotation => 'Kilitle';

  @override
  String get sidebarUnlockAnnotation => 'Kilidi aç';

  @override
  String get sidebarMore => 'Daha fazla';

  @override
  String get sidebarNoAnnotations => 'Ek açıklama yok';

  @override
  String get sidebarNoMatchingAnnotations => 'Eşleşen ek açıklama yok';

  @override
  String sidebarPageHeader(int number) {
    return 'Sayfa $number';
  }

  @override
  String get sidebarRemoveSignatureBody =>
      'Bu, dijital imzayı belgeden kaldırır. Bunu geri alabilirsiniz.';

  @override
  String sidebarRemoveSignatureBodyNamed(String name) {
    return 'Bu, \"$name\" tarafından atılan dijital imzayı belgeden kaldırır. Bunu geri alabilirsiniz.';
  }

  @override
  String get sidebarRemoveSignatureTitle => 'İmza kaldırılsın mı?';

  @override
  String get sidebarReopen => 'Yeniden aç';

  @override
  String get sidebarReply => 'Yanıtla';

  @override
  String get sidebarResolve => 'Çöz';

  @override
  String get sidebarSearchHint => 'Ek açıklamaları ara';

  @override
  String sidebarSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seçili',
      one: '$count seçili',
    );
    return '$_temp0';
  }

  @override
  String get sidebarSignatureChecking => 'Checking…';

  @override
  String get sidebarSignatureTrusted => 'Valid — trusted';

  @override
  String get sidebarSignatureUnverified => 'Valid — unverified';

  @override
  String get sidebarSignatureInvalid => 'Invalid';

  @override
  String sidebarSignatureSignedBy(String name) {
    return 'Signed by $name';
  }

  @override
  String sidebarSignatureSignedAt(String time) {
    return 'Signed $time';
  }

  @override
  String sidebarSignatureTrustedVia(String authority) {
    return 'Trusted via $authority';
  }

  @override
  String sidebarSignatureTrustedViaList(String authority, String list) {
    return 'Trusted via $authority ($list)';
  }

  @override
  String get sidebarSignatureUntrustedDetail =>
      'Signer is not from a trusted authority';

  @override
  String get sidebarSignatureNoAnchors =>
      'No trusted authorities are configured';

  @override
  String get sidebarSignatureModified => 'Document was changed after signing';

  @override
  String get sidebarSignatureRevoked => 'The signer\'s certificate was revoked';

  @override
  String sidebarSignatureTimestamped(String time) {
    return 'Timestamped $time';
  }

  @override
  String sidebarSignatureLevel(String level) {
    return 'PAdES $level';
  }

  @override
  String get sidebarSignatureRevokedStatus => 'Revoked';

  @override
  String get sidebarSignatureSelfSigned =>
      'Self-signed: no authority has confirmed who the signer is';

  @override
  String sidebarSignatureUnknownIssuer(String authority) {
    return 'Issued by $authority, which is not a trusted authority';
  }

  @override
  String sidebarSignatureRevokedOn(String time) {
    return 'The signer\'s certificate was revoked $time';
  }

  @override
  String sidebarSignatureRevokedAfterSigning(String time) {
    return 'Certificate revoked $time, after the signature was timestamped';
  }

  @override
  String get sidebarSignatureRevocationGoodLive =>
      'Certificate not revoked (checked online)';

  @override
  String get sidebarSignatureRevocationGoodEmbedded =>
      'Certificate not revoked (per data saved in the document)';

  @override
  String get sidebarSignatureRevocationUnknown =>
      'Revocation status could not be checked';

  @override
  String get sidebarWriteReplyHint => 'Bir yanıt yazın…';

  @override
  String get markupsTitle => 'İşaretleme listesi';

  @override
  String get markupsSearchHint => 'İşaretlemelerde ara';

  @override
  String get markupsEmpty => 'Henüz işaretleme yok';

  @override
  String get markupsNoMatches => 'Eşleşen işaretleme yok';

  @override
  String markupsCount(int shown, int total) {
    return '$shown / $total';
  }

  @override
  String get markupsReading => 'İşaretlemeler okunuyor…';

  @override
  String get markupsSubject => 'Konu';

  @override
  String get markupsPageLabel => 'Sayfa etiketi';

  @override
  String get markupsComment => 'Yorum';

  @override
  String get markupsStatus => 'Durum';

  @override
  String get markupsMeasurement => 'Ölçüm';

  @override
  String get markupsReplies => 'Yanıtlar';

  @override
  String get markupsLocked => 'Kilitli';

  @override
  String get markupsCreated => 'Oluşturulma';

  @override
  String get markupsModified => 'Değiştirilme';

  @override
  String get markupsValue => 'Değer';

  @override
  String get markupsUnit => 'Birim';

  @override
  String get markupsCurrentPage => 'Geçerli sayfa';

  @override
  String get markupsSort => 'Sırala';

  @override
  String get markupsSortAscending => 'Artan';

  @override
  String get markupsSortDescending => 'Azalan';

  @override
  String get markupsSetStatus => 'Durumu ayarla';

  @override
  String get markupsExport => 'CSV olarak dışa aktar';

  @override
  String markupsExportShown(int count) {
    return 'Gösterilen işaretlemeler ($count)';
  }

  @override
  String markupsExportAll(int count) {
    return 'Tüm işaretlemeler ($count)';
  }

  @override
  String get sigTitle => 'İmza';

  @override
  String get sigUseTrackpad => 'İzleme dörtgenini kullan';

  @override
  String get sigTrackpadHint =>
      'İzleme dörtgeninde tek parmakla çizin. Bitirdiğinizde herhangi bir tuşa basın.';

  @override
  String get signIdCreate => 'Oluştur';

  @override
  String get signIdEmail => 'E-posta (isteğe bağlı)';

  @override
  String get signIdName => 'Ad';

  @override
  String get signIdNameHint => 'İmzada görünmesi gereken adınız';

  @override
  String get signIdNameRequired => 'Bir ad girin';

  @override
  String get signIdOrganization => 'Kuruluş (isteğe bağlı)';

  @override
  String get signIdSelfSignedInfo =>
      'Bu, kendinden imzalı bir kimlik oluşturur. İmzalar, Adobe Acrobat ve diğer okuyucularda \"imzalandı, geçerlilik bilinmiyor\" olarak görünür - kendi kendine imzalanmış kimliklerinin aynısı gibi. Yeşil onay işareti, ücretli, herkesçe güvenilen bir CA gerektirir.';

  @override
  String get signIdTitle => 'İmzalama kimliği oluştur';

  @override
  String get stampBox => 'Kutu';

  @override
  String get stampCircle => 'Daire';

  @override
  String get stampCustomCaption => 'Özel damga';

  @override
  String get stampDateFormat => 'Tarih biçimi';

  @override
  String get stampDeleteComponent => 'Seçili bileşeni sil';

  @override
  String get stampDeleteStamp => 'Damgayı sil';

  @override
  String get stampEditStamp => 'Damgayı düzenle';

  @override
  String get stampExport => 'Dışa aktar…';

  @override
  String get stampFieldDate => 'Tarih';

  @override
  String get stampFieldDateTime => 'Tarih ve saat';

  @override
  String get stampFieldTime => 'Saat';

  @override
  String get stampFieldUsername => 'Kullanıcı adı';

  @override
  String get stampFont => 'Yazı tipi';

  @override
  String get stampFontBold => 'Kalın';

  @override
  String get stampFontItalic => 'İtalik';

  @override
  String get stampHeight => 'Yükseklik';

  @override
  String get stampImage => 'Görsel';

  @override
  String get stampImport => 'İçe aktar…';

  @override
  String get stampInsertField => 'Alan ekle';

  @override
  String get stampMoreColors => 'Daha fazla renk…';

  @override
  String get stampNewStamp => 'Yeni damga…';

  @override
  String get stampNewStampTitle => 'Yeni damga';

  @override
  String get stampSavedToCollection => 'Damgalara kaydedildi';

  @override
  String get stampSelectTextToEdit => 'Düzenlemek için metin seçin';

  @override
  String get stampSelectedText => 'Seçili metin';

  @override
  String get stampSignature => 'İmza';

  @override
  String get stampStamps => 'Damgalar';

  @override
  String get stampText => 'Metin';

  @override
  String get stampTime12Hour => '12 saat';

  @override
  String get stampTime24Hour => '24 saat';

  @override
  String get stampTimeFormat => 'Saat biçimi';

  @override
  String get stampWidth => 'Genişlik';

  @override
  String get takeoffArea => 'Alan';

  @override
  String get takeoffCount => 'Sayım';

  @override
  String get takeoffEmpty => 'Henüz ölçüm yok.';

  @override
  String takeoffGroupCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count grup',
      one: '$count grup',
    );
    return '$_temp0';
  }

  @override
  String takeoffItemCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count öğe',
      one: '$count öğe',
    );
    return '$_temp0';
  }

  @override
  String get takeoffLength => 'Uzunluk';

  @override
  String get takeoffTitle => 'Metraj';

  @override
  String get tbAddInkAnnotation => 'Kalem ek açıklaması ekle';

  @override
  String get tbAlign => 'Hizala';

  @override
  String get tbAlignBottom => 'Alta hizala';

  @override
  String get tbAlignHorizontalCenters => 'Yatay merkezleri hizala';

  @override
  String get tbAlignLeft => 'Sola hizala';

  @override
  String get tbAlignRight => 'Sağa hizala';

  @override
  String get tbAlignTop => 'Üste hizala';

  @override
  String get tbAlignVerticalCenters => 'Dikey merkezleri hizala';

  @override
  String get tbAnnotationsFlattened => 'Ek açıklamalar sayfalara düzleştirildi';

  @override
  String get tbApplyRedactionsMessage =>
      'İşaretlenen içerik belgeden kalıcı olarak kaldırılacak. Bu geri alınamaz.';

  @override
  String get tbApplyRedactionsTitle => 'Karartmalar uygulansın mı?';

  @override
  String get tbApplyRedactionsTooltip => 'Karartmaları uygula (geri alınamaz)';

  @override
  String get tbFindToRedact => 'Karartılacak metni bul';

  @override
  String get tbAutosizeTextBox => 'Metin kutusunu otomatik boyutlandır (Alt+Z)';

  @override
  String get tbAutosizeTextFont => 'Yazı tipini metin kutusuna sığdır';

  @override
  String get tbCalibrateScaleHint =>
      'Ölçeği kalibre etmek için bilinen uzunlukta bir çizgi çizin.';

  @override
  String get tbCharSpacing => 'Karakter aralığı';

  @override
  String get tbCheckBoxOption => 'Onay kutusu';

  @override
  String get tbCheckMarksOnDocument => 'Belge üzerindeki onay işaretleri';

  @override
  String get tbCropImage => 'Görseli kırp';

  @override
  String get tbCroppingImage => 'Görsel kırpılıyor';

  @override
  String get tbCropApply => 'Kırpmayı uygula';

  @override
  String get tbCropCancel => 'Kırpmayı iptal et';

  @override
  String get tbCropReset => 'Kırpmayı sıfırla';

  @override
  String get tbColorLabel => 'Renk';

  @override
  String get tbColorProcessingTooltip =>
      'Renk işleme - sayfa içeriği renklerini bul ve değiştir';

  @override
  String tbColorsReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count renk değiştirildi',
      one: '1 renk değiştirildi',
      zero: 'Eşleşen renk bulunamadı',
    );
    return '$_temp0';
  }

  @override
  String get tbConvertToCheckBox => 'Onay kutusuna dönüştür';

  @override
  String get tbConvertToImageButton => 'Görsel düğmesine dönüştür';

  @override
  String get tbConvertToTextField => 'Metin alanına dönüştür';

  @override
  String get tbCornerRadius => 'Köşe yarıçapı';

  @override
  String tbDeleteAnnotations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ek açıklamayı sil',
      one: 'Ek açıklamayı sil',
    );
    return '$_temp0';
  }

  @override
  String get tbDeleteElement => 'Öğeyi sil';

  @override
  String get tbDeleteField => 'Alanı sil';

  @override
  String get tbDiscardDrawing => 'Çizimi at';

  @override
  String get tbDistributeHorizontally => 'Yatay olarak dağıt';

  @override
  String get tbDistributeVertically => 'Dikey olarak dağıt';

  @override
  String get tbDrawNewSignature => 'Yeni bir imza çiz…';

  @override
  String get tbEditAnnotationText => 'Ek açıklama metnini düzenle';

  @override
  String get tbEditTextStyle => 'Metni ve stili düzenle';

  @override
  String get tbElement => 'Öğe';

  @override
  String get tbEraserSize => 'Silgi boyutu';

  @override
  String get tbFieldActions => 'Alan eylemleri';

  @override
  String get tbFieldName => 'Alan adı';

  @override
  String tbFieldNamed(String name) {
    return 'Alan: $name';
  }

  @override
  String get tbFieldValue => 'Alan değeri';

  @override
  String get tbFill => 'Dolgu';

  @override
  String get tbFingerDraws => 'Parmak çizer - kaydırması için dokunun';

  @override
  String get tbFingerScrolls =>
      'Parmak kaydırır (kalem çizer) - çizmesi için dokunun';

  @override
  String get tbFlattenAnnotationsTooltip =>
      'Ek açıklamaları sayfalara düzleştir';

  @override
  String get tbFlattenForm => 'Formu düzleştir';

  @override
  String get tbFlattenFormBakeValues =>
      'Formu düzleştir - değerleri sayfalara işle';

  @override
  String get tbFlattenLabel => 'Düzleştir';

  @override
  String get tbFont => 'Yazı tipi';

  @override
  String get tbFontSize => 'Yazı tipi boyutu';

  @override
  String get tbFontWidth => 'Yazı tipi genişliği';

  @override
  String get tbFormFieldsFlattened => 'Form alanları sayfalara düzleştirildi';

  @override
  String get tbGroupDraw => 'Çiz';

  @override
  String get tbGroupEdit => 'Düzenle';

  @override
  String get tbGroupInsert => 'Ekle';

  @override
  String get tbGroupMarkup => 'İşaretleme';

  @override
  String get tbGroupMeasure => 'Ölç';

  @override
  String get tbGroupSelect => 'Seç';

  @override
  String get tbGroupShapes => 'Şekiller';

  @override
  String get tbImageButtonOption => 'Görsel düğmesi';

  @override
  String get tbLineEnd => 'Çizgi sonu';

  @override
  String get tbLineSpacing => 'Satır aralığı';

  @override
  String get tbLineStart => 'Çizgi başı';

  @override
  String get tbLineType => 'Çizgi türü';

  @override
  String get tbManageStamps => 'Damgaları yönet…';

  @override
  String get tbMarkupHighlight => 'Vurgu';

  @override
  String get tbMarkupHighlightTip => 'Seçimi vurgula';

  @override
  String get tbMarkupSquiggly => 'Dalgalı alt çizgi';

  @override
  String get tbMarkupSquigglyTip => 'Seçime dalgalı alt çizgi ekle';

  @override
  String get tbMarkupStrikeOut => 'Üstünü çiz';

  @override
  String get tbMarkupStrikeOutTip => 'Seçimin üstünü çiz';

  @override
  String get tbMarkupUnderline => 'Altı çizili';

  @override
  String get tbMarkupUnderlineTip => 'Seçimin altını çiz';

  @override
  String get tbMoreColors => 'Daha fazla renk…';

  @override
  String get tbNameArrow => 'Ok';

  @override
  String get tbNameCallout => 'Belirtme çizgisi';

  @override
  String get tbNameCloudCallout => 'Bulut belirtme çizgisi';

  @override
  String get tbNameCloudPolygon => 'Bulut çokgeni';

  @override
  String get tbNameCount => 'Sayım';

  @override
  String get tbNameDigitalSignature => 'Dijital imza';

  @override
  String get tbNameDraw => 'Çiz';

  @override
  String get tbNameEllipse => 'Elips';

  @override
  String get tbNameEraser => 'Kalem çizgilerini sil';

  @override
  String get tbNameHand => 'El';

  @override
  String get tbNameHighlight => 'Vurgu';

  @override
  String get tbNameImage => 'Görsel';

  @override
  String get tbNameLine => 'Çizgi';

  @override
  String get tbNameMeasureAngle => 'Açı ölç';

  @override
  String get tbNameMeasureArc => 'Yay uzunluğunu ölç';

  @override
  String get tbNameMeasureCustom => 'Özel ölçü (değeri yazın)';

  @override
  String get tbNameMeasureArea => 'Alan ölç';

  @override
  String get tbNameMeasureDistance => 'Mesafe ölç';

  @override
  String get tbNameMeasurePerimeter => 'Çevre ölç';

  @override
  String get tbNameMeasureSlope => 'Eğim ölç (yükseklik/yatay)';

  @override
  String get tbNameMeasureVolume => 'Hacim ölç (alan × derinlik)';

  @override
  String get tbNameNote => 'Not';

  @override
  String get tbNamePolygon => 'Çokgen';

  @override
  String get tbNamePolyline => 'Çoklu çizgi';

  @override
  String get tbNameRectangle => 'Dikdörtgen';

  @override
  String get tbNameSelect => 'Seç';

  @override
  String get tbNameSignature => 'İmza';

  @override
  String get tbNameStamp => 'Damga';

  @override
  String get tbNameTextBox => 'Metin kutusu';

  @override
  String get tbNewFieldType =>
      'Yeni alan türü - eklemek için bir sayfada sürükleyin';

  @override
  String get tbNoAnnotationsToFlatten => 'Düzleştirilecek ek açıklama yok';

  @override
  String get tbNoCustomStamps => 'Özel damga yok';

  @override
  String get tbNoFormFieldsToFlatten => 'Düzleştirilecek form alanı yok';

  @override
  String get tbNoRedactionsToApply => 'Uygulanacak karartma yok';

  @override
  String get tbNoteTitle => 'Not';

  @override
  String get tbOpacity => 'Opaklık';

  @override
  String get tbOutline => 'Ana hat';

  @override
  String get tbPatternScale => 'Desen ölçeği';

  @override
  String get tbPickColorFromPage => 'Sayfadan bir renk seç';

  @override
  String get tbRedactAsImages => 'Karartılan sayfaları görüntülerle değiştir';

  @override
  String get tbRedactAsImagesDetail =>
      'En güvenlisi: Karartılan her sayfanın yalnızca bir görüntüsü kalır. Bu sayfalardaki metin artık seçilemez veya aranamaz ve dosya büyür.';

  @override
  String get tbRedactionsApplied => 'Karartmalar uygulandı';

  @override
  String get tbRedoShortcut => 'Yinele (⇧⌘Z)';

  @override
  String get tbReflowFailed =>
      'Yeniden akıtılamadı - bu, bu aracın yeniden sarabileceği tek sütunlu bir paragraf değil. Bunun yerine Metni değiştir\'i deneyin.';

  @override
  String get tbConvertToFreeText => 'Metin kutusuna dönüştür';

  @override
  String get tbReflowParagraph => 'Paragrafı yeniden akıt';

  @override
  String get tbRenameField => 'Alanı yeniden adlandır';

  @override
  String get tbRenameFieldEllipsis => 'Alanı yeniden adlandır…';

  @override
  String get tbReplaceImage => 'Görseli değiştir';

  @override
  String get tbReplaceImageFailed => 'Görsel değiştirilemedi';

  @override
  String get tbReplaceText => 'Metni değiştir';

  @override
  String get tbSaveImage => 'Görseli kaydet';

  @override
  String get tbSaveShortcut => 'Kaydet… (⌘S / Ctrl+S)';

  @override
  String get tbScale => 'Ölçek';

  @override
  String get tbSelectTextForMarkup => 'İşaretleme kullanmak için metin seçin';

  @override
  String tbSelectionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seçili',
      one: 'Seçim',
    );
    return '$_temp0';
  }

  @override
  String get tbSetEllipsis => 'Ayarla…';

  @override
  String get tbStamp => 'Damga';

  @override
  String get tbStampText => 'Damga metni';

  @override
  String get tbStrokeOpacityFont => 'Çizgi, opaklık, yazı tipi';

  @override
  String get tbStrokeWidthLabel => 'Çizgi kalınlığı';

  @override
  String tbStrokeWidthPreset(String width) {
    return 'Çizgi $width';
  }

  @override
  String get tbStyle => 'Stil';

  @override
  String get tbTakeoffTotals => 'Metraj toplamları';

  @override
  String get tbTextBorder => 'Metin kenarlığı';

  @override
  String get tbTextColour => 'Metin rengi';

  @override
  String get tbTextFieldOption => 'Metin alanı';

  @override
  String get tbTextFill => 'Metin dolgusu';

  @override
  String get tbTextStyleEllipsis => 'Metin stili…';

  @override
  String get tbTextTitle => 'Metin';

  @override
  String get tbTipCallout =>
      'Belirtme çizgisi - noktadan kutunun geleceği yere sürükleyin';

  @override
  String get tbTipCloudCallout =>
      'Bulut belirtme çizgisi - alanın etrafına bir bulut sürükleyin, ardından notu yazın';

  @override
  String get tbTipContent => 'Sayfa içeriğini düzenle';

  @override
  String get tbTipCount =>
      'Sayım - onay işaretleri bırakmak ve saymak için dokunun';

  @override
  String get tbTipDigitalSignature =>
      'Dijital imza - yerleştirmek ve imzalamak için bir kutu sürükleyin';

  @override
  String get tbTipForm =>
      'Form alanları - seçmek için dokunun, doldurmak için çift dokunun, eklemek için sürükleyin';

  @override
  String get tbTipHighlightDraw => 'Vurgu - serbest elle çizin';

  @override
  String get tbTipImage =>
      'Görsel - yerleştirmek için dokunun veya bir kutu çizin';

  @override
  String get tbTipMeasureAngle => 'Açı ölç - üç noktaya tıklayın';

  @override
  String get tbTipMeasureArc => 'Yay uzunluğunu ölç - üç noktaya tıklayın';

  @override
  String get tbTipRedact => 'Karart - bir bölge sürükleyin, sonra uygulayın';

  @override
  String get tbTipSignature => 'İmza - yerleştirmek için bir sayfaya dokunun';

  @override
  String get tbTipSnapshot =>
      'Anlık görüntü - yakalamak için bir bölge sürükleyin (vektör olarak geri yapıştırın)';

  @override
  String get tbToolContent => 'İçerik';

  @override
  String get tbToolForm => 'Form';

  @override
  String get tbToolRedact => 'Karart';

  @override
  String get tbToolSnapshot => 'Anlık görüntü';

  @override
  String get tbTools => 'Araçlar';

  @override
  String get tbTotals => 'Toplamlar';

  @override
  String get tbTypeTextEachTime => 'Her seferinde metin yaz';

  @override
  String get tbUnderline => 'Altı çizili';

  @override
  String get tbUndoShortcut => 'Geri al (⌘Z)';

  @override
  String get textStyleFont => 'Yazı tipi';

  @override
  String get textStyleFontSize => 'Yazı tipi boyutu';

  @override
  String get textStyleKeep => 'koru';

  @override
  String get textStyleStyle => 'Stil';

  @override
  String get textStyleText => 'Metin';

  @override
  String get textStyleTextFill => 'Metin dolgusu';

  @override
  String get textStyleTitle => 'Metni ve stili düzenle';

  @override
  String get thumbAddPage => 'Sayfa ekle';

  @override
  String get thumbClearSelection => 'Seçimi temizle';

  @override
  String thumbCopyPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfayı kopyala',
      one: 'Sayfayı kopyala',
    );
    return '$_temp0';
  }

  @override
  String get thumbCopySelectedPages => 'Seçili sayfaları kopyala';

  @override
  String thumbCutPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfayı kes',
      one: 'Sayfayı kes',
    );
    return '$_temp0';
  }

  @override
  String get thumbCutSelectedPages => 'Seçili sayfaları kes';

  @override
  String thumbDeletePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfayı sil',
      one: 'Sayfayı sil',
    );
    return '$_temp0';
  }

  @override
  String get thumbDeleteSelectedPages => 'Seçili sayfaları sil';

  @override
  String thumbDuplicatePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfayı çoğalt',
      one: 'Sayfayı çoğalt',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportPagesEllipsis => 'Sayfaları dışa aktar…';

  @override
  String thumbExportPagesMenu(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfayı dışa aktar…',
      one: 'Sayfayı dışa aktar…',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportSelectedPages => 'Seçili sayfaları dışa aktar';

  @override
  String get thumbInsertBlankAfter => 'Sonrasına boş sayfa ekle';

  @override
  String get thumbInsertBlankBefore => 'Öncesine boş sayfa ekle';

  @override
  String get thumbInsertFileFailed => 'Bu dosya eklenemedi.';

  @override
  String get thumbInsertPdf => 'PDF ekle…';

  @override
  String get thumbPageActions => 'Sayfa eylemleri';

  @override
  String thumbPageNumber(int number) {
    return 'Sayfa $number';
  }

  @override
  String get thumbPages => 'Sayfalar';

  @override
  String thumbPastePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfayı yapıştır',
      one: 'Sayfayı yapıştır',
    );
    return '$_temp0';
  }

  @override
  String get thumbRotate180 => '180° döndür';

  @override
  String get thumbRotateLeft => 'Sola döndür';

  @override
  String get thumbRotatePageRight => 'Sayfayı sağa döndür';

  @override
  String get thumbRotateRight => 'Sağa döndür';

  @override
  String get thumbRotateSelectedLeft => 'Seçili sayfaları sola döndür';

  @override
  String get thumbRotateSelectedRight => 'Seçili sayfaları sağa döndür';

  @override
  String thumbSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seçili',
      one: '$count seçili',
    );
    return '$_temp0';
  }

  @override
  String get undo => 'Geri al';

  @override
  String get viewerEditFontUnsafe =>
      'Bu PDF yazı tipi veya kodlaması güvenli bir şekilde düzenlenemiyor.';

  @override
  String get viewerEditNeedsSinglePage =>
      'Düzenleme, tek bir sayfada seçim gerektirir.';

  @override
  String get viewerEditNotEditableRun =>
      'Bu seçim, düzenlenebilir tek bir sayfa içeriği metin dizisi değil.';

  @override
  String get viewerEditStyleUnchangeable =>
      'Bu PDF yazı tipi yeniden yazılabilir, ancak stili değiştirilemez.';

  @override
  String get viewerEditTextStyle => 'Metni ve stili düzenle';

  @override
  String get viewerMarkup => 'İşaretleme';

  @override
  String get viewerMarkupHighlight => 'Vurgu';

  @override
  String get viewerMarkupSquiggly => 'Dalgalı';

  @override
  String get viewerMarkupStrikeOut => 'Üstünü çiz';

  @override
  String get viewerMarkupUnderline => 'Altı çizili';

  @override
  String get viewerSelectAll => 'Tümünü seç';

  @override
  String get annotationLibraryTitle => 'Ek açıklama kitaplığı';

  @override
  String get annotationLibraryEmpty => 'Kayıtlı ek açıklama yok.';

  @override
  String get annotationLibraryHelp =>
      'Desteklenen bir ek açıklamayı seçin ve menüsünden “Ek açıklama kitaplığına kaydet” seçeneğini belirleyin. Bağlantılar ve form alanları kaydedilemez.';

  @override
  String get annotationLibrarySave => 'Ek açıklama kitaplığına kaydet';

  @override
  String get annotationLibrarySaveTitle => 'Ek açıklamayı kaydet';

  @override
  String get annotationLibraryRenameTitle =>
      'Kitaplık öğesini yeniden adlandır';

  @override
  String get annotationLibrarySearchHint => 'Kitaplıkta ara';

  @override
  String get annotationLibraryNoMatches => 'Eşleşen ek açıklama yok.';

  @override
  String get annotationLibraryUngrouped => 'Gruplanmamış';

  @override
  String get annotationLibraryChooseGroup => 'Gruba taşı';

  @override
  String get annotationLibraryNewGroup => 'Yeni grup…';

  @override
  String get annotationLibraryGroupTitle => 'Yeni ek açıklama grubu';

  @override
  String get annotationLibraryRenameGroupTitle =>
      'Ek açıklama grubunu yeniden adlandır';

  @override
  String get annotationLibraryRemoveGroup => 'Grubu kaldır';

  @override
  String get annotationLibraryPlacementHint =>
      'Yerleştirmek için sayfaya tıklayın. İptal etmek için Escape tuşuna basın.';

  @override
  String get annotationLibraryCustomStamps => 'Özel damgalar…';

  @override
  String get signatureLibraryManage => 'İmzaları yönet';

  @override
  String get signatureLibraryRenameTitle => 'İmzayı yeniden adlandır';

  @override
  String get signatureLibraryEmpty => 'Kayıtlı imza yok.';

  @override
  String get splitTitle => 'PDF’yi böl…';

  @override
  String get splitHelp =>
      'Sayfa aralıklarını virgülle ayırarak girin. Her aralık ayrı bir PDF oluşturur.';

  @override
  String get splitRanges => 'Sayfa aralıkları';

  @override
  String splitInvalidRanges(int count) {
    return '1–$count arasındaki sayfaları virgülle ayırın. Aralıklar artan sırada olmalıdır.';
  }

  @override
  String get splitConfirm => 'Böl';

  @override
  String get splitFailed => 'Bu PDF bölünemedi.';

  @override
  String get guidesSnapHint =>
      'Ek açıklama kenarlarına ve merkezlerine yasla • Atlamak için Alt tuşunu basılı tutun';

  @override
  String get tbToolContentDelete => 'Sil';

  @override
  String get tbTipContentDelete =>
      'İçeriği sil — bir dikdörtgen sürükleyin veya çokgenin köşelerine tıklayıp bitirmek için çift tıklayın';

  @override
  String get menuConvertToRadioGroup => 'Radyo grubuna dönüştür';

  @override
  String get menuConvertToComboBox => 'Açılan kutuya dönüştür';

  @override
  String get menuConvertToListBox => 'Liste kutusuna dönüştür';

  @override
  String get menuConvertToSignatureField => 'İmza alanına dönüştür';

  @override
  String get menuEditOptions => 'Seçenekleri düzenle…';

  @override
  String get menuAddRadioButton => 'Gruba düğme ekle';

  @override
  String get formOptionsTitle => 'Alan seçenekleri';

  @override
  String get formOptionsExportValue => 'Dışa aktarma değeri';

  @override
  String get formOptionsDisplayText => 'Görüntülenen metin';

  @override
  String get formOptionsAllowCustomText => 'Özel metne izin ver';

  @override
  String get formOptionsMultiSelect => 'Çoklu seçime izin ver';

  @override
  String get searchFieldHint => 'Ara';

  @override
  String progressiveOpenFailed(String error) {
    return 'Belge açılamadı: $error';
  }

  @override
  String get pageRangeExportTitle => 'Sayfaları dışa aktar';

  @override
  String get pageRangeExportConfirm => 'Dışa aktar';

  @override
  String get textStyleKeepFont => 'Koru';

  @override
  String get guidesDialogTitle => 'Kılavuzlar, yaslama ve cetveller';

  @override
  String get guidesSmartAlignment => 'Akıllı hizalama kılavuzları';

  @override
  String get guidesPageRulers => 'Sayfa cetvelleri';

  @override
  String get guidesPageRulersHint =>
      'Sayfa kenarlarında nokta cinsinden ölçüleri göster';

  @override
  String get guidesVerticalCursorLine => 'Dikey imleç çizgisi';

  @override
  String get guidesHorizontalCursorLine => 'Yatay imleç çizgisi';

  @override
  String get guidesSnapToGrid => 'Izgaraya yasla';

  @override
  String get guidesSnapToGridHint =>
      'Yaslamayı atlamak için Alt tuşunu basılı tutun';

  @override
  String get guidesShowGrid => 'Izgara çizgilerini göster';

  @override
  String get guidesShowGridHint => 'Yalnızca görüntü; PDF\'ye eklenmez';

  @override
  String get guidesGridSpacing => 'Izgara aralığı';

  @override
  String guidesGridSpacingValue(String value) {
    return '$value pt';
  }

  @override
  String get shellCursorGuidesAndGrid => 'İmleç kılavuzları ve ızgara';

  @override
  String get commandSaveAs => 'Farklı kaydet…';

  @override
  String get dialogDismiss => 'Kapat';

  @override
  String get insertPagesTitle => 'Sayfa ekle';

  @override
  String get insertPagesFiles => 'Dosyalar';

  @override
  String get insertPagesAddFiles => 'Dosya ekle…';

  @override
  String get insertPagesSortByName => 'Ada göre sırala';

  @override
  String get insertPagesNoFiles =>
      'Eklemek için bir veya daha fazla PDF ekleyin.';

  @override
  String insertPagesOpenFailed(String names) {
    return '$names açılamadı. Dosya hasarlı veya parola korumalı olabilir.';
  }

  @override
  String insertPagesFilePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfa',
      one: '1 sayfa',
    );
    return '$_temp0';
  }

  @override
  String get insertPagesMoveUp => 'Yukarı taşı';

  @override
  String get insertPagesMoveDown => 'Aşağı taşı';

  @override
  String get insertPagesRemoveFile => 'Listeden kaldır';

  @override
  String get insertPagesRange => 'Sayfalar';

  @override
  String get insertPagesRangeHint => 'Tümü (ör. 1-3, 7)';

  @override
  String insertPagesRangeInvalid(int count) {
    return '1–$count arası sayfaları kullanın, ör. 1-3, 7';
  }

  @override
  String get insertPagesSubsetAll => 'Tüm sayfalar';

  @override
  String get insertPagesSubsetOdd => 'Tek sayfalar';

  @override
  String get insertPagesSubsetEven => 'Çift sayfalar';

  @override
  String get insertPagesReverse => 'Ters sıra';

  @override
  String get insertPagesPlacement => 'Konum';

  @override
  String get insertPagesBefore => 'Önce';

  @override
  String get insertPagesAfter => 'Sonra';

  @override
  String get insertPagesFirstPage => 'İlk sayfa';

  @override
  String get insertPagesLastPage => 'Son sayfa';

  @override
  String get insertPagesPage => 'Sayfa';

  @override
  String get insertPagesPageNumber => 'Sayfa numarası';

  @override
  String insertPagesOfCount(int count) {
    return '/ $count';
  }

  @override
  String insertPagesPageInvalid(int count) {
    return '1–$count girin';
  }

  @override
  String get insertPagesInterleave => 'Sayfaları araya ekle';

  @override
  String get insertPagesInterleaveHelp =>
      'Konumdan itibaren eklenen ve mevcut sayfaları dönüşümlü yerleştirir; örneğin ayrı taranmış tek ve çift sayfaları birleştirmek için.';

  @override
  String get insertPagesRunInserted => 'Her seferde eklenen sayfa';

  @override
  String get insertPagesRunExisting => 'Aradaki belge sayfası';

  @override
  String get insertPagesIncludeBookmarks => 'Yer işaretlerini dahil et';

  @override
  String get insertPagesBookmarkFiles => 'Her dosya için bir yer işareti ekle';

  @override
  String insertPagesSummary(int inserted, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      inserted,
      locale: localeName,
      other: '$inserted sayfa eklenecek',
      one: '1 sayfa eklenecek',
    );
    String _temp1 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total sayfa',
      one: '1 sayfa',
    );
    return '$_temp0; belge $_temp1 olacak.';
  }

  @override
  String get insertPagesConfirm => 'Ekle';

  @override
  String get shellBakePageColor => 'Sayfa rengini dosyaya kaydet';

  @override
  String get pageColorNotBakedSigned =>
      'Sayfa rengi dosyaya kaydedilmedi: sayfaları değiştirmek imzalarını geçersiz kılar.';

  @override
  String get table => 'Tablo';

  @override
  String get tableEdit => 'Tabloyu düzenle';

  @override
  String get tableRows => 'Satırlar';

  @override
  String get tableColumns => 'Sütunlar';

  @override
  String get tableStyle => 'Tablo stili';

  @override
  String get tableStyleHint => 'Tablonun tamamına uygulanır.';

  @override
  String get tableBackgroundColor => 'Arka plan rengi';

  @override
  String get tableHeaderColor => 'Başlık rengi';

  @override
  String get tableTextColor => 'Yazı rengi';

  @override
  String get tableGridLines => 'Izgara çizgileri';

  @override
  String get tableGridColor => 'Izgara rengi';

  @override
  String get tableGridWidth => 'Izgara kalınlığı';

  @override
  String get tableHeaderRow => 'Başlık satırı';

  @override
  String get tableColumnWidth => 'Sütun genişliği';

  @override
  String get tableRowHeight => 'Satır yüksekliği';

  @override
  String get tableSelectionHint =>
      'Düzenlemek için hücreye tıklayın; aralık seçmek için Shift ile tıklayın. Kopyala ve Yapıştır, Excel ile hücre değerlerini aktarır.';

  @override
  String get tableClipboardError =>
      'Pano tablosu geçersiz veya 500 satır, 100 sütun ya da 20.000 hücre sınırını aşıyor.';

  @override
  String get duplicate => 'Çoğalt';

  @override
  String thumbResizePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfayı yeniden boyutlandır…',
      one: 'Sayfayı yeniden boyutlandır…',
    );
    return '$_temp0';
  }

  @override
  String thumbFlattenPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfayı düzleştir',
      one: 'Sayfayı düzleştir',
    );
    return '$_temp0';
  }

  @override
  String pageResizeTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sayfayı yeniden boyutlandır',
      one: 'Sayfayı yeniden boyutlandır',
    );
    return '$_temp0';
  }

  @override
  String get pageResizeSize => 'Sayfa boyutu';

  @override
  String get pageResizeCustom => 'Özel';

  @override
  String get pageResizePortrait => 'Dikey';

  @override
  String get pageResizeLandscape => 'Yatay';

  @override
  String get pageResizeWidth => 'Genişlik';

  @override
  String get pageResizeHeight => 'Yükseklik';

  @override
  String get pageResizeScaleToFit => 'İçeriği sığacak şekilde ölçekle';

  @override
  String get pageCropToContent => 'İçeriğe göre kırp…';

  @override
  String get pageCropScanning => 'Sayfalar kontrol ediliyor…';

  @override
  String get pageCropNothing => 'Güvenle kırpılabilecek boş kenar bulunamadı.';

  @override
  String get pageCropExplanation =>
      'Bu işlem ölçeği değiştirmeden veya içeriği silmeden boş kenarları gizler.';

  @override
  String get pageResizeKeepSize => 'İçerik boyutunu koru';

  @override
  String get pageResizeConfirm => 'Yeniden boyutlandır';

  @override
  String get pageResizeInvalid =>
      '0 ile 200 inç arasında bir genişlik ve yükseklik girin.';

  @override
  String get thumbArrangePages => 'Sayfaları yeniden sırala…';

  @override
  String get pageArrangeTitle => 'Sayfaları yeniden sırala';

  @override
  String pageArrangeSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seçili sayfa',
    );
    return '$_temp0';
  }

  @override
  String get pageArrangeAll => 'Tüm sayfalar';

  @override
  String get pageArrangeReverse => 'Sırayı tersine çevir';

  @override
  String get pageArrangeReverseHint => 'Son sayfa önce.';

  @override
  String get pageArrangeInterleave => 'Yarıları iç içe geçir';

  @override
  String get pageArrangeInterleaveHint =>
      'İlk yarıyı ikinci yarıyla birer sayfa dönüşümlü dizer.';

  @override
  String get pageArrangeInterleaveReversed => 'İç içe geçir, ikinci yarı ters';

  @override
  String get pageArrangeInterleaveReversedHint =>
      'Arka yüzleri sondan başa çıkmış çift taraflı bir taramayı birleştirir.';

  @override
  String get pageArrangeSeparate => 'Tek ve çiftleri ayır';

  @override
  String get pageArrangeSeparateHint =>
      'Önce tek konumlar, sonra çiftler. İç içe geçirmeyi geri alır.';

  @override
  String pageArrangePreview(String pages) {
    return 'Yeni sıra: $pages';
  }

  @override
  String get pageArrangeUnchanged => 'Bu sayfalar için değişecek bir şey yok.';

  @override
  String get pageArrangeConfirm => 'Yeniden sırala';

  @override
  String get tbBarGrip =>
      'Yerleştirmek için sürükleyin veya konum için tıklayın';

  @override
  String get tbDockTop => 'Üst';

  @override
  String get tbDockBottom => 'Alt';

  @override
  String get tbDockLeft => 'Sol';

  @override
  String get tbDockRight => 'Sağ';

  @override
  String get tbDockWithMainToolbar => 'Ana araç çubuğuyla';

  @override
  String get tbStyleInToolBars => 'Araç çubuklarının içinde';

  @override
  String get tbSeparateStyleBar => 'Ayrı stil çubuğu';

  @override
  String get tbToolbarLayout => 'Araç çubuğu düzeni';

  @override
  String get tbToolbarLayoutMain => 'Ana araç çubuğu';

  @override
  String get tbToolbarLayoutStyle => 'Stil denetimleri';

  @override
  String get tbToolbarLayoutStyleHint =>
      'Stil çubuğu renk, çizgi, opaklık ve yazı tipini her araç ve seçim için tek bir yerde tutar.';

  @override
  String get tbToolbarLayoutToolBars => 'Araç çubukları';

  @override
  String get tbToolbarLayoutToolBarsHint =>
      'Bir kenara yerleştirilen araç çubuğu orada açık kalır. Ana araç çubuğuyla birlikteyse grubunu seçtiğinizde açılır.';

  @override
  String get tbToolbarLayoutReset => 'Düzeni sıfırla';

  @override
  String get tbToolbarMode => 'Araç çubukları';

  @override
  String get tbToolbarDocked => 'Kenarlara yerleştirilmiş';

  @override
  String get tbToolbarFloating => 'Sayfanın üzerinde yüzen';

  @override
  String get tbFloatingToolbar => 'Sayfanın üzerinde yüzdür';

  @override
  String get tbPropertiesHint =>
      'Özelliklerini görmek için bir araç seçin veya bir işaretleme seçin';

  @override
  String get tbToolbarLayoutPropertiesHint =>
      'Özellikler çubuğu seçimin eylemlerini ve aracın seçeneklerini ile stilini tek yerde gösterir.';

  @override
  String get tbFloatingToolbars => 'Yüzen araç çubukları';

  @override
  String get tbFloatingToolbarsHint =>
      'Araç çubuklarını pencere kenarlarına yerleştirmek yerine sayfanın üzerinde yüzdür';

  @override
  String get tbPackToolbars => 'Araç çubuklarını sıkı yerleştir';

  @override
  String get tbPackToolbarsHint =>
      'Yerleştirilmiş araç çubukları daha az yer kaplasın diye önceki satırlardaki boşlukları doldurur. Araç çubukları sırasız görünebilir.';

  @override
  String get tbMainInHeader => 'Ana araç çubuğu başlıkta';

  @override
  String get tbMainInHeaderHint =>
      'Araç çubukları üste yerleştirildiğinde geri al, yinele, El ve Seç\'i aramanın yanında göster.';

  @override
  String get tbShowToolbarNames => 'Araç çubuğu adlarını göster';

  @override
  String get tbShowToolbarNamesHint =>
      'Yerleştirilmiş her araç çubuğunu (İşaretleme, Çizim…) araçlarının yanında etiketle. Kapalıyken yer kazanılır; adlar ipuçlarında kalır.';

  @override
  String get tbCustomizeToolbars => 'Araç çubuklarını özelleştir';

  @override
  String get tbCustomizeToolbarsHint =>
      'Araç çubuklarını başka bir kenara sürüklemek veya yeniden sıralamak için tutamaçları göster. Bitince Bitti\'ye tıklayın.';

  @override
  String get tbMoveEarlier => 'Öne taşı';

  @override
  String get tbMoveLater => 'Arkaya taşı';
}
