// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_editor_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Hindi (`hi`).
class DartPdfEditorLocalizationsHi extends DartPdfEditorLocalizations {
  DartPdfEditorLocalizationsHi([String locale = 'hi']) : super(locale);

  @override
  String get textVerticalAlign => 'लंबवत संरेखण';

  @override
  String get textAlignTop => 'पाठ ऊपर संरेखित करें';

  @override
  String get textAlignMiddle => 'पाठ बीच में संरेखित करें';

  @override
  String get textAlignBottom => 'पाठ नीचे संरेखित करें';

  @override
  String get add => 'जोड़ें';

  @override
  String get annotCaret => 'कैरेट';

  @override
  String get annotCircle => 'वृत्त';

  @override
  String get annotFileAttachment => 'फ़ाइल अटैचमेंट';

  @override
  String get annotFreeText => 'टेक्स्ट बॉक्स';

  @override
  String get annotHighlight => 'हाइलाइट';

  @override
  String get annotInk => 'इंक';

  @override
  String get annotLine => 'रेखा';

  @override
  String get annotLink => 'लिंक';

  @override
  String get annotPolygon => 'बहुभुज';

  @override
  String get annotPolyline => 'पॉलीलाइन';

  @override
  String get annotRedact => 'रिडैक्शन';

  @override
  String get annotSquare => 'वर्ग';

  @override
  String get annotSquiggly => 'लहरदार';

  @override
  String get annotStamp => 'स्टैम्प';

  @override
  String get annotStrikeOut => 'स्ट्राइक-आउट';

  @override
  String get annotText => 'नोट';

  @override
  String get notePopupKeepOpen => 'खुला रखें';

  @override
  String get annotUnderline => 'रेखांकन';

  @override
  String get annotWidget => 'फ़ॉर्म फ़ील्ड';

  @override
  String get apply => 'लागू करें';

  @override
  String get bookmarkAdd => 'बुकमार्क जोड़ें';

  @override
  String get bookmarkAddChild => 'चाइल्ड बुकमार्क जोड़ें';

  @override
  String get bookmarkCollapse => 'संक्षिप्त करें';

  @override
  String get bookmarkDelete => 'बुकमार्क हटाएँ';

  @override
  String get bookmarkEdit => 'बुकमार्क संपादित करें';

  @override
  String get bookmarkEmpty => 'कोई बुकमार्क नहीं';

  @override
  String get bookmarkExpand => 'विस्तृत करें';

  @override
  String get bookmarkExpandedByDefault => 'डिफ़ॉल्ट रूप से विस्तृत';

  @override
  String get bookmarkNoDestination => 'कोई गंतव्य नहीं';

  @override
  String get bookmarkPageFieldLabel => 'पृष्ठ';

  @override
  String bookmarkPageLabel(int number) {
    return 'पृष्ठ $number';
  }

  @override
  String bookmarkPageRangeHint(int count) {
    return '1-$count';
  }

  @override
  String get bookmarkTitle => 'बुकमार्क';

  @override
  String get bookmarkTitleLabel => 'शीर्षक';

  @override
  String get bookmarkUntitled => 'बिना शीर्षक';

  @override
  String get cancel => 'रद्द करें';

  @override
  String get clear => 'साफ़ करें';

  @override
  String get close => 'बंद करें';

  @override
  String get colorApplyingChanges => 'रंग बदलाव लागू किए जा रहे हैं…';

  @override
  String get colorColorFormat => 'रंग फ़ॉर्मेट';

  @override
  String get colorColorTitle => 'रंग';

  @override
  String colorColorsSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count रंग चयनित',
      one: '$count रंग चयनित',
    );
    return '$_temp0';
  }

  @override
  String get colorDocumentColors => 'दस्तावेज़ के रंग';

  @override
  String get colorFillColors => 'भरण रंग';

  @override
  String get colorFind => 'खोजें';

  @override
  String get colorInDocument => 'दस्तावेज़ में';

  @override
  String get colorNoColorsFound => 'अभी तक कोई रंग नहीं मिला';

  @override
  String get colorNoPageContentColors => 'कोई पृष्ठ-सामग्री रंग नहीं मिला';

  @override
  String get colorPalette => 'पैलेट';

  @override
  String get colorPickColor => 'रंग चुनें';

  @override
  String get colorProcessingTitle => 'रंग प्रसंस्करण';

  @override
  String get colorRecent => 'हाल के';

  @override
  String get colorReplace => 'बदलें';

  @override
  String get colorReplaceWithTransparent => 'पारदर्शी से बदलें';

  @override
  String get colorScanning => 'स्कैन हो रहा है…';

  @override
  String colorScanningProgress(int progress, int total) {
    return 'स्कैन हो रहा है $progress / $total';
  }

  @override
  String colorSelectedPages(int count) {
    return 'चयनित पृष्ठ ($count)';
  }

  @override
  String get colorStrokeColors => 'स्ट्रोक रंग';

  @override
  String get colorTolerance => 'सहनशीलता';

  @override
  String get colorTransparent => 'पारदर्शी';

  @override
  String get colorWholeDocument => 'संपूर्ण दस्तावेज़';

  @override
  String get compareAdded => 'जोड़ा गया';

  @override
  String get compareAfter => 'बाद';

  @override
  String get compareAlignAllPages => 'सभी पृष्ठों पर इस्तेमाल करें';

  @override
  String get compareAlignAutomatic => 'स्वचालित';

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

    return 'आकार $scaleString%, $distanceString मिमी खिसकाया';
  }

  @override
  String get compareAllHidden => 'सभी बदलाव छिपे हैं';

  @override
  String get compareBefore => 'पहले';

  @override
  String compareChangeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count बदलाव',
      one: '1 बदलाव',
    );
    return '$_temp0';
  }

  @override
  String get compareChanged => 'बदला गया';

  @override
  String get compareChangeList => 'बदलावों की सूची';

  @override
  String compareChangePosition(int current, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count बदलाव',
      one: '1 बदलाव',
    );
    return '$current / $_temp0';
  }

  @override
  String get compareComparing => 'तुलना हो रही है…';

  @override
  String get compareEmptyLabel => '(खाली)';

  @override
  String compareFailedPage(int page) {
    return 'पृष्ठ $page की तुलना नहीं हो सकी';
  }

  @override
  String get compareLineUp => 'शीट मिलाएँ';

  @override
  String get compareMoveLeft => 'बाएँ ले जाएँ';

  @override
  String get compareMoveRight => 'दाएँ ले जाएँ';

  @override
  String get compareNextChange => 'अगला बदलाव';

  @override
  String get compareNoChanges => 'कोई बदलाव नहीं';

  @override
  String get compareNoDifferences => 'दोनों दस्तावेज़ों के बीच कोई अंतर नहीं';

  @override
  String get compareOverlay => 'ओवरले';

  @override
  String comparePageAdded(int page) {
    return 'पृष्ठ $page जोड़ा गया';
  }

  @override
  String comparePageHeader(int page) {
    return 'पृष्ठ $page';
  }

  @override
  String comparePageOnlyBefore(int page) {
    return 'पृष्ठ $page केवल “पहले” दस्तावेज़ में है';
  }

  @override
  String comparePageRemoved(int page) {
    return 'पृष्ठ $page हटाया गया';
  }

  @override
  String comparePickNew(int number) {
    return '2 में से बिंदु $number: “बाद” में उसी कोने पर टैप करें';
  }

  @override
  String comparePickOld(int number) {
    return '2 में से बिंदु $number: “पहले” में किसी साफ़ कोने पर टैप करें';
  }

  @override
  String get comparePickPoints => 'दो बिंदु चुनें';

  @override
  String get comparePointsDoNotFit =>
      'इन बिंदुओं से शीटें एक सीध में नहीं आतीं। दोनों शीटों पर वही दो जगहें चुनें, जो एक-दूसरे से दूर हों।';

  @override
  String get comparePreviousChange => 'पिछला बदलाव';

  @override
  String get compareRemoved => 'हटाया गया';

  @override
  String get compareSideBySide => 'साथ-साथ';

  @override
  String get compareSwap => 'पहले और बाद को आपस में बदलें';

  @override
  String get compareUnchanged => 'कोई बदलाव नहीं';

  @override
  String get copy => 'कॉपी करें';

  @override
  String get cut => 'काटें';

  @override
  String get delete => 'हटाएँ';

  @override
  String get done => 'पूर्ण';

  @override
  String get edit => 'संपादित करें';

  @override
  String get editorViewAuthorNameTitle => 'लेखक का नाम';

  @override
  String get lineStyleDashDot => 'डैश-डॉट';

  @override
  String get lineStyleDashed => 'धराशायी';

  @override
  String get lineStyleDotted => 'बिंदुदार';

  @override
  String get lineStyleSolid => 'ठोस';

  @override
  String get measCalibrate => 'कैलिब्रेट करें';

  @override
  String get measCalibrateScale => 'स्केल कैलिब्रेट करें';

  @override
  String get measDepthLabel => 'गहराई: ';

  @override
  String get measKindAngle => 'कोण';

  @override
  String get measKindArc => 'चाप';

  @override
  String get measKindArea => 'क्षेत्रफल';

  @override
  String get measKindCount => 'गिनती';

  @override
  String get measKindLength => 'लंबाई';

  @override
  String get measKindNetArea => 'शुद्ध क्षेत्रफल';

  @override
  String get measKindPerimeter => 'परिमाप';

  @override
  String get measKindSlope => 'ढलान';

  @override
  String get measKindVolume => 'आयतन';

  @override
  String get measLineRepresents => 'आपके द्वारा खींची गई रेखा दर्शाती है:';

  @override
  String get measMeasure => 'मापें';

  @override
  String get measThisPage => 'यह पेज';

  @override
  String get measAllUnscaled => 'बिना पैमाने वाले सभी पेज';

  @override
  String get measSetScale => 'मापन स्केल सेट करें';

  @override
  String get measSetScaleButton => 'स्केल सेट करें';

  @override
  String get measVolumeDepth => 'आयतन गहराई';

  @override
  String get measCustomValueTitle => 'माप का मान';

  @override
  String get menuAddNode => 'नोड जोड़ें';

  @override
  String get menuEditMeasurementValue => 'माप का मान संपादित करें';

  @override
  String get menuAddLeader => 'लीडर लाइन जोड़ें';

  @override
  String menuApplyAnnotationsToPagesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'एनोटेशन को पृष्ठों पर लागू करें',
      one: 'एनोटेशन को पृष्ठों पर लागू करें',
    );
    return '$_temp0';
  }

  @override
  String get menuApplyToPages => 'पृष्ठों पर लागू करें…';

  @override
  String get propLeader => 'निर्देशक रेखा';

  @override
  String get propOutlineWidth => 'बाहरी रेखा की मोटाई';

  @override
  String get menuRotateSelection => 'चयन के केंद्र के चारों ओर घुमाएँ…';

  @override
  String get menuRotateEach => 'हर टिप्पणी को घुमाएँ…';

  @override
  String get rotationAngleTitle => 'घुमाव (डिग्री, वामावर्त)';

  @override
  String get menuGroup => 'समूह बनाएँ';

  @override
  String get menuUngroup => 'समूह हटाएँ';

  @override
  String get menuBringToFront => 'सबसे आगे लाएँ';

  @override
  String get menuCheck => 'चेक करें';

  @override
  String get menuChooseValue => 'मान चुनें…';

  @override
  String get menuClearCheck => 'चेक साफ़ करें';

  @override
  String get menuConvertToCheckBox => 'चेक बॉक्स में बदलें';

  @override
  String get menuConvertToImageButton => 'छवि बटन में बदलें';

  @override
  String get menuConvertToTextField => 'टेक्स्ट फ़ील्ड में बदलें';

  @override
  String get menuDeleteField => 'फ़ील्ड हटाएँ';

  @override
  String get menuEditValue => 'मान संपादित करें…';

  @override
  String get menuFieldName => 'फ़ील्ड नाम';

  @override
  String get menuFieldValue => 'फ़ील्ड मान';

  @override
  String get menuFlattenForm => 'फ़ॉर्म फ़्लैटन करें';

  @override
  String get menuLock => 'लॉक करें';

  @override
  String get menuUnlock => 'अनलॉक करें';

  @override
  String get menuRecolour => 'पुनः रंग दें…';

  @override
  String get menuSaveAsImage => 'छवि के रूप में सहेजें…';

  @override
  String get menuRemoveNode => 'नोड हटाएँ';

  @override
  String get menuRemoveLeader => 'लीडर लाइन हटाएँ';

  @override
  String get menuAddNoteHere => 'यहाँ नोट जोड़ें';

  @override
  String get menuEditLink => 'लिंक संपादित करें…';

  @override
  String get menuRemoveLink => 'लिंक हटाएँ';

  @override
  String get linkEditDialogTitle => 'लिंक संपादित करें';

  @override
  String get menuSaveToStamps => 'स्टैम्प में सहेजें';

  @override
  String get menuSetAsDefaultStyle => 'डिफ़ॉल्ट शैली के रूप में सेट करें';

  @override
  String get menuRename => 'नाम बदलें…';

  @override
  String get menuSelectOption => 'विकल्प चुनें';

  @override
  String get menuSendToBack => 'सबसे पीछे भेजें';

  @override
  String get menuSetImage => 'छवि सेट करें…';

  @override
  String get menuTextStyle => 'टेक्स्ट शैली…';

  @override
  String get none => 'कोई नहीं';

  @override
  String get ok => 'ठीक है';

  @override
  String get overlayColor => 'रंग';

  @override
  String get overlayEditText => 'टेक्स्ट संपादित करें';

  @override
  String get overlayFont => 'फ़ॉन्ट';

  @override
  String get overlayLarger => 'बड़ा';

  @override
  String get overlayMore => 'अधिक';

  @override
  String get overlayNote => 'नोट';

  @override
  String get overlaySmaller => 'छोटा';

  @override
  String get overlayStampText => 'स्टैम्प टेक्स्ट';

  @override
  String get linkDialogTitle => 'लिंक जोड़ें';

  @override
  String get linkKindWeb => 'वेब पता';

  @override
  String get linkKindPage => 'दस्तावेज़ में पृष्ठ';

  @override
  String get linkUrlLabel => 'URL';

  @override
  String get linkPageLabel => 'पृष्ठ संख्या';

  @override
  String get toolLink => 'लिंक';

  @override
  String get overlayUnderline => 'रेखांकन';

  @override
  String pageRangeErrorBounds(int count) {
    return '1 और $count के बीच पृष्ठ दर्ज करें।';
  }

  @override
  String get pageRangeErrorOrder =>
      'अंतिम पृष्ठ पहले पृष्ठ से पहले नहीं होना चाहिए।';

  @override
  String get pageRangeFrom => 'से';

  @override
  String pageRangePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count पृष्ठ',
      one: '1 पृष्ठ',
    );
    return '$_temp0';
  }

  @override
  String get pageRangeTo => 'तक';

  @override
  String get panelDragToMovePanel => 'पैनल हिलाने के लिए खींचें';

  @override
  String get paste => 'पेस्ट करें';

  @override
  String get propAlign => 'संरेखण';

  @override
  String get propAlignCenter => 'केंद्र में संरेखित करें';

  @override
  String get propAlignLeft => 'बाएँ संरेखित करें';

  @override
  String get propAlignRight => 'दाएँ संरेखित करें';

  @override
  String propAnnotationCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count एनोटेशन',
      one: '$count एनोटेशन',
    );
    return '$_temp0';
  }

  @override
  String get propAuthor => 'लेखक';

  @override
  String get propAutoSize => 'स्वतः-आकार';

  @override
  String get propBold => 'बोल्ड';

  @override
  String get propBoldLetter => 'B';

  @override
  String get propBundledFont => 'बंडल किया गया फ़ॉन्ट';

  @override
  String get propCallout => 'कॉलआउट';

  @override
  String get propCharSpacing => 'अक्षर अंतराल';

  @override
  String get propColor => 'रंग';

  @override
  String get propColour => 'रंग';

  @override
  String get propContents => 'सामग्री';

  @override
  String get propCornerRadius => 'कोना त्रिज्या';

  @override
  String get propEditsApplyToAll => 'संपादन सभी संगत एनोटेशन पर लागू होते हैं';

  @override
  String get propFieldName => 'फ़ील्ड नाम';

  @override
  String get propFieldTypeCheckBox => 'चेक बॉक्स';

  @override
  String get propFieldTypeComboBox => 'कॉम्बो बॉक्स';

  @override
  String get propFieldTypeImageButton => 'छवि बटन';

  @override
  String get propFieldTypeListBox => 'लिस्ट बॉक्स';

  @override
  String get propFieldTypeRadioGroup => 'रेडियो समूह';

  @override
  String get propFieldTypeSignature => 'हस्ताक्षर';

  @override
  String get propFieldTypeText => 'टेक्स्ट फ़ील्ड';

  @override
  String propFieldTypeTooltip(String type) {
    return 'फ़ील्ड प्रकार: $type';
  }

  @override
  String get propFieldTypeUnknown => 'अज्ञात फ़ील्ड';

  @override
  String get propFill => 'भरण';

  @override
  String get propFont => 'फ़ॉन्ट';

  @override
  String get propFontSubsetTooltip =>
      'यह फ़ॉन्ट सबसेट है - केवल वे अक्षर टाइप किए जा सकते हैं जो दस्तावेज़ में पहले से उपयोग हुए हैं।';

  @override
  String get propFontWidth => 'फ़ॉन्ट चौड़ाई';

  @override
  String get propGeometryHeight => 'H';

  @override
  String get propGeometryWidth => 'W';

  @override
  String get propGeometryX => 'X';

  @override
  String get propGeometryY => 'Y';

  @override
  String get propItalic => 'इटैलिक';

  @override
  String get propItalicLetter => 'I';

  @override
  String get propLimitedCharacters => 'सीमित अक्षर';

  @override
  String get propLineEnd => 'रेखा का अंत';

  @override
  String get propLineEndingButt => 'बट';

  @override
  String get propLineEndingCircle => 'वृत्त';

  @override
  String get propLineEndingClosedArrow => 'बंद तीर';

  @override
  String get propLineEndingClosedArrowRev => 'बंद तीर (उल्टा)';

  @override
  String get propLineEndingDiamond => 'हीरा';

  @override
  String get propLineEndingOpenArrow => 'खुला तीर';

  @override
  String get propLineEndingOpenArrowRev => 'खुला तीर (उल्टा)';

  @override
  String get propLineEndingSlash => 'स्लैश';

  @override
  String get propLineEndingSquare => 'वर्ग';

  @override
  String get propLineSpacing => 'पंक्ति अंतराल';

  @override
  String get propLineStart => 'रेखा का आरंभ';

  @override
  String get propLineType => 'रेखा प्रकार';

  @override
  String get propRegion => 'चिह्नित क्षेत्र';

  @override
  String get propRegionPolygon => 'बहुभुज';

  @override
  String get propRegionCloud => 'बादल';

  @override
  String get propLoadFont => 'फ़ॉन्ट लोड करें…';

  @override
  String get propLoadFontSubtitle => 'TTF या OTF फ़ाइल';

  @override
  String get propMoreColors => 'अधिक रंग…';

  @override
  String get propMultiline => 'बहु-पंक्ति';

  @override
  String get propNoFill => 'कोई भरण नहीं';

  @override
  String get propNoFontsFound => 'कोई फ़ॉन्ट नहीं मिला';

  @override
  String get propNoOutline => 'कोई रूपरेखा नहीं';

  @override
  String get propOpacity => 'अपारदर्शिता';

  @override
  String get propOutline => 'रूपरेखा';

  @override
  String get propPageLabel => 'पृष्ठ';

  @override
  String propPageNumber(int number) {
    return 'पृष्ठ $number';
  }

  @override
  String get propPropertiesTitle => 'गुण';

  @override
  String get propRecentlyUsed => 'हाल में उपयोग किए गए';

  @override
  String get propScale => 'स्केल';

  @override
  String get propSearchFonts => 'फ़ॉन्ट खोजें';

  @override
  String get propSectionAllFonts => 'सभी फ़ॉन्ट';

  @override
  String get propSectionAppearance => 'रूप';

  @override
  String get propSectionContent => 'सामग्री';

  @override
  String get propSectionComments => 'टिप्पणियाँ';

  @override
  String get propSectionFormField => 'फ़ॉर्म फ़ील्ड';

  @override
  String get propSectionInThisDocument => 'इस दस्तावेज़ में';

  @override
  String get propSectionPositionSize => 'स्थिति और आकार (pt)';

  @override
  String get propSectionSelection => 'चयन';

  @override
  String get propSectionText => 'टेक्स्ट';

  @override
  String get propSelectAnnotationPrompt => 'गुण देखने के लिए कोई एनोटेशन चुनें';

  @override
  String get propSize => 'आकार';

  @override
  String get propStandardPdfFont => 'मानक PDF फ़ॉन्ट';

  @override
  String get propStroke => 'स्ट्रोक';

  @override
  String get propStyle => 'शैली';

  @override
  String get propSystemFont => 'सिस्टम फ़ॉन्ट';

  @override
  String get propType => 'प्रकार';

  @override
  String get propUnderline => 'रेखांकन';

  @override
  String get propVaries => 'भिन्न-भिन्न';

  @override
  String get redo => 'फिर से करें';

  @override
  String get reflowNoContent => 'कोई निकालने योग्य सामग्री नहीं';

  @override
  String reflowPageLabel(int number) {
    return 'पृष्ठ $number';
  }

  @override
  String get reflowSaveOrShare => 'सहेजें या साझा करें';

  @override
  String get reflowViewFigure => 'आकृति देखें';

  @override
  String get remove => 'निकालें';

  @override
  String get rename => 'नाम बदलें';

  @override
  String get reset => 'रीसेट करें';

  @override
  String get save => 'सहेजें';

  @override
  String get sbarActionJavaScript => 'JavaScript';

  @override
  String sbarActionPage(int page) {
    return 'पृष्ठ $page';
  }

  @override
  String get sbarCallout => 'कॉलआउट';

  @override
  String get sbarFieldButton => 'बटन फ़ील्ड';

  @override
  String get sbarFieldChoice => 'चॉइस फ़ील्ड';

  @override
  String get sbarFieldGeneric => 'फ़ॉर्म फ़ील्ड';

  @override
  String get sbarFieldSignature => 'हस्ताक्षर फ़ील्ड';

  @override
  String get sbarFieldText => 'टेक्स्ट फ़ील्ड';

  @override
  String get sbarStateAccepted => 'स्वीकृत';

  @override
  String get sbarStateCancelled => 'रद्द किया गया';

  @override
  String get sbarStateMarked => 'चिह्नित';

  @override
  String get sbarStateRejected => 'अस्वीकृत';

  @override
  String get sbarStateResolved => 'हल किया गया';

  @override
  String get sbarStateUnmarked => 'अचिह्नित';

  @override
  String get searchAnnotations => 'एनोटेशन खोजें';

  @override
  String get searchClearSearch => 'खोज साफ़ करें';

  @override
  String get searchEmptyHint =>
      'हर मिलान यहाँ सूचीबद्ध करने के लिए दस्तावेज़ में खोजें';

  @override
  String get searchMatchCase => 'केस मिलान';

  @override
  String searchMatchCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count मिलान',
      one: '1 मिलान',
    );
    return '$_temp0';
  }

  @override
  String get searchNextMatch => 'अगला मिलान';

  @override
  String searchNoMatches(String query) {
    return '“$query” के लिए कोई मिलान नहीं';
  }

  @override
  String searchPageHeader(int page) {
    return 'पृष्ठ $page';
  }

  @override
  String get searchPreviousMatch => 'पिछला मिलान';

  @override
  String get searchRegex => 'रेगुलर एक्सप्रेशन';

  @override
  String get searchReplace => 'बदलें';

  @override
  String get searchReplaceAll => 'सभी बदलें';

  @override
  String get searchReplaceHint => 'इससे बदलें';

  @override
  String get searchReplaceNotTargetable =>
      'यह मिलान अकेले नहीं बदला जा सकता — “सभी बदलें” का उपयोग करें या इसे कॉन्टेंट टूल से संपादित करें';

  @override
  String searchReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count मिलान बदले गए',
      one: '1 मिलान बदला गया',
      zero: 'कुछ नहीं बदला गया',
    );
    return '$_temp0';
  }

  @override
  String get searchRedact => 'रिडैक्शन के लिए चिह्नित करें';

  @override
  String get searchRedactMark => 'चिह्नित करें';

  @override
  String get searchRedactMarkAll => 'सभी चिह्नित करें';

  @override
  String get searchRedactHint =>
      'रिडैक्शन लागू करने तक चिह्न समीक्षा योग्य रहते हैं';

  @override
  String searchRedactMarked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count मिलान रिडैक्शन के लिए चिह्नित',
      one: '1 मिलान रिडैक्शन के लिए चिह्नित',
      zero: 'पहले से चिह्नित',
    );
    return '$_temp0';
  }

  @override
  String get searchResultsTitle => 'खोज परिणाम';

  @override
  String get searchWholeWord => 'पूरा शब्द';

  @override
  String get shellControls => 'नियंत्रण';

  @override
  String get shellDefaultAuthor => 'डिफ़ॉल्ट लेखक…';

  @override
  String get formXfaUnsupportedNotice =>
      'यह फ़ॉर्म XFA का उपयोग करता है, जिसे यहाँ नहीं भरा जा सकता, इसलिए इसके फ़ील्ड नहीं दिखते। इसे भरने के लिए XFA फ़ॉर्म का समर्थन करने वाले ऐप में खोलें।';

  @override
  String get shellHighlightFormFields => 'फ़ॉर्म फ़ील्ड हाइलाइट करें';

  @override
  String get shellKeyboardShortcutsMenu => 'कीबोर्ड शॉर्टकट…';

  @override
  String get shellKeyboardShortcutsTitle => 'कीबोर्ड शॉर्टकट';

  @override
  String get shellShortcutsSearchHint => 'शॉर्टकट खोजें';

  @override
  String shellShortcutsNoMatches(String query) {
    return '“$query” से कोई शॉर्टकट मेल नहीं खाता';
  }

  @override
  String get shellShortcutGroupSelect => 'चयन';

  @override
  String get shellShortcutGroupMarkup => 'मार्कअप';

  @override
  String get shellShortcutGroupDraw => 'ड्रा';

  @override
  String get shellShortcutGroupShapes => 'आकृतियाँ';

  @override
  String get shellShortcutGroupInsert => 'इंसर्ट';

  @override
  String get shellShortcutGroupMeasure => 'मापें';

  @override
  String get shellShortcutGroupEdit => 'संपादन';

  @override
  String get shellNotSet => 'सेट नहीं';

  @override
  String get shellPageColor => 'पृष्ठ रंग…';

  @override
  String get shellPageGrid => 'पृष्ठ ग्रिड';

  @override
  String get shellViewPages => 'पृष्ठ';

  @override
  String get shellPanelAnnotations => 'एनोटेशन';

  @override
  String get shellPanelBookmarks => 'बुकमार्क';

  @override
  String get shellPanelPages => 'पृष्ठ';

  @override
  String get shellPanelProperties => 'गुण';

  @override
  String get shellPanelSearchResults => 'खोज परिणाम';

  @override
  String get shellPanels => 'पैनल';

  @override
  String get shellPressAKey => 'कोई कुंजी दबाएँ';

  @override
  String get shellPressLetterKeyHint =>
      'कोई अक्षर कुंजी दबाएँ, या साफ़ करने के लिए Delete।';

  @override
  String get shellReflow => 'रीफ़्लो';

  @override
  String get shellReflowText => 'टेक्स्ट रीफ़्लो';

  @override
  String get shellResetZoom => 'ज़ूम रीसेट करें';

  @override
  String get shellSectionShell => 'शेल';

  @override
  String get shellSectionView => 'दृश्य';

  @override
  String get shellSettings => 'सेटिंग्स';

  @override
  String get shellShowAnnotations => 'एनोटेशन दिखाएँ';

  @override
  String get shellShowScrollbarChapters => 'स्क्रॉलबार पर अध्याय दिखाएँ';

  @override
  String get shellTwoPageView => 'दो-पृष्ठ दृश्य';

  @override
  String get shellTwoPageCover => 'कवर पृष्ठ अलग से दिखाएँ';

  @override
  String get shellTabHere => 'यहाँ टैब करें';

  @override
  String get shellUnbound => 'अनबाउंड';

  @override
  String get shellZoom => 'ज़ूम';

  @override
  String sidebarByAuthor(String author) {
    return '$author द्वारा';
  }

  @override
  String get sidebarCancelSelection => 'चयन रद्द करें';

  @override
  String get sidebarClearSearch => 'खोज साफ़ करें';

  @override
  String get sidebarFilter => 'एनोटेशन फ़िल्टर करें';

  @override
  String get sidebarFilterType => 'प्रकार';

  @override
  String get sidebarFilterAuthor => 'लेखक';

  @override
  String get sidebarFilterClear => 'फ़िल्टर साफ़ करें';

  @override
  String get sidebarDeleteSelected => 'चयनित हटाएँ';

  @override
  String get sidebarDeleteSignature => 'हस्ताक्षर हटाएँ';

  @override
  String get sidebarLockAnnotation => 'लॉक करें';

  @override
  String get sidebarUnlockAnnotation => 'अनलॉक करें';

  @override
  String get sidebarMore => 'अधिक';

  @override
  String get sidebarNoAnnotations => 'कोई एनोटेशन नहीं';

  @override
  String get sidebarNoMatchingAnnotations => 'कोई मेल खाता एनोटेशन नहीं';

  @override
  String sidebarPageHeader(int number) {
    return 'पृष्ठ $number';
  }

  @override
  String get sidebarRemoveSignatureBody =>
      'यह दस्तावेज़ से डिजिटल हस्ताक्षर हटा देता है। आप इसे पूर्ववत कर सकते हैं।';

  @override
  String sidebarRemoveSignatureBodyNamed(String name) {
    return 'यह दस्तावेज़ से \"$name\" द्वारा किया गया डिजिटल हस्ताक्षर हटा देता है। आप इसे पूर्ववत कर सकते हैं।';
  }

  @override
  String get sidebarRemoveSignatureTitle => 'हस्ताक्षर हटाएँ?';

  @override
  String get sidebarReopen => 'फिर से खोलें';

  @override
  String get sidebarReply => 'उत्तर दें';

  @override
  String get sidebarResolve => 'हल करें';

  @override
  String get sidebarSearchHint => 'एनोटेशन खोजें';

  @override
  String sidebarSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count चयनित',
      one: '$count चयनित',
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
  String get sidebarWriteReplyHint => 'उत्तर लिखें…';

  @override
  String get markupsTitle => 'मार्कअप सूची';

  @override
  String get markupsSearchHint => 'मार्कअप खोजें';

  @override
  String get markupsEmpty => 'अभी कोई मार्कअप नहीं';

  @override
  String get markupsNoMatches => 'कोई मेल खाता मार्कअप नहीं';

  @override
  String markupsCount(int shown, int total) {
    return '$total में से $shown';
  }

  @override
  String get markupsReading => 'मार्कअप पढ़े जा रहे हैं…';

  @override
  String get markupsSubject => 'विषय';

  @override
  String get markupsPageLabel => 'पृष्ठ लेबल';

  @override
  String get markupsComment => 'टिप्पणी';

  @override
  String get markupsStatus => 'स्थिति';

  @override
  String get markupsMeasurement => 'माप';

  @override
  String get markupsReplies => 'उत्तर';

  @override
  String get markupsLocked => 'लॉक किया गया';

  @override
  String get markupsCreated => 'बनाया गया';

  @override
  String get markupsModified => 'बदला गया';

  @override
  String get markupsValue => 'मान';

  @override
  String get markupsUnit => 'इकाई';

  @override
  String get markupsCurrentPage => 'वर्तमान पृष्ठ';

  @override
  String get markupsSort => 'क्रमबद्ध करें';

  @override
  String get markupsSortAscending => 'आरोही';

  @override
  String get markupsSortDescending => 'अवरोही';

  @override
  String get markupsSetStatus => 'स्थिति सेट करें';

  @override
  String get markupsExport => 'CSV निर्यात करें';

  @override
  String markupsExportShown(int count) {
    return 'दिखाए गए मार्कअप ($count)';
  }

  @override
  String markupsExportAll(int count) {
    return 'सभी मार्कअप ($count)';
  }

  @override
  String get sigTitle => 'हस्ताक्षर';

  @override
  String get sigUseTrackpad => 'ट्रैकपैड का उपयोग करें';

  @override
  String get sigTrackpadHint =>
      'एक उंगली से अपने ट्रैकपैड पर बनाएँ। पूरा होने पर कोई भी कुंजी दबाएँ।';

  @override
  String get signIdCreate => 'बनाएँ';

  @override
  String get signIdEmail => 'ईमेल (वैकल्पिक)';

  @override
  String get signIdName => 'नाम';

  @override
  String get signIdNameHint => 'आपका नाम, जैसा कि हस्ताक्षर पर दिखना चाहिए';

  @override
  String get signIdNameRequired => 'कोई नाम दर्ज करें';

  @override
  String get signIdOrganization => 'संगठन (वैकल्पिक)';

  @override
  String get signIdSelfSignedInfo =>
      'यह एक स्व-हस्ताक्षरित पहचान बनाता है। Adobe Acrobat और अन्य रीडर में हस्ताक्षर \"हस्ताक्षरित, वैधता अज्ञात\" के रूप में दिखेंगे - ठीक उनके अपने स्व-हस्ताक्षरित IDs की तरह। हरे चेकमार्क के लिए एक भुगतान किए गए, सार्वजनिक रूप से विश्वसनीय CA की आवश्यकता होती है।';

  @override
  String get signIdTitle => 'हस्ताक्षर पहचान बनाएँ';

  @override
  String get stampBox => 'बॉक्स';

  @override
  String get stampCircle => 'वृत्त';

  @override
  String get stampCustomCaption => 'कस्टम स्टैम्प';

  @override
  String get stampDateFormat => 'दिनांक फ़ॉर्मेट';

  @override
  String get stampDeleteComponent => 'चयनित घटक हटाएँ';

  @override
  String get stampDeleteStamp => 'स्टैम्प हटाएँ';

  @override
  String get stampEditStamp => 'स्टैम्प संपादित करें';

  @override
  String get stampExport => 'एक्सपोर्ट करें…';

  @override
  String get stampFieldDate => 'दिनांक';

  @override
  String get stampFieldDateTime => 'दिनांक और समय';

  @override
  String get stampFieldTime => 'समय';

  @override
  String get stampFieldUsername => 'उपयोगकर्ता नाम';

  @override
  String get stampFont => 'फ़ॉन्ट';

  @override
  String get stampFontBold => 'बोल्ड';

  @override
  String get stampFontItalic => 'इटैलिक';

  @override
  String get stampHeight => 'ऊँचाई';

  @override
  String get stampImage => 'छवि';

  @override
  String get stampImport => 'इम्पोर्ट…';

  @override
  String get stampInsertField => 'फ़ील्ड डालें';

  @override
  String get stampMoreColors => 'अधिक रंग…';

  @override
  String get stampNewStamp => 'नया स्टैम्प…';

  @override
  String get stampNewStampTitle => 'नया स्टैम्प';

  @override
  String get stampSavedToCollection => 'स्टैम्प में सहेजा गया';

  @override
  String get stampSelectTextToEdit => 'संपादित करने के लिए टेक्स्ट चुनें';

  @override
  String get stampSelectedText => 'चयनित टेक्स्ट';

  @override
  String get stampSignature => 'हस्ताक्षर';

  @override
  String get stampStamps => 'स्टैम्प';

  @override
  String get stampText => 'टेक्स्ट';

  @override
  String get stampTime12Hour => '12 घं';

  @override
  String get stampTime24Hour => '24 घं';

  @override
  String get stampTimeFormat => 'समय फ़ॉर्मेट';

  @override
  String get stampWidth => 'चौड़ाई';

  @override
  String get takeoffArea => 'क्षेत्रफल';

  @override
  String get takeoffCount => 'गिनती';

  @override
  String get takeoffEmpty => 'अभी तक कोई माप नहीं।';

  @override
  String takeoffGroupCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count समूह',
      one: '$count समूह',
    );
    return '$_temp0';
  }

  @override
  String takeoffItemCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count आइटम',
      one: '$count आइटम',
    );
    return '$_temp0';
  }

  @override
  String get takeoffLength => 'लंबाई';

  @override
  String get takeoffTitle => 'टेकऑफ़';

  @override
  String get tbAddInkAnnotation => 'इंक एनोटेशन जोड़ें';

  @override
  String get tbAlign => 'संरेखण';

  @override
  String get tbAlignBottom => 'नीचे संरेखित करें';

  @override
  String get tbAlignHorizontalCenters => 'क्षैतिज केंद्रों पर संरेखित करें';

  @override
  String get tbAlignLeft => 'बाएँ संरेखित करें';

  @override
  String get tbAlignRight => 'दाएँ संरेखित करें';

  @override
  String get tbAlignTop => 'ऊपर संरेखित करें';

  @override
  String get tbAlignVerticalCenters => 'लंबवत केंद्रों पर संरेखित करें';

  @override
  String get tbAnnotationsFlattened => 'एनोटेशन पृष्ठों में फ़्लैटन किए गए';

  @override
  String get tbApplyRedactionsMessage =>
      'चिह्नित सामग्री दस्तावेज़ से स्थायी रूप से हटा दी जाएगी। इसे पूर्ववत नहीं किया जा सकता।';

  @override
  String get tbApplyRedactionsTitle => 'रिडैक्शन लागू करें?';

  @override
  String get tbApplyRedactionsTooltip => 'रिडैक्शन लागू करें (अपरिवर्तनीय)';

  @override
  String get tbFindToRedact => 'रिडैक्ट करने के लिए टेक्स्ट खोजें';

  @override
  String get tbAutosizeTextBox => 'टेक्स्ट बॉक्स स्वतः-आकार दें (Alt+Z)';

  @override
  String get tbAutosizeTextFont => 'फ़ॉन्ट को टेक्स्ट बॉक्स में फ़िट करें';

  @override
  String get tbCalibrateScaleHint =>
      'स्केल कैलिब्रेट करने के लिए ज्ञात लंबाई की एक रेखा खींचें।';

  @override
  String get tbCharSpacing => 'अक्षर अंतराल';

  @override
  String get tbCheckBoxOption => 'चेक बॉक्स';

  @override
  String get tbCheckMarksOnDocument => 'दस्तावेज़ पर चेक-मार्क';

  @override
  String get tbCropImage => 'छवि क्रॉप करें';

  @override
  String get tbCroppingImage => 'छवि क्रॉप हो रही है';

  @override
  String get tbCropApply => 'क्रॉप लागू करें';

  @override
  String get tbCropCancel => 'क्रॉप रद्द करें';

  @override
  String get tbCropReset => 'क्रॉप रीसेट करें';

  @override
  String get tbColorLabel => 'रंग';

  @override
  String get tbColorProcessingTooltip =>
      'रंग प्रसंस्करण - पृष्ठ-सामग्री के रंग खोजें और बदलें';

  @override
  String tbColorsReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count रंग बदले गए',
      one: '1 रंग बदला गया',
      zero: 'कोई मेल खाता रंग नहीं मिला',
    );
    return '$_temp0';
  }

  @override
  String get tbConvertToCheckBox => 'चेक बॉक्स में बदलें';

  @override
  String get tbConvertToImageButton => 'छवि बटन में बदलें';

  @override
  String get tbConvertToTextField => 'टेक्स्ट फ़ील्ड में बदलें';

  @override
  String get tbCornerRadius => 'कोना त्रिज्या';

  @override
  String tbDeleteAnnotations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count एनोटेशन हटाएँ',
      one: 'एनोटेशन हटाएँ',
    );
    return '$_temp0';
  }

  @override
  String get tbDeleteElement => 'तत्व हटाएँ';

  @override
  String get tbDeleteField => 'फ़ील्ड हटाएँ';

  @override
  String get tbDiscardDrawing => 'ड्राइंग छोड़ें';

  @override
  String get tbDistributeHorizontally => 'क्षैतिज रूप से वितरित करें';

  @override
  String get tbDistributeVertically => 'लंबवत रूप से वितरित करें';

  @override
  String get tbDrawNewSignature => 'नया हस्ताक्षर बनाएँ…';

  @override
  String get tbEditAnnotationText => 'एनोटेशन टेक्स्ट संपादित करें';

  @override
  String get tbEditTextStyle => 'टेक्स्ट और शैली संपादित करें';

  @override
  String get tbElement => 'तत्व';

  @override
  String get tbEraserSize => 'इरेज़र आकार';

  @override
  String get tbFieldActions => 'फ़ील्ड क्रियाएँ';

  @override
  String get tbFieldName => 'फ़ील्ड नाम';

  @override
  String tbFieldNamed(String name) {
    return 'फ़ील्ड: $name';
  }

  @override
  String get tbFieldValue => 'फ़ील्ड मान';

  @override
  String get tbFill => 'भरण';

  @override
  String get tbFingerDraws =>
      'उँगली से ड्रा - टैप करें ताकि यह इसके बजाय स्क्रॉल करे';

  @override
  String get tbFingerScrolls =>
      'उँगली स्क्रॉल करती है (पेन ड्रा करता है) - टैप करें ताकि यह ड्रा करे';

  @override
  String get tbFlattenAnnotationsTooltip =>
      'एनोटेशन को पृष्ठों में फ़्लैटन करें';

  @override
  String get tbFlattenForm => 'फ़ॉर्म फ़्लैटन करें';

  @override
  String get tbFlattenFormBakeValues =>
      'फ़ॉर्म फ़्लैटन करें - मानों को पृष्ठों में बेक करें';

  @override
  String get tbFlattenLabel => 'फ़्लैटन';

  @override
  String get tbFont => 'फ़ॉन्ट';

  @override
  String get tbFontSize => 'फ़ॉन्ट आकार';

  @override
  String get tbFontWidth => 'फ़ॉन्ट चौड़ाई';

  @override
  String get tbFormFieldsFlattened =>
      'फ़ॉर्म फ़ील्ड पृष्ठों में फ़्लैटन किए गए';

  @override
  String get tbGroupDraw => 'ड्रा';

  @override
  String get tbGroupEdit => 'संपादन';

  @override
  String get tbGroupInsert => 'इंसर्ट';

  @override
  String get tbGroupMarkup => 'मार्कअप';

  @override
  String get tbGroupMeasure => 'मापें';

  @override
  String get tbGroupSelect => 'चयन';

  @override
  String get tbGroupShapes => 'आकृतियाँ';

  @override
  String get tbImageButtonOption => 'छवि बटन';

  @override
  String get tbLineEnd => 'रेखा का अंत';

  @override
  String get tbLineSpacing => 'पंक्ति अंतराल';

  @override
  String get tbLineStart => 'रेखा का आरंभ';

  @override
  String get tbLineType => 'रेखा प्रकार';

  @override
  String get tbManageStamps => 'स्टैम्प प्रबंधित करें…';

  @override
  String get tbMarkupHighlight => 'हाइलाइट';

  @override
  String get tbMarkupHighlightTip => 'चयन हाइलाइट करें';

  @override
  String get tbMarkupSquiggly => 'लहरदार-रेखांकन';

  @override
  String get tbMarkupSquigglyTip => 'चयन को लहरदार-रेखांकित करें';

  @override
  String get tbMarkupStrikeOut => 'स्ट्राइक आउट';

  @override
  String get tbMarkupStrikeOutTip => 'चयन को स्ट्राइक आउट करें';

  @override
  String get tbMarkupUnderline => 'रेखांकन';

  @override
  String get tbMarkupUnderlineTip => 'चयन रेखांकित करें';

  @override
  String get tbMoreColors => 'अधिक रंग…';

  @override
  String get tbNameArrow => 'तीर';

  @override
  String get tbNameCallout => 'कॉलआउट';

  @override
  String get tbNameCloudCallout => 'क्लाउड कॉलआउट';

  @override
  String get tbNameCloudPolygon => 'क्लाउड बहुभुज';

  @override
  String get tbNameCount => 'गिनती';

  @override
  String get tbNameDigitalSignature => 'डिजिटल हस्ताक्षर';

  @override
  String get tbNameDraw => 'ड्रा';

  @override
  String get tbNameEllipse => 'दीर्घवृत्त';

  @override
  String get tbNameEraser => 'इंक स्ट्रोक मिटाएँ';

  @override
  String get tbNameHand => 'हाथ';

  @override
  String get tbNameHighlight => 'हाइलाइट';

  @override
  String get tbNameImage => 'छवि';

  @override
  String get tbNameLine => 'रेखा';

  @override
  String get tbNameMeasureAngle => 'कोण मापें';

  @override
  String get tbNameMeasureArc => 'चाप लंबाई मापें';

  @override
  String get tbNameMeasureCustom => 'कस्टम माप (मान लिखें)';

  @override
  String get tbNameMeasureArea => 'क्षेत्रफल मापें';

  @override
  String get tbNameMeasureDistance => 'दूरी मापें';

  @override
  String get tbNameMeasurePerimeter => 'परिमाप मापें';

  @override
  String get tbNameMeasureSlope => 'ढलान मापें (उठान/दौड़)';

  @override
  String get tbNameMeasureVolume => 'आयतन मापें (क्षेत्रफल × गहराई)';

  @override
  String get tbNameNote => 'नोट';

  @override
  String get tbNamePolygon => 'बहुभुज';

  @override
  String get tbNamePolyline => 'पॉलीलाइन';

  @override
  String get tbNameRectangle => 'आयत';

  @override
  String get tbNameSelect => 'चयन';

  @override
  String get tbNameSignature => 'हस्ताक्षर';

  @override
  String get tbNameStamp => 'स्टैम्प';

  @override
  String get tbNameTextBox => 'टेक्स्ट बॉक्स';

  @override
  String get tbNewFieldType =>
      'नया फ़ील्ड प्रकार - एक जोड़ने के लिए पृष्ठ पर खींचें';

  @override
  String get tbNoAnnotationsToFlatten => 'फ़्लैटन करने के लिए कोई एनोटेशन नहीं';

  @override
  String get tbNoCustomStamps => 'कोई कस्टम स्टैम्प नहीं';

  @override
  String get tbNoFormFieldsToFlatten =>
      'फ़्लैटन करने के लिए कोई फ़ॉर्म फ़ील्ड नहीं';

  @override
  String get tbNoRedactionsToApply => 'लागू करने के लिए कोई रिडैक्शन नहीं';

  @override
  String get tbNoteTitle => 'नोट';

  @override
  String get tbOpacity => 'अपारदर्शिता';

  @override
  String get tbOutline => 'रूपरेखा';

  @override
  String get tbPatternScale => 'पैटर्न स्केल';

  @override
  String get tbPickColorFromPage => 'पृष्ठ से एक रंग चुनें';

  @override
  String get tbRedactAsImages => 'रिडैक्ट किए गए पेजों को छवियों से बदलें';

  @override
  String get tbRedactAsImagesDetail =>
      'सबसे सुरक्षित: हर रिडैक्ट किए गए पेज की केवल एक छवि रखी जाती है। उन पेजों का टेक्स्ट अब चुना या खोजा नहीं जा सकेगा, और फ़ाइल बड़ी हो जाएगी।';

  @override
  String get tbRedactionsApplied => 'रिडैक्शन लागू किए गए';

  @override
  String get tbRedoShortcut => 'फिर से करें (⇧⌘Z)';

  @override
  String get tbReflowFailed =>
      'रीफ़्लो नहीं कर सके - यह एकल-स्तंभ अनुच्छेद नहीं है जिसे यह टूल फिर से लपेट सके। इसके बजाय टेक्स्ट बदलें आज़माएँ।';

  @override
  String get tbConvertToFreeText => 'टेक्स्ट बॉक्स में बदलें';

  @override
  String get tbReflowParagraph => 'अनुच्छेद रीफ़्लो करें';

  @override
  String get tbRenameField => 'फ़ील्ड का नाम बदलें';

  @override
  String get tbRenameFieldEllipsis => 'फ़ील्ड का नाम बदलें…';

  @override
  String get tbReplaceImage => 'छवि बदलें';

  @override
  String get tbReplaceImageFailed => 'छवि नहीं बदल सके';

  @override
  String get tbReplaceText => 'टेक्स्ट बदलें';

  @override
  String get tbSaveImage => 'छवि सहेजें';

  @override
  String get tbSaveShortcut => 'सहेजें… (⌘S / Ctrl+S)';

  @override
  String get tbScale => 'स्केल';

  @override
  String get tbSelectTextForMarkup =>
      'मार्कअप का उपयोग करने के लिए टेक्स्ट चुनें';

  @override
  String tbSelectionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count चयनित',
      one: 'चयन',
    );
    return '$_temp0';
  }

  @override
  String get tbSetEllipsis => 'सेट करें…';

  @override
  String get tbStamp => 'स्टैम्प';

  @override
  String get tbStampText => 'स्टैम्प टेक्स्ट';

  @override
  String get tbStrokeOpacityFont => 'स्ट्रोक, अपारदर्शिता, फ़ॉन्ट';

  @override
  String get tbStrokeWidthLabel => 'स्ट्रोक चौड़ाई';

  @override
  String tbStrokeWidthPreset(String width) {
    return 'स्ट्रोक $width';
  }

  @override
  String get tbStyle => 'शैली';

  @override
  String get tbTakeoffTotals => 'टेकऑफ़ योग';

  @override
  String get tbTextBorder => 'टेक्स्ट बॉर्डर';

  @override
  String get tbTextColour => 'टेक्स्ट रंग';

  @override
  String get tbTextFieldOption => 'टेक्स्ट फ़ील्ड';

  @override
  String get tbTextFill => 'टेक्स्ट भरण';

  @override
  String get tbTextStyleEllipsis => 'टेक्स्ट शैली…';

  @override
  String get tbTextTitle => 'टेक्स्ट';

  @override
  String get tbTipCallout =>
      'कॉलआउट - बिंदु से उस जगह तक खींचें जहाँ बॉक्स जाता है';

  @override
  String get tbTipCloudCallout =>
      'क्लाउड कॉलआउट - क्षेत्र के चारों ओर बादल खींचें, फिर नोट लिखें';

  @override
  String get tbTipContent => 'पृष्ठ सामग्री संपादित करें';

  @override
  String get tbTipCount =>
      'गिनती - चेक-मार्क छोड़ने और उन्हें गिनने के लिए टैप करें';

  @override
  String get tbTipDigitalSignature =>
      'डिजिटल हस्ताक्षर - रखने और हस्ताक्षर करने के लिए एक बॉक्स खींचें';

  @override
  String get tbTipForm =>
      'फ़ॉर्म फ़ील्ड - चुनने के लिए टैप करें, भरने के लिए डबल-टैप करें, जोड़ने के लिए खींचें';

  @override
  String get tbTipHighlightDraw => 'हाइलाइट - फ्रीहैंड ड्रा करें';

  @override
  String get tbTipImage => 'छवि - रखने के लिए टैप करें, या एक बॉक्स खींचें';

  @override
  String get tbTipMeasureAngle => 'कोण मापें - तीन बिंदु क्लिक करें';

  @override
  String get tbTipMeasureArc => 'चाप लंबाई मापें - तीन बिंदु क्लिक करें';

  @override
  String get tbTipRedact => 'रिडैक्ट करें - एक क्षेत्र खींचें, फिर लागू करें';

  @override
  String get tbTipSignature => 'हस्ताक्षर - रखने के लिए किसी पृष्ठ पर टैप करें';

  @override
  String get tbTipSnapshot =>
      'स्नैपशॉट - कैप्चर करने के लिए एक क्षेत्र खींचें (वेक्टर के रूप में वापस पेस्ट करें)';

  @override
  String get tbToolContent => 'सामग्री';

  @override
  String get tbToolForm => 'फ़ॉर्म';

  @override
  String get tbToolRedact => 'रिडैक्ट';

  @override
  String get tbToolSnapshot => 'स्नैपशॉट';

  @override
  String get tbTools => 'टूल';

  @override
  String get tbTotals => 'योग';

  @override
  String get tbTypeTextEachTime => 'हर बार टेक्स्ट टाइप करें';

  @override
  String get tbUnderline => 'रेखांकन';

  @override
  String get tbUndoShortcut => 'पूर्ववत करें (⌘Z)';

  @override
  String get textStyleFont => 'फ़ॉन्ट';

  @override
  String get textStyleFontSize => 'फ़ॉन्ट आकार';

  @override
  String get textStyleKeep => 'रखें';

  @override
  String get textStyleStyle => 'शैली';

  @override
  String get textStyleText => 'टेक्स्ट';

  @override
  String get textStyleTextFill => 'टेक्स्ट भरण';

  @override
  String get textStyleTitle => 'टेक्स्ट और शैली संपादित करें';

  @override
  String get thumbAddPage => 'पृष्ठ जोड़ें';

  @override
  String get thumbClearSelection => 'चयन साफ़ करें';

  @override
  String thumbCopyPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count पृष्ठ कॉपी करें',
      one: 'पृष्ठ कॉपी करें',
    );
    return '$_temp0';
  }

  @override
  String get thumbCopySelectedPages => 'चयनित पृष्ठ कॉपी करें';

  @override
  String thumbCutPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count पृष्ठ काटें',
      one: 'पृष्ठ काटें',
    );
    return '$_temp0';
  }

  @override
  String get thumbCutSelectedPages => 'चयनित पृष्ठ काटें';

  @override
  String thumbDeletePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count पृष्ठ हटाएँ',
      one: 'पृष्ठ हटाएँ',
    );
    return '$_temp0';
  }

  @override
  String get thumbDeleteSelectedPages => 'चयनित पृष्ठ हटाएँ';

  @override
  String thumbDuplicatePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count पृष्ठ डुप्लिकेट करें',
      one: 'पृष्ठ डुप्लिकेट करें',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportPagesEllipsis => 'पृष्ठ एक्सपोर्ट करें…';

  @override
  String thumbExportPagesMenu(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count पृष्ठ एक्सपोर्ट करें…',
      one: 'पृष्ठ एक्सपोर्ट करें…',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportSelectedPages => 'चयनित पृष्ठ एक्सपोर्ट करें';

  @override
  String get thumbInsertBlankAfter => 'बाद में रिक्त पृष्ठ डालें';

  @override
  String get thumbInsertBlankBefore => 'पहले रिक्त पृष्ठ डालें';

  @override
  String get thumbInsertFileFailed => 'उस फ़ाइल को नहीं डाल सके।';

  @override
  String get thumbInsertPdf => 'PDF डालें…';

  @override
  String get thumbPageActions => 'पृष्ठ क्रियाएँ';

  @override
  String thumbPageNumber(int number) {
    return 'पृष्ठ $number';
  }

  @override
  String get thumbPages => 'पृष्ठ';

  @override
  String thumbPastePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count पृष्ठ पेस्ट करें',
      one: 'पृष्ठ पेस्ट करें',
    );
    return '$_temp0';
  }

  @override
  String get thumbRotate180 => '180° घुमाएँ';

  @override
  String get thumbRotateLeft => 'बाएँ घुमाएँ';

  @override
  String get thumbRotatePageRight => 'पृष्ठ दाएँ घुमाएँ';

  @override
  String get thumbRotateRight => 'दाएँ घुमाएँ';

  @override
  String get thumbRotateSelectedLeft => 'चयनित पृष्ठ बाएँ घुमाएँ';

  @override
  String get thumbRotateSelectedRight => 'चयनित पृष्ठ दाएँ घुमाएँ';

  @override
  String thumbSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count चयनित',
      one: '$count चयनित',
    );
    return '$_temp0';
  }

  @override
  String get undo => 'पूर्ववत करें';

  @override
  String get viewerEditFontUnsafe =>
      'इस PDF फ़ॉन्ट या एन्कोडिंग को सुरक्षित रूप से संपादित नहीं किया जा सकता।';

  @override
  String get viewerEditNeedsSinglePage =>
      'संपादन के लिए एक पृष्ठ पर चयन आवश्यक है।';

  @override
  String get viewerEditNotEditableRun =>
      'यह चयन एक संपादन योग्य पृष्ठ-सामग्री टेक्स्ट रन नहीं है।';

  @override
  String get viewerEditStyleUnchangeable =>
      'इस PDF फ़ॉन्ट को फिर से टाइप किया जा सकता है, लेकिन इसकी शैली नहीं बदली जा सकती।';

  @override
  String get viewerEditTextStyle => 'टेक्स्ट और शैली संपादित करें';

  @override
  String get viewerMarkup => 'मार्कअप';

  @override
  String get viewerMarkupHighlight => 'हाइलाइट';

  @override
  String get viewerMarkupSquiggly => 'लहरदार';

  @override
  String get viewerMarkupStrikeOut => 'स्ट्राइक आउट';

  @override
  String get viewerMarkupUnderline => 'रेखांकन';

  @override
  String get viewerSelectAll => 'सभी चुनें';

  @override
  String get annotationLibraryTitle => 'एनोटेशन लाइब्रेरी';

  @override
  String get annotationLibraryEmpty => 'कोई सहेजा गया एनोटेशन नहीं है।';

  @override
  String get annotationLibraryHelp =>
      'किसी समर्थित एनोटेशन को चुनें और उसके मेनू से “एनोटेशन लाइब्रेरी में सहेजें” चुनें। लिंक और फ़ॉर्म फ़ील्ड सहेजे नहीं जा सकते।';

  @override
  String get annotationLibrarySave => 'एनोटेशन लाइब्रेरी में सहेजें';

  @override
  String get annotationLibrarySaveTitle => 'एनोटेशन सहेजें';

  @override
  String get annotationLibraryRenameTitle => 'लाइब्रेरी आइटम का नाम बदलें';

  @override
  String get annotationLibrarySearchHint => 'लाइब्रेरी में खोजें';

  @override
  String get annotationLibraryNoMatches => 'कोई मिलता-जुलता एनोटेशन नहीं है।';

  @override
  String get annotationLibraryUngrouped => 'असमूहीकृत';

  @override
  String get annotationLibraryChooseGroup => 'समूह में ले जाएँ';

  @override
  String get annotationLibraryNewGroup => 'नया समूह…';

  @override
  String get annotationLibraryGroupTitle => 'नया एनोटेशन समूह';

  @override
  String get annotationLibraryRenameGroupTitle => 'एनोटेशन समूह का नाम बदलें';

  @override
  String get annotationLibraryRemoveGroup => 'समूह हटाएँ';

  @override
  String get annotationLibraryPlacementHint =>
      'रखने के लिए पेज पर क्लिक करें। रद्द करने के लिए Escape दबाएँ।';

  @override
  String get annotationLibraryCustomStamps => 'कस्टम स्टैम्प…';

  @override
  String get signatureLibraryManage => 'हस्ताक्षर प्रबंधित करें';

  @override
  String get signatureLibraryRenameTitle => 'हस्ताक्षर का नाम बदलें';

  @override
  String get signatureLibraryEmpty => 'कोई सहेजा गया हस्ताक्षर नहीं है।';

  @override
  String get splitTitle => 'PDF विभाजित करें…';

  @override
  String get splitHelp =>
      'पृष्ठ श्रेणियाँ अल्पविराम से अलग करके दर्ज करें। हर श्रेणी से एक अलग PDF बनेगा।';

  @override
  String get splitRanges => 'पृष्ठ श्रेणियाँ';

  @override
  String splitInvalidRanges(int count) {
    return '1 से $count तक के पृष्ठ अल्पविराम से अलग करें। श्रेणियाँ बढ़ते क्रम में होनी चाहिए।';
  }

  @override
  String get splitConfirm => 'विभाजित करें';

  @override
  String get splitFailed => 'यह PDF विभाजित नहीं किया जा सका।';

  @override
  String get guidesSnapHint =>
      'टिप्पणियों के किनारों और केंद्रों को संरेखित करें • छोड़ने के लिए Alt दबाए रखें';

  @override
  String get tbToolContentDelete => 'मिटाएँ';

  @override
  String get tbTipContentDelete =>
      'सामग्री हटाएँ — आयत खींचें या बहुभुज के शीर्षों पर क्लिक करें और पूरा करने के लिए डबल-क्लिक करें';

  @override
  String get menuConvertToRadioGroup => 'रेडियो समूह में बदलें';

  @override
  String get menuConvertToComboBox => 'कॉम्बो बॉक्स में बदलें';

  @override
  String get menuConvertToListBox => 'सूची बॉक्स में बदलें';

  @override
  String get menuConvertToSignatureField => 'हस्ताक्षर फ़ील्ड में बदलें';

  @override
  String get menuEditOptions => 'विकल्प संपादित करें…';

  @override
  String get menuAddRadioButton => 'समूह में बटन जोड़ें';

  @override
  String get formOptionsTitle => 'फ़ील्ड विकल्प';

  @override
  String get formOptionsExportValue => 'निर्यात मान';

  @override
  String get formOptionsDisplayText => 'प्रदर्शित पाठ';

  @override
  String get formOptionsAllowCustomText => 'कस्टम पाठ की अनुमति दें';

  @override
  String get formOptionsMultiSelect => 'एकाधिक चयन की अनुमति दें';

  @override
  String get searchFieldHint => 'खोजें';

  @override
  String progressiveOpenFailed(String error) {
    return 'दस्तावेज़ नहीं खोला जा सका: $error';
  }

  @override
  String get pageRangeExportTitle => 'पृष्ठ एक्सपोर्ट करें';

  @override
  String get pageRangeExportConfirm => 'एक्सपोर्ट करें';

  @override
  String get textStyleKeepFont => 'रखें';

  @override
  String get guidesDialogTitle => 'गाइड, स्नैपिंग और रूलर';

  @override
  String get guidesSmartAlignment => 'स्मार्ट संरेखण गाइड';

  @override
  String get guidesPageRulers => 'पृष्ठ रूलर';

  @override
  String get guidesPageRulersHint => 'पृष्ठ के किनारों पर पॉइंट में माप दिखाएँ';

  @override
  String get guidesVerticalCursorLine => 'लंबवत कर्सर रेखा';

  @override
  String get guidesHorizontalCursorLine => 'क्षैतिज कर्सर रेखा';

  @override
  String get guidesSnapToGrid => 'ग्रिड पर स्नैप करें';

  @override
  String get guidesSnapToGridHint => 'स्नैपिंग छोड़ने के लिए Alt दबाए रखें';

  @override
  String get guidesShowGrid => 'ग्रिड रेखाएँ दिखाएँ';

  @override
  String get guidesShowGridHint =>
      'केवल प्रदर्शन के लिए; PDF में नहीं जोड़ा जाता';

  @override
  String get guidesGridSpacing => 'ग्रिड अंतराल';

  @override
  String guidesGridSpacingValue(String value) {
    return '$value pt';
  }

  @override
  String get shellCursorGuidesAndGrid => 'कर्सर गाइड और ग्रिड';

  @override
  String get commandSaveAs => 'इस रूप में सहेजें…';

  @override
  String get dialogDismiss => 'खारिज करें';

  @override
  String get insertPagesTitle => 'पेज डालें';

  @override
  String get insertPagesFiles => 'फ़ाइलें';

  @override
  String get insertPagesAddFiles => 'फ़ाइलें जोड़ें…';

  @override
  String get insertPagesSortByName => 'नाम से क्रमबद्ध करें';

  @override
  String get insertPagesNoFiles => 'डालने के लिए एक या अधिक PDF जोड़ें।';

  @override
  String insertPagesOpenFailed(String names) {
    return '$names नहीं खुल सकी। फ़ाइल क्षतिग्रस्त या पासवर्ड से सुरक्षित हो सकती है।';
  }

  @override
  String insertPagesFilePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count पेज',
      one: '1 पेज',
    );
    return '$_temp0';
  }

  @override
  String get insertPagesMoveUp => 'ऊपर ले जाएँ';

  @override
  String get insertPagesMoveDown => 'नीचे ले जाएँ';

  @override
  String get insertPagesRemoveFile => 'सूची से हटाएँ';

  @override
  String get insertPagesRange => 'पेज';

  @override
  String get insertPagesRangeHint => 'सभी (जैसे 1-3, 7)';

  @override
  String insertPagesRangeInvalid(int count) {
    return 'पेज 1–$count इस्तेमाल करें, जैसे 1-3, 7';
  }

  @override
  String get insertPagesSubsetAll => 'सभी पेज';

  @override
  String get insertPagesSubsetOdd => 'विषम पेज';

  @override
  String get insertPagesSubsetEven => 'सम पेज';

  @override
  String get insertPagesReverse => 'उल्टा क्रम';

  @override
  String get insertPagesPlacement => 'स्थान';

  @override
  String get insertPagesBefore => 'पहले';

  @override
  String get insertPagesAfter => 'बाद में';

  @override
  String get insertPagesFirstPage => 'पहला पेज';

  @override
  String get insertPagesLastPage => 'आख़िरी पेज';

  @override
  String get insertPagesPage => 'पेज';

  @override
  String get insertPagesPageNumber => 'पेज संख्या';

  @override
  String insertPagesOfCount(int count) {
    return '/ $count';
  }

  @override
  String insertPagesPageInvalid(int count) {
    return '1–$count दर्ज करें';
  }

  @override
  String get insertPagesInterleave => 'पेज बारी-बारी से डालें';

  @override
  String get insertPagesInterleaveHelp =>
      'चुने गए स्थान से डाले गए और मौजूदा पेज बारी-बारी से रखता है—जैसे अलग-अलग स्कैन किए गए विषम और सम पेज फिर से जोड़ने के लिए।';

  @override
  String get insertPagesRunInserted => 'हर बार डाले जाने वाले पेज';

  @override
  String get insertPagesRunExisting => 'बीच के दस्तावेज़ पेज';

  @override
  String get insertPagesIncludeBookmarks => 'बुकमार्क शामिल करें';

  @override
  String get insertPagesBookmarkFiles => 'हर फ़ाइल के लिए बुकमार्क जोड़ें';

  @override
  String insertPagesSummary(int inserted, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      inserted,
      locale: localeName,
      other: '$inserted पेज डाले जाएँगे',
      one: '1 पेज डाला जाएगा',
    );
    String _temp1 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total पेज',
      one: '1 पेज',
    );
    return '$_temp0 — दस्तावेज़ में $_temp1 होंगे।';
  }

  @override
  String get insertPagesConfirm => 'डालें';

  @override
  String get shellBakePageColor => 'पृष्ठ का रंग फ़ाइल में सहेजें';

  @override
  String get pageColorNotBakedSigned =>
      'पृष्ठ का रंग फ़ाइल में नहीं सहेजा गया: पृष्ठ बदलने से इसके हस्ताक्षर अमान्य हो जाएँगे।';

  @override
  String get table => 'तालिका';

  @override
  String get tableEdit => 'तालिका संपादित करें';

  @override
  String get tableRows => 'पंक्तियाँ';

  @override
  String get tableColumns => 'कॉलम';

  @override
  String get tableStyle => 'तालिका शैली';

  @override
  String get tableStyleHint => 'पूरी तालिका पर लागू होता है।';

  @override
  String get tableBackgroundColor => 'पृष्ठभूमि का रंग';

  @override
  String get tableHeaderColor => 'शीर्षलेख का रंग';

  @override
  String get tableTextColor => 'फ़ॉन्ट का रंग';

  @override
  String get tableGridLines => 'ग्रिड रेखाएँ';

  @override
  String get tableGridColor => 'ग्रिड का रंग';

  @override
  String get tableGridWidth => 'ग्रिड की मोटाई';

  @override
  String get tableHeaderRow => 'शीर्षक पंक्ति';

  @override
  String get tableColumnWidth => 'कॉलम की चौड़ाई';

  @override
  String get tableRowHeight => 'पंक्ति की ऊँचाई';

  @override
  String get tableSelectionHint =>
      'संपादित करने के लिए सेल पर क्लिक करें; रेंज चुनने के लिए Shift-क्लिक करें। कॉपी और पेस्ट से Excel के साथ सेल मान साझा करें।';

  @override
  String get tableClipboardError =>
      'क्लिपबोर्ड तालिका अमान्य है या 500 पंक्तियों, 100 कॉलम या 20,000 सेल की सीमा से बड़ी है।';

  @override
  String get duplicate => 'डुप्लिकेट बनाएँ';

  @override
  String thumbResizePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count पृष्ठों का आकार बदलें…',
      one: 'पृष्ठ का आकार बदलें…',
    );
    return '$_temp0';
  }

  @override
  String thumbFlattenPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count पृष्ठ फ़्लैटन करें',
      one: 'पृष्ठ फ़्लैटन करें',
    );
    return '$_temp0';
  }

  @override
  String pageResizeTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count पृष्ठों का आकार बदलें',
      one: 'पृष्ठ का आकार बदलें',
    );
    return '$_temp0';
  }

  @override
  String get pageResizeSize => 'पृष्ठ का आकार';

  @override
  String get pageResizeCustom => 'कस्टम';

  @override
  String get pageResizePortrait => 'पोर्ट्रेट';

  @override
  String get pageResizeLandscape => 'लैंडस्केप';

  @override
  String get pageResizeWidth => 'चौड़ाई';

  @override
  String get pageResizeHeight => 'ऊंचाई';

  @override
  String get pageResizeScaleToFit => 'सामग्री को फ़िट करने के लिए स्केल करें';

  @override
  String get pageCropToContent => 'सामग्री तक काटें…';

  @override
  String get pageCropScanning => 'पृष्ठों की जाँच हो रही है…';

  @override
  String get pageCropNothing =>
      'ऐसे खाली हाशिये नहीं मिले जिन्हें सुरक्षित रूप से काटा जा सके।';

  @override
  String get pageCropExplanation =>
      'इससे खाली हाशिये छिपते हैं, लेकिन स्केल नहीं बदलता और सामग्री नहीं मिटती।';

  @override
  String get pageResizeKeepSize => 'सामग्री का आकार बनाए रखें';

  @override
  String get pageResizeConfirm => 'आकार बदलें';

  @override
  String get pageResizeInvalid =>
      '0 से 200 इंच के बीच चौड़ाई और ऊंचाई दर्ज करें।';

  @override
  String get thumbArrangePages => 'पृष्ठों का क्रम बदलें…';

  @override
  String get pageArrangeTitle => 'पृष्ठों का क्रम बदलें';

  @override
  String pageArrangeSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count चयनित पृष्ठ',
      one: '$count चयनित पृष्ठ',
    );
    return '$_temp0';
  }

  @override
  String get pageArrangeAll => 'सभी पृष्ठ';

  @override
  String get pageArrangeReverse => 'क्रम उलटें';

  @override
  String get pageArrangeReverseHint => 'अंतिम पृष्ठ पहले।';

  @override
  String get pageArrangeInterleave => 'आधे भागों को बारी-बारी रखें';

  @override
  String get pageArrangeInterleaveHint =>
      'पहले आधे भाग को दूसरे के साथ एक-एक पृष्ठ करके बारी-बारी रखें।';

  @override
  String get pageArrangeInterleaveReversed => 'बारी-बारी, दूसरा आधा उलटा';

  @override
  String get pageArrangeInterleaveReversedHint =>
      'ऐसे दो-तरफ़ा स्कैन को जोड़ता है जिसके पिछले पृष्ठ अंतिम से पहले की ओर निकले।';

  @override
  String get pageArrangeSeparate => 'विषम और सम अलग करें';

  @override
  String get pageArrangeSeparateHint =>
      'पहले विषम स्थान, फिर सम। बारी-बारी क्रम को पूर्ववत करता है।';

  @override
  String pageArrangePreview(String pages) {
    return 'नया क्रम: $pages';
  }

  @override
  String get pageArrangeUnchanged => 'इन पृष्ठों के लिए कुछ नहीं बदलेगा।';

  @override
  String get pageArrangeConfirm => 'क्रम बदलें';

  @override
  String get tbBarGrip =>
      'डॉक करने के लिए खींचें, या स्थान चुनने के लिए क्लिक करें';

  @override
  String get tbDockTop => 'ऊपर';

  @override
  String get tbDockBottom => 'नीचे';

  @override
  String get tbDockLeft => 'बाएँ';

  @override
  String get tbDockRight => 'दाएँ';

  @override
  String get tbDockWithMainToolbar => 'मुख्य टूलबार के साथ';

  @override
  String get tbStyleInToolBars => 'टूल बार के अंदर';

  @override
  String get tbSeparateStyleBar => 'अलग स्टाइल बार';

  @override
  String get tbToolbarLayout => 'टूलबार लेआउट';

  @override
  String get tbToolbarLayoutMain => 'मुख्य टूलबार';

  @override
  String get tbToolbarLayoutStyle => 'स्टाइल नियंत्रण';

  @override
  String get tbToolbarLayoutStyleHint =>
      'स्टाइल बार हर टूल और चयन के लिए रंग, स्ट्रोक, अपारदर्शिता और फ़ॉन्ट को एक ही जगह रखता है।';

  @override
  String get tbToolbarLayoutToolBars => 'टूल बार';

  @override
  String get tbToolbarLayoutToolBarsHint =>
      'किनारे पर डॉक किया गया टूल बार वहीं खुला रहता है। मुख्य टूलबार के साथ होने पर, समूह चुनने पर खुलता है।';

  @override
  String get tbToolbarLayoutReset => 'लेआउट रीसेट करें';

  @override
  String get tbToolbarMode => 'टूलबार';

  @override
  String get tbToolbarDocked => 'किनारों पर डॉक';

  @override
  String get tbToolbarFloating => 'पेज के ऊपर तैरते हुए';

  @override
  String get tbFloatingToolbar => 'पेज के ऊपर तैराएँ';

  @override
  String get tbPropertiesHint =>
      'गुण देखने के लिए कोई टूल चुनें या कोई मार्कअप चुनें';

  @override
  String get tbToolbarLayoutPropertiesHint =>
      'गुण बार चयन की क्रियाएँ और टूल के विकल्प व स्टाइल एक ही जगह दिखाता है।';

  @override
  String get tbFloatingToolbars => 'तैरते टूलबार';

  @override
  String get tbFloatingToolbarsHint =>
      'टूलबार को विंडो के किनारों पर डॉक करने के बजाय पेज के ऊपर तैराएँ';

  @override
  String get tbPackToolbars => 'टूलबार को सघन रूप से रखें';

  @override
  String get tbPackToolbarsHint =>
      'पिछली पंक्तियों की खाली जगह भरें ताकि डॉक किए गए टूलबार कम जगह लें। टूलबार क्रम से बाहर दिख सकते हैं।';

  @override
  String get tbMainInHeader => 'हेडर में मुख्य टूलबार';

  @override
  String get tbMainInHeaderHint =>
      'जब टूलबार ऊपर डॉक हों, तब पूर्ववत करें, फिर से करें, हैंड और चयन को खोज के पास दिखाएँ।';

  @override
  String get tbShowToolbarNames => 'टूलबार के नाम दिखाएँ';

  @override
  String get tbShowToolbarNamesHint =>
      'हर डॉक किए गए टूलबार (मार्कअप, ड्रॉ…) के औज़ारों के पास उसका नाम दिखाएँ। बंद करने से जगह बचती है; नाम टूलटिप में बने रहते हैं।';

  @override
  String get tbCustomizeToolbars => 'टूलबार अनुकूलित करें';

  @override
  String get tbCustomizeToolbarsHint =>
      'टूलबार को दूसरे किनारे पर खींचने या उनका क्रम बदलने के लिए हैंडल दिखाएँ। पूरा होने पर हो गया पर क्लिक करें।';

  @override
  String get tbMoveEarlier => 'पहले ले जाएँ';

  @override
  String get tbMoveLater => 'बाद में ले जाएँ';
}
